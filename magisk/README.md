# dagu-zram — ZRAM 交换空间 Magisk 模块（小米平板 5 Pro 12.4 / dagu）

给 PixelOS 17 (dagu) 用的小模块：在 Magisk 里选择 **zram 交换空间**大小（关闭 / 1 / 2 / 3 / 4 GB），
选完**立即生效**，开机自动应用（不需要重编 ROM）。

## 安装（首次装完必须重启！）

> ⚠️ 装完模块要**重启**才会激活（Magisk 先放进 `modules_update`，重启后才移到 `modules`）。
> 没重启时模块是"待生效"状态：没有「操作」按钮、也删不掉。

1. 把 `dagu-zram-magisk.zip` 复制到平板（如 `/sdcard/Download/`）。
2. 打开 **Magisk** → 底部 **模块** → **从本地安装** → 选 `dagu-zram-magisk.zip` → 安装。
3. 重启平板（模块生效）。

## 使用

**方式 A（Magisk App，带键盘输入的菜单）**
Magisk → 模块 → **ZRAM 交换空间 (dagu)** → 点「**操作**」（▶）→ 出现菜单：
`1) 关闭  2) 1 GB  3) 2 GB  4) 3 GB  5) 4 GB  0) 退出` → 输入数字回车，立即生效。
（如果终端里没有键盘输入、或没有 tty，脚本会自动退化成"循环切换"：每点一次 0→1→2→3→4 GB 循环。）

**方式 B（终端 / adb，直接指定）**
```sh
su -c 'sh /data/adb/modules/dagu-zram/action.sh 2048'   # 2048 = 2 GB；0 = 关闭
```

**查看当前 swap**
```sh
su -c 'grep -E "SwapTotal|SwapFree" /proc/meminfo'
# 或不需要 root：adb shell cat /proc/meminfo | grep Swap
```
`SwapTotal` 显示 0 就是关闭，2048 MB 之类就是已启用。

> 首次安装后默认 **2 GB**（`size_mb=2048`）；想换大小在「操作」菜单里选，立即生效。
> 若「操作」菜单里输入没反应，脚本会退化成"循环切换"：每点一次 0→1→2→3→4 GB 循环。

## 说明

- 原理：`swapoff /dev/block/zram0` → `reset` → 设置 `disksize`（lz4 压缩）→ `mkswap` → `swapon`；
  关闭则 swapoff + reset。开机由 `service.sh` 在 `sys.boot_completed=1` 之后应用保存的值。
- 配置保存在 `/data/adb/modules/dagu-zram/size_mb`（0=关，1024/2048/3072/4096=MB），重装/重启保留。
- 与 ROM 自带 `init.dagu.rc` 的旧行为相容：原来开机只在 `boot_completed` 写了一次 `disksize=2GB` 却从不 swapon；
  本模块在其之后接管（`swapoff`→`reset`→按选择配置）。
- 卸载：Magisk → 模块 → 移除 → 重启（`uninstall.sh` 会 swapoff + reset）。
- 建议大小：5.6GB 内存的平板，**2–3 GB** 比较合适（1GB 效果小，4GB 占内存多）。
