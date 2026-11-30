# Redmi AX1800 (RA71) → OpenWrt

> 把红米路由器 AX1800 刷成 OpenWrt 24.10。**不改 Bootloader，保留原厂回退能力，全程可逆。**

<p align="center">
  <code>MT7621A</code> · <code>128 MB RAM</code> · <code>128 MB NAND</code> · <code>Wi-Fi 6 / MT7915D</code>
</p>

<p align="center">
  <img alt="OpenWrt" src="https://img.shields.io/badge/OpenWrt-24.10-00B5E2?style=flat-square">
  <img alt="Target" src="https://img.shields.io/badge/target-ramips%2Fmt7621-3d8b40?style=flat-square">
  <img alt="Status" src="https://img.shields.io/badge/status-%E5%AE%9E%E6%9C%BA%E9%AA%8C%E8%AF%81-success?style=flat-square">
  <a href="https://github.com/Alpenl/ra71-openwrt/releases/latest"><img alt="Release" src="https://img.shields.io/github/v/release/Alpenl/ra71-openwrt?style=flat-square&color=3d8b40"></a>
  <img alt="License" src="https://img.shields.io/badge/license-MIT-5a6472?style=flat-square">
</p>

---

## 这个项目解决什么

市面上的教程大多在讲 **小米 AX1800 (RA67, 高通 IPQ6000)**，和 **红米 AX1800 (RA71, 联发科 MT7621)** 是两台完全不同的机器。RA71 又没有官方 OpenWrt 支持，于是网上充斥着「刷 pb-boot」「刷 Breed」的高风险方案。

本项目验证了另一条路：

> **RA71 的硬件与小米 CR6606 高度一致，可以直接刷 CR6606 的官方镜像，只写固件分区（mtd6），Bootloader 保持原样。**

| | 结果 |
|---|---|
| 改 Bootloader | ❌ 不需要 |
| 拆机 / 串口 | ❌ 不需要 |
| 失败后恢复 | ✅ 原厂双固件槽 + 原厂 u-boot 仍在 |
| 可逆性 | ✅ 13 个分区全量备份；原厂 u-boot 与 `firmware1` 原厂固件均未改动 |

---

## 适用范围

| | 说明 |
|---|---|
| ✅ 支持 | **Redmi 路由器 AX1800（型号代码 RA71）**，原厂固件 1.0.8x |
| ✅ 系统 | OpenWrt **24.10.x**（`ramips/mt7621`） |
| ❌ 不支持 | 小米 AX1800（RA67，高通 IPQ6000）—— 完全不同的机器 |
| ❌ 不支持 | Redmi AX5（同为 RA67 平台） |

**认准型号代码。** 机身标签或后台「设备信息」里能看到 RA71 才是本文的对象。

---

## 兼容性

RA71 与 CR6606 的逐项对照（**本机实测**）：

| 项目 | Redmi AX1800 / RA71 | Xiaomi CR6606 | |
|---|---|---|---|
| SoC | MT7621 ver:1 eco:3 | MT7621AT | ✅ |
| U-Boot | `U-Boot 2018.09 for mt7621_nand_r` | 2018.09 | ✅ |
| Flash | 128 MB NAND，128 KB 擦除块 | 128 MB NAND | ✅ |
| 无线 | MT7915D | MT7905DAN + MT7975DN | ✅ 同驱动 `mt7915e` |
| Bootloader 偏移 | `0x00000000 / 0x80000` | `0x0 / 0x80000` | ✅ |
| Nvram | `0x00080000 / 0x40000` | `0x80000 / 0x40000` | ✅ |
| Factory | `0x00100000 / 0x80000` | `0x100000 / 0x80000` | ✅ |
| 固件区起始 | `0x00200000` | `0x200000` | ✅ |
| **RAM** | **128 MB** | 256 MB | ⚠️ 镜像不依赖，实测正常 |

**Bootloader / Nvram / Factory / crash / crash_log 五个分区的绝对偏移完全一致**，固件区起点相同；
RA71 只是多导出了一个 `Bdata`（`0xC0000`），物理区间在 CR6606 的 DTS 中未单独声明。
U-Boot 同版本分支，无线同驱动。**这是可行性的全部依据。**

---

## 快速开始

### 1. 备份（动手前必做）

```sh
ssh root@192.168.31.1 'cat /proc/mtd'     # 先确认分区表

# 直接流式拉回本地（/tmp 只有 58 MB，装不下约 177 MB 的分区）
for i in 0 1 2 3 4 5 6 7 8 9 10 11 12; do
  ssh root@192.168.31.1 "dd if=/dev/mtd$i bs=65536 2>/dev/null" > mtd$i.bin
done
```

逐个核对体积是否与 `/proc/mtd` 一致。**没有备份不要继续。**

### 2. 下载镜像

两种来源任选，**下载后都要核对 SHA-256**：

- **本仓库 Release**（国内下载更快，附 `SHA256SUMS-24.10.txt`）：
  <https://github.com/Alpenl/ra71-openwrt/releases/latest>
- **OpenWrt 官方**（权威来源）：

```sh
BASE=https://downloads.openwrt.org/releases/24.10.0/targets/ramips/mt7621
IMG=openwrt-24.10.0-ramips-mt7621-xiaomi_mi-router-cr6606-squashfs-firmware.bin
curl -O $BASE/$IMG
curl -s $BASE/sha256sums | grep $IMG > sum.txt && sha256sum -c sum.txt
```

### 3. 写入

```sh
# 原厂 dropbear 不一定带 sftp-server，用 cat 推送最稳
ssh root@192.168.31.1 'cat > /tmp/fw.bin' < $IMG

ssh root@192.168.31.1
nvram set flag_try_sys1_failed=0
nvram set flag_try_sys2_failed=1
nvram commit
mtd -r write /tmp/fw.bin firmware
```

