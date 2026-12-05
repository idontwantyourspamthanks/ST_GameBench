#!/usr/bin/env python3
"""Patch LCP.PRG by appending lcp_core.s to TEXT and updating DRI relocations."""

import os
import struct
import subprocess
import tempfile

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ORIG_PRG = os.path.join(BASE_DIR, "work", "extracted", "LCP.PRG")
PATCH_ASM = os.path.join(BASE_DIR, "patches", "lcp_core.s")


def parse_dri_relocs(rel_bytes: bytes) -> list[int]:
    """Decode DRI PRG relocation table into a sorted list of offsets."""
    if len(rel_bytes) < 4:
        return []
    first = struct.unpack(">I", rel_bytes[:4])[0]
    if first == 0:
        return []
    offsets = [first]
    pos = first
    for b in rel_bytes[4:]:
        if b == 0:
            break
        if b == 1:
            pos += 254
        else:
            pos += b
            offsets.append(pos)
    return offsets


def encode_dri_relocs(offsets: list[int]) -> bytes:
    """Encode a sorted list of unique offsets into a DRI PRG relocation table."""
    if not offsets:
        return b"\x00\x00\x00\x00"
    offsets = sorted(set(offsets))
    out = bytearray(struct.pack(">I", offsets[0]))
    prev = offsets[0]
    for off in offsets[1:]:
        diff = off - prev
        assert diff > 0 and (diff % 2 == 0 or True)
        while diff > 254:
            out.append(1)
            diff -= 254
        out.append(diff)
        prev = off
    out.append(0)
    return bytes(out)


def assemble_patch() -> tuple[bytes, list[int]]:
    """Assemble lcp_core.s as a TOS PRG to extract raw code + its internal relocs."""
    with tempfile.NamedTemporaryFile(suffix=".prg", delete=False) as tf:
        tmp_prg = tf.name
    try:
        subprocess.run(
            ["vasmm68k_mot", "-quiet", "-Ftos", "-o", tmp_prg, PATCH_ASM],
            check=True,
        )
        raw = open(tmp_prg, "rb").read()
    finally:
        if os.path.exists(tmp_prg):
            os.unlink(tmp_prg)

    magic, ptlen, pdlen, pblen, pslen = struct.unpack(">HIIII", raw[:18])
    assert magic == 0x601A
    assert pdlen == 0 and pblen == 0, "Keep all patch data inside TEXT (PC-relative)"
    pcode = raw[28 : 28 + ptlen]
    prelocs = parse_dri_relocs(raw[28 + ptlen + pdlen + pslen :])
    # Ensure even length for alignment
    if len(pcode) & 1:
        pcode += b"\x00"
    return pcode, prelocs


