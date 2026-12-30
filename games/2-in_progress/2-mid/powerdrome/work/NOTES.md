# Powerdrome ST — Reverse Engineering Notes

## Base Binary
- Source disk: `originals/Powerdrome (1989)(Electronic Arts)[cr STCS].st` (English, non-standard FAT12 media byte `f7/f9`).
- Extracted via `tools/extract_original.py` into `work/orig/`.
- `AUTO/ACTARUS.PRG`: 127,730 bytes, MD5 `00fac935069a41757136a226d9f294ed`.
- Standard TOS PRG header: `magic=$601a`, `text=125826 (0x1eb82)`, `data=0`, `bss=0`, `sym=0`, `reloc=1876` bytes (1588 entries, max offset `0x1e46a`).
- Startup (`$0000fc`) uses basepage `p_bbase` + `p_blen` for `Mshrink`, so appending to TEXT and updating `tlen` is 100% safe.
- All `AWK/*` assets are byte-identical to the German disk except `H.DAT` (high scores).
- Runtime load address in 4 MB STE TOS 1.62 Hatari snapshot: `TEXT = $00aa9a`, `a6 = $00ac4e = TEXT + $1b4`.

## Baseline 8 MHz ST Performance (`work/track_live.sav`, Test Oval)
- `win1`: 115 frames / 1862 ticks (9.31s) = **12.35 fps** (16.19 ticks/frame)
- `win2`: 133 frames / 1863 ticks (9.31s) = **14.28 fps** (14.01 ticks/frame)
- `total`: 248 frames / 3725 ticks (18.62s) = **13.32 fps** (15.02 ticks/frame)
- Target fixed physics step: **`STEP_TICKS = 16`** (`_hz_200` `$4ba`, **12.50 Hz**, clean `>> 4` shift for interpolation `alpha`).

## Key Code Addresses (TEXT-relative offsets)
| Offset | Purpose |
|---|---|
| `$016e7` (file `$01703`) | `" CRACKED BY STCS  "` (18 bytes) on Race Control panel |
| `$03dfe` | IKBD mouse packet hook (`Kbdvbase()+16`): writes buttons to `$3b4(a6)`, adds dx/dy to `$3b0/$3b2(a6)` |
| `$03ee2`..`$03f60` | Timer C (`$114`) install/restore/ISR (chains cleanly to TOS) |
| `$0403a`..`$0406e` | VBL (`$70`) hook (updates `$44e` and `$ffff8201/$8203`, chains cleanly to TOS) |
| `$04a16` | Cockpit stick/throttle indicator HUD (reads `$1b2/$1b4(a6)`) |
| `$065c2`, `$0660c`, `$066c0`, `$0677a` | Build/rotate 3x3 orientation matrix `$380(a6)`/`$35c(a6)` |
| `$0759a`..`$0784c` | Main race loop (`$75e4: bsr $7ffc`, `$7618: bsr $95ba`, `$761c: addq.l #1, $58(a6)`, `$76e4`: key dispatch) |
| `$07aec` | 2nd caller of `$7ffc` (pit/intro animation loop) |
| `$07d06` | 3rd caller of `$7ffc` (engine launch loop) |
| `$07ffc`..`$08600` | Combined player physics + AI + 3D render + HUD + fuel |
| `$08602`..`$0896c` | Input/throttle/afterburner/brake -> `$170(a6)` speed, `$16a/$16e/$16c(a6)` angular vel |
| `$08970`..`$08a86` | Joystick input handler (ST bugs: clamp `d1` never written back to `$3b0`/`$3b2`; X never decays) |
| `$08a88`..`$08eb6` | AI craft update (already delta-timed via `_hz_200` `$4ba`, clamped to `$28` = 200ms) |
| `$0919a` | Periodic cockpit/timer/lead check |
| `$095ba` | Double-buffer screen flip (`$44e` + `$ffff8201/$8203`) |
| `$097c2`..`$09896` | Secondary in-flight key handler (`L`,`T`,`P`,`Y`,`*`) |
| `$09ff6` | `get_seg_center(d0=seg)` -> world `(d1=X, d2=Y, d3=Z)` from `$1ea9e/$1eaa2/$1eaa6` |
| `$0a3e6` | Race timer HUD |
| `$0ac24` | Track segment advance (plane dot product with `$40/$44/$48/$50`) |
| `$0ad36` | Tunnel/elevation state update |
| `$0aec2` | Wall/boundary collision (calls `$6832`) |
| `$0bd6a`..`$0c5e4` | 3D track/objects renderer (read-only on `$342/$344/$346(a6)` and `$36e(a6)`!) |
| `$0c5e4` | Speed bar HUD (reads `$170(a6)`, maps to `$4b..$7f`) |
| `$0e0b4` | HUD message print (`a3 = string`, sets `$5e(a6) = $58(a6) + 30`) |
| `$0e6da`..`$0e8a2` | Pit key dispatch |
| `$0eac8`..`$0eb34` | Pitch Lock toggle (`Y`) |
| `$0fc02` | Horizon/sky strip (reads bank angle `$f6(a6)`) |
| `$0fcee` | Engine glow animation |

