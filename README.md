
 **GTA VIse mod** — Just Cause 4-style **grappling hook🪝** + **2-point slingshot physics tether** written in pure Luau for **VISE**.

> **TL;DR:** Zip up to **200 m**, auto-mantle onto roofs, hijack motorcycles mid-air, surf car roofs while shooting, and slingshot parked or moving cars together with pure RAGE9 physics. **1 file. Zero custom anim packs. Drop in & play.**

---

## ⚡ Why you should try

- **200 m Chain Grapple** — Hold `R` (Melee) + tap `Space` (Jump) to zip between buildings, cars, and water launches without touching the ground.
- **Smart Parkour & Auto-Mantle** — Automatically pulls you into GTA VI's native climb (`0.5 m` from buildings) or scans a **3 m 360° sphere** (walls, ledges, vehicles) on `Jump`. Zero teleporting.
- **2-Point Slingshot Tethers (up to 3)** — Tie cars to cars, poles, or peds (`50 m` range). Smooth ramp-up -> peak-speed slingshot snap -> real RAGE9 physics momentum.
- **Solid 3D Car Targeting** — Uses live 3D OBB vehicle bounds so your aim never pierces through windows or doors onto the road.
- **Mid-Flight Motorcycle Hijack** — Grapple a bike/quad to eject the rider and drop straight into the driver's seat at full speed.
- **Car Roof Surfing & Wall Swing** — Walk on moving roofs or swing across walls while keeping full aim/shoot control.<img width="2720" height="1530" alt="Woman_using_grapple_hook_banner_96a76412" src="https://github.com/user-attachments/assets/d983318e-2e8f-4c36-bcd6-76809a1d3b00" />

- **100% Client-Only** — Uses native GTA VI animations + VISE FK pose bridge. No external asset packs required.

---

## 🎮 Controls Cheat Sheet

| Action | Keyboard / Mouse | Gamepad |
| :--- | :--- | :--- |
| **Aim Ring & Fall Protection** | Hold `R` | Hold `B` |
| **Fire / Chain Grapple (200 m)** | Hold `R` + `Space` | Hold `B` + `A` |
| **Parkour Mantle / Detach** | `Space` *(while grappled)* | `A` *(while grappled)* |
| **Place 2-Point Tether (Pt 1 → Pt 2)** | Hold `R` + `RMB` → `RMB` | Hold `B` + `LT` → `LT` |
| **Reel In & Slingshot Tethers** | `Space` *(while idle)* | `A` *(while idle)* |
| **Snap All Tethers** | Double-tap `R` | Double-tap `B` |
| **Emergency Unstuck & Clear** | `X` | — |
| **Toggle Mod ON / OFF** | `F7` | — |

### 🎯 Target Ring Color Code
- 🟢 **Green** — Wall / Building / Object
- 🟡 **Yellow** — Vehicle *(solid 3D OBB lock)*
- 🔴 **Red** — Ped *(bowling impact / ragdoll tether)*
- 🔵 **Cyan** — Ground *(valid for Tether Pt 1; cancels Pt 1 if aimed on Pt 2)*
- ⚪ **Gray + `X`** — Out of range (`> 50 m`) or invalid tether target

---

## 🚀 3-Step Install

1. **Requirements:** GTA VI (`1.0.2.1`) + **VISE** with `vise-luau.asi` enabled.
2. **Download** `grapple_hook.luau` from this repo.
3. **Drop it into** your VISE scripts folder:
   ```text
   <VISE_ROOT>\scripts\grapple_hook.luau
   ```
   *(e.g. `C:\Users\user\AppData\Local\VIper\vise\scripts\grapple_hook.luau` — hot-reloads automatically!)*

---

## ⚙️ Quick Config (`CFG` at top of file)

Want to tweak the feel? Everything lives in one clean table at lines `26–55`:

- `range = 200.0` — Max player grapple distance (m)
- `tetherRange = 50.0` — Max 2-point tether distance (m)
- `tetherMinLen = 1.0` — Minimum contracted rope length (m)
- `tetherLifeSecs = 180.0` — Auto-expire timer (3 min)
- `tetherMaxCount = 3` — Simultaneous active tethers
- `ringAlpha = 0.32` — Target ring opacity (32%)

---

## 🧩 Compatibility
- **PayneDive friendly** — No built-in slow-mo so it pairs cleanly with bullet-time/dive mods.
- **No external dependencies** — Single `.luau` script.

Author **Vlad Corvi**

Special thanks to **Avalanche Studios**.
