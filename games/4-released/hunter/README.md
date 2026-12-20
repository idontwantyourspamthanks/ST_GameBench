# Hunter (v1.4)

**Original game:** Paul Holmes / Activision (1991)  
**Status:** Done (v1.4)  
**Source:** PP's November 2010 Gamex HD conversion + Paper Bag floppy (`alt/floppy/`) + Amiga ADF (`alt/amiga/`)  
**Requirements:** 1 MB RAM minimum (2 MB+ adds Amiga dashboard on 68000 machines; HD requires a real ACSI/IDE/SCSI driver such as HDDRIVER/AHDI)

## Why

- **Modest 3D frame rate & whole-VBL stalls:** Baseline 1 MB 8 MHz STE ran at **4.50 fps** standing on foot, **7.42 fps** walking, and **7.17 fps** driving, with polygon scan-conversion taking ~61% of a frame and a 50 Hz joystick ACIA delay loop wasting 2.4% of all CPU cycles.
- **Visual & audio downgrades vs Amiga:** Stock ST used YM2149 sound without speed-dependent engine pitch, a 512-color palette, dithered sky/sea instead of the Amiga's 6-band sky gradient and solid sea, and simpler ST dashboard art.
- **Usability & platform bugs:** Ran 20% fast at 60 Hz; IKBD mouse had a `(3,3)` threshold and halved leftward/upward deltas; PP's HD build had **Save/Load completely disabled**; TT HD misdetected as Falcon; Paper Bag floppy timed out on TT/Falcon.

## What Was Done

- **Pixel-identical 3D & CPU speed-ups (+10–20% FPS on 8 MHz STE):**
  - Removed 350 µs IKBD delay loop (`p4_ikbd`), replaced polygon scan-conversion and edge setup with faster register-based routines (`p4_poly`, `p4_edge`), and added **triple buffering** (`tb_*`, 3rd page at `$81000–$88CFF` on 68000 ≥1 MB).
  - **v1.4 raster & transform overhaul (`opt_span`, `opt_xform`):** STE Blitter 4-plane halftone HOG span filler (≤46 µs bursts to keep Timer B sky bands jitter-free) with an unrolled 68000 Duff's-device CPU fallback (ST/TT/Falcon), bit-exact `swap`-accelerated 3D vertex rotation, and stationary 3D mouse redraw skip. Cuts 3D frame work by **8–17%** (HQ standing 4.80 → **5.40 fps**).
- **12,517 Hz STE DMA Sound (v1.3, `snd_core`, STE/Mega STE/TT/Falcon):** Replaces YM SFX with Amiga samples via a 2-voice mono software mixer with a 1-pole IIR low-pass filter matching the A500 analog filter, speed-proportional vehicle engine pitch, and authentic Amiga durations. Plain ST keeps YM; PSG reg 7 writes are atomic (`snd_ymsilence`).
- **Amiga Visuals & STE 4096-Color Palette (v1.2):** 12-bit STE palette (`pal_fade`, `pal_load`), Timer B 6-band Amiga sky gradient + solid sea + dawn/dusk tint (`sky_*` on 68000 machines), and packed Amiga dashboard art & palette (`sky2_pnl`, 68000 machines with ≥2 MB RAM).
- **50/60 Hz real-time timing (`hn_hz`):** Locks world ticks to 50 ticks/s at both 50 and 60 Hz.
- **Working HD Save & Load (v1.2, `sav_*`):** Restores full 6-slot Save/Load (`FILES/SAVES.DIR` + `FILES/SLOT1..6.SAV`).
- **Controls & QoL:**
  - **Atari Jaguar pad (v1.1, `jag_*`):** 1 or 2 pads on STE & Falcon enhanced joystick ports.
  - **One-key items/weapons (v1.2, `key_item`):** `1–9` weapons, `H` medkit, `G` fuel, `J` parachute.
  - **Pause controls guide (v1.2, `help_pause`):** `P` displays an in-game controls overlay and cleanly restores the screen.
  - **Even 1:1 mouse pointer (`ptr_*`):** IKBD `(1,1)` threshold, unified X/Y VBL commit, no left/up halving.
  - **TT/Falcon fixes & credit:** Fixed TT sound-rate misdetection, TT/Falcon floppy FDC timeout, and added discreet `v1.4 enhanced by dad_prg` title credit.

## How It Works

