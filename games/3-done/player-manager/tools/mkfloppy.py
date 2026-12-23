#!/usr/bin/env python3
"""Build a 2-disk 800 KB DS/DD Atari ST/STE floppy set (.st) for Player Manager v1.4.

    python3 tools/mkfloppy.py

Layout (extended DS/DD 80-track, 10-sector, 2-side FAT12 800 KB .st images, spc=2):
  Disk 1 (Manager & Boot Disk):
    A:\\DESKTOP.INF + NEWDESK.INF : auto-runs A:\\RUNME.TOS on cold boot (TOS 1.04/1.62/2.06)
    A:\\RUNME.TOS, HAGA, PLAYMA.PCH, PATCHED.TXT, README.TXT
    A:\\FILES\\PMLA, PRD, D15RF.FIC, D15RH.FIC, DEMO92.DAT, PMEXT.BIN, LG_*.BIN
    ~170 KB free on Disk 1 for career save games!
  Disk 2 (Kick Off 2 Match Engine & STE Amiga Media Disk):
    FILES\\KRD, KO2ENG.BIN, KO2HND.BIN, KO2STE.BIN, AMIGASND.BIN, AMIGAP0..3.BIN, PMCODE.BIN
    ~185 KB free!

Supports BOTH:
  - Single floppy drive (A:): clean on-screen prompt to swap Disk 1 <-> Disk 2 before/after matches.
  - Dual floppy drives (A: = Disk 1, B: = Disk 2): auto-detects Disk 2 in Drive B: with ZERO swaps!
"""
import datetime
import os
import re
import shutil
import struct
import subprocess
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "build" / "game"
DIST = ROOT / "dist"
VER = "1.5.10"
DATE = os.environ.get("DATE", datetime.date.today().isoformat())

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

FLOPPY_README = f"""Player Manager v{VER} enhanced by dad_prg - 2-Disk 800 KB DS/DD Floppy Edition ({DATE})
==================================================================================

Two standard Atari ST / STE extended DS/DD 800 KB floppy images (80 tracks x
10 sectors x 2 sides, 819,200 bytes each, FAT12 spc=2). Works on real stock
Atari ST / STE DS/DD drives, Gotek / FlashFloppy / HxC, MiSTerFPGA, and Hatari.

Requirements:
  - 2 MB RAM minimum (verified on 2 MB and 4 MB Atari STE / ST)
  - Atari STE (2 MB+): triple-buffered 50 FPS Amiga tiled pitches (4 conditions),
    hardware fine scroll, Blitter HUD, active player underline, and 6.25 kHz DMA audio!
  - Plain Atari ST (2 MB+): automatically runs classic ST Kick Off 2 visuals & YM audio.

How to run (Dual-Drive / Gotek / MiSTer / Hatari - ZERO SWAPS):
  - Insert PlayerManager_v{VER}_disk1.st into Drive A:
  - Insert PlayerManager_v{VER}_disk2.st into Drive B:
  - Cold-boot! Disk 2 in Drive B: is auto-detected before every match with zero swaps.

How to run (Single-Drive A:):
  - Insert PlayerManager_v{VER}_disk1.st into Drive A: and cold-boot (auto-runs A:\\RUNME.TOS).
  - Before a Kick Off 2 match, the game prompts: INSERT DISK 2 (MATCH DISK).
  - After Full Time, the game prompts: INSERT DISK 1 (MANAGER DISK).
  - ~170 KB is left free on Disk 1 for saving career games (including 2-4P hotseat saves).

See PATCHED.TXT on Disk 1 for the full feature list.
""".replace("\n", "\r\n")

DISK2_FILES = {
    "KRD",
    "KO2ENG.BIN",
    "KO2HND.BIN",
    "KO2STE.BIN",
    "AMIGASND.BIN",
    "AMIGAP0.BIN",
    "AMIGAP1.BIN",
    "AMIGAP2.BIN",
    "AMIGAP3.BIN",
    "PMCODE.BIN",
}


