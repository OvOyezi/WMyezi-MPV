#requires -Version 5.1
<#
.SYNOPSIS
    WMyezi-MPV Windows 一键部署脚本
.DESCRIPTION
    默认安装 shinchiro.mpv（winget）、部署全套配置至 %APPDATA%\mpv、配置快捷方式/文件关联/PATH。
    可选加参数部署独立便携版 VapourSynth R73 与 Open-SVPflow / RIFE (TensorRT) 补帧环境。
.EXAMPLE
    .\install.ps1
    .\install.ps1 -ConfigOnly
    .\install.ps1 -WithOpenSVP
    .\install.ps1 -WithAllVFI
#>
param(
    [switch]$ConfigOnly,
    [switch]$WithOpenSVP,
    [switch]$WithRife,
    [switch]$WithAllVFI,
    [switch]$KeepAllGpuArch
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

if ($WithAllVFI) {
    $WithOpenSVP = $true
    $WithRife = $true
}

$RepoDir    = $PSScriptRoot
$ConfigSrc  = Join-Path $RepoDir 'config'
$MpvDir     = 'C:\Program Files\MPV Player'
$MpvExe     = Join-Path $MpvDir 'mpv.exe'
$VsDir      = Join-Path $MpvDir 'vapoursynth'
$AppDataMpv = Join-Path $env:APPDATA 'mpv'
$VsUserDir  = Join-Path $AppDataMpv 'vs'

function Step($msg) { Write-Host "`n==> $msg" -ForegroundColor Cyan }
function Ok($msg)   { Write-Host "  [OK] $msg" -ForegroundColor Green }

function Assert-Admin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw '安装程序、注册表关联、系统 PATH 或写入 Program Files 需要管理员权限。请使用管理员权限打开 PowerShell 后重试（仅同步配置可加 -ConfigOnly）。'
    }
}

function Broadcast-EnvChange {
    Add-Type -Namespace Win32 -Name WMyeziEnv -MemberDefinition @"
[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
public static extern IntPtr SendMessageTimeout(
    IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam,
    uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
"@ -ErrorAction SilentlyContinue
    $res = [UIntPtr]::Zero
    [Win32.WMyeziEnv]::SendMessageTimeout([IntPtr]0xffff, 0x001A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$res) | Out-Null
}

function Install-MpvPlayer {
    Step '安装 shinchiro.mpv（via winget）'
    if (Test-Path $MpvExe) {
        Ok "已检测到 MPV：$MpvExe，跳过安装"
        return
    }
    winget install --exact --id shinchiro.mpv --source winget --accept-package-agreements --accept-source-agreements
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $MpvExe)) {
        throw "winget 安装 shinchiro.mpv 失败（退出码：$LASTEXITCODE）"
    }
    Ok "MPV 已安装到 $MpvDir"
}

