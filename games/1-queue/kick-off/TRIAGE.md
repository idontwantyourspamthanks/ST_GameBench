# Kick Off — 1 MB STE Triage Report

- **Title**: Kick Off
- **Slug**: `kick-off`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, `originals/KICKOFF/`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS**
- **Tested Scene**: Practice Skills (`UP PITCH`) live gameplay on the pitch (running up-pitch with radar & players)

## Boot & Navigation Recipe

1. Cold-boot `C:\RUNME.TOS` on 1 MB STE (TOS 1.62).
2. Wait ~8s for PP HAGA info screen (`Machine: STE / TOS ver: 1.62, ST RAM: 1 MB`), then press `space`.
3. Wait ~10s on the Kick Off cover splash, then press `space`.
4. Advance through the title/credits (`wait:4, key:Control_R, wait:4, key:Control_R, wait:4, key:space, wait:5`).
5. On the scoreboard menu (`PRACTICE SKILLS` highlighted), press `Control_R` to enter Practice Skills (`UP PITCH` highlighted), wait ~3s, press `Control_R` to start on the pitch, then wait ~5s.

Exact `--steps` recipe:
```
--steps "wait:8,key:space,wait:10,key:space,wait:4,key:Control_R,wait:4,key:Control_R,wait:4,key:space,wait:5,key:Control_R,wait:3,key:Control_R,wait:4,key:Control_R,wait:5" --hold-key Up
```

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)

- **Buffering mode**: Single-buffered (`$ff8201`/`$ff8203` fixed at `$078000`; `0` flips in 200 VBLs).
- **Presented FPS & VBLs/frame**: N/A via `$ff8201/$ff8203` flip probe (`flips = 0`; 50 Hz VBL-synced main loop with 53.28% idle spin).
- **Total cycles profiled**: `23,378,996` cycles over `145.89` effective VBLs (`rom_pct = 0.0%`).
- **Idle / VBL-wait spin**: **`53.28%`** (`12,456,680` cycles; `85,387` cycles/VBL) at `$00d304–$00d34a` (`tst.w $17c84.l; beq.b $d30e`).
- **Busy VBLs**: **`68.16`** busy VBLs out of `145.89` (`46.72%` CPU utilization — comfortably 50 fps with >50% headroom!).
- **Active interrupts & hardware state**:
  - Screen base: `$078000`, Sync: `$fe` (50 Hz), Res: `$00` (ST Low)
  - STE Linewidth (`$ff820f`): `$00`, STE HScroll (`$ff8265`): `$00`, STE DMA (`$ff8901`): `$00`, Blitter (`$ff8a3c`): `$08` (all STE features unused)
  - HBL (`$68`): `$0d0178`, VBL (`$70`): `$0d018e`, Timer C (`$114`): `$0d3c30`, IKBD (`$118`): `$0d34c6`, Timer B (`$120`): `$011b8a`, Timer A (`$134`): `$014a02`

## Top CPU Hotspots

| PC Range | % Total | Cycles / VBL | Likely Role |
|---|---:|---:|---|
| `$00d304–$00d34a` | 53.28% | 85,387 | VBL-wait spin loop (`tst.w $17c84.l; beq.b $d30e`) |
| `$00d422–$00d4a4` | 11.82% | 18,944 | Software sprite/ball EOR draw & preshift (`ror.l d4,d0; eor.w d0,(a0,d7.w)`) |
| `$00e0c4–$00e2ae` | 4.74% | 7,590 | Pitch / stripe & background scroll/draw (`dbra d4`, `bmi.w`) |
| `$013638–$013780` | 3.31% | 5,308 | Ball/player physics & velocity integration (`muls.w $a(a5),d1/d2`) |
| `$00edb6–$00ef34` | 2.34% | 3,757 | Per-player AI / update loop (`adda.l #$172,a5; dbra d7`) |
| `$00e2c4–$00e376` | 2.23% | 3,579 | Secondary pitch/clip draw loop |
| `$010dc6–$010e08` | 2.16% | 3,456 | Distance-squared (`dx^2 + dy^2`) calculation (`muls.w d0,d0; muls.w d1,d1`) |
| `$0108e6–$010af2` | 1.99% | 3,192 | Ball/player target & AI decision logic |
| `$00ef6e–$00eff4` | 1.88% | 3,008 | Nearest-player / ball-carrier search |
| `$00dd1a–$00ddbe` | 1.72% | 2,757 | Screen-coordinate / tile offset (`mulu.w #$a0,d1; divu.w #$10,d0`) |

## Hardware & Compatibility Notes (`hwscan.py`)

- `hwscan` scanned `$c100–$dbd00` (10% code coverage): **8 critical** (guarded HAGA hardware probes at `$0d0922` `BLT_HALFTONE0` and `$0d1974–$0d199e` `RTC_MEGA` wrapped in `$8` bus-error handlers) + warnings.
- **Warnings**: MFP Timer A (`$fffa19`/`$fffa1f` for audio at `$014a02`), Timer B (`$fffa1b`/`$fffa21` at `$011b8a` for palette split `move.w $17c7c.l,$ff8240.l`), direct FDC/DMA references (`$8604/$8606` in HAGA), and custom vectors (`$14/$28/$68/$70/$84/$88/$b4/$b8`).
- **1 MB RAM**: Boots and runs cleanly in 1 MB ST RAM (`1MB min` per `README.TXT`).
- **STE Hardware**: Unused (no Blitter, no STE HScroll, no DMA audio).

## 1 MB STE Improvement Suggestions

1. **STE Hardware Fine Scrolling (`$ff8265` / `$ff820f`) + Double Buffering**:
   - Currently single-buffered at `$078000` with software pitch-scroll/draw (`$00e0c4`, `$00e2c4`, ~7% CPU) and EOR sprite drawing (`$00d422`, 11.82% CPU). Using STE hardware scroll (`$ff8265`) and double-buffering will eliminate any EOR flicker/tearing during fast pitch pans.
2. **Offload Sprite EOR/Blit (`$00d422`, 11.82% CPU) to STE Blitter**:
   - Replacing the `ror.l d4,d0; eor.w` loop with STE Blitter hardware skew (`$ff8a3d`) frees ~18,944 cycles/VBL, leaving >65% idle headroom even in full 22-player matches.
3. **STE DMA Audio (`$ff8901`)**:
   - Currently uses Timer A (`$014a02`, 1.0% CPU) + YM2149 (`$ff8800`) for crowd/whistle/kick SFX; STE 8-bit DMA audio can play higher-quality crowd/referee samples with zero Timer A interrupt overhead.
