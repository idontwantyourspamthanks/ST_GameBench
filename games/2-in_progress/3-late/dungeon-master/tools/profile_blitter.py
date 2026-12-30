#!/usr/bin/env python3
"""Phase 5A/5C: Profile VBL_COPY ($00b7fe) and BitBlt ($01311e) + pixel-exactness check."""
from __future__ import annotations

import shutil
import sys
import tempfile
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH = GAME_DIR.parent.parent.parent.parent
sys.path.insert(0, str(BENCH / "tools"))
sys.path.insert(0, str(GAME_DIR / "tools"))

import verify_door_menu as vdm  # noqa: E402
import verify_phase_ab as vab  # noqa: E402
import verify_v2_features as vv2  # noqa: E402
from stharness import Hatari  # noqa: E402

BUILD_HD = GAME_DIR / "build" / "hd"
DUMP_DIR = GAME_DIR / "work" / "dumps"
DUMP_DIR.mkdir(parents=True, exist_ok=True)
BLT_3D_SAVE = 0x000BDFD8


def summarize_profile(rows: list[tuple[int, int]], vcopy_addr: int, bitblt_addr: int, tag: str) -> dict[str, int]:
    tot = sum(c for _, c in rows)
    vc = sum(c for a, c in rows if vcopy_addr <= a < vcopy_addr + 0x34)
    bb = sum(c for a, c in rows if bitblt_addr <= a < bitblt_addr + 0x3E0)
    dmmap_c = sum(c for a, c in rows if 0x0BE000 <= a < 0x0C4000)
    print(
        f"  [{tag}] tot={tot:,} cyc | VCOPY={vc:,} ({100*vc/max(tot,1):.1f}%)"
        f" | BITBLT={bb:,} ({100*bb/max(tot,1):.1f}%)"
        f" | DMMAP={dmmap_c:,} ({100*dmmap_c/max(tot,1):.1f}%)",
        flush=True,
    )
    top5 = sorted(rows, key=lambda x: -x[1])[:8]
    print("    top PCs:", " ".join(f"${a:06x}:{100*c/max(tot,1):.1f}%" for a, c in top5), flush=True)
    return {"tot": tot, "vc": vc, "bb": bb, "dmmap": dmmap_c}


def read_fb(h: Hatari, a4: int) -> bytes:
    """Read raw displayed 32,000 B framebuffer at physbase."""
    phys = (vab.read_bytes(h, 0xFF8201, 1)[0] << 16) | (vab.read_bytes(h, 0xFF8203, 1)[0] << 8)
    return vab.read_bytes(h, phys, 32000)


def read_vp(h: Hatari, a4: int) -> bytes:
    """Extract 224x136 viewport rectangle from displayed physbase framebuffer."""
    fb = read_fb(h, a4)
    return b"".join(fb[0x14A0 + r * 160 : 0x14A0 + r * 160 + 112] for r in range(136))


def wait_ticks(h: Hatari, a4: int, n: int = 3) -> None:
    t0 = vab.read_u32(h, a4 - 0x2BC2)
    t_end = time.time() + 4.0
    while time.time() < t_end:
        if vab.read_u32(h, a4 - 0x2BC2) >= t0 + n:
            return
        time.sleep(0.08)


