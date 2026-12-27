# End-to-end (e2e) testing how-to for a HoloLens 1 app

This is a worked example of the layered e2e approach described in the
[hololens-1-skill](../.github/skills/hololens-1-skill/SKILL.md). It uses
[HololensGo](https://github.com/turbolego/HololensGo) as the concrete case, but
the pattern applies to any HoloLens 1 UWP app: logic tests on the host, a
lifecycle check through the Device Portal, and a desktop harness with a loopback
HTTP readout when the on-device readout is blocked.

> Reminder: these are **application E2E** checks. The repository's own regressions
> (`Test-XdeCursor`, `Test-XdeNetwork`, `Test-XdeLauncher`, …) are **host regression
> checks** for the emulator patch itself, not application E2E. Booting or passing
> host regressions alone does not prove the app runs or that simulation input works.

## The three layers

```mermaid
flowchart TB
  L1["Layer 1: logic/portable e2e<br/>(host, fast, no emulator)<br/>real GameSession/Potato, fixed substeps"]
  L2["Layer 2: lifecycle e2e<br/>(Device Portal)<br/>deploy -> launch -> running -> stable"]
  L3["Layer 3: desktop harness + HTTP readout<br/>(host)<br/>autoplay driver -> /state, /headshot"]
  L1 -->|"logic passes before deploy"| L2
  L2 -->|"app runs"| L3
  L3 -.->|"on-device readout blocked (UWP)<br/>desktop harness = partial substitute"| L3
```

Use Layer 1 for exact logic assertions (fast feedback), Layer 2 to prove the
deployed app runs and stays up, and Layer 3 to prove input→score and bonuses on
a desktop build. Do not skip Layer 1 because the app "just works" in a manual
session, and do not claim on-device verification from a QGA-only result.

## Layer 1 — portable/logic e2e (host, no emulator)

1. Put the logic under test in classes that do not depend on the UWP sandbox
   (e.g. `GameSession`, `Potato`, scoring, combo/respawn, budget, headshot
   bonus). Expose deterministic input/output so tests can set exact states.
2. Add a portable test project that references those classes and runs on the host
   (.NET test runner). Keep inputs fixed and substeps deterministic so scores are
   exact, not ranges.
3. Cover the behaviors that break in practice: budget enforcement/free, combo
   escalation→respawn→miss reset, bouncing targets, drift, frame determinism,
   stress with an exact score, a differential combo-ramp test, combo-reward
   scaling-then-cap, the autoplay driver, and the perfect-throw (headshot) case
   (center hit scores the base + bonus; an edge hit scores without it).
4. Run the suite and require green before deploying. Example (HololensGo):
   **38/38 pass**, including a perfect-throw test that scores 250 with the +150
   headshot bonus vs. 125 with no bonus on the edge pair.

```text
dotnet test HololensGo.Tests            # expect: all pass (e.g. 38/38)
```

If a test asserts an exact score and the app's scoring changes, update the test
with the new contract deliberately — do not loosen it to a range just to make it
pass.

## Layer 2 — app lifecycle e2e (Device Portal)

1. Build/sign the appx for the emulator (x86 for HoloLens 1), and make sure the
   signing certificate is trusted on the guest.
2. Deploy/launch the app and verify it end to end through the Device Portal:
   - Boot the guest and confirm the VM is running (NIC MAC/IP, Device Portal on
     port 80).
   - Reinstall/launch the package; verify it appears in
     `/api/app/packagemanager/packages`.
   - Launch it via `/api/taskmanager/app`.
   - Verify the process is running via `/api/resourcemanager/processes`
     (`IsRunning=true`).
   - Run a stability loop: repeated process checks over N seconds; report
     PASS/FAIL with a non-zero exit code on failure.
3. Do not gate on `/api/users/activeuser` (it can be empty even when the app
   runs). Run the script by uploading it to `C:\HermesWorkspace\` and executing
   it there (the upload+exec path is reliable; some direct `holo-run` variants
   hit a SHA-256 upload mismatch).
4. This proves the deployed app runs — not that simulation input or full
   gameplay works. Keep that distinction in the report.

Example (HololensGo): `e2e-holodeploy.ps1` → lifecycle **PASS** (PID ~4740,
stable 25 s) after deploying build `58271dc`.

## Layer 3 — desktop harness with loopback HTTP readout (host)

Use this when the app is UWP and you cannot read its exported state from the host
(see the limitation below). The harness runs the app's real logic plus the
autoplay driver on the desktop and serves the state over loopback HTTP.

1. Autoplay driver: throw fast from head height `(0,1.6,0)` aimed at the live
   target, using the **full delta including the downward component** (a pure
   `(0,0,-40)` velocity misses a floor-level target at y=0), speed capped
   (e.g. `dist/0.15` cap 50), budget-limited (`MaxActivePotatoes`), on a fixed
   interval (e.g. 0.4 s) after a short delay.
2. State export: write `LocalState\hololensgo_state.txt` every 0.5 s and expose a
   loopback TCP `:8099` `/state` endpoint (raw Socket API for .NET Native)
   returning `Score/Combo/Hits/Misses/BestCombo/TargetVisible/Potatoes/Elapsed/
   TargetX/Y/Z`.
3. Isolated readout endpoint: a `/headshot` endpoint that runs a fresh drift-free
   session through a deterministic headshot (center) + edge (0.1 m off) pair aimed
   from head height with the downward component, returning the score plus the
   bonus delta. A center hit scores **+150** (headshot bonus) vs. an edge hit with
   no bonus (e.g. **375 vs. 225**), proving the bonus via HTTP readout on the host.
4. The live `/state` is dominated by the autoplay score, so isolate the bonus
   behind `/headshot` (or a deterministic reset/read) rather than asserting on
   the live autoplay score.

Example (HololensGo): `/headshot` → `Score=375;Combo=2;Hits=2;Misses=0;
HeadshotBonus=150`, PASS. The desktop harness demonstrates the autoplay + HTTP
readout e2e on the host (PASS).

## On-device readout limitation (UWP)

Reading the app's exported state back from the host is blocked by the UWP
sandbox: the app runs under the default HoloLens user, the QGA exec runs as
LocalSystem (so it cannot per-user install for another account like
`DESKTOP-FQ323GV` — rejected `0x80073CF9`), UWP refuses loopback `:8099`, and
the Device Portal cannot traverse the package `LocalState`. Use the desktop
harness (Layer 3) as the partial substitute; a desktop (non-UWP) build or a
shared-user run would be needed for a true on-device readout. Report this
limitation rather than claiming on-device verification.

## e2e structure and assertions

- Prefer deterministic, fixed-substep logic e2e (Layer 1) for exact assertions;
  lifecycle e2e (Layer 2) for deploy/run/stability; harness readout (Layer 3)
  to prove input→score and bonuses on a desktop build.
- Verify side-effect files and structured result JSON, not just exit codes. A
  missing UI inspection or runtime verification must be reported, not claimed.
- Air-tap automation, location consent, and full application E2E on the physical
  device/emulator are **not claimed to pass**. Boot or host regressions alone are
  insufficient.

See the [skill](../.github/skills/hololens-1-skill/SKILL.md) for the full
layered description, and the repo README for the distinction between host
regressions and application E2E.
