# NEXT

## Current Status
- Baseline pushed to https://github.com/NatolM09/fleetgame.git (commit fa897d1 on main).
- Godot 4.8 planar-3D smoke test and Stage 4 Slice 1 passed locally.
- Stage 4 Slice 2 implemented (pending local Godot 4.8 runtime verification):
  - `src/scripts/mission_loader.gd`: data-driven loader for mission JSON under `data/missions/` (hooked up to `act1_m01.json`).
  - `src/scripts/fleet_renderer.gd`: decoupled `MultiMeshInstance3D` batch renderer for ship hulls (per archetype/team), selection rings, and active shots.
  - `src/scripts/smoke_test.gd` & `src/scenes/smoke_test.tscn`: weapon cooldowns, XZ-planar projectile simulation (swap-remove parallel arrays, `Y = 0`), HP/damage/destruction resolution using `data/ships.json`, and `act1_m01.json` wave spawn scheduler (`10 x dir_skiff` from `north` at `45s`).
  - `src/scripts/verify_slice2.gd`: headless verification script covering `MissionLoader`, combat cooldowns/shots/destruction, `MultiMeshInstance3D` counts, `y_offset == 0.0`, and `act1_m01` wave spawning.

## Single Next Task (Stage 4 Slice 3)
Verify Slice 2 in Godot 4.8 (`verify_slice2.gd` and interactive scene run), commit to Git, then add drag-box selection, separation + visual `y_offset` bypass arcs, and basic economy/production from `design/GDD.md`.

## Constraints & Reminders
- Read design/GDD.md before making gameplay or schema changes (per AGENTS.md).
- Keep simulation logic data-driven via data/ and decoupled from editor cache files.
