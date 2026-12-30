param([switch]$SmokeTest)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Net.Http
[Windows.Forms.Application]::EnableVisualStyles()

. (Join-Path $PSScriptRoot 'WallpaperRotator.Core.ps1')

# Only one instance may own the timers, settings, and wallpaper downloads.
$createdNew = $false
$mutexName = if ($SmokeTest) { 'Local\WallpaperRotator.SingleInstance.Smoke' } else { 'Local\WallpaperRotator.SingleInstance' }
$script:AppMutex = [Threading.Mutex]::new($true, $mutexName, [ref]$createdNew)
if (-not $createdNew) {
    if (-not $SmokeTest) {
        [Windows.Forms.MessageBox]::Show('Wallpaper Rotator is already running. Check the system tray.', 'Wallpaper Rotator', 'OK', 'Information') | Out-Null
    }
    exit 1
}

function Stop-Startup {
    param([string]$Message)
    if ($SmokeTest) {
        [Console]::Out.WriteLine('SMOKE_FAIL ' + $Message)
    } else {
        [Windows.Forms.MessageBox]::Show($Message, 'Wallpaper Rotator', 'OK', 'Error') | Out-Null
    }
    $script:AppMutex.ReleaseMutex()
    $script:AppMutex.Dispose()
    exit 1
}

