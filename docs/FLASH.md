# 刷机详解

## 1. 可行性的三个证据

刷机前必须先确认这三件事，缺一不可：

### 1.1 分区表对得上

```sh
cat /proc/mtd
```

原厂 RA71 的分区（偏移 + 大小）：

```
mtd0  Bootloader   0x00000000  0x00080000
mtd1  Nvram        0x00080000  0x00040000
mtd2  Bdata        0x000c0000  0x00040000     ← 仅 RA71 导出
mtd3  Factory      0x00100000  0x00080000
mtd4  crash        0x00180000  0x00040000
mtd5  crash_log    0x001c0000  0x00040000
mtd6  firmware     0x00200000  0x01e00000     ← 刷写目标
mtd7  kernel       0x00200000  0x002e0000     ┐ 与 mtd6 重叠，
mtd8  rootfs       0x004e0000  0x01b20000     │ 原厂固件内部的
mtd9  rootfs_data  0x00ea0000  0x01160000     ┘ 逻辑子分区
mtd10 firmware1    0x02000000  0x01e00000     ← 原厂第二固件槽
mtd11 overlay      0x03e00000  0x03200000
mtd12 obr          0x07000000  0x01000000
```

> `mtd7/8/9` 与 `mtd6` 是同一片物理区域的逻辑视图，用于 A/B 双固件机制。

与 OpenWrt 官方 CR6606 DTS 对比，**Bootloader / Nvram / Factory / crash / crash_log 五个分区的绝对偏移完全一致**，
固件区都从 `0x200000` 开始。RA71 多导出的 `Bdata`（`0xC0000`）在 CR6606 DTS 中未单独声明，物理区间位置相同。

### 1.2 Bootloader 同源

```sh
strings /dev/mtd0 | grep -i 'U-Boot'
# U-Boot 2018.09 for mt7621_nand_r
```

CR660x 系列用的也是 2018.09 这一版。OpenWrt 提交记录里明确写了
「This router has a relatively fresh uboot (2018.09)… we use legacy image instead」，
而官方镜像正是 legacy uImage（文件头 `27 05 19 56`）。

### 1.3 无线同驱动

```sh
dmesg | grep -i mt7915
# mt7915e 0000:02:00.0: HW/SW Version: 0x8a108a10
```

RA71 是 MT7915D，CR6606 是 MT7905DAN + MT7975DN，两者都由 `mt7915e` 驱动。
Factory 分区（射频校准）偏移相同，实测校准数据可直接被驱动读取。

---

## 2. 准备

### 2.1 工具

| 工具 | 用途 |
|---|---|
| 网线 | 电脑直连路由器 LAN 口（不要走无线刷机） |
| SSH 客户端 | Windows 自带、PuTTY、Termius 均可 |
| 浏览器 | 后续访问 LuCI |

### 2.2 镜像

```sh
BASE=https://downloads.openwrt.org/releases/24.10.0/targets/ramips/mt7621
IMG=openwrt-24.10.0-ramips-mt7621-xiaomi_mi-router-cr6606-squashfs-firmware.bin

curl -O $BASE/$IMG
curl -s $BASE/sha256sums | grep $IMG | sha256sum -c -
```

**务必校验 sha256。** 不完整的固件是所有砖的来源。

### 2.3 官方镜像校验值（24.10.0）

以下为本项目实测使用的镜像，字节数与哈希均已核对：

| 镜像 | 大小 | SHA-256 |
|---|---|---|
| `...-cr6606-squashfs-firmware.bin` | 9,699,328 B | `234674bb757d9c4564018fa7c35efbc99d60eaa0a3207cb2234da072e0533018` |
| `...-cr6606-initramfs-kernel.bin` | 7,336,838 B | `bee3812688a6a1f4825e572efd2a8d20d98594b1471858180e51c3bb3f35e34e` |

> 本项目**不分发固件二进制**。官方地址是唯一权威来源，请从
> `https://downloads.openwrt.org/releases/24.10.0/targets/ramips/mt7621/`
> 下载后自行核对上方哈希。

