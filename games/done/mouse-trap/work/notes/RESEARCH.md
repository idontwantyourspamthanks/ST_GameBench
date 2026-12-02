# Mouse Trap: research notes

Addresses are TEXT offsets of `MOUSE.PRG` (33,169 B: TEXT `$7e9a` = 32,410 B, no DATA/BSS, 654 relocations, all pointing inside TEXT). The program sets its path to `\AUTO\` (`$0`: `Dsetpath`) and loads every data file from there. Level format: [LEVEL_FORMAT.md](LEVEL_FORMAT.md).

## Memory map (fixed addresses in the code) [code]

| Address | Use |
|---|---|
| `$38200` | `MOUSE.PI1` (title) file buffer; picture at `$38222` |
| `$40000` | `SCRENS1.BIN`, 48 × 512 B |
| `$45000` | Screen 40 (title/demo screen) |
| `$48000` | 16×16 blocks cut from `MCHARS.PI1`: font, then tiles (`$2674`), then sprites |
| `$6c000` | Sprite background save buffers (`$3b16`) |
| `$70000` / `$78000` | The two screen buffers (they differ only in `$ff8203`) |

The code holds 26 of these constants directly. The program has to end before `$38200`. TOS loads it at a different address on each machine (Hatari, GEMDOS drive: ST `$aa56`, STE `$aa9a`, Mega STE `$ceba`, TT `$e904`, Falcon `$fc6c`); the build checks the program size against a `$10000` load address plus a margin (about 126 KB left for patch code). New big buffers (64×48 levels, scroll buffers, editor) go above `$80000`.

## Main loop and frame timing [code, verified]
- Game frame `$152e`: about 15 subsystem calls, then the flip `$1bbe`. The flip writes `$ff8203`/`$ff8201` directly, then waits at `$1e6c`.
- **Frame wait `$1e6c`:** spins until bit 1 of the VBL counter `$18c` is set (counter ≥ 2), then clears it. So a frame is 2 VBLs: **25 fps**. Quirk: a frame that overran into VBL 4–5 would wait until VBL 6.
- VBL handler `$182`: increments `$18c`, then the YM sound code at `$6222`.

## Frame budget [verified]
Hatari, STE, TOS 1.62, 1 MB, 8 MHz, level 39. Frame rate counted on `($ff8203).b` flips; CPU time from the profiler over 6 × 100-VBL windows of play without a death:

| Measurement | Result |
|---|---|
| fps standing / running | 25.0 (2.0 VBLs per frame) |
| fps attract mode | 23.6 (pauses between levels) |
| VBL wait `$1e6c` | 50.8 % |
| Software sprite routine `$3ab6` + shifter `$3cbc` | 39.7 % |
| Everything else (logic, enemies `$a46`, collision, sound `$6222`…, TOS) | ~9.5 % (enemies < 1 %, sound ~1 %) |

So the real work is about 1 VBL per frame, 80 % of it sprite drawing. `$3ab6` is a general software blitter: modes in `d4` (clip `$4d16`, shift `$3cbc`, …), save-under to `$6c000`, then a copy routine from the table `$4de2`. Sprites are shifted while drawing (`ror.l d1` per word, no pre-shifted copies). Tiles are drawn once per level (`$19d2`).

The life-lost sequence (`$1678`) busy-waits with `$2f0` (`dbra` delay, `$c000` × 8) around its flips. It is not part of normal frames.

## 50 Hz (step 3) [verified]

The patch picks a speed once at start-up (`init`, from the first frame wait):

| Machine | Mode | Why |
|---|---|---|
| STE, Mega STE, Falcon (and a Mega ST: blitter, untested) | **50 Hz** | blitter |
| TT | **50 Hz** | 68030 (`_CPU` cookie ≥ 20), no blitter: CPU sprite shift |
| Plain ST | **25 Hz**: the original game, unchanged | no blitter, 68000: the original sprite code can't reach 50 |

- **Ticks** come from the VBL on a 50 Hz display, and from the 200 Hz timer (`$4ba`) on any other refresh (60 Hz Mega STE/TT/Falcon VGA, 70 Hz), measured at start-up (8 VBLs: 32 timer ticks at 50 Hz). The game speed never depends on the display.
- **Waits:** the game frame waits 1 tick in 50 Hz mode (hooks 0 and 1). Every other flip (life lost, level end, the busy-waits) keeps its original 2 ticks.
- **Halved per-frame steps** (`SPEED_PATCHES` in `tools/build_mousetrap.py`, written into the code at start-up in 50 Hz mode; only the changed bytes, never a relocated address):
  - walk ±2 → ±1 px, without the `andi.w #$fffe` that kept x even (`$2b4`), so the mouse walks in 1 px steps;
  - the jump table: frames per step 3 → 6 (spring 5 → 10) and dy per frame halved exactly through the fraction table at `$7b4` (the game already adds it with `addx`);
  - fuse step 16 → 32 frames, its spark redraw every 4 → 8; level-exit animation 8/5 → 16/10 frames; attract mode 256 → 512 frames per level; the faller's restart speed `$0280` → `$0180`.
