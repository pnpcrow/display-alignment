# Builds the Windows installer (Inno Setup) from the release build.
# Usage: powershell -File tool\make_installer.ps1 [-Version x.y.z]
# Version defaults to pubspec.yaml's version (+build suffix stripped).
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot

# 버전: pubspec.yaml 우선.
if (-not $Version) {
  $pubspec = Get-Content "$root\pubspec.yaml" -Raw
  if ($pubspec -match '(?m)^version:\s*([0-9.]+)') {
    $Version = $Matches[1]
  } else {
    $Version = '0.0.0'
  }
}

$releaseDir = "$root\build\windows\x64\runner\Release"
if (-not (Test-Path "$releaseDir\display_alignment.exe")) {
  throw 'release build 없음 — 먼저 flutter build windows --release'
}

$ISCC = @(
  "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
  "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
  "$env:ProgramFiles\Inno Setup 6\ISCC.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $ISCC) { throw 'Inno Setup 6 없음 — winget install JRSoftware.InnoSetup' }

& $ISCC "/DAppVersion=$Version" "$root\installer\display-align.iss" | Write-Output
$setup = "$root\build\installer\DisplayAlign-Setup-$Version.exe"
if (Test-Path $setup) {
  $size = [math]::Round((Get-Item $setup).Length / 1MB, 1)
  Write-Output "OK: $setup (${size} MB)"
} else {
  throw '인스톨러 생성 실패'
}
