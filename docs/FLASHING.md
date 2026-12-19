# 刷入指南（FLASHING）

适用设备：**小米 10S / Xiaomi Mi 10S（代号 thyme，型号 M2102J2SC，SoC SM8250-AC）**。
**不要**刷到小米 10 / 10 Pro / 10T（umi / cmi / elish 等）——分区布局、传感器、音频、屏幕都不同。

> 刷机有风险。请先备份、确认 BL 解锁、保持电量 >50%，并通读本页。
> 关键警告：**绝不要** `fastboot flash persist`、`modemst1`、`modemst2`、`fsg`、`fsc`——会永久丢失校准/基带数据。
> 刷 `userdata` 会**清空手机上的所有用户数据**（包括现有 Ubuntu rootfs）。

---

## 1. 前置条件

1. **设备**：小米 10S（thyme / M2102J2SC），**Bootloader 已解锁**（`fastboot getvar unlocked` 显示 `yes`）。
2. **底层固件**：设备需已经刷过 **HyperOS 2.0.206**（`OS2.0.206.0.VOBCNXM`）或兼容的小米官方固件（xbl/abl/tz/hyp/modem/dsp/dtbo 等）。
   - 本包只刷 `boot / vendor_boot / dtbo / vbmeta / userdata`，**不刷** 基带/固件分区。
   - 如果设备还是旧 MIUI/其他版本，请先用小米官方线刷包刷到 HyperOS 2.0.206，再刷本包。
3. **Rootfs / 镜像**：本仓库 GitHub Releases 的 `xiaomi-thyme-ubuntu-v1.0.0` 资产（见下方“Release 文件”）。
4. **主机**：Linux（推荐）或 Windows/WSL，安装 Android platform-tools（`fastboot`）。
5. **备份**：至少备份 `userdata` 中需要的数据；如果你有 TWRP/root 备份，备份 `persist`、`modemst1/2`、`fsg`、`fsc`（**只备份，不要乱刷**）。
6. **数据线**：能稳定传输数据的 USB 线；刷机时不要拔线、不要切屏。

检查连接：

```sh
fastboot devices
# 应输出类似：<序列号>	fastboot
fastboot getvar current-slot     # 当前槽位，常见 a 或 b
```

进入 fastboot：关机后按住 **音量下 + 电源**，出现 fastboot 界面/兔子图标后松手。
（如果系统能启动：`adb reboot bootloader` 或 `sudo reboot -f` 不适用；直接用按键最稳。）

---

## 2. Release 文件

每个 Release 里包含（具体以资产列表为准）：

```
boot.img                     稳定启动镜像（boot-thyme-2ch：HBM/音频2ch/显示）
vendor_boot.img              稳定 vendor_boot（boost4500：CS35L41 BOOST4500）
dtbo.img                     no-op DTBO（2c20ae50…）
vbmeta.img                   HyperOS 2.0.206 原始 vbmeta（刷入时关闭 verity/verification）
vbmeta_system.img            HyperOS 2.0.206 原始 vbmeta_system
rootfs.simg.zst.part-aa      rootfs sparse 镜像 zstd 压缩分卷（多卷）
rootfs.simg.zst.part-ab
...
SHA256SUMS                   所有文件校验（刷前必查）
flash.sh                     一键刷入脚本
FLASHING.md                  本文件
KNOWN-ISSUES.md              已修/未修 bug
experimental/boot-sensors.img          实验性传感器内核（sensors-heap4）
experimental/vendor_boot-sensors.img   实验性传感器 vendor_boot（sensorpower）
```

> **镜像很大**（rootfs sparse 约 4.4GB，压缩后分卷）；GitHub Release 单文件限制 2GB，所以 rootfs 会按 1.8GB 左右分卷。

### 2.1 解压 rootfs 分卷

```sh
# 在解压后的 release 目录里
cat rootfs.simg.zst.part-* | zstd -d -T0 -o rootfs.simg
# 如果分卷命名是 .zst.part-aa 等，同样用通配符按字典序拼接
sha256sum -c SHA256SUMS
```

`rootfs.simg` 是 **sparse 镜像**（Android sparse image）；`fastboot flash userdata rootfs.simg` 可直接刷（fastboot 支持 sparse）。

### 2.2 校验

```sh
sha256sum -c SHA256SUMS
```
所有文件必须 `OK`；任一失败都不要刷，重新下载。

---

## 3. 刷入（推荐：脚本）

`flash.sh` 默认只刷启动链（**不碰 userdata**）；首次安装/重装 rootfs 必须加 `--rootfs`（**会清空 userdata**）。

```sh
chmod +x flash.sh

# 先只看命令计划，不实际刷（建议先跑）
./flash.sh --dry-run

# 仅更新启动链（保留现有数据/rootfs）
./flash.sh --confirm

# 首次安装 / 重装（清空 userdata，写入 Ubuntu rootfs）
./flash.sh --rootfs --confirm

# 实验性传感器启动链（传感器仍未修好，见 KNOWN-ISSUES）
./flash.sh --experimental-sensors --rootfs --confirm
```

