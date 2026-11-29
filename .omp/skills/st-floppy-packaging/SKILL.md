---
name: st-floppy-packaging
description: Real-hardware-safe Atari ST floppy disk packaging (.st + .msa), geometry/BPB hygiene, TOS disk-change serials, head-placement/FDC pitfalls, and automated validation with tools/check_floppy.py. Use whenever building, patching, or packaging floppy images for any game under gamebench/games/.
---

# Atari ST Floppy Packaging (Real-Hardware Safe)

Emulators (Hatari, Steem) are far more forgiving than real Atari ST floppy drives, TOS `Mediach()`, and PC/ST disk writers (DOS Makedisk, FloImg, Greaseweazle, JayMSA, HxC). This skill captures every real-hardware floppy failure we hit across `midwinter2`, `moonshine-racers`, `populous`, `populous-2`, and `powermonger-ww1`, and how to prevent them.

## Automated Gate (Required)

Run `tools/check_floppy.py` on every floppy release zip (and wire it into `tools/package.sh`):

```bash
python3 ../../../tools/check_floppy.py "$FLZIP"
# Only for games with an unavoidable original-format exception (document why in WRITING_DISKS.TXT):
python3 ../../../tools/check_floppy.py --allow-bpb-mismatch Populous_boot.st "$FLZIP"
python3 ../../../tools/check_floppy.py --allow-raw disk_b.st "$FLZIP"
```

## Real-Hardware Failure Modes & Rules

### 1. Geometry & 80-Track Limit
- **Never ship >80 tracks** (81/82-track images or BPBs). Older 80-track ST drives (SF354/SF314) physically stop at track 80.
- **Prefer standard 720 KB (`80 × 2 × 9` = 737,280 B)** for any pure GEMDOS / `AUTO\`-folder game whose files fit.
  - *Lesson (`powermonger-ww1`)*: The original EA disk was single-sided 10-spt (409,600 B) with a BPB falsely claiming 820 sectors (82 tracks = 419,840 B). Because copy protection was removed and files totalled 383 KB, repacking onto a clean 720 KB (`80 × 2 × 9`) disk fixed both the 82-track truncation and the awkward 400 KB format.

### 2. Boot Sector BPB Hygiene
- For GEMDOS/TOS disks and boot-sector disks with a BPB:
  - `bps == 512`, `nsects * bps == len(st)`, `tracks <= 80`.
  - **`(spt * nsides) & 0xFFFF != 0`**: never place boot-sector code across `$18..$1D` (`spt` and `nsides`).
    - *Lesson (`moonshine-racers` v1.0–v1.4.1)*: Placing a stage-0 branch at `$18..$1D` left `spt=$0060, nsides=$B000`; `96 * 45056` wraps to `0` in 16-bit arithmetic, causing DOS Makedisk to crash with **Divide Error**. Move boot code past `$1E` and write a valid BPB.
  - **Boot sector checksum (`$1234`)**:
    - Custom boot-sector loaders MUST sum (256 big-endian words) to `$1234`.
    - `AUTO\`-folder / `mformat` disks MUST NOT sum to `$1234` (otherwise TOS executes x86 `eb 3c` jump bytes and crashes!).
- If an original disk intentionally has a mismatched BPB (e.g. `populous` has a 1-side 800-sector BPB on an 800 KB 2-side disk so TOS only mounts Side 0) or no BPB at all (raw data disks like `moonshine-racers` Disk 2 or `midwinter2` FFB/FFC):
  - **Ship an uncompressed `.msa`** whose 10-byte header explicitly declares `(spt, sides - 1, 0, tracks - 1)`.
  - **Explain it in `WRITING_DISKS.TXT`** so users know to use `.msa` or raw/size-driven writer mode (`makedisk /auto`, `gw write --format=atarist.800`, JayMSA).

### 3. Atari ST TOS 24-Bit Disk Serial (`$08..$0A`)
- **Trap**: `mformat -N <hex>` only sets the **DOS 32-bit serial at `$27..$2A`**. It leaves bytes `$03..$0A` as `"MTOO4049"` — so **every** `mformat` disk gets the identical Atari ST TOS 24-bit serial `30 34 39` (`"049"`) at `$08..$0A`!
- *Lesson (`populous-2`)*: Both `Populous2_boot.st` and `Populous2_save.st` had `$08..$0A = 30 34 39` and identical 720 KB BPBs, breaking TOS `Mediach()` disk-change detection on real hardware when swapping between game and save disks.
- **Fix**: Always patch distinct 3-byte ASCII/hex serials into `$08..$0A` on every `mformat`-created disk and guard against accidental `$1234` checksum:

```python
def set_tos_serial(disk: Path, serial3: bytes) -> bytes:
    assert len(serial3) == 3
    raw = bytearray(disk.read_bytes())
    raw[8:11] = serial3
    if (sum(struct.unpack(">256H", raw[:512])) & 0xFFFF) == 0x1234:
        raw[510] ^= 0x01
    st_bytes = bytes(raw)
    disk.write_bytes(st_bytes)
    return st_bytes
```

### 4. Uncompressed `.msa` Pair (Always Ship Alongside `.st`)
- Every `.st` in a floppy release zip MUST have a paired `.msa` with uncompressed tracks, verified round-trip:

```python
def st_to_msa(st: bytes, tracks: int = 80, sides: int = 2, spt: int = 9) -> bytes:
    track_len = spt * 512
    assert len(st) == tracks * sides * track_len
    out = bytearray(struct.pack(">HHHHH", 0x0E0F, spt, sides - 1, 0, tracks - 1))
    for o in range(0, len(st), track_len):
        out += struct.pack(">H", track_len) + st[o:o + track_len]
    return bytes(out)
```

### 5. Head Placement, FDC Timeouts & YM2149 Port A
- **Park the head on track 0** after loading payloads on custom-FDC floppy titles (*lesson: `midwinter2` v1.3–v1.5*). Leaving the head on track 79 or 46 caused the game's first FDC `RESTORE` (with a fixed 8 MHz CPU delay loop — halved on a 16 MHz Mega STE!) to time out on real drives, desynchronizing controller and head.
- **HAGA on floppy + TOS 2.06** (*lesson: `populous-2`*): HAGA snapshots TOS low RAM (including TOS's current drive-A track variable) before loading the main game file. If the physical head moves to a higher track afterwards, TOS 2.06's first seek-with-verify fails forever. Seek back to the snapshot track via XBIOS `Floprd` before entering the game — and **assert at build time** that the file loaded at snapshot time still ends on that exact track!
- **YM2149 Port A (`$FF8800` reg 14)**: Bits 0–2 control floppy drive select and side select. Audio/music patches running during disk access MUST preserve bits 0–2 (or pause audio during FDC I/O) — *lesson: `midwinter2` v1.6.1*.
- **Single-drive machines**: Avoid probing an empty drive B: on every failed disk check (can stall for 10+ seconds on real drives).

### 6. `WRITING_DISKS.TXT` Checklist
Every floppy release zip must include `WRITING_DISKS.TXT` covering:
1. List of `.st` / `.msa` files and their exact geometry (`80 × 2 × 9` 720 KB or `80 × 2 × 10` 800 KB).
2. Media requirement (DD 720 KB disks, not 1.44 MB HD).
3. Writer commands for PC/DOS (Makedisk, FloImg, Greaseweazle, HxC) and real Atari ST (JayMSA / MSA Converter).
4. Any intentional BPB/raw-disk notes, drive-B / 16 MHz Mega STE notes, and save-disk swap instructions.
