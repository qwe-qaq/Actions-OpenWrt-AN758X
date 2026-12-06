#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# fixup-after-defconfig.sh  v2（诊断型，替代 v1 的「硬写 .config」）
#
# v1 的问题：配置符号 0 条时，往 .config 追加 CONFIG_PACKAGE_xxx=y
#   只能骗过 Validate configuration 的 grep -qx，make 编不出 .apk，
#   apk world 依旧失败。截图里「元数据记录 1 条 / 配置符号 0 条」就是这种情形。
#
# v2 的规则：
#   符号已注册(>=1) 且被 defconfig 写成 not set → 补 =y（合法）
#   符号未注册(0)                              → 直接报错，提示先清 tmp 重建元数据
#
# 用法：在 Validate configuration 里，bash scripts/defconfig.sh 之后调用
#   bash scripts/fixup-after-defconfig.sh "$PWD"
set -uo pipefail
cd "${1:-$PWD}"

PKGS="fitblk kmod-regulator-userspace-consumer"
FATAL=0

for p in $PKGS; do
  NSYM=$(grep -c "^config PACKAGE_${p}$" tmp/.config-package.in 2>/dev/null || echo 0)
  VAL=$(grep -E "^CONFIG_PACKAGE_${p}=" .config 2>/dev/null | head -1)

  if [ -n "$VAL" ]; then
    echo "✅ ${p}: ${VAL}"
    continue
  fi

  if [ "$NSYM" -eq 0 ]; then
    echo "::error::${p} 在 tmp/.config-package.in 里没有配置符号（元数据未生成/陈旧）"
    echo "   .packageinfo 记录: $(grep -c "^Package: ${p}$" tmp/.packageinfo 2>/dev/null || echo 0) 条"
    echo "   修法: defconfig 之前删 tmp/.packageinfo tmp/.config-package.in tmp/.targetinfo 再重跑"
    echo "   此时往 .config 补 =y 无效：defconfig 会把它丢成 '# ... is not set'"
    FATAL=1
    continue
  fi

  printf 'CONFIG_PACKAGE_%s=y\n' "$p" >> .config
  echo "⚠ ${p}: 符号存在但被 defconfig 置为 not set，已补写 =y"
done

# 带行内注释的必需包行会让 grep -qx 失效，顺手拦一下
if grep -nE '^CONFIG_PACKAGE_(fitblk|kmod-regulator-userspace-consumer)=[ym][[:space:]]+#' .config; then
  echo "::error::.config 里存在带行内注释的必需包行，请清理"
  FATAL=1
fi

exit "$FATAL"
