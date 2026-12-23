# Razer Blade laptop support. Razer keyboards and mice alone: openrazer.nix
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.razer;
in {
  options.cchharris.nixos.razer = {
    enable = lib.mkEnableOption "Razer hardware support";
  };

  config = lib.mkIf cfg.enable {
    cchharris.nixos.openrazer.enable = true;
    services.thermald.enable = true;

    environment.systemPackages = with pkgs; [
      iio-sensor-proxy  # ambient light sensor — lets GNOME auto-adjust brightness
    ];

    # Include iio-sensor-proxy systemd service units
    systemd.packages = [ pkgs.iio-sensor-proxy ];

    # Windows Hello-style facial recognition via IR camera
    # IR camera is on /dev/video2 (USB interface 02, separate from RGB on interface 00)
    cchharris.nixos.howdy = {
      enable = true;
      videoDevice = "/dev/video2";
      irEmitter = true;
    };
  };
}
