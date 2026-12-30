#!/usr/bin/env python3
"""Build a real-hardware-safe 800 KB (80x2x10) auto-booting floppy release
(.st + uncompressed .msa + WRITING_DISKS.TXT) for Super Hang-On Enhanced."""
from __future__ import annotations

import os
import struct
import subprocess
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "build" / "game"
DIST = ROOT / "dist"
VERSION = "1.1"
ST_NAME = f"SuperHangOn_v{VERSION}.st"
MSA_NAME = f"SuperHangOn_v{VERSION}.msa"
OUT_ZIP = DIST / f"SuperHangOn_Enhanced_v{VERSION}_Floppy.zip"

WRITING_DISKS = f"""Super Hang-On Enhanced v{VERSION} - Floppy Writing Guide
enhanced by dad_prg v{VERSION}
====================================================

Contents:
  {ST_NAME}   (819,200 bytes, 800 KB DD: 80 tracks x 2 sides x 10 sectors/track)
  {MSA_NAME}  (uncompressed Magic Shadow Archiver pair, exact round-trip of .st)

Media required:
  - Standard 3.5" DD (Double Density) floppy disk formatted 80x2x10 (800 KB).
    Do NOT format a 1.44 MB HD disk as DD without taping the HD sense hole;
    real Atari ST drives expect true DD media.
  - Strictly 80 tracks (compatible with every real Atari ST drive).
  - Auto-boots directly from A:\\AUTO\\RUNME.PRG on TOS 1.04, 1.62, 2.06, 3.06, 4.02.
  - Includes RUNME.TOS (Boot Menu), EDITOR.TOS (WYSIWYG Track Editor),
    FILES\\*, and COURSES\\ (WORLDTR.SHC & SPRNTGP.SHC) with ~94 KB free for
    saving custom .SHC track packs directly on the floppy!

Writing on PC / macOS / Linux:
  - Greaseweazle:
      gw write --tracks=c=0-79:h=0-1 {ST_NAME}
  - HxC / Gotek USB Floppy Emulator:
      Copy {ST_NAME} (or {MSA_NAME}) directly to the USB stick. Standard 800 KB
      (80/2/10) geometry is auto-detected by FlashFloppy and HxC firmware.
  - FloImg (Windows):
      Select {ST_NAME} -> Write to floppy (800 KB, 80 tracks, 2 sides, 10 spt).
  - DOS Makedisk:
      makedisk {ST_NAME} (explicit 80/2/10 geometry, valid non-zero spt*sides).

Writing on a real Atari ST / STE / Mega STE / TT / Falcon:
  - Use JayMSA or MSA Converter with {MSA_NAME} -> write to a DD disk
    (80 tracks, 2 sides, 10 sectors/track).

Hardware notes:
  - 1 MB STfm (TOS 1.04) & STE (TOS 1.62): 2-px smooth pre-shifted rivals,
    Timer-B-gated triple buffering, 35-36 / 30-31 fps (50 Hz) and
    34.8-36.2 / 30.67 fps (60 Hz). Plain-STE Blitter used strictly on STE.
  - 2 MB+ Mega STE (16 MHz, TOS 2.06): 1-px smooth pre-shifted rivals,
    exact 200 Hz race-speed parity, locked 60 fps with 16 MHz + cache.
  - 4 MB+ TT030 (32 MHz, TOS 3.06) & Falcon 030 (14 MB, TOS 4.02):
    68030 I+D cache flush, MMU TC.E=0 (TT0/TT1 preserved), Falcon VIDEL
    ST-Low auto-switch (RGB & VGA), and DMA sound crossbar init.
  - Track Editor (EDITOR.TOS): runs in ~221 KB RAM (safe on 1 MB STfm).
    Press [R] in Test Drive to restart instantly, [ESC] to return to Editor.
  - Preloads all 34 graphics chunks into RAM once at boot (zero disk swaps).
"""


