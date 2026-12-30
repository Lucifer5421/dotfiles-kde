#!/usr/bin/env bash
set -u
[[ -f "$HOME/.local/lib/dotfiles-kde/askpass.sh" ]] && source "$HOME/.local/lib/dotfiles-kde/askpass.sh"

CFG="$HOME/.var/app/org.waywallen.waywallen/config/waywallen/config.toml"
DB="$HOME/.var/app/org.waywallen.waywallen/data/waywallen/waywallen-v2.db"
# Directorio donde guardas wallpapers (ajusta si usas otra ruta)
WALLPAPERS_DIR="${WALLPAPERS_DIR:-$HOME/Pictures/Wallpapers}"
[ -d "$WALLPAPERS_DIR" ] || WALLPAPERS_DIR="$HOME/fondos"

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

ensure_cmd() {
  local cmd="$1"; shift
  local label="$1"; shift
  local pkgs=("$@")
  if have "$cmd"; then return 0; fi
  if ask_install "Falta '$label' ($cmd).\n\n¿Quieres instalarlo ahora para que funcione?"; then
    install_pkgs "${pkgs[@]}" || return 1
  fi
  have "$cmd"
}

# Dependencias (ofrece instalar si faltan)
if ! have sqlite3; then
  ensure_cmd sqlite3 "sqlite3" sqlite || ensure_cmd sqlite3 "sqlite3" sqlite3 || { echo "Falta sqlite3. Instálalo y vuelve a intentar." >&2; exit 1; }
fi
if ! have convert && ! have magick; then
  case "$(pm_detect)" in
    dnf) ensure_cmd convert "ImageMagick" ImageMagick || true ;;
    *)   ensure_cmd convert "ImageMagick" imagemagick || true ;;
  esac
  if ! have convert && ! have magick; then echo "Falta ImageMagick (convert/magick). Instálalo y vuelve a intentar." >&2; exit 1; fi
fi
if ! have kde-material-you-colors; then
  if ask_install "Falta 'kde-material-you-colors'.\n\n¿Quieres instalarlo ahora? (se usará pip --user o AUR según tu distro)"; then
    case "$(pm_detect)" in
      pacman)
        if have yay; then yay -S --needed --noconfirm kde-material-you-colors || true
        elif have paru; then paru -S --needed --noconfirm kde-material-you-colors || true
        else
          have python3 && python3 -m pip install --user --upgrade kde-material-you-colors || true
        fi
        ;;
      *)
        if have python3; then
          have pip3 || python3 -m ensurepip --user >/dev/null 2>&1 || true
          python3 -m pip install --user --upgrade kde-material-you-colors || true
        fi
        ;;
    esac
    export PATH="$HOME/.local/bin:$PATH"
  fi
fi
have kde-material-you-colors || { echo "Falta kde-material-you-colors. Instálalo (pip: python3 -m pip install --user kde-material-you-colors) y vuelve a intentar." >&2; exit 1; }

ID="${1:-$(grep -m1 '^last_wallpaper' "$CFG" 2>/dev/null | sed 's/[^0-9]//g')}"
[ -n "$ID" ] || exit 1

IMG=$(sqlite3 "$DB" "SELECT l.path || '/' || i.path FROM item i JOIN library l ON i.library_id=l.id WHERE i.id=$ID;")
PREVIEW=$(sqlite3 "$DB" "SELECT CASE WHEN IFNULL(i.preview_path,'')<>'' THEN l.path||'/'||i.preview_path ELSE '' END FROM item i JOIN library l ON i.library_id=l.id WHERE i.id=$ID;")

# Traducir la ruta del portal de Flatpak a la ruta real (configurable)
IMG=$(echo "$IMG" | sed -E "s#/run/user/[0-9]+/doc/[^/]+/(fondos|Pictures/Wallpapers|Wallpapers)#$WALLPAPERS_DIR#")

# Escenas y web: usar su imagen de vista previa
[ -n "$PREVIEW" ] && [ -f "$PREVIEW" ] && IMG="$PREVIEW"

# Si es una escena/carpeta de Wallpaper Engine, buscar su imagen de vista previa
if [ -d "$IMG" ]; then
    IMG=$(find "$IMG" -maxdepth 1 -iname 'preview.*' | head -1)
