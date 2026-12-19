#!/bin/sh
# flash-release.sh — flash the Xiaomi 10S (thyme) Ubuntu release package.
#
# Run from inside the unpacked release directory (or pass RELEASE_DIR=...), with
# the phone in fastboot mode (Volume Down + Power) and bootloader unlocked.
#
# WARNING: --rootfs flashes userdata and WIPES the current Ubuntu rootfs/user data.
# Only boot/vendor_boot/dtbo/vbmeta are flashed by default (safe update of the
# boot chain, keeps userdata). Never flash persist / modemst1 / modemst2 / fsg / fsc.
#
# Usage:
#   ./flash.sh --dry-run                 # print commands only
#   ./flash.sh --rootfs --confirm        # full clean install (wipes userdata)
#   ./flash.sh --confirm                 # boot-chain only (keeps userdata)
#   ./flash.sh --experimental-sensors --rootfs --confirm
#   ./flash.sh --skip-vbmeta --confirm
#
# Environment:
#   FASTBOOT=fastboot          fastboot binary
#   RELEASE_DIR=.              directory containing boot.img, vendor_boot.img, ...
#   FLASH_CONFIRM=1            same as --confirm
set -eu

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
DIR="${RELEASE_DIR:-$HERE}"
FB="${FASTBOOT:-fastboot}"
CONFIRM="${FLASH_CONFIRM:-0}"
DRY=0
ROOTFS=0
EXPERIMENTAL=0
SKIP_VBMETA=0
REBOOT=1
SLOT=a

usage() {
	sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'
	exit 0
}

while [ $# -gt 0 ]; do
	case "$1" in
		--rootfs) ROOTFS=1 ;;
		--experimental-sensors|--experimental) EXPERIMENTAL=1 ;;
		--skip-vbmeta) SKIP_VBMETA=1 ;;
		--no-reboot) REBOOT=0 ;;
		--slot) shift; SLOT="${1:-a}" ;;
		--dry-run) DRY=1 ;;
		--confirm|-y) CONFIRM=1 ;;
		-h|--help) usage ;;
		*) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
	esac
	shift
done
[ "$SLOT" = a ] || [ "$SLOT" = b ] || { echo "slot must be a or b" >&2; exit 2; }

BOOT="$DIR/boot.img"
VBOOT="$DIR/vendor_boot.img"
DTBO="$DIR/dtbo.img"
if [ "$EXPERIMENTAL" = 1 ]; then
	BOOT="$DIR/experimental/boot-sensors.img"
	VBOOT="$DIR/experimental/vendor_boot-sensors.img"
	[ -f "$BOOT" ] || { echo "missing $BOOT" >&2; exit 1; }
	[ -f "$VBOOT" ] || { echo "missing $VBOOT" >&2; exit 1; }
fi
VBMETA="$DIR/vbmeta.img"
VBMETA_SYSTEM="$DIR/vbmeta_system.img"
ROOTFS_IMG="$DIR/rootfs.simg"

for f in "$BOOT" "$VBOOT" "$DTBO"; do [ -f "$f" ] || { echo "missing $f" >&2; exit 1; }; done
if [ "$ROOTFS" = 1 ] && [ "$DRY" != 1 ]; then
	[ -f "$ROOTFS_IMG" ] || { echo "missing $ROOTFS_IMG — run: zstd -d -T0 -o rootfs.simg rootfs.simg.zst" >&2; exit 1; }
fi

CMD=""
add() { CMD="$CMD$*
"; }

[ "$SKIP_VBMETA" = 1 ] || {
	[ -f "$VBMETA" ] || { echo "missing $VBMETA (or use --skip-vbmeta, not recommended)" >&2; exit 1; }
	[ -f "$VBMETA_SYSTEM" ] || { echo "missing $VBMETA_SYSTEM" >&2; exit 1; }
	add "$FB --disable-verity --disable-verification flash vbmeta_$SLOT vbmeta.img"
	add "$FB --disable-verity --disable-verification flash vbmeta_system_$SLOT vbmeta_system.img"
}
add "$FB flash boot_$SLOT $(basename "$BOOT")"
add "$FB flash vendor_boot_$SLOT $(basename "$VBOOT")"
add "$FB flash dtbo_$SLOT dtbo.img"
[ "$ROOTFS" = 1 ] && add "$FB flash userdata rootfs.simg"
add "$FB --set-active=$SLOT"
[ "$REBOOT" = 1 ] && add "$FB reboot"

echo "release dir : $DIR"
echo "mode        : $([ "$EXPERIMENTAL" = 1 ] && echo 'experimental sensors (GPU/audio/display same)' || echo 'stable (boot-thyme-2ch + boost4500)')"
echo "slot        : $SLOT"
echo "userdata    : $([ "$ROOTFS" = 1 ] && echo 'WILL BE FLASHED (DATA WIPED)' || echo 'not touched')"
echo "vbmeta      : $([ "$SKIP_VBMETA" = 1 ] && echo skipped || echo 'stock HyperOS vbmeta with verity/verification disabled')"
echo
echo "commands:"
printf '%s\n' "$CMD" | sed '/^$/d; s/^/  /'
echo

if [ "$DRY" = 1 ]; then echo "dry-run only; nothing flashed."; exit 0; fi
if [ "$CONFIRM" != 1 ]; then
	echo "Refusing to flash without --confirm (or FLASH_CONFIRM=1)." >&2
	exit 1
fi
if ! command -v "$FB" >/dev/null 2>&1; then echo "fastboot not found: $FB (set FASTBOOT=...)" >&2; exit 1; fi
echo "waiting for fastboot device..."
"$FB" getvar current-slot 2>&1 | tail -2 || true
echo "flashing (do not unplug)..."
cd "$DIR"
printf '%s' "$CMD" | while IFS= read -r line; do
	[ -n "$line" ] || continue
	echo "+ $line"
	# shellcheck disable=SC2086
	$line
done
echo "done. First boot may take 1-2 minutes."
