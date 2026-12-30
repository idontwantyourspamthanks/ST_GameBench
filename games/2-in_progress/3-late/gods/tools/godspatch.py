#!/usr/bin/env python3
"""Gods (PP's Gamex HD build) patch builder & verifier.

Unpacks START.TOS, injects a tiny GEMDOS loader stub in its dead zero run ($804c)
that loads GODSPAT.BIN to $084000, and hooks START.TOS +$0748 (right after Gods
is unpacked into $1000-$21000 and before `jmp $140.w`) to call `jsr $084008`.
"""
from __future__ import annotations

import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
ORIG = GAME / "originals/GODS"
PATCHES = GAME / "patches"
BUILD = GAME / "build/game"
VASM = "vasmm68k_mot"

PB = 0x084000
STUB_OFF = 0x804C
BANNER_HOOK_OFF = 0x0154  # lea $1624(pc),a0; bsr.w $ffa (8 bytes: 41fa 14ce 6100 0ea0)
LOAD_HOOK_OFF = 0x0246    # clr.w -(a7); lea $b4e(pc),a1 (6 bytes: 4267 43fa 0904)
INTRO_HOOK_OFF = 0x06B6   # jmp $2f800.l (6 bytes: 4ef9 0002 f800) - start of GODS intro
STAGE2_HOOK_OFF = 0x0748  # lea $2c58.w,a1; move.w #$4ef9,(a1)+ (6 bytes: 43f8 2c58 32fc)


def lz_unpack(src: bytes) -> bytes:
    out = bytearray()
    i = 0
    while True:
        c = src[i]; i += 1
        if c == 0:
            break
        if c < 0x80:
            out += src[i:i + c]; i += c
            continue
        cnt = c & 0x3F
        if c & 0x40:
            cnt += 3
            off = (src[i] << 8) | src[i + 1]
            i += 2
        else:
            cnt += 2
            off = src[i]
            i += 1
        for _ in range(cnt + 1):
            out.append(out[-off])
    return bytes(out)


def reloc_offsets(prg: bytes) -> set[int]:
    tlen, dlen, slen = struct.unpack(">LLL", prg[2:14])[0], struct.unpack(">L", prg[6:10])[0], struct.unpack(">L", prg[14:18])[0]
    p = 28 + tlen + dlen + slen
    first = struct.unpack(">L", prg[p:p + 4])[0]
    if first == 0:
        return set()
    p += 4
    offs = {first}
    cur = first
    while prg[p] != 0:
        if prg[p] == 1:
            cur += 254
        else:
            cur += prg[p]
            offs.add(cur)
        p += 1
    return offs


def assemble(src_text: str, incdir: Path | None = None) -> bytes:
    with tempfile.TemporaryDirectory() as td:
        s = Path(td) / "in.s"
        o = Path(td) / "out.bin"
        s.write_text(src_text)
        cmd = [VASM, "-Fbin", "-m68000"]
        if incdir:
            cmd += [f"-I{incdir}"]
        cmd += ["-o", str(o), str(s)]
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode != 0:
            raise RuntimeError(f"vasm failed:\n{r.stdout}\n{r.stderr}")
        return o.read_bytes()


