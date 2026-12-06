# HANDOVER.md

**文档用途：** 作为新对话生成最终 `PROMPT.md` 的唯一需求基线。  
**项目状态：** 架构审查完成，尚未生成最终 `PROMPT.md`。  
**目标：** 为一台现有 Arch Linux 单机建立安全、可维护、可监控、可备份、支持未来扩展的家庭实验室服务器。  
**重要约定：** 本文中标记为“必须”“禁止”“不得”的要求均为刚性约束，不得自行弱化、替换或省略。

---

# 0. 新对话的首要任务与工作规则

新对话的任务不是重新设计 HomeLab，而是根据本交接文档生成一份完整、可执行、工程质量高的 `PROMPT.md`。

生成前必须完整阅读本文，识别所有已确认决定、硬性约束、待填变量、兼容性风险和验收条件。

## 0.1 生成规则

1. 不得要求用户重复已经确认的信息。
2. 不得擅自改变已经确认的架构决定。
3. 不得把未确认的建议描述为用户已确认的决定。
4. 不得虚构域名、IP、UUID、UID/GID、Token、密码、证书、文件路径或软件兼容性。
5. 不得将不确定的配置写成已经验证的事实。
6. 对需要根据部署时最新版本确定的配置，必须查阅官方文档和官方兼容矩阵。
7. 必须优先使用官方镜像、官方文档、官方配置示例。
8. 对第三方镜像、非官方插件和非官方脚本必须说明原因、来源及风险。
9. 所有容器服务必须尽可能使用 Quadlet 和 systemd 管理。
10. 必须提供完整的部署、验证、升级、回滚、备份和恢复流程。
11. 必须把所有密钥、凭据、密码和 Token 排除在 Git 版本控制之外。
12. 必须提供清晰的目录结构、命名规则、依赖关系和权限设计。
13. 必须将尚未确定的环境变量集中整理，部署时询问或要求用户填写，不得自行猜测。
14. 不得为了简化文档而省略故障恢复、数据保护和安全边界。
15. 不得只给出概念性建议，必须提供可执行配置、命令、文件内容或明确的操作步骤。

## 0.2 文档质量门槛

最终 `PROMPT.md` 必须满足：

- 完整性：覆盖本文所有服务和约束。
- 可执行性：每个部署步骤有明确输入、操作和验收。
- 可维护性：配置有注释、命名统一、目录清楚。
- 可恢复性：关键服务有备份和恢复流程。
- 安全性：权限最小化，秘密信息独立管理。
- 可验证性：关键配置必须有验证命令或测试。
- 可追溯性：版本、镜像、官方文档和兼容性选择有依据。
- 可扩展性：未来可增加磁盘、服务、主机和管理节点。
- 一致性：服务名、目录名、Secret 名、网络名、数据库名和 systemd 单元命名必须一致。
- 无破坏性：禁止对现有系统和磁盘执行未经批准的破坏性操作。

如发现需求冲突，应先列出冲突并解释，不能自行选择一个方案悄悄覆盖另一个方案。

---

# 1. 硬件与现有系统

## 1.1 硬件

- CPU：Intel Core i5-6300HQ
- GPU：NVIDIA GeForce 940MX
- RAM：8GB
- SSD 1：128GB，设备 `/dev/sdb`
- SSD 2：480GB，设备 `/dev/sda`

## 1.2 操作系统

- Arch Linux
- Linux LTS 内核
- rootless Podman
- Quadlet
- systemd
- firewalld
- Btrfs 快照与恢复体系

系统已经安装完成，不能按照全新安装系统的方式重新部署。

## 1.3 初始账户

当前已有：

- `root`
- `admin`：具备 sudo 权限

以下账户尚不存在，需要创建：

- `podman`
- `vaultwarden`

`admin` 负责系统管理和 Ansible，不部署容器服务。

`podman` 负责普通 rootless 容器。

`vaultwarden` 负责 Vaultwarden 独立运行环境。

必须固定服务账户 UID/GID，并将其集中定义为变量。不能在多个配置文件中各自猜测 UID/GID。

---

# 2. 磁盘与文件系统

## 2.1 当前布局

- `/dev/sdb`：128GB SSD，Btrfs。
- `/dev/sda`：480GB SSD，ext4。
- `/dev/sda` 挂载在 `/sda`。
- `/sda` 与 `/home`、`/usr` 平级。

`/dev/sdb` 的 Btrfs 已建立 root、home、log、pacman cache 等独立子卷。

`/dev/sda` 已配置完成，作为应用和用户数据存储空间。

## 2.2 刚性约束

**禁止：**

- 重新分区。
- 格式化任何现有分区。
- 重建文件系统。
- 擅自改变 Btrfs 子卷布局。
- 擅自改变 `/sda` 挂载点。
- 覆盖现有用户数据。
- 将 `/sda` 改为其他挂载路径。
- 将系统关键目录迁移到 `/sda`。
- 未验证挂载状态就写入数据目录。

所有磁盘操作必须先读取并核对：

- 设备名称。
- UUID。
- 文件系统类型。
- 挂载点。
- 挂载选项。
- 可用空间。
- 目录是否已有数据。

部署前必须使用 `findmnt`、`lsblk`、`blkid` 等工具验证现状。

任何涉及分区、格式化、文件系统重建或数据删除的操作，都必须停止并要求用户明确确认。

## 2.3 存储分配原则

系统本身放在 `/dev/sdb`。

应用、容器镜像、appdata 和用户数据放在 `/sda`。

必须严格区分：

- 容器镜像。
- 容器可写层。
- 应用配置。
- 应用持久化数据。
- 用户文件。
- 数据库数据。
- 缓存。
- 备份。
- 日志。

目录名称必须使用 `appdata`，禁止错误使用 `apps` 代替。

建议目录布局需要在最终 PROMPT.md 中完整设计，至少包含：

