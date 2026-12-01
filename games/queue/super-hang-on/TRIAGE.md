# Super Hang-On — Triage Report

## 1. Header & Metadata
- **Title**: Super Hang-On
- **Slug**: `super-hang-on`
- **Loader / Variant**: Floppy (`Super Hang-On (1988)(Sega).st`, 819,200 bytes, clean single-disk image; avoids the cracktro/disk-swap prompt of the 2-disk set and the slow 718 KB single-file `HANG-ON.PRG` in `[cr Replicants].st`)
- **1 MB STE (TOS 1.62) Boot Status**: `PASS`
- **Tested Scene**: Live race on Beginner Course (Africa Stage 1), accelerating (`Up` held, 90 km/h) with roadside trees, mountains, and rival bikes.

## 2. Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/super-hang-on \
  --mode floppy \
  --target "games/queue/super-hang-on/originals/Super Hang-On (1988)(Sega).st" \
  --steps "wait:45,key:space,wait:60,key:space,wait:5,key:Control_R,wait:5,key:c,wait:1,key:Control_R,wait:5,key:Control_R,wait:6,key:Control_R,wait:10" \
  --profile --vbls 200 --hold-key Up
```
- **Notes**: Boots through Electric Dreams logo and title screen (`~105s` total floppy load), `space` skips credits/demo, `Control_R` enters options, `c` selects Joystick control, `Control_R` starts game, `Control_R` selects Beginner (Africa), `Control_R` selects music ("Outride a Crisis") and enters the race.

## 3. VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Single-buffered (`$ff8201`/`$ff8203` fixed at `$0f8000`; `0` screen-base flips).
- **Presented FPS & VBLs/frame**: `0.0 FPS` by `$ff8201`/`$ff8203` flip (`flips: 0`), but `prof.txt` shows the main game loop (`$00104c–$0010d6`) executed **47–48 iterations** across `144` VBLs (`$001a92` VBL ISR), i.e., **~3.0 VBLs/frame (~16.7 Hz game/render rate)**.
- **Total Cycles**: `23,213,924` cycles across `144.86` effective VBLs (`160,256` cycles/VBL), `~483,623` cycles/frame (`~3.02` VBLs/frame).
- **ROM / TOS %**: `0.0%` (fully bare-metal; no TOS calls in gameplay).
- **Idle / VBL-wait Spin %**: `~2.7%` (`$00107c: tst.b $7668.l / bne.b $107c`, `619,328` cycles = `2.67%` of total) plus `stop #$2100` inside VBL/Timer B (`$001a92–$001b36`, `9.03%` total including raster palette splits).
- **Busy VBLs**: `~141` busy VBLs across 48 frames (`~2.94` busy VBLs/frame, or `~2.67` busy VBLs/frame excluding VBL/Timer B `stop #$2100` wait).
- **Active Interrupts / Hardware State**:
  - HBL `$68`: `$001b30`
  - VBL `$70`: `$001a92` (144 calls; clears `$7668` sync flag and sets up Timer B)
  - Timer C `$114`: `$0015b6` (YM music/SFX driver)
  - IKBD `$118`: `$001850`
  - Timer B `$120`: `$001ad6` (horizon/road raster palette splits writing `$ffff8244.l` and `stop #$2100`)
  - Timer A `$134`: `$000800` (inactive)
  - Sync `$ff820a`: `$fe` (50 Hz), Res `$ff8260`: `$00` (ST Low)
  - STE Linewidth `$ff820f`: `$00`, HScroll `$ff8265`: `$00`, DMA `$ff8901`: `$00`, Blitter `$ff8a3c`: `$00` (all unused)

