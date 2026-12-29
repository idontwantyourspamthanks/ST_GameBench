#!/usr/bin/env python3
"""F-19 Stealth Fighter (PP HAGA) Round 1 Enhancement Patcher.

Builds a playable tree in build/game/ from originals/F19SF/ without modifying originals/:
  - Assembles patches/f19_ste.s (org $0b3000) via vasmm68k_mot.
  - Builds FILES/F19STE containing:
      * $0b3000..$0b4fff  f19_ste.bin (code, state, jump table)
      * $0b5000..$0b53ff  edge_recip_tbl (256 x long: ceil(2^32 / dy), 0-mismatch)
      * $0b6000..$0c5fff  zero placeholder (recip_z_hi_tbl built at init if OPT_PROJ_LUT)
      * $0c6000..         5 resampled 6,258 Hz 8-bit signed STE DMA SFX + descriptor table
  - Unpacks RUNME.TOS (PP LZ self-extracting PRG) -> plain GEMDOS PRG:
      * Prepends reloc-free TOS boot stub (cookie probe, 60 Hz check, Falcon VIDEL ST-Low
        auto-switch, Fopen/Fread/Fclose of FILES\\F19STE into $0b3000, 030 cache flush)
        and shifts RUNME's relocation table + relocated TEXT longwords cleanly.
      * Moves the 68000 4 MB whole-image cache (RUNME+0x02f6) to $280100 (keeps $300100 on 68020+).
      * Calls f19_ste_init ($0b3004) right before jmp $1000.w (RUNME+0x044e).
  - Verifies original bytes at every patch site and patches copies of FILES/F1A & FILES/F23.
  - Copies remaining unmodified files verbatim from originals/F19SF/.

Usage:
    python3 tools/f19patch.py verify
    python3 tools/f19patch.py build [--out build/game] [--only LIST] [--with-lut] [--with-blt]
    python3 tools/f19patch.py live --out work/live/round1 [--only LIST] [--with-lut] [--with-blt]
"""
from __future__ import annotations

import argparse
import json
import shutil
import struct
import subprocess
import sys
from pathlib import Path

VERSION = "1.0"

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = GAME_DIR.parents[2]
ORIG_DIR = GAME_DIR / "originals" / "F19SF"
PATCH_ASM = GAME_DIR / "patches" / "f19_ste.s"
UI_ASM = GAME_DIR / "patches" / "f19_ui.s"
CAM_ASM = GAME_DIR / "patches" / "f19_cam.s"
AC_ASM = GAME_DIR / "patches" / "f19_ac.s"
M6_ASM = GAME_DIR / "patches" / "f19_m6.s"
F19M6_ADDR = 0x0A3980
F19M6_MAX = 0x0680          # $0a3980..$0a3fff (1,664 B inside FILES/F19CAR tail)
CAM_DIR = GAME_DIR / "work" / "cam"
WORK_DIR = GAME_DIR / "work"
DEFAULT_OUT = GAME_DIR / "build" / "game"

sys.path.insert(0, str(BENCH_DIR / "tools"))
sys.path.insert(0, str(GAME_DIR / "tools"))
import pp_depack  # noqa: E402
import build_f117a_audio as f117a_aud  # noqa: E402
import build_f117a_models as f117a_mod  # noqa: E402
import build_f117a_worlds as f117a_wld  # noqa: E402

# Memory layout (unified 1 MB-14 MB map; leaves $0db000..$0fffff = 148 KB free on 1 MB)
F19CAR_ADDR = 0x0A2000
F19CAR_MAX = 0x2000         # $0a2000..$0a3fff (8 KB resident carrier battle group kit)
F19CAR_STAGE_ADDR = 0x0AC000  # $0ac000..$0adfff (temp boot staging above F19STE, below VOL_TBL)
PAYLOAD_BASE = 0x0A4000
PAYLOAD_MAX = 0x3000        # $0a4000..$0a6fff (12 KB)
RECIP_Z_ADDR = 0x0A7000     # 32 KB (flight LUT / ov0 streaming scratch)
VOL_TBL_ADDR = 0x0AF000
EDGE_RECIP_ADDR = 0x0B0000
SPAN_L_ADDR = 0x0B0400
SPAN_R_ADDR = 0x0B0A00
AC_TBL_ADDR = 0x0B48C0
F19SFX_ADDR = 0x0B5000
F19UI_ADDR = 0x0C0500
F19UI_MAX = 0x0F00          # $0c0500..$0c13ff (3,840 B gap between F19SFX & F19MUS)
F19MUS_ADDR = 0x0C1400
F19MOD_ADDR = 0x0D5000
F19MOD_MAX = 0x4000         # $0d5000..$0d8fff (16,384 B)
F19CAM_ADDR = 0x0D9000
F19CAM_MAX = 0x2000         # $0d9000..$0dafff (8 KB resident; maps/thumbs/strs stream from F23!)

# Option bits (matches patches/f19_ste.s)
OPT_DMA = 1 << 0
OPT_BLT = 1 << 1
OPT_PROJ_LUT = 1 << 2
OPT_CLOCK60 = 1 << 3
OPT_CREDIT = 1 << 4
OPT_F117_MODEL = 1 << 5
OPT_STE_PAL = 1 << 6
OPT_PAUSE_MENU = 1 << 7

# Fixed jump table entries at $0b3028
JT = {
    "ym_init":      PAYLOAD_BASE + 0x28,
    "ym_timerc":    PAYLOAD_BASE + 0x2C,
    "ym_noise_on":  PAYLOAD_BASE + 0x30,
    "ym_noise_off": PAYLOAD_BASE + 0x34,
    "credit":       PAYLOAD_BASE + 0x38,
    "pcm_start":    PAYLOAD_BASE + 0x3C,
    "vbl_pcm_poll": PAYLOAD_BASE + 0x40,
    "span_fill":    PAYLOAD_BASE + 0x44,
    "span2_edge":   PAYLOAD_BASE + 0x48,
    "edge_div_b":   PAYLOAD_BASE + 0x4C,
    "edge_div_a":   PAYLOAD_BASE + 0x50,
    "mat_22cb0":    PAYLOAD_BASE + 0x54,
    "mat_23874":    PAYLOAD_BASE + 0x58,
    "mat_23d66":    PAYLOAD_BASE + 0x5C,
    "pt_proj":       PAYLOAD_BASE + 0x60,
    "proj_3d":       PAYLOAD_BASE + 0x64,
    "sky_clear":     PAYLOAD_BASE + 0x68,
    "edge_scan":     PAYLOAD_BASE + 0x6C,
    "mat_21e9c":     PAYLOAD_BASE + 0x70,
    "terrain_accum":     PAYLOAD_BASE + 0x74,
    "title_music_start": PAYLOAD_BASE + 0x78,
    "menu_to_flight":    PAYLOAD_BASE + 0x7C,
    "flight_enter":      PAYLOAD_BASE + 0x80,
    "flight_exit":       PAYLOAD_BASE + 0x84,
}

# File-to-RAM mappings
F1A_RAM_BIAS = 0x400        # f1a_off = ram_addr + 0x400 (RUNME seeks $1400, loads to $1000)
F23_DELTA = 0x1EDC8         # f23_off = ram_addr - 0x1edc8

# PCM SFX table (RAM addresses inside F23)
PCM_TBL_RAM = 0x057D52
PCM_LOOP_RAM = 0x05C914
PCM_SRC_RATE = 4915.2       # 2,457,600 / 100 / 5
PCM_DST_RATE = 6258.0       # STE DMA $80 mono 6,258 Hz
YM_LUT_RAM = 0x007178       # in F1A

DEFAULT_FEATURES = ["ym", "clock60", "credit", "span", "edge", "matrix", "dma", "f117_model", "ste_pal", "pause_menu", "ai", "campaign", "aircraft_id"]

# In-place 114-byte replacement for the 4 identical 3x3 matrix blocks ($216fc, $218ba, $21a92, $21c6a)
MAT_INLINE_ASM = """
        lea     $020424.l,a4            ; 6B (a4 immediately overwritten right after block)
        move.w  d3,$12(a4)              ; 4B -> $20436
        add.w   d0,d0                   ; 2B
        add.w   d1,d1                   ; 2B
        add.w   d2,d2                   ; 2B
        move.w  d0,d4                   ; 2B
        move.w  d1,d5                   ; 2B
        move.w  d2,d6                   ; 2B
        muls.w  0(a4),d0                ; 4B -> $20424
        muls.w  6(a4),d1                ; 4B -> $2042a
        muls.w  12(a4),d2               ; 4B -> $20430
        add.l   d1,d0                   ; 2B
        add.l   d2,d0                   ; 2B
        move.l  d0,$2a(a4)              ; 4B -> $2044e
        movea.l d0,a1                   ; 2B
        move.w  d4,d0                   ; 2B
        move.w  d5,d1                   ; 2B
        move.w  d6,d2                   ; 2B
        muls.w  2(a4),d0                ; 4B -> $20426
        muls.w  8(a4),d1                ; 4B -> $2042c
        muls.w  14(a4),d2               ; 4B -> $20432
        add.l   d1,d0                   ; 2B
        add.l   d2,d0                   ; 2B
        move.l  d0,$2e(a4)              ; 4B -> $20452
        movea.l d0,a2                   ; 2B
        muls.w  4(a4),d4                ; 4B -> $20428
        muls.w  10(a4),d5               ; 4B -> $2042e
        muls.w  16(a4),d6               ; 4B -> $20434
        add.l   d5,d4                   ; 2B
        add.l   d6,d4                   ; 2B
        move.l  d4,$32(a4)              ; 4B -> $20456
        movea.l d4,a3                   ; 2B
"""

