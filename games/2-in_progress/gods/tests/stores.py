"""Level one, World Two. Continue below the trapdoor using player input."""
import time

from checkpoints import attempt_section
from inventory import EMPTY, SLOTS
from progression import shoot, switch
from visual_checkpoint import wait_for_region
from waypoints import capture_held, drive
from world import FIELD, position
from world_two import alive

VASE = [65535, 65535, 76, 65535]
BOTH = VASE[:3] + [128]
KEY = [20] + EMPTY[1:]
POT = [99] + EMPTY[1:]
POT_KEY = [99, 20] + EMPTY[2:]
# Reviewed WORLD TWO COMPLETED heading, excluding score and bonus.
TITLE = "b0ea53c1ece6bb5fb98247fea8c83e31743df7e23f4c0c6bf351753c8c2dbed8"


def take(route, name, slot, before, after, *alternatives):
    route.until(name + " available", lambda s: alive(s) and s["slots"] == before
                and s["selected"] == slot)
    with route.hold("crouch"):
        time.sleep(.7)
        route.tap("fire")
        found = route.until(name + " picked up", lambda s: s["panel"] == 12
                            and s["slots"] in (after, *alternatives))["slots"]
        route.tap("fire")
        route.until(name + " stowed", lambda s: s["panel"] == 12
                    and s["selected"] == (slot + 1) % 4)
        capture_held(route, name, SLOTS)
    route.until(name + " retained", lambda s: s["panel"] == 65535 and s["slots"] == found)
    return found


def teleport(route):
    position(route, "lower ladder", 800, 8)
    drive(route, "lower landing", ["crouch"], lambda s: s["y"] == 592)
    drive(route, "guards", ["right"], lambda s: s["x"] >= 896, interval=0)
    shoot(route, 34)
    route.until("guards passed", lambda s: alive(s) and s["y"] == 624)
    position(route, "shaft lip", 1068, 8)
    drive(route, "jump shaft", ["right", "up"], lambda s: s["x"] >= 1148)
    route.until("east lever", lambda s: s["y"] == 624)
    switch(route, 0x1af82, [])
    drive(route, "back across shaft", ["left", "up"], lambda s: s["x"] <= 1072)
    time.sleep(.5)
    position(route, "west lever", 988)
    switch(route, 0x1afda, [])
    route.capture("teleporter", FIELD)
    drive(route, "vase alcove", ["right"], lambda s: s["x"] < 850 and s["y"] == 704)
    drive(route, "alcove wall", ["left"], lambda s: s["x"] == 768)
    take(route, "vase", 2, EMPTY, VASE)
    drive(route, "back to shaft", ["right"], lambda s: s["x"] >= 1024 and s["y"] == 624)


def drop(route):
    drive(route, "down shaft", ["right"], lambda s: s["x"] >= 1120, interval=0)
    route.until("room key landing", lambda s: s["y"] == 720 and alive(s))


def descend(route):
    position(route, "statue ladder", 912, 8)
    drive(route, "past statues", ["crouch"], lambda s: s["y"] == 944, timeout=10)
    route.tap("right", .5)
    shoot(route, 26)
    route.until("safe below statues", lambda s: alive(s) and s["y"] == 944)


def stores(route):
    position(route, "room lock", 984)
    switch(route, 0x1b03a, [])
    route.until("room key spent", lambda s: s["slots"] == VASE)
    position(route, "stores entrance", 944)
    route.tap("up", .75)
    route.until("inside stores", lambda s: s["x"] == 3856 and s["slots"] == VASE)
    route.capture("stores", FIELD)
    position(route, "vase lock", 3904)
    switch(route, 0x1b002, [])
    # Two pickups overlap at the far wall. Wait for the key to settle.
    drive(route, "stores wall", ["right"], lambda s: s["x"] == 4000)
    route.until("vase delivered", lambda s: s["slots"] == EMPTY)
    time.sleep(1.5)
    carried = take(route, "stores-pickup", 0, EMPTY, KEY, POT)
    if carried == POT:
        carried = take(route, "second-world-key", 1, POT, POT_KEY)
    drive(route, "stores step", ["left"], lambda s: s["x"] <= 3904)
    with route.hold("left"):
        route.tap("up", 1.15)
    time.sleep(.65)
    position(route, "stores door", 3856, 8)
    route.tap("up", .7)
    route.until("outside with key", lambda s: s["x"] == 944 and s["y"] == 944
                and s["slots"] == carried and alive(s))
    route.capture("stores-cleared", FIELD)


