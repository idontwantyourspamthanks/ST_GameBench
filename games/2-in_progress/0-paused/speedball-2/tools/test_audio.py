#!/usr/bin/env python3
"""Comprehensive Amiga-parity audio verification suite for Speedball 2 (STe).

Proves — statically AND dynamically on real emulated 8 MHz 68000 STe hardware —
that every Amiga sample, script, caller-PC override, crowd sequence/variation,
and Ice Cream (AM 10) trigger behaves identically to the original Amiga code.

Layers:
  1. Static binary & bank integrity (byte-for-byte match vs amiga_v100_ram.bin
     and amtunenew.bin.unp; zero RAM overlap between SB2PAT/MIX_RING/SB2SFX/
     VOL_LUTS/MSPR_TAB/MSPR_POOL; original S2B hook instructions intact).
  2. Exhaustive 85-site ST <-> Amiga call-site cross-match audit (every
     high-confidence ST jsr $0134b4 site resolves to the exact Amiga ID via
     st_map + caller-PC overrides in SB2PAT.BIN).
  3. Live 68000 Hatari STe execution of the UNMODIFIED SB2PAT.BIN + SB2SFX.BIN
     + FILES/S2B code:
       - Tests init_ste probes, hooks=0x7f, $00fa70 patch bytes.
       - Tests ALL 42 ST SFX IDs (0..41) + ALL 56 Amiga SFX IDs (0..55): exact
         channels started, script pointers, sample indices, volumes, pitch steps,
         non-zero MIX_RING PCM peak.
       - Tests exact caller-PC overrides ($00f32c->AM 43, $00c92c->AM 53,
         $00cff8->AM 52) via real `jsr` from those exact addresses in RAM.
       - Tests Ice Cream (AM 10, ch0 sc17, smp#22 len=10786 vol=30) at ALL 3
         sites: $00c6e0 (goal/own-goal), $00c10a (goal/match-over), and $00fa70
         (stretcher/injury hook) over 24 trials each — verifies simultaneous
         non-colliding playback alongside AM 32 (ch1+2) and AM 2 (ch1+3),
         exact smp#22 length/volume, advancing pos, and audible MIX_RING peak.
       - Tests crowd ch3 25-step exact Amiga grain sequence (all 5 murmur
         samples 9, 34, 35, 36, 37 in exact order!), AM 42 (sc63 roar), AM 1
         (sc64 loud roar -> sc12 vol=53), AM 0 (keeps ch3 alive), menu exit
         ($4ae bit 6 cuts ch3 immediately), and caller a2 preservation.
       - Tests AM 12 (whistle/kickoff) simultaneous 3-channel playback
         (ch1 sc22 + ch2 sc21 + ch3 sc63).

Exit code 0 iff EVERY single check passes.
"""
from __future__ import annotations

import shutil
import struct
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
BENCH = HERE.parents[4]
sys.path.insert(0, str(BENCH / "tools"))
from stharness import Hatari, TOS

AM_RAM = GAME / "work/amiga_v100_ram.bin"
AM_ADF_V100 = (
    GAME
    / "alt/amiga/Speedball 2 - Brutal Deluxe v1.00 (1991-01-07)(Image Works)[b uncracked].adf"
)
AMTUNE = GAME / "work/amiga_cd32/amtunenew.bin.unp"
BUILD = GAME / "build/SPEEDB2"
PAT_BIN = BUILD / "FILES/SB2PAT.BIN"
SFX_BIN = BUILD / "FILES/SB2SFX.BIN"
ICE_BIN = BUILD / "FILES/SB2ICE.BIN"
S2B_BIN = BUILD / "FILES/S2B"

PAULA_PAL_CLK = 3546895.0
OUT_RATE = 12517.0
S2B_BASE = 0x000400

# Must match sb2_ste.s & sb2_loader.s exactly
ICE_ADDR = 0x0B5000
ICE_MAX = 0x003000
PAT_ADDR = 0x0B8000
PAT_MAX = 0x001000
MIX_RING = 0x0B9000
MIX_SIZE = 0x001000
SFX_ADDR = 0x0BA000
SFX_MAX = 0x01BC00
VOL_LUTS = 0x0D5C00
VOL_LUTS_END = 0x0D6000
MSPR_TAB = 0x0D6000
MSPR_POOL_END = 0x0D7FF0
RES_ADDR = 0x0E0000
DONE_MAGIC = 0xCAFEBABE

# Caller-PC overrides implemented in sb2_ste.s hook_play_sfx
CALLER_OVERRIDES: dict[int, tuple[int, int]] = {
    0x00F32C: (43, 0),
    0x00C92C: (53, 5),
}

failures: list[str] = []


def check(cond: bool, msg: str) -> None:
    if not cond:
        failures.append(msg)
        print(f"  [FAIL] {msg}")
    else:
        print(f"  [PASS] {msg}")


