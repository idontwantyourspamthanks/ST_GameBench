#!/usr/bin/env python3
"""Mission 3 (Woods, Bridge & Cave) vertical slice check for Double Dragon Arcade (native 68k Atari STE).

Verifies:
  1. Real Mission 2 Clear -> Mission 3 live asset streaming transition (Mfree M2, load M3, Song 5 Woods & Cave theme).
  2. Mission 3 horizontal scrolling & FPS (idle + scroll) + 6-frame stability burst (zero flash).
  3. Broken wooden bridge gap (1018..1046): jump across safely, grounded walk-in pit fall decrements life & respawns,
     enemy pit KO in gap, and boulder pickup/throw (WPN_BOULDER=7) damaging enemy.
  4. Wave 2 Twin Abobo ambush: Green Abobo (ETYPE_ABOBO_GRN=7, SPR_REMAP_GABOBO) vs Bald Tan Abobo (ETYPE_ABOBO=3),
     asserting distinct green skin pixels in capture.
  5. Steel suspension bridge (2058..2556): enemy pit KO off south edge (y >= 344) + 2P Jimmy drop-in at valid bridge Y
     + 2P friendly fire.
  6. Red/rock cliff climb at M3_LAD_X=2504 toward upper cave ledge.
  7. Wave 4 Cave Entrance Boss (ETYPE_ABOBO_GRN + ETYPE_JEFF, Boss Theme Song 3) -> "MISSION 3 CLEAR!" (Song 2).
  8. Side-by-side [MAME Arcade Reference | Atari STE Capture] contact sheet (m3_mame_vs_ste.png).
"""
from __future__ import annotations

import contextlib
import json
import os
import struct
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(os.environ["GB_ROOT"])
OUT = Path(os.environ["GB_OUT"])
DEPS = json.loads(os.environ["GB_DEPS"])
GAME = Path(DEPS["build"]) / "game"

sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / "games" / "0-abandoned" / "double-dragon" / "tools"))
from stharness import Hatari, TOS  # noqa: E402
from media_checks import analyze_frame_sequence, make_comparison_sheet  # noqa: E402
import extract_arcade_gfx as eag  # noqa: E402

DBG_MAGIC = b"DDARDBG0"
DBG_SIZE = 58
MAME_ZIP = ROOT / "games" / "0-abandoned" / "double-dragon" / "alt" / "mame" / "ddragon.zip"

MODE_TITLE, MODE_PLAY, MODE_CLEAR, MODE_GAMEOVER, MODE_INTRO = 0, 1, 2, 3, 4
ETYPE_WILLIAMS, ETYPE_ROPER, ETYPE_LINDA, ETYPE_ABOBO = 0, 1, 2, 3
ETYPE_ROPER_BLK, ETYPE_ABOBO_BLK, ETYPE_JEFF, ETYPE_ABOBO_GRN = 4, 5, 6, 7
WPN_BOULDER = 7


def parse_prg_symbols(prg_path: Path) -> dict[str, int]:
    data = prg_path.read_bytes()
    assert struct.unpack(">H", data[:2])[0] == 0x601A
    tlen, dlen, _blen, slen = struct.unpack(">IIII", data[2:18])
    raw = data[28 + tlen + dlen : 28 + tlen + dlen + slen]
    syms: dict[str, int] = {}
    i = 0
    while i + 14 <= len(raw):
        name_b = raw[i : i + 8]
        stype = struct.unpack(">H", raw[i + 8 : i + 10])[0]
        val = struct.unpack(">I", raw[i + 10 : i + 14])[0]
        i += 14
        if stype & 0x0048:
            name_b += raw[i : i + 14]
            i += 14
        name = name_b.split(b"\x00", 1)[0].decode("ascii", errors="ignore")
        if not name:
            continue
        seg = stype & 0x0700
        if seg == 0x0100:
            val += tlen + dlen
        elif seg == 0x0400:
            val += tlen
        syms[name] = val
    return syms


def dump_bytes(h: Hatari, addr: int, size: int, wait: float = 0.25) -> bytes:
    with tempfile.NamedTemporaryFile(suffix=".bin", delete=False) as tf:
        p = Path(tf.name)
    try:
        h.debug(f"savebin {p} {addr:#x} {size:#x}", wait=wait)
        deadline = time.monotonic() + 3.0
        while time.monotonic() < deadline:
            if p.exists() and p.stat().st_size == size:
                return p.read_bytes()
            time.sleep(0.05)
        return p.read_bytes() if p.exists() else b""
    finally:
        p.unlink(missing_ok=True)


def write_b(h: Hatari, addr: int, val: int) -> None:
    h.debug(f"w {addr:#x} {val & 0xff:#x}", wait=0.05)


def write_w(h: Hatari, addr: int, val: int) -> None:
    u = val & 0xFFFF
    h.debug(f"w {addr:#x} {(u >> 8) & 0xff:#x} {u & 0xff:#x}", wait=0.06)


def read_w(h: Hatari, addr: int, signed: bool = True) -> int:
    raw = dump_bytes(h, addr, 2, wait=0.10)
    assert len(raw) == 2, f"Short read_w @ {addr:#x}"
    return struct.unpack(">h" if signed else ">H", raw)[0]


