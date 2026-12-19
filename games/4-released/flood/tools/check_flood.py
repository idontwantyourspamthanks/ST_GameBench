#!/usr/bin/env python3
"""Cold-boot the local overlay, exercise IKBD and force Flood's level-complete path."""
import argparse
from pathlib import Path
import re
import sys
import time

GAME = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(GAME.parents[2] / "tools"))
from stharness import Hatari


def read(h, address, size):
    data = h.debug(f"m ${address:x} {size}", 0.15)
    row = re.search(rf"^{address:08x}: ((?:[0-9a-f]{{2}} *){{{size}}})", data, re.I | re.M)
    if not row:
        raise RuntimeError(data)
    return int.from_bytes(bytes.fromhex(row[1]), "big")


def wait_for(predicate, message, seconds=12):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(0.05)
    raise TimeoutError(message)


def arm(h, pc, ram_size):
    # Read video registers and RAM at the same instruction, before disk I/O.
    cfg = h.R / "capture.ini"
    (h.R / "video").unlink(missing_ok=True)
    cfg.write_text(f"savebin ram $0 ${ram_size:x}\nsavebin video $ff8200 $66\n")
    h.debug(f"b pc = ${pc:x} :once :trace :file {cfg}", 0.15)


def capture(h):
    video = h.R / "video"
    wait_for(lambda: video.exists() and video.stat().st_size == 102, "missing frame")
    registers = video.read_bytes()
    address = int.from_bytes(registers[1:4:2] + registers[13:14], "big")
    return (h.R / "ram").read_bytes(), address, registers


def loading(h):
    ram, addr, regs = capture(h)
    assert regs[15] == regs[101] == 0, "scroll active during disk load"
    pixels = ram[addr:addr + 32000]
    assert len(pixels) == 32000 and any(pixels), hex(addr)
    return addr, (pixels, regs[64:96])


def hud(ram, addr, regs):
    # Reconstruct the Shifter's visible 320 pixels from each interleaved plane.
    fine = regs[101] & 15
    assert regs[15] == (4 if fine else 8), "wrong line width"
    result = bytearray()
    for line in range(192, 200):
        start = addr + line * 176
        for i in range(start, start + 160, 2):
            pair = ram[i:i+2] + ram[i+8:i+10]
            result.extend(((int.from_bytes(pair, 'big') >> (16 - fine)) & 65535).to_bytes(2))
    return bytes(result)


def sweep(h, patch, front, base, ram_size, symbol):
    # Hold the camera at each fine offset in the emulator only. Take the
    # samples just before publication. During the following VBL the game
    # can already be changing the linear HUD for the next tick.
    # Simulate the post-overrun state with a lost release. With no new
    # physical event, only the VBL interrogation can restore neutral.
    joy = read(h, patch + 156, 4)
    h.debug(f"w ${joy:x} $08", 0.1)
    assert read(h, joy, 1) == 8
    h.debug(f"w ${symbol('ikbd_need_resync'):x} $ff", 0.1)
    wait_for(lambda: read(h, joy, 1) == 0, "lost joystick release")
    print("IKBD resync OK", flush=True)

    cfg = h.R / "camera.ini"
    for fine in range(16):
        h.debug("b all", 0.1)
        cfg.write_text(f"w ${symbol('cam_x'):x} $00 ${fine:02x}\n")
        h.debug(f"b pc = ${symbol('render_hws_subframe'):x} :trace :file {cfg}", 0.25)
        arm(h, symbol("hws_publish_async"), ram_size)
        ram, _, _ = capture(h)

        def value(addr, size=4):
            return int.from_bytes(ram[addr:addr + size], "big")

        regs = bytearray(102)
        regs[101] = ram[symbol("next_hscroll")]
        regs[15] = ram[symbol("next_linewid")]
        assert regs[101] == fine
        pixels = hud(ram, value(symbol("next_vbase")), regs)
        source = (value(front + 4) & 0xffffff) + 30720
        assert any(pixels) and pixels == ram[source:source + 1280], fine

        # Verify both halves of the dry ring against the actual 16x16 tiles.
        tiles = value(base + 0xc32a)
        world = value(base + 0xc242)
        bg = value(symbol("bg_ring"))
        cx, cy = value(symbol("cur_cx"), 2), value(symbol("cur_cy"), 2)
        for y in range(cy, cy + 13):
            for x in range(cx, cx + 21):
                tile = ram[world + 128*y + x]
                src = tiles + 128*tile
                for half in (0, 36608):
                    dst = bg + half + (y % 13)*2816 + x*8
                    data = b"".join(ram[dst+i*176:dst+i*176+8] for i in range(16))
                    assert data == ram[src:src+128], (fine, x, y, tile, half)
        print(f"Shift {fine} OK", flush=True)
    h.debug("b all", 0.1)


def check_hud(ram, addr, regs, front):
    buffers = [int.from_bytes(ram[q:q+4], 'big') & 0xffffff for q in (front, front+4)]
    assert addr not in buffers, "still loading"
    # The source buffers can change before this interrupt. Compare every
    # pixel at publication in sweep(), and the fixed SCORE label here.
    visible = hud(ram, addr, regs)
    border = slice(160 + 72, 160 + 88)
    assert any(visible[border]) and any(
        visible[border] == ram[b+30720:b+32000][border] for b in buffers
    ), (hex(addr), regs[101])


