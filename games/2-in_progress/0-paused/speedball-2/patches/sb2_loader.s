; =============================================================================
; Speedball 2: Brutal Deluxe — STe Enhancement Loader (RUNME.TOS wrapper)
; Loads FILES\SB2ICE.BIN -> $0b5000, FILES\SB2PAT.BIN -> $0b8000, and
; FILES\SB2SFX.BIN -> $0ba000 (leaving $0b9000..$0b9fff for the 4 KB 12,517 Hz
; DMA ring buffer), then chains to SB2ORIG.TOS (PP's original RUNME.TOS + HAGA).
; Safely does nothing on <1 MB RAM machines.
; =============================================================================

ICE_ADDR    equ     $0b5000
ICE_MAX     equ     $003000         ; 12 KB ($0b5000..$0b7fff)
PAT_ADDR    equ     $0b8000
PAT_MAX     equ     $001000         ; 4 KB ($0b8000..$0b8fff)
SFX_ADDR    equ     $0ba000
SFX_MAX     equ     $01bc00         ; 113,664 B ($0ba000..$0d5bff)

start:
    ; Standard Mshrink using basepage at 4(sp)
    movea.l 4(sp),a5
    move.l  $0c(a5),d0             ; text
    add.l   $14(a5),d0             ; data
    add.l   $1c(a5),d0             ; bss
    add.l   #$0500,d0              ; basepage + stack
    lea     stack_top(pc),sp
    move.l  d0,-(sp)
    move.l  a5,-(sp)
    clr.w   -(sp)
    move.w  #$4a,-(sp)             ; Mshrink
    trap    #1
    lea     12(sp),sp

    ; Step 1: Pexec mode 3 (load SB2ORIG.TOS without running).
    ; TOS zeroes the newly allocated TPA *here*, before we load our sidecars!
    pea     null_env(pc)
    pea     null_cmd(pc)
    pea     fn_orig(pc)
    move.w  #3,-(sp)                ; Pexec mode 3 = load, don't go
    move.w  #$4b,-(sp)
    trap    #1
    lea     16(sp),sp
    tst.l   d0
    bmi.w   .exit
    move.l  d0,a6                   ; save child basepage pointer

    ; Step 2: Enter supervisor mode, check >= 1 MB RAM ($42e.w), load sidecars
    clr.l   -(sp)
    move.w  #$20,-(sp)              ; Super(0)
    trap    #1
    addq.l  #6,sp
    move.l  d0,old_ssp

    move.l  $42e.w,dbg_phys
    cmp.l   #$0fe000,$42e.w
    blo.s   .back_user

    ; Load FILES\SB2ICE.BIN -> $0b5000 (real Amiga v1.00 "Ice Cream!" sample)
    lea     fn_ice(pc),a0
    lea     ICE_ADDR,a1
    move.l  #ICE_MAX,d7
    bsr.s   load_file
    move.l  d0,dbg_ice_rc

    ; Load FILES\SB2PAT.BIN -> $0b8000
    lea     fn_pat(pc),a0
    lea     PAT_ADDR,a1
    move.l  #PAT_MAX,d7
    bsr.s   load_file
    move.l  d0,dbg_pat_rc

    ; Load FILES\SB2SFX.BIN -> $0ba000
    lea     fn_sfx(pc),a0
    lea     SFX_ADDR,a1
    move.l  #SFX_MAX,d7
    bsr.s   load_file
    move.l  d0,dbg_sfx_rc

.back_user:
    move.l  old_ssp(pc),-(sp)
    move.w  #$20,-(sp)              ; Super(old_ssp)
    trap    #1
    addq.l  #6,sp

    ; Step 3: Pexec mode 4 (execute the already-loaded SB2ORIG.TOS)
    pea     null_env(pc)
    move.l  a6,-(sp)                ; basepage from mode 3
    pea     null_cmd(pc)
    move.w  #4,-(sp)                ; Pexec mode 4 = just go
    move.w  #$4b,-(sp)
    trap    #1
    lea     16(sp),sp

.exit:
    ; Pterm(d0)
    move.w  d0,-(sp)
    move.w  #$4c,-(sp)
    trap    #1

; load_file(a0=filename, a1=dest, d7=max_len)
load_file:
    movem.l d3-d7/a2-a3,-(sp)
    movea.l a1,a2
    clr.w   -(sp)                   ; read-only
    move.l  a0,-(sp)
    move.w  #$3d,-(sp)             ; Fopen
    trap    #1
    addq.l  #8,sp
    tst.w   d0
    bmi.s   .done
    move.w  d0,d6                  ; handle

    move.l  a2,-(sp)               ; buffer
    move.l  d7,-(sp)               ; max count
    move.w  d6,-(sp)
    move.w  #$3f,-(sp)             ; Fread
    trap    #1
    lea     12(sp),sp
    move.l  d0,d5                  ; save bytes read

    move.w  d6,-(sp)
    move.w  #$3e,-(sp)             ; Fclose
    trap    #1
    addq.l  #4,sp
    move.l  d5,d0
.done:
    movem.l (sp)+,d3-d7/a2-a3
    rts

    data
fn_ice:     dc.b    "FILES\SB2ICE.BIN",0
fn_pat:     dc.b    "FILES\SB2PAT.BIN",0
fn_sfx:     dc.b    "FILES\SB2SFX.BIN",0
fn_orig:    dc.b    "SB2ORIG.TOS",0
null_cmd:   dc.b    0,0
null_env:   dc.b    0,0
    even

    bss
old_ssp:    ds.l    1
dbg_phys:   ds.l    1
dbg_ice_rc: ds.l    1
dbg_pat_rc: ds.l    1
dbg_sfx_rc: ds.l    1
            ds.b    1024
stack_top:
    end
