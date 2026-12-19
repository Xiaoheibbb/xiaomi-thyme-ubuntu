# Thyme (小米 10S) Ubuntu 移植 TODO / 待办

> 最后更新：2026-12-20 00:30

## 进行中
- [ ] **陀螺仪 + 加速度（SLPI sensors）**
  - SLPI/FastRPC 已打通；registry（194 文件目录式）、sensors_list、ACDB、LDO、hexagonrpcd
    的 readdir/fremove/sns_registry/get_property/fwrite/frename 已补；目前卡在 sensor_process
    `SNS_REG_INIT` 偶发失败 / SEE I2C timeout（详见 `logs/full-ubuntu/round31-status.md` 附录 10）。
  - **已打通（2026-12-20 00:30）**：hexagonrpcd 16KB 输入缓冲、写打开 O_TRUNC、写文件自动创建、
    真实 `frename(temp.json→/sns_reg_config)`、根 `/sns_reg_config` 映射、`hw_platform=THYME`；
    sensor_process 能读 49 个配置、生成 4534B `sensors/sns_reg.conf`，**SNS_REG_INIT 已不再崩**，
    已推进到 SEE 传感器探测。
  - **当前唯一阻塞**：SEE I2C transfer timeout
    （`SNS_SEE_P_0/P_1 ... sns_com_port_i2c.c:230:status != I2C_ERROR_TRANSFER_TIMEOUT`），已隔离到
    LSM6DSO（bus_instance=3）。已试：bus 0–5 扫描、400kHz、vdd_rail=/see/rail/eLDO + num_rail=2、
    只留 LSM6DSO 配置、清旧 sns_reg.conf，均仍 timeout；AP 侧 i2c 总线上未发现 LSM6DSO。
  - 已试（均无效）：vdd_rail=/pmic/client/sensor_vdd、QUP 全部 SE/AHB 时钟（调试模块
    `（调试模块，未随仓库发布）`）、i2c8 pinctrl、TLMM GPIO（实为 PMIC GPIO）、AP i2c 扫描。
  - 下一步：① 验证 stock Android 下加速度/陀螺是否正常（排除硬件/模组）；② 查 sensor_vddio 的 PMIC
    供电与 SLPI PMIC 控制；③ 确认 SLPI I2C 总线物理映射/pinmux（可能不在 AP QUP 8-12 或需要 vendor
    DT/pinctrl）；④ 必要时改 DT/供电；另修启动顺序（开机后需在 hex 运行时重启 SLPI 才起 sensor_process）。
  - 验证目标：`iio-sensor-proxy` HasAccelerometer=true、`monitor-sensor --accel` 有实时数据。

## 待办
- [ ] **GPU 性能差：跑“毒蘑菇”很卡**
  - 现象：Adreno 650（freedreno / Turnip）在“毒蘑菇”场景明显卡顿，需要调查并优化。
  - 初步采集（2026-12-19 23:18）：
    - `3d00000.gpu` devfreq：可用 305/400/441.6/490/525/587/670 MHz；`simple_ondemand`，min=305/max=670；
      空闲与轻载时停在 305MHz（`load` 为空）；gpu 温度 39–42°C（非温控）；
    - `vulkaninfo`：Turnip Adreno 650（Mesa 25.2.8）正常识别，另有 llvmpipe；adreno `vdd/vddcx` 为 dummy regulator；
  - **实测（2026-12-19 23:33）**：毒蘑菇“开始测试”后 **FPS=2，状态=较差**（1080p，低画质）；
    WebGL 确认走 **freedreno FD650 硬件**（`R=Generic Renderer V=freedreno`，非 llvmpipe）；
    GPU 已锁 670MHz、温度正常；但 **Firefox 父进程 CPU 95–123% / 单核吃满**，内容进程 20–136%；
    X11/Xwayland 下 CPU 同样很高；`MESA_LOADER_DRIVER_OVERRIDE=zink` 画面破碎不可用。
  - 已试：`thyme-gpu-perf.service`（670MHz，无改善）；Firefox `user.js` 强制 WebRender 硬件/WebGL
    （`gfx.webrender.all=true`、`gfx.webrender.software=false`、`layers.acceleration.force-enabled=true`、
    `webgl.force-enabled=true`）；X11 与 zink 对比；窗口最大化已恢复。
  - **进一步定位（23:45–23:50，about:support + 本地 WebGL 测试）**：
    - about:support：`合成: WebRender`、GPU #1 `FD650`（mesa/msm 25.2.8）、`WebGL 1 驱动渲染器: freedreno -- FD650`、
      `窗口协议: wayland`、目标帧率 60、扩展/WebGL2 正常；`WEBRENDER_COMPOSITOR` 被 gfxInfo 列入黑名单（走回退合成）。
    - glmark2-es2（Xwayland，640x360）：**4500–4900 FPS**；本地 WebGL 测试（Firefox）：简单全屏 2340x1080 **53.5 FPS**；
      重度 64×64 步 raymarch 2340x1080：**670MHz=1.33 FPS / 305MHz=0.67 FPS**（正好 2 倍，频率缩放正常）；
      1170x540：4 FPS（670）/ 2 FPS（305）。
    - 毒蘑菇 2 FPS 与本地等效重度 shader（1.33 FPS）同一量级 → **毒蘑菇是 GPU 片段着色器重负载，不是频率/合成/CPU 配置错误**；
      GPU 670 已是最高，锁频有效（相比 305 约 2 倍），简单负载 54 FPS 正常。
  - **结论**：主线 freedreno 下 Adreno 650 跑该体积着色器测试就是很低 FPS；非短时间可修。可选改善：缩小窗口/降低画质
    （FPS 约随分辨率线性提升）、长期做 GPU 供电/OPP（vdd/vddcx dummy、GMU sync_state）与 freedreno 驱动优化。
    保留 `thyme-gpu-perf.service`（670MHz）；`user.js` 强制硬件 WebRender/WebGL 可保留。
  - 排查方向：
    - GPU 频率/devfreq/OPP 是否被限制（`/sys/class/devfreq/*gpu*`、`gpu_opp_table`、thermal throttling）；
    - `a650_zap` / GMU 固件、freedreno 内核驱动（msm/drm）调度、ring/预emption、GPU 负载与功耗；
    - Mesa freedreno/Turnip 版本、着色器缓存、llvmpipe 回退、Vulkan/GL 实际使用情况；
    - CPU 调度/大小核、内存带宽、屏幕 90Hz/合成器负担、后台 SLPI/hexagonrpcd 负载；
    - 采集 `glxinfo -B`、`vulkaninfo --summary`、GPU 频率/占用、帧率日志，对比 XFCE/其他桌面。
- [ ] **最终镜像重建**：把本轮 HBM/音频 2ch S16/ASP 16+780/BOOST4500、传感器服务与 HexagonFS、
  hexagonrpcd 补丁等同步进 `rootfs/ubuntu-gnome` 并重建 `images/thyme-ubuntu-gnome-full.ext4/.simg`；
  保留数据，不随意刷机。
- [ ] **`thyme-audio.service` 启动失败**（不影响实际声音，由 autostart 设置；需修启动时序/返回值）。
- [ ] **基带 / Modem**（已延后；当前只保留传输层/电源，不阻塞桌面与传感器）。
- [ ] 清理调试遗留：hexagonrpcd 调试日志（`/run/thyme-hex.log`、`stdbuf`）、临时 sensors_list 等。
