# Entombed (v2.8)

**Original game:** Nick Concannon (1991, *ST Format* Issue 30 coverdisk)  
**Status:** In progress (v2.8 feature-complete & packaged; awaiting final floppy `.msa` + `check_floppy.py` packaging pass)  
**Source:** *ST Format* Issue 30 coverdisk (`originals/stf30a.msa`, `SIDE_2/ENTOMBED/ENTOMBED.PRG`)  
**Requirements:** Atari STE or Mega STE with 1 MB RAM minimum (50 Hz PAL & 60 Hz NTSC)

## Why

- **16.67 FPS software bottleneck:** Stock *Entombed* ran at **16.67 fps (3.0 VBLs/frame)** on both STfm and STE without using any STE hardware. **74.1% of each frame (2.22 VBLs)** was spent in a single software tilemap loop (`$013504`) redrawing all 120 tiles every frame via slow `movep.l` and scanning/reverting shadows twice per frame.
- **Sluggish movement & jerky camera:** Frame-coupled physics (`±2 px/frame` = ~33.3 px/s) and a deadzone vertical camera caused stop-start jerks and direction-reversal kicks.
- **TOS 2.06 / EmuTOS / MiSTer intro crash:** Stock `O_SWAP_SCR` (`$01348A`) only saved `d0/a0`, so XBIOS `Setscreen`/`Vsync` clobbered `d1` (intro logo drop velocity) and looped the landing clink forever.

## What Was Done

- **Locked 50.00 FPS (PAL) & 60.00 FPS (NTSC, live `H` toggle) with 0 dropped frames:**
  - Zero-shift STE spiral rolling buffer (`139,104 B × 2`, covering the full `80×48` world), `vis_tiles` shadow-caster cache, STE hardware 8-way scrolling (`$FF820D`/`$FF820F`/`$FF8265`), Blitter masked 1-pixel sprites (`$FF8A3D`), and zero-glitch Timer B scanline-192 split-screen HUD (~56k cycles/VBL idle headroom even in 60 Hz Fast Mode).
- **Smooth camera & selectable world speed:** Per-VBL 1/16-pixel fixed-point vertical camera tracking, unlinked fixed-timestep world clock with selectable **Normal (16.67 Hz)** / **Fast (25.00 Hz, +50%)** mode (`[F]`), and TOS 2.06 / EmuTOS / MiSTer intro register-save fix.
- **STE 12,517 Hz DMA SFX & 4096-Color Lighting:** 17 custom-synthesized 8-bit PCM sound effects (`[S]` toggles classic YM2149) and 4096-color depth lighting with torch flicker (`[L]` toggles classic palette).
- **Jaguar Pad & 2-Button Joypad, Custom Campaigns & Speedrun Summary:** Atari Jaguar Joypad / passive DB15 2-button adapter support on STe Enhanced Port A (fixed A/Pause polarity, safe `_MCH` STE/Falcon probe, true separate Jump on B/C or Fire 2 with D-Pad Up dedicated to ladders, JagPad Pause/unpause; Port 1 1-button joystick keeps classic Up-to-Jump), smooth 12-bit STe VBL fades, fixed animated tiles (fire body, boiling water, gems, hazards), direct `CUSTOM1–4.TMB` campaign launcher (`[1]`–`[4]` on Tomb Select), speedrun tomb-clear summary (MM:SS.d, deaths, mode badge), and `enhanced by dad_prg v2.8` credit.
- **In-game mouse-driven Level Editor ("Tomb Architect", `[E]`):** 32×16 visual tile grid, 5-recent drawer, `PRI`/`ALT` morph layers, 8×4 world map with room copy/paste, 4×4 visual object/patrol/container editor, zero-scripting switch wires (`TRIG`), timed morphs (`TIME`), `[Z]` undo/redo, `[GOD MODE]`, fast tomb compiler (~50× faster) with live progress bar, instant `[TESTR]`/`[PLAY]`, and GEMDOS `CUSTOM1–4.TMB` save/load.

## How It Works

- **Static PRG rebuild (`tools/build_entombed.py`):** `tools/unpack_entombed.py` unpacks the self-extracting original `ENTOMBED.PRG` (51,568 B → 119,878 B TEXT + 214,102 B BSS). `build_entombed.py` synthesizes `work/sfx_bank.bin` (`tools/build_sfx.py`), assembles `patches/entombed_patch.s` + `patches/editor.s` (`vasmm68k_mot`), appends them into a 104 KB (`$1A000`) slot at `PATCH_OFF=$1D448`, shifts BSS, patches `jsr`/`jmp` hooks, and re-encodes the GEMDOS relocation table into `work/disk_overlay/ENTOMBED.PRG`.
- **Deeper documentation:** [`patches/PATCHES.TXT`](patches/PATCHES.TXT) and [`work/notes/RESEARCH.md`](work/notes/RESEARCH.md).

## Files Needed

Place the *ST Format* Issue 30 coverdisk image under `originals/` (git-ignored):

| Path | Bytes | MD5 |
|---|---:|---|
| `originals/stf30a.msa` | 791,617 | `f0111a23bda0776a8d076c1b828e341e` |
| `stf30a.msa` : `SIDE_2/ENTOMBED/ENTOMBED.PRG` | 51,568 | `c1435c2b2d1d1d4c4231c33a66b005a8` |
| `stf30a.msa` : `SIDE_2/ENTOMBED/ENTOMBED.DOC` | 4,270 | `f75dce7fdb6209c0604f44b19f414172` |

## Build, Run & Package

```sh
python3 games/3-done/entombed/tools/build_entombed.py
python3 games/3-done/entombed/tools/bench.py --tag test --title --move
games/3-done/entombed/tools/run.sh [ste|st|megaste|tt|falcon|orig]
games/3-done/entombed/tools/run_ste.sh        # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
games/3-done/entombed/tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]
games/3-done/entombed/tools/run_floppy.sh [ste|st|megaste|tt|falcon]
games/3-done/entombed/tools/package.sh        # HD, Floppy, and standalone 8 MB .vhd
```

Outputs in `dist/`: `Entombed_Enhanced_v2.8_HD.zip`, `Entombed_Enhanced_v2.8_Floppy.zip`, `Entombed_Enhanced_v2.8_VHD.zip`.

## Compatibility & Notes

| Mode (1 MB 8 MHz STE, TOS 1.62) | Original | STe Enhanced | World Tick Rate |
|---|---:|---:|---:|
| **50 Hz PAL (Normal / Fast `F`)** | 16.67 FPS (3.0 VBL/f) | **50.00 FPS (1.0 VBL/f)** | **16.67 Hz / 25.00 Hz (+50%)** |
| **60 Hz NTSC (`H`, Normal / Fast `F`)** | — | **60.00 FPS (1.0 VBL/f)** | **16.67 Hz / 25.00 Hz (+50%)** |

Verified on 1 MB STE (TOS 1.62), Mega STE (TOS 2.06), EmuTOS, and MiSTerFPGA.
