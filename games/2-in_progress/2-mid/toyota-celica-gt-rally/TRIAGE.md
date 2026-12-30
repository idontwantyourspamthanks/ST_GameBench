# Toyota Celica GT Rally — Triage Report

## 1. Header & Metadata
- **Title**: Toyota Celica GT Rally
- **Slug**: `toyota-celica-gt-rally`
- **Loader / Variant**: Floppy (`Toyota Celica GT Rally (1990)(Gremlin)[cr Empire].st`, 819,200 bytes)
- **1 MB STE (TOS 1.62) Boot Status**: `PASS`
- **Tested Scene**: Live race start in cockpit view (England practice stage, checkered flag waving, dashboard + 3D road/scenery ahead, throttle held).

## 2. Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/toyota-celica-gt-rally \
  --mode floppy \
  --target "games/queue/toyota-celica-gt-rally/originals/Toyota Celica GT Rally (1990)(Gremlin)[cr Empire].st" \
  --steps "wait:6,key:space,wait:15,key:space,wait:2,key:Return,wait:45,key:space,wait:3,key:Control_R,wait:4,hold:space:0.3,wait:5,key:space,wait:4,key:Control_R,wait:8,hold:Control_R:0.3,wait:6,hold:Control_R:0.3,wait:38,key:Up,wait:2" \
  --profile --vbls 200 --hold-key Control_R
```
- **Notes**: `space` exits the Empire cracktro, `space` + `Return` passes the "Press a key..." / Angel Face crack screen, `space` + `Control_R` skips Toyota/Celica/Gremlin screens into Control Preferences, `hold:space:0.3` exits Control Preferences, `Control_R` enters Practice, `hold:Control_R:0.3` selects England, `hold:Control_R:0.3` dismisses the HELP prompt and loads the stage.

## 3. VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Back-buffer copy to fixed display base (`$ff8201`/`$ff8203` fixed at `$0f8000`; `0` page flips). `$00691e–$006a08` (`movem.l` copy) blits the back buffer to screen.
- **Presented FPS & VBLs/frame**: `0.0 FPS` by `$ff8201`/`$ff8203` flip (`flips: 0`), but `prof.txt` shows `$00632c` (VBL-wait sync) executed **15 times** across `145` VBLs (`$006298` VBL ISR), i.e., **~9.7 VBLs/frame (~5.2 FPS)** during the heavy flag/stage-start frame sequence.
- **Total Cycles**: `23,396,060` cycles across `145.99` effective VBLs (`160,256` cycles/VBL).
- **ROM / TOS %**: `0.0%` (fully bare-metal during gameplay).
- **Idle / VBL-wait Spin %**: `7.82%` (`$006330: tst.b $af2.w / beq.b $6330`, `1,830,300` cycles across 15 waits).
- **Busy Cycles & Busy VBLs**: `21,565,760` busy cycles = `134.57` busy VBLs total (`~8.97` busy VBLs/frame across 15 frames).
- **Active Interrupts / Hardware State**:
  - HBL `$68`: `$006944`
  - VBL `$70`: `$006298` (145 calls; calls `$0064e2`, sets `$af2.w` sync flag)
  - Timer C `$114`: `$0076d8`
  - IKBD `$118`: `$006338`
  - Timer B `$120`: `$0065ac` (horizon/dashboard raster split)
  - Timer A `$134`: `$002366` (YM2149 `movep.l` digidrum/engine PCM playback, `7.90%` CPU!)
  - Sync `$ff820a`: `$fe` (50 Hz), Res `$ff8260`: `$00` (ST Low)
  - STE Linewidth `$ff820f`: `$00`, HScroll `$ff8265`: `$00`, DMA `$ff8901`: `$00`, Blitter `$ff8a3c`: `$00` (all unused)

## 4. Top CPU Hotspots
| PC Range | % Total Cycles | Cycles / VBL | Likely Role (from `prof.txt`) |
|---|---|---|---|
| `$0064e2–$0068f2` | 42.46% | 68,039 | Software bit-shifted sprite/background/horizon blitter (`ror.l`/`lsr.w` + `or.w`) |
| `$00691e–$006a08` | 11.38% | 18,242 | Back-buffer to screen `movem.l (a0)+,d0-d6/a3` copy + shifted word blit |
| `$006298–$006336` | 8.21% | 13,162 | VBL ISR (`$006298`, 145 calls) + VBL-wait spin (`$006330`, 7.82%) |
| `$002366–$00237c` | 7.90% | 12,659 | Timer A YM2149 `movep.l` sample/engine audio ISR |
| `$0056c6–$0058e0` | 6.31% | 10,107 | Road/scenery object list & screen-space span setup |
| `$006ebc–$006fae` | 3.49% | 5,588 | `movem.l` rectangular buffer copy/clear (`d0-d6/a2-a4`) |
| `$00b90e–$00bc98` | 3.27% | 5,248 | 3D world-to-screen projection (`divs.w d6,d0/d1`) |
| `$00dcf2–$00dec4` | 3.11% | 4,978 | 3D road/polygon perspective math (`divs.w`/`muls.w`) |
| `$00db60–$00dcb4` | 2.88% | 4,610 | Track segment / roadside object Z-projection (`divs.w`/`divu.w`) |

## 5. Hardware & Compatibility Notes (`hwscan.py`)
- **Code range**: `$1b00–$11f00` (68% coverage).
- **Findings**: 22 `warn`, `0 crit`:
  - `DMA_MODE` / `DMA_DATA` (`$1b00`, `$1b08`): direct FDC/DMA disk access (`$8604/$8606`), which will break HD/GEMDOS loading unless patched to GEMDOS/file I/O.
  - `VECTOR` (`$30f2..$3258`, `$64ea`) & `MFP_TIMER` (`$30f6..$65d2`): writes Timer A (`$134`, `TACR`/`TADR`) for YM sample audio and Timer B (`$120`, `TBCR`/`TBDR`) for raster splits.
- **STE / Falcon compatibility**: Direct FDC access (`$8604/$8606`) + `movep.l` YM sample playback + custom MFP Timer A/B. No Falcon YM mirrors (`$ff8804/06`).
- **1 MB RAM**: Fits in 1 MB RAM (`screen_base` `$0f8000`).

## 6. 1 MB STE Improvement Suggestions
1. **Realistic FPS Target**: Currently ~5.2 FPS (~9.7 VBLs/frame) at stage start. By moving YM `movep.l` audio to STE DMA, eliminating the `movem.l` screen copy via hardware page-flipping, and offloading `$0064e2` (`42.46%`) to the STE Blitter, **12.5–16.7 FPS (3–4 VBLs/frame)** is achievable on 1 MB 8 MHz STE.
2. **STE Blitter for `$0064e2` (`42.46%`) & `$006ebc` (`3.49%`)**: Over 45% of CPU time is spent in software bit-shifting (`ror.l`/`lsr.w`) and `movem.l` copies. Using the STE Blitter (`SKEW` + `ENDMASK` + `HOP`) for background/horizon/sprite blits will cut this drastically.
3. **Hardware Page Flipping (`$ff8201`/`$ff8203`)**: Eliminate the `$00691e` (`11.38%`) `movem.l` back-buffer-to-screen copy by alternating two 32 KB screen buffers in hardware.
4. **STE DMA Audio (`7.90%` savings)**: Replace Timer A (`$002366`) `movep.l` YM sample playback with STE DMA sound (`$ff8901`) for zero-CPU engine/SFX playback and cleaner audio quality.
5. **Patch Direct FDC (`$8604/$8606`)**: Required for HD/VHD conversion.
