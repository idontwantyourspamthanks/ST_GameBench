# Pac-Mania — 1 MB STE Triage Report

- **Title**: Pac-Mania
- **Slug**: `pacmania`
- **Loader**: Gamex (`START.TOS` + `GXUT20.PRG` + `PACMANIA.PCH` + `PACMM.FIC` + `PANEL.FIC` + `TITL.FIC`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS**
- **Tested Scene**: Live Round 1 (Block Town) maze gameplay (`gameplay.png`), steering right (`--hold-key Right`) for 200 VBLs.

---

## Boot & Navigation Recipe

1. Gamex displays `Press L for unlimited lives / Machine: STE / TOS ver: 1.62 / GAMEX: key F9`.
2. Press `space` to start normal mode (loads cover artwork).
3. Wait 12 seconds for depack/load, then `click:160:100`, `key:F1` to advance through the title/credits screen.
4. Press `1` (`START GAME`), then `space` to enter Round Select, then `hold:Control_R:1` to select Round 1 (Block Town).
5. Wait 26 seconds for the `WELCOME TO PACMAN'S WORLD` pre-level isometric tile cache generation to complete and enter live maze gameplay.

Exact `triage_probe.py` recipe:
```bash
python3 tools/triage_probe.py games/queue/pacmania \
  --steps "wait:8,key:space,wait:12,click:160:100,wait:4,key:F1,wait:4,key:1,wait:3,key:space,wait:3,hold:Control_R:1,wait:26" \
  --profile --vbls 200 --hold-key Right
```

---

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)

- **Buffering Mode**: Double-buffered (`$00030fa2–$00030fba` swaps `$31ed2.l` / `$31ed6.l` and writes `$8200.w`, alternating screen base at `$01ef00` / partner buffer). Note: `triage.json` `flips` counter reported `0`, while `prof.txt` confirms 72 page flips in 144.50 effective VBLs.
- **Presented FPS & VBLs/Frame**: **~24.9 FPS** (72 frames / 144.50 effective VBLs = **~2.01 VBLs/frame**).
- **Total Cycles / Frame**: ~321,635 cycles/frame (`23,157,752` total cycles across `144.50` effective VBLs).
- **Idle / VBL-Wait Spin**: **9.98%** (`2,310,868` cycles in `$00030fd4–$00030fda`: `cmp.w $308e4.l,d1; beq.b $30fd4`, ~32,095 cycles/frame = ~0.20 VBLs/frame).
- **Busy Cycles / Frame & Busy VBLs / Frame**: **~289,540 busy cycles/frame** (**~1.81 busy VBLs/frame**).
- **Active Interrupts & Hardware State**:
  - **HBL (`$68`)**: `$0308d2`
  - **VBL (`$70`)**: `$03079c` (increments `$308e4.l`, runs music/SFX via `$3992e.l`)
  - **Timer B (`$120`)**: `$039ea0`
  - **IKBD (`$118`)**: `$0305e8`, **Timer C (`$114`)**: `$e04406`, **Timer A (`$134`)**: `$000000` (unused)
  - **STE Hardware**: Blitter unused (`$ff8a3c = $08`), STE DMA audio unused (`$ff8901 = $00`), STE HScroll/LineWidth unused (`$ff820f = $00`, `$ff8265 = $00`), Sync `$ff820a = $fe`, Res `$ff8260 = $00`.

---

## Top CPU Hotspots

| PC Range | % Total Cycles | Cycles / VBL | Likely Role |
|---|---:|---:|---|
| `$0311ec–$0316f8` | 49.70% | 79,650 | Isometric playfield background redraw (`move.b (a2)+,$a0(a1)`, byte-by-byte tile copy) |
| `$030f94–$0310de` | 11.57% | 18,548 | Main frame loop, page flip (`$8200.w`), VBL wait spin (`$030fd4`, 9.98% idle), scroll offset setup |
| `$0323b6–$032458` | 9.30% | 14,909 | Masked sprite blitter (`and.l d2,(a0); or.l d0/d1,(a0)+`) |
| `$033b92–$033d86` | 6.29% | 10,075 | Pellet/dot & maze overlay update (`cmpi.b #$1,(a1,d0.w)`, `rol.b #4`) |
| `$031f20–$0322ce` | 5.92% | 9,481 | Sprite/background save & restore (`and.l d2,(a0); or.l d0/d1,(a0)+`) |
| `$032652–$0326e2` | 2.37% | 3,804 | Sprite/entity Z-order sort (`cmp.b (a0),d1`) |
| `$0345ac–$034704` | 2.16% | 3,462 | Grid/tile coordinate lookup (`divu.w #$18,d0/d1`) |
| `$03919c–$03928a` | 1.69% | 2,714 | Score/HUD or mini-status update (`and.b d4,$2/$4/$6(a0)`) |
| `$034b90–$034d34` | 1.09% | 1,746 | Game/AI state tick |
| `$036a92–$036c16` | 1.00% | 1,603 | YM2149 music/SFX driver |

---

## Hardware & Compatibility Notes (`hwscan.py`)

`hwscan` scanned `$30700–$3b000` (21,096 of 43,264 bytes, 49%):
- **0 `crit`** findings (no `YM_MIRROR` or Falcon-fatal accesses).
- **2 `warn` (`MFP_IRQ`)**: `$039ef0` (`MFP_IERA`), `$039ef6` (`MFP_IMRA`).
- **1 MB RAM**: Boots and runs cleanly in 1 MB ST-RAM (and `README.TXT` notes 512 KB support without Gamex).

---

## 1 MB STE Improvement Suggestions

1. **STE Hardware Fine Scrolling (`$ff8265` + `$ff820f`) or Blitter Tilemap Copy (~49.7% hotspot)**:
   - Nearly half of all CPU time (`$0311ec–$0316f8`, 49.70% = ~1.00 full VBL/frame) is spent copying the scrolling isometric playfield byte-by-byte with `move.b (a2)+,$a0(a1)`.
   - Using STE hardware HScroll (`$ff8265`) + `LINEWID` (`$ff820f`) with dirty-edge tile updates—or even offloading the playfield copy to the STE Blitter—would cut this bottleneck dramatically. (Note: the right-hand static status panel would need Timer B/split-screen or Blitter restoration if HScroll shifts the full scanline, making **STE Blitter** playfield + sprite blits the cleanest drop-in win.)
2. **Offload Masked Sprite Blits (`$0323b6` 9.30% + `$031f20` 5.92% = 15.22%) to STE Blitter**:
   - Both hotspots are standard `and.l`/`or.l` masked planar blits ideal for the STE Blitter's hardware skew/mask/halftone-AND-OR pipeline.
3. **Eliminate `divu.w #$18` (`$0345ac`, 2.16%) with Lookup Table**:
   - Replacing `divu.w #$18` (~140 cycles each) with a small precomputed `/24` table saves ~2–3k cycles/VBL.
   - **Realistic 1 MB STE Target**: Moving playfield redraw + sprite blits to the STE Blitter (or STE HScroll + Blitter sprites) drops busy time below 1.0 VBL/frame, enabling **50 FPS** gameplay on an 8 MHz 1 MB STE (up from 25 FPS).
