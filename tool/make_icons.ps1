# Draws the Rig Monitor icon ("Coolant": black tile, an open 270° dial whose
# ice arc stops a little past half) and writes Android launcher mipmaps,
# adaptive-icon layers and the Windows .ico. Matches MarkPainter in
# lib/shared/brand.dart.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$root = Split-Path $PSScriptRoot -Parent
$tileTop = [System.Drawing.Color]::FromArgb(255, 20, 23, 28)
$tileBottom = [System.Drawing.Color]::FromArgb(255, 0, 0, 0)
$track = [System.Drawing.Color]::FromArgb(255, 42, 48, 56)
$accent = [System.Drawing.Color]::FromArgb(255, 142, 210, 255)

function New-Glyph([int]$size, [double]$scale, [bool]$tile) {
    $bmp = New-Object System.Drawing.Bitmap $size, $size
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.PixelOffsetMode = 'HighQuality'
    $g.Clear([System.Drawing.Color]::Transparent)
    if ($tile) {
        $r = $size * 0.22
        $path = New-Object System.Drawing.Drawing2D.GraphicsPath
        $d = $r * 2
        $path.AddArc(0, 0, $d, $d, 180, 90)
        $path.AddArc($size - $d, 0, $d, $d, 270, 90)
        $path.AddArc($size - $d, $size - $d, $d, $d, 0, 90)
        $path.AddArc(0, $size - $d, $d, $d, 90, 90)
        $path.CloseFigure()
        $brush = New-Object System.Drawing.Drawing2D.LinearGradientBrush (New-Object System.Drawing.PointF 0, 0), (New-Object System.Drawing.PointF 0, $size), $tileTop, $tileBottom
        $g.FillPath($brush, $path)
        # Hairline rim so the tile reads on black wallpapers.
        $rim = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(40, 255, 255, 255)), ([single][Math]::Max(1, $size / 256))
        $g.DrawPath($rim, $path)
    }
    $c = $size / 2.0
    $radius = $size * 0.27 * $scale
    $stroke = $size * 0.075 * $scale
    # The open gap at the bottom makes a centred dial look high; drop it a touch.
    $cy = $c + $radius * 0.14
    $rect = New-Object System.Drawing.RectangleF ([single]($c - $radius)), ([single]($cy - $radius)), ([single]($radius * 2)), ([single]($radius * 2))
    $pen = New-Object System.Drawing.Pen $track, ([single]$stroke)
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
    $g.DrawArc($pen, $rect, 135, 270)
    $pen.Color = $accent
    $g.DrawArc($pen, $rect, 135, [single](270 * 0.62))
    $g.Dispose()
    return $bmp
}

$res = Join-Path $root 'android\app\src\main\res'
$legacy = @{ 'mdpi' = 48; 'hdpi' = 72; 'xhdpi' = 96; 'xxhdpi' = 144; 'xxxhdpi' = 192 }
foreach ($k in $legacy.Keys) {
    $dir = Join-Path $res "mipmap-$k"
    New-Item -ItemType Directory -Force $dir | Out-Null
    $b = New-Glyph $legacy[$k] 1.0 $true
    $b.Save((Join-Path $dir 'ic_launcher.png'), [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
    # Adaptive foreground: 108dp canvas, glyph kept inside the 66dp safe zone.
    $fg = New-Glyph ([int]($legacy[$k] * 2.25)) 0.62 $false
    $fg.Save((Join-Path $dir 'ic_launcher_foreground.png'), [System.Drawing.Imaging.ImageFormat]::Png); $fg.Dispose()
}
$any = Join-Path $res 'mipmap-anydpi-v26'
New-Item -ItemType Directory -Force $any | Out-Null
$xml = @'
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
    <monochrome android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
'@
[IO.File]::WriteAllText((Join-Path $any 'ic_launcher.xml'), $xml, (New-Object Text.UTF8Encoding $false))
$values = Join-Path $res 'values'
New-Item -ItemType Directory -Force $values | Out-Null
$colors = @'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#000000</color>
</resources>
'@
[IO.File]::WriteAllText((Join-Path $values 'ic_launcher_background.xml'), $colors, (New-Object Text.UTF8Encoding $false))

# Windows .ico with PNG-compressed entries.
$sizes = 16, 24, 32, 48, 64, 128, 256
$pngs = foreach ($s in $sizes) {
    $b = New-Glyph $s 1.0 $true
    $ms = New-Object IO.MemoryStream
    $b.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
    , $ms.ToArray()
}
$ico = New-Object IO.MemoryStream
$w = New-Object IO.BinaryWriter $ico
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $dim = if ($s -ge 256) { 0 } else { $s }
    $w.Write([byte]$dim); $w.Write([byte]$dim); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]$pngs[$i].Length); $w.Write([uint32]$offset)
    $offset += $pngs[$i].Length
}
foreach ($p in $pngs) { $w.Write($p) }
$w.Flush()
[IO.File]::WriteAllBytes((Join-Path $root 'windows\runner\resources\app_icon.ico'), $ico.ToArray())
$big = New-Glyph 512 1.0 $true
$big.Save((Join-Path $root 'docs\icon-512.png'), [System.Drawing.Imaging.ImageFormat]::Png); $big.Dispose()
'icons written'
