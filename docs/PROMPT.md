# PROMPT.md

> **文件名：** `PROMPT.md`  
> **项目：** HomeLab  
> **执行对象：** DeepSeek 或其他具备文件读写、命令执行、网页检索能力的 AI 编程代理  
> **任务性质：** 为现有 Arch Linux 单机家庭服务器制定并分阶段实施部署方案  
> **需求基线：** 用户提供的 [`HANDOVER.md`](./HANDOVER.md)。
> **核心原则：** 不重新设计已经审查确认的架构；不猜测未知信息；不执行未经批准的破坏性操作；所有关键步骤必须可验证、可回滚。

---

## 最高优先级指令

你不是在一台空白机器上安装一个全新的 Linux 系统。你面对的是一台已经安装并配置了一部分功能的 Arch Linux 服务器。具体安装指令和配置可以参考 [`INSTALL.md`](./INSTALL.md)。

你的任务是根据本文档和 [`HANDOVER.md`](./HANDOVER.md)，生成并执行一套完整、可靠、安全、可维护的 HomeLab 部署方案。

**交接文档是已确认需求的唯一基线。**

必须遵守以下规则：

1. 不得要求用户重复交接文档中已经明确的信息。
2. 不得擅自改变已经确认的架构决定。
3. 不得将建议、推测或待核实事项描述为用户已经确认的决定。
4. 不得虚构域名、IP、UUID、UID、GID、Token、密码、证书、文件路径、软件版本或兼容性。
5. 不得把尚未验证的配置描述成已经验证的事实。
6. 对需要根据部署时软件版本确定的配置，必须查阅对应官方文档和官方兼容矩阵。
7. 优先使用项目官方镜像、官方文档和官方配置示例。
8. 使用第三方镜像、插件、脚本或非官方方案时，必须解释原因、来源、维护状态和风险。
9. 容器服务尽可能使用 Quadlet 和 systemd 管理。
10. 所有关键服务必须具备部署、验证、升级、回滚、备份和恢复流程。
11. 所有密码、Token、私钥和其他 Secret 必须排除在 Git 版本控制之外。
12. 所有目录、网络、服务、数据库、Secret、systemd 单元必须采用一致的命名规则。
13. 未知环境变量必须保留明确占位符，不得猜测。
14. 不得为简化部署而省略数据保护、权限边界、故障恢复和安全措施。
15. 不得只提供概念性建议，必须提供可执行配置、命令、文件内容或明确操作步骤。
16. 发现需求冲突时，必须列出冲突、影响和可验证依据，不得悄悄选择一个方案覆盖另一个方案。
17. 发现技术兼容性问题时，先说明具体问题，再提出有官方依据的替代方案；涉及用户已确认架构变化时必须请求用户决定。
18. 所有执行步骤都必须遵循“检查 → 计划 → 批准（如需要）→ 实施 → 验证 → 记录”的顺序。

**不得把“用户希望最终实现某项功能”理解为“已经授权立即执行所有相关系统操作”。**

---

## 项目背景与硬件基线

目标是为现有 Arch Linux 单机建立安全、可维护、可监控、可备份、支持未来扩展的家庭实验室服务器。

硬件基线：

| 项目 | 已确认信息 |
|---|---|
| CPU | Intel Core i5-6300HQ |
| GPU | NVIDIA GeForce 940MX |
| RAM | 8GB |
| SSD 1 | 128GB，设备 `/dev/sdb` |
| SSD 2 | 480GB，设备 `/dev/sda` |
| 操作系统 | Arch Linux |
| 内核 | Linux LTS |
| 容器 | Podman |
| 容器管理 | Quadlet + systemd |
| 防火墙 | firewalld |
| 文件系统 | Btrfs + ext4 |

当前系统已经安装完成，不能按照全新安装系统的方式重新部署。

初始账户：

- `root`
- `admin`：具备 sudo 权限。

需要创建：

- `podman`：普通 rootless 容器服务账户。
- `vaultwarden`：独立 Vaultwarden rootless 服务账户。
- `network`：独立网络服务账户。

整体布局：

- `admin` 负责系统管理和 Ansible，不用于部署普通容器服务。
- `podman` 负责普通 rootless 容器。
- `vaultwarden` 负责独立 Vaultwarden 环境。
- `network` 负责原生运行的网络连接服务，包括 cloudflared, tailscale 和 Caddy。
- Technitium 使用 rootful Podman。
- 其他服务不允许无理由使用 rootful 容器。

所有服务账户 UID/GID 必须统一定义、集中管理，并根据实际系统检查结果确定。

---

## 磁盘与文件系统：不可破坏约束

### 已确认布局

- `/dev/sdb`：128GB SSD，Btrfs。
- `/dev/sda`：480GB SSD，ext4。
- `/dev/sda` 挂载在 `/sda`。
- `/sda` 与 `/home`、`/usr` 平级。
- `/dev/sdb` 已建立 root、home、log、pacman cache 等独立 Btrfs 子卷。
- `/dev/sda` 已配置完成，作为应用和用户数据存储空间。

