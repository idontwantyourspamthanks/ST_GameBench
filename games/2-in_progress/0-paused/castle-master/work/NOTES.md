# Castle Master (M3) — Technical Notes

## Original Disk Images & MD5s (`originals/`, untouched)
- `Castle Master (1990)(Domark)(M3).st` — **368,640 B**, MD5 `d437249201bd701d6909add0b38d3642` (**chosen base**: clean multilingual FAT12 original, single-sided `720 × 512`, `9 spt`, `1 head`)
- `Castle Master (1990)(Domark)(M3)[cr Empire].st` — 819,200 B, MD5 `bb9051e51de5c5d2c30d958765fb1e8e` (non-FAT / corrupt BPB)
- `Castle Master (1990)(Domark)[cr Replicants].st` — 839,680 B, MD5 `97c9ca1b3e99305c8d3212e11ad5edcb` (compilation disk with Kid Gloves + Castle Master, JEK-packed)
- `Castle Master II - The Crypt (1990)(New Dimensions).st` — 368,640 B, MD5 `11c461d7c1fd116a8e84c76942c74a22` (sequel)

## Unpacking (`tools/extract_original.py`)
`Castle Master (1990)(Domark)(M3).st` contains 6 root files: `I.PRG` (562 B), `J.PRG` (58,514 B), `M.PRG` (266,234 B), `W` (30,168 B), `CMASTER.DSK` (0 B), `DAZ.POS` (0 B).
Both `J.PRG` and `M.PRG` use Incentive Software's Huffman + RLE packer:
- Depacked `J.PRG`: **113,376 B** (`T=112,724 D=0 B=32,974 S=0`, 192 relocs, NUL-terminated).
- Depacked `M.PRG`: **413,196 B** (`T=408,412 D=0 B=0 S=0`, 3,496 relocs, NUL-terminated).
- **No copy protection** hit on hard-disk boot (`C:\I.PRG`).

## Runtime Memory Map (1 MB STE TOS 1.62)
- `text_base`: **`$012886`** (unpatched `tlen=$63b5c`; current 10-patch build `new_tlen=$64cd0`, `+4,468 B` payload, `3,659` relocs)
- Physical screen (`TEXT+$001a0`, `$001a4`): allocated right after `M.PRG` via relocated longword at `TEXT+$001f0` (updated to `new_tlen` by `cmpatch.py` so `phys = $077400` sits cleanly above our payload!)
- Offscreen backbuffer (`TEXT+$001a8`, `$001ac`): **`$05cbce`** (`TEXT+$4a348`, 32 KB inside `M.PRG`)
- Interrupt vectors:
  - `$70` VBL (portcullis intro): `TEXT+$10ddc` (`$023662`)
  - `$70` VBL (gameplay): `TEXT+$01022` (`$0138a8`)
  - `$118` IKBD: `TEXT+$26362` (`$038be8`) — constant across intro & gameplay (`text_base = peekl($118) - $26362`)
  - `$120` Timer B (HUD split-screen raster): swaps between `TEXT+$032be` (scanline 27, 3D palette) and `TEXT+$0331e` (scanline 152, HUD palette) — offset differs by `+$60`, so do not derive `text_base` from `$120`
  - `$134` Timer A (intro/death 4-ch YM music): `TEXT+$0c42e` (`$01ecb4`)
  - `$134` Timer A (gameplay SFX): `TEXT+$029fe` (`$015284`)
- `trap #9` (`TEXT+$00056`): `bchg.b #5,(a7); rte` supervisor-mode toggle.
- Key gameplay variables (relative to `text_base`):
  - `TEXT+$26b80` (word): player X
  - `TEXT+$26b84` (word): player Z
  - `TEXT+$26b8a` (word): step / head-bob phase
  - `TEXT+$26bba` (word): camera pitch (`0..71`)
  - `TEXT+$26bbc` (word): camera yaw (`0..71`, 5°/step)
  - `TEXT+$26bcc` (word): VBL frame counter (+1/VBL)
  - `TEXT+$26c2a` / `TEXT+$26c2c`: active area object count / variable-stride object list ptr (written at `$2d160`, adjusted at `$2e870`/`$2ec68`)
  - `TEXT+$26c60` vs `TEXT+$00f54`: target vs current HUD spirit-level bubble position
  - `TEXT+$27144` (word): visible polygon count for Z-sort (`$29b1e`)

