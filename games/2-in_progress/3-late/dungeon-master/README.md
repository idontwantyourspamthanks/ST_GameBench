# Dungeon Master Enhanced (`DMHAGA`)

- **Slug:** `dungeon-master`
- **Status:** Late development. CSB fidelity and hardware review remain open.
- **Base:** `originals/DMHAGA` (v1.2 English, PP's HAGA Jan 2013 conversion; `originals/DM_ADMA` untouched)
- **Mission:** Definitive 16-bit Dungeon Master v1.2 across ST, STE, Mega STE, TT030, and Falcon 030: real-time spoiler-safe parchment automap, standalone `DMEDIT.PRG` Dungeon Architect & Campaign Manager, authentic Amiga DM v3.6 directional stereo DMA SFX, Chaos Strikes Back (`.DUN`) converter & starter pack, 4-slot saves (`SLOT 1..4`), `WASD+Q/E` + `R` last-spell quick-cast, and chunked-HOG (`$C0`, <= 0.45 ms/burst) STE/Falcon Blitter 3D rendering speedup.

See [`PLAN.md`](PLAN.md) for the locked-in design spec and phased roadmap, and [`work/notes/RE_MAP.md`](work/notes/RE_MAP.md) for all verified `A4`/`A5` hooks, relocated memory map (`$0B2000` / `$0BE000` / `$0C4000`), Trap #1 `'MM'` dispatcher, `HAGA+$3900` `Dfree()` flush, and verification matrix.

## Combined pack UX finish line

This is the feature freeze for the editor, automapper and campaign browser. Use Entombed and Mouse Trap as the visual references. Close the pass once these tasks work on a 1 MB STE at 320×200, with readable controls and no clipped text.

- Select a monster, identify it by portrait and name, stage a property change, cancel it and reopen the original value. Check an applied edit and preserve adjacent objects on disk.
- Name a pin, edit and cancel a note, find it from another floor, then save, restart and find it again. Keep hidden tiles private and existing maps readable.
- Recognise a checkpoint by its party and location. Compare a backup with the current floor, cancel safely, then restore on a disposable copy without touching saves, labels or maps.

After these checks, limit changes to reproducible usability, fidelity, compatibility and data-loss defects. Real hardware review and an uninterrupted four-path adventure remain separate acceptance work. Packaging and promotion require a separate decision.

## Automap Features & Controls

- **`M` / `Tab`:** Toggle real-time parchment automap (`Esc` closes). DM's dungeon clock, monsters, and audio keep running live while open.
- **Panning & Floors:** 1-pixel smooth scrolling (non-HOG Blitter on STE / Mega STE / Falcon 030; `movem.l` vertical smooth scroll + full-redraw horizontal fallback on STfm / TT030). Arrow keys / WASD glide smoothly at 50 Hz, left-mouse drag tracks 1:1, `C` / `Space` glides back to party (or snaps across floors), `[` / `]` (or `-` / `+`) switches visited floors. While the map is open each floor remembers its pan position. A newly browsed floor starts on a mapped square if one is known.
- **Explored floor** — Press `O` on the live map or click its blue title to see the current floor. The red cross marks the party on its own floor. The dotted cyan rectangle outlines the current detail view. North stays at the top. The compass shows the party’s facing when there is enough light. A dark outline separates question-mark pins from the path. The legend matches each coloured marker to its pin. Hover over a path to see its coordinates and pin. Click to centre the detail view there, or press `O` or right-click to return without moving. The floor arrows and `[` / `]` still browse visited floors. Use the detail view to edit pins. The overview uses visited squares only, so hidden terrain and unvisited pins stay hidden.
- **Annotation journal** — Press `J` in either map view or click Journal below the overview. Type part of a name, note, pin label, a floor such as `L09` or a coordinate such as `X21`. Backspace edits the filter. Up and Down select, Left and Right page through eight results at a time. Click the coordinates or press Return to centre the detailed map on the pin. Escape or right-click returns without moving. Only explored tiles on visited floors are listed. Searching leaves the pins unchanged and the dungeon clock running.
- **Name a pin** — In the journal press Tab or click the right side of a row. Tab or click to switch between the 15-character name and 45-character note. Type to append, Backspace to shorten, Delete to clear the field. Return applies both fields. Escape or right-click cancels. Clear both fields to release a text slot and keep the symbol. Changing a symbol retains the text. Removing the pin removes its text. Up to 19 pins per save can have text. The game stays live, so find a quiet place to write. Save the game to keep edits.
- **Reading the map** — The editor and live map share the same terrain symbols. A gold arrow marks stairs up, a cyan arrow marks stairs down, a dark opening shows an open pit, and a slotted cover shows a closed pit. A blue spiral marks a visible teleporter.
- **Zero-Spoiler Rules:** False walls draw as stone until stepped through; invisible floor pads never draw; invisible pits and non-haze teleporters stay hidden until triggered; hidden wall switches stay hidden (`STONE WALL`) until actually clicked (`WALL SWITCH` + crimson pip).
- **Pitch-Blackness Gating:** Moving when active darkness is max (`darkness == 5`, light level 0) does not record new tiles or walls and shows `DARK!` in the header. The direction arrow and floor history remain available. When browsing another floor, the header shows the party floor. Press `C` to return.
- **Hover-Inspect & Pins:** Bottom 1-line bar decodes live tile state, visible `DB2` wall inscriptions, and Hall of Champions champion mirror names (truncated cleanly before gender/stat lines). Click a visited square without dragging, or point at it and press `P`, to open Mark Tile. The blue highlight identifies the current pin. Gold lines mark the choice under the mouse. The footer previews the change, such as `CHANGE [KEY] TO [WATER]`. Moving away restores the shortcuts and leaves both pins untouched. Each symbol matches the one shown on the map. Click a label or press `1`–`8` to assign a pin, `0` to clear it, or Escape or right-click to cancel. The game continues while the menu is open. Drag to pan. Right-click visited tiles outside the menu to cycle pins (`[?]`, `[KEY]`, `[STASH]`, `[DANGER]`, `[PUZZLE]`, `[WATER]`, `[EXIT]`, `[BOSS]`, then clear). Press `N` to step through pinned squares on this floor in reading order. The pointer moves to the pin so the footer can identify it. Click the three tabs at the top right to find the next pin, return to the party or close the map. Hover over a tab for its shortcut and effect.
- **Persistence:** `FILES\DMMAP.DAT` (`17,936 B`, or `19,152 B` with pin text, `'DMM1'` header matched to DM's 32-bit `game_tick`) saves/loads automatically alongside `DMGAME.DAT`, with `Dfree()` FAT flushing for power-off durability. Vanilla `DMGAME.DAT` saves (missing/mismatched sidecar) load safely with a fresh map. Keep the map and game save together. Older builds cannot preserve pin text when resaving.

## v2.0 Enhancements

- **Directional Stereo DMA Audio (`tools/build_sfx.py` -> `FILES/DMSFX.BIN`, `53,652 B`):**
  - 21 authentic 6,258 Hz 8-bit signed PCM samples extracted from Amiga Dungeon Master v3.6 `Graphics.DAT` (DC-bias removed, trailing sentinel stripped, even-aligned).
  - Computes distance-attenuated L/R stereo gains (`1..16`) from sound `(dx, dy)` relative to party position & facing; plays via STE/Mega STE LMC1992 Microwire (`$0401` mix DMA+YM) and bus-error-guarded Falcon 030 crossbar (`$ff8930=$0001`, `$ff8937=$03`), with 68030 D-cache flush before DMA start.
  - **2 MB+ (`audio_mode=2`):** Full `DMSFX.BIN` resident at `$00100000` (32 KB stereo DMA buffer at `$00110000`). **1 MB STE (`audio_mode=1`):** Validated sound bank resident at `$A4000` after new game or load, fallback cache at `$CD500` (7,712 B), stereo DMA buffer at `$000C9800` (`15,488 B`). **STfm (`audio_mode=0`):** Original YM2149 audio untouched.
  - Verified pan symmetry on 4 MB STE: `LEFT` `L=13 R=2 (ampL=6074, ampR=911)`, `RIGHT` `L=2 R=13 (ampL=911, ampR=6074)`, `FRONT` `L=9 R=9 (ampL=4210, ampR=4210)`.
- **Chaos Strikes Back (CSB) Converter & Starter Pack (`tools/csb_convert.py`):**
  - Converts Replicants CSB `.st` disks (FTL `0x8104` decompressor + `MINI.DAT` embedded `DUNGEON_HDR` scanner + free-record compactor/OID remapper) into DM v1.2-compatible `.DUN` files: `CSBPRIS.DUN` (`2,622 B`, 2 levels) and `CSB.DUN` (`29,199 B`, 11 levels, 0 broken links).
  - Quick start uses `FILES/CSBPARTY.IMP` (3,212 bytes) with AIRWING, AROC, TALON and LETA, original Prison portraits and no equipment.
  - Generic CLI importer: `python3 games/2-in_progress/3-late/dungeon-master/tools/csb_convert.py <in.st|in.dat> -o <out.dun>`.
- **Multi-Slot Saves (`SLOT 1..4`):**
  - Carved-stone gold-framed `SLOT 1..4` pill on the Entrance Door (`x=242..310, y=168..183`, hitbox `$00CD`) plus SaveDialog button 3 (`SAVE SLOT 1..4`, replacing `FORMAT FLOPPY`) redirect saves/loads to `DMGAME[2..4].DAT` / `DMMAP[2..4].DAT` (or `<STEM>[2..4].SAV/.MAP` for custom campaigns).
- **Modern Controls (`WASD+Q/E` + `R` Last-Spell Quick-Cast):**
  - Active dungeon play remaps `W/S/A/D/Q/E` to forward/back/strafe/turn keys (`OFF_MOVE_KEYS != 0`).
  - `CastSpell` hook records queued runes per champion; pressing `R` casts queued runes or replays the champion's last cast spell.
- **Chunked-HOG STE/Falcon Blitter 3D Viewport Speedup (`$00b7fe` & `$01311e`):**
  - `VBL_COPY` (`A5+$0DAC`): 136 single-row HOG bursts to let Timer B service the palette split, guarded by `blt_busy` + busy bit so VBL never preempts foreground Blitter ops.
  - `BitBlt` (`A5+$86CC`): handles **both** opaque (`d0 < 0`, 4 passes/strip) and **all transparent colors `0..15`** (including DM's hottest 3D corridor path `d0 == 10`, 12 passes/strip via 1-plane mask at `$000C8700` with zero `tmp_buf`, `XCOUNT >= 2` avoiding real-hardware `XCOUNT==1 && NFSR==1` quirk, non-overlap check, `max_rows = 32 / XCOUNT` with a one-row minimum).
  - Mega STE 16 KB external cache preserved (`$FFFF8E21.w` probe sets `blt_3d_en = 0` on Mega STE so 16 MHz cache is never flushed by 3D Blitter passes; `blt_3d_en = 1` on STE & Falcon).
  - **Historical benchmark before shortening the bursts (`diffs = 0 / 32,000 B` on both HoC and Corridor `physbase`):** `BitBlt+DMMAP` cycles over 125 VBLs dropped **`7.48M -> 5.81M` (-22.3%)** in HoC-idle and **`11.85M -> 8.76M` (-26.1%)** in Corridor-idle.

## Running in Hatari

```sh
games/2-in_progress/3-late/dungeon-master/tools/run_ste.sh      # STE 1 MB, TOS 1.62 (default)
games/2-in_progress/3-late/dungeon-master/tools/run_st.sh       # STfm 1 MB, TOS 1.04
games/2-in_progress/3-late/dungeon-master/tools/run_megaste.sh  # Mega STE 2 MB, 16 MHz, TOS 2.06
games/2-in_progress/3-late/dungeon-master/tools/run_tt.sh       # TT030 4 MB, 32 MHz, TOS 3.06, VGA, --mmu true
games/2-in_progress/3-late/dungeon-master/tools/run_falcon.sh   # Falcon 030 4 MB, 16 MHz, TOS 4.04
games/2-in_progress/3-late/dungeon-master/tools/run_vhd.sh ste4 # Standalone 8 MB ACSI .vhd (ste4|ste|megaste|st)
games/2-in_progress/3-late/dungeon-master/tools/run_orig.sh     # Pristine originals/DMHAGA copy on STE 1 MB
```

All GEMDOS wrappers delegate to `tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]`. *(Note: TT030 standalone ACSI `.vhd` under stock `HDDRIVER.SYS` currently hits a double bus error after `D15RF.FIC` load; use GEMDOS/folder launch on TT030 and Falcon 030.)*

## Pre-Door Title Selector & Dual Entrance Doors

Booting `RUNME.TOS` opens an authentic 16-color Atari ST pixel-art diptych (`FILES/TITLE.PI1`, `32,034 B`, built by `tools/build_title_art.py` from real FTL *Dungeon Master* and *Chaos Strikes Back* artwork) via `DMEDIT.PRG -M`:

- **`1. DUNGEON MASTER` (emerald gem):** Launches the clean, original FTL *Dungeon Master* Entrance Door with lush emerald ivy restored (extra `CAMPAIGN` / `EDITOR` buttons removed), keeping `SLOT 1..4` and a discreet `MENU` link (`Esc` or click `MENU` returns to the Title Selector).
- **`2. CHAOS STRIKES BACK` (crimson ruby gem):** Launches the authentic *Chaos Strikes Back* Entrance Door (`FILES/CSBDOOR.PI1`, `32,034 B`, cracked rune doors + 4 skulls with glowing crimson Chaos sigil + carved `PRISON`, `RESUME`, and `CHAOS` buttons), keeping automap, directional stereo DMA SFX, Blitter 3D speedup, and `SLOT 1..4`.
  - **`PRISON`:** Starts `CUSTOM\CSBPRIS.DUN` (2 levels, empty hall).
  - **`CHAOS`** starts on level 4 at (22,18), facing south in darkness. If Prison or DM saves exist on the HD, select a party after choosing title option 2, then choose CHAOS at the door. Use 1–4 for Prison slots or 5–8 for DM slots. Equipment stays behind. Choose 0 for the regular door and quick start.
  - **`RESUME`:** Resumes `CUSTOM\CSB[2..4].SAV`.
- **`3. CUSTOM CAMPAIGN` (gold gem):** Opens the `DMEDIT.PRG` Campaign Picker (`[Q] BACK MENU` returns to the Title Selector). When a non-CSB custom `.DUN` (e.g. `CRYPT.DUN`) is selected, the DM Entrance Door shows its centered basename above `SLOT 1`.

## `DMEDIT.PRG` — Dungeon Architect (Launcher & Custom Dungeon Editor)

Accessible via **`3. CUSTOM CAMPAIGN`** on the Title Selector or standalone via `C:\DMEDIT.PRG` from the root of `build/hd/` (pure 68000, STfm / STE / Mega STE / TT030 / Falcon 030, 1 MB+ RAM). Uses pure raw Atari ST v1.2 `DUNGEON.DAT` format (`.DUN` files compatible with DMute / CSBuild) with automatic `LEVEL_DESCS` compilation, validation, and an `Mshrink(768)` + `Pexec("RUNME.TOS")` trampoline (or `Pterm(42)` / `Pterm(0)` when launched from the loop controller) so launching DM works safely on 1 MB machines.

- **Launcher & Campaign Disk Manager:** Lists `ORIGINAL DUNGEON`, `FILES\CUSTOM\*.DUN`, and `A:\*.DUN` (deferred `etv_critic`-guarded floppy probe for fast TOS 1.04 startup).
  - Point at a campaign action to see a gold outline and its description. The illustrated campaign list shows a read-only floor preview, dimensions, floor and record counts. Under SAVES a digit means the corresponding save file exists, a dash means it is absent and a question mark means the file check failed. This checks file availability only. Choose a slot at the entrance door as usual. Use Left/Right or the floor arrows to browse the maps without changing the starting level. The CSB adventure preview opens on level 4. Previous and Next scroll through campaigns.
  - `Up`/`Down` or click: Select dungeon · `Enter`/`P`: Play (writes `FILES\DMACTIVE.CFG` or clears for original)
  - `I`: Toggle party carry-over (native 68000 `DMGAME.DAT` XOR decryptor -> `DMIMPORT.TMP`) · `G`: Toggle keep gear
  - `E`: Edit selected `.DUN` · `N`: New template dungeon · `C`: Copy selected `.DUN` `HD <-> A:` (with `Dfree()` flush) · `R`: Rescan `A:\` · `Q`/`Esc`: Quit
  - **Save summaries** — Press S, click the Saves heading or click the save indicators. Each readable party shows its saved level, X and Y, facing and champion names. The miniature shows a 15×15 area of the current dungeon design centred on the saved position. The white and red marker indicates the party. This editor preview can reveal unexplored terrain and does not show dynamic changes from the save. The browser checks the party data once per occupied slot when opened. Unreadable parties are marked unavailable. These summaries do not validate the entire dungeon or guarantee a successful resume.
  - **Save names** — Pick a slot to give it a label of up to 20 characters. An empty label clears the name. You can label a free slot in advance. The entrance shows the slot number in white and the first eight characters. Unnamed slots keep the usual numbered display. The in-game save dialog still uses numbers.
  - Labels live alongside the campaign in a separate .NAM file (DMGAME.NAM for the original). Previous label files use .N00 through .N99. Labels belong to slots and remain in place when you replace a save. They do not travel with a dungeon-only copy.
  - **Backup recovery** — Select an editable custom dungeon and press B or click Backup. Choose a .B00–.B99 file from the list, highest number first. Choose a floor in the campaign browser first. The confirmation compares that floor in both files, with dimensions, floor totals and record counts. A missing floor shows NO PREVIEW. Return keeps the existing dungeon. Back up and replace preserves the current dungeon under a free backup number, keeps the selected backup and leaves saves, maps and labels alone. A missing or unlisted dungeon still needs manual recovery. The preview checks file structure and table bounds, without testing playability.
  - Copy shows the destination drive. If a dungeon already exists there, press Return to keep it or choose Back up and replace. The old file is preserved as the first available `.B00`–`.B99` sibling after a temporary copy has been written and closed. Only the dungeon is copied. Save files and maps stay on their original drives.
- **Interactive Editor (15×11 parchment canvas, 1–14 floors up to 32×32):**
  - **Mouse & Keyboard:** Mouse hover/click/left-drag (continuous paint for Wall/Floor/Pit/False Wall), right-click erase/cancel, `Arrows` (cursor + auto-pan), `Space`/`Enter` (apply tool), `Backspace` (erase tile entities / cancel wire), `Esc` (cancel wire / back to Launcher).
  - The gold check, disk and play icons show the shortcuts V (validate), S (save) and T (playtest). The footer highlights the selected object name in gold, followed by stack size and details where space permits.
  - **10 Tools:** `1` Wall · `2` Floor · `3` Door (EW/NS wood & portcullis) · `4` Stair (auto-creates next floor + aligned stairs up) · `5` Pit (open/closed/invisible) · `6` Teleporter (2-step src→dst) · `7` False Wall (closed/open, cyan corner pip) · `8` Start (place/rotate on L0) · `9` Wire (8 smart presets: pad open/toggle, hidden pad, btn toggle, secret btn, iron/gold/turquoise keyhole + live cyan rubber-band & connected target overlay) · `0` Object (wall sign, Champion Mirror, fountain, 10 monsters, weapons, potions, keys, food/gear, chest w/ VI potion + gold coin, clear tile).
  - **Utilities:** `[`/`]` prev/next floor · `+` add floor · `Z` choose 16×16, 24×24 or 32×32 · `F` rename filename (8.3 `.DUN`) · `A` toggle save destination (`HD:` / `A:\`) · `I` inspect tile modal (`D` asks before deleting everything on the tile) · `V` validate · `S` save · `T` save & playtest immediately.
  - The gold UNSAVED label indicates a pending edit. Esc first cancels a wire in progress. Leaving with edits offers Continue, Save and Exit, or Discard and Exit. A failed save keeps the editor open. Smaller floor dimensions require confirmation as outer tiles will be cropped on save.
  - Hover over Recent, Esc, any of the ten tools or the nine action buttons for a short explanation. A gold outline tracks the pointer. The solid gold button shows the active tool. The blue row groups Validate, Save and Test.
  - **CSB copies** open at the adventure start on level 4. Paint plain walls and floors with `1` and `2`. The editor protects the start, flagged tiles and occupied tiles from painting. Keep the original dimensions and level graphics lists.
  - **Object inspector** — Press I on the canvas. CSB monsters and equipment show a fixed portrait above the editable fields. Click the portrait or press P to choose a type. Click a value to enter it, or use the adjacent minus and plus buttons. Enter applies the staged changes and Escape discards them. In the ordinary editor a selected item has a larger preview when the stack has five or fewer rows. Larger stacks retain the compact illustrated list.
  - **CSB sidebar** — CPY asks for the source object and then its destination. DUP offers another placement of your most recent object, or opens Recent if the list is empty. A cyan frame indicates targeting. Undo and Redo show how many steps are available. The selection footer shows first-member health (HP1), nonzero weapon charges (CHG), potion strength (PWR) or the object’s side when space permits.
  - **Recent objects** keeps the last five distinct copies and placements for the current editing session. Press `R` or click Recent, then choose an illustrated row with the mouse, its number or Up/Down and Return. The drawer repeats the focused name below the list so the pointer cannot obscure it. Click a destination or press Return to place it. Escape or right-click cancels. To copy with the mouse, choose Pick from Canvas, then click the source and destination squares.
  - **Canvas shortcuts** use `C` to copy the visible object and `D` to duplicate the most recent one at the cursor. In ordinary dungeons, press `I` to inspect a stack. Point at a numbered row or use Up/Down to cycle through copyable objects. The highlighted number and gold name show what Return will copy. Clicking a numbered row or pressing its number also copies it. Text and fixed features stay visible and are skipped during navigation. In CSB, cycle with `N`, then use `C` on the desired record before moving and pressing `D`.
  - **Copy limits** apply to monsters, weapons, armour, potions, chests, miscellaneous items and CSB scrolls. Copies preserve side and properties. New chests and monsters have empty inventories. Each CSB scroll gets its own text record. Ordinary scrolls and linked fixtures such as actuators use the existing editing tools. CSB copies respect floor graphics lists and support undo and redo.
  - **Floor overview** appears in the CSB sidebar. In other dungeons press `O` or click the Map / Tools header button to switch panels. It shrinks to O beside the gold UNSAVED indicator. Small maps expand to four pixels per tile. Green indicates monsters, gold indicates objects, blue indicates portals and ivory indicates stairs. The cyan outline shows your viewport. The red square marks the selected tile. Click anywhere on the level thumbnail to jump there without painting.
  - **CSB objects** open with a right-click on the canvas, `I` or the Objects button. Use `N` to cycle through the stack and its inventories. The header shows the object type, decimal index, owner index if carried, and tile coordinates. `A` opens a list of object types. Doors and teleporters require bare floor. For a new monster group, choose a resident species to copy its stats without copying its inventory.
  - **Tool illustrations** sit beside the numbered shortcuts. Move the pointer or use the arrows to inspect a square. The footer names the visible object and shows the number of additional loose objects as `+N`. Press `I` to see up to eight entries in an ordinary dungeon, with pictures and names for items and monsters. In CSB, press `N` to cycle through the records, including triggers and inventory contents. Gold marks the active property. Click its minus or plus button to adjust it, or click the value to edit it directly.
  - **Canvas illustrations** show one monster, chest or loose item per square, in that order of priority. Two gold bars mark multiple objects on the ground. Inventory contents stay hidden. Use the inspector to cycle through a stack. Unknown types and blank icons retain a small marker.
  - **Illustrated palettes** appear when adding monsters, weapons, armour, potions and miscellaneous items. Each card shows a 32×32 preview. Type part of a name, such as `BLADE`, to filter the whole category. Backspace removes one character. Click `[X]` to clear the query. Click a card or use arrows and Return. Use `[` and `]` to change pages. Escape cancels the picker. Press `P` or click the inspector picture to change an existing type. The inspector limits monster choices to the floor’s graphics list. Changing species retains the original group’s health. Ordinary dungeon presets keep their numbered shortcuts.
  - **Properties** are staged until you press Return or click Apply. Select a row with Up/Down and change it with Left/Right or the on-screen minus and plus controls. Click the value or press `E` to toggle a switch or enter a decimal value. Use Backspace to clear digits. Return accepts the number, then Return applies the panel. Escape discards pending changes. Type numbers are database IDs. Six potion IDs with blank inventory art (0–2 and 16–18) remain available numerically. The editor keeps inventory links, scroll references, packed text offsets and undocumented bits out of the controls.
  - **Pick target** with `G` on teleporters and remote actuators. The gold cursor starts at the destination. Click a tile, use the overview or move with the arrows. A cyan line links the source and target on the same floor. Teleporters can change levels with `[` and `]` or the floor buttons. Return accepts the target and returns to the properties. Apply to commit it. Escape backs out of the picker. Check the destination before playtesting, including whether the party can stand there.
  - **Immediate actions** include `T` to replace a sign or scroll message (up to 36 characters, `/` for a line break) and `R` to rotate the object. On the CSB canvas, use `Z` for Undo and `Y` for Redo or click the sidebar buttons. History covers eight successful edits, with a paint stroke counting as one. Saving keeps the history. A new edit clears the redo list. Leaving the editor clears both lists.
  - **Move** with `M`, inspect the destination, then use `V` for the tile or `B` on a chest or monster to put a loose item inside. Complete the move before making another edit. Doors and teleporters stay on their tiles. `X` followed by `Y` and Return removes only the selected object. Empty containers first. Escape dismisses the inspector.
  - **Saving a copy** requires a new name. Press `F`, enter an unused name such as `MYCSB.DUN`, then press `S` to save or `T` to save and test. Both bundled campaign names are reserved. A terrain edit can still block a route or open a shortcut. Validation checks storage integrity and cannot establish puzzle solvability.
  - **Other dungeons** retain the 1,024-entity and 128-text limits for full editing. Incomplete imports are rejected.
  - Save and playtest stage a temporary file before replacing a dungeon. Keep space for the new copy. The previous version remains under the same stem with a free extension from `.B00` to `.B99`. To recover it, copy it to a new, unused `.DUN` name. The HD launcher rebuild retains existing editable dungeons and saves.
- **Starter Campaign Disk (`build/DM_Campaign_Disk.st`, 720 KB FAT12):** Ships with **`CRYPT.DUN`** ("The Crypt of Ashes", `1,903 B`, 3 floors), **`CSBPRIS.DUN`** (`2,622 B`, 2 floors), **`CSB.DUN`** (`29,199 B`, 11 floors), and `README.TXT` (`694,272 B` free). Per-dungeon saves/automaps are isolated as `<NAME>.SAV` and `<NAME>.MAP` and never overwrite `DMGAME.DAT` / `DMMAP.DAT`.

## Build & Verification Tooling

```sh
python3 games/2-in_progress/3-late/dungeon-master/tools/build_hd.py            # Assemble the editor and automapper and update build/hd/
python3 games/2-in_progress/3-late/dungeon-master/tools/build_sfx.py           # Extract 21 Amiga DM v3.6 PCM samples -> FILES/DMSFX.BIN (53,652 B)
python3 games/2-in_progress/3-late/dungeon-master/tools/csb_convert.py         # Regenerate both reserved CSB .DUN files
python3 games/2-in_progress/3-late/dungeon-master/tools/build_campaign_disk.py # Build 720 KB build/DM_Campaign_Disk.st (CRYPT + CSBPRIS + CSB)
python3 games/2-in_progress/3-late/dungeon-master/tools/verify_v2_features.py  # Verify WASD+R, SLOT 1..4, DMA pan, CSB, Mega STE/TT/Falcon HW
python3 games/2-in_progress/3-late/dungeon-master/tools/profile_blitter.py     # Verify Blitter diffs==0 & measure cycle savings vs CPU
python3 games/2-in_progress/3-late/dungeon-master/tools/verify_door_menu.py    # Exercise the title and entrance menus
python3 games/2-in_progress/3-late/dungeon-master/tools/verify_phase2.py       # Verify 6/6 GEMDOS configs + automap/smooth-scroll/Blitter proof
python3 games/2-in_progress/3-late/dungeon-master/tools/verify_phase5.py       # Verify Save/Resume, Hook #6, vanilla fallback & v2.0 .vhd crash-kill
python3 games/2-in_progress/3-late/dungeon-master/tools/verify_phase_ab.py     # Verify A:\CRYPT.DUN isolation & DMIMPORT.TMP party carry-over
python3 games/2-in_progress/3-late/dungeon-master/tools/verify_phase_c1.py     # Verify full carry-over HUD + DMEDIT Launcher/Copy/Import/Pexec
python3 games/2-in_progress/3-late/dungeon-master/tools/verify_phase_c2.py     # Author MYTEST.DUN in DMEDIT, save A:\, live playtest + ST/TT/Falcon boots
python3 games/2-in_progress/3-late/dungeon-master/tools/dm_dungeon_lib.py      # Byte-exact v1.2 DUNGEON.DAT library, compiler, validator & save extractor
python3 games/2-in_progress/3-late/dungeon-master/tools/dm_dump_map.py         # Decode all 14 floors + Hall of Champions mirrors from RAM dump
```

## Source Files (`originals/`, untouched)

- `DMHAGA/` — 10 files, 749,498 bytes (PP HAGA v1.2 English, `RUNME.TOS` + `HAGA` + `FILES/{D15RF.FIC,D15RH.FIC,DMLA,DRD}`).
- `DM_ADMA/` — 14 files, 1,021,825 bytes (PP STE DMA audio variant, reference only).

## CSB reference and regression checks

Run `./gb autopilot dungeon-master` at the repository root. The editor and adventure checks build scratch drives. The portal regression changes only the scratch dungeon signature to reach the old header start and walk through the level 0 portal to level 9.

The reference is a new adventure made with the supplied ST Utility disk and a one-champion HALK save, then resumed on Disk 1. On the 1 MB STE, TOS 1.62, the six words at `$3085E` were `0004 0002 0012 0016 0001 0005` (level, facing, Y, X, party size, darkness). The header alone points to a different square. The new-game hook at `$28A50` runs before level setup. Resume skips it. Map reads use the level descriptor and the data pointer at `A4-$28C2`. The column table at `A4-$28B4` belongs to the loaded level only.

For CSB, DMLA reads `CSD` instead of `DRD` (filename at `$3092`). Records 26–532, 556, 557, 559 and 562 come from Disk 1 GRAPHICS.DAT. They include all 199 item names. The portrait sheet (#26 at `$66CB`) expands to 6,655 bytes matching Prison RAM at `$D9D42`. The DM 1.2 interface, button layout and sound system remain in use. The scratch editor check compares tile chains, contained objects and remapped scroll text against the source dungeon.

New adventures restore the eight active groups and 26 scheduled events at tick 19 from the reference in `patches/csb_events.inc`. This requires a matching header, group list and initial timeline. The ending uses the CSB type 18 wall actuator (ST code at `$1B7F4`) to invoke DM's champion screen. The Junction and Pit checks relocate the party in disposable builds with additional light. The Pit check supplies four Corbums, then tests the victory flag after each throw.

### Combat timing and saves

A new adventure also restores 25 ticks of creature freeze. The original ST counter is at `$30243` and decrements at `$B0F2`. In DM the equivalent byte is `A4-$31D1`, decremented at `$B1A4`. The opening monsters previously started acting at tick 20. In the ST trace they start acting at tick 44 and the changed state appears at the next sample, tick 45.

The Gamebench baseline uses HALK from DM mirror 1. [The test](tools/verify_csb_combat.py) sets the random state once in scratch RAM at tick 20. Normal play keeps its own random state. [The reference](tools/csb_halk.json) records changes observed on ST Disk 1 after loading the Utility Disk adventure. Each row holds the random state, HP and a digest of the eight active group records, 26 event order indices, vitals and attributes. Carry the previous row forward between changes. The test checks every tick from 20 through 100 inclusive. HALK goes from 90 to 46 HP at tick 77 and to 33 HP at tick 98.

To repeat the reference capture, use Hatari on a 1 MB STE with TOS 1.62, sound on, one HALK and no input after confirming GAME LOADED. Sample at PC `$B0E0` with the tick at `$30854`, before the decrement. Use `sample(ram, native=True)` for each RAM image. For DM the equivalent PC is `$B194`. Record Hatari VBL at these same stops. Both games use a counter threshold of 10 with a strict greater-than test (ST `$B834`, DM `$B8B0`). Processing time still varies. Across the 80 intervals, Disk 1 took 925 VBLs and the pack took 883. A second comparison set the random state to `$6E7DE735` at tick 20 on both machines. HALK dropped to 42 HP at tick 50 and 16 HP at tick 78 in both runs. Disk 1 took 944 VBLs and the pack took 883. The sampled state matched on all 81 ticks for each sequence. At 50 Hz the pack completed the stationary fight samples 0.84 and 1.22 seconds sooner.

The second automated scenario uses the same `$6E7DE735` seed and moves HALK. Its reference rows append level, facing, Y and X. At ticks 30, 35, 40 and 56, enqueue turn left, turn left, move forward and turn right (commands 1, 1, 3 and 2). On Disk 1 write the command word at `$2F44A + 6 * slot` and the slot number at `$2F442`, starting at slot zero. HALK moves north from (22,18) to (22,17) and turns east. Both games gave 60, 29 and 12 HP at ticks 68, 90 and 94 respectively, with 867 VBLs on Disk 1 and 856 in the pack.

### First actions and longer fights

The import hook now keeps the champion's sex bit and requests a redraw with `$FF80` at champion offset `$30`. Setting every bit also set the action lock (`$08`, checked at DM `$259F8`). The first click would spend the turn clearing the lock instead of opening the action menu. This affects newly imported parties. Loading an existing game leaves its cooldowns alone.

The four additional Disk 1 comparisons set the random state to `$6E7DE735` once at tick 20. All resources below are changes to disposable test RAM only. The command codes and mouse coordinates are in `SCENARIOS` in [verify_csb_combat.py](tools/verify_csb_combat.py). To capture reference snapshots, save the complete 1 MB of RAM. The native groups are above `$E0000`. For each click write X and Y in the two words preceding the command. Write the slot last.

| Check | Inputs | Observed on both engines |
|---|---|---|
| Attack | Turn east, open HALK's empty hand and select actions one and two on successive turns | Action IDs 6 and 7 at ticks 38 and 55. Stamina drops from 750 to 745 and 739. |
| Light | HALK has zero mana by default. Set mana and max mana to 20 at champion offsets 60 and 62, and XP to 8192 at offsets 112 and 190. Click LO, FUL, then cast. | Mana drops to 19 and 14. Darkness changes from 5 to 4 by tick 37. |
| Fireball | Use the same mana and XP as Light. Click LO, FUL, IR, then cast. | Mana reaches 7. The two projectile events at ticks 41 and 42 and impact at tick 43 match the ten-byte ST records. |
| Pursuit | Set HP and max HP to 1000 at offsets 52 and 54. Turn north and try four steps. | Three steps succeed, ending at (22,15). The first damage registers at tick 69. HP reaches 595 at tick 240. |

Attack and pursuit sample every tick from 20 to 100. Pursuit continues every fourth tick to 240. Light and Fireball sample ticks 20 to 80. The additional reference checks hash the samples in blocks of ten using SHA-256, including a final short block. Feed each block consecutive UTF-8 encoded `json.dumps([tick, *sample(ram, True)[2], *action_state(ram, True)])` values. The CSV outputs preserve individual readings for diagnosis.

### Equipped weapons, volleys and four champions

The `csb-encounters` check adds 424 paired samples from the opening fight. The reference and pack share a single random seed at tick 20. Each sample covers the active monsters, queue order, party formation, individual vitals, actions, projectiles and the two worms' HP. All overrides are confined to scratch drives and test RAM.

| Scenario | Setup and observations |
|---|---|
| Sword and axe | Copy the weapon word from CSB DB5 entry 2 or 51 into free slot 120. Put OID `$1478` in HALK's action hand. The second sword action was `$11`, leaving 740 stamina and 287 worm HP. The axe action was `$02`, leaving 727 stamina and 271 worm HP. |
| Fireball volley | Give HALK 1,000 HP, 100 mana and the same training as the single cast. Turn east and cast LO FUL IR at ticks 33, 59, 85 and 111. Mana fell to 48 and the east worm fell from 288 to 186 HP by tick 114. |
| Party | The pack uses the quick party. The Disk 1 test inserts the same four Prison records at tick 20 into the HALK run and aligns the formation. AROC attacks and the group turns. AIRWING, AROC, TALON and LETA had 221, 241, 240 and 230 HP respectively at tick 129. This isolates party behaviour from recruitment. |

### Clock measurements

The accelerated 68000 STE build now uses the elapsed VBL counter at the CSB tick hook as a measure of rendering work. The VBL routine at `$B8A8` increments `A4-$2BCA`. With the normal threshold of 10, the patch subtracts one count at 8–10 VBLs, or at 7 on every fourth tick. The input loop can use the extra time. Lighter frames, overdue ticks and sleep keep the ordinary clock. DM, Prison, Mega STE and 020+ builds skip this correction.

This is an empirical approximation for the supplied CSB game on a PAL STE. The measurements below cover the first through last sampled tick with sound enabled. Each VBL is about 20 ms. Negative differences mean the pack finished earlier. Gamebench compares state separately and allows 4% timing variation (at least 19 VBLs, the observed stationary replay spread).

| Scenario | Samples | Disk 1 | Before | Paced | Difference from Disk 1 |
|---|---:|---:|---:|---:|---:|
| Stationary | 81 | 925 | 883 | 937 | +0.24 s |
| North | 81 | 867 | 856 | 866 | -0.02 s |
| Attack | 81 | 897 | 875 | 895 | -0.04 s |
| Light | 61 | 710 | 664 | 703 | -0.14 s |
| Fireball | 61 | 733 | 670 | 709 | -0.48 s |
| Pursuit | 116 | 2405 | 2390 | 2416 | +0.22 s |
| Sword | 91 | 1007 | 986 | 1011 | +0.08 s |
| Axe | 91 | 1018 | 984 | 1009 | -0.18 s |
| Fireball volley | 121 | 1379 | 1326 | 1359 | -0.40 s |
| Party | 121 | 1340 | 1308 | 1333 | -0.14 s |

#### Measurements before pacing

On a 1 MB STE with TOS 1.62, the second stationary fight took 944 vertical blanks on Disk 1, 883 with the normal enhanced build, 902 with CPU drawing, 885 with YM playback and 909 with CPU drawing and YM playback together. For the diagnostics disable 3D acceleration at `BLT_3D_SAVE` and/or set `AUDIO_MODE_SAVE` to zero at tick 20 on an isolated drive. Always match the random state, health and groups before comparing timings.

The counter resets at ST `$B02E` and DM `$B0DE`. Subtracting the counter at each sample from the VBL gives the start of that loop. Excluding the initial load interval, 46 of 79 stationary loops took more than 11 VBLs on Disk 1, compared with two in the pack. Both use the same greater-than-ten test. The gap depends on the work done in each loop. Across the pursuit, the pack took 2390 VBLs against 2405 on Disk 1. A fixed extra VBL for every tick would add 220 VBLs to this route. Keep timing measurements separate from the game-state comparison.

To reproduce the phase measurements, record both Hatari `VBL` and `FrameCycles` at each PC below. Use 313 lines × 512 cycles per frame in PAL mode. Counting only whole VBLs can misattribute time to a short routine that straddles a frame boundary.

| Phase boundary | Disk 1 | Enhanced |
|---|---|---|
| Tick incremented | `$B0E0` | `$B194` |
| Clear tick-due flag | `$B146` | `$B1F6` |
| Leave input loop | `$B1AC` | `$B254` |
| Reset VBL counter | `$B02E` | `$B0DE` |
| Call dungeon renderer | `$B08C` | `$B13C` |
| Return from renderer | `$B090` | `$B140` |

For the 80 stationary intervals, the renderer occupied 832.6 frames on Disk 1 and 681.2 in the pack. The input loop took 78.9 and 164.3 frames respectively. With CPU rendering and YM playback forced in the pack, those times were 837.4 and 38.6. The median tick-due clear occurred at cycle 3,328 on Disk 1 and 152,408 with CPU and YM in the pack. This puts the two clears on opposite sides of the vertical blank for many ticks. The same threshold does not guarantee equal elapsed time.

### Saving during combat

The cold-load test turns the quick party during combat, saves and reloads in a new Hatari instance. It compares live data as DM writes the save (`$28684`) and after reading it (`$291F8`), including active groups, scheduled events, HP, position and random state. Both ST CSB (`$2BA26`) and DM (`$2ADC6`) rebuild active groups on level entry. This changes later decisions. The test records both outcomes 16 ticks later. A reload can therefore produce different damage from continuing without a restart.

### From the worm room to the iron keys

[The journey check](tools/verify_csb_journey.py) starts a new adventure on a private 1 MB STE drive. It writes movement and click commands into the input queue at specified ticks. It leaves party stats, random state, levels, light and timers under game control. The party walks north, collects a torch at (21,15), puts it in the holder west of (19,15), crosses the false wall at (18,12) and falls from (12,12) to level 7. After turning north it casts LO FUL twice and requests a normal save at tick 122.

Each branch starts by cold loading that same Junction save. The check follows the paths below, turns back to the nearby alcove, takes an iron key, saves again and cold loads in another instance. It compares the party position, size, HP, held record and item type before continuing. All save pairs stay in the Gamebench run folder. Each branch is independent.

| Branch | Level 8 key alcove (X,Y) | Party after resuming and moving (level, X, Y) |
|---|---|---|
| Ros | (21,9) | (9,25,13) |
| Neta | (18,12) | (8,14,6) |
| Ku | (21,15) | (8,15,18) |
| Dain | (24,12) | (8,23,17) |

The timing of the Dain turn matters. Starting the sequence at tick 127 took the party to level 8. Starting at 125 and walking one square farther instead took it to level 5. The journey check follows the level 8 route. The iron keys are early supplies. The Corbum and ending fixtures below still start separately.

#### ROS return and timed exit

The journey check also follows the same ROS save through the worm maze. It drops the iron key at L09 (25,4), picks up the boulder there and leaves it on the plate at (19,6). Crossing (16,12) takes the party back to the Junction. The test saves again at tick 335 and starts a new Hatari instance with just that save and automap. It checks health, facing, location, party size and held item against the previous session.

On the second ROS entry the party steps onto the second teleporter while it is inactive. The test allows the timer to advance before walking on L05. From (5,7) it descends to L06, crosses the pit while closed and saves facing the torch holder at (15,12). The evidence includes `ros-return.json`, `ros-torch.json` and both save pairs. Combat beyond the torch is outside this automated check.

#### Continued play in Hatari

A separate, input-driven run continued from the tick 177 ROS save. It used the same party throughout, with retries from its own saves. The second ROS exit was later in this run, so its timestamps diverge from the automated check above. Airwing, Aroc, Talon and Leta completed ROS, NETA, DAIN and KU, returning all four Corbums to Fulya. The run used the combined pack on an emulated 1 MB STE. Inputs were scheduled at game ticks with pauses to inspect the dungeon and combat state. This does not measure real-time difficulty.

| Path | Corbum | Pickup tick | Save at Fulya | Throw tick |
|---|---|---:|---:|---:|
| ROS | `686a` | 3892 | 10546 | 10549 |
| NETA | `e86e` | 18209 | 21027 | 21030 |
| DAIN | `a86c` | 40422 | 42639 | 42642 |
| KU | `2859` | 58054 | 67158 | 67161 |

| Save tick | Progress |
|---|---|
| 335 | Back at the Junction after the boulder plate |
| 481 | Facing the L06 torch holder |
| 603 | Through the mummies and up to L04 |
| 899 | Past the scorpions using the pressure plate and lever |
| 995 | Green Gem carried into the L03 maze |
| 1057 | Emerald Key in hand at (29,3) |
| 1239 | Facing the Diabolical Demon Director inscription at L03 (2,18) |
| 1462 | Left the spare iron key on the L02 plate, crossed L01, disabled the teleporters and threw the torch across the pit to reach the skeleton area |
| 1824 | Through the grate at L03 (16,18) and facing the eye with the Emerald Key |
| 1939 | After a cold load, crossed the closed pit, operated the four switches and used the Emerald Key. The door at L02 (14,12) opened. |
| 2990 | Rested before entering the teleporter loop |
| 3895 | Holding the ROS Corbum at L01 (25,16) facing west. All four champions alive with 173, 93, 42 and 82 HP. |

A fireball weakened the skeleton before the party used the wall switch at (17,17) to teleport it behind the grate. A rock and a poison bolt finished it. Once the grate opened, showing the Emerald Key to the eye west of (16,19) closed the pit at L02 (9,15). The party kept the key.

The party cast a fire shield, then stepped north out of the loop at L02 (15,6) to cast fireballs at the demon at (15,4). Stepping back into the loop between attacks kept the party moving. After the demon died the party used the door button, crossed the pit maze and descended through L01 (29,7), (26,7) and (26,9) in sequence. Each drop landed on L02, with stairs back to L01. From (27,19) facing south the party activated the concealed button and crossed (27,17) to the false wall at (26,17). Stepping north as the pit closed allowed the final step west to the east face of the pillar. The click at tick 3892 picked up object `686a`.

After loading the save from tick 3895 in a fresh instance, tick 3896 had the same position, facing, health and held Corbum. The party waited for each pit to close before crossing back, walked through the open door at (30,12) and saved at L00 (21,5) on tick 3936. The save at tick 7582 reached the Demon Chamber at L00 (8,23) with the Corbum in Airwing’s ready hand.

The demon with the Master Key survived the first fight. The party retreated down the stairs at L00 (2,22), rested and saved at tick 8361. After a cold load they killed the demon and collected its Master Key at L00 (3,20). They escaped through the concealed pit to the east. At tick 10286 the party saved at L01 (30,20) with the Master Key in hand and the Corbum still equipped.

The party reloaded tick 10286, went through the east side of L00 and used the Master Key at (13,26) from the east. They reached the Fulya Pit at (3,24) facing west with the same Corbum (`686a`), saved at tick 10546 and threw at 10549. The hand cleared and the return teleporter at (7,24) activated. It returned the party to L07 (16,15) facing east. Saving at 10594 and cold-loading restored the empty hand, party position, facing and all four HP values (300, 284, 137, 146). This was the first of four returns through Fulya.

The same party continued into NETA with the Horn of Fear and Key of B. They killed the Vexirk, collected the Square Key at tick 11489, unlocked the way out and saved at L08 (6,2) at tick 11515. On L07 the party ate Screamer slices and recovered the Key of B after a Giggler stole it. The save at tick 11684 precedes the Muncher room. The party skirted its south side and climbed to L06.

At L06 (24,24) the party triggered mummy generation near the stairs. They lured each mummy into line with an open chamber, used Blow Horn until it retreated, followed it to the doorway and pressed the door button. The first save at tick 12718 restored with the southeast door closed and the mummy still at (25,27). They filled (22,27), (26,21) and (19,21) next. After the fourth mummy, the west door at (20,23) opened and the concealed pit at (23,23) closed. The adjacent pit at (25,23) stayed open. They went west and climbed to L05 (13,29), saving at tick 13806.

The party intercepted the scroll and Turquoise Key at L05 (7,27), picked up the key at tick 13860 and followed the rotating teleporters north. On L04 the Circle of Poison stopped the game clock at tick 14685. The original DM square activation loop at A5+$10CE2 followed each moved object's next link. Turning two missiles in place on (3,10) put each at the end of the list in turn. The combined pack now records the last object before moving any and stops after processing it. This change applies to both games.

Replaying from the tick 13806 save reached tick 14695 at (1,5) facing north with the key and all four champions alive. The party backed down the west side of the circle, climbed to L03 and saved at (2,17) facing the Director at tick 14791. To rerun the freeze check from the game directory with the continuous-play archive, use the following command. It builds a scratch drive and reads the 13806 save pair and poison-inputs.txt from the archive.

```sh
GB_OUT=/tmp/csb-poison python3 tools/verify_csb_poison.py /path/to/continuous-ros.zip
```

Talon and Leta were poisoned. An initial attempt through the Turquoise Key door left Talon with 49 HP after resting. The retained route resumes at 14791, picks up the water flask from L02 (4,17), steps east off the delayed pit and slips past the demons to L03. Airwing made two antivenins and three healing potions. The poison events cleared, and the party saved at (13,12) facing east at tick 14917.

After a cold load Airwing used the horn from (16,15) facing south. As the skeleton retreated the party stepped forward, then left and pressed the switch from (17,16) at tick 14996. The mist at (16,17) transported the skeleton behind the grate. After a poison bolt the grate opened. At 15030 the Turquoise Key opened the ornate door. The party climbed the two flights of stairs, rested and saved at L01 (16,11) at 15478. They ate both loaves at (10,1). At the western end of the Corridor of Fire they stepped into the temporary recess at (0,1), pressed the button at 15587 and crossed the concealed pit at (1,2) with two ticks between steps. All four survived the fireball and rested at (3,4), saving at tick 17064.

From 17064 the party rested, cast fire shields and ran south through two impacts to the false wall at (1,10). The button on the west face of (2,11) stopped the launcher. They bypassed the open pit at (7,8) on the north side and entered the Corbum chamber from the west, saving at 18136. The first crossing dropped them to L02. After walking back up, they waited on (21,15) for the inner pit to close, stepped south and crossed east as the outer pit closed. At tick 18209 they picked up the NETA Corbum (`e86e`) facing east from (23,16). The return drop left the four champions at 91, 93, 53 and 40 HP. They climbed back to the open exit, rested and saved at L01 (17,14) facing north at 19541. A cold load restored the same Corbum in hand and 300, 261, 165 and 236 HP.

The fireball at L00 (8,13) left Talon with 47 HP. Attempts to rest on L00 drew enemies into the final passage. On the retained route the party went down the stairs at (19,13) and rested at L01 (30,20). Airwing made five healing potions. At tick 20728 all four champions had full health. They cast fire shields, climbed back up and headed east, passing through (27,16) and the false wall at (25,17). At tick 20894 they saved facing west from L00 (20,26) with 300, 284, 238 and 241 HP and the same Corbum. The Master Key door at (13,27) is still open from ROS.

After loading 20894, the party waited until tick 20943, advanced west along row 26, then sidestepped south from (18,26) at 20966. They crossed the Master Key door at 20976. When the demons blocked (10,27) they sidestepped north to (11,26), stepped west and slipped past via (9,29). The mist at (7,24) was off while they carried the Corbum. They saved at (3,24) facing west at 21027, threw the NETA Corbum at 21030 and saw the mist reactivate. The party opened the exit door, returned to the Junction and saved at tick 21059. A cold load restored L07 (16,15) facing east, an empty hand and 300, 218, 182 and 215 HP.

From the second return to the Junction the party turned south and entered KU. They picked up the Iron Key (`2820`) from the alcove at tick 21095, crossed the false wall and reached L08 (15,18) facing south at tick 21127. They returned to the alcove to rest and saved at tick 21524. The dragon encounters below the pit at (15,15) are separate attempts from this point.

The first close-range dragon attack stopped the exploration clock. Replaying it showed zero HP for all four champions and the credits, unlike the Circle of Poison freeze. From the 21524 save, the party dropped into L09 (14,15). They used the horn and War Cry to escape a corner at (12,16), retreated behind the false wall at (15,12) and saved at 21690. The dragon can still hit the party through this wall.

At tick 22711 the party saved after killing the armoured worms at (13,12). After a cold load they stepped out, picked up a worm round and fed it to Leta. Fireballs reduced the dragon from 3700 to 3056 HP by the tick 22835 save. On the next cold load the dragon still had 3056 HP. The party retreated through (16,12) to the Junction, entered KU again, rested briefly and gave Leta stamina potions. They saved at (20,14) at 23072, continued west through the Munchers, treated Airwing and Aroc with antivenin and saved facing the Executioner at (1,20) at 23245.

At tick 23262 the party took the Executioner and Aroc equipped it. The portcullis closed, the knights were released and the wall at (2,16) opened. The party drew the knights east, crossed row 19 west from (5,19), then went north through the empty chamber and saved at (2,15) at 23318. They dropped through the pit at (2,12) to L09 and rested. After healing, they saved at 23617 with 315, 284, 240 and 241 HP. Aroc used the axe against the dragon. At 23883 it had 2986 HP. The party cured Aroc, retreated to the Junction and saved facing west at tick 23906. They still need the Solid Key.

The same party entered DAIN. They took its Iron Key at 23940 and saved facing the wall at L08 (25,19) at 24167. Touching the face at 24170 opened a passage and released Munchers. The party used poison clouds and fireballs to clear them. Leta ate the dragon steak from (22,22). The party treated Aroc, Airwing and Talon with antivenin. Airwing ate the second steak at (20,19). They saved there facing west at tick 24396. Only ROS and NETA have been delivered to Fulya on this route.

After resuming at 24397, the party descended through the hidden pit to L09 (21,19). Talon took the Moonstone and the crown from the chest, ate the shank and drank the healing potion. The party rested on the stairs at L08 (26,17) and saved at 25400. A cold load restored their position and 294, 284, 240 and 257 HP. Replaying the same inputs from there produced a different attack at tick 25423. The surviving attempt continued directly from the save.

They crossed L07 along row 29 to (25,29) and climbed the stairs to L06. They refilled the flask at the fountain at (19,23) and saved with full health at 26183. After exploring the stairs at (10,25), they dropped through three levels at (16,24), healed and entered the mist at L09 (14,19). From L05 (18,27) they went east through the mist back to the Junction at 26307.

On the next DAIN visit, backing up from L08 (23,15) put them at (26,23). They waited for the mist to go out at (26,24), then walked south to reach L07 (4,14). Aroc ate the shank from (4,12). They passed the four grates at (9,9), fought the Oitu to the west and entered the maze via (3,7). After the Giggler encounter Leta's ready hand was empty. They reached L06 (2,1), exchanged attacks with the Rives and withdrew downstairs to rest. The save at 27020 is at L07 (0,0) facing east.

A cold load at 27021 restored all four champions with 315, 274, 240 and 257 HP. They used DES EW against the Rives and retreated downstairs between fights. Talon took the blue magical box at L06 (0,5) at 27751. At 29069, with the party facing south at (3,7) and the Laughing Pit closed, Talon used Freeze Life. The party stepped across (3,8), sidestepped east twice, and went south into the teleporter at (5,10). They saved at (11,10) facing south at 29081 with 269, 266, 234 and 257 HP.

The next cold load restored those values at 29082. The route south from (11,10) transfers the party to (5,11). Check the landing and each move before attacking the wooden doors. During one replay a Rive blocked the move to (5,13), leaving the party facing a wall when the next fireball was cast. In another attempt the Rives pursued the party through the broken doors and interrupted sleep at (3,18).

On the surviving run the party gave Leta the apple at (9,5) and explored as far as L05 (23,22). They returned to L06, rested at (11,8), cleared the four wooden doors with fireballs and saved at (3,18) at tick 29763. A separate cold load restored 276, 271, 210 and 257 HP. Continuing directly through the gate, the party got as far as (4,25) before water elementals blocked the way east. They pressed the blue button from (4,26) at 29892 and escaped to (5,11). After backing up to (11,8), resting and making potions, they saved at 30515. The grate at (2,24) is still shut and Aroc and Leta are hungry.

The cold load at 30516 restored the party at L06 (11,8). They drew the water elementals north from the grate one at a time, alternating DES EW between champions and backing away to rest. After five kills they reached (8,27) and pulled the lever facing east at 34944. The west grate at (2,24) opened. Leta equipped the Pendant Feral. They cleared the Rive on the return, skirted the last elemental via row 25 and crossed (2,24) at 35040. The save at 35045 is upstairs at L05 (3,28) facing west with 258, 198, 183 and 244 HP.

After a cold load at 35046 with the same health and position, the party reached the room with the moving fireballs. They fought the Rives and saved again at 36829. Leta stepped into the mist at (18,3), cast MON FUL IR facing east at 36850 and stepped north. The portcullis broke and the party crossed without taking damage. Talon cast ZO KATH RA at 36883. The eye accepted it at 36901 and transported the party to (27,10). At the end of the Bridge they pressed the brick at 36925 and backed up three steps to reach (25,20). The button at (22,20) opened the return from the Cistern.

A fall at (26,12) took the party down to L06. They used the mist at (21,10) to reach (23,15), broke the door at (20,16) and passed through the false wall at (19,15) to the stairs at (18,14). They saved on L05 at (21,18) facing south at 37382 with 328, 263, 214 and 252 HP.

The cold load at 37383 matched those values. Pressing the west button at (25,11) opened (20,13). From (22,13) the party threw the green gem west onto the plate and crossed the closed pit at (22,12). At 37468 the right green button closed (24,15), allowing them to take the Winged Key at 37483. A Couatl on the return path forced a detour through the Cistern. The party cleared the elemental at the broken door and saved at 37914 on L06 (19,14). Resting here avoided the Couatls that had killed Airwing on the upstairs landing in another attempt.

The party used the Winged Key facing south from L05 (23,20) at 37930, fought past the Couatls and picked up the chest at (28,23). Talon took the Ruby Key (`285b`) at 37998 and equipped the green magical box. The party escaped to the west via (24,22) and (20,21). The save at 38452 is at L04 (5,12) facing south with 289, 223, 252 and 267 HP.

The cold load at 38453 restored the same values. The party climbed back to the Director via L04 (0,16) and L03 (3,17). DES EW cleared the Black Flame north of the entrance. At 38843 they pressed the button from L02 (3,17) facing east to reset the earlier flask trap. They retreated to L03 to heal and saved at 39199. On returning, one rockpile held the plate at (5,18) and another blocked the stairs. Poison clouds cleared the nearer rockpile. Talon used the green box at 39271 and the party crossed (5,20) at 39292. ZO opened the south grate. The party stepped west and rested upstairs at L01 (3,19), saving at 39605. The Ruby Key is still in Talon's ready hand.

After resuming at 39606 all four champions cast fireballs at the demon on the stairs. Beyond the now closed pit, they put the Iron Key, horn, Executioner, spare flask and crown on the plate at (7,23) one at a time. They recovered all five and took the Cross Key at 39728. Showing it downstairs at L03 (5,22) at 39753 opened the shortcut at L02 (7,22). Using it upstairs at (6,23) at 39773 then opened the grate at (8,21). Using the upstairs lock first consumes the key and can leave the party waiting for the rockpile again.

They pushed the door button from (9,22) and used DES EW against the Black Flame. The lever at (11,23) closed the pit to the east. They took the Ruby Key through the false wall at (12,22), opened the door at 40313 and saved upstairs on L01 at 40340. A cold load at 40341 restored 328, 263, 200 and 266 HP.

From (24,22) the party pressed the button facing south and headed north through the door. A second button at (26,20) facing south closed the concealed pit at (25,19). They crossed the false pit at (25,18), stepped west at 40417 and moved north at 40419. At 40422 they picked up the DAIN Corbum (`a86c`) facing north from (24,17). They backed up at 40425 and stepped east at 40427 before the pit reopened. The exit opened as they reached (15,20). Talon carried the Corbum in his ready hand and the party saved at 40944 on (15,19) facing north.

At the RA door Talon cast ZOKATHRA. The party went through to L00 (12,24) and fell into the dragon maze at L01 (23,29). After healing and casting fire shields they saved at 41711. A second fall at L00 (21,22) put them at L01 (31,29). They climbed back up at 42374, used the horn to drive off a Zytaz and returned through the Master Key door. At 42636 they took the Corbum from Talon and saved at 42639 facing west at (3,24). The throw at 42642 activated the return mist at (7,24).

The party saved at the Junction at 42670 with three Corbums delivered. A cold load at 42671 restored all four champions at L07 (16,15) facing east with 290, 244, 224 and 233 HP. They turned south into KU, rested and saved at L08 (16,15) facing west at 43402.

The cold load at 43403 restored 328, 284, 252 and 267 HP. Three champions cast fire shields before the drop at 43421. The party made for the false wall at L09 (15,12) via (12,15) and (13,12), rested and prepared fireballs. The save at 44570 restored all four prepared spells on cold load at 44571.

After clearing the worms on row 12 and resting, the party faced the dragon at (10,12) and backed up to (12,12). They sidestepped south to (12,13) between volleys, returning north just long enough to cast. The dragon fell from 2986 to 1658 HP. All four champions escaped through (16,12) at 45672 and re-entered KU. The false wall itself provided no protection against dragon fire on a discarded attempt.

Back at L08 (16,15) they saved at 47251. The next drop took them past more worms to a fight around (9,18) and (10,19). The dragon still had 1126 HP when they escaped north via column 6. All four returned to the Junction at 47429. They rested on KU and saved before the next drop at 49167.

Cold-loading at 49168 restored the party and the dragon still had 1126 HP. At 49170 they dropped into the lair, moved west twice and turned north. They traded fire along column 12 and kept sidestepping out of the dragon’s reach. The last two hits came from Talon and Aroc. The dragon had 16 HP before Aroc cast LO FUL IR at 49295. It died at (12,12). The party picked up the Solid Key (`6879`) at 49311 and placed it in Talon’s ready hand. Each champion ate two dragon steaks before leaving via (16,12). They saved back at the Junction at 49381 with 293, 261, 212 and 254 HP.

The cold load at 49382 restored the party at the Junction. On the return through NETA they came out at L08 (16,10), opened the door from (10,2) and saved at 50254. They turned south immediately after teleporting to (21,21) and got past the Oitu. Munchers blocked both exits at (18,26). Prepared fireballs cleared the south exit and the party skirted the pit via row 29. The mummy puzzle was still solved. They healed Talon and filled the flask at L06 (19,23) until all four water levels read 2048.

After resting at L05 (13,29), they crossed the Circle of Poison via (5,19) and (3,12). This time they fell through L04 (0,9). They reached the false wall at L05 (14,15), pressed the hidden switch facing east and escaped through the grate at (12,18). They went west from (3,10) upstairs, took the south passage at (0,11) and reached L03 (4,18) with 64, 123, 124 and 123 HP. Healing and antivenin cleared the immediate danger.

After the return to the Director, the party saved facing the stairs at 52303. They used poison clouds on the rockpiles, then backed off to L03 to recharge. The pit at (6,18) stayed open even with a demon on (7,18). The party used DES EW from (3,19), reached (3,17) and backed off to rest at (4,19). At 54042 they saved at (3,19) facing north.

The cold load at 54043 restored 279, 298, 252 and 284 HP. They weakened the Black Flame at (3,16) from a distance before stepping forward. They turned east on row 16, cast four prepared DES EW spells and withdrew south. They rested without crossing (2,18) again. Four more prepared spells cleared the way east. The party went south at (7,16), east along row 17 and north at (9,17). They crossed the closed pit and saved at L02 (13,13) facing east at 54873.

Resuming at 54874, they turned back towards Fighter Charge. They stepped onto (8,18) from the north, passed through the opening at (9,18) and fell at (10,18). The landing was L03 (12,17). They stepped east, south twice and east onto the stairs to L02 (12,20). Aroc’s strength rose from 54 to 84 with KU potions but the Stone Golem still blocked the corridor. They withdrew to L03 and saved at 56898. Talon had 210 HP before saving and 209 on the next sample.

After another trip on the stairs the golem had moved to (16,19). They passed on the west, turned south at (16,20) and used the Solid Key at 56939. The door at (15,21) opened. They drew the knights down row 25 and backed up to (24,25). The knights stepped onto (23,25) and the wall opened behind the party at 57125. They backed through at 57126, followed the long corridor to row 0 and pressed the button at (28,0) facing south.

At 57376 the party saved at L03 (17,0). Fireballs from row 3 broke the west grate. When the dragon moved to (14,2), they slipped behind it and took chest 2405 at (11,2) at 57487. Talon took the Powertowers (183c) from the chest and carried them in his ready hand. They saved at (11,4) at 57535.

After resuming at 57536 the party went through the false wall at (12,5). They took row 6, stepping south around a dragon via (15,7) to (17,7). The eye at (21,7) facing east accepted the Powertowers at 57572. The party kept them and passed through the opening at (22,6). They climbed at (23,2), then at L02 (26,4), and saved at L01 (26,2) facing north at 57602.

On L01 they went south to (20,13) and east to (26,13). They saved at (26,14) at 58032, stepped back north at 58044, went west twice and south twice. At 58054 they took the fourth Corbum (`2859`) facing south from (24,15). They retraced their steps to (20,12), put it into Talon’s action hand at 58076 and saved at 58079.

Cold-loading at 58080 restored 328, 287, 224 and 249 HP. Taking the item from Talon’s action hand returned the same Corbum (2859). The party put it back and climbed to L00 (10,3). At 58191 they saved just outside the force door. They opened it, hit the Viper Demon with fireballs across the pit and withdrew to (13,4). After resting they attacked from the east at (17,6) and killed it. They picked up the Square Key at 58627 and used it facing south at (15,6). They saved at 58635 at (16,6) beside the open gate.

Resuming at 58636, they fought down to (19,9) but had to pull back from the armoured worms. They closed the force door and saved at 59459 at (15,4) facing east. After loading at 59460, Talon handed Aroc the Powertowers. Equipping them raised Aroc’s strength from 54 to 64. They fought the Zytaz over the pit and withdrew to L01 with Aroc down to 28 HP. They recovered and saved at 60763.

They returned upstairs and used DES EW against the Zytaz. Talon survived with 26 HP. The party moved north to (17,2), turned south to kill the pursuing worms and fed five worm rounds to Leta and Aroc. At 61854 they saved facing the closed force door at (15,4). Talon’s health fell from 227 to 226 as they saved. The cold load at 61855 restored 226.

They fought the worms from the force door in short trips, using fireballs on the east and south approaches. At 61972 they pressed the button to close the door behind them. On the next trip they fed the party from the worm rounds on column 17. They saved again at 64151 at (15,4) facing east, with 341, 308, 264 and 296 HP.

The cold load at 64152 restored the same party. They cleared the first groups on row 4, then fought from (17,6). Airwing injured a foot. They withdrew through the force door, allowing three ticks between moves, and rested at (15,4) from 64337.

After healing they returned to row 6, fed all four champions and killed the Zytaz with DES EW. At 66772 they faced east on (16,9) and Aroc cast four fireballs. The party advanced through (18,9), sidestepped north at (20,9) and saved facing east on (20,8) at 66804.

Only three groups of worms remained in the room. The party ran along row 8, sidestepped south at (24,8) and reached the alcove at (25,9). At 66830 they stepped through the open door. They went south on column 27, west along row 16 and through the false wall at (25,17). They cast fire shields at (24,20) and went via (21,21) and (20,22), avoiding the concealed pit. Four fireballs from (19,22) cleared the demon blocking the southern passage. They saved facing west from (20,26) at 67029 with 237, 214, 216 and 296 HP.

After resuming at 67030 they sidestepped north at (17,26), then again at (16,26) after returning to row 26. This took them around the demons via (14,25). They saved in the still open Master Key doorway at 67060, headed west to (10,27) and moved south. From (9,28) they cast fireballs at the demon on (9,29). When it moved they stepped south and went west to (7,29).

At 67138 they took the same Corbum (`2859`) from Talon’s action hand. At (7,25) the mist ahead switched off. They crossed the doorway at (6,24), passed through (5,25) and saved at 67158 at (3,24) facing west with 210, 95, 201 and 282 HP.

A fresh Hatari instance loaded that save at 67159 with all four health values and the held Corbum intact. At 67161 the party threw it west into Fulya. The Grey Lord confirmed the defeat of Chaos. The victory flag was set, the restart prompt cleared and the results screen showed Airwing, Aroc, Talon and Leta.

The campaign archive contains 93 paired checkpoints. To replay the ending manually, copy both files from `67158/` into `FILES/CUSTOM/` on a scratch drive, resume slot 1 and throw at the pit. This overwrites slot 1 on that copy. To repeat the last load and throw automatically from this directory, run

```sh
GB_OUT=/tmp/csb-fulya python3 tools/verify_csb_fulya.py /path/to/continuous-csb.zip
```

The check writes `fulya.json` and `champions.png`. It covers the final checkpoint only. Earlier command logs document the assisted playthrough. The pickup fixtures below start independently.

### Junction and ending

The `csb-paths` check starts a fresh party facing north at level 7 (16,15) for each run. It suppresses the opening worm timers and adds light. It records every move using Q and E to turn and W to step. The four runs use the original tiles and triggers.

| Branch | Keys | First level 8 landing (X,Y) | Facing |
|---|---|---|---|
| Ros | WWEWW | (23,10) | East |
| Neta | EWWEWWQWW | (17,10) | West |
| Ku | EEWWEW | (20,14) | West |
| Dain | QWWEWWW | (23,15) | South |

The four pickup checks place the party beside each wall face at L01 (24,16) in turn. Each scratch dungeon closes only the pit under the party. A real mouse click must pick up a DB10 Corbum with the expected side. These checks omit the puzzles that grant access.

The separate pit fixture places a Corbum in each champion's hand at level 0. The first three throws must leave the victory flag clear. The fourth must set it and clear the restart prompt. The Grey Lord speech may still be drawing in `throw-4.png`. The check waits for four distinct portrait regions on the final screen and retains `champions.png`.

The `csb-pit-resume` variant saves after throw three and checks the tick in the matching automap. It copies the pair into a separate, ordinary pack and boots a fresh Hatari instance. It confirms the tick and party position on load, checks the victory flag is still clear, then takes the last Corbum from LETA and throws it. This tests persistence of the pit puzzle independently of the routes leading to the Corbums.

### Editor storage

The CSB workspace holds 4,096 linked objects. Files can grow from 29,199 to 34,000 bytes within the runtime budget. Copies retain the seed, entrance, head capacity and all 11 level descriptors. The launcher recognises this layout and sets the CSB marker at offset 154 in `DMACTIVE.CFG`.

The editor builds its cards from graphics 42–48 (inventory), 556 (names), 559 (item icons) and 558 (monster front views relative to 446). Item cards use the sixteen full-light colours from graphic 562. Monster cards apply the species substitutions in graphic 558 before fitting a shared sixteen-colour palette. A stipple preserves shadow detail when two shades share an ink. Canvas miniatures use the parchment palette with two greens and violet, a transparent mask and a dark outline. These changes are confined to the editor. It resizes the original monster views to fit a 32×32 box. The editor doubles each inventory pixel at draw time. The two sets cover 205 types each, including the six blank potion slots. Monster labels come from the dungeon library and descriptive names for special forms.

The editor keeps the packed file in memory. Eight 34,000-byte history slots share space between undo and redo. A separate staging buffer protects the history from failed edits. It indexes the incoming link and record address for each tile object, possession and chest item. Edits are staged against a snapshot and reimported before being accepted. Invalid chains, duplicate ownership and out-of-range scroll IDs cause rejection. New records append to their database. Removal unlinks a row without recycling its ID, so it does not restore database capacity. Replacement messages append to the text pool. Existing references to the same DB2 record will see the new message.

To audit a CSB copy without writing to it, run the following command with a new manifest name. Omit `--manifest` to print counts only.

```sh
python3 tools/audit_csb_objects.py build/hd/FILES/CUSTOM/CSB.DUN --manifest /tmp/csb-objects.json
```

The packed dungeon uses 1,271 of 1,961 tile heads. Its 2,106 records include five texts referenced by scrolls and ten actuator records outside the tile chains. Keep these ten records when saving. DB3 already occupies 1,018 of 1,024 possible indices, so at most six actuators can be appended without reusing IDs. This limit follows from the ten-bit index in each object reference. Extra tile heads and editor memory do not increase it.

The editor check compares an unchanged copy byte for byte, protects the starting door and paints the adjacent wall at (21,19). It adds a weapon, edits and rotates it, moves it into a new chest and compares the bytes and owners of all 2,106 original rows. It also exercises scroll editing and removal, backups, playtesting and rejection of an unknown oversized layout.

The capacity check fills all 1,024 actuator slots and grows a scratch copy to 3,300 records and 33,999 bytes. It attempts to exceed both limits and compares both saves byte for byte. To test the eight additional record types and a cold editor reload after an HD build, run `GB_OUT=/tmp/csb-types PYTHONPATH=../../../../tools python3 tools/verify_csb_record_types.py` from this directory. Run `GB_OUT=/tmp/csb-history PYTHONPATH=../../../../tools python3 tools/verify_csb_history.py` to compare both ends of the history after nine successive additions.

Run `GB_OUT=/tmp/campaign-manager PYTHONPATH=../../../../tools python3 tools/verify_campaign_manager.py` after an HD build to test the four slot indicators and copy confirmation using a private FAT12 image. This also checks backup contents and preservation of existing saves and maps.

Run `GB_OUT=/tmp/editor-reuse PYTHONPATH=../../../../tools python3 tools/verify_editor_reuse.py` after an HD build to exercise campaign previews, stacked selections, repeated placements, CSB inventory isolation and independent scroll records on private drives.

### Lighting and map controls

On a 1 MB STE, HAGA disk reads for combat sounds interrupted the Timer B palette split. After validating the bank, the loader shortens the DMLA graphics window to `$23000` bytes and keeps PCM immediately above it, below save staging. On the STE, the Timer B counts at `$B696` and `$B594` change from 31/139 to 29/141. This puts the split in the black separator, gives the interrupt two more lines of margin and keeps the bottom boundary in place. Shorter Blitter bursts limit interrupt latency. The opening test measures motion, HUD stability and luminance across the top raster, its left edge and the viewport body.

The blue LIVE MAP badge indicates that play continues. Darkness stops new exploration. Hover over mapped tiles to see the current pin and next right-click action where space permits. The chevrons around the floor number cycle through visited floors, as do the bracket keys. Each floor remembers its own pan position. In light, the header shows the party heading. HOME or C returns to the party. N finds the next pin on the current floor. M closes the map. The menu uses the same four bits per square as quick cycling. Selecting a pin updates only the square where the menu opened.

### Open review items

- Compare physical missile weapons and sustained enemy ranged attacks. Measure elapsed time on additional levels. Repeat the completed Hatari route at normal speed on hardware, including save/resume and the ending.
- Remeasure the Blitter speedup and test timing and disk activity on hardware.
- Validate puzzle logic and level-specific artwork in addition to object ownership. Expand the type names where the original item tables can be identified.
- Use the HD build for ordinary play. The standalone converter checks both reserved filenames before generating the pack. If either differs, it stops and asks you to move the modified file aside.
