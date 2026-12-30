# Fire and Ice — 1 MB STE Triage Report

- **Title**: Fire and Ice
- **Slug**: `fire-and-ice`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, `originals/FIREICE/`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS**
- **Tested Scene**: Level 1 live gameplay (`PACK THEM BAGS.` / Cool Coyote at the igloo)

## Boot & Navigation Recipe

1. Cold-boot `C:\RUNME.TOS` on 1 MB STE (TOS 1.62).
2. Wait ~8s for the PP HAGA trainer screen (`Press L for unlimited lives / Press 1-7 for start level`), then press `space`.
3. Wait ~10s on the Graftgold cover art, then press `space` to advance to the `FIRE and ICE` logo.
4. Wait ~4s, press `Control_R`, wait ~4s, press `Control_R` to advance to the title screen.
5. Wait ~4s, press `space` to start Level 1, then wait ~3s for the playfield wipe-in to complete.

Exact `--steps` recipe:
```
--steps "wait:8,key:space,wait:10,key:space,wait:4,key:Control_R,wait:4,key:Control_R,wait:4,key:space,wait:3" --hold-key Right
```

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)

- **Buffering mode**: Single-buffered (`$ff8201`/`$ff8203` fixed at `$063700`; `0` page flips in 200 VBLs).
- **Presented FPS & VBLs/frame**: N/A via `$ff8201/$ff8203` flip probe (`flips = 0`; 50 Hz VBL-synced main loop with 82.2% idle wait).
- **Total cycles profiled**: `23,337,704` cycles over `145.63` effective VBLs (`rom_pct = 0.0%`).
- **Idle / VBL-wait spin**: **`82.20%`** (`19,184,212` cycles; `131,735` cycles/VBL) at `$005e9c` (`bra.b $5e9c`, interrupted by VBL/timers).
- **Busy VBLs**: **`25.92`** busy VBLs out of `145.63` (`17.80%` CPU utilization — huge headroom on 1 MB 8 MHz STE!).
- **Active interrupts & hardware state**:
  - Screen base: `$063700`, Sync: `$fe` (50 Hz), Res: `$00` (ST Low)
  - STE Linewidth (`$ff820f`): `$00`, STE HScroll (`$ff8265`): `$00`, STE DMA (`$ff8901`): `$00`, Blitter (`$ff8a3c`): `$08` (all STE features unused)
  - HBL (`$68`): `$006398`, VBL (`$70`): `$005fe2`, Timer C (`$114`): `$005af2`, IKBD (`$118`): `$005666`, Timer B (`$120`): `$008750`, Timer A (`$134`): `$0306d0`

## Top CPU Hotspots

| PC Range | % Total | Cycles / VBL | Likely Role |
|---|---:|---:|---|
| `$005e9c` | 82.20% | 131,735 | Main idle / VBL-wait spin (`bra.b $5e9c`) |
| `$008750–$0087ba` | 8.80% | 14,100 | Timer B (`$120`) raster/split-palette ISR (`move.l (a0)+,$120.w; bclr.b #$0,$fa0f.w; rte`) |
| `$005ae4–$005bfa` | 0.91% | 1,454 | Timer C / task-context save & restore (`movem.l d0-d7/a0-a6`) |
| `$030d2a–$030da8` | 0.75% | 1,206 | YM2149 audio register write (`movep.w d0,$0(a0)`) |
| `$030c46–$030ca4` | 0.71% | 1,133 | Music/SFX channel update dispatcher |
| `$0052e8–$0052fe` | 0.62% | 987 | Short `dbra` timing/delay helper |
| `$005d7e–$005e18` | 0.57% | 918 | `trap #$5`/`trap #$6` task/kernel context switch |
| `$032c2c–$032c4c` | 0.54% | 863 | Music/SFX sequence step helper |
| `$0063ae–$0063dc` | 0.41% | 658 | MFP IMRB (`$fa14.w`) interrupt mask guard |

## Hardware & Compatibility Notes (`hwscan.py`)

- `hwscan` scanned `$4c00–$80f00` (13% code coverage): **0 critical**, 21 warnings.
- **Warnings**: Standard MFP Timer B (`$fa20.w`, `$120.w`), `MFP_ISRA`/`MFP_ISRB`/`MFP_IERB`/`MFP_IMRB` (`$fa09`, `$fa0f`, `$fa11`, `$fa14`), and TT MFP2 vector slots (`$140`, `$144`, `$148`, `$150` — note TT collision risk).
- **1 MB RAM**: Boots and runs cleanly in 1 MB ST RAM (`1MB min; uses little RAM` per `README.TXT`).
- **STE Hardware**: Unused (no Blitter, no STE HScroll, no DMA audio).

## 1 MB STE Improvement Suggestions

1. **STE Hardware Scrolling (`$ff8265` / `$ff820f`) + Double Buffering**:
   - With `82.2%` idle headroom in the measured scene, the engine is already very light at 8 MHz. Adding STE fine horizontal scroll (`$ff8265`) and hardware vertical/split-screen support would make scrolling silk-smooth at 50 fps during active movement without CPU preshift/copy spikes.
2. **STE DMA Audio Upgrade**:
   - Currently uses YM2149 (`movep.w` at `$030d2a`, ~1.5% total CPU for music/SFX). With >130,000 cycles/VBL free, STE 8-bit DMA audio (`$ff8901`) could play Amiga-grade sampled SFX/music with negligible CPU cost.
3. **TT MFP2 Vector Hygiene**:
   - `hwscan` flagged writes to `$140/$144/$148/$150` (TT MFP2 slots); guarding or avoiding those improves TT compatibility.
