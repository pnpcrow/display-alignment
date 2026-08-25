# Clicks a screen point with SendInput (real input stream — works with
# Flutter's pointer pipeline) and verifies the target window is foreground.
# Usage: powershell -File tool\click_point.ps1 -X 71 -Y 260 [-ProcId 6612]
param(
  [int]$X,
  [int]$Y,
  [int]$ProcId = 0
)
$ErrorActionPreference = 'Stop'
Add-Type '
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class NativeInput {
  public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr lParam);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern int GetWindowTextW(IntPtr hWnd, [MarshalAs(UnmanagedType.LPWStr)] StringBuilder text, int count);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] inputs, int size);
  public static IntPtr Found = IntPtr.Zero;
  public static string FoundTitle = "";
  public static bool ByPid(IntPtr h, IntPtr lParam) {
    uint pid; GetWindowThreadProcessId(h, out pid);
    if (pid == (uint)lParam.ToInt32() && IsWindowVisible(h)) {
      var sb = new StringBuilder(256); GetWindowTextW(h, sb, 256);
      Found = h; FoundTitle = sb.ToString();
    }
    return true;
  }

  [StructLayout(LayoutKind.Sequential)]
  public struct INPUT { public uint type; public InputUnion u; }
  [StructLayout(LayoutKind.Explicit)]
  public struct InputUnion {
    [FieldOffset(0)] public MOUSEINPUT mi;
    [FieldOffset(0)] public KEYBDINPUT ki;
  }
  [StructLayout(LayoutKind.Sequential)]
  public struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Sequential)]
  public struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }

  public static void Click(int x, int y) {
    SetCursorPos(x, y);
    var down = new INPUT { type = 0 }; down.u.mi.dwFlags = 0x0002; // LEFTDOWN
    var up = new INPUT { type = 0 }; up.u.mi.dwFlags = 0x0004;     // LEFTUP
    SendInput(2, new[] { down, up }, Marshal.SizeOf(typeof(INPUT)));
  }
  public static void AltTap() {
    var altDown = new INPUT { type = 1 }; altDown.u.ki.wVk = 0x12;
    var altUp = new INPUT { type = 1 }; altUp.u.ki.wVk = 0x12; altUp.u.ki.dwFlags = 2;
    SendInput(2, new[] { altDown, altUp }, Marshal.SizeOf(typeof(INPUT)));
  }
}'

$targetPid = $ProcId
if ($targetPid -le 0) {
  $proc = Get-Process display_alignment -ErrorAction Stop | Select-Object -First 1
  $targetPid = $proc.Id
}
[void][NativeInput]::EnumWindows([NativeInput+EnumProc]{ param($h, $lp)
  return [NativeInput]::ByPid($h, $lp)
}, [IntPtr]$targetPid)

if ([NativeInput]::Found -eq [IntPtr]::Zero) { throw "no visible window for pid $targetPid" }
$hwnd = [NativeInput]::Found

# Foreground-lock workaround: ALT tap grants this process the right to set foreground.
[NativeInput]::AltTap()
Start-Sleep -Milliseconds 120
[void][NativeInput]::SetForegroundWindow($hwnd)
Start-Sleep -Milliseconds 450

$fg = [NativeInput]::GetForegroundWindow()
$fgIsTarget = ($fg -eq $hwnd)
Write-Output "hwnd=$hwnd fg_is_target=$fgIsTarget"

[NativeInput]::Click($X, $Y)
Start-Sleep -Milliseconds 150
Write-Output "sent click ($X, $Y)"
