# Git configuration
{ config, lib, pkgs, ... }:

let
  cfg = config.cchharris.home.git;
  # 1Password SSH agent socket path.
  # On macOS, the real socket is at ~/Library/Group Containers/.../agent.sock (path with space).
  # A space-free symlink is created at ~/.1password/agent.sock on each macOS machine (one-time
  # manual step: mkdir -p ~/.1password && ln -sf "$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock" ~/.1password/agent.sock).
  # This lets us use the same path on Linux and macOS.
  opAgentSock = "~/.1password/agent.sock";

  # Personal GitHub (cchharris) SSH key, already present in 1Password's agent
  # alongside the work key. GitHub picks whichever key the agent offers first
  # for a bare "github.com" host, so a separate alias + IdentitiesOnly is the
  # only way to force this specific key for personal repos.
  personalGithubPubkey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIyWWc5WYguyz4LEjIDypqAIMnh02N/DtUufxyrapd3b GitHub (cchharris)";
  personalGithubPubkeyPath = "~/.ssh/id_cchharris_personal.pub";
  personalGithubAlias = "github.com-personal";

  # nas access key routing (see cchharris.home.git.nasIdentity below).
  # scripts/git-hooks, with their shebangs pointed at the store (see pushGuard).
  dotfilesHooks = pkgs.runCommand "dotfiles-git-hooks" { nativeBuildInputs = [ pkgs.bash ]; } ''
    mkdir -p $out
    cp ${../../scripts/git-hooks/pre-push} $out/pre-push
    chmod +x $out/pre-push
    patchShebangs $out
  '';

  nasPubkeyPath = lib.optionalString (cfg.nasIdentity != null) (toString (pkgs.writeText "nas-identity.pub" cfg.nasIdentity));
