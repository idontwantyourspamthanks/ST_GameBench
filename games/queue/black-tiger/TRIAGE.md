# Black Tiger — Triage Report

## Header & Metadata
- **Title**: Black Tiger
- **Slug**: `black-tiger`
- **Loader**: Plain files / cracked PRG (Klaz `.KLP` release: `originals/BLACKTIG/BLACKTIG.PRG` + `BLACKTIG.KLP`)
- **1 MB STE (TOS 1.62) Boot Status**: **FAIL — crashes with 3 bombs (Address Error) on TOS 1.62** (tested at 1 MB, 2 MB, and 4 MB STE TOS 1.62, both via GEMDOS HD and from a `.st` floppy).
  - **TOS 2.06 Status**: **PASS on 1 MB STE (TOS 2.06)** — boots cleanly to Klaz intro, title screen, and live gameplay.
- **Tested Scene**: Live Level 1 side-scrolling action gameplay (`TIME 2:59`, `LIVES 5`) on **1 MB 8 MHz STE (TOS 2.06)** while holding `Right` to move/scroll.

## Boot & Navigation Recipe
```bash
# Note: requires TOS 2.06 on 1 MB STE (crashes with 3 bombs on TOS 1.62)
# 1. Boot C:\BLACKTIG.PRG, wait:6 -> Klaz intro screen ("Hit SPACE to launch the game")
# 2. hold:space:0.25, wait:8 -> Black Tiger title screen
# 3. hold:Control_R:0.3, wait:3, hold:Control_R:0.3, wait:4 -> Live Level 1 gameplay
```

## VBL Budget & Frame Timing (1 MB 8 MHz STE, TOS 2.06)
- **Buffering Mode**: Single-buffered (`$ff8201/$ff8203` flips = `0`, `screen_base = $070000`).
- **Presented FPS & VBLs/frame**: N/A via `$ff8201/$ff8203` (`0` hardware page flips in 200 VBLs).
- **Total Cycles (200 VBLs)**: `17,893,868` (`111.66` effective VBLs at 160,256 cycles/VBL)
- **Idle / VBL-Wait Spin**: `0.0%` reported by parser (`$00b87e–$00b8c4` at `30.02%` contains a `tst.w $ca7c.l; bpl.b $b87e` VBL/flag-wait loop paired with `mulu.w $caa4.l,d0` in the same 22-instruction block).
- **Busy Cycles / Busy VBLs**: `17,893,868` cycles total (`111.66` busy VBLs across the 200-VBL window)
- **Active Interrupts & Hardware State**:
  - HBL (`$68`): `$082e7a` (Klaz loader)
  - VBL (`$70`): `$082e80` (Klaz loader)
  - Timer C (`$114`): `$082f00` (Klaz loader)
  - IKBD (`$118`): `$082f0c` (Klaz loader)
  - Timer B (`$120`): `$082e70` (Klaz loader)
  - Timer A (`$134`): `$010e16` (game YM/SFX timer)
  - Sync / Res: `$ff820a = $fc` (60 Hz), `$ff8260 = $00` (ST Low)
  - STE Hardware: Blitter `$ff8a3c = $00` (unused), HScroll `$ff8265 = $00` (unused), Linewidth `$ff820f = $00` (unused), DMA Audio `$ff8901 = $00` (unused)

## Top CPU Hotspots

