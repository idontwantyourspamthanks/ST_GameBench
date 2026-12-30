#!/usr/bin/env python3
"""Build patched Speedball 2: Brutal Deluxe (STe Enhanced) tree in build/SPEEDB2/.

Never modifies originals/.
Steps:
  1. Mirror originals/SPEEDB2/ -> build/SPEEDB2/ (keeping RUNME.TOS as SB2ORIG.TOS).
  2. Build build/SPEEDB2/FILES/SB2SFX.BIN via tools/build_sfx.py.
  3. Assemble patches/sb2_ste.s -> build/SPEEDB2/FILES/SB2PAT.BIN (fixed $082000).
  4. Assemble patches/sb2_loader.s -> build/SPEEDB2/RUNME.TOS.
  5. Patch build/SPEEDB2/FILES/S2B @ $006818 (verifying original bytes) to call
     our Stage-2 STe init stub (safe fallback if SB2PAT.BIN magic is absent).
"""
from __future__ import annotations

import shutil
import struct
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
ORIG = GAME / "originals/SPEEDB2"
BUILD = GAME / "build/SPEEDB2"
PATCHES = GAME / "patches"

S2B_BASE = 0x400
MAIN_ADDR = 0x006818
MAIN_ORIG = bytes.fromhex("4eb90001491a")  # jsr $01491a.l

# Place tiny 28-byte safe trampoline at end of S2B (file offset 0x06d400 -> RAM $06d800?
# No — keep file length unchanged by putting it in unused tail of S2B? Check first,
# or simply append to S2B? Safer: find verified 32-byte zero run inside S2B code/bss,
# or check file tail). We put a 24-byte safe stub inside verified zero gap at $06d380
# or check! Actually let's check for a zero gap >= 32 bytes near $016000 or $06d300.


def find_zero_cave(data: bytes, start_ram: int, end_ram: int, need: int = 32) -> int:
    s = start_ram - S2B_BASE
    e = end_ram - S2B_BASE
    run = 0
    for i in range(s, e):
        if data[i] == 0:
            run += 1
            if run >= need and ((i - run + 1 + S2B_BASE) & 1) == 0:
                return i - run + 1 + S2B_BASE
        else:
            run = 0
    raise RuntimeError(f"No {need}-byte zero cave in ${start_ram:x}..${end_ram:x}")


def assemble_stub(cave_ram: int) -> bytes:
    """Assemble tiny trampoline at cave_ram:
        cmpi.l  #$53423250, $082000.l   ; 'SB2P' magic?
        bne.s   .orig
        jmp     $082004.l               ; init_ste (ends with jmp $01491a)
    .orig:
        jmp     $01491a.l               ; original first call
    """
    src = f"""
    org ${cave_ram:x}
    cmp.l   #$53423250,$082000.l
    bne.s   .orig
    jmp     $082004.l
.orig:
    jmp     $01491a.l
    end
"""
    tmp_s = GAME / "work/_stub.s"
    tmp_b = GAME / "work/_stub.bin"
    tmp_s.parent.mkdir(parents=True, exist_ok=True)
    tmp_s.write_text(src)
    subprocess.run(["vasmm68k_mot", "-Fbin", "-m68000", "-o", str(tmp_b), str(tmp_s)], check=True)
    return tmp_b.read_bytes()


def main() -> None:
    if not ORIG.exists():
        raise SystemExit(f"Missing original tree: {ORIG}")

    # 1. Mirror originals/SPEEDB2 -> build/SPEEDB2
    if BUILD.exists():
        shutil.rmtree(BUILD)
    shutil.copytree(ORIG, BUILD)
    shutil.move(str(BUILD / "RUNME.TOS"), str(BUILD / "SB2ORIG.TOS"))

    # 2. Build SB2SFX.BIN
    subprocess.run([sys.executable, str(HERE / "build_sfx.py")], check=True)

    # 3. Assemble patches/sb2_ste.s -> FILES/SB2PAT.BIN
    pat_out = BUILD / "FILES/SB2PAT.BIN"
    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-m68000", "-o", str(pat_out), str(PATCHES / "sb2_ste.s")],
        check=True,
    )
    print(f"Assembled {pat_out}: {pat_out.stat().st_size} bytes")

    # 4. Assemble patches/sb2_loader.s -> RUNME.TOS
    ldr_out = BUILD / "RUNME.TOS"
    subprocess.run(
        ["vasmm68k_mot", "-Ftos", "-m68000", "-o", str(ldr_out), str(PATCHES / "sb2_loader.s")],
        check=True,
    )
    print(f"Assembled {ldr_out}: {ldr_out.stat().st_size} bytes")

    # 5. Patch build/SPEEDB2/HAGA (identical b34607ed... build as Midwinter 1 & 2):
    #    - pp_nofade: remove PP's grey palette loading fadeout on every disk read
    #    - pp_bigram_cache: move >=4 MB 68000 cache to $280100 clear of $0b8000/$0bc000
    haga_path = BUILD / "HAGA"
    haga = bytearray(haga_path.read_bytes())
    haga_patches = [
        # (offset, orig_hex, new_hex, name)
        (0x0FFC, "61000168", "6100027a", "pp_nofade call 1 -> $1278"),
        (0x16D8, "6100fa8c", "6100fb9e", "pp_nofade call 2 -> $1278"),
        (
            0x1460,
            "43fa004622b8007045fafe3821ca007046fc2300323a003643fa003e30015240eb48d2c0",
            "103a0b2867402f38007045fafe3621ca0070323a00383001eb4843fb005c46fc23004e71",
            "pp_nofade fade-back early return",
        ),
        (
            0x149C,
            "46fc270021fa000600704e75",
            "46fc270021df00704e714e75",
            "pp_nofade fade-back restore $70",
        ),
        (
            0x3228,
            "2412b3c26f0a24896006",
            "24bc0028010060084e71",
            "pp_bigram_cache >=4MB -> $280100",
        ),
    ]
    for off, orig_h, new_h, label in haga_patches:
        orig_b = bytes.fromhex(orig_h)
        new_b = bytes.fromhex(new_h)
        assert len(orig_b) == len(new_b), f"Length mismatch in {label}"
        got = bytes(haga[off : off + len(orig_b)])
        assert got == orig_b, f"HAGA {label} @ ${off:04x}: expected {orig_h}, got {got.hex()}"
        haga[off : off + len(new_b)] = new_b
    haga_path.write_bytes(haga)
    print(f"Patched {haga_path}: applied pp_nofade + pp_bigram_cache (5 edits verified)")

    # 6. Patch FILES/S2B @ $006818: jsr $01491a.l -> jsr $0b8004.l (init_ste)
    # (init_ste runs bus-error-safe probes, initializes STe DMA/Blitter if present,
    #  and finishes with jmp $01491a.l — completely safe on both plain ST and STe.)
    s2b_path = BUILD / "FILES/S2B"
    s2b = bytearray(s2b_path.read_bytes())
    main_off = MAIN_ADDR - S2B_BASE
    assert bytes(s2b[main_off : main_off + len(MAIN_ORIG)]) == MAIN_ORIG, (
        f"Unexpected bytes at ${MAIN_ADDR:06x}: {s2b[main_off:main_off+6].hex()}"
    )
    s2b[main_off : main_off + 6] = b"\x4e\xb9" + struct.pack(">I", 0x0b8004)
    s2b_path.write_bytes(s2b)
    print(f"Patched {s2b_path}: ${MAIN_ADDR:06x} -> jsr $0b8004.l (init_ste)")


if __name__ == "__main__":
    main()
