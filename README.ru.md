# client-devices — все клиенты роутера OpenWrt на одной странице

[English](README.md) · **Русский**

Пакеты для OpenWrt, которые показывают **все устройства в сети роутера** независимо от типа подключения: проводные и Wi-Fi, с адресом по DHCP или статическим.
Есть отдельная страница в LuCI (**Статус → Клиентские устройства**) и команда `list-clients` для терминала.

Проект вырос из скрипта [SimplyProgrammer/OpenWrt-list-client-devices](https://github.com/SimplyProgrammer/OpenWrt-list-client-devices).

![Страница в LuCI](docs/screenshot.png)

---

## Содержание

1. [Возможности](#возможности)
2. [Требования](#требования)
3. [Установка](#установка)
   - [Автоматическая установка (одна команда)](#автоматическая-установка-одна-команда)
   - [Способ А. Готовые пакеты из Releases](#способ-а-готовые-пакеты-из-releases)
   - [Способ Б. Собрать через GitHub Actions в своём форке](#способ-б-собрать-через-github-actions-в-своём-форке)
   - [Способ В. Собрать локально в OpenWrt SDK](#способ-в-собрать-локально-в-openwrt-sdk)
   - [Способ Г. Скопировать файлы по SSH без сборки](#способ-г-скопировать-файлы-по-ssh-без-сборки)
4. [Использование](#использование)
5. [Настройки](#настройки)
6. [Обновление и удаление](#обновление-и-удаление)
7. [Решение проблем](#решение-проблем)
8. [Выпуск новой версии](#выпуск-новой-версии-для-сопровождающего)
9. [Как это устроено](#как-это-устроено)

---

## Возможности

- **Одна строка на устройство.** Все IPv4- и IPv6-адреса с одним MAC собраны вместе.
- **Состояние:** в сети / неактивно / недоступно / известное, но не в сети (есть аренда или статическая запись).
- **Тип подключения и физический порт.** Для проводных видно порт (`lan1`…`lan4` на DSA-роутерах), для Wi-Fi — SSID, диапазон (2.4/5/6 ГГц), сигнал в дБм, скорости, время подключения и трафик.
- **Как получен адрес:** DHCP с оставшимся временем аренды, статическая аренда или запись в `/etc/ethers`.
- **Источники данных:** таблицы соседей IPv4/IPv6, bridge FDB, станции Wi-Fi (nl80211/hostapd), аренды dnsmasq и odhcpd (включая DHCPv6), `/etc/config/dhcp`, `/etc/ethers`.
- **Производитель по MAC.** Наружу уходят **только первые 3 октета**, ответы кэшируются. Случайные (частные) MAC определяются локально, без запроса в интернет.
- **Свои имена устройствам** («Телевизор в гостиной»). Хранятся на роутере в UCI.
- **Удобный интерфейс:** сводные карточки-фильтры, поиск, фильтры по состоянию, подключению и сети, сортировка, автообновление, карточная раскладка на телефоне, русский перевод.

<img src="docs/screenshot-mobile.png" width="300" alt="Вид на телефоне">

## Требования

- **OpenWrt 25.12** (пакеты `.apk`, менеджер `apk`) или **OpenWrt 24.10** (пакеты `.ipk`, менеджер `opkg`). Каждый релиз содержит пакеты для обеих версий.
- Установленный LuCI.
- Зависимости (`apk` поставит их сам): `ucode`, `ucode-mod-fs`, `ucode-mod-uci`, `ucode-mod-ubus`, `ucode-mod-rtnl`, `ucode-mod-nl80211`, `rpcd`, `rpcd-mod-ucode`, `luci-base`.

Пакеты не зависят от архитектуры (`noarch`): одни и те же файлы подходят для любого роутера.

---

## Установка

### Автоматическая установка (одна команда)

Самый простой способ — одна команда прямо на роутере (по SSH под root). Скрипт сам определит, какой менеджер пакетов у вашей версии OpenWrt (`apk` для 25.12, `opkg` для 24.10), скачает свежие пакеты из последнего [релиза](https://github.com/TidePODS4/client-devices/releases) и установит их:

```sh
wget -qO- https://raw.githubusercontent.com/TidePODS4/client-devices/main/install.sh | sh
```

Нюансы:

- Нужен доступ роутера в интернет к `raw.githubusercontent.com` и `api.github.com` (и `ca-bundle`, если ещё не стоит: `apk add ca-bundle` или `opkg install ca-bundle`).
- Если GitHub с роутера не качается, скачайте `install.sh` на компьютер и скопируйте на роутер: `scp -O install.sh root@192.168.1.1:/tmp/`, затем `ssh root@192.168.1.1 'sh /tmp/install.sh'`.
- Установить конкретную версию: `sh install.sh v1.1.0` (или `sh -s -- v1.1.0` при установке через пайп).
- Язык сообщений установщика: по умолчанию русский, определяется и по `LANG`/`LC_ALL`. Принудительно: `--lang=ru` / `--lang=en`, например `wget -qO- https://raw.githubusercontent.com/TidePODS4/client-devices/main/install.sh | sh -s -- --lang=en`.
- Русскую локализацию можно не ставить: флаг `--no-i18n` или ответ на вопрос при запуске `sh install.sh` в терминале.
- Удалить всё: `sh install.sh --uninstall`.
- начиная с релиза v1.2.0, установщик и обновлятор требуют файл `SHA256SUMS.txt` в релизе и сверяют с ним SHA256-суммы скачанных пакетов: при отсутствии файла или несовпадении установка отменяется. Для старых релизов (без этого файла) проверка пропускается с предупреждением. Суммы из того же релиза подтверждают целостность, но не заменяют цифровую подпись.
- релиз считается годным к установке, только если в нём есть оба ключевых пакета — `client-devices` и `luci-app-client-devices` (русская локализация необязательна); неполный релиз отклоняется.

Дальше — ручные способы, если автоматическая установка не подошла.

### Способ А. Готовые пакеты из Releases

Какую версию OpenWrt вы используете, видно в LuCI на странице **Статус → Обзор** или по команде `cat /etc/openwrt_release`.

**Какие пакеты нужны:**

| Пакет | Что это | Нужен? |
|---|---|---|
| `client-devices` | сбор данных, команда `list-clients`, ubus-объект | всегда |
| `luci-app-client-devices` | страница в LuCI | для веб-интерфейса |
| `luci-i18n-client-devices-ru` | русский перевод страницы | для интерфейса на русском |

Ставьте их **одной командой**: пакета `client-devices` нет в официальном репозитории OpenWrt, поэтому по отдельности менеджер пакетов не найдёт зависимость. Остальные зависимости он скачает сам.

#### OpenWrt 25.12 — файлы `.apk`

1. Скачайте из последнего [релиза](https://github.com/TidePODS4/client-devices/releases) три файла `.apk`.
2. Скопируйте их на роутер (ключ `-O` нужен, потому что на OpenWrt обычно нет SFTP):
   ```sh
   scp -O *client-devices*.apk root@192.168.1.1:/tmp/
   ```
3. Установите:
   ```sh
   ssh root@192.168.1.1
   apk update
   apk add --allow-untrusted /tmp/client-devices-*.apk /tmp/luci-app-client-devices-*.apk /tmp/luci-i18n-client-devices-ru-*.apk
   ```
   `--allow-untrusted` обязателен: пакеты подписаны ключом сборочного SDK, а не ключом OpenWrt.

#### OpenWrt 24.10 — файлы `.ipk`

1. Скачайте из последнего [релиза](https://github.com/TidePODS4/client-devices/releases) три файла `.ipk`.
2. Скопируйте их на роутер:
   ```sh
   scp -O *client-devices*.ipk root@192.168.1.1:/tmp/
   ```
3. Установите:
   ```sh
   ssh root@192.168.1.1
   opkg update
   opkg install /tmp/client-devices_*.ipk /tmp/luci-app-client-devices_*.ipk /tmp/luci-i18n-client-devices-ru_*.ipk
   ```

После установки обновите страницу LuCI (Ctrl+F5) и откройте **Статус → Клиентские устройства**.

> Если в Releases пусто, значит релиз ещё не выпускался. Тогда скачайте последнюю сборку во вкладке
> [Actions](https://github.com/TidePODS4/client-devices/actions): откройте последний успешный запуск
> **Build packages**, внизу в разделе **Artifacts** будут архивы `client-devices-apk-openwrt-25.12`
> и `client-devices-ipk-openwrt-24.10`. Для скачивания нужно войти в GitHub.

### Способ Б. Собрать через GitHub Actions в своём форке

1. Нажмите **Fork** вверху этой страницы.
2. В форке откройте **Actions** и включите workflows, если GitHub попросит.
3. Выберите **Build packages → Run workflow**.
4. Через 5–15 минут скачайте нужный артефакт (`client-devices-apk-openwrt-25.12` или `client-devices-ipk-openwrt-24.10`) и установите пакеты, как в способе А.

### Способ В. Собрать локально в OpenWrt SDK

Нужен Linux (подойдёт и WSL2 в Windows).

1. Поставьте зависимости (Ubuntu/Debian):
   ```sh
   sudo apt update
   sudo apt install build-essential clang flex bison g++ gawk gettext git \
     libncurses-dev libssl-dev python3-setuptools rsync swig unzip zlib1g-dev file wget zstd
   ```
2. Скачайте SDK. Откройте `https://downloads.openwrt.org/releases/`, выберите последнюю версию 25.12.x → `targets/x86/64/` и скачайте файл `openwrt-sdk-*.tar.zst`.
   Платформа SDK не важна, пакеты получатся `noarch`.
   ```sh
   tar --zstd -xf openwrt-sdk-*.tar.zst
   cd openwrt-sdk-*/
   ```
3. Подключите этот репозиторий как feed и соберите:
   ```sh
   git clone https://github.com/TidePODS4/client-devices.git ../client-devices
   echo "src-link clientdevices $(realpath ../client-devices)" >> feeds.conf.default
   ./scripts/feeds update -a
   ./scripts/feeds install client-devices luci-app-client-devices
   make defconfig
   make package/client-devices/compile package/luci-app-client-devices/compile V=s
   ```
4. Найдите готовые пакеты:
   ```sh
   find bin/packages -name '*client-devices*.apk' -o -name '*client-devices*.ipk'
   ```
   Если пакета `luci-i18n-client-devices-ru` нет, запустите `make menuconfig`, отметьте его в разделе **LuCI** и повторите сборку `luci-app-client-devices`.
5. Установите, как в способе А.

> **OpenWrt 24.10:** выполните те же шаги с SDK из `releases/24.10.x/targets/x86/64/`
> (файл `openwrt-sdk-*.tar.zst` или `.tar.xz`, распаковка `tar -xf`) — получатся `.ipk`.

### Способ Г. Скопировать файлы по SSH без сборки

Быстрый вариант для проверки. Работает и на 24.10, и на 25.12. Интерфейс будет на английском, потому что перевод компилируется только при сборке пакета.

```sh
git clone https://github.com/TidePODS4/client-devices.git
cd client-devices
./scripts/install-to-router.sh root@192.168.1.1
```

Скрипт копирует файлы, доустанавливает недостающие модули ucode и перезапускает rpcd.

---

## Использование

### В браузере

**LuCI → Статус → Клиентские устройства**

- **Карточки сверху** (подключено, активны сейчас, Wi-Fi, проводные, известные не в сети, недоступные) работают как фильтры. Нажмите на карточку, чтобы показать только эти устройства.
- **Поиск** ищет по имени, IP, MAC (с двоеточиями и без), производителю, SSID и порту. Несколько слов работают как «И».
- **Фильтры:** состояние, тип подключения, сеть (`lan`, `guest`, `iot`, `wan`…), имя сети Wi-Fi (SSID) и диапазон. Галочка **IPv6** показывает IPv6-адреса.
- **Wi-Fi:** выберите SSID, диапазон (2,4 или 5 ГГц) или оба сразу. Например, если у двух диапазонов одно имя сети, выберите это имя и 5 ГГц, чтобы увидеть только клиентов этой сети на 5 ГГц. Для сброса выберите «Все сети Wi-Fi» и «Все диапазоны».
- **Сортировка:** нажмите на заголовок столбца, повторное нажатие меняет направление.
- **Автообновление:** выкл. / 5 / 10 / 30 / 60 секунд.
- **Подробности:** нажмите на строку, откроется всё, что известно об устройстве. Там же задаётся **понятное имя** (кнопка ✎ сразу открывает это поле).
- **Версия** пакета показана рядом с заголовком страницы (например, `v1.2.0`).
- **Кнопка «Проверить обновления»** (при панели фильтров) сравнивает установленную версию с последним релизом на GitHub. Если есть новее — предложит установить; установка идёт в фоне (кнопка показывает фазы: «Скачиваю…» → «Устанавливаю…» → «Перезагружаю…»). Нужен доступ роутера к `api.github.com` и `github.com`.

Выбранные фильтры запоминаются в браузере.

### В терминале

```sh
list-clients              # таблица: IP, MAC, производитель, имя, интерфейс/SSID, тип, способ, состояние
list-clients -a           # плюс известные, но отсутствующие устройства и неразрешённые соседи
list-clients -s online    # только в состоянии online | idle | failed | offline
list-clients -i guest     # только сеть guest
list-clients -6           # с IPv6-адресами
list-clients -n           # не обращаться к онлайн-базе производителей
list-clients -j           # JSON для скриптов
list-clients -h           # справка
```

### Через ubus (для скриптов и других программ)

```sh
ubus call client-devices list
ubus call client-devices set_alias '{"mac":"aa:bb:cc:dd:ee:ff","name":"Телевизор"}'
ubus call client-devices set_alias '{"mac":"aa:bb:cc:dd:ee:ff","name":""}'    # удалить имя
ubus call client-devices lookup_vendors '{"macs":["aa:bb:cc:dd:ee:ff"]}'      # фоновый поиск производителей
ubus call client-devices version                                              # установленная версия
ubus call client-devices check_update                                         # фоновая проверка обновлений
ubus call client-devices update_status                                        # статус/результат проверки
ubus call client-devices apply_update                                         # фоновая установка обновления
```

---

## Настройки

Файл `/etc/config/client-devices`:

```
config settings 'settings'
	option vendor_lookup '1'                        # 0 — не обращаться в интернет за производителями
	option vendor_cache '/etc/client-devices/vendors.db'
	option api_key ''                               # ключ maclookup.app для повышенных лимитов (необязательно)

config alias
	option mac 'aa:bb:cc:dd:ee:ff'
	option name 'Телевизор в гостиной'
```

Изменить можно из терминала:

```sh
uci set client-devices.settings.vendor_lookup='0'
uci commit client-devices
```

**Производители.** Неизвестные OUI запрашиваются у `api.maclookup.app`. Отправляются только первые три октета MAC. Ответы сохраняются в `/etc/client-devices/vendors.db`; файл переживает sysupgrade. В него можно вручную дописывать строки `AA:BB:CC=Vendor` и работать вообще без интернета. Кэш `/etc/mac-vendors.db` от исходного скрипта тоже читается.

---

## Обновление и удаление

Самый простой способ обновления — кнопка **«Проверить обновления»** на странице в LuCI (или `ubus call client-devices apply_update`). Роутер сам скачает новый релиз с GitHub и установит его.

Ручное обновление — скопируйте новые файлы в `/tmp` и выполните ту же команду, что и при установке:

```sh
# 25.12
apk add --allow-untrusted /tmp/client-devices-*.apk /tmp/luci-app-client-devices-*.apk /tmp/luci-i18n-client-devices-ru-*.apk
# 24.10
opkg install /tmp/client-devices_*.ipk /tmp/luci-app-client-devices_*.ipk /tmp/luci-i18n-client-devices-ru_*.ipk
```

Удаление:

```sh
apk del luci-i18n-client-devices-ru luci-app-client-devices client-devices    # 25.12
opkg remove luci-i18n-client-devices-ru luci-app-client-devices client-devices # 24.10
```

Конфиг `/etc/config/client-devices` и кэш производителей после удаления остаются. Удалите их вручную, если они не нужны.

---

## Решение проблем

**Пункта меню нет.** Очистите кэш LuCI и перезайдите:

```sh
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart
```

**«Не удалось загрузить список устройств» / «Object not found».** rpcd не подхватил плагин. Проверьте:

```sh
/etc/init.d/rpcd restart
ubus list client-devices          # должен вывести: client-devices
ubus call client-devices list     # должен вернуть JSON
```

Если `ubus call` пишет ошибку, запустите `list-clients -j`: так ошибка ucode будет видна полностью.

**Нет данных о Wi-Fi (сигнал, скорость).** Проверьте, установлен ли `ucode-mod-nl80211`: `apk add ucode-mod-nl80211`.

**Не определяются производители.** Нужен доступ роутера в интернет по HTTPS (`uclient-fetch` и `ca-bundle`). Проверьте командой:

```sh
uclient-fetch -q -O - https://api.maclookup.app/v2/macs/F0F61C
```

У бесплатного API есть лимит запросов: остальные производители подтянутся при следующих обновлениях страницы.

**`apk add` ругается на подпись.** Добавьте `--allow-untrusted` (см. способ А).

**`opkg` пишет «cannot find dependency client-devices».** Устанавливайте все `.ipk` одной командой, как в способе А.

---

## Выпуск новой версии (для сопровождающего)

1. Увеличьте `PKG_VERSION` (или `PKG_RELEASE`) в `client-devices/Makefile` и `luci-app-client-devices/Makefile`.
2. Сделайте коммит и поставьте тег:
   ```sh
   git commit -am "Release 1.1.1"
   git tag -a v1.1.1 -m "client-devices 1.1.1"
   git push && git push origin v1.1.1
   ```
3. Workflow **Build packages** соберёт пакеты для 25.12 (`.apk`) и 24.10 (`.ipk`) и сам создаст GitHub Release со всеми файлами.

Версии SDK закреплены в `.github/workflows/build.yml` (`x86_64-25.12.7`, `x86_64-24.10.8`). Когда выйдут новые точечные версии, их можно поменять — список тегов: https://hub.docker.com/r/openwrt/sdk/tags. Для пакетов без бинарного кода это не обязательно.

Каждый push в `main` и каждый pull request тоже собираются. Результат лежит в Artifacts соответствующего запуска.

---

## Как это устроено

```
install.sh                            автоустановка одной командой на роутере
client-devices/                      бэкенд (пакет client-devices)
  Makefile
  files/clientdevices.uc             → /usr/share/ucode/clientdevices.uc        сбор данных
  files/client-devices.rpcd.uc       → /usr/share/rpcd/ucode/client-devices.uc  ubus-объект client-devices
  files/list-clients                 → /usr/bin/list-clients                    CLI
  files/update.sh                    → /usr/lib/client-devices/update.sh        проверка/установка обновлений
  files/client-devices.config        → /etc/config/client-devices
  (при установке пишется)            → /usr/lib/client-devices/version          установленная версия
luci-app-client-devices/             страница LuCI (пакет luci-app-client-devices)
  htdocs/.../view/client-devices/overview.js
  root/usr/share/luci/menu.d/…       пункт меню
  root/usr/share/rpcd/acl.d/…        права доступа
  po/ru/client-devices.po            русский перевод
scripts/install-to-router.sh         установка по SSH без сборки
.github/workflows/build.yml          сборка .apk (25.12) и .ipk (24.10), выпуск релизов
```

- Плагин работает внутри rpcd, а rpcd однопоточный. Поэтому плагин не обращается к объектам самого rpcd (`iwinfo`, `luci-rpc`): данные Wi-Fi берутся из nl80211, hostapd и netifd.
- Поиск производителей в интернете не блокирует rpcd: он идёт в фоновом процессе `list-clients --resolve-vendors`.
- Проверка и установка обновлений тоже фоновые: rpcd запускает `/usr/lib/client-devices/update.sh`, а страница опрашивает `update_status`. Статус лежит в `/var/run/client-devices-update/status.json`, подробности — в `/var/run/client-devices-update/update.log`. Каждый запрос получает идентификатор задания (job id), поэтому страница никогда не примет результат чужого или устаревшего запуска.
- Соседи читаются через netlink (`ucode-mod-rtnl`). Если он недоступен, используется `ip neigh`, затем `/proc/net/arp`.

## Лицензия

MIT, см. [LICENSE](LICENSE).