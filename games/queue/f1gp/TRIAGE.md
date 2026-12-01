# Formula One Grand Prix (F1GP) — 1 MB STE Triage Report

- **Title**: Formula One Grand Prix (F1GP)
- **Slug**: `f1gp`
- **Loader**: PP's HAGA conversion (`GAME.TOS` / `INTRO.TOS` / `INFO.TOS` + `HAGA`, `originals/F1GPU/`, Apr/May 2014)
- **1 MB STE (TOS 1.62) Boot Status**: **FAIL - `GAME.TOS` hangs/halts on black screen after splash on 1 MB STE**
  - `GAME.TOS` boots to the PP HAGA info screen and displays the Geoff Crammond cover splash, then transitions to a black screen at ~20s (or immediately upon `space`) and halts (`prof.txt` recorded 0 executed instructions in 50 VBLs, VBL vector reverted to TOS `$e00802`).
  - Per `originals/F1GPU/README.TXT`, `GAME.TOS` attempts to play the `ASO` high-color video (3,192,160 bytes) which *"needs 3.2 MB of free RAM - so only 4 MB machines"*; PP notes to delete or rename `ASO` if it does not work well (not done here as `originals/` is read-only).
  - *Note*: `INTRO.TOS` boots on 1 MB STE and plays the `SIL1992.LAV` video + MicroProse intro, and a 4 MB STE test (`--memsize 4096`) also went black after the HAGA screen when `GAME.TOS` was run with `ASO` present.
- **Tested Scene**: Boot + splash screen (`GAME.TOS`, failed to reach main menu/cockpit on 1 MB STE)

## Boot & Navigation Recipe

1. Cold-boot `C:\GAME.TOS` on 1 MB STE (TOS 1.62).
2. Wait ~8s for PP HAGA info screen (`Machine: STE / TOS ver: 1.62, ST RAM: 1 MB`), then press `space`.
3. Game displays the Geoff Crammond F1GP splash for ~15s, then transitions to a black screen and halts (`vec_vbl_70: $e00802`).

Diagnostic command used:
```
--autorun "C:\\GAME.TOS" --steps "wait:8,key:space,wait:25" --profile --vbls 50
```

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)

- **Buffering mode**: N/A (halted on black screen; `$ff8201`/`$ff8203` fixed at `$078000`, `0` flips in 50 VBLs).
- **Presented FPS & VBLs/frame**: N/A (`flips = 0`).
- **Total cycles profiled**: `null` (0 instructions executed in 50 VBLs during the black-screen hang; `PROGRAM_TEXT` `$00f176–$016216`).
- **Active interrupts & hardware state** (at hang):
  - Screen base: `$078000`, Sync: `$fe` (50 Hz), Res: `$00` (ST Low)
  - STE Linewidth (`$ff820f`): `$00`, STE HScroll (`$ff8265`): `$00`, STE DMA (`$ff8901`): `$00`, Blitter (`$ff8a3c`): `$08`
  - HBL (`$68`): `$e007ec` (TOS), VBL (`$70`): `$e00802` (TOS), Timer C (`$114`): `$e04406` (TOS), IKBD (`$118`): `$e03ca0` (TOS), Timer B (`$120`): `$000000`, Timer A (`$134`): `$000000`

## Top CPU Hotspots

- No hotspots recorded (`total_cycles = null`; CPU halted before reaching gameplay).

## Hardware & Compatibility Notes (`hwscan.py`)

- `hwscan` scanned `$1000–$100000` (4% code coverage): **1 critical** + 24 warnings.
- **Critical (`MSTE_CACHE`)**: `$0135b0` writes `$8e21.w` (`MSTE_CPU_CACHE` — bus error on non-Mega STE machines unless guarded/skipped by PP's hardware detect).
- **Warnings**:
  - `SYNC_MODE` (`$820a.w`) writes at `$012c66`, `$012c70`, `$013590` (50/60 Hz).
  - MFP Timer B/C (`$fa1b`/`$fa1d`/`$fa23`) and `MFP_IERA`/`MFP_IERB`/`MFP_IMRA`/`MFP_IMRB` (`$fa07`/`$fa09`/`$fa13`/`$fa15`) writes.
  - Custom vectors `$68`, `$70`, `$114`, `$118`.
- **1 MB RAM Tightness**: `originals/F1GPU/` ships `ASO` (3.19 MB video) auto-loaded by `GAME.TOS` which requires 3.2 MB free RAM (4 MB machine). For 1 MB STE, `ASO` must be omitted/bypassed (or `F1GP_GX` Gamex / `F1_GP` plain layout tested as an alternative).

## 1 MB STE Improvement Suggestions

1. **Bypass `ASO` 3.2 MB Video Check on 1 MB STE**:
   - In `GAME.TOS`, skip loading/playing `ASO` when free ST RAM < 3.5 MB (or omit `ASO` in the 1 MB release build) so 1 MB STE boots straight into F1GP without halting.
2. **Guard Mega STE `$ff8e21` Access (`$0135b0`)**:
   - Ensure `$ff8e21` is only written after verifying Mega STE hardware so plain STE/TT/Falcon never hit a bus error.
3. **Evaluate `F1GP_GX` / `F1_GP` Variants & Frame-Rate Pacing**:
   - Once booting to the cockpit on 1 MB STE, profile the 3D polygon renderer and consider STE Blitter polygon-fill/clear acceleration and fixed-timestep decoupling (F1GP's 3D engine is notoriously CPU-bound at 8 MHz).
