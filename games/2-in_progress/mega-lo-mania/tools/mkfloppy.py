#!/usr/bin/env python3
"""Build real-hardware-safe 3-disk Atari ST floppy release (.st + .msa) for Mega Lo Mania v1.0."""
from __future__ import annotations

import os
import shutil
import struct
import subprocess
import tempfile
import zipfile
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BUILD_HD = GAME_DIR / "build" / "hd"
DIST_DIR = GAME_DIR / "dist"


def set_tos_serial(disk: Path, serial3: bytes) -> bytes:
    assert len(serial3) == 3
    raw = bytearray(disk.read_bytes())
    raw[8:11] = serial3
    if (sum(struct.unpack(">256H", raw[:512])) & 0xFFFF) == 0x1234:
        raw[510] ^= 0x01
    st_bytes = bytes(raw)
    disk.write_bytes(st_bytes)
    return st_bytes


def st_to_msa(st: bytes, tracks: int, sides: int, spt: int) -> bytes:
    track_len = spt * 512
    assert len(st) == tracks * sides * track_len
    out = bytearray(struct.pack(">HHHHH", 0x0E0F, spt, sides - 1, 0, tracks - 1))
    for o in range(0, len(st), track_len):
        out += struct.pack(">H", track_len) + st[o:o + track_len]
    # Verify round-trip length
    assert len(out) == 10 + tracks * sides * (2 + track_len)
    return bytes(out)


def mformat_disk(path: Path, tracks: int, sides: int, spt: int, label: str) -> None:
    if (tracks, sides, spt) == (80, 2, 9):
        subprocess.run(
            ["mformat", "-C", "-f", "720", "-v", label, "-i", str(path), "::"],
            check=True,
        )
    else:
        subprocess.run(
            [
                "mformat", "-C", "-t", str(tracks), "-h", str(sides), "-s", str(spt),
                "-v", label, "-i", str(path), "::",
            ],
            check=True,
        )


def mmd(disk: Path, dirname: str) -> None:
    subprocess.run(["mmd", "-i", str(disk), f"::{dirname}"], check=True)


def mcopy(disk: Path, src: Path, dst: str) -> None:
    subprocess.run(["mcopy", "-i", str(disk), "-m", str(src), f"::{dst}"], check=True)


def main() -> None:
    DIST_DIR.mkdir(parents=True, exist_ok=True)
    data_dir = BUILD_HD / "DATA"
    assert (BUILD_HD / "MLM.PRG").is_file(), "Run build_hd.py first!"

    with tempfile.TemporaryDirectory(prefix="mlm_flp_") as td:
        tmp = Path(td)

        # ---- Disk 1: 720 KB (80x2x9) Boot + Core + Amiga SFX/MOD ----
        d1 = tmp / "MLM_Disk1.st"
        mformat_disk(d1, 80, 2, 9, "MLMDISK1")
        mmd(d1, "AUTO")
        mmd(d1, "DATA")
        mcopy(d1, BUILD_HD / "MLM.PRG", "AUTO/MLM.PRG")
        for fn in ("MLM", "AMIGASFX.BIN", "MODMUSIC.BIN"):
            mcopy(d1, data_dir / fn, f"DATA/{fn}")
        d1_bytes = set_tos_serial(d1, b"ML1")
        d1_msa = st_to_msa(d1_bytes, 80, 2, 9)

        # ---- Disk 2: 720 KB (80x2x9) RAM-Preloaded Amiga Speech (2 MB+ STE/Falcon) ----
        d2 = tmp / "MLM_Disk2.st"
        mformat_disk(d2, 80, 2, 9, "MLMDISK2")
        mmd(d2, "DATA")
        mcopy(d2, data_dir / "AMIGASPL.BIN", "DATA/AMIGASPL.BIN")
        d2_bytes = set_tos_serial(d2, b"ML2")
        d2_msa = st_to_msa(d2_bytes, 80, 2, 9)

        # ---- Disk 3: 800 KB (80x2x10) Intro + Full Gameplay + Editor ----
        d3 = tmp / "MLM_Disk3.st"
        mformat_disk(d3, 80, 2, 10, "MLMDISK3")
        mmd(d3, "DATA")
        for p in sorted(data_dir.iterdir()):
            if p.name.endswith(".SPL") or p.name in ("MLM", "AMIGASFX.BIN", "MODMUSIC.BIN", "AMIGASPL.BIN", "CUSTOM.MLM"):
                continue
            mcopy(d3, p, f"DATA/{p.name}")
        d3_bytes = set_tos_serial(d3, b"ML3")
        d3_msa = st_to_msa(d3_bytes, 80, 2, 10)

        writing_txt = """Mega Lo Mania Enhanced v1.0 (enhanced by dad_prg) - Floppy Disk Set
===================================================================

Files & Exact Geometries:
  MLM_Disk1.st / MLM_Disk1.msa   720 KB (80 tracks, 2 sides,  9 sectors/track = 737,280 bytes)
    Boot disk (AUTO\\MLM.PRG + core engine + Amiga SFX/MOD).
  MLM_Disk2.st / MLM_Disk2.msa   720 KB (80 tracks, 2 sides,  9 sectors/track = 737,280 bytes)
    Speech disk (DATA\\AMIGASPL.BIN) for 2 MB+ STE / Mega STE / Falcon.
    (1 MB machines skip Disk 2 automatically; 2 MB+ machines can press Esc to skip.)
  MLM_Disk3.st / MLM_Disk3.msa   800 KB (80 tracks, 2 sides, 10 sectors/track = 819,200 bytes)
    Game disk (intro + all islands + Island/Campaign Creator).
    Once Disk 3 is inserted, no further disk swaps are needed during play!

Media Requirement:
  - Use Double-Density (DD, 720 KB) 3.5" floppy disks (NOT 1.44 MB HD disks,
    or tape over the HD hole).
  - For Gotek / FlashFloppy / HxC / Hatari: use the .msa or .st files directly.

Writing Real Floppy Disks:
  - Greaseweazle (PC/Mac/Linux):
      gw write --format=atarist.720 MLM_Disk1.st
      gw write --format=atarist.720 MLM_Disk2.st
      gw write --format=atarist.800 MLM_Disk3.st
  - DOS Makedisk (PC with 3.5" FDC):
      MAKEDISK MLM_Disk1.st /AUTO
      MAKEDISK MLM_Disk2.st /AUTO
      MAKEDISK MLM_Disk3.st /AUTO
  - Atari ST (JayMSA / MSA Converter):
      Write MLM_Disk1.msa, MLM_Disk2.msa, and MLM_Disk3.msa directly on the ST.

Custom Campaign Sharing (A:\\CUSTOM.MLM):
  - In the Island Editor, toggle HD -> A: to save or load A:\\CUSTOM.MLM on any
    standard 720 KB formatted floppy disk.
"""

        out_zip = DIST_DIR / "MegaLoMania_Enhanced_v1.0_Floppy.zip"
        with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as z:
            z.writestr("MLM_Disk1.st", d1_bytes)
            z.writestr("MLM_Disk1.msa", d1_msa)
            z.writestr("MLM_Disk2.st", d2_bytes)
            z.writestr("MLM_Disk2.msa", d2_msa)
            z.writestr("MLM_Disk3.st", d3_bytes)
            z.writestr("MLM_Disk3.msa", d3_msa)
            z.writestr("WRITING_DISKS.TXT", writing_txt.encode("ascii"))

        print(f"Built {out_zip} ({out_zip.stat().st_size:,} bytes)")


if __name__ == "__main__":
    main()
