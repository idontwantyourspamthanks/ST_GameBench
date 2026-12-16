#!/usr/bin/env python3
"""Export Little Computer People graphics assets to Degas Elite .PI1 (320x200x16) files."""

import os
import struct

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA_DIR = os.path.join(BASE_DIR, "work", "extracted", "DATA")
PRG_PATH = os.path.join(BASE_DIR, "work", "extracted", "LCP.PRG")
OUT_DIR = os.path.join(BASE_DIR, "work", "pi1")


def load_palette() -> list[int]:
    """Read the 16-color Atari ST palette from LCP.PRG ($19b44)."""
    with open(PRG_PATH, "rb") as f:
        prg = f.read()
    pal_off = 28 + 0x19B44
    return list(struct.unpack(">16H", prg[pal_off : pal_off + 32]))


def write_pi1(path: str, palette: list[int], screen: bytes) -> None:
    """Write a 32,034-byte Degas .PI1 file."""
    assert len(palette) == 16
    assert len(screen) == 32000
    header = struct.pack(">H16H", 0, *palette)
    with open(path, "wb") as f:
        f.write(header)
        f.write(screen)


def depack_scn(path: str) -> bytes:
    """Decompress TITLE.SCN / HOUSE.SCN nibble-dictionary stream into 32,000 bytes."""
    raw = open(path, "rb").read()
    # Header: 2-byte total size, then 15-word dictionary (30 bytes)
    dictionary = struct.unpack(">15H", raw[2:32])
    stream = raw[32:]
    nibbles = []
    for b in stream:
        nibbles.append((b >> 4) & 0xF)
        nibbles.append(b & 0xF)

    out = bytearray()
    i = 0
    while len(out) < 32000 and i < len(nibbles):
        n = nibbles[i]
        i += 1
        if n < 15:
            out.extend(struct.pack(">H", dictionary[n]))
        else:
            val = (nibbles[i] << 12) | (nibbles[i + 1] << 8) | (nibbles[i + 2] << 4) | nibbles[i + 3]
            i += 4
            out.extend(struct.pack(">H", val))
    return bytes(out[:32000])


def blit_4plane(screen: bytearray, x_word: int, y: int, width_words: int, height: int, src: bytes) -> None:
    """Blit a word-aligned 4-plane sprite into a 320x200 screen buffer."""
    stride = width_words * 8
    for row in range(height):
        if y + row >= 200:
            break
        dst_off = (y + row) * 160 + x_word * 8
        src_off = row * stride
        nbytes = min(stride, 160 - x_word * 8)
        if nbytes > 0:
            screen[dst_off : dst_off + nbytes] = src[src_off : src_off + nbytes]


def export_var_sprites(filename: str, palette: list[int], out_prefix: str) -> None:
    """Export variable-size sprite archive (OBJECTS / SPRITES) into tiled .PI1 sheet(s)."""
    data = open(os.path.join(DATA_DIR, filename), "rb").read()
    entries = []
    pos = 0
    while pos + 4 <= len(data):
        h, w = struct.unpack(">HH", data[pos : pos + 4])
        if h == 0 or w == 0 or h > 200 or w > 320:
            break
        ww = (w + 15) // 16
        sz = ww * h * 8
        if pos + 4 + sz > len(data):
            break
        entries.append((w, h, ww, data[pos + 4 : pos + 4 + sz]))
        pos += 4 + sz

    screen = bytearray(32000)
    page = 1
    x_word, y, row_h = 0, 2, 0
    manifest = []

    for idx, (w, h, ww, pix) in enumerate(entries):
        if x_word + ww > 20:
            x_word = 0
            y += row_h + 4
            row_h = 0
        if y + h > 198:
            out_path = os.path.join(OUT_DIR, f"{out_prefix}_{page}.pi1")
            write_pi1(out_path, palette, bytes(screen))
            print(f"Wrote {out_path}")
            screen = bytearray(32000)
            page += 1
            x_word, y, row_h = 0, 2, 0

        blit_4plane(screen, x_word, y, ww, h, pix)
        manifest.append(f"#{idx:02d}: page={page} x={x_word*16:3d} y={y:3d} w={w:3d} h={h:3d}")
        x_word += ww
        if x_word < 20:
            x_word += 1  # 16px spacer
        row_h = max(row_h, h)

    out_path = os.path.join(OUT_DIR, f"{out_prefix}_{page}.pi1" if page > 1 else f"{out_prefix}.pi1")
    write_pi1(out_path, palette, bytes(screen))
    print(f"Wrote {out_path} ({len(entries)} sprites)")
    with open(os.path.join(OUT_DIR, f"{out_prefix}_map.txt"), "w") as f:
        f.write("\n".join(manifest) + "\n")


def export_fixed_frames(filename: str, width_words: int, height: int, skip_hdr: int, palette: list[int], out_prefix: str) -> None:
    """Export fixed-size 4-plane frames (BODY.LCP, PE?.LCP, CARDS) into tiled .PI1 sheet(s)."""
    raw = open(os.path.join(DATA_DIR, filename), "rb").read()[skip_hdr:]
    frame_sz = width_words * height * 8
    count = len(raw) // frame_sz

    cols = 20 // (width_words + 1)
    rows_per_page = 196 // (height + 3)
    per_page = cols * rows_per_page

    page = 1
    screen = bytearray(32000)
    for idx in range(count):
        local = idx % per_page
        if idx > 0 and local == 0:
            out_path = os.path.join(OUT_DIR, f"{out_prefix}_{page}.pi1")
            write_pi1(out_path, palette, bytes(screen))
            print(f"Wrote {out_path}")
            screen = bytearray(32000)
            page += 1
        col = local % cols
        row = local // cols
        x_word = col * (width_words + 1)
        y = 2 + row * (height + 3)
        pix = raw[idx * frame_sz : (idx + 1) * frame_sz]
        blit_4plane(screen, x_word, y, width_words, height, pix)

    out_path = os.path.join(OUT_DIR, f"{out_prefix}_{page}.pi1" if page > 1 else f"{out_prefix}.pi1")
    write_pi1(out_path, palette, bytes(screen))
    print(f"Wrote {out_path} ({count} frames)")


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    palette = load_palette()
    print("Palette:", [f"${c:03x}" for c in palette])

    for scn in ("TITLE.SCN", "HOUSE.SCN"):
        scr = depack_scn(os.path.join(DATA_DIR, scn))
        out_path = os.path.join(OUT_DIR, scn.replace(".SCN", ".pi1"))
        write_pi1(out_path, palette, scr)
        print(f"Wrote {out_path}")

    export_var_sprites("OBJECTS", palette, "OBJECTS")
    export_var_sprites("SPRITES", palette, "SPRITES")
    export_fixed_frames("BODY.LCP", 1, 21, 4, palette, "BODY")
    for i in range(2, 7):
        export_fixed_frames(f"PE{i}.LCP", 1, 21, 4, palette, f"PE{i}")
    export_fixed_frames("CARDS", 1, 24, 0, palette, "CARDS")


if __name__ == "__main__":
    main()
