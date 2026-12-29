#!/usr/bin/env bash
# Move hobbynix from the Crucial M4 SATA SSD onto the FireCuda 510 NVMe.
#
# Run as root from the running hobbynix, inside ~/dotfiles, with browsers, Steam
# and Discord closed (their profiles are copied live):
#   sudo ./scripts/hobbynix-migrate-nvme.sh
#
# What it does (layout in hardware/hobbynix.nix):
#   1. ERASES the FireCuda: 1 GiB ESP (ESP-NIXOS) + btrfs "nixos" with
#      @ @nix @home @log @tmp @swap @data, and a 16 GiB swapfile in @swap.
#   2. Writes the new UUIDs into hardware/hobbynix.nix.
#   3. Copies the root filesystem's state (/etc, /var, /root, /opt, …; not /nix)
#      and /home from the running system. Passwords, SSH host keys, machine-id,
#      CoolerControl curves, Wi-Fi, Tailscale, Flatpaks all come along.
#   4. nixos-install from this checkout. systemd-boot goes onto the new ESP and
#      becomes the first firmware boot entry.
#   5. Copies /mnt/data (the SSHD) into @data. Safe to rerun: rsync resumes.
#
# The M4 and the SSHD are only read, never written. The old system still boots
# from the M4 (F8 boot menu) until the M4 is wiped.
#
# Overrides: NEW_DISK=/dev/disk/by-id/...  TARGET=/mnt/hobbynix-new
#            SKIP_DATA=1 (skip step 5)     DATA_ONLY=1 (step 5 only, disk mounted)
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
HW="$REPO/hardware/hobbynix.nix"
TARGET=${TARGET:-/mnt/hobbynix-new}
NEW_DISK=${NEW_DISK:-/dev/disk/by-id/nvme-Seagate_FireCuda_510_SSD_ZP2000GM30001_7QE0044Q}
BTRFS_OPTS="compress=zstd,noatime,ssd,space_cache=v2"
SUBVOLS=(@ @nix @home @log @tmp @swap @data)

die() { echo "ERROR: $*" >&2; exit 1; }
confirm() {
  local answer
  read -r -p "$1 Type YES to continue: " answer
  [[ "$answer" == "YES" ]] || die "aborted (got '$answer')"
}

[[ $EUID -eq 0 ]] || die "run as root"
# hobbynix doesn't carry the partitioning tools: rerun inside a shell that has them
if [[ -z "${MIGRATE_IN_NIX_SHELL:-}" ]]; then
  export MIGRATE_IN_NIX_SHELL=1
  exec nix --extra-experimental-features 'nix-command flakes' shell \
    nixpkgs#gptfdisk nixpkgs#dosfstools nixpkgs#btrfs-progs nixpkgs#rsync nixpkgs#parted \
    -c "${BASH_SOURCE[0]}" "$@"
fi
[[ -f "$HW" ]] || die "$HW not found; run from the dotfiles checkout"
for tool in sgdisk mkfs.btrfs mkfs.vfat btrfs blkid lsblk udevadm wipefs rsync nixos-install; do
  command -v "$tool" >/dev/null || die "missing $tool (nix shell nixpkgs#gptfdisk nixpkgs#dosfstools)"
done

copy_data() {
  mountpoint -q "$TARGET/mnt/data" || die "$TARGET/mnt/data is not mounted"
  ls /mnt/data >/dev/null # trigger the old automount
  mountpoint -q /mnt/data || die "old /mnt/data (the SSHD) is not mounted"
  echo "== copying /mnt/data ($(du -sh /mnt/data 2>/dev/null | cut -f1)) into @data"
  rsync -aHAXS --numeric-ids --info=progress2 /mnt/data/ "$TARGET/mnt/data/"
}

if [[ "${DATA_ONLY:-0}" == 1 ]]; then
  copy_data
  exit 0
fi

DEV=$(readlink -f "$NEW_DISK")
[[ -b "$DEV" && "$(lsblk -dno TYPE "$DEV")" == disk ]] || die "$NEW_DISK is not a whole disk"
[[ "$(lsblk -dno MODEL "$DEV")" == *FireCuda* ]] || die "$DEV is not the FireCuda"
[[ "$(findmnt -no SOURCE /)" != "$DEV"* ]] || die "$DEV holds the running root"
if lsblk -no MOUNTPOINTS "$DEV" | grep -q '[^[:space:]]'; then
  die "$DEV has mounted partitions"
fi
grep -q '00000000-0000-0000-0000-000000000000' "$HW" \
  || die "$HW has no placeholder UUIDs (already migrated?). git checkout it first."

part() {
  local name
  name=$(lsblk -lnpo NAME,PARTN "$1" | awk -v n="$2" '$2 == n { print $1 }')
  [[ -n "$name" ]] || die "no partition $2 on $1"
  echo "$name"
}

