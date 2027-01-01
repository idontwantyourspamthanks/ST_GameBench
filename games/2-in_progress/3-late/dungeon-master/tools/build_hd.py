#!/usr/bin/env python3
"""Build patched Dungeon Master Enhanced HD tree in build/hd/ (never touches originals/).

Pipeline:
  1. Copy originals/DMHAGA/ -> build/hd/
  2. Assemble patches/dmmap.s -> build/hd/FILES/DMMAP.BIN (24 KiB resident plus temporary installer)
  3. Apply shared tools/haga_68030.py fixes:
       - D15RF.FIC & D15RH.FIC 68030-clean exception vectors
       - HAGA 68030 PMMU bypass + force_81k (keeps 4MB+ 68000 & 68030 out of $0B2000+)
  4. Patch unpacked RUNME.TOS -> build/hd/RUNME.TOS:
       - Prepend reloc-free Falcon VIDEL ST-Low auto-switch + load_dmmap helper
       - Hook RUNME+$0298 (right after Dsetpath("FILES")) to zero $0B2000..$0C8FFF,
         Fread FILES/DMMAP.BIN -> $0BE000, and flush 68030 I+D caches
       - Update TOS tsize and shift first relocation offset by +len(stub)
  5. Patch build/hd/FILES/DMLA+$01E0: move.w #2,$4a6.w -> jsr $000BE000.l
"""
from __future__ import annotations

import shutil
import struct
import subprocess
import sys
import hashlib
import tempfile
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = GAME_DIR.parent.parent.parent.parent
ORIG_DIR = GAME_DIR / "originals" / "DMHAGA"
BUILD_HD = GAME_DIR / "build" / "hd"
PATCHES_DIR = GAME_DIR / "patches"
UNPACKED_RUNME = GAME_DIR / "work" / "unpacked" / "runme_unpacked.tos"

sys.path.insert(0, str(BENCH_DIR / "tools"))
import haga_68030  # noqa: E402

MAX_DMMAP_SIZE = 0xC6A00 - 0xBE000  # installer tail borrows the empty exploration and wall bitmaps


def parse_tos_relocs(raw: bytes) -> tuple[int, list[int]]:
    _, tsize, dsize, _, ssize = struct.unpack(">HIIII", raw[:18])
    roff = 28 + tsize + dsize + ssize
    first = struct.unpack(">I", raw[roff : roff + 4])[0]
    relocs: list[int] = []
    if first:
        pos = first
        relocs.append(pos)
        i = roff + 4
        while i < len(raw):
            b = raw[i]
            i += 1
            if b == 0:
                break
            if b == 1:
                pos += 254
            else:
                pos += b
                relocs.append(pos)
    return roff, relocs


def build_runme_stub(stub_source_template: str) -> tuple[bytes, int]:
    """Assemble reloc-free RUNME prefix stub and return (bytes, load_dmmap_offset)."""
    with tempfile.TemporaryDirectory() as td:
        td_p = Path(td)
        src = td_p / "stub.s"
        out = td_p / "stub.bin"
        lst = td_p / "stub.lst"
        src.write_text(stub_source_template)
        subprocess.run(
            [
                "vasmm68k_mot", "-Fbin", "-m68000", "-quiet",
                "-L", str(lst), "-o", str(out), str(src),
            ],
            check=True,
        )
        blob = out.read_bytes()
        assert len(blob) % 2 == 0, f"Stub length must be even, got {len(blob)}"
        # Parse load_dmmap offset strictly from vasm listing symbol table
        import re
        load_off = None
        for ln in lst.read_text().splitlines():
            m = re.match(r"^\s*load_dmmap\s+A:([0-9A-Fa-f]+)\s*$", ln)
            if m:
                load_off = int(m.group(1), 16)
                break
            m2 = re.match(r"^[0-9A-Fa-f]+:([0-9A-Fa-f]{8})\s+.*load_dmmap:", ln)
            if m2:
                load_off = int(m2.group(1), 16)
                break
        if load_off is None:
            idx = blob.find(bytes.fromhex("48e7fffe41f9000b2000"))
            assert idx != -1, f"Could not find load_dmmap in listing or blob:\n{lst.read_text()}"
            load_off = idx
        assert blob[load_off : load_off + 4] == bytes.fromhex("48e7fffe"), (
            f"load_dmmap@{load_off:#x} does not start with movem.l d0-d7/a0-a6,-(sp): "
            f"{blob[load_off:load_off+4].hex()}"
        )
        return blob, load_off


