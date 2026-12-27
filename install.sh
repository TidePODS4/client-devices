#!/bin/sh
# client-devices — автоустановка для OpenWrt (24.10 и 25.12).
#
# Запуск на роутере одной командой:
#   wget -qO- https://raw.githubusercontent.com/TidePODS4/client-devices/main/install.sh | sh
#
# Или локально, с закрепленной версией:
#   sh install.sh v1.1.1
#
# Удаление:
#   wget -qO- https://raw.githubusercontent.com/TidePODS4/client-devices/main/install.sh | sh -s -- --uninstall
#
# Скрипт сам скачает свежие пакеты из последнего GitHub Release
# (client-devices, luci-app-client-devices, luci-i18n-client-devices-ru),
# установит их через apk/opkg и почистит кэши LuCI.

REPO="TidePODS4/client-devices"
API="https://api.github.com/repos/$REPO/releases"
BASE="${TMPDIR:-/tmp}"

msg() { printf '%s\n' "$*"; }
die() { printf 'Ошибка: %s\n' "$*" >&2; exit 1; }

# ver_cmp A B -> печатает -1 (A < B), 0 (равно) или 1 (A > B).
# Игнорирует ведущее "v" и суффикс упаковки "-rN".
ver_cmp() {
	a=$(printf '%s' "$1" | sed 's/^v//; s/-r[0-9].*$//')
	b=$(printf '%s' "$2" | sed 's/^v//; s/-r[0-9].*$//')

	while :; do
		[ -z "$a" ] && [ -z "$b" ] && { echo 0; return; }

		x=${a%%.*}
		y=${b%%.*}

		case "$a" in *.*) a=${a#*.} ;; *) a= ;; esac
		case "$b" in *.*) b=${b#*.} ;; *) b= ;; esac

		[ -n "$x" ] || x=0
		[ -n "$y" ] || y=0

		if [ "$x" -lt "$y" ] 2>/dev/null; then echo -1; return; fi
		if [ "$x" -gt "$y" ] 2>/dev/null; then echo 1; return; fi
	done
}

# --- загрузка ---------------------------------------------------------
# fetch <url> <файл|-"в stdout">
fetch() {
	url="$1"; out="$2"
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL "$url" -o "$out" && return 0
	elif command -v wget >/dev/null 2>&1; then
		wget -q "$url" -O "$out" && return 0
	elif command -v uclient-fetch >/dev/null 2>&1; then
		uclient-fetch -q "$url" -O "$out" && return 0
	fi
	return 1
}

# --- режим удаления ----------------------------------------------------
if [ "$1" = "--uninstall" ] || [ "$1" = "-u" ]; then
	if command -v apk >/dev/null 2>&1; then
		PM=apk
	elif command -v opkg >/dev/null 2>&1; then
		PM=opkg
	else
		die "не найден ни apk, ни opkg"
	fi

	msg "Удаляю client-devices..."

	# Список установленных пакетов получаем один раз. Если список не
	# удалось получить, мы не знаем, что стоит на роутере, — прерываемся,
	# не трогая конфиг и кэш.
	if [ "$PM" = "apk" ]; then
		LIST=$(apk info 2>/dev/null) ||
			die "не удалось получить список установленных пакетов (apk info)"
	else
		LIST=$(opkg list-installed 2>/dev/null) ||
			die "не удалось получить список установленных пакетов (opkg list-installed)"
	fi

	rc=0

	for p in luci-i18n-client-devices-ru luci-app-client-devices client-devices; do
		if [ "$PM" = "apk" ]; then
			# apk info печатает и голые имена, и имена с версией;
			# два отдельных паттерна, т.к. "$" внутри группы не
			# переносим между grep (GNU и BusyBox)
			printf '%s\n' "$LIST" | grep -q -e "^${p}\$" -e "^${p}-" || continue
			apk del "$p" || rc=1
		else
			# opkg list-installed печатает "имя - версия"
			printf '%s\n' "$LIST" | grep -q -e "^${p} -" -e "^${p}\$" || continue
			opkg remove "$p" || rc=1
		fi
	done

	# конфиг и кэш трогаем только если пакеты реально удалились
	[ $rc -eq 0 ] || die "не удалось удалить пакеты — конфиг и кэш не тронуты"

	rm -f /etc/config/client-devices
	rm -f /etc/client-devices/vendors.db
	rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null
	[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart
	msg "Готово. Пакеты удалены, конфиг и кэш производителей очищены."
	exit 0
fi

# --- проверка окружения -------------------------------------------------
if command -v apk >/dev/null 2>&1; then
	PM=apk; EXT=apk
elif command -v opkg >/dev/null 2>&1; then
	PM=opkg; EXT=ipk
else
	die "не найден ни apk, ни opkg — роутер не под OpenWrt?"
fi

# --- приватный временный каталог -----------------------------------------
# mktemp -d, если доступен; иначе обычный mkdir (без -p): он падает, если
# путь уже существует, — чужой каталог или симлинк не переиспользуем.
if command -v mktemp >/dev/null 2>&1; then
	TMP=$(mktemp -d "$BASE/client-devices-install.XXXXXX" 2>/dev/null) ||
		die "не удалось создать временный каталог"
else
	TMP="$BASE/client-devices-install.$$"
	(umask 077; mkdir "$TMP") 2>/dev/null || die "не удалось создать $TMP (путь уже занят?)"
fi

trap 'rm -rf "$TMP"' EXIT

# --- определение версии --------------------------------------------------
VERSION="$1"
if [ -z "$VERSION" ]; then
	msg "Определяю последнюю версию..."
	fetch "$API/latest" "$TMP/latest.json" || die "не удалось связаться с GitHub API"
	VERSION=$(grep -o '"tag_name"[[:space:]]*:[[:space:]]*"[^"]*"' "$TMP/latest.json" | sed 's/.*"\([^"]*\)"$/\1/' | head -n1)
	[ -n "$VERSION" ] || die "не удалось определить последнюю версию (API не вернул tag_name)"
fi
case "$VERSION" in v*) ;; *) VERSION="v$VERSION" ;; esac
msg "Версия: $VERSION"

