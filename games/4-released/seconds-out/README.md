# Seconds Out (v1.4)

**Original game:** Tynesoft (1988)  
**Status:** Done (v1.4)  
**Source:** Original 720 KB Atari ST floppy (`originals/Seconds Out (1988)(Tynesoft).st`)  
**Requirements:** 1 MB+ ST-RAM (`_phystop >= $100000`; ST, STE, Mega STE, TT, Falcon, EmuTOS, MiSTer)

## Why

- **Choppy 12.6 fps rendering:** Hard-capped at 4 VBLs/frame (`cmpi.w #$3,$716.l`) with 415k active cycles/frame spent in software-shifted 4-plane opponent sprites (36.7%), 2-plane Marco wireframe sprites (23.0%), and full-area `movem.l` ring background restores (11.8%).
- **Unfair late-fighter AI:** Later opponents (Hagman, Ronco, Malone) polled player guard height faster than human reaction (0.24–0.32 s), spammed instant blocks (62% of Ronco's script), regenerated HP 8–10× faster than Joe Weed, and threw unblockable specials.
- **Missing depth & broken modern/HD compatibility:** No stamina system, no 2-player mode, fixed-address loading collided with TOS 2.06+, self-modifying `jsr $ffffffff` at `$14EA` broke 68030 I-cache, and the original `.st` had bad-sector sprite corruption in `B2B.CSP` (Hagman) and `B1C.CSP` (Jones).

## What Was Done

- **STE Blitter + Dirty-Strip BG Restore + Uncoupled 50 Hz Engine (v1.0):**
  - Precomputes an 88 KB 1-plane inverted mask cache (`$90000–$A5FFF`) for all 8 sprite sheets at load time and accelerates background restore (per-buffer dirty horizontal strips), 4-plane opponent sprites, and 2-plane Marco sprites via **STE Blitter** (IKBD-safe 4-line HOG bursts), with a fast register-only CPU fallback on Blitter-less ST/TT.
  - Uncouples render rate to a locked **50.0 fps** with 50 Hz horizontal tweening over a fixed **16.7 Hz (3-VBL)** real-time logic tick (identical speed on 8 MHz STE and 16 MHz Mega STE).
- **50 Hz Arcade Juice (v1.4):** Rhythmic footwork stance bounce, forward punch lunge & opponent windup snap, 2–4 VBL impact hit-stop with decaying 25 Hz horizontal hit-recoil micro-shake, guard-absorption jolt, seismic ring shake on heavy blows/knockdowns, and `±3 px` Daze wobble.
- **5-Act Career Mode, *THE RING SUN* & `CAREER.DAT` Save (v1.1–v1.2):**
  - 5-act Rocky-style Career ladder (`Joe Weed → Bonecrusher Jones → [Breaking News: RING TRAGEDY] → Hammerhead Hagman → J. Ronco → Malone`) with Rematch, `W/L` record, permanent fight-driven upgrades (`BODY POWER`, `HEAD SNAP`, `MAX STAMINA`, `IRON GUARD`, `CHIN`), dynamic pre/post-fight *THE RING SUN* newspaper stories, fixed portrait palettes, and automatic `CAREER.DAT` save/resume on HD/VHD.
  - Build-time repair of original `.st` sprite corruption in `B2B.CSP` and `B1C.CSP`.
- **2-Screen Mode UX, Tactical Stamina & 2-Player Versus (v1.1–v1.3):**
  - Dedicated Mode Select (`CAREER`, `EXHIB`, `2P VS`) + Mode-Specific Options, 4 fighting styles (`BALANCED`, `SPEEDSTER`, `HEAVY HIT`, `IRON CHIN`), dual Gold/Red Stamina bars, 3-head-hit **Daze**, 3+ hit combo max-stamina attrition, rebalanced range-aware AI, KO Uppercut guard break, and symmetric **2-Player Versus** with mouse-safe `WASD + LShift` P2 default (or optional `JOY 0`).
- **Native HD, Floppy, VHD & 68030 fixes:** Fixed-address relocator (`$80000`), 68030 I-cache fix (`jsr (a0)`), auto-booting `AUTO\SECONDS.PRG` for HD/Floppy/VHD, and discreet `enhanced by dad_prg v1.4` title credit.

## How It Works

- **Relocator & static patcher (`tools/build_so.py`):** Extracts FAT12 files from the verified original `.st`, repairs `B2B.CSP`/`B1C.CSP`, assembles `patches/loader.s` and `patches/engine.s` (`vasmm68k_mot`), verifies every original byte at every hook site, and outputs `SECONDS.PRG`.
- **Memory layout:** Relocates the game binary to `$80000`, patch engine to `$88000`, and precomputed 1-plane sprite masks to `$90000–$A5FFF` (avoiding TOS 1.04/1.62/2.06/EmuTOS collisions).
- **Deeper documentation:** [`patches/PATCHES.TXT`](patches/PATCHES.TXT), [`work/notes/ai_and_frame_budget.md`](work/notes/ai_and_frame_budget.md), and `work/notes/`.

## Files Needed

Place the original Atari ST floppy image under `originals/` (git-ignored):

| File | Bytes | MD5 |
|---|---:|---|
| `originals/Seconds Out (1988)(Tynesoft).st` | 737,280 | `ea7f80595ef3f30a269cec5642d5db6a` |

## Build, Run & Package

```sh
python3 games/4-released/seconds-out/tools/build_so.py        # build HD + floppy .st
bash games/4-released/seconds-out/tools/package.sh            # HD + Floppy + standalone 8 MB .vhd
bash games/4-released/seconds-out/tools/run.sh [ste|st|megaste|tt|falcon|orig]
bash games/4-released/seconds-out/tools/run_ste.sh            # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
bash games/4-released/seconds-out/tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]
bash games/4-released/seconds-out/tools/run_floppy.sh [ste|st|megaste|tt|falcon]
```

Outputs in `dist/`: `SecondsOut_Enhanced_v1.4_HD.zip`, `SecondsOut_Enhanced_v1.4_Floppy.zip`, `SecondsOut_Enhanced_v1.4_VHD.zip`.

## Compatibility & Notes

- Tested on **ST** (TOS 1.04), **STE** (TOS 1.62, 1/4 MB), **Mega STE** (16 MHz, TOS 2.06), **EmuTOS**, **TT030 / Falcon030** (68030 I-cache fix + CPU fallback), and **MiSTer** (`C:\AUTO\SECONDS.PRG` VHD).
- STE Blitter uses short 4-line HOG bursts (~0.15 ms max) for 100% IKBD safety; YM2149/PSG registers are untouched (original XBIOS `Dosound` preserved).
