#!/usr/bin/env bash
# 在已同步的 PixelOS 17 QPR2 源码树上应用 dagu 移植补丁（可重复运行，已应用的会跳过）
# 用法: ./scripts/apply-patches.sh [/path/to/pixelos-tree]   （默认 /mnt/pixelOS）
#
# 说明：
#   - device/xiaomi/dagu、device/xiaomi/sm8250-common、kernel/xiaomi/sm8250 的改动已在 OldFishKog 仓库里
#     （由 local_manifests/dagu.xml 拉取），因此 patches/ 里的 20/21/22 以及 32/33 的设备树部分不再应用。
#   - PenSoc 可直接 git clone OldFishKog/PenSoc 到 packages/apps/PenSoc，或应用 37。
#   - 38 可选（移除 hardware/xiaomi 的红外 RemoteButtons app；dagu 无红外）。
set -u
ROOT=${1:-/mnt/pixelOS}
HERE=$(cd "$(dirname "$0")" && pwd)
P="$HERE/../patches"
[ -d "$ROOT/frameworks/base" ] || { echo "错误: $ROOT 不像已同步的源码树"; exit 1; }

applied=0; skipped=0; failed=0
apply() { # apply <repo-rel> <patch-name> [extra git-apply args...]
  local repo_rel="$1"; local repo="$ROOT/$1"; local name="$2"; shift 2
  local patch="$P/$name"
  [ -f "$patch" ] || { echo "  [缺补丁] $name"; failed=$((failed+1)); return; }
  if ( cd "$repo" && git apply --reverse --check "$@" "$patch" >/dev/null 2>&1 ); then
    echo "  [已应用] $name  @ $repo_rel"; skipped=$((skipped+1))
  elif ( cd "$repo" && git apply --check "$@" "$patch" >/dev/null 2>&1 ); then
    ( cd "$repo" && git apply "$@" "$patch" ) && { echo "  [应用]   $name  @ $repo_rel"; applied=$((applied+1)); }
  elif [ "$name" = "32-zram-swap-settings.diff" ] && grep -q 'name="zram_category_title"' "$repo/res/values/strings.xml" 2>/dev/null; then
    # 32 之后 Settings 又加了 34/36 的字符串，反向检查上下文已变化；按内容判定已应用
    echo "  [已应用] $name  @ $repo_rel（上下文变化，按内容判定）"; skipped=$((skipped+1))
  else
    echo "  [失败]   $name  @ $repo_rel  （可能需要手工检查/顺序）"; failed=$((failed+1))
  fi
}

echo "== 应用补丁到 $ROOT =="
apply packages/modules/Connectivity 10-fix-netbpfload-kernel-version.diff
apply packages/modules/Connectivity 11-fix-bpfhandler-old-kernel.diff
apply frameworks/av 12-fix-cameraservice-freeze-notification.diff
apply frameworks/base 30-frameworks-base-keyboard-cover.diff
apply frameworks/base 31-desktop-mode-dev-option.diff --include='core/*'
apply frameworks/base 35-frameworks-base-stylus-battery.diff
apply packages/apps/Settings 31-desktop-mode-dev-option.diff --include='src/*'
apply packages/apps/Settings 32-zram-swap-settings.diff --include='res/*' --include='src/*'
apply packages/apps/Settings 34-settings-disable-user-apps.diff
apply packages/apps/Settings 36-settings-stylus-entry.diff
apply . 37-pensoc-app.diff --include='packages/apps/PenSoc/*'
apply hardware/xiaomi 38-hardware-xiaomi-remove-RemoteButtons.diff

echo "== 完成: 应用 $applied 个, 已应用 $skipped 个, 失败 $failed 个 =="
[ "$failed" = 0 ]
