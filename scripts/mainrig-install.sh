#!/usr/bin/env bash
# Partition, encrypt and install NixOS on mainrig (Phase 02).
#
# Run as root from the NixOS minimal installer, inside a clone of the dotfiles:
#   git clone -b <branch> https://github.com/cchharris/dotfiles && cd dotfiles
#   sudo ./scripts/mainrig-install.sh
#
# Layout (matches hardware/mainrig.nix):
#   ROOT disk (Samsung 9100 PRO 1TB):  p1 = 1 GiB ESP (FAT32, label ESP-NIXOS)
#                                      p2 = LUKS2 "root" -> btrfs "nixos" with
#                                           @ @nix @home @log @tmp
#   GAMES1 (Samsung 990 PRO 4TB):      p1 = LUKS2 "games-primary"   -> btrfs
#   GAMES2 (Seagate FireCuda 510 2TB): p1 = LUKS2 "games-secondary" -> btrfs
#   Force MP510 (Windows) is never touched: the script refuses to select it.
#
# hardware/mainrig.nix unlocks all three LUKS volumes with tpm2-device=auto (no
# keyfiles). Until the TPM is enrolled (after Secure Boot, see
# nixos/modules/secureboot.nix) they unlock by passphrase, so this script uses
# ONE passphrase for all three: systemd-cryptsetup caches it and tries it on the
# next volume, so boot asks once.
#
# Disks are found by /dev/disk/by-id model name, never /dev/nvmeX. Overrides:
#   ROOT_DISK=/dev/... GAMES1_DISK=/dev/... GAMES2_DISK=/dev/...
#   TARGET=/mnt           where to mount the new system
#   SKIP_INSTALL=1        stop after mounting and filling in the UUIDs
#   ALLOW_ANY_MODEL=1     skip the model check (testing with loop devices only)
#
# Disk models seen from Windows on 2026-12-21 (Windows reports NVMe EUI-64 IDs
# in place of serials; check the serial column printed by the plan below):
#   Force MP510                             EUI 6479_A71C_9301_3644  1.8 TB  Windows
#   Samsung SSD 990 PRO 4TB                 EUI 0025_384B_41A0_F5E1  3.7 TB
#   Seagate FireCuda 510 SSD ZP2000GM30001  EUI 0024_CF01_4800_12B0  1.9 TB
#   Samsung SSD 9100 PRO 1TB                (not installed yet on 2026-12-21)
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
HW="$REPO/hardware/mainrig.nix"
TARGET=${TARGET:-/mnt}
BTRFS_OPTS="compress=zstd,noatime,ssd,space_cache=v2"
WINDOWS_MODEL_RE='MP510'

die() { echo "ERROR: $*" >&2; exit 1; }
confirm() {
  local answer
  read -r -p "$1 Type YES to continue: " answer
  [[ "$answer" == "YES" ]] || die "aborted (got '$answer')"
}

[[ $EUID -eq 0 ]] || die "run as root"
[[ -f "$HW" ]] || die "$HW not found; run from the dotfiles clone"
for tool in sgdisk cryptsetup mkfs.btrfs mkfs.vfat btrfs blkid lsblk udevadm wipefs; do
  command -v "$tool" >/dev/null || die "missing $tool (nix-shell -p gptfdisk cryptsetup btrfs-progs dosfstools)"
done

