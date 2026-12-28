# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository location

On Windows this repo is the chezmoi source directory at `~/.local/share/chezmoi/`. On Linux and macOS it's cloned to `~/dotfiles`. Chezmoi deploys files prefixed with `dot_` as dotfiles (e.g. `dot_config/` → `~/.config/`, `dot_zshrc` → `~/.zshrc`). `AppData/` and `private_Library/` hold Windows- and macOS-specific managed files. Repo-only files (flake, `nixos/`, `home/`, `pkgs/`, `scripts/`, this file) are listed in `.chezmoiignore.tmpl` so they aren't deployed into `~`. Patterns there match **target** paths (`.config`, not `dot_config`).

This repo is public. `scripts/git-hooks/pre-push` refuses a push whose new commits add anything matching `~/.config/git/private-terms`, a list each machine keeps outside any repo; home-manager turns it on for `~/dotfiles` (`cchharris.home.git.pushGuard`) and chezmoi on Windows. Never bypass it with `--no-verify` unless the user confirms a false positive, and don't print the list's contents.

`dot_claude/CLAUDE.md` is the user-level `~/.claude/CLAUDE.md`. It maps this repo and the homelab repo and how they couple. Chezmoi deploys it on Windows, and `cchharris.home.shell.claudeInstructions` deploys it through home-manager (turned off on the work configs). Nix flakes only see git-tracked files, so `git add` a new file before rebuilding.

## Homelab coupling

The NAS host (`nixos/hosts/nas.nix`) and several modules serve the Turing Pi Talos cluster in the **homelab** repo (`cchharris/homelab`, at `~/homelab` on Windows and `~/Repos/homelab` elsewhere). The coupling table and sync rules are in `dot_claude/CLAUDE.md`, and LAN addresses are in `homelab/NETWORK.md`. The touchpoints on this side:
- `nixos/certs/homelab-ca.crt`: the public cert of the cluster's cert-manager CA. It has to be re-exported whenever the cluster is rebuilt from zero.
- `nixos/modules/monitoring.nix`: exporter ports and the cluster-node IP allowlist, scraped by `homelab/cluster/monitoring-integrations/nas.yaml`.
- `nixos/modules/lancache.nix`: the cache that Pi-hole's DNS overrides point at (`homelab/cluster/apps/pihole/*-values.yaml`).
- `nixos/modules/nfs.nix`: for `/tank/k8s` cluster PVs. Off on the NAS until a provisioner uses it.
- `home/modules/k8s.nix`: talosctl/kubectl/flux/talhelper for administering the cluster.

## Apply changes

**razer-blade** (Hyprland laptop, requires sudo):
```bash
sudo nixos-rebuild switch --flake ~/dotfiles#razer-blade
```

**hobbynix** (COSMIC desktop, run on that machine):
```bash
sudo nixos-rebuild switch --flake ~/dotfiles#hobbynix
```

**mainrig** (COSMIC desktop, run on that machine):
```bash
sudo nixos-rebuild switch --flake ~/dotfiles#mainrig
```

**nas** (run on that machine; the `hm` alias is `nh os switch --ask ~/dotfiles`, which does the same after showing the package changes):
```bash
sudo nixos-rebuild switch --flake ~/dotfiles#nas
```

**Home Manager only** (no sudo, faster iteration; on NixOS this is the `hm` alias, which rebuilds the system with `nh`):
```bash
# On NixOS hosts, what the hm alias does, without its diff and prompt:
sudo nixos-rebuild switch --flake ~/dotfiles#$(hostname)

# Standalone non-NixOS Linux — requires --impure (nixGL uses builtins.currentTime):
home-manager switch --flake ~/dotfiles#cchharris --impure
```

**macOS** (personal):
```bash
darwin-rebuild switch --flake ~/dotfiles#mac
```

**work-mac** (standalone Home Manager):
```bash
home-manager switch --flake ~/dotfiles#work-mac
```

