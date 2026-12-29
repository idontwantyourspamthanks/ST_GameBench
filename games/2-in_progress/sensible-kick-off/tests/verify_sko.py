#!/usr/bin/env python3
"""Boot Sensible Kick Off in Hatari and verify visuals, cursed rules, AI, and controls."""
from __future__ import annotations

import re
import struct
import sys
import time
import zipfile
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
REPO = ROOT.parents[2]
sys.path.insert(0, str(REPO / "tools"))
from stharness import Hatari

MODE_NAME = sys.argv[1] if len(sys.argv) > 1 else "ste"
OUT = ROOT / "work" / "verify"
TMP = OUT / f"tmp_{MODE_NAME}"
OUT.mkdir(parents=True, exist_ok=True)
TMP.mkdir(parents=True, exist_ok=True)
PLAY = ROOT / "build" / "game"
LST = (ROOT / "work" / "sko_ste.lst").read_text()


def sym(name: str) -> int:
    m = re.search(rf"^([0-9A-Fa-f]{{8}}) {re.escape(name)}$", LST, re.M)
    if not m:
        raise KeyError(name)
    return int(m.group(1), 16)


ADDR_PITCH_OK = sym("STE_PITCH_OK")
ADDR_BIG_RAM = sym("STE_BIG_RAM")
ADDR_FRM_CNT = sym("STE_FRM_CNT")
ADDR_WX = sym("STE_CUR_WX")
ADDR_WY = sym("STE_CUR_WY")
ADDR_SPR_CNT = sym("STE_SPR_CNT")
ADDR_WALKOUT = sym("STE_WALKOUT")
ADDR_SPIN_X = sym("SKO_SPIN_X")
ADDR_MATCH_MODE = sym("SKO_MATCH_MODE")
ADDR_SENSI_A = sym("SKO_SENSI_A")
ADDR_SENSI_B = sym("SKO_SENSI_B")
ADDR_ST_A = sym("SKO_ST_A")
ADDR_ST_B = sym("SKO_ST_B")
ADDR_MUS_ON = sym("SKO_MUS_ON")
ADDR_MUS_OK = sym("SKO_MUS_OK")
ADDR_MUS_TICKS = sym("SKO_MUS_TICKS")
ADDR_PRAC_SENSI = sym("SKO_PRAC_SENSI")
# Per-team state offsets (must match patches/sko_sensi.s)
ST_CARR = 0
ST_STEAL_CD = 20
ST_AT_TIMER = 28
ST_SLIDE_TMR = 32
ST_FORM_IDX = 42
ADDR_SENSI_CARR = ADDR_ST_B + ST_CARR
ADDR_SLIDE_TMR = ADDR_ST_B + ST_SLIDE_TMR
ADDR_AT_TIMER = ADDR_ST_B + ST_AT_TIMER
ADDR_FORM_B = ADDR_ST_B + ST_FORM_IDX

A4 = 0x0284AA
ADDR_TEAM_A = A4 - 0x5012
ADDR_TEAM_B = A4 - 0x4FBC
ADDR_BALL_X = A4 - 0x16D4
ADDR_BALL_Y = A4 - 0x16D0
ADDR_BALL_Z = A4 - 0x16CC
ADDR_BALL_VX = A4 - 0x16C8
ADDR_BALL_VY = A4 - 0x16C4
ADDR_BALL_VZ = A4 - 0x16C0
ADDR_BALL_OUT = A4 - 0x16AC
ADDR_SCORE_A = A4 - 0x4F66
ADDR_SCORE_B = A4 - 0x4F64
ADDR_REF_ST = A4 - 0x0F82


def pokew(h: Hatari, addr: int, val: int) -> None:
    v = val & 0xFFFF
    b0, b1 = (v >> 8) & 0xFF, v & 0xFF
    out = h.debug(f"w ${addr:x} ${b0:02x} ${b1:02x}", 0.02)
    assert "Wrote 2 'b'" in out, f"pokew ${addr:x} failed: {out!r}"


def pokel(h: Hatari, addr: int, val: int) -> None:
    v = val & 0xFFFFFFFF
    bs = [(v >> s) & 0xFF for s in (24, 16, 8, 0)]
    out = h.debug(f"w ${addr:x} ${bs[0]:02x} ${bs[1]:02x} ${bs[2]:02x} ${bs[3]:02x}", 0.02)
    assert "Wrote 4 'b'" in out, f"pokel ${addr:x} failed: {out!r}"


