"""Cold boot the 8 MHz STE and sample the engine's VBL and publication counters."""
import json
import os
from pathlib import Path
import shutil
import sys
import time

sys.path.insert(0, str(Path(os.environ["GB_ROOT"]) / "tools"))
from stharness import Hatari

out = Path(os.environ["GB_OUT"])
ram = int(sys.argv[1])
rate = 50 if ram == 1024 else 60
build = Path(json.loads(os.environ["GB_DEPS"])["build"]) / "build/game"
options = ["--cpuclock", "8", "--joy1", "keys", "--fast-forward", "yes"]
media = {}
if ram == 1024:
    disk = shutil.copy(next(build.parent.glob("KickOff2_1MB_*.st")), out)
    options += ["--harddrive", "none", "--gemdos-drive", "skip", "--disk-a", str(disk),
                "--fast-boot", "no", "--fastfdc", "no"]
    media = dict(files=["none"], autorun="")
h = Hatari(build, workdir=str(out / "hatari"), sound=True,
           memsize_kb=ram, extra=options, **media)


def sample():
    # One debugger request so a VBL cannot split the two counters.
    path = out / "header.bin"
    path.unlink(missing_ok=True)
    h.debug(f"savebin {path} $c8000 $120", 0.12)
    b = path.read_bytes()
    def read(i, n=2):
        return int.from_bytes(b[i:i+n], "big")
    return dict(pitch=read(0x36), hz60=read(0x70), vbl=read(0x44),
                frames=read(0x82, 4), x=read(0x68), y=read(0x6a),
                sprites=read(0x6c), display=read(0x3c), corner=bool(read(0x52, 4)),
                radar=read(0xbe)+read(0xfe),
                dirty=read(0x5a), stats=read(0x50))


def press(key):
    h._xdo("keydown", key)
    time.sleep(0.13)
    h._xdo("keyup", key)


def refresh(target):
    for attempt in range(6):
        state = sample()
        print("H target", target, "attempt", attempt, state, flush=True)
        if state["hz60"] == target:
            break
        # Short physical key tap avoids TOS autorepeat under fast-forward.
        h._xdo("keydown", "h")
        time.sleep(.025)
        h._xdo("keyup", "h")
        time.sleep(.4)
    if sample()["hz60"] != target:
        h.shot(str(out / "failed-refresh.png"))
        raise AssertionError(f"H failed to select {target}")
    assert bool(h.peekw(0xff820a) & 0x200) == (target == 0)


try:
    for i in range(36):
        time.sleep(1)
        state = sample()
        if state["pitch"] == 1 and state["frames"] > 10:
            break
        press("space" if i < 6 else "Control_R")
    else:
        h.shot(str(out / "failed.png"))
        raise RuntimeError(f"Practice not reached: {state}")
    h.shot(str(out / "pitch.png"))
    print("Pitch", state, flush=True)
    press("Control_R")
    if ram == 1024:
        assert sample()["hz60"] == 0
        assert not sample()["radar"] and not h.peekw(0x2769a)
        for hidden in (0, 1):
            h.keypress(32)  # D
            for _ in range(30):
                time.sleep(.3)
                r = sample()
                if bool(r["radar"]) != hidden:
                    break
            h.shot(str(out / f"hidden-{hidden}.png"))
            assert bool(r["radar"]) != hidden and bool(h.peekw(0x2769a)) != hidden, r
        h.keypress(35)
        time.sleep(.6)
        assert sample()["hz60"] == 0 and h.peekw(0xff820a) & 0x200
    else:
        for target in (1, 0, 1):
            refresh(target)
    assert h.peekl(0x6c6e) == (4096 if ram == 1024 else 200000)
    data = []
    for key in ("Right", "Down", "Left"):
        h._xdo("keydown", key)
        try:
            start = sample()
            for _ in range(40):
                end = sample()
                ticks = (end["vbl"] - start["vbl"]) & 0xffff
                if ticks >= 240:
                    break
            published = end["frames"] - start["frames"]
            row = dict(key=key, start=start, end=end, vbls=ticks,
                       frames=published, fps=rate*published/max(1, ticks))
            print(row, flush=True)
            data.append(row)
            h.shot(str(out / f"{key}.png"))
        finally:
            h._xdo("keyup", key)
    (out / "measurements.json").write_text(json.dumps(data, indent=2))
    # A static SELECT CORNER only republishes on direction changes.
    # Keep all samples, including the transitions, in the performance report.
    assert all(r["vbls"] >= 240 and 0 <= r["fps"] <= rate + .3 and
               r["end"]["hz60"] == int(rate == 60) and r["end"]["sprites"] for r in data)
    assert any(r["fps"] >= .9 * rate and abs(r["end"]["x"] - r["start"]["x"]) > 100
               for r in data), "No fast horizontal scrolling sample"
    assert any(abs(r["end"]["y"] - r["start"]["y"]) > 100 for r in data)
    for _ in range(12):
        if sample()["corner"]:
            h.shot(str(out / "corner.png"))
            press("Up")
            press("Control_R")
            time.sleep(.6)
            h.shot(str(out / "after-corner.png"))
            assert not sample()["corner"] and not sample()["dirty"]
            break
        press("Down")
    # Leave with Esc, restart from the menu, then require fresh publications.
    for _ in range(6):
        press("Escape")
        if sample()["stats"]:
            break
    assert sample()["stats"]
    h.shot(str(out / "menu.png"))
    for _ in range(20):
        press("Control_R")
        time.sleep(.8)
        s = sample()
        if not s["stats"] and s["sprites"] and s["vbl"] > 40:
            time.sleep(.5)
            if sample()["frames"] > s["frames"]:
                h.shot(str(out / "reentry.png"))
                break
    else:
        raise RuntimeError(f"Could not restart Practice: {s}")
finally:
    h.close()
