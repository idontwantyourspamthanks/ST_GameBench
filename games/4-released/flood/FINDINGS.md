# Flood stability handoff

## 2026-12-19 · Falcon TOS 4.02 floppy stall fixed (YM Port A / FDC motor-off race)

Updated `FLO.PRG` SHA-256: `710ad51df04f5065e7950f3fb98cbc652e4e09f1ec3f81a3da966692bc168f26` (verified byte-identical inside `Flood_hd_v1.2.3.zip`, `Flood_floppy_v1.2.3.zip`, and `Flood_vhd_v1.2.3.zip`).

- **Root cause**: Original `FLO.FIC`'s VBL handler at `TEXT+$00f2..+$0126` ran a blind 50-VBL countdown and executed `ori.b #$6, $8802.w` (RMW on write-only `$8802`, reading `$FF` and writing `$FF`!) without checking `_flock` (`$43e.w`) or Flood's `disk_busy` (`$0b12a`). On Falcon TOS 4.02 floppy (`--fastfdc no`), it expired at `VBL=2159` mid-`Fread("TITLE.SCR")`, deselecting drive A (`io_porta_old=0x5 -> 0x7`, `drive 0->-1`). TOS's seek to track 0 stepped FDC `TR` to `0` while deselected, stranding the head on track `$10`; the next `Fopen("b_flood.ech")` failed seek-verify (`ID_TR=0x10 != TR=0x0`), returned `-1`, and `Fread(-1, 103339)` blocked forever in `Bconin(2)` at `$e0254a`.
- **Fix ([flood_patch.s](patches/flood_patch.s), [build_flood.py](tools/build_flood.py))**: Disabled `TEXT+$00f2..+$0126` (`bra.b $0126` + 25x `nop`, clearing relocs in that span) and added a TOS-safe floppy deselect helper inside `patch_vbl_audio` (header slot `+240`: `ptr_disk_busy = $0b12a`). It checks `_flock` and `ptr_disk_busy`, reads YM Port A from `$ffff8800.w`, skips the FDC if both drives are already deselected, checks FDC word status Motor On bit, and sets only bits 1–2 (`ori.b #$06`) while preserving all other Port A bits.
- **Harness fix ([check_flood_media.py](tools/check_flood_media.py))**: Made the `frontbuf`/`backbuf` parity check read all 8 bytes atomically so it never tears across a live swap.

### Verification (`710ad51df04f5065e7950f3fb98cbc652e4e09f1ec3f81a3da966692bc168f26`)
- **Falcon 030 14 MB TOS 4.02 RGB `cache=ON` floppy** (`Flood_v1.2.3.st`, `--fastfdc no`, `--trace fdc`): **PASS** — crossbar `$ff8930 = $0001`, both High-Score restart parities (`$de0b00`/`$22800`, palette + loading screen exact), joystick + IKBD resync OK, levels 1–2 OK, **0** `verify track failed` errors, 15 clean `0x5 -> 0x7` drive deselects.
- **STE 4 MB TOS 1.62 VHD** (`check_flood_media.py --restart`): **PASS** (both parities `$3f8000`/`$2d900`, levels 1–3, neutral joystick after release during load).
- **STE 1 MB TOS 1.62 strict floppy** (`check_flood_media.py --restart`): **PASS** (both parities `$f8000`/`$1d600`, levels 1–3, `PSGCHECK PASS`: 0 violations, 0 warnings, 1,866 FDC commands).
- **Mega STE 4 MB TOS 2.06 16 MHz VHD**: **PASS** (both parities `$3f8000`/`$33c00`, level 1 HUD OK).
- **TT030 4 MB TOS 3.06 `cache=ON` VHD**: **PASS** (both parities `$3da700`/`$35600`, level 1 HUD OK).
- **Prior runs note**: TT030 + 16 MB TT-RAM and Falcon RGB/VGA overlay passed on `1f47a42b...`; MiSTer and Steem SSE passed on `cd8dc17d...`. No physical hardware is connected.

## 2026-12-19 · Non-hwscroll High-Score restart fix (TT030 / Falcon 030 / plain ST)

Updated `FLO.PRG` SHA-256: `1f47a42b2aff6f31c6796f7f53323dd1f3c6da8e91b66f974cacd5b6d7b36c02` (verified byte-identical inside `Flood_hd_v1.2.3.zip`, `Flood_floppy_v1.2.3.zip`, and `Flood_vhd_v1.2.3.zip`).

