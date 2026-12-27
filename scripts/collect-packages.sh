#!/usr/bin/env bash
# CI only: publish consistent filenames without changing LuCI's internal version.
set -euo pipefail
shopt -s nullglob globstar

format=$1
version=$2
case "$format" in
	apk) suffix="-$version.apk"; translations=(bin/packages/**/luci-i18n-client-devices-ru-*.apk) ;;
	ipk) suffix="_${version}_all.ipk"; translations=(bin/packages/**/luci-i18n-client-devices-ru_*_all.ipk) ;;
	*) exit 2 ;;
esac

mkdir -p dist
for package in client-devices luci-app-client-devices luci-i18n-client-devices-ru; do
	if [[ $package == luci-i18n-client-devices-ru ]]; then
		files=("${translations[@]}")
	else
		files=(bin/packages/**/"$package$suffix")
	fi
	if (( ${#files[@]} != 1 )); then
		echo "Expected one $package ($format), found ${#files[@]}" >&2
		exit 1
	fi
	cp -- "${files[0]}" "dist/$package$suffix"
done
