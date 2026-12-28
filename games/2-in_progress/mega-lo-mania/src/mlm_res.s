; mlm_res.s - Resident GEMDOS HD bridge for Mega Lo Mania (at $0d0000)
; Assembled with: vasmm68k_mot -Fbin -m68000 -o build/res_hd.bin src/mlm_res.s

SBASE    equ $0d8000            ; TOS swap buffer (1 MB machines)
SBASE_HI equ $180000            ; TOS swap buffer (2 MB+ machines)

V        equ $0d5000            ; variables ($0d5000..$0d5fff)
READY    equ V+0                ; long: 'MLMH'
RHI      equ V+4                ; long: end of TOS low-RAM R (exclusive)
RLEN     equ V+8                ; long: RHI - 8
GSP      equ V+12               ; long: game stack pointer during TOS call
SMFP     equ V+16               ; 6 B: game MFP state
GV118    equ V+22               ; long: game vector $118
TV118    equ V+26               ; long: TOS vector $118
SBASEP   equ V+30               ; long: active swap buffer (SBASE or SBASE_HI)
STRM_H   equ V+34               ; word: active streaming GEMDOS handle (-1 = none)
SAV_SR   equ V+36               ; word: saved SR
SAV_DMA  equ V+38               ; byte: saved $ffff8901 across GEMDOS (debounce countdown)
SPL_BASE equ V+40               ; long: preloaded AMIGASPL.BIN base (0 if none)
HAS_BLIT equ V+44               ; byte: $ff if STE Blitter present, 0 otherwise
HAS_STE_PAL equ V+45            ; byte: $ff if STE/Falcon 12-bit palette present
AI_MODE  equ V+46               ; byte: 0=NORMAL, 1=SMART, 2=BRUTAL
IN_DIFF  equ V+47               ; byte: $ff while inside setup_screen
ISLAND_SEL equ V+48             ; byte: 0=Aloha, 1..27=Skirmish, 28..33=Custom Pack
PATCHED_SLOT equ V+49           ; byte: $ff if none, else patched slot 0..27
HDBASE   equ V+$40              ; 64 B: "C:\...\DATA\"
PATHBUF  equ V+$80              ; 128 B: full path buffer
PATCHED_BAK  equ V+$100         ; 20 B: backup of patched slot (16B layout + 4B name)

STKTOP   equ $0d7ffc            ; private stack ($0d6400..$0d7ffc)
STRM_BUF equ $0d5400            ; 4 KB streaming / chunk buffer ($0d5400..$0d63ff)
STRM_SZ  equ 4096
MFP      equ $fffffa00

; Phase 6: 2-4P MIDI Ring & Chat state (V+$120..V+$1bf)
NET_ACTIVE   equ V+$120         ; byte: $ff = multiplayer active, 0 = 1P
NET_HUMAN_MASK equ V+$121       ; byte: 4-bit bitmask of human gods (bits 0..3)
NET_IS_HOST  equ V+$122         ; byte: $ff = host, 0 = guest
NET_RX_ST    equ V+$123         ; byte: RX state machine (0..6)
NET_RX_TYPE  equ V+$124         ; byte: incoming packet type
NET_RX_LEN   equ V+$125         ; byte: incoming packet payload len
NET_RX_POS   equ V+$126         ; byte: incoming payload write index
NET_RX_XOR   equ V+$127         ; byte: running XOR checksum
NET_RX_CNT   equ V+$128         ; word: count of valid peer packets received
NET_TX_DIV   equ V+$12a         ; word: tick divider for PKT_TICK
CHAT_TYPING  equ V+$12c         ; byte: $ff while typing chat
CHAT_LEN     equ V+$12d         ; byte: length of CHAT_BUF (0..26)
CHAT_TIMER   equ V+$12e         ; word: frames remaining to display CHAT_DISP
NET_RX_BUF   equ V+$130         ; 40 B: incoming packet payload
CHAT_BUF     equ V+$160         ; 32 B: outgoing chat input buffer
CHAT_DISP    equ V+$180         ; 40 B: active chat banner string
NET_SEED     equ V+$1c0         ; word: synced 16-bit PRNG seed
NET_PEER_PLACED equ V+$1c2      ; byte: 1 when PKT_PLACE received
NET_PEER_SEC equ V+$1c3         ; byte: peer starting sector index (0..15)
NET_PEER_MEN equ V+$1c4         ; byte: peer starting men count
NET_TX_BUF   equ V+$1c8         ; 24 B: dedicated TX packet scratch buffer
MODE_PICKED  equ V+$1e0         ; byte: 0=show 1P/2P mode select, 1=1P, 2=2P linked
NET_NONCE    equ V+$1e2         ; word: local random nonce for pre-select link
NET_NEXT_PEND  equ V+$1e4       ; byte: $ff when PKT_NEXT pending
NET_NEXT_ISL   equ V+$1e5       ; byte: target island index (0..27)
NET_NEXT_EPOCH equ V+$1e6       ; byte: 1 if new epoch ($018828), 0 if same ($0188b0)
NET_NEXT_AEC   equ V+$1e7       ; byte: synced $17aec completed count
NET_NEXT_AE8   equ V+$1e8       ; 3 B: synced $17ae8..$17aea completed flags
NET_NEXT_SEED  equ V+$1ec       ; word: synced $40c2 PRNG seed
NET_PLAY_PEND  equ V+$1ee       ; byte: $ff when PKT_PLAY pending
NET_PLAY_ISL   equ V+$1ef       ; byte: target island index from PKT_PLAY
NET_SKIP_PEND  equ V+$1f0       ; byte: $ff when PKT_SKIP pending
NET_AI_SEEDED  equ V+$1f1       ; byte: $ff once State 2 AI PRNG is re-seeded
NET_PL_Q       equ V+$1f4       ; 16 B: 4 x 4 B placement queue (god 0..3)
NET_UART_W     equ V+$204       ; byte: UART RX ring write index (0..255)
NET_UART_R     equ V+$205       ; byte: UART RX ring read index (0..255)
NET_ALLY_CACHE equ V+$208       ; 6 B: last synced $678e..$6793 alliance state
NET_ALLY_ANS   equ V+$20e       ; byte: 0=wait, 1=peer accepted, 2=peer declined
NET_UART_BUF   equ V+$210       ; 256 B: MFP $0130 RX ring buffer ($210..$30f)
NET_SYNC_SEC   equ V+$310       ; byte: Host rolling sector sync index (0..15)
NET_ALLY_HOLD  equ V+$311       ; byte: Follower holdoff frames after local cmd 13
NET_LOCAL_HOLD equ V+$312       ; byte: Follower holdoff frames after local cmd 10/11/12
NET_SETUP_PEND equ V+$313       ; byte: $ff when PKT_SETUP pending
CUSTOM_LOADED  equ V+$314       ; byte: $ff when CUSTOM_ACTIVE holds CUSTOM.MLM island
NET_NODE_ID    equ V+$315       ; byte: 0=Host, 1..3=Client, $ff=scanning
NET_NUM_PL     equ V+$316       ; byte: 1..4 players in lobby/game
NET_RX_SRC     equ V+$317       ; byte: incoming packet SRC_NODE
NET_MIDI_ON    equ V+$318       ; byte: $ff once MIDI ACIA + $118 ISR active
NET_HOST_SEEN  equ V+$319       ; byte: $ff when Host beacon heard on ring
IS_030         equ V+$31a       ; byte: $ff if 68010+ (_longframe != 0)
NET_OLD_V118   equ V+$31c       ; long: saved original $118.w IKBD handler
CUSTOM_ACTIVE  equ V+$320       ; 160 B: active CUSTOM.MLM island record ($320..$3bf)
NET_CL_NONCE   equ V+$3c0       ; 6 B: 3 words for joined Client 1..3 nonces
NET_XPORT      equ V+$3d0       ; byte: 0=MIDI Ring, 1=RS-232 19200
SND_RATE_25K   equ V+$3d1       ; byte: $ff=25kHz stereo
NET_RS_ON      equ V+$3d2       ; byte: $ff once MFP USART active
CACHE_CAP      equ V+$3d4       ; long: $22000 (136 KB) or $10000 (64 KB on 1 MB HD)
EXT_ADDR       equ $0a2000

        org     $0d0000

        ; Jump table at $0d0000
        bra.w   res_launch      ; $0d0000: a0 = mlm_buf -> copy to $4000, patch, jmp $4000
        bra.w   hd_disp         ; $0d0004: unused (keep $0d0008 aligned!)
        bra.w   hd_disp         ; $0d0008: replaces $007e7a (d0 = cmd $00..$24)
        bra.w   hd_strm_hook    ; $0d000c: replaces $0078f2 (streaming chunk read)
        bra.w   blit_53bc       ; $0d0010: replaces $0053bc (unmasked 4-plane copy)
        bra.w   blit_4d60       ; $0d0014: replaces $004d60 (masked <=16px sprite)
        bra.w   pal_fade_ste    ; $0d0018: replaces $0047d6 (12-bit STE fade)
        bra.w   pal_copy_ste    ; $0d001c: replaces $004748 (12-bit STE copy)
        bra.w   pal_white_ste   ; $0d0020: replaces $0048ec (12-bit STE white fade)
        bra.w   latch_mouse     ; $0d0024: replaces $00607a (atomic mouse latch)
        bra.w   key_hook        ; $0d0028: replaces $00411e (keyboard hotkeys)
        bra.w   hd_disp         ; $0d002c: unused (kept aligned)
        bra.w   ai_init_island  ; $0d0030: replaces $01a136 (AI speed & personalities)
        bra.w   ai_attack_chance ; $0d0034: replaces $00cf1a (anti-turtling attack roll)
        bra.w   ai_attack_gate  ; $0d0038: replaces $00cfa0 (anti-drip-feed gate)
        bra.w   ai_betray_chance ; $0d003c: replaces $00c9ae (underdog betrayal)
        bra.w   ai_offer_chance ; $0d0040: replaces $00c9dc (underdog alliance)
        bra.w   setup_screen    ; $0d0044: replaces $019b84 (Game Setup screen)
        bra.w   start_island_hook ; $0d0048: replaces $0183f4 (Skirmish/Custom Pack)
        bra.w   net_poll_tick   ; $0d004c: replaces $00662e (2P MIDI poll + chat)
        bra.w   net_is_human_sec ; $0d0050: replaces $00c0d8 (2P sector AI skip)
        bra.w   net_dip_check   ; $0d0054: replaces $00c9a0 (2P diplomacy AI skip)
        bra.w   net_dt_check    ; $0d0058: replaces $00f012 (2P dt human skip)
        bra.w   net_fix_gods    ; $0d005c: replaces $0189ee (2P active gods bitmask)
        bra.w   net_place_turn  ; $0d0060: replaces $019d2a (2P placement turn)
        bra.w   net_cmd_bldg    ; $0d0064: UI hook $00f29a
        bra.w   net_cmd_mine    ; $0d0068: UI hook $00f306
        bra.w   net_cmd_res     ; $0d006c: UI hook $00f34e
        bra.w   net_cmd_manuf   ; $0d0070: UI hook $00f3d6
        bra.w   net_cmd_remdef  ; $0d0074: UI hook $011542
        bra.w   net_cmd_adddef  ; $0d0078: UI hook $011cdc
        bra.w   net_cmd_repair  ; $0d007c: UI hook $011c84
        bra.w   net_cmd_trash   ; $0d0080: UI hook $00924e
        bra.w   net_cmd_evac    ; $0d0084: UI hook $01120c
        bra.w   net_cmd_deploy  ; $0d0088: UI hook $015788 ($01192e)
        bra.w   net_cmd_move    ; $0d008c: UI hook $00e8ac ($01192e)
        bra.w   net_cmd_retarmy ; $0d0090: UI hook $00e81e ($0118c8)
        bra.w   net_place_send  ; $0d0094: UI hook $019e2c ($018cb6)
        bra.w   net_evac_ai     ; $0d0098: replaces $011698 (2P evac AI skip)
        bra.w   mode_or_select  ; $0d009c: replaces $0191d8 (1P/2P mode select + TAKEN)
        bra.w   net_win_epoch   ; $0d00a0: replaces $01976e (2P win -> next epoch)
        bra.w   net_win_island  ; $0d00a4: replaces $01979e (2P win -> next island)
        bra.w   net_lose_next   ; $0d00a8: replaces $01992a / $019a50 (2P lose -> next)
        bra.w   net_state1_hook ; $0d00ac: replaces $0191ee (state 1 PKT_NEXT check)
        bra.w   net_state2_hook ; $0d00b0: replaces $019204 (state 2 PKT_NEXT check)
        bra.w   net_play_island ; $0d00b4: replaces $0165c6 (PLAY ISLAND -> PKT_PLAY)
        bra.w   net_state7_hook ; $0d00b8: replaces $019246 (state 7 immediate pull)
        bra.w   net_state5_hook ; $0d00bc: replaces $01925c (state 5 immediate pull)
        bra.w   net_state6_hook ; $0d00c0: replaces $019230 (state 6 PKT_SKIP pull)
        bra.w   net_ai_place_send ; $0d00c4: replaces $019dcc (Host AI PKT_PLACE)
        bra.w   net_cmd_ai_ret  ; $0d00c8: replaces $00d47a (Host AI retarmy)
        bra.w   net_ally_make   ; $0d00cc: replaces $00692c (sync alliance make)
        bra.w   net_ally_break  ; $0d00d0: replaces $00698e (sync alliance break)
        bra.w   net_ally_eval   ; $0d00d4: replaces $00cb1a (human-to-human alliance offer)
        bra.w   net_ally_decline ; $0d00d8: replaces $00cc16 (sync human alliance decline)
        bra.w   net_army_ai     ; $0d00dc: replaces $00d0e6 (2P field-army AI skip)
        bra.w   net_combat_tick ; $0d00e0: replaces $00f068 (Host-only combat + live sync)
        bra.w   net_build_tower ; $0d00e4: replaces $00f606 (Host-only tower build/capture)
        bra.w   net_elim_hook   ; $0d00e8: replaces $00ee20 (Host-only elim & win/lose check)
        bra.w   net_god_elim    ; $0d00ec: replaces $00ee54 (Host broadcasts PKT_ELIM)
        bra.w   midi_tx_pkt     ; $0d00f0: for mlm_chat.s
        bra.w   plot_px         ; $0d00f4: for mlm_chat.s
        bra.w   draw_str_c      ; $0d00f8: for mlm_chat.s

; ---- $0d0000: copy MLM (a0) to $004000, patch, and launch ----
; Runs from $0d0000 so it never gets overwritten by the copy to $004000..$026c6c.
res_launch:
        move.w  #$2700,sr
        lea     STKTOP.l,a7
        clr.b   CUSTOM_LOADED.l
        lea     $004000.w,a1
        move.w  #(142444/4)-1,d2
.cmlm:  move.l  (a0)+,(a1)+
        dbra    d2,.cmlm

        ; 1. $007e7a: jmp $0d0008.l
        move.w  #$4ef9,$007e7a.w
        move.l  #$000d0008,$007e7c.w

        ; 2. $0078f2: jmp $0d000c.l
        move.w  #$4ef9,$0078f2.w
        move.l  #$000d000c,$0078f4.w

        ; 3. $007666: cap $080000 cache (136 KB normally, 64 KB on 1 MB HD w/ ADPCM LRU)
        move.l  CACHE_CAP.l,$007668.w

        ; 4. $006ce0: bypass Copylock -> addq.w #1, $6d4c.w; rts
        move.w  #$5278,$006ce0.w
        move.w  #$6d4c,$006ce2.w
        move.w  #$4e75,$006ce4.w

        ; 5. STE DMA Audio hooks ($0ce800)
        ;    VBL $00597e: jsr $0ce804.l; bra.w $0059b8
        move.w  #$4eb9,$00597e.w
        move.l  #$000ce804,$005980.w
        move.w  #$6000,$005984.w
        move.w  #$0032,$005986.w

        ;    SFX $00b43a: jmp $0ce808.l
        move.w  #$4ef9,$00b43a.l
        move.l  #$000ce808,$00b43c.l

        ;    Speech $009c8a: jmp $0ce80c.l
        move.w  #$4ef9,$009c8a.l
        move.l  #$000ce80c,$009c8c.l

        ;    Skip unsigned YM2149 anti-click ramps around .SPL files ($00b77a / $00b7a0)
        move.w  #$600c,$00b77a.l        ; bra.s $00b788
        move.w  #$6012,$00b7a0.l        ; bra.s $00b7b4

        ;    Route .SPL loader ($00b794) directly to hd_disp ($007e7a)
        move.w  #$7e7a,$00b796.l

        ;    Intro Amiga WARINTRO.MOD hooks ($01a5e0 / $01a6fa)
        move.w  #$4ef9,$01a5e0.l
        move.l  #EXT_ADDR+$0c,$01a5e2.l
        move.w  #$4ef9,$01a6fa.l
        move.l  #EXT_ADDR+$10,$01a6fc.l

        ;    Shift+Click +-10 men allocation ($016bea)
        move.w  #$4eb9,$016bea.l
        move.l  #EXT_ADDR+$04,$016bec.l
        move.l  #$60084e71,$016bf0.l    ; bra.s $016bfa; nop
        move.l  #$4e714e71,$016bf4.l
        move.w  #$4e71,$016bf8.l

        ;    Bypass YM2149 music fade-out ($009bce) which spins on bypassed VBL $9bc8
        move.w  #$4e75,$009bce.l        ; rts

        ; 6. Unlock OPTIONS toggles (NOP out mutual-exclusion clr.w instructions)
        lea     $00b022.l,a0
        moveq   #5,d0
.n1:    move.w  #$4e71,(a0)+
        dbra    d0,.n1
        lea     $00b044.l,a0
        moveq   #5,d0
.n2:    move.w  #$4e71,(a0)+
        dbra    d0,.n2
        lea     $00b066.l,a0
        moveq   #5,d0
.n3:    move.w  #$4e71,(a0)+
        dbra    d0,.n3

        ; 7. Default SPEECH ($af80), MUSIC ($af7c), SFX ($af7e) all ON
        move.w  #1,$00af7c.l
        move.w  #1,$00af7e.l
        move.w  #1,$00af80.l
        move.w  #1,$01b206.l
        move.w  #1,$01b20e.l
        move.w  #1,$01b216.l

        ; 8. Start STE DMA audio loop ($0ce800)
        jsr     $0ce800.l

        ; 9. Install STE Blitter hooks if Blitter hardware is present
        tst.b   HAS_BLIT.l
        beq.s   .no_blit_hooks
        move.w  #$4ef9,$0053bc.w
        move.l  #$000d0010,$0053be.w
        move.w  #$4ef9,$004d60.w
        move.l  #$000d0014,$004d62.w
        move.w  #$4ef9,$004e6a.w
        move.l  #EXT_ADDR,$004e6c.w
.no_blit_hooks:

        ; 10. Amiga 12-bit STE/Falcon palettes
        tst.b   HAS_STE_PAL.l
        beq.s   .no_ste_pal
        move.w  #$5489,$00447c.w        ; addq.l #2,a1 (keep linear 12-bit $0RGB)
        move.w  #$4e71,$00447e.w
        move.w  #$4e71,$004480.w
        move.w  #$000f,$0047bc.w        ; 4-bit G/B masks in fade helper
        move.w  #$000f,$0047cc.w
        move.w  #$4ef9,$0047d6.w        ; jmp pal_fade_ste
        move.l  #$000d0018,$0047d8.w
        move.w  #$4ef9,$004748.w        ; jmp pal_copy_ste
        move.l  #$000d001c,$00474a.w
        move.w  #$0fff,$004884.w        ; 12-bit white flash
        move.w  #$000f,$0048ce.w        ; 4-bit G/B masks in white fade
        move.w  #$000f,$0048e2.w
        move.w  #$4eb9,$0048ec.w        ; jsr pal_white_ste
        move.l  #$000d0020,$0048ee.w
.no_ste_pal:

        ; 11. Atomic IKBD mouse click latch, keyboard hotkeys, and AI Difficulty screen
        clr.b   IN_DIFF.l
        move.w  #$4eb9,$00607a.w
        move.l  #$000d0024,$00607c.w
        move.w  #$6016,$006080.w        ; bra.s $006098
        move.w  #$4ef9,$00411e.w
        move.l  #$000d0028,$004120.w
        move.w  #$4eb9,$019b84.l        ; jsr setup_screen before $01927a
        move.l  #$000d0044,$019b86.l

        ; 12. Phase 4 AI enhancements
        move.w  #$4eb9,$01a136.l        ; jsr ai_init_island
        move.l  #$000d0030,$01a138.l
        move.w  #$6006,$01a13c.l        ; bra.s $01a144
        move.w  #$4eb9,$00cf1a.l        ; jsr ai_attack_chance
        move.l  #$000d0034,$00cf1c.l
        move.w  #$6004,$00cf20.l        ; bra.s $00cf26
        move.w  #$4ef9,$00cfa0.l        ; jmp ai_attack_gate
        move.l  #$000d0038,$00cfa2.l
        move.w  #$4eb9,$00c9ae.l        ; jsr ai_betray_chance
        move.l  #$000d003c,$00c9b0.l
        move.w  #$6004,$00c9b4.l        ; bra.s $00c9ba
        move.w  #$4eb9,$00c9dc.l        ; jsr ai_offer_chance
        move.l  #$000d0040,$00c9de.l
        move.w  #$6004,$00c9e2.l        ; bra.s $00c9e8

        ; 13. Phase 5 Skirmish & Custom Island Pack
        move.w  #$4eb9,$0183f4.l        ; jsr start_island_hook
        move.l  #$000d0048,$0183f6.l
        move.w  #$4e71,$0183fa.l        ; nop

        ; 14. Phase 6 2P MIDI Lockstep & Chat
        move.w  #$4eb9,$00662e.w        ; jsr net_poll_tick
        move.l  #$000d004c,$006630.w
        move.w  #$4eb9,$00478a.w        ; jsr chat_pre_flip (off-screen back buffer)
        move.l  #$000cf714,$00478c.w
        move.w  #$4e71,$004790.w        ; nop
        move.w  #$4e71,$004792.w        ; nop
        move.w  #$4eb9,$005c1e.w        ; jsr chat_ikbd_isr (chat key FIFO)
        move.l  #$000cf718,$005c20.w
        move.w  #$4e71,$005c24.w        ; nop
        move.w  #$4eb9,$00c0d8.l        ; jsr net_is_human_sec
        move.l  #$000d0050,$00c0da.l
        move.w  #$4e71,$00c0de.l        ; nop
        move.w  #$4ef9,$00c9a0.l        ; jmp net_dip_check
        move.l  #$000d0054,$00c9a2.l
        move.w  #$4ef9,$00f012.l        ; jmp net_dt_check
        move.l  #$000d0058,$00f014.l
        move.w  #$4eb9,$0189ee.l        ; jsr net_fix_gods
        move.l  #$000d005c,$0189f0.l
        move.w  #$4ef9,$019d2a.l        ; jmp net_place_turn
        move.l  #$000d0060,$019d2c.l
        move.w  #$4e71,$019d30.l        ; nop
        move.w  #$4eb9,$019e2c.l        ; jsr net_place_send
        move.l  #$000d0094,$019e2e.l
        move.w  #$4ef9,$011698.l        ; jmp net_evac_ai
        move.l  #$000d0098,$01169a.l
        move.w  #$4e71,$01169e.l        ; nop
        ; 2P UI command hooks
        move.l  #$000d0064,$0132e8.l    ; net_cmd_bldg
        move.l  #$000d0064,$013578.l
        move.l  #$000d0064,$013776.l
        move.l  #$000d0064,$013a90.l
        move.l  #$000d0068,$012ff4.l    ; net_cmd_mine
        move.l  #$000d0068,$013d1e.l
        move.l  #$000d006c,$013690.l    ; net_cmd_res
        move.l  #$000d006c,$014142.l
        move.l  #$000d006c,$0141cc.l
        move.l  #$000d0070,$01342e.l    ; net_cmd_manuf
        move.l  #$000d0070,$0144bc.l
        move.l  #$000d0070,$01451c.l
        move.l  #$000d0070,$0145d4.l
        move.l  #$000d0074,$01293c.l    ; net_cmd_remdef
        move.l  #$000d0074,$01503a.l
        move.l  #$000d0078,$015040.l    ; net_cmd_adddef
        move.l  #$000d007c,$014b28.l    ; net_cmd_repair
        move.l  #$000d0080,$015df4.l    ; net_cmd_trash
        move.l  #$000d0084,$0149bc.l    ; net_cmd_evac
        move.l  #$000d0088,$01578a.l    ; net_cmd_deploy
        move.l  #$000d008c,$00e8ae.l    ; net_cmd_move
        move.l  #$000d0090,$00e820.l    ; net_cmd_retarmy
        move.l  #$000d009c,$0191da.l    ; mode_or_select ($0191d8: jsr $019aa6.l)
        move.l  #$000d00a0,$019770.l    ; net_win_epoch ($01976e: jsr $018828.l)
        move.l  #$000d00a4,$0197a0.l    ; net_win_island ($01979e: jsr $0188b0.l)
        move.l  #$000d00a8,$01992c.l    ; net_lose_next ($01992a: jsr $0188b0.l)
        move.l  #$000d00a8,$019a52.l    ; net_lose_next ($019a50: jsr $0188b0.l)
        move.l  #$000d00ac,$0191f0.l    ; net_state1_hook ($0191ee: jsr $019ed2.l)
        move.l  #$000d00b0,$019206.l    ; net_state2_hook ($019204: jsr $019be8.l)
        move.l  #$000d00b4,$0165c8.l    ; net_play_island ($0165c6: jsr $019b9a.l)
        move.l  #$000d00b8,$019248.l    ; net_state7_hook ($019246: jsr $0197de.l)
        move.l  #$000d00bc,$01925e.l    ; net_state5_hook ($01925c: jsr $019964.l)
        move.l  #$000d00c0,$019232.l    ; net_state6_hook ($019230: jsr $019382.l)
        move.l  #$000d00c4,$019dce.l    ; net_ai_place_send ($019dcc: jsr $018cb6.l)
        move.l  #$000d00c8,$00d47c.l    ; net_cmd_ai_ret ($00d47a: jsr $0118c8.l)
        ; Host AI State 4 action hooks -> PKT_CMD
        move.l  #$000d0064,$00d866.l    ; net_cmd_bldg
        move.l  #$000d0064,$00da02.l
        move.l  #$000d0064,$00dbe8.l
        move.l  #$000d0068,$00dc20.l    ; net_cmd_mine
        move.l  #$000d006c,$00dabc.l    ; net_cmd_res
        move.l  #$000d0070,$00d928.l    ; net_cmd_manuf
        move.l  #$000d0074,$00d5dc.l    ; net_cmd_remdef
        move.l  #$000d0078,$00d5e2.l    ; net_cmd_adddef
        move.l  #$000d007c,$00d6bc.l    ; net_cmd_repair
        move.l  #$000d0080,$00d76c.l    ; net_cmd_trash
        move.l  #$000d0084,$0116ce.l    ; net_cmd_evac
        move.l  #$000d0088,$00ce52.l    ; net_cmd_deploy
        move.l  #$000d0088,$00cf00.l
        move.l  #$000d0088,$00d05c.l
        move.l  #$000d008c,$00d2e8.l    ; net_cmd_move
        move.w  #$4ef9,$00692c.w        ; jmp net_ally_make
        move.l  #$000d00cc,$00692e.w
        move.w  #$4ef9,$00698e.w        ; jmp net_ally_break
        move.l  #$000d00d0,$006990.w
        move.w  #$4ef9,$00cb1a.l        ; jmp net_ally_eval
        move.l  #$000d00d4,$00cb1c.l
        move.w  #$4e71,$00cb20.l        ; nop
        move.w  #$4ef9,$00cc16.l        ; jmp net_ally_decline
        move.l  #$000d00d8,$00cc18.l
        move.w  #$4ef9,$00d0e6.l        ; jmp net_army_ai
        move.l  #$000d00dc,$00d0e8.l
        move.w  #$4e71,$00d0ec.l        ; nop
        move.l  #$000d00e0,$00f06a.l    ; net_combat_tick ($00f068: jsr $010774.l)
        move.l  #$000d00e4,$00f608.l    ; net_build_tower ($00f606: jsr $010e6e.l)
        move.w  #$4ef9,$00ee20.l        ; jmp net_elim_hook
        move.l  #$000d00e8,$00ee22.l
        move.w  #$4ef9,$00ee54.l        ; jmp net_god_elim
        move.l  #$000d00ec,$00ee56.l

        move.l  #$4e714e71,$005f54.l    ; bypass 60 Hz hang ($40c8 == 0 on TOS 2.06 US / Falcon VGA)
        tst.b   IS_030.l
        bne.s   .rl_f
        move.b  #$02,$ffff820a.w        ; 50 Hz PAL on ST/STE/Mega STE
.rl_f:
        bsr.w   cflush
        jmp     $004000.w

