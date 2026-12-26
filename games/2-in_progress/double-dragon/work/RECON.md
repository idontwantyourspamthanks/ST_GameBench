# Double Dragon (Atari ST, PP HAGA) — Engine Recon

All addresses verified against unpacked `work/DDM.bin` (loaded at `$010000..$021fff`, `0x12000` B), unpacked `work/RUNME_unpacked.tos` (`18,080` B), and live 1 MB STE (TOS 1.62) RAM dumps (`work/mission1_ram.bin`, `work/mission1_after_move.bin`).

---

## 1. Boot Chain & Memory Map

- **`RUNME.TOS`** (original 4,178 B PP-packed -> 18,080 B unpacked plain GEMDOS PRG):
  - Loads `HAGA`, presents HW/machine screen, loads `FILES/DDM.FIC` into `$008829` (size stored as big-endian `u32` at file offsets `$027e`, `$02ba`, `$030c` — originally `$00008829`).
  - Installs HAGA loader stub at `$07f000..$07f707` and patches `DDM` in RAM at launch:
    - `$010030`: `bra.s $010050` (`$601e`) — skips RAM probe, so `$22000` (`memtop`) is fixed at **`$080000`** (512 KB)!
    - `$010f8c`: `jmp $07f000` — redirects floppy sector loader to HAGA `FILES/DDD` archive reader (34 entries table at `RUNME+$0526`).
    - `$010f08`, `$0116c2`, `$01167a`, `$010e02`, `$011406`, `$010e40`, `$010dec`, `$0118aa`: disk/FDC stubs bypassed.
    - `$011960`: `jmp $07f368` — HAGA keyboard hotkey hook (`*` exit, `/` savestate).
  - Unpacks `DDM.FIC` (`C3` PP-LZ, `$20` header + stream) to `$010000` and jumps to `$010000`.
- **`FILES/DDM.FIC`** (`C3` PP-LZ, original 34,857 B -> 34,242 B with DP-optimal `ddpatch.py` encoder; unpacked `0x12000` B).
- **Live 1 MB STE RAM Map** (verified from `work/mission1_ram.bin`):
  - `$000200..$007eff`: Screen Buffer A (`$22004` / `$22008`, 32 KB)
  - `$008000..$00fcff`: Screen Buffer B (`$22008` / `$22004`, 32 KB)
  - `$010000..$021fff`: Main game code & data (`DDM.bin`, `$12000` B)
  - `$022000`: Detected RAM top (`$00080000`, forced by `RUNME+$036a` patch)
  - `$022004` / `$022008`: Backbuffer / frontbuffer screen pointers (swapped in Timer B)
  - `$02200c`: Current HUD draw screen pointer (updated to `$22004` in Timer B)
  - `$023810..$029247`: Color-remapped sprite scratch buffer (`$0150f6`)
  - `$029248..$029267`: Active 16-color palette (32 B)
  - `$029268..$029367`: 256-byte bit-reversal LUT (for sprite mirroring)
  - `$02955c..$0298ea`: Entity array (24 slots × `$26` = 38 B stride)
  - `$0298ec..$02bbc7`: `EFFECTS.SND` (`9,026` B, Amiga `FORM 8SVX` 8-bit PCM)
  - `$02bbc8..$030081`: `FX2.SND` (`17,592` B, raw signed 8-bit PCM)
  - `$030a82..$030c31`: Render sort list (`24` entries × `$12` B)
  - `$030c32..$068679`: Extracted & mirrored sprite banks (`WALK1`+`WALK2` at `$030c32`, `BIG1` at `$057942`, etc.)
  - `$06867a..$073579`: `.CRU` decompression scratch buffer
  - `$07357a` / `$077bca`: Double-buffer state structs (`$21de0` / `$21de4`, each holds tile-map scroll position + background restore linked-list head at `+$0c`)
  - `$07f000..$07f707`: HAGA loader & hotkey stub
  - `$080000..$0b1fff`: HAGA `FILES/DDD` cache/data window (populated during play — **do not overwrite blindly!**)
  - `$0b8000..$0e7fff`: **~192 KB contiguous zero/free ST RAM** (even on 1 MB STE)
  - `$0e8000..$0f7fff`: HAGA workspace / saved TOS state
  - `$0f8000..$0fffff`: HAGA resident core (1 MB STE placement)

