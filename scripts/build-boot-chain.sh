#!/bin/sh
# build-boot-chain.sh — reproducible host-side builder for the thyme v3 boot chain.
#
# The working chain on the phone (2026-12-18, slot A) is:
#   boot_a        = images/boot-thyme-v3.img              (v3 header, raw arm64 Image
#                                                          + initramfs ramdisk + cmdline)
#   vendor_boot_a = images/vendor-boot-mainline-sym-96m.img
#                   (v3 vendor_boot, stock load addresses/cmdline, HyperOS DTB with
#                    six extra pil_* carveouts + dummy `tlmm` symbol, stock vendor
#                    ramdisk, zero-padded to the 96 MiB partition)
#   dtbo_a        = images/dtbo-noop-a.img                (single-entry dtbo table,
#                                                          &tlmm empty overlay)
#   vbmeta_a/b, vbmeta_system_a/b flashed with --disable-verity --disable-verification.
#
# Default run reproduces the currently proven files byte-for-byte (see --verify).
# No flashing, no phone access, no root required.
#
# Usage:
#   scripts/build-boot-chain.sh                  build proven chain into build/ and images/
#   scripts/build-boot-chain.sh --verify         build in a temp dir, check known-good
#                                                hashes + structure, write nothing to repo
#   NET_IFNAMES=1 scripts/build-boot-chain.sh    append `net.ifnames=0` (default out:
#                                                images/boot-thyme-v3-net.img)
#   KERNEL=~/k/Image BOOT_OUT=images/boot-thyme-v3-kernelnew.img \
#       scripts/build-boot-chain.sh              package a newer kernel (raw Image or
#                                                Image.gz; gz is decompressed for v3)
#   KERNEL=... BOOT_OUT=... scripts/build-boot-chain.sh --verify
#                                                structural checks for a custom kernel
#
# Options / environment:
#   KERNEL=<path>              raw arm64 Image or Image.gz [src/template-Image]
#   KERNEL_CMDLINE=<string>    full kernel cmdline [proven cmdline below]
#   NET_IFNAMES=1              append " net.ifnames=0" (unless already present)
#   KERNEL_OS_VERSION=13.0.0   boot header os_version [13.0.0]
#   KERNEL_OS_PATCH_LEVEL=2024-04  boot header os_patch_level [2024-04]
#   KERNEL_ALLOW_NON_IMAGE=1   skip the arm64 Image 'ARMd' magic check
#   BOOT_OUT=<path>            boot image output [images/boot-thyme-v3.img; with
#                              NET_IFNAMES=1 -> images/boot-thyme-v3-net.img;
#                              custom kernel/cmdline/OS -> boot-thyme-v3-custom*.img]
#   INITRAMFS_CPIO=<path>      initramfs cpio source [src/template-initramfs.cpio]
#   INITRAMFS_OUT=<path>       gzipped initramfs output [build/initramfs-template.cpio.gz]
#   INITRAMFS_MTIME=<epoch>    fixed gzip mtime+basename (deterministic) [1797589180]
#   HYPEROS_DTS=<path>         DTB source [src/template-hyperos-full-symbols.dts]
#   DTB_OUT=<path>             compiled DTB [build/dtb/thyme-hyperos-full-symbols.dtb]
#   VENDOR_STOCK_IMG=<path>    stock vendor_boot to extract ramdisk/cmdline from
#                              [firmware/hyperos/vendor_boot.img]
#   VENDOR_RAMDISK=<path>      override stock vendor ramdisk
#   VENDOR_CMDLINE=<string>    override stock vendor cmdline
#   VENDOR_BOOT_RAW_OUT=<path> raw vendor_boot (before 96 MiB pad)
#                              [build/vendor-boot-mainline-sym.img]
#   VENDOR_BOOT_OUT=<path>     96 MiB padded vendor_boot
#                              [images/vendor-boot-mainline-sym-96m.img]
#   DTBO_OUT=<path>            no-op dtbo image [images/dtbo-noop-a.img]
#   BUILD_DIR=<dir>            intermediate dir [<repo>/build]
#   IMAGES_DIR=<dir>           output dir [<repo>/images]
#   MKBOOTIMG=<path>           [tools/android-boot/root/usr/bin/mkbootimg]
#   UNPACK_BOOTIMG=<path>      [tools/android-boot/root/usr/bin/unpack_bootimg]
#   DTC=<path>                 [dtc from PATH]
#
# Known-good hashes (2026-12-18; mkbootimg 34.0.5, dtc 1.7.2, GNU gzip):
#   initramfs-template.cpio.gz  b2885e22ecb419144aa6d53d5fad2811d0b1e933e89f33045c7bb8400bc56bcf
#   thyme-hyperos-full-symbols.dtb  3787f08e2a4161c5d8e52e1cbd0f2daa5e1aa308684280d0f671ac0058f23fb8
#   dtbo-noop-a.img             2c20ae50b43ff5336193073b10474b35db595d8d8d77b71aebfa560790059656
#   vendor-boot-mainline-sym.img (raw)  f037a5aedb1ca8e2cab190e6cad649357b2687f51a7723d149896549359dcb33
#   vendor-boot-mainline-sym-96m.img    c89feca2582716053ab4a9646776ffc10ac9b576ffcddfe4f058cb555f5862c7
#   boot-thyme-v3.img           cdfec5de89eda2cc8c047e780e35f07d445879a8e5631ba580ad2fc3b565b3b1
#   boot-thyme-v3-net.img       760854f515769d5cf3d282854003fb07de36c95729b4d1678740cf7694ad22d1
#     (proven cmdline + " net.ifnames=0"; fbcon=font:TER16x32 uses a colon)
#
# Notes:
#  - gzip -9 stores the input basename and mtime, so the initramfs is compressed
#    from a copy named template-initramfs.cpio with a fixed mtime. Keep both
#    constants unless you intentionally want a different (still valid) hash.
#  - vendor_boot must use --base 0 with the stock offsets (0x8000 / 0x1000000 /
#    0x100 / 0x1f00000) and be zero-padded to 96 MiB, otherwise ABL hangs or
#    falls back to fastboot (see docs/BOOT-V3.md).
#  - Do not use --verify with BOOT_OUT/etc.: verify builds in a temp dir and
#    ignores explicit output paths.
#  - Build/verify scratch goes under $TMPDIR (default /tmp, ~200 MB peak). If
#    /tmp is a small tmpfs, run with `TMPDIR=/var/tmp ...`.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

