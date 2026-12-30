#!/usr/bin/env python3
"""Hatari harness subclass for The 3D Construction Kit v1.20 (Freescape II)."""
from __future__ import annotations

import sys
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = GAME_DIR.parent.parent.parent.parent
if str(BENCH_DIR / "tools") not in sys.path:
    sys.path.insert(0, str(BENCH_DIR / "tools"))

from stharness import Hatari  # noqa: E402

# Runtime addresses on 1 MB STE TOS 1.62 (basepage $12476, TEXT base $12576)
BASEPAGE_1MB = 0x12476
TEXT_BASE_1MB = 0x12576

# Engine / UI variables (offsets relative to TEXT_BASE)
OFF_MOUSE_X = 0x2168E  # $33c04 at 1 MB STE
OFF_MOUSE_Y = 0x21690  # $33c06 at 1 MB STE
OFF_CAM_X = 0x22262    # $347d8 at 1 MB STE
OFF_CAM_Y = 0x22266    # $347dc at 1 MB STE
OFF_CAM_Z = 0x2226A    # $347e0 at 1 MB STE
OFF_CAM_PITCH = 0x2226E  # $347e4 at 1 MB STE (0..359 deg)
OFF_CAM_YAW = 0x22272    # $347e8 at 1 MB STE (0..359 deg)

# Screen buffers allocated right after Mshrink ($4c0d2): $4c100 / $53f00 ($7e00 apart)
# High byte at $ff8201 toggles $04 <-> $05 on every flip.
FLIP_REG = "($ff8201).b"


class KitHatari(Hatari):
    """Convenience wrapper for driving 3DKIT.PRG in Hatari."""

    def __init__(self, snapshot: str | None = None, memsize_kb: int = 1024,
                 text_base: int = TEXT_BASE_1MB, **kwargs):
        self.text_base = text_base
        extra = list(kwargs.pop("extra", []))
        if snapshot is None:
            extra = ["--auto", r"C:\3DKIT.PRG", "--fast-boot", "yes",
                     "--debug-except", "none"] + extra
        game_dir = kwargs.pop("game_dir", str(GAME_DIR / "work" / "orig"))
        flip_reg = kwargs.pop("flip_reg", FLIP_REG)
        super().__init__(game_dir=game_dir, snapshot=snapshot,
                         memsize_kb=memsize_kb, flip_reg=flip_reg,
                         extra=extra, **kwargs)

    def read_mouse(self) -> tuple[int, int]:
        mx = self.peekw(self.text_base + OFF_MOUSE_X)
        my = self.peekw(self.text_base + OFF_MOUSE_Y)
        return mx, my

    def move_to(self, tx: int, ty: int, max_iters: int = 5) -> tuple[int, int]:
        for _ in range(max_iters):
            cx, cy = self.read_mouse()
            dx, dy = tx - cx, ty - cy
            if abs(dx) <= 1 and abs(dy) <= 1:
                return cx, cy
            self.rel(int(dx * 2), int(dy * 2), steps=6)
            time.sleep(0.12)
        return self.read_mouse()

    def read_camera(self) -> tuple[int, int, int, int, int] | None:
        addr = self.text_base + OFF_CAM_X
        out = self.debug(f"m ${addr:x} 20", wait=0.25)
        vals: list[int] = []
        for line in out.splitlines():
            if ":" in line:
                hx = line.split(":")[1].strip().split()[:16]
                vals.extend(int(x, 16) for x in hx if len(x) == 2)
        if len(vals) >= 18:
            def w(i: int) -> int:
                return (vals[i] << 8) | vals[i + 1]
            return (w(0), w(4), w(8), w(12), w(16))
        return None
