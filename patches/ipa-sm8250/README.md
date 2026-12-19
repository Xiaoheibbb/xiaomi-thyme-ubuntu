# SM8250 AP IPA bring-up (mainline IPA v4.5 draft)

Status: **experimental, not in the final boot chain**. Breakthrough (Round 20):
- **Root cause of the COMP_CFG hang was the IPA register window base**: IPA
  registers are at `ipa-base + 0x40000 = 0x1e40000` (SRAM at 0x1e50000, GSI at
  0x1e04000). Mapping `ipa-reg` at 0x1e00000 made the first read land in a NoC
  hole. Fix: `ipa-reg = <0x0 0x1e40000 0x0 0x8000>`.
- IPA firmware is put into the initramfs (`scripts/build-ipa-initramfs.sh`) and
  loaded *before* reg/mem init with `pm_runtime_get_sync()` (clock enabled); PAS
  15 returns ret=0 at ~0.95 s.
- SM8250 ICC providers/BCM voter already exist in the base template; the driver
  uses `interconnect_count=1` (config path: config_noc phandle 0x36,
  SNOC_CNOC_MAS=0 → SLAVE_IPA_CFG=20).
- Validated `stop=42` boot: `IPA hardware_config start (version 7)`,
  `IPA COMP_CFG read 0x2f0068`, `limiting IPA memory size to 0x4b20`,
  then `IPA probe stop stage 42 (after ipa_config)`.
- `stop=0` (full probe) still hangs after `ipa_config`, inside `ipa_setup()`;
  the kernel now has `qcom,ipa-probe-stop` stages 430..436 to bisect
  gsi/endpoint/command/mem/table/qmi setup.

Note: entering fastboot from Linux via BCB `boot-fastboot` worked once but is
unreliable; user-assisted fastboot is preferred. Restore `misc` from
`backups/misc-before-fastboot.bin` and `vendor_boot` from
`images/vendor-boot-mic-96m.img` after tests.

## Patches (kernel source: `$SRC/linux-thyme-mainline`, build O= `$BUILD/thyme-kernel`)

- `ipa_data-v4.5.c`: set `.interconnect_count = 0` (SM8250 mainline DT has no ICC providers).
- `ipa_power.c`: guard zero-interconnect init/exit; optional `dev_info` in runtime resume.
- `ipa_smp2p.c`: skip IPA SMP2P when DT has no `qcom,smem-states`; guard exit/irq/reset.
- `ipa_main.c`: `qcom,ipa-probe-stop` DT property for staged probe bisection:
  1 power-init, 2 table-init, 3 smp2p, 4 pm_runtime, 5 config, 6 firmware;
  51–55 inside `ipa_config`, 511–513 inside `ipa_hardware_config`.
- `template-hyperos-ipa.dts`: adds `qcom,ipa@1e00000` (compatible `qcom,sdx55-ipa`),
  reg `ipa-reg` 0x1e00000+0x4000, `ipa-shared` 0x1e50000+0x9000, `gsi` 0x1e04000+0x23000,
  IRQs 0x137/0x1b0, `clocks=<&rpmhcc RPMH_IPA_CLK>`, iommus 0x5c0/0x5c2,
  `memory-region=&ipa_fw_mem` (reserved 0x8c400000), `firmware-name=qcom/sm8250/ipa_fws.mdt`,
  `qcom,gsi-loader="self"`, plus `qcom,ipa-probe-stop=<N>` test property.

## Firmware (staged on device)

Stock vendor firmware copied to `/lib/firmware/qcom/sm8250/`:
`ipa_fws.mdt,b00..b04,elf` and `ipa_uc.mdt,b00..b02,elf` (from
`$BUILD/vendor-stock/firmware/`).

## Build / pack command used

```
TMPDIR=$BUILD/thyme-kernel/tmp make -C $BUILD/linux-thyme-src \
  O=$BUILD/thyme-kernel ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j4 Image.gz
HYPEROS_DTS=src/template-hyperos-ipa.dts DTB_OUT=build/dtb/thyme-ipa.dtb \
KERNEL=$BUILD/thyme-kernel/arch/arm64/boot/Image.gz \
BOOT_OUT=build/boot-ipa.img VENDOR_BOOT_RAW_OUT=build/vendor-boot-ipa.img \
VENDOR_BOOT_OUT=images/vendor-boot-ipa-96m.img DTBO_OUT=build/dtbo-noop-ipa.img \
scripts/build-boot-chain.sh
```

