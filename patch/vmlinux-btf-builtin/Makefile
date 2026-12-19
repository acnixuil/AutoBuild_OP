include $(TOPDIR)/rules.mk
include $(INCLUDE_DIR)/kernel.mk

PKG_NAME:=vmlinux-btf-builtin
PKG_VERSION:=$(LINUX_VERSION)
PKG_RELEASE:=1

PKG_LICENSE:=GPL-2.0-only
PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)-$(PKG_VERSION)

include $(INCLUDE_DIR)/package.mk

KERNEL_RELEASE:=$(strip $(shell cat $(LINUX_DIR)/include/config/kernel.release 2>/dev/null))
KERNEL_RELEASE:=$(if $(KERNEL_RELEASE),$(KERNEL_RELEASE),$(LINUX_VERSION))
PAHOLE:=$(if $(wildcard $(STAGING_DIR_HOST)/bin/pahole),$(STAGING_DIR_HOST)/bin/pahole,pahole)

define Package/vmlinux-btf-builtin
  SECTION:=kernel
  CATEGORY:=Kernel
  TITLE:=Detached kernel BTF for kernels without built-in BTF
  URL:=https://github.com/QiuSimons/vmlinux-btf
  LICENSE:=GPL-2.0-only
  DEPENDS:=
  EXTRA_DEPENDS:=kernel (=$(LINUX_VERSION)~$(LINUX_VERMAGIC)-r$(LINUX_RELEASE))
  PROVIDES:=@vmlinux-btf
  DEFAULT_VARIANT:=1
endef

define Package/vmlinux-btf-builtin/description
 Generates a detached BTF blob from the full-debug kernel vmlinux and installs
 it to /usr/lib/debug/boot/vmlinux, for kernels built with
 CONFIG_DEBUG_INFO_BTF disabled.
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	rm -f $(PKG_BUILD_DIR)/vmlinux
	$(PAHOLE) --btf_encode_detached=$(PKG_BUILD_DIR)/vmlinux $(LINUX_DIR)/vmlinux
	od -An -tx1 -N2 $(PKG_BUILD_DIR)/vmlinux | tr -d ' \n' | grep -qix '9feb'
endef

define Build/Compile
	@echo "vmlinux-btf-builtin: packaging detached BTF"
	@ls -l $(PKG_BUILD_DIR)/vmlinux
endef

define Package/vmlinux-btf-builtin/install
	$(INSTALL_DIR) $(1)/usr/lib/debug/boot
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/vmlinux $(1)/usr/lib/debug/boot/vmlinux
	$(LN) vmlinux $(1)/usr/lib/debug/boot/vmlinux-$(KERNEL_RELEASE)
	$(INSTALL_DIR) $(1)/usr/share/vmlinux-btf
	printf '%s\n' "$(PKG_VERSION)" > $(1)/usr/share/vmlinux-btf/version
endef

$(eval $(call BuildPackage,vmlinux-btf-builtin))
