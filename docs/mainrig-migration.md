# mainrig migration runbook (state 2026-12-21)

Hardware: ASUS TUF X870-PLUS WiFi, Ryzen 9 9950X, 64 GB, RTX 5080. Desktop: COSMIC (Hyprland off). Install from branch `feat/nvim-darkfiber`.

| Slot | Drive | Role |
|---|---|---|
| M.2_1 (CPU Gen5) | Samsung 9100 PRO 1 TB | NixOS: 1 GiB ESP (`ESP-NIXOS`) + LUKS2 `root` -> btrfs `nixos`, subvolumes `@ @nix @home @log @tmp`, zstd |
| M.2_2 (CPU Gen5) | empty | A drive here drops the GPU to x8 |
| M.2_3 (chipset) | Samsung 990 PRO 4 TB | LUKS2 `games-primary` -> btrfs, `/mnt/games-primary` |
| M.2_4 (chipset) | Force MP510 1.8 TB | Windows 11, own ESP. NEVER touch from Linux |

Disk IDs as Windows saw them on 2026-12-21 (NVMe EUI-64, not serials): MP510 `6479_A71C_9301_3644`, 990 PRO `0025_384B_41A0_F5E1`.

The FireCuda 510 2 TB was taken out of the PC, so there is no second game drive and the GPU keeps x16.

## Phase 00 backup: DONE

All in `\\192.168.1.20\data\mainrig-backup` (use the IP; `nas` resolves to the tailnet name and SMB fails): Projects, repos, windows-secrets (.ssh .gnupg .kube .talos docker talsecret clusterconfig), wsl-secrets (+ uncommitted bosun/hawser work in wsl-worktrees.tgz), wow, Saved Games, Videos, Downloads pictures/PDFs, E\ folders. Talos secrets are also in the 1Password vault Homelab.

## Phase 01 Windows (by hand)

Pull the 990 PRO, install Windows 11 onto the whole MP510, Device encryption OFF, BitLocker stays off until the end. GPU driver, Riot/Vanguard. Reconnect the 990 PRO in M.2_3, 9100 PRO in M.2_1.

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
   - finds the disks by **model** under `/dev/disk/by-id` (`Samsung_SSD_9100_PRO_1TB`, `Samsung_SSD_990_PRO_4TB`) and shows each serial in the plan; override with `ROOT_DISK=` `GAMES1_DISK=`
   - refuses anything that resolves to the MP510, a disk with mounted partitions, or two roles on one disk
   - asks YES per disk before wiping, and asks for ONE LUKS passphrase used for both volumes (systemd-cryptsetup retries a cached passphrase, so boot asks once)
   - partitions, encrypts, formats, mounts under `/mnt` exactly as `hardware/mainrig.nix` expects, fills its `REPLACE-ME-*` UUIDs from `blkid` and shows the diff
   - runs `nixos-install --flake .#mainrig` after a final YES (nixos-install then asks for the root password)
   - missing tools: `nix-shell -p gptfdisk cryptsetup btrfs-progs dosfstools`
4. Before rebooting (or right after the first boot): commit and push the filled-in `hardware/mainrig.nix`.

systemd-boot won't list Windows (separate ESP): use the firmware boot menu (F8).

## Phase 03 post-install, in this order

Progress (2026-12-21):
- [x] sbctl keys created, lanzaboote enabled, boot files signed
- [x] Own keys + Microsoft's enrolled, Secure Boot on (`bootctl status`: enabled (user)), Windows still boots. Never pick "Install Default Keys" in the BIOS: it erases ours
- [x] `root` and `games-primary` each have the passphrase, a recovery key (1Password, tested) and TPM2 unlock on PCR 7
- [x] Reboot test: both volumes unlocked by TPM within about 4 s of boot and mounted, Secure Boot still on
- [x] Dock approved in bolt (policy auto), its USB devices work
- [x] `/mnt/games-primary` belongs to cchharris, NAS Nix cache, CachyOS tweaks (stock kernel)
- [x] Bluetooth (MediaTek MT7925, `13d3:3602`): on 6.18.66 the firmware load timed out on 3 of 4 boots ("Execution of wmt command timed out") and restarting the adapter did not help. Fixed by `linuxPackages_latest` (7.3.7): the timeout still happens, but the driver resets the chip and it comes up about 30 s after boot. Stay on 7.1 or newer
- [x] Discord 1.0.171 starts (overlay in `desktop-common.nix`; delete it after the next nixpkgs update)
- [x] SSH: razer-blade and hobbynix keys authorized, no root login. mainrig's own key is "SSH - chris-home-desk"
- [x] NonSteamLaunchers' prefix (Battle.net and everything installed in it) is on the game drive: `/mnt/games-primary/NonSteamLaunchers`, linked from `~/.local/share/Steam/steamapps/compatdata/4206469918`. NSL's "start fresh" may not follow the link
- [x] RGB: OpenRGB finds the RAM, 5080, motherboard, NZXT controller, Razer mouse/mat/dock, ASUS monitor and Stream Deck. Not the Huntsman V3 Pro 8KHz (OpenRazer has it) or the Kraken `1e71:300e`
- [x] Steam and games run on the 5080 (`gaming.forceNvidia`): COSMIC starts apps pinned to the 9950X iGPU
- [x] WoW and WoW Forever on the game drive, addons and settings restored from the NAS backup, updated with WowUp-CF (ElvUI too, so `Update-ElvUI.ps1` is Windows-only now)
- [ ] SSH: test a key login, then `PasswordAuthentication = false`. Authorize mainrig's key on the NAS
- [ ] RDP: `lamco-rdp.nix`, Tailscale only. First connection: pick the screen and "Always allow" in COSMIC's dialog
- [ ] Merge `main` (conflicts in `flake.nix` and `flake.lock`)

