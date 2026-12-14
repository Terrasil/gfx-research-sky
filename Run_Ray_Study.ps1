param(
    [ValidateSet('smoke','quick','full','gallery')][string]$Profile = 'full',
    [string]$Exe = '.\cmake-build-release\gfx-research-sky.exe',
    [int]$GalleryWidth = 3840,
    [string]$Python = 'python'
)
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    if (!(Test-Path -LiteralPath $Exe -PathType Leaf)) {
        if ($Exe -eq '.\cmake-build-release\gfx-research-sky.exe' -and (Test-Path '.\out\build\gfx-research-sky.exe')) { $Exe = '.\out\build\gfx-research-sky.exe' }
        else { throw "Executable not found: $Exe. Build Release first." }
    }
    $Exe = (Resolve-Path -LiteralPath $Exe).Path
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $out = Join-Path $PSScriptRoot "results\ray-$Profile-$stamp"
    New-Item -ItemType Directory -Path $out -Force | Out-Null
    if ($Profile -eq 'gallery') {
        & $Exe --lgarr-gallery "--gallery-width=$GalleryWidth" "--gallery-out=$out"
        if ($LASTEXITCODE -ne 0) { throw "Gallery failed ($LASTEXITCODE)" }
        $runs = @(Get-ChildItem -LiteralPath $out -Directory)
        if ($runs.Count -ne 1) { throw 'Expected one gallery output folder.' }
        $run = $runs[0].FullName
        if (@(Get-ChildItem -LiteralPath $run -Filter '*.png').Count -ne 16) { throw 'Incomplete gallery.' }
        if (!(Test-Path (Join-Path $run 'lgarr_differences.csv'))) { throw 'Missing gallery differences.' }
        if (@(Import-Csv (Join-Path $run 'lgarr_differences.csv')).Count -ne 28) { throw 'Incomplete gallery comparisons.' }
    } else {
        $mode = @{ smoke='--publication-smoke'; quick='--publication-quick'; full='--publication-suite' }[$Profile]
        & $Exe $mode --publication-family=lgarr "--publication-output=$out"
        if ($LASTEXITCODE -ne 0) { throw "Benchmark failed ($LASTEXITCODE)" }
        & $Python (Join-Path $PSScriptRoot 'tools\analyze_lgarr.py') $out
        if ($LASTEXITCODE -ne 0) { throw 'Benchmark validation failed.' }
    }
    $zip = "$out.zip"
    Compress-Archive -Path (Join-Path $out '*') -DestinationPath $zip -CompressionLevel Optimal
    Write-Host "Validated results: $zip"
} finally { Pop-Location }
