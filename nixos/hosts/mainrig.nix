# mainrig host configuration — main dev + gaming desktop (AMD Ryzen 9 9950X, RTX 5080)
{ config, lib, pkgs, ... }:

{
  # Hostname
  networking.hostName = "mainrig";

  # Enable features for this machine
  cchharris.nixos = {
    # Use the NAS's Nix cache (nix-cache.nix on the nas host). Falls back to
    # cache.nixos.org if it is unreachable.
    nixCacheClient.enable = true;
    nvidia = {
      enable = true;
      openDrivers = true;  # required for RTX 50-series (Blackwell) — closed driver doesn't support it
      optimus.enable = false;  # single GPU desktop
    };
    gaming = {
      enable = true;
      forceNvidia = true;  # the 9950X iGPU drives the dock, and COSMIC would start Steam on it
      libraryDirs = [ "/mnt/games-primary" ];
    };
    cosmic.enable = true;  # COSMIC only for now; Hyprland is off
    tailscale.enable = true;
    cachyos.enable = true;
    cachyosKernel.enable = true;  # needs 7.1 or newer, see below
    lamcoRdp.enable = true;  # RDP over Tailscale; licensed for one host only
    openrgb.enable = true;  # case, fan, RAM and dock lighting
    fanControl = {
      enable = true;  # CoolerControl: radiator fans sat at 25% PWM without it
      nzxtCommandDelay = true;  # fan 2 ignored its curve without it
    };
    flatpak.enable = true;  # and COSMIC Store
    streamDeck.enable = true;  # OpenDeck from Flathub
    productivitySuite.enable = true;  # bosun, hawser, gangway, lookout, berth
    openrazer.enable = true;  # Huntsman, Basilisk and Goliathus; OpenRGB has the dock's lights
    sshAccess = {
      enable = true;
      clients = [ "razer-blade" "hobbynix" ];
      # TODO: keysOnly = true once a key login has worked
    };
    secureboot.enable = true;  # lanzaboote; keys in /var/lib/sbctl (see nixos/modules/secureboot.nix)
  };

  # Any other kernel has to be 7.1 or newer (linuxPackages_latest is fine, the default
  # LTS isn't): the MT7925 Bluetooth chip often times out while loading its firmware
  # ("Execution of wmt command timed out"), and 6.18 lacks the driver fix that resets
  # it and retries.

  # zram swap instead of a disk swap partition — comfortable given 64GB RAM
  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };

  services.openssh.settings.AllowUsers = [ "cchharris" ];

  # The mouse is wired here, and its idle wireless receiver never reports a battery
  # level: the daemon asked again every 10 s and filled the kernel log.
  hardware.openrazer.batteryNotifier.enable = false;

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