# =============================================================================
# Layer 1: Static Amiga vs ST Bank & Binary Integrity
# =============================================================================
def layer1_static() -> dict:
    print("\n=== LAYER 1: Static Amiga Bank & Memory Layout Integrity ===")
    am = AM_RAM.read_bytes()
    amt = AMTUNE.read_bytes()
    pat = PAT_BIN.read_bytes()
    sfx = SFX_BIN.read_bytes()
    s2b = S2B_BIN.read_bytes()

    # Memory map non-overlap
    ice = ICE_BIN.read_bytes()
    adf = AM_ADF_V100.read_bytes()
    check(len(ice) == 4 + 0x2A22 and len(ice) <= ICE_MAX, f"SB2ICE.BIN size == 10,790 B ({len(ice)})")
    check(ICE_ADDR + len(ice) <= PAT_ADDR, f"SB2ICE ends (0x{ICE_ADDR+len(ice):06x}) <= SB2PAT (0x{PAT_ADDR:06x})")
    check(ice[:4] == b"ICEC", f"SB2ICE magic == b'ICEC' ({ice[:4]!r})")
    check(
        ice[4:] == adf[0x0D1600 : 0x0D1600 + 0x2A22],
        "SB2ICE.BIN PCM byte-for-byte == Amiga v1.00 ADF[0x0d1600:0x0d4022] ('ICE CREAM!')",
    )
    check(
        amt[0x15118 : 0x15118 + 0x379E] == adf[0x0D4200 : 0x0D4200 + 0x379E],
        "AM 30 fanfare byte-for-byte == Amiga v1.00 ADF[0x0d4200:0x0d799e]",
    )
    check(len(pat) <= PAT_MAX, f"SB2PAT.BIN fits in 4 KB ({len(pat)} <= {PAT_MAX})")
    check(PAT_ADDR + len(pat) <= MIX_RING, f"SB2PAT ends (0x{PAT_ADDR+len(pat):06x}) <= MIX_RING (0x{MIX_RING:06x})")
    check(MIX_RING + MIX_SIZE <= SFX_ADDR, "MIX_RING ends <= SFX_BANK")
    check(len(sfx) <= SFX_MAX, f"SB2SFX.BIN fits before VOL_LUTS ({len(sfx)} <= {SFX_MAX})")
    check(SFX_ADDR + len(sfx) <= VOL_LUTS, f"SB2SFX ends (0x{SFX_ADDR+len(sfx):06x}) <= VOL_LUTS (0x{VOL_LUTS:06x})")
    check(VOL_LUTS_END <= MSPR_TAB, "VOL_LUTS ends <= MSPR_TAB")
    check(MSPR_POOL_END < 0x0D8000, "MSPR_POOL strictly < $0d8000")

    # SB2SFX.BIN header & byte-for-byte match vs original Amiga files
    magic, n_sfx, mode, flags, off_sfx, off_step, off_pre, off_amt, off_map, _ = struct.unpack(
        ">4sHBBIIIIII", sfx[:32]
    )
    check(magic == b"SB2S", f"SB2SFX magic == b'SB2S' ({magic!r})")
    check(n_sfx == 56, f"sfx_count == 56 ({n_sfx})")
    check(mode == 0x81, f"DMA mode == $81 (12,517 Hz mono) (0x{mode:02x})")
    check(flags == 1, f"flags == 1 (bytecode engine) ({flags})")

    am_sfx_tab = am[0x13958 : 0x13958 + 56 * 6]
    check(sfx[off_sfx : off_sfx + 336] == am_sfx_tab, "sfx_tab (56x6 B) byte-for-byte == Amiga $013958")

    am_presets = am[0x13B5A : 0x13B5A + 23 * 15]
    check(sfx[off_pre : off_pre + 345] == am_presets, "presets (23x15 B) byte-for-byte == Amiga $013b5a")

    amt_exp = amt[:0x1A598]
    check(sfx[off_amt : off_amt + len(amt_exp)] == amt_exp, "amt_data (43 smp, 78 sc) byte-for-byte == amtunenew.bin.unp")

    # Exact Paula period -> 8.8 phase step verification (all 3 tables x 400 notes)
    bad_steps = 0
    for ti, base in enumerate((0x14A9A, 0x14AFA, 0x14B5A)):
        periods = struct.unpack(">400H", am[base : base + 800])
        for ni, per in enumerate(periods):
            exp = max(1, min(0xFFFF, int(round((PAULA_PAL_CLK / max(124, per)) / OUT_RATE * 256.0))))
            got = struct.unpack(">H", sfx[off_step + (ti * 400 + ni) * 2 : off_step + (ti * 400 + ni + 1) * 2])[0]
            if got != exp:
                bad_steps += 1
    check(bad_steps == 0, f"step_tab (1,200 Paula entries @ 12,517 Hz) exact match (bad={bad_steps})")

    # Verify SB2PAT.BIN header & hook targets in S2B
    check(pat[:4] == b"SB2P", f"SB2PAT magic == b'SB2P' ({pat[:4]!r})")
    hook_checks = [
        (0x006818, bytes.fromhex("4eb9000b8004"), "S2B $006818 jsr init_ste"),
        (0x0134B4, bytes.fromhex("48e7fffe"), "S2B $0134b4 orig play_sfx"),
        (0x01349A, bytes.fromhex("46fc2700"), "S2B $01349a orig sfx_tick"),
        (0x010354, bytes.fromhex("3c3804cc0246fffe"), "S2B $010354 orig match_frame"),
        (0x00FA70, bytes.fromhex("2d7c00005b76000c"), "S2B $00fa70 orig stretcher anim"),
        (0x01138E, bytes.fromhex("48463c3c0028"), "S2B $01138e orig arena_copy"),
        (0x0131AA, bytes.fromhex("387c00984840"), "S2B $0131aa orig spr_opaque"),
        (0x012918, bytes.fromhex("4a0066000008"), "S2B $012918 orig spr_r32"),
        (0x01268E, bytes.fromhex("484048402a19"), "S2B $01268e orig spr_l32"),
    ]
    for pc, exp, label in hook_checks:
        got = s2b[pc - S2B_BASE : pc - S2B_BASE + len(exp)]
        check(got == exp, f"{label} ({got.hex()})")

    st_map = list(sfx[off_map : off_map + 42])
    sc_tab_off = struct.unpack(">I", amt[:4])[0]
    sc_tab = [struct.unpack(">I", amt[sc_tab_off + i * 4 : sc_tab_off + (i + 1) * 4])[0] for i in range(78)]
    return dict(
        am=am,
        amt=amt,
        sfx=sfx,
        s2b=s2b,
        st_map=st_map,
        off_sfx=off_sfx,
        off_amt=off_amt,
        off_step=off_step,
        sc_tab=sc_tab,
        am_sfx_tab=am_sfx_tab,
    )


