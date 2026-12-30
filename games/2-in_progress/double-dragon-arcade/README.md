# Double Dragon Arcade (Native 68000 Atari STE)

A ground-up native 68000 Atari STE port of the Technos *Double Dragon* arcade game (`21j-*` parent set), targeting a **1 MB Atari STE (TOS 1.62)** at **50 fps**.

The patched ST port in `games/0-abandoned/double-dragon/` is parked as-is; this project reads its arcade assets read-only (`alt/mame/ddragon.zip`) and builds a standalone `DDARCADE.PRG` + `DATA/*.BIN` package.

## Current Stage: Mission 1 Vertical Slice + Phase 1A Complete

Automated checks pass on `build` (`build-31e3187bd712`) and `m1-slice` (`m1-slice-bb63ea660b1f`) on 1 MB STE (TOS 1.62). Open goals: Phase 1B (2P co-op + friendly fire), Phase 1C (scroll FPS & audio polish), `missions-2-4`, and `acceptance`; no release/promotion approval yet.

- **Split Dual-Bank Sprite Architecture & Lossless 68k Palette Remapping (Phase 1A)**:
  - Resident **`CORE_SPR.BIN`** (`304,860 B`, 261 sprites, bit 15 = `0`) holds Billy/Jimmy base, Williams (`char[8]`), unified Roper base (`char[9]` `sp[3]`), Purple Linda (`char[10]`, `$f115`), weapons (Bat, Knife, exact `char[18]` whip), oil drums, hit spark, and `GO` arrow.
  - Streamed **`M1_SPR.BIN`** (`123,764 B`, 70 sprites, bit 15 = `1`) holds Mission 1-only Wall-Break Bald Tan Abobo (`char[4]`), Courtyard Boss Black Mohawk Abobo (`char[7]`), Wall Break burst (`char[30]`), Screen 4 double doors (`char[25]`), and Marian kidnapping cutscene (`char[31]`). Managed via `mission_load` / `mission_unload` (`Mfree` between missions).
  - Exact mask-blob and pixel-blob deduplication (`17,640 B` saved across banks) + zero-cost optional **68000 bitplane color remapping** into a `3,072 B` scratch buffer (`SPR_REMAP_JIMMY` `{8→7, 12→10, 13→9}` unlocks **Jimmy Lee** & M2 boss **Jeff** for 0 B extra sprite RAM; `SPR_REMAP_WROPER` `{6→5, 7→6, 10→7, 12→4, 13→4}` generates **White Roper** from Black Roper, saving `~57 KB`).
