# 组件与发布说明

全机型加入 `luci-app-wolultra`（VIKINGYFY/packages 固定提交）和
`luci-app-tailscale`（asvow 固定提交，本体使用 feeds 的 tailscale）。
按 asvow 上游说明，移除后端 Makefile 重复安装的 init/config 条目，
由 LuCI 插件提供匹配的服务及配置，避免 APK 文件归属冲突。
移除 HomeProxy 与 Squishy Bird；按包名排除游戏，同时从构建索引识别其标题，
防止 feeds 将同一游戏改名后继续默认安装。不会按 bird 关键字删除 BIRD 路由协议组件。

磁盘界面统一使用 `luci-app-diskmanager`，来源 VIKINGYFY/packages，
不同时安装 diskman、mini-diskmanager 等重复前端。
磁盘界面及华为 5G 壳子六项驱动仅装入当前源码启用外接 USB 的设备：

| 机型 | 磁盘界面 / 华为 USB 驱动 |
| --- | --- |
| HG5585F CT/CU，含 USB-SFP 变体 | 保留 |
| HM2004-DU | 保留 |
| XG-040G-MD UBI，含 USB-SFP 变体 | 保留 |
| ZN515XG-D | 保留 |
| XG-040G-MF 普通 / UBI | 保留 |
| HG5382A、W1700K UBI、XG2010G、XG-040G-TF UBI、UNG00A、ZN504XG-D | 不安装 |

依据：pbs05/ponwrt 的 `target/linux/airoha/image/an7581.mk`、`an7583.mk` 及对应 DTS。
XG2010G 的 USB PCS 用于以太网 SerDes，不等于支持外部 USB 外设。
这是当前源码可用能力，改装板或源码以后启用的 USB 需要另外确认。
AN4475 扩展配置不在此公开全家桶机型表中，保留已有 USB 选择。

混合平台构建中，USB 包编译为模块并分配到各自设备的 rootfs，
无 USB 机型还会写入明确的包排除项。配置展开后检查新增包，
全家桶发布前再次逐机型检查实际 `.manifest`，缺失或误装则停止发布。

FRP 客户端用于通过远端 FRP 服务器访问内网服务；
UPnP IGD、PCP/NAT-PMP 用于让局域网应用自动申请端口映射。
本次保留这些组件，没有修改它们的启用状态或端口映射权限。

两种固件发布工作流均从实际源码 remote、分支输入、完整 Git SHA 和产物清单生成说明。
列出真实内核版本、LuCI 插件并集及逐机型列表。LAN 默认值仍为 192.168.1.1、无密码；
无线名称及加密遵循本项目源码与机型的首次启动配置，不照抄其他项目的 OWRT 开放网络设置。
保留旧配置升级时沿用设备原有设置。

Zashboard 继续使用已合并的内置逻辑：编译时下载完整 `dist.zip`（含字体），
安装到 `/etc/nikki/run/ui/zashboard/`；新配置默认 UI 路径 `ui`、名称 `zashboard`。
详见 [内置面板说明](offline-zashboard.zh-CN.md)。