---

## 2. Render, Scroll & Frame-Rate Pipeline

- **Why `triage_probe.py` reported `flips = 0`**:
  - The game **IS already double-buffered** between **`$000200`** and **`$008000`**!
  - `stharness.fps()` defaults to `flip_reg="($ff8201).b"`, which stays `$00` for both buffers. Monitoring **`($ff8203).b`** (`$02` ↔ `$80`) accurately captures flips!
- **Timer B / VBL Sync**:
  - VBL (`$011a4e`) resets `$fffa1b` and clears `$ff8260`, handles split-line wipe (`$11e28`), palette animation (`$1deea`), and cheat string matching (`$11bae`), then arms Timer B at scanline **`$be` (190)** (`$011c52`).
  - Timer B (`$011db2`) increments `$21e10` (VBL counter since last frame swap) and, if `$21e12` (frame-ready flag) is set, swaps `$21de0`/`$21de4`, swaps `$22004`/`$22008`, writes `$ff8201`/`$ff8203`, and updates `$2200c`.
- **Hard 12.5 fps Cap**:
  - Main loop tail (`$010528..$01053a`): waits until `$21e12 == 0` AND **`$21e10 >= 4`** (`cmp.w #$4, d0; bcs.b $10528`).
  - **Every frame takes at least 4 VBLs = 12.5 fps max**, even when idle!
  - Note: Player movement and animations step in `4px` increments (`$16098`, `$1b02c`, `$1b054`, `$21e13` parity bit), so lifting the cap from 4 → 2 VBLs (25 fps) or 1 VBL (50 fps) must decouple physics/animation timing (e.g., 2px sub-steps or logic tick every 2nd/4th VBL for smooth scrolling + unchanged arcade speed).
- **Playfield Geometry**:
  - **256 × 160 px** centered inside 320 × 200 ST-Low (`$0f10` = line 24, `$a0` = 160 bytes/line, 160 lines tall = 25,600 B total; 32 px black side borders on left and right).
- **57.57% CPU Bottleneck — Software Playfield Scroll (`$01b07a..$01bcfe`)**:
  - Compares current tile/fine scroll (`$21e22`, `$21e24`) against the active buffer's previous scroll (`$21de0+$04/+$06`) and dispatches:
    - `Δx = +8 px`: `$01b0c0` — unrolled `move.b $1(a0),(a0)+; move.b $7(a0),(a0)+` across 160 lines (~92K cycles/VBL!) + `$01b3c8` new edge tile column draw.
    - `Δx = +4 px`: `$01b44c` — `movem.w` + `lsl.l #4` software 4px barrel shift across 160 lines.
    - `Δx = -4 px`: `$01b896` — `movem.w` + `lsr.l #4` software 4px right shift across 160 lines.
    - Other deltas: `$01bbfe` (full redraw).
  - **STE Optimization Options**:
    1. **Cleanest fast win (STE Blitter)**: Replace `$01b0c0`, `$01b44c`, `$01b896` with STE Blitter skewed block copies (`$ff8a00`, skew 4/8/12, NFSR/FXSR) plus Blitter background restore (`$0125ce`) and Blitter sprite drawing (`$01420e`, `$0147d4`). Drops shift cost massively with zero display/split surgery.
    2. **Maximum headroom (STE Hardware Scroll `$ff8265` + `$ff820f`)**: Ring/wide playfield buffer in free RAM (`$0b8000+`), zero full-screen shifting at all (**eliminates the entire 57.57% CPU burn!**) and unlocks **1px/2px silky smooth scrolling**. Requires Timer B splits above (line 24) and below (line 184) the playfield to keep the top/bottom HUD stationary while preserving the 32px borders (or widening the playfield to full 320px!).