- **Bug caught by TT030 & Falcon 030 parity testing**: On `has_hwscroll == 0` targets (TT030, Falcon 030, plain ST, low-RAM STE), `.alloc_std` never allocated the optional 32,000 B `loading_screen`, so returning from High Scores jumped straight to `.first_title` → `.menu` and leaked the greyscale High-Score palette onto the Title Screen.
- **Fix ([flood_patch.s](patches/flood_patch.s))**: Shared `alloc_loading_snapshot` across both `has_hwscroll` and `.alloc_std` (explicitly clearing `loading_valid`, `seen_title`, and `loading_screen` at init), restored both `loading_screen` and title palette 3 via `orig_flip` when `has_hwscroll == 0`, and restored palette 3 directly on subsequent title entries if the snapshot allocation fails.
- **Note on Falcon VHD**: Real Falcon 030 has no ACSI port (only IDE/SCSI), so Hatari's `--acsi` image is rightly invisible on TOS 4.02 Desktop.
- **Open gap — Falcon TOS 4.02 floppy**: `Flood_v1.2.3.st` under TOS 4.02 (`--fastfdc no`) stalled in TOS (`$e02542`, stack `$e00d84`, `am_dma=0xff`, `seen_title=0`). HD/GEMDOS works 100%.

### Parity verification (`1f47a42b2aff6f31c6796f7f53323dd1f3c6da8e91b66f974cacd5b6d7b36c02`)
- **STE 4 MB VHD** (`check_flood_media.py --restart`): PASS (both parities, levels 1–3, neutral joystick after release during load).
- **STE 1 MB strict floppy** (`check_flood_media.py --restart`): PASS (both parities, levels 1–3, `PSGCHECK PASS`: 0 violations, 0 warnings, 1,871 FDC commands).
- **Mega STE 4 MB TOS 2.06 16 MHz `cache=ON` VHD**: PASS (both parities `$3f8000`/`$33b00`, `25.5` logic updates/s, IKBD resync OK, levels 1–3).
- **TT030 4 MB TOS 3.06 `cache=ON` VHD**: PASS (both parities `$35600`/`$3da700`, palette+screen exact, `25.5` logic updates/s, IKBD resync OK, levels 1–2).
- **TT030 4 MB + 16 MB TT-RAM TOS 3.06 `--addr24 no` `cache=ON` VHD**: PASS (both parities `$39d00`/`$3da700`, palette+screen exact, `25.4` logic updates/s, IKBD resync OK, levels 1–2).
- **Falcon 030 14 MB TOS 4.02 RGB `cache=ON` overlay**: PASS (crossbar `$ff8930 = $0001`, both parities `$31b00`/`$df8200`, palette+screen exact, `25.1` logic updates/s, IKBD resync OK, levels 1–2).
- **Falcon 030 14 MB TOS 4.02 VGA `cache=ON` overlay**: PASS (crossbar `$ff8930 = $0001`, both parities `$31b00`/`$df8200`, palette+screen exact, `25.0` logic updates/s, IKBD resync OK, levels 1–2).
- **Prior MiSTer & Steem SSE note**: MiSTer (`AtariST_20260603.rbf`) and Steem SSE 4.2.1 passed on `cd8dc17d...` before this change; the new diff only touches `.alloc_std`, `patch_init` clears, and the `has_hwscroll == 0` branch of `patch_title_hook`.

## 2026-12-19 · Root cause confirmed & resolved (v1.2.3 final)

The initial `99c553d64ec6bbbd52cb0e8124cbb4a240ba349b6127a724fb76d2d486fc7e07` candidate was rejected and replaced by `cd8dc17de2329e5e5f16e0284e466cda8b6eb3690406662e9988097961aff417` (verified byte-identical in `Flood_hd_v1.2.3.zip`, `Flood_floppy_v1.2.3.zip`, and `Flood_vhd_v1.2.3.zip`).

### Confirmed root cause
- At `TEXT+$0098`, original `FLO.FIC` initialized `frontbuf` (`$143e0`) via `move.l $8200.w, d0; move.l d0, $c5c2.l; lsl.w #8, d0; move.l d0, $143e0.l`. On real STE and MiSTer, the unused top byte `$ffff8200.b` reads `$FF` (Hatari returns `$00`), leaving `frontbuf = $FF3F8000` instead of `$003F8000`.
- When `frontbuf` rotated into `backbuf` (`$143e4`) and `HSS.SCR` loaded at `TEXT+$0676`, HDDRIVER rejected the non-ST-RAM pointer `$FF3F8000`, leaving `$3F8000` zeroed.
- `bf_unpack` (`TEXT+$25e0`) decoded `00 00 00` as 1-byte literals (3 bytes/output). Because `D2 = $458F` (17,807) is not divisible by 3, `cmp.w d3, d2; bne.b $2600` skipped past `D2` (`D3 = $488D`) and read past 4 MiB (`$400000`), triggering a 68000 Bus Error (Vector 2) at `TEXT+$2602`.

