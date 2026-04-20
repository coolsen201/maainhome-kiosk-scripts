#!/bin/bash
# ==========================================================
# MaainHome Kiosk - Registration & PIN Approval Screen
# ==========================================================
# Runs on first boot (when no .env / secure_key exists).
# 1. Generates a UUID and 6-digit PIN
# 2. Registers with the CCC API
# 3. Shows the PIN fullscreen and polls for admin approval
# 4. On approval: saves SECURE_KEY and APPROVED_UNTIL to .env and exits
# ==========================================================

CCC_BASE_URL="https://maainhome-ccc.vercel.app"
ENV_FILE="/home/maainhome/.env"
UUID_FILE="/home/maainhome/.uuid"
POLL_INTERVAL=5
REAPPROVAL_REASON_FILE="/tmp/maainhome_reapproval_reason"

REAPPROVAL_REASON=""
REAPPROVAL_BANNER=""
REAPPROVAL_SUBTITLE="Show this code to your administrator to activate this station."

if [ -f "$REAPPROVAL_REASON_FILE" ]; then
  REAPPROVAL_REASON=$(cat "$REAPPROVAL_REASON_FILE")
  rm -f "$REAPPROVAL_REASON_FILE"
fi

case "$REAPPROVAL_REASON" in
  approval_expired)
    REAPPROVAL_BANNER="Approval expired. This station needs fresh approval from the Control Center."
    REAPPROVAL_SUBTITLE="Your previous approval period has ended. Share this new code with the administrator to continue."
    ;;
  disabled)
    REAPPROVAL_BANNER="This station was disabled from the Control Center."
    REAPPROVAL_SUBTITLE="Ask the administrator to review and approve this station again using the new code below."
    ;;
  not_found|missing_registration)
    REAPPROVAL_BANNER="This station needs to be registered again."
    REAPPROVAL_SUBTITLE="Share this code with the administrator to reconnect this station to the system."
    ;;
esac

# ── Generate or load UUID ──────────────────────────────────
if [ -f "$UUID_FILE" ]; then
    KIOSK_UUID=$(cat "$UUID_FILE")
else
    KIOSK_UUID=$(cat /proc/sys/kernel/random/uuid)
    echo "$KIOSK_UUID" > "$UUID_FILE"
fi

# ── Generate 6-digit PIN ───────────────────────────────────
PIN=$(shuf -i 100000-999999 -n 1)

echo "================================================"
echo "  MaainHome Kiosk Registration"
echo "  UUID: $KIOSK_UUID"
echo "  PIN:  $PIN"
echo "================================================"

# ── Register with CCC ──────────────────────────────────────
echo "Registering with Cloud Command Center..."
RESPONSE=$(curl -s -X POST "${CCC_BASE_URL}/api/register" \
    -H "Content-Type: application/json" \
    -d "{\"uuid\":\"${KIOSK_UUID}\",\"pin\":\"${PIN}\"}")

echo "Registration response: $RESPONSE"

# ── Show PIN Fullscreen (HTML in Chromium) ─────────────────
# Create a temporary HTML file with the PIN displayed prominently
HTML_FILE="/home/maainhome/kiosk_pin.html"
cat > "$HTML_FILE" << PINHTML
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
  <title>MaainHome - Activation</title>
  <style>
    * { margin: 0; padding: 0; box-sizing: border-box; }
    body {
      background: #0a0a0f;
      color: #fff;
      font-family: 'Outfit', 'Segoe UI', sans-serif;
      height: 100vh;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      text-align: center;
    }
    .logo { font-size: 2rem; font-weight: 600; color: #ffd700; margin-bottom: 2rem; }
    h1 { font-size: 1.4rem; color: #aaa; margin-bottom: 3rem; font-weight: 300; }
    .pin-box {
      background: linear-gradient(135deg, #1a1a2e, #16213e);
      border: 2px solid #ffd700;
      border-radius: 20px;
      padding: 3rem 5rem;
      box-shadow: 0 0 60px rgba(255, 215, 0, 0.15);
    }
    .pin-label { font-size: 1rem; color: #888; margin-bottom: 1rem; letter-spacing: 2px; text-transform: uppercase; }
    .pin { font-size: 5rem; font-weight: 700; letter-spacing: 1rem; color: #ffd700; }
    .subtitle { margin-top: 3rem; font-size: 1rem; color: #666; }
    .banner {
      margin-bottom: 2rem;
      max-width: 900px;
      padding: 1rem 1.4rem;
      border-radius: 16px;
      background: rgba(255, 215, 0, 0.08);
      border: 1px solid rgba(255, 215, 0, 0.35);
      color: #ffe082;
      font-size: 1rem;
      line-height: 1.5;
    }
    .spinner {
      margin-top: 2rem;
      width: 40px; height: 40px;
      border: 3px solid #333;
      border-top: 3px solid #ffd700;
      border-radius: 50%;
      animation: spin 1s linear infinite;
      display: inline-block;
    }
    @keyframes spin { to { transform: rotate(360deg); } }
  </style>
</head>
<body>
  <div class="logo">MaainHome</div>
  <h1>Waiting for Admin Activation</h1>
  ${REAPPROVAL_BANNER:+<div class="banner">${REAPPROVAL_BANNER}</div>}
  <div class="pin-box">
    <div class="pin-label">Your Activation Code</div>
    <div class="pin">${PIN}</div>
  </div>
  <p class="subtitle">${REAPPROVAL_SUBTITLE}</p>
  <div class="spinner"></div>
</body>
</html>
PINHTML

# Launch Chromium in kiosk mode showing the PIN screen (background)
# --disable-gpu and --no-sandbox are required for VirtualBox and some kiosk environments
chromium-browser \
    --noerrdialogs \
    --disable-infobars \
    --disable-gpu \
    --no-sandbox \
    --test-type \
    --kiosk \
    "file://${HTML_FILE}" &
CHROMIUM_PID=$!


# ── Poll for Approval ──────────────────────────────────────
echo "Polling for admin approval (every ${POLL_INTERVAL}s)..."
while true; do
    POLL=$(curl -s "${CCC_BASE_URL}/api/status?uuid=${KIOSK_UUID}")
    STATUS=$(echo "$POLL" | grep -o '"status":"[^"]*"' | cut -d'"' -f4)

    if [ "$STATUS" = "approved" ]; then
        SECURE_KEY=$(echo "$POLL" | grep -o '"secure_key":"[^"]*"' | cut -d'"' -f4)
      APPROVED_UNTIL=$(echo "$POLL" | grep -o '"expires_at":"[^"]*"' | cut -d'"' -f4)
        echo "✅ Approved! Secure key received."

        # Save to .env
        echo "PERMANENT_SECURE_KEY=${SECURE_KEY}" > "$ENV_FILE"
        echo "KIOSK_UUID=${KIOSK_UUID}" >> "$ENV_FILE"
      echo "APPROVED_UNTIL=${APPROVED_UNTIL}" >> "$ENV_FILE"

        # Kill PIN screen
        kill "$CHROMIUM_PID" 2>/dev/null
        wait "$CHROMIUM_PID" 2>/dev/null

        echo "Device registered. Proceeding to app..."
        exit 0
    fi

      if [ "$STATUS" = "disabled" ]; then
        echo "⛔ Device disabled before activation. Restarting registration flow..."
        rm -f "$ENV_FILE"
        kill "$CHROMIUM_PID" 2>/dev/null
        wait "$CHROMIUM_PID" 2>/dev/null
        exit 1
      fi

    echo "Status: ${STATUS}. Waiting..."
    sleep "$POLL_INTERVAL"
done