RUNME_STUB_SRC = r"""
; Reloc-free RUNME.TOS prefix stub:
;   1. First 1,280 B (kept via Mshrink(1536) in RUNME #1's own legal TPA):
;        - Falcon 030 VIDEL ST-Low auto-switch (preserving PAL/NTSC & VGA/RGB)
;        - Parent loop controller: Pexec("RUNME.TOS", "-GO") <-> Pexec("DMEDIT.PRG", "-C"/"-E")
;   2. Outside kept region:
;        - load_dmmap helper (called via bsr.w from orig+$0298 after Dsetpath("FILES"))
;        - Backs up bp1 (1536 B -> $0C9000), bp2 (256 B -> $0C9600), and copies
;          loop_ctrl_pterm -> $0C9710 (header at $0C9700).

LOOP_BP1_SAVE   equ     $000C9000       ; 1,536 B saved RUNME #1 basepage + kept loop ctrl
LOOP_BP2_SAVE   equ     $000C9600       ;   256 B saved RUNME #2 basepage
LOOP_HDR        equ     $000C9700       ; 16 B header
LOOP_MAGIC      equ     $000C9700       ; 'DMLO' while active
LOOP_EXIT_RC    equ     $000C9704       ; u16: 0=quit, 10=EDITOR(-E), 11=CAMPAIGN(-C)
LOOP_CPU_020    equ     $000C9706       ; u16: 0=68000, 1=68020+
LOOP_BP1_ADDR   equ     $000C9708       ; RUNME #1 basepage ptr
LOOP_BP2_ADDR   equ     $000C970C       ; RUNME #2 basepage ptr
LOOP_PTERM_DST  equ     $000C9710       ; loop_ctrl_pterm destination
LC_KEEP_BYTES   equ     1280            ; max size of stub_entry..lc_keep_end
LC_MSHRINK_SZ   equ     256+LC_KEEP_BYTES ; 1,536 B ($600)

stub_entry:
        bra.w   stub_start
        ifgt    (*-stub_entry)-4
        fail    "bra.w stub_start exceeded 4 bytes!"
        endc
        dcb.b   4-(*-stub_entry),0
        dc.b    "DMLO"                  ; bp1 + $104 signature checked by RUNME #2

stub_start:
        movea.l 4(sp),a5                ; basepage pointer (preserved across Supexec)
        movem.l d0-d2/a0-a2,-(sp)
        pea     .getvdo(pc)
        move.w  #38,-(sp)               ; Supexec
        trap    #14
        addq.l  #6,sp
        cmpi.l  #$00030000,d0           ; Falcon 030?
        bne.s   .v_done
        move.w  #-1,-(sp)
        move.w  #88,-(sp)               ; VsetMode(-1)
        trap    #14
        addq.l  #4,sp
        andi.w  #$0030,d0               ; preserve PAL ($20) and VGA ($10)
        ori.w   #$0082,d0               ; ST-Low compat (320x200 16-col)
        btst    #4,d0                   ; VGA monitor?
        beq.s   .setm
        ori.w   #$0100,d0               ; VERTFLAG for VGA 60Hz ST-Low
.setm:  move.w  d0,-(sp)
        move.w  #3,-(sp)                ; FALCON_REZ
        move.l  #-1,-(sp)
        move.l  #-1,-(sp)
        move.w  #5,-(sp)                ; VsetScreen
        trap    #14
        lea     14(sp),sp
.v_done:
        movem.l (sp)+,d0-d2/a0-a2

        ; Child launch ("-GO") from RUNME #1 loop controller?
        cmpi.b  #3,$80(a5)
        bne.s   .lc_parent
        cmpi.b  #'-',$81(a5)
        bne.s   .lc_parent
        cmpi.b  #'G',$82(a5)
        bne.s   .lc_parent
        cmpi.b  #'O',$83(a5)
        bne.s   .lc_parent

        ; RUNME #2: save our basepage ptr so load_dmmap can back up bp1 & bp2
        lea     runme2_bp_slot(pc),a0
        move.l  a5,(a0)
        bra.w   stub_end

.lc_parent:
        ; RUNME #1: shrink legally to 1,536 B inside our own TPA and run loop
        lea     lc_stack_top(pc),sp
        move.l  #LC_MSHRINK_SZ,-(sp)
        move.l  a5,-(sp)
        clr.w   -(sp)
        move.w  #$4A,-(sp)              ; Mshrink(0, bp1, 1536)
        trap    #1
        lea     12(sp),sp

        ; Save original drive and directory
        move.w  #$19,-(sp)              ; Dgetdrv
        trap    #1
        addq.l  #2,sp
        lea     lc_orig_drv(pc),a0
        move.w  d0,(a0)

        clr.w   -(sp)                   ; default drive
        pea     lc_cwd_buf(pc)
        move.w  #$47,-(sp)              ; Dgetpath
        trap    #1
        addq.l  #8,sp
        lea     lc_cwd_buf(pc),a0
        tst.b   (a0)
        bne.s   .lc_run_menu
        move.b  #'\',(a0)+
        clr.b   (a0)

.lc_run_menu:
        bsr.s   .lc_restore_cwd
        lea     lc_cmd_menu(pc),a0
        bra.s   .lc_run_ed

.lc_run_dm:
        bsr.s   .lc_restore_cwd
        pea     lc_env(pc)
        pea     lc_cmd_go(pc)
        pea     lc_prog_dm(pc)
        clr.w   -(sp)                   ; Pexec load & go
        move.w  #$4B,-(sp)
        trap    #1
        lea     16(sp),sp

        bsr.s   .lc_restore_cwd
        cmpi.l  #10,d0                  ; EDITOR (-E)
        bne.s   .lc_chk_camp
        lea     lc_cmd_ed(pc),a0
        bra.s   .lc_run_ed
.lc_chk_camp:
        cmpi.l  #11,d0                  ; CAMPAIGN (-C)
        bne.s   .lc_chk_menu
        lea     lc_cmd_camp(pc),a0
        bra.s   .lc_run_ed
.lc_chk_menu:
        cmpi.l  #12,d0                  ; TITLE SELECTOR (-M)
        bne.s   .lc_quit
        lea     lc_cmd_menu(pc),a0

.lc_run_ed:
        pea     lc_env(pc)
        pea     (a0)
        pea     lc_prog_ed(pc)
        clr.w   -(sp)                   ; Pexec load & go
        move.w  #$4B,-(sp)
        trap    #1
        lea     16(sp),sp

        bsr.s   .lc_restore_cwd
        tst.l   d0                      ; missing DMEDIT.PRG -> return to DM
        bmi.s   .lc_run_dm
        cmpi.l  #42,d0                  ; DMEDIT_RELAUNCH_DM / Back Door
        beq.s   .lc_run_dm

.lc_quit:
        clr.w   -(sp)                   ; Pterm0
        trap    #1

.lc_restore_cwd:
        move.l  d0,-(sp)
        move.w  lc_orig_drv(pc),-(sp)
        move.w  #$0E,-(sp)              ; Dsetdrv
        trap    #1
        addq.l  #4,sp
        pea     lc_cwd_buf(pc)
        move.w  #$3B,-(sp)              ; Dsetpath
        trap    #1
        addq.l  #6,sp
        move.l  (sp)+,d0
        rts

.getvdo:
        moveq   #0,d0
        move.l  $5A0.w,d1
        beq.s   .gv_r
        movea.l d1,a0
.gv_l:  move.l  (a0)+,d1
        beq.s   .gv_r
        move.l  (a0)+,d2
        cmpi.l  #'_VDO',d1
        bne.s   .gv_l
        move.l  d2,d0
.gv_r:  rts

lc_orig_drv:    dc.w    0
lc_prog_dm:     dc.b    "RUNME.TOS",0
lc_prog_ed:     dc.b    "DMEDIT.PRG",0
lc_cmd_go:      dc.b    3,"-GO",0
lc_cmd_ed:      dc.b    2,"-E",0
lc_cmd_camp:    dc.b    2,"-C",0
lc_cmd_menu:    dc.b    2,"-M",0
lc_env:         dc.b    0,0
        even
lc_cwd_buf:     ds.b    128
lc_stack:       ds.b    256
lc_stack_top:
lc_keep_end:
        ifgt    (lc_keep_end-stub_entry)-LC_KEEP_BYTES
        fail    "stub_entry..lc_keep_end exceeded 1280-byte Mshrink(1536) budget!"
        endc

; ============================================================================
; Outside Mshrink(1536) kept region (used by RUNME #2 only)
; ============================================================================
        even
runme2_bp_slot:
        dc.l    0

; Copied to $000C9710 by load_dmmap; entered from haga_exit_tramp in Supervisor mode
        even
loop_ctrl_pterm:
        lea     LOOP_HDR.l,a2
        ; Restore RUNME #1 (1,536 B from $000C9000 -> bp1)
        move.l  8(a2),d0
        beq.s   .pt_b2
        movea.l d0,a1
        lea     LOOP_BP1_SAVE.l,a0
        move.w  #(LC_MSHRINK_SZ/4)-1,d1
.pt_c1: move.l  (a0)+,(a1)+
        dbf     d1,.pt_c1
.pt_b2:
        ; Restore RUNME #2 (256 B from $000C9600 -> bp2)
        move.l  12(a2),d0
        beq.s   .pt_fl
        movea.l d0,a1
        lea     LOOP_BP2_SAVE.l,a0
        moveq   #63,d1
.pt_c2: move.l  (a0)+,(a1)+
        dbf     d1,.pt_c2
.pt_fl:
        tst.w   6(a2)                   ; LOOP_CPU_020
        beq.s   .pt_ex
        dc.w    $4E7A,$0002             ; movec cacr,d0
        ori.w   #$0808,d0               ; flush I+D caches after restoring RAM
        dc.w    $4E7B,$0002             ; movec d0,cacr
.pt_ex:
        move.w  4(a2),d0                ; LOOP_EXIT_RC
        clr.w   4(a2)
        clr.l   (a2)                    ; clear 'DMLO'
        move.w  d0,-(sp)
        move.w  #$4C,-(sp)              ; Pterm(d0)
        trap    #1
        even
loop_ctrl_pterm_end:
        ifgt    (loop_ctrl_pterm_end-loop_ctrl_pterm)-$E0
        fail    "loop_ctrl_pterm exceeded $E0 bytes!"
        endc

; Called via bsr.w from orig+$0298 (in Supervisor mode, CWD = FILES\)
; Replaces: moveq #4,d0; clr.b d2 (4 bytes)
load_dmmap:
        movem.l d0-d7/a0-a6,-(sp)

        ; Zero $0B2000..$0C8FFF (92 KB: MAP_FB, metadata, DMMAP.BIN, map arrays, pins)
        lea     $000B2000.l,a0
        move.w  #(($000C9000-$000B2000)/4)-1,d0
.clr_lp:
        clr.l   (a0)+
        dbf     d0,.clr_lp

        ; Fopen("DMMAP.BIN", 0)
        clr.w   -(sp)
        pea     ld_dmmap_name(pc)
        move.w  #$3D,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.w   .ld_done

        ; The installer returns to resident code before clearing the borrowed bitmaps.
        pea     $000BE000.l
        move.l  #($000C6A00-$000BE000),-(sp)
        move.w  d7,-(sp)
        move.w  #$3F,-(sp)
        trap    #1
        lea     12(sp),sp

        ; Fclose(d7)
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)
        trap    #1
        addq.l  #4,sp

        ; Optional custom dungeon config: Fopen("DMACTIVE.CFG", 0) -> $000BDED0 (176 B)
        clr.w   -(sp)
        pea     ld_cfg_name(pc)
        move.w  #$3D,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.s   .ld_no_cfg
        pea     $000BDED0.l
        move.l  #176,-(sp)
        move.w  d7,-(sp)
        move.w  #$3F,-(sp)
        trap    #1
        lea     12(sp),sp
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)
        trap    #1
        addq.l  #4,sp
.ld_no_cfg:
        ; Optional DMN1 campaign labels. The 88 bytes between the config
        ; and BLT_3D_SAVE are reserved for this read-only entrance cache.
        lea     ld_names_default(pc),a0
        cmpi.l  #'DMCC',$000BDED0.l
        bne.s   .names_open
        lea     $000BDF04.l,a0
        lea     $000B2000.l,a1          ; idle automap screen as path scratch
        moveq   #47,d0
.names_stem:
        move.b  (a0)+,d1
        beq.s   .names_done
        move.b  d1,(a1)+
        cmpi.b  #'.',d1
        beq.s   .names_ext
        dbf     d0,.names_stem
        bra.s   .names_done
.names_ext:
        move.b  #'N',(a1)+
        move.b  #'A',(a1)+
        move.b  #'M',(a1)+
        clr.b   (a1)
        lea     $000B2000.l,a0
.names_open:
        clr.w   -(sp)
        pea     (a0)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.s   .names_done
        pea     $000BDF80.l
        move.l  #88,-(sp)
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        cmpi.l  #88,d0
        beq.s   .names_close
        clr.l   $000BDF80.l
.names_close:
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
.names_done:

        ; Detect _SND (bit 1 = DMA sound) & _VDO ($00030000 = Falcon 030) via cookie jar
        clr.w   $000BDFE2.l             ; AUDIO_MODE_SAVE = 0 (YM2149)
        clr.w   $000BDFEE.l             ; IS_FALCON_SAVE = 0
        moveq   #0,d5                   ; _SND flags
        moveq   #0,d6                   ; _VDO value
        move.l  $05A0.w,d0
        beq.w   .ld_snd_done
        movea.l d0,a0
.ld_ck:
        move.l  (a0)+,d1
        beq.s   .ld_ck_end
        move.l  (a0)+,d2
        cmpi.l  #'_SND',d1
        bne.s   .ld_ck_v
        move.l  d2,d5
        bra.s   .ld_ck
.ld_ck_v:
        cmpi.l  #'_VDO',d1
        bne.s   .ld_ck
        move.l  d2,d6
        bra.s   .ld_ck
.ld_ck_end:
        cmpi.l  #$00030000,d6
        bne.s   .ld_no_falc
        move.w  #1,$000BDFEE.l          ; IS_FALCON_SAVE = 1
.ld_no_falc:
        btst    #1,d5                   ; STE/TT/Falcon DMA sound bit?
        beq.w   .ld_snd_done
        clr.w   -(sp)
        pea     ld_sfx_name(pc)
        move.w  #$3D,-(sp)              ; Fopen("DMSFX.BIN", 0)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.s   .ld_snd_done
        cmpi.l  #$00200000,$042E.w      ; phystop >= 2 MB?
        blo.s   .ld_sfx_1m
        pea     $00100000.l             ; 2 MB+: preload full DMSFX.BIN (<= 60 KB)
        move.l  #61440,-(sp)
        move.w  d7,-(sp)
        move.w  #$3F,-(sp)
        trap    #1
        lea     12(sp),sp
        cmpi.l  #180,d0
        blt.s   .ld_sfx_cl
        cmpi.l  #'DMS1',$00100000.l
        bne.s   .ld_sfx_cl
        move.w  #2,$000BDFE2.l          ; AUDIO_MODE_SAVE = 2 (resident DMA)
        bra.s   .ld_sfx_cl
.ld_sfx_1m:
        pea     $000C8600.l             ; 1 MB STE: preload 180 B header into clean gap
        move.l  #180,-(sp)
        move.w  d7,-(sp)
        move.w  #$3F,-(sp)
        trap    #1
        lea     12(sp),sp
        cmpi.l  #180,d0
        bne.s   .ld_sfx_cl
        cmpi.l  #'DMS1',$000C8600.l
        bne.s   .ld_sfx_cl
        move.w  #1,$000BDFE2.l          ; AUDIO_MODE_SAVE = 1 (on-demand DMA)
.ld_sfx_cl:
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)
        trap    #1
        addq.l  #4,sp
.ld_snd_done:

        ; Back up RUNME #1 (1,536 B -> $000C9000), RUNME #2 (256 B -> $000C9600),
        ; and copy loop_ctrl_pterm -> $000C9710 (header at $000C9700)
        move.l  runme2_bp_slot(pc),d0
        beq.s   .ld_no_loop
        movea.l d0,a5                   ; bp2
        movea.l $24(a5),a4              ; bp2->p_parent = bp1
        cmpi.l  #'DMLO',$104(a4)
        bne.s   .ld_no_loop

        movea.l a4,a0
        lea     LOOP_BP1_SAVE.l,a1
        move.w  #(LC_MSHRINK_SZ/4)-1,d0
.ld_b1: move.l  (a0)+,(a1)+
        dbf     d0,.ld_b1

        movea.l a5,a0
        lea     LOOP_BP2_SAVE.l,a1
        moveq   #63,d0
.ld_b2: move.l  (a0)+,(a1)+
        dbf     d0,.ld_b2

        lea     loop_ctrl_pterm(pc),a0
        lea     LOOP_PTERM_DST.l,a1
        move.w  #((loop_ctrl_pterm_end-loop_ctrl_pterm)/2)-1,d0
.ld_pt: move.w  (a0)+,(a1)+
        dbf     d0,.ld_pt

        moveq   #2,d0
        lea     ld_cputbl(pc),a0
        dc.w    $3030,$0200             ; move.w (a0,d0.w*2),d0
        lea     LOOP_HDR.l,a0
        move.l  #'DMLO',(a0)+           ; +$00 LOOP_MAGIC
        clr.w   (a0)+                   ; +$04 LOOP_EXIT_RC
        move.w  d0,(a0)+                ; +$06 LOOP_CPU_020
        move.l  a4,(a0)+                ; +$08 LOOP_BP1_ADDR
        move.l  a5,(a0)+                ; +$0C LOOP_BP2_ADDR
.ld_no_loop:

        ; Flush I+D caches and disable during DMLA/D15RF self-mod depack (safe on 68030)
        moveq   #2,d0
        lea     ld_cputbl(pc),a0
        dc.w    $3030,$0200             ; move.w (a0,d0.w*2),d0
        tst.w   d0
        beq.s   .ld_done
        move.l  #$00000808,d0           ; flush I+D caches and disable during depack
        dc.w    $4E7B,$0002             ; movec d0,cacr

.ld_done:
        movem.l (sp)+,d0-d7/a0-a6
        moveq   #4,d0                   ; displaced RUNME+$0298
        clr.b   d2                      ; displaced RUNME+$029A
        rts

        even
ld_cputbl:
        dc.w    0,0,1,1
ld_dmmap_name:
        dc.b    "DMMAP.BIN",0
ld_names_default:
        dc.b    "DMGAME.NAM",0
ld_cfg_name:
        dc.b    "DMACTIVE.CFG",0
ld_sfx_name:
        dc.b    "DMSFX.BIN",0
        even
stub_end:
"""


