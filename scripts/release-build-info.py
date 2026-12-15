#!/usr/bin/env python3
"""Describe actual source and installed packages, shared by both release flows."""
import argparse
from pathlib import Path
import re
import subprocess


def git(root, *args):
    return subprocess.check_output(['git', '-C', str(root), *args], text=True).strip()


def read_manifest(path):
    return dict(m.groups() for line in path.read_text(encoding='utf-8').splitlines()
                if (m := re.fullmatch(r'(\S+)\s+-\s+(.+)', line.strip())))


def describe(source, images, soc, label, branch):
    manifests = sorted(images.glob('*.manifest'))
    if not manifests:
        raise ValueError('No firmware manifest: cannot report installed plugins/kernel')
    packages = {p.name: read_manifest(p) for p in manifests}
    plugins = sorted({name for pkgs in packages.values() for name in pkgs
                      if name.startswith(('luci-app-', 'luci-theme-'))})
    kernels = sorted({m[0] for pkgs in packages.values()
                      if (m := re.findall(r'^\d+\.\d+(?:\.\d+)?', pkgs.get('kernel', '')))})
    lines = [
        '源码：' + git(source, 'remote', 'get-url', 'origin'),
        '分支：' + branch, '提交：' + git(source, 'rev-parse', 'HEAD'), '',
        '配置：' + label, '平台：airoha', '子平台：' + soc, '',
        '登录地址：192.168.1.1', '登录密码：无（首次启动后请设置密码）',
        '以上为本项目全新刷写的默认值；保留配置升级时沿用设备现有设置。', '',
        ('WIFI名称：不适用（此平台所选设备无 Wi-Fi）' if soc == 'an7583' else
         'WIFI名称：由各机型源码及首次启动配置生成，不统一预设 OWRT'),
        ('WIFI密码：不适用' if soc == 'an7583' else
         'WIFI密码：遵循设备首次启动配置；无线可能默认关闭，请在 LuCI 中检查并设置'), '',
        '内核版本：' + (' / '.join(kernels) or '清单未提供内核版本'),
        '插件列表（实际产物清单的并集，各机型可能不同）：', ' '.join(plugins), '',
        '<details><summary>逐机型插件清单</summary>', '',
    ]
    for name, pkgs in packages.items():
        lines += ['**' + name + '**', '', ' '.join(sorted(p for p in pkgs
                  if p.startswith(('luci-app-', 'luci-theme-')))), '']
    lines += ['</details>', '',
              'Zashboard：本次构建内置完整面板及字体，路径 `/etc/nikki/run/ui/zashboard/`。', '']
    return '\n'.join(lines)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', required=True, type=Path)
    parser.add_argument('--images', required=True, type=Path)
    parser.add_argument('--soc', required=True)
    parser.add_argument('--label', required=True)
    parser.add_argument('--branch', required=True)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    args.output.write_text(describe(args.source, args.images, args.soc, args.label, args.branch),
                           encoding='utf-8')
