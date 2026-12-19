# Xiaomi 10S (thyme) · Ubuntu 24.04 GNOME 触屏桌面

把 **小米 10S（thyme / M2102J2SC，SM8250-AC）** 跑成一台日常可用的 Ubuntu 桌面：
主线 Linux 内核 + Ubuntu 24.04.5 LTS + GNOME 46 + systemd，保留手机形态（触屏、90Hz AMOLED、扬声器、WiFi、蓝牙、USB、摄像头），可接 OTG 键鼠 / 蓝牙键鼠。

> **状态（v1.0.0，2026-12-20）**：显示/触控/扬声器/摄像头/WiFi/蓝牙/USB/OTG/电池/挂起已真机验证；
> **陀螺仪+加速度尚未修好**（见 [KNOWN-ISSUES](docs/KNOWN-ISSUES.md)）；**GPU 跑“毒蘑菇”基准仍很慢**（已定位为重度片元着色器把 Adreno 650 跑满，不是频率/配置错误）。
> 本仓库：<https://github.com/Xiaoheibbb/xiaomi-thyme-ubuntu> · **可刷镜像在 [Releases v1.0.0](https://github.com/Xiaoheibbb/xiaomi-thyme-ubuntu/releases/tag/v1.0.0)**。
>
> 本仓库不含任何个人数据、WiFi 密码、SSH 私钥或浏览器配置；镜像已清理主机密钥/machine-id/用户主目录，首次开机会重新生成 SSH host key。

## ✅ 已修复 / 已验证（v1.0.0）

| 模块 | 状态 | 说明 |
|---|---|---|
| 启动链 | ✅ | 主线 `7.2.0-rc5-sm8250-modem`，A/B 槽 A，initramfs 内置显示/触控/固件；冷/热启动正常 |
| 显示 | ✅ | 1080×2340 @ 90Hz DSI；**HBM 800nit（ctl_display 0x28）**、CABC 关闭、无闪烁；用户已确认“屏幕十分完美” |
| 触控 | ✅ | FTS 触屏；**关闭 GNOME 分数缩放**后触控正常 |
| 扬声器 | ✅ | **2ch S16_LE + ASP + Analog PCM Volume=16 + Digital PCM Volume=780 + BOOST4500**；用户已确认音量可接受 |
| 麦克风 | ✅ | WCD938x 采集链路可用（`audio-setup.sh --mic` / `thyme-audio` 工具） |
| 摄像头 | ✅ | libcamera 0.7 + qcam + `thyme-camera-capture`；拍照/采集已验证（`cam -c 3 --capture=5`，3000×2256） |
| 电池 / 充电 | ✅ | UPower / 电量显示 / 充电状态 |
| 挂起 / 电源键 / 底座 | ✅ | 电源键锁屏/休眠、底座模式修复 |
| 网络 | ✅ | WiFi 5GHz HE（~1200Mbps）、NetworkManager、systemd-resolved |
| 蓝牙 | ✅ | 控制器上电、扫描/配对可用（蓝牙音频未验收） |
| USB | ✅ | USB ECM 网卡 `usb0`（10.55.0.1）+ ACM 串口 + SSH；OTG host 角色切换 |
| GNOME 桌面 | ✅ | Ubuntu 24.04 GNOME + GDM 自动登录 + 中文输入法 + Firefox + LibreOffice 等 |
| Firefox | ✅ | 硬件 WebRender/WebGL 预置（`/etc/firefox/syspref.js`）；WebGL 用 freedreno FD650 硬件 |
| GPU 频率 | ✅ | `thyme-gpu-perf.service` 开机锁 **670MHz**；简单 3D 全屏 2340×1080 约 54 FPS，glmark2-es2 4500+ FPS |
| 传感器 registry | ✅（链路） | HexagonFS / registry 写入 / 大缓冲 / `rename` 全部打通，`SNS_REG_INIT` 崩溃消除；**传感器数据仍未出来** |
| 音频服务 | ✅ | 镜像内 `thyme-audio.service` 使用完整脚本（设备上的旧空脚本 bug 已修） |