### Fixes applied
- [build_flood.py](tools/build_flood.py): Replaced `TEXT+$0092..+$00a4` with `move.l $8200.w, d0; move.l d0, ($c5c2+patch_size).l; lsl.w #8, d0; andi.l #$00ffffff, d0` (updating the TOS relocation from `+$009e` to `+$0098`) so `frontbuf` is always 24-bit clean.
- [build_flood.py](tools/build_flood.py): Changed `bf_unpack` loop termination at `TEXT+$2634` from `bne.b $2600` (`66 ca`) to `bhi.b $2600` (`62 ca`) so `d3 >= d2` always terminates safely.
- [flood_patch.s](patches/flood_patch.s): Set `ikbd_need_resync` after `orig_load_level` returns (`jsr` instead of `jmp`), on entering `patch_title_hook`, and on leaving `patch_game_hook` so missed joystick releases during disk I/O or mode transitions are always cleared. Audited all Blitter HOG (`$c0`) passes; all remain `<= 0.48 ms`.
- [check_flood_media.py](tools/check_flood_media.py): Added `< 0x01000000` assertions for `frontbuf`/`backbuf` and `--restart` testing High-Score restart across both `backbuf` parities (`$3f8000` and BSS buffer).

### Re-verification (2026-12-19, `FLO.PRG` SHA-256 `cd8dc17de2329e5e5f16e0284e466cda8b6eb3690406662e9988097961aff417`)
- **Hatari 1 MB STE TOS 1.62**: `check_flood.py --kb 1024 --sweep --dirty --vbls 1000` — PASS (all 3 rings prefilled `$A5`, IKBD resync OK, Shifts `0`–`15` OK, `24.40` logic updates/s, levels 1–5 OK).
- **Hatari 4 MB STE TOS 1.62**: `check_flood.py --kb 4096 --levels 42 --restart --dirty --vbls 0` — PASS (high-score restart OK, levels 1–42 OK across 41 forced transitions); `--vbls 1000 --levels 3` measured `24.35` logic updates/s.
- **Packaged VHD (4 MB STE TOS 1.62 ACSI cold boot)**: `check_flood_media.py --restart dist/Flood_vhd_v1.2.3.zip` — PASS (24-bit pointers `$2d900`/`$3f8000`, high-score restart passed on both parities, levels 1–3 live with neutral joystick after release during load).
- **Packaged strict floppy (1 MB STE TOS 1.62)**: `check_floppy.py` PASS; `check_flood_media.py --restart dist/Flood_floppy_v1.2.3.zip` — PASS (both parities `$1d500`/`$f8000`, levels 1–3 live, `PSGCHECK PASS`: 0 violations, 0 warnings, 1,871 FDC commands).
- **MegaSTE 4 MB TOS 2.06 16 MHz & Falcon 030 14 MB TOS 4.02**: smoke boot to live level 1 PASS (Falcon crossbar `$ff8930 = $0001`).
- **Steem SSE 4.2.1 Linux64 R2** (1 MB STE, 8 MHz, TOS 1.62, `Flood_v1.2.3.st`): PASS — 1,600 samples over 20.3 s (`black=0`, `label_diff=0`, `both_chg=36`, `l_only=0`, `r_only=0`), High Scores loaded cleanly, returned title diff `0` bytes, restart loading diff `0` bytes, second session live.
- **MiSTer `AtariST_20260603.rbf`** (STE 4 MB, 8 MHz, TOS 1.62, PAL, `Flood_v1.2.3.vhd` cold boot): PASS across Run 1 (active movement/jump/fire/scroll) and Run 2 (idle). Zero bombs on High Scores in both runs (held 45+ s); `score_label_diff=0` across all 8 gameplay/scroll captures; pixel-exact equality on `m0-boot == m1-title2 == m2-title2` (0 diff), `m1-load2 == m2-load2` (0 diff), and `m1-w25 == m2-w30` (0 diff). Captures saved locally under `work/dumps/mister/verify-20261219/`. MiSTer restored to `MENU` with `ATARIST0.CFG` byte-identical.
- **Gap**: No physical STE is connected.

## 2026-12-19 · Initial candidate rejected (historical)

