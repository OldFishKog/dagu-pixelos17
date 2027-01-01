# Xiaomi Pad 5 Pro 12.4 (dagu) — PixelOS 17 QPR2 线刷教程

本包为 **小米平板 5 Pro 12.4（dagu，SM8250）** 的 **PixelOS 17 QPR2（Android 17, 2026Q4）** 移植版 **fastboot 线刷包**，可在电脑上通过 `fastboot` 直接刷入，无需 Recovery / SD 卡。

> 刷机有风险，请先备份数据并确认已解锁 bootloader。仅适用于 dagu（小米平板 5 Pro 12.4），刷入其它机型会变砖。
>
> 状态（2027-01-01 构建）：**已实机验证**（`sys.boot_completed=1`、主屏正常、Magisk root 保留、ZRAM 设置生效且重启保持、用户 app「停用」可用、**手写笔断触修复 + 电量显示/开关/阈值/小部件/QS 全部验证**）。
>
> 本包内 `TUTORIAL.md` 为最新完整教程（含 2027-01-01 手写笔更新说明）。

---

## 1. 包内容

```
dagu-pixelos17-fastboot/
├── README.md            ← 本教程
├── flash_all.sh         ← 自动线刷脚本（Linux / macOS）
├── flash_all.bat        ← 自动线刷脚本（Windows）
├── SHA256SUMS           ← 镜像校验值
└── images/
    ├── boot.img         ← 内核 + ramdisk（**2027-01-01 手写笔修复版内核**；含修复后的 fstab）
    ├── boot_magisk_new.img ← 可选：保留 Magisk root 的 boot（新内核 + 当前 Magisk ramdisk）
    ├── dtbo.img         ← 设备树 overlay
    ├── vendor_boot.img  ← vendor ramdisk（含 fstab、recovery/fastbootd 资源）
    ├── vbmeta.img       ← AVB 校验（关闭 verification，允许自编译镜像）
    ├── vbmeta_system.img
    ├── system.img       ← 系统（含启动修复：NetBpfLoad / BpfHandler / CameraService）
    ├── system_ext.img
    ├── product.img
    ├── vendor.img
    └── odm.img
```

固件校验：`sha256sum -c SHA256SUMS`（Windows 可用 `certutil -hashfile images\boot.img SHA256` 对照）。

---

## 2. 前置条件

- 已解锁 bootloader 的 dagu。
- 电脑已安装 Android platform-tools（`adb` / `fastboot` 在 PATH 中）。
- 设备当前在 **slot a**（脚本会自动 `--set-active=a` 清除 unbootable 标记）。
- 平板电量 > 50%。

> ### ★ 首次安装 / 换 ROM：必须 `--wipe`（重新格式化 userdata）
>
> 本 ROM 的 FBE（文件级加密）依赖 `/data` 的 f2fs 文件系统带有 **`encrypt` 特性**。
> 如果 `/data` 是旧格式化（缺该特性），内核 `FS_IOC_ADD_ENCRYPTION_KEY` 会返回 `EOPNOTSUPP`
> → `installkey` 失败 → init 重启到 recovery（即 `--reason=enablefilecrypto_failed` 循环）。
>
> 脚本的 `--wipe` 会执行 **`fastboot format userdata`**（host fastboot 用 `make_f2fs -g android`，
> 自动带 `encrypt` 特性）。**会清空用户数据。**

---

## 3. 一键线刷（推荐）

### Linux / macOS

```bash
# 首次安装 / 换 ROM（会重新格式化 userdata）
bash flash_all.sh --wipe

# 仅更新系统（保留用户数据；仅当 /data 已是本 ROM 格式化过、带 encrypt 特性时）
bash flash_all.sh
```

### Windows

```bat
:: 首次安装 / 换 ROM（会重新格式化 userdata）
flash_all.bat --wipe

:: 仅更新系统（保留用户数据）
flash_all.bat
```

脚本流程：检测设备（系统内会先 `adb reboot bootloader`）→ 刷 bootloader 分区 → `fastboot reboot fastboot`
进 fastbootd → 刷逻辑分区 →（`--wipe` 时）`fastboot format userdata` → 重启。

