#!/bin/bash

declare -a RESULTS=()          # 收集结果用于 summary
FAILED=0
# 架构：环境变量优先；否则按 编译树 .config → 机型 config → 目标平台映射 → 宿主机 uname 的顺序判断
if [ -z "$ARCH" ]; then
  _cfg=""
  for _c in "$GITHUB_WORKSPACE/openwrt/.config" "${GITHUB_WORKSPACE:+$GITHUB_WORKSPACE/}${CONFIG_FILE:-}" "${CONFIG_FILE:-}"; do
    [ -n "$_c" ] && [ -f "$_c" ] && { _cfg="$_c"; break; }
  done
  _arch_raw=""
  _arch_src=""
  if [ -n "$_cfg" ]; then
    _arch_raw=$(sed -n 's/^CONFIG_ARCH="\([^"]*\)"/\1/p' "$_cfg" | head -n 1)
    [ -n "$_arch_raw" ] && _arch_src="$_cfg 的 CONFIG_ARCH"
  fi
  if [ -z "$_arch_raw" ] && [ -n "$_cfg" ]; then
    _board=$(sed -n 's/^CONFIG_TARGET_BOARD="\([^"]*\)"/\1/p' "$_cfg" | head -n 1)
    if [ -z "$_board" ]; then
      _board=$(sed -n 's/^CONFIG_TARGET_\([A-Za-z0-9]*\)=y$/\1/p' "$_cfg" | head -n 1)
    fi
    case "${_board%%_*}" in
      mediatek|qualcommax|rockchip) _arch_raw="aarch64" ;;
      x86) _arch_raw="x86_64" ;;
      *) _arch_raw="" ;;
    esac
    [ -n "$_arch_raw" ] && _arch_src="$_cfg 的目标平台 ${_board%%_*}"
  fi
  if [ -z "$_arch_raw" ]; then
    _arch_raw=$(uname -m)
    _arch_src="宿主机 uname -m"
    echo "::warning::没从配置里认出目标架构，退回避难宿主机 $_arch_raw"
  fi
  case "$_arch_raw" in
    aarch64|arm64) ARCH="arm64" ;;
    x86_64|amd64) ARCH="amd64" ;;
    armv7*|armv6*|arm) ARCH="armv7" ;;
    i?86) ARCH="386" ;;
    *) ARCH="$_arch_raw" ;;
  esac
fi
[ -n "${_arch_src:-}" ] || _arch_src="环境变量 ARCH"
echo "当前架构为 ${ARCH}/${_arch_raw:-$ARCH}（来源：${_arch_src}）"
ARCH="${ARCH:-unknown}"
PKG_PATCH="$GITHUB_WORKSPACE/openwrt/package"
PATCH_DIR="$GITHUB_WORKSPACE/patch"
GH_AUTH=()
if [ -n "${GH_TOKEN:-}" ]; then GH_AUTH=(-H "Authorization: Bearer $GH_TOKEN"); fi
CONFIG_PATH="${GITHUB_WORKSPACE:+$GITHUB_WORKSPACE/}${CONFIG_FILE:-}"
config_pkg_enabled() {
  [ -f "$CONFIG_PATH" ] && grep -q "^CONFIG_PACKAGE_${1}=y" "$CONFIG_PATH"
}

# ---- 调度器：处理日志、状态、可选/必需 ----
# run_step <名称> <条件检查函数> <执行函数> [required]
run_step() {
  local name="$1" check="$2" exec="$3" required="${4:-optional}"
  echo -e "\n\033[0;32m==== ${name} ====\033[0m"

  cd "$PKG_PATCH" || exit 1

  if ! "$check"; then
    echo "  ⏭  跳过（条件不满足）"
    RESULTS+=("| ${name} | SKIP | - |")
    return 0
  fi

  local t0=$SECONDS
  if "$exec"; then
    local dt=$((SECONDS - t0))
    echo "  ✅ 完成（${dt}s）"
    RESULTS+=("| ${name} | OK | ${dt}s |")
  else
    local dt=$((SECONDS - t0))
    echo "  ❌ 失败（${dt}s）"
    RESULTS+=("| ${name} | **FAIL** | ${dt}s |")
    if [ "$required" = "required" ]; then
      echo "  ⛔ 必需步骤失败，终止"
      summary 
      exit 1 
    fi
    FAILED=$((FAILED + 1))
  fi
}