try {
    Initialize-WallpaperCore -Root $PSScriptRoot
} catch {
    Stop-Startup ('Wallpaper Rotator could not start. ' + $_.Exception.Message)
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

# Frameless window: keeps taskbar label and edge resizing, drops the native title bar.
Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public class FramelessForm : Form
{
    private const int WM_NCHITTEST = 0x0084;
    private const int WM_GETMINMAXINFO = 0x0024;
    private const int HTCLIENT = 1;
    private const int HTLEFT = 10;
    private const int HTRIGHT = 11;
    private const int HTTOP = 12;
    private const int HTTOPLEFT = 13;
    private const int HTTOPRIGHT = 14;
    private const int HTBOTTOM = 15;
    private const int HTBOTTOMLEFT = 16;
    private const int HTBOTTOMRIGHT = 17;
    private const uint MONITOR_DEFAULTTONEAREST = 2;

    [StructLayout(LayoutKind.Sequential)]
    private struct POINT { public int X; public int Y; }

    [StructLayout(LayoutKind.Sequential)]
    private struct MINMAXINFO
    {
        public POINT ptReserved;
        public POINT ptMaxSize;
        public POINT ptMaxPosition;
        public POINT ptMinTrackSize;
        public POINT ptMaxTrackSize;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct RECT { public int Left; public int Top; public int Right; public int Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    private struct MONITORINFO
    {
        public int cbSize;
        public RECT rcMonitor;
        public RECT rcWork;
        public int dwFlags;
    }

    [DllImport("user32.dll")]
    private static extern IntPtr MonitorFromWindow(IntPtr handle, uint flags);

    [DllImport("user32.dll")]
    private static extern bool GetMonitorInfo(IntPtr monitor, ref MONITORINFO info);

    public int ResizeBorder { get; set; }

    public FramelessForm()
    {
        ResizeBorder = 6;
        FormBorderStyle = FormBorderStyle.None;
        Padding = Padding.Empty;
    }

    protected override CreateParams CreateParams
    {
        get
        {
            CreateParams cp = base.CreateParams;
            // Without these styles a borderless window cannot be minimized by clicking
            // its active taskbar button, and the taskbar treats it as non-minimizable.
            cp.Style |= 0x00010000; // WS_MAXIMIZEBOX
            cp.Style |= 0x00020000; // WS_MINIMIZEBOX
            cp.Style |= 0x00080000; // WS_SYSMENU
            return cp;
        }
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == WM_GETMINMAXINFO)
        {
            base.WndProc(ref m);
            MINMAXINFO mmi = (MINMAXINFO)Marshal.PtrToStructure(m.LParam, typeof(MINMAXINFO));
            IntPtr monitor = MonitorFromWindow(this.Handle, MONITOR_DEFAULTTONEAREST);
            if (monitor != IntPtr.Zero)
            {
                MONITORINFO info = new MONITORINFO();
                info.cbSize = Marshal.SizeOf(typeof(MONITORINFO));
                if (GetMonitorInfo(monitor, ref info))
                {
                    mmi.ptMaxPosition.X = info.rcWork.Left - info.rcMonitor.Left;
                    mmi.ptMaxPosition.Y = info.rcWork.Top - info.rcMonitor.Top;
                    mmi.ptMaxSize.X = info.rcWork.Right - info.rcWork.Left;
                    mmi.ptMaxSize.Y = info.rcWork.Bottom - info.rcWork.Top;
                    Marshal.StructureToPtr(mmi, m.LParam, true);
                }
            }
            return;
        }

        if (m.Msg == WM_NCHITTEST)
        {
            base.WndProc(ref m);
            if (m.Result.ToInt32() == HTCLIENT && this.WindowState != FormWindowState.Maximized)
            {
                Point cursor = this.PointToClient(Cursor.Position);
                int edge = this.ResizeBorder;
                int width = this.ClientSize.Width;
                int height = this.ClientSize.Height;
                bool left = cursor.X <= edge;
                bool right = cursor.X >= width - edge;
                bool top = cursor.Y <= edge;
                bool bottom = cursor.Y >= height - edge;
                if (top && left) { m.Result = (IntPtr)HTTOPLEFT; return; }
                if (top && right) { m.Result = (IntPtr)HTTOPRIGHT; return; }
                if (bottom && left) { m.Result = (IntPtr)HTBOTTOMLEFT; return; }
                if (bottom && right) { m.Result = (IntPtr)HTBOTTOMRIGHT; return; }
                if (left) { m.Result = (IntPtr)HTLEFT; return; }
                if (right) { m.Result = (IntPtr)HTRIGHT; return; }
                if (top) { m.Result = (IntPtr)HTTOP; return; }
                if (bottom) { m.Result = (IntPtr)HTBOTTOM; return; }
            }
            return;
        }

        base.WndProc(ref m);
    }
}

public static class WindowDrag
{
    [DllImport("user32.dll")]
    private static extern bool ReleaseCapture();

    [DllImport("user32.dll")]
    private static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr hWnd, int cmd);

    public static void BeginDrag(IntPtr handle)
    {
        ReleaseCapture();
        SendMessage(handle, 0xA1, (IntPtr)2, IntPtr.Zero);
    }

    public static void ForceShow(IntPtr handle)
    {
        ShowWindow(handle, 5);
    }
}
'@

$script:WebViewLib = Join-Path $PSScriptRoot 'lib\webview2'
try {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class NativeLoader {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern IntPtr LoadLibrary(string path);
}
'@
    if ([NativeLoader]::LoadLibrary((Join-Path $script:WebViewLib 'WebView2Loader.dll')) -eq [IntPtr]::Zero) {
        throw 'WebView2Loader.dll could not be loaded.'
    }
    Add-Type -Path (Join-Path $script:WebViewLib 'Microsoft.Web.WebView2.Core.dll')
    Add-Type -Path (Join-Path $script:WebViewLib 'Microsoft.Web.WebView2.WinForms.dll')
} catch {
    Stop-Startup ('WebView2 runtime files are missing or could not be loaded. ' + $_.Exception.Message)
}

$script:Exiting = $false
$script:IsSearching = $false
$script:IsApplying = $false
$script:ApplyingId = $null
$script:SearchVersion = 0
$script:PreviewVersion = 0
$script:CurrentItems = @()
$script:ItemsById = @{}
$script:AutoOn = [bool]$script:Config.auto
$script:NextAt = [datetime]::Now.AddMinutes([int]$script:Config.minutes)
$script:UiReady = $false
$script:UiCore = $null
$script:WebView = $null
$script:SmokeOk = $false

function Get-EpochMs {
    param([datetime]$Value)
    return [DateTimeOffset]::new($Value).ToUnixTimeMilliseconds()
}

function Send-UiMessage {
    param([hashtable]$Message)
    if (-not $script:UiCore -or -not $script:UiReady) { return $false }
    try {
        $script:UiCore.PostWebMessageAsJson(($Message | ConvertTo-Json -Depth 6 -Compress))
        return $true
    } catch {
        Write-AppLog ('UI message failed. ' + $_.Exception.Message)
        return $false
    }
}

function Send-State {
    $state = @{
        type  = 'state'
        state = @{
            config = @{
                keyword  = [string]$script:Config.keyword
                category = [string]$script:Config.category
                purity   = [string]$script:Config.purity
                minres   = [string]$script:Config.minres
                ratio    = [string]$script:Config.ratio
                minutes  = [int]$script:Config.minutes
                auto     = [bool]$script:AutoOn
            }
            hasKey = [bool]$script:Secrets.wallhaven
            nextAt = Get-EpochMs $script:NextAt
        }
    }
    [void](Send-UiMessage $state)
}

function Send-Status {
    param([ValidateSet('info', 'success', 'error')][string]$Level, [string]$Text)
    [void](Send-UiMessage @{ type = 'status'; level = $Level; message = $Text })
}

function Send-WindowState {
    [void](Send-UiMessage @{
        type = 'windowState'
        maximized = ($form.WindowState -eq 'Maximized')
        active = [bool]$script:WindowActive
    })
}

function Update-FiltersFromUi {
    param($Payload)
    if (-not $Payload) { return }
    $keyword = ([string]$Payload.keyword).Trim()
    if ($keyword.Length -gt 120) { $keyword = $keyword.Substring(0, 120) }
    $script:Config.keyword = $keyword
    $category = [string]$Payload.category
    if ($category -in @('111', '100', '010', '001')) { $script:Config.category = $category }
    $purity = [string]$Payload.purity
    if ($purity -in @('100', '110', '111')) { $script:Config.purity = $purity }
    $minres = [string]$Payload.minres
    if ($minres -in @('', '1920x1080', '2560x1440', '3840x2160')) { $script:Config.minres = $minres }
    $ratio = [string]$Payload.ratio
    if ($ratio -in @('', '16x9', '16x10', '21x9')) { $script:Config.ratio = $ratio }
    Save-Config
}

function Reset-AutoClock {
    $script:NextAt = [datetime]::Now.AddMinutes([int]$script:Config.minutes)
    $autoTimer.Stop()
    $autoTimer.Interval = [int]$script:Config.minutes * 60000
    if ($script:AutoOn -and -not $script:Exiting) { $autoTimer.Start() }
}

function Start-Search {
    param([ValidateSet('search', 'random')][string]$Mode = 'search', [switch]$ForAuto)
    if ($script:IsSearching -or $script:IsApplying -or $script:Exiting) {
        if ($ForAuto) { Reset-AutoClock }
        return
    }
    try {
        if (([string]$script:Config.purity).EndsWith('1') -and -not $script:Secrets.wallhaven) {
            throw 'NSFW 结果需要 Wallhaven API key，请先填写 API key 或选择 SFW / SFW + Sketchy。'
        }
        $request = Get-WallhavenRequest -Options $script:Config -Mode $Mode
    } catch {
        Send-Status -Level error -Text $_.Exception.Message
        if ($ForAuto) { Reset-AutoClock }
        return
    }

    $script:IsSearching = $true
    $script:SearchVersion++
    $version = $script:SearchVersion
    [void](Send-UiMessage @{ type = 'searchStart'; mode = $Mode; forAuto = [bool]$ForAuto })
    $prefix = if ($ForAuto) { '自动轮换' } elseif ($Mode -eq 'random') { '随机批次' } else { '搜索' }
    Send-Status -Level info -Text ($prefix + '：正在连接 wallhaven…')

    $asyncContext = @{ Version = $version; Mode = $Mode; ForAuto = [bool]$ForAuto; Prefix = $prefix }
    Invoke-JsonAsync -Uri $request.Uri -Headers $request.Headers -Context $asyncContext -TimeoutSec 25 -OnSuccess {
        param($response, $context)
        $version = $context.Version
        $Mode = $context.Mode
        $ForAuto = $context.ForAuto
        $prefix = $context.Prefix
        if ($script:Exiting -or $version -ne $script:SearchVersion) { return }
        try {
            $items = @(ConvertFrom-WallhavenData $response.data)
            if ($ForAuto) {
                $script:IsSearching = $false
                if (-not $items.Count) { throw '没有符合当前筛选条件的壁纸。' }
                $fresh = @($items | Where-Object { $script:Recent -notcontains $_.Key })
                if (-not $fresh.Count) { $fresh = $items }
                $pick = @($fresh) | Get-Random
                Start-WallpaperApply -Item $pick -IsAuto $true
                return
            }
            $script:CurrentItems = $items
            $script:ItemsById = @{}
            $uiItems = [System.Collections.Generic.List[object]]::new()
            foreach ($item in $items) {
                $script:ItemsById[[string]$item.Id] = $item
                $uiItems.Add(@{
                        id         = [string]$item.Id
                        width      = [int]$item.Width
                        height     = [int]$item.Height
                        previewUrl = [string]$item.PreviewUrl
                        imageUrl   = [string]$item.ImageUrl
                        pageUrl    = [string]$item.PageUrl
                    })
            }
            [void](Send-UiMessage @{ type = 'results'; mode = $Mode; items = @($uiItems.ToArray()) })
            if (-not $items.Count) {
                Send-Status -Level info -Text '没有符合当前筛选条件的壁纸。'
            } else {
                Send-Status -Level success -Text ('找到 {0} 张壁纸 · wallhaven · 点击缩略图设为壁纸' -f $items.Count)
            }
        } catch {
            Write-AppLog ('Search processing failed. ' + $_.Exception.Message)
            $script:IsSearching = $false
            [void](Send-UiMessage @{ type = 'searchFailed'; message = [string]$_.Exception.Message })
            Send-Status -Level error -Text ($prefix + '失败：' + $_.Exception.Message)
        } finally {
            if ($script:IsSearching) { $script:IsSearching = $false }
        }
    } -OnError {
        param($error, $context)
        $version = $context.Version
        $ForAuto = $context.ForAuto
        $prefix = $context.Prefix
        if ($script:Exiting -or $version -ne $script:SearchVersion) { return }
        $message = Get-FriendlyRequestError $error 'Wallhaven'
        Write-AppLog ('Search failed. ' + $message)
        $script:IsSearching = $false
        [void](Send-UiMessage @{ type = 'searchFailed'; message = $message })
        Send-Status -Level error -Text ($prefix + '失败：' + $message)
        if ($ForAuto) { Reset-AutoClock }
    }
}

function Complete-WallpaperApply {
    param($Item, [string]$File, [bool]$IsAuto)
    try {
        $monitorCount = [DesktopWall]::SetAll($File, [int]$script:Config.position)
        $script:Recent = @(@($Item.Key) + $script:Recent | Select-Object -Unique | Select-Object -First 80)
        Save-RecentState
        $script:IsApplying = $false
        $script:ApplyingId = $null
        Reset-AutoClock
        $summary = '{0} × {1} · {2} 台显示器' -f $Item.Width, $Item.Height, $monitorCount
        [void](Send-UiMessage @{ type = 'applied'; id = [string]$Item.Id; message = $summary; auto = [bool]$IsAuto })
        Send-Status -Level success -Text ('已设为壁纸：{0} · {1}' -f $Item.Id, $summary)
        Send-State
    } catch {
        Write-AppLog ('Wallpaper apply failed. ' + $_.Exception.Message)
        $script:IsApplying = $false
        $script:ApplyingId = $null
        Reset-AutoClock
        [void](Send-UiMessage @{ type = 'applyFailed'; message = [string]$_.Exception.Message })
        Send-Status -Level error -Text ('设置壁纸失败：' + $_.Exception.Message)
        Send-State
    }
}

function Fail-WallpaperApply {
    param($Item, $Failure, [bool]$IsAuto, [string]$TempFile)
    if ($TempFile -and (Test-Path -LiteralPath $TempFile)) { Remove-Item -LiteralPath $TempFile -Force -ErrorAction SilentlyContinue }
    $message = Get-FriendlyRequestError $Failure 'Wallhaven'
    Write-AppLog ('Wallpaper download failed. ' + $message)
    $script:IsApplying = $false
    $script:ApplyingId = $null
    Reset-AutoClock
    [void](Send-UiMessage @{ type = 'applyFailed'; message = $message })
    $prefix = if ($IsAuto) { '自动轮换失败' } else { '下载失败' }
    Send-Status -Level error -Text ($prefix + '：' + $message)
    Send-State
}

function Send-PreviewReady {
    param([string]$Id, [string]$File)
    $name = [uri]::EscapeDataString([IO.Path]::GetFileName($File))
    $stamp = [IO.File]::GetLastWriteTimeUtc($File).Ticks
    [void](Send-UiMessage @{ type = 'previewReady'; id = $Id; url = ('https://cache.wallpaperrotator.local/{0}?v={1}' -f $name, $stamp) })
}

function Send-PreviewFailed {
    param([string]$Id, [string]$Message)
    [void](Send-UiMessage @{ type = 'previewFailed'; id = $Id; message = $Message })
}

# Previews are downloaded by the host (same HTTP stack and cache as "set as wallpaper")
# and served to the page from the local cache virtual host, so they do not depend on
# the WebView2 network path to the image CDN. Cached originals are reused as-is.
function Start-Preview {
    param([string]$Id)
    $script:PreviewVersion++
    $version = $script:PreviewVersion
    if (-not $script:ItemsById.ContainsKey($Id)) {
        Send-PreviewFailed -Id $Id -Message '这张壁纸已不在当前结果中，请重新搜索。'
        return
    }
    $item = $script:ItemsById[$Id]
    $info = Get-DownloadInfo -Item $item
    $file = Join-Path $script:CacheDir $info.FileName
    if (Test-ImageFile $file) {
        Send-PreviewReady -Id $Id -File $file
        return
    }
    if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }

    $temp = '{0}.{1}.preview' -f $file, [guid]::NewGuid().ToString('N')
    Send-Status -Level info -Text ('正在下载原图 {0}（{1} × {2}）…' -f $Id, $item.Width, $item.Height)
    $context = @{ Id = $Id; File = $file; Temp = $temp; Version = $version }
    Invoke-HttpBytesAsync -Uri $info.Url -Headers $info.Headers -Context $context -TimeoutSec 120 -OnSuccess {
        param($bytes, $context)
        if ($script:Exiting) { return }
        $itemId = $context.Id
        $file = $context.File
        $temp = $context.Temp
        $version = $context.Version
        try {
            [IO.File]::WriteAllBytes($temp, $bytes)
            if (-not (Test-ImageFile $temp)) { throw 'The downloaded data is not a readable image.' }
            Move-Item -LiteralPath $temp -Destination $file -Force
            if ($version -eq $script:PreviewVersion) { Send-PreviewReady -Id $itemId -File $file }
        } catch {
            # Another download (for example "set as wallpaper") may have filled the same cache entry.
            $cacheReady = Test-ImageFile $file
            if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
            if ($cacheReady) {
                if ($version -eq $script:PreviewVersion) { Send-PreviewReady -Id $itemId -File $file }
            } elseif ($version -eq $script:PreviewVersion) {
                $message = Get-FriendlyRequestError $_.Exception 'Wallhaven'
                Write-AppLog ('Preview failed (' + $itemId + '). ' + $message)
                Send-PreviewFailed -Id $itemId -Message $message
            }
        }
    } -OnError {
        param($error, $context)
        if ($script:Exiting) { return }
        $itemId = $context.Id
        $file = $context.File
        $temp = $context.Temp
        $version = $context.Version
        if (Test-ImageFile $file) {
            if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
            if ($version -eq $script:PreviewVersion) { Send-PreviewReady -Id $itemId -File $file }
            return
        }
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
        if ($version -eq $script:PreviewVersion) {
            $message = Get-FriendlyRequestError $error 'Wallhaven'
            Write-AppLog ('Preview failed (' + $itemId + '). ' + $message)
            Send-PreviewFailed -Id $itemId -Message $message
        }
    }
}

