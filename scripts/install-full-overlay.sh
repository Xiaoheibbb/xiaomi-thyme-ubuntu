#!/bin/sh
# Install the full Ubuntu (GNOME + systemd) phone overlay into rootfs/ubuntu-gnome.
# Idempotent; run on host after `ubuntu-desktop` installation.
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
ROOTFS="${ROOTFS:-$ROOT/rootfs/ubuntu-gnome}"
OVERLAY="$ROOT/overlay-full"
CHROOT_RUN="$ROOT/scripts/chroot-run.sh"

[ -f "$ROOTFS/etc/os-release" ] || { echo "rootfs missing: $ROOTFS" >&2; exit 1; }
[ -d "$OVERLAY" ] || { echo "overlay-full missing: $OVERLAY" >&2; exit 1; }

echo "== 1) overlay files =="
cp -a "$OVERLAY/." "$ROOTFS/"
# keep the existing boot hook/recovery init; remove policy-rc.d so services may start
rm -f "$ROOTFS/usr/sbin/policy-rc.d"

echo "== 2) user thyme =="
if ! grep -q '^thyme:' "$ROOTFS/etc/passwd"; then
	"$CHROOT_RUN" --rootfs "$ROOTFS" -- \
		useradd -m -u 1000 -s /bin/bash -c "Thyme" thyme
	for g in sudo video render audio input bluetooth dialout plugdev netdev i2c disk cdrom; do
		"$CHROOT_RUN" --rootfs "$ROOTFS" -- sh -c "getent group $g >/dev/null && usermod -aG $g thyme" || true
	done
	"$CHROOT_RUN" --rootfs "$ROOTFS" -- sh -c "echo 'thyme:thyme' | chpasswd"
fi
# ensure home ownership survives image build (make-full-rootfs-image.sh preserves it)
"$CHROOT_RUN" --rootfs "$ROOTFS" -- sh -c 'chown -R 1000:1000 /home/thyme 2>/dev/null || true'

echo "== 3) WiFi: no credentials embedded; configure WiFi after first boot =="
rm -f "$ROOTFS/etc/NetworkManager/system-connections/"*.nmconnection 2>/dev/null || true
rm -f "$ROOTFS/etc/wpa_supplicant/wpa.conf" 2>/dev/null || true

echo "== 4) init -> systemd, targets and unit enablement =="
ln -sfn /lib/systemd/systemd "$ROOTFS/sbin/init"
ln -sfn /usr/lib/systemd/system/graphical.target "$ROOTFS/etc/systemd/system/default.target"
if [ -f "$ROOTFS/usr/lib/systemd/system/gdm3.service" ]; then
	ln -sfn /usr/lib/systemd/system/gdm3.service "$ROOTFS/etc/systemd/system/display-manager.service"
elif [ -f "$ROOTFS/usr/lib/systemd/system/gdm.service" ]; then
	ln -sfn /usr/lib/systemd/system/gdm.service "$ROOTFS/etc/systemd/system/display-manager.service"
fi
mkdir -p "$ROOTFS/etc/systemd/system/graphical.target.wants"
ln -sfn /etc/systemd/system/display-manager.service "$ROOTFS/etc/systemd/system/graphical.target.wants/display-manager.service"
# resolved stub resolver for NetworkManager/systemd-resolved
if [ -d "$ROOTFS/run/systemd" ]; then :; fi
ln -sfn ../run/systemd/resolve/stub-resolv.conf "$ROOTFS/etc/resolv.conf" 2>/dev/null || true
W="$ROOTFS/etc/systemd/system/multi-user.target.wants"
G="$ROOTFS/etc/systemd/system/graphical.target.wants"
S="$ROOTFS/etc/systemd/system/sysinit.target.wants"
GT="$ROOTFS/etc/systemd/system/getty.target.wants"
mkdir -p "$W" "$G" "$S" "$GT"
# standard services (only link if unit exists)
for unit in ssh.service NetworkManager.service NetworkManager-dispatcher.service bluetooth.service systemd-resolved.service chronyd.service; do
	for d in /usr/lib/systemd/system /lib/systemd/system; do
		if [ -f "$ROOTFS$d/$unit" ]; then
			ln -sfn "$d/$unit" "$W/$unit"; break
		fi
	done
