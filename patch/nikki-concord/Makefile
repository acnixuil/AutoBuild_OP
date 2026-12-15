include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-nikki-concord
PKG_VERSION:=__NIKKI_VER__
PKG_RELEASE:=__NIKKI_REL__
PKG_LICENSE:=GPL-3.0-or-later
PKG_MAINTAINER:=user-7392

RSTRIP:=:

include $(INCLUDE_DIR)/package.mk

NIKKIC_URL:=__NIKKI_URL__

define Package/luci-app-nikki-concord
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=Nikki Concord（Concord 内核 + LuCI + Zashboard）
  URL:=https://github.com/user-7392/nikki-concord
  DEPENDS:=+luci-base +rpcd-mod-ucode +ucode-mod-uci +ca-bundle +curl +yq +busybox +ip-full +jsonfilter +firewall4 +nftables-json +kmod-inet-diag +kmod-nft-socket +kmod-nft-tproxy +kmod-tun +kmod-dummy
endef

define Package/luci-app-nikki-concord/description
  从 OpenWrt Nikki 移植的低内存透明代理，内置 Rust 编写的 Concord 内核与 Zashboard 面板。
  本包取上游 release 的预编译 ipk（按 ARCH_PACKAGES 选架构），解出 data.tar.gz 原样安装。
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
	echo "下载 Nikki Concord：$(NIKKIC_URL)"
	curl -fL -o $(PKG_BUILD_DIR)/nikkic.ipk "$(NIKKIC_URL)"
	mkdir -p $(PKG_BUILD_DIR)/root
	gzip -dc $(PKG_BUILD_DIR)/nikkic.ipk | $(HOST_TAR) -C $(PKG_BUILD_DIR) -xf -
	gzip -dc $(PKG_BUILD_DIR)/data.tar.gz | $(HOST_TAR) -C $(PKG_BUILD_DIR)/root -xf -
	rm -f $(PKG_BUILD_DIR)/nikkic.ipk $(PKG_BUILD_DIR)/data.tar.gz $(PKG_BUILD_DIR)/control.tar.gz $(PKG_BUILD_DIR)/debian-binary
	sh $(CURDIR)/prep-core.sh $(PKG_BUILD_DIR)/root/usr/libexec/nikkic
	sh $(CURDIR)/prep-ui.sh $(PKG_BUILD_DIR)/root
endef

define Package/luci-app-nikki-concord/install
	$(INSTALL_DIR) $(1)
	$(CP) -a $(PKG_BUILD_DIR)/root/. $(1)/
endef

$(eval $(call BuildPackage,luci-app-nikki-concord))
