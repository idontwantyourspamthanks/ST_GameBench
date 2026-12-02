#!/usr/bin/env python3
"""Build Mouse Trap Enhanced: original AUTO\\MOUSE.PRG + appended patches/mt_patch.s + hooks.

    build_mousetrap.py           patched build -> work/disk_overlay/AUTO/ (MOUSE.PRG + data files
                                 + LEVELS.MTL, the original screens 0-39 converted by tools/mtl.py)
    build_mousetrap.py --stock   rebuild the original MOUSE.PRG through the same pipeline, no patch;
                                 must be byte-identical to the file on the original floppy

Layout of the patched TEXT segment: original TEXT (32,410 B), padded to PATCH_OFF (4-aligned),
then the patch code. The patch's BSS follows the TEXT (the original has no DATA/BSS).
The patch starts with a table of `bra.w` entries (4 B each); hook N jumps to PATCH_OFF + 4*N.
Patch code reaches original code and variables as ORIG+<text offset> (ORIG = patch start - PATCH_OFF).
"""
from __future__ import annotations

import argparse
import hashlib
import os
import shutil
import struct
import subprocess
import tempfile
from pathlib import Path

import build_sfx
import mtl

GAME_DIR = Path(__file__).resolve().parent.parent
BUILD = GAME_DIR / "build"
FLOPPY = GAME_DIR / "originals" / "Mouse Trap (1987)(Micro Value).st"
EXTRACTED = GAME_DIR / "work" / "extracted"
PATCH_SRC = GAME_DIR / "patches" / "mt_patch.s"
EDITOR_SRC = GAME_DIR / "patches" / "mt_editor.s"
PATCH_OBJ = GAME_DIR / "work" / "mt_patch.tos"
SPEED_INC = GAME_DIR / "build" / "mt_speed.i"           # generated (git-ignored)
OVERLAY = GAME_DIR / "work" / "disk_overlay"

ORIG_MD5 = "c49dad2590415acc84e1cd42bd5823f8"
ORIG_TEXT_LEN = 0x7E9A
PATCH_OFF = (ORIG_TEXT_LEN + 3) & ~3
# Program end must stay below the fixed buffers the game uses ($38200 title picture).
# Load addresses seen in Hatari: ST $aa56, STE $aa9a, Mega STE $ceba, TT $e904, Falcon $fc6c.
MAX_PROGRAM = 0x38200 - 0x10000 - 0x100 - 0x1000  # Falcon-like base + basepage + margin

DATA_FILES = ["CAKEWALK.SNG", "MCHARS.PI1", "MON1.PI1", "MON2.PI1", "MON3.PI1", "MON4.PI1",
              "MOUSE.PI1", "SCRENS1.BIN", "SOUDATA.BIN"]

