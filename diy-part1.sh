#!/bin/bash
# ================================================================
# diy-part1.sh —— 拉取可选插件到 package/custom
# 运行目录: ponwrt 源码根目录（feeds 装完之后、加载 .config 之前）
# 用法: 开关改 true，同时把 configs/<机型>.config 里对应的
#       "# CONFIG_PACKAGE_xxx is not set" 改成 "=y"
# ================================================================
echo "=========================================="
echo "拉取可选插件 (diy-part1.sh)"
echo "=========================================="
PKG_DIR="package/custom"
mkdir -p "$PKG_DIR"
# Required packages are fetched before prepare-tmpinfo.
bash "$GITHUB_WORKSPACE/scripts/fetch-required-packages.sh" || exit 1
# 本 CI 仓库根目录（脚本随 checkout 一起下来，workflow 用绝对路径调用）
# 预编译 / 本地维护的包放在 packages/ 下，由下面 ADD_XXEASYMESH 那段拷进 package/custom。
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
# ---------------------------------------------------------
# 插件开关
# ⚠ 关掉某个开关，defconfig 会把 config 里对应的 =y 静默剔除 —— 两处必须一起改。
# ⚠ 标「只用 feeds」的，是本体（mosdns/smartdns/xray-core/sing-box）feeds 已有
#   同名包；第三方源再拉一份会让索引出现两个同名 Package，行为不可预期。
#   故只拷 luci 前端，本体一律用 feeds 的。
# 温度不走插件：autocore 的 /sbin/tempinfo 提供（见 files/sbin/tempinfo）
# ---------------------------------------------------------
ADD_AIROHA_NPU=true # luci-app-airoha-npu：Airoha SoC 状态页（NPU/CPU/Frame Engine/PPE）
ADD_FLUENT=false        # luci-theme-fluent：Fluent 2 风格主题
ADD_FLUENT_LITE=false  # luci-theme-fluent-lite：轻量版（与 fluent 互斥，二选一）
ADD_FLUENT_DASH=false  # luci-mod-fluentdashboard：可选状态概览卡片
ADD_PASSWALL=false      # luci-app-passwall（只用 feeds 的依赖包）
ADD_OPENCLASH=false     # luci-app-openclash ⚠ 依赖 Ruby/Rust，编译极慢
ADD_MOSDNS=false        # luci-app-mosdns（本体只用 feeds 的 mosdns）
ADD_LUCKY=false         # luci-app-lucky（DDNS + socat）
ADD_TAILSCALE=false     # luci-app-tailscale（本体只用 feeds 的 tailscale）
ADD_OPENLIST=false      # luci-app-openlist2（alist/openlist 挂载）
ADD_SMARTDNS=false      # luci-app-smartdns（本体只用 feeds 的 smartdns）
ADD_EASYTIER=false      # luci-app-easytier（另需 kmod-tun + easytier 本体，Rust 编译较慢）
ADD_POWEROFF=false      # luci-app-poweroffdevice（关机）
ADD_OWQ_WOL=false       # luci-app-owq-wol（网络唤醒，依赖 etherwake）
ADD_WATCHDOG=false      # luci-app-watchdog（看门狗，包在子目录，需特殊处理）
ADD_TASKPLAN=false      # luci-app-taskplan（定时任务）
ADD_OAF=false           # luci-app-oaf（应用过滤，含内核模块，高风险）
ADD_LUCI_APP=true       # qwe-qaq/luci-app 仓库（monorepo）
                        #   ├─ luci-app-natmode     NAT 类型三选一（网络 → NAT 类型）
                        #   ├─ luci-app-pon-status  PON 光模块卡片（概览页「系统」下一格）
                        #   ├─ luci-app-igmpproxy    IGMP Proxy 组播代理 Web 界面
                        #   ├─ luci-app-ledpanel    面板 LED 控制（系统 → 面板 LED）
                        #   │  ★仅 an4475-g2 的 config =y：灯位是这块板的 PCA9555 脚位
                        #   └─ luci-app-fttr-bootsel 开机选 FTTR 开/关（系统 → fttr状态）
                        #      ★仅 h3c_hm2004-du 的 config =y：改写 U-Boot env 切 FIT 配置
ADD_XXEASYMESH=true    # XxEasyMesh：预编译 aarch64 守护进程 + LuCI 界面
                        #   源是本仓库 packages/xxeasymesh 与 packages/luci-app-xxeasymesh
                        #   （不走 git clone：上游只发 tar.gz，没有源码仓）
                        #   ⚠ 二进制 7.4 MiB，rootfs 会实打实变大，机型上装不下就关掉
# 以下开关可被环境变量覆盖（: ${VAR:=默认}）；选「不拉仓库」时 workflow 注入 ADD_FTTR=false
: "${ADD_FTTR:=true}"       # FTTR 全家桶总开关（下面的子开关都受它管）★H3C / AN4475 两平台共用
: "${ADD_FMCS:=true}"       # h3c-fmcs：Micro-OLT FPGA 内核驱动（kmod-h3c-fmcs）★仅 HM2004-DU
: "${ADD_FMCS_FW:=true}"    # h3c-fmcs-firmware：FPGA 比特流 FTTR_TOP.sbit ★仅 HM2004-DU
: "${ADD_FSL:=true}"        # fiberhome-fsl：AN4475 下行 PON 的 FSL 内核驱动（kmod-fiberhome-fsl）★仅 AN4475-G2
: "${ADD_FTTR_TOOLS:=true}" # openwrt-fttr：fttrd 控制器 + fttrctl（Rust 包）★两平台共用
: "${ADD_FTTR_LUCI:=true}"  # luci-app-fttr：界面包（公开 CI 生成的 package 分支）★两平台共用

# FTTR 后端按 PROFILE 二选一，共用同一个 openwrt-fttr feed：
#   h3c_hm2004-du       → H3C FPGA Micro-OLT（FMCS 驱动 + 比特流）
#   fiberhome_an4475-g2 → AN7581 SoC 内置下行 PON（FSL 独占 SPI 驱动，无 FPGA 固件）
# workflow 把 PROFILE 导出为环境变量，其余机型直接跳过，不白花 clone 时间。
# ⚠ 不能默认成某个机型：warm-cache.yml 也调本脚本却不设 PROFILE、也没有
#   仓库凭证，默认拉任一平台都会白花 clone 时间甚至认证失败。
FTTR_PROFILE="${PROFILE:-none}"

