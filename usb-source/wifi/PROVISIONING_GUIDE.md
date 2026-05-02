# MaainHome WiFi Provisioning Guide

This guide documents the current kiosk WiFi provisioning flow used by `usb-source/wifi/provisioner.py` and `usb-source/wifi/boot-provisioner.sh`.

## Technician Flow

1. Power on the client PC.
2. Wait for the setup screen on TTY1.
3. Scan the QR code shown on the monitor, or manually open:

```text
http://10.42.0.1:8787/setup
```

4. Connect the phone/laptop to:

```text
SSID: MaainHome-Setup
Password: maainhome2024
```

5. On the setup page, select the target site WiFi from the radio-button list.
6. Enter the target site WiFi password.
7. Press `Connect Device`.
8. Wait for the 6-digit activation PIN on the client PC screen. After WiFi connects, DNS/cloud registration can take a few seconds; the provisioner retries before failing.
9. Enter that PIN in the MaainHome CCC.
10. After CCC approval, the client creates `/home/maainhome/.wifi_configured` and hands over to kiosk mode.

## What the Setup Page Must Show

- A radio-button list of nearby WiFi networks.
- Signal values next to each SSID, for example `BIPARD (100)`.
- `Other (Manual Entry)` for hidden or unlisted SSIDs.
- A `Refresh` button that calls `/ssids` and rescans.
- A password field and `Connect Device` button.

The WiFi list is produced by NetworkManager:

```bash
nmcli device wifi rescan ifname <wifi-interface>
nmcli -t -f SSID,SIGNAL,SECURITY device wifi list ifname <wifi-interface>
```

The provisioner also performs one scan before starting the `MaainHome-Setup` hotspot because some WiFi adapters cannot scan reliably while they are in AP mode.

## Persistence

When the technician submits credentials, the device runs:

```bash
nmcli device wifi connect "<SSID>" password "<PASSWORD>" ifname <wifi-interface>
```

After a successful connection, the active NetworkManager profile is changed to:

```bash
connection.autoconnect yes
connection.autoconnect-priority 100
```

This stores the selected site WiFi permanently on the client PC. The `.wifi_configured` marker is still created only after CCC approval, not immediately after password entry.

## DNS and Cloud Registration

After the site WiFi connects, the provisioner waits for DNS resolution before registering the activation PIN with the CCC (Cloud Command Center at `maainhome-ccc.vercel.app`). This prevents a false failure when NetworkManager reports WiFi connected before DNS is ready.

The provisioner retries CCC registration several times. A log entry like this means WiFi worked but DNS/cloud was not ready yet:

```text
CCC registration attempt 1 failed: ...
```

If internet works after reboot but registration did not finish, force provisioning again:

```bash
sudo rm -f /home/maainhome/.wifi_configured
sudo touch /home/maainhome/.force_provision
sudo reboot
```

## Kiosk URL

The kiosk launch URL is:

```text
https://maainhome.vercel.app/home
```

Do not use `https://www.maainhome.in/home` unless DNS for that domain is configured. Chrome error `DNS_PROBE_FINISHED_NXDOMAIN` means the domain does not resolve, not that WiFi failed.

## QR Display

The QR code points to:

```text
http://10.42.0.1:8787/setup
```

The visible QR on TTY1 is generated with:

```bash
qrencode -t ANSI -m 3 "http://10.42.0.1:8787/setup"
```

Do not use `ANSIUTF8` for the visible TTY QR. On the Linux console it can render as a diamond-like pattern that is hard to scan.

A PNG QR is also generated at:

```text
/tmp/setup_qr.png
```

If `/dev/fb0` exists, `fbi` attempts to display the PNG QR over the framebuffer. The TTY QR is the primary reliable display path.

## Useful Endpoints

| Endpoint | Purpose |
| --- | --- |
| `/setup` | Main technician UI |
| `/ssids` | JSON WiFi scan result and UI refresh source |
| `/connect` | Accepts selected SSID and password |
| `/status` | Current provisioning status and activation PIN |

## Logs

```bash
sudo systemctl status maainhome-provisioner
sudo journalctl -u maainhome-provisioner -b -n 100
sudo tail -f /var/log/maainhome-provisioner.log
sudo tail -f /var/tmp/folder/maainhome-error.log
```

## Reset Provisioning

```bash
sudo rm -f /home/maainhome/.wifi_configured
sudo rm -f /home/maainhome/.force_provision
sudo reboot
```

To force setup even if internet is present:

```bash
sudo touch /home/maainhome/.force_provision
sudo reboot
```

## Install Warnings

During package installation, Ubuntu/HPLIP may print warnings like:

```text
SyntaxWarning: invalid escape sequence
```

These warnings come from system packages under `/usr/share/hplip/...`, not MaainHome. If the installer reaches `FULL INSTALLATION COMPLETE` and `maainhome-provisioner` is enabled, the warnings are not a blocker.

**Last updated:** 2026-04-30
