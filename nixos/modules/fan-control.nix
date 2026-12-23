# Fan and pump control with CoolerControl: a root daemon (coolercontrold) plus
# the `coolercontrol` GUI, which also serves a web UI on localhost:11987.
#
# Without it the fans on mainrig's NZXT Smart Device v2 sit at the firmware's
# 25% PWM whatever the temperature (NZXT CAM drives them on Windows), and the
# Kraken coolant passed 60 °C under a full build. Curves live in the daemon's
# own state (/etc/coolercontrol), set from the GUI: key the radiator fans to
# the Kraken's coolant temperature, not CPU Tctl.
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.fanControl;

  # The NZXT controller sometimes never answers the driver's "detect fans"
  # command at boot. Every read of its sensors then blocks forever, and
  # CoolerControl starts without the case fans (stuck at 25%). Sending the
  # command again until it answers (report 0x61) wakes it.
  wakeNzxt = pkgs.writers.writePython3 "wake-nzxt-fan-controller" { doCheck = false; } ''
    import glob, os, select, time

    def wake(dev):
        fd = os.open(dev, os.O_RDWR | os.O_NONBLOCK)
        try:
            for attempt in range(1, 4):
                os.write(fd, bytes([0x60, 0x03]) + bytes(62))
                end = time.monotonic() + 4
                while time.monotonic() < end:
                    if select.select([fd], [], [], 0.2)[0] and os.read(fd, 64)[:2] == b"\x61\x03":
                        return f"answered on attempt {attempt}"
            return "did not answer"
        finally:
            os.close(fd)

    for node in glob.glob("/sys/class/hidraw/*"):
        with open(node + "/device/uevent") as f:
            if "00001E71:00002020" not in f.read():
                continue
        try:
            print("NZXT fan controller", wake("/dev/" + os.path.basename(node)), flush=True)
        except OSError as e:
            print("NZXT fan controller:", e, flush=True)
  '';
in {
  options.cchharris.nixos.fanControl = {
    enable = lib.mkEnableOption "fan and pump control with CoolerControl";
    nzxtCommandDelay = lib.mkEnableOption ''
      a patched driver for the NZXT RGB & Fan Controller that spaces out its commands,
      for when one fan ignores its curve (pkgs/nzxt-smart2-delay)'';
  };

  config = lib.mkIf cfg.enable {
    programs.coolercontrol.enable = true;

    boot.extraModulePackages = lib.mkIf cfg.nzxtCommandDelay [
      (config.boot.kernelPackages.callPackage ../../pkgs/nzxt-smart2-delay { })
    ];

    systemd.services = lib.mkMerge [
      { coolercontrold.serviceConfig.ExecStartPre = [ "-${wakeNzxt}" ]; }
      # Both talk to the same controller, so let the fans go first
      (lib.mkIf config.services.hardware.openrgb.enable {
        openrgb.after = [ "coolercontrold.service" ];
      })
    ];
  };
}
