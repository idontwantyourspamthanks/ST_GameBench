#!/usr/bin/env python3
"""Fire and Ice (PP HAGA) STE enhancement patcher.

Builds a playable tree in build/game/ from originals/FIREICE/ without modifying originals/:
  - Assembles patches/fi_ste.s (org $0a0000) via vasmm68k_mot.
  - Unpacks RUNME.TOS (PP LZ self-extracting PRG) -> plain GEMDOS PRG.
  - Unpacks FILES/FIRA1.FIC (PP-LZ 'C3' container) -> $002000..$033fff ($32000 B).
  - Verifies original bytes at every hook site before patching.
  - Appends fi_ste.bin at $034000 (inside empty zero BSS before map at $036b12).
  - Installs a compact bootstrapper at dead FDC address $004dd8 (after PP's rts at $4dd6)
    and hooks entry $004902 -> copies $034000.. -> $0a0000, zeroes source, calls fi_ste_init.
  - Repacks FILES/FIRA1.FIC ('C3') with exact round-trip verification.
  - Updates RUNME.TOS embedded FIRA1.FIC size (file 0x02d4) and GL.FIC offset (file 0x0304).
  - Copies all other unmodified files from originals/FIREICE/.

Usage:
    python3 tools/fipatch.py [--out DIR] [--dump-work]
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
ORIG_DIR = GAME_DIR / "originals" / "FIREICE"
PATCH_ASM = GAME_DIR / "patches" / "fi_ste.s"
DEFAULT_OUT = GAME_DIR / "build" / "game"
WORK_DIR = GAME_DIR / "work"

sys.path.insert(0, str(BENCH_DIR / "tools"))
sys.path.insert(0, str(BENCH_DIR / "games" / "2-in_progress" / "double-dragon" / "tools"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import pp_depack  # noqa: E402
import ddpatch  # noqa: E402
import amiga_assets  # noqa: E402

FIRA_BASE = 0x002000
FIRA_ORIG_SIZE = 0x032000
PAYLOAD_STAGE_ADDR = 0x034000
PAYLOAD_RUN_ADDR = 0x0A0000
PAYLOAD_MAX_BIN = 0x002B00  # keep strictly below map at $036b12 (11,008 B)
BOOT_ADDR = 0x004DD8        # dead FDC code immediately after PP's rts at $004dd6
ENTRY_ADDR = 0x004902

RUNME_FIRA_SIZE_OFF = 0x02D4
RUNME_GL_LOAD_OFF = 0x0304
RUNME_STAGE_BASE = 0x081000
GL_FILE_SIZE = 5425

# Verified original bytes at every patch site in FIRA1.bin
EXPECTED_ORIG = {
    ENTRY_ADDR: bytes.fromhex("2e4d11c32011"),  # movea.l a5,a7; move.b d3,$2011.w
    BOOT_ADDR: bytes.fromhex("3f3a4e4770ff610003106100048c610003f66600008231fcffff45163cbc00903cbc0190"),
    0x00506C: bytes.fromhex("48e721024df88606"),  # movem.l d2/d7/a6,-(a7); lea $8606.w,a6
    0x005FD8: bytes.fromhex("21fc00005fe20070"),  # move.l #$5fe2,$70.w (permanent VBL install)
    0x006B16: bytes.fromhex("20782190610007e8"),  # movea.l $2190.w,a0; bsr.w $7304 (demo fade-in)
    0x006B2A: bytes.fromhex("08f8000733af"),      # bset.b #7,$33af.w (demo exit)
    0x006DEE: bytes.fromhex("2078219061000510"),  # movea.l $2190.w,a0; bsr.w $7304 (level fade-in)
    0x006E0C: bytes.fromhex("61000906"),          # bsr.w $7714 (normal gameplay loop)
    0x006E18: bytes.fromhex("08f8000733af"),      # bset.b #7,$33af.w (level clear/death exit)
    0x006EE6: bytes.fromhex("08f8000733af"),      # bset.b #7,$33af.w (esc/quit exit)
    0x0073CC: bytes.fromhex("48e73020b0782174"),  # movem.l d2-d3/a2,-(a7); cmp.w $2174.w,d0
    0x007666: bytes.fromhex("08b8000533af"),      # bclr.b #5,$33af.w (end of sub_007634 swap)
    0x008750: bytes.fromhex("2f0820782054"),      # move.l a0,-(a7); movea.l $2054.w,a0
    0x0229E4: bytes.fromhex("323822ca04410120"),  # move.w $22ca.w,d1; subi.w #$120,d1
    0x0265C0: bytes.fromhex("48e73e1c2a782100"),  # movem.l d2-d6/a3-a5,-(a7); movea.l $2100.w,a5
    0x026D1C: bytes.fromhex("48e73e1c2a782100"),  # idx 5 frozen/flash sprite setup
    0x0273FA: bytes.fromhex("48e730184a7822ce"),  # idx 11 night sky stars
    0x02797C: bytes.fromhex("48e73e3e22782100"),  # idx 4 tilemap draw
    0x02B3E2: bytes.fromhex("48e73e1e2a782100"),  # idx 6 fg-occluded sprite setup
    0x0306AA: bytes.fromhex("4238fa1921fc000306d00134"),  # Timer A init
    0x0306F0: bytes.fromhex("204948e7003021c8"),  # init_module (a0,a1)
    0x030762: bytes.fromhex("2f0072ff31c144d0"),  # start_song (d0)
    0x030874: bytes.fromhex("48e710204e474e45"),  # stop_all
    0x0308E4: bytes.fromhex("11c144d611c044d7"),  # set_fade (d0,d1)
    0x030910: bytes.fromhex("48e7300024002601"),  # play_sfx_4ch (d0,d1)
    0x030940: bytes.fromhex("0c0000ff67420c41"),  # play_sfx_1ch (d0,d1)
}

# Jump table offsets at $0a0000
JT_FDC_POLL   = PAYLOAD_RUN_ADDR + 8
JT_FRAME_LOOP = PAYLOAD_RUN_ADDR + 12
JT_SWAP_HOOK  = PAYLOAD_RUN_ADDR + 16
JT_TB_SKY     = PAYLOAD_RUN_ADDR + 28
JT_DRAW_TILES = PAYLOAD_RUN_ADDR + 32
JT_SPR1_SETUP = PAYLOAD_RUN_ADDR + 36
JT_SPR5_SETUP = PAYLOAD_RUN_ADDR + 40
JT_SPR6_SETUP = PAYLOAD_RUN_ADDR + 44
JT_STARS      = PAYLOAD_RUN_ADDR + 48
JT_PLAY_EXIT  = PAYLOAD_RUN_ADDR + 52
JT_CAM_CLAMP  = PAYLOAD_RUN_ADDR + 56
JT_DEMO_LOOP  = PAYLOAD_RUN_ADDR + 60
JT_DEMO_EXIT  = PAYLOAD_RUN_ADDR + 64
JT_WORLD_LOAD = PAYLOAD_RUN_ADDR + 102
JT_SND_INIT   = PAYLOAD_RUN_ADDR + 106
JT_SND_MOD    = PAYLOAD_RUN_ADDR + 110
JT_SND_SONG   = PAYLOAD_RUN_ADDR + 114
JT_SND_STOP   = PAYLOAD_RUN_ADDR + 118
JT_SND_FADE   = PAYLOAD_RUN_ADDR + 122
JT_SND_SFX4   = PAYLOAD_RUN_ADDR + 126
JT_SND_SFX1   = PAYLOAD_RUN_ADDR + 130
JT_VP_SILENCE = PAYLOAD_RUN_ADDR + 134
JT_VP_UPDATE  = PAYLOAD_RUN_ADDR + 138
JT_VP_START   = PAYLOAD_RUN_ADDR + 142
JT_VP_STOP    = PAYLOAD_RUN_ADDR + 146
JT_VBL_INST   = PAYLOAD_RUN_ADDR + 150
JT_PLAY_FADE  = PAYLOAD_RUN_ADDR + 154


def jmp_l(addr: int) -> bytes:
    return struct.pack(">HI", 0x4EF9, addr)


def jsr_l(addr: int) -> bytes:
    return struct.pack(">HI", 0x4EB9, addr)


def jsr_l_nop(addr: int, nbytes: int) -> bytes:
    assert nbytes >= 6 and nbytes % 2 == 0
    return jsr_l(addr) + b"\x4e\x71" * ((nbytes - 6) // 2)


def assemble_payload(out_bin: Path) -> bytes:
    out_bin.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-m68000", "-spaces", "-o", str(out_bin), str(PATCH_ASM)],
        check=True,
    )
    raw = out_bin.read_bytes()
    assert len(raw) <= 0x2C00, (
        f"fi_ste runtime end exceeds STE_SKY_TBL ($0a2c00): {len(raw)} > {0x2C00}"
    )
    data = raw.rstrip(b"\x00")
    if len(data) & 3:
        data += b"\x00" * (4 - (len(data) & 3))
    out_bin.write_bytes(data)
    assert data[:4] == b"FIST", f"Payload missing 'FIST' header magic: {data[:4]!r}"
    assert len(data) <= PAYLOAD_MAX_BIN, (
        f"fi_ste.bin too large to stage below $036b12: {len(data)} > {PAYLOAD_MAX_BIN}"
    )
    return data


def build_bootstrap(payload_len: int) -> bytes:
    """Assemble tiny 68000 bootstrapper at $004dd8 via vasm."""
    assert payload_len % 4 == 0
    longs = payload_len // 4
    asm = f"""
        org     ${BOOT_ADDR:x}
