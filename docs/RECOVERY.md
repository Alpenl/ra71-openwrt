# 救援与回退

按代价从低到高排列。**每一步都先确认上一步无效再做下一步。**

---

## 1. 断电重启

90% 的问题重启就好。

```sh
# 能 SSH 的话
reboot
# 不能的话：拔电源，等 10 秒，插回
```

等 60–90 秒。启动完成后检查：

```sh
iw dev | grep ssid
free -m
logread | tail -20
```

---

## 2. failsafe 模式

适用：系统能启动，但配置坏了（比如改错 IP、关掉 SSH、无线配置错误）。

1. 拔掉电源
2. **按住 reset 不放**，插上电源
3. 等 5–10 秒，看到系统灯**快速闪烁**时松开
4. 电脑网线接 LAN 口，手动把 IP 设为 `192.168.1.2/24`
5. `telnet 192.168.1.1`（failsafe 模式只启动 telnetd，**SSH 不可用**、无需密码）

> Windows 默认没开 telnet 客户端：`dism /online /Enable-Feature /FeatureName:TelnetClient`，
> 或用 PuTTY 选 Telnet 模式。

进入后：

```sh
mount_root                      # 挂载 overlay 才能改持久化配置

# 例：恢复无线
uci set wireless.radio0.disabled='0'
uci set wireless.default_radio0.disabled='0'
uci commit wireless

# 例：恢复 LAN IP
uci set network.lan.ipaddr='192.168.1.1'
uci commit network

reboot
```

failsafe 模式下改动**默认不保存**，必须 `mount_root` 后再改。

---

## 3. 重新刷入 OpenWrt

适用：系统能起来，想推到干净状态。

```sh
# 下载对应版本的 sysupgrade 镜像
sysupgrade -n /tmp/openwrt-...-sysupgrade.bin
```

`-n` 表示不保留配置。想保留就省略 `-n`。

> ⚠️ 刷机后分区名会变：`mtd6 = kernel`（4 MB）、`mtd7 = ubi`（121 MB）。
> **没有名为 `firmware` 的分区**，不要照抄原厂的 `mtd write ... firmware`。

---

## 4. 回退原厂固件

前提：**Bootloader（mtd0）从未被修改**，原厂 u-boot 仍在。

### 4.1 原厂恢复模式（优先尝试，免拆机）

1. 断电
2. 按住 reset 不放，插电源
3. 等 8–10 秒松开
4. 浏览器访问 `http://192.168.31.1`
5. 用小米「路由器修复工具」或网页上传原厂固件

> 该路径在部分机型上不可用，若打不开 192.168.31.1，走 §4.2。

### 4.2 串口恢复

需要 USB-TTL（CH340/CP2102）+ 拆壳。

| 参数 | 值 |
|---|---|
| 波特率 | 115200 |
| 数据位 / 停止位 / 校验 | 8 / 1 / None |
| 接线 | TX↔RX、RX↔TX、GND↔GND |

**不要接 VCC**（可能烧坏板子）。

`nvram` 中 `boot_wait=on` 已设置，上电后 u-boot 会停留数秒：

```
Hit any key to stop reboot
```

进入命令行后，原厂 u-boot 内置 MTK 升级工具：

```
mtkupgrade fw        # 从 TFTP 服务器拉固件写入
```

默认地址：

```
ipaddr   = 192.168.1.1
serverip = 192.168.1.2
```

在电脑 `192.168.1.2` 上起一个 TFTP 服务即可。

---

## 5. 用备份还原

### 5.1 OpenWrt 配置

```sh
# 不依赖 sftp-server 的传目录方式
tar czf - backup-config | ssh root@192.168.1.1 'tar xzf - -C /tmp'
ssh root@192.168.1.1 'sh /tmp/backup-config/restore.sh /tmp/backup-config'
```

> 如果装了 `openssh-sftp-server`，也可以用 `scp -r backup-config root@192.168.1.1:/tmp/`。

### 5.2 原厂全分区

刷机前导出的 `mtd*.bin` 只能在**分区名匹配**的环境下写回。
OpenWrt 下的分区名与原厂不同，因此：

- 回原厂优先用 §4.1 / §4.2
- 分区文件主要用于「确认某个分区内容」或编程器烧录

### 5.3 检查分区完整性

```sh
# 在本地电脑上，对照刷机前导出的文件
cat /proc/mtd                    # 路由器侧的分区表（偏移 / 大小）
sha256sum mtd*.bin               # 本地备份文件的校验和
```

---

## 6. 判断「砖」的等级

| 现象 | 等级 | 出路 |
|---|---|---|
| 能 ping，SSH 通 | 软故障 | 重启 / failsafe |
| 能 ping，SSH 不通 | 软故障 | failsafe |
| ping 不通，灯正常闪 | 系统挂了 | 串口 |
| ping 不通，灯常亮/不闪 | u-boot 可能正常 | 原厂恢复模式 |
| 上电无任何反应 | 硬件 | 编程器 / 报废 |

---

## 7. 预防措施

1. **刷机前全分区备份**（13 个文件，校验体积）
2. **只写 mtd6**，永远不动 mtd0 和 mtd10
3. 保持 `boot_wait=on`，给串口留出中断窗口
4. `sysupgrade -b` 定期导出配置
5. 改动前记下原值，改完立刻验证