def check_tos_crash(h: Hatari, bd: int, syms: dict[str, int], label: str = "") -> None:
    """Detect TOS 1.62 post-mortem crash dump at $000380 (proc_lives == $12345678)."""
    raw = dump_bytes(h, 0x000380, 128, wait=0.10)
    if len(raw) < 72:
        return
    proc_lives = struct.unpack(">I", raw[0:4])[0]
    if proc_lives != 0x12345678:
        return
    dregs = struct.unpack(">8I", raw[4:36])
    aregs = struct.unpack(">8I", raw[36:68])
    exc_vec = raw[68]
    sym_list = sorted(
        (v, k)
        for k, v in syms.items()
        if v < 0x10000
        and not k.startswith(
            (
                "HW_", "BLT_", "MFP_", "DMA_", "SPR_", "SFX_", "EST_", "PST_",
                "WPN_", "ETYPE_", "EATK_", "MODE_", "BANNER_", "DIR_", "BTN_",
            )
        )
    )

    def resolve(addr: int) -> str:
        rel = addr - bd
        if 0 <= rel < 0x10000 and sym_list:
            best_v, best_k = 0, "?"
            for v, k in sym_list:
                if v <= rel:
                    best_v, best_k = v, k
                else:
                    break
            return f"{best_k}+{rel - best_v:#x} (rel {rel:#x})"
        return f"abs {addr:#x}"

    stk_words = struct.unpack(">14H", raw[72:100])
    print(f"=== TOS CRASH DETECTED ({label}) ===")
    print(f"  exc_vec = {exc_vec} ({exc_vec:#x})  base(bd) = {bd:#x}")
    print("  D0-D7:", " ".join(f"{r:#010x}" for r in dregs))
    print("  A0-A7:", " ".join(f"{r:#010x}" for r in aregs))
    print("  proc_stk words:", " ".join(f"{w:04x}" for w in stk_words))
    for off in (0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24):
        cand = struct.unpack(">I", raw[72 + off : 76 + off])[0]
        if bd <= cand < bd + 0xB800:
            print(f"  stk+{off:#x} -> {resolve(cand)}")
    raise AssertionError(f"TOS crash dump (exc_vec={exc_vec}) during {label}!")


@contextlib.contextmanager
def paused(h: Hatari, S):
    """Pause game loop around multi-word memory writes so simulation never reads half-written structs."""
    write_w(h, S("game_paused"), 1)
    time.sleep(0.06)
    try:
        yield
    finally:
        write_w(h, S("game_paused"), 0)


def read_dbg(h: Hatari, addr: int, wait: float = 0.12) -> dict:
    raw = dump_bytes(h, addr, DBG_SIZE, wait=wait)
    assert len(raw) == DBG_SIZE and raw[:8] == DBG_MAGIC, f"Bad DDARDBG0 @ {addr:#x}: len={len(raw)}"
    (
        frame_cnt, vbl_cnt, mode, cam_x, cam_y, wave, wall_brk,
        p1_x, p1_y, p1_z, p1_hp, p1_st, p1_fac, p1_score,
        enemy_cnt, e0_x, e0_y, e0_hp, e0_st,
        dma_run, dma_song, sfx_cnt,
    ) = struct.unpack(">IIhhhhhhhhhhhIhhhhhhhh", raw[8:58])
    return {
        "frame_cnt": frame_cnt, "vbl_cnt": vbl_cnt, "mode": mode,
        "cam_x": cam_x, "cam_y": cam_y, "wave": wave, "wall_brk": wall_brk,
        "p1_x": p1_x, "p1_y": p1_y, "p1_z": p1_z, "p1_hp": p1_hp,
        "p1_st": p1_st, "p1_fac": p1_fac, "p1_score": p1_score,
        "enemy_cnt": enemy_cnt, "e0_x": e0_x, "e0_y": e0_y,
        "e0_hp": e0_hp, "e0_st": e0_st,
        "dma_run": dma_run, "dma_song": dma_song, "sfx_cnt": sfx_cnt,
    }


def locate_dbg_block(h: Hatari, timeout: float = 45.0) -> int:
    start, length = 0x008000, 0x058000
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        mem = dump_bytes(h, start, length, wait=0.4)
        idx = mem.find(DBG_MAGIC)
        if idx >= 0:
            return start + idx
        time.sleep(0.5)
    raise RuntimeError("Could not locate DDARDBG0 magic")


def key_down(h: Hatari, k: str) -> None:
    h._xdo("keydown", k)


def key_up(h: Hatari, k: str) -> None:
    h._xdo("keyup", k)


def tap(h: Hatari, k: str, hold: float = 0.14) -> None:
    key_down(h, k)
    time.sleep(hold)
    key_up(h, k)


def wait_frames(h: Hatari, dbg_addr: int, n: int = 8, timeout: float = 4.0) -> dict:
    d0 = read_dbg(h, dbg_addr)
    dl = time.monotonic() + timeout
    while time.monotonic() < dl:
        d = read_dbg(h, dbg_addr, wait=0.06)
        if d["frame_cnt"] - d0["frame_cnt"] >= n:
            return d
        time.sleep(0.05)
    return read_dbg(h, dbg_addr)