boot_entry:
        movea.l a5,a7               ; original $4902
        move.b  d3,$2011.w          ; original $4904
        movem.l d0/a0-a1,-(a7)
        lea     ${PAYLOAD_STAGE_ADDR:x}.l,a0
        lea     ${PAYLOAD_RUN_ADDR:x}.l,a1
        move.w  #{longs - 1},d0
.cp:    move.l  (a0)+,(a1)+
        dbra    d0,.cp
        lea     ${PAYLOAD_STAGE_ADDR:x}.l,a0
        move.w  #{longs - 1},d0
.clr:   clr.l   (a0)+
        dbra    d0,.clr
        jsr     ${PAYLOAD_RUN_ADDR + 4:x}.l
        movem.l (a7)+,d0/a0-a1
        jmp     ${ENTRY_ADDR + 6:x}.l
"""
    s_path = WORK_DIR / "fi_boot.s"
    b_path = WORK_DIR / "fi_boot.bin"
    s_path.parent.mkdir(parents=True, exist_ok=True)
    s_path.write_text(asm)
    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-m68000", "-spaces", "-o", str(b_path), str(s_path)],
        check=True,
    )
    code = b_path.read_bytes()
    assert len(code) <= 0x90, f"Bootstrap exceeded dead FDC slot: {len(code)} bytes"
    return code


def verify_and_patch(buf: bytearray, ram_addr: int, new_bytes: bytes, label: str = ""):
    off = ram_addr - FIRA_BASE
    if ram_addr in EXPECTED_ORIG:
        exp = EXPECTED_ORIG[ram_addr]
        got = bytes(buf[off : off + len(exp)])
        assert got == exp, f"Byte mismatch at {label} ${ram_addr:06x}: got {got.hex()}, expected {exp.hex()}"
    buf[off : off + len(new_bytes)] = new_bytes


def build(out_dir: Path, dump_work: bool = False) -> dict:
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    payload = assemble_payload(WORK_DIR / "fi_ste.bin")
    boot_code = build_bootstrap(len(payload))

    # 1. Unpack RUNME.TOS
    runme_orig = (ORIG_DIR / "RUNME.TOS").read_bytes()
    runme = bytearray(pp_depack.depack(runme_orig))
    orig_fira_sz = struct.unpack_from(">I", runme, RUNME_FIRA_SIZE_OFF)[0]
    orig_gl_off = struct.unpack_from(">I", runme, RUNME_GL_LOAD_OFF)[0]
    assert orig_fira_sz == 0x1910E, f"Unexpected FIRA1.FIC size in RUNME: {orig_fira_sz:#x}"
    assert orig_gl_off == 0x19118, f"Unexpected GL.FIC offset in RUNME: {orig_gl_off:#x}"

    # 2. Unpack FIRA1.FIC
    fira_orig_path = ORIG_DIR / "FILES" / "FIRA1.FIC"
    hdr, fira_raw = ddpatch.unpack_c3(fira_orig_path.read_bytes())
    assert len(fira_raw) == FIRA_ORIG_SIZE, f"Unexpected FIRA1 unpacked size: {len(fira_raw):#x}"

    if dump_work:
        (WORK_DIR / "RUNME_unpacked.tos").write_bytes(runme)
        (WORK_DIR / "FIRA1_orig.bin").write_bytes(fira_raw)

    # 3. Apply bootstrapper + entry hook + Phase 1-3 hooks
    fira = bytearray(fira_raw)
    verify_and_patch(fira, BOOT_ADDR, boot_code, "bootstrap")
    verify_and_patch(fira, ENTRY_ADDR, jmp_l(BOOT_ADDR), "entry_hook")

    # Wait: $6b1e and $6e0c are 4-byte bsr.w $7714! Redirect sub_007714 directly instead of overwriting 6 bytes!
    # Check $007714: 610017aa 53782328 (8 bytes: bsr.w $8ec0; subq.w #1,$2328.w)
    # Wait: $6b2a, $6e18, $6ee6 are 6-byte bset.b #7,$33af.w -> clean jsr_l!
    # And run_logic_tick calls $8ec0 and subq #1,$2328 directly, so hooking $7714 cleanly handles BOTH $6b1e AND $6e0c!
    # Wait: on STfm fallback ($7714 hook), execute original bsr.w $8ec0; subq.w #1,$2328.w and jmp $771c!
    assert fira[0x7714 - FIRA_BASE : 0x7714 - FIRA_BASE + 8] == bytes.fromhex("610017aa53782328"), "sub_007714 mismatch"
    assert fira[0x006F5C - FIRA_BASE : 0x006F5C - FIRA_BASE + 4] == bytes.fromhex("04410120"), "spawn cam_x clamp mismatch @ $006f5c"
    assert fira[0x023220 - FIRA_BASE : 0x023220 - FIRA_BASE + 4] == bytes.fromhex("323c0108"), "player right clamp mismatch @ $023220"
    assert fira[0x007E6E - FIRA_BASE : 0x007E6E - FIRA_BASE + 4] == bytes.fromhex("06400130"), "draw-rect right bound mismatch @ $007e6e"
    assert fira[0x008170 - FIRA_BASE : 0x008170 - FIRA_BASE + 4] == bytes.fromhex("2078211e"), "map-dirty calc mismatch @ $008170"
    assert fira[0x008188 - FIRA_BASE : 0x008188 - FIRA_BASE + 4] == bytes.fromhex("70128958"), "map-dirty row mismatch @ $008188"
    assert fira[0x008192 - FIRA_BASE : 0x008192 - FIRA_BASE + 4] == bytes.fromhex("700a8950"), "map-dirty col mismatch @ $008192"
    verify_and_patch(fira, 0x00506C, jmp_l(JT_FDC_POLL) + b"\x4e\x71", "fdc_poll")
    verify_and_patch(fira, 0x005FD8, jsr_l_nop(JT_VBL_INST, 8), "vbl_install")
    verify_and_patch(fira, 0x006B16, jsr_l_nop(JT_PLAY_FADE, 8), "demo_fade_in")
    verify_and_patch(fira, 0x006B2A, jsr_l(JT_DEMO_EXIT), "demo_exit")
    verify_and_patch(fira, 0x006DEE, jsr_l_nop(JT_PLAY_FADE, 8), "play_fade_in")
    verify_and_patch(fira, 0x006E18, jsr_l(JT_PLAY_EXIT), "play_exit")
    verify_and_patch(fira, 0x006EE6, jsr_l(JT_PLAY_EXIT), "esc_exit")
    verify_and_patch(fira, 0x0073CC, jmp_l(JT_WORLD_LOAD) + b"\x4e\x71", "world_load")
    verify_and_patch(fira, 0x007666, jsr_l(JT_SWAP_HOOK), "swap_hook")
    verify_and_patch(fira, 0x007714, jmp_l(JT_FRAME_LOOP) + b"\x4e\x71", "frame_loop")
    verify_and_patch(fira, 0x008750, jmp_l(JT_TB_SKY), "tb_sky")
    verify_and_patch(fira, 0x0229E4, jsr_l_nop(JT_CAM_CLAMP, 8), "cam_clamp")
    verify_and_patch(fira, 0x0265C0, jmp_l(JT_SPR1_SETUP) + b"\x4e\x71", "spr1_setup")
    verify_and_patch(fira, 0x026D1C, jmp_l(JT_SPR5_SETUP) + b"\x4e\x71", "spr5_setup")
    verify_and_patch(fira, 0x0273FA, jmp_l(JT_STARS) + b"\x4e\x71", "stars")
    verify_and_patch(fira, 0x02797C, jmp_l(JT_DRAW_TILES) + b"\x4e\x71", "draw_tiles")
    verify_and_patch(fira, 0x02B3E2, jmp_l(JT_SPR6_SETUP) + b"\x4e\x71", "spr6_setup")
    verify_and_patch(fira, 0x0306AA, jmp_l(JT_SND_INIT) + b"\x4e\x71" * 3, "snd_init_ta")
    verify_and_patch(fira, 0x0306F0, jmp_l(JT_SND_MOD) + b"\x4e\x71", "snd_init_mod")
    verify_and_patch(fira, 0x030762, jmp_l(JT_SND_SONG) + b"\x4e\x71", "snd_start_song")
    verify_and_patch(fira, 0x030874, jmp_l(JT_SND_STOP) + b"\x4e\x71", "snd_stop_all")
    verify_and_patch(fira, 0x0308E4, jmp_l(JT_SND_FADE) + b"\x4e\x71", "snd_fade")
    verify_and_patch(fira, 0x030910, jmp_l(JT_SND_SFX4) + b"\x4e\x71", "snd_sfx4")
    verify_and_patch(fira, 0x030940, jmp_l(JT_SND_SFX1) + b"\x4e\x71", "snd_sfx1")

    # Append payload at $034000
    assert len(fira) == PAYLOAD_STAGE_ADDR - FIRA_BASE
    fira.extend(payload)

    if dump_work:
        (WORK_DIR / "FIRA1_patched.bin").write_bytes(fira)

    # 4. Repack FIRA1.FIC with exact round-trip verification
    packed_fira = ddpatch.pack_c3(bytes(fira), hdr)
    _, rt_check = ddpatch.unpack_c3(packed_fira)
    assert rt_check == bytes(fira), "FIRA1.FIC round-trip verification failed!"

    new_fira_sz = len(packed_fira)
    new_gl_off = (new_fira_sz + 15) & ~15
    assert RUNME_STAGE_BASE + new_gl_off + GL_FILE_SIZE < PAYLOAD_RUN_ADDR, (
        f"RUNME staging overlaps ${PAYLOAD_RUN_ADDR:x}: end={RUNME_STAGE_BASE + new_gl_off + GL_FILE_SIZE:#x}"
    )

    struct.pack_into(">I", runme, RUNME_FIRA_SIZE_OFF, new_fira_sz)
    struct.pack_into(">I", runme, RUNME_GL_LOAD_OFF, new_gl_off)

    # 5. Extract Amiga assets (FIAU, FA0..FA7, FAT, FI0) and populate output tree
    fiau, fa_banks, fi0 = amiga_assets.extract_all(
        jt_addrs={
            "silence": JT_VP_SILENCE,
            "update":  JT_VP_UPDATE,
            "start":   JT_VP_START,
            "stop":    JT_VP_STOP,
        }
    )

    if out_dir.exists():
        shutil.rmtree(out_dir)
    shutil.copytree(ORIG_DIR, out_dir)
    (out_dir / "RUNME.TOS").write_bytes(runme)
    (out_dir / "FILES" / "FIRA1.FIC").write_bytes(packed_fira)
    (out_dir / "FILES" / "FI0").write_bytes(fi0)
    (out_dir / "FILES" / "FIAU").write_bytes(fiau)
    for name, blob in fa_banks.items():
        (out_dir / "FILES" / name).write_bytes(blob)
    # Default Music: ON in built config (originals/FI4 ships $2407=0x01; F4 toggles off anytime)
    fi4_path = out_dir / "FILES" / "FI4"
    fi4 = bytearray(fi4_path.read_bytes())
    assert len(fi4) == 166, f"Unexpected FI4 size: {len(fi4)}"
    fi4[163] |= 0x02
    fi4_path.write_bytes(fi4)

    fa_total = sum(len(v) for v in fa_banks.values())
    info = {
        "payload_bytes": len(payload),
        "boot_bytes": len(boot_code),
        "fira_unpacked_bytes": len(fira),
        "fira_packed_orig": orig_fira_sz,
        "fira_packed_new": new_fira_sz,
        "gl_off_new": new_gl_off,
        "staging_end": RUNME_STAGE_BASE + new_gl_off + GL_FILE_SIZE,
        "runme_unpacked_bytes": len(runme),
        "fiau_bytes": len(fiau),
        "fa_total_bytes": fa_total,
    }
    print(
        f"Built {out_dir}: fi_ste={len(payload)} B, boot={len(boot_code)} B, "
        f"FIRA1.FIC={orig_fira_sz}->{new_fira_sz} B (unp {len(fira):#x}), "
        f"stage_end=${info['staging_end']:06x} < ${PAYLOAD_RUN_ADDR:06x}, "
        f"FIAU={len(fiau)} B, FA*={fa_total} B, FI0={len(fi0)} B"
    )
    return info


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--dump-work", action="store_true")
    args = ap.parse_args()
    build(args.out, dump_work=args.dump_work)


if __name__ == "__main__":
    main()
