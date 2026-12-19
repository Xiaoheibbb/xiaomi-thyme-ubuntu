# 已修 / 未修 Bug 清单（KNOWN-ISSUES）

更新：2026-12-20（v1.0.0）。本页如实记录本项目在小米 10S（thyme）上**修好了什么、没修好什么、为什么、试过什么、下一步是什么**。

---

## A. 已修复 / 已验证（Fixed & Verified）

### A1. 显示：HBM 800nit + 无闪烁 + 90Hz
- **问题**：早期 CABC 开启导致白页闪烁；默认亮度偏低；HBM 模式设置不对。
- **修复**：
  - CABC 关闭（`ctl_display` 运行时控制，最终 **0x24 → 0x28** 配合 HBM）。
  - HBM：`hbm_mode=1`、`ctl_display=0x28`（`thyme-hbm.service` + `thyme-hbm-init`）；冷启动后也生效。
  - 面板驱动 `panel-j2-mp-42-02-0b-dsc.c` 的 HBM/DC/亮度补丁，DTS 保留。
  - 90Hz 1080×2340 模式、触控 FTS（`13-0049`）。
- **验证**：用户反馈“屏幕十分的完美”；HBM/无闪烁已多轮真机确认。

### A2. 触控与缩放
- **问题**：GNOME 分数缩放下触控坐标不准/不跟手。
- **修复**：关闭分数缩放（100%/200%）；`monitors.xml` 保持 200%；触控恢复正常。

### A3. 扬声器音量（核心修复）
- **问题**：早期声音很小；多次增益调整（Analog 20/Digital 913 等）仍有爆音/小音量。
- **根因**：DSP/CS35L41 通道格式/数位增益与 stock 不一致；需要 **2ch S16_LE** + **ASP** + **Analog 16 / Digital 780** + **BOOST4500**。
- **修复**：
  - 内核 `q6asm-dai.c` 2ch S16；`sm8250.c` BE fixup；DTS `BOOST4500`。
  - `thyme-audio.service` / `thyme-audio-boot.sh`：`L/R PCM Source=0`、`DSP RX1 Source=1`、`DSP1 Firmware=9`、`DSP1 Preload=on`、`DRE=on`、`Analog PCM Volume=16`、`Digital PCM Volume=780`。
  - 用户登录 autostart（`thyme-volume.desktop`）同样设置 16/780 并 `wpctl set-mute 0` / 音量 2.0。
- **验证**：用户最终确认“扬声器可以”；本镜像修复了设备上 `thyme-audio-boot.sh` 为空导致的 `thyme-audio.service` 失败（镜像内 955B 完整脚本）。

### A4. 摄像头
- **问题**：主线无相机驱动/用户态。
- **修复**：移植小米相机 DTS（camera dtsi）到模板 DTS；libcamera 0.7 + qcam + `thyme-camera-capture`；`thyme-camera-probe-retry.service`。
- **验证**：`cam -c 3 --capture=5` 3000×2256 ABGR8888 ~30fps；`thyme-camera-capture` 输出 JPEG；qcam 可启动；预览已上屏验证。
- **限制**：功能不如 Android 相机完整；部分场景/对焦/ISP 调优有限。

### A5. 电池 / 充电 / 挂起 / 电源键 / 底座
- **问题**：无 `power_supply`/UPower、挂起/电源键行为、底座模式。
- **修复**：DTS 加 PM8150B 充电/FG 节点；UPower 电池可读；电源键锁屏/休眠；dock 桌面模式修复。
- **验证**：真机电池/充电显示、挂起/唤醒、电源键正常（Round 2–4）。

### A6. 网络 / USB / 蓝牙 / OTG
- **WiFi**：QCA6390 + ath11k，5GHz HE ~1200Mbps；NetworkManager + systemd-resolved；开机自动连接（镜像不内置 WiFi 密码，首次需手动连）。
- **USB**：USB ECM `usb0` + ACM 串口 + SSH；OTG host 角色切换（`thyme-usb-role`），可接键鼠/U 盘。
- **蓝牙**：控制器上电，`bluetoothctl scan on` 可发现设备；蓝牙音频/耳机未验收。
- **修复点**：USB gadget 脚本、udev 隐藏内部 UFS、USB 角色切换、`thyme-usb-net.service`；`usb0` 固定 10.55.0.1。

