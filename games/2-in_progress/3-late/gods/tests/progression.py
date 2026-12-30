"""Gods first world. Only joystick actions change the game."""
import time

from gameplay import Route
from inventory import EMPTY, GodsControls, SLOTS
from waypoints import align, capture_held, drive
from gallery import ascend


class Player(GodsControls):
    def __init__(self, h):
        super().__init__(h)
        self.buttons.update(left="Left", right="Right", up="Up")

    def observe(self):
        # One coherent sample for position, life count and the hand inventory.
        data = self.read(0x35e, 0x1a0, wait=0.075)

        def word(address):
            i = address - 0x35e
            return int.from_bytes(data[i:i+2], "big")

        return dict(x=word(0x35e), y=word(0x360), lives=word(0x3a2), mode=word(0x4fa),
                    health=word(0x394), panel=word(0x43e), selected=word(0x44a),
                    slots=[word(0x48a + 2*i) for i in range(4)])


def shoot(route, count):
    for _ in range(count):
        route.tap("fire", 0.105)
        time.sleep(0.115)


def approach(route):
    drive(route, "collect knife", ["right"], lambda s: s["x"] == 288, timeout=10)
    align(route, "first ladder", "x", 224, "left", "right", tolerance=12, coast=12)
    drive(route, "first ascent", ["up"], lambda s: s["y"] == 866)
    shoot(route, 9)
    with route.hold("right"):
        route.tap("up", 1.25)
        route.until("cross upper ledge", lambda s: s["x"] >= 380, interval=0)
    route.until("lower corridor", lambda s: s["y"] == 944 and s["x"] >= 380)
    shoot(route, 9)


def switch(route, lever, spikes):
    pad = route.adapter

    def read(addr):
        return int.from_bytes(pad.read(addr, 2, wait=.12), "big")

    route.require("lever available", read(lever + 4) in (24, 25), lever=lever)
    if read(lever + 4) == 24:
        with route.hold("up"):
            time.sleep(.3)
            route.tap("fire")
        time.sleep(.55)
    route.require("lever turned", read(lever + 4) == 25, lever=lever)
    for spike in spikes:
        route.require("spike disabled", read(spike + 4) == 65535, spike=spike)


def key_route(h, out):
    route = Route(Player(h), out)
    route.until("level one", lambda s: (s["x"], s["y"]) == (64, 944),
                nudge="fire", timeout=42, interval=.6)
    approach(route)
    route.capture("first-lever", {"playfield": (96, 58, 640, 400)})
    align(route, "first lever", "x", 406, "left", "right", tolerance=9, coast=6)
    switch(route, 0x1af8a, [0x1b072, 0x1b07a])
    align(route, "second ladder", "x", 512, "left", "right", tolerance=12, coast=9)
    drive(route, "second ascent", ["up"], lambda s: s["y"] == 800)
    route.tap("crouch", .27)
    with route.hold("left"):
        shoot(route, 10)
    route.tap("up", .6)
    drive(route, "middle platform", ["left", "up"], lambda s: s["x"] <= 400 and s["y"] <= 784, timeout=9)
    drive(route, "west wall", ["left"], lambda s: s["x"] <= 168, timeout=10)
    west(route)
    route.capture("second-lever", {"playfield": (96, 58, 640, 400)})
    switch(route, 0x1afd2, [0x1b0aa])
    drive(route, "treasure platform", ["left", "up"], lambda s: s["x"] <= 108 and s["y"] <= 704)
    drive(route, "treasure key", ["left"], lambda s: s["x"] == 32 and s["y"] == 704)
    retain(route)
    ascend(route)
    route.require("patch remains active", h.peekl(0x84004) == 0x4744504f)
    return route


def retain(route):
    expected = EMPTY[:3] + [19]
    before = route.adapter.observe()
    route.require("empty hands at key", before["slots"] == EMPTY, state=before)
    route.capture("treasure", {"playfield": (96, 58, 640, 400)})
    with route.hold("crouch"):
        time.sleep(.65)
        route.tap("fire")
        route.until("picked up", lambda s: s["panel"] == 12 and s["slots"] == expected)
        capture_held(route, "picked-up", SLOTS)
        route.tap("fire")
        route.until("select empty", lambda s: s["panel"] == 12 and s["selected"] == 0)
        stored = capture_held(route, "stored", SLOTS)
        route.require("visible key in fourth slot", stored["3"] != stored["1"] == stored["2"])
    route.until("kept", lambda s: s["panel"] == 65535 and s["slots"] == expected)
    drive(route, "walk away", ["right"], lambda s: s["x"] >= 100, interval=0)
    drive(route, "scroll", ["right", "up"], lambda s: s["x"] >= 206)
    time.sleep(.4)
    route.require("camera moved away from key", route.adapter.h.peekw(0x4d6) >= 40)
    time.sleep(.55)
    with route.hold("crouch"):
        time.sleep(.65)
        route.tap("fire")
        route.until("retained", lambda s: s["panel"] == 12 and s["slots"] == expected)
        capture_held(route, "retained", SLOTS)
        route.compare("stored", "retained")
    route.until("closed", lambda s: s["panel"] == 65535 and s["slots"] == expected)


def west(route):
    # The game checkpoints at the wall (160, 784). A missed jump or a
    # collision can put us back there. Approach again after the respawn.
    for attempt in range(5):
        state = route.adapter.observe()
        route.record("attempt", number=attempt + 1, state=state)
        if state["health"] > 24:
            state = route.until("respawn", lambda s: 0 < s["health"] <= 24)
        if state["y"] == 784:
            if state["x"] > 170:
                drive(route, "retry wall", ["left"], lambda s: s["x"] <= 168)
            shoot(route, 12)
            drive(route, "west step", ["left", "up"],
                  lambda s: s["x"] <= 132 and s["y"] <= 752 or s["health"] > 24)
            shoot(route, 10)
        state = route.adapter.observe()
        if state["health"] > 24 or state["y"] >= 780:
            continue
        if state["y"] > 720:
            align(route, "takeoff", "x", 128, "left", "right", tolerance=6, coast=4)
            drive(route, "return jump", ["right", "up"],
                  lambda s: s["x"] >= 178 or s["health"] > 24)
            time.sleep(.8)
            route.tap("left", .22)
            shoot(route, 10)
        state = route.adapter.observe()
        if state["y"] == 720 and state["health"] <= 24:
            align(route, "second lever", "x", 188, "left", "right", tolerance=7, coast=6)
            return
    raise RuntimeError("West platform attempts exhausted")
