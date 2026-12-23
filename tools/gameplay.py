"""State-driven gameplay checks. Only the adapter knows about the emulator."""
from contextlib import contextmanager
from hashlib import sha256
import json
import re
import time


class Route:
    """An adapter provides observe(), press(button), release(button), screenshot()."""

    def __init__(self, adapter, out):
        self.adapter = adapter
        self.out = out
        self.started = time.monotonic()
        self.frames = {}

    def record(self, event, **data):
        row = dict(seconds=round(time.monotonic() - self.started, 3), event=event, **data)
        with (self.out / "route.jsonl").open("a") as stream:
            print(json.dumps(row), file=stream)

    def require(self, label, condition, **details):
        self.record("check", label=label, passed=bool(condition), **details)
        if not condition:
            raise AssertionError(f"{label}: {details}")

    @contextmanager
    def hold(self, button):
        self.record("press", button=button)
        try:
            self.adapter.press(button)
            yield
        finally:
            self.adapter.release(button)
            self.record("release", button=button)

    def tap(self, button, seconds=0.22):
        with self.hold(button):
            time.sleep(seconds)

    def until(self, label, predicate, *, timeout=6, nudge=None, interval=0.08):
        """Wait for a checkpoint, optionally nudging through intervening menus."""
        end = time.monotonic() + timeout
        while True:
            state = self.adapter.observe()
            self.record("sample", label=label, state=state)
            if predicate(state):
                self.record("checkpoint", label=label, state=state)
                print(label, state)
                return state
            if time.monotonic() >= end:
                self.record("timeout", label=label, state=state)
                raise TimeoutError(f"{label}: {state}")
            if nudge:
                self.tap(nudge)
            time.sleep(interval)

    def capture(self, name, boxes):
        """Save one frame and fingerprint named RGB regions in screenshot pixels."""
        if not re.fullmatch(r"[a-z0-9_-]+", name) or name in self.frames or not boxes:
            raise ValueError(f"invalid capture: {name}")
        image = self.adapter.screenshot().convert("RGB")
        image.save(self.out / f"{name}.png")
        regions = {}
        for key, (x, y, w, h) in boxes.items():
            if not (0 <= x < x+w <= image.width and 0 <= y < y+h <= image.height):
                raise ValueError(f"{key} outside {image.size}")
            crop = image.crop((x, y, x+w, y+h))
            regions[key] = sha256(f"{w}x{h}:".encode() + crop.tobytes()).hexdigest()
        self.frames[name] = regions
        self.record("frame", name=name, boxes=boxes, regions=regions)
        return regions

    def compare(self, before, after):
        a, b = self.frames[before], self.frames[after]
        changed = sorted(k for k in a.keys() | b.keys() if a.get(k) != b.get(k))
        self.require(f"{before} matches {after}", not changed, changed=changed)


class HatariControls:
    """Use the private X display managed by stharness, including for chords."""

    def __init__(self, harness, buttons):
        self.h = harness
        self.buttons = buttons

    def press(self, button):
        self.h._xdo("keydown", "--window", self.h.win, self.buttons[button]).check_returncode()

    def release(self, button):
        self.h._xdo("keyup", "--window", self.h.win, self.buttons[button]).check_returncode()

    def screenshot(self):
        from PIL import Image
        path = self.h.shot()
        # Hatari creates the file before the final PNG scanline is written.
        for attempt in range(20):
            try:
                with Image.open(path) as image:
                    return image.convert("RGB")
            except OSError:
                if attempt == 19:
                    raise
                time.sleep(0.05)

    def read(self, start, size, wait=0.2):
        """Read one coherent state sample in a single Hatari debugger command."""
        text = self.h.debug(f"m ${start:x} {size}", wait)
        data = bytearray()
        for line in text.splitlines():
            if re.match(r"^[0-9a-fA-F]{8}: ", line) and int(line[:8], 16) == start + len(data):
                data.extend(bytes.fromhex(line[10:57]))
        if len(data) != size:
            raise RuntimeError(f"short debugger read at {start:#x}: {len(data)}/{size}")
        return data