# Hook sites: (text offset, kind, table index, original bytes that must be there, bytes replaced).
# The replaced span must cover whole instructions; relocations inside it are dropped.
HOOKS = [
    # Frame wait: btst.b #1,$18d.l (0839 0001 0000018d) -> jmp; the rest of the loop is unreachable.
    (0x1E6C, "jmp", 0, bytes.fromhex("083900010000018d"), 8),
    # Game frame: clr.w $4de0.l / bsr.w $1bbe (flip) -> jsr hook_game_flip (1-tick wait).
    (0x1534, "jsr", 1, bytes.fromhex("427900004de061000682"), 10),
    # Mouse walk animation: addq.b #1,$9a9.l -> jsr hook_walk_anim.
    (0x092E, "jsr", 2, bytes.fromhex("5239000009a9"), 6),
    # Game frame: bsr.w $f10 / bsr.w $9ac -> jsr hook_pickups.
    (0x1566, "jsr", 3, bytes.fromhex("6100f9a86100f440"), 8),
    # Sprite pre-shift: movem.w d0/d5,-(sp) / lsl.w #2,d5 -> jmp hook_shift (blitter, CPU fallback).
    (0x3CBC, "jmp", 4, bytes.fromhex("48a78400e54d"), 6),
    # End of the enemy loader: move.l a0,$518.l -> jsr hook_enemies_loaded (50 Hz enemy speeds).
    (0x11A0, "jsr", 5, bytes.fromhex("23c800000518"), 6),
    # Left border line: move.w #$c7,d0 / move.l #$7fff7fff,d1 -> jmp hook_border (blitter).
    (0x192E, "jmp", 12, bytes.fromhex("303c00c7223c7fff7fff"), 10),
    # Mask build: move.l a1,-(sp) / movea.l #$4e90,a4 -> jmp hook_mask (only when routine 4 uses it).
    (0x4CEC, "jmp", 11, bytes.fromhex("2f09287c00004e90"), 8),
    # Level loader: bsr.w $1092 (build) / bsr.w $170e (draw sprites) -> jsr hook_level_built.
    (0x151C, "jsr", 13, bytes.fromhex("6100fb74610001ec"), 8),
    # Tile draw: bsr.w $3ab6 / bsr.w $191a -> jsr hook_tile (also into the clean background).
    (0x1A46, "jsr", 14, bytes.fromhex("6100206e6100fece"), 8),
    # Start-up load of SCRENS1.BIN: move.l #$40000,d1 / move.l #$6000,d0 / bsr.w $2fec
    # -> jsr hook_load_files (also loads LEVELS.MTL).
    (0x00C4, "jsr", 17, bytes.fromhex("223c00040000203c0000600061002f1a"), 16),
    # Level select: moveq #9,d1 / ext.l d0 / lsl.w d1,d0 / addi.l #$40000,d0 / move.l d0,$518.l
    # -> jsr hook_level_select (the record is built from LEVELS.MTL).
    (0x1506, "jsr", 18, bytes.fromhex("720948c0e36806800004000023c000000518"), 18),
    # Tile queue replay: bsr.w $3ab6 / subq.w #1,$1a88.l -> jsr hook_tile_replay (into clean_bg too).
    (0x1A70, "jsr", 19, bytes.fromhex("61002044537900001a88"), 10),
    # Restore all objects: move.w $a64.l,d5 -> jmp hook_restore_all (EOR/copy restores first).
    (0x1720, "jmp", 20, bytes.fromhex("3a3900000a64"), 6),
    # 64x48 collision map (index row*64 + col; the map moves to the patch, see init):
    # world position -> cell: andi.w #$f0,d1 / lsr.w #4,d0 / or.w d0,d1 / movea.l #$1e82,a0.
    (0x0570, "jsr", 21, bytes.fromhex("024100f0e8488240207c00001e82"), 14),
    # Cell -> tile row in pixels: move.w d7,d1 / andi.w #$f0,d1 (tile draw, exit position).
    (0x1A00, "jsr", 22, bytes.fromhex("3207024100f0"), 6),
    (0x1000, "jsr", 22, bytes.fromhex("3207024100f0"), 6),
    # Map builder: move.w #$bf,d6 / clr.w d7 -> jmp hook_build_map (the level file's cells).
    (0x1958, "jmp", 23, bytes.fromhex("3c3c00bf4247"), 6),
    # Scrolling (step 5): screen address of a draw: clr.l d3 / move.w d1,d3 / lsl.w #1,d1 -> jmp.
    (0x4E02, "jmp", 24, bytes.fromhex("42833601e349"), 6),
    # Line skip of a draw: ori.w #4,d1 / subi.w #$9c,d1 -> jsr hook_skip.
    (0x3B28, "jsr", 25, bytes.fromhex("004100040441009c"), 8),
    # VBL: addq.w #1,$18c.l -> jsr hook_vbl (scroll registers, HUD split).
    (0x0182, "jsr", 26, bytes.fromhex("52790000018c"), 6),
    # Flip: move.b $4e28.l,$ff8203.l / move.b $4e27.l,$ff8201.l -> jsr hook_flip.
    (0x1BC8, "jsr", 27, bytes.fromhex("13f900004e2800ff820313f900004e2700ff8201"), 20),
    # Copy the screen to the other: move.l $4e26.l,d0 -> jmp hook_copy.
    (0x1BA4, "jmp", 28, bytes.fromhex("203900004e26"), 6),
    # Fuse pixel into both screens: movem.l d0-d2,-(sp) / bchg.b #$f,$4e28.l -> jmp hook_fuse_px.
    (0x0D64, "jmp", 29, bytes.fromhex("48e7e0000879000f00004e28"), 12),
    # Clear screens ($78000/$70000): move.w #$1f3f,d0 / movea.l #$78000,a0 -> jmp hook_clear_scr.
    (0x1B8A, "jmp", 31, bytes.fromhex("303c1f3f207c00078000"), 10),
    # Left clip of a sprite: add.w d2,d7 / subi.w #$f,d7 / ble.w $4dc8 -> jmp hook_clip_left.
    (0x4D8C, "jmp", 32, bytes.fromhex("de420447000f6f000034"), 10),
    # Attract mode frame input: bsr.w $1c00 / cmp.w #$20,d0 -> jsr hook_attract_menu (Z=1 starts).
    (0x1780, "jsr", 33, bytes.fromhex("6100047eb07c0020"), 8),
    # Game start level: move.w #$27,$1736.l -> jsr hook_game_start (39 or 0 for custom packs).
    (0x1592, "jsr", 34, bytes.fromhex("33fc002700001736"), 8),
    # Next level: subq.w #1,$1736.l / bmi.w $161a -> jmp hook_next_level (forward for custom packs).
    (0x1604, "jmp", 35, bytes.fromhex("5379000017366b00000e"), 10),
    # Title screen draw ($78000): move.w #$4010,d7 / bsr.w $24a0 -> jsr hook_title_credit.
    (0x01B4, "jsr", 36, bytes.fromhex("3e3c4010610022e6"), 8),
    # IKBD byte handler: tst.b $7c10.l / bne.w $7d7a -> jmp hook_ikbd_byte (relative mouse packets).
    (0x7CEA, "jmp", 37, bytes.fromhex("4a3900007c1066000088"), 10),
    # Initial title screen draw ($78000): move.w #$2010,d7 / bsr.w $24a0 -> jsr hook_title_credit1.
    (0x0140, "jsr", 38, bytes.fromhex("3e3c20106100235a"), 8),
    # After game loop ($0166): bsr.w $157c / bra.w $126 -> jmp hook_after_game (instant [TEST] return).
    (0x0166, "jmp", 39, bytes.fromhex("610014146000ffba"), 8),
    # 2P mouse physics ($153E): 6 bsr.w calls ($01c6,$02a6,$07e8,$091a,$05ba,$0612) -> jsr hook_2p_physics.
    (0x153E, "jsr", 40, bytes.fromhex("6100ec866100ed626100f2a06100f3ce6100f06a6100f0be"), 24),
    # 2P draw + death check ($1572): bsr.w $170e / bsr.w $1e52 -> jsr hook_2p_draw.
    (0x1572, "jsr", 41, bytes.fromhex("6100019a610008da"), 8),
    # STE DMA SFX ($62F2): lsl.w #3,d0 / movea.l #$ff8800,a2 -> jmp hook_sfx.
    (0x62F2, "jmp", 42, bytes.fromhex("e748247c00ff8800"), 8),
    # In-game key check ($17A4): bsr.w $1c00 / cmp.w #$1b,d0 -> jmp hook_ingame_keys.
    (0x17A4, "jmp", 43, bytes.fromhex("6100045ab07c001b"), 8),
]

