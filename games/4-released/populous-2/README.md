# Populous II: Trials of the Olympian Gods (v1.1)

**Original game:** Bullfrog Productions / Electronic Arts (1991)  
**Status:** Done (v1.1)  
**Source:** PP's HAGA conversion (`originals/POPUL2/`) for HD & 2 MB floppy; 1991 ICS 512 KB crack (`alt/ST/`) for the 512 KB Low-RAM floppy build  
**Requirements:** 2 MB RAM for HD / standard floppy; **512 KB RAM** for Low-RAM floppy build

## Why

- **Clock-coupled simulation:** Ran 1 turn per frame (~6.0–8.9 turns/s on 8 MHz STE, 2× at 16 MHz, faster on TT/Falcon).
- **60 Hz / NTSC completely broken:** Refused 60 Hz with `"SORRY PAL MACHINES ONLY"` (`$1836`), and bypassing it triggered a second trap (`$1A6E`) that zero-filled RAM from address 0 when the pointer went below `y=184`.
- **Broken in-game SAVE/LOAD in PP's HAGA build:** PP stubbed the disk layer at `$36EFC`, causing a bus-error crash on SAVE/LOAD.
- **High RAM floor & platform bugs:** PP's build required 2 MB RAM (excluding 512 KB / 1 MB users); Zeus statue manual prompt still appeared; TT/Falcon lost the mouse pointer; Falcon risked YM mirror bus errors (`$2AA74`); IKBD mouse packet corruption crashed; TOS 2.06 floppy boot failed due to HAGA's stale drive-head track snapshot.

## What Was Done

- **Fixed 6.25 turns/s world clock (`pop2_tick*`):** Simulation locked to **6.25 turns/s** at both 50 Hz and 60 Hz across all machines, with an 8-entry command queue so pointer/UI stay responsive.
- **Full 60 Hz / NTSC support (`pop2_ntsc`, `pop2_ntsc2`):** Removes both PAL-only traps; 60 Hz runs identically to 50 Hz.
- **Pixel-identical speed-ups & STE DMA audio:**
  - **v1.0:** STE Blitter sprites with empty-row trimming (`pop2_spr*`; pre-shifted cache on 1 MB+ plain ST), dirty-check pointer (`pop2_ptr_*`), IKBD mouse clamp (`pop2_clamp`).
  - **v1.1:** Unrolled 32 KB background copy (`pop2_bgcopy`), shift-replaced land-score divide (`pop2_land_div`), **triple buffering** on 2 MB+ (3rd screen at `$90000`), STE DMA SFX on STE/Mega STE/TT/Falcon (`pop2_snd`, plain ST keeps YM), and `F7` High/Low detail toggle (`pop2_detail`).
- **Working in-game SAVE/LOAD on PP builds (`pop2_save*`):** Routes `NAME.GAM` (56,690 B) read/write/dir through GEMDOS inside HAGA's TOS swap (`FILES\` on HD, separate `Populous2_save.st` on 2 MB floppy).
- **512 KB Low-RAM Floppy build (`--base ics`):** Dual-layout payload (full `$80000` on ≥1 MB, compact `$7B400–$7FFF7` on 512 KB) on the 1991 ICS disk (cracktro removed), keeping original 3-slot on-disk saving.
- **QoL & platform fixes:** Top black-sky hover tooltips (`pop2_tooltip`), Zeus manual question removed (`pop2_noquest`), TT/Falcon pointer fix (`pop2_tt_ptr`), Falcon YM mirror fix (`pop2_fal_ym`), TOS 2.06 floppy head-track alignment (`pop2_floppy_head`), and discreet `v1.1 enhanced by dad_prg` credit.

## How It Works

- **PP delivery (HD & 2 MB Floppy):** Patched `RUNME.TOS` stages a 32 KB payload to `$80000–$87FFF` (external data `$88000–$8FFFF`, triple buffer `$90000`) before `P2M.FIC` unpacks to `$1770–$7B380`, then hooks PP's `jmp $1770` into `core.s` to verify every site before applying all-or-nothing (`P2PO`/`P2PF` at `$7FFF8`).
- **ICS Low-RAM delivery (`--base ics`):** Removes `AUTO\ICS.PRG` and prepends a loader carrying both `full` and `lowram` payloads to `POP2.TOS`, inspecting `_phystop` (`$42E`) at boot to pick the right layout.
- **Deeper documentation:** [`PLAN.md`](PLAN.md), [`patches/README.md`](patches/README.md), [`patches/PATCHES.TXT`](patches/PATCHES.TXT), [`patches/FLOPPY.TXT`](patches/FLOPPY.TXT), [`patches/FLOPPY_LOWRAM.TXT`](patches/FLOPPY_LOWRAM.TXT), [`patches/WRITING_DISKS.TXT`](patches/WRITING_DISKS.TXT), and `work/notes/`.

