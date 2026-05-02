#!/usr/bin/env python3
"""
MaainHome WiFi Provisioner v3.1
Flow: 
1. Boot -> Hotspot "MaainHome-Setup" + Display QR Code.
2. Technician scans QR -> Premium Web UI.
3. Technician enters WiFi credentials -> Recorded.
4. Client connects to WiFi -> Generates 6-Digit Pin.
5. Client registers Pin with CCC -> Displays on screen.
6. CCC Approves Pin -> Client Redirects to Pairing.
"""

import json
import subprocess
import threading
import time
import sys
import os
import re
import random
import requests
import html
import socket
from urllib.parse import urlparse
from http.server import HTTPServer, BaseHTTPRequestHandler
from pathlib import Path

# Configuration
PORT = 8787
HOTSPOT_SSID = "MaainHome-Setup"
HOTSPOT_PASS = "maainhome2024"
TIMEOUT_MINUTES = 30
CREDENTIALS_FILE = "/home/maainhome/.wifi_configured"
CCC_BASE_URL = "https://maainhome-ccc.vercel.app"

# State
global_state = {
    "status": "init", # init, ready, connecting, waiting_approval, approved, failed
    "hotspot_ip": "10.42.0.1",
    "message": "Initializing System...",
    "connected_ssid": None,
    "ssids": [],
    "pin": None,
    "pin_id": None
}

def log(msg):
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", file=sys.stderr, flush=True)

def show_tty(lines):
    # Kill any background image viewer (fbi) to reveal terminal text
    run_cmd("killall fbi 2>/dev/null || true")
    try:
        with open("/dev/tty1", "w", encoding="utf-8", errors="ignore") as tty:
            tty.write("\033c") # Clear screen
            tty.write("\n")
            for line in lines:
                tty.write(f"  {line}\n")
    except Exception as e:
        log(f"TTY1 update failed: {e}")

def run_cmd(cmd, timeout=15):
    try:
        p = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout.strip(), p.stderr.strip()
    except subprocess.TimeoutExpired:
        return -1, "", "timeout"
    except Exception as e:
        return -1, "", str(e)

def run_args(args, timeout=15):
    try:
        p = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout.strip(), p.stderr.strip()
    except subprocess.TimeoutExpired:
        return -1, "", "timeout"
    except Exception as e:
        return -1, "", str(e)

def generate_pin():
    return "".join([str(random.randint(0, 9)) for _ in range(6)])

def wait_for_dns(host, timeout_seconds=60):
    deadline = time.time() + timeout_seconds
    last_error = None
    while time.time() < deadline:
        try:
            socket.gethostbyname(host)
            return True
        except OSError as e:
            last_error = e
            time.sleep(2)
    log(f"DNS did not become ready for {host}: {last_error}")
    return False

def register_pin_with_ccc(pin, device_uuid):
    """Register a PIN + UUID with the CCC (Cloud Command Center).
    Returns the UUID on success, None on failure."""
    ccc_host = urlparse(CCC_BASE_URL).hostname or "maainhome-ccc.vercel.app"
    wait_for_dns(ccc_host, timeout_seconds=60)
    try:
        url = f"{CCC_BASE_URL}/api/register"
        data = {
            "uuid": device_uuid,
            "pin": pin
        }
        for attempt in range(1, 7):
            try:
                r = requests.post(url, json=data, timeout=10)
                if r.status_code == 200:
                    res = r.json()
                    if res.get("success"):
                        log(f"CCC registration successful: status={res.get('status')}, uuid={res.get('uuid')}")
                        # If auto-approved, return the secure_key immediately
                        if res.get("status") == "approved" and res.get("secure_key"):
                            global_state['auto_approved'] = True
                            global_state['secure_key'] = res['secure_key']
                        return res.get("uuid", device_uuid)
                    else:
                        log(f"CCC registration attempt {attempt}: {res.get('error', 'unknown error')}")
                else:
                    log(f"CCC registration attempt {attempt} failed with HTTP {r.status_code}: {r.text[:200]}")
            except Exception as e:
                log(f"CCC registration attempt {attempt} failed: {e}")
            time.sleep(5)
        return None
    except Exception as e:
        log(f"CCC registration failed: {e}")
        return None

