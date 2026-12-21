using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;

internal sealed class EmulatorControl
{
    private const string StatusOk = "\u2705";
    private const string StatusError = "\u274C";
    private const string OriginalExeSha256 = "6FCCDC1FABBE36B4E376A6C94F7FCE486A3E2C668107FF6F420BD6838718214D";
    private const string OriginalWmiSha256 = "B475F9CD6D3804BF4767D5DC67B61E7BF3C8012C5FA5D285524091FA8B409E4D";

    private readonly Window window;
    private readonly TextBox originalDirectory;
    private readonly TextBox patchedDirectory;
    private readonly TextBox imagePath;
    private readonly TextBox skillRepository;
    private readonly TextBlock emulatorInstalledStatus;
    private readonly TextBlock emulatorImageStatus;
    private readonly TextBlock emulatorPatchedStatus;
    private readonly TextBlock skillStatus;
    private readonly TextBox diagnostics;
    private readonly TextBox log;
    private readonly ProgressBar operationProgress;
    private readonly Button launchOriginal;
    private readonly Button buildPatched;
    private readonly Button launchPatched;
    private readonly Button refreshStatus;
    private readonly Button installSkill;
    private readonly string repositoryRoot;
    private readonly string launcher;
    private readonly string elevatedLauncher;
    private readonly string elevatedBuilder;
    private readonly string powerShell;
    private readonly string skillDirectory;