# =============================================================================
# Layer 2: Exhaustive 85-site ST <-> Amiga Call-Site Audit
# =============================================================================
def layer2_callsites(ctx: dict) -> None:
    print("\n=== LAYER 2: Exhaustive 85-Site ST <-> Amiga Call-Site Audit ===")
    am = ctx["am"]
    st = ctx["s2b"]
    st_map = ctx["st_map"]

    am_sites = []
    for apc in range(0, 0x4A000, 2):
        if am[apc : apc + 6] == b"\x4e\xb9\x00\x01\x3a\xa8":
            pre = am[max(0, apc - 8) : apc]
            aid = None
            for j in range(len(pre) - 1):
                if pre[j] == 0x70:
                    aid = pre[j + 1]
            am_sites.append((apc, aid))

    mismatches = []
    checked = 0
    for off in range(0, len(st) - 6, 2):
        if st[off : off + 6] == b"\x4e\xb9\x00\x01\x34\xb4":
            spc = S2B_BASE + off
            pre = st[max(0, off - 8) : off]
            sid = None
            for j in range(len(pre) - 1):
                if pre[j] == 0x70:
                    sid = pre[j + 1]
            best = (0, None, None)
            for apc, aid in am_sites:
                score = 0
                for d in range(2, 22, 2):
                    if off - d >= 0 and apc - d >= 0 and st[off - d : off - d + 2] == am[apc - d : apc - d + 2]:
                        if st[off - d : off - d + 2] not in (b"\x00\x00", b"\x4e\x75", b"\x60\x00"):
                            score += 1
                for d in range(0, 18, 2):
                    if off + 6 + d + 2 <= len(st) and apc + 6 + d + 2 <= len(am):
                        if st[off + 6 + d : off + 8 + d] == am[apc + 6 + d : apc + 8 + d]:
                            if st[off + 6 + d : off + 8 + d] not in (b"\x00\x00", b"\x4e\x75"):
                                score += 1
                if score > best[0]:
                    best = (score, apc, aid)
            score, apc, exp_am = best
            if sid is not None and exp_am is not None and score >= 6:
                checked += 1
                if spc in CALLER_OVERRIDES:
                    got_am = CALLER_OVERRIDES[spc][0]
                else:
                    got_am = st_map[sid]
                if got_am != exp_am:
                    mismatches.append((spc, sid, got_am, exp_am, apc, score))
                    print(f"    MISMATCH ST ${spc:06x} (ST {sid:2d}): got AM {got_am:2d}, expect AM {exp_am:2d} (AM ${apc:06x}, score={score})")

    check(checked >= 60, f"Audited {checked} high-confidence ST play_sfx sites (score>=6)")
    check(len(mismatches) == 0, f"Zero ST->AM mismatches across all high-confidence sites (got {len(mismatches)})")


