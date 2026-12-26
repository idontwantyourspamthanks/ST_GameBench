# Black Lamp

- Slug: `black-lamp`
- Status: **in_progress** (`v1.0` STE enhancement complete & all 5 autopilot checks passing; awaiting manual review / packaging)
- VHD source: `Atari3gb.vhd`, partition at offset 1380526080 (letters 0-F), folder ::/B/BLACLAMP
- Local copy: `originals/BLACLAMP` (git-ignored)
- Loader: PP's HAGA conversion (RUNME.TOS + HAGA)
- Machine/RAM notes: 1MB min.
- Alternatives found on VHD (not copied): none
- Total: 7 files, 383262 bytes

## Enhancement Summary (`v1.0`)

- **320×160 Widescreen** (replacing boxed `288×160`): 2-split Timer B (`TBDR=15`/`159`, `0` midline / `0` late `video_ste` writes) with corkscrew hardware HScroll outdoors and seamless tiled Gothic stone framing indoors.
- **Locked ~25 fps + Decoupled World Simulation**: `300 Hz` VBL accumulator (`+6` PAL / `+5` NTSC) with interpolated camera & entity coordinates (`24.83 fps` indoors & outdoor scrolling on 1 MB 8 MHz STE; `0.0%` world-rate drift between 8 and 16 MHz; clean STfm fallback).
- **Non-HOG STE Blitter & Sprite Cache**: `256`-slot open-addressing hash table + `47.5 KB` precomputed mask/flip arena, dirty-rect background restore, inline `BLT_WAIT`, skipping `$1d64` sidebar overwrite.
- **4-Channel Stereo STE DMA Audio (`FILES/BLAUD.BIN`)**: Pre-scaled medieval wavetables (Harpsichord/Lute L, Woodwind/Strings R, Bass Lute/Organ C) + clip-free pre-scaled PCM SFX (`12.5 kHz` title, `6.25 kHz` gameplay, `0` YM writes on STE, intact YM2149 fallback on STfm).
- **Title credit**: discreet `enhanced by dad_prg v1.0` on the title screen top margin.

## Build & Verify

```bash
python3 games/2-in_progress/black-lamp/tests/build.py
./gb autopilot black-lamp
```

## Documentation

- **Enhancement Plan**: [`PLAN.md`](PLAN.md)
- **Performance & Audio Report (`v1.0`)**: [`work/notes/PERF_STE.md`](work/notes/PERF_STE.md)
- **VBL Budget Analysis (Stock)**: [`work/notes/VBL_BUDGET.md`](work/notes/VBL_BUDGET.md) (1 MB 8 MHz STE cycle-exact profile, architecture breakdown, and enhancement feasibility; raw dumps archived locally under `work/dumps/`, git-ignored)
- **Triage Report**: [`TRIAGE.md`](TRIAGE.md) (initial automated triage probe)

## Hatari Launchers

All scripts in `tools/` are executable and accept extra Hatari flags (and `HATARI=echo` for dry-runs). Until `build/game` exists, `run.sh` copies `originals/BLACLAMP` into scratch `build/play-orig`:

- `tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]` (default: `ste`, 1 MB TOS 1.62)
- `tools/run_ste.sh` — 1 MB STE, TOS 1.62
- `tools/run_st.sh` — 1 MB ST, TOS 1.04
- `tools/run_megaste.sh` — 4 MB Mega STE, 16 MHz, TOS 2.06
- `tools/run_tt.sh` — 4 MB TT, 32 MHz, TOS 3.06
- `tools/run_falcon.sh` — 14 MB Falcon, 16 MHz, TOS 4.02
- `tools/run_orig.sh` — unmodified `originals/BLACLAMP` on 1 MB STE, TOS 1.62
- `tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]` — cold-boot standalone `dist/*_vhd*.zip` (once packaged)

## Files

| path | bytes | md5 |
|---|---:|---|
| BLACLAMP/BLACLAMP.PCH | 102470 | d26ffa483f2a45ce9c27c78671ceb26e |
| BLACLAMP/BLAMP.SWR | 20354 | 52d5004735b33869e38bfc0e9bb57f3d |
| BLACLAMP/FILES/BLAL.FIC | 241387 | e3e5d62a54f46681a9e5c6a20de283a4 |
| BLACLAMP/HAGA | 13038 | 96293a421713dfe919f824f0b2b1ad3d |
| BLACLAMP/LOG.TXT | 756 | bca8940e85c7a95565a3692573259cb1 |
| BLACLAMP/README.TXT | 311 | 78032c1c53793d952a319628779eb987 |
| BLACLAMP/RUNME.TOS | 4946 | 74e0b6bd9cd43ce8186077a92a0edf19 |
