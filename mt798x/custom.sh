#!/bin/bash

# 修改ssid
if [ -f mtk/applications/mtwifi-cfg-ucode/files/lib/wifi/mtwifi.uc ]; then
  SSID_FILE=mtk/applications/mtwifi-cfg-ucode/files/lib/wifi/mtwifi.uc
  sed -i -e '/htbsscoex: 1/s/ssid: "[^"]*"/ssid: "FERN-2.4"/' -e '/htbsscoex: 0/s/ssid: "[^"]*"/ssid: "FERN"/' "$SSID_FILE"
else
  SSID_FILE=mtk/applications/mtwifi-cfg/files/mtwifi.sh
  sed -i -e '/htbsscoex="1"/{n; s/ssid=".*"/ssid="FERN-2.4"/}' -e '/htbsscoex="0"/{n; s/ssid=".*"/ssid="FERN"/}' "$SSID_FILE"
fi
echo " 📶 当前写入的 SSID: $(grep -m3 -oE 'ssid[^,;}]*' "$SSID_FILE" | tr '\n' ' ')"

# 把 2.5G 口并入 LAN、原 LAN1 作为 WAN（仅 RG-X60 New）—— 暂时不启用，保留 2.5G 做 WAN
# case "$CONFIG_FILE" in
#   *ruijie-rg-x60-new*) bash "$GITHUB_WORKSPACE/patch/mt798x/wan-lan-swap.sh" ;;
# esac
