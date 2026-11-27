# HoloLens 1 Emulator Compatibility Patch

Reproducible local repairs for the **HoloLens (1st gen) emulator 10.0.17763.134**
on affected Windows hosts. This is an unsupported community workaround, not a
Microsoft update. It does not patch HoloLens 2 or application code.

Install Microsoft's emulator first. This repository contains the patch sources,
regression tests and the permitted patching dependency, **not Microsoft's XDE
binaries, the emulator installer, VM disks or a prepatched emulator**. All
modified Microsoft files are generated locally from your installation.

## Why the patch is required

On the tested Windows 11 build 26200 host, two independent failures prevented
usable perception-simulation input despite a booted guest and working Device
Portal:

1. **Default Switch discovery fails.** The host adapter is visible through
   modern networking APIs but absent from legacy
   `Win32_NetworkAdapterConfiguration`. XDE's
   `GetSwitchInformation(FindDefaultSwitch())` consequently returns a MAC but
   no host IPv4 address/subnet mask. Simulation does not connect, and the
   **Human Input / Keyboard and Mouse Input** buttons remain disabled.
2. **Initialization crashes when discovery succeeds.** The simulation connection
   worker raises a `TouchMode` property-change notification.
   `DisplayControl.UpdateCursor` assigns a WPF cursor on that worker instead of
   the UI thread. WPF throws `InvalidOperationException` through
   `Dispatcher.VerifyAccess`, terminating XDE.

Cold restarts did not repair discovery. A dedicated legacy NAT trial resolved
discovery but exposed the cursor crash on both launches. This patch addresses
both causes without requiring that machine-wide NAT override.

Not every host needs these repairs. A responsive display or Portal is not proof
of working simulation input.

## How it works

[Repair-XdeNetwork.ps1](scripts/Repair-XdeNetwork.ps1) invokes
[Repair-XdeCursor.ps1](scripts/Repair-XdeCursor.ps1) to copy the installed
toolchain into a new isolated directory. Mono.Cecil then modifies only two copied
assemblies:

- **`XDE.exe`:** prepend `Dispatcher.CheckAccess` to `UpdateCursor`. On the UI
  thread, retain the original cursor logic. Otherwise enqueue the update with
  asynchronous `Dispatcher.BeginInvoke` and return. A synchronous `Invoke` could
  deadlock because simulation holds its state lock during the notification.
- **`Microsoft.Xde.Wmi.dll`:** only when the legacy adapter lookup returns no
  instance, call the locally compiled helper from
  [HostAddressLookup.cs](scripts/HostAddressLookup.cs). It matches an operational
  host adapter by its exact MAC using .NET `NetworkInterface` and returns the
  paired IPv4 address/mask from one unicast entry. It excludes unsuitable
  addresses and refuses ambiguous pairs. There is no hardcoded guest/host IP,
  and successful legacy WMI lookup is unchanged.

The helper `Xde.NetworkCompatibility.dll` is compiled with the installed .NET
Framework C# compiler and strong-name signed with an ephemeral in-memory key.
The existing caller requires a strong-named dependency. No private key is saved;
helper and patched WMI hashes can differ between builds. The helper DLL is
generated, not required as a checked-in binary.

The installed originals are never overwritten. No registry override, host
network reset, signature-verification exemption or certificate trust entry is
created. The modified Microsoft copies lose their original valid signature;
strong-naming the helper does **not** make this a Microsoft-signed update.
Do not disable security checks or bypass an unsafe/unsigned-software warning.

## Prerequisites