# Constants changed for the 64-column map: (text offset, original bytes, new bytes).
STATIC_PATCHES = [
    (0x19FC, bytes.fromhex("024000f0"), bytes.fromhex("024003f0")),   # cell -> x: (i & 63) * 16
    (0x101A, bytes.fromhex("0241000f"), bytes.fromhex("0241003f")),   # exit position x
    (0x08F2, bytes.fromhex("04470010"), bytes.fromhex("04470040")),   # side test: one row up
    (0x0F6E, bytes.fromhex("3e3c00b0"), bytes.fromhex("3e3c0bff")),   # exit search: every cell
    # The clip subtracts its own xmin/ymin ($4dd6/$4dd2, equal to $4dda/$4ddc on a fixed
    # screen) so a scrolling level's camera only moves the clip window (relocated longs).
    (0x4DB8, bytes.fromhex("00004dda"), bytes.fromhex("00004dd6")),
    (0x4DBE, bytes.fromhex("00004ddc"), bytes.fromhex("00004dd2")),
]

# Object table ($1fc2/$1fc4 + 10 slots of 64 bytes, then code at $2246): moved to the patch's
# obj_table (16 slots); hook table entry OBJ_ENTRY holds its address (a dc.l, not a bra).
OBJ_LO, OBJ_HI, OBJ_ENTRY = 0x1FC2, 0x2246, 30

