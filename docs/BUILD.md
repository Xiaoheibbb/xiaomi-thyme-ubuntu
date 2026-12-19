# 复现构建（BUILD）

本页说明如何从本仓库 + 你自己的原厂 ROM 构建 boot 链、rootfs 镜像和 Release 包。
**专有固件/原厂 ROM 不在仓库中**：Xiaomi/Qualcomm/Cirrus 的固件、vendor 库需要从你拥有的小米 10S
HyperOS 2.0.206 线刷包/设备中提取。

> 构建主要在 **Ubuntu 24.04 x86_64 主机** 上完成（交叉编译 aarch64 内核 + 用 `fakeroot mke2fs` 做手机 rootfs）。
> 需要 root/sudo 的步骤已标注。**不要**在手机上直接重建 rootfs。

---

## 0. 目录约定

仓库脚本默认假设以下相邻目录（都不进 git）：

```
<workspace>/
├── firmware/hyperos/          # 原厂 HyperOS 2.0.206 镜像解包（boot.img/vendor_boot.img/dtbo.img/vbmeta*.img/...）
├── firmware/modem/image/      # slpi.mdt + slpi.b*（以及 modem 固件）
├── firmware/vendor-stock/     # 原厂 vendor 分区解包（etc/sensors, lib, firmware, firmware_mnt 等）
├── tools/android-boot/        # mkbootimg / unpack_bootimg（Android 11+，mkbootimg 34.0.5）
├── tools/sparse/              # img2simg（Android sparse）
├── build/                     # 内核构建树、DTB、boot 链中间产物
├── rootfs/ubuntu-gnome/       # 待打包的 Ubuntu 24.04 GNOME rootfs
├── src/                       # linux-thyme-mainline 源码、initramfs 模板、DTS 模板
├── overlay-full/              # 本仓库提供
├── hexagonrpcd/               # 本仓库提供（已打补丁）
└── xiaomi-thyme-ubuntu/       # 本仓库
```

`scripts/build-boot-chain.sh` 等脚本可以用环境变量覆盖路径（见各脚本头部注释）。

---

## 1. 获取原厂固件（不随仓库分发）

从你设备对应的 **HyperOS 2.0.206（`OS2.0.206.0.VOBCNXM`）** 线刷包或已解锁设备中提取：

| 需要的东西 | 来源 | 用途 |
|---|---|---|
| `boot.img` / `vendor_boot.img` / `dtbo.img` / `vbmeta*.img` | 官方 fastboot ROM | 提取 stock vendor ramdisk/cmdline、原厂 DTB、vbmeta、固件 |
| `modem/image/slpi.mdt` + `slpi.b*` | 官方 ROM（或 `/lib/firmware` 原厂） | SLPI 固件（传感器实验链） |
| `vendor-stock/`（`etc/sensors/config`、`etc/acdbdata`、`lib`、`firmware`、`firmware_mnt`） | 原厂 vendor 分区 | 传感器配置、ACDB、Wi-Fi/BT/GPU/相机固件、厂商库 |
| `dsp.img`/`modem.img` 等 | 官方 ROM | 基带/DSP 固件（基带为延后项） |
| `tools/android-boot`、`tools/sparse` | AOSP / 发行版 | `mkbootimg`/`unpack_bootimg`、`img2simg` |

本项目实际构建时：
- `firmware/hyperos/`、`firmware/modem/image/`、`firmware/vendor-stock/` 已从原厂包解出；
- `firmware/vendor-stock` 还被 `scripts/install-full-overlay.sh` / `setup-hexagonfs.sh` 引用（传感器 config、ACDB、相机/固件等）。

> 如果你只需刷 Release 镜像，**不需要**自己构建，也无需准备这些。

---

## 2. 内核（Linux 7.2-rc5 衍生）

基线：`7.2.0-rc5` + SM8250 主线支持 + 本项目补丁/配置。源码树 `src/linux-thyme-mainline`（或 `build/linux-thyme-src`）。