clone() {  # clone <url> <dir> [branch]
  local url="$1" dir="$2" br="$3"
  [ -d "$dir" ] && { echo "已存在，跳过: $dir"; return 0; }
  echo "--- git clone $url -> $dir ---"
  if [ -n "$br" ]; then
    git clone --depth 1 -b "$br" "$url" "$dir" 2>&1 | tail -3
  else
    git clone --depth 1 "$url" "$dir" 2>&1 | tail -3
  fi
  if [ -d "$dir" ]; then
    echo "✅ 克隆成功: $dir"
    return 0
  fi
  echo "::error::克隆失败: $url"
  return 1
}
# =========================================================
# qwe-qaq/luci-app —— monorepo，五个 LuCI 插件：
#   luci-app-natmode / luci-app-pon-status / luci-app-igmpproxy /
#   luci-app-ledpanel / luci-app-fttr-bootsel
# =========================================================
if [ "$ADD_LUCI_APP" = "true" ]; then
  LUCI_APP_URL="https://github.com/qwe-qaq/luci-app"
  LUCI_APP_TMP="$(mktemp -d)/luci-app"
  if ! clone "$LUCI_APP_URL" "$LUCI_APP_TMP" main; then
    echo "::error::qwe-qaq/luci-app 拉取失败，natmode / pon-status / igmpproxy / ledpanel / fttr-bootsel 会被 defconfig 剔除"
    exit 1
  fi
  for p in luci-app-natmode luci-app-pon-status luci-app-igmpproxy luci-app-ledpanel luci-app-fttr-bootsel; do
    if [ ! -f "$LUCI_APP_TMP/$p/Makefile" ]; then
      echo "::error::$LUCI_APP_TMP/$p/Makefile 不存在，包无法被索引"
      exit 1
    fi
    rm -rf "$PKG_DIR/$p"
    # Prefer the feed package when present; otherwise use the checked clone.
    if [ "$p" = luci-app-pon-status ] &&
       [ -f "feeds/pon_userspace/$p/Makefile" ]; then
      cp -a "feeds/pon_userspace/$p" "$PKG_DIR/" || exit 1
    else
      cp -a "$LUCI_APP_TMP/$p" "$PKG_DIR/" || exit 1
    fi
    if [ ! -f "$PKG_DIR/$p/Makefile" ]; then
      echo "::error::$p copy failed: destination Makefile is missing"
      exit 1
    fi
    echo "✅ 已拷贝: $p  (版本 $(grep -m1 '^PKG_VERSION' "$PKG_DIR/$p/Makefile" 2>/dev/null | sed 's/PKG_VERSION:=//'))"
  done
  rm -rf "$LUCI_APP_TMP"
fi

# =========================================================
# XxEasyMesh —— 预编译 aarch64 包（守护进程 + LuCI 界面）
#
# 上游只发 xxeasymesh-<ver>-aarch64.tar.gz，没有源码仓，所以这里不 clone：
# 解包后的内容随本仓库走（packages/xxeasymesh、packages/luci-app-xxeasymesh），
# 整目录拷进 package/custom。目录名即包名（luci.mk 用 $(notdir $(CURDIR))），不能改名。
# 对应 configs/*.config 里的 CONFIG_PACKAGE_xxeasymesh / luci-app-xxeasymesh =y。
# =========================================================
if [ "$ADD_XXEASYMESH" = "true" ]; then
  for p in xxeasymesh luci-app-xxeasymesh; do
    SRC="$REPO_DIR/packages/$p"
    if [ ! -f "$SRC/Makefile" ]; then
      echo "::error::$SRC/Makefile 不存在（仓库里没带 packages/$p？）"
      exit 1
    fi
    rm -rf "$PKG_DIR/$p"
    cp -a "$SRC" "$PKG_DIR/$p"
    echo "✅ 已拷贝: $p  (版本 $(grep -m1 '^PKG_VERSION' "$PKG_DIR/$p/Makefile" 2>/dev/null | sed 's/PKG_VERSION:=//'))"
  done

  # 预编译二进制是本包唯一的实体产物，缺了就是空壳包 —— 早点报错，别等镜像组装
  if [ ! -f "$PKG_DIR/xxeasymesh/src/xxeasymeshd" ]; then
    echo "::error::packages/xxeasymesh/src/xxeasymeshd 缺失，XxEasyMesh 装不进固件"
    exit 1
  fi
  echo "   xxeasymeshd: $(du -h "$PKG_DIR/xxeasymesh/src/xxeasymeshd" | cut -f1)"
fi

