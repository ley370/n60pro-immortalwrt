#!/bin/sh
# OpenClash log rotation (2026-12-12, verified live): archive to extroot
# before the watchdog truncates at log_size, keep tail for LuCI viewing.
# extroot guard: without USB extroot /overlay is the 58 MB internal flash;
# archiving there could fill it, so do nothing until extroot is mounted.
OVERLAY_KB=$(df -k /overlay 2>/dev/null | awk 'NR==2{print $2}')
[ -n "$OVERLAY_KB" ] && [ "$OVERLAY_KB" -gt 1048576 ] || exit 0
umask 077
LOG=/tmp/openclash.log
DIR=/overlay/openclash-logs
LIMIT_KB=1024
KEEP_LINES=1000
CAP_KB=2097152
mkdir -p "$DIR"
[ -f "$LOG" ] || exit 0
SIZE_KB=$(($(wc -c < "$LOG") / 1024))
if [ "$FORCE" = "1" ] || [ "$SIZE_KB" -gt "$LIMIT_KB" ]; then
  ARCHIVE="$DIR/openclash-$(date +%Y%m%d).log"
  echo "===== rotate $(date '+%F %T') size=${SIZE_KB}KB =====" >> "$ARCHIVE"
  cat "$LOG" >> "$ARCHIVE"
  tail -n "$KEEP_LINES" "$LOG" > /tmp/openclash.log.tail
  cat /tmp/openclash.log.tail > "$LOG"
  rm -f /tmp/openclash.log.tail
fi
find "$DIR" -name 'openclash-*.log*' -mtime +14 -delete 2>/dev/null
TODAY="$DIR/openclash-$(date +%Y%m%d).log"
while [ "$(du -sk "$DIR" | awk '{print $1}')" -gt "$CAP_KB" ]; do
  OLDEST=$(ls -tr "$DIR"/openclash-*.log* 2>/dev/null | head -1)
  [ -z "$OLDEST" ] && break
  [ "$OLDEST" = "$TODAY" ] && break
  rm -f "$OLDEST"
done
for f in "$DIR"/openclash-*.log; do
  [ -f "$f" ] || continue
  [ "$(basename "$f")" = "openclash-$(date +%Y%m%d).log" ] && continue
  gzip -f "$f" 2>/dev/null
done