def build_start_tos(orig_start: bytes) -> bytes:
    unp = bytearray(lz_unpack(orig_start[28 + 0x106:]))
    tlen = struct.unpack(">L", unp[2:6])[0]
    rels = reloc_offsets(bytes(unp))
    text_base = 28

    # Verify original bytes at hook sites and no relocation overlap
    assert bytes(unp[text_base + BANNER_HOOK_OFF : text_base + BANNER_HOOK_OFF + 8]) == bytes.fromhex("41fa14ce61000ea0"), \
        "Unexpected bytes at START.TOS +$0154"
    assert bytes(unp[text_base + LOAD_HOOK_OFF : text_base + LOAD_HOOK_OFF + 6]) == bytes.fromhex("426743fa0904"), \
        "Unexpected bytes at START.TOS +$0246"
    assert bytes(unp[text_base + INTRO_HOOK_OFF : text_base + INTRO_HOOK_OFF + 6]) == bytes.fromhex("4ef90002f800"), \
        "Unexpected bytes at START.TOS +$06b6"
    assert bytes(unp[text_base + STAGE2_HOOK_OFF : text_base + STAGE2_HOOK_OFF + 6]) == bytes.fromhex("43f82c5832fc"), \
        "Unexpected bytes at START.TOS +$0748"
    for off in range(BANNER_HOOK_OFF, BANNER_HOOK_OFF + 8):
        assert off not in rels, f"Reloc collision at ${off:x}"
    for off in range(LOAD_HOOK_OFF, LOAD_HOOK_OFF + 6):
        assert off not in rels, f"Reloc collision at ${off:x}"
    for off in range(INTRO_HOOK_OFF, INTRO_HOOK_OFF + 6):
        assert off not in rels, f"Reloc collision at ${off:x}"
    for off in range(STAGE2_HOOK_OFF, STAGE2_HOOK_OFF + 6):
        assert off not in rels, f"Reloc collision at ${off:x}"

    # Assemble banner + loader stub at text offset STUB_OFF
    # banner_stub sits at STUB_OFF (+0, 8 bytes), load stub sits at STUB_OFF + 8
    stub_src = f"""
        org     ${STUB_OFF:x}
banner_stub:
        lea     banner_str(pc),a0
        bra.w   $0ffa                   ; Cconws(a0) and return to +$015c
stub:
        movem.l d0-d7/a0-a6,-(a7)
        ; Switch Falcon VIDEL (VGA and RGB) into 320x200 ST-Low compatibility mode
        move.l  $05a0.w,d0
        beq.s   .not_fal
        movea.l d0,a0
.ck_vdo:
        move.l  (a0)+,d0
        beq.s   .not_fal
        move.l  (a0)+,d1
        cmpi.l  #$5f56444f,d0           ; '_VDO'
        bne.s   .ck_vdo
        cmpi.l  #$00030000,d1
        bne.s   .not_fal
        move.w  #-1,-(a7)
        move.w  #$58,-(a7)              ; VsetMode(-1)
        trap    #14
        addq.l  #4,a7
        move.w  d0,d1
        andi.w  #$0030,d0               ; preserve VGA | PAL
        ori.w   #$0082,d0               ; STMODES | BPS4 (320x200 16-col)
        btst    #4,d1                   ; VGA?
        beq.s   .fal_rgb
        ori.w   #$0100,d0               ; VERTFLAG (line-doubled on VGA)
.fal_rgb:
        move.w  d0,-(a7)
        move.w  #3,-(a7)
        move.l  #-1,-(a7)
        move.l  #-1,-(a7)
        move.w  #5,-(a7)                ; VsetScreen(-1, -1, 3, mode)
        trap    #14
        lea     14(a7),a7
.not_fal:
        ; Lock 50 Hz PAL immediately (prevents 60 Hz US TOS 2.06 on Mega STE desyncing intro)
        move.w  #1,$0448.w
        move.b  #2,$ffff820a.w
        clr.w   -(a7)                   ; mode 0 = read-only
        pea     fname(pc)
        move.w  #$3d,-(a7)              ; Fopen
        trap    #1
        addq.l  #8,a7
        move.w  d0,d7
        bmi.w   .fail
        pea     ${PB:x}.l               ; dest = $084000
        pea     $4000.l                 ; max 16 KB
        move.w  d7,-(a7)
        move.w  #$3f,-(a7)              ; Fread
        trap    #1
        lea     12(a7),a7
        move.w  d7,-(a7)
        move.w  #$3e,-(a7)              ; Fclose
        trap    #1
        addq.l  #4,a7
        cmpi.l  #$47445350,${PB:x}.l    ; 'GDSP' magic?
        bne.w   .fail
        ; Patch START.TOS +$06fa (6 bytes: jmp $76000.l -> jmp $08400c.l for Nation 12 DMA intro music)
        lea     ${INTRO_HOOK_OFF:x}(pc),a0
        move.w  #$4ef9,(a0)+            ; jmp $08400c.l
        move.l  #${PB + 12:x},(a0)+

        ; Patch START.TOS +$0748 (8 bytes: lea $2c58.w,a1; move.w #$4ef9,(a1)+)
        lea     ${STAGE2_HOOK_OFF:x}(pc),a0
        move.w  #$4eb9,(a0)+            ; jsr $084008.l
        move.l  #${PB + 8:x},(a0)+
        move.w  #$4e71,(a0)             ; nop (clears leftover #$4ef9 immediate!)

        ; Flush Mega STE 8 KB CPU cache ($ffff8e21.b bit 0) if present so 16 MHz Mega STE
        ; executes our newly patched +$06fa and +$0748 hooks (bus-error safe on non-MSTE!)
        move.l  $8.w,a2
        lea     .no_mste(pc),a0
        move.l  a0,$8.w
        movea.l a7,a3
        move.b  $ffff8e21.w,d0
        move.b  d0,d1
        bclr    #0,d1
        move.b  d1,$ffff8e21.w
        nop
        move.b  d0,$ffff8e21.w
.no_mste:
        movea.l a3,a7
        move.l  a2,$8.w

        ; Flush 68020/030/040/060 I+D caches (cookie-free, illegal/line-F guarded)
        movea.l a7,a3
        movea.l $10.w,a1
        movea.l $2c.w,a2
        lea     .cf_trap(pc),a0
        move.l  a0,$10.w
        move.l  a0,$2c.w
        moveq   #0,d1
        dc.w    $4e7a,$0002             ; movec cacr,d0
        moveq   #1,d1
        dc.w    $f4f8                   ; cpusha bc
        bra.s   .cf_done
.cf_trap:
        movea.l a3,a7
        tst.w   d1
        beq.s   .cf_done
        ori.w   #$0808,d0
        dc.w    $4e7b,$0002             ; movec d0,cacr
.cf_done:
        move.l  a1,$10.w
        move.l  a2,$2c.w

        ; Load SFX bank to proven safe $0a2200 (1MB & 2MB+) and 2 MB+ intro music:
        ;   - 1 MB STE: keeps original full-length ST intro music (50 Hz PAL), plus
        ;     STE Tier 2 gameplay + full Amiga DMA in-game SFX (GODSSFXL.BIN).
        ;   - 2 MB+ STE/MegaSTE: probe $128000 bus-error-safely; if RAM exists, load
        ;     GODSMUSH.BIN -> $128000 ($128000..$185df4 = 384.5 KB, 100% untouched on TOS 1.62 & 2.06!)
        clr.w   ${PB + 16:x}.l          ; has_2mb = 0
        move.l  $8.w,a2
        lea     .no_2mb(pc),a0
        move.l  a0,$8.w
        movea.l a7,a3
        move.w  $00128000.l,d0
        move.w  #$a55a,$00128000.l
        cmpi.w  #$a55a,$00128000.l
        bne.s   .no_2mb
        move.w  d0,$00128000.l
        move.w  #1,${PB + 16:x}.l       ; has_2mb = 1!
.no_2mb:
        movea.l a3,a7
        move.l  a2,$8.w

        lea     fname_sfxl(pc),a4
        movea.l #$000a2200,a5
        move.l  #$00009e00,d6
        bsr.w   .load_file

        tst.w   ${PB + 16:x}.l
        beq.w   .fail
        lea     fname_mush(pc),a4
        movea.l #$00128000,a5
        move.l  #$0005e000,d6           ; max 376 KB ($128000..$185fff, below intro $186000)
        bsr.w   .load_file
        bra.w   .fail

        ; Runtime writes observed at text +$820e..+$8221 during Gamex loading.
        ; Keep both the Fread return path and filenames beyond this workspace.
        dcb.b   $8250-*,0
.load_file:
        clr.w   -(a7)
        move.l  a4,-(a7)
        move.w  #$3d,-(a7)              ; Fopen
        trap    #1
        addq.l  #8,a7
        move.w  d0,d7
        bmi.s   .lf_ret
        move.l  a5,-(a7)
        move.l  d6,-(a7)
        move.w  d7,-(a7)
        move.w  #$3f,-(a7)              ; Fread
        trap    #1
        lea     12(a7),a7
        move.w  d7,-(a7)
        move.w  #$3e,-(a7)              ; Fclose
        trap    #1
        addq.l  #4,a7
.lf_ret:
        rts
.fail:
        movem.l (a7)+,d0-d7/a0-a6
        movea.l (a7)+,a0
        clr.w   -(a7)
        lea     $0b4e(pc),a1
        jmp     (a0)
fname:
        dc.b    "GODSPAT.BIN",0
fname_sfxl:
        dc.b    "GODSSFXL.BIN",0
fname_mush:
        dc.b    "GODSMUSH.BIN",0
banner_str:
        dc.b    $1b,"HPress  L for unlimited lives",13,10
        dc.b    "Press S for unlimited stamina",13,10,13,10
        dc.b    "STe Tier 2 + Amiga DMA Audio",13,10
        dc.b    "enhanced by dad_prg v1.1",0
        even
"""
    stub_bin = assemble(stub_src)
    assert stub_bin[0x820E - STUB_OFF:0x8250 - STUB_OFF] == bytes(0x42), "Gamex workspace overlap"
    assert len(stub_bin) <= (0x83EA - STUB_OFF), f"Stub too big: {len(stub_bin)}"
    assert all(b == 0 for b in unp[text_base + STUB_OFF : text_base + STUB_OFF + len(stub_bin)]), \
        "Non-zero bytes in START.TOS stub area!"
    for off in range(STUB_OFF, STUB_OFF + len(stub_bin)):
        assert off not in rels, f"Reloc collision in stub at ${off:x}"

    unp[text_base + STUB_OFF : text_base + STUB_OFF + len(stub_bin)] = stub_bin
    # Replace +$0154 (8 bytes) with: bsr.w banner_stub (4 bytes) + nop + nop
    bdisp = STUB_OFF - (BANNER_HOOK_OFF + 2)
    unp[text_base + BANNER_HOOK_OFF : text_base + BANNER_HOOK_OFF + 8] = struct.pack(">HhHH", 0x6100, bdisp, 0x4E71, 0x4E71)
    # Replace +$0246 (6 bytes) with: bsr.w stub (STUB_OFF + 8) + nop (2 bytes)
    disp = (STUB_OFF + 8) - (LOAD_HOOK_OFF + 2)
    hook_bytes = struct.pack(">HhH", 0x6100, disp, 0x4E71)
    unp[text_base + LOAD_HOOK_OFF : text_base + LOAD_HOOK_OFF + 6] = hook_bytes
    return bytes(unp)


def build(stage2_src: Path | None = None) -> None:
    stage2_src = stage2_src or (PATCHES / "stage2.s")
    pat_bin = assemble(stage2_src.read_text(), incdir=PATCHES)
    assert pat_bin[:4] == b"GDSP", "GODSPAT.BIN missing GDSP magic"
    assert len(pat_bin) <= 0x4000, f"GODSPAT.BIN too big: {len(pat_bin)}"

    start_bin = build_start_tos((ORIG / "START.TOS").read_bytes())

    if BUILD.exists():
        shutil.rmtree(BUILD)
    shutil.copytree(ORIG, BUILD)
    (BUILD / "START.TOS").write_bytes(start_bin)
    (BUILD / "GODSPAT.BIN").write_bytes(pat_bin)
    import build_sfx, build_music
    build_sfx.main()
    build_music.main()
    print(f"Built {BUILD}: START.TOS ({len(start_bin)} B), GODSPAT.BIN ({len(pat_bin)} B)")


if __name__ == "__main__":
    build()
