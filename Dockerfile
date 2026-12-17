# syntax=docker/dockerfile:1

# 参考官方 FakeHTTP-Docker 的构建方式：
#   https://github.com/MikeWang000000/FakeHTTP-Docker/blob/master/Dockerfile
# 即：OpenWrt rootfs + iptables-zz-legacy（传统 ip_tables 后端）+ 官方 Release 预编译静态二进制，
# 最终 FROM scratch 只保留 /sysroot。
#
# 为什么不用第三方 0exi/fakesip：它基于 Alpine，只有 nft 版 iptables，
# 在群晖 DSM 7（内核 4.4，无 nf_tables）上会报
#   iptables v1.8.11 (nf_tables): Could not fetch rule set generation id: Invalid argument
# OpenWrt 的 iptables-zz-legacy 是纯 legacy 后端，和同机正常运行的 FakeHTTP 容器同源。
#
# 官方 Release 的 fakesip 是 musl 静态链接（无 PT_INTERP/PT_DYNAMIC），
# 所以运行阶段不需要再装 libnetfilter_queue / libnfnetlink / libmnl。

ARG OPENWRT_TAG=24.10.2
ARG VERSION=0.9.1

# amd64：openwrt/rootfs 的 x86-64 标签，manifest 平台就是 linux/amd64
FROM --platform=linux/amd64 openwrt/rootfs:x86-64-${OPENWRT_TAG} AS rootfs-amd64

# arm64：openwrt/rootfs 的 aarch64_generic 标签在 manifest 里把平台写成
# linux/aarch64_generic，buildx 按 linux/arm64 解析时匹配不上。
# 这里用该标签（aarch64_generic-24.10.2）对应的 manifest digest 固定引用，
# 并显式声明 --platform=linux/arm64，让 BuildKit 用 QEMU 执行 arm64 的 opkg/curl。
FROM --platform=linux/arm64 openwrt/rootfs@sha256:398c1409ff4f1bb86a5ebe4d3d53a07eef3ad8d142045d3a79c52c2dc0e842d3 AS rootfs-arm64

FROM rootfs-${TARGETARCH} AS builder

ARG TARGETARCH
ARG VERSION

RUN set -eux \
 && SYSROOT="/sysroot" \
 && mkdir -p /var/lock /var/run \
 && opkg update \
 && opkg install curl \
 && core_url=$(grep " openwrt_core " /etc/opkg/distfeeds.conf | cut -d" " -f3) \
 && libc_info=$(opkg info libc) \
 && kern_info=$(opkg info kernel) \
 && libc_ver=$(echo "$libc_info" | grep "^Version: " | cut -d" " -f2) \
 && kern_ver=$(echo "$kern_info" | grep "^Version: " | cut -d" " -f2) \
 && libc_arch=$(echo "$libc_info" | grep "^Architecture: " | cut -d" " -f2) \
 && kern_arch=$(echo "$kern_info" | grep "^Architecture: " | cut -d" " -f2) \
 && libc_pkg="$core_url/libc""_$libc_ver""_$libc_arch"".ipk" \
 && kern_pkg="$core_url/kernel""_$kern_ver""_$kern_arch"".ipk" \
 && mkdir -p \
      "$SYSROOT/bin" \
      "$SYSROOT/dev" \
      "$SYSROOT/etc" \
      "$SYSROOT/lib" \
      "$SYSROOT/mnt" \
      "$SYSROOT/proc" \
      "$SYSROOT/root" \
      "$SYSROOT/sbin" \
      "$SYSROOT/sys" \
      "$SYSROOT/usr" \
      "$SYSROOT/tmp/lib" \
      "$SYSROOT/tmp/lock" \
      "$SYSROOT/tmp/log" \
      "$SYSROOT/tmp/run" \
      "$SYSROOT/tmp/tmp" \
 && ln -s tmp "$SYSROOT/var" \
 && ln -s /var/run "$SYSROOT/run" \
 && { if [ -e /lib64 ]; then ln -s lib "$SYSROOT/lib64"; fi; } \
 && cp -a \
      /etc/fstab \
      /etc/group \
      /etc/hosts \
      /etc/mtab \
      /etc/opkg \
      /etc/passwd \
      /etc/shadow \
      /etc/shells \
      "$SYSROOT/etc" \
 && opkg --offline-root "$SYSROOT" update \
 && opkg --offline-root "$SYSROOT" install \
      "$libc_pkg" \
      "$kern_pkg" \
      busybox \
      ip6tables-zz-legacy \
      iptables-zz-legacy \
      iptables-mod-conntrack-extra \
      iptables-mod-nfqueue \
      nftables-nojson \
 && case "$TARGETARCH" in \
      amd64) REL=x86_64; SHA256=6ce77024df6ff24eaa211ca08b51a74dedf32aa21d02feb4b99a4565e49fa5b3 ;; \
      arm64) REL=arm64;  SHA256=97a19fd9a19f40335369e54c72b401042d50b4a2c93025b1228a581a8a83d0ed ;; \
      *) echo "unsupported TARGETARCH=$TARGETARCH" >&2; exit 1 ;; \
    esac \
 && cd /root \
 && curl -Lfo "fakesip-linux-${REL}.tar.gz" \
      "https://github.com/MikeWang000000/FakeSIP/releases/download/${VERSION}/fakesip-linux-${REL}.tar.gz" \
 && echo "${SHA256}  fakesip-linux-${REL}.tar.gz" | sha256sum -c - \
 && tar xzf "fakesip-linux-${REL}.tar.gz" \
 && cp "fakesip-linux-${REL}/fakesip" "$SYSROOT/usr/sbin/fakesip" \
 && chmod 755 "$SYSROOT/usr/sbin/fakesip" \
 && rm -rf \
      "$SYSROOT/etc/modules.d" \
      "$SYSROOT/etc/modules-boot.d" \
      "$SYSROOT/etc/opkg" \
      "$SYSROOT/etc/sysctl.d" \
      "$SYSROOT/lib/modules" \
      "$SYSROOT/usr/lib/opkg"

FROM scratch
COPY --from=builder /sysroot /
ENV HOME=/root
ENV PATH=/usr/sbin:/usr/bin:/sbin:/bin
# 默认等价于 compose 里的 command: [-z, -a]
#（-z 用 iptables 命令，-a 作用于所有网卡；compose 覆盖 command 时以 compose 为准）
ENTRYPOINT ["/usr/sbin/fakesip"]
CMD ["-z", "-a"]
