# Encode build XML into a PoB export code (zlib + base64url), the reverse of pob-decode.ps1.
# Headless PoB cannot do this itself (Deflate is a stub there).
# Usage: .\tools\pob-encode.ps1 -Xml builds\mybuild.xml [-Out code.txt]
param(
    [Parameter(Mandatory = $true)][string]$Xml,
    [string]$Out
)
$full = if ([IO.Path]::IsPathRooted($Xml)) { $Xml } else { Join-Path (Get-Location).Path $Xml }
$bytes = [IO.File]::ReadAllBytes($full)

$ms = New-Object IO.MemoryStream
$ms.WriteByte(0x78); $ms.WriteByte(0xDA)          # zlib header
$ds = New-Object IO.Compression.DeflateStream($ms, [IO.Compression.CompressionMode]::Compress, $true)
$ds.Write($bytes, 0, $bytes.Length)
$ds.Close()
# Adler-32 checksum of the uncompressed data, big-endian.
[uint32]$a = 1; [uint32]$b = 0
foreach ($byte in $bytes) { $a = ($a + $byte) % 65521; $b = ($b + $a) % 65521 }
$adler = [uint32](($b * 65536) + $a)
$ms.WriteByte(($adler -shr 24) -band 0xFF); $ms.WriteByte(($adler -shr 16) -band 0xFF)
$ms.WriteByte(($adler -shr 8) -band 0xFF); $ms.WriteByte($adler -band 0xFF)

$code = [Convert]::ToBase64String($ms.ToArray()).Replace('+', '-').Replace('/', '_')
if ($Out) {
    $outFull = if ([IO.Path]::IsPathRooted($Out)) { $Out } else { Join-Path (Get-Location).Path $Out }
    [IO.File]::WriteAllText($outFull, $code, (New-Object Text.UTF8Encoding($false)))
    Write-Output "Wrote $Out ($($code.Length) chars)"
} else {
    Write-Output $code
}
