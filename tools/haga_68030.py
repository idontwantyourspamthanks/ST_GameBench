#!/usr/bin/env python3
"""Shared 68030 / TT / Falcon compatibility fixes for PP's HAGA + D15R runtime.

Used by:
  - games/4-released/sensible-player-manager/tools/pmpatch.py
  - games/4-released/player-manager/tools/pmpatch.py
  - games/4-released/kick-off-2/tools/ko2patch.py

What this fixes (verified on Hatari TT 030 TOS 3.06 4MB & Falcon 030 TOS 4.02 14MB):
  1. D15RF.FIC & D15RH.FIC (PP-LZ 'C3' packed TOS runtime):
     Zeroes bits 24-31 of the exception-vector tagging loop (`adda.l #$02000000,a1`
     / `adda.l #$01000000,a1` -> 0). On 68000 those upper bytes were ignored; on a
     32-bit 68030 they jump into unmapped space ($02xxxxxx / $0bxxxxxx) on any
     exception, causing an instant double bus error / reset.
  2. HAGA 68030 PMMU bypass:
     HAGA tries to use a hardcoded 68030 PMMU descriptor trick to remap low RAM
     $000000-$016868 -> $200000-$216868 and adds +$200000 to Fread buffers on TOS 3/4.
     Bypassing the PMMU path makes HAGA use the exact same software low-RAM swap on
     TT/Falcon as on ST/STE/Mega STE, keeping $84.w (trap #1) and Fread buffers valid:
       - HAGA+0x0622: bcs.w $0770 -> bra.w $0770 (skip PMMU teardown on exit)
       - HAGA+0x1050: beq.w $10e8 -> bra.w $10f6 (never add +$200000/+$100000 to Fread buf)
       - HAGA+0x1278: move.b -> bra.s $12da (software low-RAM swap-in)
       - HAGA+0x1372: move.b -> bra.s $13d2 (software low-RAM swap-out)
       - HAGA+0x1862: bcs.s $1890 -> bra.s $1890 (skip PMMU init)
       - Optional HAGA+0x3226: bne.s $3232 -> bra.s $326e (force $081000 cache on
         68030 too, used by PM/SPM so $0b3000-$16bfff stay untouched; KO2 keeps $300100).
  3. RUNME.TOS Falcon VIDEL ST-Low auto-switch:
     Prepends a tiny reloc-free stub before RUNME.TOS's original LZ entry that checks
     _VDO == $00030000 via Supexec and switches VIDEL to ST-Low compatibility mode
     (preserving PAL/NTSC and VGA/RGB bits) before HAGA takes over the machine.
"""
from pathlib import Path
import struct
import subprocess
import tempfile

_C3_HDR = 32


def _c3_unpack(f: bytes) -> bytes:
    assert f[:2] == b"C3", f"not a C3 archive: {f[:4]!r}"
    plen, ulen = struct.unpack(">II", f[2:10])
    src = f[_C3_HDR:]
    out = bytearray()
    i = 0
    while True:
        c = src[i]
        i += 1
        if c == 0:
            break
        if c < 0x80:
            out += src[i : i + c]
            i += c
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
    assert len(out) == ulen and _C3_HDR + i == len(f), (len(out), ulen, _C3_HDR + i, len(f))
    return bytes(out)


