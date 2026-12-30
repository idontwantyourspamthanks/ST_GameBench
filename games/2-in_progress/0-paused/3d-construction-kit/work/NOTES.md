# Reverse Engineering Notes & Application Challenges — 3D Construction Kit v1.20

## 1. Binary & Disk Inventory

- **Primary base:** `originals/3D Construction Kit, The v1.20 (1991)(Domark)(M4)[a].st` (755,712 B, MD5 `92969b0ef2506c7b902c448d2b04da5e`).
  - Tracks 80–81 (bytes past 737,280) are zero-padded.
  - `fat[0] = 0xf7` while BPB `media = 0xf9` causes `mtools` (`mdir`/`mcopy`) to reject it; extracted via direct FAT12 parsing in [tools/extract_original.py](../tools/extract_original.py).
  - Unpacked standard TOS executables: `3DKIT.PRG` (244,378 B, `text=236,380`, `data=0`, `bss=0`), `RUNNER` (86,153 B, `text=82,944`, `data=0`, `bss=0`).
  - **Quirk:** Hatari logs `WARN : Relocation table of '3DKIT.PRG' is not terminated!` (same for `RUNNER`), though TOS 1.04 / 1.62 / 2.06 all relocate and run it cleanly. Keep this in mind when building patched executables (properly null-terminate the reloc table if re-emitting).
- **Reference image:** `originals/3D Construction Kit, The (1991)(Domark)(M4)[cr Replicants - ST Amigos][b].st` (737,280 B, MD5 `c00d5f776b87e78698df5e18e524a1c8`) — older v1.10 crack, Pack-Ice packed `AUTO/3DKIT.PRG`, `[b]` bad dump. `RUNNER` and all `DATA/`, `OBJECTS/`, `BORDERS/`, `SAMPLES.BNK`, and `UTILS/` files are byte-identical to v1.20.
- **Copy protection:** None detected. Zero `Floprd`/FDC/manual-lookup checks; all 3 real `trap #14` calls in both `3DKIT.PRG` and `RUNNER` are XBIOS #37 (`Vsync`); zero `trap #2` (AES/VDI) calls.
- **`AUTO/START.PRG`:** 675 B startup stub that hardcodes `A:\3DKIT.PRG`; bypassed when launching `C:\3DKIT.PRG` directly.
- **`README.KIT` note:** Documents `-lUK` / `-lFR` / `-lD` / `-lI` command-line flag to bypass the startup language selector.

## 2. `hwscan.py` Hardware Compatibility Summary

Full reports: `work/hwscan_3dkit.txt`, `work/hwscan_runner.txt`, `work/hwscan_join.txt`.

| Binary | Lines | `crit` | `warn` | Notes |
|---|---:|---:|---:|---|
| `3DKIT.PRG` | 214 | **0** | MFP_IRQ (38+6), MFP_TIMER (23), VECTOR (15) | Very hardware-clean! No YM mirrors `$ff8804/06`, no Blitter, no DMA sound, no cache/030 tricks, no `$ff820a` sync force. |
| `RUNNER` | 205 | **0** | MFP_IRQ (35+4), MFP_TIMER (23), VECTOR (14) | Same engine core as `3DKIT.PRG`. |
| `UTILS/JOIN.TTP` | 0 | **0** | 0 | Pure GEMDOS file concatenator (`JOIN Source1+Source2[+...] Dest`). |

- **YM2149 safety note:** `3DKIT.PRG` sound init at `$0325e4` writes `move.w #$7f8, d0; movep.w d0, $0(a0)` — reg 7 = `$F8` (Port A/B direction bits 6+7 BOTH set as output). Timer A (`$032614`) only writes volume regs 8, 9, and 10 (`movep.w` for 8/9, `move.b` pair under `sr=$2500` for 10) and never touches reg 7 or 14.

## 3. Standalone `RUNNER` & `FILE -> MAKE` Packaging Format (Confirmed Live)

From disassembly of `3DKIT.PRG` `FILE -> MAKE` (`3DKIT+$203a..$227a`) and `RUNNER+0x0000..0x0240`, verified live on 1 MB STE:
- `FILE -> MAKE` reads `RUNNER` in arbitrary `$7d00`-byte chunks until EOF (**zero hardcoded `RUNNER` file size**) and overwrites `28+$06..28+$61` in the first chunk:
  1. `TEXT+$0006`: `<DATA> <BORDER_or_\x08> <SAMPLES_or_\x08>\x00<xor_hi><xor_lo>` (space-separated, null-terminated, followed by a 2-byte XOR decryption key for the data file; `0x0000` = unencrypted).
     - `MAKE` saves raw `.DAT`, `.BDR` (not raw `.IFF`), and `.SAM` files; slot 3 (`SAMPLES.BNK`, `$f7c8`) is passed unconditionally to `Fsfirst`, so putting `\x08` there fails.
  2. `TEXT+$0060`: mode word (`1` = normal).
