#!/usr/bin/env python3
"""Build STE / Amiga enhanced assets into build/game/AWK/.

Reads unpacked Amiga assets from work/amiga/Powerdrome/ (never modifies originals/ or alt/):
  1. Upgrades P2..P6.PCC palettes from 9-bit ST to 12-bit STE using Amiga IFF CMAPs.
  2. Builds P1.PCC (320x200 DEGAS Elite compressed .PC1) from Amiga LoadScrn32 (32-col -> 16-col 12-bit STE).
  3. Builds STE.DAT (12 mapped Amiga PCM SFX resampled to 12,517 Hz signed 8-bit mono for STE DMA).
  4. Copies Champ6.Trk -> AWK/C6.TRK (bonus Track 6: ESTORICA).

Usage:
  python3 tools/build_amiga_assets.py [out_awk_dir]
"""
from __future__ import annotations

import shutil
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
ST_ORIG_AWK = ROOT / "work" / "orig" / "AWK"
AMIGA_ROOT = ROOT / "work" / "amiga" / "Powerdrome"
AMIGA_ART = AMIGA_ROOT / "PDArtwork"
AMIGA_DATA = AMIGA_ROOT / "PDData"
AMIGA_SFX = AMIGA_ROOT / "PDSounds"
DEFAULT_OUT = ROOT / "build" / "game" / "AWK"
PREVIEW_DIR = ROOT / "work"

PAULA_PAL = 3546895.0
STE_RATE = 12517.0
MAX_STE_DAT = 140 * 1024  # keep well under 720 KB floppy budget


def ste_nib(v4: int) -> int:
    """Convert 4-bit Amiga color nibble (0..15) to STE register nibble (bit 3 = LSB)."""
    v4 &= 0xF
    return (v4 >> 1) | ((v4 & 1) << 3)


def amiga_to_ste_word(r8: int, g8: int, b8: int) -> int:
    return (ste_nib(r8 >> 4) << 8) | (ste_nib(g8 >> 4) << 4) | ste_nib(b8 >> 4)


def ste_word_to_rgb8(w: int) -> tuple[int, int, int]:
    def nib_to_8(n: int) -> int:
        v4 = ((n & 7) << 1) | ((n >> 3) & 1)
        return (v4 << 4) | v4

    return nib_to_8((w >> 8) & 0xF), nib_to_8((w >> 4) & 0xF), nib_to_8(w & 0xF)