## Patches (`tools/cmpatch.py` + `patches/cm_payload.s`)
All 10 patches assembled with `vasmm68k_mot -Fbin -m68000 -no-opt` (2-pass auto-relocation `ORG_BASE=0` vs `$100000`):
1. **`spirit`** (`$01384`): Skip 40×10 spirit-level redraw + cursor hide/show when `$0f54` is unchanged (in gameplay mode `$27120==0`).
2. **`zsort`** (`$29b1e`): Unrolled 3-axis overlap/sort with `bit_A` short-circuit and `movem.l` swap.
3. **`span`** (`$0031e`): Ported 3DKIT Round 2 inlined `16.16` `swap`, precomputed odd/even dither longs, 1-pass XOR edge mask, and 18-chunk jump-table unroll.
4. **`sky`** (`$034a8`): `movem.l` 112-byte middle fill for sky/ground rows.
5. **`horizon`** (`$04ce8`): Zero-chunk skip, unshifted `d0==0` path, direct solid-chunk writes, and border-only cursor hide/show. (Fixed solid-chunk fallthrough into `addq.w #8,a6` and `movem.w` clobbering `d4`.)
6. **`objlut`** (`$2d638`): O(1) 256-entry object-ID lookup table (auto-invalidated when `$26c2c`/`$26c2a` change). **Bug fix (`work/bugreports/move_trail.png`):** returns the found object pointer in **both `a0` and `d0`** and saves/restores `d6` across `.rebuild` — 14 of 17 callers of `$2d638` (including Area 255 shared indoor walls `id=128..133` and entrance lookup at `$2d1f0`) immediately dereference `(a0)`. Previously `fast_objlut` left `a0 = cm_objlut_tbl`, causing indoor rooms (`$26c5c == 0`, no sky/ground clear) to drop/misread walls and smear.
7. **`copy`** (`$005dc`): Plain 8 MHz STE (`_MCH == $00010000`) cookie-guarded non-HOG Blitter copy (128 B × 120 rows, IKBD-safe). **Mega STE (`$00010010`) intentionally sets `cm_is_ste=0`** and uses the fast 3-store `movem.l` fallback alongside ST/TT/Falcon so Blitter DMA does not flush the Mega STE's 16 KB external cache (`SKILL.md` Section I).
8. **`fal_ym`** (`$0c492`): Replaces Falcon-crashing `movep.l d0,$0(a0)` (`YM_MIRROR` crit at `$0c496`) with 3 clean `movep.w` stores.
9. **`fal_vid`** (`$0024c` `fix_fal_res` + `$2e6e6` `fix_fal_pal` + `cm_init` `VsetMode`/`VsetScreen`): Configures ST-Low VIDEL mode cleanly for both RGB and VGA monitors (`VERTFLAG` set for VGA 320×200), skips raw `move.b #0,$ff8260` on Falcon, and masks `lsr.l #1` dynamic 3D palette longs with `and.l #$07770777,d1` to eliminate Falcon nibble bleed (`07ff`/`8004`/`00a8`/`019a`).
10. **`pace`** (`$26a4a` `fast_world_pace` + `$2b716` `pace_walk` + `$2b7da` `pace_turn`): True decoupled `dt`-scaled movement/turning + 10.0 Hz object animation gate using `$ff820a` bit 1 (`cm_tick_vbls = 5` at 50 Hz, `6` at 60 Hz) and live VBL counter `TEXT+$26d58` (`CM_VBL_LONG`; Timer C `$4ba` is disabled by `M.PRG`). **Never stalls rendering** (only enforces `dt >= 1` VBL vsync cap):
    - `fast_world_pace` measures `dt`, resets accumulators on room change (`CM_AREA_ID`), and gates `$2f022` animated objects to 10.0 Hz.
    - `pace_walk` scales walk step `d2` by `dt / cm_tick_vbls` with fractional remainder (`cm_walk_rem`), leaving 8 MHz STE (`dt >= cm_tick_vbls`) untouched.
    - `pace_turn` paces continuous yaw/pitch turns (`d0` in `5..10`) into smooth `5°` micro-steps with fractional remainder (`cm_turn_acc`), pre-charging on fresh tap/direction change for zero-lag response, and suppresses redundant unchanged-angle redraws (`clr.w d7`).

