#!/usr/bin/env bash
# Wrapper portable: lanza selector y aplica colores Material You al cambiar.
set -euo pipefail
[[ -f "$HOME/.local/lib/dotfiles-kde/askpass.sh" ]] && source "$HOME/.local/lib/dotfiles-kde/askpass.sh"
CFG="$HOME/.var/app/org.waywallen.waywallen/config/waywallen/config.toml"

have() { command -v "$1" >/dev/null 2>&1; }
pm_detect() { if have pacman; then echo pacman; elif have dnf; then echo dnf; elif have apt-get; then echo apt; else echo unknown; fi; }

ask_install() {
  local msg="$1"
  if have kdialog; then kdialog --title "Dotfiles KDE" --yesno "$msg"
  elif have zenity; then zenity --question --title="Dotfiles KDE" --text="$msg" --width=420
  else
    printf '%s [s/N]: ' "$msg" >&2
    read -r ans
    [[ "$ans" =~ ^[sSyY]$ ]]
  fi
}

install_pkgs() {
  local pm; pm=$(pm_detect)
  local pkgs=("$@")
  [[ ${#pkgs[@]} -gt 0 ]] || return 1
  case "$pm" in
    pacman) sudo pacman -S --needed --noconfirm "${pkgs[@]}" ;;
    dnf)    sudo dnf install -y "${pkgs[@]}" ;;
    apt)    sudo apt-get update && sudo apt-get install -y "${pkgs[@]}" ;;
    *) return 1 ;;
  esac
}

# Detecta si el renderer de Waywallen no puede funcionar (VM/sin DRM render node).
waywallen_renderer_broken() {
  if [ -f "${XDG_CACHE_HOME:-$HOME/.cache}/waywallen-renderer-broken" ]; then
    return 0
  fi
  local f
  for f in "${XDG_CACHE_HOME:-$HOME/.cache}/waywallen-selector.log" /tmp/ww-daemon.log; do
    if [ -f "$f" ] && grep -qE 'ww_bridge_pool_create failed|retained start failed|drm render-node query failed|drm_render_fd=-1' "$f" 2>/dev/null; then
      touch "${XDG_CACHE_HOME:-$HOME/.cache}/waywallen-renderer-broken" 2>/dev/null || true
      return 0
    fi
  done
  if ! ls /dev/dri/renderD* >/dev/null 2>&1; then
    return 0
  fi
  return 1
}

# Si el daemon de Waywallen se reinicia, Plasma puede volver al plugin
# estático (org.kde.image): la imagen seleccionada se aplica en la BD pero
# NO se muestra en el escritorio. Restaurar el plugin garantiza que se vea.
# Si el renderer no funciona (VM), NO se restaura: el fallback de
# org.kde.image aplica la imagen seleccionada.
ensure_waywallen_plugin() {
  waywallen_renderer_broken && return 0
  local qdbus
  qdbus="$(command -v qdbus6 || command -v qdbus || true)"
  [[ -n "$qdbus" ]] || return 0
  "$qdbus" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript '
var ds = desktops();
for (var i = 0; i < ds.length; i++) {
  if (ds[i].wallpaperPlugin !== "org.waywallen.kde") {
    ds[i].wallpaperPlugin = "org.waywallen.kde";
    print("restaurado screen=" + ds[i].screen);
  }
}
' >/dev/null 2>&1 || true
}

ensure_flatpak() {
  if have flatpak; then return 0; fi
  if ask_install "Falta 'flatpak'.\n\n¿Quieres instalarlo ahora? (necesario para Waywallen)"; then
    install_pkgs flatpak || true
  fi
  have flatpak
}

ensure_waywallen() {
  have flatpak || return 1
  if flatpak info org.waywallen.waywallen >/dev/null 2>&1; then return 0; fi
  if ask_install "Falta Waywallen (org.waywallen.waywallen).\n\n¿Quieres instalarlo ahora desde Flathub?"; then
    flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo --user 2>/dev/null || \
      sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo || true
    flatpak install -y flathub org.waywallen.waywallen || flatpak install -y --user flathub org.waywallen.waywallen || true
  fi
  flatpak info org.waywallen.waywallen >/dev/null 2>&1
}

