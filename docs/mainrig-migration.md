# mainrig: migration record and reference

Moved from Windows to a NixOS + Windows 11 dual boot on 2026-12-21/22. ASUS TUF X870-PLUS WiFi, Ryzen 9 9950X, 64 GB, RTX 5080, COSMIC. Config: `nixos/hosts/mainrig.nix`, `hardware/mainrig.nix`, `home/mainrig.nix`.

## Still to do

- [ ] SSH: test a key login from razer-blade, then `sshAccess.keysOnly = true`. Authorize mainrig's key ("SSH - chris-home-desk") on the NAS (`nixos/hosts/nas.nix`)
- [ ] RDP (`lamco-rdp.nix`, Tailscale only): first connection, pick the screen and "Always allow" in COSMIC's dialog
- [ ] Restore .gnupg, .kube and .talos from the NAS backup, fix permissions; then `talosctl --context homelab version`, `kubectl get nodes`
- [ ] Restore anything else wanted from the backup (list below)
- [ ] razer-blade has `~/mainrig-990pro-backup-2026-12-21` (copied off the 990 PRO before the wipe): move it to the NAS, don't delete it
- [ ] Land `feat/nvim-darkfiber` on `main` (`main` is merged in), then update nixpkgs. After that, delete the Discord 1.0.171 overlay in `desktop-common.nix`
- [ ] Windows: check Vanguard with Secure Boot on, then BitLocker on, key to 1Password
- [ ] Watch the Dell U2722D (see "Monitors and the dock")

Backup: `\\192.168.1.20\data\mainrig-backup` (`/tank/data/mainrig-backup` on the NAS). Use the IP: `nas` resolves to the tailnet name and SMB fails. Holds Projects, repos, windows-secrets (.ssh .gnupg .kube .talos docker talsecret clusterconfig), wsl-secrets (+ uncommitted bosun/hawser work in wsl-worktrees.tgz), wow, Saved Games, Videos, Downloads pictures/PDFs, E\ folders. Talos secrets are also in the 1Password vault Homelab.

## Disks

| Slot | Drive | Role |
|---|---|---|
| M.2_1 (CPU Gen5) | Samsung 9100 PRO 1 TB | NixOS: 1 GiB ESP (`ESP-NIXOS`) + LUKS2 `root` -> btrfs, subvolumes `@ @nix @home @log @tmp` |
| M.2_2 (CPU Gen5) | empty | A drive here drops the GPU to x8 |
| M.2_3 (chipset) | Samsung 990 PRO 4 TB | LUKS2 `games-primary` -> btrfs, `/mnt/games-primary` |
| M.2_4 (chipset) | Force MP510 1.8 TB | Windows 11, own ESP. NEVER touch from Linux |

Boot Windows from the firmware menu (F8): systemd-boot can't list it, because it's on another ESP.

## Secure Boot and disk unlock

- lanzaboote signs the boot files with our keys in `/var/lib/sbctl`; Microsoft's are enrolled too (Windows and the GPU need them). `sbctl verify` reports `EFI/nixos/kernel-*` as unsigned: normal, the signed stub checks them by hash.
- Never pick "Install Default Keys" in the BIOS: it erases ours. A "Secure Boot violation": set OS Type to "Other OS" to get in.
- Both LUKS volumes have the passphrase, a recovery key (1Password) and TPM2 unlock on PCR 7. If the TPM stops unlocking (a firmware update or key change alters PCR 7), type the passphrase and re-enroll each one:
  `sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7 /dev/disk/by-uuid/<luks-uuid>` (UUIDs in `hardware/mainrig.nix`).

## Monitors and the dock

