# Castle Master (1990, Domark / Incentive Software)

Status: **In progress** — extracted, depacked, verified booting on 1 MB STE, and baseline-profiled (`work/PROFILE.md`, `work/NOTES.md`). No engine speedup patches applied yet.

## Launchers (`tools/run*.sh`)

All launchers default to running `build/game/` (currently unpacked `Castle Master (1990)(Domark)(M3).st`). `run_orig.sh` launches unmodified packed files from `work/orig/`.

```bash
./tools/run_ste.sh       # 1 MB 8 MHz STE, TOS 1.62 (default target)
./tools/run_st.sh        # 1 MB 8 MHz ST, TOS 1.04
./tools/run_megaste.sh   # 4 MB 16 MHz Mega STE, TOS 2.06
./tools/run_tt.sh        # 4 MB 32 MHz TT, TOS 3.06 (--mmu true)
./tools/run_falcon.sh    # 14 MB 16 MHz Falcon 030, TOS 4.02
./tools/run_orig.sh      # Unmodified packed original on 1 MB STE
```

Dispatcher: `./tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]`.

## Tools & Workflow

- `tools/extract_original.py` — verifies MD5 of `originals/Castle Master (1990)(Domark)(M3).st`, extracts FAT12 files to `work/orig/`, depacks Incentive Huffman+RLE `J.PRG`/`M.PRG` to `work/unpacked/`, and copies to `build/game/`.
- `tools/cm_harness.py` — `CastleHatari` subclass of `tools/stharness.py` with dynamic `text_base` detection via Timer B vector `$120`.
- `tools/profile_baseline.py` — 8 vs 16 MHz FPS, coupling check, and CPU cycle profiler writing `work/baseline_profile.json`.

## Baseline Summary (1 MB 8 MHz STE, `WILDERNESS`)

| Scenario | 8 MHz FPS | 16 MHz FPS | Coupling |
|---|---:|---:|---|
| Static (idle) | 1.78 fps (28.1 VBL/f) | — | Redraws continuously |
| Rotate Right | 3.31 fps (15.1 VBL/f) | 9.01 fps (5.55 VBL/f) | Frame-coupled (2.72×) |
| Walk Backward (`Down`) | 1.53 fps (32.8 VBL/f) | 4.07 fps (12.3 VBL/f) | Frame-coupled (2.66×) |

See [work/PROFILE.md](work/PROFILE.md) for the full hotspot breakdown and [work/NOTES.md](work/NOTES.md) for hardware/memory findings.