def render_m3_mame_canvas() -> list[list[tuple[int, int, int]]]:
    rom = eag.MameRom(MAME_ZIP)
    r1 = rom.rom1
    m3_lut = r1[0x6C42:0x6C66]
    cols_r2 = [r1[0x6A62 + 2 * 28 + c] for c in range(9, 21)]
    m3_top = [m3_lut[v & 0x1F] for v in cols_r2]
    m3_bot = [m3_lut[(v & 0x1F) - 1] for v in cols_r2]
    tc = eag.render_mame_canvas(rom, m3_top, preset_idx=7)
    bc = eag.render_mame_canvas(rom, m3_bot, preset_idx=7)
    full = tc + bc  # 512 x 3072
    return full[112:480]  # 368 x 3072


def crop_ste_playfield(png_path: Path):
    from PIL import Image
    im = Image.open(png_path).convert("RGB")
    return im.crop((96, 58, 96 + 640, 58 + 400)).resize((320, 200), Image.NEAREST)


def build_contact_sheet(pairs: list[tuple[str, int, int, Path]], out_path: Path) -> None:
    """Build vertical stack of side-by-side [MAME reference | STe capture] rows."""
    from PIL import Image
    m3_rgb = render_m3_mame_canvas()
    sheet_pairs: list[tuple[str, Image.Image, Image.Image]] = []
    for label, cx, cy, ste_path in pairs:
        ref = Image.new("RGB", (320, 200))
        px = ref.load()
        for y in range(200):
            wy = max(0, min(367, cy + y))
            src_row = m3_rgb[wy]
            for x in range(320):
                wx = max(0, min(3071, cx + x))
                px[x, y] = src_row[wx]
        ste = crop_ste_playfield(ste_path)
        sheet_pairs.append((f"{label}  [MAME ref | STe ({cx},{cy})]", ref, ste))
    make_comparison_sheet(sheet_pairs, out_path)


