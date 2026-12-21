# mainrig migration runbook (state 2026-12-21)

Hardware: ASUS TUF X870-PLUS WiFi, Ryzen 9 9950X, 64 GB, RTX 5080. Desktop: COSMIC (Hyprland off). Install from branch `feat/nvim-darkfiber`.

| Slot | Drive | Role |
|---|---|---|
| M.2_1 (CPU Gen5) | Samsung 9100 PRO 1 TB | NixOS: 1 GiB ESP (`ESP-NIXOS`) + LUKS2 `root` -> btrfs `nixos`, subvolumes `@ @nix @home @log @tmp`, zstd |
| M.2_2 (CPU Gen5, GPU -> x8) | Samsung 990 PRO 4 TB | LUKS2 `games-primary` -> btrfs, `/mnt/games-primary` |
| M.2_3/4 (chipset) | Force MP510 1.8 TB | Windows 11, own ESP. NEVER touch from Linux |
| M.2_3/4 (chipset) | FireCuda 510 2 TB | LUKS2 `games-secondary` -> btrfs, `/mnt/games-secondary` |

Disk IDs as Windows saw them on 2026-12-21 (NVMe EUI-64, not serials): MP510 `6479_A71C_9301_3644`, 990 PRO `0025_384B_41A0_F5E1`, FireCuda `0024_CF01_4800_12B0`.

## Phase 00 backup: DONE

All in `\\192.168.1.20\data\mainrig-backup` (use the IP; `nas` resolves to the tailnet name and SMB fails): Projects, repos, windows-secrets (.ssh .gnupg .kube .talos docker talsecret clusterconfig), wsl-secrets (+ uncommitted bosun/hawser work in wsl-worktrees.tgz), wow, Saved Games, Videos, Downloads pictures/PDFs, E\ folders. Talos secrets are also in the 1Password vault Homelab.

## Phase 01 Windows (by hand)

Pull the 990 PRO and the FireCuda, install Windows 11 onto the whole MP510, Device encryption OFF, BitLocker stays off until the end. GPU driver, Riot/Vanguard. Reconnect the drives, 9100 PRO in M.2_1.

## Phase 02 NixOS install (from the minimal ISO)

1. Black screen on the 5080: use the motherboard HDMI or boot with `nomodeset`.
2. Optional remote access: `passwd; sudo systemctl start sshd; ip -br a`.
3. Clone and run the installer:
   ```
   export NIX_CONFIG="experimental-features = nix-command flakes"
   nix-shell -p gh git
   gh auth login
   gh repo clone cchharris/dotfiles ~/dotfiles -- -b feat/nvim-darkfiber
   cd ~/dotfiles && sudo -E bash scripts/mainrig-install.sh
   ```
   `scripts/mainrig-install.sh`:
   - finds the disks by **model** under `/dev/disk/by-id` (`Samsung_SSD_9100_PRO_1TB`, `Samsung_SSD_990_PRO_4TB`, `Seagate_FireCuda_510*`) and shows each serial in the plan; override with `ROOT_DISK=` `GAMES1_DISK=` `GAMES2_DISK=`
   - refuses anything that resolves to the MP510, a disk with mounted partitions, or two roles on one disk
   - asks YES per disk before wiping, and asks for ONE LUKS passphrase used for all three volumes (systemd-cryptsetup retries a cached passphrase, so boot asks once)
   - partitions, encrypts, formats, mounts under `/mnt` exactly as `hardware/mainrig.nix` expects, fills its `REPLACE-ME-*` UUIDs from `blkid` and shows the diff
   - runs `nixos-install --flake .#mainrig` after a final YES (nixos-install then asks for the root password)
   - missing tools: `nix-shell -p gptfdisk cryptsetup btrfs-progs dosfstools`
4. Before rebooting (or right after the first boot): commit and push the filled-in `hardware/mainrig.nix`.

systemd-boot won't list Windows (separate ESP): use the firmware boot menu (F8).

## Phase 03 post-install, in this order

1. Secure Boot (see the `nixos/modules/secureboot.nix` header): `sudo sbctl create-keys` -> set `cchharris.nixos.secureboot.enable = true` in `nixos/hosts/mainrig.nix` -> `sudo nixos-rebuild switch --flake ~/dotfiles#mainrig` -> `sudo sbctl verify` -> firmware Setup Mode -> `sudo sbctl enroll-keys --microsoft` -> enable Secure Boot -> `bootctl status`.
2. TPM-enroll **all three** LUKS volumes: `hardware/mainrig.nix` has `tpm2-device=auto` on root, games-primary and games-secondary, and once root unlocks by TPM no passphrase is typed for the others to reuse:
   `sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 /dev/disk/by-uuid/<luks-uuid>` for each (UUIDs in `hardware/mainrig.nix`).
   (Alternative for the game drives: keyfile on the encrypted root + `nofail`, which needs a change to `hardware/mainrig.nix`.)
3. Recovery key on all three LUKS volumes (`sudo systemd-cryptenroll --recovery-key /dev/disk/by-uuid/<luks-uuid>`), store them in 1Password.
4. Windows: check Vanguard with Secure Boot on, then BitLocker on, key to 1Password.
5. `sudo tailscale up`. Restore .ssh/.gnupg/.kube/.talos from the NAS (cifs-utils), fix permissions; `talosctl --context homelab version`, `kubectl get nodes`. New SSH key -> authorize on razer-blade in dotfiles.
6. Steam: add `/mnt/games-primary` and `/mnt/games-secondary` libraries; redownload.
7. Restore wanted data from the NAS backup.

## Phase 04 verify

Cold boot unlocks all three volumes with no prompt and the game drives mount; each recovery key tested once; firmware default = NixOS, Windows boots from the firmware menu.

## Later

Merge `feat/nvim-darkfiber` into main. Lutris/Battle.net for WoW, Windows VM, GPU passthrough, scx tuning.
