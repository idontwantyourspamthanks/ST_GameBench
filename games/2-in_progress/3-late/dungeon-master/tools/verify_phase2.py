#!/usr/bin/env python3
"""Phase 2-4 live multi-machine verification for Dungeon Master Enhanced automap.

Verifies across ALL 6 configurations (st, ste, ste4, megaste, tt, falcon):
  - Magic marker 'DMMP' at $0BDFF8 and dynamic DM_TEXT_BASE at $0BDFFC
  - Payload integrity at $0BE000 matches build/hd/FILES/DMMAP.BIN (esp. 4MB STE!)
  - Real-time map open ('M'): $FF8201/$FF8203 == $0B/$20, $FF8240 == $0653
  - game_tick (-$2BC2(a4)) strictly advances WHILE the map is open
  - Clean map close ('M'): restores $FF8201/$FF8203 == $07/$80

On STE 1MB (--features, enabled automatically for 'ste'), also verifies:
  - Non-blank bottom bar pixels (scanout flicker fix)
  - Full walk to Hall of Champions (8,5) "HALL OF CHAMPIONS" & (7,9)/(7,8) HALK
  - Hover-inspect DB2 decoding: "HALL OF CHAMPIONS" and "HALK - THE BARBARIAN"
    with zero encoded gender/stat garbage
  - Right-click pin cycling (0 -> 1 [?] -> 2 [KEY]) via real X11 button 3
  - Pitch-blackness gating (darkness=5 prevents mapping newly entered (6,9))
  - Live 'DARK!' warning in header bar while pitch black
"""
from __future__ import annotations

import argparse
import re
import sys
import time
from pathlib import Path

from PIL import Image

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH = GAME_DIR.parent.parent.parent.parent
sys.path.insert(0, str(BENCH / "tools"))

from stharness import Hatari  # noqa: E402

BUILD_HD = GAME_DIR / "build" / "hd"
DUMP_DIR = GAME_DIR / "work" / "dumps"
DUMP_DIR.mkdir(parents=True, exist_ok=True)

# Verified BFS path from (1,3) -> (7,9) HALK facing South (dir=2):
#   U=0x48 (dy=+1), D=0x50 (dy=-1), L=0x4B (dx=+1), R=0x4D (dx=-1)
HOC_WALK = "UUUULLLDDDDDLLULLULUUUUURR"
KEY_MAP = {"U": 0x48, "D": 0x50, "L": 0x4B, "R": 0x4D}


def read_bytes(h: Hatari, addr: int, n: int) -> bytes:
    last_out = ""
    got = bytearray()
    for attempt in range(5):
        wait_t = 1.2 + attempt * 0.5
        out = h.debug(f"m ${addr:x} {n}", wait=wait_t)
        last_out = out
        got = bytearray()
        for ln in out.splitlines():
            m = re.match(r"^\s*>?\s*[0-9A-Fa-f]{6,8}:\s+((?:[0-9A-Fa-f]{2}\s+)+)", ln)
            if m:
                got.extend(bytes.fromhex(m.group(1)))
        if len(got) >= n:
            return bytes(got[:n])
        time.sleep(0.5)
    raise RuntimeError(f"Short read at ${addr:06x} (got {len(got)}/{n}):\n{last_out}")


def read_u16(h: Hatari, addr: int) -> int:
    return int.from_bytes(read_bytes(h, addr, 2), "big")


def read_cam(h: Hatari) -> tuple[int, int]:
    raw = read_bytes(h, 0x0BDFE8, 4)
    return int.from_bytes(raw[0:2], "big"), int.from_bytes(raw[2:4], "big")


def click_at(h: Hatari, a4: int, x: int, y: int, btn: str = "1", hold: float = 0.28, post: float = 0.65) -> None:
    write_u16(h, a4 - 0x5730, x)
    write_u16(h, a4 - 0x5732, y)
    time.sleep(0.35)
    h._xdo("windowactivate", "--sync", h.win)
    h._xdo("mousedown", btn)
    time.sleep(hold)
    h._xdo("mouseup", btn)
    time.sleep(post)


def turn_to(h: Hatari, a4: int, want_dir: int) -> None:
    for _ in range(4):
        if read_u16(h, a4 - 0x2BB6) == want_dir:
            return
        click_at(h, a4, 304, 135, post=0.55)
    assert read_u16(h, a4 - 0x2BB6) == want_dir, f"Failed to turn to dir={want_dir}"


