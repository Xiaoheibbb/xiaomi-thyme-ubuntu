#!/bin/sh
# Speaker route for CS35L41 + WCD938x capture. Apply the stock HyperOS mixer
# settings extracted from vendor/etc/mixer_paths_overlay_static.xml:
#   AMP PCM Gain=19 (Analog PCM Volume = +19.5 dB), Digital PCM Volume=817 (0 dB),
#   DSP1 Preload Switch=on, DRE=on, DSP1 Firmware=Protection, PCM Source=DSP.
i=0
while [ "$i" -lt 3 ]; do
	i=$((i + 1))
	if /usr/local/bin/thyme-audio-setup; then
		/usr/local/bin/thyme-audio-setup --mic >/dev/null 2>&1 || true
		for _c in "L PCM Source:0" "R PCM Source:0" \
			"L DSP RX1 Source:1" "R DSP RX1 Source:1" \
			"L DSP1 Firmware:9" "R DSP1 Firmware:9" \
			"L DSP1 Preload Switch:on" "R DSP1 Preload Switch:on" \
			"L DRE Switch:on" "R DRE Switch:on" \
			"L Analog PCM Volume:16" "R Analog PCM Volume:16" \
			"L Digital PCM Volume:780" "R Digital PCM Volume:780"; do
			_n=${_c%:*}; _v=${_c##*:}
			amixer -c 0 cset name="$_n" "$_v" >/dev/null 2>&1 || true
		done
		exit 0
	fi
	sleep 3
done
exit 1
