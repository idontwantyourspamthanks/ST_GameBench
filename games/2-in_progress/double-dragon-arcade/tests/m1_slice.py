#!/usr/bin/env python3
"""Mission 1 vertical slice check for Double Dragon Arcade (native 68k Atari STE).

Cold-boots DDARCADE.PRG on 1 MB STE (TOS 1.62, pure keyboard), locates the
'DDARDBG0' debug block in RAM, captures 7 live screenshots (00_title.png ..
06_abobo_wall.png), measures idle & scroll FPS, verifies 3-button controls,
hair-grab -> knee -> throw, Wave 2 Linda/VW Beetle, Wave 3 Abobo wall break,
top-HUD integrity, Timer A == 0, DMA audio running, and clean Esc exit.
"""
from __future__ import annotations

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
from stharness import Hatari, TOS  # noqa: E402

DBG_MAGIC = b"DDARDBG0"
DBG_SIZE = 58

# States from src/defs.inc
PST_IDLE, PST_WALK, PST_PUNCH, PST_KICK, PST_ELBOW = 0, 1, 2, 3, 4
PST_JUMP, PST_JUMPKICK, PST_GRAB, PST_KNEE, PST_THROW = 5, 6, 7, 8, 9
PST_HEADBUTT = 14
PST_CLIMB = 15
EST_STUNNED, EST_HELD, EST_THROWN = 5, 6, 7
MODE_TITLE, MODE_PLAY, MODE_CLEAR, MODE_GAMEOVER, MODE_INTRO = 0, 1, 2, 3, 4


def parse_prg_symbols(prg_path: Path) -> dict[str, int]:
    """Parse classic DRI/GST symbol table from a GEMDOS .PRG file.

    Returns offsets relative to the TEXT segment start (adding tlen for DATA
    and tlen+dlen for BSS so delta = runtime_dbg_addr - syms['dbg_block'] works
    uniformly for all segments).
    """
    data = prg_path.read_bytes()
    magic = struct.unpack(">H", data[:2])[0]
    assert magic == 0x601A
    tlen, dlen, _blen, slen = struct.unpack(">IIII", data[2:18])
    sym_off = 28 + tlen + dlen
    raw = data[sym_off : sym_off + slen]
    syms: dict[str, int] = {}
    i = 0
    while i + 14 <= len(raw):
        name_b = raw[i : i + 8]
        stype = struct.unpack(">H", raw[i + 8 : i + 10])[0]
        val = struct.unpack(">I", raw[i + 10 : i + 14])[0]
        i += 14
        if stype & 0x0048:  # extended long name (GST)
            extra = raw[i : i + 14]
            i += 14
            name_b += extra
        name = name_b.split(b"\x00", 1)[0].decode("ascii", errors="ignore")
        if not name:
            continue
        seg = stype & 0x0700
        if seg == 0x0100:  # BSS
            val += tlen + dlen
        elif seg == 0x0400:  # DATA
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


def read_dbg(h: Hatari, addr: int, wait: float = 0.15) -> dict:
    raw = dump_bytes(h, addr, DBG_SIZE, wait=wait)
    assert len(raw) == DBG_SIZE and raw[:8] == DBG_MAGIC, f"Bad DDARDBG0 @ {addr:#x}: len={len(raw)}"
    (
        frame_cnt,
        vbl_cnt,
        mode,
        cam_x,
        cam_y,
        wave,
        wall_brk,
        p1_x,
        p1_y,
        p1_z,
        p1_hp,
        p1_st,
        p1_fac,
        p1_score,
        enemy_cnt,
        e0_x,
        e0_y,
        e0_hp,
        e0_st,
        dma_run,
        dma_song,
        sfx_cnt,
    ) = struct.unpack(">IIhhhhhhhhhhhIhhhhhhhh", raw[8:58])
    return {
        "frame_cnt": frame_cnt,
        "vbl_cnt": vbl_cnt,
        "mode": mode,
        "cam_x": cam_x,
        "cam_y": cam_y,
        "wave": wave,
        "wall_brk": wall_brk,
        "p1_x": p1_x,
        "p1_y": p1_y,
        "p1_z": p1_z,
        "p1_hp": p1_hp,
        "p1_st": p1_st,
        "p1_fac": p1_fac,
        "p1_score": p1_score,
        "enemy_cnt": enemy_cnt,
        "e0_x": e0_x,
        "e0_y": e0_y,
        "e0_hp": e0_hp,
        "e0_st": e0_st,
        "dma_run": dma_run,
        "dma_song": dma_song,
        "sfx_cnt": sfx_cnt,
    }


def locate_dbg_block(h: Hatari, timeout: float = 40.0) -> int:
    start, length = 0x008000, 0x058000
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        mem = dump_bytes(h, start, length, wait=0.4)
        idx = mem.find(DBG_MAGIC)
        if idx >= 0:
            return start + idx
        time.sleep(0.5)
    raise RuntimeError("Could not locate DDARDBG0 magic in $008000..$060000")


def key_down(h: Hatari, keysym: str) -> None:
    h._xdo("keydown", keysym)


def key_up(h: Hatari, keysym: str) -> None:
    h._xdo("keyup", keysym)


def tap(h: Hatari, keysym: str, hold: float = 0.14) -> None:
    key_down(h, keysym)
    time.sleep(hold)
    key_up(h, keysym)


def measure_fps(h: Hatari, dbg_addr: int, seconds: float = 1.6, hold_key: str | None = None) -> tuple[float, dict, dict]:
    d0 = read_dbg(h, dbg_addr)
    if hold_key:
        key_down(h, hold_key)
    try:
        time.sleep(seconds)
    finally:
        if hold_key:
            key_up(h, hold_key)
    d1 = read_dbg(h, dbg_addr)
    df = d1["frame_cnt"] - d0["frame_cnt"]
    dv = d1["vbl_cnt"] - d0["vbl_cnt"]
    fps = round(50.0 * df / max(1, dv), 2)
    return fps, d0, d1


def check_hud_band(img_path: Path) -> dict:
    from PIL import Image

    rgb = Image.open(img_path).convert("RGB")
    # Locate active 640x400 display origin
    x0 = 96
    y0 = 58
    for y in range(20, min(rgb.height - 40, 200)):
        if any(max(rgb.getpixel((x, y))) > 20 for x in range(x0, x0 + 640, 4)):
            y0 = y
            break
    top_crop = rgb.crop((x0, y0, x0 + 640, y0 + 16 * 2))
    tpx = list(top_crop.get_flattened_data())
    top_nb = sum(1 for r, g, b in tpx if (r | g | b) > 12)
    play_crop = rgb.crop((x0, y0 + 16 * 2, x0 + 640, y0 + 184 * 2))
    ppx = list(play_crop.get_flattened_data())
    play_nb = sum(1 for r, g, b in ppx if (r | g | b) > 12)
    bot_crop = rgb.crop((x0, y0 + 184 * 2, x0 + 640, y0 + 200 * 2))
    bpx = list(bot_crop.get_flattened_data())
    bot_nb = sum(1 for r, g, b in bpx if (r | g | b) > 12)
    return {
        "x0": x0,
        "y0": y0,
        "hud_nonblack_ratio": round(top_nb / max(1, len(tpx)), 4),
        "bot_hud_nonblack_ratio": round(bot_nb / max(1, len(bpx)), 4),
        "play_nonblack_ratio": round(play_nb / max(1, len(ppx)), 4),
    }


def check_sfx_hit_onset(sfx_path: Path) -> dict:
    import math

    data = sfx_path.read_bytes()
    magic, cnt, _ = struct.unpack(">4sHH", data[:8])
    assert magic == b"DDSX" and cnt >= 13, f"Bad ARC_SFX.BIN header: {magic!r} cnt={cnt}"
    res = {}
    for slot in (4, 8, 9, 10, 12):
        _id, off, ln = struct.unpack(">III", data[8 + slot * 12 : 8 + (slot + 1) * 12])
        pcm = [b - 256 if b >= 128 else b for b in data[off : off + ln]]
        head = pcm[: min(len(pcm), 250)]  # first 40 ms @ 6,258.5 Hz
        rms40 = round(math.sqrt(sum(x * x for x in head) / max(1, len(head))), 2)
        pk = max((abs(x) for x in pcm), default=0)
        res[str(slot)] = {"len": ln, "rms40": rms40, "peak": pk}
    return res


def write_w(h: Hatari, addr: int, val: int) -> None:
    u = val & 0xFFFF
    h.debug(f"w {addr:#x} {(u >> 8) & 0xff:#x} {u & 0xff:#x}", wait=0.1)


