# Rick Dangerous — 1 MB STE Triage Report

- **Title**: Rick Dangerous
- **Slug**: `rick-dangerous`
- **Loader**: Gamex (`START.TOS` + `GXUT275.PRG` + `RICKD.PCH` + `RICKD.FIC`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS**
- **Tested Scene**: Live Stage 1 (South America cave) gameplay (`gameplay.png`), walking right (`--hold-key Right`) for 200 VBLs.

---

## Boot & Navigation Recipe

1. Gamex displays `Press I for infinite lives / Machine: STE / TOS ver: 1.62 / GAMEX: key F9`.
2. Press `space` to start normal mode (loads cover artwork).
3. Wait 12 seconds for depack/load, then `click:160:100` to advance to the Hall of Fame / Title loop.
4. Wait 7 seconds for the `RICK DANGEROUS` title screen, then hold `Control_R` (Joy 1 fire) for 1 second (`hold:Control_R:1`) to enter Stage 1 live gameplay.

Exact `triage_probe.py` recipe:
```bash
python3 tools/triage_probe.py games/queue/rick-dangerous \
  --steps "wait:8,key:space,wait:12,click:160:100,wait:7,hold:Control_R:1,wait:3" \
  --profile --vbls 200 --hold-key Right
```

---

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)

- **Buffering Mode**: Double-buffered (`$00038d7e–$00038d9a` toggles bit 7 of `$38d2a.l` via `bchg.b #$7` and writes `$ff8201.l`/`$ff8203.l`, alternating between `$078000` and `$070000`). Note: `triage.json` `flips` counter reported `0`, while `prof.txt` confirms 73 page flips in 145.72 effective VBLs.
- **Presented FPS & VBLs/Frame**: **~25.0 FPS** (73 frames / 145.72 effective VBLs = **~2.00 VBLs/frame**).
- **Total Cycles / Frame**: ~319,899 cycles/frame (`23,352,620` total cycles across `145.72` effective VBLs).
- **Idle / VBL-Wait Spin**: **82.46%** (`19,256,228` cycles total across two VBL-wait loops per frame: `11,441,484` cycles [49.00%] at `$00038d56–$00038d66` + `7,814,744` cycles [33.46%] at `$00038d74–$00038d7c`), ~263,784 idle cycles/frame (~1.65 VBLs/frame).
- **Busy Cycles / Frame & Busy VBLs / Frame**: **~56,115 busy cycles/frame** (**~0.35 busy VBLs/frame**).
- **Active Interrupts & Hardware State**:
  - **HBL (`$68`)**: `$e007ec` (TOS default)
  - **VBL (`$70`)**: `$038d38` (increments `$38d72.l` VBL flag, calls YM2149 music/SFX driver `$03484a`)
  - **Timer A (`$134`)**: `$034a60` (YM2149 sound/SFX timer)
  - **IKBD (`$118`)**: `$038ca0`, **Timer C (`$114`)**: `$e04406`, **Timer B (`$120`)**: `$000000` (unused)
  - **STE Hardware**: Blitter unused (`$ff8a3c = $08`), STE DMA audio unused (`$ff8901 = $00`), STE HScroll/LineWidth unused (`$ff820f = $00`, `$ff8265 = $00`), Sync `$ff820a = $fe`, Res `$ff8260 = $00`.

---

## Top CPU Hotspots

| PC Range | % Total Cycles | Cycles / VBL | Likely Role |
|---|---:|---:|---|
| `$038d38–$038d9a` | 82.71% | 132,553 | Dual VBL-wait spin loops (`$038d56` 49.00% + `$038d74` 33.46% = 82.46% idle) + VBL ISR & page flip |
| `$03abbc–$03ad60` | 10.42% | 16,696 | Sprite / tile blitting (`movem.l (a6)+,d0-d3`, `ror.l d6,d0/d4/d5`) |
| `$03a8a8–$03aa4c` | 1.55% | 2,483 | Background restore / block copy (`move.l (a2)+,(a3)+`) |
| `$034fac–$0350e0` | 1.01% | 1,615 | YM2149 music & SFX driver (`$ffff8800`/`$ffff8802` writes) |
| `$03a6ca–$03a88c` | 0.81% | 1,297 | Sprite/entity list & dirty-rect management |
| `$03aa68–$03aa96` | 0.39% | 622 | Sprite draw dispatch |
| `$03aab0–$03ab74` | 0.28% | 445 | Entity/object update & render setup |
| `$03c7ae–$03c80e` | 0.26% | 414 | Tile/map/collision helper |
| `$034cd2–$034dac` | 0.25% | 398 | Sound/music channel sequencer |
| `$03ccb6–$03cd9c` | 0.20% | 325 | Game/player state update |

---

## Hardware & Compatibility Notes (`hwscan.py`)

`hwscan` scanned `$34800–$3e500` (17,350 of 40,192 bytes, 43%):
- **0 `crit`** findings (no `YM_MIRROR` or Falcon-fatal accesses).
- **6 `warn` (`MFP_IRQ`)**: `$034a8a`, `$034aae`, `$034ac6` (`MFP_ISRA`), `$038ce2`, `$038cfe`, `$038d1a` (`MFP_ISRB`).
- **3 `warn` (`MFP_TIMER`)**: `$03492c`, `$034936`, `$034aa2` (`MFP_TACR`/`MFP_TADR` for Timer A audio).
- **1 MB RAM**: Boots and runs smoothly in 1 MB ST-RAM.

---

## 1 MB STE Improvement Suggestions

1. **50 FPS Unlock (Eliminate the Extra VBL Wait — 0.35 Busy VBLs/Frame)**:
   - Because each frame only takes **0.35 VBLs** (~56,115 busy cycles), the engine has **65% of a VBL to spare** at 50 Hz!
   - Currently, the game waits for VBL twice per frame (`$00038d4e` and `$00038d74`), locking it to 25 FPS. Removing the redundant VBL wait (and halving per-frame physics/animation step deltas if physics is tied to frame rate) unlocks **locked 50 FPS** on an 8 MHz 1 MB STE.
2. **Offload Sprite Blitting (`$03abbc`, 10.42%) to STE Blitter (optional)**:
   - Even at 50 FPS, CPU usage would only be ~70% of a VBL (~112k cycles/VBL), leaving ~48k cycles/VBL headroom; using the STE Blitter for `ror.l` sprite shifting and `$03a8a8` background restores would drop busy time below 0.25 VBLs/frame.
3. **STE DMA Audio (Optional)**:
   - Sample/SFX playback or enhanced STE DMA sound effects can be added without affecting the 50 FPS budget.