# In-place 84-byte replacement for MFD radar 3x3 matrix ($0305a8..$0305fb)
MFD_MAT_INLINE_ASM = """
        org     $0305a8
        move.l  a0,-(a7)
        lea     $03067a(pc),a0
        move.w  d0,d4
        move.w  d1,d5
        move.w  d2,d6
        muls.w  0(a0),d0
        muls.w  6(a0),d1
        muls.w  12(a0),d2
        add.l   d1,d0
        add.l   d2,d0
        move.l  d0,d3
        move.w  d4,d0
        move.w  d5,d1
        move.w  d6,d2
        muls.w  2(a0),d0
        muls.w  8(a0),d1
        muls.w  14(a0),d2
        add.l   d1,d0
        add.l   d2,d0
        move.l  d0,d1
        muls.w  4(a0),d4
        muls.w  10(a0),d5
        muls.w  16(a0),d6
        add.l   d5,d4
        add.l   d6,d4
        move.l  d4,d2
        movea.l (a7)+,a0
"""

# Pre-HAGA reloc-free TOS boot stub prepended to unpacked RUNME.TOS
BOOT_STUB_ASM = f"""
f19_boot_stub:
        movem.l d0-d7/a0-a6,-(a7)

        ; Save cookie info & 50/60 Hz state via Supexec
        pea     .probe_hw(pc)
        move.w  #38,-(a7)               ; Supexec
        trap    #14
        addq.l  #6,a7

        ; Load FILES\\F19STE -> $0b3000 (code + 4 KB LUTs + f19_ui.bin <= $6000 B)
        lea     .f19ste_path(pc),a4
        lea     .f19ste_alt(pc),a5
        move.l  #${PAYLOAD_BASE:x},d5
        move.l  #$6000,d6
        bsr.w   .load_file

        ; Load FILES\\F19SFX -> $0c4000 (<= $b500 B = 46,336 B max before f19_ui.bin)
        lea     .f19sfx_path(pc),a4
        lea     .f19sfx_alt(pc),a5
        move.l  #${F19SFX_ADDR:x},d5
        move.l  #$b500,d6
        bsr.w   .load_file

        ; Load FILES\\F19MUS -> $0d0400 (<= $13c00 B = 80,896 B max before F19MOD)
        lea     .f19mus_path(pc),a4
        lea     .f19mus_alt(pc),a5
        move.l  #${F19MUS_ADDR:x},d5
        move.l  #$13c00,d6
        bsr.w   .load_file

        ; Load FILES\\F19MOD -> $0e4000 (<= $4000 B = 16,384 B F-117A + enemy 3D models)
        lea     .f19mod_path(pc),a4
        lea     .f19mod_alt(pc),a5
        move.l  #${F19MOD_ADDR:x},d5
        move.l  #${F19MOD_MAX:x},d6
        bsr.w   .load_file

        ; Load FILES\\F19CAM -> $0d9000 (<= $2000 B resident 9-theater tables + MIRAGE/MIG21, ALL RAM >= 1 MB!)
        lea     .f19cam_path(pc),a4
        lea     .f19cam_alt(pc),a5
        move.l  #${F19CAM_ADDR:x},d5
        move.l  #${F19CAM_MAX:x},d6
        bsr.w   .load_file

        ; Load FILES\\F19CAR -> staged at $0ac000 (above F19STE, copied to $0a2000 by f19_ste_init)
        lea     .f19car_path(pc),a4
        lea     .f19car_alt(pc),a5
        move.l  #${F19CAR_STAGE_ADDR:x},d5
        move.l  #${F19CAR_MAX:x},d6
        bsr.w   .load_file

        ; Pre-load 5-theater thumbnail pack from FILES\\F23 -> staging $0b1000..$0b47ff
        ; (moved to CAM_SCRATCH $0a7000 by fn_init_car after f19_ste_init unpacks F19STE)
        ; so the first Theater Select hover never invokes HAGA disk I/O mid-joystick-move.
        lea     ${F19CAM_ADDR:x}.l,a0
        cmpi.l  #'F19C',(a0)
        bne.s   .no_prethumb
        moveq   #0,d4
        move.w  $2c(a0),d4              ; hdr_thumb_sec
        lsl.l   #8,d4
        add.l   d4,d4                   ; byte offset = sec * 512
        moveq   #0,d6
        move.w  $2e(a0),d6              ; hdr_thumb_cnt
        beq.s   .no_prethumb
        lsl.l   #8,d6
        add.l   d6,d6                   ; byte count = cnt * 512
        cmpi.l  #$3800,d6               ; strictly <= 14,336 B ($0b1000..$0b47ff)
        bhi.s   .no_prethumb
        lea     .f23_path(pc),a4
        lea     .f23_alt(pc),a5
        move.l  #$0b1000,d5             ; free gap before VCH_TABLE ($0b4800) & AC ($0b48c0)
        bsr.w   .load_file_off
        cmp.l   d6,d0
        bne.s   .no_prethumb
        lea     ${F19CAM_ADDR:x}.l,a0
        move.w  #1,$7c(a0)              ; hdr_scratch_tag = 1 (thumbs staged -> $0a7000)
.no_prethumb:

        ; Verify 'F19P' magic before populating hardware capability block
        lea     ${PAYLOAD_BASE:x}.l,a0
        cmpi.l  #'F19P',(a0)
        bne.s   .done
        lea     .hw_buf(pc),a1
        move.l  (a1)+,8(a0)             ; hw_mch
        move.l  (a1)+,12(a0)            ; hw_vdo
        move.l  (a1)+,16(a0)            ; hw_cpu
        move.l  (a1)+,20(a0)            ; hw_snd
        move.w  (a1)+,24(a0)            ; hw_hz60
        move.w  (a1)+,26(a0)            ; hw_longframe
        move.l  (a1)+,$e8(a0)           ; hw_phystop ($42e.l)

        ; Falcon 030 VIDEL ST-Low auto-switch (preserving PAL/NTSC and VGA/RGB bits)
        cmpi.l  #$00030000,12(a0)
        bne.s   .flush
        move.w  #-1,-(a7)
        move.w  #88,-(a7)               ; VsetMode(-1)
        trap    #14
        addq.l  #4,a7
        andi.w  #$0030,d0
        ori.w   #$0082,d0
        btst    #4,d0                   ; VGA monitor?
        beq.s   .setv
        ori.w   #$0100,d0               ; VERTFLAG for VGA 60 Hz ST-Low
.setv:  move.w  d0,-(a7)
        move.w  #3,-(a7)
        move.l  #-1,-(a7)
        move.l  #-1,-(a7)
        move.w  #5,-(a7)                ; VsetScreen
        trap    #14
        lea     14(a7),a7

.flush:
        pea     .flush_030(pc)
        move.w  #38,-(a7)
        trap    #14
        addq.l  #6,a7

.done:
        movem.l (a7)+,d0-d7/a0-a6
        bra.w   .after_stub

; Helper: Fopen(a4 or fallback a5) -> Fread(d5, d6) -> Fclose
.load_file:
        clr.w   -(a7)
        move.l  a4,-(a7)
        move.w  #61,-(a7)               ; Fopen
        trap    #1
        addq.l  #8,a7
        tst.w   d0
        bpl.s   .lf_ok
        clr.w   -(a7)
        move.l  a5,-(a7)
        move.w  #61,-(a7)
        trap    #1
        addq.l  #8,a7
        tst.w   d0
        bmi.s   .lf_rts
.lf_ok:
        move.w  d0,d7
        move.l  d5,-(a7)
        move.l  d6,-(a7)
        move.w  d7,-(a7)
        move.w  #63,-(a7)               ; Fread
        trap    #1
        lea     12(a7),a7
        move.w  d7,-(a7)
        move.w  #62,-(a7)               ; Fclose
        trap    #1
        addq.l  #4,a7
.lf_rts:
        rts

; Helper: Fopen(a4 or fallback a5) -> Fseek(d4, 0) -> Fread(d5, d6) -> Fclose (result in d0.l)
.load_file_off:
        clr.w   -(a7)
        move.l  a4,-(a7)
        move.w  #61,-(a7)               ; Fopen
        trap    #1
        addq.l  #8,a7
        tst.w   d0
        bpl.s   .lfo_ok
        clr.w   -(a7)
        move.l  a5,-(a7)
        move.w  #61,-(a7)
        trap    #1
        addq.l  #8,a7
        tst.w   d0
        bmi.s   .lfo_rts
.lfo_ok:
        move.w  d0,d7
        clr.w   -(a7)                   ; SEEK_SET
        move.w  d7,-(a7)
        move.l  d4,-(a7)
        move.w  #66,-(a7)               ; Fseek
        trap    #1
        lea     10(a7),a7
        tst.l   d0
        bmi.s   .lfo_close
        move.l  d5,-(a7)
        move.l  d6,-(a7)
        move.w  d7,-(a7)
        move.w  #63,-(a7)               ; Fread
        trap    #1
        lea     12(a7),a7
.lfo_close:
        move.l  d0,d4                   ; save Fread/Fseek result across Fclose
        move.w  d7,-(a7)
        move.w  #62,-(a7)               ; Fclose
        trap    #1
        addq.l  #4,a7
        move.l  d4,d0
.lfo_rts:
        rts

.probe_hw:
        lea     .hw_buf(pc),a2
        clr.l   (a2)+                   ; _MCH
        clr.l   (a2)+                   ; _VDO
        clr.l   (a2)+                   ; _CPU
        clr.l   (a2)+                   ; _SND
        clr.w   (a2)+                   ; hz60
        clr.w   (a2)+                   ; longframe
        clr.l   (a2)+                   ; phystop ($42e.l)
        lea     .hw_buf(pc),a2
        move.l  $5a0.w,d0
        beq.s   .no_jar
        movea.l d0,a0
.jar_lp:
        move.l  (a0)+,d1
        beq.s   .no_jar
        move.l  (a0)+,d2
        cmpi.l  #'_MCH',d1
        bne.s   .c_vdo
        move.l  d2,0(a2)
        bra.s   .jar_lp
.c_vdo: cmpi.l  #'_VDO',d1
        bne.s   .c_cpu
        move.l  d2,4(a2)
        bra.s   .jar_lp
.c_cpu: cmpi.l  #'_CPU',d1
        bne.s   .c_snd
        move.l  d2,8(a2)
        bra.s   .jar_lp
.c_snd: cmpi.l  #'_SND',d1
        bne.s   .jar_lp
        move.l  d2,12(a2)
        bra.s   .jar_lp
.no_jar:
        move.b  $ffff820a.w,d0
        btst    #1,d0                   ; bit 1 = 0 -> 60 Hz NTSC
        bne.s   .hz50
        move.w  #1,16(a2)
.hz50:  move.w  $59e.w,18(a2)
        move.l  $42e.w,20(a2)           ; phystop
        rts

.flush_030:
        move.w  sr,-(a7)
        move.w  #$2700,sr
        move.l  $10.w,a0
        move.l  $2c.w,a1
        movea.l a7,a2
        lea     .f_skip(pc),a3
        move.l  a3,$10.w
        move.l  a3,$2c.w
        dc.w    $4e7a,$0002             ; movec cacr,d0
        ori.w   #$0808,d0               ; clear I+D caches
        dc.w    $4e7b,$0002             ; movec d0,cacr
.f_skip:
        movea.l a2,a7
        move.l  a0,$10.w
        move.l  a1,$2c.w
        move.w  (a7)+,sr
        rts

.hw_buf:        dcb.b   24,0
.f19ste_path:   dc.b    'FILES\\F19STE',0
.f19ste_alt:    dc.b    'F19STE',0
.f19sfx_path:   dc.b    'FILES\\F19SFX',0
.f19sfx_alt:    dc.b    'F19SFX',0
.f19mus_path:   dc.b    'FILES\\F19MUS',0
.f19mus_alt:    dc.b    'F19MUS',0
.f19mod_path:   dc.b    'FILES\\F19MOD',0
.f19mod_alt:    dc.b    'F19MOD',0
.f19cam_path:   dc.b    'FILES\\F19CAM',0
.f19cam_alt:    dc.b    'F19CAM',0
.f19car_path:   dc.b    'FILES\\F19CAR',0
.f19car_alt:    dc.b    'F19CAR',0
.f23_path:      dc.b    'FILES\\F23',0
.f23_alt:       dc.b    'F23',0
                even
.after_stub:
"""


