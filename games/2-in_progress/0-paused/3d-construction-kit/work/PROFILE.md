# Performance & VBL Budget Profile — The 3D Construction Kit v1.20

**Baseline target:** 1 MB 8 MHz Atari STE, TOS 1.62, PAL 50 Hz (**160,256 bus cycles / VBL** at 8.0128 MHz), RGB monitor, `--sound off` (except Timer A audio firing inside `test_fwd_o`), `DATA\KITGAME` (37,268 B, largest bundled Freescape II world, `AREA 01`, starting `POS:0381,0550,0748`, `ROT:000,035,000`).

> [!NOTE]
> Hatari's `profile` command reports **CPU instruction cycles** (~141,067–148,637 cycles/VBL in these captures = 88.0–92.7% of the 160,256-cycle PAL VBL). The ~7–12% gap between profiled CPU cycles and 160,256 bus cycles reflects STE video/bus wait states, prefetch/interrupt entry overhead, and boundary alignment. Percentages below are reported as `% of profiled cycles` (and `cycles/VBL` alongside `% of 160,256 PAL VBL`).

---

## 1. Runtime Memory Map (1 MB STE, TOS 1.62)

| Region | Address | Size / Notes |
|---|---|---|
| Basepage | `$012476` | Shifts by TOS version (`$012596` TEXT on ST TOS 1.04, `$018872` on Mega STE TOS 2.06) |
| `3DKIT.PRG` TEXT | `$012576`–`$04c0d2` | 236,380 B (`data=0`, `bss=0`, pure TOS, no AES/VDI) |
| Screen buffer A | `$04c100` | `Malloc(0x7e00)` = 32,256 B, ST-Low 320×200×4bpp |
| Screen buffer B | `$053f00` | `Malloc(0x7e00)` = 32,256 B (`$ff8201` toggles `$04` ↔ `$05`) |
| `SAMPLES.BNK` | `$05bcd2` | 15,950 B (`Malloc(0x3e4e)`) |
| Loaded world (`KITGAME`) | `$06a290` | Read via `Fread(64, 65536, 0x6a290)` |
| VBL ISR (`$070`) | `$02ecc0` | `TEXT+$1c74a` — palette reload, Timer B arm, double-buffer flip, cursor redraw, VBL clock (`$34c7e`) |
| Timer B ISR (`$120`) | `$02f55e`–`$02f6bc` | Chained palette split between 3D viewport and UI/border (swaps per mode) |
| Timer A ISR (`$134`) | `$032614` | `TEXT+$2009e` — YM2149 3-channel volume sample player (`$324ae` default = 27 → 5,689 Hz; reset path `$11` = 9,035 Hz) |
| IKBD/MIDI ISR (`$118`) | `$0339ba` | `TEXT+$21444` — direct ACIA handler storing key states at `$33852` |

Key runtime variables (offsets relative to `TEXT_BASE`):
- Mouse cursor ST X / Y: `+$2168e` (`$33c04`), `+$21690` (`$33c06`)
- Camera X / Y / Z: `+$22262` (`$347d8`), `+$22266` (`$347dc`), `+$2226a` (`$347e0`)
- Camera Pitch / Yaw (deg): `+$2226e` (`$347e4`), `+$22272` (`$347e8`)
- Flip sync flag: `+$2225e` (`$347d4`, cleared by main loop, waited until `<0`)
- VBL tick counter: `+$22708` (`$34c7e`, incremented every VBL inside `$02ecc0`)

---

## 2. Frame Rate, Flip Behaviour & 8 MHz vs 16 MHz Scaling

