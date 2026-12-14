#!/usr/bin/env bash
# Lanzador del selector de fondos en panal.
# El selector rofi original queda intacto en wallpaper_picker_rofi.sh.
set -u

CACHE="${XDG_CACHE_HOME:-$HOME/.cache}"
PIDFILE="$CACHE/wallpaper_picker.pid"
LOG="$CACHE/wallpaper_picker.log"
mkdir -p "$CACHE"

# Ctrl+Super alterna: si ya está abierto, lo cierra; si no, lo abre.
if [ -f "$PIDFILE" ]; then
  pid="$(cat "$PIDFILE" 2>/dev/null || true)"
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    kill -TERM "$pid" 2>/dev/null || true
    exit 0
  fi
  rm -f "$PIDFILE"
fi

exec python3 "$HOME/.local/bin/wallpaper_picker.py" >>"$LOG" 2>&1