### A7. GNOME 完整桌面（Ubuntu 24.04）
- **问题**：早期只有 XFCE 精简桌面；GNOME/systemd 不完整。
- **修复**：Ubuntu 24.04.5 GNOME 46 + GDM 自动登录 + systemd 全量服务；中文字体/输入法；Firefox、LibreOffice、Office/媒体工具；USB/SSH；中文环境。
- **清理**：镜像无个人配置、无 WiFi 密码、无 SSH 私钥、无浏览器 profile；主机密钥首次开机生成；`machine-id` 清空；用户密码默认 `thyme`（需修改）。

### A8. Firefox 硬件加速预置
- 已设置 `/etc/firefox/syspref.js`：`gfx.webrender.all=true`、`gfx.webrender.software=false`、`layers.acceleration.force-enabled=true`、`webgl.force-enabled=true`、`media.hardware-video-decoding.force-enabled=true`。
- WebGL 确认走 freedreno FD650 硬件（`R=Generic Renderer V=freedreno`），不是 llvmpipe。

### A9. GPU 频率与性能基础
- **修复**：`thyme-gpu-perf.service` 开机锁 **670MHz**（`min_freq=max_freq=670000000`）；相比 305MHz 的重负载提升约 2 倍。
- **实测**：简单全屏 3D 2340×1080 约 53–54 FPS；`glmark2-es2` 4500–4900 FPS；Vulkan Turnip Adreno 650 正常。
- **注意**：**“毒蘑菇”基准仍只有 ~2 FPS** —— 见 B2；不是锁频问题。

### A10. 传感器 registry / HexagonFS 链路（重要进展，但传感器数据未通）
- **已修复**：
  - HexagonFS registry 目录式结构、`sensors/config`、`sns_reg_version`、`sensors_list`、ACDB、socinfo（`hw_platform=THYME`、`soc_id=356`）。
  - hexagonrpcd：virtual dir readdir、`fremove`、write-mode open、**16KB FastRPC 输入缓冲**、**写打开 O_TRUNC**、**写文件自动创建**、**真实 `frename(temp.json → /sns_reg_config)`**、根 `/sns_reg_config` 映射、`sns_registry` get_property。
  - SLPI PMIC/LDO/DT（sensorpower vendor_boot）：fastrpc 32MB CMA、SLPI `memory-region`/`qcom,vmids=<0x03 0x05>`、LDO l7a/l10a/l4c/l5c/l1c always-on。
  - `SNS_REG_INIT` 崩溃彻底消除：sensor_process 现在能读 49 个配置、写 512B 块、生成 **4534B `sensors/sns_reg.conf`**，推进到 SEE 探测。
  - 启动顺序：需在 hexagonrpcd 运行时重启 SLPI；`enable-sensors-experimental.sh` 已封装。
- **仍未通**：SEE → LSM6DSO 的 **I2C transfer timeout**；`iio-sensor-proxy` 仍 `HasAccelerometer=false`；详见 B1。

---

## B. 未修复 / 已知问题（Unfixed / Known Issues）

### B1. 陀螺仪 + 加速度（SLPI / LSM6DSO）— 未工作 🔴
**现象**
- `iio-sensor-proxy`：`HasAccelerometer=false`；`monitor-sensor --accel` 无数据。
- SLPI 崩溃日志：
  ```
  PDM: service 'sensor_process' crash: 'EF:sensor_process:0x1:SNS_SEE_P_0/P_1:0x70/0x6f:sns_com_port_i2c'
  qcom_q6v5_pas 5c00000.remoteproc: fatal error ... sns_com_port_i2c.c:230:status != I2C_ERROR_TRANSFER_TIMEOUT
  ```
- 已隔离到 **LSM6DSO**（accel+gyro）的 I2C 访问；`sm8250_lsm6dso_0.json`：`bus_type=1 (I2C)`、`bus_instance=3`、`vddio_rail=/pmic/client/sensor_vddio`、`dri_irq_num=122`。

