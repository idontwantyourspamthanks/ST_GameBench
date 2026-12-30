# Sensible Kick Off (v1.0)

An unapologetic Atari STE abomination fusing **Kick Off 2 + World Cup 90** (`KO2STE.STE` triple-buffered Blitter + hardware scrolling engine) with **Sensible Soccer v1.1** (`TEAM1MK2.CJC` / `TEAMG2.CJC` dual-bank sprites, mowed stripes, 3D goal net, sticky-ball controls, banana-curl aftertouch, slide tackles, dynamic formations, *"Goal Scoring Superstar Hero"* menu music, and 12.5 kHz Amiga 8SVX crowd SFX).

Credit: `enhanced by dad_prg v1.0` on both the PhotoChrome loading screen (`KICKOFF2.PCH`) and the title screen.

## What Makes It Cursed

- **Asymmetric T-Shaped Pitch** (world coordinates, map offset `+176, +64`):
  - **North Half (Sensible Soccer)**: `X = 192..720` (`528` px wide), `Y = 368..696` (`328` px long), **`64` px wide 3D goal** (`X = 424..488`) with crossbar/top-net overlay, Sensi penalty box (`312..600 × 368..456`), red corner flags, smaller `r=64` semicircle, and adboards directly behind the halfway step-in ledges.
  - **South Half (Kick Off 2)**: `X = 0..912` (`912` px wide), `Y = 696..1392` (`696` px long), **`96` px wide goal** (`X = 408..504`), Amiga textured turf, KO2 penalty box (`192..720 × 1176..1392`), and `r=108` semicircle.
  - **Timer B Halfway-Line Raster Split** swaps pitch palette `0..7` at `split_y = 760 - cam_wy`; sprite palette `8..15` (with **dedicated warm skin on index `8`**) is untouched so players never glitch crossing halfway!
  - **Cursed T-shaped vector radar** replaces KO2's rectangular radar outline.
- **4-Mode Dual-Engine Dispatcher & Practice Selector**:
  - **Mode 0**: Kick Off 2 vs Kick Off 2
  - **Mode 1**: Kick Off 2 vs Sensible Soccer (Single Game default: `BRIGHTON & HOVE` vs `SENSIBLE XI`)
  - **Mode 2**: Sensible Soccer vs Kick Off 2 (1P plays as Sensi using Bank A sprites!)
  - **Mode 3**: Sensible Soccer vs Sensible Soccer (independent 64 B `SKO_ST_A` / `SKO_ST_B` state blocks + dual Bank A / Bank B sprites in `SKOSPR.SPR`)
  - **Practice**: Dedicated `SENSIBLE SOCCER` team selector (launches Mode 2).
- **4 KO2 + 4 Sensi Classics Roster**:
  - **Kick Off 2**: `BRIGHTON`, `ENGLAND`, `ITALY`, `GERMANY`
  - **Sensible Soccer**: `SENSIBLE XI`, `AC MILAN 92`, `BARCELONA 92`, `MAN UTD 92` (all 11 players active)
- **Dynamic Sensi Formations**:
  - Auto-detected from loaded team tactics (`4-4-2` / `4-3-3` / `5-3-2`), and cycled live in-match with **`F`**.
- **Sensible Soccer Controls & Physics**:
  - **Sticky-ball dribbling**, short-tap pass (`1..7` VBLs), powered shot (`8..28` VBLs) with **18-VBL banana-curl aftertouch**, slide tackle / diving header, and diving GK.
- **Audio & Presentation**:
  - **PhotoChrome Loading Screen (`KICKOFF2.PCH`)**: `102,470` B flicker-free STE `.PCH` (`flags=$83c1`) with `enhanced by dad_prg v1.0` credit.
  - **Menu Music (`SKOMUS.SMU`)**: *"Goal Scoring Superstar Hero"* (`TITLE.MOD` pre-compiled from TCB Tracker, `181,024` B at `$082000`) streamed via a zero-click 4,096 B circular hardware-looping STE DMA ring (`$0B6000..$0B6FFF`, phase-locked ~750-sample lead) at `12,517` Hz mono strictly inside KO2 menus (`$0231c8 == 0`), cleanly silenced for match play and resumed on returning to the menu.
  - **Unified Hybrid STE DMA SFX (`SKOSND.SND`)**: `107,050` B, **32 slots** with per-sample `dma_mode.w` rates — slots `0..16` (all 17 KO2 Amiga samples @ `6,258` Hz `$0080`) + slots `17..31` (15 Sensible Soccer Amiga 8SVX / ST samples @ `12,517` Hz `$0081`: `goal1e`, `miss3c`, `cjcgoodsave`, `hitwoodwork`, `cjywhis`, `endwhistles`, `bassdrumsound`, `BOUNCE.ST`, `brilliant`, `chantx`, `comeonreds3b`, `booo2`, `airhorn2c`, `drums1c2`, `longcrowd1c`).

