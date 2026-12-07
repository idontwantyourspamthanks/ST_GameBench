# Triage Report: Chase HQ

## Header & Metadata
- **Title**: Chase HQ
- **Slug**: `chase-hq`
- **Loader**: Gamex (`START.TOS` + `CHASEHQ.PCH` + `D15R_H5.FIC` + `GXUT251.PRG` in `originals/CHASEHQ`)
- **1 MB STE (TOS 1.62) Boot Status**: **FAIL - Gamex `START.TOS` with `D15R_H5.FIC` exits to TOS desktop immediately after the title picture under Hatari GEMDOS `C:` emulation**
- **Tested Scene**: Booted to Gamex trainer splash (`Press T for unlimited time`) and Chase HQ title picture, then exited to TOS desktop.

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/chase-hq \
  --steps "wait:8,key:space,wait:8,shot:01_pic,key:space,wait:5,shot:02_sp"
```
1. `wait:8` — Boots TOS 1.62 / Gamex `START.TOS` to the Gamex splash (`Press T for unlimited time` / `GAMEX: key F9`).
2. `key:space,wait:8` — Dismisses Gamex splash and displays the Chase HQ title artwork.
3. `key:space,wait:5` — Drops back to the TOS desktop (`D15R_H5.FIC` requires PP/AHDI/HDDRIVER on real ACSI/IDE HD, per `CHASEHQ/README.TXT`: *"Works on ST(E), Mega ST(E). With PP, Hddriver, AHDI drivers."*).

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- Not profiled (live gameplay not reached under Hatari GEMDOS `C:` emulation).

## Top CPU Hotspots
- Not profiled (live gameplay not reached).

## Hardware & Compatibility Notes (`hwscan.py`)
- Not run (game exited to desktop before reaching gameplay).
- **Root Blocker**: Like other `D15R_*.FIC` Gamex conversions, `START.TOS` + `D15R_H5.FIC` requires a real ACSI/IDE hard disk driver (PP, AHDI, or HDDRIVER) and is incompatible with Hatari's GEMDOS `C:` drive emulation.

## 1 MB STE Improvement Suggestions
1. **ACSI `.vhd` Packaging for Testing/Release**: Boot `CHASEHQ` from an 8 MB HDDRIVER `.vhd` image (`--acsi 0=...`) to bypass the GEMDOS `C:` rejection and profile live gameplay.
2. **GEMDOS File-I/O Loader**: Replace `D15R_H5.FIC` sector-level reads with standard GEMDOS file I/O if broad GEMDOS/emulator compatibility is desired.
3. **STE Hardware Target**: Once profiled, Chase HQ's 2D pseudo-3D road/sprite scaling engine is a prime candidate for STE Blitter sprite/road-line acceleration and STE DMA audio for speech/SFX.
