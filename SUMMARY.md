# Xiaomi Pad 5 Pro 12.4 (dagu) — PixelOS 17 QPR2 修复总结

> 设备：Xiaomi Pad 5 Pro 12.4（代号 `dagu`，SoC SM8250 / Snapdragon 870，国行 Wi-Fi）
> 系统：PixelOS 17 QPR2（AOSP 17，CP4A.261205.010，2026Q4 / API 37.2），userdebug/test-keys
> 内核：4.19.325-cip137-st21-perf-g318d096155e6
> 源码树：`/mnt/pixelOS`
> 设备 serial：`ee03886b`

---

## 1. 目标与最终状态

原始问题：PixelOS 17 QPR2 刷入后无法启动，**init 重启到 recovery**（`/tmp/recovery.log` 里 `--reason=enablefilecrypto_failed`），随后又暴露出 netd 崩溃循环、system_server 启动崩溃等层层问题。

**最终状态（2026-12-29 11:14 验证）**：

| 项目 | 状态 | 验证方式 |
|---|---|---|
| `sys.boot_completed` | ✅ 1 | `adb shell getprop` |
| 启动动画 | ✅ stopped | `init.svc.bootanim` |
| Setup Wizard → 主屏 / 锁屏 | ✅ | 截屏 + `dumpsys window`（NexusLauncher focused） |
| 应用包 | ✅ 256 个 | `pm list packages` |
| FBE（/data f2fs） | ✅ | `vold: Installed fscrypt key ... to /data`；`/data` (dm-44) 挂载正常 |
| Wi-Fi | ✅ enabled | `cmd wifi status` |
| ADB | ✅ | userdebug 授权流程 |
| crash buffer | ✅ 空 | `logcat -d -b crash` |
| linkerconfig / sockops abort / camera addListener / Fatal signal | ✅ 均为 0 | logcat 计数 |
| 最终完整构建（bacon） | ✅ 23m02s 成功 | `PixelOS build end ... rc=0` |
| 最终产物刷入验证 | ✅ | 刷 `super.img` + clean boot chain → 45 秒启动 |

## 2. 三个根因与修复（源码）

### 根因 1 — 原始 `enablefilecrypto_failed`：/data f2fs 缺 `encrypt` 特性
- `vold` 日志：`Failed to install fscrypt key to /data: Operation not supported on transport endpoint`（EOPNOTSUPP）。
- 内核 `fs/f2fs/file.c`：
  ```c
  if (!f2fs_sb_has_encrypt(F2FS_I_SB(file_inode(filp))))
      return -EOPNOTSUPP;
  ```
- 即 `/data` 格式化时没有带 `F2FS_FEATURE_ENCRYPT (0x0001)`；FBE/keymaster/km_compat 本身无问题。
- **修复（刷机步骤）**：`fastboot format userdata`（host fastboot 的 `make_f2fs -g android` 会置该特性）。
  之后 `vold` 输出 `Installed fscrypt key with ref ... to /data`、`fscrypt_init_user0` 完成、`fscrypt_prepare_user_storage` 正常。

### 根因 2 — netd 崩溃循环：BPF 对内核的要求超出 4.19
- 现象：netd 启动即 SIGABRT → `onrestart restart zygote` → zygote/netd 互踢循环。
- 两个来源：
  1. `BpfHandler.cpp`（tethering apex）：
     - 26Q4 无条件要求 `prog_netd_sockops_prog`（`isAtLeast26Q4`）；该程序只在**内核 ≥5.15**定义（`DEFINE_BPF_PROG_KVER_RANGE(sockops, prog, AID_SYSTEM, 5_15, 6_1)`）；本机 4.19（+ 设备树 `ro.bpf.kver_override=5.10.239`）永远加载不了 → `libnetd_updatable_init()` abort。
       （26Q2 时 sockops 仅在 `isAtLeastKernelVersion(6,1)` 才要求，因此 LineageOS 24 能启动。）
     - `getsockoptTest()`：`SO_ANDROID_DROP_REASON` 为 5.10+ 选项，4.19 上 getsockopt 失败 → 原代码 `abort()`。
  2. `NetBpfLoad.cpp`：Android 25Q2/25Q4/26Q3/27Q2 的内核最低版本检查（5.4/5.10/5.15/6.1）直接 `return 6/7` → `bpfloader-failed`。