| Mode / Workload | Clock | VBLs | Flips | FPS | VBLs / Frame | Profiled cyc/VBL | % of 160,256 | Est. cyc/Frame | World Motion |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| Editor Idle (`KITGAME`) | 8 MHz | 250 | **0** | 0.0 | — | 141,270 | 88.2% | — | Static (no redraw) |
| Editor Active (`hold q`) | 8 MHz | 250 | 25 | **5.0** | **10.00** | 144,468* | 90.1%* | ~1,444,678* | Turn left |
| TEST Idle (`KITGAME`) | 8 MHz | 250 | **0** | 0.0 | — | 141,067 | 88.0% | — | Static (no redraw) |
| TEST Active (`turn q`) | 8 MHz | 250 | 44 | **8.8** | **5.68** | 148,288* | 92.5%* | ~842,546* | 195° (39.0°/s) |
| TEST Active (`turn q`) | 16 MHz | 250 | 74 | **14.8** | **3.38** | — | — | — | 200° (40.0°/s) |
| TEST Active (`fwd o`, 60 VBL mid-courtyard) | 8 MHz | 60 | 4 | **3.3** | **15.00** | — | — | — | 3,399.4 u (2,832.9 u/s) |
| TEST Active (`fwd o`, 60 VBL mid-courtyard) | 16 MHz | 60 | 10 | **8.3** | **6.00** | — | — | — | 3,478.5 u (2,898.8 u/s) |
| TEST Active (`fwd o`, 250 VBL to wall) | 8 MHz | 250 | 29 | **5.8** | **8.62** | 148,637* | 92.7%* | ~1,281,353* | 7,185.4 u (1,437.1 u/s) |
| TEST Active (`fwd o`, 250 VBL to wall) | 16 MHz | 250 | 64 | **12.8** | **3.91** | — | — | — | 7,185.4 u (1,437.1 u/s) |

*\*Cycles/VBL taken from the dedicated `h.profile()` runs (300 VBL for `editor_turn_q`, 400 VBL for `test_turn_q` and `test_fwd_o`).*

### Key Takeaways on Timing & Frame-Rate Coupling
- **Static-frame skip is already built in.** Both Editor and TEST modes emit **0 screen flips** when the camera and scene are unchanged.
- **Movement and turning are already VBL-locked (CPU-speed independent).**
  - Turning left (`q`) at 8 MHz vs 16 MHz covers **39.0°/s vs 40.0°/s** while FPS rises from **8.8 → 14.8 fps (1.68×)**.
  - Moving forward (`o`) mid-courtyard (60 VBL, before hitting any wall) covers **3,399.4 u vs 3,478.5 u** (2.3% difference = 1 VBL quantization) while FPS jumps **3.3 → 8.3 fps (2.5×)**.
  - Moving forward (`o`) over 250 VBL reaches the exact same wall coordinate `(4330, 550, 6751)` at both clocks (`7,185.4 u`) while FPS jumps **5.8 → 12.8 fps (2.21×)**.
- **Fixed-timestep logic decoupling is therefore NOT the urgent problem here** (unlike Midwinter 2) — raw **rendering speed** (and Editor UI text redraw) is! (Still verify individual FCL condition counters/shoot cooldowns on a live 8 vs 16 MHz test before claiming *every* FCL timer is VBL-locked.)

---

## 3. Fixed Per-VBL ISR Overhead (8 MHz STE)

| Interrupt / Region | Idle (cyc/VBL) | `test_turn_q` (cyc/VBL) | `test_fwd_o` (cyc/VBL) | % of 160,256 PAL VBL | Notes |
|---|---:|---:|---:|---:|---|
| VBL ISR (`$02ecc0`) | 690 | 766 | 765 | ~0.48% | Excludes cursor/FCL callees; palette + flip + Timer B arm |
| Timer B (`$02f55e`–`$02f6fc`) | 570 | 599 | 609 | ~0.38% | Chained viewport/UI palette split |
| Timer A (`$032614`) | 0 (silent) | 0 (silent) | **12,976 avg** | **8.1% avg** *(~26% peak est.)* | YM2149 3-ch sample player; active only during SFX |
| IKBD (`$0339ba`) | 7,108 | 1,048 | 724 | 0.45%–4.4% | Direct ACIA handler (includes tail at `$033ad2`) |
| TOS ROM (`$e00000+`) | 2,229 | 2,344 | 2,401 | ~1.5% | System/MFP housekeeping |
| **Total ISR (silent)** | **~10,600** | **~4,760** | **~4,500** | **~2.8–6.6%** | Very light when audio is silent |
| **Total ISR (with Timer A SFX)** | — | — | **~17,500 avg** | **~10.9% avg** | At 9,035 Hz (~181 IRQs/VBL × ~230 cyc ≈ 41,500 cyc/VBL = **~26%** while playing) |

