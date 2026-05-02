# MaainHome WiFi Provisioning System

This directory contains the boot-time WiFi provisioning system for MaainHome kiosk clients.

## Current Workflow

```text
Device boots
  -> systemd starts maainhome-provisioner
  -> boot-provisioner waits for graphical.target
  -> dependency/log checks run
  -> device waits 15 seconds for existing internet
  -> if internet exists, hand over to kiosk
  -> if no internet, switch to TTY1 setup mode
  -> start MaainHome-Setup hotspot
  -> start HTTP server on port 8787
  -> show QR for http://10.42.0.1:8787/setup
  -> technician selects site WiFi from radio list
  -> NetworkManager stores persistent site WiFi
  -> provisioner waits for DNS and retries CCC registration
  -> device shows activation PIN
  -> CCC approval creates .wifi_configured
  -> hand over to TTY2/Openbox/Chromium kiosk
```

## Files

| File | Purpose |
| --- | --- |
| `boot-provisioner.sh` | Systemd-launched boot orchestrator and TTY handoff controller |
| `provisioner.py` | Hotspot, QR display, setup web UI, WiFi connection, PIN approval watcher |
| `PROVISIONING_MASTER_PROCESS.md` | Frozen master process and expected sequence |
| `PROVISIONING_GUIDE.md` | Technician and support guide |
| `PROVISIONING.md` | Short technician handout |

## QR Display Rules

The reliable display path is the terminal QR on TTY1:

```bash
qrencode -t ANSI -m 3 "http://10.42.0.1:8787/setup"
```

The previous `ANSIUTF8` output can look unclear on Linux TTY screens. Keep `ANSI` for the visible QR.

The provisioner also generates:

```text
/tmp/setup_qr.png
```

and tries `fbi` only when `/dev/fb0` is available. `fbi` is optional; TTY QR is primary.

## WiFi Scan Rules

The setup page must show nearby networks as a radio list. The provisioner:

- scans once before starting the setup hotspot
- rescans through `/ssids` when the technician taps Refresh
- sorts networks by signal strength
- keeps `Other (Manual Entry)` for hidden SSIDs

Network scan commands:

```bash
nmcli device wifi rescan ifname <wifi-interface>
nmcli -t -f SSID,SIGNAL,SECURITY device wifi list ifname <wifi-interface>
```

## Persistent WiFi Storage

After valid credentials are submitted, NetworkManager creates or updates the site WiFi profile. The provisioner then enables:

```bash
connection.autoconnect yes
connection.autoconnect-priority 100
```

This makes the site WiFi permanent on the client PC.

Important: `/home/maainhome/.wifi_configured` is created only after CCC approval, not immediately after the WiFi password is accepted.

## Kiosk Launch URL

Openbox runs `/home/maainhome/scripts/kiosk-init.sh`, which launches:

```text
https://maainhome.vercel.app/home
```

If Chrome shows `DNS_PROBE_FINISHED_NXDOMAIN` for `www.maainhome.in`, the configured URL is stale or the custom domain DNS is missing. Use the Vercel URL above unless the custom domain is configured and resolving.

## Service

Installed unit:

```text
/etc/systemd/system/maainhome-provisioner.service
```

Expected status checks:

```bash
sudo systemctl status maainhome-provisioner
sudo journalctl -u maainhome-provisioner -b -n 100
```

## Logs

| Path | Purpose |
| --- | --- |
| `/var/log/maainhome-provisioner.log` | numbered provisioning progress |
| `/var/tmp/folder/maainhome-error.log` | failures and stderr |

## Known Non-Issue

During installation, HPLIP/Ubuntu packages can print:

```text
SyntaxWarning: invalid escape sequence
```

These are system package warnings and do not mean the MaainHome provisioning install failed.

**Status:** Production candidate after QR and WiFi-list fixes  
**Last updated:** 2026-04-30