- **修复**：
  - `patches/11-fix-bpfhandler-old-kernel.diff`：sockops 程序缺失时跳过 attach 与 queryProgram；`getsockoptTest` 失败降级 warning 返回。
  - `patches/10-fix-netbpfload-kernel-version.diff`：4 条内核版本拒绝改为 `ALOGW` 继续（兼容 4.19 的 BPF 程序才能加载）。
- 结果：`netd: libnetd_updatable_init success`、`netd running`。

### 根因 3 — system_server 启动崩溃：CameraService 用到 4.19 binder 不支持的新特性
- 现象：`BiometricService` 构造时抛 `IllegalStateException: Failed to register a camera service listener`；
  `CameraService: addListenerHelper: Failed to initialize service listener: Function not implemented (-38)`。
- 真因：`ServiceListener::initialize()` 调 `remoteBinder->addFrozenStateChangeCallback()`，
  `IPCThreadState::addFrozenStateChangeCallback` 依赖新 binder 驱动特性 `DriverFeature::FREEZE_NOTIFICATION`，
  4.19 内核 binder 驱动没有 → `INVALID_OPERATION(-ENOSYS)` → 注册失败 → BiometricService 崩 → system_server 崩。
- **修复**：`patches/12-fix-cameraservice-freeze-notification.diff` — 失败时 warning、放弃 freeze awareness、继续注册。
- 结果：system_server 正常启动，`sys.boot_completed=1`。

### 设备树/框架改动
- `device/xiaomi/dagu`（`lineage-24.0`）：
  - `AndroidProducts.mk` 注册 `custom_dagu.mk`；`custom_dagu.mk`（PixelOS product）；
  - `configs/vintf/compatibility_matrix.xml`：声明可选 keyboardnanoapp HAL。
- `device/xiaomi/sm8250-common`（`dagu-24.0`）：
  - `kona.mk`：移除 LineageSDK/Settings overlay、补 `android.media.audio.common.types-V5-cpp`；
  - `rootdir/etc/fstab_AB.qcom`：`fileencryption` 去掉 `+wrappedkey_v0`（raw-key FBE，保守方案）。
- `frameworks/base`：`InputManagerService.java` 键盘盖/平板模式补丁（`patches/30`）。

## 3. 调试方法（关键）

- **看门狗**：调试 init 在 `sys.boot_completed` 60 秒未置位时自动 `reboot,recovery`，
  使设备自动回到 recovery（debug vendor_boot 让 recovery adb 免授权）→ 无需人工按键、可自动读日志。
- **/metadata dump**：在 `sys.init.updatable_crashing=1` 触发时执行一次
  `exec_background sh -c` 把 `logcat -d -b all`、`dmesg` 写入 `/metadata`，recovery 中读取。
  *坑*：`/metadata` 只有 11MB，阶段日志写满后新文件都是 0 字节；需控制日志量/清空间。
- **stage log**：init 的 `ExecuteCommand` 里把 EXEC/DONE 写到 `/metadata/init-stages.log`，
  定位到“跑到 zygote/surfaceflinger、netd 无限崩溃循环”。
- 以上调试代码在最终版全部回退（见 `FBE-DEBUG-NOTES.md` 第六节历程表）。

## 3.1 桌面模式（自由窗口）：开发者选项可开关（默认关闭）

- Android 17 桌面窗口化在平板 overlay 里默认开启（`config_isDesktopModeSupported` / `config_canInternalDisplayHostDesktops` = true），
  PixelOS 上表现为打开 App 是自由窗口 + 桌面壁纸 + Desk 任务。
