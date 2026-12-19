# The 3D Construction Kit (1991, Domark / Incentive Software)

Atari ST **Freescape II** 3D game creation suite (`3DKIT.PRG` editor + `RUNNER` standalone player). Currently in `games/2-in_progress/3d-construction-kit/` for initial reverse engineering, hardware audit, and performance/VBL budget profiling.

## Source Images (`originals/`, git-ignored)

| File | Size | MD5 | Notes |
|---|---:|---|---|
| `3D Construction Kit, The v1.20 (1991)(Domark)(M4)[a].st` | 755,712 | `92969b0ef2506c7b902c448d2b04da5e` | **Primary base.** v1.20 (10/05/91), unpacked `3DKIT.PRG` (244,378 B) & `RUNNER` (86,153 B). Note: `fat[0]=0xf7` vs BPB `media=0xf9` breaks `mtools`; tracks 80–81 are zero-padded. |
| `3D Construction Kit, The (1991)(Domark)(M4)[cr Replicants - ST Amigos][b].st` | 737,280 | `c00d5f776b87e78698df5e18e524a1c8` | Older v1.10 crack (Pack-Ice packed `AUTO/3DKIT.PRG`, 95,736 B + `PARADOX.PRG`), `[b]` bad dump. Kept as reference only. |

## Extraction

```bash
python3 games/2-in_progress/3d-construction-kit/tools/extract_original.py
```

Extracts all 24 files from the v1.20 image into `work/orig/`. Key executables:
- `3DKIT.PRG` — 244,378 B (`text=236380`, `data=0`, `bss=0`), pure TOS (no AES/VDI)
- `RUNNER` — 86,153 B (`text=82944`, `data=0`, `bss=0`), byte-identical between v1.10 and v1.20 disks
- `AUTO/START.PRG` — 675 B startup stub (hardcodes `A:\3DKIT.PRG`, bypassed when launching `C:\3DKIT.PRG` directly)
- `DATA/KITGAME` — 37,268 B (largest included demo world)
- `SAMPLES.BNK` — 15,950 B sound sample bank
- `UTILS/{FSPRINT.DOC,FSPRINT.TTP,INSTALL.TTP,JOIN.TTP}`

## Launcher Scripts (`tools/run*.sh`)

All targets currently launch the extracted original `work/orig/3DKIT.PRG` directly in Hatari (switching to `build/game` once a patch builder exists):

- `./tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]`
- `./tools/run_st.sh` — ST 1 MB, 8 MHz, TOS 1.04
- `./tools/run_ste.sh` — STE 4 MB, 8 MHz, TOS 1.62
- `./tools/run_megaste.sh` — Mega STE 4 MB, 16 MHz, TOS 2.06
- `./tools/run_tt.sh` — TT 4 MB, 32 MHz, TOS 3.06 UK (`--mmu true`)
- `./tools/run_falcon.sh` — Falcon 030 14 MB, 16 MHz, TOS 4.02
- `./tools/run_orig.sh` — original STE launch

## Profiling & Speedup Status (1 MB 8 MHz STE, TOS 1.62, `DATA/KITGAME`)

- **No copy protection**, clean pure-TOS base; **`RUNNER` == `3DKIT.PRG` v1.20** (99.0% byte/reloc identity at `+$13270` / `+$132b4`). `FILE -> MAKE` header format decoded and live-verified.
- **Relocatable patcher ([tools/kitpatch.py](tools/kitpatch.py) + [patches/kit_payload.s](patches/kit_payload.s)):** patches both `3DKIT.PRG` (`+3,753 B`) and `RUNNER` (`+3,194 B`) with `span,cursor,text,fcl,dma`, automatic 2-pass relocation discovery, and null-terminated relocation tables.
- **Measured gains (Round 2, `0 / 63,000` viewport pixel diff, strict PSG PASS):**
  - Editor active (`hold q`): **5.0 → 9.6 fps** (`10.00 → 5.21 VBL/f`, **+92.0%**) — `6×6` status-bar text + dirty-char diff **14.4× faster**
  - TEST active (`turn q`): **8.8 → 12.2 fps** (`5.68 → 4.10 VBL/f`, **+38.6%**) — `16.16` XOR-mask span **1.46×**, cursor **3.26×**, FCL jump table **5.1×**
  - TEST active (`fwd o`): **5.8 → 8.6 fps** (`8.62 → 5.81 VBL/f`, **+48.3%**) — STE DMA audio drops Timer A SFX **9.40% → 0.00%** (`122 cyc/VBL`)
  - Verified cold boots (`sound=True`) on **ST (TOS 1.04), STE (TOS 1.62), Mega STE 16 MHz (TOS 2.06), TT (TOS 3.06), and Falcon 030 (TOS 4.02)** plus patched standalone `RUNNER`.

## Notes & Profiling

- [work/PROFILE.md](work/PROFILE.md) — VBL budget, FPS, 8 vs 16 MHz scaling, hot-function profile, before/after prototype results
- [work/NOTES.md](work/NOTES.md) — binary layout, `hwscan.py`, `FILE -> MAKE` / `RUNNER` format, patcher architecture, next steps
- [tools/kitpatch.py](tools/kitpatch.py) — dual `3DKIT.PRG` + `RUNNER` relocatable PRG patcher (`verify` / `build`)
- [tools/kit_harness.py](tools/kit_harness.py) — reusable `KitHatari` automation wrapper (closed-loop mouse steering, camera readout)
