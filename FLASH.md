# Xiaomi Pad 5 Pro 12.4 (dagu) — PixelOS 17 QPR2 刷机教程

本包为 **小米平板 5 Pro 12.4（dagu，SM8250）** 的 PixelOS 17 QPR2 移植版 **fastboot 线刷包**。

> 刷机有风险，请先备份数据并确认已解锁 bootloader。仅适用于 dagu，刷入其它机型会变砖。

---

## 0. 重要前提（必读）

### ★ 必须重新格式化 userdata

本 ROM 的 FBE（文件级加密）依赖 `/data` 的 f2fs 文件系统带有 **`encrypt` 特性**。
如果 `/data` 是旧格式化（缺该特性），内核 `FS_IOC_ADD_ENCRYPTION_KEY` 会返回 `EOPNOTSUPP`
→ `installkey` 失败 → init 重启到 recovery（即原始 `enablefilecrypto_failed` 循环）。

**解决：刷机时执行 `fastboot format userdata`**（host fastboot 会用 `make_f2fs -g android` 生成镜像，
`-g android` 自动带 `encrypt` 特性）。`scripts/final-flash.sh` 已包含该步骤。

> **会清空用户数据**。如只更新系统（/data 已是本 ROM 格式化过、带 encrypt 特性），可跳过 format。

### 其它注意

- **fastbootd 里不要用 `fastboot getvar`**（会挂住）；用 `fastboot devices` 第二列区分
  `fastboot`（bootloader）/ `fastbootd`。
- 多次启动失败后 bootloader 可能把 slot a 标记为 `slot-unbootable:a:yes`（开机直接进 fastboot）。
  `fastboot --set-active=a` 可清除。
- 签名使用 AOSP testkey（userdebug 构建）。

---

## 1. 包内容

```
dagu-pixelos17-20261228/            （构建产物目录，见仓库 README）
├── custom_dagu-ota.zip             ← A/B OTA 完整包（2.66G）
├── PixelOS-17.2-20261229-UNOFFICIAL-dagu.zip  ← 同上（重命名）
├── super.img                       ← 动态分区（system+product+vendor+system_ext+odm）
├── boot.img / dtbo.img / vendor_boot.img / vbmeta.img / vbmeta_system.img
├── system.img / vendor.img / product.img / system_ext.img / odm.img
├── SHA256SUMS
└── scripts/
    ├── final-flash.sh              ← 自动刷机脚本（含 format userdata）
    └── final-build.sh              ← 复现构建
```

固件校验：`sha256sum -c SHA256SUMS`。

---

## 1.5 一键线刷（推荐）

> ✅ **已实机验证**（2026-12-29，本机 `bash flash_all.sh` 无 `--wipe` 跑通：boot/vbmeta 系列 + system/system_ext/product/vendor/odm 全部刷入，重启后 `boot_completed=1`，用户数据保留）。

线刷包目录 `dagu-pixelos17-fastboot/`（与 `images/`、`flash_all.sh`、`flash_all.bat`、`SHA256SUMS` 一起分发）：
脚本同仓库 `fastboot/flash_all.sh`、`fastboot/flash_all.bat`。

```bash
bash flash_all.sh --wipe    # 首次安装 / 换 ROM（会 fastboot format userdata，清用户数据）
bash flash_all.sh           # 仅更新系统（保留数据；/data 需已带 encrypt 特性）
```

Windows：`flash_all.bat --wipe` / `flash_all.bat`。

## 2. 刷机步骤（fastboot / bootloader）

1. 平板关机 → **长按电源键 10–12 秒** 强制重启 → 黑屏后立刻按住 **音量下 + 电源键** → 进 fastboot
   （黑底 `FASTBOOT` 界面，`fastboot devices` 显示 `fastboot`）。

2. 先刷 boot chain（bootloader）：

   ```bash
   fastboot --set-active=a
   fastboot flash boot_a boot.img
   fastboot flash dtbo_a dtbo.img
   fastboot flash vendor_boot_a vendor_boot.img
   fastboot flash vbmeta_a vbmeta.img
   fastboot flash vbmeta_system_a vbmeta_system.img
   ```

3. 进 fastbootd 并刷 super + **格式化 userdata**：

   ```bash
   fastboot reboot fastboot        # 进入 fastbootd（fastboot devices 显示 fastbootd）
   fastboot flash super super.img
   fastboot format userdata        # ★ 必须：带 encrypt 特性重新格式化 /data
   fastboot reboot
   ```

   或者直接执行仓库里的 `scripts/final-flash.sh`。

4. 首次启动约 40–60 秒：先显示 boot animation → **PixelOS Setup Wizard** → 主屏。
   若需 adb：在设备上点“允许 USB 调试”。

---

## 3. 常见问题

| 现象 | 原因 / 处理 |
|---|---|
| 重启到 recovery，`--reason=enablefilecrypto_failed` | /data 缺 f2fs encrypt 特性 → 执行 `fastboot format userdata` 后重刷 |
| 开机直接进 fastboot | slot 被标 `unbootable` → `fastboot --set-active=a` 后重启 |
| 卡 logo / 无 USB | 需要 bootloader 刷 `vendor_boot_a` 与 `boot_a`（本 ROM 的 boot chain 已修复 linkerconfig/netd/Camera 问题） |
| `fastboot getvar` 卡住 | fastbootd 不支持；回 bootloader 再用，或用 `fastboot devices` |
| adb 显示 `unauthorized` | 正常：在设备上点“允许 USB 调试”（或先在开发者选项里授权） |
| 打开 App 变成自由窗口 / 桌面模式 | 默认关闭。想启用：设置 → 系统 → 开发者选项 → 勾选「启用桌面版体验功能」→ 重启；关闭同理（取消勾选 → 重启）。见 `patches/31` |

## 4. 从源码构建（可选）

```bash
# PixelOS 17 QPR2 源码树，同步时使用 local_manifests/dagu.xml
repo init -u https://github.com/PixelOS-AOSP/android_manifest.git -b seventeen-qpr2
cp local_manifests/dagu.xml .repo/local_manifests/
repo sync -c -j8
# 应用 patches/ 中的补丁（详见 patches/README.md）
./scripts/final-build.sh          # = build-pixelos.sh bacon + 同步产物
```

构建环境：`/mnt/pixelOS`（Android 17.0.0_r2 / PixelOS QPR2，userdebug/test-keys）。