in {
  options.cchharris.home.git = {
    enable = lib.mkEnableOption "git configuration";

    userName = lib.mkOption {
      type = lib.types.str;
      default = "Christopher Harris";
      description = "Git user name";
    };

    userEmail = lib.mkOption {
      type = lib.types.str;
      default = "cchharris@users.noreply.github.com";
      description = "Git user email";
    };

    manageSshConfig = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether home-manager owns ~/.ssh/config outright (as a read-only
        symlink into the nix store). Set false on machines where something
        else (Teleport tsh, corp MDM device-trust tooling, etc.) needs to
        write Host blocks into ~/.ssh/config directly - home-manager can't
        share ownership of that file. When false, the 1Password IdentityAgent
        routing is written to ~/.ssh/conf.d/nix-managed.conf instead, and
        ~/.ssh/config itself is left alone for other tools to manage. You
        must manually add `Include ~/.ssh/conf.d/nix-managed.conf` as the
        first line of ~/.ssh/config (one-time, since that file is no longer
        nix-managed) - a home-manager activation check warns if it's missing.
      '';
    };

    pushGuard = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Turn on the dotfiles checkout's pre-push guard (scripts/git-hooks/pre-push)
        by pointing its core.hooksPath at the hooks in the store. The guard refuses
        pushes that add anything from ~/.config/git/private-terms, a list kept on
        each machine and in no repo. Nothing happens on machines without ~/dotfiles.
      '';
    };

    nasIdentity = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        This machine's own dedicated public key (as literal ssh-ed25519 text,
        generated in 1Password — see nixos/hosts/nas.nix), used only to pin
        which identity gets offered when SSHing to nas. The 1Password agent
        otherwise offers every enabled key indiscriminately; without this, a
        lost/compromised machine's key isn't the only thing you'd have to
        worry about revoking for nas access. Leave null on hosts that don't
        need nas access.
      '';
    };

    onePasswordAgent = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Route SSH through the local 1Password agent (IdentityAgent, the GitHub
        alias, the nas key pinning). Turn off on hosts without 1Password, like
        the NAS: IdentityAgent would override a forwarded `ssh -A` agent.
      '';
    };

    signing = {
      enable = lib.mkEnableOption "SSH-signed commits and tags";

      key = lib.mkOption {
        type = lib.types.str;
        default = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM6yvSqvsS3toe0EMx3/kFuIgxWazRYtBNLfdShJVZpb";
        description = ''
          Public half of the signing key (the "GitHub" key in 1Password). Plain
          ssh-keygen signs with it through whatever agent SSH_AUTH_SOCK points at:
          1Password on desktops, the forwarded agent over `ssh -A` on the NAS.
        '';
      };

      principals = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ cfg.userEmail "cchharris@outlook.com" ];
        description = "Committer emails trusted with the signing key, for `git log --show-signature`.";
      };
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    (lib.mkIf (cfg.onePasswordAgent && cfg.manageSshConfig) {
      # SSH configuration for 1Password agent
      programs.ssh = {
        enable = true;
        enableDefaultConfig = false;
        # Include 1Password's generated config which maps specific keys to hosts.
        # 1Password writes this file automatically; it's what routes the correct
        # key to each host (e.g. personal key for github.com vs work key).
        includes = lib.optionals pkgs.stdenv.hostPlatform.isDarwin [ "~/.ssh/1Password/config" ];
        settings."*" = {
          IdentityAgent = opAgentSock;
        };
        settings.${personalGithubAlias} = {
          HostName = "github.com";
          User = "git";
          IdentityAgent = opAgentSock;
          IdentitiesOnly = "yes";
          IdentityFile = personalGithubPubkeyPath;
        };
        # Covers plain "nas" (Tailscale MagicDNS or /etc/hosts) and "nas.local"
        # (avahi/mDNS) — add the tailnet's full nas.<tailnet>.ts.net form here
        # too if you end up SSHing by that name instead.
        # "nas.home" is the Pi-hole record (homelab common-values.yaml).
        settings."nas nas.local nas.home" = lib.mkIf (cfg.nasIdentity != null) {
          # IdentityFile can point at a public key (OpenSSH 8.9+): ssh uses it
          # to select the matching private key from the agent, so only this
          # machine's own key is ever offered for nas — no private key needed
          # locally, this file is just the public half.
          IdentityFile = nasPubkeyPath;
          IdentitiesOnly = true;
          # The NAS has no 1Password: git there signs commits and reaches
          # GitHub through this forwarded agent. 1Password still asks you to
          # approve it.
          ForwardAgent = true;
        };
      };
      home.file.".ssh/id_cchharris_personal.pub".text = personalGithubPubkey + "\n";
    })

    (lib.mkIf (cfg.onePasswordAgent && !cfg.manageSshConfig) {
      home.file.".ssh/conf.d/nix-managed.conf".text = ''
        # Managed by home-manager (cchharris.home.git.manageSshConfig = false).
        # ~/.ssh/config itself is intentionally left mutable on this machine, so
        # it must Include this file (as the first line) for the settings below
        # to take effect.
      ''
      + lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
        Include ~/.ssh/1Password/config
      ''
      + ''
        Host *
            IdentityAgent ${opAgentSock}

        Host ${personalGithubAlias}
            HostName github.com
            User git
            IdentityAgent ${opAgentSock}
            IdentitiesOnly yes
            IdentityFile ${personalGithubPubkeyPath}
      ''
      + lib.optionalString (cfg.nasIdentity != null) ''

        Host nas nas.local nas.home
            ForwardAgent yes
            IdentityAgent ${opAgentSock}
            IdentitiesOnly yes
            IdentityFile ${nasPubkeyPath}
      '';

      home.file.".ssh/id_cchharris_personal.pub".text = personalGithubPubkey + "\n";

      home.activation.checkSshConfigInclude = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        sshConfig="$HOME/.ssh/config"
        if [ -f "$sshConfig" ] && ! grep -q "conf.d/nix-managed.conf" "$sshConfig"; then
          echo "Warning: $sshConfig does not Include ~/.ssh/conf.d/nix-managed.conf" >&2
          echo "  Add this as the first line of $sshConfig for the 1Password IdentityAgent routing to apply:" >&2
          echo "    Include ~/.ssh/conf.d/nix-managed.conf" >&2
        fi
      '';
    })

    {
      programs.git = {
        enable = true;

        settings = {
          user = {
            name = cfg.userName;
            email = cfg.userEmail;
          };
          init.defaultBranch = "main";
          pull.rebase = true;
          push.autoSetupRemote = true;
          core.editor = "nvim";
          diff.colorMoved = "default";
          merge.conflictstyle = "diff3";
          alias = {
            st = "status";
            co = "checkout";
            br = "branch";
            ci = "commit";
            lg = "log --graph --oneline --decorate --all";
            unstage = "reset HEAD --";
            last = "log -1 HEAD";
            amend = "commit --amend --no-edit";
          };
        };

        signing = lib.mkIf cfg.signing.enable {
          format = "ssh";
          key = "key::${cfg.signing.key}";
          signByDefault = true;
        };
        settings.gpg.ssh.allowedSignersFile = lib.mkIf cfg.signing.enable
          "${config.xdg.configHome}/git/allowed_signers";

        # Commit and push as whichever account owns the remote, so a fresh clone of
        # an Itszuvalex repo never commits as cchharris. A repo's own config still wins.
        includes = map (url: {
          condition = "hasconfig:remote.*.url:${url}";
          contents = {
            user = {
              name = "Itszuvalex";
              email = "itszuvalex@gmail.com";
            };
            credential."https://github.com".username = "Itszuvalex";
          };
        }) [
          "https://github.com/Itszuvalex/**"
          "git@github.com:Itszuvalex/**"
          "https://gitlab.com/Itszuvalex/**"
          "git@gitlab.com:Itszuvalex/**"
        ];

        ignores = [
          ".DS_Store"
          "*.swp"
          "*.swo"
          "*~"
          ".direnv"
          ".envrc"
          "result"
          "result-*"
        ];
      };

      programs.delta = {
        enable = true;
        enableGitIntegration = true;
        options = {
          navigate = true;
          light = false;
          side-by-side = true;
          line-numbers = true;
        };
      };

      programs.gh = {
        enable = true;
        settings = {
          git_protocol = "ssh";
          prompt = "enabled";
        };
      };

      programs.lazygit = {
        enable = true;
      };

      xdg.configFile."git/allowed_signers" = lib.mkIf cfg.signing.enable {
        text = ''
          ${lib.concatStringsSep "," cfg.signing.principals} namespaces="git" ${cfg.signing.key}
        '';
      };

      home.packages = with pkgs; [
        git-crypt
      ];
    }

    (lib.mkIf cfg.pushGuard {
      # Every worktree of the checkout shares this setting, and the hooks live in
      # the store, so branches made before the guard existed are covered too.
      home.activation.dotfilesPushGuard = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        repo="$HOME/dotfiles"
        if [ -e "$repo/.git" ]; then
          run ${pkgs.git}/bin/git -C "$repo" config core.hooksPath ${dotfilesHooks}
          if [ ! -r "${config.xdg.configHome}/git/private-terms" ]; then
            echo "Warning: ${config.xdg.configHome}/git/private-terms is missing, so pushes from $repo are refused." >&2
            echo "  Copy it from another machine (see $repo/scripts/git-hooks/pre-push)." >&2
          fi
        fi
      '';
    })
  ]);
}
