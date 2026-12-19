#!/bin/sh
# Run a command inside an arm64 rootfs via sudo chroot + binfmt qemu-aarch64.
# Host has binfmt_misc qemu-aarch64 registered; binds /proc,/sys,/dev (and /dev/pts).
# Usage: chroot-run.sh [--rootfs DIR] [--umount] -- CMD...
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
ROOTFS="${ROOTFS:-$ROOT/rootfs/ubuntu-gnome}"
UMOUNT=0
while [ $# -gt 0 ]; do
	case "$1" in
	--rootfs) ROOTFS="$2"; shift 2 ;;
	--umount) UMOUNT=1; shift ;;
	--) shift; break ;;
	*) break ;;
	esac
done
if [ "$UMOUNT" = 1 ]; then
	for m in dev/pts dev sys proc; do
		mountpoint -q "$ROOTFS/$m" 2>/dev/null && sudo umount "$ROOTFS/$m" 2>/dev/null || true
	done
	exit 0
fi
for m in proc sys dev dev/pts; do
	case "$m" in
	proc) mountpoint -q "$ROOTFS/proc" 2>/dev/null || sudo mount -t proc proc "$ROOTFS/proc" ;;
	sys) mountpoint -q "$ROOTFS/sys" 2>/dev/null || sudo mount --bind /sys "$ROOTFS/sys" ;;
	dev) mountpoint -q "$ROOTFS/dev" 2>/dev/null || sudo mount --bind /dev "$ROOTFS/dev" ;;
	dev/pts) mountpoint -q "$ROOTFS/dev/pts" 2>/dev/null || sudo mount --bind /dev/pts "$ROOTFS/dev/pts" ;;
	esac
done
[ $# -gt 0 ] || { echo "usage: chroot-run.sh [--rootfs DIR] -- CMD..." >&2; exit 2; }
exec sudo chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive "$@"