; Cookie-free 68020/030 I+D cache flush (safe on 68000 via temporary $10/$2c traps)
cflush:
        movem.l d0/a0-a3,-(a7)
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        move.l  $10.w,a0
        move.l  $2c.w,a1
        movea.l a7,a2
        lea     .cf_dn(pc),a3
        move.l  a3,$10.w
        move.l  a3,$2c.w
        dc.w    $4e7a,$0002             ; movec cacr,d0
        ori.w   #$0808,d0               ; CI | CD (flush 68020/030 I+D caches)
        dc.w    $4e7b,$0002             ; movec d0,cacr
.cf_dn: movea.l a2,a7
        move.l  a0,$10.w
        move.l  a1,$2c.w
        move.w  (a7)+,sr
        movem.l (a7)+,d0/a0-a3
        rts

; ---- $0d000c: replaces $0078f2 (streaming chunk read) ----
hd_strm_hook:
        move.w  #$ffff,$40e2.w  ; match $00636e (freeze cursor timeout)
        bra.w   cmd_read_chunk

; ---- $0d0008: replaces $007e7a ----
; d0.w = command ($00, $04, $08, $0c, $10, $14, $18, $1c, $20, $24)
; Returns Z=1 (d0=0) on success, Z=0 (d0!=0) on error.
hd_disp:
        cmpi.w  #$08,d0
        beq.w   cmd_read
        cmpi.w  #$18,d0
        beq.w   cmd_open_size
        cmpi.w  #$1c,d0
        beq.w   cmd_read_chunk
        cmpi.w  #$20,d0
        beq.w   cmd_close
        cmpi.w  #$0c,d0
        beq.w   cmd_write
        cmpi.w  #$14,d0
        beq.w   cmd_delete
        cmpi.w  #$00,d0
        beq.w   cmd_init
        clr.w   d0              ; $04, $10, $24 -> ok (Z=1)
        rts

cmd_init:
        cmpa.l  #$ffffffff,a0
        beq.s   .ok
        move.l  a0,$87e8.l
.ok:    clr.w   d0
        rts

; ---- Build full path PATHBUF = HDBASE + filename (a0) ----
mk_path:
        cmpi.b  #':',1(a0)
        beq.s   .mp_raw
        lea     HDBASE.l,a2
        lea     PATHBUF.l,a3
.h:     move.b  (a2)+,(a3)+
        bne.s   .h
        subq.l  #1,a3
.f:     move.b  (a0)+,(a3)+
        bne.s   .f
        rts
.mp_raw:
        lea     PATHBUF.l,a3
        bra.s   .f

; ---- Look up filename (a0) in preloaded AMIGASPL.BIN ----
; Preserves a0, a1, d1. Clobbers d0, d2, d7, a2-a5.
; Returns Z=1 with a2 = SPL_BASE and a3 = entry ptr on hit; Z=0 on miss.
spl_find:
        move.l  SPL_BASE.l,d0
        beq.s   .miss
        movea.l d0,a2
        cmpi.l  #'ASPL',(a2)
        bne.s   .miss
        move.w  4(a2),d7
        beq.s   .miss
        subq.w  #1,d7
        lea     8(a2),a3
.scan:  movea.l a0,a4
        movea.l a3,a5
        moveq   #11,d2
.cmp:   move.b  (a4)+,d0
        cmpi.b  #'a',d0
        blo.s   .nc
        cmpi.b  #'z',d0
        bhi.s   .nc
        subi.b  #$20,d0
.nc:    cmp.b   (a5)+,d0
        bne.s   .next
        tst.b   d0
        beq.s   .hit
        dbra    d2,.cmp
        tst.b   (a4)
        beq.s   .hit
.next:  lea     20(a3),a3
        dbra    d7,.scan
.miss:  andi.b  #$fb,ccr                ; Z=0
        rts
.hit:   ori.b   #$04,ccr                ; Z=1
        rts

; ---- cmd $18: open file for streaming and return size in d1 (and $8788) ----
cmd_open_size:
        movem.l d2-d7/a0-a6,-(a7)
        tst.w   STRM_H.l
        bpl.s   .no_spl_open
        bsr.s   spl_find
        bne.s   .adp_open_chk
        move.l  16(a3),d1               ; entry.size
        move.l  d1,$8788.l
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0                      ; Z=1
        rts
.adp_open_chk:
        tst.l   SPL_BASE.l
        bne.s   .no_spl_open
        suba.l  a1,a1
        jsr     EXT_ADDR+$18            ; ext_adp_read (size query)
        bmi.w   adp_nope
        bne.s   .no_spl_open
        move.l  d1,$8788.l
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0
        rts

.no_spl_open:
        move.w  sr,SAV_SR.l
        ori.w   #$0700,sr
        bsr.w   mk_path
        bsr.w   tos_in

        move.w  STRM_H.l,d0
        bmi.s   .no_old
        move.w  d0,-(a7)        ; Fclose(old)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
        move.w  #-1,STRM_H.l

.no_old:
        clr.w   -(a7)           ; Fopen(PATHBUF, 0)
        pea     PATHBUF.l
        move.w  #$3d,-(a7)
        trap    #1
        addq.l  #8,a7
        tst.l   d0
        bmi.s   .err
        move.w  d0,STRM_H.l
        move.w  d0,d6

        move.w  #2,-(a7)        ; Fseek(0, handle, SEEK_END)
        move.w  d6,-(a7)
        clr.l   -(a7)
        move.w  #$42,-(a7)
        trap    #1
        lea     10(a7),a7
        move.l  d0,d5           ; size

        clr.w   -(a7)           ; Fseek(0, handle, SEEK_SET)
        move.w  d6,-(a7)
        clr.l   -(a7)
        move.w  #$42,-(a7)
        trap    #1
        lea     10(a7),a7

        bsr.w   tos_out
        move.l  d5,d1
        move.l  d5,$8788.l
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0              ; Z=1
        rts

.err:   bsr.w   tos_out
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        moveq   #-1,d0          ; Z=0
        rts

; ---- cmd $1c: read next 16 KB chunk into STRM_BUF -> a4=STRM_BUF, d7=len-1 ----
; Preserves d0-d6/a0-a3/a5-a6 (caller $0042b8 uses d0 as dbra counter).
cmd_read_chunk:
        movem.l d0-d6/a0-a3/a5-a6,-(a7)
        move.w  sr,SAV_SR.l
        ori.w   #$0700,sr
        move.w  STRM_H.l,d6
        bmi.s   .err

        bsr.w   tos_in
        pea     STRM_BUF.l
        move.l  #STRM_SZ,-(a7)
        move.w  d6,-(a7)
        move.w  #$3f,-(a7)      ; Fread
        trap    #1
        lea     12(a7),a7
        move.l  d0,d5
        bsr.w   tos_out

        tst.l   d5
        ble.s   .err
        lea     STRM_BUF.l,a4
        move.w  d5,d7
        subq.w  #1,d7
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d0-d6/a0-a3/a5-a6
        ori.b   #$04,ccr        ; Z=1 (success)
        rts

.err:   move.w  SAV_SR.l,sr
        movem.l (a7)+,d0-d6/a0-a3/a5-a6
        andi.b  #$fb,ccr        ; Z=0 (EOF/error)
        rts

; ---- cmd $20: close streaming handle ----
cmd_close:
        movem.l d1-d7/a0-a6,-(a7)
        move.w  sr,SAV_SR.l
        ori.w   #$0700,sr
        move.w  STRM_H.l,d6
        bmi.s   .done
        bsr.w   tos_in
        move.w  d6,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
        move.w  #-1,STRM_H.l
        bsr.w   tos_out
.done:  move.w  SAV_SR.l,sr
        movem.l (a7)+,d1-d7/a0-a6
        clr.w   d0
        rts

; ---- cmd $08: read whole file (a0=name, a1=dest, d1=max bytes or -1) ----
; Returns d0=0 (Z=1), d1=bytes read. Uses STRM_BUF if dest < RHI so TOS low RAM is never overwritten.
cmd_read:
        movem.l d2-d7/a0-a6,-(a7)

        ; Fast RAM path for preloaded .SPL speech files (no tos_in / no DMA pause)
        bsr.w   spl_find
        beq.s   .spl_hit
        tst.l   SPL_BASE.l
        bne.s   .no_spl_cache
        jsr     EXT_ADDR+$18            ; 1 MB ADPCM LRU cache hit?
        bmi.w   adp_nope
        bne.s   .no_spl_cache
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0
        rts

.spl_hit:
        move.l  16(a3),d5               ; entry.size
        cmp.l   d1,d5                   ; min(size, max_bytes)
        bls.s   .spl_sz
        move.l  d1,d5
.spl_sz:
        movea.l 12(a3),a4
        adda.l  a2,a4                   ; src = SPL_BASE + entry.offset
        movea.l a1,a5                   ; dest
        move.l  d5,d0
        lsr.l   #2,d0
        beq.s   .spl_b
        subq.w  #1,d0
.spl_cp4:
        move.l  (a4)+,(a5)+
        dbra    d0,.spl_cp4
.spl_b: move.w  d5,d0
        andi.w  #3,d0
        beq.s   .spl_done
        subq.w  #1,d0
.spl_cp1:
        move.b  (a4)+,(a5)+
        dbra    d0,.spl_cp1
.spl_done:
        move.l  d5,d1
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0                      ; Z=1
        rts

.no_spl_cache:
        move.l  a0,adp_name_sav
        move.w  sr,SAV_SR.l
        ori.w   #$0700,sr
        movea.l a1,a5           ; dest
        movea.l a1,a4           ; orig dest for post-load patch
        move.l  d1,d4           ; max bytes
        bsr.w   mk_path
        bsr.w   tos_in

        clr.w   -(a7)
        pea     PATHBUF.l
        move.w  #$3d,-(a7)      ; Fopen
        trap    #1
        addq.l  #8,a7
        tst.l   d0
        bmi.w   .err_tos
        move.w  d0,d6           ; handle

        move.w  #2,-(a7)        ; Fseek end
        move.w  d6,-(a7)
        clr.l   -(a7)
        move.w  #$42,-(a7)
        trap    #1
        lea     10(a7),a7
        move.l  d0,d5           ; file size

        clr.w   -(a7)           ; Fseek start
        move.w  d6,-(a7)
        clr.l   -(a7)
        move.w  #$42,-(a7)
        trap    #1
        lea     10(a7),a7

        cmp.l   d4,d5           ; min(file_size, max_bytes) (unsigned)
        bls.s   .sz_ok
        move.l  d4,d5
.sz_ok:
        cmpa.l  RHI.l,a5        ; dest completely above R?
        blo.s   .chunked

        move.l  a5,-(a7)        ; direct Fread into dest
        move.l  d5,-(a7)
        move.w  d6,-(a7)
        move.w  #$3f,-(a7)
        trap    #1
        lea     12(a7),a7
        move.l  d0,d5

        move.w  d6,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
        bsr.w   tos_out
        bra.s   .ok

.chunked:
        moveq   #0,d3           ; total read
.cloop: move.l  d5,d2
        sub.l   d3,d2
        beq.s   .cdone
        cmpi.l  #4096,d2
        bls.s   .cgo
        move.l  #4096,d2
.cgo:   pea     STRM_BUF.l
        move.l  d2,-(a7)
        move.w  d6,-(a7)
        move.w  #$3f,-(a7)
        trap    #1
        lea     12(a7),a7
        tst.l   d0
        ble.s   .cdone
        move.l  d0,d7           ; bytes read this chunk
        bsr.w   tos_out
        lea     STRM_BUF.l,a0
        move.l  d7,d0
        subq.l  #1,d0
.cp:    move.b  (a0)+,(a5)+
        dbra    d0,.cp
        add.l   d7,d3
        bsr.w   tos_in
        bra.s   .cloop

.cdone: move.w  d6,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
        bsr.w   tos_out
        move.l  d3,d5

.ok:    tst.b   IS_030.l
        beq.s   .ok_dn
        cmpi.l  #$893a,d5
        blo.s   .ok_dn
        adda.l  #$8936,a4
        cmpi.l  #$0dc90000,(a4)
        bne.s   .ok_dn
        move.l  #$0d890000,(a4)         ; movep.w d6,0(a1): avoid unmapped $ffff8804/6 on Falcon
        bsr.w   cflush
.ok_dn: tst.l   SPL_BASE.l
        bne.s   .no_adp_st
        movem.l a0-a1/d0,-(a7)
        movea.l a4,a0
        move.l  d5,d0
        movea.l adp_name_sav(pc),a1
        jsr     EXT_ADDR+$1c            ; ext_adp_store (.SPL only)
        movem.l (a7)+,a0-a1/d0
.no_adp_st:
        move.l  d5,d1
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0              ; Z=1
        rts

.err_tos:
        bsr.w   tos_out
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        moveq   #-1,d0          ; Z=0
        rts
adp_nope:
        movem.l (a7)+,d2-d7/a0-a6
        moveq   #-1,d0          ; Z=0 (floppy missing .SPL: skip FDC seek)
        rts
adp_name_sav: dc.l 0

; ---- cmd $0c: write file (a0=name, a1=src, d1=len) ----
cmd_write:
        movem.l d2-d7/a0-a6,-(a7)
        move.w  sr,SAV_SR.l
        ori.w   #$0700,sr
        movea.l a1,a5
        move.l  d1,d5
        bsr.w   mk_path
        bsr.w   tos_in

        clr.w   -(a7)
        pea     PATHBUF.l
        move.w  #$3c,-(a7)      ; Fcreate
        trap    #1
        addq.l  #8,a7
        tst.l   d0
        bmi.s   .werr
        move.w  d0,d6

        moveq   #0,d3
.wloop: move.l  d5,d4
        sub.l   d3,d4
        ble.s   .wdone
        cmpi.l  #4096,d4
        bls.s   .wgo
        move.l  #4096,d4
.wgo:   bsr.w   tos_out
        lea     STRM_BUF.l,a0
        move.l  d4,d0
        subq.l  #1,d0
.wcp:   move.b  (a5)+,(a0)+
        dbra    d0,.wcp
        bsr.w   tos_in
        pea     STRM_BUF.l
        move.l  d4,-(a7)
        move.w  d6,-(a7)
        move.w  #$40,-(a7)      ; Fwrite
        trap    #1
        lea     12(a7),a7
        add.l   d4,d3
        bra.s   .wloop

.wdone: move.w  d6,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
        bsr.w   tos_out
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0
        rts

.werr:  bsr.w   tos_out
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        moveq   #-1,d0
        rts

; ---- cmd $14: delete file (a0=name) ----
cmd_delete:
        movem.l d2-d7/a0-a6,-(a7)
        move.w  sr,SAV_SR.l
        ori.w   #$0700,sr
        bsr.w   mk_path
        bsr.w   tos_in
        pea     PATHBUF.l
        move.w  #$41,-(a7)      ; Fdelete
        trap    #1
        addq.l  #6,a7
        bsr.w   tos_out
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0
        rts

; ---- TOS low-RAM swap (from powermonger/patches/hd_core.s) ----
tos_in:
        move.l  (a7)+,a6
        move.l  a7,GSP.l
        lea     STKTOP.l,a7
        bsr.w   drain
        tst.b   $ffff8901.w
        bne.s   .stop_dma
        tst.b   SAV_DMA.l
        beq.s   .no_dma
.stop_dma:
        move.b  #15,SAV_DMA.l           ; debounce: 15 VBLs (300ms) across multi-chunk .MLM loads
        clr.b   $ffff8901.w
.no_dma:
        lea     MFP.l,a0
        lea     SMFP.l,a1
        move.b  9(a0),(a1)+     ; IERB
        move.b  $13(a0),(a1)+   ; IMRA
        move.b  $15(a0),(a1)+   ; IMRB
        move.b  $1d(a0),(a1)+   ; TCDCR
        move.b  7(a0),(a1)+     ; IERA
        clr.b   (a1)
        clr.b   $13(a0)
        move.b  #$40,$15(a0)
        lea     hd_acia(pc),a2
        tst.b   NET_MIDI_ON.l
        beq.s   .ti_nm
        move.b  #$15,$fffffc04.w        ; disable MIDI ACIA RX IRQ during GEMDOS
.ti_nm: tst.b   NET_RS_ON.l
        beq.s   .ti_nr
        jsr     EXT_ADDR+$28            ; ext_rs232_suspend
.ti_nr:
        move.l  $118.w,GV118.l
        move.l  a2,$118.w
        movea.l SBASEP.l,a1
        move.l  $110(a1),TV118.l
        move.l  a2,$110(a1)
        move.b  #$bf,$d(a0)
        move.w  #$2500,sr
        bsr.w   xchg
        move.w  #$2700,sr
        lea     MFP.l,a0
        move.b  SMFP+3.l,d0
        move.b  d0,d1
        andi.b  #$70,d1
        cmpi.b  #$50,d1
        beq.s   .tc
        move.b  #192,$23(a0)
        andi.b  #$0f,d0
        ori.b   #$50,d0
        move.b  d0,$1d(a0)
        st      SMFP+5.l
.tc:    bset    #5,9(a0)
        move.b  #$df,$11(a0)
        move.b  #$60,$15(a0)
        move.w  #$2300,sr
        jmp     (a6)

tos_out:
        move.l  (a7)+,a6
        move.w  #$2500,sr
        lea     MFP.l,a0
        move.b  #$40,$15(a0)
        bsr.w   xchg
        move.w  #$2700,sr
        move.l  GV118.l,$118.w
        tst.b   NET_MIDI_ON.l
        beq.s   .to_nm
.to_md: btst    #0,$fffffc04.w
        beq.s   .to_mr
        move.b  $fffffc06.w,d0
        bra.s   .to_md
.to_mr: move.b  #$95,$fffffc04.w        ; re-enable MIDI ACIA RX IRQ
.to_nm:
        movea.l SBASEP.l,a1
        move.l  TV118.l,$110(a1)
        bsr.w   drain
        cmpi.l  #$00005bd0,GV118.l
        bne.s   .no_ikbd
        clr.w   $5dc0.w         ; reset any partial $f7 mouse packet state
        clr.w   $5dd0.w         ; clear any mouse button stuck across GEMDOS load
.no_ikbd:
        lea     MFP.l,a0
        lea     SMFP.l,a1
        move.b  (a1)+,d2
        move.b  (a1)+,$13(a0)
        move.b  (a1)+,$15(a0)
        move.b  (a1)+,d1
        move.b  (a1)+,d0
        tst.b   (a1)
        beq.s   .tc
        move.b  d1,$1d(a0)
.tc:    move.b  d2,9(a0)
        tst.b   NET_RS_ON.l
        beq.s   .to_nr
        jsr     EXT_ADDR+$2c            ; ext_rs232_resume (after SMFP restore)
.to_nr: movea.l GSP.l,a7
        jmp     (a6)

hd_acia:
        movem.l d0-d1/a0-a1,-(a7)
        bsr.w   drain
        bclr    #6,$fffffa11.l
        movem.l (a7)+,d0-d1/a0-a1
        rte

drain:  lea     $fffffc00.l,a0
.l:     btst    #0,(a0)
        beq.s   .o
        move.b  2(a0),d0
        bra.s   .l
.o:     rts

xchg:   lea     $8.w,a0
        movea.l SBASEP.l,a1
        move.l  RLEN.l,d1
        lsr.l   #2,d1
        subq.l  #1,d1
.l:     move.l  (a0),d0
        move.l  (a1),(a0)+
        move.l  d0,(a1)+
        dbra    d1,.l
        rts

; ---- $0d0010: STE Blitter replacement for $0053bc (word-aligned 4-plane copy) ----
; Inputs: a0=src, d0.w=src_stride, d1.w=srcX, d2.w=srcY,
;         a1=dst, d7.w=dst_stride, d3.w=dstX, d4.w=dstY, d5.w=width, d6.w=height
blit_53bc:
        movem.l d0-d7/a0-a4,-(a7)
        lsr.w   #4,d5
        lsl.w   #2,d5                   ; x_words = (width >> 4) << 2
        beq.s   .b53_done
        tst.w   d6
        beq.s   .b53_done

        lsr.w   #3,d1
        andi.l  #$fffe,d1
        lsl.l   #2,d1
        adda.l  d1,a0
        mulu.w  d0,d2
        adda.l  d2,a0                   ; src_addr

        lsr.w   #3,d3
        andi.l  #$fffe,d3
        lsl.l   #2,d3
        adda.l  d3,a1
        mulu.w  d7,d4
        adda.l  d4,a1                   ; dst_addr

        move.w  d5,d1
        subq.w  #1,d1
        add.w   d1,d1                   ; line_bytes = (x_words - 1) * 2
        sub.w   d1,d0                   ; src_y_inc
        sub.w   d1,d7                   ; dst_y_inc

        lea     $ffff8a20.w,a4
        move.w  #2,(a4)                 ; SRC_X_INC
        move.w  d0,2(a4)                ; SRC_Y_INC
        move.l  a0,4(a4)                ; SRC_ADDR
        moveq   #-1,d0
        move.w  d0,8(a4)                ; ENDMASK1
        move.w  d0,10(a4)               ; ENDMASK2
        move.w  d0,12(a4)               ; ENDMASK3
        move.w  #2,14(a4)               ; DST_X_INC
        move.w  d7,16(a4)               ; DST_Y_INC
        move.l  a1,18(a4)               ; DST_ADDR
        move.w  d5,22(a4)               ; X_COUNT
        move.w  d6,24(a4)               ; Y_COUNT
        move.w  #$0203,26(a4)           ; HOP=2 (source), OP=3 (source)
        clr.b   29(a4)                  ; SKEW=0
        move.b  #$80,28(a4)             ; start shared-bus (IKBD-safe)
.b53_w: bset    #7,28(a4)
        nop
        bne.s   .b53_w
.b53_done:
        movem.l (a7)+,d0-d7/a0-a4
        rts

; ---- $0d0014: STE Blitter replacement for $004d60 (masked <=16px 4-plane sprite) ----
; Inputs: a0=pixels, a1=inv_mask, a2=dst, d1.w=dstX, d2.w=dstY,
;         d3.w=src_stride, d4.w=width(<=16), d5.w=height, d6.w=mask_stride, d7.w=dst_stride
blit_4d60:
        movem.l d0-d7/a0-a4,-(a7)
        tst.w   d5
        beq.w   .b4d_done

        move.w  d1,d0
        lsr.w   #3,d0
        andi.l  #$fffe,d0
        lsl.l   #2,d0
        adda.l  d0,a2
        mulu.w  d7,d2
        adda.l  d2,a2                   ; dst_addr

        andi.w  #$000f,d1               ; skew (0..15)
        moveq   #-1,d0
        lsr.w   d1,d0                   ; mask_left = $ffff >> skew

        lea     $ffff8a20.w,a4
        clr.w   (a4)                    ; SRC_X_INC = 0
        move.b  #2,26(a4)               ; HOP = 2 (source)
        move.w  d0,8(a4)                ; ENDMASK1 = mask_left

        move.w  d1,d2
        add.w   d4,d2
        cmpi.w  #16,d2
        bhi.s   .b4d_two

        ; Case A: 1 dest word (x_count = 1)
        clr.w   14(a4)                  ; DST_X_INC = 0
        move.w  #1,22(a4)               ; X_COUNT = 1
        move.b  d1,29(a4)               ; SKEW = skew
        bra.s   .b4d_go

.b4d_two:
        ; Case B: 2 dest words (x_count = 2, NFSR=1)
        move.w  #-1,10(a4)              ; ENDMASK2 = $ffff
        not.w   d0
        move.w  d0,12(a4)               ; ENDMASK3 = ~mask_left
        move.w  #8,14(a4)               ; DST_X_INC = 8
        move.w  #2,22(a4)               ; X_COUNT = 2
        ori.b   #$40,d1
        move.b  d1,29(a4)               ; SKEW = $40 | skew (NFSR)
        subq.w  #8,d7                   ; dst_y_inc = dst_stride - 8

.b4d_go:
        move.w  d7,16(a4)               ; DST_Y_INC
        moveq   #3,d4                   ; 4 planes
.b4d_pl:
        ; Pass 1: mask (OP = 1: S AND D)
        move.w  d6,2(a4)                ; SRC_Y_INC = mask_stride
        move.l  a1,4(a4)                ; SRC_ADDR = inv_mask
        move.l  a2,18(a4)               ; DST_ADDR = dst
        move.w  d5,24(a4)               ; Y_COUNT = height
        move.b  #1,27(a4)               ; OP = 1
        move.b  #$c0,28(a4)             ; start HOG (<=0.05ms)

        ; Pass 2: pixels (OP = 7: S OR D)
        move.w  d3,2(a4)                ; SRC_Y_INC = src_stride
        move.l  a0,4(a4)                ; SRC_ADDR = pixels
        move.l  a2,18(a4)               ; DST_ADDR = dst
        move.w  d5,24(a4)               ; Y_COUNT = height
        move.b  #7,27(a4)               ; OP = 7
        move.b  #$c0,28(a4)             ; start HOG

        addq.l  #2,a0
        addq.l  #2,a2
        dbra    d4,.b4d_pl

.b4d_done:
        movem.l (a7)+,d0-d7/a0-a4
        rts

; ---- Phase 3b: Amiga 12-bit linear $0RGB -> STE 12-bit palette ----
; d3.w = linear $0RGB -> d3.w = STE swizzled (clobbers d0)
amiga12_to_ste:
        move.w  d3,d0
        lsr.w   #1,d3
        andi.w  #$0777,d3
        andi.w  #$0111,d0
        lsl.w   #3,d0
        or.w    d0,d3
        rts

pal_fade_ste:
        bsr.s   amiga12_to_ste
        movem.l (a7)+,d0
        rts

pal_copy_ste:
        move.l  d3,-(a7)
        lea     $ffff8240.l,a1
        moveq   #15,d1
.pc_lp: move.w  (a0)+,d3
        bsr.s   amiga12_to_ste
        move.w  d3,(a1)+
        dbra    d1,.pc_lp
        move.l  (a7)+,d3
        movem.l (a7)+,d0-d1/a0-a1
        rts

pal_white_ste:
        move.l  d0,-(a7)
        neg.w   d3
        addi.w  #$0fff,d3
        bsr.s   amiga12_to_ste
        move.w  d3,(a1)+
        move.l  (a7)+,d0
        rts

; ---- Phase 3b: Atomic IKBD mouse click latch ----
latch_mouse:
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        move.b  $409c.w,$40a4.w
        move.b  $409d.w,$40a5.w
        move.b  $409e.w,$40a6.w
        clr.b   $409c.w
        clr.b   $409d.w
        clr.b   $409e.w
        move.w  (a7)+,sr
        tst.b   NET_ACTIVE.l
        beq.s   .lm_dn
        cmpi.w  #4,$017a74.l
        bne.s   .lm_dn
        tst.b   $40a6.w
        beq.s   .lm_dn
        jsr     $0cf700.l
.lm_dn: rts

; ---- Phase 3b: Keyboard hotkeys (Space=pause, +/-/1/2/3=speed) ----
key_hook:
        movem.l d0-d7/a0-a6,-(a7)
        cmpi.w  #$ffff,$01824c.l
        bne.w   .kh_exit
        ; Phase 6: 2P Chat & "Tough Titties" Pause/Speed lock
        tst.b   NET_ACTIVE.l
        beq.w   .kh_1p
        cmpi.w  #4,$017a74.l
        bne.w   .kh_1p
        jsr     $0cf704.l
        tst.w   d0
        bne.w   .kh_exit
.ct_blk:
        ; Block Pause ($50, $20, 'P', 'p') and Speed ('+', '=', '-', '1'..'3')
        cmpi.w  #$50,d0
        beq.w   .kh_exit
        cmpi.w  #$70,d0
        beq.w   .kh_exit
        cmpi.w  #$20,d0
        beq.w   .kh_exit
        cmpi.w  #$2b,d0
        beq.w   .kh_exit
        cmpi.w  #$3d,d0
        beq.w   .kh_exit
        cmpi.w  #$2d,d0
        beq.w   .kh_exit
        cmpi.w  #$31,d0
        blo.s   .kh_1p
        cmpi.w  #$33,d0
        bls.w   .kh_exit

.kh_1p:
        cmpi.w  #$41,d0                 ; 'A' -> cycle AI_MODE
        beq.s   .kh_ai
        cmpi.w  #$61,d0                 ; 'a' -> cycle AI_MODE
        bne.s   .kh_not_ai
.kh_ai:
        addq.b  #1,AI_MODE.l
        cmpi.b  #3,AI_MODE.l
        blo.s   .kh_ai_ok
        clr.b   AI_MODE.l
.kh_ai_ok:
        moveq   #0,d0
        jsr     $0ce808.l               ; subtle UI click SFX
        bra.w   .kh_exit
.kh_not_ai:
        cmpi.w  #4,$017a74.l
        bne.w   .kh_orig
        cmpi.w  #5,$40c0.w
        blt.s   .kh_orig

        cmpi.w  #$20,d0                 ; Space -> Pause ($50)
        bne.s   .not_sp
        move.w  #$50,d0
        bra.s   .kh_orig
.not_sp:
        cmpi.w  #$2b,d0                 ; '+'
        beq.s   .spd_up
        cmpi.w  #$3d,d0                 ; '='
        bne.s   .not_up
.spd_up:
        cmpi.w  #2,$017a88.l
        bhs.s   .kh_exit
        addq.w  #1,$017a88.l
        move.w  #2,$63ce.w
        bra.s   .kh_exit