> [!IMPORTANT]
> Note on idle CPU usage: although both Editor idle and TEST idle perform **0 flips**, the CPU still spins at 100% running the **FCL condition bytecode interpreter** (`$02c762`, `$02c2a4` linear lookup, `$02c5ba` setter — **~59% of idle cycles**) and **software mouse cursor draw/restore** (`$0333d8` + `$033604` — **~11% of idle cycles**).

---

## 4. Hot-Function Profile (`work/prof/*.txt`, 8 MHz STE)

### A. TEST Mode Active — `test_turn_q` (400 VBL, 59,315,240 cycles, ~70.4 flips, ~842,546 cyc/frame)

| Runtime Addr | TEXT+ | Cycles | % Total | cyc/VBL | Subsystem | Diagnosis |
|---|---|---:|---:|---:|---|---|
| `$029ce8` | `+$17772` | 20,253,560 | **34.15%** | 50,634 | Rasterizer | **Dithered horizontal span fill.** Un-unrolled 2-`move.l` loop (`cmp`/`ble`/`addq`/`bra` = 60% of loop!), recomputes `ror.w` dither per scanline, saves/restores `d4-d5/a6` every call. |
| `$0333d8` | `+$20e62` | 6,488,460 | **10.94%** | 16,221 | Cursor / UI | Software mouse cursor draw (runs constantly even during keyboard turns & idle). |
| `$029b16` | `+$175a0` | 4,716,148 | **7.95%** | 11,790 | Rasterizer | Polygon edge setup & scanline loop; calls `movem.l d0-d1,-(a7); jsr $29ce8.l; movem.l (a7)+,d0-d1` **per scanline**. |
| `$029dba` | `+$17844` | 4,223,692 | **7.12%** | 10,559 | Sync wait | Busy-wait on flip flag `$347d4` (`tst.w; bpl`) waiting for VBL swap (~0.40 VBL lost/frame). |
| `$02c2a4` | `+$19d2e` | 3,327,992 | **5.61%** | 8,320 | FCL / Logic | 4-instruction linear search (`cmp.l (a1)+,d0; beq; addq #4,a1; dbra`) inside FCL table lookup. |
| `$028f1a` | `+$169a4` | 2,487,572 | **4.19%** | 6,219 | Depth sort | Polygon/facet overlap & painter's sort compare across `$35024` facets. |
| `$026fa2` | `+$14a2c` | 2,044,320 | **3.45%** | 5,111 | Culling | Object traversal, visibility flags & bounding checks. |
| `$027ec2` | `+$1594c` | 1,519,240 | **2.56%** | 3,798 | Clipping | 5-bit Cohen-Sutherland frustum outcode generator (`$1f` mask). |
| `$02c5ba` | `+$1a044` | 1,413,144 | **2.38%** | 3,533 | FCL / Logic | FCL variable/table setter companion to `$02c2a4`. |
| `$0299a6` | `+$17430` | 1,350,144 | **2.28%** | 3,375 | 3D Math | 3×3 fixed-point matrix × vertex transform (`muls.w` + `asr.l #6`, skips 0 entries). |
| `$033604` | `+$2108e` | 1,113,600 | **1.88%** | 2,784 | Cursor / UI | Software mouse cursor background restore. |
| `$027e50` | `+$158da` | 934,676 | **1.58%** | 2,337 | 3D Math | Object position/bounds 3×3 transform (`asr.l #6`). |
| `$027838` | `+$152c2` | 896,952 | **1.51%** | 2,242 | 3D Math | Area/object rotation matrix setup. |
| `$027194` | `+$14c1e` | 765,164 | **1.29%** | 1,913 | 3D Math | Vertex / projection lookup helper. |
| `$02ecc0` | `+$1c74a` | 676,436 | **1.14%** | 1,691 | VBL ISR | Full VBL routine (incl. palette & flip code). |
| `$0285c6` | `+$16050` | 647,220 | **1.09%** | 1,618 | 3D Math | 8-vertex bounding-box/cube transform. |

