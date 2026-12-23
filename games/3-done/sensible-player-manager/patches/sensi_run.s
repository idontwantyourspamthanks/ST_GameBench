; ---------------------------------------------------------------------------
; SENSI_RUN: Sensible Soccer v1.1 Match Runner & Live Hooks ($159000..$16BFFF)
;
; Loaded by sensi_bridge.s into $159000 (above SOCCERE's $004000..$0FFFFF
; arena, below PMEXT.BIN at $16C000).
;
; Fixed 8-byte jump-table slots at $159000 (referenced by build_sensi_assets.py):
;   $159000 : jmp sensi_run_entry
;   $159008 : jmp sensi_run_menu
;   $159010 : jmp sensi_spd_norm
;   $159018 : jmp sensi_spd_pitch
;   $159020 : jmp sensi_spd_drib
;   $159028 : jmp sensi_pip_1c
;   $159030 : jmp sensi_pip_20
; ---------------------------------------------------------------------------

        org     $159000

; --- Fixed Jump Table ($159000..$159037): explicit jmp abs.l ($4ef9) so vasm never shrinks to bra.w ---
        dc.w    $4ef9
        dc.l    sensi_run_entry         ; $159000 (6B)
        nop                             ;         (2B)
        dc.w    $4ef9
        dc.l    sensi_run_menu          ; $159008 (6B)
        nop                             ;         (2B)
        dc.w    $4ef9
        dc.l    sensi_spd_norm          ; $159010 (6B)
        nop                             ;         (2B)
        dc.w    $4ef9
        dc.l    sensi_spd_pitch         ; $159018 (6B)
        nop                             ;         (2B)
        dc.w    $4ef9
        dc.l    sensi_spd_drib          ; $159020 (6B)
        nop                             ;         (2B)
        dc.w    $4ef9
        dc.l    sensi_pip_1c            ; $159028 (6B)
        nop                             ;         (2B)
        dc.w    $4ef9
        dc.l    sensi_pip_20            ; $159030 (6B)
        nop                             ;         (2B)

; --- Fixed Shared Parameter Block ($159038..$1593FF) ---
; Populated by sensi_bridge.s before calling $159000!
SR_PARAMS       equ     $159038
SR_CACHE_CNT    equ     SR_PARAMS+$00   ; .w: number of preloaded assets in SENSIDAT.BIN
SR_CACHE_END    equ     SR_PARAMS+$04   ; .l: end address of SENSIDAT.BIN ($0f7ff6)
SR_HOME_HUM     equ     SR_PARAMS+$08   ; .w: 0=CPU, 1=Human
SR_AWAY_HUM     equ     SR_PARAMS+$0a   ; .w: 0=CPU, 1=Human
SR_HOME_PORT    equ     SR_PARAMS+$0c   ; .w: joystick port (0 or 1)
SR_AWAY_PORT    equ     SR_PARAMS+$0e   ; .w: joystick port (0 or 1)
SR_LENGTH       equ     SR_PARAMS+$10   ; .w: 0=3m, 1=5m, 2=7m, 3=10m
SR_PITCH        equ     SR_PARAMS+$12   ; .w: -1=random, 0..6=pitch type
SR_CUP_ET       equ     SR_PARAMS+$14   ; .w: 0=League, 1=Cup ET+Pens
SR_PIP_HOME_PTR equ     SR_PARAMS+$18   ; .l: 0=team, else locked player ptr ($09c46c + slot*$62)
SR_PIP_AWAY_PTR equ     SR_PARAMS+$1c   ; .l: 0=team, else locked player ptr ($09c8a2 + slot*$62)
SR_HOME_SC      equ     SR_PARAMS+$20   ; .w: output Home score
SR_AWAY_SC      equ     SR_PARAMS+$22   ; .w: output Away score
SR_SCORERS_H    equ     SR_PARAMS+$24   ; 16 bytes: goals per squad slot 0..15 (Home)
SR_SCORERS_A    equ     SR_PARAMS+$34   ; 16 bytes: goals per squad slot 0..15 (Away)
SR_CARDS_H      equ     SR_PARAMS+$44   ; 16 bytes: cards per squad slot 0..15 (Home: 0/1/2)
SR_CARDS_A      equ     SR_PARAMS+$54   ; 16 bytes: cards per squad slot 0..15 (Away: 0/1/2)
SR_SPEED_TBL    equ     SR_PARAMS+$64   ; 22 words (44B): 8.8 fixed-point speed scale ($0100 = 100%)
SR_HOME_TEAM    equ     SR_PARAMS+$90   ; $172 (370) bytes staged Home team
SR_AWAY_TEAM    equ     SR_PARAMS+$202  ; $172 (370) bytes staged Away team
; Ends at $159374!
SR_SFX_LEN      equ     $1593b8         ; .l: byte length of staged AMIGASFX.BIN at $0b8500
SR_DUMMY_HDR    equ     $1593c0         ; 32B dummy team header (+$14.w = $0018 skill 3)

        ds.b    ($1593e0-*)
        dc.w    $4ef9
        dc.l    sensi_dma_sfx           ; $1593e0: STE Hardware DMA SFX dispatcher
        nop
        ds.b    ($159400-*)