.not_up:
        cmpi.w  #$2d,d0                 ; '-'
        bne.s   .not_dn
        tst.w   $017a88.l
        beq.s   .kh_exit
        subq.w  #1,$017a88.l
        move.w  #2,$63ce.w
        bra.s   .kh_exit
.not_dn:
        cmpi.w  #$31,d0                 ; '1'..'3'
        blo.s   .kh_rts
        cmpi.w  #$33,d0
        bhi.s   .kh_rts
        subi.w  #$31,d0
        move.w  d0,$017a88.l
        move.w  #2,$63ce.w
        bra.s   .kh_exit
.kh_rts:
        jsr     EXT_ADDR+$08            ; ext_rts_keys (Tab, Q/Esc, B/M/R/L/F/H/W/D/E/G)
        bne.s   .kh_orig
.kh_exit:
        jmp     $0041d0.l
.kh_orig:
        jmp     $00412e.l

; Helper: count set bits 0..3 of d0.b -> d0.w
net_popcount4:
        movem.l d1-d2,-(a7)
        move.w  d0,d1
        moveq   #0,d0
        moveq   #3,d2
.npc_l: btst    d2,d1
        beq.s   .npc_n
        addq.w  #1,d0
.npc_n: dbra    d2,.npc_l
        movem.l (a7)+,d1-d2
        rts

; ---- Phase 4b: Dedicated AI Difficulty Select Screen ($0d0044) ----
setup_screen:
        movem.l d0-d7/a0-a6,-(a7)
        tst.b   NET_ACTIVE.l
        beq.w   ss_1p_go

        ; Multiplayer: reject clicking a god already claimed in NET_HUMAN_MASK
        move.w  $6386.w,d0
        move.b  NET_HUMAN_MASK.l,d1
        btst    d0,d1
        beq.s   .ss_claim
        moveq   #0,d0
        jsr     $0ce808.l
        clr.b   $40a6.w
        movem.l (a7)+,d0-d7/a0-a6
        addq.l  #4,a7                   ; discard $019b8a return address
        jmp     $019b94.l               ; stay on Player Select

.ss_claim:
        bset    d0,d1
        move.b  d1,NET_HUMAN_MASK.l
        ; Claim local god via PKT_PICK (7, 2B: god_id, node_id)
        lea     NET_TX_BUF.l,a0
        move.b  d0,(a0)
        move.b  NET_NODE_ID.l,1(a0)
        moveq   #7,d0                   ; PKT_PICK
        moveq   #2,d1
        bsr.w   midi_tx_pkt
        bsr.w   midi_tx_pkt

        ; If all NET_NUM_PL humans have picked, proceed immediately
        move.b  NET_HUMAN_MASK.l,d0
        bsr.s   net_popcount4
        cmp.b   NET_NUM_PL.l,d0
        bhs.w   ss_picked

        bsr.w   ss_clear_bg
        lea     str_2p_wait_p(pc),a0
        move.w  #64,d5
        move.w  #10,d2
        bsr.w   draw_str_shaded
        bsr.w   draw_god_portrait
        lea     str_wait_o(pc),a0
        move.w  #94,d5
        move.w  #78,d2
        moveq   #13,d4
        moveq   #1,d1
        bsr.w   draw_str_c
        move.w  #1,$40ee.w
.wp_lp:
        move.w  $40c2.w,d0
.wp_v:  cmp.w   $40c2.w,d0
        beq.s   .wp_v
        bsr.w   midi_rx_poll
        bne.s   .wp_lp
        cmpi.b  #7,d0                   ; PKT_PICK?
        bne.s   .wp_lp
        move.b  (a0),d2                 ; god_id
        move.b  1(a0),d4                ; sender node_id
        move.w  $6386.w,d3
        cmp.b   d2,d3
        bne.s   .wp_ok
        ; Simultaneous identical pick tie-break: lower node_id keeps god
        cmp.b   NET_NODE_ID.l,d4
        blo.s   .wp_repick
        lea     NET_TX_BUF.l,a0
        move.b  d3,(a0)
        move.b  NET_NODE_ID.l,1(a0)
        moveq   #7,d0
        moveq   #2,d1
        bsr.w   midi_tx_pkt
        bra.s   .wp_lp
.wp_repick:
        move.b  NET_HUMAN_MASK.l,d0
        bset    d2,d0
        move.b  d0,NET_HUMAN_MASK.l
        move.w  #2,$0191ae.l
        clr.b   $40a6.w
        movem.l (a7)+,d0-d7/a0-a6
        addq.l  #4,a7                   ; discard $019b8a return address
        jmp     $019b94.l               ; stay on Player Select
.wp_ok:
        move.b  NET_HUMAN_MASK.l,d0
        bset    d2,d0
        move.b  d0,NET_HUMAN_MASK.l
        moveq   #0,d0
        jsr     $0ce808.l
        move.b  NET_HUMAN_MASK.l,d0
        bsr.w   net_popcount4
        cmp.b   NET_NUM_PL.l,d0
        blo.w   .wp_lp
        bra.s   ss_picked

setup_reenter:
        movem.l d0-d7/a0-a6,-(a7)
        tst.w   $40f6.w
        bne.s   .sr_pal
        clr.w   $40c4.w
        jsr     $481e.w
.sr_pal:
        tst.b   NET_ACTIVE.l
        beq.w   ss_1p_go

ss_picked:
        tst.b   NET_IS_HOST.l
        bne.w   ss_1p_go                ; Host configures GAME SETUP

        ; Client waits for Host's PKT_START (2)
        bsr.w   ss_clear_bg
        lea     str_2p_wait_s(pc),a0
        move.w  #58,d5
        move.w  #10,d2
        bsr.w   draw_str_shaded
        bsr.w   draw_god_portrait
        lea     str_wait_p1(pc),a0
        move.w  #103,d5
        move.w  #78,d2
        moveq   #13,d4
        moveq   #1,d1
        bsr.w   draw_str_c
        move.w  #1,$40ee.w
.ws_lp:
        move.w  $40c2.w,d0
.ws_v:  cmp.w   $40c2.w,d0
        beq.s   .ws_v
        bsr.w   midi_rx_poll
        bne.s   .ws_lp
        cmpi.b  #2,d0                   ; PKT_START?
        bne.s   .ws_lp
        move.b  1(a0),NET_HUMAN_MASK.l
        move.b  2(a0),ISLAND_SEL.l
        move.b  3(a0),AI_MODE.l
        moveq   #0,d0
        move.b  5(a0),d0
        lsl.w   #8,d0
        move.b  4(a0),d0
        move.w  d0,$006102.l
        move.w  d0,NET_SEED.l
        clr.b   NET_PEER_PLACED.l
        moveq   #0,d0
        jsr     $0ce808.l
        clr.b   IN_DIFF.l
        movem.l (a7)+,d0-d7/a0-a6
        jsr     $01927a.l
        rts

ss_1p_go:
        st      IN_DIFF.l
        ; If 3P/4P multiplayer, ensure ISLAND_SEL has enough gods (no Campaign)
        tst.b   NET_ACTIVE.l
        beq.s   .ss_iok
        cmpi.b  #3,NET_NUM_PL.l
        blo.s   .ss_iok
        moveq   #0,d0
        move.b  ISLAND_SEL.l,d0
        cmpi.b  #28,d0
        bhs.s   .ss_iok
        lea     $017e90.l,a0
        move.b  0(a0,d0.w),d1
        addq.b  #1,d1
        cmp.b   NET_NUM_PL.l,d1
        bhs.s   .ss_iok
        moveq   #0,d0
.ss_fi: move.b  0(a0,d0.w),d1
        addq.b  #1,d1
        cmp.b   NET_NUM_PL.l,d1
        bhs.s   .ss_fs
        addq.w  #1,d0
        cmpi.w  #28,d0
        blo.s   .ss_fi
        moveq   #9,d0
.ss_fs: move.b  d0,ISLAND_SEL.l
.ss_iok:
        bsr.w   .ss_draw2
        clr.b   $40a6.w                 ; clear player-select click edge
.ss_loop:
        move.w  $40c2.w,d0
.ss_vbl:
        cmp.w   $40c2.w,d0
        beq.s   .ss_vbl
        jsr     $6070.w                 ; latch mouse
        jsr     $6026.w                 ; latch scancode $40d6 -> $40d8
        jsr     $6020.w                 ; read keyboard -> d0
        cmpi.w  #$20,d0                 ; Space -> Play
        beq.w   .ss_play
        cmpi.w  #$0d,d0                 ; Return -> Play
        beq.w   .ss_play
        cmpi.w  #$41,d0                 ; 'A'
        beq.w   .ss_cyc
        cmpi.w  #$61,d0                 ; 'a'
        beq.w   .ss_cyc
        cmpi.w  #$53,d0                 ; 'S' -> Skirmish picker
        beq.s   .ss_skirm
        cmpi.w  #$73,d0                 ; 's'
        beq.s   .ss_skirm
        cmpi.w  #$43,d0                 ; 'C' -> Custom Pack picker
        beq.s   .ss_cust
        cmpi.w  #$63,d0                 ; 'c'
        beq.s   .ss_cust
        cmpi.w  #$31,d0                 ; '1'..'3'
        blo.w   .ss_chk_m
        cmpi.w  #$33,d0
        bhi.w   .ss_chk_m
        subi.w  #$31,d0
        move.b  d0,AI_MODE.l
        moveq   #0,d0
        jsr     $0ce808.l
        bsr.w   .ss_draw2
        bra.w   .ss_loop

.ss_camp:
        tst.b   NET_ACTIVE.l
        beq.s   .ss_cgo
        cmpi.b  #3,NET_NUM_PL.l
        bhs.w   .ss_loop                ; 3P/4P: Campaign disabled
.ss_cgo:
        clr.b   ISLAND_SEL.l
        moveq   #0,d0
        jsr     $0ce808.l
        bsr.w   .ss_draw2
        bra.w   .ss_loop
.ss_skirm:
        moveq   #0,d0
        jsr     $0ce808.l
        bsr.w   pick_skirmish
        bsr.w   .ss_draw2
        bra.w   .ss_loop
.ss_cust:
        moveq   #0,d0
        jsr     $0ce808.l
        bsr.w   pick_custom
        bsr.w   .ss_draw2
        bra.w   .ss_loop

.ss_cyc:
        addq.b  #1,AI_MODE.l
        cmpi.b  #3,AI_MODE.l
        blo.s   .ss_cy_ok
        clr.b   AI_MODE.l
.ss_cy_ok:
        moveq   #0,d0
        jsr     $0ce808.l
        bsr.w   .ss_draw2
        bra.w   .ss_loop

.ss_chk_m:
        tst.b   $40a6.w
        beq.w   .ss_loop
        ; Brain box (84, 34, 208, 54)
        move.w  #84,d1
        move.w  #34,d2
        move.w  #208,d3
        move.w  #54,d4
        jsr     $012406.l
        tst.l   d0
        bne.s   .ss_cyc
        ; CAMPAIGN tab (84, 94, 68, 20)
        move.w  #84,d1
        move.w  #94,d2
        move.w  #68,d3
        move.w  #20,d4
        jsr     $012406.l
        tst.l   d0
        bne.w   .ss_camp
        ; SKIRMISH tab (154, 94, 68, 20)
        move.w  #154,d1
        move.w  #94,d2
        move.w  #68,d3
        move.w  #20,d4
        jsr     $012406.l
        tst.l   d0
        bne.w   .ss_skirm
        ; CUSTOM tab (224, 94, 68, 20)
        move.w  #224,d1
        move.w  #94,d2
        move.w  #68,d3
        move.w  #20,d4
        jsr     $012406.l
        tst.l   d0
        bne.w   .ss_cust
        ; PLAY button (132, 136, 112, 24) - centered under plaques (x=188)
        move.w  #132,d1
        move.w  #136,d2
        move.w  #112,d3
        move.w  #24,d4
        jsr     $012406.l
        tst.l   d0
        beq.w   .ss_loop
.ss_play:
        tst.b   NET_ACTIVE.l
        beq.s   .ss_play_go
        ; Host broadcasts PKT_START (2) to Clients before launching island
        lea     NET_TX_BUF.l,a0
        move.w  $6386.w,d0
        move.b  d0,(a0)                 ; host_god
        move.b  NET_HUMAN_MASK.l,1(a0)  ; 4-bit human god mask
        move.b  ISLAND_SEL.l,2(a0)
        move.b  AI_MODE.l,3(a0)
        move.w  $40c2.w,d4
        move.w  $006102.l,d5
        eor.w   d5,d4
        ori.w   #1,d4
        move.b  d4,4(a0)
        move.w  d4,d5
        lsr.w   #8,d5
        move.b  d5,5(a0)
        move.w  d4,$006102.l
        move.w  d4,NET_SEED.l
        clr.b   NET_PEER_PLACED.l
        moveq   #2,d0                   ; PKT_START
        moveq   #6,d1
        bsr.w   midi_tx_pkt
        bsr.w   midi_tx_pkt
.ss_play_go:
        moveq   #0,d0
        jsr     $0ce808.l
        clr.b   IN_DIFF.l
        movem.l (a7)+,d0-d7/a0-a6
        jsr     $01927a.l
        rts

.ss_draw2:
.ss_draw1:
        clr.w   $40ee.w                 ; disable VBL cursor draw while redrawing
        move.w  $40c2.w,d0
.ss_dv: cmp.w   $40c2.w,d0              ; wait 1 VBL so any active cursor draw finishes
        beq.s   .ss_dv
        clr.l   $6184.l                 ; clear VBL cursor saved-bg (no Scarlet carryover)

        moveq   #0,d0
        move.b  $ffff8201.w,d0
        swap    d0
        move.b  $ffff8203.w,d0
        lsl.w   #8,d0
        movea.l d0,a6                   ; active displayed screen buffer
        movea.l a6,a0
        move.w  #7999,d0
.ss_clr:
        clr.l   (a0)+
        dbra    d0,.ss_clr

        ; Starry deep-space background matching Mega Lo Mania
        bsr.w   draw_stars

        ; Selected god's native portrait on left (22, 57)
        bsr.w   draw_god_portrait

        ; Shaded 3D gold title: "GAME SETUP" at (100, 10)
        lea     str_title(pc),a0
        move.w  #100,d5
        move.w  #10,d2
        bsr.w   draw_str_shaded

        ; Beveled divider line at y=26, x=36..283
        lea     26*160(a6),a1
        move.w  #36,d3
        moveq   #6,d4
.ss_div:
        bsr.w   plot_px
        lea     160(a1),a1
        moveq   #4,d4
        bsr.w   plot_px
        lea     -160(a1),a1
        moveq   #6,d4
        addq.w  #1,d3
        cmpi.w  #284,d3
        blo.s   .ss_div

        ; Determine mode-specific bevel color, brain positions, title & caption
        moveq   #0,d0
        move.b  AI_MODE.l,d0
        cmpi.b  #1,d0
        beq.s   .m_sm
        cmpi.b  #2,d0
        beq.s   .m_br
        ; NORMAL (0): green (12) / dark (7), 1 brain at x=176
        moveq   #12,d4
        moveq   #7,d0
        move.w  #84,d1
        move.w  #34,d2
        move.w  #208,d3
        move.w  #54,d5
        bsr.w   draw_bevel_box
        move.w  #176,d5
        move.w  #42,d2
        bsr.w   draw_brain
        lea     str_nm(pc),a0
        move.w  #149,d5
        moveq   #12,d4
        bra.w   .m_txt

.m_sm:  ; SMART (1): cyan (13) / blue (9), 2 brains at x=156, 196
        moveq   #13,d4
        moveq   #9,d0
        move.w  #84,d1
        move.w  #34,d2
        move.w  #208,d3
        move.w  #54,d5
        bsr.w   draw_bevel_box
        move.w  #156,d5
        move.w  #42,d2
        bsr.w   draw_brain
        move.w  #196,d5
        move.w  #42,d2
        bsr.w   draw_brain
        lea     str_sm(pc),a0
        move.w  #173,d5
        moveq   #13,d4
        bra.s   .m_txt

.m_br:  ; BRUTAL (2): red (10) / dark brown (8), 3 brains at x=136, 176, 216
        moveq   #10,d4
        moveq   #8,d0
        move.w  #84,d1
        move.w  #34,d2
        move.w  #208,d3
        move.w  #54,d5
        bsr.w   draw_bevel_box
        move.w  #136,d5
        move.w  #42,d2
        bsr.w   draw_brain
        move.w  #176,d5
        move.w  #42,d2
        bsr.w   draw_brain
        move.w  #216,d5
        move.w  #42,d2
        bsr.w   draw_brain
        lea     str_br(pc),a0
        move.w  #170,d5
        moveq   #10,d4

.m_txt:
        ; Difficulty name inside Brain Plaque at y=67 with 1px shadow
        move.w  d4,-(a7)
        addq.w  #1,d5
        move.w  #68,d2
        moveq   #8,d4
        moveq   #1,d1
        bsr.w   draw_str_c
        subq.w  #1,d5
        move.w  #67,d2
        move.w  (a7)+,d4
        bsr.w   draw_str_c

        ; Hint inside Brain Plaque at y=77, grey (5)
        lea     str_hint(pc),a0
        move.w  #122,d5
        move.w  #77,d2
        moveq   #5,d4
        moveq   #1,d1
        bsr.w   draw_str_c

        ; 3-Tab Mode Selector at y=94 (CAMPAIGN | SKIRMISH | CUSTOM)
        ; Tab 0: CAMPAIGN (84, 94, 68, 20)
        moveq   #5,d4
        moveq   #4,d0
        tst.b   NET_ACTIVE.l
        beq.s   .t0_c
        cmpi.b  #3,NET_NUM_PL.l
        bhs.s   .t0_d
.t0_c:  tst.b   ISLAND_SEL.l
        bne.s   .t0_d
        moveq   #13,d4
        moveq   #9,d0
.t0_d:  move.w  #84,d1
        move.w  #94,d2
        move.w  #68,d3
        move.w  #20,d5
        bsr.w   draw_bevel_box
        lea     str_camp(pc),a0
        move.w  #94,d5
        move.w  #102,d2
        moveq   #2,d4
        tst.b   NET_ACTIVE.l
        beq.s   .t0_t
        cmpi.b  #3,NET_NUM_PL.l
        blo.s   .t0_t
        moveq   #5,d4                   ; dimmed grey for 3P/4P
.t0_t:  moveq   #1,d1
        bsr.w   draw_str_c

        ; Tab 1: SKIRMISH (154, 94, 68, 20)
        moveq   #5,d4
        moveq   #4,d0
        move.b  ISLAND_SEL.l,d1
        beq.s   .t1_d
        cmpi.b  #28,d1
        bhs.s   .t1_d
        moveq   #13,d4
        moveq   #9,d0
.t1_d:  move.w  #154,d1
        move.w  #94,d2
        move.w  #68,d3
        move.w  #20,d5
        bsr.w   draw_bevel_box
        lea     str_skirm(pc),a0
        move.w  #164,d5
        move.w  #102,d2
        moveq   #2,d4
        moveq   #1,d1
        bsr.w   draw_str_c

        ; Tab 2: CUSTOM (224, 94, 68, 20)
        moveq   #5,d4
        moveq   #4,d0
        cmpi.b  #28,ISLAND_SEL.l
        blo.s   .t2_d
        moveq   #15,d4
        moveq   #6,d0
.t2_d:  move.w  #224,d1
        move.w  #94,d2
        move.w  #68,d3
        move.w  #20,d5
        bsr.w   draw_bevel_box
        lea     str_cust_tab(pc),a0
        move.w  #240,d5
        move.w  #102,d2
        moveq   #2,d4
        moveq   #1,d1
        bsr.w   draw_str_c

        ; Selected Island Name centered at (188, 122)
        moveq   #0,d0
        move.b  ISLAND_SEL.l,d0
        cmpi.b  #28,d0
        bhs.s   .is_cnm
        lsl.w   #2,d0
        lea     $01809c.l,a0
        movea.l 0(a0,d0.w),a0
        moveq   #2,d4                   ; white
        bra.s   .is_nm
.is_cnm:
        tst.b   CUSTOM_LOADED.l
        beq.s   .is_bi
        lea     CUSTOM_ACTIVE.l,a0
        moveq   #15,d4
        bra.s   .is_nm
.is_bi:
        subi.w  #28,d0
        lsl.w   #2,d0
        lea     cust_names(pc),a0
        movea.l 0(a0,d0.w),a0
        moveq   #15,d4                  ; gold
.is_nm:
        movea.l a0,a1
        moveq   #0,d1
.is_ln: tst.b   (a1)+
        beq.s   .is_gotl
        addq.w  #1,d1
        bra.s   .is_ln
.is_gotl:
        mulu.w  #3,d1
        move.w  #188,d5
        sub.w   d1,d5
        move.w  #122,d2
        moveq   #1,d1
        bsr.w   draw_str_c

        ; Beveled 3D PLAY button (132, 136, 112, 24) - centered under plaques (x=188)
        move.w  #132,d1
        move.w  #136,d2
        move.w  #112,d3
        move.w  #24,d5
        moveq   #15,d4
        moveq   #6,d0
        bsr.w   draw_bevel_box
        lea     str_play(pc),a0
        move.w  #164,d5
        move.w  #143,d2
        bsr.w   draw_str_shaded

        ; Footer credit at (88, 178), grey (5)
        lea     str_cred(pc),a0
        move.w  #88,d5
        move.w  #178,d2
        moveq   #5,d4
        moveq   #1,d1
        bsr.w   draw_str_c

        move.w  #1,$40ee.w              ; re-enable VBL cursor draw on clean screen
        rts

; ---- Cursor-safe screen clear + starfield helper (returns a6 = screen base) ----
ss_clear_bg:
        clr.w   $40ee.w
        move.w  $40c2.w,d0
.sc_v:  cmp.w   $40c2.w,d0
        beq.s   .sc_v
        clr.l   $6184.l
        moveq   #0,d0
        move.b  $ffff8201.w,d0
        swap    d0
        move.b  $ffff8203.w,d0
        lsl.w   #8,d0
        movea.l d0,a6
        movea.l a6,a0
        move.w  #7999,d0
.sc_cl: clr.l   (a0)+
        dbra    d0,.sc_cl
        bsr.w   draw_stars
        rts

; ---- Skirmish Island Picker (4x7 grid of all 28 islands) ----
pick_skirmish:
        movem.l d0-d7/a0-a6,-(a7)
        bsr.s   ss_clear_bg
        lea     str_pick_isl(pc),a0
        move.w  #82,d5
        move.w  #10,d2
        bsr.w   draw_str_shaded

        moveq   #0,d7                   ; island idx 0..27
.ps_lp: move.w  d7,d0
        ext.l   d0
        divu.w  #4,d0
        move.w  d0,d2                   ; row 0..6
        swap    d0                      ; col 0..3
        mulu.w  #75,d0
        addi.w  #12,d0                  ; x = 12 + col*75
        mulu.w  #19,d2
        addi.w  #34,d2                  ; y = 34 + row*19
        move.w  d0,d1
        move.w  #74,d3
        move.w  #18,d5
        moveq   #5,d4
        moveq   #4,d0
        cmp.b   ISLAND_SEL.l,d7
        bne.s   .ps_ch3
        moveq   #13,d4
        moveq   #9,d0
        bra.s   .ps_bx
.ps_ch3:
        tst.b   NET_ACTIVE.l
        beq.s   .ps_bx
        cmpi.b  #3,NET_NUM_PL.l
        blo.s   .ps_bx
        lea     $017e90.l,a0
        move.b  0(a0,d7.w),d6
        addq.b  #1,d6
        cmp.b   NET_NUM_PL.l,d6
        bhs.s   .ps_bx
        moveq   #4,d4                   ; dimmed bevel for insufficient gods
        moveq   #4,d0
.ps_bx: bsr.w   draw_bevel_box

        move.w  d7,d0
        lsl.w   #2,d0
        lea     $01809c.l,a0
        movea.l 0(a0,d0.w),a0
        move.w  d1,d5
        addq.w  #4,d5
        addq.w  #7,d2
        moveq   #2,d4
        tst.b   NET_ACTIVE.l
        beq.s   .ps_tx
        cmpi.b  #3,NET_NUM_PL.l
        blo.s   .ps_tx
        lea     $017e90.l,a1
        move.b  0(a1,d7.w),d6
        addq.b  #1,d6
        cmp.b   NET_NUM_PL.l,d6
        bhs.s   .ps_tx
        moveq   #5,d4                   ; dimmed grey text
.ps_tx: moveq   #1,d1
        bsr.w   draw_str_c
        addq.w  #1,d7
        cmpi.w  #28,d7
        blo.w   .ps_lp

        ; BACK button (116, 172, 88, 18)
        move.w  #116,d1
        move.w  #172,d2
        move.w  #88,d3
        move.w  #18,d5
        moveq   #15,d4
        moveq   #6,d0
        bsr.w   draw_bevel_box
        lea     str_back(pc),a0
        move.w  #148,d5
        move.w  #179,d2
        moveq   #2,d4
        moveq   #1,d1
        bsr.w   draw_str_c
        move.w  #1,$40ee.w
        clr.b   $40a6.w

.ps_ev: move.w  $40c2.w,d0
.ps_v:  cmp.w   $40c2.w,d0
        beq.s   .ps_v
        jsr     $6070.w
        jsr     $6026.w
        jsr     $6020.w
        cmpi.w  #$1b,d0                 ; Esc
        beq.w   .ps_done
        cmpi.w  #$20,d0                 ; Space
        beq.w   .ps_done
        tst.b   $40a6.w
        beq.s   .ps_ev
        ; BACK button
        move.w  #116,d1
        move.w  #172,d2
        move.w  #88,d3
        move.w  #18,d4
        jsr     $012406.l
        tst.l   d0
        bne.s   .ps_done
        ; Check 28 cells
        moveq   #0,d7
.ps_ht: move.w  d7,d0
        ext.l   d0
        divu.w  #4,d0
        move.w  d0,d2
        swap    d0
        mulu.w  #75,d0
        addi.w  #12,d0
        mulu.w  #19,d2
        addi.w  #34,d2
        move.w  d0,d1
        move.w  #74,d3
        move.w  #18,d4
        jsr     $012406.l
        tst.l   d0
        bne.s   .ps_hit
        addq.w  #1,d7
        cmpi.w  #28,d7
        blo.s   .ps_ht
        bra.w   .ps_ev
.ps_hit:
        tst.b   NET_ACTIVE.l
        beq.s   .ps_hok
        cmpi.b  #3,NET_NUM_PL.l
        blo.s   .ps_hok
        lea     $017e90.l,a0
        move.b  0(a0,d7.w),d6
        addq.b  #1,d6
        cmp.b   NET_NUM_PL.l,d6
        blo.w   .ps_ev                  ; insufficient gods for 3P/4P -> ignore
.ps_hok:
        move.b  d7,ISLAND_SEL.l
.ps_done:
        moveq   #0,d0
        jsr     $0ce808.l
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---- Custom Pack Picker (loads CUSTOM.MLM if present, else built-in 6 islands) ----
pick_custom:
        movem.l d0-d7/a0-a6,-(a7)
        lea     str_cust_mlm(pc),a0
        lea     $088000.l,a1
        move.l  #4500,d1
        moveq   #$08,d0
        bsr.w   hd_disp
        bne.s   .pc_bi
        lea     $088000.l,a0
        cmpi.l  #'MLMC',(a0)
        bne.s   .pc_bi
        tst.b   5(a0)
        beq.s   .pc_bi
        cmpi.b  #28,5(a0)
        bls.w   .pc_file
.pc_bi:
        clr.b   CUSTOM_LOADED.l
        bsr.w   ss_clear_bg
        lea     str_cust(pc),a0
        move.w  #94,d5
        move.w  #10,d2
        bsr.w   draw_str_shaded

        moveq   #0,d7                   ; idx 0..5
.pc_lp: move.w  d7,d0
        ext.l   d0
        divu.w  #2,d0
        move.w  d0,d2                   ; row 0..2
        swap    d0                      ; col 0..1
        mulu.w  #144,d0
        addi.w  #22,d0                  ; x = 22 + col*144
        mulu.w  #38,d2
        addi.w  #42,d2                  ; y = 42 + row*38
        move.w  d0,d1
        move.w  #132,d3
        move.w  #32,d5
        moveq   #15,d4
        moveq   #6,d0
        move.w  d7,d6
        addi.w  #28,d6
        cmp.b   ISLAND_SEL.l,d6
        bne.s   .pc_ch3
        moveq   #13,d4
        moveq   #9,d0
        bra.s   .pc_bx
.pc_ch3:
        tst.b   NET_ACTIVE.l
        beq.s   .pc_bx
        cmpi.b  #3,NET_NUM_PL.l
        blo.s   .pc_bx
        move.w  d7,d6
        mulu.w  #18,d6
        lea     cust_islands(pc),a0
        moveq   #0,d3
        move.b  16(a0,d6.w),d3
        mulu.w  #3,d3
        lea     $017e90.l,a0
        move.b  0(a0,d3.w),d3
        addq.b  #1,d3
        cmp.b   NET_NUM_PL.l,d3
        bhs.s   .pc_bx
        moveq   #4,d4
        moveq   #4,d0
        move.w  #132,d3
