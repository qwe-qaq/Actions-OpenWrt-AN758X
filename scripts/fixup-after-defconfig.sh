#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# fixup-after-defconfig.sh —— defconfig 之后、设备包校验之前调用
#
# 背景：run 47664274665 里 8 个机型的 configs/*.config 明明写了
#   CONFIG_PACKAGE_fitblk=y，make defconfig 仍把该符号静默剔除，
#   校验报「DEVICE_PACKAGES 有包没被选中」，apk world 随之挂掉。
#   OpenWrt 的 Kconfig 对「依赖缺失 / 行内注释」的包会直接丢弃用户值。
#
# 做法：直接补写 .config，不再跑 defconfig（重跑会再删一次）。
# 只补缺失项；已是 =y / =m 的不动。补完即可通过 Validate configuration
# 的 grep -qx 校验，make 也会把包编出来生成 .apk。
set -euo pipefail
cd "${1:-$PWD}"

# 按机型 DEVICE_PACKAGES 实际需要增删；当前 AN758x 全系就是这两个
PKGS="fitblk kmod-regulator-userspace-consumer"

for p in $PKGS; do
  if grep -qx "CONFIG_PACKAGE_${p}=y" .config || \
     grep -qx "CONFIG_PACKAGE_${p}=m" .config; then
    echo "✅ CONFIG_PACKAGE_${p} 已在 .config"
    continue
  fi
  printf 'CONFIG_PACKAGE_%s=y\n' "$p" >> .config
  echo "⚠ defconfig 剔除了 ${p}，已兜底补写 CONFIG_PACKAGE_${p}=y"
done

# 顺手确认 .config 里没有带行内注释的残留（会让 grep -qx 失效）
if grep -nE '^CONFIG_PACKAGE_(fitblk|kmod-regulator-userspace-consumer)=[ym][[:space:]]+#' .config; then
  echo "::error::.config 里存在带行内注释的必需包行，请清理"
  exit 1
fi
