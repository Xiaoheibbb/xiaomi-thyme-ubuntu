#!/bin/sh
# Enable the experimental SLPI sensor stack (gyroscope/accelerometer).
# STATUS: NOT WORKING YET (see docs/KNOWN-ISSUES.md). It is safe to try and
# disable again; the SLPI may restart/crash-loop while enabled.
set -eu
case "${1:-enable}" in
	disable)
		systemctl disable --now thyme-hexagonrpcd-sdsp.service 2>/dev/null || true
		systemctl disable --now thyme-slpi.service 2>/dev/null || true
		systemctl reset-failed 2>/dev/null || true
		echo "sensor services disabled"
		;;
	enable|*)
		systemctl enable thyme-slpi.service thyme-hexagonrpcd-sdsp.service
		# hexagonrpcd must already be running when SLPI boots
		systemctl start thyme-hexagonrpcd-sdsp.service
		sleep 1
		systemctl restart thyme-slpi.service
		sleep 2
		systemctl restart iio-sensor-proxy 2>/dev/null || true
		echo "sensor services enabled; check: journalctl -u iio-sensor-proxy -b; busctl get-property net.hadess.SensorProxy /net/hadess/SensorProxy net.hadess.SensorProxy HasAccelerometer"
		;;
esac