def check_approval_status(device_uuid):
    """Poll the CCC /api/status endpoint to check if the device is approved."""
    try:
        url = f"{CCC_BASE_URL}/api/status?uuid={device_uuid}"
        r = requests.get(url, timeout=5)
        if r.status_code == 200:
            data = r.json()
            if data.get("status") == "approved":
                # Store secure_key for .env generation
                if data.get("secure_key"):
                    global_state['secure_key'] = data['secure_key']
                if data.get("home_number"):
                    global_state['home_number'] = data['home_number']
                return True
        return False
    except Exception:
        return False

def show_qr_on_screen(url):
    """Show the setup QR on TTY1, with framebuffer image as an enhancement."""
    # Plymouth is already quit by boot-provisioner.sh (as root) before this runs.
    qr_path = "/tmp/setup_qr.png"
    tty_path = "/dev/tty1"

    log(f"[STEP 12] Generating QR code for {url}")
    code, ansi_qr, err = run_args(["qrencode", "-t", "ANSI", "-m", "3", url], timeout=10)
    if code == 0 and ansi_qr:
        try:
            with open(tty_path, "w", encoding="utf-8", errors="ignore") as tty:
                tty.write("\033c")
                tty.write("\n")
                tty.write("  MAAINHOME TECHNICIAN SETUP\n")
                tty.write("  Scan this QR code to open WiFi setup\n\n")
                tty.write(ansi_qr)
                tty.write("\n\n")
                tty.write(f"  URL: {url}\n")
                tty.write(f"  WiFi: {HOTSPOT_SSID}\n")
                tty.write(f"  Password: {HOTSPOT_PASS}\n\n")
                tty.write("  Waiting for technician to enter site WiFi credentials...\n")
            log("[STEP 13] Terminal QR displayed on TTY1.")
        except Exception as e:
            log(f"[STEP 13] Failed to write terminal QR to TTY1: {e}")
    else:
        log(f"[STEP 12] Terminal QR generation failed: {err}")

    code, out, err = run_args(["qrencode", "-s", "18", "-m", "4", "-o", qr_path, url], timeout=10)
    if code == 0 and os.path.exists(qr_path):
        log(f"[STEP 12] PNG QR generated at {qr_path}.")
        if os.path.exists("/dev/fb0"):
            # fbi works on framebuffer; TTY1 is already active from boot-provisioner.sh.
            threading.Thread(
                target=lambda: run_args(["fbi", "-T", "1", "-d", "/dev/fb0", "-a", "--noverbose", qr_path], timeout=3600),
                daemon=True,
            ).start()
            log("[STEP 13] Framebuffer QR display requested with fbi.")
        else:
            log("[STEP 13] /dev/fb0 not found; terminal QR remains visible.")
    else:
        log(f"[STEP 12] PNG QR generation failed: {err}")

def get_wifi_interface():
    """Find the first available wireless interface."""
    code, out, err = run_cmd("nmcli -t -f DEVICE,TYPE device")
    if code == 0:
        for line in out.split('\n'):
            if ':wifi' in line:
                iface = line.split(':')[0]
                log(f"Detected WiFi interface: {iface}")
                return iface
    log("Warning: No WiFi interface detected via nmcli. Falling back to wlan0.")
    return "wlan0" # Fallback

def split_nmcli_line(line):
    """Split nmcli -t output on unescaped colons."""
    fields = []
    current = []
    escaped = False
    for char in line:
        if escaped:
            current.append(char)
            escaped = False
        elif char == "\\":
            escaped = True
        elif char == ":":
            fields.append("".join(current))
            current = []
        else:
            current.append(char)
    fields.append("".join(current))
    return fields

def scan_wifi():
    iface = get_wifi_interface()
    ssids = []
    log(f"[STEP 16] Scanning nearby WiFi networks on {iface}...")
    run_args(["nmcli", "device", "wifi", "rescan", "ifname", iface], timeout=12)
    time.sleep(2)
    code, out, err = run_args(["nmcli", "-t", "-f", "SSID,SIGNAL,SECURITY", "device", "wifi", "list", "ifname", iface], timeout=12)
    if code == 0 and out:
        seen = set()
        for line in out.splitlines():
            parts = split_nmcli_line(line)
            if len(parts) >= 2:
                ssid = parts[0].strip()
                sig = parts[1].strip() or "0"
                security = parts[2].strip() if len(parts) >= 3 else ""
                if ssid and ssid not in seen:
                    seen.add(ssid)
                    ssids.append({"ssid": ssid, "signal": sig, "security": security})
    ssids.sort(key=lambda item: int(item["signal"]) if str(item["signal"]).isdigit() else 0, reverse=True)
    log(f"[STEP 16] Found {len(ssids)} nearby WiFi network(s).")
    return ssids

