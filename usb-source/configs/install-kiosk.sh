#!/bin/bash

# ==========================================================
# MaainHome Kiosk - AUTOMATED SSD INSTALLER (Zero-Touch)
# ==========================================================
# Run this from the Installer USB to prep a new 128GB SSD.
# Purpose: Wipes internal drive, installs Base OS, and injects scripts.
# ==========================================================

TARGET_DEV="/dev/sda"
# Automatically find the USB partition with the ISO
USB_MOUNT=$(lsblk -o MOUNTPOINT,LABEL | grep "MAAINHOME" | awk '{print $1}')
ISO_IMAGE="$USB_MOUNT/../lubuntu-24.04.3-desktop-amd64.iso"
MOUNT_POINT="/tmp/target_ssd"

echo "=========================================================="
echo "      MaainHome Automated SSD Installer                "
echo "=========================================================="

# 1. Identify Target (Auto-detecting SSD/NVMe)
echo "Scanning for internal drives..."
# Prefer NVMe if it exists, otherwise use sda
if [ -b "/dev/nvme0n1" ]; then
    TARGET_DEV="/dev/nvme0n1"
elif [ -b "/dev/sda" ]; then
    TARGET_DEV="/dev/sda"
else
    # Fallback to listing and picking the first non-USB drive
    TARGET_DEV=$(lsblk -dpn -o NAME,TRAN | grep -v "usb" | head -1 | awk '{print $1}')
fi

if [ -z "$TARGET_DEV" ] || [ ! -b "$TARGET_DEV" ]; then
    echo "Error: No suitable internal SSD found!"
    exit 1
fi

echo "Installing to: $TARGET_DEV"

# 2. Wipe and Format
echo "Wiping internal drive $TARGET_DEV..."
sudo wipefs -a "$TARGET_DEV"
sudo parted -s "$TARGET_DEV" mklabel msdos
sudo parted -s "$TARGET_DEV" mkpart primary ext4 1MiB 100%

# 3. Install OS (Copying Image)
echo "Installing Base OS to SSD (This may take a few minutes)..."
# In a real scenario, you'd use 'dd' or 'rsync' from a pre-built rootfs
sudo dd if="$ISO_IMAGE" of="${TARGET_DEV}1" bs=64K status=progress conv=fsync

# 4. Inject Setup Scripts
echo "Injecting Maintenance & Registration Scripts..."
mkdir -p "$MOUNT_POINT"
sudo mount "${TARGET_DEV}1" "$MOUNT_POINT"

# Copy all scripts from USB to SSD
sudo mkdir -p "$MOUNT_POINT/home/maainhome/scripts"
sudo cp "$USB_MOUNT/scripts/"*.sh "$MOUNT_POINT/home/maainhome/scripts/"
sudo chmod +x "$MOUNT_POINT/home/maainhome/scripts"/*.sh

# Enable the Kiosk Service
sudo cp "$USB_MOUNT/configs/maainhome-kiosk.service" "$MOUNT_POINT/etc/systemd/system/"
sudo chroot "$MOUNT_POINT" systemctl enable maainhome-kiosk.service

# 5. Clean Up
sudo umount "$MOUNT_POINT"
echo "=========================================================="
echo "    SUCCESS: SSD is Ready! Remove USB and Reboot.        "
echo "=========================================================="
