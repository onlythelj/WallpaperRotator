$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Net.Http
[Windows.Forms.Application]::EnableVisualStyles()

. (Join-Path $PSScriptRoot 'WallpaperRotator.Core.ps1')

# Only one instance may own the timers, settings, and wallpaper downloads.
$createdNew = $false
$script:AppMutex = [Threading.Mutex]::new($true, 'Local\WallpaperRotator.SingleInstance', [ref]$createdNew)
if (-not $createdNew) {
    [Windows.Forms.MessageBox]::Show('Wallpaper Rotator is already running. Check the system tray.', 'Wallpaper Rotator', 'OK', 'Information') | Out-Null
    exit
}

try {
    Initialize-WallpaperCore -Root $PSScriptRoot
} catch {
    [Windows.Forms.MessageBox]::Show('Wallpaper Rotator could not start. ' + $_.Exception.Message, 'Wallpaper Rotator', 'OK', 'Error') | Out-Null
    $script:AppMutex.ReleaseMutex()
    $script:AppMutex.Dispose()
    exit
}

# Complete IDesktopWallpaper declaration through SetPosition. COM interface order matters.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

[StructLayout(LayoutKind.Sequential)]
public struct WallpaperRect
{
    public int Left;
    public int Top;
    public int Right;
    public int Bottom;
}

[ComImport, Guid("B92B56A9-8B55-4E14-9A89-0199BBB6F93B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IDesktopWallpaper
{
    void SetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string monitorID, [MarshalAs(UnmanagedType.LPWStr)] string wallpaper);
    void GetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string monitorID, [MarshalAs(UnmanagedType.LPWStr)] out string wallpaper);
    void GetMonitorDevicePathAt(uint monitorIndex, [MarshalAs(UnmanagedType.LPWStr)] out string monitorID);
    uint GetMonitorDevicePathCount();
    void GetMonitorRECT([MarshalAs(UnmanagedType.LPWStr)] string monitorID, out WallpaperRect displayRect);
    void SetBackgroundColor(uint color);
    uint GetBackgroundColor();
    void SetPosition(int position);
}

public static class DesktopWall
{
    static IDesktopWallpaper Get()
    {
        var type = Type.GetTypeFromCLSID(new Guid("C2CF3110-460E-4FC1-B9D0-8A1C0C9CC4BD"));
        return (IDesktopWallpaper)Activator.CreateInstance(type);
    }

    public static int SetAll(string path, int position)
    {
        var wallpaper = Get();
        try
        {
            uint count = wallpaper.GetMonitorDevicePathCount();
            if (count == 0) throw new InvalidOperationException("No active monitor was found.");
            if (position >= 0) wallpaper.SetPosition(position);
            for (uint index = 0; index < count; index++)
            {
                string id;
                wallpaper.GetMonitorDevicePathAt(index, out id);
                wallpaper.SetWallpaper(id, path);
            }
            return (int)count;
        }
        finally
        {
            Marshal.FinalReleaseComObject(wallpaper);
        }
    }
}
'@

$script:Exiting = $false
$script:IsSearching = $false
$script:IsApplying = $false
$script:SearchVersion = 0
$script:ThumbVersion = 0
$script:CurrentItems = @()
$script:AutoOn = [bool]$script:Config.auto
$script:NextAt = [datetime]::Now.AddMinutes([int]$script:Config.minutes)
$script:SourceCodes = @('wallhaven', 'unsplash')
$script:CatCodes = @('111', '100', '010', '001')
$script:PurityCodes = @('100', '110', '111')
$script:MinResCodes = @('', '1920x1080', '2560x1440', '3840x2160')
$script:RatioCodes = @('', '16x9', '16x10', '21x9')
$script:SizeCodes = @('0', '1920', '2560', '3840')
$script:QualCodes = @('75', '85', '100')
$script:ContentCodes = @('high', 'low')
$script:ColorCodes = @('', 'black_and_white', 'black', 'white', 'yellow', 'orange', 'red', 'purple', 'magenta', 'green', 'teal', 'blue')

$script:Colors = @{
    Window = [Drawing.Color]::FromArgb(20, 22, 27)
    Panel  = [Drawing.Color]::FromArgb(29, 32, 39)
    Card   = [Drawing.Color]::FromArgb(35, 39, 47)
    Image  = [Drawing.Color]::FromArgb(15, 17, 21)
    Text   = [Drawing.Color]::FromArgb(235, 237, 242)
    Muted  = [Drawing.Color]::FromArgb(158, 165, 179)
    Accent = [Drawing.Color]::FromArgb(76, 126, 255)
    Error  = [Drawing.Color]::FromArgb(88, 42, 48)
}