- **True 1:1 native arcade graphics**: 530 unique 16×16 Mission 1 tiles (`M1_TILES.BIN`, 67,840 B) across 5 arcade screens (`[1, 2, 4]` with BG preset 0 + `[6, 8]` with BG preset 1 → `80×16` tiles, `1,280×256` px, including the `MATIN` garage, `WANTED` posters, `SCOOP MOTO.` VW Beetle, full 3×5 Screen 4 parted dark-green double door restoring closed BG tiles cleanly, brick wall break patch, sleeping cat alley, and seamless grey asphalt oil-barrel courtyard) and **331 unique pre-masked R+L sprites across both banks** (zero runtime mask generation).
- **Full 320×200 STE Hardware Scrolling & Blitter Engine**: Full 272-line torus-linear offscreen buffers holding the complete 256-px arcade height, pixel-smooth horizontal `HSCROLL`/`LINEWID` (0-px seam across tile boundaries) + smooth vertical camera framing (`cam_y` clamped `[20, 56]` on street, `0` on roof ledge, locked to ground `p1_y` so jumps never bounce the camera), pre-VBL atomic `ste_request_flip` double-buffering (zero flicker or tearing), chunked Blitter HOG (`<= 0.256 ms` per burst — well under the `0.50 ms` IKBD ACIA safety limit), true `sort_y` Y-sorting, and reverse dirty-rect background restore.
- **Arcade-Accurate Combat, AI & Weapon Pickups** (verified directly from `21j-1.26` / `21j-2-3.25` ROMs):
  - **Street curb & hair-grab/throw**: Screen 1–2 curb `y=192`, Screen 4 curb `y=184`; shared-MCU hair-grab lock & shoulder throw (`c8 f84`, `c0 f85/86/88`).
  - **Enemy ground punches & airborne jump kick**: Fixed grounded flying-kick bug (`char[8]`/`char[9]` have no standing kick in ROM — only Abobo `f70` does). Ground melee alternates right punch (`f19`), left punch (`f22`), and Williams uppercut (`f46`); mid-range uses airborne `EST_JUMPKICK` (`f24→f25`, `EN_VZ=6`, `EN_VX=±3`) with anti-air knockdowns.
  - **Player crouch pickup & oil drum lift** (`21j-2-3.25` Bank 1 `$675F–$67AC` + `$6883`, `21j-1.26 $9DEC`/`$A418`/`$A478`): Light weapons (Bat, Whip, Knife) use an 8-tick one-knee crouch (`PST_PICKUP`, `f16`), attaching at tick 8 only if unclaimed; heavy red oil drums use immediate attach + 12-tick 3-frame lift (`PST_LIFT`, `f71→f72→f73`).
  - **Enemy 32-tick weapon pickup AI** (`21j-1.26 $B9C0`, `21j-2-3.25` Bank 1 `$519C–$526C`, `$4621–$4679`, `$5DFC`): Exact `$526C` allow-lists — Williams (`Bat`, `Knife`), White/Black Roper (`Oil Drum`, `Bat`, `Knife`), Linda (`Whip` only), Bald/Black Abobo (`Oil Drum` only). AI Mode 3 walks to weapon, kneels 8 ticks (`EST_PICKUP`, `f16`) or lifts 12 ticks (`EST_LIFT`, `f71→f72→f74`), and supports enemy Bat swing (`f68`/`f69`), Knife throw (`f49`/`f50`), and rolling Oil Drum throw (`WP_ACTIVE = 3`).
  - **Single-Whip Ownership**: Purple-outfit Linda spawns with `EN_WEAPON = WPN_WHIP` only when no whip exists; on stun, knockback, or KO she drops the exact `char[18] f22` (`30×15`) shaded silver-grey bullwhip and is **permanently disarmed** (`EN_WEAPON = 0`).
  - **Climbable Ladders & Upper Roof Ledge**: Both Screen 4 ladders (`LAD1_X=523`, `LAD2_X=777`) climb smoothly at `1 px/frame` (`f34..37`) onto the walkable upper concrete roof ledge (`x=512..832`, `y=76..94`, `cam_y=0`) with clean drop-offs back to street level.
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
  - Wave 3 (`cam_x = 560`): Bald Tan Abobo (`char[4]`) bursts through the brick wall (`wall_brk = 1`) + Williams backup
  - Wave 4 (`cam_x = 960`): Courtyard showdown — knife-carrying Black Roper (`char[9]` `sp[3]`), White Roper, Linda, oil drums, and delayed boss **Black Mohawk Abobo (`char[7]`, Boss Theme Song 3)** → Mission 1 Clear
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
- `src/sprite_ids.inc` — Auto-generated dual-bank sprite ID & remap table (`SPR_CORE_COUNT = 261`, `SPR_M1_COUNT = 70`, `SPR_BANK_M1 = $8000`, `SPR_REMAP_JIMMY = $1000`, `SPR_REMAP_WROPER = $2000`)
- `src/ste_hw.s` — `_MCH` detect, VBL handler (zero Timer B splits), pre-VBL atomic `ste_request_flip`, `blt_go_nh` / chunked `<= 0.256 ms` HOG `blt_go_safe_y`
- `src/input.s` — IKBD, ST joystick, and STE JagPad polling
- `src/render.s` — Torus-linear 320×200 tilemap scroll, pre-masked 1:1 sprite Blitter (exact `FXSR`/`NFSR` math), `sort_y` insertion sort, dirty-rect restore, cached zero-black-bar transparent HUD overlay with direct tile-slice cleansing (`cleanse_hud_rect` / `hud_blit_chunk`)
- `src/combat.s` — Billy Lee moveset, ground-locked jump physics (`p1_vz=p1_z=6`), climbable ladders + roof ledge, weapons pickup/use/drop, 6-frame `p1_turn_grace` Back Elbow, 18-frame double-tap Headbutt, hair-grab → knee bash → shoulder throw
- `src/enemy.s` — Wave director, wall-break trigger, Williams/Roper/Linda/Abobo AI & rendering
- `src/game.s` — 50 fps main loop, hitstop, flashing `GO` arrow, pause/clear/game-over flow
- `src/audio.s` — Relocatable 6-channel 12,517 Hz direct-to-ring mono STE DMA music + ADPCM SFX driver (adaptive Ch 0 `1×`/`2×`)

## Memory Budget (1 MB Atari STE)