def select_level(h, base, ram_size):
    arm(h, base + 0x60c, ram_size)
    for _ in range(6):
        h.key("Control_R", 0.45)
        if (h.R / "video").exists():
            return loading(h)
    raise TimeoutError("title did not accept fire")


def restart(h, base, ram_size, reference):
    # End the running session via the game's exit flag and let the real
    # high-score routine load the screen, await fire and return to the menu.
    arm(h, base + 0x6b8, ram_size)
    h.debug(f"w ${base+0xc24a:x} $00 $01", 0.1)
    _, scores = loading(h)
    assert scores != reference
    arm(h, base + 0x27d0, ram_size)
    h.key("Control_R", 0.45)
    _, title = loading(h)
    assert title[1] == reference[1], "high-score palette leaked into title"
    _, second = select_level(h, base, ram_size)
    assert second == reference, "loading screen changed after high scores"
    print("High-score restart OK", flush=True)


def check(h, args):
    wait_for(lambda: 0x10000 <= read(h, 0x70, 4) < 0x100000, "VBL vector")
    base = read(h, 0x70, 4) - 0xe0
    patch = base + 0xc330
    assert read(h, patch + 216, 4) == base + 0x18c
    front = read(h, patch + 152, 4)
    joy = read(h, patch + 156, 4)
    ram_size = args.kb * 1024
    listing = (GAME / "work/dumps/flood_patch.lst").read_text() if args.dirty or args.sweep else ""

    def symbol(name):
        offset = re.search(rf"^{name}\s+00:([\da-f]+)", listing, re.I | re.M)
        return patch + int(offset[1], 16)

    time.sleep(1.5)
    if args.dirty:
        # Touch only the three freshly allocated rings while still at title.
        start = read(h, symbol("pf_buf0"), 4)
        size = 74624
        assert start and read(h, symbol("bg_ring"), 4) == start + 2*size
        assert start + 3*size <= ram_size
        junk = h.R / "junk.bin"
        junk.write_bytes(b"\xa5" * (3*size))
        h.debug(f"loadbin {junk} ${start:x}", 0.25)
        assert read(h, start, 4) == read(h, start + 3*size - 4, 4) == 0xa5a5a5a5
        print("Prefilled all three rings", flush=True)
    _, reference = select_level(h, base, ram_size)
    time.sleep(3)
    if args.restart:
        restart(h, base, ram_size, reference)
        time.sleep(3)
    for key, value in [("Right", 8), ("Left", 4), ("Control_R", 128)]:
        h._xdo("keydown", "--window", h.win, key)
        wait_for(lambda: read(h, joy, 1) == value, key)
        h._xdo("keyup", "--window", h.win, key)
        wait_for(lambda: read(h, joy, 1) == 0, f"{key} release")
    if args.sweep:
        sweep(h, patch, front, base, ram_size, symbol)
    h._xdo("keydown", "--window", h.win, "Right")
    if args.vbls:
        h.flip_reg = f"(${base+0xc0fe:x}).w"  # once per simulation tick
        print("Level 1 logic", h.fps(args.vbls), flush=True)
    addresses = set()
    shifts = set()
    for level in range(1, args.levels + 1):
        if level == 2:
            h._xdo("keyup", "--window", h.win, "Right")
        if level > 1:
            arm(h, base + 0xfca, ram_size)
            h.debug(f"w ${base+0xc2f4:x} $ff $ff", 0.1)
            address, frame = loading(h)
            assert frame == reference, f"level {level} loading screen or palette"
            addresses.add(address)
            wait_for(lambda: read(h, base + 0xc226, 2) == level, f"level {level}")
            time.sleep(2.2)
        for _ in range(6 if level == 1 else 1):
            arm(h, base + 0x134, ram_size)
            ram, addr, regs = capture(h)
            check_hud(ram, addr, regs, front)
            shifts.add(regs[101])
        assert read(h, joy, 1) == (8 if level == 1 else 0)
        print(f"Level {level} OK, HUD shifts {sorted(shifts)}, loading buffers {len(addresses)}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--kb", type=int, choices=(1024, 4096), default=4096)
    parser.add_argument("--levels", type=int, choices=range(1, 43), default=5)
    parser.add_argument("--vbls", type=int, default=300)
    parser.add_argument("--restart", action="store_true", help="cycle through high scores before checks")
    parser.add_argument("--dirty", action="store_true", help="fill the three rings with $a5 at title")
    parser.add_argument("--sweep", action="store_true", help="exercise all 16 fine scroll positions")
    parser.add_argument("--overlay", type=Path, default=GAME / "work/disk_overlay")
    args = parser.parse_args()
    emulator = Hatari(GAME / "originals/FLOODGX/FILES", overlay=args.overlay,
                      memsize_kb=args.kb, autorun=r"C:\FLO.PRG",
                      extra=["--joy1", "keys"], sound=True)
    try:
        check(emulator, args)
    finally:
        emulator.close()