- **11.53% CPU Hotspot — HUD/Text Draw (`$01faf8..$01fc02`)**:
  - Called every frame from `$01f898` (credit), `$01f8b0` (P1/P2 lives + scores), `$01f9a6` (timer/status) and `$01f7ca` (health bars, 1.51%).
  - Easy win: dirty-check score/lives/credit/timer/health before redrawing into both buffers.
- **Sprites & `.CRU` Format**:
  - `.CRU` depacker (`$011e30`): optional `'Vice'` header, two 512-byte Huffman child tables (`left`/`right`), 32-bit LSB-first bitstream (`0x00` = EOF, `0x01..0x7f` = literal, `0x80|n` = repeat next byte `n` times).
  - Each `.CRU` expands to a 32 KB 4-plane ST image (with 32-byte palette at `-0x20`). `Asset init` (`$012078`) cuts rectangles (`$012236`) via descriptor tables (`$0122e4`, `$012381`, `$012487`) into `$030c32+` and mirrors them (`$014a8c`) via `$29268`.
  - Color remapper (`$0150f6`) copies and remaps 4-plane sprites into `$023810` for palette variants (e.g., Billy/Jimmy/enemies).
  - Sprite blitters (`$01420e`, `$0147d4`, `~9.7%` CPU) software-shift with `ror.l d1, d4–d7` and save background spans into the linked list restored by `$0125ce` (`2.93%` CPU). Both map directly to the STE Blitter.
  - **MAME sprite swap feasibility**: Clean and self-contained! A small Python tool can decode `.CRU` → PNG sheets, slice/replace frames (matching ST 16-color palette and sprite descriptor sizes), and re-encode `.CRU`.

---

## 3. Controls & JagPad / 2-Button Plan

- **Current Input Path**:
  - IKBD ISR (`$0118dc`):
    - Keyboard scan codes go to `$11e2b` (last raw scancode) and ring buffer `$119ea` (ASCII via `$11974`, used for cheat codes and name entry) plus `$21e14` (space/key trigger).
    - Joystick packets (`$fe` / `$ff`):
      - **`$11e2c`**: Joy0 (mouse port, **Player 2**), read by `$015540`.
      - **`$11e2d`**: Joy1 (joystick port, **Player 1**), read by `$015574`.
      - Bit layout: standard Atari joystick (`bit 0` Up, `bit 1` Down, `bit 2` Left, `bit 3` Right, `bit 7` Fire).
  - Player input routines `$015540` (P2) and `$015574` (P1) write the byte to **`$15ce2`** and jump to **`$0154de` → `$015ce6`** (shared player/enemy action decoder).
- **Hook Plan for JagPad & 2-Button Joystick**:
  - Reference `games/2-in_progress/toyota-celica-gt-rally/patches/runme.s` or `games/4-released/flood/patches/flood_patch.s` for proven STE JagPad polling (`$ff9200` / `$ff9202`, gated safely on STE/Falcon hardware cookie/bus check so STfm never crashes).
  - Poll JagPad Port A (P1) & Port B (P2) once per frame (or in VBL into shadow words) and keep standard joystick fallback in `$11e2d` / `$11e2c`.
  - Arcade 3-button mapping via `$015ce6` / `$015e42` hook:
    - **Button C / Punch** → direct punch (or weapon swing/pickup)
    - **Button B / Jump** → direct jump (and jump-kick if pressed with Kick!)
    - **Button A / Kick** → direct kick (no more finicky ST 1-button combos!)
    - **Pause / Option** → toggle pause (matching `$21e1a` or clean pause loop)
    - **2-button joystick** (if no JagPad detected): Fire 1 = Punch/Attack, Fire 2 = Jump/Kick chord.
