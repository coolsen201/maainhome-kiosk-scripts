# Mistakes Made by AI Agent

The following mistakes were identified during the creation of the USB installer script:

1.  **Case-Sensitivity Oversight**:
    - **Mistake**: The script looked for `EFI/BOOT/grub.cfg` (all caps).
    - **Reality**: The Lubuntu 24.04 USB uses `EFI/boot` (lowercase). In Linux, these are different paths.

2.  **Strict File Check**:
    - **Mistake**: Used `if [ -f "$GRUB_CFG" ]; then` before writing the configuration.
    - **Reality**: If the configuration file didn't already exist on the EFI partition, the script would skip writing the custom logic entirely. It should have been created regardless.

3.  **Missing Mandatory Files**:
    - **Mistake**: The script didn't create an empty `meta-data` file.
    - **Reality**: Lubuntu's autoinstall process requires both `user-data` and `meta-data` files to function properly.

4.  **Fragile Partition Targeting**:
    - **Mistake**: The logic for identifying the EFI partition was based on sorting the output of `lsblk`.
    - **Reality**: This can fail if the partition numbering or ordering is not what the script expects (e.g., if there are pre-existing partitions).

5.  **GPT PMBR Size Mismatch (Legacy Mistake)**:
    - **Mistake**: The script didn't account for the fact that burning a small ISO (e.g., Lubuntu) to a larger USB drive leaves the GPT partition table in a mismatched state (the secondary header is not at the end of the disk).
    - **Reality**: This caused `fdisk` and `parted` to throw "partition range" and "offset" errors, preventing the creation of new partitions until `fdisk` was explicitly used to fix the table.

6.  **Incomplete Partition Table Refresh**:
    - **Mistake**: The script was trying to format partitions (`mkfs.vfat`) immediately after creating them without ensuring the kernel had finished re-scanning the partition table.
    - **Reality**: This often led to "device not found" or "resource busy" errors. The fix was to use `partprobe` and a `sleep` command to let the OS catch up.

7.  **Overwriting Instead of Merging**:
    - **Mistake**: The script's `grub.cfg` update logic was trying to find an existing file and failed if it was missing or had a different casing.
    - **Reality**: It should have been designed to *ensure* the file exists with the correct content, rather than assuming it's already there to be modified.

## Current Lessons Added From Provisioning Fixes

8.  **Unclear TTY QR Rendering**:
    - **Mistake**: The visible QR used `qrencode -t ANSIUTF8`, which can render as a diamond-like pattern on Linux TTY and become hard to scan.
    - **Reality**: The visible TTY QR should use `qrencode -t ANSI -m 3`. The PNG QR at `/tmp/setup_qr.png` and `fbi` display are useful, but the TTY QR must be reliable by itself.

9.  **WiFi Scan Regression**:
    - **Mistake**: The setup page drifted to a simple dropdown and did not preserve the earlier radio-list scan behavior.
    - **Reality**: `/setup` must show nearby WiFi networks as radio rows, `/ssids` must refresh the scan, and `Other (Manual Entry)` must remain available.

10. **Scanning Only After Hotspot Start**:
    - **Mistake**: Relying only on scans while hosting `MaainHome-Setup` can fail on adapters that cannot scan well in AP mode.
    - **Reality**: Cache one scan before hotspot startup, then expose `/ssids` for refresh attempts.

11. **Creating Setup Marker Too Early**:
    - **Mistake**: Treating WiFi password acceptance as complete provisioning.
    - **Reality**: `/home/maainhome/.wifi_configured` must be created only after CCC approval.

12. **Mistaking System Package Warnings For MaainHome Failures**:
    - **Mistake**: Treating HPLIP `SyntaxWarning: invalid escape sequence` messages during package install as fatal.
    - **Reality**: Those warnings come from Ubuntu system packages. If the installer reaches `FULL INSTALLATION COMPLETE` and enables the provisioner service, they are not a MaainHome blocker.
