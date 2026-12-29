# Black Lamp — Enhancement Plan (`v1.0` + `v2.0`)

Target: **1 MB 8 MHz STE (TOS 1.62, PAL 50 Hz)** with auto-50 fps fast-CPU support (**16 MHz STE**, **Mega STE**, **Falcon 030**) and clean fallback on plain **STfm** and **TT**.

## `v1.0` (Complete)
- [x] **Phase 0 — Scaffold, Loader & Baseline Check**: `FILES/BLSTE.BIN` @ `$0bd000`, `RUNME.TOS` GEMDOS loader stub, `BLAL.FIC` C3 round-trip verification.
- [x] **Phase 1 — Decoupled 25 fps + `320×160` Widescreen + STE Corkscrew HScroll & Blitter**: `300 Hz` VBL accumulator, 2-split Timer B, dirty-rect background restore, precomputed mask/flip sprite cache.
- [x] **Phase 2 — 4-Channel Stereo STE DMA Audio (`FILES/BLAUD.BIN` @ `$0cf800`)**: Fred Gray medieval wavetables + clip-free PCM SFX (`12.5 kHz` title / `6.25 kHz` gameplay), `0` YM2149 writes on STE, YM fallback on STfm.
- [x] **Phase 3 — Report & Documentation**: `work/notes/PERF_STE.md` & `README.md`.

## `v2.0` (Complete — 5/5 Automated Checks Passing)
- [x] **Kill the 34-VBL doorway room-load hitch (`$00b43a`)**: Non-HOG (`$80`) STE Blitter 9-blit tile-stamp (`OP=3` copy for plane 0 mask + `OP=7` OR + `OP=4` clear), removing redundant mask-clear pass and fixing `d0` clobber (`16` VBLs on outdoor `$06`, `43` VBLs on triple-wide `1,488 px` `$02`).
- [x] **Amiga ADF audit**: Verified Firebird Amiga Black Lamp has NO PCM samples (same 3-voice chiptune sequencer on a single 16-byte pulse wave); extracted all 3 authentic 12-bit palettes (`$4db08`, `$4b390`, `$01232`).
- [x] **Tim Follin C64 soundtrack (`tools/build_c64_audio.py` -> `FILES/BLC64.BIN` @ `$0e5400`)**: Decrunched `alt/c64/black lamp.d64`, captured Title (`sec=25`) & active 3-voice In-Game (`sec=5`) tunes via deterministic 6502 emulator + MOS 6581/8580 ADSR follower, reused `BLAUD.BIN` wave 1 for triangle voices (`11,636 / 11,776 B`), wired live **`[M]`** toggle between Fred Gray & Tim Follin.
- [x] **12-bit Amiga Palette + Outdoor Sky Copper Gradient**: Added `JT_PALETTE` (`$000ad4`) + 6-band Timer B sky gradient (`ste_tb_sky`) on color 2 (`$ffff8244.w`), restoring Amiga `$779` (`$0bbc`) at the horizon.
- [x] **MFP Timer B `IPRA` DE-Edge Lock**: Replaced `$ff8209` busy-wait with 1-line `MFP_IPRA` DE-edge lock + preloaded Shifter registers, eliminating the 16 MHz Mega STE 64-px clip and giving `0` midline / `0` late `video_ste` writes on 8 MHz STE, 16 MHz STE, and 16 MHz Mega STE (60 Hz).
- [x] **Auto 50 fps Fast-CPU Mode + `[V]` Toggle + Mega STE & Falcon 030 Support**: Saved `_MCH` into `hdr_flags` (`$0bd006`) inside `RUNME.TOS` before `BLAL.FIC` overwrites `$5a0.w`; Falcon 030 VIDEL ST-Low init, `$ffff8007 |= $05` (16 MHz CPU + Blitter), DMA crossbar (`$ff8930=$0001`), cookie-free `cflush_030`, `ste_present=0` (`50.00 fps` locked); Mega STE `$ff8e21=$03` (`58.81 fps` @ 60 Hz); 16 MHz STE VBL-gated `probe_fast_cpu` (`50.00 fps`, `0.0%` parity).
- [x] **JagPad (`$ffff9200`/`$ffff9202`)**: Bus-error-safe probe with separate Jump (`B`/`C`) vs Throw (`A`), Pause, and Option (music toggle).
- [x] **Pause Castle Minimap (`[P]` / `[Help]` / JagPad Pause)**: 16×16 visited-room grid, 20 lamp-rack rooms, blinking current room, 3×3 live 9-lamp rack, and `[M]` / `[V]` quick toggles.
- [x] **40.75 KB Sprite Cache Restoration**: Reallocated `CACHE_ARENA` to `$0db100..$0e53ff` (`41,728 B`, 128-slot open-addressing hash table) strictly inside `$0bc550..$0e86df` 1 MB zero-RAM gap; restored `rept 5` DMA unrolling (`BLSTE.BIN = 12,220 / 12,288 B`).

## Remaining Before Promotion / Release (`acceptance` open)
- [ ] Manual multi-room playability walkthrough & listening check (Fred Gray + Tim Follin C64 transitions).
- [ ] Standalone auto-booting `.vhd` build (`tools/make_game_vhds.py black-lamp`) & Hatari cold-boot verification.
- [ ] Pre-release real-hardware checklist (`.omp/skills/st-prerelease-check/SKILL.md`), including real STE / Mega STE / Falcon 030 / JagPad testing.