function New-DarkButton {
    param([string]$Text, [int]$Width = 90, [switch]$Primary)
    $button = New-Object Windows.Forms.Button
    $button.Text = $Text
    $button.Width = $Width
    $button.Height = 30
    $button.FlatStyle = 'Flat'
    $button.FlatAppearance.BorderSize = 0
    $button.BackColor = if ($Primary) { $script:Colors.Accent } else { [Drawing.Color]::FromArgb(50, 55, 65) }
    $button.ForeColor = $script:Colors.Text
    $button.FlatAppearance.MouseOverBackColor = if ($Primary) { [Drawing.Color]::FromArgb(94, 141, 255) } else { [Drawing.Color]::FromArgb(65, 72, 85) }
    $button.Cursor = 'Hand'
    $button.Margin = [Windows.Forms.Padding]::new(0, 0, 8, 0)
    return $button
}

function New-UiLabel {
    param([string]$Text)
    $label = New-Object Windows.Forms.Label
    $label.Text = $Text
    $label.AutoSize = $true
    $label.ForeColor = $script:Colors.Muted
    $label.Margin = [Windows.Forms.Padding]::new(0, 7, 7, 0)
    return $label
}

function New-ComboBox {
    param([int]$Width, [string[]]$Items)
    $combo = New-Object Windows.Forms.ComboBox
    $combo.DropDownStyle = 'DropDownList'
    $combo.Width = $Width
    $combo.Margin = [Windows.Forms.Padding]::new(0, 0, 8, 0)
    [void]$combo.Items.AddRange($Items)
    return $combo
}

function Set-ComboValue {
    param($Combo, [string[]]$Codes, [string]$Value, [int]$Fallback = 0)
    $index = [array]::IndexOf($Codes, $Value)
    if ($index -lt 0) { $index = $Fallback }
    $Combo.SelectedIndex = $index
}

function Enable-FlowDoubleBuffer {
    param($Control)
    $property = $Control.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance,NonPublic')
    if ($property) { $property.SetValue($Control, $true, $null) }
}

$form = New-Object Windows.Forms.Form
$form.Text = 'Wallpaper Rotator'
$form.ClientSize = [Drawing.Size]::new(1180, 760)
$form.MinimumSize = [Drawing.Size]::new(1060, 660)
$form.StartPosition = 'CenterScreen'
$form.BackColor = $script:Colors.Window
$form.ForeColor = $script:Colors.Text
$form.Font = [Drawing.Font]::new('Segoe UI', 9)

$header = New-Object Windows.Forms.Panel
$header.Dock = 'Top'
$header.Height = 62
$header.BackColor = $script:Colors.Panel

$title = New-Object Windows.Forms.Label
$title.Text = 'Wallpaper Rotator'
$title.Font = [Drawing.Font]::new('Segoe UI Semibold', 15)
$title.ForeColor = $script:Colors.Text
$title.AutoSize = $true
$title.Location = [Drawing.Point]::new(16, 8)

$lblCapabilities = New-Object Windows.Forms.Label
$lblCapabilities.AutoSize = $true
$lblCapabilities.ForeColor = $script:Colors.Muted
$lblCapabilities.Location = [Drawing.Point]::new(19, 39)
$lblCapabilities.Font = [Drawing.Font]::new('Segoe UI', 8)
[void]$header.Controls.Add($title)
[void]$header.Controls.Add($lblCapabilities)

$searchBar = New-Object Windows.Forms.FlowLayoutPanel
$searchBar.Dock = 'Top'
$searchBar.Height = 48
$searchBar.WrapContents = $false
$searchBar.AutoScroll = $true
$searchBar.BackColor = $script:Colors.Panel
$searchBar.Padding = [Windows.Forms.Padding]::new(16, 8, 8, 4)

$optionBar = New-Object Windows.Forms.FlowLayoutPanel
$optionBar.Dock = 'Top'
$optionBar.Height = 48
$optionBar.WrapContents = $false
$optionBar.AutoScroll = $true
$optionBar.BackColor = $script:Colors.Panel
$optionBar.Padding = [Windows.Forms.Padding]::new(16, 5, 8, 4)

$txtQuery = New-Object Windows.Forms.TextBox
$txtQuery.Width = 210
$txtQuery.Text = [string]$script:Config.keyword
$txtQuery.Margin = [Windows.Forms.Padding]::new(0, 3, 10, 0)