def jmp_l(addr: int) -> bytes:
    return struct.pack(">HI", 0x4EF9, addr)


def jsr_l(addr: int) -> bytes:
    return struct.pack(">HI", 0x4EB9, addr)


def pad_nops(b: bytes, total: int) -> bytes:
    assert len(b) <= total and (total - len(b)) % 2 == 0, (len(b), total)
    return b + b"\x4e\x71" * ((total - len(b)) // 2)


def assemble_asm(src_text: str, name: str) -> bytes:
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    s_path = WORK_DIR / f"{name}.s"
    b_path = WORK_DIR / f"{name}.bin"
    s_path.write_text(src_text)
    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-m68000", "-spaces", "-quiet", "-o", str(b_path), str(s_path)],
        check=True,
    )
    return b_path.read_bytes()


def assemble_with_syms(src_path: Path, bin_path: Path, max_len: int | None = None) -> tuple[bytes, dict[str, int]]:
    import re
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    bin_path.parent.mkdir(parents=True, exist_ok=True)
    lst_path = bin_path.with_suffix(".lst")
    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-m68000", "-spaces", "-quiet", "-L", str(lst_path), "-o", str(bin_path), str(src_path)],
        check=True,
    )
    data = bin_path.read_bytes()
    if max_len is not None:
        assert len(data) <= max_len, f"{bin_path.name} overflow: {len(data)} > {max_len} bytes"
    syms: dict[str, int] = {}
    for line in lst_path.read_text(errors="ignore").splitlines():
        m = re.match(r"^([0-9A-F]{8})\s+([A-Za-z_]\w*)$", line.strip())
        if m:
            syms[m.group(2)] = int(m.group(1), 16)
    return data, syms


def assemble_payload() -> tuple[bytes, dict[str, int]]:
    data, syms = assemble_with_syms(PATCH_ASM, WORK_DIR / "f19_ste.bin", PAYLOAD_MAX)
    assert data[:4] == b"F19P", f"Missing F19P magic: {data[:4]!r}"
    return data, syms


def assemble_ui() -> bytes:
    data, _ = assemble_with_syms(UI_ASM, WORK_DIR / "f19_ui.bin", F19UI_MAX)
    return data


def assemble_ac_stubs() -> tuple[bytes, dict[str, int]]:
    return assemble_with_syms(AC_ASM, CAM_DIR / "f19_ac.bin", 0x300)


def build_f19cam_blob() -> bytes:
    """Assemble patches/f19_cam.s + cam_data.bin + MIRAGE.SBN ($7d) + MIG21.SBN ($7e)."""
    code, _ = assemble_with_syms(CAM_ASM, CAM_DIR / "f19_cam.bin", 0x1000)
    assert code[:4] == b"F19C"
    meta = json.loads((CAM_DIR / "cam_meta.json").read_text())
    cdata = bytearray((CAM_DIR / "cam_data.bin").read_bytes())
    data_base = F19CAM_ADDR + len(code)
    if data_base & 1:
        code = code + b"\x00"
        data_base += 1

    # Convert relative offsets in desc pointer array -> absolute $0d9000+ pointers
    for i, roff in enumerate(meta["desc_item_offs"]):
        struct.pack_into(">I", cdata, meta["desc_offs"] + i * 4, data_base + roff)

    blob = bytearray(code) + cdata
    if len(blob) & 1:
        blob.append(0)

    # Compile MIRAGE.SBN ($7d) and MIG21.SBN ($7e) at exact runtime address!
    p7d = F19CAM_ADDR + len(blob)
    m_mir = f117a_mod.build_enemy_model((CAM_DIR / "MIRAGE.SBN").read_bytes())
    mir_bin = f117a_mod.pack_f19_model(m_mir, p7d)
    blob.extend(mir_bin)
    if len(blob) & 1:
        blob.append(0)

    p7e = F19CAM_ADDR + len(blob)
    m_m21 = f117a_mod.build_enemy_model((CAM_DIR / "MIG21.SBN").read_bytes())
    m21_bin = f117a_mod.pack_f19_model(m_m21, p7e)
    blob.extend(m21_bin)

    # Patch fixed header ($0d9004..$0d903b)
    struct.pack_into(">I", blob, 0x04, data_base + meta["mission_tbl"])
    struct.pack_into(">HH", blob, 0x08, meta["mstr_sec"], meta["mstr_cnt"])
    struct.pack_into(">I", blob, 0x0C, data_base + meta["menu_str"])
    struct.pack_into(">I", blob, 0x10, data_base + meta["hotspots"])
    struct.pack_into(">I", blob, 0x14, data_base + meta["desc_offs"])
    struct.pack_into(">I", blob, 0x18, data_base + meta["risk_tbl"])
    struct.pack_into(">I", blob, 0x1C, data_base + meta["mult_tbl"])
    struct.pack_into(">I", blob, 0x20, data_base + meta["world_sec_tbl"])
    struct.pack_into(">I", blob, 0x24, data_base + meta["onc_tbl"])
    struct.pack_into(">I", blob, 0x28, data_base + meta["map_sec_tbl"])
    struct.pack_into(">HH", blob, 0x2C, meta["thumb_sec"], meta["thumb_cnt"])
    struct.pack_into(">I", blob, 0x30, p7d)
    struct.pack_into(">I", blob, 0x34, p7e)
    struct.pack_into(">I", blob, 0x38, data_base + meta["onc_xy_tbl"])

    assert len(blob) <= F19CAM_MAX, f"F19CAM overflow: {len(blob)} > {F19CAM_MAX}"
    print(f"  F19CAM: code={len(code)} B, data={len(cdata)} B, MIRAGE($7d)={len(mir_bin)} B, MIG21($7e)={len(m21_bin)} B -> {len(blob)} / {F19CAM_MAX} B")
    return bytes(blob)


def build_edge_recip_tbl() -> bytes:
    """256 x 32-bit ceil(2^32 / dy) table (verified 0 mismatches for dx 0..320, dy 2..200)."""
    out = bytearray(256 * 4)
    for dy in range(1, 256):
        if dy == 1:
            r32 = 0xFFFFFFFF
        else:
            r32 = ((1 << 32) + dy - 1) // dy
        struct.pack_into(">I", out, dy * 4, r32)
    return bytes(out)


