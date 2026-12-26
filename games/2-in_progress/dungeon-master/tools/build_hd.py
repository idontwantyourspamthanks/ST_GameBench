#!/usr/bin/env python3
"""Build patched Dungeon Master Enhanced HD tree in build/hd/ (never touches originals/).

Pipeline:
  1. Copy originals/DMHAGA/ -> build/hd/
  2. Assemble patches/dmmap.s -> build/hd/FILES/DMMAP.BIN (<= 24 KB)
  3. Apply shared tools/haga_68030.py fixes:
       - D15RF.FIC & D15RH.FIC 68030-clean exception vectors
       - HAGA 68030 PMMU bypass + force_81k (keeps 4MB+ 68000 & 68030 out of $0B2000+)
  4. Patch unpacked RUNME.TOS -> build/hd/RUNME.TOS:
       - Prepend reloc-free Falcon VIDEL ST-Low auto-switch + load_dmmap helper
       - Hook RUNME+$0298 (right after Dsetpath("FILES")) to zero $0B2000..$0C8FFF,
         Fread FILES/DMMAP.BIN -> $0BE000, and flush 68030 I+D caches
       - Update TOS tsize and shift first relocation offset by +len(stub)
  5. Patch build/hd/FILES/DMLA+$01E0: move.w #2,$4a6.w -> jsr $000BE000.l
"""
from __future__ import annotations

import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = GAME_DIR.parent.parent.parent
ORIG_DIR = GAME_DIR / "originals" / "DMHAGA"
BUILD_HD = GAME_DIR / "build" / "hd"
PATCHES_DIR = GAME_DIR / "patches"
UNPACKED_RUNME = GAME_DIR / "work" / "unpacked" / "runme_unpacked.tos"

sys.path.insert(0, str(BENCH_DIR / "tools"))
import haga_68030  # noqa: E402

MAX_DMMAP_SIZE = 24 * 1024  # $0BE000..$0C3FFF (above DMLA's DMGAME.DAT buffer)


def parse_tos_relocs(raw: bytes) -> tuple[int, list[int]]:
    _, tsize, dsize, _, ssize = struct.unpack(">HIIII", raw[:18])
    roff = 28 + tsize + dsize + ssize
    first = struct.unpack(">I", raw[roff : roff + 4])[0]
    relocs: list[int] = []
    if first:
        pos = first
        relocs.append(pos)
        i = roff + 4
        while i < len(raw):
            b = raw[i]
            i += 1
            if b == 0:
                break
            if b == 1:
                pos += 254
            else:
                pos += b
                relocs.append(pos)
    return roff, relocs


def build_runme_stub(stub_source_template: str) -> tuple[bytes, int]:
    """Assemble reloc-free RUNME prefix stub and return (bytes, load_dmmap_offset)."""
    with tempfile.TemporaryDirectory() as td:
        td_p = Path(td)
        src = td_p / "stub.s"
        out = td_p / "stub.bin"
        lst = td_p / "stub.lst"
        src.write_text(stub_source_template)
        subprocess.run(
            [
                "vasmm68k_mot", "-Fbin", "-m68000", "-quiet",
                "-L", str(lst), "-o", str(out), str(src),
            ],
            check=True,
        )
        blob = out.read_bytes()
        assert len(blob) % 2 == 0, f"Stub length must be even, got {len(blob)}"
        # Parse load_dmmap offset strictly from vasm listing symbol table
        import re
        load_off = None
        for ln in lst.read_text().splitlines():
            m = re.match(r"^\s*load_dmmap\s+A:([0-9A-Fa-f]+)\s*$", ln)
            if m:
                load_off = int(m.group(1), 16)
                break
            m2 = re.match(r"^[0-9A-Fa-f]+:([0-9A-Fa-f]{8})\s+.*load_dmmap:", ln)
            if m2:
                load_off = int(m2.group(1), 16)
                break
        if load_off is None:
            idx = blob.find(bytes.fromhex("48e7fffe41f9000b2000"))
            assert idx != -1, f"Could not find load_dmmap in listing or blob:\n{lst.read_text()}"
            load_off = idx
        assert blob[load_off : load_off + 4] == bytes.fromhex("48e7fffe"), (
            f"load_dmmap@{load_off:#x} does not start with movem.l d0-d7/a0-a6,-(sp): "
            f"{blob[load_off:load_off+4].hex()}"
        )
        return blob, load_off


