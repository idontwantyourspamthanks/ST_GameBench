"""Bounded wait for a known visual state on any gameplay Route."""
import time


def wait_for_region(route, name, box, digest, *, timeout=4, interval=0.25, x_offsets=(0,)):
    """Match an exact RGB digest at one of the allowed positions in a single frame."""
    x, y, width, height = box
    regions = {str(dx): (x + dx, y, width, height) for dx in x_offsets}
    deadline = time.monotonic() + timeout
    attempt = 0
    while True:
        attempt += 1
        frame = f"{name}-{attempt}"
        actual = route.capture(frame, regions)
        match = next((dx for dx, value in actual.items() if value == digest), None)
        if match is not None or time.monotonic() >= deadline:
            route.require(name, match is not None, expected=digest, x_offset=match, frame=frame)
            return frame
        time.sleep(interval)