function Start-WallpaperApply {
    param($Item, [bool]$IsAuto)
    if ($script:IsApplying -or $script:Exiting) { return }
    $script:IsApplying = $true
    $script:ApplyingId = [string]$Item.Id
    $autoTimer.Stop()
    $info = Get-DownloadInfo -Item $Item
    $file = Join-Path $script:CacheDir $info.FileName
    [void](Send-UiMessage @{ type = 'applyStart'; id = [string]$Item.Id; auto = [bool]$IsAuto })

    if (Test-ImageFile $file) {
        (Get-Item -LiteralPath $file).LastWriteTime = [datetime]::Now
        Complete-WallpaperApply -Item $Item -File $file -IsAuto $IsAuto
        return
    }
    if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }

    $temp = '{0}.{1}.download' -f $file, [guid]::NewGuid().ToString('N')
    Send-Status -Level info -Text ('正在下载 {0}（{1} × {2}）…' -f $Item.Id, $Item.Width, $Item.Height)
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
            # A preview download may have filled the same cache entry first.
            if (Test-ImageFile $file) {
                if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
                Complete-WallpaperApply -Item $Item -File $file -IsAuto $IsAuto
            } else {
                Fail-WallpaperApply -Item $Item -Failure $_.Exception -IsAuto $IsAuto -TempFile $temp
            }
        }
    } -OnError {
        param($error, $context)
        $Item = $context.Item
        $temp = $context.Temp
        $IsAuto = $context.IsAuto
        if ($script:Exiting) { return }
        Fail-WallpaperApply -Item $Item -Failure $error -IsAuto $IsAuto -TempFile $temp
    }
}