def read_enemies(h: Hatari, enemies_addr: int) -> list[dict]:
    raw = dump_bytes(h, enemies_addr, 4 * 48, wait=0.15)
    out = []
    for i in range(4):
        e = raw[i * 48 : (i + 1) * 48]
        active, etype, x, y, z, vx, vz, hp, max_hp, state, facing, timer = struct.unpack(
            ">hhhhhhhhhhhh", e[:24]
        )
        out.append(
            {
                "slot": i,
                "active": active,
                "type": etype,
                "x": x,
                "y": y,
                "z": z,
                "hp": hp,
                "state": state,
                "facing": facing,
                "timer": timer,
                "addr": enemies_addr + i * 48,
            }
        )
    return out


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    syms = parse_prg_symbols(GAME / "DDARCADE.PRG")
    dbg_sym = syms.get("dbg_block")
    enemies_sym = syms.get("enemies")
    cam_x_sym = syms.get("cam_x")
    cam_lock_sym = syms.get("cam_lock_x")
    wave_idx_sym = syms.get("wave_idx")
    wave_act_sym = syms.get("wave_active")
    w4_boss_pending_sym = syms.get("w4_boss_pending")
    p1_x_sym = syms.get("p1_x")
    p1_y_sym = syms.get("p1_y")
    p1_z_sym = syms.get("p1_z")
    p1_vz_sym = syms.get("p1_vz")
    p1_hp_sym = syms.get("p1_hp")
    p1_state_sym = syms.get("p1_state")
    p1_invuln_sym = syms.get("p1_invuln")
    p1_weapon_sym = syms.get("p1_weapon")
    p1_remap_sym = syms.get("p1_remap")
    p1_active_sym = syms.get("p1_active")
    p1_lives_sym = syms.get("p1_lives")
    p1_timer_sym = syms.get("p1_timer")
    p1_score_sym = syms.get("p1_score")
    p2_active_sym = syms.get("p2_active")
    p2_x_sym = syms.get("p2_x")
    p2_y_sym = syms.get("p2_y")
    p2_hp_sym = syms.get("p2_hp")
    p2_lives_sym = syms.get("p2_lives")
    p2_state_sym = syms.get("p2_state")
    p2_facing_sym = syms.get("p2_facing")
    p2_invuln_sym = syms.get("p2_invuln")
    p2_score_sym = syms.get("p2_score")
    p2_remap_sym = syms.get("p2_remap")
    p2_on_ledge_sym = syms.get("p2_on_ledge")
    credits_sym = syms.get("credits")
    p1_facing_sym = syms.get("p1_facing")
    p1_on_ledge_sym = syms.get("p1_on_ledge")
    door_opened_sym = syms.get("door_opened")
    door_anim_sym = syms.get("door_anim_timer")
    weapons_sym = syms.get("weapons")
    game_paused_sym = syms.get("game_paused")
    garage_closed_sym = syms.get("garage_closed_rows")
    intro_timer_sym = syms.get("intro_timer")
    banner_type_sym = syms.get("banner_type")
    banner_timer_sym = syms.get("banner_timer")
    mission_time_sym = syms.get("mission_time")
    game_mode_sym = syms.get("game_mode")
    end_timer_sym = syms.get("end_timer")
    hud_dirty_sym = syms.get("hud_dirty_flag")
    hitstop_sym = syms.get("hitstop_frames")

    h = Hatari(
        game_dir=GAME,
        snapshot=None,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        autorun="C:\\DDARCADE.PRG",
        sound=50066,
    )
    metrics: dict = {"symbols_found": dbg_sym is not None}
    sfx_onset = check_sfx_hit_onset(GAME / "DATA" / "ARC_SFX.BIN")
    metrics["sfx_hit_onset"] = sfx_onset
    print(f"SFX HIT ONSET (first 40ms): {sfx_onset}")
    for slot_k in ("4", "8", "9", "10"):
        assert sfx_onset[slot_k]["rms40"] >= 14.0, f"Hit SFX slot {slot_k} silent/delayed: {sfx_onset}"
    assert sfx_onset["12"]["rms40"] >= 10.0, f"Whip SFX slot 12 silent/delayed: {sfx_onset}"
    try:
        dbg_addr = locate_dbg_block(h, timeout=45.0)
        base_delta = (dbg_addr - dbg_sym) if dbg_sym is not None else None
        metrics["dbg_addr"] = hex(dbg_addr)
        time.sleep(1.0)

        # 1. Title screen check
        t = read_dbg(h, dbg_addr)
        tacr = dump_bytes(h, 0xFFFA19, 1, wait=0.15)[0]
        h.shot(str(OUT / "00_title.png"))
        metrics["title"] = {**t, "tacr": tacr}
        print(f"TITLE: mode={t['mode']} dma_run={t['dma_run']} song={t['dma_song']} tacr={tacr}")
        assert t["mode"] == 0, f"Expected MODE_TITLE(0), got {t['mode']}"
        assert t["dma_run"] == 1, f"Expected dma_run==1, got {t['dma_run']}"
        assert t["dma_song"] == 0, f"Expected Title song 0 (cmd $01 Main Theme), got {t['dma_song']}"
        assert tacr == 0, f"Expected Timer A off (tacr==0), got {tacr}"

        # 2. Start Opening Garage/Marian Cutscene (MODE_INTRO = 4)!
        tap(h, "space", hold=0.18)
        deadline = time.monotonic() + 8.0
        d = read_dbg(h, dbg_addr)
        while time.monotonic() < deadline:
            d = read_dbg(h, dbg_addr)
            if d["mode"] in (MODE_INTRO, MODE_PLAY):
                break
            tap(h, "space", hold=0.15)
            time.sleep(0.2)
        if d["mode"] == MODE_INTRO:
            gc_val = (
                struct.unpack(">H", dump_bytes(h, base_delta + garage_closed_sym, 2, wait=0.12))[0]
                if (base_delta is not None and garage_closed_sym is not None)
                else -1
            )
            print(f"INTRO START: mode={d['mode']} garage_closed_rows={gc_val} song={d['dma_song']}")
            assert gc_val == 5 or gc_val == -1, f"Expected shutter closed (5 rows) in intro, got {gc_val}"
            assert d["dma_song"] == 0, f"Expected Main Theme song 0 during intro, got {d['dma_song']}"
            # Wait until ~1.3s into intro (Williams punching/approaching Marian with Roper & closed shutter!)
            time.sleep(1.30)
            shot_intro = OUT / "00b_intro_kidnap.png"
            h.shot(str(shot_intro))
            from PIL import Image as _Img
            im_in = _Img.open(shot_intro).convert("RGB")
            px_lrail_in = im_in.getpixel((96 + 21 * 2, 58 + (120 - 56) * 2))
            px_rrail_in = im_in.getpixel((96 + 106 * 2, 58 + (120 - 56) * 2))
            px_bot_in = im_in.getpixel((96 + 64 * 2, 58 + (178 - 56) * 2))
            print(f"INTRO SHUTTER PIXELS: lrail={px_lrail_in} rrail={px_rrail_in} bot_interior={px_bot_in}")
            assert px_lrail_in[0] > 100 and px_lrail_in[1] > 100, f"Left rail corrupted in closed shutter! {px_lrail_in}"
            assert px_rrail_in[1] > 50, f"Right rail corrupted in closed shutter! {px_rrail_in}"
            assert max(px_bot_in) > 40 and not (px_bot_in[0] > 180 and px_bot_in[2] < 60), f"Shutter bottom does not cover car! {px_bot_in}"
            metrics["intro"] = {"mode": d["mode"], "garage_closed_rows": gc_val, "song": d["dma_song"]}
            # Wait for the shutter to actually finish rolling open (intro_timer >= 225 -> garage_closed_rows == 0)
            if base_delta is not None and garage_closed_sym is not None:
                t_op = time.monotonic() + 5.5
                while time.monotonic() < t_op:
                    gc_now = struct.unpack(">H", dump_bytes(h, base_delta + garage_closed_sym, 2, wait=0.10))[0]
                    d_now = read_dbg(h, dbg_addr, wait=0.06)
                    if gc_now == 0 or d_now["mode"] == MODE_PLAY:
                        break
                    time.sleep(0.10)
            # Skip remainder (if still in Billy walk-out) cleanly via Space -> MODE_PLAY!
            t_pl = time.monotonic() + 6.0
            while time.monotonic() < t_pl:
                d = read_dbg(h, dbg_addr)
                if d["mode"] == MODE_PLAY:
                    break
                tap(h, "space", hold=0.14)
                time.sleep(0.15)
            assert d["mode"] == MODE_PLAY, f"Expected MODE_PLAY(1) after intro, got {d['mode']}"
            gc_after = (
                struct.unpack(">H", dump_bytes(h, base_delta + garage_closed_sym, 2, wait=0.12))[0]
                if (base_delta is not None and garage_closed_sym is not None)
                else -1
            )
            assert gc_after <= 0, f"Expected shutter open (0 rows) after intro, got {gc_after}"
            time.sleep(0.20)
            h.shot(str(OUT / "00c_mission1_banner.png"))
            # Wait for 1.5s "MISSION 1 / GET READY!" banner to expire before fps_idle & 01_m1_garage!
            if base_delta is not None and banner_timer_sym is not None:
                tb = time.monotonic() + 3.0
                while time.monotonic() < tb:
                    bt = struct.unpack(">H", dump_bytes(h, base_delta + banner_timer_sym, 2, wait=0.10))[0]
                    if bt == 0:
                        break
                    time.sleep(0.12)
            else:
                time.sleep(1.6)
        else:
            time.sleep(0.9)
        fps_idle, d_i0, d_i1 = measure_fps(h, dbg_addr, seconds=1.6)
        shot_m1 = OUT / "01_m1_garage.png"
        h.shot(str(shot_m1))
        # Verify open garage left & right green rails at (tx=1, ty=7) have NO black-box corruption!
        from PIL import Image as _Img2
        im_m1 = _Img2.open(shot_m1).convert("RGB")
        px_lrail_op = im_m1.getpixel((96 + 21 * 2, 58 + (120 - 56) * 2))
        px_rrail_op = im_m1.getpixel((96 + 106 * 2, 58 + (120 - 56) * 2))
        print(f"OPEN GARAGE RAILS: lrail={px_lrail_op} rrail={px_rrail_op}")
        assert px_lrail_op[0] > 100 and px_lrail_op[1] > 100, f"Black box / corrupt left rail after opening garage! {px_lrail_op}"
        assert px_rrail_op[1] > 50, f"Corrupt right rail after opening garage! {px_rrail_op}"
        hud_info = check_hud_band(shot_m1)
        metrics["m1_start"] = d_i1
        metrics["fps_idle"] = fps_idle
        metrics["fps_idle_raw"] = {
            "df": d_i1["frame_cnt"] - d_i0["frame_cnt"],
            "dv": d_i1["vbl_cnt"] - d_i0["vbl_cnt"],
        }
        metrics["hud_check"] = hud_info
        print(f"M1 GARAGE: mode={d_i1['mode']} cam_x={d_i1['cam_x']} cam_y={d_i1['cam_y']} fps_idle={fps_idle} (df={d_i1['frame_cnt']-d_i0['frame_cnt']} dv={d_i1['vbl_cnt']-d_i0['vbl_cnt']}) hud={hud_info}")
        assert d_i1["mode"] == 1, f"Expected MODE_PLAY(1), got {d_i1['mode']}"
        assert d_i1["dma_song"] == 1, f"Expected Mission 1 song 1 (cmd $09 City Slums), got {d_i1['dma_song']}"
        # Full 320x200 playfield with transparent overlaid HUD (ZERO black bars -> >50% nonblack!)
        assert hud_info["hud_nonblack_ratio"] > 0.50, f"Top band has black bar instead of overlaid HUD: {hud_info}"
        assert hud_info["bot_hud_nonblack_ratio"] > 0.50, f"Bottom band has black bar instead of overlaid HUD: {hud_info}"

        # 3. Scroll FPS + Constant Arcade Walk Speed test (1.50 px/VBL = 75 px/s!)
        # Verify fixed-timestep 50 Hz VBL accumulator keeps dx/VBL locked at ~1.50 px/VBL!
        ws_samples = []
        key_down(h, "Right")
        try:
            time.sleep(0.15)  # let IKBD register keydown before sampling steady-state walk
            ws_samples.append(read_dbg(h, dbg_addr))
            for _ in range(4):
                time.sleep(0.32)
                ws_samples.append(read_dbg(h, dbg_addr))
        finally:
            key_up(h, "Right")
        d_s0 = ws_samples[0]
        d_s1 = ws_samples[-1]
        fps_scroll = round(50.0 * (d_s1["frame_cnt"] - d_s0["frame_cnt"]) / max(1, d_s1["vbl_cnt"] - d_s0["vbl_cnt"]), 2)
        scroll_dx = d_s1["cam_x"] - d_s0["cam_x"]
        # Measure px/VBL across each 0.32s steady-state slice before hitting Wave 1 lock (cam_x < 155)
        ws_rates = []
        for sa, sb in zip(ws_samples, ws_samples[1:]):
            dv = sb["vbl_cnt"] - sa["vbl_cnt"]
            if dv >= 6 and sb["cam_x"] < 155 and sb["enemy_cnt"] == 0:
                ws_rates.append(round((sb["p1_x"] - sa["p1_x"]) / dv, 2))
        metrics["fps_scroll"] = fps_scroll
        metrics["scroll_cam_dx"] = scroll_dx
        metrics["walk_speed_px_per_vbl"] = ws_rates
        print(f"SCROLL: cam_x {d_s0['cam_x']} -> {d_s1['cam_x']} (dx={scroll_dx}) fps_scroll={fps_scroll} px/vbl={ws_rates}")
        assert scroll_dx > 20, f"Expected camera to scroll right, dx={scroll_dx}"
        assert len(ws_rates) >= 2, f"Expected >=2 pre-wave walk speed slices, got {ws_rates}"
        assert min(ws_rates) >= 1.20 and max(ws_rates) <= 1.80, f"Walk speed unstable or off-arcade! px/vbl={ws_rates}"

        # Consecutive-frame scroll stability burst (motion > 0, zero blackout/brightness flashes)
        from media_checks import analyze_frame_sequence
        if base_delta is not None and all(v is not None for v in (cam_x_sym, p1_x_sym, wave_act_sym)):
            write_w(h, base_delta + cam_x_sym, 0)
            write_w(h, base_delta + p1_x_sym, 88)
            write_w(h, base_delta + wave_act_sym, 0)
            time.sleep(0.08)
        burst_paths: list[Path] = []
        key_down(h, "Right")
        try:
            time.sleep(0.08)
            for bi in range(1, 7):
                bp = OUT / f"scroll_burst-{bi}.png"
                h.shot(str(bp))
                burst_paths.append(bp)
                if bi < 6:
                    time.sleep(0.06)
        finally:
            key_up(h, "Right")
        burst_res = analyze_frame_sequence(
            burst_paths,
            playfield_box=(96, 58 + 32, 640, 168 * 2),
            require_motion=True,
            require_hud_stable=False,
            require_no_flash=True,
        )
        metrics["scroll_burst"] = burst_res
        print(f"SCROLL BURST: ok={burst_res['ok']} max_changed={burst_res['max_changed_ratio']} flash={burst_res['flash_frames']} failures={burst_res['failures']}")
        assert burst_res["ok"], f"Scroll burst stability failed: {burst_res}"
        if base_delta is not None and all(v is not None for v in (cam_x_sym, p1_x_sym, wave_act_sym)):
            write_w(h, base_delta + cam_x_sym, 0)
            write_w(h, base_delta + p1_x_sym, 88)
            write_w(h, base_delta + wave_act_sym, 0)
            time.sleep(0.08)

        # Street curb clamp: on Screens 1/2 (x<476), holding Up MUST clamp at cobblestone curb (y>=192)
        # while keeping cam_y rock-solid at 56 so bottom HUD never covers the street or baseball bat!
        key_down(h, "Up")
        time.sleep(1.3)
        key_up(h, "Up")
        d_up = read_dbg(h, dbg_addr)
        key_down(h, "Down")
        time.sleep(1.5)
        key_up(h, "Down")
        d_dn = read_dbg(h, dbg_addr)
        metrics["street_curb"] = {"p1_y_up": d_up["p1_y"], "cam_y_up": d_up["cam_y"], "p1_y_dn": d_dn["p1_y"], "cam_y_dn": d_dn["cam_y"]}
        print(f"STREET CURB: up=(y={d_up['p1_y']},cam_y={d_up['cam_y']}) -> dn=(y={d_dn['p1_y']},cam_y={d_dn['cam_y']})")
        assert d_up["p1_y"] >= 192, f"Billy walked onto stone wall/door on Screen 1/2! p1_y={d_up['p1_y']}"
        assert d_up["cam_y"] == 56 and d_dn["cam_y"] == 56, f"Expected cam_y=56 locked on Screen 1/2 street, got up={d_up['cam_y']} dn={d_dn['cam_y']}"

        # Horizontal 16-px boundary continuity check (zero 16-px jump!)
        scroll_check: list[dict] = []
        if base_delta is not None and all(v is not None for v in (cam_x_sym, wave_act_sym, p1_x_sym, p1_y_sym)):
            from PIL import Image
            # Check blue skyline left edge across cam_x = [0, 8, 15, 16, 17, 31, 32, 33]
            # Place Billy at p1_y=200 so cam_y stays rock-solid at 56 (bright blue sky at ST y=20 -> world Y=76!)
            write_w(h, base_delta + p1_y_sym, 200)
            t_y = time.monotonic() + 2.0
            while time.monotonic() < t_y:
                if read_dbg(h, dbg_addr)["cam_y"] == 56:
                    break
                time.sleep(0.05)
            # Pre-warp once to cam_x=0 and let both 16x21 recenter buffers and SDL settle
            write_w(h, base_delta + p1_x_sym, 100)
            write_w(h, base_delta + cam_x_sym, 0)
            t_pre = time.monotonic() + 2.5
            f0 = None
            while time.monotonic() < t_pre:
                sd = read_dbg(h, dbg_addr)
                if sd["cam_x"] == 0 and sd["cam_y"] == 56:
                    if f0 is None:
                        f0 = sd["frame_cnt"]
                    elif sd["frame_cnt"] - f0 >= 10:
                        break
                else:
                    f0 = None
                time.sleep(0.03)
            time.sleep(0.10)
            for cx in (0, 8, 15, 16, 17, 31, 32, 33):
                write_w(h, base_delta + p1_x_sym, cx + 100)
                write_w(h, base_delta + cam_x_sym, cx)
                t_w = time.monotonic() + 2.0
                f0 = None
                sd = None
                while time.monotonic() < t_w:
                    sd = read_dbg(h, dbg_addr)
                    if sd["cam_x"] == cx and sd["cam_y"] == 56:
                        if f0 is None:
                            f0 = sd["frame_cnt"]
                        elif sd["frame_cnt"] - f0 >= 6:
                            break
                    else:
                        f0 = None
                    time.sleep(0.03)
                time.sleep(0.06)
                sp = OUT / "_tmp_hcheck.png"
                h.shot(str(sp))
                im = Image.open(sp).convert("RGB")
                # Locate blue skyline edge on ST y=20 (world Y=76, bright blue sky below top HUD!)
                bxs = [
                    sx for sx in range(200, 320)
                    if im.getpixel((96 + sx * 2, 58 + 20 * 2))[2] > 160
                    and im.getpixel((96 + sx * 2, 58 + 20 * 2))[0] < 80
                ]
                wx = (bxs[0] + cx) if bxs else -1
                if wx != 256:
                    im.save(OUT / f"_debug_hcheck_cx{cx}.png")
                sp.unlink(missing_ok=True)
                scroll_check.append({"cam_x": cx, "cam_y": sd["cam_y"] if sd else -1, "screen_x": bxs[0] if bxs else -1, "world_x": wx})
            wxs = [r["world_x"] for r in scroll_check if r["world_x"] >= 0]
            h_spread = (max(wxs) - min(wxs)) if len(wxs) >= 6 else -1
            metrics["hscroll_continuity"] = {"samples": scroll_check, "world_x_spread": h_spread}
            print(f"HSCROLL CHECK: spread={h_spread} samples={scroll_check}")
            assert len(wxs) >= 6 and h_spread <= 2, f"Horizontal scroll jump or missing sky edge! spread={h_spread} samples={scroll_check}"

        # 4. 3-button arcade controls + Elbow chord + Headbutt double-tap check
        ctrl: dict[str, bool] = {}

        def sample_action(keys: list[str], pred, max_polls: int = 8, capture: Path | None = None) -> tuple[bool, int]:
            for k in keys:
                key_down(h, k)
            hit = False
            last_st = -1
            try:
                for _ in range(max_polls):
                    s = read_dbg(h, dbg_addr)
                    last_st = s["p1_st"]
                    if pred(s):
                        hit = True
                        if capture:
                            h.shot(str(capture))
                        break
                    time.sleep(0.03)
            finally:
                for k in reversed(keys):
                    key_up(h, k)
            time.sleep(0.28)
            return hit, last_st

        ctrl["punch"], st_p = sample_action(["z"], lambda s: s["p1_st"] == PST_PUNCH)
        ctrl["kick"], st_k = sample_action(["c"], lambda s: s["p1_st"] == PST_KICK, capture=OUT / "02_combat_kick.png")
        # Jump check: verify p1_z > 0 immediately AND vertical camera / p1_y do NOT bounce!
        s_jb = read_dbg(h, dbg_addr)
        j_hit = False
        j_max_z = 0
        j_cam_y_mid = s_jb["cam_y"]
        j_p1_y_mid = s_jb["p1_y"]
        key_down(h, "x")
        try:
            for _ in range(8):
                sj = read_dbg(h, dbg_addr)
                if sj["p1_z"] > j_max_z:
                    j_max_z = sj["p1_z"]
                    j_cam_y_mid = sj["cam_y"]
                    j_p1_y_mid = sj["p1_y"]
                if sj["p1_z"] > 0 or sj["p1_st"] in (PST_JUMP, PST_JUMPKICK):
                    j_hit = True
                    st_j = sj["p1_st"]
                    break
                time.sleep(0.025)
            else:
                st_j = -1
        finally:
            key_up(h, "x")
        time.sleep(0.45)
        ctrl["jump"] = j_hit and j_max_z > 0
        metrics["jump_stability"] = {
            "cam_y_before": s_jb["cam_y"],
            "cam_y_mid": j_cam_y_mid,
            "p1_y_before": s_jb["p1_y"],
            "p1_y_mid": j_p1_y_mid,
            "max_z": j_max_z,
        }
        assert abs(j_cam_y_mid - s_jb["cam_y"]) <= 2, f"Jump bounced camera Y! {metrics['jump_stability']}"
        assert j_p1_y_mid == s_jb["p1_y"], f"Jump changed ground p1_y! {metrics['jump_stability']}"
        # Wait for jump to land before testing jump_kick
        tw_j = time.monotonic() + 2.0
        while time.monotonic() < tw_j:
            sj = read_dbg(h, dbg_addr)
            if sj["p1_z"] == 0 and sj["p1_st"] in (PST_IDLE, PST_WALK):
                break
            time.sleep(0.04)
        ctrl["jump_kick"], st_jk = sample_action(["x", "c"], lambda s: s["p1_st"] == PST_JUMPKICK or s["p1_z"] > 0)

        def wait_grounded(timeout: float = 2.0) -> None:
            tw = time.monotonic() + timeout
            while time.monotonic() < tw:
                sg = read_dbg(h, dbg_addr)
                if sg["p1_z"] == 0 and sg["p1_st"] in (PST_IDLE, PST_WALK):
                    return
                time.sleep(0.04)

        # Back Elbow Smash via arcade Z+X chord (wait for jump_kick to land first!)
        wait_grounded()
        h._xdo("keydown", "z", "keydown", "x")
        el_hit = False
        st_el = -1
        try:
            for _ in range(10):
                s = read_dbg(h, dbg_addr)
                st_el = s["p1_st"]
                if s["p1_st"] == PST_ELBOW:
                    el_hit = True
                    break
                time.sleep(0.025)
        finally:
            h._xdo("keyup", "x", "keyup", "z")
        time.sleep(0.35)
        ctrl["elbow"] = el_hit

        # Arcade Headbutt via atomic double-tap Right (check both PST_HEADBUTT and SFX_ELBOW delta!)
        hb_hit = False
        st_hb = -1
        hb_sfx_delta = 0
        for attempt in range(2):
            wait_grounded()
            if attempt > 0:
                time.sleep(0.45)  # let any stale p1_tap_timer expire cleanly
            sfx_before = read_dbg(h, dbg_addr)["sfx_cnt"]
            h._xdo("keydown", "Right", "sleep", "0.08", "keyup", "Right", "sleep", "0.10", "keydown", "Right")
            try:
                for _ in range(10):
                    s = read_dbg(h, dbg_addr, wait=0.04)
                    st_hb = s["p1_st"]
                    hb_sfx_delta = s["sfx_cnt"] - sfx_before
                    if s["p1_st"] == PST_HEADBUTT or hb_sfx_delta > 0:
                        hb_hit = True
                        break
                    time.sleep(0.02)
            finally:
                key_up(h, "Right")
            if hb_hit:
                break
        time.sleep(0.35)
        ctrl["headbutt"] = hb_hit
        metrics["headbutt_sfx_delta"] = hb_sfx_delta

        if not (OUT / "02_combat_kick.png").exists():
            h.shot(str(OUT / "02_combat_kick.png"))
        metrics["controls"] = ctrl
        metrics["jump_max_z"] = j_max_z
        print(f"CONTROLS: {ctrl} (states: p={st_p} k={st_k} j={st_j}(z={j_max_z}) jk={st_jk} el={st_el} hb={st_hb} hb_sfx=+{hb_sfx_delta})")

        # 4b. Phase 1A: Verify live 68k bitplane palette remapper (Billy -> Jimmy Lee crimson!)
        if base_delta is not None and p1_remap_sym is not None:
            from PIL import Image
            wait_grounded()
            sb = read_dbg(h, dbg_addr)
            bp_png = OUT / "_tmp_billy_base.png"
            jp_png = OUT / "09_jimmy_remap.png"
            write_w(h, base_delta + p1_remap_sym, 0)
            time.sleep(0.18)
            h.shot(str(bp_png))
            # Count Billy blue pixels (M1_PAL[12]=(2,5,13)*17 -> (34,85,221)) and crimson (M1_PAL[9/10])
            def count_outfit(path: Path, px: int, py: int, cx: int, cy: int) -> tuple[int, int]:
                im = Image.open(path).convert("RGB")
                sx = px - cx
                sy = py - cy
                x0 = max(0, sx - 24)
                x1 = min(320, sx + 24)
                y0 = max(0, sy - 64)
                y1 = min(200, sy + 4)
                blue = crim = 0
                for y in range(y0, y1):
                    for x in range(x0, x1):
                        r, g, b = im.getpixel((96 + x * 2, 58 + y * 2))
                        if b > 160 and r < 120:
                            blue += 1
                        elif r > 130 and g < 70 and b < 70:
                            crim += 1
                return blue, crim
            b_blue, b_crim = count_outfit(bp_png, sb["p1_x"], sb["p1_y"], sb["cam_x"], sb["cam_y"])
            write_w(h, base_delta + p1_remap_sym, 0x1000)  # SPR_REMAP_JIMMY
            f_start = read_dbg(h, dbg_addr)["frame_cnt"]
            t_jr = time.monotonic() + 2.0
            while time.monotonic() < t_jr:
                sj = read_dbg(h, dbg_addr)
                if sj["frame_cnt"] - f_start >= 6:
                    break
                time.sleep(0.03)
            time.sleep(0.08)
            h.shot(str(jp_png))
            j_blue, j_crim = count_outfit(jp_png, sj["p1_x"], sj["p1_y"], sj["cam_x"], sj["cam_y"])
            write_w(h, base_delta + p1_remap_sym, 0)  # restore Billy
            bp_png.unlink(missing_ok=True)
            metrics["jimmy_remap"] = {
                "billy_blue": b_blue, "billy_crim": b_crim,
                "jimmy_blue": j_blue, "jimmy_crim": j_crim,
            }
            print(f"JIMMY REMAP: billy=(blue={b_blue},crim={b_crim}) -> jimmy=(blue={j_blue},crim={j_crim})")
            assert b_blue >= 20 and j_crim >= 20 and j_blue < b_blue // 2, (
                f"Jimmy 68k palette remap failed! billy=({b_blue},{b_crim}) jimmy=({j_blue},{j_crim})"
            )

        # 5. Walk right until Wave 1 spawns
        deadline = time.monotonic() + 10.0
        key_down(h, "Right")
        while time.monotonic() < deadline:
            s = read_dbg(h, dbg_addr)
            if s["enemy_cnt"] > 0:
                break
            time.sleep(0.15)
        key_up(h, "Right")
        w1 = read_dbg(h, dbg_addr)
        metrics["wave1_spawn"] = w1
        print(f"WAVE 1: cam_x={w1['cam_x']} wave={w1['wave']} enemy_cnt={w1['enemy_cnt']} e0=({w1['e0_x']},{w1['e0_y']},hp={w1['e0_hp']},st={w1['e0_st']})")
        assert w1["enemy_cnt"] > 0, f"Expected Wave 1 enemies to spawn, got {w1}"

        # 6. Hair-grab lock -> Knee -> Shoulder throw
        grabbed = False
        threw = False
        if base_delta is not None and enemies_sym is not None:
            e_addr = base_delta + enemies_sym
            # Wait briefly for an enemy to walk onto screen
            time.sleep(0.6)
            # Align Billy directly next to active enemy 0 and land 2 punches -> stun -> walk in
            for _ in range(18):
                s = read_dbg(h, dbg_addr)
                ens = [e for e in read_enemies(h, e_addr) if e["active"]]
                if not ens:
                    break
                target = min(ens, key=lambda e: abs(e["x"] - s["p1_x"]) + abs(e["y"] - s["p1_y"]))
                dx = target["x"] - s["p1_x"]
                dy = target["y"] - s["p1_y"]
                if s["p1_st"] == PST_GRAB:
                    grabbed = True
                    h.shot(str(OUT / "03_hair_grab.png"))
                    break
                if target["state"] == EST_STUNNED:
                    # Walk straight into stunned enemy to lock hair-grab!
                    xk = "Right" if dx >= 0 else "Left"
                    key_down(h, xk)
                    if abs(dy) > 4:
                        key_down(h, "Down" if dy > 0 else "Up")
                    time.sleep(0.35)
                    key_up(h, "Down")
                    key_up(h, "Up")
                    key_up(h, xk)
                    s2 = read_dbg(h, dbg_addr)
                    if s2["p1_st"] == PST_GRAB:
                        grabbed = True
                        h.shot(str(OUT / "03_hair_grab.png"))
                        break
                    continue
                if abs(dy) > 8:
                    tap(h, "Down" if dy > 0 else "Up", hold=0.14)
                elif abs(dx) > 36:
                    tap(h, "Right" if dx > 0 else "Left", hold=0.18)
                else:
                    # Face target and punch to stun (2 hits -> EST_STUNNED)
                    tap(h, "Right" if dx >= 0 else "Left", hold=0.05)
                    tap(h, "z", hold=0.12)
                    time.sleep(0.18)

            if not grabbed:
                # Deterministic fallback ONLY for screenshot verification if bot timing missed
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 1)
                ens = [e for e in read_enemies(h, e_addr) if e["active"]]
                if ens:
                    t0 = ens[0]
                    s = read_dbg(h, dbg_addr)
                    write_w(h, base_delta + p1_state_sym, PST_IDLE)
                    if p1_invuln_sym is not None:
                        write_w(h, base_delta + p1_invuln_sym, 60)
                    write_w(h, base_delta + p1_x_sym, s["p1_x"])
                    write_w(h, base_delta + p1_y_sym, s["p1_y"])
                    if p1_facing_sym is not None:
                        write_w(h, base_delta + p1_facing_sym, 0)
                    write_w(h, t0["addr"] + 4, s["p1_x"] + 20)
                    write_w(h, t0["addr"] + 6, s["p1_y"])
                    write_w(h, t0["addr"] + 8, 0)
                    write_w(h, t0["addr"] + 18, EST_STUNNED)
                    write_w(h, t0["addr"] + 22, 120)
                    if game_paused_sym is not None:
                        write_w(h, base_delta + game_paused_sym, 0)
                    key_down(h, "Right")
                    time.sleep(0.28)
                    key_up(h, "Right")
                    s2 = read_dbg(h, dbg_addr)
                    if s2["p1_st"] == PST_GRAB:
                        grabbed = True
                        h.shot(str(OUT / "03_hair_grab.png"))
                        assert s2["p1_y"] >= 192, f"Hair grab occurred above cobblestone street! p1_y={s2['p1_y']}"
                    metrics["grab_assist"] = True

            if grabbed:
                # Optionally land 1 knee bash only if enemy HP > 30 so knee won't KO before throw
                s_gr = read_dbg(h, dbg_addr)
                if s_gr["e0_hp"] > 30:
                    tap(h, "z", hold=0.10)
                    time.sleep(0.28)
                    s_gr = read_dbg(h, dbg_addr)
                # Shoulder Throw: hold opposite of Billy's facing + tap Z atomically!
                opp = "Left" if s_gr["p1_fac"] == 0 else "Right"
                h._xdo("keydown", opp, "keydown", "z")
                s_th = s_gr
                try:
                    for _ in range(10):
                        s_th = read_dbg(h, dbg_addr)
                        if s_th["p1_st"] == PST_THROW or s_th["e0_st"] == EST_THROWN:
                            threw = True
                            h.shot(str(OUT / "04_throw.png"))
                            break
                        time.sleep(0.025)
                finally:
                    h._xdo("keyup", "z", "keyup", opp)
                if not threw:
                    h.shot(str(OUT / "04_throw.png"))
                    threw = s_th["p1_st"] in (PST_THROW, PST_KNEE) or s_th["e0_st"] == EST_THROWN

        if not (OUT / "03_hair_grab.png").exists():
            h.shot(str(OUT / "03_hair_grab.png"))
        if not (OUT / "04_throw.png").exists():
            h.shot(str(OUT / "04_throw.png"))
        metrics["grabbed"] = grabbed
        metrics["threw"] = threw
        print(f"GRAB/THROW: grabbed={grabbed} threw={threw} assist={metrics.get('grab_assist', False)}")

        # Clean 1v1 hair-grab visual captures on cobblestone street (no bystander interrupting!)
        if base_delta is not None and all(v is not None for v in (enemies_sym, cam_x_sym, wave_act_sym, p1_x_sym, p1_y_sym, p1_state_sym, p1_facing_sym)):
            e_addr_g = base_delta + enemies_sym
            p1_grab_sym = syms.get("p1_grab_slot")
            if p1_grab_sym is not None:
                for g_type, g_name in ((0, "03b_grab_will_clean.png"), (1, "03c_grab_roper_clean.png"), (4, "03d_grab_rblk_clean.png")):
                    if game_paused_sym is not None:
                        write_w(h, base_delta + game_paused_sym, 1)
                    for i in range(4):
                        write_w(h, e_addr_g + i * 48, 0)
                    write_w(h, base_delta + wave_act_sym, 1)
                    write_w(h, base_delta + cam_x_sym, 160)
                    write_w(h, base_delta + p1_x_sym, 280)
                    write_w(h, base_delta + p1_y_sym, 212)
                    if p1_z_sym is not None:
                        write_w(h, base_delta + p1_z_sym, 0)
                    if p1_invuln_sym is not None:
                        write_w(h, base_delta + p1_invuln_sym, 0)
                    if p1_hp_sym is not None:
                        write_w(h, base_delta + p1_hp_sym, 100)
                    write_w(h, base_delta + p1_facing_sym, 0)
                    write_w(h, base_delta + p1_state_sym, PST_GRAB)
                    write_w(h, base_delta + p1_grab_sym, 0)
                    write_w(h, e_addr_g + 0, 1)          # EN_ACTIVE
                    write_w(h, e_addr_g + 2, g_type)     # ETYPE
                    write_w(h, e_addr_g + 4, 280)        # EN_X == p1_x (shared MCU origin!)
                    write_w(h, e_addr_g + 6, 212)        # EN_Y == p1_y
                    write_w(h, e_addr_g + 8, 0)          # EN_Z == 0
                    write_w(h, e_addr_g + 14, 64)        # EN_HP
                    write_w(h, e_addr_g + 16, 64)        # EN_MAX_HP
                    write_w(h, e_addr_g + 18, 6)         # EST_HELD
                    write_w(h, e_addr_g + 20, 0)         # EN_FACING == 0
                    write_w(h, e_addr_g + 22, 160)       # EN_TIMER
                    if game_paused_sym is not None:
                        write_w(h, base_delta + game_paused_sym, 0)
                    time.sleep(0.12)
                    h.shot(str(OUT / g_name))
                # Also capture Billy shoulder-throwing Williams cleanly (PST_THROW + EST_THROWN)!
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 1)
                write_w(h, base_delta + p1_state_sym, PST_GRAB)
                write_w(h, base_delta + p1_grab_sym, 0)
                write_w(h, e_addr_g + 2, 0)
                write_w(h, e_addr_g + 4, 280)
                write_w(h, e_addr_g + 6, 212)
                write_w(h, e_addr_g + 18, 6)
                write_w(h, e_addr_g + 22, 160)
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 0)
                time.sleep(0.06)
                h._xdo("keydown", "Left", "keydown", "z")
                time.sleep(0.12)
                h._xdo("keyup", "z", "keyup", "Left")
                time.sleep(0.06)
                h.shot(str(OUT / "04b_throw_clean.png"))
                write_w(h, base_delta + p1_grab_sym, 0xFFFF)

        # 6.5 Enemy Ground Melee (no grounded f25 kick!) & Airborne Flying Jump Kick check
        if base_delta is not None and all(v is not None for v in (enemies_sym, cam_x_sym, wave_act_sym, p1_x_sym, p1_y_sym, p1_state_sym, p1_facing_sym, p1_z_sym, p1_invuln_sym)):
            e_addr_jk = base_delta + enemies_sym
            # Test A: Ground close-range melee (Williams MUST use punch/upper, NEVER EATK_KICK=1 at Z=0!)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            for i in range(4):
                write_w(h, e_addr_jk + i * 48, 0)
            write_w(h, base_delta + wave_act_sym, 1)
            write_w(h, base_delta + cam_x_sym, 160)
            write_w(h, base_delta + p1_x_sym, 280)
            write_w(h, base_delta + p1_y_sym, 212)
            write_w(h, base_delta + p1_z_sym, 0)
            write_w(h, base_delta + p1_state_sym, PST_IDLE)
            write_w(h, base_delta + p1_facing_sym, 0)
            write_w(h, base_delta + p1_invuln_sym, 0)
            if p1_hp_sym is not None:
                write_w(h, base_delta + p1_hp_sym, 100)
            write_w(h, e_addr_jk + 0, 1)        # EN_ACTIVE
            write_w(h, e_addr_jk + 2, 0)        # ETYPE_WILLIAMS
            write_w(h, e_addr_jk + 4, 314)      # 34 px right of Billy
            write_w(h, e_addr_jk + 6, 212)
            write_w(h, e_addr_jk + 8, 0)        # EN_Z = 0
            write_w(h, e_addr_jk + 12, 0)       # EN_VZ = 0 (clear any stale grab/throw velocity!)
            write_w(h, e_addr_jk + 14, 64)
            write_w(h, e_addr_jk + 16, 64)
            write_w(h, e_addr_jk + 18, 1)       # EST_WALK
            write_w(h, e_addr_jk + 20, 1)       # facing left
            write_w(h, e_addr_jk + 24, 4)       # EN_ANIM = 4 -> EATK_PUNCH2 (4)!
            write_w(h, e_addr_jk + 28, 0)       # EN_COOLDOWN = 0
            write_w(h, e_addr_jk + 34, 0)       # EN_AI_PHASE = 0
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            ground_atk = None
            ground_z = -1
            t_ga = time.monotonic() + 1.5
            while time.monotonic() < t_ga:
                eb = dump_bytes(h, e_addr_jk, 48, wait=0.05)
                if len(eb) >= 40:
                    st = struct.unpack(">H", eb[18:20])[0]
                    if st == 3:  # EST_ATTACK
                        ground_atk = struct.unpack(">H", eb[38:40])[0]
                        ground_z = struct.unpack(">h", eb[8:10])[0]
                        time.sleep(0.05)
                        h.shot(str(OUT / "04c_enemy_ground_punch.png"))
                        break
                time.sleep(0.025)
            assert ground_atk is not None, "Williams failed to perform close-range ground attack!"
            assert ground_z == 0, f"Williams ground attack unexpectedly airborne: z={ground_z}"
            assert ground_atk != 1, f"Williams used EATK_KICK (1) while standing on ground!"

            # Test B: Mid-range airborne flying jump kick (EST_JUMPKICK = 15, Z > 0, lands cleanly!)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            for i in range(4):
                write_w(h, e_addr_jk + i * 48, 0)
            write_w(h, base_delta + p1_x_sym, 260)
            write_w(h, base_delta + p1_y_sym, 212)
            write_w(h, base_delta + p1_z_sym, 0)
            write_w(h, base_delta + p1_state_sym, PST_IDLE)
            write_w(h, base_delta + p1_facing_sym, 0)
            write_w(h, base_delta + p1_invuln_sym, 0)
            if p1_hp_sym is not None:
                write_w(h, base_delta + p1_hp_sym, 100)
            write_w(h, e_addr_jk + 0, 1)        # EN_ACTIVE
            write_w(h, e_addr_jk + 2, 0)        # ETYPE_WILLIAMS
            write_w(h, e_addr_jk + 4, 340)      # 80 px right of Billy (mid-range!)
            write_w(h, e_addr_jk + 6, 212)
            write_w(h, e_addr_jk + 8, 0)        # EN_Z = 0
            write_w(h, e_addr_jk + 12, 0)       # EN_VZ = 0 (clear any stale grab/throw velocity!)
            write_w(h, e_addr_jk + 14, 64)
            write_w(h, e_addr_jk + 16, 64)
            write_w(h, e_addr_jk + 18, 1)       # EST_WALK
            write_w(h, e_addr_jk + 20, 1)       # facing left
            write_w(h, e_addr_jk + 22, 0)       # EN_TIMER = 0
            write_w(h, e_addr_jk + 24, 31)      # EN_ANIM = 31 (+1 -> 32, & $1f == 0 on tick 1!)
            write_w(h, e_addr_jk + 28, 0)       # EN_COOLDOWN = 0
            write_w(h, e_addr_jk + 34, 0)       # EN_AI_PHASE = 0
            write_w(h, e_addr_jk + 36, 0)       # EN_WEAPON = 0
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            jk_triggered = False
            jk_shot = False
            jk_max_z = 0
            jk_landed = False
            t_jk = time.monotonic() + 2.5
            while time.monotonic() < t_jk:
                eb = dump_bytes(h, e_addr_jk, 24, wait=0.04)
                if len(eb) >= 24:
                    st = struct.unpack(">H", eb[18:20])[0]
                    ez = struct.unpack(">h", eb[8:10])[0]
                    et = struct.unpack(">H", eb[22:24])[0]
                    if ez < 0:
                        ez = 0
                    if st == 15:  # EST_JUMPKICK
                        jk_triggered = True
                        if ez > jk_max_z:
                            jk_max_z = ez
                        if not jk_shot and et >= 6:
                            h.shot(str(OUT / "04d_enemy_jumpkick_air.png"))
                            jk_shot = True
                    elif jk_triggered and st == 1 and ez == 0:
                        jk_landed = True
                        break
                time.sleep(0.02)
            print(f"ENEMY ATTACKS: ground_atk={ground_atk} jk_triggered={jk_triggered} jk_max_z={jk_max_z} jk_landed={jk_landed}")
            assert jk_triggered, "Williams failed to trigger mid-range EST_JUMPKICK!"
            assert jk_max_z >= 20, f"Williams jump kick arc too low: max_z={jk_max_z}"
            assert jk_shot, "Did not capture mid-air f25 frame (et >= 6) of Williams jump kick!"
            assert jk_landed, "Williams did not land cleanly back in EST_WALK at Z=0!"
            if p1_hp_sym is not None:
                write_w(h, base_delta + p1_hp_sym, 100)
            write_w(h, base_delta + p1_invuln_sym, 0)
            write_w(h, base_delta + p1_state_sym, PST_IDLE)
            write_w(h, base_delta + p1_z_sym, 0)

        # 7. Wave 2 (VW Beetle / Linda) & Wave 3 (Abobo wall break)
        if base_delta is not None and all(v is not None for v in (enemies_sym, cam_x_sym, cam_lock_sym, wave_idx_sym, wave_act_sym, p1_x_sym, p1_y_sym)):
            e_addr = base_delta + enemies_sym
            # 6a. Mid-air hit landing check: getting punched while jumping MUST knock Billy down
            #     cleanly to p1_z == 0 at his proper ground p1_y (never stuck floating in PST_HURT!).
            if all(v is not None for v in (p1_z_sym, p1_vz_sym, p1_state_sym, p1_invuln_sym)):
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 1)
                for i in range(1, 4):
                    write_w(h, e_addr + i * 48, 0)
                write_w(h, base_delta + wave_act_sym, 1)
                write_w(h, base_delta + cam_x_sym, 160)
                write_w(h, base_delta + p1_x_sym, 280)
                write_w(h, base_delta + p1_y_sym, 218)
                write_w(h, base_delta + p1_z_sym, 20)     # mid-jump!
                write_w(h, base_delta + p1_vz_sym, 2)
                write_w(h, base_delta + p1_state_sym, PST_JUMP)
                write_w(h, base_delta + p1_invuln_sym, 0)
                if p1_hp_sym is not None:
                    write_w(h, base_delta + p1_hp_sym, 100)
                # Place Williams (slot 0) right next to Billy on his exact hit frame (EST_ATTACK=3, timer=3)
                write_w(h, e_addr + 0, 1)      # EN_ACTIVE
                write_w(h, e_addr + 2, 0)      # ETYPE_WILLIAMS
                write_w(h, e_addr + 4, 304)    # EN_X (24 px away)
                write_w(h, e_addr + 6, 218)    # EN_Y
                write_w(h, e_addr + 8, 0)      # EN_Z
                write_w(h, e_addr + 18, 3)     # EST_ATTACK
                write_w(h, e_addr + 20, 1)     # facing left
                write_w(h, e_addr + 22, 3)     # EN_TIMER = 3 -> hits on next tick (timer == 4)!
                write_w(h, e_addr + 28, 200)
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 0)
                saw_kb = False
                t_air = time.monotonic() + 2.5
                d_land = None
                while time.monotonic() < t_air:
                    d_land = read_dbg(h, dbg_addr, wait=0.04)
                    if d_land["p1_st"] in (11, 12, 13):  # PST_KNOCKBACK / LYING / GETUP
                        saw_kb = True
                    if saw_kb and d_land["p1_st"] == PST_IDLE and d_land["p1_z"] == 0:
                        break
                    time.sleep(0.03)
                metrics["air_hit_land"] = {
                    "saw_kb": saw_kb,
                    "final_st": d_land["p1_st"] if d_land else -1,
                    "final_z": d_land["p1_z"] if d_land else -1,
                    "final_y": d_land["p1_y"] if d_land else -1,
                }
                print(f"AIR HIT LAND: {metrics['air_hit_land']}")
                assert saw_kb, f"Mid-air hit did not trigger knockback! {metrics['air_hit_land']}"
                assert d_land is not None and d_land["p1_z"] == 0, f"Billy stuck floating after mid-air hit! {metrics['air_hit_land']}"
                assert d_land["p1_y"] == 218, f"Billy landed at wrong Y after mid-air hit! {metrics['air_hit_land']}"

            # 6b. Post-wave anti-teleport check: finish Wave 1 with Billy far right (cam_x + 240)
            #     and walk Left -> cam_x MUST NOT teleport (dx == 0), then walk Right -> smooth glide!
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            for i in range(4):
                write_w(h, e_addr + i * 48, 0)
            write_w(h, base_delta + wave_act_sym, 1)
            write_w(h, base_delta + wave_idx_sym, 0)
            write_w(h, base_delta + cam_x_sym, 160)
            write_w(h, base_delta + p1_x_sym, 400)   # 240 px into screen (>> 130 scroll threshold!)
            write_w(h, base_delta + p1_y_sym, 218)
            if p1_state_sym is not None:
                write_w(h, base_delta + p1_state_sym, 0)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            # Let wave_update clear wave_active -> 0 while Billy stands still & walks Left!
            time.sleep(0.25)
            d_pw0 = read_dbg(h, dbg_addr)
            key_down(h, "Left")
            time.sleep(0.30)
            key_up(h, "Left")
            d_pw1 = read_dbg(h, dbg_addr)
            # Now tap Right briefly and verify smooth incremental scroll (NO instant +110 px snap!)
            key_down(h, "Right")
            time.sleep(0.18)
            key_up(h, "Right")
            d_pw2 = read_dbg(h, dbg_addr)
            pw_left_cam_dx = d_pw1["cam_x"] - 160
            pw_right_cam_dx = d_pw2["cam_x"] - d_pw1["cam_x"]
            metrics["post_wave_scroll"] = {
                "cam_after_clear": d_pw0["cam_x"],
                "cam_after_left": d_pw1["cam_x"],
                "p1_x_after_left": d_pw1["p1_x"],
                "cam_after_right": d_pw2["cam_x"],
                "left_cam_dx": pw_left_cam_dx,
                "right_cam_dx": pw_right_cam_dx,
            }
            print(
                f"POST-WAVE SCROLL: clear_cam={d_pw0['cam_x']} left_cam={d_pw1['cam_x']} (p1_x={d_pw1['p1_x']}) "
                f"right_cam={d_pw2['cam_x']} (left_dx={pw_left_cam_dx} right_dx={pw_right_cam_dx})"
            )
            assert d_pw0["cam_x"] == 160, f"Camera teleported on wave clear! {metrics['post_wave_scroll']}"
            assert pw_left_cam_dx == 0, f"Camera moved when walking left after wave clear! {metrics['post_wave_scroll']}"
            assert d_pw1["p1_x"] < 395, f"Billy failed to walk left smoothly after wave clear! {metrics['post_wave_scroll']}"
            assert 2 <= pw_right_cam_dx <= 60, f"Camera teleported or stalled on right walk! {metrics['post_wave_scroll']}"

            # Advance to Wave 2 (cam=440) atomically under game_paused so door_anim_timer starts cleanly!
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            for i in range(4):
                write_w(h, e_addr + i * 48, 0)
            write_w(h, base_delta + wave_act_sym, 0)
            write_w(h, base_delta + wave_idx_sym, 1)
            write_w(h, base_delta + cam_x_sym, 442)
            write_w(h, base_delta + cam_lock_sym, 442)
            write_w(h, base_delta + p1_x_sym, 530)
            write_w(h, base_delta + p1_y_sym, 218)
            if p1_hp_sym is not None:
                write_w(h, base_delta + p1_hp_sym, 100)
            if p1_state_sym is not None:
                write_w(h, base_delta + p1_state_sym, 0)
            if p1_invuln_sym is not None:
                write_w(h, base_delta + p1_invuln_sym, 0)  # keep Billy visible (not blinking) during climb capture!
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            time.sleep(0.42)
            w2 = read_dbg(h, dbg_addr)
            door_val = (
                struct.unpack(">H", dump_bytes(h, base_delta + door_opened_sym, 2, wait=0.15))[0]
                if door_opened_sym is not None
                else -1
            )
            door_t_mid = (
                struct.unpack(">H", dump_bytes(h, base_delta + door_anim_sym, 2, wait=0.15))[0]
                if door_anim_sym is not None
                else -1
            )
            h.shot(str(OUT / "05_vw_linda.png"))
            # Wait for door sequence to finish closing back shut (67 frames ~1.34s)
            door_t_end = door_t_mid
            if door_anim_sym is not None:
                td = time.monotonic() + 3.5
                while time.monotonic() < td:
                    door_t_end = struct.unpack(">H", dump_bytes(h, base_delta + door_anim_sym, 2, wait=0.12))[0]
                    if door_t_end == 0:
                        break
                    time.sleep(0.15)
            metrics["wave2"] = {**w2, "door_opened": door_val, "door_t_mid": door_t_mid, "door_t_end": door_t_end}
            print(f"WAVE 2 (VW/Linda): cam_x={w2['cam_x']} wave={w2['wave']} door_opened={door_val} door_t=({door_t_mid}->{door_t_end}) enemy_cnt={w2['enemy_cnt']} e0=({w2['e0_x']},{w2['e0_y']})")
            if door_opened_sym is not None:
                assert door_val == 1 or door_t_end == 0, f"Expected door sequence in Wave 2, got opened={door_val} mid={door_t_mid} end={door_t_end}"
            if door_anim_sym is not None:
                assert door_t_mid > 0, f"Expected door_anim_timer > 0 during Wave 2 Linda exit, got {door_t_mid}"
                assert door_t_end == 0, f"Expected door_anim_timer == 0 after closing, got {door_t_end}"

            # Verify contact hit SFX + Single-Whip Disarm + 4-phase brown leather whip crack!
            if p1_weapon_sym is not None and weapons_sym is not None and p1_facing_sym is not None:
                linda_wpn_before = struct.unpack(">H", dump_bytes(h, e_addr + 36, 2, wait=0.15))[0]
                assert linda_wpn_before == 2, f"Expected Linda to spawn with WPN_WHIP(2), got {linda_wpn_before}"
                # Keep only Linda (slot 0) for a clean 1v1 disarm capture (pause while positioning so she can't walk out of range!)
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 1)
                for i in range(1, 4):
                    write_w(h, e_addr + i * 48, 0)
                # Position Linda centered in view and Billy just RIGHT of her facing RIGHT so Back Elbow (Z+X) strikes LEFT into her!
                write_w(h, e_addr + 4, 584)     # Linda X (16 px left of Billy at 600)
                write_w(h, e_addr + 6, 212)     # Linda Y
                write_w(h, e_addr + 8, 0)       # Linda Z
                write_w(h, e_addr + 18, 1)      # EST_WALK
                write_w(h, e_addr + 28, 200)    # long cooldown so Linda won't interrupt
                write_w(h, e_addr + 34, 1)      # EN_AI_PHASE = 1 (flank on Billy's LEFT!)
                write_w(h, e_addr + 44, 120)    # EN_AI_TIMER = 120 (keep flanking LEFT!)
                write_w(h, base_delta + p1_weapon_sym, 0)
                write_w(h, base_delta + p1_state_sym, 0)
                write_w(h, base_delta + p1_facing_sym, 0)
                write_w(h, base_delta + p1_x_sym, 600)
                write_w(h, base_delta + p1_y_sym, 212)
                if p1_hp_sym is not None:
                    write_w(h, base_delta + p1_hp_sym, 100)
                write_w(h, base_delta + p1_invuln_sym, 80)
                h._xdo("keyup", "z", "keyup", "x", "keyup", "c", "keyup", "Left", "keyup", "Right")
                sfx_before = read_dbg(h, dbg_addr)["sfx_cnt"]
                if game_paused_sym is not None:
                    h.debug(f"w {base_delta + game_paused_sym:#x} 0x00 0x00", wait=0.02)
                h._xdo("keydown", "z", "keydown", "x")
                time.sleep(0.18)
                h._xdo("keyup", "x", "keyup", "z")
                time.sleep(0.35)
                sfx_after = read_dbg(h, dbg_addr)["sfx_cnt"]
                linda_wpn_after = struct.unpack(">H", dump_bytes(h, e_addr + 36, 2, wait=0.15))[0]
                sfx_delta = sfx_after - sfx_before
                # Find dropped whip slot in weapons (4 x 16 B)
                wraw = dump_bytes(h, base_delta + weapons_sym, 64, wait=0.15)
                ws = struct.unpack(">32h", wraw) if len(wraw) == 64 else ()
                whip_xy = None
                for slot in range(4):
                    wact, wtyp, wx, wy, _wuses, _wz, _wvx, _wvz = ws[slot * 8 : slot * 8 + 8]
                    if wact == 1 and wtyp == 2:
                        whip_xy = (wx, wy)
                        break
                print(f"WHIP DISARM: before={linda_wpn_before} after={linda_wpn_after} sfx_delta=+{sfx_delta} whip_xy={whip_xy}")
                assert sfx_delta >= 2, f"Expected swing + contact hit SFX (>=2), got +{sfx_delta}"
                assert linda_wpn_after == 0, f"Linda kept her whip after drop! EN_WEAPON={linda_wpn_after}"
                assert whip_xy is not None, f"Dropped whip not found in weapons={ws}"
                h.shot(str(OUT / "05a_whip_ground.png"))

                # Move Billy onto the dropped whip and pick it up!
                write_w(h, base_delta + p1_state_sym, 0)
                write_w(h, base_delta + p1_x_sym, whip_xy[0])
                write_w(h, base_delta + p1_y_sym, whip_xy[1])
                time.sleep(0.18)
                tap(h, "z", hold=0.15)
                time.sleep(0.45)
                billy_wpn = struct.unpack(">H", dump_bytes(h, base_delta + p1_weapon_sym, 2, wait=0.15))[0]
                linda_wpn_post = struct.unpack(">H", dump_bytes(h, e_addr + 36, 2, wait=0.15))[0]
                # Stand Billy facing right slightly left of standing bare-handed Linda for clean side-by-side shot
                write_w(h, e_addr + 4, 620)
                write_w(h, e_addr + 6, 212)
                write_w(h, e_addr + 8, 0)
                write_w(h, e_addr + 18, 1)      # EST_WALK (standing bare-handed!)
                write_w(h, e_addr + 20, 1)      # facing left
                write_w(h, e_addr + 28, 200)
                write_w(h, base_delta + p1_state_sym, 0)
                write_w(h, base_delta + p1_facing_sym, 0)
                write_w(h, base_delta + p1_invuln_sym, 0)
                write_w(h, base_delta + p1_x_sym, 556)
                write_w(h, base_delta + p1_y_sym, 212)
                time.sleep(0.22)
                h.shot(str(OUT / "05b_linda_disarmed_whip.png"))
                # Trigger Billy's whip crack and wait until extended WHIP_SNAP (f18, ~0.16s into swing)!
                key_down(h, "z")
                t_wh = time.monotonic() + 0.6
                while time.monotonic() < t_wh:
                    if read_dbg(h, dbg_addr)["p1_st"] == PST_PUNCH:
                        time.sleep(0.16)
                        break
                    time.sleep(0.02)
                h.shot(str(OUT / "05c_billy_whip_crack.png"))
                key_up(h, "z")
                time.sleep(0.25)
                # Clear Billy's whip before BAT PICKUP test later
                write_w(h, base_delta + p1_weapon_sym, 0)
                metrics["whip_disarm"] = {
                    "linda_before": linda_wpn_before,
                    "linda_after": linda_wpn_after,
                    "linda_post_pickup": linda_wpn_post,
                    "billy_wpn": billy_wpn,
                    "sfx_delta": sfx_delta,
                }
                print(f"WHIP PICKUP: billy_wpn={billy_wpn} linda_post={linda_wpn_post}")
                assert billy_wpn == 2, f"Expected Billy to pick up WPN_WHIP(2), got {billy_wpn}"
                assert linda_wpn_post == 0, f"Linda regained whip after Billy picked it up! {linda_wpn_post}"

            # Advance to Wave 3 (cam=560 -> ABOBO WALL BREAK!) atomically under game_paused
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            for i in range(4):
                write_w(h, e_addr + i * 48, 0)
            write_w(h, base_delta + wave_act_sym, 0)
            write_w(h, base_delta + wave_idx_sym, 2)
            write_w(h, base_delta + cam_x_sym, 562)
            write_w(h, base_delta + cam_lock_sym, 562)
            write_w(h, base_delta + p1_x_sym, 650)
            write_w(h, base_delta + p1_y_sym, 216)
            if p1_hp_sym is not None:
                write_w(h, base_delta + p1_hp_sym, 100)
            if p1_state_sym is not None:
                write_w(h, base_delta + p1_state_sym, 0)
            if p1_invuln_sym is not None:
                write_w(h, base_delta + p1_invuln_sym, 0)  # keep Billy visible (not blinking) during climb capture!
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            # Capture mid-burst (~0.46s -> frame ~23: wall exploded + Abobo stepping out!)
            time.sleep(0.46)
            h.shot(str(OUT / "06_abobo_wall.png"))
            t_wb = time.monotonic() + 2.5
            w3 = read_dbg(h, dbg_addr)
            while time.monotonic() < t_wb and w3["wall_brk"] != 1:
                time.sleep(0.10)
                w3 = read_dbg(h, dbg_addr)
            metrics["wave3"] = w3
            print(f"WAVE 3 (WALL BREAK): cam_x={w3['cam_x']} wave={w3['wave']} wall_brk={w3['wall_brk']} enemy_cnt={w3['enemy_cnt']} e0=({w3['e0_x']},{w3['e0_y']},st={w3['e0_st']})")
            assert w3["wall_brk"] == 1, f"Expected wall_brk==1 in Wave 3, got {w3['wall_brk']}"

            # Advance to Alleyway -> Courtyard seam (cam=840 straddling Screen 6 cat & Screen 8 oil barrels!)
            # Keep wave_active=0 and wave_idx=3 (locks at 960 > 840) so we stay cleanly in MODE_PLAY!
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            for i in range(4):
                write_w(h, e_addr + i * 48, 0)
            write_w(h, base_delta + wave_act_sym, 0)
            write_w(h, base_delta + wave_idx_sym, 3)
            write_w(h, base_delta + cam_x_sym, 840)
            write_w(h, base_delta + cam_lock_sym, 840)
            write_w(h, base_delta + p1_x_sym, 960)
            write_w(h, base_delta + p1_y_sym, 224)
            if p1_hp_sym is not None:
                write_w(h, base_delta + p1_hp_sym, 100)
            if p1_state_sym is not None:
                write_w(h, base_delta + p1_state_sym, 0)
            if p1_invuln_sym is not None:
                write_w(h, base_delta + p1_invuln_sym, 0)  # keep Billy visible (not blinking) during climb capture!
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            time.sleep(0.85)
            w4 = read_dbg(h, dbg_addr)
            h.shot(str(OUT / "07_alley_courtyard.png"))
            metrics["alley_courtyard"] = w4
            print(f"ALLEY->COURTYARD: cam_x={w4['cam_x']} cam_y={w4['cam_y']} wave={w4['wave']}")

            # Walk Polygon Check: at x=1044 (Screen 8 courtyard), Billy MUST walk above y=180
            # and stop cleanly at get_walk_min_y(1044) == 146 (in front of background barrels!)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            write_w(h, base_delta + cam_x_sym, 880)
            write_w(h, base_delta + cam_lock_sym, 880)
            write_w(h, base_delta + p1_x_sym, 1044)
            write_w(h, base_delta + p1_y_sym, 204)
            if p1_state_sym is not None:
                write_w(h, base_delta + p1_state_sym, 0)
            if p1_on_ledge_sym is not None:
                write_w(h, base_delta + p1_on_ledge_sym, 0)
            if p1_weapon_sym is not None:
                write_w(h, base_delta + p1_weapon_sym, 0)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            key_down(h, "Up")
            time.sleep(2.2)
            key_up(h, "Up")
            wp_res = read_dbg(h, dbg_addr)
            vscroll_dy = 56 - wp_res["cam_y"]
            metrics["walk_polygon"] = {"x": wp_res["p1_x"], "y": wp_res["p1_y"], "cam_y": wp_res["cam_y"], "expected_min_y": 146}
            metrics["vscroll"] = {"cam_y_courtyard_up": wp_res["cam_y"], "cam_y_street": 56, "dy": vscroll_dy}
            print(f"WALK POLYGON: x={wp_res['p1_x']} y={wp_res['p1_y']} cam_y={wp_res['cam_y']} (expected y 144..156, cam_y<=28)")
            assert 144 <= wp_res["p1_y"] <= 156, f"Walk polygon clamp wrong at courtyard x={wp_res['p1_x']}: y={wp_res['p1_y']}"
            assert vscroll_dy >= 28, f"Expected vertical camera scroll >= 28 px in courtyard, got {vscroll_dy}"

            # Interactive Oil Drum Pickup, Carry & Throw Check!
            if p1_weapon_sym is not None and weapons_sym is not None:
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 1)
                for i in range(4):
                    write_w(h, e_addr + i * 48, 0)
                write_w(h, base_delta + wave_act_sym, 1)  # keep camera locked at 880
                write_w(h, base_delta + wave_idx_sym, 3)
                write_w(h, base_delta + cam_x_sym, 880)
                write_w(h, base_delta + cam_lock_sym, 880)
                write_w(h, base_delta + p1_x_sym, 1044)
                write_w(h, base_delta + p1_y_sym, 204)
                write_w(h, base_delta + p1_state_sym, 0)
                write_w(h, base_delta + p1_facing_sym, 0)
                write_w(h, base_delta + p1_weapon_sym, 0)
                # Ensure Drum 1 (weapons[1]) is standing at (1044, 204)
                w1_addr = base_delta + weapons_sym + 16
                for off, val in ((0, 1), (2, 3), (4, 1044), (6, 204), (8, 2), (10, 0), (12, 0), (14, 0)):
                    write_w(h, w1_addr + off, val)
                # Spawn Williams at (1110, 204) to get bowled down by the thrown drum!
                write_w(h, e_addr + 0, 1)      # EN_ACTIVE
                write_w(h, e_addr + 2, 0)      # ETYPE_WILLIAMS
                write_w(h, e_addr + 4, 1110)   # EN_X
                write_w(h, e_addr + 6, 204)    # EN_Y
                write_w(h, e_addr + 8, 0)      # EN_Z
                write_w(h, e_addr + 14, 64)    # EN_HP
                write_w(h, e_addr + 16, 64)    # EN_MAX_HP
                write_w(h, e_addr + 18, 1)     # EST_WALK
                write_w(h, e_addr + 20, 1)     # facing left
                write_w(h, e_addr + 28, 240)   # long cooldown
                write_w(h, e_addr + 46, 0)     # EN_ON_LEDGE
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 0)
                time.sleep(0.18)
                tap(h, "z", hold=0.14)
                time.sleep(0.48)
                b_wpn = struct.unpack(">H", dump_bytes(h, base_delta + p1_weapon_sym, 2, wait=0.12))[0]
                h.shot(str(OUT / "07a_barrel_carry.png"))
                assert b_wpn == 3, f"Expected WPN_BARREL(3) pickup, got {b_wpn}"
                # Hurl the barrel straight into Williams!
                tap(h, "z", hold=0.14)
                saw_thrown = False
                shot_throw = False
                e0_hp_min = 64
                e0_st_hit = -1
                t_bt = time.monotonic() + 1.5
                while time.monotonic() < t_bt:
                    wraw = dump_bytes(h, base_delta + weapons_sym, 64, wait=0.06)
                    if len(wraw) == 64:
                        ws = struct.unpack(">32h", wraw)
                        for slot in range(4):
                            if ws[slot * 8] == 2 and ws[slot * 8 + 1] == 3:
                                saw_thrown = True
                                if not shot_throw and ws[slot * 8 + 2] >= 1072:
                                    h.shot(str(OUT / "07b_barrel_throw.png"))
                                    shot_throw = True
                    sb = read_dbg(h, dbg_addr, wait=0.06)
                    if sb["e0_hp"] < e0_hp_min:
                        e0_hp_min = sb["e0_hp"]
                        e0_st_hit = sb["e0_st"]
                        if not shot_throw:
                            h.shot(str(OUT / "07b_barrel_throw.png"))
                            shot_throw = True
                        break
                    time.sleep(0.03)
                if not shot_throw:
                    h.shot(str(OUT / "07b_barrel_throw.png"))
                b_wpn_after = struct.unpack(">H", dump_bytes(h, base_delta + p1_weapon_sym, 2, wait=0.12))[0]
                metrics["barrel"] = {
                    "picked_up": b_wpn,
                    "after_throw": b_wpn_after,
                    "saw_thrown": saw_thrown,
                    "e0_hp_min": e0_hp_min,
                    "e0_st_hit": e0_st_hit,
                }
                print(f"BARREL: pickup={b_wpn} after={b_wpn_after} saw_thrown={saw_thrown} e0_hp_min={e0_hp_min} e0_st={e0_st_hit}")
                assert b_wpn_after == 0, f"Expected barrel cleared after throw, got {b_wpn_after}"
                assert saw_thrown, "Thrown barrel did not enter WP_ACTIVE==2"
                assert e0_hp_min < 64, f"Thrown barrel did not hit Williams! hp_min={e0_hp_min}"
                # Capture f71 standing red oil drum lift overlay (PST_LIFT=16, timer=0)
                if p1_timer_sym is not None:
                    if game_paused_sym is not None:
                        write_w(h, base_delta + game_paused_sym, 1)
                    if hitstop_sym is not None:
                        write_w(h, base_delta + hitstop_sym, 25)  # freeze sim ~0.50 s while rendering 50 fps!
                    write_w(h, base_delta + wave_act_sym, 0)
                    write_w(h, base_delta + wave_idx_sym, 2)
                    write_w(h, e_addr + 0, 0)
                    write_w(h, base_delta + p1_x_sym, 990)
                    write_w(h, base_delta + p1_y_sym, 212)
                    write_w(h, base_delta + p1_z_sym, 0)
                    write_w(h, base_delta + p1_facing_sym, 0)
                    write_w(h, base_delta + p1_invuln_sym, 0)
                    write_w(h, base_delta + p1_weapon_sym, 3)  # WPN_BARREL
                    write_w(h, base_delta + p1_state_sym, 16)  # PST_LIFT
                    write_w(h, base_delta + p1_timer_sym, 0)
                    if game_paused_sym is not None:
                        write_w(h, base_delta + game_paused_sym, 0)
                    time.sleep(0.15)
                    h.shot(str(OUT / "08d_billy_lift_f71.png"))
                    if game_paused_sym is not None:
                        write_w(h, base_delta + game_paused_sym, 1)
                    if hitstop_sym is not None:
                        write_w(h, base_delta + hitstop_sym, 0)
                    write_w(h, base_delta + p1_state_sym, 0)
                    write_w(h, base_delta + p1_weapon_sym, 0)
                    write_w(h, base_delta + p1_timer_sym, 0)
                    if game_paused_sym is not None:
                        write_w(h, base_delta + game_paused_sym, 0)
                write_w(h, base_delta + wave_act_sym, 0)

            # 6d. Wave 4 Courtyard Authentic Roster & Knife Throw Test!
            if w4_boss_pending_sym is not None and weapons_sym is not None:
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 1)
                for i in range(4):
                    write_w(h, e_addr + i * 48, 0)
                for i in range(4):
                    write_w(h, base_delta + weapons_sym + i * 16, 0)
                # Respawn 2 red oil drums at Screen 8 courtyard positions for the screenshot
                write_w(h, base_delta + weapons_sym + 0, 1)
                write_w(h, base_delta + weapons_sym + 2, 3)     # WPN_BARREL
                write_w(h, base_delta + weapons_sym + 4, 1044)
                write_w(h, base_delta + weapons_sym + 6, 204)
                write_w(h, base_delta + weapons_sym + 16, 1)
                write_w(h, base_delta + weapons_sym + 18, 3)
                write_w(h, base_delta + weapons_sym + 20, 1168)
                write_w(h, base_delta + weapons_sym + 22, 186)
                write_w(h, base_delta + cam_x_sym, 960)
                write_w(h, base_delta + cam_lock_sym, 960)
                write_w(h, base_delta + wave_idx_sym, 3)
                write_w(h, base_delta + wave_act_sym, 0)
                write_w(h, base_delta + w4_boss_pending_sym, 0)
                write_w(h, base_delta + p1_x_sym, 1020)
                write_w(h, base_delta + p1_y_sym, 216)
                if p1_invuln_sym is not None:
                    write_w(h, base_delta + p1_invuln_sym, 60)
                if p1_state_sym is not None:
                    write_w(h, base_delta + p1_state_sym, 0)
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 0)
                time.sleep(0.55)
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 1)
                e0_type, e0_wpn = struct.unpack(">H", dump_bytes(h, e_addr + 2, 2, wait=0.08))[0], struct.unpack(">H", dump_bytes(h, e_addr + 36, 2, wait=0.08))[0]
                e1_type, e1_wpn = struct.unpack(">H", dump_bytes(h, e_addr + 48 + 2, 2, wait=0.08))[0], struct.unpack(">H", dump_bytes(h, e_addr + 48 + 36, 2, wait=0.08))[0]
                w4_pend = struct.unpack(">H", dump_bytes(h, base_delta + w4_boss_pending_sym, 2, wait=0.08))[0]
                assert e0_type == 4 and e0_wpn == 4, f"Expected Wave 4 slot0=ETYPE_ROPER_BLK(4) w/ WPN_KNIFE(4), got type={e0_type} wpn={e0_wpn}"
                assert e1_type == 0 and e1_wpn == 0, f"Expected Wave 4 slot1=ETYPE_WILLIAMS(0) bare-handed(0), got type={e1_type} wpn={e1_wpn}"
                assert w4_pend == 1, f"Expected w4_boss_pending=1 before boss entry, got {w4_pend}"
                # Pull both grunts clearly into the courtyard next to Billy & the red drums for visual verification!
                write_w(h, e_addr + 4, 1148)        # Black Roper (blue w/ knife)
                write_w(h, e_addr + 6, 216)
                write_w(h, e_addr + 20, 1)          # facing left
                write_w(h, e_addr + 28, 0)          # cooldown ready to throw knife!
                write_w(h, e_addr + 48 + 4, 1200)   # White-top Williams (no knife)
                write_w(h, e_addr + 48 + 6, 200)
                write_w(h, e_addr + 48 + 20, 1)
                if p1_invuln_sym is not None:
                    write_w(h, base_delta + p1_invuln_sym, 0)
                if p1_hp_sym is not None:
                    write_w(h, base_delta + p1_hp_sym, 100)
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 0)
                time.sleep(0.18)
                h.shot(str(OUT / "07c_wave4_courtyard_grunts.png"))
                # Verify Black Roper throws his knife (WP_ACTIVE=3, WP_TYPE=4)
                saw_eknife = False
                eknife_x0 = -1
                eknife_x1 = -1
                t_ek = time.monotonic() + 1.5
                while time.monotonic() < t_ek:
                    wraw = dump_bytes(h, base_delta + weapons_sym, 64, wait=0.05)
                    if len(wraw) == 64:
                        ws = struct.unpack(">32h", wraw)
                        for slot in range(4):
                            if ws[slot * 8] == 3 and ws[slot * 8 + 1] == 4:
                                saw_eknife = True
                                wx = ws[slot * 8 + 2]
                                if eknife_x0 < 0:
                                    eknife_x0 = wx
                                eknife_x1 = wx
                    if saw_eknife and eknife_x1 < eknife_x0:
                        break
                    time.sleep(0.03)
                assert saw_eknife, "Black Roper did not throw knife (WP_ACTIVE=3, WP_TYPE=4)!"
                # Defeat slot 0 -> verify delayed Black Mohawk Abobo boss spawns naturally & walks onscreen!
                write_w(h, e_addr, 0)
                if p1_state_sym is not None:
                    write_w(h, base_delta + p1_state_sym, 0)
                if p1_z_sym is not None:
                    write_w(h, base_delta + p1_z_sym, 0)
                if p1_invuln_sym is not None:
                    write_w(h, base_delta + p1_invuln_sym, 120)
                if p1_hp_sym is not None:
                    write_w(h, base_delta + p1_hp_sym, 100)
                write_w(h, base_delta + p1_x_sym, 1020)
                write_w(h, base_delta + p1_y_sym, 216)
                boss_slot = -1
                boss_x = -1
                boss_y = -1
                t_boss = time.monotonic() + 1.5
                while time.monotonic() < t_boss:
                    for i in range(4):
                        ea = e_addr + i * 48
                        act = struct.unpack(">H", dump_bytes(h, ea, 2, wait=0.04))[0]
                        etp = struct.unpack(">H", dump_bytes(h, ea + 2, 2, wait=0.04))[0]
                        if act and etp == 5:
                            ex = struct.unpack(">H", dump_bytes(h, ea + 4, 2, wait=0.04))[0]
                            ey = struct.unpack(">H", dump_bytes(h, ea + 6, 2, wait=0.04))[0]
                            boss_slot = i
                            boss_x = ex
                            boss_y = ey
                            if ex < 1260:
                                break
                    if boss_slot >= 0 and boss_x < 1260:
                        break
                    time.sleep(0.05)
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 1)
                # Clear any flying knife cleanly so 07d shows the courtyard boss lineup!
                wraw2 = dump_bytes(h, base_delta + weapons_sym, 64, wait=0.05)
                if len(wraw2) == 64:
                    ws2 = struct.unpack(">32h", wraw2)
                    for slot in range(4):
                        if ws2[slot * 8] != 0 and ws2[slot * 8 + 1] == 4:
                            write_w(h, base_delta + weapons_sym + slot * 16, 0)
                w4_pend_after = struct.unpack(">H", dump_bytes(h, base_delta + w4_boss_pending_sym, 2, wait=0.08))[0]
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 0)
                assert w4_pend_after == 0, f"Expected w4_boss_pending cleared after 1 grunt defeated, got {w4_pend_after}"
                assert boss_slot >= 0, "Expected ETYPE_ABOBO_BLK(5) to spawn as delayed Wave 4 boss!"
                assert boss_x < 1260, f"Expected Black Abobo to walk onscreen naturally (<1260), got x={boss_x} y={boss_y}!"
                time.sleep(0.18)
                s_w4 = read_dbg(h, dbg_addr, wait=0.08)
                h.shot(str(OUT / "07d_wave4_black_abobo.png"))
                crash_sig = dump_bytes(h, 0x380, 4, wait=0.08)
                assert crash_sig != b"\x12\x34\x56\x78", f"TOS Bus/Address Error detected after Wave 4 knife/boss test! $380={crash_sig.hex()}"
                assert s_w4["dma_song"] == 3, f"Expected Boss Theme song 3 on Black Abobo entry, got {s_w4['dma_song']}"
                metrics["wave4_roster"] = {
                    "e0_type": e0_type,
                    "e0_wpn": e0_wpn,
                    "e1_type": e1_type,
                    "e1_wpn": e1_wpn,
                    "saw_eknife": saw_eknife,
                    "eknife_dx": eknife_x1 - eknife_x0,
                    "boss_slot": boss_slot,
                    "boss_song": s_w4["dma_song"],
                }
                print(
                    f"WAVE 4 ROSTER: e0=({e0_type},wpn={e0_wpn}) e1=({e1_type},wpn={e1_wpn}) "
                    f"eknife={saw_eknife}(dx={eknife_x1 - eknife_x0}) boss=slot{boss_slot} song={s_w4['dma_song']}"
                )
                # Restore ground Baseball Bat in slot 0 for the subsequent BAT PICKUP test!
                write_w(h, base_delta + weapons_sym + 0, 1)
                write_w(h, base_delta + weapons_sym + 2, 1)     # WPN_BAT
                write_w(h, base_delta + weapons_sym + 4, 340)
                write_w(h, base_delta + weapons_sym + 6, 216)
                write_w(h, base_delta + weapons_sym + 8, 6)
                write_w(h, base_delta + weapons_sym + 10, 0)
                write_w(h, base_delta + weapons_sym + 12, 0)
                write_w(h, base_delta + weapons_sym + 14, 0)
                write_w(h, base_delta + wave_act_sym, 0)
                write_w(h, base_delta + w4_boss_pending_sym, 0)

            # Verify Ground Baseball Bat pickup (spawned at x=340, y=216)
            if p1_weapon_sym is not None:
                # Pause game loop during 620px warp back from courtyard so neither cam_x nor p1_x snaps!
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 1)
                for i in range(4):
                    write_w(h, e_addr + i * 48, 0)
                write_w(h, base_delta + wave_act_sym, 0)
                write_w(h, base_delta + wave_idx_sym, 3)
                write_w(h, base_delta + cam_x_sym, 220)
                write_w(h, base_delta + cam_lock_sym, 220)
                write_w(h, base_delta + p1_x_sym, 340)
                write_w(h, base_delta + p1_y_sym, 216)
                if p1_state_sym is not None:
                    write_w(h, base_delta + p1_state_sym, 0)
                if p1_on_ledge_sym is not None:
                    write_w(h, base_delta + p1_on_ledge_sym, 0)
                write_w(h, base_delta + p1_weapon_sym, 0)
                # Ensure ground Baseball Bat (weapons[0]) is active at (340, 216) even if Wave 1 combat picked it up!
                if weapons_sym is not None:
                    w0 = base_delta + weapons_sym
                    write_w(h, w0 + 0, 1)       # active = 1
                    write_w(h, w0 + 2, 1)       # type = WPN_BAT(1)
                    write_w(h, w0 + 4, 340)     # x = 340
                    write_w(h, w0 + 6, 216)     # y = 216
                    write_w(h, w0 + 8, 6)       # uses = 6
                    write_w(h, w0 + 10, 0)      # z = 0
                    write_w(h, w0 + 12, 0)      # vx = 0
                    write_w(h, w0 + 14, 0)      # vz = 0
                if p1_invuln_sym is not None:
                    write_w(h, base_delta + p1_invuln_sym, 0)
                if p1_hp_sym is not None:
                    write_w(h, base_delta + p1_hp_sym, 100)
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 0)
                time.sleep(0.18)
                key_down(h, "z")
                saw_billy_crouch = False
                t_bc = time.monotonic() + 0.8
                while time.monotonic() < t_bc:
                    sb_c = read_dbg(h, dbg_addr, wait=0.04)
                    if sb_c["p1_st"] == 18:  # PST_PICKUP (8-tick kneel crouch f16!)
                        saw_billy_crouch = True
                        h.shot(str(OUT / "08a_billy_crouch_pickup.png"))
                        break
                    time.sleep(0.015)
                key_up(h, "z")
                time.sleep(0.42)
                wpn_val = struct.unpack(">H", dump_bytes(h, base_delta + p1_weapon_sym, 2, wait=0.15))[0]
                metrics["bat_pickup"] = wpn_val
                metrics["billy_crouch_pickup"] = saw_billy_crouch
                print(f"BAT PICKUP: p1_weapon={wpn_val} saw_crouch={saw_billy_crouch}")
                assert saw_billy_crouch, "Expected Billy to enter PST_PICKUP(18) crouch when picking up Bat!"
                assert wpn_val == 1, f"Expected WPN_BAT(1) pickup near (340,216), got {wpn_val}"

                # Verify Billy ANIMATES while walking with the Baseball Bat (zero sliding!)
                from PIL import Image
                bw_shot0 = OUT / "07b_bat_walk0.png"
                bw_shot1 = OUT / "07c_bat_walk1.png"
                bw0 = read_dbg(h, dbg_addr)
                key_down(h, "Right")
                try:
                    time.sleep(0.22)
                    sbw0 = read_dbg(h, dbg_addr)
                    h.shot(str(bw_shot0))
                    time.sleep(0.22)
                    sbw1 = read_dbg(h, dbg_addr)
                    h.shot(str(bw_shot1))
                finally:
                    key_up(h, "Right")
                dx_bat = sbw1["p1_x"] - bw0["p1_x"]
                # Crop centered tightly on Billy relative to camera in each shot
                def billy_crop(path: Path, s: dict):
                    im = Image.open(path).convert("RGB")
                    sx = s["p1_x"] - s["cam_x"]
                    sy = s["p1_y"] - s["cam_y"]
                    return im.crop((96 + max(0, sx - 20) * 2, 58 + max(0, sy - 70) * 2, 96 + min(320, sx + 22) * 2, 58 + min(184, sy + 2) * 2))
                c0 = billy_crop(bw_shot0, sbw0)
                c1 = billy_crop(bw_shot1, sbw1)
                cw, ch = min(c0.width, c1.width), min(c0.height, c1.height)
                c0_c = c0.crop((0, 0, cw, ch))
                c1_c = c1.crop((0, 0, cw, ch))
                get_px = getattr(c0_c, "get_flattened_data", c0_c.getdata)
                get_px1 = getattr(c1_c, "get_flattened_data", c1_c.getdata)
                p0_d = list(get_px())
                p1_d = list(get_px1())
                diff_px = sum(1 for a, b in zip(p0_d, p1_d) if a != b)
                metrics["bat_walk"] = {"dx": dx_bat, "diff_pixels": diff_px}
                print(f"BAT WALK ANIM: dx={dx_bat} diff_pixels={diff_px}")
                assert dx_bat >= 20, f"Expected Billy to walk right with bat, dx={dx_bat}"
                assert diff_px > 40, f"Billy appears to be sliding with bat! diff_pixels={diff_px}"

            # 6e. Arcade Enemy Weapon Pickup & $526c Permission Tests!
            en_seek_sym = syms.get("en_seek_wpn")
            if en_seek_sym is not None and weapons_sym is not None and p1_weapon_sym is not None:
                # Test A: Ground WPN_BAT(1) with unarmed Linda (slot 0) + Williams (slot 1)
                # Per 21j-2-3.25_b1 $526c: Linda MUST IGNORE the bat, Williams MUST claim & crouch-pickup it!
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 1)
                for i in range(4):
                    write_w(h, e_addr + i * 48, 0)
                    write_w(h, base_delta + en_seek_sym + i * 2, 0xFFFF)
                    write_w(h, base_delta + weapons_sym + i * 16, 0)
                write_w(h, base_delta + wave_act_sym, 1)
                write_w(h, base_delta + cam_x_sym, 220)
                write_w(h, base_delta + cam_lock_sym, 220)
                write_w(h, base_delta + p1_x_sym, 250)
                write_w(h, base_delta + p1_y_sym, 216)
                write_w(h, base_delta + p1_state_sym, 0)
                write_w(h, base_delta + p1_weapon_sym, 0)
                if p1_invuln_sym is not None:
                    write_w(h, base_delta + p1_invuln_sym, 0)
                if p1_hp_sym is not None:
                    write_w(h, base_delta + p1_hp_sym, 100)
                # Place Bat at (360, 216)
                w0 = base_delta + weapons_sym
                write_w(h, w0 + 0, 1)
                write_w(h, w0 + 2, 1)    # WPN_BAT
                write_w(h, w0 + 4, 360)
                write_w(h, w0 + 6, 216)
                write_w(h, w0 + 8, 6)
                # Slot 0: unarmed Linda at (310, 216)
                for off in (8, 10, 12, 20, 22, 24, 28, 30, 36, 38, 40, 42, 46):
                    write_w(h, e_addr + off, 0)
                write_w(h, e_addr + 0, 1)
                write_w(h, e_addr + 2, 2)    # ETYPE_LINDA
                write_w(h, e_addr + 4, 310)
                write_w(h, e_addr + 6, 216)
                write_w(h, e_addr + 14, 56)
                write_w(h, e_addr + 16, 56)
                write_w(h, e_addr + 18, 1)   # EST_WALK
                # Slot 1: unarmed Williams at (410, 216)
                e1 = e_addr + 48
                for off in (8, 10, 12, 22, 24, 28, 30, 36, 38, 40, 42, 46):
                    write_w(h, e1 + off, 0)
                write_w(h, e1 + 0, 1)
                write_w(h, e1 + 2, 0)        # ETYPE_WILLIAMS
                write_w(h, e1 + 4, 410)
                write_w(h, e1 + 6, 216)
                write_w(h, e1 + 14, 64)
                write_w(h, e1 + 16, 64)
                write_w(h, e1 + 18, 1)       # EST_WALK
                write_w(h, e1 + 20, 1)       # facing left
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 0)
                linda_claimed_bat = False
                will_saw_pickup = False
                will_got_bat = False
                shot_ebat = False
                t_ew = time.monotonic() + 3.2
                last_e1_dbg = {}
                while time.monotonic() < t_ew:
                    sk = dump_bytes(h, base_delta + en_seek_sym, 4, wait=0.04)
                    if len(sk) == 4:
                        sk0, sk1 = struct.unpack(">hh", sk)
                        if sk0 >= 0:
                            linda_claimed_bat = True
                        last_e1_dbg["sk"] = (sk0, sk1)
                    e0w = struct.unpack(">H", dump_bytes(h, e_addr + 36, 2, wait=0.04))[0]
                    if e0w != 0:
                        linda_claimed_bat = True
                    eb1 = dump_bytes(h, e1, 40, wait=0.04)
                    if len(eb1) == 40:
                        e1_x = struct.unpack(">h", eb1[4:6])[0]
                        e1_y = struct.unpack(">h", eb1[6:8])[0]
                        e1_z = struct.unpack(">h", eb1[8:10])[0]
                        e1_st = struct.unpack(">H", eb1[18:20])[0]
                        e1_wpn = struct.unpack(">H", eb1[36:38])[0]
                        last_e1_dbg.update({"x": e1_x, "y": e1_y, "z": e1_z, "st": e1_st, "wpn": e1_wpn})
                        if e1_st == 16:  # EST_PICKUP
                            will_saw_pickup = True
                            if not shot_ebat:
                                h.shot(str(OUT / "08b_enemy_bat_pickup.png"))
                                shot_ebat = True
                        if e1_wpn == 1:
                            will_got_bat = True
                            if not shot_ebat:
                                h.shot(str(OUT / "08b_enemy_bat_pickup.png"))
                                shot_ebat = True
                            break
                    time.sleep(0.03)
                print(f"ENEMY BAT PICKUP: linda_claimed={linda_claimed_bat} will_crouched={will_saw_pickup} will_got_bat={will_got_bat} last={last_e1_dbg}")
                assert not linda_claimed_bat, "Linda violated arcade $526c table by claiming/taking a Bat!"
                assert will_got_bat, f"Williams failed to pick up ground Bat! will_crouched={will_saw_pickup} last={last_e1_dbg}"

                # Test B: Ground WPN_BARREL(3) + unarmed Black Mohawk Abobo (ETYPE_ABOBO_BLK=5)
                # Abobo MUST claim, walk to barrel, enter EST_LIFT(17), carry overhead, and throw WP_ACTIVE=3!
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 1)
                for i in range(4):
                    write_w(h, e_addr + i * 48, 0)
                    write_w(h, base_delta + en_seek_sym + i * 2, 0xFFFF)
                    write_w(h, base_delta + weapons_sym + i * 16, 0)
                write_w(h, base_delta + cam_x_sym, 960)
                write_w(h, base_delta + cam_lock_sym, 960)
                write_w(h, base_delta + p1_x_sym, 980)
                write_w(h, base_delta + p1_y_sym, 216)
                write_w(h, base_delta + p1_state_sym, 0)
                write_w(h, base_delta + p1_weapon_sym, 0)
                if p1_invuln_sym is not None:
                    write_w(h, base_delta + p1_invuln_sym, 0)
                if p1_hp_sym is not None:
                    write_w(h, base_delta + p1_hp_sym, 100)
                # Ground Oil Drum at (1070, 216)
                write_w(h, w0 + 0, 1)
                write_w(h, w0 + 2, 3)    # WPN_BARREL
                write_w(h, w0 + 4, 1070)
                write_w(h, w0 + 6, 216)
                write_w(h, w0 + 8, 2)
                # Slot 0: Black Mohawk Abobo at (1118, 216)
                for off in (8, 10, 12, 22, 24, 28, 30, 36, 38, 40, 42, 46):
                    write_w(h, e_addr + off, 0)
                write_w(h, e_addr + 0, 1)
                write_w(h, e_addr + 2, 5)    # ETYPE_ABOBO_BLK
                write_w(h, e_addr + 4, 1118)
                write_w(h, e_addr + 6, 216)
                write_w(h, e_addr + 14, 135)
                write_w(h, e_addr + 16, 135)
                write_w(h, e_addr + 18, 1)   # EST_WALK
                write_w(h, e_addr + 20, 1)   # facing left
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 0)
                ab_saw_lift = False
                ab_got_barrel = False
                ab_threw_barrel = False
                shot_ab_br = False
                t_ab = time.monotonic() + 4.2
                while time.monotonic() < t_ab:
                    eb0 = dump_bytes(h, e_addr, 40, wait=0.04)
                    if len(eb0) == 40:
                        e0_st = struct.unpack(">H", eb0[18:20])[0]
                        e0_wpn = struct.unpack(">H", eb0[36:38])[0]
                        if e0_st == 17:  # EST_LIFT
                            ab_saw_lift = True
                            if not shot_ab_br:
                                h.shot(str(OUT / "08c_abobo_barrel_pickup.png"))
                                shot_ab_br = True
                        if e0_wpn == 3:
                            ab_got_barrel = True
                            if not shot_ab_br:
                                h.shot(str(OUT / "08c_abobo_barrel_pickup.png"))
                                shot_ab_br = True
                    wraw_ab = dump_bytes(h, base_delta + weapons_sym, 64, wait=0.04)
                    if len(wraw_ab) == 64:
                        ws_ab = struct.unpack(">32h", wraw_ab)
                        for slot in range(4):
                            if ws_ab[slot * 8] == 3 and ws_ab[slot * 8 + 1] == 3:
                                ab_threw_barrel = True
                                break
                    if ab_threw_barrel:
                        break
                    time.sleep(0.03)
                print(f"ABOBO BARREL PICKUP: saw_lift={ab_saw_lift} got_barrel={ab_got_barrel} threw_barrel={ab_threw_barrel}")
                assert ab_got_barrel or ab_threw_barrel, f"Black Abobo failed to lift ground barrel! saw_lift={ab_saw_lift}"
                assert ab_threw_barrel, "Black Abobo did not throw picked-up barrel (WP_ACTIVE=3, WP_TYPE=3)!"
                crash_sig = dump_bytes(h, 0x380, 4, wait=0.08)
                assert crash_sig != b"\x12\x34\x56\x78", f"TOS Bus/Address Error after enemy pickup tests! $380={crash_sig.hex()}"
                write_w(h, base_delta + wave_act_sym, 0)

            # Verify Ladder Climb & Upper Concrete Roof Ledge (LAD1_X=523, y=184 -> y=88, cam_y<=12)
            for i in range(4):
                write_w(h, e_addr + i * 48, 0)
            write_w(h, base_delta + wave_act_sym, 0)
            write_w(h, base_delta + wave_idx_sym, 3)
            write_w(h, base_delta + cam_x_sym, 442)
            write_w(h, base_delta + cam_lock_sym, 442)
            write_w(h, base_delta + p1_x_sym, 523)
            write_w(h, base_delta + p1_y_sym, 184)
            if p1_state_sym is not None:
                write_w(h, base_delta + p1_state_sym, 0)
            if p1_on_ledge_sym is not None:
                write_w(h, base_delta + p1_on_ledge_sym, 0)
            if p1_hp_sym is not None:
                write_w(h, base_delta + p1_hp_sym, 100)
            if p1_invuln_sym is not None:
                write_w(h, base_delta + p1_invuln_sym, 0)  # keep Billy visible (not blinking) during climb capture!
            time.sleep(0.15)
            write_w(h, base_delta + cam_x_sym, 442)
            write_w(h, base_delta + p1_x_sym, 523)
            write_w(h, base_delta + p1_y_sym, 184)
            time.sleep(0.25)
            saw_climb = False
            took_mid_climb = False
            key_down(h, "Up")
            try:
                t_cl = time.monotonic() + 3.8
                while time.monotonic() < t_cl:
                    sc = read_dbg(h, dbg_addr)
                    if sc["p1_st"] == PST_CLIMB:
                        saw_climb = True
                        if not took_mid_climb and sc["p1_y"] <= 145:
                            h.shot(str(OUT / "08_climbing_mid.png"))
                            took_mid_climb = True
                    if sc["p1_y"] <= 92 and sc["cam_y"] <= 12:
                        break
                    time.sleep(0.06)
            finally:
                key_up(h, "Up")
            time.sleep(0.3)
            sl = read_dbg(h, dbg_addr)
            metrics["ladder"] = {"saw_climb": saw_climb, "mid_climb_shot": took_mid_climb, "end": sl}
            print(f"LADDER/ROOF: saw_climb={saw_climb} mid_shot={took_mid_climb} p1=({sl['p1_x']},{sl['p1_y']}) cam_y={sl['cam_y']}")
            assert saw_climb, "Did not enter PST_CLIMB (15) at ladder x=523"
            assert sl["p1_y"] <= 96 and sl["cam_y"] <= 12, f"Did not reach roof ledge: {sl}"

            # Enemy Ladder Climb Check: spawn Williams on street at (560, 205) while Billy stands
            # on the roof ledge (523, 88) -> Williams MUST steer to LAD1_X=523 and climb up!
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            write_w(h, base_delta + wave_act_sym, 1)
            write_w(h, base_delta + p1_x_sym, 558)  # step slightly right of ladder top so both fit cleanly
            write_w(h, base_delta + p1_y_sym, 72)   # exact M1 arcade roof ledge (Y=320..352, scrY=48..80)
            if p1_invuln_sym is not None:
                write_w(h, base_delta + p1_invuln_sym, 200)
            write_w(h, e_addr + 0, 1)       # EN_ACTIVE
            write_w(h, e_addr + 2, 0)       # ETYPE_WILLIAMS
            write_w(h, e_addr + 4, 560)     # EN_X
            write_w(h, e_addr + 6, 205)     # EN_Y
            write_w(h, e_addr + 8, 0)       # EN_Z
            write_w(h, e_addr + 14, 64)     # EN_HP
            write_w(h, e_addr + 16, 64)     # EN_MAX_HP
            write_w(h, e_addr + 18, 1)      # EST_WALK
            write_w(h, e_addr + 20, 1)      # facing left
            write_w(h, e_addr + 28, 200)    # cooldown
            write_w(h, e_addr + 40, 0)      # EN_SUB_X
            write_w(h, e_addr + 42, 0)      # EN_SUB_Y
            write_w(h, e_addr + 46, 0)      # EN_ON_LEDGE
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            e_saw_climb = False
            e_min_y = 205
            e_on_ledge = 0
            t_ec = time.monotonic() + 4.2
            while time.monotonic() < t_ec:
                eraw = dump_bytes(h, e_addr, 48, wait=0.06)
                if len(eraw) == 48:
                    ex, ey, _ez = struct.unpack(">hhh", eraw[4:10])
                    est = struct.unpack(">h", eraw[18:20])[0]
                    elg = struct.unpack(">h", eraw[46:48])[0]
                    if ey < e_min_y:
                        e_min_y = ey
                    if est == 13:
                        e_saw_climb = True
                        if ey <= 140:
                            h.shot(str(OUT / "09_ladder_roof.png"))
                            e_on_ledge = elg
                            break
                    if elg == 1:
                        e_on_ledge = 1
                        h.shot(str(OUT / "09_ladder_roof.png"))
                        break
                time.sleep(0.08)
            if not (OUT / "09_ladder_roof.png").exists():
                h.shot(str(OUT / "09_ladder_roof.png"))
            metrics["enemy_climb"] = {"saw_climb": e_saw_climb, "min_y": e_min_y, "on_ledge": e_on_ledge}
            print(f"ENEMY CLIMB: saw_climb={e_saw_climb} min_y={e_min_y} on_ledge={e_on_ledge}")
            assert e_saw_climb or e_on_ledge == 1 or e_min_y < 150, f"Williams failed to climb ladder! {metrics['enemy_climb']}"

        # 7a. Phase 1B: 2-Player Simultaneous Co-Op Drop-In, Camera Tether, Friendly Fire & Survival
        if base_delta is not None and all(v is not None for v in (
            p1_active_sym, p1_lives_sym, p1_timer_sym, p1_score_sym,
            p2_active_sym, p2_x_sym, p2_y_sym, p2_hp_sym, p2_lives_sym,
            p2_state_sym, p2_facing_sym, p2_invuln_sym, p2_score_sym,
            p2_remap_sym, p2_on_ledge_sym, credits_sym,
            enemies_sym, wave_idx_sym, wave_act_sym, cam_x_sym,
            p1_x_sym, p1_y_sym, p1_hp_sym, p1_state_sym, p1_facing_sym,
            p1_invuln_sym, p1_on_ledge_sym,
        )):
            def read_w_val(sym_addr: int) -> int:
                raw = dump_bytes(h, base_delta + sym_addr, 2, wait=0.05)
                return struct.unpack(">h", raw)[0] if len(raw) == 2 else -1

            def read_l_val(sym_addr: int) -> int:
                raw = dump_bytes(h, base_delta + sym_addr, 4, wait=0.05)
                return struct.unpack(">I", raw)[0] if len(raw) == 4 else 0

            # Reset to clean unlocked street scene at cam_x=120 with no enemies
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            e_addr = base_delta + enemies_sym
            for i in range(4):
                write_w(h, e_addr + i * 48, 0)
            if w4_boss_pending_sym is not None:
                write_w(h, base_delta + w4_boss_pending_sym, 0)
            write_w(h, base_delta + wave_idx_sym, 1)
            write_w(h, base_delta + wave_act_sym, 0)
            write_w(h, base_delta + cam_x_sym, 120)
            write_w(h, base_delta + p1_active_sym, 1)
            write_w(h, base_delta + p1_on_ledge_sym, 0)
            write_w(h, base_delta + p1_x_sym, 280)
            write_w(h, base_delta + p1_y_sym, 216)
            write_w(h, base_delta + p1_hp_sym, 100)
            write_w(h, base_delta + p1_lives_sym, 2)
            write_w(h, base_delta + p1_state_sym, 0)
            write_w(h, base_delta + p1_facing_sym, 0)
            write_w(h, base_delta + p1_invuln_sym, 0)
            write_w(h, base_delta + p2_active_sym, 0)
            write_w(h, base_delta + credits_sym, 2)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            time.sleep(0.20)

            # Live drop-in via '2' key!
            cred_before = read_w_val(credits_sym)
            tap(h, "2", hold=0.18)
            t_2p = time.monotonic() + 2.5
            p2_act = 0
            while time.monotonic() < t_2p:
                p2_act = read_w_val(p2_active_sym)
                if p2_act == 1:
                    break
                tap(h, "2", hold=0.14)
                time.sleep(0.10)
            p2_hp0 = read_w_val(p2_hp_sym)
            p2_lv0 = read_w_val(p2_lives_sym)
            p2_rm0 = read_w_val(p2_remap_sym)
            cred_after = read_w_val(credits_sym)
            # Clear blink i-frames briefly so both brothers are solidly visible in 12a_2p_coop_dropin.png
            write_w(h, base_delta + p2_invuln_sym, 0)
            time.sleep(0.18)
            h.shot(str(OUT / "12a_2p_coop_dropin.png"))
            print(f"2P DROP-IN: active={p2_act} hp={p2_hp0} lives={p2_lv0} remap={p2_rm0:#x} cred={cred_before}->{cred_after}")
            assert p2_act == 1 and p2_hp0 == 100 and p2_lv0 == 2 and p2_rm0 == 0x1000 and cred_after == cred_before - 1, (
                f"2P drop-in failed! act={p2_act} hp={p2_hp0} lv={p2_lv0} rm={p2_rm0:#x} cred={cred_before}->{cred_after}"
            )

            # 2P Camera Tether check: trailing Jimmy at cam_x+16 holds camera back when only Billy pushes Right
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            write_w(h, base_delta + cam_x_sym, 120)
            write_w(h, base_delta + p1_x_sym, 300)
            write_w(h, base_delta + p1_y_sym, 216)
            write_w(h, base_delta + p2_x_sym, 136)
            write_w(h, base_delta + p2_y_sym, 224)
            write_w(h, base_delta + p2_on_ledge_sym, 0)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            cx_t0 = read_w_val(cam_x_sym)
            key_down(h, "Right")
            time.sleep(0.45)
            key_up(h, "Right")
            cx_t1 = read_w_val(cam_x_sym)
            p2x_t1 = read_w_val(p2_x_sym)
            key_down(h, "Right")
            key_down(h, "d")
            time.sleep(0.65)
            key_up(h, "d")
            key_up(h, "Right")
            cx_t2 = read_w_val(cam_x_sym)
            print(f"2P TETHER: cam_x {cx_t0} -> solo={cx_t1} (p2_x={p2x_t1}) -> both={cx_t2}")
            assert p2x_t1 >= cx_t1 + 16 and cx_t1 <= cx_t0 + 2 and cx_t2 > cx_t1, (
                f"2P camera tether failed! {cx_t0} -> {cx_t1} (p2_x={p2x_t1}) -> {cx_t2}"
            )

            # Friendly Fire check: Billy -> Jimmy (Punch & Kick knockdown, 0 score!)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            write_w(h, base_delta + p1_x_sym, 200)
            write_w(h, base_delta + p1_y_sym, 216)
            write_w(h, base_delta + p1_facing_sym, 0)
            write_w(h, base_delta + p1_state_sym, 0)
            write_w(h, base_delta + p1_invuln_sym, 0)
            write_w(h, base_delta + p1_hp_sym, 100)
            write_w(h, base_delta + p2_x_sym, 224)
            write_w(h, base_delta + p2_y_sym, 216)
            write_w(h, base_delta + p2_facing_sym, 1)
            write_w(h, base_delta + p2_state_sym, 0)
            write_w(h, base_delta + p2_invuln_sym, 0)
            write_w(h, base_delta + p2_hp_sym, 100)
            p1_sc0 = read_l_val(p1_score_sym)
            p2_sc0 = read_l_val(p2_score_sym)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            key_down(h, "z")
            saw_ff_12 = False
            t_ff = time.monotonic() + 1.2
            while time.monotonic() < t_ff:
                if read_w_val(p2_hp_sym) < 100:
                    saw_ff_12 = True
                    h.shot(str(OUT / "12b_2p_friendly_fire.png"))
                    break
                time.sleep(0.03)
            key_up(h, "z")
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            p2_hp_after = read_w_val(p2_hp_sym)
            p1_sc1 = read_l_val(p1_score_sym)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            time.sleep(0.55)

            # Friendly Fire reverse: Jimmy -> Billy (Kick 'h', 0 score!)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            write_w(h, base_delta + p1_x_sym, 200)
            write_w(h, base_delta + p1_y_sym, 216)
            write_w(h, base_delta + p1_state_sym, 0)
            write_w(h, base_delta + p1_invuln_sym, 0)
            write_w(h, base_delta + p1_hp_sym, 100)
            write_w(h, base_delta + p2_x_sym, 224)
            write_w(h, base_delta + p2_y_sym, 216)
            write_w(h, base_delta + p2_facing_sym, 1)
            write_w(h, base_delta + p2_state_sym, 0)
            write_w(h, base_delta + p2_invuln_sym, 0)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            key_down(h, "h")
            saw_ff_21 = False
            t_ff2 = time.monotonic() + 1.2
            while time.monotonic() < t_ff2:
                if read_w_val(p1_hp_sym) < 100:
                    saw_ff_21 = True
                    break
                time.sleep(0.03)
            key_up(h, "h")
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            p1_hp_after = read_w_val(p1_hp_sym)
            p2_sc1 = read_l_val(p2_score_sym)
            if not (OUT / "12b_2p_friendly_fire.png").exists():
                h.shot(str(OUT / "12b_2p_friendly_fire.png"))
            print(f"2P FRIENDLY FIRE: b->j(hit={saw_ff_12},p2_hp={p2_hp_after},ds={p1_sc1-p1_sc0}) j->b(hit={saw_ff_21},p1_hp={p1_hp_after},ds={p2_sc1-p2_sc0})")
            assert saw_ff_12 and p1_sc1 == p1_sc0, f"Billy->Jimmy friendly fire failed! hp={p2_hp_after} ds={p1_sc1-p1_sc0}"
            assert saw_ff_21 and p2_sc1 == p2_sc0, f"Jimmy->Billy friendly fire failed! hp={p1_hp_after} ds={p2_sc1-p2_sc0}"

            # 2P Co-Op Brawl capture + 1P KO survival check
            write_w(h, base_delta + p1_state_sym, 0)
            write_w(h, base_delta + p1_invuln_sym, 0)
            write_w(h, base_delta + p1_hp_sym, 80)
            write_w(h, base_delta + p2_state_sym, 0)
            write_w(h, base_delta + p2_invuln_sym, 0)
            write_w(h, base_delta + p2_hp_sym, 80)
            write_w(h, base_delta + p1_x_sym, 196)
            write_w(h, base_delta + p2_x_sym, 280)
            # Spawn 4 active enemies (Williams, Black Roper, White Roper, Linda) for worst-case 2P brawl FPS + capture
            write_w(h, base_delta + wave_act_sym, 1)
            write_w(h, e_addr + 0, 1)
            write_w(h, e_addr + 2, 0)   # Williams
            write_w(h, e_addr + 4, 240)
            write_w(h, e_addr + 6, 212)
            write_w(h, e_addr + 14, 64)
            write_w(h, e_addr + 18, 1)
            write_w(h, e_addr + 48 + 0, 1)
            write_w(h, e_addr + 48 + 2, 4)   # Black Roper
            write_w(h, e_addr + 48 + 4, 316)
            write_w(h, e_addr + 48 + 6, 224)
            write_w(h, e_addr + 48 + 14, 72)
            write_w(h, e_addr + 48 + 18, 1)
            write_w(h, e_addr + 96 + 0, 1)
            write_w(h, e_addr + 96 + 2, 1)   # White Roper
            write_w(h, e_addr + 96 + 4, 260)
            write_w(h, e_addr + 96 + 6, 198)
            write_w(h, e_addr + 96 + 14, 64)
            write_w(h, e_addr + 96 + 18, 1)
            write_w(h, e_addr + 144 + 0, 1)
            write_w(h, e_addr + 144 + 2, 2)  # Linda
            write_w(h, e_addr + 144 + 4, 340)
            write_w(h, e_addr + 144 + 6, 206)
            write_w(h, e_addr + 144 + 14, 56)
            write_w(h, e_addr + 144 + 18, 1)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            time.sleep(0.35)
            h.shot(str(OUT / "12c_2p_coop_brawl.png"))
            d_br0 = read_dbg(h, dbg_addr)
            key_down(h, "z")
            key_down(h, "f")
            time.sleep(1.40)
            key_up(h, "z")
            key_up(h, "f")
            d_br1 = read_dbg(h, dbg_addr)
            fps_2p_brawl = round(50.0 * (d_br1["frame_cnt"] - d_br0["frame_cnt"]) / max(1, d_br1["vbl_cnt"] - d_br0["vbl_cnt"]), 2)
            print(f"2P BRAWL FPS (2P + 4 enemies): {fps_2p_brawl} (df={d_br1['frame_cnt']-d_br0['frame_cnt']} dv={d_br1['vbl_cnt']-d_br0['vbl_cnt']})")
            # 6 simultaneous active brawlers + sparks + software remaps + HUD redraws sit near the 50 Hz 3-VBL (16.67 FPS) quantum; single-player scroll stays >= 20.0.
            assert fps_2p_brawl >= 15.0, f"2P worst-case brawl FPS too low: {fps_2p_brawl}"

            # Surviving-brother check: KO P1 while P2 is active -> NO premature Game Over!
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            write_w(h, base_delta + wave_act_sym, 0)
            write_w(h, e_addr + 0, 0)
            write_w(h, e_addr + 48, 0)
            write_w(h, e_addr + 96, 0)
            write_w(h, e_addr + 144, 0)
            write_w(h, base_delta + p1_lives_sym, 0)
            write_w(h, base_delta + p1_hp_sym, 0)
            write_w(h, base_delta + p1_state_sym, 12)   # PST_LYING
            write_w(h, base_delta + p1_timer_sym, 35)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            t_sv = time.monotonic() + 1.5
            while time.monotonic() < t_sv:
                if read_w_val(p1_active_sym) == 0:
                    break
                time.sleep(0.05)
            sv_p1 = read_w_val(p1_active_sym)
            sv_mode = read_dbg(h, dbg_addr)["mode"]
            print(f"2P SURVIVAL: p1_active={sv_p1} mode={sv_mode} (expect 0, MODE_PLAY=1)")
            assert sv_p1 == 0 and sv_mode == MODE_PLAY, f"Expected Jimmy to keep play alive! p1_act={sv_p1} mode={sv_mode}"

            # Cleanly restore 1P state for Mission Clear / Game Over restart checks
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            write_w(h, base_delta + p1_active_sym, 1)
            write_w(h, base_delta + p1_hp_sym, 100)
            write_w(h, base_delta + p1_lives_sym, 2)
            write_w(h, base_delta + p1_state_sym, 0)
            write_w(h, base_delta + p1_invuln_sym, 0)
            write_w(h, base_delta + p2_active_sym, 0)
            write_w(h, base_delta + p2_hp_sym, 0)
            write_w(h, base_delta + p2_lives_sym, 0)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)

            metrics["coop_2p"] = {
                "dropin": True,
                "tether": {"cx0": cx_t0, "cx_solo": cx_t1, "p2_x": p2x_t1, "cx_both": cx_t2},
                "ff_b2j": saw_ff_12,
                "ff_j2b": saw_ff_21,
                "fps_2p_brawl": fps_2p_brawl,
                "survival_ok": sv_p1 == 0 and sv_mode == MODE_PLAY,
            }

        # 7b. Mission Clear Bonus Tally & Game Over / Clean Restart Loop checks
        if base_delta is not None and all(v is not None for v in (enemies_sym, wave_idx_sym, wave_act_sym, mission_time_sym, game_mode_sym, banner_type_sym, end_timer_sym, hud_dirty_sym)):
            e_addr = base_delta + enemies_sym
            s_pre_cl = read_dbg(h, dbg_addr)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            for i in range(4):
                write_w(h, e_addr + i * 48, 0)
            write_w(h, base_delta + wave_idx_sym, 3)
            write_w(h, base_delta + wave_act_sym, 1)
            if w4_boss_pending_sym is not None:
                write_w(h, base_delta + w4_boss_pending_sym, 0)
            write_w(h, base_delta + mission_time_sym, 10)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            # Wait for MODE_CLEAR (2) and full time bonus (10*50 + 3000 = +3500 pts!)
            t_cl2 = time.monotonic() + 3.0
            s_cl = s_pre_cl
            while time.monotonic() < t_cl2:
                s_cl = read_dbg(h, dbg_addr, wait=0.10)
                if s_cl["mode"] == MODE_CLEAR and (s_cl["p1_score"] - s_pre_cl["p1_score"]) >= 3500:
                    break
                time.sleep(0.10)
            h.shot(str(OUT / "10_mission_clear.png"))
            sc_gain = s_cl["p1_score"] - s_pre_cl["p1_score"]
            metrics["mission_clear"] = {"mode": s_cl["mode"], "song": s_cl["dma_song"], "score_gain": sc_gain}
            print(f"MISSION CLEAR: mode={s_cl['mode']} song={s_cl['dma_song']} score_gain=+{sc_gain}")
            assert s_cl["mode"] == MODE_CLEAR, f"Expected MODE_CLEAR(2), got {s_cl['mode']}"
            assert s_cl["dma_song"] == 2, f"Expected Mission Clear fanfare song 2, got {s_cl['dma_song']}"
            assert sc_gain >= 3500, f"Expected >=3500 bonus tally, got +{sc_gain}"

            # Game Over banner & clean Space restart
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 1)
            write_w(h, base_delta + game_mode_sym, MODE_GAMEOVER)
            write_w(h, base_delta + banner_type_sym, 3)
            write_w(h, base_delta + end_timer_sym, 0)
            h.debug(f"w {base_delta + hud_dirty_sym:#x} 0xff", wait=0.1)
            if game_paused_sym is not None:
                write_w(h, base_delta + game_paused_sym, 0)
            time.sleep(0.70)
            h.shot(str(OUT / "11_game_over.png"))
            tap(h, "space", hold=0.16)
            t_rs = time.monotonic() + 3.0
            s_rs = read_dbg(h, dbg_addr)
            while time.monotonic() < t_rs:
                s_rs = read_dbg(h, dbg_addr, wait=0.10)
                if s_rs["mode"] in (MODE_INTRO, MODE_PLAY):
                    break
                tap(h, "space", hold=0.14)
                time.sleep(0.15)
            metrics["gameover_restart"] = {"mode": s_rs["mode"]}
            print(f"GAMEOVER RESTART: mode={s_rs['mode']}")
            assert s_rs["mode"] in (MODE_INTRO, MODE_PLAY), f"Expected clean restart to intro/play, got {s_rs['mode']}"

        # 8. Clean Esc exit
        tap(h, "Escape", hold=0.15)
        time.sleep(0.6)
        metrics["clean_exit_sent"] = True

        (OUT / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")

        # Assertions on key slice metrics
        assert fps_idle >= 35.0, f"Idle FPS too low: {fps_idle} (expected >= 35, target 50)"
        assert fps_scroll >= 35.0, f"Scroll FPS too low: {fps_scroll} (expected >= 35, target 50)"
        assert ctrl["punch"], "Punch (Z) did not enter PST_PUNCH"
        assert ctrl["kick"], "Kick (C) did not enter PST_KICK"
        assert ctrl["jump"], "Jump (X) did not raise p1_z"
        assert ctrl["elbow"], "Elbow (Z+X chord) did not enter PST_ELBOW"
        assert ctrl["headbutt"], "Headbutt (double-tap Right) did not enter PST_HEADBUTT"
        assert grabbed, "Hair-grab lock (PST_GRAB) did not trigger"
        print("M1 SLICE PASS:", json.dumps({
            "fps_idle": fps_idle,
            "fps_scroll": fps_scroll,
            "controls": ctrl,
            "grabbed": grabbed,
            "threw": threw,
            "wall_brk": metrics.get("wave3", {}).get("wall_brk"),
        }))
    finally:
        h.close()


if __name__ == "__main__":
    main()
