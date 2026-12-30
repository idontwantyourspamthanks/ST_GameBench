#!/usr/bin/env python3
"""Hatari harness subclass for Castle Master (M3, Freescape I)."""
from __future__ import annotations

import re
import sys
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = GAME_DIR.parent.parent.parent.parent
if str(BENCH_DIR / "tools") not in sys.path:
    sys.path.insert(0, str(BENCH_DIR / "tools"))

from stharness import Hatari  # noqa: E402

# M.PRG TEXT-relative offsets (verified from unpacked M.PRG disassembly)
OFF_SCR_PHYS_SAV  = 0x01A0
OFF_SCR_COPY_DST  = 0x01A8
OFF_SCR_OFFSCREEN = 0x01AC   # offscreen viewport buffer pointer
OFF_VBL_ISR       = 0x1022
OFF_TIMERA_ISR    = 0x29FE
OFF_TIMERB_ISR    = 0x32BE
OFF_VIEWPORT_COPY = 0x34A8
OFF_PITCH         = 0x26BBA  # word
OFF_YAW           = 0x26BBC  # word
OFF_VBL_WORD      = 0x26D56  # word incremented in VBL ISR
OFF_VBL_LONG      = 0x26D58  # long incremented in VBL ISR
OFF_LANG          = 0x2711E  # word (1=E, 2=F, 3=D)
OFF_MODE          = 0x27120  # word (1=game, 3=loading, 10=title)
OFF_CHAR          = 0x26C30  # byte ('1'=Prince, '2'=Princess)


class CastleHatari(Hatari):
    """Convenience wrapper for driving Castle Master (M3) in Hatari."""

    def __init__(
        self,
        snapshot: str | None = None,
        memsize_kb: int = 1024,
        game_dir: str | None = None,
        **kwargs,
    ):
        self.text_base: int | None = None
        extra = list(kwargs.pop("extra", []))
        if snapshot is None:
            extra = ["--fast-boot", "yes", "--debug-except", "none"] + extra
        if game_dir is None:
            game_dir = str(GAME_DIR / "build" / "game")
        super().__init__(
            game_dir=game_dir,
            snapshot=snapshot,
            memsize_kb=memsize_kb,
            autorun="C:\\I.PRG",
            extra=extra,
            **kwargs,
        )

    def read_bytes(self, addr: int, count: int, wait: float = 0.45) -> bytes:
        out = self.debug(f"m ${addr:x}-${addr + count:x}", wait=wait)
        vals: list[int] = []
        for line in out.splitlines():
            m = re.match(r"\s*[0-9A-Fa-f]{6,8}:\s*((?:[0-9A-Fa-f]{2}\s+)+)", line)
            if m:
                vals.extend(int(x, 16) for x in m.group(1).split())
        return bytes(vals[:count])

    def peekb(self, addr: int) -> int:
        b = self.read_bytes(addr, 1, wait=0.25)
        return b[0] if b else 0

    def detect_text_base(self) -> tuple[int, dict[str, int]]:
        def rd32(addr: int) -> int:
            b = self.read_bytes(addr, 4, wait=0.45)
            return int.from_bytes(b, "big") if len(b) == 4 else 0

        v70 = rd32(0x70)
        v118 = rd32(0x118)
        v120 = rd32(0x120)
        v134 = rd32(0x134)
        # $118 (IKBD) is always TEXT+$26362 once M.PRG initializes
        if v118 and v118 < 0xE00000:
            base = v118 - 0x26362
        elif v120 and v120 < 0xE00000:
            base = v120 - OFF_TIMERB_ISR
        else:
            base = v70 - OFF_VBL_ISR
        self.text_base = base
        return base, {
            "v70": v70,
            "v118": v118,
            "v120": v120,
            "v134": v134,
            "v70_off": v70 - base,
            "v118_off": v118 - base,
            "v120_off": v120 - base,
            "v134_off": v134 - base,
        }

    def read_physbase(self) -> int:
        b = self.read_bytes(0xFF8201, 3, wait=0.25)
        return (b[0] << 16) | (b[2] << 8) if len(b) >= 3 else 0

    def wait_vbls(self, n: int, timeout: float = 120.0) -> int:
        start = self._arm_vbl(n)
        self._wait_removed(start, timeout=timeout)
        return self.vbl()

    def read_state(self) -> dict[str, int]:
        if self.text_base is None:
            self.detect_text_base()
        b = self.text_base
        assert b is not None
        py = self.read_bytes(b + OFF_PITCH, 4)
        pitch = int.from_bytes(py[0:2], "big", signed=True) if len(py) == 4 else 0
        yaw = int.from_bytes(py[2:4], "big", signed=True) if len(py) == 4 else 0
        vb = self.read_bytes(b + OFF_VBL_WORD, 6)
        vbl_w = int.from_bytes(vb[0:2], "big") if len(vb) == 6 else 0
        vbl_l = int.from_bytes(vb[2:6], "big") if len(vb) == 6 else 0
        offscr = self.peekl(b + OFF_SCR_OFFSCREEN)
        mode = self.peekw(b + OFF_MODE)
        return {
            "text_base": b,
            "pitch": pitch,
            "yaw": yaw,
            "vbl_w": vbl_w,
            "vbl_l": vbl_l,
            "offscr": offscr,
            "phys": self.read_physbase(),
            "mode": mode,
        }


def boot_probe() -> None:
    """Boot unpacked ORIG (M3) on 1 MB STE and step into WILDERNESS."""
    work = GAME_DIR / "work"
    work.mkdir(parents=True, exist_ok=True)

    h = CastleHatari(
        memsize_kb=1024,
        game_dir=str(GAME_DIR / "build" / "game"),
        machine="ste",
        sound=False,
    )
    try:
        def snap(name: str) -> None:
            p = h.shot(str(work / name))
            v = h.read_bytes(0x70, 4)
            v70 = int.from_bytes(v, "big")
            v120 = h.peekl(0x120)
            v134 = h.peekl(0x134)
            b200 = h.read_bytes(0x200, 2)
            print(
                f"[{name}] vbl={h.vbl()} $70=${v70:06x} $120=${v120:06x} "
                f"$134=${v134:06x} $200={b200.hex()} phys=${h.read_physbase():06x}",
                flush=True,
            )

        # Wait for J.PRG startup & language select
        time.sleep(2.5)
        snap("boot_01_start.png")

        h.key("e", 0.25)
        time.sleep(4.0)
        snap("boot_02_after_e.png")

        h.key("1", 0.25)
        time.sleep(3.0)
        snap("boot_03_after_1.png")

        h.key("space", 0.25)
        time.sleep(6.0)
        snap("boot_04_after_sp1.png")

        h.key("space", 0.25)
        time.sleep(4.0)
        snap("boot_05_after_sp2.png")

        base, info = h.detect_text_base()
        print("text_base:", hex(base), {k: hex(v) for k, v in info.items()}, flush=True)
    finally:
        h.close()


if __name__ == "__main__":
    boot_probe()
