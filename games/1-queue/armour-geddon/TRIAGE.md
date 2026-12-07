# Triage Report: Armour-Geddon

## Header & Metadata
- **Title**: Armour-Geddon
- **Slug**: `armour-geddon`
- **Loader**: Gamex (`START.TOS` + `ARMOURG.PCH` + `D15R_5F.FIC` / `D15R_5H.FIC` + `GXUT270.PRG` in `originals/ARMOURG`; also includes 4 MB `START4M.TOS`)
- **1 MB STE (TOS 1.62) Boot Status**: **FAIL - Gamex `START.TOS` requires a real ACSI/IDE hard disk with PP, AHDI, or HDDRIVER (`D15R_5F.FIC` / `D15R_5H.FIC`) and rejects Hatari GEMDOS `C:` emulation**
- **Tested Scene**: Booted to Gamex hardware-detect splash and Armour-Geddon title/loading artwork, then aborted with driver error.

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/armour-geddon \
  --steps "wait:8,shot:01_boot,key:space,wait:10,shot:01_pic,key:space,wait:5,shot:02_sp"
```
1. `wait:8` — Boots TOS 1.62 / Gamex `START.TOS` to the Gamex hardware-detect splash (`GAMEX: key * on numpad`).
2. `key:space,wait:10` — Dismisses Gamex splash and displays the Armour-Geddon loading picture.
3. `key:space,wait:5` — Fails with on-screen message:
   `This prg. requires PP, AHDI or Hddriver hard disk driver. Real hard disk emulation under Steem or Hatari. So Pasti, ACSI, IDE HD ... Proper D15R_*.FIC file in it's DIR or in C:\GAMEX`
   and exits to TOS desktop.
*(Also tested `--autorun 'C:\START4M.TOS' --memsize 4096`: bypasses the `D15R_*.FIC` driver check and stays on the loading picture, but requires 4 MB RAM and is outside the 1 MB STE target.)*

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- Not profiled (live gameplay not reached under Hatari GEMDOS `C:` emulation).

## Top CPU Hotspots
- Not profiled (live gameplay not reached).

## Hardware & Compatibility Notes (`hwscan.py`)
- Not run (game exited before reaching gameplay; `AG1AB` / `AG2AB` are packed/custom data files).
- **Root Blocker**: The `D15R_5F.FIC` / `D15R_5H.FIC` Gamex driver performs direct 15-sector ACSI/IDE disk reads and explicitly rejects GEMDOS-redirected `C:` drives. Testing or playing this title on 1 MB STE requires packaging into a bootable `.vhd` ACSI image with HDDRIVER/PP/AHDI.

## 1 MB STE Improvement Suggestions
1. **ACSI `.vhd` Packaging for Testing/Release**: Package `ARMOURG` onto an 8 MB HDDRIVER `.vhd` image (per `tools/make_game_vhds.py`) so `START.TOS` + `D15R_5H.FIC` can run on real ACSI emulation (`--acsi 0=...`).
2. **GEMDOS File-I/O Patch (Optional)**: Alternatively, replace the `D15R_*.FIC` sector-read loader with standard GEMDOS `Fopen`/`Fread` calls so it runs from any GEMDOS drive without requiring PP/AHDI/HDDRIVER.
3. **STE Hardware Target**: Once running, Armour-Geddon's 3D polygon engine is a strong candidate for STE Blitter viewport clears/polygon fills and STE DMA audio.