def restarted(s):
    return (s["x"], s["y"]) == (1056, 624) and 19 <= s["health"] <= 24 and alive(s)


def retryable(start, end):
    # The jump can award a spare life immediately before a fatal hit.
    return restarted(end) and start["slots"] == end["slots"] in (KEY, POT_KEY)


def wait_for_bonus(route):
    # World Two trigger 91 checks elapsed time (condition 9, parameter 48)
    # and spare lives before placing item 42 over the final ambush.
    threshold = 48 * 5 * 50
    deadline = time.monotonic() + 270
    while True:
        ticks = int.from_bytes(route.adapter.read(0xf8c, 4), "big")
        route.record("sample", label="help bonus clock", ticks=ticks)
        if ticks >= threshold + 50:
            return
        route.require("help bonus clock advancing", time.monotonic() < deadline, ticks=ticks)
        time.sleep(min(5, (threshold + 50 - ticks) / 50))


def gauntlet(route):
    returning = restarted(route.adapter.observe())
    if returning:
        drop(route)
        descend(route)
    position(route, "exit step", 1120)
    with route.hold("right"):
        route.tap("up", 1.52)
    time.sleep(.65)
    position(route, "exit jump", 1248, 8)
    ready = route.until("takeoff with key", lambda s: s["y"] == 944
                        and s["slots"] in (KEY, POT_KEY) and alive(s))
    if not returning and ready["lives"] == 0:
        wait_for_bonus(route)
    with route.hold("right"):
        route.tap("up", 1.45)
    state = route.until("ambush or restart", lambda s: restarted(s) or
                        (s["x"] >= 1300 and s["y"] == 944 and alive(s)))
    if not restarted(state):
        route.tap("left", .2)
        shoot(route, 20)
        state = route.until("ambush resolved", lambda s: alive(s) and s["y"] in (624, 944))
    return state


def exit_world(route):
    position(route, "second exit lock", 1344)
    at_lock = route.until("world key at lock", lambda s: s["slots"] in (KEY, POT_KEY)
                          and alive(s) and s["y"] == 944)
    remaining = POT if at_lock["slots"] == POT_KEY else EMPTY
    switch(route, 0x1afaa, [])
    route.until("second world key spent", lambda s: s["slots"] == remaining)
    drive(route, "second exit", ["right"], lambda s: s["x"] == 1424 and s["y"] == 944)
    time.sleep(.85)
    wait_for_region(route, "world-two-completed", (240, 86, 360, 88), TITLE,
                    x_offsets=range(-24, 25, 2))
    drive(route, "world three", ["right"],
          lambda s: 1440 <= s["x"] <= 1456 and s["y"] == 944
          and s["slots"] == EMPTY and alive(s) and s["mode"] == 0, timeout=30)
    route.capture("world-three", FIELD)
    route.require("patch active in world three", route.adapter.h.peekl(0x84004) == 0x4744504f)


def finish_two(route):
    teleport(route)
    drop(route)
    position(route, "room key", 1064, 8)
    take(route, "room-key", 3, VASE, BOTH)
    descend(route)
    stores(route)
    finish_exit(route)


def finish_exit(route):
    attempt_section(route, "exit ambush", gauntlet,
                    lambda s: s["x"] >= 1280 and s["y"] == 944 and alive(s)
                    and s["slots"] in (KEY, POT_KEY), retryable)
    exit_world(route)
