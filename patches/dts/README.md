# Device tree

`template-hyperos-ipa.dts` is the DTS template used for boot/vendor_boot builds in v1.0.0.
It is based on the stock HyperOS IPA DTS with project changes:
- DSI panel (J2S MP 42 02 0B DSC), HBM/DC hooks, touch (FTS) and camera (thyme camera dtsi);
- FastRPC memory region / SLPI `qcom,vmids` / SENSORS_PD remote heap (experimental sensors chain);
- sensor power LDOs (l7a/l10a/l4c/l5c/l1c always-on) in the sensorpower vendor_boot;
- CS35L41 speaker BOOST4500;
- `soc_id=356`, `hw_platform=THYME` (HexagonFS socinfo);
- IPA/modem nodes (baseband deferred).

Build with `scripts/build-boot-chain.sh` (see docs/BUILD.md). Some vendor paths/phandles depend on the
stock HyperOS DTB base; if you rebuild from a different firmware version, re-apply changes carefully.
