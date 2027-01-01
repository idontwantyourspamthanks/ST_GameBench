# Dungeon Master v1.2 (`DMHAGA`) — Reverse Engineering Map

All addresses below were verified against live 1 MB STE (TOS 1.62) RAM dump `work/dumps/hoc_ste_1mb.bin`, snapshot `work/snapshots/hoc_ste_1mb.sav`, and `originals/DMHAGA/FILES/DMLA` + `FILES/DRD`.

---

## 1. Boot Chain & Multi-Machine Findings

### `DMHAGA` layout & `FILES/DMLA`
- `RUNME.TOS` (3,214 B, LZ-packed) unpacks via `tools/pp_depack.py` to `work/unpacked/runme_unpacked.tos` (11,898 B: `text=$2de0`, `data=22`, `bss=111206`).
- `RUNME.TOS` loads `HAGA` (13,448 B, md5 `b34607ed...`, identical resident service), displays `FDM250.HST` (STE) / `DM240D.BMP` (TT/Falcon), and executes `FILES/DMLA` (97,852 B TOS PRG: `text=1,748 B`, `data=95,688 B`).
- `DMLA` loader stub:
  - Copies packed game payload (`$1314..$1702c`) to `$44000`, unpacker (`$00d8..$08d8`) to `$6800`, and jumps to `$6800`.
  - Unpacks DM's TOS executable to a fixed low-RAM base, installs PP's Trap #1 (`$84.w`) interceptor at **`$002c00`** (remapping `DMGAME.DAT`, `DUNGEON.DAT`, `GRAPHICS.DAT` → `FILES/DRD`), applies 3 PP RAM patches (`$1cef4`, `$1cf06`, `$145d6`), and jumps into DM.
- `FILES/DRD` (356,300 B) opens with **uncompressed standard Atari ST `DUNGEON.DAT`**:
  - `seed=$0063`, `map_sz=12,366 B`, `n_lvl=14`, `txt_wc=1,749` words (3,498 B), `start_pos=$0861` (`x=1, y=3, dir=2`), `obj_list=1,682` words.
  - Original DB counts: `DB0=170`, `DB1=179`, `DB2=125`, `DB3=683`, `DB4=182`, `DB5=107`, `DB6=121`, `DB7=35`, `DB8=56`, `DB9=12`, `DB10=280`, `DB11..15=0`.
  - Estimated `DUNGEON.DAT` size: `32,618 B` (`$7f6a`).

### Multi-Machine Pristine Baseline Results
| Machine | TOS / RAM | Result | Notes |
|---|---|---|---|
| **STE** | TOS 1.62 / 1 MB | **PASS** (Hall of Champions) | `A4=$0326AA`, `A5=$00AA52`, `$68=$0d0178`, `$70=$00b66c`, `$118=$00b568`, `$120=$00b57e`, `$ff8201=$078000` |
| **Mega STE** | TOS 2.06 / 2 MB | **PASS** (Automap verified) | `DM_TEXT_BASE == A5 == $00AAD6` (+132 B vs STE/TT), `A4=$03272E`, `$118=$00b568`, `$120=$00b57e`, `$ff8201=$078000`; HAGA resident shifted `$0d0228` → `$1b5a28` |
| **TT030** | TOS 3.06 / 4 MB (`--mmu true`) | **PASS** (Dungeon Door, fixed) | Pristine LZ-packed `RUNME.TOS` lacked a 68030 I-cache flush after self-depacking (skipped `Fopen("HAGA")` on `--mmu true`) and TOS 3.06 skipped `--auto` with `--fast-boot yes`. Using unpacked `RUNME.TOS` + `tools/haga_68030.py` (`D15RF`/`D15RH` + HAGA PMMU bypass) + `--fast-boot no` boots cleanly (`A4=$0326AA`, `A5=$00AA52`, `work/dumps/tt_unpacked_probe.png`). |
| **Falcon 030** | TOS 4.04 / 4 MB | **PASS** (Dungeon Door, fixed) | Pristine `DMHAGA` halted with `SYSTEM ERROR 40` at `$00b952` (`dm_malloc` out of heap). `D15RF.FIC` (`c968ea4d...`), `D15RH.FIC` (`36d43058...`), and `HAGA` (`b34607ed...`) are identical to `player-manager`/`kick-off-2`. Applying `tools/haga_68030.py` (`patch_d15_fic` + `patch_haga_pmmu_bypass(force_81k=True)` + Falcon VIDEL ST-Low auto-switch) boots cleanly (`A4=$0326B6`, `A5=$00AA5E`, +12 B shift vs STE/TT, `work/dumps/falcon_68030_probe.png`). |

> **Important:** Because `DM_TEXT_BASE == A5` and `A4` shift by +12 B on Falcon (`A4=$0326B6`, `A5=$00AA5E` vs `$0326AA`/`$00AA52` on STE/Mega STE/TT), all DM hooks MUST be patched relative to `a2` (`DM_TEXT_BASE`) inside `DMLA`, and all DM globals MUST be read via **`A4`** dynamically.

---

## 2. 1 MB STE Memory Map (`hoc_ste_1mb.bin`)

