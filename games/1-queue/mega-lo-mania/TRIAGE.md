# Mega Lo Mania — Triage Report

## Header & Metadata
- **Title**: Mega Lo Mania
- **Slug**: `mega-lo-mania`
- **Loader Type**: PP's HAGA (`RUNME.TOS` + `HAGA` in `originals/MEGALOMA/`)
- **1 MB STE (TOS 1.62) Boot Status**: `PASS` — boots cleanly on 1 MB STE past HAGA splash, STE hi-color intro pic, `MEGA LO MANIA` title, `PLAYER SELECT`, `INSERT DISK 2` swap prompt, and into the `Aloha of the 1st Epoch` island deployment screen.
- **Tested Scene**: Animated `Aloha of the 1st Epoch` tower-deployment screen (full-screen animated water/sun + blinking sector & UI, `PLAY ISLAND` clicked; note: right-click man allocation on `[tower] 0` did not register via headless Xvfb `xdotool` button 3, so profiling captures the active engine loop on the animated deployment screen). Also verified `OPTIONS` screen (`SPEECH ON / MUSIC OFF / SFX OFF`).

## Boot & Navigation Recipe
```
--steps "wait:6,key:space,wait:16,key:space,wait:6,click:160:100,wait:14,lclick,wait:8,rel:110:84,wait:1,lclick,wait:5,lclick,wait:6,key:space,wait:8,rel:-15:240,wait:1,lclick,wait:3"
```
- `wait:6, key:space`: dismiss PP's HAGA splash.
- `wait:16, key:space`: advance past STE hi-color intro pic.
- `click:160:100`, `lclick`: advance title logo to `PLAYER SELECT`.
- `rel:110:84, lclick`: select `SCARLET` portrait -> `INSERT DISK 2 IN DRIVE A`.
- `lclick, key:space`: dismiss virtual Disk 2 prompt -> `Aloha of the 1st Epoch`.
- `rel:-15:240, lclick`: click `PLAY ISLAND` -> tower deployment (`[tower] 0 / [man] 100`).
- (`rel:-15:185, lclick` from `Aloha` opens `OPTIONS`, showing `AUTO SLOW OFF`, `SPEECH ON`, `MUSIC OFF`, `SFX OFF`).

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Fixed/single-screen or non-flipped during sampled window (`screen_base = $043500`, `flips: 0` over 200 VBLs).
- **Effective VBLs Profiled**: `145.11` VBLs (`23,255,284` total cycles).
- **Idle / VBL-Wait Spin**: `0.0%` auto-detected, **however** `$004786–$0047a0` (`27.09%`, `43,406` cycles/VBL) is the VBL/frame sync wait (`tst.l $5738.l; bne.b $4794`).
- **Busy Cycles / Busy VBLs**: Excluding `$004786–$0047a0`, active CPU work is **~72.91%** (`~116,850` cycles/VBL, **~0.73 busy VBLs per VBL**). Note that the main loop (`$0064e4`) only ticked ~7 times per 100 VBLs (~3.5–7.7 Hz) on the animated water screen due to heavy software sprite/water rendering.
- **Active Interrupts & Hardware State**:
  - HBL `$68`: `$e007ec` (TOS)
  - VBL `$70`: `$005856`
  - Timer C `$114`: `$005ffa` (stub)
  - IKBD `$118`: `$005bd0` (custom IKBD packet handler reading `$fffc00`/`$fffc02`)
  - Timer B `$120`: `$005ffa` (inactive)
  - Timer A `$134`: `$005ffa` (inactive)
  - STE Hardware: `ste_linewidth_ff820f = $00`, `ste_hscroll_ff8265 = $00`, `ste_dma_ctrl_ff8901 = $00`, `blitter_ctrl_ff8a3c = $08` (all STE hardware acceleration unused).

## Top CPU Hotspots
| PC Range | % Total Cycles | Cycles / VBL | Likely Role |
|---|---:|---:|---|
| `$004d60–$004ff6` | 42.09% | 67,446 | Masked software sprite/water blitter (`and.w d2,disp(a2)`, `or.w d0,disp(a2)`) |
| `$004786–$0047a0` | 27.09% | 43,406 | **Frame sync wait** (`tst.l $5738.l; bne.b $4794`) |
| `$0053bc–$005580` | 18.44% | 29,559 | Software sprite preshifting & copy (`move.w (a2)+,(a3)+`, `ror.l d1,d0/d2`) |
| `$0055da–$00563c` | 1.71% | 2,742 | 4-plane tile/sprite word write (`move.w (a0)+,disp(a2)`) |
| `$004b06–$004b56` | 1.13% | 1,811 | Sprite draw dispatch wrapper (`jsr $4d60.l`) |
| `$0094f2–$0095a6` | 1.12% | 1,787 | YM2149 audio/music driver (`mulu.w $9bc8.l,d0`, channel envelope step) |
| `$016a80–$016b30` | 0.73% | 1,171 | Object/UI list traversal |
| `$0178fc–$017a72` | 0.72% | 1,154 | Epoch/island UI render (`jsr $4b06.w`) |
| `$005c32–$005c8c` | 0.67% | 1,075 | IKBD ISR tail (`bclr.b #$6,$fffa11.l`) + packet store |
| `$005bd0–$005bf8` | 0.60% | 959 | IKBD ISR entry (`$fffc00`/`$fffc02` read) |

## Hardware & Compatibility Notes (`hwscan.py`)
- **Summary**: `0 crit`, `17 warn` across `$4100–$24000` (63% code coverage).
  - `MFP_IRQ` (10 warnings, first `$5a88`): `movep.w` / `bclr`/`bset` on `$fffa07..$fffa17`.
  - `SYNC_MODE` (1 warning at `$5f4c`): tests `$ff820a` bit 1 (50/60 Hz).
  - `VECTOR` (6 warnings, first `$56c6`): replaces Trap #1 `$84.w`, IKBD `$118.w`, VBL `$70.w`.
- **User Wish (`games/queue/README.md`)**: *"have all the audio and music enabled at the same time."*
  - Verified in `OPTIONS`: `SPEECH ON`, `MUSIC OFF`, `SFX OFF` — on stock ST, YM2149 PSG must multiplex chip music, SFX, and 4-bit sampled speech, so they are mutually exclusive/toggled.

## 1 MB STE Improvement Suggestions
1. **Simultaneous Speech + SFX + Music via STE DMA Audio (`$ff8901`) — Directly Addresses User Wish**: Route Mega Lo Mania's 4-bit sampled speech and digitized SFX to the STE DMA sound hardware (`$ff8900–$ff8924` at 6.25/12.5 kHz, software-mixed into a small ring buffer if speech+SFX overlap), leaving all 3 YM2149 channels (`$ff8800/$ff8802`, driven by `$0094f2`) dedicated to continuous background music. Also unlock the `OPTIONS` menu toggles so `SPEECH ON`, `MUSIC ON`, and `SFX ON` can all remain active simultaneously.
2. **Offload Masked Software Blits (`$004d60` + `$0053bc`, 60.53% CPU) to STE Blitter**: Over 60% of total CPU (~97k cycles/VBL) is spent in `and.w`/`or.w` + `ror.l` software sprite/water blitting. Moving sprite/tile blits and shifts to the STE Blitter (`$ff8a00..$ff8a3c`) will dramatically improve frame rate and mouse responsiveness on both the Epoch map and crowded RTS battles.
3. **Mouse-Poll Responsiveness**: Because the main loop (`$0064e4`) only samples `$409c/$409d` once per rendered frame, decoupling IKBD click latching or boosting render FPS via the Blitter will make UI clicks feel instant.