def run_check(mode: str, vbls: int = 125) -> dict[str, dict]:
    """mode = 'blt' (BLT_3D_SAVE=1) or 'cpu' (BLT_3D_SAVE=0)."""
    print(f"\n=== Phase 5C Check ({mode}, STE 1 MB, {vbls} VBLs) ===", flush=True)
    with tempfile.TemporaryDirectory() as td:
        hd = Path(td) / "hd"
        shutil.copytree(BUILD_HD, hd)
        h = Hatari(
            game_dir=hd, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
            extra=["--fast-boot", "yes", "--debug-except", "none"],
        )
        try:
            a4 = vdm.wait_door_ready(h)
            a5 = vab.read_u32(h, 0x000BDFFC)
            blt_flag = vab.read_u16(h, BLT_3D_SAVE)
            print(f"  Door ready: A5=${a5:06x} A4=${a4:06x} BLT_3D_SAVE={blt_flag}", flush=True)
            assert blt_flag == 1, f"Expected BLT_3D_SAVE=1 on STE, got {blt_flag}"
            if mode == "cpu":
                vab.write_u16(h, BLT_3D_SAVE, 0)
            vcopy_addr = a5 + 0x0DAC
            bitblt_addr = a5 + 0x86CC

            vv2.enter_dungeon(h, a4)
            time.sleep(0.5)
            # Force clean redraw of HoC viewport
            vab.write_u16(h, BLT_3D_SAVE, 0 if mode == "cpu" else 1)
            wait_ticks(h, a4, 3)
            hoc_vp = read_vp(h, a4)
            hoc_fb = read_fb(h, a4)
            hoc_prof = summarize_profile(h.profile(vbls), vcopy_addr, bitblt_addr, f"{mode}-HoC-idle")
            if mode == "blt":
                h.shot(DUMP_DIR / "v2_blt_hoc_ste.png")

            # Walk 4 steps down corridor to (0,1,7,2), turn left/right
            for _ in range(4):
                h.keypress(0x11)
                time.sleep(0.35)
            h.keypress(0x10); time.sleep(0.35)
            h.keypress(0x12); time.sleep(0.35)
            wait_ticks(h, a4, 3)
            cor_vp = read_vp(h, a4)
            cor_fb = read_fb(h, a4)
            cor_prof = summarize_profile(h.profile(vbls), vcopy_addr, bitblt_addr, f"{mode}-Corridor-idle")
            if mode == "blt":
                h.shot(DUMP_DIR / "v2_blt_corridor_ste.png")
            return {
                "hoc_vp": hoc_vp,
                "hoc_fb": hoc_fb,
                "hoc_prof": hoc_prof,
                "cor_vp": cor_vp,
                "cor_fb": cor_fb,
                "cor_prof": cor_prof,
            }
        finally:
            h.close()


def diff_bytes(a: bytes, b: bytes, label: str) -> int:
    diffs = sum(1 for x, y in zip(a, b) if x != y)
    print(f"  DIFF {label}: {diffs} / {len(a)} bytes", flush=True)
    if diffs:
        sample = [(i, a[i], b[i]) for i in range(len(a)) if a[i] != b[i]][:16]
        print("    first diffs:", " ".join(f"${i:04x}:{x:02x}!={y:02x}" for i, x, y in sample), flush=True)
    return diffs


def main() -> None:
    cpu = run_check("cpu")
    blt = run_check("blt")
    print("\n=== Pixel-Exactness Comparison (CPU vs Chunked-HOG Blitter) ===", flush=True)
    d1 = diff_bytes(cpu["hoc_vp"], blt["hoc_vp"], "HoC viewport (224x136)")
    d2 = diff_bytes(cpu["hoc_fb"], blt["hoc_fb"], "HoC screen (320x200)")
    d3 = diff_bytes(cpu["cor_vp"], blt["cor_vp"], "Corridor viewport (224x136)")
    d4 = diff_bytes(cpu["cor_fb"], blt["cor_fb"], "Corridor screen (320x200)")

    print("\n=== Cycle Summary (CPU-active cycles in 125 VBLs = 2.5s) ===", flush=True)
    for k, lbl in (("hoc_prof", "HoC-idle"), ("cor_prof", "Corridor-idle")):
        c, b = cpu[k], blt[k]
        print(
            f"  {lbl:14s}: BITBLT {c['bb']:,} -> {b['bb']:,} (CPU), VCOPY {c['vc']:,} -> {b['vc']:,}, "
            f"DMMAP {c['dmmap']:,} -> {b['dmmap']:,}, tot {c['tot']:,} -> {b['tot']:,}",
            flush=True,
        )
    assert d1 == 0 and d3 == 0, f"Viewport pixel mismatch: hoc={d1} cor={d3}"
    assert d2 == 0 and d4 == 0, f"Screen pixel mismatch: hoc={d2} cor={d4}"
    print("\n[PASS] Phase 5C Blitter pixel-exactness (diffs == 0) verified!", flush=True)


if __name__ == "__main__":
    main()
