# 排错手册

> 所有命令在路由器上执行：`ssh root@192.168.1.1`

---

## 0. 三步定位

```mermaid
flowchart TD
    A[出问题了] --> B{能 ping 通<br/>192.168.1.1?}
    B -- 不能 --> C{网口灯亮?}
    C -- 亮 --> D[走救援流程<br/>见 RECOVERY.md]
    C -- 不亮 --> E[供电/硬件]
    B -- 能 --> F{SSH 能进?}
    F -- 能 --> G[查症状表]
    F -- 不能 --> H{LuCI 能开?}
    H -- 能 --> G
    H -- 不能 --> I[failsafe 模式<br/>见 RECOVERY.md]
```

---

## 1. 症状速查

| 症状 | 最可能原因 | 章节 |
|---|---|---|
| LuCI 打不开、白屏 | uhttpd 挂了 / 主题资源缺失 | §2.1 |
| **开机没有 Wi-Fi** | `mt7915e` 模块没加载 | §2.2 |
| Wi-Fi 有信号连不上 | 密码 / 加密 / 信道 | §2.3 |
| 连上但上不了网 | WAN 未通 / IPv6 | §2.4 |
| 插网线后电脑断网 | 默认路由被抢 | §2.5 |
| 所有域名解析失败 | 没有上游 DNS | §2.6 |
| 广告拦不住 | adblock 未启动 | §2.7 |
| 变慢 / 服务被杀 | 内存不足 | §2.8 |
| SSH 认证失败 | dropbear 惩罚延迟 | §2.9 |

---

## 2.1 LuCI 打不开

```sh
ps | grep uhttpd
/etc/init.d/uhttpd restart
netstat -lntp | grep :80
logread | grep -i uhttpd | tail -20
```

装主题后白屏：

```sh
ls /www/luci-static/<主题>/          # 资源应该在
rm -f /tmp/luci-indexcache*
/etc/init.d/uhttpd restart
```

仍不行就临时回默认主题：

```sh
uci set luci.main.mediaurlbase='/luci-static/bootstrap'
uci commit luci && /etc/init.d/uhttpd restart
```

---

## 2.2 开机没有 Wi-Fi（最常见）

```sh
lsmod | grep mt7915e          # 无输出 = 驱动未加载
cat /etc/modules.d/mt7915e    # 必须是单独一行 mt7915e
```

**根因**：该文件属于 `kmod-mt7915e` 包，内容必须是模块名 `mt7915e`。
覆盖成 `options ...` 或删除它，开机就不会加载驱动，**完全没有无线信号**。

修复：

```sh
printf 'mt7915e\n' > /etc/modules.d/mt7915e
chmod 644 /etc/modules.d/mt7915e
modprobe mt7915e
wifi reload
iw dev | grep ssid
```

驱动在但接口没起：

```sh
wifi down; sleep 2; wifi up
logread | grep -i hostapd | tail -10
```

---

## 2.3 Wi-Fi 连不上

```sh
iw dev                      # SSID / 信道 / 状态
iwinfo | head -30           # 加密方式
uci show wireless | grep -E 'ssid|encryption|channel'
```

- 密码含特殊字符 → 用 `uci set wireless.default_radioN.key='...'` 直接改
- 信道被法规限制 → `iw reg get` 确认国家码
- 5G 用了 DFS 信道（52–64、100–144）→ 换 149 或 36

---

## 2.4 连上但上不了网

```sh
ifstatus wan | grep -E 'up|address'
ifstatus wan6 | grep -E 'up|ipv6-prefix'
logread | grep -iE 'udhcpc|pppd|odhcp' | tail
```

路由器自己测试：

```sh
ping -4 -c3 223.5.5.5
ping -6 -c3 2400:3200::1
nslookup example.com 127.0.0.1
```

---

## 2.5 插网线后电脑断网

**原因**：新网卡拿到默认网关且跃点更低，把默认路由抢走了。

路由器侧看不出问题，要在**电脑**上查：

```powershell
Get-NetRoute -DestinationPrefix 0.0.0.0/0 |
  Format-Table ifIndex,NextHop,RouteMetric,InterfaceMetric
```

修复（管理员 PowerShell）：

```powershell
# 网卡名先用 Get-NetAdapter 查，中文系统通常是 "WLAN"
Set-NetIPInterface -InterfaceAlias "WLAN" -AutomaticMetric Disabled -InterfaceMetric 1
# 有线设高跃点
Set-NetIPInterface -InterfaceAlias "<有线网卡名>" -AutomaticMetric Disabled -InterfaceMetric 9999
```

被调试设备本身没有外网时，也可以给它静态 IP 并**留空网关**，从根源上不产生默认路由。

---

## 2.6 所有域名解析失败（REFUSED）

```sh
nslookup example.com 127.0.0.1
# ** server can't find example.com: REFUSED
```

这是 **dnsmasq 没有上游 DNS** 的正常表现，不是配置错误。

```sh
cat /tmp/resolv.conf.d/resolv.conf.auto   # 应有运营商 DNS
ifstatus wan | grep dns-server
```

WAN 接好自动恢复。

---

## 2.7 广告拦不住

```sh
/etc/init.d/adblock status
```

⚠️ **计数为 0 不代表没拦截**——无外网时订阅下载失败会重置计数。

真正的验证：

```sh
ls /tmp/dnsmasq.*.d/adb_list.overall
wc -l /tmp/dnsmasq.*.d/adb_list.overall   # 应有几千行
nslookup doubleclick.net 127.0.0.1         # 应 NXDOMAIN
```

列表为空时：

```sh
ls -l /etc/adblock/adblock.blocklist      # 本地列表还在吗
uci get adblock.global.adb_trigger        # 必须是 lan，否则开机不启动
/etc/init.d/adblock restart && sleep 15
wc -l /tmp/dnsmasq.*.d/adb_list.overall
```

---

## 2.8 内存不足 / 服务被杀

```sh
free -m
tail -20 /root/mem.log
```

| 指标 | 正常 | 危险 |
|---|---|---|
| `avail` | > 15000 | < 8000 |
| `swap_used` | 0 | 长期 > 30000 |

紧急释放：

```sh
/etc/init.d/ttyd stop              # 网页终端，按需再开
rm -rf /tmp/pkgs /tmp/*.ipk
echo 3 > /proc/sys/vm/drop_caches
```

OOM 杀了 dnsmasq：`/etc/init.d/dnsmasq restart`

---

## 2.9 SSH 认证失败

```
root@192.168.1.1: Permission denied
```

**先等 60 秒**。dropbear 对连续认证失败有惩罚延迟，短时间内会拒绝所有连接。

```sh
ssh -o StrictHostKeyChecking=no root@192.168.1.1
```

忘记密码 → failsafe 模式（见 [RECOVERY.md](RECOVERY.md) §2）。

---

## 3. 日志位置

| 内容 | 路径 |
|---|---|
| 系统日志 | `logread` |
| 内核日志 | `dmesg` |
| 内存趋势 | `/root/mem.log` |
| DHCP 租约 | `/tmp/dhcp.leases` |
| 连接跟踪 | `/proc/net/nf_conntrack` |
| adblock 结果 | `/tmp/dnsmasq.*.d/adb_list.overall` |

一键收集（自动脱敏）：

```sh
ssh root@192.168.1.1 'cat > /tmp/collect.sh' < scripts/collect.sh
ssh root@192.168.1.1 'sh /tmp/collect.sh'
```
