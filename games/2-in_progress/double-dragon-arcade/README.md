# Double Dragon Arcade (Native 68000 Atari STE)

A ground-up native 68000 Atari STE port of the Technos *Double Dragon* arcade game (`21j-*` parent set), targeting a **1 MB Atari STE (TOS 1.62)** at **50 fps**.

The patched ST port in `games/2-in_progress/double-dragon/` is parked as-is; this project reads its arcade assets read-only (`alt/mame/ddragon.zip`) and builds a standalone `DDARCADE.PRG` + `DATA/*.BIN` package.

## Current Stage: Mission 1 Vertical Slice

Automated checks pass on `build` and `m1-slice` (open goals: `missions-2-4` and `acceptance`; no release/promotion approval yet).

- **True 1:1 native arcade graphics**: 503 unique 16×16 Mission 1 tiles across 5 arcade screens (`[1, 2, 4]` with BG preset 0 + `[6, 8]` with BG preset 1 → `80×16` tiles, `1,280×256` px, including the `MATIN` garage, `WANTED` posters, `SCOOP MOTO.` VW Beetle, full 3×5 Screen 4 parted dark-green double door (`char[25]` frames `0/1` restoring closed BG tiles cleanly), brick wall break patch, sleeping cat alley, and seamless grey asphalt oil-barrel courtyard) and **204 pre-baked, pre-masked R+L sprites** (Billy Lee including `HEADBUTT0/1`, `HIGHKICK`, real 4-frame back-view ladder climb `f34..37`, 4-frame animated Baseball Bat & Whip walk cycles, and 3-frame Bat swing `f68/69/70`; Williams, Roper, **arcade-accurate purple-bodysuit Linda (`$f115`, palette slot 11 `(13, 3, 14)`)** bare-handed + whip-holding, Abobo, **exact arcade `char[18]` shaded silver-grey/black-outlined whip** — `f22` (`30×15` ground bullwhip), `f0`/`f1` held in hand, and 3-phase crack `WHIP_WIND (f17) → WHIP_ARC (f19) → WHIP_SNAP (f18)` — ground bat, Screen 4 double doors `DOOR_HALF`/`DOOR_OPEN`, hit spark, flashing `GO` arrow) with zero runtime remapping or mask generation.
- **Full 320×200 STE Hardware Scrolling & Blitter Engine**: Full 272-line torus-linear offscreen buffers holding the complete 256-px arcade height, pixel-smooth horizontal `HSCROLL`/`LINEWID` (0-px seam across tile boundaries) + zero-cost smooth vertical scrolling (`cam_y = 0..56`, locked to ground `p1_y` so jumps never bounce the camera), pre-VBL atomic `ste_request_flip` double-buffering (zero flicker or tearing), chunked Blitter HOG (`<= 0.256 ms` per burst — well under the `0.50 ms` IKBD ACIA safety limit), true `sort_y` Y-sorting, and reverse dirty-rect background restore.
- **Weapons & Interactive Stage Elements**:
  - **Baseball Bat** pickup near the `WANTED` wall (`x=340, y=216`, 6 uses) with pre-baked 4-frame animated Billy Bat walk cycle (`BILLY_BAT_WALK0..3`), 3-frame swing (`f68/69/70`), dedicated arcade `cmd $8d` Bat impact SFX, and knockdown drop on hit.
  - **Single-Whip Ownership & Exact `char[18]` Arcade Whip**: Purple-outfit Linda spawns with `EN_WEAPON = WPN_WHIP` only when no whip exists, walks out holding the shaded silver-grey `char[18] f0`/`f1` whip cleanly in her hand (`LINDA_WHIP_WALK0..3`), and cracks it via the 3-phase MCU sequence (`WHIP_WIND (f17) → WHIP_ARC (f19) → WHIP_SNAP (f18)`) with real arcade `cmd $8c` whip crack SFX. On stun, knockback, or KO she drops the exact `char[18] f22` (`30×15`) shaded silver-grey bullwhip and is **permanently disarmed** (`EN_WEAPON = 0`, bare-handed sprites/reach/punch SFX) so only one whip ever exists; Billy picks it up and uses the exact same held & crack sprites.
  - **Climbable Ladders & Upper Roof Ledge**: Both Screen 4 ladders (`LAD1_X=523`, `LAD2_X=777`) climb smoothly at `1 px/frame` using the real 4-frame arcade back-view climb cycle (`f34..37`) onto the walkable upper concrete roof ledge (`x=512..832`, `y=76..94`) with vertical scrolling up to `cam_y=0` and clean drop-offs back to street level.
