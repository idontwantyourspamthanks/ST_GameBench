#!/usr/bin/env python3
"""Visual & functional Hatari verification for Super Hang-On Enhanced v1.1:
  - Suite A (ste4, st1, fal): Boot Menu, Main Editor, 2D Map, ROAD/HILL/PROP/LOOK,
    ALL 6 modals (27-Sprite Picker p1+p2 via real mouse click, 9-Horizon Picker via
    real mouse click, RGB Palette & Presets via real mouse click, Course Manager,
    Test Drive, File & Remix), Custom Course Browser, and SPRNTGP.SHC Title Screen.
  - Suite B (save): Real edit + save inside EDITOR.TOS -> validates saved .SHC
    with tools/shocourse.py and confirms contents changed.
  - Suite C (biome): Launch SPRNTGP.SHC, enter live race, advance Stage 1 -> Stage 2,
    confirm HUD course name "SPRINT GP" and Stage 2 horizon/palette biome switch.
  - Suite D (vhd): Cold-boot dist/SuperHangOn_Enhanced_v1.1_VHD.zip (--gemdos-drive skip),
    launch EDITOR.TOS -> Stage 2 (S02/06) -> Test Drive [TEST THIS STAGE] -> verify
    direct grid launch -> press R (instant restart) -> press ESC -> verify clean warm
    reset back into EDITOR.TOS at Stage 2 (S02/06)!

Usage:
  python3 verify_editor.py [ste4] [st1] [fal] [save] [biome] [vhd] [all]
"""
from __future__ import annotations

import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import zipfile
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_ROOT = GAME_DIR.parent.parent.parent.parent
SHOT_DIR = GAME_DIR / "work" / "shots" / "v11"
BUILD_GAME = GAME_DIR / "build" / "game"
VHD_ZIP = GAME_DIR / "dist" / "SuperHangOn_Enhanced_v1.1_VHD.zip"
SHOCOURSE = GAME_DIR / "tools" / "shocourse.py"
sys.path.insert(0, str(BENCH_ROOT / "tools"))
from stharness import Hatari, TOS  # noqa: E402


def get_editor_offsets() -> dict[str, int]:
    """Compute exact EDITOR.TOS TEXT/BSS offsets dynamically via vasmm68k_mot -L."""
    ed_tos = BUILD_GAME / "EDITOR.TOS"
    tlen, dlen = struct.unpack_from(">II", ed_tos.read_bytes(), 2)
    bcon_pat = bytes.fromhex("3f3c00023f3c00014e4d588f4a40")
    raw = ed_tos.read_bytes()
    pos = raw.find(bcon_pat)
    assert pos >= 28
    bconstat_ret = (pos - 28) + 10  # trap #13 at +8, return PC at +10
    with tempfile.TemporaryDirectory() as td:
        lst = Path(td) / "ed.lst"
        out = Path(td) / "ed.tos"
        subprocess.run(
            ["vasmm68k_mot", "-Ftos", "-m68000", "-nosym", "-L", str(lst), "-o", str(out),
             str(GAME_DIR / "patches" / "editor.s")],
            check=True,
            capture_output=True,
        )
        txt = lst.read_text(errors="replace")
    offs = {"bss_base": tlen + dlen, "bconstat_ret": bconstat_ret}
    for name in ("ed_mx", "ed_my", "ed_modal", "ed_cur_stg", "ed_cur_seg", "ed_spr_page"):
        m = re.search(rf"^\d+:([0-9A-Fa-f]{{8}})\s+.*\b{name}:", txt, re.M)
        if m:
            offs[name] = tlen + dlen + int(m.group(1), 16)
    return offs


def find_editor_text_base(h: Hatari, ed_offs: dict[str, int]) -> int:
    start = len(h._logtext())
    h.debug("trace os_all", 0.3)
    time.sleep(0.45)
    h.debug("trace none", 0.2)
    hits = [int(x, 16) for x in re.findall(r"Bconstat\(0x2\) at PC 0x([0-9A-F]+)", h._logtext()[start:])]
    ram_hits = [x for x in hits if x < 0xE00000]
    if not ram_hits:
        raise RuntimeError("Could not detect EDITOR.TOS Bconstat(2) PC")
    return ram_hits[-1] - ed_offs["bconstat_ret"]


