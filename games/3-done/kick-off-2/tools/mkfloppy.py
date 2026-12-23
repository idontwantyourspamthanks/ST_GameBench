#!/usr/bin/env python3
"""Build a single-disk 720 KB DS/DD Atari ST/STE floppy image (.st + .msa) for Kick Off 2 Enhanced v1.1.0.

    python3 tools/mkfloppy.py

Layout (standard DS/DD 80-track, 9-sector, 2-side FAT12 720 KB .st/.msa, spc=2):
  A:\\DESKTOP.INF + NEWDESK.INF : auto-runs A:\\RUNME.TOS on cold boot (TOS 1.04/1.62/2.06)
  A:\\RUNME.TOS, HAGA, PATCHED.TXT
  A:\\FILES\\K2LA, KRD, D15RF.FIC, D15RH.FIC, KO2STE.STE, KO2LOW.STE, AMIGASND.SND, AMIGAP0..3.STE
"""
from __future__ import annotations

import os
import shutil
import struct
import subprocess
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FLOPPY_BUILD = ROOT / "build"
DIST = ROOT / "dist"
VER = "1.1.0"
DATE = os.environ.get("DATE", "2026-12-01")

TRACKS = 80
SIDES = 2
SPT = 9
SECTOR_SIZE = 512
DISK_BYTES = TRACKS * SIDES * SPT * SECTOR_SIZE  # 737,280 bytes (720 KB DS/DD)

# Minimal Atari TOS DESKTOP.INF (TOS 1.x) and NEWDESK.INF (TOS 2.x/3.x) that auto-run A:\RUNME.TOS
DESKTOP_INF = (
    "#a000000\r\n"
    "#b000000\r\n"
    "#c???000?000<00<?00;;400;0;;;4440??0;;?0?;0;;;0??03111103\r\n"
    "#d                                             \r\n"
    "#Z 01 A:\\RUNME.TOS@\r\n"
    "#E 18 13 \r\n"
    "#W 00 00 02 06 26 0C 00 @\r\n"
    "#M 00 00 00 FF A FLOPPY DISK@ @ \r\n"
    "#M 00 01 00 FF B FLOPPY DISK@ @ \r\n"
    "#T 00 03 02 FF   TRASH@ @ \r\n"
    "#F FF 04   @ *.*@ \r\n"
    "#D FF 01   @ *.*@ \r\n"
    "#G 03 FF   *.APP@ @ \r\n"
    "#G 03 FF   *.PRG@ @ \r\n"
    "#P 03 FF   *.TTP@ @ \r\n"
    "#F 03 04   *.TOS@ @ \r\n"
    "\x1a"
).encode("latin-1")

NEWDESK_INF = (
    "#a000000\r\n"
    "#b000000\r\n"
    "#c7770007000600070055200505552220770557075055507703111103\r\n"
    "#d                                             \r\n"
    "#Z 01 A:\\RUNME.TOS@\r\n"
    "#E 18 03 00 06 43\r\n"
    "#W 00 00 02 06 26 0C 00 @\r\n"
    "#M 00 00 00 FF A FLOPPY DISK@ @ \r\n"
    "#M 00 01 00 FF B FLOPPY DISK@ @ \r\n"
    "#T 00 03 02 FF   TRASH@ @ \r\n"
    "#F FF 04   @ *.*@ \r\n"
    "#D FF 01   @ *.*@ \r\n"
    "#G 03 FF   *.APP@ @ \r\n"
    "#G 03 FF   *.PRG@ @ \r\n"
    "#Y 03 FF   *.GTP@ @ \r\n"
    "#P 03 FF   *.TTP@ @ \r\n"
    "#F 03 04   *.TOS@ @ \r\n"
).encode("latin-1")

FLOPPY_README = f"""Kick Off 2 + World Cup 90 Enhanced v{VER} by dad_prg - Floppy Edition ({DATE})
============================================================================

Single standard Atari ST / STE DS/DD 720 KB floppy image (80 tracks x 9 sectors
x 2 sides, 737,280 bytes, FAT12 spc=2). Works on real stock Atari ST / STE DS/DD
drives, Gotek / FlashFloppy / HxC, MiSTerFPGA, and Hatari.

Requirements
  @REQUIREMENTS@
  Plain 1 MB ST runs Classic ST. These are experimental test disks.

How to run:
  - Insert KickOff2_Enhanced_v{VER}.st (or .msa) into Drive A: and cold-boot.
  - TOS auto-runs A:\\RUNME.TOS via DESKTOP.INF (TOS 1.x) / NEWDESK.INF (TOS 2.x+).
  - In-game saves are stored in A:\\FILES\\.

Controls (STE Enhanced):
  - @REFRESH@
  - Esc during match: exit match back to menu.

See PATCHED.TXT on the disk for full details.
""".replace("\n", "\r\n")

