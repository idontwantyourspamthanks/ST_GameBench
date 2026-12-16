#!/usr/bin/env python3
"""Extraction, verification, and patch/build tool for Mercenary (Atari ST, [cr BOSS] dual-game).

Extracts Escape From Targ (MERC1.PRG + E0..E4 + M) and The Second City
(SECOND.PRG + S0..S4 + M + XY) from the original .st disk image into
work/extracted/ (git-ignored), assembles patches/merc_enh.s -> build/MERC_ENH.BIN,
patches MERC1.PRG, SECOND.PRG, E1, and S1 with original-byte verification, and
stages everything into build/ (git-ignored).

Usage:
    python3 games/in_progress/mercenary/tools/merc_patch.py extract
    python3 games/in_progress/mercenary/tools/merc_patch.py verify
    python3 games/in_progress/mercenary/tools/merc_patch.py build [--test-poly] [--no-flat]
"""
from __future__ import annotations

import argparse
import hashlib
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
ORIG_ST = GAME_DIR / "originals" / "Mercenary - Escape From Targ (1986)(Novasoft)[cr BOSS].st"
ORIG_ST_SIZE = 737280
ORIG_ST_MD5 = "bc3646d5540b860f6a9568597b10bc2e"

ASM_SRC = GAME_DIR / "patches" / "merc_enh.s"
MENU_ASM_SRC = GAME_DIR / "patches" / "merc_menu.s"
LOADER_ASM_SRC = GAME_DIR / "patches" / "merc_loader.s"
EXTRACTED_DIR = GAME_DIR / "work" / "extracted"
BUILD_DIR = GAME_DIR / "build"

EXPECTED_FILES: dict[str, int] = {
    "E0": 32128,
    "E1": 38272,
    "E2": 20480,
    "E3": 32256,
    "E4": 8192,
    "M": 60544,
    "S0": 32128,
    "S1": 38272,
    "S2": 20480,
    "S3": 32256,
    "S4": 8192,
    "XY": 24576,
    "MERC1.PRG": 652,
    "SECOND.PRG": 652,
}

# Verified hook sites in E1 / S1 (offsets relative to $40000)
HOOK_SITES = [
    ("hook_vbl_pal",     0x03302, "23f9000623f200ff825023f9000623f600ff8254", 20, 0x80020, "jsr"),
    ("hook_tb_pal",      0x02F76, "23f90006244000ff825023f90006244400ff8254", 20, 0x80026, "jsr"),
    ("hook_pre_horizon", 0x08B72, "3a3c0087227900062340207c000000a0",         16, 0x8002C, "jsr"),
    ("hook_obj_draw",    0x03F0E, "204c12186a20",                              6, 0x80038, "jmp"),
    ("hook_struct_id",   0x04742, "024300ff207c000631f4",                     10, 0x8003E, "jsr"),
    ("hook_struct_draw", 0x0741E, "2079000623a24279000624c8",                 12, 0x80044, "jmp"),
    ("hook_key_poll",    0x05344, "33c00006242233c000062424",                 12, 0x8004A, "jsr"),
    ("hook_ug_reset",    0x04D34, "33fc002c000623a433fc001c000623a0",         16, 0x80050, "jsr"),
    ("hook_ug_shape",    0x04DEC, "36020203000f267c00044f28",                 12, 0x80056, "jsr"),
    ("hook_ug_door",     0x04E46, "33cc000623a033cd000623a4",                 12, 0x8005C, "jsr"),
    ("hook_macro_roads", 0x045C4, "20790006241cb1fc000627f8",                 12, 0x80062, "jmp"),
    ("hook_load_map",    0x05152, "3f39000450d83f3c003e4e41588f",             14, 0x80068, "jsr"),
    ("hook_save_map",    0x05282, "3f39000450d83f3c003e4e41588f",             14, 0x8006E, "jsr"),
    ("hook_frame_pace",  0x08B56, "303900000468b0790000046867f8",             14, 0x80074, "jsr"),
    ("hook_cconis_1",    0x05094, "3f3c000b4e41544f",                          8, 0x8007A, "jsr"),
    ("hook_crawcin_1",   0x050AA, "3f3c00074e41544f",                          8, 0x80080, "jsr"),
    ("hook_cconis_2",    0x052E6, "3f3c000b4e41544f",                          8, 0x8007A, "jsr"),
    ("hook_crawcin_2",   0x052FC, "3f3c00074e41544f",                          8, 0x80080, "jsr"),
    ("hook_cconis_3",    0x0530E, "3f3c000b4e41544f",                          8, 0x8007A, "jsr"),
    ("hook_crawcin_3",   0x05324, "3f3c00074e41544f",                          8, 0x80080, "jsr"),
]
INPLACE_PATCHES: list[tuple[str, int, str, str]] = []
TEST_POLY_HOOK = ("hook_pre_flip", 0x08B40, "103900062341", 6, 0x80032, "jsr")

