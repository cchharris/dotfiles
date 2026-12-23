# My Linux Productivity Suite (Itszuvalex/bosun): bosun (phone link), hawser (phone
# tethering), gangway (shared mouse and keyboard), lookout (launcher) and berth
# (display layouts). Built from source on this machine.
#
# The source is the local checkout, /home/cchharris/Repos/bosun, because the repo
# is private and root can't fetch it from GitHub. flake.lock pins a commit; only
# committed work counts. To update: pull there, then
#   nix flake update productivity-suite
# Import this only in hosts that have the checkout: the others never read the input.
{ config, lib, pkgs, inputs, ... }:

let
  cfg = config.cchharris.nixos.productivitySuite;

  # The `darkfiber` command pairs a phone once for every app. The suite's flake
  # doesn't package it yet, so build it the way it builds its apps.
  darkfiberCli = inputs.productivity-suite.packages.${pkgs.stdenv.hostPlatform.system}.berth.overrideAttrs {
    pname = "darkfiber-cli";
    cargoBuildFlags = [ "-p" "darkfiber-cli" ];
    postInstall = "";
  };
in {
  imports = [ inputs.productivity-suite.nixosModules.default ];

  options.cchharris.nixos.productivitySuite = {
    enable = lib.mkEnableOption "bosun, hawser, gangway, lookout and berth";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ darkfiberCli ];

    programs.darkfiber = {
      bosun.enable = true;   # opens TCP 47123 and mDNS
      gangway.enable = true; # opens TCP 4253 and mDNS
      hawser.enable = true;  # proximity unlock stays off: no pamServices
      lookout.enable = true;
      berth = {
        enable = true;
        # COSMIC keeps the display layouts (home/mainrig.nix). berth would fight it.
        service = false;
      };
    };
  };
}
