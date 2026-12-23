# Toyota Celica GT Rally Enhanced v1.0

`enhanced by dad_prg v1.0`

Clean GEMDOS Hard-Disk, standalone 8 MB ACSI `.vhd`, and standard 720 KB (`80×2×9`) floppy edition of Gremlin's 1990 **Toyota Celica GT Rally**.

> **Status:** `games/2-in_progress/toyota-celica-gt-rally/` — verified **7/7** across ST, STE, Mega STE, TT 030, and Falcon 030 (RGB & VGA). Kept in `2-in_progress/` until Ryan approves promotion.

## What's Enhanced (ST Assets Only)

- **Clean GEMDOS port (`RUNME.TOS` + `FILES\`):** Extracts all 18 files from the Empire release using the disk's 5-track sector skew and track-chain FAT, strips the Empire cracktro, all raw FDC (`$8604/$8606`) copy-protection seeks, and the manual road-sign password prompt. Boots straight to the game with zero disk swaps.
- **Whole-game RAM cache on 1 MB+:** All 17 compressed assets (492 KB) preload once at boot into `$100000+` on 2 MB+ systems or `$082000..$0fa288` on stock 1 MB ST/STE (moving the display base to `$070600` to free TOS's `$0f8000` screen).
- **STE Blitter span acceleration (`$0065e2`):** Non-HOG (`$80`, IKBD-safe) Blitter for opaque 4bpp horizontal spans with early X/Y reject, rally's `$0037a0` `y*160` table, 129-byte `rmask+1` LUT, and direct `ENDMASK`/`YINC` tables. Automatic 68000 fallback on plain ST & TT 030. *(68000 `movem.l` measured faster than non-HOG Blitter wait for `$006ef0` viewport fill and `$006ebc` gear copy, so those remain CPU-driven.)*
- **12,517 Hz mono STE/TT/Falcon DMA hardware audio (`$ff8901`):** 512-byte double-buffered ring buffer (`$081800..$0819ff`) replacing Timer A YM2149 synthesis (`7.90% → 2.65%` CPU with 4×-unrolled `eor.l #$80808080` engine fill), plus clip-free averaged co-driver speech & skid/gravel SFX. Automatic YM2149 Timer A fallback on plain ST.
- **4 KB 3D projection reciprocal-Z LUT (`$0ff000`):** Replaces the three identical `divs.w` projection pairs (`$0dc88`, `$0de1a`, `$0ba6c`), cutting projection math from `5.71% → 3.79%` CPU.
- **68010+ / 68030 / TT / Falcon compatibility:**
  - `trap #7` (`$00009c`) emulation for all 5 legacy 68000 `move.w sr,-(sp) ... rte` sites (gated on `_longframe $059e != 0`).
  - Cache-safe, **non-self-modifying** replacements for both SMC routines in `RALLY`: the vertical line drawer at `$005294` (which previously patched `4afc ILLEGAL` at `$5346..$534c`) and the `trap #0` glyph plotter at `$0017e6/$0018f2`.
  - Cookie-free 68020–060 I+D `cflush`.
  - Falcon 030 VIDEL ST-Low auto-switch (preserving PAL/NTSC & RGB/VGA), DMA crossbar init (`$ff8930/$ff8937`), NOP of `clr.b $8260.w`, and `trap #6` splitting `MUSIC`'s `$254fa: movep.l d6,0(a1)` into two YM2149-safe `movep.w` writes (fixes real Falcon `$ffff8804` Bus Error).
- **Discreet credit:** `enhanced by dad_prg v1.0` rendered cleanly inside the dark-blue band below the Celica bumper on the `What now ?` menu (and replaces the Empire banner text at `rally+0x778b`).

## Measured Performance (1 MB STE, 8 MHz, TOS 1.62)

Measured with the repeatable England Practice Stage benchmark ([bench_england.py](tools/bench_england.py)):

| Build | Stage Start | Active Driving (1st gear) | Notes |
| --- | --- | --- | --- |
| `base` (68000 + YM2149 Timer A) | 5.00 FPS (10.0 VBL/f, 0.0% idle) | 5.00 FPS (10.0 VBL/f, 8.1% idle) | Original Timer A audio `7.90%` |
| `blt1` (naive Blitter) | 4.00 FPS | 3.75 FPS | 16-iter `rmask` bit-loop (`0.021/255` diff) |
| `blt2` (Blitter v2) | 4.50 FPS | 4.50 FPS | Early clip, `$0037a0` table, `movem.l` fill |
| `dma1` (Blitter v2 + DMA) | 4.75 FPS | 5.00 FPS | Timer A `7.90% → 0.00%` |
| `dma2_blt3` (Blitter v3 + unrolled DMA) | 5.00 FPS | 5.50 FPS (9.09 VBL/f) | 129 B `rmask` LUT, `eor.l` DMA `2.65%` |
| **`v1.0`** (+ 4 KB reciprocal-Z LUT) | **5.00 FPS** (10.0 VBL/f, 5.2% idle) | **5.50 FPS** (9.09 VBL/f, 2.6% idle) | **`+10%` real driving FPS** |

## Hardware Matrix

| Target | Machine / TOS / RAM | Monitor | Blitter | Audio | Result |
| --- | --- | --- | --- | --- | --- |
| `ste_1m` | STE, TOS 1.62, 1 MB | RGB 50 Hz | On (`$80`) | 12.5 kHz DMA | PASS |
| `ste_4m` | STE, TOS 1.62, 4 MB | RGB 50 Hz | On (`$80`) | 12.5 kHz DMA | PASS |
| `st_1m` | ST, TOS 1.04, 1 MB | RGB 50 Hz | 68000 fallback | YM2149 Timer A | PASS |
| `megaste_4m` | Mega STE, TOS 2.06, 4 MB | RGB | On (`$80`) | 12.5 kHz DMA | PASS |
| `tt_4m` | TT 030, TOS 3.06, 4 MB | VGA 60 Hz | 68000 fallback | 12.5 kHz DMA | PASS* |
| `falcon_rgb` | Falcon 030, TOS 4.02, 14 MB | RGB 50 Hz | On (`$80`) | DMA + crossbar | PASS* |
| `falcon_vga` | Falcon 030, TOS 4.02, 14 MB | VGA 50 Hz | On (`$80`) | DMA + crossbar | PASS* |

*\*Note on Hatari TT 030 / Falcon 030 display:* Timer B (`$0065ac`) fires cleanly at exact scanlines (verified `HBL=79` on Falcon RGB) writing the sky-to-grass ramp to `$ff825e.w`. Hatari's VIDEL and TT Shifter renderers sample the ST palette once per frame instead of per scanline, so the sky/ground render uniform cyan (`$0047`) in Hatari. On real Falcon/TT hardware with ACSI/IDE/CF, note Falcon has no ACSI port (copy `CELICA\` from the HD zip to IDE/SCSI/CF).

## Controls

- **Joystick** (Hatari `--joy1 keys`: Arrow keys + Right Ctrl for throttle/fire)
- **Up / Down:** Shift gears (manual gearbox)
- **Space:** Exit control preferences screen
- **HELP:** Return to setup screen during driving
- **Saves:** In-session high scores/championships (`RECORDS`, `TOYOTA`) are stored in the RAM cache.

## Building, Benchmarking & Packaging

```bash
python3 tools/celicapatch.py          # Build build/game/RUNME.TOS + FILES/
python3 tools/bench_england.py        # Repeatable England Practice Stage FPS benchmark
./tools/package.sh                    # Build HD zip + 8 MB VHD zip + 720 KB .st/.msa zip + check_floppy.py
```

## Hatari Launchers (`tools/run*.sh`)

- `./tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]` (default: `ste`)
- Thin wrappers: `./tools/run_ste.sh`, `./tools/run_st.sh`, `./tools/run_megaste.sh`, `./tools/run_tt.sh`, `./tools/run_falcon.sh`, `./tools/run_orig.sh`
- Standalone media launchers: `./tools/run_vhd.sh` (boots latest `dist/*_VHD*.zip` via `--gemdos-drive skip --acsi 0=<vhd>`) and `./tools/run_floppy.sh` (boots latest `dist/*_Floppy*.zip` via `--gemdos-drive skip --disk-a <st> --fastfdc yes`)
