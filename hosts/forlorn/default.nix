{
  # Partition only the free space beside Windows.
  imports = [
    ./hardware.nix
    ../../profiles/base.nix
    ((import ../../lib/storage.nix).mountsFor {
      espUUID = "422d79fa-8cbb-4d06-9b05-3f039573fe71";
      rootUUID = "38bca0bb-fbaf-4104-9254-425f8f57ed17";
    })
  ];

  system.stateVersion = "26.11";

  boot.supportedFilesystems = [ "ntfs" ];

  fileSystems."/data/shared" = {
    device = "/dev/disk/by-partuuid/2e662115-179e-4f68-9a17-0284cc31959f";
    fsType = "ntfs3";

    options = [
      "rw"
      "uid=1000"
      "gid=100"
      "dmask=0022"
      "fmask=0133"
      "windows_names"
      "nofail"
      "x-systemd.automount"
    ];
  };

  boot.loader.timeout = 8;

  boot.loader.limine.extraEntries = ''
    /Windows 11
      protocol: efi_boot_entry
      entry: Windows Boot Manager
  '';

  boot.loader.limine.secureBoot.enable = true;
}
