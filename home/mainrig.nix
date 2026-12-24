# Home Manager configuration for mainrig (COSMIC)
{ config, lib, pkgs, ... }:

let
  asus = {
    make = "ASUSTek COMPUTER INC"; model = "PG32UCDM";
    width = 3840; height = 2160; scale = "2.0"; x = 0;
  };
  # On the 5080. It flickers at 240 Hz, with or without adaptive sync
  main = asus // { connector = "HDMI-A-1"; refresh = 119880; vrr = true; enabled = true; primary = true; };
  # The same monitor again through the dock, for the MacBook: off here
  dockAsus = connector: asus // { inherit connector; refresh = 59997; vrr = true; enabled = false; primary = false; };
  dell = connector: {
    inherit connector; make = "Dell Inc."; model = "DELL U2722D";
    width = 2560; height = 1440; refresh = 59951; vrr = false; scale = "1.5"; x = 1920;
    enabled = true; primary = false;
  };
  # Through the dock the Dell has had two cables. USB-C to DisplayPort: one signal
  # split between both monitors, with the ASUS on DP-4/5 and the Dell on DP-6/7.
  # USB-C to HDMI (since 2026-12-22): one output each, DP-4 and DP-5, either way round.
  # Lists are sorted by connector.
  asusPorts = map dockAsus [ "DP-4" "DP-5" ];
  dellPorts = map dell [ "DP-6" "DP-7" ];
in
{
  imports = [
    ./modules/shell.nix
    ./modules/editor.nix
    ./modules/zed.nix
    ./modules/terminal.nix
    ./modules/git.nix
    ./modules/k8s.nix
    ./modules/catppuccin.nix
    ./modules/cosmic.nix
    ./modules/darkfiber.nix
  ];

  home.username = "cchharris";
  home.homeDirectory = "/home/cchharris";
  home.stateVersion = "26.05";

  # Enable COSMIC modules instead of GNOME
  cchharris.home = {
    shell.enable = true;
    editor.enable = true;
    zed.enable = true;
    terminal.enable = true;
    git = {
      enable = true;
      # 1Password "SSH - chris-home-desk": this PC's key since its Windows days.
      # The NAS doesn't authorize it yet (nixos/hosts/nas.nix).
      nasIdentity = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE3BMqXSKAqbTD6RkRxSf69hOvIde5aLuTSbncqlWBjj";
    };
    cosmic.enable = true;
    cosmic.hostConfig = "mainrig";
    cosmic.displayLayouts =
      [ [ main ] ]
      ++ map (d: [ d main ]) dellPorts
      ++ map (a: [ a main ]) asusPorts
      ++ lib.concatMap (a: map (d: [ a d main ]) dellPorts) asusPorts
      ++ map (d: [ d main ]) (map dell [ "DP-4" "DP-5" ])
      ++ [
        [ (dockAsus "DP-4") (dell "DP-5") main ]
        [ (dell "DP-4") (dockAsus "DP-5") main ]
      ];
    k8s.enable = true;
    catppuccinTheme.enable = true; # GTK icons and cursors only
    darkfiber.enable = true;     # everything else, matching Neovim
  };

  # X11 apps get native pixels here (COSMIC's descale_xwayland = fractional), but
  # COSMIC doesn't set Xft.dpi, so they assume 1x. Steam drew its desktop toasts
  # at 2x inside 1x-sized windows, cutting off their bottom-right part. 192 = 2x,
  # the main monitor's scale. Xwayland is started with -terminate, so if it
  # restarts, run `systemctl --user restart xwayland-dpi` (or log out and back in).
  systemd.user.services.xwayland-dpi = {
    Unit = {
      Description = "Set Xft.dpi for XWayland apps";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.writeShellScript "xwayland-dpi" ''
        echo 'Xft.dpi: 192' | ${pkgs.xrdb}/bin/xrdb -merge
      ''}";
      Restart = "on-failure";
      RestartSec = 2;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Discord comes from nixos/modules/desktop-common.nix. Not programs.discord: its
  # read-only settings.json gets replaced by the app, and the next activation
  # then stops on the leftover backup.

  # Let Home Manager manage itself
  programs.home-manager.enable = true;
}
