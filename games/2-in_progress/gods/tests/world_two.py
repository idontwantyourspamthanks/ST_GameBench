"""First trapdoor in World Two, starting at the previous world's exit."""
import time

from checkpoints import attempt_section
from inventory import EMPTY, SLOTS
from progression import shoot, switch
from waypoints import capture_held, drive
from world import FIELD, position

SILVER = [65535, 127, 65535, 65535]


def alive(s):
    return 0 < s["health"] <= 24 and s["lives"] != 65535


def reset(start, end):
    return ((end["x"], end["y"]) == (320, 416) and alive(end)
            and end["lives"] + 1 == start["lives"]
            and end["slots"] == start["slots"] == EMPTY)


def west(route):
    position(route, "balcony ladder", 352, 8)
    drive(route, "open air", ["up"], lambda s: (s["x"], s["y"]) == (352, 320))
    with route.hold("left"):
        route.tap("up", 1.4)
    shoot(route, 12)
    drive(route, "west edge", ["left"],
          lambda s: s["x"] <= 168 or not alive(s) or s["y"] == 416, interval=0)
    time.sleep(.4)
    state = route.adapter.observe()
    if alive(state) and state["y"] == 256:
        route.tap("right", .2)
        shoot(route, 12)
    ledge = route.until("ledge or respawn", lambda s: alive(s) and s["y"] in (256, 416))
    if ledge["y"] == 416:
        return ledge
    drive(route, "lower balcony", ["left"], lambda s: s["x"] <= 80 and s["y"] == 320,
          interval=0)
    route.tap("right", .22)
    shoot(route, 20)
    # The second wave can force a reset even after a successful landing.
    return route.until("balcony or respawn", lambda s: alive(s) and s["y"] in (320, 416))


def collect(route):
    position(route, "silver key", 60, 6)
    route.until("empty hands before silver key", lambda s: s["slots"] == EMPTY and alive(s))
    route.capture("silver-ground", FIELD)
    with route.hold("crouch"):
        time.sleep(.65)
        route.tap("fire")
        route.until("silver pickup", lambda s: s["panel"] == 12 and s["slots"] == SILVER
                    and s["selected"] == 1)
        route.tap("fire")
        route.until("silver deselected", lambda s: s["panel"] == 12 and s["selected"] == 2)
        icons = capture_held(route, "silver-stored", SLOTS)
        route.require("visible silver key", icons["1"] != icons["0"] == icons["3"])
    route.until("silver retained", lambda s: s["panel"] == 65535 and s["slots"] == SILVER)


def advance(route, name, target):
    drive(route, name, ["right"], lambda s: s["x"] >= target, pulse="fire", timeout=16)
    shoot(route, 10)


def cross(route):
    # The second wave attacks from behind. Run past its spawn and turn.
    before = route.adapter.observe()
    position(route, "under the arch", 240, 8)
    route.tap("left", .18)
    shoot(route, 14)
    state = route.until("arch or restart", lambda s: alive(s) and s["slots"] == SILVER
                        and s["y"] in (320, 416))
    if state["y"] == 416:
        route.require("arch respawn with silver", state["x"] == 320 and
                      state["lives"] + 1 == before["lives"], state=state)
        position(route, "return ladder", 352, 8)
        drive(route, "return to balcony", ["up"], lambda s: s["y"] == 320)
        drive(route, "jump east", ["right", "up"], lambda s: s["x"] >= 376)
    else:
        drive(route, "arch step", ["right", "up"], lambda s: s["x"] >= 272 and s["y"] <= 290)
    drive(route, "lower corridor", ["right"], lambda s: s["x"] >= 376 and s["y"] == 352)
    shoot(route, 16)
    advance(route, "spike approach", 580)
    with route.hold("right"):
        route.until("spike takeoff", lambda s: s["x"] >= 636, interval=0)
        route.tap("up", 1.4)
    position(route, "trapdoor lock", 824, 8)
    route.until("silver at trapdoor", lambda s: s["y"] == 352 and s["slots"] == SILVER and alive(s))
    route.capture("trapdoor-closed", FIELD)


def descend(route):
    switch(route, 0x1afc2, [])
    route.until("silver spent", lambda s: s["slots"] == EMPTY)
    route.capture("trapdoor-open", FIELD)
    drive(route, "through trapdoor", ["left"], lambda s: s["x"] == 768 and s["y"] > 352)
    route.until("below trapdoor", lambda s: s["x"] == 768 and s["y"] == 448
                and s["slots"] == EMPTY and s["mode"] == 0 and alive(s))
    time.sleep(.5)
    route.capture("below-trapdoor", FIELD)
    route.require("patch active below trapdoor", route.adapter.h.peekl(0x84004) == 0x4744504f)


def explore(route):
    attempt_section(route, "west balcony", west, lambda s: s["y"] == 320 and alive(s)
                    and s["slots"] == EMPTY, reset)
    collect(route)
    cross(route)
    descend(route)