usage() {
	sed -n '2,80p' "$0" | sed 's/^# \{0,1\}//'
}

VERIFY="${VERIFY:-0}"
NET_IFNAMES="${NET_IFNAMES:-0}"
for arg in "$@"; do
	case "$arg" in
	--verify) VERIFY=1 ;;
	--net-ifnames) NET_IFNAMES=1 ;;
	-h | --help) usage; exit 0 ;;
	*)
		echo "build-boot-chain.sh: unknown argument: $arg (try --help)" >&2
		exit 2
		;;
	esac
done

die() {
	echo "build-boot-chain.sh: ERROR: $*" >&2
	exit 1
}

# --- scratch dir (always cleaned) ---
SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/thyme-boot-build.XXXXXX") || die "mktemp failed"
trap 'rm -rf "$SCRATCH"' 0 1 2 15

if [ "$VERIFY" = "1" ]; then
	if [ -n "${BUILD_DIR:-}" ] || [ -n "${IMAGES_DIR:-}" ] || [ -n "${BOOT_OUT:-}" ] ||
		[ -n "${VENDOR_BOOT_OUT:-}" ] || [ -n "${VENDOR_BOOT_RAW_OUT:-}" ] ||
		[ -n "${DTB_OUT:-}" ] || [ -n "${DTBO_OUT:-}" ] || [ -n "${INITRAMFS_OUT:-}" ]; then
		echo "note: --verify ignores BUILD_DIR/IMAGES_DIR/*_OUT; building in a temp dir"
	fi
	BUILD_DIR="$SCRATCH/build"
	IMAGES_DIR="$SCRATCH/images"
	BOOT_OUT=""
	VENDOR_BOOT_OUT=""
	VENDOR_BOOT_RAW_OUT=""
	DTB_OUT=""
	DTBO_OUT=""
	INITRAMFS_OUT=""
fi

BUILD_DIR="${BUILD_DIR:-$ROOT/build}"
IMAGES_DIR="${IMAGES_DIR:-$ROOT/images}"

# --- inputs ---
DEFAULT_KERNEL=0
KERNEL="${KERNEL:-$ROOT/src/template-Image}"
[ "$KERNEL" = "$ROOT/src/template-Image" ] && DEFAULT_KERNEL=1

DEFAULT_INITRAMFS=0
INITRAMFS_CPIO="${INITRAMFS_CPIO:-$ROOT/src/template-initramfs.cpio}"
[ "$INITRAMFS_CPIO" = "$ROOT/src/template-initramfs.cpio" ] && DEFAULT_INITRAMFS=1
INITRAMFS_MTIME="${INITRAMFS_MTIME:-1797589180}"

DEFAULT_DTS=0
HYPEROS_DTS="${HYPEROS_DTS:-$ROOT/src/template-hyperos-full-symbols.dts}"
[ "$HYPEROS_DTS" = "$ROOT/src/template-hyperos-full-symbols.dts" ] && DEFAULT_DTS=1

VENDOR_STOCK_IMG="${VENDOR_STOCK_IMG:-$ROOT/firmware/hyperos/vendor_boot.img}"