# Sprite routine table at $4de2 (relocated longs): routine number -> (original target, hook index).
# Routines 5 (grab), 6 (the mouse, with its pixel death test) and 7 (behind) stay on the CPU;
# 6 and 7 are copied without their save writes for clean-background levels.
ROUTINE_TABLE = 0x4DE2
ROUTINE_HOOKS = {0: (0x3B36, 6), 1: (0x3B54, 7), 2: (0x3B76, 8), 3: (0x3B94, 9), 4: (0x3BB6, 10),
                 6: (0x3C38, 15), 7: (0x3C86, 16)}


def _jump_table(ints: list[int], fracs: list[int]) -> bytes:
    return struct.pack(">9h9H", *ints, *fracs)


# 50 Hz constants: (text offset, original bytes, 50 Hz bytes). The build checks the original bytes
# and writes the table into the patch (work/mt_speed.i); the patch writes the 50 Hz bytes in at
# start-up when it runs in 50 Hz mode. Every per-frame step of the 25 Hz game is halved and every
# frame count doubled.
SPEED_PATCHES = [
    (0x0282, "13fc0002000002a2", "13fc0001000002a2"),  # walk right: +2 -> +1 px per frame
    (0x0294, "13fc00fe000002a2", "13fc00ff000002a2"),  # walk left: -2 -> -1
    (0x02B4, "0240fffe", "4e714e71"),                  #   walk: drop andi.w #$fffe (x was kept even): 1 px steps
    (0x06B0, "33fc000300000670", "33fc000600000670"),  # jump: frames per jump-table step 3 -> 6 (landing)
    (0x14FE, "33fc000300000670", "33fc000600000670"),  #   (level start)
    (0x1048, "33fc000500000670", "33fc000a00000670"),  #   spring jump 5 -> 10
    # Jump table dy per frame (integer part at $7a2, fraction at $7b4, summed with addx): halved exactly.
    (0x07A2, _jump_table([0, 4, 3, 2, 1, 0, -1, -3, -4], [0] * 9).hex(),
             _jump_table([0, 2, 1, 1, 0, 0, -1, -2, -2], [0, 0, 0x8000, 0, 0x8000, 0, 0x8000, 0x8000, 0]).hex()),
    (0x0C9E, "33fc001000000c86", "33fc002000000c86"),  # fuse: one step per 16 -> 32 frames
    (0x0CFE, "02400003", "02400007"),                  #   spark redrawn every 4 -> 8 frames
    (0x0FE0, "33fc000800001090", "33fc001000001090"),  # level exit animation: first step after 8 -> 16 frames
    (0x1068, "33fc000500001090", "33fc000a00001090"),  #   then every 5 -> 10 frames
    (0x176A, "33fc00ff000017a2", "33fc01ff000017a2"),  # attract mode: 256 -> 512 frames per level
    (0x0BE2, "31bc0280602c", "31bc0180602c"),          # falling enemy restarts at dy 2 / rate $80 -> dy 1 / rate $80
]


