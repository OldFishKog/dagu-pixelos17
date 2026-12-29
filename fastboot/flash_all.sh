#!/usr/bin/env bash
# ============================================================
#  Xiaomi Pad 5 Pro 12.4 (dagu) — PixelOS 17 QPR2 线刷脚本 (fastboot)
#
#  用法:
#    bash flash_all.sh          # 刷入系统镜像（保留用户数据）
#    bash flash_all.sh --wipe   # 刷入并**重新格式化** userdata（首次安装/换 ROM 必须）
#  依赖: Android platform-tools (adb / fastboot) 已加入 PATH
#  注意: 需要已解锁 bootloader；本包按 slot a 制作（设备当前即 slot a）
#
#  ★ 重要：本 ROM 的 FBE 依赖 /data 的 f2fs 带有 encrypt 特性。
#    换 ROM / 首次安装请务必加 --wipe（会执行 fastboot format userdata，
#    使用 make_f2fs -g android 生成带 encrypt 特性的 f2fs）。否则可能
#    出现 enablefilecrypto_failed → 重启到 recovery 循环。
# ============================================================
set -u
cd "$(dirname "$0")" || exit 1

WIPE=0
for a in "$@"; do
  case "$a" in
    --wipe) WIPE=1 ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    *) echo "未知参数: $a（可用: --wipe, --help）"; exit 1 ;;
  esac
done

IMG="images"
IMAGES="boot.img dtbo.img vendor_boot.img vbmeta.img vbmeta_system.img system.img system_ext.img product.img vendor.img odm.img"
for f in $IMAGES; do
  if [ ! -f "$IMG/$f" ]; then
    echo "!! 缺少镜像文件: $IMG/$f"
    exit 1
  fi
done

command -v fastboot >/dev/null 2>&1 || { echo "!! 找不到 fastboot，请安装 Android platform-tools 并加入 PATH"; exit 1; }

step() { echo; echo "==== $* ===="; }
run() {
  echo "+ $*"
  "$@" || { echo "!! 命令失败: $*"; exit 1; }
}
# 第二列是 fastboot / fastbootd；本机 fastbootd 下 getvar 可能卡住，故不用 getvar 判断
fb_stage() {
  timeout 8 fastboot devices 2>/dev/null | awk '{print $2}' | head -1
}
wait_stage() { # $1=fastboot|fastbootd  $2=次数(每次2秒)
  local want="$1" n="${2:-40}" i st
  for i in $(seq 1 "$n"); do
    st=$(fb_stage)
    [ "$st" = "$want" ] && return 0
    sleep 2
  done
  return 1
}

# --- 0. 状态检查 -------------------------------------------------
step "检查设备"
if command -v adb >/dev/null 2>&1 && adb devices 2>/dev/null | grep -qE '^[^[:space:]]+[[:space:]]+device$'; then
  echo ">> 检测到系统内的设备，重启到 bootloader..."
  adb reboot bootloader
  sleep 8
fi

echo ">> 等待 fastboot 设备..."
if ! wait_stage fastboot 30; then
  echo "!! 未检测到 fastboot 设备。请确认设备已进入 bootloader（长按电源 10-12 秒 → 黑屏后按住 音量下+电源），并检查 USB 驱动/线缆"
  exit 1
fi

# 如果已经在 fastbootd（用户空间）里，先回到 bootloader 再按顺序刷
if [ "$(fb_stage)" = "fastbootd" ]; then
  echo ">> 当前在 fastbootd，先重启回 bootloader..."
  fastboot reboot bootloader
  sleep 8
  wait_stage fastboot 20 || true
fi

SLOT=$(fastboot getvar current-slot 2>&1 | awk -F': ' '/current-slot/{print $2; exit}' | tr -d '\r')
echo ">> 当前 slot: ${SLOT:-unknown}"
echo ">> 切换 / 清除 slot-unbootable（--set-active=a）..."
fastboot --set-active=a >/dev/null 2>&1 || fastboot set_active a >/dev/null 2>&1 || true

# --- 1. bootloader 分区（slot a）---------------------------------
step "刷入 bootloader 分区 (boot / dtbo / vendor_boot / vbmeta)"
for p in boot dtbo vendor_boot vbmeta vbmeta_system; do
  run fastboot flash "${p}_a" "$IMG/${p}.img"
done

# --- 2. fastbootd 逻辑分区（slot a）-------------------------------
step "进入 fastbootd 刷入逻辑分区 (system / system_ext / product / vendor / odm)"
echo "+ fastboot reboot fastboot"
fastboot reboot fastboot || { echo "!! 进入 fastbootd 失败"; exit 1; }
sleep 6
if ! wait_stage fastbootd 40; then
  echo "!! 未进入 fastbootd。可在系统内执行 adb reboot fastboot 后重试"
  exit 1
fi

for p in system system_ext product vendor odm; do
  run fastboot flash "${p}_a" "$IMG/${p}.img"
done

# --- 3. 可选：重新格式化用户数据（★ 首次安装/换 ROM 必须）----------
if [ "$WIPE" = "1" ]; then
  step "重新格式化用户数据 (format userdata；带 f2fs encrypt 特性)"
  echo "+ fastboot format userdata"
  if ! fastboot format userdata; then
    echo "   format userdata 失败，尝试 erase userdata（下次开机由系统用 make_f2fs -g android 格式化）..."
    fastboot erase userdata || { echo "!! 清空 userdata 失败"; exit 1; }
    fastboot erase metadata || true
  fi
  # metadata 一般不强制清；若想彻底重置可手动 fastboot erase metadata
fi

# --- 4. 重启 -------------------------------------------------------
step "完成，重启设备"
fastboot reboot || true
echo
echo "刷写完成。首次开机约 40–90 秒（boot animation → PixelOS Setup Wizard）。"
echo "如需 adb：在设备上点『允许 USB 调试』。"
echo "若卡在开机动画/进 recovery：确认 userdata 已用 --wipe 重新格式化（fastboot format userdata）。"
