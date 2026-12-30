#!/usr/bin/env python3
"""Extract all 21 authentic Amiga DM v3.6 8-bit signed PCM SFX -> DMSFX.BIN.

Source:
  alt/amiga/Dungeon Master v3.60 (1992)(Psygnosis)(M3)[h Ministry][a].adf -> Graphics.DAT
  (Verified 1:1 against DM v1.2 -$6ec(a4) sound table & DM_ADMA/FILES/SAM lengths.)

Output format (FILES/DMSFX.BIN):
  - Header (180 B): 'DMS1' (4 B) + 22 entries x (u32 offset, u32 length)
    indexed directly by DM v1.2 sound_id (0..21).
    (Note: id=5 and id=20 both share gfx=537 = Amiga item 675.)
  - Body: 21 contiguous even-aligned raw signed 8-bit PCM samples (centered at 0,
    played at STE DMA 6,258 Hz stereo).
"""
from __future__ import annotations

import struct
import sys
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
AMIGA_ADF = (
    GAME_DIR
    / "alt"
    / "amiga"
    / "Dungeon Master v3.60 (1992)(Psygnosis)(M3)[h Ministry][a].adf"
)

# Exact DM v1.2 sound table (-$6ec(a4)) gfx IDs for sound_id 0..21
DM_SOUND_GFX_IDS = [
    533, 534, 535, 550, 536, 537, 539, 551, 540, 541, 542,
    543, 544, 545, 552, 553, 546, 547, 549, 554, 537, 555,
]

# Verified 1:1 ST gfx_id -> Amiga DM v3.6 Graphics.DAT item index
ST_GFX_TO_AMIGA_ITEM = {
    533: 671, 534: 672, 535: 673, 536: 674, 537: 675,
    539: 677, 540: 678, 541: 679, 542: 680, 543: 681,
    544: 682, 545: 683, 546: 684, 547: 685, 549: 687,
    550: 688, 551: 689, 552: 690, 553: 691, 554: 692,
    555: 693,
}


def read_adf_file(adf_path: Path, target_name: str) -> bytes:
    """Read a file from an Amiga OFS/FFS ADF image by case-insensitive path."""
    data = adf_path.read_bytes()
    is_ffs = (data[3] & 1) != 0

    def walk(blk: int, prefix: str = "") -> int | None:
        b = data[blk * 512 : (blk + 1) * 512]
        for i in range(72):
            p, = struct.unpack_from(">I", b, 24 + i * 4)
            while p and p < 1760:
                eb = data[p * 512 : (p + 1) * 512]
                est, = struct.unpack_from(">i", eb, 508)
                nl = eb[432]
                nm = eb[433 : 433 + min(nl, 30)].decode("latin1", "replace")
                nxt, = struct.unpack_from(">I", eb, 496)
                if est == 2:
                    r = walk(p, prefix + nm + "/")
                    if r is not None:
                        return r
                elif est == -3 and (prefix + nm).lower() == target_name.lower():
                    return p
                p = nxt
        return None

    hdr = walk(880)
    if hdr is None:
        raise FileNotFoundError(f"{target_name} not found in {adf_path}")
    eb = data[hdr * 512 : (hdr + 1) * 512]
    sz, = struct.unpack_from(">I", eb, 324)
    out = bytearray()
    cur = hdr
    while cur and len(out) < sz:
        cb = data[cur * 512 : (cur + 1) * 512]
        for idx in range(72):
            blk, = struct.unpack_from(">I", cb, 308 - idx * 4)
            if blk == 0:
                continue
            db = data[blk * 512 : (blk + 1) * 512]
            if is_ffs:
                out.extend(db)
            else:
                dlen, = struct.unpack_from(">I", db, 12)
                out.extend(db[24 : 24 + dlen])
            if len(out) >= sz:
                break
        cur, = struct.unpack_from(">I", cb, 504)
    return bytes(out[:sz])


def build_dmsfx_bytes(adf_path: Path = AMIGA_ADF) -> bytes:
    """Build DMSFX.BIN bytes from the Amiga DM v3.6 ADF."""
    gdat = read_adf_file(adf_path, "Graphics.DAT")
    magic, n_items = struct.unpack_from(">HH", gdat, 0)
    if magic != 0x8001:
        raise ValueError(f"Unexpected Amiga Graphics.DAT magic: {magic:#06x}")
    comp = struct.unpack_from(f">{n_items}H", gdat, 4)
    data_start = 4 + n_items * 8
    offsets = [data_start]
    for c in comp:
        offsets.append(offsets[-1] + c)

    hdr_len = 4 + 22 * 8  # 180 bytes
    body = bytearray()
    gfx_span: dict[int, tuple[int, int]] = {}

    for gfx_id, am_item in sorted(ST_GFX_TO_AMIGA_ITEM.items()):
        p0 = offsets[am_item]
        raw_len = comp[am_item]
        pcm_len, = struct.unpack_from(">H", gdat, p0)
        if raw_len - pcm_len != 2:
            raise ValueError(
                f"Amiga item {am_item} (gfx {gfx_id}): unexpected hdr "
                f"raw_len={raw_len}, pcm_len={pcm_len}"
            )
        raw_pcm = gdat[p0 + 2 : p0 + 2 + pcm_len]
        # Convert signed 8-bit PCM and remove Amiga ~+10 DC bias to avoid STE DMA pops
        vals = [b - 256 if b >= 128 else b for b in raw_pcm]
        if vals:
            # Ignore byte 0 (leading 0) and last 2 bytes (-1, 0 Amiga silence sentinel)
            core = vals[1:-2] if len(vals) > 4 else vals
            dc = round(sum(core) / len(core))
            # Replace Amiga trailing (-1, 0) sentinel with clean zero
            cleaned = [0] + [max(-127, min(127, v - dc)) for v in vals[1:-2]] + [0, 0]
            if len(cleaned) != len(vals):
                cleaned = [max(-127, min(127, v - dc)) for v in vals]
                cleaned[0] = 0
                cleaned[-1] = 0
            pcm = bytes(v & 0xFF for v in cleaned)
        else:
            pcm = b""
        if len(pcm) & 1:
            pcm += b"\x00"  # pad to even length for STE DMA
        off = hdr_len + len(body)
        body.extend(pcm)
        gfx_span[gfx_id] = (off, len(pcm))

    hdr = bytearray(b"DMS1")
    for gfx_id in DM_SOUND_GFX_IDS:
        off, ln = gfx_span[gfx_id]
        hdr.extend(struct.pack(">II", off, ln))
    assert len(hdr) == hdr_len
    return bytes(hdr) + bytes(body)


def main() -> None:
    out_path = (
        Path(sys.argv[1])
        if len(sys.argv) > 1
        else GAME_DIR / "build" / "hd" / "FILES" / "DMSFX.BIN"
    )
    out_path.parent.mkdir(parents=True, exist_ok=True)
    blob = build_dmsfx_bytes()
    out_path.write_bytes(blob)
    print(f"Built {out_path}: {len(blob):,} B (21 Amiga DM v3.6 PCM samples, 22 sound IDs)")


if __name__ == "__main__":
    main()
