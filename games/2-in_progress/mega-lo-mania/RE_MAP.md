# Mega Lo Mania — Reverse Engineering Map (`d1_MLM`)

**Binary**: `work/st_files/d1_MLM` (142,444 bytes = `0x22c6c`, unpacked 68000 code, `"Version 1.00 30/09/91"`).  
**Load Base**: `$004000` (`$004000..$026c6b`). File offset `off` = CPU address `$4000 + off`.

---

## 1. Memory Map & Startup (`$005ed8`)

- **Entry (`$004000`)**: `jmp $00005ed8`.
- **Startup (`$005ed8`)**:
  - Sets user stack `$7b110`, enters supervisor mode via `trap #0` (`$80.w = $5ee8`), sets SSP to `$7bfe8`.
  - Calls `$0046b0` (optional self-checksum over `$004000..$026c6b` if `$4740 != 0`; currently disabled).
  - Wipes exception/interrupt vectors `$100..$3fc` to `$005ffa` (`rte`).
  - Calls `$005a88` (disables MFP IRQs, resets IKBD ACIA `$fffc00` with `$96`, installs IKBD ISR `$118.w = $005bd0`, configures IKBD absolute mouse mode `319x199`, re-enables MFP bit 6).
  - Calls `$0056c2` (installs Trap #1 `$84.w` crash-flash handler).
  - Installs VBL `$70.w = $005856`, sets `sr = $2300`, forces ST-Low (`$ff8260`), clears palette `$ff8240..$ff825e`.
  - Checks 50/60 Hz via `btst #1, $ff820a` at `$005f4c`: sets `$40c8` (`0`=50Hz, `1`=60Hz) and `$40cc` (`6` for 50Hz, `5` for 60Hz).
  - Calls `$006032` (init double-buffer structs `$21a0c`/`$21a1c` and mouse save buffers `$7bfe8`/`$7c6f8`), then jumps to `$0063d2` (loads assets, initializes world, enters main loop at `$0064e4`).

### Key RAM / BSS Addresses
- `$7ce0c.l`: Pointer to active back-buffer screen struct (`$21a0c` or `$21a1c`).
- `$7ce08.l`: Pointer to active mouse-cursor save buffer (`$7bfe8` or `$7c6f8`).
- `$5738.l`: Pending screen struct pointer for VBL flip; `$573c.w` flip state.
- `$40c2.w`: Total VBL counter.
- `$40bc.w`: Frame-throttle VBL counter (reset in `$5ffc`).
- `$40ca.w`: Target VBLs per frame (`6` or `5`).
- `$40ce.w`: In-game simulation tick counter (increments every `$40cc` VBLs when `$17a74 == 4` and unpaused).
- `$6102.w`: 16-bit PRNG seed (`$0060ac`: `seed = seed * $0805 + $3619`, returns `0..d0-1`).

---

## 2. File / Disk I/O & RAM Cache

- **Core File I/O Dispatcher (`$007e7a`)** — jump table at `$0087b8`:
  - `d0 = $00`: `$007ebc` — Init FDC/FAT12 driver (`a0` = `$2000` sector buffer).
  - `d0 = $04`: `$0082f0`
  - `d0 = $08`: `$008130` — Read file (`a0` = filename, `a1` = dest buffer, `d1` = max bytes / `-1`).
  - `d0 = $0c`: `$007ef2` — Write file.
  - `d0 = $18`: `$00820a` — Get file size (`a0` = filename -> `d1` = size).
  - `d0 = $20`: `$008276` — Close.
- **Wrapper (`$0078fa`)**: Checks `$af62`; if `0`, wraps `$7e7a` with `$636e` / `$637e` (screen/IRQ save/restore).
- **1 MB+ RAM Disk Cache (`$007622`, `$007734`, `$0077dc`, `$00784e`)**:
  - `$007622` probes `$80000` (`$55`/`$aa`). If present, initializes a 40-byte/entry RAM cache at `$80000` (`$6cc6` = dir base, `$6cca` = free ptr, `$6cce` = remaining bytes, `$6cd2` = entry count).
  - `$00784e` serves cached files from RAM via `$0077dc` / `$007734` without touching FDC.
- **Asset Filename Tables**:
  - `$00401c`: `SELECT.MLM`, `STARFLD.MLM`, `SUNRISE.MLM`, `ICONS.MLM`, `BUILDS.MLM`, `FEATURES.MLM`, `SMALLMAP.MLM`, `STSLABS.MLM`, `ISLANDS.MLM`, `ARMIES.MLM`.
  - `$01b3da`: `W.MOD`, `TRACKER.ROT`, `STLOAD1E.MLM`..`STLOAD4E.MLM`, `STCRH.MLM`, `STCR0E.MLM`..`STCR15E.MLM`.
  - `$01611e` / `$016137`: `"INSERT DISK 1 IN DRIVE A"` / `"INSERT DISK 2 IN DRIVE A"`.
- **Phase 1b Hook Point**: Hooking `$007e7a` (and `$006ce0` Copylock/disk-check) cleanly replaces all custom FDC/FAT12 reads and eliminates Disk 1/2 swap prompts.

---

## 3. Graphics, ILBM Loader & Software Blitter

- **IFF ILBM Loader (`$0042b8`)**:
  - Inputs: `a0` = filename, `a1` = dest bitmap buffer, `a2` = dest 16-word palette buffer (or `0`), `d0`/`d1`/`d2` = crop/offset params.
  - Parses `FORM`, `ILBM`, `BMHD` (`$0043f0`), `CMAP` (`$00441e`), `BODY` (`$00448a`).
  - **`CMAP` Palette Conversion (`$00445c..$004482`)**: Packs 8-bit `R,G,B` into 4-bit nibbles `0x0RGB`, then executes `lsr.w (a1); andi.w #$777, (a1)+` to truncate 12-bit Amiga RGB to 9-bit ST RGB. Replacing those two instructions with STE bit-3 rotation restores full 4096-color Amiga palettes.
- **Bitmap / Sprite Descriptor (`a0` passed to `$004b06` / `$004a9e`)**:
  - `+$00`: `void *pixels` (4-plane ST interleaved)
  - `+$04`: `void *mask` (1-plane mask, or `NULL`)
  - `+$08`: `word width` (px)
  - `+$0a`: `word height` (px)
  - `+$0c`: `word src_stride` (bytes)
  - `+$0e`: `word mask_stride` (bytes)
- **Software Blitter Routines** (for Phase 3 STE Blitter offload):
  - `$004b06`: Sprite draw dispatch (`<= 16px` -> `$004d60`, `> 16px` -> `$004e6a`, unmasked -> `$004ffa`).
  - `$004d60..$004ff6`: Masked software sprite/water blitter (`and.w`/`or.w` + `ror.l`, 42.1% of total CPU).
  - `$0053bc..$005418`: Fast word-aligned unmasked block copy (18.4% of total CPU).
  - `$00541c` / `$0055e0`: VBL mouse cursor draw & restore.
  - `$0056f6`: 4-plane-to-1-plane inverse mask generator.
- **VBL (`$005856`) & Frame Sync (`$004786`)**:
  - `$004786` writes `$7ce0c` to `$5738` and spins until VBL `$005856` updates `$ff8201/$ff8203`, swaps `$6032`, and clears `$5738`.

---

## 4. Audio, Music, SFX, Speech & Options

- **Intro ProTracker MOD (`$01a5e0..$01a70c`)**:
  - Loads `W.MOD` to `$3eea0` and `TRACKER.ROT` to `$33320`.
  - `$01a664` installs Timer A `$134.w = $3bc38` and VBL `$70.w = $1a762`; `$01a6fe` calls `jsr $33344` (`a0 = $3eea0`).
- **In-Game YM2149 Music/SFX Driver (`$00938e`..`$009c88`)**:
  - `$00938e`: VBL tick (gated by `$9bca.w`, called twice every 5th frame on 60Hz).
  - `$009bf8`: Init music/SFX (`$9bca = 1`); `$009c5c`: Stop (`$9bca = 0`).
  - `$0093a4`: Set track `d0` on YM2149 channel `d1` (`0..2`).
  - `$00b546`: Play fanfare/theme tracks (`$9d, $9e, $9f`).
  - `$00b5a0`: In-game audio start — checks `$af7c` (Music) and `$af7e` (SFX).
- **Speech Driver (`$00b948` & `$009c8a`)**:
  - `$00b948(d0 = phrase_id)`: Looks up null-terminated `.SPL` filename list in `$00bb26[d0*4]` (filenames at `$00bcb6`+), loads & concatenates into `$22f8a` via `$00b776`, then triggers playback via `$009c8a` (`a0 = $22f8a`, `d0 = length $af4c`) using Timer A `$134` -> YM2149.
  - Gated by `$af82.w` (non-zero = speech muted).
- **Options Flags**:
  - `$af7c.w`: Music On/Off
  - `$af7e.w`: SFX On/Off
  - `$af82.w`: Speech Mute (`0` = On)

---

## 5. Input (IKBD / Mouse / Keyboard)

- **IKBD ISR (`$005bd0..$005c8c`)**: Reads `$fffc00/$fffc02`, handles absolute mouse packets (`$f6+`) and keyboard scancodes (`<$f6`), clears MFP ISRA/ISRB bit 6 (`$fffa11`).
- **Mouse Latching (`$006070`)**: Called once per main loop iteration; copies click edges `$409c..$409e` -> `$40a4..$40a6` (and clears `$409c..$409e`), copies held buttons `$4096..$4098` -> `$40a1..$40a3`.
- **Keyboard**: Scancode stored in `$40d6.w`; `QWERTY` lookup table at `$005d46` (usable for Phase 6 2P chat).

---

## 6. Main Loop, Island Tables & AI Entry Points

- **Main Loop (`$0064e4..$006644`)**:
  - Frame sync (`$5ffc`, `$4786`), palette fades (`$481e`/`$4890`), input latch (`$6070`), UI/panel (`$191b2`, `$1b394`).
  - When `$17a74.w == 4` (active gameplay): runs simulation & AI ticks (`$12838`, `$dcca`, `$1efce`, `$e338`, `$df24`, `$1e008`, `$1d312`, `$1dda8`, `$1e6b2`, `$1e616`, `$1d4dc`).
  - Pause loop at `$0065f4`: spins while `$17a84.w != 0`.
- **Island Names (`$017fdc`)**: 28 null-terminated strings (`ALOHA` .. `MEGALOMANIA`).
- **Core Game State**:
  - `$17a74.w`: Game state (`4` = active game).
  - `$17a84.w`: Pause flag.
  - `$17a88.w`: Game speed.
  - `$882e.l`: 4-bit bitmask of active/alive gods (`0..3`).
  - `$17a7c.l`: Pointer to current Sector struct:
    - `+$2c8`: `4 * 11` bytes per-god sector data
    - `+$2f4`: `4 * word` men/population per god
    - `+$3fe`: `word` sector owner (`0..3`)
    - `+$408`: `4 * long` per-god coords/state
    - `+$418`: `word` sector type/terrain
    - `+$444`: `byte` special/nuke/shield state
    - `+$446`: `long` bitmask of gods present in sector
- **Key AI / Diplomacy Routines**:
  - `$006994` / `$0069b6`: God-to-god alliance/hostility check (`d0`, `d1`).
  - `$00dcca`: Alliance / hostility evaluation across sectors.
  - `$00df24`: Random/AI action tick scaled by game speed `$17a88`.
  - `$01efce`: Per-god sector status update (`$1d112`).
  - `$01e6b2`: Per-god army/action loop (`d5 = 3..0`).
