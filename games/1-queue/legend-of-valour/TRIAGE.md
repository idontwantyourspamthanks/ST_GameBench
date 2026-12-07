# Legend of Valour — 1 MB STE Triage Report

- **Title**: Legend of Valour
- **Slug**: `legend-of-valour`
- **Loader**: Gamex (`START.TOS` + `GXUT250.PRG` + `LEGVAL.PCH` + `LOV.FIC` + `D15R_F4.FIC` / `D15R_HH4.FIC` + `LEGVLD.PRG` + `CHARACT.PRG` + `LOV/*`)
- **1 MB STE (TOS 1.62) Boot Status**: **FAIL — `Min RAM: 2MB !` on 1 MB STE; also requires real ACSI/IDE HD (`D15R`)**
- **Tested Scene**: Cold boot on 1 MB STE (`--memsize 1024`) and diagnostic boot on 2 MB STE (`--memsize 2048`).

---

## Boot & Navigation Recipe (Observed Behavior)

1. **On 1 MB STE (`--memsize 1024`)**:
   - `START.TOS` prints `Min RAM: 2MB !` on a white screen (`01_boot.png`) and exits to the TOS desktop (`02_next.png`).
2. **On 2 MB STE (`--memsize 2048`)**:
   - Gamex displays `Machine: STE / TOS ver: 1.62 / TOS RAM: 1 MB, ST RAM: 2 MB / GAMEX: key * on Numpad`.
   - Pressing `space` loads the *Legend of Valour* book cover splash screen (`01_title.png`), after which it exits cleanly to the TOS desktop (`03_fire.png`) because `triage_probe.py` uses Hatari GEMDOS HD emulation (`--gemdos-drive C`) rather than a real ACSI/IDE hard disk with PP/AHDI/HDDRIVER (`D15R_F4.FIC` / `D15R_HH4.FIC`).

---

## VBL Budget & Frame Timing

- **Not profiled**: Game cannot reach live gameplay on 1 MB STE (`Min RAM: 2MB !`) or under GEMDOS HD emulation (`D15R` hard-disk driver requirement).

---

## Top CPU Hotspots

- **Not profiled**: Execution terminates before entering the game engine.

---

## Hardware & Compatibility Notes (`hwscan.py`)

- **1 MB RAM Blocker**: Gamex explicitly rejects 1 MB ST-RAM (`Min RAM: 2MB !`). Note in `games/queue/legend-of-valour/README.md`: `2MB min (1MB without Gamex)`.
- **`D15R` Hard-Disk Driver Requirement**: Presence of `D15R_F4.FIC` and `D15R_HH4.FIC` indicates this Gamex build uses direct-sector ACSI/IDE access via PP/AHDI/HDDRIVER, which fails under GEMDOS-only HD emulation.
- **`hwscan.py`**: Not run (game did not reach gameplay).

---

## 1 MB STE Improvement Suggestions

1. **Strip Gamex / Build Native 1 MB GEMDOS Launcher**:
   - `README.md` notes the game runs in 1 MB without Gamex (`LEGVLD.PRG` / `CHARACT.PRG` + `LOV/`). Bypassing Gamex's 2 MB memory overhead and `D15R` sector-driver layer with standard GEMDOS file I/O (or packaging on a standalone `.vhd` with HDDRIVER) is the prerequisite to running and profiling on a 1 MB STE.
2. **Test via Standalone ACSI `.vhd` (for 2 MB baseline)**:
   - To profile the existing Gamex build as-is, boot it from an 8 MB ACSI `.vhd` with HDDRIVER (`--acsi 0=...`) at 2 MB RAM.
