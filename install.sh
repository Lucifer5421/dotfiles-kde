#!/usr/bin/env bash
set -euo pipefail

# Dotfiles KDE Plasma installer (Fedora / Ubuntu / Arch)
# - GUI selection with kdialog/zenity (fallback to terminal checklist)
# - Wallpaper-selector deps are MANDATORY (cannot be deselected)
# - Other items are preselected and can be deselected

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="${LOG_FILE:-/tmp/dotfiles-kde-install.log}"
: > "$LOG_FILE"

# Auto (unattended) mode: --auto / AUTO=1 / SUDO_PASS set with non-interactive stdin
AUTO=0
for arg in "$@"; do
  [[ "$arg" == "--auto" ]] && AUTO=1
done
[[ "${AUTO:-0}" == "1" || -n "${SUDO_PASS:-}" ]] && AUTO=1

# ------------------------- utils -------------------------
# shellcheck source=lib/askpass.sh
source "$REPO_DIR/lib/askpass.sh"
have() { command -v "$1" >/dev/null 2>&1; }
log() { printf '%s\n' "$*" | tee -a "$LOG_FILE" >&2; }
die() { log "ERROR: $*"; exit 1; }

# Bootstrap yay (prebuilt binary) on Arch when neither yay nor paru exists.
ensure_aur_helper() {
  [[ "$PM" == pacman ]] || return 0
  have yay && return 0
  have paru && return 0
  log "No hay AUR helper; instalando yay (binario oficial) sin prompts..."
  install_pkgs base-devel git || true
  local arch; arch="$(uname -m)"
  local asset
  case "$arch" in
    x86_64)  asset="yay_13.1.1_x86_64.tar.gz" ;;
    aarch64) asset="yay_13.1.1_arm64.tar.gz" ;;
    *) log "AVISO: arquitectura $arch no soportada para yay binario."; return 1 ;;
  esac
  local url="https://github.com/Jguer/yay/releases/latest/download/${asset}"
  local tmp; tmp="$(mktemp -d)"
  if curl -fL --retry 3 -o "$tmp/yay.tar.gz" "$url" 2>&1 | tee -a "$LOG_FILE"; then
    tar -xzf "$tmp/yay.tar.gz" -C "$tmp"
    local bin; bin="$(find "$tmp" -type f -name yay | head -1)"
    if [[ -n "$bin" ]]; then
      sudo install -m 0755 "$bin" /usr/local/bin/yay 2>&1 | tee -a "$LOG_FILE" || true
    fi
  fi
  rm -rf "$tmp"
  have yay && log "yay listo: $(command -v yay)" || log "AVISO: no se pudo instalar yay."
  have yay
}

detect_pm() {
  if have pacman; then echo pacman; return; fi
  if have dnf; then echo dnf; return; fi
  if have apt-get; then echo apt; return; fi
  echo unknown
}

PM="$(detect_pm)"
[[ "$PM" != unknown ]] || die "Distro no soportada (necesito pacman, dnf o apt)."

# ------------------------- UI -------------------------
UI="term"
if [[ "$AUTO" != "1" && -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
  if have kdialog; then UI="kdialog"; elif have zenity; then UI="zenity"; fi
fi

info_box() {
  local title="$1" msg="$2"
  case "$UI" in
    kdialog) kdialog --title "$title" --msgbox "$msg" ;;
    zenity)  zenity --info --title="$title" --text="$msg" --width=520 ;;
    *)       printf '\n=== %s ===\n%s\n\n' "$title" "$msg" ;;
  esac
}

error_box() {
  local title="$1" msg="$2"
  case "$UI" in
    kdialog) kdialog --title "$title" --error "$msg" ;;
    zenity)  zenity --error --title="$title" --text="$msg" --width=520 ;;
    *)       printf '\n[ERROR] %s\n%s\n' "$title" "$msg" >&2 ;;
  esac
}

yesno() {
  local title="$1" msg="$2"
  case "$UI" in
    kdialog) kdialog --title "$title" --yesno "$msg" ;;
    zenity)  zenity --question --title="$title" --text="$msg" --width=520 ;;
    *)
      printf '%s [s/N]: ' "$msg"
      read -r ans
      [[ "$ans" =~ ^[sSyY]$ ]]
      ;;
  esac
}

