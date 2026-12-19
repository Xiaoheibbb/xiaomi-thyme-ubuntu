#!/bin/sh
# audio-setup.sh - audio routing / quick self-test for Xiaomi Mi 10S (thyme, SM8250-AC)
#
# Run ON THE PHONE as root (guest), not on the host:
#   sh audio-setup.sh                 # apply safe default speaker routes (boot-safe, no playback)
#   sh audio-setup.sh --test          # speaker routes + 440 Hz stereo speaker-test
#   sh audio-setup.sh --headphone     # WCD938x headphone playback route (3.5 mm)
#   sh audio-setup.sh --test-hp       # headphone route + speaker-test (verifies DAPM chain)
#   sh audio-setup.sh --earpiece      # EXPERIMENTAL: WCD938x EAR path (untested on thyme)
#   sh audio-setup.sh --mic           # EXPERIMENTAL: WCD938x ADC -> TX macro capture route
#   sh audio-setup.sh --test-mic      # EXPERIMENTAL: capture 3 s to /tmp/thyme-mic.wav
#   sh audio-setup.sh --status        # show cards / mixer state / CS35L41 firmware state
#
# Environment:
#   CARD=1        ALSA card number (auto-detected by default; "1:" colon bug fixed here)
#   CARD_WAIT=15  seconds to wait for the sound card at boot
#   VERBOSE=1     print every applied control (or pass --verbose)
#
# Requirements / notes (see ubuntu-thyme/audio-research/AUDIO-STATUS.md):
#  * Kernel #11 (7.2.0-rc5-sm8250-modem) already supports wm_adsp system_name/suffix
#    firmware names; speaker playback works when CS35L41 firmware
#    cirrus/cs35l41-dsp1-spk-prot-thyme-l/r.wmfw + .bin (authentic J2S/HyperOS
#    revb2 tuning) is installed under /lib/firmware/cirrus/.
#  * Speaker path: MultiMedia1 -> TERT_MI2S_RX -> 2x CS35L41 (I2C 3-0040 L, 3-0042 R).
#  * Headphone path: MultiMedia1 -> RX_CODEC_DMA_RX_0 -> rxmacro -> WCD938x HPHL/HPHR.
#  * Mic capture needs DTS audio-routing bridge routes ("TX SWR_ADCx","ADCx_OUTPUT",
#    "TX SWR_DMICx","DMICx_OUTPUT") that are currently missing from the thyme DTB;
#    --mic/--test-mic only prepare the mixer side.
#  * Idempotent: only mixer controls are written; nothing is persisted except by
#    the running kernel. Safe to call from a boot hook (default mode, no playback).

set -u

PROG=$(basename "$0")
CARD="${CARD:-}"
CARD_WAIT="${CARD_WAIT:-15}"
VERBOSE="${VERBOSE:-0}"
APPLIED=0
MISSING=0
ACTION="speaker"
DO_TEST=""
WAIT_ARG=""

usage() {
	sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'
}

note() { printf '%s: %s\n' "$PROG" "$*"; }
warn() { printf '%s: WARN: %s\n' "$PROG" "$*" >&2; }