```text
/sda/
├── containers/
│   ├── images/
│   └── storage/
├── appdata/
│   ├── vaultwarden/
│   ├── nextcloud/
│   ├── bentopdf/
│   ├── jellyfin/
│   ├── paperless-ngx/
│   ├── technitium/
│   ├── prometheus/
│   └── grafana/
├── data/
│   ├── nextcloud/
│   ├── jellyfin/
│   └── paperless-ngx/
└── backups/
```

这是结构建议，不代表所有路径已经存在。最终设计必须明确各服务的真实数据目录和权限。

PostgreSQL 数据目录、Valkey 数据目录、Prometheus TSDB、Grafana 数据目录必须分别设计，不能混在应用配置目录里。

容器镜像与 appdata 必须分离。

---

# 3. Btrfs、快照和系统恢复

已配置或计划使用：

- Snapper
- 自动快照
- GRUB 快照启动集成
- `snap-pac`
- grub-btrfs

要求：

1. 使用 Snapper 管理 Btrfs 快照。
2. 使用 `snap-pac` 在 Pacman 操作前后创建快照。
3. 保留 GRUB 快照启动能力。
4. 提供快照恢复流程。
5. 解释启动快照与正式回滚之间的区别。
6. 不得把 grub-btrfs 自动启动快照等同于自动回滚。
7. 对系统升级、关键配置变更和内核升级提供回滚流程。

系统没有磁盘加密，不能擅自引入 LUKS 或要求重新加密现有磁盘。

---

# 4. 容器运行架构

## 4.1 Podman

使用 rootless Podman 运行普通应用容器。

普通服务统一由 `podman` 用户管理。

Vaultwarden 使用独立 `vaultwarden` 用户和独立 rootless Podman 环境。

Technitium 使用 rootful Podman。

其他服务不允许无理由使用 rootful 容器。

## 4.2 Quadlet

所有容器服务必须优先使用 Quadlet。

必须覆盖适用的 Quadlet 类型：

- `.container`
- `.network`
- `.volume`
- `.pod`
- `.kube`
- `.build`
- `.image`

不要求每一种类型都必须使用，但必须根据实际用途判断，不能遗漏适用的类型。

所有服务必须写明：

- `Wants=`
- `Requires=`
- `After=`
- 网络依赖。
- 存储依赖。
- 数据库依赖。
- Secret 依赖。
- 启动顺序。

必须正确区分 systemd 的 Wants、Requires 和 After 的语义，不能将它们当作同义词。

## 4.3 镜像选择

优先级：

1. 官方镜像。
2. 官方提供的 Alpine 镜像。
3. 官方提供的其他发行版镜像。
4. 有充分理由时才考虑可信第三方镜像。

Alpine 优先，但不能为了使用 Alpine 而选择非官方或不受支持的镜像。

版本策略：

- Vaultwarden：固定稳定版。
- Nextcloud：固定稳定版。
- Prometheus：固定稳定版。
- Grafana：固定稳定版。
- Technitium：固定稳定版。
- Paperless-ngx：固定稳定版。
- 其他容器：允许 `latest`。

即使允许 `latest`，生产环境也必须有更新前备份、更新后验证和回滚流程。

对关键服务必须说明镜像标签、版本来源、更新策略和兼容性。

## 4.4 容器描述

`.container` 文件中的 `Description=` 必须遵循：

```text
<server name> (<the slogan of the program or one-sentence introduction>)
```

括号中必须是真正介绍程序用途的内容。

禁止使用 `(rootless)`、`(container)` 这类没有实际介绍意义的描述。

---

# 5. 网络设计

## 5.1 网络分层

至少建立：

- `backend-network`
- `monitoring-network`
- `ingress-network`

允许根据服务需要增加其他网络。

`backend-network` 不得直接对外暴露。

数据库、缓存和内部 API 只能被必要的应用访问。

必须尽可能减少服务加入网络的数量，避免所有服务无差别互通。

## 5.2 网络职责

`backend-network`：

- Nextcloud 与 PostgreSQL。
- Paperless-ngx 与 PostgreSQL。
- 各应用与各自的 Valkey。
- 必要的内部服务通信。

`monitoring-network`：

- Prometheus。
- Grafana。
- Alertmanager。
- 必要的监控目标。

`ingress-network`：

- 仅在确有需要时使用。
- Caddy 是宿主机原生服务，容器通过 localhost 高位端口接受代理访问。
- 不得因为建立 ingress-network 就把数据库或内部管理接口暴露出去。

必须根据具体服务确定网络关系，不能为了方便将所有服务加入同一网络。

## 5.3 端口发布

- 容器服务尽量只绑定 `127.0.0.1` 的高位端口。
- 不需要外部访问的服务不发布端口。
- 数据库绝不发布到 LAN 或公网。
- 管理接口不发布公网。
- Caddy 负责对外 HTTP/HTTPS 入口。
- firewalld 必须有明确的 LAN、Tailscale 和本机访问规则。

## 5.4 Podman API

Podman API Socket 只允许受控访问。

禁止通过 TCP 暴露 Podman API。

只读挂载 Socket 并不意味着 API 本身只读。

podman-exporter 的权限必须最小化，文档必须解释 Socket 所带来的实际权限风险。

如果无法安全限制权限，必须提供不启用该 exporter 的替代方案。

---

# 6. 反向代理、Cloudflare 与 Tailscale

## 6.1 Caddy

Caddy 使用宿主机原生 systemd 服务，不容器化。

使用独立系统账户。

最小权限原则：

- 仅授予绑定 80/443 所需能力。
- 优先使用 `CAP_NET_BIND_SERVICE`。
- 不授予不必要的 root 权限。
- 限制文件系统和网络访问。
- 配置日志轮转和服务重启策略。

Caddy 负责：

- HTTP/HTTPS 入口。
- TLS。
- 反向代理。
- 请求头处理。
- 真实客户端 IP 处理。
- 按服务配置访问限制。
- 必要的速率限制。

## 6.2 Cloudflare Tunnel

使用 Cloudflare Dashboard 创建和管理 Remote-managed Tunnel。

