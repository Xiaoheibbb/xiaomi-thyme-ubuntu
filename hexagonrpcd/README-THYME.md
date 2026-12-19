# hexagonrpcd (thyme / Slpi sensor bring-up fork)

Source: upstream **hexagonrpc 0.5.0** (see `README.md`, `COPYING`), patched for the Xiaomi 10S
(thyme) SLPI sensor stack.

## Modifications
- `hexagonrpcd/listener.c`: FastRPC input buffer limit 256B -> 16KB (SLPI writes up to 512B chunks).
- `hexagonrpcd/hexagonfs*.c/h`: virtual dir readdir; mapped write/truncate; O_RDWR fallback;
  path tracking; write-mode file creation.
- `hexagonrpcd/apps_std.c` + `hexagonrpcd/interface/apps_std.*`:
  - `fremove` (24), `fwrite` (5), `ftrunc` (32), `frename` (33) definitions/handlers;
  - write-mode `fopen` opens O_RDWR, truncates (O_TRUNC) and creates missing mapped files;
  - real `frename(temp.json -> /sns_reg_config)` → `sensors/sns_reg.conf`;
  - `sns_registry` local interface `get_property` (`hw_platform=THYME`, `soc_id=356`...).
- `hexagonrpcd/rpcd_builder.c`: sensor registry directory, `sensors_list`, `sns_reg_version`,
  root `sns_reg_config`, `temp.json`, `/vendor/etc/sensors`, ACDB, DSP libs, socinfo.
- `hexagonrpcd/rpcd.c`: `sns_registry` interface, hardware platform.

## Status
This fixes the registry pipeline (`SNS_REG_INIT` gone; 4534B `sns_reg.conf` generated) but the
LSM6DSO I2C transfer timeout remains — see `../docs/KNOWN-ISSUES.md` §B1. Services are disabled by
default in the release image.

## Build
See ../docs/BUILD.md §4 (meson/ninja). License: upstream hexagonrpc license (`COPYING`).
