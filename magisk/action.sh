#!/system/bin/sh
# Magisk "Action": switch zram swap size WITHOUT keyboard input.
#   action.sh <0|1024|2048|3072|4096>   -> set that size exactly
#   action.sh (no args, e.g. Action button) -> cycle to the next size:
#                                             Off -> 1 -> 2 -> 3 -> 4 -> Off ...
MODDIR=${0%/*}
CFG="$MODDIR/size_mb"
cur=$(cat "$CFG" 2>/dev/null)
case "$cur" in ''|*[!0-9]*) cur=0 ;; esac

if [ -n "$1" ]; then
  size="$1"
else
  case "$cur" in
    0) size=1024 ;;
    1024) size=2048 ;;
    2048) size=3072 ;;
    3072) size=4096 ;;
    4096) size=0 ;;
    *) size=0 ;;
  esac
fi

sh "$MODDIR/zram.sh" "$size"

echo
echo "ZRAM 交换空间 (dagu)"
echo "  刚才 ${cur} MB  ->  现在 ${size} MB"
case "$size" in
  0) echo "  当前状态: 已关闭" ;;
  1024) echo "  当前状态: 1 GB" ;;
  2048) echo "  当前状态: 2 GB" ;;
  3072) echo "  当前状态: 3 GB" ;;
  4096) echo "  当前状态: 4 GB" ;;
esac
echo "  再点一次「操作」= 切到下一个大小（关闭→1→2→3→4 GB 循环）"
echo "  直接指定: su -c 'sh $MODDIR/action.sh 2048'   (0=关)"
echo
grep -E "SwapTotal|SwapFree" /proc/meminfo 2>/dev/null