服务器端运行宿主机原生 `cloudflared` systemd 服务。

使用独立系统账户。

Tunnel Token 使用 Podman Secret 或适当的系统凭据机制保存，不得写入 Git。

服务器不通过 cloudflared CLI 创建 Tunnel。

Tunnel 采用 outbound-only 方式。

禁止为了 Tunnel 而配置路由器公网入站端口转发。

公网流量路径：

```text
Internet
  -> Cloudflare
  -> Cloudflare Tunnel
  -> cloudflared
  -> Caddy
  -> Local service
```

cloudflared 不得直接绕过 Caddy 访问应用容器。

## 6.3 TLS

必须详细设计：

- Cloudflare Edge TLS。
- Tunnel 到 origin 的 TLS。
- Caddy 的证书获取与更新。
- LAN/Tailscale 访问的 HTTPS。
- DNS-01 验证。
- Cloudflare DNS API Token 权限。

不得全局关闭 TLS 验证。

如果使用 Caddy Cloudflare DNS 插件，必须核对插件来源、安装方法、版本兼容性和构建方式。

DNS API Token 必须最小权限，不得复用 Email Sending Token。

## 6.4 统一域名要求

所有应用始终使用同一个正式域名。

例如：

- `nextcloud.example.com`
- `vaultwarden.example.com`
- `bentopdf.example.com`
- `jellyfin.example.com`
- `paperless.example.com`

禁止为 LAN、Tailscale 和公网分别使用不同应用域名。

同一域名通过不同 DNS 解析路径访问同一服务。

正常情况下优先 LAN；外出使用 Tailscale；临时向其他人开放服务时使用 Cloudflare Tunnel。

如果无法确保纯 LAN 访问，允许使用 Tailscale 作为替代路径，但不能牺牲服务正常功能。

## 6.5 公网发布策略

| 服务 | Cloudflare Tunnel 公网发布 |
|---|---|
| Vaultwarden | 禁止 |
| Nextcloud | 允许 |
| BentoPDF | 允许，必须使用 Cloudflare Access |
| Jellyfin | 禁止，保留未来可选配置 |
| Paperless-ngx | 禁止，保留未来可选配置 |
| Grafana | 禁止 |
| Prometheus | 禁止 |
| Technitium | 禁止 |
| Cockpit | 禁止 |

Cloudflare Access 仅保护经过 Cloudflare 的公网访问。

LAN/Tailscale 直连不经过 Cloudflare Access。

Cockpit 只能 LAN/Tailscale 访问，绝对禁止公网暴露。

## 6.6 Cloudflare 上传限制

必须记录 Cloudflare 不同套餐的请求体大小限制，并在部署时核对当前实际套餐。

Nextcloud 大文件优先通过 LAN/Tailscale 直连。

必须测试：

- Web 浏览器上传。
- Android 客户端上传。
- 桌面同步客户端。
- Nextcloud 分块上传。
- Cloudflare 公网访问时的大文件行为。

不得假设启用分块上传就一定绕过所有代理限制。

---

# 7. DNS 设计

## 7.1 Technitium

Technitium 使用 rootful Podman。

负责：

- LAN DNS。
- Tailscale DNS。
- Split Horizon。
- 内部基础设施域名。
- 应用正式域名的内部覆盖记录。

不接管 DHCP。

路由器继续管理 DHCP。

路由器支持自定义 DNS，DHCP 向 LAN 客户端下发 Technitium 地址。

## 7.2 DNS 域名

内部基础设施使用：

```text
.home.arpa
```

应用仍然使用真实正式域名，例如：

```text
nextcloud.example.com
vaultwarden.example.com
```

Technitium 对应用正式域名配置内部 DNS override。

## 7.3 宿主机 DNS

宿主机不依赖 Technitium 作为默认 DNS。

使用 Cloudflare DNS 等外部 DNS。

NetworkManager 配置指定域名路由，将需要内部解析的域名交给 Technitium。

必须防止 DNS 转发循环。

## 7.4 Tailscale DNS

在 Tailscale 管理控制台配置：

- Technitium nameserver。
- Split DNS。
- 必要的 ACL 或 Grants。
- UDP/TCP 53 访问权限。

Android 设备安装 Tailscale。

不需要 Exit Node。

## 7.5 DNS 验收

必须实际测试：

- LAN 客户端解析。
- Tailscale 客户端解析。
- 宿主机外部 DNS。
- NetworkManager 域名路由。
- Split Horizon。
- 容器 NAT 对来源 IP 识别的影响。
- DNS 服务重启后的恢复。

不得只依赖配置文件静态检查。

---

# 8. 应用服务清单

以下服务属于本项目的目标范围。

## 8.1 Vaultwarden

- 独立 `vaultwarden` 系统账户。
- 独立 rootless Podman。
- 独立 PostgreSQL 实例。
- 独立网络。
- 独立 appdata。
- 独立 Secret。
- 使用正式域名作为 `DOMAIN`。
- 禁止公网发布。
- 允许 LAN/Tailscale。
- 禁止公开注册。
- 禁止匿名访问。
- 禁用 `/admin`。
- 不设置 `ADMIN_TOKEN`。
- 确保 `config.json` 不存在 `admin_token`。
- 保留 Web Vault 用户界面。

首次初始化：

1. 仅允许 LAN/Tailscale 访问。
2. 暂时开启注册。
3. 创建自己的初始账户。
4. 确认账户正常。
5. 关闭注册。
6. 检查匿名注册确实不可用。
7. 验证 `/admin` 不可访问。

SMTP：

- Cloudflare Email Service 为首选。
- Outlook 传统凭证配置作为历史兼容备用。
- 必须在部署时进行实际邮件测试。

## 8.2 Nextcloud

