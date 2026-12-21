# =============================================================================
# luci-app-xxeasymesh —— XxEasyMesh 的 LuCI 界面
#
# 目录名必须叫 luci-app-xxeasymesh：luci.mk 用 $(notdir $(CURDIR)) 当包名，
# 改名会让 configs/*.config 里的 CONFIG_PACKAGE_luci-app-xxeasymesh 对不上。
#
# 内容全部来自上游包 xxeasymesh/openwrt/luci-app-xxeasymesh/，未做改动：
#   root/usr/libexec/rpcd/xxeasymesh          ubus 对象（status/logs/ticket/rollback/restart/join_agent）
#   root/usr/share/luci/menu.d/*.json         菜单：服务 -> XxEasyMesh
#   root/usr/share/rpcd/acl.d/*.json          ACL
#   root/www/cgi-bin/xxeasymesh-proxy         可选 uhttpd REST 反代（proxy_mode=uhttpd_cgi 才启用）
#   htdocs/luci-static/resources/view/...     概览页
# =============================================================================
include $(TOPDIR)/rules.mk

PKG_VERSION:=2.0.3
PKG_RELEASE:=1

PKG_LICENSE:=Proprietary
PKG_MAINTAINER:=qwe-qaq

LUCI_TITLE:=LuCI support for XxEasyMesh
LUCI_DESCRIPTION:=XxEasyMesh 概览页：运行状态、日志、票据登录、重启、配置回滚、一键转 AP 代理
# xxeasymesh 提供 /usr/bin/xxeasymeshd 和 UCI 配置；
# rpcd + jshn 是 root/usr/libexec/rpcd/xxeasymesh 的运行依赖。
# （luci.mk 会自动补 +luci-base，这里不用再写）
LUCI_DEPENDS:=+xxeasymesh +rpcd +jshn
LUCI_PKGARCH:=all

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
