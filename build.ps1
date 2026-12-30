param(
    [switch]$SkipUi,
    [switch]$Package,
    [string]$RuntimeRoot = 'D:\exe\WallpaperRotator',
    [string]$UiToolsDir = 'D:\exe\web-ui-toolchain',
    [string]$PortableRoot = 'D:\exe\WallpaperRotator-portable'
)

$ErrorActionPreference = 'Stop'
$devRoot = $PSScriptRoot
if (-not $RuntimeRoot) { throw 'RuntimeRoot is required.' }
if (-not $UiToolsDir) { throw 'UiToolsDir is required.' }
if (-not $PortableRoot) { throw 'PortableRoot is required.' }

$uiDir = Join-Path $devRoot 'ui'
$devDist = Join-Path $uiDir 'dist'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$devExe = Join-Path $devRoot 'WallpaperRotator.exe'
$icon = Join-Path $devRoot 'WallpaperRotator.ico'
$launcher = Join-Path $devRoot 'WallpaperRotator.Launcher.cs'

function Test-SameFile {
    param([string]$Left, [string]$Right)
    if (-not (Test-Path -LiteralPath $Left) -or -not (Test-Path -LiteralPath $Right)) { return $false }
    return ((Get-FileHash -LiteralPath $Left -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $Right -Algorithm SHA256).Hash)
}

