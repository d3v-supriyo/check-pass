param(
    [string]$FirefoxId = "check-pass@dsupriyo.local"
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$distDir = Join-Path $root "dist"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

New-Item -ItemType Directory -Path $distDir -Force | Out-Null

$baseManifestPath = Join-Path $root "manifest.json"
$baseManifest = Get-Content -Path $baseManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json

# Shared files included in both packages (POSIX forward-slash archive paths)
$sharedFiles = @(
    @{ Source = Join-Path $root "background.js"; Entry = "background.js" }
)
Get-ChildItem -Path (Join-Path $root "icon") -Filter "*.png" -File | Sort-Object Name | ForEach-Object {
    $sharedFiles += @{ Source = $_.FullName; Entry = "icon/$($_.Name)" }
}

function Write-ZipPackage {
    param(
        [string]$ZipPath,
        [string]$ManifestJson,
        [array]$Files
    )

    if (Test-Path $ZipPath) {
        Remove-Item -Path $ZipPath -Force
    }

    $stream = [System.IO.File]::Open($ZipPath, [System.IO.FileMode]::CreateNew)
    $zip = New-Object System.IO.Compression.ZipArchive($stream, [System.IO.Compression.ZipArchiveMode]::Create, $false)
    try {
        # Write manifest.json (UTF-8 without BOM)
        $manifestEntry = $zip.CreateEntry("manifest.json", [System.IO.Compression.CompressionLevel]::Optimal)
        $writer = New-Object System.IO.StreamWriter($manifestEntry.Open(), $utf8NoBom)
        try {
            $writer.Write($ManifestJson)
        } finally {
            $writer.Dispose()
        }

        # Write shared assets
        foreach ($file in $Files) {
            $entry = $zip.CreateEntry($file.Entry, [System.IO.Compression.CompressionLevel]::Optimal)
            $entryStream = $entry.Open()
            $fileStream = [System.IO.File]::OpenRead($file.Source)
            try {
                $fileStream.CopyTo($entryStream)
            } finally {
                $fileStream.Dispose()
                $entryStream.Dispose()
            }
        }
    } finally {
        $zip.Dispose()
        $stream.Dispose()
    }
}

# 1. Chrome / Edge package (uses background.service_worker)
$chromeEdgeJson = Get-Content -Path $baseManifestPath -Raw -Encoding UTF8
$chromeEdgeZip = Join-Path $distDir "check-pass-chrome-edge.zip"
Write-ZipPackage -ZipPath $chromeEdgeZip -ManifestJson $chromeEdgeJson -Files $sharedFiles

# 2. Firefox package (uses background.scripts + browser_specific_settings.gecko)
$firefoxManifest = [ordered]@{}
foreach ($prop in $baseManifest.PSObject.Properties) {
    if ($prop.Name -eq "background") {
        $firefoxManifest["background"] = [ordered]@{
            scripts = @("background.js")
        }
    } else {
        $firefoxManifest[$prop.Name] = $prop.Value
    }
}
$firefoxManifest["browser_specific_settings"] = [ordered]@{
    gecko = [ordered]@{
        id = $FirefoxId
        strict_min_version = "140.0"
        data_collection_permissions = [ordered]@{
            required = @("none")
        }
    }
}

$firefoxJson = ($firefoxManifest | ConvertTo-Json -Depth 10) + "`n"
$firefoxZip = Join-Path $distDir "check-pass-firefox.zip"
Write-ZipPackage -ZipPath $firefoxZip -ManifestJson $firefoxJson -Files $sharedFiles

Write-Output "Built:"
Write-Output "  $chromeEdgeZip"
Write-Output "  $firefoxZip"
