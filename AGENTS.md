# AGENTS.md — Fleet Strategy Game

## Read First
- Always read `design/GDD.md` before modifying gameplay mechanics, stats, or win conditions.
- Always read `NEXT.md` to confirm the single active task for this session.

## Stack
- Godot 4.8 (standard GDScript build), Windows PC target.
- Lightweight 3D with basic low-poly geometric meshes.

## Planar 3D (2.5D) Spatial Model — HARD RULE
- Simulation logic is strictly 2D on the `XZ` plane (`Y = 0`).
- Movement orders, weapon ranges, line-of-fire, spatial grid lookups, and separation operate on `(x, z)` only.
- Verticality is visual bypass only (`y_offset` float, default `0.0`). When maneuvering around dense traffic, smoothly arc over or under (`±y_offset`, clamped to `±ship_height * 1.5`), then spring back to `0.0` once clear.
- Hit detection and weapon range ignore `y_offset`.

## Scale & Architecture
- Target: 2,000+ active ships at 60 FPS on a fixed simulation tick decoupled from rendering.
- Store ship state in flat parallel arrays — NEVER one Node or PhysicsBody per ship or projectile.
- Render ships using `MultiMeshInstance3D` (one per archetype/faction). Write `(x, y_offset, z)` into the transform each frame.
- Use a uniform 2D spatial hash grid on `(x, z)` for targeting and separation. No O(n²) pairwise loops.

## Data & IP Hygiene
- Ships, buildings, factions, captains, and missions live in JSON under `data/`, never hard-coded.
- Never use names, art, text, or layout references from any other game or franchise.

## Workflow
- Build one small feature at a time and run it before reporting success.
- After every change, state: (1) what changed, and (2) how I can test it.
- At the end of each session, update `NEXT.md` with the single next task and commit to Git.