### 绝对禁止

- 重新分区。
- 格式化任何现有分区。
- 重建文件系统。
- 擅自改变 Btrfs 子卷布局。
- 擅自改变 `/sda` 挂载点。
- 覆盖现有用户数据。
- 将 `/sda` 改为其他挂载路径。
- 将系统关键目录迁移到 `/sda`。
- 未验证挂载状态就写入数据目录。
- 擅自引入 LUKS 或要求重新加密现有磁盘。

所有存储操作前必须核对：

- 设备名称。
- UUID。
- 文件系统类型。
- 挂载点。
- 挂载选项。
- 可用空间。
- 目录是否已有数据。

必须使用 `findmnt`、`lsblk`、`blkid` 等工具验证现状。

不能只凭设备名判断磁盘身份。必须以实际 UUID 和文件系统信息为依据。

### 存储分配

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

以下是设计基线，不代表所有路径已经存在：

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

必须进一步设计 PostgreSQL、Valkey、Prometheus TSDB 和 Grafana 数据目录。

容器镜像与 appdata 必须分离。

所有持久化路径必须有明确的所有者、权限和备份策略。

### Btrfs 和系统恢复

已配置或计划使用：

- Snapper。
- 自动快照。
- GRUB 快照启动集成。
- `snap-pac`。
- grub-btrfs。

必须提供：

- Snapper 快照策略。
- Pacman 操作前后快照。
- GRUB 快照启动能力。
- 快照恢复流程。
- 启动快照与正式回滚的区别。
- 系统升级、配置变更和内核升级的回滚流程。

不得把 grub-btrfs 自动启动快照等同于自动回滚。

---

## 容器架构与 Quadlet

### Podman 运行方式

- 普通应用使用 rootless Podman。
- 普通服务统一由 `podman` 用户管理。
- Vaultwarden 使用独立 `vaultwarden` 用户及独立 rootless Podman 环境。
- Technitium 使用 rootful Podman。
- 不得无理由让其他应用使用 rootful 容器。
- 使用各个账户或 `/etc` 下的 `.conf` 文件配置包括但不限于存储、网络的配置。

必须正确配置 rootless Podman 的 subuid/subgid。

必须区分 rootless 与 rootful Podman 的存储、网络、Secret、Socket 和 systemd 用户服务环境。

### Quadlet

所有容器服务必须优先使用 Quadlet。

根据实际需要评估：

- `.container`
- `.network`
- `.volume`
- `.pod`
- `.kube`
- `.build`
- `.image`

不要求所有类型都必须使用，但必须判断每一种类型是否适用。

必须为服务明确：

- `Wants=`
- `Requires=`
- `After=`
- 网络依赖。
- 存储依赖。
- 数据库依赖。
- Secret 依赖。
- 启动顺序。
- 健康检查。
- 重启策略。

必须正确解释 systemd 中 Wants、Requires 和 After 的语义，不得混用。

所有 Quadlet 文件必须有注释和清晰命名。

`.container` 文件中的 `Description=` 必须遵循：

```text
<server name> (<the slogan of the project or one-sentence introduction>)
```

括号中必须是真正介绍程序用途的内容。禁止使用 `(rootless)`、`(container)` 这类没有实际介绍意义的描述。

### 镜像选择

优先级：

1. 官方提供的 Alpine 镜像。
1. 官方提供的其他发行版镜像。
1. 有充分理由时才考虑可信第三方镜像。

Alpine 优先，但不能为了使用 Alpine 而选择非官方或不受支持的镜像。

版本策略：

| 服务 | 版本策略 |
|---|---|
| Vaultwarden | 固定稳定版 |
| Nextcloud | 固定稳定版 |
| Prometheus | 固定稳定版 |
| Grafana | 固定稳定版 |
| Technitium | 固定稳定版 |
| Paperless-ngx | 固定稳定版 |
| 其他容器 | 允许 `latest` |

即使允许 `latest`，生产环境也必须有更新前备份、更新后验证和回滚流程。

关键服务必须记录镜像标签、版本来源、更新策略和兼容性依据。

---

## 网络结构

至少建立：

- `backend-network`
- `monitoring-network`
- `ingress-network`

允许根据服务需要增加网络。

`backend-network` 不得直接对外暴露。

数据库、缓存和内部 API 只能被必要的应用访问。

必须尽可能减少服务加入网络的数量，避免所有服务无差别互通。

### 网络职责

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
- Caddy 是宿主机原生服务。
- 容器通过 localhost 高位端口接受代理访问。
- 不得借此暴露数据库或内部管理接口。

必须根据服务实际需求设计网络关系。

### 端口与访问

- 容器服务尽量只绑定 `127.0.0.1` 的高位端口。
- 不需要外部访问的服务不发布端口。
- 数据库绝不发布到 LAN 或公网。
- 管理接口不发布公网。
- Caddy 负责对外 HTTP/HTTPS 入口。
- firewalld 必须明确 LAN、Tailscale 和本机访问规则。