# The frontend toolchain (node_modules) lives outside the source tree. The tool
# directory holds node_modules plus a copy of package.json / package-lock.json;
# ui\node_modules is an NTFS junction pointing at it.
function Sync-UiToolchain {
    param([string]$UiRoot, [string]$ToolDir)
    New-Item -ItemType Directory -Force -Path $ToolDir | Out-Null
    $modules = Join-Path $ToolDir 'node_modules'
    $needsInstall = -not (Test-Path -LiteralPath $modules)
    foreach ($name in @('package.json', 'package-lock.json')) {
        $src = Join-Path $UiRoot $name
        $dst = Join-Path $ToolDir $name
        if (-not (Test-Path -LiteralPath $src)) { continue }
        if (-not (Test-SameFile $src $dst)) {
            Copy-Item -LiteralPath $src -Destination $dst -Force
            $needsInstall = $true
        }
    }
    if ($needsInstall -and (Test-Path -LiteralPath (Join-Path $ToolDir 'package.json'))) {
        Write-Host ('Installing UI toolchain in ' + $ToolDir)
        Push-Location $ToolDir
        try {
            & npm install --no-audit --no-fund
            if ($LASTEXITCODE -ne 0) { throw 'npm install failed in the UI tools directory.' }
        } finally {
            Pop-Location
        }
        $toolLock = Join-Path $ToolDir 'package-lock.json'
        if (Test-Path -LiteralPath $toolLock) {
            Copy-Item -LiteralPath $toolLock -Destination (Join-Path $UiRoot 'package-lock.json') -Force
        }
    }
    if (-not (Test-Path -LiteralPath $modules)) { throw ('UI toolchain is missing: ' + $modules) }

    $link = Join-Path $UiRoot 'node_modules'
    $existing = Get-Item -LiteralPath $link -Force -ErrorAction SilentlyContinue
    if ($existing) {
        $isReparse = ($existing.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0
        if ($isReparse) {
            $currentTarget = @($existing.Target)[0]
            if ($currentTarget -and ([IO.Path]::GetFullPath($currentTarget).TrimEnd('\') -ieq [IO.Path]::GetFullPath($modules).TrimEnd('\'))) {
                return
            }
        }
        throw ('UI node_modules exists at ' + $link + ' but is not linked to ' + $modules + '. Remove it and run build.ps1 again.')
    }
    New-Item -ItemType Junction -Path $link -Target $modules | Out-Null
    Write-Host ('Linked ' + $link + ' -> ' + $modules)
}

Sync-UiToolchain -UiRoot $uiDir -ToolDir $UiToolsDir

if (-not $SkipUi) {
    Push-Location $uiDir
    try {
        & npm run build
        if ($LASTEXITCODE -ne 0) { throw 'UI build failed (npm run build).' }
    } finally {
        Pop-Location
    }
}
if (-not (Test-Path -LiteralPath (Join-Path $devDist 'index.html'))) {
    throw ('UI build output is missing: ' + $devDist)
}

& $csc /nologo /target:winexe /platform:anycpu /optimize+ ("/win32icon:" + $icon) ("/out:" + $devExe) /reference:System.Windows.Forms.dll $launcher
if ($LASTEXITCODE -ne 0) { throw 'Launcher compilation failed (csc.exe).' }

New-Item -ItemType Directory -Force -Path $RuntimeRoot | Out-Null
$script:LockedFiles = @()
function Copy-ToRuntime {
    param([string]$Source, [string]$Destination)
    $dir = Split-Path -Parent $Destination
    if ($dir) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    if (Test-SameFile $Source $Destination) { return }
    try {
        Copy-Item -LiteralPath $Source -Destination $Destination -Force
    } catch {
        $script:LockedFiles += $Destination
    }
}

foreach ($name in @('WallpaperRotator.exe', 'WallpaperRotator.ps1', 'WallpaperRotator.Core.ps1', 'WallpaperRotator.ico', 'WallpaperRotator.vbs')) {
    Copy-ToRuntime -Source (Join-Path $devRoot $name) -Destination (Join-Path $RuntimeRoot $name)
}

$runtimeLib = Join-Path $RuntimeRoot 'lib\webview2'
New-Item -ItemType Directory -Force -Path $runtimeLib | Out-Null
Get-ChildItem -LiteralPath (Join-Path $devRoot 'lib\webview2') -File | ForEach-Object {
    Copy-ToRuntime -Source $_.FullName -Destination (Join-Path $runtimeLib $_.Name)
}

$runtimeDist = Join-Path $RuntimeRoot 'ui\dist'
New-Item -ItemType Directory -Force -Path $runtimeDist | Out-Null
& robocopy $devDist $runtimeDist /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw ('Mirroring ui\dist failed (robocopy exit ' + $LASTEXITCODE + ').') }

if ($Package) {
    $stage = Join-Path ([IO.Path]::GetTempPath()) ('wr-portable-' + [guid]::NewGuid().ToString('N'))
    $appDir = Join-Path $stage 'WallpaperRotator'
    New-Item -ItemType Directory -Force -Path $appDir, (Join-Path $appDir 'ui'), (Join-Path $appDir 'lib') | Out-Null
    foreach ($name in @('WallpaperRotator.exe', 'WallpaperRotator.ps1', 'WallpaperRotator.Core.ps1', 'WallpaperRotator.ico', 'WallpaperRotator.vbs')) {
        Copy-Item -LiteralPath (Join-Path $devRoot $name) -Destination (Join-Path $appDir $name) -Force
    }
    Copy-Item -Path $devDist -Destination (Join-Path $appDir 'ui\dist') -Recurse -Force
    Copy-Item -Path (Join-Path $devRoot 'lib\webview2') -Destination (Join-Path $appDir 'lib\webview2') -Recurse -Force

    New-Item -ItemType Directory -Force -Path $PortableRoot | Out-Null
    & robocopy $appDir $PortableRoot /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw ('Mirroring the portable folder failed (robocopy exit ' + $LASTEXITCODE + ').') }
    Remove-Item -LiteralPath $stage -Recurse -Force
    $files = Get-ChildItem -LiteralPath $PortableRoot -Recurse -File -Force
    Write-Host ('Portable folder: ' + $PortableRoot + ' (' + [math]::Round((($files | Measure-Object Length -Sum).Sum) / 1MB, 2) + ' MB)')
}

if ($script:LockedFiles.Count -gt 0) {
    Write-Host ('Synced unlocked runtime files to ' + $RuntimeRoot)
    Write-Warning ('These runtime files are in use and were not updated. Exit the running app from the tray and run build.ps1 again: ' + ($script:LockedFiles -join ', '))
    exit 1
}

Write-Host ('Synced runtime files to ' + $RuntimeRoot)
