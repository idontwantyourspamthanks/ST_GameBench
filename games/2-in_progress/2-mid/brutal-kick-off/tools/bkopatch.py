#!/usr/bin/env python3
"""Build Brutal Kick Off (BKOSTE.STE + SB2SIM.SB2 + SB2STA.SB2 + BKOSPR32/16 + BKOSND + BKOPIT0..3)."""
from __future__ import annotations

import shutil
import struct
import subprocess
import sys
from pathlib import Path

def find_game_dir(bench: Path, slug: str) -> Path:
    for stage in ("4-released", "3-done", "2-in_progress", "1-queue", "0-abandoned"):
        p = bench / "games" / stage / slug
        if p.is_dir():
            return p
    matches = [p for p in sorted((bench / "games").glob(f"*/{slug}")) + sorted((bench / "games").glob(f"2-in_progress/*/{slug}")) if p.is_dir()]
    if matches:
        return matches[0]
    raise FileNotFoundError(f"Game '{slug}' not found under {bench / 'games'}")


ROOT = Path(__file__).resolve().parent.parent
KO2_ORIG = find_game_dir(ROOT.parents[3], "kick-off-2") / "originals" / "KICKOFF2"
BUILD = ROOT / "build" / "game"
WORK = ROOT / "work"
REPO_TOOLS = ROOT.parents[3] / "tools"
if str(REPO_TOOLS) not in sys.path:
    sys.path.insert(0, str(REPO_TOOLS))
from haga_68030 import patch_d15_fic, patch_haga_pmmu_bypass, patch_runme_falcon_stlow

import build_hybrid_sfx
import build_loading_screen
import build_sb2_pitch
import build_sb2_sprites
import relocate_sb2


def assemble(src: Path, out: Path, lst: Path | None = None, cwd: Path | None = None) -> bytes:
    cmd = ["vasmm68k_mot", "-Fbin", "-m68000", "-quiet"]
    if lst is not None:
        cmd += ["-L", str(lst), "-Lnf"]
    cmd += ["-o", str(out), str(src)]
    res = subprocess.run(cmd, capture_output=True, text=True, cwd=cwd)
    if res.returncode != 0:
        print(res.stdout)
        print(res.stderr)
        sys.exit(res.returncode)
    return out.read_bytes()


