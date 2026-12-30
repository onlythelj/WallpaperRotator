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
    }
    Write-AtomicTextFile -Path $script:SecretsPath -Content ($payload | ConvertTo-Json)
}

function Save-RecentState {
    Write-AtomicTextFile -Path $script:StatePath -Content (@{ recent = $script:Recent } | ConvertTo-Json -Depth 3)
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
        keyword  = ''
        category = '111'
        purity   = '100'
        minutes  = 30
        position = 4
        auto     = $true
        minres   = '1920x1080'
        ratio    = '16x9'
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

    if ($script:Config.category -notin @('111', '100', '010', '001')) { $script:Config.category = '111' }
    if ($script:Config.purity -notin @('100', '110', '111')) { $script:Config.purity = '100' }
    if ($script:Config.minres -notin @('', '1920x1080', '2560x1440', '3840x2160')) { $script:Config.minres = '1920x1080' }
    if ($script:Config.ratio -notin @('', '16x9', '16x10', '21x9')) { $script:Config.ratio = '16x9' }
    try { $script:Config.minutes = [math]::Min(1440, [math]::Max(1, [int]$script:Config.minutes)) } catch { $script:Config.minutes = 30 }
    try { $script:Config.position = [math]::Min(5, [math]::Max(0, [int]$script:Config.position)) } catch { $script:Config.position = 4 }
    $parsedAuto = $true
    if (-not [bool]::TryParse([string]$script:Config.auto, [ref]$parsedAuto)) { $parsedAuto = $true }
    $script:Config.auto = $parsedAuto
    $script:Config.keyword = ([string]$script:Config.keyword).Trim()

    $script:Secrets = @{ wallhaven = '' }
    $secretsLoaded = $false
    if (Test-Path -LiteralPath $script:SecretsPath) {
        try {
            $stored = Get-Content -LiteralPath $script:SecretsPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $script:Secrets.wallhaven = Unprotect-ApiKey ([string]$stored.wallhaven)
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
        # A leftover plaintext Unsplash key is dropped when the config is rewritten.
        if ($saved.PSObject.Properties.Name -contains 'unsplashkey') { $migrateConfig = $true }
    }
    if ($migrateSecrets -or (-not $secretsLoaded -and $script:Secrets.wallhaven)) { Save-Secrets }
    if ($migrateConfig) { Save-Config }

    $script:Recent = @()
    $recentMigrated = $false
    if (Test-Path -LiteralPath $script:StatePath) {
        try {
            $entries = @((Get-Content -LiteralPath $script:StatePath -Raw -Encoding UTF8 | ConvertFrom-Json).recent)
            foreach ($entry in $entries) {
                $id = [string]$entry
                if (-not $id) { continue }
                if ($id.Contains(':')) {
                    if ($id.StartsWith('wallhaven:')) { $script:Recent += $id } else { $recentMigrated = $true }
                    continue
                }
                $script:Recent += ('wallhaven:{0}' -f $id)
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
        Uri      = 'https://wallhaven.cc/api/v1/search?' + (New-QueryString $parameters)
        Headers  = $headers
    }
}

function ConvertFrom-WallhavenData {
    param($Data)
    foreach ($item in @($Data)) {
        if (-not $item.id) { continue }
        [pscustomobject]@{
            Key        = 'wallhaven:' + [string]$item.id
            Id         = [string]$item.id
            Width      = [int]$item.dimension_x
            Height     = [int]$item.dimension_y
            PreviewUrl = [string]$item.thumbs.large
            ImageUrl   = [string]$item.path
            PageUrl    = [string]$item.url
            FileSize   = [long]$item.file_size
        }
    }
}

function Get-DownloadInfo {
    param($Item)
    $safeId = [regex]::Replace([string]$Item.Id, '[^A-Za-z0-9_-]', '_')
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
