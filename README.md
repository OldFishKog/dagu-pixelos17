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
| [PenSoc](https://github.com/OldFishKog/PenSoc) | `main` | 手写笔电量应用（MD3 Expressive 设置页 / 通知 / 小部件 / QS 磁贴） |

> `frameworks/base` 保持 PixelOS 上游，键盘盖/平板模式/手写笔状态栏补丁作为 [patches/30](patches/30-frameworks-base-keyboard-cover.diff)、[patches/35](patches/35-frameworks-base-stylus-battery.diff) 提供；手写笔设置入口与 PenSoc 应用见 patches/36、37。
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
| 键盘盖 | 未测 | 沿用 LineageOS 24 移植时的适配 |
| **手写笔** | ✅ 2027-01-01 | **断触修复**（内核 `3f3ff0b04`：原厂触控固件 + 16ms hover 闪烁去抖，快写/连笔不再断）；**电量显示**：设置→已连接的设备→手写笔（MD3 Expressive 页面：电量/充电状态、**始终显示电量**开关、**低电量阈值 5/10/15/20%**）、状态栏图标、低电量/充电通知、桌面小部件、QS 磁贴；`pen-soc` daemon 读 IDT sysfs + 侧面充电触点 hall 传感器 |
| 桌面模式（自由窗口） | ✅ 开发者选项可开关（默认关闭） | Android 17 桌面窗口化本移植改为**默认全屏**，开关见下 |
| ZRAM 交换空间 | ✅ 开发者选项可选 关闭/1/2/3/4 GB | 2026-12-30 构建；**立即生效**（切换需数秒~1 分钟）、重启保持；见下文 |
| 应用「停用」 | ✅ 用户安装 app 也可停用/启用 | 2026-12-30 构建新增：应用信息页给用户 app 也加「停用」按钮（上游仅系统应用有）；见下文 |

## 目录

```
dagu-pixelos17/
├── README.md                  ← 本文件
├── FLASH.md                   ← 刷机教程（含必须的 format userdata）
├── REBUILD.md                 ← 从 GitHub 重新编译教程（源码快照 / 补丁 / blob / 构建 / 打包 / 验证）
├── SUMMARY.md                 ← 修复总结与验证记录
├── FBE-DEBUG-NOTES.md         ← 完整诊断报告（根因、证据、调试历程）
├── SHA256SUMS                 ← 最终镜像校验值
├── local_manifests/dagu.xml   ← PixelOS 17 repo local manifest
├── patches/                   ← 最终源码补丁（NetBpfLoad / BpfHandler / CameraService / fstab / device tree / 桌面模式 / zram 设置）
├── magisk/                    ← 免重编的 Magisk 模块（dagu-zram：zram 大小切换，默认 2GB）
├── fastboot/                  ← 线刷包脚本（flash_all.sh / flash_all.bat；镜像不随仓库分发）
├── scripts/                   ← 构建/刷机/抓日志脚本
└── screenshots/               ← 实机截图（Setup Wizard / 主屏 / 锁屏）
```

> **线刷包**：`dagu-pixelos17-fastboot/`（本地生成，4.9GB）包含 `images/`（10 个镜像）+ `flash_all.sh/.bat` + `README.md` + `SHA256SUMS`；
> 脚本与说明也收录在本仓库 `fastboot/` 与 [FLASH.md](FLASH.md)。镜像不随 GitHub 仓库分发（体积原因）。

### 桌面模式（自由窗口）：开发者选项可开关（默认关闭）

Android 17 的桌面窗口化（desktop windowing：自由窗口 + 桌面壁纸 + Desk 任务）在 PixelOS/LineageOS 平板 overlay 里
默认开启。本移植把它做成**开发者选项里的开关**，且**默认关闭**（应用全屏打开，普通平板界面）：

**用法**：设置 → 系统 → 开发者选项 → **「启用桌面版体验功能」**（默认不勾选）
- 打开 → 按提示重启（或手动重启）→ 桌面模式/自由窗口恢复；
- 关闭 → 重启 → 回到普通全屏平板界面。

adb 等价：`adb shell settings put global override_desktop_experience_features 1`（开）/ `0`（关）+ `adb reboot`；
查看状态：`adb shell getprop persist.wm.debug.desktop_experience_devopts`（1=开 / 0=关 / -1=未设）。

**实现**（见 [patches/31](patches/31-desktop-mode-dev-option.diff)）：
- `frameworks/base/.../DesktopModeFlags.java`：实现被 stub 的 `ToggleOverride` 逻辑 —— 读取 WMS 从
  `Settings.Global.DEVELOPMENT_OVERRIDE_DESKTOP_EXPERIENCE_FEATURES` 同步到系统属性
  `persist.wm.debug.desktop_experience_devopts` 的值（1=强制开、0=强制关）；未设置时 `ENABLE_DESKTOP_WINDOWING_MODE`
  默认关闭，其余 flag 仍走 aconfig 默认值。
- `packages/apps/Settings/.../DesktopExperiencePreferenceController.java`：`shouldDisableToggle()` 改为 `false`
  （原逻辑在 `enableDisplayContentModeManagement` 打开时会把开关强制勾选并置灰）。
- 为什么必须改框架：这版 ROM 的 `DesktopModeFlags` override 是空实现（`getToggleOverride()` 恒为 UNSET）；
  user 构建下 `adb root` / `device_config put`（改 aconfig flag `enable_desktop_windowing_mode`）都被拒；
  只改 overlay（`config_isDesktopModeSupported=false`）只能永久关闭、无法保留开关。
  （另注：`FrameworkResOverlayDagu` RRO 优先级 13 低于自动生成的 product RRO 16，单改设备 RRO 会被盖住。）

**验证**（本机实测）：
- 关：`override_desktop_experience_features=0` → prop=0 → `ShellDesktopMode` 无 `onInit`/`reconnectOrCreateDefaultDesk`
  日志，`freeform=0`、`Desk=0`，设置以 `mode=fullscreen` 打开；
- 开：=1 → prop=1 → 出现 `onInit`、`reconnectOrCreateDefaultDesk`、`Changing display#0's windowing mode from fullscreen to freeform`
  日志（锁屏时会 `Keyguard locked; aborting`，解锁后出现 Desk/自由窗口）；
- 切换后需重启生效（开关本身会弹重启对话框）。

### ZRAM 交换空间（开发者选项，默认关闭）

**用法**：设置 → 系统 → 开发者选项 → 往下滚到 **「ZRAM 交换空间」**（在「窗口管理」分类下面）→ 选
`关闭 / 1 GB / 2 GB / 3 GB / 4 GB` → **立即生效**（不用重启），重启后保持。
- 查看：`adb shell cat /proc/meminfo | grep SwapTotal`（0=关闭；2048 MB 之类=已启用）
- 命令行等价（root）：`su -c 'setprop persist.sys.zram.size_mb 2048'`（0=关）
- 切换大小需要 `swapoff`（把旧 swap 里的页换回内存），**可能要等几秒到 1 分钟**；
  在切换完成前再改一次会被忽略（init 的 oneshot 服务还在运行），等它完成后再设一次即可。

**实现**（见 [patches/32](patches/32-zram-swap-settings.diff) + [patches/33](patches/33-zram-fixes-20261230.diff)；
设备树提交 `8410cd1`/`c54ebef`/`c680a7a`/`6fbc863`）：
- Settings（`DevelopmentSettingsDashboardFragment.java` 内嵌 `ZramSizePreferenceController`）写
  `persist.sys.zram.size_mb` → init `on property:persist.sys.zram.size_mb=*` 触发 `zram-config` 服务
  （`/vendor/bin/zram-setup ${persist.sys.zram.size_mb}`，root，sepolicy 域 `zram_config`）→
  swapoff → reset → 设 lz4/streams/disksize → 写 swap 头 → swapon；选 0 则 swapoff+reset。
- 值通过 init 参数展开（`ExpandArgsAndExecv`）传入，程序不直接读属性 —— 避开
  `neverallow` 禁止 vendor 域读 `system_prop` 的限制。
- 2026-12-30 修复（`patches/33`）：
  - sepolicy 放行 `/dev/block/zram0` 的 `swap_block_device` 标签（`mmd_setup.te` 同款写法），
    否则 `swapoff` 被 SELinux 拒绝（`Permission denied`）；
  - `PRODUCT_SYSTEM_PROPERTIES += persist.sys.zram.size_mb=0` 提供默认值，避免首次开机属性不存在时
    init 展开 `${...}` 直接失败（`cannot expand arguments`）；
  - `vendor.post_boot.parsed=1` 时再 `start zram-config`：vendor 的 `init.qcom.post_boot.sh`
    会在开机时把 zram 设成内存 50%（本机 3 GB）并 swapon，重排后由我们的设置覆盖。
- 顺带修掉原 `init.dagu.rc` 里「开机只写 `disksize=2GB` 却从不 swapon」的死代码。
- ⚠️ 若之前装过 Magisk 的 `dagu-zram` 模块，刷本版后请**移除该模块并重启**，避免两套 zram 配置互相覆盖。

### 应用「停用」（用户安装 app 也可用）

**用法**：设置 → 应用 → 任一应用 → 应用信息 → 顶部按钮里现在**对用户安装的 app 也有「停用」**
（上游 Android 17 的 SPA App info 页面只对系统应用显示）。
- 点「停用」→ 确认 → 应用立即隐藏并停止运行、数据保留；再进应用信息点「启用」可恢复。
- 命令行等价（root）：`su -c 'pm disable-user --user 0 <包名>'`（停用）/ `su -c 'pm enable <包名>'`（启用）；
  `su -c 'pm list packages -d'` 查看已停用。
- 实现（见 [patches/34](patches/34-settings-disable-user-apps.diff)）：去掉
  `packages/apps/Settings/.../spa/app/appinfo/AppDisableButton.kt` 里 `if (!app.isSystemApp) return null`
  限制；`canBeDisabled()` 的系统应用保护判定保持不变（platform 签名/essential/launcher/DO/PO 等仍不可停用）。

### 2027-01-01 更新（手写笔：新 OTA / 线刷包）

- 新 OTA：`PixelOS-17.0-20270101-UNOFFICIAL-dagu.zip`（2.67 GB）
  SHA256 `f199b0e14e0ae0d6cf5d029a8418ca47356dd191f68585a8dfea6d497840dafe`
- 新线刷 ISO：`dagu-pixelos17-fastboot.img`（≈ 5.7 GB）
  SHA256 `0c436f011c78728784c2684761c88bac180427b8de047d52b83aa3798480cce1`
- 相对 2026-12-30 版：**手写笔断触修复**（内核：原厂触控固件 + 16ms hover 去抖，快写/连笔不再断；内核 `3f3ff0b04`）
  + **手写笔电量显示**（设置→已连接的设备→手写笔、状态栏图标、「始终显示电量」开关、低电量阈值 5/10/15/20%、
  低电量/充电通知、桌面小部件、QS 磁贴；补丁 `patches/35/36/37`，PenSoc 独立仓库 `OldFishKog/PenSoc`）。
- 线刷包 images/ 新增可选 `boot_magisk_new.img`（保留 Magisk root 的 boot；默认 `boot.img` 无 root）。
- 已在设备 `ee03886b` 上实机验证：断触（Jnotes 快写/连笔）连续、电量/开关/阈值/小部件/QS/通知全部正常、`su` 正常。

### 2026-12-30 更新（新 OTA / 线刷包）

- 新 OTA：`PixelOS-17.0-20261230-UNOFFICIAL-dagu.zip`（2.66 GB）
  SHA256 `eef288afacc39f9479d5e90b5646b9adebf2b7c752f14c452f252d7ffa4ab7ac`
- 新线刷 ISO：`dagu-pixelos17-fastboot.img`（≈5.5 GB）
  SHA256 `9a60457b51484143297a293fa1d4bcbb5072eaba1691ffe43045e2de2920799c`
- 相对 2026-12-29 版：**新增「ZRAM 交换空间」开发者选项** + **用户 app「停用」按钮**；桌面模式开关保留。
- 相对 2026-12-30 初版（22:48，SHA `f38860…`）：修复 ZRAM 设置不生效的三个问题
  （sepolicy `swap_block_device`、默认属性、qcom post_boot 3GB 覆盖）；用户 app 增加「停用」。
  已在设备 `ee03886b` 上实机验证：设置 2GB → `SwapTotal=2097148 kB` ✓、重启保持 ✓、停用/启用 ✓。
- 免重编方案（Magisk 模块，默认 2GB、点「操作」循环切档）见 [magisk/README.md](magisk/README.md)。

## 快速开始

> 📖 **线刷教程**：[TUTORIAL.md](TUTORIAL.md)（含网盘文件说明、打开 IMG、一键脚本、手动命令、FAQ、桌面模式开关）
>
> 🛠️ **重新编译**：[REBUILD.md](REBUILD.md)（从 GitHub 重建源码树（固定 1239 项目快照）→ 补丁 → 专有 blob → 构建 → 打包 → 验证）


### 从 GitHub 重新编译的完整步骤（独立完整版见 [REBUILD.md](REBUILD.md)）

**仓库构成（都在 GitHub）**

| 组件 | 位置 |
|---|---|
| 内核 + Himax 固件 | `OldFishKog/android_kernel_xiaomi_sm8250` @ `dagu-24.0` |
| 设备树（dagu） | `OldFishKog/android_device_xiaomi_dagu` @ `lineage-24.0` |
| 设备树（sm8250-common） | `OldFishKog/android_device_xiaomi_sm8250-common` @ `dagu-24.0` |
| PenSoc 应用 | `OldFishKog/PenSoc` @ `main`（也见 `patches/37`） |
| frameworks/base、Settings、av、Connectivity、hardware/xiaomi 的改动 | 本仓库 `patches/`（上游保持 PixelOS/LineageOS 原样） |
| 文档 / 脚本 / local manifest / 线刷脚本 | 本仓库 |
| 源码快照（全部 1235 个项目的 commit SHA） | `local_manifests/manifest-snapshot-20270101.xml` |

**步骤**

```bash
# 0. 环境：Linux x86_64，~250 GB 磁盘，16 GB+ 内存，已装 repo/git/JDK 等
#    （AOSP 源码可用清华镜像加速：git config --global url."https://mirrors.tuna.tsinghua.edu.cn/git/AOSP/".insteadOf https://android.googlesource.com/）

# 1. 同步源码树
#    方式 A（推荐，与 2027-01-01 构建完全一致）：用本仓库的源码快照 manifest（1239 个项目全部固定 SHA，
#    含 OldFishKog 的 dagu/sm8250-common/kernel/PenSoc；github 远端已写成绝对 URL）：
repo init -u https://github.com/OldFishKog/dagu-pixelos17.git -b main -m local_manifests/manifest-snapshot-20270101.xml
repo sync -c -j8        # 首次约 1–2 小时（约 200 GB）
#    方式 B（跟随上游最新）：repo init PixelOS manifest 后把 dagu 仓库手动克隆到对应路径
#      repo init -u https://github.com/PixelOS-AOSP/android_manifest.git -b seventeen-qpr2
#      repo sync -c -j8
#      git clone https://github.com/OldFishKog/android_device_xiaomi_dagu.git        device/xiaomi/dagu
#      git clone https://github.com/OldFishKog/android_device_xiaomi_sm8250-common.git device/xiaomi/sm8250-common
#      git clone https://github.com/OldFishKog/android_kernel_xiaomi_sm8250.git      kernel/xiaomi/sm8250
#      git clone https://github.com/OldFishKog/PenSoc.git                            packages/apps/PenSoc
#      （旧的 local_manifests/dagu.xml 也可用于把它们交给 repo 管理，配置本地 manifest 后 repo sync）

# 2. 应用补丁（上游仓库的改动；见 patches/README.md）
#    脚本会自动跳过已应用的补丁，可重复运行：
./scripts/apply-patches.sh /mnt/pixelOS
#    手工做法（按顺序）：
#      packages/modules/Connectivity: 10、11
#      frameworks/av: 12
#      frameworks/base: 30、31(--include='core/*')、35
#      packages/apps/Settings: 31(--include='src/*')、32(--include='res/*' --include='src/*')、34、36
#      packages/apps/PenSoc: 37（或 git clone https://github.com/OldFishKog/PenSoc.git packages/apps/PenSoc）
#      hardware/xiaomi: 38（可选，移除 RemoteButtons/红外 app）
#    注意：20/21/22 与 32/33 中属于 device/xiaomi/dagu、sm8250-common 的改动已在 OldFishKog 设备树仓库里，勿重复应用。

# 3. 手写笔 Proprietary blobs（vendor/xiaomi，约 906 MB，**不在 GitHub 上**）
#    二选一：
#    a) 解压备份（发布包同目录提供 vendor_xiaomi-blobs.tar.zst）：
#         tar --zstd -xf vendor_xiaomi-blobs.tar.zst -C .        # 得到 vendor/xiaomi/{dagu,sm8250-common}
#    b) 从原厂 MIUI 镜像重新提取（需要 stock 镜像：dagu-backup-original/ 里的 vendor_a.img 等，
#       或完整 MIUI ROM）：
#         cd device/xiaomi/dagu && ./extract-files.py --help      # 见工具说明，输出到 vendor/xiaomi/dagu
#         cd device/xiaomi/sm8250-common && ./extract-files.py    # 输出到 vendor/xiaomi/sm8250-common

# 4. 构建（产物在 out/target/product/dagu/，out 可软链到其它盘）
ln -s /path/to/big-disk/pixelos-out out
./scripts/build-pixelos.sh bacon          # = source build/envsetup.sh; breakfast dagu; make bacon -j8
# 或手动： source build/envsetup.sh && lunch custom_dagu-cp4a-userdebug && make bacon -j8
# 首次完整编译约 1–2 小时；仅改内核/框架时为增量（几分钟~20 分钟）。

# 5. 打包线刷包（可选）
#    fastboot/ 目录 + out/*.img 组成线刷包；ISO 用 xorriso 生成（-V dagu-pixelos17-fastboot，根目录 dagu-pixelos17-fastboot/）
#    OTA = out/target/product/dagu/custom_dagu-ota.zip

# 6. 刷机（必须重新格式化 userdata，见 FLASH.md）
./scripts/final-flash.sh
```

### 不在 GitHub 上的东西（删本地数据前请保留）

| 项目 | 位置 / 说明 |
|---|---|
| `vendor/xiaomi`（906 MB 专有 blob） | 已打包为 `vendor_xiaomi-blobs.tar.zst` 放在发布目录（`dagu-pixelos17-release-20270101/`）；也可用原厂镜像重新提取 |
| 发布包（OTA / 线刷 ISO） | `dagu-pixelos17-release-20270101/`（及上一版 `dagu-pixelos17-release-20261229/`） |
| 原厂 MIUI 镜像（提取 blob / 回滚用） | `dagu-backup-original/`（boot/system/vendor/vbmeta 等，2 GB） |
| 刷机工具脚本 | `fastboot/flash_all.sh/.bat`、`scripts/`（已在仓库） |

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
