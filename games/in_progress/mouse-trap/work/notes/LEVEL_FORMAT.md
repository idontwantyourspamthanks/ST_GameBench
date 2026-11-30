# Mouse Trap: how levels are built

Code addresses are offsets into the TEXT segment of `MOUSE.PRG` (add the load address; it loaded at `$aa9a` in Hatari, STE, TOS 1.62, run from a GEMDOS drive). Evidence tags: **[code]** read in the disassembly, **[verified]** checked in Hatari, **[INFERENCE]** reasoning only.

Tool: `tools/mt_levels.py` decodes (`dump`, JSON), renders (`render`: `work/levels/screenNN.png` + `atlas.png`, with enemy sprites, patrol boxes and the start marked) and checks a plain render against a Hatari screenshot (`compare`).

## Files

| File | Use |
|---|---|
| `SCRENS1.BIN` | 48 screens × 512 bytes, loaded at `$40000` (`$be`). Screen *n* is at `$40000 + n<<9` (`$1506`) [code]. |
| `MCHARS.PI1` | Big font, then the 16×16 tiles. Cut into 128-byte blocks at `$48000` (`$2678`) [code]. |
| `MON1–4.PI1` | Sprite sheets. 191 frames are cut by the frame table at `$2876`: MON1 frames 0–46, MON2 47–104, MON3 105–137, MON4 138–190 (`$26bc`) [code, verified by the renders]. |
| `MOUSE.PI1` | Title picture, loaded at `$38200` [code] |
| `SOUDATA.BIN`, `CAKEWALK.SNG` | Sound effects and music |

## Campaign order [code, verified]

- The game starts at screen 39 (`$1592: move.w #$27,$1736`) and counts down to 0 (`$1604: subq.w #1,$1736`).
- After screen 0 it restarts at 39 and keeps the lives (`$161a`).
- 5 lives (`$157c`).
- Attract mode shows each level for 256 frames in the same order (`$174a`–`$179c`); Space starts the game.
- Screens 0–39 are the 40 levels. 40 is the title/demo screen (`$45000`). 41 is a copy of 37, and 42–47 are blank templates.

## Screen record (512 bytes) [code; tile layer verified]

| Offset | Size | Field | Loaded by |
|---|---|---|---|
| `$000` | 32 B | **Slot table**: tile number for slots 0–31. Copied to `$1f82` and mirrored at `$1fa2`, so a map byte with bit 5 set indexes the same slot. | `$10fc` |
| `$020` | 16 words | Palette, set with XBIOS `Setcolor` | `$1120` |
| `$040` | word | Mouse start X (`$1fc6`, bit 0 cleared) | `$10bc` |
| `$042` | word | Mouse start Y (`$1fc8`) | `$10bc` |
| `$044` | byte | Flags (`$9a8`): bit 3 = facing direction (sets the start frame `$1fca`) | `$10d8` |
| `$045` | 192 B | **Map**, 16 columns × 12 rows, row-major | `$1958` |
| `$105` | byte | Enemy count (at most 9) | `$1130` |
| `$106` | count × 24 B | Enemy records | `$1130` |

**Coordinates** are world pixels plus `$400`. The playfield is 256×200 pixels; X runs `$400`–`$4ff`. The camera offsets `$4dda` (=`$400`) and `$4ddc` (=`$3ff`) are subtracted everywhere positions are drawn. They are never written, so the original never scrolls [code].

## Tiles

### How a tile is picked [code, verified]
1. A map byte's bits 0–4 select a **slot** (0 = empty).
2. The slot table names the tile graphic: tile *t* is the 16×16 cell `91 + t` of `MCHARS.PI1`, counted row-major, 20 per row (127 tiles).
3. **Bit 5 of the map byte** sets the vertical alignment: set = the tile sits on its 16 px row; clear = it is drawn 8 px lower. So tiles lie on an 8 px vertical grid. Cell *i* is drawn at x = `(i & 15) * 16`, y = `(i & $f0) + (bit5 ? 0 : 8)` (`$19f8`).

**Check:** plain renders against Hatari screenshots of the same screen match 93.8 % (screens 37, 38) and 90.1 % (39) of pixels. Every difference is a sprite or the status display.

### What a tile does: decided by the slot number [code]
The loader writes one collision byte per cell into `$1e82` (192 bytes, index `row<<4 | col`). It is the slot number plus bit 5, except for the special slots, which get marker values.

