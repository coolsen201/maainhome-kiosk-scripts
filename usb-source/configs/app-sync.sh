#!/bin/bash
# MaainHome - Device Script Synchronization
# Purpose: Downloads the latest kiosk toolkit from GitHub and refreshes local scripts.

set -e

SCRIPT_DIR="/home/maainhome/scripts"
TOOLKIT_DIR="/home/maainhome/usb-source"
DOWNLOAD_URL="https://github.com/coolsen201/maainhome-kiosk-scripts/archive/refs/heads/main.tar.gz"
TMP_DIR="$(mktemp -d)"
ARCHIVE_FILE="$TMP_DIR/maainhome-kiosk-scripts-main.tar.gz"
EXTRACT_DIR="$TMP_DIR/extract"
SOURCE_DIR="$EXTRACT_DIR/maainhome-kiosk-scripts-main/usb-source"

cleanup() {
	rm -rf "$TMP_DIR"
}

trap cleanup EXIT

echo "Checking for kiosk toolkit updates from GitHub..."

mkdir -p "$SCRIPT_DIR" "$TOOLKIT_DIR" "$EXTRACT_DIR"

if ! curl -fsSL "$DOWNLOAD_URL" -o "$ARCHIVE_FILE"; then
	echo "GitHub sync skipped: download failed."
	exit 0
fi

if ! tar -xzf "$ARCHIVE_FILE" -C "$EXTRACT_DIR"; then
	echo "GitHub sync skipped: archive extraction failed."
	exit 0
fi

for required in \
	"$SOURCE_DIR/prepare-kiosk.sh" \
	"$SOURCE_DIR/install-on-lubuntu-from-usb.sh" \
	"$SOURCE_DIR/configs/kiosk-init.sh" \
	"$SOURCE_DIR/configs/kiosk-registration.sh" \
	"$SOURCE_DIR/scan-wifi-qr.sh"
do
	if [ ! -f "$required" ]; then
		echo "GitHub sync skipped: required file missing: $required"
		exit 0
	fi
done

rsync -a --delete --exclude 'mnt_iso' --exclude 'mnt_master' --exclude '*.iso' "$SOURCE_DIR/" "$TOOLKIT_DIR/"
rsync -a "$SOURCE_DIR/configs/"*.sh "$SCRIPT_DIR/"
cp "$SOURCE_DIR/scan-wifi-qr.sh" "$SCRIPT_DIR/"
chmod +x "$SCRIPT_DIR/"*.sh
chown -R maainhome:maainhome "$SCRIPT_DIR" "$TOOLKIT_DIR"

echo "Kiosk toolkit updated from GitHub."
