# Little Computer People — Triage Report

## 1. Header & Metadata
- **Title**: Little Computer People
- **Slug**: `little-computer-people`
- **Loader / Variant**: Floppy (`Little Computer People - Eng.st`, 737,280 bytes, GEMDOS FAT with `LCP.PRG` + `CONAN` + `DATA/` + `DESKTOP.INF`)
- **1 MB STE (TOS 1.62) Boot Status**: `PASS`
- **Tested Scene**: Live gameplay inside the 3-story house (`A:\LCP.PRG`, after completing the "HOUSE-ON-A-DISK" guestbook). Character and dog animated in the house.

## 2. Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/little-computer-people \
  --mode floppy \
  --target "games/queue/little-computer-people/originals/Little Computer People - Eng.st" \
  --autorun "A:\LCP.PRG" \
  --steps "wait:22,key:a,key:Return,wait:1,key:0,key:1,key:0,key:1,key:9,key:0,key:Return,wait:1,key:1,key:2,key:0,key:0,key:Return,wait:1,key:p,key:Return,wait:25" \
  --profile --vbls 200
```
- **Notes**: `Little Computer People - Eng.st` boots to TOS Desktop unless `A:\LCP.PRG` is autorun. At the guestbook prompt, enter Name (`A` + `Return`), Date (`010190` + `Return`), Time (`1200` + `Return`), and AM/PM (`P` + `Return`).

## 3. VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Single-buffered (`$ff8201`/`$ff8203` fixed at `$0fee00`; 0 page flips over 200 VBLs).
- **Presented FPS & VBLs/frame**: `0.0 FPS` by screen-base flip (`flips: 0`); the game updates dirty rectangles/sprites directly into the single screen buffer (`$0fee00`) and via TOS VDI/AES (`trap #2`).
- **Total Cycles**: `23,325,396` cycles across `145.55` effective VBLs (`160,256` cycles/VBL).
- **ROM / TOS %**: `38.6%` (`trap #1` GEMDOS `Super()` polling and TOS VDI/AES calls).
- **Idle / Spin %**: The profiler's loop heuristic flagged `$029886–$0298ae` (`17.11%`) as a spin loop, but disassembly in `prof.txt` shows it is an unrolled `move.l (a0)+,(a1)+` buffer copy (23 calls, 1,000 iterations/call), **not** a VBL-wait spin. The actual timing wait is `$027e5a–$027ece` (`2.88%`) calling `$0276ae` (`16.42%`) + `trap #1` (`9.65%`) in a loop polling `_vbclock` (`$462`) / `_hz_200` (`$4bc`).
- **Busy VBLs (total over profile)**: `120.64` VBLs (excluding the flagged `$029886` copy, or `145.55` VBLs total including the copy and busy-polling).
- **Active Interrupts / Hardware State**:
  - HBL `$68`: `$e007ec` (TOS ROM)
  - VBL `$70`: `$e00802` (TOS ROM)
  - Timer C `$114`: `$e04406` (TOS ROM)
  - IKBD `$118`: `$e03ca0` (TOS ROM)
  - Timer B `$120`: `$000000` (unused)
  - Timer A `$134`: `$014710` (custom sound/music driver, `bclr.b #$5,$fffffa0f.l`)
  - Sync `$ff820a`: `$02` (50 Hz), Res `$ff8260`: `$00` (ST Low)
  - STE Linewidth `$ff820f`: `$00`, HScroll `$ff8265`: `$00`, DMA `$ff8901`: `$00` (unused)
  - Blitter `$ff8a3c`: `$83` (TOS 1.62 Blitter enabled for VDI)

## 4. Top CPU Hotspots
| PC Range | % Total Cycles | Cycles / VBL | Likely Role (from `prof.txt`) |
|---|---|---|---|
| `$029886–$0298ae` | 17.11% | 27,428 | Unrolled `move.l (a0)+,(a1)+` screen/buffer block copy (23 calls) |
| `$0276ae–$027774` | 16.42% | 26,307 | Supervisor-mode timer poll (`Super(0)` via `$12690` to read `$462`/`$4bc`, 10,294 calls!) |
| `$012690–$01269e` | 9.65% | 15,466 | GEMDOS `trap #$1` wrapper (`Super()` / TOS calls, 20,662 calls) |
| `$02905a–$0292ce` | 9.52% | 15,260 | Software sprite / planar tile blitter loop |
| `$027e5a–$027ece` | 2.88% | 4,614 | Frame/tick delay loop calling `$0276ae` and comparing `$5272c` |
| `$027a32–$027bfe` | 1.59% | 2,544 | House/character state or animation update |
| `$014710–$014728` | 1.20% | 1,918 | Timer A ISR (`ori.w #$700,sr`, increments `$4dd22`, checks `$147e7`/`$147e6`) |
| `$0147d6–$0147de` | 0.62% | 999 | Timer A ISR exit (`bclr.b #$5,$fffffa0f.l`, `rte`) |

## 5. Hardware & Compatibility Notes (`hwscan.py`)
- **Code range**: `$12600–$2ad00` (92% coverage).
- **Findings**: 3 `warn` (`MFP_IRQ` at `$14760`, `$147ae`, `$147d6`: `bclr.b #$5, $fffffa0f.l` on `MFP_ISRA`), `0 crit`.
- **STE / Falcon compatibility**: Uses TOS GEMDOS/VDI/AES cleanly; no Falcon YM mirrors (`$ff8804/06`) or hardware overscan tricks. Works cleanly in 1 MB STE.
- **1 MB RAM**: Very comfortable (`LCP.PRG` is ~123 KB, screen at `$0fee00`).

## 6. 1 MB STE Improvement Suggestions
1. **Eliminate `Super()` polling overhead (`~26%` CPU + `38.6%` TOS ROM overhead)**: `$0276ae` calls GEMDOS `Super()` (`trap #1`) over 10,000 times in 200 VBLs solely to read `_vbclock` (`$462`) and `_hz_200` (`$4bc`). Replacing those calls with XBIOS `Supexec` once at startup (or reading via a VBL-installed user counter / `STOP #$2300` wait) would cut ~60%+ of total CPU + ROM cycles and eliminate unnecessary bus/interrupt jitter.
2. **STE Blitter for `$029886` & `$02905a` (`26.6%` CPU)**: `$029886` (unrolled `move.l` block copy) and `$02905a` (planar sprite/tile loop) can be offloaded to the STE Blitter (`$ff8a00`), though the game is already lightweight and single-buffered.
3. **HD / Auto-boot packaging**: Package `LCP.PRG`, `CONAN`, and `DATA/` into a clean HD-bootable folder or standalone `.vhd` / 720 KB `.st`+`.msa` with `DESKTOP.INF` auto-launching `LCP.PRG` so users don't have to manually double-click from TOS Desktop.
