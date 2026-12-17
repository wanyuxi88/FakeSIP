# syntax=docker/dockerfile:1

# ============================================================
# 构建阶段
# 直接编译本仓库内的官方 FakeSIP 源码（fork 的 master 对应上游 tag 0.9.1 / d4440ae）。
# 用同一 Alpine 版本编译和运行，musl 下链接的 libnetfilter_queue 等库运行阶段都齐全。
# ============================================================
FROM alpine:3.23 AS build

ARG FAKESIP_VERSION=0.9.1

RUN apk add --no-cache \
        build-base \
        libnetfilter_queue-dev \
        libnfnetlink-dev \
        libmnl-dev

WORKDIR /src

COPY Makefile ./
COPY include ./include
COPY src ./src

RUN make -j"$(nproc)" VERSION="${FAKESIP_VERSION}"

# ============================================================
# 运行阶段
# 关键修复：官方/第三方 Alpine 镜像默认只带 nft 版 iptables
# （/usr/sbin/iptables -> xtables-nft-multi）。群晖 DSM 7 的内核 4.4
# 没有 nf_tables 模块，-z 调用 iptables 时会报：
#   iptables v1.8.11 (nf_tables): Could not fetch rule set generation id: Invalid argument
# 因此这里安装 iptables-legacy，并把 iptables/ip6tables 等指向 legacy 版本。
# ============================================================
FROM alpine:3.23

ARG FAKESIP_VERSION=0.9.1

LABEL org.opencontainers.image.title="FakeSIP" \
      org.opencontainers.image.description="Disguise your UDP traffic as SIP protocol to evade DPI detection, using Netfilter Queue (NFQUEUE)." \
      org.opencontainers.image.version="${FAKESIP_VERSION}" \
      org.opencontainers.image.source="https://github.com/wanyuxi88/FakeSIP" \
      org.opencontainers.image.url="https://github.com/MikeWang000000/FakeSIP" \
      org.opencontainers.image.licenses="GPL-3.0"

RUN apk add --no-cache \
        iptables-legacy \
        libnetfilter_queue \
        libnfnetlink \
        libmnl \
        tzdata \
    && ln -sf /usr/sbin/iptables-legacy /usr/sbin/iptables \
    && ln -sf /usr/sbin/ip6tables-legacy /usr/sbin/ip6tables \
    && ln -sf /usr/sbin/iptables-legacy-save /usr/sbin/iptables-save \
    && ln -sf /usr/sbin/iptables-legacy-restore /usr/sbin/iptables-restore

COPY --from=build /src/build/fakesip /usr/local/bin/fakesip

ENV TZ=Asia/Shanghai

# 默认等价于 compose 里的 command: [-z, -a]
#（-z 用 iptables 命令，-a 作用于所有网卡；compose 里覆盖 command 时以 compose 为准）
ENTRYPOINT ["fakesip"]
CMD ["-z", "-a"]
