#!/bin/bash
# ==========================================================
# MaainHome Kiosk - Boot Initialization Orchestrator v3.0
# ==========================================================
# Full startup sequence:
#   1. Switch to graphical TTY (in case provisioner was on TTY1)
#   2. Wait for internet (WiFi provisioner handles hotspot setup)
#   3. If registered → validate remote approval (optional, non-blocking)
#   4. Sync latest app from git
#   5. Start Cloudflare tunnel (if configured)
#   6. Launch Chromium in kiosk mode
#
# FIRST BOOT: No .env file exists → launch Chromium directly.
#             The React app handles registration + approval.
# ==========================================================

SCRIPTS_DIR="/home/maainhome/scripts"
ENV_FILE="/home/maainhome/.env"
APP_DIR="/home/maainhome/app"
CCC_BASE_URL="https://maainhome-ccc.vercel.app"

log() { echo "[$(date '+%H:%M:%S')] $*"; }

# Ensure we have a display for any graphical tools
export DISPLAY=:0
export XAUTHORITY=/home/maainhome/.Xauthority


# ─── Browser Detection ──────────────────────────────────
if command -v chromium-browser >/dev/null 2>&1; then
    BROWSER="chromium-browser"
elif command -v google-chrome >/dev/null 2>&1; then
    BROWSER="google-chrome"
elif command -v chromium >/dev/null 2>&1; then
    BROWSER="chromium"
else
    log "ERROR: No supported browser found (chromium-browser, google-chrome, or chromium)"
    exit 1
fi
log "Using browser: $BROWSER"

# ─── STEP 0: Switch to graphical TTY ─────────────────────
# The WiFi provisioner uses TTY1 for the QR code display.
# We must switch back to TTY2 (the X session) for Chromium.
log "Step 0: Switching to graphical display (TTY2)..."
chvt 2 2>/dev/null || true

# ─── STEP 1: Wait for Internet ───────────────────────────
log "Step 1: Checking internet connection..."
# Wait a few seconds for networking to stabilize after handover
sleep 5

INTERNET_WAIT=0
while ! ping -c 1 -W 2 8.8.8.8 >/dev/null 2>&1; do
    INTERNET_WAIT=$((INTERNET_WAIT + 1))
    
    # Only show instructions if we've failed for at least 15 seconds (5 attempts)
    if [ $INTERNET_WAIT -eq 5 ]; then
        log "No internet after 15s. Showing instructions while provisioner runs..."
        # Show a non-blocking info screen on the display
        xterm -fullscreen -title "MaainHome Setup" \
              -bg black -fg red -fs 16 \
              -e "
echo ''
echo '  ╔════════════════════════════════════════════╗'
echo '  ║         MaainHome - WiFi Setup             ║'
echo '  ╠════════════════════════════════════════════╣'
echo '  ║                                            ║'
echo '  ║  1. On your phone/laptop:                  ║'
echo '  ║     Connect to WiFi: MaainHome-Setup       ║'
echo '  ║     Password: maainhome2024                ║'
echo '  ║                                            ║'
echo '  ║  2. Open browser and go to:               ║'
echo '  ║     http://10.42.0.1:8787/setup            ║'
echo '  ║                                            ║'
echo '  ║  3. Select your WiFi and enter password    ║'
echo '  ║                                            ║'
echo '  ╚════════════════════════════════════════════╝'
echo ''
echo '  Waiting for network to stabilize...'
echo '  (If you just entered credentials, please wait 30 seconds)'
sleep 20
" 2>/dev/null || true
    fi
    sleep 3
    log "Still waiting for internet... (attempt $INTERNET_WAIT)"
done
log "✅ Internet connected."

# ─── STEP 2: Handle Registration ─────────────────────────
# On FIRST BOOT there is no .env file.
if [ ! -f "$ENV_FILE" ]; then
    log "No .env file found → First boot or unregistered device."
    log "Running registration flow..."
    
    if [ -f "${SCRIPTS_DIR}/kiosk-registration.sh" ]; then
        # Run registration and WAIT for it to finish (exit 0)
        bash "${SCRIPTS_DIR}/kiosk-registration.sh"
        
        # After registration finishes, we need to reload the .env
        if [ -f "$ENV_FILE" ]; then
            log "Registration successful. Loading new .env..."
            set -a
            source "$ENV_FILE" 2>/dev/null || true
            set +a
        else
            log "ERROR: Registration finished but no .env was created. Retrying..."
            exec bash "$0" # Restart the whole init script
        fi
    else
        log "ERROR: kiosk-registration.sh not found! Launching app in guest mode..."
    fi
else
    log "Step 2: .env found → loading keys..."
    # Safely load .env
    set -a
    source "$ENV_FILE" 2>/dev/null || true
    set +a
    log "Loaded .env. KIOSK_UUID=${KIOSK_UUID:0:8}..."

    # Optional remote approval check
    if [ -n "$KIOSK_UUID" ]; then
        log "Checking remote approval status..."
        STATUS_JSON=$(curl -s --max-time 8 "${CCC_BASE_URL}/api/status?uuid=${KIOSK_UUID}" 2>/dev/null || echo "")
        REMOTE_STATUS=$(echo "$STATUS_JSON" | grep -o '"status":"[^"]*"' | cut -d'"' -f4)
        log "Remote status: ${REMOTE_STATUS:-unknown}"

        if [ "$REMOTE_STATUS" = "disabled" ]; then
            log "Device is DISABLED by CCC. Removing registration and restarting..."
            rm -f "$ENV_FILE"
            exec bash "$0"
        fi
    fi
fi


# ─── STEP 3: Sync Latest App ─────────────────────────────
log "Step 3: Syncing latest application..."
if [ -f "${SCRIPTS_DIR}/app-sync.sh" ]; then
    timeout 30 bash "${SCRIPTS_DIR}/app-sync.sh" 2>/dev/null || log "WARNING: app-sync timed out or failed, continuing..."
    log "✅ App sync done."
else
    log "WARNING: app-sync.sh not found, skipping."
fi

# ─── STEP 4: Start Cloudflare Tunnel ─────────────────────
CONFIG_FILE="/home/maainhome/.cloudflared/config.yml"
if [ -f "$CONFIG_FILE" ] && [ -x "/usr/local/bin/cloudflared" ]; then
    log "Step 4: Starting Cloudflare tunnel..."
    /usr/local/bin/cloudflared tunnel --config "$CONFIG_FILE" run &
    sleep 2
    log "✅ Cloudflare tunnel started."
else
    log "Step 4: Cloudflare not configured, skipping."
fi

# ─── STEP 5: Launch Kiosk App ────────────────────────────
log "Step 5: Launching MaainHome Station..."
sleep 2

exec "$BROWSER" \
    --kiosk \
    --no-first-run \
    --no-default-browser-check \
    --noerrdialogs \
    --disable-infobars \
    --disable-translate \
    --password-store=basic \
    --use-fake-ui-for-media-stream \
    --autoplay-policy=no-user-gesture-required \
    --disable-session-crashed-bubble \
    --disable-search-engine-choice-screen \
    --disable-features=PrivacySandboxSettings4,DbusSecretPortal,Translate \
    --no-sandbox \
    --disable-gpu \
    --test-type \
    "https://www.maahome.in/home?secure_key=${PERMANENT_SECURE_KEY}&kiosk_uuid=${KIOSK_UUID}"

