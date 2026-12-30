; mlm_boot.s - TOS .PRG launcher for Mega Lo Mania HD
; Assembled with: vasmm68k_mot -Ftos -m68000 -Ibuild -o build/hd/MLM.PRG src/mlm_boot.s

SBASE    equ $0d8000
SMAX     equ $020000            ; 128 KB ($0d8000..$0f8000)
SBASE_HI equ $180000
SMAX_HI  equ $03fc00            ; 255 KB

RES_ADDR equ $0d0000
EXT_ADDR equ $0a2000
SND_ADDR equ $0ce800
CHAT_ADDR equ $0cf700
SFX_ADDR equ $0a6000
MOD_PTR  equ $0ce818
V        equ $0d5000
READY    equ V+0
RHI      equ V+4
RLEN     equ V+8
SBASEP   equ V+30
STRM_H   equ V+34
SAV_DMA  equ V+38
SPL_BASE equ V+40
HAS_BLIT equ V+44
HAS_STE_PAL equ V+45
AI_MODE  equ V+46               ; byte: 0=NORMAL, 1=SMART, 2=BRUTAL
ISLAND_SEL equ V+48             ; byte: 0=Aloha, 1..27=Skirmish, 28..33=Custom Pack
PATCHED_SLOT equ V+49           ; byte: $ff if none, else patched slot 0..27
IS_030       equ V+$31a         ; byte: $ff if 68010+ (_longframe != 0)
NET_ACTIVE   equ V+$120         ; byte: $ff = 2P MIDI active, 0 = 1P
NET_PEER_PLACED equ V+$1c2      ; byte: 1 when PKT_PLACE received
NET_NEXT_PEND equ V+$1e4        ; byte: $ff when PKT_NEXT pending
NET_PLAY_PEND equ V+$1ee        ; byte: $ff when PKT_PLAY pending
NET_SKIP_PEND equ V+$1f0        ; byte: $ff when PKT_SKIP pending
NET_AI_SEEDED equ V+$1f1        ; byte: $ff once State 2 AI PRNG is re-seeded
NET_PL_Q      equ V+$1f4        ; 16 B: 4 x 4 B placement queue
MODE_PICKED  equ V+$1e0         ; byte: 0=show 1P/2P mode select, 1=1P, 2=2P linked
CHAT_TYPING  equ V+$12c         ; byte: $ff while typing chat
CHAT_TIMER   equ V+$12e         ; word: chat display timer
NET_XPORT    equ V+$3d0         ; byte: 0=MIDI Ring, 1=RS-232 19200
SND_RATE_25K equ V+$3d1         ; byte: $ff=25kHz stereo (MSTE 16MHz / Falcon)
NET_RS_ON    equ V+$3d2         ; byte: $ff once MFP USART active
NO_DISK_SPL  equ V+$3d3         ; byte: $ff on floppy when SPL_BASE==0 (skip FDC seeks)
CACHE_CAP    equ V+$3d4         ; long: $00022000 (136 KB) or $00010000 (64 KB on 1 MB HD)
HDBASE   equ V+$40

SPL_ADDR_2M equ $0e0000
SPL_ADDR_4M equ $1c0000
SPL_MAX  equ 600000

MLM_SIZE equ 142444
MLM_DEST equ $004000

        bra.w   start

; ---- entry (user mode) ----
start:
        movea.l 4(sp),a5                ; basepage
        move.l  a5,my_bp
        move.l  $c(a5),d0
        add.l   $14(a5),d0
        add.l   $1c(a5),d0
        add.l   #$1000,d0               ; +4 KB stack/headroom
        lea     stkend(pc),sp
        move.l  d0,-(sp)
        move.l  a5,-(sp)
        clr.w   -(sp)
        move.w  #$4a,-(sp)              ; Mshrink
        trap    #1
        lea     12(sp),sp

        ; Build HDBASE = "<drive>:\<cwd>\DATA\" (stripping trailing AUTO\)
        lea     local_hdbase(pc),a3
        move.w  #$19,-(sp)              ; Dgetdrv
        trap    #1
        addq.l  #2,sp
        add.b   #'A',d0
        move.b  d0,(a3)+
        move.b  #':',(a3)+
        clr.w   -(sp)
        pea     local_path(pc)
        move.w  #$47,-(sp)              ; Dgetpath
        trap    #1
        addq.l  #8,sp

        lea     local_path(pc),a0
        cmpi.b  #$5c,(a0)
        beq.s   .cp
        move.b  #$5c,(a3)+
