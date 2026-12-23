# COSMIC desktop user settings
#
# COSMIC stores each setting as its own small file under
# ~/.config/cosmic/<component>/v<N>/<key>, and its Settings app rewrites them in
# place. Symlinking them from the Nix store would make them read-only, so this
# module copies the repo's copies (home/cosmic/config) into place instead.
#
# home/cosmic/config is shared by every COSMIC machine. A machine with
# `cosmic.hostConfig = "<name>"` also gets home/cosmic/<name>, which wins.
#
# Workflow: tune COSMIC in its Settings app, run `cosmic-capture` to copy every
# setting that differs from the repo into it (into the machine's own folder if it
# has one), review the `git diff`, commit.
#
# Activation only writes a key when its repo copy changed since the last
# activation (tracked in ~/.local/state/cosmic-dotfiles), so a rebuild doesn't
# undo GUI tweaks that haven't been captured yet.
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.home.cosmic;
  repoConfig =
    if cfg.hostConfig == null then ../cosmic/config
    else pkgs.runCommand "cosmic-config-${cfg.hostConfig}" { } ''
      cp -r --no-preserve=mode ${../cosmic/config} $out
      cp -r --no-preserve=mode ${../cosmic + "/${cfg.hostConfig}"}/. $out/
    '';

  bool = b: if b then "r#true" else "r#false";
  ronLayout = outputs: ''
    ${"        "}[
    ${lib.concatMapStrings (o: ''
      ${"            "}(
      ${"                "}connector: "${o.connector}",
      ${"                "}make: "${o.make}",
      ${"                "}model: "${o.model}",
      ${"            "}),
    '') outputs}${"        "}]: [
    ${lib.concatMapStrings (o: ''
      ${"            "}(
      ${"                "}mode: ((${toString o.width}, ${toString o.height}), Some(${toString o.refresh})),
      ${"                "}vrr: ${bool o.vrr},
      ${"                "}scale: ${o.scale},
      ${"                "}transform: Normal,
      ${"                "}position: (${toString o.x}, 0),
      ${"                "}enabled: ${bool o.enabled},
      ${"                "}xwayland_primary: ${lib.boolToString o.primary},
      ${"            "}),
    '') outputs}${"        "}],
  '';
  declaredOutputs = pkgs.writeText "cosmic-outputs.ron"
    (lib.concatMapStrings ronLayout cfg.displayLayouts);

  cosmicCapture = pkgs.writeShellScriptBin "cosmic-capture" ''
    set -euo pipefail
    live="''${XDG_CONFIG_HOME:-$HOME/.config}/cosmic"
    defaults=/run/current-system/sw/share/cosmic
    shared="$HOME/dotfiles/home/cosmic/config"
    repo="''${1:-$HOME/dotfiles/home/cosmic/${if cfg.hostConfig == null then "config" else cfg.hostConfig}}"

    cd "$live"
    count=0
    while IFS= read -r -d "" f; do
      f=''${f#./}
      case "$f" in
        # Generated from the *.Builder settings; capturing the Builder is enough
        com.system76.CosmicTheme.Dark/*|com.system76.CosmicTheme.Light/*) continue ;;
      esac
      # What this machine would get now: its own copy, the shared one, or the default
      now="$repo/$f"
      [ -f "$now" ] || now="$shared/$f"
      [ -f "$now" ] || now="$defaults/$f"
      if ! cmp -s "$f" "$now" 2>/dev/null; then
        mkdir -p "$repo/$(dirname "$f")"
        cp "$f" "$repo/$f"
        echo "captured $f"
        count=$((count + 1))
      fi
    done < <(find . -type f -print0 | sort -z)
    echo "$count setting(s) updated in $repo; review with git diff"
  '';
in {
  options.cchharris.home.cosmic = {
    enable = lib.mkEnableOption "COSMIC desktop user settings";

    hostConfig = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "mainrig";
      description = "Folder in home/cosmic with this machine's own settings, on top of the shared ones.";
    };

    displayLayouts = lib.mkOption {
      type = lib.types.listOf (lib.types.listOf lib.types.attrs);
      default = [ ];
      description = ''
        Display layouts, one per set of connected monitors, each sorted by
        connector. COSMIC saves a layout per set of connector names, so a dock
        that renumbers its outputs looks like new monitors and falls back to
        defaults. Applied at boot when changed here; tweaks made in Settings
        are kept until then, except that a monitor declared on is turned back
        on at boot. See home/mainrig.nix.
      '';
    };

    displayLayoutsFile = lib.mkOption {
      type = lib.types.path;
      internal = true;
      readOnly = true;
      default = declaredOutputs;
      description = "displayLayouts in cosmic-comp's format, for the login screen (nixos/modules/cosmic.nix).";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = with pkgs; [
      cosmicCapture
      # Theme browser for cosmic-themes.org, plus layout presets
      cosmic-ext-tweaks
      # Panel applets: place them under Panel → Configure applets
      cosmic-ext-applet-minimon            # CPU/GPU/memory/network monitor
      cosmic-ext-applet-caffeine           # stay-awake toggle
      cosmic-ext-applet-privacy-indicator  # camera/mic/screen-share in use
      cosmic-ext-applet-weather
      cosmic-ext-applet-workspace-icons    # app icons on each workspace
    ];

    # Hyprland starts these from its own config (hl.exec_cmd), so only COSMIC
    # gets XDG autostart entries; OnlyShowIn keeps Hyprland's XDG autostart
    # from launching them a second time. 1Password is also the SSH agent, so
    # without it git push and commit signing fail.
    xdg.configFile = lib.mapAttrs' (name: exec: lib.nameValuePair "autostart/${name}.desktop" {
      text = ''
        [Desktop Entry]
        Type=Application
        Name=${name}
        Exec=${exec}
        OnlyShowIn=COSMIC;
        X-GNOME-Autostart-enabled=true
      '';
    }) {
      "1password" = "1password --silent";
      trayscale = "trayscale --hide-window";
      expressvpn-client = "expressvpn-client";
    } // {
      # services.blueman autostarts its tray applet in every desktop. COSMIC
      # has its own Bluetooth applet, so this same-named user entry (which
      # shadows the system one) keeps blueman-applet out of COSMIC only.
      "autostart/blueman.desktop".text = ''
        [Desktop Entry]
        Type=Application
        Name=Blueman Applet
        Exec=blueman-applet
        NotShowIn=COSMIC;
      '';
    };

    home.activation.cosmicConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      src=${repoConfig}
      live="${config.xdg.configHome}/cosmic"
      state="${config.xdg.stateHome}/cosmic-dotfiles"
      (cd "$src" && find . -type f ! -name .gitkeep) | while IFS= read -r f; do
        f=''${f#./}
        if ! cmp -s "$src/$f" "$state/$f" 2>/dev/null; then
          run mkdir -p "$live/$(dirname "$f")" "$state/$(dirname "$f")"
          run install -m 644 "$src/$f" "$live/$f"
          run install -m 644 "$src/$f" "$state/$f"
        fi
      done
    '';

    # A running cosmic-comp would overwrite the file, so during a session this
    # waits for the next boot (home-manager activates before login).
    home.activation.cosmicOutputs = lib.mkIf (cfg.displayLayouts != [ ])
      (lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        stamp="${config.xdg.stateHome}/cosmic-dotfiles/outputs.ron"
        if ${pkgs.procps}/bin/pgrep -u "$(id -u)" cosmic-comp >/dev/null; then
          echo "COSMIC is running: display layouts will be checked at the next boot"
        elif cmp -s ${declaredOutputs} "$stamp" 2>/dev/null; then
          run ${pkgs.python3}/bin/python3 ${../cosmic/merge-outputs.py} --repair ${declaredOutputs} \
            "${config.xdg.stateHome}/cosmic-comp/outputs.ron" || true
        else
          if run ${pkgs.python3}/bin/python3 ${../cosmic/merge-outputs.py} ${declaredOutputs} \
              "${config.xdg.stateHome}/cosmic-comp/outputs.ron"; then
            run mkdir -p "$(dirname "$stamp")"
            run install -m 644 ${declaredOutputs} "$stamp"
          fi
        fi
      '');
  };
}
