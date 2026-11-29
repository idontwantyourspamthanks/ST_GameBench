# Entombed

- Slug: `entombed`
- Status: **in progress — v2.7 STe Enhanced + STe DMA SFX + 4096-Color Lighting + Jaguar Pad + Speedrun + Tomb Architect complete** (locked **50.00 FPS** & **60.00 FPS** with 0 dropped frames even in 60 Hz Fast Mode and 0 HUD glitches, zero-shift STe spiral rolling buffer, smooth per-VBL vertical camera, 12.5 kHz STe DMA SFX, 4096-color depth lighting + torch flicker, Atari Jaguar Joypad support, direct `CUSTOM1–4.TMB` campaign launcher, speedrun completion summary, and full in-game mouse-driven Level Editor)
- Source: ST Format Issue 30 coverdisk (`originals/stf30a.msa`, `SIDE_2\ENTOMBED\ENTOMBED.PRG`)
- Original: *Entombed* by Nick Concannon (free coverdisk game, no copy protection, pure 68000 assembly)
- Local copies: `originals/`, `work/extracted/`, and `dist/` (git-ignored, never committed)
- Research notes: [`work/notes/RESEARCH.md`](work/notes/RESEARCH.md)
- Release notes: [`patches/PATCHES.TXT`](patches/PATCHES.TXT)
- Build, package & test tools:
  - `python3 tools/build_entombed.py` — synthesizes the 17-sample 12.5 kHz STe DMA SFX bank (`tools/build_sfx.py`), unpacks `originals/stf30a.msa`, assembles `patches/entombed_patch.s` + `patches/editor.s` (`vasmm68k_mot`), and outputs `work/disk_overlay/ENTOMBED.PRG`
  - `./tools/package.sh` — builds `dist/Entombed_Enhanced_v2.7_HD.zip`, `dist/Entombed_Enhanced_v2.7_Floppy.zip` (`.st`), and `dist/Entombed_Enhanced_v2.7_VHD.zip` (standalone 8 MB auto-booting `.vhd` via `tools/make_game_vhds.py entombed`)
  - `python3 tools/bench.py --tag test --title --move` — headless Hatari STe 50/60 Hz FPS, world-tick, and screenshot verification
- Play launchers: `./tools/run_ste.sh`, `./tools/run_megaste.sh`, `./tools/run_orig.sh` (arrows + Right Ctrl = Joystick 1, mouse = Tomb Architect editor, `E` = Tomb Architect, `C` = Custom Tomb, `F` = Normal/Fast +50% mode, `H` = 50/60 Hz toggle, `P` = pause)

## Files

| path | bytes | md5 |
|---|---:|---|
| `originals/stf30a.msa` | 791617 | f0111a23bda0776a8d076c1b828e341e |
| `originals/stf30a.msa` : `SIDE_2/ENTOMBED/ENTOMBED.PRG` | 51568 | c1435c2b2d1d1d4c4231c33a66b005a8 |
| `originals/stf30a.msa` : `SIDE_2/ENTOMBED/ENTOMBED.DOC` | 4270 | f75dce7fdb6209c0604f44b19f414172 |

## Verified STe Performance & Architecture (1 MB STe, 8 MHz, TOS 1.62)

| Mode | Original | STe Enhanced | World Tick Rate |
|---|---:|---:|---:|
| **50 Hz PAL (Normal / Fast `F`)** | 16.67 FPS (3.0 VBLs/f) | **50.00 FPS (1.0 VBL/f)** | **16.67 Hz / 25.00 Hz (+50%)** |
| **60 Hz NTSC (`H` key, Normal / Fast `F`)** | — | **60.00 FPS (1.0 VBL/f)** | **16.67 Hz / 25.00 Hz (+50%)** |

