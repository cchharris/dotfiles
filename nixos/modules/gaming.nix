# Gaming support module (Steam, Proton)
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.gaming;

  nonSteamLaunchersScript = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/moraroy/NonSteamLaunchers-On-Steam-Deck/0a0748bf7812daa1a1442bfdf29887e90634a972/NonSteamLaunchers.sh";
    hash = "sha256-92WKc25tPyyRlsfL/2UIzNNryG19TUEVke2+CmMcbYQ=";
  };

  # NSL restarts Steam with `nohup /usr/bin/steam &`, but that would start Steam
  # inside steam-run's sandbox, which is torn down when NSL exits. Launch it via
  # the systemd user manager instead so it runs outside the sandbox.
  nonSteamLaunchersPatched = pkgs.runCommand "NonSteamLaunchers.sh" {} ''
    substitute ${nonSteamLaunchersScript} $out \
      --replace-fail 'nohup /usr/bin/steam -silent %U &>/dev/null &' \
        '${pkgs.systemd}/bin/systemd-run --user --collect --quiet -- ${config.programs.steam.package}/bin/steam -silent'
  '';

  # Packages whose GI typelibs are needed for the GTK3 Python GUI
  gi-deps = with pkgs; [ gtk3 glib.out pango.out gdk-pixbuf atk harfbuzz gobject-introspection ];
  gi-typelib-path = pkgs.lib.makeSearchPath "lib/girepository-1.0" gi-deps;

  # Single Python env reused in both the wrapper PATH and the /usr/bin/python3 symlink
  nsl-python = pkgs.python3.withPackages (ps: [ ps.pygobject3 ps.certifi ]);

  deps = pkgs.lib.makeBinPath [
    pkgs.bash pkgs.curl pkgs.wget pkgs.jq
    pkgs.zenity pkgs.unzip pkgs.p7zip pkgs.rsync
    nsl-python pkgs.winetricks pkgs.cabextract
    pkgs.gnused pkgs.gawk pkgs.coreutils pkgs.findutils
    # NSL runs `killall steam` and then waits for Steam to exit: without killall it
    # waits forever after the first scan and its window never opens
    pkgs.psmisc
    # Launcher picker GUI sizes itself from xrandr; without it the Python crashes
    # and NSL reports "No launchers selected"
    pkgs.xrandr
  ];

  # NixOS-specific wrapping notes:
  #
  # NSL is a Steam Deck tool that assumes a standard FHS Linux environment. Several
  # layers of wrapping are needed to make it work on NixOS:
  #
  # 1. GTK3 GUI: GI_TYPELIB_PATH must be set so Python's gi module can find Gtk-3.0.
  #    glib and pango must use .out (not the default -bin output) to get their typelibs.
  #
  # 2. Proton/steam-runtime: NSL invokes steam-runtime/run.sh which contains FHS
  #    dynamically-linked binaries that can't run on NixOS. The entire script must run
  #    inside `steam-run` to get the FHS environment Proton needs.
  #
  # 3. PATH priority: steam-run prepends its own FHS paths, overriding our Nix Python
  #    (which has gi/certifi). Fix: store deps in env vars before entering steam-run,
  #    then re-prepend them inside a bash -c subshell after entering the FHS env.
  #
  # 4. /usr/bin/python3: NSLGameScanner.service hardcodes this path. Handled via
  #    systemd.tmpfiles.rules below — symlinked to nsl-python.
  #
  # 5. Steam restart: patched to go through `systemd-run --user` (see
  #    nonSteamLaunchersPatched above).
  nonSteamLaunchers = pkgs.stdenvNoCC.mkDerivation {
    name = "non-steam-launchers";
    dontUnpack = true;
    installPhase = ''
      # Wrapper script
      mkdir -p $out/bin
      cat > $out/bin/non-steam-launchers << EOF
      #!${pkgs.bash}/bin/bash
      export _NSL_DEPS="${deps}"
      export _NSL_GI_TYPELIB="${gi-typelib-path}"
      exec steam-run ${pkgs.bash}/bin/bash -c 'export PATH="\$_NSL_DEPS:\$PATH"; export GI_TYPELIB_PATH="\$_NSL_GI_TYPELIB"; exec ${pkgs.bash}/bin/bash ${nonSteamLaunchersPatched} "\$@"' -- "\$@"
      EOF
      chmod +x $out/bin/non-steam-launchers

      # Desktop entry (metadata from official .desktop, Exec points to nix wrapper)
      mkdir -p $out/share/applications
      cat > $out/share/applications/non-steam-launchers.desktop << EOF
      [Desktop Entry]
      Name=NonSteamLaunchers
      Name[en_US]=NonSteamLaunchers
      GenericName=
      GenericName[en_US]=
      Comment=
      Comment[en_US]=
      Exec=$out/bin/non-steam-launchers
      Icon=uav
      Terminal=false
      Type=Application
      Categories=Game;
      StartupNotify=true
      X-DBUS-ServiceName=
      X-DBUS-StartupType=
      X-KDE-SubstituteUID=false
      X-KDE-Username=
      EOF
    '';
  };
