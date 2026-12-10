# Home Manager configuration for the NAS (headless: shell + neovim only).
# No 1Password agent here — use `ssh -A` from a machine that has one.
{ config, lib, pkgs, ... }:

{
  imports = [
    ./modules/shell.nix
    ./modules/editor.nix
    ./modules/catppuccin.nix
    ./modules/git.nix
  ];

  home.username = "cchharris";
  home.homeDirectory = "/home/cchharris";
  home.stateVersion = "25.11";

  cchharris.home = {
    shell = {
      enable = true;
      onePasswordAgent = false;
    };
    editor.enable = true;
    # Signs with the agent forwarded by `ssh -A` (ForwardAgent is on for nas
    # in the clients' git.nix SSH config).
    git = {
      enable = true;
      onePasswordAgent = false;
      signing.enable = true;
    };
    catppuccinTheme.enable = true; # GTK icons and cursors only
    darkfiber.enable = true;     # everything else, matching Neovim
  };

  programs.zsh.oh-my-zsh = {
    enable = true;
    plugins = [ "git" ];
  };

  programs.home-manager.enable = true;
}
