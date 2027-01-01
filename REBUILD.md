# 从 GitHub 重新编译 dagu PixelOS 17 QPR2（重建教程）

> 对象：小米平板 5 Pro 12.4（`dagu`，SM8250 / 骁龙 870）PixelOS 17 QPR2（Android 17, API 37.2, 2026Q4）
> 基准构建：**2027-01-01**（含手写笔断触修复 + PenSoc 电量显示）
> 适用：删掉本地源码/构建产物后，只凭 GitHub 仓库 + 专有 blob 包重新编出同版本 OTA / 线刷包。

---

## 0. 前置条件

| 项 | 要求 |
|---|---|
| 系统 | Linux x86_64（Ubuntu 22.04+ 推荐；WSL2 亦可但较慢） |
| 磁盘 | **≥ 250 GB** 空闲（源码 ~200 GB + 构建 ~60 GB；`out` 可软链到其它盘） |
| 内存 | 16 GB 起（32 GB 更稳）；`make` 并发 `-j8` 左右 |
| 工具 | `git`、`repo`（Google repo launcher）、`python3`、`curl`、`unzip`、`zip`、`rsync`、`zstd`、`xorriso`（打包 ISO 用） |
| JDK / 工具链 | 无需额外装：AOSP 树内 `prebuilts/jdk/jdk21` 等自带 |
| 网络 | 需访问 GitHub + `android.googlesource.com`（或配置镜像） |

可选——加速 AOSP 拉取（本次构建曾用清华镜像，写进 `~/.gitconfig`）：

```bash
git config --global url."https://mirrors.tuna.tsinghua.edu.cn/git/AOSP/".insteadOf https://android.googlesource.com/
```

`repo` 工具首次使用：

```bash
mkdir -p ~/.local/bin && curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo > ~/.local/bin/repo
chmod +x ~/.local/bin/repo && export PATH="$HOME/.local/bin:$PATH"
```

---

## 1. GitHub 仓库清单

