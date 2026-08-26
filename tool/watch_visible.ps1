# Watches the app's main window visibility at 100ms resolution.
# Usage: powershell -File tool\watch_visible.ps1 [pid]   (0 = wait for new process)
param([int]$ProcId = 0)
$ErrorActionPreference = 'Stop'
Add-Type '
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class VisWatch {
  public delegate bool EnumProc(IntPtr h, IntPtr lp);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr lp);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern int GetWindowTextW(IntPtr h, [MarshalAs(UnmanagedType.LPWStr)] StringBuilder t, int n);
  public static bool Found = false;
  public static bool Cb(IntPtr h, IntPtr lp) {
    uint p; GetWindowThreadProcessId(h, out p);
    if (p == (uint)lp.ToInt32()) {
      var sb = new StringBuilder(256); GetWindowTextW(h, sb, 256);
      if (sb.ToString().StartsWith("Display Align")) { Found = IsWindowVisible(h); }
    }
    return true;
  }
  public static bool Check(int pid) {
    Found = false;
    EnumWindows(new EnumProc(Cb), new IntPtr(pid));
    return Found;
  }
}'
if ($ProcId -le 0) {
  $before = @(Get-Process display_alignment -ErrorAction SilentlyContinue).Count
  Start-Process -FilePath "C:\Develop\Repositories\display-alignment\build\windows\x64\runner\Release\display_alignment.exe" -ArgumentList "--hidden"
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ((Get-Process display_alignment -ErrorAction SilentlyContinue).Count -le $before) { Start-Sleep -Milliseconds 30 }
  $ProcId = (Get-Process display_alignment | Sort-Object StartTime | Select-Object -Last 1).Id
  Write-Output "pid=$ProcId t0=$($sw.ElapsedMilliseconds)ms"
}
$sw = [Diagnostics.Stopwatch]::StartNew()
while ($sw.ElapsedMilliseconds -lt 15000) {
  if ([VisWatch]::Check($ProcId)) {
    Write-Output ("VISIBLE at +{0}ms" -f $sw.ElapsedMilliseconds)
    exit
  }
  Start-Sleep -Milliseconds 100
}
Write-Output "still hidden after 15s"