脚本会按顺序执行（以 A 槽为例）：

```sh
fastboot --disable-verity --disable-verification flash vbmeta_a vbmeta.img
fastboot --disable-verity --disable-verification flash vbmeta_system_a vbmeta_system.img
fastboot flash boot_a boot.img
fastboot flash vendor_boot_a vendor_boot.img
fastboot flash dtbo_a dtbo.img
fastboot flash userdata rootfs.simg      # 仅 --rootfs
fastboot --set-active=a
fastboot reboot
```

> 为什么必须刷 `vbmeta` 并加 `--disable-verity --disable-verification`？
> 我们的内核/initramfs 是自编译的、未用小米私钥签名；不关闭 AVB 校验会拒绝启动。
> `vbmeta.img` / `vbmeta_system.img` 来自 HyperOS 2.0.206；如果你已经刷过该固件，也可以直接使用你从自己设备/ROM 提取的同版本 vbmeta。
> **不要**跳过 `--disable-verity --disable-verification`；也不要在没有 vbmeta 的情况下只刷 boot（除非你之前已经关闭过验证）。

### 3.1 手动命令（不用脚本 / Windows）

Windows 下用官方 platform-tools 的 `fastboot.exe`，命令与上面相同（把 `./flash.sh` 替换为逐条执行）：

```bat
fastboot --disable-verity --disable-verification flash vbmeta_a vbmeta.img
fastboot --disable-verity --disable-verification flash vbmeta_system_a vbmeta_system.img
fastboot flash boot_a boot.img
fastboot flash vendor_boot_a vendor_boot.img
fastboot flash dtbo_a dtbo.img
fastboot flash userdata rootfs.simg
fastboot --set-active=a
fastboot reboot
```

想刷到 B 槽：把 `_a` 改为 `_b`、`--set-active=b`（如果 B 槽有旧的 Ubuntu/其他系统，建议先确认；**只刷 A 槽并 `--set-active=a` 最简单**）。

### 3.2 稳定链 vs 实验性传感器链

| 链 | boot | vendor_boot | 说明 |
|---|---|---|---|
| **稳定（默认）** | `boot.img`（boot-thyme-2ch） | `vendor_boot.img`（boost4500） | HBM、2ch S16 音频、显示、触控、GPU 670；**不加载传感器供电/fastrpc 内存**；推荐日常使用 |
| **实验性传感器** | `experimental/boot-sensors.img`（sensors-heap4） | `experimental/vendor_boot-sensors.img`（sensorpower） | 额外包含 fastrpc 32MB CMA、SLPI 内存/VMID、LDO always-on、HW platform/soc_id；GPU/音频/显示与稳定链相同。**陀螺仪/加速度仍未修好**（当前卡在 SEE I2C timeout） |

> 两条链共用同一个 `dtbo.img`。
> 稳定链已经足够日常使用；如果你想参与/继续调传感器，可刷实验链并阅读 [KNOWN-ISSUES](KNOWN-ISSUES.md)。

---

## 4. 首次开机

1. `fastboot reboot` 后等待 **1–2 分钟**（首次启动会扩展 rootfs、生成 SSH host key、启动 GDM）。
2. GDM 会自动登录用户 **`thyme`**（密码：**`thyme`**）。
   - **请立刻修改密码**：终端 `passwd`。
   - root 权限：`sudo -i`。
3. 连接 WiFi：
   - GNOME 设置 → Wi-Fi → 选择 SSID；或
   - `nmcli device wifi connect "<SSID>" password "<密码>"`。
4. 网络 / SSH（可选）：
   - USB 网卡：`usb0` 地址 `10.55.0.1/24`（主机侧通常 `10.55.0.2`）；`ssh thyme@10.55.0.1`。
   - WiFi：`ip -4 addr` 查看 IP；`ssh thyme@<IP>`。
   - 首次启动会执行 `ssh-keygen -A` 生成主机密钥（镜像内**不含**任何主机私钥）。
5. 电源/性能：
   - `thyme-gpu-perf.service` 开机锁 GPU 670MHz（`/sys/class/devfreq/3d00000.gpu/cur_freq` 应为 670000000）。
   - HBM 由 `thyme-hbm.service` 设置（`hbm_mode=1`、`ctl_display=0x28`）。
   - 音频由 `thyme-audio.service` + 用户登录自动启动的 `thyme-volume.desktop` 设置（16/780）。

---

## 5. 数据、备份与回滚

### 5.1 刷机是否会清数据？

| 操作 | userdata | 说明 |
|---|---|---|
| 仅 `./flash.sh --confirm` | **保留** | 只刷 boot/vendor_boot/dtbo/vbmeta；已有 rootfs 与数据保留（适合更新启动链） |
| `./flash.sh --rootfs --confirm` | **清空** | 写入新 rootfs；所有用户文件/设置/浏览器数据都会丢失 |
| 手动 `fastboot flash userdata rootfs.simg` | **清空** | 同上 |

