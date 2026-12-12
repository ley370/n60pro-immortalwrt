#!/bin/sh
# Kernel log archive (2026-12-12, verified live): no klogd in this
# firmware, so snapshot dmesg incrementally by boot_id + line count.
# Known limit: a kernel flood that wraps the ring between runs can
# lose lines; normal operation is quiet after boot.
# extroot guard: without USB extroot /overlay is the 58 MB internal flash;
# archiving there could fill it, so do nothing until extroot is mounted.
OVERLAY_KB=$(df -k /overlay 2>/dev/null | awk 'NR==2{print $2}')
[ -n "$OVERLAY_KB" ] && [ "$OVERLAY_KB" -gt 1048576 ] || exit 0
umask 077
DIR=/overlay/system-logs
STATE="$DIR/.dmesg_state"
CAP_KB=524288
mkdir -p "$DIR"
BOOT_ID=$(cat /proc/sys/kernel/random/boot_id)
CUR=$(dmesg | wc -l)
PREV_BOOT=""
PREV=0
[ -f "$STATE" ] && read PREV_BOOT PREV < "$STATE"
ARCHIVE="$DIR/kern-$(date +%Y%m%d).log"
if [ "$BOOT_ID" != "$PREV_BOOT" ]; then
  echo "===== new boot $(date '+%F %T') boot_id=$BOOT_ID =====" >> "$ARCHIVE"
  dmesg >> "$ARCHIVE"
elif [ "$CUR" -gt "$PREV" ]; then
  dmesg | tail -n +$((PREV + 1)) >> "$ARCHIVE"
elif [ "$CUR" -lt "$PREV" ]; then
  echo "===== ring wrapped $(date '+%F %T') =====" >> "$ARCHIVE"
  dmesg >> "$ARCHIVE"
fi
echo "$BOOT_ID $CUR" > "$STATE"
find "$DIR" -name 'kern-2*.log*' -mtime +30 -delete 2>/dev/null
while [ "$(du -ck "$DIR"/kern-*.log* 2>/dev/null | tail -1 | awk '{print $1}')" -gt "$CAP_KB" ]; do
  OLDEST=$(ls -tr "$DIR"/kern-*.log* 2>/dev/null | head -1)
  [ -z "$OLDEST" ] && break
  [ "$OLDEST" = "$ARCHIVE" ] && break
  rm -f "$OLDEST"
done
# compress previous days (USB lifespan, ~10:1 on text logs)
for f in "$DIR"/kern-2*.log; do
  [ -f "$f" ] || continue
  [ "$(basename "$f")" = "kern-$(date +%Y%m%d).log" ] && continue
  gzip -f "$f" 2>/dev/null
done
