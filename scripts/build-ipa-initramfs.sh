#!/bin/sh
# Build an initramfs copy that contains stock ipa_fws firmware under
# /lib/firmware/qcom/sm8250/ so the mainline IPA driver can request it at
# probe time (~0.9 s, before the rootfs is mounted, ~6 s).
# Usage: scripts/build-ipa-initramfs.sh [out.cpio]
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUT=${1:-$ROOT/src/template-initramfs-ipa.cpio}
FW_DIR=${IPA_FW_DIR:-$ROOT/firmware/vendor-stock/firmware}
BASE=${BASE_INITRAMFS:-$ROOT/src/template-initramfs.cpio}
OVERLAY=$(mktemp -d)
trap 'rm -rf "$OVERLAY"' EXIT
mkdir -p "$OVERLAY/lib/firmware/qcom/sm8250"
cp "$FW_DIR"/ipa_fws.mdt "$FW_DIR"/ipa_fws.b0* "$FW_DIR"/ipa_fws.elf \
   "$OVERLAY/lib/firmware/qcom/sm8250/"
cp "$BASE" "$OUT"
(cd "$OVERLAY" && find . -type f | cpio -o -H newc 2>/dev/null) >> "$OUT"
echo "wrote $OUT ($(wc -c < "$OUT") bytes)"
