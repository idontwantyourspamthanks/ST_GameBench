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

The code holds 26 of these constants directly. The program itself ends around load + `$7e9a`, so the patch block has to end before `$38200` (about 150 KB free when loaded at `$aa9a`). New big buffers (64×48 levels, scroll buffers, editor) go above `$80000`.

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

## 50 fps plan [estimates]

| Work per 1-VBL frame | Single-screen | Scrolling |
|---|---|---|
| Logic, enemies, collision, sound | ~0.17 VBL | ~0.17 VBL |
| Sprites via blitter | ~0.2 VBL | ~0.2 VBL |
| Side panel redraw (64×200, blitter) | — | ~0.3 VBL |
| Edge tiles | — | <0.05 VBL |
| **Total** | **~0.4 VBL** | **~0.7 VBL** |

- **Speeds halved for 50 Hz** (converted at build time; the new level format stores 50 Hz units):
  - even enemy dx/dy → halved, same rate;
  - odd dx/dy → same speed, rate halved;
  - mouse walk and jump get sub-pixel positions;
  - fuse, animation delays and attract timings are doubled.
- **The STE can't scroll the playfield and keep the right panel still:** hardware scrolling moves whole lines. So the panel is redrawn with the blitter when the camera moves.

## Hook sites

| Site | Original | Purpose | Status |
|---|---|---|---|
| `$1e6c` | `btst.b #1,$18c+1` / `beq` / `clr.w $18c` (14 B) | Frame wait | Hooked (step 1: same behaviour) |
| `$3ab6` | sprite routine entry | Blitter sprites | planned |
| `$10fc`, `$1958`, `$1130` | level loaders | New level format | planned |
| `$578`, `$9fc`, `$f24`, `$f72`, `$1998` | collision map `$1e82` | 64×48 collision | planned |
| `$a66` | enemy movement | 50 Hz speeds | planned |
| `$6222` | VBL sound | DMA sound | planned |

Every hook is written by `tools/build_mousetrap.py` only after checking the original bytes there, and the relocations inside the overwritten bytes are removed.

## Input [verified]
In Hatari, Space only reaches the game when sent through the window (`h.key('space')`). The emulator's `keypress` event is ignored. The game reads ASCII from `$7c64` (`$1c00`).
