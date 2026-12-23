# Repair a USB4/Thunderbolt dock that was already plugged in at power-on.
#
# The kernel then takes over a connection the firmware started. On mainrig
# (ASM4242 + Razer Thunderbolt 5 Dock) that often went wrong: "downstream port
# is locked", failed tunnels, reconnects, and half the DisplayPort lanes. Plugged
# in after boot, the same dock always came up clean. So before the login screen,
# and only if this boot's kernel log shows such a failure, this reloads the USB4
# controller's driver, which resets the link like unplugging the dock would.
#
# Look at it with `journalctl -b -u usb4-dock-repair`.
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.usb4Dock;

  repair = pkgs.writeShellApplication {
    name = "usb4-dock-repair";
    runtimeInputs = with pkgs; [ coreutils gnugrep systemd ];
    text = ''
      driver=/sys/bus/pci/drivers/thunderbolt
      failures='thunderbolt.*(downstream port is locked|tunnel (creation|activation) failed|failed to initialize port|device disconnected)|DM_MST: .* [12]-lane link'

      dock() { cat /sys/bus/thunderbolt/devices/*-[1-9]*/device_name 2>/dev/null | head -n 1; }
      wait_for_dock() {
        for _ in $(seq "$1"); do
          [ -n "$(dock)" ] && return 0
          sleep 0.5
        done
        return 1
      }

      if [ "''${1:-}" != --force ]; then
        wait_for_dock 4 || { echo "no dock attached"; exit 0; }
        sleep 3  # failures show up within a few seconds of the dock
        if [ "$(journalctl -k -b --no-pager -o cat | grep -cE "$failures")" = 0 ]; then
          echo "$(dock): connected cleanly"
          exit 0
        fi
        echo "$(dock): bad connection, resetting it"
      fi

      for path in "$driver"/0000:*; do
        [ -e "$path" ] || continue
        id=$(basename "$path")
        echo "$id" > "$driver/unbind"
        sleep 2
        echo "$id" > "$driver/bind"
      done

      if wait_for_dock 30; then
        sleep 3
        echo "$(dock): reconnected"
        journalctl -k -b --no-pager -o cat | grep -E 'lane link detected' | tail -n 1 || true
      else
        echo "the dock did not come back: unplug it and plug it in again"
      fi
    '';
  };
in {
  options.cchharris.nixos.usb4Dock = {
    enable = lib.mkEnableOption "repair of a USB4 dock that connects badly at boot";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ repair ];

    systemd.services.usb4-dock-repair = {
      description = "Reset a USB4 dock that connected badly at boot";
      wantedBy = [ "multi-user.target" ];
      before = [ "greetd.service" "display-manager.service" ];
      after = [ "bolt.service" ];
      unitConfig.ConditionPathIsDirectory = "/sys/bus/thunderbolt/devices";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = lib.getExe repair;
        TimeoutStartSec = 45;
      };
      restartIfChanged = false;
    };
  };
}
