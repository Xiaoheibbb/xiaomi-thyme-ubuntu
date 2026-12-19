# Changelog

## v1.0.0 — 2026-12-20

First packaged open-source release of the Xiaomi 10S (thyme) Ubuntu 24.04 GNOME port.

### Release images
- Stable boot chain: `boot-thyme-2ch.img` (2ch S16 audio, HBM/display) + `vendor-boot-thyme-boost4500-96m.img` + `dtbo-noop-a.img`.
- Experimental sensors chain: `boot-thyme-sensors-heap4.img` + `vendor-boot-thyme-sensorpower-96m.img` (same dtbo).
  **Sensors still do not work** (SEE/LSM6DSO I2C timeout), services disabled by default.
- Rootfs: Ubuntu 24.04.5 LTS GNOME 46 + systemd, 12GB ext4 / ~4.4GB sparse; rebuilt from sanitized
  `rootfs/ubuntu-gnome` + latest overlay (HBM/display/audio/GPU/Firefox/camera/UPower).

### Fixed / verified in this release
- **Display**: HBM 800 nit (`ctl_display=0x28`), CABC off, 90Hz 1080x2340; no flicker.
- **Touch**: FTS; disable fractional scaling → normal touch.
- **Speaker**: 2ch S16_LE + ASP + Analog PCM Volume=16 + Digital PCM Volume=780 + BOOST4500.
  Audio boot script fixed in image; autostart updated (16/780, unmute).
- **Camera**: libcamera 0.7 + qcam + `thyme-camera-capture` capture verified.
- **Battery/UPower**, suspend/power key/dock, OTG host, WiFi, Bluetooth controller, USB ECM/ACM + SSH,
  GNOME desktop, Firefox hardware WebGL/WebRender prefs.
- **GPU**: 670MHz service (`thyme-gpu-perf.service`), 53–54 FPS simple fullscreen 3D, glmark2 4500+.
- **Sensors infrastructure**: HexagonFS registry/config writes, 16KB FastRPC buffers, O_TRUNC,
  create-on-write, real `rename(temp.json → /sns_reg_config)`, `hw_platform=THYME`, `sns_registry`
  properties; `SNS_REG_INIT` crash eliminated; `sensor_process` generates 4534B `sns_reg.conf`.
- **Clean image**: no WiFi credentials, no SSH host/user private keys (host keys regenerated on first
  boot), no browser profiles, clean `/home/thyme`, machine-id cleared, Bluetooth pairings cleared.
- **Release tooling**: `flash.sh` (stable / `--rootfs` / `--experimental-sensors`), flashing guide,
  known-issues, build guide, patched hexagonrpcd source, kernel/DTS patches, overlay, scripts.

### Known unfixed / limitations
- **Gyroscope + accelerometer**: not working. Registry pipeline done; last blocker is SEE I2C
  transfer timeout to LSM6DSO (`sns_com_port_i2c.c:230`). See `docs/KNOWN-ISSUES.md` §B1.
- **GPU “毒蘑菇” benchmark**: ~2 FPS; GPU-bound heavy shader on freedreno (670MHz correct, not thermal).
  Simple 3D is 53–54 FPS. See §B2.
- **Baseband data/calls**: deferred (IPA/GSI); no mobile data/call.
- Camera only basic capture; earpiece/3.5mm/BT audio untested; NFC/haptics untested.
- A/B: only slot A supported; no OTA; rootfs-only upgrade requires flashing userdata (wipes data).

### Historical milestones (pre-v1.0.0)
See `docs/AUDIO-STATUS.md` and the project round logs for earlier XFCE →
GNOME migration, boot-chain bring-up, audio research, camera, UPower and baseband work.
