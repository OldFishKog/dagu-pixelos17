# PixelOS 17 QPR2 (custom_dagu) 启动失败 — 最终结论与修复报告

最后更新：2026-12-29 10:47
状态：**已修复，可正常启动**（`sys.boot_completed=1`，Setup Wizard 显示，无 crash；v19 调试版验证 + v20 干净版验证中）。

---

## 一、结论（3 个根因 + 1 项必须的刷机操作）

原始问题 `enablefilecrypto_failed`（init 重启到 recovery 循环）只是**第一层**；逐层修复后依次暴露出
netd 崩溃循环、system_server 启动崩溃。全部根因与修复如下：

### 根因 1（原始 `enablefilecrypto_failed`）：/data 的 f2fs 没有 `encrypt` 特性

- 现象：`vdc cryptfs enablefilecrypto` 失败 → init `reboot_on_failure` → 重启到 recovery
  （`/tmp/recovery.log` 里 `--reason=enablefilecrypto_failed`）。
- 真因：`system/vold/KeyUtil.cpp installKey()` → `ioctl(FS_IOC_ADD_ENCRYPTION_KEY)` 在 /data 上返回
  **EOPNOTSUPP**：
  ```
  E vold : Failed to install fscrypt key to /data: Operation not supported on transport endpoint
  ```
  内核 `fs/f2fs/file.c` `f2fs_ioc_add_encryption_key()`：
  ```c
  if (!f2fs_sb_has_encrypt(F2FS_I_SB(file_inode(filp))))
      return -EOPNOTSUPP;
  ```
  即 **/data 文件系统在格式化时没有带上 f2fs 的 `encrypt` 特性位**（`F2FS_FEATURE_ENCRYPT 0x0001`）。
  FBE 本身、keymaster/km_compat、fscrypt v2 都是好的（之前怀疑的 TEE/wrapped-key 方向不成立）。
- 修复（**刷机时必做**）：用带 `encrypt` 特性的参数重新格式化 userdata：
  - `fastboot format userdata`（host fastboot 用 `make_f2fs -g android` 生成镜像，
    `-g android` 会 `c.feature |= F2FS_FEATURE_ENCRYPT`）；
  - 或 recovery 中 `make_f2fs -g android /dev/block/by-name/userdata`。
  - 格式化后 `vold` 日志出现 `Installed fscrypt key with ref ... to /data`、`fscrypt_init_user0` 完成。
  - 我们的 `final-flash.sh` 已包含 `fastboot format userdata`。
- 备注：为什么设备上 /data 会缺 encrypt 特性（可能由历史刷机/某些格式化工具导致）未能溯到源头；
  只要格式化时用 `make_f2fs -g android` 就能保证特性位正确。

### 根因 2（netd 崩溃循环，让系统停在 logo/反复重启）：26Q4 的 BPF 要求超出 4.19 内核

- 现象：netd 启动即 SIGABRT，`onrestart restart zygote` → zygote/netd 互相重启的崩溃循环。
- 真因（两层）：
  1. `packages/modules/Connectivity/bpf/netd/BpfHandler.cpp`：
     - 26Q4（`isAtLeast26Q4`）**无条件**要求 `prog_netd_sockops_prog`（attach + `queryProgram`）；
       但该程序只在 **内核 ≥ 5.15** 定义
       （`DEFINE_BPF_PROG_KVER_RANGE(sockops, prog, AID_SYSTEM, 5_15, 6_1)`），
       本机 4.19（+ 设备树 `ro.bpf.kver_override=5.10.239`）永远加载不了
       → `attachProgramToCgroup` 失败 → `libnetd_updatable_init` `abort()`。
       （26Q2 时 sockops 只在 `isAtLeastKernelVersion(6,1)` 才要求，所以 LineageOS r1 能启动。）
     - `getsockoptTest()`：`SO_ANDROID_DROP_REASON` 是 5.10+ 选项；4.19 上 getsockopt 失败
       → 原代码 `abort()`。
  2. `packages/modules/Connectivity/bpf/loader/NetBpfLoad.cpp`：
     Android 25Q2/25Q4/26Q3/27Q2 的“最低内核版本”检查（5.4/5.10/5.15/6.1）直接 `return 6/7`
     → `bpfloader-failed`（v2 阶段观察到的现象）。放宽成 warning 后，兼容 4.19 的 BPF 程序
     （统计/xtbpf/cgroup 等）才能被加载，netd 才可用。
