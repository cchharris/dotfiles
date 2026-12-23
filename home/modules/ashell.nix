# ashell status bar
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.home.ashell;
  # Catppuccin Mocha, or Darkfiber under Catppuccin's names (darkfiber.nix).
  c = if config.cchharris.home.darkfiber.enable then config.cchharris.home.darkfiber.colors else {
    base = "#1e1e2e"; mantle = "#181825"; crust = "#11111b";
    surface0 = "#313244"; surface1 = "#45475a"; surface2 = "#585b70";
    text = "#cdd6f4"; subtext0 = "#a6adc8";
    blue = "#89b4fa"; mauve = "#cba6f7"; green = "#a6e3a1"; red = "#f38ba8"; peach = "#fab387";
  };

  # Exit 0 if connected (ashell uses exit code for CustomButton active state)
  expressvpnStatus = pkgs.writeShellScript "expressvpn-status" ''
    expressvpn status 2>/dev/null | grep -qi "^Connected"
  '';

  # Toggles ExpressVPN on/off
  expressvpnToggle = pkgs.writeShellScript "expressvpn-toggle" ''
    if expressvpn status 2>/dev/null | grep -qi "^Connected"; then
      expressvpn disconnect
    else
      expressvpn connect
    fi
  '';

  # Checks if nixpkgs flake input is behind nixos-unstable tip
  checkNixpkgsUpdates = pkgs.writeShellScript "check-nixpkgs-updates" ''
    current=$(${pkgs.jq}/bin/jq -r '.nodes.nixpkgs.locked.rev' \
      "$HOME/dotfiles/flake.lock" 2>/dev/null) || exit 0
    latest=$(${pkgs.curl}/bin/curl -sf --max-time 10 \
      "https://api.github.com/repos/NixOS/nixpkgs/commits/nixos-unstable" \
      | ${pkgs.jq}/bin/jq -r '.sha' 2>/dev/null) || exit 0
    [ -n "$latest" ] && [ "$current" != "$latest" ] && \
      echo "nixpkgs ''${current:0:7} -> ''${latest:0:7}"
  '';

  # Opens a terminal and runs flake update + rebuild
  runNixpkgsUpdate = pkgs.writeShellScript "run-nixpkgs-update" ''
    ghostty -e bash -c '
      cd ~/dotfiles
      # Every input but productivity-suite: its checkout is only on mainrig, and
      # one input that cannot be fetched fails the whole update
      nix flake update $(${pkgs.jq}/bin/jq -r "(.nodes.root.inputs | keys) - [\"productivity-suite\"] | .[]" flake.lock)
      sudo nixos-rebuild boot --flake .#razer-blade
      echo "Done — reboot to apply. Press enter to exit"
      read
    '
  '';
in {
  imports = [ ./darkfiber.nix ];
  options.cchharris.home.ashell = {
    enable = lib.mkEnableOption "ashell status bar";
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ pkgs.jq ];  # required by checkNixpkgsUpdates

    programs.ashell = {
      enable = true;

      settings = {
        position = "Top";

        modules = {
          left   = [ [ "appLauncher" "Updates" "Workspaces" ] ];
          center = [ "WindowTitle" ];
          right  = [ "MediaPlayer" "SystemInfo" [ "Tray" "Tempo" "Privacy" "Settings" ] ];
        };

        CustomModule = [
          { name = "appLauncher"; icon = "󱗼"; command = "walker"; }
        ];

        updates = {
          check_cmd  = "${checkNixpkgsUpdates}";
          update_cmd = "${runNixpkgsUpdate}";
          interval   = 3600;
        };

        window_title = {
          mode = "Title";
          truncate_title_after_length = 80;
        };

        workspaces = {
          visibility_mode = "All";
          group_by_monitor = false;
          enable_workspace_filling = true;
        };

        system_info = {
          indicators = [ "Cpu" "Memory" ];
          interval = 5;
          cpu    = { warn_threshold = 60; alert_threshold = 80; };
          memory = { warn_threshold = 70; alert_threshold = 85; };
        };

        tempo = {
          clock_format = "%a %d %b %R";
          weather_location = "Current";  # IP-based geolocation, no API key needed
        };

        # [settings] — ashell's own settings panel config
        settings = {
          lock_cmd               = "hyprlock";
          audio_sinks_more_cmd   = "pavucontrol -t 3";
          audio_sources_more_cmd = "pavucontrol -t 4";
          bluetooth_more_cmd     = "blueman-manager";
          wifi_more_cmd          = "ghostty -e nmtui";
          battery_format              = "IconAndPercentage";
          audio_indicator_format      = "IconAndPercentage";
          microphone_indicator_format = "Icon";
          network_indicator_format    = "Icon";
          bluetooth_indicator_format  = "Icon";
          indicators = [ "Audio" "Microphone" "Bluetooth" "Network" "Battery" ];

          CustomButton = [
            {
              name           = "ExpressVPN";
              icon           = "󰦝";
              command        = "${expressvpnToggle}";
              status_command = "${expressvpnStatus}";
              tooltip        = "Toggle ExpressVPN";
            }
          ];
        };

        appearance = {
          style         = "Solid";
          primary_color = c.blue;
          success_color = c.green;
          text_color    = c.text;
          workspace_colors = [ c.blue c.mauve ];

          danger_color = {
            base = c.red;
            weak = c.peach;
          };

          background_color = {
            base   = c.base;
            weak   = c.mantle;
            strong = c.surface0;
          };

          secondary_color = {
            base = c.crust;
          };
        };
      };
    };
  };
}
