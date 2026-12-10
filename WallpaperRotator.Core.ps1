# Core services for Wallpaper Rotator. This file has no WinForms startup code.

function Write-AppLog {
    param([string]$Message)
    if (-not $script:LogPath) { return }
    try {
        $safe = [string]$Message
        if ($script:Secrets) {
            foreach ($value in $script:Secrets.Values) {
                if ($value) { $safe = $safe.Replace([string]$value, '[redacted]') }
            }
        }
        $safe = [regex]::Replace($safe, '(?i)(apikey|api_key|client_id)=[^&\s]+', '$1=[redacted]')
        if ((Test-Path -LiteralPath $script:LogPath) -and (Get-Item -LiteralPath $script:LogPath).Length -gt 1MB) {
            Clear-Content -LiteralPath $script:LogPath
        }
        Add-Content -LiteralPath $script:LogPath -Encoding UTF8 -Value ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f [datetime]::Now, $safe)
    } catch { }
}

function Write-AtomicTextFile {
    param([string]$Path, [string]$Content)
    $temp = '{0}.{1}.tmp' -f $Path, [guid]::NewGuid().ToString('N')
    try {
        [IO.File]::WriteAllText($temp, $Content, [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $temp -Destination $Path -Force
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
    }
}

function Save-Config {
    Write-AtomicTextFile -Path $script:ConfigPath -Content ($script:Config | ConvertTo-Json)
}

function Protect-ApiKey {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return '' }
    Add-Type -AssemblyName System.Security
    $bytes = [Text.Encoding]::UTF8.GetBytes($Value)
    $entropy = [Text.Encoding]::UTF8.GetBytes('WallpaperRotator.secrets.v2')
    $protected = [Security.Cryptography.ProtectedData]::Protect($bytes, $entropy, [Security.Cryptography.DataProtectionScope]::CurrentUser)
    return [Convert]::ToBase64String($protected)
}

function Unprotect-ApiKey {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return '' }
    try {
        Add-Type -AssemblyName System.Security
        $bytes = [Convert]::FromBase64String($Value)
        $entropy = [Text.Encoding]::UTF8.GetBytes('WallpaperRotator.secrets.v2')
        $plain = [Security.Cryptography.ProtectedData]::Unprotect($bytes, $entropy, [Security.Cryptography.DataProtectionScope]::CurrentUser)
        return [Text.Encoding]::UTF8.GetString($plain)
    } catch {
        Write-AppLog 'A protected API key could not be decrypted on this Windows account.'
        return ''
    }
}

function Save-Secrets {
    $payload = [ordered]@{
        version   = 1
        wallhaven = Protect-ApiKey $script:Secrets.wallhaven
        unsplash  = Protect-ApiKey $script:Secrets.unsplash
    }
    Write-AtomicTextFile -Path $script:SecretsPath -Content ($payload | ConvertTo-Json)
}

function Save-RecentState {
    Write-AtomicTextFile -Path $script:StatePath -Content (@{ recent = $script:Recent } | ConvertTo-Json -Depth 3)
}

function Get-Resolution {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    $match = [regex]::Match($Text, '^\s*(\d+)\s*x\s*(\d+)\s*$')
    if (-not $match.Success) { return $null }
    return [pscustomobject]@{
        Width  = [int]$match.Groups[1].Value
        Height = [int]$match.Groups[2].Value
    }
}

