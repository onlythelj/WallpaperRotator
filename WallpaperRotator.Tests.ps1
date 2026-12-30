param([switch]$Live)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'WallpaperRotator.Core.ps1')

$script:Assertions = 0
function Assert-True {
    param([bool]$Condition, [string]$Name)
    if (-not $Condition) { throw "Assertion failed: $Name" }
    $script:Assertions++
}
function Assert-Equal {
    param($Actual, $Expected, [string]$Name)
    if ([string]$Actual -ne [string]$Expected) {
        throw "Assertion failed: $Name. Expected '$Expected', got '$Actual'."
    }
    $script:Assertions++
}
function Assert-Throws {
    param([scriptblock]$Action, [string]$Name)
    $threw = $false
    try { & $Action } catch { $threw = $true }
    Assert-True $threw $Name
}

$testRoot = Join-Path $env:TEMP ('WallpaperRotator.Tests.' + [guid]::NewGuid().ToString('N'))
$oldContext = [Threading.SynchronizationContext]::Current
try {
    New-Item -ItemType Directory -Path $testRoot -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $testRoot 'cache') -Force | Out-Null
    $oldConfig = @'
{
  "keyword": "forest",
  "source": "wallhaven",
  "minutes": 90,
  "auto": true,
  "apikey": "fake-wallhaven-key",
  "unsplashkey": "fake-unsplash-key",
  "purity": "100",
  "category": "111",
  "usquality": "85",
  "uscolor": "blue"
}
'@
    [IO.File]::WriteAllText((Join-Path $testRoot 'config.json'), $oldConfig)
    [IO.File]::WriteAllText((Join-Path $testRoot 'state.json'), '{"recent":["abc123","unsplash:photo1","wallhaven:keep1"]}')
    [IO.File]::WriteAllText((Join-Path $testRoot 'cache\wallhaven-abc123.jpg'), 'placeholder')

    Initialize-WallpaperCore -Root $testRoot
    Assert-Equal $script:Config.keyword 'forest' 'Existing non-secret settings survive migration'
    Assert-Equal $script:Config.minutes 90 'Interval survives migration'
    Assert-Equal $script:Secrets.wallhaven 'fake-wallhaven-key' 'Wallhaven key migrates in memory'
    Assert-True (-not $script:Secrets.ContainsKey('unsplash')) 'No Unsplash secret is kept in memory'
    $newConfigText = Get-Content -LiteralPath $script:ConfigPath -Raw
    Assert-True ($newConfigText -notmatch 'fake-wallhaven-key|fake-unsplash-key|apikey|unsplashkey') 'Plaintext keys are removed from config'
    Assert-True ($newConfigText -notmatch '"source"|usquality|uscolor') 'Removed Unsplash settings are dropped from config'
    $secretText = Get-Content -LiteralPath $script:SecretsPath -Raw
    Assert-True ($secretText -notmatch 'fake-wallhaven-key|fake-unsplash-key') 'Secret store contains no plaintext keys'
    Assert-True ($secretText -notmatch '(?i)unsplash') 'Secret store has no Unsplash entry'
    Assert-Equal $script:Recent[0] 'wallhaven:abc123' 'Recent IDs migrate with wallhaven prefix'
    Assert-True ($script:Recent -notcontains 'unsplash:photo1') 'Legacy Unsplash history is dropped'
    Assert-True ($script:Recent -contains 'wallhaven:keep1') 'Existing Wallhaven history is kept'
    $newStateText = Get-Content -LiteralPath $script:StatePath -Raw
    Assert-True ($newStateText -notmatch 'unsplash') 'Unsplash history is removed from state file'

    $options = @{
        keyword = 'mountain lake'; category = '111'; purity = '100'
        minres = '2560x1440'; ratio = '16x9'
    }
    $wallhaven = Get-WallhavenRequest -Options $options -Mode Random
    Assert-True ($wallhaven.Uri -match 'q=mountain%20lake') 'Wallhaven keyword is URL encoded'
    Assert-True ($wallhaven.Uri -match 'atleast=2560x1440') 'Wallhaven minimum resolution is mapped'
    Assert-True ($wallhaven.Uri -match 'ratios=16x9') 'Wallhaven ratio is mapped'
    Assert-True ($wallhaven.Uri -match 'sorting=random') 'Wallhaven random mode is mapped'
    Assert-True ($wallhaven.Uri -notmatch 'fake-wallhaven-key') 'Wallhaven key is not placed in the URL'
    Assert-True ($wallhaven.Headers.ContainsKey('X-API-Key')) 'Wallhaven key uses the API header'

    $wallhavenItem = ConvertFrom-WallhavenData ([pscustomobject]@{
        id = 'abc123'; dimension_x = 3840; dimension_y = 2160; path = 'https://w.wallhaven.cc/full/ab/wallhaven-abc123.png'
        url = 'https://wallhaven.cc/w/abc123'; file_size = 1234; thumbs = [pscustomobject]@{ large = 'https://th.wallhaven.cc/lg/ab/abc123.jpg' }
    })
    Assert-Equal $wallhavenItem.Key 'wallhaven:abc123' 'Wallhaven item has a qualified key'
    Assert-Equal $wallhavenItem.Width 3840 'Wallhaven dimensions are normalized'

    $wallDownload = Get-DownloadInfo -Item $wallhavenItem
    Assert-Equal $wallDownload.Url 'https://w.wallhaven.cc/full/ab/wallhaven-abc123.png' 'Wallhaven downloads the original image URL'
    Assert-Equal $wallDownload.FileName 'wallhaven-abc123.png' 'Wallhaven cache filename keeps the original extension'

    Assert-Equal (Format-TimeLeft ([timespan]::FromMinutes(90))) '01:30:00' 'Countdown keeps hours above 59 minutes'
    Assert-Equal (Format-TimeLeft ([timespan]::FromHours(90))) '3d 18:00:00' 'Countdown rolls hours into days'
    Assert-Equal (Format-TimeLeft ([timespan]::FromDays(1).Add([timespan]::FromHours(2)))) '1d 02:00:00' 'Countdown includes days'

    $validImage = Join-Path $testRoot 'valid.png'
    Add-Type -AssemblyName System.Drawing
    $bitmap = [Drawing.Bitmap]::new(8, 8)
    $bitmap.Save($validImage, [Drawing.Imaging.ImageFormat]::Png)
    $bitmap.Dispose()
    Assert-True (Test-ImageFile $validImage) 'Valid image passes validation'
    $invalidImage = Join-Path $testRoot 'invalid.jpg'
    [IO.File]::WriteAllText($invalidImage, 'not an image')
    Assert-True (-not (Test-ImageFile $invalidImage)) 'Invalid image fails validation'

    if ($Live) {
        Add-Type -AssemblyName System.Windows.Forms
        $context = [Windows.Forms.WindowsFormsSynchronizationContext]::new()
        [Threading.SynchronizationContext]::SetSynchronizationContext($context)
        $script:Secrets.wallhaven = ''
        $liveOptions = $options.Clone()
        $liveOptions.keyword = 'mountain'
        $liveOptions.minres = '1920x1080'
        $liveRequest = Get-WallhavenRequest -Options $liveOptions -Mode Search
        $liveContext = @{ Request = $liveRequest; Version = 42 }
        Invoke-JsonAsync -Uri $liveRequest.Uri -Headers $liveRequest.Headers -Context $liveContext -TimeoutSec 25 -OnSuccess {
            param($response, $context)
            $script:LiveTestCount = @($response.data).Count
            $script:LiveTestVersion = $context.Version
            $script:LiveTestDone = $true
        } -OnError {
            param($error)
            $script:LiveTestError = $error
            $script:LiveTestDone = $true
        }
        $watch = [Diagnostics.Stopwatch]::StartNew()
        while (-not $script:LiveTestDone -and $watch.Elapsed.TotalSeconds -lt 30) {
            [Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 50
        }
        Assert-True ([bool]$script:LiveTestDone) 'Live asynchronous request completes'
        if ($script:LiveTestError) { throw $script:LiveTestError }
        Assert-True ($script:LiveTestCount -gt 0) 'Live asynchronous request returns wallpapers'
        Assert-Equal $script:LiveTestVersion 42 'Live asynchronous callback preserves request context'
    }

    Write-Output "$script:Assertions assertions passed."
} finally {
    [Threading.SynchronizationContext]::SetSynchronizationContext($oldContext)
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue }
}
