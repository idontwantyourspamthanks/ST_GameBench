# Dungeon Master Enhanced — Plan

- **Base:** `originals/DMHAGA` (v1.2 English, PP HAGA)  
- **Target machines:** 1 MB ST, 1 MB & 4 MB STE, 2 MB Mega STE, TT030 (4 MB), and Falcon 030 (4 MB)  
- **Core feature:** Real-time, spoiler-safe scrollable parchment automap with hover-inspect, Hall of Champions champion mirror names, player pins, pitch-blackness gating, `FILES/DMMAP.DAT` sidecar persistence, **plus the standalone `DMEDIT.PRG` ("Dungeon Architect") Launcher & Dungeon Editor, party carry-over (`DMIMPORT.TMP`), and 720 KB Campaign Disk (`DM_Campaign_Disk.st`) with starter 3-level quest `CRYPT.DUN` ("The Crypt of Ashes").**

---

## Locked-In Design Spec

1. **Real-time modal (`M` / `Tab`):** Full-screen `320×200` parchment map pauses DM's Timer B split (`-$2bda(a4)`/`-$2bd6(a4)`) and loads a dedicated 16-color cartographer palette while **keeping the dungeon clock, monsters, Timer A sound, and events running live**. Closing the map restores palettes and calls DM's viewport/HUD redraw (`0 B` screen backup).
2. **Pitch-blackness gating:** Walking while active party light level is `0` does **not** record new visited tiles or wall faces.
3. **Strict zero-spoiler rules:**
   - False/illusionary walls (`tile >> 5 == 6`) draw as solid stone walls until stepped through.
   - Invisible floor pads (`DB3` `graphic == 0`) are never drawn.
   - Invisible/imaginary pits and non-haze teleporters stay hidden until stepped on/triggered.
   - Hidden wall switches stay hidden until the player actually interacts with them.
4. **UX:**
   - Fresh `16×16` tile parchment map per floor (up to `512×512` virtual canvas for `32×32` floors).
   - **STE / Mega STE / Falcon 030:** 1-pixel smooth scrolling via non-HOG Blitter (`ROW_STRIP` + `COL_STRIP` + `#$4D4E` Supervisor trampoline + 68030 I+D cache flush). **STfm / TT030:** `movem.l` vertical smooth scroll + full-redraw horizontal fallback.
   - Mouse drag-to-pan, arrow/numpad pan, `C`/`Space` snap-to-party, visited-floor switcher (`↑`/`↓`), directional party arrow (N/E/S/W).
   - **Bottom 1-line hover-inspect bar:** tile type, live door/pit state, edge-anchored switch/keyhole/fountain glyph, decoded `DB2` wall inscriptions, and **Hall of Champions champion mirror names** (stopping before the encoded stat lines!).
   - **Right-click pins (2 bits/tile):** cycle `?`, `KEY`, `STASH`, `DANGER` markers on visited tiles.
5. **Memory & Save Format:**
   - Stage payload & live map state in `$0b2000..$0cf000` (116 KB free on 1 MB STE; patch HAGA 4 MB cache to `$280100` on 68000 machines so 4 MB RAM never clobbers it).
   - Sidecar file `FILES\DMMAP.DAT` (~8 KB): magic + version + DM's 32-bit `game_tick` (`-$2bc2(a4)`) signature + per-floor visited/wall-seen/discovered/pin bitmaps (`14 × 32 × 32` max). Loaded/saved cleanly alongside `DMGAME.DAT` with `Dfree()` FAT flush; vanilla `DMGAME.DAT` saves load safely with a fresh map if no matching sidecar exists. Live RAM maps are automatically captured by HAGA savestates.

---

## Implementation Phases

### Phase 1 — Reverse Engineering & Baselines *(DONE — all 6 configs)*
- [x] Promote to `2-in_progress`, create `tools/run*.sh` suite, unpack `RUNME.TOS`, map `DMLA` & `FILES/DRD`.
- [x] Capture Hall of Champions snapshot (`work/snapshots/hoc_ste_1mb.sav`) & RAM dump (`work/dumps/hoc_ste_1mb.bin`).
- [x] Locate & verify `A4`-relative dungeon pointers, `DB0..DB15`, `TEXT_DATA`, `game_tick`, Timer B split, and `DMGAME.DAT` Save/Load sites.
- [x] Prove full 14-level + Hall of Champions mirror decoding via `tools/dm_dump_map.py` and inspect `hoc_level0_preview.png` & `level1_preview.png`.
- [x] Resolve **TT030** (unpacked `RUNME.TOS` + `tools/haga_68030.py` + `CACR=$00000808` + `--fast-boot no`) and **Falcon 030** (`tools/haga_68030.py` + Falcon VIDEL ST-Low auto-switch) pristine boot blockers.

