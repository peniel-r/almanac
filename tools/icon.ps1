# Draws assets/almanac.ico: a page of a calendar with a rising sun, the same in light and dark (AppDesign I7).
# Only needed to change the icon.
Add-Type -AssemblyName System.Drawing.Common -ErrorAction Ignore
Add-Type -AssemblyName System.Drawing
$images = foreach ($size in 16, 20, 24, 32, 48, 64, 256) {
    $bitmap = [Drawing.Bitmap]::new($size, $size)
    $g = [Drawing.Graphics]::FromImage($bitmap)
    $g.SmoothingMode = 'AntiAlias'
    $g.ScaleTransform($size / 32, $size / 32)
    $page = [Drawing.Drawing2D.GraphicsPath]::new()
    foreach ($corner in @(2, 3, 180), @(20, 3, 270), @(20, 19, 0), @(2, 19, 90)) { $page.AddArc($corner[0], $corner[1], 10, 10, $corner[2], 90) }
    $page.CloseFigure()
    $g.FillPath([Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(255, 250, 246, 238)), $page)
    $g.SetClip($page)
    $g.FillRectangle([Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(255, 31, 111, 120)), 0, 0, 32, 10)
    $g.FillEllipse([Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(255, 240, 138, 60)), 8.5, 14.5, 15, 15)
    $g.FillRectangle([Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(255, 31, 111, 120)), 0, 23, 32, 10)
    $g.ResetClip()
    $pen = [Drawing.Pen]::new([Drawing.Color]::FromArgb(255, 20, 78, 86), 2.4)
    $pen.StartCap = $pen.EndCap = 'Round'
    $g.DrawLine($pen, 10, 2, 10, 6); $g.DrawLine($pen, 22, 2, 22, 6)
    $g.Dispose()
    $stream = [IO.MemoryStream]::new()
    $bitmap.Save($stream, [Drawing.Imaging.ImageFormat]::Png)
    @{ Size = $size; Bytes = $stream.ToArray() }
}
$out = [IO.BinaryWriter]::new([IO.File]::Create("$PSScriptRoot/../assets/almanac.ico"))
$out.Write([uint16]0); $out.Write([uint16]1); $out.Write([uint16]$images.Count)
$offset = 6 + 16 * $images.Count
foreach ($image in $images) {
    $edge = [byte]($image.Size % 256)
    $out.Write($edge); $out.Write($edge); $out.Write([uint16]0); $out.Write([uint16]1); $out.Write([uint16]32)
    $out.Write([uint32]$image.Bytes.Length); $out.Write([uint32]$offset)
    $offset += $image.Bytes.Length
}
foreach ($image in $images) { $out.Write([byte[]]$image.Bytes) }
$out.Close()