- 固定稳定版。
- 使用 PostgreSQL。
- 使用独立 Valkey 实例 `nextcloud-cache`。
- Valkey 必须密码认证。
- 独立 appdata 和用户数据。
- 使用正式域名。
- 正确配置 trusted domains。
- 正确配置 trusted proxies。
- 正确配置 HTTPS、URL 和 CSRF 相关参数。
- 只信任 Caddy 的真实代理地址。
- 允许 Cloudflare Tunnel 公网发布。
- 不使用 Cloudflare Access 保护 Nextcloud。
- LAN/Tailscale 使用同一正式域名。
- 使用 Cloudflare Email Service SMTP。
- 测试大文件和分块上传。
- 办公套件不在项目范围内。

## 8.3 BentoPDF

- 固定服务目录。
- 允许 Cloudflare Tunnel 公网发布。
- 公网必须经过 Cloudflare Access。
- LAN/Tailscale 可直接访问。
- 不需要数据库，除非实际版本明确要求。
- 配置合理的资源限制。
- 需要评估公开访问带来的滥用风险。
- 配置速率限制和请求资源限制。

## 8.4 Jellyfin

- 初期只使用直接播放。
- 不启用硬件转码。
- GPU 为 NVIDIA GeForce 940MX。
- 暂时不配置 GPU 容器直通。
- 数据目录初期为 `/sda/data/jellyfin`。
- 保留未来新增磁盘或外接硬盘的扩展能力。
- 禁止公网发布。
- LAN/Tailscale 可用。
- 文档保留未来启用转码的独立章节。

## 8.5 Paperless-ngx

- 固定稳定版。
- 使用 PostgreSQL。
- 使用独立 Valkey 实例 `paperless-cache`。
- Valkey 必须密码认证。
- 独立 appdata 和文档数据目录。
- OCR 支持简体中文和英文。
- 限制 OCR 并发。
- Tika 默认不启用，保留可选启停配置。
- Gotenberg 默认不启用，保留可选启停配置。
- 不允许与 Nextcloud 共用 Valkey 实例。
- 不公网发布。
- 使用 Cloudflare Email Service SMTP。
- 正确配置反向代理、trusted proxy 和 URL。

## 8.6 Technitium

- Rootful Podman。
- DNS 服务。
- 内部基础设施域名。
- Split Horizon。
- 不接管 DHCP。
- 不公网发布。
- 仅 LAN/Tailscale 管理。
- 需要评估容器 DNS 端口绑定、UDP/TCP 53 和系统 DNS 冲突。

## 8.7 Prometheus

- 固定稳定版。
- 监控配置文件必须完整、注释充分。
- Rules 拆分为多个文件。
- 配置文件名称不要使用 `-alerts` 后缀。
- 启用 Alertmanager。
- 监控数据保留周期必须考虑 8GB RAM 和 480GB 数据盘空间。
- 必须提供完整 Prometheus 配置文档。
- 不公网发布。

监控目标：

- node-exporter。
- blackbox-exporter。
- podman-exporter。
- smartctl exporter。
- lm-sensors。
- systemd_exporter。

宿主机级 exporter 使用宿主机原生服务。

podman-exporter 也使用宿主机原生服务。

node-exporter 禁用 systemd collector。

启用 textfile collector。

smartctl exporter 用于 SMART 监控。

lm-sensors 用于温度、风扇和传感器数据。

systemd_exporter 用于 systemd 单元状态。

必须说明每个 exporter 的权限和数据来源。

## 8.8 Grafana

- 固定稳定版。
- 使用 Prometheus 数据源。
- 提供 Dashboard JSON 下载地址或完整编写指导。
- 所有 Dashboard 必须说明数据源和 exporter 依赖。
- 不公网发布。
- 只 LAN/Tailscale 访问。

## 8.9 Restic

- 使用宿主机原生方式执行备份任务。
- 不必为了容器化而引入不必要的权限。
- 使用外接 1TB 冷备份盘。
- 冷备份盘为 ext4。
- 不使用 LUKS。
- 定期连接。
- 每周备份。
- 每月恢复验证。
- 独立加密密钥。
- 加密密钥由用户单独手抄保存。
- 不能只保存在服务器上。

必须有：

- 数据备份。
- 数据库备份。
- 配置备份。
- 恢复流程。
- 完整恢复测试。
- 仓库检查。
- 备份保留策略。
- 磁盘未挂载保护。

数据库备份必须使用一致性备份或逻辑备份。

禁止将正在运行的 PostgreSQL data directory 直接复制为可靠备份。

备份前检查：

- 外接磁盘 UUID。
- 挂载点。
- 文件系统类型。
- 是否确实为冷备份盘。
- 可用空间。

未挂载时必须失败退出，禁止将备份写入系统盘或 `/sda`。

## 8.10 Cockpit

- 宿主机管理。
- 原生 systemd 或符合实际需要的安装方式。
- 只 LAN/Tailscale。
- 绝对禁止公网发布。
- 使用系统管理员账户管理。
- 严格控制防火墙访问。

## 8.11 Ansible

- 宿主机原生运行。
- 由 `admin` 用户管理。
- 使用 sudo/become。
- 初期与 HomeLab 服务器位于同一机器。
- 未来支持迁移到独立管理节点。
- 目标是管理未来多台宿主机。
- Inventory、Playbook、Role、Group Vars、Host Vars 结构必须明确。
- 不将秘密信息写入 Git。
- 需要说明 Ansible Vault 或其他秘密管理方式。

---

# 9. PostgreSQL

所有支持 PostgreSQL 的应用使用 PostgreSQL。

普通 `podman` 用户下的应用共用一个 PostgreSQL 实例，但：

- 每个应用独立数据库。
- 每个应用独立数据库角色。
- 每个应用独立密码。
- 不允许应用共用超级用户。
- 不允许应用使用 PostgreSQL superuser。

Vaultwarden 使用独立 PostgreSQL 实例。

PostgreSQL 主版本必须选择所有相关应用共同支持的稳定版本。

当前应重新核对部署时最新官方兼容矩阵，不得盲目认定某个版本永远是最佳版本。

