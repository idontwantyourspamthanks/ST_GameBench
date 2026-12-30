# Mad Professor Mariarti — 1 MB STE Triage Report

- **Title**: Mad Professor Mariarti
- **Slug**: `mad-professor-mariarti`
- **Loader**: Original Krisalis copy-protected floppy (`original/mad_professor_mariarti_krisalis.zip` -> `work/orig_stx/mad_professor_mariarti_krisalis.stx`).
  - *Note on Medway Boys file pack (`PROF.PRG`)*: Under TOS 1.62 GEMDOS auto-boot on 1 MB STE, `PROF.PRG` is loaded at `$12476` and then loads/depacks `PROF0` (`333,758` B) to `$10404`, overwriting itself mid-depack (`Address Error reading $1275d, PC=$126fc`). Use the original `.stx` for baseline profiling (or relocate the loader when building a clean HD/VHD patch).
- **1 MB STE (TOS 1.62) Boot Status**: **PASS** (`RGB 50 Hz`, ST Low)
- **Tested Scenes**:
  1. **Primary (Active Gameplay)**: `SPACEROCKET DEVELOPMENT` (Room 1 — player walking right, 2 flying enemies, collectible coin, animated tiles, and HUD beaker animation)
  2. **Baseline (Door Hub)**: Level-selection door hub (1 player sprite + animated tiles, no enemies)

## Boot & Navigation Recipe

Keyboard controls (from `$0020d4` / Medway `PROF0` `$124f4`): `Z` = left (`$2c`), `X` = right (`$2d`), `P` = up/jump (`$19`), `L` = down (`$26`), `Space` = fire (`$39`), plus Joystick Port 1 (`$10651`).

1. Cold-boot `mad_professor_mariarti_krisalis.stx` on 1 MB STE (TOS 1.62).
2. Wait ~32s for the title screen and animated `MAD` letters to finish.
3. Press `space` to enter the door-selection hub, wait ~8s.
4. Hold `z` for `2.45s` to walk left to the center of the bottom-middle alien door.
5. Hold `p` for `0.4s` to jump into the door and wait ~10s for `SPACEROCKET DEVELOPMENT` to load.

Exact `--steps` recipe:
```
--mode floppy --target work/orig_stx/mad_professor_mariarti_krisalis.stx \
--steps "wait:32,key:space,wait:8,hold:z:2.45,hold:p:0.4,wait:10" \
--profile --vbls 200 --hold-key x
```

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)

- **Buffering mode**: **Double-buffered** at `$051400` (`buf1`) and `$059200` (`buf2`), spaced `$7e00` (`32,256`) B apart.
  - Flip occurs via `move.l d0,$ff8200.l` inside **Timer B phase 2** (`$002d24`), armed by `$00b59a` (`move.l d1,$2d00.l`).
  - *Probe note*: `triage_probe.py`'s `measure_flips` returned `0` because the game writes `$ff8200.l` as a longword; live RAM dumps confirm `$051400` (hub) vs `$059200` (Room 1), and the main-loop flip routine at `$00b56c` ran **73 times** in both 145-VBL profiles.
- **Presented FPS & VBLs/frame**: **25.0 fps locked** (`1.99–2.00` VBLs/frame). `$00b5b0` hard-caps the loop to `2` VBLs (`move.w #$2,d0`; drops to `1` only if `$ea(a6) != 0`, which stays `0`).

### Spin vs. True Busy Breakdown

`triage_probe.py` reported `idle_pct = 0.0%` because the sync loop at `$00b56c–$00b5ce` uses two separate waits (`tst.w $1a8(a6); bne.b` and `move.w $1a6(a6),d1; cmp.w d0,d1; bcs.b`). Parsing `prof.txt` directly separates both waits from real CPU work:

| Metric | Door Hub (`prof_active.txt`) | Room 1 Active (`prof_room1.txt`) |
|---|---:|---:|
| Total cycles profiled | `23,301,444` (`145.40` VBLs) | `23,234,440` (`144.98` VBLs) |
| Frame count (`$b56c` calls) | `73` (`1.99` VBLs/frame) | `73` (`1.99` VBLs/frame) |
| Wait #1 (`$b5a6` flip-complete spin) | `7,371,204` (`31.63%`) | `1,496,180` (`6.44%`) |
| Wait #2 (`$b5be` 2-VBL cap spin) | `8,864,412` (`38.04%`) | `8,717,968` (`37.52%`) |
| **Total idle / sync wait** | **`69.68%`** | **`43.96%`** |
| **True busy cycles** | **`7,065,828` (`30.32%`)** | **`13,020,292` (`56.04%`)** |
| **True busy cycles / VBL** | `48,595` | `89,805` |
| **True busy cycles / game frame** | `97,191` (`60.6%` of 1 VBL) | **`178,360` (`111.3%` of 1 VBL / `55.6%` of 2 VBLs)** |
| ROM % | `0.0%` | `0.0%` |