## Verification Gates (10-Patch Build)
- **Static `hwscan.py`**: `YM_MIRROR` critical **eliminated**; only remaining `crit` is the `_MCH == $00010000`-guarded non-HOG STE Blitter in `fast_copy`.
- **A/B Pixel-Identity Gate** (`savebin` 32 KB `phys` dump):
  - `WILDERNESS` `bisect_a` vs `bisect_sky`: **`0 / 30,720`** viewport px diff, **`0`** HUD px diff.
  - `WILDERNESS` spawn ALL vs orig: **`0`** diffs outside animated moat specks on rows 92–95, **`0`** HUD px diff.
  - `WILDERNESS` horizon (`yaw=30`) ALL vs orig: **`0`** diffs outside animated moat specks (rows 92–95) and crosshair sprite (rows 96–105).
  - **`GATEHOUSE` indoor (Area 20, Entrance 2, `sky == 0`, zero move trails):**
    - Spawn (`ab_gatehouse_0`): **`0 / 30,720`** viewport px diff, **`0`** HUD px diff.
    - Angled (`yaw=15, pitch=4`, `ab_gatehouse_1`): **`0 / 30,720`** viewport px diff, **`0`** HUD px diff.
    - Corner (`yaw=27, pitch=70`, `ab_gatehouse_2`): **`30 / 30,720`** px diff — strictly inside the `11×11` center crosshair sprite (`x=[155..165], y=[95..105]`), and `21` HUD px on the sliding spirit-level bubble (`y=166`).
    - Deterministic angled (`ab_gh_det`, rebuilt pacing): **`0 / 30,720`** viewport px diff, **`0`** HUD px diff.
- **Strict PSG Gate** (`sound=True, trace_psg=True, strict=True`, cold boot through 4-ch YM intro music + `WILDERNESS`): **`PASS (violations 0, warnings 0; reg-7 writes 28, reg-14 writes 263, FDC commands 18, selects 161,691, data writes 161,689, frames 557, final reg 7 = $f8)`**.
- **Decoupled World-Tick Pacing** (`OPT_PACE`, `WILDERNESS`):
  - **STE 8 MHz (50 Hz, `tv=5`)**: Walk `3.80 fps` (`339.9 u/s`, `89.5 u/f`); Turn `6.78 fps` (`84.7 deg/s`)
  - **STE 16 MHz (50 Hz, `tv=5`)**: Walk `7.94 fps` (`591.8 u/s`, `74.6 u/f`); Turn `11.05 fps` (`94.4 deg/s`, mostly `5°` steps)
  - **TT 32 MHz (60 Hz, `tv=6`)**: Walk **`34.21 fps`** (`598.3 u/s`, **`17.5 u/f`**); Turn `27.56+ fps` (`110.0 deg/s`, **pure `5°` steps**)
- **Multi-Machine Cold-Boot Smoke Test** (`sound=True`):
  - **ST 1 MB 8 MHz (TOS 1.04)**: PASS (`cm_is_ste=0, cm_is_falcon=0`)
  - **STE 1 MB 8 MHz (TOS 1.62)**: PASS (`cm_is_ste=1, cm_is_falcon=0, tv=6`)
  - **Mega STE 4 MB 16 MHz (TOS 2.06)**: PASS (`cm_is_ste=0, cm_is_falcon=0` — cache guard active, fast `movem.l` copy)
  - **TT 4 MB 32 MHz (TOS 3.06 `--mmu true`)**: PASS (`cm_is_ste=0, cm_is_falcon=0, tv=7`, pixel-clean)
  - **Falcon 030 RGB & VGA 14 MB 16 MHz (TOS 4.02)**: PASS clean ST-Low mode (`cm_is_ste=0, cm_is_falcon=1, tv=6`), zero bus errors. Dynamic 3D palette entries 6..15 verified 100% `$0777`-masked (`0777 0004 0210 0320 0430 0020 0000 0111 0035 0112`). **Hatari emulation note:** live Falcon tracing confirms Timer B `$32be` (scanline 27, 3D palette) and `$331e` (scanline 152, HUD palette) both fire 50/50 per VBL cleanly on Falcon, whereas Hatari's `hattari/src/falcon/videl.c:1030` calls `VIDEL_UpdateColors()` only **once per VBL** (unlike TT commit `8673e5be`, which supports per-scanline palette updates), causing Hatari Falcon screenshots to display the entire frame using the post-scanline-152 HUD palette. Real Falcon 030 hardware updates palette registers per scanline.
