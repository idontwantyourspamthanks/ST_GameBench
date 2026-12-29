#!/usr/bin/env python3
"""Black Lamp (PP HAGA) 1 MB STE enhancement patcher.

Builds a clean tree in build/game/ from originals/BLACLAMP/ without modifying originals/:
  - Assembles patches/bl_ste.s (org $0bd000) -> FILES/BLSTE.BIN.
  - Optionally builds FILES/BLAUD.BIN (Phase 2) if tools/build_audio.py exists.
  - Unpacks RUNME.TOS via tools/pp_depack.py -> plain relocatable GEMDOS .TOS.
  - Injects a compact PC-relative GEMDOS loader stub in RUNME.TOS trailing zero slack
    (text+0x7200) called from text+0x2e4 (right after BLAL.FIC Fclose, before sr=$2700)
    to load FILES\\BLSTE.BIN -> $0bd000 and (if present) FILES\\BLAUD.BIN -> $0cf800.
  - Unpacks FILES/BLAL.FIC ('C3') -> $000400..$062fff, verifies original bytes at every
    hook site, installs hooks, and repacks with exact C3 round-trip verification.
  - Updates RUNME.TOS embedded BLAL.FIC size constants dynamically.
"""
from __future__ import annotations

import argparse
import shutil
import struct
import subprocess
import sys
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = GAME_DIR.parents[2]
ORIG_DIR = GAME_DIR / "originals" / "BLACLAMP"
PATCH_ASM = GAME_DIR / "patches" / "bl_ste.s"
DEFAULT_OUT = GAME_DIR / "build" / "game"
WORK_DIR = GAME_DIR / "work"

sys.path.insert(0, str(BENCH_DIR / "tools"))
sys.path.insert(0, str(BENCH_DIR / "games" / "2-in_progress" / "double-dragon" / "tools"))
import pp_depack  # noqa: E402
import haga_68030  # noqa: E402
import ddpatch  # noqa: E402

BLAL_BASE = 0x000400
BLAL_ORIG_UNP_SIZE = 0x062C00
BLAL_MAX_PACKED = 0x03B800  # keep RUNME depack stub well below BLSTE.BIN at $0bd000

BLSTE_LOAD_ADDR = 0x0BD000
BLSTE_MAX_SIZE = 0x003000  # $0bd000..$0bffff (12,288 B)

BLAUD_LOAD_ADDR = 0x0CF800
BLAUD_MAX_SIZE = 0x00A900  # $0cf800..$0da0ff (43,264 B; 2 KB DMA ring at $0da100..$0da8ff)

BLC64_LOAD_ADDR = 0x0E5400
BLC64_MAX_SIZE = 0x002E00  # $0e5400..$0e81ff (11,776 B; Tim Follin C64 soundtrack)

# Jump table inside BLSTE.BIN
JT_INIT         = BLSTE_LOAD_ADDR + 0x40
JT_TITLE_CREDIT = BLSTE_LOAD_ADDR + 0x44
JT_MAIN_LOOP    = BLSTE_LOAD_ADDR + 0x48
JT_VBL_ISR      = BLSTE_LOAD_ADDR + 0x4C
JT_ROOM_LOAD    = BLSTE_LOAD_ADDR + 0x50
JT_IND_BUILT    = BLSTE_LOAD_ADDR + 0x54
JT_BG_DRAW      = BLSTE_LOAD_ADDR + 0x58
JT_SPRITE_DRAW  = BLSTE_LOAD_ADDR + 0x5C
JT_SIDEBAR      = BLSTE_LOAD_ADDR + 0x60
JT_BLANK        = BLSTE_LOAD_ADDR + 0x64
JT_SFX_TRIG     = BLSTE_LOAD_ADDR + 0x68
JT_AUDIO_YM     = BLSTE_LOAD_ADDR + 0x6C
JT_PLAY_STOP    = BLSTE_LOAD_ADDR + 0x70
JT_VBL_TAIL     = BLSTE_LOAD_ADDR + 0x74
JT_TILE_BLIT    = BLSTE_LOAD_ADDR + 0x78
JT_PALETTE      = BLSTE_LOAD_ADDR + 0x7C
JT_PAUSE        = BLSTE_LOAD_ADDR + 0x80
JT_TITLE_POLL   = BLSTE_LOAD_ADDR + 0x84

