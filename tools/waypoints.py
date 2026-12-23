"""Feedback controls for Route adapters with numeric position fields."""
from contextlib import ExitStack
import time


def drive(route, label, buttons, reached, *, timeout=8, pulse=None, interval=0.05):
    """Hold a chord until a state predicate passes, optionally repeating an action."""
    with ExitStack() as keys:
        for button in buttons:
            keys.enter_context(route.hold(button))
        return route.until(label, reached, timeout=timeout, interval=interval, nudge=pulse)


def align(route, label, field, target, negative, positive, *, tolerance, coast=0,
          settle=0.25, attempts=3, timeout=8):
    """Approach from either side, release early and check the actual stopping point."""
    if tolerance < 0 or not 0 <= coast <= tolerance or attempts < 1:
        raise ValueError("invalid alignment parameters")
    for attempt in range(attempts):
        state = route.adapter.observe()
        delta = target - state[field]
        if abs(delta) <= tolerance:
            break
        sign = 1 if delta > 0 else -1
        button = positive if sign == 1 else negative
        drive(route, f"{label} approach {attempt+1}", [button],
              lambda s: sign * (target - s[field]) <= coast, timeout=timeout, interval=0)
        time.sleep(settle)
    state = route.adapter.observe()
    route.require(label, abs(target - state[field]) <= tolerance, state=state,
                  field=field, target=target, tolerance=tolerance)
    return state


def capture_held(route, name, regions, *, settle=0.4, interval=0.25):
    """Allow a buffered display to present, then require two matching frames."""
    time.sleep(settle)
    first = route.capture(name, regions)
    time.sleep(interval)
    route.capture(name + "-held", regions)
    route.compare(name, name + "-held")
    return first
