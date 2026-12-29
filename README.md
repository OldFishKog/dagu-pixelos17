# Xiaomi Pad 5 Pro 12.4 (dagu) — PixelOS 17 QPR2 移植

[中文](#中文) | [English](#english)

本项目是 **小米平板 5 Pro 12.4（代号 `dagu`，SM8250 / 骁龙 870，国行 Wi-Fi）** 的 **PixelOS 17 QPR2（Android 17，2026Q4 / API 37.2）** 非官方移植。

重点记录了 **`enablefilecrypto_failed` 启动失败** 的完整诊断与修复：在 4.19 内核 + 旧 vendor 的硬件上，让 PixelOS 17 QPR2 跑通启动链（FBE → apex → BPF/netd → system_server → 桌面）。

> 状态（2026-12-29）：**已修复，可正常启动** — `sys.boot_completed=1`、主屏/锁屏正常、wifi 启用、FBE 挂载正常、无 crash。

## 根因速览（3 个）

| # | 现象 | 根因 | 修复 |
|---|---|---|---|
| 1 | 原始 `enablefilecrypto_failed`（init 重启到 recovery 循环） | `/data` 的 f2fs 文件系统**格式化时缺 `encrypt` 特性** → 内核 `f2fs_ioc_add_encryption_key()` 返回 `EOPNOTSUPP` → `installkey` 失败（FBE/keymaster 本身没问题） | **刷机时用 `fastboot format userdata`**（host fastboot 以 `make_f2fs -g android` 格式化，含 encrypt 特性）；见 [FLASH.md](FLASH.md) |
| 2 | netd 崩溃循环（zygote/netd 互踢） | 26Q4 tethering `BpfHandler` 强制要求 `prog_netd_sockops_prog`（仅内核 ≥5.15 定义，4.19 永远缺失）→ netd abort；`getsockoptTest` 在 4.19 也 abort；`NetBpfLoad` 对 4.19 直接拒绝（bpfloader-failed） | [patches/11](patches/11-fix-bpfhandler-old-kernel.diff)：sockops 可选、getsockoptTest 失败降级；[patches/10](patches/10-fix-netbpfload-kernel-version.diff)：内核版本拒绝改 warning |
| 3 | system_server 启动崩溃（BiometricService） | CameraService 注册 listener 调 Android 17 新 binder 特性 `addFrozenStateChangeCallback`（`FREEZE_NOTIFICATION`），4.19 binder 驱动不支持 → `ENOSYS` | [patches/12](patches/12-fix-cameraservice-freeze-notification.diff)：CameraService 容忍该失败（无 freeze awareness 继续） |

完整根因/证据/调试历程见 **[FBE-DEBUG-NOTES.md](FBE-DEBUG-NOTES.md)**，验证记录见 **[SUMMARY.md](SUMMARY.md)**。

## 仓库结构

| 仓库 | 分支 | 说明 |
|---|---|---|
| [android_device_xiaomi_dagu](https://github.com/OldFishKog/android_device_xiaomi_dagu) | `lineage-24.0` | 设备树（含 `custom_dagu` PixelOS product 适配） |
| [android_device_xiaomi_sm8250-common](https://github.com/OldFishKog/android_device_xiaomi_sm8250-common) | `dagu-24.0` | sm8250 公共设备树（含 PixelOS 适配 + raw-key FBE fstab） |
| [android_kernel_xiaomi_sm8250](https://github.com/OldFishKog/android_kernel_xiaomi_sm8250) | `dagu-24.0` | 内核 4.19.325（dagu 适配、键盘 CapsLock LED、音频等） |
| [dagu-pixelos17](https://github.com/OldFishKog/dagu-pixelos17)（本仓库） | `main` | 文档、local manifest、修复补丁、构建/刷机脚本 |

> `frameworks/base` 保持 PixelOS 上游，键盘盖/平板模式补丁作为 [patches/30](patches/30-frameworks-base-keyboard-cover.diff) 提供。
> 不包含任何 MIUI 专有二进制（vendor blob 请自行从 MIUI ROM 提取）。

## 功能状态

| 功能 | 状态 | 说明 |
|---|---|---|
| 启动 / 系统 | ✅ | `sys.boot_completed=1`，Setup Wizard → 主屏，无 crash |
| 显示 / 触摸 / UI | ✅ | 1600x2560，Pixel Launcher / 锁屏 / 小组件正常 |
| FBE 加密 | ✅ | vold `Installed fscrypt key ... to /data`，`/data` f2fs(dm-44) 正常挂载 |
| Wi-Fi | ✅ 启用 | `Wifi is enabled`（实网连接/吞吐未逐项测） |
| ADB | ✅ | userdebug 正常授权流程 |
| 相机 | 未测 | — |
| 音频 | 未测 | 启动后无 crash；未逐项测 |
| 蓝牙 | 未测 | — |
| 电话 / SIM | ⚠️ 可能不可用 | QPR2 不再支持很旧的 vendor radio HAL（`IRadio <1.4 is no longer supported`） |
| 键盘盖 / 手写笔 | 未测 | 内核/框架沿用 LineageOS 24 移植时的适配 |
| 桌面模式（自由窗口） | ✅ 已默认关闭 | Android 17 桌面窗口化默认开启，本移植改为**普通平板全屏**（见下） |

## 目录

```
dagu-pixelos17/
├── README.md                  ← 本文件
├── FLASH.md                   ← 刷机教程（含必须的 format userdata）
├── SUMMARY.md                 ← 修复总结与验证记录
├── FBE-DEBUG-NOTES.md         ← 完整诊断报告（根因、证据、调试历程）
├── SHA256SUMS                 ← 最终镜像校验值
├── local_manifests/dagu.xml   ← PixelOS 17 repo local manifest
├── patches/                   ← 最终源码补丁（NetBpfLoad / BpfHandler / CameraService / fstab / device tree / 桌面模式）
├── fastboot/                  ← 线刷包脚本（flash_all.sh / flash_all.bat；镜像不随仓库分发）
├── scripts/                   ← 构建/刷机/抓日志脚本
└── screenshots/               ← 实机截图（Setup Wizard / 主屏 / 锁屏）
```

> **线刷包**：`dagu-pixelos17-fastboot/`（本地生成，4.9GB）包含 `images/`（10 个镜像）+ `flash_all.sh/.bat` + `README.md` + `SHA256SUMS`；
> 脚本与说明也收录在本仓库 `fastboot/` 与 [FLASH.md](FLASH.md)。镜像不随 GitHub 仓库分发（体积原因）。

### 桌面模式（自由窗口）默认关闭

Android 17 的桌面窗口化（desktop windowing：自由窗口 + 桌面壁纸 + 任务栏式窗口）在 PixelOS/LineageOS 平板 overlay 里
默认开启。本移植把它**默认关闭**（应用全屏打开，回到普通平板界面）：

- 改动（见 [patches/31](patches/31-disable-desktop-mode.diff)）：
  - `vendor/lineage/overlay/common/.../config.xml`：`config_isDesktopModeSupported=false`
  - `vendor/lineage/overlay/tablet/.../config.xml` + `vendor/custom/overlay/tablet/.../config.xml`：
    `config_canInternalDisplayHostDesktops=false`
- 原因：这版里开发者选项的桌面模式开关是**空实现**（`DesktopModeFlags` 的 `ToggleOverride` 逻辑被 stub，`isTrue()` 只读 aconfig 标志），
  且是 user 构建（`adb root` / `device_config put` 被拒）→ 运行时无法关闭，只能改构建默认值。
  （设备上 `FrameworkResOverlayDagu` RRO 优先级 13 低于自动生成的 product RRO（16），单独改 RRO 会被盖住，所以改了 overlay 源。）
- 验证：`cmd overlay lookup android android:bool/config_isDesktopModeSupported` → `false`；打开设置等应用为
  `mode=fullscreen`（`freeform=0`、`Desk=0`、`DesktopWallpaper=0`）。
- 想恢复桌面模式：把上述三处改回 `true` 重新编译，或参考 `patches/31` 反着应用。

## 快速开始

```bash
# 1. 初始化 PixelOS 17 QPR2 源码树并同步（示例）
repo init -u https://github.com/PixelOS-AOSP/android_manifest.git -b seventeen-qpr2
cp local_manifests/dagu.xml .repo/local_manifests/
repo sync -c -j8

# 2. 应用补丁（patches/ 下的 .diff；设备树改动已在 OldFishKog 仓库中）
#    见 patches/README.md

# 3. 构建
./scripts/final-build.sh

# 4. 刷机（必须重新格式化 userdata，见 FLASH.md）
./scripts/final-flash.sh
```

## 许可

- 设备树 / 内核：沿用上游许可（内核 GPL-2.0，其余 Apache-2.0 等）
- 文档与脚本：随项目提供，供参考

---

## English

Port of **PixelOS 17 QPR2 (Android 17, 26Q4)** to the **Xiaomi Pad 5 Pro 12.4 (`dagu`, SM8250)**.

Fixes the `enablefilecrypto_failed` boot failure and three layered kernel/vendor incompatibilities on the 4.19 kernel:

1. **FBE**: `/data` must be formatted with an f2fs `encrypt` feature (`fastboot format userdata` → `make_f2fs -g android`); otherwise `f2fs_ioc_add_encryption_key()` returns `EOPNOTSUPP`.
2. **netd crash loop**: 26Q4 `BpfHandler` requires `prog_netd_sockops_prog` (kernel ≥5.15 only) and runs a 5.10-only `getsockoptTest`; `NetBpfLoad` rejects kernel 4.19. Patched to skip/relax on old kernels.
3. **system_server crash**: `CameraService` uses the new binder `FREEZE_NOTIFICATION` feature (`addFrozenStateChangeCallback`), unavailable on 4.19 → `ENOSYS`. Patched to tolerate it.

Verified: `sys.boot_completed=1`, home screen/lockscreen render, FBE mounted, no crashes. See [FBE-DEBUG-NOTES.md](FBE-DEBUG-NOTES.md) for the full root-cause analysis and [FLASH.md](FLASH.md) for flashing instructions.
