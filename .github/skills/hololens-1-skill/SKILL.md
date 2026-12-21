---
name: hololens-1-skill
description: Use when developing, building, deploying, debugging, or testing applications for first-generation HoloLens, including desktop Computer Use workflows and the patched HoloLens 1 emulator.
metadata:
  version: 1.0.0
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

1. Locate the patch repository. Read and trim `%USERPROFILE%\.copilot\skills\hololens-1-skill\patch-root.txt` (created by its installer); if it is absent, use `$env:HOLOLENS_EMULATOR_PATCH_ROOT` when set. If neither exists, ask for the repository path. Verify that `scripts\XdeCli.ps1` exists there.
2. From any project directory, run Windows PowerShell 5.1:

   ```powershell
   $patchRoot = (Get-Content -LiteralPath "$env:USERPROFILE\.copilot\skills\hololens-1-skill\patch-root.txt" -Raw).Trim()
   & "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -File (Join-Path $patchRoot 'scripts\XdeCli.ps1') status
   if ($LASTEXITCODE -ne 0) { throw 'Emulator status failed.' }
   ```

   When using the environment-variable fallback, set `$patchRoot` from that variable instead. Status is JSON. Confirm the patched files and image exist and inspect `Processes`: an entry with `IsPatched: true` identifies the configured patched XDE path. `IsPatched: null` means the process path was unavailable, not that it is patched. Status does not prove that the patch regressions passed, the VM is booted, or simulation input works.
3. If a patched XDE is already running, reuse it; do not start a second copy. If another XDE is running, do not stop it or start another automatically. Tell the user and request that they close it normally before switching. If none is running, start the patched emulator from an **elevated Windows PowerShell 5.1** terminal:

   ```powershell
   & "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -File (Join-Path $patchRoot 'scripts\XdeCli.ps1') start
   if ($LASTEXITCODE -ne 0) { throw 'Patched emulator launch failed.' }
   ```

   Do not bypass preflight or security warnings, stop unrelated processes, or silently fall back to original XDE. If elevation is unavailable, explain the required command to the user. If files are missing, use the patch repository README's build and regression steps, and surface failures.
4. Wait for the guest to boot, rerun `status`, and confirm the actual XDE path. Use the current project's own build, deployment and debugger procedures to target the running HoloLens 1 emulator. Inspect those procedures rather than assuming a particular package, IP address, debugger, or deployment command. Some projects' deployment scripts target physical devices: do not run them against a device when the requested target is the emulator. Starting patched XDE does not guarantee Visual Studio will reuse it; check the target and running path after deployment. Report unverified deployment, attachment, boot, or simulation input honestly.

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

Example user prompt: "Use the hololens-1-skill to develop and test this HoloLens 1 app on the patched emulator. Verify the running XDE path before deploying."