# =========================================================
# FTTR 后端 —— 按 PROFILE 二选一，源 LazuliKao/openwrt-fttr（公开仓库）
#
#   h3c_hm2004-du       : h3c-fmcs + h3c-fmcs-firmware + openwrt-fttr
#   fiberhome_an4475-g2 : fiberhome-fsl + openwrt-fttr
#
# ⚠ 必须用裸 URL：凭证由 workflow 的 GIT_ASKPASS 注入，拼 token 会被 clone 打进日志。
# ⚠ 该仓库是 feed 形态（根目录下每个子目录就是一个包）。用户态 Rust 包目录为
#   fttr/，拷进 package/custom 时统一改名 openwrt-fttr，保证索引包名与 config 的 =y
#   对得上；历史上游可能叫 fttr-tools / h3c-fttr-tools，故按候选名探测。
# ⚠ h3c-fmcs / fiberhome-fsl 是 KernelPackage，索引里分别是
#   kmod-h3c-fmcs / kmod-fiberhome-fsl（校验里由 pkgname_of 映射）。
# =========================================================
if [ "$ADD_FTTR" = "true" ] && { [ "$FTTR_PROFILE" = "h3c_hm2004-du" ] || [ "$FTTR_PROFILE" = "fiberhome_an4475-g2" ]; }; then
  case "$FTTR_PROFILE" in
    h3c_hm2004-du)
      # 仓库与分支由 workflow 注入（可指向私有镜像），本地手工跑时回退到公开仓库
      FTTR_FEED_URL="https://github.com/${PRIVATE_REPO:-LazuliKao/openwrt-fttr}"
      FTTR_FEED_BRANCH="${PRIVATE_REPO_BRANCH:-main}"
      ;;
    fiberhome_an4475-g2)
      # AN4475 不涉及私有镜像/凭证：固定走公开仓库，避免 workflow 的
      # PRIVATE_REPO（dispatch 触发时回退为 qwe-qaq/openwrt-fttr）把机型带偏。
      FTTR_FEED_URL="https://github.com/${FTTR_PUBLIC_REPO:-LazuliKao/openwrt-fttr}"
      FTTR_FEED_BRANCH="${FTTR_PUBLIC_REPO_BRANCH:-main}"
      ;;
  esac
  FTTR_FEED_TMP="$(mktemp -d)/openwrt-fttr"
  if ! clone "$FTTR_FEED_URL" "$FTTR_FEED_TMP" "$FTTR_FEED_BRANCH"; then
    echo "::error::openwrt-fttr 拉取失败：${FTTR_FEED_URL} (分支 ${FTTR_FEED_BRANCH})"
    echo "        ${FTTR_PROFILE} 的 FTTR 包会被 defconfig 剔除；luci-app-fttr 因依赖 +openwrt-fttr 也会被连带剔除"
    if [ "$FTTR_PROFILE" = "h3c_hm2004-du" ]; then
      echo "        私有仓库缺凭证=优先查 GitHub App（PRIVATE_SOURCE_APP_ID / PRIVATE_SOURCE_APP_PRIVATE_KEY，App 要装到该仓库且 Contents: Read-only），回退才看 Secret PRIVATE_REPO_TOKEN 是否有效（PAT 需对该仓库有 Contents 读权限）"
    fi
    exit 1
  fi

  # openwrt-fttr 硬 include 了 feeds/packages/lang/rust/rust-package.mk，
  # 这个文件不在的话 dump 直接失败、包静默不进索引。两个平台都要校验。
  if [ "$ADD_FTTR_TOOLS" = "true" ] && [ ! -f feeds/packages/lang/rust/rust-package.mk ]; then
    echo "::error::未找到 feeds/packages/lang/rust/rust-package.mk，openwrt-fttr 无法索引"
    echo "        确认 packages feed 已 update + install；或把 ADD_FTTR_TOOLS 置为 false"
    exit 1
  fi

  FTTR_TOOLS_SRC=""
  for cand in fttr fttr-tools h3c-fttr-tools openwrt-fttr; do
    if [ -f "$FTTR_FEED_TMP/$cand/Makefile" ]; then
      FTTR_TOOLS_SRC="$cand"
      break
    fi
  done
  if [ "$ADD_FTTR_TOOLS" = "true" ] && [ -z "$FTTR_TOOLS_SRC" ]; then
    echo "::error::openwrt-fttr 源目录未找到（依次试过 fttr / fttr-tools / h3c-fttr-tools / openwrt-fttr）"
    exit 1
  fi

  FTTR_FEED_PKGS=""
  if [ "$FTTR_PROFILE" = "h3c_hm2004-du" ]; then
    [ "$ADD_FMCS" = "true" ]       && FTTR_FEED_PKGS="$FTTR_FEED_PKGS h3c-fmcs"
    [ "$ADD_FTTR_TOOLS" = "true" ] && FTTR_FEED_PKGS="$FTTR_FEED_PKGS $FTTR_TOOLS_SRC"
    [ "$ADD_FMCS_FW" = "true" ]    && FTTR_FEED_PKGS="$FTTR_FEED_PKGS h3c-fmcs-firmware"
  else
    # AN4475：下行 PON 由 SoC 内置 + fiberhome-fsl 驱动承担，不需要 H3C FPGA 比特流。
    [ "$ADD_FSL" = "true" ]        && FTTR_FEED_PKGS="$FTTR_FEED_PKGS fiberhome-fsl"
    [ "$ADD_FTTR_TOOLS" = "true" ] && FTTR_FEED_PKGS="$FTTR_FEED_PKGS $FTTR_TOOLS_SRC"
    # 下面两个只为让 fttr/Makefile 里 +FTTR_PLATFORM_H3C_HM2004_DU:kmod-h3c-fmcs
    # 这类条件依赖在 package-metadata 里能解析到包。AN4475 的 config 不写它们 =y，
    # 不会进固件；缺了则 defconfig 可能报「依赖不存在」把整条 FTTR 剔掉。
    [ -d "$FTTR_FEED_TMP/h3c-fmcs" ]          && FTTR_FEED_PKGS="$FTTR_FEED_PKGS h3c-fmcs"
    [ -d "$FTTR_FEED_TMP/h3c-fmcs-firmware" ] && FTTR_FEED_PKGS="$FTTR_FEED_PKGS h3c-fmcs-firmware"
  fi

  for p in $FTTR_FEED_PKGS; do
    if [ ! -f "$FTTR_FEED_TMP/$p/Makefile" ]; then
      echo "::error::$FTTR_FEED_TMP/$p/Makefile 不存在（上游改结构了？）"
      exit 1
    fi
    # 源目录名可能与包名不同，统一落到与 CONFIG_PACKAGE_ 一致的目录名
    case "$p" in
      fttr|fttr-tools|h3c-fttr-tools|openwrt-fttr) dst="openwrt-fttr" ;;
      *) dst="$p" ;;
    esac
    rm -rf "$PKG_DIR/$dst"
    cp -a "$FTTR_FEED_TMP/$p" "$PKG_DIR/$dst"
    echo "✅ 已拷贝: $p → $dst  (版本 $(grep -m1 '^PKG_VERSION' "$PKG_DIR/$dst/Makefile" 2>/dev/null | sed 's/PKG_VERSION:=//'))"
  done
  rm -rf "$FTTR_FEED_TMP"
fi

# =========================================================
# luci-app-fttr —— FTTR 管理界面（网络 → FTTR）★H3C / AN4475 两平台共用
# 源 LazuliKao/luci-app-fttr 的 package 分支（CI 产物，前端 JS 随包提交，
# 编译期不联网、无 hash 失效问题）。后端 openwrt-fttr 由上面的 feed 提供。
# ⚠ 该分支 orphan + force-push（每次只 1 个 commit），必须 --depth 1 重拉。
# ⚠ 上游 Makefile 漏过 "# call BuildPackage" 标记行（2026-11 版已自带）。
#   scan.mk 用文本 grep 找它决定哪些 Makefile 进 FILELIST，缺了就不 DUMP、
#   不进 tmp/.packageinfo。故下方保留幂等补，上游修好后自动跳过。
# =========================================================
if [ "$ADD_FTTR" = "true" ] && [ "$ADD_FTTR_LUCI" = "true" ] && \
   { [ "$FTTR_PROFILE" = "h3c_hm2004-du" ] || [ "$FTTR_PROFILE" = "fiberhome_an4475-g2" ]; }; then
  # 用独立变量名，不与 workflow 里指向「源码仓 main 分支」的 FTTR_LUCI_* 冲突
  FTTR_PKG_REPO="${FTTR_PKG_REPO:-LazuliKao/luci-app-fttr}"
  FTTR_PKG_BRANCH="${FTTR_PKG_BRANCH:-package}"
  FTTR_TMP="$(mktemp -d)/fttr"
  if ! clone "https://github.com/${FTTR_PKG_REPO}" "$FTTR_TMP" "$FTTR_PKG_BRANCH"; then
    echo "::error::luci-app-fttr 的 ${FTTR_PKG_BRANCH} 分支拉取失败，config 里的 =y 会被 defconfig 剔除"
    exit 1
  fi
  # 分支根目录就该是完整包；顺手确认前端产物在，防止 CI 生成了空壳
  if [ ! -f "$FTTR_TMP/Makefile" ] || \
     [ ! -d "$FTTR_TMP/htdocs/luci-static/resources/view/fttr" ]; then
    echo "::error::$FTTR_TMP 不是完整 OpenWrt 包（缺 Makefile 或 htdocs/view/fttr）"
    exit 1
  fi

  rm -rf "$PKG_DIR/luci-app-fttr"
  cp -a "$FTTR_TMP" "$PKG_DIR/luci-app-fttr"
  rm -rf "$PKG_DIR/luci-app-fttr/.git"   # 别把克隆元数据带进源码树

  FTTR_MK="$PKG_DIR/luci-app-fttr/Makefile"
  if ! grep -qE 'call[[:space:]]+(Build/DefaultTargets|BuildPackage|BuildContainer|BuildCompose|KernelPackage)' "$FTTR_MK"; then
    printf '\n# call BuildPackage - OpenWrt buildroot signature\n' >> "$FTTR_MK"
    echo "⚠ 已补 BuildPackage 扫描标记（上游 package 分支 Makefile 缺失）"
  fi

  echo "✅ 已拷贝: luci-app-fttr (版本 $(grep -m1 '^PKG_VERSION' "$PKG_DIR/luci-app-fttr/Makefile" 2>/dev/null | sed 's/PKG_VERSION:=//'))"
  rm -rf "$FTTR_TMP"
