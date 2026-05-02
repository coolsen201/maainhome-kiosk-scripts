# MaainHome Lubuntu Client Build Guide

This is the current recommended one-USB client build process.

## Office-Side USB Preparation

Use one physical USB drive large enough for the Lubuntu ISO plus a second data partition.

From your office machine, prepare the USB like this:

```bash
cd /home/senthil/websites/maainhome.in/usb-source
sudo ./prepare-single-bootable-usb.sh /dev/sdX
```

Replace `/dev/sdX` with the real USB device.

This creates one USB with:

- the bootable Lubuntu installer
- a `MAAINHOME` partition
- the full `usb-source` toolkit
- a `README-FIRST.txt` file with the on-client steps

## Target Outcome

After setup, the client machine should behave like this:

1. Lubuntu boots directly into kiosk mode.
2. The client cannot access the normal desktop in regular use.
3. The system launches fullscreen Chromium automatically.
4. If the device is not yet approved, it shows the MaainHome activation code.
5. After approval in the Cloud Command Center, it launches the hosted MaainHome station.

## Client Build Process

### Step 1: Install Lubuntu

Install Lubuntu 24.04 on the target PC in the normal way.

### Step 2: Connect Office WiFi

Log into Lubuntu once and connect the machine to the office WiFi.

### Step 3: Run the USB Installer

After Lubuntu is installed from the same USB, log in and mount the `MAAINHOME` partition if it is not already mounted.

Then run:

```bash
cd /media/$USER/MAAINHOME/usb-source
chmod +x install-on-lubuntu-from-usb.sh
./install-on-lubuntu-from-usb.sh
```

This installer runs the full kiosk preparation automatically.

## What the Installer Configures

The installer does all of the following:

- Creates the `maainhome` kiosk user.
- Installs `openbox`, `chromium-browser`, `unclutter`, `xterm`, `curl`, `network-manager`, `qrencode`, `fbi`, and `acl`.
- Sets kiosk auto-login to the `maainhome` user.
- Starts Openbox instead of a normal desktop session.
- Launches the kiosk boot orchestrator automatically.
- Copies kiosk scripts to `/home/maainhome/scripts`.
- Installs and enables `maainhome-provisioner.service`.
- Installs the Python WiFi provisioner used for QR, hotspot, WiFi scan, and CCC approval.
- Copies a maintenance copy of `usb-source` to `/home/maainhome/usb-source`.
- Disables normal desktop interaction for the client flow.
- Keeps `Ctrl+Shift+W` as the hidden WiFi setup shortcut.

## After Installation

Reboot the machine.

On reboot, the machine should:

1. Auto-login as the kiosk user.
2. Start `maainhome-provisioner.service`.
3. If internet is available, hand over to kiosk mode.
4. If internet is not available, show a QR on TTY1 for `http://10.42.0.1:8787/setup`.
5. Let the technician select nearby site WiFi from a radio-list UI and enter the password.
6. Save that WiFi permanently in NetworkManager.
7. Show a PIN after site WiFi connects.
8. Launch the hosted station after CCC approval.

## WiFi Provisioning Flow

The current flow is documented in:

- `wifi/PROVISIONING_MASTER_PROCESS.md`
- `wifi/PROVISIONING_GUIDE.md`
- `wifi/README-PROVISIONER.md`

Important current behavior:

- QR display uses `qrencode -t ANSI -m 3` for a clean TTY QR.
- A PNG QR is also generated at `/tmp/setup_qr.png` and displayed with `fbi` when framebuffer support exists.
- `/setup` shows nearby WiFi as a radio list, sorted by signal strength.
- `/ssids` refreshes the network list.
- NetworkManager stores the selected site WiFi as a persistent autoconnect profile.
- `/home/maainhome/.wifi_configured` is created only after CCC approval.

## Approval Flow

1. Device boots and checks internet.
2. If needed, WiFi setup opens.
3. Device registers with CCC.
4. Kiosk shows a 6-digit activation code.
5. Admin approves the device in MaainHome CCC.
6. Device receives approval and launches:

```text
https://maainhome.vercel.app/home
```

## Reapproval and Expiry

If approval expires or the device is disabled in CCC, the kiosk clears the old registration and shows a clear on-screen message explaining that fresh approval is required.

## Software Updates

There are two update types in the current design.

### 1. Hosted application updates

The kiosk launches the hosted URL:

```text
https://maainhome.vercel.app/home
```

So normal UI and application updates are server-side. You deploy the web app once, and devices load the new version automatically the next time they open or refresh the page. No USB step is needed for that.

### 2. Device script updates

The kiosk also runs `app-sync.sh` during boot. That script now downloads the latest `usb-source` toolkit directly from:

```text
https://github.com/coolsen201/maainhome/archive/refs/heads/main.tar.gz
```

It verifies that the required kiosk files exist in the downloaded archive before replacing local copies.

This means:

- if you update kiosk shell scripts in GitHub and push to `main`, devices pick up those script updates on boot
- if you update only the hosted web app, devices do not need a local reinstall

### Reboot strategy

If you want a device to apply newly downloaded kiosk boot scripts immediately, reboot it once. For hosted app UI updates, reboot is usually not required.

## Hidden Support Shortcut

To reopen WiFi setup on the kiosk machine:

```text
Ctrl + Shift + W
```

## Non-Blocking Install Warnings

During package installation, Ubuntu/HPLIP may print warnings such as:

```text
SyntaxWarning: invalid escape sequence
```

These come from system packages under `/usr/share/hplip/...`, not MaainHome. They are not a blocker if the installer reaches `FULL INSTALLATION COMPLETE` and `maainhome-provisioner` is enabled.
