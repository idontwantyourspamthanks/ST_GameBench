# Mad Professor Mariarti — STE Technical Research

Answers to the three core questions after moving `mad-professor-mariarti` to `2-in_progress`, profiling the original Krisalis `.stx` on a 1 MB 8 MHz STE (TOS 1.62, 50 Hz PAL), unpacking all ST Medway/Krisalis data (`PROF0..PROF7`), and disassembling the Amiga beta ADF (`alt/amiga/Mad Professor Mariarti (1990-07-26)(Krisalis)(beta)[cr SR][t +1 SR].adf`).

See [TRIAGE.md](TRIAGE.md) for the full Hatari profile, hotspot table, boot recipe, and `hwscan` output.

---

## 1. VBL Budget (1 MB 8 MHz STE, 160,256 cycles/VBL)

The ST game is **double-buffered** (`$051400` / `$059200`, `$7e00` apart, flipped inside Timer B phase 2 at `$002d24`) and **hard-capped at 2 VBLs/frame (`25.0 fps`)** by `move.w #$2,d0` at `$00b5b0` (it supports a 1-VBL / 50 fps mode if `$ea(a6) != 0`, which is never set on ST).

| Scene | True Busy Cycles/VBL | True Busy / Game Frame | % of 1 VBL (50 fps) | % of 2 VBLs (25 fps) | Sync/Idle Wait |
|---|---:|---:|---:|---:|---:|
| Door Hub (1 sprite, no enemies) | `48,595` | `97,191` | `60.6%` | `30.3%` | `69.68%` |
| **Room 1 (`SPACEROCKET DEVELOPMENT`)** | **`89,805`** | **`178,360`** | **`111.3%`** | **`55.6%`** | **`43.96%`** |

### Key Takeaways

- **Why ST is locked to 25 fps**: Active Room 1 gameplay takes **`178,360` cycles/frame** — just **18,104 cycles (`11.3%`) over** a single 50 Hz VBL (`160,256` cycles).
- **Where the time goes (Room 1)**: Nearly **72% of all busy CPU time** is brute-force software blitting:
  - `$000a7c–$000b9a` (`25.08%`, ~80,000 c/frame) + `$000c48–$000d7e` (`3.70%`, ~11,800 c/frame): **un-preshifted masked sprites** using per-line CPU `lsr.l`/`lsl.w` barrel shifts and read-modify-write.
  - `$00224a–$00230a` (`5.83%`, ~18,550 c/frame) + `$002998–$0029fa` (`5.81%`, ~18,490 c/frame): **enemy & player background save/restore** (`movem.l d0-d5`). Note player restore runs inside Timer B (`$002da0`).
  - `$00b6ec–$00b820` (`4.16%`, ~13,240 c/frame): **animated tile updates**.
- **50 fps headroom with STE Blitter**: Offloading just the two masked sprite drawers and two save/restore routines (~129,000 c/frame of CPU work) to the STE Blitter cuts frame time to roughly **`~80,000–100,000` cycles/frame**, comfortably fitting inside **1 VBL (50 fps)** with **60,000–80,000 cycles/VBL** left over for hardware scrolling and audio (even more at 25 fps, where >200,000 cycles/frame are free!).
- **Huge RAM headroom**: Game code + data + both screen buffers end at **`$061000` (`388 KB`)**, leaving **`~636 KB` free on a 1 MB STE**.
- **ST YM2149 audio cost**: `$007532` (`0.80%`) + `$00775e` (`0.46%`) = **`1.26%` total (~2,027 c/VBL)**.

