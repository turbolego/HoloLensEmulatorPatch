param(
    [Parameter(Mandatory = $true)][string]$EmulatorDirectory,
    [switch]$ExpectPatched
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop' -or
    [Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    throw 'Run with Windows PowerShell 5.1 -STA.'
}

Add-Type -AssemblyName WindowsBase, PresentationCore, PresentationFramework, System.Xaml
$code = @'
using System;
using System.ComponentModel;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Windows;
using System.Windows.Input;
using System.Windows.Threading;

public static class XdeCursorRegression
{
    static Exception Unwrap(Exception error)
    {
        while (error is TargetInvocationException && error.InnerException != null)
            error = error.InnerException;
        return error;
    }

    static void Check(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    static Exception Worker(Action action)
    {
        Exception failure = null;
        var thread = new Thread(() => {
            try { action(); }
            catch (Exception error) { failure = Unwrap(error); }
        });
        thread.IsBackground = true;
        thread.Start();
        Check(thread.Join(5000), "Worker blocked: possible synchronous dispatcher deadlock.");
        return failure;
    }

    static void DrainDispatcher()
    {
        var frame = new DispatcherFrame();
        Dispatcher.CurrentDispatcher.BeginInvoke(DispatcherPriority.Background,
            new Action(() => frame.Continue = false));
        Dispatcher.PushFrame(frame);
    }

    static Cursor Expected(int mode)
    {
        if (mode <= 1) return Cursors.Arrow;
        if (mode == 4) return Cursors.Pen;
        return Cursors.Hand;
    }

    public static string Run(string directory, bool patched)
    {
        var executable = Assembly.LoadFrom(Path.Combine(directory, "XDE.exe"));
        var settingsAssembly = Assembly.LoadFrom(Path.Combine(directory, "Microsoft.Xde.Base.dll"));
        var controlType = executable.GetType("Microsoft.Xde.Client.DisplayControl", true);
        var settingsType = settingsAssembly.GetType("Microsoft.Xde.Base.InputSettings", true);
        var control = (FrameworkElement)Activator.CreateInstance(controlType);
        var settings = Activator.CreateInstance(settingsType);
        var flags = BindingFlags.Instance | BindingFlags.NonPublic;
        controlType.GetField("inputSettings", flags).SetValue(control, settings);
        var update = controlType.GetMethod("UpdateCursor", flags);
        var handler = controlType.GetMethod("InputSettings_PropertyChanged", flags);
        var touchMode = settingsType.GetProperty("TouchMode");
        var callback = Delegate.CreateDelegate(typeof(PropertyChangedEventHandler), control, handler);
        settingsType.GetEvent("PropertyChanged").AddEventHandler(settings, callback);
        Action<int> setMode = mode =>
            touchMode.SetValue(settings, Enum.ToObject(touchMode.PropertyType, mode), null);

        for (int mode = 0; mode <= 4; mode++) {
            setMode(mode);
            update.Invoke(control, null);
            Check(Object.ReferenceEquals(control.Cursor, Expected(mode)),
                "UI-thread cursor selection changed for mode " + mode + ": " + control.Cursor);
        }

        int workerChecks = patched ? 5 : 1;
        for (int mode = 0; mode < workerChecks; mode++) {
            control.Cursor = Cursors.Wait;
            int currentMode = mode;
            var failure = Worker(() => setMode(currentMode));
            if (!patched) {
                Check(failure is InvalidOperationException,
                    "Original executable did not reproduce the cross-thread failure: " + failure);
            } else {
                Check(failure == null, "Patched worker failed: " + failure);
                Check(Object.ReferenceEquals(control.Cursor, Cursors.Wait),
                    "Cursor changed before the UI dispatcher processed the update.");
                DrainDispatcher();
                Check(Object.ReferenceEquals(control.Cursor, Expected(mode)),
                    "Queued cursor update did not execute for mode " + mode);
            }
        }

        control.Cursor = Cursors.Wait;
        var unrelatedFailure = Worker(() => handler.Invoke(control,
            new object[] { settings, new PropertyChangedEventArgs("TouchPressure") }));
        Check(unrelatedFailure == null, "Unrelated notification failed.");
        DrainDispatcher();
        Check(Object.ReferenceEquals(control.Cursor, Cursors.Wait),
            "Unrelated notification changed the cursor.");
        Dispatcher.CurrentDispatcher.InvokeShutdown();
        return patched
            ? "PASS: 5 UI cursor cases, 5 asynchronous worker/event cases, 1 unrelated-event case."
            : "PASS: 5 original UI cursor cases; original worker crash reproduced; unrelated event unchanged.";
    }
}
'@
Add-Type -TypeDefinition $code -ReferencedAssemblies @(
    'System.dll',
    'System.Core.dll',
    [System.Windows.Threading.Dispatcher].Assembly.Location,
    [System.Windows.FrameworkElement].Assembly.Location,
    [System.Windows.Input.Cursor].Assembly.Location,
    [System.Windows.Markup.IQueryAmbient].Assembly.Location
)
[XdeCursorRegression]::Run((Resolve-Path -LiteralPath $EmulatorDirectory).Path, $ExpectPatched.IsPresent)
