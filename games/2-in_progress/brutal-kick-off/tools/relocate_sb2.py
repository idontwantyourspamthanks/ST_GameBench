#!/usr/bin/env python3
"""Static 68000 relocator for Speedball 2's live simulation & YM2149 SFX engine.

Reads decrypted code, tables, and initialized match state from work/sb2_live_ram.bin
(NOT raw FILES/S2B, which has 2 encrypted opcodes and uninitialized banks!).

Outputs:
  work/sb2_sim_reloc.s       — relocatable vasmm68k_mot 68000 assembly
  build/game/FILES/SB2SIM.SB2 — assembled binary loaded at $082000 (<= 40,960 bytes)
  build/game/FILES/SB2STA.SB2 — rebased initial SB2_STATE ($000400..$0061ff -> 24,064 bytes)
                                loaded at $094000, copied to $08c000 at match start.
"""
from __future__ import annotations

import re
import struct
import subprocess
import sys
from pathlib import Path
import capstone

ROOT = Path(__file__).resolve().parent.parent
RAM_PATH = ROOT / "work" / "sb2_live_ram.bin"
WORK = ROOT / "work"
OUT_FILES = ROOT / "build" / "game" / "FILES"

SB2_SIM_BASE = 0x082000
SB2_SIM_MAX = 40 * 1024        # $082000..$08bfff
SB2_STATE_BASE = 0x08C000
SB2_STATE_OLD0 = 0x000400
SB2_STATE_OLD1 = 0x006200      # 24,064 bytes ($08c000..$091dff)
SB2_STATE_SIZE = SB2_STATE_OLD1 - SB2_STATE_OLD0

# Ordered emission sections (preserving inline PC-relative tables in exact address order!)
SECTIONS = [
    ("code", 0x00A5FA, 0x00A6CE),  # injury stat copy + helpers ($a688, $a6a8)
    ("code", 0x00BB00, 0x00BBF0),  # simulation tick glue (stops before $bbf0 render!)
    ("code", 0x00C200, 0x00D714),  # core sim part 1
    ("data", 0x00D714, 0x00D724),  # 16B direction/angle lookup
    ("code", 0x00D724, 0x010354),  # core sim part 2 (incl $102fa..$10353 powerup helpers)
    ("code", 0x013362, 0x0133A2),  # player stat copy helper
    ("data", 0x013494, 0x01349A),  # $13494.l (ptr) + $13498.w (mute flag)
    ("code", 0x01349A, 0x013560),  # YM2149 SFX engine code part 1
    ("data", 0x013560, 0x01356A),  # YM2149 channel priority/active vars ($13560..$13566)
    ("code", 0x01356A, 0x0135DA),  # YM2149 SFX engine code part 2
    ("ptrs", 0x0135DA, 0x0135E6),  # 3 channel workspace ptrs ($13b0a, $13b40, $13b76)
    ("code", 0x0135E6, 0x01362C),  # YM2149 SFX engine code part 3
    ("ptrs", 0x01362C, 0x013670),  # 17 bytecode handler ptrs ($138ae..$1383e)
    ("code", 0x013670, 0x0139CE),  # YM2149 SFX engine code part 4
    ("data", 0x0139CE, 0x0139D2),  # 4B mixer mask table ($09,$12,$24,$00)
    ("code", 0x0139D2, 0x013A22),  # YM2149 SFX engine code part 5
    ("data", 0x013A22, 0x013BE4),  # YM2149 period table + channel workspace
    ("data", 0x013BE4, 0x014784),  # YM2149 SFX headers + bytecode
    ("ptrs", 0x014784, 0x0148E4),  # YM2149 SFX pointer table (88 longwords)
    ("code", 0x0148E4, 0x01491A),  # 64-bit PRNG
    ("data", 0x014930, 0x01493C),  # PRNG 8B seed + 4B last value
]
CODE_SLICES = [(s, e) for k, s, e in SECTIONS if k == "code"]
PTR_SLICES = [(s, e) for k, s, e in SECTIONS if k == "ptrs"]
ALL_INCLUDED = [(s, e) for _k, s, e in SECTIONS]


def in_included(addr: int) -> bool:
    return any(s <= addr < e for s, e in ALL_INCLUDED)


# Audited classification of ALL immediate constants in [$0400..$6d800] inside CODE_SLICES
IMM_STATE = {
    0x0F0B, 0x0F16, 0x0F21, 0x0F38, 0x0F4F, 0x0FA2,
    0x2C7C, 0x2CE0, 0x2D44, 0x2DA8,
    0x3C5A, 0x3C5C,
    0x4812, 0x488A, 0x48B2, 0x48DA, 0x492A,
    0x4BB2, 0x4FB4, 0x5406,
    0x54C6, 0x5528, 0x554C, 0x5588, 0x55BE, 0x561E,
    0x5B72, 0x5B76, 0x5DA6, 0x5DAA, 0x5DAE, 0x5DB6,
    0x6096, 0x6176,
}
IMM_CODE = {
    0xEB7A, 0xEC0C, 0xED56, 0xF078, 0xF212, 0xF290, 0xF2E2,
    0xF334, 0xF33C, 0xF344, 0x13BD4,
}
IMM_NUMERIC = {
    0x0400, 0x0450, 0x0460, 0x047F, 0x0480, 0x04C0,
    0x0700, 0x08C0, 0x0BB8, 0x0FE0, 0x0FFF, 0x1000, 0x2700,
    0xFFE6, 0xFFF8, 0xFFFB, 0xFFFC, 0xFFFD, 0xFFFE, 0xFFFF,
    0x10200,
}

