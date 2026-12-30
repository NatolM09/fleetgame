# NEXT

## Current Status
- Baseline pushed to https://github.com/NatolM09/fleetgame.git (commit `fa897d1` on `main`).
- Stage 4 Slice 1 passed locally.
- Stage 4 Slice 2 verified (`verify_slice2.gd` passed, exit code `0`) and committed on `main` (`0e90a47`).
- Stage 4 Slice 3 verified (`verify_slice2.gd` and `verify_slice3.gd` passed, exit code `0`) and pushed to `origin/main` (`cd2d877`).
- Stage 4 Slice 4 verified (`verify_slice2.gd`, `verify_slice3.gd`, and `verify_slice4.gd` passed, exit code `0`) and pushed to `origin/main` (`95604c5`).
- Stage 4 Slice 5 verified (`verify_slice2.gd` through `verify_slice5.gd` passed, exit code `0`) and pushed to `origin/main` (`47d4149`).
- Stage 4 Wrap-up / Stage 5 Entry (Slice 6) verified (`verify_slice2.gd` through `verify_slice6.gd` passed, exit code `0`) and pushed to `origin/main` (`6079cc3`).
- Stage 5 Slice 7 implemented (pending local Godot 4.8 verification):
  - `data/missions/act1_m02.json`: second mission ("Foundry Wake", `starting_ore: 420`, 2 hostile waves, objective `syn_outpost_beta`).
  - `data/buildings.json`: added `syn_outpost_beta` matching `act1_m02.json`.
  - `src/scripts/campaign_persistence.gd`: added pending mission & captain carryover handoff (`set_pending_mission`, `consume_pending_mission`, `clear_pending_mission`).
  - `src/scenes/briefing_screen.tscn` & `src/scripts/briefing_screen.gd`: minimal post-mission debrief screen reading `CampaignPersistence` with `Continue to act1_m02` (enabled on `VICTORY`, carries surviving/fallen captain flags & morale) and `Retry Mission`.
  - `src/scripts/minimal_hud.gd` & `src/scripts/smoke_test.gd`: added `BtnDebrief` (`Continue / Debrief`) on `ResultBanner` wiring transition to `briefing_screen.tscn`; `smoke_test.gd` consumes pending mission/carryover if set and defaults to `act1_m01`.
  - `src/scripts/verify_slice7.gd`: strictly typed headless `SceneTree` verification covering `act1_m02.json`, `BriefingScreen`, surviving/fallen captain carry-over, and mission transition wiring.
  - `src/scripts/verify_slice2.gd` through `verify_slice6.gd`: preserved unmodified as regression checks.

## Single Next Task (Stage 5 Next Slice)
Verify `verify_slice2.gd` through `verify_slice7.gd` in Godot 4.8, commit to Git, then add a minimal title/mission-select entry scene (or `act1_m03.json` + in-battle trigger dialogue line) per `design/story.md`.

## Constraints & Reminders
- Read design/GDD.md before making gameplay or schema changes (per AGENTS.md).
- Keep simulation logic data-driven via data/ and decoupled from editor cache files.
