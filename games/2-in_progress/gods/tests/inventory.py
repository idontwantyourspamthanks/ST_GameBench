"""Level one, first corridor. Replay with ./gb autopilot gods from the root."""
import re
import time

from gameplay import HatariControls, Route

# ste_scroll.s, fully opened HUD. Hatari ST low resolution has a 2x scale.
SLOTS = {str(i): (96 + 2 * (96 + 32*i), 58 + 2*159, 48, 48) for i in range(4)}
EMPTY = [65535] * 4


class GodsControls(HatariControls):
    def __init__(self, h):
        super().__init__(h, {"walk": "Right", "crouch": "Down", "fire": "Control_R"})

    def observe(self):
        data = self.read(0x35e, 0x1a0)

        def word(address):
            offset = address - 0x35e
            return int.from_bytes(data[offset:offset+2], "big")

        return dict(x=word(0x35e), y=word(0x360), camera=word(0x4d6), mode=word(0x4fa),
                    panel=word(0x43e), selected=word(0x44a), pickup=word(0x430),
                    value=(word(0x37a) << 16) | word(0x37c),
                    slots=[word(0x48a + 2*i) for i in range(4)])


def panel(route, name, cycle=False):
    with route.hold("crouch"):
        time.sleep(0.65)
        route.tap("fire")
        opened = route.until(name, lambda s: s["panel"] == 12 and s["mode"] == 0)
        route.require("four empty slots, fourth selected",
                      opened["slots"] == EMPTY and opened["selected"] == 3, state=opened)
        slots = route.capture(name, SLOTS)
        route.require("only fourth slot highlighted", slots["0"] == slots["1"] == slots["2"]
                      and slots["3"] != slots["0"])
        time.sleep(0.18)
        route.capture(name + "-held", SLOTS)
        route.compare(name, name + "-held")
        if cycle:
            route.tap("fire")
            route.until("selection wrapped", lambda s: s["panel"] == 12 and s["selected"] == 0)
            changed = route.capture("wrapped", SLOTS)
            route.require("highlight moved from fourth to first",
                          changed == {"0": slots["3"], **dict.fromkeys("123", slots["0"])})
    route.until(name + " closed", lambda s: s["panel"] == 65535)
    return opened


def inventory(h, out):
    route = Route(GodsControls(h), out)
    route.until("level one", lambda s: (s["x"], s["y"], s["camera"], s["mode"]) == (64, 944, 0, 0),
                nudge="fire", timeout=42, interval=0.6)
    # Walk clear of the entrance, where Down interacts with the door.
    with route.hold("walk"):
        route.until("clear of door", lambda s: s["x"] >= 88)
    time.sleep(0.45)
    before = panel(route, "before")
    # Sample $430 inside each handler. $4a4a clears ordinary items. The
    # weapon path clears at $4bc2 and normalizes its ID before $4bd4.
    commands = h.R / "pickup.ini"
    commands.write_text("m $430 2\n")
    offset = h.logpath.stat().st_size
    for pc in ("4a4a", "4bd4"):
        h.debug(f"b pc = ${pc} :trace :file {commands}", 0.25)
    with route.hold("walk"):
        route.until("end of corridor", lambda s: s["x"] == 288, timeout=10)
    # This route owns a fresh emulator with no other breakpoints.
    h.debug("b all", 0.25)
    with h.logpath.open("rb") as log:
        log.seek(offset)
        hits = re.findall(rb"^00000430: ([0-9a-fA-F]{2} [0-9a-fA-F]{2}) ", log.read(), re.M)
    pickups = [int.from_bytes(bytes.fromhex(hit.decode()), "big") for hit in hits]
    route.record("pickups", ids=pickups)
    after = panel(route, "after", cycle=True)
    route.require("camera scrolled", after["camera"] - before["camera"] >= 100)
    route.require("question mark followed by weapon pickup",
                  69 in pickups and 0 in pickups[pickups.index(69)+1:], observed=pickups)
    route.compare("before", "after")
    route.require("patch still active", h.peekl(0x84004) == 0x4744504f)
