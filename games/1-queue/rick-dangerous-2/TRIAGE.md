# Rick Dangerous 2 — 1 MB STE Triage Report

- **Title**: Rick Dangerous 2
- **Slug**: `rick-dangerous-2`
- **Loader**: Gamex (`START.TOS` + `GXUT275.PRG` + `RICKDA2.PCH` + `RD2` + `D15R_5F.FIC` / `D15R_5H.FIC`)
- **1 MB STE (TOS 1.62) Boot Status**: **FAIL — `D15R` Gamex build requires real ACSI/IDE HD with PP/AHDI/HDDRIVER (explicit error message under GEMDOS HD emulation)**
- **Tested Scene**: Cold boot on 1 MB STE (`--memsize 1024`).

---

## Boot & Navigation Recipe (Observed Behavior)

1. Gamex displays `Press U for unlimited lives / Machine: STE / TOS ver: 1.62 / TOS RAM: 512 KB, ST RAM: 1 MB / C: ST, STE, MSTE, Falcon, TT, hard disk / GAMEX: key F9` (`01_boot.png`).
2. Pressing `space` loads the *Rick Dangerous 2* cover artwork (`02_next.png`).
3. Pressing `click:160:100` / `Control_R` advances to a TOS text screen (`02_fire.png`) displaying:
   ```text
   This prg. requires PP, AHDI
   or Hddriver hard disk driver.
   Real hard disk emulation under Steem
   or Hatari. So Pasti, ACSI, IDE HD ...
   Proper D15R_*.FIC file in it's DIR
   or in C:\GAMEX
   ```
4. Pressing `space` then exits cleanly to the TOS desktop (`03_space.png`).

---

## VBL Budget & Frame Timing

- **Not profiled**: Game refuses to run under GEMDOS-only HD emulation (`--gemdos-drive C`) and exits to TOS desktop.

---

## Top CPU Hotspots

- **Not profiled**: Execution terminates before entering the game engine.

---

## Hardware & Compatibility Notes (`hwscan.py`)

- **1 MB RAM**: `RICKDA2/README.TXT` states `1 MB RAM min. , for hard disk running`, and Gamex passes the RAM check on 1 MB STE.
- **`D15R` Hard-Disk Driver Requirement**: `D15R_5F.FIC` and `D15R_5H.FIC` explicitly require PP, AHDI, or HDDRIVER on a real ACSI/IDE hard disk image rather than GEMDOS HD emulation.
- **`hwscan.py`**: Not run (game did not reach gameplay).

---

## 1 MB STE Improvement Suggestions

1. **Test/Distribute via ACSI `.vhd` with HDDRIVER or Replace `D15R` with GEMDOS I/O**:
   - To run and profile on 1 MB STE, either boot from an 8 MB ACSI `.vhd` with HDDRIVER (`--acsi 0=...`) or patch `RD2` to load via standard GEMDOS `Fopen`/`Fread` instead of `D15R` sector reads.
2. **STE Blitter & HScroll/Audio**:
   - Once running, profile the 50 Hz platformer engine for STE Blitter sprite/tile acceleration and double-buffering headroom.