**work-linux** (standalone Home Manager on non-NixOS; `--impure` required so `builtins.getEnv "USER"` resolves at build time):
```bash
nix run github:nix-community/home-manager/master -- switch --flake ~/dotfiles#work-linux --impure
# or after first install, via alias:
hm
```

**Windows** (chezmoi):
```bash
chezmoi apply
```

**Dry-run / check before applying**:
```bash
sudo nixos-rebuild dry-activate --flake ~/dotfiles#razer-blade
sudo nixos-rebuild dry-activate --flake ~/dotfiles#hobbynix
```

## Repository architecture

This is a multi-platform dotfiles repo using Nix (NixOS + nix-darwin + Home Manager) for Linux/macOS and chezmoi for Windows.

### Nix entry point

`flake.nix` defines these outputs:
- `nixosConfigurations.razer-blade` — Razer Blade laptop (Hyprland + NVIDIA Optimus)
- `nixosConfigurations.hobbynix` — desktop PC (ASUS ROG STRIX B550-F GAMING WIFI II, Ryzen 7 5700X, RTX 3080, 16GB; COSMIC, xrdp, fail2ban)
- `nixosConfigurations.nas`: headless NAS at 192.168.1.20 (ZFS, Samba, LanCache, ncps Nix cache, exporters + Scrutiny). Home-manager gives it shell and nvim only. It supports the homelab cluster (see "Homelab coupling")
- `nixosConfigurations.mainrig` — main desktop (ASUS TUF X870-PLUS WIFI, Ryzen 9 9950X, RTX 5080, 64GB; COSMIC, lanzaboote Secure Boot). Dual boot: NixOS on the Samsung 9100 Pro 1TB, games on the Samsung 990 Pro 4TB (`/mnt/games-primary`), both LUKS+btrfs with TPM unlock. Windows 11 is on the Force MP510 with its own ESP: never touch it from Linux, boot it from the firmware menu (F8)
  - Remaining steps, disks, Secure Boot, monitor and dock notes: `docs/mainrig-migration.md` and `scripts/mainrig-install.sh` (partition + install)
- `nixosConfigurations.aibox`: **speculative, not a real machine.** A planned headless dual-GPU inference box (RTX 5080 + RX 7900 XTX). Nothing runs this config
- `darwinConfigurations.mac` — macOS system config via nix-darwin
- `homeConfigurations.cchharris` — standalone Home Manager (non-NixOS Linux)
- `homeConfigurations.work-mac` — standalone Home Manager (work macOS, aarch64)
- `homeConfigurations.work-linux` — standalone Home Manager (work non-NixOS Linux, username from env)

### NixOS system modules (`nixos/modules/`)