- **Enemies** are converted as they are loaded (hook 5): animation delay d → 2d+1; an even dx/dy is halved, an odd one keeps its size and its rate is halved (`0` and `$ff` mean every frame → `$80`). `SCRENS1.BIN` itself stays in the original units.
- **On `parity`** (every second game frame): the mouse walk-cycle step (hook 2) and the crumbling-platform step (hook 3).
- **Sprite pre-shift on the blitter** (hook 4, `$3cbc`): each plane is shifted in one blitter pass (skew, first-word endmask) instead of a `ror.l` per word. Checked against the CPU algorithm in Hatari: 8 of 8 captured calls byte-identical (shifts 0, 12, 14; 52–128 groups).
- **Sprite routines 0–4 on the blitter** (hooks 6–10, entries of the routine table `$4de2`): copy, copy + save, restore, EOR, and masked + save (per plane: screen AND NOT T, OR sprite, T = the sprite's non-transparent pixels). The CPU mask build `$4cec` is skipped unless the CPU routine 4 will read it (hook 11; modes `$0707`/`$0504` built a mask nobody used). The left-border colour-12 line `$191a` is two blitter passes (hook 12). Routine 7 (behind) stays on the CPU: a blitter version needs 17 passes and was slower (route test median 77 % vs 71 % of a VBL). Routine 6 (the mouse, pixel death test) stays on the CPU.

**Flicker when falling (fixed).** With 1-VBL frames, a frame that ran past a VBL reached the flip with the VBL counter already at 1, so the wait returned at once and the next frame was drawn into the screen still being shown (the new screen address is only taken at the next VBL). Found on level 39 along the route left, onto the flower, off it, over the ledge: 6 such frames in 218, with the mouse at the left wall. The frame wait now always waits for a VBL after the flip (hook 0); an overrun frame now costs one dropped frame, never a torn one. Confirmed by the user on an STE.

**Frame load** (cycles from the VBL to the flip, attract mode, mouse standing): median / max of 100 frames per level, % of a VBL.

| Level | Blitter routines (before) | + direct-skew masks | + clean background |
|---|---|---|---|
| 30 | 80 / 96 | 69 / 84 | 64 / 77 |
| 34 | 79 / 95 | 80 / 93 | 73 / 86 |
| 4 | 75 / 90 | 75 / 88 | 70 / 84 |
| 13 (rope: keeps saves) | 72 / 87 | 73 / 87 | 73 / 86 |
| 39 | — | 68 / 83 | 65 / 79 |

The lightest levels sit near 25–45 / 40–60. Along the route on level 39 with the mouse moving (left wall, the crumbling floor): median 71 → 68, 90th percentile 83 → 80, no overruns.

**Sprite-engine speed-up** (blitter machines only; the CPU paths are the original):
- **Start-up masks + direct skew** (`build_masks`, hooks 4/9/10): one mask word per 16 px sprite group (OR of its 4 planes) is built once for all 191 frames, mirroring the sprite data at ¼ size (`mask = mask_buf + (sprite − spr_base) / 4`, also valid for clipped sprites). For routines 3 (EOR) and 4 (masked) the pre-shift pass is skipped; each plane pass shifts on the fly (skew, first-word endmask `$ffff >> s`; the dropped bits come from the previous blit and are transparent in the original). Routine 4 goes from 4 shift + 4 mask + 8 draw passes to 8.
- **Clean background** (hooks 13–16, 19, 20): a copy of the bare level (`clean_bg`, 32000 B) is taken after the level is built, and every later tile (cheese, crumbling, exit) is EOR'd into it too. Restore (routine 2) copies the rectangle from `clean_bg`; routines 1 and 4 skip their save pass and routines 6 and 7 run copies of the CPU loops without their save writes. This works because all sprites are restored (`$1720`) before any is drawn again (`$170e`), with two rules (both found in play by the user, after the first version):
  - **`clean_bg` takes a tile change when the second screen does.** A tile is drawn into the current screen at once and queued for the other screen, which replays it next frame after its own restores. If `clean_bg` takes the change at once, a restore in the other screen over that tile copies the new state and the replay then EORs the change in a second time. On level 37 the mouse standing on a crumbling platform did this: pieces of the tile were left behind, in colours that kill. Now `clean_bg` is updated at the replay (hook 19).
  - **Objects restored another way go first** (hook 20): EOR sprites (the ball on level 38, sparks) and copy-restored ones (crushers) are restored in their original order, then the `clean_bg` copies. An EOR sprite undoes itself only on the pixels it was drawn on. When the mouse's rectangle was copied from `clean_bg` first, the ball EOR'd bare background and left a trail of ball pieces.
  - Checked: on level 37 after crumbling both platforms under the mouse, and on level 38 with the mouse next to the ball, both screens equal `clean_bg` after the restores (apart from a cheese collected between dumps).
  - Levels with a swinging rope (type `$18`) keep the saves: its EOR line is drawn between the restores and the draws.
- **Left-border line deferred**: `$191a` re-draws 200 lines after every tile in column 0. Inside the pickups/crumbling step it now runs once at the end (and once into `clean_bg`, before the next restore). Setting the line's pixels to colour 12 commutes with the EOR'd tiles, so the pixels are the same. A crumbling floor against the left wall cost 2–4 of these per frame (up to 12 % of a VBL each frame pair).
- **Checked**: attract-mode frames of levels 30, 34, 4, 13, 39, 1, 9, 20 (both buffers, 3 points each) byte-identical between the blitter paths and the CPU paths. The CPU run is switched at the same game frame by breakpoints keyed on game state (level, attract countdown), so both runs have the same history.
- What remains on a heavy frame (route, level 39): the sprite draws ~40 % (routine 7 behind-draw on the CPU the largest part), restores ~17 %, fuse spark redraw 12 % every 8th frame (4 EOR draws of a 32×16 sprite in both screens: mostly per-sprite overhead).

**Physics check** (Hatari STE, level 39, watching the mouse's position): a jump rises 24 px in 50 Hz mode and in the original; walking moves 1 px per frame (original: 2 px every 2 VBLs), the same speed. On a plain ST (25 Hz mode) both match the original exactly.

**Frame-rate gate** (`tools/bench.py`, every level in the attract mode, mouse immortal, game frames per window):

| Machine (Hatari) | Display | Levels | Result |
|---|---|---|---|
| STE 1 MB, TOS 1.62 | 50 Hz | 0–39 | **50.00 fps, 100 frames in every 100 VBLs** |
| Mega STE 16 MHz, TOS 2.06 | 60 Hz (timer ticks) | 0–39 | 50 game frames/s (99–100 per 120 VBLs) |
| TT 32 MHz, TOS 3.06 | 60 Hz (timer ticks) | 0–39 | 50 game frames/s |
| Falcon 16 MHz, TOS 4.04 | 50 Hz | 0–39 | 50 game frames/s (99–100 per 100 VBLs; 85–90 % idle) |
| ST 1 MB, TOS 1.04 | 50 Hz | 0–39 | 25 Hz mode: 25.00 |

The one-frame tolerance in the gate is window phase, not load [INFERENCE: 85–90 % idle on the Falcon levels that showed 99; on 60 Hz displays a 50 Hz tick drifts against the VBL-aligned window]. Levels that are really too slow miss many frames per window (before the blitter shift: 37–45 fps on levels 30–38).

Before the blitter shift, with only the 1-tick wait and the halved speeds, STE levels ran at 37–50 fps; level 34 spent 39 % in the shift, 27 % in the behind-draw (routine 7), 13 % in restore.

- **The STE can't scroll the playfield and keep the right panel still:** hardware scrolling moves whole lines. So the panel is redrawn with the blitter when the camera moves (step 5).

## Scrolling (step 5) [5a done; 5b display engine and 15 enemies verified in Hatari; scrolling load budget open]

**5a (done): 64 × 48 collision map.** `coll_map` (patch BSS) replaces the 16 × 12 map at `$1e82`: index `row * 64 + col`, a guard cell (always 0) for positions outside the level. Every position → cell lookup goes through `$570` (hook 21); cell → pixels at `$19f8`/`$1000` (hook 22 + static patches), one row up in the side test `$8f2`, the exit search `$f6e`, and the map's address in the crumbling/pickup code (written by `init`). The map builder (hook 23) reads the level's cells directly. Frames are identical to the previous build at the same game states (8 levels).

**What the code already does for a camera** [code]: world objects are drawn with the clip flag (mode bit 8); the clip (`$4d16`) works in world coordinates against `$4dd2`–`$4dd8` (y `$3ff`–`$4bd`, x `$400`–`$500`) and then subtracted `$4dda`/`$4ddc` (`$400`/`$3ff`) to get screen coordinates. Unclipped draws (tiles `$19de`, score `$232c` at 80,185, lives, fuse) use screen coordinates. `$4dda`/`$4ddc` are also the world origin in the collision lookup (`$55c`) and the rope, so the clip now subtracts its own xmin/ymin (static patch at `$4db8`/`$4dbe`; equal values on a fixed screen) and a scrolling level moves only the clip window.

**5b display (1 MB STE / Mega STE: `_VDO` cookie STE video, `phystop` ≥ 1 MB, blitter):** a level with flag bit 0 scrolls. Tested with `tools/mtl.py scrolltest` (level 39 tiled 2 × 2, 32 × 24 cells, played first).
- Two ring buffers in RAM above `$80000`, one per screen: line stride `LS = (W + 5) × 8` bytes (the whole level width plus the panel and the fine-scroll group), `2R` lines with `R = 216` (27 bands of 8 lines). World line `y` lives at ring line `y mod R` and again at `+R`, so the window is contiguous wherever it starts. 64 columns: 552 × 432 = 238 KB per buffer.
- Window base `= ring + (camY mod R) × LS + (camX >> 4) × 8`; `$ff8265` = `camX & 15`; `$ff820f` = `(LS − 160) / 2 − (hscroll ? 4 : 0)`. Base at the flip (hook 27, taken at the VBL); hscroll and line offset in the VBL interrupt (hook 26).
- **The original screens keep the HUD:** on scrolling levels `$70000`/`$78000` hold only the score strip and the panel, drawn there by the original code (unclipped draws). The playfield (184 lines) is the window; window lines 184–199 get the HUD strip.
- **HUD strip and panel** are blitted from the original screen into the window (shifted by the fine scroll; the panel's first group keeps the playfield pixels with an end mask) when that screen's camera moved since the last blit, when a sprite reached the panel's columns, or when the original screen's HUD was drawn on (unclipped draws, the fuse pixel `$d64`, hook 29). About 4,300 words: ~20 % of a frame, only on those frames. A Timer B split for the HUD was tried first and dropped: HOG-mode blits delay the interrupt, and the strip landed at random horizontal offsets.
- **Background:** drawn in 8-line bands straight from the map (clear, then each tile part EOR'd as the original draws them, including crumbling tiles shifted down by 15 − count, the opened exit, the left border line at world x = 0), into both copies of the ring. Each ring keeps its camera, valid bands and valid columns `[lo, c + 17)`. Bands are filled as the camera moves vertically, columns as it moves horizontally. When the panel moves, the column it half covered (`c + 16`) is redrawn in the old window lines (`repair_col`). Window lines under the HUD strip invalidate their bands; a band only partly under it is redrawn when its covered lines come into view. Fills run after the tile-queue replay (`$1a50`) so a replayed tile change never lands on a band already drawn from the new map.
- **Sprites:** saves (no clean background). `$4e02` addresses clipped draws in the window with stride `LS` (`$3b28` line skip, hooks 24/25); restores use the camera the ring was drawn with.
- **Tile changes** (crumbling, cheese, exit) are drawn into the ring at world positions, valid bands only (hooks 14/19).
- **Life lost / level end** (`$1ba4` copies the screen to the other): the ring and its state are copied too (hook 28).
- **Camera:** follows the mouse with a dead zone (x 96–160, y 64–120 of the view), clamped to the level.
- **Checked:** ring background against a Python render of the world (EOR'd tiles) after horizontal and vertical camera moves: identical apart from the crushers (restored by redrawing, as the original) and collected cheese; screenshots after teleports in all four quarters; life lost and restart; Mega STE. Flat levels: frames identical to the previous build at the same game states (8 levels).
- **Load** (`scrolltest`, walking with the camera moving): the original 4 enemies: median 47 %, 216 game frames in 220 VBLs. With 9 enemies (the two big "behind" logos twice) the frame runs over a VBL (33 fps): scrolling costs the clean-background saving plus the panel/HUD blits, so scrolling levels need a lighter enemy load than the heaviest flat levels. Open: a load budget for scrolling levels (editor), and cheaper fills.
- **Enemy limit 15** (was 9): the object table (`$1fc2` + 10 slots, code after it at `$2246`) moved into the patch with 16 slots; the build points every relocated address in the range there (hook table entry 30 holds the table's address) and copies the original contents. The level record buffer holds 15 records (`$106 + 15 × 24`; 512 bytes overflowed into the map with 12). Checked: 10, 12 and 15 enemies on a fixed level and 15 on the scrolling test level; flat levels unchanged.
- **Not on scrolling levels:** the swinging rope (its line is drawn in screen coordinates into the original buffer). The TT (no hardware scroll), the Falcon (its video doesn't take the STE line offset: garbage in a test program) and a plain ST play scrolling levels as their top-left screen.

## Hook sites

| Site | Original | Purpose | Status |
|---|---|---|---|
| `$1e6c` | `btst.b #1,$18d` / `beq` / `clr.w $18c` | Frame wait: 1 or 2 ticks, VBL or timer | hook 0 |
| `$1534` | `clr.w $4de0` / `bsr $1bbe` | Game-frame flip: 1-tick wait, `parity` | hook 1 |
| `$092e` | `addq.b #1,$9a9` | Walk-cycle step on `parity` | hook 2 |
| `$1566` | `bsr $f10` / `bsr $9ac` | Crumbling step on `parity` | hook 3 |
| `$11a0` | `move.l a0,$518` (end of the enemy loader) | 50 Hz enemy speeds | hook 5 |
| `$3cbc`, `$4de2` (routines 0–4, 6, 7), `$4cec`, `$192e` | sprite routine | Blitter shift, draw/save/restore, mask skip, border line; save-less CPU routines 6/7 on clean levels | hooks 4, 6–12, 15, 16 |
| `$151c` | `bsr $1092` / `bsr $170e` (level loader) | Take the clean background | hook 13 |
| `$1a46` | `bsr $3ab6` / `bsr $191a` (tile draw) | Deferred border | hook 14 |
| `$1a70` | `bsr $3ab6` / `subq.w #1,$1a88` (tile replay) | Tile into `clean_bg` at the replay | hook 19 |
| `$1720` | restore loop | EOR/copy restores before `clean_bg` copies | hook 20 |
| `$00c4` | `bsr $2fec` (load `SCRENS1.BIN`) | Also load `LEVELS.MTL` | hook 17 |
| `$1506` | `$40000 + n<<9` → `$518` | Level record from `LEVELS.MTL` (`LEVEL_FORMAT.md`) | hook 18 |
| `$1958`, `$1130` | level loaders | 64×48 maps, more enemies | planned (step 5) |
| `$578`, `$9fc`, `$f24`, `$f72`, `$1998` | collision map `$1e82` | 64×48 collision | planned |
| `$6222` | VBL sound | DMA sound | planned |

Every hook is written by `tools/build_mousetrap.py` only after checking the original bytes there, and the relocations inside the overwritten bytes are removed.

## Input [verified]
In Hatari, Space only reaches the game when sent through the window (`h.key('space')`). The emulator's `keypress` event is ignored. The game reads ASCII from `$7c64` (`$1c00`).

## Sprite routine `$3ab6` [code]
Inputs: d0/d1 position, d2/d3 width−1/height−1, d4 mode, d5 group count (frame table +4), a1 graphic, a2 object slot (save area `$6c000 + slot*1024 + buffer*16`). The mode word is `flags<<8 | routine`: flag bit 0 = clip and world→screen (`$4d16`), bit 1 = pre-shift (`$3cbc`), bit 2 = build a mask (`$4cec`, for routine 4). Routines (table `$4de2`): 0 copy, 1 copy + save, 2 restore, 3 EOR, 4 masked + save, 5 grab from the screen (with a disk check every 12 calls that wipes memory on failure; in this dump the check `$11a8` always passes), 6 the mouse (colour-0 mask + save + the colour-12–15 death test), 7 behind (only where the screen is colour 0) + save.