# --- outputs ---
OS_VERSION="${KERNEL_OS_VERSION:-13.0.0}"
OS_PATCH_LEVEL="${KERNEL_OS_PATCH_LEVEL:-2024-04}"
if [ -z "${BOOT_OUT:-}" ]; then
	if [ "$DEFAULT_KERNEL" = "1" ] && [ -z "${KERNEL_CMDLINE:-}" ] &&
		[ "$OS_VERSION" = "13.0.0" ] && [ "$OS_PATCH_LEVEL" = "2024-04" ]; then
		if [ "$NET_IFNAMES" = "1" ]; then
			BOOT_OUT="$IMAGES_DIR/boot-thyme-v3-net.img"
		else
			BOOT_OUT="$IMAGES_DIR/boot-thyme-v3.img"
		fi
	else
		# Never clobber the proven/net images when packaging a custom kernel
		# or cmdline; pass BOOT_OUT to choose the name explicitly.
		if [ "$NET_IFNAMES" = "1" ]; then
			BOOT_OUT="$IMAGES_DIR/boot-thyme-v3-custom-net.img"
		else
			BOOT_OUT="$IMAGES_DIR/boot-thyme-v3-custom.img"
		fi
		echo "note: custom kernel/cmdline/OS version; auto BOOT_OUT=$BOOT_OUT (set BOOT_OUT to override)"
	fi
fi
INITRAMFS_OUT="${INITRAMFS_OUT:-$BUILD_DIR/initramfs-template.cpio.gz}"
DTB_OUT="${DTB_OUT:-$BUILD_DIR/dtb/thyme-hyperos-full-symbols.dtb}"
VENDOR_BOOT_RAW_OUT="${VENDOR_BOOT_RAW_OUT:-$BUILD_DIR/vendor-boot-mainline-sym.img}"
VENDOR_BOOT_OUT="${VENDOR_BOOT_OUT:-$IMAGES_DIR/vendor-boot-mainline-sym-96m.img}"
DTBO_OUT="${DTBO_OUT:-$IMAGES_DIR/dtbo-noop-a.img}"

PROVEN_CMDLINE='console=tty0 loglevel=8 clk_ignore_unused pd_ignore_unused fbcon=font:TER16x32 log_buf_len=4M ignore_loglevel root=LABEL=ubuntu-rootfs'
PROVEN_NET_CMDLINE="$PROVEN_CMDLINE net.ifnames=0"
CMD="${KERNEL_CMDLINE:-$PROVEN_CMDLINE}"
if [ "$NET_IFNAMES" = "1" ]; then
	case " $CMD " in
	*" net.ifnames=0 "*) ;;
	*) CMD="$CMD net.ifnames=0" ;;
	esac
fi

EXPECT_INITRAMFS=b2885e22ecb419144aa6d53d5fad2811d0b1e933e89f33045c7bb8400bc56bcf
EXPECT_DTB=3787f08e2a4161c5d8e52e1cbd0f2daa5e1aa308684280d0f671ac0058f23fb8
EXPECT_DTBO=2c20ae50b43ff5336193073b10474b35db595d8d8d77b71aebfa560790059656
EXPECT_VENDOR_RAW=f037a5aedb1ca8e2cab190e6cad649357b2687f51a7723d149896549359dcb33
EXPECT_VENDOR_96M=c89feca2582716053ab4a9646776ffc10ac9b576ffcddfe4f058cb555f5862c7
EXPECT_BOOT_PROVEN=cdfec5de89eda2cc8c047e780e35f07d445879a8e5631ba580ad2fc3b565b3b1
EXPECT_BOOT_NET=760854f515769d5cf3d282854003fb07de36c95729b4d1678740cf7694ad22d1

# --- tools ---
MKBOOTIMG="${MKBOOTIMG:-$ROOT/tools/android-boot/root/usr/bin/mkbootimg}"
UNPACK_BOOTIMG="${UNPACK_BOOTIMG:-$ROOT/tools/android-boot/root/usr/bin/unpack_bootimg}"
DTC="${DTC:-dtc}"
[ -x "$MKBOOTIMG" ] || die "mkbootimg not found/executable: $MKBOOTIMG"
[ -x "$UNPACK_BOOTIMG" ] || die "unpack_bootimg not found/executable: $UNPACK_BOOTIMG"
command -v "$DTC" >/dev/null 2>&1 || die "dtc not found (install device-tree-compiler)"
for t in gzip python3 sha256sum cmp stat truncate; do
	command -v "$t" >/dev/null 2>&1 || die "missing host tool: $t"
done
for f in "$KERNEL" "$INITRAMFS_CPIO" "$HYPEROS_DTS"; do
	[ -f "$f" ] || die "missing input: $f"
