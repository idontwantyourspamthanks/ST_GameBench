"""ACSI cold boot to live input, using only simulated player controls."""
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import time

sys.path.insert(0, str(Path.cwd() / "tools"))
from gods import Gods

out = Path(os.environ["GB_OUT"])
game = Path(json.loads(os.environ["GB_DEPS"])["build"]) / "game"
memory = int(sys.argv[1])
SUCCESS = int.from_bytes(b"GDPO", "big")
FAILURE = int.from_bytes(b"GDPF", "big")


def boot(h):
    deadline = time.monotonic() + 105
    while time.monotonic() < deadline:
        marker = h.peekl(0x84004)
        print(f"patch={marker:08x}")
        if marker == SUCCESS:
            break
        if marker == FAILURE or "Pterm(-1)" in h.logpath.read_text():
            raise RuntimeError("stage 2 rejected patches or loader terminated")
        h.keypress(57)
        h.key("Control_R", hold=0.45)
        time.sleep(0.7)
    else:
        raise RuntimeError("did not reach GDPO")


def movement(h):
    for attempt in range(16):
        x = h.peekw(0x35e)
        h.shot()
        h.key("Right", hold=0.75)
        right = h.peekw(0x35e)
        print(f"hero X {x} -> {right}")
        if 0 < x < right < 4096:
            h.key("Left", hold=0.75)
            left = h.peekw(0x35e)
            print(f"hero X after left {left}")
            if 0 < left < right and h.peekl(0x84004) == SUCCESS:
                h.shot()
                (out / "movement.json").write_text(json.dumps(dict(x=x, right=right, left=left)))
                return
        h.key("Control_R", hold=0.45)
    raise RuntimeError("no bidirectional movement in gameplay")


with tempfile.TemporaryDirectory() as tmp:
    h = Gods(game=game, workdir=tmp, memsize_kb=memory, sound=True,
             extra=["--harddrive", "none", "--trace", "gemdos"])
    try:
        boot(h)
        if len(sys.argv) == 2:
            movement(h)
        elif sys.argv[2] == "inventory":
            from inventory import inventory
            inventory(h, out)
        elif sys.argv[2] in ("key", "world", "world-two", "stores"):
            from progression import key_route
            route = key_route(h, out)
            if sys.argv[2] != "key":
                from world import finish_world
                finish_world(route)
            if sys.argv[2] in ("world-two", "stores"):
                from world_two import explore
                explore(route)
            if sys.argv[2] == "stores":
                from stores import finish_two
                finish_two(route)
        else:
            raise ValueError(f"Unknown route {sys.argv[2]}")
    finally:
        try:
            h.shot()
        finally:
            h.close()
            shutil.copy(h.logpath, out / "hatari.log")
            shutil.copytree(h.R / "shots", out / "shots")
