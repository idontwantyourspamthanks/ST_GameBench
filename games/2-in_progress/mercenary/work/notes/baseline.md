# Mercenary: Baseline Notes (`[cr BOSS]` Dual-Game Release)

## Memory Map & Loaders (`MERC1.PRG` / `SECOND.PRG`)

Both `MERC1.PRG` (normalized from `AUTO/  WMS  .PRG`, 652 bytes, MD5 `b0683381c39bf17bd2fc801892fc364c`) and `SECOND.PRG` (652 bytes, MD5 `470d947e0f032252ff2d9f33a6c05ec9`) enter Supervisor mode, set `A7 = $77000`, copy their 560-byte loader body to `$72000`, load 6 files from the current drive via GEMDOS (`Fopen`/`Fread`/`Fclose`), and `jmp $40000.l`:

| Escape From Targ | The Second City | Load Addr | Size (bytes) | Role |
|---|---|---:|---:|---|
| `E0` (`edf376d7...`) | `S0` (`2016bfaa...`) | `$60000` -> `$78000` | 32,128 | Initial Benson G9-ST screen (`+$80`..`+$7d80` copied to `$78000..$80000`) |
| `E1` (`e26740f4...`) | `S1` (`54d456f4...`) | `$40000..$49580` | 38,272 | Main 68000 engine |
| `E2` (`432fda72...`) | `S2` (`22b707f3...`) | `$60000..$65000` | 20,480 | Unrolled horizon/span code + runtime workspace (`$62xxx`–`$63xxx`) |
| `E3` (`7fa6746e...`) | `S3` (`e8ef90a7...`) | `$58200..$60000` | 32,256 | Scenario world data (city/complex map `$58800`, 3D object table `$5e000`, placements `$5f000`) |
| `E4` (`1d4f196b...`) | `S4` (`f1f7f133...`) | `$70000..$72000` | 8,192 | Text/message tables |
| `M` (`758c1715...`) | `M` (`758c1715...`) | `$49580..$58200` | 60,544 | Shared log/exp math tables (`$50000`/`$56000`) + shared engine data |

(`XY`, 24,576 bytes, MD5 `4a7dffc1f09dceeaae01addc08eae576`, is also present on the disk.)

## `E1` vs `S1` Diff (72 differing bytes out of 38,272)

`E1` and `S1` are **99.8% identical**; the 72 differing bytes are scenario constants and state offsets rather than engine logic:
- `$40041`, `$40049`: header/jump table constants.
- `$40d5a..$40da3`: initial scenario/palette/table bytes.
- `$43fc9`, `$44111`, `$4503d`: three state-flag byte offsets in `$631bc..$631ec`.
- `$451d8..$451da`, `$463f9`, `$48611`: scenario count/limit (`$5a` vs `$49`).
- `$47ffd..$48051`: initial palette/position longs (`#$7770357` vs `#$7770744` stored to `$62438` and `$623f2`).

## Cold-Boot Compatibility (GEMDOS `--harddrive`)

Both games cold-boot cleanly from `--harddrive` (`build/`) straight into the live Benson G9-ST cockpit:

| Machine / TOS | RAM | Game | Status | Active Vectors & Screen |
|---|---|---|---|---|
| 1 MB STE / TOS 1.62 | 1 MB | Escape From Targ | **PASS** | `vec70=$0432f8`, `vec118=$e03ca0`, `vec120=$042f76`, `$ff8201=$0007` |
| 1 MB STE / TOS 1.62 | 1 MB | The Second City | **PASS** | `vec70=$0432f8`, `vec118=$e03ca0`, `vec120=$042f76`, `$ff8201=$0007` |
| 1 MB ST / TOS 1.04 | 1 MB | Escape From Targ | **PASS** | `vec70=$0432f8`, `vec120=$042f76`, `$ff8201=$0007` |
| 2 MB Mega STE / TOS 2.06 | 2 MB | Escape From Targ | **PASS** | `vec70=$0432f8`, `vec120=$042f76`, `$ff8201=$0007` |

## 1 MB 8 MHz STE Baseline Profile (Idle Starfield / Novadrive Countdown)

- **Buffering**: Single-buffered at `$78000` (`$ff8201=$0007`, `ff8203=$80`; `stharness.fps()` reports `0` `$ff8201` flips).
- **Frame Sync**: Synchronized to **Timer B** (`$042f76`), which switches palette at the 3D viewport / Benson dashboard split and increments `$624e0`.
- **Active Interrupts**:
  - VBL (`$70`): `$0432f8` (updates `$466`, copies sky/viewport palette `$623f2/$623f6` to `$ff8250/$ff8254`, arms Timer B).
  - Timer B (`$120`): `$042f76` (switches dashboard palette `$62440/$62444` to `$ff8250/$ff8254`, increments `$624e0`, clears ISRA bit 0).
  - IKBD (`$118`): `$e03ca0` (TOS 1.62 ROM handler).
- **150-VBL CPU Profile (`19,312,304` total cycles)**:
  - `$042234..$04223a`: **13.26%** (`2,559,472` cyc) — Timer B frame-sync wait (`cmp.w $624e0.l,d0` / `beq.b $42234`).
  - `$042764..$0427de`: Starfield 3D transform & projection using `$50000`/`$56000` log/exp tables (`a5`/`a6`).
  - `$042942..$0429a6`: Starfield clear/plot directly into `$78000` (`a4 = #$78000`).

## Hardware Scan (`tools/hwscan.py`)

- `E1` (`$40000..$49580`, 31,182 / 38,272 bytes = 81% reached): **0 critical issues**, 19 warnings:
  - `9 MFP_IRQ` (`$fffa07/$fffa13/$fffa15/$fffa0f` for Timer B setup/EOI)
  - `6 MFP_TIMER` (`$fffa1b` TBCR, `$fffa21` TBDR for split-screen raster)
  - `4 VECTOR` (`$60`, `$70`, `$120` installed at `$40ca8..$40cde`)
- `E2` (`$60000..$61000`): **0 critical issues, 0 warnings**.
