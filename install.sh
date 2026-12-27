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
# Опции:
#   --lang=en|ru   язык сообщений (по умолчанию ru; также определяется
#                  по LANG/LC_ALL: ru* -> ru, en* -> en)
#   --no-i18n      не устанавливать luci-i18n-client-devices-ru
#                  (на терминале скрипт дополнительно спросит об этом)
#   --uninstall    удалить пакеты, конфиг и кэш производителей
#
# Скрипт сам скачает свежие пакеты из последнего GitHub Release
# (client-devices, luci-app-client-devices, luci-i18n-client-devices-ru),
# установит их через apk/opkg и почистит кэши LuCI.

REPO="TidePODS4/client-devices"
API="https://api.github.com/repos/$REPO/releases"
BASE="${TMPDIR:-/tmp}"

msg() { printf '%s\n' "$*"; }
die() {
	if [ "${CDLANG:-ru}" = ru ]; then
		printf 'Ошибка: %s\n' "$*" >&2
	else
		printf 'Error: %s\n' "$*" >&2
	fi
	exit 1
}

# --- аргументы -------------------------------------------------------------
UNINSTALL=0
NO_I18N=0
VERSION_ARG=""
LANG_ARG=""
BAD_ARG=""

for arg in "$@"; do
	case "$arg" in
		--uninstall|-u) UNINSTALL=1 ;;
		--lang=*)       LANG_ARG="${arg#--lang=}" ;;
		--no-i18n)      NO_I18N=1 ;;
		-*)             BAD_ARG="$arg" ;;
		*)
			if [ -z "$VERSION_ARG" ]; then
				VERSION_ARG="$arg"
			else
				BAD_ARG="$arg"
			fi
			;;
	esac
done

# --- язык сообщений ----------------------------------------------------------
# Приоритет: --lang > CD_LANG > LANG/LC_ALL (ru* -> ru, en* -> en) > ru.
CDLANG="$LANG_ARG"
[ -n "$CDLANG" ] || CDLANG="${CD_LANG:-}"
if [ -z "$CDLANG" ]; then
	loc="${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}"
	case "$loc" in
		ru*) CDLANG=ru ;;
		en*) CDLANG=en ;;
		*)   CDLANG=ru ;;
	esac
fi
[ -n "$CDLANG" ] && CDLANG=$(printf '%s' "$CDLANG" | tr 'A-Z' 'a-z')
case "$CDLANG" in
	en|ru) ;;
	*) die "invalid --lang value: '$CDLANG' (expected: en or ru)" ;;
esac