- **HD delivery (`tools/huntpatch.py`, `patches/core.s`):** `START.TOS` is shipped unpacked with a 142-byte stub in dead zero space that reads `FILES\P` (payload + sample bank + `HPAN` dashboard) via the game's own D15R FAT/HDDRIVER loader into `$8BA00–$AEFFF`, verifies `HNPA` magic and all original bytes, probes STE hardware via bus-error guard, and applies all-or-nothing (`HNPO`/`HNPF` at `$8BFF8`).
- **Floppy delivery (`patches/core_floppy.s`):** Adds a 306-byte loader stage to Paper Bag's `HUNTER.TOS` to load `HNPATCH.BIN` and the sample bank (moving the file cache to `$AF000`), shipping in both a single-disk `82×11×2` layout and a standard 2-disk (`81×10` + 720 KB sound disk) layout.
- **Deeper documentation:** [`REPORT.md`](REPORT.md), [`PLAN.md`](PLAN.md), [`patches/README.md`](patches/README.md), [`patches/PATCHES.TXT`](patches/PATCHES.TXT), and `work/notes/`.

## Files Needed

**PP's Gamex HD files** (place in this folder, git-ignored):

| File | MD5 |
|---|---|
| `START.TOS` | `b5fa1be2684e2a6b3ee9a1140bb54bf8` |
| `HUNTER.PCH` | `63e71b88e8f5b4a859640744cccd93e4` |
| `GXUT251.PRG` | `a11524e0e0dcd77325c33120b7a1d0f6` |
| `HUM.FIC` | `831b4e23a7b5d172f0d3ca248520992e` |
| `D15R_F5.FIC` | `fb30434ffa1eb5dd4681e608697dd10d` |
| `D15R_H5.FIC` | `92a28610421b5d6f7119322b687868f2` |
| `FILES/0` .. `FILES/4` | `3b5602430b40700a12e17c6b7043b750`, `bb3f7fa74739f02b6d52cbe9f58a7227`, `3630ef11b29fa134dcdd73b65c9a9774`, `89ca4eea0f6f5577bd0478064fc80bfe`, `62ccc99fe51953ab3dcd53cc98b679d6` |
| `FILES/6`, `7` | `57796feb9a726e2a6b1eea3be4b664c1`, `f86907cb67dc119b16b767fa3580693e` |
| `FILES/8` .. `D` | `2cb4267a…`, `5a6c81a1…`, `1337f471…`, `8d1c17fd…`, `e05ba425…`, `11071656…` |
| `FILES/E`, `F` (identical) | `8cfb853d75f625cfbb59c2f09836d2c8` |

**Alt / Amiga files:**

| File | MD5 |
|---|---|
| `alt/floppy/Hunter (1991)(Activision)[cr Paper Bag].st` | `f50322aea685f52a8da0dd8e9c84e27a` |
| `alt/amiga/Hunter (Activision).adf` | `83a56af67bc9ce4aa85b40656609f29f` |

## Build, Run & Package

```sh
python3 tools/huntpatch.py verify
python3 tools/snd_build.py --out build/hunter_snd.bin
python3 tools/huntpatch.py build --samples build/hunter_snd.bin --out build/game
python3 tools/huntpatch.py build --floppy [--two-disk] --samples build/hunter_snd.bin --out build/floppy
tools/run.sh [ste|st|megaste|tt|falcon|orig]
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt]       # standalone auto-booting .vhd from dist/
tools/run_floppy.sh [ste|st|megaste|tt|falcon]  # single-disk floppy from dist/
tools/play.sh [--floppy] [--original] [--machine st|megast|ste|megaste|tt|falcon] [--ram KiB] [--fresh]
tools/package.sh
python3 ../../../tools/make_game_vhds.py hunter   # standalone 8 MB .vhd
```

Outputs in `dist/`:
- `Hunter_v1.4_patched_hd_<date>.zip` — HD folder (`HUNTER/`)
- `Hunter_v1.4_patched_floppy_<date>.zip` — 1-disk `82×11` floppy
- `Hunter_v1.4_patched_floppy_2disk_<date>.zip` — 2-disk (`81×10` + 720 KB sound disk)
- `Hunter_v1.4_patched_vhd_<date>.zip` — standalone 8 MB auto-booting `Hunter_v1.4.vhd`

## Compatibility & Notes

- Tested in Hatari on **ST** (TOS 1.04, 1 MB), **STE** (TOS 1.62, 1/2 MB), **Mega STE** (TOS 2.06, 4 MB), **TT** (TOS 3.06, 4 MB), and **Falcon** (TOS 4.04, floppy).
- HD version requires a real ACSI/IDE/SCSI driver (HDDRIVER/AHDI) and does not work from Hatari's plain GEMDOS folder. Tested in Hatari only (including strict PSG reg-7 checks); not tested on real hardware.