## Files Needed

**Primary (`originals/POPUL2/`, PP's HAGA conversion, git-ignored):**

| Path | Bytes | MD5 |
|---|---:|---|
| `POPUL2/FILES/P2CR.TOS` | 23,924 | `366adb777d44dc2734646f785c3607fa` |
| `POPUL2/FILES/P2D` | 418,679 | `15cd34849da86024f04ebdf6c73378df` |
| `POPUL2/FILES/P2M.FIC` | 104,830 | `8c72ee6389c6c15322358fe453526f17` |
| `POPUL2/FP2273.HST` | 69,888 | `3402a68bc28200a7858c7736d879e601` |
| `POPUL2/HAGA` | 13,448 | `b34607ed9baecc5982a5a01ecaf5a3dd` |
| `POPUL2/LOG.TXT` | 730 | `f73c4de7347a171ef371348528be45fd` |
| `POPUL2/LP2273.HST` | 69,888 | `0333d76ffbbd209fa927d7817ba17b230` |
| `POPUL2/MANUAL.TXT` | 7,333 | `46aa758d2d11ee2a9f26f4a58bc1e05a` |
| `POPUL2/P2240R.BMP` | 77,878 | `0ed3d2a145a0ddc9193d562c5f944be5` |
| `POPUL2/README.TXT` | 440 | `205695246fe8d189f532a74a311305ea` |
| `POPUL2/RUNME.TOS` | 3,910 | `b38ad4155599cf5f861958e72958e9e2` |

**Alt ST disk (for 512 KB Low-RAM floppy build):**
- `alt/ST/Populous II (1991)(Bullfrog)[cr ICS][512 kB].st` — MD5 `3dcf8e094d5d4c1b4fb472eed1524ffe`

## Build, Run & Package

```sh
python3 tools/pop2patch.py verify                          # or --base ics
python3 tools/pop2patch.py build --out build/hd
python3 tools/pop2patch.py build --floppy --out build/floppy
python3 tools/pop2patch.py build --base ics --out build/ics
tools/run.sh [ste|st|megaste|tt|falcon|orig]
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]
tools/run_floppy.sh [ste|st|megaste|tt|falcon]
tools/package.sh                                           # or: tools/package.sh lowram
python3 ../../../tools/make_game_vhds.py populous-2        # standalone 8 MB .vhd
```

Outputs in `dist/`:
- `Populous2_v1.1_patched_<date>.zip` — HD folder (`POPS2/`)
- `Populous2_v1.1_patched_floppy_<date>.zip` — 2 MB `Populous2_boot` + `Populous2_save` (`.st` + `.msa`) + `FLOPPY.TXT` + `WRITING_DISKS.TXT`
- `Populous2_v1.1_patched_floppy_lowram_<date>.zip` — 512 KB `Populous2_lowram` (`.st` + `.msa`) + `README.TXT` + `WRITING_DISKS.TXT`
- `Populous2_v1.1_patched_vhd_<date>.zip` — standalone 8 MB auto-booting `Populous2_v1.1.vhd`

## Compatibility & Notes

- **HD (`POPS2`):** 2 MB+ RAM; ST, STE, Mega STE, TT, Falcon (50/60 Hz). In-game SAVE/LOAD works on ST/STE/Mega STE/TT (Falcon uses HAGA statesave).
- **2 MB Floppy:** 2 MB+ RAM; ST, STE, Mega STE (TOS 1.x & 2.06). Does not start on TT/Falcon.
- **Low-RAM Floppy:** 512 KB+ RAM (plain-ST sprite cache activates at ≥1 MB); ST, STE, Mega STE, Falcon; TT at 8 MHz only. Tested in Hatari 2.6.1 only; real hardware untested.
