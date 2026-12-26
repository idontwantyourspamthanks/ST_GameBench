# Black Lamp — 1 MB 8 MHz STE Enhancement Plan (`v1.0`)

Target: **1 MB 8 MHz STE (TOS 1.62, PAL 50 Hz)** with clean fallback on plain **STfm**, **Mega STE**, **TT**, and **Falcon**.

- [x] **Phase 0 — Scaffold, Loader & Baseline Check**
  - Assemble resident `patches/bl_ste.s` (`FILES/BLSTE.BIN` @ `$0bd000`) with `'BLST'` header, jump table, and bus-error-safe STE/CPU/DMA probe.
  - Patch `RUNME.TOS` (GEMDOS load of `BLSTE.BIN` & optional `BLAUD.BIN`, dynamic `BLAL.FIC` size constants) and `FILES/BLAL.FIC` (boot init hook + discreet `enhanced by dad_prg v1.0` title credit, C3 round-trip verified).
  - Add `gamebench.json`, `tests/build.py`, `tests/baseline.py`; verify `./gb autopilot black-lamp` passes.
- [x] **Phase 1 — Decoupled 25 fps + `320×160` Widescreen + STE Corkscrew HScroll & Blitter**
  - Universal `300 Hz` VBL accumulator (`+6` PAL / `+5` NTSC) decoupling world ticks (following `$80d4`) from locked `25 fps` (`2`-VBL) rendering with interpolated `cam_x` and entity `(X, Y)` (restoring integer physics state after render).
  - Pure-68000 fallback uses the exact same decoupled loop so 16/32 MHz machines run at authentic speed.
  - 2-split Timer B (`TBDR=15`, `TBDR=159`) switching top HUD (`$070000`) ↔ `320×160` corkscrew playfield (`PF0=$0c0000`, `PF1=$0c7c00`, stride `192 B`) ↔ bottom HUD (`$076e00`), verified `0` midline / `0` late writes via `--trace video_ste`.
  - Outdoor corkscrew HScroll (`$ff8265` + `$ff820f`) + word-aligned dirty-edge column fill + dirty-rect restore.
  - Indoor `320×160` seamless Gothic stone framing (cols `1..18` from `$68008`, cols `0`/`19` tiled masonry borders) + Blitter dirty-rect restore.
  - Precomputed 1-bit mask + horizontally-flipped sprite cache (`$0db000..$0e85ff`, 256-slot open-addressing + 47.5 KB arena) + non-HOG (`$80`) STE Blitter skew & `ENDMASK` clipping (skipping `$1d64` sidebar overwrite).
  - Verify via `tests/perf_ste.py`: `>= 23.5 fps` (target `25.0 fps`) in indoor/outdoor active scenes, `0` raster errors, 8 vs 16 MHz parity `< 10%`, STfm fallback, 4 MB STE.
- [x] **Phase 2 — 4-Channel Stereo STE DMA Audio (`FILES/BLAUD.BIN` @ `$0cf800`)**
  - `tools/build_audio.py`: medieval wavetable bank (harpsichord/lute, woodwind/strings, bass organ + noise percussion) + 12–16 procedural sampled SFX mapped to Black Lamp's `$1a22` IDs.
  - Dual-rate stereo DMA: `12,517 Hz` on title, `6,258 Hz` in gameplay, LMC1992 Microwire init, silent YM2149 on STE (fallback to stock YM2149 on STfm), IPL 4 VBL servicing so Timer B preempts cleanly.
  - Verify via `tests/audio_ste.py` + `tests/perf_ste.py` with DMA audio active.
- [x] **Phase 3 — Report & Documentation**
  - Write `work/notes/PERF_STE.md` comparing stock vs enhanced `v1.0` and update `README.md`.