# Verified original bytes in unpacked BLAL.FIC
EXPECTED_ORIG = {
    0x000412: bytes.fromhex("610000a8"),            # bsr.w $4bc (boot init)
    0x000416: bytes.fromhex("083900000000751067f6"), # btst #0,$7510; beq $416
    0x0004B0: bytes.fromhex("0c390026000074f866f64e75"), # pause loop
    0x000848: bytes.fromhex("610016e2"),            # bsr.w $1f2c (title draw)
    0x000AD4: bytes.fromhex("43f900ff8240700722d851c8fffc4e75"), # palette copy
    0x000AE4: bytes.fromhex("6100491a"),            # title wait loop body start
    0x0018CC: bytes.fromhex("23cf0000040048e7fffe"), # VBL ISR entry
    0x001A14: bytes.fromhex("4eb90000a1ec"),         # VBL tail jsr $a1ec
    0x001A22: bytes.fromhex("4df900001aa01dbc000170004e75"), # SFX trigger
    0x001D64: bytes.fromhex("4a39000076b66638"),     # sidebar overwrite
    0x001DA6: bytes.fromhex("103900007514b03c0018"), # bg draw dispatch
    0x001EF4: bytes.fromhex("2039000074f40a80"),     # blank screen
    0x0025A0: bytes.fromhex("4a2800006b000810"),     # sprite draw entry
    0x003CBA: bytes.fromhex("083900000000751067f6"), # room load VBL spin
    0x00472A: bytes.fromhex("41f9000680082248"),     # indoor $68008 -> $62608 copy
    0x00A82A: bytes.fromhex("42841a2e0001"),         # YM2149 register write entry
    0x00B43A: bytes.fromhex("48e7ffc02f00"),         # room tile stamp entry
}

# Verified RUNME.TOS text offsets (after pp_depack)
RUNME_BLAL_READ_LEN_OFF = 0x02CA   # pea $3aeeb.l (immediate long at +2)
RUNME_BLAL_END_OFF = 0x0322        # adda.l #$3aeec,a1 (immediate long at +2)
RUNME_HOOK_OFF = 0x02E4            # movea.l $422(pc),a1 (4 bytes: 227a 013c)
RUNME_HOOK_EXPECT = bytes.fromhex("227a013c")
RUNME_STUB_OFF = 0x7200            # inside trailing zeros ($71d0..$756d), max reloc $7114
RUNME_PTR_422 = 0x0422


def jsr_l(addr: int) -> bytes:
    return struct.pack(">HI", 0x4EB9, addr)


def jmp_l(addr: int) -> bytes:
    return struct.pack(">HI", 0x4EF9, addr)


def jmp_l_nop(addr: int, nbytes: int) -> bytes:
    assert nbytes >= 6 and nbytes % 2 == 0
    return jmp_l(addr) + b"\x4e\x71" * ((nbytes - 6) // 2)


def assemble_blste(out_bin: Path) -> bytes:
    out_bin.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-m68000", "-spaces", "-o", str(out_bin), str(PATCH_ASM)],
        check=True,
    )
    raw = out_bin.read_bytes()
    assert raw[:4] == b"BLST", f"Missing 'BLST' header in {out_bin}: {raw[:4]!r}"
    assert len(raw) <= BLSTE_MAX_SIZE, (
        f"BLSTE.BIN exceeds $0bd000..$0bffff ({BLSTE_MAX_SIZE} B): got {len(raw)} B"
    )
    # Trim trailing zeros for compact disk footprint (BSS zeroed by bl_ste_init)
    data = raw.rstrip(b"\x00")
    if len(data) & 3:
        data += b"\x00" * (4 - (len(data) & 3))
    out_bin.write_bytes(data)
    return data


