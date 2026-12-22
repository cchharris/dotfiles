# RDP into the running COSMIC desktop with Lamco RDP Server (xrdp only does X11)
#
# https://github.com/lamco-admin/lamco-rdp-server, BUSL-1.1: free for a single
# server instance, so enable it on ONE host only. The package and the NixOS module
# come from the `lamco-rdp-server` flake input. To update, put the new version in
# the input's URL (each release publishes its own tarball).
#
# - Reachable over Tailscale only: port 3389 is closed on every other interface.
# - Sign-in is the desktop user's system password (PAM) over TLS.
# - Socket-activated: it starts when a client connects and asks COSMIC for the
#   screen only after that client has signed in. The first time, someone at the
#   machine picks the screen and "Always allow" in COSMIC's dialog.
# - It shares the logged-in desktop, so after a reboot log in locally first.
{ config, lib, ... }:

let
  cfg = config.cchharris.nixos.lamcoRdp;
in {
  options.cchharris.nixos.lamcoRdp = {
    enable = lib.mkEnableOption "Lamco RDP Server for the running Wayland desktop, over Tailscale only";
  };

  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = config.cchharris.nixos.tailscale.enable;
      message = "lamcoRdp is only opened on tailscale0: enable cchharris.nixos.tailscale too.";
    }];

    programs.lamco-rdp-server.enable = true;

    # NixOS ignores the unit's [Install] section, so pull the socket in here
    systemd.user.targets.graphical-session.wants = [ "app-io.lamco.rdp-server.socket" ];

    networking.firewall.interfaces.tailscale0 = {
      allowedTCPPorts = [ 3389 ];
      allowedUDPPorts = [ 3389 ];
    };
  };
}
