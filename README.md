<img width="2720" height="1530" alt="Woman_performing_grapple_hook_ac…_6a897f30" src="https://github.com/user-attachments/assets/3f1db569-809d-46ab-a9e0-8fece35ed901" />
# Grapple Hook & Wingsuit — Just Cause 4 Style (`GTA VIse`)
• Momentum-driven grappling hook, 2-point physics slingshot tethers, and a Just Cause 4 flying wingsuit for **GTA(`1.0.2.1`)** running on **VISE (`vise-luau.asi`)**.
>
> **100% Client-Only** — no external animation packs, audio archives, or extra dependencies required.

---

## Highlights

- **200 m Grappling Hook**: Zip across rooftops, cars, and streets with 3D head-first flight physics, clean water liftoff, and ground-filtering so roads never steal your lock.
- **Just Cause 4 Flying Wingsuit**: Deploy straight out of a grapple into aircraft-style pitch/roll gliding with realistic aerodynamics, `1.25x` initial takeoff lift, always-on target ring, and reel-charged inertia that stacks up to **115 m/s (~414 km/h)** over 3–4 consecutive grapples.
- **Zero-Teleport Parkour & Mantle**: Automatic roof mantle within `0.5 m` of hooked ledges plus a `3.0 m` 360° sphere ledge search driven by native `TASK_CLIMB`.
- **Combat-Ready Car Surfing & Wall Swinging**: Walk on moving vehicle roofs or swing on walls with full aim-and-shoot freedom.
- **Mid-Air Motorcycle Hijack**: Grapple onto any bike, bicycle, or quadbike to eject the rider on the fly and drop straight into the driver's seat.
- **2-Point Slingshot Physics Tethers**: Link vehicles, NPCs, props, and walls within `50 m` using solid 3D OBB vehicle raycasting, automatic parked-car wake, and pure RAGE9 force physics.
- **Airborne-Aware Fall Immunity**: Fall protection stays locked throughout flight and freefall, only counting down `2.5 s` *after* you safely land.

---

## Controls

### Grappling Hook
| Action | Keyboard / Mouse | Gamepad | Notes |
| :--- | :--- | :--- | :--- |
| **Aim Target Ring** | Hold `R` | Hold `B` | 32% opacity 3D ring (`Green` wall/obj, `Yellow` vehicle, `Red` ped) |
| **Fire / Chain Grapple** | Hold `R` + `Space` | Hold `B` + `Jump` | Up to `200 m`; ignores flat ground |
| **Parkour Ledge Mantle / Detach** | `Space` (while grappled) | `Jump` | `3.0 m` 360° ledge search + native climb |
| **Emergency Detach & Unstuck** | `X` | — | Detaches player and clears all tethers |
| **Toggle Mod On / Off** | `F7` | — | Live enable / disable |

### Flying Wingsuit
| Action | Keyboard / Mouse | Gamepad | Notes |
| :--- | :--- | :--- | :--- |
| **Deploy Wingsuit** | Hold `Shift` (`0.22 s`) while grapple-flying | Hold `A` (Sprint) | Requires not aiming; launches with `1.25x` takeoff lift |
| **Pitch Down / Dive** | `W` | Left Stick Up | Builds speed up to `~70 m/s` in dives |
| **Pitch Up / Flare** | `S` | Left Stick Down | Uses kinetic energy to climb; soft stall recovery never cancels flight |
| **Bank Roll & Turn** | `A` / `D` | Left Stick Left / Right | Up to `±52°` bank angle |
| **Slingshot Reel-Boost** | Tap or Hold `Space` | Tap or Hold `Jump` | Targets within `95 m` (`R + Space` up to `200 m`); hold up to `2.2 s` to charge extra inertia & stack up to `115 m/s` |
| **Close Wingsuit** | Tap `R` | Tap `B` | Only `R` / `B` cancels wingsuit (`S`, `Shift`, and `Space` never interrupt flight) |

### 2-Point Physics Tethers
| Action | Keyboard / Mouse | Gamepad | Notes |
| :--- | :--- | :--- | :--- |
| **Place Tether Point 1** | Hold `R` + `RMB` | Hold `B` + `LT` | Within `50 m` (vehicles, peds, walls, objects, ground) |
| **Place Tether Point 2** | `RMB` | `LT` | Locks tether (`180 s` lifetime); aiming at ground cancels Point 1 |
| **Reel In Active Tethers** | `Space` (while idle) | `Jump` | Smooth force ramp-up; snaps at peak slingshot speed |
| **Clear All Tethers** | Double-tap `R` | Double-tap `B` | Clears tethers without detaching player |

---

## Wingsuit Aerodynamics & Speed Chaining

- **Base `1.0x` Realistic Glide**: Natural glide slope (`-16°`), quadratic air drag, induced flare/bank drag, and smooth aerodynamic nose-drop recovery below `15.5 m/s`.
- **`1.25x` Initial Takeoff Lift**: The first `2.0 s` after deploying from a grapple receive extra lift for clean low-altitude launches.
- **Reel-Duration Inertia Reserve**: The longer a grapple reels you in (both before first deploy and during mid-flight boosts), the larger the `extraInertia` charge you accumulate — reducing drag and preserving high speed. Chain 3–4 long grapples to hit **115 m/s (~414 km/h)** and keep pace with fighter jets, then bleed smoothly back into normal `1.0x` gliding once you stop grappling.

---

## Installation

1. Install **VISE** (`0.9.10` or newer) with `vise-luau.asi` for **GTA VI (`1.0.2.1`)**.
2. Copy `grapple_hook.luau` into your VISE scripts folder:
   ```text
   <GTA\grapple_hook.luau

Author **Vlad Corvi**
Special thanks to **Avalanche Studios**.
