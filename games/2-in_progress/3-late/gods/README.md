# Gods (In Progress)

**Original game:** The Bitmap Brothers / Renegade (1991)  
**Status:** In progress — late (`games/2-in_progress/3-late/gods/`; working dev build; STE Tier 2 engine, Copylock fixes, and Amiga DMA audio implemented; release packaging & title credit pending)  
**Source:** PP's January 2011 Gamex HD conversion (`originals/GODS/`) + Amiga Disk 1 (`alt/amiga/`) for Nation 12 title theme & SFX  
**Requirements:** 1 MB Atari STE / 2 MB+ Mega STE (plain 1 MB ST auto-falls back to stock renderer + YM audio while keeping Copylock & camera fixes)

## Why

- **16.67 FPS software bottleneck:** Stock ST *Gods* is hard-capped at **16.67 fps (3 VBLs/frame)** (`$35a.w = 2`) with zero STE hardware usage — 54.5% of frame time (264k cycles) is full-screen software tilemap redraw and 19.5% (95k cycles) is software masked sprite blitting.
- **Unpatched Rob Northen Copylock traps in PP's conversion:** PP's Gamex repack left **4 live Copylock traps (`$873b4953`)** in RAM (`$00FEC8`, `$00D864`, `$010FFE`, `$00B4EE`), which silently force all monsters into max-speed pure-chase AI, nerf Level 4/NG+ weapon damage to 1, break Power Potions, and give the Guardian boss ~121 million HP instead of 1,500 HP.
- **Audio & camera limits:** Stock ST has YM2149 audio only (missing the Amiga's Nation 12 *"Into The Wonderful"* sampled title theme and PCM SFX) and a wide 80 px horizontal camera deadzone.

## What Was Done

- **All 4 Rob Northen Copylock traps neutralized** across all machines (ST and STE).
- **STE Tier 2 hardware scrolling engine (`patches/ste_scroll.s`):** Double-buffered `352×224` ring buffers in free 1 MB RAM (`$086000` / `$08FA00`), 143-tile Blitter diff renderer (`$018036`), LIFO dirty-rect background save/restore, Timer B split-screen bottom ticker, and **25 fps (2 VBLs)** smooth scrolling with an unlinked **16.67 Hz** world tick (`$0030F0`).
- **STE Blitter sprite engine (`patches/ste_sprites.s`):** Accelerates 32 px masked (`$176D0`), 16 px masked (`$17B7A`), and 32 px opaque (`$19634`) sprites with a lazy 1-plane inverted mask cache (`$0A1400–$0A5FFF`) and Phase-2 sprite call recorder/replayer.
- **Amiga STE DMA audio (`patches/ste_audio.s`, `tools/build_music.py`, `tools/build_sfx.py`):**
  - Nation 12 *"Into The Wonderful"* title/intro DMA loop (`GODSMUSL.BIN` at 6,258 Hz mono on 1 MB, freed when gameplay begins; 12,517 Hz `GODSMUSH.BIN` supported in code).
  - 55-entry Amiga DMA SFX bank (`GODSSFXL.BIN`, 6,258 Hz mono) with YM2149 fallback for unmapped IDs and plain ST, bus-error-safe STE detection, and LMC1992 Microwire mixer control.
- **Camera & machine polish:** Tighter horizontal/vertical camera deadzone (all machines), Mega STE 8 KB cache flush (`$FFFF8E21`), and 50 Hz PAL lock.
- **Remaining:** Title-screen `enhanced by dad_prg` credit, release packaging (`package.sh` for HD/Floppy/VHD), and multi-level / real-hardware verification.

## How It Works

- **Two-stage Gamex injection (`tools/godspatch.py`, `patches/stage2.s`):** LZ-unpacks `START.TOS`, injects a GEMDOS loader stub into dead zero space (`+$804C`) that loads `GODSPAT.BIN` (`$084000`), `GODSSFXL.BIN` (`$0A6000`), and `GODSMUSL.BIN` (`$086000`), and hooks `+$0748` to run Stage 2 right after *Gods* unpacks into `$1000–$21000`. Stage 2 verifies original bytes before patching, probes STE hardware via bus-error trap, and enables STE hooks only on STE/Mega STE.
- **ACSI HD image:** Because Gamex requires a real ACSI hard disk, `tools/gods.py` builds a 16 MB HDDRIVER FAT16 ACSI image (`build/play-patched.img`).
- **Deeper documentation:** [`FRAME_BUDGET_STE_1MB.md`](FRAME_BUDGET_STE_1MB.md) and [`ADAPTIVE_AI_ANALYSIS.md`](ADAPTIVE_AI_ANALYSIS.md).

## Files Needed

**PP's Gamex HD conversion (`originals/GODS/`, git-ignored):**

| Path | Bytes | MD5 |
|---|---:|---|
| `originals/GODS/D15R_F5.FIC` | 47,245 | `7463c8e9e459d46165c9e26bb40ff9a6` |
| `originals/GODS/D15R_H5.FIC` | 46,825 | `a8c3c2ba18eb9e54d9423b4b8beb5fbc` |
| `originals/GODS/GO1` | 819,200 | `ab144de26fee1d8fe873184bec9c5ea7` |
| `originals/GODS/GO2` | 819,200 | `33900ca231f7abfe3e54ae774cf9c094` |
| `originals/GODS/GODS.PCH` | 102,470 | `77b9c64b0bfb7e147e1c7c04b4239d72` |
| `originals/GODS/GXUT259.PRG` | 13,093 | `6899f0cf140eea65ea3c06aebff4d022` |
| `originals/GODS/README.TXT` | 400 | `50158ec9adaed2b83f4c29ee3b1ed908` |
| `originals/GODS/START.TOS` | 8,334 | `bb936852df2ab7b307d3d3a1090a1701` |

**Alt Amiga Disk 1 (for title music & SFX):**
- `alt/amiga/Gods v1.00 (1991-03-28)(Renegade)(Disk 1 of 2)[cr CSL].adf` — MD5 `b47b9afbda0454b4c8a0aa42ad12695f`

## Build, Run & Package

```sh
python3 games/2-in_progress/3-late/gods/tools/godspatch.py              # builds build/game/ + audio banks
games/2-in_progress/3-late/gods/tools/run.sh [ste|st|megaste|tt|falcon|orig]
games/2-in_progress/3-late/gods/tools/run_ste.sh                        # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
games/2-in_progress/3-late/gods/tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]
```

Release packaging (`package.sh` / `.vhd`) is not yet wired up.

## Compatibility & Notes

- Targets **1 MB STE** (8 MHz, TOS 1.62), **2 MB+ Mega STE** (TOS 2.06), and **1 MB plain ST** (TOS 1.04 fallback). Avoids `$100000+` on 2 MB+ machines because PP Gamex uses upper RAM for disk caching.
