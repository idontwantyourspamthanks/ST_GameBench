# Dungeon Master Enhanced (`DMHAGA`)

- **Slug:** `dungeon-master`
- **Status:** **in progress** (Phases 1–6 complete & verified across all 6 GEMDOS configs + ST/STE/Mega STE `.vhd`, including 1-pixel smooth scrolling; ready for review/promotion)
- **Base:** `originals/DMHAGA` (v1.2 English, PP's HAGA Jan 2013 conversion; `originals/DM_ADMA` kept untouched for future DMA audio reference)
- **Mission:** Real-time, spoiler-safe scrollable parchment automap with hover-inspect, Hall of Champions champion mirror names, right-click pins, pitch-blackness gating, and `FILES/DMMAP.DAT` sidecar persistence across ST, STE, Mega STE, TT030, and Falcon 030.

See [`PLAN.md`](PLAN.md) for the locked-in design spec and phased roadmap, and [`work/notes/RE_MAP.md`](work/notes/RE_MAP.md) for all verified `A4`/`A5` hooks, relocated memory map (`$0B2000` / `$0BE000` / `$0C4000`), Trap #1 `'MM'` dispatcher, `HAGA+$3900` `Dfree()` flush, and verification matrix.

## Automap Features & Controls

- **`M` / `Tab`:** Toggle real-time parchment automap (`Esc` closes). DM's dungeon clock, monsters, and audio keep running live while open.
- **Panning & Floors:** 1-pixel smooth scrolling (non-HOG Blitter on STE / Mega STE / Falcon 030; `movem.l` vertical smooth scroll + full-redraw horizontal fallback on STfm / TT030). Arrow keys / WASD glide smoothly at 50 Hz, left-mouse drag tracks 1:1, `C` / `Space` glides back to party (or snaps across floors), `[` / `]` (or `-` / `+`) switches visited floors.
- **Zero-Spoiler Rules:** False walls draw as stone until stepped through; invisible floor pads never draw; invisible pits and non-haze teleporters stay hidden until triggered; hidden wall switches stay hidden (`STONE WALL`) until actually clicked (`WALL SWITCH` + crimson pip).
- **Pitch-Blackness Gating:** Moving when active darkness is max (`darkness == 5`, light level 0) does not record new tiles or walls and shows `DARK!` in the header.
- **Hover-Inspect & Pins:** Bottom 1-line bar decodes live tile state, visible `DB2` wall inscriptions, and Hall of Champions champion mirror names (truncated cleanly before gender/stat lines). Right-click visited tiles to cycle pins (`[?]`, `[KEY]`, `[STASH]`, `[DANGER]`).
- **Persistence:** `FILES\DMMAP.DAT` (`17,936 B`, `'DMM1'` header signed with DM's 32-bit `game_tick`) saves/loads automatically alongside `DMGAME.DAT`, with `Dfree()` FAT flushing for power-off durability. Vanilla `DMGAME.DAT` saves (missing/mismatched sidecar) load safely with a fresh map.

## Running in Hatari

```sh
games/2-in_progress/dungeon-master/tools/run_ste.sh      # STE 1 MB, TOS 1.62 (default)
games/2-in_progress/dungeon-master/tools/run_st.sh       # STfm 1 MB, TOS 1.04
games/2-in_progress/dungeon-master/tools/run_megaste.sh  # Mega STE 2 MB, 16 MHz, TOS 2.06
games/2-in_progress/dungeon-master/tools/run_tt.sh       # TT030 4 MB, 32 MHz, TOS 3.06, VGA, --mmu true
games/2-in_progress/dungeon-master/tools/run_falcon.sh   # Falcon 030 4 MB, 16 MHz, TOS 4.04
games/2-in_progress/dungeon-master/tools/run_vhd.sh ste4 # Standalone 8 MB ACSI .vhd (ste4|ste|megaste|st)
games/2-in_progress/dungeon-master/tools/run_orig.sh     # Pristine originals/DMHAGA copy on STE 1 MB
```

All GEMDOS wrappers delegate to `tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]`. *(Note: TT030 standalone ACSI `.vhd` under stock `HDDRIVER.SYS` currently hits a double bus error after `D15RF.FIC` load; use GEMDOS/folder launch on TT030 and Falcon 030.)*

## Build & Verification Tooling

```sh
python3 games/2-in_progress/dungeon-master/tools/build_hd.py       # Assemble DMMAP.BIN (14,224 B) & patch build/hd/
python3 games/2-in_progress/dungeon-master/tools/verify_phase2.py  # Verify all 6 GEMDOS machine configs + features
python3 games/2-in_progress/dungeon-master/tools/verify_phase5.py  # Verify Save/Resume, Hook #6, vanilla fallback & .vhd crash-kill
python3 games/2-in_progress/dungeon-master/tools/dm_dump_map.py    # Decode all 14 floors + Hall of Champions mirrors from RAM dump
```

## Source Files (`originals/`, untouched)

- `DMHAGA/` — 10 files, 749,498 bytes (PP HAGA v1.2 English, `RUNME.TOS` + `HAGA` + `FILES/{D15RF.FIC,D15RH.FIC,DMLA,DRD}`).
- `DM_ADMA/` — 14 files, 1,021,825 bytes (PP STE DMA audio variant, reference only).
