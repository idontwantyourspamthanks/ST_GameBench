# Double Dragon — 1 MB STE Triage Report

- **Title**: Double Dragon
- **Slug**: `double-dragon`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, `originals/DOUBLEDR/`, Feb 2014)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS**
- **Tested Scene**: Mission 1 live gameplay (Billy Lee in front of the garage, walking right)

## Boot & Navigation Recipe

1. Cold-boot `C:\RUNME.TOS` on 1 MB STE (TOS 1.62).
2. Wait ~8s for the PP HAGA info screen (`Machine: STE / TOS ver: 1.62, ST RAM: 1 MB`), then press `space`.
3. Wait ~12s on the Double Dragon cover art, then press `space` to advance to the title logo.
4. Wait ~22s for `PRESS 1 OR 2 TO START` to appear, then press `1` for 1-player mode.
5. Wait ~6s to enter Mission 1 live gameplay.

Exact `--steps` recipe:
```
--steps "wait:8,key:space,wait:12,key:space,wait:22,key:1,wait:6" --hold-key Right
```

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)

- **Buffering mode**: Single-buffered (`$ff8201`/`$ff8203` fixed at `$008000`; `0` page flips in 200 VBLs).
- **Presented FPS & VBLs/frame**: N/A via `$ff8201/$ff8203` flip probe (single-buffered; `flips = 0`).
- **Total cycles profiled**: `23,299,352` cycles over `145.39` effective VBLs (`rom_pct = 0.0%`).
- **Idle / VBL-wait spin**: **`7.24%`** (`1,687,784` cycles; `11,609` cycles/VBL) at `$010528–$010554` (`tst.b $21e12.l; bne.b $10528`).
- **Busy VBLs**: **`134.86`** busy VBLs out of `145.39` (`92.76%` CPU utilization — nearly saturated at 8 MHz!).
- **Active interrupts & hardware state**:
  - Screen base: `$008000`, Sync: `$fe` (50 Hz), Res: `$00` (ST Low)
  - STE Linewidth (`$ff820f`): `$00`, STE HScroll (`$ff8265`): `$00`, STE DMA (`$ff8901`): `$00`, Blitter (`$ff8a3c`): `$08` (all STE features unused)
  - HBL (`$68`): `$e007ec` (TOS), VBL (`$70`): `$011a4e`, Timer C (`$114`): `$e04406` (TOS), IKBD (`$118`): `$0118dc`, Timer B (`$120`): `$011db2`, Timer A (`$134`): `$020430`

## Top CPU Hotspots

| PC Range | % Total | Cycles / VBL | Likely Role |
|---|---:|---:|---|
| `$01b0c0–$01b44a` | 57.57% | 92,262 | Playfield / background scroll & tile/screen copy (`move.b $7(a0),(a0)+` byte-stride plane shifts/copies) |
| `$01faf8–$01fc02` | 11.53% | 18,471 | YM/audio or table-driven music/SFX driver (`move.b $1fc2x.l,d2`) |
| `$010528–$010554` | 7.24% | 11,609 | VBL-wait spin loop (`tst.b $21e12.l; bne.b $10528`) |
| `$0147d4–$0148f2` | 6.36% | 10,186 | Software sprite preshift / `ror.l d1,d4–d7` 4-plane shifter |
| `$0150f6–$0151ce` | 3.85% | 6,167 | Sprite/tile blit inner loop (`move.w d1,(a2)+; dbra d7`) |
| `$01420e–$0143e4` | 3.34% | 5,358 | Secondary `ror.l d1,d4–d7` 4-plane sprite shifter |
| `$0125ce–$0126a0` | 2.93% | 4,688 | `move.l (a1)+,(a2)+` block copy (back-buffer / restore strip) |
| `$01f7ca–$01f948` | 1.51% | 2,418 | Audio / game-state `dbra` loop |
| `$01497c–$014a8a` | 0.62% | 992 | Fixed-point / `mulu.w` + `roxl.w` coordinate/table math |

## Hardware & Compatibility Notes (`hwscan.py`)

- `hwscan` scanned `$10200–$20d00` (67% code coverage): **1 critical** + 17 warnings.
- **Critical (`YM_MIRROR`)**: `$020462` executes `movep.l d6, $0(a6)` with `a6 = $ff8800`, hitting the `$ff8804/$ff8806` YM mirrors (causes a bus error on Falcon, fine on ST/STE).
- **Warnings**: MFP Timer A (`$fffa19`/`$fffa1f` + `$134.l`) and Timer B (`$fffa1b`/`$fffa21`) + `MFP_ISRA`/`MFP_ISRB` (`$fffa0f`/`$fffa11`) writes.
- **1 MB RAM**: Boots and runs cleanly in 1 MB ST RAM (`1MB min` per `README.TXT`).
- **STE Hardware**: Completely unused (no Blitter, no STE HScroll, no DMA audio).

## 1 MB STE Improvement Suggestions

1. **Eliminate the 57.57% byte-stride screen scroll/copy (`$01b0c0–$01b44a`) with STE Hardware Scroll + Linewidth (`$ff8265` / `$ff820f`)**:
   - Currently, the game burns ~92,262 cycles/VBL (>57% of the entire 8 MHz CPU) shifting/copying screen bytes in place (`move.b $7(a0),(a0)+`). Using STE hardware fine horizontal scroll (`$ff8265`) and virtual screen stride (`$ff820f`) with a double-buffered/ring-scrolled playfield eliminates almost all full-screen byte shifting, freeing >80,000 cycles/VBL.
2. **Offload 4-plane sprite shifting (`$0147d4`, `$01420e`, ~9.7% CPU) and block copies (`$0125ce`, `$0150f6`) to the STE Blitter (`$ff8a00`)**:
   - The STE Blitter has hardware skew (`$ff8a3d`) and endmasks, replacing the expensive `ror.l d1,d4–d7` software shifters and `move.l`/`move.w` loops.
3. **Add Double Buffering (`$ff8201`/`$ff8203`)**:
   - Currently single-buffered at `$008000`; once Blitter + HScroll free up >50% of the frame budget, double-buffering will eliminate flicker/tearing and lock cleanly to 25 or 50 fps.
4. **Fix Falcon YM mirror (`$020462`)** if cross-machine compatibility is desired (replace `movep.l` on `$ff8800` with two `movep.w` writes).