# checklist: outputs selected tags (one per line)
# args: title text  tag1 desc1 on/off  tag2 desc2 on/off ...
checklist() {
  local title="$1" text="$2"; shift 2
  case "$UI" in
    kdialog)
      local args=()
      while [[ $# -gt 0 ]]; do
        local tag="$1" desc="$2" state="$3"; shift 3
        local on=off; [[ "$state" == "on" ]] && on=on
        args+=("$tag" "$desc" "$on")
      done
      # returns quoted items separated by spaces
      local out
      out=$(kdialog --title "$title" --checklist "$text" "${args[@]}") || return 1
      # kdialog returns: "tag1" "tag2"
      echo "$out" | tr ' ' '\n' | tr -d '"'
      ;;
    zenity)
      local args=()
      while [[ $# -gt 0 ]]; do
        local tag="$1" desc="$2" state="$3"; shift 3
        local on=FALSE; [[ "$state" == "on" ]] && on=TRUE
        args+=("$on" "$tag" "$desc")
      done
      local out
      out=$(zenity --list --checklist --title="$title" --text="$text" \
        --column="Instalar" --column="Item" --column="Descripción" \
        --width=760 --height=520 "${args[@]}") || return 1
      echo "$out" | tr '|' '\n'
      ;;
    term)
      # simple terminal preselected checklist
      echo "$text" >&2
      local selected=()
      while [[ $# -gt 0 ]]; do
        local tag="$1" desc="$2" state="$3"; shift 3
        local def="S"; [[ "$state" == "off" ]] && def="N"
        printf '  [%s] %s - %s (s/n, Enter=%s): ' "$tag" "$desc" "$def" "$def" >&2
        read -r ans
        if [[ -z "$ans" ]]; then ans="$def"; fi
        if [[ "$ans" =~ ^[sSyY]$ ]]; then echo "$tag"; fi
      done
      ;;
  esac
}

# ------------------------- package mapping -------------------------
# Prints package names for current PM for a given logical item.
pkgs_for() {
  local item="$1"
  case "$item" in
    core_wallpaper)
      case "$PM" in
        pacman) echo "flatpak sqlite imagemagick qt6-tools python-gobject python-cairo gtk3 gtk-layer-shell curl unzip" ;;
        dnf)    echo "flatpak sqlite ImageMagick qt6-qttools python3-gobject python3-cairo gtk3 gtk-layer-shell curl unzip" ;;
        apt)    echo "flatpak sqlite3 imagemagick qt6-tools-dev-tools python3-gi python3-cairo gir1.2-gtk-3.0 gir1.2-gtklayershell-0.1 curl unzip" ;;
      esac
      ;;
    kitty)
      case "$PM" in
        pacman) echo "kitty" ;;
        dnf)    echo "kitty" ;;
        apt)    echo "kitty" ;;
      esac
      ;;
    dolphin)
      case "$PM" in
        pacman) echo "dolphin" ;;
        dnf)    echo "dolphin" ;;
        apt)    echo "dolphin" ;;
      esac
      ;;
    brave)
      case "$PM" in
        pacman) echo "brave-bin" ;;
        dnf)    echo "brave-browser" ;;
        apt)    echo "brave-browser" ;;
      esac
      ;;
    zshstack)
      case "$PM" in
        pacman) echo "zsh starship" ;;
        dnf)    echo "zsh starship" ;;
        apt)    echo "zsh" ;;
      esac
      ;;
    cli)
      case "$PM" in
        pacman) echo "fastfetch eza bat lsd fzf" ;;
        dnf)    echo "fastfetch eza bat lsd fzf" ;;
        apt)    echo "fastfetch bat lsd fzf" ;;
      esac
      ;;
    spectacle)
      case "$PM" in
        pacman) echo "spectacle" ;;
        dnf)    echo "spectacle" ;;
        apt)    echo "spectacle" ;;
      esac
      ;;
  esac
}

