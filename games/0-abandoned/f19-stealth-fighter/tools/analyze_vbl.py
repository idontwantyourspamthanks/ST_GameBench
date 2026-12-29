#!/usr/bin/env python3
"""Complete 100.00% non-overlapping cycle attribution for F-19 Stealth Fighter profiles.

Reads work/dumps/prof_*.txt and work/dumps/meta_*.json, assigns every profiled
instruction PC to exactly one subsystem bucket (asserting sum == total_cycles, diff == 0),
and emits a machine-readable JSON summary (work/dumps/attribution.json) plus
Markdown-ready tables on stdout.
"""
from __future__ import annotations

import json
import re
import sys
from collections import Counter
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
DUMPS = GAME_DIR / "work" / "dumps"
CYCLES_PER_VBL = 160256
RX = re.compile(r"^\$([0-9a-f]+)\s+(\S+)\s*(.*?)\s+[\d.]+%\s+\((\d+),\s*(\d+),")

SCENARIOS = [
    "deck_idle",
    "airborne_cruise",
    "airborne_bank_terrain",
    "airborne_trackcam",
    "airborne_chase",
]

# Exact non-overlapping bucket classification (order matters for narrow sub-ranges).
# Group is "IRQ" (fixed per-VBL interrupt overhead) or "MAIN" (per-frame main-loop work).
BUCKETS: list[tuple[str, str, str]] = [
    ("irq_timerc_pcm",   "IRQ",  "Timer C: digitized YM2149 SFX player ($007104..$00716a)"),
    ("irq_vbl",          "IRQ",  "VBL ISR: engine YM noise, shake/flip, 1s FPS clock ($00cd52..$00ce9f)"),
    ("irq_ikbd",         "IRQ",  "IKBD ISR: ACIA scancode/mouse handler + PP hook ($00075c..$00080f, $00cea2..$00cfa5)"),
    ("irq_tos",          "IRQ",  "TOS ROM / system ($e00000+)"),
    ("swap_flip",        "MAIN", "Triple-buffer swap & cursor prep ($00c6b4..$00c774, $00d09c..$00d1c5)"),
    ("gfx_clear_unroll", "MAIN", "Viewport / sky movem.l clear ($020d02..$0211da)"),
    ("gfx_cockpit_copy", "MAIN", "Cockpit / MFD backing-store movem.l copy ($042332..$042614)"),
    ("gfx_proj_3d",      "MAIN", "3D vertex perspective projection divs.w/asr.l ($024284..$024325)"),
    ("gfx_zclip",        "MAIN", "3D near-Z clipping & divs.w #$1 ($024326..$0248af)"),
    ("gfx_edge_scan",    "MAIN", "Polygon edge scan-conversion & divu.w dx/dy ($0248b0..$024bff)"),
    ("gfx_span_fill",    "MAIN", "Polygon horizontal span rasterizer ($024c00..$024e90)"),
    ("gfx_world_xform",  "MAIN", "3D object/vertex matrix transform & LOD cull ($021700..$021eff)"),
    ("gfx_poly_prep",    "MAIN", "Polygon bounds/clip/dispatch & terrain tile setup ($021f00..$022dc7)"),
    ("gfx_obj_xform",    "MAIN", "3D secondary/chase model xform & backface cull ($022dc8..$023fff)"),
    ("gfx_pt_proj",      "MAIN", "Single-point 3D matrix + divs.w projection ($02b520..$02b5ff)"),
    ("gfx_rect_fill",    "MAIN", "Solid/masked rect & bar fill ($00a700..$00aaff)"),
    ("gfx_line_clip",    "MAIN", "2D line clip/draw & primitives ($008000..$00a6ff)"),
    ("gfx_hud_overlay",  "MAIN", "HUD glass/ladder/compass unrolled or.l overlay ($034000..$035fff)"),
    ("gfx_mfd_radar",    "MAIN", "MFD MAP / radar / instrument transforms ($030000..$033fff, $048000..$048fff)"),
    ("math_fixed32",     "MAIN", "32x32 fixed-point mul/div helpers ($00e000..$00efff)"),
    ("patch_payload",    "MAIN", "F19STE Round 1 payload ($0b3000..$0b4fff)"),
    ("sim_physics",      "MAIN", "Flight physics, dt-scaled divs.w $5b42, AI/radar ($027000..$02b51f, $02b600..$02efff)"),
    ("sim_other",        "MAIN", "Frame dispatch, input, core/UI & misc logic (all other RAM)"),
]