def speed_include(text: bytes, relocs: set[int]) -> str:
    """mt_speed.i: one `dc.w offset,length / dc.b bytes / even` entry per run of changed bytes in
    SPEED_PATCHES (only the changed bytes: the rest may hold relocated addresses)."""
    lines = ["; generated by tools/build_mousetrap.py from SPEED_PATCHES: do not edit"]
    for off, old, new in SPEED_PATCHES:
        old, new = bytes.fromhex(old), bytes.fromhex(new)
        assert len(old) == len(new) and text[off:off + len(old)] == old, f"speed patch {off:#x}: original bytes differ"
        changed = [i for i in range(len(old)) if old[i] != new[i]]
        assert not any(r <= off + c < r + 4 for r in relocs for c in changed), f"speed patch {off:#x} hits a relocation"
        runs: list[list[int]] = []
        for c in changed:
            if runs and c == runs[-1][-1] + 1:
                runs[-1].append(c)
            else:
                runs.append([c])
        for run in runs:
            lines.append(f"        dc.w    ${off + run[0]:x},{len(run)}")
            lines.append("        dc.b    " + ",".join(f"${new[i]:02x}" for i in run))
            lines.append("        even")
    return "\n".join(lines) + "\n"


def read_relocs(rel: bytes) -> tuple[list[int], int]:
    """GEMDOS relocation table -> (offsets, bytes consumed)."""
    (off,) = struct.unpack_from(">I", rel, 0)
    if off == 0:
        return [], 4
    out, pos = [off], 4
    while True:
        b = rel[pos]
        pos += 1
        if b == 0:
            return out, pos
        if b == 1:
            off += 254
        else:
            off += b
            out.append(off)


def encode_relocs(offs: list[int]) -> bytes:
    if not offs:
        return b"\0\0\0\0"
    offs = sorted(set(offs))
    out = bytearray(struct.pack(">I", offs[0]))
    for prev, o in zip(offs, offs[1:]):
        d = o - prev
        assert d >= 2 and d % 2 == 0, f"bad relocation delta {d} at {o:#x}"
        while d > 254:
            out.append(1)
            d -= 254
        out.append(d)
    out.append(0)
    return bytes(out)


def extract() -> Path:
    auto = EXTRACTED / "AUTO"
    prg = auto / "MOUSE.PRG"
    if not prg.exists():
        auto.mkdir(parents=True, exist_ok=True)
        env = dict(os.environ, MTOOLS_SKIP_CHECK="1")  # Atari boot sector: mtools rejects the media byte
        for name in ["MOUSE.PRG", *DATA_FILES]:
            subprocess.run(["mcopy", "-n", "-i", str(FLOPPY), f"::AUTO/{name}", str(auto / name)],
                           check=True, env=env)
    md5 = hashlib.md5(prg.read_bytes()).hexdigest()
    assert md5 == ORIG_MD5, f"{prg}: md5 {md5}, expected {ORIG_MD5}"
    return auto


def parse_prg(raw: bytes) -> tuple[bytearray, set[int]]:
    magic, tlen, dlen, blen, slen = struct.unpack_from(">HIIII", raw, 0)
    assert magic == 0x601A and tlen == ORIG_TEXT_LEN and dlen == 0 and blen == 0 and slen == 0
    text = bytearray(raw[28:28 + tlen])
    relocs, used = read_relocs(raw[28 + tlen:])
    assert 28 + tlen + used == len(raw), "trailing bytes after the relocation table"
    return text, set(relocs)