# ---- 公共辅助函数（供业务函数调用） ----
UI_URL="https://github.com/Zephyruso/zashboard/archive/refs/heads/gh-pages-misans-only.zip"
GEO_IP="https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip-lite.dat"
GEO_SITE="https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geosite.dat"
GEO_MMDB="https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/GeoLite2-ASN.mmdb"

download_ui() {
  local target_dir="$1"
  local tmp_dir
  tmp_dir=$(mktemp -d)
  if curl -sL "$UI_URL" -o "$tmp_dir/ui.zip" && unzip -q "$tmp_dir/ui.zip" -d "$tmp_dir"; then
    rm -rf "$target_dir"/*
    mkdir -p "$target_dir"
    cp -r "$tmp_dir"/*/* "$target_dir"/
    rm -rf "$tmp_dir"
    return 0
  fi
  rm -rf "$tmp_dir"
  return 1
}

check_openclash() { [ -d "./luci-app-openclash" ] && config_pkg_enabled luci-app-openclash; }
handle_openclash() {
  local core_arch
  case "${ARCH}" in
    amd64|x86_64) core_arch="amd64" ;;
    arm64|aarch64) core_arch="arm64" ;;
    armv7*|armv7l) core_arch="armv7" ;;
    386|i?86) core_arch="386" ;;
    *) core_arch="${ARCH}" ;;
  esac

  local core_ver
  local core_api
  core_api=$(curl -fsSL "${GH_AUTH[@]}" "https://api.github.com/repos/MetaCubeX/mihomo/releases/latest" || true)
  core_ver=$(printf '%s' "$core_api" | awk -F '"' '{ if (!got) for (i=1;i<=NF;i++) if ($i=="tag_name") { v=$(i+2); got=1; break } } END { print v }')
  echo "OpenClash 核心：mihomo ${core_ver} (${core_arch})"
  [ -n "$core_ver" ] || return 1

  local core_url="https://github.com/MetaCubeX/mihomo/releases/download/${core_ver}/mihomo-linux-${core_arch}-${core_ver}.gz"

  download_ui "./luci-app-openclash/root/usr/share/openclash/ui/zashboard" || return 1

  cd ./luci-app-openclash/root/etc/openclash/ || return 1
  rm -f GeoSite.dat Country.mmdb

  local tmp_dir
  tmp_dir=$(mktemp -d)
  
  if curl -fsSL "$core_url" -o "$tmp_dir/core.gz" && gzip -dc "$tmp_dir/core.gz" > "$tmp_dir/clash_meta"; then
    local extracted_core
    extracted_core=$(head -c 4 "$tmp_dir/clash_meta" | od -An -tx1 | cut -c2-12)
    
    [ "$extracted_core" = "7f 45 4c 46" ] || { rm -rf "$tmp_dir"; return 1; }
    
    mkdir -p ./core
    mv -f "$tmp_dir/clash_meta" "./core/clash_meta"
    chmod +x "./core/clash_meta"
  else
    rm -rf "$tmp_dir"
    return 1
  fi
  rm -rf "$tmp_dir"
  return 0
}

check_nikki() { [ -d "./nikki" ] && { config_pkg_enabled luci-app-nikki || config_pkg_enabled nikki; }; }
handle_nikki() {
  download_ui "./nikki/luci-app-nikki/root/etc/nikki/run/ui" || return 1
  cd ./nikki/luci-app-nikki/root/etc/nikki/run || return 1
  if [[ "$REPO_URL" != *"VIKINGYFY"* && "$REPO_URL" != *"LiBwrt"* && "$REPO_URL" != *"mt798x"* ]]; then
    curl -sL -o ASN.mmdb "$GEO_MMDB"
    curl -sL -o GeoSite.dat "$GEO_SITE"
    curl -sL -o GeoIP.dat "$GEO_IP"
  fi
  return 0
}

