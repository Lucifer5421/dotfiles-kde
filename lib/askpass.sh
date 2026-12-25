#!/usr/bin/env bash
# Non-interactive sudo support for autoinstall / SSH / VirtualBox.
# If SUDO_PASS is set, create a temporary askpass helper and make `sudo`
# call `sudo -A` automatically. Nothing is written outside /tmp and the
# helper is removed on exit.
if [[ -n "${SUDO_PASS:-}" ]]; then
  if [[ -z "${DOTFILES_ASKPASS_FILE:-}" || ! -f "${DOTFILES_ASKPASS_FILE:-}" ]]; then
    DOTFILES_ASKPASS_FILE="$(mktemp /tmp/dotfiles-askpass.XXXXXX.sh)"
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" %q\n' "$SUDO_PASS" > "$DOTFILES_ASKPASS_FILE"
    chmod 700 "$DOTFILES_ASKPASS_FILE"
    export DOTFILES_ASKPASS_FILE
    trap 'rm -f "${DOTFILES_ASKPASS_FILE:-}"' EXIT
  fi
  export SUDO_ASKPASS="$DOTFILES_ASKPASS_FILE"
  sudo() { command sudo -A "$@"; }
fi

need_sudo() {
  if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
    command -v sudo >/dev/null 2>&1 || { echo "ERROR: necesitas sudo." >&2; return 1; }
    sudo -v || return 1
  fi
}
