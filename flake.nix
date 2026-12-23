{
  description = "System configuration for cchharris";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hyprland.url = "github:hyprwm/Hyprland/v0.56.1";
    hyprtasking = {
      # matches hyprtasking's own hyprpm.toml compatibility pin for Hyprland v0.56.1.
      # No compatibility pin exists yet for v0.56.2 (latest), so staying one behind.
      url = "github:raybbian/hyprtasking/e68897e32fb5316bdfeae41268e6efb25a5dc4ea";
      inputs.hyprland.follows = "hyprland";
    };
    elephant.url = "github:abenz1267/elephant";
    walker = {
      url = "github:abenz1267/walker";
      inputs.elephant.follows = "elephant";
    };
    # Wraps Nix-built OpenGL/EGL apps (e.g. ghostty) so they find the host's real Mesa
    # driver on non-NixOS Linux, where /run/opengl-driver doesn't exist. Kept on its
    # own nixpkgs pin rather than following the main one, since nixGL's driver
    # detection is tested against specific mesa versions upstream.
    nixgl.url = "github:nix-community/nixGL";
    # linux-cachyos kernel (BORE scheduler + LTO) + matching nvidia driver builds,
    # via a binary cache. Deliberately NOT following our nixpkgs — chaotic-nyx's
    # cache is built against their own pinned nixpkgs revision, and following ours
    # would cause cache misses (forcing a from-source kernel build).
    chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable";
    catppuccin = {
      url = "github:catppuccin/nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Darkfiber theme files (home/modules/darkfiber.nix). Plain source, pinned in
    # flake.lock: theme changes only land on `nix flake update darkfiber`.
    darkfiber = {
      url = "github:Itszuvalex/darkfiber";
      flake = false;
    };
    # My productivity suite, from the local checkout: the repo is private. Only
    # mainrig uses it (nixos/modules/productivity-suite.nix).
    productivity-suite = {
      # Local branch with two gangway startup fixes. Drop ?ref once main has them.
      url = "git+file:///home/cchharris/Repos/bosun?ref=fix/gangway-start";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Secure Boot for systemd-boot (nixos/modules/secureboot.nix). Pinned to a
    # release tag: lanzaboote's main branch moves its options around.
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # RDP server for Wayland desktops (nixos/modules/lamco-rdp.nix). Each release
    # publishes its own flake tarball: change the version in both places.
    lamco-rdp-server = {
      url = "https://github.com/lamco-admin/lamco-rdp-server/releases/download/v1.4.6/lamco-rdp-server-nix-1.4.6.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Rex terminal multiplexer (home/modules/rex.nix). Prebuilt release binary on
    # the stable channel; flake.lock pins the exact release, `nix flake update rex`
    # moves to the newest. Not following our nixpkgs: it only uses nixpkgs for
    # patchelf/glibc around the binary, and its own pin is what upstream tests.
    rex.url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
  };

  outputs = { self, nixpkgs, home-manager, nix-darwin, ... }@inputs:
  let
    mkPkgs = system: import nixpkgs { inherit system; config.allowUnfree = true; };
  in {
    # razer-blade configuration (Hyprland)
    nixosConfigurations.razer-blade = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit inputs; };
      modules = [
        { nixpkgs.overlays = [ (final: prev: {
            expressvpn = final.callPackage ./pkgs/expressvpn.nix {};
            # egl-wayland2 1.0.1 returns fd 0 (stdin) instead of -1 on syncobj
            # creation failure, causing GLFenceEGL::ServerWait() to SIGSEGV in
            # Chromium-based browsers on NVIDIA Optimus Wayland. Fix is commit
            # aebd876 ("Return invalid fd on syncobj creation failure"), merged
            # Apr 28 2026 into main but not yet tagged as a release.
            egl-wayland2 = prev.egl-wayland2.overrideAttrs (_: {
              version = "1.0.2-unstable-2026-04-30";
              src = prev.fetchFromGitHub {
                owner = "NVIDIA";
                repo = "egl-wayland2";
                rev = "6d3d235808959a62259964c2dbd01ece594c1e7f";
                hash = "sha256-eFLxJ2SqnQjKfxwvbxMXcVDKPrdTpAuPE3H+SqDuSI4=";
              };
            });
            # openrazer 3.12.2 calls hid_report_raw_event() with 5 args but
            # Linux 6.18.33 changed its signature to require 6. Fixed in v3.12.3
            # (openrazer/openrazer commit ef57422, released 2026-05-21); nixpkgs
            # hasn't updated yet as of the 2026-05-23 nixos-unstable pin.
            linuxPackages = prev.linuxPackages.extend (_: lpPrev: {
              openrazer = lpPrev.openrazer.overrideAttrs (old: {
                src = prev.fetchFromGitHub {
                  owner = "openrazer";
                  repo = "openrazer";
                  tag = "v3.12.3";
                  hash = "sha256-X1NPqbugBdxD5Nt9wIwQADV4CuydGLpgKhlNazVdrIY=";
                };
                # Linux 7.2.0 has dropped strncpy() from the kernel's exported
                # string API entirely (kernel-wide hardening effort replacing
                # it with strscpy()) — confirmed by testing: re-adding
                # <linux/string.h> still left it undeclared, since the
                # declaration is gone, not missing an include. v3.12.3's
                # driver/*.c still call strncpy() directly; strscpy() takes
                # the same 3-arg form used at every call site and is a safe
                # drop-in (also guarantees NUL termination, unlike strncpy()).
                # Same fix duplicated in cachyos-kernel.nix's openrazer
                # override, for the same reason the src pin above is too.
                postPatch = (old.postPatch or "") + ''
                  sed -i 's/\bstrncpy(/strscpy(/g' \
                    driver/razerkbd_driver.c \
                    driver/razermouse_driver.c \
                    driver/razeraccessory_driver.c
                '';
              });
            });
        }) ]; }
        ./hardware/razer-blade.nix
        ./nixos/modules/defaults.nix
        ./nixos/modules/desktop-common.nix
        ./nixos/modules/nvidia.nix
        ./nixos/modules/gaming.nix
        ./nixos/modules/hyprland.nix
        ./nixos/modules/cosmic.nix
        ./nixos/modules/razer.nix
        ./nixos/modules/howdy.nix
        ./nixos/modules/tailscale.nix
        ./nixos/modules/cachyos.nix
        ./nixos/modules/cachyos-kernel.nix
        inputs.chaotic.nixosModules.default
        inputs.catppuccin.nixosModules.catppuccin
        ./nixos/modules/flatpak.nix
        ./nixos/modules/ssh-access.nix
        ./nixos/modules/openrgb.nix
        ./nixos/modules/streamdeck.nix
        ./nixos/modules/openrazer.nix
        ./nixos/modules/fan-control.nix
        ./nixos/modules/nix-cache-client.nix
        ./nixos/hosts/razer-blade.nix
        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.backupFileExtension = "backup";
          home-manager.users.cchharris = import ./home/razer-blade.nix;
          home-manager.extraSpecialArgs = { inherit inputs; };
          home-manager.sharedModules = [ inputs.catppuccin.homeModules.catppuccin ];
        }
      ];
    };

    # hobbynix configuration (Hyprland)
    nixosConfigurations.hobbynix = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit inputs; };
      modules = [
        { nixpkgs.overlays = [ (final: prev: {
            expressvpn = final.callPackage ./pkgs/expressvpn.nix {};
            egl-wayland2 = prev.egl-wayland2.overrideAttrs (_: {
              version = "1.0.2-unstable-2026-04-30";
              src = prev.fetchFromGitHub {
                owner = "NVIDIA";
                repo = "egl-wayland2";
                rev = "6d3d235808959a62259964c2dbd01ece594c1e7f";
                hash = "sha256-eFLxJ2SqnQjKfxwvbxMXcVDKPrdTpAuPE3H+SqDuSI4=";
              };
            });
        }) ]; }
        ./hardware/hobbynix.nix
        ./nixos/modules/defaults.nix
        ./nixos/modules/desktop-common.nix
        ./nixos/modules/nvidia.nix
        ./nixos/modules/gaming.nix
        ./nixos/modules/hyprland.nix
        ./nixos/modules/tailscale.nix
        ./nixos/modules/xrdp.nix
        ./nixos/modules/fail2ban.nix
        ./nixos/modules/cachyos.nix
        inputs.catppuccin.nixosModules.catppuccin
        ./nixos/modules/flatpak.nix
        ./nixos/modules/ssh-access.nix
        ./nixos/modules/openrgb.nix
        ./nixos/modules/streamdeck.nix
        ./nixos/modules/openrazer.nix
        ./nixos/modules/fan-control.nix
        ./nixos/modules/nix-cache-client.nix
        ./nixos/hosts/hobbynix.nix
        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.backupFileExtension = "backup";
          home-manager.users.cchharris = import ./home/hobbynix.nix;
          home-manager.extraSpecialArgs = { inherit inputs; };
          home-manager.sharedModules = [ inputs.catppuccin.homeModules.catppuccin ];
        }
      ];
    };

    # nas configuration (headless server — home-manager for shell + neovim only)
    nixosConfigurations.nas = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit inputs; };
      modules = [
        ./hardware/nas.nix
        ./nixos/modules/defaults.nix
        ./nixos/modules/tailscale.nix
        ./nixos/modules/fail2ban.nix
        ./nixos/modules/zfs.nix
        ./nixos/modules/nfs.nix
        ./nixos/modules/samba.nix
        ./nixos/modules/smartd.nix
        ./nixos/modules/zfs-vault.nix
        ./nixos/modules/vault-downloader.nix
        ./nixos/modules/monitoring.nix
        ./nixos/modules/lancache.nix
        ./nixos/modules/nix-cache.nix
        ./nixos/modules/talos-vm.nix
        ./nixos/hosts/nas.nix
        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.backupFileExtension = "backup";
          home-manager.users.cchharris = import ./home/nas.nix;
          home-manager.extraSpecialArgs = { inherit inputs; };
          home-manager.sharedModules = [ inputs.catppuccin.homeModules.catppuccin ];
        }
      ];
    };

    # aibox configuration (headless) — dual-GPU inference box, NVIDIA RTX 5080 + AMD RX 7900 XTX
    nixosConfigurations.aibox = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit inputs; };
      modules = [
        ./hardware/aibox.nix
        ./nixos/modules/defaults.nix
        ./nixos/modules/tailscale.nix
        ./nixos/modules/nvidia.nix
        ./nixos/modules/amdgpu.nix
        ./nixos/hosts/aibox.nix
      ];
    };

    # mainrig configuration (COSMIC) — main dev + gaming desktop
    nixosConfigurations.mainrig = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit inputs; };
      modules = [
        { nixpkgs.overlays = [ (final: prev: {
            egl-wayland2 = prev.egl-wayland2.overrideAttrs (_: {
              version = "1.0.2-unstable-2026-04-30";
              src = prev.fetchFromGitHub {
                owner = "NVIDIA";
                repo = "egl-wayland2";
                rev = "6d3d235808959a62259964c2dbd01ece594c1e7f";
                hash = "sha256-eFLxJ2SqnQjKfxwvbxMXcVDKPrdTpAuPE3H+SqDuSI4=";
              };
            });
        }) ]; }
        ./hardware/mainrig.nix
        ./nixos/modules/defaults.nix
        ./nixos/modules/desktop-common.nix
        ./nixos/modules/nvidia.nix
        ./nixos/modules/gaming.nix
        ./nixos/modules/cosmic.nix
        ./nixos/modules/tailscale.nix
        ./nixos/modules/cachyos-kernel.nix
        inputs.chaotic.nixosModules.default
        inputs.lanzaboote.nixosModules.lanzaboote
        ./nixos/modules/cachyos.nix
        ./nixos/modules/secureboot.nix
        inputs.lamco-rdp-server.nixosModules.default
        ./nixos/modules/lamco-rdp.nix
        inputs.catppuccin.nixosModules.catppuccin
        ./nixos/modules/flatpak.nix
        ./nixos/modules/ssh-access.nix
        ./nixos/modules/openrgb.nix
        ./nixos/modules/streamdeck.nix
        ./nixos/modules/openrazer.nix
        ./nixos/modules/fan-control.nix
        ./nixos/modules/nix-cache-client.nix
        ./nixos/modules/productivity-suite.nix
        ./nixos/hosts/mainrig.nix
        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.backupFileExtension = "backup";
          home-manager.users.cchharris = import ./home/mainrig.nix;
          home-manager.extraSpecialArgs = { inherit inputs; };
          home-manager.sharedModules = [ inputs.catppuccin.homeModules.catppuccin ];
        }
      ];
    };

    darwinConfigurations.mac = nix-darwin.lib.darwinSystem {
      system = "aarch64-darwin";
      specialArgs = { inherit inputs; };
      modules = [
        ./darwin/modules/defaults.nix
        home-manager.darwinModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.backupFileExtension = "backup";
          home-manager.users.cchharris = import ./home/base-darwin.nix;
          home-manager.extraSpecialArgs = { inherit inputs; };
        }
      ];
    };

    homeConfigurations.cchharris = home-manager.lib.homeManagerConfiguration {
      pkgs = mkPkgs "x86_64-linux";
      extraSpecialArgs = { inherit inputs; };
      modules = [ inputs.catppuccin.homeModules.catppuccin ./home/base.nix ];
    };

    homeConfigurations."work-mac" = home-manager.lib.homeManagerConfiguration {
      pkgs = mkPkgs "aarch64-darwin";
      extraSpecialArgs = { inherit inputs; };
      modules = [ inputs.catppuccin.homeModules.catppuccin ./home/work-mac.nix ];
    };

    # work-linux: standalone home-manager for non-NixOS work machines.
    # Apply with: nix run github:nix-community/home-manager/master -- switch --flake ~/dotfiles#work-linux --impure
    # (--impure is required so builtins.getEnv "USER" resolves at build time)
    homeConfigurations."work-linux" = home-manager.lib.homeManagerConfiguration {
      pkgs = mkPkgs "x86_64-linux";
      extraSpecialArgs = { inherit inputs; };
      modules = [ inputs.catppuccin.homeModules.catppuccin ./home/work-linux.nix ];
    };
  };
}