- **Zero-Black-Bar Transparent Arcade HUD Overlay** (matched directly to the 1987 arcade screen, zero Timer B raster splits):
  - **Full `320×200` Playfield**: Level art spans the entire screen from scanline `0` to `199` with zero black top or bottom bars.
  - **Top Overlay (`y=0..15`)**: Row 0 `1P 000000   HI 20000   2P        0` (crisp white glyphs with pure-black 1-px drop-shadow over live scrolling level art); Row 1 gold `TIME` + bright cyan countdown centered + white `INSERT COIN` right (or `MISSION 1 CLEAR!` / `GAME OVER`).
  - **Bottom Overlay (`y=184..199`)**: Exact `21j-5` ROM 16×16 **Billy & Jimmy face portraits**, tall cyan `1P`/`2P` lives digits, symmetrical 64×10 white-framed **5-block blue/black arcade energy bars**, and centered `CREDIT 1` overlaid directly over the scrolling cobblestones.
  - **Cached HUD + Direct Tile-Slice Cleansing**: Skips HUD restore/redraw entirely when camera/HUD state is unchanged and no sprite overlaps `y < 16` or `y >= 184`; when dirty, cleanses exact old HUD sub-rects directly from `M1_MAP`/`M1_TILES` via LUTs with zero save pass.
- **Bit-Accurate 4-Op YM2151 (OPM) Music & Zero-Latency Arcade ADPCM SFX**:
  - **Music (`ARC_MUS.BIN`, 13 instruments, 4 canonical arcade songs)**: Synthesized directly from `21j-0-1`'s 37-byte YM2151 (OPM) patch registers using exact `$8a18` `TL` math, exact Yamaha `4π` rad modulation depth, 2-sample `FB` shift, real `AR`/`D1R` and verified inverted `D1L = 15 - (v[33+i] >> 4)` envelopes (`21j-0-1 $8250`), pure brickwall FFT anti-aliasing (zero `H1` clamping), 1,536-sample (`lp_cyc=16`) loop buffers, and real YM2151 OPM drums (`$de77/$de52/$de2d/$dde3`). Mixed directly into a 12,517 Hz mono STE DMA ring (`DMA_MODE = $81`, matching the 1987 mono arcade cabinet) with adaptive Ch 0 `1×`/`2×` stepping. Canonical `21j-1.26` song assignment: **Title = Song `0` (`cmd $01`)**, **Mission 1 = Song `1` (`cmd $09` City Slums)**, **Mission Clear = Song `2` (`cmd $0c`)**, **Wave 4 Boss = Song `3` (`cmd $0e`, with `ch4` `$da6b` Slap Bass track)**.
  - **SFX (`ARC_SFX.BIN`, 13 samples, verified 0 ms RMS-window onset)**: Extracted directly from `21j-6`/`21j-7` at exact `21j-0-1 $8966` page boundaries with 8 ms RMS-window onset trimming (fixing the truncated silent hit bug!) and punchy gain (`peak = 70..78` vs `52` air swing): `cmd $82` (`SFX_HIT`), `cmd $8f` (`SFX_HIT_HEAVY`), `cmd $8d` (`SFX_BAT_HIT`), `cmd $8c` (`SFX_WHIP`), `cmd $81`, `cmd $90` whoosh, `cmd $9a` pickup, `cmd $98`/`$91` male/female deaths, `cmd $83` explosion, `cmd $84` wall smash, zero Timer A overhead (`tacr == 0`).
- **4 Mission 1 Waves**:
  - Wave 1 (`cam_x = 160`): 2× Williams + Roper
  - Wave 2 (`cam_x = 440`): Full 3×5 Screen 4 double door (`char[25]`) opens `CLOSED → HALF → OPEN → HALF → CLOSED` (Y-sorted behind Linda, restoring exact BG tiles on close) as **Linda (whip)** walks straight out + Williams + Roper near the VW Beetle
  - Wave 3 (`cam_x = 560`): Abobo bursts through the brick wall (`wall_brk = 1`) + Williams backup
  - Wave 4 (`cam_x = 960`): Courtyard showdown (Abobo + Linda + Roper) → Mission 1 Clear
- **Title Screen Credit**: `NATIVE 68K STE V0.1 - DAD_PRG`.

## Controls

