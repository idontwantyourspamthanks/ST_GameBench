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
FLOPPY_BSS_OFF = 0x00E400  # verified all-zero BSS loaded to RAM $04d000 by tracks 1..26
PAYLOAD_MAX = 12280  # Leave $0acff8..$0acfff free for 'CHQO' marker
PAYLOAD_BASE = 0x0AA000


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
    """Assemble tiny standalone-floppy boot hook copied from CHQ+$0100 -> RAM $7f8ec.
    Runs AFTER CHQ's Floprd loop loads tracks 1..26 to $40000 and BEFORE copy to $3e4.
    CHQ[$00e400..$0103f7] (all-zero BSS) lands at RAM $04d000..$04eff7."""
    asm = """
        org     $07f8ec
boot_hook:
        cmp.l   #$0b0000,$42e.w         ; require >= 704 KB (1 MB+)
        bcs.s   .skip
        lea     $04d000,a0              ; CHQ[$00e400] loaded by tracks 1..26
        lea     $0aa000,a1
        move.w  #(12280/4)-1,d0
.cp:    move.l  (a0),(a1)+
        clr.l   (a0)+                   ; restore clean zero BSS before copy to $3e4!
        dbra    d0,.cp
        cmp.l   #'CHQP',$0aa000
        bne.s   .skip
        jsr     $0aa004                 ; chq_init
.skip:
        ori.w   #$0700,sr
        bra.w   $07f878                 ; continue original boot sector ($008c)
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
        ; Fread(handle, 12288, $0aa000)
        pea     $0aa000
        move.l  #12288,-(a7)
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
    tick_vbls: int = 0,
    use_triple: bool = True,
    use_decouple: bool = True,
    use_no_delay: bool = True,
    use_road_proj: bool = True,
    use_blt_spr: bool = True,
    use_road_fast: bool = True,
    use_hud_opt: bool = True,
    use_city_opt: bool = True,
    use_bar: bool = True,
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
        | (16 if use_bar else 0)
    )
    struct.pack_into(">HH", payload, 0x08, tick_vbls, cfg_flags)
    struct.pack_into(">H", payload, 0x0E, cfg_flags2)

    def jmp_to(sym: str) -> bytes:
        addr = syms[sym]
        return b"\x4e\xf9" + struct.pack(">I", addr)

    # Write HD payload file + patched unpacked START.TOS loader
    (BUILD_GAME / "CHQPATCH.BIN").write_bytes(payload)
    patch_start_tos(BUILD_GAME / "START.TOS")

    # Read original CHQ (leave Track 0 & BSS untouched in HD build!)
    chq = bytearray((ORIG / "CHQ").read_bytes())

    # Fix 60 Hz lockup at $000f3a (btst #1,$ff820a; bne.b $f42 -> bra.b $f42)
    patch_bytes(
        chq,
        0x0F3A,
        bytes.fromhex("6606"),
        bytes.fromhex("6006"),
        "fix_60hz_lock",
    )

    # Smooth intro/load music on Gamex HD: hook $001a3e (move.l #$1d28,$70.w)
    patch_bytes(
        chq,
        0x1A3E,
        bytes.fromhex("21fc00001d280070"),
        jmp_to("install_gamex_vbl_hook") + b"\x4e\x71",
        "gamex_vbl_hook",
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
        jmp_to("hud_fast_8") + b"\x4e\x71",
        "hud_fast_8",
    )
    patch_bytes(
        chq,
        0x7832,
        bytes.fromhex("7e0f1a1b1c1b0804"),
        jmp_to("hud_fast_16") + b"\x4e\x71",
        "hud_fast_16",
    )
    patch_bytes(
        chq,
        0x76DA,
        bytes.fromhex("7e071a1b1c1b1005"),
        jmp_to("hud_trans_fast") + b"\x4e\x71",
        "hud_trans_fast",
    )

    # Lean kerb hooks inside Ocean's road renderer ($00b088 hoist, $00b23a right, $00b366 left)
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

    # Optional road_proj_fast
    if use_road_proj:
        patch_bytes(
            chq,
            0xAF54,
            bytes.fromhex("7e4b4847223a"),
            jmp_to("road_proj_fast"),
            "road_proj_fast",
        )

    # Milestone 2 hooks (all guarded by cfg_flags2 bit 1 / bit 4!)
    if use_hud_opt:
        patch_bytes(chq, 0x79F8, bytes.fromhex("7e153a1b3c1b"), jmp_to("time_fast"), "time_fast")
        patch_bytes(chq, 0x7E42, bytes.fromhex("203a07d8b0ba07c6"), jmp_to("hud_score_diff") + b"\x4e\x71", "hud_score")
        patch_bytes(chq, 0x7EEA, bytes.fromhex("303a0736b07a0724"), jmp_to("hud_dist_diff") + b"\x4e\x71", "hud_dist")
        patch_bytes(chq, 0x7F20, bytes.fromhex("303a0702b07a06f0"), jmp_to("hud_speed_diff") + b"\x4e\x71", "hud_speed")
        patch_bytes(chq, 0x7F56, bytes.fromhex("45ed738041fa050d"), jmp_to("stage_stamp") + b"\x4e\x71", "stage_stamp")
        patch_bytes(chq, 0x510E, bytes.fromhex("4dfaee3c0c79"), jmp_to("turbo_stamp"), "turbo_stamp")
        patch_bytes(chq, 0x4E56, bytes.fromhex("43fafa9e4df900041e00"), jmp_to("car_xor_b0") + b"\x4e\x71\x4e\x71", "car_xor_b0")
        patch_bytes(chq, 0x4E66, bytes.fromhex("43fafc224df900041e00"), jmp_to("car_xor_b1") + b"\x4e\x71\x4e\x71", "car_xor_b1")
        patch_bytes(chq, 0x4FEE, bytes.fromhex("49faf0b24dfaeef0"), jmp_to("car_comp") + b"\x4e\x71", "car_comp")
        patch_bytes(chq, 0x5042, bytes.fromhex("6b000168dcc0"), jmp_to("zsort_skip"), "zsort_skip")

    # Bottom-dashboard bar layout hooks (cfg_flags2 bit 4 = $0010)
    if use_bar:
        patch_bytes(chq, 0x7CFC, bytes.fromhex("41fa07714dfa08dc"), jmp_to("bar_init_hud") + b"\x4e\x71", "bar_init_hud")
        patch_bytes(chq, 0x7D7C, bytes.fromhex("41fa06f14dfa085c"), jmp_to("bar_init_hud_tunnel") + b"\x4e\x71", "bar_init_hud_tunnel")
        patch_bytes(chq, 0x7DFA, bytes.fromhex("2a7a9af67809"), jmp_to("hud_frame_entry"), "hud_frame_entry")
        patch_bytes(chq, 0x7EAA, bytes.fromhex("45ed19217206"), jmp_to("hud_bonus_pos"), "hud_bonus_pos")
        patch_bytes(chq, 0x7EDC, bytes.fromhex("45ed0ae87201"), jmp_to("hud_time_pos"), "hud_time_pos")
        patch_bytes(chq, 0x50E0, bytes.fromhex("4dfaeeb87200"), jmp_to("siren_top_skip"), "siren_top_skip")
        patch_bytes(chq, 0xB4AC, bytes.fromhex("41e87d0045fa4762"), jmp_to("fork_road_clip") + b"\x4e\x71", "fork_road_clip")
        patch_bytes(chq, 0x10F48, bytes.fromhex("2a7abebe3419"), jmp_to("tunnel_entry_clip"), "tunnel_entry_clip")
        patch_bytes(chq, 0x11F4A, bytes.fromhex("41e87d0045fadcc4"), jmp_to("tunnel_int_clip") + b"\x4e\x71", "tunnel_int_clip")
        patch_bytes(chq, 0x12382, bytes.fromhex("41e87d0045fad88c"), jmp_to("tunnel_exit_clip") + b"\x4e\x71", "tunnel_exit_clip")
        # Bottom sprite clip: y = 200/199 -> 168/167 ($c8/$c7 -> $a8/$a7)
        patch_bytes(chq, 0x538C, bytes.fromhex("b27c00c8"), bytes.fromhex("b27c00a8"), "spr_clip_538c")
        patch_bytes(chq, 0x539C, bytes.fromhex("044100c7"), bytes.fromhex("044100a7"), "spr_clip_539c")
        patch_bytes(chq, 0x5284, bytes.fromhex("b27c00c8"), bytes.fromhex("b27c00a8"), "spr_clip_5284")
        patch_bytes(chq, 0x528E, bytes.fromhex("044100c7"), bytes.fromhex("044100a7"), "spr_clip_528e")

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
        patch_bytes(chq, 0xC75A, bytes.fromhex("227b6014d2c0"), jmp_to("city_blt"), "city_blt")
        patch_bytes(chq, 0xCC68, bytes.fromhex("3f073e39000021ae"), jmp_to("sky_clear_dirty") + b"\x4e\x71", "sky_clear")
        patch_bytes(chq, 0x7F9C, bytes.fromhex("533900010c23"), jmp_to("hud_reset_sky"), "hud_reset")

    # Milestone 4: 2/3x world-rate physics scaling (active ONLY when cfg_tick_vbls == 2)
    patch_bytes(chq, 0x3254, bytes.fromhex("d2826a027200"), jmp_to("phys_speed_step"), "phys_speed_step")
    patch_bytes(chq, 0x87E2, bytes.fromhex("343a203c66084a39"), jmp_to("phys_traf_spd") + b"\x4e\x71", "phys_traf_spd")
    patch_bytes(chq, 0x8B84, bytes.fromhex("b07c3ff06c04d068"), jmp_to("phys_crim_spd") + b"\x4e\x71", "phys_crim_spd")
    patch_bytes(chq, 0x1622, bytes.fromhex("4eb90001b2c2"), jmp_to("phys_score_gate"), "phys_score_gate")
    patch_bytes(chq, 0x32F8, bytes.fromhex("534033c0000039f2"), jmp_to("phys_turbo_gate") + b"\x4e\x71", "phys_turbo_gate")
    patch_bytes(chq, 0x3596, bytes.fromhex("4a436a024441d379000092ba"), jmp_to("phys_steer_scale") + b"\x4e\x71\x4e\x71\x4e\x71", "phys_steer_scale")

    # Triple-buffer flip hook at $29d8
    if use_triple:
        patch_bytes(
            chq,
            0x29D8,
            bytes.fromhex("b03af7c762fa"),
            jmp_to("tb_flip"),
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
        # Also bump static HUD init dirty counters ($7d54 & $7dd2: moveq #2,d0 -> moveq #3,d0)
        for addr, name in [(0x7D54, "hud_init_dirty_7d54"), (0x7DD2, "hud_init_dirty_7dd2")]:
            patch_bytes(chq, addr, bytes.fromhex("7002"), bytes.fromhex("7003"), name)

    # Decoupled fixed-timestep flip hook at $1870 (replaces tst.b $18fa.l)
    if use_decouple:
        patch_bytes(
            chq,
            0x1870,
            bytes.fromhex("4a39000018fa"),
            jmp_to("decouple_flip"),
            "decouple_flip",
        )

    out_chq = BUILD_GAME / "CHQ"
    out_chq.write_bytes(chq)

    # Also build standalone bootable 400 KB floppy image (build/chasehq_floppy.st)
    # Places uncompressed payload in CHQ[$00e400..$0103f7] (all-zero BSS loaded to $04d000).
    floppy = bytearray(chq)
    if any(floppy[FLOPPY_BSS_OFF : FLOPPY_BSS_OFF + PAYLOAD_MAX]):
        raise RuntimeError("CHQ[$00e400..$0103f7] is not empty!")
    floppy[FLOPPY_BSS_OFF : FLOPPY_BSS_OFF + len(payload)] = payload
    boot_orig_88 = bytes(floppy[0x0088:0x008C])
    if boot_orig_88 != bytes.fromhex("007c0700"):
        raise ValueError(f"CHQ boot $0088 mismatch: {boot_orig_88.hex()}")
    if any(floppy[0x0100:0x01FA]):
        raise RuntimeError("CHQ boot sector $0100..$01f9 is not empty!")
    floppy[0x0088:0x008C] = bytes.fromhex("60000076")  # bra.w $0100 ($0088+2+$76=$0100)
    hook = assemble_boot_hook()
    floppy[0x0100 : 0x0100 + len(hook)] = hook
    boot_sec = bytearray(floppy[:512])
    fix_boot_sum(boot_sec, 0x1234)
    floppy[:512] = boot_sec
    out_floppy = BUILD / "chasehq_floppy.st"
    out_floppy.write_bytes(floppy)

    print(
        f"Built {out_chq} & {out_floppy} (payload={len(payload)}/{PAYLOAD_MAX} B, "
        f"floppy_hook={len(hook)} B, tick_vbls={tick_vbls}, flags=${cfg_flags:02x}, flags2=${cfg_flags2:02x}, "
        f"triple={use_triple}, decouple={use_decouple}, road_proj={use_road_proj}, "
        f"road_fast={use_road_fast}, hud_opt={use_hud_opt}, blt_spr={use_blt_spr}, city_opt={use_city_opt}, bar={use_bar})"
    )
    return out_chq


def main() -> None:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("verify")
    b = sub.add_parser("build")
    b.add_argument("--tick-vbls", type=int, default=0, help="0=auto (2 on STE/16MHz+/020+, 3 on ST)")
    b.add_argument("--no-triple", action="store_true")
    b.add_argument("--no-decouple", action="store_true")
    b.add_argument("--no-delay", action="store_true", help="keep original dbra delay")
    b.add_argument("--no-road-proj", action="store_true")
    b.add_argument("--no-road-fast", action="store_true")
    b.add_argument("--no-hud-opt", action="store_true")
    b.add_argument("--no-blt-spr", action="store_true")
    b.add_argument("--no-city-opt", action="store_true")
    b.add_argument("--no-bar", action="store_true", help="keep original 320x200 HUD layout")
    args = ap.parse_args()

    if args.cmd == "verify":
        verify()
    elif args.cmd == "build":
        build(
            tick_vbls=args.tick_vbls,
            use_triple=not args.no_triple,
            use_decouple=not args.no_decouple,
            use_no_delay=not args.no_delay,
            use_road_proj=not args.no_road_proj,
            use_blt_spr=not args.no_blt_spr,
            use_road_fast=not args.no_road_fast,
            use_hud_opt=not args.no_hud_opt,
            use_city_opt=not args.no_city_opt,
            use_bar=not args.no_bar,
        )


if __name__ == "__main__":
    main()
