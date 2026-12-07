# Speedball 2: Brutal Deluxe — Triage Report

## Header & Metadata
- **Title**: Speedball 2: Brutal Deluxe
- **Slug**: `speedball-2`
- **Loader Type**: PP's HAGA (`RUNME.TOS` + `HAGA` in `originals/SPEEDB2/`)
- **1 MB STE (TOS 1.62) Boot Status**: `PASS` — boots cleanly through HAGA splash, Bitmap Brothers / Speedball 2 title, and into live 1-player arena gameplay on 1 MB STE.
- **Tested Scene**: 1-Player Practice arena match (`000` vs `000`, timer `82`), profiled for 200 VBLs on 1 MB 8 MHz STE while holding `Right`.

## Boot & Navigation Recipe
```
--steps "wait:6,key:space,wait:14,key:space,wait:8,hold:Control_R:0.4,wait:10,hold:Return:0.4,wait:4,hold:Control_R:0.4,wait:4,hold:Control_R:0.4,wait:12,hold:Control_R:0.4,wait:12,hold:Up:0.3,wait:0.5,hold:Control_R:0.4,wait:18"
```
- `wait:6, key:space`: dismiss PP's HAGA splash.
- `wait:14, key:space`: advance past intro/cracktro.
- `hold:Control_R:0.4` / `Return` sequence: advance title -> `SELECT GAME` (`1 PLAYER GAME`) -> `SELECT MATCH` -> `Up` to `PRACTICE` -> `Control_R` to enter the arena.

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Fixed/single-screen or non-flipped during sampled window (`screen_base = $078700`, `flips: 0` over 200 VBLs; uses unrolled `movem.l` / `move.l` backbuffer-to-screen copy).
- **Effective VBLs Profiled**: `145.37` VBLs (`23,296,852` total cycles).
- **Idle / VBL-Wait Spin**: `7.11%` true VBL wait at `$00bc16–$00bc48` (`cmp.b $447.w,d0; bhi.b $bc2c`, `11,386` cycles/VBL). Note: `triage_probe.py` also flagged `$01319e–$0131c4` (`move.l (a1)+,(a0)+; dbra`, `7.25%`) as `is_spin: true` (a false positive on a memory-copy loop).
- **Busy Cycles / Busy VBLs**: ~**92.89%** active CPU (`~148,870` cycles/VBL, **~0.93 busy VBLs per VBL** — nearly saturating a single 50 Hz VBL, with ~7.1% headroom).
- **Active Interrupts & Hardware State**:
  - HBL `$68`: `$000024` (unused)
  - VBL `$70`: `$015b3c` (increments `$444.w`/`$448.w`, calls `$01349a` music/SFX tick)
  - Timer C `$114`: `$e04406` (TOS)
  - IKBD `$118`: `$0151d4`
  - Timer B `$120`: `$000000` (inactive)
  - Timer A `$134`: `$000000` (inactive)
  - STE Hardware: `ste_linewidth_ff820f = $00`, `ste_hscroll_ff8265 = $00`, `ste_dma_ctrl_ff8901 = $00`, `blitter_ctrl_ff8a3c = $08` (all STE hardware acceleration unused).

## Top CPU Hotspots
| PC Range | % Total Cycles | Cycles / VBL | Likely Role |
|---|---:|---:|---|
| `$011298–$0112aa` | 17.99% | 28,828 | Unrolled `movem.l d0-d3/a0-a3,-(a6)` arena/screen block copy or clear |
| `$012918–$0129dc` | 9.83% | 15,751 | Software sprite preshifting (`ror.l d0,d5/d6`) |
| `$0115f8–$0117fe` | 8.42% | 13,490 | Unrolled `move.l (a0)+,(a6)+` tile/background strip copy |
| `$01319e–$0131c4` | 7.25% | 11,619 | Strided `move.l (a1)+,(a0)+` + `adda.w a4,a0` sprite/tile blit |
| `$00bc16–$00bc48` | 7.11% | 11,386 | **VBL wait spin** (`cmp.b $447.w,d0; bhi.b $bc2c`) |
| `$011fb0–$012092` | 6.05% | 9,700 | Entity/player state & animation dispatch |
| `$012630–$012744` | 3.85% | 6,173 | Software sprite preshift pass 2 (`rol.l d0,d5/d6`) |
| `$0130ae–$01318c` | 3.81% | 6,107 | Masked software sprite draw (`rol.l`, `and.l (a0),d7`) |
| `$012d76–$012dca` | 3.22% | 5,154 | Masked 4-plane sprite draw (`movem.l (a1)+`, `and.l (a0)`) |
| `$010f76–$010fb4` | 2.65% | 4,250 | Fast `movem.l` buffer copy helper |

## Hardware & Compatibility Notes (`hwscan.py`)
- **Summary**: `0 crit`, `1 warn` across `$bc00–$16c00` (76% code coverage).
  - `MFP_IRQ` (1 warning at `$15242`): `bclr.b #$6, $fa11.w` (`MFP_ISRB` in IKBD handler).
- **1 MB STE Compatibility**: Very clean (`hwscan` reports only 1 warning and 0 criticals), runs comfortably in 1 MB RAM.

## 1 MB STE Improvement Suggestions
1. **Offload Screen/Tile Copies (`$011298` + `$0115f8` + `$01319e`, 33.66% CPU) to STE Blitter**: Over a third of total CPU time (~53.9k cycles/VBL) is spent in `movem.l`/`move.l` tile and buffer copies. Moving these to the STE Blitter (`$ff8a00..$ff8a3c`) frees ~25k–30k cycles/VBL, guaranteeing a locked 50 Hz even during busy 6-player scrums.
2. **Offload Software Sprite Shifting (`$012918` + `$012630` + `$0130ae`, 17.49% CPU) to STE Blitter**: Using Blitter hardware skew + mask/logic ops eliminates the `ror.l`/`rol.l` bit-shifting loops (~28k cycles/VBL).
3. **STE Hardware Scrolling (`$ff820f`/`$ff8265`)**: Speedball 2's vertical/horizontal arena pan currently copies tiles in software (`$0115f8`); STE hardware fine scroll + linewidth could eliminate full-screen redraws during camera pans.
4. **STE DMA Audio**: Optional DMA PCM crowd/goal/referee samples via `$ff8901` without touching YM2149 channels.
