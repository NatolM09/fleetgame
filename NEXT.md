# NEXT

## Current Status
- Baseline pushed to https://github.com/NatolM09/fleetgame.git (commit fa897d1 on main).
- Godot 4.8 planar-3D smoke test passed; .gitignore excludes .godot/, src/.godot/, and *.import.
- Ready to begin Stage 4 (Core Prototype).

## Immediate Tasks (Stage 4)
1. Spatial grid & XZ-planar math: clamp physics, movement, ranges, and targeting to Y = 0.
2. Ship selection & orders: plane-intersection picking plus move/attack orders driven by data/ships.json.
3. Combat loop & rendering: cooldowns, projectiles, damage resolution, and MultiMeshInstance3D batching.

## Constraints & Reminders
- Read design/GDD.md before making gameplay or schema changes (per AGENTS.md).
- Keep simulation logic data-driven via data/ and decoupled from editor cache files.
