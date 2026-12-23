# Razer keyboards, mice and mats with OpenRazer (kernel driver + daemon) and the
# Polychromatic GUI: lighting, DPI, polling rate, battery. Lighting is set in
# the app, not here. razer.nix (the Blade laptop) turns this on too.
#
# OpenRGB must not drive the same devices, so they are taken off its list.
# It keeps what OpenRazer doesn't support, such as the Thunderbolt 5 Dock.
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.openrazer;
in {
  options.cchharris.nixos.openrazer = {
    enable = lib.mkEnableOption "Razer peripherals with OpenRazer and Polychromatic";
  };

  config = lib.mkIf cfg.enable {
    hardware.openrazer = {
      enable = true;
      users = [ "cchharris" ];
    };

    environment.systemPackages = [ pkgs.polychromatic ];

    cchharris.nixos.openrgb.ignoredDevices = [
      "Razer Basilisk V3 Pro 35K (Wired)"
      "Razer Basilisk V3 Pro 35K (Wireless)"
      "Razer Goliathus Extended"
      "HID LampArray Device" # generic, and picks up the Basilisk too
    ];

    # openrazer's udev rules set GROUP="openrazer" on Razer USB devices but don't
    # add TAG+="uaccess", which logind requires to hand the device fd to a Wayland
    # compositor (Hyprland uses libseat → logind TakeDevice). Without it the kernel
    # detects the device but Hyprland can't open the event node on first plug-in.
    services.udev.extraRules = ''
      SUBSYSTEM=="input", ATTRS{idVendor}=="1532", TAG+="uaccess", TAG+="seat"
    '';
  };
}