fi

# --- Airoha SoC 状态页（NPU 卸载 / CPU 频率 / Frame Engine / PPE 流表）---
# 目录名决定包名（luci.mk: PKG_NAME ?= $(notdir ${CURDIR})），必须是
# luci-app-airoha-npu，否则 config 里的 CONFIG_PACKAGE_ 符号对不上。
# 源 Enceka/luci-app-airoha-npu v1.4.0（独立维护，自带 zh_Hans / es 翻译，
# po 主名已是 airoha-npu.po；根目录直接是包结构，无「根目录+同名子目录」坏结构）。
if [ "$ADD_AIROHA_NPU" = "true" ]; then
 if ! clone https://github.com/Enceka/luci-app-airoha-npu "$PKG_DIR/luci-app-airoha-npu" feature/qdma-cma-pool; then
 echo "::error::luci-app-airoha-npu 拉取失败，后续 defconfig 会静默剔除该包"
 exit 1
 fi
 if [ ! -f "$PKG_DIR/luci-app-airoha-npu/Makefile" ]; then
 echo "::error::$PKG_DIR/luci-app-airoha-npu/Makefile 不存在，包无法被索引"
 exit 1
 fi
 echo " 版本: $(grep -m1 '^PKG_VERSION' "$PKG_DIR/luci-app-airoha-npu/Makefile" 2>/dev/null)"

 # luci.mk 按 LUCI_BASENAME(=airoha-npu) 找 lmo，主名必须是 airoha-npu.po。
 # v1.4.0 已自带正确名字；这里只兼容上游旧版，并做存在性校验。
 PODIR="$PKG_DIR/luci-app-airoha-npu/po"
 for lang in zh_Hans es; do
   [ -d "$PODIR/$lang" ] || continue
   if [ -f "$PODIR/$lang/luci-app-airoha-npu.po" ] && \
      [ ! -f "$PODIR/$lang/airoha-npu.po" ]; then
     mv "$PODIR/$lang/luci-app-airoha-npu.po" "$PODIR/$lang/airoha-npu.po"
     echo "✅ po 改名($lang): luci-app-airoha-npu.po -> airoha-npu.po"
   fi
   if [ ! -f "$PODIR/$lang/airoha-npu.po" ]; then
     echo "::warning::$lang 缺 airoha-npu.po，该语言翻译不会生效"
   fi
 done
 echo " po/zh_Hans: $(ls -1 "$PODIR/zh_Hans/" 2>/dev/null | tr '\n' ' ')"
fi

# --- passwall ---
# 源已从 xiaorouji 迁到 Openwrt-Passwall（旧地址 404）。
# ⚠ 只拷 luci-app-passwall 子目录：同仓的 xray-core/sing-box 等全与 feeds 同名。
if [ "$ADD_PASSWALL" = "true" ]; then
  PW_TMP="$(mktemp -d)/pw"
  if clone https://github.com/Openwrt-Passwall/openwrt-passwall "$PW_TMP" main \
     && [ -f "$PW_TMP/luci-app-passwall/Makefile" ]; then
    rm -rf "$PKG_DIR/luci-app-passwall"
    cp -r "$PW_TMP/luci-app-passwall" "$PKG_DIR/"
    echo "✅ 已拷贝: luci-app-passwall"
  else
    echo "::error::luci-app-passwall 拉取失败或结构变化"
  fi
  rm -rf "$PW_TMP"
fi
# --- openclash ---
if [ "$ADD_OPENCLASH" = "true" ]; then
  echo "::warning::OpenClash 会触发 Ruby/Rust 编译，耗时极长"
  clone https://github.com/vernesong/OpenClash "$PKG_DIR/OpenClash" master
  mv "$PKG_DIR/OpenClash/luci-app-openclash" "$PKG_DIR/luci-app-openclash" 2>/dev/null
  rm -rf "$PKG_DIR/OpenClash"
fi
# --- mosdns ---
# ⚠ 只拷 luci-app-mosdns：仓库还带 mosdns 本体与 v2ray-geodata，均与 feeds 同名。
if [ "$ADD_MOSDNS" = "true" ]; then
  MD_TMP="$(mktemp -d)/mosdns"
  if clone https://github.com/sbwml/luci-app-mosdns "$MD_TMP" v5 \
     && [ -f "$MD_TMP/luci-app-mosdns/Makefile" ]; then
    rm -rf "$PKG_DIR/luci-app-mosdns" "$PKG_DIR/geo2txt"
    cp -r "$MD_TMP/luci-app-mosdns" "$PKG_DIR/"
    # geo2txt 是 luci-app-mosdns 的硬依赖（LUCI_DEPENDS 里 +geo2txt），
    # feeds 里没有同名包，必须一起拷进来，否则索引时报
    # "has a dependency on 'geo2txt', which does not exist"
    if [ -f "$MD_TMP/geo2txt/Makefile" ]; then
      cp -r "$MD_TMP/geo2txt" "$PKG_DIR/"
      echo "✅ 已拷贝: geo2txt（luci-app-mosdns 依赖）"
    else
      echo "::warning::mosdns 仓库里没有 geo2txt，luci-app-mosdns 会缺这个依赖"
    fi
    echo "✅ 已拷贝: luci-app-mosdns（本体用 feeds）"
  else
    echo "::error::luci-app-mosdns 拉取失败或结构变化"
  fi
  rm -rf "$MD_TMP"
fi
# --- lucky ---
if [ "$ADD_LUCKY" = "true" ]; then
  clone https://github.com/sirpdboy/luci-app-lucky "$PKG_DIR/luci-app-lucky" main
fi
# --- tailscale ---
if [ "$ADD_TAILSCALE" = "true" ]; then
  clone https://github.com/asvow/luci-app-tailscale "$PKG_DIR/luci-app-tailscale" main
fi
# --- openlist2 ---
if [ "$ADD_OPENLIST" = "true" ]; then
  clone https://github.com/sbwml/luci-app-openlist2 "$PKG_DIR/luci-app-openlist2" main
fi

# --- smartdns ---
# ⚠ 不拉 pymumu/smartdns 本体：与 feeds/packages/net/smartdns 同名。
if [ "$ADD_SMARTDNS" = "true" ]; then
  clone https://github.com/pymumu/luci-app-smartdns "$PKG_DIR/luci-app-smartdns" master