Each module defines a `cchharris.nixos.<name>.enable` option (mkEnableOption pattern). Modules are composed in `nixos/hosts/<hostname>.nix` and wired in `flake.nix`:
- `defaults.nix` — locale, networking, base system packages, user account
- `nvidia.nix` — NVIDIA GPU drivers (supports Optimus for razer-blade, standalone for hobbynix)
- `gaming.nix` — Steam + Proton, WowUp-CF, Prism Launcher; `forceNvidia` keeps Steam off an iGPU, `libraryDirs` hands game drives to the user; includes the `nonSteamLaunchers` custom derivation (see below)
- `hyprland.nix` — Hyprland WM, SDDM login (Catlogin theme, fetched pinned from GitHub), xdg-portal, hyprlock PAM
- `gnome.nix` — GNOME (kept for reference; not used by any active host)
- `cosmic.nix` — COSMIC desktop as a second session next to Hyprland, and the SDDM default (razer-blade), or the only session (mainrig, hobbynix); turns off system76-power (conflicts with TLP) and system76-scheduler (conflicts with ananicy + scx)
- `desktop-common.nix` — PipeWire, printing, Firefox, Edge, blueman, KDE Connect, 1Password
- `razer.nix` — Razer-specific hardware config (openrazer, polychromatic)
- `howdy.nix` — facial recognition (IR camera); configurable PAM services, certainty threshold, video device
- `tailscale.nix` — Tailscale VPN (all NixOS hosts)
- `xrdp.nix` — RDP server (hobbynix only); X11 only, so it can't show Hyprland or COSMIC
- `lamco-rdp.nix` — RDP into the running COSMIC desktop over Tailscale only (mainrig; its license covers one host)
- `openrgb.nix` — RGB lighting for the case, RAM and Razer devices with OpenRGB (mainrig, hobbynix)
- `openrazer.nix` — Razer keyboards, mice and mats with OpenRazer + Polychromatic (mainrig, hobbynix; razer-blade through `razer.nix`); keeps OpenRGB off them
- `streamdeck.nix` — Elgato Stream Deck with OpenDeck from Flathub; keeps OpenRGB off the deck (mainrig)
- `productivity-suite.nix` — my productivity suite (bosun, hawser, gangway, lookout, berth), built from the checkout in `~/Repos/bosun`, so only hosts that have it can use it (mainrig). Without the checkout a bare `nix flake update` fails: name the inputs to update
- `fan-control.nix` — CoolerControl daemon + GUI for fans and pumps (mainrig, hobbynix); curves are set in the GUI and kept in `/etc/coolercontrol`, not in the repo
- `flatpak.nix` — Flatpak with Flathub (`apps` lists what to install), plus COSMIC Store on COSMIC hosts (mainrig, hobbynix)
- `ssh-access.nix` — which of my machines may SSH in, by name; one 1Password key per machine (razer-blade, mainrig, hobbynix; the nas still lists its own)
- `fail2ban.nix` — intrusion prevention (hobbynix, nas)
- `secureboot.nix` — Secure Boot through lanzaboote (mainrig)
- `zfs.nix` — ZFS pool support: autoscrub, autotrim, encrypted datasets via passphrase-prompt (nas only)
- `nfs.nix` — NFS server, exports configurable per-host (imported by nas, currently not enabled)
- `samba.nix` — Samba file sharing, shares configurable per-host (nas only)
- `smartd.nix` — S.M.A.R.T. drive health monitoring (nas only)
- `zfs-vault.nix` — manually-unlocked encrypted ZFS dataset (nas only)
- `lancache.nix` — game download cache (nas); Pi-hole in the homelab cluster points game CDNs at it
- `monitoring.nix` — Prometheus exporters + Scrutiny (nas); scraped by the homelab cluster
- `nix-cache.nix` / `nix-cache-client.nix` — ncps LAN Nix cache on the nas (port 8501) / use it as a substituter (razer-blade, hobbynix, mainrig)
- `cachyos.nix` / `cachyos-kernel.nix` — CachyOS-derived tweaks / the linux-cachyos kernel
- `amdgpu.nix` — AMD GPU with ROCm (only aibox uses it, which is speculative)

### macOS system modules (`darwin/modules/`)

- `defaults.nix` — nix-darwin system defaults: Dock, Finder, NSGlobalDomain key repeat, dark mode. Rename `networking.hostName` to match `scutil --get LocalHostName` on the target Mac.

### Home Manager modules (`home/modules/`)