done
# phone units
ln -sfn /etc/systemd/system/thyme-usb-net.service "$W/thyme-usb-net.service"
ln -sfn /etc/systemd/system/thyme-usb-gadget.service "$S/thyme-usb-gadget.service"
ln -sfn /etc/systemd/system/thyme-audio.service "$G/thyme-audio.service"
# panel/display + GPU performance units (HBM & display init are required)
ln -sfn /etc/systemd/system/thyme-display.service "$W/thyme-display.service"
ln -sfn /etc/systemd/system/thyme-hbm.service "$G/thyme-hbm.service"
ln -sfn /etc/systemd/system/thyme-gpu-perf.service "$W/thyme-gpu-perf.service"
ln -sfn /etc/systemd/system/thyme-camera-probe-retry.service "$W/thyme-camera-probe-retry.service"
# Sensors are experimental and currently broken (SEE/LSM6DSO I2C timeout); keep units
# and HexagonFS in the image but do NOT enable SLPI/hexagonrpcd at boot.
rm -f "$W/thyme-slpi.service" "$W/thyme-hexagonrpcd-sdsp.service" 2>/dev/null || true
# SLPI sensor-core firmware (MDT header loaded as slpi.mbn + b* segments)
if [ -f "$ROOT/firmware/modem/image/slpi.mdt" ]; then
	mkdir -p "$ROOTFS/lib/firmware/qcom/sm8250/umi"
	cp -f "$ROOT/firmware/modem/image/slpi.mdt" "$ROOTFS/lib/firmware/qcom/sm8250/umi/slpi.mbn"
	cp -f "$ROOT"/firmware/modem/image/slpi.b* "$ROOTFS/lib/firmware/qcom/sm8250/umi/"
	chmod 644 "$ROOTFS"/lib/firmware/qcom/sm8250/umi/slpi.*
fi
for d in /usr/lib/systemd/system /lib/systemd/system; do
	if [ -f "$ROOTFS$d/getty@.service" ]; then
		ln -sfn "$d/getty@.service" "$GT/getty@ttyGS0.service"; break
	fi
done
# GDM owns tty1; remove the old XFCE-era getty@tty1 to avoid a display conflict
rm -f "$ROOTFS/etc/systemd/system/getty.target.wants/getty@tty1.service" 2>/dev/null || true
# do not auto-start ModemManager (baseband optional; avoids boot-time wwan probe)
rm -f "$ROOTFS/etc/systemd/system/dbus-org.freedesktop.ModemManager1.service" \
      "$ROOTFS/etc/systemd/system/multi-user.target.wants/ModemManager.service" \
      "$ROOTFS/etc/systemd/system/multi-user.target.wants/snapd.service" \
      "$ROOTFS/etc/systemd/system/sockets.target.wants/snapd.socket" \
      "$ROOTFS/etc/systemd/system/multi-user.target.wants/snapd.seeded.service" \
      "$ROOTFS/etc/systemd/system/multi-user.target.wants/ubuntu-advantage.service" \
      "$ROOTFS/etc/systemd/system/multi-user.target.wants/ua-reboot-cmds.service" \
      "$ROOTFS/etc/systemd/system/timers.target.wants/ua-timer.timer" \
      "$ROOTFS/etc/systemd/system/timers.target.wants/motd-news.timer" 2>/dev/null || true
# machine-id / hostname
if [ ! -s "$ROOTFS/etc/machine-id" ]; then
	python3 -c 'import uuid; print(uuid.uuid4().hex)' > "$ROOTFS/etc/machine-id"
fi
printf 'thyme\n' > "$ROOTFS/etc/hostname"

chmod 644 "$ROOTFS/etc/hosts" 2>/dev/null || true
echo "== 5) dconf system defaults =="
if [ -x "$ROOTFS/usr/bin/dconf" ]; then
	"$CHROOT_RUN" --rootfs "$ROOTFS" -- dconf compile /etc/dconf/db/local /etc/dconf/db/local.d || echo "dconf compile failed (will retry on device)"
else
	echo "dconf binary missing; skipping compile"
fi

echo "== done =="
ls -l "$ROOTFS/sbin/init" "$ROOTFS/etc/systemd/system/display-manager.service" 2>/dev/null || true

# Hide internal UFS partitions from GNOME dock: mask udisks2 (USB automount off).
ln -sfn /dev/null "$ROOTFS/etc/systemd/system/udisks2.service"
rm -f "$ROOTFS/etc/systemd/system/graphical.target.wants/udisks2.service"

# chroot-run.sh mounts /proc /sys /dev; always unmount before image builds.
"$ROOT/scripts/chroot-run.sh" --umount >/dev/null 2>&1 || true
