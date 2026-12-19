#!/bin/sh
# Build/install hexagonrpcd (linux-msm/hexagonrpc) on the phone (arm64).
# Usage (on phone): sh build-hexagonrpc.sh /path/to/hexagonrpc-src
set -eu
export PATH=/usr/local/bin:$PATH   # meson >= 1.4 from pip
SRC=${1:-/opt/sensor-src/hexagonrpc.src}
cd "$SRC"
/usr/local/bin/meson setup _build --prefix=/usr
ninja -C _build
ninja -C _build install
ldconfig
/usr/bin/hexagonrpcd -h || true