def set_tos_serial(disk: Path, serial3: bytes) -> bytes:
    assert len(serial3) == 3
    raw = bytearray(disk.read_bytes())
    raw[8:11] = serial3
    # Ensure non-bootable AUTO\ disk never sums to $1234
    if (sum(struct.unpack(">256H", raw[:512])) & 0xFFFF) == 0x1234:
        raw[510] ^= 0x01
    # Verify BPB safety: (spt * nsides) & 0xFFFF != 0
    spt = struct.unpack_from("<H", raw, 0x18)[0]
    nsides = struct.unpack_from("<H", raw, 0x1A)[0]
    assert (spt * nsides) & 0xFFFF != 0
    st_bytes = bytes(raw)
    disk.write_bytes(st_bytes)
    return st_bytes


def st_to_msa(st: bytes, tracks: int = 80, sides: int = 2, spt: int = 9) -> bytes:
    track_len = spt * 512
    assert len(st) == tracks * sides * track_len
    out = bytearray(struct.pack(">HHHHH", 0x0E0F, spt, sides - 1, 0, tracks - 1))
    for o in range(0, len(st), track_len):
        out += struct.pack(">H", track_len) + st[o : o + track_len]
    assert len(out) == 10 + tracks * sides * (2 + track_len)
    return bytes(out)


def build_floppy() -> Path:
    DIST.mkdir(parents=True, exist_ok=True)
    runme = BUILD / "RUNME.TOS"
    editor = BUILD / "EDITOR.TOS"
    files_dir = BUILD / "FILES"
    courses_dir = BUILD / "COURSES"
    readme_src = ROOT / "patches" / "README_HD.TXT"
    assert runme.is_file() and editor.is_file() and files_dir.is_dir(), "Run tools/shopatch.py first"

    env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
    with tempfile.TemporaryDirectory() as td:
        tp = Path(td)
        st_path = tp / ST_NAME
        msa_path = tp / MSA_NAME
        readme_path = tp / "README.TXT"
        readme_path.write_bytes(readme_src.read_text(encoding="ascii").replace("\r\n", "\n").replace("\n", "\r\n").encode("ascii"))

        st_path.write_bytes(b"\x00" * (80 * 2 * 10 * 512))
        subprocess.run(
            ["mformat", "-i", str(st_path), "-t", "80", "-h", "2", "-s", "10", "-v", "SUPERHANG", "-N", "20261225", "::"],
            env=env,
            check=True,
        )
        subprocess.run(["mmd", "-i", str(st_path), "::AUTO", "::FILES", "::COURSES"], env=env, check=True)
        subprocess.run(
            ["mcopy", "-i", str(st_path), str(runme), "::AUTO/RUNME.PRG"],
            env=env,
            check=True,
        )
        subprocess.run(
            ["mcopy", "-i", str(st_path), str(editor), "::EDITOR.TOS"],
            env=env,
            check=True,
        )
        for p in sorted(files_dir.iterdir()):
            if p.is_file():
                subprocess.run(
                    ["mcopy", "-i", str(st_path), str(p), f"::FILES/{p.name}"],
                    env=env,
                    check=True,
                )
        if courses_dir.is_dir():
            for p in sorted(courses_dir.glob("*.SHC")):
                subprocess.run(
                    ["mcopy", "-i", str(st_path), str(p), f"::COURSES/{p.name}"],
                    env=env,
                    check=True,
                )
        subprocess.run(
            ["mcopy", "-i", str(st_path), str(readme_path), "::README.TXT"],
            env=env,
            check=True,
        )
        st_bytes = set_tos_serial(st_path, b"SH1")
        msa_path.write_bytes(st_to_msa(st_bytes, 80, 2, 10))

        with zipfile.ZipFile(OUT_ZIP, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
            zf.write(st_path, ST_NAME)
            zf.write(msa_path, MSA_NAME)
            zf.writestr("WRITING_DISKS.TXT", WRITING_DISKS.replace("\n", "\r\n"))

    print(f"Built {OUT_ZIP} ({OUT_ZIP.stat().st_size:,} B)")
    return OUT_ZIP


if __name__ == "__main__":
    build_floppy()
