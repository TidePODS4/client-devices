# client-devices — OpenWrt clients in LuCI and on the command line

**English** · [Русский](README.ru.md)

See wired and Wi-Fi clients on your OpenWrt router in one place, whether they use DHCP or static addresses.
Open **Status → Client Devices** in LuCI or run `list-clients` in a terminal.

This project grew out of the script [SimplyProgrammer/OpenWrt-list-client-devices](https://github.com/SimplyProgrammer/OpenWrt-list-client-devices).

![Client Devices in LuCI](docs/screenshot.png)

---

## Contents

1. [Features](#features)
2. [Requirements](#requirements)
3. [Installation](#installation)
   - [One-command installation](#one-command-installation)
   - [A. Install packages from GitHub Releases](#a-install-packages-from-github-releases)
   - [B. Build with GitHub Actions in your fork](#b-build-with-github-actions-in-your-fork)
   - [C. Build locally with the OpenWrt SDK](#c-build-locally-with-the-openwrt-sdk)
   - [D. Copy files over SSH without building packages](#d-copy-files-over-ssh-without-building-packages)
4. [Usage](#usage)
5. [Configuration](#configuration)
6. [Updates and removal](#updates-and-removal)
7. [Troubleshooting](#troubleshooting)
8. [Publishing a release](#publishing-a-release)
9. [How it works](#how-it-works)

---

## Features

- **One row per MAC address.** See all IPv4 and IPv6 addresses for a device together.
- **Device status.** Distinguish online, idle, and unreachable clients from offline devices known through a lease or static entry.
- **Connection details.** See the physical port for wired clients (`lan1` through `lan4` on DSA routers). For Wi-Fi clients, see the SSID, band, signal strength in dBm, link rates, connection time, and traffic counters.
- **Address assignment.** Check the remaining DHCP lease time, static leases, and entries in `/etc/ethers`.
- **Data sources.** The router combines IPv4 and IPv6 neighbor tables, the bridge forwarding database (FDB), Wi-Fi stations (nl80211/hostapd), dnsmasq and odhcpd leases (including DHCPv6), `/etc/config/dhcp`, and `/etc/ethers`.
- **Vendor lookup.** Only the first three octets of a MAC address leave the router. Results are cached. The router identifies private MAC addresses locally without sending a lookup request.
- **Custom names.** Give a device a name such as “Living room TV” and store it on the router in UCI.
- **LuCI interface.** Use summary cards, search, filters, sorting, and automatic refresh. The table switches to cards on small screens. A Russian translation is available.

<img src="docs/screenshot-mobile.png" width="300" alt="Client Devices on a phone">

## Requirements

- **OpenWrt 25.12** (`.apk` packages, `apk`) or **OpenWrt 24.10** (`.ipk` packages, `opkg`). Releases include packages for both versions.
- LuCI for the web interface.
- Dependencies: `ucode`, `ucode-mod-fs`, `ucode-mod-uci`, `ucode-mod-ubus`, `ucode-mod-rtnl`, `ucode-mod-nl80211`, `rpcd`, `rpcd-mod-ucode`, and `luci-base`. The package manager installs these automatically.

The packages are architecture-independent (`noarch`). Choose the format for your OpenWrt version, not your router’s CPU.

---

## Installation

### One-command installation

Connect to the router over SSH as root and run the following command. The installer detects `apk` or `opkg` and installs the packages from the [latest release](https://github.com/TidePODS4/client-devices/releases).

```sh
wget -qO- https://raw.githubusercontent.com/TidePODS4/client-devices/main/install.sh | sh
```

Before you install:

- The router needs HTTPS access to `raw.githubusercontent.com`, `api.github.com`, and GitHub release downloads. If needed, install `ca-bundle` with `apk add ca-bundle` or `opkg install ca-bundle`.
- If the router cannot fetch the script, download `install.sh` on your computer. Run `scp -O install.sh root@192.168.1.1:/tmp/`, then `ssh root@192.168.1.1 'sh /tmp/install.sh'`. If the router cannot reach GitHub at all, use [method A](#a-install-packages-from-github-releases).
- To install a specific version, run `sh install.sh v1.1.0` or replace `sh` in the pipeline above with `sh -s -- v1.1.0`.
- Installer language: Russian by default, English when `LANG`/`LC_ALL` is English. Force it with `--lang=ru` / `--lang=en`, e.g. `wget -qO- https://raw.githubusercontent.com/TidePODS4/client-devices/main/install.sh | sh -s -- --lang=en`.
- The Russian translation package is optional: pass `--no-i18n` to skip it, or answer the prompt when running `sh install.sh` on a terminal.
- To remove the packages, configuration, and vendor cache, run `sh install.sh --uninstall`.
- Starting with v1.2.0, the installer and updater require `SHA256SUMS.txt`. They stop if the file is missing or a package fails verification. For older releases without checksums, they issue a warning and continue. Checksums from the same release verify file integrity but do not replace a digital signature.
- Both `client-devices` and `luci-app-client-devices` must be present in the release. The Russian translation is optional.

If you prefer to install manually, choose one of the methods below.

### A. Install packages from GitHub Releases

Check your OpenWrt version under **Status → Overview** in LuCI or run `cat /etc/openwrt_release`.

**Which packages do I need?**

| Package | Purpose | Required for |
|---|---|---|
| `client-devices` | Data collection, `list-clients`, and the ubus object | All installations |
| `luci-app-client-devices` | LuCI page | Web interface |
| `luci-i18n-client-devices-ru` | Russian translation | Russian web interface |

Install the packages **in one command** so the package manager can resolve the local `client-devices` dependency. It downloads the remaining dependencies from the OpenWrt repositories. The examples below include the Russian translation. If you skip it, omit its filename from the install command.

#### OpenWrt 25.12 (`.apk`)

1. Download the `.apk` files from the [latest release](https://github.com/TidePODS4/client-devices/releases).
2. Copy them to the router. The `-O` flag uses the legacy SCP protocol because OpenWrt typically has no SFTP server.
   ```sh
   scp -O *client-devices*.apk root@192.168.1.1:/tmp/
   ```
3. Connect to the router and install the packages:
   ```sh
   ssh root@192.168.1.1
   apk update
   apk add --allow-untrusted /tmp/client-devices-*.apk /tmp/luci-app-client-devices-*.apk /tmp/luci-i18n-client-devices-ru-*.apk
   ```
   Use `--allow-untrusted` because the SDK signs these packages with its own key, not an official OpenWrt key.

#### OpenWrt 24.10 (`.ipk`)

1. Download the `.ipk` files from the [latest release](https://github.com/TidePODS4/client-devices/releases).
2. Copy them to the router:
   ```sh
   scp -O *client-devices*.ipk root@192.168.1.1:/tmp/
   ```
3. Connect to the router and install the packages:
   ```sh
   ssh root@192.168.1.1
   opkg update
   opkg install /tmp/client-devices_*.ipk /tmp/luci-app-client-devices_*.ipk /tmp/luci-i18n-client-devices-ru_*.ipk
   ```

Reload LuCI (Ctrl+F5) and open **Status → Client Devices**.

> If no release is available, open [Actions](https://github.com/TidePODS4/client-devices/actions) and select the most recent successful **Build packages** run.
> Under **Artifacts**, download `client-devices-apk-openwrt-25.12` or `client-devices-ipk-openwrt-24.10`.
> Sign in to GitHub to download the archive, then extract the packages before installing them.

### B. Build with GitHub Actions in your fork

1. Click **Fork** at the top of the repository page.
2. In your fork, open **Actions** and enable workflows if prompted.
3. Select **Build packages → Run workflow**.
4. Once the build finishes (typically 5–15 minutes), download `client-devices-apk-openwrt-25.12` or `client-devices-ipk-openwrt-24.10`. Follow [method A](#a-install-packages-from-github-releases) to install the packages.

### C. Build locally with the OpenWrt SDK

Use Linux or WSL2 on Windows.

1. Install the build dependencies (Ubuntu/Debian):
   ```sh
   sudo apt update
   sudo apt install build-essential clang flex bison g++ gawk gettext git \
     libncurses-dev libssl-dev python3-setuptools rsync swig unzip zlib1g-dev file wget zstd
   ```
2. Open the [OpenWrt release directory](https://downloads.openwrt.org/releases/), select a 25.12.x release, and go to `targets/x86/64/`. Download `openwrt-sdk-*.tar.zst`.
   The SDK target does not need to match your router because these packages are architecture-independent.
   ```sh
   tar --zstd -xf openwrt-sdk-*.tar.zst
   cd openwrt-sdk-*/
   ```
3. Add this repository as a feed and build both packages:
   ```sh
   git clone https://github.com/TidePODS4/client-devices.git ../client-devices
   echo "src-link clientdevices $(realpath ../client-devices)" >> feeds.conf.default
   ./scripts/feeds update -a
   ./scripts/feeds install client-devices luci-app-client-devices
   make defconfig
   make package/client-devices/compile package/luci-app-client-devices/compile V=s
   ```
4. Locate the built packages:
   ```sh
   find bin/packages -name '*client-devices*.apk' -o -name '*client-devices*.ipk'
   ```
   If `luci-i18n-client-devices-ru` is missing, run `make menuconfig`, select it under **LuCI**, and rebuild `luci-app-client-devices`.
5. Install the packages using [method A](#a-install-packages-from-github-releases).

> **OpenWrt 24.10:** Follow the same steps with the SDK from `releases/24.10.x/targets/x86/64/`.
> Extract the `openwrt-sdk-*.tar.zst` or `.tar.xz` archive with `tar -xf`. The build produces `.ipk` files.

### D. Copy files over SSH without building packages

For a quick test on either 24.10 or 25.12, run the following commands on your computer. The interface will be in English because translations are compiled during the package build.

```sh
git clone https://github.com/TidePODS4/client-devices.git
cd client-devices
./scripts/install-to-router.sh root@192.168.1.1
```

The script copies the files, installs any missing ucode modules, and restarts rpcd.

---

## Usage

### In LuCI

Open **Status → Client Devices**.

- **Summary cards:** Click a card to show connected, online, Wi-Fi, wired, offline, or unreachable devices.
- **Search:** Enter a name, IP address, MAC address (with or without colons), vendor, SSID, or port. If you enter several words, each must match.
- **Filters:** Narrow the list by status, connection type, network (`lan`, `guest`, `iot`, `wan`, etc.), SSID, or band. Select **IPv6** to display IPv6 addresses.
- **Wi-Fi:** Select a network name, a band (2.4 or 5 GHz), or both. If two bands share an SSID, select that SSID and **5 GHz** to see only its 5 GHz clients. Choose **All Wi-Fi networks** and **All bands** to clear both filters.
- **Sorting:** Click a column heading to sort. Click again to reverse the order.
- **Auto refresh:** Turn it off or refresh every 5, 10, 30, or 60 seconds.
- **Device details:** Click a row to see the full record and assign a friendly name. Click ✎ to edit the name directly.
- **Version:** The installed package version appears next to the page title (for example, `v1.2.0`).
- **Check for updates:** Click this button in the filter bar to compare the installed version with the latest GitHub release. If an update is available, you can install it in the background. The page shows progress as it downloads, installs, and reloads. The router needs access to `api.github.com` and `github.com`.

Your browser remembers the selected filters.

### In a terminal

```sh
list-clients              # IP, MAC, vendor, name, interface/SSID, connection, address method, status
list-clients -a           # Include offline devices and unresolved neighbors
list-clients -s online    # Filter by status: online | idle | failed | offline
list-clients -i guest     # Show only devices on the guest network
list-clients -6           # Include IPv6 addresses
list-clients -n           # Skip online vendor lookups
list-clients -j           # Output JSON for scripts
list-clients -h           # Show help
```

### Using ubus from scripts and applications

```sh
ubus call client-devices list
ubus call client-devices set_alias '{"mac":"aa:bb:cc:dd:ee:ff","name":"TV"}'
ubus call client-devices set_alias '{"mac":"aa:bb:cc:dd:ee:ff","name":""}'    # Remove the alias
ubus call client-devices lookup_vendors '{"macs":["aa:bb:cc:dd:ee:ff"]}'      # Look up vendors in the background
ubus call client-devices version                                              # Show the installed version
ubus call client-devices check_update                                         # Start an update check
ubus call client-devices update_status                                        # Read progress or results
ubus call client-devices apply_update                                         # Install the update in the background
```

---

## Configuration

Edit `/etc/config/client-devices`:

```
config settings 'settings'
	option vendor_lookup '1'                        # Set to 0 to disable online vendor lookups
	option vendor_cache '/etc/client-devices/vendors.db'
	option api_key ''                               # Optional maclookup.app key for higher rate limits

config alias
	option mac 'aa:bb:cc:dd:ee:ff'
	option name 'Living room TV'
```

To disable online lookups from the command line:

```sh
uci set client-devices.settings.vendor_lookup='0'
uci commit client-devices
```

**Vendor lookup.** For an unknown vendor, the router sends only the first three octets of the MAC address (the OUI) to `api.maclookup.app`. It stores results in `/etc/client-devices/vendors.db`, which survives `sysupgrade`. For offline use, add entries in the form `AA:BB:CC=Vendor`. The router also reads `/etc/mac-vendors.db` from the original script.

---

## Updates and removal

Click **Check for updates** in LuCI and accept the update, or run `ubus call client-devices apply_update`. The router downloads the new release from GitHub and installs it.

To update manually, copy the new packages to `/tmp` and run the command for your OpenWrt version:

```sh
# 25.12
apk add --allow-untrusted /tmp/client-devices-*.apk /tmp/luci-app-client-devices-*.apk /tmp/luci-i18n-client-devices-ru-*.apk
# 24.10
opkg install /tmp/client-devices_*.ipk /tmp/luci-app-client-devices_*.ipk /tmp/luci-i18n-client-devices-ru_*.ipk
```

To remove the packages, run the command for your version. Omit the translation package if you did not install it.

```sh
apk del luci-i18n-client-devices-ru luci-app-client-devices client-devices    # 25.12
opkg remove luci-i18n-client-devices-ru luci-app-client-devices client-devices # 24.10
```

Manual removal may leave `/etc/config/client-devices` and the vendor cache on the router. Delete them if you no longer need them. To remove both the packages and their data, use `sh install.sh --uninstall`.

---

## Troubleshooting

**The menu entry is missing.** Clear the LuCI cache, restart rpcd, and sign in again:

```sh
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart
```

**The device list fails to load or you see “Object not found”.** Check whether rpcd loaded the plugin:

```sh
/etc/init.d/rpcd restart
ubus list client-devices          # Expected output: client-devices
ubus call client-devices list     # Should return JSON
```

If `ubus call` fails, run `list-clients -j` to see the full ucode error.

**Wi-Fi signal or link rates are missing.** Install `ucode-mod-nl80211` with `apk add ucode-mod-nl80211` or `opkg install ucode-mod-nl80211`.

**Vendor names are missing.** Check that the router has HTTPS access and that `uclient-fetch` and `ca-bundle` are installed. Test the lookup with:

```sh
uclient-fetch -q -O - https://api.maclookup.app/v2/macs/F0F61C
```

The free API limits the number of requests. More vendor names may appear on subsequent refreshes.

**`apk add` reports a signature error.** If you trust the release, use `--allow-untrusted` as shown in [method A](#a-install-packages-from-github-releases).

**`opkg` reports “cannot find dependency client-devices”.** Install all the `.ipk` files in a single command as shown in [method A](#a-install-packages-from-github-releases).

---

## Publishing a release

1. Increment `PKG_VERSION` or `PKG_RELEASE` in both `client-devices/Makefile` and `luci-app-client-devices/Makefile`.
2. Commit and tag the release. Replace `1.1.1` with your version:
   ```sh
   git commit -am "Release 1.1.1"
   git tag -a v1.1.1 -m "client-devices 1.1.1"
   git push && git push origin v1.1.1
   ```
3. The **Build packages** workflow builds `.apk` packages for 25.12 and `.ipk` packages for 24.10, then publishes them with `SHA256SUMS.txt` in a GitHub release.

The SDK versions are pinned in `.github/workflows/build.yml` (`x86_64-25.12.7` and `x86_64-24.10.8`). See the [OpenWrt SDK tags](https://hub.docker.com/r/openwrt/sdk/tags) to select a newer patch release. These architecture-independent packages do not require a new SDK for every patch release.

Pushes to `main` and pull requests also trigger builds. Download the packages from **Artifacts** on the workflow run page.

---

## How it works

```
install.sh                           One-command installer for the router
client-devices/                      Backend package
  Makefile
  files/clientdevices.uc             → /usr/share/ucode/clientdevices.uc        Data collection
  files/client-devices.rpcd.uc       → /usr/share/rpcd/ucode/client-devices.uc  client-devices ubus object
  files/list-clients                 → /usr/bin/list-clients                    CLI
  files/update.sh                    → /usr/lib/client-devices/update.sh        Update checks and installation
  files/client-devices.config        → /etc/config/client-devices
  (generated at install time)        → /usr/lib/client-devices/version          Installed version
luci-app-client-devices/             LuCI package
  htdocs/.../view/client-devices/overview.js
  root/usr/share/luci/menu.d/…       Menu entry
  root/usr/share/rpcd/acl.d/…        Access controls
  po/ru/client-devices.po            Russian translation
scripts/install-to-router.sh         SSH installation without a package build
.github/workflows/build.yml          Package builds and GitHub releases
```

- The plugin runs inside rpcd, which is single-threaded. To avoid calling back into rpcd objects such as `iwinfo` and `luci-rpc`, it reads Wi-Fi data from nl80211, hostapd, and netifd.
- Online vendor lookups run in a separate `list-clients --resolve-vendors` process so they do not block rpcd.
- For update checks and installation, rpcd starts `/usr/lib/client-devices/update.sh` in the background. LuCI polls `update_status` and uses a job ID to match results to the current request. The script writes status to `/var/run/client-devices-update/status.json` and logs to `/var/run/client-devices-update/update.log`.
- The plugin reads neighbors via netlink (`ucode-mod-rtnl`). If that fails, it tries `ip neigh` and then `/proc/net/arp`.

## License

[MIT](LICENSE).