def make_800k_disk(img: Path, label: str, serial3: bytes, env: dict) -> None:
    # Extended DS/DD Atari ST floppy: 80 tracks * 2 heads * 10 sectors * 512 bytes = 819,200 bytes
    # CRITICAL: Atari TOS 1.04 / 1.62 / 2.06 GEMDOS requires 2 sectors/cluster (1024-byte clusters, spc=2)!
    img.write_bytes(b"\x00" * (80 * 2 * 10 * 512))
    subprocess.run(
        ["mkfs.fat", "-M", "0xf9", "-F", "12", "-s", "2", "-S", "512", "-R", "1", "-f", "2", "-r", "112",
         "-n", label, str(img)],
        check=True,
        env=env,
    )
    # Atari-clean BPB geometry (10 spt, 2 heads, media $F9), DISTINCT 24-bit Atari TOS serial
    # at bytes 8..10 (CRITICAL: TOS uses bytes 8..10 to detect floppy disk swaps — mkfs.fat
    # writes identical "fat" there!), and non-executable checksum (!= $1234).
    bpb = bytearray(img.read_bytes())
    bpb[8:11] = serial3
    struct.pack_into("<HHH", bpb, 24, 10, 2, 0)
    bpb[21] = 0xF9
    if (sum(struct.unpack(">256H", bpb[:512])) & 0xFFFF) == 0x1234:
        bpb[511] ^= 1
    img.write_bytes(bpb)


def st_to_msa(st_bytes: bytes, tracks: int = 80, spt: int = 10, sides: int = 2) -> bytes:
    """Convert raw .st image to uncompressed .msa (explicit geometry header)."""
    track_bytes = spt * 512
    assert len(st_bytes) == tracks * sides * track_bytes
    out = bytearray(struct.pack(">HHHHH", 0x0E0F, spt, sides - 1, 0, tracks - 1))
    pos = 0
    for _ in range(tracks * sides):
        out.extend(struct.pack(">H", track_bytes))
        out.extend(st_bytes[pos : pos + track_bytes])
        pos += track_bytes
    return bytes(out)


WRITING_DISKS_TXT = f"""Writing Player Manager v{VER} Floppy Images to Real Disks / Gotek / Greaseweazle
============================================================================

Both images are Atari ST extended DS/DD 800 KB floppies:
  Geometry: 80 tracks, 2 sides, 10 sectors/track, 512 bytes/sector (819,200 B)
  Format:   FAT12, 2 sectors/cluster (Atari TOS 1.04 / 1.62 / 2.06 compatible)

Both .ST and uncompressed .MSA images are included with identical contents.
Use the .MSA files with Atari ST/PC disk writers (JayMSA, MSA Converter,
FloImg, Gotek/FlashFloppy, Greaseweazle) so explicit 80x2x10 geometry is
always preserved without guessing.

Greaseweazle example:
  gw write --format=atari.st.800 PlayerManager_v{VER}_disk1.st
  gw write --format=atari.st.800 PlayerManager_v{VER}_disk2.st
""".replace("\n", "\r\n")


