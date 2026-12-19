#!/usr/bin/env python3
"""Exercise packaged Flood on a cold STE, including joystick release during loading."""
import argparse
from pathlib import Path
import tempfile
import zipfile

from check_flood import Hatari, arm, capture, check_hud, loading, read, restart, select_level, wait_for


def wait_pc(h, address, timeout=60):
    marker = h.R / "hit"
    marker.unlink(missing_ok=True)
    cfg = h.R / "mark.ini"
    cfg.write_text("savebin hit $70 4\n")
    h.debug(f"b pc = ${address:x} :once :trace :file {cfg}", 0.05)
    wait_for(marker.exists, f"PC ${address:x}", timeout)


def exercise(h, ram_size, do_restart=False):
    def started():
        base = read(h, 0x70, 4) - 0xe0
        return 0x1000 < base < 0x100000 and read(h, base + 0xc330 + 216, 4) == base + 0x18c

    wait_for(started, "Flood VBL handler", 150)
    base = read(h, 0x70, 4) - 0xe0
    front = read(h, base + 0xc330 + 152, 4)
    joy = read(h, base + 0xc330 + 156, 4)
    fbuf = read(h, front, 4)
    bbuf = read(h, front + 4, 4)
    assert fbuf < 0x01000000 and bbuf < 0x01000000, f"unmasked screen ptrs {fbuf:#x} {bbuf:#x}"
    wait_pc(h, base + 0x27d0)
    print(f"Title at TEXT ${base:x} (frontbuf=${fbuf:x}, backbuf=${bbuf:x})", flush=True)
    _, reference = select_level(h, base, ram_size)
    if do_restart:
        seen_backbufs = set()
        for attempt in range(2):
            wait_pc(h, base + 0x9ac4)
            pair = read(h, front, 8)
            cur_f, cur_b = (pair >> 32) & 0xffffffff, pair & 0xffffffff
            assert cur_f < 0x01000000 and cur_b < 0x01000000, f"unmasked ptrs {cur_f:#x} {cur_b:#x}"
            if attempt == 1 and cur_b in seen_backbufs:
                # Swap frontbuf/backbuf pointers in RAM to force the alternate parity
                h.debug(f"w ${front:x} {(cur_b >> 24) & 0xff:02x} {(cur_b >> 16) & 0xff:02x} {(cur_b >> 8) & 0xff:02x} {cur_b & 0xff:02x} {(cur_f >> 24) & 0xff:02x} {(cur_f >> 16) & 0xff:02x} {(cur_f >> 8) & 0xff:02x} {cur_f & 0xff:02x}", 0.05)
                cur_f, cur_b = cur_b, cur_f
            seen_backbufs.add(cur_b)
            restart(h, base, ram_size, reference)
            print(f"Restart parity {attempt + 1} OK (HSS backbuf=${cur_b:x})", flush=True)
        assert len(seen_backbufs) == 2, f"did not cover both parities: {seen_backbufs}"
    for level in range(1, 4):
        # Wait for live game logic after the banner, not just the level number.
        wait_pc(h, base + 0x9ac4)
        assert read(h, base + 0xc226, 2) == level
        assert read(h, joy, 1) == 0, "input held after load"
        arm(h, base + 0x134, ram_size)
        check_hud(*capture(h), front)
        print(f"Level {level} live, HUD visible and joystick neutral", flush=True)
        if level == 3:
            break
        key, value = ("Right", 8) if level == 1 else ("Left", 4)
        h._xdo("keydown", "--window", h.win, key)
        wait_for(lambda: read(h, joy, 1) == value, key)
        # The game's first Fread for the next level, after the loading flip.
        arm(h, base + 0x9936, ram_size)
        h.cmd(f"hatari-debug w ${base + 0xc2f4:x} $ff $ff")
        _, frame = loading(h)
        assert frame == reference, f"loading image mismatch after level {level}"
        h._xdo("keyup", "--window", h.win, key)
        print(f"Released {key} at level {level + 1} load", flush=True)


def run(archive, do_restart=False):
    with tempfile.TemporaryDirectory(prefix="flood-media-") as td:
        with zipfile.ZipFile(archive) as z:
            name, = [n for n in z.namelist() if n.lower().endswith((".st", ".vhd"))]
            image = Path(td) / Path(name).name
            image.write_bytes(z.read(name))
        floppy = image.suffix.lower() == ".st"
        kb = 1024 if floppy else 4096
        extra = ["--gemdos-drive", "skip", "--fast-boot", "no", "--joy1", "keys",
                 "--fastfdc", "no"]
        extra += ["--disk-a", str(image)] if floppy else ["--acsi", f"0={image}"]
        empty = Path(td) / "empty"
        empty.mkdir()
        h = Hatari(empty, memsize_kb=kb, autorun="", extra=extra,
                   sound=True, strict=floppy, trace_psg=floppy)
        try:
            exercise(h, kb * 1024, do_restart=do_restart)
        finally:
            h.close()
        if floppy:
            assert h.psg_check().ok


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--restart", action="store_true", help="test high-score restart on both backbuf parities")
    args = parser.parse_args()
    run(args.archive, do_restart=args.restart)
