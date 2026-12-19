#!/bin/sh
# Collect hardware bring-up evidence on the phone. Run as root over SSH.
# Usage: sh device-check.sh [output-dir]
OUT="${1:-/root/thyme-check-$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$OUT"
LOG="$OUT/report.txt"
: > "$LOG"

sec() { printf '\n===== %s =====\n' "$*" | tee -a "$LOG"; }
run() { printf '\n$ %s\n' "$*" | tee -a "$LOG"; timeout 20 sh -c "$*" 2>&1 | tee -a "$LOG"; }

sec "system"
run "uname -a"
run "cat /etc/os-release | head -5"
run "cat /proc/cmdline"
run "cat /proc/device-tree/model 2>/dev/null; echo"
run "ls -l /proc/device-tree/reserved-memory 2>/dev/null"

sec "remoteproc / ADSP / modem boot"
run 'for r in /sys/class/remoteproc/remoteproc*; do echo "$r name=$(cat $r/name 2>/dev/null) state=$(cat $r/state 2>/dev/null)"; done'
run "dmesg | grep -iE 'q6v5_pas|remoteproc|adsp|mhi|sahara|esoc|scm|wwan|sdx55|ipa|qrtr' | tail -80"

sec "modem / SIM / data"
run "ls -l /sys/class/wwan /dev/wwan* /dev/subsys_* 2>&1"
run "/usr/local/bin/modem-up --status 2>&1"
run "mmcli -L 2>&1"
run "mmcli -m 0 2>&1 | head -60"
run "qmicli -d /dev/wwan0qmi0 --dms-get-ids 2>&1 | head -20"
run "ip -br addr"

sec "audio"
run "cat /proc/asound/cards"
run "aplay -l 2>&1"
run "amixer -c 1 contents 2>&1 | head -80"
run "dmesg | grep -iE 'snd|asoc|wcd|cs35|swr|soundwire|macro|q6afe|q6asm|q6routing|lpass|adsp' | tail -80"

sec "GPU / display"
run "ls -l /dev/dri"
run "ls -l /lib/firmware/qcom/a650_* /lib/firmware/qcom/sm8250/umi/a650_zap.mbn 2>&1"
run "DISPLAY=:0 glxinfo -B 2>&1 | head -30"
run "DISPLAY=:0 vulkaninfo --summary 2>&1 | head -30"
run "dmesg | grep -iE 'adreno|gmu|zap|gpu|smmu|msm_dpu' | tail -60"

sec "touch / screen / desktop"
run "DISPLAY=:0 xrandr --current 2>&1"
run "DISPLAY=:0 xinput list 2>&1"
run "libinput list-devices 2>&1 | head -60"
run "pgrep -a Xorg; pgrep -a xfce4-panel; pgrep -a xfwm4; pgrep -a fcitx5; pgrep -a sshd; pgrep -a ModemManager"

sec "network / USB gadget"
run "ip -br addr"
run "ls -l /sys/class/udc /sys/class/net 2>&1"
run 'IF=$(/usr/local/bin/thyme-wifi-iface 2>/dev/null || echo wlan0); iw dev "$IF" link 2>&1'

sec "logs"
for f in /tmp/thyme-boot.log /tmp/sshd.err /tmp/desktop.log /tmp/xorg.log /tmp/ModemManager.log /tmp/dbus.log /tmp/dnsmasq-usb.log /tmp/dnsmasq-usb.err /tmp/thyme-svc.log /tmp/wpa.log /tmp/dhclient.log; do
	sec "LOG $f"
	[ -f "$f" ] && tail -80 "$f" 2>&1 | tee -a "$LOG" || echo "(missing)" | tee -a "$LOG"
done

echo "report saved to $LOG"
