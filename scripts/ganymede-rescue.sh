# shellcheck shell=bash disable=SC2153,SC2154
# Install a bootable emergency copy of ganymede on one of its Btrfs RAID1 HDDs.
#   check    read-only: is it safe to run?
#   install  shrink the pool on that disk, add an ESP and a root partition, install, add a firmware entry
# The pool stays mounted and mirrored. The system SSD is only read. Safe to rerun after a failure.
# DISK, POOL, POOL_LABEL, RESCUE_GIB, SYSTEM_REF and EXPECT_HOST come from the wrapper.

ESP_LABEL=ganymede-rescue-ESP
ROOT_LABEL=ganymede-rescue-root
ENTRY="ganymede rescue (HDD)"
MNT=/mnt/ganymede-rescue
GIB=$((1024 * 1024 * 1024))

# Identity and accounts, so the copy comes back as the same machine. Nothing else is worth keeping.
STATE=(/etc/machine-id /etc/passwd /etc/group /etc/shadow /var/lib/agenix /etc/rancher/node)
# Which of these exist depends on how the host manages accounts (ganymede uses userborn).
for f in /etc/gshadow /etc/subuid /etc/subgid /var/lib/nixos /var/lib/userborn; do
  [ ! -e "$f" ] || STATE+=("$f")
done

die() {
  echo "STOP: $*" >&2; exit 1
}
ok() { echo "ok    $*"; }

[ "$(id -u)" = 0 ] || die "run as root"
[ "$(cat /proc/sys/kernel/hostname)" = "$EXPECT_HOST" ] || die "this is not $EXPECT_HOST"
mode=${1:-check}
case $mode in check | install) ;; *) die "usage: ganymede-rescue check|install" ;; esac

part() { lsblk -nrpo NAME,PARTLABEL "$dev" | awk -v l="$1" '$2 == l { print $1 }'; }
sysfs() { cat "/sys/class/block/$(basename "$1")/$2"; }

dev=$(readlink -f "$DISK")
[ -b "$dev" ] || die "$DISK not found"
[ -d /sys/firmware/efi/efivars ] || die "not booted through UEFI"
rootsrc=$(findmnt -nvo SOURCE /)
[ "$(lsblk -nrpso NAME,TYPE "$rootsrc" | awk '$2 == "disk" { print $1; exit }')" != "$dev" ] || die "/ is on $dev"
pool=$(part "$POOL_LABEL")
[ -n "$pool" ] || die "no partition $POOL_LABEL on $dev"
[ "$(sysfs "$pool" partition)" = 1 ] || die "$pool is not partition 1"
ok "disk $dev, pool partition $pool"

show=$(btrfs filesystem show --raw "$POOL")
grep -qi missing <<<"$show" && die "the pool is missing a disk"
[ "$(grep -c devid <<<"$show")" = 2 ] || die "expected 2 disks in the pool"
read -r devid size used < <(awk -v p="$pool" '$1 == "devid" && $NF == p { print $2, $4, $6 }' <<<"$show")
[ -n "${devid:-}" ] || die "$pool is not in the pool at $POOL"
btrfs filesystem df "$POOL" | grep -q '^Data, RAID1:' || die "the pool data is not RAID1"
btrfs filesystem df "$POOL" | grep -E '^(Data|Metadata|System),' | grep -qv RAID1 && die "the pool is not fully RAID1"
btrfs device stats --check "$POOL" >/dev/null || die "the pool has recorded disk errors; see: btrfs device stats $POOL"
ok "pool mirrored on 2 disks, no recorded errors; $((used / GIB)) of $((size / GIB)) GiB allocated on $pool"

esp=$(part "$ESP_LABEL")
root=$(part "$ROOT_LABEL")
if [ -n "$esp" ] && [ -n "$root" ]; then
  ok "rescue partitions already exist: $esp $root (they will be reformatted)"
  if findmnt -n "$esp" >/dev/null || findmnt -n "$root" >/dev/null; then die "unmount $MNT first"; fi
elif [ -n "$esp$root" ]; then
  die "only one rescue partition exists on $dev; look at it by hand"
else
  [ "$(lsblk -nro TYPE "$dev" | grep -c part)" = 1 ] || die "unexpected extra partitions on $dev"
  [ $((size - used)) -gt $(((RESCUE_GIB + ${SPARE_GIB:-50}) * GIB)) ] || die "not enough free space on $pool"
  ok "$((RESCUE_GIB)) GiB can be freed on $dev"
fi
for f in "${STATE[@]}"; do [ -e "$f" ] || die "missing $f"; done
ls /etc/ssh/ssh_host_*_key >/dev/null 2>&1 || die "no SSH host keys"
bootorder=$(efibootmgr | awk '/^BootOrder:/ { print $2 }')
[ -n "$bootorder" ] || die "cannot read the firmware boot order"
ok "firmware boot order $bootorder"

