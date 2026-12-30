# Wallpaper Rotator

从 Wallhaven 搜索壁纸并设为 Windows 桌面壁纸的小工具，支持原图预览、右键设为壁纸和定时自动轮换。界面由 React + Vite 构建并在系统 WebView2 中渲染，宿主使用 Windows PowerShell 5.1，无需 Python。

## 用法

1. 运行 `WallpaperRotator.exe`（备用入口 `WallpaperRotator.vbs`）。
2. 设置关键词、分类、内容分级、最低分辨率和宽高比，点击「搜索」或「随机一批」。
3. 点击缩略图查看原图预览；右键缩略图选择「设为壁纸」或「在 Wallhaven 打开」。
4. 在第二行开启自动轮换并设置间隔（分钟），或点击「下一张」立即切换。
5. 搜索 NSFW 内容需要 Wallhaven API key：点击顶栏「API key」填写，密钥使用 Windows DPAPI 加密保存在 `secrets.json`。
6. 关闭窗口会最小化到托盘，右键托盘图标可重新打开、切换壁纸或退出。
7. 下载的原图保存在同目录 `cache\` 中，不会自动清理。

## 克隆后需要的环境

- Windows 10 / 11，已安装 WebView2 Runtime（通常随 Edge 自带）
- Windows PowerShell 5.1
- .NET Framework 4.x（提供 `csc.exe`，用于编译启动器）
- Node.js + npm（仅构建界面时需要）

```powershell
cd ui
npm install
npm run build
cd ..
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

`build.ps1` 会构建界面、编译 `WallpaperRotator.exe` 并输出运行文件到 `D:\exe\WallpaperRotator`；可用 `-RuntimeRoot`、`-UiToolsDir`、`-PortableRoot` 指定其他路径，`-Package` 额外生成可拷走的便携目录（构建完成后直接运行输出目录中的 `WallpaperRotator.exe`）。

离线核心测试：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\WallpaperRotator.Tests.ps1
```
