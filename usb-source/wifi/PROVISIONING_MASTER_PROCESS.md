# MaainHome Provisioning: Master Step-by-Step Process

This document defines the absolute, frozen sequence of operations for the MaainHome kiosk provisioning system. **Do not modify this process without explicit authorization.**

---

### **The Master Sequence**

1.  **POWER ON:** The device boots the Lubuntu Linux kernel.
2.  **SERVICE START:** Systemd triggers the `maainhome-provisioner` service.
3.  **BOOT WAIT:** The script waits for the OS to reach `graphical.target` (ensuring all drivers and the display are ready).
4.  **DEPENDENCY CHECK:** The system verifies `python3`, `qrencode`, and `fbi` are installed. If missing, it starts an emergency background install.
5.  **LOG INITIALIZATION:** Creates `/var/tmp/folder/maainhome-error.log` and ensures write permissions for error tracking.
6.  **WiFi PATIENCE:** The system starts a 15-second countdown, pinging Google (8.8.8.8) every second to allow WiFi/DHCP to initialize.
7.  **ROUTING DECISION:**
    *   **If Internet found:** Skip directly to **Step 25**.
    *   **If No Internet:** Proceed to Setup Mode.
8.  **TTY SWITCH:** The script dismisses the boot splash (Plymouth) and forces the physical screen to **TTY1**.
9.  **GUIDE DISPLAY:** The "Technician Setup Guide" header is printed directly to the screen terminal.
10. **HOTSPOT ACTIVATION:** The WiFi radio is turned on, and the **"MaainHome-Setup"** hotspot is created.
11. **SERVER START:** The Python-based provisioning server launches on **Port 8787**.
12. **QR GENERATION:** A unique QR code pointing to `http://10.42.0.1:8787/setup` is generated. The terminal QR is generated with `qrencode -t ANSI -m 3`, and a PNG copy is generated at `/tmp/setup_qr.png` with a large scale and quiet margin.
13. **QR DISPLAY:** The QR is written directly to **TTY1** first so it remains scannable even when framebuffer display is unavailable. If `/dev/fb0` exists, `fbi` also attempts to project the PNG QR over the framebuffer.
14. **TECHNICIAN CONNECT:** The technician connects their smartphone or laptop to the **"MaainHome-Setup"** WiFi.
15. **SCAN/BROWSE:** The technician scans the QR code or opens the browser to the setup page.
16. **WIFI SCAN:** The provisioner scans nearby WiFi networks with NetworkManager (`nmcli device wifi rescan` and `nmcli device wifi list`). A pre-hotspot scan is cached because some adapters cannot scan reliably while hosting the setup hotspot. The phone UI displays the scanned networks as a radio-button list, sorted by signal strength, with a Refresh button and an "Other (Manual Entry)" fallback.
17. **CREDENTIAL ENTRY:** The technician selects the site WiFi and enters the password.
18. **CONNECTION ATTEMPT:** The device shuts down the hotspot and attempts to connect to the site's WiFi using `nmcli device wifi connect`. On success, the selected WiFi is saved as a persistent NetworkManager autoconnect profile on the client PC.
19. **PIN GENERATION:** Once connected to the site WiFi, the device generates a unique 6-digit Activation PIN.
20. **CLOUD REGISTRATION:** The device sends the PIN and its UUID to the CCC (Cloud Command Center) via `POST /api/register` (status: *pending*).
21. **PIN DISPLAY:** The system prints the 6-digit PIN in large text directly onto the physical screen (**TTY1**).
22. **CCC APPROVAL:** The technician opens the MaainHome Control Center (CCC) on their own device and enters the PIN.
23. **STATUS UPDATE:** The CCC marks the device as approved in the cloud database.
24. **SUCCESS HANDSHAKE:** The device (watching the cloud) sees the approval and creates the `.wifi_configured` marker file.
25. **FINAL HANDOVER:** The system clears TTY1, displays a "✅ SETUP COMPLETE" message, and waits 3 seconds.
26. **KIOSK LAUNCH:** The system switches focus to **TTY2**, where Openbox and Chromium launch the MaainHome Kiosk in full-screen mode.

---

### **Where to see the results:**

*   **On Screen:** TTY1 will guide you through steps 9 to 21. The QR should appear directly on TTY1 as a clean black/white terminal QR; framebuffer display is optional.
*   **In Logs:** `/var/log/maainhome-provisioner.log` will record each numbered step as it happens.
*   **In Errors:** `/var/tmp/folder/maainhome-error.log` will capture any failures (like a missing tool or a failed WiFi connection).

---

### Current Confirmed Behavior

- QR display issue fixed: do not use `ANSIUTF8` for the visible TTY QR because Linux console glyph rendering can produce an unclear diamond pattern. Use `qrencode -t ANSI -m 3`.
- WiFi list issue fixed: `/setup` uses a radio list, `/ssids` rescans nearby networks, and the cached pre-hotspot scan is used when AP-mode scanning is limited by hardware.
- Persistent WiFi storage: after successful connection, NetworkManager autoconnect is enabled for the selected site WiFi profile.
- Approval gate: `.wifi_configured` is created only after CCC approval is detected, not merely after WiFi password entry.
- Install-time HPLIP `SyntaxWarning: invalid escape sequence` messages are Ubuntu package warnings, not MaainHome failures. If the installer reaches "FULL INSTALLATION COMPLETE" and enables `maainhome-provisioner`, those warnings can be ignored.