def build_span_xluts() -> tuple[bytes, bytes]:
    """384 x (mask16.w, byte_off.w) tables for x in [-32..351], clamped to [0..319]."""
    l_tbl = bytearray(384 * 4)
    r_tbl = bytearray(384 * 4)
    for i in range(384):
        x = i - 32
        xc = 0 if x < 0 else (319 if x > 319 else x)
        xb = xc & 15
        lm = 0xFFFF >> xb
        rm = (0xFFFF << (15 - xb)) & 0xFFFF
        off = (xc >> 4) * 8
        struct.pack_into(">HH", l_tbl, i * 4, lm, off)
        struct.pack_into(">HH", r_tbl, i * 4, rm, off)
    return bytes(l_tbl), bytes(r_tbl)


def build_recip_z_tbl() -> bytes:
    """16384 x 16-bit table matching f19_ste.s build_recip_z_tbl (for live snapshots)."""
    out = bytearray(16384 * 2)
    for z in range(257, 513):
        val = ((1 << 23) + (z >> 1)) // z
        struct.pack_into(">H", out, z * 2, val)
    for z in range(513, 16384):
        val = ((1 << 24) + (z >> 1)) // z
        struct.pack_into(">H", out, z * 2, val)
    return bytes(out)


def build_vol_tbl() -> bytes:
    """16 x 256 B signed volume table matching f19_ste.s build_vol_tbl (for live snapshots)."""
    out = bytearray(16 * 256)
    for v in range(16):
        base = v * 256
        for b in range(256):
            s = b - 256 if b >= 128 else b
            val = int((s * v) / 30)
            out[base + b] = max(-63, min(63, val)) & 0xFF
    return bytes(out)


def decode_relocs(rel: bytes) -> list[int]:
    first = struct.unpack_from(">I", rel, 0)[0]
    if first == 0:
        return []
    addrs = [first]
    pos = first
    i = 4
    while i < len(rel) and rel[i] != 0:
        c = rel[i]
        i += 1
        if c == 1:
            pos += 254
        else:
            pos += c
            addrs.append(pos)
    return addrs


def encode_relocs(addrs: list[int]) -> bytes:
    if not addrs:
        return b"\x00\x00\x00\x00"
    out = bytearray(struct.pack(">I", addrs[0]))
    prev = addrs[0]
    for a in addrs[1:]:
        d = a - prev
        while d > 254:
            out.append(1)
            d -= 254
        out.append(d)
        prev = a
    out.append(0)
    return bytes(out)


def parse_features(only: str | None, with_lut: bool, with_blt: bool) -> set[str]:
    feats = set(DEFAULT_FEATURES if only is None else [x.strip() for x in only.split(",") if x.strip()])
    if with_lut:
        feats.add("proj_lut")
    if with_blt:
        feats.add("blt")
    return feats


def opt_flags_for(feats: set[str]) -> int:
    flags = 0
    if "dma" in feats:
        flags |= OPT_DMA
    if "blt" in feats:
        flags |= OPT_BLT
    if "proj_lut" in feats:
        flags |= OPT_PROJ_LUT
    if "clock60" in feats:
        flags |= OPT_CLOCK60
    if "credit" in feats:
        flags |= OPT_CREDIT
    if "f117_model" in feats:
        flags |= OPT_F117_MODEL
    if "ste_pal" in feats:
        flags |= OPT_STE_PAL
    if "pause_menu" in feats:
        flags |= OPT_PAUSE_MENU
    return flags