用户之前提出统一使用 PostgreSQL 18 的想法，但最终确认原则是“选择所有应用共同支持的最新稳定主版本”。

所有 PostgreSQL 密码必须使用 Podman Secret。

必须提供：

- 初始化流程。
- 数据库和角色创建。
- 权限设计。
- 备份。
- 恢复。
- 升级。
- 回滚。
- 健康检查。
- 连接测试。

数据库主版本升级必须作为独立维护任务，不能随普通容器更新自动发生。

---

# 10. Valkey

使用两个独立实例：

- `nextcloud-cache`
- `paperless-cache`

必须：

- 各自独立 appdata。
- 各自独立 Secret。
- 各自独立认证密码。
- 不允许服务之间共享实例。
- 不对外发布端口。
- 不允许无认证访问。
- 配置持久化策略时以实际用途和官方建议为依据。
- 资源限制适合 8GB RAM。

---

# 11. Secret 与凭据管理

## 11.1 总体原则

所有 Secret 独立。

Secret 名称以服务名为前缀。

禁止在 Secret 名称中添加 `-password` 后缀。

所有 PostgreSQL 相关命名必须包含 `postgres`，但镜像地址不受此命名规则限制。

示例：

- `vaultwarden-postgres`
- `nextcloud-postgres`
- `paperless-ngx-postgres`
- `nextcloud-valkey`
- `paperless-ngx-valkey`

最终命名必须统一并在文档中给出完整清单。

## 11.2 Secret 创建

随机密码采用：

```bash
openssl rand -hex 32 | podman secret create ...
```

但必须注意：

- 每个服务使用独立随机密码。
- 不得重复使用密码。
- 不得在命令行参数中直接写明文密码。
- 不得将密码写入 Shell History。
- 不得将密码输出到日志。
- 不得提交到 Git。

Vaultwarden、Nextcloud、Paperless 的用户账户密码除外，必须由用户自己设定。

管理员凭据也必须由用户自行设定，不能只通过随机管道生成而导致用户不知道密码。

## 11.3 Quadlet Secret

优先使用：

- `type=mount`
- 显式 `target`
- 应用支持的 `_FILE` 环境变量。

如果应用支持 `PASSWORD_FILE`、`SMTP_PASSWORD_FILE` 等方式，优先使用。

如果应用不支持 `_FILE`，应使用 Podman Secret 的安全环境变量注入方式，并说明其局限。

不能凭空假设应用支持某个 `_FILE` 变量。

Vaultwarden SMTP 密码不支持对应 `_FILE` 配置时，应采用实际支持的 Secret 注入方式。

Alertmanager 支持 `auth_password_file` 时应优先使用文件方式。

## 11.4 管理员凭据

管理员密码必须由用户知道并自行记录。

不使用 KeePassXC。

管理员凭据及恢复材料由用户手抄保管。

必须说明：

- 服务器账户密码。
- Restic 仓库密码。
- 恢复密钥。
- Cloudflare 关键凭据恢复方法。
- Telegram Bot 恢复方法。
- PostgreSQL 管理凭据。
- 各应用管理员账户。

不要把所有凭据只放在同一台服务器。

---

# 12. 邮件服务

## 12.1 首选：Cloudflare Email Service

使用 Cloudflare Email Service 作为主要 SMTP 出口。

当前只给用户本人使用。

因此初始阶段按 Cloudflare Email Service Free 方案设计，但必须记录免费方案限制。

Email Sending 仍处于 Beta，必须在文档中标明。

Cloudflare Email Service 不是完整邮箱服务，不提供传统 IMAP/POP3 邮箱。

SMTP：

- Host：`smtp.mx.cloudflare.net`
- Port：`465`
- TLS：Implicit TLS
- Username：`api_token`
- Password：Cloudflare Email Sending API Token
- Token 权限：Email Sending: Edit

禁止使用 587 STARTTLS 替代上述配置。

Token 必须使用独立 Secret。

不能与 DNS API Token 复用。

## 12.2 发信域名

使用：

```text
notify.example.com
```

作为专用发信域名。

建议发件地址：

```text
vaultwarden@notify.example.com
alerts@notify.example.com
nextcloud@notify.example.com
paperless@notify.example.com
```

每个服务独立发件身份。

如果 Cloudflare Dashboard 不支持子域单独 Onboard，则使用 Dashboard 实际允许的域名或 Zone。

不能假设子域一定可以独立 Onboard。

## 12.3 Cloudflare DNS 配置

必须写入详细操作流程：

1. 登录 Cloudflare Dashboard。
2. 进入 Compute。
3. 进入 Email Service。
4. 进入 Email Sending。
5. Onboard Domain。
6. 选择发信域名。
7. 检查现有 DNS。
8. 按 Dashboard 指引配置 MX、SPF、DKIM。
9. 检查 DMARC。
10. 验证域名状态。
11. 创建 Email Sending Token。
12. 配置 SMTP。
13. 测试每个服务发送邮件。

必须检查现有 DMARC 记录，不得覆盖已有记录。

Cloudflare 可能自动创建：

- `cf-bounce` MX/SPF。
- `cf-bounce._domainkey` DKIM。
- `_dmarc`（仅在没有现有记录时）。

具体以当前 Dashboard 为准。

## 12.4 Outlook 备用配置

用户个人 Outlook.com 账户曾经使用传统凭证方式成功发送邮件。

必须将传统 SMTP 配置保留在文档中，作为历史兼容备用配置。

不能因为当前 Microsoft 文档推荐 OAuth2 就删除用户明确要求保留的传统配置。

但必须注明：

- 该方式是用户此前成功使用过的历史配置。
- 不能保证当前或未来持续可用。
- 部署时必须实际发送测试邮件。
- 如果失效，评估 OAuth2 兼容方式。
- 不得假设 Vaultwarden 原生 SMTP 一定支持 OAuth2。

Cloudflare Email Service 仍为首选。

---

# 13. 通知系统

## 13.1 初始启用

- Email：Cloudflare Email Service。
- Telegram：备用手机通知。