| PC Range | % Total | Cycles (200 VBLs) | Cycles/VBL | Sample Instructions & Likely Role |
|---|---:|---:|---:|---|
| `$00b87e–$00b8c4` | 30.02% | 5,372,520 | 48,116 | `tst.w $ca7c.l; bpl.b $b87e`, `mulu.w $caa4.l,d0` — VBL/flag wait + tile row multiply |
| `$00bc60–$00be6c` | 29.55% | 5,287,276 | 47,352 | `move.b (a1)+,$4f9(a0)` — Unrolled byte-wise tile/playfield copy to screen RAM |
| `$00b024–$00b1a2` | 7.45% | 1,333,420 | 11,942 | `movem.l (a1)+,d3-d6`, `adda.l #$a0,a5` — 4-plane software sprite/tile render |
| `$00b6e2–$00b82a` | 6.01% | 1,076,172 | 9,638 | `or.b d0,(a2,d4.w)`, `and.b d0,$6(a1,d4.w)` — Byte-wise masked sprite/tile draw |
| `$00aeb2–$00afd0` | 4.64% | 830,112 | 7,434 | `movem.w (a1)+,d3-d6`, `ror.l d0,d2..d5` — Software bitplane-shifted sprite blitter |
| `$00f7aa–$00f82a` | 3.23% | 578,608 | 5,182 | `move.b (a2,d0.w),(a0)+` — Byte-wise HUD/font/tile copy |
| `$00ba7a–$00bc1e` | 2.51% | 448,536 | 4,017 | `lsl.l #$7,d0`, `jsr $bc60.l` — Tilemap column/row draw dispatcher |
| `$00b4ce–$00b608` | 2.21% | 395,332 | 3,541 | `movem.w (a1)+,d1-d4`, `or.w`/`and.b` — Masked sprite/tile draw |
| `$00c082–$00c282` | 2.14% | 382,648 | 3,427 | `clr.w (a0)`, `dbra d2,$c236` — Playfield/sprite erase clear loop |
| `$00e8f0–$00e97e` | 1.88% | 336,360 | 3,012 | `tst.b $9(a3)`, `clr.w $1f600.l` — Entity/object update loop |

## Hardware & Compatibility Notes (`hwscan.py`)
- **Scan summary**: `hwscan` over `$ac00–$84000` (`40,388 / 496,640` bytes = 8% code coverage) reported **35 lines (9 crit, 26 warn)**:
  - `YM_MIRROR` (**1 crit**, `$010e4a`): `movep.l d0, $0(a1)` (`a1=$ff8800`) inside Timer A sound routine — causes a bus error on Falcon.
  - `MFP2_TT` (8 crit, first `$0838cc`): TT-only second MFP save/restore in Klaz loader (runtime-guarded).
  - `DMA_MODE` / `DMA_DATA` (2 warn, `$082ee2/$082ee8`), `MFP_IRQ` (9 warn), `MFP_TIMER` (12 warn), `VECTOR $8c` (1 warn, `$00ac24`), `VIDEO_BASE_LO` (2 warn, `$082638/$083530`).
- **TOS 1.62 incompatibility**: Crashes with 3 bombs (Address Error) on TOS 1.62 regardless of RAM size (1 MB, 2 MB, 4 MB) or floppy vs GEMDOS HD; boots cleanly on TOS 2.06.
- **1 MB RAM**: Fits in 1 MB on TOS 2.06 (`$ac00–$84000`, `screen_base = $070000`).

## 1 MB STE Improvement Suggestions
1. **Fix TOS 1.62 Compatibility in Klaz Loader (`BLACKTIG.PRG`)**:
   - Identify why `BLACKTIG.PRG` triggers an Address Error (3 bombs) on TOS 1.62 so the game runs on stock 1 MB STE TOS 1.62 without requiring TOS 2.06.
2. **Replace Byte-Wise Playfield Copy (`$00bc60`, 29.55%) with STE Hardware Scroll (`$ff8265` + `$ff820f`) + Blitter**:
   - `$00bc60–$00be6c` (`29.55%`) copies the playfield byte-by-byte (`move.b (a1)+,$4f9(a0)`). Using STE hardware fine scrolling (`$ff8265`) and modulo (`$ff820f`) eliminates full-screen software tile redraws, while STE Blitter handles newly exposed edge tiles and sprite blits (`$00b024`, `$00b6e2`, `$00aeb2` = `18.10%`).
   - *Expected impact*: Eliminates the ~48% software tile/sprite copy overhead, enabling smooth 50/60 Hz scrolling on 1 MB 8 MHz STE.
3. **Patch Falcon YM Mirror (`$010e4a`)**:
   - Replace `movep.l d0, $0(a1)` at `$010e4a` (Timer A handler) with byte writes to `$ff8800`/`$ff8802` for Falcon compatibility.
4. **Add Double-Buffering**:
   - Currently single-buffered at `$070000`; flipping `$ff8201/$ff8203` across two buffers removes sprite flicker/tearing.
