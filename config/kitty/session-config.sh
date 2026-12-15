#!/bin/sh
# Elige la configuración de kitty según la sesión de escritorio.
# KDE Plasma -> kde.conf (config principal)
# niri / otras -> rice.conf

desktop=$(printf '%s' "${XDG_CURRENT_DESKTOP:-}" | tr '[:upper:]' '[:lower:]')
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/kitty"

case "$desktop" in
  *kde*|*plasma*)
    echo "include ${config_dir}/kde.conf"
    ;;
  *)
    echo "include ${config_dir}/rice.conf"
    ;;
esac
