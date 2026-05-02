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

# Ensure we have a display for the browser
export DISPLAY=:0
export XAUTHORITY=/home/maainhome/.Xauthority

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
CLIENT_IP=$(hostname -I | awk '{print $1}')

echo "================================================"
echo "  MaainHome Kiosk Registration"
echo "  UUID: $KIOSK_UUID"
echo "  IP:   $CLIENT_IP"
echo "  PIN:  $PIN"
echo "================================================"

# ── Register with CCC ──────────────────────────────────────
echo "Registering with Cloud Command Center..."
RESPONSE=$(curl -s -X POST "${CCC_BASE_URL}/api/register" \
    -H "Content-Type: application/json" \
    -d "{\"uuid\":\"${KIOSK_UUID}\",\"pin\":\"${PIN}\"}")

echo "Registration response: $RESPONSE"

# ── Browser Detection ──────────────────────────────────────
if command -v chromium-browser >/dev/null 2>&1; then
    BROWSER="chromium-browser"
elif command -v google-chrome >/dev/null 2>&1; then
    BROWSER="google-chrome"
elif command -v chromium >/dev/null 2>&1; then
    BROWSER="chromium"
else
    echo "ERROR: No supported browser found (chromium-browser, google-chrome, or chromium)"
    exit 1
fi

