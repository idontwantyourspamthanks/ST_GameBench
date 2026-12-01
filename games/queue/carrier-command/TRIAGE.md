# Triage Report: Carrier Command

## Header & Metadata
- **Title**: Carrier Command
- **Slug**: `carrier-command`
- **Loader**: Gamex (`START.TOS` + `CARRC.PCH` + `CARM.FIC` + `GXUT260.PRG` in `originals/CARRCGX`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS (Boot)** — boots cleanly to the interactive 3D main menu (`Start Strategy Game` / `Start Action Game` / `Load Old Game`) on 1 MB STE; mouse-only menu click could not be triggered via `triage_probe.py`'s `click:` (`xdotool mousemove --window` is ignored under Hatari `--grab` relative-mouse mode, so profiling was captured on the live 3D rotating carrier menu).
- **Tested Scene**: Live 3D rotating carrier main menu (after dismissing Gamex trainer/cheat screens with `space` + `F10`).

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/carrier-command \
  --steps "wait:8,key:space,wait:8,key:space,wait:4,key:F10,wait:12" \
  --profile --vbls 200
```
1. `wait:8` — Boot TOS 1.62 / Gamex `START.TOS` to the Gamex splash (`GAMEX: key F9`).
2. `key:space,wait:8` — Dismiss Gamex splash and load the Carrier Command title artwork.
3. `key:space,wait:4` — Advance to the Chris Kingsley cheat options screen (`F10 to start game`).
4. `key:F10,wait:12` — Start Carrier Command into the 3D main menu (`Start Strategy Game` / `Start Action Game` / `Load Old Game` with live rotating 3D carrier).
*(Note: To click `Start Action Game` in automated testing, relative mouse motion `xdotool mousemove_relative` is required under Hatari `--grab`.)*

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Double-buffered / offscreen-cleared (`screen_base: $078000`; `triage_probe.py` reported `flips: 0`, while `$00436e` viewport clear ran 37 times and `$017bbe` VBL-wait ran 36 times across `145.18` effective VBLs).
- **Presented FPS & VBLs/frame**: ~12.6 FPS (`36.5` frames in `145.18` VBLs = `~3.98` VBLs/frame) on the 3D rotating carrier menu.
- **Total Cycles**: `23,265,428` cycles over `145.18` effective VBLs (`~637,409` cycles/frame).
- **Idle / VBL-Wait Spin**: `11.3%` (`2,628,460` cycles) at `$017bbe..$017be4` (`tst.b $121c.w` / `bne.b $17bc2`).
- **Busy Cycles & Busy VBLs**: `20,636,968` busy cycles total (`128.78` busy VBLs, **~3.53 busy VBLs/frame** on the 3D carrier menu).
- **Active Interrupts / Hardware State**:
  - VBL (`$70`): `$0176d0` (active)
  - Timer C (`$114`): `$017906` (custom), IKBD (`$118`): `$01794c` (custom), Timer A (`$134`): `$0215f6` (active — audio/timer)
  - HBL (`$68`), Timer B (`$120`): unused/uninitialized (`$1a017916` / `$48017916` high-byte artifacts)
  - STE Hardware: Unused (`ste_linewidth_ff820f=$00`, `ste_hscroll_ff8265=$00`, `ste_dma_ctrl_ff8901=$00`, `blitter_ctrl_ff8a3c=$08`)

## Top CPU Hotspots (`$4000..$21400`)
| PC Range | % Total | Cycles (total) | Likely Role |
|---|---:|---:|---|
| `$004678..$004762` | 23.62% | 5,495,484 | Polygon span / scanline rasterizer (`cmp.w $9f0.w,d0`, `cmp.w $10(a3),d3`) |
| `$017bbe..$017be4` | 11.30% | 2,628,460 | VBL-wait spin loop (`tst.b $121c.w` / `bne.b $17bc2`) |
| `$0044a6..$004656` | 9.03% | 2,100,928 | Polygon edge walker / scanline loop (`bsr.b $4678`, `lea $a0(a6),a6`) |
| `$00940a..$009512` | 8.29% | 1,927,580 | 3D matrix / vertex transform (`muls.w d3/d4/d5,d0/d1/d2`) |
| `$00436e..$004384` | 6.37% | 1,482,368 | Viewport clear (`movem.l d0-d6/a1-a3,-(a6)`) |
| `$0053f4..$00547e` | 5.82% | 1,354,212 | 3D perspective projection (`divs.w d2,d0/d1`) |
| `$0047ac..$004812` | 5.33% | 1,240,044 | Bitplane span mask/write (`and.l d3,(a4)` / `$4(a4)`) |
| `$0048a8..$0049e2` | 4.48% | 1,041,248 | Slope / edge delta calculation (`divs.w d0,d4/d5`, `lsl.l #8,d5`) |
| `$0054e4..$0055ca` | 4.46% | 1,037,972 | 3D clipping / face setup |
| `$0040e2..$0041f8` | 1.65% | 384,544 | Masked bitplane sprite/HUD draw (`and.w d7,(a5)+` / `or.w d6,(a5)+`) |

## Hardware & Compatibility Notes (`hwscan.py`)
- Scanned `$4000..$21400` (86,712 / 119,808 bytes): **0 critical issues**, 12 warnings (`9 MFP_IRQ`, `2 MFP_TIMER`, `1 VECTOR`):
  - `MFP_ISRB` (`$fa11` `bclr.b #5/#6`) in custom Timer C (`$01790e`) and IKBD (`$01797a`) handlers.
  - `MFP_TIMER` / `MFP_IRQ` (`$fa07/$0f/$13/$19`, `$134.w` vector write at `$020294`) for Timer A audio/timing (`$020272..$02032a`).
- No Falcon YM mirrors (`$ff8804/06`), no illegal sync writes (`$ff820a=$fe`), no STE hardware dependencies.
- Runs in 1 MB RAM under Gamex (`START.TOS`).

## 1 MB STE Improvement Suggestions
1. **STE Blitter for Viewport Clear & Dithered/Solid Polygon Fills (`$00436e`, `$004678`, `$0047ac`)**: Viewport clear (`6.37%`) and polygon span rasterization (`37.98%` combined across `$004678`, `$0044a6`, `$0047ac`) dominate CPU time. Offloading clears and horizontal halftone/solid polygon spans to the STE Blitter would yield a major FPS boost in both Strategy and Action modes.
2. **Precompute / Cache Inverse-Z Table (`$0053f4`, `$0048a8`)**: Replacing `divs.w` in perspective projection and edge slope setup (`10.3%` combined) with reciprocal lookup + `muls.w` saves ~70+ cycles per division.
3. **STE DMA Audio**: Move Timer A (`$020272`) sound effects/engine audio to STE 8-bit DMA (`$ff8901`) to eliminate Timer A interrupt overhead.
4. **Menu / Automation Ergonomics**: Add keyboard shortcuts (`1`/`2`/`3` or `Return`) on the main menu alongside mouse selection.
