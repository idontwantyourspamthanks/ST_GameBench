# Sensible Soccer v1.1 (`SOCCERE`) Reverse-Engineering Notes

Source binary: `work/sensi/disk1/SOCCERE` (`171,788` bytes, loaded at `$080000..$0A9F0B`).
Disk format: Custom `Sensi disk` filesystem with linked 426-byte (`$01aa`) sectors (`$01a8` payload + 2-byte big-endian `(next_trk << 8) | next_sec` link), 12 sectors per `$1400`-byte track + 8-byte `\x00SOS\xdbm\xdb\xdb` track-end pad.

---

## 1. RAM Map & Interrupts (2 MB+ Coexistence)

`SOCCERE` runs **strictly below `$100000`**, leaving `$100000..$173FFF` free for `PMEXT.BIN` (`$16C000..$173FFF`) and PM's low-RAM snapshot during matches:

- **Entry point:** `$080024` (`jmp $080024` at `$080000`), sets `$80.w = $08002E` -> `trap #0` (Supervisor).
- **Stacks:** `SSP = $01ED5E`, `USP = $01EDC2` (note: `$01EDC2` is also overwritten during match init by the Home team copy!).
- **Cleared BSS/work RAM:** `$004000..$056E3E` filled with `$5555` at boot.
- **RAM Cache for Disk 2 Assets (`$080C1A` / `$080C32`):**
  - `$0801C4.l = $0D286C` (cache base)
  - `$0801C8.l = $02D794` (cache size -> ends at **`$100000`** exact!)
  - `$0801AE.l`: 40-byte directory entries for cached Disk 2 files.
  - `$08F172`: preloads all match files into `$0D286C..$0FFFFF`.
- **Hardware & Vectors:**
  - `$70.w`: VBL = `$0840AC`
  - `$118.w`: IKBD = `$084AEC` (initialized by `$0849FA`)
  - `$120.w`: Timer B HBL = `$08859C` (initialized by `$0884BA`)
  - `$80.w`: `trap #0`
  - Uses Atari STE Blitter (`$FFFF8A00`), STE DMA audio (`$FFFF8901`), Shifter (`$FFFF8201/$820D/$8240/$8260/$8264`), YM2149 (`$FFFF8800`), MFP (`$FFFFFA07..$FFFFFA1D`).

---

## 2. Disk 2 File Loader & Asset Preload

- **File/sector dispatcher:** `$081A94` (jump table at `$08256A`, `d0 = $00..$28`).
- **IFF ILBM (`FORM`) loader:** `$081026` (uses `$080F34` / `$080E64` / `$080DFA` RAM cache lookup).
- **Protection/disk-serial check:** `$080B64` + `$0801CC` -> `$080202` sets `$4178.l = #$59120482`.
- **Match assets preloaded by `$08F172`:**
  - `GRAFSMK2.CJC`, `BENCH11.CJC`, `BITS11.CJC` (IFF ILBM)
  - `TEAM1MK2.CJC`, `TEAM2MK2.CJC`, `TEAM3MK2.CJC`, `TEAMG2.CJC` (IFF ILBM)
  - `STSOCPIC`, `STPITCHR` (IFF ILBM)
  - `PITCH1.MAP`, `PITCH2.MAP`, `MARBLE`, `TEXT0`
  - Sound effects (IFF 8SVX): `GOAL4.ST`, `KICK.ST`, `BOUNCE.ST`, `SHORTWH.ST`, `LONGWH.ST`, `MISS3C1.ST`.