RUNME_STUB_SRC = r"""
; Reloc-free RUNME.TOS prefix stub:
;   1. Falcon 030 VIDEL ST-Low auto-switch (preserving PAL/NTSC & VGA/RGB)
;   2. load_dmmap helper (called via bsr.w from orig+$0298 after Dsetpath("FILES"))
stub_entry:
        movem.l d0-d2/a0-a2,-(sp)
        pea     .getvdo(pc)
        move.w  #38,-(sp)               ; Supexec
        trap    #14
        addq.l  #6,sp
        cmpi.l  #$00030000,d0           ; Falcon 030?
        bne.s   .v_done
        move.w  #-1,-(sp)
        move.w  #88,-(sp)               ; VsetMode(-1)
        trap    #14
        addq.l  #4,sp
        andi.w  #$0030,d0               ; preserve PAL ($20) and VGA ($10)
        ori.w   #$0082,d0               ; ST-Low compat (320x200 16-col)
        btst    #4,d0                   ; VGA monitor?
        beq.s   .setm
        ori.w   #$0100,d0               ; VERTFLAG for VGA 60Hz ST-Low
.setm:  move.w  d0,-(sp)
        move.w  #3,-(sp)                ; FALCON_REZ
        move.l  #-1,-(sp)
        move.l  #-1,-(sp)
        move.w  #5,-(sp)                ; VsetScreen
        trap    #14
        lea     14(sp),sp
.v_done:
        movem.l (sp)+,d0-d2/a0-a2
        bra.w   stub_end

.getvdo:
        moveq   #0,d0
        move.l  $5A0.w,d1
        beq.s   .gv_r
        movea.l d1,a0
.gv_l:  move.l  (a0)+,d1
        beq.s   .gv_r
        move.l  (a0)+,d2
        cmpi.l  #'_VDO',d1
        bne.s   .gv_l
        move.l  d2,d0
.gv_r:  rts

; Called via bsr.w from orig+$0298 (in Supervisor mode, CWD = FILES\)
; Replaces: moveq #4,d0; clr.b d2 (4 bytes)
load_dmmap:
        movem.l d0-d7/a0-a6,-(sp)

        ; Zero $0B2000..$0C8FFF (92 KB: MAP_FB, metadata, DMMAP.BIN, map arrays, pins)
        lea     $000B2000.l,a0
        move.w  #(($000C9000-$000B2000)/4)-1,d0
.clr_lp:
        clr.l   (a0)+
        dbf     d0,.clr_lp

        ; Fopen("DMMAP.BIN", 0)
        clr.w   -(sp)
        pea     .dmmap_name(pc)
        move.w  #$3D,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.s   .ld_done

        ; Fread(d7, 24576, $000BE000)
        pea     $000BE000.l
        move.l  #24576,-(sp)
        move.w  d7,-(sp)
        move.w  #$3F,-(sp)
        trap    #1
        lea     12(sp),sp

        ; Fclose(d7)
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)
        trap    #1
        addq.l  #4,sp

        ; Optional custom dungeon config: Fopen("DMACTIVE.CFG", 0) -> $000BDED0 (176 B)
        clr.w   -(sp)
        pea     .cfg_name(pc)
        move.w  #$3D,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.s   .ld_no_cfg
        pea     $000BDED0.l
        move.l  #176,-(sp)
        move.w  d7,-(sp)
        move.w  #$3F,-(sp)
        trap    #1
        lea     12(sp),sp
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)
        trap    #1
        addq.l  #4,sp
.ld_no_cfg:

        ; Flush I+D caches and disable during DMLA/D15RF self-mod depack (safe on 68030)
        moveq   #2,d0
        lea     .ld_cputbl(pc),a0
        dc.w    $3030,$0200             ; move.w (a0,d0.w*2),d0
        tst.w   d0
        beq.s   .ld_done
        move.l  #$00000808,d0           ; flush I+D caches and disable during depack
        dc.w    $4E7B,$0002             ; movec d0,cacr

.ld_done:
        movem.l (sp)+,d0-d7/a0-a6
        moveq   #4,d0                   ; displaced RUNME+$0298
        clr.b   d2                      ; displaced RUNME+$029A
        rts

        even
.ld_cputbl:
        dc.w    0,0,1,1
.dmmap_name:
        dc.b    "DMMAP.BIN",0
.cfg_name:
        dc.b    "DMACTIVE.CFG",0
        even
stub_end:
"""


