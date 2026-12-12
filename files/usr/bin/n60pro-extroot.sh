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
#   4. If /mnt/sda1 holds a previous overlay copy, clear it first - a stale
#      copy from a previous flash (e.g. PassWall2 config on a freshly flashed
#      OpenClash build) must NOT survive, or its leftover config files would
#      pollute the new overlay. A copy is recognised in BOTH layouts: plain
#      (etc/config/network at the stick root) and overlay-volume
#      (upper/etc/config/network - the real layout: /overlay on the router
#      is the volume root with upper/ + work/ + .fs_state, verified live
#      2026-12-09). A fresh ext4 stick only has lost+found, which does NOT
#      count as "not empty". If /mnt/sda1 holds anything else (photos,
#      documents, ...), refuse and tell the user to empty the disk manually
#      - this script never deletes unrelated data.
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

# Target content policy (see header step 4). The overlay copy is recognised
# in both layouts: plain etc/config/network, or the real volume layout
# upper/etc/config/network. lost+found (present on every fresh ext4 stick)
# does not count as content.
if [ -f "$MOUNT/etc/config/network" ] || [ -f "$MOUNT/upper/etc/config/network" ]; then
  log "$MOUNT holds a previous overlay copy - clearing it before re-copying"
  # Remove contents only, keep the mountpoint itself. -mindepth 1 + -delete
  # is safer than rm -rf $MOUNT/* (no glob, no following symlinks out).
  find "$MOUNT" -mindepth 1 -delete || die "cannot clear $MOUNT"
elif [ -n "$(find "$MOUNT" -mindepth 1 ! -name 'lost+found' -print -quit 2>/dev/null)" ]; then
  die "$MOUNT is not empty and does not look like an overlay copy - empty it manually, then run again"
fi

log "copying $TARGET (${SRC_KB}K) to $DEV ..."
tar -C "$TARGET" -cf - . | tar -C "$MOUNT" -xf - || die "copy failed - fstab NOT changed, reboot NOT done"
sync

# Verify the copy. The key file sits at upper/etc/config/network in the
# volume layout (plain layout: etc/config/network) - accept either.
[ -f "$MOUNT/etc/config/network" ] || [ -f "$MOUNT/upper/etc/config/network" ] || die "copy verification failed: $MOUNT/etc/config/network (or upper/etc/config/network) missing"
DST_KB="$(du -sk "$MOUNT" | cut -f1)"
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

log "done - rebooting in 3 seconds; after reboot run: df -h /overlay (expect $DEV, ~54 GiB on a 64 GB stick)"
sleep 3
reboot