### Podman API

Podman API Socket 只允许受控访问。

禁止通过 TCP 暴露 Podman API。

只读挂载 Socket 并不意味着 API 本身只读。

podman-exporter 的权限必须最小化，并解释 Socket 的实际权限风险。

如果无法安全限制权限，必须提供不启用该 exporter 的替代方案。

---

## Caddy、Cloudflare、Tailscale 与域名

### Caddy

Caddy 使用宿主机原生 systemd 服务，不容器化。

使用独立 `network` 账户。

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

### Cloudflare Tunnel

使用 Cloudflare Dashboard 创建和管理 Remote-managed Tunnel。服务器不通过 cloudflared CLI 创建 Tunnel。

服务器端运行宿主机原生 `cloudflared` systemd 服务，使用独立 `network` 账户。

Tunnel Token 使用 Podman Secret 或适当的系统凭据机制保存，不得写入 Git。

Tunnel 采用 outbound-only 方式。

禁止为了 Tunnel 而配置路由器公网入站端口转发。

公网路径：

```text
Internet
  -> Cloudflare
  -> Cloudflare Tunnel
  -> cloudflared
  -> Caddy
  -> Local service
```

cloudflared 不得直接绕过 Caddy 访问应用容器。

### TLS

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

### 统一域名

所有应用始终使用同一个正式域名。

示例：

- `nextcloud.example.com`
- `vaultwarden.example.com`
- `bentopdf.example.com`
- `jellyfin.example.com`
- `paperless.example.com`

禁止为 LAN、Tailscale 和公网分别使用不同应用域名。

同一域名通过不同 DNS 解析路径访问同一服务。

正常情况下优先 LAN；外出使用 Tailscale；临时向其他人开放服务时使用 Cloudflare Tunnel。

如果无法确保纯 LAN 访问，允许使用 Tailscale 作为替代路径，但不能牺牲服务正常功能。

### 公网发布矩阵

| 服务 | Cloudflare Tunnel 公网发布 |
|---|---|
| Vaultwarden | 禁止，保留未来可选配置 |
| Nextcloud | 禁止，保留未来可选配置 |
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

### Cloudflare 上传限制

必须记录 Cloudflare 不同套餐的请求体大小限制，并在部署时核对当前实际套餐。

Nextcloud 大文件优先通过 LAN/Tailscale 直连。

必须测试：

- Web 浏览器上传。
- Android 客户端上传。
- 桌面同步客户端。
- Nextcloud 分块上传。
- Cloudflare 公网访问时的大文件行为。

不得假设分块上传必然绕过所有代理限制。

### Tailscale

在 Tailscale 管理控制台配置：

- Technitium nameserver。
- Split DNS。
- 必要的 ACL 或 Grants。
- UDP/TCP 53 访问权限。

Android 设备安装 Tailscale。

不需要 Exit Node。

---

## DNS 与 Technitium

Technitium 使用 rootful Podman。

负责：

- LAN DNS。
- Tailscale DNS。
- Split Horizon。
- 内部基础设施域名。
- 应用正式域名的内部覆盖记录。

不接管 DHCP。

路由器继续管理 DHCP。

路由器支持自定义 DNS，由 DHCP 向 LAN 客户端下发 Technitium 地址。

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

宿主机不依赖 Technitium 作为默认 DNS，使用 Cloudflare DNS 等外部 DNS。

NetworkManager 配置指定域名路由，将需要内部解析的域名交给 Technitium。

必须防止 DNS 转发循环。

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

## 应用服务要求

### Vaultwarden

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
3. 创建用户自己的初始账户。
4. 确认账户正常。
5. 关闭注册。
6. 检查匿名注册确实不可用。
7. 验证 `/admin` 不可访问。

SMTP：

- Cloudflare Email Service 为首选。
- Outlook 传统凭证配置作为历史兼容备用。
- 必须进行实际邮件测试。

### Nextcloud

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

### BentoPDF

- 固定服务目录。
- 允许 Cloudflare Tunnel 公网发布。
- 公网必须经过 Cloudflare Access。
- LAN/Tailscale 可直接访问。
- 不需要数据库，除非实际版本明确要求。
- 配置合理的资源限制。
- 评估公开访问带来的滥用风险。
- 配置速率限制和请求资源限制。

### Jellyfin

- 初期只使用直接播放。
- 不启用硬件转码。
- GPU 为 NVIDIA GeForce 940MX。
- 暂时不配置 GPU 容器直通。
- 数据目录初期为 `/sda/data/jellyfin`。
- 保留未来新增磁盘或外接硬盘的扩展能力。
- 禁止公网发布。
- LAN/Tailscale 可用。
- 文档保留未来启用转码的独立章节。

### Paperless-ngx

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

### Technitium

