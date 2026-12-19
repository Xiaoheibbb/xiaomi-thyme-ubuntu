#!/bin/sh
# Bring up usb0 (ECM) at 10.55.0.1/24 and serve DHCP/DNS to the host.
# Runs in foreground as a systemd simple service.
set -u
i=0
while [ "$i" -lt 60 ]; do
	[ -d /sys/class/net/usb0 ] && break
	i=$((i + 1))
	sleep 0.5
done
[ -d /sys/class/net/usb0 ] || { echo "thyme-usb-net: usb0 did not appear" >&2; exit 1; }
ip link set usb0 up
ip addr replace 10.55.0.1/24 dev usb0
exec /usr/sbin/dnsmasq --keep-in-foreground --port=0 --interface=usb0 --bind-interfaces \
	--dhcp-range=10.55.0.50,10.55.0.150,12h \
	--dhcp-host=02:1a:11:00:00:02,10.55.0.2 \
	--dhcp-option=3,10.55.0.1 --dhcp-option=6,223.5.5.5,119.29.29.29 \
	--dhcp-leasefile=/run/dnsmasq-usb.leases --log-facility=- --user=root \
	--conf-file=/dev/null
