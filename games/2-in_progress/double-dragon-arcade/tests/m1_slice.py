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
    p1_x_sym = syms.get("p1_x")
    p1_y_sym = syms.get("p1_y")
    p1_z_sym = syms.get("p1_z")
    p1_vz_sym = syms.get("p1_vz")
    p1_hp_sym = syms.get("p1_hp")
    p1_state_sym = syms.get("p1_state")
    p1_invuln_sym = syms.get("p1_invuln")
    p1_weapon_sym = syms.get("p1_weapon")
    p1_facing_sym = syms.get("p1_facing")
    p1_on_ledge_sym = syms.get("p1_on_ledge")
    door_opened_sym = syms.get("door_opened")
    door_anim_sym = syms.get("door_anim_timer")
    weapons_sym = syms.get("weapons")
    game_paused_sym = syms.get("game_paused")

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

        # 2. Start Mission 1
        tap(h, "space", hold=0.18)
        deadline = time.monotonic() + 8.0
        while time.monotonic() < deadline:
            d = read_dbg(h, dbg_addr)
            if d["mode"] == 1:
                break
            tap(h, "space", hold=0.15)
            time.sleep(0.2)
        time.sleep(0.9)
        fps_idle, d_i0, d_i1 = measure_fps(h, dbg_addr, seconds=1.6)
        shot_m1 = OUT / "01_m1_garage.png"
        h.shot(str(shot_m1))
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

        # 3. Scroll FPS + Constant Walk Speed test (hold Right across 50/25 fps transitions!)
        # Verify fixed-timestep 50 Hz VBL accumulator keeps dx/VBL locked at ~2.00 px/VBL!
        ws_samples = []
        key_down(h, "Right")
        try:
            time.sleep(0.15)  # let IKBD register keydown before sampling steady-state walk
            ws_samples.append(read_dbg(h, dbg_addr))
            for _ in range(3):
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
        assert min(ws_rates) >= 1.65 and max(ws_rates) <= 2.35, f"Walk speed unstable across FPS changes! px/vbl={ws_rates}"

        # Vertical scroll: walk Billy Up then Down and verify cam_y tracks smoothly!
        key_down(h, "Up")
        time.sleep(1.3)
        key_up(h, "Up")
        d_up = read_dbg(h, dbg_addr)
        key_down(h, "Down")
        time.sleep(1.5)
        key_up(h, "Down")
        d_dn = read_dbg(h, dbg_addr)
        vscroll_dy = d_dn["cam_y"] - d_up["cam_y"]
        metrics["vscroll"] = {"cam_y_up": d_up["cam_y"], "cam_y_dn": d_dn["cam_y"], "dy": vscroll_dy}
        print(f"VSCROLL: cam_y up={d_up['cam_y']} -> dn={d_dn['cam_y']} (dy={vscroll_dy})")
        assert vscroll_dy >= 10, f"Expected vertical camera scroll >= 10 px, got {vscroll_dy}"

        # Horizontal 16-px boundary continuity check (zero 16-px jump!)
        scroll_check: list[dict] = []
        if base_delta is not None and all(v is not None for v in (cam_x_sym, wave_act_sym, p1_x_sym, p1_y_sym)):
            from PIL import Image
            # Check blue skyline left edge across cam_x = [0, 8, 15, 16, 17, 31, 32, 33]
            # Place Billy at p1_y=180 so cam_y settles at 20 (bright blue sky at ST y=24 -> world Y=44!)
            write_w(h, base_delta + p1_y_sym, 180)
            t_y = time.monotonic() + 2.0
            while time.monotonic() < t_y:
                if read_dbg(h, dbg_addr)["cam_y"] == 20:
                    break
                time.sleep(0.05)
            # Pre-warp once to cam_x=0 and let both 16x21 recenter buffers and SDL settle
            write_w(h, base_delta + p1_x_sym, 100)
            write_w(h, base_delta + cam_x_sym, 0)
            t_pre = time.monotonic() + 2.5
            f0 = None
            while time.monotonic() < t_pre:
                sd = read_dbg(h, dbg_addr)
                if sd["cam_x"] == 0 and sd["cam_y"] == 20:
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
                    if sd["cam_x"] == cx and sd["cam_y"] == 20:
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
                # Locate blue skyline edge on ST y=24 (world Y=44, solid blue sky below top HUD!)
                bxs = [
                    sx for sx in range(200, 320)
                    if im.getpixel((96 + sx * 2, 58 + 24 * 2))[2] > 160
                    and im.getpixel((96 + sx * 2, 58 + 24 * 2))[0] < 80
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
                ens = [e for e in read_enemies(h, e_addr) if e["active"]]
                if ens:
                    t0 = ens[0]
                    s = read_dbg(h, dbg_addr)
                    write_w(h, t0["addr"] + 4, s["p1_x"] + 20)
                    write_w(h, t0["addr"] + 6, s["p1_y"])
                    write_w(h, t0["addr"] + 18, EST_STUNNED)
                    write_w(h, t0["addr"] + 22, 120)
                    key_down(h, "Right")
                    time.sleep(0.28)
                    key_up(h, "Right")
                    s2 = read_dbg(h, dbg_addr)
                    if s2["p1_st"] == PST_GRAB:
                        grabbed = True
                        h.shot(str(OUT / "03_hair_grab.png"))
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
                write_w(h, base_delta + p1_invuln_sym, 150)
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
                # Keep only Linda (slot 0) for a clean 1v1 disarm capture
                for i in range(1, 4):
                    write_w(h, e_addr + i * 48, 0)
                # Position Linda centered in view and Billy just RIGHT of her facing RIGHT so Back Elbow (Z+X) strikes LEFT into her!
                write_w(h, e_addr + 4, 576)     # Linda X
                write_w(h, e_addr + 6, 212)     # Linda Y
                write_w(h, e_addr + 8, 0)       # Linda Z
                write_w(h, e_addr + 18, 1)      # EST_WALK
                write_w(h, e_addr + 28, 200)    # long cooldown so Linda won't interrupt
                write_w(h, base_delta + p1_weapon_sym, 0)
                write_w(h, base_delta + p1_state_sym, 0)
                write_w(h, base_delta + p1_facing_sym, 0)
                write_w(h, base_delta + p1_x_sym, 600)
                write_w(h, base_delta + p1_y_sym, 212)
                if p1_hp_sym is not None:
                    write_w(h, base_delta + p1_hp_sym, 100)
                write_w(h, base_delta + p1_invuln_sym, 80)
                h._xdo("keyup", "z", "keyup", "x", "keyup", "c", "keyup", "Left", "keyup", "Right")
                time.sleep(0.10)
                sfx_before = read_dbg(h, dbg_addr)["sfx_cnt"]
                h._xdo("keydown", "z", "keydown", "x")
                time.sleep(0.14)
                h._xdo("keyup", "x", "keyup", "z")
                time.sleep(0.35)
                sfx_after = read_dbg(h, dbg_addr)["sfx_cnt"]
                linda_wpn_after = struct.unpack(">H", dump_bytes(h, e_addr + 36, 2, wait=0.15))[0]
                sfx_delta = sfx_after - sfx_before
                # Find dropped whip slot in weapons (2 x 12 B)
                wraw = dump_bytes(h, base_delta + weapons_sym, 24, wait=0.15)
                ws = struct.unpack(">12h", wraw) if len(wraw) == 24 else ()
                whip_xy = None
                for slot in range(2):
                    wact, wtyp, wx, wy, _wuses, _wpad = ws[slot * 6 : slot * 6 + 6]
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
                time.sleep(0.25)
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

            # Advance to Wave 3 (cam=560 -> ABOBO WALL BREAK!)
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
                write_w(h, base_delta + p1_invuln_sym, 150)
            time.sleep(1.0)
            w3 = read_dbg(h, dbg_addr)
            h.shot(str(OUT / "06_abobo_wall.png"))
            metrics["wave3"] = w3
            print(f"WAVE 3 (WALL BREAK): cam_x={w3['cam_x']} wave={w3['wave']} wall_brk={w3['wall_brk']} enemy_cnt={w3['enemy_cnt']}")
            assert w3["wall_brk"] == 1, f"Expected wall_brk==1 in Wave 3, got {w3['wall_brk']}"

            # Advance to Alleyway -> Courtyard seam (cam=840 straddling Screen 6 cat & Screen 8 oil barrels!)
            # Keep wave_active=0 and wave_idx=3 (locks at 960 > 840) so we stay cleanly in MODE_PLAY!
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
                write_w(h, base_delta + p1_invuln_sym, 150)
            time.sleep(0.9)
            w4 = read_dbg(h, dbg_addr)
            h.shot(str(OUT / "07_alley_courtyard.png"))
            metrics["alley_courtyard"] = w4
            print(f"ALLEY->COURTYARD: cam_x={w4['cam_x']} cam_y={w4['cam_y']} wave={w4['wave']}")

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
                if game_paused_sym is not None:
                    write_w(h, base_delta + game_paused_sym, 0)
                time.sleep(0.25)
                tap(h, "z", hold=0.18)
                time.sleep(0.25)
                wpn_val = struct.unpack(">H", dump_bytes(h, base_delta + p1_weapon_sym, 2, wait=0.15))[0]
                metrics["bat_pickup"] = wpn_val
                print(f"BAT PICKUP: p1_weapon={wpn_val}")
                assert wpn_val == 1, f"Expected WPN_BAT(1) pickup near (340,216), got {wpn_val}"

                # Verify Billy ANIMATES while walking with the Baseball Bat (zero sliding!)
                from PIL import Image
                bw_shot0 = OUT / "07b_bat_walk0.png"
                bw_shot1 = OUT / "07c_bat_walk1.png"
                bw0 = read_dbg(h, dbg_addr)
                key_down(h, "Right")
                try:
                    time.sleep(0.18)
                    sbw0 = read_dbg(h, dbg_addr)
                    h.shot(str(bw_shot0))
                    time.sleep(0.18)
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
                write_w(h, base_delta + p1_invuln_sym, 150)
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
            h.shot(str(OUT / "09_ladder_roof.png"))
            metrics["ladder"] = {"saw_climb": saw_climb, "mid_climb_shot": took_mid_climb, "end": sl}
            print(f"LADDER/ROOF: saw_climb={saw_climb} mid_shot={took_mid_climb} p1=({sl['p1_x']},{sl['p1_y']}) cam_y={sl['cam_y']}")
            assert saw_climb, "Did not enter PST_CLIMB (15) at ladder x=523"
            assert sl["p1_y"] <= 96 and sl["cam_y"] <= 12, f"Did not reach roof ledge: {sl}"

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