done
[ -f "$VENDOR_STOCK_IMG" ] || [ -n "${VENDOR_RAMDISK:-}" ] || [ -n "${VENDOR_CMDLINE:-}" ] || \
	[ -f "$ROOT/build/vendor-stock/vendor_ramdisk" ] || \
	die "missing stock vendor_boot image: $VENDOR_STOCK_IMG (needed for stock vendor ramdisk/cmdline)"

mkdir -p "$BUILD_DIR" "$IMAGES_DIR"

# ============================================================================
echo "== thyme v3 boot-chain build =="
echo "repo      : $ROOT"
echo "build dir : $BUILD_DIR"
echo "images dir: $IMAGES_DIR"
echo "kernel    : $KERNEL"
echo "cmdline   : $CMD"
echo

# --- 1) kernel: decompress Image.gz to a raw arm64 Image (v3 boots raw Image) ---
BOOT_KERNEL="$KERNEL"
if python3 -c 'import sys; sys.exit(0 if open(sys.argv[1], "rb").read(2) == b"\x1f\x8b" else 1)' "$KERNEL"; then
	BOOT_KERNEL="$BUILD_DIR/boot-kernel.Image"
	echo "[1/7] kernel is gzip-compressed; decompressing -> $BOOT_KERNEL"
	gzip -dc "$KERNEL" >"$BOOT_KERNEL"
else
	echo "[1/7] kernel: raw Image"
fi
if [ "${KERNEL_ALLOW_NON_IMAGE:-0}" != "1" ]; then
	if ! python3 -c 'import sys; d=open(sys.argv[1],"rb").read(64); sys.exit(0 if d[56:60]==b"ARMd" else 1)' "$BOOT_KERNEL"; then
		die "not an arm64 Linux Image (no 'ARMd' magic at 0x38): $KERNEL (set KERNEL_ALLOW_NON_IMAGE=1 to override)"
	fi
fi
echo "      kernel raw size: $(stat -c %s "$BOOT_KERNEL") bytes"

# --- 2) initramfs: gzip -9 (deterministic basename + mtime; reproduces proven hash) ---
echo "[2/7] initramfs: gzip -9 -> $INITRAMFS_OUT"
GZIP_STAGE="$SCRATCH/initramfs-stage"
mkdir -p "$GZIP_STAGE"
cp -f "$INITRAMFS_CPIO" "$GZIP_STAGE/template-initramfs.cpio"
touch -d "@$INITRAMFS_MTIME" "$GZIP_STAGE/template-initramfs.cpio"
mkdir -p "$(dirname "$INITRAMFS_OUT")"
gzip -9 -c "$GZIP_STAGE/template-initramfs.cpio" >"$INITRAMFS_OUT"
gzip -t "$INITRAMFS_OUT" || die "gzip -t failed for $INITRAMFS_OUT"
echo "      $(stat -c %s "$INITRAMFS_OUT") bytes (mtime=$INITRAMFS_MTIME)"

# --- 3) DTB: dtc -@ (needs __symbols__ + tlmm for the no-op dtbo overlay) ---
echo "[3/7] DTB: dtc -@ -> $DTB_OUT"
mkdir -p "$(dirname "$DTB_OUT")" "$BUILD_DIR/dtb"
if ! "$DTC" -@ -I dts -O dtb -o "$DTB_OUT" "$HYPEROS_DTS" 2>"$BUILD_DIR/dtb/dtc-symbols.log"; then
	die "dtc failed for $HYPEROS_DTS (see $BUILD_DIR/dtb/dtc-symbols.log)"
fi
"$DTC" -I dtb -O dts "$DTB_OUT" >"$SCRATCH/dtb-check.dts" 2>/dev/null || die "compiled DTB does not decompile: $DTB_OUT"
grep -q '__symbols__' "$SCRATCH/dtb-check.dts" || die "DTB lacks __symbols__; dtbo overlay cannot resolve &tlmm (was dtc -@ used?)"
grep -q 'tlmm = ' "$SCRATCH/dtb-check.dts" || die "DTB __symbols__ lacks a 'tlmm' label; dtbo-noop-a.img targets &tlmm"
echo "      $(stat -c %s "$DTB_OUT") bytes; __symbols__/tlmm OK; dtc warning lines: $(wc -l <"$BUILD_DIR/dtb/dtc-symbols.log")"

