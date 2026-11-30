# Mouse Trap: how levels are built

Code addresses are offsets into the TEXT segment of `MOUSE.PRG` (add the load address; it loaded at `$aa9a` in Hatari, STE, TOS 1.62, run from a GEMDOS drive). Evidence tags: **[code]** read in the disassembly, **[verified]** checked in Hatari, **[INFERENCE]** reasoning only.

## Files

| File | Use |
|---|---|
| `SCRENS1.BIN` | 48 screens × 512 bytes, loaded at `$40000` (`$be`). Screen *n* is at `$40000 + n<<9` (`$1506`) [code]. |
| `MCHARS.PI1` | 16×16 tiles (and the big font), loaded at `$70000-$22` and cut into 16×16 blocks at `$48000` (`$2678`) [code] |
| `MON1–4.PI1` | Sprite sheets (mouse, enemies, logo) [code: `$2876` sprite rectangle table] |
| `MOUSE.PI1` | Title picture, loaded at `$38200` [code] |
| `SOUDATA.BIN`, `CAKEWALK.SNG` | Sound effects and music |

## Campaign order [code, verified]

- The game starts at screen 39 (`$1592: move.w #$27,$1736`) and counts down to 0 (`$1604: subq.w #1,$1736`).
- After screen 0 it restarts at 39 and keeps the lives (`$161a`).
- 5 lives (`$157c`).
- Attract mode shows each level for 256 frames in the same order (`$174a`–`$179c`); Space starts the game.
- Screens 0–39 are the 40 levels. 40 is the title/demo screen (`$45000`). 41 is a copy of 37, and 42–47 are blank.

## Screen record (512 bytes) [code; tile layer verified]

| Offset | Size | Field | Loaded by |
|---|---|---|---|
| `$000` | 32 B | **Slot table**: tile number for slots 0–31. Slot 0 = empty. Copied to `$1f82` and mirrored at `$1fa2`, so a map byte with bit 5 set indexes the same slot. | `$10fc` |
| `$020` | 16 words | Palette, set with XBIOS `Setcolor` | `$1120` |
| `$040` | word | Mouse start X (`$1fc6`, bit 0 cleared) | `$10bc` |
| `$042` | word | Mouse start Y (`$1fc8`) | `$10bc` |
| `$044` | byte | Flags (`$9a8`): bit 3 = facing direction (sets the start frame `$1fca`) | `$10d8` |
| `$045` | 192 B | **Map**, 16 columns × 12 rows, row-major | `$1958` |
| `$105` | byte | Enemy count | `$1130` |
| `$106` | count × 24 B | Enemy records | `$1130` |

**Coordinates** are world pixels plus `$400`. The playfield is 256×200 pixels; X runs `$400`–`$4ff`. The camera offsets `$4dda` (=`$400`) and `$4ddc` (=`$3ff`) are subtracted everywhere positions are drawn. They are never written, so the original never scrolls [code].

### Tiles: how a tile is picked [code, verified]

1. A map byte's bits 0–4 select a **slot** (0 = empty).
2. The slot table names the tile graphic. Tile *t* is the 16×16 cell `91 + t` of `MCHARS.PI1`, counted row-major, 20 per row; 127 tiles. The converted block is at `$48000 + (91+t)*128` (pointer `$2674`).
3. **Bit 5 of the map byte** sets the vertical alignment: set = the tile sits on its 16 px row; clear = it is drawn 8 px lower. So tiles lie on an 8 px vertical grid. Cell *i* is drawn at x = `(i & 15) * 16`, y = `(i & $f0) + (bit5 ? 0 : 8)` (`$19f8`).

Renders made this way match the in-game screen for every static tile (screens 37 and 39 checked against Hatari attract-mode screenshots: all differences are sprites and the panel).

### Tile behaviour: decided by the slot number, not the graphic [code; partly decoded]

The loader writes a collision byte per cell into `$1e82` (192 bytes, index `row<<4 | col`):