- `DDARCADE.PRG`: 57,590 B on disk (`text=31,386`, `data=0`, `bss=2,132`, `sym=25,158`)
- `DATA/` (9 files): 606,253 B (592.0 KB on disk, **560.7 KB resident** after freeing temp `TITLE.BIN` & `M1_PAL.BIN`)
  - Resident core: `CORE_SPR.BIN` (304,860 B), `HUD_FONT.BIN` (2,688 B), `ARC_MUS.BIN` (42,659 B), `ARC_SFX.BIN` (29,396 B)
  - Streamed Mission 1 bank: `M1_SPR.BIN` (123,764 B), `M1_TILES.BIN` (67,840 B), `M1_MAP.BIN` (2,950 B), `M1_PAL.BIN` (64 B — freed after copy)
  - Temp: `TITLE.BIN` (32,032 B — freed via GEMDOS `Mfree` after title copy)
- Runtime buffers (`BUF0`/`BUF1` 272-line, `HUD_BUF`/`HUD_BOT` + masks, `BANNER_BUF`, `SAVE0`/`SAVE1` 24 KB ea., `HUD_SAVE0/1`, `VOL_TBL`, `DMA_RING`, `TITLE_SCR`, `SPR_REMAP_BUF` 3 KB): ~208 KB
- **Total estimated footprint**: **818,619 B (~799.4 KB, ~225 KB gross headroom before TOS)**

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

## Verified Metrics (`build-31e3187bd712` / `m1-slice-bb63ea660b1f`)

- Cold boot on 1 MB STE (`TOS_1_62.img`) with dual-bank `CORE_SPR.BIN` + streamed `M1_SPR.BIN` (`mode=0`, `dma_run=1`, `song=0`, `tacr=0`; Mission 1 `song=1`, Boss `song=3`, Clear `song=2`)
- Full `320×200` Transparent Arcade HUD Overlay verified live (zero black bars, zero Timer B splits)
- `fps_idle=47.13`, `fps_scroll=36.17`, `HSCROLL spread=0` px
- Live 68k bitplane palette remapper verified: `JIMMY REMAP: billy=(blue=124,crim=79) -> jimmy=(blue=0,crim=203)` (`09_jimmy_remap.png`), White Roper via `SPR_REMAP_WROPER` (`03c_grab_roper_clean.png`, `07c_wave4_courtyard_grunts.png`), Black Roper base (`03d_grab_rblk_clean.png`), streamed M1 bank Abobos & wall-break (`06_abobo_wall.png`, `07d_wave4_black_abobo.png`)
- Enemy attacks verified live: `ground_atk=4`, `jk_triggered=True`, `jk_max_z=35`, `jk_landed=True`
- Player & enemy weapon pickups verified live: `BAT PICKUP: p1_weapon=1 saw_crouch=True`, `WHIP DISARM: before=2 after=0`, `WHIP PICKUP: billy_wpn=2 linda_post=0`, `ENEMY BAT PICKUP: linda_claimed=False will_crouched=True will_got_bat=True`, `ABOBO BARREL PICKUP: saw_lift=True got_barrel=True threw_barrel=True`
- Stage & mission loop verified live: Opening Garage Shutter + Marian kidnapping cutscene, `BARREL`, `WAVE 3` wall break, `WAVE 4 ROSTER`, `LADDER/ROOF`, `MISSION CLEAR`, `GAMEOVER RESTART`, and clean `Esc` exit
- Known polish items: `GRAB/THROW` live run had `grabbed=True threw=False` (interrupted by Wave 1 enemy during lock); during ticks `0..3` (`f71`) of `PST_LIFT`/`EST_LIFT`, the standing oil drum is not yet drawn in front of the lifter's hands; live `.wav` audio audit due for re-run in Phase 1C

## Next Milestones

See [ROADMAP.md](ROADMAP.md) for the full 5-phase plan to complete the 4-mission arcade port on 1 MB STE:

- **Phase 1 (Strengthen Mission 1 Vertical Slice)**: Sprite palette-remap sharing (freeing `~150+ KB` of duplicate RAM) + `CORE`/`M{1..4}` per-mission streaming, mandatory **2-Player simultaneous co-op (Billy & Jimmy) with arcade friendly fire**, scroll FPS optimization toward `45–50 fps` under 2P load, `f71` drum-lift overlay, and live `.wav` audio audit
- **Phase 2 (`missions-2-4`)**: Mission 2 (Industrial Factory, hazards, boss Jeff)
- **Phase 3 (`missions-2-4`)**: Mission 3 (Woods, Bridge & Cave, Green Abobo / cave boss)
- **Phase 4 (`missions-2-4`)**: Mission 4 (Shadow Boss Hideout, traps, Machine-Gun Willy, Ending, and **2P Final Duel**)
- **Phase 5 (`acceptance`)**: Full multi-mission audio & playability verification, `enhanced by dad_prg vX.Y` title credit, standalone `.vhd` / floppy packaging, and real-hardware pre-release checklist