def ensure_hotspot():
    iface = get_wifi_interface()
    log(f"[STEP 10] Starting Setup Hotspot on {iface}...")
    
    # 1. Force WiFi radio on
    run_cmd("nmcli radio wifi on")
    time.sleep(1)
    
    # 2. Cleanup any existing MaainHome connections to avoid "already exists" errors
    run_cmd("nmcli connection delete 'MaainHome-Setup' 2>/dev/null || true")
    run_cmd(f"nmcli device disconnect {iface} 2>/dev/null || true")
    time.sleep(2)
    
    # 3. Attempt to start hotspot
    # Note: we use --wait 10 to give it time to initialize
    code, out, err = run_args(
        ["nmcli", "device", "wifi", "hotspot", "ifname", iface, "ssid", HOTSPOT_SSID, "password", HOTSPOT_PASS],
        timeout=20,
    )
    
    if code == 0:
        global_state['status'] = 'ready'
        log(f"[STEP 10] Hotspot active: {HOTSPOT_SSID} on {iface}")
        
        # 4. Get the actual IP address of the hotspot (usually 10.42.0.1)
        # We try a few times as it might take a second to get an IP
        for _ in range(5):
            code, out, err = run_cmd(f"ip -4 addr show {iface} | grep -oP '(?<=inet\\s)\\d+(\\.\\d+){{3}}'")
            if code == 0 and out:
                global_state['hotspot_ip'] = out.split('\n')[0].strip()
                log(f"[STEP 10] Hotspot IP detected: {global_state['hotspot_ip']}")
                return True
            time.sleep(1)
            
        log("[STEP 10] Hotspot started but IP not detected. Using default 10.42.0.1")
        global_state['hotspot_ip'] = "10.42.0.1"
        return True
        
    log(f"[STEP 10] Hotspot command failed (code {code}): {err}")
    # Fallback: try manual connection creation if the high-level 'hotspot' command failed
    log("[STEP 10] Attempting manual connection creation fallback...")
    fallback_cmd = (
        f"nmcli con add type wifi ifname {iface} con-name MaainHome-Setup autoconnect yes ssid {HOTSPOT_SSID} "
        f"802-11-wireless.mode ap 802-11-wireless.band bg ipv4.method shared "
        f"wifi-sec.key-mgmt wpa-psk wifi-sec.psk {HOTSPOT_PASS}"
    )
    run_cmd(fallback_cmd)
    code, out, err = run_cmd(f"nmcli con up MaainHome-Setup", timeout=20)
    if code == 0:
        global_state['status'] = 'ready'
        global_state['hotspot_ip'] = "10.42.0.1"
        return True

    return False