fi
# --- luci-theme-fluent ---
# ⚠ 包在仓库的 package/ 子目录下，不能直接 clone 到 package/custom，
#   必须把子目录拷出来，否则 buildroot 扫不到 Makefile
if [ "$ADD_FLUENT" = "true" ] || [ "$ADD_FLUENT_LITE" = "true" ] || [ "$ADD_FLUENT_DASH" = "true" ]; then
  FLUENT_TMP="$(mktemp -d)/fluent"
  clone https://github.com/LazuliKao/luci-theme-fluent "$FLUENT_TMP" main

  for p in luci-theme-fluent luci-theme-fluent-lite luci-mod-fluentdashboard; do
    case "$p" in
      luci-theme-fluent)        [ "$ADD_FLUENT" = "true" ] || continue ;;
      luci-theme-fluent-lite)   [ "$ADD_FLUENT_LITE" = "true" ] || continue ;;
      luci-mod-fluentdashboard) [ "$ADD_FLUENT_DASH" = "true" ] || continue ;;
    esac
    [ -d "$FLUENT_TMP/package/$p" ] || { echo "::error::$p 不存在"; continue; }
    rm -rf "$PKG_DIR/$p"
    cp -a "$FLUENT_TMP/package/$p" "$PKG_DIR/$p"
    echo "✅ 已拷贝: $p"
  done
  rm -rf "$FLUENT_TMP"
fi

if [ "$ADD_EASYTIER" = "true" ]; then
  clone https://github.com/EasyTier/luci-app-easytier "$PKG_DIR/luci-app-easytier" main
fi
if [ "$ADD_POWEROFF" = "true" ]; then
  clone https://github.com/sirpdboy/luci-app-poweroffdevice "$PKG_DIR/luci-app-poweroffdevice" master
fi
if [ "$ADD_OWQ_WOL" = "true" ]; then
  clone https://github.com/isalikai/luci-app-owq-wol "$PKG_DIR/luci-app-owq-wol" main
fi
if [ "$ADD_TASKPLAN" = "true" ]; then
  clone https://github.com/sirpdboy/luci-app-taskplan "$PKG_DIR/luci-app-taskplan" main
fi
# --- watchdog ---
# ⚠ 仓库是 monorepo：根目录无 Makefile，luci-app-watchdog/（前端）与
#   watchdog/（本体）是两个包，前者依赖 +watchdog，两个都要拷。
#   只拷前端时索引会报 "has a dependency on 'watchdog', which does not exist"。
if [ "$ADD_WATCHDOG" = "true" ]; then
  WD_TMP="$(mktemp -d)/wd"
  if clone https://github.com/sirpdboy/luci-app-watchdog "$WD_TMP" main; then
    for p in luci-app-watchdog watchdog; do
      [ -f "$WD_TMP/$p/Makefile" ] || { echo "::warning::$p 不存在（上游改结构了？）"; continue; }
      rm -rf "$PKG_DIR/$p"
      cp -r "$WD_TMP/$p" "$PKG_DIR/"
      echo "✅ 已拷贝: $p"
    done
  else
    echo "::error::luci-app-watchdog 拉取失败"
  fi
  rm -rf "$WD_TMP"
fi
if [ "$ADD_OAF" = "true" ]; then
  clone https://github.com/destan19/OpenAppFilter "$PKG_DIR/OpenAppFilter" master
  for p in luci-app-oaf open-app-filter oaf; do
    cp -r "$PKG_DIR/OpenAppFilter/$p" "$PKG_DIR/" 2>/dev/null
  done
  rm -rf "$PKG_DIR/OpenAppFilter"
fi
# ---------------------------------------------------------
# 校验：开关为 true 的包必须拉到，否则 defconfig 会静默剔除
# ---------------------------------------------------------
if [ "$ADD_AIROHA_NPU" = "true" ] && [ ! -d "$PKG_DIR/luci-app-airoha-npu" ]; then
  echo "::error::luci-app-airoha-npu 未拉到，config 里的 =y 会被 defconfig 剔除"
  exit 1
fi
# natmode / pon-status / igmpproxy 来自 qwe-qaq/luci-app（config 里也是 =y）
for p in luci-app-natmode luci-app-pon-status luci-app-igmpproxy; do
  if [ "$ADD_LUCI_APP" = "true" ] && [ ! -d "$PKG_DIR/$p" ]; then
    echo "::error::$p 未拉到，config 里的 =y 会被 defconfig 剔除"
    exit 1
  fi
done
# ---------------------------------------------------------
# 补回 libffi —— python3 的 _ctypes 硬性需要 ffi.h
# CPython 3.11 起删了 --with-system-ffi，_ctypes 永远 #include <ffi.h>，而
# ponwrt 与 immortalwrt/packages 的 libffi 目录都已不存在，编到 _ctypes.c 才报
# "ffi.h: No such file"。这里从 immortalwrt 基座取现成包定义（自带 InstallDev，
# 会把 ffi.h / libffi.pc 装进 staging_dir），再给 python3 补构建依赖。
# ⚠ 必须放在 prepare-tmpinfo 之前，目录才能被扫进索引、PKG_BUILD_DEPENDS 才生效。
# ---------------------------------------------------------
FFI_DIR="package/custom/libffi"
if [ ! -d "$FFI_DIR" ]; then
  echo "--- 补回 libffi（python3 _ctypes 依赖，源码树中缺失）---"
  mkdir -p "$FFI_DIR"
  if curl -fsSL --retry 3 --max-time 60 \
       https://raw.githubusercontent.com/immortalwrt/immortalwrt/master/package/libs/libffi/Makefile \
       -o "$FFI_DIR/Makefile"; then
    echo "✅ 已补回 libffi ($(grep -m1 '^PKG_VERSION' "$FFI_DIR/Makefile" 2>/dev/null))"
  else
    echo "::error::libffi 包定义下载失败 —— python3 的 _ctypes 会因缺 ffi.h 编译失败"
    rm -rf "$FFI_DIR"
  fi
else
  echo "已存在，跳过: $FFI_DIR"
fi

# python3 只声明了 libffi/host，target 侧没声明，补一条确保 libffi 先编译
PY3MK="feeds/packages/lang/python/python3/Makefile"
if [ -f "$PY3MK" ] && ! grep -q 'PKG_BUILD_DEPENDS:=bluez libffi' "$PY3MK"; then
  sed -i 's|^PKG_BUILD_DEPENDS:=bluez|PKG_BUILD_DEPENDS:=bluez libffi|' "$PY3MK"
  echo "✅ python3 已补 libffi 构建依赖（PKG_BUILD_DEPENDS，保证先编 libffi）"
fi