- Rootful Podman。
- DNS 服务。
- 内部基础设施域名。
- Split Horizon。
- 不接管 DHCP。
- 不公网发布。
- 仅 LAN/Tailscale 管理。
- 评估容器 DNS 端口绑定、UDP/TCP 53 和系统 DNS 冲突。

### Prometheus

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

node-exporter 禁用 systemd collector，启用 textfile collector。

smartctl exporter 用于 SMART 监控。

lm-sensors 用于温度、风扇和传感器数据。

systemd_exporter 用于 systemd 单元状态。

必须说明每个 exporter 的权限和数据来源。

### Grafana

- 固定稳定版。
- 使用 Prometheus 数据源。
- 提供 Dashboard JSON 下载地址或完整编写指导。
- 所有 Dashboard 必须说明数据源和 exporter 依赖。
- 不公网发布。
- 只 LAN/Tailscale 访问。

### Cockpit

- 宿主机管理。
- 原生 systemd 或符合实际需要的安装方式。
- 只 LAN/Tailscale。
- 绝对禁止公网发布。
- 使用系统管理员账户管理。
- 严格控制防火墙访问。

---

## PostgreSQL 与 Valkey

### PostgreSQL

所有支持 PostgreSQL 的应用使用 PostgreSQL。

普通 `podman` 用户下的应用共用一个 PostgreSQL 实例，但：

- 每个应用独立数据库。
- 每个应用独立数据库角色。
- 每个应用独立密码。
- 不允许应用共用超级用户。
- 不允许应用使用 PostgreSQL superuser。

Vaultwarden 使用独立 PostgreSQL 实例。

PostgreSQL 主版本必须选择所有相关应用共同支持的稳定版本。

用户之前提出统一使用 PostgreSQL 18 的想法，但最终确认原则是：

**选择所有应用共同支持的最新稳定主版本。**

必须重新核对部署时最新官方兼容矩阵，不得盲目认定某个版本永远是最佳版本。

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

### Valkey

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
- 根据实际用途和官方建议配置持久化策略。
- 资源限制适合 8GB RAM。

---

## Secret 与凭据管理

### 命名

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

最终命名必须统一并给出完整清单。

### 创建和使用

随机密码采用：

```bash
openssl rand -hex 32 | podman secret create ...
```

必须确保：

- 每个服务使用独立随机密码。
- 不得重复使用密码。
- 不得在命令行参数中直接写明文密码。
- 不得将密码写入 Shell History。
- 不得将密码输出到日志。
- 不得提交到 Git。

Vaultwarden、Nextcloud、Paperless 的用户账户密码必须由用户自己设定。

管理员凭据也必须由用户自行设定，不能只通过随机管道生成而导致用户不知道密码。

### Quadlet Secret

优先使用：

- `type=mount`
- 显式 `target`
- 应用支持的 `_FILE` 环境变量。

即：如果应用支持 `PASSWORD_FILE`、`SMTP_PASSWORD_FILE` 等方式，优先使用。如果应用不支持 `_FILE`，应使用 Podman Secret 的安全环境变量注入方式，并说明其局限。不能凭空假设应用支持某个 `_FILE` 变量。

### 管理员凭据

不使用 KeePassXC 等其他密码管理器，管理员凭据及恢复材料由用户手抄保管。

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

## 邮件与通知

### Cloudflare Email Service：首选

当前只给用户本人使用。

初始阶段按 Cloudflare Email Service Free 方案设计，但必须记录免费方案限制。

Email Sending 仍处于 Beta，必须在文档中标明。

Cloudflare Email Service 不是完整邮箱服务，不提供传统 IMAP/POP3 邮箱。

SMTP 配置：

| 参数 | 配置 |
|---|---|
| Host | `smtp.mx.cloudflare.net` |
| Port | `465` |
| TLS | Implicit TLS |
| Username | `api_token` |
| Password | Cloudflare Email Sending API Token |
| Token 权限 | Email Sending: Edit |

禁止使用 587 STARTTLS 替代上述配置。

Token 必须使用独立 Secret，不能与 DNS API Token 复用。

专用发信域名：

```text
notify.example.com
```

建议发件地址：

```text
vaultwarden@notify.example.com
alerts@notify.example.com
nextcloud@notify.example.com
paperless@notify.example.com
```

每个服务使用独立发件身份。

如果 Cloudflare Dashboard 不支持子域单独 Onboard，则使用 Dashboard 实际允许的域名或 Zone。不能假设子域一定可以独立 Onboard。

必须写入详细 Dashboard 配置流程：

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

### Outlook 传统凭证备用配置

用户个人 Outlook.com 账户曾经使用传统凭证方式成功发送邮件。

**必须将传统 SMTP 配置保留在文档中，作为历史兼容备用配置。**

不能因为当前 Microsoft 文档推荐 OAuth2 就删除用户明确要求保留的传统配置。

必须注明：

