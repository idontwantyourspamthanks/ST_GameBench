#!/usr/bin/env python3
"""Verify STE 320x160 HW scroll, Blitter sprites, HUD splits, and 25 fps pacing."""
from __future__ import annotations

import json
import os
import struct
import sys
import time
from pathlib import Path

ROOT = Path(os.environ["GB_ROOT"])
OUT = Path(os.environ["GB_OUT"])
DEPS = json.loads(os.environ["GB_DEPS"])
GAME = Path(DEPS["build"]) / "game"

sys.path.insert(0, str(ROOT / "tools"))
from gameplay import HatariControls, Route  # noqa: E402
from stharness import Hatari, TOS  # noqa: E402


class DoubleDragonControls(HatariControls):
    def __init__(self, h: Hatari) -> None:
        super().__init__(
            h,
            {
                "space": "space",
                "start1": "1",
                "left": "Left",
                "right": "Right",
                "fire": "Control_R",
            },
        )

    def observe(self) -> dict:
        p1 = self.read(0x2955C, 0x26, wait=0.25)
        cam = self.read(0x21E22, 8, wait=0.2)
        sysv = self.read(0x22000, 4, wait=0.2)
        act, _, x, y, z = struct.unpack(">HHHHH", p1[:10])
        hp = struct.unpack(">H", p1[0x12:0x14])[0]
        fn = struct.unpack(">I", p1[0x22:0x26])[0]
        tx, fx, ty, fy = struct.unpack(">HHHH", cam)
        memtop = struct.unpack(">I", sysv)[0]
        return {
            "memtop": memtop,
            "act": act,
            "x": x,
            "y": y,
            "z": z,
            "hp": hp,
            "fn": fn,
            "scroll_x": tx * 16 + fx,
            "scroll_y": ty * 16 + fy,
        }


def region_nonblack_ratio(img, box: tuple[int, int, int, int]) -> float:
    crop = img.crop(box).convert("RGB")
    px = list(crop.get_flattened_data())
    nonblack = sum(1 for r, g, b in px if (r | g | b) > 8)
    return nonblack / max(1, len(px))


def locate_st_origin(img) -> tuple[int, int]:
    """Return (x0, y0) of the 640x400 active ST display inside Hatari's screenshot."""
    rgb = img.convert("RGB")
    x0 = 96
    for y in range(20, min(img.height - 30, 500)):
        if any(max(rgb.getpixel((x, y))) > 20 for x in range(x0, x0 + 640, 4)):
            return (x0, y)
    return (x0, 58)


