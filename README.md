# PonWrt CI — Airoha AN758x PON 云编译

自用仓库。基于 [P3TERX/Actions-OpenWrt](https://github.com/P3TERX/Actions-OpenWrt) 模板重构，用 GitHub Actions 编译 Airoha **AN7581 / AN7583** PON 光猫固件。源码可选 `pbs05/ponwrt` 或 `qwe-qaq/ponwrt`（分支 `master`），带机型选择、滚动构建缓存、FTTR 下行控制面、固件发布。

## 目录

- [仓库结构](#仓库结构)
- [快速开始](#快速开始)
- [工作流](#工作流)
- [构建输入](#构建输入)
- [机型与配置](#机型与配置)
- [插件与包](#插件与包)
- [构建流程与校验](#构建流程与校验)
- [构建缓存](#构建缓存)
- [固件发布与产物](#固件发布与产物)
- [NPU 固件](#npu-固件)
- [排错](#排错)
- [已知限制](#已知限制)
- [致谢](#致谢)

## 仓库结构

| 路径 | 内容 |
|---|---|
| `.github/workflows/` | 6 个工作流：单机型构建、批量构建、缓存预热、保活、清理、FTTR 拉取测试 |
| `configs/` | 12 份按机型命名的精简 diffconfig，加载后必须 `make defconfig` 展开 |
| `diy-part1.sh` | feeds 装完后拉取 / 拷贝可选包到 `package/custom`，重建包索引 |
| `diy-part2.sh` | 时区、5G 无线、概览页 CPU 行、固件版本后缀、加密可选包 |
| `files/` | 覆盖进源码树的 `/sbin/cpuusage`、`/sbin/tempinfo` 与 `uci-defaults` 脚本 |
| `packages/` | 随仓库携带的 `xxeasymesh` 2.0.3 与 `luci-app-xxeasymesh`（aarch64 预编译，无源码仓） |
| `scripts/` | 缓存、defconfig、host/Rust 预编译、cargo 补丁、LuCI 补丁、凭证 askpass 等 |

## 快速开始

免费 runner 单次上限 6 小时（job 350 分钟），首次冷编译大概率超时，建议按这个顺序跑：

1. **Warm Build Cache**：选 `soc`、`source`、`prebuilt_host`，先建工具链缓存。
2. **Build PonWrt**：选 `soc` / `profile` → `scope=firmware` 出固件。
3. 编完从 Releases 或 workflow run 的 Artifacts 取固件；仍超时就精简 `configs/<机型>.config` 里的包。

**默认值的坑**：主流程 `build-ponwrt.yml` 手动触发时 `source` 默认 `fork`、`profile` 默认 `fiberhome_an4475-g2`；`warm-cache.yml` 的 `source` 默认却是 `pbs05/ponwrt`。缓存 key 前缀含源站，两边不一致就白预热——预热时把 `source` 改成和正式构建一样。同理 `prebuilt_host` 两种模式各有一条缓存线，预热与主流程必须同模式。

不预热也能直接跑 `firmware`：缓存是滚动式的，首次跑完会自动存下工具链。

## 工作流

| 工作流 | 触发 | 作用 |
|---|---|---|
| `build-ponwrt.yml` | 手动 / `repository_dispatch` | 单机型构建：恢复缓存 → 编译 → 存缓存 → 轮换旧代 → 发布固件 |
| `Build-PonWrt-all.yml` | 手动 / `repository_dispatch` | 按 `configs/*.config` 展开机型矩阵，每个机型一个 job，最后聚合到**一个** Release |
| `warm-cache.yml` | 手动 / 每周一 03:17 UTC | 预热工具链缓存，`soc × host_mode` 矩阵最多 4 个 job（`max-parallel: 2`） |
| `cache-keepalive.yml` | 每 3 天 00:00 UTC / 手动 | 按前缀列出最新一代并真实恢复，刷新 `actions/cache` 的 7 天访问时间；`dry_run=true` 只列不恢复 |
| `cache-clean.yml` | 手动 / 每周一 04:20 UTC | `rollover` / `backup` / `prefix` / `all` / `runs` 五种清理模式 |
| `test-private-repo.yml` | 手动 | 不编译，专门验证 FTTR 仓库「匿名探测 → 取令牌 → 注入 → 真实 clone → 包结构断言」链路 |

`cache-clean.yml` 的模式：`rollover` 每族只留最新一代（含 dl）；`backup` 只清 Release 旧备份；`prefix` 删指定前缀；`all` 连 Release 备份一起删；`runs` 清构建历史（`workflow`、`keep_runs`、`cancel_running`），定时任务固定走 `rollover`。

## 构建输入

### `build-ponwrt.yml` 手动输入

| 输入 | 默认值 | 说明 |
|---|---|---|
| `source` | `fork` | `fork`（qwe-qaq/ponwrt）/ `pbs05/ponwrt`；必须和预热一致 |
| `branch` | `master` | 源码分支 |
| `soc` | `an7581` | 与机型冲突时以机型为准：`nokia_xg-040g-mf*` → an7583，其余 an7581 |
| `profile` | `fiberhome_an4475-g2` | 12 个机型里选一个；choice 列表里**没有** `all` |
| `scope` | `firmware` | `toolchain-only` 只建缓存，不出固件、不发 Release |
| `prebuilt_host` | `true` | runner 的 Go/Rust/LLVM；`false` 全从源码编，产物可复现 |
| `ignore_cache` | `false` | 跳过恢复强制重编，仍会存新一代 |
| `release_backup` | `true` | 是否启用 Release 备份通道 |
| `upload_release` | `true` | `false` 只传 Artifact |
| `fw_author` | `qwe` | 固件版本后缀里的作者名 |
| `private_repo` | `LazuliKao/openwrt-fttr` | FTTR 后端仓库，可选 `none`（此时 workflow 注入 `ADD_FTTR=false`） |
| `private_repo_branch` | `main` | 后端仓库分支 |
| `ssh` | `false` | `true` 且触发者是仓库所有者时开 tmate 调试会话 |
| `opt_arm64ce` / `opt_chacha` / `opt_eip93` | `0` | 加密可选增强，见[客制化](#客制化) |

`Build-PonWrt-all.yml` 额外有 `profiles`（逗号/空格/分号分隔，留空或 `all` = 展开全部单机型 config）、`max_parallel`（默认 3，只认 1~20）、`prune_release`（默认 `true`）。

`repository_dispatch` 触发时所有 choice 输入为空，走 workflow 级 `env` 回退：源站回退 `pbs05/ponwrt`、`PRIVATE_REPO` 回退 `qwe-qaq/openwrt-fttr`。`FTTR_LUCI_REPO` 默认 `LazuliKao/luci-app-fttr`（`main`），但 `diy-part1.sh` 实际编译用的是该仓库的 `package` 分支。

## 机型与配置

仓库提供 12 份单机型精简配置，每份只写与基座的差异，加载后由 `make defconfig` 展开。`Load custom configuration` 把它 `cat >> .config`，`Apply device profile` 再清掉所有 `CONFIG_TARGET_DEVICE_*` 并只打开目标机型。

| SoC | 配置文件（profile） |
|---|---|
| AN7581 | `fiberhome_hg5382a`、`fiberhome_an4475-g2`、`fiberhome_hg5585f-ct`、`fiberhome_hg5585f-cu`、`gemtek_xg2010g`、`nokia_xg-040g-md-ubi`、`nokia_xg-040g-tf-ubi`、`unionman_ung00a`、`znxt_zn504xg-d`、`znxt_zn515xg-d`、`h3c_hm2004-du` |
| AN7583 | `nokia_xg-040g-mf-ubi` |

**AN4475-G2**：板级 DTS / profile 只在 `qwe-qaq/ponwrt@master`，`source` 必须选 `fork`；factory UBI 卷为 2 MiB（`AN4-2MiB` 容器）。配置文件里还启用了 `luci-app-ledpanel`（PCA9555 的 15 颗灯）和下行 PON 的 FTTR 控制面。

**HM2004-DU**：FTTR 主网关，配置里启用 `kmod-h3c-fmcs` + `h3c-fmcs-firmware`（`FTTR_TOP.sbit`）+ `openwrt-fttr` + `luci-app-fttr` + `luci-app-fttr-bootsel`。

`profile=all` 的代码分支仍在（会去找 `configs/<SoC>.config`），但本仓库没有 SoC 通用配置；单机型工作流选不到 `all`，批量请用 `Build-PonWrt-all.yml`。`warm-cache.yml` 预热时优先用**源码树自带**的 `configs/<SoC>.config`，其次才找本仓库的同名文件。

## 插件与包

`diy-part1.sh` 负责把包放进 `package/custom` 并重建索引（`make prepare-tmpinfo`），**是否编进固件由 `configs/<profile>.config` 里的 `CONFIG_PACKAGE_xxx=y` 决定**。脚本头部明确要求改两处：关开关时同步把对应配置行删掉或改成 `# ... is not set`；只改脚本，`defconfig` 会静默剔除 `=y`；只改配置，会白 clone 一个仓库。

默认 `true` 的开关：`ADD_AIROHA_NPU`、`ADD_LUCI_APP`、`ADD_PASSWALL`、`ADD_OPENCLASH`（⚠ 拖 Ruby/Rust，编译极慢）、`ADD_MOSDNS`、`ADD_LUCKY`、`ADD_TAILSCALE`、`ADD_OPENLIST`、`ADD_SMARTDNS`、`ADD_EASYTIER`、`ADD_POWEROFF`、`ADD_OWQ_WOL`、`ADD_WATCHDOG`、`ADD_TASKPLAN`、`ADD_OAF`、`ADD_XXEASYMESH`，以及 FTTR 系列。

默认 `false`：`ADD_FLUENT` / `ADD_FLUENT_LITE` / `ADD_FLUENT_DASH`（Fluent 主题三选一，lite 与 fluent 互斥）。

当前 12 份 config 里实际 `=y` 的通用第三方包只有：`luci-app-airoha-npu`、`luci-app-pon-status`、`luci-app-natmode`、`luci-app-igmpproxy`、`xxeasymesh`、`luci-app-xxeasymesh`；`luci-app-ledpanel` 仅 AN4475-G2，`luci-app-fttr-bootsel` 仅 HM2004-DU。PassWall / OpenClash / DNS / VPN 等可选插件在配置第 19 节默认注释，`Validate configuration` 对 `luci-app-passwall` / `xray-core` / `sing-box` 未启用只给 warning。

几个实现细节：

- `ADD_LUCI_APP` 来自 `qwe-qaq/luci-app` monorepo，一次拷 5 个包：natmode、pon-status、igmpproxy、ledpanel、fttr-bootsel。
- `ADD_XXEASYMESH` 不 clone：直接把本仓库 `packages/xxeasymesh`（2.0.3，aarch64 静态二进制 `xxeasymeshd`，Web 7890）和 `packages/luci-app-xxeasymesh` 拷进 `package/custom`，并校验二进制存在。
- MOSDNS / SMARTDNS / PASSWALL / TAILSCALE 本体 feeds 已有同名包，脚本只拷 LuCI 前端，避免索引出现两个同名 `Package`；`luci-app-mosdns` 额外带 `geo2txt`，watchdog 需连本体一起拷，OAF 拷 `luci-app-oaf` / `appfilter` / `kmod-oaf`。
- 脚本还会从 immortalwrt 补回 `libffi` 定义（python3 `_ctypes` 需要 `ffi.h`）、清理重复嵌套包目录、校验 `tmp/.packageinfo` 必装项，并给 `target/linux/airoha/*/config-6.*` 补 `# CONFIG_NET_AIROHA_SOC_WED is not set`，避免内核 Kconfig 在 CI 里交互式追问。

## 构建流程与校验

主流程主要步骤：释放磁盘 + 8G swap → clone 源码 → 计算缓存 key → 恢复缓存（`actions/cache` → Release 备份）→ FTTR 可见性探测 / 凭证 → `feeds update/install` → `diy-part1.sh` → cargo 补丁 → 加载 `configs/<profile>.config` → 裁剪设备 profile → `diy-part2.sh` → host/Rust 预编译 → **Validate configuration** → 工具链补编 → `make download` → `make` 编译 → 存缓存 → 给 sysupgrade 加时间戳 → 上传 Artifact / 发布 Release。

`Validate configuration` 不只是 `make defconfig`：`scripts/defconfig.sh` 保证失败不被管道吞掉（失败打印尾部 60 行 + 汇总 `WARNING:`），随后硬校验 PON 关键包（`kmod-airoha-xpon`、`kmod-airoha-pon-frontend`、`airoha-pond`、`airoha-ponctl`、`luci-app-pon`）、四个状态插件、AN4475-G2 的 `luci-app-ledpanel`、`DEVICE_PACKAGES` 闭环（含 `-pkg` 减项处理），并对代理插件、中文包、加密符号、机型名做复核。编译失败时会收集 `build.log`、子目录 `openwrt-logs/**/compile.txt`、`install.log`、Rust 报告，写进 Summary 与 `build-logs-*` artifact（保留 14 天）。

预编译 host 侧由 `scripts/prepare-build-host.sh`（Go external bootstrap、host LLVM BPF、关 Python PGO）与 `scripts/prepare-rust.sh`（按 feed 推导 target triple、装 std、冒烟测试、注入 `rust-prebuilt.mk`）完成；全部软失败，不支持时 warning 后退回源码编译。


## 构建缓存

移植自 [VIKINGYFY/OpenWRT-CI](https://github.com/VIKINGYFY/OpenWRT-CI)，由 `scripts/pwrt-cache.sh` 统一实现 `key` / `prefix` / `prepare` / `freeze` / `rollover` / `pack` / `unpack` / `status`。

缓存三个目录：`.ccache`、`staging_dir/host*`、`staging_dir/tool*`；`target-*` 不缓存，固件包每轮重编。工作流里 `USE_CCACHE=false`（可改），`dl` 源码包另有一条按周滚动的 `ponwrt-dl-<源站 slug>-<分支>-<YYYYWW>` 缓存，只在 `make download` 成功后、编译前保存。

| 项 | 规则 |
|---|---|
| 前缀 | `ponwrt-<源站>-<分支>-<SoC>-<prebuilt\|source>` |
| 完整 key | 前缀 + 上游 40 位提交号；`restore-keys` 用前缀 `-` 回退 |
| 不入 key | 机型、`.config`、diy 脚本（只影响 target 侧） |

恢复顺序 `actions/cache`（快、7 天无访问回收）→ Release `cache-backup` 资产（`.tzst`，超过 2 GiB 跳过）；保存时两条都写，备份失败只 warning。工具链刚编完会先存一份 `<key>-early`（`save-early`），防止后续 200 分钟编译超时把工具链全丢了；轮换时优先保留不带 `-early` 的正式 key。

`prepare` 做四件事：还原 `build_dir` 的 host 戳、刷新非 target 的 stamp、写 `tmp/.build`、`touch` 目录本身。**精确命中**（`cache-hit=true`，或 Release 资产名去 `.tzst` 等于本次 key）才保留 tools / toolchain 的 compile 戳，前缀回退或旧代会删掉它们触发补编。`source` 模式还会把 `build_dir/host` 的 `.built` / `.configured` / `.prepared*` 只冻戳到 `staging_dir/host/.builddir-stamps/`（压缩后不到 10 KB），避免 golang / rust 每轮自举（实测 20~40 分钟、13~14 GB）；`prebuilt` 模式不冻，那里是指向 runner 的符号链接，重跑一遍更安全。

`HOST_MODE` 进前缀，`prebuilt` 与 `source` 不共用缓存。旧代由主流程 / 预热末尾的 `cache-rollover` job 删除，`cache-clean.yml` 与 `cache-keepalive.yml` 负责日常清理和保活。

## 固件发布与产物

**单机型**（`build-ponwrt.yml`）：`DEVICE_NAME=ponwrt-<SoC>-<profile>-<host_mode>`，`RELEASE_TAG=<DEVICE_NAME>-<分支>`，固定 tag 滚动更新。只有 `scope=firmware` 且编译成功、固件目录非空才发布；`toolchain-only` 和空目录会跳过。

- `FW_TS_NAME=true`：只给 `*-squashfs-sysupgrade*.itb` 加 `YYYY-MM-DD_HHMMSS(Shanghai)` 时间戳，同步改 `profiles.json` 的文件名与 sha256、重算 `sha256sums`（factory / ubi / manifest 保持原名）。带时间戳后同名覆盖失效，历史资产**不删除**，按时间戳取最新；发布说明里也是这么写的。
- `upload_release=false` 只传 `OpenWrt_firmware_<DEVICE_NAME><FILE_DATE>` artifact；成功构建还会清理 7 天前的 workflow run、`keep_latest: 10` 清理同前缀旧 tag。

**批量**（`Build-PonWrt-all.yml`）：每个机型独立编译、独立出 artifact（`fail-fast: false`），最终 `publish` job 聚合到固定 tag `ponwrt-batch-<分支>` 的**一个** Release——每机型一份完整目录 ZIP + 平铺的 sysupgrade 包，其余产物只在 ZIP 里；`prune_release=true`（默认）发布前清掉非白名单历史资产。另有 `OpenWrt_firmware_ALL_<run_id>` 总包（保留 14 天）。

## NPU 固件

NPU 固件由 ponwrt 自带 `linux-firmware` 提供，不在本仓库，工作流也不生成。各机型在 `configs/<profile>.config` 第 14 节按硬件选包：

- 多数 AN7581 机型：`airoha-en7581-npu-firmware=y`；
- WiFi 6（MT7916）机型：`airoha-en7581-mt7916-npu-firmware=y`；
- AN4475-G2（WiFi 7 / MT7996）：`airoha-en7581-mt7996-npu-firmware=y`；
- HM2004-DU 与 AN4475-G2 都把通用 `airoha-en7581-npu-firmware` 写成 `=n`，只留对应 WiFi offload 固件；AN4475 的 `CONFIG_FTTR_NPU=y` 依赖的就是 mt7996 那份。

排查时看内核日志与 `/lib/firmware/airoha/` 下的文件即可；固件缺失通常表现为驱动 deferred probe。

## 排错

| 症状 | 先看哪里 |
|---|---|
| `defconfig` 失败 | `scripts/defconfig.sh` 打印的尾部 60 行与 `WARNING:` 汇总；「关键包未启用」多数是它的连带 |
| 机型 / 状态插件 / LED 插件报错 | `Validate configuration` 的诊断输出：`tmp/.packageinfo`、`tmp/.targetinfo`、`configs/<profile>.config` |
| `make download` 失败 / 缺 crate | 该步骤连试 3 次会直接 error，搜 `ERROR:`；FTTR Rust 包再看 cargo 离线补丁日志 |
| 编译失败 | Summary 的「真实错误行」+ `build-logs-*` artifact（14 天）；`ERROR: xxx failed to build` 是包装，真因在 `openwrt-logs/<子目录>/compile.txt` |
| Rust `E0463: can't find crate for std` | `prepare-rust.sh` 报告：target triple、libc 判定、std 冒烟；失败会清 `.rust_installed` 退回源码自举 |
| 缓存「命中」却全量重编 | `pwrt-cache.sh prepare` 四件事、`CACHE_EXACT` 判定、`Build host go/rust from source` 的 warning |
| 缓存一直 miss | `source` / `branch` / `soc` / `prebuilt_host` 是否与预热一致；两种 host 模式不共用前缀 |
| FTTR 包被剔除 | `tmp/.packageinfo` 里有没有 `openwrt-fttr` / `kmod-h3c-fmcs` / `kmod-fiberhome-fsl`；公开仓库拉取失败看网络，私有镜像用 `test-private-repo.yml` 验证凭证 |
| Artifact 上传失败 | 仓库 Artifact 配额与保留期；构建日志 artifact 固定 14 天 |

## 已知限制

- `repository_dispatch` 触发时所有 choice 输入为空，走 `env` 回退值；`PRIVATE_REPO` 回退的是 `qwe-qaq/openwrt-fttr`，与手动默认值不同。
- 单机型工作流的 `profile` choice 里没有 `all`；代码虽保留 `all` 分支，但本仓库没有 `configs/an7581.config` / `an7583.config`，直接走会因找不到配置失败。批量请用 `Build-PonWrt-all.yml`。
- `AN4475-G2` 必须 `source=fork`；两份 FTTR 配置的平台 feature 必须二选一。
- `USE_CCACHE` 默认 `false`，缓存路径里的 `.ccache` 多数时候是空目录；想开要在 workflow 里改 `env`，流程会自动补装 `tools/ccache` 并做兜底。
- 单机型 Release 是滚动页且固件名带时间戳，同名新包会累积，需要手动清理或靠旧 tag 清理策略；批量流程有 `prune_release` 兜底。
- XxEasyMesh 的 `xxeasymeshd` 是 7.4 MiB 预编译二进制，装不进小 flash 的机型就把 `ADD_XXEASYMESH` 和两份配置里的 `=y` 一起关掉。

### 与旧描述不一致的地方

- 旧 README 写「AN4475-G2 不启用 `ADD_FTTR`」：当前 `diy-part1.sh` 与 `configs/fiberhome_an4475-g2.config` 已接入 `kmod-fiberhome-fsl` + `openwrt-fttr` + `luci-app-fttr`，只是没有 H3C 的 FPGA 固件。
- 旧 README 写「FTTR 依赖私有仓库、缺凭证退出」：代码默认指向公开仓库，先做匿名可见性探测，公开时零凭证；凭证链路只留给私有镜像，且 `private_repo=none` 可整体跳过。
- 旧 README 写「四个工作流」「插件全部默认开启」「通用 config 是 `configs/an7581.config` / `an7583.config`」：实际是 6 个工作流、Fluent 三项默认 `false`、12 份按机型命名的 diffconfig。

## 致谢

- [P3TERX/Actions-OpenWrt](https://github.com/P3TERX/Actions-OpenWrt) — CI 模板
- [pbs05/ponwrt](https://github.com/pbs05/ponwrt) / `qwe-qaq/ponwrt` — AN758x 源码
- [VIKINGYFY/OpenWRT-CI](https://github.com/VIKINGYFY/OpenWRT-CI) — 滚动构建缓存方案
- [LazuliKao/openwrt-fttr](https://github.com/LazuliKao/openwrt-fttr)、[LazuliKao/luci-app-fttr](https://github.com/LazuliKao/luci-app-fttr) — FTTR 后端与前端
- [Enceka/luci-app-airoha-npu](https://github.com/Enceka/luci-app-airoha-npu)、`qwe-qaq/luci-app` — Airoha 状态页与 LuCI 插件
- XxEasyMesh 2.0.3 — 随仓库分发的 aarch64 预编译包

刷机有变砖风险，请先备份原厂 flash 与 PON / 校准数据。
