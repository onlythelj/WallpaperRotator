# Wallpaper Rotator

一个保留 Wallhaven 和 Unsplash 双资源的 Windows 桌面壁纸轮换工具。使用 Windows PowerShell 5.1 和 WinForms，无需安装第三方模块。

## 启动

推荐双击 `WallpaperRotator.exe`。它是原生 Windows GUI 启动器，通过 `CreateNoWindow` 和隐藏窗口模式启动 PowerShell，不会弹出 PowerShell 控制台。EXE 需要与 `WallpaperRotator.ps1`、`WallpaperRotator.Core.ps1` 放在同一目录，并不把脚本嵌入为单文件程序。

也可以双击 `WallpaperRotator.vbs` 作为备用入口。关闭主窗口会最小化到系统托盘；在托盘菜单中选择 **Exit** 才会完全退出。程序使用单实例保护，重复启动不会创建多个轮换定时器。

## 双资源行为

### Wallhaven

- 支持关键词、分类、内容分级、最低分辨率和宽高比。
- 分辨率及宽高比由 Wallhaven 在网站端筛选。
- 普通搜索按相关性或日期排列；随机批次和自动轮换使用随机搜索。
- 下载网站返回的原始 JPG/PNG 图片。
- NSFW 搜索需要 Wallhaven API key，密钥通过 `X-API-Key` 请求头发送，不写入 URL。

### Unsplash

- 普通关键词搜索使用 `/search/photos`。
- 随机批次和自动轮换使用 `/photos/random`，关键词会一并传递，避免总在第一页结果中循环。
- 支持横图、内容安全等级和颜色筛选。颜色筛选需要关键词。
- 最低分辨率在收到结果后根据原始 `width/height` 本地筛选。
- 输出宽度及 JPEG 质量是下载转换参数，不是搜索条件。
- `fit=max` 保持比例且不会把小图放大；缓存文件名包含输出宽度和质量，修改设置后不会误用旧缓存。
- 图片地址保留 `ixid`，应用壁纸时调用下载跟踪地址，并显示摄影师来源。

## 密钥与本地数据

- `secrets.json` 使用 Windows DPAPI 的 **CurrentUser** 范围加密，只能由当前 Windows 用户解密。
- 旧版 `config.json` 中的明文密钥会在首次启动时自动迁移，随后从配置文件移除。
- API 输入框不会回显已有密钥，可以保存新密钥或明确清除。
- 如果旧配置曾经分享或公开，仍建议在两个网站上轮换密钥。
- `config.json` 保存普通设置，`state.json` 保存带来源前缀的最近记录，`app.log` 保存不含密钥的错误信息。
- 缓存最多保留 60 个文件或约 800 MB；当前使用的图片不会被清理。下载先写临时文件，通过图片解码验证后才进入缓存。

## 界面

- 顶栏显示当前资源的能力说明。
- 第一行处理关键词、来源、普通搜索和随机批次。
- 第二行按来源显示分辨率、比例或输出参数，并控制轮换间隔、下一张和 API key。
- 搜索、缩略图和原图下载均为异步操作，不阻塞窗口。
- 倒计时支持小时和天数。

## 测试

运行离线核心测试：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\WallpaperRotator.Tests.ps1
```

额外执行一次 Wallhaven 真实异步请求：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\WallpaperRotator.Tests.ps1 -Live
```

测试使用临时目录和假密钥，不会设置桌面壁纸，也不会修改真实配置。

## 重新编译 EXE

本机有 .NET Framework 4.x 编译器即可，无需安装打包工具。在项目目录运行：

```powershell
& "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /platform:anycpu /optimize+ /out:.\WallpaperRotator.exe /reference:System.Windows.Forms.dll .\WallpaperRotator.Launcher.cs
```

`/target:winexe` 使启动器本身不带控制台；启动器同时设置 `CreateNoWindow=true`，隐藏 PowerShell 宿主窗口。主程序仍使用 Windows PowerShell 5.1，因此目标电脑需要保留该系统组件。

## 文件说明

- `WallpaperRotator.exe`：推荐启动入口，不显示 PowerShell 控制台。
- `WallpaperRotator.Launcher.cs`：EXE 的可复现 C# 启动器源码。
- `WallpaperRotator.ps1`：WinForms 界面、托盘、定时器和壁纸设置。
- `WallpaperRotator.Core.ps1`：双资源适配器、配置、密钥、筛选、缓存及异步请求。
- `WallpaperRotator.vbs`：使用系统 Windows PowerShell 的隐藏启动器。
- `WallpaperRotator.Tests.ps1`：不依赖 Pester 的核心测试。
