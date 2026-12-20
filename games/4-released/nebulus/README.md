# Nebulus (v1.2)

**Original game:** John M. Phillips / Hewson Consultants (1987–88; US title *Tower Toppler*)  
**Status:** Done (v1.2, user-tested on MiSTer)  
**Source:** PP's Gamex HD conversion (`originals/NEBULGX/`) and Atari Legend cracked floppy (`alt/floppy/`)  
**Requirements:** 1 MB RAM minimum for HD & Level Editor (floppy plays base game on 512 KB with editor disabled)

## Why

- **Unresponsive & dropped inputs:** Short fire/jump taps (<~40 ms) were missed, turning/jumping/shooting carried extra latency, and a stock IKBD bug during boot's ~1.3 s masked window could leave input completely dead if a key or joystick was touched early.
- **Stock gameplay bugs & lift slowdowns:** A missing `AND #$3ff` in shot collision (`sub_03b7d6`) caused ~20% of shots to miss balls; enemy-heavy towers dropped frames while riding lifts.
- **No trainers or level creation:** Wanted optional trainers and a full in-game level/campaign editor backed by a platform-neutral campaign file format (`NEBLEVEL.OVL`, `NCMP`) for future sharing.

## What Was Done

- **Input responsiveness & IKBD recovery (`ni_latch`, `ni_jump`, `ni_shoot`, `ni_turn`, `ni_ikbd`):** Latches brief fire presses so short taps are never dropped, removes artificial turn/jump/shoot delays, and drains/recovers the IKBD ACIA cleanly so boot-time presses never stall input.
- **Hit-box & lift performance fixes (`np_shot`, `np_lift`):** Fixes the stock ~20% shot-miss bug and eliminates frame drops while riding lifts in enemy-heavy towers.
- **Toggleable trainers (`nt_trainers`):** In-game `T` (freeze timer) and `E` (remove enemies) toggles, cleanly suppressed inside the editor.
- **In-game Level & Campaign Editor (`ed_overlay`, `ed_editor.s`):**
  - Opened via `F10` or `D` on the title screen; supports up to 127 levels and 8 campaigns of 16 entries (mixing original 16 towers and custom levels) in an 8,192-byte big-endian `NEBLEVEL.OVL` (`NCMP` v1) store.
  - Live playtesting, keyboard shortcuts, and **Campaign Disk** Load/Save in drive `A:` (`Nebulus_campaign_disk.st`, 720 KB FAT12, with critical-error handler silenced).
  - **v1.1.1:** Fixed Address Error crash on odd-sized level records.
  - **v1.2:** Added list pickers for tower **Colours** (all 8 looks with live preview), **Enemies** (4 eye designs), and **Copy tower** (all 16 original towers), plus **Crumble ledge**, **Conveyor left/right** (`N`/`M`), and auto-paired **Door** cells.
- **Credit & clean RAM:** Discreet `v1.2 enhanced by dad_prg` credit on the title screen and idempotent RAM clearing (`clear` directives).

## How It Works

- **HD delivery (`tools/nepatch.py`, `tools/nebrelease.py`):** Patches 4 bytes of PP's `START.TOS` and adds a small loader in unused space that loads `NEPATCH.BIN` (`$B0000`) and optional `NEBLEVEL.OVL` (`$BC000`), verifies `'NEPA'` magic and every original byte (all-or-nothing), and installs code/blobs into unused game RAM (`$75728–$77EC0`).
- **Floppy delivery (`tools/nefloppy.py`):** Patches `TOPPLER.JMP` directly on the Atari Legend `.st` image (relocating `TOPPLER.NEO`), capturing TOS state (`ed_floppy_capture.s`) for drive-A campaign disk Load/Save. Auto-disables editor on 512 KB machines.
- **Deeper documentation:** [`PLAN.md`](PLAN.md), [`patches/PATCHES.TXT`](patches/PATCHES.TXT), [`patches/README_HD.TXT`](patches/README_HD.TXT), [`patches/README_FLOPPY.TXT`](patches/README_FLOPPY.TXT), and `work/notes/`.

## Files Needed

**HD (`originals/NEBULGX/`, PP's Gamex conversion, git-ignored):**

| Path | Bytes | MD5 |
|---|---:|---|
| `NEBULGX/GXUT270.PRG` | 12,990 | `2bf76f6677da80e725d76db4e8da0528` |
| `NEBULGX/NEBCHEAT.TXT` | 219 | `e0f232cd7c3be9d1a520900f2171ebe5` |
| `NEBULGX/NEBEXE.FIC` | 166,648 | `0dd818c552aedc5a2501a7a9a718906e` |
| `NEBULGX/NEBULTIT.FIC` | 27,406 | `e1a2b20a5a441c0b7bf99ad7d94f375d` |
| `NEBULGX/NEBULUS.PCH` | 102,470 | `693c1810a4142fcc64448f51afa3bc88` |
| `NEBULGX/README.TXT` | 409 | `269c4d28740890ce7c7439b7578bd397` |
| `NEBULGX/START.TOS` | 7,206 | `81bd031df20b6f630d7aba463749439a` |

**Floppy (`alt/floppy/`):**
- `Nebulus (1988)(Hewson)[cr Atari Legend].st` (419,840 B, MD5 `32469782608f012a88dfa6a50de1e10f`)

## Build, Run & Package

```sh
python3 tools/nepatch.py list
python3 tools/nebrelease.py build --zip          # HD release zip
python3 tools/nebrelease.py floppy --zip         # Floppy release zip
python3 tools/nebrelease.py check <ZIP>          # Verify shipped zip
tools/run.sh [ste|st|megaste|tt|falcon|orig]
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]   # standalone auto-booting .vhd from dist/
tools/run_floppy.sh [ste|st|megaste|tt|falcon]     # game + campaign floppy disks from dist/
tools/play.sh [--original] [--machine ste|megaste|st] [--ram 1024|4096]
python3 ../../../tools/make_game_vhds.py nebulus # standalone 8 MB .vhd
```

Outputs in `dist/`: `Nebulus_hd_v1.2.zip`, `Nebulus_floppy_v1.2.zip`, `Nebulus_vhd_v1.2.zip`.

## Compatibility & Notes

- User-tested on **MiSTer** (v1.2) and Hatari 2.6.1 on **ST** (TOS 1.04, 1 MB), **STE** (TOS 1.62, 1 MB), and **Mega STE** (TOS 2.06, 4 MB).
- Because PP's Gamex loader needs a real ACSI hard-disk driver, `tools/play.sh` builds a 16 MB HDDRIVER ACSI image via `tools/nebulus.py`. Floppy game disk keeps the original `82×10×1` geometry; campaign disk is standard 720 KB (`80×9×2`).