if [ "$mode" = check ]; then
  echo "All checks passed. Nothing was changed."
  exit 0
fi

echo
echo "This shrinks the pool on $dev and installs the emergency system there. Data in the pool is kept."
read -r -p "Type yes to continue: " answer
[ "$answer" = yes ] || die "cancelled"

if [ -z "$esp" ]; then
  backup="/root/$(basename "$DISK").$(date +%s).sfdisk"
  sfdisk --dump "$dev" >"$backup"
  cp "$backup" "$POOL/"
  ok "partition table saved to $backup and $POOL"

  start=$(sysfs "$pool" start)
  old=$(sysfs "$pool" size)
  new=$((((old - RESCUE_GIB * GIB / 512) / 2048) * 2048))
  # Filesystem first, 1 GiB below the new partition end, so the partition never cuts into it.
  btrfs filesystem resize "$devid:$((new * 512 - GIB))" "$POOL"
  sync
  echo "start=$start, size=$new" | sfdisk --no-reread --force -N 1 "$dev"
  partx --update --nr 1 "$dev"
  [ "$(sysfs "$pool" size)" = "$new" ] || die "the kernel did not take the new size; do not reboot, get help. Backup: $backup"
  btrfs filesystem resize "$devid:max" "$POOL"
  ok "pool partition shrunk"

  sfdisk --no-reread --force --append "$dev" <<EOF
size=1GiB, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name=$ESP_LABEL
type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name=$ROOT_LABEL
EOF
  partx --update "$dev"
  udevadm settle
  esp=$(part "$ESP_LABEL")
  root=$(part "$ROOT_LABEL")
  [ -n "$esp" ] && [ -n "$root" ] || die "new partitions did not appear; the pool is fine"
fi
case "$esp$root" in *"$pool"*) die "refusing to format the pool partition" ;; esac

mkfs.vfat -F 32 "$esp" >/dev/null
mkfs.ext4 -qF "$root"
udevadm settle
mkdir -p "$MNT"
mount "$root" "$MNT"
trap 'umount -R "$MNT" 2>/dev/null || true' EXIT
mkdir -p "$MNT/boot"
mount -o umask=0077 "$esp" "$MNT/boot"

for f in "${STATE[@]}" /etc/ssh/ssh_host_*; do cp -a --parents "$f" "$MNT"; done
ok "identity and accounts copied"

# Prefer the binary caches; read from the SSD's store only what they lack.
if [ -e "$SYSTEM_REF" ]; then
  system=$SYSTEM_REF
  nix --extra-experimental-features nix-command copy --no-check-sigs --to "$MNT" "$system"
else
  system=$(nix --extra-experimental-features 'nix-command flakes' build --refresh --no-link --print-out-paths \
    --store "$MNT" --extra-substituters 'auto?trusted=1&priority=100' "$SYSTEM_REF")
fi
nixos-install --root "$MNT" --system "$system" --no-root-passwd --no-channel-copy

[ -s "$MNT/boot/EFI/systemd/systemd-bootx64.efi" ] || die "no boot loader on $esp"
[ -s "$MNT/boot/EFI/BOOT/BOOTX64.EFI" ] || die "no fallback boot loader on $esp"
grep -rqs "init=$system/init" "$MNT/boot/loader/entries" || die "no boot entry for $system"
changed=$(awk -F: 'NR == FNR { if ($2 ~ /^[$]/) want[$1] = $2; next } { got[$1] = $2 }
  END { for (u in want) if (got[u] != want[u]) print u }' /etc/shadow "$MNT/etc/shadow")
[ -z "$changed" ] || echo "note: password not carried over for: $changed"
sync

for n in $(efibootmgr | awk -v l="$ENTRY" 'index($0, l) { print substr($1, 5, 4) }'); do
  efibootmgr --quiet --bootnum "$n" --delete-bootnum
done
efibootmgr --quiet --create-only --disk "$dev" --part "$(sysfs "$esp" partition)" \
  --label "$ENTRY" --loader '\EFI\systemd\systemd-bootx64.efi'
n=$(efibootmgr | awk -v l="$ENTRY" 'index($0, l) { print substr($1, 5, 4) }')
[ -n "$n" ] || die "the system is installed, but the firmware entry was not created"
order=$(efibootmgr | awk '/^BootOrder:/ { print $2 }' | tr , '\n' | grep -vx "$n" | paste -sd,)
efibootmgr --quiet --bootorder "$order,$n"
case "$(efibootmgr | awk '/^BootOrder:/ { print $2 }')" in
"${bootorder%%,*}"*) ok "normal boot stays first; rescue entry Boot$n is last" ;;
*) die "the boot order changed unexpectedly; check with efibootmgr" ;;
esac
echo "Done. The emergency system is installed on $dev. Do not reboot to test it."
