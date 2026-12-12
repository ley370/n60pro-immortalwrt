#!/bin/sh
# System log persistence + rotation (2026-12-12, verified live).
# log_file is enabled only once extroot is present, so a fresh flash
# without USB never writes logs to the 58 MB internal overlay.
# extroot guard: without USB extroot /overlay is the 58 MB internal flash;
# archiving there could fill it, so do nothing until extroot is mounted.
OVERLAY_KB=$(df -k /overlay 2>/dev/null | awk 'NR==2{print $2}')
[ -n "$OVERLAY_KB" ] && [ "$OVERLAY_KB" -gt 1048576 ] || exit 0
umask 077
LOG=/overlay/system-logs/system.log
DIR=/overlay/system-logs
LIMIT_KB=2048
KEEP_LINES=2000
CAP_KB=524288
mkdir -p "$DIR"
if [ "$(uci -q get system.@system[0].log_file)" != "$LOG" ]; then
  uci -q set system.@system[0].log_file="$LOG"
  uci -q commit system
  /etc/init.d/log restart
fi
[ -f "$LOG" ] || exit 0
SIZE_KB=$(($(wc -c < "$LOG") / 1024))
if [ "$FORCE" = "1" ] || [ "$SIZE_KB" -gt "$LIMIT_KB" ]; then
  ARCHIVE="$DIR/system-$(date +%Y%m%d).log"
  echo "===== rotate $(date '+%F %T') size=${SIZE_KB}KB =====" >> "$ARCHIVE"
  cat "$LOG" >> "$ARCHIVE"
  tail -n "$KEEP_LINES" "$LOG" > /tmp/system.log.tail
  cat /tmp/system.log.tail > "$LOG"
  rm -f /tmp/system.log.tail
fi
find "$DIR" -name 'system-2*.log*' -mtime +30 -delete 2>/dev/null
TODAY="$DIR/system-$(date +%Y%m%d).log"
while [ "$(du -ck "$DIR"/system-2*.log* 2>/dev/null | tail -1 | awk '{print $1}')" -gt "$CAP_KB" ]; do
  OLDEST=$(ls -tr "$DIR"/system-2*.log* 2>/dev/null | head -1)
  [ -z "$OLDEST" ] && break
  [ "$OLDEST" = "$TODAY" ] && break
  rm -f "$OLDEST"
done
# compress previous days (USB lifespan, ~10:1 on text logs)
for f in "$DIR"/system-2*.log; do
  [ -f "$f" ] || continue
  [ "$(basename "$f")" = "system-$(date +%Y%m%d).log" ] && continue
  gzip -f "$f" 2>/dev/null
done
