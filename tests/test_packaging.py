"""Exercise the SDK artifact collector without an OpenWrt build."""
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
COLLECT = ROOT / 'scripts/collect-packages.sh'


class PackagingTest(unittest.TestCase):
    def test_collection(self):
        for ext, suffix, translation in [
            ('apk', '-1.2.2-r1.apk', '-26.361.74213~dfcc551.apk'),
            ('ipk', '_1.2.2-r1_all.ipk', '_26.361.74213~dfcc551_all.ipk'),
        ]:
            with self.subTest(ext=ext), tempfile.TemporaryDirectory() as work:
                src = Path(work) / 'bin/packages/feed'
                src.mkdir(parents=True)
                packages = ['client-devices', 'luci-app-client-devices', 'luci-i18n-client-devices-ru']
                for name in packages:
                    (src / (name + (translation if name == packages[-1] else suffix))).write_bytes(name.encode())
                (src / ('client-devices-debug' + suffix)).touch()
                cmd = ['sh', '-c', 'exec bash "$@"', 'test', COLLECT.as_posix(), ext, '1.2.2-r1']
                result = subprocess.run(cmd, cwd=work, capture_output=True)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual({f.name: f.read_bytes() for f in (Path(work) / 'dist').iterdir()},
                                 {name + suffix: name.encode() for name in packages})
                (src / (packages[-1] + suffix)).touch()
                self.assertNotEqual(subprocess.run(cmd, cwd=work, capture_output=True).returncode, 0)


if __name__ == '__main__':
    unittest.main()