def get_sites(feats: set[str], syms: dict[str, int] | None = None, ac_syms: dict[str, int] | None = None) -> list[tuple[str, int, bytes, bytes]]:
    """Return list of (which_file, addr, expected_orig, new_bytes).
    which_file: 'F1A' (+$400), 'OV0' ($2e400+(a-$1efc8)), 'F23' (a-$1edc8), 'F23RAW' (direct file off).
    """
    sites: list[tuple[str, int, bytes, bytes]] = []
    if syms is None:
        _, syms = assemble_payload()
    if ac_syms is None:
        _, ac_syms = assemble_ac_stubs()

    if "ym" in feats:
        # 1. $0070c2..$0070c9: jmp jt_ym_init.l (replaces 66-byte routine ending in rts at $007102)
        sites.append(("F1A", 0x0070C2, bytes.fromhex("41f88800203c0000010001c80000"),
                      pad_nops(jmp_l(JT["ym_init"]), 14)))
        # 2. $00712e..$007135: jsr jt_ym_timerc.l + nop (replaces movep.l d1,0(a0); movep.w d0,0(a0))
        sites.append(("F1A", 0x00712E, bytes.fromhex("03c8000001880000"),
                      pad_nops(jsr_l(JT["ym_timerc"]), 8)))
        # 3. $00cd98..$00cd9f: jmp jt_ym_noise_on.l + nop
        sites.append(("F1A", 0x00CD98, bytes.fromhex("303c070701880000"),
                      pad_nops(jmp_l(JT["ym_noise_on"]), 8)))
        # 4. $00cdb8..$00cdc1: jmp jt_ym_noise_off.l + nop*2
        sites.append(("F1A", 0x00CDB8, bytes.fromhex("203c0800090001c80000"),
                      pad_nops(jmp_l(JT["ym_noise_off"]), 10)))

    if "credit" in feats:
        sites.append(("F1A", 0x0141B6, bytes.fromhex("4eb90000e2fa"), jsr_l(JT["credit"])))

    if "dma" in feats:
        # Hook Title/Menu OctaMED music start ($014276, 14 B)
        sites.append(("F1A", 0x014276, bytes.fromhex("70034eb870a621fc0001a874710c"),
                      pad_nops(jmp_l(JT["title_music_start"]), 14)))
        # Hook resident overlay loader ($00def8, 6 B): stop menu music only when d0==1 (F23 flight)
        # and set $dfec=d0 + allow disk C (d0=2) in $df0a/$df7e so PP's $05a0 never loops "insert disk C".
        sites.append(("F1A", 0x00DEF8, bytes.fromhex("e94049fa0112"),
                      jmp_l(JT["menu_to_flight"])))
        sites.append(("F1A", 0x00DF0A, bytes.fromhex("33fc00010000dfea"),
                      bytes.fromhex("33fc00030000dfea")))
        sites.append(("F1A", 0x00DF7E, bytes.fromhex("027900010000dfec"),
                      bytes.fromhex("027900030000dfec")))
        # Hook flight enter ($01efc8, 12 B) & exit ($0203f4, 10 B)
        sites.append(("F23", 0x01EFC8, bytes.fromhex("4278716c33fc00ff0000d098"),
                      pad_nops(jmp_l(JT["flight_enter"]), 12)))
        sites.append(("F23", 0x0203F4, bytes.fromhex("42785b9842790000cd50"),
                      pad_nops(jmp_l(JT["flight_exit"]), 10)))
        # Hook VBL $00cd56 (tst.w $716c.w; bne.b $cdca) -> jmp jt_vbl_pcm_poll.l
        sites.append(("F1A", 0x00CD56, bytes.fromhex("4a78716c666e"), jmp_l(JT["vbl_pcm_poll"])))
        # Hook PCM start $03e2f4 (lea $57d52.l,a0; move.l (a0,d0.w),$710c.w = 12 bytes)
        sites.append(("F23", 0x03E2F4, bytes.fromhex("41f900057d5221f00000710c"),
                      pad_nops(jmp_l(JT["pcm_start"]), 12)))

    if "span" in feats:
        sites.append(("F23", 0x024BF0, bytes.fromhex("45f90004a85a"), jmp_l(JT["span_fill"])))
        sites.append(("F23", 0x024E46, bytes.fromhex("2005c0868190200546808086c1982005c0878190200546808087c198"),
                      pad_nops(jmp_l(JT["span2_edge"]), 28)))

    if "edge" in feats:
        sites.append(("F23", 0x0248C8, bytes.fromhex("204c45f90004a85a"),
                      pad_nops(jmp_l(JT["edge_scan"]), 8)))

    if "matrix" in feats:
        # 4 identical 114-byte inline matrix blocks -> d(a4) (zero jsr/rts!)
        mat_code = pad_nops(assemble_asm(MAT_INLINE_ASM, "f19_mat_inline"), 114)
        mat_orig_head = bytes.fromhex("33c300020436d040d241d44238003a013c02c1f9")
        # Full 114-byte check from original F23 inside verify_sites
        for addr in (0x0216FC, 0x0218BA, 0x021A92, 0x021C6A):
            sites.append(("F23", addr, mat_orig_head, mat_code))
        sites.append(("F23", 0x021E9C, bytes.fromhex("53473418d442"), jmp_l(JT["mat_21e9c"])))
        sites.append(("F23", 0x022CB0, bytes.fromhex("41f845863418"), jmp_l(JT["mat_22cb0"])))
        sites.append(("F23", 0x022D68, bytes.fromhex("2a3c0004ab9a"), jmp_l(JT["terrain_accum"])))
        sites.append(("F23", 0x023874, bytes.fromhex("3618d6433818"), jmp_l(JT["mat_23874"])))
        sites.append(("F23", 0x023D66, bytes.fromhex("3618d6433818"), jmp_l(JT["mat_23d66"])))
        sites.append(("F23", 0x02B520, bytes.fromhex("47f90000afaa"), jmp_l(JT["pt_proj"])))
        # Round 3 exact 68000 win: MFD radar 3x3 matrix PC-relative reg cache (84 B)
        mfd_code = pad_nops(assemble_asm(MFD_MAT_INLINE_ASM, "f19_mfd_mat"), 84)
        mfd_orig_head = bytes.fromhex("38003a013c02c1f90003067ac3f900030680")
        sites.append(("F23", 0x0305A8, mfd_orig_head, mfd_code))

    if "proj_lut" in feats:
        sites.append(("F23", 0x024284, bytes.fromhex("45f90004a21a"), jmp_l(JT["proj_3d"])))

    if "blt" in feats or "ste_pal" in feats:
        sites.append(("F23", 0x02051A, bytes.fromhex("3e3c00c89e40e94f2c790000dad2c0fc00a0dcc0"),
                      pad_nops(jmp_l(JT["sky_clear"]), 20)))

    if "pause_menu" in feats:
        # Pause Config Menu ($0d0000) hooking Alt+P ($03d30a) and plain P ($03c984)
        sites.append(("F23", 0x03D30A,
                      bytes.fromhex("42390000d08633fc00010000cea04eb90000e18e4eb90000e19642790000cea04e75"),
                      pad_nops(jmp_l(F19UI_ADDR + 0x00), 34)))
        sites.append(("F23", 0x03C984, bytes.fromhex("0003c91e"), struct.pack(">I", 0x03D30A)))
        # Flicker-free triple-buffered MFD throttle hooks (1X/2X/4X)
        sites.append(("F23", 0x03EDE4,
                      bytes.fromhex("0c78000130bc660661004c52600461003438"),
                      pad_nops(jsr_l(F19UI_ADDR + 0x04), 18)))
        sites.append(("F23", 0x02FC98,
                      bytes.fromhex("4a790003e4ce661e30385b400240000166000014"),
                      pad_nops(jmp_l(F19UI_ADDR + 0x08), 20)))
        sites.append(("F23", 0x02FDE4,
                      bytes.fromhex("4a790003e4ce661e30385b400240000166000014"),
                      pad_nops(jmp_l(F19UI_ADDR + 0x0C), 20)))
        # Raise TRACKCAM R2 aircraft model cap from $7c -> $7f (Su-27, Mirage F-1, MiG-21)
        sites.append(("F23", 0x02FF3A, bytes.fromhex("0c47007c"), bytes.fromhex("0c47007f")))
        # Milestone 6: FLIR Night-Vision (F), Missile/Threat Cam (T), STE JagPad/Paddle VBL ($ce96)
        sites.append(("F23", 0x03C9A4, bytes.fromhex("0003c91e"), struct.pack(">I", F19M6_ADDR + 0x00)))
        sites.append(("F23", 0x03C970, bytes.fromhex("0003c91e"), struct.pack(">I", F19M6_ADDR + 0x08)))
        sites.append(("F1A", 0x00CE96, bytes.fromhex("0000da5e"), struct.pack(">I", F19M6_ADDR + 0x10)))

    if "ai" in feats:
        # 1. Escort AI memory corruption fix (F23 $02d89e: add.w d1,$5828.w -> adda.w d1,a1; nop)
        sites.append(("F23", 0x02D89E, bytes.fromhex("d3785828"), bytes.fromhex("d2c14e71")))
        # 2. Patrol waypoint Y overwrite bug fix (F23 $02dae0: $2d6c2 -> $2d6c4)
        sites.append(("F23", 0x02DAE0, bytes.fromhex("d6c2"), bytes.fromhex("d6c4")))
        # 3. Enemy plane Y_32 unpack typo fix (ov0 $02448c: d0 -> d1)
        sites.append(("OV0", 0x02448C, bytes.fromhex("334000f0484033400118"),
                      bytes.fromhex("334100f0484133410118")))
        # 4. Enemy 3D terrain-avoidance AI cadence (every 4th frame -> every 2nd frame)
        sites.append(("F23", 0x02DC9E, bytes.fromhex("02400003"), bytes.fromhex("02400001")))
        sites.append(("F23", 0x02DCA8, bytes.fromhex("02410003"), bytes.fromhex("02410001")))
        # 5. Amiga F-117A fixed-skill-order dogfight BFM table (384 B @ F1A $002c12)
        bfm_new = (CAM_DIR / "f117_bfm.bin").read_bytes()
        assert len(bfm_new) == 384
        f1a_orig_bfm = (ORIG_DIR / "FILES" / "F1A").read_bytes()[0x002C12 + F1A_RAM_BIAS : 0x002C12 + F1A_RAM_BIAS + 384]
        sites.append(("F1A", 0x002C12, f1a_orig_bfm, bfm_new))
        # 6. SA-12 SAM balancing (F1A $0022f2: 290, 6 -> 250, 5)
        sites.append(("F1A", 0x0022F2,
                      bytes.fromhex("53412d3132002020202001220006"),
                      bytes.fromhex("53412d3132002020202000fa0005")))
        # 7. Training-mode stealth RCS halving hook (F23 $02d514)
        sites.append(("F23", 0x02D514, bytes.fromhex("30390002d540"), jsr_l(ac_syms["fn_rcs_hook"])))
        # 7b. Fix inverted altitude-RCS formula (F23 $02cb1e): atan2((alt/3)*(conflict+1), 2048)
        #     matching Amiga F-117A (f117f $010fd6..$010ff2) instead of dividing by 3*(conflict+1).
        sites.append(("F23", 0x02CB1E,
                      bytes.fromhex("3238308652413001d241d24030385b3c48c081c1"),
                      bytes.fromhex("30385b3c48c081fc0003323830865241c1c14e71")))
        # 7c. Fix SAM upgrade/downgrade table stride bug (OV0 $023e98/$023ea6): add.w d5,d5 -> lsl.w #2,d5
        #     ($23204 is a 16-entry x 4-byte (upgrade, downgrade) word-pair table).
        sites.append(("OV0", 0x023E98, bytes.fromhex("da45"), bytes.fromhex("e54d")))
        sites.append(("OV0", 0x023EA6, bytes.fromhex("da45"), bytes.fromhex("e54d")))
        # 8. Redirect all 18 $2402 aircraft-table sites -> $0c38c0 (30x36 B extended roster!)
        ac_redirects = [
            ("F23", 0x02DBF6, "43f82402d2c0",     "ac_a1_add_d0"),
            ("F23", 0x02E4E4, "43f82402d2c0",     "ac_a1_add_d0"),
            ("F23", 0x02F3F2, "43f82402d2c0",     "ac_a1_add_d0"),
            ("F23", 0x0311AC, "43f82402d2c0",     "ac_a1_add_d0"),
            ("F23", 0x02E7A2, "45f8240245f20000", "ac_a2_lea_d0"),
            ("OV0", 0x02226A, "45f8240245f20000", "ac_a2_lea_d0"),
            ("OV0", 0x0229AE, "45f8240245f20000", "ac_a2_lea_d0"),
            ("F23", 0x02D7B0, "43f8240230383098", "ac_a1_m3098"),
            ("F23", 0x02DF78, "43f8240230383098", "ac_a1_m3098"),
            ("F23", 0x02E44E, "45f82402d4c0",     "ac_a2_add_d0"),
            ("F23", 0x02E688, "43f8240245f10000", "ac_a1_a2_d0"),
            ("F23", 0x030404, "43f824023c31601e", "ac_a1_w1e_d6"),
            ("F23", 0x0310F4, "45f824023032001e", "ac_a2_w1e_d0"),
            ("F23", 0x0312BE, "43f8240241f10000", "ac_a1_a0_d0"),
            ("F23", 0x0483BC, "43f824023031001e", "ac_a1_w1e_d0"),
            ("F23", 0x0483D8, "43f824023007",     "ac_a1_mv_d7"),
            ("F23", 0x0484B6, "47f82402d6c7",     "ac_a3_add_d7"),
            ("OV0", 0x0242AC, "45f82402342801b8", "ac_a2_w1b8_a0"),
        ]
        for which, addr, exp_hex, stub_nm in ac_redirects:
            exp = bytes.fromhex(exp_hex)
            sites.append((which, addr, exp, pad_nops(jsr_l(ac_syms[stub_nm]), len(exp))))
        # 8b. Fix high-FPS takeoff pitch runaway & zero-accel truncation (hovering friendly F-18s!)
        sites.append(("F23", 0x02DC58, bytes.fromhex("066801000168"),
                      jsr_l(ac_syms["fn_ai_takeoff_pitch"])))
        sites.append(("F23", 0x02DC6E, bytes.fromhex("702880f85b42d1680208"),
                      pad_nops(jsr_l(ac_syms["fn_ai_takeoff_accel"]), 10)))
        sites.append(("F23", 0x02E01E, bytes.fromhex("703c80f85b4291680208"),
                      pad_nops(jsr_l(ac_syms["fn_ai_land_decel"]), 10)))

    if "campaign" in feats:
        sites.append(("OV0", 0x01FC64,
                      bytes.fromhex("303c0096323c0090343c0104363c00c7780f4eb90000dc9c45f900029d324eb90000e1da"),
                      pad_nops(jsr_l(syms["cam_theater_menu"]), 36)))
        sites.append(("OV0", 0x01FC88, bytes.fromhex("41f900029d6c"), jsr_l(syms["cam_theater_hit"])))
        sites.append(("OV0", 0x01FC94, bytes.fromhex("41f900029d6c"), jsr_l(syms["cam_theater_hit"])))
        sites.append(("OV0", 0x01FF58,
                      bytes.fromhex("45f900029d8e30390000daf8d040d04024720000"),
                      pad_nops(jsr_l(syms["cam_theater_desc"]), 20)))
        sites.append(("OV0", 0x0200E6, bytes.fromhex("c0fc110441f90003e9f0"),
                      pad_nops(jmp_l(syms["cam_thumb_blit"]), 10)))
        sites.append(("OV0", 0x020ED2,
                      bytes.fromhex("41f900022d2630382072d040d0402070000022790000dad270ff4eb90000bcd0"),
                      pad_nops(jsr_l(syms["cam_brief_map"]), 32)))
        sites.append(("OV0", 0x020FDE,
                      bytes.fromhex("41f900022d2630382072d040d0402070000022790000dad270ff4eb90000bcd0"),
                      pad_nops(jsr_l(syms["cam_brief_map"]), 32)))
        sites.append(("F23RAW", 0x06602E,
                      bytes.fromhex("41f90001674830382072d040d0402070000022790000dad270ff4eb90000bcd0"),
                      pad_nops(jsr_l(syms["cam_debr_map"]), 32)))
        sites.append(("OV0", 0x023122,
                      bytes.fromhex("30382072d040d04049fa00c649f40000"),
                      pad_nops(jsr_l(syms["cam_world_sec"]), 16)))
        for rk in (0x0201D8, 0x020284, 0x020332, 0x0203E0, 0x02048E, 0x02053C):
            sites.append(("OV0", rk, bytes.fromhex("41f9000201ac"), jsr_l(syms["cam_risk_tbl"])))
        sites.append(("OV0", 0x01FCF2,
                      bytes.fromhex("303c0096323c0090343c0104363c00c7780f4eb90000dc9c"),
                      bytes.fromhex("303c0086323c0090343c0106363c00c7780f4eb90000dc9c")))
        sites.append(("F23RAW", 0x0658B4, bytes.fromhex("43f900015da0"), jsr_l(syms["cam_mult_tbl"])))
        sites.append(("OV0", 0x024312,
                      bytes.fromhex("41f90002437ed442d442d0c2229043f90002438ed2c2"),
                      pad_nops(jsr_l(syms["cam_onc_tbl"]), 22)))
        # Single-pass mission picker (F19CAM +$80) replacing OV0 $0235d4..$0236ba
        sites.append(("OV0", 0x0235D4,
                      bytes.fromhex("7e0033c7000241764df8"),
                      jsr_l(F19CAM_ADDR + 0x80) + bytes.fromhex("600000e2")))
        sites.append(("OV0", 0x0236DE, bytes.fromhex("4df82d9231c03134"),
                      pad_nops(jsr_l(syms["cam_mission_a6"]), 8)))
        # Redirect OV0 $02386c mission lookup to extended 82-entry table (F19CAM +$84)
        sites.append(("OV0", 0x02386C, bytes.fromhex("4df82d92c0fc000c"),
                      pad_nops(jsr_l(F19CAM_ADDR + 0x84), 8)))
        sites.append(("OV0", 0x022320, bytes.fromhex("45f900042dfc"), jsr_l(syms["cam_brief_str"])))
        sites.append(("F23", 0x02D582, bytes.fromhex("45f90002d5aa4eb90000e98a"),
                      pad_nops(jsr_l(ac_syms["fn_site_at_hook"]), 12)))
        # Clear left MFD to ocean blue (idx 6) before MAP terrain rebuild ($045b82)
        sites.append(("F23", 0x03DAE0, bytes.fromhex("4eb900045b82"), jsr_l(F19CAM_ADDR + 0x78)))

    if "aircraft_id" in feats:
        # Aircraft Identification Exam (OV0 $01f154, F1A +$2e58c): beq.b $01f194 -> bra.b $01f194
        # Always accepts any selected aircraft as "Correct Identification" without needing PP's C cheat.
        sites.append(("OV0", 0x01F154, bytes.fromhex("673e"), bytes.fromhex("603e")))

    # Mission Generation Progress Bar (unconditional on ST/STE/MegaSTE/TT/Falcon)
    sites.append(("OV0", 0x020F0A, bytes.fromhex("4eb90000c8aa"), jsr_l(syms["hook_gen_start"])))
    sites.append(("OV0", 0x0232B8, bytes.fromhex("52790002324c0c7903e70002324c"),
                  pad_nops(jsr_l(syms["hook_gen_retry"]), 14)))
    sites.append(("OV0", 0x023B42, bytes.fromhex("41f853783038312cd040"),
                  pad_nops(jsr_l(syms["hook_gen_route"]), 10)))
    sites.append(("OV0", 0x020F28, bytes.fromhex("4eb9000245ec"), jsr_l(syms["hook_gen_finish"])))
    sites.append(("OV0", 0x021004, bytes.fromhex("4eb90000e1da"), jsr_l(syms["hook_gen_done"])))

    return sites