function Handle-UiMessageJson {
    param([string]$Json)
    try {
        $message = $Json | ConvertFrom-Json
    } catch {
        Write-AppLog 'UI message was not valid JSON.'
        return
    }
    $type = [string]$message.type
    $payload = $message.payload
    try {
        switch ($type) {
            'hello' {
                $script:UiReady = $true
                Send-State
                Send-WindowState
                if ($SmokeTest) {
                    $script:SmokeOk = $true
                    $smokeTimer.Start()
                    return
                }
                Start-Search -Mode search
            }
            'windowMinimize' { $form.WindowState = 'Minimized' }
            'windowToggleMaximize' {
                if ($form.WindowState -eq 'Maximized') { $form.WindowState = 'Normal' } else { $form.WindowState = 'Maximized' }
                Send-WindowState
            }
            'windowClose' { $form.Close() }
            'windowDrag' { [WindowDrag]::BeginDrag($form.Handle) }
            'preview' {
                if (-not $script:UiReady) { return }
                Start-Preview -Id ([string]$payload.id)
            }
            'search' {
                if (-not $script:UiReady) { return }
                Update-FiltersFromUi $payload
                $mode = if ([string]$payload.mode -eq 'random') { 'random' } else { 'search' }
                Start-Search -Mode $mode
            }
            'apply' {
                if (-not $script:UiReady) { return }
                if ($script:IsSearching -or $script:IsApplying) { return }
                $id = [string]$payload.id
                if (-not $script:ItemsById.ContainsKey($id)) {
                    Send-Status -Level error -Text '这张壁纸已不在当前结果中，请重新搜索。'
                    return
                }
                Start-WallpaperApply -Item $script:ItemsById[$id] -IsAuto $false
            }
            'next' {
                if (-not $script:UiReady) { return }
                if ($script:IsSearching -or $script:IsApplying) { return }
                Start-Search -Mode random -ForAuto
            }
            'setConfig' {
                if (-not $script:UiReady) { return }
                $mins = 30
                try { $mins = [int]$payload.minutes } catch { $mins = [int]$script:Config.minutes }
                $mins = [math]::Min(1440, [math]::Max(1, $mins))
                $autoValue = [bool]$script:AutoOn
                if ($null -ne $payload.auto) { $autoValue = [bool]$payload.auto }
                $script:Config.minutes = $mins
                $script:Config.auto = $autoValue
                $script:AutoOn = $autoValue
                Save-Config
                if ($miPause) { $miPause.Text = if ($script:AutoOn) { 'Stop auto rotate' } else { 'Start auto rotate' } }
                Reset-AutoClock
                Send-State
                if ($script:AutoOn) {
                    Send-Status -Level success -Text ('已设置每 {0} 分钟自动轮换。' -f $mins)
                } else {
                    Send-Status -Level info -Text '自动轮换已暂停。'
                }
            }
            'saveKey' {
                if (-not $script:UiReady) { return }
                $key = ([string]$payload.key).Trim()
                if (-not $key) { Send-Status -Level error -Text 'API key 不能为空。'; return }
                if ($key.Length -gt 200) { Send-Status -Level error -Text 'API key 过长，已拒绝保存。'; return }
                $script:Secrets.wallhaven = $key
                Save-Secrets
                Send-State
                Send-Status -Level success -Text 'Wallhaven API key 已加密保存。'
            }
            'clearKey' {
                if (-not $script:UiReady) { return }
                $script:Secrets.wallhaven = ''
                Save-Secrets
                Send-State
                Send-Status -Level info -Text 'Wallhaven API key 已清除。'
            }
            'openExternal' {
                $url = [string]$payload.url
                if ($url -match '^https://wallhaven\.cc/') {
                    Start-Process $url
                }
            }
        }
    } catch {
        Write-AppLog ('UI command failed (' + $type + '). ' + $_.Exception.Message)
        Send-Status -Level error -Text ('操作失败：' + $_.Exception.Message)
    }
}

