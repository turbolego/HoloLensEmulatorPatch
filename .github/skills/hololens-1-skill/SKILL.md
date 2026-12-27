---
name: hololens-1-skill
description: Use when developing, building, deploying, debugging, or testing applications for first-generation HoloLens, including desktop Computer Use workflows and the patched HoloLens 1 emulator.
metadata:
  version: 1.1.0
---

# HoloLens 1 app development and emulator workflows

Use for developing, building, deploying, debugging, and testing applications targeting the first-generation HoloLens. This does not cover HoloLens 2. Inspect the project's own build, deployment, and debugger procedures before acting; do not assume a framework, target device, IP address, or deployment command.

For app UI workflows, use available desktop Computer Use tooling to identify the intended application and observe its state before interacting. Keep emulator-window controls separate from app or physical-device input, and report when UI inspection, deployment, or runtime verification is unavailable.

## HoloLens 1 app development

- HoloLens 1 apps target **UWP**. Unity projects should build/export their UWP Visual Studio solution before deployment; native UWP/DirectX projects are another option. Do not select a desktop/Standalone target for a HoloLens app.
- Use **x86** for both a first-generation HoloLens device and its emulator. Do not carry over HoloLens 2's ARM/ARM64 device configuration or x64 emulator options.
- Check the repository's Unity, Visual Studio, Windows SDK, and mixed-reality package versions before changing the toolchain. HoloLens 1 guidance often describes older Unity and Visual Studio versions; do not assume current HoloLens 2 tutorials, OpenXR setup, templates, or MRTK versions apply. Microsoft's archived Unity 100 tutorial explicitly targets HoloLens 1 and Unity 2017 and warns that it may not work with newer Unity.
- For a physical device, inspect the project's deployment instructions and confirm the selected target is the device, not the emulator. Visual Studio deployment requires developer features on the HoloLens; USB deployment also needs the relevant Visual Studio UWP/device-connectivity components. For Wi-Fi, use the device's configured remote target. Do not guess its address. If pairing requests a PIN, have the user enter it directly; do not request or handle credentials.
- Build and launch successfully is not proof of correct holographic behavior. Test on the intended device/emulator, verify interaction and rendering in the running app, and report which target and checks were actually exercised.

## Patched HoloLens 1 emulator

The patch changes copied host-side XDE files; it does not change application code or automatically configure Visual Studio's deployment target.

1. Locate the patch repository. Read and trim `%USERPROFILE%\.copilot\skills\hololens-1-skill\patch-root.txt` (created by its installer); use `$env:HOLOLENS_EMULATOR_PATCH_ROOT` only if that file is absent or empty. If neither provides a repository path, ask for the repository path. Verify that `scripts\XdeCli.ps1` exists there.
2. From any project directory, run Windows PowerShell 5.1:

   ```powershell
   $patchRootFile = Join-Path $env:USERPROFILE '.copilot\skills\hololens-1-skill\patch-root.txt'
   if (Test-Path -LiteralPath $patchRootFile) {
       $patchRoot = (Get-Content -LiteralPath $patchRootFile -Raw).Trim()
   }
   if (-not $patchRoot) { $patchRoot = $env:HOLOLENS_EMULATOR_PATCH_ROOT }
   if (-not $patchRoot -or -not (Test-Path -LiteralPath (Join-Path $patchRoot 'scripts\XdeCli.ps1'))) { throw 'Patch repository not found. Ask the user for the repository path.' }
   & "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -File (Join-Path $patchRoot 'scripts\XdeCli.ps1') status
   if ($LASTEXITCODE -ne 0) { throw 'Emulator status failed.' }
   ```

   When using the environment-variable fallback, set `$patchRoot` from that variable instead. Status is JSON. Confirm the patched XDE executable and the patched VM image exist at the paths reported in the status output. If either path is missing or unreadable, follow row 5 of the table and do not launch XDE. Inspect `Processes`: an entry with `IsPatched: true` identifies the configured patched XDE path. `IsPatched: null` means the process path was unavailable, not that it is patched. Status does not prove that the patch regressions passed, the VM is booted, or simulation input works.
