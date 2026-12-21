param(
    [string]$OutPath = (Join-Path (Resolve-Path (Join-Path $PSScriptRoot "..")).Path "dist\mc_live.png")
)

Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class WinCap {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder sb, int maxCount);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdcBlt, uint nFlags);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@

[WinCap]::SetProcessDPIAware() | Out-Null
$script:found = [IntPtr]::Zero
$script:foundTitle = ""
$cb = [WinCap+EnumWindowsProc]{
    param($h, $l)
    if ([WinCap]::IsWindowVisible($h)) {
        $sb = New-Object System.Text.StringBuilder 256
        [WinCap]::GetWindowText($h, $sb, 256) | Out-Null
        $t = $sb.ToString()
        if (($t -match "Minecraft|Fabric Loader|NeoForge|Forge") -and ($t -notmatch "Visual Studio Code|PowerShell|Terminal")) {
            $script:found = $h
            $script:foundTitle = $t
            return $false
        }
    }
    return $true
}
[WinCap]::EnumWindows($cb, [IntPtr]::Zero) | Out-Null
if ($script:found -eq [IntPtr]::Zero) {
    Write-Error "Minecraft window not found"
    exit 1
}

$rect = New-Object WinCap+RECT
[WinCap]::GetWindowRect($script:found, [ref]$rect) | Out-Null
$w = $rect.Right - $rect.Left
$h = $rect.Bottom - $rect.Top
Write-Host "Found window: $($script:foundTitle) (${w}x${h}) at ($($rect.Left),$($rect.Top))"

$dir = Split-Path -Parent $OutPath
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }

$bmp = New-Object System.Drawing.Bitmap($w, $h)
$gfx = [System.Drawing.Graphics]::FromImage($bmp)
$hdc = $gfx.GetHdc()
$ok = [WinCap]::PrintWindow($script:found, $hdc, 2)
$gfx.ReleaseHdc($hdc)
if (-not $ok) {
    $gfx.CopyFromScreen($rect.Left, $rect.Top, 0, 0, $bmp.Size)
}
$bmp.Save($OutPath, [System.Drawing.Imaging.ImageFormat]::Png)
$gfx.Dispose()
$bmp.Dispose()
Write-Host "Saved screenshot to $OutPath"
