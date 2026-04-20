#!/bin/bash
# ==========================================================
# MaainHome Kiosk - WiFi Setup Wrapper
# ==========================================================
# Checks internet on boot. If not connected, launches the
# interactive WiFi selector. Blocks until connected.
# ==========================================================

WIFI_SCRIPT="/home/maainhome/scripts/setup-network.sh"
MAX_RETRIES=10

check_internet() {
    ping -c 1 -W 5 8.8.8.8 > /dev/null 2>&1
}

echo "Checking internet connectivity..."

if check_internet; then
    echo "✅ Already connected to internet. Continuing..."
    exit 0
fi

echo "No internet detected. Launching WiFi setup..."

for attempt in $(seq 1 $MAX_RETRIES); do
    echo "Attempt $attempt of $MAX_RETRIES..."

    # Launch WiFi setup in a fullscreen terminal
    xterm -fullscreen \
          -title "MaainHome - Connect to WiFi" \
          -bg black -fg white -fs 14 \
          -e "bash ${WIFI_SCRIPT}"

    # Give it a moment to connect
    sleep 3

    if check_internet; then
        echo "✅ Internet connected successfully."
        exit 0
    fi

    echo "Still not connected. Retrying WiFi setup..."
done

echo "❌ Failed to connect to internet after $MAX_RETRIES attempts."
exit 1