def connect_to_wifi(ssid, password):
    iface = get_wifi_interface()
    global_state['status'] = 'connecting'
    global_state['message'] = f"Connecting to {ssid}..."
    show_tty([
        "MAAINHOME WIFI SETUP",
        "",
        f"Connecting to site WiFi: {ssid}",
        "",
        "The setup hotspot will disconnect now.",
        "Please wait on this screen.",
    ])
    
    # Give the phone a moment to receive the response and show the message
    time.sleep(3)
    
    # Take down hotspot
    run_cmd("nmcli connection down 'MaainHome-Setup' 2>/dev/null || true")
    time.sleep(2)
    
    code, out, err = run_args(
        ["nmcli", "device", "wifi", "connect", ssid, "password", password, "ifname", iface],
        timeout=30,
    )
    
    if code == 0:
        log(f"Connected to {ssid}")
        code, active_name, err = run_args(["nmcli", "-t", "-f", "NAME,DEVICE", "connection", "show", "--active"], timeout=8)
        saved_connection = ssid
        if code == 0:
            for line in active_name.splitlines():
                parts = split_nmcli_line(line)
                if len(parts) >= 2 and parts[1] == iface:
                    saved_connection = parts[0]
                    break
        run_args(["nmcli", "connection", "modify", saved_connection, "connection.autoconnect", "yes"], timeout=8)
        run_args(["nmcli", "connection", "modify", saved_connection, "connection.autoconnect-priority", "100"], timeout=8)
        log(f"[STEP 18] Saved persistent WiFi connection: {saved_connection}")
        log(f"[STEP 18] Saved persistent WiFi connection: {saved_connection}")
        
        # Verify we actually have internet before declaring success
        log("Verifying internet connection...")
        internet_ok = False
        for _ in range(10):
            if run_cmd("ping -c 1 -W 2 8.8.8.8")[0] == 0:
                internet_ok = True
                break
            time.sleep(2)

        if internet_ok:
            # WiFi is now connected. We create the marker and exit.
            # kiosk-init.sh will pick up the handover.
            global_state['status'] = 'ready' 
            global_state['message'] = "WiFi Connected! Handing over to Kiosk..."
            
            show_tty([
                "MAAINHOME",
                "",
                "WiFi Connected Successfully.",
                "",
                "Starting MaainHome Station...",
            ])

            # Create the marker file that boot-provisioner.sh is waiting for
            try:
                with open(CREDENTIALS_FILE, 'w') as f:
                    f.write(json.dumps({"ssid": ssid, "connected_at": int(time.time())}))
                log(f"Created success marker: {CREDENTIALS_FILE}")
            except Exception as e:
                log(f"Error creating marker file: {e}")
            
            # Give the user 15 seconds to see the success message on TTY1
            time.sleep(15)
            run_cmd("chvt 2") # Switch to graphical display
            os._exit(0)       # Exit gracefully
        else:
            log("WiFi reported success but internet is unreachable. Retrying setup...")
            global_state['status'] = 'failed'
            global_state['message'] = "WiFi connected but no internet. Please check credentials."
            show_tty([
                "MAAINHOME WIFI SETUP",
                "",
                "Connected to WiFi but no internet access.",
                "This usually means the router is blocking access",
                "or the gateway is incorrect.",
                "",
                "Restarting setup hotspot...",
            ])
            ensure_hotspot()
            show_qr_on_screen(f"http://{global_state['hotspot_ip']}:{PORT}/setup")
            return False
    else:
        log(f"Connection failed: {err}")
        global_state['status'] = 'failed'
        global_state['message'] = f"Failed to connect to {ssid}. Restarting hotspot..."
        show_tty([
            "MAAINHOME WIFI SETUP FAILED",
            "",
            f"Could not connect to: {ssid}",
            "",
            "Most common cause: wrong WiFi password.",
            "The setup hotspot is restarting.",
            "Reconnect to MaainHome-Setup and try again.",
        ])
        ensure_hotspot()
        show_qr_on_screen(f"http://{global_state['hotspot_ip']}:{PORT}/setup")
        return False

