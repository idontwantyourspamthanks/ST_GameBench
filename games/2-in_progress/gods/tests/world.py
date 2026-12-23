"""Level one, world one. Continue from the gallery with the treasure key."""
import time

from gallery import ascend, western_respawn
from inventory import EMPTY, SLOTS
from progression import shoot, switch
from visual_checkpoint import wait_for_region
from waypoints import align, capture_held, drive

FIELD = {"playfield": (96, 58, 640, 400)}
GOLD = [20] + EMPTY[1:]
# Reviewed 2x ST-low "WORLD ONE COMPLETED" heading, excluding the variable bonus.
TITLE = "7c58d4aec3db0f9b854612c8d976852c086622024ab2b6538d7d7354f365e9ae"


def position(route, label, x, tolerance=6):
    return align(route, label, "x", x, "left", "right", tolerance=tolerance, coast=4)


def gallery(route):
    # Draw the flying wave out before approaching the two adjacent switches.
    position(route, "gallery ambush", 360)
    shoot(route, 20)
    state = route.adapter.observe()
    if state["health"] > 24 or state["y"] != 608:
        route.until("western respawn with key", lambda s: western_respawn(s) and 19 in s["slots"])
        ascend(route, "gallery-return")
        shoot(route, 18)
    position(route, "middle switch", 224)
    switch(route, 0x1af62, [0x1b062, 0x1b06a])
    route.capture("gallery-cleared", FIELD)
    position(route, "west ladder", 36)
    climb(route, "treasure landing", 32, 500, 80)
    position(route, "treasure lock", 160)
    route.until("at lock", lambda s: s["y"] == 512 and 19 in s["slots"])
    switch(route, 0x1b01a, [])
    route.until("treasure key spent", lambda s: s["slots"] == EMPTY)
    route.capture("treasure-open", FIELD)


def climb(route, name, ladder, top, landing):
    with route.hold("up"):
        route.until(name + " ladder", lambda s: s["x"] == ladder and s["y"] <= top)
        drive(route, name, ["right"], lambda s: s["x"] >= landing, interval=0)
    shoot(route, 12)


def collect(route):
    position(route, "world key", 320)
    route.until("inside treasure room", lambda s: s["y"] == 528 and s["slots"] == EMPTY)
    with route.hold("crouch"):
        time.sleep(.65)
        route.tap("fire")
        route.until("gold pickup", lambda s: s["panel"] == 12 and s["slots"] == GOLD
                    and s["selected"] == 0)
        capture_held(route, "gold-key", SLOTS)
        route.tap("fire")
        route.until("empty slot selected", lambda s: s["panel"] == 12 and s["selected"] == 1)
        icons = capture_held(route, "gold-stored", SLOTS)
        route.require("visible gold key", icons["0"] != icons["2"] == icons["3"])
    route.until("gold retained", lambda s: s["panel"] == 65535 and s["slots"] == GOLD)


def return_to_exit(route):
    drive(route, "room step", ["left"], lambda s: s["x"] == 256)
    drive(route, "leave room", ["left", "up"], lambda s: s["x"] <= 228 and s["y"] == 512)
    position(route, "below ladder", 160)
    drive(route, "upper step", ["left", "up"], lambda s: s["x"] <= 136 and s["y"] == 496)
    position(route, "exit ladder", 96, 9)
    climb(route, "exit landing", 96, 418, 148)
    position(route, "exit lever", 220)
    route.until("gold at exit", lambda s: s["y"] == 416 and s["slots"] == GOLD)
    route.capture("exit-lock", FIELD)


def exit_world(route):
    switch(route, 0x1afe2, [])
    route.until("world key spent", lambda s: s["slots"] == EMPTY)
    drive(route, "cross exit", ["right"], lambda s: s["x"] == 304 and s["y"] == 416)
    time.sleep(.85)
    # STE fine scrolling shifts the entire heading horizontally in doubled pixels.
    wait_for_region(route, "world-one-completed", (240, 86, 360, 88), TITLE,
                    x_offsets=range(-24, 25, 2))
    drive(route, "world two control", ["right"],
          lambda s: 336 <= s["x"] <= 352 and s["y"] == 416 and s["mode"] == 0
          and 0 < s["health"] <= 24 and s["slots"] == EMPTY, timeout=25)
    time.sleep(.5)
    route.capture("world-two", FIELD)
    route.require("patch active in world two", route.adapter.h.peekl(0x84004) == 0x4744504f)


def finish_world(route):
    gallery(route)
    collect(route)
    return_to_exit(route)
    exit_world(route)
