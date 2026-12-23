"""Cold boot the test disk and check floppy/joystick coexistence in Practice."""
import json
import os
from pathlib import Path
import shutil
import sys
import time
from PIL import Image

sys.path.insert(0, str(Path(os.environ["GB_ROOT"]) / "tools"))
from stharness import Hatari

out = Path(os.environ["GB_OUT"])
build = Path(json.loads(os.environ["GB_DEPS"])["build"]) / "build"
machine = sys.argv[1]
edition = "1MB" if machine == "ste" else "Enhanced"
disk = Path(shutil.copy(next(build.glob(f"KickOff2_{edition}_*.st")), out))
mega = machine == "megaste"
h = Hatari(build / "game", workdir=str(out / "hatari"), files=["none"], autorun="",
           machine=machine, memsize_kb=4096 if mega else 1024, sound=True, trace_psg=True,
           extra=["--harddrive", "none", "--gemdos-drive", "skip", "--disk-a", str(disk),
                  "--fast-boot", "no", "--fastfdc", "no", "--cpuclock", "16" if mega else "8",
                  "--joy1", "keys", "--fast-forward", "yes"])


def pitch(name):
    with Image.open(h.shot()) as img:
        im = img.convert("RGB").crop((96, 60, 736, 460))
    im.save(out / name)
    return sum(n for n, (r, g, b) in im.getcolors(1 << 20)
               if g > max(r, b) + 40) > 160000


try:
    for i in range(35):
        time.sleep(1)
        if pitch("start.png") and h.peekl(0x231c8) == 1234:
            break
        if i < 6:
            h.keypress(57)
        else:
            h.key("Control_R", .15)
    else:
        raise RuntimeError("No green pitch")
    h.key("Right", .65)
    assert pitch("moving.png")
    assert (out / "start.png").read_bytes() != (out / "moving.png").read_bytes()
    assert h.peekw(0x202ac) == 0x4e75
    if machine == "st":
        assert h.peekw(0x1c1d0) != 0x4ef9
    else:
        assert h.peekw(0xc8036) == 1
        assert h.peekl(0x6c6a) == (0x300100 if mega else 0x81000)
finally:
    h.close()
assert h.psg_check().ok
trace = h.psg_kept.read_text()
assert "fdc type II read sector" in trace and "verify track failed" not in trace
