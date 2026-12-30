# Black Lamp

- Slug: `black-lamp`
- Status: **in progress — paused** (`games/2-in_progress/0-paused/black-lamp/`; `v2.0` STE/Mega STE/Falcon enhancement complete & all 5/5 automated autopilot checks passing; manual acceptance, standalone `.vhd`, and real-hardware testing remain open)
- VHD source: `Atari3gb.vhd`, partition at offset 1380526080 (letters 0-F), folder ::/B/BLACLAMP
- Local copy: `originals/BLACLAMP` (git-ignored; untouched)
- Optional reference media: `alt/c64/black lamp.d64` (Tim Follin C64 soundtrack source; untouched)
- Loader: PP's HAGA conversion (`RUNME.TOS` + `HAGA`)
- Machine/RAM notes: 1 MB min. (8 MHz STE, 16 MHz Mega STE, Falcon 030, and clean STfm fallback)
- Total (original): 7 files, 383,262 bytes

## Enhancement Summary (`v2.0`)

- **Blitter Room Tile-Stamp (`$b43a`)**: Non-HOG (`$80`) STE Blitter 9-blit pass (`OP=3` pure copy for plane 0 mask + `OP=7` OR + `OP=4` clear) replaces the CPU tile-stamp loop, eliminating the 34-VBL doorway hitch on single-screen transitions (`16` VBLs measured on outdoor `$06`, `43` VBLs on triple-wide `1,488 px` `$02`) while keeping `0` midline / `0` late raster splits.
- **Dual 4-Channel Stereo STE/Falcon DMA Soundtracks (`[M]` toggle)**:
  - **Fred Gray (16-bit arrangement)** via `FILES/BLAUD.BIN` (`43,220 B` @ `$0cf800`): medieval harpsichord/lute (L), woodwind/strings (R), bass lute/organ (C) + clip-free pre-scaled PCM SFX (C).
  - **Tim Follin (C64 prog-rock arrangement)** extracted from `alt/c64/black lamp.d64` via `tools/build_c64_audio.py` into `FILES/BLC64.BIN` (`11,636 B` @ `$0e5400`): iconic 25% pulse wave (triangle voices reuse `BLAUD.BIN` wave 1) playing Title (`sec=25`) & active 3-voice In-Game (`sec=5`) tunes on STE/Falcon DMA with live **`[M]`** toggle (Title, In-Game, Pause, and JagPad Option).
  - `12,517 Hz` title / `6,258.5 Hz` gameplay, `0` YM2149 writes on STE, Falcon 030 DMA Sound Crossbar (`$ff8930=$0001`), and intact YM2149 fallback on STfm.
- **Authentic 12-Bit Amiga Palette + Outdoor Sky Copper Gradient**: Bit-swizzled STE 12-bit equivalents of the Amiga splash (`$4db08`), title (`$4b390`), and in-game (`$01232`) palettes, plus a 6-band Timer B outdoor night-sky copper gradient on color 2 (`$ffff8244.w`), restoring Amiga `$779` (`$0bbc`) at the horizon.
- **320×160 Widescreen + MFP Timer B `IPRA` DE-Edge Lock**: Works identically at 8 MHz STE, 16 MHz STE, 16 MHz Mega STE (with 16 KB cache), 50 Hz PAL, and 60 Hz NTSC (`0` midline / `0` late `video_ste` writes across all tested machines).
- **Decoupled 300 Hz World + Auto 50 fps Mode (`[V]` toggle)**:
  - Locked **`25 fps`** default on 8 MHz STE (`24.83 fps` indoors, `25.17 fps` outdoors).
  - Auto-enabled **`50 fps` mode** (`render_cap = 1`) on fast CPUs: **`50.00 fps`** on 16 MHz STE (`0.0%` world-rate drift vs 8 MHz), **`58.81 fps`** on 16 MHz Mega STE (`TOS 2.06`, 60 Hz), and **`50.00 fps`** on Falcon 030 (`TOS 4.02`, 14 MB, VIDEL ST-Low + `cflush_030`).
- **JagPad Support (`$ffff9200`/`$ffff9202`)**: Bus-error-safe probe on STE/Mega STE/Falcon; separate **Jump** (`B`/`C`) vs **Throw** (`A`), **Pause**, and **Option** (music toggle).
- **Pause Castle Minimap (`[P]` / `[Help]` / JagPad Pause)**: Centered 16×16 visited-room grid (`$00..$ff`, 253 reachable rooms), 20 lamp-rack rooms, blinking current room, live 3×3 9-lamp rack display, and live `[M]` / `[V]` quick toggles.
- **Title credit**: discreet `enhanced by dad_prg v2.0` on the title screen top margin.

## Controls

| Key / Button | Action |
|---|---|
| `M` / JagPad `Option` | Toggle soundtrack: **Fred Gray** ↔ **Tim Follin (C64)** (Title, Gameplay, Pause) |
| `V` | Toggle framerate cap: **`25 fps`** ↔ **`50 fps`** |
| `P` / `Help` / JagPad `Pause` | Open **Pause Castle Minimap** (`P` / `L` / `Undo` / JagPad `Pause` to resume) |
| JagPad `A` | Throw dagger |
| JagPad `B` / `C` | Jump (separate from Up) |
| `K` | Mute/unmute music |

## Build & Verify

```bash
python3 games/2-in_progress/0-paused/black-lamp/tests/build.py
./gb autopilot black-lamp
```

## Documentation

- **Enhancement Plan**: [`PLAN.md`](PLAN.md)
- **Performance & Audio Report (`v2.0`)**: [`work/notes/PERF_STE.md`](work/notes/PERF_STE.md)
- **VBL Budget Analysis (Stock)**: [`work/notes/VBL_BUDGET.md`](work/notes/VBL_BUDGET.md)
- **Triage Report**: [`TRIAGE.md`](TRIAGE.md)

## Hatari Launchers

All scripts in `tools/` are executable and accept extra Hatari flags (and `HATARI=echo` for dry-runs):

- `tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]` (default: `ste`, 1 MB TOS 1.62)
- `tools/run_ste.sh` — 1 MB STE, TOS 1.62
- `tools/run_st.sh` — 1 MB ST, TOS 1.04
- `tools/run_megaste.sh` — 4 MB Mega STE, 16 MHz, TOS 2.06
- `tools/run_tt.sh` — 4 MB TT, 32 MHz, TOS 3.06
- `tools/run_falcon.sh` — 14 MB Falcon, 16 MHz, TOS 4.02
- `tools/run_orig.sh` — unmodified `originals/BLACLAMP` on 1 MB STE, TOS 1.62
- `tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]` — cold-boot standalone `dist/*_vhd*.zip` (once packaged)

## Original Files (`originals/BLACLAMP`)

| path | bytes | md5 |
|---|---:|---|
| BLACLAMP/BLACLAMP.PCH | 102470 | d26ffa483f2a45ce9c27c78671ceb26e |
| BLACLAMP/BLAMP.SWR | 20354 | 52d5004735b33869e38bfc0e9bb57f3d |
| BLACLAMP/FILES/BLAL.FIC | 241387 | e3e5d62a54f46681a9e5c6a20de283a4 |
| BLACLAMP/HAGA | 13038 | 96293a421713dfe919f824f0b2b1ad3d |
| BLACLAMP/LOG.TXT | 756 | bca8940e85c7a95565a3692573259cb1 |
| BLACLAMP/README.TXT | 311 | 78032c1c53793d952a319628779eb987 |
| BLACLAMP/RUNME.TOS | 4946 | 74e0b6bd9cd43ce8186077a92a0edf19 |