- **Built-in Cheat Codes (`$11c6c`, checked in VBL at `$11bae`)**:
  - `LEVEL ONE PLEASE`, `LEVEL TWO PLEASE`, `LEVEL THREE PLEASE`, `LEVEL FOUR PLEASE`, `THE LAST LEVEL PLEASE`
  - `GIVE ME MORE HEALTH PLEASE`, `GIVE ME LOADS OF TIME PLEASE`, `I DO NOT WANT TO DIE`, `NEIL HARDING`
  - Useful for automated multi-level Gamebench test routes!

---

## 4. Entity Struct & Enemy AI

- **Entity Array**: `$02955c`, **24 slots**, stride **`$26` (38 bytes)**.
  - Slot 0 (`$02955c`): **Player 1** (Mission 1 start: `act=1, x=100, y=120, z=4, hp=$09ff, fn=$015574`).
  - Slot 1 (`$029582`): **Player 2** (`act=0` in 1P mode).
  - Slots 2..7 (`$0295a8..$02968b`): **Active enemies** (max 6 checked by director `$01e0ba`; Williams observed live at `slot 2: act=1, x=140, y=120, z=4, hp=$05ff, fn=$0155da`).
- **Key Offsets**:
  - `+$00.w`: active/type/sort flag (`0` = empty, `1` = player/enemy, `4` = dying)
  - `+$02.w`: sub-timer / hitstun / lock flag
  - `+$04.w`: world X
  - `+$06.w`: world Y (depth plane)
  - `+$08.w`: Z (jump altitude)
  - `+$10.w`: action countdown timer
  - `+$12.w`: HP (`$09ff` P1 start, drops to `$07f2` after knockdowns; low byte used by health bars at `$01f7e2`)
  - `+$14.b`: action/state ID (`$0d`..`$0e` idle/walk, `$22`..`$29` combat/hits, `$36` weapon pickup, `$3a`..`$3b` special)
  - `+$15.b`: animation sub-frame index (8-byte entries in state pointer table `$016836`)
  - `+$16.w`: sprite frame index (× `$0e` into `$019e9e` table)
  - `+$18.w`: state timer
  - `+$1c.w`: held weapon / linked entity offset relative to `$02955b`
  - `+$1e.l`: sprite/palette remap pointer
  - `+$22.l`: AI/controller routine pointer (`$015574` P1, `$015540` P2, `$0155da` enemy AI, `$015500` spawn/other, `$01eb74`, `$015ba8`, `$0153f0`, `$01e864`)
- **Enemy AI Entry (`$0155da`)**:
  - Checks `+$02.w` lock (`$01542a`), then calls `$015908`, rolls RNG `$0149fa & 7` to occasionally run `$01585c`, calls `$0157f8`, checks `$0156dc` attack condition, and runs `$0159ae` steering — outputting a **synthetic joystick byte `d0`** into the exact same **`$0154de` / `$015ce6`** decoder as players.
  - Because AI is cleanly decoupled from player physics, we can tune:
    - Attack frequency/cooldown (mask/threshold at `$0155f6` / `$01560c`)
    - Simultaneous attacker token limit (prevent cheap off-screen double-teams while keeping groups lively)
    - Knockdown recovery & wake-up invulnerability / flanking behavior
    - Difficulty presets (e.g., Arcade / Balanced / Chill)
- **Live HUD/Game Vars**:
  - `$01cd02.w`: current level (1..5)
  - `$01f32c.l` / `$01f330.l`: P1 / P2 scores
  - `$01f338.b` / `$01f339.b` / `$01f33a.b`: P1 lives / P2 lives / credits
  - `$021e22.w` / `$021e24.w`: camera tile X / fine X (`0, 4, 8, 12`)
  - `$021e26.w` / `$021e28.w`: camera tile Y / fine Y
  - `$010d5e.b`: attract/demo mode flag (`0` = live play, `2` = demo)