function Initialize-WallpaperCore {
    param([string]$Root)

    $script:Root = $Root
    $script:CacheDir = Join-Path $Root 'cache'
    $script:ConfigPath = Join-Path $Root 'config.json'
    $script:SecretsPath = Join-Path $Root 'secrets.json'
    $script:StatePath = Join-Path $Root 'state.json'
    $script:LogPath = Join-Path $Root 'app.log'
    New-Item -ItemType Directory -Force -Path $script:CacheDir | Out-Null

    $defaults = [ordered]@{
        keyword   = ''
        source    = 'wallhaven'
        category  = '111'
        purity    = '100'
        minutes   = 30
        position  = 4
        auto      = $true
        minres    = '1920x1080'
        ratio     = '16x9'
        ussize    = '1920'
        usquality = '85'
        uscontent = 'high'
        uscolor   = ''
    }
    $script:Config = [ordered]@{}
    foreach ($key in $defaults.Keys) { $script:Config[$key] = $defaults[$key] }

    $saved = $null
    if (Test-Path -LiteralPath $script:ConfigPath) {
        try {
            $saved = Get-Content -LiteralPath $script:ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($property in $saved.PSObject.Properties) {
                if ($script:Config.Contains($property.Name)) { $script:Config[$property.Name] = $property.Value }
            }
        } catch {
            Write-AppLog ('Config load failed; defaults were used. ' + $_.Exception.Message)
        }
    }

    if ($script:Config.source -notin @('wallhaven', 'unsplash')) { $script:Config.source = 'wallhaven' }
    if ($script:Config.category -notin @('111', '100', '010', '001')) { $script:Config.category = '111' }
    if ($script:Config.purity -notin @('100', '110', '111')) { $script:Config.purity = '100' }
    if ($script:Config.minres -notin @('', '1920x1080', '2560x1440', '3840x2160')) { $script:Config.minres = '1920x1080' }
    if ($script:Config.ratio -notin @('', '16x9', '16x10', '21x9')) { $script:Config.ratio = '16x9' }
    if ([string]$script:Config.ussize -notin @('0', '1920', '2560', '3840')) { $script:Config.ussize = '1920' }
    if ([string]$script:Config.usquality -notin @('75', '85', '100')) { $script:Config.usquality = '85' }
    if ($script:Config.uscontent -notin @('low', 'high')) { $script:Config.uscontent = 'high' }
    if ($script:Config.uscolor -notin @('', 'black_and_white', 'black', 'white', 'yellow', 'orange', 'red', 'purple', 'magenta', 'green', 'teal', 'blue')) { $script:Config.uscolor = '' }
    try { $script:Config.minutes = [math]::Min(1440, [math]::Max(1, [int]$script:Config.minutes)) } catch { $script:Config.minutes = 30 }
    try { $script:Config.position = [math]::Min(5, [math]::Max(0, [int]$script:Config.position)) } catch { $script:Config.position = 4 }
    $parsedAuto = $true
    if (-not [bool]::TryParse([string]$script:Config.auto, [ref]$parsedAuto)) { $parsedAuto = $true }
    $script:Config.auto = $parsedAuto
    $script:Config.keyword = ([string]$script:Config.keyword).Trim()
    $script:Config.ussize = [string]$script:Config.ussize
    $script:Config.usquality = [string]$script:Config.usquality

    $script:Secrets = @{ wallhaven = ''; unsplash = '' }
    $secretsLoaded = $false
    if (Test-Path -LiteralPath $script:SecretsPath) {
        try {
            $stored = Get-Content -LiteralPath $script:SecretsPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $script:Secrets.wallhaven = Unprotect-ApiKey ([string]$stored.wallhaven)
            $script:Secrets.unsplash = Unprotect-ApiKey ([string]$stored.unsplash)
            $secretsLoaded = $true
        } catch {
            Write-AppLog ('Secret store load failed. ' + $_.Exception.Message)
        }
    }

    # One-time migration from the original plaintext config.json.
    $migrateConfig = $false
    $migrateSecrets = $false
    if ($saved) {
        if ($saved.PSObject.Properties.Name -contains 'apikey') {
            if (-not $script:Secrets.wallhaven -and $saved.apikey) { $script:Secrets.wallhaven = [string]$saved.apikey }
            $migrateConfig = $true
            $migrateSecrets = $true
        }
        if ($saved.PSObject.Properties.Name -contains 'unsplashkey') {
            if (-not $script:Secrets.unsplash -and $saved.unsplashkey) { $script:Secrets.unsplash = [string]$saved.unsplashkey }
            $migrateConfig = $true
            $migrateSecrets = $true
        }
    }
    if ($migrateSecrets -or (-not $secretsLoaded -and ($script:Secrets.wallhaven -or $script:Secrets.unsplash))) { Save-Secrets }
    if ($migrateConfig) { Save-Config }

    $script:Recent = @()
    $recentMigrated = $false
    if (Test-Path -LiteralPath $script:StatePath) {
        try {
            $entries = @((Get-Content -LiteralPath $script:StatePath -Raw -Encoding UTF8 | ConvertFrom-Json).recent)
            $cacheNames = @(Get-ChildItem -LiteralPath $script:CacheDir -File | Select-Object -ExpandProperty Name)
            foreach ($entry in $entries) {
                $id = [string]$entry
                if (-not $id) { continue }
                if ($id.Contains(':')) {
                    $script:Recent += $id
                    continue
                }
                $providers = @()
                foreach ($provider in @('wallhaven', 'unsplash')) {
                    $pattern = '^{0}-{1}(?:-|\.|$)' -f $provider, [regex]::Escape($id)
                    if ($cacheNames | Where-Object { $_ -match $pattern } | Select-Object -First 1) { $providers += $provider }
                }
                if (-not $providers.Count) { $providers = @([string]$script:Config.source) }
                foreach ($provider in $providers) { $script:Recent += ('{0}:{1}' -f $provider, $id) }
                $recentMigrated = $true
            }
            $script:Recent = @($script:Recent | Select-Object -Unique | Select-Object -First 80)
        } catch {
            Write-AppLog ('State load failed; recent history was reset. ' + $_.Exception.Message)
            $script:Recent = @()
        }
    }
    if ($recentMigrated) { Save-RecentState }

    Get-ChildItem -LiteralPath $script:CacheDir -File -Filter '*.download' -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt [datetime]::Now.AddDays(-1) } |
        Remove-Item -Force -ErrorAction SilentlyContinue
}