Telegram 使用 Bot API。

必须创建 Bot 并取得：

- Bot Token。
- Chat ID。

Bot Token 和 Chat ID 不写入 Git。

Telegram 需要 Telegram 用户账户。

## 13.2 告警级别

Critical：

- Email。
- Telegram。
- 首次等待 30 秒。
- 重复间隔 1 小时。

Warning：

- Email。
- Telegram。
- 首次等待 30 秒。
- 重复间隔 6 小时。

Info：

- 仅记录。
- 不推送。

Resolved：

- Email。
- Telegram。
- 恢复通知按分组发送。
- 不重复发送恢复通知。

必须正确设计 Alertmanager route、group_wait、group_interval、repeat_interval 和 inhibition rules。

不能让大量相同告警重复轰炸。

## 13.3 ntfy

ntfy 作为第三通知渠道保留完整方案，但初始不启用。

必须在 PROMPT.md 中保留：

- ntfy 服务端 Quadlet。
- 数据目录。
- Secret。
- 用户认证。
- topic 权限。
- Android 客户端配置。
- Tailscale 访问路径。
- Alertmanager webhook 接入。
- 启用步骤。
- 停用步骤。
- 故障排查。

不要求初始启动 ntfy，不增加初始资源负担。

## 13.4 其他通知

Linux 桌面本地通知可以作为可选项。

不要求初始部署。

---

# 14. Prometheus 监控与告警

必须完整配置：

- Prometheus。
- Grafana。
- Alertmanager。
- node-exporter。
- blackbox-exporter。
- podman-exporter。
- smartctl exporter。
- lm-sensors。
- systemd_exporter。

宿主机级 exporter 使用宿主机原生服务。

podman-exporter 使用宿主机原生服务。

node-exporter 禁用 systemd collector。

启用 textfile collector。

SMART 使用 smartctl exporter。

温度等传感器数据使用 lm-sensors。

systemd 状态使用 systemd_exporter。

必须明确：

- exporter 的运行账户。
- 访问权限。
- 监听地址。
- 防火墙规则。
- Prometheus scrape job。
- TLS/认证（如果适用）。
- 数据来源。
- 资源消耗。
- 权限风险。

Prometheus Rules 拆分多个文件。

配置文件名禁止使用 `-alerts` 后缀。

必须有：

- 主机可用性。
- 磁盘空间。
- SMART 状态。
- 温度。
- 内存压力。
- CPU 压力。
- 容器状态。
- PostgreSQL 状态。
- DNS 服务状态。
- Caddy 状态。
- Cloudflare Tunnel 状态。
- 备份任务状态。
- systemd 服务异常。
- 证书有效期。

必须提供完整配置文档和测试命令。

Grafana Dashboard 必须提供 JSON 下载地址或编写指导。

---

# 15. 资源控制

硬件只有 8GB RAM。

必须提供资源分配计划。

至少包含：

- CPU 限制。
- Memory 限制。
- Memory reservation（适用时）。
- PID 限制。
- 日志限制。
- 容器启动顺序。
- OCR 并发。
- Prometheus 数据保留周期。
- PostgreSQL shared buffers 等参数。
- Valkey 内存限制。
- Jellyfin 限制。

不能把所有服务都配置成无限制运行。

不能因为追求高可用而引入不必要的服务和复杂度。

不使用 Kubernetes。

不部署办公套件。

---

# 16. 备份与恢复

## 16.1 冷备份介质

- 1TB 外接硬盘。
- ext4。
- 不使用 LUKS。
- 定期连接。
- 每周备份。
- 每月恢复验证。

## 16.2 Restic

必须使用独立 Restic Repository。

仓库必须加密。

Restic 密码单独手抄保存。

不能只把密码放在服务器上。

备份计划必须覆盖：

- `/etc` 中必要配置。
- Caddy。
- cloudflared。
- firewalld。
- NetworkManager。
- Podman Quadlet。
- Secret 恢复所需资料。
- 所有应用 appdata。
- 用户数据。
- 数据库逻辑备份。
- Prometheus 配置。
- Grafana 配置。
- Ansible 配置。
- DNS 配置。
- 服务清单。
- 恢复文档。

必须区分哪些内容需要备份、哪些内容可以重新下载或生成。

## 16.3 恢复流程

每个持久化服务必须有独立恢复说明。

必须覆盖：

- 单个容器损坏。
- 单个服务数据损坏。
- PostgreSQL 实例恢复。
- Vaultwarden 完整恢复。
- Nextcloud 完整恢复。
- Paperless 完整恢复。
- 系统配置恢复。
- 系统盘损坏。
- `/dev/sda` 数据盘损坏。
- 备份盘损坏。
- Restic 密码丢失。

必须明确 Restic 密码丢失后无法恢复加密仓库的风险。

必须提供每月恢复验证清单。

---

# 17. Cloudflare Access

BentoPDF 公网入口必须通过 Cloudflare Access。

必须：

- 配置 Access Application。
- 配置身份验证方式。
- 限制授权用户。
- 测试未登录访问。
- 测试已登录访问。
- 确认 LAN/Tailscale 访问不被 Access 错误阻断。
- 明确 Access 只保护 Cloudflare 路径。

其他服务不得因为部署了 Access 就被意外公开。

---

# 18. Ansible 与 Git

Ansible 由 `admin` 用户在宿主机原生运行。

初期管理本机，未来管理多台主机。

必须设计：

```text
ansible/
├── ansible.cfg
├── inventory/
├── group_vars/
├── host_vars/
├── playbooks/
├── roles/
└── README.md
```

Git 管理：

- Quadlet 文件。
- Caddy 配置模板。
- Prometheus 配置。
- Grafana Dashboard。
- Alertmanager 配置。
- Ansible。
- 运维文档。
- 部署脚本。
- 验收脚本。

禁止 Git 管理：