.pc_bx: bsr.w   draw_bevel_box

        move.w  d7,d0
        lsl.w   #2,d0
        lea     cust_names(pc),a0
        movea.l 0(a0,d0.w),a0
        move.w  d1,d5
        addi.w  #12,d5
        move.w  d2,d6
        addq.w  #7,d2
        moveq   #15,d4
        moveq   #1,d1
        bsr.w   draw_str_c

        move.w  d7,d0
        lsl.w   #2,d0
        lea     cust_ep_strs(pc),a0
        movea.l 0(a0,d0.w),a0
        move.w  d6,d2
        addi.w  #19,d2
        moveq   #1,d4
        moveq   #1,d1
        bsr.w   draw_str_c

        addq.w  #1,d7
        cmpi.w  #6,d7
        blo.w   .pc_lp

        ; BACK button (116, 166, 88, 18)
        move.w  #116,d1
        move.w  #166,d2
        move.w  #88,d3
        move.w  #18,d5
        moveq   #15,d4
        moveq   #6,d0
        bsr.w   draw_bevel_box
        lea     str_back(pc),a0
        move.w  #148,d5
        move.w  #173,d2
        moveq   #2,d4
        moveq   #1,d1
        bsr.w   draw_str_c
        move.w  #1,$40ee.w
        clr.b   $40a6.w

.pc_ev: move.w  $40c2.w,d0
.pc_v:  cmp.w   $40c2.w,d0
        beq.s   .pc_v
        jsr     $6070.w
        jsr     $6026.w
        jsr     $6020.w
        cmpi.w  #$1b,d0
        beq.w   .pc_done
        cmpi.w  #$20,d0
        beq.w   .pc_done
        tst.b   $40a6.w
        beq.s   .pc_ev
        move.w  #116,d1
        move.w  #166,d2
        move.w  #88,d3
        move.w  #18,d4
        jsr     $012406.l
        tst.l   d0
        bne.w   .pc_done
        moveq   #0,d7
.pc_ht: move.w  d7,d0
        ext.l   d0
        divu.w  #2,d0
        move.w  d0,d2
        swap    d0
        mulu.w  #144,d0
        addi.w  #22,d0
        mulu.w  #38,d2
        addi.w  #42,d2
        move.w  d0,d1
        move.w  #132,d3
        move.w  #32,d4
        jsr     $012406.l
        tst.l   d0
        bne.s   .pc_hit
        addq.w  #1,d7
        cmpi.w  #6,d7
        blo.s   .pc_ht
        bra.w   .pc_ev
.pc_hit:
        tst.b   NET_ACTIVE.l
        beq.s   .pc_hok
        cmpi.b  #3,NET_NUM_PL.l
        blo.s   .pc_hok
        move.w  d7,d6
        mulu.w  #18,d6
        lea     cust_islands(pc),a0
        moveq   #0,d3
        move.b  16(a0,d6.w),d3
        mulu.w  #3,d3
        lea     $017e90.l,a0
        move.b  0(a0,d3.w),d3
        addq.b  #1,d3
        cmp.b   NET_NUM_PL.l,d3
        blo.w   .pc_ev
.pc_hok:
        addi.w  #28,d7
        move.b  d7,ISLAND_SEL.l
.pc_done:
        moveq   #0,d0
        jsr     $0ce808.l
        movem.l (a7)+,d0-d7/a0-a6
        rts

; File-based CUSTOM.MLM picker ($088000)
.pc_file:
        moveq   #0,d7                   ; page 0..
.pf_dr: bsr.w   ss_clear_bg
        lea     $088006.l,a0            ; pack name
        move.w  #94,d5
        move.w  #10,d2
        bsr.w   draw_str_shaded
        moveq   #0,d6                   ; card 0..5
.pf_lp: move.w  d7,d0
        mulu.w  #6,d0
        add.w   d6,d0
        moveq   #0,d1
        move.b  $088005.l,d1
        cmp.w   d1,d0
        bhs.w   .pf_nx
        move.w  d0,d1
        mulu.w  #160,d1
        lea     $088014.l,a0
        adda.l  d1,a0                   ; a0 = island rec
        move.w  d0,-(a7)
        move.w  d6,d0
        ext.l   d0
        divu.w  #2,d0
        move.w  d0,d2
        swap    d0
        mulu.w  #144,d0
        addi.w  #22,d0
        mulu.w  #38,d2
        addi.w  #42,d2
        move.w  d0,d1
        move.w  #132,d3
        move.w  #32,d5
        moveq   #15,d4
        moveq   #6,d0
        tst.b   NET_ACTIVE.l
        beq.s   .pf_bx
        cmpi.b  #3,NET_NUM_PL.l
        blo.s   .pf_bx
        move.b  13(a0),d3
        cmp.b   NET_NUM_PL.l,d3
        bhs.s   .pf_bx
        moveq   #4,d4
        moveq   #4,d0
.pf_bx: move.w  #132,d3
        bsr.w   draw_bevel_box
        move.w  (a7)+,d0
        mulu.w  #160,d0
        lea     $088014.l,a0
        adda.l  d0,a0                   ; a0 = island rec (name at +0)
        move.w  d1,d5
        addi.w  #12,d5
        addq.w  #7,d2
        moveq   #15,d4
        moveq   #1,d1
        bsr.w   draw_str_c
        moveq   #0,d0
        move.b  12(a0),d0
        addq.w  #1,d0
        lea     str_ep_pre(pc),a0
        addi.w  #12,d2
        moveq   #1,d4
        bsr.w   draw_str_c
.pf_nx: addq.w  #1,d6
        cmpi.w  #6,d6
        blo.w   .pf_lp

        move.w  #116,d1
        move.w  #166,d2
        move.w  #88,d3
        move.w  #18,d5
        moveq   #15,d4
        moveq   #6,d0
        bsr.w   draw_bevel_box
        lea     str_back(pc),a0
        move.w  #148,d5
        move.w  #173,d2
        moveq   #2,d4
        moveq   #1,d1
        bsr.w   draw_str_c
        move.w  #1,$40ee.w
        clr.b   $40a6.w
.pf_ev: move.w  $40c2.w,d0
.pf_v:  cmp.w   $40c2.w,d0
        beq.s   .pf_v
        jsr     $6070.w
        jsr     $6026.w
        jsr     $6020.w
        cmpi.w  #$1b,d0
        beq.w   .pc_done
        tst.b   $40a6.w
        beq.s   .pf_ev
        move.w  #116,d1
        move.w  #166,d2
        move.w  #88,d3
        move.w  #18,d4
        jsr     $012406.l
        tst.l   d0
        bne.w   .pc_done
        moveq   #0,d6
.pf_ht: move.w  d6,d0
        ext.l   d0
        divu.w  #2,d0
        move.w  d0,d2
        swap    d0
        mulu.w  #144,d0
        addi.w  #22,d0
        mulu.w  #38,d2
        addi.w  #42,d2
        move.w  d0,d1
        move.w  #132,d3
        move.w  #32,d4
        jsr     $012406.l
        tst.l   d0
        bne.s   .pf_pk
        addq.w  #1,d6
        cmpi.w  #6,d6
        blo.s   .pf_ht
        bra.s   .pf_ev
.pf_pk: move.w  d7,d0
        mulu.w  #6,d0
        add.w   d6,d0
        moveq   #0,d1
        move.b  $088005.l,d1
        cmp.w   d1,d0
        bhs.w   .pf_ev
        ; Copy 160B record -> CUSTOM_ACTIVE and pack land-sector resources into CUSTOM_ACTIVE+32
        mulu.w  #160,d0
        lea     $088014.l,a0
        adda.l  d0,a0
        tst.b   NET_ACTIVE.l
        beq.s   .pf_ok
        cmpi.b  #3,NET_NUM_PL.l
        blo.s   .pf_ok
        move.b  13(a0),d1
        cmp.b   NET_NUM_PL.l,d1
        blo.w   .pf_ev                  ; insufficient gods for 3P/4P
.pf_ok:
        lea     CUSTOM_ACTIVE.l,a1
        moveq   #31,d1
.pf_h:  move.b  (a0)+,(a1)+             ; +0..+31 (header + 16B tiles)
        dbra    d1,.pf_h
        lea     CUSTOM_ACTIVE+16.l,a2   ; 16B tiles
        moveq   #15,d1
.pf_r:  tst.b   (a2)+
        beq.s   .pf_sk
        move.l  (a0)+,(a1)+             ; 8B land sector resources
        move.l  (a0)+,(a1)+
        bra.s   .pf_rn
.pf_sk: addq.l  #8,a0
.pf_rn: dbra    d1,.pf_r
        st      CUSTOM_LOADED.l
        move.b  #28,ISLAND_SEL.l
        bra.w   .pc_done

; ---- Graphics helpers for setup_screen ----
; plot_px: a1 = line base, d3.w = x, d4.b = color (0..15). Preserves all regs.
plot_px:
        movem.l d0-d2,-(a7)
        move.w  d3,d1
        lsr.w   #4,d1
        lsl.w   #3,d1
        btst    #3,d3
        beq.s   .pp_ev
        addq.w  #1,d1
.pp_ev: move.w  d3,d2
        andi.w  #7,d2
        moveq   #7,d0
        sub.w   d2,d0
        btst    #0,d4
        beq.s   .pp_1
        bset    d0,0(a1,d1.w)
.pp_1:  btst    #1,d4
        beq.s   .pp_2
        bset    d0,2(a1,d1.w)
.pp_2:  btst    #2,d4
        beq.s   .pp_3
        bset    d0,4(a1,d1.w)
.pp_3:  btst    #3,d4
        beq.s   .pp_dn
        bset    d0,6(a1,d1.w)
.pp_dn: movem.l (a7)+,d0-d2
        rts

; draw_box: a6=screen, d1.w=x, d2.w=y, d3.w=w, d5.w=h, d4.b=color
draw_box:
        movem.l d0-d7/a1-a2,-(a7)
        move.w  d1,d6                   ; x0
        move.w  d3,d7                   ; w
        mulu.w  #160,d2
        lea     0(a6,d2.l),a1           ; top line
        move.w  d5,d0
        subq.w  #1,d0
        mulu.w  #160,d0
        lea     0(a1,d0.l),a2           ; bottom line
        move.w  d7,d0
        subq.w  #1,d0
        move.w  d6,d3
.db_h:  bsr.w   plot_px
        exg     a1,a2
        bsr.w   plot_px
        exg     a1,a2
        addq.w  #1,d3
        dbra    d0,.db_h
        move.w  d5,d0
        subq.w  #1,d0
        move.w  d6,d5
        add.w   d7,d5
        subq.w  #1,d5                   ; x1 = x0 + w - 1
.db_v:  move.w  d6,d3
        bsr.w   plot_px
        move.w  d5,d3
        bsr.w   plot_px
        lea     160(a1),a1
        dbra    d0,.db_v
        movem.l (a7)+,d0-d7/a1-a2
        rts

; draw_stars: deterministic Mega Lo Mania deep-space starfield on a6
draw_stars:
        movem.l d0-d7/a1,-(a7)
        move.w  #$1337,d6               ; PRNG seed
        moveq   #69,d7                  ; 70 stars
.st_lp: mulu.w  #25173,d6
        addi.w  #13849,d6
        move.w  d6,d3
        andi.l  #$ffff,d3
        divu.w  #316,d3
        swap    d3
        addq.w  #2,d3                   ; x = 2..317
        mulu.w  #25173,d6
        addi.w  #13849,d6
        move.w  d6,d2
        andi.l  #$ffff,d2
        divu.w  #196,d2
        swap    d2
        addq.w  #2,d2                   ; y = 2..197
        mulu.w  #160,d2
        lea     0(a6,d2.l),a1
        moveq   #4,d4                   ; dim grey
        btst    #0,d6
        beq.s   .st_c1
        moveq   #5,d4                   ; medium grey
.st_c1: cmpi.w  #10,d7
        bhi.s   .st_pt
        moveq   #2,d4                   ; bright white
        cmpi.w  #4,d7
        bhi.s   .st_pt
        moveq   #13,d4                  ; cyan twinkle '+'
        bsr.w   plot_px
        subq.w  #1,d3
        bsr.w   plot_px
        addq.w  #2,d3
        bsr.w   plot_px
        subq.w  #1,d3
        lea     -160(a1),a1
        bsr.w   plot_px
        lea     320(a1),a1
.st_pt: bsr.w   plot_px
        dbra    d7,.st_lp
        movem.l (a7)+,d0-d7/a1
        rts

; draw_god_portrait: blit selected god ($6386) at (22, 57) onto a6
draw_god_portrait:
        movem.l d0-d2/a0-a1,-(a7)
        move.w  $6386.w,d0
        lsl.w   #2,d0
        lea     $021a4c.l,a0
        movea.l (a0,d0.w),a0            ; sprite descriptor
        suba.w  #16,a7
        move.l  a6,(a7)                 ; screen_desc.pixels = a6
        move.w  #160,12(a7)             ; screen_desc.stride = 160
        movea.l a7,a1
        moveq   #22,d1
        moveq   #48,d2
        jsr     $004b06.w
        adda.w  #16,a7
        movem.l (a7)+,d0-d2/a0-a1
        rts

; draw_bevel_box: a6=screen, d1=x, d2=y, d3=w, d5=h, d4=hi_col, d0=lo_col
draw_bevel_box:
        movem.l d0-d7/a1-a2,-(a7)
        move.w  d0,-(a7)                ; save lo_col
        move.w  d4,-(a7)                ; save hi_col
        ; Inner dark recess (x+1, y+1, w-2, h-2, color 4)
        addq.w  #1,d1
        addq.w  #1,d2
        subq.w  #2,d3
        subq.w  #2,d5
        moveq   #4,d4
        bsr.w   draw_box
        subq.w  #1,d1
        subq.w  #1,d2
        addq.w  #2,d3
        addq.w  #2,d5
        move.w  (a7)+,d4                ; hi_col
        move.w  (a7)+,d6                ; lo_col
        move.w  d1,d7                   ; x0
        mulu.w  #160,d2
        lea     0(a6,d2.l),a1           ; top line
        move.w  d5,d0
        subq.w  #1,d0
        mulu.w  #160,d0
        lea     0(a1,d0.l),a2           ; bottom line
        ; Top (hi_col) & Bottom (lo_col)
        move.w  d3,d0
        subq.w  #1,d0
        move.w  d7,d1
.dbb_h: move.w  d1,d3
        bsr.w   plot_px
        exg     a1,a2
        exg     d4,d6
        bsr.w   plot_px
        exg     a1,a2
        exg     d4,d6
        addq.w  #1,d1
        dbra    d0,.dbb_h
        ; Left (hi_col) & Right (lo_col)
        move.w  d5,d0
        subq.w  #1,d0
        subq.w  #1,d1                   ; x1 = x0 + w - 1
.dbb_v: move.w  d7,d3
        bsr.w   plot_px
        exg     d4,d6
        move.w  d1,d3
        bsr.w   plot_px
        exg     d4,d6
        lea     160(a1),a1
        dbra    d0,.dbb_v
        ; 4 white corner studs (color 2)
        lea     0(a6,d2.l),a1
        moveq   #2,d4
        move.w  d7,d3
        bsr.w   plot_px
        move.w  d1,d3
        bsr.w   plot_px
        movea.l a2,a1
        move.w  d7,d3
        bsr.w   plot_px
        move.w  d1,d3
        bsr.w   plot_px
        movem.l (a7)+,d0-d7/a1-a2
        rts

; draw_str_shaded: 2x scale shaded gold Mega Lo Mania text (a0=ASCII, a6=scr, d5=x, d2=y)
draw_str_shaded:
        movem.l d1/d4-d5/a0,-(a7)
        addq.w  #1,d5
        addq.w  #1,d2
        moveq   #8,d4                   ; dark bronze drop shadow
        moveq   #2,d1
        bsr.w   draw_str_c
        subq.w  #1,d5
        subq.w  #1,d2
        ; Foreground: draw with 2x gradient (row0=2, row1..2=15, row3..4=14)
        moveq   #2,d4
        moveq   #2,d1
        bsr.s   draw_str_grad
        movem.l (a7)+,d1/d4-d5/a0
        rts

; draw_brain: a6=screen, d5.w=x, d2.w=y (24x20 4-color sprite)
draw_brain:
        movem.l d0-d7/a0-a2,-(a7)
        mulu.w  #160,d2
        lea     0(a6,d2.l),a1
        lea     brain_gfx(pc),a0
        lea     brain_pal(pc),a2
        moveq   #19,d7                  ; 20 rows
.br_r:  move.w  d5,d3                   ; x
        moveq   #5,d6                   ; 6 bytes = 24 px
.br_b:  move.b  (a0)+,d4
        moveq   #3,d0                   ; 4 px per byte
.br_p:  rol.b   #2,d4
        move.w  d4,d1
        andi.w  #3,d1
        beq.s   .br_sk
        movem.l d0/d4,-(a7)
        move.b  0(a2,d1.w),d4
        bsr.w   plot_px
        movem.l (a7)+,d0/d4
.br_sk: addq.w  #1,d3
        dbra    d0,.br_p
        dbra    d6,.br_b
        lea     160(a1),a1
        dbra    d7,.br_r
        movem.l (a7)+,d0-d7/a0-a2
        rts

brain_pal:
        dc.b    0,10,14,15              ; transparent, red, orange, gold

; draw_str_c: a0=ASCII, a6=screen, d5.w=x, d2.w=y, d4.b=color, d1.w=scale (1 or 2)
; draw_str_grad: same but uses vertical gold gradient (row0=2, row1..2=15, row3..4=14)
draw_str_grad:
        moveq   #1,d0
        bra.s   dsc_entry
draw_str_c:
        moveq   #0,d0
dsc_entry:
        movem.l d0-d7/a0-a3,-(a7)
        move.w  d0,-(a7)                ; grad_flag at (a7)
        mulu.w  #160,d2
        lea     0(a6,d2.l),a3
        move.w  d1,d6                   ; scale
.dsc_c: moveq   #0,d0
        move.b  (a0)+,d0
        beq.w   .dsc_dn
        cmpi.b  #'A',d0
        blo.s   .n_az
        cmpi.b  #'Z',d0
        bhi.s   .n_az
        subi.b  #'A',d0
        bra.s   .got_i
.n_az:  cmpi.b  #'0',d0
        blo.s   .n_09
        cmpi.b  #'9',d0
        bhi.s   .n_09
        subi.b  #'0'-26,d0
        bra.s   .got_i
.n_09:  moveq   #36,d0                  ; space default
        cmpi.b  #'.',-1(a0)
        bne.s   .n_dot
        moveq   #37,d0
        bra.s   .got_i
.n_dot: cmpi.b  #'_',-1(a0)
        bne.s   .n_und
        moveq   #38,d0
        bra.s   .got_i
.n_und: cmpi.b  #':',-1(a0)
        bne.s   .n_col
        moveq   #39,d0
        bra.s   .got_i
.n_col: cmpi.b  #'(',-1(a0)
        bne.s   .n_lp
        moveq   #40,d0
        bra.s   .got_i
.n_lp:  cmpi.b  #')',-1(a0)
        bne.s   .n_rp
        moveq   #41,d0
        bra.s   .got_i
.n_rp:  cmpi.b  #'&',-1(a0)
        bne.s   .n_amp
        moveq   #42,d0
        bra.s   .got_i
.n_amp: cmpi.b  #'<',-1(a0)
        bne.s   .n_lt
        moveq   #43,d0
        bra.s   .got_i
.n_lt:  cmpi.b  #'>',-1(a0)
        bne.s   .got_i
        moveq   #44,d0
.got_i: lea     font_5x5(pc),a2
        mulu.w  #5,d0
        adda.w  d0,a2
        movea.l a3,a1
        moveq   #4,d0                   ; 5 glyph rows (4 down to 0)
.dsc_r: move.b  (a2)+,d7
        tst.w   (a7)                    ; gradient mode?
        beq.s   .dsc_nc
        moveq   #2,d4                   ; row 0 (d0=4): white
        cmpi.w  #4,d0
        beq.s   .dsc_nc
        moveq   #15,d4                  ; rows 1..2 (d0=3,2): gold
        cmpi.w  #2,d0
        bhs.s   .dsc_nc
        moveq   #14,d4                  ; rows 3..4 (d0=1,0): orange
.dsc_nc:
        move.w  d0,-(a7)
        moveq   #4,d0                   ; 5 glyph cols
        move.w  d5,d3                   ; px
.dsc_x: btst    d0,d7
        beq.s   .dsc_sk
        move.w  d0,-(a7)
        bsr.w   plot_px
        cmpi.w  #2,d6
        bne.s   .dsc_1x
        addq.w  #1,d3
        bsr.w   plot_px
        lea     160(a1),a1
        bsr.w   plot_px
        subq.w  #1,d3
        bsr.w   plot_px
        lea     -160(a1),a1
.dsc_1x:
        move.w  (a7)+,d0
.dsc_sk:
        add.w   d6,d3
        dbra    d0,.dsc_x
        lea     160(a1),a1
        cmpi.w  #2,d6
        bne.s   .dsc_r1
        lea     160(a1),a1
.dsc_r1:
        move.w  (a7)+,d0
        dbra    d0,.dsc_r
        moveq   #6,d0
        mulu.w  d6,d0
        add.w   d0,d5
        bra.w   .dsc_c
.dsc_dn:
        addq.l  #2,a7                   ; pop grad_flag
        movem.l (a7)+,d0-d7/a0-a3
        rts

str_title:  dc.b "GAME SETUP",0
str_hint:   dc.b "CLICK BRAINS TO CHANGE",0
str_nm:     dc.b "NORMAL (1991)",0
str_sm:     dc.b "SMART",0
str_br:     dc.b "BRUTAL",0
str_camp:   dc.b "CAMPAIGN",0
str_skirm:  dc.b "SKIRMISH",0
str_cust:   dc.b "CUSTOM PACK",0
str_cust_tab: dc.b "CUSTOM",0
str_pick_isl: dc.b "SELECT ISLAND",0
str_back:   dc.b "BACK",0
str_play:   dc.b "PLAY",0
str_2p:     dc.b "2P LINK",0
str_link_t: dc.b "MULTIPLAYER LOBBY",0
str_wait_o: dc.b "WAITING FOR PLAYERS...",0
str_cancel: dc.b "CANCEL",0
str_mode_t: dc.b "MEGA LO MANIA",0
str_mode_s: dc.b "SELECT MODE",0
str_1p_btn: dc.b "1 PLAYER",0
str_2p_btn: dc.b "MULTIPLAYER",0
str_ed_btn: dc.b "ISLAND EDITOR",0
str_ed_bin: dc.b "EDITOR.BIN",0
str_cust_mlm: dc.b "CUSTOM.MLM",0
str_ep_pre: dc.b "CUSTOM",0
str_scan_h: dc.b "SCANNING FOR HOST...",0
str_host_f: dc.b "HOST FOUND - JOINING",0
str_is_hst: dc.b "YOU ARE HOST",0
str_is_clt: dc.b "CONNECTED AS CLIENT",0
str_bec_h:  dc.b "BECOME HOST",0
str_startg: dc.b "START GAME",0
str_pl_cnt: dc.b "PLAYERS: ",0
str_taken:  dc.b "TAKEN",0
str_2p_wait_p: dc.b "CHARACTER SELECT",0
str_2p_wait_s: dc.b "MULTIPLAYER SETUP",0
str_wait_p1: dc.b "WAITING FOR HOST...",0
str_cred:   dc.b "ENHANCED BY DAD_PRG V1.1",0
str_lm:     dc.b "LINK: MIDI RING",0
str_lr:     dc.b "LINK: RS-232 19200",0
str_mdm:    dc.b "MODEM",0
        even
cust_ep_strs:
        dc.l    ep_s0,ep_s1,ep_s2,ep_s3,ep_s4,ep_s5
ep_s0:  dc.b    "EPOCH 3",0
ep_s1:  dc.b    "EPOCH 4",0
ep_s2:  dc.b    "EPOCH 5",0
ep_s3:  dc.b    "EPOCH 6",0
ep_s4:  dc.b    "EPOCH 7",0
ep_s5:  dc.b    "EPOCH 8",0
        even

brain_gfx:
        dc.b    $00,$01,$54,$15,$40,$00
        dc.b    $00,$16,$a9,$6a,$94,$00
        dc.b    $00,$6b,$e9,$6b,$e9,$00
        dc.b    $01,$be,$a6,$9a,$be,$40
        dc.b    $06,$e9,$69,$69,$6b,$90
        dc.b    $1b,$a6,$a9,$6a,$9a,$e4
        dc.b    $1a,$aa,$59,$65,$aa,$a4
        dc.b    $6a,$5a,$a9,$6a,$a5,$a9
        dc.b    $6e,$a9,$69,$69,$6a,$b9
        dc.b    $6a,$9a,$a9,$6a,$a6,$a9
        dc.b    $6a,$aa,$69,$69,$aa,$a9
        dc.b    $1a,$5a,$a9,$6a,$a5,$a4
        dc.b    $1a,$a9,$69,$69,$6a,$a4
        dc.b    $06,$aa,$a9,$6a,$aa,$90
        dc.b    $01,$6a,$95,$56,$a9,$40
        dc.b    $00,$15,$46,$91,$54,$00
        dc.b    $00,$00,$06,$90,$00,$00
        dc.b    $00,$00,$06,$90,$00,$00
        dc.b    $00,$00,$01,$40,$00,$00
        dc.b    $00,$00,$00,$00,$00,$00

font_5x5:
        dc.b    $0e,$11,$1f,$11,$11     ; A
        dc.b    $1e,$11,$1e,$11,$1e     ; B
        dc.b    $0e,$11,$10,$11,$0e     ; C
        dc.b    $1e,$11,$11,$11,$1e     ; D
        dc.b    $1f,$10,$1e,$10,$1f     ; E
        dc.b    $1f,$10,$1e,$10,$10     ; F
        dc.b    $0e,$10,$13,$11,$0e     ; G
        dc.b    $11,$11,$1f,$11,$11     ; H
        dc.b    $0e,$04,$04,$04,$0e     ; I
        dc.b    $01,$01,$01,$11,$0e     ; J
        dc.b    $11,$12,$1c,$12,$11     ; K
        dc.b    $10,$10,$10,$10,$1f     ; L
        dc.b    $11,$1b,$15,$11,$11     ; M
        dc.b    $11,$19,$15,$13,$11     ; N
        dc.b    $0e,$11,$11,$11,$0e     ; O
        dc.b    $1e,$11,$1e,$10,$10     ; P
        dc.b    $0e,$11,$15,$12,$0d     ; Q
        dc.b    $1e,$11,$1e,$12,$11     ; R
        dc.b    $0f,$10,$0e,$01,$1e     ; S
        dc.b    $1f,$04,$04,$04,$04     ; T
        dc.b    $11,$11,$11,$11,$0e     ; U
        dc.b    $11,$11,$11,$0a,$04     ; V
        dc.b    $11,$11,$15,$1b,$11     ; W
        dc.b    $11,$0a,$04,$0a,$11     ; X
        dc.b    $11,$11,$0a,$04,$04     ; Y
        dc.b    $1f,$02,$04,$08,$1f     ; Z
        dc.b    $0e,$13,$15,$19,$0e     ; 0
        dc.b    $04,$0c,$04,$04,$0e     ; 1
        dc.b    $0e,$11,$06,$08,$1f     ; 2
        dc.b    $1e,$01,$0e,$01,$1e     ; 3
        dc.b    $12,$12,$1f,$02,$02     ; 4
        dc.b    $1f,$10,$1e,$01,$1e     ; 5
        dc.b    $0e,$10,$1e,$11,$0e     ; 6
        dc.b    $1f,$01,$02,$04,$04     ; 7
        dc.b    $0e,$11,$0e,$11,$0e     ; 8
        dc.b    $0e,$11,$0f,$01,$0e     ; 9
        dc.b    $00,$00,$00,$00,$00     ; 36: space
        dc.b    $00,$00,$00,$00,$04     ; 37: .
        dc.b    $00,$00,$00,$00,$1f     ; 38: _
        dc.b    $00,$04,$00,$04,$00     ; 39: :
        dc.b    $04,$08,$08,$08,$04     ; 40: (
        dc.b    $04,$02,$02,$02,$04     ; 41: )
        dc.b    $0c,$12,$0c,$12,$0d     ; 42: &
        dc.b    $02,$04,$08,$04,$02     ; 43: <
        dc.b    $08,$04,$02,$04,$08     ; 44: >
        even

; ---- Phase 4: AI Enhancements ----
; $0d0030: ai_init_island (replaces $01a136..$01a143; d1=3, d2=base speed)
ai_init_island:
        movem.l d0/a0,-(a7)
        move.b  AI_MODE.l,d0
        beq.s   .ai_spd_ok
        cmpi.b  #1,d0
        bne.s   .ai_br_spd
        move.w  d2,d0
        divu.w  #6,d0
        add.w   d0,d2                   ; SMART: +16% speed
        bra.s   .ai_spd_ok
.ai_br_spd:
        move.w  d2,d0
        add.w   d0,d0
        divu.w  #5,d0
        add.w   d0,d2                   ; BRUTAL: +40% speed
.ai_spd_ok:
        lea     $8840.l,a1
