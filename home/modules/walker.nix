# Walker application launcher
{ config, lib, pkgs, inputs, ... }:

let
  cfg = config.cchharris.home.walker;
  # Catppuccin Mocha, or Darkfiber under Catppuccin's names (darkfiber.nix).
  c = if config.cchharris.home.darkfiber.enable then config.cchharris.home.darkfiber.colors else {
    base = "#1e1e2e"; mantle = "#181825"; crust = "#11111b";
    surface0 = "#313244"; surface1 = "#45475a"; surface2 = "#585b70";
    text = "#cdd6f4"; subtext0 = "#a6adc8";
    blue = "#89b4fa"; mauve = "#cba6f7"; green = "#a6e3a1"; red = "#f38ba8"; peach = "#fab387";
  };
in {

  options.cchharris.home.walker = {
    enable = lib.mkEnableOption "Walker application launcher";
  };

  imports = [ inputs.walker.homeManagerModules.default ./darkfiber.nix ];

  config = lib.mkIf cfg.enable {
    programs.walker = {
      enable = true;
      runAsService = true;

      config = {
        search.placeholder = "Search...";
        ui.fullscreen = false;
        list.height = 400;

        providers.prefixes = [
          { provider = "websearch"; prefix = "?"; }
          { provider = "runner";    prefix = "!"; }
          { provider = "finder";    prefix = "/"; }
        ];

        # Enabled providers
        builtins = {
          applications.enable = true;
          websearch.enable = true;
          runner.enable = true;
          finder.enable = true;
          clipboard.enable = true;
          calculator.enable = true;
          ssh.enable = true;
          windows.enable = true;
        };
      };

      config.theme = "catppuccin-mocha"; # name kept; colors follow Darkfiber when it is on

      themes."catppuccin-mocha".style = ''
        * {
          all: unset;
          font-family: "SauceCodePro Nerd Font", monospace;
          font-size: 14px;
          color: ${c.text};
        }

        .box-wrapper {
          background-color: ${c.base};
          border-radius: 12px;
          border: 1px solid ${c.surface1};
          padding: 8px;
        }

        .input {
          background-color: ${c.surface0};
          color: ${c.text};
          border: 1px solid ${c.surface1};
          border-radius: 8px;
          padding: 8px 12px;
          margin-bottom: 8px;
          caret-color: ${c.blue};
        }

        .input:focus {
          border-color: ${c.blue};
        }

        .item-box {
          padding: 6px 10px;
          border-radius: 6px;
        }

        .item-box:hover,
        .item-box:selected {
          background-color: ${c.surface0};
        }

        .item-text {
          color: ${c.text};
        }

        .item-subtext {
          color: ${c.subtext0};
          font-size: 12px;
        }

        .item-image {
          margin-right: 8px;
        }

        .item-quick-activation {
          color: ${c.blue};
          font-size: 11px;
        }

        .placeholder {
          color: ${c.surface2};
          padding: 16px;
        }

        .elephant-hint {
          color: ${c.surface2};
        }

        .calc {
          color: ${c.green};
        }

        .error {
          color: ${c.red};
        }
      '';
    };
  };
}
