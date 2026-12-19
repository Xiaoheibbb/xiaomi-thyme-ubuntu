# Xiaomi Mi 10S (thyme / SM8250-AC) — audio status

Live-device investigation on Ubuntu XFCE, kernel **`7.2.0-rc5-sm8250-modem #11`**
(`uname -v`: `#11 SMP PREEMPT Sun Oct 18 01:07:53 CST 2026`), card 1
`XIAOMI-UMI-WCD9380-CS35L41-VA-DMIC`, 2026-12-18.
No reboot/flash was performed by this investigation; the device is shared with
modem/kernel work.

## 1. TL;DR

| Path | Status | Notes |
|---|---|---|
| **Speaker (CS35L41 L/R)** | **Works driver-side; audible confirmation still needed** | Authentic J2S firmware installed; `#11` loads `cirrus/cs35l41-dsp1-spk-prot-thyme-l/r.wmfw/.bin`; `speaker-test` RC=0; full DAPM chain On; DSP running; clean power-down; zero audio errors in dmesg. **Re-verified after the 15:36 reboot using `thyme-audio-setup --test` (test7): RC=0, 0 error lines, firmware persisted.** |
| **Headphone (WCD938x HPHL/HPHR)** | **Path sets up driver-side; audible confirmation needed with a 3.5 mm headset** | `speaker-test` RC=0, q6afe port `0xb030` starts, rxmacro + WCD938x DAPM chain On, no WCD register errors during playback. |
| **Earpiece (WCD938x EAR)** | **Not verified** (reboot paused testing) | No EAR route in DTB; candidate mixer sequence in §6; `--earpiece` is experimental. |
| **Mic capture (WCD938x ADC/DMIC → TX macro)** | **Blocked by missing DTS routes** | DTB lacks the `TX SWR_ADCx ← ADCx_OUTPUT` / `TX SWR_DMICx ← DMICx_OUTPUT` bridge routes present in `sm8250-mtp.dts` and `sm8250-xiaomi-lmi.dts`. Exact diff in §7; drivers/codec are present, no kernel driver change identified. |
| **Old #11 vs newer kernel** | **#11 is NOT the blocker for speaker/headphone** | #11's Image already contains `wm_adsp` system_name+suffix logic, `cirrus,subsystem-id`, TERT RX-slot handling and q6afe patches (verified in the binary and live: #11 loads `-thyme-l/r.wmfw`). The blocker was missing firmware files + mixer routing. |

**Caveat on "works":** I cannot hear the device. "Works" above means the ALSA/Q6/
codec side completes with no errors and every DAPM widget in the signal path is
powered (`On`) while the stream is active. A human ear check (or acoustic loopback
once mic capture works) is still required to confirm sound leaves the speakers.

## 2. CS35L41 firmware (the actual fix)

Authentic Xiaomi J2S (thyme) firmware was recovered from the HyperOS 2.0.206
`OurSky_Mi10s_OS2.0.206.0.VOBCNXM_A15_d10c0.zip` → `super.img.zst` → LP `vendor_a`
(byte offset 7,133,462,528), path `firmware/cs35l41-*`. See
[`firmware/README.md`](firmware/README.md) for full provenance and stock→thyme
mapping. Summary:

| Staged file (`/lib/firmware/cirrus/`) | Size | SHA-256 | Stock origin |
|---|---|---|---|
| `cs35l41-dsp1-spk-prot-thyme-l.wmfw` | 31064 | `548e7ae611a0c28e…c2167` | `cs35l41-dsp1-spk-prot-revb2.wmfw` (ts `0x5ddc3d36`, 2019-11-25 20:44:38 GMT) |
| `cs35l41-dsp1-spk-prot-thyme-r.wmfw` | 31064 | `548e7ae611a0c28e…c2167` | same file |
| `cs35l41-dsp1-spk-prot-thyme-l.bin` | 4132 | `bf15d9806e075d85…9111f` | `cs35l41-dsp1-spk-prot-revb2.bin` (`…J2S\DC_detection\613\…-revb2.bin`) |
| `cs35l41-dsp1-spk-prot-thyme-r.bin` | 4136 | `820aeab27eca0db2…42d3` | `cs35l41-dsp1-spk-prot-RCV-revb2.bin` (`…J2S\DC_detection\613\…-RCV-revb2.bin`) |