Occupied 4 KB pages:
- `$000000..$034000` (208 KB) — TOS vars, PP Trap #1 (`$2c00`), DM jump table (`A5=$00aa52`), DM code, `A4` globals (`$0326aa`), stack (`USP/ISP=$033308`).
- `$034000..$03e000` (40 KB) — Zero/unused gap between stack and DM heap.
- `$03e000..$078000` (232 KB) — DM's downward-allocated heap (`DUNGEON.DAT`, `GRAPHICS.DAT`, runtime buffers).
  - DM allocator vars: `-$57f8(a4)=$00a84e`, `-$57f4(a4)=$033c36`, `-$57f0(a4)=$03edc8`, `-$57ec(a4)=$05a81a`, `-$57e8(a4)=$000460` (only **1,120 B** free in DM's internal heap!).
- `$078000..$080000` (32 KB) — Primary ST-Low screen buffer (`$ff8201/$ff8203 = $078000`, single-buffered).
- `$081000..$0b1d40` (196 KB) — PP HAGA chunk cache (forced on 4 MB 68000 & 68030 via `haga_68030.patch_haga_pmmu_bypass(force_81k=True)`).
- **`$0b1d44..$0bdcac` (49,000 B)** — **`DMLA+$0470` `DMGAME.DAT` staging buffer** (`$081000 + $030d40 + 4`, size `$bf68`; actual `DMGAME.DAT` = 47,916 B → `$0b1d44..$0bd870`). **Do NOT place persistent code or map arrays here!**
- **`$0b1d40..$0cfc36` (122,615 B)** — Verified clean zero gap on 1 MB STfm/STE (`work/dumps/hoc_ste_1mb.bin`: last non-zero below = `$0b1d3f`, first non-zero above = `$0cfc37`).
- **Final Dungeon Master Enhanced Automap Layout (zero overlap with `DMGAME.DAT`):**
  - `$0b2000..$0b9cff` (32,000 B, 256-B aligned): `MAP_FB` (`$ff8201/$ff8203 = $0b/$20`; mutually exclusive with `SaveGame`/`LoadGame`, also reused as `DMMAP.DAT` 17,936-B I/O buffer when `map_state == 0`).
  - `$0b9d00..$0ba77f` (2,688 B): `ROW_STRIP` (`21×16` tile strip, stride `168` B).
  - `$0ba800..$0bb3ff` (3,072 B): `COL_STRIP` (`2×12` tile strip, stride `16` B).
  - `$0bded0..$0bdf7f` (176 B): optional `FILES\DMACTIVE.CFG` (`'DMCC'`, 48 B `dun_path`, 48 B `sav_path`, 48 B `map_path`, `import_flag.w`, `keep_gear.w`) loaded by `RUNME.TOS` `load_dmmap` stub when present.
  - `$0bdfe8..$0bdfef`: smooth-scroll diagnostic metadata (`$0bdfe8` `cam_px`, `$0bdfea` `cam_py`, `$0bdfec` `has_blitter`: `0`=STfm/TT, `1`=STE/Mega STE/Falcon).
  - `$0bdff4..$0bdfff`: metadata (`$0bdff4` `ftr_buf` ptr, `$0bdff8` `'DMMP'`/`'DMMF'`, `$0bdffc` saved `DM_TEXT_BASE == A5`).
  - `$0be000..$0c3fff` holds the resident map, including the explored-floor view. RUNME reads up to `$0c6a00` exclusive on each boot. The one-shot hook installer can borrow the empty visited, discovered and wall bitmaps. The entry point checks the file tail, calls the installer, then clears the map arrays from resident code before gameplay. Assembly guards check the resident boundary and the load window separately. The existing DMM1 offsets are unchanged.
  - `$0c4000..$0c85ff` (**17,920 B contiguous**): `MAP_VISITED` (`$0c4000`, 1,792 B) + `MAP_DISCOVERED` (`$0c4700`, 1,792 B) + `MAP_WALL_SEEN` (`$0c4e00`, 7,168 B) + `MAP_PINS` (`$0c6a00`, 7,168 B).
  - `$0c8600..$0cfc36`: ~30 KB clean headroom below `D15RH.FIC`/HAGA on 1 MB STfm/STE.
- `$0cf000..$0e6000` (92 KB) — HAGA resident disk service & buffers (1 MB STE: `haga_base` at `$0608.w` = `$0f8000`).
- `$0e8000..$0fc000` (80 KB) — HAGA/TOS upper RAM.

---

## 3. Verified `A4`-Relative Dungeon & Runtime Pointers

On STE/Mega STE (`A4=$0326AA`, `A5=$00AA52`):

| `A4` Offset | STE Addr | Live Value | Purpose | Evidence |
|---|---:|---:|---|---|
| `-$28ca(a4)` | `$02fde0` | `$068150` | `DUNGEON_HDR` (44 B, runtime expanded DB counts) | Exact match to `DRD[0:8]` (`00 63 30 4e 0e 00 06 d5`) |
| `-$28c6(a4)` | `$02fde4` | `$068070` | `LEVEL_DESCS` (14 × 16 B) | Exact match to `DRD[44:60]`; 12 code refs (`$139e6`..`$28e5c`) |
| `-$28d2(a4)` | `$02fdd8` | `$067d38` | `COL_OBJ_IDX` (412 `u16`s, one per dungeon column) | Exact match to `DRD[0x10c:]` |
| `-$28dc(a4)` | `$02fdce` | `$066dbc` | `OBJ_LIST` (`u16` object chain heads, `$fffe`-terminated) | Exact match to `DRD[0x444:]` |
| `-$2866(a4)` | `$02fe44` | `$066012` | `TEXT_DATA` (`1,749` `u16`s, 3 × 5-bit chars/word) | Disasm `$14b80: move.l -$2866(a4), d0` |
| `-$28c2(a4)` | `$02fde8` | `$05ef76` | `MAP_DATA` (12,366 B contiguous column-major tiles) | Equals `COL_PTRS[0]` |
| `-$28b4(a4)` | `$02fdf6` | `$05e906` | `COL_PTRS` (412 `u32` pointers into `MAP_DATA`) | Disasm `$13f58: movea.l -$28b4(a4), a0`; 412 = sum of widths |
| `-$291c(a4)..-$28e0(a4)` | `$02fd8e..$02fdca` | `$065d6a..$061fc4` | `DB0..DB15` array base pointers (`u32[16]`) | `DB0=$65d6a`, `DB1=$65938`, `DB2=$65744`, `DB3=$641ec`, `DB4=$631dc`, `DB5=$62ea0`, `DB6=$62adc`, `DB7=$62a50`, `DB8=$6295c`, `DB9=$628fc`, `DB10=$6226c`, `DB14=$6208c`, `DB15=$61fc4` |
| `-$271c(a4)` | `$02ff8e` | — | Escape-30 scroll/plain text table (8 B/entry: `0="?"`, `1="!"`, `2="THE "`, `3="YOU "`) | Disasm `$14bec: lea.l -$271c(a4), a0` |
| `-$285c(a4)` | — | — | Escape-30 wall text table (8 B/entry) | Disasm `$14bfe: lea.l -$285c(a4), a0` |
| `-$275c(a4)` | — | — | Escape-29 extended char table (2 B/entry: `'a'..'x'`, `'0'..'7'`) | Disasm `$14c14..$14c2a` |
| `-$3152(a4)` | `$02f558` | `$0003` | Party state word (verify `facing` vs `level` in Phase 2 step probe) | Refs `$194c4`, `$1b824`, `$1b890`, `$1ce88` |
| `-$3150(a4)` | `$02f55a` | `$0000` | `party_level` (0 = Hall of Champions) | Refs `$194a6`, `$1b806`, `$1c3d6` |
| `-$314c(a4)` | `$02f55e` | `$0003` | `party_y` (live diff: `3 → 4 → 5` on `Up, Up`) | Live Hatari diff + refs `$175ac`, `$17bf4`, `$19490`, `$1b7f0`, `$1b882` |
| `-$314a(a4)` | `$02f560` | `$0001` | `party_x` (live diff: `1 → 0` on `Right` sidestep) | Live Hatari diff + refs `$175a4`, `$17bec`, `$1947c`, `$1b7dc`, `$1b87a` |
| `-$2bb8(a4)` | `$02faf2` | `$0000` | `party_level` (0 = Hall of Champions) | Canonical party level used by main loop `$02a1bc`, `$028a54`, `$01533e` |
| `-$2bb6(a4)` | `$02faf4` | `$0002` | `party_facing` (`0=N,1=E,2=S,3=W`) | Verified with `dx/dy` tables `-$1c5a`/`-$1c62` and `$02a16a` |
| `-$2bb4(a4)` | `$02faf6` | `$0003` | `party_y` (live map coord) | Main loop `$00b0f4`, `$00b130`, `$028a44` |
| `-$2bb2(a4)` | `$02faf8` | `$0001` | `party_x` (live map coord) | Main loop `$00b0f8`, `$00b134`, `$028a36` |
| `-$1c5a(a4)` | — | `(0,1,0,-1)` | `dx[4]` facing delta X table | Verified from `hoc_ste_1mb.bin` |
| `-$1c62(a4)` | — | `(-1,0,1,0)` | `dy[4]` facing delta Y table | Verified from `hoc_ste_1mb.bin` |
| `-$2bae(a4)` | `$02fafc` | `$0000` | Active darkness level (`0..5`, `5` = pitch black / light level 0) | Light calc `$022890..$02293a`; selects 1 of 6 palettes at `-$228(a4)` |
| `-$2bac(a4)` | `$02fafe` | `$0000` | Game-ended / halt flag (`0` during active dungeon play) | Checked at `$00b182` before incrementing `game_tick` |
| `-$2cca(a4)` | — | `$078000` | DM screen base address | VBL `$00b802`, `$00b7ba` |
| `-$2b9e(a4)` | — | — | `224×136` viewport backbuffer pointer | VBL `$00b7fe` |
| `-$5730(a4)` / `-$5732(a4)` | `$02cf7a`/`$02cf78` | `$00ff`/`$0033` | Mouse X (`0..319`) / Mouse Y (`0..199`) | Updated in IKBD `$00d91e..$00d956` |
| `-$572e(a4)` | `$02cf7c` | `$0000` | Mouse buttons (raw IKBD byte 0 `& 3`: bit 1 = `$02` Left, bit 0 = `$01` Right) | Updated in IKBD `$00d8f8..$00d9a4` |
| `-$3fcc(a4)` / `-$3fce(a4)` | — | — | Click/input ring buffer head / tail | Polled at `JT $0516` (`$024fb6..$024fcc`) |
| `-$2bc2(a4)` | `$02fae8` | long | 32-bit `game_tick` counter | Live diff (`$14 → $1c → $24 → $2b → $33`); incremented at `A5+$073a` (`$00b18c`); copied to save header at `$2863c` |

### Runtime DB Counts (`DUNGEON_HDR+12..+43`)
`DB0=170`, `DB1=179`, `DB2=125`, `DB3=683`, `DB4=257` (+75), `DB5=207` (+100), `DB6=241` (+120), `DB7=35`, `DB8=61` (+5), `DB9=12`, `DB10=420` (+140), `DB11..13=0`, `DB14=60`, `DB15=50`.
Record sizes (verified against `-$1c72(a4)` & `DRD[0:0x82A2]`): `[4, 6, 4, 8, 16, 4, 4, 4, 4, 8, 4, 0, 0, 0, 8, 4]` (`DB14=8`, `DB15=4`).
- `LevelDesc.w12` (`+0x0C`): `n_mon = (w12 >> 4) & 0xF`, `n_dorn = w12 & 0xF`.
- **Champion Mirror portrait invariant (`$00e3dc`):** DM only loads graphic `#$1a` (portraits sheet) on levels where `n_mon == 0`.
- `DB3` actuator `w4`: bits 12..15 = `gfx_slot`, bit 11 = `local_target`, bits 7..10 = `delay (0..15)`, bit 6 = `sound`, bit 5 = `invert`, bits 3..4 = `action (0=set/open, 1=clear/close, 2=toggle, 3=hold)`, bit 2 = `once`; `w6 = (target_y << 11) | (target_x << 6) | (target_face << 4)`.
- `DB0` door `w2`: bit 0 = `door_type (0=wood, 1=portcullis)`, bits 1..4 = `1-based door_orn slot`, bit 6 = `btn`, bit 7 = `chop`, bit 8 = `bash`.
- Champion Mirror `DB2` stat scaling: `hp` and `mana` are stored **raw**, only `stamina` is stored **`* 10`**.

### Verified Tile Encoding (1 byte/tile, column-major `col_ptrs[col_base + x][y]`)
- `tile >> 5`: `0`=Wall, `1`=Floor, `2`=Pit, `3`=Stairs (`bit 2`=Up), `4`=Door (`bit 3`=E/W orient, `bits 0..2`=state), `5`=Teleporter (`bit 2`=visible blue haze), `6`=False/Illusionary wall.
- `tile & 0x10`: cell has linked objects in `OBJ_LIST[COL_OBJ_IDX[col]]` (`$fffe`-terminated).
- Object ID (`u16`): `bits 15..14` = wall side (`0=N,1=E,2=S,3=W`), `bits 13..10` = DB index, `bits 9..0` = record index.
- `DB2` (Text / Champion Mirrors, 4 B): `w2 & 1` = visible flag, `(w2 >> 3) & $1fff` = word offset into `TEXT_DATA`.
- `DB3` (Actuators, 8 B): `w2 & $7f` = actuator type (`127` = champion mirror), `(w4 >> 12) & $f` = graphic ID (`0` = invisible trigger/pad).

---

## 4. Interrupts, Palette Splits, Input & Save/Load Hooks

- **VBL (`$70.w` = `$00b66c`)**: loads `A4`/`A5` from `$b55e`/`$b562`; checks `-$2bda(a4)` → copies `-$2bd8(a4)` into `-$2bd6(a4)`; if `-$2bd6(a4) != 0`, clears `-$2cd0(a4)` and arms Timer B (`$fa1b`/`$fa21 = $1f`).
- **Timer B (`$120.w` = `$00b57e`)**:
  - Pass 0 (`-$2cd0(a4) == 0`): re-arms Timer B to `$8b`, loads 16-color 3D viewport palette **`-$2ca6(a4)`** (`$02fa04`) into `$ff8240`.
  - Pass 1: loads 16-color UI/border palette **`-$2cc6(a4)`** (`$02f9e4`) into `$ff8240`, disables Timer B.
  - **Automap modal hook:** zeroing `-$2bda(a4)` & `-$2bd6(a4)` disables split cleanly while the map is open so the dedicated 16-color parchment palette stays solid across the whole `320×200` screen; restoring them on close brings back DM's exact palettes and torch darkening.
- **IKBD (`$118.w` = `$00b568`)**: raises IPL to 5, jumps to `$0d34c6` (dispatches through `$e4a`/`$e4e` and `$e32`/`$e36` handlers at `$0d352e`).
- **Save / Load (`DMGAME.DAT`)**:
  - Strings: `-$55fa(a4)` = `"A:\DMGAME.DAT"`, `-$55fe(a4)` = `"A:\DMGAME.BAK"`. File handle: `-$5600(a4)`.
  - **Save routine:** `$0285d2` (`Fdelete` `.BAK`), `$0285e4` (`Frename` `.DAT`→`.BAK`), `$0285f8` (`Fcreate` `.DAT`), `$02863c` (`move.l -$2bc2(a4), -$5556(a6)` stores 32-bit game tick in save header).
  - **Load routine:** `$028f84` (`Fopen` `.DAT`), `$028f9c` (`Fopen` `.BAK`).
  - Sidecar hook target: save/load `FILES\DMMAP.DAT` right after `DMGAME.DAT` succeeds, validate against DM's 32-bit `game_tick` (`-$2bc2(a4)`), and call `Dfree()` after `Fclose()` to flush FAT/dir sectors.
- **Verified `A5`-relative (`DM_TEXT_BASE`) hook sites (`A5=$00AA52` on ST/STE/Mega STE/TT, `$00AA5E` on Falcon):**
  - VBL split check: `A5+$0c26` (`$00b678`: `4a 6c d4 26 67 06` — `tst.w -$2bda(a4); beq.b +6`), normal continue `A5+$0c32` (`$00b684`), sound+tick tail `A5+$0e38` (`$00b88a`).
  - Main loop tick: `A5+$073a` (`$00b18c`: `52 ac d4 3e 20 2c d4 3e` — `addq.l #1,-$2bc2(a4); move.l -$2bc2(a4),d0`).
  - Keyboard poll dispatch (`Crawcin`): `A5+$07b4` (`$00b206`: `2f 00 4e ad 05 58 58 8f` — `move.l d0,-(sp); jsr $558(a5); addq.l #4,sp`).
  - Event/click dispatch: `A5+$07e8` (`$00b23a`: `4e ad 05 16 30 2c d4 2c` — `jsr $516(a5); move.w -$2bd4(a4),d0`).
  - `MoveObject` tile entry check (Hook 5): `A5+$11ea4` (`$01c8f6`: `42 46 1c 10 30 06 ea 40` — `clr.w d6; move.b (a0),d6; move.w d6,d0; asr.w #5,d0`); `d7 == $ffff` for party, `$e(a6)=dst_x`, `$10(a6)=dst_y`, `-$28b6(a4)=loaded_level`.
  - `ClickWallActuator` triggered (Hook 6): `A5+$130c6` (`$01db18`: `3d 7c 00 01 ff f8` — `move.w #1, -$8(a6)`); fires iff player interacts with wall actuator at `($8(a6), $a(a6))` on `party_level` (`-$2bb8(a4)`).
  - `SaveGame` success (Hook 7): `A5+$1df20` (`$028972`: `39 7c 00 01 a9 f8` — `move.w #1, -$5608(a4)` right after `DMGAME.DAT` `Fclose`); writes `FILES\DMMAP.DAT`.
  - `LoadGame` new-game start (Hook 8): `A5+$1e752` (`$0291a4`: `4e ad 03 54 4e ad 02 be` — `jsr $354(a5); jsr $2be(a5)`); clears map arrays on fresh dungeon start.
  - `LoadGame` saved-game success (Hook 9): `A5+$1e7a6` (`$0291f8`: `39 7c 00 01 a9 f8` — `move.w #1, -$5608(a4)` when `-$2ba2(a4) == 0`); reads/validates `FILES\DMMAP.DAT`.
  - Entrance Door palette fade (Hook 10): `A5+$1eef8` (`$02994a`: `48 6c fe 98 4e ba f9 5a 58 8f` — `pea -$168(a4); jsr $292aa(pc); addq.l #4,sp`); draws recessed `$000` plaque (`x=42..169, y=191..198`) with color 2 (`$444`) `"v1.0 enhanced by dad_prg"` onto `OFF_SCREEN_PTR(a4)`.
- **Phase 5 Sidecar Persistence (`FILES\DMMAP.DAT`, 17,936 B):**
  - Header (16 B): `'DMM1'` (`u32`), version `1` (`u16`), reserved `0` (`u16`), `game_tick` `-$2bc2(a4)` (`u32`), `lvl_visited_mask` (`u32`).
  - Body (17,920 B): contiguous copy of `$0c4000..$0c85ff` (`MAP_VISITED`, `MAP_DISCOVERED`, `MAP_WALL_SEEN`, `MAP_PINS`).
  - **Custom Trap #1 dispatcher (`DMLA+$0258` → `$2c3e.w`):** Opcode `#$4d4d` (`'MM'`) forwards a 28-byte parameter block (`buf.l, off.l, len.l, cmd.w ['cR'=$6352 write / 0 read], name[14]`) straight to `haga_base + word[haga_base+8]`. Opcode `#$4d4e` (`'MN'`) executes Blitter workers in Supervisor mode (`SR=$2300`, keeping Timer A sound & IKBD alive) and flushes 68030 I+D caches (`CACR |= $0808`) on exit when `cpu_is_020 != 0`.
- **Phase 6 Smooth Scrolling (`patches/dmmap.s`):**
  - Bus-error-guarded Blitter probe at boot (`SR=$2700`, save/restore `$0008.w` and `sp` in `a3`): `tst.w $ffff8a3c.w` sets `has_blitter` / `BLITTER_SAVE` (`$0bdfec`) = `0` on STfm/TT030, `1` on STE/Mega STE/Falcon 030.
  - Non-HOG Blitter restart loop (`move.b #$80,$3c(a6); nop; btst #7,$3c(a6); bne.s`) — never `bset`/`tas`.
  - `copy_strip_rows_to_fb`, `scroll_fb_delta` (`dx>0` ascending `FXSR=1`/`skew=16-dx`; `dx<0` descending `XINC=-8`/`FXSR=1`/`skew=r`), `stamp_col_edge_to_fb` (`XCOUNT=1` masked edge stamp), and `fill_exposed_vstrip` (`n1` preserved across `render_tile_row`).
  - `map_render_canvas` separated from `cursor_draw` so `.msd_full` fallback never stamps a ghost cursor.
  - 50 Hz `vbl_scroll_flag` glide (`step = clamp(|delta|>>2, 1, 8)`), 1:1 mouse drag, `live_refresh_cnt` full-redraw throttle (every 6 ticks when stationary & not dragging).
  - **`Dfree()` FAT-flush durability stub:** Position-independent stub copied to `haga_base + $3900` (above TT PMMU table `+$382f`), called via `bsr.w $3900` at `haga_base + $1122` (displaced `move.w #$2700,sr`). Calls GEMDOS `Dfree(buf, 0)` after `Fclose()` on writes (`$0c(a6) == $5772`), making both `DMGAME.DAT` and `DMMAP.DAT` immediately durable across power-off.
  - **`load_dmmap` 68030 cache handling:** `RUNME.TOS` prefix stub clears `$0b2000..$0c8fff`, loads `FILES\DMMAP.BIN` → `$0be000`, and sets `CACR = $00000808` (flush + disable during `DMLA`/`D15RF` self-mod depack) behind runtime `(a0,d0.w*2)` CPU detection.
- **Hall of Champions mirror object layout (verified on `(7,8)`/`(7,9)` HALK):**
  - Wall tile `(wx, wy)` holds `DB3` (`atype = w2 & $7f == 127`) on face `side = (oid >> 14) & 3`.
  - The adjacent floor tile `(wx + dx[side], wy + dy[side])` holds the champion's `DB2` record (`w2 & 1 == 0`, lines separated by code `28`: `NAME / TITLE /  / M|F / stats`).
  - Visible wall inscriptions (`"HALL OF CHAMPIONS"`, `"VI ALTAR OF REBIRTH"`) sit directly on the wall tile as `DB2` with `w2 & 1 == 1`.
- **Known caveat:**
  - **TT030 standalone ACSI `.vhd` (`HDDRIVER.SYS` + stock PP `HAGA`/`D15RF.FIC`):** hits a Hatari double bus error right after `Fclose(D15RF.FIC)` (`PC=$3fab80`) on both `--mmu true` and `--mmu false`, even with `CACR=$00000808`. TT030 GEMDOS/folder launch passes cleanly; standalone `.vhd` passes on 1 MB STE, 4 MB STE, and 2 MB Mega STE.

---

## 5. Verification Proofs
- `tools/dm_dump_map.py` read `work/dumps/hoc_ste_1mb.bin` strictly via `A4`-relative pointers and decoded **all 14 floors** plus **all 24 Hall of Champions champion mirrors** (DAROOU, HALK, WU TSE, AZIZI, LEIF, ELIJA, SYRA, TIGGY, IAIDO, ZED, GANDO, STAMM, LINFLAS, WUUF, LEYLA, MOPHUS, CHANI, BORIS, SONJA, HAWK, ALEX, HISSSSA, GOTHMOG, NABI), `"HALL OF CHAMPIONS"`, `"VI ALTAR OF REBIRTH"`, `"WELCOME BACK BRAVE ADVENTURERS."`, and Lord Chaos's ending text.
- Visual map previews verified: `work/dumps/hoc_level0_preview.png` and `work/dumps/level1_preview.png`.
- **Final `$0be000` Phase 6 build (`DMMAP.BIN` = 14,224 B) — 6/6 GEMDOS configs PASS (`tools/verify_phase2.py`, `sound=True`):**

| Config | `DM_TEXT_BASE` (`A5`) | `A4` | Blitter (`$0BDFEC`) | Video Base (open) | Tick Delta (open) | Result |
|---|---:|---:|---:|---:|---:|---|
| STfm 1 MB (TOS 1.04) | `$00AA52` | `$0326AA` | `0` (CPU) | `$0B0020` | `63 → 78` (+15) | **PASS** |
| STE 1 MB (TOS 1.62) | `$00AA52` | `$0326AA` | `1` (Blitter) | `$0B0020` | `812 → 824` (+12) | **PASS** (full features + smooth drag `(0,64)→(0,59)`, shifted hover, glide `C→64`/`Down→80`, lit L1 Blitter 5/5 `diffs=0`) |
| STE 4 MB (TOS 1.62) | `$00AA52` | `$0326AA` | `1` (Blitter) | `$0B0020` | `63 → 78` (+15) | **PASS** |
| Mega STE 2 MB (TOS 2.06) | `$00AAD6` | `$03272E` | `1` (Blitter) | `$0B0020` | `76 → 94` (+18) | **PASS** |
| TT030 4 MB (TOS 3.06, `--mmu true`) | `$00AA52` | `$0326AA` | `0` (CPU) | `$0B0020` | `75 → 94` (+19) | **PASS** |
| Falcon 030 4 MB (TOS 4.04) | `$00AA5E` | `$0326B6` | `1` (Blitter) | `$0B0020` | `63 → 78` (+15) | **PASS** |

- **Phase 5/6 Smooth Scroll & Blitter Proof (`tools/verify_phase2.py`, STE 1 MB):**
  - `phase6_smooth_ste.png`: sub-pixel vertical drag `(0,64) → (0,59)` (`sub_y=11`), pixel-shifted hover `y=41` → `'(08,05) WALL: HALL OF CHAMPIONS'`, zero top-edge smear.
  - Keyboard glide: `C` → `(0,64)`, `Down` → `mid=68 → (0,80)`.
  - Lit Level 1 (`32×32`, `phase6_blitter_hscroll_ste.png`): `dx_pos_from_0` `(0,0)→(9,0)`, `dx_pos_sub` `(9,0)→(19,0)`, `dx_neg_sub` `(19,0)→(15,0)`, `diag_pos` `(15,0)→(24,10)`, `diag_neg` `(24,10)→(20,5)` — **all 5 returned `diffs=0` vs `map_render_full`**.
- **Phase 5 Persistence & `.vhd` Durability (`tools/verify_phase5.py` on final 14,224 B build, `sound=True`):**
  - **Test A (GEMDOS Save/Resume):** `DMGAME.DAT` (47,916 B) + `DMMAP.DAT` (17,936 B, `'DMM1'`, v1, `tick=191`, `lvl_mask=0x1`); cold-boot `RESUME` restored `pos=(0,7,9)`, `v(1,3)=True`, `v(7,9)=True`, `p(7,9)=2`, `p(8,9)=1`.
  - **Test A3 (Pressure pad + Hook #6):** `(06,09) PRESSURE PAD`; `(03,14)` stayed `STONE WALL` (`disc=False`) before click and became `WALL SWITCH` (`disc=True`) after viewport click.
  - **Test B1 / B2:** Missing `DMMAP.DAT` and tick-mismatched `DMMAP.DAT` both resumed cleanly with cleared old map (`v(1,3)=False`, `p(7,9)=0`).
  - **Test C1–C3 (8 MB ACSI `.vhd`, 4 MB STE TOS 1.62, `SIGKILL` 2 s post-Save):** `mdir` showed `DMMAP.BIN` (14,224 B) + `DMGAME.DAT` (47,916 B) + `DMMAP.DAT` (17,936 B) intact; `fsck.fat -n` showed 0 FAT/dir/cluster errors (only HDDRIVER's intentional `bra.s +2` overlap in the last 2 B of the boot-sector label); cold-boot `RESUME` restored `pos=(0,7,9)`, `v(1,3)=True`, `v(7,9)=True`, `p(7,9)=2`.
  - **Test C4 (`.vhd` smoke boots):** 1 MB STE (`A4=$0327AA`, `+$100` shift under HDDRIVER) and 2 MB Mega STE (`A4=$03272E`) both passed.

---

## 6. Custom Dungeons, `DMEDIT.PRG` & Campaign Disk (Phases A–D)

- **`DMMAP.BIN` (`16,006 B` / `24,576 B` max) custom-dungeon extensions:**
  - Reads optional `FILES\DMACTIVE.CFG` (`$000BDED0`, 176 B, magic `'DMCC'`) and redirects `DUNGEON.DAT` / `DMGAME.DAT` / `DMMAP.DAT` via `HAGA+$3900` full-path override stub (`haga_path_stub` hooked at `HAGA+$1006`, plus `Dfree()` flush on write).
  - Supports `DMIMPORT.TMP` party carry-over (`map_newgame_hook` imports Champions & carried items, sets `-$3EB2=$FFFF`, `-$2BA4=0`, `$30(a3)=$FFFF`, `imp_ui_pending=1`). On the first live tick after DM's `memset(screen, 0, 32000)`, `map_tick_hook` executes the deferred full HUD redraw: `$055E(a5)` (`SetLeader(0)`), `$04A4(a5)` for `ci=1..d7-1`, `-$4CF0=$FFFF; clr.w -(sp); jsr $052E(a5); addq.l #2,sp` (spellbox), and `-$4CE2=1; jsr $054C(a5)` (weapon panel).
- **Standalone `DMEDIT.PRG` ("Dungeon Architect", `39,815 B` pure 68000):**
  - Sources: `editor/{dmedit,gfx,dun_io,save_imp,launcher,ed_tools,ed_ui}.s`, reusing `patches/dmmap_assets.inc` parchment palette/sprites/font.
  - First 512 B of TEXT holds `pexec_trampoline` (`Mshrink(0, saved_bp, 768)` → `Pexec(0, "RUNME.TOS", "", "")` → `Pterm0`), freeing ~160 KB before launching DM on 1 MB RAM.
  - Runtime 68020+ check, Falcon VIDEL ST-Low switch, `etv_critic` (`$0404.w`) suppressor returning `-1`, deferred `A:\` scan (`lnch_scan_hd` before first Launcher frame, `lnch_scan_a` after first VBL with `"SCANNING A:..."`), native 68000 `DMGAME.DAT` XOR decryptor (`save_imp.s`), pure v1.2 `.DUN` parser/compiler/validator (`dun_io.s`, 32-bit `bset` mirror/monster invariant, `cmpi.w #$FFFF` OID check for side-2/3 entities, `dio_ent_hi` high-water mark), 10-tool interactive editor + 8 smart Wire presets + 3 inline modals (`ed_tools.s`, `ed_ui.s`).
- **Verification Summary (latest `DMMAP.BIN` = `16,006 B`, `DMEDIT.PRG` = `39,815 B`, `sound=True`):**

| Suite | Scope | Result |
|---|---|---|
| `tools/dm_dungeon_lib.py` | `DRD[0:0x82A2]` (`33,442 B`) byte-exact round-trip + text codec | **PASS** |
| `tools/verify_phase_ab.py` | `A:\CRYPT.DUN` (`1,903 B`, 3 floors) boot/mirror/pad/hidden switch/isolated `CRYPT.SAV` (`14,241 B`) + `CRYPT.MAP` (`17,936 B`) + cold-boot `RESUME` + `HALK` carry-over (`n_items=4`, `860 B`) | **ALL PASS** |
| `tools/verify_phase_c1.py` | Full `HALK` carry-over HUD (`phaseA_carryover_ste.png`), `DMEDIT.PRG` edit/validate/`HD->A:` copy (`COPYTST.DUN`, `1,903 B`)/native 68000 `DMGAME.DAT` import/`Pexec("RUNME.TOS")` + Falcon 030 boot | **PASS** *(C1 STfm 9 s boot race fixed in C2 deferred `A:\` scan)* |
| `tools/verify_phase_c2.py` | Authored `MYTEST.DUN` (`766 B`, 2 floors, `DB0=1 DB2=2 DB3=2 DB4=1`) inside `DMEDIT.PRG` → `A:\MYTEST.DUN` → `VALID: OK` → live Playtest (`pos=(0,2,2)`, `RYAN` resurrected, pad `(2,6)` opens portcullis `(2,7)=0x98`, stairs `(2,9)` descends to `(1,2,9)`, `mdir` + `dm_dungeon_lib` verified) + STfm 1 MB (`16 s`), TT030 4 MB, Falcon 030 4 MB Launcher boots (6/6 PNGs visually inspected) | **ALL PASS** |
| `tools/verify_phase2.py --machines st,ste,tt,falcon` | Vanilla Original Dungeon zero-regression (`st` blitter=0, `ste` blitter=1 + HoC + glide + lit L1 Blitter 5/5 `diffs=0`, `tt` blitter=0, `falcon` blitter=1) | **4/4 PASS** |

---

## 7. Entrance Door `CAMPAIGN` / `EDITOR` Menu & Loop Controller

- **Memory Map (`$000C9000..$000C97FF`, above `load_dmmap`'s `$0B2000..$0C8FFF` clear):**
  - `$000C9000..$000C95FF` (`1,536 B`): `LOOP_BP1_SAVE` (`RUNME #1` basepage + `Mshrink(1536)` kept loop controller, `"DMLO"` signature at `bp1+$104`).
  - `$000C9600..$000C96FF` (`256 B`): `LOOP_BP2_SAVE` (`RUNME #2` basepage).
  - `$000C9700..$000C970F` (`16 B`): `LOOP_HDR` (`'DMLO'`, `exit_rc.w` [`10`=`-E`, `11`=`-C`], `cpu_020.w`, `bp1_addr.l`, `bp2_addr.l`).
  - `$000C9710` (`loop_ctrl_pterm`): restores `bp1` & `bp2`, flushes 68030 I+D caches (`movec cacr,d0; ori.w #$0808,d0; movec d0,cacr` — `$4E7A,$0002`/`$4E7B,$0002`), clears `'DMLO'`, calls `Pterm(exit_rc)`.
- **Why `Mshrink(1536)` instead of relocating into `$0C9000` at boot:** Hatari's GEMDOS HD `Pexec(5)` zeroes the entire allocated TPA up to `p_hitpa` (`$0F8000`) when loading `RUNME #2`, wiping anything placed in free RAM beforehand. Keeping `RUNME #1`'s loop controller legally inside its own `Mshrink(1536)` TPA makes it immune across all TOS versions and real hardware; `RUNME #2`'s `load_dmmap` then backs up `bp1`/`bp2` after `Pexec(5)` completes.
- **New Hooks & Artifacts (`DMMAP.BIN` = `17,256 B`, `RUNME.TOS` = `13,068 B` [+1,170 B stub], `DMEDIT.PRG` = `41,056 B`):**
  - **Hook 10 (`A5+$1EEF8`, `map_title_credit_hook`):** Draws carved stone `CAMPAIGN` (`x=226..313, y=108..130`, amber gem, `$00CB`) and `EDITOR` (`x=226..313, y=137..159`, silver gem, `$00CC`) buttons plus recessed active campaign badge (`x=226..313, y=165..178` when `CUST_CFG_ADDR == 'DMCC'`), and sets `OFF_HITBOX_PTR(a4)` (`-$3FDE(a4)`) to `door_hitbox_tbl`.
  - **Hook 11 (`A5+$1A8E4`, `map_door_click_hook`):** Handles `$CA` (`CREDITS`), `$CB` (`CAMPAIGN`, `exit_rc=11`), `$CC` (`EDITOR`, `exit_rc=10`) -> `door_exit_sup` -> `HAGA+$1806`.
  - **`HAGA+$192A` (`haga_exit_tramp`):** Redirected to `HAGA+$3900` block (`<= 64 B` limit); runs `Setscreen(a6, a6, d7)` then jumps to `$000C9710` if `LOOP_MAGIC == 'DMLO'`, else plain `Pterm0`.
  - **`DMEDIT.PRG` `-C` / `-E` modes:** `-C` sets title `"DUNGEON ARCHITECT  -  CAMPAIGNS"`, pre-selects active/first `.DUN`, labels button 7 `"[Q] BACK DOOR"`, returns `Pterm(42)`. `-E` loads active `.DUN` (prefixing `"FILES\"` for relative HD paths, `critic_on/off` for `A:\`) straight into Editor and clears `lnch_need_a_scan` on `.e_back`.
  - **`build_hd.py`:** Automatically writes `build/hd/FILES/CUSTOM/CRYPT.DUN` (`1,903 B`) on every rebuild.
- **Verification Results (latest build, `sound=True`):**
  - `tools/verify_door_menu.py`: **5/5 PASS** (`st` `$0326aa`, `ste` 6/6 full round-trip + live `CRYPT.DUN` `(0,2,2)`, `megaste` `$03272e`, `tt` `$0326aa`, `falcon` `$0326b6`; all PNGs visually inspected).
  - `tools/verify_phase2.py --machines st,ste,tt,falcon`: **4/4 PASS** (zero regressions, lit L1 Blitter 5/5 `diffs=0`).
  - `tools/verify_phase5.py`: Tests A, A3, B1, B2, and C1 (`SIGKILL` + `fsck.fat` + `mdir`) **PASS**; refreshed `build/DungeonMaster_v1.0.vhd` (`8,389,632 B`, verified via `mdir`: `DMEDIT.PRG` `41,056 B`, `RUNME.TOS` `13,068 B`, `DMMAP.BIN` `17,256 B`, `FILES/CUSTOM/CRYPT.DUN` `1,903 B`).
---

## 8. v2.0 Enhancements (Audio, CSB, Multi-Slot, WASD+R, Blitter 3D Speedup)

- **Artifacts:** `DMMAP.BIN` = **`22,552 B` / `24,576 B`** (`2,024 B` free), `DMEDIT.PRG` = `41,056 B`, `FILES/DMSFX.BIN` = `53,652 B` (21 Amiga DM v3.6 6,258 Hz PCM samples), `FILES/CSBPARTY.IMP` = `3,296 B`, `FILES/CUSTOM/CSBPRIS.DUN` = `2,622 B`, `FILES/CUSTOM/CSB.DUN` = `29,199 B`, `DM_Campaign_Disk.st` = `737,280 B`.
- **Memory Map Additions (clean zero gap, untouched `<$0B1D44..$0BDCAC>`):**
  - `$000BDFD8.w` `BLT_3D_SAVE` (`blt_3d_en`: `1` on STE/Falcon, `0` on STfm/TT/Mega STE via `$FFFF8E21.w` probe)
  - `$000BDFE0.w` `SAVE_SLOT_SAVE` (`0..3`), `$000BDFE2.w` `AUDIO_MODE_SAVE` (`0`/`1`/`2`), `$000BDFE4..$000BDFE7` DMA telemetry (`last_snd_id`, `last_gain_l`, `last_gain_r`, `dma_play_cnt`), `$000BDFEE.w` `IS_FALCON_SAVE`
  - `$000C8600..$000C86B3` `SFX_1M_HDR` (180 B), `$000C8700..$000C88FF` `BLT_MASK_BUF` (512 B 1-plane transparent blit mask), `$000C9800..$000CD450` `SFX_1M_DMA_BUF`, `$000CD500..$000CF320` `SFX_1M_CACHE`
  - `$00100000+` (2 MB+): resident `DMSFX.BIN` + `$00110000` stereo DMA buffer
- **New Hooks (all relative to live `a2 == DM_TEXT_BASE`):**
  - `OFF_HOOK_CAST` (`A5+$1C5C0`, `$027012`, 8 B): records per-champion queued runes for `R` quick-cast replay.
  - `OFF_HOOK_SVDLG_P` (`A5+$1DAEC`, `$02853e`, 6 B) & `OFF_HOOK_SVDLG_C` (`A5+$1DB2C`, `$02857e`, 12 B): SaveDialog button 3 `"SAVE SLOT N"` cycle & redraw.
  - Audio hooks: `A5+$02292` (`$00cce4`, 14 B), `A5+$022D6` (`$00cd28`, 10 B), `A5+$0231A` (`$00cd6c`, 14 B).
  - `OFF_HOOK_VCOPY` (`A5+$0DAC`, `$00b7fe`, 12 B sig `$206CD462 $226CD336 $D2FC14A0`, cont `+$34`): 17 × 8-row HOG (`$C0`) bursts (`<= 0.45 ms`/burst), guarded by `blt_busy` wrapped around Trap #1 `'MN'` `.t1_sup`.
  - `OFF_HOOK_BITBLT` (`A5+$86CC`, `$01311e`, 8 B sig `$4E56FFFA $48E70F3C`, cont `+$08`): opaque (`d0 < 0`, 4 passes/strip) + transparent (`0..15`, 12 passes/strip via `BLT_MASK_BUF`, `OP=1/7` for bit=0, `OP=13/1` for bit=1, zero `tmp_buf`, `XCOUNT >= 2`, `max_rows = 256 / XCOUNT`).
- **Phase 5A/5C 1 MB STE Profile (125 VBLs = 2.5 s, `tools/profile_blitter.py`):**
  - Baseline `BitBlt` breakdown in Corridor-idle: `74.0%` of total CPU (`11.30M / 15.28M` cyc), **100% of trans_col hits = `d0 == 10`** (`shifted_load = 3.91M` cyc).
  - CPU vs Chunked-HOG Blitter (`physbase` diff = **`0 / 32,000 B`** on both HoC and Corridor!):
    - HoC-idle `BitBlt+DMMAP`: `7,483,864 -> 5,814,908` cyc (**`-22.3%`**)
    - Corridor-idle `BitBlt+DMMAP`: `11,845,996 -> 8,755,152` cyc (**`-26.1%`**, `-3.09M` cyc / `-24,727` cyc per VBL)
- **v2.0 Verification Matrix (`sound=True`):**
  - `tools/verify_v2_features.py`: **ALL PASS** (Tests 1–4: `WASD+Q/E`, `R` quick-cast, 1 MB STE DMA, Entrance Door `SLOT` pill + SaveDialog `SLOT 2` + cold-boot `RESUME`, STfm `audio_mode=0`, 4 MB STE pan proof `LEFT 6074/911` `RIGHT 911/6074` `FRONT 4210/4210`, `CSBPRIS.DUN` & `CSB.DUN` 11 levels + 4-champ starter party + automap, `megaste` `audio=2 b3d=0`, `tt` `audio=2 b3d=0`, `falcon` `audio=2 b3d=1 crossbar $ff8930=$0001/$ff8937=$03`).
  - `tools/verify_door_menu.py`: **5/5 PASS** (`st`, `ste`, `megaste`, `tt`, `falcon`).
  - `tools/verify_phase2.py`: **6/6 PASS** (`st`, `ste` + 5/5 lit L1 Blitter `diffs=0`, `ste4`, `megaste`, `tt`, `falcon`).
  - `tools/verify_phase5.py`: **ALL PASS** — Tests A, A3, B1, B2 + Test C (`DungeonMaster_v2.0.vhd`, `8,389,632 B`, 4 MB STE TOS 1.62 under `HDDRIVER.SYS`, `SIGKILL` 2 s post-Save, `fsck.fat -n` 0 FAT/dir/cluster errors, `mdir` confirms `DMSFX.BIN` `53,652 B`, `DMMAP.BIN` `22,552 B`, `CSBPARTY.IMP` `3,296 B`, `DMGAME.DAT` `47,916 B`, `DMMAP.DAT` `17,936 B`, cold-boot `RESUME` `pos=(0,7,9) v(1,3)=True v(7,9)=True p(7,9)=2`, plus `ste1` `$0327aa` & `megaste2` `$03272e` VHD smoke boots).
  - `tools/run*.sh`: 8/8 pass `bash -n` and `HATARI=echo` dry-runs.

---

## 9. Pre-Door Title Selector & Authentic CSB Entrance Door

- **Artifacts:** `DMMAP.BIN` = **`21,596 B` / `24,576 B`** (`2,980 B` free), `DMEDIT.PRG` = **`43,070 B`**, `FILES/TITLE.PI1` = `32,034 B`, `FILES/CSBDOOR.PI1` = `32,034 B`, `RUNME.TOS` stub = `+1,430 B` (kept region `<= 1,280 B`).
- **Loop Controller (`RUNME #1`, `tools/build_hd.py`):** Boots directly into `DMEDIT.PRG -M` (Pre-Door Title Selector); handles `rc=10` (`-E`), `11` (`-C`), `12` (`-M`), `42` (relaunch `RUNME.TOS -GO`), and `0` (`Pterm0` to TOS Desktop).
- **Config Flag (`FILES\DMACTIVE.CFG`, `cfg_buf+152` -> `$000BDF68.w` `CUST_CFG_CSB`):** `1` selects authentic CSB Entrance Door (`FILES\CSBDOOR.PI1` loaded into `MAP_FB`, palette copied to `-$168(a4)`, bitmap copied to `OFF_SCREEN_PTR(a4)`).
- **New Hook — `OFF_HOOK_DOORESC` (`A5+$1F0DC`, 6 B exact `$0C6C0063 $D45E`):** Hooks DM's Door wait loop (`Vsync -> ProcessMouseClicks -> cmpi.w #$0063,-$2ba2(a4) -> beq.s`) directly, since the Door screen never calls `OFF_HOOK_KEY`. Pressing `Esc` sets `door_exit_rc = 12` and returns to `DMEDIT.PRG -M`.
- **Door Hitboxes (`door_hitbox_tbl` / `csb_door_hitbox_tbl`):**
  - DM Door: `$00C8` `ENTER`, `$00C9` `RESUME`, `$00CA` `CREDITS`, `$00CD` `SLOT 1..4` (`242..310, 168..183`), `$00CE` `MENU` (`176..211, 190..199`). Original lush emerald ivy restored.
  - CSB Door: `$00CF` `PRISON` (`242..312, 44..60`, switches `CUST_CFG_*` to `CUSTOM\CSBPRIS.*` & sets `-$2BA2=1`), `$00C9` `RESUME` (`242..312, 76..93`), `$00C8` `CHAOS` (`242..312, 108..126`), `$00CA` `CREDITS` (`226..280, 187..199`), `$00CD` `SLOT 1..4`, `$00CE` `MENU`.

---

## 10. HAGA `pp_nofade` & CSB Chest Right-Click Fix

- **HAGA grey load fade-out (`tools/haga_68030.py: patch_haga_nofade()`, enabled in `tools/build_hd.py`):** `originals/DMHAGA/HAGA` (`13,448 B`, MD5 `b34607ed9baecc5982a5a01ecaf5a3dd`) matches Midwinter 1 & 2 verbatim. Applied the 4 `pp_nofade` edits (`$0FFC -> bsr.w $1278`, `$16D8 -> bsr.w $1278`, `$1460` early `rts` when `HB+$1F8A == 0`, `$149C` stack `$70.w` restore). Preserves grey fade for HAGA's own savestate/exit-to-desktop path (`HB+$1F8A != 0`). Verified in Hatari on 1 MB STE during `CHAOS` load: `HB+$1166` = 0 hits, `HB+$1468` = 0 hits, `HB+$1278` = 4 hits.
- **CSB chest right-click crash (`patches/dmmap.s` `.tk_imp_hud`):** `-$2BA4(a4)` is **`g_mirror_candidate_plus_1`** (non-zero only while viewing a champion mirror for Resurrect/Reincarnate), NOT `n_champions` and NOT general inventory-open (`-$3EE0(a4)`). Writing `d7` (`n_champions = 4`) to `-$2BA4(a4)` caused `sub_0231d0` to enter the mirror panel (`sub_0231a4`, `GRAPHICS.DAT` entry `#$28`, `NULL` in `CSB.DUN`), crashing with Bus Error at `PC=$02C84A` -> double bus/address error halt. Replaced with `clr.w -$2BA4(a4)`, added `OFF_INV_CHAMP equ -$3EE0`, and guarded `quick_cast_last_spell` with both `OFF_INV_OPEN` and `OFF_INV_CHAMP`.
- **Verification:** `Chest DB9[13]` (8 items) & `DB9[11]` (scroll + misc) open cleanly on STE 1 MB (Blitter) and STfm 1 MB (CPU fallback); `verify_door_menu.py` 5/5 PASS; `verify_v2_features.py` ALL PASS; `verify_phase2.py --machines st,ste,tt,falcon` 4/4 PASS (STE lit L1 Blitter 5/5 `diffs=0`); `verify_phase5.py` ALL PASS (`build/DungeonMaster_v2.0.vhd` `8,389,632 B`, `SIGKILL` + `fsck.fat -n`).

## Journal and slot browser (combined pack)

The journal is position-independent code in the installation tail of DMMAP.BIN. The installer reserves the end of the sliding graphics window at `$B1400` through `$B1D3F` before the save staging area. It copies the journal there before clearing exploration and flushing caches. The STE bank ends at `$B1194` exclusive. The `$CF000` page can contain running disk service code at install time even if a later snapshot shows zeros. Keep internal calls relative and external calls and data operands absolute, explicitly forcing long addresses where vasm could shorten them. Query and result storage reuse the inactive row strip at `$B9D00` until the full map redraw. Searches check both the floor mask and tile exploration bits.

In the save routine at `$2864E` through `$28664`, the four words from A4 offsets `-$2BB2`, `-$2BB4`, `-$2BB6` and `-$2BB8` are X, Y, facing and level. These are at offsets `$0C` through `$12` in the globals block, after the champion count. The campaign reader uses the existing importer through the champion block only. Label storage is independent of the reader's I/O buffer.


Pin text occupies `$C8B40..$C8FFF`, ending immediately before the loop controller. Each of 19 records stores a big-endian word (zero for unused, otherwise one plus the packed floor, row and column), a 16-byte name and a 46-byte note including terminators. Saves containing text have NT in the reserved word at offset 6 and append the records after the original 17,936 bytes. Loading requires the matching game tick. Untitled maps without notes keep their previous file size. No native save data is added.

---

## 11. VBL Mouse `BitBlt` Re-entrancy Fix (`OFF_HOOK_VBL_EXIT`)

- **Symptom:** Horizontal 1-scanline rainbow/orange streaks across the 3D viewport (e.g. `HALL OF CHAMPIONS`, corrupted `'S'`, and stray `16×6` grey rectangle in the left corridor) when moving the mouse on `run_ste.sh` (STE 1 MB). Reproduced live at `L0 (8, 4) S` with `xdotool mousemove_relative` + stepping (**6 / 20 glitched frames** before fix).
- **Root cause:** DM's VBL (`$00B882`) calls `sub_00d362` (mouse cursor preshift/redraw) in Supervisor mode at IPL 4 whenever the mouse moves, invoking `BitBlt` (`$01311E` -> `map_bitblt_hook`) 4 times (`$00D482`, `$00D5E8`, `$00D61E`, `$00D688`). Because `map_bitblt_hook` used static `bb_*` globals, shared `BLT_MASK_BUF` (`$000C8700`), and `trap #1 #$4D4E` (`SR=$2300`, IPL 3), VBL re-entered and clobbered any interrupted main-thread 3D viewport blit.
- **Fix (`patches/dmmap.s`):**
  - Added `OFF_HOOK_VBL_EXIT equ $0E56` (`$00B8A8` on STE, 8 B exact `$526CD436 $302CD436`), byte-verified in `install_hooks`, wrapping all VBL exits (`in_vbl = 1` at `map_vbl_hook`, `in_vbl = 0` at `map_vbl_exit_hook`).
  - Added `bb_active` and guarded `map_bitblt_hook` entry with `in_vbl`, `blt_busy`, and `bb_active` (routing VBL/re-entrant `BitBlt` calls straight to DM's stack-only re-entrant CPU path `.bb_fb_raw`).
  - `DMMAP.BIN` = **`28,772 B`** (max `35,328 B`).
- **Verification:** `0 / 40` glitched frames on STE 1 MB (`1,153` `BitBlt` hits) and Falcon 4 MB (`1,172` `BitBlt` hits) during continuous relative mouse wiggle + stepping; `verify_v2_features.py` ALL PASS; `verify_phase2.py` PASS on `st`, `tt`, `falcon` (`ste` hit pre-existing `b431476e` stale `ftr_ptr <= $0C4000` assertion).
