# MaainHome Kiosk: Full Reboot Sequence (v3.0)

This document outlines the exact "Zero-Touch" flow from the moment the Kiosk is powered on.

---

### Phase 1: OS Boot & Environment (T+0s)
1. **Lubuntu 24.04 Init:** The BIOS hands over to GRUB, which boots the Linux kernel.
2. **Autologin:** The system automatically logs into the `maainhome` user (No password prompt).
3. **Openbox Start:** The window manager loads and immediately executes:
   - `~/.config/openbox/autostart` → which calls:
   - `/home/maainhome/scripts/kiosk-init.sh`

---

### Phase 2: Network & TTY Handover (T+10s)
1. **TTY Switch:** `kiosk-init.sh` executes `chvt 2` to ensure the graphical screen is active (moving away from any terminal logs on TTY1).
2. **Internet Check:** Script pings `8.8.8.8`.
3. **Fallback (If No WiFi):** 
   - A local instructions window (xterm) opens.
   - **URL (Local):** Instructions to connect to `MaainHome-Setup` hotspot.
   - **Technician Setup URL:** `http://10.42.0.1:8787/setup` (on the technician's phone).

---

### Phase 3: Registration & Activation (Zero-Touch Flow)
The script checks for `/home/maainhome/.env`. If missing:

1. **Launch Registration Script:** `kiosk-init.sh` calls `kiosk-registration.sh`.
2. **Display Premium PIN Screen:**
   - **URL (Local):** `file:///home/maainhome/kiosk_pin.html`
   - **Visual:** A high-end, premium activation screen (dark mode, gold accents, animated loader) displaying a 6-digit code.
3. **CCC Approval:** 
   - **Dashboard URL:** `https://maainhome-ccc.vercel.app`
   - Technician enters the 6-digit code in the CCC Dashboard.
4. **Approval Confirmation:** 
   - Once approved on CCC, the kiosk screen immediately transitions to a **"Station Activated!"** state.
   - It displays the assigned **Home Number** (if available).
   - **15-Second Delay:** The confirmation screen remains visible for exactly **15 seconds** with a countdown timer to ensure the technician sees the success message.
5. **Auto-Handoff:** After the 15s delay, the registration script automatically closes Chrome and exits with success.

---

### Phase 4: Maintenance, Sync & App Launch
1. **Reload Environment:** `kiosk-init.sh` reloads the new `.env` file containing the `SECURE_KEY`.
2. **App Sync:** `app-sync.sh` pulls the latest production code from Git.
3. **Production Launch:** The system launches the best available browser (Chromium or Google Chrome) in full `--kiosk` mode.
   - **Final Production URL:** `https://www.maahome.in/kiosk`
   - **Hardened Policy:** Camera/Microphone are auto-allowed, and all popups/keyrings are disabled via system policy.

---

### Summary of URLs for Maintenance
| Step | Purpose | URL |
| :--- | :--- | :--- |
| **Step 1** | WiFi Setup (Hotspot) | `http://10.42.0.1:8787/setup` |
| **Step 2** | Local Registration PIN | `file:///home/maainhome/kiosk_pin.html` |
| **Step 3** | Admin Approval | `https://maainhome-ccc.vercel.app` |
| **Step 4** | App Landing Page | `https://www.maahome.in/kiosk` |
