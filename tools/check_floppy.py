#!/usr/bin/env python3
"""Validate Atari ST floppy release zips, directories, or .st images for real-hardware compatibility.

Checks:
  1. Geometry & 80-track limit (never >80 tracks; rejects truncated/oversized images).
  2. Boot sector BPB vs file size (catches Makedisk 16-bit Divide Error, 82-track BPBs,
     and single-sided BPBs on double-sided disks unless explicitly allowlisted).
  3. Boot sector checksum (flags x86 mformat boot sectors that accidentally sum to $1234).
  4. Distinct 24-bit Atari ST TOS serials at $08..$0A across multi-disk sets (catches the
     mformat duplicate '049' serial bug that breaks TOS Mediach() disk-change detection).
  5. Paired .msa presence, valid MSA header (<=80 tracks), and byte-exact round-trip decode.
  6. WRITING_DISKS.TXT presence in floppy release zips.

Usage:
    python3 tools/check_floppy.py dist/PowermongerWW1_v1.0_patched_floppy_2026-11-29.zip
    python3 tools/check_floppy.py --allow-bpb-mismatch Populous_boot.st dist/Populous_v1.1_patched_floppy_2026-11-29.zip
    python3 tools/check_floppy.py --allow-raw disk_b.st dist/MoonshineRacers_floppy_v1.4.2.zip
"""
from __future__ import annotations

import argparse
import struct
import sys
import zipfile
from pathlib import Path

KNOWN_ST_GEOMS: dict[int, tuple[int, int, int]] = {
    368640: (80, 1, 9),
    409600: (80, 1, 10),
    737280: (80, 2, 9),
    819200: (80, 2, 10),
    901120: (80, 2, 11),
}


def msa_to_st(msa: bytes) -> tuple[tuple[int, int, int], bytes]:
    if len(msa) < 10:
        raise ValueError("MSA file shorter than 10-byte header")
    magic, spt, sides_m1, t0, t1 = struct.unpack(">HHHHH", msa[:10])
    if magic != 0x0E0F:
        raise ValueError(f"bad MSA magic 0x{magic:04x} (want 0x0e0f)")
    if t0 != 0 or t1 < t0:
        raise ValueError(f"unexpected MSA track range {t0}..{t1}")
    tracks = t1 - t0 + 1
    sides = sides_m1 + 1
    tl = spt * 512
    p = 10
    out = bytearray()
    for _ in range(tracks * sides):
        if p + 2 > len(msa):
            raise ValueError("truncated MSA track length")
        ln = struct.unpack(">H", msa[p:p + 2])[0]
        p += 2
        if p + ln > len(msa):
            raise ValueError("truncated MSA track payload")
        if ln == tl:
            out += msa[p:p + ln]
            p += ln
        else:
            end = p + ln
            tr = bytearray()
            while p < end:
                b = msa[p]
                p += 1
                if b == 0xE5:
                    if p + 3 > end:
                        raise ValueError("truncated MSA RLE run")
                    val = msa[p]
                    cnt = struct.unpack(">H", msa[p + 1:p + 3])[0]
                    tr += bytes([val]) * cnt
                    p += 3
                else:
                    tr.append(b)
            if len(tr) != tl:
                raise ValueError(f"MSA decoded track len {len(tr)} != {tl}")
            out += tr
    if p != len(msa):
        raise ValueError(f"MSA trailing garbage: {len(msa) - p} bytes")
    return (tracks, sides, spt), bytes(out)


def load_entries(target: Path) -> tuple[bool, dict[str, bytes]]:
    if target.is_file() and target.suffix.lower() == ".zip":
        with zipfile.ZipFile(target) as z:
            return True, {
                Path(m.filename).name: z.read(m)
                for m in z.infolist()
                if not m.is_dir()
            }
    if target.is_dir():
        return False, {p.name: p.read_bytes() for p in sorted(target.iterdir()) if p.is_file()}
    if target.is_file() and target.suffix.lower() == ".st":
        out = {target.name: target.read_bytes()}
        msa = target.with_suffix(".msa")
        if msa.is_file():
            out[msa.name] = msa.read_bytes()
        return False, out
    raise SystemExit(f"Unsupported input: {target}")