HTML = '''<!doctype html>
<html lang="en">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>MaainHome | WiFi Provisioning</title>
    <link href="https://fonts.googleapis.com/css2?family=Outfit:wght@300;400;700&display=swap" rel="stylesheet">
    <style>
        :root {
            --primary: #6366f1;
            --secondary: #a855f7;
            --bg: #0f172a;
            --card: rgba(30, 41, 59, 0.7);
            --text: #f8fafc;
        }
        * { box-sizing: border-box; }
        body {
            font-family: 'Outfit', sans-serif;
            background: radial-gradient(circle at top right, #1e1b4b, var(--bg));
            color: var(--text);
            margin: 0;
            display: flex;
            align-items: center;
            justify-content: center;
            min-height: 100vh;
            overflow: hidden;
        }
        .container {
            width: 100%;
            max-width: 440px;
            padding: 20px;
            perspective: 1000px;
        }
        .card {
            background: var(--card);
            backdrop-filter: blur(20px);
            border: 1px solid rgba(255, 255, 255, 0.1);
            border-radius: 24px;
            padding: 40px;
            box-shadow: 0 25px 50px -12px rgba(0, 0, 0, 0.5);
            animation: fadeIn 0.8s ease-out;
        }
        @keyframes fadeIn { from { opacity: 0; transform: translateY(20px); } to { opacity: 1; transform: translateY(0); } }
        h1 { font-weight: 700; font-size: 2rem; margin: 0 0 10px; background: linear-gradient(to right, #818cf8, #c084fc); -webkit-background-clip: text; -webkit-text-fill-color: transparent; }
        p { color: #94a3b8; font-size: 0.95rem; line-height: 1.5; margin-bottom: 24px; }
        label { display: block; font-size: 0.85rem; font-weight: 600; text-transform: uppercase; letter-spacing: 0.05em; color: #64748b; margin-bottom: 8px; }
        select, input {
            width: 100%;
            background: rgba(15, 23, 42, 0.6);
            border: 1px solid rgba(255, 255, 255, 0.1);
            border-radius: 12px;
            padding: 12px 16px;
            color: white;
            font-size: 1rem;
            margin-bottom: 20px;
            transition: all 0.2s;
        }
        select:focus, input:focus { outline: none; border-color: var(--primary); box-shadow: 0 0 0 4px rgba(99, 102, 241, 0.2); }
        .btn {
            width: 100%;
            padding: 14px;
            background: linear-gradient(135deg, var(--primary), var(--secondary));
            border: none;
            border-radius: 12px;
            color: white;
            font-weight: 700;
            font-size: 1rem;
            cursor: pointer;
            transition: transform 0.2s, box-shadow 0.2s;
        }
        .btn:hover { transform: translateY(-2px); box-shadow: 0 10px 20px -5px rgba(99, 102, 241, 0.4); }
        .btn:active { transform: translateY(0); }
        .pin-container { text-align: center; }
        .pin-code { font-size: 3.5rem; font-weight: 800; letter-spacing: 0.2em; margin: 20px 0; color: #fff; text-shadow: 0 0 20px rgba(99, 102, 241, 0.5); }
        .status-dot { display: inline-block; width: 8px; height: 8px; border-radius: 50%; background: #22c55e; margin-right: 8px; animation: pulse 2s infinite; }
        @keyframes pulse { 0% { opacity: 1; transform: scale(1); } 50% { opacity: 0.5; transform: scale(1.2); } 100% { opacity: 1; transform: scale(1); } }
        .hidden { display: none; }
        .network-list {
            background: rgba(15, 23, 42, 0.45);
            border: 1px solid rgba(255, 255, 255, 0.08);
            border-radius: 12px;
            overflow: hidden;
            margin-bottom: 18px;
            max-height: 290px;
            overflow-y: auto;
        }
        .network-row {
            min-height: 56px;
            display: flex;
            align-items: center;
            justify-content: space-between;
            gap: 14px;
            padding: 12px 14px;
            border-bottom: 1px solid rgba(255, 255, 255, 0.08);
            color: #f8fafc;
            font-size: 1rem;
            font-weight: 700;
            cursor: pointer;
        }
        .network-row:last-child { border-bottom: 0; }
        .network-row input { width: 20px; height: 20px; margin: 0; accent-color: #93c5fd; flex: 0 0 auto; }
        .network-name { overflow-wrap: anywhere; line-height: 1.25; }
        .toolbar { display: flex; align-items: center; justify-content: space-between; gap: 12px; margin-bottom: 8px; }
        .refresh-btn {
            width: auto;
            padding: 7px 10px;
            border-radius: 8px;
            background: rgba(148, 163, 184, 0.14);
            color: #e2e8f0;
            border: 1px solid rgba(255, 255, 255, 0.12);
            font-size: 0.78rem;
            font-weight: 700;
        }
    </style>
</head>
<body>
    <div class="container">
        <div id="setup-view" class="card">
            <h1>MaainHome</h1>
            <p>Setup WiFi connection for this device.</p>
            <div class="toolbar">
                <label style="margin-bottom:0;">Select Network</label>
                <button class="refresh-btn" id="refresh-btn" type="button">Refresh</button>
            </div>
            <div class="network-list" id="network-list">{network_options}</div>
            <div id="manual-ssid" class="hidden">
                <label>SSID Name</label>
                <input type="text" id="custom_ssid" placeholder="Enter network name">
            </div>
            <label>Password</label>
            <input type="password" id="password" placeholder="••••••••">
            <button class="btn" id="connect-btn">Connect Device</button>
            <div id="status-msg" style="margin-top:15px; font-size:0.85rem; text-align:center; color:#94a3b8;"></div>
        </div>

        <div id="approval-view" class="card hidden">
            <h1>Activation Required</h1>
            <p>WiFi Connected. Please provide this 6-digit code to the Control Center (CCC) for approval.</p>
            <div class="pin-code" id="display-pin">------</div>
            <div style="font-size: 0.9rem; color: #94a3b8; text-align: center;">
                <span class="status-dot"></span> Waiting for approval...
            </div>
        </div>
    </div>

    <script>
        const setupView = document.getElementById('setup-view');
        const approvalView = document.getElementById('approval-view');
        const networkList = document.getElementById('network-list');
        const connectBtn = document.getElementById('connect-btn');
        const refreshBtn = document.getElementById('refresh-btn');
        const statusMsg = document.getElementById('status-msg');

        function escapeHtml(value) {
            return String(value || '').replace(/[&<>"']/g, (ch) => ({
                '&': '&amp;',
                '<': '&lt;',
                '>': '&gt;',
                '"': '&quot;',
                "'": '&#39;'
            }[ch]));
        }

        function renderNetworks(networks) {
            const rows = networks.map((item, idx) => {
                const checked = idx === 0 ? 'checked' : '';
                const safeSsid = escapeHtml(item.ssid);
                const label = escapeHtml(item.ssid) + ' (' + escapeHtml(item.signal || '0') + ')';
                return `<label class="network-row"><span class="network-name">${label}</span><input type="radio" name="ssid" value="${safeSsid}" ${checked}></label>`;
            });
            rows.push('<label class="network-row"><span class="network-name">Other (Manual Entry)</span><input type="radio" name="ssid" value="__other__"></label>');
            networkList.innerHTML = rows.join('');
            updateManualSsid();
        }

        function selectedSsid() {
            const selected = document.querySelector('input[name="ssid"]:checked');
            if (!selected) return '';
            return selected.value === '__other__' ? document.getElementById('custom_ssid').value.trim() : selected.value;
        }

        function updateManualSsid() {
            const selected = document.querySelector('input[name="ssid"]:checked');
            document.getElementById('manual-ssid').classList.toggle('hidden', !selected || selected.value !== '__other__');
        }

        networkList.addEventListener('change', updateManualSsid);

        refreshBtn.addEventListener('click', async () => {
            statusMsg.innerText = 'Scanning nearby WiFi networks...';
            refreshBtn.disabled = true;
            try {
                const r = await fetch('/ssids');
                const networks = await r.json();
                renderNetworks(networks);
                statusMsg.innerText = networks.length ? '' : 'No nearby networks found. Use manual entry.';
            } catch (e) {
                statusMsg.innerText = 'WiFi scan failed. Use manual entry.';
            } finally {
                refreshBtn.disabled = false;
            }
        });

        connectBtn.addEventListener('click', async () => {
            const ssid = selectedSsid();
            const password = document.getElementById('password').value;

            if (!ssid || !password) { statusMsg.innerText = "Please fill all fields."; return; }

            statusMsg.innerText = "Initializing connection...";
            connectBtn.disabled = true;

            try {
                const r = await fetch('/connect', {
                    method: 'POST',
                    headers: { 'Content-Type': 'application/json' },
                    body: JSON.stringify({ ssid, password })
                });
                const res = await r.json();
                if (r.ok) {
                    statusMsg.innerHTML = "<b style='color:#fbbf24'>Connecting to WiFi...</b><br>The hotspot will now disconnect.<br><b>Please look at the Kiosk Screen</b> for the activation PIN.";
                    pollStatus();
                } else {
                    statusMsg.innerText = "Error: " + (res.error || "Unknown error");
                    connectBtn.disabled = false;
                }
            } catch (e) {
                statusMsg.innerHTML = "<b style='color:#fbbf24'>Hotspot Disconnected</b><br>This is normal. The device is now connecting to site WiFi.<br><b>Please look at the Kiosk Screen</b> for the activation PIN.";
                pollStatus();
            }
        });

        async function pollStatus() {
            try {
                const r = await fetch('/status');
                const state = await r.json();

                if (state.status === 'waiting_approval' || state.status === 'approved') {
                    setupView.classList.add('hidden');
                    approvalView.classList.remove('hidden');
                    document.getElementById('display-pin').innerText = state.pin;
                    
                    if (state.status === 'approved') {
                        approvalView.innerHTML = "<h1>Approved!</h1><p>Device activated. Redirecting to MaainHome...</p>";
                        setTimeout(() => window.location.reload(), 3000);
                        return;
                    }
                } else if (state.status === 'failed') {
                    setupView.classList.remove('hidden');
                    approvalView.classList.add('hidden');
                    statusMsg.innerText = state.message || 'Connection failed. Check the password and try again.';
                    connectBtn.disabled = false;
                    return;
                }
                setTimeout(pollStatus, 3000);
            } catch (e) { setTimeout(pollStatus, 5000); }
        }
    </script>
</body>
</html>
'''