# L <ключ> [аргумент...] — строка сообщения на выбранном языке.
L() {
	case "$CDLANG" in
		ru)
			case "$1" in
				no_pm)           echo "не найден ни apk, ни opkg" ;;
				no_pm_router)    echo "не найден ни apk, ни opkg — роутер не под OpenWrt?" ;;
				removing)        echo "Удаляю client-devices..." ;;
				list_fail_apk)   echo "не удалось получить список установленных пакетов (apk info)" ;;
				list_fail_opkg)  echo "не удалось получить список установленных пакетов (opkg list-installed)" ;;
				del_fail)        echo "не удалось удалить пакеты — конфиг и кэш не тронуты" ;;
				removal_done)    echo "Готово. Пакеты удалены, конфиг и кэш производителей очищены." ;;
				tmp_fail)        echo "не удалось создать временный каталог" ;;
				tmp_fail_path)   echo "не удалось создать $2 (путь уже занят?)" ;;
				latest)          echo "Определяю последнюю версию..." ;;
				api_fail)        echo "не удалось связаться с GitHub API" ;;
				no_tag)          echo "не удалось определить последнюю версию (API не вернул tag_name)" ;;
				version)         echo "Версия: $2" ;;
				release_missing) echo "релиз $2 не найден на GitHub" ;;
				no_sums)         echo "в релизе $2 нет SHA256SUMS.txt (обязательно начиная с v1.2.0) — установка отменена" ;;
				no_sums_warn)    echo "Внимание: в релизе нет SHA256SUMS.txt (старше v1.2.0) — проверка пропущена" ;;
				no_sha)          echo "sha256sum не найден — нельзя проверить пакеты из релиза $2" ;;
				no_sha_warn)     echo "Внимание: sha256sum не найден — проверка пропущена" ;;
				sums_dl_fail)    echo "не удалось скачать SHA256SUMS.txt" ;;
				bad_name)        echo "неожиданное имя файла в релизе: $2" ;;
				downloading)     echo "Скачиваю $2 ..." ;;
				dl_fail)         echo "не удалось скачать $2" ;;
				incomplete)      echo "в релизе $2 нет обязательных пакетов (client-devices и luci-app-client-devices)" ;;
				sums_entry)      echo "для $2 нужна ровно одна запись в SHA256SUMS.txt" ;;
				sums_missing)    echo "не все пакеты перечислены в SHA256SUMS.txt" ;;
				sums_fail)       echo "контрольная сумма пакета не совпала — установка отменена" ;;
				sums_ok)         echo "Контрольные суммы совпали." ;;
				installing)      echo "Устанавливаю через $2 ..." ;;
				cd_fail)         echo "не удалось перейти в $2" ;;
				apk_fail)        echo "apk add не справился" ;;
				opkg_fail)       echo "opkg install не справился" ;;
				update_warn)     echo "Внимание: не удалось обновить список пакетов ($2) — продолжаю установку" ;;
				done_menu)       echo "Готово! Откройте LuCI -> Статус -> Клиентские устройства (Ctrl+F5)," ;;
				done_cli)        echo "или выполните в терминале: list-clients" ;;
				i18n_question)   echo "Установить русскую локализацию (luci-i18n-client-devices-ru)?" ;;
				bad_arg)         echo "неизвестный или лишний аргумент: $2" ;;
				*)               echo "$1" ;;
			esac
			;;
		*)
			case "$1" in
				no_pm)           echo "neither apk nor opkg found" ;;
				no_pm_router)    echo "neither apk nor opkg found — is this an OpenWrt router?" ;;
				removing)        echo "Removing client-devices..." ;;
				list_fail_apk)   echo "could not get the list of installed packages (apk info)" ;;
				list_fail_opkg)  echo "could not get the list of installed packages (opkg list-installed)" ;;
				del_fail)        echo "could not remove packages — config and cache are untouched" ;;
				removal_done)    echo "Done. Packages removed, config and vendor cache cleared." ;;
				tmp_fail)        echo "could not create the temporary directory" ;;
				tmp_fail_path)   echo "could not create $2 (path already taken?)" ;;
				latest)          echo "Determining the latest release..." ;;
				api_fail)        echo "could not reach the GitHub API" ;;
				no_tag)          echo "could not determine the latest release (API returned no tag_name)" ;;
				version)         echo "Version: $2" ;;
				release_missing) echo "release $2 not found on GitHub" ;;
				no_sums)         echo "release $2 has no SHA256SUMS.txt (required since v1.2.0) — installation cancelled" ;;
				no_sums_warn)    echo "Warning: release has no SHA256SUMS.txt (older than v1.2.0) — skipping checksum verification" ;;
				no_sha)          echo "sha256sum not found — cannot verify packages from release $2" ;;
				no_sha_warn)     echo "Warning: sha256sum not found — skipping checksum verification" ;;
				sums_dl_fail)    echo "could not download SHA256SUMS.txt" ;;
				bad_name)        echo "unexpected file name in release: $2" ;;
				downloading)     echo "Downloading $2 ..." ;;
				dl_fail)         echo "could not download $2" ;;
				incomplete)      echo "release $2 is missing required packages (client-devices and luci-app-client-devices)" ;;
				sums_entry)      echo "SHA256SUMS.txt must list $2 exactly once" ;;
				sums_missing)    echo "not all packages are listed in SHA256SUMS.txt" ;;
				sums_fail)       echo "package checksum mismatch — installation cancelled" ;;
				sums_ok)         echo "Checksums verified." ;;
				installing)      echo "Installing via $2 ..." ;;
				cd_fail)         echo "could not enter $2" ;;
				apk_fail)        echo "apk add failed" ;;
				opkg_fail)       echo "opkg install failed" ;;
				update_warn)     echo "Warning: could not update the package list ($2) — continuing installation" ;;
				done_menu)       echo "Done! Open LuCI -> Status -> Client Devices (Ctrl+F5)," ;;
				done_cli)        echo "or run in a terminal: list-clients" ;;
				i18n_question)   echo "Install the Russian translation (luci-i18n-client-devices-ru)?" ;;
				bad_arg)         echo "unknown or extra argument: $2" ;;
				*)               echo "$1" ;;
			esac
			;;
	esac
}

