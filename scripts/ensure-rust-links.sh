#!/usr/bin/env bash
# =============================================================
# ensure-rust-links.sh —— 编译前复核 / 补齐 $(CARGO) 与 $(RUSTC) 的入口
#
#   背景（run #457 / #458）：新 Rust 布局下 include/rust-values.mk 定义
#     CONFIG_USE_RUST_TOOLCHAIN=y  → CARGO:=$(STAGING_DIR_HOST)/bin/cargo
#     否则                        → CARGO:=$(STAGING_DIR)/host/bin/cargo
#   前者是 staging_dir/host/bin，后者是 staging_dir/target-*/host/bin。
#   缓存命中时 `Build tools & toolchain` 被跳过，tools/rust 的 Host/Install
#   不会来补入口；prepare-rust.sh 若中途 bail（软失败 exit 0）也补不到，
#   于是编到 airoha-ponctl 时 make 执行不存在的 $(CARGO) → Error 127，
#   白烧 35 分钟才在 Annotations 里看到一行 command not found。
#
#   本脚本只做一件事：把 runner rustup 工具链（或系统 rustc）的
#   cargo / rustc / rustdoc 软链接落到上述两种可能路径，并硬校验可执行。
#   幂等、不联网、不依赖 prepare-rust.sh 是否走完；失败立刻带 ::error:: 退出。
#
#   用法: bash ensure-rust-links.sh <openwrt_dir>
# =============================================================

set -uo pipefail

OW="${1:-$PWD}"
cd "$OW" || { echo "::error::无法进入 $OW"; exit 1; }

# ---------------------------------------------------------------
# 1. 定位一个真实可用的 Rust sysroot（不放过 rustup 不在 PATH 的情况）
# ---------------------------------------------------------------
ROOT=""
RUSTUP=$(command -v rustup || true)
if [ -z "$RUSTUP" ]; then
  for c in "$HOME/.cargo/bin/rustup" /usr/bin/rustup /usr/local/bin/rustup; do
    [ -x "$c" ] && { RUSTUP="$c"; break; }
  done
fi
if [ -n "$RUSTUP" ]; then
  TC=$("$RUSTUP" show active-toolchain 2>/dev/null | awk '{print $1}')
  [ -n "$TC" ] || TC=stable
  ROOT=$("$RUSTUP" run "$TC" rustc --print sysroot 2>/dev/null || true)
fi
if [ -z "$ROOT" ]; then
  RC=$(command -v rustc || true)
  [ -n "$RC" ] && ROOT=$(cd -- "$(dirname -- "$RC")/.." && pwd 2>/dev/null || true)
fi

if [ -z "$ROOT" ] || [ ! -x "$ROOT/bin/rustc" ] || [ ! -x "$ROOT/bin/cargo" ]; then
  echo "::error::找不到可用的 rustc/cargo（rustup=${RUSTUP:-无}, sysroot=${ROOT:-无}），无法补齐 \$(CARGO) 入口"
  echo "       新布局由主仓预编译 Rust 机制接管，但缓存命中时 tools/install 被跳过；"
  echo "       请确认 runner 上 rustup 可用，或把 prebuilt_host 设为 false 走源码自举"
  exit 1
fi
echo "Rust sysroot: $ROOT"
echo "rustc: $("$ROOT/bin/rustc" --version 2>&1 | head -1)"

# ---------------------------------------------------------------
# 2. 两套可能路径都补齐（ln -sfn 会覆盖缓存里的悬空链接）
# ---------------------------------------------------------------
DIRS="$PWD/staging_dir/host/bin"
for d in "$PWD"/staging_dir/target-*; do
  [ -d "$d" ] && DIRS="$DIRS $d/host/bin"
done

for d in $DIRS; do
  mkdir -p "$d"
  for t in cargo rustc rustdoc; do
    [ -x "$ROOT/bin/$t" ] && ln -sfn "$ROOT/bin/$t" "$d/$t"
  done
  printf '  %s: ' "${d#$PWD/}"
  for t in cargo rustc rustdoc; do
    printf '%s→%s ' "$t" "$(readlink "$d/$t" 2>/dev/null || echo 缺失)"
  done
  printf '\n'
done

# ---------------------------------------------------------------
# 3. 硬校验：cargo/rustc 必须真的可执行，否则提前 2 秒失败
# ---------------------------------------------------------------
BAD=""
for d in $DIRS; do
  for t in cargo rustc; do
    [ -x "$d/$t" ] || BAD="$BAD ${d#$PWD/}/$t"
  done
done
if [ -n "$BAD" ]; then
  echo "::error::以下 Rust 入口仍不可执行:$BAD"
  exit 1
fi
# ---------------------------------------------------------------
# 4. 顺带硬检查旧 include 残留（run 51486798734 的教训）
#    diy-part1.sh 末尾的全树改写若没跑到（比如被包进只在两个 FTTR 机型
#    执行的条件块），make 解析阶段会在 12 分钟后才报
#      No rule to make target '.../feeds/packages/lang/rust/rust-package.mk'
#    这里 2 秒拦下来，Annotations 直接给出是哪些文件没改。
# ---------------------------------------------------------------
OLD_RUST_MK='$(TOPDIR)/feeds/packages/lang/rust/rust-package.mk'
INC_SCAN=""
for d in "$PWD/package/custom" "$PWD/feeds"; do [ -d "$d" ] && INC_SCAN="$INC_SCAN $d"; done
if [ -n "$INC_SCAN" ]; then
  STALE=$(find -L $INC_SCAN -type f \( -name Makefile -o -name '*.mk' \) \
            -exec grep -lF "$OLD_RUST_MK" {} + 2>/dev/null | sort -u || true)
  if [ -n "$STALE" ]; then
    echo "::error::以下 Makefile 仍 include 旧 rust 路径（make 会报 No rule to make target）:"
    printf '%s\n' "$STALE" | sed "s|^$PWD/|  |"
    echo "       diy-part1.sh 末尾的『Rust include 全树改写』应对所有 PROFILE 生效，检查它是否被条件块包住"
    exit 1
  fi
fi

echo "✅ Rust 入口复核通过：\$(CARGO) 两种可能路径均已覆盖，旧 include 无残留"

# 顺带把结论写进报告，随 build-logs artifact 上传
if [ -n "${GITHUB_WORKSPACE:-}" ] && [ -d "$GITHUB_WORKSPACE/build-logs" ]; then
  {
    echo "===== Rust 入口复核（编译前）====="
    echo "sysroot: $ROOT"
    echo "rustc: $("$ROOT/bin/rustc" --version 2>&1 | head -1)"
    echo "目录: $DIRS"
  } >> "$GITHUB_WORKSPACE/build-logs/rust-toolchain.txt" 2>/dev/null || true
fi

exit 0