```sh
# 1) 把仓库 patches/kernel/ 下的修改文件覆盖到内核源码对应路径：
#    drivers/misc/fastrpc.c                        → drivers/misc/fastrpc.c
#    sound/soc/qcom/qdsp6/q6asm-dai.c              → sound/soc/qcom/qdsp6/q6asm-dai.c
#    sound/soc/qcom/sm8250.c                       → sound/soc/qcom/sm8250.c
#    drivers/gpu/drm/panel/panel-j2-mp-42-02-0b-dsc.c → drivers/gpu/drm/panel/
# 2) 使用 configs/kernel.config 作为 .config
# 3) 构建：
make -C <linux-src> O=<build-dir> ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j$(nproc) Image.gz
```

要点：
- `fastrpc.c`：增加 SENSORS_PD 远程堆补丁 + probe 失败容忍（`qcom,vmids` 重分配返回 -22 时继续）。
- `q6asm-dai.c` + `sm8250.c`：2ch S16_LE 播放、BE fixup（扬声器修复核心）。
- `panel-j2-mp-42-02-0b-dsc.c`：HBM/DC/亮度控制（`ctl_display`/`hbm_mode`）。
- DTS：`patches/dts/template-hyperos-ipa.dts`（HyperOS IPA 模板 + 显示/触控/相机/传感器电源/fastrpc 内存/BOOST4500 等改动）。
- 启动链脚本会使用 `Image.gz` + initramfs + DTS 生成 boot/vendor_boot/dtbo。

---

## 3. initramfs 与 boot 链

```sh
# 内核/DTB/initramfs → boot / vendor_boot / dtbo
KERNEL=build/thyme-kernel/arch/arm64/boot/Image.gz \
INITRAMFS_CPIO=src/template-initramfs-ipa.cpio \
HYPEROS_DTS=patches/dts/template-hyperos-ipa.dts \
DTB_OUT=build/dtb/thyme-release.dtb \
BOOT_OUT=images/boot-thyme-release.img \
VENDOR_BOOT_OUT=images/vendor-boot-thyme-release-96m.img \
DTBO_OUT=build/dtbo-noop-release.img \
scripts/build-boot-chain.sh
```

**稳定链（默认 Release）**
- boot：`boot-thyme-2ch.img`（`build-boot-chain.sh` 用 2ch 内核 + initramfs；HBM/显示/2ch 音频）
- vendor_boot：`vendor-boot-thyme-boost4500-96m.img`（BOOST4500 DTS）
- dtbo：`dtbo-noop-a.img`（`&tlmm` no-op）

**实验性传感器链**
- boot：`boot-thyme-sensors-heap4.img`（fastrpc SENSORS_PD + remote heap + probe 容忍）
- vendor_boot：`vendor-boot-thyme-sensorpower-96m.img`（fastrpc 32MB CMA、SLPI memory-region、`qcom,vmids=<0x03 0x05>`、LDO l7a/l10a/l4c/l5c/l1c always-on、`hw_platform=THYME`/`soc_id=356`）
- dtbo 同上。

已知-good 校验值见 `docs/CHANGELOG.md` / Release 的 `SHA256SUMS`。

构建环境提示：
- 需要 `aarch64-linux-gnu-gcc`（15.2.0 验证）、`dtc`、`mkbootimg`/`unpack_bootimg`、`fakeroot`、`mke2fs`；
- `scripts/build-boot-chain.sh` 会检查 stock vendor_boot 的 cmdline/ramdisk、DTS 和已知-good 哈希；
- 详细启动链排障历史见 （历史启动链排障记录不随仓库发布）。

---

## 4. hexagonrpcd（传感器实验）

`hexagonrpcd/` 是上游 **0.5.0** + 本项目补丁的源码（HexagonFS 写/rename、16KB 输入缓冲、sns_registry 等）。

```sh
# 在手机（或 aarch64 环境）上构建：
# 依赖：meson/ninja、libhexagonrpc 依赖、glib 等（见 hexagonrpcd/README.md）
meson setup _build hexagonrpcd
ninja -C _build
sudo ninja -C _build install
```

