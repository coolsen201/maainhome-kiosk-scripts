#!/bin/bash
# ==========================================================
# MaainHome Kiosk - MANUAL LUBUNTU SETUP SCRIPT
# ==========================================================
# Run this ONCE on a fresh Lubuntu 24.04 manual installation.
# It disables the standard LXQt GUI and boots directly into
# a fullscreen Chromium kiosk, with WiFi-only access.
#
# Run as: sudo bash prepare-kiosk.sh
# ==========================================================

set -e

KIOSK_USER="maainhome"
KIOSK_URL="http://localhost:5174"
SCRIPTS_DIR="/home/${KIOSK_USER}/scripts"
USB_SOURCE_DIR="$(dirname "$(realpath "$0")")"

# --- Colors ---
GREEN='\033[1;32m'
CYAN='\033[0;36m'
RED='\033[1;31m'
NC='\033[0m'

log()  { echo -e "${CYAN}[KIOSK]${NC} $*"; }
ok()   { echo -e "${GREEN}[  OK ]${NC} $*"; }
err()  { echo -e "${RED}[FAIL ]${NC} $*"; exit 1; }

# Note: Display manager is configured directly in Step 3 below.

[ "$(id -u)" -eq 0 ] || err "This script must be run as root (use sudo)."

# =============================================
# STEP 1: Create kiosk user and set permissions
# =============================================
log "Step 1: Ensuring kiosk user '${KIOSK_USER}' exists and has proper permissions..."
if ! id "${KIOSK_USER}" &>/dev/null; then
    adduser --disabled-password --gecos "MaainHome Kiosk" "${KIOSK_USER}"
    ok "User '${KIOSK_USER}' created."
else
    ok "User '${KIOSK_USER}' already exists."
fi

# THE PERMISSION HAMMER: SDDM needs to be able to enter the home directory.
# This is applied again after chown in Step 7 to ensure it sticks.
chmod 755 "/home/${KIOSK_USER}"

# Force no-password login and clear existing password for autologin reliability
log "Ensuring '${KIOSK_USER}' can log in without password prompt..."
groupadd -r nopasswdlogin || true
groupadd -r nopasswordlogin || true
gpasswd -a "${KIOSK_USER}" nopasswdlogin
gpasswd -a "${KIOSK_USER}" nopasswordlogin
passwd -d "${KIOSK_USER}"
ok "User added to login bypass groups and password cleared."

# CRITICAL FIX 4: Uncomment the PAM nopasswdlogin line in /etc/pam.d/sddm.
# On a fresh Lubuntu install this line is commented out, which means PAM blocks
# passwordless login even when SDDM config is correct and user is in the group.
if [ -f /etc/pam.d/sddm ]; then
    sed -i 's/^#\s*auth\s.*pam_succeed_if.so user ingroup nopasswdlogin/auth    sufficient      pam_succeed_if.so user ingroup nopasswdlogin/' /etc/pam.d/sddm
    ok "PAM /etc/pam.d/sddm: nopasswdlogin auth rule activated."
fi

# =============================================
# STEP 2: Install required packages
# =============================================
log "Step 2: Checking for EOL repositories and installing packages..."

# CRITICAL FIX: Handle End-of-Life (EOL) Ubuntu releases (e.g., Ubuntu 23.04 Lunar)
# Standard archive.ubuntu.com moves to old-releases.ubuntu.com after EOL.
if ! apt-get update -qq 2>/dev/null; then
    log "Detected EOL or unreachable repositories. Switching to old-releases.ubuntu.com..."
    sed -i -e 's/archive.ubuntu.com/old-releases.ubuntu.com/g' /etc/apt/sources.list
    sed -i -e 's/security.ubuntu.com/old-releases.ubuntu.com/g' /etc/apt/sources.list
    apt-get update -qq
fi

log "Installing required packages (openbox, unclutter, xterm, network-manager, qrencode, fbi, acl)..."
apt-get install -y openbox unclutter xterm x11-xserver-utils curl network-manager rsync matchbox-keyboard qrencode fbi acl

# CRITICAL BUG FIX: Ubuntu 24.04 'chromium-browser' package is a snap wrapper.
# If the machine cannot reach the Snap Store, installation fails.
# We switch to Google Chrome (.deb) for a more reliable, non-snap kiosk browser.
log "Installing Google Chrome (bypassing Snap Store dependency)..."
if ! command -v google-chrome &> /dev/null; then
    CHROME_DEB="/tmp/google-chrome-stable_current_amd64.deb"
    curl -L -o "$CHROME_DEB" https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
    apt-get install -y "$CHROME_DEB"
    rm -f "$CHROME_DEB"
    ok "Google Chrome installed."
else
    ok "Google Chrome is already installed."
fi

