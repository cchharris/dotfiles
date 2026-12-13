# Rex (superlogical.com/rex): terminal multiplexer from the Ghostty team.
# Packaged by Rex's own flake (prebuilt, unfree binary; the flake allows it itself).
# There's no Linux client app yet, so on Linux this gives the `rex` CLI and a
# personal server that the Mac, iOS and Windows clients can attach to.
{ config, lib, pkgs, inputs, ... }:

let
  cfg = config.cchharris.home.rex;
in {
  imports = [ inputs.rex.homeManagerModules.default ];

  options.cchharris.home.rex = {
    enable = lib.mkEnableOption "Rex terminal multiplexer";
    server = lib.mkOption {
      type = lib.types.bool;
      # On macOS the Rex app runs the server; the systemd user service is Linux only.
      default = pkgs.stdenv.hostPlatform.isLinux;
      description = "Run a personal Rex server as a systemd user service.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Also installs xterm-rex terminfo and adds the ssh guard to ~/.ssh/config
    # (needs programs.ssh, which git.nix turns on).
    programs.rex.enable = true;
    # Starts at login, stops at logout. `loginctl enable-linger` keeps it up while
    # logged out. Switches don't restart it: `systemctl --user restart rex` after updates.
    services.rex.enable = cfg.server;
  };
}