- Live test with `DATA\KITGAME BORDERS\KGBORDER.IFF SAMPLES.BNK\x00\x00\x00` and mode word `1` booted straight into `KITGAME`'s intro screen and 3D courtyard! (The raw IFF header showed garbage in the border strip because `MAKE` expects a raw `.BDR` file in slot 2.)
- Both `3DKIT.PRG` and `RUNNER` compute `Mshrink` dynamically from the TOS basepage (`p_tlen + p_dlen + p_blen + $100`), so appending a relocated payload to TEXT works cleanly on both binaries without breaking `FILE -> MAKE`.

## 4. Unique Challenges of 3D Construction Kit (Application vs Game)

Unlike a closed standalone game, **3D Construction Kit is a 3D authoring suite whose output is other Atari ST executables**:

1. **Dual-engine parity (`3DKIT.PRG` + `RUNNER`):**
   - Users author worlds inside `3DKIT.PRG` (`TEST` mode) and export standalone games using `RUNNER` (`FILE -> MAKE`).
   - Good news: `RUNNER` shares **99.0%** of its code with `3DKIT.PRG`'s embedded Freescape II engine (`+$13270` / `+$132b4`). Any speedup or modernization patch should patch **both** binaries identically — otherwise games run faster in `TEST` than when distributed with `RUNNER`!
2. **`FILE -> MAKE` & `UTILS/JOIN.TTP` invariants:**
   - `FILE -> MAKE` patches `RUNNER`'s header at `$0006..$0060`. If `RUNNER` is modified or grown (e.g., adding a patch payload or STE DMA audio path), the header patch offsets (`$0006`, `$0060`) and `RUNNER`'s load/BSS layout must remain compatible with `3DKIT.PRG`'s `MAKE` routine AND `UTILS/JOIN.TTP`.
3. **File-format compatibility (`DATA/`, `OBJECTS/`, `BORDERS/`, `FSPRINT.TTP`):**
   - Must stay 100% compatible with existing Freescape II `.ALL`/world files (`KITGAME`, `HOUSE`, `BUNGALOW`, `OXO`, user creations), object files, IFF borders, and `FSPRINT.TTP`.
   - Changing in-memory structs is fine if serialized cleanly back to disk format on `SAVE DATA` / `SAVE OBJECT`.
4. **Editor WYSIWYG & 3D object picking accuracy:**
   - The Editor uses the exact same 3D transform/projection math for rendering AND for clicking/selecting/editing objects in the viewport. Any math approximation (e.g., lowering precision) risks breaking object picking or vertex editing.
5. **FCL script & cross-machine balance:**
   - User-authored FCL conditions (`IF`/`ELSE`/`ENDIF`, counters, sensors, animations) execute every tick inside `$02c762` (even when idle). Speedups must preserve exact FCL evaluation semantics and avoid changing sensor/condition timing.
6. **UI/mouse responsiveness vs 3D redraw latency:**
   - Because `3DKIT.PRG` draws its own software mouse cursor (`$0333d8` + `$033604`) continuously — burning **~11% of idle CPU** and **~12.8% of `TEST` turning** — and spends **27.0% of Editor active frames** redrawing bitmap text (`$02e1a2` + `$02de50`), Editor responsiveness feels noticeably heavier (5.0 fps) than TEST play mode (8.8 fps).
7. **Relocatable base across TOS versions & machines:**
   - Load base shifts across TOS 1.04 (`$12596`), TOS 1.62 (`$12576`), and TOS 2.06 (`$18872`), and TT/Falcon will differ further. Any patcher must patch the **PRG file on disk** (respecting TOS relocation entries) rather than hardcoded runtime RAM addresses.
8. **Optional STE enhancements (DMA sound, Blitter):**
   - `SAMPLES.BNK` is only 15,950 B and Timer A playback burns ~8.1% avg (up to ~26% peak) on an 8 MHz CPU — STE DMA audio (with a clean CPU Timer A fallback on ST/TT) is a huge win, while Falcon needs crossbar awareness and Mega STE/030 machines must avoid cache-flushing Blitter misuse.

## 5. Prototype Patcher Architecture (`tools/kitpatch.py` + `patches/kit_payload.s`)