def patch_haga(haga_path: Path) -> None:
    haga = bytearray(haga_path.read_bytes())
    nofade_src = WORK / "haga_nofade.s"
    nofade_src.write_text("""
HB      equ     0
        org     HB+$1460
        move.b  HB+$1f8a(pc),d0
        beq.s   HB+$14a6
        move.l  $70.w,-(a7)
        lea     HB+$12a2(pc),a2
        move.l  a2,$70.w
        move.w  HB+$14ac(pc),d1
        move.w  d1,d0
        lsl.w   #5,d0
        lea     HB+$14d8(pc,d0.w),a1
        move    #$2300,sr
        nop
""")
    nf_bytes = assemble(nofade_src, WORK / "haga_nofade.bin")
    assert len(nf_bytes) == 36

    haga_ram_orig = (
        "428316380424240302020001220302010004e409d401"
        "280302040002220302010008e409d801e20c42834a02"
        "6708263c00040000e5ab42824a04670a243c00100000"
        "e9aad6824843e64b15430004"
    )
    haga_ram_src = WORK / "haga_ram_clamp.s"
    haga_ram_src.write_text("""
        org     $014c
        moveq   #0,d3
        move.b  -1(a2),d3
        move.b  d3,4(a2)
""")
    haga_ram_new = assemble(haga_ram_src, WORK / "haga_ram_clamp.bin")
    haga_ram_new += b"\x4e\x71" * ((78 - len(haga_ram_new)) // 2)

    haga_edits = [
        (0x0ffc, "61000168", "6100027a"),
        (0x16d8, "6100fa8c", "6100fb9e"),
        (0x1460, "43fa004622b8007045fafe3821ca007046fc2300323a003643fa003e30015240eb48d2c0", nf_bytes.hex()),
        (0x149c, "46fc270021fa000600704e75", "46fc270021df00704e714e75"),
        (0x3228, "2412b3c26f0a24896006", "24bc0028010060084e71"),
        (0x21a0, "12a80007", "12a80002"),
        (0x014c, haga_ram_orig, haga_ram_new.hex()),
    ]
    haga_edits.extend(patch_haga_pmmu_bypass(haga, force_81k=False))
    for off, old_hex, new_hex in haga_edits:
        old_b = bytes.fromhex(old_hex)
        new_b = bytes.fromhex(new_hex)
        assert haga[off : off + len(old_b)] == old_b, f"unexpected HAGA bytes at ${off:x}"
        haga[off : off + len(new_b)] = new_b
    haga_path.write_bytes(haga)
    print(f"Patched {haga_path.name}")


def patch_loader(tree: Path, sizes: dict[str, int]) -> None:
    stager_src = WORK / "bko_stager.s"
    stager_src.write_text(f"""
        org     $d00a
stager:
        movem.l d0-d7/a0-a6,-(sp)
        lea     stager(pc),a5
        suba.l  #$d00a,a5

        move.w  sr,d3
        move.w  #$2700,sr
        move.l  $8.w,a2
        move.l  sp,a3
        lea     .probe_fail(pc),a0
        move.l  a0,$8.w
        moveq   #0,d4

        ; STE hardware probe
        tst.b   $00ff8901.l
        tst.b   $00ff8a3c.l

        ; 2 MB+ RAM check ($42e.w or $608.w >= $1b0000)
        cmpi.l  #$1b0000,$42e.w
        bge.s   .ram_probe
        cmpi.l  #$1b0000,$608.w
        bge.s   .ram_probe
        bra.s   .probe_fail

.ram_probe:
        move.l  $1afffc.l,d5
        move.l  $0afffc.l,d6
        move.l  #$5a3c96e1,$1afffc.l
        nop
        cmpi.l  #$5a3c96e1,$1afffc.l
        bne.s   .probe_rest
        cmp.l   $0afffc.l,d6
        bne.s   .probe_rest
        move.l  #$a5c3691e,$1afffc.l
        nop
        cmpi.l  #$a5c3691e,$1afffc.l
        bne.s   .probe_rest
        moveq   #1,d4
.probe_rest:
        move.l  d5,$1afffc.l
.probe_fail:
        move.l  a3,sp
        move.l  a2,$8.w
        move.w  d3,sr
        tst.w   d4
        beq.w   .done

        lea     haga_base(pc),a0
        move.l  $608.w,(a0)
        lea     stager_load(pc),a0
        lea     $0c0000.l,a1
        move.w  #((stager_end-stager_load)/2-1),d0
.cp_sl: move.w  (a0)+,(a1)+
        dbra    d0,.cp_sl
        move.w  #$4ef9,$0150(a5)
        move.l  #$000c0000,$0152(a5)
        bsr.w   cf_68k

.done:
        movem.l (sp)+,d0-d7/a0-a6
        lea     stager(pc),a1
        suba.l  #($d00a-$008e),a1
        lea     ($007c-$008e)(a1),a0
        jmp     (a0)

stager_load:
        movem.l d0-d7/a0-a6,-(sp)
        move.l  haga_base(pc),$6cb8.w
        lea     file_tbl(pc),a4
.load_lp:
        move.l  (a4)+,d7
        beq.s   .check_ok
        move.l  (a4)+,d6
        movea.l d7,a3
        lea     (a4),a0
        bsr.s   .load_one
        cmp.l   d6,d0
        bne.s   .load_fail
        adda.w  #16,a4
        bra.s   .load_lp

.check_ok:
        cmpi.w  #$6000,$16a000.l
        bne.s   .load_fail
        pea     cf_68k(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
        movem.l (sp)+,d0-d7/a0-a6
        jmp     $16a000.l

.load_fail:
        movem.l (sp)+,d0-d7/a0-a6
        jmp     $010000.l

.load_one:
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .lo_err
        move.w  d0,d5
        move.l  a3,-(sp)
        move.l  d6,-(sp)
        move.w  d5,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d4
        move.w  d5,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        move.l  d4,d0
        rts
.lo_err:
        moveq   #-1,d0
        rts

cf_68k:
        movem.l d0-d1/a0-a3,-(sp)
        movea.l sp,a2
        movea.l $10.w,a1
        movea.l $2c.w,a3
        lea     .cf_trap(pc),a0
        move.l  a0,$10.w
        move.l  a0,$2c.w
        moveq   #0,d1
        dc.w    $4e7a,$0002             ; movec cacr,d0
        moveq   #1,d1
        dc.w    $f4f8                   ; cpusha bc
        bra.s   .cf_done
.cf_trap:
        movea.l a2,sp
        tst.w   d1
        beq.s   .cf_done
        ori.w   #$0808,d0
        dc.w    $4e7b,$0002             ; movec d0,cacr
.cf_done:
        move.l  a1,$10.w
        move.l  a3,$2c.w
        movem.l (sp)+,d0-d1/a0-a3
        rts

haga_base:
        dc.l    0
file_tbl:
        dc.l    $16a000,{sizes["BKOSTE.STE"]}
        dc.b    "BKOSTE.STE",0,0,0,0,0,0
        dc.l    $082000,{sizes["SB2SIM.SB2"]}
        dc.b    "SB2SIM.SB2",0,0,0,0,0,0
        dc.l    $094000,{sizes["SB2STA.SB2"]}
        dc.b    "SB2STA.SB2",0,0,0,0,0,0
        dc.l    $18a000,{sizes["BKOSPR32.SPR"]}
        dc.b    "BKOSPR32.SPR",0,0,0,0
        dc.l    $0a5000,{sizes["BKOSPR16.SPR"]}
        dc.b    "BKOSPR16.SPR",0,0,0,0
        dc.l    $19d000,{sizes["BKOSND.SND"]}
        dc.b    "BKOSND.SND",0,0,0,0,0,0
        dc.l    0
        even
stager_end:
""")
    stager_bin = assemble(stager_src, WORK / "bko_stager.bin")
    k2la_path = tree / "FILES" / "K2LA"
    k2la = bytearray(k2la_path.read_bytes())
    HDR = 28
    _magic, tlen, dlen, _blen, _slen = struct.unpack_from(">HIIII", k2la, 0)
    orig_td_end = tlen + dlen
    assert k2la[HDR + 0x78 : HDR + 0x7C] == bytes.fromhex("43fa0014")
    assert k2la[HDR + 0x150 : HDR + 0x156] == bytes.fromhex("4ef900010000")
    assert 0xD00A + len(stager_bin) <= orig_td_end
    k2la[HDR + 0x78 : HDR + 0x7C] = bytes.fromhex("4ed14e71")
    k2la[HDR + 0xD00A : HDR + 0xD00A + len(stager_bin)] = stager_bin
    k2la_path.write_bytes(k2la)
    print(f"Patched K2LA stager ({len(stager_bin)} bytes)")


def build() -> None:
    WORK.mkdir(parents=True, exist_ok=True)
    if BUILD.exists():
        shutil.rmtree(BUILD)
    shutil.copytree(KO2_ORIG, BUILD)

    build_sb2_pitch.main()
    build_sb2_sprites.main()
    build_hybrid_sfx.main()
    relocate_sb2.main()
    build_loading_screen.main()

    bko_bin = assemble(
        ROOT / "patches" / "bko_ste.s",
        WORK / "bko_ste.bin",
        lst=WORK / "bko_ste.lst",
        cwd=ROOT / "patches",
    )
    assert len(bko_bin) <= 0x10000, f"BKOSTE.STE too large: {len(bko_bin)} > 65536"
    (BUILD / "FILES" / "BKOSTE.STE").write_bytes(bko_bin)
    print(f"Assembled BKOSTE.STE: {len(bko_bin)} bytes (max 65536)")

    files_dir = BUILD / "FILES"
    sizes = {
        name: (files_dir / name).stat().st_size
        for name in ("BKOSTE.STE", "SB2SIM.SB2", "SB2STA.SB2", "BKOSPR32.SPR", "BKOSPR16.SPR", "BKOSND.SND")
    }
    print("Asset sizes:", sizes)
    patch_haga(BUILD / "HAGA")
    patch_d15_fic(files_dir)
    patch_runme_falcon_stlow(BUILD / "RUNME.TOS")
    patch_loader(BUILD, sizes)
    print("Brutal Kick Off build complete -> build/game/")


if __name__ == "__main__":
    build()
