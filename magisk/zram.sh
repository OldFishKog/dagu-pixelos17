#!/system/bin/sh
# zram.sh - apply zram swap size (root; called by service.sh / action.sh)
#   usage: zram.sh [size_mb]     (no arg = use saved config in size_mb file)
#   0 = disabled, N = N MB (1..8192)
MODDIR=${0%/*}
CFG="$MODDIR/size_mb"
ZRAM=/dev/block/zram0
SYS=/sys/block/zram0

size="$1"
[ -z "$size" ] && size=$(cat "$CFG" 2>/dev/null)
[ -z "$size" ] && size=0
case "$size" in ''|*[!0-9]*) size=0 ;; esac
[ "$size" -gt 8192 ] && size=8192
echo "$size" > "$CFG" 2>/dev/null

# tear down whatever is there (ignore errors: no swap / not formatted)
swapoff "$ZRAM" 2>/dev/null
echo 1 > "$SYS/reset" 2>/dev/null

if [ "$size" -le 0 ]; then
  echo "zram: 已关闭 (0 MB)"
  exit 0
fi

echo lz4 > "$SYS/comp_algorithm" 2>/dev/null
echo 8   > "$SYS/max_comp_streams" 2>/dev/null
# NOTE: Android's /system/bin/sh (mksh) arithmetic is 32-bit; 2048*1024*1024 overflows.
# Use awk (double math) to compute the byte count.
bytes=$(awk "BEGIN{printf \"%.0f\", $size*1048576}")
echo "$bytes" > "$SYS/disksize" 2>/dev/null || { echo "zram: 设置 disksize 失败"; exit 1; }
mkswap "$ZRAM" >/dev/null 2>&1 || { echo "zram: mkswap 失败"; exit 1; }
swapon "$ZRAM" 2>/dev/null || { echo "zram: swapon 失败"; exit 1; }
echo 100 > /proc/sys/vm/swappiness 2>/dev/null
echo "zram: 已启用 ${size} MB"