PRG_LOADER_STUB_ASM = """
    org $72230
    move.w  #0,-(sp)            ; Fopen("MERC_ENH.BIN", 0)
    pea     enh_name(pc)
    move.w  #$3d,-(sp)
    trap    #1
    addq.l  #8,sp
    tst.w   d0
    bmi.s   .fail
    move.w  d0,d7
    pea     $80000              ; Fread(d7, $40000, $80000)
    move.l  #$40000,-(sp)
    move.w  d7,-(sp)
    move.w  #$3f,-(sp)
    trap    #1
    adda.l  #12,sp
    move.w  d7,-(sp)            ; Fclose(d7)
    move.w  #$3e,-(sp)
    trap    #1
    addq.l  #4,sp
    jmp     $80000.l
.fail:
    jmp     $40000.l
enh_name:
    dc.b    "MERC_ENH.BIN",0
    even
"""


def md5_file(path: Path) -> str:
    h = hashlib.md5()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def check_orig_st() -> None:
    if not ORIG_ST.is_file():
        raise SystemExit(f"Missing original disk image: {ORIG_ST}")
    size = ORIG_ST.stat().st_size
    if size != ORIG_ST_SIZE:
        raise SystemExit(f"Size mismatch for {ORIG_ST.name}: got {size}, expected {ORIG_ST_SIZE}")
    digest = md5_file(ORIG_ST)
    if digest != ORIG_ST_MD5:
        raise SystemExit(f"MD5 mismatch for {ORIG_ST.name}: got {digest}, expected {ORIG_ST_MD5}")


def cmd_extract() -> None:
    check_orig_st()
    EXTRACTED_DIR.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        subprocess.run(["mcopy", "-i", str(ORIG_ST), "-s", "::/*", str(tmp_path)], check=True)

        auto_dir = tmp_path / "AUTO"
        wms_candidates = sorted(auto_dir.glob("*WMS*.PRG")) if auto_dir.is_dir() else []
        if len(wms_candidates) != 1:
            raise SystemExit(f"Expected 1 WMS.PRG in AUTO/, found: {wms_candidates}")

        for name, expected_size in EXPECTED_FILES.items():
            src = wms_candidates[0] if name == "MERC1.PRG" else tmp_path / name
            if not src.is_file():
                raise SystemExit(f"Missing expected file in disk image: {name}")
            dst = EXTRACTED_DIR / name
            shutil.copy2(src, dst)
            actual_size = dst.stat().st_size
            if actual_size != expected_size:
                raise SystemExit(f"Size mismatch for {name}: got {actual_size}, expected {expected_size}")
            print(f"  {name:12s} {actual_size:6d}  {md5_file(dst)}")

    print(f"Extracted {len(EXPECTED_FILES)} files to {EXTRACTED_DIR}")


def cmd_verify() -> None:
    check_orig_st()
    print(f"OK {ORIG_ST.name} ({ORIG_ST_SIZE} bytes, md5={ORIG_ST_MD5})")
    if not EXTRACTED_DIR.is_dir():
        raise SystemExit(f"Extracted directory missing: {EXTRACTED_DIR} (run 'extract' first)")
    for name, expected_size in EXPECTED_FILES.items():
        p = EXTRACTED_DIR / name
        if not p.is_file():
            raise SystemExit(f"Missing extracted file: {p}")
        actual_size = p.stat().st_size
        if actual_size != expected_size:
            raise SystemExit(f"Size mismatch for {p}: got {actual_size}, expected {expected_size}")
        print(f"  OK {name:12s} {actual_size:6d}  {md5_file(p)}")
    print("Verification passed.")


def assemble_stub() -> bytes:
    with tempfile.TemporaryDirectory() as tmp:
        s_path = Path(tmp) / "stub.s"
        b_path = Path(tmp) / "stub.bin"
        s_path.write_text(PRG_LOADER_STUB_ASM)
        subprocess.run(["vasmm68k_mot", "-Fbin", "-m68000", "-quiet", "-o", str(b_path), str(s_path)], check=True)
        return b_path.read_bytes()


def patch_prg(src_bytes: bytes, stub: bytes) -> bytes:
    tlen = struct.unpack_from(">I", src_bytes, 2)[0]
    if tlen != 0x26A:
        raise SystemExit(f"Unexpected PRG tlen: 0x{tlen:x}")
    if src_bytes[0x222:0x228].hex() != "4ef900040000":
        raise SystemExit(f"Unexpected PRG jmp at 0x222: {src_bytes[0x222:0x228].hex()}")
    if struct.unpack_from(">I", src_bytes, 0x1C + 0x2C)[0] != 0x26A:
        raise SystemExit("Unexpected PRG copy-end constant at 0x1c+0x2c")

    new_tlen = tlen + len(stub)
    reloc_off = 0x1C + tlen
    out = bytearray(src_bytes[:reloc_off])
    struct.pack_into(">I", out, 2, new_tlen)
    struct.pack_into(">I", out, 0x1C + 0x2C, new_tlen)
    out[0x222:0x228] = bytes.fromhex("4ef900072230")  # jmp $72230.l
    out.extend(stub)
    out.extend(src_bytes[reloc_off:])
    return bytes(out)