install_pkgs() {
  local pkgs=("$@")
  [[ ${#pkgs[@]} -gt 0 ]] || return 0
  log "Instalando paquetes: ${pkgs[*]}"
  case "$PM" in
    pacman)
      # install repo packages first; fallback to AUR helper for missing ones
      local missing=() ok=()
      for p in "${pkgs[@]}"; do
        if pacman -Si "$p" >/dev/null 2>&1; then ok+=("$p"); else missing+=("$p"); fi
      done
      if [[ ${#ok[@]} -gt 0 ]]; then
        sudo pacman -S --needed --noconfirm "${ok[@]}" 2>&1 | tee -a "$LOG_FILE" || true
      fi
      if [[ ${#missing[@]} -gt 0 ]]; then
        log "Paquetes no encontrados en repos oficiales (intentando AUR): ${missing[*]}"
        ensure_aur_helper || true
        if have yay; then
          yay -S --needed --noconfirm "${missing[@]}" 2>&1 | tee -a "$LOG_FILE" || true
        elif have paru; then
          paru -S --needed --noconfirm "${missing[@]}" 2>&1 | tee -a "$LOG_FILE" || true
        else
          log "AVISO: sin yay/paru no puedo instalar desde AUR: ${missing[*]}"
        fi
      fi
      ;;
    dnf)
      sudo dnf install -y "${pkgs[@]}" 2>&1 | tee -a "$LOG_FILE" || true
      ;;
    apt)
      sudo apt-get update 2>&1 | tee -a "$LOG_FILE" || true
      sudo apt-get install -y "${pkgs[@]}" 2>&1 | tee -a "$LOG_FILE" || true
      ;;
  esac
}

ensure_flathub() {
  if ! have flatpak; then return 0; fi
  if ! flatpak remotes --columns=name 2>/dev/null | grep -qx flathub; then
    log "Agregando Flathub..."
    sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo 2>&1 | tee -a "$LOG_FILE" || true
  fi
}

install_flatpak_app() {
  local app="$1"
  have flatpak || { log "flatpak no disponible, omito $app"; return 0; }
  ensure_flathub
  log "Instalando flatpak: $app"
  sudo flatpak install -y flathub "$app" 2>&1 | tee -a "$LOG_FILE" || flatpak install -y --user flathub "$app" 2>&1 | tee -a "$LOG_FILE" || true
}

# ------------------------- install actions -------------------------
backup_if_exists() {
  local target="$1"
  if [[ -e "$target" && ! -L "$target" ]]; then
    local bak="${target}.bak-$(date +%Y%m%d-%H%M%S)"
    mv "$target" "$bak"
    log "Backup: $bak"
  fi
}

install_glassy_music() {
  log "== Instalando Glassy Music (NanKill) =="
  local version="4.4.0"
  local arch="$(uname -m)"
  local asset=""
  case "$arch" in
    x86_64|amd64) asset="glassy-music-nankill-${version}.tar.gz" ;;
    aarch64|arm64) asset="glassy-music-nankill-${version}-arm64.tar.gz" ;;
    *) log "AVISO: arquitectura $arch no soportada automáticamente para Glassy Music."; return 0 ;;
  esac
  local url="https://github.com/NanKillBro/glassy-music-nankill/releases/download/v${version}/${asset}"
  local tmp; tmp="$(mktemp -d)"
  trap 'rm -rf "${tmp:-}"' RETURN
  log "Descargando: $url"
  if have curl; then curl -fL --retry 3 -o "$tmp/glassy.tar.gz" "$url" 2>&1 | tee -a "$LOG_FILE" || { log "AVISO: no se pudo descargar Glassy Music"; return 0; }
  elif have wget; then wget -O "$tmp/glassy.tar.gz" "$url" 2>&1 | tee -a "$LOG_FILE" || { log "AVISO: no se pudo descargar Glassy Music"; return 0; }
  else log "AVISO: falta curl/wget para descargar Glassy Music"; return 0; fi

  mkdir -p "$HOME/.local/share" "$HOME/.local/bin"
  # extract
  rm -rf "$HOME/.local/share/glassy-music-nankill" "$HOME/.local/share/glassy-music-nankill-${version}" 2>/dev/null || true
  tar -xzf "$tmp/glassy.tar.gz" -C "$HOME/.local/share"
  # normalize dir name (archive may extract to a folder)
  local extracted
  extracted="$(find "$HOME/.local/share" -maxdepth 1 -type d -name 'glassy-music-nankill*' | head -1)"
  if [[ -n "$extracted" && "$extracted" != "$HOME/.local/share/glassy-music-nankill" ]]; then
    rm -rf "$HOME/.local/share/glassy-music-nankill"
    mv "$extracted" "$HOME/.local/share/glassy-music-nankill"
  fi

  local bin="$HOME/.local/share/glassy-music-nankill/glassy-music-nankill"
  if [[ -f "$bin" ]]; then
    chmod +x "$bin" || true
    cat > "$HOME/.local/bin/glassy-music" <<'SH'
#!/usr/bin/env bash
exec "$HOME/.local/share/glassy-music-nankill/glassy-music-nankill" "$@"
SH
    chmod +x "$HOME/.local/bin/glassy-music"
  else
    log "AVISO: no se encontró el binario de Glassy Music tras extraer."
  fi

  mkdir -p "$HOME/.local/share/applications"
  cat > "$HOME/.local/share/applications/glassy-music.desktop" <<EOF
[Desktop Entry]
Type=Application
Version=1.0
Name=Glassy Music
GenericName=Reproductor de música
Comment=Glassy Music, reproductor de YouTube Music
Exec=$HOME/.local/bin/glassy-music %U
Icon=glassy-music
Terminal=false
Categories=AudioVideo;Audio;Player;Music;
StartupWMClass=Glassy Music
EOF

  apply_shortcuts
  log "Glassy Music instalado. Atajo: Ctrl+Shift+X"
}

install_wallpaper_selector() {
  log "== Instalando selector de fondos (OBLIGATORIO) =="
  # deps
  local deps; deps=$(pkgs_for core_wallpaper)
  install_pkgs $deps

  # kde-material-you-colors: AUR on Arch, pip/venv fallback everywhere
  if ! have kde-material-you-colors; then
    case "$PM" in
      pacman)
        ensure_aur_helper || true
        if have yay || have paru; then
          install_pkgs kde-material-you-colors
        fi
        ;;
    esac
  fi
  if ! have kde-material-you-colors; then
    log "Instalando kde-material-you-colors (pip --user)..."
    if ! have python3; then install_pkgs python3 2>/dev/null || install_pkgs python 2>/dev/null || true; fi
    if have python3; then
      python3 -m pip --version >/dev/null 2>&1 || python3 -m ensurepip --user >/dev/null 2>&1 || install_pkgs python3-pip 2>/dev/null || true
      python3 -m pip install --user --break-system-packages --upgrade kde-material-you-colors 2>&1 | tee -a "$LOG_FILE" ||         python3 -m pip install --user --upgrade kde-material-you-colors 2>&1 | tee -a "$LOG_FILE" || true
    fi
    export PATH="$HOME/.local/bin:$PATH"
  fi

  # askpass helper so standalone scripts work with SUDO_PASS (SSH / non-TTY)
  mkdir -p "$HOME/.local/lib/dotfiles-kde"
  install -m 0644 "$REPO_DIR/lib/askpass.sh" "$HOME/.local/lib/dotfiles-kde/askpass.sh"
  install -m 0755 "$REPO_DIR/scripts/setup_waywallen_library.sh" "$HOME/.local/lib/dotfiles-kde/setup_waywallen_library.sh"

  # Waywallen
  install_flatpak_app org.waywallen.waywallen

  # scripts
  mkdir -p "$HOME/.local/bin"
  install -m 0755 "$REPO_DIR/local/bin/select_wallpaper.sh" "$HOME/.local/bin/select_wallpaper.sh"
  install -m 0755 "$REPO_DIR/local/bin/wallpaper_colors.sh" "$HOME/.local/bin/wallpaper_colors.sh"
  install -m 0755 "$REPO_DIR/local/bin/wallpaper_picker.sh" "$HOME/.local/bin/wallpaper_picker.sh"
  install -m 0755 "$REPO_DIR/local/bin/wallpaper_picker.py" "$HOME/.local/bin/wallpaper_picker.py"
  install -m 0755 "$REPO_DIR/local/bin/wallpaper_picker_rofi.sh" "$HOME/.local/bin/wallpaper_picker_rofi.sh"

  # autostart
  mkdir -p "$HOME/.config/autostart"
  install -m 0644 "$REPO_DIR/config/autostart/org.waywallen.waywallen.desktop" "$HOME/.config/autostart/org.waywallen.waywallen.desktop"

  # apply shortcut now (Meta+Control) and Meta+E for dolphin
  apply_shortcuts

  log "Selector de fondos instalado. Atajo: Ctrl+Meta (selector de panal)"
}

# Actualizar en vivo (D-Bus, sin reiniciar la sesión) los atajos de los
# componentes que ya existen en el registro de kglobalacceld. setForeignShortcutKeys
# solo modifica componentes existentes (findAction devuelve nullptr si no).
# - net.local.wallpaper_picker.sh.desktop -> _launch = Meta+Control (código Qt 285212705)
# - net.local.select_wallpaper.sh.desktop -> sin teclas (el atajo apunta al panal)
kglobalaccel_live_update() {
  command -v busctl >/dev/null 2>&1 || return 0
  # Meta+Control normalizado = 0x11000021 = 285212705 (ver Qt: Meta+Control)
  busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel \
    setForeignShortcutKeys 'asa(ai)' 4 net.local.wallpaper_picker.sh.desktop _launch "Selector de fondos" net.local.wallpaper_picker.sh.desktop 1 1 285212705 2>/dev/null || true
  # array vacío (0 elementos) -> a(t) keys = {}
  busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel \
    setForeignShortcutKeys 'asa(ai)' 4 net.local.select_wallpaper.sh.desktop _launch "Selector de fondos (Waywallen)" net.local.select_wallpaper.sh.desktop 0 2>/dev/null || true
}

apply_shortcuts() {
  # Write/merge minimal shortcuts via kwriteconfig6/5
  local kw=()
  if have kwriteconfig6; then kw=(kwriteconfig6); elif have kwriteconfig5; then kw=(kwriteconfig5); fi

  # Always install the full shortcuts file as base (contains all my shortcuts/custom commands)
  # then overlay the critical ones with kwriteconfig for robustness.
  mkdir -p "$HOME/.config"
  if [[ -f "$REPO_DIR/config/kde/kglobalshortcutsrc" ]]; then
    backup_if_exists "$HOME/.config/kglobalshortcutsrc"
    install -m 0644 "$REPO_DIR/config/kde/kglobalshortcutsrc" "$HOME/.config/kglobalshortcutsrc"
  fi

  if [[ ${#kw[@]} -gt 0 ]]; then
    log "Aplicando atajos de teclado (KDE)..."
    "${kw[@]}" --file kglobalshortcutsrc --group services --group org.kde.dolphin.desktop --key _launch "Meta+E" || true
    # Selector de fondos (Ctrl+Meta) via .desktop (apunta al panal)
    "${kw[@]}" --file kglobalshortcutsrc --group services --group net.local.wallpaper_picker.sh.desktop --key _launch "Meta+Control" || true
    # Kitty (Ctrl+Enter)
    "${kw[@]}" --file kglobalshortcutsrc --group services --group kitty.desktop --key _launch "Ctrl+Return" || true
    # Glassy Music (Ctrl+Shift+X)
    "${kw[@]}" --file kglobalshortcutsrc --group services --group glassy-music.desktop --key _launch "Ctrl+Shift+X" || true
    # Brave (Alt+R) si existe
    if [[ -f /usr/share/applications/brave-browser.desktop ]] || [[ -f "$HOME/.local/share/applications/brave-browser.desktop" ]]; then
      "${kw[@]}" --file kglobalshortcutsrc --group services --group brave-browser.desktop --key _launch "Alt+R" || true
    fi
  fi

  # Reinstalar el archivo completo para garantizar que todos los grupos
  # (incluido [services][net.local.wallpaper_picker.sh.desktop] y
  # [services][org.kde.dolphin.desktop]) estén presentes.
  if [[ -f "$REPO_DIR/config/kde/kglobalshortcutsrc" ]]; then
    install -m 0644 "$REPO_DIR/config/kde/kglobalshortcutsrc" "$HOME/.config/kglobalshortcutsrc"
  fi

  # .desktop for the wallpaper picker launcher (Ctrl+Meta target)
  mkdir -p "$HOME/.local/share/applications"
  cat > "$HOME/.local/share/applications/net.local.wallpaper_picker.sh.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Selector de fondos
Exec=$HOME/.local/bin/wallpaper_picker.sh
Icon=preferences-desktop-wallpaper
NoDisplay=true
Terminal=false
Categories=Utility;
StartupNotify=false
X-KDE-GlobalAccel-CommandShortcut=true
X-KDE-Shortcuts=Meta+Control
EOF

  # Limpiar el launcher viejo que apuntaba a select_wallpaper.sh
  # (el atajo Ctrl+Meta ahora apunta al panal, no a Waywallen UI).
  rm -f "$HOME/.local/share/applications/net.local.select_wallpaper.sh.desktop"

  # Ensure kitty.desktop exists for the shortcut (some distros name it org.kde.kitty.desktop)
  if [[ ! -f "$HOME/.local/share/applications/kitty.desktop" ]] && ! command -v kitty >/dev/null 2>&1; then
    : # kitty not installed, skip
  elif [[ ! -f "$HOME/.local/share/applications/kitty.desktop" ]]; then
    cat > "$HOME/.local/share/applications/kitty.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Kitty
Exec=kitty
Icon=kitty
Terminal=false
Categories=System;TerminalEmulator;
EOF
  fi

  # Recargar ksycoca para que KWin detecte los .desktop nuevos con
  # X-KDE-Shortcuts (y cree los componentes de servicios en caliente).
  # No sirve de reload para atajos ya cargados; en Plasma 6 KWin recarga
  # mediante KSycoca::databaseChanged -> refreshServices().
  if have kbuildsycoca6; then
    kbuildsycoca6 </dev/null 2>/dev/null || true
  fi

  # Actualizar en vivo (D-Bus) los atajos ya cargados en KWin.
  kglobalaccel_live_update
}

install_kitty_config() {
  log "== Instalando Kitty + config COMPLETA =="
  install_pkgs $(pkgs_for kitty)
  mkdir -p "$HOME/.config/kitty"
  # Config completa (toda la de mi máquina): wrapper + kde.conf + rice.conf + tema/colores
  install -m 0644 "$REPO_DIR/config/kitty/kitty.conf" "$HOME/.config/kitty/kitty.conf"
  install -m 0644 "$REPO_DIR/config/kitty/kde.conf" "$HOME/.config/kitty/kde.conf"
  install -m 0644 "$REPO_DIR/config/kitty/rice.conf" "$HOME/.config/kitty/rice.conf"
  install -m 0644 "$REPO_DIR/config/kitty/colors.conf" "$HOME/.config/kitty/colors.conf"
  install -m 0644 "$REPO_DIR/config/kitty/current-theme.conf" "$HOME/.config/kitty/current-theme.conf"
  install -m 0755 "$REPO_DIR/config/kitty/session-config.sh" "$HOME/.config/kitty/session-config.sh"
  # Asegura el atajo Ctrl+Enter -> Kitty
  apply_shortcuts
  log "Kitty lista (config completa). Atajo: Ctrl+Enter (puede requerir cerrar sesión para recargar atajos)."
}

install_safe_kde_configs() {
  log "== Aplicando configs KDE (seguras) =="
  mkdir -p "$HOME/.config"
  for f in kglobalshortcutsrc kwinrc kcminputrc ksmserverrc powermanagementprofilesrc; do
    if [[ -f "$REPO_DIR/config/kde/$f" ]]; then
      backup_if_exists "$HOME/.config/$f"
      install -m 0644 "$REPO_DIR/config/kde/$f" "$HOME/.config/$f"
    fi
  done
  # Ensure Meta+E -> Dolphin and Ctrl+Meta -> wallpaper selector
  apply_shortcuts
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

# Aplicar el plugin de wallpaper Waywallen a los desktops actuales
# (en caliente; persiste porque plasmashell vuelve a escribir la config al sync).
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
  if (ds[i].wallpaperPlugin !== "org.waywallen.kde") ds[i].wallpaperPlugin = "org.waywallen.kde";
}
' >/dev/null 2>&1 || true
}

# Detener plasmashell (systemctl --user stop o pkill como fallback).
stop_plasmashell() {
  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user stop plasma-plasmashell.service >/dev/null 2>&1 || true
  elif command -v pkill >/dev/null 2>&1; then
    pkill -x plasmashell >/dev/null 2>&1 || true
  fi
}

# Reiniciar plasmashell (systemctl --user start, kstart o setsid como fallback).
start_plasmashell() {
  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user start plasma-plasmashell.service >/dev/null 2>&1 || true
  elif command -v kstart >/dev/null 2>&1; then
    kstart plasmashell >/dev/null 2>&1 || true
  elif command -v setsid >/dev/null 2>&1; then
    setsid plasmashell >/dev/null 2>&1 &
  fi
}

install_kde_layout() {
  log "== Aplicando layout de paneles/barras/relojes (como mi máquina) =="
  # Detener plasmashell antes de escribir la config de paneles: en Plasma 6,
  # plasmashell guarda el layout en memoria y lo vuelve a escribir sobre los
  # archivos al sincronizar o al cerrar sesión, lo que pisa los archivos
  # copiados (por eso el plugin org.waywallen.kde no quedaba activo).
  stop_plasmashell
  mkdir -p "$HOME/.config"
  for f in plasma-org.kde.plasma.desktop-appletsrc plasmashellrc plasmarc; do
    if [[ -f "$REPO_DIR/config/kde/$f" ]]; then
      backup_if_exists "$HOME/.config/$f"
      install -m 0644 "$REPO_DIR/config/kde/$f" "$HOME/.config/$f"
    fi
  done
  # Plasmoids/widgets usados por el layout (relojes, launcher, etc.)
  if [[ -d "$REPO_DIR/config/plasma/plasmoids" ]]; then
    mkdir -p "$HOME/.local/share/plasma/plasmoids"
    cp -r "$REPO_DIR/config/plasma/plasmoids/." "$HOME/.local/share/plasma/plasmoids/" 2>/dev/null || true
    log "Plasmoids instalados en ~/.local/share/plasma/plasmoids/"
  fi
  # Plugin de wallpaper Waywallen para Plasma (usado por el layout)
  if [[ -d "$REPO_DIR/config/plasma/wallpapers/org.waywallen.kde" ]]; then
    mkdir -p "$HOME/.local/share/plasma/wallpapers"
    cp -r "$REPO_DIR/config/plasma/wallpapers/org.waywallen.kde" "$HOME/.local/share/plasma/wallpapers/" 2>/dev/null || true
  fi
  # Reiniciar plasmashell para que lea el layout desde disco.
  start_plasmashell
  # Aplicar el plugin de wallpaper Waywallen en vivo en los desktops actuales.
  ensure_waywallen_plugin
  log "Layout aplicado. Cierra sesión y vuelve a entrar para verlo completo."
}

install_global_theme() {
  log "== Aplicando tema global/apariencia (como mi máquina) =="
  # Esta función escribe plasmarc/plasmashellrc (config de plasma que
  # plasmashell puede sobrescribir desde memoria), así que se detiene
  # y se reinicia plasmashell alrededor de la escritura.
  stop_plasmashell
  mkdir -p "$HOME/.config" "$HOME/.config/gtk-3.0"
  for f in kdeglobals plasmarc plasmashellrc ksplashrc kcminputrc kwinrc; do
    if [[ -f "$REPO_DIR/config/kde/$f" ]]; then
      backup_if_exists "$HOME/.config/$f"
      install -m 0644 "$REPO_DIR/config/kde/$f" "$HOME/.config/$f"
    fi
  done
  if [[ -f "$REPO_DIR/config/kde/gtk3-settings.ini" ]]; then
    backup_if_exists "$HOME/.config/gtk-3.0/settings.ini"
    install -m 0644 "$REPO_DIR/config/kde/gtk3-settings.ini" "$HOME/.config/gtk-3.0/settings.ini"
  fi

  # Tema Plasma + splash/look-and-feel + cursor + iconos (lo que usa mi máquina)
  if [[ -d "$REPO_DIR/config/plasma/desktoptheme/Ant-Dark" ]]; then
    mkdir -p "$HOME/.local/share/plasma/desktoptheme"
    cp -r "$REPO_DIR/config/plasma/desktoptheme/Ant-Dark" "$HOME/.local/share/plasma/desktoptheme/" 2>/dev/null || true
  fi
  if [[ -d "$REPO_DIR/config/plasma/look-and-feel/archsimpleblue" ]]; then
    mkdir -p "$HOME/.local/share/plasma/look-and-feel"
    cp -r "$REPO_DIR/config/plasma/look-and-feel/archsimpleblue" "$HOME/.local/share/plasma/look-and-feel/" 2>/dev/null || true
  fi
  if [[ -d "$REPO_DIR/config/icons/ArchCursorTheme" ]]; then
    mkdir -p "$HOME/.icons"
    cp -r "$REPO_DIR/config/icons/ArchCursorTheme" "$HOME/.icons/" 2>/dev/null || true
  fi
  if [[ -d "$REPO_DIR/config/icons/Vivid-Glassy-Dark-Icons" ]]; then
    mkdir -p "$HOME/.local/share/icons"
    cp -r "$REPO_DIR/config/icons/Vivid-Glassy-Dark-Icons" "$HOME/.local/share/icons/" 2>/dev/null || true
  fi

  start_plasmashell
  log "Tema global aplicado (puede requerir cerrar sesión)."
  log "NOTA: Darkly (decoración/estilo de apps) se instala como paquete si está disponible. Los iconos Vivid-Glassy-Dark pueden venir como pack grande (opcional)."
}

install_dolphin() { install_pkgs $(pkgs_for dolphin); }

install_darkly() {
  log "== Instalando Darkly (estilo/decoration, best-effort) =="
  case "$PM" in
    pacman)
      ensure_aur_helper || true
      install_pkgs darkly-bin || install_pkgs darkly ||         log "AVISO: Darkly no pudo instalarse (AUR: darkly-bin)."
      ;;
    dnf|apt)
      log "AVISO: Darkly puede requerir instalación manual en esta distro (paquete/rpm/deb desde su repo). El tema se aplicará cuando esté instalado."
      ;;
  esac
}

install_polonium_kwinscript() {
  log "Instalando Polonium como KWin script (.kwinscript) en ~/.local/share/kwin/scripts/polonium"
  local url="https://github.com/zeroxoneafour/polonium/releases/download/v1.2.2/polonium.kwinscript"
  local tmp; tmp="$(mktemp -d)"
  if curl -fL --retry 3 -o "$tmp/polonium.kwinscript" "$url" 2>&1 | tee -a "$LOG_FILE" &&      unzip -q -o "$tmp/polonium.kwinscript" -d "$tmp/extract" 2>&1 | tee -a "$LOG_FILE"; then
    mkdir -p "$HOME/.local/share/kwin/scripts/polonium"
    cp -r "$tmp/extract/pkg/." "$HOME/.local/share/kwin/scripts/polonium/"
    log "Polonium KWin script instalado."
  else
    log "AVISO: no se pudo descargar polonium.kwinscript."
  fi
  rm -rf "$tmp"
}

install_polonium() {
  log "== Instalando Polonium (tiling KWin, para que las ventanas no se abran una encima de otra) =="
  case "$PM" in
    pacman)
      ensure_aur_helper || true
      install_pkgs kwin-polonium-git || install_polonium_kwinscript
      ;;
    dnf)
      sudo dnf install -y polonium 2>&1 | tee -a "$LOG_FILE" || install_polonium_kwinscript
      ;;
    apt)
      sudo apt-get install -y kwin-bismuth 2>&1 | tee -a "$LOG_FILE" || install_polonium_kwinscript
      ;;
  esac
  # Enable polonium in kwinrc (and kwin script loader)
  local kw=()
  if have kwriteconfig6; then kw=(kwriteconfig6); elif have kwriteconfig5; then kw=(kwriteconfig5); fi
  if [[ ${#kw[@]} -gt 0 ]]; then
    "${kw[@]}" --file kwinrc --group Plugins --key poloniumEnabled true || true
  fi
  log "Polonium configurado (requiere cerrar sesión para tomar efecto)."
}

install_brave() {
  case "$PM" in
    pacman)
      ensure_aur_helper || true
      install_pkgs brave-bin || log "AVISO: no pude instalar brave-bin automáticamente."
      ;;
    dnf)
      if ! rpm -q brave-browser >/dev/null 2>&1; then
        sudo dnf install -y dnf-plugins-core 2>&1 | tee -a "$LOG_FILE" || true
        sudo dnf config-manager --add-repo https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo 2>&1 | tee -a "$LOG_FILE" || true
        sudo rpm --import https://brave-browser-rpm-release.s3.brave.com/brave-core.asc 2>&1 | tee -a "$LOG_FILE" || true
      fi
      install_pkgs brave-browser
      ;;
    apt)
      if ! have brave-browser; then
        sudo apt-get install -y curl 2>&1 | tee -a "$LOG_FILE" || true
        sudo curl -fsSLo /usr/share/keyrings/brave-browser-archive-keyring.gpg https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg 2>&1 | tee -a "$LOG_FILE" || true
        echo "deb [signed-by=/usr/share/keyrings/brave-browser-archive-keyring.gpg] https://brave-browser-apt-release.s3.brave.com/ stable main" | sudo tee /etc/apt/sources.list.d/brave-browser-release.list >/dev/null
        sudo apt-get update 2>&1 | tee -a "$LOG_FILE" || true
      fi
      install_pkgs brave-browser
      ;;
  esac
  apply_shortcuts
}

