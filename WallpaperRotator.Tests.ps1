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
  "category": "111"
}
'@
    [IO.File]::WriteAllText((Join-Path $testRoot 'config.json'), $oldConfig)
    [IO.File]::WriteAllText((Join-Path $testRoot 'state.json'), '{"recent":["abc123"]}')
    [IO.File]::WriteAllText((Join-Path $testRoot 'cache\wallhaven-abc123.jpg'), 'placeholder')

    Initialize-WallpaperCore -Root $testRoot
    Assert-Equal $script:Config.keyword 'forest' 'Existing non-secret settings survive migration'
    Assert-Equal $script:Config.minutes 90 'Interval survives migration'
    Assert-Equal $script:Secrets.wallhaven 'fake-wallhaven-key' 'Wallhaven key migrates in memory'
    Assert-Equal $script:Secrets.unsplash 'fake-unsplash-key' 'Unsplash key migrates in memory'
    $newConfigText = Get-Content -LiteralPath $script:ConfigPath -Raw
    Assert-True ($newConfigText -notmatch 'fake-wallhaven-key|fake-unsplash-key|apikey|unsplashkey') 'Plaintext keys are removed from config'
    $secretText = Get-Content -LiteralPath $script:SecretsPath -Raw
    Assert-True ($secretText -notmatch 'fake-wallhaven-key|fake-unsplash-key') 'Secret store contains no plaintext keys'
    Assert-Equal $script:Recent[0] 'wallhaven:abc123' 'Recent IDs migrate with provider prefix'

    $options = @{
        keyword = 'mountain lake'; source = 'wallhaven'; category = '111'; purity = '100'
        minres = '2560x1440'; ratio = '16x9'; uscontent = 'high'; uscolor = ''
        ussize = '1920'; usquality = '85'
    }
    $wallhaven = Get-WallhavenRequest -Options $options -Mode Random
    Assert-True ($wallhaven.Uri -match 'q=mountain%20lake') 'Wallhaven keyword is URL encoded'
    Assert-True ($wallhaven.Uri -match 'atleast=2560x1440') 'Wallhaven minimum resolution is mapped'
    Assert-True ($wallhaven.Uri -match 'ratios=16x9') 'Wallhaven ratio is mapped'
    Assert-True ($wallhaven.Uri -match 'sorting=random') 'Wallhaven random mode is mapped'
    Assert-True ($wallhaven.Uri -notmatch 'fake-wallhaven-key') 'Wallhaven key is not placed in the URL'
    Assert-True ($wallhaven.Headers.ContainsKey('X-API-Key')) 'Wallhaven key uses the API header'

    $unsplashOptions = $options.Clone()
    $unsplashOptions.source = 'unsplash'
    $unsplashOptions.uscolor = 'blue'
    $unsplashSearch = Get-UnsplashRequest -Options $unsplashOptions -Mode Search
    Assert-True ($unsplashSearch.Uri.StartsWith('https://api.unsplash.com/search/photos?')) 'Unsplash keyword search uses search endpoint'
    Assert-True ($unsplashSearch.Uri -match 'color=blue') 'Unsplash color filter is mapped'
    Assert-True ($unsplashSearch.Uri -match 'orientation=landscape') 'Unsplash landscape filter is mapped'
    $unsplashOptions.uscolor = ''
    $unsplashRandom = Get-UnsplashRequest -Options $unsplashOptions -Mode Random
    Assert-True ($unsplashRandom.Uri.StartsWith('https://api.unsplash.com/photos/random?')) 'Unsplash random mode uses random endpoint'
    Assert-True ($unsplashRandom.Uri -match 'query=mountain%20lake') 'Unsplash random mode preserves keyword'
    $unsplashOptions.keyword = ''
    $unsplashOptions.uscolor = 'blue'
    Assert-Throws { Get-UnsplashRequest -Options $unsplashOptions -Mode Search } 'Unsplash color filter requires keyword'

    $wallhavenItem = ConvertFrom-WallhavenData ([pscustomobject]@{
        id = 'abc123'; dimension_x = 3840; dimension_y = 2160; path = 'https://w.wallhaven.cc/full/ab/wallhaven-abc123.png'
        url = 'https://wallhaven.cc/w/abc123'; file_size = 1234; thumbs = [pscustomobject]@{ large = 'https://th.wallhaven.cc/lg/ab/abc123.jpg' }
    })
    Assert-Equal $wallhavenItem.Key 'wallhaven:abc123' 'Wallhaven item has provider-qualified key'
    Assert-Equal $wallhavenItem.Width 3840 'Wallhaven dimensions are normalized'

    $unsplashItem = ConvertFrom-UnsplashData ([pscustomobject]@{
        id = 'photo1'; width = 6000; height = 4000
        urls = [pscustomobject]@{ raw = 'https://images.unsplash.com/photo-1?ixid=keep-me'; small = 'https://images.unsplash.com/photo-1?w=400' }
        links = [pscustomobject]@{ html = 'https://unsplash.com/photos/photo1'; download_location = 'https://api.unsplash.com/photos/photo1/download' }
        user = [pscustomobject]@{ name = 'Example Photographer' }
    })
    Assert-Equal $unsplashItem.Key 'unsplash:photo1' 'Unsplash item has provider-qualified key'
    $smallItem = $unsplashItem.PSObject.Copy()
    $smallItem.Width = 1920
    $smallItem.Height = 1080
    $unsplashOptions.minres = '2560x1440'
    $filtered = @(Select-UnsplashResults -Items @($unsplashItem, $smallItem) -Options $unsplashOptions)
    Assert-Equal $filtered.Count 1 'Unsplash local resolution filter removes small originals'
    Assert-Equal $filtered[0].Id 'photo1' 'Unsplash local resolution filter keeps large originals'

    $download = Get-DownloadInfo -Item $unsplashItem -Options @{ ussize = '1920'; usquality = '85' }
    Assert-True ($download.Url -match 'ixid=keep-me') 'Unsplash ixid is preserved'
    Assert-True ($download.Url -match 'w=1920') 'Unsplash output width is mapped'
    Assert-True ($download.Url -match 'q=85') 'Unsplash output quality is mapped'
    Assert-True ($download.Url -match 'fit=max') 'Unsplash fit mode is mapped'
    $download4k = Get-DownloadInfo -Item $unsplashItem -Options @{ ussize = '3840'; usquality = '100' }
    Assert-True ($download.FileName -ne $download4k.FileName) 'Unsplash cache key changes with output settings'
    $wallDownload = Get-DownloadInfo -Item $wallhavenItem -Options @{}
    Assert-True ($wallDownload.FileName.EndsWith('.png')) 'Wallhaven original extension is preserved'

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
