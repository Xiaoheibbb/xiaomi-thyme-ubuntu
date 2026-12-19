#!/bin/sh
# Build flashable ext4 + sparse image for the full Ubuntu GNOME rootfs.
# Preserves uid/gid: root-owned system files, user thyme = 1000:1000, setgid utempter.
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
ROOTFS="${ROOTFS:-$ROOT/rootfs/ubuntu-gnome}"
OUTDIR="${OUTDIR:-$ROOT/images}"
PREFIX="${PREFIX:-thyme-ubuntu-gnome-full}"
SIZE_MB="${SIZE_MB:-12288}"
RAW="$OUTDIR/$PREFIX.ext4"
SPARSE="$OUTDIR/$PREFIX.simg"
SPARSE_BIN="$ROOT/tools/sparse/root/usr/bin"
SPARSE_LIB="$ROOT/tools/sparse/root/usr/lib/x86_64-linux-gnu/android:$ROOT/tools/sparse/root/usr/lib/x86_64-linux-gnu"
mkdir -p "$OUTDIR"
[ -f "$ROOTFS/etc/os-release" ] || { echo "rootfs missing: $ROOTFS" >&2; exit 1; }
export PATH="/usr/sbin:/sbin:$PATH"
rm -f "$RAW" "$SPARSE"
echo "building ${SIZE_MB}M ext4 image from $ROOTFS ..."
fakeroot sh -c '
	set -e
	ROOTFS="$1"; RAW="$2"; SIZE_MB="$3"
	# system files root-owned, user home preserved as 1000:1000
	chown -R 0:0 "$ROOTFS" 2>/dev/null || true
	[ -d "$ROOTFS/home/thyme" ] && chown -R 1000:1000 "$ROOTFS/home/thyme" 2>/dev/null || true
	if [ -e "$ROOTFS/usr/lib/aarch64-linux-gnu/utempter/utempter" ]; then
		chown 0:43 "$ROOTFS/usr/lib/aarch64-linux-gnu/utempter/utempter" 2>/dev/null || true
		chmod 2755 "$ROOTFS/usr/lib/aarch64-linux-gnu/utempter/utempter" 2>/dev/null || true
	fi
	mke2fs -q -t ext4 -L ubuntu-rootfs -d "$ROOTFS" "$RAW" "${SIZE_MB}M"
' sh "$ROOTFS" "$RAW" "$SIZE_MB"
echo "raw: $(ls -lh "$RAW" | awk '{print $5}')"
LD_LIBRARY_PATH="$SPARSE_LIB" "$SPARSE_BIN/img2simg" "$RAW" "$SPARSE"
echo "sparse: $(ls -lh "$SPARSE" | awk '{print $5}')"
sha256sum "$RAW" "$SPARSE" | tee "$OUTDIR/SHA256SUMS-${PREFIX}"