$cmbSource = New-ComboBox 118 @('Wallhaven', 'Unsplash')
Set-ComboValue $cmbSource $script:SourceCodes ([string]$script:Config.source)
$cmbCat = New-ComboBox 100 @('Any category', 'General', 'Anime', 'People')
Set-ComboValue $cmbCat $script:CatCodes ([string]$script:Config.category)
$cmbPurity = New-ComboBox 132 @('SFW', 'SFW + Sketchy', 'All (NSFW)')
Set-ComboValue $cmbPurity $script:PurityCodes ([string]$script:Config.purity)
$cmbUsColor = New-ComboBox 130 @('Any color', 'Black & white', 'Black', 'White', 'Yellow', 'Orange', 'Red', 'Purple', 'Magenta', 'Green', 'Teal', 'Blue')
Set-ComboValue $cmbUsColor $script:ColorCodes ([string]$script:Config.uscolor)
$cmbUsContent = New-ComboBox 126 @('Content: High', 'Content: Low')
Set-ComboValue $cmbUsContent $script:ContentCodes ([string]$script:Config.uscontent)

$btnSearch = New-DarkButton 'Search' 78 -Primary
$btnRandom = New-DarkButton 'Random batch' 106
$btnSearch.Margin.Top = 0
$btnRandom.Margin.Top = 0
$searchBar.Controls.AddRange(@(
    (New-UiLabel 'Keyword'), $txtQuery, $cmbSource, $cmbCat, $cmbPurity,
    $cmbUsColor, $cmbUsContent, $btnSearch, $btnRandom
))

$cmbMinRes = New-ComboBox 136 @('Min: Any', 'Min: 1080p', 'Min: 1440p', 'Min: 4K')
Set-ComboValue $cmbMinRes $script:MinResCodes ([string]$script:Config.minres)
$cmbRatio = New-ComboBox 102 @('Any ratio', '16:9', '16:10', '21:9')
Set-ComboValue $cmbRatio $script:RatioCodes ([string]$script:Config.ratio)
$cmbUsSize = New-ComboBox 146 @('Original size', '1920 px wide', '2560 px wide', '3840 px wide')
Set-ComboValue $cmbUsSize $script:SizeCodes ([string]$script:Config.ussize)
$cmbUsQual = New-ComboBox 112 @('Quality: 75', 'Quality: 85', 'Quality: 100')
Set-ComboValue $cmbUsQual $script:QualCodes ([string]$script:Config.usquality)

$numMin = New-Object Windows.Forms.NumericUpDown
$numMin.Minimum = 1
$numMin.Maximum = 1440
$numMin.Width = 58
$numMin.Value = [decimal][int]$script:Config.minutes
$numMin.Margin = [Windows.Forms.Padding]::new(0, 0, 5, 0)
$btnApply = New-DarkButton 'Apply' 62
$btnNext = New-DarkButton 'Next now' 82
$btnKey = New-DarkButton 'API key' 72
$chkAuto = New-Object Windows.Forms.CheckBox
$chkAuto.Text = 'Auto rotate'
$chkAuto.AutoSize = $true
$chkAuto.Checked = $script:AutoOn
$chkAuto.ForeColor = $script:Colors.Text
$chkAuto.Margin = [Windows.Forms.Padding]::new(3, 7, 4, 0)
$optionBar.Controls.AddRange(@(
    $cmbMinRes, $cmbRatio, $cmbUsSize, $cmbUsQual, (New-UiLabel 'Rotate every'),
    $numMin, (New-UiLabel 'min'), $btnApply, $btnNext, $btnKey, $chkAuto
))

$flow = New-Object Windows.Forms.FlowLayoutPanel
$flow.Dock = 'Fill'
$flow.AutoScroll = $true
$flow.BackColor = $script:Colors.Window
$flow.Padding = [Windows.Forms.Padding]::new(10)
Enable-FlowDoubleBuffer $flow

$status = New-Object Windows.Forms.StatusStrip
$status.SizingGrip = $false
$status.BackColor = $script:Colors.Panel
$lblState = New-Object Windows.Forms.ToolStripStatusLabel
$lblState.Text = 'Ready'
$lblState.Spring = $true
$lblState.TextAlign = 'MiddleLeft'
$lblState.ForeColor = $script:Colors.Text
$progress = New-Object Windows.Forms.ToolStripProgressBar
$progress.Style = 'Marquee'
$progress.MarqueeAnimationSpeed = 25
$progress.Width = 90
$progress.Visible = $false
$lblNext = New-Object Windows.Forms.ToolStripStatusLabel
$lblNext.ForeColor = $script:Colors.Muted
[void]$status.Items.Add($lblState)
[void]$status.Items.Add($progress)
[void]$status.Items.Add($lblNext)

