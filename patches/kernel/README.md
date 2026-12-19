# Kernel changes (Linux 7.2-rc5 based)

Copy these files over the matching paths in the mainline kernel source, then build with
`configs/kernel.config` (see docs/BUILD.md).

| File | Target path | Purpose |
|---|---|---|
| `fastrpc.c` | `drivers/misc/fastrpc.c` | SENSORS_PD remote heap patch, probe-fail tolerant (`qcom,vmids` re-assign -22), sensor fastrpc bring-up |
| `q6asm-dai.c` | `sound/soc/qcom/qdsp6/q6asm-dai.c` | 2ch S16_LE playback (speaker fix) |
| `sm8250.c` | `sound/soc/qcom/sm8250.c` | BE fixup for speaker / CS35L41 path |
| `panel-j2-mp-42-02-0b-dsc.c` | `drivers/gpu/drm/panel/panel-j2-mp-42-02-0b-dsc.c` | HBM / DC / brightness control for the 10S panel |

Device tree: `../dts/template-hyperos-ipa.dts` (incorporates HyperOS IPA base, display/touch,
camera nodes, fastrpc memory/vmids, sensor power LDOs, BOOST4500 audio).

**Important:** these files are full modified files, not minimal diffs, because the original
project build tree had no clean git baseline. Diff against upstream Linux 7.2-rc5 if you need
to review the exact changes. Kernel is GPL-2.0; redistribution must comply with GPL.
