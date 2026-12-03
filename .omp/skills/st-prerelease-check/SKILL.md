---
name: st-prerelease-check
description: Pre-release real-hardware verification checklist and failure-mode guide for Atari ST/STE/Mega STE game releases (HD, VHD, Floppy). Captures all lessons learned on real 4 MB STE (TOS 1.62), ACSI2STM + HDDRIVER, Lotharek HFE, and MiSTer hardware. Use before packaging or cutting any release under gamebench/games/.
---

# Atari ST/STE Pre-Release Check (Real-Hardware Safe)

Emulators (Hatari GEMDOS drive, fast-boot, zeroed RAM) hide timing, memory-map, TOS-boot, and disk-driver bugs that immediately surface on real hardware (stock 4 MB STE with TOS 1.62, ACSI2STM + Peter Putnik's HDDRIVER, Lotharek HFE, DOS Makedisk, MiSTer). Run through this checklist before cutting any HD, VHD, or floppy release.

## 1. Mandatory Pre-Release Verification Matrix

Test every release on **4 MB STE (TOS 1.62)**—and where applicable **1 MB STE (TOS 1.62)** and **4 MB Mega STE (TOS 2.06)**—using Hatari without shortcuts:

1. **Standalone ACSI VHD cold boot** (catches real HDDRIVER + TOS memory map + ACSI read speed issues):
   ```bash
   hatari --machine ste -s 4 --tos tos/TOS_1_62.img \
     --gemdos-drive skip --acsi 0=<game>.vhd --fast-boot no
   ```
2. **GEM Desktop launch** (not just `C:\AUTO\` or Hatari's GEMDOS `C:`): double-clicking the executable from a subfolder (e.g. `C:\POWERMONGER\AUTO\WAR.PRG`) exercises `RHI` ≈ 75–120 KB and non-root `Dgetpath()`.
3. **Dirty/non-zero RAM**: never assume RAM outside the loaded binary or `< $0400` is zero (MiSTer, warm resets, real DRAM power-on).
4. **Floppy gate**: run `python3 tools/check_floppy.py <floppy.zip>` (see `.omp/skills/st-floppy-packaging/SKILL.md`).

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
- HAGA's `4 MB` branch at `HAGA+$3228` (`60 2a`, `bra.b +$2a`) forces **200 KB chunked reads** instead of PP's `$300100` whole-image RAM cache (`60 08`, `bra.b +$08`), causing 15–20 second ACSI pauses and digital-music stutters on real ACSI2STM / SD hard disks.
- *Lessons (`moonshine-racers`, `midwinter`, `midwinter2`, `populous`, `kick-off-2`)*: Switching `HAGA+$3228` to `60 08` loads the whole disk image once into `$300100..$3BC900` (verified clear of `$B0000–$E2BFF` payloads, `$100000–$1C7FFF` himem, and HAGA's `$3D89B4`/`$3CD8BC` TOS snapshot).
- **Check**: On 4 MB HAGA games (unless intentionally clamped to 2 MB like `player-manager`), verify `HAGA+$3228` = `60 08` and confirm `Fread` to `0x300100` in `--trace gemdos`.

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

### G. Floppy Packaging, YM2149 Port A, & Release Hygiene
- **Floppy**: Always run `python3 tools/check_floppy.py <floppy.zip>` (80 tracks max, valid BPB / `(spt * nsides) & 0xFFFF != 0`, distinct `$08..$0A` TOS serials, uncompressed `.msa` + `WRITING_DISKS.TXT`).
- **YM2149 Port A (`$ff8800/$ff8802` reg 14)**: Never clobber bits 0–2 (drive A/B/side select) or hardcode `$ff`/`$00` during floppy I/O; verify with `trace_psg=True` (`tools/psgcheck.py`).
- **Standalone VHD**: Always rebuild `python3 tools/make_game_vhds.py <slug>` and cold-boot in Hatari with `--gemdos-drive skip --acsi 0=<game>.vhd`.
- **Version consistency**: When bumping a release version, update **every** version source (`*_credit.s` / `VERSION`, `package.sh`, `mkfloppy.py`, `tools/make_game_vhds.py`, `README*.TXT`) and keep the discreet `enhanced by dad_prg vX.Y` title-screen credit.
