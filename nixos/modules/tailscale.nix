# Tailscale VPN module
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.nixos.tailscale;

  # tailscaled 1.104 rejects the NotifyInitialNetMap and NotifyRateLimit IPN bus
  # bits that trayscale 0.19 subscribes with ("start IPN bus watcher err=400"),
  # so 0.19 never shows a tray icon. Fixed in trayscale 0.20, whose build
  # changed enough that the recipe is vendored (pkgs/trayscale.nix) rather
  # than overridden. Falls back to nixpkgs once the pin ships 0.20 or newer.
  trayscale =
    if lib.versionOlder pkgs.trayscale.version "0.20.0"
    then pkgs.callPackage ../../pkgs/trayscale.nix {}
    else pkgs.trayscale;
in {
  options.cchharris.nixos.tailscale = {
    enable = lib.mkEnableOption "Tailscale VPN";
  };

  config = lib.mkIf cfg.enable {
    services.tailscale.enable = true;

    # Prevent Tailscale from taking exclusive DNS control so ExpressVPN can manage DNS when active
    systemd.services.tailscale-disable-dns = {
      description = "Disable Tailscale DNS management";
      after = [ "tailscaled.service" ];
      wants = [ "tailscaled.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.tailscale}/bin/tailscale set --accept-dns=false";
      };
    };

    # Open firewall for Tailscale
    networking.firewall.checkReversePath = "loose";

    # ExpressVPN Lightway uses 100.64.100.0/24 internally for tunnel addresses
    # and DNS (100.64.100.1). Tailscale's ts-input chain drops packets sourced
    # from 100.64.0.0/10 that don't arrive via tailscale0 (anti-spoofing). This
    # silently drops VPN DNS responses, breaking DNS while connected.
    # Insert a RETURN before the DROP so tun0 traffic from the VPN range is
    # skipped past Tailscale's filter and accepted by nixos-fw's conntrack rule.
    systemd.services.tailscale-expressvpn-compat = {
      description = "Exempt ExpressVPN tunnel range from Tailscale anti-spoofing";
      after = [ "tailscaled.service" ];
      bindsTo = [ "tailscaled.service" ];
      wantedBy = [ "multi-user.target" ];
      path = [ pkgs.iproute2 pkgs.iptables ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        # No-op if ExpressVPN isn't connected (tun0 absent); otherwise wait up
        # to 30s for Tailscale to create ts-input before inserting the rule.
        ExecStartPre = "${pkgs.bash}/bin/bash -c 'ip link show tun0 >/dev/null 2>&1 || exit 0; for i in $(seq 1 30); do ${pkgs.iptables}/bin/iptables -n -L ts-input >/dev/null 2>&1 && exit 0; sleep 1; done; exit 1'";
        ExecStart = "${pkgs.bash}/bin/bash -c 'ip link show tun0 >/dev/null 2>&1 && ${pkgs.iptables}/bin/iptables -I ts-input 1 -s 100.64.100.0/24 -i tun0 -j RETURN || true'";
        ExecStop = "${pkgs.iptables}/bin/iptables -D ts-input -s 100.64.100.0/24 -i tun0 -j RETURN || true";
      };
    };

    environment.systemPackages = [
      trayscale  # GTK4 systray applet for Tailscale
    ];
  };
}
