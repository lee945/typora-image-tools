#Requires -Version 5.1
<#
.SYNOPSIS
    Uninstall Typora Image Tools from a Typora installation.

.DESCRIPTION
    Removes the CSS/JS injection lines from <Typora>\resources\window.html.
    By default the plugin files and backups are kept so the change is easy to
    undo. Use -RemoveFiles to delete the extension folder as well.

.PARAMETER TyporaPath
    Typora installation directory. Auto-detected when omitted.

.PARAMETER Force
    Continue even if Typora is currently running.

.PARAMETER RemoveFiles
    Also delete <Typora>\resources\extend\typora-image-tools (including backups).

.PARAMETER RestoreBackup
    Restore the pristine window.html backup instead of removing only the
    injected lines. This overwrites any later edits to window.html.

.EXAMPLE
    .\uninstall.ps1

.EXAMPLE
    .\uninstall.ps1 -RemoveFiles
#>
[CmdletBinding()]
param(
    [string]$TyporaPath,
    [switch]$Force,
    [switch]$RemoveFiles,
    [switch]$RestoreBackup
)

$ErrorActionPreference = 'Stop'

$common = Join-Path $PSScriptRoot '_common.ps1'
if (-not (Test-Path -LiteralPath $common)) {
    throw "缺少 _common.ps1，请从 Release 压缩包或仓库的 scripts 目录运行本脚本。"
}
. $common

try {
    $version = Get-PluginVersion
    Write-Step "Typora Image Tools v$version 卸载程序"

    Assert-TyporaNotRunning -Force:$Force

    $typora = Resolve-TyporaPath -Explicit $TyporaPath
    $resources = Join-Path $typora 'resources'
    $windowHtml = Join-Path $resources 'window.html'
    $extensionDir = Join-Path $resources "extend\$script:PluginId"

    if (-not (Test-Path -LiteralPath $windowHtml)) {
        throw "找不到 window.html：$windowHtml"
    }
    Write-Ok "Typora 目录：$typora"
    Assert-Writable -Directory $resources

    if ($RestoreBackup) {
        $pristine = Join-Path $extensionDir 'backups\window.html.pristine.bak'
        if (-not (Test-Path -LiteralPath $pristine)) {
            throw "找不到原始备份：$pristine`n可以去掉 -RestoreBackup，只移除插件注入行。"
        }
        Copy-Item -LiteralPath $pristine -Destination $windowHtml -Force
        Write-Ok "已恢复原始 window.html（$pristine）"
    } else {
        $content = [System.IO.File]::ReadAllText($windowHtml, $script:Utf8NoBom)
        $cleaned = Remove-PluginInjection -Content $content

        if ($cleaned -eq $content) {
            Write-Warn '没有在 window.html 中发现插件注入行（可能已卸载）。'
        } else {
            [System.IO.File]::WriteAllText($windowHtml, $cleaned, $script:Utf8NoBom)
            $remaining = ([regex]::Matches($cleaned, 'extend/typora-image-tools/image-tools\.(css|js)')).Count
            if ($remaining -ne 0) {
                throw '卸载校验失败：window.html 中仍有插件引用，请手动检查。'
            }
            Write-Ok '已移除 window.html 中的 CSS/JS 引用'
        }
    }

    if ($RemoveFiles) {
        if (Test-Path -LiteralPath $extensionDir) {
            Remove-Item -LiteralPath $extensionDir -Recurse -Force
            Write-Ok "已删除插件目录：$extensionDir"
        }
    } else {
        Write-Warn "插件文件与备份保留在：$extensionDir（如需彻底删除，请加 -RemoveFiles）"
    }

    Write-Host ''
    Write-Host '卸载完成。请完全退出 Typora，再重新启动。' -ForegroundColor Green
    Write-Host ''
} catch {
    Write-Host ''
    Write-Host "卸载失败：$($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
