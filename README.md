# gamebench

[<img src="https://img.buymeacoffee.com/button-api/?text=Buy%20me%20a%20coffee&emoji=%E2%98%95&slug=dadprg&button_colour=FFDD00&font_colour=000000&font_family=Cookie&outline_colour=000000&coffee_colour=ffffff" alt="Buy Me A Coffee" height="36">](https://buymeacoffee.com/dadprg)

**Speeding up and modernising classic Atari ST games by patching them, without their source code.**

This repository holds the tools, the patches and the full working notes. It does **not** contain any game, any TOS ROM, or anything extracted from them. You need your own copies (see [Getting the game files](#getting-the-game-files)).

## Running a game mission

Run `./gb board` to generate the [development board](board/README.md). Edit a game card under `board/games/` to set its goals and mark work ready. Agents can request one item with `./gb board next --json`.

Start with [the Gamebench workflow](tools/gamebench/README.md). Run `./gb list` to see projects, `./gb autopilot gods` to resume the Gods pilot, and `./gb next gods` to see the next task. Checks and captures stay local. A passing automated run leaves review and promotion with the project owner.

## Games

Release dates are tracked in [`RELEASE_SCHEDULE.md`](RELEASE_SCHEDULE.md).

Each game folder has its own `README.md` explaining **why** the patch was made, **what** was changed, **how** it works, which original files are required, and how to build and run it.

### Released

| Game | Version | Summary |
|---|---|---|
| [**Damocles**](games/4-released/damocles/README.md) | — | Mercenary II: Damocles (Novagen) |
| [**Flood**](games/4-released/flood/README.md) | v1.1 | STE Blitter 1-px smooth scrolling & sprites, 25 Hz pacing, 12.5 kHz stereo Amiga DMA audio, zero-lag IKBD joystick |
| [**Hunter**](games/4-released/hunter/README.md) | v1.4 | STE Blitter polygon spans + 3D speed-ups, triple buffering, Amiga sky/dashboard & 12.5 kHz DMA SFX, HD save, Jaguar pad |
| [**Kick Off 2 + World Cup 90**](games/4-released/kick-off-2/README.md) | v1.1.1 | 50/60 Hz triple-buffered STE hardware-scrolled Amiga pitches, DMA SFX, radar scales, 1 MB 50 Hz floppy edition, TT/Falcon support |
| [**Mercenary: Escape From Targ**](games/4-released/mercenary/README.md) | — | Mercenary (Novagen, 1986) |
| [**Mercenary III: The Dion Crisis**](games/4-released/mercenary-3/README.md) | v1.2 | Multi-tab HUD overlay (map, inventory, Benson log, teleports, public transport), 4-slot quick save/load, HD/VHD/720 KB floppy |
| [**Midwinter**](games/4-released/midwinter/README.md) | v1.3 | 5 Hz real-time world + 25 Hz interpolated view, direct controls, 3D speed-ups & detail modes, static skip, Jaguar pad |
| [**Midwinter II: Flames of Freedom**](games/4-released/midwinter2/README.md) | v1.7 | 5 Hz world + 25 Hz extrapolation across all 22 vehicles, direct controls, 3D speed-ups & detail modes, Amiga STE DMA audio, Jaguar pad |
| [**Moonshine Racers**](games/4-released/moonshine-racers/README.md) | v1.4.2 | Fixed 10 steps/s (plus 2× variant), extra interpolated frames, new top-bar HUD, STE Blitter sprites, custom campaigns & track editor |
| [**Nebulus**](games/4-released/nebulus/README.md) | v1.2 | Input-lag & IKBD stall fixes, shot hit-box & lift fixes, toggleable trainers, in-game level & campaign editor |
| [**Overlander**](games/4-released/overlander/README.md) | v1.0.1 | Unpacked 5-machine PRG (ST–Falcon), STE Blitter acceleration, 25 fps pacing, 12.5 kHz stereo Amiga DMA audio, STE sky gradients |
| [**Player Manager**](games/4-released/player-manager/README.md) | v1.5.10 | 4-country 1989–90 leagues, native Kick Off 2 match engine with 50 fps Amiga STE pitches & DMA SFX, 1–4P hotseat, custom nation editor & honours |
| [**Populous**](games/4-released/populous/README.md) | v1.1 | Fixed 5 turns/s clock, faster rendering & low-detail mode, STE DMA SFX, keyboard shortcuts & hover tooltips, TT/Falcon fixes |
| [**Populous II**](games/4-released/populous-2/README.md) | v1.1 | Fixed 6.25 turns/s clock, 60 Hz/NTSC fix, STE Blitter & DMA SFX, triple buffering, restored HD/floppy save, 512 KB low-RAM floppy |
| [**Powermonger**](games/4-released/powermonger/README.md) | v1.3 | Fixed 4 ticks/s clock, STE Blitter & DMA SFX, triple buffering, native HD conversion, tooltips/hotkeys/detail mode, Mega STE 16 MHz |
| [**Powermonger: World War One Edition**](games/4-released/powermonger-ww1/README.md) | v1.0 | Standalone HD & floppy (no key-disk/protection), fixed 4 ticks/s clock, STE Blitter & DMA SFX, triple buffering, tooltips/hotkeys |
| [**Seconds Out**](games/4-released/seconds-out/README.md) | v1.4 | STE Blitter 50 fps engine with arcade juice, 5-act Career mode & newspaper, tactical stamina/daze, rebalanced AI, 2P Versus |
| [**Sensible Player Manager**](games/4-released/sensible-player-manager/README.md) | v1.5.3 | Custom Nation Editor, 4-country 1989–90 leagues, 1–4P hotseat & head-to-head, 50 fps Amiga STE Kick Off 2 engine, fitness & honours |

### Done (staged for release)

| Game | Version | Summary |
|---|---|---|
| [**Entombed**](games/3-done/entombed/README.md) | v2.7 | Locked 50/60 fps STE spiral rolling buffer, 12.5 kHz DMA SFX, 4096-color lighting, Jaguar pad, speedrun mode & Tomb Architect editor |
| [**Mouse Trap**](games/3-done/mouse-trap/README.md) | — | Micro Value / Tynesoft (1987) |

### In progress

#### Active

| Game | Summary |
|---|---|
| [**Double Dragon Arcade**](games/2-in_progress/double-dragon-arcade/README.md) | Ground-up native 68000 Atari STE port of the Technos arcade game targeting 1 MB STE (TOS 1.62) at 50 fps |

#### Late (`games/2-in_progress/3-late/`)

| Game | Summary |
|---|---|
| [**Dungeon Master**](games/2-in_progress/3-late/dungeon-master/README.md) | v2.0 in progress: live automap with an explored-floor overview, compass and searchable named pins with editable notes, `DMEDIT.PRG` editor with illustrated tools and object inspector, keyboard stack selection, recent objects, canvas duplication, side-by-side backup recovery, campaign previews and named slots with location maps and party summaries, visual CSB target selection and eight-step CSB undo, directional stereo DMA audio, CSB campaign and party transfer, multi-slot saves, `WASD+Q/E` & Blitter 3D speedup |
| [**Flood 030**](games/2-in_progress/3-late/flood-030/README.md) | v0.7: dedicated 68030 edition targeting Atari TT030 and Falcon 030 |
| [**Gods**](games/2-in_progress/3-late/gods/README.md) | All 4 Copylock traps fixed, 25 fps STE hardware scrolling & Blitter sprites, Amiga Nation 12 & SFX DMA audio |
| [**Mad Professor Mariarti**](games/2-in_progress/3-late/mad-professor-mariarti/README.md) | v1.1: relocatable GEMDOS STE/Mega STE/Falcon enhancement with plain ST fallback |
| [**Mega Lo Mania**](games/2-in_progress/3-late/mega-lo-mania/README.md) | Bullfrog classic (late in-progress, HD/VHD/floppy builds) |
| [**Operation Stealth**](games/2-in_progress/3-late/operation-stealth/README.md) | Delphine Software adventure (English/FR/ES/IT HD/VHD/floppy builds) |

#### Mid (`games/2-in_progress/2-mid/`)

| Game | Summary |
|---|---|
| [**Brutal Kick Off**](games/2-in_progress/2-mid/brutal-kick-off/README.md) | v1.0: STE hybrid fusing Kick Off 2 (`KO2STE`) with live relocated Speedball 2 simulation & PSG SFX |
| [**Powerdrome**](games/2-in_progress/2-mid/powerdrome/README.md) | v1.5: triple-buffered, AI interpolation, 2-ch turbine mixer, JagPad, MIDI/RS-232 & Track 6 records |
| [**Sensible Kick Off**](games/2-in_progress/2-mid/sensible-kick-off/README.md) | v1.0: STE hybrid fusing Kick Off 2 (`KO2STE`) with Sensible Soccer v1.1 sprites, physics, music & Amiga SFX |
| [**Super Hang-On**](games/2-in_progress/2-mid/super-hang-on/README.md) | v1.1: enhanced Sega/Electric Dreams arcade racer |
| [**Toyota Celica GT Rally**](games/2-in_progress/2-mid/toyota-celica-gt-rally/README.md) | v1.1: GEMDOS HD, standalone 8 MB ACSI `.vhd`, and 720 KB floppy edition of Gremlin's rally game |

#### Early (`games/2-in_progress/1-early/`)

*(None currently.)*

#### Paused (`games/2-in_progress/0-paused/`)

| Game | Summary |
|---|---|
| [**3D Construction Kit**](games/2-in_progress/0-paused/3d-construction-kit/README.md) | Freescape II 3D game creation suite (`3DKIT.PRG` + `RUNNER`); reverse engineering & VBL budget profiling |
| [**Austerlitz**](games/2-in_progress/0-paused/austerlitz/README.md) | MirrorSoft (1990) |
| [**Black Lamp**](games/2-in_progress/0-paused/black-lamp/README.md) | v2.0: STE/Mega STE/Falcon enhancement with 5/5 automated autopilot checks passing |
| [**Castle Master**](games/2-in_progress/0-paused/castle-master/README.md) | 10-patch Freescape build (+97.5% to +138.6% speedup on 1 MB STE, Falcon VIDEL/palette fixes, `dt`-scaled movement) |
| [**Fire and Ice**](games/2-in_progress/0-paused/fire-and-ice/README.md) | Graftgold platformer; intake & 1 MB STE VBL budget analysis |
| [**Speedball 2: Brutal Deluxe**](games/2-in_progress/0-paused/speedball-2/README.md) | Working STE enhancement build (DMA audio + Blitter sprite/arena hooks, plain ST fallback) |

### Abandoned

| Game | Status | Summary |
|---|---|---|
| [**Chase HQ**](games/0-abandoned/chase-hq/README.md) | Abandoned | Taito arcade racer (parked) |
| [**Double Dragon**](games/0-abandoned/double-dragon/README.md) | Abandoned | Original ST port patch (superseded by [`double-dragon-arcade`](games/2-in_progress/double-dragon-arcade/README.md)) |
| [**F-19 Stealth Fighter**](games/0-abandoned/f19-stealth-fighter/README.md) | Abandoned | Unified 1 MB ST/STE 9-Theater Architecture (parked) |
| [**Goal!**](games/0-abandoned/goal/README.md) | Abandoned | Dino Dini / Virgin Interactive (1993, parked) |
| [**Italy 1990**](games/0-abandoned/italy-1990-codemasters/README.md) | Abandoned | Locked 25 fps full-width 320×168 STE scrolling, pitch radar, and Kick Off 2–inspired AI, slide tackles & gameplay overhaul |
| [**Little Computer People**](games/0-abandoned/little-computer-people/) | Abandoned | VBL timer-mirror optimization, 2nd Little Computer Person via cooperative coroutines, HD/VHD & 720 KB floppy packaging (v0.4) |

Upcoming games are listed in [`games/1-queue/README.md`](games/1-queue/README.md).

## How it was done (openly)

The work was done by a human directing an AI coding agent, Claude, in the [omp](https://github.com/can1357/oh-my-pi) harness, with several sub-agents working in parallel on research, patching and testing. The method is designed so that **nothing is taken on trust**:

- Every claim in the notes cites either a disassembly line or raw emulator output. Unverified statements are marked `[INFERENCE]`.
- Every patch has to pass these gates before it is switched on:
  - **Its original bytes are verified:** the patcher applies all patches or none, and leaves a marker in RAM.
  - **It draws a byte-identical picture:** both or all three screen buffers are compared against the unpatched game at the same frame, from the same saved machine state (for speed-only patches).
  - **It speeds things up measurably:** CPU cycles per frame and frames per second.
  - **It cold-boots** from the desktop into gameplay on several machines (ST, STE, Mega STE, TT with TOS 3.06, Falcon with TOS 4.04) and RAM sizes (1, 2 and 4 MB and more).
- Agents' findings were re-checked live before anything was built on them. Some were wrong, and the notes record where.

The agent "skills" in [`.omp/skills/`](.omp/skills/) capture the method, the emulator harness and the hard-won traps. They are written for the AI to read, but they work as a human guide too.

## Layout

| Path | What |
|---|---|
| `tools/stharness.py` | Headless [Hatari](https://www.hatari-emu.org/) harness. Each instance gets a private Xvfb display, so input injection never touches your desktop. It handles snapshots, scripted mouse and keyboard input, fps, CPU profiles, world-speed measurement and deterministic A/B frame capture. |
| `tools/m68dis.py` | 68000 disassembler for RAM dumps, with call-target labels, xrefs, callers and per-address profile cycles (uses [capstone](https://www.capstone-engine.org/)). |
| `tools/hwscan.py` | Machine checklist up front: scans a 68000 RAM dump (with a code range) or a TOS program for ST-machine-specific hardware access (YM mirrors, blitter, DMA sound, joypad ports, Mega STE cache, TT/Falcon registers, `$ff820a` sync, MFP, ACIA, vector writes), following `lea`/`movea`/`d(An)` bases, with a risk level and a one-line note per access. |
| `tools/pp_depack.py`, `tools/fire_depack.py` | Unpackers for PP's self-extracting `RUNME.TOS` and Fire-packed binaries. |
| `tools/check_floppy.py`, `tools/psgcheck.py` | Release validators for floppy geometry/BPB/`.msa` pairing and YM2149 Port A drive-select safety. |
| `tools/make_game_vhds.py`, `tools/make_hd_image.py` | Builders for standalone auto-booting 8 MB `.vhd` hard-disk images and multi-game HD images. |
| `.omp/skills/` | Method, harness, PP-conversion internals, floppy packaging and delegation rules. |
| `games/4-released/` | Released games. Each folder contains `README.md`, `patches/`, `tools/`, `work/notes/`, and (where written) `REPORT.md` and `PLAN.md`. |
| `games/3-done/` | Games declared ready and staged for release. |
| `games/2-in_progress/` | Games in development, organized into `0-paused/`, `1-early/`, `2-mid/`, and `3-late/` (plus active unsorted titles). |
| `games/1-queue/` | Upcoming games: one folder per game with a `README.md` (source, file list, loader type) and early notes; see [`games/1-queue/README.md`](games/1-queue/README.md). |
| `games/0-abandoned/` | Games and notes for parked work. |
| `tos/` | Empty: put your TOS images here (see [`tos/README.md`](tos/README.md)). |
| `hd/` | Git-ignored except its README: a hard-disk driver you supply (e.g. HDDRIVER), for games whose loader needs a real ACSI disk or for building `.vhd` images. |
| `games/*/*/alt/` | Git-ignored: other versions of a game you own (e.g. the Amiga release or alternate ST floppies), used as reference or as a source of assets at build time. |

## Getting the game files

Each game's `README.md` lists the exact source version (such as PP's HAGA/Gamex hard-disk conversions, original ST/STX floppies, coverdisks, or optional Amiga ADFs) along with the expected files and their MD5 sums, which you need to obtain yourself. The patch tools verify every original byte they replace and refuse to build against anything else.

For example, in `games/4-released/midwinter2`:

```sh
cd games/4-released/midwinter2
python3 tools/mw2patch.py verify           # checks your files against the expected original bytes
python3 tools/mw2patch.py build            # patched HD copy in build/game/ (originals untouched)
python3 tools/mw2patch.py build --floppy   # patched floppy images in build/floppy/
tools/play.sh                              # run it in Hatari (needs TOS images in ../../../tos)
```

Requirements:
- Linux, Python 3.10+, `hatari` (2.6+), `vasmm68k_mot` (vasm, Motorola syntax) for assembling patches;
- for the test harness: `Xvfb`, `xdotool` and Python `capstone` + `Pillow`.
- optional, for TT and Falcon: Hatari 2.6.x draws a TT/Falcon screen with one palette per frame, so mid-screen palette changes
  (Midwinter 2's dashboard, Hunter's sky) don't show there. With a Hatari build that renders TT/Videl palettes per scanline, put
  `HATARI_TTF=/path/to/that/hatari` in `dist/hatari.local` (git-ignored) or set `HATARI=` for one run; `dist/run_tt.sh`,
  `run_falcon*.sh`, `rec_tt.sh`, `rec_falcon*.sh` and the test harnesses then use it. Without it they use the system `hatari`.

## Credits and legal

All original games, artwork, audio, and trademarks remain the property of their respective copyright holders:

- *Midwinter* and *Midwinter II: Flames of Freedom* are © Maelstrom Games / Rainbird / MicroProse.
- *Populous*, *Populous II: Trials of the Olympian Gods*, *Powermonger*, *Powermonger: World War One Edition*, and *Flood* are © Bullfrog Productions / Electronic Arts.
- *Hunter* is © Paul Holmes / Activision.
- *Moonshine Racers* is © Peak Star / Millennium Interactive.
- *Nebulus* (*Tower Toppler*) is © John M. Phillips / Hewson Consultants.
- *Player Manager* and *Kick Off 2* are © Dino Dini / Anco Software.
- *Seconds Out* is © Tynesoft.
- *Entombed* is © Nick Concannon (*ST Format* Issue 30 coverdisk).
- *Gods* is © The Bitmap Brothers / Renegade (title music *"Into The Wonderful"* by Nation 12).
- *Italy 1990* is © Codemasters.
- *Overlander* is © Elite Systems International Ltd. (Atari ST by Darren Pegg, Gary Tonge, Peter Tattersal & Jas. C. Brooke; Amiga audio by Mark Cooksey).
- Hard-disk conversions (`RUNME.TOS`, `HAGA`, `START.TOS`, Gamex) are by **PP**. Alternate floppy bases used by specific builders are credited to their respective preservation/crack groups (Atari Legend, Paper Bag, ICS, Hotline).
- TOS is © Atari Corp. EmuTOS is GPL and available from its project. HDDRIVER is © Uwe Seimet.
- None of the above files or ROMs are included here. This repository contains only original tools, patch source code, and analysis notes. Notes and patches necessarily quote short byte sequences and disassembly of the games for interoperability and documentation.
- The code and documentation in this repository are released under the MIT licence (see [`LICENSE`](LICENSE)).