# External routine redirects
EXT_REDIRECT = {
    0x01195E: "sb2_ext_score_hud",
    0x011C52: "sb2_ext_noop",
    0x011FB0: "sb2_ext_noop",
    0x015CAC: "sb2_joy2",
    0x015CAD: "sb2_joy1",
    0x013498: "sb2_ym_mute",
}

BRANCH_MNEMONICS = {
    "bra", "bsr", "bhi", "bls", "bcc", "bcs", "bne", "beq",
    "bvc", "bvs", "bpl", "bmi", "bge", "blt", "bgt", "ble",
}
DBCC_MNEMONICS = {
    "dbra", "dbf", "dbt", "dbhi", "dbls", "dbcc", "dbcs", "dbne",
    "dbeq", "dbvc", "dbvs", "dbpl", "dbmi", "dbge", "dblt", "dbgt", "dble",
}


def state_expr(addr: int) -> str:
    return f"SB2_STATE+${addr - SB2_STATE_OLD0:04x}"


def code_lbl(addr: int) -> str:
    if addr in EXT_REDIRECT:
        return EXT_REDIRECT[addr]
    return f"sb2_L{addr:06x}"


def rewrite_operand_addrs(op_str: str, cur_addr: int, is_flow: bool) -> str:
    """Rewrite absolute addresses, PC-rel labels, and audited immediates."""
    # First check explicit immediate hex constants in [$0400..$6d800]
    def repl_imm(m: re.Match) -> str:
        val = int(m.group(1), 16)
        if 0x0400 <= val < 0x6D800:
            if val in IMM_STATE:
                return f"#{state_expr(val)}"
            if val in IMM_CODE:
                return f"#{code_lbl(val)}"
            if val in IMM_NUMERIC:
                return m.group(0)
            raise ValueError(f"Unclassified immediate ${val:x} at ${cur_addr:06x}: {op_str}")
        return m.group(0)

    out = re.sub(r"#\$([0-9a-fA-F]+)\b", repl_imm, op_str)

    # Rewrite $XXXX.w (all verified inside $0400..$61ff!) -> (SB2_STATE+$off).l
    def repl_abs_w(m: re.Match) -> str:
        val = int(m.group(1), 16)
        if SB2_STATE_OLD0 <= val < SB2_STATE_OLD1:
            return f"({state_expr(val)}).l"
        raise ValueError(f"Unexpected .w addr ${val:x} at ${cur_addr:06x}: {op_str}")

    out = re.sub(r"(?<!#)\$([0-9a-fA-F]+)\.w\b", repl_abs_w, out)

    # Rewrite $XXXXXX.l
    def repl_abs_l(m: re.Match) -> str:
        val = int(m.group(1), 16)
        if val == 0xFF8800:
            return "$00ff8800.l"
        if val in EXT_REDIRECT:
            return f"({EXT_REDIRECT[val]}).l"
        if in_included(val):
            return f"({code_lbl(val)}).l"
        if SB2_STATE_OLD0 <= val < SB2_STATE_OLD1:
            return f"({state_expr(val)}).l"
        raise ValueError(f"Unexpected .l addr ${val:x} at ${cur_addr:06x}: {op_str}")

    out = re.sub(r"(?<!#)\$([0-9a-fA-F]+)\.l\b", repl_abs_l, out)

    # Rewrite Capstone PC-relative form `$13bac(pc)` and `$135da(pc, d1.w)`
    def repl_pcrel(m: re.Match) -> str:
        val = int(m.group(1), 16)
        if in_included(val):
            return f"{code_lbl(val)}(pc"
        raise ValueError(f"Unexpected PC-rel target ${val:x} at ${cur_addr:06x}: {op_str}")

    out = re.sub(r"\$([0-9a-fA-F]+)\(pc\b", repl_pcrel, out)

    # Rewrite bare flow targets `$xxxx` for branch/jsr/jmp/dbra
    if is_flow:
        def repl_flow(m: re.Match) -> str:
            val = int(m.group(1), 16)
            if val in EXT_REDIRECT:
                return EXT_REDIRECT[val]
            if in_included(val):
                return code_lbl(val)
            raise ValueError(f"Unexpected branch/call target ${val:x} at ${cur_addr:06x}: {op_str}")

        out = re.sub(r"^\$([0-9a-fA-F]+)$", repl_flow, out.strip())
        # Also handle dbcc: `d0, $xxxx`
        out = re.sub(r"(,\s*)\$([0-9a-fA-F]+)$", lambda m: f"{m.group(1)}{code_lbl(int(m.group(2), 16))}" if (in_included(int(m.group(2), 16)) or int(m.group(2), 16) in EXT_REDIRECT) else m.group(0), out)

    return out