def canvas_diff_pixels(p_a: Path, p_b: Path, cursor_xy: tuple[int, int] | None = None) -> tuple[int, tuple[int, int] | None]:
    im_a = Image.open(p_a).convert("RGB")
    im_b = Image.open(p_b).convert("RGB")
    cx, cy = cursor_xy if cursor_xy is not None else (-100, -100)
    diffs = 0
    first = None
    for y in range(12, 188):
        for x in range(0, 320):
            if cx - 1 <= x <= cx + 17 and cy - 1 <= y <= cy + 17:
                continue
            pa = im_a.getpixel((96 + x * 2, 58 + y * 2))
            pb = im_b.getpixel((96 + x * 2, 58 + y * 2))
            if pa != pb:
                diffs += 1
                if first is None:
                    first = (x, y)
    return diffs, first


def read_u32(h: Hatari, addr: int) -> int:
    return int.from_bytes(read_bytes(h, addr, 4), "big")


def write_u16(h: Hatari, addr: int, val: int) -> None:
    hi, lo = (val >> 8) & 0xFF, val & 0xFF
    h.debug(f"w ${addr:x} ${hi:02x} ${lo:02x}", wait=0.35)


def read_cstr(h: Hatari, addr: int, maxlen: int = 60) -> str:
    raw = read_bytes(h, addr, maxlen)
    return raw.split(b"\x00", 1)[0].decode("ascii", "replace")


def visited_bit(h: Hatari, lvl: int, x: int, y: int) -> bool:
    off = lvl * 128 + y * 4 + (x >> 3)
    b = read_bytes(h, 0x0C4000 + off, 1)[0]
    return bool(b & (1 << (x & 7)))


def pin_nibble(h: Hatari, lvl: int, x: int, y: int) -> int:
    off = lvl * 512 + y * 16 + (x >> 1)
    b = read_bytes(h, 0x0C6A00 + off, 1)[0]
    return (b >> 4) if (x & 1) else (b & 0x0F)


def enter_hoc(h: Hatari, tag: str, a4: int, save_title: bool = False) -> None:
    title_saved = False
    for _ in range(30):
        pl = read_u16(h, a4 - 0x2BB8)
        tk = read_u32(h, a4 - 0x2BC2)
        if pl < 14 and tk > 0:
            return
        if pl == 0x00FF:
            if save_title and not title_saved:
                time.sleep(1.0)
                p = DUMP_DIR / "phase5_title_ste.png"
                h.shot(str(p))
                print(f"  saved {p}", flush=True)
                title_saved = True
            h._xdo("windowactivate", "--sync", h.win)
            h.click(hold=0.35)
            time.sleep(0.3)
            h.rel(10, 0)
            time.sleep(0.2)
            h._xdo("windowactivate", "--sync", h.win)
            h.click(hold=0.35)
            time.sleep(2.5)
        else:
            time.sleep(1.0)
    pl = read_u16(h, a4 - 0x2BB8)
    tk = read_u32(h, a4 - 0x2BC2)
    raise AssertionError(f"{tag}: never entered Hall of Champions (L={pl}, tick={tk})")