**已经试过（均无效）**
- 只保留 LSM6DSO 配置（排除 ToF/SX933x/磁力计等缺席传感器干扰）；清旧 `sns_reg.conf`。
- `bus_instance` 扫描 0/1/2/3/4/5。
- `max_bus_speed_khz` 9600 → 400；`vdd_rail=/see/rail/eLDO`、`/pmic/client/sensor_vdd`（`num_rail=2`）。
- 检查 regulator：相关 1.8V LDO 均 enabled。
- AP QUP：`gcc_qupv3_wrap*` AHB/SE/core 时钟（调试模块启用全部 51 个 QUP 时钟）；`qup_i2c8` pinctrl；AP i2c 1/3/11/13/15 解绑（错误方向，曾导致触屏失效并强制重启——**已恢复，不再做**）。
- 查 SLPI 固件字符串：SLPI 使用自己的 `/dev/i2c`、`i2c_qdi_cb`、`DalTlmm_ConfigGpio`、`/pmic/client/sensor_vddio`、`/see/rail/eLDO`、`setup_clk_resources: i2c_instance %d err %d` —— 说明 **AP QUP/AP I2C 不是 SLPI 的 I2C**；AP 侧实验无效。
- SLPI 打开 `oemconfig.so` 失败（stock vendor 也未找到该文件，可能可选）。
- 修复了 HexagonFS 写链路、`SNS_REG_INIT`（见 A10）；当前只剩 I2C timeout。

**当前判断（未证实）**
1. `sensor_vddio` / PMIC 供电未被 SLPI 正确打开（SLPI PMIC client / AP PMIC 冲突）；或
2. SLPI I2C 实例/物理总线映射或 pinmux 与当前主线上电状态不一致（SLPI 自己配 TLMM，但可能需要 vendor 特定初始化）；或
3. LSM6DSO 模组/硬件本身（需在 stock Android 下确认 accelerometer/gyro 是否正常）；或
4. SLPI 固件/`oemconfig` 等运行时依赖缺失。

**下一步（安全）**
- [ ] 让用户在 stock HyperOS 下确认加速度/陀螺是否工作（硬件 sanity check）。
- [ ] 追 `sensor_vddio` 的 PMIC 控制路径（SLPI PMIC client vs AP regulator），看能否用 SLPI/PMIC 日志确认。
- [ ] 找到 SLPI `bus_instance=3` 的物理 I2C 总线映射 & 上电/时钟需求（vendor DT/固件）。
- [ ] 如需改 DT/供电，再用 `fastboot boot`/可回滚方式验证，不直接冒险刷入。
- [ ] 修启动顺序（开机后需在 hex 运行时重启 SLPI 才起 sensor_process），做成自动/可靠 service。
- **验收标准**：`busctl get-property net.hadess.SensorProxy ... HasAccelerometer` 为 `true`，`monitor-sensor --accel` 有实时数据，`/sys/bus/iio`/`ssccli` 正常。

**默认行为**：镜像中 `thyme-slpi.service`、`thyme-hexagonrpcd-sdsp.service` **未启用**（避免崩溃循环/systemd degraded）；HexagonFS/hexagonrpcd 及配置仍保留。
想复现/继续调试：`sudo scripts/enable-sensors-experimental.sh`（或 `systemctl enable --now`），实验 boot 链见 FLASHING。

---

### B2. GPU：跑“毒蘑菇”很卡（FPS=2）— 已定位为 GPU 重着色器瓶颈，未修 ⚠️
**现象**
- 毒蘑菇（`https://volume-shader.com/zh-CN`，WebGL 3D 体积渲染 GPU 测试）在 2340×1080、低画质：**FPS=2，状态=较差**。
- 用户反馈锁 670MHz 后“没有好转”。

**定位证据**
- WebGL：`freedreno -- FD650` 硬件（`R=Generic Renderer V=freedreno`），**不是 llvmpipe**；Wayland；WebRender；GPU #1 FD650（mesa/msm 25.2.8）；Vulkan Turnip 正常；`glmark2-es2` **4500–4900 FPS**。
- 本地 WebGL 对照：简单全屏 2340×1080 **53.5 FPS**；重度 64×64 raymarch 2340×1080：**670MHz = 1.33 FPS / 305MHz = 0.67 FPS**（正好 2 倍，频率缩放正常）；1170×540：4/2 FPS。
- **毒蘑菇 2 FPS 与本地等效重着色器 1.33 FPS 同一量级** → 是片元着色器重负载把 Adreno 650 跑满；**不是频率/温控/合成器/CPU 配置错误**。GPU 温度 39–42°C；锁 670 已是最高。
- 跑测试时 Firefox 父进程 CPU 95–123%（单核），内容进程 20–136%；X11 同样高；`MESA_LOADER_DRIVER_OVERRIDE=zink` 画面破碎不可用。
- about:support：`合成: WebRender`、`WEBRENDER_COMPOSITOR` 被 gfxInfo 列入黑名单（回退合成）；目标 60 FPS。