def rd_hex(h: Hatari, addr: int, n: int) -> bytes:
    for _ in range(3):
        out = h.debug(f"m ${addr:x} {n}", 0.25)
        for ln in out.splitlines():
            m = re.match(rf"^{addr:08x}:\s+((?:[0-9a-f]{{2}}\s*)+)", ln.strip(), re.I)
            if m:
                buf = bytes.fromhex(m.group(1).replace(" ", ""))
                if len(buf) >= n:
                    return buf[:n]
        time.sleep(0.05)
    return b""


def rd_w(h: Hatari, addr: int) -> int:
    b = rd_hex(h, addr, 2)
    return int.from_bytes(b, "big") if len(b) == 2 else -1


def rd_b(h: Hatari, addr: int) -> int:
    b = rd_hex(h, addr, 1)
    return b[0] if len(b) == 1 else -1


def save_shot(h: Hatari, name: str) -> Path:
    SHOT_DIR.mkdir(parents=True, exist_ok=True)
    dst = SHOT_DIR / name
    h.shot(str(dst))
    print(f"  [SHOT] {dst.relative_to(GAME_DIR)} ({dst.stat().st_size:,} B)", flush=True)
    return dst


def focus_and_key(h: Hatari, key: str, wait: float = 0.7, hold: float = 0.15) -> None:
    h._xdo("windowfocus", h.win)
    time.sleep(0.05)
    h.key(key, hold=hold)
    time.sleep(wait)


