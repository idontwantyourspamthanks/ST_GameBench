"""Run after tools/pmpatch.py. Verify text entry on a scratch Mega STE drive."""
from pathlib import Path
import subprocess
import sys
import tempfile
from time import sleep

from PIL import Image

GAME = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(GAME.parents[2] / "tools"))
from stharness import Hatari


def check(h):
    for _ in range(30):
        if h.peekl(0xB2FF8) == 0x504D4F4B:  # PMOK
            break
        h.keypress(57)
        sleep(.6)
    for _ in range(45):
        sleep(.6)
        path = h.shot()
        sleep(.2)
        with Image.open(path) as screen:
            r, g, b = screen.convert("RGB").getpixel((20, 80))
        if r < 25 and g > 70 and b < 50:
            break
        h.keypress(57)
    else:
        raise RuntimeError("Main menu did not appear")

    sleep(1)
    h.keypress(46)  # C
    sleep(2)

    def click(x, y):
        h.rel(-700, -500)
        sleep(.2)
        h.rel(x, y)
        sleep(.2)
        h.click()

    click(160, 180)  # Identity & Flag
    sleep(1)

    artifacts = []

    def move_off_field(name, box):
        # Move off the click point while GEMDOS is waiting for the first key.
        # The unused right end of the active text field must stay black.
        h.rel(140, 80)
        sleep(.3)
        path = h.shot(str(h.R / f"{name}.png"))
        sleep(.2)
        with Image.open(path) as screen:
            colors = screen.convert("RGB").crop(box).getcolors()
        if colors != [((box[2]-box[0]) * (box[3]-box[1]), (0, 0, 0))]:
            artifacts.append((name, colors))

    def edit(y, delete, keys):
        click(360, y)
        sleep(.5)
        if y == 90:
            move_off_field("cup", (332, 90, 398, 98))
        for key in [14] * delete + keys + [28]:
            h.keypress(key)
            sleep(.15)
        sleep(.6)
        h.shot()

    edit(60, 7, [31, 17, 23, 20, 44, 18, 19, 38, 30, 49, 32])
    edit(90, 6, [31, 17, 23, 31, 31, 57, 46, 22, 25])
    click(320, 360)  # Back
    sleep(1)
    click(160, 240)  # Clubs
    sleep(1)
    click(120, 80)  # Arsenal
    sleep(.5)
    move_off_field("club", (128, 80, 204, 86))
    h.keypress(28)
    sleep(.6)
    click(320, 360)
    sleep(1)
    if artifacts:
        raise AssertionError(artifacts)
    click(160, 360)  # Save
    slot = h.R / "C/FILES/LG_CST1.BIN"
    for _ in range(50):
        sleep(.2)
        if slot.exists() and slot.stat().st_size >= 0xB0:
            break
    data = slot.read_bytes()
    for offset, expected in [(0x90, b"switzerland"), (0x80, b"swiss cup")]:
        actual = data[offset:offset + 16].split(b"\0")[0]
        if actual != expected:
            raise AssertionError((expected, actual))
        print(actual)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        overlay = Path(tmp) / "FILES"
        overlay.mkdir()
        subprocess.run(["vasmm68k_mot", "-Fbin", "-m68000", "-quiet", "-o",
                        overlay / "PMEDIT.BIN", "patches/pmedit.s"], cwd=GAME, check=True)
        h = Hatari(GAME / "build/game", machine="megaste", memsize_kb=4096,
                   sound=True, overlay=overlay.parent, extra=["--borders", "no"])
        try:
            print(h.R)
            check(h)
        finally:
            h.close()