    private EmulatorControl(Window window)
    {
        this.window = window;
        originalDirectory = Find<TextBox>("OriginalDirectory");
        patchedDirectory = Find<TextBox>("PatchedDirectory");
        imagePath = Find<TextBox>("ImagePath");
        skillRepository = Find<TextBox>("SkillRepository");
        emulatorInstalledStatus = Find<TextBlock>("EmulatorInstalledStatus");
        emulatorImageStatus = Find<TextBlock>("EmulatorImageStatus");
        emulatorPatchedStatus = Find<TextBlock>("EmulatorPatchedStatus");
        skillStatus = Find<TextBlock>("SkillStatus");
        diagnostics = Find<TextBox>("Diagnostics");
        log = Find<TextBox>("Log");
        operationProgress = Find<ProgressBar>("OperationProgress");
        launchOriginal = Find<Button>("LaunchOriginal");
        buildPatched = Find<Button>("BuildPatched");
        launchPatched = Find<Button>("LaunchPatched");
        refreshStatus = Find<Button>("RefreshStatus");
        installSkill = Find<Button>("InstallSkill");

        string applicationDirectory = AppDomain.CurrentDomain.BaseDirectory;
        repositoryRoot = File.Exists(Path.Combine(applicationDirectory, "scripts", "Start-Xde.ps1"))
            ? applicationDirectory
            : Path.GetFullPath(Path.Combine(applicationDirectory, ".."));
        launcher = Path.Combine(repositoryRoot, "scripts", "Start-Xde.ps1");
        elevatedLauncher = Path.Combine(repositoryRoot, "scripts", "Invoke-XdeLaunch.ps1");
        elevatedBuilder = Path.Combine(repositoryRoot, "scripts", "Invoke-XdeBuild.ps1");
        // Determine PowerShell executable: prefer Windows PowerShell if present, otherwise fall back to PowerShell Core (pwsh).
        string windowsPowerShell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),
            "System32", "WindowsPowerShell", "v1.0", "powershell.exe");
        powerShell = File.Exists(windowsPowerShell) ? windowsPowerShell : "pwsh";
        skillDirectory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
            ".copilot", "skills", "hololens-1-emulator");
        string kits = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),
            "Windows Kits", "10");
        originalDirectory.Text = Path.Combine(kits, "Microsoft XDE", "10.0.17763.0");
        patchedDirectory.Text = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Microsoft", "HoloLensEmulatorPatch", "Emulator");
        imagePath.Text = Path.Combine(kits, "Emulation", "HoloLens", "10.0.17763.0", "Flash.vhd");
        if (File.Exists(Path.Combine(repositoryRoot, ".github", "skills", "hololens-1-emulator", "SKILL.md")))
            skillRepository.Text = repositoryRoot;
        else
        {
            string config = Path.Combine(skillDirectory, "patch-root.txt");
            try
            {
                if (File.Exists(config)) skillRepository.Text = File.ReadAllText(config).Trim();
            }
            catch (IOException error) { AppendLog("Cannot read skill repository: " + error.Message); }
            catch (UnauthorizedAccessException error) { AppendLog("Cannot read skill repository: " + error.Message); }
        }

        launchOriginal.Click += delegate { Launch("Original"); };
        buildPatched.Click += delegate { BuildPatch(); };
        launchPatched.Click += delegate { Launch("Patched"); };
        refreshStatus.Click += delegate { RefreshDiagnostics(); };
        installSkill.Click += delegate { InstallSkill(); };
        originalDirectory.TextChanged += delegate { RefreshSetupStatus(); };
        patchedDirectory.TextChanged += delegate { RefreshSetupStatus(); };
        imagePath.TextChanged += delegate { RefreshSetupStatus(); };
        skillRepository.TextChanged += delegate { RefreshSkillStatus(); };
        RefreshDiagnostics();
        AppendLog("Ready. Patch builds and launch requests prompt for administrator approval when needed.");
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

    private void AppendLogOutput(string output)
    {
        foreach (string line in output.Split(new[] { "\r\n", "\n" }, StringSplitOptions.RemoveEmptyEntries))
            AppendLog(line);
    }

    private void RefreshDiagnostics()
    {
        StringBuilder text = new StringBuilder();
        text.AppendLine("Updated: " + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss"));
        text.AppendLine("Administrator: " + new WindowsPrincipal(WindowsIdentity.GetCurrent())
            .IsInRole(WindowsBuiltInRole.Administrator));
        text.AppendLine("Repository: " + repositoryRoot);
        text.AppendLine("Copilot skill: " + DescribeSkillStatus(skillRepository.Text, skillDirectory));
        text.AppendLine("Skill directory: " + skillDirectory);
        text.AppendLine("Launcher: " + launcher + " (" + FileStatus(launcher) + ")");
        text.AppendLine("Elevation wrapper: " + elevatedLauncher + " (" + FileStatus(elevatedLauncher) + ")");
        text.AppendLine("Build helper: " + elevatedBuilder + " (" + FileStatus(elevatedBuilder) + ")");
        text.AppendLine("Mono.Cecil: " + Path.Combine(repositoryRoot, "tools", "Mono.Cecil.dll")
            + " (" + FileStatus(Path.Combine(repositoryRoot, "tools", "Mono.Cecil.dll")) + ")");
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
        RefreshSetupStatus();
    }

    private void RefreshSetupStatus()
    {
        emulatorInstalledStatus.Text = DescribeOriginalEmulatorStatus(originalDirectory.Text);
        emulatorImageStatus.Text = DescribeImageStatus(imagePath.Text);
        emulatorPatchedStatus.Text = DescribePatchedEmulatorStatus(patchedDirectory.Text);
        RefreshSkillStatus();
    }

    private void RefreshSkillStatus()
    {
        skillStatus.Text = DescribeCopilotSkillStatus(skillRepository.Text, skillDirectory);
    }

    private static string DescribeOriginalEmulatorStatus(string directory)
    {
        try
        {
            directory = FullPath(directory, "Original XDE folder");
            string exe = Path.Combine(directory, "XDE.exe");
            string wmi = Path.Combine(directory, "Microsoft.Xde.Wmi.dll");
            if (!File.Exists(exe) || !File.Exists(wmi))
                return StatusError + " Emulator installed — original XDE files missing";
            if (GetSha256(exe) != OriginalExeSha256 || GetSha256(wmi) != OriginalWmiSha256)
                return StatusError + " Emulator installed — supported Microsoft build not detected";
            return StatusOk + " Emulator installed — supported Microsoft build detected";
        }
        catch (IOException error) { return StatusError + " Emulator installed — " + error.Message; }
        catch (UnauthorizedAccessException error) { return StatusError + " Emulator installed — " + error.Message; }
        catch (ArgumentException error) { return StatusError + " Emulator installed — " + error.Message; }
        catch (NotSupportedException error) { return StatusError + " Emulator installed — " + error.Message; }
        catch (System.Security.SecurityException error) { return StatusError + " Emulator installed — " + error.Message; }
        catch (CryptographicException error) { return StatusError + " Emulator installed — " + error.Message; }
    }

    private static string DescribeImageStatus(string path)
    {
        try
        {
            path = FullPath(path, "Image VHD");
            return File.Exists(path)
                ? StatusOk + " Emulator image detected"
                : StatusError + " Emulator image missing";
        }
        catch (IOException error) { return StatusError + " Emulator image — " + error.Message; }
        catch (UnauthorizedAccessException error) { return StatusError + " Emulator image — " + error.Message; }
        catch (ArgumentException error) { return StatusError + " Emulator image — " + error.Message; }
        catch (NotSupportedException error) { return StatusError + " Emulator image — " + error.Message; }
        catch (System.Security.SecurityException error) { return StatusError + " Emulator image — " + error.Message; }
    }

    private static string DescribePatchedEmulatorStatus(string directory)
    {
        try
        {
            directory = FullPath(directory, "Patched XDE folder");
            string exe = Path.Combine(directory, "XDE.exe");
            string wmi = Path.Combine(directory, "Microsoft.Xde.Wmi.dll");
            string helper = Path.Combine(directory, "Xde.NetworkCompatibility.dll");
            if (!File.Exists(exe) || !File.Exists(wmi) || !File.Exists(helper))
                return StatusError + " Emulator patched — build missing or incomplete";
            if (GetSha256(exe) == OriginalExeSha256 || GetSha256(wmi) == OriginalWmiSha256)
                return StatusError + " Emulator patched — required patch not detected";
            return StatusOk + " Emulator patched — required files detected";
        }
        catch (IOException error) { return StatusError + " Emulator patched — " + error.Message; }
        catch (UnauthorizedAccessException error) { return StatusError + " Emulator patched — " + error.Message; }
        catch (ArgumentException error) { return StatusError + " Emulator patched — " + error.Message; }
        catch (NotSupportedException error) { return StatusError + " Emulator patched — " + error.Message; }
        catch (System.Security.SecurityException error) { return StatusError + " Emulator patched — " + error.Message; }
        catch (CryptographicException error) { return StatusError + " Emulator patched — " + error.Message; }
    }

    private static string DescribeCopilotSkillStatus(string repository, string destination)
    {
        string status = DescribeSkillStatus(repository, destination);
        return status == "Installed and up to date."
            ? StatusOk + " Copilot skill installed"
            : StatusError + " Copilot skill — " + status;
    }

    private static string DescribeSkillStatus(string repository, string destination)
    {
        try
        {
            string skill = Path.Combine(destination, "SKILL.md");
            string config = Path.Combine(destination, "patch-root.txt");
            bool hasSkill = File.Exists(skill);
            bool hasConfig = File.Exists(config);
            if (!hasSkill && !hasConfig) return "Not installed (or files are inaccessible).";
            if (!hasSkill || !hasConfig) return "Incomplete installation (a skill file is missing or inaccessible).";
            string installedRoot = FullPath(File.ReadAllText(config).Trim(), "Installed skill repository");
            if (!File.Exists(Path.Combine(installedRoot, "scripts", "XdeCli.ps1")))
                return "Installed, but the configured repository CLI is missing or inaccessible: " + installedRoot;
            if (!String.IsNullOrWhiteSpace(repository))
            {
                string selectedRoot = FullPath(repository, "Skill repository");
                if (!String.Equals(installedRoot.TrimEnd('\\'), selectedRoot.TrimEnd('\\'), StringComparison.OrdinalIgnoreCase))
                    return "Installed for a different repository: " + installedRoot;
            }
            string source = Path.Combine(installedRoot, ".github", "skills", "hololens-1-emulator", "SKILL.md");
            if (!File.Exists(source)) return "Installed, but the source skill is missing or inaccessible: " + source;
            using (SHA256 hash = SHA256.Create())
            {
                string installedHash = Convert.ToBase64String(hash.ComputeHash(File.ReadAllBytes(skill)));
                string sourceHash = Convert.ToBase64String(hash.ComputeHash(File.ReadAllBytes(source)));
                return installedHash == sourceHash ? "Installed and up to date." : "Installed; update available.";
            }
        }
        catch (Exception error)
        {
            return "Status unavailable: " + error.Message;
        }
    }

    private void InstallSkill()
    {
        string root;
        string installer;
        try
        {
            root = FullPath(skillRepository.Text, "Skill repository");
            installer = Path.Combine(root, "scripts", "Install-CopilotSkill.ps1");
            if (!File.Exists(installer)) throw new FileNotFoundException("Skill installer not found.", installer);
            string cli = Path.Combine(root, "scripts", "XdeCli.ps1");
            if (!File.Exists(cli)) throw new FileNotFoundException("Skill CLI not found.", cli);
            string source = Path.Combine(root, ".github", "skills", "hololens-1-emulator", "SKILL.md");
            if (!File.Exists(source)) throw new FileNotFoundException("Skill source not found.", source);
            if (!File.Exists(powerShell)) throw new FileNotFoundException("Windows PowerShell not found.", powerShell);
        }
        catch (Exception error)
        {
            AppendLog("Cannot install Copilot skill: " + error.Message);
            RefreshSkillStatus();
            return;
        }
        bool replace = File.Exists(Path.Combine(skillDirectory, "SKILL.md"))
            || File.Exists(Path.Combine(skillDirectory, "patch-root.txt"));
        if (replace && MessageBox.Show(window,
            "Replace the existing personal skill files in " + skillDirectory + "?",
            "Install Copilot skill", MessageBoxButton.YesNo, MessageBoxImage.Question) != MessageBoxResult.Yes)
            return;

        SetControlsEnabled(false);
        AppendLog("Installing Copilot skill from " + root + ".");
        string result;
        try
        {
            // Ensure destination directory exists
            Directory.CreateDirectory(skillDirectory);
            // Copy SKILL.md
            string sourceSkill = Path.Combine(root, ".github", "skills", "hololens-1-emulator", "SKILL.md");
            string destSkill = Path.Combine(skillDirectory, "SKILL.md");
            File.Copy(sourceSkill, destSkill, true);
            // Write patch-root.txt
            string configPath = Path.Combine(skillDirectory, "patch-root.txt");
            File.WriteAllText(configPath, root);
            result = "Copilot skill installed successfully.";
        }
        catch (Exception error)
        {
            result = "Copilot skill installation failed: " + error.Message;
        }
        AppendLog(result);
        SetControlsEnabled(true);
        RefreshDiagnostics();
    }

    private void SetControlsEnabled(bool enabled)
    {
        launchOriginal.IsEnabled = enabled;
        buildPatched.IsEnabled = enabled;
        launchPatched.IsEnabled = enabled;
        refreshStatus.IsEnabled = enabled;
        installSkill.IsEnabled = enabled;
        skillRepository.IsEnabled = enabled;
        operationProgress.Visibility = enabled ? Visibility.Collapsed : Visibility.Visible;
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

    private static string GetSha256(string path)
    {
        using (SHA256 hash = SHA256.Create())
        using (FileStream stream = File.OpenRead(path))
            return BitConverter.ToString(hash.ComputeHash(stream)).Replace("-", String.Empty);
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

    private static string ReadLogDelta(string path, ref int position, bool includePartialLine)
    {
        if (!File.Exists(path)) return String.Empty;
        string contents;
        using (FileStream stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        using (StreamReader reader = new StreamReader(stream, Encoding.UTF8))
            contents = reader.ReadToEnd();
        if (contents.Length < position) position = 0;
        int end = contents.Length;
        if (!includePartialLine)
        {
            end = contents.LastIndexOf('\n');
            if (end < position) return String.Empty;
            end++;
        }
        string delta = contents.Substring(position, end - position);
        position = end;
        return delta;
    }

    private static bool IsPreviousInstanceNotClosed(string details)
    {
        return details.IndexOf("XDE is already running", StringComparison.OrdinalIgnoreCase) >= 0
            || details.IndexOf("exclusive VHD access", StringComparison.OrdinalIgnoreCase) >= 0
            || details.IndexOf("Stop it and close XDE", StringComparison.OrdinalIgnoreCase) >= 0
            || details.IndexOf("being used by another process", StringComparison.OrdinalIgnoreCase) >= 0;
    }

    private void ShowPreviousInstanceDialog()
    {
        Window dialog = new Window
        {
            Title = "Previous emulator instance may still be closing",
            Width = 540,
            SizeToContent = SizeToContent.Height,
            ResizeMode = ResizeMode.NoResize,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            Owner = window,
            ShowInTaskbar = false,
            Background = window.Background,
            Foreground = window.Foreground,
            FontFamily = window.FontFamily
        };
        StackPanel content = new StackPanel { Margin = new Thickness(18) };
        content.Children.Add(new TextBlock
        {
            Text = "The previous emulator instance may not be fully closed yet. Wait for XDE and the VM to finish shutting down or for the VHD to become available, then retry.",
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 0, 0, 16)
        });
        WrapPanel buttons = new WrapPanel
        {
            HorizontalAlignment = HorizontalAlignment.Right
        };
        string retryMode = null;
        Button retryOriginal = new Button
        {
            Content = "Retry launch original",
            Padding = new Thickness(10, 6, 10, 6),
            Margin = new Thickness(0, 0, 8, 0)
        };
        Button retryPatched = new Button
        {
            Content = "Retry launch patched",
            Padding = new Thickness(10, 6, 10, 6),
            Margin = new Thickness(0, 0, 8, 0)
        };
        Button close = new Button
        {
            Content = "Close dialog",
            Padding = new Thickness(10, 6, 10, 6),
            IsCancel = true
        };
        Style buttonStyle = window.TryFindResource(typeof(Button)) as Style;
        if (buttonStyle != null)
        {
            retryOriginal.Style = buttonStyle;
            retryPatched.Style = buttonStyle;
            close.Style = buttonStyle;
        }
        retryOriginal.Click += delegate { retryMode = "Original"; dialog.Close(); };
        retryPatched.Click += delegate { retryMode = "Patched"; dialog.Close(); };
        buttons.Children.Add(retryOriginal);
        buttons.Children.Add(retryPatched);
        buttons.Children.Add(close);
        content.Children.Add(buttons);
        dialog.Content = content;
        dialog.ShowDialog();
        if (retryMode != null)
        {
            AppendLog("Retry requested for " + retryMode + " mode.");
            Launch(retryMode);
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
        SetControlsEnabled(false);
        AppendLog("Launching " + mode + " using " + launcher + "; waiting for preflight checks to finish.");
        Task.Factory.StartNew(delegate
        {
            string result;
            string finalOutput = String.Empty;
            string failureDetails = String.Empty;
            bool offerRetry = false;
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
                    int logPosition = 0;
                    StringBuilder capturedOutput = new StringBuilder();
                    while (!process.WaitForExit(250))
                    {
                        string delta = ReadLogDelta(logPath, ref logPosition, false);
                        if (delta.Length == 0) continue;
                        capturedOutput.Append(delta);
                        window.Dispatcher.BeginInvoke(new Action(delegate { AppendLogOutput(delta); }));
                    }
                    finalOutput = ReadLogDelta(logPath, ref logPosition, true);
                    capturedOutput.Append(finalOutput);
                    failureDetails = capturedOutput.ToString();
                    result = mode + " launcher exit code: " + process.ExitCode;
                    if (!File.Exists(logPath))
                        result += Environment.NewLine + "No launch log was created. The helper may have failed before executing: " + elevatedLauncher;
                    offerRetry = process.ExitCode != 0 && IsPreviousInstanceNotClosed(failureDetails);
                }
            }
            catch (Exception error)
            {
                result = mode + " launcher failed: " + error;
            }
            window.Dispatcher.BeginInvoke(new Action(delegate
            {
                AppendLogOutput(finalOutput);
                AppendLog(result);
                SetControlsEnabled(true);
                RefreshDiagnostics();
                if (offerRetry) ShowPreviousInstanceDialog();
            }));
        });
    }

    private void BuildPatch()
    {
        string source;
        string destination;
        string cecil = Path.Combine(repositoryRoot, "tools", "Mono.Cecil.dll");
        try
        {
            source = FullPath(originalDirectory.Text, "Original XDE folder");
            destination = FullPath(patchedDirectory.Text, "Patched XDE folder");
            if (!File.Exists(elevatedBuilder))
                throw new FileNotFoundException("Patch build helper not found.", elevatedBuilder);
            if (!File.Exists(powerShell))
                throw new FileNotFoundException("Windows PowerShell not found.", powerShell);
            if (!File.Exists(cecil))
                throw new FileNotFoundException("Mono.Cecil dependency not found.", cecil);
            if (Directory.Exists(destination) || File.Exists(destination))
                throw new IOException("Patched destination already exists. Choose a new Patched XDE folder; existing files are never overwritten.");
        }
        catch (Exception error)
        {
            AppendLog("Cannot build patched emulator: " + error.Message);
            return;
        }

        MessageBoxResult confirmation = MessageBox.Show(window,
            "Build a patched copy of the inspected Microsoft XDE files?\n\n"
                + "Original: " + source + "\n"
                + "New patched copy: " + destination + "\n\n"
                + "The installed Microsoft files will not be changed. The build will stop if the source does not match the verified version or the destination already exists.",
            "Build patched emulator", MessageBoxButton.YesNo, MessageBoxImage.Question);
        if (confirmation != MessageBoxResult.Yes) return;

        string logDirectory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Microsoft", "HoloLensEmulatorPatch", "Logs");
        string logPath = Path.Combine(logDirectory, "build-" + DateTime.Now.ToString("yyyyMMdd-HHmmss-fff") + ".log");
        string arguments = "-NoProfile -NonInteractive -WindowStyle Hidden -File " + QuoteArgument(elevatedBuilder)
            + " -SourceDirectory " + QuoteArgument(source)
            + " -DestinationDirectory " + QuoteArgument(destination)
            + " -CecilPath " + QuoteArgument(cecil)
            + " -LogPath " + QuoteArgument(logPath);
        SetControlsEnabled(false);
        AppendLog("Building a patched emulator copy. Administrator approval may be requested.");
        Task.Factory.StartNew(delegate
        {
            string result;
            string finalOutput = String.Empty;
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
                    int logPosition = 0;
                    while (!process.WaitForExit(250))
                    {
                        string delta = ReadLogDelta(logPath, ref logPosition, false);
                        if (delta.Length == 0) continue;
                        window.Dispatcher.BeginInvoke(new Action(delegate { AppendLogOutput(delta); }));
                    }
                    finalOutput = ReadLogDelta(logPath, ref logPosition, true);
                    result = "Patched emulator build exit code: " + process.ExitCode;
                    if (!File.Exists(logPath))
                        result += Environment.NewLine + "No build log was created. The helper may have failed before executing: " + elevatedBuilder;
                    if (process.ExitCode == 0)
                        result += Environment.NewLine + "Patched copy: " + destination;
                }
            }
            catch (Exception error)
            {
                result = "Patched emulator build failed: " + error;
            }
            window.Dispatcher.BeginInvoke(new Action(delegate
            {
                AppendLogOutput(finalOutput);
                AppendLog(result);
                SetControlsEnabled(true);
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
                HoloLensEmulatorPatch.Gui.ThemeController.Attach(window);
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