# --- 4) stock vendor ramdisk + vendor cmdline (from firmware/hyperos/vendor_boot.img) ---
echo "[4/7] vendor_boot inputs"
DEFAULT_VRD=0
DEFAULT_VCMDLINE=0
extract_vendor() { # $1=ramdisk_out (or -) $2=cmdline_out (or -)
	python3 - "$VENDOR_STOCK_IMG" "$1" "$2" <<'PY'
import struct
import sys

src, ramdisk_out, cmdline_out = sys.argv[1], sys.argv[2], sys.argv[3]
data = open(src, "rb").read()
magic, ver, page, kaddr, raddr, vrsize = struct.unpack_from("<8sIIIII", data, 0)
if magic != b"VNDRBOOT" or ver != 3:
    sys.exit(f"unexpected stock vendor_boot header: magic={magic!r} ver={ver}")
if ramdisk_out != "-":
    open(ramdisk_out, "wb").write(data[page:page + vrsize])
if cmdline_out != "-":
    cmdline = data[28:28 + 2048].split(b"\0")[0].decode()
    open(cmdline_out, "w").write(cmdline)
PY
}

VCMDLINE="${VENDOR_CMDLINE:-}"
if [ -z "$VCMDLINE" ]; then
	if [ -f "$VENDOR_STOCK_IMG" ]; then
		mkdir -p "$BUILD_DIR/vendor-stock"
		extract_vendor - "$BUILD_DIR/vendor-stock/vendor_cmdline.txt" ||
			die "failed to extract stock vendor cmdline from $VENDOR_STOCK_IMG"
		VCMDLINE=$(cat "$BUILD_DIR/vendor-stock/vendor_cmdline.txt")
		DEFAULT_VCMDLINE=1
		echo "      vendor cmdline: extracted from $VENDOR_STOCK_IMG ($(printf %s "$VCMDLINE" | wc -c) bytes)"
	else
		echo "      WARNING: $VENDOR_STOCK_IMG missing; using built-in stock vendor cmdline" >&2
		VCMDLINE='console=ttyMSM0,115200n8 androidboot.hardware=qcom androidboot.console=ttyMSM0 androidboot.memcg=1 lpm_levels.sleep_disabled=1 video=vfb:640x400,bpp=32,memsize=3072000 msm_rtb.filter=0x237 service_locator.enable=1 androidboot.usbcontroller=a600000.dwc3 swiotlb=2048 loop.max_part=7 cgroup.memory=nokmem,nosocket reboot=panic_warm buildvariant=user'
	fi
else
	echo "      vendor cmdline: overridden by VENDOR_CMDLINE"
fi

if [ -n "${VENDOR_RAMDISK:-}" ]; then
	VRD="$VENDOR_RAMDISK"
	[ -f "$VRD" ] || die "VENDOR_RAMDISK missing: $VRD"
	echo "      vendor ramdisk: overridden: $VRD"
else
	mkdir -p "$BUILD_DIR/vendor-stock"
	VRD="$BUILD_DIR/vendor-stock/vendor_ramdisk"
	if [ -f "$VENDOR_STOCK_IMG" ]; then
		extract_vendor "$VRD" - || die "failed to extract stock vendor ramdisk from $VENDOR_STOCK_IMG"
		DEFAULT_VRD=1
		echo "      vendor ramdisk: extracted from $VENDOR_STOCK_IMG ($(stat -c %s "$VRD") bytes)"
	elif [ -f "$ROOT/build/vendor-stock/vendor_ramdisk" ]; then
		cp -f "$ROOT/build/vendor-stock/vendor_ramdisk" "$VRD"
		DEFAULT_VRD=1
		echo "      WARNING: stock vendor_boot image missing; reused $ROOT/build/vendor-stock/vendor_ramdisk" >&2
	else
		die "no vendor ramdisk source (set VENDOR_RAMDISK or provide $VENDOR_STOCK_IMG)"
	fi
fi

# --- 5) vendor_boot v3: stock load addresses/cmdline, then pad to 96 MiB ---
echo "[5/7] vendor_boot: mkbootimg v3 + 96 MiB zero pad"
mkdir -p "$(dirname "$VENDOR_BOOT_RAW_OUT")" "$(dirname "$VENDOR_BOOT_OUT")"
"$MKBOOTIMG" \
	--header_version 3 \
	--pagesize 4096 \
	--base 0 \
	--kernel_offset 0x8000 \
	--ramdisk_offset 0x01000000 \
	--tags_offset 0x100 \
	--dtb_offset 0x01f00000 \
	--vendor_boot "$VENDOR_BOOT_RAW_OUT" \
	--vendor_ramdisk "$VRD" \
	--dtb "$DTB_OUT" \
	--vendor_cmdline "$VCMDLINE"
raw_size=$(stat -c %s "$VENDOR_BOOT_RAW_OUT")
[ "$raw_size" -le 100663296 ] || die "raw vendor_boot ($raw_size B) exceeds the 96 MiB partition"
cp -f "$VENDOR_BOOT_RAW_OUT" "$VENDOR_BOOT_OUT"
truncate -s 100663296 "$VENDOR_BOOT_OUT"
echo "      raw $raw_size bytes ($VENDOR_BOOT_RAW_OUT) -> padded $(stat -c %s "$VENDOR_BOOT_OUT") bytes"

