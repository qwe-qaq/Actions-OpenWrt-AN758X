import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
from package_policy import USB_PROFILES, NO_USB_PROFILES, USB_ONLY, configure
from device_profiles import PROFILES


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, ROOT / 'scripts' / file)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class PolicyTests(unittest.TestCase):
    def test_every_multi_device_has_explicit_usb_inclusion_or_exclusion(self):
        module = load('merge_policy', 'make-multiprofile-config.py')
        import subprocess
        for soc, profiles in PROFILES.items():
            with tempfile.TemporaryDirectory() as tmp:
                dest = Path(tmp) / '.config'
                subprocess.run([sys.executable, str(ROOT / 'scripts/make-multiprofile-config.py'),
                                soc, '--configs', str(ROOT / 'configs'), '--output', str(dest)],
                               check=True, capture_output=True)
                cfg = module.parse(dest)
                configure(cfg)  # Same final policy pass as diy-part2.
                for profile in profiles:
                    self.assertIn(profile, USB_PROFILES | NO_USB_PROFILES)
                    tokens = cfg[f'CONFIG_TARGET_DEVICE_PACKAGES_airoha_{soc}_DEVICE_{profile}'].strip('"').split()
                    for pkg in USB_ONLY:
                        if profile in USB_PROFILES:
                            self.assertIn(pkg, tokens)
                            self.assertNotIn('-' + pkg, tokens)
                        else:
                            self.assertNotIn(pkg, tokens)
                            self.assertIn('-' + pkg, tokens)
                for pkg in ('luci-app-wolultra', 'luci-app-tailscale'):
                    self.assertEqual(cfg['CONFIG_PACKAGE_' + pkg], 'y')
                self.assertEqual(cfg['CONFIG_PACKAGE_luci-app-homeproxy'], 'n')

    def test_non_usb_single_and_idempotence(self):
        cfg = {'CONFIG_TARGET_airoha_an7581': 'y',
               'CONFIG_TARGET_DEVICE_airoha_an7581_DEVICE_gemtek_xg2010g': 'y',
               'CONFIG_PACKAGE_luci-app-homeproxy': 'y',
               'CONFIG_PACKAGE_luci-app-squishybird': 'y'}
        configure(cfg)
        for pkg in USB_ONLY | {'luci-app-homeproxy', 'luci-app-squishybird'}:
            self.assertEqual(cfg['CONFIG_PACKAGE_' + pkg], 'n')
        before = dict(cfg)
        configure(cfg)
        self.assertEqual(cfg, before)

    def test_release_uses_real_source_revision_kernel_and_device_plugins(self):
        release = load('release_info', 'release-build-info.py')
        with tempfile.TemporaryDirectory() as tmp:
            images = Path(tmp)
            (images / 'device-usb.manifest').write_text('kernel - 6.18.60~test\nluci-app-wolultra - 1\nluci-app-diskmanager - 2\n')
            (images / 'device-no-usb.manifest').write_text('kernel - 6.18.60~test\nluci-app-tailscale - 3\n')
            with patch.object(release, 'git', side_effect=['https://github.com/pbs05/ponwrt.git', 'a' * 40]):
                text = release.describe(images, images, 'an7581', 'AIROHA-AN7581', 'master')
            self.assertIn('提交：' + 'a' * 40, text)
            self.assertIn('内核版本：6.18.60', text)
            self.assertIn('device-no-usb.manifest', text)
            self.assertIn('luci-app-wolultra', text)
            self.assertNotIn('VIKINGYFY/immortalwrt', text)

    def test_manifest_guard_rejects_missing_app_and_usb_leak(self):
        verify = load('verify_firmware', 'verify-firmware-packages.py').verify
        from package_policy import choices
        with tempfile.TemporaryDirectory() as tmp:
            images = Path(tmp)
            for soc in PROFILES:
                for profile in PROFILES[soc]:
                    pkgs = [p + ' - 1' for p, v in choices(profile).items() if v == 'y']
                    (images / ('openwrt-airoha-' + soc + '-' + profile + '.manifest')).write_text('\n'.join(pkgs))
                verify(images, soc)
            victim = images / 'openwrt-airoha-an7581-gemtek_xg2010g.manifest'
            victim.write_text(victim.read_text().replace('luci-app-tailscale - 1', 'kmod-usb-wdm - 1'))
            with self.assertRaisesRegex(ValueError, 'gemtek_xg2010g'):
                verify(images, 'an7581')


if __name__ == '__main__':
    unittest.main()