$form.Controls.Add($flow)
$form.Controls.Add($optionBar)
$form.Controls.Add($searchBar)
$form.Controls.Add($header)
$form.Controls.Add($status)

$tips = New-Object Windows.Forms.ToolTip
$tips.SetToolTip($cmbMinRes, 'Wallhaven filters on the website. Unsplash filters returned photos locally.')
$tips.SetToolTip($cmbRatio, 'Wallhaven aspect-ratio filter. Unsplash uses landscape orientation.')
$tips.SetToolTip($cmbUsSize, 'Unsplash output width. fit=max never enlarges a smaller original.')
$tips.SetToolTip($cmbUsQual, 'Unsplash JPEG compression quality, not a photographic-quality filter.')
$tips.SetToolTip($cmbUsColor, 'Unsplash color filtering requires a keyword.')
$tips.SetToolTip($txtQuery, 'Enter a tag or keyword. Press Enter to search.')

$autoTimer = New-Object Windows.Forms.Timer
$autoTimer.Interval = [int]$script:Config.minutes * 60000
$tickTimer = New-Object Windows.Forms.Timer
$tickTimer.Interval = 1000

$tray = New-Object Windows.Forms.NotifyIcon
$tray.Icon = [Drawing.SystemIcons]::Application
$tray.Text = 'Wallpaper Rotator'
$tray.Visible = $true
$menu = New-Object Windows.Forms.ContextMenuStrip
$miShow = $menu.Items.Add('Open')
$miNext = $menu.Items.Add('Next wallpaper')
$miPause = $menu.Items.Add('Stop auto rotate')
$miExit = $menu.Items.Add('Exit')
$tray.ContextMenuStrip = $menu
if (-not $script:AutoOn) { $miPause.Text = 'Start auto rotate' }

function Update-InteractionState {
    $busy = $script:IsSearching -or $script:IsApplying
    foreach ($control in @($btnSearch, $btnRandom, $btnNext, $btnApply, $btnKey, $cmbSource)) {
        $control.Enabled = -not $busy
    }
    $miNext.Enabled = -not $busy
    $flow.Enabled = -not $busy
    $progress.Visible = $busy
}

function Update-ProviderUi {
    $wallhaven = $script:SourceCodes[$cmbSource.SelectedIndex] -eq 'wallhaven'
    $cmbCat.Visible = $wallhaven
    $cmbPurity.Visible = $wallhaven
    $cmbRatio.Visible = $wallhaven
    $cmbUsColor.Visible = -not $wallhaven
    $cmbUsContent.Visible = -not $wallhaven
    $cmbUsSize.Visible = -not $wallhaven
    $cmbUsQual.Visible = -not $wallhaven
    if ($wallhaven) {
        $lblCapabilities.Text = 'Wallhaven  ·  Website-side resolution and ratio filters  ·  Original image downloads'
        $form.Text = 'Wallpaper Rotator — Wallhaven'
    } else {
        $lblCapabilities.Text = 'Unsplash  ·  Keyword and color search  ·  Local minimum-resolution filter  ·  Resizable downloads'
        $form.Text = 'Wallpaper Rotator — Unsplash'
    }
}

function Save-UiConfig {
    $script:Config.keyword = $txtQuery.Text.Trim()
    $script:Config.source = $script:SourceCodes[$cmbSource.SelectedIndex]
    $script:Config.category = $script:CatCodes[$cmbCat.SelectedIndex]
    $script:Config.purity = $script:PurityCodes[$cmbPurity.SelectedIndex]
    $script:Config.minres = $script:MinResCodes[$cmbMinRes.SelectedIndex]
    $script:Config.ratio = $script:RatioCodes[$cmbRatio.SelectedIndex]
    $script:Config.ussize = $script:SizeCodes[$cmbUsSize.SelectedIndex]
    $script:Config.usquality = $script:QualCodes[$cmbUsQual.SelectedIndex]
    $script:Config.uscontent = $script:ContentCodes[$cmbUsContent.SelectedIndex]
    $script:Config.uscolor = $script:ColorCodes[$cmbUsColor.SelectedIndex]
    $script:Config.minutes = [int]$numMin.Value
    $script:Config.auto = [bool]$chkAuto.Checked
    Save-Config
}

function Reset-AutoClock {
    $script:NextAt = [datetime]::Now.AddMinutes([int]$script:Config.minutes)
    $autoTimer.Stop()
    $autoTimer.Interval = [int]$script:Config.minutes * 60000
    if ($script:AutoOn -and -not $script:Exiting) { $autoTimer.Start() }
}