[ -z "$BAD_ARG" ] || die "$(L bad_arg "$BAD_ARG")"

# Интерактивный выбор локализации: только на терминале; в пайпе — ставим.
if [ $NO_I18N -eq 0 ] && [ $UNINSTALL -eq 0 ] && [ -t 0 ]; then
	printf '%s [Y/n] ' "$(L i18n_question)"
	read -r I18N_ANSWER || I18N_ANSWER=""
	case "$I18N_ANSWER" in
		n|N|no|No|NO|н|Н|нет|Нет|НЕТ) NO_I18N=1 ;;
	esac
fi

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
if [ $UNINSTALL -eq 1 ]; then
	if command -v apk >/dev/null 2>&1; then
		PM=apk
	elif command -v opkg >/dev/null 2>&1; then
		PM=opkg
	else
		die "$(L no_pm)"
	fi

	msg "$(L removing)"

	# Список установленных пакетов получаем один раз. Если список не
	# удалось получить, мы не знаем, что стоит на роутере, — прерываемся,
	# не трогая конфиг и кэш.
	if [ "$PM" = "apk" ]; then
		LIST=$(apk info 2>/dev/null) ||
			die "$(L list_fail_apk)"
	else
		LIST=$(opkg list-installed 2>/dev/null) ||
			die "$(L list_fail_opkg)"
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
	[ $rc -eq 0 ] || die "$(L del_fail)"

	rm -f /etc/config/client-devices
	rm -f /etc/client-devices/vendors.db
	rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null
	[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart
	msg "$(L removal_done)"
	exit 0
fi

# --- проверка окружения -------------------------------------------------
if command -v apk >/dev/null 2>&1; then
	PM=apk; EXT=apk
elif command -v opkg >/dev/null 2>&1; then
	PM=opkg; EXT=ipk
else
	die "$(L no_pm_router)"
fi

# --- приватный временный каталог -----------------------------------------
# mktemp -d, если доступен; иначе обычный mkdir (без -p): он падает, если
# путь уже существует, — чужой каталог или симлинк не переиспользуем.
if command -v mktemp >/dev/null 2>&1; then
	TMP=$(mktemp -d "$BASE/client-devices-install.XXXXXX" 2>/dev/null) ||
		die "$(L tmp_fail)"
else
	TMP="$BASE/client-devices-install.$$"
	(umask 077; mkdir "$TMP") 2>/dev/null || die "$(L tmp_fail_path "$TMP")"
fi

trap 'rm -rf "$TMP"' EXIT

# --- определение версии --------------------------------------------------
VERSION="$VERSION_ARG"
if [ -z "$VERSION" ]; then
	msg "$(L latest)"
	fetch "$API/latest" "$TMP/latest.json" || die "$(L api_fail)"
	VERSION=$(grep -o '"tag_name"[[:space:]]*:[[:space:]]*"[^"]*"' "$TMP/latest.json" | sed 's/.*"\([^"]*\)"$/\1/' | head -n1)
	[ -n "$VERSION" ] || die "$(L no_tag)"
fi
case "$VERSION" in v*) ;; *) VERSION="v$VERSION" ;; esac
msg "$(L version "$VERSION")"

