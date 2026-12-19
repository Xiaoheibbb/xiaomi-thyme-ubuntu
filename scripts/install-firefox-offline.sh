#!/bin/sh
# Install the offline Mozilla Firefox arm64 deb (debs/firefox_162.0.1_arm64.deb).
# Run ON THE PHONE as root. Dependencies are already part of the GNOME rootfs.
set -eu
DEB=${1:-/root/firefox_162.0.1_arm64.deb}
dpkg -i "$DEB"
dpkg --configure -a || true
firefox --version