def file_offset_for(which: str, addr: int) -> int:
    if which == "F1A":
        return addr + F1A_RAM_BIAS
    if which == "OV0":
        return 0x2E400 + (addr - 0x1EFC8)
    if which == "F23":
        return addr - F23_DELTA
    if which == "F23RAW":
        return addr
    raise ValueError(which)


def verify_orig(feats: set[str]) -> tuple[bytes, bytes, bytes]:
    runme_raw = pp_depack.depack((ORIG_DIR / "RUNME.TOS").read_bytes())
    f1a = (ORIG_DIR / "FILES" / "F1A").read_bytes()
    f23 = (ORIG_DIR / "FILES" / "F23").read_bytes()

    # Verify RUNME key sites (offset = 28 + text_off)
    assert runme_raw[28 + 0x02F6 : 28 + 0x0308] == bytes.fromhex("43fa74e645fa03162412b3c26f0e2489600a"), (
        "RUNME+0x02f6 4MB cache check mismatch"
    )
    assert runme_raw[28 + 0x0308 : 28 + 0x0312] == bytes.fromhex("23fc0030010000000612"), (
        "RUNME+0x0308 68020+ cache addr mismatch"
    )
    assert runme_raw[28 + 0x044E : 28 + 0x0452] == bytes.fromhex("4ef81000"), (
        "RUNME+0x044e jmp $1000.w mismatch"
    )

    for which, addr, exp, _ in get_sites(feats):
        buf = f1a if which in ("F1A", "OV0") else f23
        off = file_offset_for(which, addr)
        got = buf[off : off + len(exp)]
        assert got == exp, f"{which} ${addr:06x} (file +${off:x}) mismatch: got {got.hex()}, expected {exp.hex()}"

    # Also verify all 4 inline matrix blocks are strictly identical 114-byte blocks
    if "matrix" in feats:
        ref = f23[0x0216FC - F23_DELTA : 0x0216FC - F23_DELTA + 114]
        for addr in (0x0218BA, 0x021A92, 0x021C6A):
            got = f23[addr - F23_DELTA : addr - F23_DELTA + 114]
            assert got == ref, f"F23 matrix block ${addr:06x} differs from $0216fc"

    return runme_raw, f1a, f23


def build_f19ste_blob() -> bytes:
    """Build FILES/F19STE: [f19_ste.bin][4 KB LUTs][f19_ui.bin][1,080 B AC table][f19_ac.bin]."""
    code_b, _ = assemble_payload()
    code = bytearray(code_b)
    assert len(code) <= PAYLOAD_MAX, f"f19_ste.bin overflow: {len(code)} B"
    while len(code) & 3:
        code.append(0)
    lut_off = len(code)
    edge_tbl = build_edge_recip_tbl()
    span_l, span_r = build_span_xluts()
    luts = edge_tbl + span_l + span_r
    assert len(luts) == 4096

    ui_blob = bytearray(assemble_ui())
    while len(ui_blob) & 3:
        ui_blob.append(0)
    ui_off = lut_off + len(luts)
    ui_len = len(ui_blob)

    ac_tbl = (CAM_DIR / "f19_ac_tbl.bin").read_bytes()
    assert len(ac_tbl) == 1080
    ac_stubs, _ = assemble_ac_stubs()
    ac_pack = bytearray(ac_tbl) + ac_stubs
    while len(ac_pack) & 3:
        ac_pack.append(0)
    ac_off = ui_off + ui_len
    assert len(ac_pack) <= 1336, f"AC pack exceeds f19_ste_init copy loop (1336 B): {len(ac_pack)}"

    struct.pack_into(">I", code, 0x88, lut_off)
    struct.pack_into(">I", code, 0xBC, ui_off)
    struct.pack_into(">I", code, 0xC0, ui_len)
    struct.pack_into(">H", code, 0xEE, ac_off)
    blob = bytes(code) + luts + bytes(ui_blob) + bytes(ac_pack)
    assert len(blob) <= 0x6000, f"FILES/F19STE exceeds boot stub Fread limit ($6000): {len(blob)} B"
    return blob


def set_opt_flags(blob: bytearray, feats: set[str]) -> None:
    struct.pack_into(">H", blob, 0x20, opt_flags_for(feats))