$script:AppIcon = $null
$iconPath = Join-Path $PSScriptRoot 'WallpaperRotator.ico'
if (Test-Path -LiteralPath $iconPath) {
    try {
        $script:AppIcon = New-Object Drawing.Icon($iconPath)
    } catch {
        Write-AppLog ('Icon load failed: ' + $_.Exception.Message)
    }
}

$script:WindowActive = $false
$form = [FramelessForm]::new()
if ($script:AppIcon) { $form.Icon = $script:AppIcon }
$form.Text = 'Wallpaper Rotator — Wallhaven'
$form.ClientSize = [Drawing.Size]::new(1180, 780)
$form.MinimumSize = [Drawing.Size]::new(1060, 640)
$form.StartPosition = 'CenterScreen'
$form.BackColor = [Drawing.Color]::FromArgb(11, 14, 19)
$form.Font = [Drawing.Font]::new('Segoe UI', 9)

$script:WebView = New-Object Microsoft.Web.WebView2.WinForms.WebView2
$script:WebView.Dock = 'Fill'
$script:WebView.DefaultBackgroundColor = [Drawing.Color]::FromArgb(11, 14, 19)
$form.Controls.Add($script:WebView)

$autoTimer = New-Object Windows.Forms.Timer
$autoTimer.Interval = [int]$script:Config.minutes * 60000
$initTimer = New-Object Windows.Forms.Timer
$initTimer.Interval = 60
$smokeTimer = New-Object Windows.Forms.Timer
$smokeTimer.Interval = 600

