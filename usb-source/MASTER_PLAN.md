# MaainHome USB Kiosk - Master Plan

This directory (`usb-source/`) is the central repository for the "Plug-and-Play" USB business model.

## Business Concept
Ship a pre-configured 128GB USB drive to customers. When plugged into a Lenovo i3 (or any compatible PC), it boots directly into the MaainHome Station app without needing Windows or any manual setup.

## Technical Components
- **OS**: Lubuntu 24.04 (Lightweight Linux).
- **Environment**: Kiosk Mode (Fullscreen, no desktop).
- **Provisioning**: `maainhome-provisioner.service` starts the QR/hotspot setup flow when internet is missing.
- **QR Setup**: TTY1 displays a clean QR for `http://10.42.0.1:8787/setup` using `qrencode -t ANSI -m 3`; framebuffer PNG display through `fbi` is optional.
- **WiFi Setup UI**: Technician selects nearby WiFi from a radio-button list, can refresh through `/ssids`, and can use manual SSID entry.
- **WiFi Persistence**: NetworkManager stores the selected site WiFi as a permanent autoconnect profile on the client PC.
- **Approval Gate**: A 6-digit PIN is registered in CCC. `.wifi_configured` is created only after CCC approval.
- **Infrastructure**: Hosted MaainHome station + CCC approval flow.
- **Admin Dashboard**: Web interface for managing USB devices and users.

## Directory Structure
- `configs/`: System configuration files (Kiosk mode, network wait).
- `wifi/`: QR, hotspot, WiFi scan, and approval provisioning system.
- `maainhome-admin.html`: Premium UI for USB creation.
- `MASTER_PLAN.md`: This file.

## Current Provisioning Source of Truth

- `wifi/PROVISIONING_MASTER_PROCESS.md`: frozen sequence.
- `wifi/PROVISIONING_GUIDE.md`: support and technician details.
- `wifi/PROVISIONING.md`: short on-site handout.
- `wifi/README-PROVISIONER.md`: implementation notes.

## Current Verified Fixes

- QR clarity fixed by avoiding `ANSIUTF8` on Linux TTY.
- WiFi radio-list UI restored on `/setup`.
- `/ssids` refresh endpoint restores nearby scan behavior.
- Persistent WiFi storage is handled by NetworkManager autoconnect.
- HPLIP `SyntaxWarning` messages during install are harmless system package warnings.
