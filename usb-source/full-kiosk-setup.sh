#!/bin/bash
# ==============================================================================
# MaainHome Master Kiosk Installer
# ==============================================================================
# This script merges the Kiosk Environment setup and the WiFi Provisioning system
# into a single, one-click installation process.
#
# FLOW:
# 1. Setup Kiosk User & Lockdown (via prepare-kiosk.sh)
# 2. Install WiFi Provisioning System (via provisioner.py & boot-provisioner.sh)
# 3. Configure Systemd Auto-start
# 4. Reboot into Provisioning Mode
# ==============================================================================

set -e

# --- Configuration ---
# Paths relative to the script location
BASE_DIR="$(cd "$(dirname "$0")" && pwd)"
WIFI_DIR="$BASE_DIR/wifi"
SCRIPTS_DIR="/home/maainhome/scripts"
SERVICE_FILE="/etc/systemd/system/maainhome-provisioner.service"

# Colors for output
GREEN='\033[1;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
RED='\033[1;31m'
NC='\033[0m'

log()  { echo -e "${CYAN}[MASTER-INSTALL]${NC} $*"; }
ok()   { echo -e "${GREEN}[  OK ]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN ]${NC} $*"; }
err()  { echo -e "${RED}[FAIL ]${NC} $*"; exit 1; }

# 1. Root Check
if [[ $EUID -ne 0 ]]; then
  echo -e "${RED}Error: This script must be run as root.${NC}"
  echo "Usage: sudo bash full-kiosk-setup.sh"
  exit 1
fi

# 2. Confirmation
cat << 'EOF'
================================================================================
  MaainHome FULL Kiosk & WiFi Provisioning Installer
================================================================================
This script will perform a complete system transformation:
  - Create the 'maainhome' kiosk user
  - Install kiosk packages & lockdown desktop
  - Setup auto-login to Openbox
  - Install WiFi Provisioning server (Hotspot setup)
  - Configure systemd to start provisioning on boot
  - Prepare the device for technician setup

After this script, the device will be ready to reboot. 
On first boot, it will automatically launch the WiFi setup hotspot.
================================================================================
EOF

printf "\nProceed with full installation? [y/N]: "
read -r CONFIRM
case "$CONFIRM" in
    y|Y|yes|YES) ;;
    *) err "Installation cancelled." ;;
esac

# ------------------------------------------------------------------------------
# PHASE 1: Kiosk Environment Setup
# ------------------------------------------------------------------------------
log "Phase 1: Setting up Kiosk Environment..."

# --------- Preflight checks: network, wifi dongle, camera, sound ----------
check_internet() {
  if ping -c 1 -W 2 8.8.8.8 >/dev/null 2>&1; then
    return 0
  fi
  return 1
}

