#!/usr/bin/env bash
# Auto-installer (unattended): installs everything with all dependencies.
# Usage:
#   SUDO_PASS='...' ./autoinstall.sh
#   ./autoinstall.sh                      (uses normal sudo / cached credentials)
# Optional: SKIP_COMPONENTS="brave,wallpapers" ./autoinstall.sh
set -euo pipefail
REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec bash "$REPO_DIR/install.sh" --auto "$@"
