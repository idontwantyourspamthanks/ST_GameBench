#!/usr/bin/env python3
"""Reproduce Flood's private STE exception-screen build in a fresh scratch directory."""
from hashlib import sha256
from pathlib import Path
from tempfile import mkdtemp

import build_flood as flood

# Preserve the historical layout for comparison with the MiSTer d4 capture.
HOOK = """patch_game_hook:
        lea     crash(pc),a0
        move.l  a0,8.w
        move.l  a0,12.w
        move.l  a0,16.w
        move.l  a0,44.w
"""
HANDLER = """
crash:
        move.w  #$2700,sr
        movem.l d0-d7/a0-a6,-(sp)
        move.l  sp,-(sp)
        move.l  ptr_orig_init(pc),-(sp)
        move.l  ptr_frontbuf(pc),a0
        move.l  (a0),a0
        move.l  a0,d0
        move.b  d0,d1
        lsr.l   #8,d0
        move.b  d0,$ffff8203.w
        lsr.w   #8,d0
        move.b  d0,$ffff8201.w
        move.b  d1,$ffff820d.w
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        clr.w   $ffff8240.w
        move.w  #$777,$ffff8242.w
        move.l  sp,a1
        move.w  #199,d0
.row:   moveq   #19,d1
.col:   move.w  (a1)+,(a0)+
        clr.l   (a0)+
        clr.w   (a0)+
        dbra    d1,.col
        suba.w  #40,a1
        move.w  d0,d1
        and.w   #7,d1
        bne.s   .stay
        adda.w  #40,a1
.stay:  dbra    d0,.row
        bra.s   *
"""


def main():
    source = flood.PATCH_ASM.read_text()
    if source.count("patch_game_hook:") != 1 or "crash:" in source:
        raise SystemExit("Unexpected Flood hook layout. Review the diagnostic before rebuilding.")
    scratch = flood.ROOT / "work/dumps/mister"
    scratch.mkdir(parents=True, exist_ok=True)
    out = Path(mkdtemp(prefix="diagnostic-", dir=scratch))
    # Redirect the assembler listing and temporary TOS file as well as FLO.PRG.
    # build_flood has already resolved its original input paths at import time.
    flood.ROOT = out
    flood.PATCH_ASM = out / "test.s"
    flood.PATCH_ASM.write_text(source.replace("patch_game_hook:", HOOK) + HANDLER)
    flood.build(out, disable_blitter=False)
    digest = sha256((out / "FLO.PRG").read_bytes()).hexdigest()
    print(f"Private diagnostic only. SHA256 {digest}")


if __name__ == "__main__":
    main()