# NEW: Install Chrome Enterprise Policy to suppress popups (Keyring, Camera, etc.)
log "Installing Chrome Enterprise Policy..."
mkdir -p /etc/opt/chrome/policies/managed
if [ -f "${USB_SOURCE_DIR}/configs/chrome-policy.json" ]; then
    cp "${USB_SOURCE_DIR}/configs/chrome-policy.json" /etc/opt/chrome/policies/managed/policy.json
    chmod 644 /etc/opt/chrome/policies/managed/policy.json
    ok "Chrome policy installed to /etc/opt/chrome/policies/managed/policy.json"
else
    log "WARNING: configs/chrome-policy.json not found, skipping policy install."
fi

# CLEANUP: Clear any existing Chrome profile to ensure a fresh start with policies
log "Clearing any existing Chrome profile for '${KIOSK_USER}'..."
rm -rf "/home/${KIOSK_USER}/.config/google-chrome"
rm -rf "/home/${KIOSK_USER}/.cache/google-chrome"
ok "Chrome profile cleared."


# =============================================
# STEP 3: Configure display manager auto-login
# =============================================
log "Step 3: Configuring SDDM for kiosk auto-login..."

# CRITICAL FIX 1: Wipe ALL existing SDDM configs — the default Lubuntu install
# ships a partial /etc/sddm.conf (Session=Lubuntu, no User=) that breaks autologin.
rm -f /etc/sddm.conf
rm -rf /etc/sddm.conf.d/

# CRITICAL FIX 2: Write a single, complete master config into /etc/sddm.conf
cat > /etc/sddm.conf << EOF
[Autologin]
User=${KIOSK_USER}
Session=openbox
Relogin=false
EOF
ok "SDDM master config written to /etc/sddm.conf"

# CRITICAL FIX 3: SDDM needs execute permission on the home directory.
# Default adduser creates 750 (group-only), but sddm runs as its own user (uid 115).
# Without this, SDDM sees the user folder as inaccessible and refuses to autologin.
# NOTE: chmod/setfacl is also re-applied in Step 7 AFTER chown to ensure it sticks.
chmod 755 "/home/${KIOSK_USER}"
setfacl -m u:sddm:x "/home/${KIOSK_USER}" || true
ok "Home directory permissions fixed for SDDM autologin."

cat > "/home/${KIOSK_USER}/.dmrc" << EOF
[Desktop]
Session=openbox
Language=en_US.UTF-8
EOF

cat > "/home/${KIOSK_USER}/.xsession" << 'EOF'
#!/bin/sh
exec openbox-session
EOF
chmod +x "/home/${KIOSK_USER}/.xsession"

if [ -d /var/lib/AccountsService/users ]; then
  cat > "/var/lib/AccountsService/users/${KIOSK_USER}" << EOF
[User]
SystemAccount=false
XSession=openbox
EOF
fi
ok "Kiosk user default session pinned to Openbox."

# =============================================
# STEP 4: Create Openbox autostart script
# =============================================
log "Step 4: Creating Openbox autostart kiosk launcher..."
OPENBOX_DIR="/home/${KIOSK_USER}/.config/openbox"
mkdir -p "${OPENBOX_DIR}"

cat > "${OPENBOX_DIR}/autostart" << AUTOSTART
#!/bin/bash
# MaainHome Kiosk - Openbox Autostart

# Disable screen blanking, screensaver, and power management
xset s off
xset s noblank
xset -dpms

# Hide mouse cursor after 3 seconds of inactivity
unclutter -idle 3 -root &

# Wait a moment for the display to settle
sleep 2

# Wait until the boot provisioner completes Step 25.
# This prevents Chromium from racing ahead while technician setup is active on TTY1.
while [ ! -f /run/maainhome/provisioner-ready ]; do
    sleep 1
done

# Hand over to the MaainHome Kiosk Orchestrator
# This handles WiFi check, registration, and app launch.
bash /home/${KIOSK_USER}/scripts/kiosk-init.sh
AUTOSTART

# =============================================
# STEP 5: Lock down Openbox keybindings
# =============================================
log "Step 5: Configuring Openbox to remove standard keybindings..."
cat > "${OPENBOX_DIR}/rc.xml" << RC_XML
<?xml version="1.0" encoding="UTF-8"?>
<openbox_config xmlns="http://openbox.org/3.4/rc">
  <keyboard>
    <!-- SECRET: Ctrl+Shift+W opens WiFi setup -->
    <keybind key="C-S-w">
      <action name="Execute">
        <command>xterm -fullscreen -title "MaainHome - WiFi Setup" -bg black -fg white -fs 14 -e "bash /home/${KIOSK_USER}/scripts/setup-network.sh"</command>
      </action>
    </keybind>

    <!-- Block Alt+F4, Alt+Tab, Ctrl+Alt+T (terminal), Super key -->
    <!-- (Intentionally left empty to remove all default bindings) -->
  </keyboard>

  <mouse>
    <!-- Disable all right-click context menus -->
    <context name="Root">
    </context>
  </mouse>

  <applications>
    <!-- Force Chrome to always be maximized/fullscreen -->
    <application class="Google-chrome">
      <fullscreen>yes</fullscreen>
      <maximized>yes</maximized>
      <decor>no</decor>
    </application>
  </applications>
