#!/usr/bin/env python3
"""
Package Overlander STE Enhanced into:
  - dist/Overlander_hd_<version>.zip      (Hard-drive folder: OVERLAND/OVERLAND.PRG + data)
  - dist/Overlander_floppy_<version>.zip  (720 KB .st + uncompressed .msa + WRITING_DISKS.TXT, check_floppy.py verified)
  - dist/Overlander_vhd_<version>.zip     (Standalone auto-booting 8 MB .vhd via tools/make_game_vhds.py)
"""
import argparse
import os
import struct
import subprocess
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REPO_ROOT = ROOT.parent.parent.parent
OVERLAY = ROOT / "work" / "disk_overlay"
DIST = ROOT / "dist"


def make_readme(version: str) -> str:
    return f"""Overlander — Atari STE Enhanced ({version})
=========================================

Original game: Darren Pegg, Gary Tonge, Peter Tattersal, Jas. C. Brooke / Elite Systems (1988)
Amiga audio: Mark Cooksey
Enhanced by: dad_prg
Target: 1 MB+ Atari STE (also runs cleanly on ST, Mega ST, Mega STE, TT, Falcon)

What's new in {version}:
- v1.0.1 compatibility fixes:
  * Bus-error-guarded $ff9202 JagPad probe (fixes Mega ST / Mega STE crash)
  * Falcon-only $ff8930 crossbar init & IRQ-masked $8.w traps (fixes STE Bus Error)
  * Preserved A0 in vpaula_trig_on Ch 0 sample tiling & cleared full vch_table
  * Removed 50 Hz PAL-only busy-wait at +0xae64 (fixes 60 Hz NTSC TOS 1.62 US hang)
- Unpacked & decrypted from original STX disk (instant floppy & hard-drive loading).
- Relocated all 231 hardcoded low-RAM ($0800-$8440) BSS references and triple
  screen buffers into clean GEMDOS BSS — fixes the TOS 1.62+ Address Error crash
  on STE, Mega STE, TT, and Falcon.
- Removed 24-bit exception-vector hack and replaced all 4 self-modifying code
  sites for full 68030 I-cache safety on TT and Falcon; added automatic ST Low
  video mode switch on TT.
- STE Blitter acceleration for sky clear (1-line HOG chunks, zero Timer B
  jitter), parallax mountain horizon strip, road spans, and aligned/scaled masked
  sprites (automatic CPU fallback on plain ST and TT).
- Fixed 25.0 Hz VBL frame pacing on fast machines (Mega STE 16 MHz, TT 32 MHz,
  Falcon 16 MHz) instead of running 1.8x-2.6x too fast.
- Full Amiga 4-channel stereo audio on STE/Falcon DMA (12,517 Hz, atomic
  cursor-tracked 2,000-byte circular ring buffer — glitch-free at 50/60/71 Hz):
  * Authentic Mark Cooksey Amiga music (5 tunes + 7 PCM instruments)
  * Authentic Amiga sampled SFX (engine RPM, gun, explosion, missile, menu)
  * Automatic fallback to original Jas. C. Brooke YM2149 sound on plain ST/TT.
- True 12-bit STE 4,096-color Timer B sunset sky gradients (9-bit fallback on ST/TT).
- Plug-and-play STE/Falcon Jaguar PowerPad support + keyboard shortcuts.

How to run:
- Hard drive: copy the OVERLAND folder anywhere on your hard drive and run OVERLAND.PRG.
- Standalone VHD: attach Overlander_{version}.vhd as ACSI/IDE drive 0 (auto-boots).
- Floppy: boot from Overlander_{version}.st or Overlander_{version}.msa
  (auto-starts from \\AUTO\\OVERLAND.PRG). See WRITING_DISKS.TXT for disk-writing notes.
"""


def make_writing_disks(version: str) -> str:
    return f"""Overlander ({version}) — Writing Real Atari ST Floppy Disks
======================================================

Included disk images (identical contents, single disk):
- Overlander_{version}.st   (raw sector image, 737,280 bytes)
- Overlander_{version}.msa  (uncompressed Magic Shadow Archiver image)

Geometry:
- 80 tracks, 2 sides, 9 sectors/track, 512 bytes/sector (standard 720 KB DD)
- Valid Atari/DOS BPB; standard GEMDOS / AUTO-folder boot (no custom boot sector)
- Media required: 3.5" DD (720 KB) floppy disk (do NOT use 1.44 MB HD disks
  without taping the HD hole; DD media strongly recommended)

Recommended writers:
- PC / Greaseweazle:
    gw write --format=atarist.720 Overlander_{version}.st
- PC / DOS Makedisk:
    makedisk /w Overlander_{version}.st
- PC / FloImg (Windows):
    Select Overlander_{version}.st or .msa (720 KB standard Atari ST format)
- Gotek / HxC / FlashFloppy:
    Copy Overlander_{version}.st or .msa directly to USB/SD
- Real Atari ST (JayMSA / MSA Converter):
    Write Overlander_{version}.msa to a formatted 720 KB DD disk in Drive A:
"""