These match the author's working #17 log **exactly** (timestamp/date, both
Protection paths, `Firmware: 400a4 vendor: 0x2 v0.3.0, 1 algorithms`). The
linux-firmware "generic `-revb2`" files are a *different* build (31412 B, ts
`0x5deaa7ae`, 2019-12-06) — do not substitute them for the J2S tune.

Staged in three places:
- guest `/lib/firmware/cirrus/` (live, persists on rootfs across reboot)
- `ubuntu-thyme/rootfs/ubuntu/usr/lib/firmware/cirrus/` (`/lib` → `usr/lib`)
- `ubuntu-thyme/audio-research/firmware/cirrus/` (canonical backup + README)

Power-cycle behaviour (observed):
- generic non-revb2 `cs35l41-dsp1-spk-prot.wmfw` + `.bin` → loads, but at stream stop
  `cs35l41 … Failed to set mailbox cmd 1 (status 0)` (PAUSE not acknowledged).
- revb2 `-thyme-l/r` files (fallback generic-revb2 copy in test2, authentic J2S in
  tests 3/4) → load fine, DSP runs, **no mailbox error**, clean power-down.

## 3. Kernel #11 vs newer kernel source (answer)

**Not the blocker.** Evidence:

1. `src/template-Image` is byte-identical to `out/kernel` (sha256 `b49148617643…`),
   contains the `#11 SMP PREEMPT Sun Oct 18 01:07:53 CST 2026` banner and:
   - `%s%s-%s-%s-%s-%s.%s` + `%s%s-%s-%s-%s.%s` + `%s%s-%s-%s.%s`,
     `Failed to request firmware <%s>%s-%s-%s<-%s<%s>>.wmfw` (`wm_adsp` naming),
   - `cirrus,subsystem-id`, `Subsystem ID: %s` (`cs35l41_get_system_name`),
   - `RX slots=%u,%u` / `SM8250 startup: codec` / `SM8250 init: set_sysclk` (sm8250.c
     TERT_MI2S_RX per-codec `set_fmt/sysclk/channel_map` + `of_machine_is_compatible("xiaomi,thyme")`),
   - `Q6AFE i2s prepare`, `Q6I2S hw_params`, `port_start ok` (q6afe debug patches),
   - `Firmware status is invalid`, `Failed to read firmware status`
     (cs35l41 `dsp_audio_ev` already-RUNNING fix),
   - `Failed to set mailbox cmd` (the new error text from upstream cs35l41-lib).
2. Live #11 loaded `cirrus/cs35l41-dsp1-spk-prot-thyme-l.wmfw` / `-r.wmfw` from
   `/lib/firmware/cirrus/` after the files were installed, and debugfs reported:
   `wmfw_file_name=cirrus/cs35l41-dsp1-spk-prot-thyme-l.wmfw`,
   `bin_file_name=cirrus/cs35l41-dsp1-spk-prot-thyme-l.bin`,
   `fw_id=0x000400a4`, `fw_version=0x00000300`.
3. Live #11 printed `SM8250 startup: codec[0] RX slots=1,0`, `codec[1] RX slots=0,1`
   — the thyme-specific RX-slot logic from the source tree is present.

The only audio-relevant difference seen vs the author's #17 log: **WCD938x MBHC
boot errors on #11** (`Impedance detect ramp error, c1=0, x1=0x0` ×3 at 3.15–3.90 s
on this boot; an earlier #11 boot logged 60× `ASoC error (-16) … register 0x3125`
and `wcd_measure_adc_once: adc complete: 0, adc timeout: 1` from 5.7 s on).
The author's #17 log has none. These are MBHC jack/impedance measurements, not
playback; playback DAPM and the WCD938x HP route still work on #11. If headset
jack/button detection remains flaky on the new kernel, diff `wcd938x.c` /
`wcd-mbhc-v2.c` / SoundWire handling between #11 and the newer tree; it is not
needed for speaker playback.

