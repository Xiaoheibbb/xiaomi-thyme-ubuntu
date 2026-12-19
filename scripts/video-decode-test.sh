#!/bin/sh
# video-decode-test.sh — verify Iris V4L2 hardware decode on thyme (SM8250-AC)
#
# Requirements on the phone:
#   apt-get install -y gstreamer1.0-tools gstreamer1.0-plugins-bad
# GStreamer's v4l2h264dec / v4l2h265dec / v4l2vp9dec open /dev/video0 ("Iris Decoder").
# The kernel driver advertises H264 / HEVC / VP90 output formats and NV12 capture.
#
# Usage:
#   video-decode-test.sh [h264|hevc|vp9|encode|all] [file]
#   H264_FILE=/tmp/thyme-1080.h264 HEVC_FILE=/tmp/thyme-1080.hevc VP9_FILE=/tmp/thyme-1080.webm \
#       video-decode-test.sh all
#
# Without a supplied file, `h264` generates a 1080p stream on the phone with
# openh264enc (software encode) and decodes it on Iris; a pre-made file is more
# reliable and also lets us test HEVC (no software HEVC encoder here).

set -u
MODE="${1:-h264}"
LOG_DIR="${VIDEO_LOG_DIR:-/tmp}"

for t in gst-launch-1.0 gst-inspect-1.0; do
	command -v "$t" >/dev/null 2>&1 || {
		echo "missing $t; run: apt-get install -y gstreamer1.0-tools gstreamer1.0-plugins-bad" >&2
		exit 2
	}
done

run_case() {
	kind="$1"; file="$2"
	[ -f "$file" ] || { echo "$kind: file not found: $file" >&2; return 2; }
	log="$LOG_DIR/gst-$kind.log"
	start=$(date +%s%N)
	GST_DEBUG=v4l2*:4 timeout 30 gst-launch-1.0 -q \
		filesrc location="$file" ! ${kind}parse ! v4l2${kind}dec ! fakesink \
		>"$log" 2>&1
	rc=$?
	end=$(date +%s%N)
	ms=$(( (end - start) / 1000000 ))
	dev=$(grep -m1 "Opened device" "$log" | sed 's/.*Opened device/Opened device/')
	echo "$kind: rc=$rc elapsed=${ms}ms ${dev:-no-Iris-open}"
	[ "$rc" -eq 0 ] || { tail -8 "$log"; return 1; }
	[ -n "$dev" ] || { echo "$kind: decoder did not open Iris" >&2; return 1; }
}

rc=0
case "$MODE" in
	h264|all)
		f="${H264_FILE:-/tmp/thyme-1080.h264}"
		if [ ! -f "$f" ]; then
			echo "h264: $f missing; generating 1080p with openh264enc..."
			GST_DEBUG=v4l2*:4 timeout 40 gst-launch-1.0 -q \
				videotestsrc num-buffers=60 ! video/x-raw,width=1920,height=1080,framerate=30/1 ! \
				openh264enc ! h264parse ! v4l2h264dec ! fakesink \
				>"$LOG_DIR/gst-h264.log" 2>&1
			rc=$?
			dev=$(grep -m1 "Opened device" "$LOG_DIR/gst-h264.log" | sed 's/.*Opened device/Opened device/')
			echo "h264 (self-generated): rc=$rc ${dev:-no-Iris-open}"
			[ "$rc" -eq 0 ] || tail -8 "$LOG_DIR/gst-h264.log"
		else
			run_case h264 "$f" || rc=1
		fi
		;;
esac
case "$MODE" in
	hevc|h265|all)
		f="${HEVC_FILE:-/tmp/thyme-1080.hevc}"
		run_case h265 "$f" || rc=1
		;;
esac
case "$MODE" in
	encode|all)
		for kind in h264 h265; do
			log="$LOG_DIR/gst-enc-$kind.log"
			start=$(date +%s%N)
			GST_DEBUG=v4l2*:4 timeout 30 gst-launch-1.0 -q \
				videotestsrc num-buffers=60 ! video/x-raw,format=NV12,width=1920,height=1080,framerate=30/1 ! \
				v4l2${kind}enc ! ${kind}parse ! fakesink \
				>"$log" 2>&1
			er=$?
			end=$(date +%s%N)
			ms=$(( (end - start) / 1000000 ))
			dev=$(grep -m1 "Opened device" "$log" | sed 's/.*Opened device/Opened device/')
			echo "${kind}enc: rc=$er elapsed=${ms}ms ${dev:-no-Iris-open}"
			[ "$er" -eq 0 ] || { tail -8 "$log"; rc=1; }
			[ -n "$dev" ] || { echo "${kind}enc: encoder did not open Iris" >&2; rc=1; }
		done
		;;
esac
case "$MODE" in
	vp9|all)
		f="${VP9_FILE:-/tmp/thyme-1080.webm}"
		if [ -f "$f" ]; then
			log="$LOG_DIR/gst-vp9.log"
			start=$(date +%s%N)
			GST_DEBUG=v4l2*:4 timeout 30 gst-launch-1.0 -q \
				filesrc location="$f" ! matroskademux ! vp9parse ! v4l2vp9dec ! fakesink \
				>"$log" 2>&1
			rc9=$?
			end=$(date +%s%N)
			ms=$(( (end - start) / 1000000 ))
			dev=$(grep -m1 "Opened device" "$log" | sed 's/.*Opened device/Opened device/')
			echo "vp9: rc=$rc9 elapsed=${ms}ms ${dev:-no-Iris-open}"
			[ "$rc9" -eq 0 ] || { tail -8 "$log"; rc=1; }
			[ -n "$dev" ] || { echo "vp9: decoder did not open Iris" >&2; rc=1; }
		else
			echo "vp9: $f missing (generate a WebM/VP9 file; see logs/video/IRIS-V4L2.md)" >&2
			rc=1
		fi
		;;
esac
exit "$rc"
