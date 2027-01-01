#!/usr/bin/env bash
# PixelOS 17 QPR2 (custom_dagu) 构建脚本
# 用法: ./build-pixelos.sh            # 编译 bacon（完整 OTA 包），日志 /mnt/pixelOS/build.log
#       ./build-pixelos.sh bootimage  # 只编指定目标
#       tail -f /mnt/pixelOS/build.log  # 看进度
set -u
ROOT=/mnt/pixelOS
LOG=$ROOT/build.log
JOBS=${JOBS:-8}
TARGET=${1:-bacon}
export PATH="$HOME/.local/bin:$PATH"
cd "$ROOT" || exit 1
{
  echo "==== PixelOS build start $(date) target=$TARGET jobs=$JOBS ===="
  source build/envsetup.sh
  breakfast dagu
  echo "==== env: TARGET_PRODUCT=$TARGET_PRODUCT VARIANT=$TARGET_BUILD_VARIANT OUT_DIR=$OUT_DIR ===="
  GOMEMLIMIT=8GiB GOGC=100 make "$TARGET" -j"$JOBS"
  rc=$?
  echo "==== PixelOS build end $(date) rc=$rc ===="
  exit $rc
} >> "$LOG" 2>&1