# --- 6) dtbo no-op: single-entry table -> &tlmm empty overlay ---
echo "[6/7] dtbo no-op: a.dts -> a.dtb -> single-entry table"
NOOP_DIR="$BUILD_DIR/noop-variants"
mkdir -p "$NOOP_DIR" "$(dirname "$DTBO_OUT")"
cat >"$NOOP_DIR/a.dts" <<'EOF'
/dts-v1/;
/plugin/;
/ {
	qcom,board-id = <0x2d 0x00>;
	fragment@0 {
		target = <&tlmm>;
		__overlay__ { };
	};
};
EOF
"$DTC" -@ -I dts -O dtb -o "$NOOP_DIR/a.dtb" "$NOOP_DIR/a.dts" 2>"$NOOP_DIR/dtc.log" ||
	die "dtc failed for $NOOP_DIR/a.dts (see $NOOP_DIR/dtc.log)"
python3 - "$NOOP_DIR/a.dtb" "$DTBO_OUT" <<'PY'
import struct
import sys

dtb = open(sys.argv[1], "rb").read()
# Android dt_table_header/dt_table_entry are big-endian.
header = struct.pack(">IIIIIIII", 0xD7B7AB1E, 64 + len(dtb), 32, 32, 1, 32, 4096, 0)
entry = struct.pack(">IIII4I", len(dtb), 64, 0, 0, 0, 0, 0, 0)
open(sys.argv[2], "wb").write(header + entry + dtb)
PY
echo "      $(stat -c %s "$DTBO_OUT") bytes (header+1 entry+$(stat -c %s "$NOOP_DIR/a.dtb") B dtb)"

# --- 7) boot v3: raw Image + initramfs + cmdline ---
echo "[7/7] boot: mkbootimg v3 -> $BOOT_OUT"
mkdir -p "$(dirname "$BOOT_OUT")"
"$MKBOOTIMG" \
	--header_version 3 \
	--kernel "$BOOT_KERNEL" \
	--ramdisk "$INITRAMFS_OUT" \
	--cmdline "$CMD" \
	--os_version "$OS_VERSION" \
	--os_patch_level "$OS_PATCH_LEVEL" \
	-o "$BOOT_OUT"
echo "      $(stat -c %s "$BOOT_OUT") bytes"

# ============================================================================
echo
echo "== structural validation =="
FAILS=0

# boot: unpack and compare payloads + header fields
"$UNPACK_BOOTIMG" --boot_img "$BOOT_OUT" --out "$SCRATCH/boot-unpack" >"$SCRATCH/boot.info" 2>&1 ||
	die "unpack_bootimg failed on $BOOT_OUT"
grep -q 'boot image header version: 3' "$SCRATCH/boot.info" || die "boot image is not header v3"
grep -Fq "command line args: $CMD" "$SCRATCH/boot.info" || die "boot image cmdline mismatch in header"
cmp -s "$SCRATCH/boot-unpack/kernel" "$BOOT_KERNEL" || die "boot image kernel payload differs from $BOOT_KERNEL"
cmp -s "$SCRATCH/boot-unpack/ramdisk" "$INITRAMFS_OUT" || die "boot image ramdisk payload differs from $INITRAMFS_OUT"
echo "  PASS  boot: header v3, cmdline, kernel+ramdisk payloads match"

# vendor_boot: header fields, payload placement, 96 MiB zero padding
python3 - "$VENDOR_BOOT_OUT" "$VENDOR_BOOT_RAW_OUT" "$DTB_OUT" "$VRD" "$VCMDLINE" <<'PY' || die "vendor_boot structural check failed"
import os
import struct
import sys

padded_p, raw_p, dtb_p, rd_p, cmdline = sys.argv[1:6]
data = open(padded_p, "rb").read()
raw = open(raw_p, "rb").read()
dtb = open(dtb_p, "rb").read()
rd = open(rd_p, "rb").read()
errs = []

if len(data) != 100663296:
    errs.append(f"padded size {len(data)} != 96 MiB")
if data[:len(raw)] != raw:
    errs.append("padded prefix differs from raw vendor_boot")
if set(data[len(raw):]) != {0}:
    errs.append("vendor_boot tail is not zero padding")
if len(raw) < 4096:
    errs.append("raw vendor_boot too small")

magic, ver, page, kaddr, raddr, vrsize = struct.unpack_from("<8sIIIII", data, 0)
cmd = data[28:28 + 2048].split(b"\0")[0].decode()
tags = struct.unpack_from("<I", data, 2076)[0]
board = data[2080:2096]
hsize, dtbsize, dtbaddr = struct.unpack_from("<IIQ", data, 2096)