install_zshstack() {
  log "== Instalando zsh + prompt + plugins + mi config de terminal =="
  install_pkgs $(pkgs_for zshstack)
  # extras used by my .zshrc
  case "$PM" in
    pacman)
      install_pkgs zsh-theme-powerlevel10k zsh-syntax-highlighting zsh-autosuggestions zsh-sudo lsd fzf bat || true
      ;;
    dnf)
      install_pkgs zsh-syntax-highlighting zsh-autosuggestions fzf lsd bat || true
      log "Tip: powerlevel10k/zsh-sudo pueden requerir instalación manual en Fedora si no están en repos."
      ;;
    apt)
      install_pkgs zsh-syntax-highlighting zsh-autosuggestions fzf bat lsd || true
      log "Tip: en Ubuntu instala powerlevel10k y zsh-sudo manualmente si no están en repos."
      ;;
  esac

  # config files
  mkdir -p "$HOME/.config/fastfetch"
  for f in .zshrc .p10k.zsh .zshenv; do
    if [[ -f "$REPO_DIR/config/zsh/$f" ]]; then
      backup_if_exists "$HOME/$f"
      install -m 0644 "$REPO_DIR/config/zsh/$f" "$HOME/$f"
    fi
  done
  if [[ -f "$REPO_DIR/config/fastfetch/config.jsonc" ]]; then
    install -m 0644 "$REPO_DIR/config/fastfetch/config.jsonc" "$HOME/.config/fastfetch/config.jsonc"
  fi

  log "Config de zsh/p10k/fastfetch instalada. Para dejar zsh por defecto: chsh -s \"$(command -v zsh)\" (luego cierra sesión)."
}

