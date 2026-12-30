# Mad Professor Mariarti — Atari STE Enhancement (v1.1)

Relocatable GEMDOS enhancement of Krisalis Software's *Mad Professor Mariarti* (1990) targeting the **Atari STE / Mega STE / Falcon 030** (with graceful fallback on plain 512 KB ST / TOS 1.04).

**Credit:** Title screen displays a discreet `enhanced by dad_prg v1.1` credit (with `f9: arc/ami  f10: dma/ym` hint when DMA audio is active).

## Enhancements

### New in v1.1
- **Live In-Game Lab Map & Pause Overlay (`F1` / JagPad `Pause`)** (`mpm_pause_hook` at `rel 0x998a`, `mpm_pause_key_hook` at `rel 0x97f4`): Renders a framed blueprint panel directly on the displayed scroll buffer using live tilemap data (`$1be(a6)`), solid vs. interactive tile coding, viewport rectangle outline, blinking player marker (16-VBL cadence), 5-lab shutdown indicators (`$08876`), and key legend (`f9: arc/ami  f10: dma/ym`, `f4-f7: lang  f2/pause: go`). Fully restores all 3 scroll buffers on exit.
- **Persistent High Scores (`MARIARTI.HIS`)** (`mpm_load_hiscores` at boot, `mpm_hiscore_hook` at `rel 0x80f6`): Loads/saves `'MPHS'` + 10×20-byte sorted records (`204` B) with checksum guard; silently ignores write errors on write-protected floppies.
- **Keyboard, JagPad & Multi-Language Polish**: ST Arrow keys (`$48`/`$50`/`$4b`/`$4d`), keyboard inventory keys (`Q`/`[` = Up `$81`, `A`/`]` = Down `$82`), JagPad `Pause` button (row `$fffe`, `$ff9200.w` bit 0), `F9:ARC/AMI F10:AUDIO` on all 4 language `PRESS FIRE` cards (EN `$7db3`, FR `$7df8`, IT `$7e3d`, DE `$7e82`) plus `$7d29`, and `Dsetpath("..")` fallback when booted from `AUTO\`.
- **Single-Disk 720 KB Bootable Floppy (`tools/mkfloppy.py`, `patches/mpm_lz4_stub.s`)**: Compresses `MARIARTI.PRG` via a position-independent 68000 in-place LZ4 self-unpacking stub (with 68020/030 cache flush) so the entire game + `PROF1..PROF7` + all 3 MODs fit on one standard `80×2×9` DD floppy (`.st` + uncompressed `.msa` + `WRITING_DISKS.TXT`, validated by `tools/check_floppy.py`).

### Core Enhancements (v1.0)

- **Clean Relocatable GEMDOS Build (`build/game/MARIARTI.PRG`)**: Un-relocates all 1,009 Medway Boys `PROF0` entries from `$10420` into a standard relocatable PRG, trims `PROF2..PROF7` ByteKiller packs, calls `Mshrink()` safely on startup, and caches assets in RAM (all 3 MODs + Door Hub `PROF7` on 1 MB STE; all 7 `PROF1..PROF7` files on 2 MB+ machines) with automatic per-file GEMDOS fallback.
- **Atari STE Blitter Acceleration** (bus-error-safe probe, non-HOG `$80` shared-bus restart loop for full IKBD & Timer B responsiveness):
  - 32 px masked sprite draw (`rel 0x062c`) and 16 px coin/projectile draw (`rel 0x2ec2`).
  - Enemy background save/restore (`rel 0x1e2a` / `0x1e80`).
  - 16×16 background/scroll-column/animated tile blitters using `row_off_tbl`, hoisted Blitter setup, and a fast early-out when animation timer slots `0..15` are idle.
- **Atari STE Hardware Horizontal Scrolling + Stationary HUD Split**:
  - Amiga-matched smooth horizontal camera follow (`[-8, +8]` px @ 25 Hz) using 22-column dual-mirror `704×145` buffers (3 buffers = `153,120` B, row `144` solid black separator).
  - Double-buffered dirty-rect erase from clean background mirror (`mpm_scroll_bg`) via Blitter.
  - Locked **25.00 Hz (`dt = 2` VBL)** frame pacing (`mpm_flip_wait_hook` at `rel 0xb180`), flip-VBL phase-locked player sprite position (`mpm_snap_pl_x/y/frame`), and duplicate band-fill elimination for fast vertical transitions.
  - Atomic VBL `VID_BASE` + `VID_CNT` (`HI→MID→LO`) updates and rock-steady HBLANK Timer B HUD split at scanline `144` (pauses active non-HOG Blitter across HBLANK, masks `IMRB` bit 5 across lines `0..144`, re-enables immediately on line `145`).
  - Clean non-scroll reset & camera snap (`mpm_snap_cam_nonscroll`) on title screen, attract demo, and `60×9` Door Hub.
- **Atari STE 12,517 Hz 4-Channel Mono DMA Audio** (`MPTITLE.MOD` + `ARCPROF.MOD` + `PROFY.MOD` + 15 Amiga SFX):
  - 4-channel cursor-tracked Mono DMA ring (`4 × 250` B = `1,000` B) mirroring identically to both Left & Right outputs, with `16×256` signed volume table (`4,096` B), bus-error-safe Microwire/LMC1992 and Falcon 030 crossbar initialization, and IPL 4 mixing so Timer B (IPL 6) always preempts cleanly.
  - Title screen plays **`MPTITLE.MOD`** (4-ch ProTracker, 43 patterns).
  - In-game defaults to **`ARCPROF.MOD`** (`84,248` B deduplicated music-only Archimedes full-PCM remix, 34 patterns, `2xx` portamento down supported) and toggles live via **`F9`** to **`PROFY.MOD`** (Amiga original, 32 patterns).
  - Permanent `dma_sfx_sinfo_tbl` populated once from `PROFY.MOD` at boot keeps all **15 digitized Amiga SFX (`S13..S27`)** identical on channel 3 regardless of which soundtrack is active.
  - **`F9` / `F10` UI**: Surfaced on the Title splash (`f9: arc/ami  f10: dma/ym`), animated title cards (`F9:ARC/AMI F10:AUDIO`), and a 2-second native yellow HUD banner toast on toggle (`AUDIO: ARCHIMEDES MOD`, `AUDIO: AMIGA MOD`, `AUDIO: YM + DMA SFX`, `AUDIO: ORIGINAL ST YM`) that auto-restores the room name after 100 VBLs.
- **STE Enhanced Joypad / Atari Jaguar Joypad (Port A)** (`mpm_input_hook` at `rel 0x20d4`):
  - Bus-error-safe word-only `$ff9200`/`$ff9202` probe; OR'd cleanly with IKBD Joystick 1.
  - `D-Pad`: Move, `Fire A`: Use/Action/Start, `Fire B`: Dedicated **Jump** (Start on Title/menus), `Fire C`: **Inventory Down**, `Option`: **Inventory Up**.
- **Falcon 030 Support**:
  - Automatic VIDEL ST-Low compatibility mode (`VsetMode`/`VsetScreen`) on RGB/VGA and bus-error-safe DMA sound crossbar init (`$ff8930`/`$ff8937`).

## Controls

| Action | Keyboard | Joystick (Port 1) | STE / JagPad (Port A) |
| --- | --- | --- | --- |
| Left / Right | `Z` / `X` or Arrow keys | Left / Right | D-Pad Left / Right |
| Jump / Up / Enter Door | `P` or Up Arrow | Up | D-Pad Up or `Fire B` |
| Down / Duck | `L` or Down Arrow | Down | D-Pad Down |
| Use / Action / Start | `Space` | Fire | `Fire A` (or `B` on Title) |
| Inventory Down / Up | `A`/`]` / `Q`/`[` | — | `Fire C` / `Option` |
| Toggle Archimedes / Amiga MOD | `F9` | — | — |
| Cycle Audio (`DMA` / `YM+SFX` / `YM`) | `F10` | — | — |
| Language (EN / DE / FR / IT) | `F4` / `F5` / `F6` / `F7` | — | — |
| Pause (Lab Map) / Resume | `F1` / `F2` | — | `Pause` |

## Measured VBL & Frame Budget (8 MHz 1 MB STE, TOS 1.62, `--sound 50066`)

Measured in Spacerocket Development (`1 VBL = 160,256 cyc = 313 lines`, `2 VBLs / 25 Hz = 320,512 cyc = 626 lines`):

| Phase | Avg | % of Budget | Scanlines | Max |
| --- | ---: | ---: | ---: | ---: |
| VBL ISR total (`PROFY.MOD`) | `26,712` cyc | `16.7%` of 1 VBL | `52.2` | `29,044` (`18.1%`) |
| VBL ISR total (`ARCPROF.MOD`) | `30,222` cyc | `18.9%` of 1 VBL | `59.0` | `47,884` (`29.9%`) |
| Main loop render (Blitter tiles, v1.0) | `139,590` cyc | `43.6%` of 2 VBLs | `272.6` | `204,244` (`63.7%`) |

> Before the Blitter tile optimization, main-loop render averaged `155,227` cyc (`48.4%` of 2 VBLs).

## Building & Packaging

Requires `python3`, `vasmm68k_mot`, `zip`, and `mtools`/`mkfs.fat` (for VHD):

```bash
python3 games/2-in_progress/3-late/mad-professor-mariarti/tools/build.py
bash games/2-in_progress/3-late/mad-professor-mariarti/tools/package.sh
```

Outputs:
- `build/game/`: `MARIARTI.PRG`, `PROF1..PROF7`, `ARCPROF.MOD`, `PROFY.MOD`, `MPTITLE.MOD`
- `dist/MadProfessorMariarti_v1.1_HD.zip`
- `dist/MadProfessorMariarti_v1.1_VHD.zip`
- `dist/MadProfessorMariarti_v1.1_Floppy.zip` (`.st` + uncompressed `.msa` + `WRITING_DISKS.TXT`)

Never modifies anything under `original/` or `alt/`.

## Hatari Launchers (`tools/run*.sh`)

All launchers are executable and build automatically if needed (preserve `HATARI=echo` for dry runs):

- `tools/run_ste.sh` — 1 MB Atari STE, TOS 1.62 *(default target)*
- `tools/run_st.sh` — 512 KB Atari ST, TOS 1.04 *(graceful YM/GEMDOS fallback)*
- `tools/run_megaste.sh` — 4 MB Mega STE, 16 MHz, TOS 2.06
- `tools/run_tt.sh` — 4 MB Atari TT, 32 MHz, TOS 3.06
- `tools/run_falcon.sh` — 14 MB Falcon 030, TOS 4.02
- `tools/run_orig.sh` — Original `.stx` release on STE TOS 1.62
- `tools/run_vhd.sh` — Standalone auto-booting `.vhd` image launcher
- `tools/run_floppy.sh` — Single-disk 720 KB `.st` floppy launcher (`[ste|st|megaste|tt|falcon]`)

## Verification Summary (v1.1)

- **1 MB STE TOS 1.62 (`--sound 50066`)**: Default `ARCPROF.MOD` (`mpm_use_arc=1`), all 3 MODs + `PROF7` cached, `F9:ARC/AMI F10:AUDIO` verified on `$7d29` and all 4 language `PRESS FIRE` cards (`$7db3`, `$7df8`, `$7e3d`, `$7e82`), ST Arrow Left+Up entered Level 1 (`scroll_active=1`), `Q`/`A` keyboard inventory scrolling verified (`$178=$8100/$8200`), `F1` Lab Map overlay visually verified (5 hollow `LABS:` boxes using bit-15 `$8876` check, crisp white viewport box, `4×4` player dot blinking white/red every 12 VBLs), clean `F2` resume (`$c4=0`).
- **Persistent High Scores (`MARIARTI.HIS`)**: Full save + cold-boot auto-reload round-trip verified (`204` B, `MPHS` magic, CRC skip-on-unchanged, `$8304`/`$79b8` sort/clear entry points).
- **720 KB Single-Disk Floppy (`tools/check_floppy.py`: `[PASS]`)**: Cold-boot verified on **1 MB STE TOS 1.62** (LZ4 unpacked to `0xaa9a`, `Dsetpath("..")`, all 3 MODs + `PROF2` + `PROF7` cached) and **512 KB plain ST TOS 1.04** (LZ4 unpacked inside 512 KB RAM to `0xaa56`, zero bus errors, clean `ENHANCED BY DAD_PRG V1.1` title screen).
- **4 MB STE TOS 1.62 ACSI VHD cold boot**: Verified (`pbase=0x1ae16`, all 3 MODs + all 7 `PROF1..PROF7` cached).
- **14 MB Falcon 030 TOS 4.02**: Verified (`is_68030=1`, `dma_en=1`, `arc=1`, all 3 MODs + all 7 `PROF1..PROF7` cached, crossbar `$ff8930=$0001`, `$ff8937=$03`).
- **Launchers**: All 9 `tools/run*.sh` scripts passed `bash -n` and `HATARI=echo` dry runs.
