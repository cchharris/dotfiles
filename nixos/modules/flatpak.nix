# Flatpak with the Flathub remote. On COSMIC hosts this is also what installs
# COSMIC Store: NixOS only includes it when Flatpak is on, and the store lists
# nothing without a remote.
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.flatpak;
in {
  options.cchharris.nixos.flatpak = {
    enable = lib.mkEnableOption "Flatpak with Flathub (and COSMIC Store on COSMIC hosts)";

    apps = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "com.github.tchx84.Flatseal" ];
      description = "Flathub apps to install if missing. Removing one here doesn't uninstall it.";
    };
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

    systemd.services.flathub-apps = lib.mkIf (cfg.apps != [ ]) {
      description = "Install the Flathub apps listed in the config";
      wantedBy = [ "multi-user.target" ];
      requires = [ "flathub-remote.service" ];
      after = [ "flathub-remote.service" ];
      path = [ pkgs.flatpak ];
      script = lib.concatMapStrings (app: ''
        flatpak info --system ${app} >/dev/null 2>&1 || flatpak install --system --noninteractive flathub ${app}
      '') cfg.apps;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        Restart = "on-failure";
        RestartSec = 60;
      };
    };
  };
}