- **Bridge strategy:** In `sensi_bridge.s`, patch `$081A94` / `$080DFA` (or pre-populate `$0D286C..$0FFFFF` RAM cache from GEMDOS `FILES\`) and stub `$080B64` / `$0801CC` (setting `$4178.l = #$59120482`) so zero FDC access occurs.

---

## 3. Match Entry, Options & Clean Exit

- **Match Entry Subroutine:** `$08E5BA` (sets `a5 = $A0AB2`, `a6 = $A0C24`, calls `bsr.w $08E634`, returns via `rts` at `$08E600`).
- **Clean Exit:** Inside `$08E634`, at Full Time (`$08E8BE`), `tst.w $A0DF8.l; bpl.b $08E918` returns cleanly via `rts` at `$08E918` -> `$08E600`.
- **Pre-Match Globals:**
  - `$A0DEC.w`: Home control (`0` = Human, `$FFFF` = CPU)
  - `$A0DEE.w`: Away control (`0` = Human, `$FFFF` = CPU)
  - `$A0DE8.w`: Home joystick port (`0` or `1`)
  - `$A0DEA.w`: Away joystick port (`0` or `1`)
  - `$A0DFC.w`: Coach mode (`!= 0` when both `$A0DEC`/`$A0DEE` are `0`? Checked at `$08FB98`)
  - `$A0DF0.w`: Pitch type (`-1` = random, `0..` = specific pitch -> `$8EE68.w`)
  - `$A0DF2.w`: Match length (`0=3m`, `1=5m`, `2=7m`, `3=10m` -> `$8B7B4` table `[30, 18, 12, 9]` into `$8B7B2.w`)
  - `$A0DF4.w`: Extra Time enabled (`!= 0` -> `$09218A` plays 105/120 mins if tied)
  - `$A0DF6.w`: Penalties enabled (`!= 0` -> `$08FA40` plays penalty shootout if tied)
  - `$A0DF8.w`: Menu/Single-match mode (`0` = single match, exits cleanly at Full Time)
  - `$A0DF9.b`: Two-leg away-goals flags (clear to `0` for PM single matches)
  - `$A0DFA.w`: Demo mode (`0` = normal match)
  - `$A0D96` / `$A0DBE`: 40-byte Home/Away banner strings (`$08BEE6` / `$08DAB8`).

---

## 4. In-Memory Team Structs (`$0A0AB2` Home, `$0A0C24` Away — `$172` = 370 bytes each)

Copied to `$1EDC2` / `$1EF34` during match init (`$08A164`) and pointed to by `$8EE58.l` (Home) and `$8EE5C.l` (Away):

- `+$02.w`: Kit pattern/style index (used via `$8DE70` table at `$08DAF6`)
- `+$04.w`: Kit primary colour
- `+$06.w`: Kit secondary colour
- `+$08.w`: Shorts colour
- `+$0A.w`: Socks colour
- `+$0C.l`: Pointer to raw team header (`+$14(a1)` bits `5..3` = team skill `0..7` at `$08A294`)
- `+$10.b` (`$A0AC2` / `$A0C34`): Team name (null-terminated ASCII)
- `+$22..+$31` (16 bytes): Squad slot -> player index (`0..15`) mapping (11 starters + 5 bench, read at `$08C5FC`)
- `+$32..+$171` (16 × 20 bytes = 320 bytes; `+$32` + `idx * 20` via `$A0A92` table):
  - `+$00` (`+$32`): Star/skill flag (`tst.b $32(a0)` at `$092C86`)
  - `+$01` (`+$33`): Role (`0..3` = G/D/M/F, checked at `$0907D8`)
  - `+$02` (`+$34`): Skin/hair byte (`$08ACEA`)
  - `+$03` (`+$35`): Star/ability byte (`tst.b $35(a4)` at `$092C96`)
  - `+$04` (`+$36`): Card status (`0`=clean, `1`=yellow, `2`=red, updated at `$0907E8`)
  - `+$05..+$13` (`+$37..+$45`): 15-byte player name (e.g. `"A.SMITH\0"`).

---

## 5. Post-Match Results, Scorers, Cards & Injuries

- **Final Score:** `$8EE48.w` (Home goals), `$8EE4A.w` (Away goals); `$8EE44.w` / `$8EE46.w` (penalty/leg scores).
- **Match Clock:** `$8B7AE.l` (4-byte digits: `$00000405` = 45m, `$00000900` = 90m, `$00010005` = 105m, `$00010200` = 120m).
- **Goal Scorers (`$1E626` Home, `$1E836` Away — 8 entries × `$42` bytes each, `$08C59C`):**
  - `+$00.w`: Player squad index (`0..15`, `+100` if own goal)
  - `+$02.w`: Goal count for player
  - `+$04.w`: Event count (up to 10)
  - `+$06 + i*6`: `.w type` (`0`=normal, `1`=penalty, `2`=own goal), `.l` ASCII-encoded minute (`$8B7AE + '0'`).
- **Yellow / Red Cards (`$0907CC..$090850`):**
  - On-pitch player struct `+$60.w`: `0` = clean, `1` = yellow card, `2` = red card / sent off (max 5 sent off per team).
  - Also mirrored into team struct player `+$36` (`+$04` of 20-byte player record).
- **Injuries:** Sensible Soccer v1.1 does not track persistent match injuries natively (map cards from `+$60.w`/`+$36`, injuries = 0).

---

## 6. Deep Hooks: Per-Player PM Attributes & Play-in-Position

- **Active Match Team Runtime Structs:** `$8F6E2` (Home, `$7A` bytes) and `$8F75C` (Away, `$7A` bytes), initialized at `$08FBBA`:
  - `+$04.w`: Human/CPU flag (`0` = CPU)
  - `+$06.l`: `$172`-byte team struct ptr
  - `+$0A.w`: Team ID (`1` = Home, `2` = Away)
  - `+$0C.l`: 11-player ptr array (`$9DB74` Home / `$9DBA0` Away)
  - `+$10.l`: Formation table ptr
  - `+$18.w`: Joystick port
  - `+$1C.l`: Nearest-player candidate ptr
  - `+$20.l`: **Actively human-controlled player ptr** (`$08FE72`)
- **22 On-Pitch Player Structs (`$09C46C..$09CCD7`, stride `$62` = 98 bytes):**
  - Home 0..10: `$09C46C + i*$62` (`$9DB74`); Away 0..10: `$09C8A2 + i*$62` (`$9DBA0`).
  - `+$02.w`: Shirt/slot number (`1` = GK)
  - `+$04.w`: Sprite/appearance offset
  - `+$14.l`: AI/ability table ptr (`$08E308` if star)
  - `+$18.w` / `+$1C.w`: X / Y position (`$9C282` = ball struct)
  - `+$26.w`: **Movement speed** (set from `$8E3C8`/`$8E3CA`/`$8E466` at `$092CE6`, `$09369E`, `$09412C`, `$09379A`)
  - `+$35.b`: **Star player flag** (checked at 12 physics sites: `$092F50`, `$093130`, `$0932C4`, `$09378A`, `$0937C0`, `$09384E`, `$093938`, `$093A78`, `$09428C`, `$094DDE`, `$094F7A`, `$094FAC`)
  - `+$60.w`: Booking count (`0` = clean, `1` = yellow, `2` = red/sent off).
- **Per-Player PM Attribute Hook:** Since `a1`/`a6` is a pointer in `$09C46C..$09CCD7`, `(ptr - $09C46C) / $62` gives exact player index `0..21`, allowing direct speed scaling at the 4 `$26(a1)` write sites (`$092CE6`, `$09369E`, `$09412C`, `$09379A`) from a 22-entry PM Pace+Fitness table!
- **Play-in-Position Lock Hook:** `$08FCCC` (`$08FD8A`: `move.l a3, $1C(a6)`) and `$08FD9A` (`$08FE72`: `move.l a3, $20(a6)`) control human player selection. Patching `$08FCCC` / `$08FD9A` to force `a3 = locked_player_ptr` when Play-in-Position is active locks human control to the player-manager's exact on-pitch slot.