| Action | Keyboard | ST Joystick (Port 1) | STE JagPad (Port A) |
| --- | --- | --- | --- |
| Move | Arrow keys | Stick | D-pad |
| Punch / Pickup Weapon / Knee Bash | `Z` | Fire | `C` |
| Jump (ground-locked camera) | `X` | — | `B` |
| Climb Ladder (Screen 4) | `Up` / `Down` at ladder | Stick Up/Down | D-pad Up/Down |
| Kick (2-hit High Roundhouse combo) | `C` | — | `A` |
| Back Elbow Smash | `Z`+`X` chord (4-frame forgiveness) or Opp Dir + `Z` (6-frame turn grace) | Opp Dir + Fire | `C`+`B` or Opp Dir + `C` |
| Headbutt | Double-tap `Left` or `Right` | Double-tap Left/Right | Double-tap Left/Right |
| Jump Kick | `X` + `Z`/`C` | — | `B` + `A`/`C` |
| Hair-Grab Lock | Walk into stunned enemy | Walk into stunned enemy | Walk into stunned enemy |
| Shoulder Throw | Opp Dir + `Z`/`C` (or 3rd knee) in lock | Opp Dir + Fire in lock | Opp Dir + `C`/`A` in lock |
| Start / Restart | `Space` / `1` / `Z` | Fire | Option / `C` |
| Pause | `P` | — | Pause |
| Quit to Desktop | `Esc` | — | — |

## Architecture & Source Files

- `src/main.s` — GEMDOS `Mshrink`, aligned `Malloc` buffers, `DATA\*.BIN` loader, `DDARDBG0` debug block
- `src/defs.inc` — Hardware registers, buffer geometry, gameplay/enemy state enums, SFX indices
- `src/sprite_ids.inc` — Auto-generated sprite ID table (`SPR_COUNT = 204`)
- `src/ste_hw.s` — `_MCH` detect, VBL handler (zero Timer B splits), pre-VBL atomic `ste_request_flip`, `blt_go_nh` / chunked `<= 0.256 ms` HOG `blt_go_safe_y`
- `src/input.s` — IKBD, ST joystick, and STE JagPad polling
- `src/render.s` — Torus-linear 320×200 tilemap scroll, pre-masked 1:1 sprite Blitter (exact `FXSR`/`NFSR` math), `sort_y` insertion sort, dirty-rect restore, cached zero-black-bar transparent HUD overlay with direct tile-slice cleansing (`cleanse_hud_rect` / `hud_blit_chunk`)
- `src/combat.s` — Billy Lee moveset, ground-locked jump physics (`p1_vz=p1_z=6`), climbable ladders + roof ledge, weapons pickup/use/drop, 6-frame `p1_turn_grace` Back Elbow, 18-frame double-tap Headbutt, hair-grab → knee bash → shoulder throw
- `src/enemy.s` — Wave director, wall-break trigger, Williams/Roper/Linda/Abobo AI & rendering
- `src/game.s` — 50 fps main loop, hitstop, flashing `GO` arrow, pause/clear/game-over flow
- `src/audio.s` — Relocatable 6-channel 12,517 Hz direct-to-ring mono STE DMA music + ADPCM SFX driver (adaptive Ch 0 `1×`/`2×`)

## Memory Budget (1 MB Atari STE)

- `DDARCADE.PRG`: 39,563 B on disk (text/data/bss ~22 KB in RAM + 4 KB stack/basepage)
- `DATA/` (8 files): 439,363 B (429.1 KB)
  - `M1_TILES.BIN` (64,384 B), `M1_MAP.BIN` (2,732 B), `M1_SPR.BIN` (265,408 B), `HUD_FONT.BIN` (2,688 B — 8×8 font + 16×16 Billy/Jimmy portraits + 6 symmetrical 64×10 framed 5-block HP bars), `M1_PAL.BIN` (64 B), `TITLE.BIN` (32,032 B), `ARC_MUS.BIN` (42,659 B), `ARC_SFX.BIN` (29,396 B)
- Runtime buffers (`BUF0`/`BUF1` 272-line, `SAVE0`/`SAVE1`, `VOL_TBL`, `DMA_RING` 1,000 B mono, `TITLE_SCR`): ~175 KB
- **Total estimated footprint**: **~625.3 KB** (~399 KB gross headroom before TOS)

## Building & Running

Requires `python3` (with Pillow) and `vasmm68k_mot`.

