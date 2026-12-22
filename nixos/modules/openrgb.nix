# RGB lighting across brands with OpenRGB: motherboard headers, NZXT fan
# controller, G.Skill RAM, Razer mouse/mat/dock.
#
# A root server owns the devices and the `openrgb` GUI connects to it on
# localhost. RAM lighting goes over the SMBus, which the NixOS module sets up
# (i2c-dev + i2c-piix4 on AMD). Port 6742 stays closed in the firewall.
{ config, lib, ... }:

let
  cfg = config.cchharris.nixos.openrgb;
in {
  options.cchharris.nixos.openrgb = {
    enable = lib.mkEnableOption "RGB lighting control with OpenRGB";
  };

  config = lib.mkIf cfg.enable {
    services.hardware.openrgb = {
      enable = true;
      motherboard = "amd";
    };
  };
}
