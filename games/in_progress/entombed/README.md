# Entombed

- Slug: `entombed`
- Status: **in progress — v2.0 STe Enhanced + Tomb Architect Level Editor complete** (locked **50.00 FPS** & **60.00 FPS** with 0 HUD glitches, unlinked 16.67 Hz world clock + 1-px interpolation, and full in-game mouse-driven Level Editor)
- Source: ST Format Issue 30 coverdisk (`originals/stf30a.msa`, `SIDE_2\ENTOMBED\ENTOMBED.PRG`)
- Original: *Entombed* by Nick Concannon (free coverdisk game, no copy protection, pure 68000 assembly)
- Local copies: `originals/`, `work/extracted/`, and `dist/` (git-ignored, never committed)
- Research notes: [`work/notes/RESEARCH.md`](work/notes/RESEARCH.md)
- Release notes: [`patches/PATCHES.TXT`](patches/PATCHES.TXT)
- Build, package & test tools:
  - `python3 tools/build_entombed.py` — unpacks `originals/stf30a.msa`, assembles `patches/entombed_patch.s` + `patches/editor.s` (`vasmm68k_mot`), and outputs `work/disk_overlay/ENTOMBED.PRG`
  - `./tools/package.sh` — builds `dist/Entombed_Enhanced_v2.0_HD.zip`, `dist/Entombed_Enhanced_v2.0_Floppy.zip` (`.st`), and `dist/Entombed_Enhanced_v2.0_VHD.zip` (standalone 8 MB auto-booting `.vhd` via `tools/make_game_vhds.py entombed`)
  - `python3 tools/bench.py --tag test --title --move` — headless Hatari STe 50/60 Hz FPS, world-tick, and screenshot verification
- Play launchers: `./tools/run_ste.sh`, `./tools/run_megaste.sh`, `./tools/run_orig.sh` (arrows + Right Ctrl = Joystick 1, mouse = Tomb Architect editor, `E` = Tomb Architect, `C` = Custom Tomb, `H` = 50/60 Hz toggle, `P` = pause)

## Files

| path | bytes | md5 |
|---|---:|---|
| `originals/stf30a.msa` | 791617 | f0111a23bda0776a8d076c1b828e341e |
| `originals/stf30a.msa` : `SIDE_2/ENTOMBED/ENTOMBED.PRG` | 51568 | c1435c2b2d1d1d4c4231c33a66b005a8 |
| `originals/stf30a.msa` : `SIDE_2/ENTOMBED/ENTOMBED.DOC` | 4270 | f75dce7fdb6209c0604f44b19f414172 |

## Verified STe Performance & Architecture (1 MB STe, 8 MHz, TOS 1.62)

| Mode | Original | STe Enhanced | World Tick Rate |
|---|---:|---:|---:|
| **50 Hz PAL** | 16.67 FPS (3.0 VBLs/f) | **50.00 FPS (1.0 VBL/f)** | **16.67 Hz (locked)** |
| **60 Hz NTSC (`H` key)** | — | **60.00 FPS (1.0 VBL/f)** | **16.67 Hz (locked)** |

### Implemented Enhancements in v2.0 (`patches/entombed_patch.s` + `patches/editor.s`, ~20.2 KB)
- **In-Game Mouse-Driven Level Editor ("Tomb Architect", `[E]` on Tomb Select)**:
  - Hardware IKBD relative mouse <-> Joystick 1 switching, Blitter `32×16` room canvas (`10×12` tiles), fast direct-planar `3×5` UI text & word-chunk rectangles for 50/60 FPS editor responsiveness.
  - **Scrollable `32×16` Visual Tile Grid** + **5-Recent Tiles** quick-pick drawer (`5REC` / `Space` / `1`–`5`), `PRI`/`ALT` morph layer toggle (`Tab`), right-click eyedropper/eraser, and `8×4` World Map (`MAP`) with miniature pixel previews and Room Copy/Paste.
  - **Visual Object, Patrol & Container Editor (`OBJ`)**: place/select Mummies, Skeletons, Flying Guardians, Moving Platforms (with live yellow `|──────|` patrol span bars and `[L-]/[L+]/[R-]/[R+]/[SPD]/[DIR]/[FIR]` inspector), 2-tile Locked Doors, Shootable Chests (`[NONE]/[KEY]/[BOW]/[ARW]/[HGL]/[GEM]` drops), Wall Traps, Pickups, Checkpoints, and Ya Salam Tomb Start.
  - **Zero-Scripting Switch Wires (`TRIG`) & Multi-Stage Timed Morphs (`TIME`)**: visual Bresenham wire lines + `Snn` badges connecting Switches to Morphing Tiles (`+`) and Wall Launchers (`{`/`}`), plus paintable `Stage:Sec` timed room collapses and Stage Tripwire Gates (`Gnn`).
  - **Lossless Tomb Decompiler/Compiler + Instant `[TESTR]` / `[PLAY]` + GEMDOS Save/Load**: inspect/remix any of Nick's Original Tombs 1–5, start a blank tomb, test the current room (`TESTR`, optional Bow+Arrows+Keys Test Gear) or full tomb (`PLAY`) with `ESC` instant return, play via `[C]` on Tomb Select, and save/load `CUSTOM1.TMB`–`CUSTOM4.TMB`.
- **Core STe Engine (v1.0)**:
  - **STe Hardware 8-Way Scrolling (`$ff820d`, `$ff820f`, `$ff8265`)** over double-buffered `352×208` Blitter playfields + **Blitter Masked 1-Pixel Sprites (`$ff8a3d`)**.
  - **Zero-Glitch Timer B Split-Screen HUD at scanline 192** (verified 0 / 1,190 60 Hz frames & 0 / 235 50 Hz frames) + **Unlinked 16.67 Hz Fixed-Timestep World Clock** with 1-pixel interpolation + live `'H'` 50/60 Hz toggle + `enhanced by dad_prg v2.0` title credit.
