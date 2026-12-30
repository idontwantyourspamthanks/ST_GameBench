#!/usr/bin/env python3
"""Build 4x720 KB (80x2x9) .st + .msa floppy sets for Operation Stealth STe Enhanced v1.1."""

import argparse
import struct
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BENCH = ROOT.parent.parent.parent.parent
sys.path.insert(0, str(ROOT / "tools"))
from cine_tools import build_vol_cnf, parse_bundle_raw
from locales import LOCALES

DISK_LAYOUT = [
    (1, ["SDSONS", "PROCS0", "SINTRO2"]),
    (2, ["SDSONS2", "SDSONS3", "SAMPLES", "SAMPLES2", "PROCS1", "PROCS2"]),
    (3, ["SD01A", "SD01B", "SD01C", "SD03"]),
    (4, ["SD02", "SD01D", "SAMPLES3", "LABYBASE", "EGOUBASE"]),
]

DISK1_EXTRA = ["OPSTEAL.PRG", "TEXTE.DAT", "ERRMESS.DAT", "POLDAT.DAT", "MIDI.OFF"]


def writing_disks_txt(lang: str, prefix: str) -> str:
    return f"""Operation Stealth (1 MB Atari STe Enhanced v1.1 [{lang.upper()}]) — Floppy Disk Writing Guide
===============================================================================

Images included (4-disk set, standard 720 KB Atari ST / DOS DS/DD geometry):
  - {prefix}_Disk1.st  + .msa  (80 tracks x 2 sides x 9 sectors/track = 737,280 bytes)
  - {prefix}_Disk2.st  + .msa  (80 tracks x 2 sides x 9 sectors/track = 737,280 bytes)
  - {prefix}_Disk3.st  + .msa  (80 tracks x 2 sides x 9 sectors/track = 737,280 bytes)
  - {prefix}_Disk4.st  + .msa  (80 tracks x 2 sides x 9 sectors/track = 737,280 bytes)

Media:
  Use standard Double Density (DD, 720 KB) 3.5" floppy disks (NOT 1.44 MB HD disks).
  All disks use standard 80-track 9-sector DS/DD geometry (safe for all 40-year-old ST drives).

Writing to real floppies:
  - Gotek / HxC / FlashFloppy: copy the .st or .msa files directly to USB/SD.
  - Greaseweazle (PC):
      gw write --format=atarist.720 {prefix}_Disk1.st
  - DOS Makedisk (PC):
      makedisk /w {prefix}_Disk1.st
  - FloImg (Windows):
      Open the .st or .msa image and write with 80 tracks, 2 sides, 9 sectors.
  - Atari ST (JayMSA / MSA Converter):
      Use the uncompressed .msa files to write directly to 720 KB DD disks.

Booting & Playing from Floppy:
  - Insert Disk 1 and boot to GEM Desktop (or double-click OPSTEAL.PRG on Disk 1).
  - Swap to Disk 2, 3, or 4 when prompted ("PLEASE INSERT DISK X").
  - Save Games: when booted from floppy (A:), follow the prompt to insert your
    formatted save disk in drive A: when saving/loading.
  - Roland MT-32 Auto-Boot: rename MIDI.OFF to MIDI.ON on Disk 1 (or switch live with F8!).

Hotkeys:
  F6 - Skip current Labyrinth (Palace / Sewer) in Story Mode
  F7 - Toggle Story Mode (ON by default) / Full Original Mode (OFF)
  F8 - Cycle Audio: STe DMA -> MT-32 MIDI -> YM2149 -> SFX Only -> Mute
       (Plain ST starts in YM2149 mode and cycles MT-32 / YM2149 / SFX Only / Mute)
"""


def set_tos_serial(disk: Path, serial3: bytes) -> bytes:
    assert len(serial3) == 3
    raw = bytearray(disk.read_bytes())
    raw[8:11] = serial3
    if (sum(struct.unpack(">256H", raw[:512])) & 0xFFFF) == 0x1234:
        raw[510] ^= 0x01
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


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--lang", choices=sorted(LOCALES.keys()), default="en")
    args = ap.parse_args()

    lang = args.lang
    loc = LOCALES[lang]
    sfx = loc["suffix"]  # "", "_FR", "_ES", "_IT"
    hd_src = ROOT / ("build/hd/OPSTEAL" if lang == "en" else f"build/hd_{lang}/OPSTEAL")
    prefix = f"OpStealth_STe_v1.1{sfx}"
    out_zip = ROOT / f"dist/OperationStealth_STe_v1.1{sfx}_Floppy.zip"
    out_zip.parent.mkdir(parents=True, exist_ok=True)
    serial_tag = {"en": "E", "fr": "F", "es": "S", "it": "I"}[lang]

    with tempfile.TemporaryDirectory(prefix=f"os_floppy_{lang}_") as tmp_s:
        tmp = Path(tmp_s)

        vol_list = []
        for disk_num, bundles in DISK_LAYOUT:
            for bname in bundles:
                raw = parse_bundle_raw((hd_src / bname).read_bytes())
                vol_list.append((bname, disk_num, [e[0] for e in raw]))
        vol_cnf_bytes = build_vol_cnf(vol_list)
        (tmp / "VOL.CNF").write_bytes(vol_cnf_bytes)

        pairs = []
        for disk_num, bundles in DISK_LAYOUT:
            st_path = tmp / f"{prefix}_Disk{disk_num}.st"
            msa_path = tmp / f"{prefix}_Disk{disk_num}.msa"
            vol_txt = "\r\n".join(bundles) + "\r\n"
            vol_file = tmp / f"VOL.{disk_num}"
            vol_file.write_bytes(vol_txt.encode("ascii"))

            subprocess.run(
                ["mformat", "-f", "720", "-C", "-v", f"OPSTL{serial_tag}{disk_num}", "-i", str(st_path), "::"],
                check=True,
                stdout=subprocess.DEVNULL,
            )
            files_to_copy = [str(vol_file)]
            if disk_num == 1:
                files_to_copy.append(str(tmp / "VOL.CNF"))
                for extra in DISK1_EXTRA:
                    files_to_copy.append(str(hd_src / extra))
            for bname in bundles:
                files_to_copy.append(str(hd_src / bname))

            subprocess.run(
                ["mcopy", "-i", str(st_path), *files_to_copy, "::/"],
                check=True,
            )

            st_bytes = set_tos_serial(st_path, f"O{serial_tag}{disk_num}".encode("ascii"))
            msa_bytes = st_to_msa(st_bytes)
            msa_path.write_bytes(msa_bytes)
            pairs.append((st_path, msa_path))
            print(f"[{lang}] Built Disk {disk_num}: {st_path.name} + {msa_path.name}")

        wd = tmp / "WRITING_DISKS.TXT"
        wd.write_text(writing_disks_txt(lang, prefix))

        with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
            zf.write(wd, "WRITING_DISKS.TXT")
            for st_p, msa_p in pairs:
                zf.write(st_p, st_p.name)
                zf.write(msa_p, msa_p.name)

    print(f"Wrote {out_zip}")
    subprocess.run(
        [sys.executable, str(BENCH / "tools/check_floppy.py"), str(out_zip)],
        check=True,
    )


if __name__ == "__main__":
    main()
