# Triage Report: Speedboat Assassin (`speedball`)

## Header & Metadata
- **Title**: Speedboat Assassin (note: queued under `games/queue/speedball` / `originals/SPEEDBA`, but the actual binary is *Speedboat Assassin*, 1989 Mastertronic / Binary Design Ltd, not Bitmap Brothers' *Speedball*)
- **Slug**: `speedball`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, target `SPEEDBA`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS**
- **Tested Scene**: Live gameplay — Player 1 boat racing on water with helicopter/mines overhead (`TIME 17`, `HIGH 050000`), profiled with `--hold-key Right`.

## Boot & Navigation Recipe
```
wait:6,key:space,wait:14,key:space,wait:4,key:Return,wait:3,key:1,wait:3,key:space,wait:14,hold:Control_R:0.4,wait:6,hold:Control_R:0.4,wait:6
```
- `wait:6,key:space`: dismisses PP HAGA hardware-detect splash.
- `wait:14,key:space`: skips loading picture to *Speedboat Assassin* title screen.
- `key:space` on title screen -> options menu (`PLAYERS / P1 CONTROL / P2 CONTROL`).
- `hold:Control_R:0.4` (x2): advances past high-score table (`TOP ASSASSINS`) into live gameplay. (Short `key:Control_R` taps are missed by the 50 Hz VBL poller; a 0.4 s hold is required.)

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Single-buffered at fixed `screen_base = $000400` (`$ff8201`/`$ff8203` never flip; `flips = 0` over 200 VBLs).
- **Presented FPS & VBLs/frame**: `0.0` hardware page-flips/sec (`flips: 0`, `vbls_per_frame: null` because the game renders directly to `$000400` without `$ff8201/$ff8203` page-flipping).
- **Total Cycles & Busy VBLs**:
  - Profiled window: `23,347,204` cycles (`145.69` effective VBLs; `0.0%` ROM).
  - Auto-detected `idle_pct`: `0.0%` (`idle_loops: []`). However, `$047b56`–`$047c16` (`11.53%` of total cycles) contains a VBL-flag spin loop at `$047b94: tst.b $5328c.l / bne.w $47b94`, indicating ~11% VBL-wait overhead inside that wrapper.
  - **Busy VBLs**: ~`128.9`–`145.7` busy VBLs across the 145.7-VBL sample (~88–100% CPU utilization).
- **Active Interrupts & Hardware State**:
  - VBL (`$70`): `$047cec` (custom VBL handler)
  - Timer B (`$120`): `$047cbc` (active raster split / water-horizon palette & scroll)
  - Timer A (`$134`): `$0654ba` (active, likely audio/music)
  - Timer C (`$114`): `$e04406` (TOS ROM)
  - IKBD (`$118`): `$048cee` (custom keyboard/joystick handler)
  - HBL (`$68`): `$e007ec` (TOS ROM)
  - STE Hardware: **Unused** (`ste_linewidth_ff820f = $00`, `ste_hscroll_ff8265 = $00`, `ste_dma_ctrl_ff8901 = $00`, `blitter_ctrl_ff8a3c = $08`).
  - Sync/Mode: `sync_ff820a = $fe` (50 Hz), `res_ff8260 = $00` (ST Low).

## Top CPU Hotspots (`$47900`–`$53500`)
| PC Range | % Cycles | Cycles/VBL | Likely Role (from instructions) |
|---|---:|---:|---|
| `$04e34c`–`$04e3ae` | 25.28% | 40,520 | Object/sprite depth-sort or collision list (`move.w $4(a0),d0`, `move.w $4(a1),d1`, `ble.w`) |
| `$0479b4`–`$0479f6` | 11.97% | 19,182 | Screen/buffer clear or block fill (`movem.l d1-d7/a1-a6,-(a0)`) |
| `$047b56`–`$047c16` | 11.53% | 18,481 | Frame sync / VBL-wait wrapper (`tst.b $5328c.l / bne.w $47b94`, `movem.l`) |
| `$04c82a`–`$04c98a` | 8.07% | 12,940 | Software-shifted sprite/object plotter (`rol.l d1,d5..d7`) |
| `$05093c`–`$050a0a` | 6.87% | 11,005 | 3D/perspective projection math (`divs.w d3,d1`, `divu.w d1,d2`, `muls.w #$1f4,d1`) |
| `$0493b4`–`$04941e` | 6.70% | 10,730 | Linear memory/screen copy (`move.l (a0)+,(a1)+`) |
| `$04b9d4`–`$04ba96` | 5.02% | 8,041 | Backdrop/strip blitter (`movem.w (a0)+,d4-d7`) |
| `$04d060`–`$04d2d2` | 4.37% | 7,001 | Software-shifted sprite plotter (`ror.l d1,d5..d7`) |
| `$0505ac`–`$0507f4` | 3.40% | 5,454 | Perspective/water span renderer (`lsr.w #$8,d1`) |
| `$047cbc`–`$047e20` | 3.39% | 5,440 | VBL + Timer B raster interrupt handler (`fffa1b`/`fffa21`, `bclr.b #$0,$fffa0f`) |

## Hardware & Compatibility Notes (`hwscan.py`)
- `hwscan` scanned `$47900`–`$53500` (55% code coverage): **0 critical issues**, 9 warnings:
  - `MFP_TIMER` (3): `$047d8a`, `$047d92`, `$047d98` write `MFP_TBCR` (`$fffa1b`) and `MFP_TBDR` (`$fffa21`) for Timer B raster splits.
  - `VECTOR` (1): `$047db4` writes `$120.l` (Timer B vector).
  - `MFP_IRQ` (5): `$047dc4` (`MFP_ISRA`), `$048d2e`–`$048e96` (`MFP_ISRB` in IKBD handler).
- No Falcon YM mirrors (`$ff8804/06`), no illegal STE register assumptions, fits comfortably in 1 MB ST RAM.
- **Note**: Directory/slug is named `speedball` (`originals/SPEEDBA`), but the actual game is *Speedboat Assassin*.

## 1 MB STE Improvement Suggestions
1. **Double-buffering via `$ff8201/$ff8203`**: Currently single-buffered at `$000400`; adding a second 32 KB screen buffer in 1 MB RAM and flipping in the VBL (`$047cec`) eliminates tearing/flicker during `movem.l` clears (`$0479b4`).
2. **STE Blitter for Clear & Copy (`$0479b4` + `$0493b4`, 18.67% combined)**: Offloading the screen clear and linear buffer copy to the STE Blitter frees ~30,000 cycles/VBL (~19% of a VBL).
3. **STE Blitter for Sprite Shifting (`$04c82a` + `$04d060`, 12.44% combined)**: Replacing `rol.l`/`ror.l` CPU barrel-shifting with Blitter skew + endmask saves significant CPU time and enables smooth 25–50 fps updates.
4. **Optimize `$04e34c` Object Loop (25.28%) & `$05093c` Division (`divs.w`/`divu.w`, 6.87%)**: Replace repeated `divs.w`/`divu.w` (140+ cycles each) with a 1/`z` reciprocal lookup table (`muls.w` + shift), and bound/unroll the `$04e34c` sort/list pass.