def _c3_pack(data: bytes, chain: int = 48) -> bytes:
    n = len(data)
    inf = float("inf")
    best = [inf] * (n + 1)
    best[0] = 0.0
    prev = [None] * (n + 1)
    heads: dict[bytes, list[int]] = {}
    lit_cost = 1.0 + 1.0 / 127.0
    for i in range(n):
        b = best[i]
        if b + lit_cost < best[i + 1]:
            best[i + 1] = b + lit_cost
            prev[i + 1] = (i, 0, 0)
        if i + 3 <= n:
            key = data[i : i + 3]
            cand = heads.get(key)
            if cand:
                lim = min(n - i, 67)
                bl1 = bo1 = bl2 = bo2 = 0
                for p in reversed(cand[-chain:]):
                    off = i - p
                    if off > 65535:
                        break
                    m = 3
                    while m < lim and data[p + m] == data[i + m]:
                        m += 1
                    if off <= 255 and m > bl1:
                        bl1, bo1 = m, off
                    if m > bl2:
                        bl2, bo2 = m, off
                    if bl2 == lim and bl1 == lim:
                        break
                if bl1 >= 3:
                    for ln in range(3, min(bl1, 66) + 1):
                        if b + 2 < best[i + ln]:
                            best[i + ln] = b + 2
                            prev[i + ln] = (i, ln, bo1)
                if bl2 >= 4:
                    for ln in range(4, bl2 + 1):
                        if b + 3 < best[i + ln]:
                            best[i + ln] = b + 3
                            prev[i + ln] = (i, ln, bo2)
            heads.setdefault(key, []).append(i)
    toks = []
    i = n
    while i > 0:
        j, ln, off = prev[i]
        toks.append((j, ln, off))
        i = j
    toks.reverse()
    out = bytearray()
    lit: list[int] = []

    def flush():
        nonlocal lit
        a = lit[0]
        end = lit[-1] + 1
        p = a
        while p < end:
            k = min(127, end - p)
            out.append(k)
            out.extend(data[p : p + k])
            p += k
        lit = []

    for j, ln, off in toks:
        if ln == 0:
            if not lit or lit[-1] == j - 1:
                lit.append(j)
            else:
                flush()
                lit.append(j)
            continue
        if lit:
            flush()
        if off <= 255 and ln <= 66:
            out.append(0x80 | (ln - 3))
            out.append(off)
        else:
            out.append(0xC0 | (ln - 4))
            out += struct.pack(">H", off)
    if lit:
        flush()
    out.append(0)
    return bytes(out)


def _c3_pack_file(orig: bytes, data: bytes) -> bytes:
    body = _c3_pack(data)
    hdr = bytearray(orig[:_C3_HDR])
    hdr[2:6] = struct.pack(">I", len(body))
    hdr[6:10] = struct.pack(">I", len(data))
    return bytes(hdr) + body


D15_VEC_PATCHES = (
    # (filename, text_off_02000000, text_off_01000000)
    ("D15RF.FIC", 0x174, 0x184),
    ("D15RH.FIC", 0x172, 0x182),
)


def patch_d15_fic(files_dir: Path) -> None:
    """Zero 68000-only vector-number upper bytes in D15RF.FIC & D15RH.FIC."""
    for fname, off1, off2 in D15_VEC_PATCHES:
        p = files_dir / fname
        orig = p.read_bytes()
        dec = bytearray(_c3_unpack(orig))
        f1, f2 = 0x1C + off1, 0x1C + off2
        assert dec[f1 : f1 + 4] == bytes.fromhex("02000000"), (
            f"{fname}@{f1:#x}: expected 02000000, got {dec[f1:f1+4].hex()}"
        )
        assert dec[f2 : f2 + 4] == bytes.fromhex("01000000"), (
            f"{fname}@{f2:#x}: expected 01000000, got {dec[f2:f2+4].hex()}"
        )
        dec[f1 : f1 + 4] = b"\x00\x00\x00\x00"
        dec[f2 : f2 + 4] = b"\x00\x00\x00\x00"
        packed = _c3_pack_file(orig, bytes(dec))
        assert _c3_unpack(packed) == bytes(dec), f"{fname} round-trip failed"
        p.write_bytes(packed)
        print(f"Patched {p} (68030 clean vectors: {len(orig)} -> {len(packed)} B)")


def patch_haga_pmmu_bypass(haga: bytearray, *, force_81k: bool) -> list[tuple[int, str, str]]:
    """Return HAGA edits bypassing 68030 PMMU so TT/Falcon use the clean software swap."""
    edits = [
        (0x0622, "6500014c", "6000014c"),  # skip PMMU teardown on exit
        (0x1050, "67000096", "600000a4"),  # bra.w $10f6: never add +$200000/+$100000 to Fread buf
        (0x1278, "123aee09", "6060ee09"),  # bra.s $12da: software low-RAM swap-in
        (0x1372, "123aed0f", "605eed0f"),  # bra.s $13d2: software low-RAM swap-out
        (0x1862, "6530",     "6030"),      # bra.s $1890: skip PMMU init
    ]
    if force_81k:
        # Force $081000 cache buffer on 68030 too (PM/SPM keep $0b3000-$16bfff clear)
        edits.append((0x3226, "660a", "6046"))
    return edits


