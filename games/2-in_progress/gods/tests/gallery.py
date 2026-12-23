"""Continue a retained-key run from the western checkpoint into the upper gallery."""
import time

from waypoints import align, drive


def western_respawn(state):
    return (state["x"], state["y"]) == (160, 784) and 0 < state["health"] <= 24


def ascend(route, frame="gallery"):
    for attempt in range(2):
        state = cross_and_climb(route)
        if not western_respawn(state):
            break
        route.require("retry third ladder with key", attempt == 0 and 19 in state["slots"],
                      state=state)
    drive(route, "upper gallery", ["up", "left"], lambda s: s["x"] <= 424)
    time.sleep(.6)
    state = route.adapter.observe()
    route.require("treasure key in gallery", state["y"] == 608 and 19 in state["slots"], state=state)
    route.capture(frame, {"playfield": (96, 58, 640, 400)})


def cross_and_climb(route):
    drive(route, "western checkpoint", ["left"], lambda s: s["x"] <= 166)
    drive(route, "west ledge", ["left", "up"], lambda s: s["x"] <= 132 and s["y"] <= 752)
    time.sleep(.9)
    align(route, "step edge", "x", 128, "left", "right", tolerance=6, coast=4)
    with route.hold("right"):
        route.tap("up", 1.34)
        route.until("running jump takeoff", lambda s: s["x"] >= 336 and s["y"] == 720,
                    interval=0)
        with route.hold("up"):
            route.until("east ledge", lambda s: s["x"] >= 408 and s["y"] == 688)
            route.until("ladder lip", lambda s: s["x"] >= 460, interval=0)
    return drive(route, "third ladder", ["up"],
                 lambda s: (s["x"], s["y"]) == (480, 610) or western_respawn(s))
