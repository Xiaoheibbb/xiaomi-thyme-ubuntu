#!/bin/sh
# Early USB gadget for thyme: ACM serial console (ttyGS0) + ECM network (usb0).
# Called by thyme-usb-gadget.service; keeps the USB debug/network path available
# even if the graphical desktop fails to start.
set -u
G=/sys/kernel/config/usb_gadget/thyme
mount -t configfs configfs /sys/kernel/config 2>/dev/null || true
mkdir -p "$G" 2>/dev/null || exit 0
for D in "$G/strings/0x409" "$G/configs/c.1/strings/0x409" "$G/functions/acm.usb0" "$G/functions/ecm.usb0"; do
	mkdir -p "$D" 2>/dev/null
done
echo 0x1d6b > "$G/idVendor" 2>/dev/null
echo 0x0104 > "$G/idProduct" 2>/dev/null
echo 0x0100 > "$G/bcdDevice" 2>/dev/null
echo 0x0200 > "$G/bcdUSB" 2>/dev/null
echo THYMEDBG01 > "$G/strings/0x409/serialnumber" 2>/dev/null
echo Thyme > "$G/strings/0x409/manufacturer" 2>/dev/null
echo "Ubuntu Desktop (thyme)" > "$G/strings/0x409/product" 2>/dev/null
echo "acm+ecm" > "$G/configs/c.1/strings/0x409/configuration" 2>/dev/null
echo 250 > "$G/configs/c.1/MaxPower" 2>/dev/null
echo "02:1a:11:00:00:01" > "$G/functions/ecm.usb0/dev_addr" 2>/dev/null
echo "02:1a:11:00:00:02" > "$G/functions/ecm.usb0/host_addr" 2>/dev/null
ln -sf "$G/functions/acm.usb0" "$G/configs/c.1/acm.usb0" 2>/dev/null
ln -sf "$G/functions/ecm.usb0" "$G/configs/c.1/ecm.usb0" 2>/dev/null
i=0
while [ "$i" -lt 30 ]; do
	i=$((i + 1))
	U=$(ls /sys/class/udc 2>/dev/null | head -n 1)
	if [ -n "$U" ]; then
		echo "$U" > "$G/UDC" 2>/dev/null
		if [ -n "$(cat "$G/UDC" 2>/dev/null)" ]; then
			echo "thyme-usb-gadget: bound udc=$U" >/dev/kmsg 2>/dev/null || true
			exit 0
		fi
	fi
	sleep 1
done
echo "thyme-usb-gadget: no UDC" >/dev/kmsg 2>/dev/null || true
exit 1
