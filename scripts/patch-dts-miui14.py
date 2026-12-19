#!/usr/bin/env python3
"""Rewrite the reserved-memory map in a thyme DTS from the HyperOS 2 layout
to the MIUI 14 (installed bootloader/TZ) layout.

The known-good community boot image was built against HyperOS 2 firmware.
The user's phone still runs MIUI 14 firmware, whose TZ validates PAS carveouts
at different addresses (notably ADSP 0x8bb00000 instead of 0x91700000).  The
kernel is unchanged; only the appended DTB needs the matching map.

Usage: patch-dts-miui14.py input.dts [output.dts]
"""
import re
import sys

# (old_name, old_addr, old_size) -> (new_name, new_addr, new_size)
MAP = {
    "memory@80b00000": ("memory@80b00000", "0x80b00000", "0x5300000"),  # removed
    "memory@8c41a000": ("memory@8681a000", "0x8681a000", "0x2000"),     # gpu zap
    "memory@8ca00000": ("memory@86e00000", "0x86e00000", "0x500000"),   # venus
    "memory@8d400000": ("memory@87800000", "0x87800000", "0x1400000"),  # cdsp
    "memory@8e800000": ("memory@88c00000", "0x88c00000", "0x2f00000"),  # slpi
    "memory@91700000": ("memory@8bb00000", "0x8bb00000", "0x2500000"),  # adsp
    "memory@93c00000": ("memory@8e000000", "0x8e000000", "0x100000"),   # spss
    "memory@93d00000": ("memory@8e100000", "0x8e100000", "0x4600000"),  # cdsp secure heap
}


def main():
    src, dst = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else sys.argv[1]
    text = open(src, encoding="utf-8").read()
    for old, (new, addr, size) in MAP.items():
        # rename node name and rewrite its following reg property.  Work on the
        # node block only: find "old {" then the first "reg = <...>;" after it.
        pat = re.compile(re.escape(old) + r"(\s*\{)")
        m = pat.search(text)
        if not m:
            print(f"WARN: node {old} not found", file=sys.stderr)
            continue
        start = m.start()
        end = text.find("};", start)
        if end < 0:
            raise SystemExit(f"unterminated node {old}")
        block = text[start:end + 2]
        block2 = block.replace(old, new, 1)
        block2, n = re.subn(
            r"reg\s*=\s*<[^>]*>;",
            f"reg = <0x0 {addr} 0x0 {size}>;",
            block2,
            count=1,
        )
        if n != 1:
            raise SystemExit(f"could not rewrite reg in {old}")
        text = text[:start] + block2 + text[end + 2:]
        print(f"{old} -> {new} [{addr} + {size}]")
    open(dst, "w", encoding="utf-8").write(text)
    print(f"wrote {dst}")


if __name__ == "__main__":
    main()