def patch_runme(runme_raw: bytes, f23_size: int | None = None) -> bytes:
    """Prepend TOS boot stub, shift relocs, move 68000 4MB cache to $280100, hook $0b3004."""
    magic, tsize, dsize, bsize, ssize, res1, prgflags, absflag = struct.unpack_from(">HIIIIIIH", runme_raw, 0)
    assert magic == 0x601A and dsize == 0 and ssize == 0
    text = bytearray(runme_raw[28 : 28 + tsize])
    rel_raw = runme_raw[28 + tsize :]

    # 1. Move 68000 4 MB whole-image cache to $280100 (replace 10 bytes at +0x02fe..+0x0307)
    assert text[0x02FE : 0x0308] == bytes.fromhex("2412b3c26f0e2489600a")
    text[0x02FE : 0x0308] = bytes.fromhex("24bc0028010060084e71")

    # 1a. Move 68020+ (TT/Falcon) whole-image cache from $300100 -> $280100 (+0x0308..+0x030d)
    #     so ~982 KB F23 stays ~492 KB below 4 MB TT's HAGA TOS backup (~$3e8000)!
    assert text[0x0308 : 0x030E] == bytes.fromhex("23fc00300100")
    text[0x030A : 0x030E] = bytes.fromhex("00280100")

    # 1b. Trim 1 MB F23 sliding cache from $030d40 (195.3 KB) -> $021000 (132 KB, $081000..$0a1fff)
    #     making room for F19CAR ($0a2000..$0a3fff) + unified patch ($0a4000..$0dafff), leaving 148 KB below $100000.
    assert text[0x0616 : 0x061A] == bytes.fromhex("00030d40"), f"RUNME+0x616 mismatch: {text[0x616:0x61a].hex()}"
    struct.pack_into(">I", text, 0x0616, 0x00021000)

    # 1c. Update hardcoded F23 file size ($000aa600) at BOTH verified sites (+0x0314, +0x060e)
    if f23_size is not None and f23_size != 0x000AA600:
        assert text[0x0314 : 0x0318] == bytes.fromhex("000aa600"), f"RUNME+0x314 mismatch: {text[0x314:0x318].hex()}"
        assert text[0x060E : 0x0612] == bytes.fromhex("000aa600"), f"RUNME+0x60e mismatch: {text[0x60e:0x612].hex()}"
        struct.pack_into(">I", text, 0x0314, f23_size)
        struct.pack_into(">I", text, 0x060E, f23_size)

    # 2. Hook $044e (inside code copied to $77000!) -> tail-jump to f19_ste_init ($0b3004),
    #    which ends with jmp $1000.w. Strictly 6 bytes ($044e..$0453) so we do NOT overlap
    #    RUNME's runtime variable at $0455 (written by move.b $3(a0),$455.l at +0x0080)!
    assert text[0x044E : 0x0454] == bytes.fromhex("4ef810000000"), f"RUNME+0x44e unexpected: {text[0x44e:0x454].hex()}"
    text[0x044E : 0x0454] = jmp_l(PAYLOAD_BASE + 0x04)

    # Note: RUNME+0x03ca copies ($1ad+1)*4 = $6b8 bytes from $0400 -> $77000, covering $0400..$0ab8,
    # and our hook ends at $0458 so it is copied verbatim to $7704e!

    # 3. Assemble and prepend boot stub; shift all reloc offsets by +len(stub)
    stub = assemble_asm(BOOT_STUB_ASM, "f19_boot_stub")
    assert len(stub) % 2 == 0
    shift = len(stub)

    orig_relocs = decode_relocs(rel_raw)
    new_relocs = [r + shift for r in orig_relocs]
    new_rel_raw = encode_relocs(new_relocs)
    assert decode_relocs(new_rel_raw) == new_relocs

    # Verify the prepended stub didn't break any relocated offsets in `text` (they're all relative to start of TEXT,
    # so TOS adds TEXT_BASE to them — wait: `lea $0400(pc)` is PC-relative, `move.l #$77de` is NOT relocated?
    # Check if any reloc pointed at 0x02f6..0x0308 or 0x044e..0x0458!)
    for r in orig_relocs:
        assert not (0x02FE <= r < 0x0308), f"Reloc hit 4MB cache patch at {r:#x}"
        assert not (0x044E <= r < 0x0454), f"Reloc hit init hook at {r:#x}"

    # 4. Also check RUNME's hardcoded $77de references?
    #    Wait: RUNME references `lea $77de(pc)` (PC-rel!), `pea $77de.l` (relocated by TOS!).
    #    Since TOS loads the new TEXT at TEXT_BASE, old offset 0x77de moved to 0x77de + shift — wait:
    #    if RUNME checks `$77de.l` vs `lea $77de(pc)`, TOS relocates `$77de.l`? NO — $77de is > tsize ($75de),
    #    so it's in BSS, and growing TEXT by `shift` shifts BSS by `shift`, which TOS relocates automatically
    #    ONLY if those $77de references are in `orig_relocs`! Let's assert all $77de..$77de+bss refs match!
    #    Wait: `0x0026: pea.l $77de.l` -> check `0x28` IS in `orig_relocs`! It IS!
    #    And `0x02ca: move.l #$77de, $e(a2)` — check if `0x02cc` is in `orig_relocs`!
    # Add +shift to every relocated longword in `text` (since original TEXT now starts at +shift)
    for r in orig_relocs:
        val = struct.unpack_from(">I", text, r)[0]
        struct.pack_into(">I", text, r, val + shift)

    hdr = struct.pack(">HIIIIIIH", magic, tsize + shift, dsize, bsize, ssize, res1, prgflags, absflag)
    return hdr + stub + bytes(text) + new_rel_raw


def cmd_verify(args):
    feats = parse_features(args.only, args.with_lut, args.with_blt)
    verify_orig(feats)
    print(f"OK: verified RUNME.TOS, F1A, F23 original bytes for features={sorted(feats)}")