路由器重启，约 60 秒后 `http://192.168.1.1` 即可访问。

### 4. 首次配置

- LuCI 登录 `root`，密码留空 → 设置新密码
- 时区、Wi-Fi、LAN 网段按需调整

### 5. 一键调优（可选）

```sh
ssh root@192.168.1.1 'cat > /tmp/tune.sh' < scripts/tune.sh
ssh root@192.168.1.1 'sh /tmp/tune.sh'
```

---

## 实测验证

| 项目 | 结果 |
|---|---|
| 刷入 CR6606 官方镜像 | ✅ 首次启动约 60 秒 |
| 有线 LAN / DHCP | ✅ 正常 |
| 2.4G + 5G 双频 | ✅ 均正常广播，802.11ax |
| IPv6（RA + SLAAC + DHCPv6） | ✅ 客户端同时拿到三种地址 |
| flow offload | ✅ nftables flowtable 生效，覆盖 v4/v6 |
| 重启后无线自启 | ✅ 连续多次冷启动验证 |
| 内存（128 MB） | ✅ 空闲 27–33 MB 可用（实测）；10 台设备为按典型负载估算 |

> 表中「实测」均为真实设备验证；吞吐量未做基准测试，文中不给具体 Mbps 数字。

### 未验证事项

以下内容基于原理与社区资料，**作者未在真机上验证**，请谨慎对待：

| 项目 | 状态 | 说明 |
|---|---|---|
| `restore.sh` 完整恢复流程 | ⚠️ 未实测 | 会清空配置；仅验证了「备份文件缺失时安全退出」 |
| 原厂恢复模式（按住 reset 进 `192.168.31.1`） | ⚠️ 未实测 | 部分机型可用，本项目未走到这一步 |
| 串口 `mtkupgrade fw` 刷回 | ⚠️ 未实测 | 命令取自 bootloader 字符串，未实际操作 |
| 原厂固件其它小版本（1.0.8x） | ⚠️ 未覆盖 | 仅在 **1.0.88** 上验证 |
| 吞吐量 / 并发设备数 | — | 无基准数据，文中不给具体数字 |

---

## FAQ

**会不会变砖？**
只要不动 `mtd0` 就不会。本方案只写 `mtd6`，原厂 u-boot 与 `firmware1` 原厂固件槽完整保留。
需要拆芯片的唯一场景是 bootloader 损坏——而本方案不写它。

**能回原厂吗？**
能。原厂 u-boot 还在，可通过恢复模式或串口回退，详见 [RECOVERY.md](docs/RECOVERY.md)。

**无线正常吗？**
正常。RA71 的 MT7915D 与 CR6606 是同驱动，Factory 射频校准分区偏移一致，实测双频可用。

**为什么不用 pb-boot / Breed？**
没必要，而且更危险。写 bootloader 是唯一可能导致拆芯片的操作，本方案完全绕开它。

**能跑代理内核（mihomo / sing-box）吗？**
不建议。128 MB 内存下 mihomo / sing-box 常驻需 25–40 MB，容易触发 OOM 杀掉 dnsmasq 导致全家断网。

---

## 目录结构

```
.
├── README.md               ← 你在这里
├── docs/
│   ├── FLASH.md            刷机详解与原理
│   ├── CONFIG.md           每一项配置的取舍理由
│   ├── TUNING.md           性能调优清单
│   ├── TROUBLESHOOTING.md  排错手册（症状 → 原因 → 处理）
│   └── RECOVERY.md         救援与回退原厂
├── scripts/
│   ├── backup.sh           导出配置备份（含自定义文件）
│   ├── restore.sh          一键恢复
│   ├── tune.sh             应用性能调优
│   ├── collect.sh          收集诊断信息（自动脱敏）
│   └── wlanscan.ps1        Windows 强制扫描周围 Wi-Fi
└── examples/
    ├── sysupgrade.conf     备份清单示例
    └── crontabs            内存日志示例
```

---

## 性能调优概览

| 项 | 效果 | 代价 |
|---|---|---|
| 软件 flow offload | NAT 转发显著提升（**未做吞吐实测**） | nlbwmon 统计失真 |
| 5G 换到 149 信道 | 避开干扰 + 更高允许功率 | 高频段穿透略差 |
| 关闭 legacy_rates | 2.4G 空口效率提升 | 老设备（802.11b）无法连接 |
| zram 64 MB | 内存压力时兜底，防 OOM 杀进程 | 少量 CPU |
| dnsmasq 缓存 1000 | 解析命中率提升 | ~1 MB 内存 |

详见 [docs/TUNING.md](docs/TUNING.md)。

---

## 已知取舍

- **flow offload 与 SQM 互斥**：要 QoS 必须关 offload
- **flow offload 会让 nlbwmon 统计偏小**：已建立的连接不再逐包计数
- **无 WAN 时 DNS 返回 REFUSED**：这是 dnsmasq 没有上游的正常表现
- **128 MB 内存**：10 台设备无压力，但不适合跑代理内核（mihomo/sing-box）

---

## 排错

先看 [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) 的症状速查表。
提 issue 前请运行：

```sh
ssh root@192.168.1.1 'cat > /tmp/collect.sh' < scripts/collect.sh
ssh root@192.168.1.1 'sh /tmp/collect.sh'
```

脚本会打包系统状态，并**自动剔除密码、密钥、PSK、MAC 与 SSID**。

---

## 免责声明

刷机有风险。本项目在作者自有的 RA71 上完整验证，但不构成对你设备的任何保证。
**请务必先做全分区备份**，并理解「只写 mtd6、不动 mtd0」是这方案安全的前提。

---

## License

[MIT](LICENSE)
