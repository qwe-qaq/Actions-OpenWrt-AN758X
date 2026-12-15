#!/usr/bin/env bash
set -euo pipefail
missing=0
for p in luci-app-openclash luci-app-nikki luci-app-momo luci-app-onu airoha-pond airoha-ponctl airoha-pon-debug luci-app-wolultra luci-app-tailscale; do
  if ! grep -qx "CONFIG_PACKAGE_${p}=y" .config; then
    echo "::error::Required package missing after defconfig: $p"
    missing=1
  fi
done
python3 "${GITHUB_WORKSPACE:?}/scripts/package_policy.py" --check || missing=1
exit "$missing"