**Subtotal (top 16):** **89.11%** of all cycles!

#### Hottest individual instructions inside `test_turn_q`
- Span fill inner loop (`$029d6a`–`$029d76`): **15.13%** of the ENTIRE run (`ble.w` 3.47%, `move.l d5,(a6)+` 3.15%, `move.l d4,(a6)+` 3.15%, `bra.b` 3.15%, `cmp.w` 1.16%, `addq.w` 1.05%).
- Flip sync spin (`$029de0`–`$029de6`): **7.11%** (`tst.w` 4.06%, `bpl.b` 3.05%).
- FCL linear lookup (`$02c2a4`–`$02c2aa`): **4.56%**.

### B. TEST Mode Active — `test_fwd_o` (400 VBL, 59,454,764 cycles, ~46.4 flips, ~1,281,353 cyc/frame)

Same top functions as `test_turn_q`, with two additions triggered by movement/gameplay:
- **Timer A sample player (`$032614`):** **8.73%** (`12,976 cyc/VBL` avg across the 8 s run — SFX fired when moving/colliding!).
- **Collision / floor-height AABB tests (`$02aa4e` + `$02aafa`):** **3.01%** combined (`1.63%` + `1.38%`).
- Span fill + edge setup (`$029ce8` + `$029b16`): **36.09%** (`28.91%` + `7.18%`).
- Cursor draw + restore (`$0333d8` + `$033604`): **12.30%** (`10.50%` + `1.80%`).
- FCL lookup + setter (`$02c2a4` + `$02c5ba`): **5.74%**.

### C. Editor Mode Active — `editor_turn_q` (300 VBL, 43,340,344 cycles, ~30.0 flips, ~1,444,678 cyc/frame)

Why is Editor turning **5.0 fps (10.0 VBL/f)** vs TEST turning **8.8 fps (5.68 VBL/f)** — **1.71× slower per frame**?
| Function | `editor_turn_q` % | `test_turn_q` % | Delta | Diagnosis |
|---|---:|---:|---:|---|
| `$02e1a2` (`+$1bc2c`) | **15.01%** | <0.4% | **+14.6%** | Editor UI/font glyph & status bar renderer (called to redraw `POS:..., ROT:...` / panels every frame). |
| `$02de50` (`+$1b8da`) | **11.96%** | <0.4% | **+11.6%** | Companion text/character blit routine (`47` call sites in `3DKIT.PRG`). |
| `$029ce8` + `$029b16` | **30.06%** | **42.10%** | -12.0% | Same polygon rasterizer (smaller % share because UI text takes 27% and viewport is taller!). |
| `$0333d8` + `$033604` | **10.83%** | **12.82%** | -2.0% | Same mouse cursor draw/restore. |

**27.0% of every Editor redraw frame** (`~390,000 cycles`, **~2.4 VBLs per frame!**) is spent just redrawing the editor's bitmap text readout!