def patch_prg(out_prg: str) -> None:
    raw = open(ORIG_PRG, "rb").read()
    magic, tlen, dlen, blen, slen = struct.unpack(">HIIII", raw[:18])
    assert magic == 0x601A
    prgflags = raw[18:28]

    text = bytearray(raw[28 : 28 + tlen])
    data = bytearray(raw[28 + tlen : 28 + tlen + dlen])
    orig_relocs = parse_dri_relocs(raw[28 + tlen + dlen + slen :])

    pcode, prelocs = assemble_patch()
    patch_base = tlen
    shift = len(pcode)

    # Shift all existing relocated 32-bit values >= tlen (DATA and BSS refs) by +shift
    # Also shift relocation offsets >= tlen (relocations inside DATA) by +shift
    new_relocs = []
    for off in orig_relocs:
        if off < tlen:
            val = struct.unpack(">I", text[off : off + 4])[0]
            if val >= tlen:
                struct.pack_into(">I", text, off, val + shift)
            new_relocs.append(off)
        else:
            doff = off - tlen
            val = struct.unpack(">I", data[doff : doff + 4])[0]
            if val >= tlen:
                struct.pack_into(">I", data, doff, val + shift)
            new_relocs.append(off + shift)

    # Relocate references inside pcode:
    # 1. Any internal relocs from vasmm68k_mot
    # 2. All 82 import/ctx_ptrs slots at offsets 60, 64, ..., 384
    pcode_mut = bytearray(pcode)
    for poff in prelocs:
        val = struct.unpack(">I", pcode_mut[poff : poff + 4])[0]
        if val >= tlen:
            struct.pack_into(">I", pcode_mut, poff, val + shift)
        new_relocs.append(patch_base + poff)
    for imp_off in range(60, 388, 4):
        val = struct.unpack(">I", pcode_mut[imp_off : imp_off + 4])[0]
        if val >= tlen:
            struct.pack_into(">I", pcode_mut, imp_off, val + shift)
        new_relocs.append(patch_base + imp_off)

    # Patch hooks in original TEXT:
    init_addr = patch_base + 0
    read_timers_addr = patch_base + 4
    title_credit_addr = patch_base + 8
    p2_init_addr = patch_base + 12
    p2_render_addr = patch_base + 16
    coro_enable_addr = patch_base + 20
    coro_p2_wait_addr = patch_base + 24
    coro_tick_addr = patch_base + 28
    coro_event_addr = patch_base + 32
    coro_act_addr = patch_base + 36
    coro_guard_body_addr = patch_base + 40
    coro_guard_head_addr = patch_base + 44
    parser_hook_addr = patch_base + 48
    reply_hold_addr = patch_base + 52

    # 1. 0x1513c..0x1517e: replace Super() timer polling with `jsr read_timers.l; bra.b $1517e`
    text[0x1513c:0x1513e] = b"\x4e\xb9"  # jsr abs.l
    struct.pack_into(">I", text, 0x1513e, read_timers_addr)
    new_relocs.append(0x1513e)
    text[0x15142:0x15144] = b"\x60\x3a"  # bra.b $1517e (0x1517e - 0x15144 = 0x3a)

    # 2. 0x06e42..0x06e5c (26 bytes): replace NAME: draw + addq #8,a7 with `jsr title_credit.l; bra.b $06e5c`
    text[0x06e42:0x06e44] = b"\x4e\xb9"  # jsr abs.l
    struct.pack_into(">I", text, 0x06e44, title_credit_addr)
    new_relocs.append(0x06e44)
    text[0x06e48:0x06e4a] = b"\x60\x12"  # bra.b $06e5c (0x06e5c - 0x06e4a = 0x12)

    # 3. 0x055a2..0x055aa (8 bytes): `jsr init_patch.l; nop` (init_patch will jsr $6680 and jmp $6576)
    text[0x055a2:0x055a4] = b"\x4e\xb9"
    struct.pack_into(">I", text, 0x055a4, init_addr)
    new_relocs.append(0x055a4)
    text[0x055a8:0x055aa] = b"\x4e\x71"  # nop

    # 4. 0x056c2: redirect `jsr $167b0.l` target at 0x056c4 to p2_init (reloc already in orig_relocs)
    assert text[0x056c2:0x056c4] == b"\x4e\xb9"
    struct.pack_into(">I", text, 0x056c4, p2_init_addr)

    # 5. 0x155b4..0x155bc (8 bytes): replace `move.w -$2(a6),(a7); bsr.w $1605c` with `jsr p2_render_hook.l; nop`
    assert text[0x155b4:0x155ba] == b"\x3e\xae\xff\xfe\x61\x00"
    text[0x155b4:0x155b6] = b"\x4e\xb9"
    struct.pack_into(">I", text, 0x155b6, p2_render_addr)
    text[0x155ba:0x155bc] = b"\x4e\x71"
    new_relocs.append(0x155b6)

    # 6. 0x05a78..0x05a7e (6 bytes): bypass FDC copy-protection probe (`jsr $22c0.l`)
    #    so HD / empty-Drive-A boots don't hang polling $ff8604. Return d0 = 1 (pass, non-zero!).
    assert text[0x05a78:0x05a7a] == b"\x4e\xb9"
    text[0x05a78:0x05a7e] = b"\x70\x01\x4e\x71\x4e\x71"

    # 7. Cooperative coroutine hooks:
    # Remove old reloc entries inside overwritten instructions
    old_reloc_set = {
        0x05a7A, 0x05ccc, 0x156ac, 0x05cea, 0x0603e, 0x1624c, 0x16654,
        0x15eb2, 0x15ca4,
    }
    new_relocs = [r for r in new_relocs if r not in old_reloc_set]

    # 7a. 0x05cc8..0x05cd0 (8 bytes): `move.w #$5, $44008.l` -> `jsr coro_enable.l; nop`
    assert text[0x05cc8:0x05ccc] == b"\x33\xfc\x00\x05"
    text[0x05cc8:0x05cca] = b"\x4e\xb9"
    struct.pack_into(">I", text, 0x05cca, coro_enable_addr)
    text[0x05cce:0x05cd0] = b"\x4e\x71"
    new_relocs.append(0x05cca)

    # 7b. 0x156aa..0x156b4 (10 bytes): `tst.w $3b9c2.l; beq.w $158e4` -> `jsr coro_p2_wait_hook.l; nop; nop`
    assert text[0x156aa:0x156ac] == b"\x4a\x79"
    text[0x156aa:0x156ac] = b"\x4e\xb9"
    struct.pack_into(">I", text, 0x156ac, coro_p2_wait_addr)
    text[0x156b0:0x156b4] = b"\x4e\x71\x4e\x71"
    new_relocs.append(0x156ac)

    # 7c. 0x15d58..0x15d60 (8 bytes): `bsr.w $15138; addq.w #$1,-$4(a6)` -> `jsr coro_tick_hook.l; nop`
    assert text[0x15d58:0x15d5c] == b"\x61\x00\xf3\xde"
    text[0x15d58:0x15d5a] = b"\x4e\xb9"
    struct.pack_into(">I", text, 0x15d5a, coro_tick_addr)
    text[0x15d5e:0x15d60] = b"\x4e\x71"
    new_relocs.append(0x15d5a)

    # 7d. 0x05ce6..0x05cf0 (10 bytes): `cmpi.w #$ffff,$1b6da.l; beq.b $5d00` -> `jsr coro_event_gate.l; nop; nop`
    assert text[0x05ce6:0x05cea] == b"\x0c\x79\xff\xff"
    text[0x05ce6:0x05ce8] = b"\x4e\xb9"
    struct.pack_into(">I", text, 0x05ce8, coro_event_addr)
    text[0x05cec:0x05cf0] = b"\x4e\x71\x4e\x71"
    new_relocs.append(0x05ce8)

    # 7e. 0x0603c..0x06044 (8 bytes): `move.w $19b9e.l, -$2(a6)` -> `jsr coro_act_gate.l; nop`
    assert text[0x0603c:0x0603e] == b"\x3d\x79"
    text[0x0603c:0x0603e] = b"\x4e\xb9"
    struct.pack_into(">I", text, 0x0603e, coro_act_addr)
    text[0x06042:0x06044] = b"\x4e\x71"
    new_relocs.append(0x0603e)

    # 7f. 0x16248..0x16252 (10 bytes): `cmpi.w #$1,$19b8c.l; beq.b $16248` -> `jsr coro_guard_body.l; nop; nop`
    assert text[0x16248:0x1624c] == b"\x0c\x79\x00\x01"
    text[0x16248:0x1624a] = b"\x4e\xb9"
    struct.pack_into(">I", text, 0x1624a, coro_guard_body_addr)
    text[0x1624e:0x16252] = b"\x4e\x71\x4e\x71"
    new_relocs.append(0x1624a)

    # 7g. 0x16650..0x1665a (10 bytes): `cmpi.w #$1,$19b8e.l; beq.b $16650` -> `jsr coro_guard_head.l; nop; nop`
    assert text[0x16650:0x16654] == b"\x0c\x79\x00\x01"
    text[0x16650:0x16652] = b"\x4e\xb9"
    struct.pack_into(">I", text, 0x16652, coro_guard_head_addr)
    text[0x16656:0x1665a] = b"\x4e\x71\x4e\x71"
    new_relocs.append(0x16652)

    # 8. Parser hook: 0x15eaa..0x15eb6 (12 bytes):
    #    `bsr.w $1721c` (`6100 1370`) + `move.w #$4,$3b9d0.l` (`33fc 0004 0003 b9d0`)
    #    -> `jsr parser_hook.l; nop; nop; nop`
    assert text[0x15eaa:0x15eae] == b"\x61\x00\x13\x70"
    text[0x15eaa:0x15eac] = b"\x4e\xb9"
    struct.pack_into(">I", text, 0x15eac, parser_hook_addr)
    text[0x15eb0:0x15eb6] = b"\x4e\x71\x4e\x71\x4e\x71"
    new_relocs.append(0x15eac)

    # 9. Reply hold hook: 0x15c9e..0x15ca8 (10 bytes):
    #    `bsr.w $16d5a` (`6100 10ba`) + `subq.w #$1,$3b9d0.l` (`5379 0003 b9d0`)
    #    -> `jsr reply_hold_hook.l; nop; nop`
    assert text[0x15c9e:0x15ca4] == b"\x61\x00\x10\xba\x53\x79"
    text[0x15c9e:0x15ca0] = b"\x4e\xb9"
    struct.pack_into(">I", text, 0x15ca0, reply_hold_addr)
    text[0x15ca4:0x15ca8] = b"\x4e\x71\x4e\x71"
    new_relocs.append(0x15ca0)

    new_tlen = tlen + len(pcode_mut)
    hdr = struct.pack(">HIIII", 0x601A, new_tlen, dlen, blen, 0) + prgflags
    out_bytes = hdr + bytes(text) + bytes(pcode_mut) + bytes(data) + encode_dri_relocs(new_relocs)
    os.makedirs(os.path.dirname(out_prg), exist_ok=True)
    with open(out_prg, "wb") as f:
        f.write(out_bytes)
    print(f"Patched LCP.PRG -> {out_prg} (text: {tlen} -> {new_tlen} bytes, relocs: {len(new_relocs)})")


if __name__ == "__main__":
    import sys
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(BASE_DIR, "build", "LCP.PRG")
    patch_prg(out)
