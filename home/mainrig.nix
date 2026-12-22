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
    git = {
      enable = true;
      # 1Password "SSH - chris-home-desk": this PC's key since its Windows days.
      # The NAS doesn't authorize it yet (nixos/hosts/nas.nix).
      nasIdentity = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE3BMqXSKAqbTD6RkRxSf69hOvIde5aLuTSbncqlWBjj";
    };
    cosmic.enable = true;
    k8s.enable = true;
    catppuccinTheme.enable = true; # GTK icons and cursors only
    darkfiber.enable = true;     # everything else, matching Neovim
  };

  # Discord comes from nixos/modules/desktop-common.nix. Not programs.discord: its
  # read-only settings.json gets replaced by the app, and the next activation
  # then stops on the leftover backup.

  # Let Home Manager manage itself
  programs.home-manager.enable = true;
}