.ai_lp: movea.l (a1)+,a2
        move.w  d2,(a2)
        dbra    d1,.ai_lp

        ; Apply tuned or stock god personality weights
        lea     ai_prof_stock(pc),a0
        tst.b   AI_MODE.l
        beq.s   .ai_prof
        lea     ai_prof_tuned(pc),a0
.ai_prof:
        ; Scarlet ($00beb8): +$18, +$1a, +$22
        lea     $00beb8.l,a1
        move.w  (a0)+,$18(a1)
        move.w  (a0)+,$1a(a1)
        move.w  (a0)+,$22(a1)
        ; Oberon ($00be80): +$18, +$28, +$36
        lea     $00be80.l,a1
        move.w  (a0)+,$18(a1)
        move.w  (a0)+,$28(a1)
        move.w  (a0)+,$36(a1)
        ; Caesar ($00bef0): +$18, +$1a, +$1c, +$2e
        lea     $00bef0.l,a1
        move.w  (a0)+,$18(a1)
        move.w  (a0)+,$1a(a1)
        move.w  (a0)+,$1c(a1)
        move.w  (a0)+,$2e(a1)
        ; Madcap ($00be48): +$10..+$16, +$18, +$22
        lea     $00be48.l,a1
        move.w  (a0)+,$10(a1)
        move.w  (a0)+,$12(a1)
        move.w  (a0)+,$14(a1)
        move.w  (a0)+,$16(a1)
        move.w  (a0)+,$18(a1)
        move.w  (a0)+,$22(a1)
        movem.l (a7)+,d0/a0
        rts

ai_prof_stock:
        dc.w    25,100,30               ; Scarlet
        dc.w    20,50,34                ; Oberon
        dc.w    15,150,200,50           ; Caesar
        dc.w    30,30,30,30,50,50       ; Madcap
ai_prof_tuned:
        dc.w    35,130,45               ; Scarlet
        dc.w    30,65,50                ; Oberon
        dc.w    30,150,250,65           ; Caesar
        dc.w    50,50,50,50,55,60       ; Madcap

; $0d0034: ai_attack_chance (replaces $00cf1a..$00cf25; sets C for bcc $d07e)
ai_attack_chance:
        move.w  #$64,d0
        jsr     $60ac.w
        move.w  $18(a6),d1
        tst.b   AI_MODE.l
        beq.s   .aac_cmp
        cmpi.w  #20,$404(a0)
        blo.s   .aac_cmp
        addi.w  #30,d1
        cmpi.b  #2,AI_MODE.l
        bne.s   .aac_cap
        addi.w  #20,d1
.aac_cap:
        cmpi.w  #95,d1
        bls.s   .aac_cmp
        move.w  #95,d1
.aac_cmp:
        cmp.w   d1,d0
        rts

; $0d0038: ai_attack_gate (replaces $00cfa0..$00cfa5; jumps to $00cfa6 or $00d07e)
ai_attack_gate:
        move.w  d0,d4
        tst.b   AI_MODE.l
        beq.s   .aag_ok
        cmpi.w  #4,$3fe(a1)
        beq.s   .aag_ok
        tst.w   d7
        beq.s   .aag_ok
        move.w  d7,d0
        cmpi.b  #2,AI_MODE.l
        bne.s   .aag_sm
        move.w  d7,d1
        lsr.w   #2,d1
        add.w   d1,d0
        cmpi.w  #8,d0
        bhs.s   .aag_chk
        moveq   #8,d0
        bra.s   .aag_chk
.aag_sm:
        cmpi.w  #6,d0
        bhs.s   .aag_chk
        moveq   #6,d0
.aag_chk:
        cmp.w   $404(a0),d0
        bls.s   .aag_w
        cmpi.w  #25,$404(a0)
        bhs.s   .aag_w
        jmp     $00d07e.l
.aag_w: cmp.w   d0,d4
        bhs.s   .aag_ok
        move.w  d0,d4
.aag_ok:
        move.w  $3fe(a0),d0
        jmp     $00cfa6.l

; Helper: count sectors per god -> d2=my_cnt, d3=human_cnt, d4=max_cnt
ai_count_sectors:
        movem.l d0/d5-d6/a2-a3,-(a7)
        subq.l  #8,a7                   ; 4 words: counts[0..3]
        clr.l   (a7)
        clr.l   4(a7)
        movea.l $22fce.l,a2
        moveq   #15,d5
.acs_lp:
        btst    #7,$448(a2)
        beq.s   .acs_nx
        move.w  $3fe(a2),d0
        cmpi.w  #4,d0
        bhs.s   .acs_nx
        add.w   d0,d0
        addq.w  #1,0(a7,d0.w)
.acs_nx:
        adda.l  #$44a,a2
        dbra    d5,.acs_lp
        move.w  d7,d0
        add.w   d0,d0
        move.w  0(a7,d0.w),d2           ; my_cnt
        move.w  $6386.w,d0
        add.w   d0,d0
        move.w  0(a7,d0.w),d3           ; human_cnt
        moveq   #0,d4                   ; max_cnt
        moveq   #3,d5
        movea.l a7,a3
.acs_mx:
        move.w  (a3)+,d0
        cmp.w   d4,d0
        bls.s   .acs_m2
        move.w  d0,d4
.acs_m2:
        dbra    d5,.acs_mx
        addq.l  #8,a7
        movem.l (a7)+,d0/d5-d6/a2-a3
        rts

; $0d003c: ai_betray_chance (replaces $00c9ae..$00c9b9; sets C for bcc $c9dc)
ai_betray_chance:
        move.w  #$64,d0
        jsr     $60ac.w
        move.w  $36(a6),d1
        tst.b   AI_MODE.l
        beq.s   .abc_cmp
        movem.l d2-d4,-(a7)
        bsr.s   ai_count_sectors
        cmp.w   d4,d3
        blo.s   .abc_not_h
        cmpi.w  #4,d3
        blo.s   .abc_not_h
        cmp.w   d4,d2
        bhs.s   .abc_not_h
        addi.w  #25,d1
        bra.s   .abc_clmp
.abc_not_h:
        cmp.w   d4,d2
        bhs.s   .abc_clmp
        subi.w  #20,d1
.abc_clmp:
        movem.l (a7)+,d2-d4
        bsr.s   ai_clamp_pct
.abc_cmp:
        cmp.w   d1,d0
        rts

; $0d0040: ai_offer_chance (replaces $00c9dc..$00c9e7; sets C for bcc $cdc8)
ai_offer_chance:
        move.w  #$64,d0
        jsr     $60ac.w
        move.w  $32(a6),d1
        tst.b   AI_MODE.l
        beq.s   .aoc_cmp
        movem.l d2-d4,-(a7)
        bsr.w   ai_count_sectors
        cmp.w   d4,d3
        blo.s   .aoc_not_h
        cmpi.w  #4,d3
        blo.s   .aoc_not_h
        cmp.w   d4,d2
        bhs.s   .aoc_not_h
        subi.w  #30,d1
        bra.s   .aoc_clmp
.aoc_not_h:
        cmp.w   d4,d2
        bhs.s   .aoc_clmp
        addi.w  #25,d1
.aoc_clmp:
        movem.l (a7)+,d2-d4
        bsr.s   ai_clamp_pct
.aoc_cmp:
        cmp.w   d1,d0
        rts

; Clamp signed d1.w to [5, 95]
ai_clamp_pct:
        cmpi.w  #5,d1
        bge.s   .acp_hi
        moveq   #5,d1
        rts
.acp_hi:
        cmpi.w  #95,d1
        ble.s   .acp_ok
        move.w  #95,d1
.acp_ok:
        rts

; ---- Phase 5: Skirmish & Custom Island Pack ($0d0048) ----
start_island_hook:
        movem.l d1-d3/a0-a2,-(a7)
        ; Restore previously patched slot if any
        moveq   #0,d0
        move.b  PATCHED_SLOT.l,d0
        bmi.s   .sih_no_bak
        lea     PATCHED_BAK.l,a0
        move.w  d0,d1
        lsl.w   #4,d1
        lea     $017c92.l,a1
        adda.w  d1,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.w  d0,d2
        lsl.w   #2,d2
        lea     $01809c.l,a1
        move.l  (a0)+,0(a1,d2.w)
        lea     $017f6c.l,a1
        move.l  (a0)+,0(a1,d2.w)
        lea     $02328e.l,a1
        move.l  (a0)+,0(a1,d2.w)
        lea     $017e90.l,a1
        move.b  (a0)+,0(a1,d0.w)
        lea     $017c76.l,a1
        move.b  (a0)+,0(a1,d0.w)
        st      PATCHED_SLOT.l
.sih_no_bak:
        moveq   #0,d0
        move.b  ISLAND_SEL.l,d0
        cmpi.b  #28,d0
        blo.w   .sih_go

        tst.b   CUSTOM_LOADED.l
        beq.w   .sih_bi
        lea     CUSTOM_ACTIVE.l,a0
        moveq   #0,d0
        move.b  12(a0),d0               ; epoch 0..9
        cmpi.w  #9,d0
        bls.s   .sih_ep_ok
        moveq   #9,d0
.sih_ep_ok:
        mulu.w  #3,d0                   ; slot = epoch * 3
        move.b  d0,PATCHED_SLOT.l
        bsr.w   .sih_bak
        move.w  d0,d1
        lsl.w   #4,d1
        lea     $017c92.l,a1
        adda.w  d1,a1
        lea     16(a0),a2
        move.l  (a2)+,(a1)+
        move.l  (a2)+,(a1)+
        move.l  (a2)+,(a1)+
        move.l  (a2)+,(a1)+
        move.w  d0,d1
        lsl.w   #2,d1
        move.l  #CUSTOM_ACTIVE,d3
        lea     $01809c.l,a1
        move.l  d3,0(a1,d1.w)
        lea     $017f6c.l,a1
        move.l  d3,0(a1,d1.w)
        move.l  #CUSTOM_ACTIVE+32,d3
        lea     $02328e.l,a1
        move.l  d3,0(a1,d1.w)
        moveq   #0,d2
        move.b  13(a0),d2
        subq.b  #1,d2                   ; gods - 1
        lea     $017e90.l,a1
        move.b  d2,0(a1,d0.w)
        lea     $017c76.l,a1
        move.b  14(a0),0(a1,d0.w)       ; colour 0..6
        bra.w   .sih_go

.sih_bi:
        ; Built-in Custom Pack (28..33 -> idx 0..5)
        subi.w  #28,d0
        move.w  d0,d2                   ; idx
        mulu.w  #18,d0
        lea     cust_islands(pc),a0
        adda.w  d0,a0                   ; a0 = 16B layout + 1B epoch + 1B pad
        moveq   #0,d0
        move.b  16(a0),d0
        mulu.w  #3,d0                   ; slot = epoch * 3
        move.b  d0,PATCHED_SLOT.l
        bsr.w   .sih_bak

        ; Write custom 16B layout + both name pointers ($01809c & $017f6c)
        move.w  d0,d1
        lsl.w   #4,d1
        lea     $017c92.l,a1
        adda.w  d1,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.w  d0,d1
        lsl.w   #2,d1
        lsl.w   #2,d2
        lea     cust_names(pc),a2
        move.l  0(a2,d2.w),d3
        lea     $01809c.l,a1
        move.l  d3,0(a1,d1.w)
        lea     $017f6c.l,a1
        move.l  d3,0(a1,d1.w)
        bra.s   .sih_go

.sih_bak:
        ; Backup stock slot d0.w -> PATCHED_BAK (30 B)
        lea     PATCHED_BAK.l,a2
        move.w  d0,d1
        lsl.w   #4,d1
        lea     $017c92.l,a1
        adda.w  d1,a1
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        move.l  8(a1),(a2)+
        move.l  12(a1),(a2)+
        move.w  d0,d1
        lsl.w   #2,d1
        lea     $01809c.l,a1
        move.l  0(a1,d1.w),(a2)+
        lea     $017f6c.l,a1
        move.l  0(a1,d1.w),(a2)+
        lea     $02328e.l,a1
        move.l  0(a1,d1.w),(a2)+
        lea     $017e90.l,a1
        move.b  0(a1,d0.w),(a2)+
        lea     $017c76.l,a1
        move.b  0(a1,d0.w),(a2)+
        rts
.sih_go:
        tst.b   NET_ACTIVE.l
        beq.s   .sih_ok
        move.w  NET_SEED.l,$006102.l
        clr.b   NET_PEER_PLACED.l
        bsr.w   net_clr_plq
.sih_ok:
        movem.l (a7)+,d1-d3/a0-a2
        jsr     $018828.l
        rts

cust_names:
        dc.l    cn_0,cn_1,cn_2,cn_3,cn_4,cn_5
cn_0:   dc.b    "ATLANTIS",0
cn_1:   dc.b    "VALHALLA",0
cn_2:   dc.b    "GAUNTLET",0
cn_3:   dc.b    "CITADEL",0
cn_4:   dc.b    "RINGWORLD",0
cn_5:   dc.b    "HYPERION",0
        even

; 6 Custom Pack Islands: 16B 4x4 tile layout + 1B epoch + 1B pad
cust_islands:
        ; 0: ATLANTIS (epoch 2)
        dc.b    44,45,45,46, 47,48,48,49, 47,48,48,49, 50,51,51,52, 2,0
        ; 1: VALHALLA (epoch 3)
        dc.b    9,14,14,10, 13,0,0,13, 11,14,14,12, 0,7,8,0, 3,0
        ; 2: GAUNTLET (epoch 4)
        dc.b    7,1,8,0, 0,0,5,0, 0,7,8,0, 0,6,0,0, 4,0
        ; 3: CITADEL (epoch 5)
        dc.b    0,27,0,0, 20,23,23,22, 24,23,23,26, 0,28,0,0, 5,0
        ; 4: RINGWORLD (epoch 6)
        dc.b    9,10,9,10, 11,12,11,12, 9,10,9,10, 11,12,11,12, 6,0
        ; 5: HYPERION (epoch 7)
        dc.b    44,45,46,39, 47,48,49,40, 50,51,52,40, 0,7,8,41, 7,0

; ---- Phase 6: MIDI ACIA Ring Driver ($fffffc04/$fffffc06, 31250 8N1) ----
; Wire format: [$A5][$5A][SRC_NODE][TYPE][LEN][PAYLOAD...][XOR]
; XOR = SRC_NODE ^ TYPE ^ LEN ^ payload[0..LEN-1]
midi_init:
        tst.b   NET_XPORT.l
        beq.s   .mi_midi
        jmp     EXT_ADDR+$20            ; ext_rs232_init
.mi_midi:
        tst.b   NET_RS_ON.l
        beq.s   .mi_nrs
        jsr     EXT_ADDR+$28            ; disable MFP USART IRQs
        clr.b   NET_RS_ON.l
.mi_nrs:
        move.b  #$03,$fffffc04.w        ; MIDI ACIA master reset
        move.b  #$95,$fffffc04.w        ; /16 (31250 baud), 8N1, RX IRQ enabled
.md_dr: btst    #0,$fffffc04.w
        beq.s   .md_ok
        move.b  $fffffc06.w,d0
        bra.s   .md_dr
.md_ok: clr.b   NET_RX_ST.l
        clr.w   NET_RX_CNT.l
        clr.w   NET_TX_DIV.l
        clr.b   NET_UART_W.l
        clr.b   NET_UART_R.l
        tst.b   NET_MIDI_ON.l
        bne.s   .md_dn
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        move.l  $0118.w,NET_OLD_V118.l
        lea     midi_rx_isr(pc),a0
        move.l  a0,$0118.w
        st      NET_MIDI_ON.l
        move.w  (a7)+,sr
.md_dn: rts

midi_rx_isr:
.mri_top:
        btst    #7,$fffffc04.w          ; MIDI ACIA IRQ?
        beq.s   .mri_ik
        movem.l d0-d1/a0,-(a7)
.mri_l: move.b  $fffffc06.w,d0
        moveq   #0,d1
        move.b  NET_UART_W.l,d1
        lea     NET_UART_BUF.l,a0
        move.b  d0,0(a0,d1.w)
        addq.b  #1,NET_UART_W.l
        btst    #7,$fffffc04.w
        bne.s   .mri_l
        movem.l (a7)+,d0-d1/a0
.mri_ik:
        btst    #7,$fffffc00.w          ; IKBD ACIA IRQ?
        beq.s   .mri_chk
        tst.b   IS_030.l
        beq.s   .mri_68k
        clr.w   -(a7)                   ; 68010+ format-0 exception frame
.mri_68k:
        pea     .mri_chk(pc)
        move.w  sr,-(a7)
        move.l  NET_OLD_V118.l,-(a7)
        rts
.mri_chk:
        btst    #4,$fffffa01.w          ; GPIP4 still low (another byte arrived)?
        beq.s   .mri_top
        bclr    #6,$fffffa11.w          ; clear MFP ISRB bit 6
        rte

; d0.b = byte to send
midi_tx_byte:
        tst.b   NET_XPORT.l
        beq.s   .mt_w
        jmp     EXT_ADDR+$24            ; ext_rs232_tx
.mt_w:  btst    #1,$fffffc04.w
        beq.s   .mt_w
        move.b  d0,$fffffc06.w
        rts

; d0.b = type, d1.b = len, a0 = payload ptr (uses NET_NODE_ID as SRC_NODE)
midi_tx_pkt:
        movem.l d0-d4/a0,-(a7)
        move.b  NET_NODE_ID.l,d4
midi_tx_go:
        move.b  d0,d2                   ; type
        move.b  d1,d3                   ; len
        move.b  #$a5,d0
        bsr.s   midi_tx_byte
        move.b  #$5a,d0
        bsr.s   midi_tx_byte
        move.b  d4,d0                   ; SRC_NODE
        bsr.s   midi_tx_byte
        move.b  d2,d0                   ; TYPE
        bsr.s   midi_tx_byte
        move.b  d3,d0                   ; LEN
        bsr.s   midi_tx_byte
        eor.b   d4,d3
        eor.b   d2,d3                   ; running XOR = src ^ type ^ len
        moveq   #0,d2
        move.b  d1,d2
        beq.s   .mtp_cs
        subq.w  #1,d2
.mtp_l: move.b  (a0)+,d0
        eor.b   d0,d3
        bsr.s   midi_tx_byte
        dbra    d2,.mtp_l
.mtp_cs:
        move.b  d3,d0
        bsr.s   midi_tx_byte
        movem.l (a7)+,d0-d4/a0
        rts

; Forward received packet (NET_RX_SRC, NET_RX_TYPE, NET_RX_LEN, NET_RX_BUF)
midi_fwd_pkt:
        movem.l d0-d4/a0,-(a7)
        move.b  NET_RX_SRC.l,d4
        move.b  NET_RX_TYPE.l,d0
        move.b  NET_RX_LEN.l,d1
        lea     NET_RX_BUF.l,a0
        bra.s   midi_tx_go

; Non-blocking poll: returns Z=1 with d0.b=type, d1.b=len, a0=NET_RX_BUF on packet; Z=0 if none
midi_rx_poll:
.mr_lp: moveq   #0,d1
        move.b  NET_UART_R.l,d1
        cmp.b   NET_UART_W.l,d1
        beq.w   .mr_none
        lea     NET_UART_BUF.l,a0
        move.b  0(a0,d1.w),d0
        addq.b  #1,NET_UART_R.l
        moveq   #0,d1
        move.b  NET_RX_ST.l,d1
        beq.w   .mr_s0
        cmpi.b  #1,d1
        beq.w   .mr_s1
        cmpi.b  #2,d1
        beq.w   .mr_s2
        cmpi.b  #3,d1
        beq.w   .mr_s3
        cmpi.b  #4,d1
        beq.w   .mr_s4
        cmpi.b  #5,d1
        beq.w   .mr_s5
        ; state 6: verify XOR checksum & ring routing
        clr.b   NET_RX_ST.l
        cmp.b   NET_RX_XOR.l,d0
        bne.s   .mr_lp
        move.b  NET_RX_SRC.l,d2
        cmpi.b  #$ff,d2
        beq.s   .mr_unass
        cmp.b   NET_NODE_ID.l,d2
        beq.s   .mr_lp                  ; own packet completed ring -> absorb
        tst.b   NET_XPORT.l
        bne.s   .mr_disp                ; RS-232 point-to-point: no ring forward
        bsr.w   midi_fwd_pkt            ; forward around ring
        bra.s   .mr_disp
.mr_unass:
        ; Unassigned PKT_JOIN_REQ: check own nonce, else Host absorbs or Client forwards
        moveq   #0,d2
        move.b  NET_RX_BUF+1.l,d2
        lsl.w   #8,d2
        move.b  NET_RX_BUF.l,d2
        cmp.w   NET_NONCE.l,d2
        beq.w   .mr_lp                  ; own join req returned with no host -> absorb
        tst.b   NET_IS_HOST.l
        bne.s   .mr_disp                ; Host consumes without forwarding
        bsr.w   midi_fwd_pkt            ; Client forwards toward Host
        bra.w   .mr_lp
.mr_disp:
        addq.w  #1,NET_RX_CNT.l
        move.b  NET_RX_TYPE.l,d0
        move.b  NET_RX_LEN.l,d1
        lea     NET_RX_BUF.l,a0
        ori.b   #$04,ccr                ; Z=1
        rts
.mr_s0: cmpi.b  #$a5,d0
        bne.w   .mr_lp
        move.b  #1,NET_RX_ST.l
        bra.w   .mr_lp
.mr_s1: cmpi.b  #$5a,d0
        beq.s   .mr_s1_ok
        cmpi.b  #$a5,d0
        beq.w   .mr_lp
        clr.b   NET_RX_ST.l
        bra.w   .mr_lp
.mr_s1_ok:
        move.b  #2,NET_RX_ST.l
        bra.w   .mr_lp
.mr_s2: move.b  d0,NET_RX_SRC.l
        move.b  d0,NET_RX_XOR.l
        move.b  #3,NET_RX_ST.l
        bra.w   .mr_lp
.mr_s3: move.b  d0,NET_RX_TYPE.l
        eor.b   d0,NET_RX_XOR.l
        move.b  #4,NET_RX_ST.l
        bra.w   .mr_lp
.mr_s4: cmpi.b  #36,d0
        bls.s   .mr_s4_ok
        clr.b   NET_RX_ST.l
        bra.w   .mr_lp
.mr_s4_ok:
        move.b  d0,NET_RX_LEN.l
        eor.b   d0,NET_RX_XOR.l
        clr.b   NET_RX_POS.l
        tst.b   d0
        beq.s   .mr_s4_z
        move.b  #5,NET_RX_ST.l
        bra.w   .mr_lp
.mr_s4_z:
        move.b  #6,NET_RX_ST.l
        bra.w   .mr_lp
.mr_s5: moveq   #0,d1
        move.b  NET_RX_POS.l,d1
        lea     NET_RX_BUF.l,a0
        move.b  d0,0(a0,d1.w)
        eor.b   d0,NET_RX_XOR.l
        addq.b  #1,d1
        move.b  d1,NET_RX_POS.l
        cmp.b   NET_RX_LEN.l,d1
        blo.w   .mr_lp
        move.b  #6,NET_RX_ST.l
        bra.w   .mr_lp
.mr_none:
        andi.b  #$fb,ccr                ; Z=0
        rts

; $0d004c: net_poll_tick (replaces $00662e: jsr $22f0a.l)
net_poll_tick:
        jsr     $022f0a.l
        tst.b   NET_ACTIVE.l
        beq.w   .npt_done
        cmpi.w  #1,$017a74.l
        blo.w   .npt_done
        cmpi.w  #7,$017a74.l
        bhi.w   .npt_done

        movem.l d0-d7/a0-a6,-(a7)
        cmpi.w  #4,$017a74.l
        bne.s   .npt_rx
        ; Lock default speed & disable pause ("tough titties")
        move.w  #1,$017a88.l
        clr.w   $017a84.l
        clr.w   $00bf66.l
        tst.b   NET_ALLY_HOLD.l
        beq.s   .nah_ok
        subq.b  #1,NET_ALLY_HOLD.l
.nah_ok:
        tst.b   NET_LOCAL_HOLD.l
        beq.s   .npt_rx
        subq.b  #1,NET_LOCAL_HOLD.l

        ; Poll incoming RS-232 packets
.npt_rx:
        bsr.w   midi_rx_poll
        bne.w   .npt_tx
        cmpi.b  #3,d0                   ; PKT_TICK?
        beq.w   .np_tk
        cmpi.b  #5,d0                   ; PKT_PLACE?
        beq.w   .np_pl
        cmpi.b  #6,d0                   ; PKT_CMD?
        beq.w   .np_cm
        cmpi.b  #9,d0                   ; PKT_NEXT?
        beq.w   .np_nx
        cmpi.b  #10,d0                  ; PKT_PLAY?
        beq.w   .np_py
        cmpi.b  #11,d0                  ; PKT_SKIP?
        beq.w   .np_sk
        cmpi.b  #12,d0                  ; PKT_SYNC?
        beq.w   .np_sy
        cmpi.b  #13,d0                  ; PKT_ARMY?
        beq.w   .np_ar
        cmpi.b  #14,d0                  ; PKT_ELIM?
        beq.w   .np_el
        cmpi.b  #15,d0                  ; PKT_SETUP?
        beq.w   .np_su
        cmpi.b  #4,d0                   ; PKT_CHAT?
        bne.s   .npt_rx
        jsr     $0cf708.l
        bra.w   .npt_rx
.np_pl:
        move.b  (a0),d2                 ; d2 = sec_idx
        cmpi.b  #16,d2
        bhs.w   .npt_rx
        move.b  2(a0),d3
.np_pl_g:
        andi.w  #3,d3                   ; d3 = god_id (0..3)
        move.b  1(a0),d0                ; d0 = men
        bne.s   .np_pl1
        moveq   #1,d0
.np_pl1:
        lsl.w   #2,d3
        lea     NET_PL_Q.l,a1
        adda.w  d3,a1
        st      (a1)+                   ; pending = $ff
        move.b  d2,(a1)+                ; sec_idx
        move.b  d0,(a1)+                ; men
        lsr.w   #2,d3
        move.b  d3,(a1)                 ; god_id
        st      NET_PEER_PLACED.l
        bra.w   .npt_rx
.np_cm:
        cmpi.w  #4,$017a74.l
        bne.w   .npt_rx
        bsr.w   net_exec_cmd
        bra.w   .npt_rx
.np_nx:
        cmpi.b  #8,d1
        blo.w   .npt_rx
        move.b  (a0),NET_NEXT_ISL.l
        move.b  1(a0),NET_NEXT_EPOCH.l
        move.b  2(a0),NET_NEXT_AE8.l
        move.b  3(a0),NET_NEXT_AE8+1.l
        move.b  4(a0),NET_NEXT_AE8+2.l
        move.b  5(a0),NET_NEXT_AEC.l
        move.b  6(a0),d0
        lsl.w   #8,d0
        move.b  7(a0),d0
        move.w  d0,NET_NEXT_SEED.l
        st      NET_NEXT_PEND.l
        bra.w   .npt_rx
.np_py:
        cmpi.b  #1,d1
        blo.w   .npt_rx
        move.b  (a0),NET_PLAY_ISL.l
        st      NET_PLAY_PEND.l
        bra.w   .npt_rx
.np_sk:
        st      NET_SKIP_PEND.l
        bra.w   .npt_rx
.np_tk:
        cmpi.w  #4,$017a74.l
        bne.w   .npt_rx
        tst.b   NET_IS_HOST.l
        bne.w   .npt_rx
        cmpi.b  #8,d1
        blo.w   .npt_rx
        tst.b   NET_ALLY_HOLD.l
        bne.w   .npt_rx
        move.b  (a0),d0
        cmp.b   $678e.w,d0
        bne.s   .np_tk_s
        move.b  1(a0),d0
        cmp.b   $678f.w,d0
        bne.s   .np_tk_s
        move.b  2(a0),d0
        cmp.b   $6790.w,d0
        bne.s   .np_tk_s
        move.b  3(a0),d0
        cmp.b   $6791.w,d0
        bne.s   .np_tk_s
        move.b  4(a0),d0
        cmp.b   $6792.w,d0
        bne.s   .np_tk_s
        move.b  5(a0),d0
        cmp.b   $6793.w,d0
        beq.w   .npt_rx
.np_tk_s:
        move.b  (a0),$678e.w
        move.b  1(a0),$678f.w
        move.b  2(a0),$6790.w
        move.b  3(a0),$6791.w
        move.b  4(a0),$6792.w
        move.b  5(a0),$6793.w
        move.l  $678e.w,NET_ALLY_CACHE.l
        move.w  $6792.w,NET_ALLY_CACHE+4.l
        move.w  #2,$63ce.w
        bra.w   .npt_rx
.np_sy:
        cmpi.w  #4,$017a74.l
        bne.w   .npt_rx
        cmpi.b  #15,d1
        blo.w   .npt_rx
        bsr.w   net_apply_sync
        bra.w   .npt_rx
.np_ar:
        cmpi.w  #4,$017a74.l
        bne.w   .npt_rx
        cmpi.b  #13,d1
        blo.w   .npt_rx
        bsr.w   net_apply_army
        bra.w   .npt_rx
