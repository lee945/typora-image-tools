#Requires -Version 5.1
# Shared helpers for Typora Image Tools installer / uninstaller.

$script:PluginId = 'typora-image-tools'
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-Step {
    param([string]$Message)
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Write-Ok {
    param([string]$Message)
    Write-Host "  [OK] $Message" -ForegroundColor Green
}

function Write-Warn {
    param([string]$Message)
    Write-Host "  [!] $Message" -ForegroundColor Yellow
}

function Get-PluginVersion {
    $candidates = @(
        (Join-Path $PSScriptRoot 'plugin.json'),
        (Join-Path $PSScriptRoot 'package.json'),
        (Join-Path (Split-Path $PSScriptRoot -Parent) 'plugin.json'),
        (Join-Path (Split-Path $PSScriptRoot -Parent) 'package.json')
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) {
            try {
                $json = Get-Content -LiteralPath $candidate -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($json.version) { return [string]$json.version }
            } catch {
                # ignore malformed metadata
            }
        }
    }
    return 'dev'
}

function Resolve-PluginSource {
    $candidates = @(
        @{ Dir = $PSScriptRoot },
        @{ Dir = (Join-Path (Split-Path $PSScriptRoot -Parent) 'src') }
    )
    foreach ($candidate in $candidates) {
        $js = Join-Path $candidate.Dir 'image-tools.js'
        $css = Join-Path $candidate.Dir 'image-tools.css'
        if ((Test-Path -LiteralPath $js) -and (Test-Path -LiteralPath $css)) {
            return [pscustomobject]@{ Js = $js; Css = $css; Dir = $candidate.Dir }
        }
    }
    throw "找不到 image-tools.js / image-tools.css。请在仓库根目录运行 scripts\install.ps1，或使用 Release 压缩包里的 install.ps1。"
}

function Resolve-TyporaPath {
    param([string]$Explicit)

    if ($Explicit) {
        $clean = [Environment]::ExpandEnvironmentVariables($Explicit).Trim().TrimEnd('\', '/')
        if (-not (Test-Path -LiteralPath $clean -PathType Container)) {
            throw "指定的 Typora 目录不存在：$clean"
        }
        return (Resolve-Path -LiteralPath $clean).Path
    }

    $candidates = New-Object System.Collections.Generic.List[string]

    # 1. 正在运行的 Typora
    Get-Process -Name Typora -ErrorAction SilentlyContinue | ForEach-Object {
        try {
            if ($_.Path) { $candidates.Add((Split-Path -Parent $_.Path)) }
        } catch {
            # ignore access errors
        }
    }

    # 2. 卸载注册表
    $registryPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($registryPath in $registryPaths) {
        try {
            Get-ItemProperty -Path $registryPath -ErrorAction SilentlyContinue |
                Where-Object { $_.DisplayName -like '*Typora*' } |
                ForEach-Object {
                    if ($_.InstallLocation) {
                        $candidates.Add([string]$_.InstallLocation)
                    }
                    foreach ($field in @($_.DisplayIcon, $_.UninstallString)) {
                        if (-not $field) { continue }
                        $value = ([string]$field).Trim()
                        $value = ($value -split ',')[0].Trim().Trim('"')
                        if (Test-Path -LiteralPath $value -PathType Leaf) {
                            $candidates.Add((Split-Path -Parent $value))
                        }
                    }
                }
        } catch {
            # ignore registry issues
        }
    }

    # 3. 常见安装位置
    $commonPaths = @()
    if ($env:ProgramFiles) { $commonPaths += (Join-Path $env:ProgramFiles 'Typora') }
    if (${env:ProgramFiles(x86)}) { $commonPaths += (Join-Path ${env:ProgramFiles(x86)} 'Typora') }
    if ($env:LOCALAPPDATA) { $commonPaths += (Join-Path $env:LOCALAPPDATA 'Programs\Typora') }
    $commonPaths | ForEach-Object { $candidates.Add($_) }

    # 4. 各磁盘的 Program Files
    Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_.Root -match '^[A-Za-z]:\\$') {
            $candidates.Add((Join-Path $_.Root 'Program Files\Typora'))
            $candidates.Add((Join-Path $_.Root 'Program Files (x86)\Typora'))
        }
    }

    $seen = @{}
    foreach ($candidate in $candidates) {
        if (-not $candidate) { continue }
        $clean = [Environment]::ExpandEnvironmentVariables([string]$candidate).Trim().TrimEnd('\', '/')
        if (-not $clean) { continue }
        $key = $clean.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true

        if ((Test-Path -LiteralPath (Join-Path $clean 'Typora.exe')) -and
            (Test-Path -LiteralPath (Join-Path $clean 'resources\window.html'))) {
            return (Resolve-Path -LiteralPath $clean).Path
        }
    }

    throw "未找到 Typora 安装目录。请手动指定，例如：`n  .\install.ps1 -TyporaPath `"D:\Program Files\Typora`""
}

function Assert-TyporaNotRunning {
    param([switch]$Force)
    $running = @(Get-Process -Name Typora -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0 -and -not $Force) {
        throw "Typora 正在运行。请先完全退出 Typora 再安装/卸载；确认想强制修改可加 -Force，但需要重启 Typora 才会生效。"
    }
    if ($running.Count -gt 0) {
        Write-Warn "Typora 正在运行，已按 -Force 继续；修改会在下次启动 Typora 时生效。"
    }
}

function Assert-Writable {
    param([string]$Directory)
    $probe = Join-Path $Directory ('.' + $script:PluginId + '-write-test-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [System.IO.File]::WriteAllText($probe, 'test', $script:Utf8NoBom)
        Remove-Item -LiteralPath $probe -Force
    } catch {
        throw "没有写入权限：$Directory`n请以管理员身份运行 PowerShell（右键 -> 以管理员身份运行），或检查目录权限。"
    }
}