| 仓库 | 分支 | 2027-01-01 提交 | 内容 |
|---|---|---|---|
| [`OldFishKog/android_kernel_xiaomi_sm8250`](https://github.com/OldFishKog/android_kernel_xiaomi_sm8250) | `dagu-24.0` | `3f3ff0b04` | 4.19.325 内核：dagu 适配 + 键盘盖 + **手写笔修复**（原厂 Himax 固件 + 16ms hover 闪断去抖） |
| [`OldFishKog/android_device_xiaomi_dagu`](https://github.com/OldFishKog/android_device_xiaomi_dagu) | `lineage-24.0` | `77e32fc` | dagu 设备树：`custom_dagu` product、`pen-soc` daemon、sepolicy、default-permissions、zram |
| [`OldFishKog/android_device_xiaomi_sm8250-common`](https://github.com/OldFishKog/android_device_xiaomi_sm8250-common) | `dagu-24.0` | `549609f` | sm8250 公共设备树（fstab rawkey、按键、键盘盖、blob 提取脚本） |
| [`OldFishKog/PenSoc`](https://github.com/OldFishKog/PenSoc) | `main` | `52465eb` | 手写笔电量应用（MD3E 设置页 / 通知 / 小部件 / QS 磁贴） |
| [`OldFishKog/dagu-pixelos17`](https://github.com/OldFishKog/dagu-pixelos17)（本仓库） | `main` | `84743a4` | 文档、**manifest 快照**、补丁 `patches/`、构建/刷机脚本 `scripts/`、截图、`fastboot/` 脚本 |
| frameworks/base、Settings、frameworks/av、packages/modules/Connectivity、hardware/xiaomi | — | 上游 + 补丁 | 改动以 `patches/` 里的 `.diff` 提供，**不 fork 上游** |

> **不在 GitHub 上的只有两样**：① 专有 blob `vendor/xiaomi`（906 MB，见 §3）；② 发布二进制（OTA / 线刷 ISO，体积原因，走网盘）。

---

## 2. 同步源码树（约 200 GB，1–2 小时）

### 方式 A（推荐）：用本仓库的 manifest 快照，**1239 个项目全部固定 SHA**

```bash
mkdir -p ~/pixelos && cd ~/pixelos
repo init -u https://github.com/OldFishKog/dagu-pixelos17.git -b main \
          -m local_manifests/manifest-snapshot-20270101.xml
repo sync -c -j8
```

- 快照文件：`local_manifests/manifest-snapshot-20270101.xml`（由本次构建树 `repo manifest -r` 生成，含 OldFishKog 的 dagu / sm8250-common / kernel / PenSoc 四个项目，`github` 远端写成绝对 URL）。
- 同步后源码根部就是 `~/pixelos`（下称 `<TREE>`）；后续命令里的 `/mnt/pixelOS` 换成 `<TREE>` 即可。
- 如某些 AOSP 项目因网络失败，可 `repo sync -c -j8 --force-sync` 续传。

### 方式 B：跟随 PixelOS 上游最新（版本可能漂移）

```bash
repo init -u https://github.com/PixelOS-AOSP/android_manifest.git -b seventeen-qpr2
repo sync -c -j8
git clone https://github.com/OldFishKog/android_device_xiaomi_dagu.git         device/xiaomi/dagu
git clone https://github.com/OldFishKog/android_device_xiaomi_sm8250-common.git device/xiaomi/sm8250-common
git clone https://github.com/OldFishKog/android_kernel_xiaomi_sm8250.git       kernel/xiaomi/sm8250
git clone https://github.com/OldFishKog/PenSoc.git                             packages/apps/PenSoc
# 若希望 repo 管理这些仓库，可用本仓库 local_manifests/dagu.xml（复制到 .repo/local_manifests/ 后 repo sync）
```

> 提示：本次构建树里 dagu/sm8250-common/kernel/PenSoc 是**手动 clone** 的（未交给 repo 管理）；方式 A 的快照已把它们并进 manifest，最省事。

---

## 3. 专有 blob：`vendor/xiaomi`（906 MB，重建必需）

二选一：

**a) 用发布目录里的备份包（最省事）**

```bash
# dagu-pixelos17-release-20270101/vendor_xiaomi-blobs.tar.zst （431 MB，SHA256 见该目录 SHA256SUMS.txt）
tar --zstd -xf vendor_xiaomi-blobs.tar.zst -C <TREE>
# → <TREE>/vendor/xiaomi/{dagu,sm8250-common}/...
```

**b) 从原厂 MIUI 镜像重新提取**

需要原厂镜像（`dagu-backup-original/` 里的 `vendor_a.img`、`system_a_original.img` 等，或完整 dagu MIUI ROM）。两个设备树都带提取脚本：

```bash
cd <TREE>/device/xiaomi/dagu            && ./extract-files.py --help
cd <TREE>/device/xiaomi/sm8250-common   && ./extract-files.py
# 输出到 <TREE>/vendor/xiaomi/...（脚本会按 proprietary-files*.txt 生成 Android.bp / Android.mk / *-vendor.mk）
```

> 提取工具来自 LineageOS `tools/extract-utils`，需在完整源码树内运行。

---

## 4. 应用补丁

```bash
cd <TREE>
/path/to/dagu-pixelos17/scripts/apply-patches.sh <TREE>
```

脚本可重复运行（已应用的会跳过），失败会明确报出来。手工对照表：

| 补丁 | 应用到的仓库 | 说明 |
|---|---|---|
| `10-fix-netbpfload-kernel-version.diff` | `packages/modules/Connectivity` | 放宽 4.19 内核 BPF 版本检查 |
| `11-fix-bpfhandler-old-kernel.diff` | `packages/modules/Connectivity` | 4.19 缺 sockops 程序时跳过；`SO_ANDROID_DROP_REASON` 失败不 abort |
| `12-fix-cameraservice-freeze-notification.diff` | `frameworks/av` | 4.19 binder 无 FREEZE_NOTIFICATION → 注册失败不崩 |
| `30-frameworks-base-keyboard-cover.diff` | `frameworks/base` | 平板模式屏蔽键盘盖输入 |
| `31-desktop-mode-dev-option.diff` | `frameworks/base`（`--include='core/*'`）+ `packages/apps/Settings`（`--include='src/*'`） | 桌面模式开发者选项开关 |
| `32-zram-swap-settings.diff` | `packages/apps/Settings`（`--include='res/*' --include='src/*'`）；设备树部分已在 dagu 仓库 | ZRAM 大小设置项 |
| `33-zram-fixes-20261230.diff` | 设备树（已在 dagu 仓库，**无需应用**） | zram 三处修复记录 |
| `34-settings-disable-user-apps.diff` | `packages/apps/Settings` | 用户 app 也可「停用」 |
| `35-frameworks-base-stylus-battery.diff` | `frameworks/base` | 状态栏手写笔电量图标 |
| `36-settings-stylus-entry.diff` | `packages/apps/Settings` | 设置 → 已连接的设备 → 手写笔 入口 |
| `37-pensoc-app.diff` | 新建 `packages/apps/PenSoc` | 手写笔电量应用（也可直接 clone OldFishKog/PenSoc） |
| `38-hardware-xiaomi-remove-RemoteButtons.diff` | `hardware/xiaomi` | 可选：删除红外 RemoteButtons app（dagu 无红外） |
| `20/21/22` | 设备树（已在 dagu / sm8250-common 仓库，**无需应用**） | fstab rawkey、custom_dagu 适配 |

---

## 5. 构建

```bash
cd <TREE>
ln -s /path/to/big-disk/pixelos-out out       # 可选：out 放到大容量盘
source build/envsetup.sh
lunch custom_dagu-cp4a-userdebug
GOMEMLIMIT=8GiB GOGC=100 make bacon -j8       # 或 ./scripts/build-pixelos.sh bacon
```

- 产物：`out/target/product/dagu/{boot,dtbo,vendor_boot,vbmeta,vbmeta_system,system,system_ext,product,vendor,odm,super}.img` + `custom_dagu-ota.zip`
- 首次完整编译约 **1–2 小时**（Soong 分析 + 全量）；只改内核/boot 时增量约 **10–20 分钟**（新加文件会触发 Soong 重新分析，可能 50 分钟+）。
- 日志：`build.log`（`scripts/build-pixelos.sh` 自动写）。

---

## 6. 打包线刷包与 OTA

```bash
# 1) 线刷包目录（结构见 fastboot/README.md）
mkdir dagu-pixelos17-fastboot && cd dagu-pixelos17-fastboot
cp ../fastboot/flash_all.sh ../fastboot/flash_all.bat ../fastboot/TUTORIAL.md ../fastboot/README.md .
cp /path/to/dagu-pixelos17-release-20270101/vendor_xiaomi-blobs.tar.zst .   # 可选：随包带 blob 备份
mkdir images
for f in boot dtbo odm product system system_ext vendor vendor_boot vbmeta vbmeta_system; do
  cp <TREE>/out/target/product/dagu/$f.img images/; done
# 可选：保留 Magisk root 的 boot（用 Magisk 修补当前 boot 后放进来）
( cd images && sha256sum *.img ) > SHA256SUMS

# 2) 打包成 ISO（与发布版同构：ISO 根下 dagu-pixelos17-fastboot/ 目录）
xorriso -as mkisofs -o dagu-pixelos17-fastboot.img -V "dagu-pixelos17-fastboot" \
        -J -joliet-long -R -iso-level 3 -l -graft-points dagu-pixelos17-fastboot=$PWD

# 3) OTA
cp <TREE>/out/target/product/dagu/custom_dagu-ota.zip PixelOS-17.0-YYYYMMDD-UNOFFICIAL-dagu.zip
```

刷机：`bash flash_all.sh --wipe`（首次/换 ROM，会 `format userdata`）或 `bash flash_all.sh`（保留数据）——见 [FLASH.md](FLASH.md) / [TUTORIAL.md](TUTORIAL.md)。

---

## 7. 构建后验证清单

```bash
adb shell 'getprop sys.boot_completed; uname -a; su -c id'
# 内核应为 4.19.325-…-g05c2de73d6c0-dirty（原厂 Himax 固件 + 16ms 去抖）
adb shell 'su -c "dmesg | grep -E \"Himax|HXTP\" | grep -E \"FW_VER|Need update|TP upgrade OK\" | head"'
#   → himax_auto_update_check: Need update → i_update_FW: TP upgrade OK（开机自动把触控 IC 固件刷回原厂）
adb shell 'getprop persist.sys.pen_soc; settings get system pen_always_show_battery; settings get system pen_low_battery_threshold'
#   → 0–100 / 0（仅吸附充电时显示）或 1（常显）/ 15（默认阈值）
adb shell 'ps -AZ | grep pen-soc'          # u:r:pen_soc:s0
```

手写笔验证（Jnotes）：慢写一行「一」+ 快写多行「一」+「好」→ 笔画应连续、不碎成点；设置→已连接的设备→手写笔页面、状态栏图标、小部件、QS、低电量通知正常。

---

## 8. 常见问题 / 坑

| 现象 | 处理 |
|---|---|
| 刷完卡开机 / 进 recovery（`enablefilecrypto_failed`） | `/data` 的 f2fs 缺 `encrypt` 特性：必须 `fastboot format userdata`（`flash_all.sh --wipe`） |
| `repo sync` 卡住 / 个别项目失败 | 续传 `repo sync -c -j8 --force-sync`；或改用清华镜像（见 §0） |
| 打补丁报「补丁未应用」 | 用 `scripts/apply-patches.sh`（自动跳过已应用）；手工应用注意 `--include`（见 §4 表） |
| `repo init` 报 manifest 找不到 | 确认用了 `-m local_manifests/manifest-snapshot-20270101.xml` 且 `-b main` |
| 构建空间不足 | 把 `out` 软链到大盘；清理 `out/soong/.intermediates` 可省空间但会变慢 |
| 想改回「新固件 + pen_mode 映射」的手写笔方案 | 内核提交 `4b040464f`（`git revert` 掉 `05c2de73d`、`3f3ff0b04` 即可）；实测快写会截断，不推荐 |
| 触控 IC 固件被意外升级 | 开机时驱动会自动比对并刷回（`himax_auto_update_check: Need update`）；`/proc/android_touch/debug` 不要乱写 |

---

## 9. 2027-01-01 构建记录

- 内核：`4b040464f`（新固件+pen_mode）→ `05c2de73d`（回退）→ **`3f3ff0b04`（原厂固件 + 16ms hover 闪烁去抖）**
- 设备树：`77e32fc`（dagu）、`549609f`（sm8250-common）
- PenSoc：`52465eb`；frameworks/base+Settings+av+Connectivity+hardware/xiaomi 改动 = `patches/10–38`
- OTA：`PixelOS-17.0-20270101-UNOFFICIAL-dagu.zip`（2.67 GB，SHA256 `f199b0e14e0ae0d6cf5d029a8418ca47356dd191f68585a8dfea6d497840dafe`）
- 线刷 ISO：`dagu-pixelos17-fastboot.img`（5.69 GB，SHA256 `0c436f011c78728784c2684761c88bac180427b8de047d52b83aa3798480cce1`），内含 11 个镜像（含可选 `boot_magisk_new.img`）
- 专有 blob 包：`vendor_xiaomi-blobs.tar.zst`（431 MB，SHA256 `a4f40afc523a8f7c54d69da2a2f5da412ba5b6bbf6fd848d3ac956189ef0f4fb`）
- 实机验证设备：`ee03886b`（`boot_a`，Magisk root 保留）

---

## 10. 说明

- 本仓库只含源码改动、补丁、脚本、文档、截图；**不含** MIUI 专有二进制（`vendor/xiaomi` 请用发布目录的 blob 包，或从自有原厂镜像提取）与 OTA/ISO 二进制。
- 补丁的详细说明见 [`patches/README.md`](patches/README.md)；刷机细节见 [`FLASH.md`](FLASH.md) 与 [`TUTORIAL.md`](TUTORIAL.md)。
