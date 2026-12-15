#!/usr/bin/env python3
"""Shared package choices for individual and multi-profile firmware."""
import re

# External USB is enabled by these pbs05/ponwrt board definitions/DTS.
# USB PCS used for Ethernet SerDes is not an external USB host port.
USB_PROFILES = {
    'fiberhome_hg5585f-ct', 'fiberhome_hg5585f-cu',
    'fiberhome_hg5585f-ct-usb-sfp', 'fiberhome_hg5585f-cu-usb-sfp',
    'h3c_hm2004-du', 'nokia_xg-040g-md-ubi',
    'nokia_xg-040g-md-ubi-usb-sfp', 'znxt_zn515xg-d',
    'nokia_xg-040g-mf', 'nokia_xg-040g-mf-ubi',
}
NO_USB_PROFILES = {
    'fiberhome_hg5382a', 'gemtek_w1700k-ubi', 'gemtek_xg2010g',
    'nokia_xg-040g-tf-ubi', 'unionman_ung00a', 'znxt_zn504xg-d',
}
REQUIRED = {'luci-app-wolultra', 'luci-app-tailscale'}
HUAWEI_USB = {
    'kmod-usb-net', 'kmod-usb-net-rndis', 'kmod-usb-net-cdc-ether',
    'kmod-usb-net-cdc-ncm', 'kmod-usb-net-huawei-cdc-ncm', 'kmod-usb-wdm',
}
USB_ONLY = HUAWEI_USB | {'luci-app-diskmanager'}
REMOVED = {
    'luci-app-homeproxy', 'luci-i18n-homeproxy-zh-cn',
    'luci-app-squishybird', 'luci-app-squishy-bird',
    'luci-app-squishy',
    # Use one disk UI, not several overlapping frontends.
    'luci-app-diskman', 'luci-app-mini-diskmanager',
}


def choices(profile):
    result = {p: 'n' for p in REMOVED}
    result.update({p: 'y' for p in REQUIRED})
    if profile in USB_PROFILES | NO_USB_PROFILES:
        result.update({p: 'y' if profile in USB_PROFILES else 'n' for p in USB_ONLY})
        if profile in NO_USB_PROFILES:
            result['luci-i18n-diskmanager-zh-cn'] = 'n'
    return result


def apply_profile(cfg, profile):
    policy = choices(profile)
    cfg.update({'CONFIG_PACKAGE_' + p: v for p, v in policy.items()})
    for key in list(cfg):
        if key.startswith('CONFIG_TARGET_DEVICE_PACKAGES_'):
            tokens = cfg[key].strip('"').split()
            tokens = [t for t in tokens if t.lstrip('-') not in policy]
            tokens += ['-' + p for p, v in sorted(policy.items()) if v == 'n']
            cfg[key] = '"' + ' '.join(tokens) + '"'


def selected_profiles(cfg):
    return [m[1] for k, v in cfg.items() if v == 'y'
            and (m := re.fullmatch(r'CONFIG_TARGET_DEVICE_airoha_an758[13]_DEVICE_(.+)', k))]


def configure(cfg):
    from device_profiles import PROFILES
    profiles = selected_profiles(cfg)
    if not profiles:
        profiles = [p for soc, names in PROFILES.items()
                    if cfg.get('CONFIG_TARGET_airoha_' + soc) == 'y' for p in names]
    if not profiles:
        raise ValueError('Cannot determine Airoha profiles for package policy')
    policies = {p: choices(p) for p in profiles}
    # Some feeds rename the demo game package. Identify it by its indexed title,
    # not by "bird" alone (BIRD is also a real routing daemon).
    from pathlib import Path
    index = Path('tmp/.packageinfo')
    discovered = {k[len('CONFIG_PACKAGE_'):] for k in cfg
                  if k.startswith('CONFIG_PACKAGE_') and 'squishy' in k.lower()}
    if index.is_file():
        for block in index.read_text(encoding='utf-8', errors='replace').split('\n\n'):
            if re.search(r'squishy[\s_-]*bird', block, re.I):
                discovered.update(re.findall(r'^Package:\s*(\S+)', block, re.M))
    for policy in policies.values():
        policy.update({p: 'n' for p in discovered})
    packages = set().union(*(p.keys() for p in policies.values()))
    for package in packages:
        values = [p.get(package) for p in policies.values()]
        if None in values:
            continue  # Unknown hardware keeps its existing USB selection.
        cfg['CONFIG_PACKAGE_' + package] = ('y' if all(v == 'y' for v in values)
                                           else 'm' if 'y' in values else 'n')
    for profile, policy in policies.items():
        soc = next((s for s, names in PROFILES.items() if profile in names), None)
        if not soc:
            soc = next(s for s in PROFILES if cfg.get('CONFIG_TARGET_airoha_' + s) == 'y')
        key = f'CONFIG_TARGET_DEVICE_PACKAGES_airoha_{soc}_DEVICE_{profile}'
        tokens = [t for t in cfg.get(key, '""').strip('"').split()
                  if t.lstrip('-') not in policy]
        tokens += [('-' if v == 'n' else '') + p for p, v in sorted(policy.items())]
        cfg[key] = '"' + ' '.join(tokens) + '"'


if __name__ == '__main__':
    import argparse
    from pathlib import Path
    import runpy
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--config', type=Path, default=Path('.config'))
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    helpers = runpy.run_path(str(Path(__file__).with_name('make-multiprofile-config.py')))
    cfg = helpers['parse'](args.config)
    if args.check:
        expected = dict(cfg)
        configure(expected)
        missing = [k for k, v in expected.items() if k.startswith('CONFIG_PACKAGE_')
                   and v in {'y', 'm'} and cfg.get(k) not in ({'y'} if v == 'y' else {'y', 'm'})]
        forbidden = [k for k, v in cfg.items() if k.startswith('CONFIG_PACKAGE_')
                     and expected.get(k) == 'n' and v == 'y']
        if missing or forbidden:
            raise SystemExit('Package policy mismatch after defconfig: ' + ', '.join(missing + forbidden))
        print('Required WOL/Tailscale and per-device USB package symbols verified')
    else:
        configure(cfg)
        # Preserve unrelated original settings and append only changed policy keys.
        original = helpers['parse'](args.config)
        changed = {k: v for k, v in cfg.items() if original.get(k) != v}
        lines = [line for line in args.config.read_text(encoding='utf-8').splitlines()
                 if not any(line.startswith(k + '=') or line.startswith('# ' + k + ' is not set')
                            for k in changed)]
        lines += [helpers['emit'](k, v) for k, v in sorted(changed.items())]
        args.config.write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
