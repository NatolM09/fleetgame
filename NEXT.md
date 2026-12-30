# NEXT

## Current Status
- Baseline pushed to https://github.com/NatolM09/fleetgame.git (commit fa897d1 on main).
- Godot 4.8 planar-3D smoke test passed; .gitignore excludes .godot/, src/.godot/, and *.import.
- Stage 4 Slice 1 implemented (pending local Godot 4.8 runtime verification):
  - `src/scripts/xz_math.gd`: XZ-planar math helper clamping positions, velocities, ranges, distances, and ray-to-plane picks strictly to `Y = 0`.
  - `src/scripts/spatial_hash_grid.gd`: uniform 2D spatial hash grid on `(x, z)` for radius and nearest-ship queries.
  - `src/scripts/ship_catalog.gd`: data-driven loader for `data/ships.json`.
  - `src/scripts/smoke_test.gd` & `src/scenes/smoke_test.tscn`: ship selection (`LMB` / `Shift+LMB`), `MOVE` (`RMB` ground) and `ATTACK` (`RMB` enemy) orders using flat parallel arrays and plain `MeshInstance3D` proxies (no `MultiMeshInstance3D` batching yet).
  - `src/scripts/verify_slice1.gd`: headless verification script for catalog, math, grid, orders, and `Y = 0` invariant.

## Single Next Task (Stage 4 Slice 2)
Verify Slice 1 in Godot 4.8 (run the scene and `verify_slice1.gd`), commit to Git, then implement combat loop & rendering (weapon cooldowns, projectiles, damage resolution, and `MultiMeshInstance3D` batching).

## Constraints & Reminders
- Read design/GDD.md before making gameplay or schema changes (per AGENTS.md).
- Keep simulation logic data-driven via data/ and decoupled from editor cache files.