def build_runme_loader_stub(stub_off: int, has_audio: bool, has_c64: bool) -> bytes:
    """Assemble tiny PC-relative GEMDOS loader stub (+ Falcon VIDEL ST-Low init) via vasmm68k_mot."""
    asm = f"""
        org     ${stub_off:x}
stub_start:
        movem.l d0-d3/d7/a0-a2, -(a7)

        ; Falcon 030 VIDEL ST-Low compatibility mode (RUNME.TOS is already in supervisor mode!)
        move.l  $5a0.w, d0
        beq.s   .no_falc
        movea.l d0, a0
.vdo_lp:
        move.l  (a0)+, d0
        beq.s   .no_falc
        move.l  (a0)+, d1
        cmp.l   #'_VDO', d0
        bne.s   .vdo_lp
        swap    d1
        cmp.w   #3, d1                  ; 3 = Falcon 030 VIDEL
        bne.s   .no_falc
        ; VsetMode(-1) -> XBIOS 88
        move.w  #-1, -(a7)
        move.w  #88, -(a7)
        trap    #14
        addq.l  #4, a7
        ; Compute ST-Low compat mode: (mode & $0030) | $0082 | (VGA ? $0100 : 0)
        move.w  d0, d1
        and.w   #$0030, d0
        or.w    #$0082, d0
        btst    #4, d1                  ; VGA monitor?
        beq.s   .not_vga
        or.w    #$0100, d0
.not_vga:
        ; VsetScreen(-1, -1, 3, d0) -> XBIOS 5
        move.w  d0, -(a7)
        move.w  #3, -(a7)
        move.l  #-1, -(a7)
        move.l  #-1, -(a7)
        move.w  #5, -(a7)
        trap    #14
        lea     14(a7), a7
.no_falc:

        ; Load FILES\\BLSTE.BIN -> ${BLSTE_LOAD_ADDR:08x}
        clr.w   -(a7)
        pea     fn_blste(pc)
        move.w  #$3d, -(a7)         ; Fopen
        trap    #1
        addq.l  #8, a7
        move.w  d0, d7
        bmi.s   .skip_ste
        pea     ${BLSTE_LOAD_ADDR:08x}
        pea     ${BLSTE_MAX_SIZE:x}
        move.w  d7, -(a7)
        move.w  #$3f, -(a7)         ; Fread
        trap    #1
        lea     12(a7), a7
        move.w  d7, -(a7)
        move.w  #$3e, -(a7)         ; Fclose
        trap    #1
        addq.l  #4, a7
        ; Save _MCH machine ID into BLST hdr_flags ($0bd006) BEFORE BLAL.FIC overwrites $5a0.w!
        ; 0=ST/unknown, 1=STE, 2=Mega STE, 3=Falcon 030, 4=TT030
        moveq   #0, d2
        move.l  $5a0.w, d0
        beq.s   .mch_wr
        movea.l d0, a0
.mch_lp:
        move.l  (a0)+, d0
        beq.s   .mch_wr
        move.l  (a0)+, d1
        cmp.l   #'_MCH', d0
        bne.s   .mch_lp
        move.l  d1, d0
        swap    d1
        cmp.w   #3, d1
        beq.s   .mch_falc
        cmp.w   #2, d1
        beq.s   .mch_tt
        cmp.w   #1, d1
        bne.s   .mch_wr
        moveq   #1, d2
        cmp.w   #$0010, d0
        bne.s   .mch_wr
        moveq   #2, d2
        bra.s   .mch_wr
.mch_falc:
        moveq   #3, d2
        bra.s   .mch_wr
.mch_tt:
        moveq   #4, d2
.mch_wr:
        move.w  d2, ${BLSTE_LOAD_ADDR + 6:08x}.l
        move.l  $42e.w, $0bc5fc.l       ; save _phystop before BLAL.FIC wipes it
.skip_ste:
"""
    if has_audio:
        asm += f"""
        ; Load FILES\\BLAUD.BIN -> ${BLAUD_LOAD_ADDR:08x}
        clr.w   -(a7)
        pea     fn_blaud(pc)
        move.w  #$3d, -(a7)         ; Fopen
        trap    #1
        addq.l  #8, a7
        move.w  d0, d7
        bmi.s   .skip_aud
        pea     ${BLAUD_LOAD_ADDR:08x}
        pea     ${BLAUD_MAX_SIZE:x}
        move.w  d7, -(a7)
        move.w  #$3f, -(a7)         ; Fread
        trap    #1
        lea     12(a7), a7
        move.w  d7, -(a7)
        move.w  #$3e, -(a7)         ; Fclose
        trap    #1
        addq.l  #4, a7
.skip_aud:
"""
    if has_c64:
        asm += f"""
        ; Load FILES\\BLC64.BIN -> ${BLC64_LOAD_ADDR:08x}
        clr.w   -(a7)
        pea     fn_blc64(pc)
        move.w  #$3d, -(a7)         ; Fopen
        trap    #1
        addq.l  #8, a7
        move.w  d0, d7
        bmi.s   .skip_c64
        pea     ${BLC64_LOAD_ADDR:08x}
        pea     ${BLC64_MAX_SIZE:x}
        move.w  d7, -(a7)
        move.w  #$3f, -(a7)         ; Fread
        trap    #1
        lea     12(a7), a7
        move.w  d7, -(a7)
        move.w  #$3e, -(a7)         ; Fclose
        trap    #1
        addq.l  #4, a7
.skip_c64:
"""
    asm += f"""
        movem.l (a7)+, d0-d3/d7/a0-a2
        ; Displaced instruction from text+${RUNME_HOOK_OFF:x}: movea.l $422(pc), a1
        movea.l ${RUNME_PTR_422:x}(pc), a1
        rts
fn_blste: dc.b 'BLSTE.BIN', 0
fn_blaud: dc.b 'BLAUD.BIN', 0
fn_blc64: dc.b 'BLC64.BIN', 0
        even
"""
    tmp_s = WORK_DIR / "_runme_stub.s"
    tmp_b = WORK_DIR / "_runme_stub.bin"
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    tmp_s.write_text(asm)
    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-m68000", "-spaces", "-o", str(tmp_b), str(tmp_s)],
        check=True,
    )
    stub = tmp_b.read_bytes()
    assert stub_off + len(stub) <= 0x756E, f"RUNME stub too big: {len(stub)} B"
    return stub


