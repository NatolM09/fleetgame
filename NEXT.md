# NEXT

## Current Status
- Baseline pushed to https://github.com/NatolM09/fleetgame.git (commit `fa897d1` on `main`).
- Stage 4 Slice 1 passed locally.
- Stage 4 Slice 2 verified (`verify_slice2.gd` passed, exit code `0`) and committed on `main` (`0e90a47`).
- Stage 4 Slice 3 verified (`verify_slice2.gd` and `verify_slice3.gd` passed, exit code `0`) and pushed to `origin/main` (`cd2d877`).
- Stage 4 Slice 4 verified (`verify_slice2.gd`, `verify_slice3.gd`, and `verify_slice4.gd` passed, exit code `0`) and pushed to `origin/main` (`95604c5`).
- Stage 4 Slice 5 verified (`verify_slice2.gd` through `verify_slice5.gd` passed, exit code `0`) and pushed to `origin/main` (`47d4149`).
- Stage 4 Wrap-up / Stage 5 Entry (Slice 6) implemented (pending local Godot 4.8 verification):
  - `src/scripts/campaign_persistence.gd`: saves/loads post-mission JSON briefing summaries under `user://post_mission_briefing.json` (`mission_id`, `match_result`, `elapsed_sec`, `remaining_ore`, and `captains` survival/morale snapshots).
  - `src/scripts/minimal_hud.gd`: decoupled `CanvasLayer` HUD with ore/queue readout, clickable ship/building production buttons (`1–5` wired to the same `smoke_test.gd` methods), active Sector Stance indicator, selected count & Named Captain status/morale readout, and `VICTORY`/`DEFEAT` result banner (hidden during `PLAYING`).
  - `src/scenes/smoke_test.tscn` & `src/scripts/smoke_test.gd`: wired `HudLayer` snapshot sync and automatic one-time post-mission briefing persistence on `VICTORY`/`DEFEAT`.
  - `src/scripts/verify_slice6.gd`: strictly typed headless `SceneTree` verification covering HUD sync, production buttons, stance/captain readout, result banner, and post-mission JSON save/load persistence.
  - `src/scripts/verify_slice2.gd` through `verify_slice5.gd`: preserved unmodified as regression checks.

## Single Next Task (Stage 5 Next Slice)
Verify `verify_slice2.gd` through `verify_slice6.gd` in Godot 4.8, commit to Git, then build the post-mission briefing scene reading `CampaignPersistence` and wire transition into a second mission (`data/missions/act1_m02.json`).

## Constraints & Reminders
- Read design/GDD.md before making gameplay or schema changes (per AGENTS.md).
- Keep simulation logic data-driven via data/ and decoupled from editor cache files.