Working tree at games/4-released/flood. Keep originals/ untouched. See README.md for build commands and prior tests. The first private 1.2.3 candidate has FLO.PRG SHA256 99c553d64ec6bbbd52cb0e8124cbb4a240ba349b6127a724fb76d2d486fc7e07. **Do not ship that binary.**

- Removed Timer B raster split that saved only half of D0/D1. The HUD is now composed in each completed scroll buffer. Fixed skipped map edges on two-tile scrolls. Saved the loading picture and palette, restored them on VBL, and restored the selector after high scores. Added IKBD initial sample and overrun recovery.
- Hatari TOS 1.62 8 MHz STE passed 41 forced transitions, scroll sweep, dirty memory and packaged VHD/floppy checks. 24.30–24.50 logic updates/s in level 1. Steem SSE 4.2.1 R2 floppy passed restart. These tests missed the MiSTer fault. Even forcing high scores from the VHD in Hatari passed.
- MiSTer AtariST_20260603, STE 4 MB TOS 1.62, cold boot packaged VHD. Press fire and let all lives expire. Reproduced twice, once with movement and once idle. 11 then 3 bombs over the loading image before high scores. Captures in local ignored work/dumps/mister/ include *-crash.png and *-after4.png. Earlier 79 gameplay captures showed a stable score label and simultaneous background shifts. Sampling cannot exclude single-frame faults.

## Diagnostic evidence

- The [raw d4 capture](work/dumps/mister/20261219_102050-d4.png) records 20 big-endian words per band at x=28, y=20+8*n. The first two longs are the init pointer and a saved stack pointer. D0–D7 and A0–A6 follow at byte 8, then the exception frame at byte 68. The init pointer $233e8 minus $85d2 gives TEXT=$1ae16.
- Corrected from the saved MOVEM order. D2=$458f, A0=$ff400001, A1=$ff3fb773, A2=$ff3f982f, A3=$ff3f8000, A4=$ff3fb773. The handler shared vectors 2, 3, 4 and 11 without recording which fired. Interpreting the bytes as a 68000 bus/address frame gives SSW=$1015, access=$ff400000, IR=$1018 (MOVE.B (A0)+,D0), SR=$2309 and stacked PC=$1d418 (TEXT+$2602). The STE uses the low 24 bits. This fits a decoder read at the first byte beyond 4 MiB. The earlier stack-overwrite theory was too narrow.
- TEXT+$676 selects the back buffer as HSS.SCR destination, which can be the TOS display at $3f8000. The loader at +$983a uses +$98c0[index] as staging size. +$988c sets the end to destination + size + 2 and copies the packed stream backwards at +$98a0. Entry 8 is $a500. The HSS stream is 17815 - 8 = $458f bytes. It therefore occupies $3fdf73..$402501, crossing $400000. A0 is consistent with the source pointer after postincrement. A1 and A4 point inside the screen. TITLE.SCR entry 9 has the same unsafe pattern with $ce40. Both expand to exactly 32000 bytes. Simply using 32000 still writes two bytes too far.
- Planned fix is to stage both packed streams outside the screen in unused level workspace. Check HSF16.DAT font lifetime and verify both back-buffer choices. Rerun hardware restart before sign-off. No physical STE connected.

## Reproduce the private MiSTer diagnostic

Run from this game directory. The [diagnostic builder](tools/build_mister_diag.py) uses the current Flood source and normal local build inputs. It writes to a fresh directory under `work/dumps/mister/`, including assembler intermediates. The historical handler installs during gameplay, draws stack data on the STE screen and hangs deliberately. Use only on isolated test copies. **Never ship this build.**

```sh
python3 tools/build_mister_diag.py
python3 ../../../.omp/skills/st-mister-test/scripts/decode.py flood \
  work/dumps/mister/20261219_102050-d4.png --xy 28 20 --vector 2
(cd work/dumps/mister/20261219-diagnostic && sha256sum -c SHA256SUMS)
```

The vector argument tests the bus-error hypothesis. For physical reproduction follow the last-life route above and capture raw output with Shift+Win+Print Screen. Adjust the active image origin for different borders.

The [local archive](work/dumps/mister/20261219-diagnostic/) preserves the original one-off generator, generated assembly, patch and builder sources, listing, assembled patch, diagnostic program, audio files, Hatari restart experiment and decoded record. The original generator contains a temporary path. Use the builder above for new runs. The archive and adjacent screenshots are Git-ignored. The manifest covers both. The 2026-12-19 rebuild matched the archived assembly, program and audio byte for byte. Diagnostic FLO.PRG SHA256 is `64bd1beea44d927b3612b46411c410ca76ba6a3f314335d41f54a00a022bb810`.