; --- Saved System State (inside SENSI_RUN above $100000) ---
sr_sav_sp:      dc.l    0
sr_sav_ret:     dc.l    0
sr_sav_regs:    ds.l    15              ; d0-d7/a0-a6 (saved outside snapshotted stack!)
sr_sav_usp:     dc.l    0
sr_sav_sr:      dc.w    0
sr_sav_vecs:    ds.l    9               ; $68,$70,$80,$84,$110,$114,$118,$120,$134
sr_sav_mfp:     ds.b    6               ; IERA, IERB, IMRA, IMRB, VR, pad
sr_sav_shft:    ds.b    8               ; vbase h/m/l, sync, res, lwid, hscr, pad
sr_sav_pal:     ds.w    16

; ---------------------------------------------------------------------------
; sensi_run_entry ($159000): Called in Supervisor mode from sensi_bridge.s
; Snapshot of PM low RAM is already saved in $100000..$158CFF.
; ---------------------------------------------------------------------------
sensi_run_entry:
        move.l  (sp)+,sr_sav_ret        ; pop return addr into SENSI_RUN!
        movem.l d0-d7/a0-a6,sr_sav_regs ; save regs in SENSI_RUN (not on snapshotted stack!)
        move.l  sp,sr_sav_sp
        move    usp,a0
        move.l  a0,sr_sav_usp
        move.w  sr,sr_sav_sr
        move.w  #$2700,sr

        ; Silence YM2149 channels A/B/C so PM menu sound doesn't hang
        move.b  #8,$ffff8800.w
        clr.b   $ffff8802.w
        move.b  #9,$ffff8800.w
        clr.b   $ffff8802.w
        move.b  #10,$ffff8800.w
        clr.b   $ffff8802.w

        ; Save TOS vectors & MFP & Shifter & Palette
        lea     sr_sav_vecs(pc),a0
        move.l  $68.w,(a0)+
        move.l  $70.w,(a0)+
        move.l  $80.w,(a0)+
        move.l  $84.w,(a0)+
        move.l  $110.w,(a0)+
        move.l  $114.w,(a0)+
        move.l  $118.w,(a0)+
        move.l  $120.w,(a0)+
        move.l  $134.w,(a0)+
        lea     sr_trap1_nop(pc),a0
        move.l  a0,$84.w                ; safe rte if SOCCERE calls trap #1 while $6800 is wiped!

        lea     sr_sav_mfp(pc),a0
        move.b  $fffffa07.w,(a0)+
        move.b  $fffffa09.w,(a0)+
        move.b  $fffffa13.w,(a0)+
        move.b  $fffffa15.w,(a0)+
        move.b  $fffffa17.w,(a0)+
        clr.b   (a0)+

        lea     sr_sav_shft(pc),a0
        move.b  $ffff8201.w,(a0)+
        move.b  $ffff8203.w,(a0)+
        move.b  $ffff820d.w,(a0)+
        move.b  $ffff820a.w,(a0)+
        move.b  $ffff8260.w,(a0)+
        move.b  $ffff820f.w,(a0)+
        move.b  $ffff8265.w,(a0)+
        clr.b   (a0)+

        lea     $ffff8240.w,a0
        lea     sr_sav_pal(pc),a1
        moveq   #15,d0
.spal:  move.w  (a0)+,(a1)+
        dbra    d0,.spal

        ; Configure SOCCERE's preloaded SENSIDAT.BIN RAM cache ($0D286C..$0FFFFF)
        clr.l   $0801bc.l
        move.l  #$0d286c,$0801ae.l      ; cache directory base
        move.w  SR_CACHE_CNT.l,$0801ba.l
        move.l  SR_CACHE_END.l,d0
        move.l  d0,$0801b2.l            ; cache write ptr
        move.l  #$100000,d1
        sub.l   d0,d1
        move.l  d1,$0801b6.l            ; cache free bytes

        ; Jump to SOCCERE init ($08002E: already in Supervisor mode!)
        ; When SOCCERE finishes init, $08E5B4 jumps to sensi_run_menu ($159008).
        bsr.w   sr_cflush
        jmp     $08002e.l