Also note: `thyme-boot.sh` in `overlay/etc/` already launches
`/usr/local/bin/thyme-audio-setup` in the background if executable (lines 152–155).

## 4. Exact mixer controls (tested)

Card number: `1` (`XIAOMIUMIWCD938`, model `XIAOMI-UMI-WCD9380-CS35L41-VA-DMIC`);
card 0 is Loopback. The old `scripts/audio-test.sh` parsed `card 1:` with the colon
into `CARD`, which made every `amixer -c "$CARD"` and `plughw:$CARD,0` fail; fixed
in `scripts/audio-setup.sh` (`sub(/:$/,"",x)`).

### Speaker — MultiMedia1 → TERT_MI2S_RX → CS35L41 L (3-0040) / R (3-0042)

```
amixer -c1 cset name='TERT_MI2S_RX Audio Mixer MultiMedia1' 1
amixer -c1 cset name='RX_CODEC_DMA_RX_0 Audio Mixer MultiMedia1' 0   # avoid WCD BE
amixer -c1 cset name='L PCM Source' 1          # 1 = DSP (0 = ASP bypass)
amixer -c1 cset name='R PCM Source' 1
amixer -c1 cset name='L DSP RX1 Source' 1      # 1 = ASPRX1
amixer -c1 cset name='R DSP RX1 Source' 1
amixer -c1 cset name='L DSP1 Firmware' 9       # 9 = Protection (default)
amixer -c1 cset name='R DSP1 Firmware' 9
```

DTS `sound/audio-routing` already provides the rest:
`MM_DL1 ← MultiMedia1 Playback`, `L/R ASPRX1 ← MM_DL1`,
`L/R DSP RX1 Source ← L/R ASPRX1`, `L/R DSP1 ← L/R DSP RX1 Source`,
`L/R PCM Source ← L/R DSP1`. `L/R DSP1 Preload` stays Off.

DAPM observed during playback (debugfs, test3/test4):

```
L/R ASPRX1: On (R18432/0x4800 mask 0x10000)
L/R DSP RX1 Source: On      L/R DSP1: On      L/R DSP1 Preloader: On
L/R PCM Source: On          L/R CLASS H: On
L/R Main AMP: On (R8216/0x2018 mask 0x1)      L/R SPK: On
```
DSP debugfs during playback: `running=Y booted=Y fw_version=0x300 fw_id=0x400a4`.
`speaker-test -D plughw:1,0 -t sine -f 440 -c 2 -l 1`: exit 0, dmesg:
`Q6I2S hw_params: ch=2 width=16 rate=48000 sd_line_mask=0x2`,
`Q6AFE port_start ok: port_id=0x1004 cfg_type=0x1020d`,
`thyme-l/r.wmfw`/`.bin` load, `Legacy support not available` (benign wm_adsp info),
then clean power-down, no error lines.

### Headphone — MultiMedia1 → RX_CODEC_DMA_RX_0 → rxmacro → WCD938x HPHL/HPHR

```
amixer -c1 cset name='TERT_MI2S_RX Audio Mixer MultiMedia1' 0
amixer -c1 cset name='RX_CODEC_DMA_RX_0 Audio Mixer MultiMedia1' 1
amixer -c1 cset name='RX_MACRO RX0 MUX' 1          # 1 = AIF1_PB
amixer -c1 cset name='RX_MACRO RX1 MUX' 1
amixer -c1 cset name='RX INT0_1 MIX1 INP0' 5       # 5 = RX0
amixer -c1 cset name='RX INT1_1 MIX1 INP0' 6       # 6 = RX1
amixer -c1 cset name='RX INT0_1 INTERP' 1          # 1 = RX INT0_1 MIX1
amixer -c1 cset name='RX INT1_1 INTERP' 1
amixer -c1 cset name='RX INT0_2 MUX' 1             # 1 = RX0
amixer -c1 cset name='RX INT1_2 MUX' 2             # 2 = RX1
amixer -c1 cset name='RX INT0_2 INTERP' 1
amixer -c1 cset name='RX INT1_2 INTERP' 1
amixer -c1 cset name='RX INT0 DEM MUX' 1           # 1 = CLSH_DSM_OUT
amixer -c1 cset name='RX INT1 DEM MUX' 1
amixer -c1 cset name='RX_HPH PWR Mode' 1           # 1 = LOHIFI
amixer -c1 cset name='RX HPH Mode' 4               # 4 = CLS_H_LOHIFI
amixer -c1 cset name='HPHL Switch' 1               # WCD938x SoundWire RX port enables
amixer -c1 cset name='HPHR Switch' 1
amixer -c1 cset name='HPHL_COMP Switch' 1
amixer -c1 cset name='HPHR_COMP Switch' 1
amixer -c1 cset name='HPHL_RDAC Switch' 1          # DAPM RDAC mixers
amixer -c1 cset name='HPHR_RDAC Switch' 1
```

