#!/usr/bin/env bash
# Registra la carpeta de wallpapers como biblioteca de Waywallen y fuerza un
# reescaneo, además de darle acceso al directorio dentro del sandbox Flatpak.
# Se ejecuta en la instalación y de forma segura en cada arranque del selector.
set -uo pipefail

WALLPAPERS_DIR="${WALLPAPERS_DIR:-$HOME/Pictures/Wallpapers}"
FLATPAK_APP="org.waywallen.waywallen"
CFG="$HOME/.var/app/$FLATPAK_APP/config/waywallen/config.toml"
DB="$HOME/.var/app/$FLATPAK_APP/data/waywallen/waywallen-v2.db"

have() { command -v "$1" >/dev/null 2>&1; }

[[ -d "$WALLPAPERS_DIR" ]] || exit 0
have flatpak || exit 0
flatpak info "$FLATPAK_APP" >/dev/null 2>&1 || exit 0

# Permiso de lectura en el sandbox (independiente del idioma / XDG_PICTURES_DIR)
flatpak override --user --filesystem="$WALLPAPERS_DIR:ro" "$FLATPAK_APP" >/dev/null 2>&1 || true

[[ -f "$DB" ]] || exit 0
have sqlite3 || exit 0

#plugin_id=2 es el plugin "image" de Waywallen (ver tabla source_plugin)
if sqlite3 "$DB" "SELECT 1 FROM library WHERE path='$WALLPAPERS_DIR' LIMIT 1;" 2>/dev/null | grep -q 1; then
  : # ya registrada
else
  sqlite3 "$DB" "INSERT OR IGNORE INTO library (plugin_id, path, name, metadata, settings) VALUES (2, '$WALLPAPERS_DIR', 'Wallpapers', '{}', '{}');" 2>/dev/null || true
fi

# Si el daemon está corriendo, pedir reescaneo para indexar los archivos
if have busctl && busctl --user introspect org.waywallen.waywallen.Daemon /org/waywallen/waywallen/Daemon >/dev/null 2>&1; then
  busctl --user call org.waywallen.waywallen.Daemon /org/waywallen/waywallen/Daemon \
    org.waywallen.waywallen.Daemon1 Rescan >/dev/null 2>&1 || true
fi
