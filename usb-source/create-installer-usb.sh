#!/bin/bash
# MaainHome - Stage 2: Inject MaainHome scripts + patch GRUB for auto-install
# Usage: sudo ./create-installer-usb.sh /dev/sdX
#
# Pre-requisite: Run burn-iso.sh first, then UNPLUG + REPLUG the USB before this.

USB_DEV="$1"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIGS_SOURCE="$SCRIPT_DIR/configs"
USB_SOURCE_ROOT="$SCRIPT_DIR"

if [ -z "$USB_DEV" ]; then
    echo "Usage: sudo ./create-installer-usb.sh /dev/sdX"
    echo ""
    echo "Available drives:"
    lsblk -o NAME,SIZE,LABEL,FSTYPE,TRAN
    exit 1
fi

echo "=========================================================="
echo "  MaainHome - Stage 2: Injecting Scripts + Patching GRUB"
echo "=========================================================="
echo ""
lsblk -o NAME,SIZE,LABEL,FSTYPE "$USB_DEV"
echo ""

# ============================================================
# Validate partitions exist
# ============================================================
ISO_PART="${USB_DEV}1"
EFI_PART="${USB_DEV}2"

if [ ! -b "$ISO_PART" ] || [ ! -b "$EFI_PART" ]; then
    echo "ERROR: Expected partitions ${USB_DEV}1 and ${USB_DEV}2 not found."
    echo "Did you run burn-iso.sh and then UNPLUG + REPLUG the USB?"
    echo ""
    lsblk "$USB_DEV"
    exit 1
fi

# ============================================================
# STEP 1: Unmount any existing mounts
# ============================================================
echo "[1/4] Unmounting any existing mounts..."
for part in $(lsblk -rn -o NAME "$USB_DEV" | grep "^$(basename "$USB_DEV")[0-9]"); do
    sudo umount "/dev/$part" 2>/dev/null && echo "  Unmounted /dev/$part" || true
done

# ============================================================
# STEP 2: Create MAAINHOME data partition (sdb3)
# ============================================================
echo ""
echo "[2/4] Creating MAAINHOME data partition..."

# Check if sdb3 already exists (from a previous Stage 2 run)
if [ -b "${USB_DEV}3" ]; then
    echo "  Partition ${USB_DEV}3 already exists. Wiping and reformatting..."
    sudo wipefs -a "${USB_DEV}3" || true
else
    echo "  Adding new partition in free space..."
    # Use sgdisk for clean GPT partition creation (more reliable than fdisk on hybrid ISOs)
    sudo sgdisk --new=3:0:0 --typecode=3:0700 --change-name=3:"MAAINHOME" "$USB_DEV"
    # Force kernel to recognize the new partition without re-reading the whole table
    sudo partx -u "$USB_DEV" 2>/dev/null || sudo partprobe "$USB_DEV" 2>/dev/null || true
    sleep 3
fi

echo "  Formatting ${USB_DEV}3 as FAT32..."
sudo mkfs.vfat -F 32 -n "MAAINHOME" "${USB_DEV}3"
echo "  Done: ${USB_DEV}3 formatted as FAT32 MAAINHOME"

# ============================================================
# STEP 3: Copy MaainHome configs to MAAINHOME partition
# ============================================================
echo ""
echo "[3/4] Copying MaainHome toolkit to MAAINHOME partition..."

MAAINHOME_MOUNT="/tmp/maainhome_data"
sudo rm -rf "$MAAINHOME_MOUNT"
mkdir -p "$MAAINHOME_MOUNT"
sudo mount "${USB_DEV}3" "$MAAINHOME_MOUNT"

sudo mkdir -p "$MAAINHOME_MOUNT/usb-source"
sudo rsync -a \
    --exclude 'mnt_iso' \
    --exclude 'mnt_master' \
    --exclude '*.iso' \
    --exclude '.git' \
    "$USB_SOURCE_ROOT/" "$MAAINHOME_MOUNT/usb-source/"
sudo find "$MAAINHOME_MOUNT/usb-source" -type f -name '*.sh' -exec chmod +x {} \;

