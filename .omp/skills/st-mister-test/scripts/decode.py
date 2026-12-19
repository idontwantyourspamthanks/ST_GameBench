"""Decode classic 68000 TOS crash blocks or raw ST-low diagnostic screenshots."""
import argparse
import struct
from pathlib import Path


def pixels(path, x, y, scale):
    from PIL import Image
    with Image.open(path) as image:
        if image.format != "PNG" or min(x, y) < 0 or x+320*scale > image.width or y+24*scale > image.height:
            raise ValueError("need a 320x24 area inside a raw PNG")
        area = image.crop((x, y, x+320*scale, y+24*scale)).convert("L")
    if scale > 1:
        native = area.resize((320, 24), Image.Resampling.NEAREST)
        if native.resize(area.size, Image.Resampling.NEAREST).tobytes() != area.tobytes():
            raise ValueError("expected exact pixel doubling")
        area = native
    out = bytearray()
    for row in range(0, 24, 8):
        band = area.crop((0, row, 320, row+8))
        line = band.crop((0, 0, 320, 1))
        if line.resize(band.size).tobytes() != band.tobytes():
            raise ValueError("inconsistent repeated lines, check origin and scaling")
        if any(32 < v < 192 for v in line.tobytes()):
            raise ValueError("expected black and white pixels")
        out.extend(line.point(lambda v: 255 if v >= 192 else 0, mode='1').tobytes())
    return bytes(out)


def decode(args):
    vector = args.vector
    if args.format == 'tos':
        data = args.file.read_bytes()
        if len(data) >= 0x400:
            data = data[0x380:0x400]
        if len(data) < 108 or len(data) > 128 or data[:4] != bytes.fromhex('12345678'):
            raise ValueError("expected TOS block starting at $380 or raw RAM from zero")
        vector = data[68]
        regs = struct.unpack_from('>16I', data, 4)
        print(f'SSP={regs[15]:08x} USP={data[72:76].hex()} enum/raw={data[68:72].hex()}')
        frame = data[76:108]
    else:
        data = pixels(args.file, *args.xy, args.scale)
        anchor, saved = struct.unpack_from('>II', data)
        regs = struct.unpack_from('>15I', data, 8)
        frame = data[68:]
        if args.format == 'screen':
            if data[:3] != b'ST1':
                raise ValueError("missing ST1 signature, verify origin")
            vector = data[3]
            print(f'entry SSP={saved:08x} USP={data[84:88].hex()} TEXT={data[88:92].hex()}')
        else:
            print(f'anchor={anchor:08x} saved pointer={saved:08x}')
    for label, values in [('D', regs[:8]), ('A', regs[8:15])]:
        print(' '.join(f'{label}{i}={value:08x}' for i, value in enumerate(values)))
    print('frame/stack bytes:', frame.hex(' ', 2) if args.format != 'screen' else frame[:16].hex(' ', 2))
    if vector is None:
        print('Unknown vector. Supply --vector for a conditional frame interpretation.')
        return
    print(f'vector={vector}')
    if vector in (2, 3):
        status, address, ir = struct.unpack_from('>HIH', frame)
        print(f'SSW={status:04x} address={address:08x} bus={address & 0xffffff:06x} IR={ir:04x}')
        frame = frame[8:]
    sr, pc = struct.unpack_from('>HI', frame)
    print(f'SR={sr:04x} stacked PC={pc:08x} bus={pc & 0xffffff:06x}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('format', choices=['screen', 'flood', 'tos'])
    parser.add_argument('file', type=Path)
    parser.add_argument('--scale', type=int, choices=[1, 2], default=1, help='exact pixel replication')
    parser.add_argument('--xy', nargs=2, type=int, default=(0, 0), help='active top-left pixel')
    parser.add_argument('--vector', type=int, help='assumed decimal vector for legacy Flood only')
    options = parser.parse_args()
    if options.vector is not None and options.format != 'flood':
        parser.error('only legacy captures lack vector information')
    try:
        decode(options)
    except (ValueError, OSError, ImportError, struct.error) as error:
        parser.error(str(error))