*(Note: Busier rooms with more than 2 enemies will exceed Room 1's 178,360 c/frame; profile the heaviest room before locking a 50 fps cap.)*

---

## 2. Hardware Scrolling on an STE (vs. Amiga Implementation)

### Same Engine, Same Maps — ST Just Flips Pages

Both versions share the **exact same 68000 codebase** (identical strings, 208-byte ByteKiller depacker at ST `0x0000c` / Amiga `0x4341c`, and 6-byte tilemap cell structure `[tile:u16, attr:u16, anim_flag:u8, anim_off:u8]`):

| Feature | Atari ST (`PROF0` / Room 1) | Amiga Beta (`T080` @ ADF `0x6e01c`) |
|---|---|---|
| Playfield size | `320 × 144` (4 bpp interleaved) | `~288 × 144` visible (`DIWSTRT=$2c93, DIWSTOP=$fbaf`, 4 bpp planar, `BPLCON0=$4200`) |
| Horizontal scroll | **None** — flips `$140` (320px) pages (`$03256/$03286`) | **Smooth hardware scroll** via `BPLCON1` (`ff..00` table at `rel 0x176a`), `cam_x=$10a5e`, clamped `[-4,+4]` px/frame, target `player_x - $90` |
| Vertical scroll | **None** — flips `$90` (144px) bands (`$03240/$0326c`) | **None** — flips `$90` (144px) bands (`divu.w #$90,d1` at `rel 0x144e`) |
| Tile strip draw | Full screen redraw on page flip | 1 vertical column of 9 `16×16` tiles (`$401` BLTSIZE, `0x1680` plane stride) on 16px crossings (`rel 0x1664..0x174a`) |
| Bottom HUD split | Timer B at `$96` (150) swaps HUD palette (`$002d04`) | Copper split at scanline `$c2` (194) loads stationary 320×56 HUD pointers + `COLOR00..15` (`rel 0xf86..0x10de`) |
| Edge masking | N/A | Crops 18px left/right via `DIWSTRT`/`DIWSTOP` to hide incoming tile column |

Crucially, **ST already loads the full multi-screen world maps** (identical to Amiga):

| ST Pack | Unpacked Size | Tiles (16×16) | Map Size (tiles) | World Size (px) | Screens (`320×144`) |
|---|---:|---:|---|---|---|
| `PROF2` | 53,748 B | 256 | `120 × 27` | `1920 × 432` | `6 × 3` |
| `PROF3` | 53,876 B | 257 | `80 × 36` | `1280 × 576` | `4 × 4` |
| `PROF4` | 53,876 B | 257 | `60 × 54` | `960 × 864` | `3 × 6` |
| `PROF5` | 53,236 B | 252 | `80 × 36` | `1280 × 576` | `4 × 4` |
| `PROF6` | 53,876 B | 257 | `60 × 54` | `960 × 864` | `3 × 6` |
| `PROF7` | 56,052 B | 274 | `60 × 9` | `960 × 144` | `3 × 1` |

### Concrete STE Hardware Scrolling Design

**Feasibility: HIGH.** Because the Amiga version only scrolls **horizontally** and keeps vertical paged in `144px` bands, replicating it on STE is remarkably clean:

1. **Shifter setup**: Drive the top 144 scanlines with STE fine horizontal scroll (`$ff8265 = cam_x & 15`), byte/word-aligned start (`$ff8201/$03/$0d` += `(cam_x >> 4) * 8`), and linewidth (`$ff820f`).
   - **Buffer option A (full-width band — simplest & fastest)**: Pre-render the current 144px-tall band across the entire room width once on vertical band change. Worst case (`PROF2`, 6 screens = `1920 px`): `960 B/row × 144 rows = 138,240 B` (**~276 KB** for double buffering — fits easily in the `~636 KB` free on 1 MB STE!). Zero tile-strip drawing during horizontal scrolling, only animated tiles!
   - **Buffer option B (compact rolling window — 512 KB friendly)**: `22` tiles wide (`352 px` = `176 B/row`, `$ff820f = 8` words or `4` when `hscroll != 0`) × `144` rows = `~25 KB/buffer` (~50 KB double-buffered), drawing 1 column of 9 `16×16` tiles on 16px crossings exactly like Amiga `rel 0x1664`. (Draw 1-tile column with Blitter: ~1,500–2,000 cycles once every 4–16 frames — negligible!)
2. **Stationary bottom HUD split via Timer B (already in place!)**:
   - Playfield is **`y = 0..143`**, followed by a **solid black scanline at `y = 144`**, and the HUD sits at **`y = 145..199`**.
   - At scanline `144`, Timer B reloads the **Shifter video address counter** (`$ff8205/$ff8207/$ff8209` — note `$ff8201/$03/$0d` only latch at VBL) to the stationary HUD buffer, zeros **`$ff8265`** and **`$ff820f`**, and swaps in the HUD palette (which Timer B `$002d04` already does at `$96`). Because `y = 144` is black, mid-frame counter reload timing jitter is hidden (verify exact HBL cycle offset on Hatari + real STE, as `$ff8209` timing is sensitive to active display fetch).
   - *Fallback alternative*: Placing the 55px HUD at the **top** or blitting it avoids mid-frame `$ff8205/$07/$09` reload altogether, though preserving the iconic bottom HUD on the existing black line is cleaner if verified on real STE hardware.
3. **Edge hiding**: With a `21–22`-tile wide window (Option B) or full-width band (Option A), no black border mask is needed at all — STE shows a **full 320×144** scrolling view (wider than Amiga's cropped ~288×144!).
4. **Required code patches**:
   - Replace `$03256/$03286` horizontal `$140` page flips with the Amiga `[-4,+4]` px/frame camera clamp (`cam_x = clamp(player_x - 144, 0, room_w - 320)`).
   - Transform sprite draw/bg-save/restore (`$000a7c`, `$000c48`, `$00224a`, `$002998`) and clipping (`$0009f4`) from page-local `x` to camera-relative coordinates against the wider scanline stride.
   - Replace software sprite shifting with the STE Blitter so scrolling + 25–50 fps both have wide headroom.
   - Fix `PROF.PRG` / relocation if launching from HD/VHD (load above `$61000` or use clean boot stub).
   - **Recommended target**: **1 MB STE** if combining Option A + Amiga audio; **512 KB STE** works if using Option B without full MODs.

---

## 3. Feasibility & Usefulness of Borrowing Amiga Assets

> **Beta caveat**: The Amiga ADF is a **`1990-07-26` beta** (`[cr SR][t +1 SR]`). Both MODs, all 15 SFX samples, the title screen, and all 6 worlds are present and intact, though 3 of the 6 level packs have minor beta differences (1–32 bytes) vs. the retail ST release. **Keep ST's retail level packs.**

### Audio — **HIGH VALUE, VERY FEASIBLE**

The Amiga ADF contains **two standard 4-channel ProTracker `M.K.` MODs**:

| MOD | ADF Offset | Total Size | Breakdown | Channels Used |
|---|---:|---:|---|---|
| **`mptitle`** (Matt Furniss title theme) | `0xb20ce` | `119,928 B` | 43 patterns (`44,032 B`) + 18 samples (`74,812 B`) | Ch 0–3 (full 4-ch song) |
| **`profy`** (in-game music + all SFX) | `0x11800` | `119,046 B` | 32 patterns (`32,768 B`) + 12 music samples (`8,562 B`) + **15 SFX (`76,632 B`)** | **Ch 0–2 music, Ch 3 reserved for SFX!** |

The **15 named gameplay SFX** embedded in `profy` (`S13..S27`, `76,632 B` total, 8-bit signed PCM — native STE DMA format!):
`mpmgetcoin.ss` (3,492 B), `mpmgetoject.ss` (2,530 B), `mpmjump.ss` (3,138 B), `mpmknock` (2,050 B), `mpmmosterdie.ss` (4,546 B), `mpmproffdie.ss` (17,250 B), `mpmshutdown.ss` (8,866 B), `mpmthrow` (1,442 B), `mpmuseobject.ss` (7,554 B), `mpmwater.ss` (5,986 B), `hitenemy` (410 B), `mpmchomp.ss` (1,698 B), `mpmelectric.ss` (5,090 B), `mpmspinner.ss` (8,450 B), `mpmwooo.ss` (4,130 B).

*(Note: `mptitle`'s sample names contain an explicit 1990 anti-rip Easter egg message from Matt Furniss.)*

**STE DMA Audio Options** (vs. ST YM2149 at `~1.26%` CPU / `2,027` c/VBL):
1. **Best bang-for-buck (low CPU, huge upgrade)**:
   - Play **`mptitle` via STE DMA** on the title screen (~100% CPU free while title animates!).
   - In-game: keep crisp YM2149 music (~1.26% CPU) + trigger all **15 digitized Amiga SFX via STE DMA** (`76.6 KB` RAM, **~0% CPU**!).
2. **Full Amiga audio (very feasible with Blitter + 1 MB STE)**:
   - Because `profy` only uses **3 channels for music + 1 for SFX**, a 4-channel software ProTracker mixer running at `6.25 kHz` (~12–15% CPU) or `12.5 kHz` (~25–30% CPU) fits comfortably inside the **25 fps** budget (200k+ cycles free) and likely even **50 fps** once sprites move to the Blitter!
   - RAM cost: `~119 KB` for `profy` + `~120 KB` for `mptitle` (can load title/in-game separately or keep both resident in the `~636 KB` free on 1 MB STE).

### Graphics & Palettes — **LOW / ZERO VALUE (Already Identical)**

| Asset | ST vs. Amiga Comparison | Useful to Borrow? |
|---|---|---|
| **Level packs (`PROF2..PROF7` vs. ADF `0x36c00..0x54c00`)** | `PROF2`/`PROF5`/`PROF7`: **0 diff bytes (100.00% identical)**! `PROF3`: 2 diffs, `PROF4`: 1 diff, `PROF6`: 32 diffs (out of ~53.9 KB each — beta tweaks). | **No** (keep retail ST) |
| **Palettes** | Amiga uses **4 bitplanes** (`BPLCON0=$4200`, 16 colors) and stores the **exact same 9-bit ST palettes** (`00000xxx` longwords in `PROF2..PROF7` and `0x2ec00`). No extra 12-bit shades or copper gradients found in gameplay. | **No** |
| **Title screen (`PROF1` vs. ADF `0x2ec00`)** | Exact same 320×200 4-plane interleaved ST format & palette; differs by `1,884 px` at `(32,1)–(121,27)` only because Amiga bakes the `MAD` logo into the image while ST animates `M`, `A`, `D` live over `PROF1`. | **No** |
| **Sprites / HUD / Font (`PROF0` vs. Amiga `T080`)** | ST `0x1c000..0x517a2` has `105,427` non-zero bytes vs. Amiga `0x10000..0x3c000` with `104,399` non-zero bytes (**1.0% difference**), plus a **5,619-byte verbatim match** at ST `0x41231 == Amiga 0x33f3b`. | **No** |

*(Optional polish: since STE supports 12-bit palettes natively, a subtle hand-tuned palette or sky/brick gradient could still be added later, independent of the Amiga beta.)*

---

## Recommended Roadmap

1. **Relocation / clean HD loader** (fix `PROF.PRG` TOS 1.62 self-overwrite and wire `tools/run*.sh` + VHD).
2. **STE Blitter sprite + save/restore** (`$000a7c`, `$000c48`, `$00224a`, `$002998`) — unlocks both 50 fps headroom and scroll/audio budget.
3. **STE hardware horizontal scroll** (Option B rolling 22-tile window for 512 KB, or Option A full-width 144px band for 1 MB STE) + Timer B `$ff8205/$07/$09` HUD split on scanline `144`.
4. **Amiga STE DMA audio**: `mptitle` MOD on title screen + `profy` 15 digitized SFX (and optionally full 3+1 ch `profy` MOD at 12.5 kHz) with zero artwork conversion needed.
