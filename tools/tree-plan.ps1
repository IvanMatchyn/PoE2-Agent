# Planned passive tree change -> SVG picture (PNG and PoB code on request), in one call. Run from the project root.
# Usage: .\tools\tree-plan.ps1 -Build builds\X.xml -Add "id,id,Name" -Remove "id,Name" [-Attr str|dex|int] [-Png] [-PobCode]
# Writes classTreeUpdates\<build>-<yyyy-MM-dd-HHmm>.svg: new nodes in green circles, removed nodes in red
# circles, kept nodes gold. Only on request:
#   -Png      also a PNG of the picture (headless Edge/Chrome)
#   -PobCode  also .xml (the build with two trees, "Current" and "Planned") and .code.txt (its PoB import
#             code; in PoB's Tree tab tick "Compare" and pick "Current" to see the change)
param(
    [Parameter(Mandatory = $true)][string]$Build,
    [string]$Add = "",
    [string]$Remove = "",
    [string]$Attr = "str",
    [string]$Label = "",
    [switch]$Png,
    [switch]$PobCode
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$buildFull = (Resolve-Path $Build).Path
$name = [IO.Path]::GetFileNameWithoutExtension($buildFull)
$dir = Join-Path $root "classTreeUpdates"
New-Item -ItemType Directory -Force $dir | Out-Null
$base = Join-Path $dir ("{0}-{1}" -f $name, (Get-Date -Format "yyyy-MM-dd-HHmm"))

$luaArgs = @("../../tools/pob_tree_plan.lua", $buildFull, "out=$base", "attr=$Attr")
if ($Add) { $luaArgs += "add=$Add" }
if ($Remove) { $luaArgs += "remove=$Remove" }
if ($Label) { $luaArgs += "label=$Label" }
if ($PobCode) { $luaArgs += "xml=1" }
Push-Location (Join-Path $root "pob\src")
try {
    $out = & "..\runtime\luajit.exe" @luaArgs 2>$null
} finally { Pop-Location }
# Drop PoB's load noise; keep the report.
$out | Where-Object { $_ -match '^(Main skill|Added|Removed|Change|WARNING|Wrote)' }
if (-not (Test-Path "$base.svg")) { Write-Output "ERROR: no picture written"; exit 1 }

if ($Png) {
    $browser = @(
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe"
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($browser) {
        $svgText = [IO.File]::ReadAllText("$base.svg")
        $w = [int]([regex]::Match($svgText, 'width="(\d+)"').Groups[1].Value)
        $h = [int]([regex]::Match($svgText, 'height="(\d+)"').Groups[1].Value)
        # Keep the PNG a sensible size: the SVG stays full detail.
        $scale = [Math]::Min(1.0, 2400.0 / [Math]::Max($w, $h))
        $pw = [int]($w * $scale); $ph = [int]($h * $scale)
        $html = "$base.view.html"
        $uri = ([Uri]"$base.svg").AbsoluteUri
        [IO.File]::WriteAllText($html, "<html><body style='margin:0;background:#0d0f14'><img src='$uri' width='$pw' height='$ph'></body></html>")
        $profileDir = Join-Path $env:TEMP "tree-plan-browser"
        $p = Start-Process -FilePath $browser -Wait -PassThru -WindowStyle Hidden -ArgumentList @(
            "--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-first-run",
            "--user-data-dir=`"$profileDir`"", "--window-size=$pw,$ph",
            "--screenshot=`"$base.png`"", "`"$(([Uri]$html).AbsoluteUri)`"")
        Remove-Item $html -ErrorAction SilentlyContinue
        if (Test-Path "$base.png") { Write-Output "Wrote $base.png" }
        else { Write-Output "NOTE: PNG not made (browser exit $($p.ExitCode)); open the .svg in a browser instead" }
    } else {
        Write-Output "NOTE: no Edge/Chrome found for the PNG; open the .svg in a browser instead"
    }
}

if ($PobCode -and (Test-Path "$base.xml")) {
    & (Join-Path $PSScriptRoot "pob-encode.ps1") -Xml "$base.xml" -Out "$base.code.txt"
}