check_momo() { [ -d "./momo" ] && { config_pkg_enabled luci-app-momo || config_pkg_enabled momo; }; }
handle_momo() {
  mkdir -p ./momo/luci-app-momo/root/etc/momo/run
  download_ui "./momo/luci-app-momo/root/etc/momo/run/ui" || return 1
  return 0
}

# 插件只带 LuCI 界面，内核要在 Core 页现装；这里把官方 full bundle 解进包的 root/，
# 编固件时随 ipk 一起落盘（/usr/bin/oxidns、/etc/oxidns/config.yaml、WebUI）
check_oxidns() {
  [ -d "./luci-app-oxidns" ] || return 1
  local cfg="${GITHUB_WORKSPACE:+$GITHUB_WORKSPACE/}${CONFIG_FILE:-}"
  [ -f "$cfg" ] && grep -q '^CONFIG_PACKAGE_luci-app-oxidns=y' "$cfg"
}
handle_oxidns() {
  local target
  case "${ARCH}" in
    amd64|x86_64) target="x86_64-unknown-linux-musl" ;;
    arm64|aarch64) target="aarch64-unknown-linux-musl" ;;
    386|i?86) target="i686-unknown-linux-musl" ;;
    armv7*) target="armv7-unknown-linux-musleabihf" ;;
    arm*) target="arm-unknown-linux-musleabihf" ;;
    *) echo "  ✗ 没有 ${ARCH} 对应的 OxiDNS 发布包"; return 1 ;;
  esac

  local api tag
  api=$(curl -fsSL "${GH_AUTH[@]}" "https://api.github.com/repos/svenshi/oxidns/releases/latest" || true)
  tag=$(printf '%s' "$api" | grep -o '"tag_name": *"[^"]*"' | sed 's/.*: *"//; s/"$//' | head -n 1)
  [ -n "$tag" ] || { echo "  ✗ 取不到 OxiDNS 版本号"; return 1; }
  echo "  OxiDNS 内核：${tag} (${target})"

  local url="https://github.com/svenshi/oxidns/releases/download/${tag}/oxidns-${target}.tar.gz"
  local tmp_dir
  tmp_dir=$(mktemp -d)
  if ! curl -fsSL -o "$tmp_dir/core.tar.gz" "$url" ||
     ! tar -xzf "$tmp_dir/core.tar.gz" -C "$tmp_dir"; then
    rm -rf "$tmp_dir"
    return 1
  fi

  local magic
  magic=$(head -c 4 "$tmp_dir/oxidns" | od -An -tx1 | cut -c2-12)
  [ "$magic" = "7f 45 4c 46" ] || { rm -rf "$tmp_dir"; echo "  ✗ 下载的 oxidns 不是 ELF 二进制"; return 1; }

  mkdir -p ./luci-app-oxidns/root/usr/bin ./luci-app-oxidns/root/etc/oxidns ./luci-app-oxidns/root/usr/share/oxidns
  cp -f "$tmp_dir/oxidns" ./luci-app-oxidns/root/usr/bin/oxidns
  chmod 755 ./luci-app-oxidns/root/usr/bin/oxidns
  if [ -d "$tmp_dir/webui" ]; then
    rm -rf ./luci-app-oxidns/root/usr/share/oxidns/webui
    cp -r "$tmp_dir/webui" ./luci-app-oxidns/root/usr/share/oxidns/webui
  fi
  [ -f "$tmp_dir/config.yaml" ] && cp -f "$tmp_dir/config.yaml" ./luci-app-oxidns/root/etc/oxidns/config.yaml
  # WebUI 用绝对路径，不依赖工作目录里的软链
  sed -i 's#^\( *\)root: "\./webui"#\1root: "/usr/share/oxidns/webui"#' ./luci-app-oxidns/root/etc/oxidns/config.yaml
  rm -rf "$tmp_dir"
  return 0
}

