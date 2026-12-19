#!/usr/bin/env python3
"""Chase HQ patch builder (verifies original bytes, never modifies originals/).

Usage:
    python3 tools/chqpatch.py verify
    python3 tools/chqpatch.py build [--tick-vbls 3] [--no-triple] [--no-decouple] [--no-road-proj]
"""
from __future__ import annotations

import argparse
import hashlib
import shutil
import struct
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
ORIG = GAME / "originals" / "CHASEHQ"
PATCH_SRC = GAME / "patches" / "chq_patch.s"
BUILD = GAME / "build"
BUILD_GAME = BUILD / "game"

ORIG_MD5 = {
    "CHASEHQ.PCH": "a5edf242fce489fdf489f715e0263baa",
    "CHQ": "428b58b7223efdfaee1750a37d8ee043",
    "D15R_H5.FIC": "4e8979db3831e41fac874f0a259d764e",
    "GXUT251.PRG": "a11524e0e0dcd77325c33120b7a1d0f6",
    "README.TXT": "c2f5e1b1326aced96ea1a69dcf7d651f",
    "START.TOS": "e32491dde3261193e5dfcfab9c107884",
}

CHQ_RAM_DELTA = 0x101C  # file_offset = ram_addr + $101c for RAM $0003e4..
PAYLOAD_OFFSET = 0x0200  # Track 0 sectors 2..9 (8 sectors = 4096 bytes)
TRACK0_MAX = 4096
PAYLOAD_MAX = 8184  # Leave $0abff8..$0abfff free for 'CHQO' marker
PAYLOAD_BASE = 0x0AA000


def lz_compress(data: bytes) -> bytes:
    """Compact byte-oriented LZ77 compressor matching boot_hook depacker.
    Token byte t:
      0x00       : EOF
      0x01..0x7f : t literal bytes follow
      0x80..0xff : match, len = ((t >> 3) & 15) + 3 (3..18),
                   dist = (((t & 7) << 8) | next_byte) + 1 (1..2048)
    """
    n = len(data)
    out = bytearray()
    lits = bytearray()

    def flush_lits() -> None:
        nonlocal lits
        i = 0
        while i < len(lits):
            chunk = lits[i : i + 127]
            out.append(len(chunk))
            out.extend(chunk)
            i += len(chunk)
        lits = bytearray()

    pos = 0
    while pos < n:
        best_len = 0
        best_dist = 0
        win_start = max(0, pos - 2048)
        max_len = min(18, n - pos)
        if max_len >= 3:
            # Scan backwards for best match (prefer shorter distance on tie)
            for j in range(pos - 1, win_start - 1, -1):
                if data[j] != data[pos]:
                    continue
                l = 1
                while l < max_len and data[j + l] == data[pos + l]:
                    l += 1
                if l > best_len:
                    best_len = l
                    best_dist = pos - j
                    if best_len == 18:
                        break
        if best_len >= 3:
            flush_lits()
            d = best_dist - 1
            out.append(0x80 | ((best_len - 3) << 3) | ((d >> 8) & 7))
            out.append(d & 0xFF)
            pos += best_len
        else:
            lits.append(data[pos])
            pos += 1
    flush_lits()
    out.append(0)
    return bytes(out)


def lz_decompress(comp: bytes) -> bytes:
    out = bytearray()
    i = 0
    while True:
        t = comp[i]
        i += 1
        if t == 0:
            return bytes(out)
        if t < 0x80:
            out.extend(comp[i : i + t])
            i += t
        else:
            length = ((t >> 3) & 15) + 3
            dist = (((t & 7) << 8) | comp[i]) + 1
            i += 1
            for _ in range(length):
                out.append(out[-dist])


def md5(p: Path) -> str:
    return hashlib.md5(p.read_bytes()).hexdigest()


def verify() -> None:
    ok = True
    for name, want in ORIG_MD5.items():
        p = ORIG / name
        if not p.is_file():
            print(f"MISSING: {p}", file=sys.stderr)
            ok = False
            continue
        got = md5(p)
        if got != want:
            print(f"MISMATCH: {name} got={got} want={want}", file=sys.stderr)
            ok = False
    if not ok:
        sys.exit(1)
    print(f"Verified all {len(ORIG_MD5)} original files in {ORIG}")