def render_network_options(ssids):
    rows = []
    for index, item in enumerate(ssids):
        ssid = item.get("ssid", "")
        signal = item.get("signal", "0")
        checked = " checked" if index == 0 else ""
        rows.append(
            '<label class="network-row">'
            f'<span class="network-name">{html.escape(ssid)} ({html.escape(str(signal))})</span>'
            f'<input type="radio" name="ssid" value="{html.escape(ssid, quote=True)}"{checked}>'
            '</label>'
        )
    rows.append(
        '<label class="network-row">'
        '<span class="network-name">Other (Manual Entry)</span>'
        '<input type="radio" name="ssid" value="__other__">'
        '</label>'
    )
    return "".join(rows)

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path in ('/', '/setup'):
            if not global_state.get('ssids'):
                global_state['ssids'] = scan_wifi()
            body = HTML.replace('{network_options}', render_network_options(global_state.get('ssids', [])))
            self.send_response(200); self.send_header('Content-Type','text/html'); self.end_headers()
            self.wfile.write(body.encode('utf-8'))
        elif self.path == '/ssids':
            scanned = scan_wifi()
            if scanned:
                global_state['ssids'] = scanned
            self.send_response(200); self.send_header('Content-Type','application/json'); self.end_headers()
            self.wfile.write(json.dumps(global_state.get('ssids', [])).encode('utf-8'))
        elif self.path == '/status':
            self.send_response(200); self.send_header('Content-Type','application/json'); self.end_headers()
            self.wfile.write(json.dumps(global_state).encode('utf-8'))
        else:
            self.send_error(404)

    def do_POST(self):
        if self.path == '/connect':
            length = int(self.headers.get('Content-Length', 0))
            data = json.loads(self.rfile.read(length).decode('utf-8'))
            ssid = data.get('ssid'); pwd = data.get('password')
            threading.Thread(target=connect_to_wifi, args=(ssid, pwd), daemon=True).start()
            self.send_response(200); self.send_header('Content-Type','application/json'); self.end_headers()
            self.wfile.write(json.dumps({'status': 'connecting'}).encode('utf-8'))