def patch_runme(out_path: Path) -> int:
    if not UNPACKED_RUNME.is_file():
        subprocess.run(
            [
                sys.executable,
                str(BENCH_DIR / "tools" / "pp_depack.py"),
                str(ORIG_DIR / "RUNME.TOS"),
                str(UNPACKED_RUNME),
            ],
            check=True,
        )
    raw = bytearray(UNPACKED_RUNME.read_bytes())
    magic, tsize, dsize, bsize, ssize = struct.unpack(">HIIII", raw[:18])
    assert magic == 0x601A and ssize == 0, f"Unexpected RUNME header: {raw[:28].hex()}"
    roff, relocs = parse_tos_relocs(bytes(raw))
    assert relocs, "Expected non-empty reloc table in unpacked RUNME.TOS"
    assert not any(0x290 <= r <= 0x2A0 for r in relocs), "Reloc overlaps RUNME+$0298 hook!"

    hook_off = 28 + 0x0298
    assert raw[hook_off : hook_off + 4] == bytes.fromhex("70044202"), (
        f"RUNME+$0298 mismatch: {raw[hook_off:hook_off+4].hex()}"
    )

    stub, load_off = build_runme_stub(RUNME_STUB_SRC)
    # Shift all 32-bit text-relative target values inside the 63 relocation slots by +len(stub)
    for r in relocs:
        val = struct.unpack(">I", raw[28 + r : 28 + r + 4])[0]
        struct.pack_into(">I", raw, 28 + r, val + len(stub))

    # Assemble relative branch from orig+$0298 (new_off = len(stub)+0x0298) to load_off
    new_hook_text_off = len(stub) + 0x0298
    disp = load_off - (new_hook_text_off + 2)
    assert -32768 <= disp <= 32767, f"bsr.w displacement out of range: {disp}"
    raw[hook_off : hook_off + 4] = struct.pack(">Hh", 0x6100, disp)

    # Shift first 32-bit reloc offset by +len(stub) (all following bytes are deltas!)
    first_reloc = struct.unpack(">I", raw[roff : roff + 4])[0]
    struct.pack_into(">I", raw, roff, first_reloc + len(stub))

    hdr = bytearray(raw[:28])
    struct.pack_into(">I", hdr, 2, tsize + len(stub))
    out_bytes = bytes(hdr) + stub + bytes(raw[28:])
    out_path.write_bytes(out_bytes)
    print(f"Patched {out_path}: +{len(stub)} B stub (load_dmmap@{load_off:#x}, bsr disp={disp})")
    return len(stub)


