# Goal!

- **Original game:** Dino Dini / Virgin Interactive (1993)
- **Slug:** `goal`
- **Status:** **abandoned** (`games/0-abandoned/goal/`; last worked state: Stage 3: Triple-Buffered STE Amiga Pitches & DMA Audio)
- **Source:** `original/Goal! (1993)(Virgin)(M6)[cr Vectronix].st` + Amiga ADFs in `alt/amiga/`

## Stage 1 (Clean GEMDOS Baseline)

- `tools/goalpatch.py` extracts the root GEMDOS files (`PROG`, `GOAL.SFX`, `*.IFF`, `*.RCL`, `*.TMS`, `TEXT.*`, `FONTS.DAT`) into `build/game/`, omits the Vectronix cracktro (`AUTO/VEX_GOAL.PRG`) and `START.PRG` banner, inlines `START.PRG`'s `$600` crack return at `PROG` `$0c9a76`, and patches `B.DAT` (`a:\prog` -> `prog`) into `GOAL.PRG` for clean HD/floppy launch.

## Stage 2 (STE DMA Audio)

- `patches/goal_loader.s` (150-byte cave stub in `GOAL.PRG` at `$01de`) detects 2 MB+ STE/Mega STE (`_MCH` + `phystop >= $200000`) and loads `patches/goal_ste.s` (`GOALSTE.BIN`, 6,130 B) at `$1c0000` (above `Goal!`'s `$166d7e` max `Malloc`), with automatic fallback to unmodified `PROG` on 1 MB ST/STE.
- `AMIGASND.SND` (116,552 B at `$1c4000`) packs the 16 Amiga `.abs` 8-bit signed PCM samples from Disk 1 ADF into the 17-entry `GOAL.SFX` sample table at 12,517 Hz mono STE DMA.
- `GOALSTE.BIN` hooks `init_sfx` (`$0cb65a`), `play_sfx_if_idle` (`$0cb696`), `play_sfx` (`$0cb69e`), `stop_sfx` (`$0cb730`), and VBL (`$70.w`) to drive STE DMA with zero Timer A (`TACR = $00`) CPU overhead.

## Stage 3 (Triple-Buffered STE Amiga Pitches & Masked Sprites — ~50 FPS)

- `tools/goalpatch.py` decodes all 8 Amiga `.pit` pitch pairs (`vnorm`, `vwet`, `vmuddy`, `vwembl`, `hnorm`, `hwet`, `hmuddy`, `hwembl`, Zoom 1 + Zoom 2) from Disk 2 ADF into `AMIGAP0..7.BIN` (`<= 96 KB` each, loaded on demand at `$1a0000`).
- `patches/goal_ste.s` drives 3 × 448-line corkscrew linear ring buffers (`$168000`, `$17aa00`, `$18d400`) with a 2-stage STE VBL pipeline (`VBASE` queued for next VSync, `HSCR`/`LINEWID` applied on the following VBL), STE Blitter tile updates, reverse-ordered Blitter save-under restore (`$1e1000..$1f2fff` with non-overlapping sprite/Radar/sparse pools), 1-column/2-column masked Blitter sprites (colors `9..15`), a dynamic resizable Radar (10 merged Blitter `HOP=0` V-lines drawn before 7 H-lines + 23 live 50 Hz player/ball dots in strict LIFO restore order), throttled sparse Bottom HUD compositing from `Physbase()`, and a 44-cycle `Iorec(1)` `Cconis` hook (`$0e1d7a`), disabling Timer B (`TBCR = $00`).
- Verified in Hatari on 2 MB STE (`TOS 1.62`, sound enabled): **50.00 FPS** (`220` flips / `220` VBLs) during active horizontal scrolling, zero trails across dynamic Radar resizes and Zoom 1/2 switches, zero Bus/Address errors, and 1 MB ST fallback verified (`TOS 1.04`, `$0cb65a = $4a6d`).

## Build & Run

```sh
python3 tools/goalpatch.py                                  # extract clean GEMDOS build into build/game/
tools/play.sh [--machine ste|st|megaste] [--ram 1024|2048]  # launch in Hatari from GEMDOS HD
```