def test_ste_features(h: Hatari, a4: int) -> None:
    print("  [features] walking Hall of Champions path to (7,9) HALK...", flush=True)
    for ch in HOC_WALK:
        h.keypress(KEY_MAP[ch])
        time.sleep(0.38)
    time.sleep(0.5)
    px = read_u16(h, a4 - 0x2BB2)
    py = read_u16(h, a4 - 0x2BB4)
    pl = read_u16(h, a4 - 0x2BB8)
    print(f"  [features] arrived L{pl} ({px},{py})", flush=True)
    assert (pl, px, py) == (0, 7, 9), f"Expected (0,7,9), got ({pl},{px},{py})"

    # Open map ('M')
    h.keypress(0x32)
    time.sleep(1.0)
    vbase = read_bytes(h, 0xFF8201, 3)
    assert vbase[0] == 0x0B and vbase[2] == 0x20, f"Expected $0B/$20, got {vbase.hex()}"
    ftr_ptr = read_u32(h, 0x0BDFF4)
    assert 0x0BE000 <= ftr_ptr <= 0x0C4000, f"Bad ftr_ptr=${ftr_ptr:06x}"

    # Level 0 is 19x19; VIEW_COLS=20, VIEW_ROWS=11 -> centered on (7,9): cam=(0, 4)
    cam_x = max(0, min(19 - 20, px - 10))
    cam_y = max(0, min(19 - 11, py - 5))
    def tile_center_xy(tx: int, ty: int) -> tuple[int, int]:
        return (tx - cam_x) * 16 + 8, 12 + (ty - cam_y) * 16 + 8

    # 1. Hover over (8,5) "HALL OF CHAMPIONS" wall sign
    mx, my = tile_center_xy(8, 5)
    write_u16(h, a4 - 0x5730, mx)
    write_u16(h, a4 - 0x5732, my)
    time.sleep(0.6)
    s_sign = read_cstr(h, ftr_ptr)
    print(f"  [hover 8,5] cam=({cam_x},{cam_y}) {s_sign!r}", flush=True)
    assert "HALL OF CHAMPIONS" in s_sign, f"Expected HALL OF CHAMPIONS, got {s_sign!r}"
    p_sign = DUMP_DIR / "phase4_hover_sign_ste.png"
    h.shot(str(p_sign))

    # Check non-blank footer bar text pixels (color 15 cream = (238,238,204))
    im = Image.open(p_sign).convert("RGB")
    bright = 0
    for y in range(190, 198):
        for x in range(4, 240):
            r, g, b = im.getpixel((96 + x * 2, 58 + y * 2))
            if r > 180 and g > 180:
                bright += 1
    print(f"  [footer pixels] bright cream pixels={bright}", flush=True)
    assert bright > 80, f"Bottom bar appears blank (bright={bright})"

    # 2. Hover over (7,8) HALK champion mirror wall
    mx, my = tile_center_xy(7, 8)
    write_u16(h, a4 - 0x5730, mx)
    write_u16(h, a4 - 0x5732, my)
    time.sleep(0.6)
    s_halk = read_cstr(h, ftr_ptr)
    print(f"  [hover 7,8] {s_halk!r}", flush=True)
    assert "HALK" in s_halk and "BARBARIAN" in s_halk, f"Expected HALK - THE BARBARIAN, got {s_halk!r}"
    assert "AAFK" not in s_halk and "/ M" not in s_halk, f"Mirror stat leak! {s_halk!r}"
    h.shot(str(DUMP_DIR / "phase4_hover_ste.png"))

    # 3. Right-click pin cycling on visited tile (7,9)
    mx, my = tile_center_xy(7, 9)
    write_u16(h, a4 - 0x5730, mx)
    write_u16(h, a4 - 0x5732, my)
    time.sleep(0.4)
    assert pin_nibble(h, 0, 7, 9) == 0
    h._xdo("mousedown", "3"); time.sleep(0.25); h._xdo("mouseup", "3"); time.sleep(0.5)
    p1 = pin_nibble(h, 0, 7, 9)
    s_p1 = read_cstr(h, ftr_ptr)
    print(f"  [pin click 1] nibble={p1} ftr={s_p1!r}", flush=True)
    assert p1 == 1 and "[?]" in s_p1, f"Pin 1 failed: nibble={p1} ftr={s_p1!r}"

    h._xdo("mousedown", "3"); time.sleep(0.25); h._xdo("mouseup", "3"); time.sleep(0.5)
    p2 = pin_nibble(h, 0, 7, 9)
    s_p2 = read_cstr(h, ftr_ptr)
    print(f"  [pin click 2] nibble={p2} ftr={s_p2!r}", flush=True)
    assert p2 == 2 and "[KEY]" in s_p2, f"Pin 2 failed: nibble={p2} ftr={s_p2!r}"

    # Also pin adjacent visited tile (8,9) twice so the gold [K] badge is clearly visible beside the arrow!
    mx, my = tile_center_xy(8, 9)
    write_u16(h, a4 - 0x5730, mx)
    write_u16(h, a4 - 0x5732, my)
    time.sleep(0.35)
    h._xdo("mousedown", "3"); time.sleep(0.2); h._xdo("mouseup", "3"); time.sleep(0.35)
    h._xdo("mousedown", "3"); time.sleep(0.2); h._xdo("mouseup", "3"); time.sleep(0.45)
    h.shot(str(DUMP_DIR / "phase4_pins_ste.png"))

    # 3b. Sub-pixel smooth drag pan test on Level 0 (cam_px=0, cam_py=64)
    mx_s, my_s = tile_center_xy(8, 5)
    write_u16(h, a4 - 0x5730, mx_s)
    write_u16(h, a4 - 0x5732, my_s)
    time.sleep(0.4)
    s_drag0 = read_cstr(h, ftr_ptr)
    cpx0, cpy0 = read_cam(h)
    assert "(08,05)" in s_drag0 and cpy0 == 64, f"Unexpected pre-drag state: {s_drag0!r} cam=({cpx0},{cpy0})"

    # Grab inside canvas and drag gently downward so 0 < cam_py < 64 with mid-tile offset (cam_py & 15 != 0)
    h._xdo("mousedown", "1")
    time.sleep(0.25)
    cpx_m, cpy_m = cpx0, cpy0
    for _ in range(8):
        h.rel(0, 12)
        time.sleep(0.25)
        cpx_m, cpy_m = read_cam(h)
        if 0 < cpy_m < 64 and (cpy_m & 15) != 0:
            break
    time.sleep(0.2)
    cpx_m, cpy_m = read_cam(h)
    p_smooth = DUMP_DIR / "phase6_smooth_ste.png"
    h.shot(str(p_smooth))
    h._xdo("mouseup", "1")
    time.sleep(0.4)
    print(f"  [smooth drag L0] ({cpx0},{cpy0}) -> ({cpx_m},{cpy_m}) (sub_y={cpy_m & 15})", flush=True)
    assert 0 < cpy_m < 64 and (cpy_m & 15) != 0, (
        f"Sub-pixel drag did not reach mid-tile offset: cam=({cpx_m},{cpy_m})"
    )

    # Verify hover-inspect still decodes (08,05) HALL OF CHAMPIONS at pixel-shifted Y
    my_shifted = 12 + (5 * 16 + 8) - cpy_m
    write_u16(h, a4 - 0x5730, mx_s)
    write_u16(h, a4 - 0x5732, my_shifted)
    time.sleep(0.45)
    s_shifted = read_cstr(h, ftr_ptr)
    print(f"  [shifted hover] y={my_shifted} -> {s_shifted!r}", flush=True)
    assert "(08,05)" in s_shifted and "HALL OF CHAMPIONS" in s_shifted, (
        f"Pixel-shifted hover mismatch at y={my_shifted}: {s_shifted!r}"
    )

    # Smooth keyboard glide: 'C' glides back to 64, Down arrow glides to 80
    h.keypress(0x2E)  # 'C'
    time.sleep(1.5)
    cpx_c, cpy_c = read_cam(h)
    print(f"  [glide C] cam=({cpx_c},{cpy_c})", flush=True)
    assert (cpx_c, cpy_c) == (0, 64), f"Expected glide 'C' -> (0,64), got ({cpx_c},{cpy_c})"

    h.keypress(0x50)  # Down arrow (+16 target_py)
    time.sleep(0.10)
    _, cpy_mid = read_cam(h)
    time.sleep(1.4)
    cpx_d, cpy_d = read_cam(h)
    print(f"  [glide Down] mid={cpy_mid} final=({cpx_d},{cpy_d})", flush=True)
    assert (cpx_d, cpy_d) == (0, 80), f"Expected glide Down -> (0,80), got ({cpx_d},{cpy_d})"

    # 4. Pitch-blackness gating test: close map, force darkness=5, step West to (6,9)
    h.keypress(0x32)
    time.sleep(0.8)
    assert not visited_bit(h, 0, 6, 9), "(6,9) was unexpectedly already visited!"
    write_u16(h, a4 - 0x2BAE, 5)
    time.sleep(0.3)
    h.keypress(0x4B)  # facing South, Left=East (+X), Right=West (-X) -> use 0x4D!
    time.sleep(0.6)
    px2, py2 = read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4)
    if (px2, py2) != (6, 9):
        h.keypress(0x4D); time.sleep(0.5)
        h.keypress(0x4D); time.sleep(0.5)
        px2, py2 = read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4)
    print(f"  [dark step] party now ({px2},{py2}) dark={read_u16(h, a4 - 0x2BAE)} visited(6,9)={visited_bit(h,0,6,9)}", flush=True)
    assert (px2, py2) == (6, 9) and not visited_bit(h, 0, 6, 9), (
        f"Pitch-blackness gating failed! pos=({px2},{py2}) visited={visited_bit(h,0,6,9)}"
    )
    h.keypress(0x32); time.sleep(0.8)
    h.shot(str(DUMP_DIR / "phase4_dark_ste.png"))
    # Restore darkness and close map
    write_u16(h, a4 - 0x2BAE, 0)
    h.keypress(0x32); time.sleep(0.8)
    h.shot(str(DUMP_DIR / "phase2_restored_ste.png"))

    # 5. Level 1 (32x32) Horizontal + Diagonal Blitter FXSR/SKEW shear verification
    print("  [blitter L1] resurrecting HALK & descending stairs (3,15) -> Level 1...", flush=True)
    h.keypress(0x4B); time.sleep(0.55)  # back East to (7,9)
    assert (read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4)) == (7, 9)
    turn_to(h, a4, 0)  # face North toward HALK's mirror (7,8)
    click_at(h, a4, 112, 85, post=0.7)
    click_at(h, a4, 131, 114, post=0.8)
    turn_to(h, a4, 3)  # face West
    h.keypress(0x48); time.sleep(1.2)   # step onto (6,9) pad and wait for door (5,9) to open
    assert (read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4)) == (6, 9), (
        f"Expected (6,9), got ({read_u16(h,a4-0x2BB2)},{read_u16(h,a4-0x2BB4)})"
    )
    # Wait for door (5,9) to finish opening if needed, then step through to (4,9)
    col_ptrs = read_u32(h, a4 - 0x28B4)
    col5 = read_u32(h, col_ptrs + 5 * 4)
    for _ in range(10):
        t59 = read_bytes(h, col5 + 9, 1)[0]
        if (t59 & 7) == 0:
            break
        time.sleep(0.3)
    print(f"  [blitter L1] door (5,9)=0x{t59:02x}", flush=True)
    for _ in range(2):   # (6,9) -> (5,9) -> (4,9)
        h.keypress(0x48); time.sleep(0.6)
    assert (read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4)) == (4, 9), (
        f"Expected (4,9), got ({read_u16(h,a4-0x2BB2)},{read_u16(h,a4-0x2BB4)})"
    )
    turn_to(h, a4, 2)  # face South
    for _ in range(6):   # (4,9) -> (4,15)
        h.keypress(0x48); time.sleep(0.55)
    assert (read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4)) == (4, 15), (
        f"Expected (4,15), got ({read_u16(h,a4-0x2BB2)},{read_u16(h,a4-0x2BB4)})"
    )
    turn_to(h, a4, 3)  # face West toward stairs (3,15)
    h.keypress(0x48); time.sleep(1.2)
    pl1 = read_u16(h, a4 - 0x2BB8)
    px1, py1 = read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4)
    print(f"  [blitter L1] arrived L{pl1} ({px1},{py1})", flush=True)
    assert pl1 == 1, f"Expected to descend to Level 1, got L{pl1} ({px1},{py1})"

    # Clear darkness on Level 1 so real walls, stairs & arrow are mapped and tested across all 4 bitplanes!
    write_u16(h, a4 - 0x2BAE, 0)
    time.sleep(0.5)
    # Step down one tile if possible for a richer brick/floor/arrow pattern
    h.keypress(0x48); time.sleep(0.55)
    write_u16(h, a4 - 0x2BAE, 0)
    time.sleep(0.4)

    # Open map on Level 1 (32x32, max_px=192, max_py=336) and test dx>0, dx<0, diag+ & diag-
    h.keypress(0x32); time.sleep(0.9)
    l1_cases = [
        ("dx_pos_from_0",   (-14,  0)),   # sub_x==0 -> sub_x>0 (dx > 0 ascending FXSR)
        ("dx_pos_sub",      (-14,  0)),   # sub_x>0  -> sub_x>0 (dx > 0)
        ("dx_neg_sub",      ( 14,  0)),   # sub_x>0  -> sub_x>0 (dx < 0 descending FXSR)
        ("diag_pos",        (-14, -12)),  # dx > 0, dy > 0
        ("diag_neg",        ( 14,  12)),  # dx < 0, dy < 0
    ]
    tmp_scr = DUMP_DIR / "_l1_scroll_tmp.png"
    tmp_ref = DUMP_DIR / "_l1_ref_tmp.png"
    saved_diag = False
    for label, (rx, ry) in l1_cases:
        c0 = read_cam(h)
        write_u16(h, a4 - 0x5730, 160)
        write_u16(h, a4 - 0x5732, 100)
        time.sleep(0.35)
        h._xdo("mousedown", "1")
        try:
            time.sleep(0.35)
            h.rel(rx, ry)
            time.sleep(0.45)
            c1 = read_cam(h)
            if c1 == c0:
                h.rel(rx, ry)
                time.sleep(0.45)
                c1 = read_cam(h)
            mx_c, my_c = read_u16(h, a4 - 0x5730), read_u16(h, a4 - 0x5732)
            h.shot(str(tmp_scr))
            if label == "diag_pos" and not saved_diag:
                h.shot(str(DUMP_DIR / "phase6_blitter_hscroll_ste.png"))
                saved_diag = True
        finally:
            h._xdo("mouseup", "1")
        # Wait >6 ticks so live_refresh_cnt triggers map_render_full at the EXACT same (cam_px, cam_py)
        time.sleep(2.4)
        c2 = read_cam(h)
        h.shot(str(tmp_ref))
        diffs, first = canvas_diff_pixels(tmp_scr, tmp_ref, (mx_c, my_c))
        print(f"  [blitter {label}] cam {c0} -> {c1} (ref {c2}) diffs={diffs} first={first}", flush=True)
        assert c1 == c2 and c1 != c0, f"{label}: camera mismatch or did not move ({c0}->{c1}, ref {c2})"
        assert diffs == 0, f"{label}: Blitter shear/diff detected ({diffs} px, first={first})!"
    for tp in (tmp_scr, tmp_ref):
        tp.unlink(missing_ok=True)
    # Close map cleanly
    h.keypress(0x32); time.sleep(0.8)
    print("  [features] ALL Phase 3, 4 & 6 STE assertions PASSED!", flush=True)