function Clear-Grid {
    $script:ThumbVersion++
    foreach ($holder in @($flow.Controls)) {
        foreach ($control in @($holder.Controls)) {
            if ($control -is [Windows.Forms.PictureBox] -and $control.Image) {
                $control.Image.Dispose()
                $control.Image = $null
            }
        }
        $holder.Dispose()
    }
    $flow.Controls.Clear()
}

function Add-ThumbItem {
    param($Item)
    $version = $script:ThumbVersion
    $holder = New-Object Windows.Forms.Panel
    $holder.Size = [Drawing.Size]::new(282, 194)
    $holder.Margin = [Windows.Forms.Padding]::new(6)
    $holder.BackColor = $script:Colors.Card
    $holder.Cursor = 'Hand'
    $holder.Tag = $Item

    $pic = New-Object Windows.Forms.PictureBox
    $pic.Size = [Drawing.Size]::new(274, 150)
    $pic.Location = [Drawing.Point]::new(4, 4)
    $pic.SizeMode = 'Zoom'
    $pic.BackColor = $script:Colors.Image
    $pic.Cursor = 'Hand'
    $pic.Tag = $Item

    $caption = New-Object Windows.Forms.Label
    $sourceText = if ($Item.Provider -eq 'unsplash' -and $Item.Author) { $Item.Author } else { $Item.Id }
    $caption.Text = '{0} × {1}  ·  {2}' -f $Item.Width, $Item.Height, $sourceText
    $caption.Size = [Drawing.Size]::new(274, 32)
    $caption.Location = [Drawing.Point]::new(6, 158)
    $caption.ForeColor = $script:Colors.Muted
    $caption.Cursor = 'Hand'
    $caption.Tag = $Item

    $handler = {
        param($sender, $eventArgs)
        if (-not $script:IsSearching -and -not $script:IsApplying) { Start-WallpaperApply -Item $sender.Tag -IsAuto $false }
    }
    $holder.add_Click($handler)
    $pic.add_Click($handler)
    $caption.add_Click($handler)
    $tips.SetToolTip($pic, 'Click to download and apply this wallpaper.')
    $tips.SetToolTip($caption, $Item.PageUrl)

    [void]$holder.Controls.Add($pic)
    [void]$holder.Controls.Add($caption)
    [void]$flow.Controls.Add($holder)

    $asyncContext = @{ Version = $version; Pic = $pic; Tips = $tips }
    Invoke-HttpBytesAsync -Uri $Item.PreviewUrl -Headers @{ 'User-Agent' = 'WallpaperRotator/2.0' } -Context $asyncContext -TimeoutSec 20 -OnSuccess {
        param($bytes, $context)
        $version = $context.Version
        $pic = $context.Pic
        $tips = $context.Tips
        if ($script:Exiting -or $version -ne $script:ThumbVersion -or $pic.IsDisposed) { return }
        $stream = $null
        $image = $null
        try {
            $stream = [IO.MemoryStream]::new($bytes, $false)
            $image = [Drawing.Image]::FromStream($stream)
            $bitmap = [Drawing.Bitmap]::new($image)
            if ($pic.Image) { $pic.Image.Dispose() }
            $pic.Image = $bitmap
        } finally {
            if ($image) { $image.Dispose() }
            if ($stream) { $stream.Dispose() }
        }
    } -OnError {
        param($error, $context)
        $version = $context.Version
        $pic = $context.Pic
        $tips = $context.Tips
        if (-not $pic.IsDisposed -and $version -eq $script:ThumbVersion) {
            $pic.BackColor = $script:Colors.Error
            $tips.SetToolTip($pic, 'Thumbnail could not be loaded. The full image can still be applied.')
        }
    }
}

function Complete-WallpaperApply {
    param($Item, $File, [bool]$IsAuto)
    try {
        $monitorCount = [DesktopWall]::SetAll($File, [int]$script:Config.position)
        $script:Recent = @(@($Item.Key) + $script:Recent | Select-Object -Unique | Select-Object -First 80)
        Save-RecentState
        Invoke-TrackingAsync $Item
        Clear-OldCache -ExcludePath $File
        if ($Item.Provider -eq 'unsplash') {
            $lblState.Text = 'Wallpaper set: {0} × {1} · Photo by {2} on Unsplash · {3} monitor(s)' -f $Item.Width, $Item.Height, $Item.Author, $monitorCount
        } else {
            $lblState.Text = 'Wallpaper set: {0} · {1} × {2} · {3} monitor(s)' -f $Item.Id, $Item.Width, $Item.Height, $monitorCount
        }
    } catch {
        Write-AppLog ('Wallpaper apply failed. ' + $_.Exception.Message)
        $lblState.Text = 'Failed to set wallpaper: ' + $_.Exception.Message
    } finally {
        $script:IsApplying = $false
        Update-InteractionState
        Reset-AutoClock
    }
}