### Phase 2 — Remaining Hooks & Payload Injection *(DONE)*
- [x] Locate active darkness level (`-$2bae(a4)`), DM VBL/split hooks, wall-switch click handler (`A5+$130c6`), movement/pit/teleport hook (`A5+$11ea4`), and mouse/keyboard globals (`-$5730`/`-$5732`/`-$572e`).
- [x] Build `tools/build_hd.py` (`DMMAP.BIN` = 14,224 B at `$0BE000`, above `DMLA`'s `$0B1D44..$0BDCAC` `DMGAME.DAT` staging buffer; HAGA `force_81k` + PMMU bypass; discreet recessed `v1.0 enhanced by dad_prg` plaque on Entrance Door threshold).
- [x] Keep all `A5` hooks patched relative to live `a2` (`DM_TEXT_BASE`) and all DM globals read dynamically via `A4` (handles Mega STE `+$84` and Falcon `+$0C` shifts + HDDRIVER `+$100` shift).

### Phase 3 — Map Tracking Engine & Real-Time Modal *(DONE)*
- [x] Implement per-floor `visited` (`$0C4000`), `discovered` (`$0C4700`), `wall_seen` (`$0C4E00`, 4-bit N/E/S/W), and `pins` (`$0C6A00`, 4-bit nibble 0..4) arrays (`17,920 B` contiguous).
- [x] Wire pitch-blackness gating (`darkness >= 5` skips recording + shows `DARK!` in header) and hidden-switch reveal on `DB3` interaction hook (`A5+$130c6`).
- [x] Implement `M`/`Tab` real-time modal with warm parchment 16-color palette (`$0653`), `16×16` tiles, live door/pit state, edge-anchored pips (cyan mirrors, gold plaques, crimson discovered switches), directional party arrow, `[`/`]` floor switcher, mouse left-drag + arrow/WASD pan, and atomic VBL restore onto `$078000` (zero corruption, `game_tick` keeps running live).
- [x] Implement 1-pixel smooth parchment map scrolling (`patches/dmmap.s` Phase 6): bus-error-guarded Blitter probe (`$0BDFEC`), `ROW_STRIP` (`$0B9D00`, stride `168`) / `COL_STRIP` (`$0BA800`, stride `16`), non-HOG `$80` restart loop (`nop / btst #7 / bne.s`), `#$4D4E` Supervisor trampoline (`SR=$2300` + 68030 cache flush), 50 Hz `vbl_scroll_flag` glide, 1:1 mouse drag, `map_render_canvas` fallback without ghost cursor, and STfm/TT030 CPU fallback.

### Phase 4 — Hover-Inspect, Hall of Champions Text & Pins *(DONE)*
- [x] 68000 port of DM's 5-bit `TEXT_DATA` decoder (including escape-29 `-$275c(a4)`, escape-30 `-$271c(a4)`, and mirror truncation before gender/stat lines).
- [x] Zero-flicker bottom 1-line hover-inspect bar (378 cream pixels verified on 8 MHz STE) and right-click pin cycling (`0..4`: `[?]`, `[KEY]`, `[STASH]`, `[DANGER]`).

### Phase 5 — `FILES/DMMAP.DAT` Sidecar & Packaging *(DONE — ready for review/promotion)*
- [x] Hook `SaveGame` (`A5+$1DF20`), `NewGame` (`A5+$1E752`), and `LoadGame` (`A5+$1E7A6`) via custom Trap #1 `#$4D4D` (`DMLA $2C3E` -> `HAGA+$08`) to read/write `FILES\DMMAP.DAT` (`17,936 B`: `'DMM1'`, v1, `game_tick`, `lvl_visited_mask` + 17,920 B data).
- [x] Install position-independent `Dfree()` FAT-flush stub at `HAGA+$3900` (hooked from `HAGA+$1122`).
- [x] Verify end-to-end persistence (`tools/verify_phase5.py`: Test A Save/Resume, Test A3 pressure pad + Hook #6 hidden wall switch, Test B1 vanilla `DMGAME.DAT`, Test B2 tick-mismatch discard, Test C1–C3 standalone 8 MB ACSI `.vhd` `SIGKILL` crash-kill + `fsck.fat -n` + cold-boot `RESUME`, plus `ste1`/`megaste2` `.vhd` smoke boots).
- [x] Verify all 6/6 GEMDOS configs (`st`, `ste`, `ste4`, `megaste`, `tt`, `falcon`) on final `$0BE000` build (`tools/verify_phase2.py`, `sound=True`).
- [x] Add `tools/run_vhd.sh` and validate all 8 launchers (`bash -n` + `HATARI=echo`).
### Phase 6 — 1-Pixel Smooth Parchment Map Scrolling *(DONE — verified 6/6 + pixel-exact Blitter proof)*
- [x] Verified `BLITTER_SAVE` (`$0BDFEC`): `0` on `st`/`tt`, `1` on `ste`/`ste4`/`megaste`/`falcon`.
- [x] Verified sub-pixel drag `(0,64) → (0,59)` (`sub_y=11`), pixel-shifted hover `(08,05) WALL: HALL OF CHAMPIONS`, 50 Hz glide `C → 64`, `Down → mid=68 → 80`, and lit Level 1 (`32×32`) `dx_pos_from_0`, `dx_pos_sub`, `dx_neg_sub`, `diag_pos`, `diag_neg` all returning **`diffs=0`** against `map_render_full`.
- [x] Re-verified 6/6 GEMDOS configs (`tools/verify_phase2.py`, `sound=True`) and full Phase 5 persistence + `.vhd` `SIGKILL` crash-kill durability (`tools/verify_phase5.py`).

### Phases A–D — Custom Dungeons, `DMEDIT.PRG` Editor, Party Carry-Over & Campaign Disk *(DONE — verified)*
- [x] **Phase A (`tools/dm_dungeon_lib.py`, `patches/dmmap.s`):** Pure Atari ST v1.2 `DUNGEON.DAT` (`.DUN`, DMute/CSBuild-compatible) parser/compiler/validator (byte-exact `DRD[0:0x82A2]` `33,442 B` round-trip); custom dungeon hook via `FILES\DMACTIVE.CFG` (`$000BDED0`, 176 B, `'DMCC'`); per-dungeon `.SAV`/`.MAP` isolation (`HAGA+$3900` path override + `Dfree()` flush); `DMIMPORT.TMP` party carry-over with deferred full HUD redraw (`imp_ui_pending`); `DMMAP.BIN` = `16,006 B` (max `24,576 B`).
- [x] **Phase B (`tools/build_campaign_disk.py`):** Starter 3-level mini-dungeon **`CRYPT.DUN`** ("The Crypt of Ashes", `1,903 B`, 4 custom Champions, secret switch, Gold & Turquoise keyholes, chest, fountain, monsters, return teleporter) shipped in `build/hd/FILES/CUSTOM/CRYPT.DUN` and 720 KB FAT12 floppy `build/DM_Campaign_Disk.st` (`737,280 B`, `CRYPT.DUN` + `README.TXT`, `727,040 B` free).
- [x] **Phase C1 (`editor/`):** Standalone pure-68000 `DMEDIT.PRG` Launcher & Campaign Disk Manager (`ORIGINAL DUNGEON`, `FILES\CUSTOM\*.DUN`, `A:\*.DUN`), `etv_critic`-guarded bidirectional `HD <-> A:` copy + `Dfree()`, native 68000 `DMGAME.DAT` XOR decryptor (`save_imp.s`), `Mshrink(768)` + `Pexec("RUNME.TOS")` trampoline in first 512 B for 1 MB RAM safety, Falcon VIDEL ST-Low switch.
- [x] **Phase C2 (`editor/ed_tools.s`, `editor/ed_ui.s`, `editor/gfx.s`, `editor/launcher.s`):** Full interactive 10-tool editor (`1 WALL`, `2 FLOOR`, `3 DOOR`, `4 STAIR` auto-creating aligned floors up to 14, `5 PIT`, `6 TELEP`, `7 FALSE`, `8 START`, `9 WIRE` with 8 smart presets + live cyan rubber-band & connected wire overlay, `0 OBJ` with wall signs, Champion Mirrors, fountains, 10 monsters, weapons, potions, keys, food/gear, chests, clear), 3 inline modals (text input, pick list, tile inspector), floor resize (`16/24/32`), destination rename & `HD:/A:\` toggle, deferred `A:\` scan on boot for TOS 1.04 responsiveness (`DMEDIT.PRG` = **`39,815 B`**).
- [x] **Phase D (Verification & Docs):** End-to-end verification in Hatari (`sound=True`): `verify_phase_ab.py` PASS, `verify_phase_c1.py` PASS, `verify_phase_c2.py` PASS (authored `MYTEST.DUN` 766 B from scratch -> `A:\MYTEST.DUN`, resurrected `RYAN`, pad opened gate `0x98`, stairs descended to L1, STfm/TT030/Falcon Launcher shots verified), and `verify_phase2.py --machines st,ste,tt,falcon` 4/4 zero-regression PASS.

### Entrance Door `CAMPAIGN` / `EDITOR` Menu *(DONE — verified 5/5 machines)*
- [x] **Loop Controller (`tools/build_hd.py`):** Kept `RUNME #1` legally inside `Mshrink(0, bp1, 1536)` (`stub_entry..lc_keep_end <= 1,280 B`, `"DMLO"` at `bp1+$104`, immune to Hatari `Pexec(5)` TPA-zeroing); `load_dmmap` backs up `bp1` (`$000C9000`, 1,536 B), `bp2` (`$000C9600`, 256 B), header (`$000C9700`), and `loop_ctrl_pterm` (`$000C9710`, with fixed `movec cacr` `$4E7A,$0002`/`$4E7B,$0002`). `build_hd.py` also auto-populates `build/hd/FILES/CUSTOM/CRYPT.DUN` (`1,903 B`).
- [x] **Door UI & Hooks (`patches/dmmap.s`, `DMMAP.BIN` = `17,256 B`):** Carved stone `CAMPAIGN` (`x=226..313, y=108..130`, amber gem, `$CB`) and `EDITOR` (`x=226..313, y=137..159`, silver gem, `$CC`) buttons + recessed active campaign badge (`y=165..178`), extended `door_hitbox_tbl`, Hook 11 `map_door_click_hook` (`A5+$1A8E4`), and `haga_exit_tramp` (`HAGA+$192A`).
- [x] **`DMEDIT.PRG` `-C`/`-E` Modes (`editor/dmedit.s`, `editor/launcher.s`, `editor/ed_ui.s`, `41,056 B`):** Parses `-C` (Campaigns title, pre-select active/first `.DUN`) and `-E` (Direct Editor loading active `.DUN`), `Pterm(42)` Back Door return (`[Q] BACK DOOR`), and `clr.b lnch_need_a_scan` on `.e_back` to avoid double `A:\` probing.
- [x] **Verification:** `verify_door_menu.py` **5/5 PASS** (`st`, `ste` 6/6 full round-trip + live `CRYPT.DUN` `(0,2,2)`, `megaste`, `tt`, `falcon`, all PNGs visually inspected); `verify_phase2.py --machines st,ste,tt,falcon` **4/4 PASS**; `verify_phase5.py` passed A, A3, B1, B2, C1 (`SIGKILL` + `fsck.fat` + refreshed `build/DungeonMaster_v1.0.vhd` containing `DMEDIT.PRG` `41,056 B`, `RUNME.TOS` `13,068 B`, `DMMAP.BIN` `17,256 B`, `FILES/CUSTOM/CRYPT.DUN` `1,903 B`).
### v2.0 Enhancements (Phases 1–6) *(DONE — verified)*
- [x] **Directional Stereo DMA Audio (`tools/build_sfx.py` -> `FILES/DMSFX.BIN` 53,652 B):** 21 authentic Amiga DM v3.6 6,258 Hz PCM samples; `(dx, dy)` + facing stereo pan & distance attenuation; STE/Mega STE Microwire + bus-error-guarded Falcon crossbar (`$ff8930=$0001`, `$ff8937=$03`); 1 MB on-demand (`$000C8600`/`$000C9800`/`$000CD500`) + 2 MB+ resident (`$00100000`/`$00110000`); STfm YM untouched fallback. Verified pan symmetry (`LEFT 6074/911`, `RIGHT 911/6074`, `FRONT 4210/4210`).
- [x] **Chaos Strikes Back Converter & Pack (`tools/csb_convert.py`):** `CSBPRIS.DUN` (2,622 B, 2 levels), `CSB.DUN` (29,199 B, 11 levels, 0 broken links), `FILES/CSBPARTY.IMP` (3,296 B, `AIRWING`/`AROC`/`TALON`/`LETA`); updated 720 KB `build/DM_Campaign_Disk.st` (694,272 B free). Live boot + automap verified.
- [x] **Multi-Slot Saves (`SLOT 1..4`):** Entrance Door gold-framed pill (`$00CD`, `x=242..310, y=168..183`) + SaveDialog button 3 (`SAVE SLOT N`) redirecting `DMGAME[2..4].DAT` / `DMMAP[2..4].DAT` (or custom `<STEM>[2..4].SAV/.MAP`). Cold-boot `SLOT 2` `RESUME` verified.
- [x] **`WASD+Q/E` & `R` Last-Spell Quick-Cast:** Remapped under `OFF_MOVE_KEYS != 0`; `CastSpell` hook records queued runes per champion, `R` casts queued or replays last spell (5 mana spent verified).
- [x] **Chunked-HOG (`$C0`, <= 0.45 ms/burst) STE/Falcon Blitter 3D Speedup:** `VBL_COPY` (`$00b7fe`, 17×8 rows, `blt_busy` VBL lock) + `BitBlt` (`$01311e`, opaque `d0 < 0` 4-pass + transparent `0..15` incl. hottest `d0 == 10` 12-pass via 1-plane mask at `$000C8700`, `XCOUNT >= 2`, non-overlap check, Mega STE `$FFFF8E21.w` cache preservation). Verified `0 / 32,000 B` diff on both HoC & Corridor `physbase`; `BitBlt+DMMAP` cycles `-22.3%` HoC / `-26.1%` Corridor.
- [x] **Credit Plaque `v2.0` & Regression:** `credit_text` = `"v2.0 enhanced by dad_prg"` (`DMMAP.BIN` = `22,552 B / 24,576 B`), `verify_v2_features.py` ALL PASS (Tests 1–4 incl. `megaste`/`tt`/`falcon` + crossbar), `verify_door_menu.py` 5/5 PASS, `verify_phase2.py` 6/6 PASS (`st`, `ste`, `ste4`, `megaste`, `tt`, `falcon`), `verify_phase5.py` ALL PASS (A/A3/B1/B2 + Test C `DungeonMaster_v2.0.vhd` `8,389,632 B` `SIGKILL` + `fsck.fat -n` + cold-boot `RESUME` + `ste1`/`megaste2` smoke boots), all 8 `tools/run*.sh` pass `bash -n` + `HATARI=echo`.
- [x] **Pre-Door Pixel-Art Title Selector & Authentic CSB Door:**
  - `tools/build_title_art.py` composes `FILES/TITLE.PI1` (`32,034 B`, authentic DM dragon-eye/ivy + blue-tinted CSB cracked rune door/4 skulls + golden `DUNGEON MASTER` & FTL `CHAOS STRIKES BACK` logos + obsidian plinth) and `FILES/CSBDOOR.PI1` (`32,034 B`, cursor-free `PRISON` diamond + carved `CHAOS` button matching `PRISON`/`RESUME`).
  - `DMEDIT.PRG -M` (`editor/title_menu.s`, `43,070 B`, 0 B extra BSS via `ed_io_buf`): boots straight into the Title Selector (`1. DUNGEON MASTER`, `2. CHAOS STRIKES BACK`, `3. CUSTOM CAMPAIGN`; `Esc`/`Q` -> `Pterm(0)`). `RUNME #1` handles `rc=10/11/12/42/0`.
  - Clean DM Door (`DMMAP.BIN` = `21,590 B / 24,576 B`): removed `CAMPAIGN`/`EDITOR` clutter (original ivy restored!), added discreet `MENU` (`$00CE`) + `OFF_HOOK_DOORESC` (`A5+$1F0DC`) `Esc`-to-Title return, centered custom campaign badge above `SLOT 1`, and authentic CSB Door (`csb_door_hitbox_tbl`: `$00CF` `PRISON`, `$00C9` `RESUME`, `$00C8` `CHAOS`, `$00CD` `SLOT 1..4`, `$00CE` `MENU`, `$00CA` `CREDITS`).
- [ ] *Pending Ryan's decision:* commit/push and pre-release promotion to `3-done`. *(Note: TT030 standalone `.vhd` under stock `HDDRIVER.SYS` hits a double bus error after `D15RF.FIC` load; TT030 GEMDOS/folder boot passes cleanly.)*
