#!/usr/bin/env python3
"""Build local Flood 030 HD zip and standalone auto-booting TT030 ACSI VHD."""
import argparse
import subprocess
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ORIG_FILES = ROOT.parent.parent.parent / "4-released" / "flood" / "originals" / "FLOODGX" / "FILES"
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
  * Skippable 8-frame 32-color BIG_PIC. Quiffy intro (true Amiga palette)
  * Full 32-color TITLE.SC with seamless interactive gold menu box &
    gold LOADING LEVEL / PLEASE WAIT box between levels
  * Live 16-color greyscale TEMPFILE High-Score backdrop with persistent
    FLOOD030.HIS (88 B, checksummed) save/load across sessions
  * Restored END_SCRE steamroller squish ending on Level 42 completion
    (using the authentic Amiga END_SCREEN palette at RUN_PROG+$cf28)
- Enhanced 256-color gameplay:
  * 32-step smooth dark cavern depth gradient (true 18-bit VIDEL longs on Falcon,
    12-bit Banks 2/3/10/11 on TT030) with opaque rock mortar & clean exit arch
  * Orthogonal translucent tinted water, scroll-safe pale-cyan surface shimmer,
    and underwater-only rising bubbles (exact-pixel W_BLOCKS test)
  * Incremental +/-1-column horizontal scroll cache & immediate VBASE hardware
    latching (locked 49.9 fps Falcon RGB / 59.8 fps TT030, zero flicker/hitch)
  * Per-tileset 256-color BLOCKA / BLOCKB / BLOCKC palettes
- Audio:
  * Falcon 030: Motorola DSP 56001 49,170 Hz 16-bit stereo 4-ch linearly
    interpolated Virtual Paula mixer (AM_DSP.BIN, 4,096-word SSI TX ring,
    O(1) loop wrap, live 1-pole underwater low-pass filter, crossbar routed
    automatically; falls back cleanly to 25,033 Hz DMA if DSP absent/disabled)
  * TT030 / non-DSP: 25,033 Hz / 50,066 Hz (F9) linearly interpolated stereo DMA
    with matching 1-pole underwater low-pass filter
- Native Falcon 030 Jaguar Joypad Port A ($ffff9200/$ffff9202; never polled on TT030):
  * D-pad + Fire A/B/C, Pause -> P, * -> Restart life, Option -> F8, 9 -> F9
- Power-user runtime toggles (in-game, with on-screen toasts):
  * F7 (TT030): toggle 320x480 line-doubled <-> crisp CRT scanlines
  * F8: toggle 256-color Deluxe <-> Classic ST-Low Fast live
  * F9: toggle DSP 49 kHz 16-bit <-> DMA 25 kHz (Falcon) / 25 kHz <-> 50 kHz (TT030)
- All Flood STE v1.2.4 stability fixes (24-bit frontbuf, bf_unpack fix,
  copy-protection bypass, IKBD event mode + overrun recovery, TOS-safe YM Port A,
  staircase walk-animation fix).

How to run:
- Hard drive: copy the FLOOD030 folder onto your TT030 or Falcon 030 hard drive
  and launch FLO_030.PRG from the GEM Desktop (or AUTO).
- Standalone ACSI VHD (TT030 / Hatari / ACSI2STM / MiSTer): mount
  Flood030_{version}.vhd as ACSI 0. It auto-boots directly from C:\\AUTO\\FLO_030.PRG.
  (Falcon 030 has no ACSI port — copy the FLOOD030 folder to IDE/SCSI/CF.)

Note on floppy: Flood 030's restored Amiga assets (~915 KB total with game data)
exceed a standard 720 KB DS/DD floppy, so releases ship as HD zip + ACSI VHD.
""".replace("\n", "\r\n")


def package(version: str = "v0.7"):
    subprocess.run(["python3", str(ROOT / "tools" / "build_flood_030.py")], check=True)
    DIST.mkdir(parents=True, exist_ok=True)

    data_files = sorted(p for p in ORIG_FILES.iterdir() if p.is_file() and p.name not in SKIP_ORIG)
    overlay_files = [
        OVERLAY / "FLO_030.PRG",
        OVERLAY / "AM_GFX.BIN",
        OVERLAY / "AM_MUS.BIN",
        OVERLAY / "AM_SFX.BIN",
        OVERLAY / "AM_DSP.BIN",
    ]
    for p in overlay_files:
        assert p.exists(), f"Missing built file: {p}"

    hd_zip = DIST / f"Flood030_hd_{version}.zip"
    with zipfile.ZipFile(hd_zip, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("FLOOD030/README.TXT", make_readme(version))
        for p in overlay_files + data_files:
            zf.write(p, f"FLOOD030/{p.name}")
    print(f"Created {hd_zip} ({hd_zip.stat().st_size:,} B)")

    bench_root = ROOT.parent.parent.parent.parent
    subprocess.run(["python3", str(bench_root / "tools" / "make_game_vhds.py"), "flood-030"], check=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", default="v0.7")
    args = ap.parse_args()
    package(args.version)