$tray = $null
$menu = $null
if (-not $SmokeTest) {
    $tray = New-Object Windows.Forms.NotifyIcon
    $tray.Icon = if ($script:AppIcon) { $script:AppIcon } else { [Drawing.SystemIcons]::Application }
    $tray.Text = 'Wallpaper Rotator'
    $tray.Visible = $true
    $menu = New-Object Windows.Forms.ContextMenuStrip
    $miShow = $menu.Items.Add('Open')
    $miNext = $menu.Items.Add('Next wallpaper')
    $miPause = $menu.Items.Add('Stop auto rotate')
    $miExit = $menu.Items.Add('Exit')
    $tray.ContextMenuStrip = $menu
    if (-not $script:AutoOn) { $miPause.Text = 'Start auto rotate' }

    $miShow.add_Click({ $form.Show(); $form.WindowState = 'Normal'; $form.Activate() })
    $tray.add_DoubleClick({ $form.Show(); $form.WindowState = 'Normal'; $form.Activate() })
    $miNext.add_Click({
        if (-not $script:IsSearching -and -not $script:IsApplying) { Start-Search -Mode random -ForAuto }
    })
    $miPause.add_Click({
        $script:AutoOn = -not $script:AutoOn
        $script:Config.auto = $script:AutoOn
        Save-Config
        $miPause.Text = if ($script:AutoOn) { 'Stop auto rotate' } else { 'Start auto rotate' }
        Reset-AutoClock
        Send-State
        if ($script:AutoOn) {
            Send-Status -Level info -Text ('已恢复自动轮换，每 {0} 分钟一次。' -f $script:Config.minutes)
        } else {
            Send-Status -Level info -Text '自动轮换已暂停。'
        }
    })
    $miExit.add_Click({
        $script:Exiting = $true
        $script:SearchVersion++
        $autoTimer.Stop()
        $tray.Visible = $false
        $form.Close()
    })
}

