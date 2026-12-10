# Darkfiber theming (https://github.com/Itszuvalex/darkfiber): the same colors
# as the Neovim colorscheme, for the terminal, shell and desktop.
#
# The `darkfiber` flake input is pinned in flake.lock, so the theme files only
# change on `nix flake update darkfiber`. Program modules read
# `config.cchharris.home.darkfiber` (enable, id, roles) and switch from their
# Catppuccin settings when it is on; this module wires up the programs that
# only need a theme file.
{ config, lib, pkgs, inputs, ... }:

let
  cfg = config.cchharris.home.darkfiber;
  src = inputs.darkfiber;
  palette = builtins.fromJSON (builtins.readFile "${src}/extras/json/darkfiber.json");
  scheme = palette.variants.${cfg.variant}.modes;
  idOf = mode: scheme.${mode}.id;
in {
  options.cchharris.home.darkfiber = {
    enable = lib.mkEnableOption "Darkfiber theming";
    variant = lib.mkOption {
      type = lib.types.enum [ "frost" "red" "orange" "yellow" "green" "blue" "purple" ];
      default = "frost";
      description = "Hero hue. \"frost\" is plain Darkfiber, which Neovim uses.";
    };
    src = lib.mkOption {
      type = lib.types.path;
      readOnly = true;
      default = src;
      description = "The pinned Darkfiber source, for modules that need its extras.";
    };
    id = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = idOf "dark";
      description = "Scheme id of the dark mode, e.g. darkfiber-orange.";
    };
    lightId = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = idOf "light";
    };
    colors = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      readOnly = true;
      default = (builtins.fromTOML (builtins.readFile "${src}/extras/starship/${idOf "dark"}.toml")).palettes.darkfiber;
      description = ''
        Darkfiber's roles plus Catppuccin's color names (base, text, surface0,
        blue, mauve, ...) mapped onto it, as #RRGGBB. Lets a module written
        against Catppuccin Mocha swap palettes without renaming anything.
      '';
    };
    roles = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      readOnly = true;
      default = scheme.dark.roles;
      description = "Semantic colors (bg, fg, accent, keyword, red, ...) as #RRGGBB.";
    };
  };

  config = lib.mkIf cfg.enable {

    programs.zsh.initContent = lib.mkIf config.programs.zsh.enable (lib.mkAfter ''
      # Darkfiber: syntax-highlighting and autosuggestion colors, fzf colors
      source ${src}/extras/zsh/${cfg.id}.zsh
    '');

    programs.btop = lib.mkIf config.programs.btop.enable {
      themes.darkfiber = builtins.readFile "${src}/extras/btop/${cfg.id}.theme";
      settings.color_theme = "darkfiber";
    };
  };
}
