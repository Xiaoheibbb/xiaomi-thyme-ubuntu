# Release v1.0.0 — Xiaomi 10S (thyme) Ubuntu 24.04 GNOME

**Date:** 2026-12-20
**Assets:** boot.img, vendor_boot.img, dtbo.img, vbmeta.img, vbmeta_system.img,
rootfs.simg.zst (~1.5GB), flash.sh, FLASHING.md, KNOWN-ISSUES.md, README.md,
experimental/boot-sensors.img, experimental/vendor_boot-sensors.img, SHA256SUMS.

## Highlights
- Ubuntu 24.04.5 LTS GNOME 46 + systemd on mainline Linux 7.2.0-rc5-sm8250-modem.
- Display HBM 800nit (`ctl_display=0x28`), CABC off, 90Hz; FTS touch; no fractional scaling.
- Speaker: 2ch S16_LE + ASP + Analog PCM Volume=16 + Digital PCM Volume=780 + BOOST4500.
- Camera capture (libcamera 0.7 / qcam / thyme-camera-capture), battery/UPower, suspend/power key,
  OTG host, WiFi, Bluetooth controller, USB ECM/ACM + SSH, Firefox hardware WebGL/WebRender prefs.
- GPU 670MHz service (`thyme-gpu-perf.service`).
- Clean rootfs: no WiFi credentials, no SSH host/user keys, no browser profiles, clean home,
  machine-id cleared; SSH host keys generated on first boot. Default user `thyme` / password `thyme`
  (change after first login!).
- Sensors infrastructure: HexagonFS registry pipeline complete; `SNS_REG_INIT` fixed;
  sensor_process generates 4534B `sns_reg.conf`. Services disabled by default (still broken).

## Known issues in v1.0.0
- Gyroscope + accelerometer: **not working** — SEE/LSM6DSO I2C transfer timeout
  (`sns_com_port_i2c.c:230`). See KNOWN-ISSUES §B1.
- GPU “毒蘑菇” benchmark: **FPS=2** — GPU-bound heavy shader on freedreno; 670MHz is correct,
  not thermal. Simple 3D 53–54 FPS; glmark2 4500+. See §B2.
- Baseband data/calls deferred; camera basic capture only; earpiece/3.5mm/BT audio untested.
- Only slot A supported; no OTA. `--rootfs` install wipes userdata.

## Verification status
- Boot/vendor_boot/dtbo/vbmeta SHA256 match the known-good chains used on the device
  (stable: 9b6679f0… / a1bcba84… / 2c20ae50…; experimental: 9713f4aa… / 3cb19b70…).
- Rootfs image (12GB ext4 / 4.4GB sparse) built from sanitized `rootfs/ubuntu-gnome` and inspected
  with debugfs (hostname/host keys/home/units/nm/wpa/syspref/HFS/encrypted password hash).
  **The new rootfs image has not been flashed to the author's device in this release** (data
  preservation); the live device was running the same packages/overlay before the image rebuild.
  If you hit issues on first install, please report and fall back to the stable boot chain.

## Flash
See FLASHING.md. Quick:
```sh
zstd -d -T0 -o rootfs.simg rootfs.simg.zst
sha256sum -c SHA256SUMS
./flash.sh --rootfs --confirm        # wipes userdata
```
**Never flash persist / modemst1 / modemst2 / fsg / fsc.**