; ---------------------------------------------------------------------------
; sensi_run_menu ($159008): Reached from SOCCERE $08E5B4 after engine init!
; Injects PM teams, kits, rules, launches match ($08E5BA), extracts results,
; restores PM low RAM + system state, and returns to sensi_bridge.s.
; ---------------------------------------------------------------------------
sensi_run_menu:
        ; Populate SR_DUMMY_HDR (+$14.w = $0018 -> skill 3)
        lea     SR_DUMMY_HDR.l,a0
        moveq   #7,d0
.cl_dh: clr.l   (a0)+
        dbra    d0,.cl_dh
        move.w  #$0018,SR_DUMMY_HDR+$14.l

        ; Copy staged Home & Away $172-byte teams into $0A0AB2 & $0A0C24
        lea     SR_HOME_TEAM.l,a0
        lea     $0a0ab2.l,a1
        move.w  #($172/2-1),d0
.cp_h:  move.w  (a0)+,(a1)+
        dbra    d0,.cp_h

        lea     SR_AWAY_TEAM.l,a0
        lea     $0a0c24.l,a1
        move.w  #($172/2-1),d0
.cp_a:  move.w  (a0)+,(a1)+
        dbra    d0,.cp_a

        ; Copy team names into $0A0D96 / $0A0DBE (40-byte match banners)
        lea     $0a0ab2+$10.l,a0
        lea     $0a0d96.l,a1
        moveq   #19,d0
.bn_h:  move.b  (a0)+,(a1)+
        dbra    d0,.bn_h
        clr.b   (a1)

        lea     $0a0c24+$10.l,a0
        lea     $0a0dbe.l,a1
        moveq   #19,d0
.bn_a:  move.b  (a0)+,(a1)+
        dbra    d0,.bn_a
        clr.b   (a1)

        ; Set match control & options ($0A0DE8..$0A0DFA)
        move.w  SR_HOME_PORT.l,$0a0de8.l
        move.w  SR_AWAY_PORT.l,$0a0dea.l
        move.w  #$ffff,d0               ; $ffff = CPU
        tst.w   SR_HOME_HUM.l
        beq.s   .sh_set
        clr.w   d0                      ; 0 = Human
.sh_set:move.w  d0,$0a0dec.l
        move.w  #$ffff,d0
        tst.w   SR_AWAY_HUM.l
        beq.s   .sa_set
        clr.w   d0
.sa_set:move.w  d0,$0a0dee.l

        move.w  SR_PITCH.l,$0a0df0.l
        move.w  SR_LENGTH.l,$0a0df2.l
        clr.w   $0a0df4.l               ; ET off
        clr.w   $0a0df6.l               ; Pens off
        tst.w   SR_CUP_ET.l
        beq.s   .no_et
        move.w  #1,$0a0df4.l            ; Cup Extra Time on
        move.w  #1,$0a0df6.l            ; Cup Penalties on
.no_et:
        clr.w   $0a0df8.l               ; 0 = single match, clean Full-Time exit!
        clr.w   $0a0dfa.l               ; 0 = normal match (not demo)
        clr.w   $0a0dfc.l               ; 0 = Play-as-Team (not coach)
        clr.w   $0a0dfe.l
        clr.w   $0a0e00.l

        ; === INIT DISPLAY LIST ($084176), UNPACK SPRITES ($0A2752), PLAY MATCH ($08E5BA)! ===
        bsr.w   sr_falcon_xbar
        bsr.w   sr_cflush
        jsr     $084176.l
        clr.w   $0a27e4.l
        jsr     $0a2752.l
        jsr     $086c56.l               ; stop menu music & silence YM2149 before match!
        jsr     $08e5ba.l

        ; --- Extract Scores, Goal Scorers, and Cards before restoring RAM! ---
        move.w  $08ee48.l,SR_HOME_SC.l
        move.w  $08ee4a.l,SR_AWAY_SC.l

        ; Clear scorer & card arrays
        lea     SR_SCORERS_H.l,a0
        moveq   #15,d0
