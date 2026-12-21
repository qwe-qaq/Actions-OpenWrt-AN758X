# =============================================================================
# xxeasymesh —— XxEasyMesh 2.0.3 控制器 / 代理守护进程
#
# 上游只发 aarch64 预编译包（xxeasymesh-2.0.3-aarch64.tar.gz），没有源码，
# 所以这个包不交叉编译：src/ 下就是 tar.gz 解出来的内容，只做校验 + 安装。
#
#   src/xxeasymeshd                Go 静态二进制（sha256 见 PKG_HASH）
#   src/xxeasymesh.init            procd 启动脚本   -> /etc/init.d/xxeasymesh
#   src/xxeasymesh.config          默认 UCI 配置    -> /etc/config/xxeasymesh
#   src/xxeasymesh-join-ap.sh      一键转透明 AP    -> /usr/libexec/
#   src/vendors/*.json             EasyMesh 厂商参数 -> /etc/xxeasymesh/vendors/
#
# 升级：解新包覆盖 src/，改 PKG_VERSION + PKG_HASH，重跑一次构建。
# =============================================================================
include $(TOPDIR)/rules.mk

PKG_NAME:=xxeasymesh
PKG_VERSION:=2.0.3
PKG_RELEASE:=1

# xxeasymeshd 的 sha256，与上游包内 sha256sums 的第一行一致。
# 覆盖 src/xxeasymeshd 后必须同步改这里，否则 Build/Prepare 会拦下来。
PKG_HASH:=85713cf863867883085cf222fcf136707b222dcb6dce464b141692f713043787

PKG_LICENSE:=Proprietary
PKG_MAINTAINER:=qwe-qaq

include $(INCLUDE_DIR)/package.mk

define Package/xxeasymesh
  SECTION:=net
  CATEGORY:=Network
  TITLE:=XxEasyMesh controller/agent daemon (prebuilt aarch64)
  DEPENDS:=+nftables +kmod-nft-bridge +ubus +jshn
endef

define Package/xxeasymesh/description
 XxEasyMesh 2.0.3 —— EasyMesh R2 控制器 / 代理，Go 单二进制 + procd。
 上游只提供 aarch64 预编译产物，本包不编译，只安装并校验 sha256。
 Web 管理面默认监听 0.0.0.0:17890（/etc/config/xxeasymesh 里 enabled=1，开机自启）。
endef

define Package/xxeasymesh/conffiles
/etc/config/xxeasymesh
endef

# 预编译二进制只支持 aarch64：交叉编译环境下编不出别的架构，
# 所以在 Prepare 阶段就硬失败，别拖到运行期才发现 exec format error。
define Build/Prepare
	rm -rf $(PKG_BUILD_DIR)
	mkdir -p $(PKG_BUILD_DIR)
	$(CP) ./src/. $(PKG_BUILD_DIR)/
	@test -f $(PKG_BUILD_DIR)/xxeasymeshd || { echo "xxeasymesh: 缺少 src/xxeasymeshd"; exit 1; }
	@case "$(ARCH)" in aarch64) : ;; *) echo "xxeasymesh: 预编译二进制只有 aarch64，当前 ARCH=$(ARCH)"; exit 1 ;; esac
	@echo "$(PKG_HASH)  $(PKG_BUILD_DIR)/xxeasymeshd" | sha256sum -c - || { \
		echo "xxeasymesh: xxeasymeshd sha256 校验失败（覆盖 src/ 后要同步改 PKG_HASH）"; exit 1; }
endef

define Build/Compile
endef

define Package/xxeasymesh/install
	$(INSTALL_DIR) $(1)/usr/bin $(1)/usr/libexec
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/xxeasymeshd $(1)/usr/bin/xxeasymeshd
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/xxeasymesh-join-ap.sh $(1)/usr/libexec/xxeasymesh-join-ap.sh
	$(INSTALL_DIR) $(1)/etc/init.d $(1)/etc/config $(1)/etc/xxeasymesh/vendors
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/xxeasymesh.init $(1)/etc/init.d/xxeasymesh
	$(INSTALL_CONF) $(PKG_BUILD_DIR)/xxeasymesh.config $(1)/etc/config/xxeasymesh
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/vendors/*.json $(1)/etc/xxeasymesh/vendors/
endef

# 镜像构建期 IPKG_INSTROOT 非空，跳过 enable/restart；
# 真正装到设备上（或 sysupgrade 保留配置重装）时才启用开机自启。
define Package/xxeasymesh/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	/etc/init.d/xxeasymesh enable >/dev/null 2>&1
	/etc/init.d/xxeasymesh restart >/dev/null 2>&1
}
exit 0
endef

# 卸载/升级前先停服务：procd 实例不停，rm 掉的二进制会留在内存里继续跑
define Package/xxeasymesh/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	/etc/init.d/xxeasymesh stop >/dev/null 2>&1
	/etc/init.d/xxeasymesh disable >/dev/null 2>&1
}
exit 0
endef

$(eval $(call BuildPackage,xxeasymesh))