echo
echo "================ hobbynix NVMe migration ================"
printf 'ERASE  %-14s %-40s serial %s  %s\n' "$DEV" "$(lsblk -dno MODEL "$DEV" | xargs)" \
  "$(lsblk -dno SERIAL "$DEV" | xargs)" "$(lsblk -dno SIZE "$DEV" | xargs)"
lsblk -o NAME,MODEL,SIZE,FSTYPE,LABEL,MOUNTPOINTS "$DEV"
echo
echo "Copied from (read only): / and /home on $(findmnt -no SOURCE /), /mnt/data on the SSHD"
echo
confirm "ERASE $DEV ($(lsblk -dno MODEL "$DEV" | xargs))?"

echo "== partitioning"
wipefs -a "$DEV"
sgdisk --zap-all "$DEV"
sgdisk -n1:1MiB:+1GiB -t1:EF00 -c1:ESP-NIXOS -n2:0:0 -t2:8300 -c2:nixos "$DEV"
partprobe "$DEV" 2>/dev/null || blockdev --rereadpt "$DEV" || true
udevadm settle
ESP_PART=$(part "$DEV" 1)
ROOT_PART=$(part "$DEV" 2)

echo "== formatting"
mkfs.vfat -F 32 -n ESP-NIXOS "$ESP_PART"
mkfs.btrfs -f -L nixos "$ROOT_PART"

echo "== subvolumes"
tmp=$(mktemp -d)
mount "$ROOT_PART" "$tmp"
for sv in "${SUBVOLS[@]}"; do btrfs subvolume create "$tmp/$sv"; done
btrfs filesystem mkswapfile --size 16g "$tmp/@swap/swapfile"
umount "$tmp"
rmdir "$tmp"

echo "== mounting under $TARGET"
mkdir -p "$TARGET"
mount -o "subvol=/@,$BTRFS_OPTS" "$ROOT_PART" "$TARGET"
mkdir -p "$TARGET"/{nix,home,var/log,tmp,swap,mnt/data,boot}
mount -o "subvol=/@nix,$BTRFS_OPTS" "$ROOT_PART" "$TARGET/nix"
mount -o "subvol=/@home,$BTRFS_OPTS" "$ROOT_PART" "$TARGET/home"
mount -o "subvol=/@log,$BTRFS_OPTS" "$ROOT_PART" "$TARGET/var/log"
mount -o "subvol=/@tmp,$BTRFS_OPTS" "$ROOT_PART" "$TARGET/tmp"
mount -o "subvol=/@swap,noatime" "$ROOT_PART" "$TARGET/swap"
mount -o "subvol=/@data,$BTRFS_OPTS" "$ROOT_PART" "$TARGET/mnt/data"
chmod 1777 "$TARGET/tmp"
mount -o fmask=0077,dmask=0077 "$ESP_PART" "$TARGET/boot"
findmnt -R "$TARGET"

echo "== filling UUIDs into hardware/hobbynix.nix"
ROOT_UUID=$(blkid -s UUID -o value "$ROOT_PART")
ESP_UUID=$(blkid -s UUID -o value "$ESP_PART")
[[ -n "$ROOT_UUID" && -n "$ESP_UUID" ]] || die "could not read the new UUIDs"
sed -i -e "s|00000000-0000-0000-0000-000000000000|$ROOT_UUID|" \
       -e "s|by-uuid/0000-0000\"|by-uuid/$ESP_UUID\"|" "$HW"
grep -q "$ROOT_UUID" "$HW" && grep -q "$ESP_UUID" "$HW" || die "UUIDs did not make it into $HW"
git -C "$REPO" --no-pager diff -- hardware/hobbynix.nix || true

echo "== copying system state (not /nix)"
# -x stays on the root filesystem, so /boot, /proc, /run, /mnt/data and the like
# are skipped; /home is on the same filesystem and gets its own subvolume.
rsync -aHAXSx --numeric-ids --info=progress2 \
  --exclude=/nix --exclude=/home --exclude=/tmp --exclude=/var/log \
  --exclude=/var/cache --exclude=/var/tmp/'*' --exclude=/swap \
  / "$TARGET/"
echo "== copying /home"
rsync -aHAXSx --numeric-ids --info=progress2 /home/ "$TARGET/home/"

echo "== nixos-install"
nixos-install --root "$TARGET" --flake "$REPO#hobbynix" --no-root-passwd --no-channel-copy

if [[ "${SKIP_DATA:-0}" != 1 ]]; then
  copy_data
fi

cat <<EOF

Done. hardware/hobbynix.nix has the new UUIDs (uncommitted, in both copies of
~/dotfiles). Reboot. The FireCuda's "Linux Boot Manager" should be first; if not, pick it in
the F8 boot menu. The old system stays on the M4 as a fallback.
EOF
