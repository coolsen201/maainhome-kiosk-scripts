#!/bin/bash

# MaainHome Client Diagnostic Checklist
# Run this on the target client PC (via SSH or TTY) to diagnose the black screen.

echo "=================================================="
echo "    MaainHome Client Diagnostics Checklist        "
echo "=================================================="

check_status() {
    if [ $? -eq 0 ]; then
        echo -e "[ \033[32mOK\033[0m ] $1"
    else
        echo -e "[ \033[31mFAIL\033[0m ] $1"
        if [ -n "$2" ]; then
            echo -e "         -> $2"
        fi
    fi
}

# Ensure root privileges
if [[ $EUID -ne 0 ]]; then
   echo -e "[\033[33mWARN\033[0m] Some checks might fail if not run as root (use sudo)."
fi

echo ""
echo "--- 1. System Target Status ---"
systemctl is-active --quiet graphical.target
check_status "graphical.target is active" "System may not have reached graphical interface. (Run: systemctl status graphical.target)"

echo ""
echo "--- 2. Provisioner Service & Handoff ---"
systemctl is-active --quiet maainhome-provisioner.service
# Note: 'oneshot' services will show as 'active (exited)' or 'inactive', 
# but if it crashed it might show as 'failed'.
if systemctl is-failed --quiet maainhome-provisioner.service; then
    (exit 1)
    check_status "maainhome-provisioner.service" "Service FAILED. Check: sudo journalctl -u maainhome-provisioner.service"
else
    (exit 0)
    check_status "maainhome-provisioner.service did not fail"
fi

if [ -f "/run/maainhome/provisioner-ready" ]; then
    (exit 0)
    check_status "Provisioner handoff file exists" 
else
    (exit 1)
    check_status "Provisioner handoff file exists" "/run/maainhome/provisioner-ready is MISSING. Provisioner is stuck or hasn't finished."
fi

echo ""
echo "--- 3. Network / Internet ---"
ping -c 1 -W 2 8.8.8.8 >/dev/null 2>&1
check_status "Internet connection (ping 8.8.8.8)" "No internet connection detected."

echo ""
echo "--- 4. X11 / Openbox Process (GUI) ---"
pgrep -x Xorg >/dev/null || pgrep -x Xwayland >/dev/null
check_status "X server running" "Xorg is not running. Black screen could be due to X server failure."

pgrep -x openbox >/dev/null
check_status "Openbox window manager running" "Openbox is not running. Kiosk user session failed to start."

echo ""
echo "--- 5. Browser Process ---"
pgrep -f "chromium|google-chrome" >/dev/null
check_status "Browser is running" "No browser process found. kiosk-init.sh may have failed or hasn't started."

echo ""
echo "--- 6. Kiosk Configuration ---"
if [ -f "/home/maainhome/.env" ]; then
    (exit 0)
    check_status "Kiosk .env file exists (Registered)" 
else
    (exit 1)
    check_status "Kiosk .env file exists (Registered)" "No .env found. First boot or registration pending."
fi

if [ -f "/home/maainhome/.wifi_configured" ]; then
    (exit 0)
    check_status "WiFi configured marker exists" 
else
    (exit 1)
    check_status "WiFi configured marker exists" "/home/maainhome/.wifi_configured is MISSING."
fi

echo ""
echo "--- 7. Error Logs ---"
if [ -s "/var/tmp/folder/maainhome-error.log" ]; then
    echo -e "[\033[33mWARN\033[0m] Found errors in /var/tmp/folder/maainhome-error.log:"
    tail -n 5 /var/tmp/folder/maainhome-error.log | while read -r line; do
        echo "       $line"
    done
else
    echo -e "[ \033[32mOK\033[0m ] No errors in provisioner error log."
fi

echo ""
echo "=================================================="
echo " Troubleshooting a Black Screen:"
echo " 1. If Openbox is OK but Browser is FAIL, the app launch failed."
echo "    -> Check if kiosk-init.sh is running: ps aux | grep kiosk-init.sh"
echo "    -> Try running it manually: sudo -u maainhome DISPLAY=:0 /home/maainhome/scripts/kiosk-init.sh"
echo " 2. If 'Provisioner handoff file exists' is FAIL, Openbox is waiting for it."
echo "    -> Check provisioner logs: sudo tail -n 20 /var/log/maainhome-provisioner.log"
echo " 3. If X server is FAIL, SDDM autologin might be broken."
echo "    -> Check SDDM logs: sudo journalctl -u sddm"
echo "=================================================="
