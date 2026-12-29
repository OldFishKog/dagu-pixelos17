#!/system/bin/sh
# Magisk "Action": choose zram swap size.
#   - with arg:  action.sh <0|1024|2048|3072|4096>
#   - interactive (tty): menu
#   - otherwise: cycle through Off -> 1 -> 2 -> 3 -> 4 GB
MODDIR=${0%/*}
CFG="$MODDIR/size_mb"
cur=$(cat "$CFG" 2>/dev/null)
[ -z "$cur" ] && cur=0

if [ -n "$1" ]; then
  sh "$MODDIR/zram.sh" "$1"
  exit $?
fi

if [ -t 0 ]; then
  echo "=============================="
  echo "  ZRAM 交换空间 (dagu)"
  echo "=============================="
  echo "  当前: ${cur} MB"
  echo "   1) 关闭 (0)"
  echo "   2) 1 GB"
  echo "   3) 2 GB"
  echo "   4) 3 GB"
  echo "   5) 4 GB"
  echo "   0) 退出"
  printf "请选择 [0-5]: "
  read -r c
  case "$c" in
    1) size=0 ;;
    2) size=1024 ;;
    3) size=2048 ;;
    4) size=3072 ;;
    5) size=4096 ;;
    *) echo "已取消"; exit 0 ;;
  esac
  sh "$MODDIR/zram.sh" "$size"
else
  # Non-interactive (no tty): cycle to the next size option.
  case "$cur" in
    0) size=1024 ;;
    1024) size=2048 ;;
    2048) size=3072 ;;
    3072) size=4096 ;;
    *) size=0 ;;
  esac
  echo "(非交互模式：循环切换，当前 ${cur} MB -> ${size} MB)"
  echo "提示：可用 su -c 'sh $MODDIR/action.sh 2048' 直接指定大小"
  sh "$MODDIR/zram.sh" "$size"
fi
echo
echo "---- 当前 swap 状态 ----"
grep -E "SwapTotal|SwapFree" /proc/meminfo 2>/dev/null