- Cabling: ASUS PG32UCDM on the 5080's HDMI and also on the Razer Thunderbolt 5 Dock (on purpose, for the MacBook). Dell U2722D on the dock only. The dock is on the motherboard's USB4 port (ASM4242), so its video comes from the 9950X iGPU.
- The layout (ASUS 120 Hz, Dell at 150% on its right, the ASUS's dock output off) is declared in `home/mainrig.nix` for every connector set seen so far. COSMIC saves one layout per set of connector names and the dock renumbers its outputs (DP-4/5, DP-6/7), so a new number would start from defaults: add it there. It is applied at boot, only when changed.
- Dock plugged in at power-on: the firmware's connection sometimes breaks when Linux takes it over ("downstream port is locked", failed tunnels, 2 of 4 DisplayPort lanes): 3 of 4 starts after the firmware update, against 0 of 2 with the dock plugged in at the login screen. On 2026-12-22 that left the login screen without any output (cosmic-comp: "Backend initialized without output"). The login screen now gets the declared layouts too, which should keep it from going black. Until the Dell has its own cable, plug the dock in at the login screen. Don't reset the link by unbinding and rebinding the `thunderbolt` driver (`0000:72:00.0`): tried the same evening, USB came back but the dock's video didn't, and the Dell stayed dark.
- The Dell went dark at times, in Windows too, but never with the MacBook on the same dock. During the drop on 2026-12-21 the kernel saw no hotplug and logged no error. Later that evening the ASM4242 firmware was updated from Windows (`200011.240722` -> `200111.250708`, ASUS PD-GX tool first, then ASM4242). No drop reported since.
- Dell at low resolution: check `rx_speed` in `/sys/bus/thunderbolt/devices/0-1/`. At 10.0 Gb/s, power cycle the dock (USB-C and power unplugged). At 20.0 Gb/s, COSMIC remembered the wrong mode: `cosmic-randr mode DP-6 2560 1440 --refresh 59.951` (the connector is sometimes `DP-7`).
- 2026-12-22, about 21:25: the Dell dropped again during a game, on kernel 7.4, with no hotplug and nothing in the log. Its cable from the dock was changed from USB-C -> DisplayPort to USB-C -> HDMI. That gives each monitor its own output (DP-4 and DP-5) instead of one split (MST) signal. Under test. The dock's slow start is a separate problem.
- If it still drops: a cable that skips the dock, from the 5080's DisplayPort or the motherboard's HDMI port.
- The ASUS flickers at 240 Hz, with adaptive sync on or off; 120 Hz is steady. Its firmware is MCM106, the newest was MCM112.
- HDR: COSMIC 1.11 has none (pop-os/cosmic-comp#1384). Decided 2026-12-21 to stay on COSMIC as is and use Windows for HDR until it does.

## Hardware and app quirks

- Bluetooth (MediaTek MT7925, `13d3:3602`): its firmware load often times out. On 6.18 it stayed dead; on 7.1 and newer the driver resets the chip and it comes up about 30 s after boot. Stay on 7.1 or newer.
- COSMIC starts apps pinned to the 9950X iGPU, so `gaming.forceNvidia` puts Steam and its games back on the 5080.
- NonSteamLaunchers' prefix (Battle.net and everything installed in it, WoW included) is `/mnt/games-primary/NonSteamLaunchers`, linked from `~/.local/share/Steam/steamapps/compatdata/4206469918`. NSL's "start fresh" may not follow the link.
- WoW addons: WowUp-CF, pointed at `.../NonSteamLaunchers/pfx/drive_c/Program Files (x86)/World of Warcraft`.
- Kernel: linux-cachyos 7.4 since 2026-12-22. The last 7.3.7 system is generation 16 in the boot menu.
- NZXT fan controller (`1e71:2020`): sometimes ignores the driver's detect command at boot. Reads of its hwmon files then hang and CoolerControl leaves the case fans at 25%. `fan-control.nix` repeats the command before CoolerControl starts; look for "NZXT fan controller answered" in `journalctl -b -u coolercontrold`. It also loses commands sent less than about 50 ms apart, so fan 2 ignored its curve: `pkgs/nzxt-smart2-delay` is the kernel driver with a 60 ms pause per command (`fanControl.nzxtCommandDelay`).
- Lighting: OpenRazer/Polychromatic has the Huntsman V3 Pro 8KHz, Basilisk V3 Pro 35K and Goliathus. OpenRGB has the RAM, 5080, motherboard, NZXT controller, ASUS monitor and the dock, but only what is connected when it starts: `sudo systemctl restart openrgb` after plugging the dock in late. Neither supports the Seiren V3 Chroma's or the Kiyo V2's settings, or the Kraken `1e71:300e`; the microphone and camera themselves work.
- Elgato: only the Stream Deck MK.2 (`streamdeck.nix`).
- 1Password's SSH agent has to be switched on once in the app: it rejects the setting home-manager writes.

## Reinstalling

`scripts/mainrig-install.sh` from the NixOS ISO wipes the 9100 PRO **and the 990 PRO (games)**, asking per disk, and never the MP510. Its header has the details; the Secure Boot order is in `nixos/modules/secureboot.nix`. Black screen on the 5080 in the installer: use the motherboard's video output or `nomodeset`. The full original runbook is in git: `git show e6b4f0c:docs/mainrig-migration.md`.

## Ideas

Windows VM, GPU passthrough, scx tuning.
