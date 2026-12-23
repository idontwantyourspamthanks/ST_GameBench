#!/usr/bin/env python3
"""Build Toyota Celica GT Rally Enhanced (GEMDOS HD/VHD/Floppy tree) into build/game/."""
from __future__ import annotations

import shutil
import struct
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ORIG_EMP = ROOT / "originals" / "Toyota Celica GT Rally (1990)(Gremlin)[cr Empire].st"
BUILD = ROOT / "build" / "game"
FILES = BUILD / "FILES"
VERSION = "1.1"


def read_chain_skew(img: bytes, side: int, start_trk: int, length: int) -> bytes:
    """Extract a file following the disk's sector-9 track-chain FAT and 5-track sector skew."""
    fat_off = 0x1200 if side == 0 else 0x2600
    fat = img[fat_off : fat_off + 256]
    out = bytearray()
    trk = start_trk
    while len(out) < length:
        skew = (trk % 5) * 2
        base = (trk * 20 + side * 10) * 512
        for i in range(10):
            ps = (i + skew) % 10
            out.extend(img[base + ps * 512 : base + (ps + 1) * 512])
        nxt = fat[trk]
        if nxt == 0xFF and len(out) < length:
            raise RuntimeError(f"early EOF side={side} trk={trk}")
        trk = nxt
    return bytes(out[:length])


def extract_all(img: bytes, out_dir: Path) -> list[tuple[str, int]]:
    out_dir.mkdir(parents=True, exist_ok=True)
    extracted = []
    for side, dir_off in ((0, 0x0A00), (1, 0x1E00)):
        for i in range(0, 0x1400, 32):
            e = img[dir_off + i : dir_off + i + 32]
            if not e[:1].strip() or not all(32 <= c < 127 for c in e[:26]):
                break
            name = e[:26].decode("ascii").strip()
            size, trk = struct.unpack(">IH", e[26:32])
            data = read_chain_skew(img, side, trk, size)
            if name == "rally":
                data = patch_rally_text(data)
            (out_dir / name.upper()).write_bytes(data)
            extracted.append((name.upper(), len(data)))
    return extracted


def patch_rally_text(rally: bytes) -> bytes:
    """Replace Empire banner with dad_prg credit + apply 1990 Gremlin-style driver roster."""
    r = bytearray(rally)
    # Exact Empire banner at rally+0x778b (44 bytes):
    # b'Cracked by Angel Face/v8\x02\tx- THE EMPIRE 1990'
    old = b"Cracked by Angel Face/v8\x02\tx- THE EMPIRE 1990"
    idx = r.find(old)
    assert idx >= 0, "Expected Empire crack banner in rally"
    new = f"Enhanced by dad_prg v{VERSION}\x02\tx- GT RALLY".encode("ascii")
    assert len(new) <= len(old)
    new = new.ljust(len(old), b" ")
    r[idx : idx + len(old)] = new

    # 1990 Gremlin-style driver roster ($00116c = rally+0x0b6c, 34 fixed 19-byte slots).
    # Keeps original favourites (Fungus The Bogeyman, Colin McRoe, Rustle Brookes, etc.)
    # and replaces duplicates/entries with Ryan's 1990 parody names.
    drv_base = 0x116C - 0x600
    assert r[drv_base : drv_base + 19] == b"Juha Kankkunen     ", "Unexpected driver table offset"
    drv_replacements = {
        0: "Juha Cant-kunen",
        2: "Carlos Signs",
        14: "Alex Floor-io",
        20: "Ari Flatanan",
        23: "Timo Salon-On",
        26: "Mikael Hairicsson",
        27: "Miki Bison",
        28: "Markku Allen-Key",
        29: "Didier Oreo",
        30: "Bjorn Tobewild",
        31: "Possum Born",
        32: "Mike Kwikland",
        33: "Patrick Two-Zac",
    }
    for slot, name in drv_replacements.items():
        b = name.encode("ascii")
        assert len(b) <= 19, f"Driver name too long ({len(b)} > 19): {name!r}"
        off = drv_base + slot * 19
        r[off : off + 19] = b.ljust(19, b" ")
    return bytes(r)


def build_runme(out_path: Path) -> None:
    src = ROOT / "patches" / "runme.s"
    subprocess.run(
        ["vasmm68k_mot", "-Ftos", "-m68000", "-quiet", "-o", str(out_path), str(src)],
        check=True,
    )
    print(f"Built {out_path} ({out_path.stat().st_size:,} B)")


def build_editor(out_path: Path) -> None:
    src = ROOT / "patches" / "editor.s"
    subprocess.run(
        ["vasmm68k_mot", "-Ftos", "-m68000", "-quiet", "-o", str(out_path), str(src)],
        check=True,
    )
    print(f"Built {out_path} ({out_path.stat().st_size:,} B)")


def build_orig_templates(out_path: Path) -> None:
    """Create read-only FILES/ORIGSTG.DAT (3 x 16,000 B: England, Mexico, Finland)."""
    import sys

    sys.path.insert(0, str(ROOT / "tools"))
    import celicacamp

    eng_bin = ROOT / "patches" / "orig_england.bin"
    if eng_bin.exists() and eng_bin.stat().st_size == 16000:
        eng = eng_bin.read_bytes()
    else:
        eng = celicacamp.gen_stage_raw(country=0, finish_seg=300, seed=1990)
    mex = celicacamp.gen_stage_raw(country=1, finish_seg=300, seed=1991)
    fin = celicacamp.gen_stage_raw(country=2, finish_seg=300, seed=1992)
    out_path.write_bytes(eng + mex + fin)
    print(f"Built {out_path} ({out_path.stat().st_size:,} B)")


def build_all() -> None:
    if BUILD.exists():
        shutil.rmtree(BUILD)
    FILES.mkdir(parents=True, exist_ok=True)
    img = ORIG_EMP.read_bytes()
    items = extract_all(img, FILES)
    total = sum(sz for _, sz in items)
    print(f"Extracted {len(items)} files into {FILES} ({total:,} B)")
    build_runme(BUILD / "RUNME.TOS")
    build_editor(BUILD / "EDITOR.TOS")
    build_orig_templates(FILES / "ORIGSTG.DAT")
    # Build sample 4-stage campaign into build/game/CAMPAIGN/DADPRG.CRG
    import sys

    sys.path.insert(0, str(ROOT / "tools"))
    import celicacamp

    camp_dir = BUILD / "CAMPAIGN"
    camp_dir.mkdir(parents=True, exist_ok=True)
    celicacamp.build_sample_campaign(camp_dir / "DADPRG.CRG")
    celicacamp.build_1990_season(camp_dir / "1990WRC.CRG")


if __name__ == "__main__":
    build_all()