def fix_boot_sum(sec: bytearray, want: int = 0x1234) -> None:
    sec[510:512] = b"\0\0"
    s = sum(struct.unpack(">256H", bytes(sec))) & 0xFFFF
    struct.pack_into(">H", sec, 510, (want - s) & 0xFFFF)


def patch_bytes(buf: bytearray, ram_addr: int, expected: bytes, replacement: bytes, name: str) -> None:
    off = ram_addr + CHQ_RAM_DELTA
    actual = bytes(buf[off : off + len(expected)])
    if actual != expected:
        raise ValueError(
            f"Patch '{name}' at RAM ${ram_addr:06x} (CHQ+${off:06x}) mismatch:\n"
            f"  got : {actual.hex()}\n  want: {expected.hex()}"
        )
    if len(replacement) != len(expected):
        raise ValueError(f"Patch '{name}' length mismatch: {len(replacement)} != {len(expected)}")
    buf[off : off + len(replacement)] = replacement


def assemble_payload(out_bin: Path, src: Path = PATCH_SRC) -> tuple[bytes, dict[str, int]]:
    out_bin.parent.mkdir(parents=True, exist_ok=True)
    lst_path = out_bin.with_suffix(".lst")
    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-L", str(lst_path), "-o", str(out_bin), str(src)],
        check=True,
    )
    data = out_bin.read_bytes()
    if len(data) > PAYLOAD_MAX:
        raise RuntimeError(f"Payload too large: {len(data)} > {PAYLOAD_MAX} bytes")
    if data[:4] != b"CHQP":
        raise RuntimeError(f"Payload missing CHQP magic: {data[:4]!r}")
    syms: dict[str, int] = {}
    in_syms = False
    for line in lst_path.read_text(errors="ignore").splitlines():
        if line.strip().startswith("Symbols"):
            in_syms = True
            continue
        if in_syms:
            parts = line.split()
            if len(parts) >= 2 and ":" in parts[1]:
                addr_s = parts[1].split(":")[1]
                try:
                    syms[parts[0]] = int(addr_s, 16)
                except ValueError:
                    pass
    return data, syms


def assemble_boot_hook() -> bytes:
    """Assemble the Track 0 boot-sector loader + LZ77 depacker copied from CHQ+$100 -> RAM $7f8ec."""
    asm = """
        org     $07f8ec
boot_hook:
        cmp.l   #$0b0000,$42e.w         ; require >= 704 KB (1 MB+)
        bcs.s   .skip
        move.w  #8,-(a7)                ; count = 8 sectors (4096 bytes compressed)
        clr.w   -(a7)                   ; side = 0
        clr.w   -(a7)                   ; track = 0
        move.w  #2,-(a7)                ; sector = 2 (CHQ+$200)
        clr.w   -(a7)                   ; dev = 0
        clr.l   -(a7)                   ; filler = 0
        pea     $0ac000                 ; compressed staging buffer
        move.w  #8,-(a7)                ; XBIOS Floprd
        trap    #14
        lea     20(a7),a7
        tst.l   d0
        bne.s   .skip
        ; Decompress LZ77 from $0ac000 -> $0aa000
        lea     $0ac000,a0
        lea     $0aa000,a1
.tok:   moveq   #0,d0
        move.b  (a0)+,d0
        beq.s   .done
        bmi.s   .mat
        subq.w  #1,d0
.lit:   move.b  (a0)+,(a1)+
        dbra    d0,.lit
        bra.s   .tok
.mat:   move.w  d0,d1
        lsr.w   #3,d0
        and.w   #15,d0
        addq.w  #2,d0                   ; len - 1 (3..18 -> dbra 2..17)
        and.w   #7,d1
        lsl.w   #8,d1
        move.b  (a0)+,d1
        addq.w  #1,d1                   ; dist (1..2048)
        movea.l a1,a2
        suba.w  d1,a2
.cp:    move.b  (a2)+,(a1)+
        dbra    d0,.cp
        bra.s   .tok
.done:
        cmp.l   #'CHQP',$0aa000
        bne.s   .skip
        jsr     $0aa004                 ; chq_init
.skip:
        ori.w   #$0700,sr
        bra.w   $07f878                 ; return to original boot sector ($008c)
"""
    s_path = BUILD / "boot_hook.s"
    b_path = BUILD / "boot_hook.bin"
    BUILD.mkdir(parents=True, exist_ok=True)
    s_path.write_text(asm)
    subprocess.run(["vasmm68k_mot", "-Fbin", "-o", str(b_path), str(s_path)], check=True)
    data = b_path.read_bytes()
    if len(data) > 0x1FA - 0x100:
        raise RuntimeError(f"boot_hook too big: {len(data)} bytes")
    return data