## 4. Top CPU Hotspots
| PC Range | % Total Cycles | Cycles / VBL | Likely Role (from `prof.txt`) |
|---|---|---|---|
| `$004f42–$005970` | 22.85% | 36,614 | Compiled/unrolled byte-wise masked sprite blitter (`move.b`/`and.b`/`or.b`) |
| `$005df2–$005e7e` | 12.34% | 19,782 | Playfield/grass/road background clear (`move.l #$aaaaffff` / `#$5555ffff`) |
| `$003c5a–$003e86` | 9.04% | 14,494 | Road scanline / curb / stripe drawing loop |
| `$001a92–$001b36` | 9.03% | 14,467 | VBL + Timer B raster split ISR (`stop #$2100` + `$ffff8244.l` palette writes) |
| `$003ac6–$003c30` | 8.45% | 13,539 | Road geometry / edge table stepping |
| `$003938–$003a84` | 6.79% | 10,888 | HUD / score / speed (`divu.w #$a,d0`) + road segment setup |
| `$005ca4–$005dca` | 6.61% | 10,589 | Horizon / mountain parallax strip copy (`move.l (a1)+,(a0)+`) |
| `$002412–$002562` | 4.88% | 7,819 | Object / rival / roadside sprite Z-projection & scaling (`muls.w` / `asr.l #$8`) |
| `$003850–$003902` | 4.24% | 6,797 | Road perspective division (`divs.w d7,d0`) |
| `$001d6e–$001eea` | 2.86% | 4,585 | Bike/object screen-space sprite prep |
| `$00104c–$0010d6` | 2.77% | 4,432 | Main frame loop + VBL-wait spin (`$00107c: tst.b $7668.l`) |

## 5. Hardware & Compatibility Notes (`hwscan.py`)
- **Code range**: `$1000–$7600` (88% coverage).
- **Findings**: 9 `warn` (`MFP_IRQ` ×3 at `$16e6`, `$1884`, `$1b26` clearing `MFP_ISRA`/`MFP_ISRB`; `MFP_TIMER` ×6 at `$1a96..$1b1a` configuring Timer B `TBCR`/`TBDR` for raster splits), `0 crit`.
- **STE / Falcon compatibility**: Uses custom VBL/Timer B/Timer C/IKBD vectors and `$fffffa0f/$11/$1b/$21`. No Falcon YM mirrors (`$ff8804/06`). Single-buffered `$0f8000` relies on 50 Hz VBL + Timer B raster timing.
- **1 MB RAM**: Fits easily in 1 MB RAM (`screen_base` at `$0f8000`).

## 6. 1 MB STE Improvement Suggestions
1. **Realistic FPS Target**: Currently ~16.7 Hz (3 VBLs/frame, ~2.67 busy VBLs/frame). With STE Blitter offloading and double-buffering, **25 FPS (2 VBLs/frame)** is a very realistic target on 1 MB 8 MHz STE.
2. **STE Blitter for Background Clear (`12.34%`), Horizon Copy (`6.61%`), and Road/Sprite Blits (`22.85%`)**:
   - `$005df2` (solid/dithered playfield clear) and `$005ca4` (horizon parallax copy) are pure rectangular fills/copies — ideal for STE Blitter (`$ff8a00`), freeing ~15–18% CPU.
   - `$004f42` (byte-by-byte masked sprite blitter, `22.85%`) can use the STE Blitter with `SKEW` + `ENDMASK` + `HOP=3` (`S AND D` / `S OR D`), or word-wide pre-shifted sprites, saving another ~10–12% CPU.
3. **Double-Buffering (`$ff8201`/`$ff8203`)**: Currently single-buffered at `$0f8000` (32 KB). Adding a second 32 KB screen buffer in 1 MB RAM eliminates mid-frame tearing/flicker when running at 25 FPS (2 VBLs/frame).
4. **STE DMA Audio**: Replace or augment the Timer C (`$0015b6`) YM2149 SFX/engine hum with STE 12.5/25 kHz DMA PCM engine/tire audio for zero CPU overhead.
5. **Precomputed `1/z` Table for Road Perspective (`$003850`, `4.24%`)**: Replacing `divs.w d7,d0` in the scanline road loop with a reciprocal lookup + `muls.w` saves ~100 cycles per scanline.