## ❌ 未修复 / 已知问题（v1.0.0）

| 问题 | 状态 | 摘要 |
|---|---|---|
| **陀螺仪 + 加速度** | ❌ 未工作 | registry 链路已通，sensor_process 能生成 4534B `sns_reg.conf`；卡在 **SEE 访问 LSM6DSO 时 I2C transfer timeout**。默认**不启用**传感器服务，避免崩溃循环。详见 [KNOWN-ISSUES](docs/KNOWN-ISSUES.md) |
| **GPU 跑“毒蘑菇”很卡** | ❌ 未修 | 实测 **FPS=2 / 状态较差**；WebGL 走 freedreno 硬件，GPU 670MHz、温度正常；本地等效重度 raymarch 也只有 1.33 FPS → 是重着色器 GPU 瓶颈，非频率/合成器配置问题。670 锁频保留；短期可缩小窗口/降画质 |
| **基带数据/通话** | ⏸ 延后 | 传输层/QMI/LTE 驻网曾验证；AP IPA/GSI 通道未完成，ModemManager 未启用；不影响桌面/WiFi |
| **相机功能完整性** | ⚠️ 部分 | 拍照/采集可用；与 Android 相机相比功能有限（无完整 HAL/ISP 调优） |
| **听筒 / 3.5mm / 蓝牙音频** | ⚠️ 未验收 | 未做完整人耳验收 |
| **NFC / 震动 / 传感器其他项** | ⚠️ 未验收 | 未系统验证 |

更详细证据、尝试过的方案和下一步见 **[docs/KNOWN-ISSUES.md](docs/KNOWN-ISSUES.md)** 与 [TODO.md](TODO.md)。

## 📦 刷入（快速版）

**完整步骤、安全警告、回滚与排错请务必先读 [docs/FLASHING.md](docs/FLASHING.md)。**

前置：小米 10S（thyme）、BL 已解锁、已刷 **HyperOS 2.0.206** 底层固件、Linux 主机 + fastboot、**备份数据**（刷 `userdata` 会清空）。

```sh
# 1) 解压 rootfs 分卷（Release 资产）
zstd -d -T0 -o rootfs.simg rootfs.simg.zst
sha256sum -c SHA256SUMS

# 2) 进入 fastboot（关机后 音量下+电源），检查设备
fastboot devices

# 3) 刷入（首次安装必须带 --rootfs，会清空 userdata）
./flash.sh --rootfs --confirm
# 仅更新启动链（保留数据）：./flash.sh --confirm
# 实验性传感器启动链：./flash.sh --experimental-sensors --rootfs --confirm
```

`flash.sh` 会刷：`vbmeta_a`、`vbmeta_system_a`（`--disable-verity --disable-verification`）、`boot_a`、`vendor_boot_a`、`dtbo_a`、`userdata`（可选），然后 `--set-active=a` 重启。
**绝不要**刷 `persist / modemst1 / modemst2 / fsg / fsc`。

首次开机后：GDM 自动登录用户 **`thyme`**，密码 **`thyme`**（请立刻 `passwd` 修改）；WiFi 在 GNOME 设置里连接，或 `nmcli device wifi connect <SSID> password <密码>`。
SSH：USB 网卡 `ssh thyme@10.55.0.1`，或 WiFi 获取的 IP；主机密钥首次开机自动生成。需要 root 用 `sudo -i`。

## 🔧 从源码构建

见 **[docs/BUILD.md](docs/BUILD.md)**：内核 / DTS / boot 链 / rootfs / hexagonrpcd / HexagonFS / overlay / 镜像打包。
专有固件（Xiaomi/Qualcomm/Cirrus 等）**不放进本仓库**；需要从你自己设备的原厂 ROM 中提取（脚本与路径说明在 BUILD / FLASHING 中）。

## 🗂 仓库结构