def patch_runme(out_path: Path) -> int:
    if not UNPACKED_RUNME.is_file():
        subprocess.run(
            [
                sys.executable,
                str(BENCH_DIR / "tools" / "pp_depack.py"),
                str(ORIG_DIR / "RUNME.TOS"),
                str(UNPACKED_RUNME),
            ],
            check=True,
        )
    raw = bytearray(UNPACKED_RUNME.read_bytes())
    magic, tsize, dsize, bsize, ssize = struct.unpack(">HIIII", raw[:18])
    assert magic == 0x601A and ssize == 0, f"Unexpected RUNME header: {raw[:28].hex()}"
    roff, relocs = parse_tos_relocs(bytes(raw))
    assert relocs, "Expected non-empty reloc table in unpacked RUNME.TOS"
    assert not any(0x290 <= r <= 0x2A0 for r in relocs), "Reloc overlaps RUNME+$0298 hook!"

    hook_off = 28 + 0x0298
    assert raw[hook_off : hook_off + 4] == bytes.fromhex("70044202"), (
        f"RUNME+$0298 mismatch: {raw[hook_off:hook_off+4].hex()}"
    )

    stub, load_off = build_runme_stub(RUNME_STUB_SRC)
    # Shift all 32-bit text-relative target values inside the 63 relocation slots by +len(stub)
    for r in relocs:
        val = struct.unpack(">I", raw[28 + r : 28 + r + 4])[0]
        struct.pack_into(">I", raw, 28 + r, val + len(stub))

    # Assemble relative branch from orig+$0298 (new_off = len(stub)+0x0298) to load_off
    new_hook_text_off = len(stub) + 0x0298
    disp = load_off - (new_hook_text_off + 2)
    assert -32768 <= disp <= 32767, f"bsr.w displacement out of range: {disp}"
    raw[hook_off : hook_off + 4] = struct.pack(">Hh", 0x6100, disp)

    # Shift first 32-bit reloc offset by +len(stub) (all following bytes are deltas!)
    first_reloc = struct.unpack(">I", raw[roff : roff + 4])[0]
    struct.pack_into(">I", raw, roff, first_reloc + len(stub))

    hdr = bytearray(raw[:28])
    struct.pack_into(">I", hdr, 2, tsize + len(stub))
    out_bytes = bytes(hdr) + stub + bytes(raw[28:])
    out_path.write_bytes(out_bytes)
    print(f"Patched {out_path}: +{len(stub)} B stub (load_dmmap@{load_off:#x}, bsr disp={disp})")
    return len(stub)


