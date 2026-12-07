# F-19 Stealth Fighter — 1 MB STE Triage Report

- **Title**: F-19 Stealth Fighter (v1.02)
- **Slug**: `f19-stealth-fighter`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, `originals/F19SF/`)
- **1 MB STE (TOS 1.62) Boot Status**: **PARTIAL - Boots to Mission Assignment; blocked entering 3D flight**
  - Boots cleanly through the PP HAGA trainer (`C` for Aircraft ID cheat), MicroProse/F-19 intro, control method selection (`1) Mouse` or `3) Keyboard`), Aircraft Identification Exam, Roster prompt, Duty Roster (`ESC` to erase a retired/KIA pilot and create `2nd Lt a`), and reaches the `Mission assignment` screen (`LIBYA` / `Accept assignment` / `Change assignment`).
  - On `Mission assignment`, `rel:180:40` positions the F-19 cursor directly over `Accept assignment`, but neither `lclick`, held `click:160:100`, `Return`, `space`, `Control_R`, `F1`, nor `a` advances into the mission/cockpit, and `profile` recorded `0` instructions (`total_cycles = null`) on both 1 MB and 2 MB STE.
- **Tested Scene**: `Mission assignment` screen (pre-flight briefing clipboard)

## Boot & Navigation Recipe

1. Cold-boot `C:\RUNME.TOS` on 1 MB STE (TOS 1.62).
2. Wait ~8s for PP HAGA trainer (`Press C for cheat aircraft ID`), press `c`, wait ~1s, press `space`.
3. Wait ~10s on F-19 cover art, press `space`, wait ~3s, press `1` (`1) Mouse`) or `3` (`3) Keyboard`).
4. Wait ~10s, press `space` to skip the F-19 intro animation.
5. Pass Aircraft ID Exam (`wait:18, lclick` in Mouse mode, or `Return` in Keyboard mode) and dismiss `Insert ROSTER disk` (`key:space`), then wait ~15s for Duty Roster.
6. Press `Escape` (held 0.3s) to erase a retired/KIA pilot, type `a` + `Return`, wait ~4s, then `lclick` (or `Return`) to enter `Mission assignment`.

Exact `--steps` recipe (to `Mission assignment`):
```
--steps "wait:8,key:c,wait:1,key:space,wait:10,key:space,wait:3,key:1,wait:10,key:space,wait:18,lclick,wait:4,key:space,wait:15,hold:Escape:0.3,wait:2,key:a,wait:1,key:Return,wait:4,lclick,wait:4,rel:180:40,lclick,wait:4,hold:Escape:0.3,wait:1,key:a,wait:1,key:Return,wait:4,lclick,wait:4"
```

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)

- **Buffering mode**: Single-buffered at `$068000` (`0` flips in 50 VBLs).
- **Presented FPS & VBLs/frame**: N/A (`flips = 0`).
- **Total cycles profiled**: `null` (`prof.txt` recorded 0 executed instructions over 50 VBLs on `Mission assignment` on both 1 MB and 2 MB STE).
- **Active interrupts & hardware state**:
  - Screen base: `$068000`, Sync: `$fe` (50 Hz), Res: `$00` (ST Low)
  - STE Linewidth (`$ff820f`): `$00`, STE HScroll (`$ff8265`): `$00`, STE DMA (`$ff8901`): `$00`, Blitter (`$ff8a3c`): `$08` (all STE features unused)
  - HBL (`$68`): `$00ce9e`, VBL (`$70`): `$00cd52`, Timer C (`$114`): `$007104`, IKBD (`$118`): `$00cea2`, Timer B (`$120`): `$00ce9e`, Timer A (`$134`): `$00ce9e`

## Top CPU Hotspots

- No hotspots recorded (`total_cycles = null` at `Mission assignment`; 3D flight cockpit not reached).

## Hardware & Compatibility Notes (`hwscan.py`)

- `hwscan` scanned `$1000–$100000` (8% code coverage): **7 critical** + 22 warnings.
- **Critical (`YM_MIRROR`)**: 7 occurrences (`$0070cc`, `$0070d6`, `$0070e0`, `$0070f6`, `$00712e`, `$00cda6`, `$00cdbe`) of `movep.l d0/d1, $0(a0)` with `a0 = $ffff8800`, hitting `$ff8804/$ff8806` (Falcon bus error, safe on ST/STE).
- **Warnings**: MFP Timer C (`$fa1d`/`$fa23`, `$114.w` at `$00707e`), `MFP_IERB`/`MFP_IPRB`/`MFP_ISRB`/`MFP_IMRB`/`MFP_VR` (`$fa09`–`$fa17`), and custom vectors `$70` (`$00cd52`) and `$118` (`$00cea2`/`$00cf00`).
- **1 MB RAM**: Boots cleanly to `Mission assignment` in 1 MB ST RAM (`1MB min` per `README.TXT`); 2 MB test showed identical behavior on `Mission assignment`.

## 1 MB STE Improvement Suggestions

1. **Investigate `Mission assignment` Hang / Input Polling**:
   - Inspect why `Mission assignment` stops advancing (and why Hatari profiler sees 0 instructions after entering it — likely a `STOP` or HAGA/disk-load wait for `FILES/F1B` or `F23` briefing/cockpit overlay).
2. **Fix Falcon YM Mirror Writes (`$0070cc–$00cdbe`)**:
   - Replace the 7 `movep.l` writes to `$ff8800` with two `movep.w` writes for Falcon compatibility.
3. **3D Cockpit Profiling & STE Blitter Acceleration (Once In-Flight)**:
   - Once past `Mission assignment` into 3D flight, profile the 3D polygon/HUD renderer to target Blitter line/polygon clears and fixed-timestep decoupling at 8 MHz.