function New-QueryString {
    param([System.Collections.IDictionary]$Parameters)
    $parts = foreach ($entry in $Parameters.GetEnumerator()) {
        if ($null -eq $entry.Value -or [string]$entry.Value -eq '') { continue }
        '{0}={1}' -f [uri]::EscapeDataString([string]$entry.Key), [uri]::EscapeDataString([string]$entry.Value)
    }
    return ($parts -join '&')
}

function Get-WallhavenRequest {
    param($Options, [ValidateSet('Search', 'Random')][string]$Mode = 'Search')
    $parameters = [ordered]@{
        categories = [string]$Options.category
        purity     = [string]$Options.purity
        sorting    = if ($Mode -eq 'Random') { 'random' } elseif ($Options.keyword) { 'relevance' } else { 'date_added' }
    }
    if ($Options.keyword) { $parameters.q = [string]$Options.keyword }
    if ($Options.minres) { $parameters.atleast = [string]$Options.minres }
    if ($Options.ratio) { $parameters.ratios = [string]$Options.ratio }
    $headers = @{ 'User-Agent' = 'WallpaperRotator/2.0' }
    if ($script:Secrets.wallhaven) { $headers['X-API-Key'] = $script:Secrets.wallhaven }
    return @{
        Provider = 'wallhaven'
        Uri      = 'https://wallhaven.cc/api/v1/search?' + (New-QueryString $parameters)
        Headers  = $headers
        Shape    = 'data'
        Mode     = $Mode
    }
}

function Get-UnsplashRequest {
    param($Options, [ValidateSet('Search', 'Random')][string]$Mode = 'Search')
    if (-not $script:Secrets.unsplash) { throw 'Unsplash needs an Access Key. Open API key to add one.' }
    $keyword = ([string]$Options.keyword).Trim()
    $color = [string]$Options.uscolor
    if ($color -and -not $keyword) { throw 'Unsplash color filtering needs a keyword. Enter a keyword or choose Any color.' }

    $headers = @{
        'User-Agent'    = 'WallpaperRotator/2.0'
        'Authorization' = 'Client-ID ' + $script:Secrets.unsplash
        'Accept-Version' = 'v1'
    }
    $useSearchEndpoint = ($Mode -eq 'Search' -and $keyword) -or ($Mode -eq 'Random' -and $color)
    if ($useSearchEndpoint) {
        $parameters = [ordered]@{
            query          = $keyword
            per_page       = 24
            orientation    = 'landscape'
            content_filter = [string]$Options.uscontent
            order_by       = 'relevant'
        }
        if ($color) { $parameters.color = $color }
        if ($Mode -eq 'Random') { $parameters.page = Get-Random -Minimum 1 -Maximum 4 }
        return @{
            Provider = 'unsplash'
            Uri      = 'https://api.unsplash.com/search/photos?' + (New-QueryString $parameters)
            Headers  = $headers
            Shape    = 'results'
            Mode     = $Mode
        }
    }

    $parameters = [ordered]@{
        count          = 24
        orientation    = 'landscape'
        content_filter = [string]$Options.uscontent
    }
    if ($keyword) { $parameters.query = $keyword }
    return @{
        Provider = 'unsplash'
        Uri      = 'https://api.unsplash.com/photos/random?' + (New-QueryString $parameters)
        Headers  = $headers
        Shape    = 'array'
        Mode     = $Mode
    }
}