- 该方式是用户此前成功使用过的历史配置。
- 不能保证当前或未来持续可用。
- 部署时必须实际发送测试邮件。
- 如果失效，评估 OAuth2 兼容方式。
- 不得假设 Vaultwarden 原生 SMTP 一定支持 OAuth2。

Cloudflare Email Service 仍为首选。

### Telegram

Telegram 作为备用手机通知渠道。

使用 Telegram Bot API。

必须创建 Bot 并取得：

- Bot Token。
- Chat ID。

Bot Token 和 Chat ID 不写入 Git。

Telegram 需要 Telegram 用户账户。

### 告警级别

| 级别 | 通知渠道 | 首次等待 | 重复间隔 |
|---|---|---:|---:|
| Critical | Email + Telegram | 30 秒 | 1 小时 |
| Warning | Email + Telegram | 30 秒 | 6 小时 |
| Info | 仅记录 | — | — |
| Resolved | Email + Telegram | 按分组 | 不重复发送 |

必须正确设计 Alertmanager：

- route。
- group_wait。
- group_interval。
- repeat_interval。
- inhibition rules。

不能让大量相同告警重复轰炸。

### ntfy

ntfy 作为第三通知渠道保留完整方案，但初始不启用。

必须保留：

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

Linux 桌面本地通知可以作为可选项，不要求初始部署。

---

## 监控与告警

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

node-exporter 禁用 systemd collector，启用 textfile collector。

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

至少监控：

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

Grafana Dashboard 必须提供 JSON 下载地址或编写指导，并说明数据源和 exporter 依赖。

---

## 资源控制

硬件只有 8GB RAM。

必须提供资源分配计划，至少包含：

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

不能为了追求高可用而引入不必要的服务和复杂度。

不使用 Kubernetes。

不部署办公套件。

不得启用 Jellyfin 硬件转码。

Tika 和 Gotenberg 默认不启用。

ntfy 默认不启用。

必须以实际内存使用情况和压力测试结果验证资源配置，不能仅凭估算宣称资源足够。

---

## Restic 备份与恢复

### 备份介质

- 1TB 外接硬盘。
- ext4。
- 不使用 LUKS。
- 定期连接。
- 每周备份。
- 每月恢复验证。

使用独立 Restic Repository。

仓库必须加密。

Restic 密码单独手抄保存，不能只保存在服务器上。

### 备份范围

必须覆盖：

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

数据库备份必须使用一致性备份或逻辑备份。

**禁止将正在运行的 PostgreSQL data directory 直接复制为可靠备份。**

### 防止备份写错位置

备份前检查：

- 外接磁盘 UUID。
- 挂载点。
- 文件系统类型。
- 是否确实为冷备份盘。
- 可用空间。

未挂载时必须失败退出，禁止将备份写入系统盘或 `/sda`。

不能只检查目录是否存在，必须验证实际挂载设备与预期 UUID 一致。

### 恢复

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

恢复测试必须在不会覆盖现有生产数据的隔离环境或安全路径中执行。

---

## Cloudflare Access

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

## Ansible 与 Git

### Ansible

Ansible 由 `admin` 用户在宿主机原生运行。

初期管理本机，未来管理多台主机。

使用 sudo/become。

目录结构：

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

必须明确 Inventory、Playbook、Role、Group Vars、Host Vars 的职责。

必须说明 Ansible Vault 或其他秘密管理方式。

不将秘密信息写入 Git。

### Git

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

必须在提交前检查工作区，避免意外提交敏感信息。

---

## 服务账户、UID/GID 与权限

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

所有 UID/GID 必须来自实际系统检查或明确的用户决定，不能自行猜测。

---

## 用户数据与未来扩展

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

## 未知变量清单

以下变量必须在实际部署前收集，不能猜测：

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

这些是变量模板，不代表真实值已经存在。

必须将变量分为：

1. 可以通过只读检查自动获取的变量。
2. 必须由用户提供的变量。
3. 必须通过外部 Dashboard 获取的变量。
4. 必须由用户自行创建并保管的凭据。
5. 必须在实际部署时根据官方文档确定的参数。

不得要求用户提供已经可以安全只读检查得到的信息。

不得在普通配置文件或 Git 中写入真实 Token 或密码。

---

## 官方资料与兼容性核验

生成最终配置前，必须查阅部署时最新的官方文档，而不是依赖旧记忆。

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

对每个关键配置记录：

- 官方资料名称。
- 官方 URL。
- 核实日期。
- 对应软件版本。
- 核实的配置结论。
- 是否存在版本差异。
- 是否存在兼容性风险。

特别注意：

- PostgreSQL 版本必须同时满足所有应用的支持范围。
- Caddy Cloudflare DNS 插件必须核对构建和版本兼容性。
- Cloudflare Email Service 的 SMTP 参数和 Beta 状态必须核对。
- Outlook 传统 SMTP 配置必须保留为历史兼容备用，不得擅自删除。
- Podman Quadlet 的语法必须符合当前安装版本。
- 各应用的 `_FILE` 环境变量必须核实是否真实支持。
- 不得将网上第三方示例当作官方保证。

