#!/usr/bin/env python3
"""Stage 2 builder for Goal! (Atari ST -> clean GEMDOS build/game/ + STE DMA Audio).

    python3 tools/goalpatch.py

1. Extracts all root game files from original/Goal! (1993)(Virgin)(M6)[cr Vectronix].st
   into build/game/, omitting the Vectronix cracktro (AUTO/VEX_GOAL.PRG) and START.PRG.
2. Patches B.DAT (a:\\prog -> prog) + injects the 184-byte STE 2 MB+ loader stub
   into the unused depacker cave ($01de..$029b) -> GOAL.PRG.
3. Extracts the 16 Amiga .abs 8-bit signed PCM samples from Disk 1 ADF, resamples to
   12,517 Hz mono, maps all 17 ST SFX IDs, and writes build/game/AMIGASND.SND.
4. Assembles patches/goal_ste.s -> build/game/GOALSTE.BIN.
"""
from __future__ import annotations

import os
import shutil
import struct
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ORIG_ST = ROOT / "original" / "Goal! (1993)(Virgin)(M6)[cr Vectronix].st"
AMIGA_ADF = ROOT / "alt" / "amiga" / "Goal! (1993)(Virgin)(IT)(Disk 1 of 2)[cr Dynamix][tr en Dynamix].adf"
AMIGA_ADF2 = ROOT / "alt" / "amiga" / "Goal! (1993)(Virgin)(M5)(Disk 2 of 2).adf"
PATCHES = ROOT / "patches"
BUILD = ROOT / "build" / "game"


def extract_amiga_abs(adf_bytes: bytes) -> dict[str, bytes]:
    """Read the 16-byte Amiga Disk 1 file table (0x0400..0x0a50) and extract .abs PCM."""
    samples: dict[str, bytes] = {}
    for off in range(0x0400, 0x0A60, 16):
        ent = adf_bytes[off : off + 16]
        name = ent[:12].split(b"\x00")[0].decode("latin-1", errors="replace")
        if name.endswith(".abs"):
            w1, w2 = struct.unpack(">HH", ent[12:16])
            f_off = (w1 >> 4) * 512
            samples[name] = adf_bytes[f_off : f_off + w2]
    return samples


def resample_signed8(raw: bytes, src_hz: int, dst_hz: int = 12517) -> bytes:
    """Linear-interpolation resample of 8-bit signed PCM to even-length dst_hz."""
    if not raw:
        return b""
    n_in = len(raw)
    n_out = max(2, int(round(n_in * dst_hz / src_hz)))
    if n_out & 1:
        n_out += 1
    signed = [b - 256 if b >= 128 else b for b in raw]
    out = bytearray(n_out)
    scale = (n_in - 1) / max(1, n_out - 1)
    for i in range(n_out):
        pos = i * scale
        idx = int(pos)
        frac = pos - idx
        s0 = signed[idx]
        s1 = signed[min(idx + 1, n_in - 1)]
        val = int(round(s0 + (s1 - s0) * frac))
        if val < -128:
            val = -128
        elif val > 127:
            val = 127
        out[i] = val & 0xFF
    return bytes(out)


