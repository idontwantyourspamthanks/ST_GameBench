# Goal!

- **Original game:** Dino Dini / Virgin Interactive (1993)
- **Slug:** `goal`
- **Status:** In Progress (Stage 1: clean cracktro-free GEMDOS HD baseline)
- **Source:** `original/Goal! (1993)(Virgin)(M6)[cr Vectronix].st` + Amiga ADFs in `alt/amiga/`

## Stage 1 (Current Baseline)

- `tools/goalpatch.py` extracts the root GEMDOS files (`PROG`, `GOAL.SFX`, `*.IFF`, `*.RCL`, `*.TMS`, `TEXT.*`, `FONTS.DAT`) into `build/game/`, omits the Vectronix cracktro (`AUTO/VEX_GOAL.PRG`) and `START.PRG` banner, and patches `B.DAT` (`a:\prog` -> `prog`) into `GOAL.PRG` for clean HD/floppy launch.

## Build & Run

```sh
python3 tools/goalpatch.py                                  # extract clean GEMDOS build into build/game/
tools/play.sh [--machine ste|st|megaste] [--ram 1024|2048]  # launch in Hatari from GEMDOS HD
```