def check_frame_integrity(name: str, img) -> dict:
    """Measure line-24 split, sidewalk plane alignment, and bottom HUD alignment."""
    rgb = img.convert("RGB")
    x0, y0 = locate_st_origin(img)
    x1 = x0 + 640

    # Line 23 (black separator) vs line 24 (first active playfield row)
    st23 = region_nonblack_ratio(rgb, (x0, y0 + 23 * 2, x1, y0 + 24 * 2))
    st24 = region_nonblack_ratio(rgb, (x0, y0 + 24 * 2, x1, y0 + 25 * 2))

    # Sidewalk dominant non-dark color (st_y=166..178) must be neutral grey (|R-B| <= 32)
    sw_crop = rgb.crop((x0, y0 + 166 * 2, x1, y0 + 178 * 2))
    colors: dict[tuple[int, int, int], int] = {}
    for c in sw_crop.get_flattened_data():
        if max(c) >= 64:
            colors[c] = colors.get(c, 0) + 1
    dom_rgb = max(colors.items(), key=lambda kv: kv[1])[0] if colors else (0, 0, 0)
    dom_rb_diff = abs(dom_rgb[0] - dom_rgb[2])

    # Bottom HUD (st_y=185..198): left 24 ST px must remain black; active band populated
    hud_left_blank = region_nonblack_ratio(rgb, (x0, y0 + 185 * 2, x0 + 24 * 2, y0 + 198 * 2))
    hud_active = region_nonblack_ratio(rgb, (x0 + 32 * 2, y0 + 185 * 2, x0 + 288 * 2, y0 + 198 * 2))

    return {
        "frame": name,
        "x0": x0,
        "y0": y0,
        "st23_nonblack": round(st23, 4),
        "st24_nonblack": round(st24, 4),
        "sidewalk_dom_rgb": list(dom_rgb),
        "sidewalk_rb_diff": dom_rb_diff,
        "bot_hud_left_nonblack": round(hud_left_blank, 4),
        "bot_hud_active_nonblack": round(hud_active, 4),
    }


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    h = Hatari(
        game_dir=GAME,
        snapshot=None,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        sound=50066,
        flip_reg="($ff8203).b",
        extra=["--joy1", "keys"],
    )
    try:
        ctrl = DoubleDragonControls(h)
        route = Route(ctrl, OUT)

        # Wait for DDM init
        route.until("ddm_started", lambda s: s["memtop"] == 0x80000, timeout=35, nudge="space", interval=0.8)
        time.sleep(10)
        route.tap("space", 0.2)
        time.sleep(16)
        ctrl.screenshot().save(OUT / "title.png")

        # Enter Mission 1
        end = time.monotonic() + 45
        while True:
            st = ctrl.observe()
            if st["act"] == 1 and st["fn"] == 0x15574:
                print("mission1", st)
                break
            if time.monotonic() >= end:
                ctrl.screenshot().save(OUT / "timeout.png")
                raise TimeoutError(f"mission1 timeout: {st}")
            route.tap("start1", 0.2)
            time.sleep(1.0)

        # Verify dd_ste is enabled & active
        ste_state = ctrl.read(0x0B4000 + 0x100, 4)
        print("dd_ste code word:", ste_state.hex())

        # Capture Mission 1 start
        img_start = ctrl.screenshot()
        img_start.save(OUT / "m1_start.png")

        # Idle FPS
        fps_idle = h.fps(120)
        route.record("fps_idle", **fps_idle)
        print("fps_idle:", fps_idle)

        # Scroll right past garage so camera actively scrolls + fine_x changes
        with route.hold("right"):
            time.sleep(2.2)
            img_s1 = ctrl.screenshot()
            img_s1.save(OUT / "m1_scroll1.png")
            st_s1 = ctrl.observe()
            fps_scroll = h.fps(120)
            route.record("fps_scroll", **fps_scroll)
            print("fps_scroll:", fps_scroll)
            img_s2 = ctrl.screenshot()
            img_s2.save(OUT / "m1_scroll2.png")
            st_s2 = ctrl.observe()
            prof = h.profile(150)

        # Check after scroll state
        st_after = ctrl.observe()
        print("after scroll:", st_after)

        # Combat / punch frame
        route.tap("fire", 0.25)
        time.sleep(0.25)
        st_combat = ctrl.observe()
        img_combat = ctrl.screenshot()
        img_combat.save(OUT / "m1_combat.png")

        # Stationary top-band (st_y=24..27) zero-flicker regression check:
        # Capture 4 frames spaced ~30 ms apart so both BUF0 and BUF1 are sampled
        # after horizontal + vertical scrolling crossed tile boundaries.
        time.sleep(0.4)
        st_flk_frames = []
        for fi in range(4):
            st_flk_frames.append(ctrl.screenshot())
            time.sleep(0.03)
        fx0, fy0 = locate_st_origin(st_flk_frames[0])
        top_band_max_diff = 0
        for fi in range(1, len(st_flk_frames)):
            for st_y in range(24, 28):
                py = fy0 + st_y * 2
                diffs = 0
                for st_x in range(320):
                    p0 = st_flk_frames[0].getpixel((fx0 + st_x * 2, py))
                    p1 = st_flk_frames[fi].getpixel((fx0 + st_x * 2, py))
                    if max(abs(p0[0] - p1[0]), abs(p0[1] - p1[1]), abs(p0[2] - p1[2])) > 35:
                        diffs += 1
                if diffs > top_band_max_diff:
                    top_band_max_diff = diffs

        # Measure 320x160 widescreen margins & HUD regions on m1_scroll1
        x0, top_hud_y = locate_st_origin(img_s1)
        x1 = x0 + 640
        left_ratio = region_nonblack_ratio(img_s1, (x0 + 16, top_hud_y + 80, x0 + 56, top_hud_y + 300))
        right_ratio = region_nonblack_ratio(img_s1, (x1 - 56, top_hud_y + 80, x1 - 16, top_hud_y + 300))
        top_hud_ratio = region_nonblack_ratio(img_s1, (x0 + 80, top_hud_y, x1 - 80, top_hud_y + 44))
        bot_hud_ratio = region_nonblack_ratio(img_s1, (x0 + 80, top_hud_y + 368, x1 - 80, top_hud_y + 398))

        frame_checks = [
            check_frame_integrity("m1_start", img_start),
            check_frame_integrity("m1_scroll1", img_s1),
            check_frame_integrity("m1_scroll2", img_s2),
            check_frame_integrity("m1_combat", img_combat),
        ]

        scroll_view_x = max(0, st_after["scroll_x"] - 32)
        combat_view_x = max(0, st_combat["scroll_x"] - 32)
        metrics = {
            "fps_idle": fps_idle,
            "fps_scroll": fps_scroll,
            "scroll1_x": st_s1["scroll_x"],
            "scroll1_fine_x": max(0, st_s1["scroll_x"] - 32) & 15,
            "scroll2_x": st_s2["scroll_x"],
            "scroll2_fine_x": max(0, st_s2["scroll_x"] - 32) & 15,
            "scroll_x_after": st_after["scroll_x"],
            "scroll_fine_x": scroll_view_x & 15,
            "combat_scroll_x": st_combat["scroll_x"],
            "combat_fine_x": combat_view_x & 15,
            "p1_x_after": st_after["x"],
            "detected_top_y": top_hud_y,
            "left_margin_nonblack": round(left_ratio, 4),
            "right_margin_nonblack": round(right_ratio, 4),
            "top_hud_nonblack": round(top_hud_ratio, 4),
            "bot_hud_nonblack": round(bot_hud_ratio, 4),
            "top_band_max_diff_px": top_band_max_diff,
            "frame_checks": frame_checks,
        }
        (OUT / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")
        prof_lines = [str(r) for r in prof[:25]] if isinstance(prof, list) else [str(prof)]
        (OUT / "profile.txt").write_text("\n".join(prof_lines) + "\n")
        print("metrics:", json.dumps(metrics))

        route.require("idle fps >= 23.5", fps_idle["fps"] >= 23.5, fps=fps_idle)
        route.require("scroll fps >= 23.5", fps_scroll["fps"] >= 23.5, fps=fps_scroll)
        route.require("left margin populated (320px wide)", left_ratio > 0.25, left_ratio=left_ratio)
        route.require("right margin populated (320px wide)", right_ratio > 0.25, right_ratio=right_ratio)
        route.require("top HUD non-empty", top_hud_ratio > 0.02, top_hud_ratio=top_hud_ratio)
        route.require("bottom HUD non-empty", bot_hud_ratio > 0.02, bot_hud_ratio=bot_hud_ratio)
        route.require("top band st_y=24..27 stationary zero flicker (<=20 px)", top_band_max_diff <= 20, max_diff_px=top_band_max_diff)

        for fc in frame_checks:
            fn = fc["frame"]
            route.require(f"{fn} line 23 blank", fc["st23_nonblack"] < 0.01, **fc)
            route.require(f"{fn} line 24 populated", fc["st24_nonblack"] > 0.50, **fc)
            route.require(f"{fn} sidewalk grey (no plane shift)", fc["sidewalk_rb_diff"] <= 32, **fc)
            route.require(f"{fn} bottom HUD left blank", fc["bot_hud_left_nonblack"] < 0.02, **fc)
            route.require(f"{fn} bottom HUD active populated", fc["bot_hud_active_nonblack"] > 0.05, **fc)
    finally:
        h.close()


if __name__ == "__main__":
    main()
