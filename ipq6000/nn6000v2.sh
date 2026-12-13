#!/bin/bash

# 通用 ipq6000 定制（SSID 等）
bash "$(dirname "$0")/custom.sh"

# 仅 nn6000v2：首启写入蓝色常亮状态灯（DTS 已修正为 ACTIVE_LOW，亮度 1 即点亮）
dst="${OPENWRT_PATH:-$GITHUB_WORKSPACE/openwrt}/files/etc/uci-defaults/98-nn6000v2-led"
mkdir -p "$(dirname "$dst")"
cat > "$dst" <<'EOF'
uci -q delete system.led_red
uci -q delete system.led_green
uci -q delete system.led_blue
uci set system.led_blue=led
uci set system.led_blue.name='状态灯蓝色'
uci set system.led_blue.sysfs='blue:status'
uci set system.led_blue.trigger='none'
uci set system.led_blue.default='1'
uci set system.led_red=led
uci set system.led_red.name='状态灯红色'
uci set system.led_red.sysfs='red:status'
uci set system.led_red.trigger='none'
uci set system.led_red.default='0'
uci set system.led_green=led
uci set system.led_green.name='状态灯绿色'
uci set system.led_green.sysfs='green:status'
uci set system.led_green.trigger='none'
uci set system.led_green.default='0'
uci commit system
exit 0
EOF