elif [ ! -f "$IMG" ] && [ -f "$PREVIEW" ]; then
    IMG="$PREVIEW"
fi
[ -f "$IMG" ] || exit 1

# Detecta si el renderer de Waywallen no puede funcionar (VM/sin DRM render node).
# Señales: marcador manual, logs con firma de fallo, ausencia de nodo
# de render DRM y heurística llvmpipe + drm_render_fd=-1.
waywallen_renderer_broken() {
  # Marcador manual/automatico (VM donde Waywallen no puede pintar aunque exista /dev/dri/renderD*).
  if [ -f "${XDG_CACHE_HOME:-$HOME/.cache}/waywallen-renderer-broken" ]; then
    return 0
  fi
  local f
  for f in "${XDG_CACHE_HOME:-$HOME/.cache}/waywallen-selector.log" /tmp/ww-daemon.log; do
    if [ -f "$f" ] && grep -qE 'ww_bridge_pool_create failed|retained start failed|drm render-node query failed|drm_render_fd=-1' "$f" 2>/dev/null; then
      # Firma encontrada: marcar de forma persistente.
      touch "${XDG_CACHE_HOME:-$HOME/.cache}/waywallen-renderer-broken" 2>/dev/null || true
      return 0
    fi
  done
  # Sin nodo de render DRM no hay renderer Vulkan usable (típico en VirtualBox).
  if ! ls /dev/dri/renderD* >/dev/null 2>&1; then
    return 0
  fi
  # Heurística: llvmpipe + drm_render_fd=-1 (render software sin nodo DRM usable).
  if [ -f /tmp/ww-daemon.log ] && grep -q 'llvmpipe' /tmp/ww-daemon.log 2>/dev/null && grep -q 'drm_render_fd=-1' /tmp/ww-daemon.log 2>/dev/null; then
    return 0
  fi
  return 1
}

# Restaurar plugin de Waywallen si Plasma volvió al fondo estático,
# para que la imagen seleccionada se muestre siempre en el escritorio.
# Si el renderer de Waywallen no funciona (VM), NO se restaura: el
# fallback de org.kde.image aplica la imagen seleccionada.
ensure_waywallen_plugin() {
  waywallen_renderer_broken && return 0
  local qdbus
  qdbus="$(command -v qdbus6 || command -v qdbus || true)"
  [[ -n "$qdbus" ]] || return 0
  "$qdbus" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript '
var ds = desktops();
for (var i = 0; i < ds.length; i++) {
  if (ds[i].wallpaperPlugin !== "org.waywallen.kde") ds[i].wallpaperPlugin = "org.waywallen.kde";
}
' >/dev/null 2>&1 || true
}
ensure_waywallen_plugin

# En máquinas donde el renderer de Waywallen no puede funcionar (VM/sin
# GPU), el fondo NO cambia aunque el ID se haya aplicado. En ese caso
# aplicamos la imagen directamente a Plasma (org.kde.image) para que la
# selección siempre se muestre en el escritorio.
apply_direct_wallpaper_fallback() {
  waywallen_renderer_broken || return 0
  local qdbus
  qdbus="$(command -v qdbus6 || command -v qdbus || true)"
  [ -n "$qdbus" ] || return 0
  local url="${IMG//\\/\\\\}"
  url="${url//\"/\\\"}"
  "$qdbus" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "
var ds = desktops();
for (var i = 0; i < ds.length; i++) {
  ds[i].wallpaperPlugin = 'org.kde.image';
  ds[i].currentConfigGroup = ['Wallpaper', 'org.kde.image', 'General'];
  ds[i].writeConfig('Image', 'file://$url');
}
" >/dev/null 2>&1 || true
}
apply_direct_wallpaper_fallback

if have magick; then magick "${IMG}[0]" -resize 1920x1080 /tmp/current_wallpaper.jpg
else convert "${IMG}[0]" -resize 1920x1080 /tmp/current_wallpaper.jpg
fi
# timeout evita que un fallo de plasma-apply-colorscheme bloquee el selector
if have timeout; then
  timeout 25 kde-material-you-colors --file /tmp/current_wallpaper.jpg || true
else
  kde-material-you-colors --file /tmp/current_wallpaper.jpg || true
fi