---

## 5. Audio & `FILES/DDD` Assets

- **34 files inside `FILES/DDD`** (offset table at `RUNME+$0526`, terminated by `ZZ.TOS` = `$088a06`):
  - **PCM Audio**:
    - `BAR1.DD` (`30,550` B), `LINK1.DD` (`8,746` B), `SCALE.DD` (`102,912` B), `TWIDDLE.DD` (`119,808` B) — loaded at `$080000+` only when `$22000 >= $0c1eb0` (`$020182`). Because `RUNME+$036a` patches `memtop` to `$080000`, `$02017c` loads them temporarily at `$02955c+` where sprite loading at `$030c32+` immediately overwrites them (disabling the in-game music that original 1 MB ST had at `$080000+`). Re-enabling music at a safe RAM window (`$0b8000+` or streaming) brings back the full soundtrack without colliding with HAGA or sprites!
    - `EFFECTS.SND` (`9,026` B, **`FORM 8SVX`** IFF 8-bit PCM) and `FX2.SND` (`17,592` B, raw signed 8-bit PCM) — 13 SFX slots indexed at `$02038a` (`$0298ec..$030081`).
  - **Timer A YM2149 PCM Driver**:
    - Music ISR `$020288` (`$fffa19=5, $fffa1f=4` ≈ 9.6 kHz) and SFX ISR `$020430` (`$fffa1f=8` ≈ 4.8 kHz, `$10` ≈ 2.4 kHz for `$2c3c8`), mapping 8-bit samples through `$020492` (256 × 8-byte YM volume triplets).
    - **Both ISRs hit YM mirrors** (`$0202ba` and `$020462` use `movep.l d6, $0(a6)` with `a6=$ff8800`), causing a bus error on Falcon.
    - **STE DMA Audio Upgrade**: Playing SFX and music via STE DMA (`$ff8901`, 12.5 kHz / 25 kHz) eliminates 9,600 Timer A interrupts/sec, dramatically improves audio fidelity, fixes both Falcon YM mirrors, and supports dropping in upgraded MAME/arcade PCM tracks later!
  - **Graphics / Level Assets**:
    - `TITLE.CRU`, `LEVEL{1,2,3,5}{1,2}.CRU`, `WALK1.CRU`, `WALK2.CRU`, `BIG1.CRU`, `BIG2.CRU`, `BIGBOSS.CRU`, `LINDA.CRU`, `CUTIE.CRU`, `WEAPONS.CRU`, `ANIMATE.CRU`
    - `CHR_MIN.NW1..NW5`, `HAT_MIN.NW1..NW5` (tilemaps / collision / height maps per level)

---

## 6. Recommended Attack Order

1. **Performance (`perf-ste`)**: Replace `$01b0c0` / `$01b44c` / `$01b896` scroll shifts with STE Blitter (or STE HScroll `$ff8265`/`$ff820f` + Timer B split), accelerate `$0125ce` restore & `$01420e`/`$0147d4` sprite blits, dirty-flag HUD draws (`$01faf8`), and lift the 4-VBL cap (`$010536`) to 2 VBLs (25 fps) with matching physics step scaling (or 50 fps scroll!).
2. **Controls (`controls-jagpad`)**: STE JagPad 3-button arcade controls (Punch / Jump / Kick / Pause) + 2-button joystick fallback for P1 & P2.
3. **AI (`ai-tuning`)**: Fairer attacker token limiting, crisper aggression/cooldown tuning, and optional difficulty toggle.
4. **Audio (`audio-dma`)**: Re-enable music on 1 MB+ STE via STE DMA (`$ff8901`) + DMA SFX (fixing Falcon `$0202ba`/`$020462` YM mirrors) — ready for optional MAME arcade audio drop-in.
5. **Optional MAME sprites**: `.CRU` decoder/re-encoder pipeline if arcade sprite replacement is desired.