def build_amiga_snd(out_path: Path) -> None:
    """Build AMIGASND.SND (17 entries: offset.l, length.l relative to $1c4000)."""
    assert AMIGA_ADF.is_file(), f"Missing Amiga ADF: {AMIGA_ADF}"
    abs_map = extract_amiga_abs(AMIGA_ADF.read_bytes())
    assert len(abs_map) == 16, f"Expected 16 .abs samples, got {len(abs_map)}"

    # Split cheersv2.abs into attack / sustain / decay for script 0 ([5, 13, 13, 13, 13, 6])
    cheers = abs_map["cheersv2.abs"]
    c1 = len(cheers) // 5
    c2 = (len(cheers) * 2) // 5
    cheers_atk = cheers[:c1]
    cheers_sus = cheers[c1:c2]
    cheers_dec = cheers[c2:]

    # Map ST GOAL.SFX sample IDs 1..17 -> (raw_pcm, approx_amiga_hz)
    # Resampling from ~8363 Hz -> 12517 Hz preserves natural Amiga pitch & punch
    src_specs: list[tuple[bytes, int]] = [
        (abs_map["kick1.abs"], 11000),      # 1: crisp kick / pass
        (abs_map["bongo1.abs"], 11000),     # 2: soft kick / touch
        (abs_map["bounce1.abs"], 11000),    # 3: ball bounce
        (abs_map["bongo3.abs"], 11000),     # 4: header / heavy touch
        (cheers_atk, 8363),                 # 5: goal cheer attack
        (cheers_dec, 8363),                 # 6: goal cheer decay
        (abs_map["whistle4.abs"], 8363),    # 7: short referee whistle
        (abs_map["whistles.abs"], 8363),    # 8: long referee whistle
        (abs_map["hitpost1.abs"], 9500),    # 9: post hit 1
        (abs_map["hitpost3.abs"], 9500),    # 10: post hit 2
        (abs_map["bongo1.abs"], 9500),      # 11: thud 1
        (abs_map["bongo3.abs"], 9500),      # 12: thud 2
        (cheers_sus, 8363),                 # 13: goal cheer sustain
        (abs_map["chant10.abs"], 8363),     # 14: crowd chant
        (abs_map["ouch.abs"], 9500),        # 15: tackle / ouch
        (abs_map["bounce1.abs"], 12517),    # 16: quick menu/ball bounce
        (abs_map["nearclap.abs"], 8363),    # 17: crowd applause / clap
    ]

    pcm_chunks = [resample_signed8(pcm, hz, 12517) for pcm, hz in src_specs]
    hdr_size = len(pcm_chunks) * 8
    header = bytearray()
    cur_off = hdr_size
    for chunk in pcm_chunks:
        header += struct.pack(">II", cur_off, len(chunk))
        cur_off += len(chunk)

    blob = bytes(header) + b"".join(pcm_chunks)
    assert len(blob) <= 0x3C000, f"AMIGASND.SND too large ({len(blob)} B > 240 KB)"
    out_path.write_bytes(blob)
    print(f"Built {out_path.name}: {len(blob):,} bytes ({len(pcm_chunks)} samples @ 12517 Hz STE DMA)")


def _decode_byterun1(data: bytes, expected: int) -> bytes:
    out = bytearray()
    i = 0
    n = len(data)
    while len(out) < expected and i < n:
        b = data[i]
        i += 1
        if b < 128:
            out.extend(data[i : i + b + 1])
            i += b + 1
        elif b > 128:
            out.extend(bytes([data[i]]) * (257 - b))
            i += 1
    return bytes(out)


def _ste_nib(v4: int) -> int:
    return ((v4 >> 1) & 7) | ((v4 & 1) << 3)