**已做**
- `thyme-gpu-perf.service` 670MHz（保留）；Firefox `/etc/firefox/syspref.js` 强制硬件 WebRender/WebGL；X11 与 zink 对比；窗口最大化；GPU 频率/温控/驱动检查。
- 用户已确认 670 锁频无效。

**结论 / 下一步**
- 短期无法把它变成 60 FPS：受 freedreno/Turnip + Adreno 650 实际着色器吞吐限制（或该页面本身对手机过重）。缩小窗口/降低画质可近似线性提帧（FPS 与像素数成反比）。
- 长期方向（待做）：GPU 供电/OPP（当前 `vdd/vddcx` 是 dummy regulator；`gcc/gpucc sync_state pending due to 3d6a000.gmu`）、GMU/频率电压表、Mesa freedreno 着色器优化；或对比其他浏览器/ANGLE/Chromium。
- 若只是“卡”，可先用窗口模式/降低画质/关闭广告；**不要期待锁频能解决**。

**验收标准**：毒蘑菇 FPS 显著提升（至少两位数）或确认达到 Adreno 650 硬件/驱动上限；目前未达。

---

### B3. 基带 / Modem（延后）⏸
- 传输层：`esoc0`/`wwan0{qmi,mbim,efs,qcdm}0`/MHI/QMI over QRTR 正常；历史验证过 SIM 切槽、LTE 驻网（460/01，CS+PS）。
- 未完成：AP IPA GSI 命令通道不完成、`GSI_CFG/MCS_CFG` 读写挂起；`skip_ipa_cmds=1 + force_full=1` 可让 IPA setup 完成但 modem `INIT_DRIVER` 仍无响应；ModemManager 默认不启用。
- 现状：桌面/WiFi/USB 不依赖基带；**无移动数据/通话**。相关历史补丁在 `patches/ipa-sm8250/`。
- 下一步：IPA/GSI 初始化与 modem QMI 初始化时序；参考 `logs/modem`（不随仓库发布，见维护者记录）。

### B4. 其他未验收 / 限制
- 听筒、3.5mm 耳机、蓝牙音频：未做完整人耳验收。
- NFC、震动马达（aw8697）、ToF/其他传感器：未系统验收（ToF 等配置已移除/未启用）。
- 摄像头：仅基础 capture/qcam；无 Android 级完整相机功能。
- 无 OTA / 无锁屏加密 / 无正式安装器；升级需重新刷 rootfs 或手动同步。
- **A/B 槽**：只保证 A 槽启动；B 槽未维护。
- **单机适配**：本项目针对 thyme/M2102J2SC；其他 SM8250 机型不可直接刷。
- **镜像体积**：rootfs 12GB ext4 / ~4.4GB sparse；首次开机需要一点时间扩展/初始化。

---

## C. 本轮（v1.0.0）变更摘要

- 重建 rootfs 镜像（GNOME + 最新 overlay：HBM/显示/音频 16-780/GPU 670/Firefox 预置/摄像头/UPower）。
- 修复镜像内音频启动脚本/autostart 音量（16/780）；设备上 `thyme-audio.service` 失败问题不再出现。
- 镜像清理：重置 `/home/thyme`、删除 WiFi 密码/NM keyfile、SSH 主机私钥/用户密钥、浏览器 profile、日志/缓存、machine-id、蓝牙配对；SSH 首次开机自动生成 host key。
- 传感器服务默认关闭；保留 HexagonFS/hexagonrpcd 与实验启动链，文档说明如何启用与当前阻塞。
- 新增 `scripts/flash-release.sh`、`sanitize-release-rootfs.sh`、`enable-sensors-experimental.sh`；整理补丁、hexagonrpcd 源码、DTS、内核配置与文档。
- 稳定启动链：`boot-thyme-2ch.img` + `vendor-boot-thyme-boost4500-96m.img` + `dtbo-noop-a.img`；实验链：`boot-thyme-sensors-heap4.img` + `vendor-boot-thyme-sensorpower-96m.img`（同 dtbo）。
