# 配置说明

每一项非默认配置都有理由。本文按文件归类，说明「为什么这么设」和「代价是什么」。

---

## 网络 (`/etc/config/network`)

| 项 | 值 | 理由 |
|---|---|---|
| `lan.ipaddr` | `192.168.1.1` | OpenWrt 默认网段；与原厂的 `192.168.31.1` 区分开，避免新旧管理地址混淆 |
| `lan.ip6assign` | `60` | 从 WAN 委派前缀中切一个 /60 给 LAN |
| `wan6.proto` | `dhcpv6` | 向运营商请求地址与前缀 |
| `wan6.reqprefix` | `auto` | 前缀委派长度由 ISP 决定 |

---

## DHCP / DNS (`/etc/config/dhcp`)

| 项 | 值 | 理由 | 代价 |
|---|---|---|---|
| `dnsmasq.cachesize` | `1000` | 提升解析命中率 | ~1 MB 内存 |
| `lan.ra` | `server` | 下发 IPv6 路由通告 | — |
| `lan.dhcpv6` | `server` | 有状态 IPv6 地址分配 | — |
| `lan.ra_dns` | `1` | **Android 只认 RA 里的 RDNSS**，不读 DHCPv6 的 DNS | — |
| `lan.ndp` | `hybrid` | NAT 路由器 + 前缀委派的标准模式 | — |
| `lan.dhcpv6_na` | `1` | 分配有状态 v6 地址 | — |

> 如果 ISP 只给一个 /64、不支持前缀委派，`ndp` 需要改成 `relay`。

---

## 防火墙 (`/etc/config/firewall`)

| 项 | 值 | 理由 |
|---|---|---|
| `flow_offloading` | `1` | **最大性能收益**：已建立连接绕过完整协议栈 |
| `flow_offloading_hw` | `0` | 内核缺少 `nf_flow_table_hw`，开了也不生效 |

### 取舍

- 开启后 **SQM/QoS 失效**（两者在数据路径上冲突）
- 开启后 **nlbwmon 统计偏小**（offloaded 包不再逐包计数）

要统计准确或要 QoS，就把 `flow_offloading` 关掉。

---

## 无线 (`/etc/config/wireless`)

| 项 | 值 | 理由 |
|---|---|---|
| `legacy_rates` | `0` | 剥离 802.11b/g 低速率，减少空口占用 |
| `disassoc_low_ack` | `1` | 信号极差的客户端主动断开，不拖累整体 |
| `channel`（5G） | 见 TUNING | 按现场扫描结果选择 |
| `htmode`（5G） | `HE80` | 硬件上限 80 MHz，160 无意义 |
| `htmode`（2.4G） | `HE20` | 周围 AP 密集时 40 MHz 只会更糟 |

### 双频同名

两个频段使用同一个 SSID 时，客户端会自动选 5G。
需要区分时给 5G 单独设名即可。

---

## 广告拦截 (`adblock` + `/etc/config/adblock`)

| 项 | 值 | 理由 |
|---|---|---|
| `adb_trigger` | `lan` | **设为 `none` 会导致开机不启动** |
| `adb_feed` | 一个轻量订阅 | 无外网时下载失败，但本地列表仍生效 |
| `adb_dns` | `dnsmasq` | 走 DNS 层拦截，零转发开销 |

### 离线可用

把域名列表放进 `/etc/adblock/adblock.blocklist`（一行一个），
即使路由器没有外网也能拦截。

**验证方式**（不要看 `status` 里的计数）：

```sh
wc -l /tmp/dnsmasq.<实例>.d/adb_list.overall   # 应有几千行
nslookup doubleclick.net 127.0.0.1             # 应返回 NXDOMAIN
```

> 无外网时订阅下载失败会把 `blocked_domains` 计数重置为 0，
> **但拦截是生效的**，看列表文件才准。

---

## 内存 (`/etc/sysctl.conf` + zram)

| 项 | 值 | 理由 | 代价 |
|---|---|---|---|
| `nf_conntrack_max` | `4096` | 缩小哈希表，省几 MB | 大流量并发可能触及上限 |
| zram 大小 | 64 MB | 压缩交换，防 OOM 杀 dnsmasq/hostapd | 少量 CPU，**不磨损闪存** |

zram 是内存中的压缩块设备，不是闪存交换——不会产生写入放大。

---

## 备份机制 (`/etc/sysupgrade.conf`)

默认的 `sysupgrade -b` 只打包 `/etc/config`。自定义文件必须显式登记：

```
/etc/adblock/adblock.blocklist
/usr/bin/memlog.sh
/etc/crontabs
/etc/sysctl.conf
/etc/modules.d/mt7915e
```

**特别注意 `/etc/modules.d/mt7915e`**：它是 Wi-Fi 驱动开机加载的唯一开关
（属于 `kmod-mt7915e` 包）。覆盖或删除它会导致开机没有无线信号。

---

## 恢复脚本行为

`scripts/restore.sh` 按顺序执行：

1. 校验备份包存在
2. 离线安装 `packages/` 下所有 ipk（`--force-depends` 容忍版本差异）
3. `sysupgrade -r` 恢复 `/etc` 配置
4. 重新 enable 关键服务
5. 重启

顺序不能反：先装包再恢复配置，否则包的配置文件会覆盖备份。