def assemble_start_stub() -> bytes:
    """Assemble PC-relative Fopen/Fread/Fclose/Supexec loader placed at START.TOS text +$7fd0.
    Hooked at +$0000 via `bsr.w $7fd0` so return addr on stack == base + $0004."""
    asm = """
        org     $007fd0
start_stub:
        move.l  (a7)+,a6                ; a6 = text_base + $0004
        movem.l d0-d7/a0-a6,-(a7)
        ; Fopen("CHQPATCH.BIN", 0)
        clr.w   -(a7)
        pea     .fname(pc)
        move.w  #$3d,-(a7)
        trap    #1
        addq.l  #8,a7
        move.w  d0,d7                   ; handle
        bmi.s   .done
        ; Fread(handle, 8192, $0aa000)
        pea     $0aa000
        move.l  #8192,-(a7)
        move.w  d7,-(a7)
        move.w  #$3f,-(a7)
        trap    #1
        lea     12(a7),a7
        move.l  d0,d6                   ; bytes read
        ; Fclose(handle)
        move.w  d7,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
        cmp.l   #40,d6
        blt.s   .done
        cmp.l   #'CHQP',$0aa000
        bne.s   .done
        ; Supexec(chq_init = $0aa004)
        pea     $0aa004
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
.done:
        movem.l (a7)+,d0-d7/a0-a6
        ; Original START.TOS +$0000..+$000b: pea $cb6(pc); move.w #$26,-(a7); trap #14; addq.l #6,a7
        pea     $000cb2(a6)             ; a6 + $0cb2 == text_base + $000cb6
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
        jmp     $000008(a6)             ; a6 + $0008 == text_base + $00000c
.fname:
        dc.b    'CHQPATCH.BIN',0
        even
"""
    s_path = BUILD / "start_stub.s"
    b_path = BUILD / "start_stub.bin"
    s_path.write_text(asm)
    subprocess.run(["vasmm68k_mot", "-Fbin", "-o", str(b_path), str(s_path)], check=True)
    data = b_path.read_bytes()
    if len(data) > 0x836C - 0x7FD0:
        raise RuntimeError(f"start_stub too big: {len(data)} bytes")
    return data


def patch_start_tos(dst_tos: Path) -> None:
    """Unpack START.TOS via pp_depack.py and splice start_stub at +$7fd0 (hooked at +$0000)."""
    unpacked = BUILD / "start_unpacked.tos"
    subprocess.run(
        [sys.executable, str(GAME.parent.parent.parent / "tools" / "pp_depack.py"), str(ORIG / "START.TOS"), str(unpacked)],
        check=True,
        capture_output=True,
    )
    data = bytearray(unpacked.read_bytes())
    orig_head = bytes(data[0x1C : 0x1C + 12])
    want_head = bytes.fromhex("487a0cb43f3c00264e4e5c8f")
    if orig_head != want_head:
        raise ValueError(f"Unpacked START.TOS +$0000 mismatch: {orig_head.hex()} != {want_head.hex()}")
    if any(data[0x1C + 0x7FD0 : 0x1C + 0x8050]):
        raise RuntimeError("START.TOS +$7fd0 slot is not empty!")
    stub = assemble_start_stub()
    # Replace +$0000..+$0003 with bsr.w $7fd0; fill +$0004..+$000b with NOPs
    data[0x1C : 0x1C + 12] = bytes.fromhex("61007fce4e714e714e714e71")
    data[0x1C + 0x7FD0 : 0x1C + 0x7FD0 + len(stub)] = stub
    dst_tos.write_bytes(data)


