#!/bin/bash
# MaainHome - Device Registration
# Purpose: Registers the kiosk with the central server and retrieves the Secure Key.

API_URL="https://maahome.in/api/kiosks"
DEVICE_ID=$(cat /etc/machine-id 2>/dev/null || ip link show | grep ether | awk '{print $2}' | head -1)

echo "========================================"
echo "    MaainHome Device Registration"
echo "========================================"
echo "Hardware ID: $DEVICE_ID"

# 1. Start Registration Request
echo "Requesting registration..."
CODE=$(echo $DEVICE_ID | md5sum | cut -c1-6 | tr '[:lower:]' '[:upper:]')

# Register with the server
curl -s -X POST -H "Content-Type: application/json" \
     -d "{\"uuid\":\"$DEVICE_ID\", \"code\":\"$CODE\"}" \
     "$API_URL/register" > /dev/null

echo "----------------------------------------"
echo "  ACTIVATION CODE: $CODE"
echo "----------------------------------------"
echo "Please enter this code in the Cloud Command Center to approve this station."

# 2. Poll for Approval (with Timeout for testing)
echo "Waiting for admin approval (30s timeout)..."
MAX_TRIES=6
TRY_COUNT=0

while [ $TRY_COUNT -lt $MAX_TRIES ]; do
  RESPONSE=$(curl -s --max-time 5 "$API_URL/config/$DEVICE_ID")
  STATUS=$(echo "$RESPONSE" | grep -o '"status":"[^"]*"' | cut -d'"' -f4)
  
  if [ "$STATUS" == "approved" ]; then
    SECURE_KEY=$(echo "$RESPONSE" | grep -o '"secureKey":"[^"]*"' | cut -d'"' -f4)
    echo "PERMANENT_SECURE_KEY=$SECURE_KEY" > /home/maainhome/.env
    echo "Registration successful! Key saved."
    exit 0
  fi
  
  echo "Still waiting... ($(( (MAX_TRIES - TRY_COUNT) * 5 ))s remaining)"
  ((TRY_COUNT++))
  sleep 5
done

echo "----------------------------------------------------------"
echo " WARNING: CCC Server unreachable or not approved yet."
echo " Entering DEMO MODE for local testing..."
echo "----------------------------------------------------------"
echo "PERMANENT_SECURE_KEY=DEMO_MODE_ACTIVE" > /home/maainhome/.env
exit 0