check_singbox() {
  { config_pkg_enabled sing-box || config_pkg_enabled momo; } &&
    { [ "$ARCH" = "arm64" ] || [ "$ARCH" = "amd64" ]; }
}
handle_singbox() {
  [ -f "$PATCH_DIR/sing-box/Makefile" ] || return 1
  rm -rf ../feeds/packages/net/sing-box
  mkdir -p ./sing-box

  local SINGBOX_URL="https://singbox-custom-dl.pages.dev/sing-box-reF1nd-stable-${ARCH}.tar.gz"

  cp -f "$PATCH_DIR/sing-box/Makefile" ./sing-box/Makefile

  sed -i "s#__SINGBOX_URL__#${SINGBOX_URL}#g" ./sing-box/Makefile
  if grep -q "__SINGBOX_URL__" ./sing-box/Makefile; then
    echo "sing-box 下载地址注入失败"
    return 1
  fi

  return 0
}

check_tailscale() { [ -f "../feeds/packages/net/tailscale/Makefile" ]; }

handle_tailscale() {
  local ts_makefile="../feeds/packages/net/tailscale/Makefile"
  [ -f "$PATCH_DIR/tailscale/Makefile" ] || return 1

  local ts_repo="acnixuil/glinet-tailscale-updater"
  local ts_tag="tiny-noupx"
  local ts_base="https://github.com/${ts_repo}/releases/download/${ts_tag}"

  local ts_version
  local ts_txt
  ts_txt=$(curl -fsSL "${ts_base}/version.txt" || true)
  ts_version=$(printf '%s' "$ts_txt" | sed -n '1s/[[:space:]]*$//p')
  
  [ -n "$ts_version" ] || return 1

  local clean_version="${ts_version#v}"

  local target_arch
  case "${ARCH}" in
    "amd64" | "x86_64")
      target_arch="amd64"
      ;;
    "arm64" | "aarch64")
      target_arch="arm64"
      ;;
    *)
      target_arch="${ARCH}"
      ;;
  esac

  local ts_url="${ts_base}/tailscaled-linux-${target_arch}"

  local tmp_dir
  tmp_dir=$(mktemp -d)
  if curl -fsSL -o "${tmp_dir}/tailscaled" "${ts_url}"; then
    head -c 4 "${tmp_dir}/tailscaled" | od -An -tx1 | cut -c2-12 > "${tmp_dir}/magic.txt"

    [ "$(cat "${tmp_dir}/magic.txt")" = "7f 45 4c 46" ] || { rm -rf "${tmp_dir}"; return 1; }
    cp -f "${tmp_dir}/tailscaled" "${PATCH_DIR}/tailscale/" 2>/dev/null || true
    cp -f "${tmp_dir}/tailscale" "${PATCH_DIR}/tailscale/" 2>/dev/null || true
  else
    rm -rf "${tmp_dir}"
    return 1
  fi
  rm -rf "${tmp_dir}"

  cp -f "$PATCH_DIR/tailscale/Makefile" "$ts_makefile"

  sed -i "s/__VERSION__/${clean_version}/g" "$ts_makefile"
  sed -i "s#__URL__#${ts_url}#g" "$ts_makefile"

  return 0
}

check_lucky() { [ -d "./lucky" ]; }

