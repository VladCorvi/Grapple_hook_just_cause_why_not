<img width="2720" height="1530" alt="Woman_performing_grapple_hook_ac…_6a897f30" src="https://github.com/user-attachments/assets/3f1db569-809d-46ab-a9e0-8fece35ed901" />
# Grapple Hook — GTA VIse
Momentum-driven **Just Cause 4-style** parkour grappling hook, aerodynamic **flying wingsuit**, **9x unbreakable 2-point slingshot physics tethers**, **in-vehicle grapple boost**, and **Batman Arkham-style NPC pull** for **GTA VIse** (`VISE` Luau).
100% client-side — single `.luau` script, no external animation or audio packs required.

## Features

- **200 m Parkour Grapple Hook**
  - Chain-retarget mid-air up to **200 m** (smart raycast ignores static ground below waist).
  - Compact 32% opacity 3D target ring color-coded by surface: **Green** (wall/object), **Yellow** (vehicle), **Red** (NPC), **Cyan** (ground), **Gray** (out of range).
  - Continuous fall/impact immortality while aiming, airborne, or swinging, with a **2.5 s** grace window after touchdown.
  - Short-rope wall cling & lateral `A/D` swinging, plus a **3.0 m** 360° sphere parkour search on jump-detach for automatic ledge climbs and roof landings.
- **Aerodynamic Wingsuit**
  - Hold Sprint during grapple flight (**0.22 s**) to deploy.
  - Realistic quadratic drag (`0.00145`) with **115 m/s (~414 km/h)** chained-slingshot top speed and a **15.5 m/s (~56 km/h)** stall threshold.
  - Airplane-style `W/S` pitch and `A/D` bank/turn with permanent colored target ring and **95 m** 1-tap slingshot reel-boost.
- **2-Point Slingshot Tethers & Tow Ropes (up to 9 active)**
  - **50 m** tether range with **9-minute (540 s)** unbreakable passive tow ropes.
  - Physics-driven highway towing (up to **68 m/s / ~245 km/h**) with damping to prevent rubber-banding.
  - **NPC Tripwire** (peds crossing a stretched rope trip into ragdoll) and **Vehicle Arrest Cable** (speed-based physical arrest & damage).
  - Smoothly ramped reel-in (**0.40 s** ramp) that ragdolls tethered peds and snaps at peak slingshot speed.
- **Standalone NPC Pull (Arkham Batclaw Style)**
  - When Tether Point 1 is attached to an NPC, tap Crouch/RB **without** holding the grapple modifier to yank them toward you with slingshot inertia.
- **In-Vehicle Grapple Boost & Mid-Flight Hijack**
  - Double-tap the grapple modifier inside **any** vehicle to fire a grapple cable and slingshot-pull your vehicle (hold up to **2.2 s** for a charged surge up to **95 m/s / ~342 km/h**).
  - Eject drivers/pilots and warp straight into cars, helicopters, or planes mid-flight.

## Controls (v1.3.0 — Just Cause 4 + Arkham Layout)

| Action | Gamepad (Xbox / PS) | Keyboard / Mouse |
| :--- | :--- | :--- |
| Grapple aim (target ring + fall immunity) | Hold **LT / L2** | Hold **Right Mouse Button** |
| Fire / chain-retarget grapple (up to 200 m) | **LB / L1 + X / □** | **Q + Space** |
| Jump / ledge climb in flight (no modifier) | **X / □** | **Space** |
| Deploy wingsuit (hold 0.22 s while grappling) | **A / ✕** | **Shift** |
| Wingsuit slingshot boost (up to 95 m) | **LB / L1 + X / □** | **Q + Space** |
| Close wingsuit | **B / ○** | **R** |
| Mid-flight vehicle hijack (car/heli/plane) | **Y / △** | **F** |
| Set Tether Point 1 (on foot or in vehicle) | **LB / L1 + LT / L2** | **Q + RMB** |
| Set Tether Point 2 (within 50 m) | **LT / L2** | **RMB** |
| Yank tethered NPC (no modifier needed) | **RB / R1** (or **L3**) | **C / Ctrl** |
| Reel-in active tethers | **D-Pad Up** | **G** |
| Cut all active tethers | **D-Pad Down** | **Z** |
| Vehicle grapple slingshot boost | Double-tap **LB / L1** | Double-tap **Q** |
| Emergency detach / unstuck & clear tethers | Hold **B** | **X** |
| Toggle mod ON / OFF (avoids `F7` conflicts) | — | **F8** |

## Installation

1. Copy `grapple_hook.luau` into your **GTA VIse** `VDK/scripts/` directory.
2. Load into the game — `VISE` hot-reloads the script automatically.

## Changelog

### v1.3.0
- Remapped all gamepad and keyboard controls to a **Just Cause 4 + Batman Arkham** layout (`LB/L1` grapple modifier, `RB/R1` NPC pull, `D-Pad Up/Down` tether reel & cut, `B/○` close wingsuit).
- Matched keyboard equivalents (`Q`, `Space`, `Shift`, `R`, `C/Ctrl`, `G`, `Z`, `F`).
- Kept `F8` as the mod toggle for full compatibility with `PayneDive` (`F7`).

Author **Vlad Corvi**
Special thanks to **Avalanche Studios**.