- Secret 原文。
- 密码。
- Token。
- 私钥。
- Restic 密码。
- Telegram Bot Token。
- Cloudflare Token。
- 数据库凭据。
- 用户私有数据。

必须提供 `.gitignore` 和秘密信息检查方法。

---

# 19. 服务账户、UID/GID 与权限

必须为以下账户设计权限：

- root。
- admin。
- podman。
- vaultwarden。
- caddy。
- cloudflared。
- exporter 服务账户。
- restic 备份账户（如果需要）。

每个服务必须说明：

- UID。
- GID。
- 文件权限。
- 目录所有者。
- 容器内部用户。
- 宿主机用户映射。
- SELinux 标签（仅在适用时）。
- bind mount 的权限行为。

不得用 `chmod -R 777` 解决权限问题。

不得将整个 `/sda` 授予所有容器。

必须按服务目录分配最小权限。

rootless Podman 的 subuid/subgid 必须正确配置。

---

# 20. 用户数据和未来扩展

Jellyfin 当前数据目录：

```text
/sda/data/jellyfin
```

必须保留未来新增磁盘、外接硬盘和扩展存储的能力。

设计时不要把具体磁盘设备名称硬编码到应用配置中。

尽量通过明确的挂载点和变量实现未来迁移。

Nextcloud、Paperless、Jellyfin 的用户数据必须与容器配置分离。

容器重建不能导致用户数据丢失。

---

# 21. 部署和验收流程

最终 PROMPT.md 必须给出分阶段部署步骤。

建议顺序：

## Phase 0：只读系统检查

- OS 版本。
- Kernel。
- Podman。
- systemd。
- 磁盘。
- UUID。
- 文件系统。
- 挂载点。
- Btrfs 子卷。
- 用户。
- UID/GID。
- 内存。
- zram。
- 网络。
- DNS。
- firewalld。
- Snapper。
- GRUB。

不得修改现有磁盘布局。

## Phase 1：服务账户和目录

- 创建账户。
- 固定 UID/GID。
- 配置 subuid/subgid。
- 创建目录。
- 设置权限。
- 验证挂载。

## Phase 2：Podman 基础设施

- 配置 rootless Podman。
- 配置 rootful Podman。
- 配置 Quadlet。
- 创建网络。
- 创建 Secret。
- 配置日志。
- 配置资源限制。

## Phase 3：基础后端

- PostgreSQL。
- Valkey。
- 健康检查。
- 数据目录。
- Secret。
- 网络隔离。

## Phase 4：应用服务

- Vaultwarden。
- Nextcloud。
- BentoPDF。
- Jellyfin。
- Paperless-ngx。
- Technitium。

逐个部署，逐个验收。

## Phase 5：反向代理和外部访问

- Caddy。
- Cloudflare DNS。
- Cloudflare Tunnel。
- Cloudflare Access。
- Tailscale。
- LAN DNS。
- Split Horizon。

## Phase 6：监控

- Prometheus。
- Grafana。
- Alertmanager。
- Exporters。
- Rules。
- 通知渠道。

## Phase 7：备份

- Restic。
- 冷备份盘。
- 数据库逻辑备份。
- 恢复测试。

## Phase 8：自动化与文档

- Ansible。
- Git。
- README。
- 服务恢复文档。
- 故障排查文档。

## Phase 9：完整验收

所有服务完成独立验收后，再执行端到端验收。

---

# 22. 最终验收标准

以下为必须通过的验收门槛。

## 22.1 系统

- [ ] 系统仍为原有 Arch Linux。
- [ ] LTS 内核正常。
- [ ] `/dev/sdb` 未被格式化或重新分区。
- [ ] `/dev/sda` 未被格式化或重新分区。
- [ ] `/sda` 挂载正确。
- [ ] Btrfs 子卷布局未被破坏。
- [ ] Snapper 正常。
- [ ] zram 和休眠设置未被覆盖。
- [ ] admin 账户可正常 sudo。

## 22.2 容器

- [ ] podman 用户正常。
- [ ] vaultwarden 用户独立。
- [ ] Technitium rootful。
- [ ] 其他服务 rootless。
- [ ] Quadlet 正常生成 systemd 单元。
- [ ] 依赖关系正确。
- [ ] 容器重启后数据保留。
- [ ] Secret 不出现在 Git。
- [ ] 数据目录权限符合最小权限原则。

## 22.3 网络

- [ ] backend-network 不对外开放。
- [ ] 数据库没有公网监听。
- [ ] Caddy 正常监听 80/443。
- [ ] 容器只发布必要端口。
- [ ] firewalld 规则有效。
- [ ] Tailscale 访问正常。
- [ ] Cloudflare Tunnel 正常。
- [ ] 不存在绕过 Caddy 的公网入口。

## 22.4 DNS

- [ ] LAN DNS 正常。
- [ ] Tailscale DNS 正常。
- [ ] `.home.arpa` 正常。
- [ ] 正式应用域名在 LAN 正常解析。
- [ ] 正式应用域名在 Tailscale 正常解析。
- [ ] 宿主机仍能使用外部 DNS。
- [ ] 不存在 DNS 转发循环。
- [ ] Split Horizon 实际测试通过。

## 22.5 安全

- [ ] Vaultwarden 不公网发布。
- [ ] Vaultwarden 注册关闭。
- [ ] Vaultwarden `/admin` 不可用。
- [ ] Vaultwarden 没有 ADMIN_TOKEN。
- [ ] BentoPDF 公网经过 Cloudflare Access。
- [ ] Cockpit 不公网。
- [ ] Grafana 不公网。
- [ ] Prometheus 不公网。
- [ ] Technitium 不公网。
- [ ] PostgreSQL 不对外开放。
- [ ] Podman API 不通过 TCP 暴露。
- [ ] Secret 不进入 Git。
- [ ] 无无理由的 rootful 容器。

## 22.6 邮件与通知