def _decode_pit(raw_pit: bytes) -> tuple[int, int, bytes, bytes, list[int]]:
    """Return (mw, mh, map_bytes_be16, tiles_interleaved_3bpp_96B, ste_pal8)."""
    mw, mh = struct.unpack(">HH", raw_pit[0x1A:0x1E])
    map_bytes = raw_pit[0x1E : 0x1E + mw * mh * 2]
    tmap = struct.unpack(f">{mw * mh}H", map_bytes)
    n_used = max(tmap) + 1
    pos = 0x1E + mw * mh * 2
    tiles_raw = bytearray()
    ste_pal: list[int] | None = None
    while pos + 8 <= len(raw_pit) and raw_pit[pos : pos + 4] == b"FORM":
        fsz = struct.unpack(">I", raw_pit[pos + 4 : pos + 8])[0]
        sub = raw_pit[pos : pos + 8 + fsz]
        bm = sub.find(b"BMHD")
        w, h, npl, comp = struct.unpack(">HHxxxxBxB", sub[bm + 8 : bm + 19])
        assert npl == 3 and (w % 16) == 0 and (h % 16) == 0
        if ste_pal is None:
            cm = sub.find(b"CMAP")
            csz = struct.unpack(">I", sub[cm + 4 : cm + 8])[0]
            raw_cm = sub[cm + 8 : cm + 8 + csz]
            ste_pal = [
                (_ste_nib(raw_cm[i] >> 4) << 8)
                | (_ste_nib(raw_cm[i + 1] >> 4) << 4)
                | _ste_nib(raw_cm[i + 2] >> 4)
                for i in range(0, min(24, csz), 3)
            ]
        bd = sub.find(b"BODY")
        bsz = struct.unpack(">I", sub[bd + 4 : bd + 8])[0]
        body = sub[bd + 8 : bd + 8 + bsz]
        stride = w // 8
        raw = _decode_byterun1(body, h * stride * 3) if comp == 1 else body
        for ty in range(h // 16):
            for tx in range(w // 16):
                for y in range(16):
                    base = (ty * 16 + y) * stride * 3
                    p0 = raw[base + tx * 2 : base + tx * 2 + 2]
                    p1 = raw[base + stride + tx * 2 : base + stride + tx * 2 + 2]
                    p2 = raw[base + 2 * stride + tx * 2 : base + 2 * stride + tx * 2 + 2]
                    tiles_raw.extend(p0 + p1 + p2)
        pos += 8 + fsz + (fsz & 1)
    assert ste_pal is not None and len(ste_pal) == 8
    tiles_trimmed = bytes(tiles_raw[: n_used * 96])
    return mw, mh, map_bytes, tiles_trimmed, ste_pal


def build_amiga_pitches(out_dir: Path) -> None:
    """Build AMIGAP0.BIN..AMIGAP7.BIN (Zoom 1 + Zoom 2 Amiga pitches) from Disk 2 ADF."""
    assert AMIGA_ADF2.is_file(), f"Missing Amiga Disk 2 ADF: {AMIGA_ADF2}"
    adf = AMIGA_ADF2.read_bytes()
    pits: dict[str, bytes] = {}
    for off in range(0x0400, 0x0600, 16):
        ent = adf[off : off + 16]
        name = ent[:12].split(b"\x00")[0].decode("latin-1", errors="replace")
        if name.endswith(".pit"):
            w1, w2 = struct.unpack(">HH", ent[12:16])
            f_off = (w1 >> 4) * 512
            pits[name] = adf[f_off : f_off + w2]

    specs = [
        ("vnorm1.pit", "vnorm2.pit", 224, 112, 115, 60),
        ("vwet1.pit", "vwet2.pit", 224, 112, 115, 60),
        ("vmuddy1.pit", "vmuddy2.pit", 224, 112, 115, 60),
        ("vwembl1.pit", "vwembl2.pit", 224, 112, 115, 60),
        ("hnorm1.pit", "hnorm2.pit", 112, 224, 60, 115),
        ("hwet1.pit", "hwet2.pit", 112, 224, 60, 115),
        ("hmuddy1.pit", "hmuddy2.pit", 112, 224, 60, 115),
        ("hwembl1.pit", "hwembl2.pit", 112, 224, 60, 115),
    ]
    for idx, (n1, n2, ox1, oy1, ox2, oy2) in enumerate(specs):
        mw1, mh1, map1, tiles1, pal1 = _decode_pit(pits[n1])
        mw2, mh2, map2, tiles2, _ = _decode_pit(pits[n2])
        pad1 = b"\x00" * ((-len(map1)) & 3)
        pad2 = b"\x00" * ((-len(map2)) & 3)
        z1_map_off = 0x30
        z1_tiles_off = z1_map_off + len(map1) + len(pad1)
        z2_map_off = z1_tiles_off + len(tiles1)
        z2_tiles_off = z2_map_off + len(map2) + len(pad2)
        hdr = (
            struct.pack(">8H", *pal1)
            + struct.pack(">8H", mw1, mh1, ox1, oy1, mw2, mh2, ox2, oy2)
            + struct.pack(">4I", z1_tiles_off, z2_map_off, z2_tiles_off, 0)
        )
        blob = hdr + map1 + pad1 + tiles1 + map2 + pad2 + tiles2
        assert len(blob) <= 0x18000, f"AMIGAP{idx}.BIN too large ({len(blob)} B > 96 KB)"
        (out_dir / f"AMIGAP{idx}.BIN").write_bytes(blob)
    print(f"Built AMIGAP0..7.BIN (8 Zoom1+Zoom2 Amiga pitches, max <= 96 KB)")


def assemble_bin(src: Path, dst: Path) -> bytes:
    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-m68000", "-quiet", "-o", str(dst), str(src)],
        check=True,
    )
    return dst.read_bytes()


def build_goal() -> None:
    assert ORIG_ST.is_file(), f"Missing original ST image: {ORIG_ST}"
    if BUILD.exists():
        shutil.rmtree(BUILD)
    BUILD.mkdir(parents=True, exist_ok=True)

    env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
    out = subprocess.run(
        ["mdir", "-b", "-i", str(ORIG_ST), "::/"],
        capture_output=True,
        text=True,
        check=True,
        env=env,
    ).stdout

    count = 0
    for line in out.splitlines():
        line = line.strip()
        if not line or line.endswith("/") or line.startswith("::/AUTO"):
            continue
        name = line.split("/")[-1]
        if name == "START.PRG":
            continue
        subprocess.run(
            ["mcopy", "-o", "-i", str(ORIG_ST), line, str(BUILD / name)],
            check=True,
            env=env,
        )
        count += 1

    # Assemble GOALSTE.BIN, AMIGASND.SND & AMIGAP0..7.BIN
    ste_bin = assemble_bin(PATCHES / "goal_ste.s", BUILD / "GOALSTE.BIN")
    print(f"Assembled GOALSTE.BIN: {len(ste_bin):,} bytes")
    build_amiga_snd(BUILD / "AMIGASND.SND")
    build_amiga_pitches(BUILD)

    # Assemble loader stub into temp bin and patch B.DAT -> GOAL.PRG
    with tempfile.TemporaryDirectory() as td:
        ldr = assemble_bin(PATCHES / "goal_loader.s", Path(td) / "ldr.bin")
    assert len(ldr) <= 190, f"goal_loader.s ({len(ldr)} B) exceeds 190-byte cave"

    bdat = BUILD / "B.DAT"
    assert bdat.is_file(), "B.DAT missing after extraction"
    raw = bytearray(bdat.read_bytes())
    assert raw[0x422:0x42A] == b"a:\\prog\x00", f"Unexpected B.DAT@0x422: {raw[0x422:0x42A]!r}"
    raw[0x422:0x42A] = b"prog\x00\x00\x00\x00"

    # Text starts at file offset 28 ($1c); $01a2 -> file $1be, $01de -> file $1fa
    assert raw[0x1C + 0x01A2 : 0x1C + 0x01A4] == b"\x4e\xd3", "Expected jmp (a3) at $01a2"
    raw[0x1C + 0x01A2 : 0x1C + 0x01A4] = b"\x60\x3a"  # bra.s $01de
    raw[0x1C + 0x01DE : 0x1C + 0x01DE + len(ldr)] = ldr

    (BUILD / "GOAL.PRG").write_bytes(raw)
    bdat.unlink()

    prog_path = BUILD / "PROG"
    assert prog_path.is_file(), "PROG missing after extraction"
    prog = bytearray(prog_path.read_bytes())
    orig_stub = bytes.fromhex("48e7003470007201760045ed97ae4ef900000600")
    assert prog[0x5A92:0x5AA6] == orig_stub, f"Unexpected PROG[0x5a92:0x5aa6]: {prog[0x5A92:0x5AA6].hex()}"
    # Inline START.PRG's $600 crack stub (moveq #1,d1; moveq #0,d3; move.l #$07c85685,d0; bra.s +8; nop*4)
    prog[0x5A92:0x5AA6] = bytes.fromhex("72017600203c07c8568560084e714e714e714e71")
    prog_path.write_bytes(prog)
    print(f"Extracted {count} root files into {BUILD}; patched GOAL.PRG ({len(ldr)} B cave stub) & PROG ($0c9a76)")


if __name__ == "__main__":
    build_goal()