### Active Interrupts & Hardware State (Room 1)

- Screen base: `$059200` (alternates with `$051400`), Sync: `$02` (50 Hz PAL), Res: `$00` (ST Low)
- STE Linewidth (`$ff820f`): `$00`, STE HScroll (`$ff8265`): `$00`, STE DMA (`$ff8901`): `$00`, Blitter (`$ff8a3c`): `$00` (all STE hardware unused)
- HBL (`$68`): `$e007ec` (TOS), VBL (`$70`): `$002356`, Timer C (`$114`): `$e04406` (TOS), IKBD (`$118`): `$000550`, Timer B (`$120`): `$002d04`, Timer A (`$134`): `$000000`
- Display split: playfield occupies ST scanlines **`0..143`** (144 lines), followed by a **1-line black gap at scanline `144`**, then the bottom HUD on **`145..199`** (55 lines). Timer B fires at `$96` (`150`) to load HUD palette `$002dca` and restore the player's saved background (`bsr.w $29ce`), then re-arms `+$18` (`24` lines) to flip `$ff8200.l`.

## Top CPU Hotspots — Room 1 Active Gameplay (`SPACEROCKET DEVELOPMENT`)

| PC Range | % Total | Cycles / VBL | Role |
|---|---:|---:|---|
| `$00b56c–$00b5ce` | 44.05% | 70,590 | Frame flip & sync wait (`$b5a6` flip-wait `6.44%` + `$b5be` 2-VBL cap `37.52%`) |
| `$000a7c–$000b9a` | 25.08% | 40,192 | Primary un-preshifted masked sprite draw (CPU `lsr.l`/`lsl.w` barrel shift + RMW) |
| `$00224a–$00230a` | 5.83% | 9,339 | Enemy background save/restore (`movem.l d0-d5` to/from `$4323a`/`$44a3a`) |
| `$002998–$0029fa` | 5.81% | 9,309 | Player background save/restore (`movem.l d0-d5`; restore runs inside Timer B!) |
| `$00b6ec–$00b820` | 4.16% | 6,668 | Animated tile updater (checks 6-byte tile cell flags `+$4`/`+$5`) |
| `$000c48–$000d7e` | 3.70% | 5,927 | Secondary un-preshifted masked sprite draw (coins/shots/effects) |
| `$00b494–$00b544` | 0.97% | 1,560 | Animated HUD beaker/bubble drawn to both buffers (`+$6700`) |
| `$007532–$007680` | 0.80% | 1,287 | YM2149 audio register/SFX driver |
| `$000db8–$000e5c` | 0.79% | 1,259 | Sprite/object draw helper |
| `$00137a–$0013d6` | 0.67% | 1,078 | Object/entity loop helper |
| `$0023c8–$002548` | 0.62% | 990 | VBL ISR (`$70`) setup/dispatch + collision (`bsr.w $42d2`, `$5c5c`, `$297c`) |
| `$002d04–$002da8` | 0.61% | 976 | Timer B ISR (`$120`) HUD palette swap + flip |
| `$002ef4–$002f1c` | 0.48% | 763 | Short `dbra` loop |
| `$00775e–$0077de` | 0.46% | 740 | YM2149 music sequencer step |
| `$00b354–$00b44e` | 0.41% | 650 | Division/timing helper |

*Door Hub baseline note*: With only 1 sprite and no enemies, `$000ab8` dropped to `13.92%` (`22,308` c/VBL), `$00224a` was absent, and `$002998` stayed `5.81%` (`9,313` c/VBL).

## Hardware & Compatibility Notes (`hwscan.py`)

- `hwscan` scanned `$900–$c900` (50% code coverage): **0 critical**, 17 warnings (all standard MFP Timer B `$fa1b/$fa21`, `$fa07/$fa13`, and `$120.w`).
- **RAM footprint**: Double-buffered screens end at `$061000` (`388 KB`), leaving **`~636 KB` free on a 1 MB STE** (and fitting comfortably in 512 KB ST).
- **STE Hardware**: Completely unused (no Blitter, no HScroll, no linewidth, no DMA audio).