def patch_engine(src_bytes: bytes, label: str, test_poly: bool) -> bytes:
    buf = bytearray(src_bytes)
    sites = list(HOOK_SITES)
    if test_poly:
        sites.append(TEST_POLY_HOOK)
    for name, off, expected_hex, length, target, mode in sites:
        expected = bytes.fromhex(expected_hex)
        actual = bytes(buf[off : off + length])
        if actual != expected:
            raise SystemExit(
                f"{label} {name} at 0x{off:05x} mismatch: got {actual.hex()}, expected {expected_hex}"
            )
        opcode = 0x4EF9 if mode == "jmp" else 0x4EB9
        patch = struct.pack(">HI", opcode, target) + b"\x4e\x71" * ((length - 6) // 2)
        buf[off : off + length] = patch
    for name, off, expected_hex, repl_hex in INPLACE_PATCHES:
        expected = bytes.fromhex(expected_hex)
        actual = bytes(buf[off : off + len(expected)])
        if actual != expected:
            raise SystemExit(
                f"{label} {name} at 0x{off:05x} mismatch: got {actual.hex()}, expected {expected_hex}"
            )
        buf[off : off + len(expected)] = bytes.fromhex(repl_hex)
    return bytes(buf)


def cmd_build(test_poly: bool = False, no_flat: bool = False) -> None:
    if not EXTRACTED_DIR.is_dir() or not all((EXTRACTED_DIR / n).is_file() for n in EXPECTED_FILES):
        cmd_extract()
    else:
        check_orig_st()

    BUILD_DIR.mkdir(parents=True, exist_ok=True)
    for name in EXPECTED_FILES:
        if name not in ("E1", "S1", "MERC1.PRG", "SECOND.PRG"):
            shutil.copy2(EXTRACTED_DIR / name, BUILD_DIR / name)

    # 1. Generate map_data.inc & assemble MERC_ENH.BIN
    import gen_map_data
    gen_map_data.generate_all(EXTRACTED_DIR, ASM_SRC.parent)
    enh_bin = BUILD_DIR / "MERC_ENH.BIN"
    flat_def = 0 if no_flat else 1
    tp_def = 1 if test_poly else 0
    subprocess.run(
        [
            "vasmm68k_mot", "-Fbin", "-m68000", "-quiet",
            f"-I{ASM_SRC.parent}",
            f"-DFLAT_DEFAULT={flat_def}",
            f"-DTEST_POLY={tp_def}",
            "-o", str(enh_bin),
            str(ASM_SRC),
        ],
        check=True,
    )

    # 2. Assemble safe high-RAM loaders MERC1.PRG & SECOND.PRG
    for prg_name, is_second in (("MERC1.PRG", 0), ("SECOND.PRG", 1)):
        subprocess.run(
            [
                "vasmm68k_mot", "-Ftos", "-m68000", "-quiet",
                f"-DGAME_SECOND={is_second}",
                "-o", str(BUILD_DIR / prg_name),
                str(LOADER_ASM_SRC),
            ],
            check=True,
        )

    # 3. Patch E1 & S1
    for eng_name in ("E1", "S1"):
        patched = patch_engine((EXTRACTED_DIR / eng_name).read_bytes(), eng_name, test_poly)
        (BUILD_DIR / eng_name).write_bytes(patched)

    # 4. Clean E0 & S0 title screens, generate menu_art.inc, and assemble MERC.PRG
    import gen_menu_art
    gen_menu_art.generate_all(EXTRACTED_DIR, BUILD_DIR, ASM_SRC.parent)
    menu_prg = BUILD_DIR / "MERC.PRG"
    subprocess.run(
        [
            "vasmm68k_mot", "-Ftos", "-m68000", "-quiet",
            f"-I{ASM_SRC.parent}",
            "-o", str(menu_prg),
            str(MENU_ASM_SRC),
        ],
        check=True,
    )

    print(
        f"Built Mercenary in {BUILD_DIR} "
        f"(MERC.PRG={menu_prg.stat().st_size} bytes, MERC_ENH.BIN={enh_bin.stat().st_size} bytes, flat={flat_def}, test_poly={tp_def})"
    )


def main() -> int:
    parser = argparse.ArgumentParser(description="Mercenary extract/verify/build tool")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("extract")
    sub.add_parser("verify")
    b = sub.add_parser("build")
    b.add_argument("--test-poly", action="store_true", help="Enable 3 test polygons on Targ surface")
    b.add_argument("--no-flat", action="store_true", help="Default flat_mode=0 (original wireframe)")

    args = parser.parse_args()
    if args.command == "extract":
        cmd_extract()
    elif args.command == "verify":
        cmd_verify()
    elif args.command == "build":
        cmd_build(test_poly=args.test_poly, no_flat=args.no_flat)
    return 0


if __name__ == "__main__":
    sys.exit(main())
