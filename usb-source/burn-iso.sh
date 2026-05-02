#!/bin/bash
# MaainHome - Stage 1: Burn Lubuntu ISO to USB
# Usage: sudo ./burn-iso.sh /dev/sdX
#
# What this does:
#   1. Wipes the USB completely
#   2. Burns the Lubuntu ISO fresh using dd
#
# After this completes:
#   --> UNPLUG and REPLUG the USB, then run:
#   --> sudo ./create-installer-usb.sh /dev/sdX

USB_DEV="$1"
ISO_FILE="./lubuntu-24.04.3-desktop-amd64.iso"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ISO_PATH="$SCRIPT_DIR/lubuntu-24.04.3-desktop-amd64.iso"

if [ -z "$USB_DEV" ]; then
    echo "Usage: sudo ./burn-iso.sh /dev/sdX"
    echo ""
    echo "Available USB drives:"
    lsblk -o NAME,SIZE,MODEL,TRAN | grep "usb"
    exit 1
fi

if [ ! -f "$ISO_PATH" ]; then
    echo "ERROR: ISO not found at $ISO_PATH"
    exit 1
fi

echo "=========================================================="
echo "  MaainHome - Stage 1: Burning Lubuntu ISO to USB"
echo "=========================================================="
echo ""
echo "  USB Device : $USB_DEV"
echo "  ISO File   : $ISO_PATH"
echo "  ISO Size   : $(du -h "$ISO_PATH" | cut -f1)"
echo ""
echo "  !! THIS WILL WIPE $USB_DEV COMPLETELY !!"
echo ""
read -p "  Type YES to confirm: " CONFIRM
if [[ "${CONFIRM^^}" != "YES" ]]; then
    echo "Aborted."
    exit 1
fi

# Step 1: Unmount all partitions
echo ""
echo "[1/3] Unmounting all partitions on $USB_DEV..."
for part in $(lsblk -rn -o NAME "$USB_DEV" | grep "^$(basename "$USB_DEV")[0-9]"); do
    sudo umount "/dev/$part" 2>/dev/null || true
done

# Step 2: Wipe all filesystem signatures
echo "[2/3] Wiping existing filesystem signatures..."
sudo wipefs -a "$USB_DEV"

# Step 3: Burn ISO with dd
echo "[3/3] Burning ISO to $USB_DEV (this will take several minutes)..."
echo "      Progress:"
sudo dd if="$ISO_PATH" of="$USB_DEV" bs=4M status=progress oflag=sync
echo ""
echo "Syncing..."
sync

echo ""
echo "=========================================================="
echo "  Stage 1 COMPLETE - ISO burned successfully!"
echo ""
echo "  !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"
echo "  !! IMPORTANT: UNPLUG the USB, wait 3 seconds,      !!"
echo "  !! then REPLUG it before running Stage 2.          !!"
echo "  !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"
echo ""
echo "  Then run:  sudo ./create-installer-usb.sh $USB_DEV"
echo "=========================================================="