function Fail-WallpaperApply {
    param($Item, $Error, [bool]$IsAuto, [string]$TempFile)
    if ($TempFile -and (Test-Path -LiteralPath $TempFile)) { Remove-Item -LiteralPath $TempFile -Force -ErrorAction SilentlyContinue }
    $message = Get-FriendlyRequestError $Error $Item.Provider
    Write-AppLog ('Wallpaper download failed. ' + $message)
    $prefix = if ($IsAuto) { 'Auto rotate failed' } else { 'Download failed' }
    $lblState.Text = $prefix + ': ' + $message
    $script:IsApplying = $false
    Update-InteractionState
    Reset-AutoClock
}

function Start-WallpaperApply {
    param($Item, [bool]$IsAuto)
    if ($script:IsApplying -or $script:Exiting) { return }
    $script:IsApplying = $true
    Update-InteractionState
    $autoTimer.Stop()
    $info = Get-DownloadInfo -Item $Item -Options $script:Config
    $file = Join-Path $script:CacheDir $info.FileName
    $temp = ''

    if (Test-ImageFile $file) {
        (Get-Item -LiteralPath $file).LastWriteTime = [datetime]::Now
        Complete-WallpaperApply -Item $Item -File $file -IsAuto $IsAuto
        return
    }
    if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }

    $temp = '{0}.{1}.download' -f $file, [guid]::NewGuid().ToString('N')
    $lblState.Text = 'Downloading {0} ({1} × {2})…' -f $Item.Id, $Item.Width, $Item.Height
    $asyncContext = @{ Item = $Item; File = $file; Temp = $temp; IsAuto = $IsAuto }
    Invoke-HttpBytesAsync -Uri $info.Url -Headers $info.Headers -Context $asyncContext -TimeoutSec 90 -OnSuccess {
        param($bytes, $context)
        $Item = $context.Item
        $file = $context.File
        $temp = $context.Temp
        $IsAuto = $context.IsAuto
        if ($script:Exiting) { return }
        try {
            [IO.File]::WriteAllBytes($temp, $bytes)
            if (-not (Test-ImageFile $temp)) { throw 'The downloaded data is not a readable image.' }
            Move-Item -LiteralPath $temp -Destination $file -Force
            Complete-WallpaperApply -Item $Item -File $file -IsAuto $IsAuto
        } catch {
            Fail-WallpaperApply -Item $Item -Error $_.Exception -IsAuto $IsAuto -TempFile $temp
        }
    } -OnError {
        param($error, $context)
        $Item = $context.Item
        $temp = $context.Temp
        $IsAuto = $context.IsAuto
        if ($script:Exiting) { return }
        Fail-WallpaperApply -Item $Item -Error $error -IsAuto $IsAuto -TempFile $temp
    }
}