> 本机 fastbootd 下 `fastboot getvar` 可能卡住；脚本用 `fastboot devices` 第二列（`fastboot`/`fastbootd`）判断状态，**不要**手动在 fastbootd 里跑 `fastboot getvar`。
> （bootloader 里 `getvar current-slot` 可用。）

---

## 4. 手动线刷（分步，便于排查）

### 4.1 进入 bootloader

- 设备在系统里：`adb reboot bootloader`
- 或：关机后按住「音量下 + 电源」直到出现 Fastboot 界面（若卡在 logo：长按电源 10–12 秒强制重启 → 黑屏后立刻按住 音量下+电源）。

```bash
fastboot devices        # 应显示序列号 + fastboot
```

### 4.2 在 bootloader 刷入 bootloader 分区

```bash
cd images
fastboot --set-active=a
fastboot flash boot_a boot.img
fastboot flash dtbo_a dtbo.img
fastboot flash vendor_boot_a vendor_boot.img
fastboot flash vbmeta_a vbmeta.img
fastboot flash vbmeta_system_a vbmeta_system.img
```

### 4.3 进入 fastbootd 刷入逻辑分区

```bash
fastboot reboot fastboot
# 等几秒，确认已在 fastbootd（fastboot devices 第二列显示 fastbootd）
fastboot flash system_a system.img
fastboot flash system_ext_a system_ext.img
fastboot flash product_a product.img
fastboot flash vendor_a vendor.img
fastboot flash odm_a odm.img
```

### 4.4 重新格式化 userdata（首次安装/换 ROM 必做）

```bash
fastboot format userdata
# 如失败：fastboot erase userdata && fastboot erase metadata（下次开机由系统用 make_f2fs -g android 格式化）
```

### 4.5 重启

```bash
fastboot reboot
```

首次启动约 40–90 秒：boot animation → **PixelOS Setup Wizard** → 主屏。
如需 adb：在设备上点“允许 USB 调试”。

---

## 5. 常见问题

| 现象 | 原因 / 处理 |
|---|---|
| 重启到 recovery，`--reason=enablefilecrypto_failed` | /data 缺 f2fs `encrypt` 特性 → `bash flash_all.sh --wipe`（或手动 `fastboot format userdata`）后重刷 |
| 开机直接进 fastboot | slot 被标 unbootable → `fastboot --set-active=a` 后重启 / 重跑脚本 |
| `fastboot getvar` 卡住 | fastbootd 下不要用；用 `fastboot devices` 第二列判断 |
| 卡在 boot animation 很久 / 反复重启 | 确认 bootchain 五个镜像都刷了（尤其 `vendor_boot_a`、`boot_a`）；检查是否 `--wipe` 格式化过 userdata |
| adb 显示 `unauthorized` | 正常：在设备上点“允许 USB 调试” |
| 想保留数据升级 | 不加 `--wipe`；前提是 /data 已经是本 ROM 格式化过的（带 encrypt 特性） |

---

## 6. 本包包含的改动速览

对 PixelOS 17 QPR2 在 4.19 内核 + 旧 vendor 硬件上的启动修复（详见 `dagu-pixelos17` 仓库
`FBE-DEBUG-NOTES.md` / `SUMMARY.md` 与 `patches/`）：

1. **FBE / `enablefilecrypto_failed`**：根因是 `/data` f2fs 缺 `encrypt` 特性 →
   `fastboot format userdata`（`make_f2fs -g android`）解决。
2. **netd 崩溃循环**：`BpfHandler` 在 26Q4 无条件要求 `prog_netd_sockops_prog`（仅内核 ≥5.15 定义）
   且 `getsockoptTest` 5.10-only → 4.19 上 abort；`NetBpfLoad` 内核版本检查直接拒绝。
   → 补丁：sockops 可选、getsockoptTest 降级、内核版本检查改 warning。
