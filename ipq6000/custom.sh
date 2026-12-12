#!/bin/bash

# 修改ssid
sed -i "s/ssid='.*'/ssid='99Pass1'/g" network/config/wifi-scripts/files/lib/wifi/mac80211.uc
# sed -i "s/disabled='.*'/disabled='1'/g" network/config/wifi-scripts/files/lib/wifi/mac80211.uc
sed -i "s/key='.*'/key='qwer1234'/g" network/config/wifi-scripts/files/lib/wifi/mac80211.uc
