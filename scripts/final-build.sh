#!/usr/bin/env bash
# 最终构建：确认源码树只含最终修复（无调试 hack），执行 bacon 完整构建并把产物同步到交付目录。
set -u
cd /mnt/pixelOS

echo "== 确认源码树改动（应只剩修复/适配）=="
for d in system/core packages/modules/adb system/sepolicy \
         packages/modules/Connectivity frameworks/av \
         device/xiaomi/sm8250-common; do
  out=$(git -C "$d" status --short 2>/dev/null)
  [ -n "$out" ] && { echo "--- $d"; echo "$out"; }
done

echo "== 开始 bacon 构建（日志 build.log）=="
bash /mnt/pixelOS/build-pixelos.sh bacon || exit 1

S=/home/oldfish/Projects/pixelos-out/target/product/dagu
D=/home/oldfish/Projects/pixelos-out/dagu-pixelos17-20261228
echo "== 同步产物到交付目录 =="
cp -fv "$S/boot.img" "$S/dtbo.img" "$S/vendor_boot.img" "$S/vbmeta.img" "$S/vbmeta_system.img" \
       "$S/system.img" "$S/super.img" "$D/" 2>/dev/null
cp -fv "$S"/PixelOS-*.zip "$D/" 2>/dev/null
echo "== 完成 =="
ls -l "$D"/*.img "$D"/PixelOS-*.zip 2>/dev/null
