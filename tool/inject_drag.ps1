param(
  [int]$X = 932,
  [int]$Y = 1170,
  [int]$Dx = 90,
  [int]$Dy = -70
)
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class M {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, UIntPtr e);
}
'@
[M]::SetCursorPos($X, $Y) | Out-Null
Start-Sleep -Milliseconds 150
[M]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)   # LEFTDOWN
Start-Sleep -Milliseconds 100
[M]::SetCursorPos($X + $Dx, $Y + $Dy) | Out-Null
Start-Sleep -Milliseconds 100
[M]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)   # LEFTUP
Write-Output "drag done: ($X,$Y) -> ($($X+$Dx),$($Y+$Dy))"