.cp:    move.b  (a0)+,d0
        beq.s   .tail
        move.b  d0,(a3)+
        bra.s   .cp
.tail:  cmpi.b  #$5c,-1(a3)
        beq.s   .auto
        move.b  #$5c,(a3)+
.auto:  clr.b   (a3)
        lea     local_hdbase(pc),a0
        move.l  a3,d0
        sub.l   a0,d0
        cmpi.l  #8,d0
        blo.s   .add_data
        cmpi.b  #$5c,-6(a3)
        bne.s   .add_data
        cmpi.b  #$5c,-1(a3)
        bne.s   .add_data
        move.b  -5(a3),d0
        andi.b  #$df,d0
        cmpi.b  #'A',d0
        bne.s   .add_data
        move.b  -4(a3),d0
        andi.b  #$df,d0
        cmpi.b  #'U',d0
        bne.s   .add_data
        move.b  -3(a3),d0
        andi.b  #$df,d0
        cmpi.b  #'T',d0
        bne.s   .add_data
        move.b  -2(a3),d0
        andi.b  #$df,d0
        cmpi.b  #'O',d0
        bne.s   .add_data
        subq.l  #5,a3
.add_data:
        lea     data_sfx(pc),a0
.ds:    move.b  (a0)+,(a3)+
        bne.s   .ds

        ; Build "<HDBASE>MLM" in local_path
        lea     local_hdbase(pc),a0
        lea     local_path(pc),a1
.p1:    move.b  (a0)+,(a1)+
        bne.s   .p1
        subq.l  #1,a1
        lea     mlm_name(pc),a0
.p2:    move.b  (a0)+,(a1)+
        bne.s   .p2

        ; Malloc(MLM_SIZE)
        move.l  #MLM_SIZE,-(sp)
        move.w  #$48,-(sp)
        trap    #1
        addq.l  #6,sp
        tst.l   d0
        ble.w   fail_mem
        move.l  d0,mlm_buf

        ; Fopen("<HDBASE>MLM", 0)
        clr.w   -(sp)
        pea     local_path(pc)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi.w   fail_open
        move.w  d0,d6

        ; Fread(d6, MLM_SIZE, mlm_buf)
        move.l  mlm_buf(pc),-(sp)
        move.l  #MLM_SIZE,-(sp)
        move.w  d6,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d5

        move.w  d6,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp

        cmpi.l  #MLM_SIZE,d5
        bne.w   fail_read

        ; Load DATA\AMIGASFX.BIN (up to 160 KB)
        move.l  #163840,-(sp)
        move.w  #$48,-(sp)
        trap    #1
        addq.l  #6,sp
        tst.l   d0
        ble.w   fail_mem
        move.l  d0,sfx_buf
        lea     sfx_name(pc),a0
        movea.l d0,a1
        move.l  #163840,d0
        bsr.w   load_data_file
        move.l  d0,sfx_len
        ble.w   fail_open

        ; Load DATA\MODMUSIC.BIN (up to 32 KB)
        move.l  #32768,-(sp)
        move.w  #$48,-(sp)
        trap    #1
        addq.l  #6,sp
        tst.l   d0
        ble.w   fail_mem
        move.l  d0,mod_buf
        lea     mod_name(pc),a0
        movea.l d0,a1
        move.l  #32768,d0
        bsr.w   load_data_file
        move.l  d0,mod_len
        ble.w   fail_open

        ; Enter supervisor mode
        clr.l   -(sp)
        move.w  #$20,-(sp)
        trap    #1
        addq.l  #6,sp

        ; Find BP from _sysbase->p_run (or my_bp fallback)
        movea.l $4f2.w,a0
        movea.l $28(a0),a0
        movea.l (a0),a0
        move.l  a0,d0
        cmpi.l  #$8000,d0
        blo.w   fail_swap
        cmp.l   $42e.w,d0
        bhs.w   fail_swap
        addi.l  #$100,d0
        andi.l  #-4,d0
        move.l  d0,d4                   ; RHI
        subq.l  #8,d0                   ; RLEN = RHI - 8

        lea     SBASE.l,a1
        move.l  #SMAX,d1
        cmpi.l  #$200000,$42e.w
        blo.s   .chk_fit
        lea     SBASE_HI.l,a1
        move.l  #SMAX_HI,d1