def classify(pc: int) -> str:
    if pc >= 0xE00000:
        return "irq_tos"
    if 0x0B3000 <= pc <= 0x0B4FFF:
        return "patch_payload"
    if 0x007104 <= pc <= 0x00716A:
        return "irq_timerc_pcm"
    if 0x00CD52 <= pc <= 0x00CE9F:
        return "irq_vbl"
    if (0x00CEA2 <= pc <= 0x00CFA5) or (0x00075C <= pc <= 0x00080F):
        return "irq_ikbd"
    if (0x00C6B4 <= pc <= 0x00C774) or (0x00D09C <= pc <= 0x00D1C5):
        return "swap_flip"
    if 0x020D02 <= pc <= 0x0211DA:
        return "gfx_clear_unroll"
    if 0x042332 <= pc <= 0x042614:
        return "gfx_cockpit_copy"
    if 0x024284 <= pc <= 0x024325:
        return "gfx_proj_3d"
    if 0x024326 <= pc <= 0x0248AF:
        return "gfx_zclip"
    if 0x0248B0 <= pc <= 0x024BFF:
        return "gfx_edge_scan"
    if 0x024C00 <= pc <= 0x024E90:
        return "gfx_span_fill"
    if 0x021700 <= pc <= 0x021EFF:
        return "gfx_world_xform"
    if 0x021F00 <= pc <= 0x022DC7:
        return "gfx_poly_prep"
    if 0x022DC8 <= pc <= 0x023FFF:
        return "gfx_obj_xform"
    if 0x02B520 <= pc <= 0x02B5FF:
        return "gfx_pt_proj"
    if 0x00A700 <= pc <= 0x00AAFF:
        return "gfx_rect_fill"
    if 0x008000 <= pc <= 0x00A6FF:
        return "gfx_line_clip"
    if 0x034000 <= pc <= 0x035FFF:
        return "gfx_hud_overlay"
    if (0x030000 <= pc <= 0x033FFF) or (0x048000 <= pc <= 0x048FFF):
        return "gfx_mfd_radar"
    if 0x00E000 <= pc <= 0x00EFFF:
        return "math_fixed32"
    if (0x027000 <= pc <= 0x02B51F) or (0x02B600 <= pc <= 0x02EFFF):
        return "sim_physics"
    return "sim_other"


def analyze_one(name: str) -> dict:
    prof_path = DUMPS / f"prof_{name}.txt"
    meta_path = DUMPS / f"meta_{name}.json"
    meta = json.loads(meta_path.read_text()) if meta_path.exists() else {}

    buckets: Counter[str] = Counter()
    total_cycles = 0
    distinct_pcs = 0
    vbl_isr = 0
    tc_isr = 0
    ikbd_isr = 0
    swap_cnt = 0
    mul_calls = mul_cyc = div_calls = div_cyc = 0

    for ln in prof_path.read_text(errors="replace").splitlines():
        m = RX.match(ln)
        if not m:
            continue
        pc = int(m.group(1), 16)
        mn = m.group(2).lower()
        cnt = int(m.group(4))
        cyc = int(m.group(5))
        distinct_pcs += 1
        total_cycles += cyc
        buckets[classify(pc)] += cyc
        if pc == 0x00CD52:
            vbl_isr = cnt
        elif pc == 0x007104:
            tc_isr = cnt
        elif pc == 0x00CEA2:
            ikbd_isr = cnt
        elif pc == 0x00C6BE:
            swap_cnt = cnt
        if mn.startswith("mul"):
            mul_calls += cnt
            mul_cyc += cyc
        elif mn.startswith("div"):
            div_calls += cnt
            div_cyc += cyc

    assigned = sum(buckets.values())
    diff = total_cycles - assigned
    assert diff == 0, f"{name}: attribution diff = {diff} (total={total_cycles}, assigned={assigned})"

    irq_keys = [k for k, g, _ in BUCKETS if g == "IRQ"]
    main_keys = [k for k, g, _ in BUCKETS if g == "MAIN"]
    irq_cycles = sum(buckets[k] for k in irq_keys)
    main_cycles = sum(buckets[k] for k in main_keys)

    return {
        "name": name,
        "total_cycles": total_cycles,
        "assigned_cycles": assigned,
        "diff": diff,
        "distinct_pcs": distinct_pcs,
        "vbl_isr": vbl_isr,
        "eff_vbls": round(total_cycles / CYCLES_PER_VBL, 2),
        "cyc_per_vbl": round(total_cycles / vbl_isr, 1) if vbl_isr else 0,
        "tc_isr": tc_isr,
        "ikbd_isr": ikbd_isr,
        "swap_cnt": swap_cnt,
        "prof_fps": round(swap_cnt * 50.0 / vbl_isr, 2) if vbl_isr else 0,
        "prof_vbl_per_frame": round(vbl_isr / swap_cnt, 2) if swap_cnt else 0,
        "flip_test": meta.get("flips", {}),
        "irq_cycles": irq_cycles,
        "irq_pct": round(100.0 * irq_cycles / total_cycles, 2),
        "irq_cyc_per_vbl": round(irq_cycles / vbl_isr, 1) if vbl_isr else 0,
        "main_cycles": main_cycles,
        "main_pct": round(100.0 * main_cycles / total_cycles, 2),
        "main_cyc_per_frame": round(main_cycles / swap_cnt, 1) if swap_cnt else 0,
        "mul_calls": mul_calls,
        "mul_cyc": mul_cyc,
        "mul_pct": round(100.0 * mul_cyc / total_cycles, 2),
        "div_calls": div_calls,
        "div_cyc": div_cyc,
        "div_pct": round(100.0 * div_cyc / total_cycles, 2),
        "buckets": {k: buckets[k] for k, _, _ in BUCKETS},
    }