- 修复（已导出补丁）：
  - `11-fix-bpfhandler-old-kernel.diff`：sockops 程序不存在则跳过 attach 与 queryProgram；
    `getsockoptTest` 失败降级为 warning 返回。
  - `10-fix-netbpfload-kernel-version.diff`：4 条内核版本拒绝改为 `ALOGW` 继续。
- 结果：`netd: libnetd_updatable_init success`，netd 正常运行。

### 根因 3（system_server 启动崩溃）：CameraService 使用 4.19 binder 不支持的新特性

- 现象：system_server 在 `BiometricService` 构造时崩：
  ```
  Caused by: java.lang.IllegalStateException: Failed to register a camera service listener
  Caused by: android.os.ServiceSpecificException: ... Failed to initialize service listener: Function not implemented (-38)
  E CameraService: addListenerHelper: Failed to initialize service listener: Function not implemented (-38)
  ```
- 真因：`frameworks/av/services/camera/libcameraservice/CameraService.cpp`
  `ServiceListener::initialize()` 里 `remoteBinder->addFrozenStateChangeCallback(...)`
  依赖 Android 17 新增的 binder 驱动特性 `DriverFeature::FREEZE_NOTIFICATION`
  （`IPCThreadState::addFrozenStateChangeCallback` → `INVALID_OPERATION(-ENOSYS)`）。
  4.19 内核 binder 驱动没有该特性 → 注册 listener 失败 → BiometricService 崩 → system_server 崩。
- 修复（`12-fix-cameraservice-freeze-notification.diff`）：`addFrozenStateChangeCallback`
  失败时打 warning、放弃 freeze awareness、继续注册 listener。
- 结果：system_server 正常启动，`sys.boot_completed=1`。

### 另一项曾误导定位的问题（已还原，非产品缺陷）

调试早期把 `wait_for_prop` 全部改成“跳过等待”后，`perform_apex_config` 在 apexd 激活之前就执行，
`/apex/com.android.runtime/bin/linkerconfig` 还没挂载 → `GenerateLinkerConfiguration()` 失败 →
`/linkerconfig/ld.config.txt` 没生成 → **所有 apex 库找不到**（`libnetd_updatable.so`、
`libcom.android.tethering.connectivity_native.so` 等）→ netd/cnd/ims/ipacm/zygote 全崩，
制造了一个与根因 2/3 叠加的“假性崩溃循环”。恢复 `wait_for_prop` 原始语义后此问题消失。
**该改动不在最终版中。**

---

## 二、最终改动清单（保留）

| 文件 | 内容 | 类型 |
|---|---|---|
| `packages/modules/Connectivity/bpf/loader/NetBpfLoad.cpp` | 内核版本拒绝→警告 | 源码修复 |
| `packages/modules/Connectivity/bpf/netd/BpfHandler.cpp` | sockops 可选、getsockoptTest 失败非致命、sockops query 守卫 | 源码修复 |
| `frameworks/av/services/camera/libcameraservice/CameraService.cpp` | freeze-notification 失败容错 | 源码修复 |
| `device/xiaomi/sm8250-common/rootdir/etc/fstab_AB.qcom` | `fileencryption` 去掉 `+wrappedkey_v0`（raw key FBE；保守方案，见补丁说明） | 设备树适配 |
| `device/xiaomi/sm8250-common/kona.mk` | PixelOS 适配 | 设备树适配 |
| `device/xiaomi/dagu/*` | custom_dagu product/vintf 适配（新增目录） | 设备树适配 |
| （操作） | **`fastboot format userdata`** 使 /data 带 f2fs `encrypt` 特性 | 刷机步骤 |

补丁文件见 `patches/`（导出时间 10:46，全部调试代码已回退）。

## 三、已验证

