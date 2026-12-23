"""Cold boot the floppy, play through both halves, record stalls and timing."""
import json
import os
from pathlib import Path
import re
import shutil
import sys
import time
from PIL import Image

sys.path.insert(0, str(Path(os.environ["GB_ROOT"]) / "tools"))
from stharness import Hatari

out = Path(os.environ["GB_OUT"])
build = Path(json.loads(os.environ["GB_DEPS"])["build"]) / "build"
ram = int(sys.argv[1])
mode = sys.argv[2] if len(sys.argv) > 2 else "off"
matches = int(sys.argv[3]) if len(sys.argv) > 3 else 1
pitch = os.getenv("KO2_TEST_PITCH")
if pitch is not None:
    assert ram == 1024 and pitch in ("0", "1", "2", "3")
    listing = (build.parent / "work/compact.lst").read_text()
    loaded_addr = int(re.search(r"^([0-9A-F]{8}) STE_LOADED_PITCH$", listing, re.M)[1], 16)
rate = 50 if ram == 1024 else 60
edition = "1MB" if ram == 1024 else "Enhanced"
disk = Path(shutil.copy(next(build.glob(f"KickOff2_{edition}_*.st")), out))
h = Hatari(build / "game", workdir=str(out / "match"), sound=True,
           files=["none"], autorun="", memsize_kb=ram,
           extra=["--harddrive", "none", "--gemdos-drive", "skip", "--disk-a", str(disk),
                  "--fast-boot", "no", "--fastfdc", "no", "--cpuclock", "8",
                  "--joy1", "keys", "--fast-forward", "yes"])


def shot(name):
    path = h.shot()
    # Hatari creates the PNG before it finishes writing the pixels.
    for attempt in range(10):
        try:
            with Image.open(path) as image:
                im = image.convert("RGB")
            break
        except OSError:
            if attempt == 9:
                raise
            time.sleep(.05)
    im.save(out / (name + ".png"))
    return im


def press(k="Control_R", duration=.12):
    h._xdo("keydown", k)
    time.sleep(duration)
    h._xdo("keyup", k)


def state():
    path = out / "match.bin"
    path.unlink(missing_ok=True)
    h.debug(f"savebin {path} $c8000 $120", .15)
    b = path.read_bytes()
    def word(i):
        return int.from_bytes(b[i:i+2], "big")
    return dict(ok=word(0x36), stats=word(0x50), vbl=word(0x44),
                frames=int.from_bytes(b[0x82:0x86], "big"), hz=word(0x70),
                walkout=word(0x6e),
                radar=word(0xbe)+word(0xfe), corner=bool(word(0x52) or word(0x54)), sprites=word(0x6c),
                x=word(0x68), y=word(0x6a), display=word(0x3c))


def yellow(im, x):
    r, g, b = im.getpixel((x, 260))
    return r > 185 and g > 165 and b < 80


def start():
    for _ in range(35):
        time.sleep(.6)
        im = shot("menu")
        if yellow(im, 110) or yellow(im, 300):
            break
        h.keypress(57)
    else:
        raise RuntimeError("No main menu")
    if not yellow(im, 300):
        press("Right", .035)
    time.sleep(.4)
    assert yellow(shot("single"), 300)
    for i in range(20):
        press()
        time.sleep(1)
        s = state()
        if s["ok"] == 1 and s["frames"] > 30 and not s["stats"]:
            return
        shot(f"setup-{i}")
    raise RuntimeError(f"Match start failed {s}")