# One /dev/disk/by-id/nvme-<model>_<serial> link per disk (not -partN, not eui.*).
find_disk() {
  local pattern=$1 matches
  mapfile -t matches < <(find /dev/disk/by-id -maxdepth 1 -name "nvme-${pattern}_*" ! -name '*-part*' ! -name '*_[0-9]' | sort)
  [[ ${#matches[@]} -eq 1 ]] || die "expected one disk matching '$pattern', found ${#matches[@]}: ${matches[*]:-none}. Set the *_DISK override."
  echo "${matches[0]}"
}

ROOT_DISK=${ROOT_DISK:-$(find_disk 'Samsung_SSD_9100_PRO_1TB')}
GAMES1_DISK=${GAMES1_DISK:-$(find_disk 'Samsung_SSD_990_PRO_4TB')}
GAMES2_DISK=${GAMES2_DISK:-$(find_disk 'Seagate_FireCuda_510*')}

declare -A DEV
for role in ROOT GAMES1 GAMES2; do
  var="${role}_DISK"
  path=${!var}
  dev=$(readlink -f "$path")
  [[ -b "$dev" ]] || die "$role: $path is not a block device"
  [[ "$(lsblk -dno TYPE "$dev")" == "disk" || "$(lsblk -dno TYPE "$dev")" == "loop" ]] || die "$role: $dev is not a whole disk"
  model=$(lsblk -dno MODEL "$dev" | xargs || true)
  if [[ "$model" =~ $WINDOWS_MODEL_RE || "$path" =~ $WINDOWS_MODEL_RE ]]; then
    die "$role resolves to the Windows disk ($model, $path). Refusing."
  fi
  if lsblk -no MOUNTPOINTS "$dev" 2>/dev/null | grep -q '[^[:space:]]'; then
    die "$role: $dev has mounted partitions"
  fi
  DEV[$role]=$dev
done
[[ "${DEV[ROOT]}" != "${DEV[GAMES1]}" && "${DEV[ROOT]}" != "${DEV[GAMES2]}" && "${DEV[GAMES1]}" != "${DEV[GAMES2]}" ]] \
  || die "two roles resolve to the same disk"
if [[ "${ALLOW_ANY_MODEL:-0}" != 1 ]]; then
  [[ "$(lsblk -dno MODEL "${DEV[ROOT]}")" == *9100* ]] || die "ROOT disk is not a 9100 PRO"
  [[ "$(lsblk -dno MODEL "${DEV[GAMES1]}")" == *990* ]] || die "GAMES1 disk is not a 990 PRO"
  [[ "$(lsblk -dno MODEL "${DEV[GAMES2]}")" == *FireCuda* ]] || die "GAMES2 disk is not a FireCuda"
fi

# Partition N of a disk, as the kernel names it (nvme0n1p1, loop0p1, sda1).
part() {
  local name
  name=$(lsblk -lnpo NAME,PARTN "$1" | awk -v n="$2" '$2 == n { print $1 }')
  [[ -n "$name" ]] || die "no partition $2 on $1"
  echo "$name"
}

echo
echo "================ mainrig install plan ================"
for role in ROOT GAMES1 GAMES2; do
  dev=${DEV[$role]}
  printf '%-7s %-14s %-40s serial %-22s %s\n' "$role" "$dev" \
    "$(lsblk -dno MODEL "$dev" | xargs || true)" "$(lsblk -dno SERIAL "$dev" | xargs || true)" "$(lsblk -dno SIZE "$dev" | xargs)"
done
cat <<EOF

  ROOT:   ERASE. GPT, 1 GiB ESP (ESP-NIXOS) + LUKS2 "root", btrfs "nixos",
          subvolumes @ @nix @home @log @tmp, mounted under $TARGET
  GAMES1: ERASE. GPT, LUKS2 "games-primary", btrfs, $TARGET/mnt/games-primary
  GAMES2: ERASE. GPT, LUKS2 "games-secondary", btrfs, $TARGET/mnt/games-secondary
  Every other disk (including the Windows Force MP510) is left alone.
EOF
lsblk -o NAME,MODEL,SIZE,FSTYPE,LABEL,MOUNTPOINTS "${DEV[ROOT]}" "${DEV[GAMES1]}" "${DEV[GAMES2]}"
echo
confirm "ERASE ROOT disk ${DEV[ROOT]} ($(lsblk -dno MODEL "${DEV[ROOT]}" | xargs || true))?"
confirm "ERASE GAMES1 disk ${DEV[GAMES1]} ($(lsblk -dno MODEL "${DEV[GAMES1]}" | xargs || true))?"
confirm "ERASE GAMES2 disk ${DEV[GAMES2]} ($(lsblk -dno MODEL "${DEV[GAMES2]}" | xargs || true))?"

read -r -s -p "LUKS passphrase (used for all three volumes): " PASS; echo
read -r -s -p "Repeat passphrase: " PASS2; echo
[[ -n "$PASS" && "$PASS" == "$PASS2" ]] || die "passphrases empty or different"
unset PASS2

luks_format_open() { # <partition> <mapper name>
  printf '%s' "$PASS" | cryptsetup luksFormat --type luks2 --batch-mode --key-file=- "$1"
  printf '%s' "$PASS" | cryptsetup open --key-file=- "$1" "$2"
}

echo "== partitioning"
for role in ROOT GAMES1 GAMES2; do
  wipefs -a "${DEV[$role]}"
  sgdisk --zap-all "${DEV[$role]}"
done
sgdisk -n1:1MiB:+1GiB -t1:EF00 -c1:ESP-NIXOS -n2:0:0 -t2:8309 -c2:root "${DEV[ROOT]}"
sgdisk -n1:1MiB:0 -t1:8309 -c1:games-primary "${DEV[GAMES1]}"
sgdisk -n1:1MiB:0 -t1:8309 -c1:games-secondary "${DEV[GAMES2]}"
for role in ROOT GAMES1 GAMES2; do partprobe "${DEV[$role]}" 2>/dev/null || blockdev --rereadpt "${DEV[$role]}" || true; done
udevadm settle

ESP_PART=$(part "${DEV[ROOT]}" 1)
ROOT_PART=$(part "${DEV[ROOT]}" 2)
G1_PART=$(part "${DEV[GAMES1]}" 1)
G2_PART=$(part "${DEV[GAMES2]}" 1)

echo "== formatting"
mkfs.vfat -F 32 -n ESP-NIXOS "$ESP_PART"
luks_format_open "$ROOT_PART" root
luks_format_open "$G1_PART" games-primary
luks_format_open "$G2_PART" games-secondary
unset PASS
mkfs.btrfs -f -L nixos /dev/mapper/root
mkfs.btrfs -f -L games-primary /dev/mapper/games-primary
mkfs.btrfs -f -L games-secondary /dev/mapper/games-secondary

echo "== subvolumes"
tmp=$(mktemp -d)
mount /dev/mapper/root "$tmp"
for sv in @ @nix @home @log @tmp; do btrfs subvolume create "$tmp/$sv"; done
umount "$tmp"
rmdir "$tmp"

echo "== mounting under $TARGET"
mkdir -p "$TARGET"
mount -o "subvol=/@,$BTRFS_OPTS" /dev/mapper/root "$TARGET"
mkdir -p "$TARGET"/{nix,home,var/log,tmp,boot,mnt/games-primary,mnt/games-secondary}
mount -o "subvol=/@nix,$BTRFS_OPTS" /dev/mapper/root "$TARGET/nix"
mount -o "subvol=/@home,$BTRFS_OPTS" /dev/mapper/root "$TARGET/home"
mount -o "subvol=/@log,$BTRFS_OPTS" /dev/mapper/root "$TARGET/var/log"
mount -o "subvol=/@tmp,$BTRFS_OPTS" /dev/mapper/root "$TARGET/tmp"
chmod 1777 "$TARGET/tmp"
mount -o fmask=0077,dmask=0077 "$ESP_PART" "$TARGET/boot"
mount -o "$BTRFS_OPTS" /dev/mapper/games-primary "$TARGET/mnt/games-primary"
mount -o "$BTRFS_OPTS" /dev/mapper/games-secondary "$TARGET/mnt/games-secondary"
findmnt -R "$TARGET"

echo "== filling UUIDs into hardware/mainrig.nix"
uuid() { blkid -s UUID -o value "$1"; }
sed -i \
  -e "s|REPLACE-ME-ROOT-LUKS-UUID|$(uuid "$ROOT_PART")|" \
  -e "s|REPLACE-ME-GAMES-PRIMARY-LUKS-UUID|$(uuid "$G1_PART")|" \
  -e "s|REPLACE-ME-GAMES-SECONDARY-LUKS-UUID|$(uuid "$G2_PART")|" \
  -e "s|REPLACE-ME-ESP-UUID|$(uuid "$ESP_PART")|" \
  "$HW"
git -C "$REPO" --no-pager diff -- hardware/mainrig.nix || true
if grep -q 'REPLACE-ME-' "$HW"; then die "placeholders left in $HW"; fi

if [[ "${SKIP_INSTALL:-0}" == 1 ]]; then
  echo "SKIP_INSTALL=1: stopping before nixos-install. Everything is mounted under $TARGET."
  exit 0
fi

confirm "Run nixos-install --flake $REPO#mainrig into $TARGET?"
nixos-install --root "$TARGET" --flake "$REPO#mainrig" --option experimental-features 'nix-command flakes'

cat <<EOF

Installed. Before rebooting, commit the filled-in UUIDs so they aren't lost:
  cd $REPO && git add hardware/mainrig.nix && git commit -m "fix(mainrig): real disk UUIDs"
  (push once git/SSH is set up on the new system, or copy the repo to $TARGET/home/cchharris)
Then: reboot, pull the USB stick, and follow nixos/modules/secureboot.nix for Secure Boot + TPM.
EOF