### Implemented Enhancements in v2.5 (`patches/entombed_patch.s` + `patches/editor.s`, ~21.8 KB)
- **Smooth Per-VBL Vertical Camera Tracking**: replaced Nick's deadzone vertical camera interpolation with a 1/16-pixel fixed-point per-VBL smooth camera tracking Ya Salam's interpolated Y position (`y=$54` center, 12.5%/VBL ease, instant teleport/respawn snap, death-bounce freeze, and widened `±48 px` sprite Y visibility margin), eliminating vertical stop-start jerks and direction-reversal kicks.
- **Zero-Shift STe Spiral Rolling Buffer + `vis_tiles` Cache (60 Hz Fast Mode Locked 60.00 FPS)**: replaced the 33 KB Blitter playfield-shift copy on tile-boundary crossings with a zero-shift spiral rolling buffer (`139,104 B` × 2, covering the full `80×48` world, saving ~81,000 cycles per tile boundary) and cached the 143-tile shadow-caster scan across non-tick interpolated VBLs (~16,500 cycles saved on ~60% of 60 Hz frames). Raises 60 Hz Fast Mode idle headroom from ~41k to ~56k cycles/VBL and eliminates all scrolling frame drops (**120/120 flips, 0 dropped frames**).
- **TOS 2.06 / EmuTOS / MiSTerFPGA Intro Fix**: widened `O_SWAP_SCR` (`$01348a` / `$0134be`) register save/restore from `d0/a0` to `d0-d2/a0-a2` so XBIOS `Setscreen` + `Vsync` never clobber the intro logo drop velocity (`d1`).
- **Selectable Normal / Fast (+50%) Speed Mode (`[F]` on Tomb Select)**: toggles world simulation clock between classic `16.67 Hz` (`Normal`, default) and snappy `25.00 Hz` (`Fast`, exact `+50%` speed on both 50 Hz and 60 Hz) while preserving 100% identical jump arcs and trap timing ratios.
- **In-Game Mouse-Driven Level Editor ("Tomb Architect", `[E]` on Tomb Select)**:
  - Hardware IKBD relative mouse <-> Joystick 1 switching, Blitter `32×16` room canvas (`10×12` tiles), fast direct-planar `3×5` UI text & word-chunk rectangles for 50/60 FPS editor responsiveness.
  - **Scrollable `32×16` Visual Tile Grid** + **5-Recent Tiles** quick-pick drawer (`5REC` / `Space` / `1`–`5`), `PRI`/`ALT` morph layer toggle (`Tab`), right-click eyedropper/eraser, and `8×4` World Map (`MAP`) with miniature pixel previews and Room Copy/Paste.
  - **`4×4` Visual Object, Patrol & Container Editor (`OBJ`)**: live sprite/tile picker placing Ya Salam Tomb Start, Mummies, Spitting Cobra Snakes, Sliding Ice Blocks & Fireballs (`[TYPE: ICE/FIR/RCK]`, `[DIR: </0/>]`, `[INF/TIMED]`), Moving Platforms, Teleporter Vortices (`[CLICK DEST]`, `[1-SHOT/REUSABLE]` + cyan beam), Key Chests, 2-tile Shootable Sarcophagi, Wall Traps, Pickups, and Checkpoints, with yellow `|──────|` patrol span bars and `[L-]/[L+]/[R-]/[R+]/[SPD]/[DIR]/[HP+]/[FIR]` inspector.
  - **Zero-Scripting Switch Wires (`TRIG`) & Multi-Stage Timed Morphs (`TIME`)**: visual Bresenham wire lines + `Snn` badges connecting Switches to Morphing Tiles (`+`) and Wall Launchers (`{`/`}`), plus paintable `Stage:Sec` timed room collapses and Stage Tripwire Gates (`Gnn`).
  - **Fast Tomb Compiler (~50× faster) + Live `0%–100%` Progress Modal + Instant `[TESTR]` / `[PLAY]` + GEMDOS Save/Load**: inspect/remix Original Tombs 1–5, start a blank tomb, test the current room (`TESTR`, optional Bow+Arrows+Keys Test Gear) or full tomb (`PLAY`) with `ESC` instant return, play via `[C]` on Tomb Select, and save/load `CUSTOM1.TMB`–`CUSTOM4.TMB`.
- **Core STe Engine (v1.0)**:
  - **STe Hardware 8-Way Scrolling (`$ff820d`, `$ff820f`, `$ff8265`)** over double-buffered `352×208` Blitter playfields + **Blitter Masked 1-Pixel Sprites (`$ff8a3d`)**.
  - **Zero-Glitch Timer B Split-Screen HUD at scanline 192** (verified 0 / 1,190 60 Hz frames & 0 / 235 50 Hz frames) + **Unlinked 16.67 Hz / 25.00 Hz Fixed-Timestep World Clock** with 1-pixel interpolation + live `'H'` 50/60 Hz toggle + `enhanced by dad_prg v2.5` title credit.
