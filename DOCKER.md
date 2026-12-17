# Docker 镜像（amd64 + arm64，OpenWrt rootfs + iptables-legacy）

本仓库在官方 FakeSIP 源码（`master` 对应上游 tag `0.9.1` / `d4440ae`）基础上增加了多架构 Docker 镜像，自动发布到 GitHub Container Registry：

```
ghcr.io/wanyuxi88/fakesip:latest
```

支持 `linux/amd64` 与 `linux/arm64`，同一 tag 下是 manifest list，docker 会按宿主架构自动选层。

## 构建方式

参考官方 [FakeHTTP-Docker](https://github.com/MikeWang000000/FakeHTTP-Docker) 的 Dockerfile：

1. 基础层使用 `openwrt/rootfs`（24.10.2）：amd64 用 `x86-64-24.10.2` 标签，arm64 用 `aarch64_generic-24.10.2` 对应的 manifest digest（其 manifest 平台字段是 `linux/aarch64_generic`，需显式 `--platform=linux/arm64` 才能让 buildx 匹配）；
2. 用 opkg 在独立 sysroot 里装入 `libc`、`kernel`、`busybox`、`iptables-zz-legacy`、`ip6tables-zz-legacy`、`iptables-mod-conntrack-extra`、`iptables-mod-nfqueue`、`nftables-nojson`；
3. 下载官方 Release 的 `fakesip-linux-{x86_64,arm64}.tar.gz`（0.9.1，带 sha256 校验），把静态二进制放进 `/usr/sbin/fakesip`；
4. 最终 `FROM scratch`，只保留 `/sysroot`。

## 为什么不用现成镜像

第三方镜像 `0exi/fakesip` 基于 Alpine，只装了 nft 后端的 `iptables`（`iptables -> xtables-nft-multi`）。群晖 DSM 7 的内核 4.4 没有 `nf_tables` 模块，只有传统 `ip_tables`，容器启动时会报：

```
iptables v1.8.11 (nf_tables): Could not fetch rule set generation id: Invalid argument
```

然后退出并无限重启。本镜像的 `iptables` 来自 OpenWrt 的 `iptables-zz-legacy`，是纯 legacy 后端，与同机正常运行的 FakeHTTP 容器一致；默认 `CMD` 为 `-z -a`（`-z` 使用 iptables 命令、`-a` 作用于所有网卡）。

## 群晖 DSM 7 内核的额外限制（实测）

换成本镜像后 iptables 建链已正常（`FAKESIP_S/D/R` 可创建），但 FakeSIP 0.9.1 的 iptables 规则里固定包含：

```
-A FAKESIP_R -p udp -m connbytes --connbytes 1:5 --connbytes-dir both --connbytes-mode packets \
   -j NFQUEUE --queue-bypass --queue-num 513
```

群晖 DS220+（DSM 7.4.1，内核 4.4.302）的内核既没有 `nf_tables`，也没有 `xt_connbytes`（`/proc/net/ip_tables_matches` 里没有 `connbytes`，`/lib/modules` 里也无对应 `.ko`），因此会继续报：

```
Warning: Extension connbytes revision 0 not supported, missing kernel module?
iptables: No chain/target/match by that name.
```

结论：在这类内核上 FakeSIP 无法直接运行，需要改用带 `xt_connbytes`/`nf_tables` 的主机（OpenWrt 路由器、较新的 Linux 主机），或自行补 `xt_connbytes` 内核模块 / 使用非官方补丁规则。

## 群晖 Container Manager 使用

`docker-compose.yml` 示例（放到 `/volume1/docker/FakeSIP/docker-compose.yml`）：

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
- 更新/切换镜像：`docker compose pull && docker compose up -d`（镜像变了需要重新创建容器，单 `restart` 不会拉新镜像）。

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
  --build-arg VERSION=0.9.1 \
  -t ghcr.io/wanyuxi88/fakesip:latest \
  --push .
```

## 许可证

FakeSIP 原项目采用 GPL-3.0，本仓库仅补充 Dockerfile 与 CI 配置，遵循同一许可证。