def write_prg(text: bytes, bss: int, relocs: set[int]) -> bytes:
    return struct.pack(">HIIIIIIH", 0x601A, len(text), 0, bss, 0, 0, 0, 0) + bytes(text) + encode_relocs(list(relocs))


def assemble(text: bytes, relocs: set[int]) -> tuple[bytes, int, list[int]]:
    PATCH_OBJ.parent.mkdir(parents=True, exist_ok=True)
    SPEED_INC.parent.mkdir(parents=True, exist_ok=True)
    SPEED_INC.write_text(speed_include(text, relocs))
    subprocess.run(["vasmm68k_mot", "-Ftos", "-m68000", "-quiet", "-no-opt",
                    f"-I{PATCH_SRC.parent}", f"-I{SPEED_INC.parent}", f"-DPATCH_OFF=${PATCH_OFF:x}",
                    "-o", str(PATCH_OBJ), str(PATCH_SRC)], check=True)
    raw = PATCH_OBJ.read_bytes()
    magic, tlen, dlen, blen, slen = struct.unpack_from(">HIIII", raw, 0)
    assert magic == 0x601A
    code = raw[28:28 + tlen + dlen]
    relocs, _ = read_relocs(raw[28 + tlen + dlen + slen:])
    return code, blen, relocs


def apply_hook(text: bytearray, relocs: set[int], site: int, kind: str, index: int,
               expect: bytes, span: int):
    assert text[site:site + len(expect)] == expect, \
        f"hook {site:#x}: found {text[site:site + len(expect)].hex()}, expected {expect.hex()}"
    assert span >= 6 and span % 2 == 0
    for r in [r for r in relocs if site - 3 <= r < site + span]:
        assert r >= site, f"hook {site:#x}: relocation {r:#x} straddles the hook start"
        relocs.discard(r)
    text[site:site + 2] = b"\x4e\xf9" if kind == "jmp" else b"\x4e\xb9"
    struct.pack_into(">I", text, site + 2, PATCH_OFF + 4 * index)
    relocs.add(site + 2)
    for i in range(site + 6, site + span, 2):
        text[i:i + 2] = b"\x4e\x71"  # nop


