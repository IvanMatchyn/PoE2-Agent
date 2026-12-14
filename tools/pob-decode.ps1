# Decode a PoB export code (base64url + zlib) into build XML.
# Headless PoB cannot do this itself (Inflate is a stub there).
# Usage: .\tools\pob-decode.ps1 -Code "<code>" -Out builds\mybuild.xml
#    or: .\tools\pob-decode.ps1 -CodeFile code.txt -Out builds\mybuild.xml
param(
    [string]$Code,
    [string]$CodeFile,
    [Parameter(Mandatory = $true)][string]$Out
)
if ($CodeFile) { $Code = Get-Content -Raw $CodeFile }
$Code = $Code.Trim().Replace('-', '+').Replace('_', '/')
switch ($Code.Length % 4) { 2 { $Code += '==' } 3 { $Code += '=' } }
$bytes = [Convert]::FromBase64String($Code)
# Skip the 2-byte zlib header; DeflateStream reads raw deflate data.
$ms = New-Object IO.MemoryStream(, $bytes)
$ms.Position = 2
$ds = New-Object IO.Compression.DeflateStream($ms, [IO.Compression.CompressionMode]::Decompress)
$sr = New-Object IO.StreamReader($ds, [Text.Encoding]::UTF8)
$xml = $sr.ReadToEnd()
$sr.Close()
$dir = Split-Path -Parent $Out
if ($dir) { New-Item -ItemType Directory -Force $dir | Out-Null }
$full = if ([IO.Path]::IsPathRooted($Out)) { $Out } else { Join-Path (Get-Location).Path $Out }
[IO.File]::WriteAllText($full, $xml, (New-Object Text.UTF8Encoding($false)))
Write-Output "Wrote $Out ($($xml.Length) chars)"
