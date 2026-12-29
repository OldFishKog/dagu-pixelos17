#!/usr/bin/env bash
# 最终刷机（设备在 bootloader/fastboot 中执行）：
#  - 清除 slot-unbootable，刷 boot chain / vbmeta / system(super)
#  - **必须**用 `fastboot format userdata` 重新格式化 /data
#    （host fastboot 用 `make_f2fs -g android`，带 f2fs encrypt 特性；否则 FBE 会 enablefilecrypto_failed）
set -u
S=/home/oldfish/Projects/pixelos-out/target/product/dagu
cd "$S" || exit 1

echo "== 设备 =="; timeout 8 fastboot devices
echo "== bootloader: slot + boot chain =="
fastboot --set-active=a
fastboot flash boot_a boot.img
fastboot flash dtbo_a dtbo.img
fastboot flash vendor_boot_a vendor_boot.img
fastboot flash vbmeta_a vbmeta.img
fastboot flash vbmeta_system_a vbmeta_system.img

echo "== 进入 fastbootd =="
fastboot reboot fastboot
for i in $(seq 1 30); do
  L=$(timeout 6 fastboot devices 2>/dev/null | awk '{print $2}')
  [ "$L" = "fastbootd" ] && break
  sleep 2
done
timeout 6 fastboot devices

echo "== fastbootd: system + 重新格式化 userdata（关键！）=="
if [ -f super.img ]; then
  fastboot flash super super.img
else
  fastboot flash system_a system.img
fi
fastboot format userdata || { echo "ERROR: format userdata 失败，请检查 fastboot 工具"; exit 1; }
# metadata 会被自动重建；如确需清理可手动 fastboot erase metadata
# fastboot erase metadata
fastboot reboot
echo "== 已重启；首次启动会进 Setup Wizard；adb 需在设备上点『允许 USB 调试』=="