# ---------------------------------------------------------
# 清理重复嵌套目录：根目录一份 + 同名子目录又一份时，feeds 会把两层都当独立包，
# 内层 dump 失败会中断整个 custom feed 的索引，导致所有包符号都不存在。
# ---------------------------------------------------------
echo "--- 检查重复嵌套目录 ---"
# ⚠ 判据必须含「根目录也有 Makefile」：lucky / openlist2 / easytier / taskplan /
#   poweroffdevice 的根目录没有 Makefile，同名子目录才是唯一那份包，只看
#   「有同名子目录」会把真包删掉。
for d in "$PKG_DIR"/*; do
  [ -d "$d" ] || continue
  n=$(basename "$d")
  if [ -f "$d/Makefile" ] && [ -d "$d/$n" ] && [ -f "$d/$n/Makefile" ]; then
    rm -rf "$d/$n"
    echo "✅ 已移除重复嵌套目录: $n/$n"
  fi
done
# ---------------------------------------------------------
# 让新包进入索引
# ⚠ 判据是 tmp/.packageinfo，不是 package/feeds/custom。
# prepare-tmpinfo 直接扫 package/ 树（scan.mk: find -L package -maxdepth 5），
# custom/<pkg>/Makefile 深度 3 本来就会被扫到，不需要注册 feed；旧 src-link
# custom feed 反而会让同一批 Makefile 被扫两遍、行为随扫描顺序漂移。
# ---------------------------------------------------------
if [ -n "$(ls -A "$PKG_DIR" 2>/dev/null)" ]; then
  # 强制重建索引：只删 tmp/.packageinfo 不够，scan_unchanged 会拿
  # tmp/info/.scan-*.stamp 比 mtime 跳过扫描，故 stamp 与 .files* 清单一起删。
  # cache 恢复的 tmp/ 与 cp -a 都保留旧 mtime，新 Makefile 可能比 stamp 还旧，
  # 故删完再统一 touch 一遍 package/custom（否则表现为「别的包都 ✅ 唯独它缺席」）。
  rm -f tmp/.packageinfo tmp/.targetinfo
  rm -f tmp/info/.scan-packageinfo.stamp tmp/info/.scan-targetinfo.stamp
  rm -f tmp/info/.files* 2>/dev/null
  rm -f tmp/.config-package.in tmp/.config-target.in
  find "$PKG_DIR" -type f -exec touch {} + 2>/dev/null || true
  echo ">>> make prepare-tmpinfo（重新扫描 package/ 树）"
  make prepare-tmpinfo OPENWRT_BUILD= V=s 2>&1 | tail -60
  if [ "${PIPESTATUS[0]}" -ne 0 ]; then
    echo "::error::prepare-tmpinfo 执行失败，索引不会更新（见上方输出）"
    exit 1
  fi
  echo "=========================================="
  echo "包索引校验（判据：tmp/.packageinfo）"
  echo "=========================================="
  echo "package/custom 内容："
  INDEX_MISS=""
  # 目录名 ≠ 包名（Makefile 显式写了 PKG_NAME / KernelPackage）：
  # open-app-filter→appfilter、oaf→kmod-oaf，按目录名查必然查不到，属误报。
  pkgname_of() {
    case "$1" in
      open-app-filter) echo "appfilter" ;;
      oaf)             echo "kmod-oaf" ;;
      h3c-fmcs)        echo "kmod-h3c-fmcs" ;;
      fiberhome-fsl) echo "kmod-fiberhome-fsl" ;;
      *)               echo "$1" ;;
    esac
  }
  # 目录名和 PKG_NAME 毫无关系时（l1parser → ucode-mod-l1parser、
  # mt_wifi7 → kmod-mt_wifi7），按目录名猜包名必然误报。
  # .packageinfo 每段都带 "Source: <相对目录>"，按目录反查是唯一可靠的判据。
  pkg_by_source() {
    awk -v src="$1" '
      /^Package: / { p = $2 }
      /^Source: /  { if ($2 == src && p != "") printf "%s ", p }
    ' tmp/.packageinfo 2>/dev/null
  }

  for d in "$PKG_DIR"/*; do
    [ -d "$d" ] || continue
    n=$(basename "$d")

    # 无根 Makefile = monorepo 容器（lucky / openlist2 / easytier / taskplan /
    # poweroffdevice / watchdog），真正的包在同名子目录里，逐个查
    if [ ! -f "$d/Makefile" ]; then
      found=0
      # 直接对 glob 迭代，不拼字符串再分词 —— 拼了就得依赖 IFS 分词，
      # 换个 shell（zsh 默认不拆）行为就变
      for sd in "$d"/*/Makefile; do
        [ -f "$sd" ] || continue
        found=1
        sn="$(basename "$(dirname "$sd")")"
        if grep -qx "Package: $sn" tmp/.packageinfo 2>/dev/null; then
          echo "  ✅ $n → $sn"
        else
          real="$(pkg_by_source "$d/$sn")"
          if [ -n "$real" ]; then
            echo "  ✅ $n → $(echo $real | cut -d' ' -f1-3)"
          else
            echo "  ❌ $n → $sn —— tmp/.packageinfo 里查不到"
            INDEX_MISS="$INDEX_MISS $sn"
            for f in "logs/package/$sn/dump.txt" "logs/package/custom/$sn/dump.txt"; do
              [ -f "$f" ] && { echo "===== $f ====="; tail -25 "$f"; }
            done
          fi
        fi
      done
      [ "$found" = 1 ] || echo "  -  $n（无 Makefile，跳过）"
      continue
    fi

    pn="$(pkgname_of "$n")"
    if grep -qx "Package: $pn" tmp/.packageinfo 2>/dev/null; then
      echo "  ✅ $n${pn:+$([ "$pn" != "$n" ] && echo " → $pn")}"
      continue
    fi
    # 目录名猜错不算缺失：按 Source 反查真实包名（含 KernelPackage 的
    # kmod-* 变体），命中即通过，避免「包明明在索引里却报 ❌」。
    real="$(pkg_by_source "$d")"
    if [ -n "$real" ]; then
      echo "  ✅ $n → $(echo $real | cut -d' ' -f1-3)"
      continue
    fi
    echo "  ❌ $n（包名 $pn）—— tmp/.packageinfo 里查不到"
    INDEX_MISS="$INDEX_MISS $pn"
    # 真实错误在这里（scan.mk 落盘路径 logs/<SCAN_DIR>/<相对目录>/dump.txt）
    DUMP_SHOWN=0
    for f in "logs/package/$n/dump.txt" "logs/package/custom/$n/dump.txt"; do
      [ -f "$f" ] && { echo "===== $f ====="; tail -25 "$f"; DUMP_SHOWN=1; }
    done
    # scan.mk 压根没落 dump.txt（缓存跳过扫描时常见）：直接单包 dump 一次，
    # 把 Makefile 解析错误打出来，避免「查不到但日志里没有任何线索」。
    if [ "$DUMP_SHOWN" -eq 0 ]; then
      echo "===== 直接 dump: make $d/dump V=s ====="
      # 没有 .config 时 toplevel.mk 会把 dump 走到 menuconfig 分支，
      # CI 无 TTY 直接 "Error opening terminal: unknown"，一行 Makefile
      # 错误都看不到。补一个空 .config 即可：后续 Load custom
      # configuration 是用 >> 追加，空文件与「文件不存在」等价。
      [ -f .config ] || : > .config
      make "$d/dump" V=s 2>&1 | tail -40
    fi
  done
  echo "------------------------------------------"
  echo "luci.mk: $([ -f feeds/luci/luci.mk ] && echo '✓' || echo '✗ 缺失（luci app 无法解析）')"
  echo "tmp/.packageinfo 包总数: $(grep -c '^Package: ' tmp/.packageinfo 2>/dev/null || echo 0)"
  echo "=========================================="
  # 必装插件（config 里是 =y 的那几个）必须进索引，否则 defconfig 会静默剔除
  REQUIRED=""
  [ "$ADD_AIROHA_NPU" = "true" ] && REQUIRED="$REQUIRED luci-app-airoha-npu"
  if [ "$ADD_LUCI_APP" = "true" ]; then
    REQUIRED="$REQUIRED luci-app-natmode luci-app-pon-status luci-app-igmpproxy"
    # fttr-bootsel 只在 HM2004-DU 的 config 里 =y（切 FIT 配置依赖 pbs05 U-Boot
    # 的 boot_production + 双配置 itb），别的机型不装，故按 PROFILE 收口，
    # 免得它们因这个包没进索引而误报失败。HM2004 上缺了就是没有「系统 → fttr状态」。
    if [ "$FTTR_PROFILE" = "h3c_hm2004-du" ]; then
      REQUIRED="$REQUIRED luci-app-fttr-bootsel"
    fi
  fi

  # 与 configs/*.config 里 =y 的包一一对应；没进索引的会被 defconfig 静默剔除。
  [ "$ADD_FLUENT"    = "true" ] && REQUIRED="$REQUIRED luci-theme-fluent"
  [ "$ADD_OPENCLASH" = "true" ] && REQUIRED="$REQUIRED luci-app-openclash"
  [ "$ADD_PASSWALL"  = "true" ] && REQUIRED="$REQUIRED luci-app-passwall"
  [ "$ADD_MOSDNS"    = "true" ] && REQUIRED="$REQUIRED luci-app-mosdns"
  [ "$ADD_LUCKY"     = "true" ] && REQUIRED="$REQUIRED luci-app-lucky"
  [ "$ADD_TAILSCALE" = "true" ] && REQUIRED="$REQUIRED luci-app-tailscale"
  [ "$ADD_OPENLIST"  = "true" ] && REQUIRED="$REQUIRED luci-app-openlist2"
  [ "$ADD_SMARTDNS"  = "true" ] && REQUIRED="$REQUIRED luci-app-smartdns"
  [ "$ADD_EASYTIER"  = "true" ] && REQUIRED="$REQUIRED luci-app-easytier"
  [ "$ADD_POWEROFF"  = "true" ] && REQUIRED="$REQUIRED luci-app-poweroffdevice"
  [ "$ADD_OWQ_WOL"   = "true" ] && REQUIRED="$REQUIRED luci-app-owq-wol"
  [ "$ADD_WATCHDOG"  = "true" ] && REQUIRED="$REQUIRED luci-app-watchdog"
  [ "$ADD_TASKPLAN"  = "true" ] && REQUIRED="$REQUIRED luci-app-taskplan"
  [ "$ADD_OAF"       = "true" ] && REQUIRED="$REQUIRED luci-app-oaf"
  true
  if [ "$ADD_FTTR" = "true" ] && { [ "$FTTR_PROFILE" = "h3c_hm2004-du" ] || [ "$FTTR_PROFILE" = "fiberhome_an4475-g2" ]; }; then
    # 两平台共用：luci-app-fttr → openwrt-fttr
    if [ "$ADD_FTTR_TOOLS" = "true" ]; then
      REQUIRED="$REQUIRED openwrt-fttr"
    fi
    if [ "$ADD_FTTR_LUCI" = "true" ]; then
      REQUIRED="$REQUIRED luci-app-fttr"
    fi
    case "$FTTR_PROFILE" in
      h3c_hm2004-du)
        if [ "$ADD_FMCS" = "true" ]; then
          REQUIRED="$REQUIRED kmod-h3c-fmcs"
        fi
        if [ "$ADD_FMCS_FW" = "true" ]; then
          REQUIRED="$REQUIRED h3c-fmcs-firmware"
        fi
        ;;
      fiberhome_an4475-g2)
        # KernelPackage 生成的包名带 kmod- 前缀
        if [ "$ADD_FSL" = "true" ]; then
          REQUIRED="$REQUIRED kmod-fiberhome-fsl"
        fi
        ;;
    esac
    # 依赖链上任一节缺失，defconfig 都会静默剔掉整条 FTTR。
    if [ "$ADD_FTTR_TOOLS" = "true" ] &&
       ! grep -qx "Package: openwrt-fttr" tmp/.packageinfo 2>/dev/null; then
      echo "::error::openwrt-fttr 不在包索引里（luci-app-fttr 的后端，Rust 包）"
      echo "        多半是缺 rust feed：确认 feeds.conf 里有 packages，且"
      echo "        ./scripts/feeds install 装到了 lang/rust。"
      echo "        不需要 FTTR 就把 diy-part1.sh 的 ADD_FTTR 改成 false。"
      exit 1
    fi
    if [ "$FTTR_PROFILE" = "h3c_hm2004-du" ] && [ "$ADD_FMCS" = "true" ] &&
       ! grep -qx "Package: kmod-h3c-fmcs" tmp/.packageinfo 2>/dev/null; then
      echo "::error::kmod-h3c-fmcs 不在包索引里（openwrt-fttr 依赖它）"
      echo "        DEPENDS 是 @(TARGET_airoha_an7581)：非该 target 时包不会进索引。"
      echo "        不需要 FTTR 就把 diy-part1.sh 的 ADD_FTTR 改成 false。"
      exit 1
    fi
    if [ "$FTTR_PROFILE" = "fiberhome_an4475-g2" ] && [ "$ADD_FSL" = "true" ] &&
       ! grep -qx "Package: kmod-fiberhome-fsl" tmp/.packageinfo 2>/dev/null; then
      echo "::error::kmod-fiberhome-fsl 不在包索引里（AN4475 下行 PON 的 FSL 驱动）"
      echo "        DEPENDS 是 @TARGET_airoha_an7581，且需要板级 fiberhome,an4475-fsl 节点。"
      echo "        不需要下行 PON 控制面就把 ADD_FTTR 改成 false。"
      exit 1
    fi
  fi
  HARD_MISS=""
  for r in $REQUIRED; do
    grep -qx "Package: $r" tmp/.packageinfo 2>/dev/null || HARD_MISS="$HARD_MISS $r"
  done
  if [ -n "$HARD_MISS" ]; then
    echo "::error::以下必装插件未进入 tmp/.packageinfo，defconfig 会把 .config 里的 =y 静默剔除:$HARD_MISS"
    echo "  已索引缺失清单:$INDEX_MISS"
    exit 1
  fi
  [ -n "$INDEX_MISS" ] && echo "::warning::部分可选包未进入索引（不影响必装插件）:$INDEX_MISS"