def half(n):
    press()
    time.sleep(.6)
    for _ in range(4):
        if state()["hz"] == int(rate == 60):
            break
        h.keypress(35)
        time.sleep(.4)
    s = state()
    assert s["hz"] == int(rate == 60) and bool(h.peekw(0xff820a) & 0x200) == (rate == 50)
    if ram == 1024:
        # Both the native enable word and ring counts must be clear on
        # match entry. The second half may retain the player's selection.
        for _ in range(20):
            s = state()
            if not s["walkout"] and s["sprites"] and not s["stats"]:
                break
            time.sleep(.3)
        else:
            raise RuntimeError(f"No kickoff {s}")
        enabled = h.peekw(0x2769a)
        if n == 1 or hide:
            assert not enabled and not s["radar"], (enabled, s)
        if not hide and not enabled:
            h.keypress(32)  # D, once
            for _ in range(20):
                time.sleep(.3)
                s = state()
                if s["radar"]:
                    break
        assert bool(h.peekw(0x2769a)) != hide, s
    moving_frames = moving_ticks = radar_samples = 0
    still_ticks = 0
    shot(f"half-{n}")
    start_frames = s["frames"]
    start_vbl = s["vbl"]
    last_change = time.monotonic()
    deadline = last_change + 230
    with (out / f"half-{n}.jsonl").open("w") as log:
        for i in range(500):
            time.sleep(.45)
            t = state()
            log.write(json.dumps(t) + "\n")
            log.flush()
            if t["stats"]:
                time.sleep(1)
                if state()["stats"]:
                    shot(f"break-{n}")
                    frames = t["frames"] - start_frames
                    ticks = (t["vbl"] - start_vbl) & 0xffff
                    print("Half", n, "frames", frames, "VBLs", ticks,
                          "published fps", rate * frames / ticks, flush=True)
                    if ram == 1024:
                        print("Moving camera fps", rate * moving_frames / moving_ticks,
                              "VBLs", moving_ticks, "radar samples", radar_samples, flush=True)
                        assert moving_ticks > 1000 and bool(radar_samples) != hide
                    assert 8000 < frames < 24000
                    return
            # KO2 reads the keyboard synchronously when an injury needs
            # a replacement. $1e3d2 accepts only F4/F5 (scan $3e/$3f).
            if t["frames"] != s["frames"]:
                last_change = time.monotonic()
            elif not t["corner"] and time.monotonic() - last_change > 3:
                shot(f"waiting-{n}-{i}")
                print(h.debug("r", .2), flush=True)
                h.keypress(62 if i % 2 else 63)
            # A pending substitution still publishes frames. KO2 checks
            # -$4ee8(a4) at $1b650 before accepting Space to confirm.
            if (s["x"], s["y"]) == (t["x"], t["y"]) and not t["corner"]:
                still_ticks += (t["vbl"] - s["vbl"]) & 0xffff
                if still_ticks >= 3 * rate and h.peekw(0x235c2) in (11, 12):
                    shot(f"substitution-{n}-{i}")
                    h.keypress(57)
                    still_ticks = 0
            else:
                still_ticks = 0
            if time.monotonic() > min(deadline, last_change + 12):
                raise RuntimeError(f"Match stopped progressing {t}")
            assert t["display"] < (2 if ram == 1024 else 3) and t["sprites"] <= 32 and t["hz"] == int(rate == 60)
            if ram == 1024:
                radar_samples += bool(t["radar"])
                # Proxy for play, excluding static camera, walkout, modal
                # corners and stats. This cannot identify every stoppage.
                if (all(not (v["walkout"] or v["corner"] or v["stats"])
                        for v in (s, t))
                        and (s["x"], s["y"]) != (t["x"], t["y"])):
                    moving_frames += t["frames"] - s["frames"]
                    moving_ticks += (t["vbl"] - s["vbl"]) & 0xffff
            if t["corner"]:
                shot(f"corner-{n}")
            if t["corner"] or (i % 5 == 0 and t["frames"] - start_frames < 12500):
                press()
            if i % 20 == 0:
                shot(f"play-{n}-{i}")
            s = t
    raise RuntimeError("No end of half")


def play():
    if pitch is not None:
        # Select the condition just before kit loading. This exercises the
        # actual floppy loader and renderer, not the options menu.
        recipe = out / "condition.ini"
        recipe.write_text(f"w $235bd {pitch}\n")
        h.debug(f"b pc = $1afe6 :trace :once :file {recipe}", .2)
    start()
    if pitch is not None:
        actual = h.peekw(loaded_addr)
        print("Pitch expected", pitch, "loaded", actual, flush=True)
        assert actual == int(pitch)
    half(1)
    for _ in range(10):
        press()
        time.sleep(.7)
        if not state()["stats"]:
            break
    half(2)
    for _ in range(10):
        press()
        time.sleep(.8)
        im = shot("return")
        if yellow(im, 110) or yellow(im, 300):
            break
    else:
        raise RuntimeError("Menu did not return")
try:
    root = out
    for index in range(matches):
        hide = index % 2 == 0 if mode == "alternate" else mode == "off"
        if matches > 1:
            out = root / f"match-{index+1}"
            out.mkdir()
        print("Match", index+1, "radar", "off" if hide else "on", flush=True)
        play()
        print("Returned to menu", flush=True)
finally:
    h.close()