- **On-disk relocatable PRG patcher** supporting both `3DKIT.PRG` (`E_DELTA=$132b4`) and `RUNNER` (`E_DELTA=$00000`) from a single assembly source (`patches/kit_payload.s`).
- **2-pass automatic relocation discovery:** assembles with `vasmm68k_mot -Fbin -m68000 -no-opt` at `ORG_BASE=0` and `ORG_BASE=$100000`; every differing word-aligned longword must differ by exact `+$100000` and is automatically merged into the rebuilt, null-terminated TOS relocation table (`tlen` grown dynamically; `Mshrink` reads `p_tlen` from the basepage).
- **Commands:** `python3 tools/kitpatch.py verify` | `build [--only span,cursor,text,fcl,dma] [--no-runner]`.
- **`tools/run.sh`** now builds and launches `build/game/` for all non-`orig` targets (`orig` launches `work/orig/`).
- **Current build (`span,cursor,text,fcl,dma`):** `3DKIT.PRG` +3,753 B, `RUNNER` +3,194 B. `hwscan.py` reports 13 `crit` lines — all strictly `_MCH == 1` cookie-guarded STE DMA registers (`$ff8901..$ff8921`). `SAMPLES.BNK` (6 samples, all even lengths, loaded at even `$05bcd2`) is already native 8-bit signed PCM.
- **Real-hardware-only notes for `dma`:** Hatari models STE DMA sound cleanly, but real-hardware analog output level / 6,258 Hz vs 5,689 Hz pitch difference (`$80` vs Timer A `$1b`) and Mega STE cache/DMA timing should be confirmed on real STE/Mega STE hardware.
- See [PROFILE.md](PROFILE.md#7-optimization-results-toolskitpatchpy---only-spancursortextfcldma) for complete Round 1 & Round 2 gains (+92% Editor, +38.6% TEST turn, +48.3% TEST fwd), pixel gate, strict PSG gate, and 5-machine boot verification.

## 6. Ranked Next-Step Opportunities (Backed by Measured Profile Data)

| Priority | Target | Measured Share (8 MHz STE) | Concrete Approach |
|---:|---|---|---|
| **1** | **Polygon span filler & edge loop** (`$029ce8` + `$029b16`) | **42.1%** (`test_turn_q`) / **36.1%** (`test_fwd_o`) / **30.1%** (`editor_turn_q`) | Inline `$029ce8` into `$029bd8` (kill per-scanline `movem.l` + `jsr` + `movem.l` + `rts`), lift `ror.w #1` dither computation outside the scanline loop, and replace the 2-`move.l` `cmp/ble/addq/bra` inner loop (**15.1% of the entire frame!**) with an unrolled jump-table / `movem.l` fill. Pixel-identical! |
| **2** | **Editor text/coordinate bar redraw** (`$02e1a2` + `$02de50`) | **27.0%** (`editor_turn_q` — ~390k cyc/frame!) | Dirty-rect / incremental digit redraw for `POS:xxxx,yyyy,zzzz ROT:xxx,yyy,zzz` instead of full text/panel redraws every camera step. Biggest single win for authoring feel. |
| **3** | **Software mouse cursor** (`$0333d8` + `$033604`) | **12.8%** (`test_turn_q`) / **12.3%** (`test_fwd_o`) / **10.8%** (`editor_turn_q`) | Skip cursor redraw/restore when mouse X/Y and hidden flag haven't changed (or hide/skip during keyboard-driven TEST turns). |
| **4** | **FCL table lookup** (`$02c2a4` + `$02c5ba`) | **8.0%** (`test_turn_q`) / **5.7%** (`test_fwd_o`) / **58.8%** (idle) | Replace the 4-instruction linear `dbra` scan at `$02c2a4` with direct indexing or small open-addressed hash (or memoize last lookup). |
| **5** | **STE DMA audio backend for `SAMPLES.BNK`** (`$032614`) | **8.7%** avg (`test_fwd_o`; est. **~26%** peak while playing) | STE/Mega STE only (`_MCH` cookie check): play 8-bit signed DMA audio at zero CPU cost, keeping Timer A YM player untouched as fallback on ST/TT/Falcon. |
| **6** | **Triple-buffering / flip sync wait** (`$029dba`) | **7.1%** (`test_turn_q`) | Eliminate the `0.40 VBL/frame` wait on `$347d4` once frame time drops closer to 2–3 VBLs. |
| **7** | **3D sort / culling / matrix math** (`$028f1a`, `$026fa2`, `$027ec2`, `$0299a6`) | **15.6%** combined (`test_turn_q`) | Secondary pass once rasterizer/cursor/UI waste is removed (profile is much flatter here). |
| **8** | **File-level patcher + `RUNNER` sync + `MAKE` audit** | Prerequisite | Build a clean PRG-on-disk patcher (handling relocation table termination properly!) that applies engine patches identically to both `3DKIT.PRG` and `RUNNER`, plus verify TT/Falcon cold boots. |
