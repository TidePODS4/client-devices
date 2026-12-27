#!/bin/sh
# Quick install without the OpenWrt SDK: copies the files over SSH.
# Usage: ./scripts/install-to-router.sh root@192.168.1.1
# (the UI is English this way; build the packages for the Russian translation)
set -e

TARGET="${1:?usage: $0 root@<router-ip>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

B="$ROOT/client-devices/files"
L="$ROOT/luci-app-client-devices"

install -D -m 0755 "$B/list-clients"            "$STAGE/usr/bin/list-clients"
install -D -m 0644 "$B/clientdevices.uc"        "$STAGE/usr/share/ucode/clientdevices.uc"
install -D -m 0644 "$B/client-devices.rpcd.uc"  "$STAGE/usr/share/rpcd/ucode/client-devices.uc"
install -D -m 0644 "$B/client-devices.config"   "$STAGE/tmp/client-devices.config"
install -D -m 0644 "$B/client-devices.keep"     "$STAGE/lib/upgrade/keep.d/client-devices"
install -D -m 0755 "$B/update.sh"               "$STAGE/usr/lib/client-devices/update.sh"
install -D -m 0644 "$L/root/usr/share/rpcd/acl.d/luci-app-client-devices.json" "$STAGE/usr/share/rpcd/acl.d/luci-app-client-devices.json"
install -D -m 0644 "$L/root/usr/share/luci/menu.d/luci-app-client-devices.json" "$STAGE/usr/share/luci/menu.d/luci-app-client-devices.json"
install -D -m 0644 "$L/htdocs/luci-static/resources/view/client-devices/overview.js" "$STAGE/www/luci-static/resources/view/client-devices/overview.js"

# version file, so the LuCI page can show the version and check for updates
V=$(sed -n 's/^PKG_VERSION:=//p' "$ROOT/client-devices/Makefile" | head -1)
R=$(sed -n 's/^PKG_RELEASE:=//p' "$ROOT/client-devices/Makefile" | head -1)
install -D -m 0644 /dev/null "$STAGE/usr/lib/client-devices/version"
printf '%s-r%s\n' "${V:-0}" "${R:-0}" > "$STAGE/usr/lib/client-devices/version"

tar -C "$STAGE" -cf - . | ssh "$TARGET" '
	set -e
	tar -C / -xf -
	[ -f /etc/config/client-devices ] || mv /tmp/client-devices.config /etc/config/client-devices
	rm -f /tmp/client-devices.config

	missing=""
	for p in ucode-mod-fs ucode-mod-uci ucode-mod-ubus ucode-mod-rtnl ucode-mod-nl80211 rpcd-mod-ucode; do
		m=${p#ucode-mod-}
		case "$p" in
			rpcd-mod-ucode) [ -e /usr/lib/rpcd/ucode.so ] || missing="$missing $p" ;;
			*) [ -e /usr/lib/ucode/$m.so ] || missing="$missing $p" ;;
		esac
	done
	if [ -n "$missing" ]; then
		echo "Installing missing dependencies:$missing"
		if command -v apk >/dev/null; then apk update && apk add $missing
		else opkg update && opkg install $missing; fi
	fi

	rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null || true
	/etc/init.d/rpcd restart
	echo "Done: open LuCI > Status > Client Devices, or run list-clients"
'