.chk_fit:
        cmp.l   d1,d0
        bhi.w   fail_swap

        ; Copy resident binary to $0d0000
        lea     res_bin(pc),a0
        lea     RES_ADDR.l,a2
        move.l  #(res_bin_end-res_bin+3)/4-1,d2
.cres:  move.l  (a0)+,(a2)+
        dbra    d2,.cres

        ; Copy v1.1 expansion bank to $0a2000
        lea     ext_bin(pc),a0
        lea     EXT_ADDR.l,a2
        move.l  #(ext_bin_end-ext_bin+3)/4-1,d2
.cext:  move.l  (a0)+,(a2)+
        dbra    d2,.cext

        ; Copy STE DMA sound driver to $0ce800
        lea     snd_bin(pc),a0
        lea     SND_ADDR.l,a2
        move.l  #(snd_bin_end-snd_bin+3)/4-1,d2
.csnd:  move.l  (a0)+,(a2)+
        dbra    d2,.csnd

        ; Copy Multiplayer Chat UI to $0cf700
        lea     chat_bin(pc),a0
        lea     CHAT_ADDR.l,a2
        move.l  #(chat_bin_end-chat_bin+3)/4-1,d2
.cchat: move.l  (a0)+,(a2)+
        dbra    d2,.cchat

        ; Copy AMIGASFX.BIN to $0a6000 and MODMUSIC.BIN right after it
        movea.l sfx_buf(pc),a0
        lea     SFX_ADDR.l,a2
        move.l  sfx_len(pc),d2
        addq.l  #3,d2
        lsr.l   #2,d2
        subq.l  #1,d2
.csfx:  move.l  (a0)+,(a2)+
        dbra    d2,.csfx
        move.l  a2,MOD_PTR.l
        movea.l mod_buf(pc),a0
        move.l  mod_len(pc),d2
        addq.l  #3,d2
        lsr.l   #2,d2
        subq.l  #1,d2
.cmod:  move.l  (a0)+,(a2)+
        dbra    d2,.cmod

        ; Zero entire V state block ($0d5000..$0d53ff) unconditionally for dirty-RAM safety
        lea     V.l,a0
        move.w  #255,d2
.zv:    clr.l   (a0)+
        dbra    d2,.zv

        ; Record 68010+ long exception frame flag before killing TOS
        tst.w   $059e.w
        beq.s   .no_030
        st      IS_030.l
.no_030:

        ; Populate V vars at $0d5000
        move.l  d4,RHI.l
        move.l  d0,RLEN.l
        move.l  a1,SBASEP.l
        move.w  #-1,STRM_H.l
        clr.b   SAV_DMA.l
        clr.l   SPL_BASE.l
        move.b  #1,AI_MODE.l            ; default AI: SMART
        clr.b   ISLAND_SEL.l            ; default Island: 0 (Campaign / ALOHA)
        st      PATCHED_SLOT.l          ; no patched custom island slot yet
        clr.b   NET_ACTIVE.l            ; default 1P mode
        clr.b   NET_PEER_PLACED.l
        clr.b   NET_NEXT_PEND.l
        clr.b   NET_PLAY_PEND.l
        clr.b   NET_SKIP_PEND.l
        clr.b   NET_AI_SEEDED.l
        clr.l   NET_PL_Q.l
        clr.l   NET_PL_Q+4.l
        clr.l   NET_PL_Q+8.l
        clr.l   NET_PL_Q+12.l
        clr.b   MODE_PICKED.l           ; show 1P/2P mode select first
        clr.b   CHAT_TYPING.l
        clr.w   CHAT_TIMER.l
        clr.b   NET_XPORT.l             ; default MIDI Ring
        clr.b   SND_RATE_25K.l          ; default 12.5 kHz stereo
        clr.b   NET_RS_ON.l
        clr.b   NO_DISK_SPL.l
        move.l  #$00022000,CACHE_CAP.l  ; default 136 KB $080000 cache (ADPCM inactive)
        jsr     EXT_ADDR+$14            ; ext_adp_init (1 MB ADPCM LRU cache)
        lea     local_hdbase(pc),a0
        lea     HDBASE.l,a2
