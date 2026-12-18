#!/usr/bin/env python3
"""
Package Flood STE Enhanced v1.1 into:
  - dist/Flood_hd_v1.1.zip      (Hard-drive folder: FLO.PRG + AM_MUS.BIN + AM_SFX.BIN + game data)
  - dist/Flood_floppy_v1.1.zip  (Auto-booting 720 KB Atari ST/STE floppy image Flood_v1.1.st)
"""
import argparse
import os
import shutil
import struct
import subprocess
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ORIG_FILES = ROOT / "originals" / "FLOODGX" / "FILES"
OVERLAY = ROOT / "work" / "disk_overlay"
DIST = ROOT / "dist"

SKIP_ORIG = {"FLO.FIC", "INTRO.TOS", "LOADER.PRG"}


def make_readme(version: str) -> str:
    return f"""Flood — Atari STE Enhanced ({version})
======================================

Original game: Bullfrog Productions / Electronic Arts (1990)
Target: 1 MB Atari STE (also runs cleanly on ST, Mega ST, Mega STE, TT, Falcon)

What's new in {version}:
- True 50.0 Hz STE hardware 1-pixel scrolling (VBASE + HSCROLL + LINEWID) with
  corkscrew ring buffers, Timer B line-191 HBLANK-synced HUD split, 50 Hz sprite
  interpolation, and smoothly damped 1-pixel camera (authentic 25.0 Hz physics).
- STE Blitter acceleration for tilemap redraw (with 21-tile cached-background
  fast path) and 32x32 masked sprites (automatic CPU fallback on plain ST).
- Smooth 1-pixel horizontal scrolling following Quiffy continuously via the
  STE Blitter barrel shifter (FXSR) + pixel-aligned water overlay (replaces
  the ST original's jerky 128-pixel chunk jumps).
- Fixed 25.0 Hz VBL frame pacing: eliminates 8 MHz slowdowns (17.5 -> 25.0 fps)
  and caps fast machines (16 MHz Mega STE, 32 MHz TT, Falcon) to authentic speed
  instead of running at 2.5x-2.9x speed.
- Full Amiga 4-channel stereo audio on STE DMA (12,517 Hz):
  * Authentic Amiga title, high-score, and ending music (TRACK.DA + INSTR.DA)
  * Authentic Amiga 4-channel stereo in-game SFX (FLDFX.DU + FLDFX.IN)
  * Automatic fallback to ST YM audio on plain ST (with Falcon YM-mirror fix).
- Restored Amiga 12-bit STE palettes for tilesets B and C (ST originally
  duplicated tileset A's palette across all three slots).
- Zero-lag IKBD Joystick Event Reporting ($14) with overrun-safe ISR and
  shorter Blitter HOG chunks (eliminates 1-frame polling lag when exiting
  water / wrapping ledges, matching Amiga responsiveness).
- Fixed staircase walk-animation aliasing (pauses walk-cycle counter during
  dry mid-air drops so Quiffy animates cleanly on every step).

How to run:
- Hard drive: copy the FLOOD folder anywhere on your hard drive and run FLO.PRG.
- Floppy: boot from Flood_{version}.st (auto-starts from \\AUTO\\FLO.PRG).
"""


