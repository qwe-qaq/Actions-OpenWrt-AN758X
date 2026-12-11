# PonWrt CI — Airoha AN758x PON 固件云编译

面向 Airoha **AN7581 / AN7583** PON 光猫的 GitHub Actions 编译仓库。项目基于 P3TERX Actions-OpenWrt 模板重构，源码默认使用 [pbs05/ponwrt](https://github.com/pbs05/ponwrt)（`master` 分支），提供机型选择、滚动构建缓存、插件裁剪、固件发布与日常缓存维护能力。

> 适合希望不搭建本地编译环境，直接通过 GitHub Actions 构建 OpenWrt/PonWrt 固件的用户。

## 目录

- [特性概览](#特性概览)
- [支持的设备](#支持的设备)
- [快速开始](#快速开始)
- [工作流说明](#工作流说明)
- [构建参数](#构建参数)
- [插件与功能开关](#插件与功能开关)
- [构建缓存说明](#构建缓存说明)
- [NPU 固件](#npu-固件)
- [加密加速](#加密加速)
- [常见问题排查](#常见问题排查)
- [已知限制](#已知限制)
- [致谢](#致谢)

## 特性概览

- 支持 **AN7581 / AN7583** 两类 SoC，可按设备 `profile` 精准构建。
- GitHub Actions 手动触发，无需本地准备 OpenWrt 编译环境。
- 采用滚动缓存机制，分别缓存 host 工具、交叉工具链与 ccache。
- 提供依赖缓存预热、保活、清理工作流。
- 可选择使用 runner 预编译 Go / Rust / LLVM，显著缩短首次构建时间。
- 内置常用 LuCI 应用、DNS/代理工具、Tailscale、EasyTier 等可选组件。
- 仅成功构建固件的 `firmware` 任务发布 Release；工具链预热不发布。

## 支持的设备

### AN7581

| Profile | 说明 |
|---|---|
| `fiberhome_hg5382a` | FiberHome HG5382A |
| `fiberhome_an4475-g2` | FiberHome AN4475-G2；构建时源码必须选择 `fork` |
| `fiberhome_hg5585f-ct` | FiberHome HG5585F-CT |
| `fiberhome_hg5585f-cu` | FiberHome HG5585F-CU |
| `gemtek_xg2010g` | Gemtek XG2010G |
| `nokia_xg-040g-md-ubi` | Nokia XG-040G-MD（UBI） |
| `nokia_xg-040g-tf-ubi` | Nokia XG-040G-TF（UBI） |
| `unionman_ung00a` | Unionman UNG00A |
| `znxt_zn504xg-d` | ZNXT ZN504XG-D |
| `znxt_zn515xg-d` | ZNXT ZN515XG-D |
| `h3c_hm2004-du` | H3C HM2004-DU；依赖私有仓库与额外凭证 |

### AN7583

| Profile | 说明 |
|---|---|
| `nokia_xg-040g-mf` | Nokia XG-040G-MF |
| `nokia_xg-040g-mf-ubi` | Nokia XG-040G-MF（UBI） |

### 特殊机型注意

- **`fiberhome_an4475-g2`**：板级 DTS 与 profile 位于 `qwe-qaq/ponwrt@master`，`source` 必须选择 **fork**；若选择上游 `pbs05/ponwrt`，会在配置校验阶段失败。
- **`h3c_hm2004-du`**：依赖私有仓库 `openwrt-fttr`、FTTR 驱动/控制端/FPGA 固件及 `luci-app-fttr`。缺少凭证时 `diy-part1.sh` 会主动退出。

## 快速开始

GitHub Actions 免费 runner 单次任务存在时间上限。首次执行通常包含工具链、内核和软件包编译，建议按以下顺序进行：

1. 在仓库 **Actions** 页面运行 **Warm Build Cache**：
   - `soc`：同时选择 `an7581` 与 `an7583`
   - `prebuilt_host`：选择“预编译”
   - 目的：建立 host 工具与交叉工具链缓存
2. 运行 **Build PonWrt**：
   - 选择目标 `soc`
   - 选择对应 `profile`
   - `scope`：选择 `firmware`
   - `prebuilt_host`：建议与预热时保持一致
3. 编译完成后：
   - 若开启 Release 发布，可在仓库 Releases 页面下载固件；
   - 若关闭发布，可从对应 workflow run 的 Artifacts 下载。

> 预热不是必选步骤。缓存采用滚动模式，即使跳过预热，首次固件构建成功后也会保存工具链缓存；预热主要用来降低首次构建超时概率。

## 工作流说明

| 工作流 | 触发方式 | 作用 |
|---|---|---|
| `build-ponwrt.yml` | 手动 | 恢复缓存 → 编译 → 保存新缓存 → 清理旧代缓存 |
| `warm-cache.yml` | 手动 / 每周一 03:17 | 预热工具链缓存 |
| `cache-keepalive.yml` | 每 3 天 | 实际恢复缓存，避免 7 天未访问被回收 |
| `cache-clean.yml` | 手动 / 每周一 04:20 | 清理旧缓存或 Release 备份 |

## 构建参数

### `build-ponwrt.yml`

| 参数 | 可选值 | 说明 |
|---|---|---|
| `source` | `pbs05/ponwrt` / `fork` | 编译源码仓库；必须与缓存预热时一致 |
| `branch` | 默认 `master` | 源码分支 |
| `soc` | `an7581` / `an7583` | 目标 SoC |
| `profile` | 机型列表 / `all` | 设备标识；填写错误会在校验阶段退出 |
| `scope` | `firmware` / `toolchain-only` | 前者产出固件，后者仅构建工具链缓存 |
| `prebuilt_host` | `true`（默认）/ `false` | 是否使用 runner 内置 Go / Rust / LLVM |
| `ignore_cache` | `false` / `true` | 跳过缓存恢复并强制重编，但仍会写入新缓存 |
| `upload_release` | `true` / `false` | 发布到 Release，或仅保留 Artifact |
| `opt_arm64ce` | `0` / `1` | ARM64 Crypto Extensions 加速 |
| `opt_chacha` | `0` / `1` | ChaCha20 优化 |
| `opt_eip93` | `0` / `1` | EIP93 加密引擎，通常建议保持关闭 |

### 缓存一致性要求

缓存键包含源仓库、分支、SoC 与 host 模式。以下任意项发生变化，都可能导致缓存无法精确命中：

- `source`
- `branch`
- `soc`
- `prebuilt_host`

因此，**预热与正式构建必须使用相同配置**。

## 插件与功能开关

插件开关统一位于 `diy-part1.sh`，默认大多为开启。关闭某个插件时，建议同步修改两处：

1. 在 `diy-part1.sh` 中将对应 `ADD_xxx=false`；
2. 在 `configs/an7581.config` / `configs/an7583.config` 中删除或注释对应 `CONFIG_PACKAGE_xxx=y`。

只改脚本时，`make defconfig` 可能移除配置项；只改配置时，则可能白白拉取源码仓库。两处一致可避免构建结果不确定。

| 开关 | 组件 | 备注 |
|---|---|---|
| `ADD_AIROHA_NPU` | `luci-app-airoha-npu` | NPU 卸载、CPU 频率、Frame Engine、PPE 流表 |
| `ADD_LUCI_APP` | NAT 模式、PON 状态、IGMP Proxy | 提供常用 LuCI 管理页面 |
| `ADD_FLUENT` | `luci-theme-fluent` | 可与 Argon / Bootstrap 共存 |
| `ADD_PASSWALL` | PassWall、Xray、sing-box | 本体优先使用 feeds |
| `ADD_OPENCLASH` | OpenClash | 会引入 Ruby，首次构建增加约 20–40 分钟 |
| `ADD_MOSDNS` | MosDNS | LuCI 前端 + feeds 本体 |
| `ADD_SMARTDNS` | SmartDNS | LuCI 前端 + feeds 本体 |
| `ADD_TAILSCALE` | Tailscale | LuCI 前端 + feeds 本体 |
| `ADD_LUCKY` | Lucky | 包含本体 |
| `ADD_OPENLIST` | OpenList 2 | 包含本体 |
| `ADD_EASYTIER` | EasyTier | Rust 组件，编译耗时较长 |
| `ADD_POWEROFF` / `ADD_OWQ_WOL` / `ADD_WATCHDOG` / `ADD_TASKPLAN` | 对应 LuCI 插件 | 电源、唤醒、看门狗、计划任务 |
| `ADD_OAF` | `luci-app-oaf`、appfilter、内核模块 | 包含内核模块 |

### 仅使用 feeds 的组件

MosDNS、SmartDNS、PassWall、Tailscale 的本体已存在于官方 feeds。为避免第三方源与 feeds 出现同名 `Package` 导致索引不确定，本仓库只复制 LuCI 前端，本体统一使用 feeds 版本。

`ADD_FTTR` 及其子开关仅对 `h3c_hm2004-du` 生效，其他设备会自动跳过。

## 构建缓存说明

一份工具链缓存主要由三个部分组成：

- `staging_dir/host*`：host 工具与 hostpkg；
- `staging_dir/tool*`：交叉编译器；
- `.ccache`：编译对象缓存。

缓存分为两条通道：

| 通道 | 介质 | 特点 |
|---|---|---|
| 快速通道 | `actions/cache` | 恢复快，但 7 天无访问可能被回收 |
| 备份通道 | Release `cache-backup` 资产 | 恢复较慢，长期保存 |

恢复顺序为先尝试 `actions/cache`，失败后回退到 Release；保存时两条通道都会写入。Release 备份失败仅产生警告，不会阻断构建。

缓存设计注意点：

- tools / toolchain 是否重编取决于 `staging_dir` 中的 compile 戳；
- hostpkg 的 `build_dir` 戳不一定进入缓存，因此 `source` 模式会在构建结束后保存关键戳；
- 精确命中当前 commit 时，可复用更多编译状态；前缀回退或旧版本备份会触发必要重建；
- `prebuilt_host` 与源码构建 host 工具不共用缓存；
- `dl` 源码包缓存使用周滚动键，在 `make download` 后、编译前保存。

## NPU 固件

NPU 是 Airoha SoC 内置的 RISC-V 协处理器。主机侧驱动随内核构建，并查找以下固件文件：

| 固件 | 路径 | 大小上限 |
|---|---|---|
| RV32 text/rodata | `/lib/firmware/airoha/en7581_npu_rv32.bin` | 2 MiB |
| Data | `/lib/firmware/airoha/en7581_npu_data.bin` | 64 KiB |

AN7583 对应文件名前缀为 `an7583_*`。固件由 PonWrt 自带 `linux-firmware` 提供；在对应配置中启用：

```text
CONFIG_PACKAGE_airoha-en7581-npu-firmware=y
```

编译进 rootfs 后可通过以下命令检查：

```sh
dmesg | grep -i npu
ls -l /lib/firmware/airoha/
```

若文件缺失或名称不匹配，驱动会返回 `-ENOENT`，并表现为 deferred probe；固件超过大小限制则会返回 `-E2BIG`。

## 加密加速

| 开关 | 建议 | 典型场景 |
|---|---|---|
| `opt_arm64ce` | 建议开启 | IPSec、OpenVPN、TLS、dm-crypt |
| `opt_chacha` | 按需开启 | Xray、sing-box、WireGuard |
| `opt_eip93` | 建议保持关闭 | 仅特定大块 IPSec / TLS 场景可能受益 |

AN7581 与 AN7583 的加密能力不同：

- **AN7581**：通常没有 `aes` CPU 特性，AES 主要依赖 NEON 位切片实现；
- **AN7583**：通常支持 `aes pmull sha1 sha2`，可使用 ARM64 Crypto Extensions。

可通过以下命令核对：

```sh
grep -ao 'aes\|pmull\|sha1\|sha2' /proc/cpuinfo | sort -u
cat /proc/crypto | grep -E '^name|^driver|^priority'
openssl speed -evp aes-128-gcm
openssl speed -evp chacha20-poly1305
```

> 内核加密相关符号属于目标内核配置，需要写入对应平台的内核配置文件；仅写入顶层 `.config` 可能被目标配置覆盖。

## 常见问题排查

| 现象 | 建议检查 |
|---|---|
| `make defconfig` 失败 | 查看日志中该步骤末尾约 60 行，以及脚本给出的根因提示 |
| 提示关键包未启用、请检查 feeds | 先确认 defconfig 是否失败；再检查 `tmp/.packageinfo` |
| 下载失败或缺少 crate | 查看 `make download` 输出中的 `ERROR:`，确认网络与源地址 |
| 缓存显示命中但仍全量重编 | 检查缓存恢复后的 stamp 处理、`.build` 写入与 host 模式 |
| 缓存一直未命中 | 比较 `source`、`branch`、`soc`、`prebuilt_host` 是否与预热一致 |
| Artifact 上传失败 | 检查仓库 Actions Artifact 配额与保留期 |
| NPU 未绑定 | 检查内核日志、固件文件名、文件大小及 deferred probe 信息 |

## 已知限制

- 只有 `scope=firmware` 且构建成功时才会发布 Release；`toolchain-only` 不发布固件。
- Release 标签固定为 `<机型>-<分支>` 并会被覆盖，因此每个机型仅保留一份发布固件。
- NPU 主要适用于三层路由模式；纯 AP 桥接场景吞吐可能下降。
- `repository_dispatch` 触发时手动选择参数可能为空，会使用工作流中预设的回退值。

## 致谢

- [P3TERX/Actions-OpenWrt](https://github.com/P3TERX/Actions-OpenWrt)
- [pbs05/ponwrt](https://github.com/pbs05/ponwrt)
- [VIKINGYFY/OpenWRT-CI](https://github.com/VIKINGYFY/OpenWRT-CI)

本仓库仅供固件编译、学习和测试使用；刷机存在变砖风险，请确认设备型号、分区与备份后再操作。