调试版 v19（含上述修复 + 调试代码）：
- `sys.boot_completed=1`，`bootanim=stopped`；
- `com.google.android.pixel.setupwizard` 欢迎页正常显示（screencap 已验证 UI 渲染）；
- 256 个包、wifi enabled、电池 100%、surfaceflinger/zygote/system_server/netd/cameraserver/
  audioserver 全在、crash buffer 为空；
- logcat 中 `linkerconfig` 失败 / `prog_netd_sockops_prog` abort / camera `addListener` 失败 /
  `Fatal signal` 均为 0。

干净版 v20（回退全部调试代码，只留修复）：
- system adbd 正常拉起（`adb devices` 显示 `unauthorized`，需用户在设备上点“允许 USB 调试”授权），
  未再出现 enablefilecrypto 重启循环（说明 `ExecVdcRebootOnFailure` 抑制移除后 FBE 仍通过）。
- 待用户点授权后确认 `sys.boot_completed=1`。
- 完整 `bacon` 构建进行中（10:46 开始）。

## 四、残留/已知限制（非本次目标）

- **RIL/telephony**：`RILJ: IRadio <1.4 is no longer supported` — QPR2 的 telephony 框架不再支持
  很旧的 vendor radio HAL；电话/SIM 功能可能不可用（需 vendor RIL 升级，非启动阻塞）。
- **`citsensor-hal-1-1`** 在 init 日志出现 “exited 4 times in 4 minute”（vendor sensor HAL 重试）。
- **`android.hardware.audio.service`** 在调试期早期日志里出现过 `Binder threadpool cannot be shrunk
  after starting`（vendor audio HAL vs 新 libbinder）；最终 v19 启动后未见 crash，音频基本可用性
  未做逐项测试。
- **`wrappedkey_v0`** FBE：为降低风险保留 raw-key fstab；在 /data 带 encrypt 特性后，
  `+wrappedkey_v0` 是否也正常未复测（可作后续验证项）。
- `slot-unbootable:a` 会在多次启动失败后被 bootloader 置位；刷机脚本里已用 `--set-active=a` 清除。

## 五、刷机步骤（最终）

1. 设备进 fastboot（bootloader，黑底 FASTBOOT）。
2. 运行 `scripts/final-flash.sh`（见该脚本）：
   - `fastboot --set-active=a`
   - boot chain：`boot_a`、`dtbo_a`、`vendor_boot_a`、`vbmeta_a`、`vbmeta_system_a`
   - `fastboot reboot fastboot` → fastbootd：`system_a`（或 `super`）+ **`fastboot format userdata`**
   - `fastboot reboot`
3. 首次启动会进 PixelOS Setup Wizard；如需 adb：在设备上点“允许 USB 调试”。
4. 注意：fastbootd 里不要用 `fastboot getvar`（会挂住）；用 `fastboot devices` 第二列区分
   `fastboot`（bootloader）/`fastbootd`。

## 六、调试历程摘要（供参考）

| 版本 | 关键改动 | 结果 |
|---|---|---|
| 原版 | — | `enablefilecrypto_failed` → recovery |
| v1 | 抑制 `ExecVdcRebootOnFailure` 重启 | `set_policy_failed:/data/bootchart` → recovery |
| v2 | 再抑制 `make_dir` set_policy 重启 | `bpfloader-failed`（NetBpfLoad 内核检查） |
| v3 | 再抑制 `reboot_on_failure` | 卡 `wait_for_prop bpf.progs_loaded` |
| v4/v5 | 跳过 bpf wait；NetBpfLoad 放宽 | 挂起/无 USB |
| v6 | fstab raw-key、新 vendor_boot（adb secure=0、新 fstab）、boot ramdisk 新 fstab | 仍无 USB |
| v7 | 全部 `wait_for_prop` 跳过（后来证明引入了 linkerconfig 假问题） | 无 USB |
| v8/v9 | 加 stage log 到 /metadata | v9 查明：跑到 zygote/surfaceflinger，netd 崩溃循环 |
| v10/v11 | 试图用 logcat dump 抓日志（同步 fork 挂住 init）；`on boot` 强制 adbd | 仍无 USB |
| v12 | SELinux permissive 测试 | 仍崩（排除 SELinux） |
| v13 | 90s 看门狗自动 `reboot,recovery`；`exec_background` logcat | 看门狗生效（无需按键） |
| v14/v15 | 崩溃时 dump logcat+dmesg 到 /metadata；发现 /metadata 11MB 被 9.8MB stage log 塞满 | 清空间后成功抓到 logcat → 查明 netd/zygote 崩溃原因 |
| v16 | 恢复 `wait_for_prop` + enforcing；加崩溃日志 | 系统启动到 adbd/zygote/SystemServer；暴露 `libnetd_updatable_init` abort |
| v17 | BpfHandler sockops 可选 | netd 前进到 getsockoptTest |
| v18 | getsockoptTest 非致命、sockops query 守卫 | netd 起来；暴露 BiometricService/CameraService -ENOSYS |
| v19 | CameraService freeze 容错 | **`sys.boot_completed=1`，Setup Wizard 显示** |
| v20 | 回退全部调试代码（干净版） | adbd 正常；待授权确认 boot_completed |