本项目相对上游的改动（详见 `hexagonrpcd/README-THYME.md`）：
- `listener.c`：输入缓冲 256B → 16KB；
- `hexagonfs*.c/h`：写/truncate/真实路径、虚拟目录 readdir；
- `apps_std.c` + `interface/apps_std.*`：fremove/fwrite/ftrunc/frename、写打开 O_TRUNC、写文件自动创建；
- `rpcd_builder.c`：registry 目录、`sensors_list`、`sns_reg_version`、根 `/sns_reg_config`、`temp.json` 映射；
- `rpcd.c`：`sns_registry` get_property（`hw_platform=THYME`、`soc_id=356` 等）。

---

## 5. HexagonFS / 传感器文件

```sh
# 用原厂 sensors/config、sscregistrygen 等准备 HexagonFS：
scripts/setup-hexagonfs.sh
# 需要 sscregistrygen（host 构建或从系统获取）生成 194 个 registry 文件；
# sensors/sns_reg_version = "version=4\0"；sensors_list / sns_reg.conf 等。
```

本项目用到的静态文件（26MB，已打进 Release rootfs）：
- `sensors/config/*.json`（49 个，原厂 thyme 配置）
- `sensors/registry/*`（194 个，sscregistrygen -p MTP -s 356 生成）
- `sensors/sns_reg.conf`（sensor_process 生成，4534B）、`sensors/sns_reg_version`
- `socinfo/hw_platform=THYME`、`socinfo/soc_id=356`
- `acdb/adsp_avs_config.acdb`
- `dsp/sdsp/*`（fastrpc shell/库）
- `temp.json`（空）

**当前状态**：registry/SNS_REG_INIT 已通；SEE/LSM6DSO I2C timeout 未解（见 KNOWN-ISSUES）。默认不启用服务。

---

## 6. rootfs（Ubuntu 24.04 GNOME）

1. 用 `ubuntu-base-24.04.5-base-arm64.tar.gz` + `configs/rootfs-packages.txt` 安装 Ubuntu GNOME 桌面（GDM、GNOME 46、中文字体/输入法、Firefox、LibreOffice 等；`scripts/rootfs-packages.txt` / `extra-packages.txt`）。
2. 安装 overlay 并启用服务：
   ```sh
   sudo scripts/install-full-overlay.sh
   ```
   - 复制 `overlay-full/`（systemd 单元、HBM/显示/音频脚本、桌面图标、Firefox 预置等）；
   - 创建用户 `thyme`（密码 `thyme`，UID 1000，加入 sudo/video/render/audio/input/bluetooth 等组）；
   - 启用 display/hbm/gpu-perf/audio/usb-net/usb-gadget/camera-probe-retry；**禁用** SLPI/hexagonrpcd；
   - 不内置 WiFi 凭据。
3. 同步 HexagonFS / hexagonrpcd（从已调试设备或自行生成）：
   ```sh
   # 设备可 SSH 时（USB 10.55.0.1 或 WiFi）
   sudo rsync -a root@<device>:/usr/share/qcom/sm8250/Xiaomi/thyme/ rootfs/ubuntu-gnome/usr/share/qcom/sm8250/Xiaomi/thyme/
   sudo rsync -a root@<device>:/usr/bin/hexagonrpcd rootfs/ubuntu-gnome/usr/bin/
   sudo rsync -a root@<device>:/usr/lib/aarch64-linux-gnu/libhexagonrpc.so* rootfs/ubuntu-gnome/usr/lib/aarch64-linux-gnu/
   ```
4. 清理个人数据/密钥、设置开机服务：
   ```sh
   sudo scripts/sanitize-release-rootfs.sh
   ```
5. 生成镜像（12GB ext4 + sparse simg）：
   ```sh
   sudo PREFIX=xiaomi-thyme-ubuntu-v1.0 scripts/make-full-rootfs-image.sh
   # → images/xiaomi-thyme-ubuntu-v1.0.ext4 / .simg + SHA256SUMS
   ```
   - 镜像内：`thyme` 密码 `thyme`；`/home/thyme` 干净（仅 overlay 桌面图标/autostart）；无 WiFi 凭据/SSH 私钥/浏览器 profile；machine-id 清空；SSH host key 首启生成。

