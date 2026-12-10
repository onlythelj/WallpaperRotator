Option Explicit

Dim shell, fileSystem, base, powerShell, scriptPath, command
Set shell = CreateObject("WScript.Shell")
Set fileSystem = CreateObject("Scripting.FileSystemObject")

base = Left(WScript.ScriptFullName, InStrRev(WScript.ScriptFullName, "\"))
scriptPath = base & "WallpaperRotator.ps1"
powerShell = shell.ExpandEnvironmentStrings("%SystemRoot%") & "\System32\WindowsPowerShell\v1.0\powershell.exe"

If Not fileSystem.FileExists(scriptPath) Then
    MsgBox "WallpaperRotator.ps1 was not found.", vbCritical, "Wallpaper Rotator"
    WScript.Quit 1
End If

shell.CurrentDirectory = base
command = """" & powerShell & """ -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & scriptPath & """"
shell.Run command, 0, False
