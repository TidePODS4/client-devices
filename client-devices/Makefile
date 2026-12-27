# SPDX-License-Identifier: MIT

include $(TOPDIR)/rules.mk

PKG_NAME:=client-devices
PKG_VERSION:=1.2.2
PKG_RELEASE:=1

PKG_LICENSE:=MIT
PKG_MAINTAINER:=

include $(INCLUDE_DIR)/package.mk

define Package/client-devices
  SECTION:=net
  CATEGORY:=Network
  TITLE:=List all client devices (wired, Wi-Fi, DHCP or static)
  DEPENDS:=+ucode +ucode-mod-fs +ucode-mod-uci +ucode-mod-ubus \
	+ucode-mod-rtnl +ucode-mod-nl80211 +rpcd +rpcd-mod-ucode
  PKGARCH:=all
endef

define Package/client-devices/description
  Collects every device the router knows about from the neighbour
  tables (IPv4 + IPv6), the bridge forwarding database, Wi-Fi station
  lists, dnsmasq/odhcpd leases, static leases and /etc/ethers, and
  merges them into one list per MAC address.

  Provides the "list-clients" command and the "client-devices" ubus
  object used by luci-app-client-devices.
endef

define Package/client-devices/conffiles
/etc/config/client-devices
endef

define Build/Compile
endef

define Package/client-devices/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/list-clients $(1)/usr/bin/list-clients
	$(INSTALL_DIR) $(1)/usr/share/ucode
	$(INSTALL_DATA) ./files/clientdevices.uc $(1)/usr/share/ucode/clientdevices.uc
	$(INSTALL_DIR) $(1)/usr/share/rpcd/ucode
	$(INSTALL_DATA) ./files/client-devices.rpcd.uc $(1)/usr/share/rpcd/ucode/client-devices.uc
	$(INSTALL_DIR) $(1)/usr/lib/client-devices
	$(INSTALL_BIN) ./files/update.sh $(1)/usr/lib/client-devices/update.sh
	echo "$(PKG_VERSION)-r$(PKG_RELEASE)" > $(1)/usr/lib/client-devices/version
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/client-devices.config $(1)/etc/config/client-devices
	$(INSTALL_DIR) $(1)/lib/upgrade/keep.d
	$(INSTALL_DATA) ./files/client-devices.keep $(1)/lib/upgrade/keep.d/client-devices
endef

define Package/client-devices/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || /etc/init.d/rpcd restart
exit 0
endef

define Package/client-devices/postrm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || /etc/init.d/rpcd restart
exit 0
endef

$(eval $(call BuildPackage,client-devices))
