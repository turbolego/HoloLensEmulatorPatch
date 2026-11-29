using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;

internal sealed class EmulatorControl
{
    private readonly Window window;
    private readonly TextBox originalDirectory;
    private readonly TextBox patchedDirectory;
    private readonly TextBox imagePath;
    private readonly TextBox diagnostics;
    private readonly TextBox log;
    private readonly Button launchOriginal;
    private readonly Button launchPatched;
    private readonly Button refreshStatus;
    private readonly string repositoryRoot;
    private readonly string launcher;
    private readonly string elevatedLauncher;
    private readonly string powerShell;

    private EmulatorControl(Window window)
    {
        this.window = window;
        originalDirectory = Find<TextBox>("OriginalDirectory");
        patchedDirectory = Find<TextBox>("PatchedDirectory");
        imagePath = Find<TextBox>("ImagePath");
        diagnostics = Find<TextBox>("Diagnostics");
        log = Find<TextBox>("Log");
        launchOriginal = Find<Button>("LaunchOriginal");
        launchPatched = Find<Button>("LaunchPatched");
        refreshStatus = Find<Button>("RefreshStatus");

        string applicationDirectory = AppDomain.CurrentDomain.BaseDirectory;
        repositoryRoot = File.Exists(Path.Combine(applicationDirectory, "scripts", "Start-Xde.ps1"))
            ? applicationDirectory
            : Path.GetFullPath(Path.Combine(applicationDirectory, ".."));
        launcher = Path.Combine(repositoryRoot, "scripts", "Start-Xde.ps1");
        elevatedLauncher = Path.Combine(repositoryRoot, "scripts", "Invoke-XdeLaunch.ps1");
        powerShell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),
            "System32", "WindowsPowerShell", "v1.0", "powershell.exe");
        string kits = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),
            "Windows Kits", "10");
        originalDirectory.Text = Path.Combine(kits, "Microsoft XDE", "10.0.17763.0");
        patchedDirectory.Text = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Microsoft", "HoloLensEmulatorPatch", "Emulator");
        imagePath.Text = Path.Combine(kits, "Emulation", "HoloLens", "10.0.17763.0", "Flash.vhd");

        launchOriginal.Click += delegate { Launch("Original"); };
        launchPatched.Click += delegate { Launch("Patched"); };
        refreshStatus.Click += delegate { RefreshDiagnostics(); };
        RefreshDiagnostics();
        AppendLog("Ready. Launch requests prompt for administrator approval when needed.");
    }

    private T Find<T>(string name) where T : FrameworkElement
    {
        T element = window.FindName(name) as T;
        if (element == null) throw new InvalidOperationException("Missing UI element: " + name);
        return element;
    }

    private void AppendLog(string message)
    {
        log.AppendText("[" + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "] " + message + Environment.NewLine);
        log.ScrollToEnd();
    }

    private void RefreshDiagnostics()
    {
        StringBuilder text = new StringBuilder();
        text.AppendLine("Updated: " + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss"));
        text.AppendLine("Administrator: " + new WindowsPrincipal(WindowsIdentity.GetCurrent())
            .IsInRole(WindowsBuiltInRole.Administrator));
        text.AppendLine("Repository: " + repositoryRoot);
        text.AppendLine("Launcher: " + launcher + " (" + FileStatus(launcher) + ")");
        text.AppendLine("Elevation wrapper: " + elevatedLauncher + " (" + FileStatus(elevatedLauncher) + ")");
        text.AppendLine("Windows PowerShell: " + powerShell + " (" + FileStatus(powerShell) + ")");
        text.AppendLine("Original XDE: " + DescribeFile(originalDirectory.Text, "XDE.exe"));
        text.AppendLine("Patched XDE: " + DescribeFile(patchedDirectory.Text, "XDE.exe"));
        text.AppendLine("Network helper: " + DescribeFile(patchedDirectory.Text, "Xde.NetworkCompatibility.dll"));
        text.AppendLine("Image: " + imagePath.Text + " (" + FileStatus(imagePath.Text) + ")");
        text.AppendLine("VM: " + GetVmStatus("HoloLens 1 Emulator"));
        text.AppendLine("VHD access: checked only by the launcher before starting XDE.");
        Process[] processes = Process.GetProcessesByName("XDE");
        text.AppendLine("Running XDE processes: " + processes.Length);
        foreach (Process process in processes)
        {
            try
            {
                text.AppendLine("  PID " + process.Id + ": " + process.MainModule.FileName);
            }
            catch (Win32Exception error)
            {
                text.AppendLine("  PID " + process.Id + ": path unavailable (" + error.Message + ")");
            }
            catch (InvalidOperationException)
            {
                text.AppendLine("  XDE process exited while diagnostics were collected.");
            }
            finally
            {
                process.Dispose();
            }
        }
        diagnostics.Text = text.ToString();
    }

    private static string FileStatus(string path)
    {
        return File.Exists(path) ? "found" : "not found or inaccessible";
    }

    private static string DescribeFile(string directory, string name)
    {
        try
        {
            string path = Path.Combine(directory, name);
            return path + " (" + FileStatus(path) + ")";
        }
        catch (ArgumentException error)
        {
            return "invalid path (" + error.Message + ")";
        }
    }

    private static string GetVmStatus(string name)
    {
        try
        {
            ProcessStartInfo info = new ProcessStartInfo(
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "WindowsPowerShell",
                    "v1.0", "powershell.exe"),
                "-NoProfile -NonInteractive -Command \"Import-Module Hyper-V; " +
                "(Get-VM -Name '" + name.Replace("'", "''") + "').State.ToString()\"");
            info.UseShellExecute = false;
            info.CreateNoWindow = true;
            info.RedirectStandardOutput = true;
            info.RedirectStandardError = true;
            using (Process process = Process.Start(info))
            {
                string stdout = process.StandardOutput.ReadToEnd().Trim();
                process.WaitForExit();
                if (process.ExitCode == 0 && !String.IsNullOrWhiteSpace(stdout))
                    return stdout;
                string stderr = process.StandardError.ReadToEnd().Trim();
                return "PowerShell query failed" + (String.IsNullOrWhiteSpace(stderr) ? "." : ": " + stderr);
            }
        }
        catch (Exception error)
        {
            return "query unavailable (" + error.Message + ")";
        }
    }

    private void Launch(string mode)
    {
        string directory;
        string image;
        try
        {
            directory = mode == "Original"
                ? FullPath(originalDirectory.Text, "Original XDE folder")
                : FullPath(patchedDirectory.Text, "Patched XDE folder");
            image = FullPath(imagePath.Text, "Image VHD");
            if (!File.Exists(elevatedLauncher)) throw new FileNotFoundException("Elevation wrapper not found.", elevatedLauncher);
            if (!File.Exists(powerShell)) throw new FileNotFoundException("Windows PowerShell not found.", powerShell);
        }
        catch (Exception error)
        {
            AppendLog("Cannot launch " + mode + ": " + error.Message);
            return;
        }

        string logDirectory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Microsoft", "HoloLensEmulatorPatch", "Logs");
        string logPath = Path.Combine(logDirectory, "launcher-" + DateTime.Now.ToString("yyyyMMdd-HHmmss-fff") + ".log");
        string arguments = "-NoProfile -NonInteractive -WindowStyle Hidden -File " + QuoteArgument(elevatedLauncher) + " -Mode " + mode
            + (mode == "Original" ? " -OriginalDirectory " : " -PatchedDirectory ") + QuoteArgument(directory)
            + " -ImagePath " + QuoteArgument(image) + " -LogPath " + QuoteArgument(logPath);
        launchOriginal.IsEnabled = false;
        launchPatched.IsEnabled = false;
        refreshStatus.IsEnabled = false;
        AppendLog("Launching " + mode + " using " + launcher + "; waiting for preflight checks to finish.");
        Task.Factory.StartNew(delegate
        {
            string result;
            try
            {
                ProcessStartInfo info = new ProcessStartInfo(powerShell, arguments);
                Directory.CreateDirectory(logDirectory);
                info.WorkingDirectory = repositoryRoot;
                info.UseShellExecute = true;
                if (!new WindowsPrincipal(WindowsIdentity.GetCurrent())
                    .IsInRole(WindowsBuiltInRole.Administrator))
                    info.Verb = "runas";
                info.WindowStyle = ProcessWindowStyle.Hidden;
                using (Process process = Process.Start(info))
                {
                    process.WaitForExit();
                    result = mode + " launcher exit code: " + process.ExitCode;
                    if (File.Exists(logPath)) result += Environment.NewLine + File.ReadAllText(logPath).TrimEnd();
                    else result += Environment.NewLine + "No launch log was created. The helper may have failed before executing: " + elevatedLauncher;
                }
            }
            catch (Exception error)
            {
                result = mode + " launcher failed: " + error;
            }
            window.Dispatcher.BeginInvoke(new Action(delegate
            {
                AppendLog(result);
                launchOriginal.IsEnabled = true;
                launchPatched.IsEnabled = true;
                refreshStatus.IsEnabled = true;
                RefreshDiagnostics();
            }));
        });
    }

    private static string FullPath(string value, string name)
    {
        if (String.IsNullOrWhiteSpace(value)) throw new ArgumentException(name + " is required.");
        bool driveAbsolute = value.Length >= 3 && Char.IsLetter(value[0]) && value[1] == ':'
            && (value[2] == '\\' || value[2] == '/');
        if (!driveAbsolute && !value.StartsWith(@"\\", StringComparison.Ordinal))
            throw new ArgumentException(name + " must be an absolute path.");
        return Path.GetFullPath(value);
    }

    private static string QuoteArgument(string value)
    {
        StringBuilder result = new StringBuilder("\"");
        int slashes = 0;
        foreach (char character in value)
        {
            if (character == '\\') { slashes++; continue; }
            if (character == '"')
            {
                result.Append('\\', slashes * 2 + 1);
            }
            else
            {
                result.Append('\\', slashes);
            }
            result.Append(character);
            slashes = 0;
        }
        result.Append('\\', slashes * 2);
        return result.Append('"').ToString();
    }

    [STAThread]
    private static int Main()
    {
        try
        {
            using (Stream xaml = Assembly.GetExecutingAssembly().GetManifestResourceStream("MainWindow.xaml"))
            {
                if (xaml == null) throw new InvalidOperationException("The window resource is missing.");
                Window window = (Window)XamlReader.Load(xaml);
                new EmulatorControl(window);
                return new Application().Run(window);
            }
        }
        catch (Exception error)
        {
            MessageBox.Show(error.ToString(), "HoloLens Emulator Control", MessageBoxButton.OK, MessageBoxImage.Error);
            return 1;
        }
    }
}
