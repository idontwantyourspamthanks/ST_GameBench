# Mercenary: Escape From Targ

Novagen Software / Novasoft, 1986. Source: floppy images supplied by the user (not from the VHD).

- Loader: floppy images (TOS FAT12): `ESCAPE.TOS` (360 KB single-sided image) and `AUTO/WMS.PRG` + `SECOND.PRG` (720 KB double-sided BOSS crack).
- Status: in progress

## Notes

- Two `.st` images:
  1. `Mercenary - Escape From Targ (1986)(Novasoft).st` — 360 KB (80 × 1 × 9, non-bootable TOS FAT12 with hidden data files `attr=0x02`).
  2. `Mercenary - Escape From Targ (1986)(Novasoft)[cr BOSS].st` — 720 KB (80 × 2 × 9, non-bootable TOS FAT12), appears to include both *Escape From Targ* (`AUTO/WMS.PRG`, `E0`–`E4`) and *The Second City* (`SECOND.PRG`, `S0`–`S4`).

## Images (`originals/`, git-ignored)

| File | Bytes | MD5 |
|---|---|---|
| `Mercenary - Escape From Targ (1986)(Novasoft).st` | 368640 | `2f66af9192c67ee07b27cde08ce46995` |
| `Mercenary - Escape From Targ (1986)(Novasoft)[cr BOSS].st` | 737280 | `bc3646d5540b860f6a9568597b10bc2e` |

## Contents

- `Mercenary - Escape From Targ (1986)(Novasoft).st`: `ESCAPE.TOS` (880), plus hidden (`0x02`) files `E0` (32732), `E1` (38272), `E2` (20480), `E3` (32256), `E4` (8192), `L` (14080), `M` (60544), `XX` (5119), `XZ` (144384)
- `Mercenary - Escape From Targ (1986)(Novasoft)[cr BOSS].st`: `AUTO/WMS.PRG` (652), `SECOND.PRG` (652), `E0` (32128), `E1` (38272), `E2` (20480), `E3` (32256), `E4` (8192), `M` (60544), `S0` (32128), `S1` (38272), `S2` (20480), `S3` (32256), `S4` (8192), `XY` (24576)

## Run

```sh
tools/run.sh [ste|st|megaste|tt|falcon|orig] [1|2]  # standard Hatari launcher (default: ste)
tools/run_ste.sh                                    # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]    # standalone auto-booting .vhd from dist/
tools/run_floppy.sh [ste|st|megaste|tt|falcon]      # floppy image from dist/
```
