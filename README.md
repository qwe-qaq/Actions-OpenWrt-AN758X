# PonWrt CI — Airoha AN758x PON 云编译

面向 Airoha **AN7581 / AN7583** PON 光猫的 GitHub Actions 编译仓库。基于 [P3TERX/Actions-OpenWrt](https://github.com/P3TERX/Actions-OpenWrt) 模板重构，源码默认指向 [pbs05/ponwrt](https://github.com/pbs05/ponwrt)（`master` 分支）。提供机型选择、滚动构建缓存、插件裁剪、固件发布与缓存维护工作流，无需本地搭建 OpenWrt 编译环境。

## 目录

- [特性概览](#特性概览)
- [支持的设备](#支持的设备)
- [快速开始](#快速开始)
- [工作流说明](#工作流说明)
- [构建参数](#构建参数)
- [插件与功能开关](#插件与功能开关)
- [FTTR 全光组网（HM2004-DU）](#fttr-全光组网hm2004-du)
- [构建缓存说明](#构建缓存说明)
- [NPU 固件](#npu-固件)
- [加密加速](#加密加速)
- [常见问题排查](#常见问题排查)
- [已知限制](#已知限制)
- [致谢](#致谢)

## 特性概览

- 支持 **AN7581 / AN7583** 两类 SoC，可按设备 `profile` 精准构建，写错在校验阶段直接报错退出。
- GitHub Actions 手动触发，无需本地准备编译环境。
- 滚动式构建缓存：分别缓存 host 工具、交叉工具链与 ccache，并带 `actions/cache` + Release 双通道与保活机制。
- 可选使用 runner 预编译的 Go / Rust / LLVM，首次构建可省 1.5~2.5 小时。
- 内置常用 LuCI 应用、DNS / 代理工具、Tailscale、EasyTier 等可选组件，开关集中在 `diy-part1.sh`。
- 可选开启 FTTR 全光组网（依赖公开仓库，无需凭证）。
- 仅 `scope=firmware` 且编译成功时才发 Release；工具链预热不发布。

## 支持的设备

### AN7581

| Profile | 说明 |
|---|---|
| `fiberhome_hg5382a` | FiberHome HG5382A |
| `fiberhome_an4475-g2` | FiberHome AN4475-G2；构建时 `source` **必须** 选 `fork` |
| `fiberhome_hg5585f-ct` | FiberHome HG5585F-CT |
| `fiberhome_hg5585f-cu` | FiberHome HG5585F-CU |
| `gemtek_xg2010g` | Gemtek XG2010G |
| `nokia_xg-040g-md-ubi` | Nokia XG-040G-MD（UBI） |
| `nokia_xg-040g-tf-ubi` | Nokia XG-040G-TF（UBI） |
| `unionman_ung00a` | Unionman UNG00A |
| `znxt_zn504xg-d` | ZNXT ZN504XG-D |
| `znxt_zn515xg-d` | ZNXT ZN515XG-D |
| `h3c_hm2004-du` | H3C HM2004-DU；FTTR 主网关，见 [FTTR 全光组网](#fttr-全光组网hm2004-du) |

### AN7583

| Profile | 说明 |
|---|---|
| `nokia_xg-040g-mf` | Nokia XG-040G-MF |
| `nokia_xg-040g-mf-ubi` | Nokia XG-040G-MF（UBI） |

### 特殊机型注意

- **`fiberhome_an4475-g2`**：板级 DTS 与 profile 位于 `qwe-qaq/ponwrt@master`，`source` 必须选择 **fork**。选上游 `pbs05/ponwrt` 会在 `Validate configuration` 阶段因机型符号不存在而失败。factory UBI 卷为 2 MiB（`AN4-2MiB` 容器）。该机使用 SoC 内置下行 PON，不启用 `ADD_FTTR`。
- **`h3c_hm2004-du`**：FTTR 依赖的驱动 / 控制端 / FPGA 固件与 LuCI 前端均为**公开仓库**，构建时自动拉取，无需任何凭证，详见下文。

## 快速开始

免费 runner 单次上限 6 小时（job 350 分钟），首次全量编译（工具链 + 内核 + 全包）大概率超时，建议按以下顺序跑：

1. **Warm Build Cache**：`soc` 同时勾选 `an7581` 与 `an7583`，`prebuilt_host` 选「预编译」，先把工具链缓存建起来。
2. **Build PonWrt**：选 `soc` → 选 `profile` → `scope=firmware`。
3. 编译完成后，从 Releases 页面或对应 workflow run 的 Artifacts 下载固件。

> 预热不是必选。缓存是滚动式的，跳过预热、首次 `firmware` 跑完也会自动存下工具链；预热只是给怕超时的人用的。仍然超时的话，把 `configs/*.config` 里不需要的 `luci-app` / 语言包删掉再提交。

## 工作流说明

| 工作流 | 触发方式 | 作用 |
|---|---|---|
| `build-ponwrt.yml` | 手动 | 恢复缓存 → 编译 → 存新缓存 → 删旧代缓存 |
| `warm-cache.yml` | 手动 / 每周一 03:17 | 预热工具链缓存；`soc` 与 `prebuilt_host` 各三选一，两个都选「和」时 4 个 job 并行 |
| `cache-keepalive.yml` | 每 3 天 | 逐条真实恢复，避开 `actions/cache` 的 7 天未访问回收 |
| `cache-clean.yml` | 手动 / 每周一 04:20 | `rollover` 每族留最新一代 / `backup` 只清 Release 备份 / `all` 全删 |

## 构建参数

### `build-ponwrt.yml`

| 参数 | 可选值 | 说明 |
|---|---|---|
| `source` | `pbs05/ponwrt` / `fork` | 编译哪个源码仓库；**必须与缓存预热时一致**，否则缓存前缀对不上 |
| `branch` | 默认 `master` | 源码分支 |
| `soc` | `an7581` / `an7583` | 目标 SoC |
| `profile` | 机型列表 / `all` | 设备标识；写错会在 `Validate configuration` 直接报错退出，不会静默全编 |
| `scope` | `firmware` / `toolchain-only` | 后者只建工具链缓存，不出固件、不发 Release |
| `prebuilt_host` | `true`（默认）/ `false` | `true` 用 runner 的 Go/Rust/LLVM，快 1.5~2.5 小时；`false` 全部从源码编，产物可复现 |
| `ignore_cache` | `false` / `true` | 跳过缓存恢复强制重编（仍会存新一代） |
| `upload_release` | `true` / `false` | `false` 只留 Artifact |
| `opt_arm64ce` | `0` / `1` | ARM64 Crypto Extensions 加速，几乎总是开 |
| `opt_chacha` | `0` / `1` | ChaCha20 优化，跑 Xray / sing-box / WireGuard 时开 |
| `opt_eip93` | `0` / `1` | EIP93 引擎，建议保持关闭，见[加密加速](#加密加速) |

### 缓存一致性要求

缓存 key 形如 `ponwrt-<源站>-<分支>-<SoC>-<prebuilt|source>-<上游提交号>`，因此以下任意项变化都会导致缓存无法精确命中：

- `source`
- `branch`
- `soc`
- `prebuilt_host`

**预热与正式构建必须使用相同配置**，否则预热白跑。

## 插件与功能开关

插件开关统一位于 `diy-part1.sh`，默认全部开启，与 `configs/an7581.config` / `an7583.config` 里的 `=y` 一一对应。关闭某个插件需**同步改两处**：

1. 脚本里 `ADD_xxx=false`；
2. 两个通用 config 里删除或注释对应 `CONFIG_PACKAGE_xxx=y`（改成 `# ... is not set`）。

只改一处会不一致：只关脚本 → `make defconfig` 把 `=y` 静默剔除；只关 config → 白 clone 一个仓库。

| 开关 | 组件 | 备注 |
|---|---|---|
| `ADD_AIROHA_NPU` | `luci-app-airoha-npu` | NPU 卸载、CPU 频率、Frame Engine、PPE 流表 |
| `ADD_LUCI_APP` | `luci-app-natmode`、`luci-app-pon-status`、`luci-app-igmpproxy` | NAT 类型三选一、PON 光模块卡片、IGMP Proxy 组播 Web 界面 |
| `ADD_FLUENT` | `luci-theme-fluent` | 与 argon / bootstrap 可共存 |
| `ADD_PASSWALL` | `luci-app-passwall` + xray-core / sing-box | 新版 passwall 内核按需安装，config 里另开两个 feeds 现成的 |
| `ADD_OPENCLASH` | `luci-app-openclash` | ⚠ 拖 Ruby 进构建，首次 +20~40 分钟 |
| `ADD_MOSDNS` | `luci-app-mosdns` | 本体用 feeds 的 mosdns |
| `ADD_SMARTDNS` | `luci-app-smartdns` | 本体用 feeds 的 smartdns |
| `ADD_TAILSCALE` | `luci-app-tailscale` | 本体用 feeds 的 tailscale |
| `ADD_LUCKY` | `luci-app-lucky` | 含 lucky 本体 |
| `ADD_OPENLIST` | `luci-app-openlist2` | 含 openlist2 本体 |
| `ADD_EASYTIER` | `luci-app-easytier` + easytier | Rust 包，编译较慢 |
| `ADD_POWEROFF` / `ADD_OWQ_WOL` / `ADD_WATCHDOG` / `ADD_TASKPLAN` | 同名 `luci-app-*` | 电源、唤醒、看门狗、计划任务 |
| `ADD_OAF` | `luci-app-oaf` + appfilter / `kmod-oaf` | 含内核模块 |
| `ADD_FTTR` | `openwrt-fttr` + `luci-app-fttr` | 仅 `h3c_hm2004-du` 生效，其余机型自动跳过 |

### 仅使用 feeds 的组件

MOSDNS / SMARTDNS / PASSWALL / TAILSCALE 的本体（`mosdns` / `smartdns` / `xray-core` / `sing-box` / `tailscale`）feeds 里已有同名包，第三方源再拉一份会让索引出现两个同名 `Package`，`package-metadata` 按扫描顺序挑一个、行为不可预期。因此脚本只拷 LuCI 前端，本体一律用 feeds 的。

## FTTR 全光组网（HM2004-DU）

`h3c_hm2004-du` 作为 FTTR 主网关时，需要 FTTR 驱动 / 控制端 / FPGA 固件与 LuCI 前端。**这两部分目前均已开源，无需任何凭证**，`diy-part1.sh` 会在该机型下自动拉取：

| 角色 | 仓库 | 内容 |
|---|---|---|
| 后端 | [LazuliKao/openwrt-fttr](https://github.com/LazuliKao/openwrt-fttr) | Rust 用户态 `fttrd` + 驱动（`/dev/fpga_mdio`，不走 `/dev/mem`、不劫持 `pon0`）+ FPGA 固件 |
| 前端 | [LazuliKao/luci-app-fttr](https://github.com/LazuliKao/luci-app-fttr) | 纯 TypeScript TSX 的 LuCI 驾驶舱：光功率、拓扑、TR-069 同步等 |

- 开关：在 `diy-part1.sh` 中设置 `ADD_FTTR` 及其子开关；**仅对 `h3c_hm2004-du` 生效**，其他机型自动跳过。
- Rust 离线限制：后端 Makefile 使用 `cargo install --locked --frozen`，`--frozen` 禁止联网。本仓库通过 `scripts/patch-cargo-offline.sh` 摘掉 `--frozen` / `--offline`，保留 `--locked` 锁版本。
- 其他 FTTR 机型（如天邑 TYFZA1 等）同样是这两套仓库，接法一致。
- 参考：开源发布说明与适配讨论见恩山论坛相关帖子。

## 构建缓存说明

一份缓存 = 三个目录：

- `staging_dir/host*`：host 工具 + hostpkg（go / python 在这）
- `staging_dir/tool*`：交叉编译器
- `.ccache`：编译对象缓存

| 通道 | 介质 | 特点 |
|---|---|---|
| 快通道 | `actions/cache` | 秒级，但 7 天无访问即回收 |
| 备份通道 | Release `cache-backup` 资产 | 慢（~1 GB），永不过期 |

恢复顺序 ①→②，保存时两条都写（② 失败只 warning）。关键设计点：

- tools / toolchain 是否重编取决于 `staging_dir` 里的 compile 戳，不取决于缓存里有没有 `build_dir`。
- hostpkg（`golang` / `rust` / `python3`）的戳被拆在两处：`staging_dir/hostpkg/stamp/.<pkg>_installed` 跟缓存走，`build_dir/host/<pkg>/.built` 等不在缓存路径里。`source` 模式在编译结束时会把这三个戳单独冻到 `staging_dir/host/.builddir-stamps/`（只冻戳、不冻内容，压缩后 <10 KB），下轮 prepare 原样还原；`prebuilt` 模式不冻，宁可让同一条链重跑一遍自愈。
- 只有精确命中（cache-hit 或 Release 资产名与本次 key 完全相同）才保留这两个戳；前缀回退或取到旧代会删除并触发约 26 分钟重建（ccache 会加速）。
- 冻进去的 `.prepared` 戳文件名带 `PKG_FILES_MD5`，上游改源码后名字对不上、make 自然重建；target 侧戳完全不在缓存里，固件包每轮照常重编。
- 恢复后必须做三件事（`scripts/pwrt-cache.sh prepare`），少一件等于白命中：`touch` 非 target 的 stamp、写 `tmp/.build`、`touch` 目录本身。
- `dl` 源码包缓存（2~5 GB）单独一条，key 按周滚动 `ponwrt-dl-<源站 slug>-<分支>-<YYYYWW>`，在 `make download` 之后、编译之前保存。
- 两种 host 模式不共用缓存（`HOST_MODE` 进前缀），混用会让 make 误判「已安装」并在编译期报一个对不上的错。

## NPU 固件

NPU 是 Airoha SoC 内置的 RISC-V 协处理器，host 侧驱动随内核编出，按固定名字找两个镜像：

| 镜像 | 路径 | 上限 |
|---|---|---|
| RV32 text+rodata | `/lib/firmware/airoha/en7581_npu_rv32.bin`（AN7583 为 `an7583_*`） | 2 MiB |
| Data | `/lib/firmware/airoha/en7581_npu_data.bin` | 64 KiB |

固件由 ponwrt 自带 `linux-firmware` 提供，在 `configs/<机型>.config` 中写入 `CONFIG_PACKAGE_airoha-en7581-npu-firmware=y` 即装进 rootfs。检查方式：

```sh
dmesg | grep -i npu          # probe 时打印 fw version
ls -l /lib/firmware/airoha/  # 两个 bin 在位
```

缺文件或名字不符 → `-ENOENT` → 映射成 `-EPROBE_DEFER`（deferred probe pending 里能看到具体文件名）；超限 → `-E2BIG`。工作流不介入固件生成，要换就改这一行配置。

## 加密加速

| 开关 | 建议 | 典型场景 |
|---|---|---|
| `opt_arm64ce` | 改 `1` | IPSec / OpenVPN / TLS / dm-crypt，几乎总是开 |
| `opt_chacha` | 改 `1` | Xray / sing-box / WireGuard |
| `opt_eip93` | 保持 `0` | 仅大块 IPSec / 大文件 TLS 才有收益 |

AN7581 与 AN7583 加密能力不同：

- **AN7581**：`/proc/cpuinfo` 无 `aes`，`/proc/crypto` 只有 `aes-generic`，单核 AES-128-GCM 约 32 MB/s，只能走 NEON 位切片（`AES_ARM64_BS`）。
- **AN7583**：有 `aes pmull sha1 sha2`，同测试约 548 MB/s，可走 Crypto Extensions。

脚本读 `.config` 自动判断，无需手动切。

> **EIP93 是陷阱**：AN7581 确实内置（`crypto@1e004000`），但实测 AES 要 ≥512 字节才快过软件，MD5/SHA1/SHA2 在所有尺寸下都是软件更快，代理流量开着只会更慢。

验证命令：

```sh
grep -ao 'aes\|pmull\|sha1\|sha2' /proc/cpuinfo | sort -u   # AN7581 不会有 aes
cat /proc/crypto | grep -E '^name|^driver|^priority'
openssl speed -evp aes-128-gcm
openssl speed -evp chacha20-poly1305
```

> `CONFIG_CRYPTO_*` 是内核编译符号，必须写进 `target/linux/airoha/an7581/config-<kver>`；写进顶层 `.config` 会被 target config 覆盖——看起来配上了，实际不生效。

## 常见问题排查

| 症状 | 先看哪里 |
|---|---|
| `defconfig` 失败 | 日志里 `make defconfig` 段尾部约 60 行 + `scripts/defconfig.sh` 的根因提示 |
| 关键包「未启用，检查 feeds」 | 多数是上一步 defconfig 失败的连带；独立出现时查 `tmp/.packageinfo` |
| `Failed to download` / 编译期报缺 crate | `make download` 三次失败会 error 退出，去那段输出搜 `ERROR:` |
| 缓存「命中」却仍全量重编 | prepare 三件事是否都做了；`Build host go/rust from source` 的 warning |
| 缓存永远 miss | `source` / `branch` / `soc` / `prebuilt_host` 四项是否与预热一致 |
| Artifact 上传失败 | Artifact 存储配额（默认保留 90 天，几份固件就可能超） |
| NPU 不绑定 | `dmesg \| grep -i npu`、`/lib/firmware/airoha/` 的文件名与大小 |
| FTTR 编译失败 | 确认 `profile=h3c_hm2004-du`、`ADD_FTTR` 已开；公开仓库拉取失败时看网络与 `cargo` 离线补丁日志 |

## 已知限制

- 只有 `scope=firmware` 且编译成功才发 Release；`toolchain-only` 不发，空固件目录会跳过。
- Release tag 固定为 `<机型>-<分支>`，每次覆盖，因此每个机型只有一份固件，不是「保留最近 N 份」。
- NPU 只在三层路由模式生效，纯 AP 桥接时整机吞吐会掉到 2000 Mbps 左右。
- `repository_dispatch` 触发时所有 choice 输入为空，走各 env 的回退值。

## 致谢

- [P3TERX/Actions-OpenWrt](https://github.com/P3TERX/Actions-OpenWrt) — CI 模板
- [pbs05/ponwrt](https://github.com/pbs05/ponwrt) — 默认源码
- [VIKINGYFY/OpenWRT-CI](https://github.com/VIKINGYFY/OpenWRT-CI) — 滚动构建缓存方案
- [LazuliKao/openwrt-fttr](https://github.com/LazuliKao/openwrt-fttr)、[LazuliKao/luci-app-fttr](https://github.com/LazuliKao/luci-app-fttr) — FTTR 全光组网后端与前端（开源）

本仓库仅供固件编译、学习和测试使用；刷机存在变砖风险，请确认设备型号、分区与备份后再操作。