### D. Idle Loops — `editor_idle` & `test_idle` (250 VBL, 0 flips)
- `$02c2a4` + `$02c5ba` (FCL linear table lookup + setter): **58.8%** (`test_idle`) / **57.7%** (`editor_idle`).
- `$0333d8` + `$033604` (software mouse cursor draw + restore): **11.0%** (`test_idle`) / **10.7%** (`editor_idle`).
- `$0295b6` / `$0298ca` / `$02c254` / `$02d72a`: ~12% combined (FCL interpreter helpers).

---

## 5. `RUNNER` vs `3DKIT.PRG` Engine Comparison

Despite `RUNNER` (86,153 B, MD5 `97958b57`) being byte-identical between the v1.10 crack disk and the v1.20 original disk, **static comparison proves `RUNNER` IS built from the exact same v1.20 Freescape II engine as `3DKIT.PRG`**:

| `RUNNER` Range | `3DKIT.PRG` Offset Delta | Identical Bytes | Reloc-Only Diffs | Non-Reloc Diffs |
|---|---|---:|---:|---:|
| `0x00800..0x03500` | `+$13270` | **9,996** | **1,524** | **0** |
| `0x03500..0x038b0` | `+$13270`→`+$132b4` | (0x44-byte insertion gap) | — | — |
| `0x038b0..0x14400` | `+$132b4` | ~61,292 (88.35%) | ~7,364 (10.61%) | **61 bytes** (4 Spanish vs English strings + 1 branch) |

**Implication:** Any optimization to the Freescape II 3D core (`$029ce8`, `$029b16`, `$02c2a4`, `$028f1a`, `$029dba`, `$032614`, etc.) can target **both `3DKIT.PRG` and standalone `RUNNER` games** via the fixed offset delta (`+$13270` / `+$132b4`).

---

## 6. Multi-Machine Smoke Check

| Machine / TOS | Boot Result | Load Base (`vec70` shift) | Notes |
|---|---|---|---|
| STE 1 MB, 8 MHz, TOS 1.62 (PAL 50 Hz) | ✅ Full Editor + TEST mode | `$12576` (`$70=$02ecc0`) | Baseline profile target |
| ST 1 MB, 8 MHz, TOS 1.04 (PAL 50 Hz) | ✅ Vectors installed cleanly | `$12596` (`$70=$02ece0`) | Still loading splash at 16 s |
| Mega STE 4 MB, 16 MHz, TOS 2.06 (60 Hz) | ✅ Language dialog rendered | `$18872` (`$70=$034fbc`) | Works at 60 Hz too; load base shifts `+$62fc` |
| TT 32 MHz / Falcon 030 | Not yet live-tested | — | `hwscan.py` reports **0 crit** on both binaries |

---

## 7. Optimization Results (`tools/kitpatch.py`, `--only span,cursor,text,fcl,dma`)

Both `3DKIT.PRG` (`+3,753 B`) and `RUNNER` (`+3,194 B`) are patched from a single relocatable payload (`patches/kit_payload.s`) with null-terminated TOS relocation tables. `hwscan.py` flags 13 `crit` lines — **all strictly `_MCH == 1` cookie-guarded STE DMA audio registers (`$ff8901..$ff8921`)**.

Measured on 1 MB 8 MHz STE, TOS 1.62, PAL 50 Hz, `DATA\KITGAME`:

| Workload | Orig | Round 1 (`span,cursor,text`) | **Round 2 (`+fcl,+dma,+span v3,+text v2`)** | Total Gain vs Orig |
|---|---:|---:|---:|---:|
| **Editor active (`hold q`, 250 VBL)** | 5.0 fps (10.00 VBL/f) | 7.8 fps (6.41 VBL/f) | **9.6 fps (5.21 VBL/f)** | **+92.0%** |
| **TEST active (`turn q`, 250 VBL)** | 8.8 fps (5.68 VBL/f) | 11.4 fps (4.39 VBL/f) | **12.2 fps (4.10 VBL/f)** | **+38.6%** |
| **TEST active (`fwd o`, 250 VBL)** | 5.8 fps (8.62 VBL/f) | 7.2 fps (6.94 VBL/f) | **8.6 fps (5.81 VBL/f)** | **+48.3%** |
| TEST idle (100 VBL) | 0 flips | 0 flips | **0 flips** | Static-frame skip intact |