function Remove-PluginInjection {
    param([string]$Content)

    # 标记块（当前版本）
    $Content = [regex]::Replace(
        $Content,
        '(?s)[ \t]*<!--\s*typora-image-tools:begin\s+css\s*-->.*?<!--\s*typora-image-tools:end\s+css\s*-->[ \t]*\r?\n?',
        ''
    )
    $Content = [regex]::Replace(
        $Content,
        '(?s)[ \t]*<!--\s*typora-image-tools:begin\s+js\s*-->.*?<!--\s*typora-image-tools:end\s+js\s*-->[ \t]*\r?\n?',
        ''
    )

    # 兼容早期手动添加的单行引用
    $Content = [regex]::Replace(
        $Content,
        '(?m)^[ \t]*<link[^>]*extend/typora-image-tools/image-tools\.css[^>]*>[ \t]*(?:\r?\n|$)',
        ''
    )
    $Content = [regex]::Replace(
        $Content,
        '(?m)^[ \t]*<script[^>]*extend/typora-image-tools/image-tools\.js[^>]*>[ \t]*</script>[ \t]*(?:\r?\n|$)',
        ''
    )

    return $Content
}

function Add-PluginInjection {
    param([string]$Content)

    $newline = if ($Content.Contains("`r`n")) { "`r`n" } else { "`n" }

    $cssBlock = @(
        '<!-- typora-image-tools:begin css -->',
        "`t<link rel=`"stylesheet`" href=`"./extend/typora-image-tools/image-tools.css`" crossorigin=`"anonymous`">",
        '<!-- typora-image-tools:end css -->'
    ) -join $newline

    $jsBlock = @(
        '<!-- typora-image-tools:begin js -->',
        "`t<script type=`"text/javascript`" src=`"./extend/typora-image-tools/image-tools.js`" defer=`"defer`"></script>",
        '<!-- typora-image-tools:end js -->'
    ) -join $newline

    $Content = Remove-PluginInjection -Content $Content

    $headIndex = $Content.IndexOf('</head>', [System.StringComparison]::OrdinalIgnoreCase)
    if ($headIndex -lt 0) {
        throw 'window.html 中找不到 </head>，Typora 版本可能不受支持。'
    }
    $Content = $Content.Insert($headIndex, $cssBlock + $newline)

    $frameRegex = [regex]'(?m)^[ \t]*<script[^>]*src="\./appsrc/window/frame\.js"[^>]*>\s*</script>[ \t\r]*$'
    $match = $frameRegex.Match($Content)
    if (-not $match.Success) {
        $match = [regex]::Match($Content, '(?m)^[ \t]*<script[^>]*src="[^"]*frame\.js"[^>]*>\s*</script>[ \t\r]*$')
    }
    if (-not $match.Success) {
        throw 'window.html 中找不到 frame.js，Typora 版本可能不受支持。'
    }
    $Content = $Content.Insert($match.Index + $match.Length, $newline + $jsBlock)

    return $Content
}

function Test-PluginInjection {
    param([string]$Content)
    $cssLinks = ([regex]::Matches($Content, 'extend/typora-image-tools/image-tools\.css')).Count
    $jsScripts = ([regex]::Matches($Content, 'extend/typora-image-tools/image-tools\.js')).Count
    $beginCss = ([regex]::Matches($Content, 'typora-image-tools:begin\s+css')).Count
    $beginJs = ([regex]::Matches($Content, 'typora-image-tools:begin\s+js')).Count
    return ($cssLinks -eq 1 -and $jsScripts -eq 1 -and $beginCss -eq 1 -and $beginJs -eq 1)
}

function Backup-WindowHtml {
    param(
        [string]$WindowHtml,
        [string]$ExtensionDir,
        [switch]$SkipBackup
    )

    if ($SkipBackup) {
        Write-Warn '已跳过备份（-SkipBackup）。'
        return
    }

    $backupDir = Join-Path $ExtensionDir 'backups'
    New-Item -ItemType Directory -Force -Path $backupDir | Out-Null

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $snapshot = Join-Path $backupDir ("window.html.$stamp.bak")
    Copy-Item -LiteralPath $WindowHtml -Destination $snapshot -Force
    Write-Ok "已备份 window.html -> $snapshot"

    $content = [System.IO.File]::ReadAllText($WindowHtml, $script:Utf8NoBom)
    $pristine = Join-Path $backupDir 'window.html.pristine.bak'
    if ($content -notmatch 'typora-image-tools') {
        Copy-Item -LiteralPath $WindowHtml -Destination $pristine -Force
        Write-Ok "已保存原始 window.html -> $pristine"
    } elseif (-not (Test-Path -LiteralPath $pristine)) {
        Write-Warn '当前 window.html 已包含插件引用，但没找到原始备份；卸载时将只移除插件注入行。'
    }

    # 只保留最近 10 个时间戳备份
    Get-ChildItem -LiteralPath $backupDir -Filter 'window.html.*.bak' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -ne 'window.html.pristine.bak' } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -Skip 10 |
        Remove-Item -Force -ErrorAction SilentlyContinue
}