| Slot | Collision byte | Behaviour |
|---|---|---|
| 15 | `$cf` (+ bit 5) | **Cheese**, collected on touch (`$f38`): the cell is cleared and redrawn, score is added, and the count `$19d0` goes down. The loader counts them (`$1986`; `$19d0` starts at −1). |
| 6 | slot (+ bit 5) | **Closed exit.** When the last cheese is taken (`$19d0` < 0), the game finds the slot 6 cell (`$f6e`), changes its byte to `$c7` and draws slot 6 then slot 7 on it: the **open exit**. Touching `$c7` starts the level-exit sequence (`$fb6`). |
| 7 | `$c6` (+ bit 5) | Special: touching it records the cell in `$fb4` (`$59a`). Probably part of the exit graphic. **Open.** |
| 9 | `$8f` (+ bit 5) | Special, not yet understood. **Open.** |
| others | slot (+ bit 5) | Collision test (`$53a`) returns `byte & $27`, i.e. slot bits 0–2 plus bit 5. **Hypothesis:** slot & 7 is the collision class (solid, platform, …), so slots 1, 9, 17 and 25 would act alike. **Open.** |

The collision lookup is `$1e82[(y & $f0) | (x >> 4)]` with world coordinates (`$552`–`$57e`): an 8-bit index, so at most 16×16 cells. It is used at 5 places: `$578`, `$9fc`, `$f24`, `$f72`, `$1998`.

## Enemies [code]

Each record (24 bytes) is copied into a 64-byte object slot at `$1fc6 + n*64` (slot 0 is the mouse; enemies are slots 1..count; `$1130`):

| Record word | Slot offset | Meaning |
|---|---|---|
| w0 | `+$00` | X start |
| w1 | `+$02` | Y start |
| w2 | `+$06` | **Open** (`$0704`, `$0307`, `$0107`, `$0100` seen) |
| w3 | `+$08` | Animation delay: frames between animation steps (countdown `+$0a`) |
| w4 | `+$12`, `+$1e` | **Open** (`$0102`, `$0302`, `$0100` seen) |
| w5 hi | `+$28` | **Type**: index into the sprite frame table `$2792` (4 bytes per type: first frame, last frame) |
| w5 lo | `+$29` | **Flags**: bit 0 = wrap X instead of bouncing; bit 1 = wrap Y; bit 2 = flip the sprite (type bit 0) on an X bounce; bit 4 = faller (see below) |
| w6 hi | `+$2a` | dx, signed pixels per step |
| w6 lo | `+$2b` | X rate: added to an accumulator each frame; it steps when the add carries or gives 0. `$ff` ≈ every frame, `$80` = every other frame |
| w7 hi | `+$2c` | dy, signed |
| w7 lo | `+$2d` | Y rate |
| w8–w11 | `+$30..+$36` | **Patrol box**: xmin, xmax, ymin, ymax |

### How enemies move (`$a66`) [code]
- There are no waypoints. Each frame X and Y step independently by their speed and rate.
- When a position passes the box edge, it is put back on the edge and the speed reverses (a bounce). With the wrap flag set, it jumps to the opposite edge instead.
- So one record can be a horizontal patrol, a vertical lift, a diagonal bouncer or a wrapping stream.
- **Fallers** (flag bit 4) change type as they move:
  - On reaching ymax, a type with bit 1 set becomes type 8: dy = 0, frame `$29`, ymax += 10. This is the landing animation.
  - When that animation ends, a type with bit 3 set becomes type 2: dy/rate = `$0280`, ymax −= 10, frame `$10`, y = ymin. The fall starts again.
- Type `$18` calls `$1c10` at load, which stores a screen position in `$1db0`. **Open.**
- The most enemies in the shipped levels is 7; the 250 bytes left in a record fit at most 10. **The real slot limit is still open.**

## The developer editor in the code [code]
`$16e` (after an unconditional `bra`, so it can't be reached) calls `$3124`, a keyboard-driven screen editor. Its prompts: `load scren #?` / `SAVE scren #?` (`SCRENSn.BIN`), `enter screen number (0-47)`, `Which monster?`, `How Many Monsters?`, `move screen to where?(0-47)`. Its write paths (`$32ec`–`$3a1e`) are a second source for the open fields above.

## Open items
- What each slot class does (the collision test at `$51c`/`$53a` and its callers), and slots 7 and 9.
- Enemy words w2 and w4, type `$18`, and the object slot limit.
- The sprite frame table `$2792` and the sprite rectangle table `$2876`, so the editor can show each type's sprite.