def patch_dmla(dmla_path: Path) -> None:
    raw = bytearray(dmla_path.read_bytes())
    magic = struct.unpack(">H", raw[:2])[0]
    assert magic == 0x601A, f"Unexpected DMLA header: {raw[:28].hex()}"
    _, relocs = parse_tos_relocs(bytes(raw))
    assert not any(0x1DC <= r <= 0x1E8 for r in relocs), "Reloc overlaps DMLA+$01E0 hook!"
    off = 28 + 0x01E0
    orig = bytes.fromhex("31fc000204a6")  # move.w #2,$4a6.w
    assert raw[off : off + 6] == orig, f"DMLA+$01E0 mismatch: {raw[off:off+6].hex()}"
    raw[off : off + 6] = bytes.fromhex("4eb9000be000")  # jsr $000BE000.l
    dmla_path.write_bytes(bytes(raw))
    print(f"Patched {dmla_path}: +$01E0 -> jsr $000BE000.l")


def main() -> None:
    # 1. Clean copy from pristine originals/DMHAGA (never modify originals/)
    if BUILD_HD.exists():
        shutil.rmtree(BUILD_HD)
    BUILD_HD.mkdir(parents=True, exist_ok=True)
    shutil.copytree(ORIG_DIR, BUILD_HD, dirs_exist_ok=True)

    # 2. Assemble DMMAP.BIN
    dmmap_out = BUILD_HD / "FILES" / "DMMAP.BIN"
    subprocess.run(
        [
            "vasmm68k_mot", "-Fbin", "-m68000", "-quiet",
            f"-I{PATCHES_DIR}",
            "-o", str(dmmap_out),
            str(PATCHES_DIR / "dmmap.s"),
        ],
        check=True,
    )
    dmmap_sz = dmmap_out.stat().st_size
    assert dmmap_sz <= MAX_DMMAP_SIZE, f"DMMAP.BIN too large: {dmmap_sz} > {MAX_DMMAP_SIZE}"
    print(f"Assembled {dmmap_out}: {dmmap_sz:,} B (max {MAX_DMMAP_SIZE:,} B)")

    # 3. Apply shared 68030 + 4MB HAGA fixes
    haga_68030.patch_d15_fic(BUILD_HD / "FILES")
    haga_path = BUILD_HD / "HAGA"
    hb = bytearray(haga_path.read_bytes())
    edits = haga_68030.patch_haga_pmmu_bypass(hb, force_81k=True)
    for off, orig_hex, new_hex in edits:
        ob = bytes.fromhex(orig_hex)
        nb = bytes.fromhex(new_hex)
        assert hb[off : off + len(ob)] == ob, (
            f"HAGA+{off:#x} mismatch: expected {orig_hex}, got {hb[off:off+len(ob)].hex()}"
        )
        hb[off : off + len(nb)] = nb
    haga_path.write_bytes(bytes(hb))
    print(f"Patched {haga_path} ({len(edits)} edits: PMMU bypass + force_81k)")

    # 4. Patch RUNME.TOS (unpacked + Falcon ST-Low + DMMAP.BIN loader)
    patch_runme(BUILD_HD / "RUNME.TOS")

    # 5. Patch DMLA+$01E0 -> jsr $000BE000.l
    patch_dmla(BUILD_HD / "FILES" / "DMLA")

    # 6. Assemble standalone DMEDIT.PRG ("Dungeon Architect" launcher + editor)
    editor_dir = GAME_DIR / "editor"
    dmedit_src = editor_dir / "dmedit.s"
    if dmedit_src.is_file():
        dmedit_out = BUILD_HD / "DMEDIT.PRG"
        subprocess.run(
            [
                "vasmm68k_mot", "-Ftos", "-m68000", "-quiet",
                f"-I{editor_dir}",
                "-o", str(dmedit_out),
                str(dmedit_src),
            ],
            check=True,
        )
        print(f"Assembled {dmedit_out}: {dmedit_out.stat().st_size:,} B")
    (BUILD_HD / "FILES" / "CUSTOM").mkdir(parents=True, exist_ok=True)
    print("[OK] Built build/hd/")


if __name__ == "__main__":
    main()
