# PixelOS 17 QPR2 (custom_dagu) 最终修复补丁快照

> 从零重建的完整步骤见 [`../REBUILD.md`](../REBUILD.md)（`scripts/apply-patches.sh` 会自动应用本目录补丁）。

时间：2026-12-29 10:45
状态：**PixelOS 可正常启动**（`sys.boot_completed=1`，Setup Wizard 显示，无 crash）。
所有临时调试 hack 已回退；以下补丁为最终保留内容。

## 保存的修复（源码）

### 10-fix-netbpfload-kernel-version.diff
`packages/modules/Connectivity/bpf/loader/NetBpfLoad.cpp`
- Android 25Q2/25Q4/26Q3/27Q2 的内核版本拒绝（`return 6/7`）改为 `ALOGW` 警告继续。
- 本机内核 4.19（`ro.bpf.kver_override=5.10.239`）下，NetBpfLoad 需要放宽这些检查才能加载
  兼容 4.19 的 BPF 程序（netd 等的统计/xtbpf/cgroup 程序依赖它们）。

### 11-fix-bpfhandler-old-kernel.diff
`packages/modules/Connectivity/bpf/netd/BpfHandler.cpp`（编进 tethering apex）
- `isAtLeast26Q4` 无条件要求 `prog_netd_sockops_prog`；该程序只在 **内核 >= 5.15** 定义
  （`DEFINE_BPF_PROG_KVER_RANGE(sockops, prog, AID_SYSTEM, 5_15, 6_1)`），4.19 上永远缺失。
  改为：程序文件存在才 attach / query，缺失则打 warning 跳过。
- `getsockoptTest()`：`SO_ANDROID_DROP_REASON` 是 5.10+ 选项；在 4.19（配合 override 5.10）
  上 getsockopt 会失败 → 原来 `abort()`。改为失败时 warning 并 return。
- 效果：netd 不再 abort，`libnetd_updatable_init success`，netd 正常启动。

### 12-fix-cameraservice-freeze-notification.diff
`frameworks/av/services/camera/libcameraservice/CameraService.cpp`
- `ServiceListener::initialize()` 里 `remoteBinder->addFrozenStateChangeCallback()`
  依赖 Android 17 新增的 binder 驱动特性 `FREEZE_NOTIFICATION`（4.19 binder 驱动没有），
  返回 `INVALID_OPERATION(-ENOSYS)` → 导致 `addListener` 失败 → 启动时 `BiometricService`
  构造失败 → **system_server 崩溃**。
- 改为：该调用失败时打 warning、置空 callback、继续注册（无 freeze awareness 功能）。
- 效果：system_server 正常启动完成。

### 20-fix-fstab-rawkey-and-kona-mk.diff
`device/xiaomi/sm8250-common/`
- `rootdir/etc/fstab_AB.qcom`：`fileencryption=...v2+inlinecrypt_optimized`（去掉
  `+wrappedkey_v0`）→ FBE 使用 raw key（不依赖 TEE wrapped-key 导出）。
  `metadata_encryption=aes-256-xts:wrappedkey_v0` 保留。
  **注**：真正的 FBE 失败根因是 userdata 的 f2fs 缺少 `encrypt` 特性（见文档），
  该 fstab 改动为保守绕过方案；恢复 `+wrappedkey_v0` 是否可用尚未复测。
- `kona.mk`：PixelOS 适配（移除 Lineage SDK/Settings overlay、补 audio common types 包等）。

### 21-adapt-dagu-device.diff + 22-custom_dagu.mk
`device/xiaomi/dagu/`：custom_dagu product、AndroidProducts.mk、compatibility_matrix.xml
（keyboardnanoapp）等适配（永久改动，`device/xiaomi/dagu` 为新增目录）。

### 非补丁类修复（必须的操作）
- **格式化 userdata**（原始 `enablefilecrypto_failed` 根因）：
  必须用带 `encrypt` 特性的 f2fs 格式化 /data，例如：
  `fastboot format userdata`（host fastboot 用 `make_f2fs -g android`，含 encrypt），
  或 recovery 里 `make_f2fs -g android /dev/block/by-name/userdata`。
  如果 /data 是旧格式（无 encrypt 特性），内核 `f2fs_ioc_add_encryption_key()` 会返回
  `EOPNOTSUPP` → installkey 失败 → init 重启到 recovery（`enablefilecrypto_failed`）。