function Get-SourceRequest {
    param($Options, [ValidateSet('Search', 'Random')][string]$Mode = 'Search')
    if ($Options.source -eq 'unsplash') { return Get-UnsplashRequest -Options $Options -Mode $Mode }
    return Get-WallhavenRequest -Options $Options -Mode $Mode
}

function ConvertFrom-WallhavenData {
    param($Data)
    foreach ($item in @($Data)) {
        if (-not $item.id) { continue }
        [pscustomobject]@{
            Key       = 'wallhaven:' + [string]$item.id
            Provider  = 'wallhaven'
            Id        = [string]$item.id
            Width     = [int]$item.dimension_x
            Height    = [int]$item.dimension_y
            PreviewUrl = [string]$item.thumbs.large
            ImageUrl  = [string]$item.path
            PageUrl   = [string]$item.url
            Author    = [string]$item.uploader.username
            TrackUrl  = ''
            FileSize  = [long]$item.file_size
        }
    }
}

function ConvertFrom-UnsplashData {
    param($Data)
    foreach ($item in @($Data)) {
        if (-not $item.id) { continue }
        [pscustomobject]@{
            Key       = 'unsplash:' + [string]$item.id
            Provider  = 'unsplash'
            Id        = [string]$item.id
            Width     = [int]$item.width
            Height    = [int]$item.height
            PreviewUrl = [string]$item.urls.small
            ImageUrl  = [string]$item.urls.raw
            PageUrl   = [string]$item.links.html
            Author    = [string]$item.user.name
            TrackUrl  = [string]$item.links.download_location
            FileSize  = 0
        }
    }
}

function Select-UnsplashResults {
    param($Items, $Options)
    $minimum = Get-Resolution ([string]$Options.minres)
    if (-not $minimum) { return @($Items) }
    return @($Items | Where-Object { $_.Width -ge $minimum.Width -and $_.Height -ge $minimum.Height })
}

function Get-DownloadInfo {
    param($Item, $Options)
    $safeId = [regex]::Replace([string]$Item.Id, '[^A-Za-z0-9_-]', '_')
    if ($Item.Provider -eq 'unsplash') {
        $size = [string]$Options.ussize
        $quality = [string]$Options.usquality
        $parameters = [ordered]@{ fm = 'jpg'; q = $quality }
        $variant = 'original'
        if ($size -ne '0') {
            $parameters.w = $size
            $parameters.fit = 'max'
            $variant = 'w' + $size + '-fitmax'
        }
        $separator = if ([string]$Item.ImageUrl -match '\?') { '&' } else { '?' }
        return @{
            Url      = [string]$Item.ImageUrl + $separator + (New-QueryString $parameters)
            FileName = 'unsplash-{0}-{1}-q{2}.jpg' -f $safeId, $variant, $quality
            Headers  = @{ 'User-Agent' = 'WallpaperRotator/2.0' }
        }
    }

    $fromUrl = [uri]$Item.ImageUrl
    $extension = [IO.Path]::GetExtension($fromUrl.AbsolutePath).ToLowerInvariant()
    if ($extension -notin @('.jpg', '.jpeg', '.png')) { $extension = '.jpg' }
    return @{
        Url      = [string]$Item.ImageUrl
        FileName = 'wallhaven-{0}{1}' -f $safeId, $extension
        Headers  = @{ 'User-Agent' = 'WallpaperRotator/2.0' }
    }
}

function Test-ImageFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    if ((Get-Item -LiteralPath $Path).Length -le 0) { return $false }
    Add-Type -AssemblyName System.Drawing
    $image = $null
    try {
        $image = [Drawing.Image]::FromFile($Path)
        return ($image.Width -gt 0 -and $image.Height -gt 0)
    } catch {
        return $false
    } finally {
        if ($image) { $image.Dispose() }
    }
}

function Format-TimeLeft {
    param([timespan]$Left)
    if ($Left -lt [timespan]::Zero) { $Left = [timespan]::Zero }
    if ($Left.TotalDays -ge 1) {
        return '{0}d {1:00}:{2:00}:{3:00}' -f $Left.Days, $Left.Hours, $Left.Minutes, $Left.Seconds
    }
    if ($Left.TotalHours -ge 1) {
        return '{0:00}:{1:00}:{2:00}' -f [math]::Floor($Left.TotalHours), $Left.Minutes, $Left.Seconds
    }
    return '{0:00}:{1:00}' -f $Left.Minutes, $Left.Seconds
}