Each module defines a `cchharris.home.<name>.enable` option:
- `shell.nix` — zsh + starship prompt + CLI tools (eza, bat, fd, fzf, jq, yq, nh, claude-code, pi, zoxide, direnv); 1Password SSH agent socket
- `editor.nix` — Neovim with Nix-managed LSP servers and formatters, and Yazi; deploys `dot_config/nvim` via `xdg.configFile`
- `zed.nix` — Zed editor with the Darkfiber theme, next to Neovim (razer-blade, hobbynix, mainrig)
- `terminal.nix` — Ghostty config
- `git.nix` — git config, delta pager
- `hyprland.nix` — Hyprland user config (keybindings, NVIDIA env vars, wofi, screenshot tools)
- `ashell.nix` / `wayle.nix` / `walker.nix` — status bar / shell (wayle replaces ashell + swaync + swayosd) / app launcher
- `catppuccin.nix` — Catppuccin theming toggle (with Darkfiber on, only GTK icons and cursors)
- `darkfiber.nix` — Darkfiber theming (razer-blade, hobbynix, nas, mainrig): ghostty, starship, zsh, fzf, bat, zellij, btop, hyprlock, walker, wayle, ashell. Theme files come from the `darkfiber` flake input (pinned in flake.lock; bump with `nix flake update darkfiber`). Modules read `config.cchharris.home.darkfiber.colors`, which also carries Catppuccin's color names
- `k8s.nix` — talosctl, kubectl, flux, talhelper, helm, k9s + aliases for the homelab cluster (razer-blade, mainrig)
- `npm-cli.nix` — npm-installed global CLIs not in nixpkgs
- `rex.nix` — Rex terminal multiplexer from its own flake (`rex` input): CLI, xterm-rex terminfo, ssh guard, and a personal server as a systemd user service on Linux (razer-blade)
- `gnome.nix` — GNOME dconf settings (used by `base.nix` / standalone HM only)
- `cosmic.nix` — COSMIC user settings: copies `home/cosmic/config`, plus `home/cosmic/<hostConfig>` on top for one machine (mainrig), into `~/.config/cosmic` (writable copies, only keys changed in the repo); `cosmic-capture` copies changed live settings back into the repo

Host home configs: `home/razer-blade.nix`, `home/hobbynix.nix` (Hyprland), `home/mainrig.nix` (COSMIC), `home/nas.nix` (headless), `home/base.nix` (standalone, GNOME settings), `home/base-darwin.nix` (personal macOS), `home/work-mac.nix`, `home/work-linux.nix`.

### Neovim config (`dot_config/nvim/`)

Shared across all platforms. Entry: `init.lua` → `lua/config/lazy.lua` bootstraps lazy.nvim. Each plugin has its own file under `lua/plugins/`. On NixOS/macOS, LSP servers come from Nix (see `editor.nix`); on Windows, Mason manages them.

## NonSteamLaunchers NixOS wrapping

The `nonSteamLaunchers` derivation in `gaming.nix` is a multi-layer wrapper needed because NSL is a Steam Deck tool that assumes FHS:
1. `GI_TYPELIB_PATH` must be set before entering `steam-run` (for PyGObject/Gtk3)
2. The whole script runs inside `steam-run` for the FHS environment Proton needs
3. Nix deps are stored in env vars before `steam-run` overwrites PATH, then re-prepended inside
4. `/usr/bin/python3` and `/bin/bash` are symlinked via `systemd.tmpfiles.rules`
5. The script is patched (`nonSteamLaunchersPatched`) so its Steam restart goes through `systemd-run --user`. Starting Steam inside steam-run's sandbox would kill it when NSL exits
6. `xrandr` must be in the deps. The launcher-picker GUI shells out to it, and without it NSL reports "No launchers selected"

The script is pinned to an upstream commit, because the `main` URL changes under the fixed hash. To update it, take the latest commit that touched the file and prefetch that URL:
```bash
sha=$(curl -fsSL 'https://api.github.com/repos/moraroy/NonSteamLaunchers-On-Steam-Deck/commits?path=NonSteamLaunchers.sh&per_page=1' | jq -r '.[0].sha')
nix store prefetch-file "https://raw.githubusercontent.com/moraroy/NonSteamLaunchers-On-Steam-Deck/$sha/NonSteamLaunchers.sh"
```
Put both the commit in the URL and the hash in `gaming.nix`, then rebuild: the `--replace-fail` patch fails loudly if upstream changed the Steam restart line.