function Start-Search {
    param([ValidateSet('Search', 'Random')][string]$Mode = 'Search', [switch]$ForAuto)
    if ($script:IsSearching -or $script:IsApplying -or $script:Exiting) {
        if ($ForAuto) { Reset-AutoClock }
        return
    }
    try {
        Save-UiConfig
        if ($script:Config.source -eq 'wallhaven' -and ([string]$script:Config.purity).EndsWith('1') -and -not $script:Secrets.wallhaven) {
            throw 'NSFW results need a Wallhaven API key. Open API key or choose SFW / SFW + Sketchy.'
        }
        $request = Get-SourceRequest -Options $script:Config -Mode $Mode
    } catch {
        $lblState.Text = $_.Exception.Message
        if ($ForAuto) { Reset-AutoClock }
        return
    }

    $script:IsSearching = $true
    $script:SearchVersion++
    $version = $script:SearchVersion
    Update-InteractionState
    $prefix = if ($ForAuto) { 'Auto rotate' } elseif ($Mode -eq 'Random') { 'Random batch' } else { 'Search' }
    $lblState.Text = $prefix + ': contacting ' + $request.Provider + '…'

    $asyncContext = @{ Request = $request; Version = $version; Prefix = $prefix; ForAuto = [bool]$ForAuto }
    Invoke-JsonAsync -Uri $request.Uri -Headers $request.Headers -Context $asyncContext -TimeoutSec 25 -OnSuccess {
        param($response, $context)
        $request = $context.Request
        $version = $context.Version
        $prefix = $context.Prefix
        $ForAuto = $context.ForAuto
        if ($script:Exiting -or $version -ne $script:SearchVersion) { return }
        try {
            if ($request.Provider -eq 'wallhaven') {
                $items = @(ConvertFrom-WallhavenData $response.data)
            } else {
                $data = if ($request.Shape -eq 'results') { $response.results } else { @($response) }
                $items = @(ConvertFrom-UnsplashData $data)
                $beforeFilter = $items.Count
                $items = @(Select-UnsplashResults -Items $items -Options $script:Config)
            }

            if ($ForAuto) {
                $script:IsSearching = $false
                Update-InteractionState
                if (-not $items.Count) { throw 'No photos matched the current filters.' }
                $fresh = @($items | Where-Object { $script:Recent -notcontains $_.Key })
                if (-not $fresh.Count) { $fresh = $items }
                $pick = @($fresh) | Get-Random
                Start-WallpaperApply -Item $pick -IsAuto $true
                return
            }

            Clear-Grid
            $script:CurrentItems = $items
            foreach ($item in $items) { Add-ThumbItem $item }
            if (-not $items.Count) {
                $lblState.Text = 'No results matched the current filters.'
            } else {
                $filterNote = ''
                if ($request.Provider -eq 'unsplash' -and $beforeFilter -ne $items.Count) {
                    $filterNote = ' · {0} of {1} passed the local resolution filter' -f $items.Count, $beforeFilter
                }
                $lblState.Text = '{0} results · {1}{2} · click a thumbnail to apply' -f $items.Count, $request.Provider, $filterNote
            }
        } catch {
            Write-AppLog ('Search processing failed. ' + $_.Exception.Message)
            $lblState.Text = $prefix + ' failed: ' + $_.Exception.Message
            if ($ForAuto) { Reset-AutoClock }
        } finally {
            if ($script:IsSearching) {
                $script:IsSearching = $false
                Update-InteractionState
            }
        }
    } -OnError {
        param($error, $context)
        $request = $context.Request
        $version = $context.Version
        $prefix = $context.Prefix
        $ForAuto = $context.ForAuto
        if ($script:Exiting -or $version -ne $script:SearchVersion) { return }
        $message = Get-FriendlyRequestError $error $request.Provider
        Write-AppLog ('Search failed. ' + $message)
        $lblState.Text = $prefix + ' failed: ' + $message
        $script:IsSearching = $false
        Update-InteractionState
        if ($ForAuto) { Reset-AutoClock }
    }
}

function Invoke-AutoRotate {
    Start-Search -Mode Random -ForAuto
}

function Show-ApiKeyDialog {
    $provider = $script:SourceCodes[$cmbSource.SelectedIndex]
    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = if ($provider -eq 'unsplash') { 'Unsplash Access Key' } else { 'Wallhaven API Key' }
    $dialog.ClientSize = [Drawing.Size]::new(520, 170)
    $dialog.StartPosition = 'CenterParent'
    $dialog.FormBorderStyle = 'FixedDialog'
    $dialog.MaximizeBox = $false
    $dialog.MinimizeBox = $false
    $dialog.BackColor = $script:Colors.Panel
    $dialog.ForeColor = $script:Colors.Text

    $label = New-Object Windows.Forms.Label
    $label.Size = [Drawing.Size]::new(480, 48)
    $label.Location = [Drawing.Point]::new(18, 14)
    $label.ForeColor = $script:Colors.Text
    $label.Text = if ($provider -eq 'unsplash') {
        'Enter your Unsplash Access Key. The existing key is never displayed.' + "`n" + 'Leave blank to keep it. Keys are encrypted for this Windows user.'
    } else {
        'Enter your Wallhaven API key. The existing key is never displayed.' + "`n" + 'Leave blank to keep it. Keys are encrypted for this Windows user.'
    }
    $text = New-Object Windows.Forms.TextBox
    $text.Location = [Drawing.Point]::new(20, 70)
    $text.Width = 480
    $text.UseSystemPasswordChar = $true
    $save = New-DarkButton 'Save key' 90 -Primary
    $save.Location = [Drawing.Point]::new(216, 116)
    $clear = New-DarkButton 'Clear key' 90
    $clear.Location = [Drawing.Point]::new(314, 116)
    $cancel = New-DarkButton 'Cancel' 82
    $cancel.Location = [Drawing.Point]::new(412, 116)
    $save.DialogResult = 'OK'
    $clear.DialogResult = 'Yes'
    $cancel.DialogResult = 'Cancel'
    $dialog.AcceptButton = $save
    $dialog.CancelButton = $cancel
    [void]$dialog.Controls.Add($label)
    [void]$dialog.Controls.Add($text)
    [void]$dialog.Controls.Add($save)
    [void]$dialog.Controls.Add($clear)
    [void]$dialog.Controls.Add($cancel)
    $result = $dialog.ShowDialog($form)
    if ($result -eq 'Yes') {
        $script:Secrets[$provider] = ''
        Save-Secrets
        $lblState.Text = "$provider API key cleared."
    } elseif ($result -eq 'OK' -and $text.Text.Trim()) {
        $script:Secrets[$provider] = $text.Text.Trim()
        Save-Secrets
        $lblState.Text = "$provider API key encrypted and saved."
    }
    $dialog.Dispose()
}