def fix_capstone_syntax(mnem: str, ops: str) -> tuple[str, str]:
    """Normalize Capstone M68K output quirks for vasmm68k_mot."""
    # Remove redundant .b/.s on branches -> force .w so growth never overflows 8-bit disp
    base_m = mnem.split(".")[0]
    if base_m in BRANCH_MNEMONICS:
        return f"{base_m}.w", ops
    # Normalize `dbra` -> `dbra` (supported by vasm)
    if mnem == "exg.l":
        mnem = "exg"
    # Normalize `btst.l/bset.l/bclr.l/bchg.l` -> unsized (68000 picks .b for mem, .l for Dn!)
    if base_m in ("btst", "bset", "bclr", "bchg"):
        mnem = base_m
    # Normalize `cmpi.b #$xx, (aX)` etc. — fine in vasm
    # Normalize spaces in `(a0, d0.w)` -> `(a0,d0.w)`
    ops = ops.replace(", ", ",")
    # Fix Capstone `move.w #$xxxx,sr` etc. — fine; fix `btst.l #x,d0` / `bset.b #x,d0`
    # Check scaled index (none on 68000)
    if "*" in ops and "(" in ops:
        raise ValueError(f"Unexpected 68020 index syntax: {mnem} {ops}")
    # Note: vasm treats `(label).l` fine for absolute long; for `jsr (sb2_Lxxxx).l` strip parens around label
    if base_m in ("jsr", "jmp", "lea", "pea"):
        ops = re.sub(r"^\(([a-zA-Z0-9_+$]+)\)\.l$", r"\1", ops)
        ops = re.sub(r"^\(([a-zA-Z0-9_+$]+)\)\.l,", r"\1,", ops)
    return mnem, ops


