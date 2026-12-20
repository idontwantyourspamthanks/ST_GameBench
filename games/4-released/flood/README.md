# Flood v1.2.4 (verified on Hatari; v1.2.3 on Steem SSE & MiSTer)

Bullfrog Productions / Electronic Arts (1990). The target for this revision is a PAL STE with 1 MB or more. No physical STE is connected for hardware sign-off.

## Changes in v1.2.4

- Adds native **Jaguar Joypad Port A** (`$ffff9200`/`$ffff9202`) support strictly gated on `_MCH == $00010000` (STE) or `$00030000` (Falcon) plus a bus-error probe (`has_jagpad = 0` on STFM, Mega STE, and TT030). Title credit bumped to `enhanced by dad_prg v1.2.4`.
- **v1.2.4 release artifacts** (`FLO.PRG` `78,370 B`, SHA-256 `809b11235edd14ea084e0b03b2295e9cda09e278d3cc8e9bb7c11589f3043f03`):
  - `dist/Flood_hd_v1.2.4.zip` (`496,870 B`)
  - `dist/Flood_floppy_v1.2.4.zip` (`980,236 B`) — `check_floppy.py` **PASS**, `check_flood_media.py --restart` **PASS** (1 MB STE dual-parity HSS `$f8000`/`$1d700`, levels 1–3, neutral joystick, `PSGCHECK PASS` 0 violations / 0 warnings / 1,869 FDC commands)
  - `dist/Flood_vhd_v1.2.4.zip` (`514,720 B`) — `check_flood_media.py --restart` **PASS** (4 MB STE dual-parity HSS `$3f8000`/`$2da00`, levels 1–3, neutral joystick)
- **Hatari Jagpad & gating checks**: STE (`--joy1 none --joy2 keys`) reports `has_jagpad=$ff`, Fire `$80` starts Level 1, Right `$08` moves Quiffy (`px 96→136`); STFM and Mega STE report `has_jagpad=$00` with zero unexpected exceptions.

## Changes since v1.2.2

- The STE displays one 200-line frame. Each scrolling buffer saves the eight lines beneath its HUD, draws the HUD with the inverse of the hardware scroll, and restores the strip before the next dirty sprite pass. Flood no longer installs a Timer B interrupt. The previous handler saved only the low words of D0 and D1 and could corrupt interrupted 32-bit calculations.
- Two-tile scrolls update the map cache one edge at a time. A new tileset also invalidates the software background cache.
- The STE saves the title with the native loading box. Between levels it copies the snapshot into the linear front buffer and publishes the matching palette and screen registers at VBL. It skips the leftover flip from the old level. After high scores it restores the same snapshot behind the selector before redrawing the menu, so a restart cannot replace the snapshot with the score table. When the optional 32 KB allocation fails, it copies the last playfield instead.
- Masks unused top byte `$ffff8200.b` when initializing `frontbuf` (`andi.l #$00ffffff, d0`), fixing `$FF3F8000` on real STE / MiSTer where HDDRIVER rejected `HSS.SCR` reads into non-ST-RAM addresses, and hardens `bf_unpack` termination (`bhi.b`).
- Requests IKBD joystick resync after level loads, entering the title screen, and leaving gameplay so missed releases during disk I/O or mode transitions never stick.

## Build and check

Run from the repository root with the original files listed below, vasm, Hatari, Xvfb, xdotool and TOS 1.62 installed.

```sh
cd games/4-released/flood
python3 tools/build_flood.py
python3 tools/check_flood.py --kb 1024 --sweep --dirty --vbls 1000
python3 tools/check_flood.py --kb 4096 --levels 42 --restart --dirty --vbls 0
python3 tools/check_flood.py --kb 4096 --vbls 1000 --levels 3
python3 tools/package_flood.py
python3 tools/check_flood_media.py --restart dist/Flood_vhd_v1.2.3.zip
python3 tools/check_flood_media.py --restart dist/Flood_floppy_v1.2.3.zip
```

The floppy test uses the strict Hatari build described in [the PSG harness notes](../../../tools/hatari-strict/README.md). Both media checks run on temporary copies with normal disk timing.

The harness presses and releases joystick directions and fire. It forces the level-complete counter to exercise the original loader. It compares the 32,000 bytes of loading screen data and 16 palette entries against the first load. The sweep forces each fine X offset in emulator RAM and checks the HUD at publication and all 273 dry tiles in both ring halves. Use the listing and PRG from the same build. The timing run counts game updates via the toggle at TEXT + $C0FE, independent of interpolated displays.

## Verification results

The HD, ST and VHD copies of `FLO.PRG` all have SHA-256 `710ad51df04f5065e7950f3fb98cbc652e4e09f1ec3f81a3da966692bc168f26`.

### Hatari 2.6.1 and strict Hatari

PAL 8 MHz STE, TOS 1.62, sound enabled.

