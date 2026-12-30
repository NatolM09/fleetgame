# Game Design Document (GDD) — v1 Starter

## 1. Core Loop
Extract ore → Produce ships → Issue orders → Fight on XZ plane → Upgrade/advance

## 2. Perspective & Movement Rule (Hard Constraint)
- **Planar 3D (2.5D):** All simulation, weapon range, targeting, and collision avoidance live on the flat `XZ` plane (`Y = 0`).
- **Visual bypass only:** Ships smoothly arc `y_offset` over or under congestion (`±y_offset`, clamped to `±ship_height * 1.5`) and spring back to `Y = 0` once clear. Weapon range and hit detection ignore `y_offset`.

## 3. Primary Twist & Signature Order
- **Primary Twist (Stage 4–5):** **Named Captains** — key command hulls carry persistent captains (ID, traits, survival flag, morale). Keep most dialogue in post-mission briefings; limit in-battle triggers to 1–2 per mission.
- **Signature Fleet Order:** Sector Stances (`ANCHOR`, `SCREEN`, `PICKET`, `BREACH`) per fleet or shipyard instead of heavy waypoint micro.

## 4. Counter Triangle (Mandatory Balance Rule)
- **Swarms** beat **Heavy Ships** (evade slow tracking, overwhelm shields)
- **Heavy Ships** beat **Escorts** (durable armor, sustained broadsides)
- **Escorts** beat **Swarms** (rapid point-defense tracking)

## 5. Ship Table (Stage 4 Starter)
Matches `data/ships.json`.

| ID | Role | Cost | Build (s) | HP | Damage | Range | Speed | Beats | Beaten By |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- | :--- |
| `dir_skiff` | Swarm | 40 | 3.0 | 80 | 8 | 18.0 | 26.0 | Heavy | Escort |
| `dir_picket` | Escort | 90 | 6.0 | 180 | 14 | 22.0 | 18.0 | Swarm | Heavy |
| `dir_bastion` | Heavy | 220 | 14.0 | 650 | 45 | 32.0 | 10.0 | Escort | Swarm |

## 6. Economy & Buildings (Stage 5)
- **Primary resource:** Ore (single resource for v1; add a second only if players face no meaningful choice).
- **Buildings (4 max for v1):** Shipyard, Extractor, Turret, Command Relay (supports captain bonuses/stances).

## 7. Visual Readability Rules
- Lightweight 3D basic geometric silhouettes:
  - Swarms: low-poly wedges
  - Escorts: hexagonal darts
  - Heavies: faceted bricks
- Dual-coded factions: pair distinct hull shape with distinct color palette for color-blind clarity.

## 8. Win / Loss Conditions
- **Win:** Destroy enemy shipyard / complete mission objective.
- **Lose:** Your flagship shipyard is destroyed.
