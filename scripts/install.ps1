#Requires -Version 5.1
<#
.SYNOPSIS
    Install Typora Image Tools into a Typora installation.

.DESCRIPTION
    Copies image-tools.js / image-tools.css into
    <Typora>\resources\extend\typora-image-tools and injects one CSS link and
    one script tag into <Typora>\resources\window.html.

.PARAMETER TyporaPath
    Typora installation directory. Auto-detected when omitted.

.PARAMETER Force
    Continue even if Typora is currently running (changes apply on next start).

.PARAMETER SkipBackup
    Do not create a backup of window.html.

.EXAMPLE
    .\install.ps1

.EXAMPLE
    .\install.ps1 -TyporaPath "D:\Program Files\Typora"
#>
[CmdletBinding()]
param(
    [string]$TyporaPath,
    [switch]$Force,
    [switch]$SkipBackup
)

$ErrorActionPreference = 'Stop'

$common = Join-Path $PSScriptRoot '_common.ps1'
if (-not (Test-Path -LiteralPath $common)) {
    throw "缺少 _common.ps1，请从 Release 压缩包或仓库的 scripts 目录运行本脚本。"
}
. $common

try {
    $version = Get-PluginVersion
    Write-Step "Typora Image Tools v$version 安装程序"

    Assert-TyporaNotRunning -Force:$Force

    $typora = Resolve-TyporaPath -Explicit $TyporaPath
    $resources = Join-Path $typora 'resources'
    $windowHtml = Join-Path $resources 'window.html'
    if (-not (Test-Path -LiteralPath $windowHtml)) {
        throw "找不到 window.html：$windowHtml"
    }

    Write-Ok "Typora 目录：$typora"
    Assert-Writable -Directory $resources

    $source = Resolve-PluginSource
    $extensionDir = Join-Path $resources "extend\$script:PluginId"
    New-Item -ItemType Directory -Force -Path $extensionDir | Out-Null

    Write-Step '复制插件文件'
    Copy-Item -LiteralPath $source.Js -Destination (Join-Path $extensionDir 'image-tools.js') -Force
    Copy-Item -LiteralPath $source.Css -Destination (Join-Path $extensionDir 'image-tools.css') -Force
    Write-Ok "image-tools.js / image-tools.css -> $extensionDir"

    Backup-WindowHtml -WindowHtml $windowHtml -ExtensionDir $extensionDir -SkipBackup:$SkipBackup

    Write-Step '修改 window.html'
    $content = [System.IO.File]::ReadAllText($windowHtml, $script:Utf8NoBom)
    $patched = Add-PluginInjection -Content $content
    if (-not (Test-PluginInjection -Content $patched)) {
        throw '补丁校验失败：window.html 中未找到唯一的 CSS/JS 引用，已中止写入。'
    }
    [System.IO.File]::WriteAllText($windowHtml, $patched, $script:Utf8NoBom)
    Write-Ok '已写入 CSS 和 JS 引用（幂等，可重复安装）'

    $info = @(
        "Typora Image Tools v$version",
        "Installed: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
        "Typora: $typora",
        "Files: image-tools.js, image-tools.css",
        "Uninstall: run uninstall.ps1 from the release package / repository.",
        "Backups: $extensionDir\backups"
    ) -join "`r`n"
    [System.IO.File]::WriteAllText((Join-Path $extensionDir 'install-info.txt'), $info + "`r`n", $script:Utf8NoBom)

    Write-Host ''
    Write-Host "安装完成（v$version）。" -ForegroundColor Green
    Write-Host '请完全退出 Typora，再重新启动；双击图片和 Ctrl+C 复制原图即可生效。' -ForegroundColor Green
    Write-Host ''
} catch {
    Write-Host ''
    Write-Host "安装失败：$($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