# Fix for the old audio-test.sh bug: `aplay -l` prints "card 1:", and the
# trailing colon made `amixer -c 1:` and `plughw:1:,0` fail silently.
find_card() {
	c="$CARD"
	if [ -z "$c" ]; then
		c=$(aplay -l 2>/dev/null | awk '
			/XIAOMI|WCD9380|sm8250/ {
				for (i = 1; i <= NF; i++)
					if ($i == "card") { x = $(i + 1); sub(/:$/, "", x); print x; exit }
			}')
	fi
	[ -n "$c" ] || c=1
	printf '%s' "$c"
}

card_ready() {
	[ -r "/proc/asound/card$1/id" ] && amixer -c "$1" scontrols >/dev/null 2>&1
}

wait_card() {
	waited=0
	retried=0
	while :; do
		c=$(find_card)
		if card_ready "$c"; then
			CARD="$c"
			return 0
		fi
		# Boot race on SM8250: va_macro (3370000.codec) can probe before ADSP/PDR
		# is ready and fail with -110; the driver has no bind attrs, so the
		# deferred soundwire/rxmacro/txmacro/sound chain never retries and no
		# sound card appears. Re-trigger probe once ADSP is up.
		if [ "$waited" -ge "$CARD_WAIT" ] && [ "$retried" = 0 ]; then
			retried=1
			if [ -w /sys/bus/platform/drivers_probe ]; then
				note "sound card missing after ${CARD_WAIT}s; retrying va_macro probe (boot race workaround)"
				echo 3370000.codec > /sys/bus/platform/drivers_probe 2>/dev/null || true
				sleep 2
				waited=0
				continue
			fi
			return 1
		fi
		if [ "$waited" -ge "$CARD_WAIT" ]; then
			return 1
		fi
		sleep 1
		waited=$((waited + 1))
	done
}

cset() {
	name=$1
	val=$2
	if amixer -c "$CARD" cset name="$name" "$val" >/dev/null 2>&1; then
		APPLIED=$((APPLIED + 1))
		[ "$VERBOSE" = 1 ] && printf '  ok   %s = %s\n' "$name" "$val"
	else
		MISSING=$((MISSING + 1))
		warn "control '$name' -> '$val' not applied (absent on this kernel?)"
	fi
}

# Apply a control only if it exists; optional controls are not warnings.
cset_opt() {
	name=$1
	val=$2
	if amixer -c "$CARD" cget name="$name" >/dev/null 2>&1; then
		cset "$name" "$val"
	else
		[ "$VERBOSE" = 1 ] && printf '  skip %s (absent)\n' "$name"
	fi
}

apply_speaker() {
	note "card $CARD: speaker route (MultiMedia1 -> TERT_MI2S_RX -> CS35L41 L/R)"
	# FE routing: MultiMedia1 -> TERT_MI2S_RX BE (q6routing mixer kcontrol).
	cset 'TERT_MI2S_RX Audio Mixer MultiMedia1' 1
	# Do not route MultiMedia1 to the WCD938x playback BE at the same time.
	cset_opt 'RX_CODEC_DMA_RX_0 Audio Mixer MultiMedia1' 0
	# CS35L41 protection DSP path (tested working with the thyme-l/r firmware):
	#   ASPRX1 <- PCM Source (DSP) <- DSP1 (Protection fw) <- DSP RX1 Source (ASPRX1)
	cset 'L PCM Source' 1			# 1 = DSP (0 = ASP bypass)
	cset 'R PCM Source' 1
	cset_opt 'L DSP RX1 Source' 1		# 1 = ASPRX1
	cset_opt 'R DSP RX1 Source' 1
	cset_opt 'L DSP1 Firmware' 9		# 9 = Protection
	cset_opt 'R DSP1 Firmware' 9
}

apply_headphone() {
	note "card $CARD: headphone route (MultiMedia1 -> RX_CODEC_DMA_RX_0 -> rxmacro -> WCD938x HPHL/HPHR)"
	# Only one BE mixer per FE should be enabled.
	cset 'TERT_MI2S_RX Audio Mixer MultiMedia1' 0
	cset 'RX_CODEC_DMA_RX_0 Audio Mixer MultiMedia1' 1
	# LPASS RX macro: AIF1 -> RX0/RX1 -> INT0/INT1 -> HPHL_OUT/HPHR_OUT.
	cset 'RX_MACRO RX0 MUX' 1		# 1 = AIF1_PB
	cset 'RX_MACRO RX1 MUX' 1
	cset 'RX INT0_1 MIX1 INP0' 5		# 5 = RX0
	cset 'RX INT1_1 MIX1 INP0' 6		# 6 = RX1
	cset 'RX INT0_1 INTERP' 1		# 1 = RX INT0_1 MIX1
	cset 'RX INT1_1 INTERP' 1
	cset 'RX INT0_2 MUX' 1			# 1 = RX0
	cset 'RX INT1_2 MUX' 2			# 2 = RX1
	cset 'RX INT0_2 INTERP' 1		# 1 = RX INT0_2 MUX
	cset 'RX INT1_2 INTERP' 1
	cset 'RX INT0 DEM MUX' 1		# 1 = CLSH_DSM_OUT
	cset 'RX INT1 DEM MUX' 1
	cset 'RX_HPH PWR Mode' 1		# 1 = LOHIFI
	cset 'RX HPH Mode' 4			# 4 = CLS_H_LOHIFI (1 = CLS_H_HIFI)
	# WCD938x: enable SoundWire RX ports + HPHL/HPHR RDAC and PA (DAPM).
	cset 'HPHL Switch' 1
	cset 'HPHR Switch' 1
	cset 'HPHL_COMP Switch' 1
	cset 'HPHR_COMP Switch' 1
	cset 'HPHL_RDAC Switch' 1
	cset 'HPHR_RDAC Switch' 1
}

apply_earpiece() {
	# EXPERIMENTAL / NOT VERIFIED. The current thyme DTB has no machine route
	# for the WCD938x "EAR" output; it may still power via RX1 -> RDAC3_MUX ->
	# RDAC3 -> EAR_RDAC -> EAR PGA -> EAR if the WCD938x DAPM output endpoint
	# is considered active. Test with --test-hp or aplay and check DAPM.
	note "card $CARD: EXPERIMENTAL earpiece route (RX1 -> RDAC3 -> EAR)"
	apply_headphone
	cset_opt 'RDAC3_MUX' 0			# 0 = RX1
	cset_opt 'EAR_RDAC Switch' 1
	cset_opt 'RX_EAR Mode Switch' 1
	cset_opt 'EAR_PA Volume' 12
}

apply_mic() {
	# Verified 2026-12-18 with the mic DTB (vendor-boot-mic-96m.img), which adds:
	#   "TX SWR_ADC0", "ADC1_OUTPUT" ... "TX SWR_ADC3", "ADC4_OUTPUT"
	#   "TX SWR_DMIC0", "DMIC1_OUTPUT" ... "TX SWR_DMIC7", "DMIC8_OUTPUT"
	# Path: WCD938x AMIC1 -> ADC1 -> TX SWR_ADC0 -> TX SMIC MUX0(ADC0) ->
	#       TX DEC0 MUX(SWR_MIC) -> TX_AIF1_CAP Mixer DEC0 -> TX_AIF1 CAP ->
	#       TX_CODEC_DMA_TX_3 -> MultiMedia3 capture (plughw:1,3).
	# The crucial DAPM enable is `TX_AIF1_CAP Mixer DEC0=1`; without it the
	# capture stream returns EIO immediately.
	note "card $CARD: capture route (WCD938x ADC1 -> TX_CODEC_DMA_TX_3 -> MultiMedia3)"
	if [ ! -e /proc/device-tree/sound/audio-routing ]; then
		note "  NOTE: no audio-routing in DT; capture will not work."
	elif ! tr '\0' '\n' < /proc/device-tree/sound/audio-routing | grep -qx 'TX SWR_ADC0'; then
		note "  NOTE: DT lacks TX SWR bridge routes (old DTB); capture needs the mic DTB."
	fi
	cset 'MultiMedia3 Mixer TX_CODEC_DMA_TX_3' 1
	cset_opt 'TX DEC0 MUX' 1		# 1 = SWR_MIC (0 = MSM_DMIC)
	cset_opt 'TX SMIC MUX0' 1		# 1 = ADC0 (from TX SWR_ADC0 <- ADC1_OUTPUT)
	cset_opt 'TX_AIF1_CAP Mixer DEC0' 1	# connect TX DEC0 MUX to TX_AIF1 CAP (required)
	cset_opt 'ADC1 Switch' 1		# WCD938x SWR TX port enable
	cset_opt 'ADC1_MIXER Switch' 1		# DAPM ADC1 mixer switch
	cset_opt 'ADC1 Volume' 20
}

show_status() {
	[ -r /proc/asound/cards ] && { echo "== cards =="; cat /proc/asound/cards; }
	echo "== mixer (card $CARD) =="
	for c in 'TERT_MI2S_RX Audio Mixer MultiMedia1' \
		 'RX_CODEC_DMA_RX_0 Audio Mixer MultiMedia1' \
		 'L PCM Source' 'R PCM Source' \
		 'L DSP1 Firmware' 'R DSP1 Firmware' \
		 'HPHL Switch' 'HPHR Switch' 'HPHL_RDAC Switch' 'HPHR_RDAC Switch' \
		 'RX_HPH PWR Mode' 'RX HPH Mode' \
		 'MultiMedia3 Mixer TX_CODEC_DMA_TX_3' 'TX DEC0 MUX' 'ADC1 Switch'; do
		val=$(amixer -c "$CARD" cget name="$c" 2>/dev/null | awk -F': values=' '/: values=/{print $2; exit}')
		[ -n "$val" ] && printf '  %-48s %s\n' "$c" "$val"
	done
	D=/sys/kernel/debug/asoc/XIAOMI-UMI-WCD9380-CS35L41-VA-DMIC
	if [ -d "$D" ]; then
		echo "== CS35L41 firmware (debugfs) =="
		for a in 0040 0042; do
			printf '  3-%s: ' "$a"
			for x in running booted wmfw_file_name bin_file_name fw_version; do
				v=$(cat "$D/cs35l41.3-$a/DSP1/$x" 2>/dev/null)
				printf '%s=%s ' "$x" "${v:-?}"
			done
			echo
		done
	fi
	if command -v dmesg >/dev/null 2>&1; then
		echo "== recent audio dmesg =="
		dmesg | grep -iE 'cs35l41|wcd938|snd-sm8250|q6afe|no backend DAIs|Failed to set mailbox|CSPL' | tail -12
	fi
}

dmesg_mark() {
	dmesg 2>/dev/null | wc -l
}

show_dmesg_since() {
	base=$1
	echo "== dmesg since test (audio lines) =="
	dmesg 2>/dev/null | tail -n +"$((base + 1))" | \
		grep -iE 'cs35l41|wcd938|snd-sm8250|q6afe|no backend DAIs|Failed to set mailbox|CSPL|impedance|error|fail' | tail -40
	bad=$(dmesg 2>/dev/null | tail -n +"$((base + 1))" | \
		grep -cE 'Failed to set mailbox|no backend DAIs|ASoC error' || true)
	echo "audio error lines in delta: ${bad:-0}"
}

test_speaker() {
	base=$(dmesg_mark)
	note "speaker-test 440 Hz stereo on plughw:$CARD,0 (timeout 25 s)"
	timeout 25 speaker-test -D "plughw:$CARD,0" -t sine -f 440 -c 2 -l 1 >/tmp/thyme-speaker-test.log 2>&1
	rc=$?
	tail -8 /tmp/thyme-speaker-test.log
	show_dmesg_since "$base"
	if [ "$rc" -eq 0 ]; then
		note "speaker-test finished OK (driver-side); listen for 440 Hz from the speakers to confirm acoustically"
	else
		warn "speaker-test exit code $rc (124 = timeout; see /tmp/thyme-speaker-test.log and dmesg above)"
	fi
	return "$rc"
}

test_headphone() {
	base=$(dmesg_mark)
	D=/sys/kernel/debug/asoc/XIAOMI-UMI-WCD9380-CS35L41-VA-DMIC
	timeout 16 speaker-test -D "plughw:$CARD,0" -t sine -f 440 -c 2 -l 1 >/tmp/thyme-headphone-test.log 2>&1 &
	st=$!
	sleep 4
	echo "== DAPM during headphone playback =="
	for n in IN1_HPHL IN2_HPHR RX1 RX2 RDAC1 RDAC2 HPHL_RDAC HPHR_RDAC 'HPHL PGA' 'HPHR PGA' HPHL HPHR; do
		f="$D/audio-codec/dapm/$n"
		[ -f "$f" ] && head -2 "$f"
	done
	for n in 'RX AIF1 PB' 'RX_MACRO RX0 MUX' HPHL_OUT HPHR_OUT; do
		f="$D/3200000.rxmacro/dapm/$n"
		[ -f "$f" ] && head -2 "$f"
	done
	wait "$st"
	rc=$?
	echo "speaker-test log:"; tail -6 /tmp/thyme-headphone-test.log
	show_dmesg_since "$base"
	if [ "$rc" -eq 0 ]; then
		note "headphone playback stream finished OK (driver-side); connect a 3.5 mm headset and listen to confirm"
	else
		warn "headphone speaker-test exit code $rc"
	fi
	return "$rc"
}

test_mic() {
	base=$(dmesg_mark)
	dev=3
	amixer -c "$CARD" cget name='MultiMedia3 Mixer TX_CODEC_DMA_TX_3' >/dev/null 2>&1 || dev=0
	note "arecord 3 s S16_LE/48 kHz stereo on plughw:$CARD,$dev -> /tmp/thyme-mic.wav"
	rm -f /tmp/thyme-mic.wav
	timeout 10 arecord -D "plughw:$CARD,$dev" -f S16_LE -r 48000 -c 2 -d 3 /tmp/thyme-mic.wav >/tmp/thyme-mic-test.log 2>&1
	rc=$?
	cat /tmp/thyme-mic-test.log
	if [ -s /tmp/thyme-mic.wav ]; then
		ls -l /tmp/thyme-mic.wav
		note "captured $(wc -c < /tmp/thyme-mic.wav) bytes (inspect with: od -An -tx1 -N64 /tmp/thyme-mic.wav)"
	else
		warn "no capture file written (exit $rc); current DTB likely lacks TX SWR bridge routes"
	fi
	show_dmesg_since "$base"
	return "$rc"
}

# ---- argument parsing ------------------------------------------------------
while [ $# -gt 0 ]; do
	case "$1" in
		--speaker) ACTION="speaker" ;;
		--headphone|-hp) ACTION="headphone" ;;
		--earpiece) ACTION="earpiece" ;;
		--mic) ACTION="mic" ;;
		--test) ACTION="speaker"; DO_TEST="speaker" ;;
		--test-hp|--test-headphone) ACTION="headphone"; DO_TEST="headphone" ;;
		--test-mic) ACTION="mic"; DO_TEST="mic" ;;
		--status) ACTION="status" ;;
		--wait) shift; WAIT_ARG="${1:-}" ;;
		--wait=*) WAIT_ARG="${1#--wait=}" ;;
		--verbose|-v) VERBOSE=1 ;;
		--help|-h) usage; exit 0 ;;
		*) warn "unknown argument: $1"; usage; exit 2 ;;
	esac
	shift
done
[ -n "$WAIT_ARG" ] && CARD_WAIT="$WAIT_ARG"

if [ "$(id -u 2>/dev/null || echo 0)" != "0" ]; then
	warn "not running as root; mixer controls may be read-only"
fi

if [ "$ACTION" = "status" ]; then
	wait_card || { warn "sound card not found (waited ${CARD_WAIT}s)"; exit 1; }
	show_status
	exit 0
fi

if ! wait_card; then
	warn "sound card not found after ${CARD_WAIT}s (is the kernel/DTB loaded?)"
	exit 1
fi
card_name=$(cat "/proc/asound/card$CARD/id" 2>/dev/null || echo '?')
note "using card $CARD ($card_name)"

case "$ACTION" in
	speaker)   apply_speaker ;;
	headphone) apply_headphone ;;
	earpiece)  apply_earpiece ;;
	mic)       apply_mic ;;
esac
note "$ACTION: applied $APPLIED controls, $MISSING missing"

rc=0
case "$DO_TEST" in
	speaker)   test_speaker; rc=$? ;;
	headphone) test_headphone; rc=$? ;;
	mic)       test_mic; rc=$? ;;
esac
exit "$rc"
