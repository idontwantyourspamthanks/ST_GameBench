# Brutal Kick Off (v1.0)

**Two Brains in One Skull** — an Atari STE hybrid fusing **Kick Off 2 + World Cup 90** (`KO2STE` triple-buffered Blitter + STE hardware scrolling engine) with **Speedball 2: Brutal Deluxe** via **True Dual-Binary Co-Execution**: Speedball 2's actual relocated 68000 simulation and YM2149 PSG SFX engine execute live inside 2 MB+ STE RAM alongside Kick Off 2.

## Arena & Hybrid Rules

- **Half-Steel / Half-Grass Pitch** with a Timer B HBL halfway-line palette split (`colors 0..7` swapped per half, leaving shared sprite palette `8..15` untouched across the seam) and a **T-shaped live vector radar**:
  - **North Half — Speedball 2 Steel Deck** (`640×544` px, `X=136..776, Y=152..696`): `96` px armored steel goal cage (`408..504`), `136` px gold/black step-in bulkheads at `Y=696`, Bounce Dome, 5-star banks, multiplier ramps, warp portals, electro-bumpers, halfway chuter, and Medic stretcher robots. **Lawless rules**: steel wall ricochets with YM2149 clang, no throw-ins, corners, offsides, or fouls; knocked-out KO2 footballers are sidelined for 10 seconds (500 VBLs) while SB2 medic bots carry them off.
  - **South Half — Kick Off 2 Grass Pitch** (`912×696` px, `X=0..912, Y=696..1392`): `96` px KO2 goal (`408..504`), Amiga textured turf, classic throw-ins, corners, and goal kicks. **Refereed rules**: the live KO2 Referee calls real fouls (`FOUL BY ...`), free kicks, penalties, and yellow/red cards when Brutal Deluxe cyborgs hack down footballers on grass.
- **Asymmetric Teams & Morphing Ball**:
  - **Team A**: `16×16` Kick Off 2 footballers (native KO2 physics, AI, and referee).
  - **Team B**: `32×32` Brutal Deluxe cyborgs (relocated Speedball 2 68000 physics, AI, tackling, throwing, dome/warp gimmicks, and medic bots).
  - **Ball**: morphs between chrome/electro Speedball (Steel North or held by Brutal Deluxe) and classic leather Kick Off 2 ball (Grass South).
- **Unified Speedball-Scale Scoring**:
  - `10` pts/goal for both teams (scaled by active `1× / 1.5× / 2×` multiplier), `+2` bounce dome/star bonuses, `+10` all-5-stars bonus, and `+10` injury knockouts.