def cmd_build(args):
    feats = parse_features(args.only, args.with_lut, args.with_blt)
    runme_raw, f1a_orig, f23_orig = verify_orig(feats)

    out_dir = Path(args.out)
    if out_dir.exists():
        shutil.rmtree(out_dir)
    (out_dir / "FILES").mkdir(parents=True, exist_ok=True)

    # Copy unmodified files verbatim
    for p in ORIG_DIR.iterdir():
        if p.name == "RUNME.TOS":
            continue
        if p.name == "FILES":
            for fp in p.iterdir():
                if fp.name not in ("F1A", "F23"):
                    shutil.copy2(fp, out_dir / "FILES" / fp.name)
        elif p.is_file():
            shutil.copy2(p, out_dir / p.name)

    # Patch F1A & F23
    f1a = bytearray(f1a_orig)
    f23 = bytearray(f23_orig)
    sites = get_sites(feats)
    for which, addr, exp, new in sites:
        off = file_offset_for(which, addr)
        if which in ("F1A", "OV0"):
            assert bytes(f1a[off : off + len(exp)]) == exp
            f1a[off : off + len(new)] = new
        else:
            assert bytes(f23[off : off + len(exp)]) == exp
            f23[off : off + len(new)] = new

    # Append 5 new Amiga F-117A worlds + streamed cam_stream.bin past +0xaa600 (sectors $0553+)
    cam_blob = b""
    car_blob = b""
    if "campaign" in feats:
        for code in ("vn", "me", "ku", "cu", "ko"):
            wb = (CAM_DIR / f"world_{code}.bin").read_bytes()
            assert len(wb) % 512 == 0
            f23.extend(wb)
        sb = (CAM_DIR / "cam_stream.bin").read_bytes()
        assert len(sb) % 512 == 0
        f23.extend(sb)
        assert len(f23) < 0x200000 and (len(f23) // 512) < 0x1000
        cam_blob = build_f19cam_blob()
        (out_dir / "FILES" / "F19CAM").write_bytes(cam_blob)
        kit_blob = (CAM_DIR / "carrier_kit.bin").read_bytes()
        assert len(kit_blob) <= 0x1980, f"carrier_kit.bin overflows f19_m6 slot ($0a3980): {len(kit_blob)}"
        m6_blob, _m6_syms = assemble_with_syms(M6_ASM, WORK_DIR / "f19_m6.bin", F19M6_MAX)
        assert len(m6_blob) <= F19M6_MAX, f"f19_m6.bin overflow: {len(m6_blob)} > {F19M6_MAX}"
        car_blob = kit_blob + b"\x00" * (0x1980 - len(kit_blob)) + m6_blob
        assert len(car_blob) <= F19CAR_MAX, f"F19CAR overflow: {len(car_blob)} > {F19CAR_MAX}"
        (out_dir / "FILES" / "F19CAR").write_bytes(car_blob)

    # Milestone 6: upgrade 6 stock F23 aircraft models in-place ($04c9a2..$05133b, 0 extra RAM!)
    if "f117_model" in feats:
        new_tbl, new_pool = f117a_mod.build_f23_aircraft_pack(f23_orig, verify=True)
        t_off = file_offset_for("F23", f117a_mod.F23_POOL_TBL_RAM)
        p_off = file_offset_for("F23", f117a_mod.F23_POOL_START_RAM)
        assert bytes(f23[t_off : t_off + 12]) == bytes.fromhex("0004c9fa0004d1000004d4f8")
        f23[t_off : t_off + len(new_tbl)] = new_tbl
        f23[p_off : p_off + len(new_pool)] = new_pool

    (out_dir / "FILES" / "F1A").write_bytes(f1a)
    (out_dir / "FILES" / "F23").write_bytes(f23)

    # Assert f19_ste.s fixed audio variable offsets match f19_m6.s!
    _ste_data, ste_syms = assemble_payload()
    assert ste_syms["flt_eng_start"] == 0x0A40FC, f"flt_eng_start moved: {ste_syms['flt_eng_start']:#x}"
    assert ste_syms["flt_eng_cur"] == 0x0A4100, f"flt_eng_cur moved: {ste_syms['flt_eng_cur']:#x}"
    assert ste_syms["flt_eng_end"] == 0x0A4104, f"flt_eng_end moved: {ste_syms['flt_eng_end']:#x}"
    assert ste_syms["flt_sfx_start"] == 0x0A4108, f"flt_sfx_start moved: {ste_syms['flt_sfx_start']:#x}"
    assert ste_syms["flt_sfx_cur"] == 0x0A410C, f"flt_sfx_cur moved: {ste_syms['flt_sfx_cur']:#x}"
    assert ste_syms["flt_sfx_end"] == 0x0A4110, f"flt_sfx_end moved: {ste_syms['flt_sfx_end']:#x}"

    # Write F19STE payload blob + Amiga F-117A audio assets (F19SFX, F19MUS, F19MOD)
    blob = bytearray(build_f19ste_blob())
    assert PAYLOAD_BASE + len(blob) <= F19CAR_STAGE_ADDR and F19CAR_STAGE_ADDR + F19CAR_MAX <= VOL_TBL_ADDR, (
        f"F19CAR stage ${F19CAR_STAGE_ADDR:06x} overlaps F19STE end ${PAYLOAD_BASE + len(blob):06x} or VOL_TBL ${VOL_TBL_ADDR:06x}"
    )
    set_opt_flags(blob, feats)
    (out_dir / "FILES" / "F19STE").write_bytes(blob)

    sfx_blob = f117a_aud.build_f19sfx_blob()
    mus_blob, mus_info = f117a_aud.compile_play2_mmd1()
    mod_blob = f117a_mod.build_f19mod(verify=True)
    assert len(sfx_blob) <= 0xB500, f"F19SFX overflows into f19_ui.bin: {len(sfx_blob)} > {0xb500}"
    assert len(mus_blob) <= 0x13C00, f"F19MUS overflows into F19MOD: {len(mus_blob)} > {0x13c00}"
    assert len(mod_blob) <= F19MOD_MAX, f"F19MOD overflow: {len(mod_blob)} > {F19MOD_MAX}"
    (out_dir / "FILES" / "F19SFX").write_bytes(sfx_blob)
    (out_dir / "FILES" / "F19MUS").write_bytes(mus_blob)
    (out_dir / "FILES" / "F19MOD").write_bytes(mod_blob)

    # Write patched RUNME.TOS (with updated F23 size!)
    patched_runme = patch_runme(runme_raw, f23_size=len(f23))
    (out_dir / "RUNME.TOS").write_bytes(patched_runme)

    print(
        f"Built F-19 v{VERSION} -> {out_dir} | features={sorted(feats)} | "
        f"RUNME={len(patched_runme)} B | F19STE={len(blob)} B | F19SFX={len(sfx_blob)} B | "
        f"F19MUS={len(mus_blob)} B | F19MOD={len(mod_blob)} B | F19CAM={len(cam_blob)} B | "
        f"F19CAR={len(car_blob)} B | F23={len(f23)} B | sites={len(sites)}"
    )


def cmd_live(args):
    """Emit <out>.img + <out>.json for deterministic snapshot A/B testing via stharness."""
    feats = parse_features(args.only, args.with_lut, args.with_blt)
    verify_orig(feats)

    code_b, _ = assemble_payload()
    code = bytearray(code_b)
    set_opt_flags(code, feats)
    # lut_src_off = 0 and ac_src_off = 0 because live image places LUTs/AC table directly
    struct.pack_into(">I", code, 0x88, 0)
    struct.pack_into(">H", code, 0xEE, 0)
    # Pre-populate hardware block for 1 MB 8 MHz STE PAL (matches snapshot machine)
    struct.pack_into(">IIIIHHHHH", code, 0x08,
                     0x00010000, 0x00010000, 0, 3,
                     0, 0,
                     1 if "dma" in feats else 0,
                     1 if "blt" in feats else 0,
                     opt_flags_for(feats))

    sfx_blob = f117a_aud.build_f19sfx_blob()
    mod_blob = f117a_mod.build_f19mod(verify=True)
    ui_blob = assemble_ui()
    edge_tbl = build_edge_recip_tbl()
    span_l, span_r = build_span_xluts()
    vol_tbl = build_vol_tbl()

    # Pre-populate M2 runtime flags at $0b30a0..$0b30bb (1 MB STE snapshot)
    struct.pack_into(">HHHHHH", code, 0xA0,
                     1,                                 # hw_ste_pal_ok
                     1 if "f117_model" in feats else 0, # cfg_f117_model
                     1 if "ste_pal" in feats else 0,    # cfg_ste_pal
                     1 if "ste_pal" in feats else 0,    # cfg_cockpit_split
                     0,                                 # tb_split_active ($a8)
                     0)                                 # cfg_sky_grad ($aa) — horizon bands removed
    struct.pack_into(">I", code, 0xB8, 0xFFFFFFFF)      # pal_cache_key = -1
    # Pre-populate M3 runtime flags at $0b30bc..$0b30cf (f19_ui.bin already placed at $0d0000)
    struct.pack_into(">IIHHHHHH", code, 0xBC,
                     0,                                 # ui_src_off = 0 (already placed)
                     len(ui_blob),                      # ui_src_len
                     1,                                 # cfg_jet_eng = 1
                     0,                                 # cfg_mfd_speed = 0 (1X stock)
                     1 if "proj_lut" in feats else 0,   # recip_z_built
                     0,                                 # ui_menu_active
                     0,                                 # ui_cursor
                     0xFFFF)                            # mfd_last_mode

    total_len = (F19MOD_ADDR - PAYLOAD_BASE) + len(mod_blob)
    assert total_len <= (F19CAM_ADDR - PAYLOAD_BASE), f"live image overflow: {total_len}"
    blob = bytearray(total_len)
    blob[0 : len(code)] = code
    blob[VOL_TBL_ADDR - PAYLOAD_BASE : VOL_TBL_ADDR - PAYLOAD_BASE + len(vol_tbl)] = vol_tbl
    blob[EDGE_RECIP_ADDR - PAYLOAD_BASE : EDGE_RECIP_ADDR - PAYLOAD_BASE + len(edge_tbl)] = edge_tbl
    blob[SPAN_L_ADDR - PAYLOAD_BASE : SPAN_L_ADDR - PAYLOAD_BASE + len(span_l)] = span_l
    blob[SPAN_R_ADDR - PAYLOAD_BASE : SPAN_R_ADDR - PAYLOAD_BASE + len(span_r)] = span_r
    ac_tbl = (CAM_DIR / "f19_ac_tbl.bin").read_bytes()
    ac_stubs, _ = assemble_ac_stubs()
    blob[AC_TBL_ADDR - PAYLOAD_BASE : AC_TBL_ADDR - PAYLOAD_BASE + len(ac_tbl)] = ac_tbl
    blob[AC_TBL_ADDR + 1080 - PAYLOAD_BASE : AC_TBL_ADDR + 1080 - PAYLOAD_BASE + len(ac_stubs)] = ac_stubs
    blob[F19SFX_ADDR - PAYLOAD_BASE : F19SFX_ADDR - PAYLOAD_BASE + len(sfx_blob)] = sfx_blob
    blob[F19UI_ADDR - PAYLOAD_BASE : F19UI_ADDR - PAYLOAD_BASE + len(ui_blob)] = ui_blob
    blob[F19MOD_ADDR - PAYLOAD_BASE : F19MOD_ADDR - PAYLOAD_BASE + len(mod_blob)] = mod_blob
    if "proj_lut" in feats:
        lut = build_recip_z_tbl()
        blob[RECIP_Z_ADDR - PAYLOAD_BASE : RECIP_Z_ADDR - PAYLOAD_BASE + len(lut)] = lut

    out_prefix = Path(args.out)
    out_prefix.parent.mkdir(parents=True, exist_ok=True)
    img_path = Path(str(out_prefix) + ".img")
    json_path = Path(str(out_prefix) + ".json")
    img_path.write_bytes(blob)

    # Skip boot-only F1A/OV0/F23RAW hooks; split any patch site > 32 bytes so Hatari debugger `w` lines stay < 200 chars
    boot_only = {0x0141B6, 0x014276, 0x00DEF8}
    live_sites = []
    for which, addr, exp, new in get_sites(feats):
        if which in ("OV0", "F23RAW") or addr in boot_only:
            continue
        for off in range(0, len(new), 32):
            chunk = new[off : off + 32]
            live_sites.append({"which": which, "addr": addr + off, "new": chunk.hex()})

    json_path.write_text(json.dumps({
        "version": VERSION,
        "features": sorted(feats),
        "img_base": PAYLOAD_BASE,
        "sites": live_sites,
    }, indent=2))
    print(f"Live bundle -> {img_path} ({len(blob)} B), {json_path} ({len(live_sites)} sites)")


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("verify", "build", "live"):
        p = sub.add_parser(name)
        p.add_argument("--only", default=None, help="Comma-separated feature list")
        p.add_argument("--with-lut", action="store_true", help="Enable optional Reciprocal-Z LUT")
        p.add_argument("--with-blt", action="store_true", help="Enable optional 8MHz STE Blitter sky clear")
        if name in ("build", "live"):
            p.add_argument("--out", default=str(DEFAULT_OUT) if name == "build" else str(WORK_DIR / "live" / "round1"))
    args = ap.parse_args()
    if args.cmd == "verify":
        cmd_verify(args)
    elif args.cmd == "build":
        cmd_build(args)
    elif args.cmd == "live":
        cmd_live(args)


if __name__ == "__main__":
    main()