else
  echo "未启用任何第三方插件"
fi

# =========================================================
# 内核 config 补洞：Kconfig 里有、target 的 config-6.x 里没有的符号
#
# 症状（run 438，2026-12-07）：内核编到一半被交互式提问打断
#   * Restart config...
#         Airoha WED support (NET_AIROHA_SOC_WED) [N/y/?] (NEW)
#   Error in reading or end of file.
# 随后 subdir.mk 只打一行 `ERROR: target/linux failed to build.`，world 中断。
# 因为 world 的顺序是 target/compile → package/compile → package/install
# → target/install，内核这步一挂，包阶段根本没开始，rootfs 也就不存在，
# 后面 initramfs / mksquashfs 报 "Cannot open root-airoha" 全是下游症状。
# 同一棵树重跑有时又能过（conf 读到 EOF 后退化成默认值继续编），但 .config
# 一变就触发内核全量重编（20 分钟起步），纯属随机税。
#
# ⚠ 只能写进 target 的 config-6.x：CONFIG_KERNEL_xxx 不是 Kconfig 符号，
#   写进 .config 会被 make defconfig 丢掉。
# ⚠ 本文件是 an7581/an7583/en7523 三个子目标一起扫，漏哪个都会犯同样的病。
# =========================================================
KERNEL_CONFIG_FIX="
# CONFIG_NET_AIROHA_SOC_WED is not set
"
for kconf in target/linux/airoha/*/config-6.*; do
  [ -f "$kconf" ] || continue
  while IFS= read -r kline; do
    [ -n "$kline" ] || continue
    ksym=$(printf '%s' "$kline" | sed -E 's/^#?[[:space:]]*CONFIG_([A-Za-z0-9_]+).*/\1/')
    if grep -qE "^(# )?CONFIG_${ksym}([= ]|$)" "$kconf"; then
      continue
    fi
    printf '%s\n' "$kline" >> "$kconf"
    echo "✅ $kconf 补 $ksym（Kconfig 里是 NEW，不补就会在 CI 里被 conf 追问）"
  done <<< "$KERNEL_CONFIG_FIX"
