# ============================================================
#  强制真实扫描周围 Wi-Fi（Windows）
#  netsh 默认读缓存，可能看不到刚改过 SSID / 信道的 AP
#  用法：powershell -ExecutionPolicy Bypass -File wlanscan.ps1
# ============================================================
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class Wlan {
    [DllImport("wlanapi.dll")]
    public static extern int WlanOpenHandle(int clientVersion, IntPtr conf, out int negotiated, out IntPtr handle);
    [DllImport("wlanapi.dll")]
    public static extern int WlanEnumInterfaces(IntPtr handle, IntPtr reserved, out IntPtr list);
    [DllImport("wlanapi.dll")]
    public static extern int WlanScan(IntPtr handle, ref Guid guid, IntPtr ssid, IntPtr ieData, IntPtr opcode);
}
"@ -ErrorAction Stop

$neg = 0; $h = [IntPtr]::Zero
[void][Wlan]::WlanOpenHandle(2, [IntPtr]::Zero, [ref]$neg, [ref]$h)

$list = [IntPtr]::Zero
[void][Wlan]::WlanEnumInterfaces($h, [IntPtr]::Zero, [ref]$list)
$count = [Runtime.InteropServices.Marshal]::ReadInt32($list)

for ($i = 0; $i -lt $count; $i++) {
    $off = 8 + $i * (16 + 512 + 4)          # GUID + 描述 + 状态
    $guid = [Runtime.InteropServices.Marshal]::PtrToStructure([IntPtr]([IntPtr]::Add($list, $off)), [type][Guid])
    $desc = [Runtime.InteropServices.Marshal]::PtrToStringUni([IntPtr]::Add($list, $off + 16))
    $rc = [Wlan]::WlanScan($h, [ref]$guid, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero)
    Write-Host ("扫描 {0} ... rc={1}" -f $desc, $rc)
}

Start-Sleep -Seconds 7

Write-Host ""
netsh wlan show networks mode=bssid |
    Select-String -Pattern '^SSID|BSSID 1|Signal|Channel|频道|波段|信号' |
    ForEach-Object { $_.Line.Trim() }
