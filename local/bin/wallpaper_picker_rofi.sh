#!/usr/bin/env bash
DB="$HOME/.var/app/org.waywallen.waywallen/data/waywallen/waywallen-v2.db"
THUMBS="$HOME/.cache/wallpaper_thumbs"; mkdir -p "$THUMBS"

ids=(); entries=""
while IFS='|' read -r id name path preview; do
  path=$(echo "$path" | sed -E "s#/run/user/[0-9]+/doc/[^/]+/fondos#$HOME/fondos#")
  icon="$path"
  if [ -n "$preview" ] && [ -f "$preview" ]; then
    icon="$preview"
  elif [ -d "$path" ]; then
    icon=$(find "$path" -maxdepth 1 -iname 'preview.*' | head -1)
  elif [[ "${path,,}" =~ \.(mp4|webm|mkv|mov)$ ]]; then
    t="$THUMBS/$id.jpg"
    [ -f "$t" ] || ffmpeg -loglevel quiet -ss 1 -i "$path" -frames:v 1 -vf scale=480:-1 "$t" 2>/dev/null
    icon="$t"
  elif [[ "$path" =~ \.(json|pkg)$ ]]; then
    icon=$(find "$(dirname "$path")" -maxdepth 1 -iname 'preview.*' | head -1)
  fi
  ids+=("$id")
  entries+="$name\0icon\x1f$icon\n"
done < <(sqlite3 -separator '|' "$DB" "SELECT i.id, i.display_name, l.path||'/'||i.path, CASE WHEN IFNULL(i.preview_path,'')<>'' THEN l.path||'/'||i.preview_path ELSE '' END FROM item i JOIN library l ON i.library_id=l.id WHERE i.hidden=0;")

sel=$(printf "$entries" | rofi -dmenu -show-icons -format i -p "Fondo" \
  -theme-str 'window {width: 80%;} listview {columns: 5; lines: 3;} element {orientation: vertical;} element-icon {size: 9em;}')

[ -z "$sel" ] && exit 0
ID="${ids[$sel]}"

busctl --user call org.waywallen.waywallen.Daemon /org/waywallen/waywallen/Daemon \
  org.waywallen.waywallen.Daemon1 ApplyById s "$ID" >/dev/null 2>&1

sleep 1
~/.local/bin/wallpaper_colors.sh "$ID"