function Clear-OldCache {
    param([string]$ExcludePath, [int]$MaxFiles = 60, [long]$MaxTotalBytes = 800MB)
    $files = @(Get-ChildItem -LiteralPath $script:CacheDir -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -ne '.download' } | Sort-Object LastWriteTime -Descending)
    $kept = 0
    $total = [long]0
    foreach ($file in $files) {
        $kept++
        $total += $file.Length
        if ($file.FullName -eq $ExcludePath) { continue }
        if ($kept -gt $MaxFiles -or $total -gt $MaxTotalBytes) {
            Remove-Item -LiteralPath $file.FullName -Force -ErrorAction SilentlyContinue
        }
    }
}

function Get-FriendlyRequestError {
    param($Exception, [string]$Provider)
    $status = $null
    $current = $Exception
    while ($current) {
        if ($current -is [Net.WebException] -and $current.Response) {
            $status = [int]$current.Response.StatusCode
            break
        }
        $current = $current.InnerException
    }
    if ($status -eq 401 -or $status -eq 403) { return "$Provider rejected the API key or denied access (HTTP $status)." }
    if ($status -eq 429) { return "$Provider rate limit reached (HTTP 429). Try again later." }
    $message = $Exception.Message
    if ($script:Secrets) {
        foreach ($value in $script:Secrets.Values) {
            if ($value) { $message = $message.Replace([string]$value, '[redacted]') }
        }
    }
    return $message
}

function Invoke-HttpBytesAsync {
    param(
        [string]$Uri,
        [hashtable]$Headers,
        [hashtable]$Context = @{},
        [int]$TimeoutSec,
        [scriptblock]$OnSuccess,
        [scriptblock]$OnError
    )
    Add-Type -AssemblyName System.Net.Http
    $client = [Net.Http.HttpClient]::new()
    $client.Timeout = [timespan]::FromSeconds($TimeoutSec)
    foreach ($entry in $Headers.GetEnumerator()) {
        [void]$client.DefaultRequestHeaders.TryAddWithoutValidation([string]$entry.Key, [string]$entry.Value)
    }
    try {
        $task = $client.GetByteArrayAsync($Uri)
        $scheduler = [Threading.Tasks.TaskScheduler]::FromCurrentSynchronizationContext()
    } catch {
        $client.Dispose()
        & $OnError $_.Exception $Context
        return
    }

    $continuationScript = {
        param($completed)
        $client.Dispose()
        if ($completed.IsFaulted) {
            $error = $completed.Exception.GetBaseException()
            try { & $OnError $error $Context } catch { Write-AppLog ('Request error callback failed. ' + $_.Exception.Message) }
            return
        }
        if ($completed.IsCanceled) {
            try { & $OnError ([timeoutexception]::new('The request timed out.')) $Context } catch { Write-AppLog $_.Exception.Message }
            return
        }
        try {
            & $OnSuccess $completed.Result $Context
        } catch {
            try { & $OnError $_.Exception $Context } catch { Write-AppLog ('Request callback failed. ' + $_.Exception.Message) }
        }
    }.GetNewClosure()
    $continuation = [Action[Threading.Tasks.Task[byte[]]]]$continuationScript
    [void]$task.ContinueWith($continuation, $scheduler)
}

function Invoke-JsonAsync {
    param(
        [string]$Uri,
        [hashtable]$Headers,
        [hashtable]$Context = @{},
        [int]$TimeoutSec = 25,
        [scriptblock]$OnSuccess,
        [scriptblock]$OnError
    )
    $success = {
        param($bytes, $context)
        $response = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
        & $OnSuccess $response $context
    }.GetNewClosure()
    Invoke-HttpBytesAsync -Uri $Uri -Headers $Headers -Context $Context -TimeoutSec $TimeoutSec -OnSuccess $success -OnError $OnError
}

function Invoke-TrackingAsync {
    param($Item)
    if ($Item.Provider -ne 'unsplash' -or -not $Item.TrackUrl) { return }
    $headers = @{
        'User-Agent'    = 'WallpaperRotator/2.0'
        'Authorization' = 'Client-ID ' + $script:Secrets.unsplash
        'Accept-Version' = 'v1'
    }
    Invoke-JsonAsync -Uri $Item.TrackUrl -Headers $headers -TimeoutSec 15 -OnSuccess {
        param($response)
    } -OnError {
        param($error)
        Write-AppLog ('Unsplash download tracking failed. ' + (Get-FriendlyRequestError $error 'Unsplash'))
    }
}