.chd:   move.b  (a0)+,(a2)+
        bne.s   .chd

        ; On 2 MB+ machines, preload DATA\AMIGASPL.BIN into high RAM so speech never pauses DMA
        movem.l d0/a1,-(sp)
        move.l  $42e.w,d1
        cmpi.l  #$280000,d1
        bhs.s   .spl_4m
        cmpi.l  #$200000,d1
        blo.s   .spl_skip
        move.l  mod_buf(pc),d2
        addi.l  #32768,d2
        cmpi.l  #SPL_ADDR_2M,d2
        bhi.s   .spl_skip
        lea     SPL_ADDR_2M.l,a4
        bra.s   .spl_load
.spl_4m:
        lea     SPL_ADDR_4M.l,a4
.spl_load:
        lea     spl_name(pc),a0
        movea.l a4,a1
        move.l  #SPL_MAX,d0
        bsr.w   load_data_file
        tst.l   d0
        bgt.s   .spl_chk
        move.b  local_hdbase(pc),d1
        cmpi.b  #'B',d1
        bhi.s   .spl_skip
        pea     msg_disk2(pc)
        move.w  #9,-(sp)                ; Cconws
        trap    #1
        addq.l  #6,sp
        move.w  #8,-(sp)                ; Cnecin
        trap    #1
        addq.l  #2,sp
        cmpi.b  #$1b,d0                 ; Esc -> skip speech
        beq.s   .spl_skip
        bra.s   .spl_load
.spl_chk:
        cmpi.l  #'ASPL',(a4)
        bne.s   .spl_skip
        move.l  a4,SPL_BASE.l
.spl_skip:
        ; Keep 136 KB $080000 cache whenever ADPCM LRU is NOT used (2 MB+ OR floppy skip).
        move.l  #$00022000,CACHE_CAP.l
        clr.b   NO_DISK_SPL.l
        tst.l   SPL_BASE.l
        bne.s   .adp_pw_done
        move.b  local_hdbase(pc),d1
        cmpi.b  #'B',d1
        bhi.s   .adp_hd_1m
        st      NO_DISK_SPL.l           ; floppy without Disk 2 -> never seek Drive A for .SPL
        bra.s   .adp_pw_done
.adp_hd_1m:
        ; 1 MB HD boot: 64 KB $080000 cache + 72 KB ADPCM LRU at $090000
        move.l  #$00010000,CACHE_CAP.l
        lea     adp_prewarm_tbl(pc),a3
.apw_lp:
        move.l  (a3)+,d5
        beq.s   .adp_pw_done
        movea.l d5,a0
        movea.l sfx_buf(pc),a1          ; reuse freed 160 KB scratch Malloc
        move.l  #65534,d0
        move.l  a3,-(sp)
        bsr.w   load_data_file
        movea.l (sp)+,a3
        tst.l   d0
        ble.s   .apw_lp
        movea.l sfx_buf(pc),a0
        movea.l d5,a1                   ; filename ptr
        move.l  a3,-(sp)
        jsr     EXT_ADDR+$1c            ; ext_adp_store
        movea.l (sp)+,a3
        bra.s   .apw_lp
.adp_pw_done:
        movem.l (sp)+,d0/a1

        ; Detect STE Blitter hardware via XBIOS Blitmode(-1)
        clr.b   HAS_BLIT.l
        movem.l d0/a1,-(sp)
        move.w  #-1,-(sp)
        move.w  #64,-(sp)
        trap    #14
        addq.l  #4,sp
        btst    #1,d0                   ; bit 1 = Blitter present
        beq.s   .no_blit
        st      HAS_BLIT.l
