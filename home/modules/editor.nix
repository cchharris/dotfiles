# Editor configuration (neovim)
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.home.editor;
in {
  options.cchharris.home.editor = {
    enable = lib.mkEnableOption "editor configuration (neovim)";
  };

  config = lib.mkIf cfg.enable {
    programs.neovim = {
      enable = true;
      defaultEditor = true;
      viAlias = true;
      vimAlias = true;
      withNodeJs = true;
      withRuby = false;
      withPython3 = false;
      sideloadInitLua = true;
      plugins = with pkgs.vimPlugins; [
        nvim-treesitter.withAllGrammars
      ];
    };

    # Deploy the full nvim config from dotfiles.
    # Plugins are managed by lazy.nvim at runtime; LSP servers are provided by nix below.
    # recursive = true creates individual symlinks (not a dir symlink) so lazy.nvim
    # can write lazy-lock.json alongside the managed files.
    xdg.configFile."nvim" = {
      source = ../../dot_config/nvim;
      recursive = true;
    };

    # If a previous HM generation left ~/.config/nvim as a single dir symlink into the
    # nix store, the recursive link pass above can't back up or replace files inside it
    # (read-only filesystem). Remove the stale dir symlink before link generation runs.
    home.activation.removeStaleNvimDirLink = lib.hm.dag.entryBefore ["checkLinkTargets"] ''
      if [ -L "$HOME/.config/nvim" ]; then
        $DRY_RUN_CMD rm "$HOME/.config/nvim"
      fi
    '';

    home.packages = with pkgs; [
      # LSP servers — nix provides these so Mason doesn't try to install on NixOS
      nil                           # Nix
      lua-language-server           # Lua
      bash-language-server          # Bash
      typescript-language-server    # TypeScript / JavaScript (tsserver)
      typescript                    # TypeScript 7 native compiler + LSP (tsc --lsp)
      vscode-langservers-extracted  # HTML, CSS, JSON, ESLint
      yaml-language-server          # YAML
      terraform-ls                  # Terraform
      taplo                         # TOML
      clang-tools                   # C / C++
      cmake-language-server         # CMake
      ruff                          # Python (linter + LSP)
      pyrefly                       # Python
      tailwindcss-language-server   # Tailwind CSS
      dockerfile-language-server        # Docker
      vim-language-server           # Vimscript
      buf                           # Protobuf (buf_ls)
      zls                           # Zig
      omnisharp-roslyn              # C#
      rust-analyzer                 # Rust
      kotlin-language-server        # Kotlin (JetBrains kotlin-lsp is not in nixpkgs)

      # Formatters / linters
      stylua
      shellcheck
      # hadolint                    # Dockerfile linter: its Haskell dependency spdx fails to build in nixpkgs c555305 (2026-12-01). Restore after a later flake update.
      ktlint                        # Kotlin formatter
      yamllint
      prettier
      eslint                        # JS/TS linter
      tflint                        # Terraform linter
      gnumake

      yazi                          # File manager that yazi.nvim opens (<leader>-)
    ];
  };
}
