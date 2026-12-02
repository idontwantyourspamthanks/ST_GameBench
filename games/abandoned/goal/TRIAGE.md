# Goal! — Triage Report

## 1. Header & Metadata
- **Title**: Goal!
- **Slug**: `goal`
- **Loader / Variant**: Floppy (`Goal! (1993)(Virgin)(M6)[cr Vectronix].st`, 819,200 bytes, in `original/`)
- **1 MB STE (TOS 1.62) Boot Status**: `PASS`
- **Tested Scene**: Live Single Match on the pitch (Aberdeen vs Computer, radar minimap + penalty box + players + HUD `4:52`, running right).

## 2. Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/goal \
  --mode floppy \
  --target "games/queue/goal/original/Goal! (1993)(Virgin)(M6)[cr Vectronix].st" \
  --steps "wait:6,key:space,wait:35,key:Control_R,wait:20,hold:Up:0.5,hold:Left:0.5,key:Control_R,wait:15,hold:Down:0.2,hold:Left:0.2,key:Control_R,wait:4,hold:Down:0.9,hold:Left:0.1,key:Control_R,wait:15,hold:Right:0.2,key:Control_R,wait:6,hold:Control_R:0.5,wait:60" \
  --profile --vbls 200 --hold-key Right
```
- **Notes**: `space` exits the Vectronix cracktro, `Control_R` skips the Dini & Dini logo, `Up+Left` + `Control_R` selects `ENGLISH`, `Down+Left` + `Control_R` selects `SINGLE MATCH`, `Down` + `Control_R` clicks `PLAY`, `Right` + `Control_R` clicks `CONTINUE`, and `hold:Control_R:0.5` starts the match (`~60s` load from floppy).

## 3. VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Single-buffered with beam-chasing (`$ff8201`/`$ff8203` fixed at `$0f8000`; `0` page flips). `$0c847e`, `$0ca1c6`, and `$0d5596` read Timer B `$fffa21.l` to sync drawing to the raster beam.
- **Presented FPS & VBLs/frame**: `0.0 FPS` by `$ff8201`/`$ff8203` flip (`flips: 0`), but `prof.txt` shows per-frame simulation/AI routines (`$0d6130`, `$0d5572`, `$0d3f32`) executing **140–141 times** across `145.65` effective VBLs — **~50 FPS (1 VBL/frame)**!
- **Total Cycles**: `23,341,896` cycles across `145.65` effective VBLs (`160,256` cycles/VBL), `~165,545` cycles/frame (`~1.03` VBLs/frame).
- **ROM / TOS %**: `4.38%` (TOS VBL/IKBD/Timer C overhead).
- **Idle / VBL-wait Spin %**: `0.0%` reported as spin loop (sync is done via Timer B `$fffa21.l` beam-chasing).
- **Busy VBLs**: `145.65` busy VBLs across ~141 frames (~1.03 VBLs/frame).
- **Active Interrupts / Hardware State**:
  - HBL `$68`: `$e007ec` (TOS ROM)
  - VBL `$70`: `$e00802` (TOS ROM)
  - Timer C `$114`: `$e04406` (TOS ROM)
  - IKBD `$118`: `$e03ca0` (TOS ROM)
  - Timer B `$120`: `$0c5be8` (raster/beam-chasing counter)
  - Timer A `$134`: `$0cb74a` (YM2149 `$ff8800` PCM sample/SFX driver, `6.42%` CPU)
  - Sync `$ff820a`: `$02` (50 Hz), Res `$ff8260`: `$00` (ST Low)
  - STE Linewidth `$ff820f`: `$00`, HScroll `$ff8265`: `$00`, DMA `$ff8901`: `$00` (all unused)
  - Blitter `$ff8a3c`: `$85` (enabled in TOS/menu, not driving the main `ror.l` pitch sprite blitter `$0c8c30`)

## 4. Top CPU Hotspots
| PC Range | % Total Cycles | Cycles / VBL | Likely Role (from `prof.txt`) |
|---|---|---|---|
| `$0c8c30–$0c9228` | 12.38% | 19,841 | Software bit-shifted sprite blitter (`ror.l d0,d2`) |
| `$0c847e–$0c885c` | 8.83% | 14,154 | Beam-chasing (`sub.b $fffa21.l,d5`) sprite/pitch draw & erase |
| `$0d411c–$0d4246` | 7.68% | 12,308 | Player movement / physics update (`2,800` calls = 20 players × 140 frames) |
| `$0cb74a–$0cb7d4` | 6.42% | 10,288 | Timer A ISR (`$0cb74a`, 4,661 calls): YM2149 `$ff8800` sample playback |
| `$0d6130–$0d62a0` | 6.27% | 10,053 | Player-to-ball / nearest-player distance squared (`muls.w d2,d2 + muls.w d3,d3`) |
| `$0d6be8–$0d6d06` | 6.03% | 9,669 | AI / passing / marking distance & vector math (`muls.w` + `asr.l #$6`) |
| `$0ca1c6–$0cac80` | 3.91% | 6,271 | Beam-chasing pitch/stripe/minimap update (`sub.b $fffa21.l,d5`) |
| `$0c62c4–$0c6364` | 3.41% | 5,473 | Radar minimap / HUD pixel/word plot (`or.w d3,(a0)`) |
| `$0d5596–$0d5600` | 3.25% | 5,212 | Beam-sync / ball-screen update (`move.b $fffa21.l,d1` + `mulu.w`) |
| `$0c60ca–$0c6190` | 3.20% | 5,123 | Pitch line / clipping / HUD draw |

## 5. Hardware & Compatibility Notes (`hwscan.py`)
- **Code range**: `$c5100–$e6d00` (94% coverage).
- **Findings**: 13 `warn` (`MFP_IRQ` ×6 on `MFP_ISRA`/`IMRA`/`IERA`/`IPRA`; `MFP_TIMER` ×7 configuring Timer A `TACR`/`TADR` and Timer B `TBCR`/`TBDR`), `0 crit`.
- **STE / Falcon compatibility**: Uses Timer A (`$134`) for YM sample playback and Timer B (`$120`, `$fffa21`) for beam-chasing. No Falcon YM mirrors (`$ff8804/06`).
- **1 MB RAM**: Fits in 1 MB RAM (`screen_base` `$0f8000`, code at `$c5100–$e6d00`).

## 6. 1 MB STE Improvement Suggestions
1. **Already 50 FPS**: `Goal!` already hits ~50 FPS (1 VBL/frame) on 1 MB 8 MHz STE via beam-chasing + dirty-rect sprite restore.
2. **STE DMA Audio (`6.42%` CPU savings)**: Offload Timer A (`$0cb74a`) YM2149 sample playback (crowd noise, referee whistle, ball kicks) to STE DMA sound (`$ff8901`) for higher fidelity and zero interrupt overhead.
3. **STE Blitter for `$0c8c30` (`12.38%`)**: The `ror.l` software sprite blitter can be offloaded to the STE Blitter (`SKEW` + `ENDMASK`) if extra headroom is needed for 50 Hz stability during crowded penalty-box scenes.
4. **HD / VHD Conversion**: Since `Goal!` loads match/team data from floppy (~60s per match), converting the Vectronix crack to a standalone HD/VHD release would eliminate the long floppy load times.