## Next

1. With the phone reliably in fastboot, test `qcom,ipa-probe-stop` = 5, 51, 511, 512, 513
   to locate the stall.
2. Check `IPA runtime_resume`/`power_enable` logs before the stall (clock may not be
   really enabled, or IPA needs GDSC/QMP/MPM power, or `ipa-shared` is at another offset).
3. Once `ipa_config` passes, firmware load (`qcom_mdt_load` + SCM PAS 15) and `ipa_setup`.
4. Then re-test `ipa_qmi_proxy` INIT_DRIVER (CAF layout) and WDS/data.

## Round 21 runtime setup bisect (kernel #15, experimental boot_a)

- Added module param `probe_stop` (`/sys/module/ipa/parameters/probe_stop`) overriding
  DT `qcom,ipa-probe-stop`.
- Boot images in use (experimental, boot_a/vendor_boot_a):
  `build/boot-ipa-rt2.img`, `images/vendor-boot-ipa-rt2-96m.img`; auto DT stop=421.
- Results: setup 431 (gsi_setup) and 433 (command endpoint enable) pass; 435 hangs at
  `ipa_mem_setup -> gsi_trans_commit_wait` (D-state, SSH alive; GSI IRQ 186 count 9,
  IPA IRQ 185 count 0). Memory+config ICC votes are enabled and do not fix it.
- Next: GSI channel/endpoint mapping vs SM8250 CAF data, GSI firmware/error log,
  IPA IRQ type, `sram` property, instrumentation/timeout.

## Round 22 GSI debug (#16–#18)

- USB ACM `/dev/ttyACM0` is a root console; helper `scripts/console-exec.py`.
- Added `gsi_enable` (write MCS_CFG=1, GSI_CFG=0x205) and `gsi_readonly` debug params,
  GSI register dump (`gsi_debug_status`), and `gsi_trans_commit_wait` 2 s timeout +
  dump + panic (for pstore). Kernel #18 fixes #17's early-return crash.
- #18 first boot showed rootfs I/O hang (jbd2/sda35 D, load 45, sshd/ps blocked);
  console survived and reboot restored #15. Retest #18 needed before trusting its results.

## Round 23: setup completes with skip_ipa_cmds; GSI command still broken

- GSI software state at hang: channel 9 STARTED, TRE ring index 4, committed trans 1, evt ring
  0, no completion/error/IRQ; CAF IPA_4_5 APPS_CMD_PROD confirms endpoint 7 / channel 9.
- GSI_CFG (0x0) and MCS_CFG (0xB000) **reads and writes hard-hang** the unit (even GSI_CFG alone
  at stage433); never access them.
- New params: `skip_ipa_cmds=1` skips `ipa_mem_setup`/`ipa_table_setup`; `force_full=1` runs the
  full probe despite DT stop=421. Result: `IPA driver setup completed successfully`, driver bound,
  `wwan0qmi0/qcdm0/efs0/mbim0` attached. GSI channel-stop commands still time out on runtime
  suspend (`GSI command 2 ... timed out`).
- INIT_DRIVER: 5 layouts (CAF old, full, CAF2, v3, v2) sent 151 B to 0x47 after IPA setup;
  all got no response. Next: GSI command execution (MCS/escape/GSI_CFG access), SMP2P "ipa",
  AP tables/memory init.

## Round 24–26: register access hard-hangs; skip_ipa_cmds + force_full; final chain

- GSI_CFG (0x0) and MCS_CFG (0xB000) offsets confirmed against downstream
  `dump/ipa4.5/gsi_hwio.h`; reading either, writing both, writing GSI_CFG alone, and writing
  MCS_CFG alone all hard-hang the device (even at stage433 with no command). Do not touch them.
- Added `skip_ipa_cmds=1` (skip `ipa_mem_setup`/`ipa_table_setup`) and `force_full=1`
  (override DT stop=421): `IPA driver setup completed successfully`, driver bound, wwan ports
  attached. Also `cmd_channel`/`cmd_endpoint` overrides and GSI software-state dump.
- INIT_DRIVER against 0x47 still gets no response (5 layouts + auto-bind-at-boot test).
  LTE registration had been verified earlier; data/calls blocked by AP IPA/GSI, user-deprioritized.
- Final kernel #26 (`build/thyme-kernel/arch/arm64/boot/Image.gz`) is built with all debug
  params defaulting to off/DT stop=421; boot image final: `images/boot-thyme-v26-ipa-stage421.img`.