## 七、环境信息

- 构建树：`/mnt/pixelOS`（PixelOS 17 QPR2，`PixelOS_dagu-17.2-20261228-1438`，
  fingerprint `Xiaomi/custom_dagu/dagu:17/CP4A.261205.010/eng:userdebug/test-keys`）。
- 内核：4.19.325-cip137-st21-perf-g318d096155e6；设备树 KernelSU 版本；`ro.bpf.kver_override=5.10.239`
  （`device/xiaomi/sm8250-common/product.prop`，LineageOS 遗留，保留）。
- 设备：`ee03886b`（dagu），slot a；TEE/keymaster 4.0（QTI）。
- 旧系统对照：LineageOS 24（Android 17, 26Q2）在 `dagu-lineageos24-fastboot/`，能正常启动。

---

## 八、最终验证（2026-12-29 11:14）

### 干净版 v20（回退全部调试代码）— 已验证
- 刷入 clean system（10:42 构建）→ 手动点“允许 USB 调试”授权后：
  - `sys.boot_completed=1`、`bootanim=stopped`、`zygote/netd= running`；
  - focused app = `com.google.android.apps.nexuslauncher/.NexusLauncherActivity`；
  - 256 个包、crash buffer 为空；
  - 截屏确认主屏幕（Pixel Launcher、时钟/日历小组件、Play 商店/Chrome/设置等）正常；
  - 用户已完成 Setup Wizard 并进入主屏幕（10:55 截屏验证）。
- 结论：移除全部调试 hack（stage log、watchdog、adbd 注入、sepolicy 规则、adb 免授权、
  init 失败重启抑制、wait_for_prop 跳过）后，系统仍能正常启动 —— 保留的 3 个修复足够。

### 最终完整构建（bacon）— 已成功并刷入验证
- `build-pixelos.sh bacon`：2026-12-29 10:45:53 → 11:09:21，`23m02.30s Build Succeeded: 554 steps`，
  产出 `custom_dagu-ota.zip`（2,665,090,451B, 11:08）、`super.img`（5,122,259,356B, 10:53）、
  clean `boot.img`/`vendor_boot.img`/`dtbo.img`/`vbmeta*.img`（10:52）。
- 11:10:34 刷入：clean boot chain（boot_a/dtbo_a/**vendor_boot_a**/vbmeta_a/vbmeta_system_a）
  + `super.img`（142s）→ 11:13:31 重启 → **11:14:16 `sys.boot_completed=1`**（约 45 秒）；
  - `bootanim=stopped`、`zygote/netd=running`、launcher focused、256 包、crash buffer 空、
    wifi enabled、/data（dm-44 f2fs）挂载正常、adb 授权保留（userdata 未清，锁屏正常显示）。
- 结论：**最终交付产物（super.img + clean boot chain + clean vendor_boot.img）已端到端验证通过**。

### 遗留
- 用户数据保留在 /data（加密密钥仍有效；之后如重刷仍需 `fastboot format userdata` 仅当 /data 缺 encrypt 特性时）。
- 已知限制见「四、残留/已知限制」。
