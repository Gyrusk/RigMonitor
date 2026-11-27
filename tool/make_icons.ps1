# Draws the Rig Monitor icon (carbon tile, volt gauge arc, red limit notch)
# and writes Android launcher mipmaps, adaptive-icon layers and the Windows .ico.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$root = Split-Path $PSScriptRoot -Parent
$carbon = [System.Drawing.Color]::FromArgb(255, 10, 11, 13)
$track = [System.Drawing.Color]::FromArgb(255, 36, 39, 46)
$volt = [System.Drawing.Color]::FromArgb(255, 212, 255, 58)
$hot = [System.Drawing.Color]::FromArgb(255, 255, 77, 61)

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
        $g.FillPath((New-Object System.Drawing.SolidBrush $carbon), $path)
    }
    $c = $size / 2.0
    $radius = $size * 0.30 * $scale
    $stroke = $size * 0.105 * $scale
    $rect = New-Object System.Drawing.RectangleF ([single]($c - $radius)), ([single]($c - $radius)), ([single]($radius * 2)), ([single]($radius * 2))
    $pen = New-Object System.Drawing.Pen $track, ([single]$stroke)
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
    $g.DrawArc($pen, $rect, 135, 270)
    $pen.Color = $volt
    $g.DrawArc($pen, $rect, 135, 190)
    # Limit notch near the end of the dial.
    $a = (135 + 232) * [Math]::PI / 180
    $notch = New-Object System.Drawing.Pen $hot, ([single]($stroke * 0.32))
    $notch.StartCap = 'Round'; $notch.EndCap = 'Round'
    $in = $radius - $stroke * 0.85; $out = $radius + $stroke * 0.85
    $g.DrawLine($notch, [single]($c + [Math]::Cos($a) * $in), [single]($c + [Math]::Sin($a) * $in), [single]($c + [Math]::Cos($a) * $out), [single]($c + [Math]::Sin($a) * $out))
    # Hub dot.
    $dot = $size * 0.075 * $scale
    $g.FillEllipse((New-Object System.Drawing.SolidBrush $volt), [single]($c - $dot), [single]($c - $dot), [single]($dot * 2), [single]($dot * 2))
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
    <color name="ic_launcher_background">#0A0B0D</color>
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
