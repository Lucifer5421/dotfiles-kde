#!/usr/bin/env bash
CFG="$HOME/.var/app/org.waywallen.waywallen/config/waywallen/config.toml"
DB="$HOME/.var/app/org.waywallen.waywallen/data/waywallen/waywallen-v2.db"
# Directorio donde guardas wallpapers (ajusta si usas otra ruta)
WALLPAPERS_DIR="${WALLPAPERS_DIR:-$HOME/Pictures/Wallpapers}"
[ -d "$WALLPAPERS_DIR" ] || WALLPAPERS_DIR="$HOME/fondos"

command -v sqlite3 >/dev/null 2>&1 || { echo "Falta sqlite3" >&2; exit 1; }
command -v convert >/dev/null 2>&1 || command -v magick >/dev/null 2>&1 || { echo "Falta ImageMagick (convert/magick)" >&2; exit 1; }
command -v kde-material-you-colors >/dev/null 2>&1 || { echo "Falta kde-material-you-colors (instálalo con pip: python3 -m pip install --user kde-material-you-colors)" >&2; exit 1; }

ID="${1:-$(grep -m1 '^last_wallpaper' "$CFG" 2>/dev/null | sed 's/[^0-9]//g')}"
[ -n "$ID" ] || exit 1

IMG=$(sqlite3 "$DB" "SELECT l.path || '/' || i.path FROM item i JOIN library l ON i.library_id=l.id WHERE i.id=$ID;")
PREVIEW=$(sqlite3 "$DB" "SELECT CASE WHEN IFNULL(i.preview_path,'')<>'' THEN l.path||'/'||i.preview_path ELSE '' END FROM item i JOIN library l ON i.library_id=l.id WHERE i.id=$ID;")

# Traducir la ruta del portal de Flatpak a la ruta real (configurable)
IMG=$(echo "$IMG" | sed -E "s#/run/user/[0-9]+/doc/[^/]+/fondos#$WALLPAPERS_DIR#")

# Escenas y web: usar su imagen de vista previa
[ -n "$PREVIEW" ] && [ -f "$PREVIEW" ] && IMG="$PREVIEW"

# Si es una escena/carpeta de Wallpaper Engine, buscar su imagen de vista previa
if [ -d "$IMG" ]; then
    IMG=$(find "$IMG" -maxdepth 1 -iname 'preview.*' | head -1)
elif [ ! -f "$IMG" ] && [ -f "$PREVIEW" ]; then
    IMG="$PREVIEW"
fi
[ -f "$IMG" ] || exit 1

convert "${IMG}[0]" -resize 1920x1080 /tmp/current_wallpaper.jpg
kde-material-you-colors --file /tmp/current_wallpaper.jpg