### 5.2 备份

- 照片/文档：开机时拷到电脑/云；或 `tar` 打包 `/home/thyme`（排除 `.cache`）。
- 想保留系统状态：root 下 `dd if=/dev/block/by-name/userdata`（很大，12GB 区域），恢复到新设备需同样分区布局。
- 基带/校准：`persist`、`modemst1`、`modemst2`、`fsg`、`fsc` **只读备份**，不要格式化和乱刷。

### 5.3 回滚到原厂 / 救砖

- 最稳的回滚是**小米官方线刷包**（HyperOS/MIUI 对应 thyme 的 fastboot ROM），用 MiFlash / 官方脚本刷回；**不要**勾选“全部删除并锁定”（会重新锁 BL 并清数据）。
- 若只是启动链坏了：进 fastboot 后可以单独重刷 stock `boot`/`vendor_boot`/`dtbo`/`vbmeta`，或直接刷回本包 A/B 槽。
- 进不了 fastboot：长按电源 10 秒强制重启；关机后音量下+电源；仍不行则需 EDL/售后（谨慎）。
- **不要**刷 `devinfo` 或改回 BL 锁定状态，除非你清楚后果。

### 5.4 常见问题

| 现象 | 处理 |
|---|---|
| `fastboot` 找不到设备 | 换 USB 2.0 线/口；Windows 装驱动；`fastboot devices`；重进 fastboot；设备管理器看是否未知设备 |
| 卡在开机动画/黑屏无反应 | 长按电源 10 秒强制重启；进 fastboot 重新刷 boot/vendor_boot/dtbo/vbmeta；确认固件是 HyperOS 2.0.206 |
| 触屏不跟手/缩放错位 | 关闭 GNOME 分数缩放：设置 → 显示 → 缩放 100% 或 200%（不要 125%/150%）；或 `gsettings set org.gnome.mutter experimental-features "[]"` |
| 没声音/声音小 | 检查 `amixer -c 0 cget name="L Analog PCM Volume"`（应为 16）、`L Digital PCM Volume`（780）、`L PCM Source`（0）；确认 `thyme-audio.service` 正常；重新登录触发 autostart；检查耳机/扬声器路由 |
| 没 WiFi | `nmcli device status`；确认连的是 2.4/5GHz；`rfkill list`；`sudo modprobe ath11k`（如需要）；看 `dmesg` |
| SSH 连不上 | USB 用 `10.55.0.1`；WiFi 看 `ip -4 addr`；`systemctl status ssh`；首次启动是否生成 host key（`ls /etc/ssh/ssh_host_*`） |
| 屏幕亮度/闪烁 | HBM 服务是否运行：`systemctl status thyme-hbm`；`cat /sys/class/.../hbm_mode`；确认刷的是本包 dtbo/boot（CABC/HBM 补丁） |
| 传感器 | **当前不可用**（见 KNOWN-ISSUES）；服务默认关闭。`thyme-slpi`/`thyme-hexagonrpcd-sdsp` 默认未启用，不要期待 `monitor-sensor` 有数据 |
| 日志 | `journalctl -b -p err`；`dmesg`；`systemctl --failed`；`thyme-device-check`（若已安装 `device-check.sh`） |

---

## 6. 验证刷入是否成功

```sh
# 用户/系统
cat /etc/os-release            # Ubuntu 24.04.5 LTS
uname -r                       # 7.2.0-rc5-sm8250-modem
cat /proc/cmdline              # 包含 root=LABEL=ubuntu-rootfs 等

# 显示/触控
cat /sys/class/backlight/*/brightness 2>/dev/null
ls /sys/bus/i2c/devices/ | grep 13-0049   # FTS 触屏

# 音频
amixer -c 0 cget name="L Analog PCM Volume"
amixer -c 0 cget name="L Digital PCM Volume"

# GPU
cat /sys/class/devfreq/3d00000.gpu/cur_freq   # 670000000
glxinfo -B 2>/dev/null | grep -E 'renderer|OpenGL version'
vulkaninfo --summary 2>/dev/null | grep -E 'deviceName|driverName'

# HBM
find /sys/devices -name hbm_mode -exec sh -c 'echo "$1=$(cat "$1")"' _ {} \;

# 摄像头（可选）
thyme-camera-capture 1   # 或 cam -c 3 --capture=5
```

---

## 7. 刷机安全清单（Checklist）

- [ ] 确认型号是 **thyme / M2102J2SC**，不是 umi/cmi/elish
- [ ] BL 已解锁；已刷 HyperOS 2.0.206
- [ ] 已备份需要的数据（`userdata` 会被清空）
- [ ] 已校验 Release 的 `SHA256SUMS`
- [ ] 知道 `persist / modemst1 / modemst2 / fsg / fsc` **不能刷**
- [ ] 电量 >50%，USB 线稳定
- [ ] 刷完 `--set-active=a` 再 `reboot`
- [ ] 首次开机后立刻改密码（`passwd`）