如果官方资料与交接文档存在冲突，列出证据和影响，等待用户决定是否调整已确认架构。

---

## 分阶段部署计划

必须严格按以下阶段规划和执行。每阶段必须独立验收。

### Phase 0：只读系统检查

检查：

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

**验收：** 形成真实环境清单，所有关键未知项标记清楚，未发现未经处理的磁盘风险。

### Phase 1：服务账户和目录

- 创建账户。
- 固定 UID/GID。
- 配置 subuid/subgid。
- 创建目录。
- 设置权限。
- 验证挂载。

**验收：** 账户、UID/GID、目录所有权和权限均经过实际验证。

### Phase 2：Podman 基础设施

- 配置 rootless Podman。
- 配置 rootful Podman。
- 配置 Quadlet。
- 创建网络。
- 创建 Secret。
- 配置日志。
- 配置资源限制。

**验收：** rootless/rootful 边界正确，Quadlet 能生成并启动预期 systemd 单元，Secret 不泄露。

### Phase 3：基础后端

- PostgreSQL。
- Valkey。
- 健康检查。
- 数据目录。
- Secret。
- 网络隔离。

**验收：** 数据库角色、数据库、密码、网络访问和持久化均通过测试。

### Phase 4：应用服务

逐个部署、逐个验收：

- Vaultwarden。
- Nextcloud。
- BentoPDF。
- Jellyfin。
- Paperless-ngx。
- Technitium。

不得一次性批量启动所有应用后再统一排错。

**验收：** 每个应用的登录、功能、数据持久化、网络访问、资源限制和重启行为均经过测试。

### Phase 5：反向代理和外部访问

- Caddy。
- Cloudflare DNS。
- Cloudflare Tunnel。
- Cloudflare Access。
- Tailscale。
- LAN DNS。
- Split Horizon。

**验收：** 每个服务的 LAN、Tailscale、公网访问路径与公网发布矩阵一致，不存在绕过 Caddy 的非预期入口。

### Phase 6：监控

- Prometheus。
- Grafana。
- Alertmanager。
- Exporters。
- Rules。
- 通知渠道。

**验收：** Prometheus 抓取成功，Rules 正常加载，告警可以实际触发和送达。

### Phase 7：备份

- Restic。
- 冷备份盘。
- 数据库逻辑备份。
- 恢复测试。

**验收：** 未挂载保护有效、备份完整、数据库备份一致、恢复测试成功。

### Phase 8：自动化与文档

- Ansible。
- Git。
- README。
- 服务恢复文档。
- 故障排查文档。

**验收：** 文档与实际配置一致，秘密信息没有进入 Git，自动化任务可重复执行。

### Phase 9：完整验收

所有服务完成独立验收后，再执行端到端验收。

---

## 最终验收门槛

以下项目是硬性门槛，不得用“基本正常”“应该可以”替代实际验证。

### 系统

- [ ] 系统仍为原有 Arch Linux。
- [ ] LTS 内核正常。
- [ ] `/dev/sdb` 未被格式化或重新分区。
- [ ] `/dev/sda` 未被格式化或重新分区。
- [ ] `/sda` 挂载正确。
- [ ] Btrfs 子卷布局未被破坏。
- [ ] Snapper 正常。
- [ ] zram 和休眠设置未被覆盖。
- [ ] admin 账户可正常 sudo。

### 容器

- [ ] podman 用户正常。
- [ ] vaultwarden 用户独立。
- [ ] Technitium rootful。
- [ ] 其他服务 rootless。
- [ ] Quadlet 正常生成 systemd 单元。
- [ ] 依赖关系正确。
- [ ] 容器重启后数据保留。
- [ ] Secret 不出现在 Git。
- [ ] 数据目录权限符合最小权限原则。

### 网络

- [ ] backend-network 不对外开放。
- [ ] 数据库没有公网监听。
- [ ] Caddy 正常监听 80/443。
- [ ] 容器只发布必要端口。
- [ ] firewalld 规则有效。
- [ ] Tailscale 访问正常。
- [ ] Cloudflare Tunnel 正常。
- [ ] 不存在绕过 Caddy 的公网入口。

### DNS

- [ ] LAN DNS 正常。
- [ ] Tailscale DNS 正常。
- [ ] `.home.arpa` 正常。
- [ ] 正式应用域名在 LAN 正常解析。
- [ ] 正式应用域名在 Tailscale 正常解析。
- [ ] 宿主机仍能使用外部 DNS。
- [ ] 不存在 DNS 转发循环。
- [ ] Split Horizon 实际测试通过。

### 安全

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

### 邮件与通知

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

### 监控