.no_blit:
        movem.l (sp)+,d0/a1

        ; Detect STE/Falcon 12-bit palette & Falcon VIDEL ST-Low mode via _p_cookies
        clr.b   HAS_STE_PAL.l
        moveq   #0,d6                   ; d6 = 1 if Falcon _VDO == 3
        move.l  $5a0.w,d1
        beq.w   .no_mch
        movea.l d1,a0
.mch_lp:
        move.l  (a0)+,d1
        beq.s   .mch_done
        move.l  (a0)+,d2
        cmpi.l  #'_MCH',d1
        bne.s   .chk_vdo
        cmpi.l  #$00010010,d2           ; Mega STE?
        bne.s   .not_mste
        st      HAS_STE_PAL.l
        ; Enable 25 kHz stereo only if Mega STE is running at 16 MHz ($ffff8e21 bit 1)
        movem.l d3/a2-a3,-(sp)
        move.l  $0008.w,d3
        movea.l sp,a2
        lea     .mste_be(pc),a3
        move.l  a3,$0008.w
        btst    #1,$ffff8e21.w
        beq.s   .mste_be
        st      SND_RATE_25K.l
.mste_be:
        movea.l a2,sp
        move.l  d3,$0008.w
        movem.l (sp)+,d3/a2-a3
        bra.s   .mch_lp
.not_mste:
        swap    d2
        cmpi.w  #1,d2                   ; STE
        beq.s   .yes_ste
        cmpi.w  #3,d2                   ; Falcon 030
        bne.s   .mch_lp
        st      SND_RATE_25K.l          ; Falcon -> 25 kHz stereo
.yes_ste:
        st      HAS_STE_PAL.l
        bra.s   .mch_lp
.chk_vdo:
        cmpi.l  #'_VDO',d1
        bne.s   .mch_lp
        swap    d2
        cmpi.w  #3,d2
        bne.s   .mch_lp
        moveq   #1,d6
        bra.s   .mch_lp
.mch_done:
        tst.w   d6
        beq.s   .no_mch
        ; Falcon 030: switch VIDEL to ST-Low compatibility mode before killing TOS
        movem.l d0/a1,-(sp)
        move.w  #89,-(sp)               ; VgetMonitor()
        trap    #14
        addq.l  #2,sp
        move.w  d0,d5                   ; 2 = VGA
        move.w  #-1,-(sp)
        move.w  #88,-(sp)               ; VsetMode(-1)
        trap    #14
        addq.l  #4,sp
        andi.w  #$0030,d0               ; preserve PAL/NTSC + overscan bits
        ori.w   #$0082,d0               ; ST-Low compat (320x200 16col)
        cmpi.w  #2,d5
        bne.s   .fv_set
        ori.w   #$0100,d0               ; VGA vertical flag
.fv_set:
        move.w  d0,-(sp)
        move.w  #3,-(sp)
        move.l  #-1,-(sp)
        move.l  #-1,-(sp)
        move.w  #5,-(sp)                ; VsetScreen(-1, -1, 3, mode)
        trap    #14
        lea     14(sp),sp
        movem.l (sp)+,d0/a1
.no_mch:
        ; On floppy boot (A:\ or B:\), prompt for Disk 3 (DATA\W.MOD) before killing TOS
        move.b  local_hdbase(pc),d1
        cmpi.b  #'B',d1
        bhi.s   .no_d3
        movem.l d0/a1,-(sp)
.d3_chk:
        lea     local_hdbase(pc),a0
        lea     local_path(pc),a1
.d3_p1: move.b  (a0)+,(a1)+
        bne.s   .d3_p1
        subq.l  #1,a1
        lea     wmod_name(pc),a0
.d3_p2: move.b  (a0)+,(a1)+
        bne.s   .d3_p2
        clr.w   -(sp)
        pea     local_path(pc)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi.s   .d3_prm
        move.w  d0,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        movem.l (sp)+,d0/a1
        bra.s   .no_d3
.d3_prm:
        pea     msg_disk3(pc)
        move.w  #9,-(sp)                ; Cconws
        trap    #1
        addq.l  #6,sp
        move.w  #8,-(sp)                ; Cnecin
        trap    #1
        addq.l  #2,sp
        bra.s   .d3_chk
