#!/bin/sh
# n60pro-extroot.sh - one-click USB extroot for Netcore N60 Pro
# Usage (router):  /usr/bin/n60pro-extroot.sh
#   or via LuCI: System > Custom Commands > "U盘扩容 /overlay (extroot)" > Run
#   or via ttyd/SSH: sh /usr/bin/n60pro-extroot.sh
#
# What it does, in order:
#   1. Guard: /dev/sda1 must exist and be ext4 (NTFS/exFAT/FAT32 will NOT work
#      as /overlay - format it to ext4 first, e.g. mkfs.ext4 /dev/sda1).
#   2. Guard: if /overlay is already /dev/sda1, exit 0 - nothing to do.
#   3. Mount /dev/sda1 at /mnt/sda1 (if not already mounted there - checked
#      via /proc/mounts, NOT the mountpoint command: this firmware has no
#      mountpoint applet (busybox did not build it in), so mountpoint -q
#      always fails and the script would try to mount an already-mounted
#      disk and die with "Resource busy" (run #4, 2026-12-09).
#   4. If /mnt/sda1 holds a previous overlay copy, archive it first
#      (2026-12-14 safety rework: the old version cleared the WHOLE stick,
#      including swapfile and log archives). Only upper/ + work/ (or the
#      plain-layout top-level entries) are moved aside to
#      upper-old-<date-time>/; swapfile, openclash-logs, system-logs and
#      lost+found are preserved in place. A stale copy must not survive AS
#      the live overlay, but it is kept as an archive, never deleted. A
#      fresh ext4 stick only has lost+found (+ preserved files), which
#      does NOT count as "not empty". Anything else unknown (photos,
#      documents, ...) -> refuse; this script never deletes unrelated data.
#   5. Copy the current /overlay onto the USB stick (tar, preserving perms).
#   6. Verify the copy (key files present + size within 5% of the source).
#   7. Add the fstab mount entry /dev/sda1 -> /overlay (ext4, enabled),
#      unless it is already there; first disable any old fstab entry that
#      mounts the same device elsewhere (e.g. /mnt/sda1, preserved from the
#      previous build by keep-settings) - otherwise it wins the race on
#      reboot and the /overlay mount silently never happens.
#   8. Reboot. After reboot, `df -h` must show /overlay on /dev/sda1
#      (about 54 GiB free on a 64 GB stick); only then is extroot live.
#
# What it does NOT do (by design, see router-n60 memory 2026-12-09):
#   - It is NOT automatic on boot. An empty stick mounted as /overlay on
#     first boot would boot with an empty config and lose all settings, so
#     the copy step can never be skipped. This script is the one click that
#     does copy + fstab + reboot together; the user still has to run it once
#     after each no-keep-settings flash (the fstab entry is lost on reflash,
#     the data on the stick survives).
#   - It never unplugs / removes the stick: after extroot, do NOT remove the
#     USB stick while the router is running; removal falls back to the
#     internal 57 MiB overlay.
#
# Env overrides (only used by the sandbox test harness, not on the router):
#   N60PRO_EXTROOT_DEV, N60PRO_EXTROOT_TARGET, N60PRO_EXTROOT_MOUNT
set -eu

DEV="${N60PRO_EXTROOT_DEV:-/dev/sda1}"
TARGET="${N60PRO_EXTROOT_TARGET:-/overlay}"
MOUNT="${N60PRO_EXTROOT_MOUNT:-/mnt/sda1}"

log() { logger -t n60pro-extroot "$1"; echo "$1"; }
die() { log "ERROR: $1"; exit 1; }

[ "$(id -u)" = "0" ] || die "must run as root"
[ -b "$DEV" ] || [ -n "${N60PRO_EXTROOT_TEST:-}" ] || die "$DEV not found - plug in the USB stick first"
[ -d "$TARGET" ] || die "$TARGET not found"

