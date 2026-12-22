# Hardware configuration for mainrig
#
# Platform: ASUS TUF GAMING X870-PLUS WIFI (AM5, four M.2 slots) + Ryzen 9 9950X
# + 64GB DDR5 + RTX 5080. This is the Windows PC today; NixOS is not installed yet.
#
# TEMPLATE — this is not machine-generated yet. Real UUIDs get filled in after
# installation (run `nixos-generate-config` or read them off `blkid`/`lsblk -f`
# post-partition) and replace the REPLACE-ME placeholders below. Layout:
#   - M.2_1 (Samsung 9100 Pro, 1TB, PCIe 5.0): own ESP + LUKS "root" (Linux).
#       Linux gets the fastest drive because it is the most-used OS.
#   - M.2_3 (Samsung 990 Pro, 3.73TB): LUKS "games-primary"
#   - M.2_4 (Force MP510, 1.92TB):     Windows 11 with its own ESP, never touched
#       from Linux. Windows games live here.
#   M.2_2 stays empty: it shares CPU lanes with the GPU slot, which would drop to x8.
#
# Each OS has its own ESP on its own drive, so Linux updates can't touch the
# Windows boot files. systemd-boot cannot chainload an ESP on another disk: boot
# Windows from the firmware boot menu (ASUS: F8) instead.
#
# The 990 Pro is wiped and reformatted native (not kept as NTFS) — its existing
# Steam installs get redownloaded post-install in exchange for both volumes
# being LUKS2+TPM2 encrypted and btrfs throughout. Windows
# can't read btrfs, so any Windows game has to be installed on the MP510.
#
# The 9100 Pro is a Gen5 drive and throttles without cooling: put it under an M.2
# heatsink, in a PCIe 5.0 slot (check the manual for lane sharing).
{ config, lib, pkgs, modulesPath, ... }:

{
  imports =
    [ (modulesPath + "/installer/scan/not-detected.nix")
    ];

  boot.initrd.availableKernelModules = [ "xhci_pci" "nvme" "usb_storage" "usbhid" "sd_mod" ];
  boot.initrd.kernelModules = [ ];
  # Stage 1 is always systemd now (scripted initrd was removed from nixpkgs), which
  # is what the tpm2-device=auto crypttab option below needs.
  boot.initrd.luks.devices = {
    root = { device = "/dev/disk/by-uuid/REPLACE-ME-ROOT-LUKS-UUID"; crypttabExtraOpts = [ "tpm2-device=auto" ]; };
    games-primary = { device = "/dev/disk/by-uuid/REPLACE-ME-GAMES-PRIMARY-LUKS-UUID"; crypttabExtraOpts = [ "tpm2-device=auto" ]; };
  };
  boot.kernelModules = [ "kvm-amd" ];
  boot.extraModulePackages = [ ];

  fileSystems."/" =
    { device = "/dev/mapper/root";
      fsType = "btrfs";
      options = [ "subvol=/@" "compress=zstd" "noatime" "ssd" "space_cache=v2" ];
    };

  fileSystems."/nix" =
    { device = "/dev/mapper/root";
      fsType = "btrfs";
      options = [ "subvol=/@nix" "compress=zstd" "noatime" "ssd" "space_cache=v2" ];
    };

  fileSystems."/home" =
    { device = "/dev/mapper/root";
      fsType = "btrfs";
      options = [ "subvol=/@home" "compress=zstd" "noatime" "ssd" "space_cache=v2" ];
    };

  fileSystems."/var/log" =
    { device = "/dev/mapper/root";
      fsType = "btrfs";
      options = [ "subvol=/@log" "compress=zstd" "noatime" "ssd" "space_cache=v2" ];
      neededForBoot = true;
    };

  fileSystems."/tmp" =
    { device = "/dev/mapper/root";
      fsType = "btrfs";
      options = [ "subvol=/@tmp" "compress=zstd" "noatime" "ssd" "space_cache=v2" ];
    };

  # Linux's own ESP, on the 9100 Pro. Windows keeps its separate ESP on the MP510.
  fileSystems."/boot" =
    { device = "/dev/disk/by-uuid/REPLACE-ME-ESP-UUID";
      fsType = "vfat";
      options = [ "fmask=0077" "dmask=0077" ];
    };

  fileSystems."/mnt/games-primary" =
    { device = "/dev/mapper/games-primary";
      fsType = "btrfs";
      options = [ "compress=zstd" "noatime" "ssd" "space_cache=v2" ];
    };

  # No disk swap partition — zramSwap (nixos/hosts/mainrig.nix) covers it given 64GB RAM.

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
