# RGB lighting across brands with OpenRGB: motherboard headers, NZXT fan
# controller, G.Skill RAM, Razer mouse/mat/dock.
#
# A root server owns the devices and the `openrgb` GUI connects to it on
# localhost. RAM lighting goes over the SMBus, which the NixOS module sets up
# (i2c-dev plus the AMD or Intel driver, from the CPU type). Port 6742 stays closed in the firewall.
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.openrgb;
in {
  options.cchharris.nixos.openrgb = {
    enable = lib.mkEnableOption "RGB lighting control with OpenRGB";

    ignoredDevices = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "Elgato Stream Deck MK.2" ];
      description = "Devices OpenRGB must leave alone, by detector name (see Detectors in /var/lib/OpenRGB/OpenRGB.json).";
    };
  };

  config = lib.mkIf cfg.enable {
    services.hardware.openrgb.enable = true;

    # OpenRGB owns and rewrites this file, so only these switches are merged in
    systemd.services.openrgb.preStart = lib.mkIf (cfg.ignoredDevices != [ ]) ''
      file=/var/lib/OpenRGB/OpenRGB.json
      [ -s "$file" ] || echo '{}' > "$file"
      ${pkgs.jq}/bin/jq --argjson off ${lib.escapeShellArg (builtins.toJSON cfg.ignoredDevices)} \
        'reduce $off[] as $d (.; .Detectors.detectors[$d] = false)' "$file" > "$file.new"
      mv "$file.new" "$file"
    '';
  };
}
