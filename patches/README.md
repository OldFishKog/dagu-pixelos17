# PixelOS 17 QPR2 (custom_dagu) 最终修复补丁快照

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

### 31-disable-desktop-mode.diff
`vendor/lineage/overlay/{common,tablet}/.../config.xml` + `vendor/custom/overlay/tablet/.../config.xml`
- 关闭 Android 17 桌面窗口化（自由窗口/桌面模式）：`config_isDesktopModeSupported=false`、
  `config_canInternalDisplayHostDesktops=false`，应用默认全屏（普通平板界面）。
- 说明：开发者选项里的桌面模式开关在本版是空实现（`DesktopModeFlags` ToggleOverride 被 stub）；
  user 构建下 `device_config put` 被拒；`FrameworkResOverlayDagu` RRO（pri 13）低于自动生成的 product RRO（pri 16），
  故改静态 overlay 源并重建 system/product/vbmeta_system 生效。