WRITING_DISKS_TXT = f"""Writing Kick Off 2 Enhanced v{VER} Floppy Image to Real Disks / Gotek / Greaseweazle
================================================================================

The image is a standard Atari ST DS/DD 720 KB floppy:
  Geometry: {TRACKS} tracks, {SIDES} sides, {SPT} sectors/track, {SECTOR_SIZE} bytes/sector ({DISK_BYTES:,} B)
  Format:   FAT12, 2 sectors/cluster (Atari TOS 1.04 / 1.62 / 2.06 compatible)

Both .ST and uncompressed .MSA images are included with identical contents.
Use the .MSA file with Atari ST/PC disk writers (JayMSA, MSA Converter,
FloImg, Gotek/FlashFloppy, Greaseweazle) so explicit {TRACKS}x{SIDES}x{SPT} geometry is
always preserved without guessing.

Greaseweazle example:
  gw write --format=atari.st.720 KickOff2_Enhanced_v{VER}.st
""".replace("\n", "\r\n")


def make_720k_disk(img: Path, label: str, serial3: bytes, env: dict) -> None:
    """Create a 720 KB DS/DD FAT12 image with Atari-clean BPB and non-$1234 checksum."""
    img.write_bytes(b"\x00" * DISK_BYTES)
    subprocess.run(
        [
            "mkfs.fat",
            "-F", "12",
            "-S", str(SECTOR_SIZE),
            "-s", "2",
            "-R", "1",
            "-f", "2",
            "-r", "112",
            "-n", label,
            "-i", "4B4F3201",
            str(img),
        ],
        check=True,
        env=env,
    )
    bpb = bytearray(img.read_bytes())
    bpb[0:3] = b"\xeb\x3c\x90"
    bpb[8:11] = serial3
    struct.pack_into("<HBHBHH", bpb, 11, SECTOR_SIZE, 2, 1, 2, 112, TRACKS * SIDES * SPT)
    bpb[21] = 0xF9
    struct.pack_into("<HHHH", bpb, 22, 3, SPT, SIDES, 0)
    if (sum(struct.unpack(">256H", bpb[:512])) & 0xFFFF) == 0x1234:
        bpb[510] ^= 1
    img.write_bytes(bpb)


def st_to_msa(st_bytes: bytes, tracks: int = TRACKS, spt: int = SPT, sides: int = SIDES) -> bytes:
    """Convert raw .st image to uncompressed .msa (explicit geometry header)."""
    track_bytes = spt * SECTOR_SIZE
    assert len(st_bytes) == tracks * sides * track_bytes
    out = bytearray(struct.pack(">HHHHH", 0x0E0F, spt, sides - 1, 0, tracks - 1))
    pos = 0
    for _ in range(tracks * sides):
        out.extend(struct.pack(">H", track_bytes))
        out.extend(st_bytes[pos : pos + track_bytes])
        pos += track_bytes
    return bytes(out)