# Already extroot? df output for /overlay shows the device in column 1.
if df "$TARGET" 2>/dev/null | awk 'NR==2 {print $1}' | grep -qx "$DEV"; then
  log "already extroot: $TARGET is on $DEV, nothing to do"
  df -h "$TARGET"
  exit 0
fi

# Filesystem must be ext4. blkid is provided by blkid / util-linux on the
# router image (block-mount pulls it in); fall back to /proc/mounts + lsblk
# style check via blkid only - if blkid is missing, refuse rather than guess.
FSTYPE="$(blkid -s TYPE -o value "$DEV" 2>/dev/null || true)"
[ "$FSTYPE" = "ext4" ] || die "$DEV is '$FSTYPE', not ext4 - format it first: mkfs.ext4 $DEV (all data on the stick will be lost)"

# Mount the stick if needed. Do NOT use `mountpoint -q`: this firmware has
# no mountpoint applet (verified in run #4 rootfs, 2026-12-09), so it always
# fails and the script would try to re-mount an already-mounted disk and
# die with "Resource busy". /proc/mounts exists on every OpenWrt.
if ! grep -qs "[[:space:]]$MOUNT[[:space:]]" /proc/mounts; then
  mkdir -p "$MOUNT"
  mount -t ext4 "$DEV" "$MOUNT" || die "cannot mount $DEV on $MOUNT"
fi
# Confirm the mount we see really is this device.
MOUNT_DEV="$(df "$MOUNT" 2>/dev/null | awk 'NR==2 {print $1}')"
[ "$MOUNT_DEV" = "$DEV" ] || die "$MOUNT is on $MOUNT_DEV, not $DEV - refusing to touch it"

# Space check: USB free must hold the whole overlay plus 10% headroom.
SRC_KB="$(du -sk "$TARGET" | cut -f1)"
FREE_KB="$(df -k "$MOUNT" 2>/dev/null | awk 'NR==2 {print $4}')"
NEED_KB=$(( SRC_KB + SRC_KB / 10 + 1024 ))
[ "$FREE_KB" -ge "$NEED_KB" ] || die "not enough space on $DEV (free ${FREE_KB}K, need ${NEED_KB}K for ${SRC_KB}K overlay)"

# Target content policy (see header step 4, 2026-12-14 rework).
# Preserved in place, never moved or deleted:
PRESERVE='lost+found swapfile openclash-logs system-logs'
is_preserved() {
  case " $PRESERVE " in *" $1 "*) return 0 ;; *) return 1 ;; esac
}
if [ -f "$MOUNT/etc/config/network" ] || [ -f "$MOUNT/upper/etc/config/network" ]; then
  STAMP="$(date +%Y%m%d-%H%M%S)"
  ARCHIVE="$MOUNT/upper-old-$STAMP"
  [ -e "$ARCHIVE" ] && ARCHIVE="$ARCHIVE-$$"
  mkdir -p "$ARCHIVE" || die "cannot create archive dir $ARCHIVE"
  log "$MOUNT holds a previous overlay copy - archiving upper/work to $ARCHIVE (swapfile/logs preserved)"
  for entry in "$MOUNT"/* "$MOUNT"/.[!.]*; do
    [ -e "$entry" ] || continue
    name="${entry##*/}"
    is_preserved "$name" && continue
    [ "$entry" = "$ARCHIVE" ] && continue
    mv "$entry" "$ARCHIVE/" || die "cannot archive $entry"
  done
else
  UNKNOWN=""
  for entry in "$MOUNT"/* "$MOUNT"/.[!.]*; do
    [ -e "$entry" ] || continue
    name="${entry##*/}"
    is_preserved "$name" || UNKNOWN="$UNKNOWN $name"
  done
  [ -z "$UNKNOWN" ] || die "$MOUNT holds unknown content ($UNKNOWN ) and does not look like an overlay copy - empty it manually, then run again"
fi

log "copying $TARGET (${SRC_KB}K) to $DEV ..."
tar -C "$TARGET" -cf - . | tar -C "$MOUNT" -xf - || die "copy failed - fstab NOT changed, reboot NOT done"
sync