---

## 3. 备份（不可跳过）

### 3.1 导出全部分区

```sh
# 在本地电脑上执行，流式拉取（路由器 /tmp 是 tmpfs，只有 58MB）
for i in 0 1 2 3 4 5 6 7 8 9 10 11 12; do
  ssh root@192.168.31.1 "dd if=/dev/mtd$i bs=65536 2>/dev/null" > mtd$i.bin
done
sha256sum mtd*.bin > SHA256SUMS
```

> 不要先 dd 到路由器 `/tmp` 再拷出来——13 个分区合计约 177 MB，会撑爆只有 58 MB 的 tmpfs。

### 3.2 校验完整性

每个文件的体积必须与 `cat /proc/mtd` 中的 size 完全一致：

```sh
for f in mtd*.bin; do echo "$f $(wc -c < $f)"; done     # Linux / macOS 通用
# 对照 /proc/mtd 里每个分区的 size（十六进制换算成字节）
```

### 各分区用途

| 分区 | 关键性 | 说明 |
|---|---|---|
| `mtd0` Bootloader | 🔴 极高 | 写坏只能拆芯片 |
| `mtd1` Nvram | 🟡 高 | u-boot 环境变量（bootcmd / 启动标志） |
| `mtd2` Bdata | 🟡 高 | 设备标识 |
| `mtd3` Factory | 🔴 极高 | 射频校准，**永远不要覆盖** |
| `mtd4/5` crash | 🟢 低 | 崩溃日志 |
| `mtd6` firmware | 🟢 可覆盖 | 就是我们刷写的目标 |
| `mtd10` firmware1 | 🟡 保留 | 原厂第二固件槽，**不要动** |

---

## 4. 写入

```sh
# 原厂 dropbear 不一定带 sftp-server；用 cat 推送最稳
ssh root@192.168.31.1 'cat > /tmp/fw.bin' < $IMG

ssh root@192.168.31.1

# 告诉 u-boot：槽 1 已失败，优先启动槽 0
nvram set flag_try_sys1_failed=0
nvram set flag_try_sys2_failed=1
nvram commit

# 写入并重启
mtd -r write /tmp/fw.bin firmware
```

### 为什么只写 mtd6

- `mtd0` 不动 → 原厂 u-boot 与它的恢复能力完整保留
- `mtd10` 不动 → 原厂固件仍在，是最后的退路
- 写入 `mtd6` 后，OpenWrt 在 `0x200000` 起建立自己的 `kernel` + `ubi`

### 写入过程中的正常输出

```
Unlocking firmware ...
Writing from /tmp/fw.bin to firmware ... [e][w][e][w]...
Rebooting ...
```

`[e]` 是擦除，`[w]` 是写入，交替出现属正常。

---

## 5. 首次启动

约 60 秒后：

```sh
ping 192.168.1.1
```

电脑应自动获取 `192.168.1.x` 的地址。浏览器打开 `http://192.168.1.1`，
用户名 `root`，密码留空，登录后立即设置密码（**空密码状态下 SSH 会被拒绝**）。

验证：

```sh
cat /tmp/sysinfo/model              # Xiaomi Mi Router CR6606
ubus call system board              # 版本信息
iw dev                              # 无线接口
```

> `board_name` 显示 `xiaomi,mi-router-cr6606` 是预期行为，不影响任何功能。

---

## 6. 刷机后检查清单

```sh
# 无线
iw dev | grep -E 'Interface|ssid|channel'

# 内存
free -m

# 分区（此时名字已变）
cat /proc/mtd
# mtd6 "kernel" 4 MB, mtd7 "ubi" 121 MB

# 服务
logread | tail -30
```

---

## 7. 失败了怎么办

见 [RECOVERY.md](RECOVERY.md)。

判断顺序：**能 ping → 看 SSH；不能 ping → 看灯 → 走救援**。
