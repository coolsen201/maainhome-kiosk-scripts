#!/bin/bash
# ==========================================================
# MaainHome Kiosk - Boot Initialization Orchestrator v2.0
# ==========================================================
# Full startup sequence:
#   1. Ensure internet (WiFi prompt if needed)
#   2. If not registered → show PIN screen, wait for approval
#   3. Sync latest app from git
#   4. Start Cloudflare tunnel (if configured)
#   5. Launch Chromium in kiosk mode
# ==========================================================

SCRIPTS_DIR="/home/maainhome/scripts"
ENV_FILE="/home/maainhome/.env"
APP_DIR="/home/maainhome/app"
CCC_BASE_URL="https://maainhome-ccc.vercel.app"
REAPPROVAL_REASON_FILE="/tmp/maainhome_reapproval_reason"

log() { echo "[$(date '+%H:%M:%S')] $*"; }

clear_registration() {
    rm -f "$ENV_FILE"
}

set_reapproval_reason() {
    echo "$1" > "$REAPPROVAL_REASON_FILE"
}

approval_expired_locally() {
    if [ -z "$APPROVED_UNTIL" ]; then
        return 1
    fi

    now_epoch=$(date -u +%s)
    expiry_epoch=$(date -u -d "$APPROVED_UNTIL" +%s 2>/dev/null || echo 0)
    [ "$expiry_epoch" -gt 0 ] && [ "$now_epoch" -ge "$expiry_epoch" ]
}

validate_remote_approval() {
    if [ -z "$KIOSK_UUID" ]; then
        set_reapproval_reason "missing_registration"
        return 1
    fi

    STATUS_JSON=$(curl -s --max-time 10 "${CCC_BASE_URL}/api/status?uuid=${KIOSK_UUID}")
    REMOTE_STATUS=$(echo "$STATUS_JSON" | grep -o '"status":"[^"]*"' | cut -d'"' -f4)

    if [ "$REMOTE_STATUS" = "approved" ]; then
        REMOTE_EXPIRES=$(echo "$STATUS_JSON" | grep -o '"expires_at":"[^"]*"' | cut -d'"' -f4)
        if [ -n "$REMOTE_EXPIRES" ]; then
            sed -i '/^APPROVED_UNTIL=/d' "$ENV_FILE" 2>/dev/null || true
            echo "APPROVED_UNTIL=${REMOTE_EXPIRES}" >> "$ENV_FILE"
            export APPROVED_UNTIL="$REMOTE_EXPIRES"
        fi
        return 0
    fi

    if [ "$REMOTE_STATUS" = "disabled" ] || [ "$REMOTE_STATUS" = "not_found" ]; then
        if [ "$REMOTE_STATUS" = "disabled" ]; then
            set_reapproval_reason "disabled"
        else
            set_reapproval_reason "not_found"
        fi
        return 1
    fi

    return 0
}

# ─── STEP 1: Ensure Internet ───────────────────────────────
log "Step 1: Checking internet connection..."
bash "${SCRIPTS_DIR}/wifi-setup.sh"
if [ $? -ne 0 ]; then
    log "ERROR: Cannot connect to internet. Cannot proceed."
    # Show error screen
    xterm -fullscreen -title "MaainHome - No Internet" \
          -bg black -fg red -fs 16 \
          -e "echo 'ERROR: No internet connection. Please press Ctrl+Shift+W to setup WiFi.'; sleep 9999"
    exit 1
fi
log "✅ Internet connected."

# ─── STEP 2: Check Registration ───────────────────────────
log "Step 2: Checking device registration..."
if [ ! -f "$ENV_FILE" ] || ! grep -q "PERMANENT_SECURE_KEY" "$ENV_FILE"; then
    log "Device not registered. Starting PIN registration flow..."
    bash "${SCRIPTS_DIR}/kiosk-registration.sh"
    if [ $? -ne 0 ]; then
        log "ERROR: Registration failed."
        exit 1
    fi
fi

# Load keys
export $(grep -v '^#' "$ENV_FILE" | xargs)
log "✅ Device registered. Key loaded: ${PERMANENT_SECURE_KEY:0:8}..."

if approval_expired_locally; then
    log "Approval expired locally. Clearing stored registration and restarting approval flow..."
    set_reapproval_reason "approval_expired"
    clear_registration
    exec bash "${SCRIPTS_DIR}/kiosk-init.sh"
fi

if ! validate_remote_approval; then
    log "Remote approval is no longer valid. Clearing stored registration and restarting approval flow..."
    clear_registration
    exec bash "${SCRIPTS_DIR}/kiosk-init.sh"
fi

# ─── STEP 3: Sync Latest App ──────────────────────────────
log "Step 3: Syncing latest application..."
if [ -f "${SCRIPTS_DIR}/app-sync.sh" ]; then
    bash "${SCRIPTS_DIR}/app-sync.sh"
    log "✅ App sync complete."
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
    log "Step 4: Cloudflare not configured, skipping tunnel."
fi

# ─── STEP 5: Launch Kiosk App ────────────────────────────
log "Step 5: Launching MaainHome Station..."
# Wait a moment for any local server to start
sleep 3

exec chromium-browser \
    --noerrdialogs \
    --disable-infobars \
    --disable-translate \
    --no-first-run \
    --fast \
    --disable-gpu \
    --no-sandbox \
    --test-type \
    --kiosk \
    "https://www.maahome.in/home?secure_key=${PERMANENT_SECURE_KEY}&kiosk_uuid=${KIOSK_UUID}"