</openbox_config>
RC_XML
ok "Openbox configured: right-click disabled, Ctrl+Shift+W opens WiFi setup."

# =============================================
# STEP 6: Set up scripts directory
# =============================================
log "Step 6: Copying management scripts to '${SCRIPTS_DIR}'..."
mkdir -p "${SCRIPTS_DIR}"
SCRIPT_SOURCE="${USB_SOURCE_DIR}/configs"
if [ -d "${SCRIPT_SOURCE}" ]; then
    cp "${SCRIPT_SOURCE}/setup-network.sh" "${SCRIPTS_DIR}/"
    cp "${SCRIPT_SOURCE}/wifi-setup.sh" "${SCRIPTS_DIR}/"
    cp "${SCRIPT_SOURCE}/kiosk-registration.sh" "${SCRIPTS_DIR}/"
    cp "${SCRIPT_SOURCE}/kiosk-init.sh" "${SCRIPTS_DIR}/"
    cp "${SCRIPT_SOURCE}/app-sync.sh" "${SCRIPTS_DIR}/" 2>/dev/null || true
    chmod +x "${SCRIPTS_DIR}"/*.sh
    ok "Scripts copied to ${SCRIPTS_DIR}."
else
    log "WARNING: configs/ directory not found next to script. Skipping script copy."
fi

# NEW: Copy WiFi Provisioning tools from wifi/ directory
WIFI_SOURCE="${USB_SOURCE_DIR}/wifi"
if [ -d "${WIFI_SOURCE}" ]; then
    log "Step 6B: Installing WiFi Provisioner tools..."
    cp "${WIFI_SOURCE}/boot-provisioner.sh" "${SCRIPTS_DIR}/"
    cp "${WIFI_SOURCE}/provisioner.py" "${SCRIPTS_DIR}/"
    chmod +x "${SCRIPTS_DIR}/boot-provisioner.sh"
    chmod +x "${SCRIPTS_DIR}/provisioner.py"
    ok "Provisioner tools installed to ${SCRIPTS_DIR}."
fi

# NEW: Install Systemd Services
log "Step 6C: Installing Systemd Services..."
if [ -f "${SCRIPT_SOURCE}/maainhome-provisioner.service" ]; then
    cp "${SCRIPT_SOURCE}/maainhome-provisioner.service" /etc/systemd/system/
    systemctl daemon-reload
    systemctl enable maainhome-provisioner.service
    ok "maainhome-provisioner service enabled."
fi
systemctl disable maainhome-kiosk.service 2>/dev/null || true
rm -f /etc/systemd/system/multi-user.target.wants/maainhome-kiosk.service
ok "Kiosk launch will run from the Openbox session, where DISPLAY is available."

log "Step 6A: Saving a maintenance copy of usb-source on the device..."
mkdir -p "/home/${KIOSK_USER}/usb-source"
rsync -a --delete --exclude 'mnt_iso' --exclude 'mnt_master' --exclude '*.iso' "${USB_SOURCE_DIR}/" "/home/${KIOSK_USER}/usb-source/"
find "/home/${KIOSK_USER}/usb-source" -type f -name '*.sh' -exec chmod +x {} \;
ok "Maintenance copy saved to /home/${KIOSK_USER}/usb-source."

# =============================================
# STEP 7: Set correct ownership
# =============================================
log "Step 7: Setting ownership and final permissions for kiosk user..."
chown -R "${KIOSK_USER}:${KIOSK_USER}" "/home/${KIOSK_USER}/"
# Re-apply SDDM permissions AFTER chown — chown can reset the ACL mask.
chmod 755 "/home/${KIOSK_USER}"
setfacl -m u:sddm:x "/home/${KIOSK_USER}" || true
ok "Ownership and SDDM permissions set."

# =============================================
# DONE
# =============================================
echo ""
echo -e "${GREEN}=================================================="
echo -e "   MaainHome Kiosk Setup Complete!"
echo -e "==================================================${NC}"
echo ""
echo "  What was configured:"
echo "    ✅ Openbox installed and set as the only desktop session"
echo "    ✅ Auto-login → ${KIOSK_USER} user → Openbox"
echo "    ✅ Mouse cursor hidden when idle"
echo "    ✅ Screen blanking disabled"
echo "    ✅ Google Chrome launches fullscreen in kiosk mode via Openbox autostart"
echo "    ✅ WiFi setup: press Ctrl+Shift+W to configure WiFi"
echo "    ✅ All standard keybindings and right-click menus removed"
echo "    ✅ USB kiosk toolkit saved for maintenance in ~/usb-source"
echo ""
echo "  Next step: Reboot the machine."
echo ""
echo "  To add WiFi after boot:
    1. Connect to WiFi: MaainHome-Setup
    2. Visit: http://10.42.0.1:8787/setup
"
echo ""