def patch_dmla(dmla_path: Path) -> None:
    raw = bytearray(dmla_path.read_bytes())
    magic = struct.unpack(">H", raw[:2])[0]
    assert magic == 0x601A, f"Unexpected DMLA header: {raw[:28].hex()}"
    _, relocs = parse_tos_relocs(bytes(raw))
    assert not any(0x1DC <= r <= 0x1E8 for r in relocs), "Reloc overlaps DMLA+$01E0 hook!"
    off = 28 + 0x01E0
    orig = bytes.fromhex("31fc000204a6")  # move.w #2,$4a6.w
    assert raw[off : off + 6] == orig, f"DMLA+$01E0 mismatch: {raw[off:off+6].hex()}"
    raw[off : off + 6] = bytes.fromhex("4eb9000be000")  # jsr $000BE000.l
    dmla_path.write_bytes(bytes(raw))
    print(f"Patched {dmla_path}: +$01E0 -> jsr $000BE000.l")


def build(build_hd: Path, previews: Path) -> None:
    # Refresh program files only. The launcher also uses this as its writable
    # drive, so deleting the tree here would destroy saves and editor projects.
    def install_template(name: str, data: bytes) -> None:
        path = custom_dir / name
        if not path.exists():
            path.write_bytes(data)
        elif (name == "CSB.DUN" and hashlib.sha256(path.read_bytes()).hexdigest()
              == "8190c18b6c9280242d1a825b29d13fb0c60d8d5cac39510fb5a880d543b942e3"):
            # Only migrate the exact old bundled image with stale scroll IDs.
            path.write_bytes(data)
        elif path.read_bytes() != data:
            print(f"Keeping existing {path} (differs from bundled template)")

    build_hd.mkdir(parents=True, exist_ok=True)
    shutil.copytree(ORIG_DIR, build_hd, dirs_exist_ok=True)

    # 2. Assemble DMMAP.BIN
    dmmap_out = build_hd / "FILES" / "DMMAP.BIN"
    subprocess.run(
        [
            "vasmm68k_mot", "-Fbin", "-m68000", "-quiet",
            f"-I{PATCHES_DIR}",
            "-o", str(dmmap_out),
            str(PATCHES_DIR / "dmmap.s"),
        ],
        check=True,
    )
    dmmap_sz = dmmap_out.stat().st_size
    assert dmmap_sz <= MAX_DMMAP_SIZE, f"DMMAP.BIN too large: {dmmap_sz} > {MAX_DMMAP_SIZE}"
    print(f"Assembled {dmmap_out}: {dmmap_sz:,} B (max {MAX_DMMAP_SIZE:,} B)")

    # 3. Apply shared 68030 + 4MB HAGA fixes
    haga_68030.patch_d15_fic(build_hd / "FILES")
    haga_path = build_hd / "HAGA"
    hb = bytearray(haga_path.read_bytes())
    edits = haga_68030.patch_haga_pmmu_bypass(hb, force_81k=True)
    edits.extend(haga_68030.patch_haga_nofade())
    for off, orig_hex, new_hex in edits:
        ob = bytes.fromhex(orig_hex)
        nb = bytes.fromhex(new_hex)
        assert hb[off : off + len(ob)] == ob, (
            f"HAGA+{off:#x} mismatch: expected {orig_hex}, got {hb[off:off+len(ob)].hex()}"
        )
        hb[off : off + len(nb)] = nb
    haga_path.write_bytes(bytes(hb))
    print(f"Patched {haga_path} ({len(edits)} edits: PMMU bypass + force_81k + nofade)")

    # 4. Patch RUNME.TOS (unpacked + Falcon ST-Low + DMMAP.BIN loader)
    patch_runme(build_hd / "RUNME.TOS")

    # 5. Patch DMLA+$01E0 -> jsr $000BE000.l
    patch_dmla(build_hd / "FILES" / "DMLA")

    # 6. Assemble standalone DMEDIT.PRG ("Dungeon Architect" launcher + editor)
    editor_dir = GAME_DIR / "editor"
    dmedit_src = editor_dir / "dmedit.s"
    if dmedit_src.is_file():
        sys.path.insert(0, str(editor_dir))
        from illustrations import build_cards
        previews.mkdir(exist_ok=True, parents=True)
        build_cards(build_hd / "FILES" / "DRD", previews)
        dmedit_out = build_hd / "DMEDIT.PRG"
        subprocess.run(
            [
                "vasmm68k_mot", "-Ftos", "-m68000", "-quiet",
                f"-I{editor_dir}",
                f"-I{previews}",
                "-o", str(dmedit_out),
                str(dmedit_src),
            ],
            check=True,
        )
        print(f"Assembled {dmedit_out}: {dmedit_out.stat().st_size:,} B")
    custom_dir = build_hd / "FILES" / "CUSTOM"
    custom_dir.mkdir(parents=True, exist_ok=True)
    # 7. Auto-populate starter campaigns (CRYPT.DUN, CSBPRIS.DUN, CSB.DUN, CSBPARTY.IMP) & DMSFX.BIN
    sys.path.insert(0, str(GAME_DIR / "tools"))
    import build_campaign_disk  # noqa: E402
    import build_sfx  # noqa: E402
    import csb_convert  # noqa: E402
    import csb_graphics  # noqa: E402

    crypt_bytes = build_campaign_disk.build_crypt_of_ashes()
    crypt_out = custom_dir / "CRYPT.DUN"
    install_template(crypt_out.name, crypt_bytes)
    print(f"Populated {crypt_out}: {len(crypt_bytes):,} B")

    if csb_convert.CSB_ST_D1.is_file() and csb_convert.CSB_ST_D2.is_file():
        pris_b = csb_convert.build_csb_prison_bytes()
        install_template("CSBPRIS.DUN", pris_b)
        csb_b = csb_convert.build_csb_main_bytes()
        install_template("CSB.DUN", csb_b)
        bank = csb_graphics.records(csb_convert.extract_st_file_s0(
            csb_convert.CSB_ST_D1, "GRAPHICS.DAT"))
        files = build_hd / "FILES"
        (files / "CSD").write_bytes(csb_graphics.campaign_archive(
            (files / "DRD").read_bytes(), bank))
        party_b = csb_convert.build_csb_starter_party_bytes()
        (build_hd / "FILES" / "CSBPARTY.IMP").write_bytes(party_b)
        print(f"Populated CSB pack: CSBPRIS.DUN ({len(pris_b):,} B), CSB.DUN ({len(csb_b):,} B), CSBPARTY.IMP ({len(party_b):,} B)")

    if build_sfx.AMIGA_ADF.is_file():
        sfx_b = build_sfx.build_dmsfx_bytes()
        sfx_out = build_hd / "FILES" / "DMSFX.BIN"
        sfx_out.write_bytes(sfx_b)
        print(f"Populated {sfx_out}: {len(sfx_b):,} B (21 Amiga DM v3.6 stereo-ready PCM samples)")

    # 8. Build pre-door TITLE.PI1 & authentic CSBDOOR.PI1
    import build_title_art  # noqa: E402
    previews.mkdir(exist_ok=True, parents=True)
    build_title_art.BUILD_FILES = build_hd / "FILES"
    build_title_art.DUMP_DIR = previews
    build_title_art.build_all()
    print(f"[OK] Built {build_hd}")


if __name__ == "__main__":
    build(BUILD_HD, GAME_DIR / "work" / "dumps")
