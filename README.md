# PC configs

Personal x86-64 NixOS configurations with UEFI, Limine, and encrypted Btrfs. The [Windows guide](windows/README.md) covers Windows 11 setup, dual boot, and workstation customization.

| Host                      | Storage                                                         | Root on reboot |
| ------------------------- | --------------------------------------------------------------- | -------------- |
| [lacuna](hosts/lacuna/)   | Dedicated laptop NVMe with Disko and 10 GiB encrypted swap      | Recreated      |
| [forlorn](hosts/forlorn/) | Manual Linux partitions on a shared Windows disk                | Recreated      |
| [meliora](hosts/meliora/) | Dedicated Linux disk with Disko. Hardware and disk ID pending.  | Recreated      |
| [hiraeth](hosts/hiraeth/) | Dedicated server disk with Disko. Hardware and disk ID pending. | Kept           |

## Use this repo for your own PC

1. Fork the repo and choose the closest host above. Copy its directory for a new host and add the name to the host list in [flake.nix](flake.nix).
2. Set your username in [lib/constants.nix](lib/constants.nix). Check the locale and time zone in the [base profile](profiles/base.nix). Review any inherited machine-specific options, especially Tailscale SSH and sudo settings on `hiraeth`.
3. Generate hardware settings with `nixos-generate-config --no-filesystems` on the target or through `--root /mnt` in the live installer. Copy the generated hardware file into the host directory and import it. Replace all copied disk IDs and PARTUUIDs with values for your machine. Keep an installed host's `system.stateVersion` at its install value.
4. Review the [option checks](tests/options.nix) and [storage checks](tests/storage.nix) when changing the host list or layout. Stage new Nix files before evaluating a Git-backed flake and run `nix flake check --no-build`.

The [hosts](hosts/) hold machine-specific settings. The [base profile](profiles/base.nix) imports shared [modules](modules/), and [lib/storage.nix](lib/storage.nix) defines the common disk layout and mounts. The [tests](tests/) cover host policy, login, root recreation, and encrypted boot.

## Install NixOS

Boot the [NixOS installer USB](https://wiki.nixos.org/wiki/Installing_NixOS_from_a_USB_stick) in UEFI mode. The stock installer requires Secure Boot to be disabled. On a dual-boot machine, follow the [Windows recovery-key steps](windows/README.md#before-booting-nixos) before changing firmware settings. Use `lsblk -o NAME,MODEL,SERIAL,SIZE,FSTYPE,PARTUUID,MOUNTPOINTS` to identify the target.

- **Dedicated disk.** From the checkout, run `sudo nix --extra-experimental-features 'nix-command flakes' develop --command disko --mode destroy,format,mount --flake .#lacuna`, replacing `lacuna` with the configured host. Disko prompts before erasing the entire selected disk. Match the host's by-id path to the physical disk before confirming.
- **Shared Windows disk (`forlorn`).** Preserve the Windows partitions, including the Windows ESP. In unallocated space, create a separate 1 GiB GPT EFI System Partition and format it as FAT32. Create the Linux root partition and format it as LUKS2. Open LUKS as `cryptroot`, format the mapper as Btrfs, and create `@root`, `@nix`, `@home`, and `@persist`. Mount `@root` at `/mnt` first, then mount `@nix`, `@home`, and `@persist` at `/mnt/nix`, `/mnt/home`, and `/mnt/persist`. Mount the Linux ESP at `/mnt/boot`. Set `espUUID` and `rootUUID` in [forlorn's configuration](hosts/forlorn/default.nix) to the PARTUUIDs of the new Linux ESP and the outer LUKS partition. [NixOS manual installation](https://nixos.org/manual/nixos/stable/#sec-installation-manual)

For a new install of `forlorn`, run `sudo nixos-generate-config --root /mnt --no-filesystems` after mounting the target. Copy `/mnt/etc/nixos/hardware-configuration.nix` to `hosts/forlorn/hardware.nix`, import it with `./hardware.nix` in the host's `imports` list, and stage the new file so the Git-backed flake can see it.

With the target mounted, run `mkpasswd -m yescrypt` and put the hash in a root-owned file with mode `0400` at `/mnt/persist/secrets/shadow-hash`, or `/mnt/var/lib/secrets/shadow-hash` for `hiraeth`. Keep it outside Git and the Nix store. Then run `sudo nixos-install --flake .#HOST --no-root-passwd` from the checkout, replacing `HOST`.

## Recover NixOS

Boot the live USB and identify the existing partitions by PARTUUID. Unlock the root partition as `cryptroot`. If `@root` is missing, mount the Btrfs top level at a temporary mount point, then snapshot the selected archive back to `@root`. Replace `ARCHIVE` with the directory name you verified under `old_roots/`.

```sh
sudo mkdir -p /mnt/btrfs-top
sudo mount -o subvolid=5 /dev/mapper/cryptroot /mnt/btrfs-top
sudo ls /mnt/btrfs-top/old_roots
sudo btrfs subvolume snapshot /mnt/btrfs-top/old_roots/ARCHIVE /mnt/btrfs-top/@root
sudo umount /mnt/btrfs-top
```

Mount `@root` at `/mnt` and the other subvolumes and Linux ESP as in the install steps. Enter the system with `sudo nixos-enter --root /mnt`. To reinstall Limine from the checkout inside it, run `nixos-rebuild boot --install-bootloader --flake .#HOST`, replacing `HOST`. Restore the signing keys first on a host that uses Secure Boot.

On hosts with a recreated root, `/home`, `/nix`, and `/persist` survive reboots. The [persistence module](modules/storage/persistence.nix) lists the system data kept under `/persist`.

## Develop and rebuild

```sh
nix develop
nix fmt
nix flake check --no-build
nix flake check -L
sudo nixos-rebuild boot --flake .#lacuna
```

Use `switch` to apply a generation immediately. `boot` selects it for the next reboot. Limine retains three generations. The development shell configures [Git hooks](.githooks/) when no hooks path exists. The full check builds the systems and disposable Disko images and runs the VM tests.

## Accounts and network

`hiraeth` uses Tailscale SSH.

GitHub SSH uses a per-machine key at `~/.ssh/id_ed25519_github` and the OpenSSH agent. Add the public key to GitHub and verify with `ssh -T git@github.com`. [GitHub SSH setup](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/adding-a-new-ssh-key-to-your-github-account)