3. Check `Processes` and follow the matching row:

   | # | State | Action | Report |
   | --- | --- | --- | --- |
   | 1 | Patched XDE running | Reuse it; do not start a second copy. | Report the configured patched XDE path. |
   | 2 | Another XDE running | Do not stop it or start another; ask the user to close it normally before switching. | Tell the user that another XDE is running. |
   | 3 | No XDE running and elevation available | Start the patched emulator from an elevated Windows PowerShell 5.1 terminal. | Report whether launch succeeded. |
   | 4 | No XDE running and elevation unavailable | Do not start it; provide the required command and ask the user to run it elevated. | Explain that elevation is required. |
   | 5 | Required patch files missing | Follow the patch repository README's build and regression steps. | Surface any failures. |

   For row 3, run:

   ```powershell
   & "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -File (Join-Path $patchRoot 'scripts\XdeCli.ps1') start
   if ($LASTEXITCODE -ne 0) { throw 'Patched emulator launch failed.' }
   ```

   Do not bypass preflight or security warnings, stop unrelated processes, or silently fall back to original XDE.
4. Wait for the guest to boot, rerun `status`, and confirm the actual XDE path. Use the current project's own build, deployment and debugger procedures to target the running HoloLens 1 emulator. Inspect those procedures rather than assuming a particular package, IP address, debugger, or deployment command. Some projects' deployment scripts target physical devices: do not run them against a device when the requested target is the emulator. Starting patched XDE does not guarantee Visual Studio will reuse it; check the target and running path after deployment. If the running XDE path is not the configured patched path, or `IsPatched` is not true, stop before testing, report the mismatch with the observed path, and do not claim patched verification. Do not stop or restart XDE without user confirmation. Before deploying, confirm the Visual Studio solution platform is x86 and the deployment target is the HoloLens emulator (the emulator target in the Debug target dropdown, or the equivalent for the project). If the target is unclear or set to a device, ask the user to select the emulator before continuing. Report unverified deployment, attachment, boot, or simulation input honestly.

## Emulator movement and gestures

These are emulator-window keyboard and mouse controls, not commands accepted by `XdeCli.ps1`. Wait for the guest and simulation input to be ready. Focus the emulator viewport and choose **Human Input** (F4 in the tested HoloLens 1 build) before navigating. If the input buttons are disabled or input does not work, report that instead of assuming the patch or boot succeeded.

| Action | Input |
| --- | --- |
| Walk forward, left, back, right | W, A, S, D |
| Move up / down | Page Up / Page Down |
| Look up, down, left, right | Arrow keys, or drag with the left mouse button |
| Move or rotate faster / slower | Hold Shift / Ctrl while moving or rotating |
| Air tap / select | Enter or right-click |
| Bloom / system gesture | F2 or Windows key |
| Scroll / drag | Hold Alt and the right mouse button, then drag up or down |
| Reset simulated sensors | Esc |
| Cycle positional tracking modes | T or F3 |

For typing, select **Keyboard and Mouse Input** (F5 in the tested HoloLens 1 build), then focus the guest text field. Return to **Human Input** to navigate. F4 is not a typing-mode toggle in this tested HoloLens 1 workflow. Do not copy the HoloLens 2 simulation panel's F4 instructions into this workflow.

If asked to operate the emulator, use an available desktop interaction tool and its permission rules; confirm the target window and mode before sending input, release held keys/buttons, and observe the resulting guest state. If desktop interaction or focus is unavailable, give the user the controls instead of claiming the action happened. Do not type credentials or send keys to an unrelated window.

