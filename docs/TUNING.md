# 性能调优

目标：在 MT7621（4 线程 880 MHz） + 128 MB 内存的硬件上压榨可用性能。

---

## 1. 调优清单

| 项 | 命令 | 收益 | 代价 |
|---|---|---|---|
| 软件 flow offload | `uci set firewall.@defaults[0].flow_offloading=1` | **NAT 转发显著提升** | nlbwmon 失真；与 SQM 互斥 |
| 无线信道优化 | 见 §3 | 显著降低重传 | 需要现场扫描 |
| 关闭 legacy_rates | `uci set wireless.radioN.legacy_rates=0` | 空口效率 | 老设备连不上 |
| disassoc_low_ack | `uci set wireless.default_radioN.disassoc_low_ack=1` | 弱客户端不拖累 | 边缘设备更易掉线 |
| dnsmasq 缓存 | `uci set dhcp.@dnsmasq[0].cachesize=1000` | 解析更快 | ~1 MB 内存 |
| zram | `kmod-zram` + `zram-swap` | 防 OOM 杀进程 | 少量 CPU |

一键应用：

```sh
ssh root@192.168.1.1 'cat > /tmp/tune.sh' < scripts/tune.sh
ssh root@192.168.1.1 'sh /tmp/tune.sh'
```

---

## 2. 流量加速原理

没有 offload 时，每个包都要走完整的 netfilter 路径；
开启后，**第一条包**建立 flow 表项，**后续包**直接由 nftables 转发，跳过协议栈。

验证：

```sh
nft list ruleset | grep 'flow add'
# meta l4proto { tcp, udp } flow add @ft
```

flowtable 定义在 `table inet fw4`，**同时覆盖 IPv4 和 IPv6**。

### 为什么没有硬件 offload

MT7621 有 PPE 硬件加速单元，但需要内核模块 `nf_flow_table_hw`。
本固件未包含该模块，因此 `flow_offloading_hw` 即使设为 1 也不生效。

检查：

```sh
ls /lib/modules/$(uname -r)/ | grep flow
```

---

## 3. 无线信道选择

### 3.1 扫描现场

在 Windows 上：

```powershell
netsh wlan show networks mode=bssid
```

注意看每行的 `频道`、`波段`、`信号`。

`netsh` 默认读缓存，刚改过 SSID/信道的 AP 可能不出现。用仓库里的脚本强制真实扫描：

```powershell
.\scripts\wlanscan.ps1
```

在路由器上：

```sh
iw dev <接口> info          # 当前信道
iw reg get                  # 法规允许的信道与功率
```

### 3.2 选择原则

| 频段 | 原则 |
|---|---|
| 2.4G | 只在 1 / 6 / 11 中选，挑**邻居最少**的那个 |
| 5G | 优先 149–165（中国法规允许 33 dBm，远高于 36 信道的 23 dBm） |

### 3.3 中国法规参考

```
(2400 - 2483 @ 40), (N/A, 20)
(5150 - 5250 @ 80), (N/A, 23)          ← ch36-48
(5250 - 5350 @ 80), (N/A, 20), DFS     ← ch52-64
(5725 - 5850 @ 80), (N/A, 33)          ← ch149-165
```

同样的硬件，在 5.8 GHz 段允许更高的发射功率。

### 3.4 应用

```sh
uci set wireless.radio1.channel='149'
uci commit wireless
wifi reload
```

`wifi reload` 会让客户端短暂断连；配置文件层面生效，重启后保持。

---

## 4. 内存优化

### 4.1 基线排查

```sh
free -m
grep -E 'MemFree|MemAvailable|^Cached|Slab|SUnreclaim' /proc/meminfo
```

典型构成（128 MB 设备）：

| 部分 | 量级 | 可回收 |
|---|---|---|
| 用户态进程 | 25–35 MB | 否 |
| 内核 slab | 18–22 MB | 部分 |
| 页缓存 | 20–35 MB | 是 |
| tmpfs (`/tmp`) | 0–10 MB | 是 |

`/tmp` 是 tmpfs，**放文件等于占用内存**。装完包记得清理：

```sh
rm -rf /tmp/pkgs /tmp/*.ipk /tmp/*.bin
echo 3 > /proc/sys/vm/drop_caches
```

### 4.2 zram

```sh
opkg install kmod-zram zram-swap
uci set system.@system[0].zram_size_mb='64'
uci commit system
/etc/init.d/zram enable
/etc/init.d/zram start
```

验证：

```sh
cat /proc/swaps
/etc/init.d/zram status
```

### 4.3 长期观察

```sh
# 每 10 分钟记录一次内存与连接数
cat > /usr/bin/memlog.sh <<'EOF'
#!/bin/sh
LOG=/root/mem.log
mem=$(awk '/^MemTotal:/{t=$2} /^MemFree:/{f=$2} /^MemAvailable:/{a=$2} \
  /^Cached:/{c=$2} /^SUnreclaim:/{s=$2} /^SwapTotal:/{st=$2} /^SwapFree:/{sf=$2} \
  END{printf "total=%d free=%d avail=%d cached=%d slabU=%d swap_used=%d", t,f,a,c,s,st-sf}' /proc/meminfo)
printf '%s %s load=%s dhcp=%s conn=%s\n' "$(date '+%F %T')" "$mem" \
  "$(cut -d' ' -f1-3 /proc/loadavg)" \
  "$(wc -l < /tmp/dhcp.leases 2>/dev/null || echo 0)" \
  "$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null || echo -1)" >> "$LOG"
[ "$(wc -l < "$LOG")" -gt 2000 ] && { tail -n 1000 "$LOG" > "$LOG.tmp"; mv "$LOG.tmp" "$LOG"; }
EOF
chmod +x /usr/bin/memlog.sh
echo '*/10 * * * * /usr/bin/memlog.sh' >> /etc/crontabs/root
/etc/init.d/cron enable && /etc/init.d/cron restart
```

判读：

| 字段 | 正常 | 危险 |
|---|---|---|
| `avail` | > 15000 | < 8000 |
| `swap_used` | 0 | 长期 > 30000 |
| `slabU` | 稳定 | 持续上涨（泄漏） |

---

## 5. 做不到的事

| 项 | 原因 |
|---|---|
| CPU 调频/超频 | MT7621 固定 880 MHz |
| 硬件 NAT 加速 | 内核缺 `nf_flow_table_hw` |
| WED 无线卸载 | MT7621 + MT7915 组合无生效证据 |
| 160 MHz 带宽 | 本 SKU 为 2×2 80 MHz |
| 2.4G 40 MHz | 干扰环境反而更慢 |

---

## 6. 验证方法

调优后至少确认这三条：

```sh
nft list ruleset | grep -c 'flow add'     # >= 1
iw dev | grep channel                     # 目标信道生效
free -m                                   # 内存没有异常下降
```

真实吞吐需要另一台设备配合测速，路由器本身的 `ping` 只能验证连通性。
