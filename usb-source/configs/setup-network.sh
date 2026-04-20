#!/bin/bash
# MaainHome - Network Setup Utility
# Purpose: Ensures internet connectivity via WiFi QR or manual selection.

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

# 1. Try QR Scan first (High Speed)
if [ -f "$SCRIPTS_DIR/scan-wifi-qr.sh" ]; then
    echo "Standard Step: Please show the WiFi QR code to the camera."
    $SCRIPTS_DIR/scan-wifi-qr.sh
    if [ $? -eq 0 ]; then
        echo "Connected successfully via QR."
        exit 0
    fi
fi

# 2. Fallback to Manual List
echo "QR Scan failed or skipped. Scanning for available networks..."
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