3. **system_server 启动崩溃**：`CameraService` 调 Android 17 新 binder 特性 `addFrozenStateChangeCallback`
   （`FREEZE_NOTIFICATION`，4.19 binder 不支持）→ ENOSYS → BiometricService/system_server 崩。
   → 补丁：CameraService 容忍该失败。
4. 设备树：`custom_dagu` PixelOS product；`kona.mk` 适配；`fstab` raw-key FBE；键盘盖/平板模式补丁（frameworks/base）。

设备树/内核改动已推到 GitHub：`OldFishKog/android_device_xiaomi_dagu`（`lineage-24.0`）、
`OldFishKog/android_device_xiaomi_sm8250-common`（`dagu-24.0`）、`OldFishKog/android_kernel_xiaomi_sm8250`（`dagu-24.0`）。

---

## 7. 已知限制

- **RIL/电话**：QPR2 不再支持旧 vendor radio HAL（`IRadio <1.4 is no longer supported`），电话/SIM 可能不可用。
- 相机、音频、蓝牙、键盘盖/手写笔：启动正常，但**未逐项测试**。
- FBE 用 raw-key fstab（`+wrappedkey_v0` 已去）；wrappedkey 路径未复测。
- 签名使用 AOSP testkey（userdebug 构建）。

---

## 8. 免责声明

本包为个人学习/研究用途的非官方移植，不包含任何小米/MIUI 专有二进制（vendor blob 来自你设备原有分区）。
刷机造成的数据丢失、设备损坏等风险由使用者自行承担。

---

## 9. 镜像来源与构建说明

- 设备：`ee03886b`（dagu, SM8250）
- 构建树：`/mnt/pixelOS`（PixelOS 17 QPR2, Android 17.0.0_r2, userdebug/test-keys）
- 内核：4.19.325-cip137-st21-perf-g318d096155e6
- 构建：`build-pixelos.sh bacon`（2026-12-29 10:45 → 11:09，23m02s，`PixelOS build end rc=0`）
- 产物：`out/target/product/dagu/{boot,dtbo,vendor_boot,vbmeta,vbmeta_system,system,system_ext,product,vendor,odm}.img`（10:50–10:53）+ `super.img` / OTA zip
- 详细文档：https://github.com/OldFishKog/dagu-pixelos17


---

## 2027-01-01 更新（手写笔）

- **断触修复（内核）**：回退到原厂触控固件 + 驱动加 **16ms hover 闪烁去抖**（`himax_stylus_report`：hover ≤4 帧不算抬笔、沿用上一帧压力；>16ms 才抬笔）。
  实测：同内容碎片 54 段 → 28 笔，27 次 `grace hold` 桥接，快写/连笔不再断（Jnotes 快写三行「一」+ 慢写行 +「好」全部完整）。
  内核提交：`android_kernel_xiaomi_sm8250` `3f3ff0b04`（`05c2de73d` 回退 `4b040464f` 之后）；内核 `4.19.325-…-g05c2de73d6c0-dirty`。
- **手写笔电量显示（新增）**：设置 → 已连接的设备 → 手写笔（MD3 Expressive 页面：电量/状态/进度条、
  **始终显示电量**开关（关 = 仅吸附侧面充电触点/充电时显示）、**低电量阈值 5/10/15/20%**）、状态栏笔图标+电量%、
  低电量/充电通知、桌面 2×1 小部件、QS 磁贴；`pen-soc` daemon 读 IDT sysfs + 侧面充电触点 hall 传感器。
  补丁：`dagu-pixelos17` 仓库 `patches/35`（SystemUI）、`36`（Settings）、`37`（PenSoc 应用；独立仓库 [OldFishKog/PenSoc](https://github.com/OldFishKog/PenSoc)）。
- 两个 boot：`images/boot.img` = 无 root（线刷包默认刷它）；`images/boot_magisk_new.img` = **保留 Magisk root**（想保留 root 用它手动 `fastboot flash boot_a images/boot_magisk_new.img`）。
- 备注：Gboard「系统手写笔手写」仍有 Gboard 自身限制（停笔 1s 自动清屏提交 + 桌面搜索框抢事件）；普通 app 手写正常。
