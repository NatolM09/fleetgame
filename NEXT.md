# NEXT

## Current Status
- Baseline pushed to https://github.com/NatolM09/fleetgame.git (commit fa897d1 on main).
- Stage 4 Slice 1 passed locally.
- Stage 4 Slice 2 verified (`verify_slice2.gd` passed, exit code `0`) and committed on `main` (`0e90a47`).
- Stage 4 Slice 3 implemented (pending local Godot 4.8 runtime verification):
  - `src/scripts/xz_math.gd`: added `point_in_convex_quad_xz` for strictly 2D drag-box selection checks on `(x, z)`.
  - `src/scripts/selection_box_overlay.gd`: minimal screen-space drag rectangle overlay (no HUD polish).
  - `src/scripts/production_queue.gd`: data-driven ore economy and FIFO ship production queue (`cost_ore` and `build_time_sec` from `data/ships.json`, `starting_ore` from `data/missions/act1_m01.json`).
  - `src/scripts/smoke_test.gd` & `src/scenes/smoke_test.tscn`: drag-box selection projected to XZ (preserving `LMB` click and `Shift+LMB` multi-select), local XZ separation steering via `SpatialHashGrid`, visual-only `y_offset` bypass arcs (clamped to `±bypass_height * 1.5`, springing back to `0.0`), and keyboard production hotkeys (`1` skiff, `2` picket, `3` bastion) spawning at a safe XZ rally point.
  - `src/scripts/verify_slice3.gd`: headless `SceneTree` verification for drag-box selection, separation + visual-only `y_offset` bypass, and ore/production queue spawning.
  - `src/scripts/verify_slice2.gd`: preserved unmodified as a regression check.

## Single Next Task (Stage 4 Slice 4)
Verify Slice 2 regression (`verify_slice2.gd`) and Slice 3 (`verify_slice3.gd` + interactive scene run) in Godot 4.8, commit to Git, then add basic buildings/ore extraction (`Shipyard`, `Extractor`), Sector Stances (`ANCHOR`, `SCREEN`, `PICKET`, `BREACH`), and win/loss conditions from `design/GDD.md`.

## Constraints & Reminders
- Read design/GDD.md before making gameplay or schema changes (per AGENTS.md).
- Keep simulation logic data-driven via data/ and decoupled from editor cache files.