def test_machine(tag: str, machine: str, mem_kb: int, extra: list[str],
                 save_shots: bool = False, expect_base: int | None = None,
                 run_features: bool = False, expect_blitter: int = 1) -> None:
    print(f"\n=== VERIFYING {tag} ({machine}, {mem_kb} KB) ===", flush=True)
    dmmap_bin = (BUILD_HD / "FILES" / "DMMAP.BIN").read_bytes()
    opts = list(extra) + ["--debug-except", "none"]
    if machine == "tt":
        opts += ["--mmu", "true", "--fast-boot", "no"]
    elif machine == "megaste":
        opts += ["--fast-boot", "no"]
    else:
        opts += ["--fast-boot", "yes"]

    h = Hatari(
        game_dir=BUILD_HD,
        snapshot=None,
        machine=machine,
        memsize_kb=mem_kb,
        sound=True,
        extra=opts,
    )
    try:
        # Clean boot wait with NO early debugger calls on TT/Falcon/MegaSTE
        if machine == "tt":
            time.sleep(24)
            h.keypress(57); time.sleep(8)
            h.keypress(57); time.sleep(20)
        elif machine == "falcon":
            time.sleep(16)
            h.keypress(57); time.sleep(6)
            h.keypress(57); time.sleep(14)
        elif machine == "megaste":
            time.sleep(24)
            h.keypress(57); time.sleep(8)
            h.keypress(57); time.sleep(20)
        elif machine == "st":
            time.sleep(12)
            h.keypress(57); time.sleep(6)
            h.keypress(57); time.sleep(14)
        else:
            time.sleep(8)
            h.keypress(57); time.sleep(6)
            h.keypress(57); time.sleep(12)

        magic = b"\x00\x00\x00\x00"
        for i in range(15):
            try:
                magic = read_bytes(h, 0x0BDFF8, 4)
            except RuntimeError:
                time.sleep(3.0)
                continue
            if magic in (b"DMMP", b"DMMF"):
                break
            if i in (2, 5, 8):
                h.keypress(57)
            time.sleep(2.0)
        dm_base = read_u32(h, 0x0BDFFC)
        has_blt = read_u16(h, 0x0BDFEC)
        code_head = read_bytes(h, 0x0BE000, 16)
        print(f"  magic={magic!r} dm_base=${dm_base:06x} blitter={has_blt} head={code_head.hex()}", flush=True)
        assert magic == b"DMMP", f"{tag}: expected magic b'DMMP', got {magic!r}"
        assert has_blt == expect_blitter, f"{tag}: expected BLITTER_SAVE={expect_blitter}, got {has_blt}"
        if expect_base is not None:
            assert dm_base == expect_base, f"{tag}: expected dm_base=${expect_base:06x}, got ${dm_base:06x}"
        assert code_head == dmmap_bin[:16], (
            f"{tag}: payload at $0BE000 corrupted! got {code_head.hex()}, exp {dmmap_bin[:16].hex()}"
        )

        a4 = read_u32(h, dm_base + 0x0B0C)
        print(f"  live A4=${a4:06x}", flush=True)
        assert 0x020000 <= a4 <= 0x050000, f"{tag}: unexpected A4=${a4:06x}"

        enter_hoc(h, tag, a4, save_title=run_features)

        if run_features:
            test_ste_features(h, a4)
            # Also confirm real-time tick while open below by quick re-open
        else:
            for sc in (0x48, 0x48, 0x49):
                h.keypress(sc); time.sleep(0.55)

        px, py, pl = read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4), read_u16(h, a4 - 0x2BB8)
        t_before = read_u32(h, a4 - 0x2BC2)
        print(f"  party: L{pl} ({px},{py}) tick_before={t_before}", flush=True)

        h.keypress(0x32)
        time.sleep(1.2)
        vbase = read_bytes(h, 0xFF8201, 3)
        col0 = read_u16(h, 0xFF8240)
        t_open1 = read_u32(h, a4 - 0x2BC2)
        print(f"  map OPEN: $ff8201..03={vbase.hex()} col0=${col0:04x} tick1={t_open1}", flush=True)
        assert vbase[0] == 0x0B and vbase[2] == 0x20, f"{tag}: expected $0B/$20, got {vbase.hex()}"
        assert (col0 & 0x0777) == 0x0653, f"{tag}: expected $0653, got ${col0:04x}"

        if save_shots and not run_features:
            p = DUMP_DIR / f"phase2_map_{tag}.png"
            h.shot(str(p))
            print(f"  saved {p}", flush=True)

        time.sleep(2.2)
        t_open2 = read_u32(h, a4 - 0x2BC2)
        print(f"  tick2={t_open2} (delta={t_open2 - t_open1})", flush=True)
        assert t_open2 > t_open1, f"{tag}: game_tick did NOT advance ({t_open1} -> {t_open2})"

        h.keypress(0x32)
        time.sleep(1.0)
        vbase_after = read_bytes(h, 0xFF8201, 3)
        print(f"  map CLOSED: $ff8201..03={vbase_after.hex()}", flush=True)
        assert vbase_after[0] == 0x07 and vbase_after[2] == 0x80, f"{tag}: expected $07/$80, got {vbase_after.hex()}"
        print(f"  [PASS] {tag}", flush=True)
    finally:
        h.close()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--machines", default="st,ste,ste4,megaste,tt,falcon")
    ap.add_argument("--no-features", action="store_true")
    args = ap.parse_args()

    matrix = {
        "st":      ("st",      "st",      1024, [], True,  None,     False, 0),
        "ste":     ("ste",     "ste",     1024, [], True,  0x00AA52, not args.no_features, 1),
        "ste4":    ("ste4",    "ste",     4096, [], False, 0x00AA52, False, 1),
        "megaste": ("megaste", "megaste", 2048, [], False, 0x00AAD6, False, 1),
        "tt":      ("tt",      "tt",      4096, [], True,  0x00AA52, False, 0),
        "falcon":  ("falcon",  "falcon",  4096, [], True,  0x00AA5E, False, 1),
    }
    for key in [k.strip() for k in args.machines.split(",") if k.strip()]:
        test_machine(*matrix[key])


if __name__ == "__main__":
    main()
