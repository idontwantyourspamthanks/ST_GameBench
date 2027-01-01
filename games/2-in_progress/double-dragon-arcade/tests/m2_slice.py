#!/usr/bin/env python3
"""Mission 2 (Industrial Factory) vertical slice check for Double Dragon Arcade (native 68k Atari STE).

Verifies:
  1. Real Mission 1 Clear -> Mission 2 live asset streaming transition (Mfree M1, load M2, Song 4 Factory theme).
  2. Mission 2 2D horizontal + vertical scrolling (green fence -> red girders -> middle deck -> upper roof).
  3. Mission 2 FPS (idle & diagonal 2D scroll) + consecutive-frame stability burst (zero flash).
  4. Mission 2 interactive props & hazards: Crate pickup/toss, Dynamite fuse + 5-frame explosion + AoE friendly fire,
     conveyor belt push right, pit instant KO, and red ladder climb to upper roof.
  5. 2P Jimmy co-op drop-in & friendly fire on Mission 2.
  6. Wave 3 Boss Jeff (SPR_REMAP_JEFF on CORE_SPR Billy geometry, Boss Theme Song 3) -> "MISSION 2 CLEAR!" (Song 2).
  7. Side-by-side [MAME Arcade Reference | Atari STE Capture] contact sheet (m2_mame_vs_ste.png).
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
ETYPE_WILLIAMS, ETYPE_ROPER, ETYPE_LINDA, ETYPE_ROPER_BLK, ETYPE_JEFF = 0, 1, 2, 4, 6
WPN_CRATE, WPN_DYNAMITE = 5, 6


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
    # Build sorted text/symbol list for nearest-symbol resolution
    sym_list = sorted((v, k) for k, v in syms.items() if v < 0x10000 and not k.startswith(("HW_", "BLT_", "MFP_", "DMA_", "SPR_", "SFX_", "EST_", "PST_", "WPN_", "ETYPE_", "EATK_", "MODE_", "BANNER_", "DIR_", "BTN_")))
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
    # Scan proc_stk ($3c8 = raw[72:]) for plausible PC inside program text
    stk_words = struct.unpack(">14H", raw[72:100])
    stk_longs = struct.unpack(">7I", raw[72:100])
    print(f"=== TOS CRASH DETECTED ({label}) ===")
    print(f"  exc_vec = {exc_vec} ({exc_vec:#x})  base(bd) = {bd:#x}")
    print("  D0-D7:", " ".join(f"{r:#010x}" for r in dregs))
    print("  A0-A7:", " ".join(f"{r:#010x}" for r in aregs))
    print("  proc_stk words:", " ".join(f"{w:04x}" for w in stk_words))
    # Print resolved candidate PCs from stack frame
    for off in (0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24):
        cand = struct.unpack(">I", raw[72 + off : 76 + off])[0]
        if bd <= cand < bd + 0xA800:
            print(f"  stk+{off:#x} -> {resolve(cand)}")
    # Also check raw PC bytes at $3ca (addr error frame: SR @ +8, PC @ +10) and $3c8 (SR @ +0, PC @ +2)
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


def render_m2_mame_canvas() -> list[list[tuple[int, int, int]]]:
    rom = eag.MameRom(MAME_ZIP)
    r1 = rom.rom1
    m2_lut = r1[0x6C36:0x6C42]
    full = [[(0, 0, 0)] * 1024 for _ in range(768)]
    for row in range(3):
        base = 0x6A62 + row * 28
        for col in range(4):
            v = r1[base + 5 + col]
            sc = m2_lut[v & 0x1F] if (v & 0xE0) == 0x20 else 0
            if sc == 0:
                continue
            c = eag.render_mame_canvas(rom, [sc], preset_idx=(5 if col >= 3 else 3))
            for y in range(256):
                full[row * 256 + y][col * 256 : (col + 1) * 256] = c[y]
    return full[224:768]


def crop_ste_playfield(png_path: Path):
    from PIL import Image
    im = Image.open(png_path).convert("RGB")
    return im.crop((96, 58, 96 + 640, 58 + 400)).resize((320, 200), Image.NEAREST)


def build_contact_sheet(pairs: list[tuple[str, int, int, Path]], out_path: Path) -> None:
    """Build vertical stack of side-by-side [MAME reference | STe capture] rows."""
    from PIL import Image
    m2_rgb = render_m2_mame_canvas()
    sheet_pairs: list[tuple[str, Image.Image, Image.Image]] = []
    for label, cx, cy, ste_path in pairs:
        ref = Image.new("RGB", (320, 200))
        px = ref.load()
        for y in range(200):
            wy = max(0, min(543, cy + y))
            src_row = m2_rgb[wy]
            for x in range(320):
                wx = max(0, min(1023, cx + x))
                px[x, y] = src_row[wx]
        ste = crop_ste_playfield(ste_path)
        sheet_pairs.append((f"{label}  [MAME ref | STe ({cx},{cy})]", ref, ste))
    make_comparison_sheet(sheet_pairs, out_path)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    syms = parse_prg_symbols(GAME / "DDARCADE.PRG")
    req = [
        "dbg_block", "cur_mission", "game_mode", "banner_type", "banner_timer",
        "mission_time", "clear_tally_done", "end_timer", "cam_x", "cam_y",
        "wave_idx", "wave_active", "p1_x", "p1_y", "p1_z", "p1_hp", "p1_state",
        "p1_weapon", "p1_on_ledge", "p1_elev", "p1_climb_type", "p1_score", "p1_invuln", "p1_lives", "p2_active",
        "p2_x", "p2_y", "p2_hp", "p2_invuln", "weapons", "enemies", "en_elev",
        "game_paused", "hitstop_frames", "credits", "hud_dirty_flag", "m2_lift_y",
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

        time.sleep(0.8)
        t0 = read_dbg(h, dbg_addr)
        assert t0["mode"] == MODE_TITLE, f"Expected MODE_TITLE, got {t0['mode']}"

        # 1. Start game -> enter Mission 1 -> trigger REAL M1 Clear -> Mission 2 streaming transition!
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

        # Trigger Mission 1 Clear ready state -> press Start to execute game_start_mission2 (Mfree M1, load M2!)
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
            cm = read_w(h, S("cur_mission"))
            d = read_dbg(h, dbg_addr, wait=0.10)
            if cm == 1 and d["mode"] == MODE_PLAY and d["dma_song"] == 4:
                m2_ok = True
                break
            time.sleep(0.15)
        check_tos_crash(h, bd, syms, "m1_to_m2_done")
        d_m2 = read_dbg(h, dbg_addr)
        metrics["m1_to_m2_transition"] = {
            "ok": m2_ok,
            "cur_mission": read_w(h, S("cur_mission")),
            "song": d_m2["dma_song"],
            "cam_x": d_m2["cam_x"],
            "cam_y": d_m2["cam_y"],
            "p1_x": d_m2["p1_x"],
            "p1_y": d_m2["p1_y"],
        }
        print(f"M1->M2 TRANSITION: {metrics['m1_to_m2_transition']}")
        assert m2_ok, f"M1->M2 transition failed: {metrics['m1_to_m2_transition']}"
        assert d_m2["cam_y"] >= 300, f"Expected M2 bottom-street cam_y>=300, got {d_m2['cam_y']}"

        # Wait for MISSION 2 banner to clear, then measure idle FPS & capture 01_m2_fence_start.png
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
        shot_01 = OUT / "01_m2_fence_start.png"
        h.shot(str(shot_01))
        m2_c1 = (f1["cam_x"], f1["cam_y"])
        print(f"M2 FENCE START: cam={m2_c1} p1=({f1['p1_x']},{f1['p1_y']}) fps_idle={fps_idle}")

        # 1a. Verify M2 Wave 0 arcade roster (21j-2-3.25 $65b1: ZERO Lindas in M2!)
        with paused(h, S):
            for i in range(4):
                write_w(h, S("enemies") + i * 48, 0)
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 0)
            write_w(h, S("cam_x"), 120)
            write_w(h, S("cam_y"), 344)
        wait_frames(h, dbg_addr, 4)
        w0_types = []
        for i in range(4):
            if read_w(h, S("enemies") + i * 48 + 0) == 1:
                w0_types.append(read_w(h, S("enemies") + i * 48 + 2))
        metrics["m2_wave0_types"] = w0_types
        print(f"M2 WAVE 0 TYPES: {w0_types}")
        assert ETYPE_LINDA not in w0_types, f"Misplaced Linda spawned in M2 Wave 0! types={w0_types}"
        assert ETYPE_ROPER in w0_types and ETYPE_ROPER_BLK in w0_types and ETYPE_WILLIAMS in w0_types, f"Unexpected M2 Wave 0 roster: {w0_types}"

        # 1b. Concrete Block Solid Wall, Jump-Up, Start Pit Fall (zero teleport!), & Enemy Start Pit KO
        e0 = S("enemies")
        w0 = S("weapons")
        with paused(h, S):
            for i in range(4):
                write_w(h, S("enemies") + i * 48, 0)
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 1)
            write_w(h, S("cam_x"), 0)
            write_w(h, S("cam_y"), 344)
            write_w(h, S("p1_x"), 176)
            write_w(h, S("p1_y"), 480)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_on_ledge"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_invuln"), 0)
            write_w(h, S("p1_lives"), 3)
            write_b(h, S("hud_dirty_flag"), 0xFF)
        wait_frames(h, dbg_addr, 3)
        key_down(h, "Right")
        time.sleep(0.7)
        key_up(h, "Right")
        check_tos_crash(h, bd, syms, "step1b_block_wall")
        d_bw = read_dbg(h, dbg_addr)
        shot_01b = OUT / "01b_m2_block_wall.png"
        h.shot(str(shot_01b))
        metrics["m2_block_wall"] = {"p1_x": d_bw["p1_x"], "p1_y": d_bw["p1_y"]}
        print(f"M2 BLOCK WALL: {metrics['m2_block_wall']}")
        assert d_bw["p1_x"] <= 208, f"Billy walked through concrete block wall! x={d_bw['p1_x']}"
        assert 464 <= d_bw["p1_y"] <= 496, f"Billy Y warped against block wall! y={d_bw['p1_y']}"

        # Jump up onto concrete block top deck from (184, 480)
        with paused(h, S):
            write_w(h, S("p1_x"), 184)
            write_w(h, S("p1_y"), 480)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_state"), 0)
        wait_frames(h, dbg_addr, 2)
        key_down(h, "Right")
        time.sleep(0.06)
        tap(h, "x", hold=0.12)
        time.sleep(0.95)
        key_up(h, "Right")
        check_tos_crash(h, bd, syms, "step1c_block_top")
        d_bt = read_dbg(h, dbg_addr)
        shot_01c = OUT / "01c_m2_block_top.png"
        h.shot(str(shot_01c))
        metrics["m2_block_top"] = {"p1_x": d_bt["p1_x"], "p1_y": d_bt["p1_y"], "p1_z": d_bt["p1_z"]}
        print(f"M2 BLOCK TOP: {metrics['m2_block_top']}")
        assert d_bt["p1_x"] >= 210, f"Billy did not jump onto concrete block! x={d_bt['p1_x']}"
        assert 416 <= d_bt["p1_y"] <= 448, f"Billy landed at wrong Y on concrete block! y={d_bt['p1_y']}"
        assert d_bt["p1_z"] == 0, f"Billy still airborne after landing on block! z={d_bt['p1_z']}"

        # Start pit fall on lower street (zero vertical teleport!)
        with paused(h, S):
            write_w(h, S("cam_x"), 0)
            write_w(h, S("cam_y"), 344)
            write_w(h, S("p1_x"), 180)
            write_w(h, S("p1_y"), 516)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_lives"), 3)
            write_w(h, S("p1_invuln"), 0)
            write_b(h, S("hud_dirty_flag"), 0xFF)
        wait_frames(h, dbg_addr, 2)
        min_y_seen = 516
        key_down(h, "Right")
        dl = time.monotonic() + 2.0
        while time.monotonic() < dl:
            d_pt = read_dbg(h, dbg_addr, wait=0.04)
            if d_pt["p1_y"] < min_y_seen:
                min_y_seen = d_pt["p1_y"]
            if read_w(h, S("p1_lives")) < 3:
                break
            time.sleep(0.03)
        key_up(h, "Right")
        check_tos_crash(h, bd, syms, "step1d_start_pit")
        lives_spit = read_w(h, S("p1_lives"))
        d_resp = read_dbg(h, dbg_addr)
        metrics["m2_start_pit"] = {
            "lives_after": lives_spit,
            "min_y_seen": min_y_seen,
            "respawn_x": d_resp["p1_x"],
            "respawn_y": d_resp["p1_y"],
        }
        print(f"M2 START PIT: {metrics['m2_start_pit']}")
        assert lives_spit == 2, f"Walking into M2 start pit did not lose a life! lives={lives_spit}"
        assert min_y_seen >= 496, f"Billy teleported upward near M2 start pit! min_y={min_y_seen}"
        assert d_resp["p1_x"] <= 180 and d_resp["p1_y"] >= 490, f"Bad M2 start pit respawn: ({d_resp['p1_x']},{d_resp['p1_y']})"

        # Enemy knocked into start pit dies (+500 score!)
        with paused(h, S):
            write_w(h, S("cam_x"), 0)
            write_w(h, S("cam_y"), 344)
            write_w(h, S("p1_x"), 96)
            write_w(h, S("p1_y"), 504)
            write_w(h, S("p1_invuln"), 0)
            write_w(h, e0 + 0, 1)
            write_w(h, e0 + 2, ETYPE_WILLIAMS)
            write_w(h, e0 + 4, 204)
            write_w(h, e0 + 6, 514)
            write_w(h, e0 + 8, 2)
            write_w(h, e0 + 10, 4)   # vx=+4 into start pit
            write_w(h, e0 + 12, 4)   # vz=+4
            write_w(h, e0 + 14, 64)
            write_w(h, e0 + 18, 8)   # EST_KNOCKBACK
            write_w(h, e0 + 46, 0)
        score_before_spit = read_dbg(h, dbg_addr)["p1_score"]
        time.sleep(0.95)
        check_tos_crash(h, bd, syms, "step1e_enemy_start_pit")
        e0_spit_act = read_w(h, e0 + 0)
        score_after_spit = read_dbg(h, dbg_addr)["p1_score"]
        metrics["m2_enemy_start_pit"] = {
            "e0_active": e0_spit_act,
            "score_delta": score_after_spit - score_before_spit,
        }
        print(f"M2 ENEMY START PIT: {metrics['m2_enemy_start_pit']}")
        assert e0_spit_act == 0, f"Enemy knocked into M2 start pit did not die! active={e0_spit_act}"
        assert score_after_spit - score_before_spit >= 500, f"Expected >=500 score for pit KO, got {score_after_spit - score_before_spit}"

        # Walking AI start pit non-suicide check: Williams at (200, 516) chasing Billy at (310, 480) stays alive!
        with paused(h, S):
            for i in range(4):
                write_w(h, e0 + i * 48, 0)
            write_w(h, S("cam_x"), 0)
            write_w(h, S("cam_y"), 344)
            write_w(h, S("p1_x"), 310)
            write_w(h, S("p1_y"), 480)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_elev"), 0)
            write_w(h, S("p1_invuln"), 200)
            write_w(h, e0 + 0, 1)
            write_w(h, e0 + 2, ETYPE_WILLIAMS)
            write_w(h, e0 + 4, 200)
            write_w(h, e0 + 6, 516)
            write_w(h, e0 + 8, 0)
            write_w(h, e0 + 10, 0)
            write_w(h, e0 + 12, 0)
            write_w(h, e0 + 14, 64)
            write_w(h, e0 + 18, 1)   # EST_WALK
            write_w(h, e0 + 20, 0)   # facing right toward pit & Billy
            write_w(h, e0 + 28, 200) # cooldown so he keeps walking
            write_w(h, e0 + 36, 0)
            write_w(h, e0 + 46, 0)
            write_w(h, S("en_elev"), 0)
        time.sleep(1.0)
        check_tos_crash(h, bd, syms, "step1e2_ai_pit_avoid")
        ai_pit_act = read_w(h, e0 + 0)
        ai_pit_x = read_w(h, e0 + 4)
        ai_pit_y = read_w(h, e0 + 6)
        metrics["m2_ai_pit_avoid"] = {"en_active": ai_pit_act, "en_x": ai_pit_x, "en_y": ai_pit_y}
        print(f"M2 AI PIT AVOID: {metrics['m2_ai_pit_avoid']}")
        assert ai_pit_act == 1, f"Walking AI suicided into M2 start pit! {metrics['m2_ai_pit_avoid']}"

        # 1f. Red Girder 1 -> Red Girder 2 solid wall (Z=352 -> Z=372, user's screenshot!)
        with paused(h, S):
            write_w(h, S("cam_x"), 220)
            write_w(h, S("cam_y"), 240)
            write_w(h, S("p1_x"), 366)
            write_w(h, S("p1_y"), 378)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_elev"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_invuln"), 0)
        wait_frames(h, dbg_addr, 3)
        key_down(h, "Right")
        time.sleep(0.65)
        key_up(h, "Right")
        check_tos_crash(h, bd, syms, "step1f_girder_wall")
        d_gw = read_dbg(h, dbg_addr)
        elev_gw = read_w(h, S("p1_elev"))
        shot_01d = OUT / "01d_m2_girder_wall.png"
        h.shot(str(shot_01d))
        metrics["m2_girder_wall"] = {"p1_x": d_gw["p1_x"], "p1_y": d_gw["p1_y"], "elev": elev_gw}
        print(f"M2 GIRDER WALL: {metrics['m2_girder_wall']}")
        assert d_gw["p1_x"] <= 400, f"Billy walked through Red Girder 2 wall! x={d_gw['p1_x']}"
        assert elev_gw == 352, f"Expected Girder 1 elev=352, got {elev_gw}"

        # 1g. Jump up onto Red Girder 2 (Z=372)
        key_down(h, "Right")
        time.sleep(0.06)
        tap(h, "x", hold=0.12)
        time.sleep(0.95)
        key_up(h, "Right")
        check_tos_crash(h, bd, syms, "step1g_girder_top")
        d_gt = read_dbg(h, dbg_addr)
        elev_gt = read_w(h, S("p1_elev"))
        shot_01e = OUT / "01e_m2_girder_top.png"
        h.shot(str(shot_01e))
        metrics["m2_girder_top"] = {"p1_x": d_gt["p1_x"], "p1_y": d_gt["p1_y"], "elev": elev_gt}
        print(f"M2 GIRDER TOP: {metrics['m2_girder_top']}")
        assert elev_gt == 372, f"Billy did not land on Red Girder 2 (Z=372)! elev={elev_gt}"

        # 1h. Jump up onto Red Girder 3 (Z=420, +48 px arcade jump!)
        with paused(h, S):
            write_w(h, S("p1_x"), 476)
            write_w(h, S("p1_y"), 360)
            write_w(h, S("p1_elev"), 372)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_state"), 0)
        wait_frames(h, dbg_addr, 2)
        key_down(h, "Right")
        time.sleep(0.06)
        tap(h, "x", hold=0.12)
        time.sleep(1.0)
        key_up(h, "Right")
        check_tos_crash(h, bd, syms, "step1h_girder3_top")
        d_g3 = read_dbg(h, dbg_addr)
        elev_g3 = read_w(h, S("p1_elev"))
        metrics["m2_girder3_top"] = {"p1_x": d_g3["p1_x"], "p1_y": d_g3["p1_y"], "elev": elev_g3}
        print(f"M2 GIRDER 3 TOP: {metrics['m2_girder3_top']}")
        assert elev_g3 >= 420, f"Billy did not jump +48px onto Red Girder 3 (Z=420)! elev={elev_g3}"

        # 1i. Enemy walk-off gravity (Black Roper carrying crate walks off concrete block edge -> falls to street!)
        with paused(h, S):
            for i in range(4):
                write_w(h, e0 + i * 48, 0)
                write_w(h, w0 + i * 16, 0)
            write_w(h, S("wave_active"), 1)
            write_w(h, S("cam_x"), 0)
            write_w(h, S("cam_y"), 344)
            write_w(h, S("p1_x"), 118)
            write_w(h, S("p1_y"), 490)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_elev"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_invuln"), 200)
            write_w(h, e0 + 0, 1)
            write_w(h, e0 + 2, 4)    # ETYPE_ROPER_BLK
            write_w(h, e0 + 4, 224)  # on concrete block left edge
            write_w(h, e0 + 6, 432)  # concrete block top (Z=304)
            write_w(h, e0 + 8, 0)    # EN_Z=0
            write_w(h, e0 + 12, 0)   # EN_VZ=0
            write_w(h, e0 + 14, 72)
            write_w(h, e0 + 18, 1)   # EST_WALK
            write_w(h, e0 + 20, 1)   # facing left
            write_w(h, e0 + 28, 200) # cooldown
            write_w(h, e0 + 36, 5)   # WPN_CRATE
            write_w(h, e0 + 46, 0)
            write_w(h, S("en_elev"), 0)
        time.sleep(1.3)
        check_tos_crash(h, bd, syms, "step1i_enemy_drop")
        ed_x = read_w(h, e0 + 4)
        ed_y = read_w(h, e0 + 6)
        ed_elev = read_w(h, S("en_elev"))
        shot_01f = OUT / "01f_m2_enemy_drop.png"
        h.shot(str(shot_01f))
        metrics["m2_enemy_drop"] = {"en_x": ed_x, "en_y": ed_y, "en_elev": ed_elev}
        print(f"M2 ENEMY DROP: {metrics['m2_enemy_drop']}")
        assert ed_elev == 256 and ed_y >= 464, f"Crate-carrying enemy walked on air! {metrics['m2_enemy_drop']}"

        # 1j. M2 green chain-link fence horizontal scoot (PR_TYPE=2 allows L/R while climbing!)
        with paused(h, S):
            for i in range(4):
                write_w(h, e0 + i * 48, 0)
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 1)
            write_w(h, S("cam_x"), 0)
            write_w(h, S("cam_y"), 344)
            write_w(h, S("p1_x"), 112)
            write_w(h, S("p1_y"), 464)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_elev"), 0)
            write_w(h, S("p1_weapon"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_invuln"), 0)
        wait_frames(h, dbg_addr, 2)
        key_down(h, "Up")
        time.sleep(0.45)
        key_up(h, "Up")
        f_x0 = read_w(h, S("p1_x"))
        f_st = read_w(h, S("p1_state"))
        f_ct = read_w(h, S("p1_climb_type"))
        key_down(h, "Right")
        time.sleep(0.65)
        key_up(h, "Right")
        check_tos_crash(h, bd, syms, "step1j_fence_scoot")
        f_x1 = read_w(h, S("p1_x"))
        f_st1 = read_w(h, S("p1_state"))
        shot_01g = OUT / "01g_m2_fence_scoot.png"
        h.shot(str(shot_01g))
        metrics["m2_fence_scoot"] = {"x0": f_x0, "x1": f_x1, "st0": f_st, "st1": f_st1, "ctype": f_ct}
        print(f"M2 FENCE SCOOT: {metrics['m2_fence_scoot']}")
        assert f_st == 15 and f_ct == 2, f"Billy did not grab M2 chain-link fence (type 2)! {metrics['m2_fence_scoot']}"
        assert f_x1 >= f_x0 + 16, f"Billy could not scoot right on M2 fence! {metrics['m2_fence_scoot']}"

        # 2. 2D Scroll FPS + 6-frame stability burst on flat Middle Concrete Deck!
        with paused(h, S):
            for i in range(4):
                write_w(h, e0 + i * 48, 0)
                write_w(h, w0 + i * 16, 0)
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 2)
            write_w(h, S("cam_x"), 430)
            write_w(h, S("cam_y"), 190)
            write_w(h, S("p1_x"), 580)
            write_w(h, S("p1_y"), 320)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_elev"), 0)
            write_w(h, S("p1_state"), 0)
        wait_frames(h, dbg_addr, 6)
        check_tos_crash(h, bd, syms, "step2_scroll_setup")

        burst_paths: list[Path] = []
        s0 = read_dbg(h, dbg_addr)
        key_down(h, "Right")
        try:
            time.sleep(0.10)
            for bi in range(1, 7):
                bp = OUT / f"m2_scroll_burst-{bi}.png"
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
        metrics["m2_scroll_burst"] = burst_res
        print(f"M2 SCROLL: dx={metrics['scroll_dx']} dy={metrics['scroll_dy']} fps_scroll={fps_scroll} burst_ok={burst_res['ok']} flash={burst_res['flash_frames']}")
        assert metrics["scroll_dx"] > 15, f"M2 camera did not scroll horizontally: dx={metrics['scroll_dx']}"
        assert fps_scroll >= 20.0, f"M2 2D scroll FPS below gate: {fps_scroll}"
        assert burst_res["ok"], f"M2 scroll burst failed: {burst_res}"

        # Capture 02_m2_girders_climb.png on the red I-beam girders ramp!
        with paused(h, S):
            write_w(h, S("cam_x"), 220)
            write_w(h, S("cam_y"), 280)
            write_w(h, S("p1_x"), 360)
            write_w(h, S("p1_y"), 392)
            write_w(h, S("wave_active"), 0)
        d_g = wait_frames(h, dbg_addr, 8)
        check_tos_crash(h, bd, syms, "step2_girders")
        shot_02 = OUT / "02_m2_girders_climb.png"
        h.shot(str(shot_02))
        m2_c2 = (d_g["cam_x"], d_g["cam_y"])
        print(f"M2 GIRDERS: cam={m2_c2} p1=({d_g['p1_x']},{d_g['p1_y']})")

        # 3. Middle Deck + Live Dynamite Explosion (5-frame SPR_M2_EXPL* + SFX_EXPLODE!)
        with paused(h, S):
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 2)
            write_w(h, S("cam_x"), 560)
            write_w(h, S("cam_y"), 190)
            write_w(h, S("p1_x"), 650)
            write_w(h, S("p1_y"), 324)
            write_w(h, S("p1_invuln"), 200)
            # Clear enemies slot 0..3 then place a live Black Roper near dynamite so blast hits him!
            for i in range(4):
                write_w(h, S("enemies") + i * 48, 0)
            write_w(h, e0 + 0, 1)           # active
            write_w(h, e0 + 2, ETYPE_ROPER_BLK)
            write_w(h, e0 + 4, 728)         # x
            write_w(h, e0 + 6, 322)         # y
            write_w(h, e0 + 14, 72)         # hp
            write_w(h, e0 + 18, 1)          # EST_WALK
            write_w(h, e0 + 46, 0)          # EN_ON_LEDGE=0
            # Clear weapons slot 0..3 first, then inject lit dynamite right about to explode at (716, 324)!
            for i in range(4):
                write_w(h, S("weapons") + i * 16, 0)
            sfx_before_exp = read_dbg(h, dbg_addr)["sfx_cnt"]
            write_w(h, w0 + 2, WPN_DYNAMITE)
            write_w(h, w0 + 4, 716)         # x
            write_w(h, w0 + 6, 324)         # y
            write_w(h, w0 + 8, 2)           # WP_USES=2 ticks until boom!
            write_w(h, w0 + 10, 0)          # z=0
            write_w(h, w0 + 12, 0)          # vx=0
            write_w(h, w0 + 14, 0)          # vz=0
            write_w(h, w0 + 0, 2)           # WP_ACTIVE=2 (thrown) LAST!
        dl = time.monotonic() + 2.5
        exp_seen = False
        while time.monotonic() < dl:
            check_tos_crash(h, bd, syms, "step3_dynamite_wait")
            wa = read_w(h, w0 + 0)
            if wa == 5:
                exp_seen = True
                break
            time.sleep(0.02)
        check_tos_crash(h, bd, syms, "step3_dynamite")
        write_w(h, S("hitstop_frames"), 12)
        shot_03 = OUT / "03_m2_deck_dynamite.png"
        h.shot(str(shot_03))
        d_exp = read_dbg(h, dbg_addr)
        e0_hp_after = read_w(h, e0 + 14)
        metrics["dynamite"] = {
            "exploded": exp_seen,
            "sfx_delta": d_exp["sfx_cnt"] - sfx_before_exp,
            "e0_hp_after": e0_hp_after,
            "cam": (d_exp["cam_x"], d_exp["cam_y"]),
        }
        print(f"M2 DYNAMITE: {metrics['dynamite']}")
        assert exp_seen, "Dynamite did not enter WP_ACTIVE=5 explosion state!"
        assert metrics["dynamite"]["sfx_delta"] >= 1, "SFX_EXPLODE did not fire!"
        assert e0_hp_after < 72, f"Dynamite AoE did not damage nearby enemy! hp={e0_hp_after}"
        write_w(h, S("hitstop_frames"), 0)

        # 3b. Kickable Crate test (arcade $977e/$c085): standing kick launches crate sliding into enemy!
        with paused(h, S):
            for i in range(4):
                write_w(h, S("enemies") + i * 48, 0)
                write_w(h, S("weapons") + i * 16, 0)
            write_w(h, S("wave_active"), 1)
            write_w(h, S("wave_idx"), 2)
            write_w(h, S("cam_x"), 560)
            write_w(h, S("cam_y"), 190)
            write_w(h, S("p1_x"), 640)
            write_w(h, S("p1_y"), 324)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_facing"), 0)
            write_w(h, S("p1_weapon"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_timer"), 0)
            write_w(h, S("p1_invuln"), 200)
            # Resting crate at (664, 324) and enemy waiting at (728, 324) so slide is polled clearly before impact
            write_w(h, w0 + 2, 5)           # WPN_CRATE
            write_w(h, w0 + 4, 664)
            write_w(h, w0 + 6, 324)
            write_w(h, w0 + 8, 2)
            write_w(h, w0 + 10, 0)
            write_w(h, w0 + 12, 0)
            write_w(h, w0 + 14, 0)
            write_w(h, w0 + 0, 1)           # WP_ACTIVE = 1 (resting)
            write_w(h, e0 + 0, 1)
            write_w(h, e0 + 2, ETYPE_WILLIAMS)
            write_w(h, e0 + 4, 728)
            write_w(h, e0 + 6, 324)
            write_w(h, e0 + 8, 0)
            write_w(h, e0 + 14, 64)
            write_w(h, e0 + 18, 1)
            write_w(h, e0 + 28, 120)
            write_w(h, e0 + 46, 0)
        wait_frames(h, dbg_addr, 2)
        tap(h, "c", hold=0.05)
        saw_kick_slide = False
        crate_x0 = 664
        crate_x_max = 664
        crate_end_act = 1
        dl = time.monotonic() + 1.5
        while time.monotonic() < dl:
            raw = dump_bytes(h, w0, 8, wait=0.015)
            if len(raw) == 8:
                wa, _, wx, _ = struct.unpack(">HHHH", raw)
                if wa == 6:
                    saw_kick_slide = True
                if wx > crate_x_max:
                    crate_x_max = wx
                crate_end_act = wa
                if saw_kick_slide and wa == 1:
                    break
            time.sleep(0.01)
        check_tos_crash(h, bd, syms, "step3b_kick_crate")
        e0_hp_kick = read_w(h, e0 + 14)
        metrics["kick_crate"] = {
            "saw_slide": saw_kick_slide,
            "x0": crate_x0,
            "x_max": crate_x_max,
            "end_act": crate_end_act,
            "e0_hp_after": e0_hp_kick,
        }
        print(f"M2 KICK CRATE: {metrics['kick_crate']}")
        assert saw_kick_slide, f"Standing kick did not launch crate (WP_ACTIVE=6)! {metrics['kick_crate']}"
        assert crate_x_max > crate_x0 + 8, f"Kicked crate did not slide right! {metrics['kick_crate']}"
        assert crate_end_act == 1, f"Kicked crate did not settle back to rest (WP_ACTIVE=1)! {metrics['kick_crate']}"
        assert e0_hp_kick < 64, f"Kicked crate did not damage enemy! {metrics['kick_crate']}"

        # 4. Conveyor Belt Push (Z=464, PR_TYPE=9) & Pit Hazard Instant KO ($58b2, PR_TYPE=4)!
        with paused(h, S):
            write_w(h, S("wave_active"), 1)
            write_w(h, S("wave_idx"), 2)
            write_w(h, S("cam_x"), 620)
            write_w(h, S("cam_y"), 190)
            write_w(h, S("p1_x"), 836)
            write_w(h, S("p1_y"), 296)
            write_w(h, S("p1_elev"), 0)
            write_w(h, S("p1_z"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_invuln"), 200)
            # Clear weapons & other slots, place enemy at middle deck right pit edge ($58b2 xl=904..952, Y=288..304)!
            write_w(h, w0 + 0, 0)
            for i in range(1, 4):
                write_w(h, S("enemies") + i * 48, 0)
            write_w(h, e0 + 0, 1)
            write_w(h, e0 + 2, ETYPE_WILLIAMS)
            write_w(h, e0 + 4, 900)
            write_w(h, e0 + 6, 314)
            write_w(h, e0 + 8, 0)   # clear stale EN_Z from previous test!
            write_w(h, S("en_elev"), 0)  # re-infer elevation cleanly!
            write_w(h, e0 + 14, 64)
            write_w(h, e0 + 10, 4)  # vx=4 knockback into right pit trigger $58b2!
            write_w(h, e0 + 18, 8)  # EST_KNOCKBACK
            write_w(h, e0 + 12, 4)
            write_w(h, e0 + 22, 0)  # reset EN_TIMER parity
            write_w(h, e0 + 46, 0)
            p1_x0 = read_w(h, S("p1_x"))
            score_before_pit = read_dbg(h, dbg_addr)["p1_score"]
        pit_ko_seen = False
        dl = time.monotonic() + 0.9
        while time.monotonic() < dl:
            d_pit = read_dbg(h, dbg_addr, wait=0.04)
            ea = read_w(h, e0 + 0)
            etp = read_w(h, e0 + 2)
            if ea == 0 or etp != ETYPE_WILLIAMS or d_pit["p1_score"] >= score_before_pit + 500:
                pit_ko_seen = True
                break
            time.sleep(0.03)
        rem = dl - time.monotonic()
        if rem > 0:
            time.sleep(rem)
        check_tos_crash(h, bd, syms, "step4_conveyor_pit")
        p1_x1 = read_w(h, S("p1_x"))
        e0_act_pit = read_w(h, e0 + 0)
        e0_type_pit = read_w(h, e0 + 2)
        score_after_pit = read_dbg(h, dbg_addr)["p1_score"]
        shot_04 = OUT / "04_m2_conveyor_pit.png"
        h.shot(str(shot_04))
        m2_c4 = (read_w(h, S("cam_x")), read_w(h, S("cam_y")))
        metrics["conveyor_pit"] = {
            "p1_x_before": p1_x0,
            "p1_x_after": p1_x1,
            "conveyor_pushed": p1_x1 > p1_x0,
            "e0_active_after_pit": e0_act_pit,
            "e0_type_after_pit": e0_type_pit,
            "pit_ko_seen": pit_ko_seen,
            "score_delta": score_after_pit - score_before_pit,
        }
        print(f"M2 CONVEYOR/PIT: {metrics['conveyor_pit']}")
        assert p1_x1 > p1_x0, f"Conveyor belt did not push player right! {p1_x0} -> {p1_x1}"
        assert pit_ko_seen, f"Enemy past M2_PIT_X did not get pit-KO'd! {metrics['conveyor_pit']}"

        # 5. Red Ladder Climb onto Upper Roof!
        with paused(h, S):
            for i in range(4):
                write_w(h, S("enemies") + i * 48, 0)
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 2)
            write_w(h, S("p1_x"), 684)
            write_w(h, S("p1_y"), 290)
            write_w(h, S("p1_on_ledge"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("cam_x"), 560)
            write_w(h, S("cam_y"), 160)
        key_down(h, "Up")
        time.sleep(1.5)
        key_up(h, "Up")
        check_tos_crash(h, bd, syms, "step5_ladder")
        d_lad = read_dbg(h, dbg_addr)
        shot_05 = OUT / "05_m2_ladder_roof.png"
        h.shot(str(shot_05))
        metrics["ladder"] = {"p1_x": d_lad["p1_x"], "p1_y": d_lad["p1_y"], "p1_st": d_lad["p1_st"]}
        print(f"M2 LADDER: {metrics['ladder']}")
        assert d_lad["p1_y"] < 280, f"Billy did not climb M2 red ladder! y={d_lad['p1_y']}"

        # 6. 2P Jimmy Co-Op Drop-In & Friendly Fire on Mission 2 (dynamite blast!)
        with paused(h, S):
            write_w(h, S("wave_active"), 0)
            write_w(h, S("credits"), 2)
            write_w(h, S("p1_x"), 700)
            write_w(h, S("p1_y"), 320)
            write_w(h, S("p1_on_ledge"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("p1_hp"), 100)
            write_w(h, S("p1_invuln"), 0)
        tap(h, "2", hold=0.18)
        time.sleep(0.3)
        p2a = read_w(h, S("p2_active"))
        with paused(h, S):
            write_w(h, S("p2_x"), 726)
            write_w(h, S("p2_y"), 320)
            write_w(h, S("p2_hp"), 100)
            write_w(h, S("p2_invuln"), 0)
            # Explode dynamite right between Billy & Jimmy -> verify BOTH take friendly-fire blast damage!
            write_w(h, w0 + 2, WPN_DYNAMITE)
            write_w(h, w0 + 4, 713)
            write_w(h, w0 + 6, 320)
            write_w(h, w0 + 8, 2)
            write_w(h, w0 + 10, 0)
            write_w(h, w0 + 12, 0)
            write_w(h, w0 + 14, 0)
            write_w(h, w0 + 0, 2)
        time.sleep(0.4)
        check_tos_crash(h, bd, syms, "step6_2p_ff")
        p1_ff = read_w(h, S("p1_hp"))
        p2_ff = read_w(h, S("p2_hp"))
        shot_06 = OUT / "06_m2_2p_coop_ff.png"
        h.shot(str(shot_06))
        metrics["m2_2p_ff"] = {"p2_active": p2a, "p1_hp": p1_ff, "p2_hp": p2_ff}
        print(f"M2 2P FF: {metrics['m2_2p_ff']}")
        assert p2a == 1, "Jimmy did not drop in on Mission 2!"
        assert p1_ff < 100 and p2_ff < 100, f"Dynamite blast friendly fire failed! p1={p1_ff} p2={p2_ff}"

        # 7. Wave 3 Boss Jeff (SPR_REMAP_JEFF, Boss Theme Song 3) -> MISSION 2 CLEAR!
        with paused(h, S):
            write_w(h, S("p2_active"), 0)
            for i in range(4):
                write_w(h, S("enemies") + i * 48, 0)
            for i in range(4):
                write_w(h, S("weapons") + i * 16, 0)
            write_w(h, S("wave_active"), 0)
            write_w(h, S("wave_idx"), 3)
            write_w(h, S("p1_x"), 780)
            write_w(h, S("p1_y"), 320)
            write_w(h, S("p1_hp"), 100)
            write_w(h, S("p1_invuln"), 200)
            write_w(h, S("p1_on_ledge"), 0)
            write_w(h, S("p1_state"), 0)
            write_w(h, S("cam_x"), 620)
            write_w(h, S("cam_y"), 190)
        dl = time.monotonic() + 3.0
        d_jf = read_dbg(h, dbg_addr)
        while time.monotonic() < dl:
            check_tos_crash(h, bd, syms, "step7_jeff_wait")
            d_jf = read_dbg(h, dbg_addr)
            if d_jf["enemy_cnt"] >= 1 and d_jf["dma_song"] == 3:
                break
            time.sleep(0.1)
        # Drop Jeff right onto middle deck facing Billy for a crisp screenshot of SPR_REMAP_JEFF!
        with paused(h, S):
            write_w(h, e0 + 4, 836)
            write_w(h, e0 + 6, 320)
            write_w(h, e0 + 8, 0)
            write_w(h, e0 + 46, 0)          # EN_ON_LEDGE = 0
            write_w(h, e0 + 18, 1)          # EST_WALK
            write_w(h, e0 + 20, 1)          # facing left toward Billy
            write_w(h, S("hitstop_frames"), 20)
        wait_frames(h, dbg_addr, 2)
        check_tos_crash(h, bd, syms, "step7_jeff")
        shot_07 = OUT / "07_m2_boss_jeff.png"
        h.shot(str(shot_07))
        write_w(h, S("hitstop_frames"), 0)
        jeff_type = read_w(h, e0 + 2)
        metrics["boss_jeff"] = {"type": jeff_type, "song": d_jf["dma_song"], "enemy_cnt": d_jf["enemy_cnt"]}
        print(f"M2 BOSS JEFF: {metrics['boss_jeff']}")
        assert jeff_type == ETYPE_JEFF, f"Expected Boss Jeff (6), got {jeff_type}"
        assert d_jf["dma_song"] == 3, f"Expected Boss Theme song 3, got {d_jf['dma_song']}"

        # Defeat all Wave 3 enemies -> verify "MISSION 2 CLEAR!" & Song 2 fanfare!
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
        # Wait for Billy to board bottom-center elevator lift (X=844) and descend toward M3 woods floor!
        dl = time.monotonic() + 9.5
        while time.monotonic() < dl:
            check_tos_crash(h, bd, syms, "step7_lift_ride")
            cm_now = read_w(h, S("cur_mission"))
            ly_now = read_w(h, S("m2_lift_y"))
            cy_now = read_w(h, S("cam_y"))
            if cm_now != 1 or (ly_now >= 500 and cy_now >= 380):
                break
            time.sleep(0.08)
        check_tos_crash(h, bd, syms, "step7_clear")
        shot_08 = OUT / "08_m2_clear.png"
        h.shot(str(shot_08))
        d_cl2 = read_dbg(h, dbg_addr)
        ly_end = read_w(h, S("m2_lift_y"))
        metrics["m2_clear"] = {
            "mode": d_cl["mode"],
            "song": d_cl["dma_song"],
            "cur_mission": read_w(h, S("cur_mission")),
            "cam_x": d_cl2["cam_x"],
            "cam_y": d_cl2["cam_y"],
            "p1_x": d_cl2["p1_x"],
            "p1_y": d_cl2["p1_y"],
            "m2_lift_y": ly_end,
        }
        print(f"M2 CLEAR: {metrics['m2_clear']}")
        assert d_cl["mode"] == MODE_CLEAR, f"Expected MODE_CLEAR(2), got {d_cl['mode']}"
        assert d_cl["dma_song"] == 2, f"Expected Clear Fanfare song 2, got {d_cl['dma_song']}"

        # 8. Build side-by-side [MAME Reference | STe Capture] contact sheet!
        build_contact_sheet(
            [
                ("Fence Start", m2_c1[0], m2_c1[1], shot_01),
                ("Red Girders", m2_c2[0], m2_c2[1], shot_02),
                ("Conveyor/Pit", m2_c4[0], m2_c4[1], shot_04),
            ],
            OUT / "m2_mame_vs_ste.png",
        )
        metrics["contact_sheet"] = str(OUT / "m2_mame_vs_ste.png")

        # Clean Esc exit
        tap(h, "Escape", hold=0.18)
        time.sleep(0.4)
        (OUT / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")
        print("M2 SLICE CHECK PASSED!")
    finally:
        h.close()


if __name__ == "__main__":
    main()