def build(
    tick_vbls: int = 3,
    use_triple: bool = True,
    use_decouple: bool = True,
    use_no_delay: bool = True,
    use_road_proj: bool = False,
    use_blt_spr: bool = False,
    use_road_fast: bool = False,
    use_hud_opt: bool = False,
    use_city_opt: bool = False,
) -> Path:
    verify()
    BUILD_GAME.mkdir(parents=True, exist_ok=True)

    # Copy all untouched files (START.TOS is unpacked & hooked below)
    for name in ORIG_MD5:
        if name not in ("CHQ", "START.TOS"):
            shutil.copy2(ORIG / name, BUILD_GAME / name)

    # Assemble payload and patch fixed runtime config header (+$08..+$0f)
    payload_bytes, syms = assemble_payload(BUILD / "chq_patch.bin")
    payload = bytearray(payload_bytes)
    cfg_flags = (1 if use_no_delay else 0) | (2 if use_triple else 0) | (4 if use_decouple else 0)
    cfg_flags2 = (
        (1 if use_road_fast else 0)
        | (2 if use_hud_opt else 0)
        | (4 if use_blt_spr else 0)
        | (8 if use_city_opt else 0)
    )
    struct.pack_into(">HH", payload, 0x08, tick_vbls, cfg_flags)
    struct.pack_into(">H", payload, 0x0E, cfg_flags2)

    def jmp_to(sym: str) -> bytes:
        addr = syms[sym]
        return b"\x4e\xf9" + struct.pack(">I", addr)

    # Write HD payload file + patched unpacked START.TOS loader
    (BUILD_GAME / "CHQPATCH.BIN").write_bytes(payload)
    patch_start_tos(BUILD_GAME / "START.TOS")

    # Read original CHQ
    chq = bytearray((ORIG / "CHQ").read_bytes())

    # 1. Verify Track 0 sectors 2..9 ($200..$11ff) are clean zeros and install LZ77 payload
    if any(chq[PAYLOAD_OFFSET : PAYLOAD_OFFSET + TRACK0_MAX]):
        raise RuntimeError("CHQ Track 0 sectors 2..9 are not empty!")
    comp = lz_compress(bytes(payload))
    if lz_decompress(comp) != bytes(payload):
        raise RuntimeError("LZ77 round-trip verification failed!")
    if len(comp) > TRACK0_MAX:
        print(f"WARNING: compressed Track 0 payload {len(comp)} > {TRACK0_MAX} B (skipping Track 0 write for HD dev build)")
    else:
        chq[PAYLOAD_OFFSET : PAYLOAD_OFFSET + len(comp)] = comp

    # 2. Install boot-sector hook at $0088 -> $0100 ($7f874 -> $7f8ec)
    boot_orig_88 = bytes(chq[0x0088:0x008C])
    if boot_orig_88 != bytes.fromhex("007c0700"):
        raise ValueError(f"CHQ boot $0088 mismatch: {boot_orig_88.hex()}")
    if any(chq[0x0100:0x01FA]):
        raise RuntimeError("CHQ boot sector $0100..$01f9 is not empty!")
    chq[0x0088:0x008C] = bytes.fromhex("60000076")  # bra.w $0100 ($0088+2+$76=$0100)
    hook = assemble_boot_hook()
    chq[0x0100 : 0x0100 + len(hook)] = hook
    boot_sec = bytearray(chq[:512])
    fix_boot_sum(boot_sec, 0x1234)
    chq[:512] = boot_sec

    # 2b. Fix 60 Hz lockup at $000f3a (btst #1,$ff820a; bne.b $f42 -> bra.b $f42)
    patch_bytes(
        chq,
        0x0F3A,
        bytes.fromhex("6606"),
        bytes.fromhex("6006"),
        "fix_60hz_lock",
    )

    # 3. Apply verified code hooks into CHQ (RAM + $101c)
    if use_no_delay:
        patch_bytes(
            chq,
            0x1740,
            bytes.fromhex("303c0bb751c8fffe"),
            bytes.fromhex("4e714e714e714e71"),
            "no_delay",
        )

    # HUD fast plotters (pixel-identical)
    patch_bytes(
        chq,
        0x75D8,
        bytes.fromhex("7e071a1b1c1b0804"),
        jmp_to("jt_hud_fast_8") + b"\x4e\x71",
        "hud_fast_8",
    )
    patch_bytes(
        chq,
        0x7832,
        bytes.fromhex("7e0f1a1b1c1b0804"),
        jmp_to("jt_hud_fast_16") + b"\x4e\x71",
        "hud_fast_16",
    )
    patch_bytes(
        chq,
        0x76DA,
        bytes.fromhex("7e071a1b1c1b1005"),
        jmp_to("jt_hud_trans_fast") + b"\x4e\x71",
        "hud_trans_fast",
    )

    # Lean kerb hooks inside Ocean's road renderer ($00b088 hoist, $00b23a right, $00b366 left)
    # Direct jumps (bypass jt_* bra.w thunks for ~2k cyc/frm free savings!)
    if use_road_fast:
        patch_bytes(
            chq,
            0xB088,
            bytes.fromhex("287a1d6e2a7a1d7a"),
            jmp_to("road_entry") + b"\x4e\x71",
            "road_entry",
        )
        patch_bytes(
            chq,
            0xB23A,
            bytes.fromhex("283210082a321004"),
            jmp_to("rkerb_baked") + b"\x4e\x71",
            "rkerb_baked",
        )
        patch_bytes(
            chq,
            0xB366,
            bytes.fromhex("283230002a323004"),
            jmp_to("lkerb_fast") + b"\x4e\x71",
            "lkerb_fast",
        )
    else:
        patch_bytes(
            chq,
            0xB246,
            bytes.fromhex("4e94b67c0130"),
            jmp_to("jt_stripe_fast_r"),
            "stripe_fast_r",
        )
        patch_bytes(
            chq,
            0xB372,
            bytes.fromhex("4e94b27c0130"),
            jmp_to("jt_stripe_fast_l"),
            "stripe_fast_l",
        )

    # Optional road_proj_fast
    if use_road_proj:
        patch_bytes(
            chq,
            0xAF54,
            bytes.fromhex("7e4b4847223a"),
            jmp_to("jt_road_proj_fast"),
            "road_proj_fast",
        )

    # Optional Milestone 2 hooks (all guarded by cfg_flags2 bit 1!)
    if use_hud_opt:
        patch_bytes(chq, 0x79F8, bytes.fromhex("7e153a1b3c1b"), jmp_to("jt_time_fast"), "time_fast")
        patch_bytes(chq, 0x7E0C, bytes.fromhex("203a080ab0ba07f8"), jmp_to("jt_hud_score") + b"\x4e\x71", "hud_score")
        patch_bytes(chq, 0x7EEA, bytes.fromhex("303a0736b07a0724"), jmp_to("jt_hud_dist") + b"\x4e\x71", "hud_dist")
        patch_bytes(chq, 0x7F20, bytes.fromhex("303a0702b07a06f0"), jmp_to("jt_hud_speed") + b"\x4e\x71", "hud_speed")
        patch_bytes(chq, 0x7F56, bytes.fromhex("45ed738041fa050d"), jmp_to("jt_stage_stamp") + b"\x4e\x71", "stage_stamp")
        patch_bytes(chq, 0x510E, bytes.fromhex("4dfaee3c0c79"), jmp_to("jt_turbo_stamp"), "turbo_stamp")
        patch_bytes(chq, 0x4E56, bytes.fromhex("43fafa9e4df900041e00"), jmp_to("car_xor_b0") + b"\x4e\x71\x4e\x71", "car_xor_b0")
        patch_bytes(chq, 0x4E66, bytes.fromhex("43fafc224df900041e00"), jmp_to("car_xor_b1") + b"\x4e\x71\x4e\x71", "car_xor_b1")
        patch_bytes(chq, 0x4FEE, bytes.fromhex("49faf0b24dfaeef0"), jmp_to("jt_car_comp") + b"\x4e\x71", "car_comp")
        patch_bytes(chq, 0x5042, bytes.fromhex("6b000168dcc0"), jmp_to("zsort_skip"), "zsort_skip")

    # Milestone 3: Unified STE Blitter (all 12 masked sprite routines + caches)
    if use_blt_spr:
        spr_hooks = [
            (0x5B7A, "b07cfff06ff8", "spr_1w_v0"),
            (0x5BDC, "b07cfff06ff8", "spr_1w_v1"),
            (0x5C4E, "b07cfff06ff8", "spr_1w_v2"),
            (0x5CC0, "b07cffe06ff8", "spr_2w_v0"),
            (0x5D54, "b07cffe06ff8", "spr_2w_v1"),
            (0x5E02, "b07cffe06ff8", "spr_2w_v2"),
            (0x5EB0, "b07cffd06ff8", "spr_3w_v0"),
            (0x5F6C, "b07cffd06ff8", "spr_3w_v1"),
            (0x6050, "b07cffd06ff8", "spr_3w_v2"),
            (0x6134, "b07cffc06ff8", "spr_4w_v0"),
            (0x6222, "b07cffc06ff8", "spr_4w_v1"),
            (0x6342, "b07cffc06ff8", "spr_4w_v2"),
        ]
        for addr, orig_hex, name in spr_hooks:
            patch_bytes(chq, addr, bytes.fromhex(orig_hex), jmp_to(name), name)

    # Milestone 3: Cityscape STE Blitter copy + dirty-height sky clear
    if use_city_opt:
        patch_bytes(chq, 0xC75A, bytes.fromhex("227b6014d2c0"), jmp_to("jt_city_blt"), "city_blt")
        patch_bytes(chq, 0xCC68, bytes.fromhex("3f073e39000021ae"), jmp_to("jt_sky_clear") + b"\x4e\x71", "sky_clear")
        patch_bytes(chq, 0x7F9C, bytes.fromhex("533900010c23"), jmp_to("jt_hud_reset"), "hud_reset")

    # Triple-buffer flip hook at $29d8
    if use_triple:
        patch_bytes(
            chq,
            0x29D8,
            bytes.fromhex("b03af7c762fa"),
            jmp_to("jt_tb_flip"),
            "tb_flip",
        )
        # Bump all 5 HUD dirty-check counters from 2 -> 3 so all 3 buffers stay in sync!
        for addr, name in [
            (0x7E1C, "hud_dirty_score"),
            (0x7E52, "hud_dirty_hiscore"),
            (0x7EC4, "hud_dirty_time"),
            (0x7EFA, "hud_dirty_dist"),
            (0x7F30, "hud_dirty_speed"),
        ]:
            # move.b #$2, $860X.l -> move.b #$3, $860X.l
            orig_w = bytes(chq[addr + CHQ_RAM_DELTA : addr + CHQ_RAM_DELTA + 4])
            if orig_w != bytes.fromhex("13fc0002"):
                raise ValueError(f"{name} at ${addr:06x} mismatch: {orig_w.hex()}")
            chq[addr + CHQ_RAM_DELTA + 3] = 0x03

    # Decoupled fixed-timestep flip hook at $1870 (replaces tst.b $18fa.l)
    if use_decouple:
        patch_bytes(
            chq,
            0x1870,
            bytes.fromhex("4a39000018fa"),
            jmp_to("jt_decouple_flip"),
            "decouple_flip",
        )

    out_chq = BUILD_GAME / "CHQ"
    out_chq.write_bytes(chq)
    print(
        f"Built {out_chq} (payload={len(payload)}/{PAYLOAD_MAX} B, lz={len(comp)}/{TRACK0_MAX} B, "
        f"tick_vbls={tick_vbls}, flags=${cfg_flags:02x}, flags2=${cfg_flags2:02x}, "
        f"triple={use_triple}, decouple={use_decouple}, road_proj={use_road_proj}, "
        f"road_fast={use_road_fast}, hud_opt={use_hud_opt}, blt_spr={use_blt_spr}, city_opt={use_city_opt})"
    )
    return out_chq


def main() -> None:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("verify")
    b = sub.add_parser("build")
    b.add_argument("--tick-vbls", type=int, default=3)
    b.add_argument("--no-triple", action="store_true")
    b.add_argument("--no-decouple", action="store_true")
    b.add_argument("--no-delay", action="store_true", help="keep original dbra delay")
    b.add_argument("--road-proj", action="store_true")
    b.add_argument("--road-fast", action="store_true")
    b.add_argument("--hud-opt", action="store_true")
    b.add_argument("--blt-spr", action="store_true")
    b.add_argument("--blt-spr1w", action="store_true", help="alias for --blt-spr")
    b.add_argument("--city-opt", action="store_true")
    args = ap.parse_args()

    if args.cmd == "verify":
        verify()
    elif args.cmd == "build":
        build(
            tick_vbls=args.tick_vbls,
            use_triple=not args.no_triple,
            use_decouple=not args.no_decouple,
            use_no_delay=not args.no_delay,
            use_road_proj=args.road_proj,
            use_blt_spr=args.blt_spr or args.blt_spr1w,
            use_road_fast=args.road_fast,
            use_hud_opt=args.hud_opt,
            use_city_opt=args.city_opt,
        )


if __name__ == "__main__":
    main()