# ── Show PIN Fullscreen (HTML in Browser) ──────────────────
# Create a temporary HTML file with the PIN displayed prominently
HTML_FILE="/home/maainhome/kiosk_pin.html"
cat > "$HTML_FILE" << PINHTML
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <title>MaainHome | Activation</title>
  <link href="https://fonts.googleapis.com/css2?family=Outfit:wght@300;400;600;700&display=swap" rel="stylesheet">
  <style>
    :root {
      --primary: #ffd700;
      --primary-glow: rgba(255, 215, 0, 0.3);
      --accent: #4da6ff;
      --bg: #050508;
      --card-bg: rgba(20, 20, 35, 0.8);
    }
    * { margin: 0; padding: 0; box-sizing: border-box; }
    body {
      background: var(--bg);
      background-image: 
        radial-gradient(circle at 20% 30%, rgba(77, 166, 255, 0.05) 0%, transparent 40%),
        radial-gradient(circle at 80% 70%, rgba(255, 215, 0, 0.05) 0%, transparent 40%);
      color: #fff;
      font-family: 'Outfit', sans-serif;
      height: 100vh;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      overflow: hidden;
    }
    .container {
      max-width: 800px;
      width: 90%;
      z-index: 10;
    }
    .logo { 
      font-size: 2.5rem; 
      font-weight: 700; 
      letter-spacing: -1px;
      margin-bottom: 3rem;
      background: linear-gradient(135deg, #fff 0%, #aaa 100%);
      -webkit-background-clip: text;
      -webkit-text-fill-color: transparent;
    }
    .card {
      background: var(--card-bg);
      backdrop-filter: blur(20px);
      border: 1px solid rgba(255, 255, 255, 0.1);
      border-radius: 40px;
      padding: 4rem;
      box-shadow: 0 40px 100px rgba(0, 0, 0, 0.8);
      position: relative;
      transition: all 0.5s cubic-bezier(0.4, 0, 0.2, 1);
    }
    .card.approved {
      border-color: #22c55e;
      box-shadow: 0 0 80px rgba(34, 197, 94, 0.2);
    }
    .pin-label { 
      font-size: 0.9rem; 
      color: #888; 
      margin-bottom: 1.5rem; 
      letter-spacing: 4px; 
      text-transform: uppercase; 
      font-weight: 600;
    }
    .pin { 
      font-size: 7rem; 
      font-weight: 800; 
      letter-spacing: 1.5rem; 
      color: var(--primary); 
      text-shadow: 0 0 40px var(--primary-glow);
      margin-left: 1.5rem; /* center the letter-spacing */
    }
    .home-number-container {
      display: none;
      animation: slideUp 0.6s ease-out forwards;
    }
    .home-number { 
      font-size: 4.5rem; 
      font-weight: 800; 
      color: var(--accent);
      text-shadow: 0 0 30px rgba(77, 166, 255, 0.4);
      margin: 1rem 0;
    }
    .status-msg {
      margin-top: 3rem;
      font-size: 1.1rem;
      color: #94a3b8;
      font-weight: 400;
    }
    .banner {
      position: absolute;
      top: -20px;
      left: 50%;
      transform: translateX(-50%);
      background: #fbbf24;
      color: #000;
      padding: 0.6rem 2rem;
      border-radius: 12px;
      font-weight: 700;
      font-size: 0.9rem;
      box-shadow: 0 10px 20px rgba(0,0,0,0.3);
      white-space: nowrap;
    }
    .loader {
      display: flex;
      justify-content: center;
      gap: 8px;
      margin-top: 2rem;
    }
    .dot {
      width: 8px; height: 8px;
      background: var(--primary);
      border-radius: 50%;
      animation: bounce 1.4s infinite ease-in-out both;
    }
    .dot:nth-child(1) { animation-delay: -0.32s; }
    .dot:nth-child(2) { animation-delay: -0.16s; }
    
    @keyframes bounce {
      0%, 80%, 100% { transform: scale(0); }
      40% { transform: scale(1.0); }
    }
    @keyframes slideUp {
      from { opacity: 0; transform: translateY(20px); }
      to { opacity: 1; transform: translateY(0); }
    }
    .checkmark {
      width: 80px; height: 80px;
      margin: 0 auto 2rem;
      display: none;
    }
  </style>
</head>
<body>
  <div class="container">
    <div class="logo">MaainHome</div>
    
    <div class="card" id="main-card">
      ${REAPPROVAL_BANNER:+<div class="banner">STATION RE-ACTIVATION</div>}
      
      <div id="pin-section">
        <div class="pin-label">Activation Code</div>
        <div class="pin">${PIN}</div>
        <div class="status-msg" id="status-text">Waiting for administrator approval...</div>
      </div>

      <div id="approved-section" class="home-number-container">
        <svg class="checkmark" id="check-icon" viewBox="0 0 52 52" style="display:block;">
          <circle cx="26" cy="26" r="25" fill="none" stroke="#22c55e" stroke-width="2"/>
          <path fill="none" stroke="#22c55e" stroke-width="3" d="M14.1 27.2l7.1 7.2 16.7-16.8"/>
        </svg>
        <div class="pin-label" style="color: #22c55e;">Station Activated!</div>
        <div id="home-number-label" class="pin-label" style="margin-top:1rem; display:none;">Home Number Assigned</div>
        <div id="home-number-val" class="home-number">---</div>
        <div class="status-msg" style="color: #fff;">Redirecting to MaainHome in <span id="countdown">15</span>s...</div>
      </div>

      <div class="loader" id="status-loader">
        <div class="dot"></div>
        <div class="dot"></div>
        <div class="dot"></div>
      </div>
    </div>
    
    <p style="margin-top: 3rem; color: #444; font-size: 0.8rem; letter-spacing: 1px;">
      UUID: ${KIOSK_UUID} | IP: ${CLIENT_IP}
    </p>
  </div>

  <script>
    let countdownVal = 15;
    let isApproved = false;

    async function updateStatus() {
      if (isApproved) return;
      try {
        const res = await fetch(\`${CCC_BASE_URL}/api/status?uuid=${KIOSK_UUID}\`);
        const data = await res.json();
        
        if (data.status === 'approved') {
          isApproved = true;
          document.getElementById('main-card').classList.add('approved');
          document.getElementById('pin-section').style.display = 'none';
          document.getElementById('status-loader').style.display = 'none';
          document.getElementById('approved-section').style.display = 'block';
          
          if (data.home_number) {
            document.getElementById('home-number-label').style.display = 'block';
            document.getElementById('home-number-val').innerText = data.home_number;
          }
          
          const timer = setInterval(() => {
            countdownVal--;
            document.getElementById('countdown').innerText = countdownVal;
            if (countdownVal <= 0) clearInterval(timer);
          }, 1000);
        }
      } catch (e) { console.error(e); }
    }
    setInterval(updateStatus, 5000);
    updateStatus();
  </script>
</body>
</html>
PINHTML

# Ensure correct permissions and verify creation
if [ ! -f "$HTML_FILE" ]; then
    echo "ERROR: Failed to create $HTML_FILE. Check permissions in /home/maainhome/"
    exit 1
fi
chown maainhome:maainhome "$HTML_FILE" 2>/dev/null || true
chmod 644 "$HTML_FILE"

# Launch browser in kiosk mode showing the PIN screen
# We redirect output to /dev/null to keep the console clean
"$BROWSER" \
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
    "file://${HTML_FILE}" >/dev/null 2>&1 &

BROWSER_PID=$!

# Give the browser a moment to start and check if it's still running
sleep 2
if ! kill -0 "$BROWSER_PID" 2>/dev/null; then
    echo "⚠️ WARNING: Browser failed to start or exited immediately."
    echo "Check if X server is running on $DISPLAY"
fi

# ── Poll for Approval and Claim ──────────────────────────────────────
echo "Polling for admin approval and user claim (every ${POLL_INTERVAL}s)..."
while true; do
    POLL=$(curl -s "${CCC_BASE_URL}/api/status?uuid=${KIOSK_UUID}")
    STATUS=$(echo "$POLL" | grep -o '"status":"[^"]*"' | cut -d'"' -f4)
    USER_ID=$(echo "$POLL" | grep -o '"user_id":"[^"]*"' | cut -d'"' -f4)

    if [ "$STATUS" = "approved" ] && [ -n "$USER_ID" ]; then
        SECURE_KEY=$(echo "$POLL" | grep -o '"secure_key":"[^"]*"' | cut -d'"' -f4)
        APPROVED_UNTIL=$(echo "$POLL" | grep -o '"expires_at":"[^"]*"' | cut -d'"' -f4)
        echo "✅ Device claimed by user ${USER_ID}!"

        # Save to .env
        echo "PERMANENT_SECURE_KEY=${SECURE_KEY}" > "$ENV_FILE"
        echo "KIOSK_UUID=${KIOSK_UUID}" >> "$ENV_FILE"
        echo "APPROVED_UNTIL=${APPROVED_UNTIL}" >> "$ENV_FILE"

        echo "Waiting 25 seconds to ensure the 'Approved' screen is seen..."
        # We wait 25s here even though the HTML has a 15s countdown.
        # This buffer (10s) accounts for the polling interval (5s) and browser load time.
        sleep 25

        # Kill PIN/HomeNumber screen
        kill "$BROWSER_PID" 2>/dev/null
        wait "$BROWSER_PID" 2>/dev/null

        echo "Device registered and claimed. Proceeding to app..."
        exit 0
    elif [ "$STATUS" = "approved" ]; then
        echo "Status: Approved. Waiting for user to claim device..."
    elif [ "$STATUS" = "disabled" ]; then
        echo "⛔ Device disabled before activation. Restarting registration flow..."
        rm -f "$ENV_FILE"
        kill "$BROWSER_PID" 2>/dev/null
        wait "$BROWSER_PID" 2>/dev/null
        exit 1
    else
        echo "Status: ${STATUS}. Waiting..."
    fi
    sleep "$POLL_INTERVAL"
done
