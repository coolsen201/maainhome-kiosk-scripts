# Technician Provisioning Handout

Use this when installing a MaainHome client PC on-site.

## 1. Wait for Setup Screen

The client PC will show a QR code on the monitor if it needs WiFi setup.

The QR opens:

```text
http://10.42.0.1:8787/setup
```

If scanning fails, type the URL manually after connecting to the setup hotspot.

## 2. Connect Phone or Laptop to Setup Hotspot

```text
WiFi: MaainHome-Setup
Password: maainhome2024
```

## 3. Select Site WiFi

The setup page shows nearby WiFi networks as a radio list.

1. Select the correct site WiFi.
2. If it is not listed, use `Other (Manual Entry)`.
3. Enter the site WiFi password.
4. Press `Connect Device`.

The page has a `Refresh` button to rescan nearby WiFi networks.

## 4. Activation

After WiFi connects, the client PC shows a 6-digit PIN on the monitor. DNS/cloud registration can take a few seconds after WiFi connects; wait for the PIN/approval status on the client screen.

Enter that PIN in the MaainHome CCC. After approval, the device stores the setup marker and moves to kiosk mode.

## 5. What Gets Stored

The selected site WiFi is saved permanently in NetworkManager on the client PC with autoconnect enabled.

The marker file:

```text
/home/maainhome/.wifi_configured
```

is created only after CCC approval.

## Troubleshooting

- QR unclear: the current build uses `qrencode -t ANSI -m 3`; update `provisioner.py` if an older diamond-pattern QR appears.
- WiFi list empty: tap `Refresh`; if still empty, use `Other (Manual Entry)`.
- Wrong password: the page returns to setup and shows a failure message.
- Setup page not loading: confirm the phone is connected to `MaainHome-Setup`, then open `http://10.42.0.1:8787/setup`.
- Browser shows `DNS_PROBE_FINISHED_NXDOMAIN` for `www.maainhome.in`: WiFi is not the issue; update the kiosk URL to `https://maainhome.vercel.app/home`.

**Last updated:** 2026-04-30