def generate_asm(ram: bytes) -> str:
    md = capstone.Cs(capstone.CS_ARCH_M68K, capstone.CS_MODE_M68K_000)
    # First pass: collect ALL labels referenced inside code and data pointer table
    labels: set[int] = {
        0x00A5FA, 0x00BB00, 0x00C200, 0x00C406, 0x00C456, 0x00C72C,
        0x00CAA0, 0x00CD00, 0x00CDCC, 0x00CFBA, 0x00EB2E, 0x00F7F4,
        0x00F83A, 0x013362, 0x01349A, 0x0134B4, 0x013820, 0x0148E4,
        0x014930, 0x014938,
    }
    labels.update(IMM_CODE)

    # Pre-scan ALL pointer tables (inline YM2149 + SFX pointer table) & $013494
    for s, e in PTR_SLICES:
        for a in range(s, e, 4):
            v = struct.unpack_from(">I", ram, a)[0]
            if v:
                assert in_included(v), f"Unexpected ptr ${v:x} at ${a:x}"
                labels.add(v)
    v_3494 = struct.unpack_from(">I", ram, 0x013494)[0]
    if 0x013BE4 <= v_3494 < 0x0148E4:
        labels.add(v_3494)

    # Pre-scan ALL code instructions for branch/call/PC-rel/abs-l labels
    dis_blocks: dict[tuple[int, int], list[capstone.CsInsn]] = {}
    for s, e in CODE_SLICES:
        insns = list(md.disasm(ram[s:e], s))
        cur = s
        for ins in insns:
            assert ins.address == cur, f"Disasm gap at ${cur:06x} -> ${ins.address:06x}"
            cur += ins.size
        assert cur == e, f"Disasm truncated at ${cur:06x} (expected ${e:06x})"
        dis_blocks[(s, e)] = insns
        for ins in insns:
            bm = ins.mnemonic.split(".")[0]
            if bm in BRANCH_MNEMONICS or bm in ("jsr", "jmp"):
                m = re.match(r"^\$([0-9a-fA-F]+)$", ins.op_str.strip())
                if m:
                    t = int(m.group(1), 16)
                    if in_included(t):
                        labels.add(t)
            if bm in DBCC_MNEMONICS:
                m = re.search(r",\s*\$([0-9a-fA-F]+)$", ins.op_str)
                if m:
                    t = int(m.group(1), 16)
                    if in_included(t):
                        labels.add(t)
            for m in re.finditer(r"\$([0-9a-fA-F]+)\(pc\b", ins.op_str):
                t = int(m.group(1), 16)
                if in_included(t):
                    labels.add(t)
            for m in re.finditer(r"(?<!#)\$([0-9a-fA-F]+)\.l\b", ins.op_str):
                t = int(m.group(1), 16)
                if in_included(t):
                    labels.add(t)

    # Also ensure every code pointer in SB2_STATE ($2fd0..$303f, $0400..$6200) is a label!
    for a in range(0x2FD0, 0x3040, 4):
        v = struct.unpack_from(">I", ram, a)[0]
        if in_included(v):
            labels.add(v)
    for a in [0x488A, 0x48B2, 0x48DA, 0x4902, 0x492A, 0x4952, 0x497A]:
        v = struct.unpack_from(">I", ram, a + 8)[0]
        if v:
            labels.add(v)
    for base in (0x4BB2, 0x4FB4):
        for i in range(9):
            v = struct.unpack_from(">I", ram, base + i * 0x72 + 8)[0]
            if v:
                labels.add(v)

    # Sanity-check every label in a code slice sits on an instruction boundary
    for (s, e), insns in dis_blocks.items():
        addrs = {ins.address for ins in insns}
        for lbl in labels:
            if s <= lbl < e and lbl not in addrs:
                raise ValueError(f"Mid-instruction label ${lbl:06x} in ${s:06x}..${e:06x}")

    lines: list[str] = [
        "; Auto-generated by tools/relocate_sb2.py from work/sb2_live_ram.bin",
        f"SB2_STATE       equ     ${SB2_STATE_BASE:06x}",
        f"        org     ${SB2_SIM_BASE:06x}",
        "",
        "; --- Fixed Jump & Callback Header ($082000) ---",
        "sb2_entry:",
        "        bra.w   sb2_L00bb00             ; +$00: sb2_sim_tick",
        "        bra.w   sb2_L01349a             ; +$04: sb2_ym_vbl",
        "        bra.w   sb2_L0134b4             ; +$08: sb2_ym_play (d0=sfx, d1=prio)",
        "        bra.w   sb2_ym_silence          ; +$0c: silence YM ch A/B/C safely",
        "cb_award_pts:   dc.l    0               ; +$10: (a0=SB2 score ptr, d1.w=pts)",
        "cb_wall_bounds: dc.l    0               ; +$14: (a5=entity, d6.w=margin) -> d0.b!=0 skips SB2 wall",
        "cb_injury_ko:   dc.l    0               ; +$18: (a5=victim)",
        "cb_tackle_hit:  dc.l    0               ; +$1c: (a4=tackler, a5=victim)",
        "cb_score_hud:   dc.l    0               ; +$20: score HUD refresh notify",
        "sb2_joy1:       dc.b    0               ; +$24: replaces $015cad",
        "sb2_joy2:       dc.b    0               ; +$25: replaces $015cac",
        "sb2_ym_mute:    dc.b    0               ; +$26: replaces $013498",
        "sb2_pad0:       dc.b    0               ; +$27",
        "        bra.w   sb2_L00ffc0             ; +$28: expire active floor-token effect",
        "        dc.l    sb2_L00f344             ; +$2c: idle player handler ptr",
        "",
        "sb2_ext_noop:",
        "        rts",
        "sb2_ext_score_hud:",
        "        tst.l   cb_score_hud",
        "        beq.s   .esh_r",
        "        movem.l d0-d7/a0-a6,-(sp)",
        "        movea.l cb_score_hud(pc),a0",
        "        jsr     (a0)",
        "        movem.l (sp)+,d0-d7/a0-a6",
        ".esh_r: rts",
        "",
        "sb2_ym_silence:",
        "        movem.l d0/a0,-(sp)",
        "        move.w  sr,-(sp)",
        "        ori.w   #$0700,sr",
        "        lea     $00ff8800.l,a0",
        "        move.b  #8,(a0)",
        "        clr.b   2(a0)",
        "        move.b  #9,(a0)",
        "        clr.b   2(a0)",
        "        move.b  #10,(a0)",
        "        clr.b   2(a0)",
        "        move.b  #7,(a0)",
        "        move.b  (a0),d0",
        "        ori.b   #$c0,d0                 ; preserve/set Port A & B output bits!",
        "        move.b  d0,2(a0)",
        "        move.w  (sp)+,sr",
        "        movem.l (sp)+,d0/a0",
        "        rts",
        "",
        "; --- Callback trampoline wrappers (preserve all SB2 regs!) ---",
        "sb2_hook_award_pts:",
        "        tst.l   cb_award_pts",
        "        beq.s   .hap_ok",
        "        movem.l d0-d7/a0-a6,-(sp)",
        "        movea.l cb_award_pts(pc),a1",
        "        jsr     (a1)",
        "        movem.l (sp)+,d0-d7/a0-a6",
        ".hap_ok:",
        "        add.w   d1,(a0)",
        "        btst.b  #7,(SB2_STATE+$4434).l",
        "        rts",
        "",
        "sb2_hook_injury_ko:",
        "        bset.b  #7,(SB2_STATE+$00ae).l",
        "        tst.l   cb_injury_ko",
        "        beq.s   .hik_r",
        "        movem.l d0-d7/a0-a6,-(sp)",
        "        movea.l cb_injury_ko(pc),a0",
        "        jsr     (a0)",
        "        movem.l (sp)+,d0-d7/a0-a6",
        ".hik_r: rts",
        "",
        "sb2_hook_tackle_hit:",
        "        bsr.w   sb2_L00eefc             ; deal authentic SB2 HP & stat damage first!",
        "        tst.l   cb_tackle_hit",
        "        beq.s   .hth_r",
        "        movem.l d0-d7/a0-a6,-(sp)",
        "        movea.l cb_tackle_hit(pc),a0",
        "        jsr     (a0)                    ; a4 = SB2 tackler, a5 = SB2 victim!",
        "        movem.l (sp)+,d0-d7/a0-a6",
        ".hth_r: rts",
        "",
    ]

    # Emit ALL sections in EXACT address order (keeping inline PC-rel tables in place!)
    for kind, s, e in SECTIONS:
        if kind == "code":
            lines.append(f"; === CODE ${s:06x}..${e:06x} ===")
            skip_until = -1
            for ins in dis_blocks[(s, e)]:
                addr = ins.address
                if addr < skip_until:
                    continue
                if addr in labels:
                    lines.append(f"sb2_L{addr:06x}:")

                # Specific surgical hooks/patches:
                if addr == 0x00BB00:
                    lines.append("        lea.l      SB2_STATE+$4412,a6")
                    lines.append("        btst       #$7,$22(a6)")
                    lines.append("        bne.w      .bko_pre_skip")
                    lines.append("        bsr.w      sb2_L00c406             ; CRITICAL: update $28(a5) ball dist & bit6 on-screen!")
                    lines.append("        bsr.w      sb2_L00c456             ; CRITICAL: select closest Blue ($00e2) & Red ($00e6)!")
                    lines.append(".bko_pre_skip:")
                    lines.append("        bsr.w      sb2_L00f83a             ; CRITICAL: Medic stretcher bots state machine!")
                if addr == 0x00BB08:
                    lines.append("        ; skipped bsr.w $00c5dc (KO2 owns goal detection/reset)")
                    continue
                if addr == 0x00BBEC:
                    lines.append("        bsr.w   sb2_L00d07c")
                    lines.append("        rts")
                    continue
                if addr == 0x00C72C:
                    lines.append("        bsr.w   sb2_hook_award_pts")
                    skip_until = 0x00C734
                    continue
                if addr == 0x00CFBA:
                    lines.append("        tst.l   cb_wall_bounds")
                    lines.append("        beq.s   .cwb_skip")
                    lines.append("        movem.l d1-d7/a0-a6,-(sp)")
                    lines.append("        movea.l cb_wall_bounds(pc),a0")
                    lines.append("        jsr     (a0)")
                    lines.append("        movem.l (sp)+,d1-d7/a0-a6")
                    lines.append("        tst.b   d0")
                    lines.append("        beq.s   .cwb_skip")
                    lines.append("        rts")
                    lines.append(".cwb_skip:")
                if addr == 0x00EDF0:
                    lines.append("        bsr.w   sb2_hook_tackle_hit")
                    continue
                if addr == 0x00C382:
                    lines.append("        cmpi.w     #$4f0,$16(a6)         ; BKO: South Grass Y limit")
                    continue
                if addr == 0x00DF12:
                    lines.append("        move.w     #$4f8,d2              ; BKO: AI South goal Y=1272")
                    continue
                if addr == 0x00E39A:
                    lines.append("        addi.w     #$4f8,d2              ; BKO: reflect from South goal")
                    continue
                if addr == 0x00E404:
                    lines.append("        addi.w     #$4f8,d2              ; BKO: reflect from South goal")
                    continue
                if addr == 0x00E5EA:
                    lines.append("        move.w     #$4f8,d3              ; BKO: South goal aim Y=1272")
                    continue
                if addr in (0x00E4CA, 0x00E6EC):
                    lines.append("        cmpi.w     #$498,d2              ; BKO: South GK danger zone (1272-96)")
                    continue
                if addr in (0x00DA5E, 0x00DA76, 0x00E33C, 0x00E7DA):
                    lines.append("        asr.w      #$1,d1                ; BKO: signed avg for negative left-wing x_sb")
                    continue
                if addr in (0x00E5B4, 0x00E7D6):
                    lines.append("        asr.w      #$1,d0                ; BKO: signed avg for negative left-wing x_sb")
                    continue
                if addr in (0x00FE6C, 0x00FEB4):
                    lines.append("        ; BKO: keep tokens in North Steel")
                    continue
                if addr == 0x00FED6:
                    lines.append("        andi.w     #$1c0,d0              ; BKO: keep tokens in North Steel (y_sb=80..528)")
                    continue
                if addr == 0x00CAB6:
                    lines.append("        cmpi.w     #$110,d2              ; BKO: North Warp portal min Y")
                    continue
                if addr == 0x00CABE:
                    lines.append("        cmpi.w     #$140,d2              ; BKO: North Warp portal max Y")
                    continue
                if addr == 0x00CD1A:
                    skip_until = 0x00CD22  # BKO: skip unused South Bounce Dome ($4734)
                    continue
                if addr == 0x00D83E:
                    lines.append("        ; BKO: Open-goal / shooting-zone finish for any non-GK CPU carrier within 212px!")
                    lines.append("        move.w     #$4f8,d2              ; target South goal Y=1272")
                    lines.append("        move.w     d2,d1")
                    lines.append("        sub.w      $16(a5),d1            ; dy to South goal")
                    lines.append("        tst.b      $46(a5)")
                    lines.append("        bne.s      .bko_fg_ok")
                    lines.append("        moveq      #$20,d2               ; target North goal Y=32")
                    lines.append("        move.w     $16(a5),d1")
                    lines.append("        sub.w      d2,d1                 ; dy to North goal")
                    lines.append(".bko_fg_ok:")
                    lines.append("        cmpi.w     #212,d1")
                    lines.append("        bgt.s      .bko_fg_skip")
                    lines.append("        tst.w      d1")
                    lines.append("        bpl.s      .bko_fg_dy")
                    lines.append("        moveq      #0,d1")
                    lines.append(".bko_fg_dy:")
                    lines.append("        move.w     $14(a5),d0")
                    lines.append("        subi.w     #$140,d0")
                    lines.append("        bpl.s      .bko_fg_dx")
                    lines.append("        neg.w      d0")
                    lines.append(".bko_fg_dx:")
                    lines.append("        cmpi.w     #44,d0")
                    lines.append("        bgt.s      .bko_fg_cone")
                    lines.append("        cmpi.w     #64,d1")
                    lines.append("        bgt.s      .bko_fg_cone")
                    lines.append("        ; Point-blank tap-in straight into open net!")
                    lines.append("        move.w     $14(a5),$2a(a5)")
                    lines.append("        move.w     d2,$2c(a5)")
                    lines.append("        bsr.w      sb2_L00effc")
                    lines.append("        bra.w      sb2_L00d900")
                    lines.append(".bko_fg_cone:")
                    lines.append("        addi.w     #44,d1                ; 96px goal mouth half-width (~44px)")
                    lines.append("        cmp.w      d1,d0")
                    lines.append("        bgt.s      .bko_fg_cut")
                    lines.append("        ; Clean 8-way shooting angle into the goal mouth!")
                    lines.append("        move.w     #$140,d0")
                    lines.append("        cmp.w      $14(a5),d0")
                    lines.append("        bge.s      .bko_fg_sl")
                    lines.append("        addi.w     #16,d0                ; aim slightly right-of-center (SW shot)")
                    lines.append("        bra.s      .bko_fg_sh")
                    lines.append(".bko_fg_sl:")
                    lines.append("        subi.w     #16,d0                ; aim slightly left-of-center (SE shot)")
                    lines.append(".bko_fg_sh:")
                    lines.append("        move.w     d0,$2a(a5)")
                    lines.append("        move.w     d2,$2c(a5)")
                    lines.append("        bsr.w      sb2_L00effc")
                    lines.append("        bra.w      sb2_L00d900")
                    lines.append(".bko_fg_cut:")
                    lines.append("        ; Genuinely wide of goal mouth -> cut horizontally inward along box edge!")
                    lines.append("        move.w     #$140,$2a(a5)")
                    lines.append("        move.w     #1232,d2")
                    lines.append("        tst.b      $46(a5)")
                    lines.append("        bne.s      .bko_fg_cw")
                    lines.append("        move.w     #72,d2")
                    lines.append(".bko_fg_cw:")
                    lines.append("        move.w     d2,$2c(a5)")
                    lines.append("        bsr.w      sb2_L00eb7a")
                    lines.append("        bra.w      sb2_L00d900")
                    lines.append(".bko_fg_skip:")
                if addr == 0x00E3BE:
                    lines.append("        ; BKO: Clamp table coords to [$20..$13f] x [$20..$cf] so lsr #5 never underflows/overflows!")
                    lines.append("        cmpi.w     #$20,d1")
                    lines.append("        bge.s      .bko_e3_xlo")
                    lines.append("        move.w     #$20,d1")
                    lines.append(".bko_e3_xlo:")
                    lines.append("        cmpi.w     #$13f,d1")
                    lines.append("        ble.s      .bko_e3_xhi")
                    lines.append("        move.w     #$13f,d1")
                    lines.append(".bko_e3_xhi:")
                    lines.append("        cmpi.w     #$20,d2")
                    lines.append("        bge.s      .bko_e3_ylo")
                    lines.append("        move.w     #$20,d2")
                    lines.append(".bko_e3_ylo:")
                    lines.append("        cmpi.w     #$cf,d2")
                    lines.append("        ble.s      .bko_e3_yhi")
                    lines.append("        move.w     #$cf,d2")
                    lines.append(".bko_e3_yhi:")
                if addr == 0x00DCCC:
                    lines.append("        cmpi.w     #$240,$16(a5)         ; BKO: on South Grass half?")
                    lines.append("        blt.s      .dccc_steel")
                    lines.append("        moveq      #$0,d0                ; no steel wall gimmick throws on Grass!")
                    lines.append("        rts")
                    lines.append(".dccc_steel:")
                if addr == 0x00EF96:
                    lines.append("        cmpi.w     #$240,$16(a5)         ; BKO: no steel side-wall bank shot on Grass!")
                    lines.append("        bge.w      sb2_L00efd2")
                if addr == 0x00F3A2:
                    lines.append("        cmpi.w     #$240,d2              ; BKO: South Grass half (y_sb >= 576)?")
                    lines.append("        blt.s      .f3a2_north")
                    lines.append("        cmpi.w     #-120,d1")
                    lines.append("        bge.s      .f3a2_gr")
                    lines.append("        move.w     #-120,d1")
                    lines.append("        rts")
                    lines.append(".f3a2_gr:")
                    lines.append("        cmpi.w     #760,d1")
                    lines.append("        ble.s      .f3a2_gd")
                    lines.append("        move.w     #760,d1")
                    lines.append(".f3a2_gd:")
                    lines.append("        rts")
                    lines.append(".f3a2_north:")
                if addr == 0x00F3D6:
                    lines.append("        cmpi.w     #$4f8,d2              ; BKO: South bounce predict")
                    continue
                if addr == 0x00F3E0:
                    lines.append("        addi.w     #$9f0,d2              ; BKO: 2*1272 South bounce")
                    continue
                if addr == 0x00F758:
                    lines.append("        cmpi.w     #$4f0,$16(a5)         ; BKO: South Grass pickup Y")
                    continue
                if addr == 0x00F762:
                    lines.append("        move.w     #$4f0,$16(a5)         ; BKO: South Grass pickup Y")
                    continue
                if addr == 0x00F7F4:
                    lines.append("        bsr.w   sb2_hook_injury_ko")
                    continue
                if addr == 0x01349A:
                    lines.append("        move.w  sr,-(a7)")
                    lines.append("        ori.w   #$0700,sr")
                    continue
                if addr == 0x0134B2:
                    lines.append("        move.w  (a7)+,sr")
                    lines.append("        rts")
                    continue
                if addr == 0x013820:
                    lines.append("        ori.b   #$c0,(a0)")
                    continue

                bm = ins.mnemonic.split(".")[0]
                is_flow = (bm in BRANCH_MNEMONICS) or (bm in DBCC_MNEMONICS) or (bm in ("jsr", "jmp"))
                ops = rewrite_operand_addrs(ins.op_str, addr, is_flow)
                mnem, ops = fix_capstone_syntax(ins.mnemonic, ops)
                if ops:
                    lines.append(f"        {mnem:10s} {ops}")
                else:
                    lines.append(f"        {mnem}")
            lines.append("")
        elif kind == "ptrs":
            lines.append("        even")
            lines.append(f"; === PTRS ${s:06x}..${e:06x} ({(e-s)//4} entries) ===")
            for a in range(s, e, 4):
                if a in labels:
                    lines.append(f"sb2_L{a:06x}:")
                v = struct.unpack_from(">I", ram, a)[0]
                lines.append("        dc.l    0" if v == 0 else f"        dc.l    {code_lbl(v)}")
            lines.append("")
        else:  # data
            lines.append("        even")
            lines.append(f"; === DATA ${s:06x}..${e:06x} ({e-s}B) ===")
            if (s, e) == (0x013494, 0x01349A):
                lines.append("sb2_L013494:")
                v = struct.unpack_from(">I", ram, 0x013494)[0]
                lines.append(f"        dc.l    {code_lbl(v)}" if 0x013BE4 <= v < 0x0148E4 else f"        dc.l    ${v:08x}")
                lines.append(f"        dc.w    ${struct.unpack_from('>H', ram, 0x013498)[0]:04x}")
            else:
                pts = sorted([a for a in labels if s <= a < e])
                boundaries = [s] + [p for p in pts if p != s] + [e]
                for b0, b1 in zip(boundaries, boundaries[1:]):
                    if b0 in labels:
                        lines.append(f"sb2_L{b0:06x}:")
                    for off in range(b0, b1, 16):
                        chunk = ram[off : min(off + 16, b1)]
                        lines.append("        dc.b    " + ",".join(f"${x:02x}" for x in chunk))
            lines.append("")

    # Also export label addresses inside generated assembly (sanity check only)
    lines.append("sb2_end:")
    return "\n".join(lines) + "\n"


