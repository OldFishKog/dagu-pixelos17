#!/system/bin/sh
# Disable zram swap when the module is removed.
swapoff /dev/block/zram0 2>/dev/null
echo 1 > /sys/block/zram0/reset 2>/dev/null
