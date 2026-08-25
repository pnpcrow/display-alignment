# 단일 실행으로: 앱 전경 활성화 → 클릭(선택) → 드래그(이동) → 화살표 키 → 상태 보고
param(
  [int]$ClickX = 500,
  [int]$ClickY = 600,
  [int]$Dx = 120,
  [int]$Dy = -80
)
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class M {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, UIntPtr o);
}
'@
$p = Get-Process display_alignment -ErrorAction Stop
$h = $p.MainWindowHandle

# 1) 앱을 전경으로
[M]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 600
Write-Output ("foreground is app: " + ([M]::GetForegroundWindow() -eq $h))

# 2) 클릭 (선택)
[M]::SetCursorPos($ClickX, $ClickY) | Out-Null
Start-Sleep -Milliseconds 200
[M]::mouse_event(2,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 60
[M]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
Start-Sleep -Milliseconds 400
Write-Output "click done"

# 3) 드래그 (이동)
[M]::SetCursorPos($ClickX, $ClickY) | Out-Null
Start-Sleep -Milliseconds 150
[M]::mouse_event(2,0,0,0,[UIntPtr]::Zero)
Start-Sleep -Milliseconds 80
[M]::SetCursorPos($ClickX + $Dx, $ClickY + $Dy) | Out-Null
Start-Sleep -Milliseconds 120
[M]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
Start-Sleep -Milliseconds 400
Write-Output "drag done"

# 4) 화살표 키 x10 (위로)
1..10 | ForEach-Object {
  [M]::keybd_event(0x26, 0, 0, [UIntPtr]::Zero)      # VK_UP down
  Start-Sleep -Milliseconds 30
  [M]::keybd_event(0x26, 0, 2, [UIntPtr]::Zero)      # up
  Start-Sleep -Milliseconds 40
}
Write-Output "keys done"
