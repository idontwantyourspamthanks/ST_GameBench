"""Read ST CSB Disk 1 graphics in the format used by the DMHAGA loader."""
import struct


def expand(data: bytes, size: int) -> bytes:
    """FTL little-endian variable-width LZW followed by 0x90 run expansion."""
    if len(data) == size:
        return data
    table = [bytes([i]) for i in range(256)] + [b""]
    prev = b""
    bit = 0
    width = 9
    out = bytearray()
    repeat = False
    while bit + width <= 8 * len(data):
        offset, shift = divmod(bit, 8)
        code = int.from_bytes(data[offset:offset + 3], "little") >> shift
        code &= (1 << width) - 1
        bit += width
        if code == 256:
            del table[257:]
            prev = b""
            width = 9
            continue
        if code > len(table) or (code == len(table) and not prev):
            raise ValueError("Invalid graphic code")
        entry = table[code] if code < len(table) else prev + prev[:1]
        if prev and len(table) < 4096:
            table.append(prev + entry[:1])
            if len(table) == 1 << width and width < 12:
                width += 1
        prev = entry
        for value in entry:
            if repeat:
                if value:
                    out.extend(out[-1:] * (value - 1))
                else:
                    out.append(0x90)
                repeat = False
            elif value == 0x90:
                repeat = True
            else:
                out.append(value)
        if len(out) > size:
            raise ValueError("Oversized graphic")
    if repeat or len(out) != size:
        raise ValueError("Incomplete graphic")
    return bytes(out)


def records(data: bytes) -> list[bytes]:
    count, = struct.unpack_from(">H", data)
    sizes = struct.unpack_from(f">{count * 2}H", data, 2)
    pos = 2 + count * 4
    if count != 563 or pos + sum(sizes[:count]) != len(data):
        raise ValueError("Expected ST graphics archive with 563 items")
    items = []
    for index, length in enumerate(sizes[:count]):
        items.append(expand(data[pos:pos + length], sizes[count + index]))
        pos += length
    return items


def campaign_archive(drd: bytes, csb: list[bytes]) -> bytes:
    # DMLA $2E68 reads a three-letter filename at $3092. Its cache windows
    # assume the same dungeon prefix, graphics offset and total DRD length.
    offset = 0x82A2
    dm = records(drd[offset:])
    # Keep DM's interface and sound. Use the matching ST art
    # bank from the champion sheet (#26) to the first sound (#533, -$6ec).
    for i in range(26, 533):
        if dm[i][:4] != csb[i][:4]:
            raise ValueError(f"Graphic {i} dimensions changed")
        dm[i] = csb[i]
    # The ST item-name stream uses a high bit on each final character.
    # The last names must survive the one-byte difference in packed size.
    if sum(x >> 7 for x in csb[556]) != 199 or not csb[556][-1] & 128:
        raise ValueError("Incomplete CSB name stream")
    dm[556] = csb[556]
    # Same layouts in both engines. Do not import #561, whose extra four
    # 12-byte input records would overwrite the adjacent DM table.
    for i in (557, 559, 562):
        if len(dm[i]) != len(csb[i]):
            raise ValueError(f"Incompatible ST data table {i}")
        dm[i] = csb[i]
    lengths = struct.pack(">563H", *map(len, dm))
    result = drd[:offset] + struct.pack(">H", len(dm)) + lengths * 2 + b"".join(dm)
    if len(result) > len(drd):
        raise ValueError("CSB archive exceeds DMLA read window")
    return result.ljust(len(drd), b"\0")


def portrait(sheet: bytes, index: int) -> bytes:
    """GRAPHICS.DAT #26 ($66CB on Replicants Disk 1), 8 x 3 faces."""
    if sheet[:4] != struct.pack(">HH", 256, 87) or not 0 <= index < 24:
        raise ValueError("Expected 24 Prison portraits")
    pixels = bytearray()
    pos = 4
    while pos < len(sheet):
        op, ink = divmod(sheet[pos], 16)
        pos += 1
        if op < 8:
            pixels.extend([ink] * (op + 1))
            continue
        n = sheet[pos] + 1
        pos += 1
        if op == 8:
            pixels.extend([ink] * n)
        elif op == 9:
            if n & 1:
                pixels.append(ink)
            for pair in sheet[pos:pos + n // 2]:
                pixels.extend(divmod(pair, 16))
            pos += n // 2
        elif op == 11:
            for _ in range(n):
                pixels.append(pixels[-256])
            pixels.append(ink)
        else:
            raise ValueError(f"Unexpected portrait opcode {op}")
    if len(pixels) != 256 * 87:
        raise ValueError("Incomplete portrait sheet")
    face = bytearray()
    for y in range(29):
        start = (index // 8 * 29 + y) * 256 + index % 8 * 32
        for x in (start, start + 16):
            for plane in range(4):
                word = sum(((v >> plane) & 1) << (15 - j)
                           for j, v in enumerate(pixels[x:x + 16]))
                face.extend(word.to_bytes(2, "big"))
    return bytes(face)
