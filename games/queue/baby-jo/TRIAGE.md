# Baby Jo - Going Home — Triage Report

## Header & Metadata
- **Title**: Baby Jo - Going Home
- **Slug**: `baby-jo`
- **Loader**: Floppy (`.st`, FAT) — chosen image: `originals/Baby Jo - Going Home (1991)(Loriciel)(M4)[cr Replicants][t].st`
  - *Image selection notes*: Of the 6 cracks in `originals/`, `[cr Replicants][t].st` boots cleanly and reliably into English Level 1 gameplay on 1 MB STE TOS 1.62 (trainer is opt-in via `T` on the intro screen). `[cr Vmax].st` has a slower loader/intro sequence and stalled during Level 1 loading in our test.
- **1 MB STE (TOS 1.62) Boot Status**: **PASS**
- **Tested Scene**: Live Level 1 side-scrolling platformer gameplay (`HOME ->` sign) while holding `Right` to scroll the playfield.

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/baby-jo \
  --mode floppy \
  --target "originals/Baby Jo - Going Home (1991)(Loriciel)(M4)[cr Replicants][t].st" \
  --steps "wait:12,key:space,wait:8,key:Control_R,wait:28,key:Control_R,wait:2,key:space,wait:60" \
  --profile --vbls 200 --hold-key Right
```
1. `wait:12` -> Replicants intro screen (`BASH T FOR TRAINER`)
2. `key:space,wait:8` -> Language select flags (UK/English selected by default)
3. `key:Control_R,wait:28` -> Loads title screen (`BABY JO in "GOING HOME"`)
4. `key:Control_R,wait:2,key:space,wait:60` -> Loads Level 1 from floppy into live gameplay

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Single-buffered (`$ff8201/$ff8203` flips = `0`, `screen_base = $028000`).
- **Presented FPS & VBLs/frame**: N/A via `$ff8201/$ff8203` (`0` hardware page flips in 200 VBLs).
- **Total Cycles (200 VBLs)**: `23,262,740` (`145.16` effective VBLs)
- **Idle / VBL-Wait Spin**: `5.51%` (`1,280,852` cycles in `$013f2a–$013f64`)
- **Busy Cycles / Busy VBLs**: `21,981,888` busy cycles (`137.17` busy VBLs across the 200-VBL window; `94.49%` busy)
- **Active Interrupts & Hardware State**:
  - HBL (`$68`): `$e007ec` (TOS)
  - VBL (`$70`): `$01822c` (game)
  - Timer C (`$114`): `$e04406` (TOS)
  - IKBD (`$118`): `$018536` (game)
  - Timer B (`$120`): `$01b0d6` (game — HUD/playfield split-screen raster)
  - Timer A (`$134`): `$00bbc2` (game)
  - Sync / Res: `$ff820a = $02` (50 Hz PAL), `$ff8260 = $00` (ST Low)
  - STE Hardware: Blitter `$ff8a3c = $00` (unused), HScroll `$ff8265 = $00` (unused), Linewidth `$ff820f = $00` (unused), DMA Audio `$ff8901 = $00` (unused)

## Top CPU Hotspots

| PC Range | % Total | Cycles (200 VBLs) | Cycles/VBL | Sample Instructions & Likely Role |
|---|---:|---:|---:|---|
| `$0189c4–$0192de` | 47.26% | 10,994,104 | 75,738 | `rol.l d7,d0`, `or.w d0,(a4)+` — Software bitplane-shifted scroll/tile renderer |
| `$019f24–$01a260` | 12.96% | 3,013,760 | 20,762 | `ror.l d7,d0/d1` — Software bitplane-shifted sprite/mask renderer |
| `$014050–$0140d8` | 7.60% | 1,767,292 | 12,175 | `cmp.w (a0),d6`, `adda.l d5,a0`, `dbra d7` — Tile/entity/collision table scan |
| `$013f2a–$013f64` | 5.51% | 1,280,852 | 8,824 | `tst.l $c(a0)`, `adda.l #$14,a0` — Idle / task-wait spin loop |
| `$01414c–$0141e4` | 4.73% | 1,099,648 | 7,575 | `tst.l $216ae.l`, `cmp.l $462.l,d0` — VBL `_frclock` (`$462`) frame-sync wait |
| `$0136bc–$0136d8` | 4.56% | 1,060,628 | 7,307 | `sub.w $1f3ca.l,d0`, `bpl.b` — Camera/coordinate clamp helper |
| `$01b176–$01b3d8` | 3.70% | 861,120 | 5,932 | `cmp.w $1debe.l,d0` — Audio/input/collision update |
| `$013984–$013a26` | 3.31% | 769,016 | 5,298 | `cmpi.l #$df0e,$8(a1)` — Object/task list dispatcher |
| `$01ac70–$01acda` | 1.36% | 315,600 | 2,174 | `ori.w #$700,sr` — IRQ-safe critical section helper |
| `$01a674–$01a79e` | 1.19% | 276,628 | 1,906 | `mulu.w #$10,d2` — Tile/sprite address calculation |

## Hardware & Compatibility Notes (`hwscan.py`)
- **Scan summary**: `hwscan` over `$d200–$1c400` (`57,030 / 61,952` bytes = 92% code coverage) reported **5 warnings, 0 criticals**:
  - `MFP_IRQ` (3 warnings, first `$0185a4`): `MFP_ISRA`/`ISRB` (`$fffa0f/$fffa11`) clears for Timer B and IKBD.
  - `MFP_TIMER` (2 warnings, first `$0182a0`): `MFP_TADR`/`TACR` (`$fffa1f/$fffa19`) writes for Timer A.
- **Falcon YM mirrors (`$ff8804/06`)**: None detected.
- **1 MB RAM**: Fits comfortably in 1 MB (`$d200–$1c400`, `screen_base = $028000`).

## 1 MB STE Improvement Suggestions
1. **Replace Software Scroll (`$0189c4`, 47.26%) with STE Hardware Horizontal Scrolling (`$ff8265` + `$ff820f`) + Blitter**:
   - Nearly half of all CPU cycles (`47.26%`) are spent in `$0189c4–$0192de` doing software `rol.l d7,d0` bit-shifted background/tile rendering.
   - Using STE hardware fine scroll (`$ff8265`) and modulo (`$ff820f`) with a circular/stepped screen buffer eliminates full-playfield software shifting, drawing only newly exposed 16px tile columns via the STE Blitter.
   - *Expected impact*: Reclaims ~35–40% of total CPU, pushing scrolling gameplay cleanly to a locked 50 fps on 1 MB 8 MHz STE.
2. **Offload Sprite Shifting (`$019f24`, 12.96%) to the STE Blitter**:
   - The `ror.l d7,d0/d1` sprite/mask loop (`12.96%`) can use the STE Blitter's hardware skew (`$ff8a3d`) and halftone/logic-op masking.
3. **Add Double-Buffering**:
   - Currently single-buffered (`$028000`); adding a second 32 KB screen buffer and flipping `$ff8201/$ff8203` on VBL eliminates any mid-frame sprite flicker/tearing.
4. **Clean HD / Floppy Packaging**:
   - Strip the Replicants trainer/intro and repackage the standalone FAT files (`BABY-JO.PRG` + `DAT*` + `LEV*`) into a clean 720 KB `.st`/`.msa` and `.vhd` release.