def parse_vasm_labels(lst_path: Path) -> dict[str, int]:
    """Read exact assembled addresses for sb2_Lxxxxxx from vasm listing."""
    sym: dict[str, int] = {}
    for line in lst_path.read_text(errors="replace").splitlines():
        m = re.match(r"^([0-9A-F]{8})\s+(sb2_L[0-9a-f]{6})\s*$", line)
        if m:
            sym[m.group(2)] = int(m.group(1), 16)
    return sym


def build_state_bin(ram: bytes, sym: dict[str, int]) -> bytes:
    """Copy live SB2_STATE ($000400..$0061ff) and rebase all verified pointer fields."""
    st = bytearray(ram[SB2_STATE_OLD0:SB2_STATE_OLD1])

    def rd32(old_addr: int) -> int:
        return struct.unpack_from(">I", st, old_addr - SB2_STATE_OLD0)[0]

    def wr32(old_addr: int, val: int) -> None:
        struct.pack_into(">I", st, old_addr - SB2_STATE_OLD0, val)

    def rebase_state_ptr(old_addr: int, allow_zero: bool = True) -> None:
        v = rd32(old_addr)
        if v == 0 and allow_zero:
            return
        assert SB2_STATE_OLD0 <= v < SB2_STATE_OLD1, f"Expected state ptr at ${old_addr:04x}, got ${v:08x}"
        wr32(old_addr, SB2_STATE_BASE + (v - SB2_STATE_OLD0))

    def rebase_code_ptr(old_addr: int, allow_zero: bool = True) -> None:
        v = rd32(old_addr)
        if v == 0 and allow_zero:
            return
        k = f"sb2_L{v:06x}"
        assert k in sym, f"Missing relocated symbol {k} for state slot ${old_addr:04x}"
        wr32(old_addr, sym[k])

    # 1. Global state pointers ($4d2..$4ee)
    for a in (0x4D2, 0x4D6, 0x4DA, 0x4DE, 0x4E2, 0x4E6, 0x4EA, 0x4EE):
        rebase_state_ptr(a)
    wr32(0x4F2, SB2_STATE_BASE + (0x4FB4 - SB2_STATE_OLD0))  # non-NULL SB2_RED0 fallback
    wr32(0x4F6, 0)
    wr32(0x4FA, 0)

    # 2. Code pointer dispatch table ($2fd0..$303f, 28 entries)
    for a in range(0x2FD0, 0x3040, 4):
        rebase_code_ptr(a)

    # 3. Blue & Red roster entry pointer tables ($42d0..$42ff, $43a8..$43d7) + 14B entries
    for a in range(0x42D0, 0x4300, 4):
        rebase_state_ptr(a)
    for a in range(0x43A8, 0x43D8, 4):
        rebase_state_ptr(a)
    for base in (0x421A, 0x4300):
        for i in range(12):
            e = base + i * 14
            rebase_state_ptr(e + 0)
            rebase_state_ptr(e + 4)

    # 4. Team & item pointer tables ($546e..$54c5 = 22 entries)
    for a in range(0x546E, 0x54C6, 4):
        rebase_state_ptr(a)

    # 5. Entity structs ($4812..$4b88, $53b6, $53de, $5406): +$08 code, +$0c anim
    for a in [
        0x4812, 0x483A, 0x4862, 0x488A, 0x48B2, 0x48DA, 0x4902,
        0x492A, 0x4952, 0x497A, 0x49A2, 0x49CA, 0x49F2, 0x4A1A,
        0x4A42, 0x4A6A, 0x4A92, 0x4ABA, 0x4AE2, 0x4B0A, 0x4B34,
        0x4B5E, 0x4B88, 0x53B6, 0x53DE, 0x5406,
    ]:
        rebase_code_ptr(a + 8, allow_zero=True)
        rebase_state_ptr(a + 12, allow_zero=True)

    # 6. Blue 9 & Red 9 player structs: +$08 code, +$0c anim, +$5c stat ptr
    for base in (0x4BB2, 0x4FB4):
        for i in range(9):
            p = base + i * 0x72
            rebase_code_ptr(p + 8, allow_zero=True)
            rebase_state_ptr(p + 12, allow_zero=True)
            rebase_state_ptr(p + 0x5C, allow_zero=True)

    # 7. Animation sub-pointer table ($5e26..$6085)
    for a in range(0x5E26, 0x6086, 4):
        rebase_state_ptr(a, allow_zero=True)

    assert len(st) == SB2_STATE_SIZE
    return bytes(st)


