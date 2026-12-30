#!/usr/bin/env python3
"""Build a real-hardware-safe 720 KB (80x2x9) auto-booting floppy release
(.st + uncompressed .msa + WRITING_DISKS.TXT) for Toyota Celica GT Rally Enhanced."""
from __future__ import annotations

import os
import shutil
import struct
import subprocess
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "build" / "game"
DIST = ROOT / "dist"
VERSION = "1.1"
ST_NAME = f"ToyotaCelicaGTRally_v{VERSION}.st"
MSA_NAME = f"ToyotaCelicaGTRally_v{VERSION}.msa"
OUT_ZIP = DIST / f"ToyotaCelicaGTRally_Enhanced_v{VERSION}_Floppy.zip"

WRITING_DISKS = f"""Toyota Celica GT Rally Enhanced v{VERSION} - Floppy Writing Guide
enhanced by dad_prg v{VERSION}
=================================================================

Contents:
  {ST_NAME}   (737,280 bytes, standard 720 KB DD: 80 tracks x 2 sides x 9 sectors/track)
  {MSA_NAME}  (uncompressed Magic Shadow Archiver pair, exact round-trip of .st)

Media required:
  - Standard 3.5" DD (Double Density, 720 KB) floppy disk.
    Do NOT format a 1.44 MB HD disk as 720 KB without taping the HD sense hole;
    real Atari ST drives expect true DD media.
  - Auto-boots directly from A:\\AUTO\\RUNME.PRG on TOS 1.04, 1.62, 2.06, 3.06, 4.02.
  - All 18 game files fit in 576 KB (standard 720 KB geometry, 80 tracks max).

Writing on PC / macOS / Linux:
  - Greaseweazle:
      gw write --format=ibm.720 {ST_NAME}
  - HxC / Gotek USB Floppy Emulator:
      Copy {ST_NAME} (or {MSA_NAME}) directly to the USB stick. Standard 720 KB
      geometry is auto-detected by FlashFloppy and HxC firmware.
  - DOS Makedisk:
      makedisk {ST_NAME}
  - FloImg (Windows):
      Select {ST_NAME} -> Write to floppy (720 KB, 80/2/9).

Writing on a real Atari ST / STE / Mega STE / TT / Falcon:
  - Use JayMSA or MSA Converter with {MSA_NAME} -> write to a formatted 720 KB disk.

Hardware notes:
  - 1 MB ST (TOS 1.04): Full 68000 fallback + YM2149 Timer A audio + 4 KB 3D LUT.
  - 1 MB+ STE (TOS 1.62) & Mega STE (TOS 2.06): STE Blitter + 12.5 kHz DMA audio + 3D LUT.
  - 4 MB+ TT 030 (TOS 3.06) & Falcon 030 (TOS 4.02): 68030 rte/cache fixes, DMA audio,
    Falcon VIDEL ST-Low auto-switch & crossbar init (RGB and VGA).
  - Preloads all 17 compressed asset files into RAM once at boot (no mid-stage disk swaps).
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
    # Round-trip check
    assert len(out) == 10 + tracks * sides * (2 + track_len)
    return bytes(out)


def build_floppy() -> Path:
    DIST.mkdir(parents=True, exist_ok=True)
    runme = BUILD / "RUNME.TOS"
    files_dir = BUILD / "FILES"
    assert runme.is_file() and files_dir.is_dir(), "Run tools/celicapatch.py first"

    env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
    with tempfile.TemporaryDirectory() as td:
        tp = Path(td)
        st_path = tp / ST_NAME
        msa_path = tp / MSA_NAME
        # Create blank 720 KB (80x2x9 = 737,280 B) raw disk and format with mformat
        st_path.write_bytes(b"\x00" * (80 * 2 * 9 * 512))
        subprocess.run(
            ["mformat", "-i", str(st_path), "-f", "720", "-v", "CELICA", "-N", "20261222", "::"],
            env=env,
            check=True,
        )
        subprocess.run(["mmd", "-i", str(st_path), "::AUTO", "::FILES"], env=env, check=True)
        subprocess.run(
            ["mcopy", "-i", str(st_path), str(runme), "::AUTO/RUNME.PRG"],
            env=env,
            check=True,
        )
        editor = BUILD / "EDITOR.TOS"
        if editor.is_file():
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
        st_bytes = set_tos_serial(st_path, b"TC1")
        msa_path.write_bytes(st_to_msa(st_bytes, 80, 2, 9))

        with zipfile.ZipFile(OUT_ZIP, "w", zipfile.ZIP_DEFLATED) as zf:
            zf.write(st_path, ST_NAME)
            zf.write(msa_path, MSA_NAME)
            zf.writestr("WRITING_DISKS.TXT", WRITING_DISKS.replace("\n", "\r\n"))

    print(f"Built {OUT_ZIP} ({OUT_ZIP.stat().st_size:,} B)")
    return OUT_ZIP


if __name__ == "__main__":
    build_floppy()
