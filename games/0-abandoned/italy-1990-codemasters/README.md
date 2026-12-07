# Italy 1990 (In Progress)

**Original game:** Codemasters (1990 — includes *11-A-Side Soccer* and *Soccer Skills*)  
**Status:** In progress (core STE engine, full-width scrolling, radar, and Kick Off 2–inspired AI/gameplay overhaul complete; release packaging & VHD pending)  
**Source:** Original 720 KB Atari ST floppy (`originals/Italy '90 (1990)(Codemasters)[cr Hotline].st`)  
**Requirements:** Atari STE (8 MHz, 1 MB+) or Mega STE (16 MHz, 2 MB+)

## Why

- **Choppy 16.7–22.4 fps & zero STE hardware:** Stock *11-A-Side Soccer* spent 23.4% of CPU on software tilemap copies and 23.0% on software masked sprites.
- **Cramped viewport & jarring screen flips:** Displayed only a **256×168** viewport with black sidebars and snapped horizontally across 3 discrete columns (`camX = 0 / 192 / 384`), paired with a jerky vertical camera.
- **Sluggish controls & passive AI:** Slow player/ball movement, clunky turn-around freeze, static 128×128 grid AI updating only 5 players/frame, slow fades/set pieces, and no pitch radar.

## What Was Done

- **Locked 25.00 fps at full 320×168 width on 8 MHz STE:** Pre-renders the entire `640×1216` stadium once to `$92000`, copies the visible `336×168` window in a single STE Blitter call, accelerates sprites (`$C250`) and 1P–4P indicators (`$8ED0`) with the STE Blitter, and dirty-checks HUD power bars (`$CD52`).
- **1-pixel STE hardware horizontal scrolling & smooth vertical camera:** Uses STE `HSCROLL` (`$FFFF8265`) + `LINEWID` (`$FFFF820F`) for smooth 1-pixel scrolling across the full 320×168 pitch, with a Blitter pre-shifted bottom HUD so the HUD stays pixel-locked.
- **Kick Off 2–inspired AI & gameplay overhaul (`patches/italy90_enh.s`):**
  - Dynamic 4-4-2 formation AI, possession-aware runs, single-chaser anti-clumping, smart CPU ball-carrier (shoot/pass/dribble), and Kick Off 2–style Goalkeeper AI.
  - 1.5× faster player/ball speeds, snappy acceleration, widened ±8 px ball-claim hitbox, instant turning (zero turn-around freeze), walk-through dispossession, **custom 4-direction 16×30 pixel-art slide tackles**, smart ground pass / reverse chip / balanced power shot, manual throw-in & goal-kick aiming, 6× faster fades, and auto-skipped `"F1 ST / F2 STE"` prompt.
- **Kick Off 2–style `40×64` Pitch Radar (`X` key toggle):** Screen-locked in the top-left corner across 1-pixel scrolling. *Soccer Skills* (option 2) remains untouched.
- **Remaining:** Release versioning/packaging (`_HD.zip`, `_Floppy.zip` with `.msa` + `WRITING_DISKS.TXT` + `check_floppy.py`, `_VHD.zip`), title credit check, and non-STE guard.

## How It Works

- **Appended loader & runtime patcher (`tools/build_italy.py`):** Generates `work/slide_sprites.bin`, assembles `patches/italy90_enh.s` to `work/patch.bin` (≤12 KB at `$3A000–$3CFFF`), and appends `pre_boot` + `installer` + `patch.bin` to the original `ITALY.TOS` without repacking (updating its GEMDOS relocation table). At boot, `pre_boot` stages the installer to `$F8000` and hooks `$2BA8` so once *11-A-Side Soccer* unpacks, it installs `patch.bin` to `$3A000`, patches ~40 sites in `$400..$12000`, and jumps to `$400`.
- **Deeper documentation:** [`work/notes/baseline.md`](work/notes/baseline.md) and [`patches/italy90_enh.s`](patches/italy90_enh.s).

## Files Needed

Place the original Atari ST floppy image under `originals/` (git-ignored):

| File | Bytes | MD5 |
|---|---:|---|
| `originals/Italy '90 (1990)(Codemasters)[cr Hotline].st` (contains `ITALY.TOS`, MD5 `3ab489a4c996ca80cb5b661007b2ab6e`) | 737,280 | `c496585b5be80c2f6c8beb63b2728202` |

## Build, Run & Package

```sh
python3 games/in_progress/italy-1990-codemasters/tools/build_italy.py
games/in_progress/italy-1990-codemasters/tools/run_ste.sh        # or run_megaste.sh, run_floppy.sh
```

Current dev outputs in `dist/`: `dist/hd/ITALY.TOS` and `dist/Italy1990_Enhanced.st` (auto-booting 720 KB floppy).

## Compatibility & Notes

- Targets **Atari STE (8 MHz, 1 MB+)** and **Mega STE (16 MHz, 2 MB+)** — requires STE Blitter, STE `HSCROLL`/`LINEWID`, and 1 MB+ RAM (`$80000–$FFFFF` for double-buffered pitch, pre-rendered stadium, and staging).
