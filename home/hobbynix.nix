# Home Manager configuration for hobbynix
{ config, lib, pkgs, ... }:

{
  imports = [
    ./modules/shell.nix
    ./modules/editor.nix
    ./modules/zed.nix
    ./modules/terminal.nix
    ./modules/git.nix
    ./modules/catppuccin.nix
    ./modules/cosmic.nix
    ./modules/darkfiber.nix
  ];

  home.username = "cchharris";
  home.homeDirectory = "/home/cchharris";
  home.stateVersion = "25.11";

  # Enable COSMIC modules instead of GNOME
  cchharris.home = {
    shell.enable = true;
    editor.enable = true;
    zed.enable = true;
    terminal.enable = true;
    git = {
      enable = true;
      nasIdentity = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBf0rftj3rBkAvJSi9KYpb2k2VViVhE5D1e/XtD/BhS6";
    };
    cosmic.enable = true;
    catppuccinTheme.enable = true; # GTK icons and cursors only
    darkfiber.enable = true;     # everything else, matching Neovim
  };

  # Keep GTK 4 apps on the same theme as GTK 3. Home Manager stopped doing that by
  # default from stateVersion 26.05, and warns while an older one leaves it unset.
  gtk.gtk4.theme = config.gtk.theme;

  # Discord comes from nixos/modules/desktop-common.nix. Not programs.discord: its
  # read-only settings.json gets replaced by the app, and the next activation
  # then stops on the leftover backup.

  # Zsh plugins (from current hobbynix config)
  programs.zsh = {
    zplug = {
      enable = true;
      plugins = [
        { name = "zsh-users/zsh-autosuggestions"; }
      ];
    };
    oh-my-zsh = {
      enable = true;
      plugins = [
        "git"
      ];
    };
  };

  # Let Home Manager manage itself
  programs.home-manager.enable = true;
}