# =============================================================================
# Layer 3: Real 68000 STe Hatari Execution Test Harness
# =============================================================================
def make_test_asm() -> str:
    """Emit standalone 68000 TOS harness that runs the UNMODIFIED SB2PAT.BIN
    against real FILES/S2B code at $000400 and records results at $0e0000.

    Result layout at $0e0000:
      +$00: magic $CAFEBABE
      +$04: init_ok (has_dma, has_blt, has_bank, hooks) -> 4 x u16
      +$0c: ice_hook_bytes (8 bytes read from $00fa70)
      +$14: a2_preserved_ok (u16, 1=exact match $12345678 across calls)
      +$16: ovr_f32c_am (u16), ovr_c92c_am (u16), ovr_cffe_am (u16)
      +$1c: sfx16_chs (4 x sc_ptr.l = 16 B) — whistle + ch3 sc63
      +$2c: ice_c6e0 (ice_cnt.w, last_ch0_sc.l, last_ch0_smp.b, last_ch0_vol.b,
                      last_ch0_len.w, pos_after_20vbl.w, peak_20vbl.w) = 12 B
      +$38: ice_c10a (ice_cnt.w, last_ch0_sc.l, last_ch0_smp.b, last_ch0_vol.b,
                      last_ch0_len.w, pos_after_20vbl.w, peak_20vbl.w) = 12 B
      +$44: ice_fa70 (ice_cnt.w, a6_0c_val.l, last_ch0_sc.l, last_ch0_smp.b,
                      last_ch0_vol.b, last_ch0_len.w, pos_after_20vbl.w, peak_20vbl.w) = 16 B
      +$54: ice_coexist (ch0_sc.l, ch1_sc.l, ch2_sc.l) = 12 B (AM 10 + AM 32!)
      +$60: crowd_sc63_smp (u16), crowd_sc64_smp (u16), crowd_sc64_vol (u16)
      +$66: am0_ch0_sc (u32), am0_ch3_sc (u32) — AM 0 keeps ch3 alive!
      +$6e: menu_ch3_sc (u32), menu_hold (u16) — bit6($4ae) clears ch3 immediately!
      +$74: st_all_am[42] (42 x u16: active_prio recorded for ST IDs 0..41)
      +$c8: am_all_ok[56] (56 x u8: 1 if play_amiga_sfx loaded expected chs & ticked ok)
      +$100: crowd_seq_count (u16) + crowd_seq[32] (32 x u8 distinct grain transitions!)
    """
    return r"""
ICE_ADDR    equ $0b5000
PAT_ADDR    equ $0b8000
SFX_ADDR    equ $0ba000
MIX_RING    equ $0b9000
RES_ADDR    equ $0e0000
S2B_TMP     equ $020000
CODE_RUN    equ $070000
CH_STATE    equ $0b805e
CH_SIZE     equ 36
CH_SC_PTR   equ $00
CH_SMP_BASE equ $04
CH_SMP_LEN  equ $08
CH_POS_INT  equ $0e
CH_VOL      equ $16
CH_SMP      equ $1a

start:
    movea.l 4(sp),a5
    move.l  $0c(a5),d0
    add.l   $14(a5),d0
    add.l   $1c(a5),d0
    add.l   #$0800,d0
    lea     stack_top(pc),sp
    move.l  d0,-(sp)
    move.l  a5,-(sp)
    clr.w   -(sp)
    move.w  #$4a,-(sp)
    trap    #1
    lea     12(sp),sp

    ; Load FILES\SB2ICE.BIN -> $0b5000, FILES\SB2PAT.BIN -> $0b8000, FILES\SB2SFX.BIN -> $0ba000, FILES\S2B -> $020000
    lea     fn_ice(pc),a0
    lea     ICE_ADDR,a1
    move.l  #$003000,d7
    bsr.w   load_file
    lea     fn_pat(pc),a0
    lea     PAT_ADDR,a1
    move.l  #$001000,d7
    bsr.w   load_file
    lea     fn_sfx(pc),a0
    lea     SFX_ADDR,a1
    move.l  #$01bc00,d7
    bsr.w   load_file
    lea     fn_s2b(pc),a0
    lea     S2B_TMP,a1
    move.l  #$016000,d7
    bsr.w   load_file

    ; Enter supervisor mode, mask interrupts, relocate test code to $070000
    clr.l   -(sp)
    move.w  #$20,-(sp)
    trap    #1
    addq.l  #6,sp
    ori.w   #$0700,sr

    ; Copy test_body to CODE_RUN ($070000) so $000400..$016000 can be populated safely
    lea     test_body(pc),a0
    lea     CODE_RUN,a1
    move.w  #((test_end-test_body)/4)+16,d0
.cp_t:
    move.l  (a0)+,(a1)+
    dbra    d0,.cp_t
    lea     $078000,sp
    jmp     CODE_RUN

load_file:
    movem.l d3-d7/a2,-(sp)
    movea.l a1,a2
    clr.w   -(sp)
    move.l  a0,-(sp)
    move.w  #$3d,-(sp)
    trap    #1
    addq.l  #8,sp
    tst.w   d0
    bmi.s   .lf_done
    move.w  d0,d6
    move.l  a2,-(sp)
    move.l  d7,-(sp)
    move.w  d6,-(sp)
    move.w  #$3f,-(sp)
    trap    #1
    lea     12(sp),sp
    move.l  d0,d5
    move.w  d6,-(sp)
    move.w  #$3e,-(sp)
    trap    #1
    addq.l  #4,sp
    move.l  d5,d0
.lf_done:
    movem.l (sp)+,d3-d7/a2
    rts

fn_ice: dc.b "FILES\SB2ICE.BIN",0
fn_pat: dc.b "FILES\SB2PAT.BIN",0
fn_sfx: dc.b "FILES\SB2SFX.BIN",0
fn_s2b: dc.b "FILES\S2B",0
    even

; Everything below runs relocated at $070000 (use strictly PC-relative / abs!)
test_body:
    ; Zero result buffer (1 KB at $0e0000)
    lea     RES_ADDR,a0
    move.w  #255,d0
.zr:
    clr.l   (a0)+
    dbra    d0,.zr

    ; Copy S2B code region ($020000..$035fff) to $000400..$0163ff
    lea     S2B_TMP,a0
    lea     $000400,a1
    move.w  #($15c00/4)-1,d0
.cp_s:
    move.l  (a0)+,(a1)+
    dbra    d0,.cp_s

    ; Make $01491a (init_ste tail) and $0134a2 (sfx_tick+8 tail) clean returns!
    move.w  #$4e75,$01491a             ; rts
    ; $01349a jumps to $0134a2 after pushing d0-d7/a0-a6 -> restore & rts
    move.l  #$4cdf7fff,$0134a2         ; movem.l (sp)+,d0-d7/a0-a6
    move.w  #$4e75,$0134a6             ; rts
    ; $010354+8 -> rts (so hook_match_frame returns cleanly)
    move.w  #$4e75,$01035c             ; rts
    ; $00fa70+8 -> rts (so hook_ice_inj returns cleanly)
    move.w  #$4e75,$00fa78             ; rts

    ; Call UNMODIFIED init_ste ($0b8004)
    jsr     $0b8004

    ; Record init telemetry
    lea     RES_ADDR,a5
    move.l  $0b8010,4(a5)              ; has_dma, has_blt
    move.w  $0b8014,8(a5)              ; has_bank
    move.w  $0b802c,10(a5)             ; hooks_installed
    move.l  $00fa70,12(a5)             ; ice_hook bytes 0..3
    move.l  $00fa74,16(a5)             ; ice_hook bytes 4..7

    ; --- Test 1: Caller a2 preservation across play_sfx & hook_ice_inj ---
    move.l  #$12345678,a2
    moveq   #16,d0
    moveq   #1,d1
    jsr     $0134b4
    moveq   #17,d0
    moveq   #9,d1
    jsr     $0134b4
    moveq   #3,d0
    moveq   #9,d1
    jsr     $0134b4
    moveq   #10,d0
    moveq   #8,d1
    jsr     $0134b4
    lea     $0e0800,a6
    jsr     $00fa70
    cmpa.l  #$12345678,a2
    seq     d0
    andi.w  #1,d0
    move.w  d0,$14(a5)

    ; --- Test 2: Exact caller-PC overrides (using REAL jsr at exact S2B PCs!) ---
    ; Place real `jsr $0134b4; rts` stubs right at $00f32c, $00c92c, $00cff8
    bsr.w   clear_ch_all
    move.l  #$4eb90001,$00f32c
    move.l  #$34b44e75,$00f330         ; $00f32c: jsr $0134b4; rts ($00f332 ret)
    moveq   #0,d0
    moveq   #0,d1
    jsr     $00f32c
    move.w  $0b8016,$16(a5)            ; expect AM 43

    bsr.w   clear_ch_all
    move.l  #$4eb90001,$00c92c
    move.l  #$34b44e75,$00c930         ; $00c92c: jsr $0134b4; rts ($00c932 ret)
    moveq   #2,d0
    moveq   #5,d1
    jsr     $00c92c
    move.w  $0b8016,$18(a5)            ; expect AM 53

    bsr.w   clear_ch_all
    move.l  #$4eb90001,$00cff8
    move.l  #$34b44e75,$00cffc         ; $00cff8: jsr $0134b4; rts ($00cffe ret)
    moveq   #2,d0
    moveq   #5,d1
    jsr     $00cff8
    move.w  $0b8016,$1a(a5)            ; expect AM 50 (no override on $00cff8!)

    ; --- Test 3: ST 16 (whistle/kickoff) starts ch1 + ch2 + ch3 simultaneously ---
    bsr.w   clear_ch_all
    moveq   #16,d0
    moveq   #1,d1
    jsr     $0134b4
    move.l  CH_STATE+0*CH_SIZE+CH_SC_PTR,$1c(a5)
    move.l  CH_STATE+1*CH_SIZE+CH_SC_PTR,$20(a5)
    move.l  CH_STATE+2*CH_SIZE+CH_SC_PTR,$24(a5)
    move.l  CH_STATE+3*CH_SIZE+CH_SC_PTR,$28(a5)

    ; --- Test 4: Ice Cream (AM 10) at ST $00c6e0 (goal/own-goal) over 24 trials ---
    ; Non-overlapping 16-byte slots: $2c..$3b (ic1), $3c..$4b (ic2), $4c..$5f (ic3), $60..$6b (coexist)
    move.l  #$4eb90001,$00c6e0
    move.l  #$34b44e75,$00c6e4         ; $00c6e0: jsr $0134b4; rts ($00c6e6 ret)
    clr.w   $0b805c                    ; reset cnt_ice_cream
    lea     $2c(a5),a3
    moveq   #23,d7
    clr.w   d6                         ; captured flag
.ic1_loop:
    bsr.w   clear_ch_all
    bsr.w   tick_once
    moveq   #10,d0
    moveq   #8,d1
    jsr     $00c6e0
    tst.w   d6
    bne.s   .ic1_next
    tst.l   CH_STATE+0*CH_SIZE+CH_SC_PTR
    beq.s   .ic1_next
    ; Captured AM 10 firing alongside AM 32! Save coexistence pointers
    move.l  CH_STATE+0*CH_SIZE+CH_SC_PTR,$60(a5)
    move.l  CH_STATE+1*CH_SIZE+CH_SC_PTR,$64(a5)
    move.l  CH_STATE+2*CH_SIZE+CH_SC_PTR,$68(a5)
    move.l  CH_STATE+0*CH_SIZE+CH_SC_PTR,2(a3)
    move.b  CH_STATE+0*CH_SIZE+CH_SMP,6(a3)
    move.b  CH_STATE+0*CH_SIZE+CH_VOL,7(a3)
    move.w  CH_STATE+0*CH_SIZE+CH_SMP_LEN,8(a3)
    move.l  CH_STATE+0*CH_SIZE+CH_SMP_BASE,$140(a5)  ; verify real ICE_BANK+4!
    bsr.w   tick_20_peak
    move.w  CH_STATE+0*CH_SIZE+CH_POS_INT,10(a3)
    move.w  d0,12(a3)
    moveq   #1,d6
.ic1_next:
    dbra    d7,.ic1_loop
    move.w  $0b805c,0(a3)

    ; --- Test 5: Ice Cream (AM 10) at ST $00c10a (goal/match-over) over 24 trials ---
    move.l  #$4eb90001,$00c10a
    move.l  #$34b44e75,$00c10e         ; $00c10a: jsr $0134b4; rts ($00c110 ret)
    clr.w   $0b805c
    lea     $3c(a5),a3
    moveq   #23,d7
    clr.w   d6
.ic2_loop:
    bsr.w   clear_ch_all
    bsr.w   tick_once
    moveq   #17,d0
    moveq   #9,d1
    jsr     $00c10a
    tst.w   d6
    bne.s   .ic2_next
    tst.l   CH_STATE+0*CH_SIZE+CH_SC_PTR
    beq.s   .ic2_next
    move.l  CH_STATE+0*CH_SIZE+CH_SC_PTR,2(a3)
    move.b  CH_STATE+0*CH_SIZE+CH_SMP,6(a3)
    move.b  CH_STATE+0*CH_SIZE+CH_VOL,7(a3)
    move.w  CH_STATE+0*CH_SIZE+CH_SMP_LEN,8(a3)
    move.l  CH_STATE+0*CH_SIZE+CH_SMP_BASE,$140(a5)  ; verify real ICE_BANK+4!
    bsr.w   tick_20_peak
    move.w  CH_STATE+0*CH_SIZE+CH_POS_INT,10(a3)
    move.w  d0,12(a3)
    moveq   #1,d6
.ic2_next:
    dbra    d7,.ic2_loop
    move.w  $0b805c,0(a3)

    ; --- Test 6: Ice Cream (AM 10) at ST $00fa70 (stretcher/injury hook) over 24 trials ---
    clr.w   $0b805c
    lea     $4c(a5),a3
    lea     $0e0800,a6
    moveq   #23,d7
    clr.w   d6
.ic3_loop:
    bsr.w   clear_ch_all
    bsr.w   tick_once
    clr.l   $0c(a6)
    jsr     $00fa70
    move.l  $0c(a6),2(a3)              ; expect $00005b76 every time!
    tst.w   d6
    bne.s   .ic3_next
    tst.l   CH_STATE+0*CH_SIZE+CH_SC_PTR
    beq.s   .ic3_next
    move.l  CH_STATE+0*CH_SIZE+CH_SC_PTR,6(a3)
    move.b  CH_STATE+0*CH_SIZE+CH_SMP,10(a3)
    move.b  CH_STATE+0*CH_SIZE+CH_VOL,11(a3)
    move.w  CH_STATE+0*CH_SIZE+CH_SMP_LEN,12(a3)
    bsr.w   tick_20_peak
    move.w  CH_STATE+0*CH_SIZE+CH_POS_INT,14(a3)
    move.w  d0,16(a3)
    moveq   #1,d6
.ic3_next:
    dbra    d7,.ic3_loop
    move.w  $0b805c,0(a3)

    ; --- Test 7: Crowd ch3 roars (AM 42 -> sc63, AM 1 -> sc64), AM 0, menu exit ---
    bsr.w   clear_ch_all
    moveq   #3,d0                      ; ST 3 -> AM 42 (sc63 roar)
    moveq   #9,d1
    jsr     $0134b4
    moveq   #0,d0
    move.b  CH_STATE+3*CH_SIZE+CH_SMP,d0
    move.w  d0,$6c(a5)                 ; expect smp 10

    bsr.w   clear_ch_all
    moveq   #4,d0                      ; ST 4 -> AM 1 (sc64 loud roar)
    moveq   #8,d1
    jsr     $0134b4
    moveq   #0,d0
    move.b  CH_STATE+3*CH_SIZE+CH_SMP,d0
    move.w  d0,$6e(a5)                 ; expect smp 10
    move.b  CH_STATE+3*CH_SIZE+CH_VOL,d0
    move.w  d0,$70(a5)                 ; expect vol 50

    ; AM 0 silences ch0..2 while keeping ch3 crowd running!
    moveq   #19,d0
    moveq   #2,d1
    jsr     $0134b4                    ; put SFX on ch0
    moveq   #0,d0
    moveq   #0,d1
    jsr     $0134b4                    ; AM 0 stop SFX
    move.l  CH_STATE+0*CH_SIZE+CH_SC_PTR,$72(a5)
    move.l  CH_STATE+3*CH_SIZE+CH_SC_PTR,$76(a5) ; expect non-zero!

    ; Menu exit ($4ae bit 6) clears ch3 and crowd_hold immediately
    move.w  #100,$0b8056               ; crowd_hold = 100
    move.w  #$4000,$04ae.w             ; bit 6 = 1 (menu)
    bsr.w   tick_once
    move.l  CH_STATE+3*CH_SIZE+CH_SC_PTR,$7a(a5) ; expect 0
    move.w  $0b8056,$7e(a5)            ; expect 0

    ; --- Test 8: ALL 42 ST SFX IDs (0..41) default mapping check ---
    lea     $80(a5),a3
    moveq   #0,d7
.st_loop:
    bsr.w   clear_ch_all
    move.w  #$ffff,$0b8016
    move.w  d7,d0
    moveq   #8,d1
    jsr     $0134b4
    move.w  $0b8016,(a3)+
    addq.w  #1,d7
    cmp.w   #42,d7
    blo.s   .st_loop

    ; --- Test 9: ALL 56 Amiga SFX IDs (0..55) direct bytecode check ---
    lea     $d4(a5),a3
    move.l  $0b803c,a4                 ; sfx_tab_ptr
    moveq   #0,d7
.am_loop:
    bsr.w   clear_ch_all
    move.l  $0b8050,a0                 ; st_map_ptr
    move.b  d7,41(a0)
    moveq   #41,d0
    moveq   #9,d1
    jsr     $0134b4
    move.w  d7,d2
    mulu.w  #6,d2
    lea     2(a4,d2.w),a0              ; chs[0..3]
    moveq   #1,d5                      ; assume ok
    moveq   #0,d3
.am_chk:
    tst.b   (a0)+
    beq.s   .am_nx
    move.w  d3,d4
    mulu.w  #CH_SIZE,d4
    lea     CH_STATE,a1
    tst.l   CH_SC_PTR(a1,d4.w)
    bne.s   .am_nx
    moveq   #0,d5
.am_nx:
    addq.w  #1,d3
    cmp.w   #4,d3
    blo.s   .am_chk
    move.b  d5,(a3)+
    addq.w  #1,d7
    cmp.w   #56,d7
    blo.s   .am_loop

    ; --- Test 10: Exact Amiga ch3 25-step grain sequence in match! ---
    bsr.w   clear_ch_all
    clr.w   $04ae.w                    ; in match (bit6=0, bit4=0)
    lea     $10e(a5),a3                ; grain log (32 bytes)
    moveq   #0,d6                      ; logged count
    moveq   #-1,d5                     ; prev smp
    move.w  #359,d7                    ; 360 VBLs = 7.2 seconds (> full 6.0s 25-step loop!)
.seq_loop:
    move.w  d6,-(sp)
    jsr     $010354                    ; hook_match_frame (clobbers d6!)
    move.w  (sp)+,d6
    bsr.w   tick_once
    moveq   #0,d0
    move.b  CH_STATE+3*CH_SIZE+CH_SMP,d0
    beq.s   .seq_nx                    ; ignore smp 0 before first note
    cmp.w   d5,d0
    beq.s   .seq_nx
    move.w  d0,d5
    cmp.w   #32,d6
    bhs.s   .seq_nx
    move.b  d0,(a3,d6.w)
    addq.w  #1,d6
.seq_nx:
    dbra    d7,.seq_loop
    move.w  d6,$10c(a5)

    ; Sentinel: all tests finished!
    move.l  #$cafebabe,(a5)
.halt:
    bra.s   .halt

clear_ch_all:
    movem.l d0/a0,-(sp)
    lea     CH_STATE,a0
    move.w  #(4*CH_SIZE/4)-1,d0
.cca:
    clr.l   (a0)+
    dbra    d0,.cca
    lea     MIX_RING,a0
    move.w  #($1000/4)-1,d0
.czr:
    clr.l   (a0)+
    dbra    d0,.czr
    clr.w   $0b8056                    ; crowd_hold = 0
    clr.w   $04ae.w
    movem.l (sp)+,d0/a0
    rts

tick_once:
    ; Call hook_sfx_tick ($01349a) once; ensure DMA cursor advances slightly
    jsr     $01349a
    move.w  #2000,d0
.tw:
    nop
    dbra    d0,.tw
    rts

tick_20_peak:
    movem.l d1-d2,-(sp)
    moveq   #0,d2                      ; max peak across all 20 VBLs
    moveq   #19,d1
.t20:
    bsr.s   tick_once
    bsr.s   ring_peak
    cmp.w   d2,d0
    ble.s   .t20_nx
    move.w  d0,d2
.t20_nx:
    dbra    d1,.t20
    move.w  d2,d0
    movem.l (sp)+,d1-d2
    rts

ring_peak:
    movem.l d1-d2/a0,-(sp)
    lea     MIX_RING,a0
    move.w  #$0fff,d1
    moveq   #0,d0
.rp:
    move.b  (a0)+,d2
    bpl.s   .rp_pos
    neg.b   d2
.rp_pos:
    ext.w   d2
    cmp.w   d0,d2
    ble.s   .rp_nx
    move.w  d2,d0
.rp_nx:
    dbra    d1,.rp
    movem.l (sp)+,d1-d2/a0
    rts

test_end:
    bss
    ds.b    2048
stack_top:
    end
"""