if magic != b"VNDRBOOT":
    errs.append(f"bad magic {magic!r}")
if ver != 3:
    errs.append(f"header_version {ver} != 3")
if page != 4096:
    errs.append(f"page_size {page} != 4096")
if kaddr != 0x8000:
    errs.append(f"kernel_addr {kaddr:#x} != 0x8000")
if raddr != 0x1000000:
    errs.append(f"ramdisk_addr {raddr:#x} != 0x1000000")
if tags != 0x100:
    errs.append(f"tags_addr {tags:#x} != 0x100")
if dtbaddr != 0x1f00000:
    errs.append(f"dtb_addr {dtbaddr:#x} != 0x1f00000")
if vrsize != len(rd):
    errs.append(f"vendor_ramdisk_size {vrsize} != {len(rd)}")
if cmd != cmdline:
    errs.append("vendor cmdline differs from expected")
if board != b"\0" * 16:
    errs.append("board name is not empty")
if hsize != 0x840:
    errs.append(f"header_size {hsize:#x} != 0x840")
if dtbsize != len(dtb):
    errs.append(f"dtb_size {dtbsize} != {len(dtb)}")
if set(data[2112:4096]) != {0}:
    errs.append("header page tail is not zero")

rd_off = page
dtb_off = page + ((len(rd) + page - 1) // page) * page
raw_end = dtb_off + ((len(dtb) + page - 1) // page) * page
if data[rd_off:rd_off + len(rd)] != rd:
    errs.append("vendor ramdisk payload mismatch")
if data[dtb_off:dtb_off + len(dtb)] != dtb:
    errs.append("vendor dtb payload mismatch")
if raw_end != len(raw):
    errs.append(f"raw vendor_boot size {len(raw)} != expected {raw_end}")

if errs:
    print("  FAIL  vendor_boot:")
    for e in errs:
        print("        - " + e)
    sys.exit(1)
print(f"  PASS  vendor_boot: v3, stock addrs 0x8000/0x1000000/0x100/0x1f00000, "
      f"ramdisk+dtb payloads, cmdline, 96 MiB zero pad")
PY

# dtbo: big-endian single-entry table wrapping the a.dtb
python3 - "$DTBO_OUT" "$NOOP_DIR/a.dtb" <<'PY' || die "dtbo structural check failed"
import struct
import sys

img_p, dtb_p = sys.argv[1], sys.argv[2]
img = open(img_p, "rb").read()
dtb = open(dtb_p, "rb").read()
errs = []
if len(img) < 64:
    sys.exit("  FAIL  dtbo: image shorter than header+entry")
magic, total, hsize, esize, count, eoff, page, ver = struct.unpack_from(">IIIIIIII", img, 0)
dt_size, dt_off, dt_id, dt_rev = struct.unpack_from(">IIII", img, eoff)
if (magic, total, hsize, esize, count, eoff, page, ver) != (0xD7B7AB1E, len(img), 32, 32, 1, 32, 4096, 0):
    errs.append("dt_table header fields unexpected")
if (dt_size, dt_off, dt_id, dt_rev) != (len(dtb), 64, 0, 0):
    errs.append("dt_table entry fields unexpected")
if img[64:] != dtb:
    errs.append("dtbo payload != a.dtb")
if not dtb.startswith(b"\xd0\x0d\xfe\xed"):
    errs.append("a.dtb lacks FDT magic")
if b"__fixups__" not in dtb or b"tlmm" not in dtb:
    errs.append("a.dtb lacks __fixups__/tlmm fixup (target = <&tlmm> unresolved)")
if errs:
    print("  FAIL  dtbo:")
    for e in errs:
        print("        - " + e)
    sys.exit(1)
print("  PASS  dtbo: big-endian single-entry table, &tlmm empty overlay (a.dtb)")
PY

# dtb: valid FDT, __symbols__ + tlmm (already checked above; repeat on final path)
"$DTC" -I dtb -O dts "$DTB_OUT" >"$SCRATCH/dtb-final.dts" 2>/dev/null || die "final DTB does not decompile"
grep -q '__symbols__' "$SCRATCH/dtb-final.dts" || die "final DTB lacks __symbols__"
grep -q 'tlmm = ' "$SCRATCH/dtb-final.dts" || die "final DTB lacks tlmm symbol"
echo "  PASS  dtb: valid FDT with __symbols__ and tlmm label"

# ============================================================================
echo
echo "== sha256 =="
H_INITRAMFS=$(sha256sum "$INITRAMFS_OUT" | awk '{print $1}')
H_DTB=$(sha256sum "$DTB_OUT" | awk '{print $1}')
H_DTBO=$(sha256sum "$DTBO_OUT" | awk '{print $1}')
H_VENDOR_RAW=$(sha256sum "$VENDOR_BOOT_RAW_OUT" | awk '{print $1}')
H_VENDOR_96M=$(sha256sum "$VENDOR_BOOT_OUT" | awk '{print $1}')
H_BOOT=$(sha256sum "$BOOT_OUT" | awk '{print $1}')
printf '%s  %s (%s bytes)\n' "$H_INITRAMFS" "$INITRAMFS_OUT" "$(stat -c %s "$INITRAMFS_OUT")"
printf '%s  %s (%s bytes)\n' "$H_DTB" "$DTB_OUT" "$(stat -c %s "$DTB_OUT")"
printf '%s  %s (%s bytes)\n' "$H_DTBO" "$DTBO_OUT" "$(stat -c %s "$DTBO_OUT")"
printf '%s  %s (%s bytes)\n' "$H_VENDOR_RAW" "$VENDOR_BOOT_RAW_OUT" "$(stat -c %s "$VENDOR_BOOT_RAW_OUT")"
printf '%s  %s (%s bytes)\n' "$H_VENDOR_96M" "$VENDOR_BOOT_OUT" "$(stat -c %s "$VENDOR_BOOT_OUT")"
printf '%s  %s (%s bytes)\n' "$H_BOOT" "$BOOT_OUT" "$(stat -c %s "$BOOT_OUT")"

# ============================================================================
echo
echo "== known-good comparison =="
check_expected() { # $1 label, $2 actual hash, $3 expected hash
	if [ "$2" = "$3" ]; then
		echo "  PASS  $1 = $2"
	else
		echo "  FAIL  $1 = $2 (expected $3)"
		FAILS=$((FAILS + 1))
	fi
}
skip_expected() { # $1 label, $2 actual hash, $3 reason
	echo "  SKIP  $1 = $2 ($3)"
}

if [ "$DEFAULT_INITRAMFS" = "1" ]; then
	check_expected "initramfs" "$H_INITRAMFS" "$EXPECT_INITRAMFS"
else
	skip_expected "initramfs" "$H_INITRAMFS" "custom INITRAMFS_CPIO"
fi
if [ "$DEFAULT_DTS" = "1" ]; then
	check_expected "dtb" "$H_DTB" "$EXPECT_DTB"
else
	skip_expected "dtb" "$H_DTB" "custom HYPEROS_DTS"
fi
check_expected "dtbo-noop-a" "$H_DTBO" "$EXPECT_DTBO"
if [ "$DEFAULT_DTS" = "1" ] && [ "$DEFAULT_VRD" = "1" ] && [ "$DEFAULT_VCMDLINE" = "1" ]; then
	check_expected "vendor_boot raw" "$H_VENDOR_RAW" "$EXPECT_VENDOR_RAW"
	check_expected "vendor_boot 96m" "$H_VENDOR_96M" "$EXPECT_VENDOR_96M"
else
	skip_expected "vendor_boot raw" "$H_VENDOR_RAW" "custom DTB/ramdisk/cmdline"
	skip_expected "vendor_boot 96m" "$H_VENDOR_96M" "custom DTB/ramdisk/cmdline"
fi
if [ "$DEFAULT_KERNEL" = "1" ] && [ "$DEFAULT_INITRAMFS" = "1" ] && [ "$CMD" = "$PROVEN_CMDLINE" ]; then
	check_expected "boot (proven cmdline)" "$H_BOOT" "$EXPECT_BOOT_PROVEN"
elif [ "$DEFAULT_KERNEL" = "1" ] && [ "$DEFAULT_INITRAMFS" = "1" ] && [ "$CMD" = "$PROVEN_NET_CMDLINE" ]; then
	check_expected "boot (proven + net.ifnames=0)" "$H_BOOT" "$EXPECT_BOOT_NET"
else
	skip_expected "boot" "$H_BOOT" "custom kernel/initramfs/cmdline; verify payloads above"
fi

echo
if [ "$VERIFY" = "1" ]; then
	if [ "$FAILS" -eq 0 ]; then
		echo "verify: PASS (structure + known-good hashes; nothing written to repo)"
		exit 0
	fi
	echo "verify: FAIL ($FAILS known-good mismatch(es))" >&2
	exit 1
fi
if [ "$FAILS" -eq 0 ]; then
	echo "known-good check: PASS (byte-identical to the proven chain)"
else
	echo "WARNING: $FAILS known-good hash mismatch(es); artifacts are structurally valid but differ from the proven chain." >&2
	echo "         Re-run with --verify for a strict check (new kernel/DTB/cmdline changes are expected to differ)." >&2
fi
echo
echo "done. boot image: $BOOT_OUT"
if [ "$NET_IFNAMES" = "1" ]; then
	echo "note: cmdline includes net.ifnames=0 (wlan0 instead of wlp1s0); verify USB ECM still names usb0 on first boot."
fi