def poke_batch(h: Hatari, ops: list[tuple[int, int, int]]) -> None:
    """Execute big-endian word/long writes atomically in a single Hatari debugger pause."""
    lines = []
    for addr, size, val in ops:
        if size == 2:
            v = val & 0xFFFF
            bs = [(v >> 8) & 0xFF, v & 0xFF]
        elif size == 4:
            v = val & 0xFFFFFFFF
            bs = [(v >> s) & 0xFF for s in (24, 16, 8, 0)]
        else:
            raise ValueError(f"Unsupported poke size: {size}")
        lines.append(f"w ${addr:x} " + " ".join(f"${b:02x}" for b in bs))
    p = TMP / "_poke.ini"
    p.write_text("\n".join(lines) + "\n")
    out = h.debug(f"parse {p}", 0.08)
    wrote = out.count("Wrote ")
    assert wrote == len(ops), f"poke_batch wrote {wrote}/{len(ops)} ops: {out!r}"


def read_team(h: Hatari, base: int) -> list[tuple[int, int, int, int, int]]:
    """Fast single-savebin read of 11 player structs -> [(x, y, d, sp, st), ...]."""
    p = TMP / "_team.bin"
    p.unlink(missing_ok=True)
    h.debug(f"savebin {p} ${base:x} $10c2", 0.15)
    b = p.read_bytes()
    out = []
    for i in range(11):
        o = i * 0x186
        x, _xf, y, _yf, d, sp, st = struct.unpack(">hHhHHHH", b[o : o + 14])
        out.append((x, y, d, sp, st))
    return out


def fmt_team(name: str, players: list[tuple[int, int, int, int, int]]) -> str:
    parts = [f"p{i}:({x},{y},st={st},sp={sp},d={d})" for i, (x, y, d, sp, st) in enumerate(players)]
    return f"  {name}: " + " ".join(parts[:6]) + "\n      " + " ".join(parts[6:])


def assert_bounds(name: str, players: list[tuple[int, int, int, int, int]]) -> None:
    for i, (x, y, _d, _sp, st) in enumerate(players):
        assert -80 <= x <= 990 and 320 <= y <= 1450, (
            f"{name} p{i} out of bounds: x={x}, y={y}, st={st}"
        )


def shot(h: Hatari, name: str) -> Image.Image:
    p = h.shot()
    for i in range(10):
        try:
            with Image.open(p) as im:
                rgb = im.convert("RGB")
            break
        except OSError:
            if i == 9:
                raise
            time.sleep(0.05)
    rgb.save(OUT / f"{name}.png")
    return rgb


def press(h: Hatari, k: str = "Control_R", dur: float = 0.14) -> None:
    h._xdo("keydown", k)
    time.sleep(dur)
    h._xdo("keyup", k)


def state(h: Hatari) -> dict:
    p1 = TMP / "_st1.bin"
    p2 = TMP / "_st2.bin"
    p3 = TMP / "_st3.bin"
    for p in (p1, p2, p3):
        p.unlink(missing_ok=True)
    h.debug(f"savebin {p1} $16a000 $100", 0.05)
    h.debug(f"savebin {p2} ${ADDR_SPIN_X:x} $120", 0.05)
    h.debug(f"savebin {p3} $23490 $40a0", 0.05)
    b1 = p1.read_bytes()
    b2 = p2.read_bytes()
    b3 = p3.read_bytes()

    def w1(addr):
        o = addr - 0x16A000
        return int.from_bytes(b1[o : o + 2], "big")

    def l1(addr):
        o = addr - 0x16A000
        return int.from_bytes(b1[o : o + 4], "big")

    def w2(addr):
        o = addr - ADDR_SPIN_X
        return int.from_bytes(b2[o : o + 2], "big")

    def l2(addr):
        o = addr - ADDR_SPIN_X
        return int.from_bytes(b2[o : o + 4], "big")

    def w3(addr):
        o = addr - 0x23490
        return int.from_bytes(b3[o : o + 2], "big")

    def l3(addr):
        o = addr - 0x23490
        return int.from_bytes(b3[o : o + 4], "big")

    return dict(
        ok=w1(ADDR_PITCH_OK),
        big_ram=w1(ADDR_BIG_RAM),
        frames=l1(ADDR_FRM_CNT),
        wx=w1(ADDR_WX),
        wy=w1(ADDR_WY),
        sprites=w1(ADDR_SPR_CNT),
        walkout=w1(ADDR_WALKOUT),
        bx=w3(ADDR_BALL_X),
        by=w3(ADDR_BALL_Y),
        bz=w3(ADDR_BALL_Z),
        bvx=struct.unpack(">i", b3[ADDR_BALL_VX - 0x23490 : ADDR_BALL_VX - 0x23490 + 4])[0],
        bvy=struct.unpack(">i", b3[ADDR_BALL_VY - 0x23490 : ADDR_BALL_VY - 0x23490 + 4])[0],
        bout=w3(ADDR_BALL_OUT),
        sa=w3(ADDR_SCORE_A),
        sb=w3(ADDR_SCORE_B),
        ref=w3(ADDR_REF_ST),
        carr=l2(ADDR_SENSI_CARR),
        carr_a=l2(ADDR_ST_A + ST_CARR),
        slide=w2(ADDR_SLIDE_TMR),
        at=w2(ADDR_AT_TIMER),
        form_b=w2(ADDR_FORM_B),
        form_a=w2(ADDR_ST_A + ST_FORM_IDX),
        mmode=w2(ADDR_MATCH_MODE),
        sensi_a=l2(ADDR_SENSI_A),
        sensi_b=l2(ADDR_SENSI_B),
        spin_x=struct.unpack(">i", b2[0:4])[0],
    )


