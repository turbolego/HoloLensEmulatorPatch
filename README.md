# HoloLens 1 Emulator Compatibility Patch

[![Get it from Microsoft](https://get.microsoft.com/images/en-us%20dark.svg)](https://apps.microsoft.com/detail/9mwst2vc7s2s?hl=en-GB&gl=NO)

[![GitHub Pages Build](https://github.com/turbolego/HoloLensEmulatorPatch/actions/workflows/pages/pages-build-deployment/badge.svg)](https://github.com/turbolego/HoloLensEmulatorPatch/actions/workflows/pages/pages-build-deployment)
[![Store Submission](https://github.com/turbolego/HoloLensEmulatorPatch/actions/workflows/store-submission.yml/badge.svg)](https://github.com/turbolego/HoloLensEmulatorPatch/actions/workflows/store-submission.yml)

Reproducible local repairs for the **HoloLens (1st gen) emulator 10.0.17763.134**
on affected Windows hosts. This is an unsupported community workaround, not a
Microsoft update. It does not patch HoloLens 2 or application code.

Install Microsoft's emulator first. This repository contains the patch sources,
regression tests and the permitted patching dependency, **not Microsoft's XDE
binaries, the emulator installer, VM disks or a prepatched emulator**. All
modified Microsoft files are generated locally from your installation.

If Microsoft's HoloLens 1 emulator is already installed, open **HoloLens 1
Emulator Control** and click **Build patched emulator** beside **Launch
original**. Approve the administrator prompt. When the build completes, click
**Launch patched**. No terminal commands or separate patching tools are needed.
The app creates a separate patched copy and leaves the installed Microsoft
files untouched. It does not install Microsoft's emulator; unsupported source
files or an existing patched destination are refused.

<img width="843" height="726" alt="Skjermbilde 2026-12-15 101351" src="https://github.com/user-attachments/assets/3a57e48c-b0fd-4576-8ea8-cadff2f59c5b" />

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

& $windowsPowerShell -NoProfile `
    -File (Join-Path $repo 'scripts\Test-XdeLauncher.ps1')
if ($LASTEXITCODE -ne 0) { throw 'Launcher regression failed.' }
```

- Cursor: 11 cases covering unchanged UI-thread selection, nonblocking
  worker-thread notifications, dispatcher execution and unrelated notifications.
- Network: the actual XDE API must match the Default Switch host address/mask
  and reject an unrelated MAC. A usable Default Switch IPv4 adapter is required.
- Launcher: checks both modes and failure guards with mocked process launches;
  it does not start the emulator.
- The optional preservation case uses an **existing** `Microsoft Emulator NAT
  Switch`. If absent, it explicitly warns that the case was skipped and reports
  `LegacyWmiAdapterPreserved: null`. It does not create a switch.

Omitting `-ExpectPatched` tests the original failure conditions against an
original installation; that baseline is only appropriate on a reproducing host.
These are host regression checks, not application E2E tests. For a concrete
application E2E how-to (logic tests, Device Portal lifecycle, and a desktop
harness with loopback HTTP readout, plus the UWP readout limitation), see
[docs/e2e-testing.md](docs/e2e-testing.md).

## Compare the original and patched emulator

### WPF control panel

Build the control panel with Windows PowerShell 5.1 from the repository root:

```powershell
& "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile `
    -File .\scripts\Build-XdeGui.ps1
if ($LASTEXITCODE -ne 0) { throw 'Control panel build failed.' }
```

The build embeds the HoloLens app artwork as a multi-size executable icon.

Run `artifacts\HoloLensEmulatorGui.exe`. Edit the original folder, patched
folder, or VHD path if necessary. Choose **Build patched emulator** to create a
separate patched copy from the verified installed Microsoft files; the app
requests administrator approval for this operation. Then choose **Launch
original** or **Launch patched**. **Refresh diagnostics** shows the current
paths, file availability, administrator status and running XDE processes. The
activity log shows build and launcher output and errors; a successful launcher
exit does not prove the guest or simulation input is working.

The **Setup status** row updates when you change a path or refresh diagnostics.
✅ means the supported Microsoft XDE files, emulator image, patched-copy files,
or current Copilot skill were detected; ❌ means missing, unsupported,
incomplete, stale, or inaccessible. These checks do not prove that the VM has
booted or that simulation input works.

Choose **Light**, **Dark**, or **Y2K** from the theme row. The first launch
follows the Windows app theme; later selections are saved per user. Y2K mode
adds the terminal-style log and marquee, and its optional generated chiptune is
off by default. Music uses the Windows system output and volume; the app has no
separate volume control. Windows reduced-motion settings disable marquee
movement.

The **Install Copilot skill** button installs the personal skill for the Windows
account running the GUI. Set **Skill repository** to an absolute path to this
checkout, containing the installer, CLI and skill source. A standalone build
defaults to its checkout; an MSIX build packages the skill installer, CLI and
skill source and defaults the repository to the installed app directory. The
checkout must remain available
after installation. Existing skill files are replaced only after confirmation.
The displayed skill status distinguishes current, missing, incomplete, outdated,
or differently configured installations; use **Refresh diagnostics** to detect
external changes. The activity log shows installer output and errors. Start a
new Copilot session to use the skill; installing it does not itself configure
Visual Studio's deployment target or start the emulator.

Diagnostics do not open the VHD: a disk-access probe during XDE startup can
compete with XDE's exclusive access. Launch, install and refresh buttons are
disabled while a launch or installation is in progress. A progress indicator
and live activity-log entries show the build or launch checks. If XDE, the VM,
or a locked VHD indicates that the previous instance may still be closing, the
GUI offers retry buttons for either launch mode.

The GUI sends only the selected directories and dependency paths to its fixed
elevated helpers. The launch helper forwards the selected directory to the
guarded launcher; the build helper invokes the existing guarded repair scripts,
which verify the Microsoft source signatures and hashes and refuse to overwrite
an existing destination. Build and launch output is written to
`%LOCALAPPDATA%\Microsoft\HoloLensEmulatorPatch\Logs`. If no log is created,
the GUI reports that the helper failed before producing a log.

The compiled WPF executable normally lives in `artifacts` and uses the bundled
Windows PowerShell 5.1 scripts and Mono.Cecil dependency to build/launch the
patched copy. The MSIX package includes these patching components plus the skill
installer, CLI and skill source so both **Build patched emulator** and **Install
Copilot skill** work out of the box; the repository defaults to the installed
app directory. The repository also includes an MSIX packaging workflow below.
No emulator binaries, VM images, or Microsoft emulator installer are included
in either build.

To check GUI argument quoting, path validation and skill installation without
starting XDE or modifying the real personal skill:

```powershell
& "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA `
    -File .\scripts\Test-XdeGui.ps1
if ($LASTEXITCODE -ne 0) { throw 'Control panel regression failed.' }

& "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile `
    -File .\scripts\Test-XdeBuild.ps1
if ($LASTEXITCODE -ne 0) { throw 'Patch build wrapper regression failed.' }
```

### Microsoft Store MSIX

Build the MSIX draft with Windows PowerShell 5.1 and the Windows 10 SDK:

```powershell
& "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile `
    -File .\scripts\Build-XdeMsix.ps1
if ($LASTEXITCODE -ne 0) { throw 'MSIX build failed.' }

& "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile `
    -File .\scripts\Test-XdeMsix.ps1
if ($LASTEXITCODE -ne 0) { throw 'MSIX package test failed.' }
```

The local build is
`artifacts\store-package\HoloLensEmulatorControl-LocalDraft.msix`. It is an
unsigned packaging draft with a deliberately fake `.LocalDraft` identity; it
is **not** installable or ready to upload to Partner Center.

The reserved **HoloLensEmulatorPatch** product uses:

| Field | Value |
| --- | --- |
| Package identity name | `Turbolego.HoloLensEmulatorPatch` |
| Publisher | `CN=BB1A7F2A-A87C-44C8-8C14-84C6486E7E75` |
| Publisher display name | `Turbolego` |
| Package family name | `Turbolego.HoloLensEmulatorPatch_tmz4qnj6xqc4r` |
| Store product ID | `9MWST2VC7S2S` |

Store listing: [HoloLensEmulatorPatch](https://apps.microsoft.com/detail/9MWST2VC7S2S).
The Store product ID is not the MSA app ID or an Entra client ID.

To create the Store-identity package, run the following. Choose a version higher
than the latest version in Partner Center before submitting:

```powershell
& "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile `
    -File .\scripts\Build-XdeMsix.ps1 -StoreSubmission `
    -IdentityName 'Turbolego.HoloLensEmulatorPatch' `
    -Publisher 'CN=BB1A7F2A-A87C-44C8-8C14-84C6486E7E75' `
    -PublisherDisplayName 'Turbolego' `
    -DisplayName 'HoloLensEmulatorPatch' -Version '1.0.4.0'
if ($LASTEXITCODE -ne 0) { throw 'Store-identity MSIX build failed.' }
```

This writes the unsigned `artifacts\store-package\HoloLensEmulatorControl.msix`
(version `1.0.4.0` in this example) and rebuilds the GUI executable. Build
artifacts are ignored by Git and are not included in a source push. Store
distribution signing is performed by Microsoft during submission; no signing
key or certificate is embedded in this repository. A private draft identity
must never be submitted as a substitute for Partner Center identity. A Store
submission still needs the required listing details, including screenshots
and a publicly accessible privacy-policy URL, and must pass the Windows App Certification Kit and
Store certification. The package declares the restricted `runFullTrust`
capability and the app launches an elevated, fixed PowerShell helper when
needed; explain this use in the submission and expect certification review.

The [privacy policy](PRIVACY.md) describes the control panel's local
diagnostics and compatibility helper. Enter its public GitHub Pages URL in
Partner Center:
[https://turbolego.github.io/HoloLensEmulatorPatch/PRIVACY.html](https://turbolego.github.io/HoloLensEmulatorPatch/PRIVACY.html).
GitHub Pages publishes from the root of `main`; the Store workflow does not set
the URL. Review the policy against the released app and applicable legal
requirements before submitting.

The app remains a host-side emulator control panel. It does not contain or
install Microsoft's emulator, Hyper-V, VM disks, or the compatibility patch
payload. Users still need a separately installed, supported HoloLens 1
emulator and a host with Hyper-V configured. The MSIX targets Windows 10
version 2004 (build 19041) or later; the full-trust app prompts for elevation
when the launch action requires it.

See Microsoft's [MSIX Store readiness checklist](https://learn.microsoft.com/en-us/windows/apps/publish/store-readiness-checklist)
and [manual desktop-app packaging guide](https://learn.microsoft.com/en-us/windows/msix/desktop/desktop-to-uwp-manual-conversion)
for current identity, listing, signing, and certification requirements.

#### Publish through GitHub Actions

Use [Store Submission](.github/workflows/store-submission.yml) under the
repository's **Actions** tab. Choose `package-only` to build and validate the
x64 MSIX, or `submit` to publish it to the Store after the GUI, launcher, and
CLI regressions pass. Both modes upload the unsigned package as a workflow
artifact. The version is optional: leave it blank to increment the third
component of `packaging\AppxManifest.xml`, while keeping the fourth segment at
`0`. On successful submission, the workflow commits the selected version back
to that manifest so the next run increments from it. You can instead provide a
four-part version greater than the manifest version with revision `0`.

The workflow already contains this product's public package identity, publisher,
reserved display name, and Store ID `9MWST2VC7S2S`. No repository identity
variables or `PRODUCT_ID` secret are needed.

Add these **repository secrets** using the same names as the example
HololensAirplaneViewer workflow:

| Secret | Value |
| --- | --- |
| `AZURE_AD_TENANT_ID` | Microsoft Entra tenant associated with Partner Center |
| `AZURE_AD_CLIENT_ID` | Entra application client ID |
| `AZURE_AD_CLIENT_SECRET` | Entra application client secret value |
| `SELLER_ID` | Partner Center seller ID |

The Entra application needs the Partner Center **Manager** role. Per
Microsoft's [Store CLI workflow prerequisites](https://learn.microsoft.com/en-us/windows/apps/publish/msstore-dev-cli/github-actions),
this automation updates an already live, free Store app; complete the first
submission and listing in Partner Center before using `submit`.

To troubleshoot Store authentication locally, run
`scripts\Debug-StoreAuth.ps1` where `msstore` is installed and on `PATH`. It
prompts for the tenant, client, seller, and client-secret value, then runs
verbose `msstore reconfigure` and a read-only `msstore apps get`. It does not
read `.env`; verbose output should be reviewed locally and redacted before
sharing. Run it on a trusted machine: the CLI receives the secret and may
retain configured credentials locally.

`submit` uses the `microsoft-store` environment, if configured, so GitHub
environment protection rules can require approval without moving the credentials
out of repository secrets. The workflow does not modify the source manifest or
create a GitHub release, and concurrent runs are serialized rather than
cancelling an active submission.

The workflow's archive checks are not Windows App Certification Kit or
clean-machine installation tests. Complete those tests and the Store listing
requirements before approving publication. Microsoft performs its own
certification and signing; successful CLI submission is not a guarantee that
the app has been certified or released.

### Command-line launchers

#### Copilot and cross-project CLI

For Copilot development and debugging in other local HoloLens 1 projects, use
the CLI and the personal [hololens-1-skill](.github/skills/hololens-1-skill/SKILL.md)
together. It covers app development and desktop UI workflows as well as the
patched emulator; it is not an automatic Visual Studio deployment setting.
Install it once from this repository with Windows PowerShell 5.1 (no
administrator rights needed):

```powershell
& "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile `
    -File .\scripts\Install-CopilotSkill.ps1
if ($LASTEXITCODE -ne 0) { throw 'Skill installation failed.' }
```

This copies the skill to `%USERPROFILE%\.copilot\skills\hololens-1-skill`
and records this checkout's absolute path in `patch-root.txt`. The checkout
must remain available; rerun the installer with `-Force` to update those two
files after changing the skill or moving the checkout. The installer refuses
to replace existing files without `-Force`. Personal skills apply across local
projects, not remote machines or cloud agents. See
[GitHub's agent skill documentation](https://docs.github.com/en/copilot/how-tos/copilot-on-github/customize-copilot/customize-cloud-agent/add-skills).

Start a new Copilot session in a HoloLens project and use, for example:

> Use the hololens-1-skill to develop and test this HoloLens 1 app on the
> patched emulator. Verify the running XDE path before deploying.

Copilot can select the skill when relevant; the prompt makes the intent
explicit. In VS Code, **Chat: Open Customizations** can show available skills.
The skill does not pre-approve terminal commands, bypass elevation, or override
Copilot's normal permissions. It also documents HoloLens 1 navigation, gestures
and switching between simulation and typing input; these are emulator-window
controls, not CLI commands.

For app development, HoloLens 1 targets UWP and uses x86 for both the physical
device and first-generation emulator. Unity projects export a UWP Visual Studio
solution; native UWP/DirectX is also an option. Check the project's Unity,
Visual Studio, SDK, and mixed-reality package versions before changing its
toolchain: HoloLens 1 documentation often covers legacy versions and does not
automatically apply to HoloLens 2, OpenXR, or newer MRTK workflows. For physical
deployment, verify the Visual Studio target and follow the project's device
pairing and USB or Wi-Fi procedure. The skill includes these distinctions and
links to Microsoft's [tool installation](https://learn.microsoft.com/en-us/windows/mixed-reality/develop/install-the-tools),
[Visual Studio deployment](https://learn.microsoft.com/en-us/windows/mixed-reality/develop/advanced-concepts/using-visual-studio),
[first-generation emulator](https://learn.microsoft.com/en-us/windows/mixed-reality/develop/advanced-concepts/using-the-hololens-emulator),
and [HoloLens 1 Unity tutorial](https://learn.microsoft.com/en-us/windows/mixed-reality/develop/unity/tutorials/holograms-100).

### ClawHub distribution

The standalone skill is configured for ClawHub distribution at
[ClawHub — hololens-1-skill](https://clawhub.ai/turbolego/skills/hololens-1-skill)
for OpenClaw-compatible agents. After the first release, install it with:

```bash
openclaw skills install turbolego/hololens-1-skill
```

Updates to `.github/skills/hololens-1-skill/SKILL.md` on `main`
automatically publish a new patch release. The workflow uploads only that
skill's files, waits for ClawHub's publication checks, syncs the `latest` tag,
and verifies the public version. Repository maintainers must add the
ClawHub owner token as the `CLAWHUB_TOKEN` Actions secret. A manual workflow
run can preview a release, create a new version, or retry the declared version
by disabling `bump_version`.

The same CLI works without Copilot from any project directory:

```powershell
$patchRoot = (Get-Content -LiteralPath "$env:USERPROFILE\.copilot\skills\hololens-1-skill\patch-root.txt" -Raw).Trim()
$cli = Join-Path $patchRoot 'scripts\XdeCli.ps1'
$ps51 = "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
& $ps51 -NoProfile -File $cli status
if ($LASTEXITCODE -ne 0) { throw 'Emulator status failed.' }
# In an elevated terminal, and only if no XDE is already running:
& $ps51 -NoProfile -File $cli start
if ($LASTEXITCODE -ne 0) { throw 'Emulator launch failed.' }
```

`status` outputs JSON with file existence, administrator status, and running
XDE process paths. `IsPatched` compares each readable process path with the
configured patched executable; `null` means the path could not be read. It does
not verify patch integrity or guest readiness. `start` delegates to the existing
guarded patched launcher and accepts `-PatchedDirectory`, `-ImagePath`, and
`-VhdAccessTimeoutSeconds`; `status` accepts the same path overrides.
For a nondefault directory, use the same override for both commands. The
launcher requires an elevated terminal and refuses to start while XDE is
already running. It does not configure project deployment or debugger
attachment: inspect the project's own instructions, verify that it targets
the running emulator rather than a physical device, and confirm the process
path after deployment. A running XDE process alone does not prove a successful
boot or working simulation input.

The CLI and installer regression does not launch a real emulator:

```powershell
& "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile `
    -File .\scripts\Test-XdeCli.ps1
if ($LASTEXITCODE -ne 0) { throw 'CLI regression failed.' }
```

#### Existing launch shortcuts

Close any existing XDE instance normally and wait for its process to exit.
Do not run two copies against the same VM/disks. After building and testing the
patch, run one of these from an elevated terminal:

```powershell
.\Launch-Original.cmd
.\Launch-Patched.cmd
```

Alternatively, right-click either file and choose **Run as administrator**.
Close XDE and wait for it to exit before launching the other mode. Both scripts
use the same named VM and installed image, so guest state persists between runs;
they do not reset or back up the VM. They refuse to launch while any XDE process
is running. The check is not a lock, so do not start both scripts simultaneously.
In each run, wait for the guest to boot and compare the **Human Input (F4)**
and **Keyboard and Mouse Input (F5)** controls and their behavior.

The original launcher checks the installed EXE and WMI hashes above. The
patched launcher checks for modified copies and the network helper, but this
is not a substitute for running both regressions. Errors are displayed in the
terminal, and double-clicked launchers pause on failure.

Before XDE starts, the shared launcher checks that the named VM is off and that
the selected VHD can be opened for **exclusive read/write access**, matching
XDE's disk-opening requirement. A shared read/write probe can succeed even when
another reader would prevent XDE from opening the disk.

For sharing/lock violations, the launcher reports that it is waiting and retries
for up to **60 seconds**, then fails explicitly without starting XDE if the disk
is still busy. Direct script callers can set `-VhdAccessTimeoutSeconds` from
0 (fail immediately) to 300. Permission and other I/O errors are not retried.

On the investigated host, a failed-restart file-I/O trace showed PolicyPak's
`PPExtensionService.exe` reading `Flash.vhd` while XDE's exclusive opens failed
with `STATUS_SHARING_VIOLATION` (`0xC0000043`). This explains how diagnostics could
show **VM Off** and writable VHD while launch still failed. Let legitimate
security scans finish; do not terminate protection services or disable security
policies. If contention persists, ask the device administrator to investigate.
The preflight is a point-in-time check, not a reservation: another process can
still open the disk after it passes.

Close XDE normally and wait for the VM to stop before switching modes. Do not
delete or rename the VHD to work around an active lock.

For non-default locations, invoke the shared script with Windows PowerShell 5.1:

```powershell
& $windowsPowerShell -NoProfile -File (Join-Path $repo 'scripts\Start-Xde.ps1') `
    -Mode Patched -PatchedDirectory $emulator -ImagePath 'C:\path\to\Flash.vhd'
```

Use `-Mode Original -OriginalDirectory 'C:\path\to\installed XDE'` for an
installation elsewhere. Both modes use the same image path and these XDE
arguments (shown here for a manual patched launch):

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

On the tested host on 2026-11-28, both launchers started the intended XDE
executable with the same VM and image arguments, and Hyper-V reported the VM
running. The original guest reached its home screen with both input controls
disabled; attempting the patched launcher while it was open was rejected.
The patched VM started after the original was closed, but its guest screen
and input controls were not rechecked in that run.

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