def check_target(
    target: Path,
    allow_raw: set[str],
    allow_bpb_mismatch: set[str],
    require_msa: bool,
    require_docs: bool,
) -> tuple[list[str], list[str]]:
    is_zip, files = load_entries(target)
    errors: list[str] = []
    warnings: list[str] = []

    st_names = sorted(n for n in files if n.lower().endswith(".st"))
    if not st_names:
        errors.append("no .st images found")
        return errors, warnings

    if require_docs and is_zip:
        if not any(n.upper() == "WRITING_DISKS.TXT" for n in files):
            errors.append("missing WRITING_DISKS.TXT in floppy release zip")

    tos_serials: dict[bytes, list[str]] = {}

    for name in st_names:
        st = files[name]
        size = len(st)
        stem = Path(name).stem
        is_raw = name in allow_raw or name.lower() in allow_raw
        is_bpb_exempt = is_raw or name in allow_bpb_mismatch or name.lower() in allow_bpb_mismatch

        if size % 512 != 0:
            errors.append(f"{name}: size {size} is not a multiple of 512 bytes")
            continue

        # 1. Paired .msa check
        msa_name = next((n for n in files if Path(n).stem.lower() == stem.lower() and n.lower().endswith(".msa")), None)
        msa_geom: tuple[int, int, int] | None = None
        if msa_name is None:
            if require_msa:
                errors.append(f"{name}: missing paired {stem}.msa")
            else:
                warnings.append(f"{name}: no paired {stem}.msa")
        else:
            try:
                msa_geom, decoded = msa_to_st(files[msa_name])
                if decoded != st:
                    errors.append(f"{msa_name}: decoded bytes differ from {name}")
                mt, ms, mspt = msa_geom
                if mt > 80:
                    errors.append(f"{msa_name}: MSA header declares {mt} tracks (>80 fails on older ST drives)")
            except ValueError as e:
                errors.append(f"{msa_name}: invalid MSA ({e})")

        geom = msa_geom or KNOWN_ST_GEOMS.get(size)
        if geom is None:
            errors.append(f"{name}: non-standard .st size {size:,} B (cannot infer 80-track geometry)")
        else:
            gt, gs, gspt = geom
            if gt > 80:
                errors.append(f"{name}: {gt} tracks (>80 fails on older ST drives)")
            if gs == 1 and gspt == 10:
                warnings.append(f"{name}: single-sided 10-spt (400 KB) format; consider standard 720 KB (80x2x9) if pure GEMDOS")

        # 2. Boot sector & BPB checks
        bs = st[:512]
        cksum = sum(struct.unpack(">256H", bs)) & 0xFFFF
        if bs[0] in (0xEB, 0xE9) and cksum == 0x1234:
            errors.append(f"{name}: x86 boot jump (0x{bs[0]:02x}) has executable Atari ST checksum $1234 (will crash TOS!)")

        if is_raw:
            continue

        bps = bs[11] | (bs[12] << 8)
        nsects = bs[19] | (bs[20] << 8)
        spt = bs[24] | (bs[25] << 8)
        nsides = bs[26] | (bs[27] << 8)

        if bps != 512:
            errors.append(f"{name}: BPB bytes/sector={bps} (want 512)")
        if spt == 0 or nsides == 0 or ((spt * nsides) & 0xFFFF) == 0:
            errors.append(f"{name}: BPB spt={spt}, nsides={nsides} causes 16-bit Divide Error in Makedisk/writers")
        else:
            bpb_tracks = nsects / (spt * nsides)
            if bpb_tracks > 80:
                errors.append(f"{name}: BPB declares {bpb_tracks:g} tracks (>80 fails on older ST drives)")
            if not is_bpb_exempt and nsects * bps != size:
                errors.append(
                    f"{name}: BPB declares {nsects} sectors ({nsects * bps:,} B, {spt} spt x {nsides} sides) "
                    f"but .st file is {size:,} B (pass --allow-bpb-mismatch {name} if intentional)"
                )

        # 3. Atari ST TOS 24-bit disk serial ($08..$0A)
        serial = bs[8:11]
        if serial == b"\x00\x00\x00":
            warnings.append(f"{name}: Atari ST TOS serial ($08..$0A) is 000000")
        else:
            tos_serials.setdefault(serial, []).append(name)

    for serial, names in tos_serials.items():
        if len(names) > 1:
            errors.append(
                f"duplicate Atari ST TOS 24-bit serial ($08..$0A) {serial.hex()} ({serial!r}) on {', '.join(names)} "
                "(breaks TOS Mediach() disk-change detection on real hardware; mformat -N only sets the DOS serial at $27..$2A!)"
            )

    return errors, warnings


def main() -> int:
    ap = argparse.ArgumentParser(description="Validate Atari ST floppy releases for real-hardware compatibility.")
    ap.add_argument("targets", nargs="+", type=Path, help="floppy .zip, directory, or .st file(s)")
    ap.add_argument("--allow-raw", action="append", default=[], help="disk filename with no BPB by design (e.g. disk_b.st)")
    ap.add_argument("--allow-bpb-mismatch", action="append", default=[], help="disk filename with intentional BPB/size mismatch (e.g. Populous_boot.st)")
    ap.add_argument("--no-msa", action="store_true", help="do not require paired .msa files")
    ap.add_argument("--no-docs", action="store_true", help="do not require WRITING_DISKS.TXT in zips")
    a = ap.parse_args()

    allow_raw = {s.lower() for s in a.allow_raw}
    allow_bpb = {s.lower() for s in a.allow_bpb_mismatch}
    failed = 0

    for t in a.targets:
        errs, warns = check_target(t, allow_raw, allow_bpb, require_msa=not a.no_msa, require_docs=not a.no_docs)
        status = "PASS" if not errs else "FAIL"
        print(f"[{status}] {t}")
        for w in warns:
            print(f"  WARN: {w}")
        for e in errs:
            print(f"  FAIL: {e}")
        if errs:
            failed += 1

    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