check_wlan() {
  # Robust check: look for any interface that is wireless
  # 1. Check /sys/class/net for wireless directories
  if ls -d /sys/class/net/*/wireless 2>/dev/null | grep -q '.'; then
    return 0
  fi
  # 2. Check for common wireless prefixes (wlan, wlp)
  if ip link show | grep -Ei 'wlan|wlp' >/dev/null 2>&1; then
    return 0
  fi
  return 1
}


check_sound() {
  if aplay -l 2>/dev/null | grep -q "card"; then
    return 0
  fi
  if pactl list short sinks 2>/dev/null | grep -q .; then
    return 0
  fi
  return 1
}

run_preflight() {
  echo
  log "Running preflight checks. If a device is missing, plug it in and press Enter to retry. Type 'skip' to continue anyway."
  while true; do
    MISSING=()
    if ! check_internet; then MISSING+=(internet); fi
    if ! check_wlan; then MISSING+=(wlan); fi
    if ! check_sound; then MISSING+=(sound); fi

    if [ ${#MISSING[@]} -eq 0 ]; then
      ok "All preflight checks passed."
      break
    fi

    warn "Missing: ${MISSING[*]}"
    printf "Plug missing devices / connect ethernet then press Enter to retry (or type 'skip' to continue): "
    read -r RESP
    if [ "$RESP" = "skip" ]; then
      warn "Skipping preflight checks per user request. Proceeding installation may fail." 
      break
    fi
  done
}

run_preflight

PREPARE_SCRIPT="$BASE_DIR/prepare-kiosk.sh"
if [ ! -f "$PREPARE_SCRIPT" ]; then
    err "Critical Error: $PREPARE_SCRIPT not found. Please ensure it is in the same folder as this script."
fi

log "Running prepare-kiosk.sh..."
# We call it directly since we are already root
bash "$PREPARE_SCRIPT"
ok "Kiosk environment configured."

# ------------------------------------------------------------------------------
# PHASE 2: WiFi Provisioning Setup
# ------------------------------------------------------------------------------
log "Phase 2: Installing WiFi Provisioning System..."

# Check if wifi directory exists
if [ ! -d "$WIFI_DIR" ]; then
    err "Critical Error: WiFi source directory not found at $WIFI_DIR"
fi

# Create necessary directories
log "Creating system directories..."
mkdir -p "$SCRIPTS_DIR"
mkdir -p /home/maainhome
mkdir -p /var/log

# Copy provisioner files from the wifi/ folder
log "Copying provisioner files..."
cp -v "$WIFI_DIR/provisioner.py" "$SCRIPTS_DIR/"
cp -v "$WIFI_DIR/boot-provisioner.sh" "$SCRIPTS_DIR/"
chmod +x "$SCRIPTS_DIR/provisioner.py"
chmod +x "$SCRIPTS_DIR/boot-provisioner.sh"

# Ensure source scripts and installer are executable (helpful when copying to target)
chmod +x "$WIFI_DIR/provisioner.py" || true
chmod +x "$WIFI_DIR/boot-provisioner.sh" || true
chmod +x "$BASE_DIR/$(basename "$0")" || true

# Install system dependencies
log "Installing system dependencies..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq \
    python3 python3-pip python3-dev \
    python3-requests \
    network-manager \
    qrencode fbi acl \
    net-tools openssh-server \
    2>&1 | grep -v "^Reading\|^Building\|^Setting" || true

# Install Google Chrome as a reliable non-snap alternative
if ! command -v google-chrome &> /dev/null; then
    log "Installing Google Chrome (.deb)..."
    curl -L -o /tmp/google-chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
    apt-get install -y /tmp/google-chrome.deb
    rm /tmp/google-chrome.deb
fi


# Install systemd service for the provisioner
log "Configuring systemd auto-start..."
if [ -f "$BASE_DIR/configs/maainhome-provisioner.service" ]; then
    cp "$BASE_DIR/configs/maainhome-provisioner.service" /etc/systemd/system/
    systemctl daemon-reload
    systemctl enable maainhome-provisioner.service
    ok "WiFi Provisioner service (oneshot) enabled."
else
    # Fallback if config file is missing (should not happen in usb-source)
    warn "Config file not found. Creating default oneshot service..."
    cat > "$SERVICE_FILE" <<EOF
[Unit]
Description=MaainHome WiFi Provisioner
Wants=graphical.target NetworkManager.service
After=graphical.target NetworkManager.service

[Service]
Type=oneshot
ExecStart=$SCRIPTS_DIR/boot-provisioner.sh
RemainAfterExit=yes
StandardOutput=journal+console
StandardError=journal+console

[Install]
WantedBy=graphical.target
EOF
    systemctl daemon-reload
    systemctl enable maainhome-provisioner.service
    ok "WiFi Provisioner service (oneshot) created and enabled."
fi

# ------------------------------------------------------------------------------
# FINALIZATION
# ------------------------------------------------------------------------------
echo ""
echo "╔══════════════════════════════════════════════════════════════════════╗"
echo "║             ✅ FULL INSTALLATION COMPLETE!                          ║"
echo "╚══════════════════════════════════════════════════════════════════════╝"
echo ""
echo "The device is now fully prepared."
echo ""
echo "NEXT STEP: Reboot the device"
echo "  $ sudo reboot"
echo ""
echo "WHAT HAPPENS AFTER REBOOT:"
echo "1. The system will check for WiFi configuration."
echo "2. Since it's a fresh install, it will start the WiFi Hotspot."
echo "3. Technician connects to 'MaainHome-Setup' and enters credentials."
echo "4. Once connected, the device will automatically boot into Kiosk Mode."
echo ""
echo "Logs can be found at: /var/log/maainhome-provisioner.log"
echo ""