def patch_runme(orig_runme: bytes, blal_packed_len: int, has_audio: bool, has_c64: bool) -> bytes:
    unp = bytearray(pp_depack.depack(orig_runme))
    text_sz = struct.unpack(">I", unp[2:6])[0]
    assert text_sz == 0x756E, f"Unexpected RUNME text size: {text_sz:#x}"
    base = 28

    # Verify slack zeros
    assert all(b == 0 for b in unp[base + RUNME_STUB_OFF : base + 0x756E]), (
        "RUNME trailing slack is not zero!"
    )
    assert bytes(unp[base + RUNME_HOOK_OFF : base + RUNME_HOOK_OFF + 4]) == RUNME_HOOK_EXPECT, (
        f"Unexpected RUNME hook bytes: {unp[base+RUNME_HOOK_OFF:base+RUNME_HOOK_OFF+4].hex()}"
    )
    orig_len = struct.unpack(">I", unp[base + RUNME_BLAL_READ_LEN_OFF : base + RUNME_BLAL_READ_LEN_OFF + 4])[0]
    assert orig_len == 0x3AEEB, f"Unexpected orig BLAL read len: {orig_len:#x}"
    orig_end = struct.unpack(">I", unp[base + RUNME_BLAL_END_OFF : base + RUNME_BLAL_END_OFF + 4])[0]
    assert orig_end == 0x3AEEC, f"Unexpected orig BLAL end off: {orig_end:#x}"

    # Inject stub & replace 0x2e4 with bsr.w stub (4 bytes)
    stub = build_runme_loader_stub(RUNME_STUB_OFF, has_audio=has_audio, has_c64=has_c64)
    unp[base + RUNME_STUB_OFF : base + RUNME_STUB_OFF + len(stub)] = stub
    disp = RUNME_STUB_OFF - (RUNME_HOOK_OFF + 2)
    assert -32768 <= disp <= 32767
    unp[base + RUNME_HOOK_OFF : base + RUNME_HOOK_OFF + 4] = struct.pack(">Hh", 0x6100, disp)

    # Update BLAL.FIC read length and even depack-stub base offset
    even_len = (blal_packed_len + 1) & ~1
    assert blal_packed_len <= BLAL_MAX_PACKED, (
        f"Repacked BLAL.FIC too large ({blal_packed_len} > {BLAL_MAX_PACKED})"
    )
    unp[base + RUNME_BLAL_READ_LEN_OFF : base + RUNME_BLAL_READ_LEN_OFF + 4] = struct.pack(">I", blal_packed_len)
    unp[base + RUNME_BLAL_END_OFF : base + RUNME_BLAL_END_OFF + 4] = struct.pack(">I", even_len)
    return bytes(unp)


