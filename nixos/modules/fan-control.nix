# Fan and pump control with CoolerControl: a root daemon (coolercontrold) plus
# the `coolercontrol` GUI, which also serves a web UI on localhost:11987.
#
# Without it the fans on mainrig's NZXT Smart Device v2 sit at the firmware's
# 25% PWM whatever the temperature (NZXT CAM drives them on Windows), and the
# Kraken coolant passed 60 °C under a full build. Curves live in the daemon's
# own state (/etc/coolercontrol), set from the GUI: key the radiator fans to
# the Kraken's coolant temperature, not CPU Tctl.
{ config, lib, ... }:

let
  cfg = config.cchharris.nixos.fanControl;
in {
  options.cchharris.nixos.fanControl = {
    enable = lib.mkEnableOption "fan and pump control with CoolerControl";
  };

  config = lib.mkIf cfg.enable {
    programs.coolercontrol.enable = true;
  };
}