If the TPM stops unlocking (a firmware update or Secure Boot key change alters PCR 7), type the passphrase and re-enroll each volume: `sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7 /dev/disk/by-uuid/<luks-uuid>`.

### Monitors and the dock

- Cabling: ASUS PG32UCDM on the 5080's HDMI and also on the Razer Thunderbolt 5 Dock (on purpose, for the MacBook). Dell U2722D on the dock only. The dock is on the motherboard's USB4 port (ASM4242), so its video comes from the 9950X iGPU.
- On mainrig the ASUS's dock output (`DP-4`) should be off: `cosmic-randr disable DP-4`. It came back on after one reboot.
- The Dell goes dark at times, in Windows too, but never with the MacBook on the same dock. At a drop on 2026-12-21 the kernel saw no hotplug and logged no error.
- ASM4242 firmware updated from Windows on 2026-12-21 (`200011.240722` -> `200111.250708`, ASUS PD-GX tool first, then ASM4242). Not known yet whether it stops the drops. On both boots after it the dock link had 2 DP lanes instead of 4 and the Dell was stuck at 2048x1080 24 Hz; on the second the USB4 link was also 20 Gb/s instead of 40.
- Power cycling the dock (USB-C and power unplugged) brought back 40 Gb/s, 4 lanes and 1440p60 on 2026-12-21.
- If the Dell is at 2048x1080 with the dock at full speed (`rx_speed` 20.0 Gb/s per lane in `/sys/bus/thunderbolt/devices/0-1/`), COSMIC has remembered the wrong mode: `cosmic-randr mode DP-6 2560 1440 --refresh 59.951` (the connector is sometimes `DP-7`).
- Fallback: a direct cable from the 5080 to the Dell's other input.

1. Secure Boot (see the `nixos/modules/secureboot.nix` header): `sudo sbctl create-keys` -> set `cchharris.nixos.secureboot.enable = true` in `nixos/hosts/mainrig.nix` -> `sudo nixos-rebuild switch --flake ~/dotfiles#mainrig` -> `sudo sbctl verify` -> firmware Setup Mode -> `sudo sbctl enroll-keys --microsoft` -> enable Secure Boot -> `bootctl status`.
2. TPM-enroll **both** LUKS volumes: `hardware/mainrig.nix` has `tpm2-device=auto` on root and games-primary, and once root unlocks by TPM no passphrase is typed for the other to reuse:
   `sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 /dev/disk/by-uuid/<luks-uuid>` for each (UUIDs in `hardware/mainrig.nix`).
   (Alternative for the game drive: keyfile on the encrypted root + `nofail`, which needs a change to `hardware/mainrig.nix`.)
3. Recovery key on both LUKS volumes (`sudo systemd-cryptenroll --recovery-key /dev/disk/by-uuid/<luks-uuid>`), store them in 1Password.
4. Windows: check Vanguard with Secure Boot on, then BitLocker on, key to 1Password.
5. (Tailscale is up.) Restore .ssh/.gnupg/.kube/.talos from the NAS (cifs-utils), fix permissions; `talosctl --context homelab version`, `kubectl get nodes`. New SSH key -> authorize on razer-blade in dotfiles.
6. Steam: add the `/mnt/games-primary` library; redownload.
7. Restore wanted data from the NAS backup.

## Phase 04 verify

Cold boot unlocks both volumes with no prompt and the game drive mounts; each recovery key tested once; firmware default = NixOS, Windows boots from the firmware menu.

## Later

HDR: COSMIC 1.11 has none (pop-os/cosmic-comp#1384). Decided 2026-12-21 to stay on COSMIC as is and use Windows for HDR until it does: no Plasma, gamescope session or cosmic-hdr build.

Merge `feat/nvim-darkfiber` into main. Lutris/Battle.net for WoW, Windows VM, GPU passthrough, scx tuning.
