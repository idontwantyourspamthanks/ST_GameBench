# Triage Report: Elite

## Header & Metadata
- **Title**: Elite
- **Slug**: `elite`
- **Loader**: Gamex (`START.TOS` + `ELITE.PCH` + `D15R_F4.FIC` / `D15R_HH4.FIC` + `GXUT250.PRG` in `originals/ELITE`)
- **1 MB STE (TOS 1.62) Boot Status**: **FAIL - Gamex `START.TOS` with `D15R_F4.FIC`/`D15R_HH4.FIC` exits to TOS desktop immediately after the ELITE logo under Hatari GEMDOS `C:` emulation**
- **Tested Scene**: Booted to Gamex splash and ELITE logo screen, then exited to TOS desktop.

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/elite \
  --steps "wait:8,key:space,wait:8,shot:01_logo,key:space,wait:5,shot:02_sp"
```
1. `wait:8` — Boots TOS 1.62 / Gamex `START.TOS` to the Gamex splash (`GAMEX: key / on Numpad`).
2. `key:space,wait:8` — Dismisses Gamex splash and displays the ELITE logo.
3. `key:space,wait:5` — Drops back to the TOS desktop (`D15R_F4.FIC` / `D15R_HH4.FIC` requires PP, AHDI, or HDDRIVER on real ACSI/IDE HD, per `ELITE/README.TXT`).

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- Not profiled (live gameplay not reached under Hatari GEMDOS `C:` emulation).

## Top CPU Hotspots
- Not profiled (live gameplay not reached).

## Hardware & Compatibility Notes (`hwscan.py`)
- Not run (game exited to desktop before reaching gameplay).
- **Root Blocker**: Uses Gamex `D15R_F4.FIC` / `D15R_HH4.FIC` direct disk-read driver, which requires PP/AHDI/HDDRIVER on an ACSI/IDE hard disk and rejects Hatari GEMDOS `C:` emulation.

## 1 MB STE Improvement Suggestions
1. **ACSI `.vhd` Packaging for Testing/Release**: Boot `ELITE` from an 8 MB HDDRIVER `.vhd` image (`--acsi 0=...`) to bypass the GEMDOS `C:` check and profile live gameplay.
2. **GEMDOS File-I/O Loader**: Replace `D15R_*.FIC` with standard GEMDOS file I/O for universal GEMDOS compatibility.
3. **STE Hardware Target**: Once running, Elite's wireframe/filled-vector 3D renderer and cockpit can benefit from STE Blitter screen clears and STE DMA audio.
