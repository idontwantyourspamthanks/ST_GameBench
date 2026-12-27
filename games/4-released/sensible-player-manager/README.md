# Sensible Player Manager (v1.5.3)

**v1.5.3** Fixed blue rectangles appearing over text when moving the mouse while
editing names in the Custom Nation Editor.

**v1.5.2** Fixed Custom Nation Editor text entry. Typed names display correctly and
pressing Return keeps the edited value. Use Save Now to write the slot.

- **Slug:** `sensible-player-manager`
- **Status:** Released (v1.5.3)
- **Source:** Player Manager v1.5.1 grafted with Sensible Soccer v1.1 match engine, Amiga 12-bit STE graphics, and STE Hardware DMA Amiga 8SVX audio (`originals/PLAYERME/`, `originals/sensible-amiga/`, `originals/sensible-soccer/`).
- **Requirements:** **2 MB+ Atari STE / Mega STE** (TOS 1.62 / 2.06), **4 MB+ TT 030** (TOS 3.06), or **14 MB Falcon 030** (TOS 4.02, RGB & VGA).

## Compatibility Matrix (Verified 2026-12-21 in Hatari)

| Machine | Result |
|---|---|
| **4 MB Atari STE (TOS 1.62)** | Pass — live `SOCCERE` matchplay (`181` frames verified, `$01e610` intact) |
| **2 MB Atari STE (TOS 1.62)** | Pass — live `SOCCERE` matchplay (`154` frames verified, `$01e610` intact) |
| **4 MB Mega STE (TOS 2.06)** | Pass — live `SOCCERE` matchplay (`175` frames verified, `$01e610` intact) |
| **4 MB TT 030 (TOS 3.06, 32 MHz)** | Pass — live `SOCCERE` matchplay (`353` frames verified, I+D cache `(CED)`) |
| **14 MB Falcon 030 (TOS 4.02, RGB)** | Pass — live `SOCCERE` matchplay (`435` frames verified, crossbar `$0001`/`$03`, `(CED)`) |
| **14 MB Falcon 030 (TOS 4.02, VGA)** | Pass — live `SOCCERE` matchplay (`336` frames verified, crossbar `$0001`/`$03`, `(CED)`) *(~30px right-shift)* |
| **2 MB ST (TOS 1.04)** | Menu only (no STE DMA sound / 12-bit palettes) |

*(Real-hardware ACSI2STM cold boot, Mega STE cache on/off timing, real TT/Falcon tests, full-time match exit back to PM, and live speaker check of the rebuilt `AMIGASFX.BIN` remain manual checks.)*

## Fixes (2026-12-21)

- Fixed `BOUNCE.ST` in `tools/build_sensi_assets.py` (parsed as IFF 8SVX instead of XOR-flipping the raw file header/padding with `$80`, eliminating `-128` DC slams on every bounce).
- Crossfaded (256 samples) and level-trimmed (`0.55×`) `goal1e_loop` and `goal1e_fade` in `AMIGASFX.BIN`.
- Added **TT 030 & Falcon 030** compatibility:
  - Wired shared `tools/haga_68030.py` (68030-clean `D15RF`/`D15RH` vectors, HAGA PMMU bypass, `RUNME.TOS` Falcon VIDEL ST-Low auto-switch).
  - Bounced `PMCODE.BIN` reload via `$080000` (above HAGA's TOS 3/4 low-RAM swap ceiling) + added `sb_cflush_user` and pre-`SOCCERE` `sr_cflush`.
  - Replaced all 4 self-modifying `rts`-in-`movem.l`-table loops in `SOCCERE.BIN` (`$082c72`, `$08315a`, `$083692`, `$083d00`) with 68030 I-cache-safe loops (fixed the deterministic Falcon frame-`$0051` crash overwriting `$01e610`).
- Updated `patches/README_HD.TXT`.

## Build, Run & Package

```sh
python3 tools/pmpatch.py                        # builds into build/game/
tools/run.sh [ste|st|megaste|tt|falcon|orig]    # standard Hatari launcher (default: ste 2 MB)
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]   # standalone auto-booting .vhd from dist/
tools/play.sh [--original] [--machine ste|megaste|st] [--ram 2048|4096] [--fresh]
bash tools/package.sh                           # HD zip + standalone 8 MB .vhd
```