def count_green_skin_pixels(png_path: Path, box: tuple[int, int, int, int]) -> int:
    """Count vividly green pixels (g > r + 20 and g > 80) in 320x200 playfield box (x0, y0, x1, y1)."""
    im = crop_ste_playfield(png_path)
    px = im.load()
    x0, y0, x1, y1 = box
    cnt = 0
    for y in range(max(0, y0), min(200, y1)):
        for x in range(max(0, x0), min(320, x1)):
            r, g, b = px[x, y]
            if g > r + 20 and g > 80:
                cnt += 1
    return cnt


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    syms = parse_prg_symbols(GAME / "DDARCADE.PRG")
    req = [
        "dbg_block", "cur_mission", "game_mode", "banner_type", "banner_timer",
        "mission_time", "clear_tally_done", "end_timer", "cam_x", "cam_y",
        "wave_idx", "wave_active", "p1_x", "p1_y", "p1_z", "p1_hp", "p1_state",
        "p1_weapon", "p1_on_ledge", "p1_score", "p1_invuln", "p1_lives", "p2_active",
        "p2_x", "p2_y", "p2_hp", "p2_invuln", "weapons", "enemies",
        "game_paused", "hitstop_frames", "credits", "hud_dirty_flag",
    ]
    for k in req:
        assert k in syms, f"Missing PRG symbol: {k}"

    h = Hatari(
        game_dir=GAME,
        snapshot=None,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        autorun="C:\\DDARCADE.PRG",
        sound=50066,
    )
    metrics: dict = {}
    try:
        dbg_addr = locate_dbg_block(h, timeout=45.0)
        bd = dbg_addr - syms["dbg_block"]

        def S(name: str) -> int:
            return bd + syms[name]

        e0 = S("enemies")
        e1 = S("enemies") + 48
        w0 = S("weapons")

        time.sleep(0.8)
        t0 = read_dbg(h, dbg_addr)
        assert t0["mode"] == MODE_TITLE, f"Expected MODE_TITLE, got {t0['mode']}"

        # 1. Start game -> Mission 1 -> M1 Clear -> Mission 2 -> M2 Clear -> LIVE Mission 3 streaming transition!
        tap(h, "space", hold=0.18)
        dl = time.monotonic() + 8.0
        while time.monotonic() < dl:
            d = read_dbg(h, dbg_addr)
            if d["mode"] in (MODE_INTRO, MODE_PLAY):
                break
            tap(h, "space", hold=0.14)
            time.sleep(0.15)
        time.sleep(0.25)
        if read_dbg(h, dbg_addr)["mode"] == MODE_INTRO:
            tap(h, "space", hold=0.18)
            dl = time.monotonic() + 5.0
            while time.monotonic() < dl:
                if read_dbg(h, dbg_addr)["mode"] == MODE_PLAY:
                    break
                tap(h, "space", hold=0.14)
                time.sleep(0.15)
        assert read_dbg(h, dbg_addr)["mode"] == MODE_PLAY
        assert read_w(h, S("cur_mission")) == 0

        # M1 Clear -> Mission 2
        with paused(h, S):
            write_w(h, S("game_mode"), MODE_CLEAR)
            write_w(h, S("banner_type"), 2)
            write_w(h, S("mission_time"), 0)
            write_w(h, S("clear_tally_done"), 1)
            write_w(h, S("end_timer"), 40)
        time.sleep(0.15)
        tap(h, "space", hold=0.18)
        dl = time.monotonic() + 12.0
        m2_ok = False
        while time.monotonic() < dl:
            check_tos_crash(h, bd, syms, "m1_to_m2")
            if read_w(h, S("cur_mission")) == 1 and read_dbg(h, dbg_addr, wait=0.10)["mode"] == MODE_PLAY:
                m2_ok = True
                break
            time.sleep(0.15)
        assert m2_ok, "Failed M1->M2 streaming before M2->M3 test!"

        # M2 Clear -> LIVE Mission 3 streaming (Mfree M2, load M3, Song 5)!
        with paused(h, S):
            write_w(h, S("game_mode"), MODE_CLEAR)
            write_w(h, S("banner_type"), 2)
            write_w(h, S("mission_time"), 0)
            write_w(h, S("clear_tally_done"), 1)
            write_w(h, S("end_timer"), 40)
        time.sleep(0.15)
        tap(h, "space", hold=0.18)
        dl = time.monotonic() + 12.0
        m3_ok = False
        while time.monotonic() < dl:
            check_tos_crash(h, bd, syms, "m2_to_m3")
            cm = read_w(h, S("cur_mission"))
            d = read_dbg(h, dbg_addr, wait=0.10)
            if cm == 2 and d["mode"] == MODE_PLAY and d["dma_song"] == 5:
                m3_ok = True
                break
            time.sleep(0.15)
        check_tos_crash(h, bd, syms, "m2_to_m3_done")
        d_m3 = read_dbg(h, dbg_addr)
        metrics["m2_to_m3_transition"] = {
            "ok": m3_ok,
            "cur_mission": read_w(h, S("cur_mission")),
            "song": d_m3["dma_song"],
            "cam_x": d_m3["cam_x"],
            "cam_y": d_m3["cam_y"],
            "p1_x": d_m3["p1_x"],
            "p1_y": d_m3["p1_y"],
        }
        print(f"M2->M3 TRANSITION: {metrics['m2_to_m3_transition']}")
        assert m3_ok, f"M2->M3 transition failed: {metrics['m2_to_m3_transition']}"
        assert d_m3["cam_x"] == 0 and 90 <= d_m3["cam_y"] <= 120, f"Unexpected M3 initial cam: ({d_m3['cam_x']},{d_m3['cam_y']})"
        assert d_m3["p1_x"] == 80 and d_m3["p1_y"] == 228, f"Unexpected M3 initial p1: ({d_m3['p1_x']},{d_m3['p1_y']})"

        # Wait for MISSION 3 banner to clear, measure idle FPS & capture 01_m3_woods_start.png
        dl = time.monotonic() + 3.5
        while time.monotonic() < dl:
            if read_w(h, S("banner_timer")) == 0:
                break
            time.sleep(0.12)

        f0 = read_dbg(h, dbg_addr)
        time.sleep(1.5)
        f1 = read_dbg(h, dbg_addr)
        fps_idle = round(50.0 * (f1["frame_cnt"] - f0["frame_cnt"]) / max(1, f1["vbl_cnt"] - f0["vbl_cnt"]), 2)
        metrics["fps_idle"] = fps_idle
        shot_01 = OUT / "01_m3_woods_start.png"
        h.shot(str(shot_01))
        m3_c1 = (f1["cam_x"], f1["cam_y"])
        print(f"M3 WOODS START: cam={m3_c1} p1=({f1['p1_x']},{f1['p1_y']}) fps_idle={fps_idle}")

        # 2. Horizontal scroll FPS + 6-frame stability burst!
        with paused(h, S):
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 1)
            write_w(h, S("cam_x"), 180)
            write_w(h, S("cam_y"), 96)
            write_w(h, S("p1_x"), 310)
            write_w(h, S("p1_y"), 232)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_on_ledge"), 0)
        wait_frames(h, dbg_addr, 6)
        check_tos_crash(h, bd, syms, "step2_scroll_setup")

        burst_paths: list[Path] = []
        s0 = read_dbg(h, dbg_addr)
        key_down(h, "Right")
        try:
            time.sleep(0.10)
            for bi in range(1, 7):
                bp = OUT / f"m3_scroll_burst-{bi}.png"
                h.shot(str(bp))
                burst_paths.append(bp)
                time.sleep(0.08)
            time.sleep(0.90)
        finally:
            key_up(h, "Right")
        check_tos_crash(h, bd, syms, "step2_scroll")
        s1 = read_dbg(h, dbg_addr)
        fps_scroll = round(50.0 * (s1["frame_cnt"] - s0["frame_cnt"]) / max(1, s1["vbl_cnt"] - s0["vbl_cnt"]), 2)
        metrics["fps_scroll"] = fps_scroll
        metrics["scroll_dx"] = s1["cam_x"] - s0["cam_x"]
        metrics["scroll_dy"] = s1["cam_y"] - s0["cam_y"]
        burst_res = analyze_frame_sequence(
            burst_paths,
            playfield_box=(96, 58 + 32, 640, 168 * 2),
            require_motion=True,
            require_hud_stable=False,
            require_no_flash=True,
        )
        metrics["m3_scroll_burst"] = burst_res
        print(f"M3 SCROLL: dx={metrics['scroll_dx']} dy={metrics['scroll_dy']} fps_scroll={fps_scroll} burst_ok={burst_res['ok']} flash={burst_res['flash_frames']}")
        assert metrics["scroll_dx"] > 15, f"M3 camera did not scroll horizontally: dx={metrics['scroll_dx']}"
        assert fps_scroll >= 20.0, f"M3 scroll FPS below gate: {fps_scroll}"
        assert burst_res["ok"], f"M3 scroll burst failed: {burst_res}"

        # 3. Broken Wooden Bridge (gap 1018..1046): Jump across, Pit Fall, Enemy Pit KO & Boulder Toss!
        with paused(h, S):
            for i in range(4):
                write_w(h, S("enemies") + i * 48, 0)
            for i in range(4):
                write_w(h, S("weapons") + i * 16, 0)
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 3)   # keep bridge jump test clear of Wave 2 (lock 800)
            write_w(h, S("cam_x"), 860)
            write_w(h, S("cam_y"), 96)
            write_w(h, S("p1_x"), 992)
            write_w(h, S("p1_y"), 214)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_on_ledge"), 0)
            write_w(h, S("p1_lives"), 3)
            write_w(h, S("p1_hp"), 100)
            write_w(h, S("p1_invuln"), 0)
            write_b(h, S("hud_dirty_flag"), 0xFF)
        wait_frames(h, dbg_addr, 4)
        lives_before_jump = read_w(h, S("p1_lives"))
        key_down(h, "Right")
        time.sleep(0.08)
        tap(h, "x", hold=0.12)
        time.sleep(0.95)
        key_up(h, "Right")
        check_tos_crash(h, bd, syms, "step3_bridge_jump")
        p1_after_jump = read_w(h, S("p1_x"))
        lives_after_jump = read_w(h, S("p1_lives"))

        # Grounded walk into broken bridge gap (left bridge ends at x=1002) -> should trigger player_pit_fall & decrement life!
        with paused(h, S):
            write_w(h, S("p1_x"), 994)
            write_w(h, S("p1_y"), 214)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_elev"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_lives"), 3)
            write_b(h, S("hud_dirty_flag"), 0xFF)
        wait_frames(h, dbg_addr, 2)
        key_down(h, "Right")
        dl = time.monotonic() + 1.5
        while time.monotonic() < dl:
            if read_w(h, S("p1_lives")) < 3:
                break
            time.sleep(0.05)
        key_up(h, "Right")
        check_tos_crash(h, bd, syms, "step3_bridge_pit_fall")
        lives_after_pit = read_w(h, S("p1_lives"))
        p1_respawn_x = read_w(h, S("p1_x"))

        # Enemy pit KO in broken bridge gap + boulder toss hitting an enemy!
        with paused(h, S):
            write_w(h, S("cam_x"), 860)
            write_w(h, S("cam_y"), 96)
            write_w(h, S("p1_x"), 940)
            write_w(h, S("p1_y"), 214)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_invuln"), 0)
            # Enemy 0 in gap in EST_KNOCKBACK (vx=0, vz=2 so it lands inside 1018..1046!) -> check_m3_en_pit KO!
            write_w(h, e0 + 0, 1)
            write_w(h, e0 + 2, ETYPE_WILLIAMS)
            write_w(h, e0 + 4, 1030)
            write_w(h, e0 + 6, 214)
            write_w(h, e0 + 8, 2)
            write_w(h, e0 + 10, 0)   # vx=0 (drop straight into gap!)
            write_w(h, e0 + 12, 2)   # vz=2
            write_w(h, e0 + 14, 64)
            write_w(h, e0 + 18, 8)   # EST_KNOCKBACK
            write_w(h, e0 + 46, 0)
            # Enemy 1 standing before the gap to be struck by thrown WPN_BOULDER!
            write_w(h, e1 + 0, 1)
            write_w(h, e1 + 2, ETYPE_ROPER)
            write_w(h, e1 + 4, 998)
            write_w(h, e1 + 6, 216)
            write_w(h, e1 + 8, 0)
            write_w(h, e1 + 10, 0)
            write_w(h, e1 + 12, 0)
            write_w(h, e1 + 14, 80)
            write_w(h, e1 + 18, 1)   # EST_WALK
            write_w(h, e1 + 20, 1)   # facing left
            write_w(h, e1 + 46, 0)
            # Ground weapon slot 0: thrown boulder flying right at Enemy 1!
            for i in range(4):
                write_w(h, S("weapons") + i * 16, 0)
            write_w(h, w0 + 2, WPN_BOULDER)
            write_w(h, w0 + 4, 976)
            write_w(h, w0 + 6, 216)
            write_w(h, w0 + 8, 2)
            write_w(h, w0 + 10, 12)
            write_w(h, w0 + 12, 6)   # vx=+6
            write_w(h, w0 + 14, 2)   # vz=+2
            write_w(h, w0 + 0, 2)    # WP_ACTIVE=2 (player-thrown)
        wait_frames(h, dbg_addr, 4)
        check_tos_crash(h, bd, syms, "step3_boulder_shot")
        shot_02 = OUT / "02_m3_broken_bridge.png"
        h.shot(str(shot_02))
        m3_c2 = (read_w(h, S("cam_x")), read_w(h, S("cam_y")))
        time.sleep(0.75)
        check_tos_crash(h, bd, syms, "step3_boulder_after")
        e0_gap_act = read_w(h, e0 + 0)
        e1_hp_after = read_w(h, e1 + 14)
        metrics["broken_bridge"] = {
            "p1_after_jump": p1_after_jump,
            "lives_before_jump": lives_before_jump,
            "lives_after_jump": lives_after_jump,
            "lives_after_pit": lives_after_pit,
            "p1_respawn_x": p1_respawn_x,
            "e0_gap_active": e0_gap_act,
            "e1_boulder_hp_after": e1_hp_after,
        }
        print(f"M3 BROKEN BRIDGE: {metrics['broken_bridge']}")
        assert p1_after_jump > 1046, f"Billy did not jump across M3 bridge gap: x={p1_after_jump}"
        assert lives_after_jump == lives_before_jump, "Billy lost a life jumping over the bridge gap!"
        assert lives_after_pit == 2, f"Walking into M3 bridge gap did not lose a life! lives={lives_after_pit}"
        assert e0_gap_act == 0, f"Enemy in broken bridge gap did not get pit-KO'd! active={e0_gap_act}"
        assert e1_hp_after < 80, f"Thrown WPN_BOULDER did not damage enemy! hp={e1_hp_after}"

        # 4. Wave 1 Ridge Ambush + Wave 2 Twin Abobo Ambush (Green Abobo vs Bald Tan Abobo!)
        with paused(h, S):
            for i in range(4):
                write_w(h, S("enemies") + i * 48, 0)
            for i in range(4):
                write_w(h, S("weapons") + i * 16, 0)
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 1)
            write_w(h, S("cam_x"), 460)
            write_w(h, S("cam_y"), 96)
            write_w(h, S("p1_x"), 520)
            write_w(h, S("p1_y"), 228)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_elev"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_invuln"), 200)
        dl = time.monotonic() + 2.0
        while time.monotonic() < dl:
            check_tos_crash(h, bd, syms, "step4_ridge_wait")
            if read_dbg(h, dbg_addr)["enemy_cnt"] >= 3:
                break
            time.sleep(0.08)
        time.sleep(0.25)
        w1_e1_st = read_w(h, e1 + 18)
        w1_e1_z = read_w(h, e1 + 8)
        print(f"M3 WAVE 1 RIDGE AMBUSH: cnt={read_dbg(h, dbg_addr)['enemy_cnt']} e1_st={w1_e1_st} e1_z={w1_e1_z}")
        assert read_dbg(h, dbg_addr)["enemy_cnt"] >= 3, "Wave 1 ridge ambush did not spawn 3 enemies!"

        # Now verify Wave 2 Twin Abobo Ambush (Green Abobo SPR_REMAP_GABOBO vs Bald Tan Abobo!)
        with paused(h, S):
            for i in range(4):
                write_w(h, S("enemies") + i * 48, 0)
            for i in range(4):
                write_w(h, S("weapons") + i * 16, 0)
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 2)
            write_w(h, S("cam_x"), 1340)
            write_w(h, S("cam_y"), 96)
            write_w(h, S("p1_x"), 1470)
            write_w(h, S("p1_y"), 230)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_invuln"), 200)
        dl = time.monotonic() + 3.0
        while time.monotonic() < dl:
            check_tos_crash(h, bd, syms, "step4_twin_abobo_wait")
            if read_dbg(h, dbg_addr)["enemy_cnt"] >= 2:
                break
            time.sleep(0.1)
        t_e0 = read_w(h, e0 + 2)
        t_e1 = read_w(h, e1 + 2)
        # Position Green Abobo (left of center, x=1420 -> sx=80) and Tan Abobo (right, x=1540 -> sx=200) clearly in frame
        with paused(h, S):
            write_w(h, e0 + 4, 1420)
            write_w(h, e0 + 6, 224)
            write_w(h, e0 + 8, 0)
            write_w(h, e0 + 18, 1)   # EST_WALK
            write_w(h, e0 + 20, 0)   # facing right
            write_w(h, e1 + 4, 1550)
            write_w(h, e1 + 6, 228)
            write_w(h, e1 + 8, 0)
            write_w(h, e1 + 18, 1)   # EST_WALK
            write_w(h, e1 + 20, 1)   # facing left
            write_w(h, S("hitstop_frames"), 20)
        wait_frames(h, dbg_addr, 2)
        check_tos_crash(h, bd, syms, "step4_twin_abobo")
        shot_03 = OUT / "03_m3_twin_abobo.png"
        h.shot(str(shot_03))
        write_w(h, S("hitstop_frames"), 0)
        # Green Abobo at world x=1420, cam_x=1340 -> screen x=80; y=224, cam_y=96 -> screen y=128 (box covers sprite body)
        green_px = count_green_skin_pixels(shot_03, (52, 62, 108, 134))
        metrics["twin_abobo"] = {"e0_type": t_e0, "e1_type": t_e1, "green_abobo_px": green_px}
        print(f"M3 TWIN ABOBO: {metrics['twin_abobo']}")
        assert t_e0 == ETYPE_ABOBO_GRN, f"Expected Green Abobo (7) in slot 0, got {t_e0}"
        assert t_e1 == ETYPE_ABOBO, f"Expected Bald Tan Abobo (3) in slot 1, got {t_e1}"
        assert green_px >= 40, f"Green Abobo sprite lacks vivid green pixels (got {green_px})!"

        # 5. Steel Suspension Bridge + Pit KO + 2P Jimmy Co-Op Drop-In & Friendly Fire!
        with paused(h, S):
            for i in range(4):
                write_w(h, S("enemies") + i * 48, 0)
            for i in range(4):
                write_w(h, S("weapons") + i * 16, 0)
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 4)
            write_w(h, S("credits"), 2)
            write_w(h, S("cam_x"), 2120)
            write_w(h, S("cam_y"), 168)
            write_w(h, S("p1_x"), 2210)
            write_w(h, S("p1_y"), 320)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_on_ledge"), 0)
            write_w(h, S("p1_invuln"), 200)
        dl = time.monotonic() + 2.0
        while time.monotonic() < dl:
            check_tos_crash(h, bd, syms, "step5_w4_jeff_wait")
            if read_dbg(h, dbg_addr)["enemy_cnt"] >= 3:
                break
            time.sleep(0.08)
        sbr_e0_t = read_w(h, e0 + 2)
        sbr_e1_t = read_w(h, e1 + 2)
        print(f"M3 STEEL BRIDGE WAVE 4: e0_type={sbr_e0_t} e1_type={sbr_e1_t}")
        assert sbr_e0_t == ETYPE_JEFF and sbr_e1_t == ETYPE_JEFF, f"Expected 2x Jeff (6) on steel bridge Wave 4, got {sbr_e0_t},{sbr_e1_t}"
        with paused(h, S):
            for i in range(4):
                write_w(h, S("enemies") + i * 48, 0)
            write_w(h, S("wave_active"), 1)
            write_w(h, S("wave_idx"), 4)
            write_w(h, S("credits"), 2)
            write_w(h, S("cam_x"), 2120)
            write_w(h, S("cam_y"), 168)
            write_w(h, S("p1_x"), 2210)
            write_w(h, S("p1_y"), 320)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_on_ledge"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_hp"), 100)
            write_w(h, S("p1_invuln"), 0)
            # Enemy at south edge of steel bridge (y=344) in knockback -> check_m3_en_pit KO!
            write_w(h, e0 + 0, 1)
            write_w(h, e0 + 2, ETYPE_WILLIAMS)
            write_w(h, e0 + 4, 2320)
            write_w(h, e0 + 6, 344)
            write_w(h, e0 + 8, 2)
            write_w(h, e0 + 10, 0)
            write_w(h, e0 + 12, 2)
            write_w(h, e0 + 14, 64)
            write_w(h, e0 + 18, 8)   # EST_KNOCKBACK
            write_w(h, e0 + 46, 0)
            write_b(h, S("hud_dirty_flag"), 0xFF)
        time.sleep(0.75)
        check_tos_crash(h, bd, syms, "step5_steel_pit")
        e0_sbr_act = read_w(h, e0 + 0)

        # Drop in 2P Jimmy on steel bridge!
        tap(h, "2", hold=0.18)
        time.sleep(0.35)
        p2a = read_w(h, S("p2_active"))
        p2_spawn_y = read_w(h, S("p2_y"))
        with paused(h, S):
            write_w(h, S("p1_x"), 2210)
            write_w(h, S("p1_y"), 320)
            write_w(h, S("p2_x"), 2236)
            write_w(h, S("p2_y"), 320)
            write_w(h, S("p2_hp"), 100)
            write_w(h, S("p2_invuln"), 0)
            write_w(h, S("p1_invuln"), 0)
            write_b(h, S("hud_dirty_flag"), 0xFF)
        wait_frames(h, dbg_addr, 2)
        tap(h, "z", hold=0.12)
        time.sleep(0.35)
        check_tos_crash(h, bd, syms, "step5_2p_ff")
        p2_ff_hp = read_w(h, S("p2_hp"))
        # Move Billy slightly left & clear blink timers briefly so both brothers show cleanly on the steel bridge
        with paused(h, S):
            write_w(h, S("p1_x"), 2196)
            write_w(h, S("p2_x"), 2252)
            write_w(h, S("p1_invuln"), 0)
            write_w(h, S("p2_invuln"), 0)
        wait_frames(h, dbg_addr, 2)
        shot_04 = OUT / "04_m3_steel_bridge_2p.png"
        h.shot(str(shot_04))
        m3_c4 = (read_w(h, S("cam_x")), read_w(h, S("cam_y")))
        metrics["steel_bridge_2p"] = {
            "e0_sbr_pit_active": e0_sbr_act,
            "p2_active": p2a,
            "p2_spawn_y": p2_spawn_y,
            "p2_hp_after_ff": p2_ff_hp,
        }
        print(f"M3 STEEL BRIDGE 2P: {metrics['steel_bridge_2p']}")
        assert e0_sbr_act == 0, f"Enemy knocked off steel bridge south edge did not get pit-KO'd! active={e0_sbr_act}"
        assert p2a == 1, "Jimmy did not drop in on Mission 3 steel bridge!"
        assert p2_spawn_y >= 280, f"Jimmy spawned at wrong Y on steel bridge: {p2_spawn_y}"
        assert p2_ff_hp < 100, f"2P friendly fire punch did not damage Jimmy! p2_hp={p2_ff_hp}"

        # 6. Cliff Climb at M3_LAD_X=2504 toward upper cave ledge!
        with paused(h, S):
            write_w(h, S("p2_active"), 0)
            write_b(h, S("hud_dirty_flag"), 0xFF)
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 5)   # keep cliff climb clear of Wave 4!
            write_w(h, S("p1_x"), 2504)
            write_w(h, S("p1_y"), 300)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_on_ledge"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("cam_x"), 2380)
            write_w(h, S("cam_y"), 120)
        key_down(h, "Up")
        time.sleep(1.5)
        key_up(h, "Up")
        check_tos_crash(h, bd, syms, "step6_cliff_climb")
        d_lad = read_dbg(h, dbg_addr)
        shot_05 = OUT / "05_m3_cliff_climb.png"
        h.shot(str(shot_05))
        metrics["cliff_climb"] = {"p1_x": d_lad["p1_x"], "p1_y": d_lad["p1_y"], "p1_st": d_lad["p1_st"]}
        print(f"M3 CLIFF CLIMB: {metrics['cliff_climb']}")
        assert d_lad["p1_y"] < 270, f"Billy did not climb M3 cliff ladder! y={d_lad['p1_y']}"

        # 7. Wave 5 Cave Entrance Boss (Super Green Abobo HP=128 + Sub-Boss Jeff emerging from cave doorway, Song 3) -> MISSION 3 CLEAR!
        with paused(h, S):
            for i in range(4):
                write_w(h, S("enemies") + i * 48, 0)
            for i in range(4):
                write_w(h, S("weapons") + i * 16, 0)
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 5)
            write_w(h, S("cam_x"), 2560)
            write_w(h, S("cam_y"), 60)
            write_w(h, S("p1_x"), 2680)
            write_w(h, S("p1_y"), 114)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_elev"), 0)
            write_w(h, S("p1_on_ledge"), 1)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_hp"), 100)
            write_w(h, S("p1_invuln"), 200)
            write_b(h, S("hud_dirty_flag"), 0xFF)
        dl = time.monotonic() + 3.0
        d_bs = read_dbg(h, dbg_addr)
        while time.monotonic() < dl:
            check_tos_crash(h, bd, syms, "step7_cave_boss_wait")
            d_bs = read_dbg(h, dbg_addr)
            if d_bs["enemy_cnt"] >= 2 and d_bs["dma_song"] == 3:
                break
            time.sleep(0.1)
        b0_init_st = read_w(h, e0 + 18)
        b0_max_hp = read_w(h, e0 + 16)
        b1_init_st = read_w(h, e1 + 18)
        time.sleep(1.1)   # let bosses emerge south out of the dark stone cave doorway!
        check_tos_crash(h, bd, syms, "step7_cave_boss")
        b0_type = read_w(h, e0 + 2)
        b1_type = read_w(h, e1 + 2)
        shot_06 = OUT / "06_m3_cave_boss.png"
        h.shot(str(shot_06))
        metrics["cave_boss"] = {
            "e0_type": b0_type,
            "e1_type": b1_type,
            "e0_max_hp": b0_max_hp,
            "e0_init_st": b0_init_st,
            "e1_init_st": b1_init_st,
            "song": d_bs["dma_song"],
            "enemy_cnt": d_bs["enemy_cnt"],
        }
        print(f"M3 CAVE BOSS: {metrics['cave_boss']}")
        assert b0_type == ETYPE_ABOBO_GRN, f"Expected Cave Boss Green Abobo (7), got {b0_type}"
        assert b0_max_hp == 128, f"Expected Super Green Abobo Boss HP=128, got {b0_max_hp}"
        assert b1_type == ETYPE_JEFF, f"Expected Cave Sub-Boss Jeff (6), got {b1_type}"
        assert b0_init_st == 12 or b1_init_st == 12, f"Expected cave doorway exit (EST_DOOR_EXIT=12), got {b0_init_st},{b1_init_st}"
        assert d_bs["dma_song"] == 3, f"Expected Boss Theme song 3, got {d_bs['dma_song']}"

        # Defeat all Wave 4 enemies -> verify "MISSION 3 CLEAR!" & Song 2 fanfare!
        with paused(h, S):
            for i in range(4):
                write_w(h, S("enemies") + i * 48, 0)
        dl = time.monotonic() + 3.0
        d_cl = read_dbg(h, dbg_addr)
        while time.monotonic() < dl:
            check_tos_crash(h, bd, syms, "step7_clear_wait")
            d_cl = read_dbg(h, dbg_addr)
            if d_cl["mode"] == MODE_CLEAR and d_cl["dma_song"] == 2:
                break
            time.sleep(0.1)
        time.sleep(0.25)
        check_tos_crash(h, bd, syms, "step7_clear")
        shot_07 = OUT / "07_m3_clear.png"
        h.shot(str(shot_07))
        metrics["m3_clear"] = {
            "mode": d_cl["mode"],
            "song": d_cl["dma_song"],
            "cur_mission": read_w(h, S("cur_mission")),
        }
        print(f"M3 CLEAR: {metrics['m3_clear']}")
        assert d_cl["mode"] == MODE_CLEAR, f"Expected MODE_CLEAR(2), got {d_cl['mode']}"
        assert d_cl["dma_song"] == 2, f"Expected Clear Fanfare song 2, got {d_cl['dma_song']}"

        # 8. Build side-by-side [MAME Reference | STe Capture] contact sheet!
        build_contact_sheet(
            [
                ("Woods Start", m3_c1[0], m3_c1[1], shot_01),
                ("Broken Bridge", m3_c2[0], m3_c2[1], shot_02),
                ("Steel Bridge", m3_c4[0], m3_c4[1], shot_04),
            ],
            OUT / "m3_mame_vs_ste.png",
        )
        metrics["contact_sheet"] = str(OUT / "m3_mame_vs_ste.png")

        # Clean Esc exit
        tap(h, "Escape", hold=0.18)
        time.sleep(0.4)
        (OUT / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")
        print("M3 SLICE CHECK PASSED!")
    finally:
        h.close()


if __name__ == "__main__":
    main()