```
README.md                 本文件
TODO.md                   待办（含传感器/GPU 下一步）
docs/FLASHING.md          刷入、校验、备份、回滚、排错（必读）
docs/KNOWN-ISSUES.md      已修/未修 bug 详情、证据、尝试记录
docs/BUILD.md             复现构建
docs/CHANGELOG.md         版本记录
docs/AUDIO-STATUS.md      音频调试记录
scripts/                  构建/刷机/清理/调试脚本
  flash-release.sh        刷入 Release 包（boot/vendor_boot/dtbo/vbmeta/rootfs）
  enable-sensors-experimental.sh  启用实验性传感器栈（当前仍是坏的）
  build-boot-chain.sh     内核+initramfs+DTS → boot/vendor_boot/dtbo
  build-hexagonrpc.sh     构建打过补丁的 hexagonrpcd
  setup-hexagonfs.sh      准备 HexagonFS（sensors/config、registry、socinfo、acdb）
  install-full-overlay.sh 叠加 overlay 到 rootfs（启用显示/HBM/GPU 服务，禁用传感器服务）
  sanitize-release-rootfs.sh 清理个人数据/密钥并准备发布镜像
  make-full-rootfs-image.sh  生成 ext4 + sparse simg
overlay-full/             主机 rootfs 上的 overlay（systemd 单元、显示/HBM/音频脚本、桌面图标、Firefox 预置等）
hexagonrpcd/              上游 0.5.0 + 本项目的 HexagonFS/registry 补丁源码
patches/kernel/           本项目的内核改动（fastrpc / q6asm 2ch / sm8250 / panel HBM）
patches/dts/              设备 DTS（template-hyperos-ipa.dts）
patches/ipa-sm8250/       IPA/基带相关历史补丁（延后项）
configs/                  内核 .config、rootfs 包列表
release/                  本地构建产物/发布素材（gitignore；不提交）
```

## 🔗 链接

- 仓库：<https://github.com/Xiaoheibbb/xiaomi-thyme-ubuntu>
- Release / 镜像下载：<https://github.com/Xiaoheibbb/xiaomi-thyme-ubuntu/releases/tag/v1.0.0>
- 问题反馈：<https://github.com/Xiaoheibbb/xiaomi-thyme-ubuntu/issues>

## 📜 许可与声明

- 本仓库的脚本、文档、overlay、补丁以 **MIT** 许可发布（见 [LICENSE](LICENSE)）。
- 内核为 Linux 7.2-rc5 衍生，遵循 **GPLv2**；`hexagonrpcd` 保留其原始许可（见 `hexagonrpcd/COPYING`）。
- 镜像中/设备上涉及的小米、高通、Cirrus Logic、Ubuntu 等组件与固件，其版权归各自权利人所有；**本仓库不包含专有固件/原厂 ROM**。
- 本项目与小米/高通/Ubuntu 官方无关，**无任何担保**；刷机有变砖风险，请自行备份并确认设备为 thyme（M2102J2SC）。仅供个人设备改造/研究使用；如权利人认为不妥请联系移除。
- 特别感谢 Linux 主线、Ubuntu、Mesa/freedreno/Turnip、libcamera、hexagonrpc、libssc 等上游项目，以及社区里关于 SM8250/小米 10 系列的公开资料。

## English summary

Ubuntu 24.04 GNOME on Xiaomi 10S (thyme, SM8250-AC) with mainline Linux 7.2-rc5.
Working: 90Hz display + HBM 800nit, FTS touch, CS35L41/WCD938x audio (2ch S16, ASP 16/780, BOOST4500), camera capture (libcamera), battery/UPower, suspend, WiFi/BT, USB ECM/ACM + SSH, OTG host, GNOME/Firefox.
Not working yet: **gyroscope/accelerometer** (SLPI registry pipeline works, but LSM6DSO I2C transfer timeout in SEE), **GPU “毒蘑菇” benchmark** (2 FPS; GPU-bound heavy shader on freedreno, not a clock bug), baseband data/calls (deferred).
See `docs/FLASHING.md`, `docs/KNOWN-ISSUES.md`, `docs/BUILD.md`. Flash at your own risk; clean install wipes `userdata`. No proprietary firmware in this repo.
