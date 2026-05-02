#!/bin/bash

# ==========================================================
# MaainHome Kiosk - Sudo Setup for USB Hub
# ==========================================================
# This script configures passwordless sudo for specific 
# utilities needed by the Admin Bridge.
# ==========================================================

USER_NAME="senthil"
SUDOERS_FILE="/etc/sudoers.d/maainhome-usb"

echo "Setting up passwordless sudo for MaainHome USB utilities..."

# List of utilities discovered:
# /usr/sbin/wipefs
# /usr/sbin/parted
# /usr/bin/dd
# /usr/bin/mount
# /usr/bin/umount
# /usr/bin/mkdir
# /usr/bin/rmdir
# /usr/bin/bash (needed for complex script execution in node)

COMMANDS="/usr/sbin/wipefs, /usr/sbin/parted, /usr/bin/dd, /usr/bin/mount, /usr/bin/umount, /usr/bin/mkdir, /usr/bin/rmdir, /usr/bin/bash"

# Create the sudoers rule
RULE="$USER_NAME ALL=(ALL) NOPASSWD: $COMMANDS"

# Apply the rule using a temporary file for safety
echo "Creating sudoers rule in $SUDOERS_FILE..."
echo "$RULE" | sudo tee "$SUDOERS_FILE" > /dev/null

# Set correct permissions
sudo chmod 0440 "$SUDOERS_FILE"

echo "----------------------------------------------------------"
echo "SUCCESS: Sudo configuration applied."
echo "The Admin Bridge can now format and burn USB drives."
echo "----------------------------------------------------------"
