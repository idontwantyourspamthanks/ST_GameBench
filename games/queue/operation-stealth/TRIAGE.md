# Operation Stealth (English) — 1 MB STE Triage Report

- **Title**: Operation Stealth (English)
- **Slug**: `operation-stealth`
- **Loader**: Gamex (`START.TOS` + `GXUT275.PRG` + `OPSTEAL.PCH` + `D15R_F4.FIC` / `D15R_HH4.FIC` + `FILES/*`)
- **1 MB STE (TOS 1.62) Boot Status**: **FAIL — `D15R` Gamex build requires real ACSI/IDE HD with PP/AHDI/HDDRIVER (exits to TOS desktop under GEMDOS HD emulation)**
- **Tested Scene**: Cold boot on 1 MB STE (`--memsize 1024`) and diagnostic boot on 2 MB STE (`--memsize 2048`).

---

## Boot & Navigation Recipe (Observed Behavior)

1. **On 1 MB STE (`--memsize 1024`) & 2 MB STE (`--memsize 2048`)**:
   - Gamex displays `Machine: STE / TOS ver: 1.62 / TOS RAM: 512 KB, ST RAM: 1 MB / C: ST, STE, MSTE, Falcon, TT, hard disk / GAMEX: key F9`.
   - Pressing `space` loads the *Operation Stealth* title artwork (`02_next.png` / `01_w8.png`).
   - After ~8–16 seconds (even with no further keypresses), the screen clears to grey with HD activity (`02_w16.png`) and exits cleanly to the TOS desktop (`03_w24.png`).
   - Like *Legend of Valour* and *Rick Dangerous 2*, this folder contains `D15R_F4.FIC` and `D15R_HH4.FIC`, which require a real ACSI/IDE hard disk with PP/AHDI/HDDRIVER rather than Hatari's `--gemdos-drive` emulation.

---

## VBL Budget & Frame Timing

- **Not profiled**: Game exits to TOS desktop before reaching live gameplay under GEMDOS HD emulation.

---

## Top CPU Hotspots

- **Not profiled**: Execution terminates before entering the game engine.

---

## Hardware & Compatibility Notes (`hwscan.py`)

- **1 MB RAM**: `OPSTEALE/README.TXT` states `1 MB RAM min. , for hard disk running`, and Gamex boots past the RAM check on 1 MB STE.
- **`D15R` Hard-Disk Driver Requirement**: `D15R_F4.FIC` and `D15R_HH4.FIC` require real ACSI/IDE HD emulation (PP, AHDI, or HDDRIVER), not GEMDOS-only folder mounting.
- **MIDI Option**: `OPSTEALE/README.TXT` notes renaming `FILES/MIDI.OFF` to `FILES/MIDI.ON` enables MIDI music.
- **`hwscan.py`**: Not run (game did not reach gameplay).

---

## 1 MB STE Improvement Suggestions

1. **Package on ACSI `.vhd` with HDDRIVER or Patch to GEMDOS File I/O**:
   - Testing/running this release requires either booting from an ACSI `.vhd` image with HDDRIVER (`--acsi 0=...`) or replacing the `D15R` Gamex sector-driver layer with standard GEMDOS `Fopen`/`Fread` calls.
2. **STE DMA / Soundtrack**:
   - Once running in gameplay on 1 MB STE, profile the Delphine engine's software blitting (`PROCS0`/`1`/`2`) and sample playback (`FILES/SAMPLES`, `SDSONS*`) for STE Blitter / DMA audio acceleration opportunities.
