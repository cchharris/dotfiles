# Flatpak with the Flathub remote. On COSMIC hosts this is also what installs
# COSMIC Store: NixOS only includes it when Flatpak is on, and the store lists
# nothing without a remote.
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.flatpak;
in {
  options.cchharris.nixos.flatpak = {
    enable = lib.mkEnableOption "Flatpak with Flathub (and COSMIC Store on COSMIC hosts)";
  };

  config = lib.mkIf cfg.enable {
    services.flatpak.enable = true;
    systemd.services.flathub-remote = {
      description = "Add the Flathub Flatpak remote";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      path = [ pkgs.flatpak ];
      script = "flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        Restart = "on-failure";
        RestartSec = 30;
      };
    };
  };
}