- [ ] Cloudflare Email Sending 域名验证成功。
- [ ] SMTP 465 implicit TLS 正常。
- [ ] Vaultwarden 测试邮件成功。
- [ ] Nextcloud 测试邮件成功。
- [ ] Paperless 测试邮件成功。
- [ ] Alertmanager 邮件正常。
- [ ] Telegram Bot 正常。
- [ ] Critical 告警到达。
- [ ] Warning 告警到达。
- [ ] Resolved 通知到达。
- [ ] Info 不推送。
- [ ] ntfy 默认不启用。

## 22.7 监控

- [ ] Prometheus 正常抓取。
- [ ] Grafana 正常。
- [ ] Alertmanager 正常。
- [ ] node-exporter 正常。
- [ ] blackbox-exporter 正常。
- [ ] podman-exporter 正常（或明确记录因权限安全而采用替代方案）。
- [ ] smartctl exporter 正常。
- [ ] lm-sensors 正常。
- [ ] systemd_exporter 正常。
- [ ] textfile collector 正常。
- [ ] node-exporter systemd collector 已禁用。
- [ ] Rules 正常加载。

## 22.8 备份

- [ ] Restic 仓库初始化。
- [ ] 冷备份盘 UUID 校验。
- [ ] 未挂载时备份安全失败。
- [ ] 数据库一致性备份。
- [ ] 所有持久化服务有备份。
- [ ] Restic 密码独立保存。
- [ ] 恢复测试成功。
- [ ] 恢复说明完整。

## 22.9 资源

- [ ] 8GB RAM 下服务正常。
- [ ] 没有不必要的 Tika/Gotenberg。
- [ ] Jellyfin 硬件转码未启用。
- [ ] Paperless OCR 并发受限。
- [ ] PostgreSQL 有合理资源限制。
- [ ] Valkey 有合理资源限制。
- [ ] Prometheus 保留周期合理。
- [ ] 内存告警有效。

---

# 23. 必须单独核实的官方资料

新对话生成 PROMPT.md 时，必须检查部署时最新官方文档，而不是依赖旧记忆。

至少核实：

- Arch Linux 官方文档。
- Podman 官方文档。
- Quadlet 官方文档。
- systemd 官方文档。
- Caddy 官方文档。
- Caddy Cloudflare DNS 插件官方仓库。
- Cloudflare Tunnel 官方文档。
- Cloudflare Access 官方文档。
- Cloudflare Email Service 官方文档。
- Tailscale DNS 官方文档。
- Technitium 官方文档。
- Vaultwarden 官方配置。
- Nextcloud 官方部署与反向代理文档。
- Paperless-ngx 官方配置文档。
- Jellyfin 官方容器文档。
- PostgreSQL 官方版本支持信息。
- Valkey 官方文档。
- Prometheus 官方文档。
- Alertmanager 官方文档。
- Grafana 官方文档。
- Restic 官方文档。
- Ansible 官方文档。
- firewalld 官方文档。
- Snapper、snap-pac、grub-btrfs 官方或维护者文档。

对每个关键配置，应记录来源和核实日期。

---

# 24. 尚未提供的环境变量

以下信息必须在实际部署前收集，不能猜测：

```text
DOMAIN=
CLOUDFLARE_ZONE=
LAN_SUBNET=
LAN_SERVER_IP=
ROUTER_IP=
TAILSCALE_SERVER_IP=
TAILSCALE_DNS_CONFIGURATION=
SDB_UUID=
SDA_UUID=
COLD_BACKUP_UUID=
COLD_BACKUP_MOUNTPOINT=
ADMIN_UID=
ADMIN_GID=
PODMAN_UID=
PODMAN_GID=
VAULTWARDEN_UID=
VAULTWARDEN_GID=
CADDY_UID=
CADDY_GID=
CLOUDFLARED_UID=
CLOUDFLARED_GID=
PODMAN_SUBUID_RANGE=
PODMAN_SUBGID_RANGE=
RESTIC_REPOSITORY=
CLOUDFLARE_TUNNEL_TOKEN=
CLOUDFLARE_DNS_API_TOKEN=
CLOUDFLARE_EMAIL_SENDING_TOKEN=
TELEGRAM_BOT_TOKEN=
TELEGRAM_CHAT_ID=
```

以上仅为变量模板，不得把真实 Token 或密码放进普通配置文件或 Git。

---

# 25. 最终生成要求

新对话在阅读本文后，应直接进入 `PROMPT.md` 生成工作。

最终产物必须是一份可直接交给具备文件、命令执行和网页检索能力的 AI 编程代理使用的完整任务规范。

它必须明确：

1. 项目背景。
2. 硬件。
3. 现有系统状态。
4. 不可破坏的磁盘约束。
5. 所有服务。
6. 网络结构。
7. DNS。
8. Caddy。
9. Cloudflare。
10. Tailscale。
11. PostgreSQL。
12. Valkey。
13. Podman。
14. Quadlet。
15. Secret。
16. 监控。
17. 告警。
18. 通知。
19. 备份。
20. 恢复。
21. Ansible。
22. Git。
23. 目录结构。
24. UID/GID。
25. 安全边界。
26. 资源限制。
27. 部署阶段。
28. 验收标准。
29. 故障排查。
30. 维护和升级。

必须将本文的刚性约束转换成可验证的执行门槛，而不是仅仅在文档中重复描述。

**在生成过程中，不得擅自改变本文已经确认的决定。发现技术兼容性问题时，必须指出具体问题、提供有依据的替代方案，并将需要用户决定的事项单独列出。**

---

**交接结束。**

**下一对话启动指令：**

请完整阅读这份 HomeLab 项目交接文档，以此作为唯一的已确认需求基线。现在开始生成最终 `PROMPT.md`。不要重新进行已经完成的架构讨论，不要要求我重复已确认信息。对必须根据部署时最新版本核实的内容，查阅官方文档。对未提供的环境变量保留明确占位符。将所有刚性约束、部署步骤、安全要求、验收门槛、备份恢复和故障处理完整写入文件。完成后检查全文，确保没有遗漏、冲突或虚构配置。