- **Simultaneous Dual-Chip Audio**:
  - All 17 Kick Off 2 Amiga PCM samples via STE 8-bit DMA (`BKOSND.SND`).
  - Relocated Speedball 2 YM2149 PSG SFX engine running simultaneously on VBL (`psgcheck.py`: 0 violations, 0 warnings; YM2149 reg 7 direction bits 6/7 atomically restored after KO2's parallel-port joystick read).
- **Loading Screen (`KICKOFF2.PCH`)**: custom flicker-free 320×200 Atari STE PhotoChrome artwork (`assets/loading_screen.png` -> `tools/build_loading_screen.py`, flags `$83c1`, per-scanline 16-color STE palette) depicting **BRUTAL KICK OFF** with a discreet `enhanced by dad_prg v1.0` credit in the bottom-right corner.
- **Title Screen Credit**: discreet `brutal kick off - enhanced by dad_prg v1.0` credit in the upper-right of the title screen.

## Meta-Game, Teams & Match Modes

- **Single Game Defaults**: **BRIGHTON & HOVE** (Kick Off 2, Blue & White vertical stripes, 11 players: `P.KEELEY`, `G.CHIVERS`, `I.CHAPMAN`, `S.GATTING`, `N.BISSETT`, `M.BARHAM`, `R.WILKINS`, `J.BYRNE`, `G.NELSON`, `K.BREMNER`, `M.SMALL`, plus subs `R.CODNER`, `D.DUBLIN`) vs **BRUTAL DELUXE** (Speedball 2, Electric Blue `$0147`, 9 active players: `BARRY`, `COLIN`, `JUSTIN`, `NIGEL`, `DARREN`, `GRAHAM`, `ARNOLD`, `ROBIN`, `TREVOR`, plus subs `STUART`, `GORDON`, `KEVIN`). Options reloads automatically preserve these named teams.
- **The League, The Cup & Int. Friendly (4 KO2 + 4 SB2 teams)**:
  - **Kick Off 2 (11 players)**: `BRIGHTON`, `ENGLAND`, `ITALY`, `GERMANY`.
  - **Speedball 2 (9 players)**: `BRUTAL DELUXE` (`$0147` Electric Blue), `REVOLVER` (`$0075` Cyan-Teal), `STEEL FURY` (`$0711` Crimson), `SUPER NASHWAN` (`$0750` Imperial Gold) — each with authentic Speedball 2 star rosters (`JAMS`, `NORMAN`, `CAZA`, `WEISS`, `GARRIK`, `ROSCOPP`, `MONTEZ`, `SHORN`, `QUISS`, `QUAID`, `ROCCO`, `LUTHOR`, `JENSON`, `COOPER`, `STAVIA`, `MIDIA`, `SELINE`, `BODINI`).
- **Unified 4-Mode Match Dispatcher (`$01f8d2`)**:
  - **Mode 0 — KO2 vs KO2** (11v11 native Kick Off 2 on the hybrid Steel/Grass pitch, with Bounce Dome + 50 Hz North Steel pinball elements and 10-pt goals).
  - **Mode 1 — KO2 vs SB2** (11 Kick Off 2 vs 9 Speedball 2 cyborgs).
  - **Mode 2 — SB2 vs KO2** (9 Speedball 2 cyborgs as Home Team A vs 11 Kick Off 2 footballers as Away Team B).
  - **Mode 3 — SB2 vs SB2** (9v9 native dual-team `SB2SIM.SB2` co-execution with viewport culling and Plane-0 `13 -> 12` rival armor remap so both teams wear distinct signature colors).
- **Strict 9-Player Speedball 2 Count**: Speedball 2 teams strictly deactivate slots 9 and 10 across walkout, deadball, radar, and open play while Kick Off 2 teams field all 11 players.
- **Practice / Training Team Selector**: Choosing **PRACTICE** opens a native two-team selector letting you play as **KICK OFF 2** (`BRIGHTON`, 11 players vs lone GK) or **SPEEDBALL 2** (`BRUTAL DELUXE`, 9 cyborgs controlled by J1 vs lone GK).

## 2 MB+ STE Memory Map

| Address Range | Asset / Region | Size | Purpose |
| :--- | :--- | ---: | :--- |
| `$082000` | `SB2SIM.SB2` | 23,848 B | Relocated Speedball 2 68000 simulation & YM2149 SFX engine |
| `$08c000` | `SB2_STATE` | 24,064 B | Live Speedball 2 simulation state (copied from `$094000` on match start) |
| `$094000` | `SB2STA.SB2` | 24,064 B | Pristine rebased Speedball 2 state snapshot |
| `$0a5000` | `BKOSPR16.SPR` | 23,040 B | 90 × 256 B 16×16 Speedball 2 sprite slots |
| `$0ab300` | `BKO_SPR32_LIST` | 128 B | Active 32×32 sprite draw queue (16 × 8 B) |
| `$0ab380` | `BKO_REM_P0` | 128 B | Plane-0 `13 -> 12` rival armor color remap scratch buffer (Mode 3) |
| `$0c0000` | K2LA stager | — | Boot-time asset loader stub installed by patched `FILES/K2LA` |
| `$16a000` | `BKOSTE.STE` | 24,406 B | Main hybrid engine, Timer B split, 32×32 Blitter, meta-game & 4-mode bridge (max 64 KB) |
| `$17a000` | `BKO_PIT_BUF` | 64,544 B | Active hybrid pitch (`BKOPIT0..3.STE` loaded on match start) |
| `$18a000` | `BKOSPR32.SPR` | 76,544 B | 147 × 512 B plane-grouped 32×32 Brutal Deluxe sprites (+ 1,280 B header) |
| `$19d000` | `BKOSND.SND` | 22,376 B | 17 Kick Off 2 Amiga PCM samples for STE DMA playback |
| `$280100` | HAGA cache (STE/Mega STE) | — | 4 MB STE / Mega STE whole-game RAM cache (`'FORM'`) |
| `$300100` | HAGA cache (Falcon 030) | — | 14 MB Falcon 030 whole-game RAM cache |

## Requirements & Verified Hardware Matrix

Requires a **2 MB+ Atari STE, Mega STE, or Falcon 030** (TOS 1.62 / 2.06 / 4.02). TT 030 and 1 MB plain ST fall back cleanly to Classic ST Kick Off 2.

| Configuration | Result |
| :--- | :--- |
| **2 MB STE** (TOS 1.62, 8 MHz, DMA audio) | PASS — 5+ min AI-vs-AI soak at **33.5–36.7 fps**, 2,808 SB2 ticks, 124 wall ricochets, 18 dome/warp impulses, injury KO + medic bots, 1P input, halftime end-swap, grass foul (`FOUL BY J.STEEL`), `psgcheck` **0 violations / 0 warnings** |
| **4 MB STE** (TOS 1.62, 8 MHz, GEMDOS + cold-boot `.vhd`) | PASS — `STE_BIG_RAM=1`, `$082000=$600001ac`, HAGA cache `$280100='FORM'`, cold-boot `.vhd` auto-launches `C:\BRUTALKO\RUNME.TOS` into live match (`ok=1`, `ticks=26`), `psgcheck` **0 violations / 0 warnings** |
| **4 MB Mega STE** (TOS 2.06, 16 MHz config, GEMDOS + cold-boot `.vhd`) | PASS — `STE_BIG_RAM=1`, `$082000=$600001ac`, HAGA cache `$280100='FORM'`, cold-boot `.vhd` auto-launches via `NEWDESK.INF`, `psgcheck` **0 violations / 0 warnings** |
| **14 MB Falcon 030** (TOS 4.02, 16 MHz) | PASS — ST-Low VIDEL mode, crossbar DMA `$ff8930=$0001` / `$ff8936=$0003`, live match ticks verified, `psgcheck` **0 violations / 0 warnings** |
| **4 MB TT 030** (TOS 3.06, 32 MHz, `--mmu true`) | PASS — clean Classic ST fallback (`STE_BIG_RAM=0`), no crash |
| **1 MB ST** (TOS 1.04, 8 MHz) | Supported clean Classic ST fallback |

## Controls

- **Menus**: Standard Kick Off 2 menu navigation (Joystick / Arrow keys + Fire / Right Ctrl / Space).
- **In-Match**: Joystick / Keys + Fire.
- **`Esc`**: Return to menu.
- **`H`**: Toggle **50 Hz / 60 Hz** display refresh during match play.

## Build, Package & Record

```sh
python3 tools/bkopatch.py         # rebuilds BKOPIT0..3.STE, BKOSPR32/16.SPR, BKOSND.SND, SB2SIM/STA.SB2, KICKOFF2.PCH, BKOSTE.STE -> build/game/
bash tools/package.sh             # builds dist/BrutalKickOff_v1.0_HD.zip and standalone 8 MB dist/BrutalKickOff_v1.0_VHD.zip
python3 tools/record_ai_match.py  # records a 50 fps AI-vs-AI match with dual-chip audio
```

## Hatari Launcher Suite (`tools/run*.sh`)

All launchers respect `HATARI` (defaults to `/home/ryan/Code/AtariST/hattari/build/src/hatari`, falling back to `hatari` on `PATH`; `HATARI=echo` works for dry runs).

| Script | Description |
| :--- | :--- |
| `tools/run.sh [ste\|st\|megaste\|tt\|falcon\|orig] [args...]` | Main GEMDOS dispatcher (rebuilds patched tree; default `ste` 2 MB) |
| `tools/run_ste.sh [args...]` | 2 MB Atari STE (TOS 1.62, 8 MHz) |
| `tools/run_st.sh [args...]` | 1 MB Atari ST (TOS 1.04, 8 MHz, Classic fallback) |
| `tools/run_megaste.sh [args...]` | 4 MB Mega STE (TOS 2.06, 16 MHz) |
| `tools/run_tt.sh [args...]` | 4 MB TT 030 (TOS 3.06, 32 MHz, `--mmu true`, Classic fallback) |
| `tools/run_falcon.sh [args...]` | 14 MB Falcon 030 (TOS 4.02, 16 MHz) |
| `tools/run_orig.sh [args...]` | Unpatched original Kick Off 2 baseline on 2 MB STE |
| `tools/run_vhd.sh [ste\|ste4\|st\|megaste\|tt\|falcon] [args...]` | Extracts `dist/*_VHD*.zip` and cold-boots with `--gemdos-drive skip --acsi 0=<vhd>` (`--ide-master` on Falcon; default `ste4`) |

On real hardware / MiSTer, mount `BrutalKickOff_v1.0.vhd` from `dist/BrutalKickOff_v1.0_VHD.zip` as an ACSI hard disk (or copy the `BRUTALKO` folder from `dist/BrutalKickOff_v1.0_HD.zip` onto Falcon IDE/SCSI/CF).
