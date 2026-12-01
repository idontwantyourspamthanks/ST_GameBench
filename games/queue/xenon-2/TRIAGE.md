# Xenon 2: Megablast — Triage Report

## Header & Metadata
- **Title**: Xenon 2: Megablast
- **Slug**: `xenon-2`
- **Loader Type**: PP's HAGA (`RUNME.TOS` + `HAGA` in `originals/XENON2/`)
- **1 MB STE (TOS 1.62) Boot Status**: `PASS` — boots cleanly through HAGA splash, Bitmap Brothers intro, title/options, and `LOADING LEVEL 1` into live Level 1 gameplay on 1 MB STE.
- **Tested Scene**: Level 1 live vertical-scrolling shooter gameplay (`P1 0000000`, Megablast ship, scrolling biostructure walls, enemies, and starfield), profiled for 200 VBLs on 1 MB 8 MHz STE while holding `Right`.

## Boot & Navigation Recipe
```
--steps "wait:6,key:space,wait:16,key:space,wait:8,key:Control_R,wait:4,key:Control_R,wait:6,key:Control_R,wait:12,key:Control_R,wait:6,hold:Control_R:0.4,wait:3,hold:Control_R:0.4,wait:32,hold:Control_R:0.4,wait:4"
```
- `wait:6, key:space`: dismiss PP's HAGA splash.
- `wait:16, key:space`: advance past intro/title.
- `Control_R` taps / `0.4s` holds: navigate start/1-player prompts into `LOADING LEVEL 1` countdown (`5..0`).
- `wait:32, hold:Control_R:0.4, wait:4`: dismiss `GET READY PLAYER 1` after Level 1 finishes loading and enter live Level 1 gameplay.

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Double-buffered / page-flipped (`$ff8201`/`$ff8203` updated inside `$0028b8–$002920` via `$002902: cmp.b (a0),d0; bne.b $2902` scanline sync on `$ff8207`). Note: `flips: 0` in `triage_probe.py`'s breakpoint counter because `$ff8201`/`$ff8203` did not change during the sampled window or were written in a way that matched the previous value; `$035f00` was the active `screen_base`.
- **Effective VBLs Profiled**: `145.49` VBLs (`23,316,228` total cycles).
- **Idle / VBL-Wait Spin**: `0.0%` auto-detected by `triage_probe.py`, **however** `$0028b8–$002920` (`39.86%`, `63,881` cycles/VBL) contains the VBL frame-limiter and `$ff8207` scanline-wait loop (`$002902: cmp.b (a0),d0; bne.b $2902`, `$0028e2: move.w $41c.w,d0; sub.w $404.w,d0; bcs.b $28e2`).
- **Busy Cycles / Busy VBLs**: Excluding the `$0028b8–$002920` sync/wait loop (~39.86%), active game work is **~60.14%** of total cycles (~96,375 cycles/VBL = **~0.60 busy VBLs per VBL**, or ~1.20 VBLs per 25 Hz frame).
- **Active Interrupts & Hardware State**:
  - HBL `$68`: `$00787a` (unused / RTE stub)
  - VBL `$70`: `$00294e` (increments `$41c.w`, drives `$02cf50` music/SFX tick)
  - Timer C `$114`: `$00787a` (TOS disabled)
  - IKBD `$118`: `$000fc2`
  - Timer B `$120`: `$00787a` (inactive)
  - Timer A `$134`: `$00787a` (inactive)
  - STE Hardware: `ste_linewidth_ff820f = $00`, `ste_hscroll_ff8265 = $00`, `ste_dma_ctrl_ff8901 = $00`, `blitter_ctrl_ff8a3c = $08` (all STE hardware acceleration unused — pure ST software renderer).

## Top CPU Hotspots
| PC Range | % Total Cycles | Cycles / VBL | Likely Role |
|---|---:|---:|---|
| `$0028b8–$002920` | 39.86% | 63,881 | VBL frame-rate limiter (`$41c.w - $404.w`) + `$ff8207` scanline-sync wait + screen swap |
| `$001e78–$002154` | 37.19% | 59,594 | Background tile/scroll strip unrolled `move.l (a4)+,disp(a0)` blit to backbuffer |
| `$00216e–$0021aa` | 3.43% | 5,497 | Row/strip clear & copy loop (`move.l (a4)+,(a0)+`, `lea $9c(a0),a0`, `dbra`) |
| `$001342–$001472` | 3.03% | 4,856 | Software sprite preshift/blitter (`movem.l (a0)+,d1-d4/d7`, `ror.l d0,d1..d4`) |
| `$002aba–$002bba` | 2.99% | 4,794 | Scroll/map buffer wrap & coordinate update (`subi.w #$a0`, `cmpi.w #$180,d6`) |
| `$001222–$001286` | 1.99% | 3,194 | Software sprite shift pass 2 (`rol.l d0,d2..d7`) |
| `$009aec–$009bc4` | 1.30% | 2,088 | Enemy / projectile movement & wave AI (`asr.l #6,d6`, `subq.w #1,$28(a0)`) |
| `$003dc2–$003dda` | 1.03% | 1,650 | Entity/collision bounds check |
| `$02d646–$02d74c` | 0.94% | 1,504 | Audio/music sequencer state update |
| `$00111a–$0011bc` | 0.85% | 1,354 | Masked 4-plane sprite draw (`and.l d7,(a1); or.l d1,(a1)+`) |

## Hardware & Compatibility Notes (`hwscan.py`)
- **Summary**: `0 crit`, `27 warn` across `$1000–$2f800` (21% code coverage).
  - `MFP_IRQ` (15 warnings, first `$1026`): clears/sets `$fa07/$fa09/$fa0b/$fa0d/$fa0f/$fa11/$fa13/$fa15`.
  - `MFP_TIMER` (3 warnings, first `$2e75a`): Timer D (`$fa1d/$fa25`) configuration.
  - `SYNC_MODE` (2 warnings, first `$78ca`): tests `$ff820a` bit 1 (50/60 Hz).
  - `VECTOR` (7 warnings, first `$78d8`): replaces VBL `$70.w`, IKBD `$118.w`, and Timer D `$110.w`.
- **1 MB STE Compatibility**: Runs cleanly in 1 MB RAM with zero critical `hwscan` issues.

## 1 MB STE Improvement Suggestions
1. **Offload Background Copy (`$001e78–$002154`, 37.19% CPU) to STE Blitter**: The single biggest active CPU cost (~59.6k cycles/VBL) is the unrolled `move.l (a4)+,disp(a0)` background copy. Using the STE Blitter (`$ff8a00..$ff8a3c`) in 2× bus-mastering mode can cut that copy cost dramatically and free ~30k+ cycles/VBL for 25 Hz -> 50 Hz headroom (or smoother multi-enemy waves).
2. **Offload Software Sprite Shifting (`$001342` + `$001222`, 5.02% CPU) to STE Blitter**: Replacing `ror.l`/`rol.l` + `and.l`/`or.l` (`$00111a`) with Blitter skew + halftone/logic ops frees another ~9k cycles/VBL.
3. **STE DMA Audio for Title/In-Game SFX**: Adding optional STE DMA PCM effects (`$ff8901`) can enrich audio without taxing YM2149 channels, while keeping 1 MB RAM usage within budget.