- 其他改动（非源码）：`frameworks/base` 的 `InputManagerService.java`（键盘盖/平板模式支持）
  为既有改动，未动。

## 已回退的调试 hack（不在最终版）
- `system/core/init`：stage log（/metadata/init-stages.log）、90s 看门狗、
  `/metadata` 崩溃日志、`ExecVdcRebootOnFailure`/`make_dir`/`reboot_on_failure` 抑制、
  `wait_for_prop` 跳过（这个还曾导致 linkerconfig 过早运行 → 假性 netd/zygote 崩溃循环）。
- `init.rc`：`on boot` adbd/usb 强制、updatable_crashing 时的 /metadata logcat/dmesg dump。
- `system/sepolicy/private/{init,shell}.te`：/metadata 写权限。
- `packages/modules/adb/daemon/main.cpp`：adbd 免授权。
- `packages/modules/Connectivity/bpf/netd/BpfHandler.cpp` 的 debug 变量/日志已并入上面的修复措辞。

还原方式见 `/mnt/pixelOS` 各仓库 `git status`；最终树只剩上述补丁对应的改动。

### 30-frameworks-base-keyboard-cover.diff
`frameworks/base/services/core/java/com/android/server/input/InputManagerService.java`
- 键盘盖/平板模式：折叠后停用键盘盖虚拟输入设备（Xiaomi Keyboard/Consumer/Mouse/Touch）。
- 该改动在构建树中为未提交状态（非本次启动修复的一部分，来自 dagu 移植的键盘盖适配）；
  用 `git apply patches/30-*.diff` 应用，或参考仓库 `local_manifests/dagu.xml` 说明。

### 31-desktop-mode-dev-option.diff
`frameworks/base/core/java/android/window/DesktopModeFlags.java` +
`packages/apps/Settings/src/com/android/settings/development/desktopexperience/DesktopExperiencePreferenceController.java`
- 让开发者选项的「启用桌面版体验功能」开关真正控制桌面窗口化（自由窗口/桌面模式），默认关闭：
  - `DesktopModeFlags` 实现被 stub 的 `ToggleOverride`：读 WMS 同步到 `persist.wm.debug.desktop_experience_devopts`
    的 `override_desktop_experience_features` 值（1=开/0=关/-1=未设→默认关），未设置时 `ENABLE_DESKTOP_WINDOWING_MODE` 视为 false；
  - `shouldDisableToggle()` 恒为 false，解除“强制勾选+置灰”。
- adb 切换：`settings put global override_desktop_experience_features 1|0` + `reboot`；状态看
  `getprop persist.wm.debug.desktop_experience_devopts`。需重启生效。
- 说明：此前 overlay 强制关闭方案（`config_isDesktopModeSupported=false`）已回退——只能永久关、不能保留开关。

### 33-zram-fixes-20261230.diff（2026-12-30）
`device/xiaomi/dagu`（`c54ebef` / `c680a7a` / `6fbc863`，接在 32 之后）
- `zram-setup.c` 改为从 argv[1] 读目标大小（init 展开 `persist.sys.zram.size_mb`），程序不直接读属性（避开 `system_prop` neverallow）；对应 `init.dagu.rc` 服务行改为 `${persist.sys.zram.size_mb}`。
- sepolicy `hal_xiaomi_services.te`：`/dev/block/zram0` 实际标签是 `swap_block_device`（不是 `ram_device`），
  放行 `{ ram_device swap_block_device }:blk_file rw_file_perms`，否则 swapoff 被 SELinux 拒绝。
- `device.mk`：`PRODUCT_SYSTEM_PROPERTIES += persist.sys.zram.size_mb=0` 默认值，避免首次开机属性不存在时
  init 展开 `${...}` 失败（`cannot expand arguments`）。
- `init.dagu.rc`：在 `on property:vendor.post_boot.parsed=1` 里再 `start zram-config` —— vendor 的
  `init.qcom.post_boot.sh` 开机会把 zram 设成内存 50%（本机 3 GB）并 swapon，重排后由本设置覆盖。

