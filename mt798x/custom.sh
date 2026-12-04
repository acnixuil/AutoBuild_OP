#!/bin/bash

# 处理主机名
TARGET_HOSTNAME="OpenWrt"
sed -i "s/\(set system.@system\[-1\].hostname=\).*/\1'${TARGET_HOSTNAME}'/" base-files/files/bin/config_generate
DETECTED_HOSTNAME=$(grep -oP "set system.@system\[-1\].hostname='\K[^']+" base-files/files/bin/config_generate | head -n 1)
echo " 💻 当前编译固件的主机名检测结果: $DETECTED_HOSTNAME "

# 修改ssid
if [ -f mtk/applications/mtwifi-cfg-ucode/files/lib/wifi/mtwifi.uc ]; then
  SSID_FILE=mtk/applications/mtwifi-cfg-ucode/files/lib/wifi/mtwifi.uc
  sed -i -e '/htbsscoex: 1/s/ssid: "[^"]*"/ssid: "FERN-2.4"/' -e '/htbsscoex: 0/s/ssid: "[^"]*"/ssid: "FERN"/' "$SSID_FILE"
else
  SSID_FILE=mtk/applications/mtwifi-cfg/files/mtwifi.sh
  sed -i -e '/htbsscoex="1"/{n; s/ssid=".*"/ssid="FERN-2.4"/}' -e '/htbsscoex="0"/{n; s/ssid=".*"/ssid="FERN"/}' "$SSID_FILE"
fi
echo " 📶 当前写入的 SSID: $(grep -m3 -oE 'ssid[^,;}]*' "$SSID_FILE" | tr '\n' ' ')"

# 设置ttyd免帐号登录
sed -i 's/\/bin\/login/\/bin\/login -f root/' ../feeds/packages/utils/ttyd/files/ttyd.config
sed -i "/option interface/d" ../feeds/packages/utils/ttyd/files/ttyd.config

# 显示增加编译时间
if [ "${REPO_BRANCH#*-}" = "23.05" ]; then
   sed -i "s/DISTRIB_DESCRIPTION=.*/DISTRIB_DESCRIPTION=\"OpenWrt R$(TZ=UTC-8 date +'%y.%-m.%-d') (By @COLDFISH build $(TZ=UTC-8 date '+%Y-%m-%d %H:%M'))\"/g" base-files/files/etc/openwrt_release
   echo -e "\e[96m当前写入的编译时间: $(grep 'DISTRIB_DESCRIPTION' base-files/files/etc/openwrt_release)\e[0m"
else
   sed -i "s/DISTRIB_DESCRIPTION=.*/DISTRIB_DESCRIPTION=\"OpenWrt By @COLDFISH\"/g" base-files/files/etc/openwrt_release
   sed -i "s/OPENWRT_RELEASE=.*/OPENWRT_RELEASE=\"OpenWrt R$(TZ=UTC-8 date +'%y.%-m.%-d') (By @COLDFISH build $(TZ=UTC-8 date '+%Y-%m-%d %H:%M'))\"/g"  base-files/files/usr/lib/os-release
   echo -e "\e[92m当前写入的编译时间: $(grep 'OPENWRT_RELEASE' base-files/files/usr/lib/os-release)\e[0m"
fi

# 把 2.5G 口并入 LAN、原 LAN1 作为 WAN（仅 RG-X60 New）—— 暂时不启用，保留 2.5G 做 WAN
# case "$CONFIG_FILE" in
#   *ruijie-rg-x60-new*) bash "$GITHUB_WORKSPACE/patch/mt798x/wan-lan-swap.sh" ;;
# esac

# 2026-11-12 已把原厂 MAC 写回 product_info，DTS 能直接读到，下面的兜底先停用
# case "$CONFIG_FILE" in
#   *ruijie-rg-x60-new*) bash "$GITHUB_WORKSPACE/patch/mt798x/mac-fix.sh" ;;
# esac