.np_el:
        cmpi.w  #4,$017a74.l
        bne.w   .npt_rx
        tst.b   NET_IS_HOST.l
        bne.w   .npt_rx
        cmpi.b  #1,d1
        blo.w   .npt_rx
        moveq   #0,d1
        move.b  (a0),d1
        cmpi.b  #4,d1
        bhs.w   .npt_rx
        btst    d1,$00882e.l
        beq.w   .npt_rx
        bclr    d1,$00882e.l
        move.w  d1,d0
        jsr     $0069f0.w
        move.w  #2,$63cc.w
        subq.w  #1,$00882c.l
        cmp.w   $6386.w,d1
        bne.s   .np_el_w
        jsr     $01830a.l
        bra.w   .npt_rx
.np_el_w:
        cmpi.w  #1,$00882c.l
        bne.w   .npt_rx
        move.w  $6386.w,d0
        btst    d0,$00882e.l
        beq.w   .npt_rx
        jsr     $018262.l
        bra.w   .npt_rx
.np_su:
        st      NET_SETUP_PEND.l
        bra.w   .npt_rx

.npt_tx:
        cmpi.w  #2,$017a74.l
        bne.s   .npt_chk4
        tst.b   NET_PEER_PLACED.l
        beq.s   .npt_chk4
        bsr.w   net_apply_peer_place
.npt_chk4:
        cmpi.w  #4,$017a74.l
        bne.w   .npt_pop
        tst.b   NET_IS_HOST.l
        beq.w   .npt_chat
        addq.w  #1,NET_TX_DIV.l
        cmpi.w  #12,NET_TX_DIV.l
        blo.w   .npt_chat
        clr.w   NET_TX_DIV.l
        lea     NET_TX_BUF.l,a0
        move.b  $678e.w,(a0)
        move.b  $678f.w,1(a0)
        move.b  $6790.w,2(a0)
        move.b  $6791.w,3(a0)
        move.b  $6792.w,4(a0)
        move.b  $6793.w,5(a0)
        move.b  $00882e.l,6(a0)
        move.b  $00882c+1.l,7(a0)
        moveq   #3,d0                   ; PKT_TICK (8B Host canonical pacts)
        moveq   #8,d1
        bsr.w   midi_tx_pkt

        ; Rolling Host->Follower sector & army sync (PKT_SYNC = 12, PKT_ARMY = 13)
        moveq   #0,d3
        move.b  NET_SYNC_SEC.l,d3
        moveq   #15,d4
.ns_nxt:
        andi.w  #15,d3
        move.w  d3,d0
        bsr.w   sec_idx_to_ptr
        addq.w  #1,d3
        btst    #7,$0448(a0)
        dbne    d4,.ns_nxt
        andi.b  #15,d3
        move.b  d3,NET_SYNC_SEC.l
        btst    #7,$0448(a0)
        beq.w   .npt_chat
        subq.w  #1,d3
        andi.w  #15,d3                  ; d3 = sec_idx
        movea.l a0,a2                   ; a2 = sec_ptr
        bsr.w   net_tx_sec_sync

.npt_chat:
        cmpi.w  #4,$017a74.l
        bne.s   .npt_crst
        jsr     $0cf70c.l
        bra.s   .npt_pop
.npt_crst:
        jsr     $0cf710.l

.npt_pop:
        movem.l (a7)+,d0-d7/a0-a6
.npt_done:
        rts

; $0d0050: net_is_human_sec (replaces $00c0d8..$00c0df; returns Z=1 if human-owned)
net_is_human_sec:
        move.w  $6386.w,d1
        cmp.w   $3fe(a0),d1
        beq.s   .nih_y
        tst.b   NET_ACTIVE.l
        beq.s   .nih_n
        tst.b   NET_IS_HOST.l
        beq.s   .nih_y                  ; Follower skips all State 4 AI sector ticks
        move.w  $3fe(a0),d1
        cmpi.w  #4,d1
        bhs.s   .nih_n
        btst    d1,NET_HUMAN_MASK.l
        bne.s   .nih_y
.nih_n: andi.b  #$fb,ccr
        rts
.nih_y: ori.b   #$04,ccr
        rts

; $0d0054: net_dip_check (replaces $00c9a0; d7 = god_id)
net_dip_check:
        cmp.w   $6386.w,d7
        beq.s   .nd_skip
        tst.b   NET_ACTIVE.l
        beq.s   .nd_ai
        tst.b   NET_IS_HOST.l
        beq.s   .nd_skip                ; Follower skips State 4 AI diplomacy
        cmpi.w  #4,d7
        bhs.s   .nd_ai
        btst    d7,NET_HUMAN_MASK.l
        bne.s   .nd_skip
.nd_ai: jmp     $00c9a8.l
.nd_skip:
        jmp     $00cac2.l

; $0d0058: net_dt_check (replaces $00f012; d1 = god_id)
net_dt_check:
        cmp.w   $6386.w,d1
        beq.s   .ndt_h
        tst.b   NET_ACTIVE.l
        beq.s   .ndt_ai
        cmpi.w  #4,d1
        bhs.s   .ndt_ai
        btst    d1,NET_HUMAN_MASK.l
        bne.s   .ndt_h
.ndt_ai:
        jmp     $00f01a.l
.ndt_h: jmp     $00f032.l

; ---- Phase 6b: Active Gods, Placement Sync, and Live Command Sync ----
; $0d005c: net_fix_gods (replaces $0189ee: move.b d2,$882e.l)
net_fix_gods:
        tst.b   NET_ACTIVE.l
        bne.s   .nfg_2p
        move.b  d2,$00882e.l
        rts
.nfg_2p:
        movem.l d0-d3/a1,-(a7)
        move.b  NET_HUMAN_MASK.l,d2
        move.w  $00882c.l,d1
        moveq   #0,d0
        move.b  NET_NUM_PL.l,d0
        sub.w   d0,d1
        ble.s   .nfg_st
        subq.w  #1,d1
        move.w  $017a78.l,d0
        ext.l   d0
        divu.w  #3,d0
        swap    d0
        lsl.w   #2,d0
        lea     $017a8e.l,a1
        movea.l 0(a1,d0.w),a1
.nfg_lp:
        move.w  (a1)+,d0
        btst    d0,d2
        bne.s   .nfg_lp
        bset    d0,d2
        dbra    d1,.nfg_lp
.nfg_st:
        move.b  d2,$00882e.l
        movem.l (a7)+,d0-d3/a1
        rts

; Helper: a0 = sector ptr -> d0.w = 0..15 (or -1)
sec_ptr_to_idx:
        movem.l d1/a1,-(a7)
        lea     $022f8e.l,a1
        moveq   #0,d0
.spti_l:
        cmpa.l  (a1)+,a0
        beq.s   .spti_f
        addq.w  #1,d0
        cmpi.w  #16,d0
        blo.s   .spti_l
        moveq   #-1,d0
.spti_f:
        movem.l (a7)+,d1/a1
        rts

; Helper: d0.w = 0..15 -> a0 = sector ptr
sec_idx_to_ptr:
        move.l  d0,-(a7)
        andi.w  #15,d0
        lsl.w   #2,d0
        lea     $022f8e.l,a0
        movea.l 0(a0,d0.w),a0
        move.l  (a7)+,d0
        rts

; Helper: clear 4-slot State 2 placement queue
net_clr_plq:
        clr.l   NET_PL_Q.l
        clr.l   NET_PL_Q+4.l
        clr.l   NET_PL_Q+8.l
        clr.l   NET_PL_Q+12.l
        clr.l   NET_ALLY_CACHE.l
        clr.w   NET_ALLY_CACHE+4.l
        clr.b   NET_ALLY_ANS.l
        clr.b   NET_SYNC_SEC.l
        clr.b   NET_ALLY_HOLD.l
        clr.b   NET_LOCAL_HOLD.l
        clr.b   NET_SETUP_PEND.l
        rts

; Helper: drain all pending PKT_PLACE (5) slots in NET_PL_Q (fastest fingers + Host AI auth)
net_apply_peer_place:
        movem.l d0-d3/d7/a0-a1,-(a7)
        clr.b   NET_PEER_PLACED.l
        lea     NET_PL_Q.l,a1
        moveq   #3,d3
.napp_lp:
        tst.b   (a1)
        beq.w   .napp_nx
        clr.b   (a1)
        moveq   #0,d0
        move.b  3(a1),d0                ; god_id
        cmp.w   $6386.w,d0
        beq.w   .napp_nx                ; ignore self-echo
        moveq   #0,d1
        move.b  1(a1),d1                ; sec_idx
        andi.w  #15,d1
        move.l  d0,d2                   ; save god_id
        move.w  d1,d0
        bsr.w   sec_idx_to_ptr          ; a0 = sector ptr
        btst    #7,$448(a0)
        beq.s   .napp_nx
        cmpi.w  #4,$03fe(a0)
        beq.s   .napp_pl
        move.w  $6386.w,d1
        cmp.w   $03fe(a0),d1
        bne.s   .napp_nx
        ; Collision on same sector: Host wins, Guest is evicted
        tst.b   NET_IS_HOST.l
        beq.s   .napp_ev
        move.l  a0,-(a7)
        lea     NET_TX_BUF.l,a0
        move.b  1(a1),(a0)
        move.w  $017aca.l,d0
        move.b  d0,1(a0)
        move.b  d1,2(a0)                ; Host god_id
        moveq   #5,d0
        moveq   #3,d1
        bsr.w   midi_tx_pkt
        movea.l (a7)+,a0
        bra.s   .napp_nx
.napp_ev:
        bclr    d1,$018dd2.l
        move.w  #1,$018dce.l
.napp_pl:
        moveq   #0,d7
        move.b  2(a1),d7                ; men
        bne.s   .napp_m1
        moveq   #1,d7
.napp_m1:
        subq.w  #1,d7
        move.w  d2,d0                   ; god_id
        jsr     $018cb6.l
        bset    d0,$018dd2.l
        move.w  #2,$63ce.w
        moveq   #0,d0
        jsr     $0ce808.l
.napp_nx:
        addq.l  #4,a1
        dbra    d3,.napp_lp
        movem.l (a7)+,d0-d3/d7/a0-a1
        rts

; $0d0060: net_place_turn (replaces $019d2a..$019d31) - Host-authoritative AI placement
net_place_turn:
        tst.b   NET_ACTIVE.l
        beq.w   .npt_1p
        tst.b   NET_PEER_PLACED.l
        beq.s   .npt_chk_h
        bsr.w   net_apply_peer_place
.npt_chk_h:
        ; Hold all AI placements until BOTH humans have placed
        move.w  $6386.w,d0
        btst    d0,$018dd2.l
        bne.s   .npt_chk_p
        subq.l  #2,$018dca.l
        move.w  #1,$018dce.l            ; allow local human to place immediately
        jmp     $019e46.l
.npt_chk_p:
        move.b  $018dd2.l,d0
        and.b   NET_HUMAN_MASK.l,d0
        cmp.b   NET_HUMAN_MASK.l,d0
        beq.s   .npt_both
        subq.l  #2,$018dca.l            ; wait for all humans before any AI places
        jmp     $019e46.l
.npt_both:
        btst    d1,$018dd2.l            ; already placed (human or received AI)?
        beq.s   .npt_need
        jmp     $019e46.l
.npt_need:
        tst.b   NET_IS_HOST.l
        bne.s   .npt_ai                 ; Host decides & broadcasts via net_ai_place_send
        subq.l  #2,$018dca.l            ; Guest waits for Host's PKT_PLACE
        jmp     $019e46.l
.npt_1p:
        cmp.w   $6386.w,d1
        beq.s   .npt_loc
.npt_ai:
        jmp     $019d3e.l
.npt_loc:
        jmp     $019d32.l

; $0d0094: net_place_send (replaces $019e2c: jsr $018cb6.l)
net_place_send:
        jsr     $018cb6.l
        tst.b   NET_ACTIVE.l
        beq.s   .nps_dn
        movem.l d0-d1/a0,-(a7)
        bsr.w   sec_ptr_to_idx
        lea     NET_TX_BUF.l,a0
        move.b  d0,(a0)
        move.w  $017aca.l,d0
        move.b  d0,1(a0)
        move.w  $6386.w,d0
        move.b  d0,2(a0)
        moveq   #5,d0                   ; PKT_PLACE (3 bytes: sec, men, god)
        moveq   #3,d1
        bsr.w   midi_tx_pkt
        movem.l (a7)+,d0-d1/a0
.nps_dn:
        rts

; $0d00c4: net_ai_place_send (replaces $019dcc: jsr $018cb6.l)
net_ai_place_send:
        jsr     $018cb6.l
        tst.b   NET_ACTIVE.l
        beq.s   .naps_dn
        tst.b   NET_IS_HOST.l
        beq.s   .naps_dn
        movem.l d0-d2/a0,-(a7)
        move.b  d0,d2                   ; AI god_id
        bsr.w   sec_ptr_to_idx
        lea     NET_TX_BUF.l,a0
        move.b  d0,(a0)
        move.w  d7,d0
        addq.w  #1,d0
        move.b  d0,1(a0)
        move.b  d2,2(a0)
        moveq   #5,d0                   ; PKT_PLACE (3 bytes: sec, men, god)
        moveq   #3,d1
        bsr.w   midi_tx_pkt
        movem.l (a7)+,d0-d2/a0
.naps_dn:
        rts

; $0d0098: net_evac_ai (replaces $011698..$01169f)
net_evac_ai:
        cmp.w   $6386.w,d0
        beq.s   .nea_sk
        tst.b   NET_ACTIVE.l
        beq.s   .nea_ai
        tst.b   NET_IS_HOST.l
        beq.s   .nea_sk                 ; Follower skips AI evacuation
        cmpi.w  #4,d0
        bhs.s   .nea_ai
        btst    d0,NET_HUMAN_MASK.l
        bne.s   .nea_sk
.nea_ai:
        jmp     $0116a0.l
.nea_sk:
        jmp     $0116d8.l

; ---- UI Command Wrappers (PKT_CMD = 6) ----
; Helper: send NET_TX_BUF with len d1.b as PKT_CMD (6)
net_send_txbuf:
        lea     NET_TX_BUF.l,a0
        moveq   #6,d0
        bra.w   midi_tx_pkt

; $0d0064: cmd 1 (bldg men: a0=sec, d0=men, d1=bldg)
net_cmd_bldg:
        jsr     $00f29a.l
        tst.b   NET_ACTIVE.l
        beq.s   .ncb_dn
        movem.l d0-d1/a0-a1,-(a7)
        move.w  d0,d1
        bsr.w   sec_ptr_to_idx
        lea     NET_TX_BUF.l,a1
        move.b  #1,(a1)
        move.b  d0,1(a1)
        move.l  4(a7),d0                ; saved d1
        move.b  d0,2(a1)
        move.w  d1,d0
        lsr.w   #8,d0
        move.b  d0,3(a1)
        move.b  d1,4(a1)
        moveq   #5,d1
        bsr.s   net_send_txbuf
        movem.l (a7)+,d0-d1/a0-a1
.ncb_dn:
        rts

; $0d0068: cmd 2 (mine men: a0=sec, d0=men, d1=slot)
net_cmd_mine:
        jsr     $00f306.l
        tst.b   NET_ACTIVE.l
        beq.s   .ncm_dn
        movem.l d0-d1/a0-a1,-(a7)
        move.w  d0,d1
        bsr.w   sec_ptr_to_idx
        lea     NET_TX_BUF.l,a1
        move.b  #2,(a1)
        move.b  d0,1(a1)
        move.l  4(a7),d0                ; saved d1
        move.b  d0,2(a1)
        move.w  d1,d0
        lsr.w   #8,d0
        move.b  d0,3(a1)
        move.b  d1,4(a1)
        moveq   #5,d1
        bsr.w   net_send_txbuf
        movem.l (a7)+,d0-d1/a0-a1
.ncm_dn:
        rts

; $0d006c: cmd 3 (research: a0=sec, d0=men, d1=cat, d2=item)
net_cmd_res:
        jsr     $00f34e.l
        tst.b   NET_ACTIVE.l
        beq.s   .ncr_dn
        movem.l d0-d2/a0-a1,-(a7)
        move.w  d0,d2
        bsr.w   sec_ptr_to_idx
        lea     NET_TX_BUF.l,a1
        move.b  #3,(a1)
        move.b  d0,1(a1)
        move.l  4(a7),d0                ; saved d1
        move.b  d0,2(a1)
        move.l  8(a7),d0                ; saved d2
        move.b  d0,3(a1)
        move.w  d2,d0
        lsr.w   #8,d0
        move.b  d0,4(a1)
        move.b  d2,5(a1)
        moveq   #6,d1
        bsr.w   net_send_txbuf
        movem.l (a7)+,d0-d2/a0-a1
.ncr_dn:
        rts

; $0d0070: cmd 4 (manuf: a0=sec, d0=men, d1=cat, d2=item, d3=amt)
net_cmd_manuf:
        jsr     $00f3d6.l
        tst.b   NET_ACTIVE.l
        beq.s   .ncf_dn
        movem.l d0-d3/a0-a1,-(a7)
        move.w  d0,d2
        bsr.w   sec_ptr_to_idx
        lea     NET_TX_BUF.l,a1
        move.b  #4,(a1)
        move.b  d0,1(a1)
        move.l  4(a7),d0                ; saved d1
        move.b  d0,2(a1)
        move.l  8(a7),d0                ; saved d2
        move.b  d0,3(a1)
        move.w  d2,d0
        lsr.w   #8,d0
        move.b  d0,4(a1)
        move.b  d2,5(a1)
        move.l  12(a7),d0               ; saved d3
        move.b  d0,6(a1)
        moveq   #7,d1
        bsr.w   net_send_txbuf
        movem.l (a7)+,d0-d3/a0-a1
.ncf_dn:
        rts

; $0d0074: cmd 5 (remdef: a0=sec, d0=slot, d1=bldg)
net_cmd_remdef:
        jsr     $011542.l
        tst.b   NET_ACTIVE.l
        beq.s   .ncrd_dn
        movem.l d0-d1/a0-a1,-(a7)
        move.w  d0,d1
        bsr.w   sec_ptr_to_idx
        lea     NET_TX_BUF.l,a1
        move.b  #5,(a1)
        move.b  d0,1(a1)
        move.b  d1,2(a1)
        move.l  4(a7),d0                ; saved d1
        move.b  d0,3(a1)
        moveq   #4,d1
        bsr.w   net_send_txbuf
        movem.l (a7)+,d0-d1/a0-a1
.ncrd_dn:
        rts

; $0d0078: cmd 6 (adddef: a0=sec, d0=slot, d1=bldg, d2=shield_id)
net_cmd_adddef:
        jsr     $011cdc.l
        tst.b   NET_ACTIVE.l
        beq.s   .ncad_dn
        movem.l d0-d2/a0-a1,-(a7)
        move.w  d0,d2
        bsr.w   sec_ptr_to_idx
        lea     NET_TX_BUF.l,a1
        move.b  #6,(a1)
        move.b  d0,1(a1)
        move.b  d2,2(a1)
        move.l  4(a7),d0                ; saved d1
        move.b  d0,3(a1)
        move.l  8(a7),d0                ; saved d2
        move.b  d0,4(a1)
        moveq   #5,d1
        bsr.w   net_send_txbuf
        movem.l (a7)+,d0-d2/a0-a1
.ncad_dn:
        rts

; $0d007c: cmd 7 (repair: a0=sec, d0=amt, d1=bldg, d2=elem; preserves d0.l!)
net_cmd_repair:
        move.l  d0,-(a7)                ; save original amt
        jsr     $011c84.l
        tst.b   NET_ACTIVE.l
        beq.s   .ncrp_dn
        movem.l d0-d2/a0-a1,-(a7)
        bsr.w   sec_ptr_to_idx
        lea     NET_TX_BUF.l,a1
        move.b  #7,(a1)
        move.b  d0,1(a1)
        move.l  4(a7),d0                ; saved d1
        move.b  d0,2(a1)
        move.l  8(a7),d0                ; saved d2
        move.b  d0,3(a1)
        move.l  20(a7),d0               ; original amt before jsr
        move.b  d0,4(a1)
        moveq   #5,d1
        bsr.w   net_send_txbuf
        movem.l (a7)+,d0-d2/a0-a1
.ncrp_dn:
        addq.l  #4,a7
        tst.l   d0
        rts

; $0d0080: cmd 8 (trash bp: a0=sec, d1=cat, d2=item)
net_cmd_trash:
        jsr     $00924e.l
        tst.b   NET_ACTIVE.l
        beq.s   .nct_dn
        movem.l d0-d2/a0-a1,-(a7)
        bsr.w   sec_ptr_to_idx
        lea     NET_TX_BUF.l,a1
        move.b  #8,(a1)
        move.b  d0,1(a1)
        move.b  d1,2(a1)
        move.b  d2,3(a1)
        moveq   #4,d1
        bsr.w   net_send_txbuf
        tst.b   NET_IS_HOST.l
        bne.s   .ncra_p
        move.b  #40,NET_LOCAL_HOLD.l
.ncra_p:
        movem.l (a7)+,d0-d2/a0-a1
.nct_dn:
        rts

; $0d0084: cmd 9 (evacuate: a0=sec)
net_cmd_evac:
        jsr     $01120c.l
        tst.b   NET_ACTIVE.l
        beq.s   .nce_dn
        movem.l d0-d1/a0-a1,-(a7)
        bsr.w   sec_ptr_to_idx
        lea     NET_TX_BUF.l,a1
        move.b  #9,(a1)
        move.b  d0,1(a1)
        moveq   #2,d1
        bsr.w   net_send_txbuf
        movem.l (a7)+,d0-d1/a0-a1
.nce_dn:
        rts

; $0d0088: cmd 10 (deploy from tower: a0=dst, d0=god, a1=army_11B, a2=src; preserves Z!)
; Note: $01192e subtracts deployed counts from (a1)[0..10], so snapshot (a1) BEFORE calling it!
net_cmd_deploy:
        tst.b   NET_ACTIVE.l
        bne.s   .ncd_2p
        jmp     $01192e.l
.ncd_2p:
        suba.l  #12,a7
        move.b  d0,11(a7)               ; save god_id in unused 12th byte
        move.w  d0,-(a7)
        moveq   #10,d0