cat << 'EOF' | sudo tee "$MAAINHOME_MOUNT/README-FIRST.txt" > /dev/null
MaainHome Single USB Setup
==========================

After Lubuntu finishes installing and you log in:

1. Connect office WiFi.
2. Open Terminal.
3. Run:

   cd /media/$USER/MAAINHOME/usb-source
   chmod +x install-on-lubuntu-from-usb.sh
   ./install-on-lubuntu-from-usb.sh

4. Reboot.

The kiosk will then auto-start fullscreen and register with CCC.
EOF

sync
sudo umount "$MAAINHOME_MOUNT"
echo "  Done: MaainHome toolkit copied."

# ============================================================
# STEP 4: Write our custom GRUB config to the EFI partition
# ============================================================
echo ""
echo "[4/4] Writing custom GRUB config to EFI partition ($EFI_PART)..."

EFI_MOUNT="/tmp/maainhome_efi"
sudo rm -rf "$EFI_MOUNT"
mkdir -p "$EFI_MOUNT"

if ! sudo mount "$EFI_PART" "$EFI_MOUNT"; then
    echo "  ERROR: Could not mount EFI partition $EFI_PART!"
    exit 1
fi

echo "  EFI partition mounted. Current contents:"
find "$EFI_MOUNT" -type f | sed 's/^/    /'

# Get UUID of the ISO partition (sdb1) — contains /casper/vmlinuz
ISO_UUID=$(sudo blkid -s UUID -o value "$ISO_PART" 2>/dev/null || true)
echo "  ISO partition UUID: $ISO_UUID"

# The Lubuntu 24.04 grubx64.efi reads grub.cfg from /boot/grub/grub.cfg
# on the EFI partition (it falls back to its search path if not found on ISO).
# We write to BOTH known paths to guarantee it is found.
GRUB_CFG_CONTENT="set default=0
set timeout=3

# Search for the ISO partition by UUID (contains /casper/)
search --no-floppy --set=root --fs-uuid $ISO_UUID

menuentry \"MaainHome Automated Kiosk Install\" {
    set gfxpayload=keep
    linux /casper/vmlinuz boot=casper quiet splash autoinstall ds=nocloud\;s=/cdrom/configs/ ---
    initrd /casper/initrd
}

menuentry \"Manual Install (GUI Fallback)\" {
    set gfxpayload=keep
    linux /casper/vmlinuz boot=casper quiet splash ---
    initrd /casper/initrd
}"

# Write to /EFI/boot/grub.cfg (same dir as grubx64.efi)
sudo mkdir -p "$EFI_MOUNT/EFI/boot"
echo "$GRUB_CFG_CONTENT" | sudo tee "$EFI_MOUNT/EFI/boot/grub.cfg" > /dev/null
echo "  -> Written: $EFI_MOUNT/EFI/boot/grub.cfg"

# Write to /boot/grub/grub.cfg (path GRUB searches in its prefix)
sudo mkdir -p "$EFI_MOUNT/boot/grub"
echo "$GRUB_CFG_CONTENT" | sudo tee "$EFI_MOUNT/boot/grub/grub.cfg" > /dev/null
echo "  -> Written: $EFI_MOUNT/boot/grub/grub.cfg"

echo ""
echo "  Verifying written files:"
find "$EFI_MOUNT" -name "grub.cfg" | sed 's/^/    /'
echo "  grub.cfg content preview:"
cat "$EFI_MOUNT/EFI/boot/grub.cfg" | sed 's/^/    /'

sync
sudo umount "$EFI_MOUNT"
sudo umount /tmp/iso_check 2>/dev/null || true

# ============================================================
# Final summary
# ============================================================
echo ""
echo "  Final USB partition layout:"
lsblk -o NAME,SIZE,LABEL,FSTYPE "$USB_DEV"
echo ""
echo "=========================================================="
echo "  SUCCESS! USB is ready."
echo ""
echo "  GRUB configs written to EFI partition:"
echo "    /EFI/boot/grub.cfg"
echo "    /boot/grub/grub.cfg"
echo ""
echo "  Auto-install will start in 3 seconds on next boot."
echo "  (A 'Manual Install' fallback option is also available)"
echo "=========================================================="