handle_lucky() {
  [ -f "$PATCH_DIR/lucky/Makefile" ] || return 1
  [ -f "$PATCH_DIR/lucky/luckyuci" ] || return 1
  cp -f "$PATCH_DIR/lucky/Makefile" ./lucky/Makefile || return 1
  cp -f "$PATCH_DIR/lucky/luckyuci" ./lucky/files/luckyuci || return 1
  sed -i 's#^DEFAULT_CONFIG_DIR=.*#DEFAULT_CONFIG_DIR=/etc/lucky#' ./lucky/files/lucky.init || return 1
  grep -q 'LUCKY_PRODUCT:=xiaojv' ./lucky/Makefile || return 1
  grep -q "configdir '/etc/lucky'" ./lucky/files/luckyuci || return 1
  grep -q '^DEFAULT_CONFIG_DIR=/etc/lucky$' ./lucky/files/lucky.init || return 1

  # 发布站会归档老版本，所以版本号和校验和每次都现取：最新三版里挑第一个 checksums 齐全的
  local site='https://release.66666.host'
  local page ver sums hash_arm64 hash_x86
  page=$(curl -fsSL "$site/" || true)
  for ver in $(printf '%s' "$page" | grep -oE 'href="\./v[0-9]+\.[0-9]+\.[0-9]+/"' | sed -E 's#^href="\./v##; s#/"$##' | sort -uVr | sed -n '1,3p'); do
    sums=$(curl -fsSL "$site/v$ver/${ver}_xiaojv/checksums.txt" 2>/dev/null | tr -d '\r' || true)
    hash_arm64=$(printf '%s\n' "$sums" | sed -n "s#^\([0-9a-f]\{64\}\)  lucky_${ver}_Linux_arm64_xiaojv\.tar\.gz\$#\1#p")
    hash_x86=$(printf '%s\n' "$sums" | sed -n "s#^\([0-9a-f]\{64\}\)  lucky_${ver}_Linux_x86_64_xiaojv\.tar\.gz\$#\1#p")
    [ -n "$hash_arm64" ] && [ -n "$hash_x86" ] && break
    ver=''
  done
  [ -n "$ver" ] || { echo "  ✗ 发布站上找不到 checksums 齐全的版本"; return 1; }

  sed -i "s#^PKG_VERSION:=.*#PKG_VERSION:=$ver#" ./lucky/Makefile || return 1
  sed -i "s#__LUCKY_HASH_ARM64__#$hash_arm64#; s#__LUCKY_HASH_X86_64__#$hash_x86#" ./lucky/Makefile || return 1
  if grep -q '__LUCKY_' ./lucky/Makefile; then echo "  ✗ Makefile 里还有未替换的占位符"; return 1; fi
  echo "  Lucky 版本 $ver（arm64 与 x86_64 校验和已按发布站写入）"

  return 0
}