function Deploy-Config {
    Step "部署配置到 $AppDataMpv"
    if (-not (Test-Path $ConfigSrc)) {
        throw "未找到配置源目录：$ConfigSrc"
    }

    $preserveFiles = @('recent.json', 'danmaku-history.json', 'window-state.conf')
    $preserveDirs  = @('watch_later')
    $tmpPreserve   = Join-Path $env:TEMP ('wmyezi_mpv_keep_' + [guid]::NewGuid().ToString('N'))

    if (Test-Path $AppDataMpv) {
        New-Item -ItemType Directory -Force -Path $tmpPreserve | Out-Null
        foreach ($f in $preserveFiles) {
            $p = Join-Path $AppDataMpv $f
            if (Test-Path $p) { Copy-Item $p -Destination (Join-Path $tmpPreserve $f) -Force }
        }
        foreach ($d in $preserveDirs) {
            $p = Join-Path $AppDataMpv $d
            if (Test-Path $p) { Copy-Item $p -Destination (Join-Path $tmpPreserve $d) -Recurse -Force }
        }
        # 保留已下载的 open-svpflow DLL 与 TensorRT 缓存，避免重装配置时丢失
        $existingVs = Join-Path $AppDataMpv 'vs'
        if (Test-Path $existingVs) {
            $keepVs = Join-Path $tmpPreserve 'vs'
            New-Item -ItemType Directory -Force -Path $keepVs | Out-Null
            Get-ChildItem $existingVs -Filter '*.dll' -ErrorAction SilentlyContinue | Copy-Item -Destination $keepVs -Force
            $trtCache = Join-Path $existingVs 'trt_cache'
            if (Test-Path $trtCache) { Copy-Item $trtCache -Destination (Join-Path $keepVs 'trt_cache') -Recurse -Force }
        }

        $backup = "${AppDataMpv}_backup_$(Get-Date -Format 'yyyyMMdd_HHmmss')"
        Move-Item -Path $AppDataMpv -Destination $backup
        Ok "旧配置已备份至：$backup"
    }

    New-Item -ItemType Directory -Force -Path $AppDataMpv | Out-Null
    Copy-Item -Path "$ConfigSrc\*" -Destination $AppDataMpv -Recurse -Force
    New-Item -ItemType Directory -Force -Path (Join-Path $VsUserDir 'trt_cache') | Out-Null

    if (Test-Path $tmpPreserve) {
        foreach ($f in $preserveFiles) {
            $p = Join-Path $tmpPreserve $f
            if (Test-Path $p) { Copy-Item $p -Destination (Join-Path $AppDataMpv $f) -Force }
        }
        foreach ($d in $preserveDirs) {
            $p = Join-Path $tmpPreserve $d
            if (Test-Path $p) { Copy-Item $p -Destination (Join-Path $AppDataMpv $d) -Recurse -Force }
        }
        $keepVs = Join-Path $tmpPreserve 'vs'
        if (Test-Path $keepVs) {
            Copy-Item -Path "$keepVs\*" -Destination $VsUserDir -Recurse -Force
        }
        Remove-Item $tmpPreserve -Recurse -Force -ErrorAction SilentlyContinue
    }

    $winState = Join-Path $AppDataMpv 'window-state.conf'
    if (-not (Test-Path $winState)) {
        [IO.File]::WriteAllText($winState, "# Auto-saved by remember-window-size.lua`n", (New-Object Text.UTF8Encoding($false)))
    }
    Ok "配置已部署到 $AppDataMpv"
}