def write_bytes(buf: bytearray, addr: int, data: bytes):
    off = addr - BLAL_BASE
    assert 0 <= off and off + len(data) <= len(buf), f"Out of bounds write ${addr:06x}"
    buf[off : off + len(data)] = data


def patch_blal(orig_blal: bytes) -> tuple[bytes, bytes]:
    hdr = orig_blal[:32]
    unp = bytearray(haga_68030._c3_unpack(orig_blal))
    assert len(unp) == BLAL_ORIG_UNP_SIZE, f"Unexpected BLAL unpacked size: {len(unp):#x}"

    for addr, exp in EXPECTED_ORIG.items():
        off = addr - BLAL_BASE
        got = bytes(unp[off : off + len(exp)])
        assert got == exp, f"BLAL mismatch at ${addr:06x}: got {got.hex()}, expected {exp.hex()}"

    # Place compact boot trampoline at end of BLAL slack? Better: check slack at $00148a..$0014ad
    # Actually just place trampoline at $0013c0? Wait: check dead FDC code!
    # For Phase 0, hook $000412 (bsr.w $4bc) -> jsr tramp -> bsr $4bc + jsr bl_ste_init
    # Wait: verify $000412 is only 4 bytes! Use a tiny trampoline in dead area $001470?
    # Let's check exact free bytes at $0013f0..$001463 (dead FDC after HAGA patches $1464->rts)
    # Wait: $001464 is patched to rts, so $001466..$0014ad is unreachable? Wait: $14ae is called at $400!
    # Use bytes at $000400 (bsr.w $14ae -> jsr $0bd040? Wait: $14ae runs FIRST, setting vectors & IKBD!)
    # So hook $000412 (4B) -> bsr.w $1466? No, $1466 is inside $1464..$14ad!
    # Safer: use 6 bytes overwriting $000412 (bsr.w $4bc) + wait: $000416 starts main loop!
    # Put our 2-insn trampoline in dead code $0013e0..$001460? Let's verify $0013e0..$001460 is FDC stub.
    # Place compact boot/title trampolines in dead FDC area $001466..$001489
    # (RUNME.TOS patches $001464 to rts; nothing external jumps to $1465..$1489).
    tramp_boot = 0x001466
    tramp_title = 0x001476
    # tramp_boot: jsr JT_INIT; jsr $0004bc; rts (14 bytes)
    # Must call JT_INIT BEFORE $0004bc because $0004bc runs the title screen!
    write_bytes(unp, tramp_boot, jsr_l(JT_INIT) + jsr_l(0x0004BC) + b"\x4e\x75")
    write_bytes(unp, 0x000412, struct.pack(">Hh", 0x6100, tramp_boot - 0x000414))

    # tramp_title: jsr $001f2c; jsr JT_TITLE_CREDIT; rts (14 bytes)
    write_bytes(unp, tramp_title, jsr_l(0x001F2C) + jsr_l(JT_TITLE_CREDIT) + b"\x4e\x75")
    write_bytes(unp, 0x000848, struct.pack(">Hh", 0x6100, tramp_title - 0x00084A))

    # Phase 1 engine hooks (direct 6-byte jmp.l / nop-padded)
    write_bytes(unp, 0x000416, jmp_l_nop(JT_MAIN_LOOP, 10))
    write_bytes(unp, 0x0018CC, jmp_l_nop(JT_VBL_ISR, 10))
    write_bytes(unp, 0x001D64, jmp_l_nop(JT_SIDEBAR, 8))
    write_bytes(unp, 0x001DA6, jmp_l_nop(JT_BG_DRAW, 10))
    write_bytes(unp, 0x001EF4, jmp_l_nop(JT_BLANK, 8))
    write_bytes(unp, 0x0025A0, jmp_l_nop(JT_SPRITE_DRAW, 8))
    write_bytes(unp, 0x003CBA, jmp_l_nop(JT_ROOM_LOAD, 10))
    write_bytes(unp, 0x00472A, jmp_l_nop(JT_IND_BUILT, 8))

    # Phase 2 STE DMA audio hooks
    write_bytes(unp, 0x001A14, jsr_l(JT_VBL_TAIL))
    write_bytes(unp, 0x001A22, jmp_l_nop(JT_SFX_TRIG, 14))
    write_bytes(unp, 0x00A82A, jmp_l(JT_AUDIO_YM))

    # v2.0 hooks: Blitter room tile-stamp, 12-bit Amiga palette, Pause castle minimap, Title key poll
    write_bytes(unp, 0x00B43A, jmp_l(JT_TILE_BLIT))
    write_bytes(unp, 0x000AD4, jmp_l_nop(JT_PALETTE, 16))
    write_bytes(unp, 0x0004B0, jmp_l_nop(JT_PAUSE, 12))
    tramp_tpoll = 0x001486  # right after tramp_title ($1476..$1485, inside dead FDC $1465..$14ad)
    write_bytes(unp, tramp_tpoll, jsr_l(0x005400) + jsr_l(JT_TITLE_POLL) + b"\x4e\x75")
    write_bytes(unp, 0x000AE4, struct.pack(">Hh", 0x6100, tramp_tpoll - 0x000AE6))

    packed = ddpatch.pack_c3(bytes(unp), hdr)
    check = haga_68030._c3_unpack(packed)
    assert check == bytes(unp), "BLAL.FIC C3 round-trip verification FAILED!"
    return bytes(unp), packed


