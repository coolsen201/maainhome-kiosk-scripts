#!/bin/bash
# MaainHome - Network Setup Utility
# Purpose: Ensures internet connectivity via Hotspot provisioning or manual selection.

SCRIPTS_DIR="/home/maainhome/scripts"

# Launch onscreen keyboard for touch devices if DISPLAY is available
if [ -n "$DISPLAY" ] && command -v matchbox-keyboard >/dev/null 2>&1; then
    matchbox-keyboard &
    KEYBOARD_PID=$!
    trap "kill $KEYBOARD_PID 2>/dev/null" EXIT
fi

echo "========================================"
echo "    MaainHome Network Setup"
echo "========================================"

# 1. Hotspot Provisioning (New Recommended Process)
echo "----------------------------------------"
echo "RECOMMENDED: Use the Setup Hotspot"
echo "1. Connect your phone/laptop to WiFi: 'MaainHome-Setup'"
echo "2. Open browser to: http://10.42.0.1:8787/setup"
echo "----------------------------------------"
echo "Or use manual selection below:"

# 2. Fallback to Manual List
echo "Scanning for available networks..."
# Get unique SSIDs, removing empty lines and the header
NETWORKS=$(nmcli -t -f SSID device wifi list | grep -v '^$' | sort -u)

if [ -z "$NETWORKS" ]; then
    echo "No WiFi networks found matching your criteria."
    exit 1
fi

echo "----------------------------------------"
echo "Available Networks:"
select SSID in $NETWORKS "Exit"; do
    if [ "$SSID" == "Exit" ]; then
        echo "Exiting..."
        exit 1
    elif [ -n "$SSID" ]; then
        echo "Selected: $SSID"
        break
    fi
done

read -s -p "Enter Password for $SSID: " PASS
echo ""

echo "Connecting to $SSID..."
nmcli device wifi connect "$SSID" password "$PASS"

if [ $? -eq 0 ]; then
    echo "Connected successfully to $SSID."
    exit 0
else
    echo "Connection failed. Please check credentials."
    exit 1
fi
