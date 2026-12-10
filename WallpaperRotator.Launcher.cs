using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;
using System.Windows.Forms;

internal static class WallpaperRotatorLauncher
{
    [STAThread]
    private static int Main()
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);

        try
        {
            string baseDirectory = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
            string scriptPath = Path.Combine(baseDirectory, "WallpaperRotator.ps1");
            string corePath = Path.Combine(baseDirectory, "WallpaperRotator.Core.ps1");
            string powerShellPath = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.Windows),
                @"System32\WindowsPowerShell\v1.0\powershell.exe");

            if (!File.Exists(scriptPath) || !File.Exists(corePath))
            {
                MessageBox.Show(
                    "WallpaperRotator.ps1 and WallpaperRotator.Core.ps1 must be kept next to this executable.",
                    "Wallpaper Rotator",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
                return 2;
            }

            if (!File.Exists(powerShellPath))
            {
                MessageBox.Show(
                    "Windows PowerShell 5.1 was not found on this computer.",
                    "Wallpaper Rotator",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
                return 3;
            }

            ProcessStartInfo startInfo = new ProcessStartInfo();
            startInfo.FileName = powerShellPath;
            startInfo.Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File " + Quote(scriptPath);
            startInfo.WorkingDirectory = baseDirectory;
            startInfo.UseShellExecute = false;
            startInfo.CreateNoWindow = true;
            startInfo.WindowStyle = ProcessWindowStyle.Hidden;
            startInfo.RedirectStandardOutput = true;
            startInfo.RedirectStandardError = true;

            StringBuilder errors = new StringBuilder();
            using (Process process = new Process())
            {
                process.StartInfo = startInfo;
                process.OutputDataReceived += delegate { };
                process.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs args)
                {
                    if (args.Data != null) errors.AppendLine(args.Data);
                };

                process.Start();
                process.BeginOutputReadLine();
                process.BeginErrorReadLine();
                process.WaitForExit();
                process.WaitForExit();

                if (process.ExitCode != 0)
                {
                    string details = errors.ToString().Trim();
                    if (details.Length > 3000) details = details.Substring(details.Length - 3000);
                    if (details.Length == 0) details = "The PowerShell host exited with code " + process.ExitCode + ".";
                    MessageBox.Show(
                        details,
                        "Wallpaper Rotator stopped unexpectedly",
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Error);
                    return process.ExitCode;
                }
            }

            return 0;
        }
        catch (Exception exception)
        {
            MessageBox.Show(
                exception.Message,
                "Wallpaper Rotator could not start",
                MessageBoxButtons.OK,
                MessageBoxIcon.Error);
            return 1;
        }
    }

    private static string Quote(string value)
    {
        return "\"" + value.Replace("\"", "\\\"") + "\"";
    }
}
