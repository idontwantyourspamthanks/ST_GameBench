#!/usr/bin/env python3
"""Boot pristine DMHAGA across ST/STE/Mega STE/TT/Falcon, save STE Hall of Champions snapshot + RAM dump."""
from __future__ import annotations

import argparse
import re
import sys
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH = GAME_DIR.parent.parent.parent.parent
sys.path.insert(0, str(BENCH / "tools"))

from stharness import Hatari, TOS  # noqa: E402

SNAP_DIR = GAME_DIR / "work" / "snapshots"
DUMP_DIR = GAME_DIR / "work" / "dumps"
SNAP_DIR.mkdir(parents=True, exist_ok=True)
DUMP_DIR.mkdir(parents=True, exist_ok=True)


def run_steps(h: Hatari, steps: str) -> None:
    for raw in steps.split(","):
        tok = raw.strip()
        if not tok:
            continue
        parts = tok.split(":")
        op = parts[0]
        if op == "wait":
            time.sleep(float(parts[1]))
        elif op == "key":
            k = parts[1].lower()
            if k == "space":
                h.keypress(57)
            elif k == "return":
                h.keypress(28)
            else:
                h.key(parts[1])
            time.sleep(0.35)
        elif op == "click":
            x, y = int(parts[1]), int(parts[2])
            # Match TRIAGE.md / stharness coordinates (center=160,100 in ST -> 416,294 host)
            h.goto(x, y)
            time.sleep(0.2)
            h.click()
            time.sleep(0.3)
        else:
            raise ValueError(f"Unknown step: {tok}")


def probe_machine(machine: str, mem_kb: int, extra: list[str] | None,
                  save_ste: bool = False, gemdos_trace: bool = False) -> None:
    print(f"\n=== PROBING {machine} ({mem_kb} KB) ===", flush=True)
    opts = list(extra or [])
    if machine == "tt":
        opts += ["--mmu", "true"]
    if gemdos_trace:
        opts += ["--trace", "gemdos"]

    h = Hatari(
        game_dir=GAME_DIR / "originals" / "DMHAGA",
        snapshot=None,
        machine=machine,
        memsize_kb=mem_kb,
        sound=True,
        extra=opts,
    )
    try:
        # DMHAGA boot sequence (extra wait cushion for Mega STE / TT / Falcon RAM test + HAGA)
        wait_t = 12 if machine in ("megaste", "tt", "falcon") else 8
        steps = f"wait:{wait_t},key:space,wait:10,key:space,wait:20"
        run_steps(h, steps)
        door_png = DUMP_DIR / f"door_{machine}_{mem_kb//1024}mb.png"
        h.shot(str(door_png))
        print(f"Saved door shot: {door_png}", flush=True)

        # Click ENTER at ST (240, 60) -> check screenshot coords via goto if needed
        # First probe mouse position & click ENTER directly with xdotool inside window
        # On ST screen (832x588 screenshot, playfield origin 96,58, 2x scale):
        # ST (240, 60) -> screenshot (96+480, 58+120) = (576, 178)
        if machine in ("tt", "falcon"):
            # TT 640x400 at (0,0), Falcon 648x602 at (2,64)
            run_steps(h, "wait:1,key:space,wait:2")
        # Use DM keyboard or click ENTER (let's use both mouse and save screenshot!)
        h.goto(240, 60)
        time.sleep(0.25)
        h.click()
        time.sleep(10)

        out_png = DUMP_DIR / f"hoc_{machine}_{mem_kb//1024}mb.png"
        h.shot(str(out_png))
        print(f"Saved gameplay shot: {out_png}", flush=True)

        regs = h.debug("r", wait=0.6)
        vecs = h.debug("m $68 4", wait=0.3)
        v118 = h.debug("m $118 12", wait=0.3)
        v5a0 = h.debug("m $5a0 4", wait=0.3)
        shft = h.debug("m $ff8201 4", wait=0.3)
        print("REGS:", "\n".join(regs.splitlines()[-12:]), flush=True)
        print("VEC $68/$70:", vecs.strip().splitlines()[-1:], flush=True)
        print("VEC $118/$120:", v118.strip().splitlines()[-1:], flush=True)
        print("$5a0:", v5a0.strip().splitlines()[-1:], flush=True)
        print("$ff8201:", shft.strip().splitlines()[-1:], flush=True)

        # Print any GEMDOS opens if traced
        if gemdos_trace:
            log = h._logtext()
            opens = [ln for ln in log.splitlines() if "GEMDOS" in ln and ("Fopen" in ln or "Fcreate" in ln or "Pexec" in ln)]
            print("GEMDOS opens/pexecs:")
            for ln in opens[:30]:
                print(" ", ln)

        if save_ste:
            snap_path = SNAP_DIR / "hoc_ste_1mb.sav"
            dump_path = DUMP_DIR / "hoc_ste_1mb.bin"
            h.savemem(str(snap_path))
            time.sleep(0.6)
            h.dump(str(dump_path))
            print(f"Saved snapshot -> {snap_path}", flush=True)
            print(f"Saved 1MB RAM dump -> {dump_path} ({dump_path.stat().st_size:,} B)", flush=True)
    finally:
        h.close()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--machines", default="ste")
    ap.add_argument("--save-ste", action="store_true")
    ap.add_argument("--trace-gemdos", action="store_true")
    args = ap.parse_args()

    cfg = {
        "ste": ("ste", 1024, []),
        "megaste": ("megaste", 2048, []),
        "tt": ("tt", 4096, []),
        "falcon": ("falcon", 4096, []),
        "st": ("st", 1024, []),
    }
    for m in args.machines.split(","):
        m = m.strip()
        mach, mem, extra = cfg[m]
        probe_machine(mach, mem, extra, save_ste=(args.save_ste and m == "ste"),
                      gemdos_trace=(args.trace_gemdos and m == "ste"))


if __name__ == "__main__":
    main()
