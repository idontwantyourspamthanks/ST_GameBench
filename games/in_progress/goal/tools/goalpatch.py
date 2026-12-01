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

    # Assemble GOALSTE.BIN & AMIGASND.SND
    ste_bin = assemble_bin(PATCHES / "goal_ste.s", BUILD / "GOALSTE.BIN")
    print(f"Assembled GOALSTE.BIN: {len(ste_bin):,} bytes")
    build_amiga_snd(BUILD / "AMIGASND.SND")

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

    assert (BUILD / "PROG").is_file(), "PROG missing after extraction"
    print(f"Extracted {count} root files into {BUILD}; patched GOAL.PRG ({len(ldr)} B cave stub)")


if __name__ == "__main__":
    build_goal()