.ncd_sn:
        move.b  0(a1,d0.w),2(a7,d0.w)
        dbra    d0,.ncd_sn
        move.w  (a7)+,d0
        jsr     $01192e.l
        move.w  sr,-(a7)                ; 2(a7) = snapshot[0..10]
        movem.l d0-d3/a0-a2,-(a7)       ; 7*4 = 28 bytes; sr=28(a7), snap=30(a7)
        moveq   #0,d3                   ; non-zero deployed flag
        tst.b   30+8(a7)                ; nuke launch ($011942 doesn't subtract (a1))?
        beq.s   .ncd_df
        btst    #2,29(a7)               ; Z=1 means launch succeeded
        beq.s   .ncd_no
        lea     NET_TX_BUF+3.l,a0
        moveq   #10,d1
.ncd_nk:
        move.b  30(a7,d1.w),0(a0,d1.w)
        dbra    d1,.ncd_nk
        moveq   #1,d3
        bra.s   .ncd_tx
.ncd_df:
        lea     NET_TX_BUF+3.l,a0
        moveq   #10,d1
.ncd_dl:
        move.b  30(a7,d1.w),d0
        sub.b   0(a1,d1.w),d0
        move.b  d0,0(a0,d1.w)
        or.b    d0,d3
        dbra    d1,.ncd_dl
        tst.b   d3
        beq.s   .ncd_no
.ncd_tx:
        movea.l 16(a7),a0               ; saved a0 (dst_sec)
        bsr.w   sec_ptr_to_idx
        move.w  d0,d2                   ; dst_idx
        moveq   #-1,d0
        cmpa.l  #-1,a2
        beq.s   .ncd_s2
        movea.l a2,a0                   ; src_sec
        bsr.w   sec_ptr_to_idx          ; src_idx
.ncd_s2:
        lea     NET_TX_BUF.l,a0
        move.b  #10,(a0)
        move.b  d2,1(a0)
        move.b  d0,2(a0)
        move.b  41(a7),14(a0)           ; god_id
        moveq   #15,d1
        bsr.w   net_send_txbuf
        tst.b   NET_IS_HOST.l
        bne.s   .ncd_no
        move.b  #40,NET_LOCAL_HOLD.l
.ncd_no:
        movem.l (a7)+,d0-d3/a0-a2
        move.w  (a7)+,ccr
        adda.l  #12,a7
        rts

; $0d008c: cmd 11 (move army on map: a0=dst, d0=god, a1=army_11B, a2=src; preserves Z!)
net_cmd_move:
        tst.b   NET_ACTIVE.l
        bne.s   .ncmv_2p
        jmp     $01192e.l
.ncmv_2p:
        suba.l  #12,a7
        move.b  d0,11(a7)               ; save god_id in unused 12th byte
        move.w  d0,-(a7)
        moveq   #10,d0
.ncmv_sn:
        move.b  0(a1,d0.w),2(a7,d0.w)
        dbra    d0,.ncmv_sn
        move.w  (a7)+,d0
        jsr     $01192e.l
        move.w  sr,-(a7)                ; 2(a7) = snapshot[0..10]
        movem.l d0-d3/a0-a2,-(a7)       ; 7*4 = 28 bytes; sr=28(a7), snap=30(a7)
        moveq   #0,d3
        tst.b   30+8(a7)                ; nuke?
        beq.s   .ncmv_df
        btst    #2,29(a7)
        beq.s   .ncmv_no
        lea     NET_TX_BUF+3.l,a0
        moveq   #10,d1
.ncmv_nk:
        move.b  30(a7,d1.w),0(a0,d1.w)
        dbra    d1,.ncmv_nk
        moveq   #1,d3
        bra.s   .ncmv_tx
.ncmv_df:
        lea     NET_TX_BUF+3.l,a0
        moveq   #10,d1
.ncmv_dl:
        move.b  30(a7,d1.w),d0
        sub.b   0(a1,d1.w),d0
        move.b  d0,0(a0,d1.w)
        or.b    d0,d3
        dbra    d1,.ncmv_dl
        tst.b   d3
        beq.s   .ncmv_no
.ncmv_tx:
        movea.l 16(a7),a0               ; saved a0 (dst_sec)
        bsr.w   sec_ptr_to_idx
        move.w  d0,d2                   ; dst_idx
        movea.l a2,a0                   ; src_sec
        bsr.w   sec_ptr_to_idx          ; src_idx
        lea     NET_TX_BUF.l,a0
        move.b  #11,(a0)
        move.b  d2,1(a0)
        move.b  d0,2(a0)
        move.b  41(a7),14(a0)           ; god_id
        moveq   #15,d1
        bsr.w   net_send_txbuf
        tst.b   NET_IS_HOST.l
        bne.s   .ncmv_no
        move.b  #40,NET_LOCAL_HOLD.l
.ncmv_no:
        movem.l (a7)+,d0-d3/a0-a2
        move.w  (a7)+,ccr
        adda.l  #12,a7
        rts

; $0d0090: cmd 12 (return army: a0=dst, a1=army_11B, $e9fa.l=src)
net_cmd_retarmy:
        jsr     $0118c8.l
        tst.b   NET_ACTIVE.l
        beq.s   .ncra_dn
        movem.l d0-d2/a0-a1,-(a7)
        bsr.w   sec_ptr_to_idx
        move.w  d0,d2                   ; dst_idx
        movea.l $00e9fa.l,a0
        bsr.w   sec_ptr_to_idx          ; src_idx
        lea     NET_TX_BUF.l,a1
        move.b  #12,(a1)
        move.b  d2,1(a1)
        move.b  d0,2(a1)
        move.w  $6386.w,d0
        move.b  d0,3(a1)                ; god_id
        moveq   #4,d1
        bsr.w   net_send_txbuf
        tst.b   NET_IS_HOST.l
        bne.s   .ncra_p
        move.b  #40,NET_LOCAL_HOLD.l
.ncra_p:
        movem.l (a7)+,d0-d2/a0-a1
.ncra_dn:
        rts

; $0d00c8: Host AI retarmy (replaces $00d47a: jsr $0118c8.l; a0=sec, a1=army_11B)
net_cmd_ai_ret:
        jsr     $0118c8.l
        tst.b   NET_ACTIVE.l
        beq.s   .ncar_dn
        tst.b   NET_IS_HOST.l
        beq.s   .ncar_dn
        movem.l d0-d2/a0-a1,-(a7)
        move.w  $03fe(a0),d2            ; AI god_id
        bsr.w   sec_ptr_to_idx
        lea     NET_TX_BUF.l,a1
        move.b  #12,(a1)
        move.b  d0,1(a1)
        move.b  d0,2(a1)
        move.b  d2,3(a1)
        moveq   #4,d1
        bsr.w   net_send_txbuf
        tst.b   NET_IS_HOST.l
        bne.s   .ncra_p
        move.b  #40,NET_LOCAL_HOLD.l
.ncra_p:
        movem.l (a7)+,d0-d2/a0-a1
.ncar_dn:
        rts

; Execute incoming PKT_CMD (a0 = NET_RX_BUF, d1.b = len)
net_exec_cmd:
        movem.l d0-d7/a0-a6,-(a7)
        movea.l a0,a5                   ; a5 = pkt payload
        moveq   #0,d4
        move.b  (a5),d4                 ; cmd id 1..15
        beq.w   .nec_dn
        cmpi.b  #9,d4
        bhi.s   .nec_disp
        cmpi.b  #16,1(a5)
        bhs.w   .nec_dn
        moveq   #0,d0
        move.b  1(a5),d0
        bsr.w   sec_idx_to_ptr
        move.w  $6386.w,d0
        cmp.w   $03fe(a0),d0
        beq.w   .nec_dn                 ; never let remote cmd 1..9 touch local human's sector
        tst.b   NET_IS_HOST.l
        beq.s   .nec_disp
        move.w  $03fe(a0),d0
        cmpi.w  #4,d0
        bhs.w   .nec_dn
        btst    d0,NET_HUMAN_MASK.l
        beq.w   .nec_dn                 ; Host only accepts Client cmd 1..9 for human sectors
.nec_disp:
        cmpi.b  #1,d4
        beq.s   .nec_1
        cmpi.b  #2,d4
        beq.w   .nec_2
        cmpi.b  #3,d4
        beq.w   .nec_3
        cmpi.b  #4,d4
        beq.w   .nec_4
        cmpi.b  #5,d4
        beq.w   .nec_5
        cmpi.b  #6,d4
        beq.w   .nec_6
        cmpi.b  #7,d4
        beq.w   .nec_7
        cmpi.b  #8,d4
        beq.w   .nec_8
        cmpi.b  #9,d4
        beq.w   .nec_9
        cmpi.b  #10,d4
        beq.w   .nec_10
        cmpi.b  #11,d4
        beq.w   .nec_11
        cmpi.b  #12,d4
        beq.w   .nec_12
        cmpi.b  #13,d4
        beq.w   .nec_13
        cmpi.b  #14,d4
        beq.w   .nec_14
        cmpi.b  #15,d4
        beq.w   .nec_15
        bra.w   .nec_dn

.nec_1: moveq   #0,d0
        move.b  1(a5),d0
        bsr.w   sec_idx_to_ptr
        moveq   #0,d1
        move.b  2(a5),d1
        moveq   #0,d0
        move.b  3(a5),d0
        lsl.w   #8,d0
        move.b  4(a5),d0
        jsr     $00f29a.l
        bra.w   .nec_dn

.nec_2: moveq   #0,d0
        move.b  1(a5),d0
        bsr.w   sec_idx_to_ptr
        moveq   #0,d1
        move.b  2(a5),d1
        moveq   #0,d0
        move.b  3(a5),d0
        lsl.w   #8,d0
        move.b  4(a5),d0
        jsr     $00f306.l
        bra.w   .nec_dn

.nec_3: moveq   #0,d0
        move.b  1(a5),d0
        bsr.w   sec_idx_to_ptr
        moveq   #0,d1
        move.b  2(a5),d1
        moveq   #0,d2
        move.b  3(a5),d2
        moveq   #0,d0
        move.b  4(a5),d0
        lsl.w   #8,d0
        move.b  5(a5),d0
        jsr     $00f34e.l
        bra.w   .nec_dn

.nec_4: moveq   #0,d0
        move.b  1(a5),d0
        bsr.w   sec_idx_to_ptr
        moveq   #0,d1
        move.b  2(a5),d1
        moveq   #0,d2
        move.b  3(a5),d2
        moveq   #0,d3
        move.b  6(a5),d3
        moveq   #0,d0
        move.b  4(a5),d0
        lsl.w   #8,d0
        move.b  5(a5),d0
        jsr     $00f3d6.l
        bra.w   .nec_dn

.nec_5: moveq   #0,d0
        move.b  1(a5),d0
        bsr.w   sec_idx_to_ptr
        moveq   #0,d0
        move.b  2(a5),d0
        moveq   #0,d1
        move.b  3(a5),d1
        jsr     $011542.l
        bra.w   .nec_dn

.nec_6: moveq   #0,d0
        move.b  1(a5),d0
        bsr.w   sec_idx_to_ptr          ; a0 = sec
        moveq   #0,d2
        move.b  4(a5),d2                ; shield_id
        moveq   #1,d0
        moveq   #1,d1
        jsr     $008fec.l
        lea     $01036e.l,a1
        move.w  d2,d3
        add.w   d3,d3
        move.w  0(a1,d3.w),d3           ; men cost
        move.w  $406(a0),d0
        sub.w   d3,d0
        bcc.s   .nc6_m1
        moveq   #0,d0
.nc6_m1:
        jsr     $00f268.l
        sub.w   d3,$404(a0)
        bcc.s   .nc6_m2
        clr.w   $404(a0)
.nc6_m2:
        moveq   #0,d0
        move.b  2(a5),d0
        moveq   #0,d1
        move.b  3(a5),d1
        moveq   #0,d2
        move.b  4(a5),d2
        jsr     $011cdc.l
        bra.w   .nec_dn

.nec_7: moveq   #0,d0
        move.b  1(a5),d0
        bsr.w   sec_idx_to_ptr
        moveq   #0,d0
        move.b  4(a5),d0                ; amt
        moveq   #0,d1
        moveq   #0,d2
        move.b  3(a5),d2                ; elem
        jsr     $008fec.l
        moveq   #0,d0
        move.b  4(a5),d0
        moveq   #0,d1
        move.b  2(a5),d1
        moveq   #0,d2
        move.b  3(a5),d2
        jsr     $011c84.l
        bra.w   .nec_dn

.nec_8: moveq   #0,d0
        move.b  1(a5),d0
        bsr.w   sec_idx_to_ptr
        moveq   #0,d1
        move.b  2(a5),d1
        moveq   #0,d2
        move.b  3(a5),d2
        jsr     $00924e.l
        bra.w   .nec_dn

.nec_9: moveq   #0,d0
        move.b  1(a5),d0
        bsr.w   sec_idx_to_ptr
        jsr     $01120c.l
        bra.w   .nec_dn

.nec_10:
        cmpi.b  #16,1(a5)
        bhs.w   .nec_dn
        moveq   #0,d0
        move.b  14(a5),d0
        cmp.w   $6386.w,d0
        beq.w   .nec_dn
        lea     3(a5),a1                ; army_11B
        cmpi.b  #$ff,2(a5)
        beq.s   .nc10_go
        moveq   #0,d0
        move.b  2(a5),d0
        bsr.w   sec_idx_to_ptr          ; a0 = src_sec
        movea.l a0,a2
        jsr     $011810.l               ; d0 = total men
        move.w  $406(a2),d1
        sub.w   d0,d1
        bcc.s   .nc10_1
        moveq   #0,d1
.nc10_1:
        move.w  d0,-(a7)
        move.w  d1,d0
        movea.l a2,a0
        jsr     $00f268.l
        move.w  (a7)+,d0
        sub.w   d0,$404(a2)
        bcc.s   .nc10_2
        clr.w   $404(a2)
.nc10_2:
        moveq   #0,d2
.nc10_w:
        moveq   #0,d0
        move.b  0(a1,d2.w),d0
        beq.s   .nc10_nx
        moveq   #2,d1
        movea.l a2,a0
        jsr     $008fec.l
.nc10_nx:
        addq.w  #1,d2
        cmpi.w  #10,d2
        blo.s   .nc10_w
.nc10_go:
        moveq   #0,d0
        move.b  1(a5),d0
        bsr.w   sec_idx_to_ptr          ; a0 = dst_sec
        moveq   #0,d0
        move.b  14(a5),d0               ; god_id
        jsr     $00dd88.l               ; update visual army spawn if viewing dst_sec
        jsr     $01192e.l
        bra.w   .nec_dn

.nec_11:
        cmpi.b  #16,1(a5)
        bhs.w   .nec_dn
        cmpi.b  #16,2(a5)
        bhs.w   .nec_dn
        moveq   #0,d0
        move.b  14(a5),d0
        cmp.w   $6386.w,d0
        beq.w   .nec_dn
        suba.l  #12,a7
        movea.l a7,a1
        moveq   #0,d0
        move.b  2(a5),d0
        bsr.w   sec_idx_to_ptr          ; a0 = src_sec
        movea.l a0,a2
        moveq   #0,d0
        move.b  14(a5),d0               ; god_id
        jsr     $00dda8.l               ; update visual army despawn if viewing src_sec
        jsr     $011aca.l               ; extract src army into (a7)
        moveq   #0,d3                   ; non-zero remainder flag
        moveq   #10,d2
        lea     3(a5),a3
.nc11_s:
        move.b  0(a1,d2.w),d0
        sub.b   0(a3,d2.w),d0
        bcc.s   .nc11_ok
        moveq   #0,d0
.nc11_ok:
        move.b  d0,0(a1,d2.w)
        or.b    d0,d3
        dbra    d2,.nc11_s
        tst.b   d3
        beq.s   .nc11_mv
        movea.l a2,a0
        moveq   #0,d0
        move.b  14(a5),d0               ; god_id
        jsr     $01192e.l               ; return remainder to src_sec
.nc11_mv:
        moveq   #0,d0
        move.b  1(a5),d0
        bsr.w   sec_idx_to_ptr          ; a0 = dst_sec
        lea     3(a5),a1
        moveq   #0,d0
        move.b  14(a5),d0               ; god_id
        jsr     $00dd88.l               ; update visual army spawn if viewing dst_sec
        jsr     $01192e.l
        adda.l  #12,a7
        bra.w   .nec_dn

.nec_12:
        cmpi.b  #16,1(a5)
        bhs.w   .nec_dn
        cmpi.b  #16,2(a5)
        bhs.w   .nec_dn
        moveq   #0,d0
        move.b  3(a5),d0
        cmp.w   $6386.w,d0
        beq.w   .nec_dn
        suba.l  #12,a7
        movea.l a7,a1
        moveq   #0,d0
        move.b  2(a5),d0
        bsr.w   sec_idx_to_ptr          ; a0 = src_sec
        moveq   #0,d0
        move.b  3(a5),d0                ; god_id
        jsr     $00dda8.l               ; update visual army despawn if viewing src_sec
        jsr     $011aca.l
        moveq   #0,d0
        move.b  1(a5),d0
        bsr.w   sec_idx_to_ptr          ; a0 = dst_sec
        jsr     $0118c8.l
        adda.l  #12,a7
        bra.w   .nec_dn

.nec_13:
        move.b  1(a5),$678e.w
        move.b  2(a5),$678f.w
        move.b  3(a5),$6790.w
        move.b  4(a5),$6791.w
        move.b  5(a5),$6792.w
        move.b  6(a5),$6793.w
        move.l  $678e.w,NET_ALLY_CACHE.l
        move.w  $6792.w,NET_ALLY_CACHE+4.l
        move.w  #2,$63ce.w
        tst.w   $00bf48.l
        beq.w   .nec_dn
        tst.w   $00bf4c.l
        beq.w   .nec_dn
        move.b  #1,NET_ALLY_ANS.l
        bra.w   .nec_dn

.nec_14:
        tst.w   $00bf48.l
        beq.s   .nc14_ok
        lea     NET_TX_BUF.l,a1
        move.b  #15,(a1)
        moveq   #1,d1
        bsr.w   net_send_txbuf
        bra.s   .nec_dn
.nc14_ok:
        moveq   #0,d0
        move.b  1(a5),d0
        move.w  d0,$00bf44.l
        move.b  2(a5),$00bf57.l
        move.b  3(a5),$00bf56.l
        move.w  #1,$00bf48.l
        clr.w   $00bf4c.l
        clr.w   $00bf4e.l
        clr.w   $00bf50.l
        clr.w   $00bf52.l
        move.w  #1,$00bf54.l
        clr.w   $00bf4a.l
        move.w  #2,$63ce.w
        bra.s   .nec_dn

.nec_15:
        tst.w   $00bf48.l
        beq.s   .nec_dn
        tst.w   $00bf4c.l
        beq.s   .nec_dn
        move.b  #2,NET_ALLY_ANS.l

.nec_dn:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---- Phase 6c: Pre-Select 1P / 2P Mode Screen & Live "TAKEN" Badge ($0d009c) ----
mode_or_select:
        tst.b   MODE_PICKED.l
        bne.s   .mos_sel
        bsr.w   mode_select_screen
        move.w  #2,$0191ae.l            ; force clean redraw of Player Select on both buffers
        clr.b   $40a6.w                 ; clear residual click
.mos_sel:
        tst.b   NET_ACTIVE.l
        beq.w   .mos_raw
.mos_rx:
        bsr.w   midi_rx_poll
        bne.s   .mos_call
        cmpi.b  #7,d0                   ; PKT_PICK?
        bne.s   .mos_rx
        moveq   #0,d1
        move.b  (a0),d1
        move.b  NET_HUMAN_MASK.l,d2
        bset    d1,d2
        move.b  d2,NET_HUMAN_MASK.l
        moveq   #0,d0
        jsr     $0ce808.l
        bra.s   .mos_rx
.mos_call:
        jsr     $019aa6.l
        tst.w   $017a74.l
        bne.w   .mos_rts
        movem.l d0-d7/a0-a1/a6,-(a7)
        movea.l $7ce0c.l,a6
        movea.l (a6),a6
        moveq   #0,d7
.tk_gl: move.b  NET_HUMAN_MASK.l,d0
        btst    d7,d0
        beq.w   .tk_gn
        ; Draw solid black badge + red bevel + white "TAKEN" over god d7's portrait
        move.w  d7,d0
        lsl.w   #2,d0
        lea     $018df8.l,a0
        move.w  0(a0,d0.w),d1
        addq.w  #1,d1
        move.w  2(a0,d0.w),d2
        addi.w  #16,d2
        move.w  d2,d6
        mulu.w  #160,d6
        lea     0(a6,d6.l),a1
        move.w  d7,-(a7)
        moveq   #13,d7
.tk_r:  moveq   #37,d6
        move.w  d1,d3
.tk_c:  move.w  d3,d4
        lsr.w   #4,d4
        lsl.w   #3,d4
        btst    #3,d3
        beq.s   .tk_ev
        addq.w  #1,d4
.tk_ev: moveq   #7,d0
        move.w  d3,d5
        andi.w  #7,d5
        sub.w   d5,d0
        bclr    d0,0(a1,d4.w)
        bclr    d0,2(a1,d4.w)
        bclr    d0,4(a1,d4.w)
        bclr    d0,6(a1,d4.w)
        addq.w  #1,d3
        dbra    d6,.tk_c
        lea     160(a1),a1
        dbra    d7,.tk_r
        move.w  (a7)+,d7
        moveq   #38,d3
        moveq   #14,d5
        moveq   #10,d4                  ; red bevel
        moveq   #10,d0
        bsr.w   draw_bevel_box
        lea     str_taken(pc),a0
        move.w  d1,d5
        addq.w  #5,d5
        addq.w  #4,d2
        moveq   #2,d4                   ; white text
        moveq   #1,d1
        bsr.w   draw_str_c
.tk_gn: addq.w  #1,d7
        cmpi.w  #4,d7
        blo.w   .tk_gl
        movem.l (a7)+,d0-d7/a0-a1/a6
.mos_rts:
        rts
.mos_raw:
        jmp     $019aa6.l

mode_select_screen:
        movem.l d0-d7/a0-a6,-(a7)
.ms_draw:
        bsr.w   ss_clear_bg
        lea     str_mode_t(pc),a0
        move.w  #82,d5
        move.w  #14,d2
        bsr.w   draw_str_shaded
        lea     str_mode_s(pc),a0
        move.w  #127,d5
        move.w  #42,d2
        moveq   #13,d4
        moveq   #1,d1
        bsr.w   draw_str_c

        ; 1 PLAYER button (68, 56, 184, 26)
        move.w  #68,d1
        move.w  #56,d2
        move.w  #184,d3
        move.w  #26,d5
        moveq   #15,d4
        moveq   #6,d0
        bsr.w   draw_bevel_box
        lea     str_1p_btn(pc),a0
        move.w  #120,d5
        move.w  #64,d2
        bsr.w   draw_str_shaded

        ; 2 PLAYER LINK button (68, 90, 184, 26)
        move.w  #68,d1
        move.w  #90,d2
        move.w  #184,d3
        move.w  #26,d5
        moveq   #13,d4
        moveq   #9,d0
        bsr.w   draw_bevel_box
        lea     str_2p_btn(pc),a0
        move.w  #94,d5
        move.w  #98,d2
        bsr.w   draw_str_shaded

        ; ISLAND EDITOR button (68, 124, 184, 26)
        move.w  #68,d1
        move.w  #124,d2
        move.w  #184,d3
        move.w  #26,d5
        moveq   #13,d4
        moveq   #5,d0
        bsr.w   draw_bevel_box
        lea     str_ed_btn(pc),a0
        move.w  #84,d5
        move.w  #132,d2
        bsr.w   draw_str_shaded

        lea     str_cred(pc),a0
        move.w  #88,d5
        move.w  #178,d2
        moveq   #5,d4
        moveq   #1,d1
        bsr.w   draw_str_c
        tst.w   $40f6.w
        bne.s   .ms_pal_ok
        clr.w   $40c4.w
        jsr     $481e.w
.ms_pal_ok:
        tst.l   $6180.l
        bne.s   .ms_cur_ok
        jsr     $6296.w
.ms_cur_ok:
        move.w  #1,$40ee.w
        clr.b   $40a6.w

.ms_lp: move.w  $40c2.w,d0
.ms_v:  cmp.w   $40c2.w,d0
        beq.s   .ms_v
        jsr     $6070.w
        jsr     $6026.w
        jsr     $6020.w
        cmpi.w  #$31,d0                 ; '1' -> 1P
        beq.w   .ms_1p
        cmpi.w  #$32,d0                 ; '2' -> 2P
        beq.w   .ms_2p
        cmpi.w  #$33,d0                 ; '3' -> Editor
        beq.s   .ms_ed
        tst.b   $40a6.w
        beq.s   .ms_lp
        ; 1 PLAYER hitbox
        move.w  #68,d1
        move.w  #56,d2
        move.w  #184,d3
        move.w  #26,d4
        jsr     $012406.l
        tst.l   d0
        bne.s   .ms_1p
        ; 2 PLAYER LINK hitbox
        move.w  #68,d1
        move.w  #90,d2
        move.w  #184,d3
        move.w  #26,d4
        jsr     $012406.l
        tst.l   d0
        bne.s   .ms_2p
        ; ISLAND EDITOR hitbox
        move.w  #68,d1
        move.w  #124,d2
        move.w  #184,d3
        move.w  #26,d4
        jsr     $012406.l
        tst.l   d0
        beq.s   .ms_lp
.ms_ed:
        moveq   #0,d0
        jsr     $0ce808.l
        lea     str_ed_bin(pc),a0
        lea     $080000.l,a1
        move.l  #$8000,d1
        moveq   #$08,d0
        bsr.w   hd_disp
        bne.w   .ms_draw
        bsr.w   cflush
        jsr     $080000.l
        bra.w   .ms_draw
.ms_2p:
        moveq   #0,d0
        jsr     $0ce808.l
        bsr.s   net_link_pre
        bne.w   .ms_draw                ; cancelled -> redraw mode select
        bra.s   .ms_done
.ms_1p:
        moveq   #0,d0
        jsr     $0ce808.l
        clr.b   NET_ACTIVE.l
        move.b  #1,MODE_PICKED.l
.ms_done:
        move.w  #2,$0191ae.l            ; redraw Player Select backdrop cleanly
        clr.b   $40a6.w
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Pre-select MIDI Ring Multiplayer Lobby ($10=BEACON, $11=JOIN_REQ, $12=JOIN_ACK, $13=LOBBY_GO)
; Returns Z=1 on launch, Z=0 if cancelled
net_link_pre:
        movem.l d1-d7/a0-a6,-(a7)
        bsr.w   midi_init
        clr.b   NET_ACTIVE.l
        clr.b   NET_IS_HOST.l
        clr.b   NET_HOST_SEEN.l
        st      NET_NODE_ID.l           ; $ff = scanning
        move.b  #1,NET_NUM_PL.l
        clr.l   NET_CL_NONCE.l
        clr.w   NET_CL_NONCE+4.l

        move.w  $40c2.w,d0
        move.w  $006102.l,d1
        eor.w   d1,d0
        move.b  $fffffa23.w,d1
        lsl.w   #8,d1
        eor.w   d1,d0
        ori.w   #1,d0
        move.w  d0,NET_NONCE.l
        move.w  #1,NET_TX_DIV.l         ; tx timer

.nlp_drw:
        bsr.w   ss_clear_bg
        lea     str_link_t(pc),a0
        move.w  #58,d5
        move.w  #10,d2
        bsr.w   draw_str_shaded

        ; Status line (y=54)
        tst.b   NET_IS_HOST.l
        bne.s   .nlp_sh
        cmpi.b  #$ff,NET_NODE_ID.l
        bne.s   .nlp_sc
        tst.b   NET_HOST_SEEN.l
        bne.s   .nlp_sf
        lea     str_scan_h(pc),a0
        move.w  #100,d5
        moveq   #13,d4
        bra.s   .nlp_st
.nlp_sf:
        lea     str_host_f(pc),a0
        move.w  #100,d5
        moveq   #15,d4
        bra.s   .nlp_st
.nlp_sh:
        lea     str_is_hst(pc),a0
        move.w  #124,d5
        moveq   #12,d4
        bra.s   .nlp_st
.nlp_sc:
        lea     str_is_clt(pc),a0
        move.w  #103,d5
        moveq   #12,d4
.nlp_st:
        move.w  #54,d2
        moveq   #1,d1
        bsr.w   draw_str_c

        ; PLAYERS: N (y=78)
        lea     str_pl_cnt(pc),a0
        move.w  #124,d5
        move.w  #78,d2
        moveq   #2,d4
        moveq   #1,d1
        bsr.w   draw_str_c
        lea     NET_TX_BUF.l,a0
        move.b  NET_NUM_PL.l,d0
        addi.b  #'0',d0
        move.b  d0,(a0)
        clr.b   1(a0)
        move.w  #180,d5
        moveq   #15,d4
        bsr.w   draw_str_c

        ; Transport selector button (84, 94, 152, 18) + optional MODEM button (244, 94, 58, 18)
        move.w  #84,d1
        move.w  #94,d2
        move.w  #152,d3
        move.w  #18,d5
        moveq   #15,d4
        moveq   #6,d0
        bsr.w   draw_bevel_box
        lea     str_lm(pc),a0
        move.w  #115,d5
        tst.b   NET_XPORT.l
        beq.s   .nlp_lmt
        lea     str_lr(pc),a0
        move.w  #106,d5
.nlp_lmt:
        move.w  #101,d2
        moveq   #14,d4
        moveq   #1,d1
        bsr.w   draw_str_c
        tst.b   NET_XPORT.l
        beq.s   .nlp_nb
        move.w  #244,d1
        move.w  #94,d2
        move.w  #58,d3
        move.w  #18,d5
        moveq   #12,d4
        moveq   #6,d0
        bsr.w   draw_bevel_box
        lea     str_mdm(pc),a0
        move.w  #258,d5
        move.w  #101,d2
        moveq   #15,d4
        moveq   #1,d1
        bsr.w   draw_str_c
.nlp_nb:
        ; Action button (68, 118, 184, 26)
        tst.b   NET_IS_HOST.l
        bne.s   .nlp_bh
        cmpi.b  #$ff,NET_NODE_ID.l
        bne.s   .nlp_wc
        tst.b   NET_HOST_SEEN.l
        bne.s   .nlp_wc
        move.w  #68,d1
        move.w  #118,d2
        move.w  #184,d3
        move.w  #26,d5
        moveq   #15,d4
        moveq   #6,d0
        bsr.w   draw_bevel_box
        lea     str_bec_h(pc),a0
        move.w  #94,d5
        move.w  #126,d2
        bsr.w   draw_str_shaded
        bra.s   .nlp_cb
.nlp_bh:
        cmpi.b  #2,NET_NUM_PL.l
        blo.s   .nlp_wp
        move.w  #68,d1
        move.w  #118,d2
        move.w  #184,d3
        move.w  #26,d5
        moveq   #12,d4
        moveq   #7,d0
        bsr.w   draw_bevel_box
        lea     str_startg(pc),a0
        move.w  #100,d5
        move.w  #126,d2
        bsr.w   draw_str_shaded
        bra.s   .nlp_cb
.nlp_wp:
        lea     str_wait_o(pc),a0
        move.w  #94,d5
        bra.s   .nlp_wt
.nlp_wc:
        lea     str_wait_p1(pc),a0
        move.w  #103,d5
.nlp_wt:
        move.w  #128,d2
        moveq   #13,d4
        moveq   #1,d1
        bsr.w   draw_str_c

.nlp_cb:
        move.w  #116,d1
        move.w  #166,d2
        move.w  #88,d3
        move.w  #18,d5
        moveq   #15,d4
        moveq   #6,d0
        bsr.w   draw_bevel_box
        lea     str_cancel(pc),a0
        move.w  #142,d5
        move.w  #173,d2
        moveq   #2,d4
        moveq   #1,d1
        bsr.w   draw_str_c
        move.w  #1,$40ee.w
        clr.b   $40a6.w

.nlp_lp:
        move.w  $40c2.w,d0
.nlp_v: cmp.w   $40c2.w,d0
        beq.s   .nlp_v
        jsr     $6070.w
        jsr     $6026.w
        jsr     $6020.w
        cmpi.w  #$1b,d0                 ; Esc -> cancel
        beq.w   .nlp_can
        cmpi.w  #'r',d0
        beq.s   .nlp_xpt
        cmpi.w  #'R',d0
        beq.s   .nlp_xpt
        tst.b   $40a6.w
        beq.w   .nlp_tx
        ; Transport toggle (84, 94, 152, 18)
        move.w  #84,d1
        move.w  #94,d2
        move.w  #152,d3
        move.w  #18,d4
        jsr     $012406.l
        tst.l   d0
        bne.s   .nlp_xpt
        ; MODEM button (244, 94, 58, 18) when RS-232 active
        tst.b   NET_XPORT.l
        beq.s   .nlp_cc
        move.w  #244,d1
        move.w  #94,d2
        move.w  #58,d3
        move.w  #18,d4
        jsr     $012406.l
        tst.l   d0
        beq.s   .nlp_cc
        jsr     EXT_ADDR+$30            ; ext_modem_ui
        bra.w   .nlp_drw
.nlp_xpt:
        eori.b  #1,NET_XPORT.l
        clr.b   NET_IS_HOST.l
        clr.b   NET_HOST_SEEN.l
        st      NET_NODE_ID.l
        move.b  #1,NET_NUM_PL.l
        bsr.w   midi_init
        moveq   #0,d0
        jsr     $0ce808.l
        bra.w   .nlp_drw
.nlp_cc:
        ; CANCEL (116, 166, 88, 18)
        move.w  #116,d1
        move.w  #166,d2
        move.w  #88,d3
        move.w  #18,d4
        jsr     $012406.l
        tst.l   d0
        bne.w   .nlp_can
        ; Action button (68, 118, 184, 26)
        move.w  #68,d1
        move.w  #118,d2
        move.w  #184,d3
        move.w  #26,d4
        jsr     $012406.l
        tst.l   d0
        beq.s   .nlp_tx
        tst.b   NET_IS_HOST.l
        bne.s   .nlp_chk_go
        cmpi.b  #$ff,NET_NODE_ID.l
        bne.s   .nlp_tx
        tst.b   NET_HOST_SEEN.l
        bne.s   .nlp_tx
        ; BECOME HOST clicked
        st      NET_IS_HOST.l
        clr.b   NET_NODE_ID.l           ; node 0
        move.b  #1,NET_NUM_PL.l
        move.w  #1,NET_TX_DIV.l
        moveq   #0,d0
        jsr     $0ce808.l
        bra.w   .nlp_drw
.nlp_chk_go:
        cmpi.b  #2,NET_NUM_PL.l
        blo.s   .nlp_tx
        ; Host clicks START GAME -> send PKT_LOBBY_GO ($13, 3B: num_pl, seed_lo, seed_hi)
        lea     NET_TX_BUF.l,a0
        move.b  NET_NUM_PL.l,(a0)
        move.w  $40c2.w,d0
        move.b  d0,1(a0)
        lsr.w   #8,d0
        move.b  d0,2(a0)
        moveq   #$13,d0
        moveq   #3,d1
        bsr.w   midi_tx_pkt
        bsr.w   midi_tx_pkt
        bra.w   .nlp_ok

.nlp_tx:
        subq.w  #1,NET_TX_DIV.l
        bgt.s   .nlp_rx
        tst.b   NET_IS_HOST.l
        beq.s   .nlp_tx_c
        move.w  #15,NET_TX_DIV.l
        lea     NET_TX_BUF.l,a0
        move.b  NET_NUM_PL.l,(a0)
        clr.b   1(a0)
        moveq   #$10,d0                 ; PKT_BEACON
        moveq   #2,d1
        bsr.w   midi_tx_pkt
        bra.s   .nlp_rx
.nlp_tx_c:
        move.w  #20,NET_TX_DIV.l
        cmpi.b  #$ff,NET_NODE_ID.l
        bne.s   .nlp_rx
        tst.b   NET_HOST_SEEN.l
        beq.s   .nlp_rx
        lea     NET_TX_BUF.l,a0
        move.w  NET_NONCE.l,d0
        move.b  d0,(a0)
        lsr.w   #8,d0
        move.b  d0,1(a0)
        moveq   #$11,d0                 ; PKT_JOIN_REQ
        moveq   #2,d1
        bsr.w   midi_tx_pkt

.nlp_rx:
        bsr.w   midi_rx_poll
        bne.w   .nlp_lp
        cmpi.b  #$10,d0                 ; PKT_BEACON
        beq.s   .nlp_rx_b
        cmpi.b  #$11,d0                 ; PKT_JOIN_REQ
        beq.s   .nlp_rx_j
        cmpi.b  #$12,d0                 ; PKT_JOIN_ACK
        beq.w   .nlp_rx_a
        cmpi.b  #$13,d0                 ; PKT_LOBBY_GO
        beq.w   .nlp_rx_g
        bra.s   .nlp_rx

.nlp_rx_b:
        tst.b   NET_IS_HOST.l
        bne.s   .nlp_rx
        move.b  (a0),d2
        tst.b   NET_HOST_SEEN.l
        bne.s   .nlp_b2
        st      NET_HOST_SEEN.l
        move.b  d2,NET_NUM_PL.l
        move.w  #1,NET_TX_DIV.l
        bra.w   .nlp_drw
.nlp_b2:
        cmp.b   NET_NUM_PL.l,d2
        beq.s   .nlp_rx
        move.b  d2,NET_NUM_PL.l
        bra.w   .nlp_drw

.nlp_rx_j:
        tst.b   NET_IS_HOST.l
        beq.s   .nlp_rx
        moveq   #0,d2
        move.b  1(a0),d2
        lsl.w   #8,d2
        move.b  (a0),d2                 ; client nonce
        lea     NET_CL_NONCE.l,a1
        moveq   #0,d3
        move.b  NET_NUM_PL.l,d3
        subq.w  #1,d3                   ; existing clients (0..3)
        moveq   #0,d7                   ; 1 if new client added
        moveq   #0,d4                   ; slot 0..2
.nlp_jf:
        cmp.w   d3,d4
        bhs.s   .nlp_jn
        move.w  d4,d5
        add.w   d5,d5
        moveq   #0,d0
        move.b  1(a1,d5.w),d0
        lsl.w   #8,d0
        move.b  0(a1,d5.w),d0
        cmp.w   d2,d0
        beq.s   .nlp_ja                 ; already assigned slot d4 -> node d4+1
        addq.w  #1,d4
        bra.s   .nlp_jf
.nlp_jn:
        cmpi.b  #4,NET_NUM_PL.l
        bhs.w   .nlp_rx                 ; full (4 players)
        move.w  d4,d5
        add.w   d5,d5
        move.b  d2,0(a1,d5.w)
        lsr.w   #8,d2
        move.b  d2,1(a1,d5.w)
        addq.b  #1,NET_NUM_PL.l
        moveq   #1,d7
.nlp_ja:
        lea     NET_TX_BUF.l,a0
        move.b  NET_RX_BUF.l,(a0)
        move.b  NET_RX_BUF+1.l,1(a0)
        addq.w  #1,d4
        move.b  d4,2(a0)                ; assigned node_id (1..3)
        move.b  NET_NUM_PL.l,3(a0)
        moveq   #$12,d0                 ; PKT_JOIN_ACK
        moveq   #4,d1
        bsr.w   midi_tx_pkt
        tst.w   d7
        bne.w   .nlp_drw
        bra.w   .nlp_rx

.nlp_rx_a:
        tst.b   NET_IS_HOST.l
        bne.w   .nlp_rx
        moveq   #0,d2
        move.b  1(a0),d2
        lsl.w   #8,d2
        move.b  (a0),d2
        cmp.w   NET_NONCE.l,d2
        bne.w   .nlp_rx
        move.b  2(a0),NET_NODE_ID.l
        move.b  3(a0),NET_NUM_PL.l
        moveq   #0,d0
        jsr     $0ce808.l
        bra.w   .nlp_drw

.nlp_rx_g:
        tst.b   NET_IS_HOST.l
        bne.w   .nlp_rx
        cmpi.b  #$ff,NET_NODE_ID.l
        beq.w   .nlp_rx                 ; unjoined nodes ignore
        move.b  (a0),NET_NUM_PL.l

.nlp_ok:
        st      NET_ACTIVE.l
        move.b  #2,MODE_PICKED.l
        clr.b   NET_HUMAN_MASK.l
        clr.b   NET_PEER_PLACED.l
        clr.b   NET_NEXT_PEND.l
        clr.b   NET_PLAY_PEND.l
        clr.b   NET_SKIP_PEND.l
        clr.b   NET_AI_SEEDED.l
        clr.b   NET_SETUP_PEND.l
        bsr.w   net_clr_plq
        moveq   #0,d0
        jsr     $0ce808.l
        ori.b   #$04,ccr                ; Z=1
        movem.l (a7)+,d1-d7/a0-a6
        rts
.nlp_can:
        moveq   #0,d0
        jsr     $0ce808.l
        andi.b  #$fb,ccr                ; Z=0
        movem.l (a7)+,d1-d7/a0-a6
        rts

; ---- 2P Campaign Win/Loss Carry-Through (PKT_NEXT = 9) ----
; net_send_next: d0.w = next_isl, d1.b = is_new_epoch (preserves all regs)
net_send_next:
        tst.b   NET_ACTIVE.l
        beq.s   .nsn_dn
        movem.l d0-d1/a0,-(a7)
        clr.b   NET_PEER_PLACED.l
        clr.b   NET_NEXT_PEND.l
        clr.b   NET_PLAY_PEND.l
        clr.b   NET_SKIP_PEND.l
        clr.b   NET_AI_SEEDED.l
        clr.b   NET_SETUP_PEND.l
        bsr.w   net_clr_plq
        lea     NET_TX_BUF.l,a0
        move.b  d0,(a0)                 ; next_isl
        move.b  d1,1(a0)                ; is_new_epoch
        move.b  $017ae8.l,2(a0)
        move.b  $017ae9.l,3(a0)
        move.b  $017aea.l,4(a0)
        move.b  $017aec+1.l,5(a0)       ; low byte of $17aec word
        move.w  $006102.l,d0
        ori.w   #1,d0
        move.w  d0,NET_SEED.l
        move.b  d0,7(a0)                ; seed_lo
        lsr.w   #8,d0
        move.b  d0,6(a0)                ; seed_hi
        moveq   #9,d0                   ; PKT_NEXT
        moveq   #8,d1
        bsr.w   midi_tx_pkt
        movem.l (a7)+,d0-d1/a0
.nsn_dn:
        rts

; $0d00a0: replaces $01976e (jsr $018828.l) when winner advances to new epoch
net_win_epoch:
        tst.b   ISLAND_SEL.l
        bne.s   net_skirm_end
        move.l  d1,-(a7)
        moveq   #1,d1
        bsr.w   net_send_next
        move.l  (a7)+,d1
        jmp     $018828.l

; $0d00a4: replaces $01979e (jsr $0188b0.l) when winner advances within epoch
net_win_island:
        tst.b   ISLAND_SEL.l
        bne.s   net_skirm_end
        move.l  d1,-(a7)
        moveq   #0,d1
        bsr.w   net_send_next
        move.l  (a7)+,d1
        jmp     $0188b0.l

net_skirm_end:
        tst.b   NET_ACTIVE.l
        beq.s   net_return_setup
        movem.l d0-d1/a0,-(a7)
        lea     NET_TX_BUF.l,a0
        moveq   #15,d0                  ; PKT_SETUP
        moveq   #0,d1
        bsr.w   midi_tx_pkt
        movem.l (a7)+,d0-d1/a0
net_return_setup:
        clr.b   NET_SETUP_PEND.l
        clr.b   NET_NEXT_PEND.l
        clr.b   NET_PLAY_PEND.l
        clr.b   NET_SKIP_PEND.l
        clr.b   NET_PEER_PLACED.l
        clr.b   NET_AI_SEEDED.l
        bsr.w   net_clr_plq
        bsr.w   setup_reenter
        jsr     $0066ae.w
        jmp     $0183ba.l

; net_apply_next: called from main loop (never VBL) when NET_NEXT_PEND != 0
net_apply_next:
        movem.l d0-d7/a0-a6,-(a7)
        clr.b   NET_NEXT_PEND.l
        clr.b   NET_PEER_PLACED.l
        clr.b   NET_PLAY_PEND.l
        clr.b   NET_SKIP_PEND.l
        clr.b   NET_AI_SEEDED.l
        clr.b   NET_SETUP_PEND.l
        bsr.w   net_clr_plq
        move.b  NET_NEXT_AE8.l,$017ae8.l
        move.b  NET_NEXT_AE8+1.l,$017ae9.l
        move.b  NET_NEXT_AE8+2.l,$017aea.l
        moveq   #0,d0
        move.b  NET_NEXT_AEC.l,d0
        move.w  d0,$017aec.l
        move.w  NET_NEXT_SEED.l,d0
        move.w  d0,NET_SEED.l
        move.w  d0,$006102.l
        clr.w   $017aca.l
        moveq   #0,d0
        move.b  NET_NEXT_ISL.l,d0
        tst.b   NET_NEXT_EPOCH.l
        beq.s   .nan_same
        addi.w  #$64,$017acc.l
        cmpi.w  #100,$017acc.l
        bhs.s   .nan_ep_ok
        move.w  #100,$017acc.l
.nan_ep_ok:
        move.w  $017acc.l,$017ace.l
        jsr     $018828.l
        bra.s   .nan_dn
.nan_same:
        cmpi.w  #50,$017acc.l
        bhs.s   .nan_sm_ok
        move.w  #50,$017acc.l
.nan_sm_ok:
        move.w  $017acc.l,$017ace.l
        jsr     $0188b0.l
.nan_dn:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; $0d00a8: replaces $01992a / $019a50 (jsr $0188b0.l) on losing player's screen
net_lose_next:
        tst.b   ISLAND_SEL.l
        bne.w   net_skirm_end
        tst.b   NET_ACTIVE.l
        beq.s   .nln_1p
        tst.b   NET_NEXT_PEND.l
        beq.s   .nln_sk
        bsr.w   net_apply_next
        rts
.nln_sk:
        cmpi.w  #50,$017acc.l
        bhs.s   .nln_m
        move.w  #50,$017acc.l
        move.w  #50,$017ace.l
.nln_m:
        movem.l d0-d1/a0,-(a7)
        lea     NET_TX_BUF.l,a0
        moveq   #11,d0                  ; PKT_SKIP
        moveq   #0,d1
        bsr.w   midi_tx_pkt
        movem.l (a7)+,d0-d1/a0
.nln_1p:
        jmp     $0188b0.l

; $0d00ac: replaces $0191ee (jsr $019ed2.l) in State 1
net_state1_hook:
        tst.b   NET_ACTIVE.l
        beq.s   .ns1_go
        tst.b   NET_SETUP_PEND.l
        bne.w   net_return_setup
        tst.b   NET_NEXT_PEND.l
        beq.s   .ns1_chk_py
        bsr.w   net_apply_next
.ns1_chk_py:
        tst.b   NET_PLAY_PEND.l
        beq.s   .ns1_go
        clr.b   NET_PLAY_PEND.l
        move.l  d0,-(a7)
        moveq   #0,d0
        move.b  NET_PLAY_ISL.l,d0
        cmp.w   $017a78.l,d0
        beq.s   .ns1_pl
        jsr     $0188b0.l
.ns1_pl:
        move.l  (a7)+,d0
        clr.b   NET_AI_SEEDED.l
        bsr.w   net_clr_plq
        jsr     $019b9a.l
        rts
.ns1_go:
        jmp     $019ed2.l

; $0d00b0: replaces $019204 (jsr $019be8.l) in State 2
net_state2_hook:
        tst.b   NET_ACTIVE.l
        beq.s   .ns2_go
        tst.b   NET_SETUP_PEND.l
        bne.w   net_return_setup
        tst.b   NET_NEXT_PEND.l
        beq.s   .ns2_go
        bsr.w   net_apply_next
        rts
.ns2_go:
        jmp     $019be8.l

; $0d00b4: replaces $0165c6 (jsr $019b9a.l) when PLAY ISLAND is clicked
net_play_island:
        tst.b   NET_ACTIVE.l
        beq.s   .npi_go
        movem.l d0-d1/a0,-(a7)
        clr.b   NET_PLAY_PEND.l
        lea     NET_TX_BUF.l,a0
        move.b  $017a78+1.l,(a0)
        moveq   #10,d0                  ; PKT_PLAY
        moveq   #1,d1
        bsr.w   midi_tx_pkt
        movem.l (a7)+,d0-d1/a0
.npi_go:
        clr.b   NET_AI_SEEDED.l
        bsr.w   net_clr_plq
        jmp     $019b9a.l

; $0d00b8: replaces $019246 (jsr $0197de.l) in State 7 (lose screen)
net_state7_hook:
        tst.b   NET_ACTIVE.l
        beq.s   .ns7_go
        tst.b   NET_SETUP_PEND.l
        bne.w   net_return_setup
        tst.b   NET_NEXT_PEND.l
        beq.s   .ns7_go
        bsr.w   net_apply_next
        rts
.ns7_go:
        jmp     $0197de.l

; $0d00bc: replaces $01925c (jsr $019964.l) in State 5 (out-of-men screen)
net_state5_hook:
        tst.b   NET_ACTIVE.l
        beq.s   .ns5_go
        tst.b   NET_SETUP_PEND.l
        bne.w   net_return_setup
        tst.b   NET_NEXT_PEND.l
        beq.s   .ns5_go
        bsr.w   net_apply_next
        rts
.ns5_go:
        jmp     $019964.l

; $0d00c0: replaces $019230 (jsr $019382.l) in State 6 (win screen)
net_state6_hook:
        tst.b   NET_ACTIVE.l
        beq.s   .ns6_go
        tst.b   NET_SETUP_PEND.l
        bne.w   net_return_setup
        tst.b   NET_SKIP_PEND.l
        beq.s   .ns6_go
        tst.w   $018e08.l
        bne.s   .ns6_go
        tst.w   $40f6.w
        beq.s   .ns6_go
        clr.b   NET_SKIP_PEND.l
        move.b  #1,$40a6.w
.ns6_go:
        jmp     $019382.l

; ---- 2P Alliance Sync (cmd 13: 7B = [13, $678e..$6791, $6792..$6793]) ----
net_send_ally:
        tst.b   NET_ACTIVE.l
        beq.s   .nsa_dn
        cmpi.w  #4,$017a74.l
        bne.s   .nsa_dn
        movem.l d0-d1/a0-a1,-(a7)
        move.l  $678e.w,d0
        cmp.l   NET_ALLY_CACHE.l,d0
        bne.s   .nsa_tx
        move.w  $6792.w,d0
        cmp.w   NET_ALLY_CACHE+4.l,d0
        beq.s   .nsa_pop
.nsa_tx:
        move.l  $678e.w,NET_ALLY_CACHE.l
        move.w  $6792.w,NET_ALLY_CACHE+4.l
        lea     NET_TX_BUF.l,a1
        move.b  #13,(a1)
        move.b  $678e.w,1(a1)
        move.b  $678f.w,2(a1)
        move.b  $6790.w,3(a1)
        move.b  $6791.w,4(a1)
        move.b  $6792.w,5(a1)
        move.b  $6793.w,6(a1)
        moveq   #7,d1
        bsr.w   net_send_txbuf
        tst.b   NET_IS_HOST.l
        bne.s   .nsa_pop
        move.b  #40,NET_ALLY_HOLD.l
.nsa_pop:
        movem.l (a7)+,d0-d1/a0-a1
.nsa_dn:
        rts

; $0d00cc: replaces $00692c..$006931 (make alliance epilogue)
net_ally_make:
        bsr.w   net_send_ally
        movem.l (a7)+,d1-d2/a0
        rts

; $0d00d0: replaces $00698e..$006993 (break alliance epilogue)
net_ally_break:
        bsr.w   net_send_ally
        movem.l (a7)+,d2/a0
        rts

; $0d00d4: replaces $00cb1a..$00cb21 (human-to-human alliance offer)
net_ally_eval:
        cmp.w   $6386.w,d7
        beq.w   .nae_loc
        tst.b   NET_ACTIVE.l
        beq.w   .nae_ai
        cmpi.w  #4,d7
        bhs.w   .nae_ai
        btst    d7,NET_HUMAN_MASK.l
        beq.w   .nae_ai
        move.b  $00bf56.l,d0
        and.b   $00882e.l,d0
        bclr    d7,d0
        tst.b   d0
        bne.s   .nae_wt
        tst.w   $00bf4c.l
        bne.s   .nae_pol
        clr.b   NET_ALLY_ANS.l
        move.w  #1,$00bf4c.l
        movem.l d0-d1/a0-a1,-(a7)
        lea     NET_TX_BUF.l,a1
        move.b  #14,(a1)
        move.b  $00bf44+1.l,1(a1)
        move.b  $00bf57.l,2(a1)
        moveq   #0,d0
        bset    d7,d0
        move.b  d0,3(a1)
        moveq   #4,d1
        bsr.w   net_send_txbuf
        movem.l (a7)+,d0-d1/a0-a1
.nae_wt:
        jmp     $00cdc8.l
.nae_pol:
        move.b  NET_ALLY_ANS.l,d0
        beq.s   .nae_wt
        clr.b   NET_ALLY_ANS.l
        cmpi.b  #1,d0
        beq.s   .nae_yes
        jmp     $00cd12.l
.nae_yes:
        jmp     $00cc30.l
.nae_loc:
        jmp     $00cb22.l
.nae_ai:
        jmp     $00cc26.l

; $0d00d8: replaces $00cc16..$00cc1b (sync human alliance decline)
net_ally_decline:
        clr.w   $00bf4a.l
        move.w  #2,$63ce.w
        tst.b   NET_ACTIVE.l
        beq.s   .nad_dn
        movem.l d0-d1/a0-a1,-(a7)
        lea     NET_TX_BUF.l,a1
        move.b  #15,(a1)
        moveq   #1,d1
        bsr.w   net_send_txbuf
        movem.l (a7)+,d0-d1/a0-a1
.nad_dn:
        jmp     $00cd9e.l

; $0d00dc: replaces $00d0e6..$00d0ed (2P field-army AI skip for peer human & Follower)
net_army_ai:
        cmp.w   $6386.w,d5
        beq.s   .naa_sk
        tst.b   NET_ACTIVE.l
        beq.s   .naa_ai
        tst.b   NET_IS_HOST.l
        beq.s   .naa_sk                 ; Follower skips all AI field-army moves
        cmpi.w  #4,d5
        bhs.s   .naa_ai
        btst    d5,NET_HUMAN_MASK.l
        bne.s   .naa_sk                 ; Host skips remote human's field army
.naa_ai:
        jmp     $00d0ee.l
.naa_sk:
        jmp     $00d2fe.l

; Follower: apply Host canonical PKT_SYNC (12) (a0 = NET_RX_BUF)
net_apply_sync:
        tst.b   NET_IS_HOST.l
        bne.w   .nas_dn
        cmpi.b  #16,(a0)
        bhs.w   .nas_dn
        movem.l d0-d5/a0-a2/a5,-(a7)
        movea.l a0,a5
        moveq   #0,d0
        move.b  (a5),d0
        bsr.w   sec_idx_to_ptr          ; a0 = sec_ptr
        moveq   #0,d0
        move.b  1(a5),d0                ; host owner
        cmp.w   $03fe(a0),d0
        beq.s   .nas_same
        move.w  d0,$03fe(a0)
        move.b  2(a5),$0448(a0)
        move.b  3(a5),$0446(a0)
        moveq   #0,d0
        move.b  4(a5),d0
        move.w  d0,$0418(a0)
        move.b  5(a5),$0404(a0)
        move.b  6(a5),$0405(a0)
        move.b  7(a5),$0406(a0)
        move.b  8(a5),$0407(a0)
        move.b  13(a5),$03d6(a0)
        move.b  14(a5),$03d7(a0)
        move.w  #2,$63ce.w
        cmpa.l  $017a7c.l,a0
        bne.s   .nas_gh
        move.w  #1,$017a86.l
        bra.s   .nas_gh
.nas_same:
        move.b  2(a5),d0
        cmp.b   $0448(a0),d0
        bne.s   .nas_rd
        move.b  3(a5),d0
        cmp.b   $0446(a0),d0
        bne.s   .nas_rd
        move.b  4(a5),d0
        cmp.b   $0418+1(a0),d0
        beq.s   .nas_wr
.nas_rd:
        move.w  #2,$63ce.w
.nas_wr:
        move.b  2(a5),$0448(a0)
        move.b  3(a5),$0446(a0)
        moveq   #0,d0
        move.b  4(a5),d0
        move.w  d0,$0418(a0)
        move.b  13(a5),$03d6(a0)
        move.b  14(a5),$03d7(a0)
        move.w  $6386.w,d0
        cmp.w   $03fe(a0),d0
        beq.s   .nas_gh
        move.b  5(a5),$0404(a0)
        move.b  6(a5),$0405(a0)
        move.b  7(a5),$0406(a0)
        move.b  8(a5),$0407(a0)
.nas_gh:
        moveq   #0,d4
.nas_gl:
        tst.b   9(a5,d4.w)
        bne.s   .nas_gn
        move.w  d4,d2
        add.w   d2,d2
        lea     $02f4(a0),a1
        tst.w   0(a1,d2.w)
        beq.s   .nas_gn
        cmp.w   $6386.w,d4
        bne.s   .nas_rm
        tst.b   NET_LOCAL_HOLD.l
        bne.s   .nas_gn
.nas_rm:
        suba.l  #12,a7
        movea.l a7,a1
        move.w  d4,d0
        jsr     $00dda8.l
        jsr     $011aca.l
        adda.l  #12,a7
        move.w  #2,$63ce.w
.nas_gn:
        addq.w  #1,d4
        cmpi.w  #4,d4
        blo.s   .nas_gl
        movem.l (a7)+,d0-d5/a0-a2/a5
.nas_dn:
        rts

; Follower: apply Host canonical PKT_ARMY (13) (a0 = NET_RX_BUF)
net_apply_army:
        tst.b   NET_IS_HOST.l
        bne.w   .naa_dn
        cmpi.b  #16,(a0)
        bhs.w   .naa_dn
        cmpi.b  #4,1(a0)
        bhs.w   .naa_dn
        movem.l d0-d4/a0-a2/a5,-(a7)
        moveq   #0,d4
        move.b  1(a0),d4                ; god_id
        cmp.w   $6386.w,d4
        bne.s   .naa_go
        tst.b   NET_LOCAL_HOLD.l
        bne.s   .naa_pop
.naa_go:
        movea.l a0,a5
        moveq   #0,d0
        move.b  (a5),d0
        bsr.w   sec_idx_to_ptr          ; a0 = sec_ptr
        move.w  d4,d0
        mulu.w  #11,d0
        lea     $02c8(a0),a1
        adda.w  d0,a1
        lea     2(a5),a2
        moveq   #10,d1
.naa_cm:
        cmpm.b  (a1)+,(a2)+
        bne.s   .naa_df
        dbra    d1,.naa_cm
        bra.s   .naa_pop
.naa_df:
        suba.l  #12,a7
        movea.l a7,a1
        move.w  d4,d0
        add.w   d0,d0
        lea     $02f4(a0),a2
        tst.w   0(a2,d0.w)
        beq.s   .naa_in
        move.w  d4,d0
        jsr     $00dda8.l
        jsr     $011aca.l
.naa_in:
        moveq   #10,d1
.naa_cp:
        move.b  2(a5,d1.w),0(a1,d1.w)
        dbra    d1,.naa_cp
        move.w  d4,d0
        jsr     $00dd88.l
        jsr     $01192e.l
        move.w  #2,$63ce.w
        adda.l  #12,a7
.naa_pop:
        movem.l (a7)+,d0-d4/a0-a2/a5
.naa_dn:
        rts

; Host helper: send PKT_SYNC (12) + PKT_ARMY (13) for a2 = sec_ptr, d3.w = sec_idx
net_tx_sec_sync:
        movem.l d0-d4/a0-a3,-(a7)
        lea     NET_TX_BUF.l,a1
        move.b  d3,(a1)
        move.b  $03fe+1(a2),1(a1)
        move.b  $0448(a2),2(a1)
        move.b  $0446(a2),3(a1)
        move.b  $0418+1(a2),4(a1)
        move.b  $0404(a2),5(a1)
        move.b  $0405(a2),6(a1)
        move.b  $0406(a2),7(a1)
        move.b  $0407(a2),8(a1)
        move.b  $02f5(a2),9(a1)
        move.b  $02f7(a2),10(a1)
        move.b  $02f9(a2),11(a1)
        move.b  $02fb(a2),12(a1)
        move.b  $03d6(a2),13(a1)
        move.b  $03d7(a2),14(a1)
        movea.l a1,a0
        moveq   #12,d0                  ; PKT_SYNC (15B)
        moveq   #15,d1
        bsr.w   midi_tx_pkt

        moveq   #0,d4
.ntss_ar:
        move.w  d4,d2
        add.w   d2,d2
        lea     $02f4(a2),a1
        tst.w   0(a1,d2.w)
        beq.s   .ntss_nx
        lea     NET_TX_BUF.l,a0
        move.b  d3,(a0)
        move.b  d4,1(a0)
        move.w  d4,d0
        mulu.w  #11,d0
        lea     $02c8(a2),a1
        adda.w  d0,a1
        lea     2(a0),a3
        moveq   #10,d1
.ntss_cp:
        move.b  (a1)+,(a3)+
        dbra    d1,.ntss_cp
        moveq   #13,d0                  ; PKT_ARMY (13B)
        moveq   #13,d1
        bsr.w   midi_tx_pkt
.ntss_nx:
        addq.w  #1,d4
        cmpi.w  #4,d4
        blo.s   .ntss_ar
        movem.l (a7)+,d0-d4/a0-a3
        rts

; $0d00e0: replaces $00f068 (Host-only combat + live sync)
net_combat_tick:
        tst.b   NET_ACTIVE.l
        beq.s   .nct_1p
        tst.b   NET_IS_HOST.l
        beq.s   .nct_sk
        move.l  $02f8(a0),-(a7)
        move.l  $02f4(a0),-(a7)
        move.w  $03d6(a0),-(a7)
        move.w  $03fe(a0),-(a7)
        jsr     $010774.l
        move.w  (a7)+,d1
        cmp.w   $03fe(a0),d1
        bne.s   .nct_s3
        move.w  (a7)+,d1
        cmp.w   $03d6(a0),d1
        bne.s   .nct_s2
        move.l  (a7)+,d1
        cmp.l   $02f4(a0),d1
        bne.s   .nct_s1
        move.l  (a7)+,d1
        cmp.l   $02f8(a0),d1
        bne.s   .nct_tx
        rts
.nct_s3: addq.l #2,a7
.nct_s2: addq.l #4,a7
.nct_s1: addq.l #4,a7
.nct_tx:
        movem.l d3/a2,-(a7)
        bsr.w   sec_ptr_to_idx
        tst.w   d0
        bmi.s   .nct_no
        move.w  d0,d3
        movea.l a0,a2
        bsr.w   net_tx_sec_sync
.nct_no:
        movem.l (a7)+,d3/a2
.nct_sk:
        rts
.nct_1p:
        jmp     $010774.l

; $0d00e4: replaces $00f606 (Host-only tower build/capture)
net_build_tower:
        tst.b   NET_ACTIVE.l
        beq.s   .nbt_1p
        tst.b   NET_IS_HOST.l
        beq.s   .nbt_sk
        jsr     $010e6e.l
        movem.l d3/a2,-(a7)
        bsr.w   sec_ptr_to_idx
        tst.w   d0
        bmi.s   .nbt_no
        move.w  d0,d3
        movea.l a0,a2
        bsr.w   net_tx_sec_sync
.nbt_no:
        movem.l (a7)+,d3/a2
.nbt_sk:
        rts
.nbt_1p:
        jmp     $010e6e.l

; $0d00e8: replaces $00ee20..$00ee25 (Host-only elim & win/lose check)
net_elim_hook:
        tst.b   NET_ACTIVE.l
        beq.s   .neh_go
        tst.b   NET_IS_HOST.l
        bne.s   .neh_go
        jmp     $00eeb2.l
.neh_go:
        move.w  $00882c.l,d4
        jmp     $00ee26.l

; $0d00ec: replaces $00ee54..$00ee5f (Host broadcasts PKT_ELIM)
net_god_elim:
        bclr.b  d1,$00882e.l
        move.w  d1,d0
        jsr     $0069f0.w
        tst.b   NET_ACTIVE.l
        beq.s   .nge_dn
        tst.b   NET_IS_HOST.l
        beq.s   .nge_dn
        movem.l d0-d1/a0,-(a7)
        lea     NET_TX_BUF.l,a0
        move.b  d1,(a0)
        moveq   #14,d0                  ; PKT_ELIM (1B: dead_god)
        moveq   #1,d1
        bsr.w   midi_tx_pkt
        movem.l (a7)+,d0-d1/a0
.nge_dn:
        jmp     $00ee60.l
