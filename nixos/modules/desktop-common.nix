# Common desktop environment features (audio, printing, applications)
# Shared between GNOME and Hyprland configurations
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.desktop-common;

in {
  options.cchharris.nixos.desktop-common = {
    enable = lib.mkEnableOption "common desktop environment features";
  };

  config = lib.mkIf cfg.enable {
    # Discord 1.0.171 as first packaged can't find its own modules and quits right
    # after launch ("Cannot find module 'discord_desktop_core'", nixpkgs #587050).
    # nixpkgs fixed it on 2026-12-02: this only touches that version, delete it once
    # flake.lock is past that date.
    nixpkgs.overlays = [
      (final: prev: {
        discord = if prev.discord.version != "1.0.171" then prev.discord else prev.discord.override {
          unwrappedDiscord = prev.discord.unwrappedDiscord.overrideAttrs (old: {
            nativeBuildInputs = old.nativeBuildInputs ++ [ final.jq ];
            postInstall = (old.postInstall or "") + ''
              app=$out/opt/Discord
              jq --arg root "$app/modules" '. + { disableUpdater: true, localModulesRoot: $root }' \
                "$app/resources/build_info.json" > build_info.json
              install -m444 build_info.json "$app/resources/build_info.json"
            '';
          });
        };
      })
    ];

    # Audio with PipeWire (shared by both GNOME and Hyprland)
    services.pulseaudio.enable = false;
    security.rtkit.enable = true;
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
    };

    # Printing (shared by both)
    services.printing.enable = true;

    # Common desktop applications
    programs.firefox.enable = true;

    # Force Microsoft Edge to use dark theme via managed policy
    environment.etc."opt/edge/policies/managed/dark-theme.json".text = builtins.toJSON {
      ForceDarkModeEnabled = true;
    };

    # Force-install the "Claude in Chrome" extension via managed policy — same
    # mechanism as the Edge dark-theme policy above, pointed at Chrome's policy
    # dir instead. Note: force-installed extensions can't be disabled/removed
    # from chrome://extensions (shown as "installed by your administrator").
    environment.etc."opt/chrome/policies/managed/claude-extension.json".text = builtins.toJSON {
      ExtensionInstallForcelist = [
        "fcoeoabgfenejglbffodgkkbkcdhcgfn;https://clients2.google.com/service/update2/crx"
      ];
    };

    # Claude Desktop downloads its own Claude Code CLI into
    # ~/.config/Claude/claude-code/<ver>/<hash>/claude, a generic-linux ELF
    # (needs only glibc) that it hash-checks, so it can't be patched or swapped
    # for the nixpkgs build. nix-ld supplies /lib64/ld-linux-x86-64.so.2 for it;
    # without it Code sessions fail with exit 127 (stub-ld).
    programs.nix-ld.enable = true;

    # UPower — required by AstalBattery (hyprpanel battery widget uses D-Bus)
    services.upower.enable = true;

    # Bluetooth manager (used by hyprpanel bluetooth widget)
    services.blueman.enable = true;

    # 1Password GUI + SSH agent (polkit integration required for system unlock)
    programs._1password.enable = true;
    programs._1password-gui = {
      enable = true;
      polkitPolicyOwners = [ "cchharris" ];
    };
    # 1Password is the SSH agent. gnome-keyring (pulled in by COSMIC) would
    # otherwise start gcr's agent and point the session's SSH_AUTH_SOCK at it.
    services.gnome.gcr-ssh-agent.enable = false;
    # COSMIC starts through a bash login shell, which doesn't read
    # home-manager's variables. Without this it prints "Environment variable
    # $SSH_AUTH_SOCK not set" on the black screen at login and logout.
    environment.extraInit = ''
      if [ -z "$SSH_AUTH_SOCK" ] && [ -d "$HOME/.1password" ]; then
        export SSH_AUTH_SOCK="$HOME/.1password/agent.sock"
      fi
    '';

    # KDE Connect (phone integration: notifications, clipboard sync, file transfer)
    programs.kdeconnect.enable = true;

    # KDE Connect / GSConnect firewall ports (required on all DEs)
    networking.firewall = {
      allowedTCPPortRanges = [{ from = 1714; to = 1764; }];
      allowedUDPPortRanges = [{ from = 1714; to = 1764; }];
    };

    # Common desktop packages
    environment.systemPackages = with pkgs; [
      (microsoft-edge.override {
        # Force XWayland when Edge would render and decode on NVIDIA. Edge 150
        # on native Wayland SIGSEGVs ~4min after a VA-API "vaEndPicture
        # failed, internal decoding error" during video playback (2
        # reproductions, 2026-09-13), and Edge 156 floods EGL_BAD_MATCH dmabuf
        # import errors. Optimus laptops are exempt: under PRIME offload Edge
        # runs entirely on the Intel iGPU (Mesa + iHD VA-API), which was clean
        # on native Wayland (2026-10-26).
        commandLineArgs = lib.optionals
          (config.cchharris.nixos.nvidia.enable && !config.cchharris.nixos.nvidia.optimus.enable)
          [ "--ozone-platform=x11" ];
      })
      (callPackage ../../pkgs/claude-desktop.nix {})  # Claude Desktop GUI (official .deb, repackaged)
      (callPackage ../../pkgs/herdr-app.nix {})  # Herdr desktop app; its herdr-core comes from home/modules/shell.nix
      google-chrome  # needed for the "Claude in Chrome" extension — Edge doesn't support it
      discord
      # Discord's new Rust client, beside the old one: Discord can't install it itself,
      # because its updater is off in the Nix package. Needs Nitro (early access).
      (pkgs.discord-phoenix or (callPackage ../../pkgs/discord-phoenix/package.nix {}))
      bluez-tools  # bt-device/bt-adapter required by HyprPanel bluetooth menu
      libva-utils  # provides vainfo for diagnosing VA-API / hardware decode issues

      gimp

      # GStreamer codec plugins (H.264, H.265, AV1, VP8/9, MP3, etc.)
      gst_all_1.gst-plugins-good
      gst_all_1.gst-plugins-bad
      gst_all_1.gst-plugins-ugly
      gst_all_1.gst-libav  # ffmpeg backend (covers most proprietary formats)
    ];
  };
}