- 该版本里 `DesktopModeFlags` 的 `ToggleOverride` 逻辑是空实现、`DesktopExperiencePreferenceController.shouldDisableToggle()`
  又把开关强制勾选+置灰；user 构建下 `adb root` / `device_config put` 被拒 → 默认没有可用开关。
- 修复（`patches/31-desktop-mode-dev-option.diff`）：
  - `DesktopModeFlags.isTrue()` 实现 override：读 `persist.wm.debug.desktop_experience_devopts`
    （WMS 从 `Settings.Global.DEVELOPMENT_OVERRIDE_DESKTOP_EXPERIENCE_FEATURES` 同步；1=开 / 0=关 / -1=未设→默认关）；
  - `DesktopExperiencePreferenceController.shouldDisableToggle()` 返回 false → 开发者选项「启用桌面版体验功能」可开关；
  - 重建 system/product/vbmeta_system 并刷入；实测 ON/OFF 均符合预期（`ShellDesktopMode` 日志 + 窗口模式）。
- 之前尝试过的 overlay 强制关闭方案已回退（仅能永久关，无法保留开关）。

## 4. 已知限制 / 未测项

- **RIL/电话**：`RILJ: IRadio <1.4 is no longer supported` — QPR2 不再支持旧 vendor radio HAL；电话/SIM 可能不可用。
- `citsensor-hal-1-1` vendor sensor HAL 重试日志；`android.hardware.audio.service` 早期曾报
  `Binder threadpool cannot be shrunk after starting`（最终启动后无 crash）。
- 相机、音频、蓝牙、键盘盖/手写笔：**未逐项测试**。
- FBE 使用 raw-key fstab（`+wrappedkey_v0` 去掉）；wrappedkey 路径未复测。
- 签名使用 AOSP testkey（userdebug）。

## 5. 复现

见 [README.md](README.md) 与 [FLASH.md](FLASH.md)；补丁在 `patches/`，构建/刷机脚本在 `scripts/`。


---

## 6. 手写笔（2027-01-01 更新）

### 6.1 断触修复（内核）
- 根因：快写/轻写时触控 IC 频繁把一帧标成 hover（压力清零）→ 驱动报 UP，4ms 后恢复 DOWN → 一笔被切成碎段/小点；慢写/压重时稳定。
- 修复：回退到**原厂触控固件**（boot 时驱动自动刷回：`himax_auto_update_check: Need update` → `TP upgrade OK`）+ 驱动加 **16ms hover 闪烁去抖**
  （`himax_common.c` `himax_stylus_report`：hover ≤4 帧不算抬起、沿用上一帧压力；>16ms 才抬笔）。
- 实测：同内容碎片 54 段 → 28 笔，27 次 `grace hold` 桥接；快写三行「一」+ 慢写行 +「好」全部完整（用户：「基本完美」）。
- 提交：`android_kernel_xiaomi_sm8250` `3f3ff0b04`（在 `05c2de73d` 回退 `4b040464f` 之后）。

### 6.2 手写笔电量显示
- `pen-soc` daemon（`device/xiaomi/dagu`）：5s 读 IDT sysfs `reverse_pen_soc`（0/255=未知→沿用上次有效值）+
  `reverse_chg_hall3/4`（低有效=吸附）+ `reverse_chg_mode` → `persist.sys.pen_soc/present/charging`。
- `PenSoc` app（`packages/apps/PenSoc`，新）：MD3E 设置页、开关「始终显示电量」（关=仅吸附/充电时显示）、
  阈值菜单 5/10/15/20%（默认 15）、低电量/充电通知、2×1 小部件、QS 磁贴；`Settings.System` 存设置。
- SystemUI（patches/35）：状态栏笔图标 + 电量%；Settings（patches/36）：设置→已连接的设备→手写笔入口。
- 已知限制：Gboard「系统手写笔手写」停笔 1s 自动清屏提交 + 桌面搜索框会抢事件（Gboard/桌面行为，非输入层问题）；普通 app 手写正常。
