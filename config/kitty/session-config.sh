#!/bin/sh
# Selecciona config según sesión.
# KDE Plasma -> kde.conf (esta config)

desktop=$(printf '%s' "${XDG_CURRENT_DESKTOP:-}" | tr '[:upper:]' '[:lower:]')
case "$desktop" in
  *kde*|*plasma*)
    echo "include ${HOME}/.config/kitty/kitty.conf"
    ;;
  *)
    # Fallback: misma config (portable)
    echo "include ${HOME}/.config/kitty/kitty.conf"
    ;;
esac
