# Speedball 2: Brutal Deluxe (In Progress)

- **Slug:** `speedball-2`
- **Status:** **in progress — paused** (`games/2-in_progress/0-paused/speedball-2/`; working STe enhancement build; DMA audio + Blitter sprite/arena hooks verified live in Hatari on 1 MB STe TOS 1.62; plain ST fallback verified on TOS 1.04)
- **Original source:** `originals/SPEEDB2/` (PP's HAGA conversion: `RUNME.TOS` + `HAGA` + `FILES/{S2B,SBI,SAV}`, git-ignored)
- **Amiga reference assets:** `alt/amiga/` (CD32 AGA rip + v1.00 ADFs; `amtunenew.bin` & `allfiles` unpacked via `crunchmania` into `work/amiga_cd32/`)
- **Target hardware:** 1 MB Atari STe (TOS 1.62) primary; plain 1 MB ST (TOS 1.04) auto-falls back cleanly to stock YM2149 audio + CPU renderer

## What Was Done

1. **Promoted & instrumented:**
   - Moved from `games/2-in_progress/0-paused/speedball-2/` → `games/2-in_progress/0-paused/speedball-2/`.
   - Added full Hatari launcher suite: `tools/run.sh`, `run_ste.sh`, `run_st.sh`, `run_megaste.sh`, `run_tt.sh`, `run_falcon.sh`, `run_orig.sh`, and `run_vhd.sh`.
   - Mapped the complete 1 MB RAM layout (`FILES/S2B` uncompressed @ `$000400–$06d800`, `FILES/SBI` intro occupies `$080000–$0b7fff`, **`$0b8000–$0e7fff` is 192 KB of untouched free RAM**).

2. **Amiga in-game SFX bank (`tools/build_sfx.py`):**
   - Extracted 6 uncompressed 1991 Amiga v1.00 in-game PCM SFX segments directly from `alt/amiga/Speedball 2 v1.00 [cr CLS - RZR].adf` (`0xd1600–0xd78e0`, DC `-0.1..-0.3`): `impact_tackle`, `metal_clang`, `ball_bounce`, `goal_horn_thud`, `crowd_burst`, `stadium_cheer`.
   - Built **`SB2SFX.BIN`** (21,736 bytes, magic `'SB2S'`, 12,517 Hz mono mode `$81`). Only confirmed in-match ST SFX IDs (11/40 slots) are mapped; crisp UI/menu blips (`SFX 4, 19, 20`) and unmapped slots pass through cleanly to YM2149.

3. **Safe TOS loader, HAGA fixes & resident STe engine (`patches/sb2_loader.s`, `patches/sb2_ste.s`, `tools/sb2patch.py`):**
   - Uses `Pexec(3)` → load `SB2PAT.BIN` (`$0b8000`) & `SB2SFX.BIN` (`$0bc000`) → `Pexec(4)` so TOS zeroes child TPA *before* the sidecars load.
   - Applied `vasmm68k_mot`-verified **`HAGA` patches** (identical `b34607ed...` build as Midwinter 1 & 2): **`pp_nofade`** (removes PP's grey palette loading fadeout) and **`pp_bigram_cache`** (keeps ≥4 MB 68000 cache clear of `$0b8000`/`$0bc000`).
   - **Bus-error-safe hardware detection** probes STe DMA audio (`$ff8901`) and Blitter (`$ff8a3c`) before installing any hooks.
   - **LMC1992 Microwire mixer init** (`$ff8922`/`$ff8924`): master 0 dB, L/R 0 dB, bass/treble flat, DMA+YM mix mode.
   - **6 runtime hooks installed (`hooks=0x3f`):**
     - `$0134b4` (`play_sfx`, 85 call sites): priority-aware Amiga 12,517 Hz mono STe DMA PCM playback with clean YM fallback/mute control.
     - `$01349a` (`sfx_tick`, VBL `$015b7c`): tracks DMA busy state and clears `active_prio` on completion.
     - `$01138e` (`arena_copy`): STe Blitter 32×160B background strip copy (HOG mode `$c0`).
     - `$0131aa` (`spr_opaque`): STe Blitter opaque 8-byte sprite strip copy with cached constant registers + HOG mode (`$c0`) — **40% faster than original CPU loop** (`6,983` vs `11,619` cyc/VBL).
     - `$012918` / `$01268e` (`spr_r_32` / `spr_l_32`): STe Blitter masked 32 px sprite engine with 128-entry direct-mapped cache (`$0c2000–$0d27f0`, 92.8% hit rate), exact live color-15→13 remapping, zero-padded 3-word mask/sprite rows (no `NFSR` residue), hardware skew (`$ff8a3d`), and `OP=$04` (`~src & dst`) / `OP=$07` (`src | dst`).

4. **Measured 1 MB 8 MHz STe VBL Budget (200 VBLs post-kickoff, 160,256 cyc/VBL):**
   - Original ST (`TRIAGE.md`): **92.9% busy**, **7.1% free** (`11,386` cyc/VBL)
   - Current STe build (`hooks=0x3f`): **76.9% busy**, **23.1% free** (`36,993` cyc/VBL — **+25,607 cyc/VBL / 3.25× more headroom**)
   - Remaining #1 hotspot: `$011180–$011200` steel arena floor repaint (**21.51% / 34,469 cyc/VBL**) — prime target for STe hardware smooth scrolling (`$ff8265` / `$ff820f`).
   - Visual verification: spotless, glitch-free live match rendering (`work/prof_active_v4.png`).
   - **1 MB plain ST (TOS 1.04) fallback:** `magic=b'SB2P'`, `has_dma=0`, `has_blt=0`, `has_bank=0`, `hooks=0x00` (zero crashes, zero bus errors).

## Build & Run

```sh
python3 games/2-in_progress/0-paused/speedball-2/tools/sb2patch.py       # build build/SPEEDB2/ + SB2PAT.BIN + SB2SFX.BIN
python3 games/2-in_progress/0-paused/speedball-2/tools/verify_ste.py     # headless Hatari verification + screenshots
games/2-in_progress/0-paused/speedball-2/tools/run.sh [ste|st|megaste|tt|falcon|orig]
games/2-in_progress/0-paused/speedball-2/tools/run_ste.sh                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
games/2-in_progress/0-paused/speedball-2/tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]
```

## Remaining Work

- **Amiga title music playback:** Decode the Richard Joseph bytecode sequencer (`amtunenew.bin.unp` `$0010..$08bb`) or render the full Amiga title theme to STe DMA PCM loop.
- **Amiga in-game SFX bank:** Unpack the remaining in-game SFX samples (crowd roar, goal horn, referee whistle, `"Ice Cream!"`) from the Amiga executable / v1.00 ByteKiller stream and refine the 40-slot ST→Amiga SFX mapping by ear.
- **STe hardware smooth scrolling (`$ff8265` / `$ff820f`):** Replace software pre-shifted arena redraws (`$0112ac`) with STe fine horizontal scrolling + linewidth.
- **Amiga 12-bit palette polish:** Compare `allfiles.unp` 12-bit RGB palette values against the ST 9-bit palette for richer metallic/arena shading on STe.
- **Release packaging & credit:** Add discreet `enhanced by dad_prg v1.0` title credit, wire `tools/package.sh`, register `speedball-2` in `tools/make_game_vhds.py`, and verify standalone `.vhd` cold boot.

## Original Files (`originals/SPEEDB2/`, git-ignored)

| path | bytes | md5 |
|---|---:|---|
| SPEEDB2/FILES/S2B | 447488 | 9d0bc33e3f709d51ce0d42c8eac229c8 |
| SPEEDB2/FILES/SAV | 131072 | fba3941c125c3fd5f37d68ce09528c42 |
| SPEEDB2/FILES/SBI | 205738 | eabb117f1fe857a68ec0f07fe76e906d |
| SPEEDB2/FSB273.HST | 69888 | 9aa832eb40277a0e76822b6464391d19 |
| SPEEDB2/HAGA | 13448 | b34607ed9baecc5982a5a01ecaf5a3dd |
| SPEEDB2/LOG.TXT | 781 | 2b79bc2da410e1af00e871332d8902f0 |
| SPEEDB2/LSB273.HST | 69888 | fa188b577337600320897011484e45b1 |
| SPEEDB2/MANUAL.TXT | 18744 | ab0cefa588dcffaecdbabc8542cda14d |
| SPEEDB2/README.TXT | 556 | 630d1a00d6b58e4d91dffdcaeee25a8c |
| SPEEDB2/RUNME.TOS | 3974 | 0cdcd994a291ede9494841462111e12d |
| SPEEDB2/SB240R.BMP | 77878 | 70def25200bb6313ab07577bd800b780 |
