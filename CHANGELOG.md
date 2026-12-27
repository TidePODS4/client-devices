# Changelog

## 1.2.2

### Fixes
- The installer and updater ignore stale translation assets absent from the
  release checksum list. Every installed package still requires verification.
- Translation downloads use the same release filenames as the core and LuCI
  packages. Their internal LuCI versions are unchanged to avoid downgrades.
- Publication is serialized per tag. A moved tag or an existing release
  prevents the workflow from overwriting the published packages.
- Installer messages can be shown in English or Russian: `--lang=en` /
  `--lang=ru`; the language is also detected from LANG/LC_ALL (default: Russian).
- The Russian translation package is now optional: `--no-i18n` flag, or an
  interactive question when install.sh runs on a terminal.
- `apk update` / `opkg update` failures are reported instead of silently ignored.

## 1.2.1

### Fixes
- Package filenames are now normalized at build time (`~` -> `.`). In v1.2.0
  GitHub rewrote `~` in the i18n package name when the release assets were
  uploaded, so the published `SHA256SUMS.txt` entries no longer matched the
  asset names and the installers (correctly) rejected the release.

## 1.2.0

### Automatic installation & updates
- One command on the router: `wget -qO- https://raw.githubusercontent.com/TidePODS4/client-devices/main/install.sh | sh` — installs the latest release (apk for 25.12, ipk for 24.10). Uninstall: `sh install.sh --uninstall`.
- "Check for updates" button and a version badge on the LuCI page: the router downloads the new release from GitHub and installs it in the background, with progress shown live.
- New ubus methods: `version`, `check_update`, `update_status`, `apply_update`.

### Wi-Fi filtering
- Filter the device list by SSID, band (2.4/5 GHz), interface, and connection type.

### Security
- Packages are verified against `SHA256SUMS.txt` from the release before installation (mandatory since v1.2.0).
- Release asset whitelist: only `client-devices`, `luci-app-client-devices` and `luci-i18n-client-devices-ru` are installed; incomplete releases are rejected.
- The working directory `/var/run/client-devices-update` (0700, root only) is protected against symlink attacks and pre-created impostor directories in /tmp; when ownership metadata cannot be read, the updater stops without deleting anything.
- Atomic locking (mkdir + pid) with automatic stale-lock cleanup; operations are bound by a job id, so clock skew between browser and router no longer matters.
- Safe uninstall: the configuration is kept if the package list cannot be retrieved or a package fails to remove.

### Compatibility
- OpenWrt 24.10 (ipk/opkg) and 25.12 (apk/apk).
- No `stat`, `awk` or `jq` required — stock BusyBox only.

### Tests
- `tests/test_release.py` — offline regression tests for install.sh/update.sh (package selection, checksums, file names, chmod).
- `tests/wifi-filters.js` — tests for the Wi-Fi filter UI.