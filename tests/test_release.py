"""Offline regression tests. Run with python tests/test_release.py."""
import hashlib
import json
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
INSTALL = (ROOT / 'install.sh').read_text(encoding='utf-8')
UPDATE = (ROOT / 'client-devices/files/update.sh').read_text(encoding='utf-8')


def run_sh(script):
    return subprocess.run(['sh', '-s'], input=script.encode(),
                          capture_output=True, timeout=15)


class ReleaseTest(unittest.TestCase):
    def release(self, target, ext, mode, inject=""):
        suffix = '-1.2.0-r1.apk' if ext == 'apk' else '_1.2.0-1_all.ipk'
        packages = [p + suffix for p in ('client-devices', 'luci-app-client-devices')]
        if mode == 'extra':
            packages += ['luci-i18n-client-devices-ru' + suffix, 'other' + suffix,
                         'client-devices-debug' + suffix]
        files = packages[:1] * 2 if mode == 'duplicate' else packages
        if mode == 'stale':
            good = 'luci-i18n-client-devices-ru' + suffix.replace('1.2.0', '26.361.74213.dfcc551')
            stale = good.replace('74213.dfcc551', '74622.ff8a1ea')
            files = packages + [good]
            packages = [stale] + files
        if mode == 'missing':
            files = packages[:1]
        sums = ''.join(f'{hashlib.sha256(f.encode()).hexdigest()}  {f}\n' for f in files)
        release = json.dumps({'tag_name': 'v1.2.0', 'assets': [
            {'browser_download_url': 'https://example.invalid/client-devices/' + f}
            for f in packages + ['SHA256SUMS.txt']]})
        # Only run the download/verification stages, never the installation commands.
        setup = '''
D=$(mktemp -d) || exit 1
trap 'rm -rf "$D"' EXIT
TMP=$D; RUN_DIR=$D; LOG=$D/log; RELJSON=$D/release.json; VERSION=v1.2.0
printf '%s' "$release" > "$RELJSON"
current_version() { echo 1.1.1; }
http_get() { printf '%s' "$release"; }
write_status() { printf '%s\\n' "$5" >&2; }
fetch() {
    file=${1##*/}
    printf '%s\\n' "$file" >> "$D/downloads"
    case $file in
        SHA256SUMS.txt) printf '%s' "$sums" > "$2" ;;
        *) printf '%s' "$file" > "$2" ;;
    esac
}
http_download() { fetch "$@"; }
'''
        setup = f"release='{release}'; sums='{sums}'; EXT={ext}\n" + setup
        setup += 'apk() { :; }\n' if ext == 'apk' else 'opkg() { :; }\n'
        if target == 'install':
            code = INSTALL[:INSTALL.index('fetch() {')] + inject + setup
            code += INSTALL[INSTALL.index('URLS=$('):INSTALL.index('# --- установка ')]
        else:
            code = UPDATE[UPDATE.index('ver_cmp()'):UPDATE.index('fetch_tool()')] + setup
            code += UPDATE[UPDATE.index('json_safe()'):UPDATE.index('latest_tag()')]
            code += UPDATE[UPDATE.index('do_apply()'):UPDATE.index('\tcd "$dir" || exit 1')]
            code = code.replace('exec >> "$LOG" 2>&1', ':')
            code += '\n}\ndo_apply\n'
        return run_sh('exec 3>&1\n' + code + '\ncat "$D/downloads" >&3\n')

    def test_stale_translation(self):
        for target in ('install', 'update'):
            for ext in ('apk', 'ipk'):
                with self.subTest(target=target, ext=ext):
                    result = self.release(target, ext, 'stale')
                    self.assertEqual(result.returncode, 0, result)
                    self.assertIn(b'dfcc551', result.stdout)
                    self.assertNotIn(b'ff8a1ea', result.stdout)

    def test_language_catalog(self):
        code = INSTALL[:INSTALL.index('fetch() {')]
        for lang, needle in (('ru', 'Определяю последнюю'), ('en', 'Determining the latest')):
            with self.subTest(lang=lang):
                result = run_sh(code + f'\nCDLANG={lang}\nL latest\n')
                self.assertEqual(result.returncode, 0, result)
                self.assertIn(needle.encode('utf-8'), result.stdout)

    def test_no_i18n(self):
        for ext in ('apk', 'ipk'):
            with self.subTest(ext=ext):
                base = self.release('install', ext, 'extra')
                self.assertEqual(base.returncode, 0, base)
                self.assertIn(b'luci-i18n-client-devices-ru', base.stdout)
                skipped = self.release('install', ext, 'extra', inject='NO_I18N=1\n')
                self.assertEqual(skipped.returncode, 0, skipped)
                self.assertNotIn(b'luci-i18n-client-devices-ru', skipped.stdout)

    def test_package_selection(self):
        for target in ('install', 'update'):
            for ext in ('apk', 'ipk'):
                with self.subTest(target=target, ext=ext):
                    result = self.release(target, ext, 'extra')
                    self.assertEqual(result.returncode, 0, result)
                    downloads = result.stdout.splitlines()
                    self.assertTrue(any(f.startswith(b'luci-i18n-client-devices-ru') for f in downloads))
                    self.assertFalse(any(f.startswith((b'other', b'client-devices-debug')) for f in downloads))

    def test_chmod_failure(self):
        code = UPDATE[UPDATE.index('prepare_rundir()'):UPDATE.index('write_status()')]
        result = run_sh(code + """
RUN_DIR=$(mktemp -d) || exit 2
trap 'rmdir "$RUN_DIR"' EXIT
dir_owner() { echo root; }
chmod() { return 1; }
prepare_rundir
""")
        self.assertEqual(result.returncode, 1, result)

    def test_checksums(self):
        for target in ('install', 'update'):
            for ext in ('apk', 'ipk'):
                for mode in ('valid', 'missing', 'duplicate'):
                    with self.subTest(target=target, ext=ext, mode=mode):
                        result = self.release(target, ext, mode)
                        self.assertEqual(result.returncode, 0 if mode == 'valid' else 1, result)


if __name__ == '__main__':
    unittest.main()