def set_tos_serial(st_path: Path, serial3: bytes) -> bytes:
    assert len(serial3) == 3
    raw = bytearray(st_path.read_bytes())
    raw[8:11] = serial3
    if (sum(struct.unpack(">256H", raw[:512])) & 0xFFFF) == 0x1234:
        raw[510] ^= 0x01
    st_bytes = bytes(raw)
    st_path.write_bytes(st_bytes)
    return st_bytes


def st_to_msa(st: bytes, tracks: int = 80, sides: int = 2, spt: int = 9) -> bytes:
    track_len = spt * 512
    assert len(st) == tracks * sides * track_len
    out = bytearray(struct.pack(">HHHHH", 0x0E0F, spt, sides - 1, 0, tracks - 1))
    for o in range(0, len(st), track_len):
        out += struct.pack(">H", track_len) + st[o:o + track_len]
    # Round-trip verify uncompressed MSA
    magic, r_spt, r_sides_m1, r_start, r_end = struct.unpack(">HHHHH", out[:10])
    assert (magic, r_spt, r_sides_m1, r_start, r_end) == (0x0E0F, spt, sides - 1, 0, tracks - 1)
    reconstructed = bytearray()
    pos = 10
    for _ in range((r_end - r_start + 1) * (r_sides_m1 + 1)):
        tlen = struct.unpack(">H", out[pos:pos + 2])[0]
        pos += 2
        reconstructed += out[pos:pos + tlen]
        pos += tlen
    assert pos == len(out) and bytes(reconstructed) == st, "MSA round-trip mismatch"
    return bytes(out)


def package(version: str = "v1.0.1"):
    subprocess.run(["python3", str(ROOT / "tools" / "build_overlander.py")], check=True)
    DIST.mkdir(parents=True, exist_ok=True)

    overlay_files = [
        OVERLAY / "OVERLAND.PRG",
        OVERLAY / "G.TOS",
        OVERLAY / "LOADSCR.IMG",
        OVERLAY / "AM_MUS.BIN",
        OVERLAY / "AM_SFX.BIN",
    ]
    for p in overlay_files:
        assert p.exists(), f"Missing built file: {p}"

    readme_txt = make_readme(version)
    writing_txt = make_writing_disks(version)

    # 1. Hard-drive zip
    hd_zip = DIST / f"Overlander_hd_{version}.zip"
    with zipfile.ZipFile(hd_zip, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("OVERLAND/README.TXT", readme_txt)
        for p in overlay_files:
            zf.write(p, f"OVERLAND/{p.name}")
    print(f"Created {hd_zip} ({hd_zip.stat().st_size:,} B)")

    # 2. Auto-booting 720 KB Atari ST floppy image (.st + .msa + WRITING_DISKS.TXT)
    with tempfile.TemporaryDirectory(prefix="overland_flp_") as td:
        st_img = Path(td) / f"Overlander_{version}.st"
        msa_img = Path(td) / f"Overlander_{version}.msa"
        st_img.write_bytes(b"\x00" * (80 * 2 * 9 * 512))
        env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
        subprocess.run(
            ["mformat", "-i", str(st_img), "-f", "720", "-v", "OVERLAND", "-N", "20261211", "::"],
            check=True,
            env=env,
        )
        subprocess.run(["mmd", "-i", str(st_img), "::/AUTO"], check=True, env=env)
        subprocess.run(
            ["mcopy", "-i", str(st_img), str(OVERLAY / "OVERLAND.PRG"), "::/AUTO/OVERLAND.PRG"],
            check=True,
            env=env,
        )
        for p in overlay_files[1:]:
            subprocess.run(["mcopy", "-i", str(st_img), str(p), f"::/{p.name}"], check=True, env=env)

        st_bytes = set_tos_serial(st_img, b"OV2")
        msa_img.write_bytes(st_to_msa(st_bytes))

        flp_zip = DIST / f"Overlander_floppy_{version}.zip"
        with zipfile.ZipFile(flp_zip, "w", zipfile.ZIP_DEFLATED) as zf:
            zf.writestr("README.TXT", readme_txt)
            zf.writestr("WRITING_DISKS.TXT", writing_txt)
            zf.write(st_img, st_img.name)
            zf.write(msa_img, msa_img.name)
        print(f"Created {flp_zip} ({flp_zip.stat().st_size:,} B)")

    # 3. Floppy validation gate
    subprocess.run(
        ["python3", str(REPO_ROOT / "tools" / "check_floppy.py"), str(flp_zip)],
        check=True,
    )

    # 4. Standalone auto-booting .vhd
    subprocess.run(
        ["python3", str(REPO_ROOT / "tools" / "make_game_vhds.py"), "overlander"],
        check=True,
    )


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", default="v1.0.1")
    args = ap.parse_args()
    package(args.version)
