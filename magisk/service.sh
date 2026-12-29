#!/system/bin/sh
# Magisk late_start service: apply saved zram size after boot completes.
MODDIR=${0%/*}
# Wait for boot_completed (+ a moment) so the ROM's own boot_completed writes
# (swappiness / old fixed disksize) are done before we configure zram.
i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 120 ]; do
  sleep 1
  i=$((i + 1))
done
sleep 3
sh "$MODDIR/zram.sh"
