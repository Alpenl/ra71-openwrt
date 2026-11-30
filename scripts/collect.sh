#!/bin/sh
# ============================================================
#  收集诊断信息（自动脱敏：MAC / SSID / 密码 / 密钥）
#  用法：sh collect.sh   然后从 /tmp 拉回压缩包
# ============================================================
set -e
TS=$(date +%Y%m%d-%H%M%S)
DIR=/tmp/ra71-diag
rm -rf "$DIR"; mkdir -p "$DIR"

# 统一脱敏：MAC 地址 + SSID 值
mask() {
    [ -f "$1" ] || return 0
    sed -E '
        s/([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}/xx:xx:xx:xx:xx:xx/g
        s/([Ss][Ss][Ii][Dd]:[[:space:]]*)[^ ]+/\1<hidden>/g
        s/([Ss][Ss][Ii][Dd][[:space:]]+)[^ "]+/\1<hidden>/g
    ' "$1" > "$1.tmp" 2>/dev/null && mv "$1.tmp" "$1" || true
}

echo "[1/8] 系统信息"
{
    cat /etc/openwrt_release
    echo
    uname -a
    echo
    grep -E 'system type|machine|cpu model' /proc/cpuinfo | head -4
} > "$DIR/system.txt" 2>&1

echo "[2/8] 内存与分区"
{ free -m; echo; cat /proc/mtd; echo; df -h; } > "$DIR/memory.txt" 2>&1

echo "[3/8] 软件包"
opkg list-installed > "$DIR/packages.txt" 2>&1

echo "[4/8] 配置（脱敏）"
# 整行剔除含凭据的配置项
uci export 2>/dev/null \
    | grep -viE 'key|password|secret|psk|passphrase|token|uuid|ssid|macaddr|credential' \
    > "$DIR/uci-sanitized.txt" 2>&1 || true

echo "[5/8] 网络"
{
    ip -4 addr; echo; ip -4 route
    echo; ip -6 addr; echo; ip -6 route
    echo; wc -l < /proc/net/nf_conntrack 2>/dev/null
} > "$DIR/network.txt" 2>&1

echo "[6/8] 无线"
{
    iw dev 2>/dev/null
    echo; iw reg get 2>/dev/null
    echo; iwinfo 2>/dev/null
} > "$DIR/wireless.txt" 2>&1

echo "[7/8] 日志"
{ dmesg | tail -100; echo; logread | tail -200; } \
    | grep -vE 'dropbear\[[0-9]+\]: (Password|Pubkey|Bad password)' \
    > "$DIR/logs.txt" 2>&1 || true

echo "[8/8] 进程"
ps w > "$DIR/processes.txt" 2>&1

for f in network.txt wireless.txt logs.txt processes.txt system.txt uci-sanitized.txt; do
    mask "$DIR/$f"
done

OUT=/tmp/ra71-diag-$TS.tar.gz
tar -czf "$OUT" -C /tmp ra71-diag

echo
echo "已生成: $OUT ($(wc -c < "$OUT") 字节)"
echo "已脱敏: 密码 / 密钥 / PSK / MAC 地址 / SSID"
echo
echo "分享前请再确认一遍："
echo "  tar -xzOf $OUT ra71-diag/wireless.txt | head -20"
