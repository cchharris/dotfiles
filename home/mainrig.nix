# Home Manager configuration for mainrig (COSMIC)
{ config, lib, pkgs, ... }:

{
  imports = [
    ./modules/shell.nix
    ./modules/editor.nix
    ./modules/terminal.nix
    ./modules/git.nix
    ./modules/k8s.nix
    ./modules/catppuccin.nix
    ./modules/cosmic.nix
    ./modules/darkfiber.nix
  ];

  home.username = "cchharris";
  home.homeDirectory = "/home/cchharris";
  home.stateVersion = "26.05";

  # Enable Hyprland modules instead of GNOME
  cchharris.home = {
    shell.enable = true;
    editor.enable = true;
    terminal.enable = true;
    git.enable = true;
    cosmic.enable = true;
    k8s.enable = true;
    catppuccinTheme.enable = true; # GTK icons and cursors only
    darkfiber.enable = true;     # everything else, matching Neovim
  };

  # Discord
  programs.discord.enable = true;

  # Let Home Manager manage itself
  programs.home-manager.enable = true;
}
