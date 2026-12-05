#!/usr/bin/env python3
"""Build real-hardware-safe 720 KB (.st + .msa) floppy release for Little Computer People."""

from __future__ import annotations

import os
import shutil
import struct
import subprocess
import tempfile
import zipfile
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
ORIG_DATA = GAME_DIR / "work" / "extracted" / "DATA"
ORIG_CONAN = GAME_DIR / "work" / "extracted" / "CONAN"
ORIG_DESKTOP = GAME_DIR / "work" / "extracted" / "DESKTOP.INF"
BUILD_PRG = GAME_DIR / "build" / "LCP.PRG"
DIST_DIR = GAME_DIR / "dist"

VERSION = "0.4"
FLOPPY_ZIP = DIST_DIR / f"LittleComputerPeople_Enhanced_v{VERSION}_Floppy.zip"
ST_NAME = f"LittleComputerPeople_v{VERSION}.st"
MSA_NAME = f"LittleComputerPeople_v{VERSION}.msa"


def set_tos_serial(disk: Path, serial3: bytes) -> bytes:
    """Set distinct Atari ST 24-bit TOS serial ($08..$0A) and prevent $1234 boot checksum."""
    assert len(serial3) == 3
    raw = bytearray(disk.read_bytes())
    raw[8:11] = serial3
    if (sum(struct.unpack(">256H", raw[:512])) & 0xFFFF) == 0x1234:
        raw[510] ^= 0x01
    st_bytes = bytes(raw)
    disk.write_bytes(st_bytes)
    return st_bytes


def st_to_msa(st: bytes, tracks: int = 80, sides: int = 2, spt: int = 9) -> bytes:
    """Convert raw .st image to uncompressed .msa and verify round-trip."""
    track_len = spt * 512
    assert len(st) == tracks * sides * track_len
    out = bytearray(struct.pack(">HHHHH", 0x0E0F, spt, sides - 1, 0, tracks - 1))
    for o in range(0, len(st), track_len):
        out += struct.pack(">H", track_len) + st[o : o + track_len]
    msa = bytes(out)

    # Round-trip verification
    magic, mspt, msides_m1, start_t, end_t = struct.unpack(">HHHHH", msa[:10])
    assert (magic, mspt, msides_m1, start_t, end_t) == (0x0E0F, spt, sides - 1, 0, tracks - 1)
    pos = 10
    rebuilt = bytearray()
    for _ in range((end_t - start_t + 1) * (msides_m1 + 1)):
        (tlen,) = struct.unpack(">H", msa[pos : pos + 2])
        pos += 2
        assert tlen == track_len
        rebuilt += msa[pos : pos + tlen]
        pos += tlen
    assert pos == len(msa) and bytes(rebuilt) == st
    return msa


def make_desktop_inf() -> bytes:
    """Clean standard DESKTOP.INF / NEWDESK.INF with #Z 01 A:\\LCP.PRG@ autorun."""
    lines = [
        "#a000000",
        "#b000000",
        "#c7770007000600070055200505552220770557075055507703111103",
        "#d                                             ",
        "#E 18 01",
        "#Z 01 A:\\LCP.PRG@ ",
        "#W 00 00 00 07 26 0C 00 @",
        "#W 00 00 02 0B 26 09 00 @",
        "#W 00 00 0A 0F 1A 09 00 @",
        "#W 00 00 0E 01 1A 09 00 @",
        "#M 00 00 00 FF A FLOPPY DISK@ @ ",
        "#M 00 01 00 FF B FLOPPY DISK@ @ ",
        "#T 00 03 02 FF   TRASH@ @ ",
        "#F FF 04   @ *.*@ ",
        "#D FF 01   @ *.*@ ",
        "#G 03 FF   *.APP@ @ ",
        "#G 03 FF   *.PRG@ @ ",
        "#P 03 FF   *.TTP@ @ ",
        "#F 03 04   *.TOS@ @ ",
    ]
    return ("\r\n".join(lines) + "\r\n").encode("latin-1")