function Wait-UiTask {
    param($Task)
    while (-not $Task.IsCompleted) {
        [Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 10
    }
    if ($Task.IsFaulted) { throw $Task.Exception.GetBaseException() }
    if ($Task.IsCanceled) { throw '操作已取消。' }
    return $Task.Result
}

function Get-WebView2BrowserFolder {
    $envFolder = [Environment]::GetEnvironmentVariable('WEBVIEW2_BROWSER_EXECUTABLE_FOLDER')
    if ($envFolder -and (Test-Path -LiteralPath (Join-Path $envFolder 'msedgewebview2.exe'))) { return $envFolder }

    $roots = [System.Collections.Generic.List[string]]::new()
    $x86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
    if ($x86) { $roots.Add((Join-Path $x86 'Microsoft\EdgeWebView\Application')) }
    if ($env:ProgramFiles) { $roots.Add((Join-Path $env:ProgramFiles 'Microsoft\EdgeWebView\Application')) }
    if ($env:LOCALAPPDATA) { $roots.Add((Join-Path $env:LOCALAPPDATA 'Microsoft\EdgeWebView\Application')) }

    $found = @()
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($dir in Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue) {
            if ($dir.Name -notmatch '^\d+(\.\d+)+') { continue }
            if (Test-Path -LiteralPath (Join-Path $dir.FullName 'msedgewebview2.exe')) { $found += $dir }
        }
    }
    if (-not $found.Count) { return $null }
    return ($found | Sort-Object { try { [version]$_.Name } catch { [version]'0.0.0.0' } } | Select-Object -Last 1).FullName
}

