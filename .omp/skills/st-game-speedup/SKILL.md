---
name: st-game-speedup
description: Method for speeding up and modernising a closed-source Atari ST game by RAM patching, learned on Midwinter 2. Covers phase plan, benchmarks, renderer profiling and auditing, fixed-timestep decoupling of game speed from frame rate, direct controls, cockpit/occlusion culling, static-frame skip, gates and packaging. Use when starting or planning work on a new game in gamebench/games/.
---

# Speeding up an Atari ST game (method)

Reference project: `games/done/midwinter2`. Its `PLAN.md` holds phases P0–P7 and its `work/notes/*.md` hold the evidence. The user's standing preferences are below.

## User preferences (carry over unless told otherwise)
- **Target:** a 1 MB 8 MHz STE. Nothing may break on ST, Mega ST, Mega STE, TT or Falcon. Test 4 MB too.
- **Pixel-identical by default.** Visual tradeoffs need before/after screenshots and explicit approval.
- **Keep dithered fills:** they make the landscape readable.
- **Game speed must not depend on CPU speed.** Fixed real-time logic rate.
- **Direct controls.** Joystick and keys turn at a constant rate while held and stop on release. The mouse turns by its motion and stops when it stops. No "yoke" (input → persistent rate).
- **Deliverables:**
  - patched copies, never the originals modified;
  - a patch tool that verifies original bytes;
  - zips: HD folder plus a floppy set. **Ship both by default:** a floppy version is mandatory (most ST owners have no hard disk) and an HD version is expected too (essential on Mega STE/TT). Drop one only for a very good, stated reason. If the base release is HD-only, build the floppy set from a floppy release of the same game; if it is floppy-only, build an HD version (file loads) as well;
  - `play.sh`-style launcher scripts.
  - **Release credit (mandatory):** every release shows a version and credit line, e.g. `v1.2 enhanced by dad_prg`, on a startup screen, so archivists can't mistake it for the original release. The user picks the screen and placement per game. Keep the version in one place per game (patch source or build config); it must appear in the README/PATCHES.TXT and zip names too.
  - **Amiga-derived assets (sound banks, samples) are part of the release, not an add-on** (user decision, Hunter and Midwinter 2):
    - **Where they live:** built at package time from the user's own Amiga disk image in `games/<g>/alt/amiga/` (md5-checked), and shipped inside the release zips (HD: a file in `FILES\`; floppy: spare track-sides). They are NEVER stored in git; `build/`, `alt/` and `*.wav` stay git-ignored.
    - **Packaging must fail loudly** when the Amiga disk is missing (`package.sh` aborts with a message), so a release can never silently ship without its audio under the same name.
    - **Plain builds for others:** a developer without the Amiga disk gets the original sound (YM) from `<tool> build` with one warning line; an explicit `--only` of the audio patches without the bank is refused.
    - **Machines:** STE-class only (68000 with the DMA sound chip); ST, Mega ST, TT and Falcon keep the YM unless the game's own notes prove DMA there.
    - **Docs:** PATCHES.TXT/FLOPPY.TXT say the samples come from the Amiga release; the copyright exposure of public zips is the user's call and was accepted for Hunter and Midwinter 2.

## Phases
1. **Harness and benchmarks.**
   - Run the game in Hatari and learn its navigation. Record it as a `boot_to_game()` subclass with reference crops and game-state checks.
   - Make in-game snapshots at 1 MB: standing, moving, turning, plus a busy scene.
   - Record baseline fps, a profile, and world speed at 8 MHz vs 16 MHz.
2. **Reverse-engineer, in parallel and read-only.** Cover the frame loop and flip, the hot functions (one agent each), simulation timing (per-frame or per-VBL), the input pipeline, and the loader/patch delivery. Notes go in `work/notes/`, with evidence or `[INFERENCE]`.
3. **Patch tool.** Copy MW2's `tools/mw2patch.py` design and re-derive the per-game offsets: the trampoline at PP's patcher tail, the load hook, the payload, HAGA file patches, a floppy build, and `verify`/`build`/`live`.
4. **Timing.**
   - Option A: a fixed logic tick from a free-running VBL clock. Wait when ahead; skip renders when behind (clamped); resync after gaps.
   - Then partial B: the player steps at 25 Hz with 1/5 increments, using exact remainder accumulators, and the world stays at the base tick.
   - Prove group-end state equality against A.
5. **Display.** Profile, then attack the hot spots. Rules of thumb from MW2:
   - The profile is flat. Gains come from many 1–4% items plus waste removal.
   - Cull polygons hidden under an opaque cockpit (exact per-row mask).
   - Skip cells or objects that provably emit nothing.
   - Skip the 3D render when its inputs are unchanged for 2 frames (double buffer): about 5× when standing.
   - The STE blitter did NOT help (`movem` matches it; spans are short).
6. **Controls:** decode the IKBD handler, find the accumulators and the consumer, and replace them at the consumer with direct control, scaled per tick.
7. **Regression:** cover every machine/TOS/RAM size, save/load, campaign or data-disk creation, joystick and keyboard modes.

## Gates (every patch)
- `verify`: the original bytes match.
- An A/B pixel gate on snapshots, run before the timing patches, comparing visible bytes only: `--flips 10/40` on standing, moving and turning snapshots.
- Cycles per frame, before and after (`profile`).
- A cold boot of the full default build at 1 MB and 4 MB, reaching gameplay with the marker set.
- A world-rate equality check for timing patches.
- **PSG gate (mandatory for any patch that replaces, skips or hooks a sound routine, or writes `$ff8800/02`):** cold-boot the release build on every machine where the patch is active, with emulated sound ON and the floppy set in `--disk-a` (not a GEMDOS folder), through boot + one disk access/swap, using `Hatari(..., sound=True, trace_psg=True, strict=True)` and `h.psg_check()` (st-hatari-harness, "Hatari leniencies"). It must PASS in the strict build AND show no `PSGCHECK` violation in the trace. When fixing a PSG bug also run the previous release as a negative control (it must FAIL).

