# Builds signed Windows installers (EXE + MSI) using RS Installer Studio.
# Stages the build under %TEMP% to avoid workspace file-watcher locks during
# icon stamping (BeginUpdateResourceW) and Authenticode signing.
# Usage:
#   powershell -ExecutionPolicy Bypass -File tool\make_installer.ps1 [-Version x.y.z] [-ExeOnly]
# Version defaults to pubspec.yaml's version (+build suffix stripped).
param(
  [string]$Version,
  [switch]$ExeOnly
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot

# 버전: pubspec.yaml 우선 (+build 접미사 제거 — MSI 세 부분 버전 호환).
if (-not $Version) {
  $pubspec = Get-Content "$root\pubspec.yaml" -Raw -Encoding UTF8
  if ($pubspec -match '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)') {
    $Version = $Matches[1]
  } else {
    throw 'pubspec.yaml에서 x.y.z 버전을 찾지 못했습니다.'
  }
}

$releaseDir = "$root\build\windows\x64\runner\Release"
if (-not (Test-Path "$releaseDir\display_alignment.exe")) {
  throw 'release build 없음 — 먼저 flutter build windows --release'
}

$rsiCandidates = @()
if ($env:RSI_EXE) { $rsiCandidates += $env:RSI_EXE }
$rsiCmd = Get-Command rsi.exe -ErrorAction SilentlyContinue
if ($rsiCmd) { $rsiCandidates += $rsiCmd.Source }
$rsiCandidates += @(
  "$env:LOCALAPPDATA\Programs\RS Installer Studio\rsi.exe",
  "$env:ProgramFiles\RS Installer Studio\rsi.exe"
)
$RSI = $rsiCandidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $RSI) {
  throw 'RS Installer (rsi.exe) 없음 — RS Installer Studio를 설치하거나 RSI_EXE 환경 변수를 지정하세요.'
}

$projectDir = "$root\installer"
$outDir = "$root\build\installer"
$stageDir = Join-Path $env:TEMP "rsi-stage-display-align"
$hadKey = Test-Path "$projectDir\.rs-installer"

try {
  # 스테이징 디렉터리 준비 (워크스페이스 파일 감시기 간섭 회피).
  if (Test-Path $stageDir) {
    Remove-Item -Path $stageDir -Recurse -Force
  }
  New-Item -ItemType Directory -Path "$stageDir\payload" -Force | Out-Null

  Copy-Item -Path "$projectDir\installer.json" -Destination "$stageDir\installer.json" -Force
  Copy-Item -Path "$projectDir\hooks.js" -Destination "$stageDir\hooks.js" -Force
  if (Test-Path "$projectDir\assets") {
    Copy-Item -Path "$projectDir\assets" -Destination "$stageDir\assets" -Recurse -Force
  }
  if ($hadKey) {
    Copy-Item -Path "$projectDir\.rs-installer" -Destination "$stageDir\.rs-installer" -Recurse -Force
  }
  Copy-Item -Path "$releaseDir\*" -Destination "$stageDir\payload" -Recurse -Force

  # 버전 동기화 (스테이징에서 set 실행 후 검증·원본 반영 — 원본 폴더에 payload가 없어도 동작).
  $curVer = (& $RSI --json get $projectDir /app/version) | ConvertFrom-Json
  ('"' + $Version + '"') | & $RSI set $stageDir /app/version - | Out-Null
  if ($LASTEXITCODE -ne 0) { throw '스테이징 installer.json 버전 갱신 실패' }
  if ($curVer -ne $Version) {
    Copy-Item -Path "$stageDir\installer.json" -Destination "$projectDir\installer.json" -Force
  }

  # 프로젝트 검증.
  & $RSI validate $stageDir | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'RS Installer 프로젝트 검증 실패' }

  # 빌드 및 서명 (일시적 파일 잠금 os error 32/110 재시도 포함).
  $buildArgs = @('--json', 'build', $stageDir)
  if (-not $ExeOnly) { $buildArgs += '--both' }

  $buildRaw = $null
  $maxAttempts = 3
  for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
    if (Test-Path "$stageDir\dist") {
      Remove-Item -Path "$stageDir\dist\*" -Recurse -Force -ErrorAction SilentlyContinue
    }
    $buildRaw = & $RSI @buildArgs
    if ($LASTEXITCODE -eq 0) { break }
    $msg = "$buildRaw"
    if ($attempt -lt $maxAttempts -and ($msg -match 'os error 32|os error 110')) {
      Write-Warning "RS Installer 일시적 파일 잠금 감지 (재시도 $attempt/$maxAttempts)..."
      Start-Sleep -Milliseconds 1500
      continue
    }
    throw "RS Installer 빌드 실패: $msg"
  }

  $build = $buildRaw | ConvertFrom-Json

  # 최초 빌드에서 생성된 서명 키를 프로젝트 로컬(.rs-installer)로 보존.
  if (-not $hadKey -and (Test-Path "$stageDir\.rs-installer")) {
    Copy-Item -Path "$stageDir\.rs-installer" -Destination "$projectDir\.rs-installer" -Recurse -Force
  }

  $requireTrusted = -not [string]::IsNullOrWhiteSpace($env:RSI_SIGN_THUMBPRINT)
  $items = if ($ExeOnly) {
    @(@{ Result = $build; Dest = "$outDir\DisplayAlign-Setup-$Version.exe" })
  } else {
    @(
      @{ Result = $build.exe; Dest = "$outDir\DisplayAlign-Setup-$Version.exe" },
      @{ Result = $build.msi; Dest = "$outDir\DisplayAlign-$Version-user.msi" }
    )
  }

  New-Item -ItemType Directory -Path $outDir -Force | Out-Null

  foreach ($item in $items) {
    $src = $item.Result.output
    $pin = $item.Result.signature.certificate_sha256
    $verifyArgs = @('verify', $src, '--certificate-sha256', $pin)
    if ($requireTrusted) { $verifyArgs += '--require-trusted' }
    & $RSI @verifyArgs | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "서명 검증 실패: $src" }

    Copy-Item -Path $src -Destination $item.Dest -Force
    $size = [math]::Round((Get-Item $item.Dest).Length / 1MB, 1)
    Write-Output "OK: $($item.Dest) (${size} MB, cert=$pin)"
  }
} finally {
  if (Test-Path $stageDir) {
    Remove-Item -Path $stageDir -Recurse -Force -ErrorAction SilentlyContinue
  }
}

# 리포지터리 내 중복 빌드 산출물(payload/dist) 정리.
foreach ($stale in @("$projectDir\payload", "$projectDir\dist")) {
  if (Test-Path $stale) {
    Remove-Item -Path $stale -Recurse -Force -ErrorAction SilentlyContinue
  }
}