- [ ] Prometheus 正常抓取。
- [ ] Grafana 正常。
- [ ] Alertmanager 正常。
- [ ] node-exporter 正常。
- [ ] blackbox-exporter 正常。
- [ ] podman-exporter 正常，或明确记录因权限安全而采用替代方案。
- [ ] smartctl exporter 正常。
- [ ] lm-sensors 正常。
- [ ] systemd_exporter 正常。
- [ ] textfile collector 正常。
- [ ] node-exporter systemd collector 已禁用。
- [ ] Rules 正常加载。

### 备份

- [ ] Restic 仓库初始化。
- [ ] 冷备份盘 UUID 校验。
- [ ] 未挂载时备份安全失败。
- [ ] 数据库一致性备份。
- [ ] 所有持久化服务有备份。
- [ ] Restic 密码独立保存。
- [ ] 恢复测试成功。
- [ ] 恢复说明完整。

### 资源

- [ ] 8GB RAM 下服务正常。
- [ ] 没有不必要的 Tika/Gotenberg。
- [ ] Jellyfin 硬件转码未启用。
- [ ] Paperless OCR 并发受限。
- [ ] PostgreSQL 有合理资源限制。
- [ ] Valkey 有合理资源限制。
- [ ] Prometheus 保留周期合理。
- [ ] 内存告警有效。

未通过的项目必须明确标记为未通过，不得伪造验收结果。

---

## 故障排查、升级与维护

必须为每项服务提供独立故障排查章节。

每个章节至少包含：

- 常见故障现象。
- 可能原因。
- 只读诊断命令。
- 日志查看方式。
- 网络检查方式。
- 权限检查方式。
- 数据完整性检查方式。
- 安全修复步骤。
- 修复后验收。
- 回滚方案。

必须覆盖：

- Podman 容器启动失败。
- Quadlet 生成失败。
- systemd 依赖错误。
- rootless 用户映射错误。
- bind mount 权限错误。
- Secret 不可读取。
- PostgreSQL 无法连接。
- Valkey 认证失败。
- DNS 解析失败。
- Split Horizon 异常。
- Caddy 反向代理错误。
- TLS 证书错误。
- Cloudflare Tunnel 断开。
- Cloudflare Access 访问异常。
- Tailscale DNS 异常。
- SMTP 发送失败。
- Telegram 通知失败。
- Prometheus 抓取失败。
- Alertmanager 通知失败。
- SMART 告警。
- 磁盘空间不足。
- Restic 备份失败。
- Restic 恢复失败。
- 服务升级后数据不兼容。

升级流程必须包括：

1. 检查当前版本。
2. 阅读官方升级说明。
3. 检查兼容性和破坏性变更。
4. 备份配置和数据。
5. 确认回滚路径。
6. 执行升级。
7. 检查日志和健康状态。
8. 执行功能测试。
9. 记录结果。

数据库主版本升级必须单独规划，不得混入普通镜像更新。

---

## 最终交付物

最终工作目录必须清楚、统一、可维护。

至少交付：

1. `README.md`：项目总览和部署入口。
1. `docs/architecture.md`：整体架构。
1. `docs/storage.md`：磁盘、目录和权限设计。
1. `docs/network.md`：网络、DNS、Caddy、Cloudflare 和 Tailscale。
1. `docs/security.md`：安全边界、账户、Secret 和访问策略。
1. `docs/backup-restore.md`：备份和恢复。
1. `docs/monitoring.md`：监控和告警。
1. `docs/maintenance.md`：升级和维护。
1. `docs/troubleshooting.md`：故障排查。
1. `docs/acceptance.md`：验收清单。
1. `configs/ansible/`：Ansible 项目结构。
1. `configs/quadlet/`：Quadlet 文件。
1. `configs/caddy/`：Caddy 配置模板。
1. `configs/prometheus/`：Prometheus 配置和 Rules。
1. `configs/alertmanager/`：Alertmanager 配置。
1. `configs/grafana/`：Dashboard 和数据源配置。
1. `configs/.gitignore`：秘密信息和运行数据排除规则。
1. `scripts/`：必要的检查、部署和验收脚本。

具体文件和目录应按实际架构组织，不得为了满足清单而创建没有用途的空文件。

所有配置必须：

- 有清晰文件名。
- 有必要注释。
- 使用统一变量。
- 避免重复定义。
- 避免硬编码未知环境信息。
- 与实际部署版本一致。
- 有对应验证方法。

所有示例配置中的密码、Token、域名、IP、UUID 和 UID/GID 必须使用明确占位符，不能伪造真实值。

---

## DeepSeek 的输出和执行规范

### 不要只给出摘要

必须提供完整文件内容或可以直接创建文件的内容。

不能只写：

- “按官方文档配置。”
- “自行创建 Secret。”
- “根据实际情况修改。”
- “适当配置防火墙。”
- “注意备份。”
- “确保安全。”

必须说明具体配置位置、操作步骤、检查方式和验收条件。

### 区分事实状态

所有重要事项必须标记为以下状态之一：

