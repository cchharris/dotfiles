# Zed editor, next to Neovim (editor.nix), which stays $EDITOR.
#
# Settings are merged into ~/.config/zed/settings.json on each rebuild, so Zed
# can still change its own: only the keys set here are put back.
{ config, lib, ... }:

let
  cfg = config.cchharris.home.zed;
  df = config.cchharris.home.darkfiber;
  # Zed picks themes by display name: "Darkfiber", "Darkfiber Orange", ...
  themeName = "Darkfiber" + lib.optionalString (df.variant != "frost") " ${lib.toSentenceCase df.variant}";
in {
  imports = [ ./darkfiber.nix ];

  options.cchharris.home.zed = {
    enable = lib.mkEnableOption "Zed editor";
  };

  config = lib.mkIf cfg.enable {
    programs.zed-editor = {
      enable = true;
      themes.darkfiber = lib.mkIf df.enable (builtins.readFile "${df.src}/extras/zed/themes/darkfiber.json");
      userSettings.theme = lib.mkIf df.enable {
        mode = "dark";
        dark = themeName;
        light = "${themeName} Light";
      };
    };
  };
}
