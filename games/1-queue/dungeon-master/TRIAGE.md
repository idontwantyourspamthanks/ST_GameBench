# Dungeon Master — 1 MB STE Triage Report

- **Title**: Dungeon Master (v1.2 English)
- **Slug**: `dungeon-master`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, `originals/DMHAGA/`, Jan 2013)
  - *Note*: `originals/DM_ADMA/` is also present in the queue folder (PP's STE DMA audio variant, `RUNADMA.TOS`/`RUNYM.TOS`, requires **2 MB min**).
- **1 MB STE (TOS 1.62) Boot Status**: **PASS** (`DMHAGA`)
- **Tested Scene**: Hall of Champions (live 3D dungeon view with movement arrows)

## Boot & Navigation Recipe

1. Cold-boot `C:\RUNME.TOS` (`originals/DMHAGA`) on 1 MB STE (TOS 1.62).
2. Wait ~8s for the PP HAGA trainer screen (`Hit H for max health etc. / Hit E for max experiences at start too`), then press `space`.
3. Wait ~10s on the Dungeon Master cover art, then press `space` to advance through the FTL logo.
4. Wait ~20s for the Dungeon Door screen (`ENTER` / `RESUME`) to finish fading in.
5. Click `ENTER` at `(240, 60)`, then wait ~10s to load into the Hall of Champions.

Exact `--steps` recipe:
```
--target originals/DMHAGA --steps "wait:8,key:space,wait:10,key:space,wait:20,click:240:60,wait:10"
```

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)

- **Buffering mode**: Single-buffered (`$ff8201`/`$ff8203` fixed at `$078000`; `0` page flips in 200 VBLs).
- **Presented FPS & VBLs/frame**: N/A via `$ff8201/$ff8203` flip probe (single-buffered, event-driven redraws on step/animation; `flips = 0`).
- **Total cycles profiled**: `23,241,940` cycles over `145.03` effective VBLs (`rom_pct = 0.0%`).
- **Idle / loop overhead**: **`7.81%`** (`1,814,488` cycles; `12,511` cycles/VBL) flagged across `$013386–$013398` and `$0134d0–$0134d8` (actually part of the active decompression/render loop, not a pure VBL-wait).
- **Busy VBLs**: **`133.71`** busy VBLs out of `145.03` (`92.19%` active).
- **Active interrupts & hardware state**:
  - Screen base: `$078000`, Sync: `$fe` (50 Hz), Res: `$00` (ST Low)
  - STE Linewidth (`$ff820f`): `$00`, STE HScroll (`$ff8265`): `$00`, STE DMA (`$ff8901`): `$00`, Blitter (`$ff8a3c`): `$08` (all STE features unused in `DMHAGA`)
  - HBL (`$68`): `$0d0178`, VBL (`$70`): `$00b66c`, Timer C (`$114`): `$0d3c30`, IKBD (`$118`): `$00b568`, Timer B (`$120`): `$00b57e`, Timer A (`$134`): `$00c860`

## Top CPU Hotspots

| PC Range | % Total | Cycles / VBL | Likely Role |
|---|---:|---:|---|
| `$01329e–$01336c` | 26.76% | 42,877 | Tile/viewport 4-plane copy & pixel blit (`movem.w (a0)+,d0-d3`) |
| `$0d01e0–$0d0284` | 8.01% | 12,838 | VBL/frame sync & `movem.l` block save/restore (`cmp.l $466.w,d0`) |
| `$013460–$013470` | 6.58% | 10,540 | Bitplane mask/combine inner loop (`not.w d4; or.w d5,d4`) |
| `$012eae–$012f50` | 6.27% | 10,042 | Byte/palette lookup & texture/font unpack (`move.b (a2,d0.w),(a1)`) |
| `$0134d0–$0134d8` | 5.01% | 8,035 | Planar word store loop (`move.w d0–d3,(a1)+`) |
| `$00b45a–$00b526` | 4.33% | 6,943 | Fast `movem.l` 12-register screen/buffer blit |
| `$00b7fe–$00b83a` | 4.11% | 6,587 | `movem.l` viewport/panel copy |
| `$0d8c50–$0d8ca2` | 3.11% | 4,985 | Context/task switch save (`movem.l d1-d7/a0-a2,-(a5)`) |
| `$0d8cbe–$0d8cf2` | 2.81% | 4,500 | Context/task switch restore (`movem.l (a6)+,d1-d7/a0-a2; rte`) |
| `$013386–$013398` | 2.79% | 4,476 | Inner loop stride advance (`adda.w a4,a1; bra.w $1329e`) |

## Hardware & Compatibility Notes (`hwscan.py`)

- `hwscan` scanned `$2c00–$e0c00` (23% code coverage): **8 critical** (guarded hardware probes) + warnings.
- **Guarded Hardware Probes (`VECTOR $8` bus-error handlers)**:
  - `$0d0922`: `tst.w $8a00.w` (`BLT_HALFTONE0`) wrapped in `$8` bus-error handler to probe for Blitter.
  - `$0d1974–$0d199e`: `RTC_MEGA` (`$fffffc20`) reads/writes wrapped in `$8` bus-error handler.
- **Direct FDC/DMA (`$8604/$8606`)**: `$0d0db4`, `$0d0dd8`, `$0d1048` reference `DMA_MODE`/`DMA_DATA` (part of original game/HAGA loader code).
- **MFP & Vectors**: Installs custom `$68` (HBL), `$70` (VBL), `$14/$28/$88/$b4/$b8`, and MFP Timer B (`$fa1b`/`$fa21`) + Timer A (`$fa0f` ISRA).
- **1 MB RAM & `DM_ADMA` Note**: `DMHAGA` runs cleanly in 1 MB ST RAM (`$002c00–$0e0c00`). `originals/DM_ADMA/` adds STE DMA audio (`FILES/SAM`, `FILES/DSLA`) but requires **2 MB RAM** minimum.

## 1 MB STE Improvement Suggestions

1. **Offload Viewport / Wall Blits (`$01329e–$0134d8`, ~41.1% CPU combined) to the STE Blitter**:
   - Dungeon Master already probes for the Blitter at `$0d0922`, yet `DMHAGA` executes its 4-plane wall/viewport blits and masking (`not.w`/`or.w`/`movem.w`) on the 8 MHz 68000. Using the STE Blitter for masked wall/sprite compositing and `movem.l` buffer copies (`$00b45a`, `$00b7fe`) would cut step-turn latency noticeably.
2. **Backport STE DMA Sound (`DM_ADMA` style) to 1 MB**:
   - `DM_ADMA` requires 2 MB because it preloads `SAM` (97 KB) + `DSLA` (98 KB) alongside the full dungeon data. Streaming or selectively caching only active-level DMA samples in 1 MB STE RAM (or using compressed ADPCM/delta-packed samples) could bring STE DMA audio to 1 MB STE machines without needing 2 MB.
3. **Skip Redundant Viewport Redraws When Idle**:
   - Even while standing still in the Hall of Champions, the engine spent ~92% of cycles in blit/copy and sync loops. Gating viewport redraws on dirty state (step/turn/door/torch flicker) would free CPU for smoother input and audio.