$btnSearch.add_Click({ Start-Search -Mode Search })
$btnRandom.add_Click({ Start-Search -Mode Random })
$btnNext.add_Click({ Invoke-AutoRotate })
$miNext.add_Click({ Invoke-AutoRotate })
$btnApply.add_Click({
    try {
        Save-UiConfig
        $script:AutoOn = [bool]$chkAuto.Checked
        Reset-AutoClock
        $lblState.Text = 'Interval set to {0} minute(s).' -f $script:Config.minutes
    } catch { $lblState.Text = 'Settings could not be saved: ' + $_.Exception.Message }
})
$btnKey.add_Click({
    try { Show-ApiKeyDialog } catch { $lblState.Text = 'Key could not be saved: ' + $_.Exception.Message }
})
$txtQuery.add_KeyDown({
    param($sender, $eventArgs)
    if ($eventArgs.KeyCode -eq 'Enter') {
        $eventArgs.SuppressKeyPress = $true
        Start-Search -Mode Search
    }
})
$cmbSource.add_SelectedIndexChanged({
    Save-UiConfig
    Update-ProviderUi
    Start-Search -Mode Search
})
foreach ($combo in @($cmbUsSize, $cmbUsQual)) {
    $combo.add_SelectedIndexChanged({
        Save-UiConfig
        $lblState.Text = 'Unsplash output settings saved. New downloads will use this variant.'
    })
}
$chkAuto.add_CheckedChanged({
    $script:AutoOn = [bool]$chkAuto.Checked
    $script:Config.auto = $script:AutoOn
    Save-UiConfig
    $miPause.Text = if ($script:AutoOn) { 'Stop auto rotate' } else { 'Start auto rotate' }
    Reset-AutoClock
})
$miPause.add_Click({
    $chkAuto.Checked = -not $chkAuto.Checked
})
$miShow.add_Click({ $form.Show(); $form.WindowState = 'Normal'; $form.Activate() })
$tray.add_DoubleClick({ $form.Show(); $form.WindowState = 'Normal'; $form.Activate() })
$miExit.add_Click({
    $script:Exiting = $true
    $script:SearchVersion++
    $script:ThumbVersion++
    $autoTimer.Stop()
    $tickTimer.Stop()
    $tray.Visible = $false
    $form.Close()
})
$autoTimer.add_Tick({ Invoke-AutoRotate })
$tickTimer.add_Tick({
    if (-not $script:AutoOn) {
        $lblNext.Text = 'Auto rotate paused'
    } else {
        $lblNext.Text = 'Next auto change in ' + (Format-TimeLeft ($script:NextAt - [datetime]::Now))
    }
})
$form.add_Shown({
    $workingArea = [Windows.Forms.Screen]::FromControl($form).WorkingArea
    $form.Width = [math]::Min($form.Width, [int]($workingArea.Width * 0.92))
    $form.Height = [math]::Min($form.Height, [int]($workingArea.Height * 0.90))
    $form.Location = [Drawing.Point]::new(
        $workingArea.Left + [int](($workingArea.Width - $form.Width) / 2),
        $workingArea.Top + [int](($workingArea.Height - $form.Height) / 2)
    )
    Update-ProviderUi
    Start-Search -Mode Search
})
$form.add_FormClosing({
    param($sender, $eventArgs)
    if (-not $script:Exiting) {
        $eventArgs.Cancel = $true
        $form.Hide()
        $tray.ShowBalloonTip(1500, 'Wallpaper Rotator', 'Still running in the tray.', 'None')
    }
})

Update-ProviderUi
Reset-AutoClock
$tickTimer.Start()
[Windows.Forms.Application]::Run($form)

$autoTimer.Dispose()
$tickTimer.Dispose()
$tray.Dispose()
$menu.Dispose()
$tips.Dispose()
$form.Dispose()
$script:AppMutex.ReleaseMutex()
$script:AppMutex.Dispose()