.cl_rc: clr.l   (a0)+
        dbra    d0,.cl_rc

        ; Extract Home goal scorers ($01E626: 8 entries x $42 bytes)
        lea     $01e626.l,a0
        lea     SR_SCORERS_H.l,a1
        bsr.w   sr_extract_scorers

        ; Extract Away goal scorers ($01E836: 8 entries x $42 bytes)
        lea     $01e836.l,a0
        lea     SR_SCORERS_A.l,a1
        bsr.w   sr_extract_scorers

        ; Extract Yellow/Red cards from team structs ($0A0AB2+$36, $0A0C24+$36, stride 20)
        lea     $0a0ab2+$36.l,a0
        lea     SR_CARDS_H.l,a1
        bsr.w   sr_extract_cards
        lea     $0a0c24+$36.l,a0
        lea     SR_CARDS_A.l,a1
        bsr.w   sr_extract_cards

        ; --- Stop STE DMA / Audio & Restore System State ---
        move.w  #$2700,sr
        clr.b   $ffff8901.w             ; stop STE DMA audio
        clr.b   $fffffa07.w             ; mask MFP while restoring
        clr.b   $fffffa09.w
        clr.b   $fffffa13.w
        clr.b   $fffffa15.w

        ; Restore PM low-RAM snapshot from $15A000..$165FFF & $100000..$158CFF!
        ; 0. $15A000 -> $004000 ($C000 B: TOS 1.62 BSS + Supexec stack + HAGA)
        lea     $15a000.l,a0
        lea     $004000.w,a1
        move.w  #($c000/16-1),d0
.rs0:   move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        dbra    d0,.rs0

        ; 1. $100000 -> $006800 ($0850 B: HAGA PRD handler)
        lea     $100000.l,a0
        lea     $006800.w,a1
        move.w  #($0850/4-1),d0
.rs1:   move.l  (a0)+,(a1)+
        dbra    d0,.rs1

        ; 2. $100850 -> $0219C0 ($0740 B: PM data 1)
        lea     $100850.l,a0
        lea     $0219c0.l,a1
        move.w  #($0740/4-1),d0
.rs2:   move.l  (a0)+,(a1)+
        dbra    d0,.rs2

        ; 3. $101000 -> $025900 ($52700 B: PM data 2 + TOS heap up to $078000)
        lea     $101000.l,a0
        lea     $025900.l,a1
        move.w  #($52700/16-1),d0
.rs3:   move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        dbra    d0,.rs3

        ; 4. $153800 -> $0B3000 ($5500 B: PM resident patches + BR_STATE)
        lea     $153800.l,a0
        lea     $0b3000.l,a1
        move.w  #($5500/4-1),d0
.rs4:   move.l  (a0)+,(a1)+
        dbra    d0,.rs4
        bsr.w   sr_cflush

        ; Restore Shifter & Palette
        lea     sr_sav_shft(pc),a0
        move.b  (a0)+,$ffff8201.w
        move.b  (a0)+,$ffff8203.w
        move.b  (a0)+,$ffff820d.w
        move.b  (a0)+,$ffff820a.w
        move.b  (a0)+,$ffff8260.w
        move.b  (a0)+,$ffff820f.w
        move.b  (a0)+,$ffff8265.w

        lea     sr_sav_pal(pc),a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.rpal:  move.w  (a0)+,(a1)+
        dbra    d0,.rpal

        ; Restore TOS vectors & MFP
        lea     sr_sav_vecs(pc),a0
        move.l  (a0)+,$68.w
        move.l  (a0)+,$70.w
        move.l  (a0)+,$80.w
        move.l  (a0)+,$84.w
        move.l  (a0)+,$110.w
        move.l  (a0)+,$114.w
        move.l  (a0)+,$118.w
        move.l  (a0)+,$120.w
        move.l  (a0)+,$134.w

        clr.b   $fffffa0f.w
        clr.b   $fffffa11.w
        lea     sr_sav_mfp(pc),a0
        move.b  (a0)+,$fffffa07.w
        move.b  (a0)+,$fffffa09.w
        move.b  (a0)+,$fffffa13.w
        move.b  (a0)+,$fffffa15.w
        move.b  (a0)+,$fffffa17.w

        movea.l sr_sav_usp(pc),a0
        move    a0,usp
        movea.l sr_sav_sp(pc),sp
        move.w  sr_sav_sr(pc),sr
        movem.l sr_sav_regs(pc),d0-d7/a0-a6
        move.l  sr_sav_ret(pc),-(sp)
        rts

sr_trap1_nop:
        rte