check_honk() { [ -d "./honk" ] && { config_pkg_enabled luci-app-honk || config_pkg_enabled honk; }; }
handle_honk() {
  [ -f "$PATCH_DIR/honk/Makefile" ] || return 1
  cp -f "$PATCH_DIR/honk/Makefile" ./honk/Makefile || return 1
  local f target
  for f in files/honk.init files/honk.config files/honk.uci-defaults files/config.dae; do
    [ -f "./honk/$f" ] || { echo "  ✗ 缺少 honk 上游文件：$f"; return 1; }
  done
  case "${ARCH}" in
    arm64|aarch64) target="aarch64-unknown-linux-musl" ;;
    amd64|x86_64) target="x86_64-unknown-linux-musl" ;;
    *) echo "  ✗ honk 预编译包不支持架构 ${ARCH}"; return 1 ;;
  esac

  # 上游还在高频更新，每次编译取最新的正式版本标签（v*），跳过 debug 测试构建
  local api tag sums hash_arm src_arm hash_x86 src_x86
  api=$(curl -fsSL "${GH_AUTH[@]}" "https://api.github.com/repos/daeuniverse/honk/releases?per_page=20" || true)
  for tag in $(printf '%s' "$api" | grep -o '"tag_name": *"[^"]*"' | sed 's/.*: *"//; s/"$//' | grep -E '^v[0-9]' | head -n 3); do
    if ! sums=$(curl -fsSL "https://github.com/daeuniverse/honk/releases/download/${tag}/SHA256SUMS" 2>/dev/null | tr -d '\r'); then
      echo "  ✗ 取不到 honk ${tag} 的 SHA256SUMS"
      return 1
    fi
    read -r hash_arm src_arm <<< "$(printf '%s\n' "$sums" | grep -E '^[0-9a-f]{64}[[:space:]]+.*aarch64-unknown-linux-musl-full\.tar\.gz$' | head -n 1)"
    read -r hash_x86 src_x86 <<< "$(printf '%s\n' "$sums" | grep -E '^[0-9a-f]{64}[[:space:]]+.*x86_64-unknown-linux-musl-full\.tar\.gz$' | head -n 1)"
    [ -n "$hash_arm" ] && [ -n "$hash_x86" ] && break
    tag=''
  done
  if [ -z "$tag" ]; then
    echo "  ✗ 取不到 honk 最新 release 或资产校验和"
    return 1
  fi

  local ver src hash
  case "$target" in
    aarch64*) src="$src_arm"; hash="$hash_arm" ;;
    x86_64*) src="$src_x86"; hash="$hash_x86" ;;
  esac
  ver=$(printf '%s' "$tag" | sed -E 's/^v//; s/-/_/g; s/(_[A-Za-z]+)\./\1/')
  sed -i "s#__HONK_VERSION__#${ver}#g; s#__HONK_TAG__#${tag}#g; s#__HONK_TARGET__#${target}#g; s#__HONK_SOURCE__#${src}#g; s#__HONK_HASH__#${hash}#g" ./honk/Makefile || return 1
  if grep -q '__HONK_' ./honk/Makefile; then
    echo "  ✗ honk Makefile 占位符没替换完"
    return 1
  fi
  echo "  honk 版本 ${tag}（官方预编译 ${target}，${src}）"
  return 0
}

check_vmlinux_btf() { [ -d "./vmlinux-btf-builtin" ] && config_pkg_enabled vmlinux-btf-builtin; }
handle_vmlinux_btf() {
  [ -f "$PATCH_DIR/vmlinux-btf-builtin/Makefile" ] || return 1
  cp -f "$PATCH_DIR/vmlinux-btf-builtin/Makefile" ./vmlinux-btf-builtin/Makefile || return 1
  grep -q 'btf_encode_detached' ./vmlinux-btf-builtin/Makefile
}

# Carbon 自动挑 /www/luci-static/carbon/custom/ 下第一张 logo.*，预置 logo.gif 等同界面里已上传
check_carbon_logo() { [ -d "./luci-theme-carbon" ]; }
handle_carbon_logo() {
  local dir="./luci-theme-carbon/root/www/luci-static/carbon/custom"
  mkdir -p "$dir" && cp -f "$GITHUB_WORKSPACE/images/router_logo.gif" "$dir/logo.gif" &&
    echo "  已预置自定义 logo：$dir/logo.gif"
}