| Slot | Collision byte | Behaviour |
|---|---|---|
| 0 | 0 | Empty |
| 1 | — | **Open-exit graphic.** Never placed in a map: drawn over the closed exit when it opens (`$fa8`). Its tile is always 1 or 2. |
| 6 | 6 | **Closed exit** (tile 0 in every level). Blocks like a wall. When the last cheese is taken, the game finds the slot 6 cell (`$f6e`), sets its byte to `$c7` and draws slot 1 on it. Walking into `$c7` ends the level (`$fb6`). |
| 7 | `$c6` | **Spring.** Standing on it records the cell (`$59a` → `$fb4`). If the mouse is walking and not already in the air, it launches a jump with the stronger parameter 5 instead of 3 (`$102e`). |
| 9 | `$8f` | **Crumbling platform.** The low nibble counts down each frame it is stood on (`$9ac`/`$a02`). Each step redraws the tile shifted down (`$1e80`), and at 0 the cell is cleared. The most-used slot (471 cells over 40 levels). |
| 15 | `$cf` | **Cheese**, collected on touch (`$f38`): the cell is cleared, score is added and the count `$19d0` goes down. The loader counts them (`$1986`; `$19d0` starts at −1). |
| slot & 4 ≠ 0 | slot | **Wall**: solid from the sides as well. The side test (`$7e8`) checks bit 2 of the byte. Slots 4, 5, 12–14, 20–23, 28–31. |
| others | slot | **Platform**: anything non-zero holds the mouse up (`$650`, `$74e`: zero/non-zero plus bit 5 for the 8 px offset). Slots 2, 3, 8, 10, 11, 16–19, 24–27. |

**Bits 0 and 1 of the slot number** are never tested on their own [code: every use masks with `$27`/`$2f`/`$24`/`$04`, or just tests for non-zero]. One oddity: slots 8, 16 and 24 return only bit 5 from the foot test (`byte & $27`). So they hold the mouse up only when placed aligned (bit 5 set). [INFERENCE: harmless; the levels mostly use them aligned.]

### What kills the mouse [code]
- **Touching anything drawn in colours 12–15.** The mouse is drawn last, with a sprite routine that also tests collisions (`$3c38`, routine 6 of the table at `$4de2`). Wherever a non-transparent mouse pixel lands on a screen pixel with planes 2 and 3 both set (colour 12–15), it sets `$4de0`, and the frame ends with a life lost (`$1e52`). This is pixel-exact, and it applies to tiles and enemies alike. **Whether a tile or enemy is deadly is decided by the colours it is drawn in.** For example, on screen 39 the crushers (type `$2b`) have 101 deadly pixels; the drifting "MOUSE TRAP" logos (type `$15`) have none, so they are harmless decoration.
- **Falling too far:** landing more than the jump's allowed drop below where the jump started (`$6be`–`$6d8`).
- **The bomb fuse:** every 16 frames a counter goes up; at 150 (2,400 frames = 96 s at 25 fps) the life is lost (`$c8a`).
- **`Q`** (`$17b0`).

## Enemies and moving objects [code]

Each record (24 bytes) is copied into a 64-byte object slot at `$1fc6 + n*64` (`$1130`). Slot 0 is the mouse, enemies are slots 1..count. The table ends at `$2246`, where code begins: **at most 9 enemies** in the original. The shipped levels use up to 7. Mouse Trap Enhanced moves the table into the patch with 16 slots: **at most 15 enemies** (`LEVELS.MTL`; the sprite saves at `$6c000 + slot × 1 KB` reach the screens at `$70000` with slot 15).

| Record word | Slot offset | Meaning |
|---|---|---|
| w0 | `+$00` | X start |
| w1 | `+$02` | Y start |
| w2 | `+$06` | **Draw mode**: passed as `d4` to the sprite routine `$3ab6`. Low nibble = routine in the table at `$4de2`: 0 copy, 4 masked, 7 masked variant. The higher bits are clip/shift options. Seen: `$0704`, `$0307`, `$0107`, `$0100`. |
| w3 | `+$08` | Animation delay: frames between animation steps (countdown `+$0a`) |
| w4 | `+$12`, `+$1e` | **Restore mode**: the sprite-routine mode used to restore the background, kept for each of the two screen buffers (the previous positions are kept at `+$0c` and `+$18`). Seen: `$0102`, `$0302`, `$0100`. |
| w5 hi | `+$28` | **Type**: index into the type table `$2792` (first frame, last frame). The animation loops between them. |
| w5 lo | `+$29` | **Flags**: bit 0 = wrap X instead of bouncing; bit 1 = wrap Y; bit 2 = flip the sprite (type bit 0) on an X bounce; bit 3 = **rideable** (the mouse can stand on it: a moving platform, `$3c6`); bit 4 = faller (below) |
| w6 hi | `+$2a` | dx, signed pixels per step |
| w6 lo | `+$2b` | X rate: added to an accumulator each frame; it steps when the add carries or gives 0. `$ff` ≈ every frame, `$80` = every other frame |
| w7 hi | `+$2c` | dy, signed |
| w7 lo | `+$2d` | Y rate |
| w8–w11 | `+$30..+$36` | **Patrol box**: xmin, xmax, ymin, ymax |

