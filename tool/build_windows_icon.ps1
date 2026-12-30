# Run on Windows to regenerate the checked-in RC resource. No build-time dependency.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
function New-VectorLayer([int]$size) {
    # Rounded tile from the original favicon, split V from _VectorMark.
    # Supersample each layer independently so the aperture stays open at 16px.
    $source = [Drawing.Bitmap]::new($size * 8, $size * 8)
    $g = [Drawing.Graphics]::FromImage($source)
    $g.SmoothingMode = 'AntiAlias'
    $g.ScaleTransform($size / 4, $size / 4)
    $path = [Drawing.Drawing2D.GraphicsPath]::new()
    $path.AddArc(0,0,15,15,180,90)
    $path.AddArc(17,0,15,15,270,90)
    $path.AddArc(17,17,15,15,0,90)
    $path.AddArc(0,17,15,15,90,90)
    $path.CloseFigure()
    $tile = [Drawing.Drawing2D.LinearGradientBrush]::new(
        [Drawing.Point]::new(0,-1), [Drawing.Point]::new(0,33),
        [Drawing.ColorTranslator]::FromHtml('#F7BC8F'), [Drawing.ColorTranslator]::FromHtml('#EF924B'))
    $ink = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#191A1A'))
    $g.FillPath($tile, $path)
    $g.FillPolygon($ink, [Drawing.PointF[]]@(
        [Drawing.PointF]::new(4.5,8), [Drawing.PointF]::new(11,8),
        [Drawing.PointF]::new(14.5,15.5), [Drawing.PointF]::new(11.5,22.5)))
    $g.FillPolygon($ink, [Drawing.PointF[]]@(
        [Drawing.PointF]::new(12,26), [Drawing.PointF]::new(21,6),
        [Drawing.PointF]::new(27.5,6), [Drawing.PointF]::new(18.5,26)))
    $ink.Dispose(); $tile.Dispose(); $path.Dispose(); $g.Dispose()

    $layer = [Drawing.Bitmap]::new($size, $size)
    $g = [Drawing.Graphics]::FromImage($layer)
    $g.InterpolationMode = 'HighQualityBicubic'
    $g.PixelOffsetMode = 'HighQuality'
    $wrap = [Drawing.Imaging.ImageAttributes]::new()
    $wrap.SetWrapMode('TileFlipXY')
    $g.DrawImage($source, [Drawing.Rectangle]::new(0,0,$size,$size),
        0,0,$source.Width,$source.Height,[Drawing.GraphicsUnit]::Pixel,$wrap)
    $wrap.Dispose(); $g.Dispose(); $source.Dispose()

    $stream = [IO.MemoryStream]::new()
    if ($size -ge 128) {
        $layer.Save($stream, [Drawing.Imaging.ImageFormat]::Png)
    } else {
        # Bottom-up BGRA followed by the DWORD-aligned monochrome AND mask.
        $out = [IO.BinaryWriter]::new($stream)
        foreach ($word in @(40, $size, (2*$size), 0x200001, 0, (4*$size*$size), 0, 0, 0, 0)) {
            $out.Write([int]$word)
        }
        $stride = [int][Math]::Ceiling($size / 32) * 4
        $mask = [byte[]]::new($stride * $size)
        for ($row=0; $row -lt $size; $row++) {
            for ($x=0; $x -lt $size; $x++) {
                $pixel = $layer.GetPixel($x, $size-1-$row)
                $out.Write($pixel.ToArgb())
                if ($pixel.A -eq 0) {
                    $mask[$row*$stride+($x -shr 3)] += 128 -shr ($x % 8)
                }
            }
        }
        $out.Write($mask)
        $out.Dispose()
    }
    $layer.Dispose()
    $bytes = $stream.ToArray()
    $stream.Dispose()
    return ,$bytes
}

$sizes = @(16,20,24,28,32,36,40,44,48,60,64,72,80,96,128,256)
$ico = [IO.MemoryStream]::new()
$writer = [IO.BinaryWriter]::new($ico)
$writer.Write([int]65536)
$writer.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
$layers = foreach ($size in $sizes) {
    $data = New-VectorLayer $size
    $writer.Write([int](257 * ($size % 256)))
    $writer.Write([uint16]1)
    $writer.Write([uint16]32)
    $writer.Write($data.Length)
    $writer.Write($offset)
    $offset += $data.Length
    ,$data
}
foreach ($data in $layers) { $writer.Write([byte[]]$data) }
$writer.Dispose()
[IO.File]::WriteAllBytes((Join-Path $PSScriptRoot '..\windows\runner\resources\app_icon.ico'), $ico.ToArray())
$ico.Dispose()
