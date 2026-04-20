#!/bin/bash

# ==========================================================
# MaainHome Kiosk - HIGH SPEED QR SCANNER (CRED-Style)
# ==========================================================
# Purpose: Scans Wi-Fi QR codes with sub-second latency.
# Optimized: Direct camera stream -> zbarcam (no disk writing).
# ==========================================================

INTERFACE="wlan0"

echo "QR_STATUS:STREAM_STARTING"

# Use zbarcam to scan directly from the video stream
# This is much faster than taking a picture and scanning it.
# --raw: only output the data
# --nodisplay: don't open a window (we are in a server/kiosk)
zbarcam --raw --nodisplay /dev/video0 2>/dev/null | while read -r QR_DATA; do
  if [ -n "$QR_DATA" ]; then
    echo "QR_STATUS:FOUND_DATA"
    
    # Parse standard WIFI QR format: WIFI:S:<SSID>;T:<TYPE>;P:<PASSWORD>;;
    SSID=$(echo "$QR_DATA" | sed -n 's/.*S:\([^;]*\).*/\1/p')
    PASS=$(echo "$QR_DATA" | sed -n 's/.*P:\([^;]*\).*/\1/p')

    if [[ -n "$SSID" && -n "$PASS" ]]; then
      echo "QR_STATUS:CONNECTING_TO:$SSID"
      
      # Use nmcli for high-speed connection
      nmcli device wifi connect "$SSID" password "$PASS" ifname "$INTERFACE"
      
      if [ $? -eq 0 ]; then
        echo "QR_STATUS:SUCCESS"
        # Optional: Flash a light or sound here
        exit 0
      else
        echo "QR_STATUS:AUTH_FAILED"
      fi
    fi
  fi
done