# --- скачивание пакетов --------------------------------------------------
RELJSON="$TMP/release.json"
fetch "$API/tags/$VERSION" "$RELJSON" || die "$(L release_missing "$VERSION")"

# все ссылки на файлы релиза, оставляем только пакеты нашего формата
URLS=$(grep -o '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*"' "$RELJSON" | sed 's/.*"[[:space:]]*:[[:space:]]*"\([^"]*\)"$/\1/')

# --- проверка контрольных сумм -------------------------------------------
# релизы начиная с v1.2.0 обязаны содержать SHA256SUMS.txt — для них
# отсутствие сумм (или невозможность проверки) есть ошибка; для старых
# релизов это только предупреждение
SUMSURL=$(grep -o '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*"' "$RELJSON" | sed 's/.*"[[:space:]]*:[[:space:]]*"\([^"]*\)"$/\1/' | grep 'SHA256SUMS\.txt$' | head -n1)

NEED_SUMS=0
[ "$(ver_cmp "$VERSION" "v1.2.0")" != "-1" ] && NEED_SUMS=1

if [ -z "$SUMSURL" ]; then
	[ $NEED_SUMS -eq 1 ] &&
		die "$(L no_sums "$VERSION")"
	msg "$(L no_sums_warn)"
elif ! command -v sha256sum >/dev/null 2>&1; then
	[ $NEED_SUMS -eq 1 ] &&
		die "$(L no_sha "$VERSION")"
	msg "$(L no_sha_warn)"
else
	fetch "$SUMSURL" "$TMP/SHA256SUMS.txt" || die "$(L sums_dl_fail)"
fi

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
					die "$(L bad_name "$name")"
					;;
				""|*[!A-Za-z0-9._+-]*)
					die "$(L bad_name "$name")"
					;;
			esac

			# --no-i18n (или отказ в диалоге): перевод не ставим
			case "$name" in
				luci-i18n-client-devices-ru[-_]*)
					[ $NO_I18N -eq 1 ] && continue
					;;
			esac

			# При повторной публикации могут остаться старые сборки перевода.
			case "$name" in
				luci-i18n-client-devices-ru[-_]*)
					if [ -f "$TMP/SHA256SUMS.txt" ]; then
						listed=0
						while read -r lsum lname || [ -n "$lname" ]; do
							[ "$lname" = "$name" ] && listed=1
						done < "$TMP/SHA256SUMS.txt"
						[ "$listed" -eq 1 ] || continue
					fi
					;;
			esac

			msg "$(L downloading "$name")"
			fetch "$url" "$TMP/$name" || die "$(L dl_fail "$url")"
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
	die "$(L incomplete "$VERSION")"

if [ -f "$TMP/SHA256SUMS.txt" ]; then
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
		[ "$matches" -eq 1 ] || die "$(L sums_entry "$f")"
	done

	[ "$(wc -l < "$TMP/verify.sums")" -eq "$count" ] ||
		die "$(L sums_missing)"

	(cd "$TMP" && sha256sum -c verify.sums) || die "$(L sums_fail)"
	msg "$(L sums_ok)"
fi

# --- установка -----------------------------------------------------------
# ставим только явно скачанные файлы, без глоб-масок
msg "$(L installing "$PM")"
cd "$TMP" || die "$(L cd_fail "$TMP")"

if [ "$PM" = "apk" ]; then
	apk update >/dev/null 2>&1 || msg "$(L update_warn apk)"
	apk add --allow-untrusted "$@" || die "$(L apk_fail)"
else
	opkg update >/dev/null 2>&1 || msg "$(L update_warn opkg)"
	opkg install "$@" || die "$(L opkg_fail)"
fi

# --- финализация ----------------------------------------------------------
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null
[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart

msg ""
msg "$(L done_menu)"
msg "$(L done_cli)"