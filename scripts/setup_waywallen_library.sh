#!/usr/bin/env bash
# Registra la carpeta de wallpapers como biblioteca de Waywallen (con el
# plugin "image" correcto) y fuerza un reescaneo.
# - Si la BD no existe, arranca el daemon (detached, --no-ui) para crearla.
# - Usa el plugin_id real de source_plugin (no se asume 2).
# - Elimina filas previas de la misma ruta y registra la correcta.
# - Elimina items huérfanos (library_id que ya no existen).
# - Asegura que el daemon está corriendo y pide Rescan, verificando el conteo.
set -uo pipefail

WALLPAPERS_DIR="${WALLPAPERS_DIR:-$HOME/Pictures/Wallpapers}"
FLATPAK_APP="org.waywallen.waywallen"
DB="$HOME/.var/app/$FLATPAK_APP/data/waywallen/waywallen-v2.db"

have() { command -v "$1" >/dev/null 2>&1; }

[[ -d "$WALLPAPERS_DIR" ]] || { echo "AVISO: $WALLPAPERS_DIR no existe; no se registra biblioteca"; exit 0; }
have flatpak || { echo "AVISO: flatpak no encontrado; no se registra biblioteca"; exit 0; }
flatpak info "$FLATPAK_APP" >/dev/null 2>&1 || { echo "AVISO: $FLATPAK_APP no instalado; no se registra biblioteca"; exit 0; }

# Permiso de lectura en el sandbox (independiente del idioma / XDG_PICTURES_DIR)
flatpak override --user --filesystem="$WALLPAPERS_DIR:ro" "$FLATPAK_APP" >/dev/null 2>&1 || true

daemon_running() {
  have busctl && busctl --user introspect org.waywallen.waywallen.Daemon /org/waywallen/waywallen/Daemon >/dev/null 2>&1
}

# 1) Si la BD no existe, arrancar el daemon (detached, --no-ui) para crearla.
if [[ ! -f "$DB" ]]; then
  echo "Inicializando base de datos de Waywallen..."
  setsid flatpak run --command=waywallen "$FLATPAK_APP" --no-ui >/dev/null 2>&1 &
  for _ in $(seq 1 30); do
    sleep 1
    [[ -f "$DB" ]] && break
  done
fi

if [[ ! -f "$DB" ]]; then
  echo "ERROR: no se pudo crear $DB (¿Waywallen instalado y con acceso a XDG data?)"
  exit 1
fi

have python3 || { echo "ERROR: python3 no disponible para escribir la biblioteca"; exit 1; }

# 2) Resolver el plugin_id real de "image" (no hardcodear 2).
IMG_PID="$(python3 - "$DB" <<'PY'
import sqlite3, sys
con = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
try:
    row = con.execute("SELECT id FROM source_plugin WHERE name='image'").fetchone()
    if row:
        print(row[0])
        sys.exit(0)
except Exception:
    pass
sys.exit(1)
PY
)"
if [[ -z "$IMG_PID" ]]; then
  echo "ERROR: Waywallen no registró el plugin 'image' en $DB (¿el daemon arrancó?)"
  exit 1
fi

# 3) Escribir la fila de biblioteca con el plugin_id correcto
#    (elimina cualquier fila previa de esa ruta) y limpiar items huérfanos.
python3 - "$DB" "$WALLPAPERS_DIR" "$IMG_PID" <<'PY'
import sqlite3, sys
db, wp, pid = sys.argv[1], sys.argv[2], int(sys.argv[3])
con = sqlite3.connect(db, timeout=15)
con.execute("DELETE FROM library WHERE path = ?", (wp,))
con.execute(
    "INSERT INTO library (plugin_id, path, name, metadata, settings) VALUES (?, ?, 'Wallpapers', '{}', '{}')",
    (pid, wp),
)
con.commit()
cur = con.execute("DELETE FROM item WHERE library_id NOT IN (SELECT id FROM library)")
con.commit()
print(f"Biblioteca registrada: plugin_id={pid} (image) para {wp}")
print(f"Items huérfanos eliminados: {cur.rowcount}")
con.close()
PY

# 4) Asegurar que el daemon está corriendo (arrancarlo si hace falta),
#    pedir Rescan y verificar el conteo.
if ! daemon_running; then
  echo "Arrancando daemon de Waywallen (detached, --no-ui)..."
  setsid flatpak run --command=waywallen "$FLATPAK_APP" --no-ui >/dev/null 2>&1 &
  for _ in $(seq 1 20); do
    daemon_running && break
    sleep 1
  done
fi
if ! daemon_running; then
  echo "ERROR: no se pudo arrancar el daemon de Waywallen"
  exit 1
fi

busctl --user call org.waywallen.waywallen.Daemon /org/waywallen/waywallen/Daemon \
  org.waywallen.waywallen.Daemon1 Rescan >/dev/null 2>&1 || true

N=0
for _ in $(seq 1 60); do
  N="$(python3 -c "import sqlite3; print(sqlite3.connect('file:$DB?mode=ro',uri=True).execute('SELECT count(*) FROM item').fetchone()[0])" 2>/dev/null || echo 0)"
  [[ "$N" -ge 1 ]] && break
  sleep 1
done
echo "Fondos indexados en Waywallen: $N"
if [[ "$N" -lt 1 ]]; then
  echo "ERROR: la biblioteca está registrada pero no hay items indexados (ejecute select_wallpaper.sh o abra Waywallen para indexar)."
  exit 1
fi