in {
  options.cchharris.nixos.gaming = {
    enable = lib.mkEnableOption "gaming support (Steam, Proton)";
    forceNvidia = lib.mkEnableOption "running Steam and its games on the NVIDIA card on a desktop whose CPU has an iGPU in use too";
    libraryDirs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "/mnt/games" ];
      description = "Mount points of game drives to hand to the user: a new drive's root belongs to root, and Steam can't make its library there.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Steam/Proton scripts use #!/bin/bash shebangs; NixOS only provides /bin/sh
    systemd.tmpfiles.rules = [
      # L+ replaces an existing link, so these follow store path changes. Plain L
      # leaves the old link, which dangles once that store path is garbage-collected
      # (/bin is a link to /usr/bin)
      "L+ /usr/bin/bash - - - - ${pkgs.bash}/bin/bash"
      # NSLGameScanner.service hardcodes /usr/bin/python3 which doesn't exist on NixOS
      "L+ /usr/bin/python3 - - - - ${nsl-python}/bin/python3"
    ] ++ map (dir: "d ${dir} 0755 cchharris users -") cfg.libraryDirs;

    # nixpkgs now makes /bin a link to /usr/bin. Its switch-over only expects sh in the
    # old /bin directory: our bash link there made it fail and leave /.bin.tmp behind,
    # and then every later activation failed too. Clear both first. Drop this once
    # razer-blade, hobbynix and mainrig have all switched to nixpkgs 2026-12-16 or newer.
    system.activationScripts.usrMergeCleanup = ''
      if [ ! -L /bin ]; then
        rm -f /bin/bash
      fi
      if [ -d /.bin.tmp ] && [ ! -L /.bin.tmp ]; then
        rm -f /.bin.tmp/bash /.bin.tmp/bin /.bin.tmp/sh
        rmdir /.bin.tmp
      fi
    '';
    system.activationScripts.binsh.deps = [ "usrMergeCleanup" ];

    # bwrap 0.11.x refuses to run when it inherits ambient capabilities from
    # Hyprland's CAP_SYS_NICE security wrapper. Override only the steam FHS
    # launcher to drop ambient/inheritable caps before bwrap — this leaves the
    # system-wide pkgs.bubblewrap untouched so flatpak builds aren't affected.
    programs.steam = {
      enable = true;
      extraCompatPackages = with pkgs; [
        proton-ge-bin
      ];
      # steamui.so (Aug 2026 client) dlmopens libXtst.so.6 but the steam FHS
      # doesn't pull in 32-bit libXtst by default — add it explicitly.
      extraPackages = [ pkgs.pkgsi686Linux.libxtst ];
      package = pkgs.steam.override {
        # With an iGPU next to the NVIDIA card, run Steam and everything it launches
        # (games, Proton, and the NonSteamLaunchers like Battle.net) on NVIDIA.
        extraEnv = lib.optionalAttrs (config.cchharris.nixos.nvidia.optimus.enable || cfg.forceNvidia) {
          __NV_PRIME_RENDER_OFFLOAD = "1";
          __NV_PRIME_RENDER_OFFLOAD_PROVIDER = "NVIDIA-G0";
          __GLX_VENDOR_LIBRARY_NAME = "nvidia";
          __VK_LAYER_NV_optimus = "NVIDIA_only";
          # COSMIC starts apps with VK_LOADER_DRIVERS_SELECT=*intel* (*radeon* on
          # AMD) to pin them to the iGPU, which hides the NVIDIA Vulkan driver
          # from every game
          VK_LOADER_DRIVERS_SELECT = if cfg.forceNvidia then "*nvidia*" else "*nvidia*,*intel*";
        };
        buildFHSEnv = pkgs.buildFHSEnv.override {
          # capsh's "--" passes remaining args to bash rather than exec'ing directly,
          # so we compile a tiny C binary that clears ambient/inheritable caps via
          # prctl+capset syscalls and then execv's the real bwrap. No shell involved.
          bubblewrap = pkgs.runCommandCC "bwrap" {} ''
            mkdir -p $out/bin
            cat > wrapper.c << 'CSRC'
            #include <sys/prctl.h>
            #include <sys/syscall.h>
            #include <unistd.h>
            #define PR_CAP_AMBIENT 47
            #define PR_CAP_AMBIENT_CLEAR_ALL 4
            #define CAP_VERSION3 0x20080522
            typedef unsigned int u32;
            struct cap_hdr { u32 version; int pid; };
            struct cap_dat { u32 effective; u32 permitted; u32 inheritable; };
            int main(int argc, char *argv[]) {
              struct cap_hdr h = { CAP_VERSION3, 0 };
              struct cap_dat d[2] = {0};
              prctl(PR_CAP_AMBIENT, PR_CAP_AMBIENT_CLEAR_ALL, 0, 0, 0);
              syscall(SYS_capget, &h, d);
              d[0].inheritable = 0;
              d[1].inheritable = 0;
              syscall(SYS_capset, &h, d);
              execv("${pkgs.bubblewrap}/bin/bwrap", argv);
              return 1;
            }
            CSRC
            $CC -O2 -o $out/bin/bwrap wrapper.c
          '';
        };
      };
    };

    # Games request this on launch (via libgamemode) for a temporary CPU governor/
    # priority bump and inhibited screensaver, reverting when the game exits.
    programs.gamemode.enable = true;

    environment.systemPackages = with pkgs; [
      protonup-qt
      prismlauncher  # Minecraft: modpacks, and test instances for my mods
      nonSteamLaunchers
      gamescope
      # WoW addon manager (CurseForge, Wago, WoWInterface, GitHub). Point it at
      # the Battle.net Proton prefix's "World of Warcraft" folder, under
      # ~/.local/share/Steam/steamapps/compatdata/NonSteamLaunchers/pfx/drive_c
      wowup-cf
    ];
  };
}