def yellow(im: Image.Image, x: int) -> bool:
    r, g, b = im.getpixel((x, 260))
    return r > 185 and g > 165 and b < 80


def main() -> None:
    mode = sys.argv[1] if len(sys.argv) > 1 else "ste"
    if mode == "vhd":
        vhd_zip = ROOT / "dist" / "SensibleKickOff_v1.0_VHD.zip"
        if not vhd_zip.is_file():
            raise FileNotFoundError(f"Missing VHD zip: {vhd_zip} (run tools/package.sh first)")
        vhd_dir = OUT / "vhd_img"
        vhd_dir.mkdir(parents=True, exist_ok=True)
        for old in vhd_dir.glob("*.vhd"):
            old.unlink()
        with zipfile.ZipFile(vhd_zip) as z:
            names = [n for n in z.namelist() if n.lower().endswith(".vhd")]
            assert names, f"No .vhd found in {vhd_zip}"
            z.extract(names[0], vhd_dir)
            vhd_img = vhd_dir / names[0]
        machine = "ste"
        mem = 4096
        tos = "TOS_1_62.img"
        autorun = ""
        extra = [
            "--gemdos-drive", "skip",
            "--acsi", f"0={vhd_img}",
            "--fast-boot", "no",
            "--cpuclock", "8",
            "--joy1", "keys",
            "--fast-forward", "no",
            "--debug-except", "none",
        ]
        print(f"Booting {mode} ({vhd_img.name}, {mem} KB, {tos})...", flush=True)
    else:
        machine = mode if mode != "ste4" else "ste"
        if mode == "ste":
            mem, tos = 2048, "TOS_1_62.img"
        elif mode == "ste4":
            mem, tos = 4096, "TOS_1_62.img"
        elif mode == "megaste":
            mem, tos = 4096, "TOS_2_06.img"
        else:
            mem, tos = 14336, "TOS_4_02.img"
        autorun = r"C:\RUNME.TOS"
        extra = ["--cpuclock", "8" if mode in ("ste", "ste4") else "16", "--joy1", "keys", "--fast-forward", "no", "--debug-except", "none"]
        if mode == "megaste":
            extra += ["--fast-boot", "no"]
        print(f"Booting {mode} ({mem} KB, {tos})...", flush=True)
    h = Hatari(PLAY, workdir=str(OUT / f"run_{mode}"), sound=True, memsize_kb=mem,
               machine=machine, tos=str(REPO / "tos" / tos), autorun=autorun, extra=extra)
    try:
        loaded = False
        max_polls = 75 if mode == "vhd" else 45
        for i in range(max_polls):
            time.sleep(0.8)
            magic = h.peekw(0x16A000)
            if magic == 0x6000:
                loaded = True
                break
            if i == 5:
                shot(h, f"{mode}_01_haga")
            if mode == "vhd":
                if i >= 15 and i % 4 == 0:
                    h.keypress(57)
            elif i >= 5 and i % 3 == 0:
                h.keypress(57)
        if not loaded:
            shot(h, f"{mode}_02_title_fail")
            raise RuntimeError(f"SKOSTE.STE not loaded! $16a000=${h.peekw(0x16a000):04x}")
        big_ram = 0
        for _ in range(10):
            big_ram = h.peekw(ADDR_BIG_RAM)
            if big_ram == 1:
                break
            time.sleep(0.5)
        assert big_ram == 1, f"Expected STE_BIG_RAM=1, got {big_ram}"
        print(f"SKOSTE.STE LOADED! $16a000=$6000! STE_BIG_RAM={big_ram}", flush=True)
        if mode == "falcon":
            xbar_ctrl = h.peekw(0xFFFF8930)
            xbar_add = h.peekw(0xFFFF8936)
            print(f"Falcon crossbar: $ff8930=${xbar_ctrl:04x} $ff8936=${xbar_add:04x} (expect $0001 / $xx03)", flush=True)
            assert xbar_ctrl == 0x0001 and (xbar_add & 0x00FF) == 0x03, (
                f"Bad Falcon crossbar init: $ff8930=${xbar_ctrl:04x} $ff8936=${xbar_add:04x}"
            )
        time.sleep(6.0)
        shot(h, f"{mode}_02_title")

        # Verify Goal Scoring Superstar Hero menu music is live!
        mus_ok = h.peekw(ADDR_MUS_OK)
        mus_on = h.peekw(ADDR_MUS_ON)
        mus_t0 = h.peekl(ADDR_MUS_TICKS)
        time.sleep(0.6)
        mus_t1 = h.peekl(ADDR_MUS_TICKS)
        dma_ctrl = h.peekw(0xFFFF8900) & 0xFF
        dma_mode = h.peekw(0xFFFF8920) & 0xFF
        ring_p = TMP / "_ring.bin"
        ring_p.unlink(missing_ok=True)
        h.debug(f"savebin {ring_p} $0b6000 $1000", 0.05)
        ring_nz = sum(1 for b in ring_p.read_bytes() if b not in (0, 0xFF))
        print(f"MENU MUSIC (GSSH): ok={mus_ok} on={mus_on} ticks={mus_t0}->{mus_t1} dma_ctrl=${dma_ctrl:02x} dma_mode=${dma_mode:02x} ring_nz={ring_nz}/4096", flush=True)
        assert mus_ok == 1, f"Expected SKO_MUS_OK=1, got {mus_ok}"
        assert mus_on == 1, f"Expected SKO_MUS_ON=1 in menu, got {mus_on}"
        assert mus_t1 > mus_t0, f"Menu music ticks stalled: {mus_t0}->{mus_t1}"
        assert dma_ctrl == 0x03 and dma_mode == 0x81, f"Bad menu DMA: ctrl=${dma_ctrl:02x} mode=${dma_mode:02x}"
        assert ring_nz > 100, f"Menu music ring buffer nearly silent: {ring_nz}/2048"
        if mode in ("ste4", "megaste"):
            haga_hdr = h.peekl(0x280100)
            print(f"4MB {mode} HAGA cache $280100=${haga_hdr:08x} (expect FORM=$464f524d)", flush=True)
            assert haga_hdr == 0x464F524D, f"Expected HAGA FORM cache at $280100, got ${haga_hdr:08x}"

        for i in range(25):
            time.sleep(0.7)
            im = shot(h, f"{mode}_03_menu_try")
            if yellow(im, 110) or yellow(im, 300):
                break
            h.keypress(57)
        else:
            shot(h, f"{mode}_03_menu_fail")
            raise RuntimeError("Could not reach main menu")

        if not yellow(im, 300):
            press(h, "Right", 0.05)
        time.sleep(0.4)
        shot(h, f"{mode}_04_single_sel")

        started = False
        for i in range(22):
            press(h, "Control_R", 0.14)
            time.sleep(1.0)
            s = state(h)
            print(f"  setup[{i}]: ok={s['ok']} ram={s['big_ram']} frm={s['frames']} spr={s['sprites']} wo={s['walkout']} ref={s['ref']}", flush=True)
            if s["ok"] == 1 and s["frames"] > 10:
                started = True
                break
            shot(h, f"{mode}_setup_{i:02d}")
        if not started:
            raise RuntimeError("Match never started!")
        assert state(h)["ok"] == 1

        # Wait through walkout to kickoff & open play
        for i in range(12):
            time.sleep(0.5)
            s = state(h)
            print(f"  kickoff[{i}]: frm={s['frames']} bx={s['bx']} by={s['by']} wx={s['wx']} wy={s['wy']} ref={s['ref']} spr={s['sprites']} carr=${s['carr']:x}", flush=True)
            if i == 0:
                shot(h, f"{mode}_04b_walkout")
            if s["walkout"] == 0 and s["ref"] == 0:
                break
        time.sleep(0.6)
        ta = h.peekl(ADDR_TEAM_A)
        tb = h.peekl(ADDR_TEAM_B)
        ta_joy = h.peekl(ADDR_TEAM_A + 0x12)
        tb_joy = h.peekl(ADDR_TEAM_B + 0x12)
        ta_side = h.peekw(ADDR_TEAM_A + 0x08)
        tb_side = h.peekw(ADDR_TEAM_B + 0x08)
        print(f"  TEAMS: TA=${ta:x} joy=${ta_joy:x} side={ta_side} | TB=${tb:x} joy=${tb_joy:x} side={tb_side} | MODE={s['mmode']} sensA=${s['sensi_a']:x} sensB=${s['sensi_b']:x}", flush=True)
        assert s["mmode"] == 1, f"Expected Single Game Mode 1 (KO2vSensi), got {s['mmode']}"
        assert s["sensi_a"] == 0 and s["sensi_b"] != 0, f"Bad Mode 1 ptrs: A=${s['sensi_a']:x} B=${s['sensi_b']:x}"
        assert h.peekw(ADDR_MUS_ON) == 0, "Expected menu music stopped during live match!"
        pa0 = read_team(h, ta)
        pb0 = read_team(h, tb)
        print(fmt_team("TA0", pa0), flush=True)
        print(fmt_team("TB0", pb0), flush=True)
        assert_bounds("TA0", pa0)
        assert_bounds("TB0", pb0)
        shot(h, f"{mode}_05_halfway")

        # Let live match run 3.5s and verify BOTH teams actively move!
        f0 = state(h)["frames"]
        time.sleep(3.5)
        s_live = state(h)
        pa1 = read_team(h, ta)
        pb1 = read_team(h, tb)
        print(fmt_team("TA1", pa1), flush=True)
        print(fmt_team("TB1", pb1), flush=True)
        assert_bounds("TA1", pa1)
        assert_bounds("TB1", pb1)
        da = sum(abs(x1 - x0) + abs(y1 - y0) for (x0, y0, *_), (x1, y1, *_) in zip(pa0, pa1))
        db = sum(abs(x1 - x0) + abs(y1 - y0) for (x0, y0, *_), (x1, y1, *_) in zip(pb0, pb1))
        print(f"Live AI 3.5s: dframes={s_live['frames']-f0} dTA={da}px dTB={db}px ball=({s_live['bx']},{s_live['by']},{s_live['bz']}) carr=${s_live['carr']:x} score={s_live['sa']}-{s_live['sb']}", flush=True)
        assert s_live["frames"] - f0 > 50, "Match frames stalled!"
        assert da > 60, f"Team A barely moved: {da}px"
        assert db > 60, f"Team B barely moved: {db}px"
        shot(h, f"{mode}_06_live_play")

        if mode == "ste":
            # Verify TB p7 isn't stuck in st=32 once ball moved/another player touched
            st_p7 = pb1[7][4]
            print(f"  TB p7 state after 3.5s: st={st_p7}", flush=True)
            if s_live["carr"] not in (0, tb + 7 * 0x186):
                assert st_p7 != 32, f"TB p7 stuck in state 32 while carr=${s_live['carr']:x}"

            # 0) Human Team B Sensible controls test (while cleanly in open play, ref=0!):
            #    hand Joy 1 ($276ba) to TB, CPU to TA
            print("Testing Human Team B Sensible controls...", flush=True)
            p5 = tb + 5 * 0x186
            poke_batch(h, [
                (ADDR_TEAM_A + 0x12, 4, 0),
                (ADDR_TEAM_B + 0x12, 4, 0x276BA),
                (ADDR_SENSI_CARR, 4, 0),
                (ADDR_TEAM_A + 4, 4, 0),
                (ADDR_TEAM_B + 4, 4, 0),
                (ta + 0x0C, 2, 1),  # release TA GK if holding ball (st=44)
                (ADDR_ST_B + ST_STEAL_CD, 2, 0),
                (ADDR_BALL_X, 2, 456),
                (ADDR_BALL_Y, 2, 560),
                (ADDR_BALL_Z, 2, 0),
                (ADDR_BALL_VX, 4, 0),
                (ADDR_BALL_VY, 4, 0),
                (ADDR_BALL_VZ, 4, 0),
                (p5, 2, 456),
                (p5 + 4, 2, 560),
                (p5 + 0x0C, 2, 1),
                (ADDR_TEAM_B + 0x16, 4, p5),
                (A4 - 0x1112, 4, 0x01280000),
                (A4 - 0x110E, 4, 0x01800000),
                (ADDR_BALL_OUT, 2, 0),
                (ADDR_REF_ST, 2, 0),
            ])
            time.sleep(0.18)
            s_c0 = state(h)
            print(f"  sticky claim: carr=${s_c0['carr']:x} (p5=${p5:x}) ball=({s_c0['bx']},{s_c0['by']})", flush=True)
            assert s_c0["carr"] != 0, "Expected sticky dribble claim SKO_SENSI_CARR != 0"
            bx0 = s_c0["bx"]
            # Hold Right for 0.35s
            press(h, "Right", 0.35)
            s_c1 = state(h)
            print(f"  dribble right: bx {bx0} -> {s_c1['bx']}, carr=${s_c1['carr']:x}", flush=True)
            assert s_c1["bx"] > bx0 + 10, f"Expected sticky dribble right, bx {bx0} -> {s_c1['bx']}"
            # Short tap pass (Control_R 0.04s ~ 2 VBLs)
            press(h, "Control_R", 0.04)
            time.sleep(0.06)
            s_pass = state(h)
            print(f"  tap pass: carr=${s_pass['carr']:x} bvx={s_pass['bvx']} bvy={s_pass['bvy']}", flush=True)
            assert s_pass["carr"] == 0 or (abs(s_pass["bvx"]) + abs(s_pass["bvy"]) > 0), "Tap pass did not launch ball!"
            # Re-claim & hold shot + perpendicular aftertouch (hold Control_R 0.25s ~ 12 VBLs, release while holding Up!)
            poke_batch(h, [
                (ADDR_SENSI_CARR, 4, 0),
                (ADDR_TEAM_A + 4, 4, 0),
                (ADDR_TEAM_B + 4, 4, 0),
                (ADDR_ST_B + ST_STEAL_CD, 2, 0),
                (p5, 2, 456),
                (p5 + 4, 2, 560),
                (p5 + 0x08, 2, 2),  # face East
                (ADDR_BALL_X, 2, 456),
                (ADDR_BALL_Y, 2, 560),
                (ADDR_BALL_Z, 2, 0),
                (ADDR_BALL_VX, 4, 0),
                (ADDR_BALL_VY, 4, 0),
                (ADDR_BALL_VZ, 4, 0),
                (ADDR_BALL_OUT, 2, 0),
                (ADDR_REF_ST, 2, 0),
            ])
            time.sleep(0.12)
            h._xdo("keydown", "Right")
            time.sleep(0.05)
            h._xdo("keydown", "Control_R")
            time.sleep(0.25)
            h._xdo("keyup", "Right")
            h._xdo("keydown", "Up")
            h._xdo("keyup", "Control_R")
            time.sleep(0.06)
            s_shot = state(h)
            h._xdo("keyup", "Up")
            print(f"  hold shot + aftertouch: at={s_shot['at']} spin_x={s_shot['spin_x']} bvx={s_shot['bvx']} bvy={s_shot['bvy']}", flush=True)
            assert s_shot["at"] > 0 or s_shot["spin_x"] != 0 or abs(s_shot["bvx"]) > 50000, "Hold shot did not fire!"
            # Off-ball slide tackle! (reset dead-ball and keep p5 far from ball at 600, 640)
            poke_batch(h, [
                (ADDR_SENSI_CARR, 4, 0),
                (ADDR_TEAM_A + 4, 4, 0),
                (ADDR_TEAM_B + 4, 4, 0),
                (p5, 2, 456),
                (p5 + 4, 2, 560),
                (p5 + 0x0C, 2, 1),
                (ADDR_TEAM_B + 0x16, 4, p5),
                (ADDR_BALL_VX, 4, 0),
                (ADDR_BALL_VY, 4, 0),
                (ADDR_BALL_VZ, 4, 0),
                (ADDR_AT_TIMER, 2, 0),
                (ADDR_SPIN_X, 4, 0),
                (ADDR_BALL_X, 2, 600),
                (ADDR_BALL_Y, 2, 640),
                (ADDR_BALL_Z, 2, 0),
                (ADDR_BALL_OUT, 2, 0),
                (ADDR_REF_ST, 2, 0),
            ])
            time.sleep(0.08)
            press(h, "Control_R", 0.06)
            s_sl = state(h)
            print(f"  off-ball slide tackle: slide_tmr={s_sl['slide']}", flush=True)
            assert s_sl["slide"] > 0, "Expected off-ball tap to trigger Sensi slide tackle!"

            # Restore CPU vs Human (TA=joy, TB=CPU) and show North Sensi 64px 3D goal view (456, 440)
            poke_batch(h, [
                (ADDR_TEAM_A + 0x12, 4, 0x276BA),
                (ADDR_TEAM_B + 0x12, 4, 0),
                (ADDR_SENSI_CARR, 4, 0),
                (ADDR_TEAM_A + 4, 4, 0),
                (ADDR_TEAM_B + 4, 4, 0),
                (ADDR_BALL_X, 2, 456),
                (ADDR_BALL_Y, 2, 440),
                (ADDR_BALL_Z, 2, 0),
                (ADDR_BALL_VX, 4, 0),
                (ADDR_BALL_VY, 4, 0),
                (ADDR_BALL_VZ, 4, 0),
                (A4 - 0x1112, 4, 0x01280000),  # camera center X on North goal
                (A4 - 0x110E, 4, 0x00F00000),  # camera North clamp Y (wy = 304)
                (ADDR_BALL_OUT, 2, 0),
                (ADDR_REF_ST, 2, 0),
            ])
            time.sleep(0.35)
            s_n = state(h)
            print(f"North goal view: frm={s_n['frames']} wx={s_n['wx']} wy={s_n['wy']} ball=({s_n['bx']},{s_n['by']})", flush=True)
            assert s_n["wy"] <= 420, f"Expected camera clamped near North goal (<=420), got wy={s_n['wy']}"
            shot(h, f"{mode}_07_north_goal")

            # 2) Cursed narrow North touchline test: (170, 500) -> expect bout=1 (throw-in!)
            poke_batch(h, [
                (ADDR_SENSI_CARR, 4, 0),
                (ADDR_BALL_VX, 4, 0),
                (ADDR_BALL_VY, 4, 0),
                (ADDR_BALL_Z, 2, 0),
                (ADDR_BALL_X, 2, 170),
                (ADDR_BALL_Y, 2, 500),
                (ADDR_BALL_OUT, 2, 0),
                (ADDR_REF_ST, 2, 0),
            ])
            time.sleep(0.25)
            s_out = state(h)
            print(f"Cursed touchline test (X=170,Y=500): bout={s_out['bout']} (expect 1=throw-in)", flush=True)
            assert s_out["bout"] == 1, f"Expected throw-in (bout=1) at narrow X=170,Y=500, got {s_out['bout']}"

            # 3) South KO2 96px goal view (456, 1280)
            poke_batch(h, [
                (ADDR_SENSI_CARR, 4, 0),
                (ADDR_TEAM_A + 4, 4, 0),
                (ADDR_TEAM_B + 4, 4, 0),
                (ADDR_BALL_X, 2, 456),
                (ADDR_BALL_Y, 2, 1280),
                (ADDR_BALL_Z, 2, 0),
                (ADDR_BALL_VX, 4, 0),
                (ADDR_BALL_VY, 4, 0),
                (ADDR_BALL_VZ, 4, 0),
                (A4 - 0x1112, 4, 0x01280000),
                (A4 - 0x110E, 4, 0x04F80000),  # South clamp wy = 1336
                (ADDR_BALL_OUT, 2, 0),
                (ADDR_REF_ST, 2, 0),
            ])
            time.sleep(0.35)
            s_s = state(h)
            print(f"South goal view: frm={s_s['frames']} wx={s_s['wx']} wy={s_s['wy']} ball=({s_s['bx']},{s_s['by']})", flush=True)
            assert s_s["wy"] > 1000, f"Expected South goal camera (wy>1000), got wy={s_s['wy']}"
            shot(h, f"{mode}_08_south_goal")

            # 4) North 64px Sensi goal test: ball crossing (456, 360, Z=5) with vy=-2 px/VBL
            poke_batch(h, [
                (ADDR_SENSI_CARR, 4, 0),
                (ADDR_TEAM_A + 4, 4, 0),
                (ADDR_TEAM_B + 4, 4, 0),
                (ADDR_BALL_X, 2, 456),
                (ADDR_BALL_Y, 2, 360),
                (ADDR_BALL_Z, 2, 5),
                (ADDR_BALL_VX, 4, 0),
                (ADDR_BALL_VY, 4, (-0x00020000) & 0xFFFFFFFF),
                (ADDR_BALL_VZ, 4, 0),
                (ADDR_BALL_OUT, 2, 0),
                (ADDR_REF_ST, 2, 0),
            ])
            time.sleep(0.25)
            s_g = state(h)
            print(f"North 64px goal test (456,360,Z=5): bout={s_g['bout']} ref={s_g['ref']} sa={s_g['sa']} (expect GOAL!)", flush=True)
            assert s_g["bout"] in (3, 4) or s_g["sa"] >= 1 or s_g["ref"] == 30, (
                f"Expected North 64px goal, got bout={s_g['bout']} ref={s_g['ref']} sa={s_g['sa']}"
            )
            shot(h, f"{mode}_09_after_goal")

            # 5) Dynamic Formation Hotkey 'F' test (cycles 0 -> 1 -> 2 -> 0)
            f_start = state(h)["form_b"]
            h.keypress(0x21)  # Atari scancode 'F'
            time.sleep(0.25)
            f_1 = state(h)["form_b"]
            shot(h, f"{mode}_10_form_hud")
            h.keypress(0x21)
            time.sleep(0.20)
            f_2 = state(h)["form_b"]
            h.keypress(0x21)
            time.sleep(0.20)
            f_3 = state(h)["form_b"]
            print(f"Formation hotkey 'F': {f_start} -> {f_1} -> {f_2} -> {f_3}", flush=True)
            assert f_1 == (f_start + 1) % 3 and f_2 == (f_start + 2) % 3 and f_3 == f_start, (
                f"Formation toggle did not cycle mod 3: {f_start}->{f_1}->{f_2}->{f_3}"
            )

            # 6) Escape back to menu -> verify GSSH menu music resumes cleanly!
            #    Use xdotool Escape hold (matching real key press / kick-off-2 practice.py);
            #    hatari-event single-shot keypress(1) is too brief for KO2's in-match poll.
            mus_res = 0
            for idx in range(10):
                press(h, "Escape", 0.15)
                time.sleep(0.55)
                if h.peekw(ADDR_MUS_ON) == 1:
                    mus_res = 1
                    break
                if idx % 3 == 2:
                    press(h, "Control_R", 0.14)
                    time.sleep(0.45)
            shot(h, f"{mode}_11_menu_resume")
            mt0 = h.peekl(ADDR_MUS_TICKS)
            time.sleep(0.6)
            mt1 = h.peekl(ADDR_MUS_TICKS)
            print(f"Return to menu (Esc): mus_on={mus_res} ticks={mt0}->{mt1}", flush=True)
            assert mus_res == 1 and mt1 > mt0, f"Menu music did not resume after Esc: on={mus_res} ticks={mt0}->{mt1}"

        print(f"DONE {mode}!", flush=True)
    finally:
        h.close()
        log_path = OUT / f"run_{mode}" / "log.txt"
        if log_path.is_file():
            log_text = log_path.read_text(errors="replace")
            bad = [
                line for line in log_text.splitlines()
                if any(tok in line for tok in ("Bus Error", "Address Error", "Illegal Instruction", "Privilege Violation"))
                and "at address $ffff8e21" not in line  # benign HAGA Mega STE cache/clock probe (HAGA+$1ac)
                and "at address $fffffc3b" not in line  # benign D15R Mega ST RP5C15 RTC probe (trapped via $8)
                and "at address $ffff8781" not in line  # benign HDDRIVER SCSI boot probe
                and not re.search(r"Bus Error reading at address \$fff000[0-9a-f]{2}\b", line, re.I)  # benign HDDRIVER IDE boot probe
                and not ("Bus Error" in line and re.search(r"PC=\$e[0-7][0-9a-f]{4}", line, re.I))  # benign TOS ROM sizing probe
            ]
            if bad:
                print(f"CPU EXCEPTION(S) in {log_path}:", flush=True)
                for line in bad[:10]:
                    print(f"  {line}", flush=True)
                if sys.exc_info()[0] is None:
                    raise RuntimeError(f"{len(bad)} CPU exception(s) in {log_path}")


if __name__ == "__main__":
    main()