## 2 MB+ STE Memory Map (`< $1B0000`)

All assets stay strictly below HAGA's `$1B0000..$1FFFFF` 2 MB STE region (`K2LA` KRD cache is clamped to 4 KiB):

| Range | Contents |
| --- | --- |
| `$080000..$081FFF` | `K2LA` workspace + 4 KiB clamped KRD cache |
| `$082000..$0AE31F` | `SKOMUS.SMU` (`181,024` B — *Goal Scoring Superstar Hero*) |
| `$0B6000..$0B6FFF` | `SKO_MUS_RING` (`4,096` B circular DMA music ring) |
| `$0B7000..$169FFF` | Triple-buffered rings A/B/C, save-unders, pre-baked caches |
| `$16A000..$16EAD3` | `SKOSTE.STE` (`19,156` B engine + `sko_music.s` + `sko_sensi.s`) |
| `$17A000..$189C1F` | `SKO_PIT_BUF` (`64,544` B active hybrid `SKOPITx.STE`) |
| `$18A000..$1947FF` | `SKOSPR.SPR` (`43,008` B — 86 Bank B + 82 Bank A sprite slots) |
| `$194800..$1AEFFF` | `SKOSND.SND` (`107,050` B — 32-slot KO2 + 12.5 kHz Sensi bank) |
| `$1AF000..$1AFBFF` | `SKO_GSAV_A/B/C` (North 64 px goal crossbar save-unders) |
| `$1AFFFC` | `STE_ARENA_END` anti-alias RAM probe (vs `$0AFFFC`) |

## Requirements & Verified Hardware Matrix

**2 MB+ Atari STE** (TOS 1.62), **Mega STE** (TOS 2.06), or **Falcon 030** (TOS 4.02).

| Configuration | Status | Notes |
| --- | --- | --- |
| 2 MB STE (`TOS_1_62.img`, 8 MHz) | PASS | 0 CPU exceptions, GSSH menu music, Modes 0–3 + Practice, AI/controls/goal/`F` |
| 4 MB STE (`TOS_1_62.img`, 8 MHz) | PASS | 0 CPU exceptions, HAGA `$280100='FORM'` cache, GSSH menu music, Mode 1 |
| 4 MB Mega STE (`TOS_2_06.img`, 16 MHz) | PASS | 0 CPU exceptions, HAGA `$280100='FORM'` cache, GSSH menu music, ~58 fps |
| 14 MB Falcon 030 (`TOS_4_02.img`, 16 MHz) | PASS | 0 CPU exceptions, ST-Low VIDEL, crossbar `$ff8930=$0001/$ff8936=$xx03`, GSSH music |
| TT 030 (`TOS_3_06_uk.img`) | PASS | Clean Classic ST fallback (`$16a000=$0000`, `STE_BIG_RAM=0`) |
| Standalone 8 MB ACSI `.vhd` | PASS | Cold-boot via `--gemdos-drive skip --acsi 0=SensibleKickOff_v1.0.vhd` |

## Build, Run & Package

```sh
python3 tools/skopatch.py                        # builds SKOMUS.SMU, KICKOFF2.PCH, SKOPIT0..3.STE, SKOSPR.SPR, SKOSND.SND, SKOSTE.STE
tools/run.sh [ste|st|megaste|tt|falcon|orig]     # Hatari GEMDOS launcher (default: ste 2 MB)
tools/run_ste.sh                                 # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon] # standalone auto-booting .vhd from dist/
bash tools/package.sh                            # HD zip + standalone 8 MB .vhd in dist/
```

## Controls

- Standard Kick Off 2 menus (Single Game defaults to `BRIGHTON & HOVE` vs `SENSIBLE XI`; Practice offers `SENSIBLE SOCCER` team selector).
- **Esc**: return to menu (resumes menu music; Fire dismisses Match Stats screen).
- **H**: toggle 50 Hz / 60 Hz live in-match.
- **F**: cycle Sensible Soccer formation (`4-4-2` → `4-3-3` → `5-3-2`) live in-match.
