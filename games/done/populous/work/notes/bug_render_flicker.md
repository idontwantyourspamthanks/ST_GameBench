# Fixed bug: blank / half-drawn terrain frames above 8 MHz (Shifter latch race)

Found 2026-11-29 while recording promo footage (`~/Videos/AtariST/populous-promo/`). **Fixed 2026-11-29** in `patches/pop_tick_flip.s` (post-flip VBL wait after `jsr $16f16`).

## Symptom

On any machine fast enough for render-only (R) passes, about once per world turn the displayed frame shows the terrain area blank (all black) or drawn only down to some line. The book, panels, minimap and tooltip strip around it look normal. At 50 Hz with 5 turns/s that is a 1-VBL flash every ~10 VBL, which shows as flicker.

Evidence (Hatari 2.6.1 AVI recorder, one frame per emulated VBL; pixel (416,330) of the 832x552 cropped frame, inside the terrain, counted pure black):

| run | frames | black frames |
|---|---:|---:|
| cold boot `build/dist_hd` (v1.1 release), STE 1 MB TOS 1.62, `--cpuclock 16` after boot, Genesis start | 752 | 95 |
| same, 8 MHz | 752 | 0 |
| `genesis_start.sav` 16 MHz + v1.1 STE set live (`poppatch live`) | 1002 | 128 |
| `genesis_start.sav` 16 MHz + v1.0 set only (v1.1 additions tile/cliff/spr16/detail/snd removed) | 601 | 77 |
| `genesis_start.sav` 16 MHz + v1.0 set + `pop_tile` / + `pop_cliff pop_spr16` / + `pop_detail* pop_snd*` | ~601 | 83 / 75 / 78 |
| `busy_castles.sav` 8 MHz + v1.1 set (busy: no R passes) | 1202 | 0 |
| any original (unpatched) run, 8 or 16 MHz | | 0 |

Frames: `~/Videos/AtariST/populous-promo/work/flicker_evidence.png` (frames 14-16 of `raw/cold16_v11.avi`: whole terrain, black terrain, whole terrain), `work/gen_black.png` (half-drawn case). The v1.1 additions don't change the rate, so the cause is in the tick set (`pop_tick*`, since v1.0).

## Root cause (verified in `$16f16` disassembly and AVIs)

`$16f16` (the flip) waits for the VBL flag `$16d28`, swaps `$3c510/$3c50c`, writes `$ff8201/03` and clears `$16d28`. On ST/STE hardware, the Shifter only latches `$ff8201/03` at the **next** VBL, so for the rest of that frame the old front buffer (now the back buffer `$3c510`) is still displayed.

- In the main loop (`$b632-$bc02`), world logic (`$b800`) runs **before** the flip (`$b940`), not after it. After `$16f16` there is only keys/UI + command executor, then immediately `$b6f4` (`$14a28` / `pop_bgcopy`), which copies the clean backdrop (black terrain diamond) into `$3c510`.
- Even the **original unpatched game at 16 MHz** (`gen16_og.avi`) hits this on 12/1001 frames (e.g. frames 89 and 545, top half of terrain wiped black; missed by the 1-pixel probe at `(416,330)` because the slower original `$14a28` is overtaken by the raster beam above that line).
- With our patches at 16 MHz STE (`--cpuclock 16`), `pop_bgcopy` (146k cycles = ~365 8-MHz-equiv cycles/line) runs **faster than the raster beam** (512 cycles/line), and `pop_tick` R passes frequently pin `$16f16` into the top border right after VBL — wiping the entire terrain diamond black before the beam reaches it. At 8 MHz (and Mega STE with 8 MHz ST-RAM), `pop_bgcopy` stays slower than the beam so 0 frames show blank terrain. On Hatari TT/Falcon, video takes `$ff8201/03` immediately so it did not show there either.

## Fix applied (2026-11-29)

In `patches/pop_tick_flip.s`, immediately after `jsr $16f16.l`, wait for `$16d28 != 0` (the VBL that latches the new `$ff8201/03`):

```m68k
        jsr     $16f16.l
.w:     tst.w   $16d28.l                ; wait for the VBL that latches $ff8201/03 (ST/STE shifter)
        beq.s   .w                      ; so the next pass's bgcopy never wipes the displayed buffer
```

Because `$16d28` is then already set when the next pass enters `$16f16`, steady-state fast passes (< 1 VBL) still flip once per VBL with no extra VBL lost.

Verification (200-px vertical terrain column check via Hatari AVI recorder):
- `genesis_start.sav` 16 MHz + v1.1 STE set: **0 / 501** black frames (down from 140 / 1002 before fix).
- `busy_castles.sav` 8 MHz + v1.1 STE set: **0 / 300** black frames.

## Why the gates missed it

`poptick.py ab --render` compares the R-pass buffer **after** the flip (`$b946`, `release.md` section 4) against the original render: the finished buffer is correct. No gate looks at what the shifter displays during the next pass. The pixel gates (`popuitest.py gate`, `popabtest.py`) run without the tick.

## Fix options (not applied)

1. After the flip in an R pass (and in a T pass followed by an R pass), wait until the VBL counter `$16d2a` changes, i.e. until the new base is latched, before drawing again. This is a small change in `pop_tick_flip` (`$ba400`, after `jsr $16f16`). The cost is up to one VBL per R pass. The rate stays capped at one frame per VBL, because the next flip's flag wait is already satisfied.
2. Triple buffering (Populous 2 v1.1 has it): draw into the buffer that is neither displayed nor pending.

Gate to add for either fix: record a 16 MHz cold boot (or `genesis_start` 16 MHz with the tick set) through Hatari's AVI recorder and require 0 frames with black terrain. The counting one-liner is in the table method above (`ffmpeg ... crop=1:1:416:330 ... | od` = 0 black). Use the v1.0 set as the negative control: 77/601.

Reproduce in one run (the promo's capture harness, 16 MHz STE snapshot + the STE release set loaded live, AVI + turn/flip VBL log):

```
cd ~/Videos/AtariST/populous-promo
python3 capture.py gen16_v11 && python3 clipstats.py gen16_v11      # "black": ~128 of ~1000 frames
python3 capture.py cold16_v11 && python3 clipstats.py cold16_v11    # cold boot of build/dist_hd, ~95 of 752
```

Scope: the floppy build carries the same `pop_tick*` patches, so it should flash the same way [INFERENCE: only the HD build was recorded]. The sampler checks one pixel, so it is a smoke test: it also counts a walker's dark pixels on that point (seen in `det_v11`), and it misses half-drawn frames whose drawn part covers the point.
