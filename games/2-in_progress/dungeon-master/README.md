# Dungeon Master Enhanced (`DMHAGA`)

- **Slug:** `dungeon-master`
- **Status:** **in progress** (Phases 1–6 automap + Phases A–D `DMEDIT.PRG` editor, party carry-over, `DM_Campaign_Disk.st` & Entrance Door `CAMPAIGN`/`EDITOR` menu complete; ready for review/promotion)
- **Base:** `originals/DMHAGA` (v1.2 English, PP's HAGA Jan 2013 conversion; `originals/DM_ADMA` kept untouched for future DMA audio reference)
- **Mission:** Real-time, spoiler-safe scrollable parchment automap with hover-inspect, Hall of Champions champion mirror names, right-click pins, pitch-blackness gating, `FILES/DMMAP.DAT` sidecar persistence, plus a standalone 68000 Dungeon Editor/Launcher (`DMEDIT.PRG`) launched directly from the Entrance Door (`CAMPAIGN` / `EDITOR` buttons), party carry-over (`DMIMPORT.TMP`), and 720 KB Campaign Disk (`DM_Campaign_Disk.st`) with `CRYPT.DUN` across ST, STE, Mega STE, TT030, and Falcon 030.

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

## Entrance Door Custom Menu (`CAMPAIGN` / `EDITOR`)

Two carved stone buttons sit below `RESUME` on the right stone pillar of the Entrance Door screen (backed by a legal `Mshrink(1536)` `RUNME #1` TOS loop controller + `$000C9000..$000C97FF` backup trampoline so switching works cleanly across 1 MB+ STfm / STE / Mega STE / TT030 / Falcon 030 with zero leak):

- **`CAMPAIGN` (amber gem):** Opens `DMEDIT.PRG -C` ("DUNGEON ARCHITECT - CAMPAIGNS"), pre-selecting the active campaign (or first custom `.DUN`, e.g. `CRYPT.DUN`). Pressing `[Q] BACK DOOR` / `Esc` returns straight to the Entrance Door; pressing `Enter` / `[P] PLAY` relaunches the Entrance Door with the selected campaign active.
- **`EDITOR` (silver gem):** Opens `DMEDIT.PRG -E` directly into the parchment Dungeon Editor (loading the active campaign `.DUN` if one is configured, otherwise a fresh template).
- **Active Campaign Badge:** When a custom campaign is active (`FILES\DMACTIVE.CFG`), its uppercase filename (e.g. `CRYPT.DUN`) appears in a recessed dark stone inset directly beneath `EDITOR`.

## `DMEDIT.PRG` — Dungeon Architect (Launcher & Custom Dungeon Editor)

Accessible from the Entrance Door **`CAMPAIGN`** / **`EDITOR`** buttons or standalone via `C:\DMEDIT.PRG` from the root of `build/hd/` (pure 68000, `41,056 B`, STfm / STE / Mega STE / TT030 / Falcon 030, 1 MB+ RAM). Uses pure raw Atari ST v1.2 `DUNGEON.DAT` format (`.DUN` files compatible with DMute / CSBuild) with automatic `LEVEL_DESCS` compilation, validation, and an `Mshrink(768)` + `Pexec("RUNME.TOS")` trampoline (or `Pterm(42)` Back Door return when launched from the Entrance Door) so launching DM works safely on 1 MB machines.

- **Launcher & Campaign Disk Manager:** Lists `ORIGINAL DUNGEON`, `FILES\CUSTOM\*.DUN`, and `A:\*.DUN` (deferred `etv_critic`-guarded floppy probe for fast TOS 1.04 startup).
  - `Up`/`Down` or click: Select dungeon · `Enter`/`P`: Play (writes `FILES\DMACTIVE.CFG` or clears for original)
  - `I`: Toggle party carry-over (native 68000 `DMGAME.DAT` XOR decryptor -> `DMIMPORT.TMP`) · `G`: Toggle keep gear
  - `E`: Edit selected `.DUN` · `N`: New template dungeon · `C`: Copy selected `.DUN` `HD <-> A:` (with `Dfree()` flush) · `R`: Rescan `A:\` · `Q`/`Esc`: Quit
- **Interactive Editor (15×11 parchment canvas, 1–14 floors up to 32×32):**
  - **Mouse & Keyboard:** Mouse hover/click/left-drag (continuous paint for Wall/Floor/Pit/False Wall), right-click erase/cancel, `Arrows` (cursor + auto-pan), `Space`/`Enter` (apply tool), `Backspace` (erase tile entities / cancel wire), `Esc` (cancel wire / back to Launcher).
  - **10 Tools:** `1` Wall · `2` Floor · `3` Door (EW/NS wood & portcullis) · `4` Stair (auto-creates next floor + aligned stairs up) · `5` Pit (open/closed/invisible) · `6` Teleporter (2-step src→dst) · `7` False Wall (closed/open, cyan corner pip) · `8` Start (place/rotate on L0) · `9` Wire (8 smart presets: pad open/toggle, hidden pad, btn toggle, secret btn, iron/gold/turquoise keyhole + live cyan rubber-band & connected target overlay) · `0` Object (wall sign, Champion Mirror, fountain, 10 monsters, weapons, potions, keys, food/gear, chest w/ VI potion + gold coin, clear tile).
  - **Utilities:** `[`/`]` prev/next floor · `+` add floor · `Z` cycle size (`16→24→32→16`) · `F` rename filename (8.3 `.DUN`) · `A` toggle save destination (`HD:` / `A:\`) · `I` inspect tile modal (`D` deletes all entities on tile) · `V` validate · `S` save · `T` save & playtest immediately.
- **Starter Campaign Disk (`build/DM_Campaign_Disk.st`, 720 KB FAT12):** Ships with **`CRYPT.DUN`** ("The Crypt of Ashes", `1,903 B`, 3 floors: 4 custom Champion Mirrors, secret switch, Gold & Turquoise keyholes, chest, fountain, monsters, return portal) and `README.TXT`. Per-dungeon saves/automaps are isolated as `<NAME>.SAV` and `<NAME>.MAP` and never overwrite `DMGAME.DAT` / `DMMAP.DAT`.

## Build & Verification Tooling

```sh
python3 games/2-in_progress/dungeon-master/tools/build_hd.py            # Assemble DMMAP.BIN (17,256 B) + DMEDIT.PRG (41,056 B) + CRYPT.DUN & patch build/hd/
python3 games/2-in_progress/dungeon-master/tools/build_campaign_disk.py # Compile CRYPT.DUN (1,903 B) & build/DM_Campaign_Disk.st (737,280 B)
python3 games/2-in_progress/dungeon-master/tools/verify_door_menu.py    # Verify Entrance Door CAMPAIGN/EDITOR/badge/Back Door on 5/5 machines
python3 games/2-in_progress/dungeon-master/tools/verify_phase2.py       # Verify GEMDOS configs + automap/smooth-scroll/Blitter proof
python3 games/2-in_progress/dungeon-master/tools/verify_phase5.py       # Verify Save/Resume, Hook #6, vanilla fallback & .vhd crash-kill
python3 games/2-in_progress/dungeon-master/tools/verify_phase_ab.py     # Verify A:\CRYPT.DUN isolation & DMIMPORT.TMP party carry-over
python3 games/2-in_progress/dungeon-master/tools/verify_phase_c1.py     # Verify full carry-over HUD + DMEDIT Launcher/Copy/Import/Pexec
python3 games/2-in_progress/dungeon-master/tools/verify_phase_c2.py     # Author MYTEST.DUN in DMEDIT, save A:\, live playtest + ST/TT/Falcon boots
python3 games/2-in_progress/dungeon-master/tools/dm_dungeon_lib.py      # Byte-exact v1.2 DUNGEON.DAT library, compiler, validator & save extractor
python3 games/2-in_progress/dungeon-master/tools/dm_dump_map.py         # Decode all 14 floors + Hall of Champions mirrors from RAM dump
```

## Source Files (`originals/`, untouched)

- `DMHAGA/` — 10 files, 749,498 bytes (PP HAGA v1.2 English, `RUNME.TOS` + `HAGA` + `FILES/{D15RF.FIC,D15RH.FIC,DMLA,DRD}`).
- `DM_ADMA/` — 14 files, 1,021,825 bytes (PP STE DMA audio variant, reference only).
