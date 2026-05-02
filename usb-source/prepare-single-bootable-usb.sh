#!/bin/bash
# ==========================================================
# MaainHome - Prepare Single Bootable Client USB
# ==========================================================
# This creates one physical USB that contains:
# 1. Bootable Lubuntu installer
# 2. A MAAINHOME data partition with the full usb-source toolkit
# ==========================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BURN_SCRIPT="$SCRIPT_DIR/burn-iso.sh"
INJECT_SCRIPT="$SCRIPT_DIR/create-installer-usb.sh"
USB_DEV="$1"

if [ -z "$USB_DEV" ]; then
    echo "Usage: sudo ./prepare-single-bootable-usb.sh /dev/sdX"
    echo ""
    echo "Available USB drives:"
    lsblk -o NAME,SIZE,MODEL,TRAN | grep usb || true
    exit 1
fi

[ "$(id -u)" -eq 0 ] || { echo "Run this as root: sudo ./prepare-single-bootable-usb.sh /dev/sdX"; exit 1; }

echo "=========================================================="
echo "  MaainHome - One USB Builder"
echo "=========================================================="
echo "This will create one USB with:"
echo "  - Lubuntu boot installer"
echo "  - MAAINHOME data partition"
echo "  - usb-source toolkit for post-install kiosk setup"
echo ""

bash "$BURN_SCRIPT" "$USB_DEV"

echo ""
echo "Unplug the USB, wait 3 seconds, plug it back in, then press Enter to continue."
read -r

bash "$INJECT_SCRIPT" "$USB_DEV"

echo ""
echo "SUCCESS: single bootable MaainHome USB is ready."
echo "Client flow: boot USB -> install Lubuntu -> log in -> run usb-source/install-on-lubuntu-from-usb.sh -> reboot"