install_cli() { install_pkgs $(pkgs_for cli); }
install_spectacle() { install_pkgs $(pkgs_for spectacle); }

download_wallpapers() {
  local dest="$HOME/Pictures/Wallpapers"
  if [[ -x "$REPO_DIR/scripts/download-wallpapers.sh" ]]; then
    bash "$REPO_DIR/scripts/download-wallpapers.sh" "$dest" 2>&1 | tee -a "$LOG_FILE" || \
      log "No se pudieron descargar los wallpapers (revisa la URL del release). Puedes hacerlo luego: scripts/download-wallpapers.sh"
  fi
}

# ------------------------- main -------------------------
ALL_COMPONENTS=(
  kitty kde_layout global_theme polonium kdeconfigs dolphin
  glassy_music wallpapers zsh cli brave spectacle
)

main() {
  need_sudo

  local selected
  if [[ "$AUTO" == "1" ]]; then
    log "== MODO AUTO (sin prompts): instalando selector obligatorio + todos los componentes =="
    selected="$(printf '%s\n' "${ALL_COMPONENTS[@]}")"
    # Allow excluding components via SKIP_COMPONENTS="brave,wallpapers"
    if [[ -n "${SKIP_COMPONENTS:-}" ]]; then
      local filtered=() item
      for item in "${ALL_COMPONENTS[@]}"; do
        if [[ ",${SKIP_COMPONENTS}," != *",${item},"* ]]; then filtered+=("$item"); fi
      done
      selected="$(printf '%s\n' "${filtered[@]}")"
    fi
  else
    info_box "Dotfiles KDE Plasma" "Se detectó gestor: ${PM}.\n\nSe instalará SIEMPRE (obligatorio, no desmarcable):\n- Selector de fondos (Waywallen + scripts + colores Material You)\n- Atajo: Ctrl+Meta (selector de fondos)\n- Atajo: Meta+E (Dolphin, gestor de archivos)\n\nLuego podrás elegir (preseleccionado) qué más instalar."

    # Mandatory block (cannot be deselected)
    if ! yesno "Obligatorio" "Instalar ahora el selector de fondos y sus dependencias (OBLIGATORIO)?\n\nEsto NO se puede desmarcar porque tus scripts lo necesitan."; then
      info_box "Cancelado" "No se instaló nada. (El bloque del selector de fondos es obligatorio)."
      exit 0
    fi

    # Optional selectable items
    selected=$(checklist "Componentes opcionales (preseleccionados)" \
      "Marca lo que quieras instalar. Puedes desmarcar lo que no quieras.\n(El selector de fondos ya es obligatorio y se instalará sí o sí.)" \
      "kitty"        "Kitty + mi configuración idéntica (atajos/tema) (Ctrl+Enter)" on \
      "kde_layout"   "Layout paneles/barras/relojes/widgets como mi máquina" on \
      "global_theme" "Tema global (Ant-Dark, Darkly, iconos, cursor, splash)" on \
      "polonium"     "Polonium tiling KWin (ventanas en mosaico, no una encima de otra)" on \
      "kdeconfigs"   "Aplicar configs KDE seguras (atajos/kwin/input/session/power)" on \
      "dolphin"      "Dolphin (gestor de archivos, Meta+E)" on \
      "glassy_music" "Glassy Music (NanKill) + atajo Ctrl+Shift+X" on \
      "wallpapers"   "Descargar mis wallpapers (release del repo)" on \
      "zsh"          "Zsh + Powerlevel10k + mi config completa de terminal" on \
      "cli"          "Utilidades CLI (fastfetch, eza, bat, lsd, fzf)" on \
      "brave"        "Brave browser (Alt+R)" on \
      "spectacle"    "Spectacle (capturas de pantalla KDE)" on \
    ) || selected=""
  fi

  # Always install mandatory
  install_wallpaper_selector

  # Process optional selections
  if echo "$selected" | grep -qx "kdeconfigs"; then install_safe_kde_configs; fi
  if echo "$selected" | grep -qx "kde_layout"; then install_kde_layout; fi
  if echo "$selected" | grep -qx "global_theme"; then install_darkly; install_global_theme; fi
  if echo "$selected" | grep -qx "polonium"; then install_polonium; fi
  if echo "$selected" | grep -qx "dolphin"; then install_dolphin; fi
  if echo "$selected" | grep -qx "kitty"; then install_kitty_config; fi
  if echo "$selected" | grep -qx "glassy_music"; then install_glassy_music; fi
  if echo "$selected" | grep -qx "zsh"; then install_zshstack; fi
  if echo "$selected" | grep -qx "cli"; then install_cli; fi
  if echo "$selected" | grep -qx "brave"; then install_brave; fi
  if echo "$selected" | grep -qx "spectacle"; then install_spectacle; fi
  if echo "$selected" | grep -qx "wallpapers"; then download_wallpapers; fi
  # Registrar biblioteca de wallpapers en Waywallen + permiso Flatpak
  bash "$HOME/.local/lib/dotfiles-kde/setup_waywallen_library.sh" || \
    log "AVISO: setup_waywallen_library.sh falló (los wallpapers se indexarán al arrancar Waywallen)."

  local done_msg="Instalación terminada.

Atajos:
- Ctrl+Meta: selector de panal (wallpaper_picker.sh)
- Meta+E: Dolphin (archivos)
- Ctrl+Return: Kitty (terminal)
- Ctrl+Shift+X: Glassy Music (si lo instalaste)

Recomendado: cierra sesión y vuelve a entrar para aplicar paneles/tema/atajos.
Log: $LOG_FILE"
  if [[ "$AUTO" == "1" ]]; then
    printf '%s\n' "$done_msg"
  else
    info_box "Listo" "$done_msg"
  fi
}

main "$@"