; Helper: sr_extract_scorers(a0=table, a1=16-byte dst)
sr_extract_scorers:
        moveq   #7,d0
.lp:    tst.w   $2(a0)
        beq.s   .nx
        move.w  (a0),d1                 ; player index (0..15, >=100 own goal)
        cmpi.w  #16,d1
        bhs.s   .nx                     ; skip own goals (>=100)
        move.w  $2(a0),d2
        add.b   d2,(a1,d1.w)
.nx:    adda.w  #$42,a0
        dbra    d0,.lp
        rts

; Helper: sr_extract_cards(a0=team+$36, a1=16-byte dst)
sr_extract_cards:
        moveq   #15,d0
.lp:    move.b  (a0),(a1)+
        adda.w  #20,a0
        dbra    d0,.lp
        rts

; ---------------------------------------------------------------------------
; Live Match Hooks: Per-Player PM Pace+Fitness Speed Scaling
; Called via jsr $159010/$159018/$159020; a1 = on-pitch player ($09C46C..)
; ---------------------------------------------------------------------------
sensi_spd_norm:
        movem.l d0-d2/a0,-(sp)
        move.w  $08e3c8.l,d0
        bra.s   sr_scale_speed
sensi_spd_pitch:
        movem.l d0-d2/a0,-(sp)
        move.w  $08e466.l,d0
        bra.s   sr_scale_speed
sensi_spd_drib:
        movem.l d0-d2/a0,-(sp)
        move.w  $08e3ca.l,d0
sr_scale_speed:
        move.l  a1,d1
        subi.l  #$09c46c,d1
        bmi.s   .raw
        divu.w  #$62,d1                 ; player index 0..21
        cmpi.w  #22,d1
        bhs.s   .raw
        lsl.w   #1,d1
        lea     SR_SPEED_TBL.l,a0
        move.w  (a0,d1.w),d2            ; 8.8 fixed-point scale ($00C0..$0130)
        mulu.w  d2,d0
        lsr.l   #8,d0
.raw:   move.w  d0,$26(a1)
        movem.l (sp)+,d0-d2/a0
        rts

; ---------------------------------------------------------------------------
; Live Match Hooks: Play-in-Position Control Lock
; a6 = active team struct ($08F6E2 Home or $08F75C Away), a3 = candidate ptr
; ---------------------------------------------------------------------------
sensi_pip_1c:
        bsr.s   sr_check_pip
        move.l  a3,$1c(a6)
        cmpa.l  $20(a6),a3
        rts

sensi_pip_20:
        cmpa.l  #0,a3
        beq.s   .ret
        bsr.s   sr_check_pip
        move.l  a3,$20(a6)
.ret:   rts

sr_check_pip:
        cmpa.l  #$08f6e2,a6
        bne.s   .chk_a
        tst.l   SR_PIP_HOME_PTR.l
        beq.s   .no
        movea.l SR_PIP_HOME_PTR.l,a3
        rts
.chk_a: cmpa.l  #$08f75c,a6
        bne.s   .no
        tst.l   SR_PIP_AWAY_PTR.l
        beq.s   .no
        movea.l SR_PIP_AWAY_PTR.l,a3
.no:    rts