# Verify the copy. The key file sits at upper/etc/config/network in the
# volume layout (plain layout: etc/config/network) - accept either.
[ -f "$MOUNT/etc/config/network" ] || [ -f "$MOUNT/upper/etc/config/network" ] || die "copy verification failed: $MOUNT/etc/config/network (or upper/etc/config/network) missing"
# Size check counts only the copied overlay (upper+work), NOT preserved
# swapfile/logs or the upper-old-* archive (2026-12-14).
DST_KB=0
for _d in upper work; do
  if [ -d "$MOUNT/$_d" ]; then
    _k="$(du -sk "$MOUNT/$_d" | cut -f1)"; DST_KB=$(( DST_KB + _k ))
  fi
done
if [ "$DST_KB" -eq 0 ]; then
  DST_KB="$(du -sk "$MOUNT" | cut -f1)"
fi
# Allow 5% slack either way (du rounds directories differently).
LOW=$(( SRC_KB * 95 / 100 )); HIGH=$(( SRC_KB * 105 / 100 + 1024 ))
if [ "$DST_KB" -lt "$LOW" ] || [ "$DST_KB" -gt "$HIGH" ]; then
  die "copy verification failed: source ${SRC_KB}K, copy ${DST_KB}K (expected ${LOW}-${HIGH}K)"
fi
log "copy verified: ${SRC_KB}K -> ${DST_KB}K"

# BEGIN fstab-conflict-guard
# Conflict guard: keep-settings preserves the old build's fstab, which often
# mounts this same device at /mnt/sda1 (as storage). If that entry stays
# enabled it wins the race on reboot and the /overlay mount never happens.
# Disable (do not delete) any entry for this device with a different target.
for sec in $(uci -q show fstab 2>/dev/null | sed -n "s/^fstab\.@mount\[\([0-9]*\)\]\..*/\1/p" | sort -u); do
  sec_dev="$(uci -q get fstab.@mount[$sec].device 2>/dev/null || true)"
  sec_uuid="$(uci -q get fstab.@mount[$sec].uuid 2>/dev/null || true)"
  dev_uuid="$(blkid -s UUID -o value "$DEV" 2>/dev/null || true)"
  sec_tgt="$(uci -q get fstab.@mount[$sec].target 2>/dev/null || true)"
  if { [ "$sec_dev" = "$DEV" ] || { [ -n "$dev_uuid" ] && [ "$sec_uuid" = "$dev_uuid" ]; }; } && [ "$sec_tgt" != "$TARGET" ]; then
    uci -q set fstab.@mount[$sec].enabled='0'
    log "disabled conflicting fstab mount: $sec_dev -> $sec_tgt (kept for /overlay)"
  fi
done
uci -q commit fstab 2>/dev/null || true
# END fstab-conflict-guard

# fstab entry, idempotent: only add if no /overlay mount exists yet.
if uci -q show fstab 2>/dev/null | grep -q "target='/overlay'"; then
  log "fstab already has an /overlay mount - leaving it alone"
else
  UUID="$(blkid -s UUID -o value "$DEV" 2>/dev/null || true)"
  [ -n "$UUID" ] || die "cannot read UUID of $DEV - fstab NOT changed"
  uci add fstab mount >/dev/null
  uci set fstab.@mount[-1].uuid="$UUID"
  uci set fstab.@mount[-1].target='/overlay'
  uci set fstab.@mount[-1].fstype='ext4'
  uci set fstab.@mount[-1].enabled='1'
  uci commit fstab
  log "fstab mount added: UUID=$UUID ($DEV) -> /overlay (ext4)"
fi
uci -q show fstab | grep -A4 "target='/overlay'" || true

if [ -n "${N60PRO_EXTROOT_TEST:-}" ]; then log "test mode: skipping reboot"; exit 0; fi
log "done - rebooting in 3 seconds; after reboot run: df -h /overlay (expect $DEV, ~54 GiB on a 64 GB stick)"
sleep 3
reboot
