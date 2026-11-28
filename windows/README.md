# Windows 11 alongside NixOS

This guide uses Windows 11 Home x64, a local administrator with UAC, and a separate EFI system partition (ESP) for each OS. Use [the shared-disk path](#shared-disk) for `forlorn` or [the separate-disk path](#separate-disks) for `meliora`.

## Prepare the installers

- Download [Microsoft's x64 Windows 11 ISO](https://www.microsoft.com/en-us/software-download/windows11), verify its SHA-256, and follow [Microsoft's USB instructions](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/install-windows-from-a-usb-flash-drive?view=windows-11).
- Download a [NixOS x86-64 ISO](https://nixos.org/download/#nixos-iso) and follow the [NixOS USB instructions](https://wiki.nixos.org/wiki/Installing_NixOS_from_a_USB_stick).

Once the Windows USB is ready, generate `Autounattend.xml` in its root. Run this from the repo with Python 3.9 or later, substituting your USB drive letter and names. On Linux, use `python3` and the USB mount path.

```powershell
py -3 .\windows\01-create-unattend.py E:\ --user YOUR_NAME --computer-name YOUR-PC
```

The answer file creates the account and leaves the disk, edition, and product key selection in Setup. Test local sign-in in a disposable UEFI VM with TPM 2.0 using the exact Home ISO. Stay offline through first sign-in. Then change the temporary password and remove the answer file from the USB. Setup can cache the file, so keep the temporary password unique. [Windows Setup answer files](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-setup-automation-overview?view=windows-11)

## Before booting NixOS

In Windows, check **Settings → Privacy & security → Device encryption**. If encryption is active, save the recovery key somewhere you can access from another device and verify that its key ID matches before changing any firmware settings. Keep it handy for subsequent changes to Secure Boot or the boot order. [Device Encryption](https://support.microsoft.com/en-us/windows/security/encryption/device-encryption-in-windows)

The stock NixOS installer requires Secure Boot to be disabled. Temporarily turn it off if it is active and keep the firmware in UEFI mode. After both systems boot and Limine is signed, follow the [Secure Boot setup below](#boot-and-recovery) to turn it back on. [NixOS installation guide](https://wiki.nixos.org/wiki/NixOS_Installation_Guide)

## Shared disk

**Fresh layout** · Windows ESP → MSR → C: → WinRE → Linux ESP → Linux LUKS root → optional encrypted share.

1. Back up the disk. Install Windows first when starting fresh. Boot the Windows USB in UEFI mode and identify the target by model and capacity before changing partitions. Reserve space after the Windows partitions for Linux and the optional share. Keep WinRE immediately after Windows on a fresh layout. To add NixOS beside an existing Windows install, use [Disk Management to shrink C:](https://learn.microsoft.com/en-us/windows-server/storage/disk-management/shrink-a-basic-volume) and preserve the existing ESP, MSR, and recovery partition. [UEFI partition layout](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/configure-uefigpt-based-hard-drive-partitions?view=windows-11)
2. Confirm Windows boots and `reagentc /info` reports WinRE enabled. Complete the [firmware and recovery-key steps](#before-booting-nixos), then boot the NixOS USB in UEFI mode. Follow the [shared-disk NixOS install instructions](../README.md#install-nixos) for `forlorn` and use only unallocated space for the Linux partitions and optional encrypted share.

## Separate disks

1. Disconnect or disable the Linux disk while installing Windows if possible. Choose the Windows disk in Setup and let Windows create its EFI and recovery partitions.
2. Reconnect the Linux disk and verify both disk identities. Complete the [firmware and recovery-key steps](#before-booting-nixos). Set the Linux disk's by-id path in the chosen host and [install NixOS](../README.md#install-nixos). Use Disko only for a dedicated Linux disk you intend to erase. Confirm each OS can boot directly from its own disk.

## Boot and recovery

1. Test both firmware boot entries. To select Windows from Limine, add this to the appropriate [host](../hosts/) using the entry name from `sudo efibootmgr -v`. Rebuild with `sudo nixos-rebuild boot --flake .#forlorn` or the applicable host. Put Limine first in firmware. Selecting Windows restarts once into the Windows firmware entry. [Limine configuration](https://github.com/Limine-Bootloader/Limine/blob/v12.9.4/CONFIG.md)

   ```nix
   boot.loader.limine.extraEntries = ''
     /Windows 11
       protocol: efi_boot_entry
       entry: Windows Boot Manager
   '';
   ```

2. After both OSes boot, set up `sbctl` and `boot.loader.limine.secureBoot.enable` for the host. Keep signing keys on persistent storage and back them up. On an ephemeral host, bind `/persist/var/lib/sbctl` onto `/var/lib/sbctl` before first creating keys. Install the signed Limine generation and retain Microsoft and firmware trust when enrolling keys. Re-enable Secure Boot, then verify that both OSes boot and check the status of Windows Device Encryption. Windows Home availability and key setup depend on the machine and account. Test the recovery USBs as well. The stock NixOS USB still requires Secure Boot to be temporarily disabled. [sbctl](https://github.com/Foxboron/sbctl) · [Device Encryption](https://support.microsoft.com/en-us/windows/security/encryption/device-encryption-in-windows)
3. If either OS stops booting, try its direct firmware entry. Use Windows Setup's recovery tools or [BCDBoot](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/bcdboot-command-line-options-techref-di?view=windows-11) for the Windows ESP, or [the NixOS recovery steps](../README.md#recover-nixos) for Limine.

For an encrypted share, create a standard VeraCrypt volume on the reserved raw partition and format the volume as NTFS. Back up the data and volume header separately. Test read and write access from both OSes. Dismount the volume before switching OSes and use a full Windows shutdown. Cancel any prompt to format the outer partition. [VeraCrypt setup](https://veracrypt.io/en/Creating%20New%20Volumes.html) · [VeraCrypt on Linux](https://veracrypt.io/en/Command%20Line%20Usage%20for%20Unix.html)

## Configure Windows

Finish Windows Update, install hardware drivers, and restart. Review the settings at the top of each PowerShell script. Turning an option off skips that action on future runs. Use **Windows PowerShell 5.1** for scripts 02–06. Run scripts 02–05 as administrator, signed in as the account whose preferences you want to change. Run script 06 from a regular Windows PowerShell 5.1 session and let individual installers request elevation.

| Script | Purpose |
| --- | --- |
| [02 Debloat](02-debloat-windows.ps1) | Remove selected apps and Recall. Keep the Xbox launcher if you use PC Game Pass. |
| [03 Privacy](03-privacy-windows.ps1) | Limit optional diagnostics, recommendations, clipboard features, and peer updates. Check the actual settings after applying, especially on Home. |
| [04 Optimize](04-optimize-windows.ps1) | Set Game Mode, background capture, Fast Startup, and Explorer preferences. HAGS is enabled by default. Storage Sense and power-plan changes are opt-in. |
| [05 Audit](05-audit-windows.ps1) | Report Windows security, recovery, storage, and selected preferences. |
| [06 Applications](06-install-applications.ps1) | Install 37 desktop, development, media, and utility apps with WinGet. Edit the list before applying. |

From the `windows/` folder, run the audit first and preview the scripts you want. Apply by rerunning each selected script without `-WhatIf`, then restart and audit again. Test this sequence in the disposable Windows VM before applying it on your PC. Verify the settings in Windows and check that the selected WinGet installs succeed.

If execution policy blocks a script you've reviewed, use `Set-ExecutionPolicy -Scope Process RemoteSigned` in that shell and unblock the individual file if Windows marked it as downloaded.

```powershell
.\05-audit-windows.ps1
.\02-debloat-windows.ps1 -WhatIf
.\03-privacy-windows.ps1 -WhatIf
.\04-optimize-windows.ps1 -WhatIf
.\06-install-applications.ps1 -WhatIf
```

- If you're removing OneDrive, stop folder backup, download any cloud-only files you need, and unlink the PC first. [Microsoft OneDrive instructions](https://support.microsoft.com/en-us/onedrive/turn-off-disable-or-uninstall-onedrive)
- Verify optional diagnostics are off in **Privacy & security → Diagnostics & feedback**. Home still sends required diagnostics. Keep Windows Update, Defender, Firewall, and SmartScreen active, and test the apps and games you use. [Windows diagnostics](https://support.microsoft.com/en-us/windows/privacy/diagnostics-feedback-and-privacy-in-windows)
- For NixOS on WSL, run `wsl --install --no-distribution` in elevated PowerShell, restart, and follow [NixOS-WSL's installation guide](https://nix-community.github.io/NixOS-WSL/install.html). Use its WSL configuration for the distro.
