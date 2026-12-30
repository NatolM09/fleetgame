# NEXT

## Current Status
- Baseline pushed to https://github.com/NatolM09/fleetgame.git (commit `fa897d1` on `main`).
- Stage 4 Slice 1 passed locally.
- Stage 4 Slice 2 verified (`verify_slice2.gd` passed, exit code `0`) and committed on `main` (`0e90a47`).
- Stage 4 Slice 3 verified (`verify_slice2.gd` and `verify_slice3.gd` passed, exit code `0`) and pushed to `origin/main` (`cd2d877`).
- Stage 4 Slice 4 verified (`verify_slice2.gd`, `verify_slice3.gd`, and `verify_slice4.gd` passed, exit code `0`) and pushed to `origin/main` (`95604c5`).
- Stage 4 Slice 5 implemented (pending local Godot 4.8 verification):
  - `data/captains.json` & `src/scripts/captain_catalog.gd`: data-driven Named Captains (`captain_vale`, `captain_mercer`) with `eligible_roles`, `traits`, `base_morale`, `survived`, and stat modifiers.
  - `data/buildings.json`: extended with remaining v1 buildings (`dir_turret` and `dir_relay` Command Relay).
  - `src/scripts/fleet_renderer.gd`: added distinct low-poly silhouettes and colors for `turret` and `command_relay` inside the building `MultiMeshInstance3D` batch (`get_total_visible_ships()` untouched).
  - `src/scripts/smoke_test.gd`:
    - Flat parallel captain state arrays, role-eligibility enforcement, morale scaling, survival tracking on hull destruction, and starter assignment (`captain_vale` on player `dir_bastion`).
    - `Turret` XZ-planar defensive firing via `SpatialHashGrid` and shared projectile pool.
    - `Command Relay` XZ-planar aura applying damage/cooldown bonuses and captain morale regeneration.
    - Hotkeys `4` (`dir_turret`) and `5` (`dir_relay`) to deploy buildings using ore.
  - `src/scripts/verify_slice5.gd`: headless `SceneTree` verification covering `CaptainCatalog`, captain attachment/eligibility/morale/survival, `Turret` defensive firing, and `Command Relay` aura modifiers (strictly typed for Godot 4.8).
  - `src/scripts/verify_slice2.gd`, `src/scripts/verify_slice3.gd`, and `src/scripts/verify_slice4.gd`: preserved unmodified as regression checks.

## Single Next Task (Stage 4 Wrap-up / Stage 5 Entry)
Verify `verify_slice2.gd`, `verify_slice3.gd`, `verify_slice4.gd`, and `verify_slice5.gd` in Godot 4.8, commit to Git, then build the minimal playable HUD (ore readout, production buttons, stance indicator, match result banner) and post-mission captain briefing persistence.

## Constraints & Reminders
- Read design/GDD.md before making gameplay or schema changes (per AGENTS.md).
- Keep simulation logic data-driven via data/ and decoupled from editor cache files.
