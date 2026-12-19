#!/bin/sh
# Build/install libssc + iio-sensor-proxy (with SSC support) ON THE PHONE (arm64).
# Prereqs (already installed in rootfs/ubuntu-gnome):
#   libqmi-glib-dev libmbim-glib-dev protobuf-c-compiler libprotobuf-c-dev
#   protobuf-compiler libgirepository1.0-dev libgudev-1.0-dev libpolkit-gobject-1-dev
#   libglib2.0-dev libxml2-dev meson(pip>=1.4) ninja-build git build-essential
# Usage on phone: sh build-sensor-stack.sh
set -eu
export PATH=/usr/local/bin:$PATH
cd /opt/sensor-src
if [ ! -d libssc ]; then
  git clone --depth 1 https://codeberg.org/dylanvanassche/libssc.git
fi
rm -rf libssc/_build
/usr/local/bin/meson setup libssc/_build libssc --prefix=/usr/local
ninja -C libssc/_build
ninja -C libssc/_build install
ldconfig
if [ ! -d iio-sensor-proxy ]; then
  git clone --depth 1 https://gitlab.freedesktop.org/hadess/iio-sensor-proxy.git
fi
export PKG_CONFIG_PATH=/usr/local/lib/aarch64-linux-gnu/pkgconfig:/usr/local/lib/pkgconfig:${PKG_CONFIG_PATH:-}
rm -rf iio-sensor-proxy/_build
/usr/local/bin/meson setup iio-sensor-proxy/_build iio-sensor-proxy --prefix=/usr/local -Dssc-support=enabled
ninja -C iio-sensor-proxy/_build
ninja -C iio-sensor-proxy/_build install
ldconfig
echo "sensor stack installed: ssccli, monitor-sensor, /usr/local/libexec/iio-sensor-proxy"
