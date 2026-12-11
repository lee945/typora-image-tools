#Requires -Version 5.1
<#
.SYNOPSIS
    Build a distributable Typora Image Tools release package.

.EXAMPLE
    .\scripts\build.ps1

.EXAMPLE
    .\scripts\build.ps1 -NoZip
#>
[CmdletBinding()]
param(
    [switch]$NoZip
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$pluginJson = Join-Path $root 'plugin.json'
$packageJson = Join-Path $root 'package.json'

$version = $null
if (Test-Path -LiteralPath $pluginJson) {
    $version = (Get-Content -LiteralPath $pluginJson -Raw -Encoding UTF8 | ConvertFrom-Json).version
}
if (-not $version -and (Test-Path -LiteralPath $packageJson)) {
    $version = (Get-Content -LiteralPath $packageJson -Raw -Encoding UTF8 | ConvertFrom-Json).version
}
if (-not $version) {
    throw '无法从 plugin.json / package.json 读取版本号。'
}
$version = [string]$version

Write-Host "==> Building Typora Image Tools v$version" -ForegroundColor Cyan

$dist = Join-Path $root 'dist'
$stage = Join-Path $dist "typora-image-tools-v$version"
if (Test-Path -LiteralPath $stage) {
    Remove-Item -LiteralPath $stage -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $stage | Out-Null

# Runtime files at the package root (install.ps1 looks here first)
Copy-Item -LiteralPath (Join-Path $root 'src\image-tools.js') -Destination $stage -Force
Copy-Item -LiteralPath (Join-Path $root 'src\image-tools.css') -Destination $stage -Force

# Installer / uninstaller
Copy-Item -LiteralPath (Join-Path $root 'scripts\_common.ps1') -Destination $stage -Force
Copy-Item -LiteralPath (Join-Path $root 'scripts\install.ps1') -Destination $stage -Force
Copy-Item -LiteralPath (Join-Path $root 'scripts\uninstall.ps1') -Destination $stage -Force

# Metadata and docs
foreach ($file in @('plugin.json', 'package.json', 'README.md', 'CHANGELOG.md', 'LICENSE')) {
    $path = Join-Path $root $file
    if (Test-Path -LiteralPath $path) {
        Copy-Item -LiteralPath $path -Destination $stage -Force
    }
}

# Test document + assets (handy for verifying the install)
if (Test-Path -LiteralPath (Join-Path $root 'test')) {
    Copy-Item -LiteralPath (Join-Path $root 'test') -Destination $stage -Recurse -Force
}
if (Test-Path -LiteralPath (Join-Path $root 'docs\preview-viewer.png')) {
    New-Item -ItemType Directory -Force -Path (Join-Path $stage 'docs') | Out-Null
    Copy-Item -LiteralPath (Join-Path $root 'docs\preview-viewer.png') -Destination (Join-Path $stage 'docs') -Force
}

# Double-click wrappers for non-PowerShell users
$installCmd = @'
@echo off
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
echo.
pause
'@
$uninstallCmd = @'
@echo off
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0uninstall.ps1" %*
echo.
pause
'@
[System.IO.File]::WriteAllText((Join-Path $stage 'install.cmd'), $installCmd.Replace("`n", "`r`n"), [System.Text.Encoding]::Default)
[System.IO.File]::WriteAllText((Join-Path $stage 'uninstall.cmd'), $uninstallCmd.Replace("`n", "`r`n"), [System.Text.Encoding]::Default)

# Basic JS syntax check when Node.js is available
$node = Get-Command node -ErrorAction SilentlyContinue
if ($node) {
    & $node.Source --check (Join-Path $root 'src\image-tools.js')
    if ($LASTEXITCODE -ne 0) {
        throw 'image-tools.js 语法检查失败。'
    }
    Write-Host '  [OK] JavaScript syntax' -ForegroundColor Green
}

if ($NoZip) {
    Write-Host "==> Stage ready: $stage" -ForegroundColor Green
    exit 0
}

$zip = Join-Path $dist "typora-image-tools-v$version.zip"
if (Test-Path -LiteralPath $zip) {
    Remove-Item -LiteralPath $zip -Force
}

# 用 .NET ZipFile 而不是 Compress-Archive，保证压缩包内路径使用 "/"，
# 这样在 macOS / Linux 上解压也能得到正确的 test/assets 等目录结构。
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [System.IO.Compression.ZipFile]::Open($zip, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    Get-ChildItem -LiteralPath $stage -Recurse -File | ForEach-Object {
        $relative = $_.FullName.Substring($stage.Length + 1).Replace('\', '/')
        [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $archive,
            $_.FullName,
            $relative,
            [System.IO.Compression.CompressionLevel]::Optimal
        ) | Out-Null
    }
} finally {
    $archive.Dispose()
}

$hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
[System.IO.File]::WriteAllText(
    "$zip.sha256",
    "$hash  typora-image-tools-v$version.zip`r`n",
    (New-Object System.Text.UTF8Encoding($false))
)

Write-Host ''
Write-Host "==> Built: $zip" -ForegroundColor Green
Write-Host "    SHA256: $hash" -ForegroundColor DarkGray