## Key `a6` State Fields
- `$40/$44/$48(a6)`: segment normal X/Y/Z word array pointers (indexed by `seg*2`)
- `$50(a6)`: segment plane D long array pointer (indexed by `seg*4`)
- `$58(a6)`: `.l` frame counter (used for message timeout `$5e(a6)` and storm fades)
- `$5e(a6)`: `.l` message clear frame
- `$76(a6)`: `.w` number of track segments
- `$d4(a6)`: `.w` engines on flag (`$ffff` = on)
- `$dc(a6)`: `.w` HUD/pause overlay toggle (`*` key)
- `$e8(a6)`: `.w` tunnel/underground flag
- `$f6(a6)`: `.w` roll/bank angle (degrees, `-360..+360`)
- `$fa(a6)`: `.w` current track segment index
- `$108/$10a/$10c(a6)`: `.w` ship world position X/Y/Z
- `$114(a6)`: `.w` ship status flags
- `$16a/$16c/$16e(a6)`: `.w` angular velocity pitch/roll/yaw
- `$170(a6)`: `.w` current speed (0..`$3d4`, boosted up to `3*$3d4`)
- `$1ac/$1ae(a6)`: `.w` roll/pitch mouse sensitivity divisors
- `$1b0(a6)`: `.w` brake rate
- `$1b2/$1b4(a6)`: `.w` displayed stick X/Y
- `$1fc(a6)`: `.w` debug flag (gates `Z`/`^`/`+` keys)
- `$202(a6)`: `.w` wall-bounce flag
- `$204(a6)`: `.w` Pitch Lock flag (`$ffff` = engaged)
- `$206/$208/$20e(a6)`: `.w` orientation angles
- `$210(a6)`: `.w` crash/stop flag
- `$29c(a6)`: `.w` in-race / pit flag
- `$33c/$33e/$340(a6)`: `.w` delta roll/yaw/pitch
- `$342/$344/$346(a6)`: `.w` negated camera position (`-X,-Y,-Z`) read by `$bd6a`
- `$36e(a6)`: 9 `.w` previous/render 3x3 orientation matrix (forward = `$372/$378/$37e`)
- `$380(a6)`: 9 `.w` working 3x3 orientation matrix
- `$3a8(a6)`: `.w` joystick mode flag (`0` = mouse, nonzero = joystick)
- `$3ad(a6)`: `.b` raw IKBD joystick packet
- `$3b0/$3b2(a6)`: `.w` accumulated mouse/joystick X/Y deflection
- `$3b4(a6)`: `.w` mouse/virtual buttons (`bit0` = accel/RMB, `bit1` = brake/LMB)
- `$3d4(a6)`: `.w` current max normal speed (`$7d`=125, `$8c`=140, `$a0`=160; halved by Pitch Lock)
- `$3d6(a6)`: `.w` base max normal speed
- `$3da(a6)`: `.w` afterburner active flag

## Compatibility Audit (`hwscan.py` + manual scan)
- **0 critical** findings in `hwscan.py`.
- All 4 vector hooks chain cleanly to TOS via `move.l oldvec,-(a7); rts` (safe on 68030 8-byte `rte` frames).
- **13 24-bit I/O address bugs** (will bus-error on real 32-bit 68030 TT030 / Falcon 030):
  - `$00ff8240` (`PAL0`): `0x410c`, `0x4152`, `0x4226`, `0x423e`, `0xf840`, `0xf860`, `0xf884`, `0xfa88`
  - `$00fffa0f` (`MFP_ISRA`): `0x412a`, `0x44f6`, `0x4512`, `0x45a6`, `0x4674`, `0x498e`
  (Actually 14 longwords! Patch all 14 to `$ffff8240` / `$fffffa0f`.)
- `Setscreen` calls all pass `res = -1` (never explicitly sets ST-Low `0`). Must test on TT030 and Falcon 030 in Hatari.