1. Install **HoloLens (1st gen) Emulator 10.0.17763.134** using
   `HoloLensEmulatorSetup.exe` from Microsoft's
   [Install the tools](https://learn.microsoft.com/en-us/windows/mixed-reality/develop/install-the-tools)
   page: [official installer link](https://go.microsoft.com/fwlink/?linkid=2065980).
   Do not select the HoloLens 2 installer.
2. Use a Hyper-V-capable Windows installation with Hyper-V enabled.
   Microsoft's installation note requires Visual Studio 2017 for the original
   templates; with Visual Studio 2022, deselect VS templates in the emulator
   installer and follow Microsoft's Marketplace template guidance if needed.
3. Use **Windows PowerShell 5.1**, not PowerShell 7, with installed .NET
   Framework/WPF and
   `%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe`.
   The cursor repair/regression requires `-STA`.
4. Use an elevated terminal for Hyper-V diagnostics and emulator launch.
   The scripts do not install the emulator or repair disk ACLs automatically.

The installer uses directory name `10.0.17763.0`. Before copying, the scripts
require the original EXE's valid Authenticode signature and these exact SHA-256
values:

| Original file | SHA-256 |
| --- | --- |
| `XDE.exe` | `6FCCDC1FABBE36B4E376A6C94F7FCE486A3E2C668107FF6F420BD6838718214D` |
| `Microsoft.Xde.Wmi.dll` | `B475F9CD6D3804BF4767D5DC67B61E7BF3C8012C5FA5D285524091FA8B409E4D` |

Other input builds are refused. Do not remove the guards to patch an untested
version.

## Build from scratch

Clone this repository, open an elevated PowerShell terminal in its root, and
run:

```powershell
$ErrorActionPreference = 'Stop'
$repo = (Get-Location).Path
$source = 'C:\Program Files (x86)\Windows Kits\10\Microsoft XDE\10.0.17763.0'
$emulator = Join-Path $env:LOCALAPPDATA 'Microsoft\HoloLensEmulatorPatch\Emulator'
$windowsPowerShell = "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"

& $windowsPowerShell -NoProfile -STA `
    -File (Join-Path $repo 'scripts\Repair-XdeNetwork.ps1') `
    -SourceDirectory $source -DestinationDirectory $emulator `
    -CecilPath (Join-Path $repo 'tools\Mono.Cecil.dll') `
    -CursorRepairScript (Join-Path $repo 'scripts\Repair-XdeCursor.ps1')
if ($LASTEXITCODE -ne 0) { throw 'Combined patch failed.' }
```

Use a **new destination**. The patcher refuses to overwrite an existing folder or
write into the source directory. For another rebuild, change `$emulator` to a
new folder rather than deleting the working copy. Keep the complete copied
toolchain and generated helper together.

## Run the regressions

In the same terminal, run each test in a separate Windows PowerShell process:

```powershell
& $windowsPowerShell -NoProfile -STA `
    -File (Join-Path $repo 'scripts\Test-XdeCursor.ps1') `
    -EmulatorDirectory $emulator -ExpectPatched
if ($LASTEXITCODE -ne 0) { throw 'Cursor regression failed.' }

& $windowsPowerShell -NoProfile `
    -File (Join-Path $repo 'scripts\Test-XdeNetwork.ps1') `
    -EmulatorDirectory $emulator -ExpectPatched
if ($LASTEXITCODE -ne 0) { throw 'Network regression failed.' }
```

- Cursor: 11 cases covering unchanged UI-thread selection, nonblocking
  worker-thread notifications, dispatcher execution and unrelated notifications.
- Network: the actual XDE API must match the Default Switch host address/mask
  and reject an unrelated MAC. A usable Default Switch IPv4 adapter is required.
- The optional preservation case uses an **existing** `Microsoft Emulator NAT
  Switch`. If absent, it explicitly warns that the case was skipped and reports
  `LegacyWmiAdapterPreserved: null`. It does not create a switch.

Omitting `-ExpectPatched` tests the original failure conditions against an
original installation; that baseline is only appropriate on a reproducing host.
These are host regression checks, not application E2E tests.

## Launch the patched emulator

Close any existing XDE instance normally and wait for its process to exit.
Do not run two copies against the same VM/disks. From the elevated terminal:

```powershell
& (Join-Path $emulator 'XDE.exe') `
    /sku HDE `
    /name 'HoloLens 1 Emulator' `
    /vhd 'C:\Program Files (x86)\Windows Kits\10\Emulation\HoloLens\10.0.17763.0\Flash.vhd' `
    /video 1268x720 /diagonalSize 17 /memsize 2048 /showName
```

**`/sku HDE` is required.** The installed shared toolchain contains `SKUs\HDE`
but defaults to the phone SKU `WP`; omitting the argument can produce
`[XDE:040] Failed to load SKU "WP"`. Use the supplied display arguments too.

The command uses the installed image and existing named VM when available. It
does not back up or reset guest state. Adjust the image path if installed
elsewhere.

After boot:

```powershell
Get-CimInstance Win32_Process -Filter "Name='XDE.exe'" |
    Select-Object ProcessId, ExecutablePath
Get-VM -Name 'HoloLens 1 Emulator' | Select-Object Name, State
Get-VMNetworkAdapter -VMName 'HoloLens 1 Emulator' |
    Select-Object SwitchName, IPAddresses
```

If Hyper-V reports no guest addresses, read **Additional Tools > Network >
Current network settings > Emulator Adapter #1** in XDE. Do not assume a prior
IP or cached ARP entry is current. Device Portal on the tested image uses
`http://<guest-ip>/#Apps` on port 80, or HTTPS 443, not port 10080.

## Live verification and limitations

The local repaired emulator booted without the recorded cursor crash; both input
mode buttons became enabled. In **Human Input (F4)**, mouse dragging changed
simulation pose values and visibly moved the guest scene/gaze selection.

Verify this on your host, then separately verify that a right-click or Enter
air tap activates the intended highlighted control. Automated air-tap attempts
did not activate **All Apps** in the recorded session; the cause is not
established. **Air-tap automation, location consent and full application E2E
are not claimed to pass.** Booting or passing host regressions is insufficient.
Literal `Error`/`Status` labels exposed by accessibility are not, by themselves,
proof of the simulation connection state.

For an app such as
[HololensAirplaneViewer](https://github.com/turbolego/HololensAirplaneViewer),
deploy a matching x86 package, launch it from Device Portal **Apps**, confirm it
under **Running apps**, and verify permissions/rendering separately. Use matching
debug binaries and symbols for Visual Studio remote debugging.

To stop using the patch, close the isolated XDE and use the installed original
tools again. Do not copy patched files over them or remove the VM/disks.

## Included DLL and attribution

`tools\Mono.Cecil.dll` is **Mono.Cecil 0.11.5** from the installed Coverlet 6.0.2
dependency cache. Its SHA-256 is
`8B27D0A205E9216CF99118D4FA7D7862E409EE0EDB4AD3A411FBA3A0DC56CD9F`.
It is redistributed under its MIT license, included in
[tools/Mono.Cecil.LICENSE.txt](tools/Mono.Cecil.LICENSE.txt).
Upstream: [source](https://github.com/jbevain/cecil/tree/0.11.5) /
[NuGet package](https://www.nuget.org/packages/Mono.Cecil/0.11.5).

Microsoft's installer-provided assemblies and images retain their own licensing
and are intentionally not redistributed here. Generated binaries, VM images,
shortcuts and private signing material are excluded by `.gitignore`.