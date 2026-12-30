# NEXT

## Current Status
- Baseline pushed to https://github.com/NatolM09/fleetgame.git (commit `fa897d1` on `main`).
- Stage 4 Slice 1 passed locally.
- Stage 4 Slice 2 verified (`verify_slice2.gd` passed, exit code `0`) and committed on `main` (`0e90a47`).
- Stage 4 Slice 3 verified (`verify_slice2.gd` and `verify_slice3.gd` passed, exit code `0`) and pushed to `origin/main` (`cd2d877`).
- Stage 4 Slice 4 implemented (pending local Godot 4.8 verification):
  - `data/buildings.json` & `src/scripts/building_catalog.gd`: data-driven building schemas (`dir_shipyard`, `dir_extractor`, `syn_outpost_alpha`).
  - `src/scripts/fleet_renderer.gd`: added separate `MultiMeshInstance3D` batch for buildings (`sync_buildings` / `get_total_visible_buildings`), keeping `get_total_visible_ships()` exact for regressions.
  - `src/scripts/smoke_test.gd`:
    - Placed `Shipyard` (anchors/gates `ProductionQueue` and rally point on `Y = 0`), `Extractor` (periodic ore income every `4.0s`), and objective `syn_outpost_alpha`.
    - Added Sector Stances (`ANCHOR`, `SCREEN`, `PICKET`, `BREACH`; hotkeys `Z`/`X`/`C`/`V`) integrated into idle XZ movement & auto-engage.
    - Added `MatchState` (`PLAYING`, `VICTORY`, `DEFEAT`) evaluation driven by `act1_m01.json` objectives and player `Shipyard` survival.
  - `src/scripts/verify_slice4.gd`: headless `SceneTree` verification covering `BuildingCatalog`, `Shipyard` gating, `Extractor` ore income, all 4 Sector Stances, and win/loss evaluation.
  - `src/scripts/verify_slice2.gd` & `src/scripts/verify_slice3.gd`: preserved unmodified as regression checks.

## Single Next Task (Stage 4 Slice 5)
Verify `verify_slice2.gd`, `verify_slice3.gd`, and `verify_slice4.gd` in Godot 4.8, commit to Git, then add basic Named Captains support (`data/captains.json`, attached captain ID/traits/morale on command hulls) and the remaining v1 buildings (`Turret`, `Command Relay`) per `design/GDD.md`.

## Constraints & Reminders
- Read design/GDD.md before making gameplay or schema changes (per AGENTS.md).
- Keep simulation logic data-driven via data/ and decoupled from editor cache files.
