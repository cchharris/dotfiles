# COSMIC desktop environment module (System76, Rust)
# Adds a COSMIC session alongside Hyprland and makes it the SDDM default.
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.cosmic;
  home = config.home-manager.users.cchharris.cchharris.home.cosmic or { };
in {
  options.cchharris.nixos.cosmic = {
    enable = lib.mkEnableOption "COSMIC desktop environment";
  };

  config = lib.mkIf cfg.enable {
    # Enable common desktop features
    cchharris.nixos.desktop-common.enable = true;

    # Chromium/Electron apps use Wayland natively (hyprland.nix sets it too)
    environment.sessionVariables.NIXOS_OZONE_WL = lib.mkDefault "1";

    # System-wide like hyprland.nix does it, so it finds the GPU driver
    environment.systemPackages = [ pkgs.ghostty ];

    # Registers the cosmic-session with whichever display manager is running.
    # Where hyprland.nix already runs SDDM, SDDM stays the greeter; on a
    # COSMIC-only host (mainrig) cosmic-greeter takes over.
    services.desktopManager.cosmic.enable = true;
    services.displayManager.cosmic-greeter.enable =
      lib.mkDefault (!config.services.displayManager.sddm.enable);

    # The login screen keeps display layouts of its own. Without these it turns on
    # every output, and exits to a black screen when a dock can't drive them all.
    systemd.services.cosmic-greeter-displays = lib.mkIf
      (config.services.displayManager.cosmic-greeter.enable && (home.displayLayouts or [ ]) != [ ]) {
        description = "Display layouts for the COSMIC login screen";
        wantedBy = [ "multi-user.target" ];
        before = [ "greetd.service" ];
        restartIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          User = "cosmic-greeter";
          ExecStart = "${pkgs.python3}/bin/python3 ${../../home/cosmic/merge-outputs.py} ${home.displayLayoutsFile} /var/lib/cosmic-greeter/.local/state/cosmic-comp/outputs.ron";
        };
      };

    # Preselect COSMIC at the SDDM login screen (Hyprland stays in the list)
    services.displayManager.defaultSession = lib.mkDefault "cosmic";

    # COSMIC turns on system76-power when power-profiles-daemon and tuned are
    # off, which would fight TLP over CPU governors and dGPU runtime PM
    hardware.system76.power-daemon.enable = lib.mkIf config.services.tlp.enable false;

    # Overlaps ananicy-cpp + scx_lavd from cachyos.nix (all three renice processes)
    services.system76-scheduler.enable = lib.mkIf (config.cchharris.nixos.cachyos.enable or false) false;
  };
}
