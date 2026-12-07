#!/usr/bin/env python3
"""End-to-end verification of Sensible Player Manager on 2 MB STE (TOS 1.62)."""
import sys
import time
from pathlib import Path
from PIL import Image

REPO = Path(__file__).resolve().parents[4]
ROOT = Path(__file__).resolve().parent.parent
WORK = ROOT / "work"

sys.path.insert(0, str(REPO / "tools"))
from stharness import Hatari


def screen_rgb(h, name):
    p = WORK / f"{name}.png"
    for _ in range(5):
        h.shot(str(p))
        time.sleep(0.15)
        try:
            with Image.open(p) as im:
                im.load()
                return im.convert("RGB")
        except Exception:
            time.sleep(0.25)
    return Image.open(p).convert("RGB")


def main():
    h = Hatari(
        game_dir=str(ROOT / "build" / "game"),
        snapshot=None,
        machine="ste",
        memsize_kb=2048,
        extra=["--joy1", "keys"],
    )
    try:
        # 1. Wait for PMOK ($0b2ff8 == 0x504d4f4b)
        t0 = time.time()
        while time.time() - t0 < 60:
            if h.peekl(0x0b2ff8) == 0x504d4f4b:
                break
            h.keypress(57)
            time.sleep(1.5)
        pmok = h.peekl(0x0b2ff8)
        print(f"PMOK = ${pmok:08x}", flush=True)
        assert pmok == 0x504d4f4b, f"Boot failed: PMOK=${pmok:08x}"

        # Wait for scr3.men (dark green bg at (20,20))
        for _ in range(55):
            im = screen_rgb(h, "test_wait_scr3")
            bg = im.getpixel((20, 20))
            if bg[1] > 70 and bg[0] < 25 and bg[2] < 25:
                break
            if bg[1] > 50 and bg[2] > 50:
                h.keypress(57)
            time.sleep(1.0)
        time.sleep(1.5)
        h.shot(str(WORK / "test_menu.png"))
        print("Reached scr3.men", flush=True)

        # 2. Click Demo Game at abs (320, 340) until hidx == 44
        a4 = 0x02969a
        for _ in range(5):
            h.rel(-700, -500, steps=10); time.sleep(0.08)
            h.rel(320, 340, steps=10); time.sleep(0.12)
            h.click(hold=0.25); time.sleep(6.0)
            if h.peekw(a4 - 0x2e42) == 44:
                break
        hidx = h.peekw(a4 - 0x2e42)
        print(f"Demo hidx = {hidx}", flush=True)
        assert hidx == 44, f"Demo Game failed: hidx={hidx}"
        pool = h.peekl(a4 - 0x2e80)
        tbase = h.peekl(a4 - 0x2e94)

        # 3. Click Match day at abs (320, 305) -> wait for "The Opponents"
        time.sleep(1.5)
        h.rel(-700, -500, steps=10); time.sleep(0.05)
        h.rel(320, 305, steps=10); time.sleep(0.08)
        h.click(hold=0.2)
        for _ in range(25):
            time.sleep(1.0)
            im = screen_rgb(h, "test_opp")
            if im.getpixel((462, 300))[2] < 40 and im.getpixel((595, 395))[2] > 120:
                break

        # 4. Click Done on "The Opponents" at (540, 340) -> Select Team
        h.rel(-700, -500, steps=10); time.sleep(0.04)
        h.rel(270, 170, steps=8); time.sleep(0.04)
        h.rel(270, 170, steps=8); time.sleep(0.1)
        h.click(hold=0.25); time.sleep(3.0)
        im = screen_rgb(h, "test_sel")
        assert im.getpixel((250, 200))[1] > 90, f"Select Team failed: {im.getpixel((250,200))}"
        print("Reached Select Team", flush=True)

        # 5. Assign shirts 1..12, 14 to human team
        tptr = tbase + hidx * 0x64
        shirts = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 14]
        for i in range(18):
            pi = h.peekw(tptr + 0x2c + i * 2)
            if pi == 0xffff:
                break
            p = pool + pi * 0x2a
            b = h.peekw(p + 0x14) & 0xff
            sh = shirts[i] if i < 13 else 0
            nb = (b & 0xf0) | sh
            h.debug(f"w b ${p+0x15:x} ${nb:02x}", wait=0.015)

        # 6. Click Done on Select Team -> The Line-Up -> Done -> SENSIBLE SOCCER!
        h.rel(-700, -500, steps=10); time.sleep(0.04)
        h.rel(230, 376, steps=8); time.sleep(0.12)
        h.click(hold=0.25); time.sleep(2.5)
        h.click(hold=0.25)
        print("Clicked into match, waiting for SOCCERE...", flush=True)

        # Wait up to 20s for SOCCERE match loop ($08ed14.w == 1 and $08ede4.w advancing)
        time.sleep(3.0)
        try:
            h.shot(str(WORK / "test_after_lineup.png"))
        except Exception as e:
            print("SHOT FAILED:", e, flush=True)
            print("REGS:", h.debug("r", wait=0.2), flush=True)
            print("HISTORY:", h.debug("history 40", wait=0.2), flush=True)
            return 1
        frm1 = 0
        for sec in range(20):
            time.sleep(1.0)
            try:
                exc = h.peekw(0x0801a8)
                frm1 = h.peekw(0x08ede4)
                loop_f = h.peekw(0x08ed14)
            except Exception as e:
                print(f"peek error at {sec}s: {e}", flush=True)
                try:
                    print("regs:", h.debug("r", wait=0.2), flush=True)
                except Exception:
                    pass
                continue
            if exc in (2, 3, 4, 5, 9, 11):
                epc = h.peekl(0x0801aa)
                h.shot(str(WORK / "test_crash.png"))
                print(f"SOCCERE EXCEPTION #{exc} at PC=${epc:08x}!", flush=True)
                for r in range(16):
                    print(f"  reg[{r:2d}] = ${h.peekl(0x07ff02 + r*4):08x}")
                return 1
            if loop_f == 1 and frm1 > 2:
                break
        time.sleep(1.0)
        frm2 = h.peekw(0x08ede4)
        music = h.peekw(0x086bc4)
        print("LIVE REGS:", h.debug("r", wait=0.2), flush=True)
        h.shot(str(WORK / "test_match.png"))
        print(f"SOCCERE live match: loop={h.peekw(0x08ed14)} frm1={frm1} frm2={frm2} music={music}", flush=True)
        assert music == 0, f"Expected match music stopped ($086bc4 == 0), got {music}"

        # Actively kick off & play for 15 seconds (arrows + Right Ctrl)
        h.debug("history on", wait=0.05)
        for t in range(15):
            ks = ["Right", "Up", "Left", "Down"][t % 4]
            h.key(ks, hold=0.25)
            h.key("Control_R", hold=0.15)
            time.sleep(0.5)
            exc = h.peekw(0x0801a8)
            frm = h.peekw(0x08ede4)
            print(f"play t={t:2d}s frm={frm:4d} exc=${exc:04x}", flush=True)
            assert exc == 0xffff, f"SOCCERE exception #{exc} at PC=${h.peekl(0x0801aa):08x}"
        frm2 = h.peekw(0x08ede4)

        # 7. Trigger clean Full-Time exit with 2-1 score!
        h.debug("w w $08ee48 0002", wait=0.02)
        h.debug("w w $08ee4a 0001", wait=0.02)
        h.debug("w w $08ed14 0000", wait=0.02)
        print("Triggered Full Time (2-1), waiting for PM return...", flush=True)

        pm_ret = False
        try:
            for _ in range(15):
                time.sleep(1.0)
                if h.peekl(0x0b2ff8) == 0x504d4f4b and h.peekw(a4 - 0x3ce2) == 2 and h.peekw(a4 - 0x3ce0) == 1:
                    pm_ret = True
                    break
        except Exception as e:
            print(f"Post-FT peek exception: {e}", flush=True)
        time.sleep(2.0)
        h.shot(str(WORK / "test_return.png"))
        try:
            sc_h, sc_a = h.peekw(a4 - 0x3ce2), h.peekw(a4 - 0x3ce0)
        except Exception:
            sc_h, sc_a = -1, -1
        print(f"PM return={pm_ret}, sc=({sc_h}-{sc_a})", flush=True)
        return 0 if (frm2 > frm1 and pm_ret) else 1
    finally:
        h.close()


if __name__ == "__main__":
    raise SystemExit(main())
