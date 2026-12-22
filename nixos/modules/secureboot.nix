# Secure Boot via lanzaboote (signed systemd-boot + unified kernel images)
#
# Needed where the firmware keeps Secure Boot on: Windows anti-cheat (Vanguard
# and friends) requires it, and Windows shares the firmware with NixOS. It also
# makes TPM2 LUKS unlocking meaningful, since PCR 7 then measures the SB state.
#
# Bring-up order (a fresh install boots with plain systemd-boot first):
#   1. Install NixOS with secureboot.enable = false, boot it.
#   2. sudo sbctl create-keys                      (writes /var/lib/sbctl)
#   3. Set cchharris.nixos.secureboot.enable = true, rebuild.
#   4. sudo sbctl verify                           (EFI/BOOT, EFI/systemd and EFI/Linux
#                                                   signed; EFI/nixos/kernel-*.efi is
#                                                   never signed, the signed stub
#                                                   checks it by hash)
#   5. Firmware: put Secure Boot into setup mode (clear/reset keys).
#   6. sudo sbctl enroll-keys --microsoft          (keep Microsoft's keys: Windows
#                                                   and the GPU option ROM need them)
#   7. Firmware: turn Secure Boot on. `bootctl status` should say "enabled (user)".
#   8. TPM-enroll each LUKS volume:
#        sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 /dev/<luks-part>
#   9. Then turn on BitLocker in Windows, if wanted.
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.secureboot;
in {
  options.cchharris.nixos.secureboot = {
    enable = lib.mkEnableOption "Secure Boot through lanzaboote (create keys with sbctl first)";
  };

  config = lib.mkMerge [
    # sbctl is always installed, so the keys can be created before enabling.
    { environment.systemPackages = [ pkgs.sbctl ]; }

    (lib.mkIf cfg.enable {
      # lanzaboote replaces the systemd-boot module (it installs systemd-boot itself)
      boot.loader.systemd-boot.enable = lib.mkForce false;
      boot.lanzaboote = {
        enable = true;
        pkiBundle = "/var/lib/sbctl";
      };
    })
  ];
}