def writing_disks_txt() -> bytes:
    text = f"""Little Computer People (Enhanced v{VERSION}) -- Floppy Writing Guide
===================================================================

Images included:
  * {ST_NAME}   (737,280 bytes, raw Atari ST GEMDOS FAT)
  * {MSA_NAME}  (uncompressed Magic Shadow Archiver)

Disk Geometry:
  * Standard 720 KB Double-Density (DD): 80 tracks, 2 sides, 9 sectors/track, 512 bytes/sector
  * Use Double-Density (DD) 720 KB disks ONLY (not 1.44 MB HD disks, or tape over the HD hole).
  * Distinct Atari ST TOS 24-bit serial at $08..$0A: "LCP".

Writing to real 3.5" floppy disks:
  * PC / DOS Makedisk:   makedisk {ST_NAME} a:
  * PC / FloImg:         Write {ST_NAME} or {MSA_NAME} directly (standard 720 KB DD)
  * Greaseweazle:        gw write --format=atarist.720 {ST_NAME}
  * HxC Floppy Emulator: Convert {ST_NAME} or {MSA_NAME} to .HFE (720 KB DD)
  * Real Atari ST:       Use JayMSA or MSA Converter on {MSA_NAME}

Booting:
  * Insert disk in Drive A: and power on (or reset).
  * DESKTOP.INF auto-launches A:\\LCP.PRG on TOS 1.x/2.x/3.x.
  * Note: The game writes house state to A:\\DATA\\HYBER, so keep the disk write-enabled
    if you want your Little Computer Person's state saved.
"""
    return text.replace("\n", "\r\n").encode("latin-1")


def main() -> None:
    assert BUILD_PRG.is_file(), f"Missing {BUILD_PRG}; run lcp_patch.py first"
    DIST_DIR.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, MTOOLS_SKIP_CHECK="1")

    with tempfile.TemporaryDirectory(prefix="lcp-floppy-") as td:
        tmp = Path(td)
        st_path = tmp / ST_NAME
        st_path.write_bytes(b"\x00" * (80 * 2 * 9 * 512))
        subprocess.run(
            ["mformat", "-i", str(st_path), "-f", "720", "-v", "LCP_V01", "::"],
            check=True,
            env=env,
        )

        # Copy files in clean order
        subprocess.run(["mcopy", "-i", str(st_path), str(BUILD_PRG), "::LCP.PRG"], check=True, env=env)
        subprocess.run(["mcopy", "-i", str(st_path), str(ORIG_CONAN), "::CONAN"], check=True, env=env)

        dinf = tmp / "DESKTOP.INF"
        dinf.write_bytes(make_desktop_inf())
        subprocess.run(["mcopy", "-i", str(st_path), str(dinf), "::DESKTOP.INF"], check=True, env=env)
        subprocess.run(["mcopy", "-i", str(st_path), str(dinf), "::NEWDESK.INF"], check=True, env=env)

        subprocess.run(["mmd", "-i", str(st_path), "::DATA"], check=True, env=env)
        for item in sorted(ORIG_DATA.iterdir()):
            if item.is_file():
                subprocess.run(
                    ["mcopy", "-i", str(st_path), str(item), f"::DATA/{item.name}"],
                    check=True,
                    env=env,
                )

        st_bytes = set_tos_serial(st_path, b"LCP")
        msa_bytes = st_to_msa(st_bytes, tracks=80, sides=2, spt=9)

        with zipfile.ZipFile(FLOPPY_ZIP, "w", compression=zipfile.ZIP_DEFLATED) as z:
            z.writestr(ST_NAME, st_bytes)
            z.writestr(MSA_NAME, msa_bytes)
            z.writestr("WRITING_DISKS.TXT", writing_disks_txt())

    print(f"Wrote {FLOPPY_ZIP}")


if __name__ == "__main__":
    main()