def parse_ilbm(path: Path) -> tuple[np.ndarray, np.ndarray, int, int, int]:
    """Decode IFF ILBM -> (indexed_img[h,w], pal_rgb[n,3], w, h, npl)."""
    data = path.read_bytes()
    if data[:4] != b"FORM" or data[8:12] != b"ILBM":
        raise ValueError(f"{path} is not an IFF ILBM")
    pos = 12
    bmhd = cmap = body = None
    while pos + 8 <= len(data):
        cid = data[pos : pos + 4]
        clen = struct.unpack_from(">I", data, pos + 4)[0]
        cdata = data[pos + 8 : pos + 8 + clen]
        if cid == b"BMHD":
            bmhd = struct.unpack_from(">HHhhBBB", cdata, 0)
        elif cid == b"CMAP":
            cmap = cdata
        elif cid == b"BODY":
            body = cdata
        pos += 8 + clen + (clen & 1)
    if not (bmhd and cmap and body):
        raise ValueError(f"{path} missing BMHD/CMAP/BODY")
    w, h, _x, _y, npl, msk, cmp_ = bmhd
    row_bytes = ((w + 15) // 16) * 2
    if cmp_ == 1:
        out = bytearray()
        i = 0
        n = len(body)
        while i < n:
            b = body[i]
            i += 1
            if b < 128:
                out.extend(body[i : i + b + 1])
                i += b + 1
            elif b > 128:
                out.extend([body[i]] * (257 - b))
                i += 1
        raw = bytes(out)
    else:
        raw = body
    img = np.zeros((h, w), dtype=np.uint8)
    stride = row_bytes * (npl + (1 if msk == 1 else 0))
    for r in range(h):
        base_r = r * stride
        for p in range(npl):
            plane = raw[base_r + p * row_bytes : base_r + (p + 1) * row_bytes]
            bits = np.unpackbits(np.frombuffer(plane, dtype=np.uint8))[:w]
            img[r] |= bits << p
    pal = np.frombuffer(cmap, dtype=np.uint8).reshape(-1, 3).copy()
    return img, pal, w, h, npl


def get_ilbm_ste_pal(path: Path) -> list[int]:
    _, pal, _, _, npl = parse_ilbm(path)
    n = 1 << npl
    return [amiga_to_ste_word(int(pal[i, 0]), int(pal[i, 1]), int(pal[i, 2])) for i in range(n)]


def upgrade_pcc_palette(src: Path, dst: Path, ste_pal: list[int], overrides: dict[int, int] | None = None) -> None:
    raw = bytearray(src.read_bytes())
    assert len(raw) >= 34 and struct.unpack_from(">H", raw, 0)[0] in (0x0000, 0x8000), f"Unexpected PCC header in {src}"
    assert len(ste_pal) == 16
    pal = list(ste_pal)
    if overrides:
        for k, v in overrides.items():
            pal[k] = v
    struct.pack_into(">16H", raw, 2, *pal)
    dst.write_bytes(bytes(raw))


def pcc_rle_encode(data: bytes) -> bytes:
    """Exact RLE format expected by Powerdrome's decompressor at TEXT+$03c98:
      - 0x80 | n (n=0..127): repeat next byte (n + 1) times
      - 0x00 | n (n=0..127): copy next (n + 1) literal bytes
    """
    out = bytearray()
    n = len(data)
    i = 0
    while i < n:
        run = 1
        while i + run < n and run < 128 and data[i + run] == data[i]:
            run += 1
        if run >= 3:
            out.append(0x80 | (run - 1))
            out.append(data[i])
            i += run
        else:
            start = i
            lit = 0
            while i < n and lit < 128:
                r2 = 1
                while i + r2 < n and r2 < 3 and data[i + r2] == data[i]:
                    r2 += 1
                if r2 >= 3:
                    break
                i += 1
                lit += 1
            out.append(lit - 1)
            out.extend(data[start : start + lit])
    return bytes(out)


def pcc_rle_decode_plane(buf: bytes, limit: int = 8000) -> bytes:
    out = bytearray()
    i = 0
    n = len(buf)
    while i < n and len(out) < limit:
        b = buf[i]
        i += 1
        if b & 0x80:
            cnt = (b & 0x7F) + 1
            out.extend([buf[i]] * cnt)
            i += 1
        else:
            cnt = b + 1
            out.extend(buf[i : i + cnt])
            i += cnt
    return bytes(out)


def decode_pcc(raw: bytes) -> Image.Image:
    """Decode Powerdrome .PCC (50-byte hdr + 4 RLE bitplanes) to RGB PIL Image."""
    rez = struct.unpack_from(">H", raw, 0)[0]
    assert rez == 0x0000, f"Expected PCC magic 0x0000, got 0x{rez:04x}"
    pal_words = struct.unpack_from(">16H", raw, 2)
    pal_rgb = np.array([ste_word_to_rgb8(w) for w in pal_words], dtype=np.uint8)
    offs = [16] + list(struct.unpack_from(">4I", raw, 34))
    assert offs[-1] + 34 == len(raw), f"PCC length mismatch: {offs[-1] + 34} != {len(raw)}"
    img = np.zeros((200, 320), dtype=np.uint8)
    for p in range(4):
        plane = pcc_rle_decode_plane(raw[34 + offs[p] : 34 + offs[p + 1]], 8000)
        assert len(plane) == 8000, f"Plane {p} decoded to {len(plane)} B != 8000"
        arr = np.frombuffer(plane, dtype=np.uint8).reshape(200, 40)
        img |= np.unpackbits(arr, axis=1) << p
    return Image.fromarray(pal_rgb[img])


def build_p1_from_loadscrn32(out_path: Path) -> None:
    """Convert Amiga LoadScrn32 (320x256 32-col ILBM) -> 320x200 16-col 12-bit STE Powerdrome .PCC."""
    idx_img, pal_rgb, w, h, _npl = parse_ilbm(AMIGA_ART / "LoadScrn32")
    assert w == 320 and h >= 200
    rgb_200 = pal_rgb[idx_img[:200, :320]]
    im_rgb = Image.fromarray(rgb_200, mode="RGB")

    # Quantize to 15 colors + reserve index 0 strictly for pure black (0x0000) so borders stay black
    black_mask = np.all(rgb_200 < 12, axis=2)
    q15 = im_rgb.quantize(colors=15, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.FLOYDSTEINBERG)
    q_arr = np.array(q15, dtype=np.uint8)
    q_pal = np.array(q15.getpalette()[: 15 * 3], dtype=np.uint8).reshape(15, 3)

    # Shift palette so slot 0 = pure black, slots 1..15 = quantized colors
    final_pal_ste = [0x0000] + [amiga_to_ste_word(int(r), int(g), int(b)) for r, g, b in q_pal]
    final_idx = (q_arr + 1).astype(np.uint8)
    final_idx[black_mask] = 0

    # Encode 4 separate 8,000-byte planes with Powerdrome's RLE ($03c98)
    packed_planes: list[bytes] = []
    for p in range(4):
        bits = ((final_idx >> p) & 1).astype(np.uint8)
        plane_raw = np.packbits(bits, axis=1).tobytes()
        assert len(plane_raw) == 8000
        packed_planes.append(pcc_rle_encode(plane_raw))

    end_offs: list[int] = []
    cur = 16  # relative to byte 34 (4 * u32 table occupies bytes 34..49)
    for pb in packed_planes:
        cur += len(pb)
        end_offs.append(cur)

    out = bytearray(struct.pack(">H16H4I", 0x0000, *final_pal_ste, *end_offs))
    for pb in packed_planes:
        out.extend(pb)

    pcc_bytes = bytes(out)
    out_path.write_bytes(pcc_bytes)

    # Verify round-trip decode using exact game decompressor logic and save preview PNG
    dec = decode_pcc(pcc_bytes)
    preview = PREVIEW_DIR / "preview_p1_ste.png"
    dec.save(preview)
    print(f"  P1.PCC  <- LoadScrn32: {len(pcc_bytes):6d} B (16-col 12-bit STE .PCC), preview -> {preview.name}")


def build_ps_raster_from_loadscrn32(out_pcc: Path, out_asm: Path, y1: int = 40, y2: int = 140) -> None:
    """Build 3-band Timer-B LoadScrn32 (AWK/PS.PCC + patches/p1_raster_pals.s) for STE/Falcon.

    Splits at scanlines y1=40 (below POWERDROME logo) and y2=140 (above blue foreground racer):
      - Band 0 (y=  0.. 39): exact 16-col palette (stored in PS.PCC header & p1_pal_b0)
      - Band 1 (y= 40..139): 15-col + black index 0 (stored in p1_pal_b1)
      - Band 2 (y=140..199): 15-col + black index 0 (stored in p1_pal_b2)
    """
    idx_img, pal_rgb, w, h, _npl = parse_ilbm(AMIGA_ART / "LoadScrn32")
    assert w == 320 and h >= 200
    idx_200 = idx_img[:200, :320]
    rgb_200 = pal_rgb[idx_200]

    bands = [(0, y1), (y1, y2), (y2, 200)]
    band_pals: list[list[int]] = []
    final_idx = np.zeros((200, 320), dtype=np.uint8)
    preview_rgb = np.zeros((200, 320, 3), dtype=np.uint8)

    for bi, (a, b) in enumerate(bands):
        sub_i = idx_200[a:b]
        sub_rgb = rgb_200[a:b]
        u_cols = np.unique(sub_i)
        if len(u_cols) <= 16:
            # Exact lossless palette — ensure pure black (rgb==0) sits at index 0 for clean border
            ordered = [int(c) for c in u_cols]
            blk = [c for c in ordered if int(pal_rgb[c].max()) == 0]
            if blk:
                ordered.remove(blk[0])
                ordered = [blk[0]] + ordered
            else:
                # Shouldn't happen for Band 0; fallback safely
                ordered = ordered[:16]
            while len(ordered) < 16:
                ordered.append(0)
            ste_pal = [amiga_to_ste_word(int(pal_rgb[c, 0]), int(pal_rgb[c, 1]), int(pal_rgb[c, 2])) for c in ordered]
            cmap = {c: i for i, c in enumerate(ordered)}
            sub_q = np.vectorize(lambda c: cmap[int(c)], otypes=[np.uint8])(sub_i)
        else:
            # Reserve index 0 = pure black (0x0000) so borders stay pitch black across all bands
            black_mask = np.all(sub_rgb < 12, axis=2)
            im_sub = Image.fromarray(sub_rgb, mode="RGB")
            q15 = im_sub.quantize(colors=15, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.FLOYDSTEINBERG)
            q_arr = np.array(q15, dtype=np.uint8)
            q_pal = np.array(q15.getpalette()[: 15 * 3], dtype=np.uint8).reshape(15, 3)
            ste_pal = [0x0000] + [amiga_to_ste_word(int(r), int(g), int(b_)) for r, g, b_ in q_pal]
            sub_q = (q_arr + 1).astype(np.uint8)
            sub_q[black_mask] = 0
        # Align palette slot indices with previous band's exact matching STE colors
        # so mid-scanline HBlank register writes NEVER flash a mismatched color!
        if bi > 0:
            prev = band_pals[bi - 1]
            new_pal = [None] * 16
            used_old = set()
            old_to_new = {}
            # First pass: pin exact STE word matches to the same slot
            for oi, wd in enumerate(ste_pal):
                if wd == prev[oi] and new_pal[oi] is None:
                    new_pal[oi] = wd
                    old_to_new[oi] = oi
                    used_old.add(oi)
            for oi, wd in enumerate(ste_pal):
                if oi in used_old:
                    continue
                for si, pwd in enumerate(prev):
                    if pwd == wd and new_pal[si] is None:
                        new_pal[si] = wd
                        old_to_new[oi] = si
                        used_old.add(oi)
                        break
            # Second pass: fill remaining colors into remaining free slots
            free_slots = [si for si in range(16) if new_pal[si] is None]
            for oi, wd in enumerate(ste_pal):
                if oi not in used_old:
                    si = free_slots.pop(0)
                    new_pal[si] = wd
                    old_to_new[oi] = si
            lut = np.array([old_to_new[i] for i in range(16)], dtype=np.uint8)
            ste_pal = [int(w) for w in new_pal]
            sub_q = lut[sub_q]
        band_pals.append(ste_pal)
        final_idx[a:b] = sub_q
        pal_8 = np.array([ste_word_to_rgb8(wd) for wd in ste_pal], dtype=np.uint8)
        preview_rgb[a:b] = pal_8[sub_q]

    # Encode 4 separate 8,000-byte planes with Powerdrome's exact RLE ($03c98)
    packed_planes: list[bytes] = []
    for p in range(4):
        bits = ((final_idx >> p) & 1).astype(np.uint8)
        plane_raw = np.packbits(bits, axis=1).tobytes()
        assert len(plane_raw) == 8000
        packed_planes.append(pcc_rle_encode(plane_raw))

    end_offs: list[int] = []
    cur = 16
    for pb in packed_planes:
        cur += len(pb)
        end_offs.append(cur)

    # Header stores Band 0 palette (so normal loader fades/sets Band 0 cleanly)
    out = bytearray(struct.pack(">H16H4I", 0x0000, *band_pals[0], *end_offs))
    for pb in packed_planes:
        out.extend(pb)
    out_pcc.write_bytes(bytes(out))

    # Sanity round-trip decode check
    _ = decode_pcc(bytes(out))
    preview = PREVIEW_DIR / "preview_ps_raster_ste.png"
    Image.fromarray(preview_rgb).save(preview)

    # Emit 3x16-word STE palette include for pd_payload.s (zero relocs)
    lines = [
        "; Auto-generated by tools/build_amiga_assets.py from Amiga LoadScrn32",
        f"; 3-band Timer-B raster split at scanlines y={y1}, y={y2} (exact 12-bit STE)",
        "                even",
    ]
    for bi, pal in enumerate(band_pals):
        ws = ",".join(f"${wd:04x}" for wd in pal)
        lines.append(f"p1_pal_b{bi}:      dc.w {ws}")
    lines.append("p1_work_b0:     dcb.w 16,0")
    lines.append("p1_work_b1:     dcb.w 16,0")
    lines.append("p1_work_b2:     dcb.w 16,0")
    out_asm.write_text("\n".join(lines) + "\n")
    err = float(np.abs(preview_rgb.astype(np.float32) - rgb_200.astype(np.float32)).mean())
    print(f"  PS.PCC  <- LoadScrn32 3-band (y={y1},{y2}): {len(out):6d} B, err={err:.2f}, preview -> {preview.name}")


def load_amiga_bank(name: str) -> list[tuple[np.ndarray, float]]:
    """Parse Amiga Sounds/Sounds2/Sounds3 hunk -> list of (int8 pcm, sample_rate_hz)."""
    body = (AMIGA_DATA / name).read_bytes()[32:]
    first_off = struct.unpack_from(">I", body, 0)[0]
    n = first_off // 12
    entries: list[tuple[np.ndarray, float]] = []
    for i in range(n):
        off, wlen, per = struct.unpack_from(">III", body, i * 12)
        if wlen in (0, 0xFFFFFFFF) or off == 0 or off >= len(body) or per == 0:
            entries.append((np.zeros(0, dtype=np.int8), 0.0))
            continue
        blen = min(wlen * 2, len(body) - off)
        pcm = np.frombuffer(body[off : off + blen], dtype=np.int8).copy()
        hz = PAULA_PAL / per
        entries.append((pcm, hz))
    return entries


def resample_and_normalize(pcm: np.ndarray, src_hz: float, dst_hz: float = STE_RATE, max_sec: float = 1.2) -> bytes:
    x = pcm.astype(np.float32)
    if len(x) == 0:
        return b"\x00\x00"
    # Remove DC offset
    x -= np.mean(x)
    # Trim length if overly long (apply smooth fade-out on last 10%)
    max_src = int(round(max_sec * src_hz))
    if len(x) > max_src:
        x = x[:max_src].copy()
        fade = max(16, len(x) // 10)
        x[-fade:] *= np.linspace(1.0, 0.0, fade, dtype=np.float32)
    # Linear resample to STE_RATE
    out_len = max(2, int(round(len(x) * dst_hz / src_hz)))
    if out_len & 1:
        out_len += 1  # STE DMA requires even start/end addresses
    src_pos = np.linspace(0.0, len(x) - 1, out_len, dtype=np.float32)
    y = np.interp(src_pos, np.arange(len(x), dtype=np.float32), x)
    # Normalize to ~85% signed 8-bit peak (-108..+108)
    peak = float(np.max(np.abs(y)))
    if peak > 1e-3:
        y = y * (108.0 / peak)
    y_i8 = np.clip(np.round(y), -128, 127).astype(np.int8)
    return y_i8.tobytes()


def build_turbine_loop(pcm: np.ndarray, src_hz: float, dst_hz: float = STE_RATE, loop_len: int = 4096, xf: int = 512) -> bytes:
    """Extract a seamless crossfaded mono signed 8-bit loopable turbine drone."""
    x = pcm.astype(np.float32)
    x -= np.mean(x)
    out_len = max(loop_len + xf, int(round(len(x) * dst_hz / src_hz)))
    y = np.interp(np.linspace(0.0, len(x) - 1, out_len, dtype=np.float32), np.arange(len(x), dtype=np.float32), x)
    start = max(0, (len(y) - (loop_len + xf)) // 2)
    seg = y[start : start + loop_len].copy()
    tail = y[start + loop_len : start + loop_len + xf]
    w = np.linspace(0.0, 1.0, xf, dtype=np.float32)
    seg[:xf] = seg[:xf] * w + tail * (1.0 - w)
    peak = float(np.max(np.abs(seg)))
    if peak > 1e-3:
        seg = seg * (100.0 / peak)
    seg_i8 = np.clip(np.round(seg), -128, 127).astype(np.int8)
    assert len(seg_i8) == loop_len and (loop_len & (loop_len - 1)) == 0
    return seg_i8.tobytes()


def build_ste_dat(out_path: Path) -> None:
    """Pack 15 one-shot Amiga PCM SFX + 1 seamless turbine loop into STE.DAT."""
    s1 = load_amiga_bank("Sounds")
    s2 = load_amiga_bank("Sounds2")
    s3_bank = load_amiga_bank("Sounds3")
    cheer = np.frombuffer((AMIGA_SFX / "Cheer").read_bytes(), dtype=np.int8).copy()
    thunder = np.frombuffer((AMIGA_SFX / "Thunder").read_bytes(), dtype=np.int8).copy()

    # (slot, label, pcm, src_hz, max_sec)
    spec = [
        (0,  "UI click ($2e90)",        s1[11][0], s1[11][1], 0.15),
        (1,  "Afterburner ($2d94)",     s2[2][0],  s2[2][1],  1.10),
        (2,  "Explosion ($2daa)",       s2[1][0],  s2[1][1],  1.10),
        (3,  "Wall bump ($2dbc)",       s2[8][0],  s2[8][1],  0.40),
        (4,  "Engine spool ($2d78)",    s1[7][0],  s1[7][1],  0.55),
        (5,  "Countdown beep ($2f8e)",  s1[12][0], s1[12][1], 0.15),
        (6,  "Starter GO ($2fa0)",      s1[14][0], s1[14][1], 0.25),
        (7,  "Crowd cheer ($2fb2)",     cheer,     7552.0,    1.00),
        (8,  "Thunder/crash ($2ede)",   thunder,   7552.0,    1.35),
        (9,  "Pit chime ($2ea0)",       s1[15][0], s1[15][1], 0.25),
        (10, "Pit dock ($2eb0)",        s1[16][0], s1[16][1], 0.25),
        (11, "Misc FX ($2d88 fallback)", s2[6][0], s2[6][1],  0.40),
        (12, "Scrape/hit ($2dca x7)",   s2[9][0],  s2[9][1],  0.45),
        (13, "Heavy thump ($2d88)",     s2[7][0],  s2[7][1],  0.55),
        (14, "Synth burst ($34d4)",     s3_bank[2][0], s3_bank[2][1], 0.28),
    ]

    total_slots = len(spec) + 1  # + slot 15: 4,096 B seamless turbine loop
    hdr_size = 8 + total_slots * 8  # "PSTE" + count.w + reserved.w + N*(off.l, len.l)
    cur_off = hdr_size
    blob = bytearray()
    table: list[tuple[int, int]] = []
    print("  STE.DAT samples (12,517 Hz signed 8-bit mono):")
    for slot, label, pcm, hz, max_s in spec:
        raw = resample_and_normalize(pcm, hz, STE_RATE, max_sec=max_s)
        assert len(raw) % 2 == 0 and cur_off % 2 == 0
        table.append((cur_off, len(raw)))
        blob.extend(raw)
        print(f"    [{slot:2d}] {label:30s} off=0x{cur_off:05x} len={len(raw):6d} B ({len(raw)/STE_RATE:.2f}s)")
        cur_off += len(raw)

    # Slot 15: 4,096 B seamless crossfaded turbine loop (Sounds[0], wrap_diff=0)
    turb = build_turbine_loop(s1[0][0], s1[0][1], STE_RATE, loop_len=4096, xf=512)
    wrap_d = abs(struct.unpack_from("b", turb, 4095)[0] - struct.unpack_from("b", turb, 0)[0])
    table.append((cur_off, len(turb)))
    blob.extend(turb)
    print(f"    [15] {'Turbine loop (Sounds[0])':30s} off=0x{cur_off:05x} len={len(turb):6d} B ({len(turb)/STE_RATE:.2f}s, wrap_diff={wrap_d})")
    cur_off += len(turb)

    hdr = bytearray(struct.pack(">4sHH", b"PSTE", total_slots, 0))
    for off, slen in table:
        hdr.extend(struct.pack(">II", off, slen))
    data = bytes(hdr) + bytes(blob)
    assert len(data) <= MAX_STE_DAT, f"STE.DAT too large: {len(data)} > {MAX_STE_DAT}"
    out_path.write_bytes(data)
    print(f"  STE.DAT total: {len(data):6d} B ({len(data)/1024:.1f} KB, limit {MAX_STE_DAT//1024} KB)")


def main(out_dir: Path = DEFAULT_OUT) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    print("=== Building Amiga / STE Enhanced Assets ===")

    # 1. Upgrade P2..P6.PCC palettes to 12-bit STE
    # Note: P2.PCC index 9 keeps ST 0x0666 / STE 0x0eee for cockpit highlight fidelity
    pal_cockpit = get_ilbm_ste_pal(AMIGA_ART / "COCKPIT")
    pal_boblib2 = get_ilbm_ste_pal(AMIGA_ART / "BobLib2")
    pal_options = get_ilbm_ste_pal(AMIGA_ART / "Options")

    upgrades = [
        ("P2.PCC", pal_cockpit, {9: 0x0EEE}),
        ("P3.PCC", pal_boblib2, None),
        ("P4.PCC", pal_options, None),
        ("P5.PCC", pal_options, None),  # exact 16/16 9-bit match with ST P5.PCC
        ("P6.PCC", pal_boblib2, None),
    ]
    for name, pal, ov in upgrades:
        upgrade_pcc_palette(ST_ORIG_AWK / name, out_dir / name, pal, ov)
        print(f"  {name:7s} <- 12-bit STE palette: {[f'{x:03x}' for x in pal]}")

    # 2. Build upgraded P1.PCC (plain ST) + PS.PCC (3-band Timer-B STE/Falcon) from LoadScrn32
    build_p1_from_loadscrn32(out_dir / "P1.PCC")
    build_ps_raster_from_loadscrn32(out_dir / "PS.PCC", ROOT / "patches" / "p1_raster_pals.s")

    # 3. Build STE.DAT DMA sample bank
    build_ste_dat(out_dir / "STE.DAT")

    # 4. Copy bonus Track 6: ESTORICA
    c6_src = AMIGA_DATA / "Champ6.Trk"
    c6_dst = out_dir / "C6.TRK"
    shutil.copy2(c6_src, c6_dst)
    print(f"  C6.TRK  <- Champ6.Trk ({c6_dst.stat().st_size} B)")

    # 5. Seed Track 6 (ESTORICA) lap record into H.DAT from Amiga highscores.tab
    build_h_dat(out_dir / "H.DAT")


def build_h_dat(out_path: Path) -> None:
    """Seed slot 6 (ESTORICA) in H.DAT (220 B, XOR $2a) from Amiga highscores.tab."""
    st_raw = bytes(b ^ 0x2A for b in (ST_ORIG_AWK / "H.DAT").read_bytes())
    am_raw = bytes(b ^ 0x2A for b in (AMIGA_DATA / "highscores.tab").read_bytes())
    assert len(st_raw) == 220 and len(am_raw) == 220
    merged = bytearray(st_raw)
    # Slot 6: u32 time at [24:28], 10B name at [100:110], 4B initials at [204:208]
    merged[24:28] = am_raw[24:28]
    merged[100:110] = am_raw[100:110]
    merged[204:208] = am_raw[204:208]
    out_path.write_bytes(bytes(b ^ 0x2A for b in merged))
    t_val = struct.unpack_from(">I", merged, 24)[0]
    name = merged[100:110].split(b"\x00", 1)[0].decode("ascii", "ignore").strip()
    print(f"  H.DAT   <- seeded slot 6 (ESTORICA): {t_val/200:.2f}s (raw {t_val}) {name}")


if __name__ == "__main__":
    main(Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_OUT)
