# Elgato Stream Deck with OpenDeck. OpenDeck isn't in nixpkgs, so it comes from
# Flathub (flatpak.nix). Buttons and profiles are set in the app, not here.
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.streamDeck;
in {
  options.cchharris.nixos.streamDeck = {
    enable = lib.mkEnableOption "Elgato Stream Deck control with OpenDeck";
  };

  config = lib.mkIf cfg.enable {
    cchharris.nixos.flatpak = {
      enable = true;
      apps = [ "me.amankhanna.opendeck" ];
    };

    # OpenRGB can drive a Stream Deck's keys as lights, which paints over the buttons
    cchharris.nixos.openrgb.ignoredDevices = [ "Elgato Stream Deck MK.2" ];

    # Access for whoever is logged in at the machine. Must sort before
    # 73-seat-late.rules, so it can't go in services.udev.extraRules (99-local).
    services.udev.packages = [
      (pkgs.writeTextDir "lib/udev/rules.d/70-stream-deck.rules" ''
        SUBSYSTEMS=="usb", ATTRS{idVendor}=="0fd9", TAG+="uaccess"
        KERNEL=="hidraw*", ATTRS{idVendor}=="0fd9", TAG+="uaccess"
      '')
    ];
  };
}