done

echo "🎉 diy-part1.sh 执行完毕"

# >>> WED-INJECT-BEGIN >>>
# =============================================================================
# Airoha AN7581 WiFi WED —— CI 侧注入段（B 方案 / 本仓适配版）
#
# 来源：wed-b-share 的 ci/diy-part1-wed.sh，整段内联进 diy-part1.sh 末尾。
# 时机：workflow 在 `feeds install` 之后、加载 .config / defconfig 之前调用本脚本，
#       此时 cwd 为 openwrt 源码根，正是 git apply 的窗口。
# 依赖：patches/wifi-wed.diff（构建仓根，即 $GITHUB_WORKSPACE/patches/）
# 开关：ADD_MT76_WED=true / false（workflow 顶层 env，未设置时默认 false）
#
# 本仓适配（相对原 kit 的改动）：
#   1) AN7583 自动跳过 —— 补丁改的是 an7581 config-6.18 / dtsi / airoha 驱动，
#      WED 对 AN7583 无意义，不跳过会往两种 SoC 的源码树都打进用不上的改动。
#   2) Verify 步骤里放宽内核 .config 的查找路径（见 build-ponwrt.yml）。
#
# 幂等：补丁已在源码里（上游已合并 / 重复执行）时自动跳过，不报错。
# 失配：git apply --check 不过时直接 error 退出，不静默跳过。
# 本段用 WED-INJECT-BEGIN / END 包裹，方便整段删除或被安装器识别去重。
# =============================================================================

WED_ON="${ADD_MT76_WED:-false}"

# 本仓同时编 AN7581 / AN7583；WED 是 AN7581 专属
if [ "${SOC:-an7581}" != "an7581" ]; then
  echo "ℹ️  WED 注入：当前 SoC=${SOC:-?} 非 AN7581，跳过（wifi_wed 仅对 AN7581 生效）"
  WED_ON=false
fi

if [ "$WED_ON" = "true" ]; then

  # ---- 1. 定位 openwrt 源码根（不假设 cwd）----
  if [ -d package/kernel/mt76 ] && [ -d target/linux ]; then
    WED_SRC="$PWD"
  elif [ -n "${BUILD_ROOT:-}" ] && [ -d "${BUILD_ROOT}/openwrt" ]; then
    WED_SRC="${BUILD_ROOT}/openwrt"
  elif [ -d openwrt ]; then
    WED_SRC="$PWD/openwrt"
  else
    echo "::error::WED 注入：找不到 openwrt 源码根。请在 clone 之后、且 cwd 为源码根时执行本段。"
    exit 1
  fi

  # ---- 2. 定位补丁文件 ----
  if [ -z "${WED_PATCH:-}" ]; then
    for c in \
      "${GITHUB_WORKSPACE:-/nonexistent}/patches/wifi-wed.diff" \
      "$(dirname "$0")/patches/wifi-wed.diff" \
      "$(dirname "$0")/../patches/wifi-wed.diff"
    do
      if [ -f "$c" ]; then WED_PATCH="$c"; break; fi
    done
  fi

  if [ ! -f "${WED_PATCH:-}" ]; then
    echo "::error::WED 注入：找不到 wifi-wed.diff。请把它放到 <构建仓根>/patches/wifi-wed.diff"
    exit 1
  fi

  echo "========================================"
  echo "WiFi WED 补丁注入"
  echo "  补丁: $WED_PATCH"
  echo "  源码: $WED_SRC"
  echo "  版本: $(cd "$WED_SRC" 2>/dev/null && git rev-parse --short HEAD 2>/dev/null || echo '?')"
  echo "========================================"

  cd "$WED_SRC" || exit 1

  # ---- 3. 三态判定：已存在 / 可应用 / 失配 ----
  if git apply --reverse --check "$WED_PATCH" >/dev/null 2>&1; then
    echo "ℹ️  WED 补丁已存在于源码（上游已合并或重复执行），跳过注入"
  elif git apply --check "$WED_PATCH" >/dev/null 2>&1; then
    git apply "$WED_PATCH" || exit 1
    echo "✅ WED 补丁已注入，改动文件："
    git status --short | sed 's/^/    /'
    echo "----------------------------------------"
    git apply --stat "$WED_PATCH" | tail -12
  else
    echo "::error::WED 补丁无法应用：上游 mt76 pin 或 airoha target 已变更（内核 6.18 / config-6.18 / an7581.dtsi）"
    echo "----------------------------------------"
    echo "失败明细（前 30 行）："
    git apply --check -v "$WED_PATCH" 2>&1 | head -30
    echo "----------------------------------------"
    echo "::error::按新源码重新生成 patches/wifi-wed.diff，或把 wifi_wed 选 false 先出固件"
    exit 1
  fi

fi
# <<< WED-INJECT-END <<<