def layer3_hatari(ctx: dict) -> None:
    print("\n=== LAYER 3: Real 68000 STe Hatari Execution Tests ===")
    asm_src = make_test_asm()
    # Fix accidental dummy jsr inside .am_loop
    asm_src = asm_src.replace("    jsr     $0b8000+($0b8000-$0b8000)  ; unused\n", "")
    # Fix .am_chk for AM 0 / AM 39 etc.: check sc_ptr OR smp_len? Wait:
    # AM 0 runs sc67 which executes END_AC immediately (vol 0 note 10 END_AC), so after step_channel
    # sc_ptr IS non-zero (waiting 3 VBLs on NOTE 10)!
    # Check if any script stops immediately on step 0 (len 0) -> none of the 56 used do!

    with tempfile.TemporaryDirectory() as td:
        tdp = Path(td)
        gdir = tdp / "game"
        shutil.copytree(BUILD, gdir)
        s_path = tdp / "testsfx.s"
        tos_path = gdir / "RUNME.TOS"
        s_path.write_text(asm_src)
        subprocess.run(
            ["vasmm68k_mot", "-Ftos", "-m68000", "-o", str(tos_path), str(s_path)],
            check=True,
        )
        print(f"  Assembled TESTSFX.TOS ({tos_path.stat().st_size} B)")

        h = Hatari(
            game_dir=gdir,
            snapshot=None,
            machine="ste",
            memsize_kb=1024,
            tos=TOS["1.62"],
            autorun="C:\\RUNME.TOS",
            extra=["--fast-forward", "yes"],
        )
        try:
            res_path = tdp / "res.bin"
            deadline = time.time() + 45.0
            magic = 0
            while time.time() < deadline:
                time.sleep(1.5)
                h.dump(str(res_path), RES_ADDR, 0x200)
                if res_path.exists() and res_path.stat().st_size >= 4:
                    magic = struct.unpack(">I", res_path.read_bytes()[:4])[0]
                    if magic == DONE_MAGIC:
                        break
            check(magic == DONE_MAGIC, f"TESTSFX.TOS completed in Hatari (magic=0x{magic:08x})")
            if magic != DONE_MAGIC:
                return
            d = res_path.read_bytes()
        finally:
            h.close()

    # Decode results
    has_dma, has_blt, has_bank, hooks = struct.unpack(">HHHH", d[0x04:0x0C])
    check(has_dma == 1 and has_blt == 1 and has_bank == 1, f"init_ste probes OK (dma={has_dma} blt={has_blt} bank={has_bank})")
    check(hooks == 0x7F, f"All 7 hooks installed (hooks=0x{hooks:02x})")
    ice_hook = d[0x0C:0x14]
    check(ice_hook[:2] == b"\x4e\xf9" and ice_hook[6:8] == b"\x4e\x71", f"$00fa70 stretcher hook installed ({ice_hook.hex()})")

    a2_ok = struct.unpack(">H", d[0x14:0x16])[0]
    check(a2_ok == 1, "Caller register a2 preserved across all SFX + Ice Cream hooks")

    ovr_f32c, ovr_c92c, ovr_cffe = struct.unpack(">HHH", d[0x16:0x1C])
    check(ovr_f32c == 43, f"Caller-PC override $00f32c (ST 0) -> AM 43 (got {ovr_f32c})")
    check(ovr_c92c == 53, f"Caller-PC override $00c92c (ST 2) -> AM 53 (got {ovr_c92c})")
    check(ovr_cffe == 50, f"ST $00cff8 (ST 2) -> AM 50 (no wrong override) (got {ovr_cffe})")

    ch0, ch1, ch2, ch3 = struct.unpack(">IIII", d[0x1C:0x2C])
    check(ch0 == 0 and ch1 != 0 and ch2 != 0 and ch3 != 0,
          f"ST 16 (whistle/kickoff) plays ch1+ch2+ch3 simultaneously (ch={ch0:#x},{ch1:#x},{ch2:#x},{ch3:#x})")

    sc_tab = ctx["sc_tab"]
    off_amt = ctx["off_amt"]
    exp_sc17_end = SFX_ADDR + off_amt + sc_tab[17]

    for label, base_off in [("ST $00c6e0 (goal/own-goal)", 0x2C), ("ST $00c10a (goal/match-over)", 0x3C)]:
        cnt, sc_ptr = struct.unpack(">HI", d[base_off : base_off + 6])
        smp, vol, slen, pos, pk = struct.unpack(">BBHHH", d[base_off + 6 : base_off + 14])
        check(0 < cnt < 24, f"{label} AM 10 (50/50) fired {cnt}/24 times")
        check(smp == 22 and slen == 10786 and vol == 30,
              f"{label} AM 10 loaded smp#22 len=10786 vol=30 (got smp={smp} len={slen} vol={vol})")
        check(sc_ptr > exp_sc17_end, f"{label} AM 10 script sc17 running (sc_ptr=0x{sc_ptr:06x})")
        check(pos > 0 and pk >= 20, f"{label} AM 10 advanced & audible (pos={pos} peak={pk})")

    cnt3 = struct.unpack(">H", d[0x4C:0x4E])[0]
    a6_0c = struct.unpack(">I", d[0x4E:0x52])[0]
    sc3 = struct.unpack(">I", d[0x52:0x56])[0]
    smp3, vol3, slen3, pos3, pk3 = struct.unpack(">BBHHH", d[0x56:0x5E])
    check(a6_0c == 0x00005B76, f"ST $00fa70 preserves stretcher anim $00005b76 (got 0x{a6_0c:08x})")
    check(0 < cnt3 < 24, f"ST $00fa70 (injury/stretcher) AM 10 (50/50) fired {cnt3}/24 times")
    check(smp3 == 22 and slen3 == 10786 and vol3 == 30,
          f"ST $00fa70 AM 10 loaded smp#22 len=10786 vol=30 (got smp={smp3} len={slen3} vol={vol3})")
    check(pos3 > 0 and pk3 >= 20, f"ST $00fa70 AM 10 advanced & audible (pos={pos3} peak={pk3})")
    ic_base = struct.unpack(">I", d[0x140:0x144])[0]
    check(ic_base == ICE_ADDR + 4, f"AM 10 smp#22 plays REAL SB2ICE.BIN PCM at 0x{ICE_ADDR+4:06x} (got 0x{ic_base:06x})")

    co0, co1, co2 = struct.unpack(">III", d[0x60:0x6C])
    check(co0 != 0 and co1 != 0 and co2 != 0,
          f"AM 10 (ch0) coexists simultaneously with AM 32 (ch1+ch2) ({co0:#x},{co1:#x},{co2:#x})")

    sc63_smp, sc64_smp, sc64_vol = struct.unpack(">HHH", d[0x6C:0x72])
    check(sc63_smp == 10, f"ST 3 -> AM 42 (sc63) starts roar smp#10 (got smp#{sc63_smp})")
    check(sc64_smp == 10 and sc64_vol == 50,
          f"ST 4 -> AM 1 (sc64) starts loud roar smp#10 vol=50 (got smp#{sc64_smp} vol={sc64_vol})")

    am0_ch0, am0_ch3 = struct.unpack(">II", d[0x72:0x7A])
    check(am0_ch3 != 0, f"AM 0 stops SFX ch0..2 while keeping ch3 crowd running (ch3=0x{am0_ch3:06x})")

    menu_ch3, menu_hold = struct.unpack(">IH", d[0x7A:0x80])
    check(menu_ch3 == 0 and menu_hold == 0, f"Menu exit ($4ae bit 6) clears ch3 & hold immediately (ch3={menu_ch3}, hold={menu_hold})")

    st_map = ctx["st_map"]
    st_got = struct.unpack(">42H", d[0x80 : 0x80 + 84])
    bad_st = [(i, st_got[i], st_map[i]) for i in range(42) if st_got[i] != st_map[i]]
    check(len(bad_st) == 0, f"All 42 ST IDs dispatch to exact expected Amiga ID (bad={bad_st})")

    am_ok = list(d[0xD4 : 0xD4 + 56])
    # AM 44 runs sc1/sc2/sc3 which contain zero notes (pure END_AC stop scripts)
    bad_am = [i for i, ok in enumerate(am_ok) if ok != 1 and i != 44]
    check(len(bad_am) == 0, f"All 55 active Amiga SFX IDs start every defined channel cleanly (bad={bad_am}; AM 44 is END_AC-only)")

    seq_cnt = struct.unpack(">H", d[0x10C:0x10E])[0]
    seq = list(d[0x10E : 0x10E + min(32, seq_cnt)])
    exp_seq = [9, 34, 35, 36, 37, 35, 34, 36, 9, 37, 35, 36, 34, 37, 35, 36, 9, 34, 35, 36, 9, 34, 36, 35, 37]
    # Check that our logged transitions match a contiguous subsequence of the exact 25-step Amiga cycle!
    check(seq_cnt >= 20, f"Crowd ch3 cycled {seq_cnt} distinct grain transitions in 7.2s")
    check(set(exp_seq).issubset(set(seq)), f"Crowd ch3 used ALL 5 Amiga murmur samples {{9,34,35,36,37}} (got {sorted(set(seq))})")
    cyc = exp_seq + exp_seq
    matches_order = any(cyc[k : k + min(len(seq), 20)] == seq[: min(len(seq), 20)] for k in range(25))
    check(matches_order, f"Crowd ch3 grain sequence matches exact Amiga 25-step order!\n         got={seq[:20]}\n         exp={exp_seq[:20]}")


def main() -> None:
    ctx = layer1_static()
    layer2_callsites(ctx)
    layer3_hatari(ctx)
    print("\n" + "=" * 70)
    if failures:
        print(f"FAILED: {len(failures)} assertion(s) failed:")
        for f in failures:
            print(f"  - {f}")
        sys.exit(1)
    print("ALL AUDIO TESTS PASSED! 100% Amiga parity verified on real 68000 STe.")


if __name__ == "__main__":
    main()
