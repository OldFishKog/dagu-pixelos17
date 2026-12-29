#!/usr/bin/env bash
# 设备进系统/调试 adbd 后一键抓取诊断日志
set -u
OUT=/tmp/pixelos-logs-$(date '+%H%M%S')
mkdir -p "$OUT"
D="$OUT"
echo "== adb devices =="; adb devices
adb logcat -b all -d > "$D/logcat_all.txt" 2>&1
adb shell 'dmesg' > "$D/dmesg.txt" 2>&1
adb shell 'getprop' > "$D/getprop.txt" 2>&1
adb shell 'ls -la /data /data/.fscrypt 2>&1; echo ---; ls -la /data/misc/vold 2>&1' > "$D/data_ls.txt" 2>&1
adb shell 'cat /proc/mounts' > "$D/mounts.txt" 2>&1
adb shell 'ls -la /metadata 2>&1; cat /metadata/bootstat/persist.sys.boot.reason 2>&1' > "$D/metadata.txt" 2>&1
adb shell 'ls -la /sys/fs/pstore 2>&1; cat /sys/fs/pstore/* 2>&1 | head -100' > "$D/pstore.txt" 2>&1
echo "logs in $D"; ls -la "$D"