if ! ensure_flatpak; then
  echo "Falta flatpak. Instálalo para usar el selector de fondos." >&2
  exit 1
fi
if ! ensure_waywallen; then
  echo "Falta Waywallen. Instálalo: flatpak install flathub org.waywallen.waywallen" >&2
  exit 1
fi

ensure_waywallen_plugin

# Registrar biblioteca de wallpapers y permiso Flatpak si aún no está
if [ -f "$HOME/.local/lib/dotfiles-kde/setup_waywallen_library.sh" ]; then
  bash "$HOME/.local/lib/dotfiles-kde/setup_waywallen_library.sh" >/dev/null 2>&1 || true
fi

WW_LOG="${XDG_CACHE_HOME:-$HOME/.cache}/waywallen-selector.log"
mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}"
# Limitar el tamaño del log para poder detectar fallos del renderer
if [ -f "$WW_LOG" ] && [ "$(wc -c < "$WW_LOG")" -gt 2000000 ]; then
  tail -c 400000 "$WW_LOG" > "$WW_LOG.tmp" && mv "$WW_LOG.tmp" "$WW_LOG"
fi

flatpak kill org.waywallen.waywallen 2>/dev/null || true
sleep 1
ensure_waywallen_plugin

pkill -f "select_wallpaper_watch" 2>/dev/null || true

(
  exec -a select_wallpaper_watch bash -c '
    CFG="'"$CFG"'"
    ensure_plugin() {
      local qdbus; qdbus="$(command -v qdbus6 || command -v qdbus || true)"
      [ -n "$qdbus" ] || return 0
      local log="${XDG_CACHE_HOME:-$HOME/.cache}/waywallen-selector.log"
      grep -qE "ww_bridge_pool_create failed|retained start failed" "$log" 2>/dev/null && return 0
      [ -f "${XDG_CACHE_HOME:-$HOME/.cache}/waywallen-renderer-broken" ] && return 0
      if ! ls /dev/dri/renderD* >/dev/null 2>&1; then return 0; fi
      "$qdbus" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "
var ds = desktops();
for (var i = 0; i < ds.length; i++) {
  if (ds[i].wallpaperPlugin !== \"org.waywallen.kde\") ds[i].wallpaperPlugin = \"org.waywallen.kde\";
}
" >/dev/null 2>&1 || true
    }
    last=$(grep -m1 "^last_wallpaper" "$CFG" 2>/dev/null || true)
    while true; do
      now=$(grep -m1 "^last_wallpaper" "$CFG" 2>/dev/null || true)
      if [ -n "$now" ] && [ "$now" != "$last" ]; then
        last="$now"
        ensure_plugin
        "$HOME/.local/bin/wallpaper_colors.sh" || true
      fi
      sleep 2
    done
  '
) &

# Lanzar Waywallen; si su renderer Vulkan/DRM falla (p. ej. VirtualBox o GPU
# sin nodo de render), usar el selector de panal que aplica la imagen
# directamente en Plasma para que SIEMPRE se vea la selección.
flatpak run org.waywallen.waywallen >> "$WW_LOG" 2>&1 &
WW_PID=$!
sleep 4
if tail -n 80 "$WW_LOG" | grep -qE 'ww_bridge_pool_create failed|retained start failed'; then
  echo "Waywallen renderer no disponible (sin DRM/Vulkan): usando selector de panel." >&2
  touch "${XDG_CACHE_HOME:-$HOME/.cache}/waywallen-renderer-broken" 2>/dev/null || true
  flatpak kill org.waywallen.waywallen >/dev/null 2>&1 || true
  kill "$WW_PID" 2>/dev/null || true
  exec "$HOME/.local/bin/wallpaper_picker.sh"
fi
wait "$WW_PID"