function Configure-SystemIntegration {
    Step '配置桌面快捷方式、文件关联与系统 PATH'

    # 桌面快捷方式
    $wsh = New-Object -ComObject WScript.Shell
    $desktopLnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'MPV Player.lnk'
    $sc = $wsh.CreateShortcut($desktopLnk)
    $sc.TargetPath = $MpvExe
    $sc.WorkingDirectory = $MpvDir
    $icon = Join-Path $MpvDir 'installer\mpv-icon.ico'
    $sc.IconLocation = if (Test-Path $icon) { "$icon,0" } else { "$MpvExe,0" }
    $sc.Description = 'MPV Player (WMyezi-MPV)'
    $sc.Save()

    # 系统 PATH
    $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $entries = $machinePath -split ';' | Where-Object { $_ -ne '' }
    $norm = $MpvDir.TrimEnd('\').ToLowerInvariant()
    if (-not ($entries | Where-Object { $_.TrimEnd('\').ToLowerInvariant() -eq $norm })) {
        [Environment]::SetEnvironmentVariable('Path', (($entries + $MpvDir) -join ';'), 'Machine')
        Ok "已加入系统 PATH：$MpvDir"
    }

    # App Paths 与扩展视频格式关联
    $appPathKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\mpv.exe'
    New-Item -Path $appPathKey -Force | Out-Null
    Set-ItemProperty -Path $appPathKey -Name '(Default)' -Value $MpvExe
    Set-ItemProperty -Path $appPathKey -Name 'Path' -Value $MpvDir

    New-Item -Path 'HKLM:\SOFTWARE\Classes\SystemFileAssociations\video\OpenWithList\mpv.exe' -Force | Out-Null
    New-Item -Path 'HKLM:\SOFTWARE\Classes\SystemFileAssociations\audio\OpenWithList\mpv.exe' -Force | Out-Null

    $capKey = 'HKLM:\SOFTWARE\Clients\Media\MPV Player\Capabilities\FileAssociations'
    if (Test-Path $capKey) {
        foreach ($ext in @('.flv', '.f4v', '.rmvb', '.rm', '.divx', '.m3u8')) {
            Set-ItemProperty -Path $capKey -Name $ext -Value 'mpv.file'
            $owp = "HKLM:\SOFTWARE\Classes\$ext\OpenWithProgids"
            New-Item -Path $owp -Force | Out-Null
            New-ItemProperty -Path $owp -Name 'mpv.file' -PropertyType String -Value '' -Force | Out-Null
        }
    }

    Broadcast-EnvChange
    Ok '快捷方式、文件关联与 PATH 配置完成'
}

function Install-VapourSynthR73 {
    Step '安装独立便携版 VapourSynth R73 + 嵌入式 Python 3.12（不污染系统 Python）'
    $vsScriptDll = Join-Path $VsDir 'VSScript.dll'
    if (-not (Test-Path $vsScriptDll)) {
        $tmp = Join-Path $env:TEMP ('vs_r73_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force -Path $tmp | Out-Null
        try {
            $pyZip = Join-Path $tmp 'python-3.12.10-embed-amd64.zip'
            $vsZip = Join-Path $tmp 'VapourSynth64-Portable-R73.zip'
            curl.exe -sSL --fail --retry 3 -o $pyZip 'https://www.python.org/ftp/python/3.12.10/python-3.12.10-embed-amd64.zip'
            curl.exe -sSL --fail --retry 3 -o $vsZip 'https://github.com/vapoursynth/vapoursynth/releases/download/R73/VapourSynth64-Portable-R73.zip'

            New-Item -ItemType Directory -Force -Path $VsDir | Out-Null
            tar -xf $pyZip -C $VsDir
            tar -xf $vsZip -C $VsDir

            $sitePkg = Join-Path $VsDir 'Lib\site-packages'
            New-Item -ItemType Directory -Force -Path $sitePkg | Out-Null
            $whl = Get-ChildItem (Join-Path $VsDir 'wheel') -Filter 'VapourSynth-*.whl' | Select-Object -First 1
            tar -xf $whl.FullName -C $sitePkg

            $innerData = Join-Path $sitePkg 'vapoursynth-73.data\data'
            if (Test-Path $innerData) {
                Get-ChildItem $innerData | Copy-Item -Destination $VsDir -Recurse -Force
            }
            $vsDll = Get-ChildItem $VsDir -Recurse -Filter 'vapoursynth.dll' | Select-Object -First 1
            if ($vsDll -and ($vsDll.DirectoryName -ne $VsDir)) {
                Copy-Item $vsDll.FullName -Destination $VsDir -Force
            }

            $pthFile = Join-Path $VsDir 'python312._pth'
            [IO.File]::WriteAllText($pthFile, "python312.zip`r`n.`r`nLib\site-packages`r`nimport site`r`n", (New-Object Text.UTF8Encoding($false)))
        } finally {
            Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    [Environment]::SetEnvironmentVariable('VSSCRIPT_PATH', $vsScriptDll, 'Machine')
    $env:VSSCRIPT_PATH = $vsScriptDll
    Broadcast-EnvChange
    Ok "VapourSynth R73 已就绪（VSSCRIPT_PATH=$vsScriptDll）"
}

function Install-OpenSVPflow {
    Step '安装 Open-SVPflow Windows x64 GPU 插件'
    $tmp = Join-Path $env:TEMP ('open_svp_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    try {
        $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/Z1xus/open-svpflow/releases/latest' -Headers @{ 'User-Agent' = 'WMyezi-MPV' }
        $asset = $rel.assets | Where-Object { $_.name -match 'windows.*\.zip$' } | Select-Object -First 1
        if (-not $asset) { throw '未在 Z1xus/open-svpflow 最新版本中找到 Windows zip 包' }
        $zip = Join-Path $tmp $asset.name
        curl.exe -sSL --fail --retry 3 -o $zip $asset.browser_download_url
        tar -xf $zip -C $tmp
        Get-ChildItem $tmp -Recurse -Filter '*.dll' | Copy-Item -Destination $VsUserDir -Force
        Ok 'Open-SVPflow DLL 已部署至 %APPDATA%\mpv\vs'
    } finally {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Install-RifeTensorRT {
    Step '安装 RIFE（vs-mlrt v15.16 TensorRT + MiscFilters + RIFE v4.25 Lite / v4.26 模型）'
    $sitePkg   = Join-Path $VsDir 'Lib\site-packages'
    $vsPlugins = Join-Path $VsDir 'vs-plugins'
    $vsModels  = Join-Path $vsPlugins 'models'
    New-Item -ItemType Directory -Force -Path $vsModels | Out-Null

    $tmp = Join-Path $env:TEMP ('rife_trt_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    try {
        # MiscFilters R2（切镜检测）
        $misc7z = Join-Path $tmp 'miscfilters-r2.7z'
        $miscEx = Join-Path $tmp 'misc'
        New-Item -ItemType Directory -Force -Path $miscEx | Out-Null
        curl.exe -sSL --fail --retry 3 -o $misc7z 'https://github.com/vapoursynth/vs-miscfilters-obsolete/releases/download/R2/miscfilters-r2.7z'
        tar -xf $misc7z -C $miscEx
        Copy-Item (Join-Path $miscEx 'win64\MiscFilters.dll') -Destination $vsPlugins -Force

        # vs-mlrt v15.16 TensorRT 运行时（分卷共约 2.55 GB，仅选择性解压 TensorRT 与 rife 模型）
        $p1 = Join-Path $tmp 'vsmlrt.7z.001'
        $p2 = Join-Path $tmp 'vsmlrt.7z.002'
        $full = Join-Path $tmp 'vsmlrt-full.7z'
        Write-Host '  正在下载 vs-mlrt v15.16 TensorRT 包（约 2.55 GB）...' -ForegroundColor DarkGray
        curl.exe -sSL --fail --retry 5 -o $p1 'https://github.com/AmusementClub/vs-mlrt/releases/download/v15.16/vsmlrt-windows-x64-tensorrt.v15.16.7z.001'
        curl.exe -sSL --fail --retry 5 -o $p2 'https://github.com/AmusementClub/vs-mlrt/releases/download/v15.16/vsmlrt-windows-x64-tensorrt.v15.16.7z.002'
        cmd /c "copy /b `"$p1`" + `"$p2`" `"$full`" >nul"
        if ($LASTEXITCODE -ne 0) { throw '合并 vs-mlrt 分卷失败' }

        tar -xf $full -C $vsPlugins 'vstrt.dll' 'vstrt_rtx.dll' 'vsmlrt.py' 'vsmlrt-cuda' 'models/rife'
        Move-Item (Join-Path $vsPlugins 'vsmlrt.py') -Destination (Join-Path $sitePkg 'vsmlrt.py') -Force

        # RIFE v4.25 Lite 与 v4.26 模型
        foreach ($m in @('rife_v4.25_lite.7z', 'rife_v4.26.7z')) {
            $mPath = Join-Path $tmp $m
            curl.exe -sSL --fail --retry 3 -o $mPath "https://github.com/AmusementClub/vs-mlrt/releases/download/external-models/$m"
            tar -xf $mPath -C $vsModels
        }

        Ok 'RIFE TensorRT 运行时与模型安装完成（首次开启对应分辨率时将自动编译缓存引擎至 %APPDATA%\mpv\vs\trt_cache）'
    } finally {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# ==================== 主流程 ====================
if ($ConfigOnly) {
    Deploy-Config
    Write-Host "`n配置同步完成，重启 MPV 即可生效。" -ForegroundColor Green
    exit 0
}

Assert-Admin
Install-MpvPlayer
Deploy-Config
Configure-SystemIntegration

if ($WithOpenSVP -or $WithRife) {
    Install-VapourSynthR73
    if ($WithOpenSVP) { Install-OpenSVPflow }
    if ($WithRife)    { Install-RifeTensorRT }
}

Write-Host "`n全部部署完成！新开 MPV 窗口即可使用。" -ForegroundColor Green
