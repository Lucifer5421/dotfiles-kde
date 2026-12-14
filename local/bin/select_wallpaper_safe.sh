#!/usr/bin/env bash
# Wrapper portable: lanza selector y aplica colores Material You al cambiar.
set -euo pipefail
CFG="${XDG_CONFIG_HOME:-$HOME/.config}/../.var/app/org.waywallen.waywallen/config/waywallen/config.toml"
# Ruta real de config Flatpak de Waywallen
CFG="$HOME/.var/app/org.waywallen.waywallen/config/waywallen/config.toml"

flatpak kill org.waywallen.waywallen 2>/dev/null || true
sleep 1

pkill -f "select_wallpaper_watch" 2>/dev/null || true

(
  exec -a select_wallpaper_watch bash -c '
    CFG="'"$CFG"'"
    last=$(grep -m1 "^last_wallpaper" "$CFG" 2>/dev/null || true)
    while true; do
      now=$(grep -m1 "^last_wallpaper" "$CFG" 2>/dev/null || true)
      if [ -n "$now" ] && [ "$now" != "$last" ]; then
        last="$now"
        "$HOME/.local/bin/wallpaper_colors.sh" || true
      fi
      sleep 2
    done
  '
) &

exec flatpak run org.waywallen.waywallen