def main():
    names = sys.argv[1:] if len(sys.argv) > 1 else SCENARIOS
    results = [analyze_one(name) for name in names]
    out_name = "attribution.json" if len(sys.argv) <= 1 else "attribution_custom.json"
    (DUMPS / out_name).write_text(json.dumps(results, indent=2))

    print("=== HEADLINE SUMMARY ===")
    for r in results:
        ft = r["flip_test"]
        print(
            f"{r['name']:28s} | cyc={r['total_cycles']:10,d} diff={r['diff']} | "
            f"vbl={r['vbl_isr']} ({r['cyc_per_vbl']:,.0f}/V) | swaps={r['swap_cnt']} "
            f"({r['prof_fps']:.2f} fps, {r['prof_vbl_per_frame']:.2f} V/f) | "
            f"300V-flip={ft.get('fps','?')} fps ({ft.get('vbls_per_frame','?')} V/f) | "
            f"IRQ={r['irq_pct']:.2f}% | mul={r['mul_pct']:.2f}% div={r['div_pct']:.2f}% | tc={r['tc_isr']}"
        )

    prim = next((r for r in results if "airborne_bank_terrain" in r["name"]), results[0])
    print(f"\n=== FULL ATTRIBUTION: {prim['name']} (diff={prim['diff']}, total={prim['total_cycles']:,}, vbl={prim['vbl_isr']}, swaps={prim['swap_cnt']}) ===")
    tot = prim["total_cycles"]
    v = prim["vbl_isr"]
    sw = prim["swap_cnt"]
    for grp in ("IRQ", "MAIN"):
        print(f"--- {grp} ---")
        items = [(k, desc, prim["buckets"][k]) for k, g, desc in BUCKETS if g == grp]
        items.sort(key=lambda x: -x[2])
        for k, desc, cyc in items:
            if cyc == 0 and grp == "IRQ":
                print(f"  {k:18s} {cyc:10,d} ({0:5.2f}%)  {0:8,.0f}/V  {0:9,.0f}/fr  {0:5.3f} V/fr  {desc}")
            elif sw:
                print(f"  {k:18s} {cyc:10,d} ({100*cyc/tot:5.2f}%)  {cyc/v:8,.0f}/V  {cyc/sw:9,.0f}/fr  {(cyc/sw)/CYCLES_PER_VBL:5.3f} V/fr  {desc}")
            else:
                print(f"  {k:18s} {cyc:10,d} ({100*cyc/tot:5.2f}%)  {cyc/v:8,.0f}/V  {desc}")

    print("\n=== SIDE-BY-SIDE % COMPARISON ===")
    hdr = f"{'bucket':18s} " + " ".join(f"{r['name'][:12]:>12s}" for r in results)
    print(hdr)
    for k, g, _ in BUCKETS:
        vals = " ".join(f"{100*r['buckets'][k]/r['total_cycles']:11.2f}%" for r in results)
        print(f"{k:18s} {vals}")
    print(f"{'MUL (subset)':18s} " + " ".join(f"{r['mul_pct']:11.2f}%" for r in results))
    print(f"{'DIV (subset)':18s} " + " ".join(f"{r['div_pct']:11.2f}%" for r in results))
    print(f"{'IRQ SUBTOTAL':18s} " + " ".join(f"{r['irq_pct']:11.2f}%" for r in results))
    print(f"{'MAIN SUBTOTAL':18s} " + " ".join(f"{r['main_pct']:11.2f}%" for r in results))


if __name__ == "__main__":
    sys.exit(main())
