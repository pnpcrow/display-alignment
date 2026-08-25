



param(
  [string]$OutRunner = "$PSScriptRoot\..\windows\runner\resources\app_icon.ico",
  [string]$OutAsset = "$PSScriptRoot\..\assets\app_icon.ico"
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function New-IconBitmap([int]$s) {
  $bmp = New-Object System.Drawing.Bitmap($s, $s)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'
  $g.PixelOffsetMode = 'HighQuality'

  function Rounded([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = 2 * $r
    $p.AddArc($x, $y, $d, $d, 180, 90)
    $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
  }


  $bg = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 0x0A, 0x5F, 0xA8))
  $g.FillPath($bg, (Rounded 0 0 $s $s ($s * 0.19)))


  $guide = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 0xBF, 0xE9, 0xFF), [Math]::Max(1.0, $s * 0.036))
  $guide.DashStyle = 'Dash'

  $gx = $s * 0.545
  $g.DrawLine($guide, $gx, ($s * 0.10), $gx, ($s * 0.90))

  $gy = $s * 0.175
  $g.DrawLine($guide, ($s * 0.08), $gy, ($s * 0.92), $gy)


  $white = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 0xF2, 0xF9, 0xFF))

  $ax = $s * 0.13; $aw = $s * 0.415; $ah = $s * 0.44; $ar = $s * 0.055
  $g.FillPath($white, (Rounded $ax $gy $aw $ah $ar))

  $bx = $gx; $by = $s * 0.30; $bw2 = $s * 0.33; $bh = $s * 0.315; $br = $s * 0.045
  $g.FillPath($white, (Rounded $bx $by $bw2 $bh $br))

  $g.Dispose()
  return $bmp
}

function Get-BgraBytes([System.Drawing.Bitmap]$bmp) {
  $s = $bmp.Width
  $bytes = New-Object byte[] ($s * $s * 4)
  $i = 0
  for ($y = $s - 1; $y -ge 0; $y--) {
    for ($x = 0; $x -lt $s; $x++) {
      $c = $bmp.GetPixel($x, $y)
      $bytes[$i++] = $c.B; $bytes[$i++] = $c.G; $bytes[$i++] = $c.R; $bytes[$i++] = $c.A
    }
  }
  return ,$bytes
}


$sizes = @(16, 32, 48, 256)
$bitmaps = @{}
foreach ($sz in $sizes) { $bitmaps[$sz] = New-IconBitmap $sz }


$ms = New-Object System.IO.MemoryStream
$bitmaps[256].Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
$png256 = $ms.ToArray()

$bmpEntries = @{}
foreach ($sz in @(16, 32, 48)) {
  $bgra = Get-BgraBytes $bitmaps[$sz]
  $maskRow = [Math]::Ceiling($sz / 8.0)
  # PowerShell division yields double; keep the row stride an int multiple of 4.
  $maskStride = [int][Math]::Floor(([int]$maskRow + 3) / 4) * 4
  $mask = New-Object byte[] ($maskStride * $sz)
  $header = New-Object byte[] 40
  [BitConverter]::GetBytes([int]40).CopyTo($header, 0)
  [BitConverter]::GetBytes([int]$sz).CopyTo($header, 4)
  [BitConverter]::GetBytes([int](2 * $sz)).CopyTo($header, 8)
  [BitConverter]::GetBytes([int16]1).CopyTo($header, 12)
  [BitConverter]::GetBytes([int16]32).CopyTo($header, 14)
  [BitConverter]::GetBytes([int]($sz * $sz * 4)).CopyTo($header, 20)
  # Array concatenation returns object[]; force byte[] so BinaryWriter.Write(byte[]) binds.
  $bmpEntries[$sz] = [byte[]]($header + $bgra + $mask)
}

$entries = @(
  @{ size = 16;  data = $bmpEntries[16] },
  @{ size = 32;  data = $bmpEntries[32] },
  @{ size = 48;  data = $bmpEntries[48] },
  @{ size = 256; data = $png256 }
)

$out = New-Object System.IO.MemoryStream
$bw = New-Object System.IO.BinaryWriter($out)
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$entries.Count)
$offset = 6 + 16 * $entries.Count
foreach ($e in $entries) {
  $dim = if ($e.size -ge 256) { 0 } else { $e.size }
  $bw.Write([byte]$dim); $bw.Write([byte]$dim)
  $bw.Write([byte]0); $bw.Write([byte]0)
  $bw.Write([uint16]1); $bw.Write([uint16]32)
  $bw.Write([uint32]$e.data.Length); $bw.Write([uint32]$offset)
  $offset += $e.data.Length
}
foreach ($e in $entries) { $bw.Write([byte[]]$e.data) }
$bw.Flush()

$OutRunner = [IO.Path]::GetFullPath($OutRunner)
$OutAsset = [IO.Path]::GetFullPath($OutAsset)
[IO.File]::WriteAllBytes($OutRunner, $out.ToArray())
[IO.File]::WriteAllBytes($OutAsset, $out.ToArray())
Write-Output ("icons written: {0} ({1} bytes)" -f $OutRunner, $out.Length)