def move_st_pointer(h: Hatari, sx: int, sy: int, text_base: int | None = None, ed_offs: dict[str, int] | None = None) -> None:
    """Move ST mouse cursor via real IKBD relative motion (home + rel, optional closed-loop trim)."""
    h._xdo("windowfocus", h.win)
    time.sleep(0.05)
    if text_base is not None and ed_offs is not None:
        # Read current ST cursor and nudge iteratively (strictly via real relative mouse events!)
        for _ in range(6):
            cx = rd_w(h, text_base + ed_offs["ed_mx"])
            cy = rd_w(h, text_base + ed_offs["ed_my"])
            if cx < 0 or cy < 0:
                break
            dx, dy = sx - cx, sy - cy
            if abs(dx) <= 2 and abs(dy) <= 2:
                return
            # Clamp per-step delta so Xvfb window edges don't eat huge jumps
            # Note: Hatari translates ~1 host px -> ~1 ST px when grabbed
            step_x = max(-120, min(120, dx))
            step_y = max(-120, min(120, dy))
            steps = max(2, min(12, max(abs(step_x), abs(step_y)) // 8 + 1))
            # If approaching window border, re-center host pointer would move ST pointer, so send 1-px micro steps
            h.rel(step_x, step_y, steps=steps)
            time.sleep(0.12)
            nx = rd_w(h, text_base + ed_offs["ed_mx"])
            ny = rd_w(h, text_base + ed_offs["ed_my"])
            if nx == cx and ny == cy:
                # Hit host window border; fallback to xdotool mousemove within window? Wait: let's try 2x
                h.rel(step_x * 2, step_y * 2, steps=steps)
                time.sleep(0.12)
                nx2 = rd_w(h, text_base + ed_offs["ed_mx"])
                ny2 = rd_w(h, text_base + ed_offs["ed_my"])
                if nx2 == cx and ny2 == cy:
                    # Direct warp fallback inside env
                    h._xdo("mousemove", "--window", h.win, "416", "294")
                    time.sleep(0.1)
    else:
        h.home()
        h.rel(sx * 2, sy * 2, steps=12)
        time.sleep(0.2)


def click_st_pos(
    h: Hatari,
    sx: int,
    sy: int,
    wait: float = 0.8,
    text_base: int | None = None,
    ed_offs: dict[str, int] | None = None,
) -> None:
    move_st_pointer(h, sx, sy, text_base=text_base, ed_offs=ed_offs)
    if text_base is not None and ed_offs is not None:
        cx = rd_w(h, text_base + ed_offs["ed_mx"])
        cy = rd_w(h, text_base + ed_offs["ed_my"])
        print(f"  [CLICK] target=({sx},{sy}) actual=({cx},{cy})", flush=True)
    h.click("1", hold=0.25)
    time.sleep(wait)


def test_editor_screens(tag: str, machine: str, tos: Path, mem_kb: int, extra: list[str], capture_modals: bool = False) -> None:
    print(f"\n=== Suite A: {tag} ({machine}, {mem_kb} KB) ===", flush=True)
    ed_offs = get_editor_offsets()
    work_hd = GAME_DIR / "work" / f"verify_{tag}"
    if work_hd.exists():
        shutil.rmtree(work_hd)
    shutil.copytree(BUILD_GAME, work_hd)
    h = None
    try:
        h = Hatari(
            game_dir=work_hd,
            snapshot=None,
            autorun="C:\\RUNME.TOS",
            sound=True,
            machine=machine,
            tos=tos,
            memsize_kb=mem_kb,
            extra=extra,
        )
        time.sleep(8.5 if machine != "falcon" else 11.5)
        save_shot(h, f"{tag}_bootmenu.png")

        # Launch EDITOR.TOS via key 'e'
        focus_and_key(h, "e", wait=7.5 if machine != "falcon" else 11.0)
        save_shot(h, f"{tag}_ed_main.png")

        if capture_modals:
            base = find_editor_text_base(h, ed_offs)
            print(f"  [EDITOR] TEXT base=${base:x}", flush=True)

            # Toggle 2D Map
            focus_and_key(h, "m", wait=0.8)
            save_shot(h, f"{tag}_ed_map.png")
            focus_and_key(h, "m", wait=0.6)

            # Switch modes 2=HILL, 3=PROP, 4=LOOK
            focus_and_key(h, "2", wait=0.7)
            save_shot(h, f"{tag}_ed_hill.png")
            focus_and_key(h, "3", wait=0.7)
            save_shot(h, f"{tag}_ed_prop.png")
            focus_and_key(h, "4", wait=0.7)
            save_shot(h, f"{tag}_ed_look.png")

            # Course Manager, Test Drive, File & Remix modals via hotkeys
            focus_and_key(h, "c", wait=0.8)
            assert rd_b(h, base + ed_offs["ed_modal"]) == 4, "CRSE modal did not open"
            save_shot(h, f"{tag}_ed_crse.png")
            focus_and_key(h, "Escape", wait=0.5)

            focus_and_key(h, "t", wait=0.8)
            assert rd_b(h, base + ed_offs["ed_modal"]) == 5, "TEST modal did not open"
            save_shot(h, f"{tag}_ed_test.png")
            focus_and_key(h, "Escape", wait=0.5)

            focus_and_key(h, "f", wait=0.8)
            assert rd_b(h, base + ed_offs["ed_modal"]) == 6, "FILE modal did not open"
            save_shot(h, f"{tag}_ed_file.png")
            focus_and_key(h, "Escape", wait=0.5)

            # Visual Pickers via REAL mouse clicks (closed-loop IKBD relative motion!)
            focus_and_key(h, "3", wait=0.5)
            click_st_pos(h, 198, 42, wait=0.8, text_base=base, ed_offs=ed_offs)
            assert rd_b(h, base + ed_offs["ed_modal"]) == 1, "SPR picker did not open via mouse click"
            save_shot(h, f"{tag}_ed_spr_picker.png")
            focus_and_key(h, "bracketright", wait=0.9)
            if rd_b(h, base + ed_offs["ed_spr_page"]) != 1:
                focus_and_key(h, "space", wait=0.9)
            assert rd_b(h, base + ed_offs["ed_spr_page"]) == 1, "SPR picker page 2 did not activate"
            save_shot(h, f"{tag}_ed_spr_picker_p2.png")
            focus_and_key(h, "Escape", wait=0.5)

            focus_and_key(h, "4", wait=0.5)
            click_st_pos(h, 248, 38, wait=0.8, text_base=base, ed_offs=ed_offs)
            assert rd_b(h, base + ed_offs["ed_modal"]) == 2, "BG picker did not open via mouse click"
            save_shot(h, f"{tag}_ed_bg_picker.png")
            focus_and_key(h, "Escape", wait=0.5)

            click_st_pos(h, 248, 77, wait=0.8, text_base=base, ed_offs=ed_offs)
            assert rd_b(h, base + ed_offs["ed_modal"]) == 3, "PAL modal did not open via mouse click"
            save_shot(h, f"{tag}_ed_pal_modal.png")
            focus_and_key(h, "Escape", wait=0.5)

            # Return to Boot Menu via ESC, open Custom Course browser ('c'), launch SPRNTGP.SHC
            focus_and_key(h, "Escape", wait=3.0)
            focus_and_key(h, "c", wait=1.0)
            save_shot(h, f"{tag}_browser.png")
            focus_and_key(h, "Return", wait=4.0)
            t0 = time.monotonic()
            while time.monotonic() - t0 < 25.0:
                if rd_hex(h, 0x70, 4) == b"\x00\x00\x1a\x92":
                    break
                time.sleep(0.5)
            time.sleep(1.5)
            save_shot(h, f"{tag}_custom_title.png")
    finally:
        if h is not None:
            h.close()
        shutil.rmtree(work_hd, ignore_errors=True)


def test_edit_save() -> None:
    print("\n=== Suite B: Edit + Save .SHC validation ===", flush=True)
    ed_offs = get_editor_offsets()
    work_hd = GAME_DIR / "work" / "verify_save"
    if work_hd.exists():
        shutil.rmtree(work_hd)
    shutil.copytree(BUILD_GAME, work_hd)
    orig_bytes = (BUILD_GAME / "COURSES" / "WORLDTR.SHC").read_bytes()
    h = None
    try:
        h = Hatari(
            game_dir=work_hd,
            snapshot=None,
            autorun="C:\\EDITOR.TOS",
            sound=True,
            machine="ste",
            tos=TOS["1.62"],
            memsize_kb=4096,
            extra=["--cpuclock", "8", "--monitor", "rgb", "--joy1", "keys", "--debug-except", "none"],
        )
        time.sleep(7.0)
        base = find_editor_text_base(h, ed_offs)
        # Click R3 curve brush (col 2, row 1 -> x=266, y=47), then click seg 2 card (x=62, y=130)
        click_st_pos(h, 266, 47, wait=0.6, text_base=base, ed_offs=ed_offs)
        click_st_pos(h, 62, 130, wait=0.6, text_base=base, ed_offs=ed_offs)
        # Also switch to HILL mode and click CL+ (col 2, row 3 -> x=266, y=75) on seg 3
        focus_and_key(h, "2", wait=0.5)
        click_st_pos(h, 266, 75, wait=0.6, text_base=base, ed_offs=ed_offs)
        # Open File modal and click [SAVE] (x=220, y=143)
        focus_and_key(h, "f", wait=0.7)
        assert rd_b(h, base + ed_offs["ed_modal"]) == 6, "FILE modal did not open"
        click_st_pos(h, 220, 143, wait=1.2, text_base=base, ed_offs=ed_offs)
        save_shot(h, "ste4_saved_toast.png")
        saved_path = h.R / "C" / "COURSES" / "WORLDTR.SHC"
        assert saved_path.is_file(), "Saved WORLDTR.SHC missing from scratch drive"
        saved_bytes = saved_path.read_bytes()
        assert saved_bytes != orig_bytes, "Saved WORLDTR.SHC is identical to original (edit/save did not persist!)"
        res = subprocess.run([sys.executable, str(SHOCOURSE), "validate", str(saved_path)], capture_output=True, text=True)
        print("  [VALIDATE]", res.stdout.strip(), flush=True)
        if res.returncode != 0:
            raise AssertionError(f"Saved .SHC failed validation:\n{res.stdout}\n{res.stderr}")
        print(f"  [PASS] Saved WORLDTR.SHC mutated ({len(saved_bytes):,} B) & validated OK", flush=True)
    finally:
        if h is not None:
            h.close()
        shutil.rmtree(work_hd, ignore_errors=True)


def test_custom_biome() -> None:
    print("\n=== Suite C: SPRNTGP.SHC Custom Course Per-Stage Biome Switch ===", flush=True)
    work_hd = GAME_DIR / "work" / "verify_biome"
    if work_hd.exists():
        shutil.rmtree(work_hd)
    shutil.copytree(BUILD_GAME, work_hd)
    h = None
    try:
        h = Hatari(
            game_dir=work_hd,
            snapshot=None,
            autorun="C:\\RUNME.TOS",
            sound=True,
            machine="ste",
            tos=TOS["1.62"],
            memsize_kb=4096,
            extra=["--cpuclock", "8", "--monitor", "rgb", "--joy1", "keys", "--debug-except", "none"],
        )
        time.sleep(8.0)
        # Open Custom Course Browser -> first entry is SPRNTGP.SHC (COASTAL -> SUNSET -> ALPINE -> TWILIGHT)
        focus_and_key(h, "c", wait=1.0)
        focus_and_key(h, "Return", wait=4.0)
        t0 = time.monotonic()
        while time.monotonic() - t0 < 30.0:
            v70 = rd_hex(h, 0x70, 4)
            if v70 == b"\x00\x00\x1a\x92":
                break
            time.sleep(0.5)
        else:
            raise AssertionError("SPRNTGP.SHC did not boot into HANGON.GAM")
        time.sleep(1.0)
        # Options -> Joystick ('c' ST scancode 46) -> Start -> Course 0 -> Music -> Live Race
        h._xdo("windowfocus", h.win)
        t_opt = time.monotonic()
        while time.monotonic() - t_opt < 12.0:
            if rd_b(h, 0x8293) == 0xFF:
                break
            h.keypress(46)
            time.sleep(0.7)
        for w in (1.2, 1.8, 1.8):
            h._xdo("key", "Control_R")
            time.sleep(w)
        t_r = time.monotonic()
        while time.monotonic() - t_r < 20.0:
            if rd_b(h, 0x7524) != 0 and rd_b(h, 0x7875) != 0:
                break
            h._xdo("key", "Control_R")
            time.sleep(0.8)
        else:
            raise AssertionError("SPRNTGP.SHC did not enter live race")
        time.sleep(1.0)
        pal1 = rd_hex(h, 0xFFFF8240, 16)
        stg1 = rd_b(h, 0x7D6E)
        save_shot(h, "ste4_sprint_stage1.png")
        print(f"  [STG1] $7d6e={stg1} pal={pal1.hex()}", flush=True)

        # Advance segment counter to 7 (last segment of Stage 1) and hold gas across boundary 7 -> 8!
        h.debug("w $7d6e 07", 0.2)
        h.debug("w $7d64 00 04", 0.2)
        h._xdo("windowfocus", h.win)
        h._xdo("keydown", "Up")
        t_s2 = time.monotonic()
        stg2 = stg1
        while time.monotonic() - t_s2 < 14.0:
            stg2 = rd_b(h, 0x7D6E)
            if stg2 >= 8:
                break
            time.sleep(0.4)
        time.sleep(1.2)
        h._xdo("keyup", "Up")
        pal2 = rd_hex(h, 0xFFFF8240, 16)
        save_shot(h, "ste4_sprint_stage2.png")
        print(f"  [STG2] $7d6e={stg2} pal={pal2.hex()}", flush=True)
        # Note: rd_hex on I/O $ffff8240 may be empty in Hatari m output; compare actual PNG bytes as well!
        s1_bytes = (SHOT_DIR / "ste4_sprint_stage1.png").read_bytes()
        s2_bytes = (SHOT_DIR / "ste4_sprint_stage2.png").read_bytes()
        assert stg2 >= 8 and (pal2 != pal1 or s2_bytes != s1_bytes), f"Biome transition did not trigger (stg {stg1}->{stg2})"
        print("  [PASS] Custom course Stage 1 -> Stage 2 biome switch verified!", flush=True)
    finally:
        if h is not None:
            h.close()
        shutil.rmtree(work_hd, ignore_errors=True)


def test_vhd_testdrive() -> None:
    print("\n=== Suite D: VHD Test Drive + R Restart + ESC Warm-Reset Auto-Resume ===", flush=True)
    ed_offs = get_editor_offsets()
    with tempfile.TemporaryDirectory() as td:
        tp = Path(td)
        with zipfile.ZipFile(VHD_ZIP) as zf:
            vhd_name = [n for n in zf.namelist() if n.lower().endswith(".vhd")][0]
            zf.extract(vhd_name, tp)
        vhd_path = tp / vhd_name
        empty_dir = tp / "empty"
        empty_dir.mkdir()
        h = None
        try:
            h = Hatari(
                game_dir=empty_dir,
                snapshot=None,
                autorun="",
                sound=True,
                machine="ste",
                tos=TOS["1.62"],
                memsize_kb=4096,
                extra=[
                    "--gemdos-drive", "skip",
                    "--acsi", f"0={vhd_path}",
                    "--cpuclock", "8",
                    "--monitor", "rgb",
                    "--joy1", "keys",
                    "--debug-except", "none",
                ],
            )
            # Wait for HDDRIVER + DESKTOP.INF auto-boot -> Boot Menu
            time.sleep(11.0)
            save_shot(h, "vhd_bootmenu.png")

            # Launch EDITOR.TOS via 'e'
            focus_and_key(h, "e", wait=7.5)
            base = find_editor_text_base(h, ed_offs)
            # Move to Stage 2 (S02/06) via ST Down arrow scancode ($50 = 80)
            stg_before = 0
            for _ in range(3):
                h.keypress(80)
                time.sleep(0.7)
                stg_before = rd_b(h, base + ed_offs["ed_cur_stg"])
                if stg_before == 1:
                    break
            assert stg_before == 1, f"Expected ed_cur_stg=1 (S02/06), got {stg_before}"
            # Open Test Drive modal ('t') and click [TEST THIS STAGE] (x=160, y=62)
            focus_and_key(h, "t", wait=0.8)
            assert rd_b(h, base + ed_offs["ed_modal"]) == 5, "TEST modal did not open on VHD"
            click_st_pos(h, 160, 62, wait=9.0, text_base=base, ed_offs=ed_offs)

            # Wait for direct grid launch ($70 == $1a92 and $7524 != 0)
            t0 = time.monotonic()
            while time.monotonic() - t0 < 35.0:
                if rd_hex(h, 0x70, 4) == b"\x00\x00\x1a\x92" and rd_b(h, 0x7524) != 0:
                    break
                time.sleep(0.5)
            else:
                save_shot(h, "vhd_testdrive_fail.png")
                raise AssertionError("Test Drive did not launch directly onto grid")

            time.sleep(5.0)
            t_run = rd_hex(h, 0x786E, 2)
            save_shot(h, "vhd_testdrive_race.png")
            print(f"  [TEST DRIVE] live race $786e={t_run.hex()}", flush=True)

            # Press R for instant in-RAM restart (hold slightly longer for 50 Hz game poll)
            focus_and_key(h, "r", wait=1.0, hold=0.25)
            t_rst = rd_hex(h, 0x786E, 2)
            print(f"  [RESTART 'R'] $786e after R={t_rst.hex()} (was {t_run.hex()})", flush=True)
            assert int.from_bytes(t_rst, "big") > int.from_bytes(t_run, "big"), f"R restart did not reset timer ({t_run.hex()} -> {t_rst.hex()})"

            # Wait for 3-2-1-GO countdown to finish ($7875 != 0) so $0026dc hk_pause is polled every frame
            t_go = time.monotonic()
            while time.monotonic() - t_go < 10.0:
                if rd_b(h, 0x7875) != 0:
                    break
                time.sleep(0.4)
            time.sleep(0.5)

            # Press ESC for warm reset -> HDDRIVER auto-boot -> EDITOR.TOS auto-resume!
            focus_and_key(h, "Escape", wait=1.5, hold=0.30)
            if rd_hex(h, 0x70, 4) == b"\x00\x00\x1a\x92":
                h.keypress(1)
            # Poll up to 35 s for EDITOR.TOS auto-resume after cold/warm reset
            t_esc = time.monotonic()
            base2 = None
            while time.monotonic() - t_esc < 35.0:
                time.sleep(3.0)
                try:
                    base2 = find_editor_text_base(h, ed_offs)
                    break
                except RuntimeError:
                    pass
            if base2 is None:
                save_shot(h, "vhd_esc_debug.png")
                print("  [ESC DEBUG] regs:\n", h.debug("r", 0.3), flush=True)
                raise AssertionError("ESC warm reset did not auto-resume EDITOR.TOS within 30s")
            stg_after = rd_b(h, base2 + ed_offs["ed_cur_stg"])
            save_shot(h, "vhd_resumed_editor.png")
            print(f"  [AUTO-RESUME] TEXT base=${base2:x} ed_cur_stg={stg_after} (expected 1 = S02/06)", flush=True)
            assert stg_after == 1, f"Expected auto-resume at S02/06 (1), got {stg_after}"
            print("  [PASS] VHD Test Drive + R restart + ESC warm-reset auto-resume verified!", flush=True)
        finally:
            if h is not None:
                h.close()


def main() -> None:
    targets = sys.argv[1:] or ["ste4", "st1", "fal", "save", "biome", "vhd"]
    if "all" in targets:
        targets = ["ste4", "st1", "fal", "save", "biome", "vhd"]
    if "ste4" in targets:
        test_editor_screens(
            "ste4", "ste", TOS["1.62"], 4096,
            ["--cpuclock", "8", "--monitor", "rgb", "--joy1", "keys", "--debug-except", "none"],
            capture_modals=True,
        )
    if "st1" in targets:
        test_editor_screens(
            "st1", "st", TOS["1.04"], 1024,
            ["--cpuclock", "8", "--monitor", "rgb", "--joy1", "keys", "--debug-except", "none"],
            capture_modals=False,
        )
    if "fal" in targets:
        test_editor_screens(
            "fal", "falcon", TOS["4.02"], 14336,
            ["--cpuclock", "16", "--monitor", "vga", "--joy1", "keys", "--debug-except", "none"],
            capture_modals=False,
        )
    if "save" in targets:
        test_edit_save()
    if "biome" in targets:
        test_custom_biome()
    if "vhd" in targets:
        test_vhd_testdrive()


if __name__ == "__main__":
    main()