; ---------------------------------------------------------------------------
; Live Match Hook: Atari STE Hardware DMA Amiga 8SVX SFX Player ($1593E0)
; Input: d0.w = SFX slot id (0..9)
;   prio=3 (one-shot): 1 (goal1e_fade), 3/4/5 (Miss/Save/Woodwork), 6 (Whistle), 7 (FT Whistle)
;   prio=2 (loop #$03): 0 (goal1e hardware loop)
;   prio=1 (one-shot): 8 (Kick), 9 (Bounce)
; ---------------------------------------------------------------------------
sr_dma_prio:    dc.b    0
sr_miss_rot:    dc.b    0
                even

sensi_dma_sfx:
        movem.l d0-d3/a0,-(sp)
        tst.l   SR_SFX_LEN.l
        beq.w   .done

        moveq   #1,d3                   ; default DMA control: $01 (play once)

        cmpi.w  #7,d0                   ; 7 (Long/FT whistle) always preempts
        beq.s   .set_p3

        tst.w   d0                      ; 0 (goal1e hardware loop)
        bne.s   .chk_t1
        btst    #0,$ffff8901.w
        beq.s   .do_loop
        cmpi.b  #2,sr_dma_prio          ; already looping or playing prio-3 one-shot?
        bhs.w   .done
.do_loop:
        moveq   #2,d2
        moveq   #3,d3                   ; DMA control: $03 (hardware loop!)
        bra.s   .play

.chk_t1:
        cmpi.w  #8,d0                   ; 8/9 (Kick/Bounce): prio 1
        blo.s   .chk_p3
        btst    #0,$ffff8901.w
        beq.s   .do_t1
        cmpi.b  #2,sr_dma_prio          ; never interrupt looping roar or prio-3 event
        bhs.w   .done
.do_t1:
        moveq   #1,d2
        bra.s   .play

.chk_p3:
        ; 1 (goal1e_fade), 3 (Miss/Save/Woodwork), 6 (Short whistle): prio 3
        btst    #0,$ffff8901.w
        beq.s   .set_p3
        cmpi.b  #3,sr_dma_prio          ; don't cut off another active prio-3 event
        bhs.w   .done
.set_p3:
        moveq   #3,d2
        cmpi.w  #3,d0                   ; rotate miss(3) -> save(4) -> woodwork(5)
        bne.s   .play
        moveq   #0,d1
        move.b  sr_miss_rot(pc),d1
        add.w   d1,d0
        addq.b  #1,d1
        cmpi.b  #3,d1
        blo.s   .st_rot
        moveq   #0,d1
.st_rot:
        move.b  d1,sr_miss_rot

.play:
        move.b  d2,sr_dma_prio
        lsl.w   #3,d0
        lea     $174000.l,a0
        adda.w  d0,a0
        move.l  (a0)+,d1                ; start addr
        beq.s   .done
        move.l  (a0),d2                 ; end addr

        clr.b   $ffff8901.w             ; stop current DMA
        move.b  d1,$ffff8907.w          ; start low
        lsr.l   #8,d1
        move.b  d1,$ffff8905.w          ; start mid
        lsr.l   #8,d1
        move.b  d1,$ffff8903.w          ; start high
        move.b  d2,$ffff8913.w          ; end low
        lsr.l   #8,d2
        move.b  d2,$ffff8911.w          ; end mid
        lsr.l   #8,d2
        move.b  d2,$ffff890f.w          ; end high
        move.b  #$81,$ffff8921.w        ; 12,517 Hz mono signed 8-bit PCM
        move.b  d3,$ffff8901.w          ; $01 = play once, $03 = hardware loop!
.done:
        movem.l (sp)+,d0-d3/a0
        rts

; ---------------------------------------------------------------------------
; sr_falcon_xbar: Bus-error-safe Falcon DMA sound crossbar init (TOS 4.0x)
; ---------------------------------------------------------------------------
sr_falcon_xbar:
        movem.l a0-a2,-(sp)
        movea.l $8.w,a1
        lea     .fx_berr(pc),a0
        move.l  a0,$8.w
        movea.l sp,a2
        tst.w   $ffff8930.w             ; probe Falcon crossbar
        move.w  #$0001,$ffff8930.w      ; DMAPLAY -> DAC, internal 25.175 MHz clock, no handshake
        clr.w   $ffff8932.w
        clr.w   $ffff8934.w
        clr.b   $ffff8936.w
        move.b  #$03,$ffff8937.w        ; ADDERIN: DAC receives PSG + Matrix (DMA)
        clr.w   $ffff893a.w
        clr.b   $ffff8920.w
.fx_berr:
        movea.l a2,sp
        move.l  a1,$8.w
        movem.l (sp)+,a0-a2
        rts

; ---------------------------------------------------------------------------
; sr_cflush: Cookie-free 68020/030/040/060 I+D cache flush
; ---------------------------------------------------------------------------
sr_cflush:
        movem.l d0-d1/a0-a3,-(sp)
        movea.l sp,a2
        movea.l $10.w,a1
        movea.l $2c.w,a3
        lea     .cf_trap(pc),a0
        move.l  a0,$10.w
        move.l  a0,$2c.w
        moveq   #0,d1
        dc.w    $4e7a,$0002             ; movec cacr,d0
        moveq   #1,d1
        dc.w    $f4f8                   ; cpusha bc
        bra.s   .cf_done
.cf_trap:
        movea.l a2,sp
        tst.w   d1
        beq.s   .cf_done
        ori.w   #$0808,d0
        dc.w    $4e7b,$0002             ; movec d0,cacr
.cf_done:
        move.l  a1,$10.w
        move.l  a3,$2c.w
        movem.l (sp)+,d0-d1/a0-a3
        rts
