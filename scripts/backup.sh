#!/bin/sh
# ============================================================
#  导出可恢复的 OpenWrt 配置备份
#  在路由器上执行：sh backup.sh [输出目录]
# ============================================================
set -e
OUT="${1:-/tmp}"
CONF=/etc/sysupgrade.conf

# 把默认备份不包含的自定义路径登记进去
for p in \
    /etc/adblock/adblock.blocklist \
    /usr/bin/memlog.sh \
    /etc/crontabs \
    /etc/sysctl.conf \
    /etc/modules.d/mt7915e \
    /root/mem.log
do
    [ -e "$p" ] || continue
    grep -qxF "$p" "$CONF" 2>/dev/null || echo "$p" >> "$CONF"
done

TS=$(date +%Y%m%d-%H%M%S)
FILE="$OUT/openwrt-config-$TS.tar.gz"
sysupgrade -b "$FILE" >/dev/null 2>&1

echo "备份文件: $FILE"
echo "大小    : $(wc -c < "$FILE") 字节"
echo "条目    : $(tar -tzf "$FILE" | wc -l)"
echo
echo "包含的关键文件:"
tar -tzf "$FILE" | grep -E 'etc/config|adblock|memlog|crontab|sysctl|modules' | sed 's/^/  /'
echo
echo "拉回本地（二选一）:"
echo "  ssh root@192.168.1.1 'cat $FILE' > $(basename "$FILE")"
echo "  scp -O root@192.168.1.1:$FILE .        # 需要 OpenSSH 客户端支持 -O"
