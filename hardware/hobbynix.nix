# Hardware configuration for hobbynix
#
# Platform: ASUS ROG STRIX B550-F GAMING WIFI II + Ryzen 7 5700X + RTX 3080.
# Partitioned and installed by scripts/hobbynix-migrate-nvme.sh, which fills in
# the UUIDs below. Layout:
#   - Seagate FireCuda 510 2TB (NVMe): ESP + btrfs "nixos" with
#       @ @nix @home @log @tmp @swap @data. No LUKS: hobbynix reboots unattended
#       for SSH and RDP, and has no Secure Boot to make TPM unlock worth much.
#   - Crucial M4 256GB (SATA): the pre-2026-12 system (ext4 root, own ESP), kept
#       untouched as a fallback. Boot it from the firmware boot menu (F8).
#   - Seagate 2TB SSHD (SATA): the old /mnt/data, copied into @data. Not mounted;
#       remove it once the copy has been checked.
{ config, lib, pkgs, modulesPath, ... }:

let
  btrfs = subvol: {
    device = "/dev/disk/by-uuid/440c04bb-5c6a-452c-974d-cbcdb50f5e89";
    fsType = "btrfs";
    options = [ "subvol=/${subvol}" "compress=zstd" "noatime" "ssd" "space_cache=v2" ];
  };
in {
  imports =
    [ (modulesPath + "/installer/scan/not-detected.nix")
    ];

  boot.initrd.availableKernelModules = [ "nvme" "xhci_pci" "ahci" "usbhid" "sd_mod" ];
  boot.initrd.kernelModules = [ ];
  boot.kernelModules = [ "kvm-amd" ];
  boot.extraModulePackages = [ ];

  fileSystems."/" = btrfs "@";
  fileSystems."/nix" = btrfs "@nix";
  fileSystems."/home" = btrfs "@home";
  fileSystems."/var/log" = btrfs "@log" // { neededForBoot = true; };
  fileSystems."/tmp" = btrfs "@tmp";
  fileSystems."/swap" = btrfs "@swap" // { options = [ "subvol=/@swap" "noatime" ]; };
  fileSystems."/mnt/data" = btrfs "@data";

  fileSystems."/boot" =
    { device = "/dev/disk/by-uuid/26B4-F724";
      fsType = "vfat";
      options = [ "fmask=0077" "dmask=0077" ];
    };

  # zram (cachyos.nix) first, then this; made by `btrfs filesystem mkswapfile`
  swapDevices = [ { device = "/swap/swapfile"; priority = 0; } ];

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