def build_floppy() -> tuple[Path, Path, Path]:
    assert (BUILD / "RUNME.TOS").is_file(), "Run tools/package.sh first!"
    DIST.mkdir(parents=True, exist_ok=True)
    d1_path = DIST / f"PlayerManager_v{VER}_disk1_{DATE}.st"
    d2_path = DIST / f"PlayerManager_v{VER}_disk2_{DATE}.st"
    zip_path = DIST / f"PlayerManager_v{VER}_disks_{DATE}.zip"

    # Skip large text manuals so ~170 KB stays free on Disk 1 for career saves
    # (D15RH.FIC / D15RF.FIC are required by PP's HAGA loader at boot!)
    skip_root = {"MANUAL.TXT", "LOG.TXT"}

    env = dict(os.environ, MTOOLS_SKIP_CHECK="1", TZ="UTC")
    with tempfile.TemporaryDirectory(prefix="pmflop-") as td:
        td_p = Path(td)
        img1 = td_p / f"PlayerManager_v{VER}_disk1.st"
        img2 = td_p / f"PlayerManager_v{VER}_disk2.st"
        make_800k_disk(img1, f"PM{VER.replace('.', '')}DISK1", b"\x13\x01\xA1", env)
        make_800k_disk(img2, f"PM{VER.replace('.', '')}DISK2", b"\x13\x02\xB2", env)

        # --- Populate Disk 1 (Boot & Management Disk) ---
        for inf_name, inf_data in (("DESKTOP.INF", DESKTOP_INF), ("NEWDESK.INF", NEWDESK_INF)):
            p = td_p / inf_name
            p.write_bytes(inf_data)
            subprocess.run(["mcopy", "-i", str(img1), str(p), f"::/{inf_name}"], check=True, env=env)
        patched_txt = td_p / "PATCHED.TXT"
        patched_txt.write_text(
            (ROOT / "patches" / "README_HD.TXT").read_text().replace("\n", "\r\n"),
            encoding="latin-1",
        )
        subprocess.run(["mcopy", "-i", str(img1), str(patched_txt), "::/PATCHED.TXT"], check=True, env=env)
        # HAGA restores the head position saved after PLAYMA.PCH. TOS 2.06
        # cannot recover if D15RH.FIC leaves the physical head elsewhere.
        # Reserve all but its last cluster before PLAYMA, then fill that
        # hole and put the last cluster immediately after PLAYMA.
        runtime = BUILD / "FILES" / "D15RH.FIC"
        reserve = td_p / "RESERVE.TMP"
        reserve.write_bytes(bytes(((runtime.stat().st_size - 1) // 1024) * 1024))

        def disk1(cmd, *args):
            return subprocess.check_output([cmd, "-i", img1, *args], env=env, text=True)

        for p in sorted(BUILD.iterdir()):
            if not p.is_file() or p.name in skip_root:
                continue
            if p.name == "PLAYMA.PCH":
                disk1("mcopy", reserve, "::/RESERVE.TMP")
            disk1("mcopy", p, f"::/{p.name}")
            if p.name == "PLAYMA.PCH":
                disk1("mdel", "::/RESERVE.TMP")
                disk1("mcopy", runtime, "::/D15RH.FIC")
        disk1("mmd", "::/FILES")
        disk1("mmove", "::/D15RH.FIC", "::/FILES/")

        def last_track(path, size):
            # 14 reserved/FAT/root sectors, 2 sectors per cluster, 20 per track.
            cluster = int(re.findall(r"(\d+)>", disk1("mshowfat", path))[-1])
            return (14 + 2 * (cluster - 2) + ((size - 1) % 1024) // 512) // 20

        snapshot = last_track("::/PLAYMA.PCH", (BUILD / "PLAYMA.PCH").stat().st_size)
        assert last_track("::/FILES/D15RH.FIC", runtime.stat().st_size) == snapshot
        disk1("mcopy", "::/FILES/D15RH.FIC", td_p / "verify.bin")
        assert (td_p / "verify.bin").read_bytes() == runtime.read_bytes()
        subprocess.run(["mmd", "-i", str(img2), "::/FILES"], check=True, env=env)
        for p in sorted((BUILD / "FILES").iterdir()):
            if not p.is_file() or p == runtime:
                continue
            target = img2 if p.name in DISK2_FILES else img1
            subprocess.run(["mcopy", "-i", str(target), str(p), f"::/FILES/{p.name}"], check=True, env=env)

        print("=== DISK 1 (800 KB DS/DD - Manager & Boot) ===")
        print(subprocess.run(["mdir", "-i", str(img1), "::/", "::/FILES"], capture_output=True, text=True, check=True, env=env).stdout)
        print("=== DISK 2 (800 KB DS/DD - Match & STE Media) ===")
        print(subprocess.run(["mdir", "-i", str(img2), "::/", "::/FILES"], capture_output=True, text=True, check=True, env=env).stdout)

        shutil.copy2(img1, d1_path)
        shutil.copy2(img2, d2_path)
        msa1 = st_to_msa(img1.read_bytes(), tracks=80, spt=10, sides=2)
        msa2 = st_to_msa(img2.read_bytes(), tracks=80, spt=10, sides=2)
        with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zf:
            zf.writestr("README.TXT", FLOPPY_README)
            zf.writestr("WRITING_DISKS.TXT", WRITING_DISKS_TXT)
            zf.write(d1_path, f"PlayerManager_v{VER}_disk1.st")
            zf.writestr(f"PlayerManager_v{VER}_disk1.msa", msa1)
            zf.write(d2_path, f"PlayerManager_v{VER}_disk2.st")
            zf.writestr(f"PlayerManager_v{VER}_disk2.msa", msa2)
    print(f"Built {d1_path} ({d1_path.stat().st_size:,} B)")
    print(f"Built {d2_path} ({d2_path.stat().st_size:,} B)")
    print(f"Built {zip_path} ({zip_path.stat().st_size:,} B)")
    return d1_path, d2_path, zip_path


if __name__ == "__main__":
    build_floppy()