check_nikki_concord() { [ "$ARCH" = "arm64" ] || [ "$ARCH" = "amd64" ]; }
handle_nikki_concord() {
  [ -f "$PATCH_DIR/nikki-concord/Makefile" ] || return 1
  mkdir -p ./luci-app-nikki-concord
  cp -f "$PATCH_DIR/nikki-concord/"* ./luci-app-nikki-concord/
  local api tag ver rel url
  api=$(curl -fsSL "${GH_AUTH[@]}" "https://api.github.com/repos/user-7392/nikki-concord/releases?per_page=10" || true)
  tag=$(printf '%s' "$api" | grep -o '"tag_name": *"[^"]*"' | sed 's/.*"v//; s/"$//' | grep -v lgbm | sed -n '1p')
  if [ -z "$tag" ]; then
    echo "  ✗ 取不到 nikki-concord 的 release 标签"
    return 1
  fi
  ver=${tag%-r*}
  rel=${tag##*-r}
  url="https://github.com/user-7392/nikki-concord/releases/download/v${tag}/luci-app-nikki-concord-${tag}_\$(ARCH_PACKAGES).ipk"
  sed -i "s#__NIKKI_VER__#${ver}#; s#__NIKKI_REL__#${rel}#; s#__NIKKI_URL__#${url}#" ./luci-app-nikki-concord/Makefile
  if grep -q '__NIKKI_' ./luci-app-nikki-concord/Makefile; then
    echo "  ✗ Makefile 占位符没替换完"
    return 1
  fi
  echo "  Nikki Concord：v${tag}（${ver}-r${rel}）"
  return 0
}

# 无论哪个插件依赖 yq，只要编译 yq 就统一用 metacubex/yq 精简分支（只有 YAML/JSON，体积约为上游三分之一）：
# 清掉 feed 里的 yq 包和 package/feeds 下的安装软链，再以本地 package/yq 顶替，避免回退到上游 yq
check_yq() {
  [ -f "$PATCH_DIR/yq/Makefile" ]
}
handle_yq() {
  local d
  while IFS= read -r d; do
    if [ -f "$d/Makefile" ] && grep -q '^PKG_NAME:=yq$' "$d/Makefile"; then
      rm -rf "$d"
    fi
  done < <(find ../feeds -maxdepth 4 -type d -name yq 2>/dev/null)
  find ./feeds -maxdepth 2 -mindepth 2 -name yq -exec rm -rf {} + 2>/dev/null
  rm -rf ./yq
  mkdir -p ./yq
  cp -f "$PATCH_DIR/yq/Makefile" ./yq/Makefile || return 1
  grep -q 'github.com/metacubex/yq' ./yq/Makefile
}

handle_syspatch() {
  cd "$GITHUB_WORKSPACE/openwrt/" || return 1
  local zt_menu="feeds/luci/applications/luci-app-zerotier/root/usr/share/luci/menu.d/luci-app-zerotier.json"
  local upnp_po="feeds/luci/applications/luci-app-upnp/po/zh_Hans/upnp.po"

  [ -f "$zt_menu" ] && sed -i 's/vpn/services/g' "$zt_menu"
  [ -f "$upnp_po" ] && sed -i 's/msgstr "UPnP IGD 和 PCP\/NAT-PMP"/msgstr "UPnP"/' "$upnp_po"

  local nn_dts="target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq6000-nn6000-v2.dts"
  local led_fix="$PATCH_DIR/nn6000v2/led-active-low.dtsi"
  if [ -f "$nn_dts" ] && [ -f "$led_fix" ] && ! grep -q 'NN6000V2_LED_ACTIVE_LOW' "$nn_dts"; then
    { echo; cat "$led_fix"; } >> "$nn_dts"
    echo "  DTS: nn6000v2 RGB 状态灯极性修正已追加"
  fi
  return 0
}

# ---- 通用基础项 ----
CFG_GENERATE="base-files/files/bin/config_generate"
TTYD_CONF="../feeds/packages/utils/ttyd/files/ttyd.config"

# 只改 24.10/25.12 统一的 `lan) ipad=${ipaddr:-...}`；hanwckf 21.02 按板子分 case（如 x60-new 用 192.168.110.1），
# 那棵树由 99-init-settings 首启设置 IP，这里不动。
check_default_ip() {
  [ -n "${SUBNET:-}" ] && [ -f "$CFG_GENERATE" ] &&
    grep -q 'lan) ipad=\${ipaddr:-"192\.168\.' "$CFG_GENERATE"
}
handle_default_ip() {
  sed -i -E 's/192\.168\.[0-9]{1,3}\.1/192.168.'"${SUBNET}"'.1/g' "$CFG_GENERATE"
  grep -oP 'lan\)\s+ipad=\$\{ipaddr:-"\K192\.168\.[0-9]{1,3}\.1(?=")' "$CFG_GENERATE" | head -n 1
}

check_hostname() { [ -f "$CFG_GENERATE" ]; }
handle_hostname() {
  local name="${DEVICE_HOSTNAME:-OpenWrt}"
  sed -i "s/\(set system.@system\[-1\].hostname=\).*/\1'${name}'/" "$CFG_GENERATE"
  local h
  h=$(grep -oP "set system.@system\[-1\].hostname='\K[^']+" "$CFG_GENERATE" | head -n 1)
  echo "  主机名: ${h:-未匹配到}"
}

check_ttyd() { [ -f "$TTYD_CONF" ]; }
handle_ttyd() {
  sed -i 's#/bin/login#/bin/login -f root#' "$TTYD_CONF"
  sed -i "/option interface/d" "$TTYD_CONF"
}

check_branding() { [ -f "base-files/files/etc/openwrt_release" ]; }
handle_branding() {
  local stamp
  stamp=$(TZ=UTC-8 date +'%y.%-m.%-d')
  if [ "${REPO_BRANCH#*-}" = "23.05" ]; then
    sed -i "s/DISTRIB_DESCRIPTION=.*/DISTRIB_DESCRIPTION=\"OpenWrt R${stamp} (By @COLDFISH build $(TZ=UTC-8 date '+%Y-%m-%d %H:%M'))\"/g" base-files/files/etc/openwrt_release
    echo "  当前写入的编译时间: $(grep 'DISTRIB_DESCRIPTION' base-files/files/etc/openwrt_release)"
  else
    sed -i 's/DISTRIB_DESCRIPTION=.*/DISTRIB_DESCRIPTION="OpenWrt By @COLDFISH"/g' base-files/files/etc/openwrt_release
    if [ -f "base-files/files/usr/lib/os-release" ]; then
      sed -i "s/OPENWRT_RELEASE=.*/OPENWRT_RELEASE=\"OpenWrt R${stamp} (By @COLDFISH build $(TZ=UTC-8 date '+%Y-%m-%d %H:%M'))\"/g" base-files/files/usr/lib/os-release
      echo "  当前写入的编译时间: $(grep 'OPENWRT_RELEASE' base-files/files/usr/lib/os-release)"
    fi
  fi
}

summary() {
  [ -n "$GITHUB_STEP_SUMMARY" ] || return 0
  {
    echo "### handlers.sh 处理结果"
    echo "| 步骤 | 状态 | 耗时 |"
    echo "|---|---|---|"
    printf '%s\n' "${RESULTS[@]}"
    [ "$FAILED" -gt 0 ] && echo -e "\n> ⚠️ ${FAILED} 个可选步骤失败，请查看上方日志"
  } >> "$GITHUB_STEP_SUMMARY"
  return 0
}

cd "$PKG_PATCH" || exit 1
run_step "OpenClash"    check_openclash    handle_openclash    required
run_step "Nikki"        check_nikki        handle_nikki        optional
run_step "Nikki Concord" check_nikki_concord handle_nikki_concord required
run_step "yq 精简版"    check_yq           handle_yq           required
run_step "Momo"         check_momo         handle_momo         optional
run_step "OxiDNS 内核"  check_oxidns       handle_oxidns       required
run_step "Lucky 核心"   check_lucky        handle_lucky        required
run_step "sing-box"     check_singbox      handle_singbox      required
run_step "honk 预编译包" check_honk        handle_honk         required
run_step "外部 BTF"     check_vmlinux_btf handle_vmlinux_btf required
run_step "Tailscale"    check_tailscale    handle_tailscale    required
run_step "Carbon logo"  check_carbon_logo  handle_carbon_logo  optional
run_step "默认 IP"      check_default_ip   handle_default_ip   optional
run_step "主机名"       check_hostname     handle_hostname     optional
run_step "ttyd 免登录"  check_ttyd         handle_ttyd         optional
run_step "版本信息"     check_branding     handle_branding     optional
run_step "系统修补"     true               handle_syspatch     required

summary
[ "$FAILED" -gt 0 ] && echo "> 有可选步骤失败，但不阻断编译" 
exit 0