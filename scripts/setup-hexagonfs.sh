#!/bin/sh
# Populate /usr/share/qcom/sm8250/Xiaomi/thyme (HexagonFS) for hexagonrpcd.
# Run ON THE PHONE as root; expects the vendor/dsp/persist tar extracted in
# /tmp/hexagonfs (see logs/full-ubuntu/round32-status.md for how it was built
# from firmware/hyperos/dsp.img, MIUI14 vendor_a.img and persist.img).
set -eu
H=/usr/share/qcom/sm8250/Xiaomi/thyme
mkdir -p "$H"
tar -C "$H" -xzf /path/to/hexagonfs-thyme.tar.gz --strip-components=1
# mainline kernel has no /sys/devices/soc0/hw_platform; hexagonrpcd serves
# virtual /sys/devices/soc0 from $H/socinfo/.
mkdir -p "$H/socinfo"
printf 'MTP\n' > "$H/socinfo/hw_platform"
printf 'SM8250\n' > "$H/socinfo/family"
printf '0\n' > "$H/socinfo/platform_version"
printf 'sm8250\n' > "$H/socinfo/soc_id"
printf '0\n' > "$H/socinfo/build_id"
printf '0\n' > "$H/socinfo/serial_number"
