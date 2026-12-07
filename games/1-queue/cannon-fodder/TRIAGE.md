# Cannon Fodder — 1 MB STE Triage Report

## Header & Metadata
- **Title**: Cannon Fodder
- **Slug**: `cannon-fodder`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, `FILES/CF1`, `FILES/CF2`, `FILES/CF3`, `FILES/SAV`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS** (boots cleanly on 1 MB STE and 2 MB STE into the title/intro loop: `ROYAL BRITISH LEGION` -> `CANNON FODDER` poppy -> `A Sensible Software Game` -> `STARRING`).
- **Tested Scene**: Title / intro sequence (`CANNON FODDER` poppy + sampled intro music). **Note on live gameplay**: Neither mouse clicks (`click:416:280`) nor keyboard keys (`space`, `Return`, `Escape`, `Control_R`) exited the title/intro loop under `triage_probe.py` on either 1 MB or 2 MB STE (likely requires mouse-grab / Port 0/1 mouse handling not triggered by `triage_probe.py`). Profiling and `hwscan.py` were captured on the title/intro screen.

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/cannon-fodder \
  --steps "wait:8,key:space,wait:4,key:space,wait:14,click:416:280,wait:12" \
  --profile --vbls 200
```
- `wait:8,key:space`: Dismisses PP HAGA green info screen.
- `wait:4,key:space`: Advances past splash/disclaimer to `CANNON FODDER` title/intro sequence.

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
*(Measured on title/intro screen with Timer A sampled audio active; live mission gameplay not yet profiled.)*
- **Buffering Mode**: Static screen at `$078000` (`flips: 0`).
- **Presented FPS & VBLs/Frame**: Not applicable on title screen (`flips: 0` over 200 VBLs).
- **Total Cycles/VBL**: `23,200,308` total cycles over `144.77` effective VBLs (`160,256` cycles/VBL).
- **Idle / VBL-Wait Spin**: **35.03%** (`8,126,680` cycles) in `$018a7c..$018aa4` (`subq.w #$1,$18b28.l / bne.b $18a9e / bra.b $18a7c`), which calls `$018ae0` (ACIA polling).
- **Busy Cycles/VBL & Busy VBLs**: `15,073,628` busy cycles (`94.06` busy VBLs across `144.77` VBLs = `104,121` busy cycles/VBL, **64.97% CPU load** on the title screen alone due to Timer A PSG sample playback + ACIA polling!).
- **Active Interrupts & Hardware State**:
  - HBL `$68`: `$e007ec` (TOS default)
  - VBL `$70`: `$01d7c6` (custom VBL handler)
  - Timer A `$134`: `$02caf6` (**active** — high-rate YM2149 PSG sample playback!)
  - IKBD `$118`: `$009a3a` (custom IKBD handler)
  - Timer C `$114`: `$e04406` (TOS), Timer B `$120`: `$000000`
  - STE Hardware: `screen_base=$078000`, `sync_ff820a=$fe` (50 Hz), `res_ff8260=$00` (ST Low), `ste_linewidth_ff820f=$00`, `ste_hscroll_ff8265=$00`, `ste_dma_ctrl_ff8901=$00`, `blitter_ctrl_ff8a3c=$08` (unused).

## Top CPU Hotspots (Title / Intro Scene)
| PC Range | % Total Cycles | Cycles/VBL | Likely Role (from `triage.json`) |
|---|---:|---:|---|
| `$018a7c–$018aa4` | 35.03% | 56,135 | Main wait loop (`subq.w #$1,$18b28.l`, calls `$018ae0`) |
| `$018ae0–$018b24` | 33.60% | 53,844 | Tight ACIA `$fffc00` status polling (`move.b $fffc00.l,d0`, `btst.b #$7,d0`) |
| `$02caf6–$02cb2c` | 30.65% | 49,121 | Timer A YM2149 PSG sample/music ISR (`movep.l d6,$0(a1)`, `a1=$ffff8800`) |
| `$01d7c6–$01d7dc` | 0.14% | 224 | VBL ISR wrapper (`jsr $24206.l`) |
| `$02474c–$024796` | 0.10% | 167 | Sound/music mixer tick (`jsr $2517e.l`) |

## Hardware & Compatibility Notes (`hwscan.py`)
- `hwscan` over `$18a00–$2dc00` (86,528 bytes, 52% code): **1 critical**, **0 warnings**:
  - `$02cb14` (`crit`, `YM_MIRROR`): `movep.l d6, $0(a1)` (`YM_SELECT+YM_DATA+YM_MIRROR`, `a1=$ffff8800`) — writes to `$ff8804/06` mirror, causing a bus error on Falcon.
- Runs cleanly in 1 MB RAM.

## 1 MB STE Improvement Suggestions
1. **Replace Timer A YM2149 Sample Playback (`$02caf6`, 30.65% CPU) with STE DMA Audio (`$ff8901`)**:
   - The Timer A ISR (`$02caf6`) burns **~30.65% of total 8 MHz CPU** (`49,121` cycles/VBL) pushing PCM samples via `movep.l` to the YM2149 (and causes the Falcon `YM_MIRROR` bus error). Playing samples via STE DMA sound (`$ff8901–$ff8921`) drops audio overhead to **~0% CPU** and fixes Falcon compatibility.
2. **Eliminate Busy ACIA Polling (`$018ae0`, 33.60% CPU)**:
   - Polling `$fffc00` inside the wait loop burns 33.6% CPU; interrupt-driven IKBD (`$009a3a`) or VBL-gated polling eliminates this waste.
3. **STE Blitter & Hardware Scroll for Top-Down Map Gameplay**:
   - Once live mission gameplay is profiled (with mouse grab / Port 0/1 input), Cannon Fodder's 4-way scrolling terrain and squad/explosion blits are strong candidates for STE `HSCROLL` (`$ff8265`) + `LINEWIDTH` (`$ff820f`) and STE Blitter (`$ff8a00`).