```bash
# Regenerate DATA/*.BIN + assemble build/game/DDARCADE.PRG
python3 tools/build.py

# Run Mission 1 vertical slice checks via Gamebench
./gb autopilot double-dragon-arcade

# Launch in Hatari (builds PRG if needed, skips asset regen)
./tools/run.sh [ste|st|megaste|tt|falcon] [extra hatari args...]
./tools/run_ste.sh      # 1 MB STE, TOS 1.62 (default target)
./tools/run_st.sh       # 1 MB ST, TOS 1.04
./tools/run_megaste.sh  # 4 MB Mega STE, 16 MHz, TOS 2.06
./tools/run_tt.sh       # 4 MB TT, 32 MHz, TOS 3.06
./tools/run_falcon.sh   # 14 MB Falcon, TOS 4.02
./tools/run_vhd.sh      # Boot latest dist/*_vhd*.zip via ACSI (once packaged)
```

## Verified Metrics (`build-742436fd0a35` / `m1-slice-aa76551ed441`)

- Cold boot on 1 MB STE (`TOS_1_62.img`), `mode=0`, `dma_run=1`, `song=0` (`cmd $01` Main Theme on Title), `tacr=0`; Mission 1 switches to `song=1` (`cmd $09` City Slums)
- Full `320×200` Transparent Arcade HUD Overlay verified live (ZERO black bars, zero Timer B splits): Top overlay (`1P 000000  HI 20000  2P 0` + `TIME` + `INSERT COIN`, `hud_nonblack_ratio=0.8105`), Bottom overlay (`Billy 16×16 face + lives + 5 framed blocks`, `CREDIT 1`, `Jimmy 16×16 face + 0 + 5 empty blocks`, `bot_hud_nonblack_ratio=0.9752`), zero flicker and zero trailing bar artifacts
- `fps_idle=48.86`, `fps_scroll=36.87`, `HSCROLL CHECK spread=0` px (`world_x=257` across all 8 `cam_x = 0, 8, 15, 16, 17, 31, 32, 33`)
- Vertical camera scroll: `cam_y up=20 -> dn=56 (dy=36)`, roof ledge `cam_y=0`
- Hit SFX onset verified on `ARC_SFX.BIN` (first 40 ms RMS): `SFX_HIT` (`cmd $82`, `rms40=25.78, pk=76`), `SFX_BAT_HIT` (`cmd $8d`, `rms40=29.75, pk=78`), `SFX_HIT_HEAVY` (`cmd $8f`, `rms40=36.56, pk=78`), `SFX_WHIP` (`cmd $8c`, `rms40=10.58, pk=76`)
- Controls verified live: Punch (`Z`), Kick (`C`), Jump (`X`, `z=36`, zero camera bounce & ground `p1_y` unchanged), Jump Kick (`X+C`), Back Elbow (`Z+X` chord), Headbutt (double-tap `Right`, `hb_sfx=+1`)
- Purple Linda, Exact `char[18]` Arcade Whip & Disarm verified live: Linda spawns in vivid purple (`$f115`) holding shaded silver-grey `f0` whip (`EN_WEAPON=2`), drops exact `30×15` `char[18] f22` shaded silver-grey bullwhip & is permanently disarmed (`after=0`, `linda_post=0`), Billy picks it up (`billy_wpn=2`) and cracks `WHIP_WIND (f17) → WHIP_ARC (f19) → WHIP_SNAP (f18)`
- Weapons, Door & Ladders verified live: ground Baseball Bat pickup (`p1_weapon=1` at `(340, 216)`), animated Bat walk (`dx=54`, `diff_pixels=6660`, zero sliding), Screen 4 double door open & seamless close (`door_t=37->0`), Ladder climb (`PST_CLIMB`, `1 px/frame`, `f34..37`) up onto upper roof ledge (`p1=(523, 78)`, `cam_y=0`)
- Natural hair-grab lock & shoulder throw (`grabbed=True, threw=True, assist=False`), Wave 3 Abobo wall break (`wall_brk=1`), seamless Screen 6→8 alleyway/courtyard capture, and clean `Esc` exit verified.

## Next Milestones

- `missions-2-4`: Port Missions 2, 3, and 4 arcade tiles, maps, enemy rosters, hazards, and bosses
- `acceptance`: Full multi-mission playability, standalone `.vhd` packaging (`tools/make_game_vhds.py`), floppy evaluation, and pre-release real-hardware checklist