def build(stock: bool, keep_levels: bool = False):
    auto = extract()
    orig_raw = (auto / "MOUSE.PRG").read_bytes()
    text, relocs = parse_prg(orig_raw)

    if stock:
        out = write_prg(text, 0, relocs)
        same = out == orig_raw
        print(f"stock rebuild: {len(out)} B, {len(relocs)} relocations, "
              f"{'IDENTICAL to' if same else 'DIFFERENT from'} the original MOUSE.PRG")
        raise SystemExit(0 if same else 1)

    build_sfx.build_sfx_bank()
    code, bss, prelocs = assemble(text, relocs)
    assert code[:2] == b"\x60\x00", "patch must start with its bra.w hook table"
    full = bytearray(PATCH_OFF + len(code))
    full[:len(text)] = text
    full[PATCH_OFF:] = code
    for r in prelocs:  # patch offsets (text, BSS and ORIG-relative) -> program offsets
        (v,) = struct.unpack_from(">I", full, PATCH_OFF + r)
        struct.pack_into(">I", full, PATCH_OFF + r, (v + PATCH_OFF) & 0xFFFFFFFF)
        relocs.add(PATCH_OFF + r)
    for hook in HOOKS:
        apply_hook(full, relocs, *hook)
    for off, old, new in STATIC_PATCHES:
        assert full[off:off + len(old)] == old, f"static patch {off:#x}"
        full[off:off + len(new)] = new
    assert full[0x02C4:0x02C8] == bytes.fromhex("b07c04e6"), "walk x-max at $2c4"
    (obj,) = struct.unpack_from(">I", full, PATCH_OFF + 4 * OBJ_ENTRY)
    full[obj:obj + OBJ_HI - OBJ_LO] = text[OBJ_LO:OBJ_HI]
    for r in [r for r in relocs if r < PATCH_OFF]:
        (v,) = struct.unpack_from(">I", full, r)
        if OBJ_LO <= v < OBJ_HI:
            struct.pack_into(">I", full, r, obj + v - OBJ_LO)
    for routine, (target, index) in ROUTINE_HOOKS.items():
        at = ROUTINE_TABLE + 4 * routine
        assert at in relocs and struct.unpack_from(">I", full, at)[0] == target, f"routine table entry {routine}"
        struct.pack_into(">I", full, at, PATCH_OFF + 4 * index)
    size = len(full) + bss
    assert size <= MAX_PROGRAM, f"program {size:#x} B would overlap the game's fixed buffers"

    dst = OVERLAY / "AUTO"
    saved_levels = (dst / "LEVELS.MTL").read_bytes() if keep_levels and (dst / "LEVELS.MTL").is_file() else None
    packs_dir = dst / "PACKS"
    saved_packs = {p.name: p.read_bytes() for p in packs_dir.iterdir() if p.is_file()} if packs_dir.is_dir() else {}
    if OVERLAY.exists():
        shutil.rmtree(OVERLAY)
    dst.mkdir(parents=True)
    for name in DATA_FILES:
        shutil.copy2(auto / name, dst / name)
    (dst / "LEVELS.MTL").write_bytes(saved_levels if saved_levels is not None else mtl.convert((auto / "SCRENS1.BIN").read_bytes()))
    if saved_packs:
        packs_dir.mkdir(parents=True, exist_ok=True)
        for name, data in saved_packs.items():
            (packs_dir / name).write_bytes(data)
    lost_mtl = BUILD / "LOSTLVLS.MTL"
    orig_a = GAME_DIR / "originals" / "Mouse Trap (1987)(Micro Value)[a].st"
    if orig_a.is_file():
        with tempfile.TemporaryDirectory() as td:
            subprocess.run(["mcopy", "-i", str(orig_a), "::SCRENS2.BIN", td],
                           env={**os.environ, "MTOOLS_SKIP_CHECK": "1"}, check=True)
            s2 = (Path(td) / "SCRENS2.BIN").read_bytes()
        lost_levels = mtl.convert_lost((auto / "SCRENS1.BIN").read_bytes(), s2)
        BUILD.mkdir(parents=True, exist_ok=True)
        lost_mtl.write_bytes(mtl.encode(lost_levels))
    if lost_mtl.is_file():
        packs_dir.mkdir(parents=True, exist_ok=True)
        (packs_dir / "LOSTLVLS.MTL").write_bytes(lost_mtl.read_bytes())
    (dst / "MOUSE.PRG").write_bytes(write_prg(full, bss, relocs))
    print(f"built {dst / 'MOUSE.PRG'}: TEXT {len(full):#x}, BSS {bss:#x}, patch {len(code)} B, "
          f"{len(HOOKS)} hooks, {len(relocs)} relocations, {MAX_PROGRAM - size} B to spare")
    if EDITOR_SRC.exists():
        ed_bin = dst / "MTEDIT.BIN"
        subprocess.run(["vasmm68k_mot", "-Fbin", "-m68000", "-quiet", "-no-opt",
                        f"-I{PATCH_SRC.parent}", "-o", str(ed_bin), str(EDITOR_SRC)], check=True)
        ed_size = ed_bin.stat().st_size
        assert ed_size <= 65536, f"MTEDIT.BIN {ed_size} B > 65536 B"
        print(f"built {ed_bin}: {ed_size} B ({65536 - ed_size} B free)")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--stock", action="store_true", help="rebuild the original MOUSE.PRG and compare")
    ap.add_argument("--keep-levels", action="store_true", help="preserve an existing work/disk_overlay/AUTO/LEVELS.MTL")
    args = ap.parse_args()
    build(args.stock, args.keep_levels)