### Per-Frame / Per-VBL Subsystem Reductions (Apples-to-Apples, 8 MHz STE)

| Patch / Subsystem | Metric | Orig | Round 2 | Speedup / Delta |
|---|---|---:|---:|---:|
| **`text` v2** (`6×6` `fg=2, bg=6` + per-screen dirty-char shadow diff) | `editor_turn_q` | 441,770 cyc/f | **30,572 cyc/f** | **14.4× (-93.1%)** |
| **`dma`** (native 8-bit signed PCM STE DMA, `_MCH == 1` only) | `test_fwd_o` | 13,948 cyc/VBL avg *(~26% peak)* | **122 cyc/VBL** (`TIMERA_SFX` = **0.00%**) | **114× (-99.1%)** |
| **`fcl`** (O(1) 256-entry opcode jump table) | `test_turn_q` | 10,928 cyc/VBL (7.4%) | **2,133 cyc/VBL** (1.4% incl. dispatch) | **5.1× (-80.5%)** |
| **`cursor`** (VBL dirty-skip + flip-VBL state sync) | `test_turn_q` | 107,948 cyc/f | **33,132 cyc/f** | **3.26× (-69.3%)** |
| **`span` v3** (inlined, `16.16` `swap`, branchless dither, XOR-mask, 18-chunk unroll) | `test_turn_q` | 354,568 cyc/f | **242,146 cyc/f** | **1.46× (-31.7%)** |

### Verification Gates (Round 2)
- **A/B pixel identity (`orig` vs `patched3`):** `KITGAME` TEST 3D viewport = **0 / 63,000 differing pixels (`IDENTICAL`)**.
- **Editor status-bar shadow invalidation:** turned `q`, opened `FILE` menu over status bar, closed menu → **0 stale/missing characters, 0 cursor ghosts** (visually verified).
- **Strict Hatari PSG gate (cold boot, `sound=True, trace_psg=True, strict=True`):** **PASS** (`violations 0, warnings 0, final reg 7 = $f8`).
- **Live STE DMA verification:** `$ff8903..$ff8921` programmed with sample #3 (`$05db72..$05dee2`, 880 B, mode `$80` = 6,258 Hz mono) and cleanly stopped (`ctrl=$00`) by VBL poll.
- **Multi-machine cold-boot (`sound=True`):**
  - STE 1 MB, 8 MHz, TOS 1.62 ✅ (`_MCH == 1` DMA active)
  - ST 1 MB, 8 MHz, TOS 1.04 ✅ (`_MCH == 0` YM fallback)
  - Mega STE 4 MB, 16 MHz, TOS 2.06 (60 Hz) ✅ (`_MCH == 1` DMA active)
  - TT 4 MB, 32 MHz, TOS 3.06 (`--mmu true`) ✅ (`_MCH == 2` YM fallback)
  - Falcon 030 14 MB, 16 MHz, TOS 4.02 ✅ (`_MCH == 3` YM fallback)
- **Patched standalone `RUNNER` (`KITGAME.PRG`):** boots and renders `KITGAME` cleanly with `sound=True`.

### Remaining Hot Spots (`patched3`)
- `test_turn_q`: `PATCH_SPAN` (**39.8%** — solid-color unrolled loop opportunity), `FLIP_WAIT` (**10.7%** — ~0.44 VBL/f wasted on 2-buffer sync; **triple-buffering** could unlock ~13.5+ fps on `turn q`!), `DEPTH_SORT` (**5.5%**).
- `editor_turn_q`: `PATCH_SPAN` (**37.9%**), `FLIP_WAIT` (**9.1%**), `CUR_DRAW` (**7.4%**).