function Initialize-WebView {
    try {
        $userData = Join-Path $env:LOCALAPPDATA 'WallpaperRotator\WebView2'
        New-Item -ItemType Directory -Force -Path $userData | Out-Null
        $browserFolder = Get-WebView2BrowserFolder
        if ($browserFolder) {
            $options = [Microsoft.Web.WebView2.Core.CoreWebView2EnvironmentOptions]::new()
            $environment = Wait-UiTask ([Microsoft.Web.WebView2.Core.CoreWebView2Environment]::CreateAsync($browserFolder, $userData, $options))
        } else {
            $environment = Wait-UiTask ([Microsoft.Web.WebView2.Core.CoreWebView2Environment]::CreateAsync($userData))
        }
        [void](Wait-UiTask ($script:WebView.EnsureCoreWebView2Async($environment)))
        $core = $script:WebView.CoreWebView2
        $script:UiCore = $core

        $settings = $core.Settings
        $settings.IsStatusBarEnabled = $false
        $settings.IsZoomControlEnabled = $false
        $settings.IsSwipeNavigationEnabled = $false
        $settings.AreDevToolsEnabled = $true

        $core.add_WebMessageReceived({ param($sender, $eventArgs) Handle-UiMessageJson $eventArgs.WebMessageAsJson })
        $core.add_ContextMenuRequested({
            param($sender, $eventArgs)
            if ($eventArgs.ContextMenuTarget.IsEditable) { return }
            $eventArgs.Handled = $true
        })

        [void]$core.SetVirtualHostNameToFolderMapping('cache.wallpaperrotator.local', $script:CacheDir, [Microsoft.Web.WebView2.Core.CoreWebView2HostResourceAccessKind]::Allow)

        $devUrl = [Environment]::GetEnvironmentVariable('WALLPAPER_ROTATOR_UI_URL')
        if ($devUrl) {
            $script:WebView.Source = [Uri]$devUrl
        } else {
            $distDir = Join-Path $PSScriptRoot 'ui\dist'
            if (-not (Test-Path -LiteralPath (Join-Path $distDir 'index.html'))) {
                throw ('UI build not found: ' + $distDir + '. Run npm run build inside ui\.')
            }
            [void]$core.SetVirtualHostNameToFolderMapping('app.wallpaperrotator.local', $distDir, [Microsoft.Web.WebView2.Core.CoreWebView2HostResourceAccessKind]::Allow)
            $script:WebView.Source = [Uri]'https://app.wallpaperrotator.local/index.html'
        }

        if ($SmokeTest) {
            $core.add_NavigationCompleted({
                param($sender, $eventArgs)
                if (-not $eventArgs.IsSuccess) {
                    [Console]::Out.WriteLine('SMOKE_FAIL navigation ' + $eventArgs.WebErrorStatus)
                    $script:Exiting = $true
                    $form.Close()
                }
            })
        }
    } catch {
        if ($SmokeTest) { [Console]::Out.WriteLine('SMOKE_FAIL ' + $_.Exception.Message) }
        else { [Windows.Forms.MessageBox]::Show('WebView2 初始化失败：' + $_.Exception.Message, 'Wallpaper Rotator', 'OK', 'Error') | Out-Null }
        $script:Exiting = $true
        $form.Close()
    }
}

$initTimer.add_Tick({
    $initTimer.Stop()
    Initialize-WebView
})

$smokeTimer.add_Tick({
    $smokeTimer.Stop()
    if ($script:SmokeOk -and $script:UiCore) {
        [Console]::Out.WriteLine('SMOKE_OK webview=1 uiReady=1')
        $script:SmokeExitCode = 0
    } else {
        [Console]::Out.WriteLine('SMOKE_FAIL ui handshake')
        $script:SmokeExitCode = 1
    }
    $script:Exiting = $true
    $form.Close()
})

$autoTimer.add_Tick({ Start-Search -Mode random -ForAuto })

# The EXE launcher starts PowerShell with a hidden startup window; force the real window visible.
$form.add_Load({ [WindowDrag]::ForceShow($form.Handle) })

$form.add_Resize({ Send-WindowState })
$form.add_Activated({
    $script:WindowActive = $true
    Send-WindowState
})
$form.add_Deactivate({
    $script:WindowActive = $false
    Send-WindowState
})

$form.add_Shown({
    $workingArea = [Windows.Forms.Screen]::FromControl($form).WorkingArea
    $form.Width = [math]::Min($form.Width, [int]($workingArea.Width * 0.92))
    $form.Height = [math]::Min($form.Height, [int]($workingArea.Height * 0.90))
    $form.Location = [Drawing.Point]::new(
        $workingArea.Left + [int](($workingArea.Width - $form.Width) / 2),
        $workingArea.Top + [int](($workingArea.Height - $form.Height) / 2)
    )
    $initTimer.Start()
})

$form.add_FormClosing({
    param($sender, $eventArgs)
    if (-not $script:Exiting) {
        $eventArgs.Cancel = $true
        $form.Hide()
        if ($tray) { $tray.ShowBalloonTip(1500, 'Wallpaper Rotator', '仍在托盘运行，右键托盘图标可退出。', 'None') }
    }
})

Reset-AutoClock
[Windows.Forms.Application]::Run($form)

$script:Exiting = $true
$autoTimer.Dispose()
$initTimer.Dispose()
$smokeTimer.Dispose()
if ($tray) { $tray.Dispose() }
if ($menu) { $menu.Dispose() }
if ($script:WebView) {
    try { $script:WebView.Dispose() } catch { }
}
$form.Dispose()
try { $script:AppMutex.ReleaseMutex() } catch { }
$script:AppMutex.Dispose()

if ($SmokeTest) {
    if ($script:SmokeOk -and $script:UiCore) { exit 0 } else { exit 1 }
}