def build_floppy(compact: bool) -> tuple[Path, Path, Path]:
    tree = FLOPPY_BUILD / ("floppy_1mb" if compact else "floppy")
    prefix = "KickOff2_1MB" if compact else "KickOff2_Enhanced"
    assert (tree / "RUNME.TOS").is_file(), "Run tools/ko2patch.py first!"
    FLOPPY_BUILD.mkdir(parents=True, exist_ok=True)
    DIST.mkdir(parents=True, exist_ok=True)

    st_name = f"{prefix}_v{VER}.st"
    msa_name = f"{prefix}_v{VER}.msa"
    st_path = FLOPPY_BUILD / st_name
    msa_path = FLOPPY_BUILD / msa_name
    zip_path = DIST / f"{prefix}_v{VER}_Floppy.zip"

    # Omit optional cover scan & text docs so everything fits on one 720 KB disk with save room
    skip_root = {"KICK2.SWR", "KICKOFF2.PCH", "LOG.TXT", "README.TXT"}

    env = dict(os.environ, MTOOLS_SKIP_CHECK="1", TZ="UTC")
    with tempfile.TemporaryDirectory(prefix="ko2flop-") as td:
        td_p = Path(td)
        img = td_p / st_name
        make_720k_disk(img, "KO2LOW11" if compact else "KO2STE11",
                       b"K2L" if compact else b"K2M", env)

        for inf_name, inf_data in (("DESKTOP.INF", DESKTOP_INF), ("NEWDESK.INF", NEWDESK_INF)):
            p = td_p / inf_name
            p.write_bytes(inf_data)
            subprocess.run(["mcopy", "-i", str(img), str(p), f"::/{inf_name}"], check=True, env=env)

        patched_txt = td_p / "PATCHED.TXT"
        patched_txt.write_text(
            (ROOT / "patches" / "README_HD.TXT")
            .read_text()
            .replace("\u2014", "-")
            .replace("\u2013", "-")
            .replace("\n", "\r\n"),
            encoding="latin-1",
            errors="replace",
        )
        subprocess.run(["mcopy", "-i", str(img), str(patched_txt), "::/PATCHED.TXT"], check=True, env=env)

        for p in sorted(tree.iterdir()):
            if p.is_file() and p.name not in skip_root:
                subprocess.run(["mcopy", "-i", str(img), str(p), f"::/{p.name}"], check=True, env=env)

        # HAGA snapshots the TOS drive table after scanning FILES. RUNME
        # then reads K2LA followed by D15RH.FIC. Place its tail on the
        # directory track so the first swapped TOS seek starts in sync.
        last = tree / "FILES/D15RH.FIC"
        subprocess.run(["mcopy", "-i", str(img), str(last), "::/D15RH.FIC"], check=True, env=env)
        subprocess.run(["mmd", "-i", str(img), "::/FILES"], check=True, env=env)
        subprocess.run(["mmove", "-i", str(img), "::/D15RH.FIC", "::/FILES/"], check=True, env=env)
        for p in sorted((tree / "FILES").iterdir()):
            if p.is_file() and p != last:
                subprocess.run(["mcopy", "-i", str(img), str(p), f"::/FILES/{p.name}"], check=True, env=env)

        print("=== Kick Off 2 Floppy (720 KB DS/DD 80x2x9) ===")
        print(subprocess.run(["mdir", "-i", str(img), "::/", "::/FILES"], capture_output=True, text=True, check=True, env=env).stdout)

        st_bytes = img.read_bytes()
        # Identify the contiguous file and first directory sector on
        # the finished image, including the final partial sector.
        payload = last.read_bytes()
        end = st_bytes.index(payload) + len(payload) - 1
        directory = st_bytes.index(b".          \x10", 14 * SECTOR_SIZE)
        track_bytes = SPT * SIDES * SECTOR_SIZE
        assert directory % SECTOR_SIZE == 0 and end // track_bytes == directory // track_bytes
        print("HAGA snapshot and last preload track", end // track_bytes)
        msa_bytes = st_to_msa(st_bytes)
        shutil.copy2(img, st_path)
        msa_path.write_bytes(msa_bytes)

        with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zf:
            requirement = ("1 MB STE edition. Double buffering and DMA sound." if compact else
                           "Main edition. 2 MB+ STE for triple buffering. 1 MB runs Classic ST.")
            zf.writestr("README.TXT", FLOPPY_README.replace("@REQUIREMENTS@", requirement)
                        .replace("@REFRESH@", "Fixed at 50 Hz PAL. Radar starts off. Press D to turn it on or off." if compact else
                                 "Press H during play to switch between 50 and 60 Hz.")
                        .replace("KickOff2_Enhanced", prefix))
            zf.writestr("WRITING_DISKS.TXT", WRITING_DISKS_TXT.replace("KickOff2_Enhanced", prefix))
            zf.write(st_path, st_name)
            zf.writestr(msa_name, msa_bytes)

    print(f"Built {st_path} ({st_path.stat().st_size:,} B)")
    print(f"Built {msa_path} ({msa_path.stat().st_size:,} B)")
    print(f"Built {zip_path} ({zip_path.stat().st_size:,} B)")
    return st_path, msa_path, zip_path


if __name__ == "__main__":
    build_floppy(False)
    build_floppy(True)