.no_d3:

        ; Snapshot TOS low RAM R = [$8, RHI) into S (a1)
        move.l  d0,d2
        lsr.l   #2,d2
        subq.l  #1,d2
        lea     $8.w,a0
.csnap: move.l  (a0)+,(a1)+
        dbra    d2,.csnap
        move.l  #'MLMH',READY.l

        ; Launch from $0d0000 (so copying to $004000..$026c6c never overwrites us)
        movea.l mlm_buf(pc),a0
        jmp     RES_ADDR.l

fail_mem:
        lea     msg_mem(pc),a0
        bra.s   die
fail_open:
        lea     msg_open(pc),a0
        bra.s   die
fail_read:
        lea     msg_read(pc),a0
        bra.s   die
fail_swap:
        lea     msg_swap(pc),a0
die:    move.l  a0,-(sp)
        move.w  #9,-(sp)
        trap    #1
        addq.l  #6,sp
        move.w  #1,-(sp)
        trap    #1
        addq.l  #2,sp
        clr.w   -(sp)
        trap    #1

data_sfx:       dc.b    "DATA\",0
mlm_name:       dc.b    "MLM",0
sfx_name:       dc.b    "AMIGASFX.BIN",0
mod_name:       dc.b    "MODMUSIC.BIN",0
spl_name:       dc.b    "AMIGASPL.BIN",0
wmod_name:      dc.b    "WARINTRO.MOD",0
adp_pw_0:       dc.b    "ARSECT.SPL",0
adp_pw_1:       dc.b    "ARCONQ.SPL",0
adp_pw_2:       dc.b    "DESREADY.SPL",0
adp_pw_3:       dc.b    "PRODRUN.SPL",0
adp_pw_4:       dc.b    "LABDES2.SPL",0
adp_pw_5:       dc.b    "DA-TOWER.SPL",0
adp_pw_6:       dc.b    "TEKLEV2.SPL",0
adp_pw_7:       dc.b    "HOLD.SPL",0
        even
adp_prewarm_tbl:
        dc.l    adp_pw_0,adp_pw_1,adp_pw_2,adp_pw_3
        dc.l    adp_pw_4,adp_pw_5,adp_pw_6,adp_pw_7,0
msg_disk2:      dc.b    13,10,"Insert Disk 2 (Speech) and press any key (Esc to skip)...",13,10,0
msg_disk3:      dc.b    13,10,"Insert Disk 3 (Game) and press any key...",13,10,0
msg_mem:        dc.b    13,10,"MLM HD: out of memory.",13,10,0
msg_open:       dc.b    13,10,"MLM HD: cannot open DATA file.",13,10,0
msg_read:       dc.b    13,10,"MLM HD: short read on DATA\\MLM.",13,10,0
msg_swap:       dc.b    13,10,"MLM HD: TOS low RAM swap failed.",13,10,0
        even

; load_data_file: a0 = name, a1 = buf, d0 = max_len -> d0 = bytes_read (or -1)
load_data_file:
        movem.l d4-d6/a4-a5,-(sp)
        move.l  d0,d4
        movea.l a1,a5
        lea     local_hdbase(pc),a2
        lea     local_path(pc),a3
.h:     move.b  (a2)+,(a3)+
        bne.s   .h
        subq.l  #1,a3
.f:     move.b  (a0)+,(a3)+
        bne.s   .f
        clr.w   -(sp)
        pea     local_path(pc)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi.s   .lerr
        move.w  d0,d6
        move.l  a5,-(sp)
        move.l  d4,-(sp)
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
.lerr:  movem.l (sp)+,d4-d6/a4-a5
        rts

my_bp:          dc.l    0
mlm_buf:        dc.l    0
sfx_buf:        dc.l    0
sfx_len:        dc.l    0
mod_buf:        dc.l    0
mod_len:        dc.l    0
local_hdbase:   ds.b    64
local_path:     ds.b    128

res_bin:
        incbin  "res_hd.bin"
res_bin_end:
        even
ext_bin:
        incbin  "ext_v11.bin"
ext_bin_end:
        even
snd_bin:
        incbin  "snd_dma.bin"
snd_bin_end:
        even
chat_bin:
        incbin  "chat_ui.bin"
chat_bin_end:
        even

        ds.b    1024
stkend:
