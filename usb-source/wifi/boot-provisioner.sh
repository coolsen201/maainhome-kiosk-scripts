#!/bin/bash
# ==========================================================
# MaainHome Boot Provisioner v3.4 (ROBUST)
# ==========================================================
# STEP 1: Boot & Dependency Check
# STEP 2: WiFi PATIENCE (15s countdown)
# STEP 3: Decision (Kiosk vs Setup)
# STEP 4: Hotspot & QR Launch
# STEP 5: Handover
# ==========================================================

ERROR_LOG="/var/tmp/folder/maainhome-error.log"
LOGFILE="/var/log/maainhome-provisioner.log"
SCRIPTS_DIR="/home/maainhome/scripts"
PROVISIONER="$SCRIPTS_DIR/provisioner.py"
CREDENTIALS_FILE="/home/maainhome/.wifi_configured"
FORCE_FILE="/home/maainhome/.force_provision"
HANDOFF_DIR="/run/maainhome"
HANDOFF_FILE="$HANDOFF_DIR/provisioner-ready"

# Ensure logging is ready
mkdir -p "$(dirname "$LOGFILE")"
mkdir -p "$(dirname "$ERROR_LOG")"
mkdir -p "$HANDOFF_DIR"
touch "$ERROR_LOG" "$LOGFILE"
chmod 666 "$ERROR_LOG" "$LOGFILE"
rm -f "$HANDOFF_FILE"

# Redirect all script errors to the specified error log
exec 2>>"$ERROR_LOG"

log() {
  local step=$1
  shift
  echo "[STEP $step] [$(date '+%H:%M:%S')] $*" | tee -a "$LOGFILE"
}

log 0 "=== Boot provisioner starting ==="

# --- STEP 3: BOOT WAIT ---
log 3 "Waiting for graphical.target..."
for i in {1..120}; do
    if systemctl is-active --quiet graphical.target; then
        log 3 "graphical.target is active."
        break
    fi
    if [ "$i" -eq 120 ]; then
        log 3 "WARNING: graphical.target did not report active after 120s; continuing."
        break
    fi
    sleep 1
done

# --- STEP 4: DEPENDENCY CHECK ---
# Ensure critical tools are available (critical for fresh OS)
MISSING_TOOLS=""
for tool in python3 qrencode fbi; do
    if ! command -v $tool >/dev/null 2>&1; then
        MISSING_TOOLS="$MISSING_TOOLS $tool"
    fi
done

if [ -n "$MISSING_TOOLS" ]; then
    log 4 "Missing tools: $MISSING_TOOLS. Attempting emergency background install..."
    apt-get update -qq && apt-get install -y $MISSING_TOOLS &
fi
log 4 "Dependency check completed."

# --- STEP 6: WiFi PATIENCE ---
log 6 "Starting 15-second countdown to allow WiFi/DHCP to initialize..."
IS_CONNECTED=false

# Check for manual FORCE trigger first
if [ -f "$FORCE_FILE" ]; then
    log 6 "Force trigger found. Skipping check and starting Setup Mode."
    rm -f "$FORCE_FILE"
else
    # Gives Ethernet/DHCP 15 seconds to obtain an IP before assuming failure.
    for i in {1..15}; do
        if ping -c 1 -W 2 8.8.8.8 >/dev/null 2>&1; then
            IS_CONNECTED=true
            break
        fi
        log 6 "Attempt $i: No internet yet. Retrying..."
        sleep 1
    done
fi

# --- STEP 7: ROUTING DECISION ---
if [ "$IS_CONNECTED" = true ]; then
    log 7 "Internet reachable. Skipping setup mode and handing over to kiosk."
    touch "$HANDOFF_FILE"
    chvt 2 2>/dev/null || true
    exit 0
else
    log 7 "No internet detected after 15s. Proceeding to setup mode."
fi

# --- STEP 8: TTY SWITCH ---
log 8 "Dismissing Plymouth and activating TTY1 for display..."
plymouth quit 2>/dev/null || true
chvt 1 2>/dev/null || true
clear > /dev/tty1 2>/dev/null || true

# --- STEP 9: GUIDE DISPLAY ---
log 9 "Displaying technician setup guide on TTY1."
# Display Technician Guide on the physical screen
cat << 'EOF' > /dev/tty1

  ╔══════════════════════════════════════════════════════════╗
  ║             MAAINHOME TECHNICIAN SETUP                   ║
  ╠══════════════════════════════════════════════════════════╣
  ║                                                          ║
  ║  STEP 1: Connect your phone to: "MaainHome-Setup"        ║
  ║  STEP 2: Use Password: "maainhome2024"                  ║
  ║  STEP 3: Scan the QR Code that will appear shortly       ║
  ║          (Or browse to http://10.42.0.1:8787)            ║
  ║  STEP 4: Enter the site WiFi credentials in the UI       ║
  ║  STEP 5: A 6-digit PIN will appear on THIS screen        ║
  ║  STEP 6: Enter that PIN in the CCC for final approval    ║
  ║                                                          ║
  ║  Status: Starting Setup Hotspot...                       ║
  ╚══════════════════════════════════════════════════════════╝

EOF

log 10 "Starting WiFi provisioner for hotspot/server/QR flow."
# Kill any stale instances
pkill -f "$PROVISIONER" 2>/dev/null || true
nohup python3 "$PROVISIONER" >>"$LOGFILE" 2>>"$ERROR_LOG" &
PROV_PID=$!
RESTARTS=0

# --- STEPS 14-24: MONITOR TECHNICIAN SETUP AND CCC APPROVAL ---
log 14 "Monitoring setup. TTY1 will remain active for the technician."
while [ ! -f "$CREDENTIALS_FILE" ]; do
    # Ensure we stay on TTY1 while setup is in progress
    chvt 1 2>/dev/null || true
    
    # Check if the provisioner is still alive
    if ! kill -0 $PROV_PID 2>/dev/null; then
        log 14 "ERROR: Provisioner process terminated unexpectedly."
        echo "ERROR: Provisioner PID $PROV_PID died at $(date)" >> "$ERROR_LOG"
        RESTARTS=$((RESTARTS + 1))
        if [ "$RESTARTS" -gt 3 ]; then
            log 14 "Provisioner failed too many times. Blocking kiosk handover."
            cat << 'EOF' > /dev/tty1

  MaainHome setup failed.

  The WiFi provisioner stopped repeatedly.
  Check:
    sudo journalctl -u maainhome-provisioner -n 100
    sudo tail -n 100 /var/tmp/folder/maainhome-error.log

EOF
            exit 1
        fi
        log 14 "Restarting provisioner (attempt $RESTARTS of 3)..."
        nohup python3 "$PROVISIONER" >>"$LOGFILE" 2>>"$ERROR_LOG" &
        PROV_PID=$!
    fi
    sleep 5
done

if [ -f "$CREDENTIALS_FILE" ]; then
    log 25 "Setup complete. Final handover to kiosk mode."
    echo -e "\n\n   ✅ SETUP COMPLETE! Handing over to Kiosk..." > /dev/tty1
    sleep 15
    touch "$HANDOFF_FILE"
    log 26 "Switching to TTY2 for Openbox/Chromium kiosk launch."
    chvt 2 2>/dev/null || true
fi

exit 0
