# Amiga F-117A Nighthawk Stealth Fighter 2.0 Audit & F-19 Round 3 Plan

Source inspected: `F117ANightHawk_v1.01_1209.lha` (MicroProse 1993, SPS 1209 WHDLoad v1.01), extracted into git-ignored [`alt/f117a/`](../../alt/f117a/).
Pre-flight previews decoded into git-ignored `work/dumps/f117a_preview/`.

---

## 1. Executive Summary: What F-117A Offers vs. F-19 ST (1988)

Amiga F-117A (`1993`, *"Stealth Fighter 2.1"*) is a direct 68000 assembly evolution of the F-19 Stealth Fighter codebase (`100%` ASM flight engine `f117f`, C+ASM frontend `f117` — StingRay even notes leftover `"Gunship 2000"` strings). Key differences vs. F-19 ST:

| Area | F-19 ST (`originals/F19SF`) | Amiga F-117A (`alt/f117a`) | Borrowability for F-19 ST |
|---|---|---|---|
| **Flight Audio (PCM SFX)** | 5 crunchy 4,915 Hz YM-decoded samples (`7,322 B`), IDs 5–8 clamp to 4; YM white-noise engine | **43,296 B** raw 8-bit signed Paula PCM (`30` descriptors in `f117f` `hunk[1]+0x8dd0`), incl. **looping jet engines**, `7.3 KB` explosion, `12.1 kHz` chaff/flare hiss, and `9` unique clips | **High / #1 borrow.** Already have STE DMA audio wired up + `112 KB` free RAM (`$0cc000..$0e7fff`) on 1 MB STE! |
| **Title / Menu Music & SFX** | Silent / YM clicks | `play2`: **`86,934 B` OctaMED `MMD1`** (`6` blocks, `12` samples = `70,280 B`) + 3 `8SVX` intro SFX (`8.1 KB`, `2.4 KB`, `3.2 KB`); `f117`: 2× `598 B` `8SVX` UI clicks | **Medium-high.** Intro `8SVX` clicks/whooshes are trivial on STE DMA; `MMD1` music would need a lightweight 4-ch STE DMA mixer (or pre-baked loop). |
| **Configuration Menu** | Fixed detail, fixed MFD rate, simple sound toggle | In-flight `ALT-P` → `C` **Config Menu**: per-category detail (`GROUND OBJECT`, `MOUNTAIN`, `PLANE`, `STARS`, `TRACK CAM`), **`MFD UPDATE SPEED`**, and separate `JET ENGINE` / `EFFECT` / `WARNING` sound toggles | **High (design pattern).** Adding a lightweight **MFD update throttle** (`1× / 2× / 4×` frames) and **detail/star toggles** (user-configurable, default stock!) directly boosts 8 MHz STE FPS. |
| **Cockpit & HUD Art** | 1988 F-19 cockpit (`y=108..199`) | `flight.cat`: `cockpit.lbm` (`320×200×4`, 16 colors, `y=101..199`), `rear.lbm` (`320×200×4`), `lights.bbm` (`320×99×4`), `hud.bbm` (`320×69×4`), `game.lbm` | **Low–medium.** Format is ST-Low 16-color, *but* cockpit height (`y=101` vs `108`), MFD rectangles, light indicators, and 16-color palette (`$000,$421,$707,$770,$233,...`) differ from F-19's hardcoded layout & backing-store copy (`$042332`). |
| **3D Models & Views** | 1988 `F23` inline structs; cockpit / chase views | `53` `.SBN` models (incl. `STHBOMBE.SBN` `1,911 B`, `MINIF18.SBN`, `F111`, `SU27`, `AWACS`, `C5`, wrecks), plus `Slot`, `Side`, `Missile`, `Tacti`, `Invrs Tacti` views | **Low (major RE).** `.SBN` binary layout differs from F-19's inline `F23` structs; porting one model (e.g., F-117A silhouette) requires decoding `.SBN` first. |
| **Theaters & Mission Gen** | 4 theaters (Libya, Persian Gulf, North Cape, Central Europe); 1988 mission generator | **9 theaters** (`*WORLD.CRU` `33–38 KB` each + `frntdata.cat` `.CDT/.CDG/.CLD`): adds **Cuba 1995, Korea 1997, Kuwait/Iraq, Middle East 1989, Vietnam** + *"enhanced Mission Generation Code — thousands of missions"* (`data/ReadMe`), expanded briefings (nuclear cargo An-72, Typhoon sub, oil station, mobile SAMs, hardened shelters) | **Low (data format rewrite).** Worlds/briefings/tables are tightly coupled to the 1993 C frontend (`f117`, `184 KB`) + `.CRU` format. Borrowing mission *text templates* or scenario ideas is possible, full theater ports are a separate project. |
| **Weapons / AI / Stealth** | AGM-65D, AGM-88A, AGM-84A, GBU-12, Mk20, Durandal, AIM-120, AIM-9M; radar/IR/visual detection | Same core weapon roster (plus `Fuel-Air`, `Minelets`, `Slick`, `Snakeye`, `Extra Fuel` sprites in `game.lbm` and `MIG-17..MIG-31` in `f117f` strings); `FLIR`/`TAC`/`MAP` buttons & `BAY`/`FLAPS`/`GEAR`/`BRAKE` annunciators; enhanced RCS/radar/SAM mission variety | **Low–medium.** Core stealth/weapon loop is already in F-19; extra weapon types & `FLIR` palette modes would require gameplay/logic additions in `F23`. |
| **3D Engine (`f117f`)** | 8 MHz 68000 pure-CPU unrolled spans | `140 KB` 100% 68000 ASM (`203` `divs.w`, `79` `divu.w`, `487` `muls.w`, `69` `mulu.w`), **uses Amiga Blitter** (`DMACONR` busy-waits at `+0x3202..0x3994`) | **None directly for rasterizer** (ST Blitter lacks Amiga's hardware area-fill mode); our Round 2 68000 rasterizer already cut F-19 `span_fill` by `-34.5%` / `-49.8%`. |

*(Note: `alt/f117a/F117ANightHawk/Manual` is a 1993 scene-typed mashup that mixes Gunship 2000's intro text with F-117A docs; all facts above were verified directly from `f117`, `f117f`, `flight.cat`, `frntdata.cat`, `play2`, `Keys`, and `data/ReadMe`.)*

---

## 2. F-117A Audio Asset Catalogue & F-19 STE DMA Audio v2 Design

### A. F-117A `f117f` Paula PCM Bank (`hunk[3]` `0x00000..0x0a920`, `43,296 B`, descriptors at `hunk[1]+0x8dd0`)

`f117f` triggers Paula playback at `hunk[0]+0x1fdc8` (`16-byte` descriptor: `offset.l`, `len_words.w`, `period.w`, `vol.w`, `loop/ticks`):

| Desc ID | Chip Offset | Size (B) | Paula Period (~Hz) | Vol | Dur | Type | Likely Role (from waveform/loop/rate) |
|---|---|---:|---:|---:|---:|---|---|
| **`0`** | `0x036d8..0x03f06` | `2,094` | `852` (`4,163 Hz`) | `64` | `0.50 s` | **Loop** | Jet engine loop #1 (cruise / cockpit) |
| **`1 / 2`** | `0x03f0c..0x0576e` | `6,242` | `852` (`4,163 Hz`) | `64` | `1.50 s` | **Loop** | Jet engine loop #2 (afterburner / exterior) |
| **`21`** | `0x00006..0x005d0` | `1,482` | `750` (`4,729 Hz`) | `32` | `0.31 s` | **Loop** | Continuous mechanical/cannon/radar loop (also `[12]` at `per=2182` ≈ `1,625 Hz`, `vol=64`) |
| **`3`** | `0x0a190..0x0a920` | `1,936` | `1,043` (`3,401 Hz`) | `64` | `0.57 s` | One-shot | Impact / crunch / boom (group A) |
| **`4`** | `0x06cd8..0x07218` | `1,344` | `981` (`3,616 Hz`) | `64` | `0.37 s` | One-shot | Shot / blast / thump (group B) |
| **`5`** | `0x06652..0x06cd2` | `1,664` | `981` (`3,616 Hz`) | `64` | `0.46 s` | One-shot | Shot / blast / thump (group B) |
| **`6`** | `0x0721e..0x0778a` | `1,388` | `981` (`3,616 Hz`) | `64` | `0.38 s` | One-shot | Shot / blast / thump (group B) |
| **`7`** | `0x07790..0x07f90` | `2,048` | `1,043` (`3,401 Hz`) | `64` | `0.60 s` | One-shot | Explosion / debris (group A) |
| **`8`** | `0x07f96..0x087d8` | `2,114` | `1,043` (`3,401 Hz`) | `64` | `0.62 s` | One-shot | Explosion / debris (group A) |
| **`9`** | `0x05ea8..0x0664c` | `1,956` | `1,043` (`3,401 Hz`) | `64` | `0.58 s` | One-shot | Explosion / debris (group A) |
| **`10`** | `0x087de..0x096f2` | `3,860` | `1,026` (`3,457 Hz`) | `64` | `1.12 s` | One-shot | Long explosion / crash |
| **`11`** | `0x096f8..0x0a18a` | `2,706` | `1,055` (`3,362 Hz`) | `64` | `0.80 s` | One-shot | Medium-long explosion / missile |
| **`13 / 14 / 15`** | `0x005d6..0x0082c` | `598` | `822 / 1997` (`4,315 / 1,776 Hz`) | `64 / 32` | `0.14–0.34 s` | One-shot | Short beep / alert / UI click (matches `f117` `8SVX`!) |
| **`16`** | `0x05774..0x05902` | `398` | `1,645` (`2,156 Hz`) | `32` | `0.18 s` | One-shot | Alert / switch tone |
| **`17 / 18`** | `0x05908..0x05ac0` | `440` | `1,308` (`2,712 Hz`) | `32` | `0.16 s` | One-shot | Alert / lock tone |
| **`19`** | `0x05ac6..0x05ea2` | `988` | `1,747` (`2,030 Hz`) | `32` | `0.49 s` | One-shot | Warning / stall tone |
| **`20 / 23–25`** | `0x00832..0x024c6` | `7,316` | `1,747 / 813` (`2,030 / 4,363 Hz`) | `32 / 64` | `1.68–3.60 s` | One-shot | Major explosion / roar |
| **`22 / 26 / 28`** | `0x024cc..0x0298c` | `1,216` | `607 / 292` (`5,843 / 12,147 Hz`) | `32 / 20` | `0.10–0.21 s` | One-shot | Crisp hiss: chaff / flare / missile whoosh |
| **`27 / 29`** | `0x02992..0x036d2` | `3,392` | `1,022 / 511` (`3,471 / 6,941 Hz`) | `64` | `0.49–0.98 s` | One-shot | Missile launch / gunfire burst |

*(Note: `chip[0x0be32..0x0cd32]` and `chip[0x0cd32..0x0d424]` are bitmap font/sprite glyphs, NOT audio.)*

### B. Intro / Frontend Audio (`play2` & `f117`)
- `play2` (`126,912 B`):
  - **OctaMED `MMD1`** at `+0x9338` (`86,934 B`, `6` blocks, `songlen=6`, `deftempo=30`, `12` non-null samples totaling `70,280 B`).
  - `8SVX` #1: `8,136 B` @ `4,003 Hz` (one-shot)
  - `8SVX` #2: `2,436 B` @ `2,829 Hz` (one-shot)
  - `8SVX` #3: `3,174 B` @ `17,897 Hz` (one-shot)
- `f117` (`184,104 B`): two `8SVX` clicks (`598 B` @ `4,003 Hz`).

### C. F-19 SFX Trigger & Current ID Mapping (`$03e272`, `19` callers)
F-19's PCM bank (`$057d52`) holds **5** samples (`ID 0..4`); `$03e268` clamps higher IDs (`5..8`) to `4`:

| F-19 ID | Len (4.9 kHz) | Loop | Prio | Callers | Notes |
|---|---:|---:|---:|---|---|
| **`0`** | `484 B` (`0.10 s`, ~569 Hz) | `1` | `1` | `$03d8d4` | Short looping clip (Vulcan cannon fired on deck test — `BackSpace` triggered `dma_count=1`!) |
| **`1`** | `970 B` (`0.20 s`, ~1,059 Hz) | `0` | `1` | `$03d82e` | Near `" FIRED"` / missile launch |
| **`2`** | `2,696 B` (`0.55 s`, ~273 Hz) | `1` | `2` | `$0326de` | Low-pitch looping warning / lock / alarm |
| **`3`** | `1,826 B` (`0.37 s`, ~503 Hz) | `0` | `2` | `$02e930` | Impact / hit / boom |
| **`4`** | `1,346 B` (`0.27 s`, ~519 Hz) | `0` | `2` | `$03d504, $03d522` | Detonation / release (`ID 5..8` at `$03e166, $032722, $02c940+, $030cb0` clamp to `4`) |

### D. Proposed STE DMA Audio v2 (Opt-In `--with-f117-audio` or Default)
- **Zero FPS cost** on STE/Mega STE, fits effortlessly in `$0cc000..$0e7fff` (`112 KB` free!):
  1. Export & audition WAVs of F-117A's `0..29` samples locally so we pick exact 1-to-1 matches for F-19's `ID 0..4` (cannon, missile launch, alarm, hit, explosion) **plus** separate `ID 5..8` (unclamping `$03e268` so warnings/chaff/flare each get their own authentic F-117A sample!).
  2. Resample to **`6,258 Hz`** or **`12,517 Hz`** 8-bit signed mono (even byte lengths/addrs, keep original F-19 YM fallback on ST/TT/Falcon!).
  3. **Optional jet-engine DMA loop:** play F-117A sample `[0]` (`4.16 kHz` → `6.26 kHz` `~3 KB` loop) on STE DMA whenever no SFX is active and engine noise is enabled (`$cd24 == 0`), replacing YM2149 white noise!

---

## 3. F-19 Round 3 Remaining 68000 Optimization Opportunities

### A. Payload Room Reorganization (Prerequisite)
`f19_ste.bin` is currently `8,072 / 8,192 B` (`120 B` headroom). Moving `EDGE_RECIP_TBL` (`1 KB`), `SPAN_L_TBL` (`1.5 KB`), and `SPAN_R_TBL` (`1.5 KB`) from `$0b5000..$0b5fff` out to `$0cc000..$0ccfff` immediately gives **`12 KB` code room (`$0b3000..$0b5fff`)** while leaving `$0cd000..$0e7fff` (`108 KB`) free for F-117A DMA audio!

### B. Exact Pure-68000 Speedups (`0 B` A/B diff)
| Target | Address & Share (`bank_terrain` exact) | Change | Est. Savings |
|---|---|---|---:|
| **16-byte-stride `$04c21a` terrain verts** | `$021e40..$021e82` (**`3.45%`**) — only **4 refs** total (`$21e5a, $22d64, $233f2, $23830`)! | Write 16 B stride from `fn_terrain_accum` and switch the 3 readers (`$021e58`, `$0233f0`, `$02382e`) from `12*d0` (`add/add/adda/add/adda`) to `lsl.w #4` + `movem.l` | `~1.0–1.5%` |
| **Projected-vertex gather & bbox scan** | `$0242f8..$024324` (`3.38%`), `$021f80..$02207f` (`~4.4%`) | Tighten `$02430e` copy loop (unroll / `movem.l` on `$04a21a`) and `$021fba` bbox loop (drop redundant `move.l (a6)+,d0` / compare chains) | `~1.5–2.5%` |
| **MFD radar 3×3 matrix loop** | `$0305a0..$0305ff` (`0.31%` — easy!) | Cache `$3067a..$3068a.l` in an address reg (`d(aX)`) instead of 9× `.l` fetches | `~0.1–0.2%` |
| **LOD / Manhattan cull + world xform** | `$021880..$02197f` (`5.44%`), `$021a80..$021aff` (`2.89%`) | Audit `$0218ba` / `$021a92` callers & `$021938..$02197a` (`abs(x)+abs(y)+abs(z)` + `swap`) for reg caching / early exit | `~1.0–2.0%` |
| **Remaining `$04a21a` (`proj_out`)** | Only 2 refs (`$24286, $242fa`), *note* `$024312` expects pre-scaled `6*idx` from model data — keep stride 12 | Use `movem.l` instead of 2× `move.l (a3)+,(a4)+`? Actually `2× move.l` is 40 cyc vs `movem.l` 36 cyc (`~4 cyc/vert`) | small |

### C. Opt-In High-Impact Speed / Quality Options
1. **Promote `--with-lut` (`gfx_proj_3d` is `18.37%` of `bank_terrain`):**
   - Already cuts `div` share from `12.73% → 2.01%`, reaching **`10.16` Δ-FPS** (`deck_idle`), **`11.84` prof fps** (`airborne_cruise`), **`-25.2%`** chase cycles (`1,707 B` / `1.31%` horizon-edge diff, `0 px` cockpit diff).
   - **Precision analysis (tested in Python):** current `swap d3; muls.w recip` has `51.28%` synthetic mismatches (`max_err = 2 px`) because it drops `x_lo` and floors toward `-∞`; `interp_lo_byte` (`xh*r + ((x_lo*r)>>16)`) drops mismatches to **`1.28%` (`max_err = 1 px`)** at the cost of one extra `mulu.w` per axis (`~100` cyc vs `140` cyc `divs.w`). Keeping the fast 1-`muls.w` LUT as opt-in (or default if approved) is the stronger FPS trade.
2. **F-117A-inspired MFD Update Speed toggle (Config option):**
   - `gfx_mfd_radar` (`3.25%`) + `gfx_cockpit_copy` (`1.59%`) + static `MISSION ORDERS` redraw: throttling MFD updates to every `2nd` frame (matching F-117A's `MFD UPDATE SPEED: SLOW/FAST` config!) saves `~2%` with zero 3D visual change — even bigger if paired with dirty-skipping `MISSION ORDERS` text when unchanged.
3. **Fix Mega STE automated navigation in `tools/gate_and_bench.py`:**
   - Update the `ARMING COMPLETE` click target so Mega STE 16 MHz flight FPS + DMA are measured in the matrix.

---

## 4. Recommended Round 3 + F-117A Borrowing Menu

1. **Audio upgrade (`--with-f117-audio` / default on STE+):** decode & audition `f117f` `0..29` samples into WAVs, map crisp F-117A Paula SFX onto F-19 IDs `0..8` (unclamping `5..8`!), and optionally add F-117A's jet-engine loop on STE DMA (0 FPS cost, huge feel upgrade).
2. **Exact 68000 Round 3 pass (`0 B` A/B diff):** relocate tables out of `$0b5000` (giving `12 KB` code room), convert `$04c21a` to 16-byte stride (`$21e58/$233f0/$2382e`), optimize `$0242f8`/`$021fba`/`$0305ae`/`$021938`, and fix Mega STE's `ARMING COMPLETE` auto-click.
3. **Optional visual/config toggles (explicit approval needed):**
   - Promote `--with-lut` to default (biggest single remaining FPS boost on `bank_terrain`).
   - Add F-117A-inspired `MFD UPDATE SPEED` / dirty-skip on static MFD panels.
   - Explore `play2` intro/title music on STE DMA (larger effort, very cool polish).
   - Longer-term separate projects: decoding `.SBN` to swap Chase View's exterior model to `STHBOMBE.SBN` (F-117A), or adapting F-117A's cockpit/mission templates.
