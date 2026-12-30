#!/usr/bin/env python3
"""Build Double Dragon Arcade (native 68k Atari STE) and verify artifacts.

Runs tools/build_assets.py (generating DATA/*.BIN and src/sprite_ids.inc),
assembles src/main.s -> <out>/DDARCADE.PRG via vasmm68k_mot, verifies the
GEMDOS $601a header and all 8 DATA/*.BIN files, and reports the RAM footprint.
"""
from __future__ import annotations

import argparse
import shutil
import struct
import subprocess
import sys
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
TOOLS_DIR = GAME_DIR / "tools"
SRC_DIR = GAME_DIR / "src"
DEFAULT_OUT = GAME_DIR / "build" / "game"

REQUIRED_DATA = (
    "CORE_SPR.BIN",
    "M1_TILES.BIN",
    "M1_MAP.BIN",
    "M1_SPR.BIN",
    "HUD_FONT.BIN",
    "M1_PAL.BIN",
    "TITLE.BIN",
    "ARC_MUS.BIN",
    "ARC_SFX.BIN",
)

# Temp files freed via GEMDOS Mfree after copying into resident buffers
FREED_TEMP_DATA = ("TITLE.BIN", "M1_PAL.BIN")

# Fixed runtime buffer allocations in src/main.s (excluding PRG & DATA/)
RUNTIME_BUFFERS_BYTES = (
    47872 + 256      # BUF0 (272 lines = full 256px arcade height + slack)
    + 47872 + 256    # BUF1
    + 2560           # HUD_BUF (top)
    + 640            # HUD_TOP_MASK
    + 2560           # HUD_BOT
    + 640            # HUD_BOT_MASK
    + 5120           # BANNER_BUF (160x32 4-plane)
    + 24576          # SAVE0
    + 24576          # SAVE1
    + 4096           # HUD_SAVE0
    + 4096           # HUD_SAVE1
    + 4096           # VOL_TBL
    + 2048           # DMA_RING
    + 32000 + 256    # TITLE_SCR
    + 3072           # SPR_REMAP_BUF (68k palette-remap scratch buffer)
)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out",
        type=Path,
        default=DEFAULT_OUT,
        help=f"Output game directory (default: {DEFAULT_OUT})",
    )
    parser.add_argument(
        "--skip-assets",
        action="store_true",
        help="Skip regenerating DATA/*.BIN if all required files already exist",
    )
    args = parser.parse_args()

    out_dir = args.out.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    default_data = DEFAULT_OUT / "DATA"
    out_data = out_dir / "DATA"

    need_assets = (not args.skip_assets) or (
        not all((default_data / name).is_file() for name in REQUIRED_DATA)
    )
    if need_assets:
        subprocess.run(
            [sys.executable, str(TOOLS_DIR / "build_assets.py")],
            cwd=GAME_DIR,
            check=True,
        )

    if out_data.resolve() != default_data.resolve():
        if out_data.exists():
            shutil.rmtree(out_data)
        shutil.copytree(default_data, out_data)

    prg_path = out_dir / "DDARCADE.PRG"
    subprocess.run(
        [
            "vasmm68k_mot",
            "-Ftos",
            "-m68000",
            "-spaces",
            "-Isrc",
            "-o",
            str(prg_path),
            "src/main.s",
        ],
        cwd=GAME_DIR,
        check=True,
    )

    prg = prg_path.read_bytes()
    magic = struct.unpack(">H", prg[:2])[0]
    assert magic == 0x601A, f"DDARCADE.PRG is not GEMDOS $601a (got {magic:#06x})"
    tlen, dlen, blen, slen = struct.unpack(">IIII", prg[2:18])

    data_total = 0
    data_resident = 0
    for name in REQUIRED_DATA:
        p = out_data / name
        assert p.is_file() and p.stat().st_size > 0, f"Missing or empty {p}"
        sz = p.stat().st_size
        data_total += sz
        if name not in FREED_TEMP_DATA:
            data_resident += sz

    prg_ram = tlen + dlen + blen + 0x100 + 0x1000  # basepage + 4 KB stack
    total_ram = prg_ram + data_resident + RUNTIME_BUFFERS_BYTES
    print(
        f"Built {prg_path}: {len(prg):,} B "
        f"(text={tlen:,} data={dlen:,} bss={blen:,} sym={slen:,})"
    )
    print(
        f"DATA/ ({len(REQUIRED_DATA)} files): {data_total:,} B "
        f"({data_total / 1024:.1f} KB on disk, {data_resident / 1024:.1f} KB resident after temp Mfree)"
    )
    print(
        f"Estimated 1 MB STE RAM footprint: {total_ram:,} B "
        f"({total_ram / 1024:.1f} KB, ~{(1024 * 1024 - total_ram) / 1024:.0f} KB gross remaining before TOS)"
    )


if __name__ == "__main__":
    main()
