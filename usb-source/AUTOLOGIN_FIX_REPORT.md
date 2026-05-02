# MaainHome Kiosk: Autologin Diagnostic & Fix Report

## 1. The Core Issues
The autologin failure was caused by a "triple-lock" mechanism in Lubuntu 24.04:

### A. SDDM Config Precedence
Lubuntu ships a default `/etc/sddm.conf` that has `Session=Lubuntu` but missing `User=`. This master file overrides any custom drop-ins in `/etc/sddm.conf.d/`.

### B. Home Directory Permissions (750)
The kiosk user home dir was created with `750` permissions. The `sddm` user (which handles login) could not "enter" the directory to start the session, causing it to crash back to the login screen.

### C. PAM Authentication Block (The Root Cause)
The PAM configuration `/etc/pam.d/sddm` has a line for `nopasswdlogin` that is commented out by default. This makes Linux ignore the request for a passwordless login even if SDDM is configured correctly.

## 2. Definitive Fixes implemented in `prepare-kiosk.sh`

1.  **PAM Fix**: The script now uncomments the `nopasswdlogin` rule in `/etc/pam.d/sddm`.
2.  **Config Wipe**: Deletes `/etc/sddm.conf` and `/etc/sddm.conf.d/` entirely before writing a single "master" config.
3.  **Permission Hammer**: Applies `chmod 755` and `setfacl` to ensure SDDM has execute access to the kiosk home.
4.  **Order of Operations**: These permissions are re-applied at the very end of the script to ensure they aren't undone by `chown`.

## 3. How to verify
Run the script on a fresh OS, and after the "Setup Complete" message, simply reboot. It will bypass the login screen entirely.

## 4. Current Kiosk Handoff Note

The current boot flow uses `maainhome-provisioner.service` first, then hands off to Openbox/Chromium after provisioning is complete.

Openbox autostart waits for:

```text
/run/maainhome/provisioner-ready
```

This prevents Chromium from racing ahead while the technician QR/WiFi setup is active on TTY1.

Current expected behavior after autologin:

1. `maainhome-provisioner` handles WiFi setup and CCC approval if needed.
2. The provisioner creates the handoff marker.
3. Openbox starts `kiosk-init.sh`.
4. Chromium launches the MaainHome kiosk on TTY2.
