#!/bin/bash

# 默认主题：25.x 且编了 footstrap 用它；版本够但没编的一律 bootstrap，避免 argon/carbon 抢默认
REL=$(sed -n "s/^DISTRIB_RELEASE='\\([0-9]*\\)\..*/\1/p" /etc/openwrt_release)
if [ "${REL:-0}" -ge 25 ] && [ -d /www/luci-static/footstrap ]; then
    uci set luci.main.mediaurlbase='/luci-static/footstrap'
else
    uci set luci.main.mediaurlbase='/luci-static/bootstrap'
fi
uci commit luci

# nikki
uci set nikki.config.start_delay='2'
uci set nikki.config.scheduled_restart='1'
uci set nikki.proxy.bypass_china_mainland_ip='1'
uci set nikki.proxy.bypass_china_mainland_ip6='1'
# uci set nikki.proxy.ipv6_proxy='0'
uci set nikki.proxy.proxy_tcp_dport='21 22 80 110 143 194 443 465 853 993 995 8080 8443'
uci set nikki.proxy.proxy_udp_dport='123 443 8443'
uci set nikki.mixin.dns_mode='redir-host'
uci set nikki.mixin.tun_stack='mips'
uci set nikki.mixin.ui_url='https://github.com/Zephyruso/zashboard/archive/refs/heads/gh-pages-misans-only.zip'
uci -q delete nikki.mixin.api_tls_listen
uci commit nikki

# momo
# uci set momo.proxy.bypass_china_mainland_ip='1'
uci set momo.proxy.proxy_tcp_dport='21 22 80 110 143 194 443 465 853 993 995 8080 8443'
uci set momo.proxy.proxy_udp_dport='123 443 8443'
uci commit momo

if [ -d /www/luci-static/footstrap ]; then
    uci set footstrap.settings.palette='forum'
    uci set footstrap.settings.darkmode='dark'
    uci commit footstrap
fi

uci delete dropbear.main.DirectInterface
uci delete dropbear.main.Interface
uci commit dropbear
service dropbear restart

# uci set dhcp.@dnsmasq[0].cachesize='8000'
# uci set dhcp.@dnsmasq[0].min_cache_ttl='600'
# uci set dhcp.@dnsmasq[0].max_cache_ttl='86400'
# uci commit dhcp

uci set attendedsysupgrade.client.login_check_for_upgrades='0'
uci commit attendedsysupgrade

grep -q "/etc/lucky/" /etc/sysupgrade.conf || echo "/etc/lucky/" >> /etc/sysupgrade.conf

# nn6000v2 单颗 RGB 状态灯：默认蓝色常亮，红/绿关闭（DTS 已修正为 ACTIVE_LOW，亮度 1 即点亮）
if [ "$(cat /tmp/sysinfo/board_name 2>/dev/null)" = "link,nn6000-v2" ]; then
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
fi

exit 0