### How enemies move (`$a66`)
- There are no waypoints. Each frame X and Y step independently by their speed and rate.
- When a position passes the box edge, it is put back on the edge and the speed reverses (a bounce). With the wrap flag set, it jumps to the opposite edge instead.
- So one record can be a horizontal patrol, a vertical lift, a diagonal bouncer or a wrapping stream.
- **Fallers** (flag bit 4) change type as they move:
  - On reaching ymax, a type with bit 1 set becomes type 8: dy = 0, frame `$29`, ymax += 10. This is the landing animation.
  - When that animation ends, a type with bit 3 set becomes type 2: dy/rate = `$0280`, ymax −= 10, frame `$10`, y = ymin. The fall starts again.

### Special type `$18`: the swinging rope
- At load, its anchor (x + `$20`, y − `$20`) is stored in the table `$1db0`, at the object's slot (`$1c10`).
- Each frame its Y follows a swing curve: table `$1e30`, indexed by (x − xmin) / 2 (`$1d08`). A rope line is drawn from the anchor to it (`$1d32`).
- When the mouse overlaps it (`$454`), the mouse hangs on and is carried until it jumps off (`$1c8a`).

## Level file `LEVELS.MTL` (Mouse Trap Enhanced) [code, verified]

The enhanced game reads every level from `AUTO\LEVELS.MTL`. The build writes it from the original screens 0–39 (`tools/mtl.py convert`, called by `tools/build_mousetrap.py`); `tools/mtl.py dump FILE [LEVEL…]` prints a file as JSON. `tools/mtl.py` holds the encoder/decoder for anything that makes levels (the editor, campaign tools). All values are big-endian.

**File header**

| Offset | Size | Field |
|---|---|---|
| `+0` | 4 | `"MTLV"` |
| `+4` | word | version, 1 |
| `+6` | word | level count *n*; level 0 is the first in the file (the main campaign plays 39 → 0, like the original) |
| `+8` | *n* longs | offset of each level from the start of the file |

The whole file must fit the patch's load buffer: 24,576 B (`LVL_MAX`). The 40 original levels take 14,088 B.

**Level**

| Offset | Size | Field |
|---|---|---|
| `+0` | byte | width in cells (1–64) |
| `+1` | byte | height in cells (1–48) |
| `+2` | word | flags: bit 0 = scrolling (step 5) |
| `+4` | 16 B | name, ASCII, zero-padded (the originals: `SCREEN nn`) |
| `+20` | word | mouse start x, signed world pixels (the cell grid starts at 0,0) |
| `+22` | word | mouse start y |
| `+24` | byte | start flags: bit 3 = facing (the original `$044`) |
| `+25` | byte | enemy count (at most 15) |
| `+26` | 32 B | slot table: tile for slots 0–31 (as the original `$000`) |
| `+58` | 16 words | palette |
| `+90` | w × h B | cells, row-major: bits 0–4 slot, bit 5 = on the 16 px row (clear: 8 px lower), as the original map |
| next even offset | count × 24 B | enemy records, the original layout (see above) except that x, y and the patrol box (words 0, 1, 8–11) are signed world pixels, without the `$400` origin. Enemies may start or patrol off the edges (−16, −256 occur). |

**Loader** (`hook_level_select`, at `$1506` where the original computed `$40000 + n<<9`): it builds the original 512-byte record for level *n* in the patch's `lvl_rec` (slot table, palette, start + `$400`, flags, the map, count, records with `$400` added back), and points the stream `$518` at it. The original loaders then run unchanged. A level number past the end of the file loads level 0. Until scrolling, the map is the level's top-left 16 × 12 cells (cells outside a smaller level are empty).

**Checked:** for all 40 levels, the record built in Hatari (STE) from `LEVELS.MTL` is byte-identical to the original `SCRENS1.BIN` record (slots to the last enemy). `SCRENS1.BIN` is still loaded, for the title screen (screen 40 at `$45000`: slots and palette).

## Sprite tables [code]
- **Frame table** `$2876`: 191 × 10 bytes: width − 1, height − 1, a third word (unknown; used when drawing, `$2780`), x and y in the sheet. At start-up the x/y pair is replaced by a pointer to the cut frame.
- **Type table** `$2792`: 56 × 4 bytes: first frame, last frame. Type 0 is the mouse walking (frames 0–7).

## The developer editor in the code [code]
`$16e` (after an unconditional `bra`, so it can't be reached) calls `$3124`, a keyboard-driven screen editor. Its prompts: `load scren #?` / `SAVE scren #?` (`SCRENSn.BIN`), `enter screen number (0-47)`, `Which monster?`, `How Many Monsters?`, `move screen to where?(0-47)`.

## Still open
- The third word of each frame entry, and the exact meaning of the higher draw/restore mode bits. These matter only when the patch replaces the sprite routine with the blitter.
- The jump tables (`$7a2`, `$7c6`) and the drop allowed before a fall kills. Needed to halve the mouse physics for 50 fps.
