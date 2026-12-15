#!/usr/bin/env python3
"""Check installed per-device manifests before publishing the full bundle."""
import argparse
from pathlib import Path
import runpy
from device_profiles import PROFILES
from package_policy import choices

read_manifest = runpy.run_path(str(Path(__file__).with_name('release-build-info.py')))['read_manifest']


def verify(images, soc):
    errors = []
    for profile in PROFILES[soc]:
        manifests = list(images.glob('*-' + profile + '.manifest'))
        if len(manifests) != 1:
            errors.append(profile + ': expected exactly one device manifest')
            continue
        installed = read_manifest(manifests[0])
        for package, value in choices(profile).items():
            if (package in installed) != (value == 'y'):
                errors.append(f'{profile}: {package} expected {value}')
        for package in installed:
            if 'squishy' in package.lower():
                errors.append(profile + ': unwanted game ' + package)
    if errors:
        raise ValueError('Firmware package policy failed:\n' + '\n'.join(errors))
    print('All device manifests satisfy WOL/Tailscale, removed UI and USB package policy')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('soc', choices=PROFILES)
    parser.add_argument('--images', required=True, type=Path)
    args = parser.parse_args()
    verify(args.images, args.soc)