def build(out_dir: Path, dump_work: bool = False) -> dict:
    if out_dir.exists():
        shutil.rmtree(out_dir)
    (out_dir / "FILES").mkdir(parents=True, exist_ok=True)

    # Copy untouched support files
    for name in ("HAGA", "BLACLAMP.PCH", "BLAMP.SWR", "LOG.TXT", "README.TXT"):
        src = ORIG_DIR / name
        if src.exists():
            shutil.copy2(src, out_dir / name)

    # 1. Assemble BLSTE.BIN
    blste = assemble_blste(out_dir / "FILES" / "BLSTE.BIN")

    # 2. Optional Phase 2 audio bank
    has_audio = False
    audio_len = 0
    aud_script = GAME_DIR / "tools" / "build_audio.py"
    if aud_script.exists():
        sys.path.insert(0, str(GAME_DIR / "tools"))
        import build_audio  # type: ignore
        aud_bytes = build_audio.build(out_dir / "FILES" / "BLAUD.BIN")
        has_audio = True
        audio_len = len(aud_bytes)

    # 2b. Optional Tim Follin C64 soundtrack bank (FILES/BLC64.BIN @ $0e3800)
    has_c64 = False
    c64_len = 0
    c64_script = GAME_DIR / "tools" / "build_c64_audio.py"
    c64_d64 = GAME_DIR / "alt" / "c64" / "black lamp.d64"
    if c64_script.exists() and c64_d64.exists():
        sys.path.insert(0, str(GAME_DIR / "tools"))
        import build_c64_audio  # type: ignore
        c64_bytes = build_c64_audio.build(out_dir / "FILES" / "BLC64.BIN")
        has_c64 = True
        c64_len = len(c64_bytes)

    # 3. Patch & repack BLAL.FIC
    orig_blal = (ORIG_DIR / "FILES" / "BLAL.FIC").read_bytes()
    unp_blal, packed_blal = patch_blal(orig_blal)
    (out_dir / "FILES" / "BLAL.FIC").write_bytes(packed_blal)

    # 4. Unpack & patch RUNME.TOS
    orig_runme = (ORIG_DIR / "RUNME.TOS").read_bytes()
    patched_runme = patch_runme(orig_runme, len(packed_blal), has_audio=has_audio, has_c64=has_c64)
    (out_dir / "RUNME.TOS").write_bytes(patched_runme)

    if dump_work:
        WORK_DIR.mkdir(parents=True, exist_ok=True)
        (WORK_DIR / "BLAL_patched.bin").write_bytes(unp_blal)
        (WORK_DIR / "RUNME_patched.tos").write_bytes(patched_runme)

    return {
        "blste_bytes": len(blste),
        "blaud_bytes": audio_len,
        "blc64_bytes": c64_len,
        "blal_orig_packed": len(orig_blal),
        "blal_new_packed": len(packed_blal),
        "blal_unpacked": len(unp_blal),
        "runme_orig": len(orig_runme),
        "runme_patched": len(patched_runme),
        "c3_roundtrip_ok": True,
        "has_audio": has_audio,
        "has_c64": has_c64,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--dump-work", action="store_true")
    args = ap.parse_args()
    info = build(args.out, dump_work=args.dump_work)
    print("BUILD OK:", info)


if __name__ == "__main__":
    main()