- **4 MB (`--levels 42 --restart --dirty`)**: Prefilled all three rings with `$A5`, passed high-score restart, and reached level 42 across 41 forced transitions. All loading pictures and palettes matched across both buffer addresses.
- **1 MB (`--sweep --dirty --vbls 1000`)**: Passed ring prefill, IKBD resync, all 16 fine X scroll offsets (`Shift 0`–`15`), and levels 1–5.
- **Logic update rate (level 1, Right held, 1,000 VBLs)**: `24.40` updates/s at 1 MB and `24.35` updates/s at 4 MB (25 Hz cap).
- **Packaged VHD (`check_flood_media.py --restart`)**: 4 MB standalone ACSI cold boot passed with clean 24-bit pointers (`$2d900`/`$3f8000`), high-score restart on **both** `backbuf` parities, and live levels 1–3 with neutral joystick after releasing Right/Left during load.
- **Packaged strict floppy (`check_flood_media.py --restart`)**: 1 MB cold boot passed `check_floppy.py`, high-score restart on **both** `backbuf` parities (`$1d500`/`$f8000`), live levels 1–3, and `PSGCHECK PASS` (0 violations, 0 warnings, 1,871 FDC commands).
- **Other models (full dual-parity suite, `cache=ON`)**:
  - **Mega STE 4 MB TOS 2.06 16 MHz VHD**: PASS (both parities, level 1 HUD OK; `25.5` updates/s, IKBD resync OK, levels 1–3 on `1f47a42b...`).
  - **TT030 4 MB TOS 3.06 VHD**: PASS (both parities, level 1 HUD OK; TT030 4+16 MB TT-RAM also passed on `1f47a42b...` at `25.4–25.5` updates/s).
  - **Falcon 030 14 MB TOS 4.02 RGB floppy** (`Flood_v1.2.3.st`, `--fastfdc no`, `--trace fdc`): PASS — crossbar `$ff8930 = $0001`, both parities (`$de0b00`/`$22800`), exact title palette & loading screen, joystick + IKBD resync OK, levels 1–2 OK, `0` FDC verify errors, clean `0x5 -> 0x7` drive deselects. *(Falcon 030 RGB/VGA overlay also passed on `1f47a42b...` at `25.0–25.1` updates/s. Real Falcon 030 has no ACSI port.)*

### Steem SSE 4.2.1 Linux64 R2

720 KB `Flood_v1.2.3.st` at normal drive speed, 1 MB STE, 8 MHz, TOS 1.62. Cold boot from drive A -> title -> level 1 -> movement/jump/fire -> 1,600 host samples over 20.3 s (`black=0`, `label_diff=0`, `both_chg=36`, `l_only=0`, `r_only=0`) -> all lives expired -> High Scores -> returned title (`0` byte diff vs initial) -> second loading screen (`0` byte diff vs initial) -> live second session.

### MiSTer FPGA (`AtariST_20260603.rbf`)

STE 4 MB, 8 MHz, TOS 1.62, PAL, cold boot packaged `Flood_v1.2.3.vhd`. Passed two consecutive runs covering active movement/jump/fire/scroll (Run 1) and idle expiration (Run 2): zero bombs on High Scores (held 45+ s), `score_label_diff=0` across all 8 gameplay/scroll captures, and pixel-exact equality on returned title (`0` diff), second loading screen (`0` diff), and High Scores (`0` diff). See [FINDINGS.md](FINDINGS.md) for root cause and diagnostic details.

### Remaining gap

No physical STE/Mega STE/TT/Falcon is connected. Test on real hardware before final sign-off. MiSTer and Steem SSE results above were captured on `cd8dc17d...` prior to the `has_hwscroll == 0` title-restore and YM Port A floppy-deselect fixes.

## Run scripts

All launchers live under `tools/` (pass extra Hatari flags after the script/target, e.g. `--monitor vga`):

- **HD overlay / original**: `tools/run.sh [ste|st|megaste|tt|falcon|orig]` (plus wrappers `tools/run_st.sh`, `tools/run_orig.sh`)
- **Packaged floppy (latest `dist/Flood_floppy_v*.zip`)**: `tools/run_floppy.sh [ste|st|megaste|tt|falcon]` (plus wrappers `tools/run_ste.sh`, `tools/run_megaste.sh`, `tools/run_tt.sh`, `tools/run_falcon.sh`)
- **Packaged ACSI VHD (latest `dist/Flood_vhd_v*.zip`)**: `tools/run_vhd.sh [ste|megaste|tt]` *(Falcon 030 has no ACSI port; use `tools/run_falcon.sh` for floppy or `tools/run.sh falcon` for HD/GEMDOS.)*

## Files Needed

Place the original files here (git-ignored):

| File | MD5 |
|---|---|
| `originals/FLOODGX/FILES/FLO.FIC` (plus the other data files in `FILES/`, excluding `INTRO.TOS` and `LOADER.PRG`) | `81a6554abb7f7da0e661871720f190aa` |
| `alt/amiga/Flood (Bullfrog + Electronic Arts).adf` | `73ebdd6bde4f8210c882a797367f3245` |

## Implementation notes

[Assembly patch](patches/flood_patch.s) · [Builder](tools/build_flood.py) · [Hatari checks](tools/check_flood.py) · [Original performance baseline](work/notes/baseline.md)

The builder unpacks FLO.FIC into a relocatable TOS executable and extracts the Amiga music, SFX, sequencer and palettes from the ADF. It writes FLO.PRG, AM_MUS.BIN and AM_SFX.BIN to work/disk_overlay. The packaging script builds the HD folder, standalone VHD and paired floppy images in dist.