def approval_watcher():
    while True:
        if global_state['status'] == 'waiting_approval' and global_state['pin']:
            # Ensure the PIN is visible on the physical screen
            pin = global_state['pin']
            show_tty([
                "MAAINHOME ACTIVATION",
                "",
                "Site WiFi connected.",
                "Waiting for cloud registration...",
                "",
                f"PIN: {pin}",
            ])
            
            if global_state['pin_id'] and check_approval_status(global_state['pin_id']):
                global_state['status'] = 'approved'
                try:
                    Path(CREDENTIALS_FILE).parent.mkdir(parents=True, exist_ok=True)
                    with open(CREDENTIALS_FILE, 'w', encoding='utf-8') as f:
                        json.dump({
                            "ssid": global_state.get('connected_ssid'),
                            "approved_at": int(time.time()),
                            "pin_id": global_state.get('pin_id'),
                        }, f)
                    log("Approval received; WiFi marker created.")
                except Exception as e:
                    log(f"Failed to create WiFi marker: {e}")
                    time.sleep(5)
                    continue
                run_cmd("echo '\n\n   ✅ APPROVED! Starting Kiosk...\n' > /dev/tty1")
                log("Pin Approved by CCC! Exiting in 15 seconds...")
                # Give the web UI time to show the "Approved" message
                time.sleep(15)
                # Switch back to TTY2 (the X/graphical session) so Chromium is visible
                run_cmd("chvt 2")
                os._exit(0)
        time.sleep(5)

def main():
    if Path(CREDENTIALS_FILE).exists() and not os.getenv('FORCE_PROVISION'):
        log("WiFi already configured.")
        return 0

    # Cache nearby networks before AP mode starts. Some WiFi adapters cannot
    # scan reliably while hosting the setup hotspot.
    global_state['ssids'] = scan_wifi()

    if not ensure_hotspot():
        return 1

    threading.Thread(target=approval_watcher, daemon=True).start()
    server = HTTPServer(('0.0.0.0', PORT), Handler)
    log(f"[STEP 11] Setup server running on port {PORT}")

    # Show QR on local display after the HTTP server is bound.
    show_qr_on_screen(f"http://{global_state['hotspot_ip']}:{PORT}/setup")

    try:
        server.serve_forever()
    except KeyboardInterrupt: pass
    return 0

if __name__ == "__main__":
    sys.exit(main())
