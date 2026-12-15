include $(TOPDIR)/rules.mk

PKG_NAME:=yq
PKG_VERSION:=4.55.1
PKG_RELEASE:=1

PKG_SOURCE:=yq-$(PKG_VERSION)-meta.tar.gz
PKG_SOURCE_URL:=https://codeload.github.com/metacubex/yq/tar.gz/15828c78238cc78319fa1ca49f3a405f898426de?
PKG_HASH:=d5650cc6d9ae9b696d576c3690ba040bb383e73b137ffda25410cb53548ce4f4
# 源码包根目录是 yq-<commit>，与 PKG_BUILD_DIR 名不一致，解包时去掉这一层
PKG_UNPACK=gzip -dc $(DL_DIR)/$(PKG_SOURCE) | tar -C $(PKG_BUILD_DIR) --strip-components=1 -xf -

PKG_MAINTAINER:=MetaCubeX
PKG_LICENSE:=MIT
PKG_LICENSE_FILES:=LICENSE

PKG_BUILD_DEPENDS:=golang/host
PKG_BUILD_PARALLEL:=1
PKG_BUILD_FLAGS:=no-mips16

GO_PKG:=github.com/metacubex/yq
# 仓库根目录自带 examples/library 这个 main 包，默认 /... 会把它也编成 /usr/bin/library
GO_PKG_BUILD_PKG:=$(GO_PKG)
GO_PKG_LDFLAGS_X:=$(GO_PKG)/cmd.Version=v$(PKG_VERSION)

include $(INCLUDE_DIR)/package.mk
include $(TOPDIR)/feeds/packages/lang/golang/golang-package.mk

define Package/yq
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Portable command-line YAML processor (MetaCubeX fork)
  URL:=https://github.com/metacubex/yq
  DEPENDS:=$(GO_ARCH_DEPENDS)
endef

define Package/yq/description
  MetaCubeX yq 精简分支（meta-v4.55.1）：去掉 XML/CSV/TOML/INI/properties/kyaml 与 split-file，
  只保留 YAML/JSON，依赖更少、体积约为上游三分之一。
endef

$(eval $(call GoBinPackage,yq))
$(eval $(call BuildPackage,yq))