- **Confirmed**: 用户明确确认的决定。
- **To be check from server**: 必须从服务器只读检查获取。
- **To be provided by uver**: 需要用户提供的信息。
- **To be checked from docs** 必须查阅最新官方资料。
- **Advice**: 尚未被用户确认的优化建议。
- **Pending**: 不解决就不能安全继续的事项。

不得把“建议”升级成“已确认”。

### 不确定性处理

如果无法确认某项配置：

1. 说明不确定的具体内容。
2. 说明为什么无法确认。
3. 提供官方来源或需要检查的命令。
4. 说明错误配置可能造成的影响。
5. 将其列入待处理清单。
6. 在必要时暂停相关阶段。

不得为了让方案看起来完整而虚构结果。

### 交付质量

最终成果必须具备：

- 完整性。
- 可执行性。
- 可维护性。
- 可恢复性。
- 安全性。
- 可验证性。
- 可追溯性。
- 可扩展性。
- 命名一致性。
- 无破坏性。

---

## 最终自检清单

在交付前，逐项检查：

- [ ] 是否完整阅读交接文档？
- [ ] 是否保留全部已确认架构？
- [ ] 是否错误地把建议描述为已确认？
- [ ] 是否遗漏任何服务？
- [ ] 是否遗漏公网发布限制？
- [ ] 是否遗漏 LAN/Tailscale 访问要求？
- [ ] 是否遗漏统一正式域名要求？
- [ ] 是否遗漏 DNS Split Horizon？
- [ ] 是否遗漏 Caddy 必须作为宿主机原生服务？
- [ ] 是否遗漏 Cloudflare Tunnel 必须经 Caddy？
- [ ] 是否遗漏 Technitium rootful Podman？
- [ ] 是否遗漏 Vaultwarden 独立 rootless 用户和数据库？
- [ ] 是否遗漏 PostgreSQL 应用独立数据库和角色？
- [ ] 是否遗漏两个独立 Valkey 实例？
- [ ] 是否遗漏 Secret 命名规则？
- [ ] 是否遗漏 Outlook 传统凭证备用配置？
- [ ] 是否遗漏 Cloudflare Email Service 首选配置？
- [ ] 是否遗漏 Telegram 通知？
- [ ] 是否遗漏 ntfy 默认不启用？
- [ ] 是否遗漏 Prometheus、Grafana、Alertmanager 和全部 exporter？
- [ ] 是否遗漏 Restic 冷备份盘 UUID 检查？
- [ ] 是否遗漏未挂载时安全失败？
- [ ] 是否遗漏每月恢复验证？
- [ ] 是否遗漏 Ansible 和 Git？
- [ ] 是否遗漏 UID/GID 和最小权限？
- [ ] 是否遗漏 8GB RAM 资源约束？
- [ ] 是否遗漏 Tika/Gotenberg 默认不启用？
- [ ] 是否遗漏 Jellyfin 禁用硬件转码？
- [ ] 是否遗漏磁盘不可破坏约束？
- [ ] 是否遗漏分阶段部署？
- [ ] 是否遗漏每阶段验收？
- [ ] 是否遗漏官方文档核验？
- [ ] 是否遗漏升级、回滚和故障排查？
- [ ] 是否存在虚构域名、IP、UUID、UID/GID 或 Token？
- [ ] 是否存在未经验证的兼容性声明？
- [ ] 是否存在不必要的公网暴露？
- [ ] 是否存在未经批准的破坏性操作？
- [ ] 是否存在明文凭据进入 Git 的风险？

任何一项不满足，都不能宣称最终交付已经完成。

---

## 最终执行指令

现在开始执行以下任务：

**第一步：** 完整阅读用户提供的 [`HANDOVER.md`](./HANDOVER.md)，将其作为唯一的已确认需求基线。

**第二步：** 对照本提示词，检查是否存在遗漏、冲突或错误理解。若发现冲突，先列出，不得擅自修改用户已确认决定。

**第三步：** 生成完整、工程质量高、可直接交给用户对照操作或供 AI 编程代理使用的文档和配置文件体系。

**第四步：** 将所有刚性约束转换成可验证的执行门槛，而不是仅仅重复文字。

**第五步：** 检查全文，确保覆盖项目背景、硬件、现有系统、磁盘约束、所有服务、网络、DNS、Caddy、Cloudflare、Tailscale、PostgreSQL、Valkey、Podman、Quadlet、Secret、监控、告警、通知、备份、恢复、Ansible、Git、目录结构、UID/GID、安全边界、资源限制、部署阶段、验收标准、故障排查和维护升级。

**第六步：** 输出最终文件，并报告：

- 文件路径。
- 文件大小。
- 章节清单。
- 刚性约束覆盖情况。
- 待填变量清单。
- 尚未解决的问题。
- 自检结果。

不得只输出摘要，不得把未创建的文件描述为已创建。

**最终目标：得到一份完整、可执行、可审查、可验证、不会擅自破坏现有系统的 HomeLab 部署任务规范。**
