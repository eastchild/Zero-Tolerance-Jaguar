# Run a ROM in BigPEmu and capture its window every $Every seconds for $Seconds seconds.
# usage: powershell -File tools\bigpcap.ps1 -Rom <rom.j64> -Out <dir> [-Seconds 70] [-Every 1]
#        [-Exe <BigPEmu.exe>]
# BigPEmu has no input/screenshot scripting we can use: build the ROM with ZT_AUTOPLAY=1 (the
# program presses Start itself), the captures are taken from the screen (the window must stay
# visible).
param(
    [Parameter(Mandatory = $true)][string]$Rom,
    [Parameter(Mandatory = $true)][string]$Out,
    [int]$Seconds = 70,
    [double]$Every = 1,
    [string]$Exe = "D:\RetroBat\emulators\bigpemu\BigPEmu.exe",
    [string]$Extra = ""
)
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class W32 {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
}
"@
[W32]::SetProcessDPIAware() | Out-Null
New-Item -ItemType Directory -Force $Out | Out-Null
$p = Start-Process -FilePath $Exe -ArgumentList ('"' + (Resolve-Path $Rom).Path + '" ' + $Extra) -PassThru
$t0 = Get-Date
while ($p.MainWindowHandle -eq 0 -and ((Get-Date) - $t0).TotalSeconds -lt 15) { Start-Sleep -Milliseconds 200; $p.Refresh() }
$h = $p.MainWindowHandle
$n = 0
while (((Get-Date) - $t0).TotalSeconds -lt $Seconds) {
    [W32]::SetForegroundWindow($h) | Out-Null
    $r = New-Object W32+RECT
    [W32]::GetWindowRect($h, [ref]$r) | Out-Null
    $w = $r.R - $r.L; $hh = $r.B - $r.T
    if ($w -gt 0 -and $hh -gt 0) {
        $bmp = New-Object System.Drawing.Bitmap $w, $hh
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size)
        $sec = [int](((Get-Date) - $t0).TotalSeconds * 10)
        $bmp.Save((Join-Path $Out ("cap_{0:D4}_{1:D5}.png" -f $n, $sec)), [System.Drawing.Imaging.ImageFormat]::Png)
        $g.Dispose(); $bmp.Dispose()
        $n++
    }
    Start-Sleep -Milliseconds ([int]($Every * 1000))
}
Stop-Process -Id $p.Id -Force
"$n captures in $Out"