## Sound hooks: real-hardware rules (Midwinter 2 v1.5/v1.6 shipped with "music plays, no disk activity" on every real STE/Mega STE; Hatari passed every gate)
PSG reg 7 bit 6/7 = I/O port A/B direction (1 = output). Port A (reg 14) carries the floppy drive-select (bits 1-2) and side (bit 0) lines; with bit 6 = 0 no drive is ever selected. Hatari 2.6.1 does not model this.
- **Never lose reg 7 bits 6/7.** If a patch skips or replaces the game's YM tick or sound init, find what the original wrote to reg 7 (usually `$f8`/`$dc`.. = bits 6+7 set every tick) and keep doing it: write reg 7 as an ABSOLUTE value with bits 6+7 set (`$ff`, or `$c0 | mask`), never rely on a read-back or on TOS's power-on value. The game's own sound init may write 0 there; a skipped YM tick then leaves port A an input for good.
- **Redirecting the YM operands to a scratch long, or a "silence" routine, is also a replacement:** a silence routine writes reg 7 absolutely, not `read | $3f`.
- **Never break the floppy driver's reg 14 accesses:** its select/RMW/write has no lock. Any other select or write of the PSG between the driver's select and its data write (an interrupt-side `move.b` pair) sends the data to the wrong register. Make every select+write pair a patch adds ONE `movep.w`, or run it with interrupts masked (`sr` `$2700`), and keep ISR code off reg 14/15.
- **Falcon:** no `$ff8804/06` mirror writes (`movep.l` to the YM bus-errors when `$ff8007` bit 5 is set); two `movep.w` to `$ff8800/02` do the same job (`fal_ym`, `pop_fal_ym`, `pop2_fal_ym`) and leave reg 7/14 alone.
- **No emulator gate shows a direction fault:** the strict Hatari (`tools/hatari-strict/`) and `tools/psgcheck.py` are the gates; a real floppy test by the user is the last word on any sound-tick patch.

## Release checklist (before any zip goes to the user)
- **Real-hardware-only risks:** list, per patch, what Hatari does NOT model for the hardware it touches (YM port direction, FDC/drive mechanics, DMA/blitter bus timing, 68000 prefetch/cache, Falcon bus decoding) and how each was covered (strict build, trace check, static proof, or "untested: ask the user"). Put the list in the release notes; an uncovered risk is stated plainly.
- The PSG gate above (when any sound/PSG patch is in), the version string in every place, floppy AND HD builds present, Amiga bank present.

## Traps from MW2
- **A zero-patch build is not pristine.** It still contains your staging code. The 4 MB hang was misattributed because of this.
- **Agents' "dead code" or "validated" claims were wrong more than once.** Re-run a live check before building on one.
- **Long debugger lines truncate silently.** Patch-tool site tables and payload size have limits; check build errors.
- **`/tmp` is RAM.** Never copy whole projects per emulator run.

## Machine checklist (every game; learned on Powermonger and Populous)
- **Start with `tools/hwscan.py`** on a dump of every program (game, title/demo) and on PP's resident code: it lists YM mirrors, sync checks, blitter, DMA sound, joypad, cache, TT/Falcon registers, MFP/ACIA and vector writes, with a risk note each.
- **Falcon: YM register mirrors bus-error.** Sample players often write `$ff8800/02/04/06` with `movep.l d1,-$7800(a0)`; `$ff8804` and `$ff8806` crash a Falcon. Scan both programs for these and patch them Falcon-only (`fal_ym`, `pop_fal_ym`).
- **TT/Falcon load Pexec'd programs at a different base**: relocate patches (see pp-haga-conversions).
- **A plain ST and the TT have no blitter** (a Mega ST normally does); **only the STE and Falcon have the enhanced joystick ports** (a Mega STE reads its DIP switches at `$ff9200`). Probe safely (cookie `_MCH`, or a bus-error-guarded read) and keep a CPU path.
- **60 Hz**: some games refuse it or crash (Populous 2 checks `$ff820a` and draws garbage when forced). Test a 60 Hz STE (TOS 2.06 US) and the TT.
- **Blitter HOG mode starves the IKBD ACIA**: long bursts lose mouse bytes, the parser reads garbage packets, and the game can bus-error. Keep bursts short (about 1,200 cycles) and add the position clamp (Powermonger `buserr.md`, Populous 2 `pop2_clamp`).
- **Blitter is a trap on Mega STE / 030 machines**: on Mega STE every blitter bus request clears the whole 16 KB external cache and adds 8-cycle arbitration (vs 4), so small chunked blits still leave the cache cold; on TT/Falcon the 68030 I+D caches are not hardware-flushed, so a blitter pass needs a software cache flush before the CPU reads the result. Use the blitter only where measured on 8 MHz ST/STE; keep a CPU path, and measure Mega STE with the user's cache/16 MHz setting (see st-prerelease-check I).

## Estimating gains
- **A hot-path share is not the gain.** Populous 2's sprite blit was 10% of a frame; the exact blitter port saved 4%, because the game's own front end stays and exact checks cost cycles. Promise measured numbers only.
- **Check a study's model against the real routine** before designing on it (trace the routine's real outputs; Populous's land-score claim held, but only the trace proved it).
- **Prefer a stateless rewrite to a cache** when a cache needs many invalidation hooks: Populous's inlined land score took 27 of 33 points with no state, while the cache needed hooks on 41 store sites for 4 more points.
