#!/bin/sh
# Sanitize rootfs/ubuntu-gnome for a clean public release image:
# - reset user home to skeleton + overlay desktop/autostart (keep monitors.xml)
# - remove WiFi credentials, SSH host keys/user keys, logs, caches, machine-id, bluetooth pairings
# - disable experimental sensor services (SLPI/hexagonrpcd) by default
# - ensure display/HBM/GPU units enabled and ssh host keys regenerate on first boot
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
ROOTFS="${ROOTFS:-$ROOT/rootfs/ubuntu-gnome}"
OVERLAY="${OVERLAY:-$ROOT/overlay-full}"
[ -f "$ROOTFS/etc/os-release" ] || { echo "rootfs missing: $ROOTFS" >&2; exit 1; }

echo "== 1) reset home/thyme to clean skeleton + overlay =="
TMP=$(mktemp -d)
[ -f "$ROOTFS/home/thyme/.config/monitors.xml" ] && cp -a "$ROOTFS/home/thyme/.config/monitors.xml" "$TMP/" || true
rm -rf "$ROOTFS/home/thyme"
mkdir -p "$ROOTFS/home/thyme"
cp -a "$ROOTFS/etc/skel/." "$ROOTFS/home/thyme/" 2>/dev/null || true
cp -a "$OVERLAY/home/thyme/." "$ROOTFS/home/thyme/" 2>/dev/null || true
[ -f "$TMP/monitors.xml" ] && { mkdir -p "$ROOTFS/home/thyme/.config"; cp -a "$TMP/monitors.xml" "$ROOTFS/home/thyme/.config/monitors.xml"; }
rm -rf "$TMP"
chown -R 1000:1000 "$ROOTFS/home/thyme"
for d in 下载 公共 图片 文档 桌面 模板 视频 音乐 Pictures; do mkdir -p "$ROOTFS/home/thyme/$d"; chown 1000:1000 "$ROOTFS/home/thyme/$d"; done
rm -f "$ROOTFS/home/thyme/.sudo_as_admin_successful" "$ROOTFS/home/thyme/cap_%d"

echo "== 2) remove credentials / host-specific state =="
rm -f "$ROOTFS"/etc/NetworkManager/system-connections/*.nmconnection
rm -f "$ROOTFS/etc/wpa_supplicant/wpa.conf"
rm -f "$ROOTFS"/etc/ssh/ssh_host_*_key "$ROOTFS"/etc/ssh/ssh_host_*_key.pub
rm -rf "$ROOTFS/root/.ssh" "$ROOTFS/home/thyme/.ssh" "$ROOTFS/root/.bash_history" "$ROOTFS/home/thyme/.bash_history"
rm -f "$ROOTFS/etc/machine-id" "$ROOTFS/var/lib/dbus/machine-id" "$ROOTFS/var/lib/systemd/random-seed"
rm -rf "$ROOTFS/var/lib/bluetooth"/* "$ROOTFS/var/lib/AccountsService/icons"/* 2>/dev/null || true
rm -rf "$ROOTFS/home/thyme/.local" "$ROOTFS/home/thyme/.cache" "$ROOTFS/home/thyme/.mozilla" "$ROOTFS/home/thyme/.config/mozilla"
# keep hostname thyme / hosts; clear logs & caches
find "$ROOTFS/var/log" -type f -delete 2>/dev/null || true
rm -rf "$ROOTFS/var/cache/apt/archives"/*.deb "$ROOTFS/tmp"/* "$ROOTFS/var/tmp"/* 2>/dev/null || true
rm -rf "$ROOTFS/var/lib/gdm3/.cache" "$ROOTFS/var/lib/gdm3/.config" 2>/dev/null || true

echo "== 3) systemd units: enable display/HBM/GPU; disable sensors & wpa_supplicant =="
W="$ROOTFS/etc/systemd/system/multi-user.target.wants"
G="$ROOTFS/etc/systemd/system/graphical.target.wants"
S="$ROOTFS/etc/systemd/system/sysinit.target.wants"
mkdir -p "$W" "$G" "$S"
rm -f "$W/thyme-slpi.service" "$W/thyme-hexagonrpcd-sdsp.service" "$W/wpa_supplicant.service"
rm -f "$G/thyme-slpi.service" "$S/thyme-slpi.service"
ln -sfn /etc/systemd/system/thyme-display.service "$W/thyme-display.service"
ln -sfn /etc/systemd/system/thyme-hbm.service "$G/thyme-hbm.service"
ln -sfn /etc/systemd/system/thyme-gpu-perf.service "$W/thyme-gpu-perf.service"
ln -sfn /etc/systemd/system/thyme-audio.service "$G/thyme-audio.service"
ln -sfn /etc/systemd/system/thyme-usb-net.service "$W/thyme-usb-net.service"
ln -sfn /etc/systemd/system/thyme-usb-gadget.service "$S/thyme-usb-gadget.service"
ln -sfn /etc/systemd/system/thyme-camera-probe-retry.service "$W/thyme-camera-probe-retry.service"

echo "== 4) regenerate SSH host keys on first boot =="
mkdir -p "$ROOTFS/etc/systemd/system/ssh.service.d"
cat > "$ROOTFS/etc/systemd/system/ssh.service.d/10-hostkeys.conf" <<'EOD'
[Service]
ExecStartPre=/usr/bin/ssh-keygen -A
EOD
chmod 644 "$ROOTFS/etc/systemd/system/ssh.service.d/10-hostkeys.conf"

echo "== 5) machine-id / hostname =="
: > "$ROOTFS/etc/machine-id"
rm -f "$ROOTFS/etc/machine-id"
printf 'thyme\n' > "$ROOTFS/etc/hostname"
chmod 644 "$ROOTFS/etc/hostname"

echo "== done =="
