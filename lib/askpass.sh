#!/usr/bin/env bash
# Non-interactive sudo support for autoinstall / SSH / VirtualBox.
# If SUDO_PASS is set, create a temporary askpass helper and a PATH shim so
# that BOTH our own `sudo` calls and child tools (yay, makepkg, flatpak,
# pacman...) call `sudo -A` automatically. Nothing is written outside /tmp.
if [[ -n "${SUDO_PASS:-}" ]]; then
  if [[ -z "${DOTFILES_ASKPASS_FILE:-}" || ! -f "${DOTFILES_ASKPASS_FILE:-}" ]]; then
    DOTFILES_ASKPASS_FILE="$(mktemp /tmp/dotfiles-askpass.XXXXXX.sh)"
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" %q\n' "$SUDO_PASS" > "$DOTFILES_ASKPASS_FILE"
    chmod 700 "$DOTFILES_ASKPASS_FILE"
    export DOTFILES_ASKPASS_FILE
  fi
  export SUDO_ASKPASS="$DOTFILES_ASKPASS_FILE"

  # PATH shim: child processes invoke /usr/bin/sudo directly (no bash function).
  if [[ -z "${DOTFILES_SUDO_SHIM:-}" || ! -x "${DOTFILES_SUDO_SHIM:-}/sudo" ]]; then
    DOTFILES_SUDO_SHIM="$(mktemp -d /tmp/dotfiles-sudo.XXXXXX)"
    REAL_SUDO="$(command -v sudo)"
    cat > "$DOTFILES_SUDO_SHIM/sudo" <<EOF
#!/usr/bin/env bash
exec "$REAL_SUDO" -A "\$@"
EOF
    chmod 700 "$DOTFILES_SUDO_SHIM/sudo"
    export DOTFILES_SUDO_SHIM
    export PATH="$DOTFILES_SUDO_SHIM:$PATH"
  fi
  sudo() { command sudo -A "$@"; }
fi

need_sudo() {
  if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
    command -v sudo >/dev/null 2>&1 || { echo "ERROR: necesitas sudo." >&2; return 1; }
    sudo -v || return 1
  fi
}