---

## 7. 打包 Release

```sh
REL=release/xiaomi-thyme-ubuntu-v1.0.0
mkdir -p "$REL/experimental"
cp images/boot-thyme-2ch.img                 "$REL/boot.img"
cp images/vendor-boot-thyme-boost4500-96m.img "$REL/vendor_boot.img"
cp images/dtbo-noop-a.img                    "$REL/dtbo.img"
cp firmware/hyperos/vbmeta.img               "$REL/vbmeta.img"
cp firmware/hyperos/vbmeta_system.img        "$REL/vbmeta_system.img"
cp images/boot-thyme-sensors-heap4.img       "$REL/experimental/boot-sensors.img"
cp images/vendor-boot-thyme-sensorpower-96m.img "$REL/experimental/vendor_boot-sensors.img"
cp scripts/flash-release.sh                  "$REL/flash.sh"
cp docs/FLASHING.md docs/KNOWN-ISSUES.md     "$REL/"
# rootfs：zstd 压缩 + 1.8GB 分卷（GitHub Release 单文件 <2GB）
zstd -T0 -3 -o "$REL/rootfs.simg.zst" images/xiaomi-thyme-ubuntu-v1.0.simg
split -b 1800M -d -a 2 "$REL/rootfs.simg.zst" "$REL/rootfs.simg.zst.part-"
rm -f "$REL/rootfs.simg.zst"
(cd "$REL" && sha256sum boot.img vendor_boot.img dtbo.img vbmeta.img vbmeta_system.img \
    experimental/*.img rootfs.simg.zst.part-* flash.sh > SHA256SUMS)
```

> GitHub Release 单资产上限 2GB，所以 rootfs 分卷；用户用
> `cat rootfs.simg.zst.part-* | zstd -d -T0 -o rootfs.simg` 还原。
> `vbmeta.img`/`vbmeta_system.img` 来自原厂 HyperOS 2.0.206；若你不想分发原厂镜像，可只发
> boot/vendor_boot/dtbo/rootfs，让用户用自己设备的同版本 vbmeta（刷入时同样要 `--disable-verity --disable-verification`）。

---

## 8. 测试 / 验证

```sh
# 镜像内容（无需挂载）：
debugfs -R 'ls -l /home/thyme' images/xiaomi-thyme-ubuntu-v1.0.ext4
debugfs -R 'cat /etc/hostname' images/xiaomi-thyme-ubuntu-v1.0.ext4

# 刷机 dry-run（不碰手机）：
RELEASE_DIR=release/xiaomi-thyme-ubuntu-v1.0.0 ./release/xiaomi-thyme-ubuntu-v1.0.0/flash.sh --dry-run

# 真机验证清单：
#   /etc/os-release; uname -r; aplay -l; amixer 16/780; HBM; GPU 670; touch; camera; WiFi; SSH
#   见 docs/FLASHING.md §6
```

---

## 9. 已知构建坑

- `mke2fs -d` 在 4.6GB rootfs 上会花几分钟（先 `chown -R 0:0` 再写 12GB raw），失败时先清理 `images/*.ext4` 再重试。
- `install-full-overlay.sh` 会 chroot 跑 `dconf compile` 等；在非 x86_64 host 或 arm64 主机上需用 qemu binfmt。
- `scripts/chroot-run.sh` 会 mount `/proc /sys /dev`；脚本结束会 umount；异常中断后手动 `scripts/chroot-run.sh --umount`。
- `hexagonrpcd` 调试构建会用 `stdbuf` 写 `/run/thyme-hex.log`；生产镜像服务默认禁用。
- `build-boot-chain.sh` 需要 stock `vendor_boot.img`（提取 vendor ramdisk 与 cmdline）与 `tools/android-boot`；缺工具会直接报错。
- 本仓库不包含原厂固件/ROM；缺少它们时构建脚本会停在对应步骤。