DTS routes used: `IN1_HPHL ← HPHL_OUT`, `IN2_HPHR ← HPHR_OUT` (rxmacro →
WCD938x; WCD938x internal `RX1 ← IN1_HPHL → RDAC1 → HPHL_RDAC → HPHL PGA → HPHL`,
same for HPHR).

Observed during `speaker-test` (test5/test5b, exit 0):
- `qcom-q6afe … port_start ok: port_id=0xb030 cfg_type=0x102b8`
- rxmacro DAPM On: `RX AIF1 PB`, `RX_MACRO RX0/1 MUX`, `RX_RX0/1`,
  `RX INT0/1_1 INTERP`, `RX INT0/1 DEM MUX`, `HPHL_OUT`, `HPHR_OUT`.
- WCD938x DAPM On: `IN1_HPHL`, `IN2_HPHR`, `RX1`, `RX2`, `RDAC1`, `RDAC2`,
  `HPHL_RDAC`, `HPHR_RDAC`, `HPHL PGA`, `HPHR PGA`, `HPHL`, `HPHR`, `RXCLK`,
  `VDD_BUCK`, `CLS_H_PORT`.
- No WCD938x register errors during playback.
- Note: `WCD AIF1 Playback` DAI widget showed `Off … stream active`; on this
  SoundWire design the audio path is carried by the rxmacro `HPHL_OUT`/`HPHR_OUT`
  → `IN1_HPHL`/`IN2_HPHR` DAPM links, and that chain is On. Upstream `sm8250-mtp`
  uses the same topology for WCD938x headphones.
- Because the DTS routes `L/R ASPRX1 ← MM_DL1 ← MultiMedia1 Playback`
  unconditionally, CS35L41 still powers and loads its firmware on MultiMedia1
  during headphone tests (no TERT I2S started; harmless). For a clean
  headphone-only stream, `MultiMedia2` (`RX_CODEC_DMA_RX_0 Audio Mixer MultiMedia2=1`,
  play `plughw:1,1`) is untested but should avoid powering the amps.

## 5. Error analysis

