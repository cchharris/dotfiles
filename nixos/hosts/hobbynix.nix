# hobbynix host configuration
{ config, lib, pkgs, ... }:

{
  # Hostname
  networking.hostName = "hobbynix";

  # Enable features for this machine
  cchharris.nixos = {
    # Use the NAS's Nix cache (nix-cache.nix on the nas host). Falls back to
    # cache.nixos.org if it is unreachable (e.g. away from home).
    nixCacheClient.enable = true;
    nvidia = {
      enable = true;
      openDrivers = true;  # RTX 3080 (Ampere): open kernel modules are NVIDIA's recommended default
      optimus.enable = false;  # Single NVIDIA GPU, no Optimus
    };
    cosmic.enable = true;  # COSMIC only, like mainrig; Hyprland is off
    tailscale.enable = true;
    xrdp.enable = true;
    fail2ban.enable = true;
    gaming.enable = true;
    cachyos.enable = true;
    # CoolerControl. Case fans are on an NZXT Smart Device (V1, 1e71:1714, through
    # liquidctl); the board's headers need nct6775, loaded below.
    fanControl.enable = true;
    openrgb.enable = true;  # ASUS Aura on the board
    openrazer.enable = true;  # DeathAdder Elite and Huntsman
    flatpak.enable = true;  # and COSMIC Store
    sshAccess = {
      enable = true;
      clients = [ "razer-blade" "mainrig" ];
    };
  };

  # Nuvoton NCT6798D on the ROG STRIX B550-F GAMING WIFI II: the CPU and chassis
  # fan headers. The driver reaches it through ASUS WMI, so no acpi_enforce_resources.
  boot.kernelModules = [ "nct6775" ];

  # Bluetooth configuration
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

  # Enhanced SSH security (hobbynix is internet-facing)
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      AllowUsers = [ "cchharris" ];
    };
  };

  # 1Password
  programs._1password.enable = true;
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ "cchharris" ];
  };

  # zsh
  programs.zsh.enable = true;
  environment.shells = with pkgs; [ zsh ];
  users.defaultUserShell = pkgs.zsh;

  # ExpressVPN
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
    ExecStop = "${pkgs.expressvpn}/bin/expressvpn disconnect";
    TimeoutStopSec = "30";
  };
  systemd.services.expressvpn.postStop = ''
    ${pkgs.openresolv}/bin/resolvconf -d tun0.expressvpn 2>/dev/null || true
  '';
  environment.systemPackages = with pkgs; [ expressvpn ];

  # Seagate 2TB data drive (NTFS, always-on)
  fileSystems."/mnt/data" = {
    device = "/dev/disk/by-uuid/981fb539-0e6c-4f44-a5f2-89b7358a8853";
    fsType = "btrfs";
    options = [ "compress=zstd" "nofail" "x-systemd.automount" ];
  };

  # System state version
  system.stateVersion = "25.11";
}
