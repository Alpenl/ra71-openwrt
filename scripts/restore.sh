#!/bin/sh
# ============================================================
#  一键恢复：软件包 + 配置 + 服务
#  用法：把备份目录（含配置包与 packages/）传到路由器，
#        然后 sh restore.sh [目录]
#  配置包支持：config-backup.tar.gz 或 openwrt-config-*.tar.gz
# ============================================================
set -e
D="${1:-$(cd "$(dirname "$0")" && pwd)}"

echo "== 0/5 环境检查 =="
BK="$D/config-backup.tar.gz"
if [ ! -f "$BK" ]; then
    BK=$(ls "$D"/openwrt-config-*.tar.gz 2>/dev/null | tail -1)
fi
if [ ! -f "$BK" ]; then
    echo "缺少配置备份包（config-backup.tar.gz 或 openwrt-config-*.tar.gz）"
    exit 1
fi
. /etc/openwrt_release 2>/dev/null || true
echo "  系统: ${DISTRIB_DESCRIPTION:-未知}"
echo "  目录: $D"

echo "== 1/5 离线安装软件包 =="
N=0
for f in "$D"/packages/*.ipk; do
    [ -f "$f" ] || continue
    if opkg install --force-depends "$f" >/tmp/opkg.log 2>&1; then
        N=$((N+1))
    else
        echo "  跳过 $(basename "$f"): $(tail -1 /tmp/opkg.log)"
    fi
done
echo "  成功 $N 个"

echo "== 2/5 恢复配置 =="
sysupgrade -r "$BK"
echo "  完成"

echo "== 3/5 恢复服务自启 =="
for s in zram cron adblock ttyd nlbwmon; do
    [ -x "/etc/init.d/$s" ] || continue
    if /etc/init.d/$s enable 2>/dev/null; then
        echo "  enabled $s"
    fi
done

echo "== 4/5 修复权限 =="
chmod +x /usr/bin/memlog.sh 2>/dev/null || true
chmod 600 /etc/adblock/adblock.blocklist 2>/dev/null || true
printf 'mt7915e\n' > /etc/modules.d/mt7915e 2>/dev/null || true

echo "== 5/5 重启 =="
sync
reboot
