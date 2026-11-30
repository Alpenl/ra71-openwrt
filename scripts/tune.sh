#!/bin/sh
# ============================================================
#  性能与稳定性调优（幂等，可重复执行）
#  用法：sh tune.sh [--with-zram]
# ============================================================
set -e

echo "== 1/4 转发加速 =="
uci set firewall.@defaults[0].flow_offloading='1'
uci set firewall.@defaults[0].flow_offloading_hw='0'
echo "  软件 flow offload 已开启（内核无硬件 offload 模块）"

echo "== 2/4 DNS 与 IPv6 =="
uci set dhcp.@dnsmasq[0].cachesize='1000'
uci set dhcp.lan.ra_dns='1'
uci set dhcp.lan.ndp='hybrid'
uci set dhcp.lan.dhcpv6_na='1'
echo "  DNS 缓存 1000；IPv6 RA/DHCPv6 显式化"

echo "== 3/4 无线 =="
for r in radio0 radio1; do
    uci set wireless.$r.legacy_rates='0' 2>/dev/null || true
done
for i in default_radio0 default_radio1; do
    uci set wireless.$i.disassoc_low_ack='1' 2>/dev/null || true
done
echo "  已关闭 legacy rates，开启弱信号剔除"

echo "== 4/4 内存 =="
if [ -f /etc/config/system ]; then
    uci set system.@system[0].zram_size_mb='64'
fi
grep -q '^net.netfilter.nf_conntrack_max' /etc/sysctl.conf 2>/dev/null || \
    echo 'net.netfilter.nf_conntrack_max=4096' >> /etc/sysctl.conf
sysctl -w net.netfilter.nf_conntrack_max=4096 >/dev/null 2>&1 || true

if [ "$1" = "--with-zram" ]; then
    if [ ! -x /etc/init.d/zram ]; then
        opkg update >/dev/null 2>&1 || true
        opkg install kmod-zram zram-swap >/dev/null 2>&1 || \
            echo "  安装 zram 失败（可能无外网），跳过"
    fi
    if [ -x /etc/init.d/zram ]; then
        /etc/init.d/zram enable
        /etc/init.d/zram restart 2>/dev/null || /etc/init.d/zram start
        echo "  zram 已启用：$(cat /proc/swaps | tail -1)"
    fi
fi

uci commit firewall
uci commit dhcp
uci commit wireless
uci commit system 2>/dev/null || true

echo "== 重载服务 =="
/etc/init.d/firewall restart >/dev/null 2>&1 || true
/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
/etc/init.d/odhcpd restart >/dev/null 2>&1 || true
wifi reload 2>/dev/null || true

echo
echo "完成。验证："
echo "  nft list ruleset | grep -c 'flow add'"
echo "  iw dev | grep channel"
echo "  free -m"
