# Docker 镜像（amd64 + arm64，带 iptables-legacy 修复）

本仓库在官方 FakeSIP 源码（`master` 对应上游 tag `0.9.1` / `d4440ae`）基础上增加了多架构 Docker 镜像构建，自动发布到 GitHub Container Registry：

```
ghcr.io/wanyuxi88/fakesip:latest
```

支持 `linux/amd64` 与 `linux/arm64`，同一 tag 下是 manifest list，docker 会按宿主架构自动选择。

## 为什么不用现成镜像

第三方镜像 `0exi/fakesip` 基于 Alpine，只装了 nft 后端的 `iptables`（`iptables -> xtables-nft-multi`）。群晖 DSM 7 的内核 4.4 没有 `nf_tables` 模块，只有传统 `ip_tables`，容器启动时会报：

```
iptables v1.8.11 (nf_tables): Could not fetch rule set generation id: Invalid argument
```

然后退出并无限重启。本镜像做了两处修正：

1. 运行阶段安装 `iptables-legacy`，把 `/usr/sbin/iptables`、`ip6tables`、`iptables-save`、`iptables-restore` 软链到对应的 `*-legacy` 版本；
2. 默认 `CMD` 为 `-z -a`（`-z` 使用 iptables 命令、`-a` 作用于所有网卡），无需在 compose 里重复写也能按预期启动。

## 群晖 Container Manager 使用

`docker-compose.yml` 示例（Container Manager → 项目 → 新增，或放到 `/volume1/docker/FakeSIP/docker-compose.yml`）：

```yaml
services:
  fakesip:
    image: ghcr.io/wanyuxi88/fakesip:latest
    container_name: fakesip
    network_mode: host
    cap_add:
      - CAP_NET_ADMIN
      - CAP_NET_RAW
      - CAP_SYS_MODULE
      - CAP_SYS_NICE
    privileged: true
    command:
      - -z
      - -a
    environment:
      - TZ=Asia/Shanghai
    restart: always
```

说明：

- 必须 `network_mode: host`，并具备 `CAP_NET_ADMIN` / `CAP_NET_RAW`（`privileged: true` 已包含）。
- 若同时运行 FakeHTTP，两者各自建立 `FAKEHTTP_*` / `FAKESIP_*` mangle 链、使用不同的 NFQUEUE 编号，可共存；若出现异常可先停掉其中一个对比。
- 更新镜像：`docker compose pull && docker compose up -d`。

## 标签规则

| 触发 | 生成的 tag |
|---|---|
| push `master` | `latest`、`edge`、`sha-<短哈希>` |
| push tag `v0.9.1` | `v0.9.1`、`0.9.1`、`0.9`、`sha-<短哈希>` |
| Actions 手动运行 | 同上（按当前分支/tag） |

## 本地构建

```bash
docker buildx build \
  --platform linux/amd64,linux/arm64 \
  --build-arg FAKESIP_VERSION=0.9.1 \
  -t ghcr.io/wanyuxi88/fakesip:latest \
  --push .
```

## 许可证

FakeSIP 原项目采用 GPL-3.0，本仓库仅补充 Dockerfile 与 CI 配置，遵循同一许可证。