def main() -> None:
    WORK.mkdir(parents=True, exist_ok=True)
    OUT_FILES.mkdir(parents=True, exist_ok=True)
    ram = RAM_PATH.read_bytes()

    asm_text = generate_asm(ram)
    asm_path = WORK / "sb2_sim_reloc.s"
    bin_path = OUT_FILES / "SB2SIM.SB2"
    lst_path = WORK / "sb2_sim_reloc.lst"
    asm_path.write_text(asm_text)
    print(f"Generated {asm_path} ({len(asm_text.splitlines())} lines)")

    res = subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-m68000", "-quiet", "-L", str(lst_path), "-o", str(bin_path), str(asm_path)],
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        print(res.stdout)
        print(res.stderr)
        sys.exit(res.returncode)

    sim_bytes = bin_path.read_bytes()
    assert len(sim_bytes) <= SB2_SIM_MAX, f"SB2SIM.SB2 too large: {len(sim_bytes)} > {SB2_SIM_MAX}"

    sym = parse_vasm_labels(lst_path)
    print(f"Assembled SB2SIM.SB2: {len(sim_bytes)} bytes (max {SB2_SIM_MAX}), {len(sym)} labels resolved")
    assert "sb2_L00f344" in sym and "sb2_L00ed56" in sym, "Missing core SB2 state labels in listing!"

    st_bytes = build_state_bin(ram, sym)
    sta_path = OUT_FILES / "SB2STA.SB2"
    sta_path.write_bytes(st_bytes)
    print(f"Built SB2STA.SB2: {len(st_bytes)} bytes (rebased -> ${SB2_STATE_BASE:06x})")
    # Also write key symbol constants for bko_bridge.s reference
    sym_hdr = WORK / "sb2_syms.inc"
    key_syms = [
        "sb2_L00f344", "sb2_L00eb7a", "sb2_L00ec0c", "sb2_L00ed56",
        "sb2_L00f078", "sb2_L00f212", "sb2_L00f290", "sb2_L00f2e2",
        "sb2_L00f334", "sb2_L00f33c", "sb2_L0134b4", "sb2_L00ffc0",
    ]
    sym_hdr.write_text("".join(f"{k.upper():16s} equ ${sym[k]:06x}\n" for k in key_syms if k in sym))
    print(f"Wrote {sym_hdr}")


if __name__ == "__main__":
    main()