### 34-settings-disable-user-apps.diff（2026-12-30）
`packages/apps/Settings`（`a7dc868fb21`）
- `src/com/android/settings/spa/app/appinfo/AppDisableButton.kt`：去掉 `if (!app.isSystemApp) return null`，
  用户安装的 app 在「应用信息」页也显示「停用」/「启用」按钮（= `pm disable-user` 同款，数据保留）。
- `canBeDisabled()` 的系统保护判定（platform 签名 / essential / launcher / DO-PO 等）保持不变。

### 35-frameworks-base-stylus-battery.diff（2027-01-01）
`frameworks/base`（基于 `1fba36d22`，即 `31-desktop-mode-dev-option.diff` 之后）
- `packages/SystemUI/res/layout/status_bar.xml`：在系统图标区加 `pen_battery`（笔图标 + 电量% + 充电闪电）。
- `packages/SystemUI/src/com/android/systemui/pensoc/PenBatteryStatusBarController.java`（新增）：
  读 `persist.sys.pen_soc/present/charging` + 收 `com.android.pensoc.action.PEN_STATE_CHANGED` 广播；
  `alwaysShow = Settings.System pen_always_show_battery`（默认 1）——开=常显，关=**仅笔吸附侧面充电触点/充电时**显示；
  跟随深/浅色（DarkIconDispatcher）。挂载点：`statusbar/pipeline/shared/ui/composable/StatusBarRoot.kt`。
- `res/drawable/ic_pen_battery.xml`、`ic_pen_battery_charge.xml`、`values*/strings.xml`（`pen_battery_cd`）。

### 36-settings-stylus-entry.diff（2027-01-01）
`packages/apps/Settings`（基于 `a7dc868fb21`，即 `34-settings-disable-user-apps.diff` 之后）
- `res/xml/connected_devices.xml`、`connected_devices_desktop.xml`：顶部加「手写笔」入口（`order=-9`，
  图标 `@drawable/ic_stylus`，intent 指向 `com.android.pensoc/.PenSocActivity`）。
- `res/values*/strings.xml`：`pensoc_settings_title/summary`（手写笔 / 查看手写笔电量与充电状态）。

### 37-pensoc-app.diff（2027-01-01）
`packages/apps/PenSoc`（**新增应用**，38 个文件，全程序化 UI + 资源）
> 也提供独立仓库：<https://github.com/OldFishKog/PenSoc>（`main`，含 README）
- MD3 Expressive 设置页（动态 Material You 色、Hero 卡、M3 自绘开关、5/10/15/20% 阈值 MD3 对话框）、
  `PenSocActivity` / `PenSocWidgetProvider`（2×1 与紧凑布局）/ `PenSocTileService`（QS 磁贴）/
  `PenSocNotification`（低电量 ≤ 阈值、吸附/充电，带进度条）。
- 常驻服务线程：3s 轮询 `persist.sys.pen_*`；`Settings.System pen_always_show_battery`、`pen_low_battery_threshold`。
- Manifest：platform 签名、system_ext/priv-app、`android:persistent="true"`、`WRITE_SETTINGS`、
  `POST_NOTIFICATIONS`、`RECEIVE_BOOT_COMPLETED`；`default-permissions/pensoc.xml` 在设备树。
- 依赖设备树 `pen-soc` daemon（`device/xiaomi/dagu` 已推送）与内核手写笔修复（见下）。

### 内核 / 设备树（已推送，不在 patches/）
- `android_kernel_xiaomi_sm8250` `dagu-24.0`：`3f3ff0b04`（16ms hover 闪断去抖）+ `05c2de73d`（回退新固件）——
  **原厂触控固件 + hover 去抖**，解决快写短笔画被切成碎段/小点（用户实测「基本完美」）。
- `android_device_xiaomi_dagu` `lineage-24.0`：`9c1174a`/`118db77`/`77e32fc`（pen-soc daemon + sepolicy +
  default-permissions + 吸附/充电状态）以及之前的 zram 提交。

### 38-hardware-xiaomi-remove-RemoteButtons.diff（2027-01-01）
`hardware/xiaomi`（LineageOS 上游 `lineage-24.0`）
- 删除 `packages/RemoteButtons/`（5 个文件：Xiaomi 红外遥控 app；dagu 无红外，移植时移除，可选）。
- 注：新同步的树里默认有该目录，构建时如不需要可应用本补丁（或忽略，不影响启动）。
