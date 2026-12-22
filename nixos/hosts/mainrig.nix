# mainrig host configuration — main dev + gaming desktop (AMD Ryzen 9 9950X, RTX 5080)
{ config, lib, pkgs, ... }:

{
  # Hostname
  networking.hostName = "mainrig";

  # Enable features for this machine
  cchharris.nixos = {
    # Use the NAS's Nix cache (nix-cache.nix on the nas host). Falls back to
    # cache.nixos.org if it is unreachable.
    nixCacheClient = {
      enable = true;
      publicKey = "nas.home:eM8MwxmFJwDMTB47j/5R7XAf8Vgg+HceUvVFlxNqWWs=";
    };
    nvidia = {
      enable = true;
      openDrivers = true;  # required for RTX 50-series (Blackwell) — closed driver doesn't support it
      optimus.enable = false;  # single GPU desktop
    };
    gaming = {
      enable = true;
      forceNvidia = true;  # the 9950X iGPU drives the dock, and COSMIC would start Steam on it
    };
    cosmic.enable = true;  # COSMIC only for now; Hyprland is off
    tailscale.enable = true;
    cachyos.enable = true;  # tweaks only, on the stock kernel (cachyosKernel is razer-blade's)
    lamcoRdp.enable = true;  # RDP over Tailscale; licensed for one host only
    openrgb.enable = true;  # case, fan, RAM and Razer lighting
    secureboot.enable = true;  # lanzaboote; keys in /var/lib/sbctl (see nixos/modules/secureboot.nix)
  };

  # Newest kernel instead of the default LTS one: the MT7925 Bluetooth chip often
  # times out while loading its firmware ("Execution of wmt command timed out"),
  # and 6.18 lacks the driver fix that resets it and retries.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # zram swap instead of a disk swap partition — comfortable given 64GB RAM
  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };

  # The game drive's root is created owned by root: give it to the user so Steam
  # can make its library there.
  systemd.tmpfiles.rules = [ "d /mnt/games-primary 0755 cchharris users -" ];

  # Flatpak with Flathub. NixOS only installs COSMIC Store when Flatpak is on,
  # and the store lists nothing without a remote.
  services.flatpak.enable = true;
  systemd.services.flathub-remote = {
    description = "Add the Flathub Flatpak remote";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    path = [ pkgs.flatpak ];
    script = "flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      Restart = "on-failure";
      RestartSec = 30;
    };
  };

  # SSH in from the other machines, one dedicated 1Password key per client (see
  # nas.nix). TODO: PasswordAuthentication = false once a key login has worked.
  services.openssh.settings = {
    PermitRootLogin = "no";
    AllowUsers = [ "cchharris" ];
  };
  users.users.cchharris.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAOfqp7e+ZAPS7GjuLF7el6JMYIHLD3eLYz+HYG+PQaF" # razer-blade
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBf0rftj3rBkAvJSi9KYpb2k2VViVhE5D1e/XtD/BhS6" # hobbynix
  ];

  # Thunderbolt/USB4 device authorization. The Razer Thunderbolt 5 Dock's USB devices
  # stay off until it is approved once: sudo boltctl enroll --policy auto <uuid>
  services.hardware.bolt.enable = true;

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

  # System state version
  system.stateVersion = "26.05";
}