def package(version: str = "v1.1.1"):
    # Ensure fresh build
    subprocess.run(["python3", str(ROOT / "tools" / "build_flood.py")], check=True)
    DIST.mkdir(parents=True, exist_ok=True)

    data_files = sorted(p for p in ORIG_FILES.iterdir() if p.is_file() and p.name not in SKIP_ORIG)
    overlay_files = [OVERLAY / "FLO.PRG", OVERLAY / "AM_MUS.BIN", OVERLAY / "AM_SFX.BIN"]
    for p in overlay_files:
        assert p.exists(), f"Missing built file: {p}"

    readme_txt = make_readme(version)

    # 1. Hard-drive zip
    hd_zip = DIST / f"Flood_hd_{version}.zip"
    with zipfile.ZipFile(hd_zip, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("FLOOD/README.TXT", readme_txt)
        for p in overlay_files + data_files:
            zf.write(p, f"FLOOD/{p.name}")
    print(f"Created {hd_zip} ({hd_zip.stat().st_size:,} B)")

    # 2. Auto-booting 720 KB Atari ST floppy image (.st)
    with tempfile.TemporaryDirectory(prefix="flood_flp_") as td:
        st_img = Path(td) / f"Flood_{version}.st"
        # Create blank 720 KB image (80 tracks, 2 heads, 9 sectors/track = 737,280 B)
        st_img.write_bytes(b"\x00" * (80 * 2 * 9 * 512))
        env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
        subprocess.run(
            ["mformat", "-i", str(st_img), "-f", "720", "-v", "FLOOD_STE", "::"],
            check=True,
            env=env,
        )
        subprocess.run(["mmd", "-i", str(st_img), "::/AUTO"], check=True, env=env)
        # Put FLO.PRG in \AUTO\ so it auto-boots, with data files in root A:\
        subprocess.run(["mcopy", "-i", str(st_img), str(OVERLAY / "FLO.PRG"), "::/AUTO/FLO.PRG"], check=True, env=env)
        for p in [OVERLAY / "AM_MUS.BIN", OVERLAY / "AM_SFX.BIN"] + data_files:
            subprocess.run(["mcopy", "-i", str(st_img), str(p), f"::/{p.name}"], check=True, env=env)

        # Patch distinct Atari ST TOS 24-bit serial ($08..$0A) & guard against $1234 boot checksum
        raw = bytearray(st_img.read_bytes())
        raw[8:11] = b"FL1"
        if (sum(struct.unpack(">256H", raw[:512])) & 0xFFFF) == 0x1234:
            raw[510] ^= 0x01
        st_img.write_bytes(bytes(raw))

        # Write paired uncompressed .msa (80 tracks x 2 sides x 9 spt)
        msa_img = Path(td) / f"Flood_{version}.msa"
        msa_out = bytearray(struct.pack(">HHHHH", 0x0E0F, 9, 1, 0, 79))
        track_bytes = 9 * 512
        for t in range(80):
            for s in range(2):
                off = (t * 2 + s) * track_bytes
                msa_out += struct.pack(">H", track_bytes) + raw[off:off + track_bytes]
        msa_img.write_bytes(bytes(msa_out))

        writing_txt = f"""Flood {version} enhanced by dad_prg - writing to a real floppy
===================================================================

Format: Standard 720 KB DS/DD Atari ST/STE floppy (80 tracks, 2 sides,
9 sectors/track, 512 bytes/sector = 737,280 bytes), auto-booting via
A:\\AUTO\\FLO.PRG.

Recommended:
- Gotek / HxC / MiSTer: copy Flood_{version}.st or Flood_{version}.msa directly.
- Real ST / PC floppy writer: write Flood_{version}.msa (or Flood_{version}.st
  as standard 720 KB Atari ST DS/DD).
- Greaseweazle:
    gw write --format=atarist.720 Flood_{version}.st
""".replace("\n", "\r\n")

        flp_zip = DIST / f"Flood_floppy_{version}.zip"
        with zipfile.ZipFile(flp_zip, "w", zipfile.ZIP_DEFLATED) as zf:
            zf.writestr("README.TXT", readme_txt)
            zf.writestr("WRITING_DISKS.TXT", writing_txt)
            zf.write(st_img, st_img.name)
            zf.write(msa_img, msa_img.name)
        print(f"Created {flp_zip} ({flp_zip.stat().st_size:,} B)")

    # 3. Verify floppy image & build standalone auto-booting hard-disk image (.vhd)
    bench_root = ROOT.parent.parent.parent
    subprocess.run(["python3", str(bench_root / "tools" / "check_floppy.py"), str(flp_zip)], check=True)
    subprocess.run(["python3", str(bench_root / "tools" / "make_game_vhds.py"), "flood"], check=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", default="v1.2.2")
    args = ap.parse_args()
    package(args.version)
