# STATUS: Tabula

**Frozen: 2026-12-03** (until March 2027)

## Current state
Personal Windows 10/11 setup tool (PowerShell 5.1 + WPF), v0.1.1 released 2026-11-28, CI green. The CLI and GUI both work; apps install from verified winget IDs. Only 3 of 21 tweaks are verified, so the rest are held back.

## What works / what's broken
- Works: `-Mode Auto|Apps|Tweaks|Undo|Export`, `-DryRun`, GUI (dry run, apply, install, cancel, undo), build to `dist/tabula.ps1` + SHA-256.
- Verified tweaks: dark-mode, disable-activity-history, telemetry-minimum. The other 18 are not.
- In progress at freeze (committed with this snapshot): edits to `config/tweaks.json`, `sandbox/inside.ps1`, `sandbox/verify-tweaks.ps1`, and a new `sandbox/verify-effects.ps1`. Not run through CI before the freeze; check CI on this commit.

## Remaining work
**Smallest shippable next step (0.2)**
1. Finish `sandbox/verify-effects.ps1` and verify the next batch of tweaks in Windows Sandbox (see `docs/sandbox.md`, `docs/tweaks-verification.md`).
2. Unhold the verified ones; release 0.2.

**Later**
- Verify all 21 tweaks.
- Anything left in `docs/08-build-test-plan.md`.

## Resume here
Check CI on the freeze commit, then run the sandbox flow in `docs/sandbox.md` with `verify-effects.ps1`.
