# Dungeon Master Enhanced (`DMHAGA`)

- **Slug:** `dungeon-master`
- **Status:** **in progress — late** (`games/2-in_progress/3-late/dungeon-master/`; **v2.0** complete: Phases 1–6 automap + Phases A–D `DMEDIT.PRG` editor, party carry-over, `DM_Campaign_Disk.st`, Entrance Door `CAMPAIGN`/`EDITOR` menu, **Directional Stereo DMA Audio**, **CSB Campaign Pack & Converter**, **Multi-Slot Saves `SLOT 1..4`**, **`WASD+Q/E` + `R` Last-Spell Quick-Cast**, and **Chunked-HOG STE Blitter 3D Viewport Speedup**; ready for review/promotion)
- **Base:** `originals/DMHAGA` (v1.2 English, PP's HAGA Jan 2013 conversion; `originals/DM_ADMA` untouched)
- **Mission:** Definitive 16-bit Dungeon Master v1.2 across ST, STE, Mega STE, TT030, and Falcon 030: real-time spoiler-safe parchment automap, standalone `DMEDIT.PRG` Dungeon Architect & Campaign Manager, authentic Amiga DM v3.6 directional stereo DMA SFX, Chaos Strikes Back (`.DUN`) converter & starter pack, 4-slot saves (`SLOT 1..4`), `WASD+Q/E` + `R` last-spell quick-cast, and chunked-HOG (`$C0`, <= 0.45 ms/burst) STE/Falcon Blitter 3D rendering speedup.

See [`PLAN.md`](PLAN.md) for the locked-in design spec and phased roadmap, and [`work/notes/RE_MAP.md`](work/notes/RE_MAP.md) for all verified `A4`/`A5` hooks, relocated memory map (`$0B2000` / `$0BE000` / `$0C4000`), Trap #1 `'MM'` dispatcher, `HAGA+$3900` `Dfree()` flush, and verification matrix.

## Automap Features & Controls

- **`M` / `Tab`:** Toggle real-time parchment automap (`Esc` closes). DM's dungeon clock, monsters, and audio keep running live while open.
- **Panning & Floors:** 1-pixel smooth scrolling (non-HOG Blitter on STE / Mega STE / Falcon 030; `movem.l` vertical smooth scroll + full-redraw horizontal fallback on STfm / TT030). Arrow keys / WASD glide smoothly at 50 Hz, left-mouse drag tracks 1:1, `C` / `Space` glides back to party (or snaps across floors), `[` / `]` (or `-` / `+`) switches visited floors.
- **Zero-Spoiler Rules:** False walls draw as stone until stepped through; invisible floor pads never draw; invisible pits and non-haze teleporters stay hidden until triggered; hidden wall switches stay hidden (`STONE WALL`) until actually clicked (`WALL SWITCH` + crimson pip).
- **Pitch-Blackness Gating:** Moving when active darkness is max (`darkness == 5`, light level 0) does not record new tiles or walls and shows `DARK!` in the header.
- **Hover-Inspect & Pins:** Bottom 1-line bar decodes live tile state, visible `DB2` wall inscriptions, and Hall of Champions champion mirror names (truncated cleanly before gender/stat lines). Right-click visited tiles to cycle pins (`[?]`, `[KEY]`, `[STASH]`, `[DANGER]`).
- **Persistence:** `FILES\DMMAP.DAT` (`17,936 B`, `'DMM1'` header signed with DM's 32-bit `game_tick`) saves/loads automatically alongside `DMGAME.DAT`, with `Dfree()` FAT flushing for power-off durability. Vanilla `DMGAME.DAT` saves (missing/mismatched sidecar) load safely with a fresh map.

## v2.0 Enhancements

- **Directional Stereo DMA Audio (`tools/build_sfx.py` -> `FILES/DMSFX.BIN`, `53,652 B`):**
  - 21 authentic 6,258 Hz 8-bit signed PCM samples extracted from Amiga Dungeon Master v3.6 `Graphics.DAT` (DC-bias removed, trailing sentinel stripped, even-aligned).
  - Computes distance-attenuated L/R stereo gains (`1..16`) from sound `(dx, dy)` relative to party position & facing; plays via STE/Mega STE LMC1992 Microwire (`$0401` mix DMA+YM) and bus-error-guarded Falcon 030 crossbar (`$ff8930=$0001`, `$ff8937=$03`), with 68030 D-cache flush before DMA start.
  - **2 MB+ (`audio_mode=2`):** Full `DMSFX.BIN` resident at `$00100000` (32 KB stereo DMA buffer at `$00110000`). **1 MB STE (`audio_mode=1`):** 180 B header at `$000C8600`, on-demand `'MM'` SFX cache at `$000CD500` (`7,712 B`), stereo DMA buffer at `$000C9800` (`15,488 B`). **STfm (`audio_mode=0`):** Original YM2149 audio untouched.
  - Verified pan symmetry on 4 MB STE: `LEFT` `L=13 R=2 (ampL=6074, ampR=911)`, `RIGHT` `L=2 R=13 (ampL=911, ampR=6074)`, `FRONT` `L=9 R=9 (ampL=4210, ampR=4210)`.
- **Chaos Strikes Back (CSB) Converter & Starter Pack (`tools/csb_convert.py`):**
  - Converts Replicants CSB `.st` disks (FTL `0x8104` decompressor + `MINI.DAT` embedded `DUNGEON_HDR` scanner + free-record compactor/OID remapper) into DM v1.2-compatible `.DUN` files: `CSBPRIS.DUN` (`2,622 B`, 2 levels) and `CSB.DUN` (`29,199 B`, 11 levels, 0 broken links).
  - Auto-provisions `FILES/CSBPARTY.IMP` (`3,296 B`, `'DMIP'`, 4 veteran champions `AIRWING`, `AROC`, `TALON`, `LETA` with stylized 32×29 portraits and starter gear) when launching `CSB.DUN` with `CUST_CFG_IMP == 0`.
  - Generic CLI importer: `python3 games/2-in_progress/3-late/dungeon-master/tools/csb_convert.py <in.st|in.dat> -o <out.dun>`.
- **Multi-Slot Saves (`SLOT 1..4`):**
  - Carved-stone gold-framed `SLOT 1..4` pill on the Entrance Door (`x=242..310, y=168..183`, hitbox `$00CD`) plus SaveDialog button 3 (`SAVE SLOT 1..4`, replacing `FORMAT FLOPPY`) redirect saves/loads to `DMGAME[2..4].DAT` / `DMMAP[2..4].DAT` (or `<STEM>[2..4].SAV/.MAP` for custom campaigns).
- **Modern Controls (`WASD+Q/E` + `R` Last-Spell Quick-Cast):**
  - Active dungeon play remaps `W/S/A/D/Q/E` to forward/back/strafe/turn keys (`OFF_MOVE_KEYS != 0`).
  - `CastSpell` hook records queued runes per champion; pressing `R` casts queued runes or replays the champion's last cast spell.
- **Chunked-HOG STE/Falcon Blitter 3D Viewport Speedup (`$00b7fe` & `$01311e`):**
  - `VBL_COPY` (`A5+$0DAC`): 17 × 8-row HOG (`$C0`) bursts (<= 0.45 ms/burst), guarded by `blt_busy` + busy bit so VBL never preempts foreground Blitter ops.
  - `BitBlt` (`A5+$86CC`): handles **both** opaque (`d0 < 0`, 4 passes/strip) and **all transparent colors `0..15`** (including DM's hottest 3D corridor path `d0 == 10`, 12 passes/strip via 1-plane mask at `$000C8700` with zero `tmp_buf`, `XCOUNT >= 2` avoiding real-hardware `XCOUNT==1 && NFSR==1` quirk, non-overlap check, `max_rows = 256 / XCOUNT` <= 0.38 ms/burst).
  - Mega STE 16 KB external cache preserved (`$FFFF8E21.w` probe sets `blt_3d_en = 0` on Mega STE so 16 MHz cache is never flushed by 3D Blitter passes; `blt_3d_en = 1` on STE & Falcon).
  - **1 MB STE verified (`diffs = 0 / 32,000 B` on both HoC and Corridor `physbase`):** `BitBlt+DMMAP` cycles over 125 VBLs dropped **`7.48M -> 5.81M` (-22.3%)** in HoC-idle and **`11.85M -> 8.76M` (-26.1%)** in Corridor-idle.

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
  - **`CHAOS`:** Starts `CUSTOM\CSB.DUN` (11 levels) with the 4 veteran starter champions (`AIRWING`, `AROC`, `TALON`, `LETA`).
  - **`RESUME`:** Resumes `CUSTOM\CSB[2..4].SAV`.
- **`3. CUSTOM CAMPAIGN` (gold gem):** Opens the `DMEDIT.PRG` Campaign Picker (`[Q] BACK MENU` returns to the Title Selector). When a non-CSB custom `.DUN` (e.g. `CRYPT.DUN`) is selected, the DM Entrance Door shows its centered basename above `SLOT 1`.

## `DMEDIT.PRG` — Dungeon Architect (Launcher & Custom Dungeon Editor)

Accessible via **`3. CUSTOM CAMPAIGN`** on the Title Selector or standalone via `C:\DMEDIT.PRG` from the root of `build/hd/` (pure 68000, `43,070 B`, STfm / STE / Mega STE / TT030 / Falcon 030, 1 MB+ RAM). Uses pure raw Atari ST v1.2 `DUNGEON.DAT` format (`.DUN` files compatible with DMute / CSBuild) with automatic `LEVEL_DESCS` compilation, validation, and an `Mshrink(768)` + `Pexec("RUNME.TOS")` trampoline (or `Pterm(42)` / `Pterm(0)` when launched from the loop controller) so launching DM works safely on 1 MB machines.

- **Launcher & Campaign Disk Manager:** Lists `ORIGINAL DUNGEON`, `FILES\CUSTOM\*.DUN`, and `A:\*.DUN` (deferred `etv_critic`-guarded floppy probe for fast TOS 1.04 startup).
  - `Up`/`Down` or click: Select dungeon · `Enter`/`P`: Play (writes `FILES\DMACTIVE.CFG` or clears for original)
  - `I`: Toggle party carry-over (native 68000 `DMGAME.DAT` XOR decryptor -> `DMIMPORT.TMP`) · `G`: Toggle keep gear
  - `E`: Edit selected `.DUN` · `N`: New template dungeon · `C`: Copy selected `.DUN` `HD <-> A:` (with `Dfree()` flush) · `R`: Rescan `A:\` · `Q`/`Esc`: Quit
- **Interactive Editor (15×11 parchment canvas, 1–14 floors up to 32×32):**
  - **Mouse & Keyboard:** Mouse hover/click/left-drag (continuous paint for Wall/Floor/Pit/False Wall), right-click erase/cancel, `Arrows` (cursor + auto-pan), `Space`/`Enter` (apply tool), `Backspace` (erase tile entities / cancel wire), `Esc` (cancel wire / back to Launcher).
  - **10 Tools:** `1` Wall · `2` Floor · `3` Door (EW/NS wood & portcullis) · `4` Stair (auto-creates next floor + aligned stairs up) · `5` Pit (open/closed/invisible) · `6` Teleporter (2-step src→dst) · `7` False Wall (closed/open, cyan corner pip) · `8` Start (place/rotate on L0) · `9` Wire (8 smart presets: pad open/toggle, hidden pad, btn toggle, secret btn, iron/gold/turquoise keyhole + live cyan rubber-band & connected target overlay) · `0` Object (wall sign, Champion Mirror, fountain, 10 monsters, weapons, potions, keys, food/gear, chest w/ VI potion + gold coin, clear tile).
  - **Utilities:** `[`/`]` prev/next floor · `+` add floor · `Z` cycle size (`16→24→32→16`) · `F` rename filename (8.3 `.DUN`) · `A` toggle save destination (`HD:` / `A:\`) · `I` inspect tile modal (`D` deletes all entities on tile) · `V` validate · `S` save · `T` save & playtest immediately.
- **Starter Campaign Disk (`build/DM_Campaign_Disk.st`, 720 KB FAT12):** Ships with **`CRYPT.DUN`** ("The Crypt of Ashes", `1,903 B`, 3 floors), **`CSBPRIS.DUN`** (`2,622 B`, 2 floors), **`CSB.DUN`** (`29,199 B`, 11 floors), and `README.TXT` (`694,272 B` free). Per-dungeon saves/automaps are isolated as `<NAME>.SAV` and `<NAME>.MAP` and never overwrite `DMGAME.DAT` / `DMMAP.DAT`.

## Build & Verification Tooling

```sh
python3 games/2-in_progress/3-late/dungeon-master/tools/build_hd.py            # Assemble DMMAP.BIN (22,552 B) + DMEDIT.PRG (41,056 B) + CRYPT/CSB/DMSFX & patch build/hd/
python3 games/2-in_progress/3-late/dungeon-master/tools/build_sfx.py           # Extract 21 Amiga DM v3.6 PCM samples -> FILES/DMSFX.BIN (53,652 B)
python3 games/2-in_progress/3-late/dungeon-master/tools/csb_convert.py         # Convert CSB .st/.dat -> DM v1.2 .DUN + CSBPARTY.IMP
python3 games/2-in_progress/3-late/dungeon-master/tools/build_campaign_disk.py # Build 720 KB build/DM_Campaign_Disk.st (CRYPT + CSBPRIS + CSB)
python3 games/2-in_progress/3-late/dungeon-master/tools/verify_v2_features.py  # Verify WASD+R, SLOT 1..4, DMA pan, CSB, Mega STE/TT/Falcon HW
python3 games/2-in_progress/3-late/dungeon-master/tools/profile_blitter.py     # Verify Blitter diffs==0 & measure cycle savings vs CPU
python3 games/2-in_progress/3-late/dungeon-master/tools/verify_door_menu.py    # Verify Entrance Door CAMPAIGN/EDITOR/badge/Back Door on 5/5 machines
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
