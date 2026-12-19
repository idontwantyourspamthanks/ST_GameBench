#!/usr/bin/env python3
"""Build local Flood 030 HD zip and standalone auto-booting TT030 ACSI VHD."""
import argparse
import subprocess
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ORIG_FILES = ROOT.parent.parent / "4-released" / "flood" / "originals" / "FLOODGX" / "FILES"
OVERLAY = ROOT / "work" / "disk_overlay"
DIST = ROOT / "dist"

SKIP_ORIG = {"FLO.FIC", "INTRO.TOS", "LOADER.PRG"}


def make_readme(version: str) -> str:
    return f"""Flood 030 — Atari TT030 / Falcon 030 Deluxe Edition ({version})
=================================================================

Original game: Bullfrog Productions / Electronic Arts (1990)
Enhanced by:   dad_prg 030 {version}
Targets:
  - Atari TT030 (TOS 3.06+, 4 MB+ ST-RAM; TT-RAM used automatically when present)
  - Atari Falcon 030 (TOS 4.02+, RGB PAL 50 Hz or VGA 60 Hz)

Features in {version}:
- Native 68030 build with _MCH detection, cookie-free I+D cache flush, and
  automatic Mxalloc ST-RAM / TT-RAM placement (PRGFLAGS=0 keeps DMA/video in ST-RAM).
- Unified 256-color hardware engine (automatic ST-Low fallback if AM_GFX.BIN is absent):
  * TT030: TT Low 320x480x256 (EsetShift $0700), 200->400 doubled & centered
  * Falcon 030: VIDEL 320x200x256 RGB ($0023) / 320x240x256 VGA ($0113)
- Restored Amiga Deluxe Artwork (AM_GFX.BIN):
  * Skippable 8-frame 32-color BIG_PIC. Quiffy intro
  * Full 32-color TITLE.SC with seamless interactive gold menu box
  * Live 16-color TEMPFILE High-Score backdrop with chrome/purple score overlay
  * Restored END_SCRE steamroller squish ending on Level 42 completion
    (using the authentic Amiga END_SCREEN palette at RUN_PROG+$cf28)
- Enhanced 256-color gameplay:
  * 16-band atmospheric cavern depth gradient + 0.5x sculpted stone arches, fluted columns & riveted pipes
  * True 48% RGB alpha-blended translucent tinted water overlay + animated surface foam crests
  * Live splash arcs, dust, and cyan/white/gold ambient sparkle particles (32 max)
  * Per-tileset 128-color BLOCKA / BLOCKB / BLOCKC palettes
- 25,033 Hz linearly interpolated stereo Virtual Paula DMA audio (Falcon crossbar
  configured automatically at $ffff8930=$0001; no FPATCH.PRG needed).
- Power-user runtime toggles (in-game):
  * F8: toggle 256-color Deluxe <-> Classic ST-Low Fast (~48-57 fps) live
  * F9: toggle 25,033 Hz <-> 50,066 Hz stereo DMA audio live (8 KB ST-RAM ring)
- All Flood STE v1.2.3 stability fixes (24-bit frontbuf, bf_unpack fix,
  copy-protection bypass, IKBD event mode + overrun recovery, TOS-safe YM Port A,
  staircase walk-animation fix).

How to run:
- Hard drive: copy the FLOOD030 folder onto your TT030 or Falcon 030 hard drive
  and launch FLO_030.PRG from the GEM Desktop (or AUTO).
- Standalone ACSI VHD (TT030 / Hatari / ACSI2STM / MiSTer): mount
  Flood030_{version}.vhd as ACSI 0. It auto-boots directly from C:\\AUTO\\FLO_030.PRG.
  (Falcon 030 has no ACSI port — copy the FLOOD030 folder to IDE/SCSI/CF.)

Note on floppy: Flood 030's restored Amiga assets (~912 KB total with game data)
exceed a standard 720 KB DS/DD floppy, so releases ship as HD zip + ACSI VHD.
""".replace("\n", "\r\n")


def package(version: str = "v0.4"):
    subprocess.run(["python3", str(ROOT / "tools" / "build_flood_030.py")], check=True)
    DIST.mkdir(parents=True, exist_ok=True)

    data_files = sorted(p for p in ORIG_FILES.iterdir() if p.is_file() and p.name not in SKIP_ORIG)
    overlay_files = [
        OVERLAY / "FLO_030.PRG",
        OVERLAY / "AM_GFX.BIN",
        OVERLAY / "AM_MUS.BIN",
        OVERLAY / "AM_SFX.BIN",
    ]
    for p in overlay_files:
        assert p.exists(), f"Missing built file: {p}"

    hd_zip = DIST / f"Flood030_hd_{version}.zip"
    with zipfile.ZipFile(hd_zip, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("FLOOD030/README.TXT", make_readme(version))
        for p in overlay_files + data_files:
            zf.write(p, f"FLOOD030/{p.name}")
    print(f"Created {hd_zip} ({hd_zip.stat().st_size:,} B)")

    bench_root = ROOT.parent.parent.parent
    subprocess.run(["python3", str(bench_root / "tools" / "make_game_vhds.py"), "flood-030"], check=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", default="v0.4")
    args = ap.parse_args()
    package(args.version)