def patch_haga_nofade() -> list[tuple[int, str, str]]:
    """Return Midwinter pp_nofade HAGA edits skipping the grey palette fade on file I/O.

    Preserves the grey fade when HB+$1f8a != 0 (HAGA's own savestate / exit-to-desktop path).
    """
    return [
        (0x0FFC, "61000168", "6100027a"),  # file service calls HB+$1278 (swap-in) directly
        (0x16D8, "6100fa8c", "6100fb9e"),  # Fsfirst/Fsnext service calls HB+$1278 directly
        (
            0x1460,
            "43fa004622b8007045fafe3821ca007046fc2300323a003643fa003e30015240eb48d2c0",
            "103a0b2867402f38007045fafe3621ca0070323a00383001eb4843fb005c46fc23004e71",
        ),  # return at once when HB+$1f8a == 0, else save $70.w on stack & fade back
        (0x149C, "46fc270021fa000600704e75", "46fc270021df00704e714e75"),  # restore $70.w & rts
    ]


_FALCON_STLOW_SRC = """
falcon_stlow:
        movem.l d0-d2/a0-a2,-(a7)
        pea     .getvdo(pc)
        move.w  #38,-(a7)               ; Supexec
        trap    #14
        addq.l  #6,a7
        cmpi.l  #$00030000,d0           ; Falcon 030?
        bne.s   .done
        move.w  #-1,-(a7)
        move.w  #88,-(a7)               ; VsetMode(-1)
        trap    #14
        addq.l  #4,a7
        andi.w  #$0030,d0               ; preserve PAL ($20) and VGA ($10)
        ori.w   #$0082,d0               ; ST-Low compat (320x200 16-col)
        btst    #4,d0                   ; VGA monitor?
        beq.s   .setm
        ori.w   #$0100,d0               ; VERTFLAG for VGA 60Hz ST-Low
.setm:  move.w  d0,-(a7)
        move.w  #3,-(a7)                ; FALCON_REZ
        move.l  #-1,-(a7)
        move.l  #-1,-(a7)
        move.w  #5,-(a7)                ; VsetScreen
        trap    #14
        lea     14(a7),a7
.done:  movem.l (a7)+,d0-d2/a0-a2
        bra.s   .next
.getvdo:
        moveq   #0,d0
        move.l  $5a0.w,d1
        beq.s   .gv_r
        movea.l d1,a0
.gv_l:  move.l  (a0)+,d1
        beq.s   .gv_r
        move.l  (a0)+,d2
        cmpi.l  #'_VDO',d1
        bne.s   .gv_l
        move.l  d2,d0
.gv_r:  rts
        even
.next:
"""


def patch_runme_falcon_stlow(runme_path: Path) -> None:
    """Prepend reloc-free Falcon VIDEL ST-Low auto-switch stub to RUNME.TOS (reloc=0)."""
    raw = runme_path.read_bytes()
    magic, tsize, dsize, bsize, ssize = struct.unpack(">HIIII", raw[:18])
    assert magic == 0x601A and ssize == 0, f"unexpected TOS header: {raw[:28].hex()}"
    roff = 28 + tsize + dsize + ssize
    assert raw[roff : roff + 4] == b"\x00\x00\x00\x00", "expected reloc=0 RUNME.TOS"
    assert raw[28:32] == bytes.fromhex("4bfafffe"), f"unexpected RUNME entry: {raw[28:32].hex()}"
    with tempfile.TemporaryDirectory() as td:
        src = Path(td) / "stlow.s"
        out = Path(td) / "stlow.bin"
        src.write_text(_FALCON_STLOW_SRC)
        subprocess.run(
            ["vasmm68k_mot", "-Fbin", "-m68000", "-quiet", "-o", str(out), str(src)],
            check=True,
        )
        stub = out.read_bytes()
    assert len(stub) % 2 == 0
    hdr = bytearray(raw[:28])
    struct.pack_into(">I", hdr, 2, tsize + len(stub))
    patched = bytes(hdr) + stub + raw[28:]
    runme_path.write_bytes(patched)
    print(f"Patched {runme_path} (+{len(stub)} B Falcon VIDEL ST-Low auto-switch)")
