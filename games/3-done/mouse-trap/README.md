# Mouse Trap

Micro Value (Tynesoft), 1987. Source: floppy images supplied by the user (not from the VHD).

- **Loader:** floppy image (FAT). An AUTO-folder game: `AUTO\MOUSE.PRG`, which sets its path to `\AUTO\` and loads its data from there.
- **Status:** in progress. Steps 1–4 done (patch pipeline, level format, 50 fps core, level file and loader); next is step 5 (scrolling).
- **Base:** the plain image `Mouse Trap (1987)(Micro Value).st`.
- **Target:** Atari STE (and Mega STE), 1 MB RAM. Also runs on TT and Falcon at 50 fps, and on a plain ST as the original 25 fps game.

## Goals (Mouse Trap Enhanced v1.0)

- **Locked 50 fps** in every level, single-screen and scrolling, with no dropped frames. The original runs at a locked 25 fps (2 VBLs per frame). Game speed stays the same as the original: every per-frame step is halved, with sub-pixel positions where needed.
- **Levels that scroll in all directions**, up to 64×48 cells (4×4 screens). Each level is either single-screen (16×12 cells, exactly as the original) or scrolling, set in the level file. The right-hand 64 px side panel stays (option A): it is redrawn with the blitter when the camera moves.
- **Title menu:** MAIN CAMPAIGN / CUSTOM CAMPAIGN / EDITOR.
- **Campaigns** are stored on a campaign disk (floppy) or in a folder (HD): one file per campaign with its name, author and level order. Several campaigns per disk, found with `Fsfirst`/`Fsnext`.
- **In-game, mouse-driven level editor** at the quality of Entombed's Tomb Architect:
  - edits on the real playfield with the game's own tiles and sprites, with overlays (enemy patrol boxes, speed arrows, start position, exit);
  - a bottom command bar with the active mode highlighted, plus one-key shortcuts;
  - tile picker grouped by tile behaviour (the editor allocates the 31 per-level slots);
  - enemy placement by dragging the patrol box and speed arrow, wrap/flip toggles, path preview;
  - colour editor, level size and scroll flag, whole-level overview map, campaign order with thumbnails;
  - undo, instant TEST/PLAY with Esc back to the editor, save/load to the campaign disk.
- **Graphics:** only the game's own `MCHARS.PI1` and `MON1–4.PI1`. No custom graphics.
- **Sound:** STE DMA sample sound effects, with the original YM sound selectable.
- Discreet `enhanced by dad_prg v1.0` credit on the title screen.

## Plan

1. **Patch build pipeline** (`tools/build_mousetrap.py`), on the model of Entombed's build:
   - extract the files from the floppy;
   - append the assembled `patches/mt_patch.s` after the original code;
   - write `jmp`/`jsr` hooks into the original code, checking the original bytes at every hook site;
   - rewrite the GEMDOS relocation table.

   With no patch it must rebuild the original `MOUSE.PRG` byte for byte.
2. **Level format write-up** ([`work/notes/LEVEL_FORMAT.md`](work/notes/LEVEL_FORMAT.md)) and `tools/mt_levels.py`, which decodes and renders every screen; renders are checked against Hatari screenshots. Finish the open reverse-engineering items (see the notes).
3. **50 fps core** (done): the game frame runs at 50 Hz with every per-frame step halved; ticks from the VBL at 50 Hz and from the 200 Hz timer on any other display; sprite pre-shift on the blitter. 50 Hz on STE, Mega STE, Falcon (blitter) and TT (68030); a plain ST keeps the original 25 Hz game. Details and gate results: [`work/notes/RESEARCH.md`](work/notes/RESEARCH.md#50-hz-step-3-verified).
4. **New level format and loader** (done): `LEVELS.MTL` (width × height, scroll flag, name, start, slot table, palette, cells, enemies), written at build time from the original screens 0–39 by `tools/mtl.py`; every level is loaded from it. Format: [`work/notes/LEVEL_FORMAT.md`](work/notes/LEVEL_FORMAT.md#level-file-levelsmtl-mouse-trap-enhanced-code-verified).
5. **Scrolling:** widen the collision lookup to 64×48, turn the fixed camera into a variable, STE hardware scrolling with tiles drawn in at the edges, side panel redraw, and a raised enemy limit.
6. **Campaigns:** title menu, campaign file format, campaign disk handling (floppy rules: distinct TOS disk serials) and HD folder.
7. **Editor.**
8. **DMA sound.**
9. **Packaging:** HD zip, 720 KB floppy `.st` + `.msa` (checked with `tools/check_floppy.py`), standalone `.vhd` via `tools/make_game_vhds.py`.

Each step is verified in Hatari on STE / TOS 1.62, and on Mega STE, TT and Falcon. The 50 fps acceptance gate (`tools/bench.py`): all 40 levels, plus (once scrolling exists) a stress level with the maximum number of enemies and the camera moving diagonally the whole time, at 50 fps with no dropped frames.

Research notes: [`work/notes/RESEARCH.md`](work/notes/RESEARCH.md) (engine map, frame budget, hooks, memory map).

## Build & run

```sh
python3 games/in_progress/mouse-trap/tools/build_mousetrap.py           # patched build -> work/disk_overlay/AUTO/
python3 games/in_progress/mouse-trap/tools/build_mousetrap.py --stock   # check: rebuilds the original MOUSE.PRG byte for byte
python3 games/in_progress/mouse-trap/tools/bench.py --levels 39-0      # frame-rate gate (--machine ste|megaste|tt|falcon|st)
games/in_progress/mouse-trap/tools/run_ste.sh       # patched, STE 1 MB, TOS 1.62
games/in_progress/mouse-trap/tools/run_megaste.sh   # patched, Mega STE 2 MB, 16 MHz, TOS 2.06
games/in_progress/mouse-trap/tools/run_tt.sh        # patched, TT 4 MB, 32 MHz, TOS 3.06, VGA
games/in_progress/mouse-trap/tools/run_falcon.sh    # patched, Falcon 4 MB, 16 MHz, TOS 4.04, RGB (--monitor vga for VGA)
games/in_progress/mouse-trap/tools/run_st.sh        # patched, STfm 1 MB, TOS 1.04 (25 fps mode)
games/in_progress/mouse-trap/tools/run_orig.sh      # original floppy, STfm 1 MB, TOS 1.02
```

Controls (original): joystick left/right, fire to jump. Wait for the attract mode, then Space to start. Keys during play: `Q` ends the current life, `F` pauses, `G` resumes, `M` toggles a flag at `$5fdc` (probably music).

## Notes
- Two images: the plain one boots the game from `AUTO\MOUSE.PRG`; `[a]` is an alternate dump with the files in the root and a `MOUSE.TOS` launcher (a different build: 32,194 B of code against 32,410 B).
- `[a]` also has `SCRENS2.BIN` (19 of 48 screens differ from `SCRENS1.BIN`). Neither build loads it in normal play; only the developer screen editor still in the code (unreachable) could load `SCRENSn.BIN`. Probably the author's working file. Not used.

## Images (`originals/`, git-ignored)

| File | Bytes | MD5 |
|---|---|---|
| `Mouse Trap (1987)(Micro Value).st` | 368640 | `9b75d780510e89c5c74d54172c0f6358` |
| `Mouse Trap (1987)(Micro Value)[a].st` | 368640 | `ab00cb4f7340343a31b65d54721e5247` |
| `.st` : `AUTO/MOUSE.PRG` | 33169 | `c49dad2590415acc84e1cd42bd5823f8` |

## Contents

- `Mouse Trap (1987)(Micro Value).st`: `AUTO/CAKEWALK.SNG`, `AUTO/MCHARS.PI1`, `AUTO/MON1.PI1`, `AUTO/MON2.PI1`, `AUTO/MON3.PI1`, `AUTO/MON4.PI1`, `AUTO/MOUSE.PI1`, `AUTO/MOUSE.PRG`, `AUTO/SCRENS1.BIN`, `AUTO/SOUDATA.BIN`
- `Mouse Trap (1987)(Micro Value)[a].st`: `CAKEWALK.SNG`, `MCHARS.PI1`, `MON1.PI1`, `MON2.PI1`, `MON3.PI1`, `MON4.PI1`, `MOUSE.PI1`, `MOUSE.TOS`, `SCRENS1.BIN`, `SCRENS2.BIN`, `SOUDATA.BIN`, `DESKTOP.INF`, `BOOT.ACC`

## Run

```sh
tools/run.sh [ste|st|megaste|tt|falcon|orig]    # standard Hatari launcher (default: ste)
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]   # standalone auto-booting .vhd from dist/
tools/run_floppy.sh [ste|st|megaste|tt|falcon]     # floppy image from dist/
```
