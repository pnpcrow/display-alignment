# Lists all top-level windows of the app process with visibility flags.
# Usage: powershell -File tool\vischeck.ps1
$ErrorActionPreference = 'Stop'
Add-Type '
using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Collections.Generic;
public static class Vis2 {
  public delegate bool EnumProc(IntPtr h, IntPtr lp);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr lp);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern int GetWindowTextW(IntPtr h, [MarshalAs(UnmanagedType.LPWStr)] StringBuilder t, int n);
  public static List<string> Found = new List<string>();
  public static bool Cb(IntPtr h, IntPtr lp) {
    uint p; GetWindowThreadProcessId(h, out p);
    if (p == (uint)lp.ToInt32()) {
      var sb = new StringBuilder(256); GetWindowTextW(h, sb, 256);
      Found.Add("title=[" + sb.ToString() + "] visible=" + IsWindowVisible(h));
    }
    return true;
  }
}'
$proc = Get-Process display_alignment | Select-Object -First 1
[void][Vis2]::EnumWindows([Vis2+EnumProc]{ param($h,$lp) return [Vis2]::Cb($h,$lp) }, [IntPtr]$proc.Id)
Write-Output "pid=$($proc.Id)"
[Vis2]::Found | ForEach-Object { Write-Output "  $_" }
