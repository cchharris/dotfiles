# Razer Blade host configuration
{ config, lib, pkgs, ... }:

{
  # Hostname
  networking.hostName = "razer-blade";

  # The EC drives the panel PWM: brightness is EC register PWMV (0xAD, 0-255),
  # written by the AWMI.WMAA WMI method that nvidia_wmi_ec_backlight uses.
  # The alternatives don't dim: intel_backlight (acpi_backlight=native) only
  # toggles the panel on/off, acpi_video0/1 (acpi_backlight=video) do nothing,
  # and the panel has no DPCD AUX brightness (DPCD 0x702 = 0x85).
  boot.kernelParams = [ "acpi_backlight=nvidia_wmi_ec" ];

  # A laptop joins untrusted networks: no password logins over SSH.
  services.openssh.settings = {
    PermitRootLogin = "no";
    PasswordAuthentication = false;
    KbdInteractiveAuthentication = false;
  };

  # One dedicated key per client machine, generated inside 1Password
  # ("SSH - <host>", Personal vault) so each can be revoked on its own.
  users.users.cchharris.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE3BMqXSKAqbTD6RkRxSf69hOvIde5aLuTSbncqlWBjj" # chris-home-desk
  ];

  # Enable all features for this machine
  cchharris.nixos = {
    # Use the NAS's Nix cache (nix-cache.nix on the nas host). Falls back to
    # cache.nixos.org if it is unreachable (e.g. away from home).
    nixCacheClient = {
      enable = true;
      publicKey = "nas.home:eM8MwxmFJwDMTB47j/5R7XAf8Vgg+HceUvVFlxNqWWs=";
    };
    nvidia = {
      enable = true;
      openDrivers = true;  # Open drivers for newer GPU
      optimus.enable = true;  # Dual GPU laptop
    };
    gaming.enable = true;
    hyprland.enable = true;
    cosmic.enable = true;  # trial: second session next to Hyprland
    razer.enable = true;
    tailscale.enable = true;
    howdy.enable = true;
    cachyos.enable = true;
    cachyosKernel.enable = true;
  };

  # Bluetooth
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        Experimental = true;
        FastConnectable = true;
      };
      Policy = {
        AutoEnable = true;
      };
    };
  };
  # TLP for laptop power management — replaces GNOME's power-profiles-daemon
  services.power-profiles-daemon.enable = false;
  services.tlp = {
    enable = true;
    # Exposes the same DBus interface power-profiles-daemon would, so bar widgets
    # (wayle) show real state instead of "missing".
    pd.enable = true;
    settings = {
      # CPU scaling
      CPU_SCALING_GOVERNOR_ON_AC = "performance";
      CPU_SCALING_GOVERNOR_ON_BAT = "powersave";
      CPU_ENERGY_PERF_POLICY_ON_AC = "performance";
      CPU_ENERGY_PERF_POLICY_ON_BAT = "power";
      CPU_BOOST_ON_AC = 1;
      CPU_BOOST_ON_BAT = 0;

      # Battery charge thresholds — preserve long-term battery health
      # Charges when below 75%, stops at 80% (like macOS optimized charging)
      START_CHARGE_THRESH_BAT0 = 75;
      STOP_CHARGE_THRESH_BAT0 = 80;

      # NVMe power saving on battery
      DISK_DEVICES = "nvme0n1 nvme1n1";
      DISK_APM_LEVEL_ON_AC = "254 254";
      DISK_APM_LEVEL_ON_BAT = "128 128";

      # PCIe active state power management
      PCIE_ASPM_ON_BAT = "powersupersave";

      # USB autosuspend (skip audio devices to avoid glitches)
      USB_AUTOSUSPEND = 1;
      USB_EXCLUDE_AUDIO = 1;
    };
  };

  # Java 25 on PATH + JAVA_HOME (Minecraft modding: NeoForge 26.x targets Java 25;
  # gradlew needs a java to start before gradle.properties picks the toolchain)
  programs.java = {
    enable = true;
    package = pkgs.jdk25;
  };

  # ExpressVPN (host-specific service)
  services.expressvpn.enable = true;
  systemd.tmpfiles.rules = [
    "r  /opt/expressvpn - - - - -"
    "d  /opt/expressvpn          0755 root root -"
    "L+ /opt/expressvpn/bin      - - - - ${pkgs.expressvpn}/bin"
    "L+ /opt/expressvpn/lib      - - - - ${pkgs.expressvpn}/lib"
    "L+ /opt/expressvpn/plugins  - - - - ${pkgs.expressvpn}/plugins"
    "L+ /opt/expressvpn/qml      - - - - ${pkgs.expressvpn}/qml"
    "L+ /opt/expressvpn/share    - - - - ${pkgs.expressvpn}/share"
    "d  /opt/expressvpn/etc      0755 root root -"
  ];
  users.groups.expressvpn = {};
  users.groups.expressvpnhnsd = {};
  users.users.expressvpn = { isSystemUser = true; group = "expressvpn"; };
  systemd.services.expressvpn.path = with pkgs; [ iptables iproute2 wireguard-tools kmod openresolv coreutils gnugrep gawk ];
  systemd.services.expressvpn.serviceConfig = {
    # Ask the daemon to disconnect gracefully before sending SIGTERM, so it can
    # run its own iptables/routing teardown. 30s covers slow servers; SIGTERM/SIGKILL
    # fire after that if the daemon is stuck.
    ExecStop = "${pkgs.expressvpn}/bin/expressvpn disconnect";
    TimeoutStopSec = "30";
  };
  # Safety-net cleanup that always runs, even after SIGKILL: remove the
  # resolvconf entry the updown script adds so DNS is never left pointing at
  # a dead VPN server.
  systemd.services.expressvpn.postStop = ''
    ${pkgs.openresolv}/bin/resolvconf -d tun0.expressvpn 2>/dev/null || true
  '';
  environment.etc."opt/edge/native-messaging-hosts/com.expressvpn.helper.json".source =
    "${pkgs.expressvpn}/share/com.expressvpn.helper.json";
  environment.systemPackages = with pkgs; [
    bluez      # Bluetooth stack (bluetoothctl + utils; equivalent to bluez + bluez-utils on Arch)
    expressvpn
    iptables
    remmina    # Remote Desktop client (RDP/VNC)
    unityhub   # Unity Game Engine version manager
    dotnet-sdk # .NET SDK (required for OmniSharp/C# LSP)
    firedragon-catppuccin-bin # Garuda's Floorp-based Firefox fork (chaotic-nyx)
    (pkgs.callPackage ../../pkgs/nvimunity.nix {})
  ];

  # System state version
  system.stateVersion = "25.11";
}
