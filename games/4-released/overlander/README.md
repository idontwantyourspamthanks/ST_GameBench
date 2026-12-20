# Overlander (v1.0.1)

**Original game:** Darren Pegg, Gary Tonge, Peter Tattersal, Jas. C. Brooke / Elite Systems International Ltd. (1988; Amiga audio by Mark Cooksey)  
**Status:** v1.0.1 packaged & verified across all 5 machines (HD, `.st`/`.msa` floppy, and standalone `.vhd`)  
**Source:** Original Elite STX floppy (`originals/overlander_elite.zip`) + Amiga ADF (`alt/amiga/`) for Mark Cooksey's music & SFX  
**Requirements:** 1 MB RAM minimum (ST, STE, Mega STE, TT, Falcon; ~558 KB footprint)

## Why

- **Broken on STE, TT & Falcon:** Original STX failed to boot on TT (TOS 3.06) and Falcon (TOS 4.04) due to copy protection, a 24-bit exception-vector hack, and 68030 I-cache-unsafe self-modifying code. On **STE (TOS 1.62+)** it crashed ~3 seconds into driving with an Address Error because 231 hardcoded low-RAM BSS addresses (`$000800–$008440`) collided with TOS.
- **Slow on 8 MHz & too fast on 16–32 MHz:** Ran at **15.8–19.0 fps** on 8 MHz ST/STE (61.8% CPU in software blitting: road spans 31.4%, sprites 15.3%, mountains 7.6%, sky 7.5%), while a 1-VBL cap made Mega STE/TT/Falcon run **1.84×–2.6× too fast**.
- **YM-only audio on ST:** Lacked Mark Cooksey's 4-channel Amiga music and sampled SFX.

## What Was Done

- **Clean unpacked/decrypted `OVERLAND.PRG`:** Extracted from `overlander.stx` (`AUTO/RUN.PRO`, checksum-verified `0xa08be7cd`) with `a:\` paths stripped for instant HD and floppy loading.
- **Full 5-machine compatibility (ST, STE, Mega STE, TT, Falcon):** Relocated all 231 hardcoded low-RAM refs, 13 `TEXT_END` scratch refs, `G.TOS` buffer, and triple screen buffers into clean GEMDOS BSS; removed the 24-bit vector hack; replaced all 4 self-modifying code sites; added TT ST-Low video mode switch and IKBD mouse disable.
- **STE Blitter acceleration (with CPU fallback on ST & TT):** Accelerates sky clear (1-line HOG chunks for zero Timer B jitter), parallax mountain horizon strip, road spans, and aligned/scaled masked sprites.
- **Fixed 25.0 fps (2-VBL) frame pacing:** Eliminates speedups on 16 MHz Mega STE, 32 MHz TT, and 16 MHz Falcon (30.0 fps at 60 Hz).
- **Full Amiga 4-channel stereo STE DMA audio (12,517 Hz):** Atomic cursor-tracked 2,000-byte circular ring buffer (`AM_MUS.BIN` + `AM_SFX.BIN`, glitch-free at 50/60/71 Hz) playing Mark Cooksey's 5 tunes and sampled SFX, with automatic fallback to Jas. C. Brooke's YM2149 sound on plain ST.
- **In-progress v1.1 additions (`patches/overlander_patch.s`):** STE 12-bit sky sunset gradients, STE Jaguar Pad support, and road-edge/track-editor groundwork (`work/notes/track_editor_notes.md`).
- **Remaining:** Finalize v1.1 packaging, add `.msa` + `WRITING_DISKS.TXT` + `check_floppy.py` to floppy zip, and register standalone `.vhd` in `tools/make_game_vhds.py`.

## How It Works

- **Static relocatable PRG rebuild (`tools/build_overlander.py`):** Extracts `AUTO/RUN.PRG`, `AUTO/RUN.PRO`, `LOADSCR.IMG`, and `G.TOS` from `overlander_elite.zip`, decrypts `RUN.PRO` into a relocatable 77,376 B PRG, extracts Amiga `AM_MUS.BIN`/`AM_SFX.BIN`, assembles `patches/overlander_patch.s` (`vasmm68k_mot`), appends it at `TEXT_END (+0x12E40)`, relocates all low-RAM/BSS/hook sites, and emits `work/disk_overlay/OVERLAND.PRG`.
- **Deeper documentation:** [`work/notes/baseline.md`](work/notes/baseline.md) and [`work/notes/track_editor_notes.md`](work/notes/track_editor_notes.md).

## Files Needed

**Original ST release (`originals/`, git-ignored):**

| File | Bytes | MD5 |
|---|---:|---|
| `originals/overlander_elite.zip` | 222,277 | `ab0f41d8383fa99fd8ffe12f98668566` |
| `overlander.stx` (inside zip) | 895,452 | `27d2bff5d4644aaa104fd85505ab734b` |

**Alt Amiga ADF (for Mark Cooksey's music & SFX):**
- `alt/amiga/Overlander v1.0 (1989-11-27)(Elite)[cr ACU][t +1 ACU].adf` (901,120 B, MD5 `f8bc37e81d95ae828ce91fc07d895717`)

## Build, Run & Package

```sh
python3 games/4-released/overlander/tools/build_overlander.py
python3 games/4-released/overlander/tools/package_overlander.py --version v1.0.1
games/4-released/overlander/tools/run.sh [ste|st|megaste|tt|falcon|orig]
games/4-released/overlander/tools/run_ste.sh      # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
games/4-released/overlander/tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]
games/4-released/overlander/tools/run_floppy.sh [ste|st|megaste|tt|falcon]
games/4-released/overlander/tools/play.sh          # patched release, STE
games/4-released/overlander/tools/play.sh --original  # unpatched original STX, plain ST
```

Current outputs in `dist/`: `Overlander_hd_v1.0.1.zip`, `Overlander_floppy_v1.0.1.zip`, `Overlander_vhd_v1.0.1.zip`.

## Compatibility & Notes

- Verified across **all 5 Atari machines**: **1 MB ST** (TOS 1.04), **1 MB STE** (TOS 1.62), **2 MB Mega STE** (16 MHz, TOS 2.06), **4 MB TT** (32 MHz, TOS 3.06), and **4 MB Falcon** (16 MHz, TOS 4.04).