# --- скачивание пакетов --------------------------------------------------
RELJSON="$TMP/release.json"
fetch "$API/tags/$VERSION" "$RELJSON" || die "релиз $VERSION не найден на GitHub"

# все ссылки на файлы релиза, оставляем только пакеты нашего формата
URLS=$(grep -o '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*"' "$RELJSON" | sed 's/.*"[[:space:]]*:[[:space:]]*"\([^"]*\)"$/\1/')

count=0
set --
for url in $URLS; do
	case "$url" in
		*client-devices*."$EXT")
			name=${url##*/}

			case "$name" in
				client-devices[-_][0-9]*|luci-app-client-devices[-_][0-9]*|\
				luci-i18n-client-devices-ru[-_][0-9]*|luci-i18n-client-devices-ru[-_]git-*) ;;
				*) continue ;;
			esac

			case "$name" in
				-*)
					die "неожиданное имя файла в релизе: $name"
					;;
				""|*[!A-Za-z0-9._+-]*)
					die "неожиданное имя файла в релизе: $name"
					;;
			esac

			msg "Скачиваю $name ..."
			fetch "$url" "$TMP/$name" || die "не удалось скачать $url"
			set -- "$@" "$name"
			count=$((count + 1))
			;;
	esac
done

# в релизе обязательны оба ключевых пакета; русская локализация — нет
have_core=0
have_luci=0

for n in "$@"; do
	case "$n" in
		client-devices[-_]* )          have_core=1 ;;
		luci-app-client-devices[-_]* ) have_luci=1 ;;
	esac
done

[ $have_core -eq 1 ] && [ $have_luci -eq 1 ] ||
	die "в релизе $VERSION нет обязательных пакетов (client-devices и luci-app-client-devices)"

# --- проверка контрольных сумм -------------------------------------------
# релизы начиная с v1.2.0 обязаны содержать SHA256SUMS.txt — для них
# отсутствие сумм (или невозможность проверки) есть ошибка; для старых
# релизов это только предупреждение
SUMSURL=$(grep -o '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*"' "$RELJSON" | sed 's/.*"[[:space:]]*:[[:space:]]*"\([^"]*\)"$/\1/' | grep 'SHA256SUMS\.txt$' | head -n1)

NEED_SUMS=0
[ "$(ver_cmp "$VERSION" "v1.2.0")" != "-1" ] && NEED_SUMS=1

if [ -z "$SUMSURL" ]; then
	[ $NEED_SUMS -eq 1 ] &&
		die "в релизе $VERSION нет SHA256SUMS.txt (обязательно начиная с v1.2.0) — установка отменена"
	msg "Внимание: в релизе нет SHA256SUMS.txt (старше v1.2.0) — проверка пропущена"
elif ! command -v sha256sum >/dev/null 2>&1; then
	[ $NEED_SUMS -eq 1 ] &&
		die "sha256sum не найден — нельзя проверить пакеты из релиза $VERSION"
	msg "Внимание: sha256sum не найден — проверка пропущена"
else
	fetch "$SUMSURL" "$TMP/SHA256SUMS.txt" || die "не удалось скачать SHA256SUMS.txt"
	: > "$TMP/verify.sums"

	# каждый скачанный файл должен найтись в файле сумм — чистый shell,
	# без awk (на голом BusyBox он не гарантирован)
	for f in "$@"; do
		matches=0
		while read -r lsum lname || [ -n "$lname" ]; do
			[ "$lname" = "$f" ] || continue
			matches=$((matches + 1))
			printf '%s  %s\n' "$lsum" "$lname" >> "$TMP/verify.sums"
		done < "$TMP/SHA256SUMS.txt"
		[ "$matches" -eq 1 ] || die "для $f нужна ровно одна запись в SHA256SUMS.txt"
	done

	[ "$(wc -l < "$TMP/verify.sums")" -eq "$count" ] ||
		die "не все пакеты перечислены в SHA256SUMS.txt"

	(cd "$TMP" && sha256sum -c verify.sums) || die "контрольная сумма пакета не совпала — установка отменена"
	msg "Контрольные суммы совпали."
fi

# --- установка -----------------------------------------------------------
# ставим только явно скачанные файлы, без глоб-масок
msg "Устанавливаю через $PM ..."
cd "$TMP" || die "не удалось перейти в $TMP"

if [ "$PM" = "apk" ]; then
	apk update >/dev/null 2>&1
	apk add --allow-untrusted "$@" || die "apk add не справился"
else
	opkg update >/dev/null 2>&1
	opkg install "$@" || die "opkg install не справился"
fi

# --- финализация ----------------------------------------------------------
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null
[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart

msg ""
msg "Готово! Откройте LuCI -> Статус -> Клиентские устройства (Ctrl+F5),"
msg "или выполните в терминале: list-clients"