References: [Microsoft's basic emulator input and HoloLens 1 toolbar](https://learn.microsoft.com/en-us/windows/mixed-reality/develop/advanced-concepts/using-the-hololens-emulator) and [advanced simulation inputs](https://learn.microsoft.com/en-us/windows/mixed-reality/develop/advanced-concepts/advanced-hololens-emulator-and-mixed-reality-simulator-input).

## End-to-end (e2e) testing for Hololens apps

The patched emulator lets you drive a real HoloLens 1 app. Use a layered e2e approach and report which layer each check exercises — "build/launch succeeds" is not proof of correct behavior.

### Layer 1 — Portable/logic e2e (host, fast, no emulator)
Test the renderer-independent logic (GameSession, Potato, scoring, combo/respawn, headshot bonus, budget) against the real classes on the host with a portable test project. This is the fastest feedback loop and catches logic bugs before deployment. Example (HololensGo): a 38/38 suite covering budget enforcement/free, combo escalation→respawn→miss reset, bouncing targets, drift, frame determinism, a stress test with exact score, a differential combo-ramp test, a combo-reward-scaling-then-cap test, an autoplay-driver test, and a perfect-throw (headshot) test (center hit 250 with +150; edge hit 125 with no bonus). Use fixed substeps and deterministic inputs; assert exact scores rather than ranges where possible.

### Layer 2 — App lifecycle e2e (Device Portal)
Deploy the appx to the emulator and verify it runs end to end through the Device Portal. `e2e-holodeploy.ps1`: boot → reinstall/launch → verify the package is in `/api/app/packagemanager/packages` → launch via `/api/taskmanager/app` → verify the process is running via `/api/resourcemanager/processes` (`IsRunning=true`) → run a stability loop (repeated process checks over N seconds) → report PASS/FAIL exit code. Do not gate on `/api/users/activeuser`. Run by uploading to `C:\HermesWorkspace\` then `win exec powershell -File C:\HermesWorkspace\e2e-holodeploy.ps1` (the upload+exec path is reliable; some `win holo-run` variants hit a SHA-256 upload mismatch). This verifies the deployed app runs, not that simulation input or full gameplay works.

### Layer 3 — Desktop harness with loopback HTTP readout (host, verifies input→score)
Run a desktop harness that uses the real app logic (GameSession/Potato) plus the app's autoplay driver, and serve the state over loopback HTTP so the host can read input→score without the UWP sandbox. This is the partial substitute when the on-device readout is blocked.
- Autoplay driver: throw fast from head height (0,1.6,0) aimed at the live target, using the full delta including the downward component (a pure `(0,0,-40)` velocity misses a floor-level target at y=0), speed capped (e.g. dist/0.15 cap 50), budget-limited (MaxActivePotatoes), on a fixed interval (e.g. 0.4s) after a short delay.
- State export: a `GetStateLine`/`ExportState` writing `LocalState\hololensgo_state.txt` every 0.5s, plus a loopback TCP :8099 `/state` endpoint (raw Socket API for .NET Native) returning `Score/Combo/Hits/Misses/BestCombo/TargetVisible/Potatoes/Elapsed/TargetX/Y/Z`.
- Isolated readout endpoint: a `/headshot` endpoint that runs a fresh drift-free GameSession through a deterministic headshot (center) + edge (0.1m off) pair aimed from head height with the downward component, returning the score plus the bonus delta. A center hit scores +150 (headshot bonus) vs. an edge hit with no bonus (e.g. 375 vs. a 225 no-bonus baseline), proving the bonus via HTTP readout on the host.
- The desktop harness demonstrates the autoplay + HTTP readout e2e on the host (PASS); the live `/state` endpoint is dominated by the autoplay score, so isolate the headshot bonus behind `/headshot` (or a deterministic reset/read) rather than the live autoplay score.

### On-device readout limitation (UWP)
Reading the app's exported state back from the host is blocked by the UWP sandbox: the holographic app runs under the default HoloLens user, the QGA exec runs as LocalSystem (so it cannot per-user install for another account like DESKTOP-FQ323GV — rejected 0x80073CF9), UWP refuses loopback :8099, and the Device Portal cannot traverse the package LocalState. Use the desktop harness (Layer 3) as the partial substitute; a desktop (non-UWP) build or running under a shared user would be needed for a true on-device readout. Report this limitation rather than claiming on-device verification.

### e2e structure and assertions
- Prefer deterministic, fixed-substep logic e2e (Layer 1) for exact assertions; use the lifecycle e2e (Layer 2) for deploy/run/stability; use the harness readout (Layer 3) to prove input→score and bonuses on a desktop build.
- Structure requests/assertions so a missing UI inspection or runtime verification is reported, not claimed. Verify side-effect files and structured result JSON, not just exit codes. Air-tap automation, location consent, and full application E2E on the physical device/emulator are not claimed to pass; boot or host regressions alone are insufficient.

Example user prompt: "Use the hololens-1-skill to develop and test this HoloLens 1 app on the patched emulator. Verify the running XDE path before deploying."
