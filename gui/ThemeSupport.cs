using System;
using System.Diagnostics;
using System.IO;
using System.Security;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Animation;
using Microsoft.Win32;

namespace HoloLensEmulatorPatch.Gui
{
    public enum AppTheme { Light, Dark, Y2K }

    public static class ThemeManager
    {
        static ResourceDictionary controls;
        static ResourceDictionary theme;

        public static AppTheme Current { get; private set; }

        static string ThemesDir
        {
            get { return Path.Combine(Path.GetDirectoryName(typeof(ThemeManager).Assembly.Location), "Themes"); }
        }

        static string SettingsFile
        {
            get
            {
                return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "Microsoft", "HoloLensEmulatorPatch", "gui-settings.txt");
            }
        }

        public static AppTheme SystemDefault()
        {
            try
            {
                object v = Registry.GetValue(
                    @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                    "AppsUseLightTheme", 1);
                if (v is int && (int)v == 0) return AppTheme.Dark;
            }
            catch (UnauthorizedAccessException error) { Trace.TraceError("Cannot read Windows theme preference: " + error.Message); }
            catch (SecurityException error) { Trace.TraceError("Cannot read Windows theme preference: " + error.Message); }
            return AppTheme.Light;
        }

        public static void LoadSettings(out AppTheme t, out bool music)
        {
            t = SystemDefault();
            music = false;
            try
            {
                if (!File.Exists(SettingsFile)) return;
                foreach (string line in File.ReadAllLines(SettingsFile))
                {
                    string[] kv = line.Split('=');
                    if (kv.Length != 2) continue;
                    if (kv[0] == "theme")
                    {
                        AppTheme parsed;
                        if (Enum.TryParse<AppTheme>(kv[1], true, out parsed)) t = parsed;
                    }
                    else if (kv[0] == "music") music = kv[1] == "1";
                }
            }
            catch (IOException error) { Trace.TraceError("Cannot read GUI settings: " + error.Message); }
            catch (UnauthorizedAccessException error) { Trace.TraceError("Cannot read GUI settings: " + error.Message); }
        }

        public static void SaveSettings(AppTheme t, bool music)
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(SettingsFile));
                File.WriteAllLines(SettingsFile, new[] { "theme=" + t, "music=" + (music ? "1" : "0") });
            }
            catch (IOException error) { Trace.TraceError("Cannot save GUI settings: " + error.Message); }
            catch (UnauthorizedAccessException error) { Trace.TraceError("Cannot save GUI settings: " + error.Message); }
        }

        static ResourceDictionary Load(string file)
        {
            using (FileStream s = File.OpenRead(Path.Combine(ThemesDir, file)))
                return (ResourceDictionary)XamlReader.Load(s);
        }

        public static void Apply(Window window, AppTheme t)
        {
            ResourceDictionary target = window.Resources;
            if (controls == null) controls = Load("Controls.xaml");
            if (theme != null) target.MergedDictionaries.Remove(theme);
            theme = Load(t + ".xaml");
            target.MergedDictionaries.Add(theme);
            if (!target.MergedDictionaries.Contains(controls)) target.MergedDictionaries.Add(controls);
            Current = t;
        }
    }

    // Wires the theme radio buttons, music toggle and marquee in MainWindow.xaml.
    // Call ThemeController.Attach(window) after the window is created and BEFORE window.Show().
    public static class ThemeController
    {
        static Window window;
        static RadioButton light, dark, y2k;
        static ToggleButton music;
        static Border marqueeBar;
        static Canvas marqueeCanvas;
        static TextBlock marqueeText;
        static TextBox log;

        public static void Attach(Window w)
        {
            window = w;
            light = (RadioButton)w.FindName("ThemeLight");
            dark = (RadioButton)w.FindName("ThemeDark");
            y2k = (RadioButton)w.FindName("ThemeY2K");
            music = (ToggleButton)w.FindName("MusicToggle");
            marqueeBar = (Border)w.FindName("MarqueeBar");
            marqueeCanvas = (Canvas)w.FindName("MarqueeCanvas");
            marqueeText = (TextBlock)w.FindName("MarqueeText");
            log = (TextBox)w.FindName("Log");

            AppTheme start; bool musicOn;
            ThemeManager.LoadSettings(out start, out musicOn);
            ThemeManager.Apply(w, start);

            (start == AppTheme.Dark ? dark : start == AppTheme.Y2K ? y2k : light).IsChecked = true;
            music.IsChecked = musicOn;
            Refresh();

            light.Checked += OnThemeChecked;
            dark.Checked += OnThemeChecked;
            y2k.Checked += OnThemeChecked;
            music.Click += delegate { Refresh(); Save(); };
            marqueeCanvas.SizeChanged += delegate { if (ThemeManager.Current == AppTheme.Y2K) StartMarquee(); };
            w.Loaded += delegate { if (ThemeManager.Current == AppTheme.Y2K) StartMarquee(); };
            w.Closed += delegate { Chiptune.Stop(); };
        }

        static void OnThemeChecked(object sender, RoutedEventArgs e)
        {
            AppTheme t = sender == dark ? AppTheme.Dark : sender == y2k ? AppTheme.Y2K : AppTheme.Light;
            ThemeManager.Apply(window, t);
            Refresh();
            Save();
        }

        static void Save()
        {
            ThemeManager.SaveSettings(ThemeManager.Current, music.IsChecked == true);
        }

        static void Refresh()
        {
            bool isY2K = ThemeManager.Current == AppTheme.Y2K;
            marqueeBar.Visibility = isY2K ? Visibility.Visible : Visibility.Collapsed;
            music.Visibility = isY2K ? Visibility.Visible : Visibility.Collapsed;
            if (isY2K) StartMarquee(); else StopMarquee();
            if (isY2K && music.IsChecked == true)
            {
                try
                {
                    Chiptune.Start();
                    music.Content = "♪ Music: On";
                }
                catch (InvalidOperationException error)
                {
                    music.IsChecked = false;
                    music.Content = "♪ Music: Error";
                    log.AppendText("Could not start Y2K music: " + error.Message + Environment.NewLine);
                    log.ScrollToEnd();
                }
            }
            else
            {
                Chiptune.Stop();
                music.Content = "♪ Music: Off";
            }
        }

        static void StopMarquee()
        {
            TranslateTransform tt = (TranslateTransform)marqueeText.RenderTransform;
            tt.BeginAnimation(TranslateTransform.XProperty, null);
            tt.X = 0;
        }

        static void StartMarquee()
        {
            StopMarquee();
            if (!SystemParameters.ClientAreaAnimation) return;   // respect "show animations in Windows"
            marqueeText.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            double textW = marqueeText.DesiredSize.Width;
            double areaW = marqueeCanvas.ActualWidth > 0 ? marqueeCanvas.ActualWidth : window.Width;
            DoubleAnimation a = new DoubleAnimation(areaW, -textW,
                new Duration(TimeSpan.FromSeconds((areaW + textW) / 90.0)));
            a.RepeatBehavior = RepeatBehavior.Forever;
            ((TranslateTransform)marqueeText.RenderTransform).BeginAnimation(TranslateTransform.XProperty, a);
        }
    }
}