| Log message | Verdict |
|---|---|
| `cs35l41 … Failed to set mailbox cmd 1 (status 0)` | **Caused by old generic non-revb2 `cs35l41-dsp1-spk-prot.wmfw/.bin`.** cmd 1 = `CSPL_MBOX_CMD_PAUSE`, status 0 = `RUNNING`. Happens only at stream stop (PRE_PMD). Gone with J2S `-revb2` wmfw/bin. |
| `MultiMedia1: ASoC: no backend DAIs enabled for MultiMedia1` | q6routing FE→BE mixer (`TERT_MI2S_RX Audio Mixer MultiMedia1`, or `RX_CODEC_DMA_RX_0 Audio Mixer MultiMedia1` for HP) was not enabled before opening the PCM. With the route set first it does not occur. Likely also hit earlier via the `audio-test.sh` `CARD=1:` bug. |
| `cs35l41 … DSP1: Legacy support not available` | Benign informational line from wm_adsp/bin load. |
| `wcd938x_codec … Impedance detect ramp error, c1=0, x1=0x0` (×3 at boot) | MBHC jack/impedance detection; **non-fatal** — card registers, WCD playback DAPM/stream work. |
| `wcd938x_codec … ASoC error (-16) … register 0x3125` + `wcd_measure_adc_once: adc timeout: 1` (seen on an earlier #11 boot, 60×) | MBHC ADC measurement timing out; jack/button detection. Not seen in the current boot or during playback. Author's #17 log has neither. If headset detect is needed, investigate MBHC/SoundWire; not a playback blocker. |
| `qcom-soundwire … din/dout-ports mismatch with controller` | Benign DT/controller port count warnings; WCD938x binds both SoundWire devices. |

## 6. Earpiece (not verified)

The DTB has no route for the WCD938x `EAR` output (only `IN1_HPHL ← HPHL_OUT`,
`IN2_HPHR ← HPHR_OUT`, `AMIC*`). Candidate path reusing the already-routed
`RX1` (from `HPHL_OUT → IN1_HPHL`): WCD938x internal routes
`RX1 → RDAC3_MUX → RDAC3 → EAR_RDAC → EAR PGA → EAR`. Mixer sequence to try
(`scripts/audio-setup.sh --earpiece`, then play `plughw:1,0`):

```
amixer -c1 cset name='RDAC3_MUX' 0            # 0 = RX1
amixer -c1 cset name='EAR_RDAC Switch' 1
amixer -c1 cset name='RX_EAR Mode Switch' 1
amixer -c1 cset name='EAR_PA Volume' 12
```
then check `/sys/kernel/debug/asoc/XIAOMI-UMI-WCD9380-CS35L41-VA-DMIC/audio-codec/dapm/EAR`
is `On` and listen at the earpiece. In the headphone test `EAR`/`EAR_RDAC` were
`Off` as expected. If `EAR` stays `Off` with `RDAC3_MUX=RX1`, the machine routing
needs work; if the earpiece is physically on `AUX`/`RX3`, the `AUX_OUT` ↔ `IN3_AUX`
route is missing from the DT as well (rxmacro has `AUX_OUT`, WCD938x has `IN3_AUX`).
No change was made to the shared DTS; test after reboot.

## 7. Mic capture — DTS gap and exact diff

**Current DTB cannot power the WCD938x capture path.** The WCD938x drivers are
present and the capture BE link exists (`WCD Capture`: `TX_CODEC_DMA_TX_3` ←
`wcd938x 1` + `swr2` + `txmacro`; FE `MultiMedia3` with `MultiMedia3 Capture ← MM_UL3`),
but `audio-routing` lacks the WCD938x → TX-macro bridge routes that
`sm8250-mtp.dts` (`arch/arm64/boot/dts/qcom/sm8250-mtp.dts:667-679`) and
`sm8250-xiaomi-lmi.dts:1191-1194` have. `wcd938x`'s internal
`ADCx ← AMICx` routes are already in the codec driver; the missing part is
`ADCx_OUTPUT → TX SWR_ADCx` (and `DMICx_OUTPUT → TX SWR_DMICx`).

### 7a. `ubuntu-thyme/src/template-hyperos-full.dts` (DTB used by current boot image)

Line 6809 is the single-line `audio-routing = "L ASPRX1", "MM_DL1", … "MultiMedia3 Capture", "MM_UL3";`.
Append the following pairs before the closing `;` (i.e. replace the trailing
`"MultiMedia3 Capture", "MM_UL3";` with the list below):

```diff
-		audio-routing = "L ASPRX1", "MM_DL1", … "MultiMedia3 Capture", "MM_UL3";
+		audio-routing = "L ASPRX1", "MM_DL1", … "MultiMedia3 Capture", "MM_UL3",
+			"TX SWR_ADC0", "ADC1_OUTPUT",
+			"TX SWR_ADC1", "ADC2_OUTPUT",
+			"TX SWR_ADC2", "ADC3_OUTPUT",
+			"TX SWR_ADC3", "ADC4_OUTPUT",
+			"TX SWR_DMIC0", "DMIC1_OUTPUT",
+			"TX SWR_DMIC1", "DMIC2_OUTPUT",
+			"TX SWR_DMIC2", "DMIC3_OUTPUT",
+			"TX SWR_DMIC3", "DMIC4_OUTPUT",
+			"TX SWR_DMIC4", "DMIC5_OUTPUT",
+			"TX SWR_DMIC5", "DMIC6_OUTPUT",
+			"TX SWR_DMIC6", "DMIC7_OUTPUT",
+			"TX SWR_DMIC7", "DMIC8_OUTPUT";
```
(The `…` is the existing line content; only the tail changes. `template-hyperos-full-base0.dts`
has the same stock routing if that file is used for a rebuild.)

### 7b. `ubuntu-thyme/src/linux-thyme-mainline/arch/arm64/boot/dts/qcom/sm8250-xiaomi-thyme.dts`

`audio-routing` is lines 1505–1522; change line 1522 and append:

```diff
 		"MM_DL1",  "MultiMedia1 Playback",
 		"MM_DL2",  "MultiMedia2 Playback",
-		"MultiMedia3 Capture", "MM_UL3";
+		"MultiMedia3 Capture", "MM_UL3",
+		"TX SWR_ADC0", "ADC1_OUTPUT",
+		"TX SWR_ADC1", "ADC2_OUTPUT",
+		"TX SWR_ADC2", "ADC3_OUTPUT",
+		"TX SWR_ADC3", "ADC4_OUTPUT",
+		"TX SWR_DMIC0", "DMIC1_OUTPUT",
+		"TX SWR_DMIC1", "DMIC2_OUTPUT",
+		"TX SWR_DMIC2", "DMIC3_OUTPUT",
+		"TX SWR_DMIC3", "DMIC4_OUTPUT",
+		"TX SWR_DMIC4", "DMIC5_OUTPUT",
+		"TX SWR_DMIC5", "DMIC6_OUTPUT",
+		"TX SWR_DMIC6", "DMIC7_OUTPUT",
+		"TX SWR_DMIC7", "DMIC8_OUTPUT";
```

Reference: `sm8250-mtp.dts:667-679` (same list; MTP does not list `"ADC1","AMIC1"`
either — the WCD938x driver already routes `ADC1 ← AMIC1`, and our DTB already has
`"AMIC1","MIC BIAS1"` … `"AMIC5","MIC BIAS4"`). `sm8250-xiaomi-lmi.dts` also lists
`"ADC1","AMIC1"` … `"ADC4","AMIC4"`; harmless if added, not required.

### 7c. Capture test once the DTS patch is in

`scripts/audio-setup.sh --mic --test-mic` performs (WCD938x analog mic 1 example):

```
amixer -c1 cset name='MultiMedia3 Mixer TX_CODEC_DMA_TX_3' 1
amixer -c1 cset name='TX DEC0 MUX' 1          # 1 = SWR_MIC
amixer -c1 cset name='TX SMIC MUX0' 1         # 1 = ADC0 (from TX SWR_ADC0)
amixer -c1 cset name='ADC1 Switch' 1          # WCD938x SWR TX port enable
amixer -c1 cset name='ADC1_MIXER Switch' 1
arecord -D plughw:1,3 -f S16_LE -r 48000 -c 2 -d 3 /tmp/thyme-mic.wav
```
(`--test-mic` uses `plughw:1,3` when `MultiMedia3 Mixer TX_CODEC_DMA_TX_3` exists,
else `plughw:1,0`.) DAPM to verify: `ADC1 → ADC1_MIXER → ADC1_OUTPUT →
TX SWR_ADC0 → TX SMIC MUX0 → TX DEC0 MUX → TX_AIF1_CAP Mixer → TX_AIF1 CAP`.
For a WCD938x digital mic use `TX DEC0 MUX = 1 (SWR_MIC)`,
`TX SMIC MUX0 = 5 (SWR_DMIC0)`, `DMIC1 Switch = 1`, `DMIC1_MIXER Switch = 1`
(mapping `DMIC1_OUTPUT → TX SWR_DMIC0`); which physical mic is which (AMIC1/2/3/5
or DMIC1..N) was not established — try in order and watch for non-zero capture
data. The DT also has no VA-macro DAI link (`VA_CODEC_DMA_TX_0` mixer exists but
no BE link); if the "VA-DMIC" mics are wired to the VA macro, that would be a
separate DTS addition (check whether WCD938x DMIC path already covers them first).

## 8. Script, files, evidence

- **`scripts/audio-setup.sh`** — idempotent guest script (tested on #11):
  - default/`--speaker`: applies speaker routing (this is what the boot hook runs; no playback)
  - `--headphone`: applies WCD938x HP routing; `--earpiece`: experimental EAR
  - `--mic`: experimental capture prep
  - `--test`, `--test-hp`, `--test-mic`: playback/capture tests with dmesg delta + DAPM dump
  - `--status`: card/mixer/firmware/dmesg summary; `--wait N`, `--verbose`, `CARD=1`
  - Installed on live guest at **`/usr/local/bin/thyme-audio-setup`** (persists on
    rootfs; `overlay/etc/thyme-boot.sh` already launches it if executable).
  - Verified: `--status` OK; default mode applied 8/8 controls (`applied 8 controls,
    0 missing`), and test3/test4 used exactly these speaker controls.
  - **Post-reboot verification (test7):** after the 15:36 reboot, `/usr/local/bin/thyme-audio-setup --test`
    applied 8/8 controls, loaded `thyme-l/r.wmfw/.bin` (stamps `0x5ddc3d36`, J2S
    Protection paths), started q6afe port `0x1004`, finished `speaker-test` with
    RC=0 and `audio error lines in delta: 0`. Firmware and script survived reboot.
  - Note: the current guest `/etc/thyme-boot.sh` is still the old copy (no audio
    hook; `/tmp/thyme-audio.log` empty) — persistence's updated overlay/boot hook
    has not been deployed to the live rootfs yet. The script itself is installed at
    `/usr/local/bin/thyme-audio-setup` and will be picked up once the hook is in place.
- **`audio-research/firmware/`** — authentic 4 files + `README.md` (provenance,
  hashes, stock→thyme mapping). Also staged in `rootfs/ubuntu/usr/lib/firmware/cirrus/`.
- **`logs/audio/`** evidence:
  - `guest-state-2223.txt` — full cards/PCM/mixer/contents/dmesg baseline
  - `test1-routing-generic-2235.log` — routing only, generic non-revb2 fw → mailbox cmd 1 error
  - `test2-thyme-fw-2236.log` — fallback revb2 files → loads `-thyme-l/r`, no mailbox error
  - `test3-authentic-fw-dsp-2242.log`, `test4-clean-speaker-2243.log` — authentic J2S fw, DSP path, clean RC=0
  - `test5-headphone-2246.log`, `test5b-headphone-dapm-2247.log` — WCD938x headphone path + DAPM
  - `test6-script-verify-2250.log` — audio-setup.sh validation
  - `test7-postreboot-script-test-*.log` — fresh-boot `thyme-audio-setup --test` (RC=0, 0 error lines)
  - `final-state-*.log` — post-reboot firmware/script/route/dmesg snapshot
- Scratch used during recovery: `/var/tmp/audio-scratch/` (OurSky super/vendor images;
  can be deleted; authentic files are copied to the paths above).

## 9. Remaining blockers / next steps (after reboot / new kernel)

1. **After reboot:** run `/usr/local/bin/thyme-audio-setup --test` (or
   `sh ubuntu-thyme/scripts/audio-setup.sh --test` copied to guest). Confirm 440 Hz
   is audible from the speakers. The boot hook already applies the speaker route.
2. **Headphone:** plug in a 3.5 mm headset, run `--test-hp`; confirm audio in
   earpieces and check whether WCD938x MBHC errors still appear on the new kernel.
3. **Mic:** apply the §7 DTS routes, rebuild DTB/vendor_boot, boot, then
   `--mic --test-mic`; iterate AMIC/DMIC selection. This is the only audio path
   known to require a DTS change.
4. **Earpiece:** run `--earpiece --test-hp` and check `audio-codec/dapm/EAR`; if
   needed add routing for the physical path (`AUX_OUT`/`IN3_AUX` or `EAR`).
5. **If speaker is silent despite clean logs/DAPM:** re-check L/R bin mapping
   (`-thyme-l.bin` = stock `revb2.bin`, `-thyme-r.bin` = stock `RCV-revb2.bin`) and
   the TERT RX slots; if needed, swap L/R firmware as a diagnostic. DAPM, q6afe
   port start, DSP run and author's #17 log all match, so this is unlikely.

---

## 9. 最终验证（2026-12-19 00:40，新内核 #1 + mic DTB + 最终 rootfs）

- **扬声器**：用户已人耳确认 440 Hz 可听（2026-12-18 23:2x，旧 #11 内核；新内核 #1 复测
  `speaker-test` RC=0、0 audio 错误、真实 J2S CS35L41 固件加载）。
- **麦克风（已验证）**：mic DTB（`images/vendor-boot-mic-96m.img`）加入
  `TX SWR_ADC0..3 ← ADC1..4_OUTPUT` 与 `TX SWR_DMIC0..7 ← DMIC1..8_OUTPUT` 后，
  还必须启用 **`TX_AIF1_CAP Mixer DEC0=1`**（此前漏掉，导致 arecord 立即 EIO）。
  `scripts/audio-setup.sh --mic --test-mic` 已包含该控制；最终镜像实测：
  `arecord -D plughw:CARD,3 -f S16_LE -r 48000 -c 2 -d 3` → **576,044 B / 3 s，
  RMS 121.1、peak 2683**，Q6AFE `port_start 0xb037`，0 audio 错误。
- **注意**：新内核 #1 上声卡编号变为 `card 0`（`XIAOMIUMIWCD938`），脚本自动探测；
  旧 #11 为 `card 1`。耳麦/耳机按钮/earpiece 仍未人耳验证。
- 麦克风映射：当前为 WCD938x **AMIC1 → ADC1 → TX SWR_ADC0**（`TX SMIC MUX0=ADC0`）；
  其它物理麦克风/ DMIC 可改 `TX SMIC MUX0`/`TX DEC0 MUX`/`DMIC*` 试验。

### 补充（2026-12-19 01:10）：耳机/earpiece 现状

- `thyme-audio-setup --test-hp`（headphone 路由）能建立 DAPM 并让 `speaker-test`
  RC=0，但测试期间两个 CS35L41 功放 `Enable(1) failed: -110`（L/R Main AMP PRE_PMU
  超时）；因此只能算“声卡/WCD 耳机模拟链路可下发”，**3.5 mm 实际出声未验证**，且该
  路由下扬声器功放会被误触发报错。`--earpiece` 仍为实验路由（DTB 无 machine EAR 路由），
  未验证。默认 boot hook 仍应用 `--speaker`（已恢复），扬声器/麦克风不受影响。

### 补充（2026-12-19 02:50）：earpiece 实测（未通过）

`--earpiece` 应用成功（25 controls，`EAR_PA Volume` 缺），播放 440Hz 时 WCD938x DAPM
`EAR / EAR PGA / EAR_RDAC / RDAC3 / RDAC3_MUX / HPHL / HPHL_RDAC / RX1` 全部 **On**，
但用户听感为**只有底部扬声器响、听筒没有声音**；同时 CS35L41 仍报
`Enable(1) failed: -110`（L/R Main AMP）。结论：earpiece 路由 DAPM 能拉起，但实际听筒
出声未通过（可能缺 machine EAR 路由/输出端点或耳机模拟路径抢占）；默认已恢复 `--speaker`。
耳机 3.5mm 实际出声仍未验证。

### 补充（2026-12-19 03:15）：earpiece 硬件路径判断
- `--earpiece` 走的是 WCD938x 的 `EAR/EAR_RDAC/RDAC3` 模拟输出；DAPM 全 On 但听筒无声。
- Mi 10S 是立体声双扬声器（两颗 CS35L41，`3-0040` L / `3-0042` R），听筒很可能由
  **CS35L41 顶部扬声器**驱动，而不是 WCD938x EAR 输出；DTB/stock 路由里也没有 EAR
  machine 路由（只有 `IN1_HPHL/IN2_HPHR/IN3_AUX`）。因此 `--earpiece` 路由本身与硬件不匹配；
  `--speaker` 同时驱动两颗 CS35L41（用户听到 440Hz 即来自它们）。通话听筒通道需按
  CS35L41 顶部扬声器单独验证；WCD EAR 路由不再作为听筒方案。
