#!/bin/bash
# ==========================================================
# MaainHome Kiosk - One-Step Lubuntu Installer
# ==========================================================
# Run this from the USB after Lubuntu is already installed.
# It prepares the machine for kiosk mode and copies the
# required runtime scripts onto the device.
# ==========================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PREPARE_SCRIPT="${SCRIPT_DIR}/prepare-kiosk.sh"

GREEN='\033[1;32m'
CYAN='\033[0;36m'
RED='\033[1;31m'
NC='\033[0m'

log()  { echo -e "${CYAN}[USB-INSTALL]${NC} $*"; }
ok()   { echo -e "${GREEN}[  OK ]${NC} $*"; }
err()  { echo -e "${RED}[FAIL ]${NC} $*"; exit 1; }

[ -f "$PREPARE_SCRIPT" ] || err "prepare-kiosk.sh not found next to this installer."

if [ -f /etc/os-release ]; then
    . /etc/os-release
    log "Detected OS: ${PRETTY_NAME}"
fi

cat << 'EOF'
==================================================
 MaainHome Lubuntu Kiosk Installer
==================================================

This will configure the current machine to:
 - create the maainhome kiosk user
 - install kiosk packages
 - auto-login into Openbox
 - start MaainHome fullscreen on boot
 - lock down normal desktop access for the client

Expected flow after this:
 Install Lubuntu -> connect WiFi -> run this script -> reboot
EOF

printf "\nProceed with kiosk installation on this machine? [y/N]: "
read -r CONFIRM

case "$CONFIRM" in
    y|Y|yes|YES)
        ;;
    *)
        err "Installation cancelled."
        ;;
esac

log "Running prepare-kiosk.sh with sudo..."
sudo bash "$PREPARE_SCRIPT"

ok "Kiosk installation finished."
echo ""
echo "Next step: reboot the machine."
echo "After reboot, the system will open the MaainHome activation flow in fullscreen."
