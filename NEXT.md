# NEXT

## Current Status
- Baseline pushed to https://github.com/NatolM09/fleetgame.git (commit `fa897d1` on `main`).
- Stage 4 Slice 1 passed locally.
- Stage 4 Slice 2 verified (`verify_slice2.gd` passed, exit code `0`) and committed on `main` (`0e90a47`).
- Stage 4 Slice 3 verified (`verify_slice2.gd` and `verify_slice3.gd` passed, exit code `0`) and pushed to `origin/main` (`cd2d877`).
- Stage 4 Slice 4 verified (`verify_slice2.gd`, `verify_slice3.gd`, and `verify_slice4.gd` passed, exit code `0`) and pushed to `origin/main` (`95604c5`).
- Stage 4 Slice 5 verified (`verify_slice2.gd` through `verify_slice5.gd` passed, exit code `0`) and pushed to `origin/main` (`47d4149`).
- Stage 4 Wrap-up / Stage 5 Entry (Slice 6) verified (`verify_slice2.gd` through `verify_slice6.gd` passed, exit code `0`) and pushed to `origin/main` (`6079cc3`).
- Stage 5 Slice 7 verified (`verify_slice2.gd` through `verify_slice7.gd` passed, exit code `0`) and committed on `main`.
- Stage 5 Slice 8 implemented (pending local Godot 4.8 verification):
  - `src/scripts/title_screen.gd` & `src/scenes/title_screen.tscn`: minimal `Control` entry scene with `Start Campaign` (`act1_m01`), Mission Select buttons (`act1_m01`, `act1_m02`), and `Continue / Debrief` (enabled only when a saved summary exists in `CampaignPersistence`).
  - `project.godot` left untouched (`res://scenes/smoke_test.tscn` remains the default main scene so headless regressions and quick-launch combat stay unchanged; run `res://scenes/title_screen.tscn` directly or switch `run/main_scene` once packaging).
  - `src/scripts/verify_slice8.gd`: strictly typed headless `SceneTree` check covering button wiring, mission selection handoff into `CampaignPersistence`, and Continue button gating.
  - `src/scripts/verify_slice2.gd` through `verify_slice7.gd`: preserved unmodified as regression checks.

## Single Next Task (Stage 5 Next Slice)
Verify `verify_slice2.gd` through `verify_slice8.gd` in Godot 4.8, commit to Git, then add `data/missions/act1_m03.json` ("Signal Drift") plus minimal data-driven in-battle trigger dialogue display per `design/story.md`.

## Constraints & Reminders
- Read design/GDD.md before making gameplay or schema changes (per AGENTS.md).
- Keep simulation logic data-driven via data/ and decoupled from editor cache files.
