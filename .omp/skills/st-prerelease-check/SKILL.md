---
name: st-prerelease-check
description: Pre-release real-hardware verification checklist and failure-mode guide for Atari ST/STE/Mega STE/TT/Falcon game releases (HD, VHD, Floppy). Captures all lessons learned on real 4 MB STE (TOS 1.62), Falcon 030 (TOS 4.02, 14 MB), TT (68030), ACSI2STM + HDDRIVER, Lotharek HFE, and MiSTer hardware. Use before packaging or cutting any release under gamebench/games/.
---

# Atari ST / STE / TT / Falcon Pre-Release Check (Real-Hardware Safe)

Emulators (Hatari GEMDOS drive, fast-boot, zeroed RAM) hide timing, memory-map, TOS-boot, video-mode, crossbar, cache, and disk-driver bugs that immediately surface on real hardware (stock 4 MB STE with TOS 1.62, Falcon 030 with TOS 4.02, TT 030, ACSI2STM + Peter Putnik's HDDRIVER, Lotharek HFE, DOS Makedisk, MiSTer). Run through this checklist before cutting any HD, VHD, or floppy release.

## 1. Mandatory Pre-Release Verification Matrix

Test every release on **4 MB STE (TOS 1.62)**—and where applicable **1 MB STE (TOS 1.62)**, **4 MB Mega STE (TOS 2.06)**, and **14 MB Falcon 030 (TOS 4.02)**—using Hatari without shortcuts:

1. **Standalone ACSI VHD cold boot** (catches real HDDRIVER + TOS memory map + ACSI read speed issues):
   ```bash
   hatari --machine ste -s 4 --tos tos/TOS_1_62.img \
     --gemdos-drive skip --acsi 0=<game>.vhd --fast-boot no
   ```
2. **GEM Desktop launch** (not just `C:\AUTO\` or Hatari's GEMDOS `C:`): double-clicking the executable from a subfolder (e.g. `C:\POWERMONGER\AUTO\WAR.PRG`) exercises `RHI` ≈ 75–120 KB and non-root `Dgetpath()`.
3. **Dirty/non-zero RAM**: never assume RAM outside the loaded binary or `< $0400` is zero (MiSTer, warm resets, real DRAM power-on).
4. **Floppy gate**: run `python3 tools/check_floppy.py <floppy.zip>` (see `.omp/skills/st-floppy-packaging/SKILL.md`).
5. **Falcon 030 (TOS 4.02, 14 MB)** (`--machine falcon -s 14 --tos tos/TOS_4_02.img`):
   - Verify automatic ST-Low compatibility mode on VGA and RGB (`--trace videl,xbios`).
   - Verify Falcon DMA sound crossbar initialization (`--trace crossbar` shows `$ff8930 = $0001`, `$ff8937 = $03`).
   - Verify no 68030 exception-frame crashes (4 bombs / address errors) or stale instruction-cache crashes.

---

## 2. Real-Hardware Failure Modes & Checks

### A. Uninitialized Low RAM (`$0380..$03FF`) & Junk RAM
- **TOS 1.62 cold boot** starts clearing RAM at **`$0400`** (`$e0019e: movea.l #$400, a0`), leaving `$0380..$03FF` uninitialized (random power-on DRAM on real hardware, or post-crash dump on warm reset).
- *Lesson (`nebulus` v1.2)*: PP's Gamex `START.TOS` installs a `$0200` IKBD hook that tests `$03fe.l`. Non-zero `$03fe` routed the first IKBD byte into the VBL handler (`rte` popped an unaligned `$xx0003` frame → **3-bomb Address Error** or title-screen garbage).
- *Lesson (`nebulus` MiSTer)*: Uninitialized patch state cells (`RS`, trainer flags, fire latches) caused the level editor to open by itself at boot.
- **Check**:
  - Clear `$03fe.w` unconditionally in stage-2 init on any Gamex `START.TOS` build.
  - Zero every patch state cell (`clear` table / `; data:` span) unconditionally at init—never rely on `.bss` or dead-gap RAM being zero.

### B. Blitter HOG Mode vs. MC6850 IKBD ACIA Overruns
- At 7,812.5 baud, the IKBD ACIA receives 1 byte every **1.28 ms** (**10,240 cycles** on an 8 MHz 68000) with only a **1-byte** receive buffer.
- In **HOG mode (`$C0`)**, the STE Blitter holds the bus 100%, blocking the CPU from servicing the level-6 `$118` IKBD interrupt.
- *Lesson (`moonshine-racers` v1.4.2)*: A single HOG blit exceeding ~10,000 cycles dropped IKBD joystick packet headers/bytes, causing the game to latch `$FF` (Fire + Right) → random low-gear drops and hard right-steering.
- **Check**: Keep every individual Blitter HOG (`$C0`) pass **≤ ~4,000–5,000 cycles (≤ 0.5 ms)** (e.g. chunked 4–8 row passes, or use non-HOG `$80` shared bus mode).

### C. PP HAGA 4 MB Whole-Image Cache (`HAGA+$3228`)
- HAGA's `4 MB` branch at `HAGA+$3228` (`60 2a`, `bra.b +$2a`) forces **200 KB chunked reads** instead of PP's whole-image RAM cache, causing 15–20 second ACSI pauses and digital-music stutters on real ACSI2STM / SD hard disks.
- *Lessons (`moonshine-racers`, `midwinter`, `midwinter2`, `populous`, `kick-off-2`)*: **Do not put the 68000 cache at `$300100`** — large resident ACSI/TOS/ACC drivers (~200 KB+ on real ACSI2STM hardware) push HAGA's relocated loader (`$a6`, e.g. `D15RH.FIC`) or TOS snapshot (`$9c`, `~$3C1000`) down into `$300100+image_size`, causing static white screens, bombs, or resets. **Do not change `HAGA+$3232` either** — on 14 MB Falcon 030, changing `$3232` to `$280100` shifted `MS1`/`MS2`/`MWA` reads to `$480100` (`+$200000`) and crashed `moonshine-racers` at `PC=$3e2a`. Instead, replace the 10-byte **68000-only** branch at `HAGA+$3228..$3231` (`2412b3c26f0a24896006`) with `move.l #$280100,(a2); bra.b $3238; nop` (`24bc0028010060084e71`), leaving `HAGA+$3232` at PP's original `$300100` for 68020+ TT/Falcon.
- **Check**: On 4 MB HAGA games (unless intentionally clamped to 2 MB like `player-manager`), verify `HAGA+$3228` = `24bc0028010060084e71`, `HAGA+$3232` = `24bc00300100`, confirm `Fread` to `0x280100` on 4 MB STE (including with a `256 KB` `Ptermres` TSR on TOS 1.62), and confirm `Fread` to `0x300100` on Falcon 030.

### D. TOS Low-RAM Swapping & GEM Desktop `AUTO\` Launch
- Games that overwrite low RAM (`$8..BP+$100`) and swap TOS back for GEMDOS calls must size and place their swap buffer for **both** `AUTO\` boot (~43 KB) and **GEM Desktop** launch (~78–110 KB).
- *Lesson (`powermonger` v1.2/v1.3)*: `$dd000..$f6000` (100 KB max) overflowed on Desktop launch (`"cannot swap the low RAM of TOS"`). Moving the swap buffer to `$180000` (255 KB max) on `phystop >= $200000` fixed Desktop launch.
- *Lesson (`powermonger` v1.3)*: When `WAR.PRG` sits in `POWERMONGER\AUTO\WAR.PRG` and `DATA\` sits in `POWERMONGER\`, double-clicking `WAR.PRG` from Desktop sets `Dgetpath()` to `\POWERMONGER\AUTO\`, so `DATA\SPRITE40.DAT` failed to open and pressing Space reset the machine.
- **Check**: On `AUTO\`-folder HD builds, test launching from Desktop inside `AUTO\` as well as cold-booting from root `C:\AUTO\`, stripping trailing `\AUTO\` in `hd_uinit` if needed.

### E. Triple Buffering Pitfalls (Menus, Transient Text, Mouse Pointer)
- **Menu flicker**: Only enable triple buffering in the in-game play loop (`TPLAY` gate), never on 2-buffer menus or static backdrops (*lesson: `populous-2` v1.1* main menu).
- **Stale/flickering HUD or sector text**: When the game draws transient text/banners directly into the 3D window or shared HUD buffer, invalidate all 3 buffers' dirty/skip-render caches (*lesson: `midwinter2` v1.7* `"1 January"` / `"Mercy"` banner).
- **Software mouse pointer**:
  - Never skip pointer redraw (`$a65c`) just because `(X, Y)` didn't move—triple buffering rotates 3 pages, so the newly shown page needs its pointer state updated (*lesson: `hunter` v1.4* block over player).
  - Always clamp pointer `(X, Y)` to `[0, maxX/maxY]` every VBL even when mouse delta `(PX, PY)` is `0`, so mode/screen transitions update out-of-bounds coordinates immediately before the first mouse move (*lesson: `hunter` v1.4.1*).

### F. Blitter `hscr == 0` vs. `hscr != 0` (NFSR) Right-Edge `SRC_YINC`
- When barrel-shifting / NFSR blits (`hscr != 0`) share code with `hscr == 0` and clamp `XCOUNT` at the right screen edge (`max_c == 19`), verify `SRC_YINC` for **both** paths independently.
- *Lesson (`kick-off-2` v1.0 & `player-manager` v1.5)*: For `max_c == 19`, `XCOUNT = w_src = w_buf - 1` (1 word narrower), so `SRC_YINC` must be `4` (skipping the trailing pad word) even when `hscr == 0`; using `2` sheared the Away Score diagonally by 16 px/scanline during the stationary run-out camera.

### G. Falcon 030 DMA Sound Crossbar (`$ff8930`–`$ff893a`, Replacing `FPATCH.PRG`) & Sample Lengths
- **TOS 4.00–4.04** cold boot leaves `$ff8930.w = $0010` (DMAPLAY handshake enabled), silently stalling STE DMA playback unless `FPATCH.PRG` is run.
- *Lessons (`powermonger` v1.3.2, `powermonger-ww1` v1.0.1, `flood` v1.1.1, `populous` v1.1.2, `populous-2` v1.1.2, `hunter` v1.4.2)*: Every DMA sound init must run a bus-error-guarded Falcon crossbar setup (`tst.w $ffff8930.w` → `$0001 -> $ffff8930.w`, `clr.w $ffff8932.w`, `clr.w $ffff8934.w`, `clr.b $ffff8936.w`, `move.b #$03,$ffff8937.w`, `clr.w $ffff893a.w`, `clr.b $ffff8920.w`).
- *Lesson (`populous` v1.1.2)*: Never treat 16-bit DMA sample lengths as signed (`ext.l` + `ble` skipped >32 KB Earthquake samples without clearing the DMA busy flag, freezing gameplay); mask with `andi.l #$ffff,d1` and always clear busy flags before early exits.

### H. Falcon 030 VIDEL ST-Low Compatibility Mode & VBL Latching
- Games that assume ST-Low without setting VIDEL crash or display garbage on Falcon VGA/RGB unless the user manually switches desktop video mode.
- *Lessons (`moonshine-racers` v1.4.4, `populous-2` v1.1.2)*: Before HAGA/loader kills TOS, check `_VDO == $00030000` via `Supexec`, read `VsetMode(-1)`, compute `(mode & $0030) | $0082 | (VGA ? $0100 : 0)`, and call `VsetScreen(-1, -1, 3, d0)`.
- **VIDEL vs. TT video-base latching**: Real Falcon VIDEL latches `$ff8201/$8203` at VBL (like ST/STE), unlike TT. Restrict TT mid-frame pointer-erase workarounds to TT only (*lesson: `populous` v1.1.2* cursor flicker on real Falcon).

### I. 68010+/68020/68030 Stack Frames & Cache Coherency (Mega STE, TT & Falcon)
- **8-byte vs. 6-byte exception frames**: Any hook synthesizing a stack frame for `rte` must check `_longframe` (`tst.w $59e.w`) and push a format-0 word (`clr.w -(a7)`) on 68010+ before `PC` and `SR` (*lesson: `nebulus` v1.2.2* 4-bomb crash on intro screen).
- **Cookie-free cache flush**: Always flush I+D caches after patching/modifying code (`movec cacr,d0` / `cpusha bc` under temporary `$10`/`$2c` traps, `ori.w #$0808,d0 / movec d0,cacr` on 020/030). Never walk `$5a0.w` after the game owns RAM (*lessons: `nebulus` v1.2.2, `populous-2` v1.1.2, `hunter` v1.4.2*).
- **Mega STE external cache (68000, 16 KB)**: 8192 x 16-bit word lines, controlled by the user's CPX via `$ff8e21` (bit 0 = cache enable, bit 1 = CPU 8/16 MHz [Hatari `src/m68000.c`]; TOS 2.06 does not touch it, so never assume cache on or 16 MHz). Hardware clears the *entire* cache on any BGACK bus-master grant (ACSI/FDC/DMA sound/Blitter), BERR, reset, and cache disable — transparent to software; disabling (or provoking a bus error) is the only software flush. Consequences: every blitter bus request also costs 8-cycle arbitration (vs 4) and leaves the cache cold; DMA bursts do the same; without the cache, 16 MHz is barely faster than 8 MHz because ST-RAM is 8 MHz. Do not add blitter passes for Mega STE speed; measure with cache + 16 MHz enabled and with cache off.
- **TT030 / Falcon 030 (68030)**: on-chip 256-byte I-cache + 256-byte D-cache; cache state is user-controlled (Desktop/CPX), so never assume it is on or off. Hardware does **not** invalidate them on DMA/blitter: TOS 3.06+/4.x flush in software around TOS DMA calls, and any patch doing DMA itself or writing memory the CPU later reads/executes must flush I+D (above). A blitter/DMA write into cached RAM is stale until flushed.
- **Hatari gap**: Hatari flushes the Mega STE cache on blitter bus request, FDC DMA, HDC/ACSI DMA, BERR, reset and cache disable, but **not on DMA sound** (`src/dmaSnd.c`) [source]; 68030 I/D caches flush only where Hatari/TOS calls `M68000_Flush_*_Cache` or CACR. Cache/DMA/blitter timing wins seen in Hatari are not guaranteed on real hardware.

### J. Floppy Packaging, YM2149 Port A, & Release Hygiene
- **Floppy**: Always run `python3 tools/check_floppy.py <floppy.zip>` (80 tracks max, valid BPB / `(spt * nsides) & 0xFFFF != 0`, distinct `$08..$0A` TOS serials, uncompressed `.msa` + `WRITING_DISKS.TXT`).
- **YM2149 Port A (`$ff8800/$ff8802` reg 14)**: Never clobber bits 0–2 (drive A/B/side select) or hardcode `$ff`/`$00` during floppy I/O; verify with `trace_psg=True` (`tools/psgcheck.py`).
- **Standalone VHD**: Always rebuild `python3 tools/make_game_vhds.py <slug>` and cold-boot in Hatari with `--gemdos-drive skip --acsi 0=<game>.vhd`.
- **Run scripts (`tools/run*.sh`)**: Verify the standard Hatari launcher suite exists and is executable (`run.sh`, `run_st.sh`, `run_ste.sh`, `run_megaste.sh`, `run_tt.sh`, `run_falcon.sh`, `run_orig.sh`, `run_vhd.sh`, and `run_floppy.sh` where applicable), using `${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}` with fallback to `command -v hatari`. Pass `bash -n` and `HATARI=echo` dry-runs for every launcher.
- **Version consistency**: When bumping a release version, update **every** version source (`*_credit.s` / `VERSION`, `package.sh`, `mkfloppy.py`, `tools/make_game_vhds.py`, `README*.TXT`) and keep the discreet `enhanced by dad_prg vX.Y` title-screen credit.
