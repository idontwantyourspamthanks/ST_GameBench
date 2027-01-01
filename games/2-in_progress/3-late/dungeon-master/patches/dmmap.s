; ============================================================================
; Dungeon Master Enhanced — Real-Time Spoiler-Safe Automap (Phases 2–5)
; Assembled: vasmm68k_mot -Fbin -m68000 -quiet -o build/hd/FILES/DMMAP.BIN
; Staged at: $000BE000 (above DMLA's $0B1D44..$0BDCAC DMGAME.DAT staging buffer!)
;
; Memory map (reserve the journal above the graphics and sound banks):
;   $0B1400  Journal code ends before $0B1D40. HAGA occupies $0CF000 upwards.
;   $0B2000  MAP_FB         (320x200 4bpp = 32,000 B, mutually exclusive w/ Save/Load)
;   $0B9D00  ROW_STRIP      (21x16 tile row strip, stride 168 B = 2,688 B)
;   $0BA800  COL_STRIP      (2x12 tile col strip, stride 16 B = 3,072 B)
;   $0BDFE8  Saved cam_px   (u16 diagnostic metadata)
;   $0BDFEA  Saved cam_py   (u16 diagnostic metadata)
;   $0BDFEC  Saved has_blitter (u16: 0=CPU STfm/TT, 1=Blitter STE/MSTE/Falcon)
;   $0BDFF4  Pointer to ftr_buf (for live hover-text test assertions)
;   $0BDFF8  Magic status ('DMMP' ok, 'DMMF' byte-verify mismatch)
;   $0BDFFC  Saved DM_TEXT_BASE (a2 == A5 at boot; shifts per TOS/machine!)
;   $0BE000  DMMAP.BIN code + data (resident 24 KB: $0BE000..$0C3FFF)
;   $0C4000  MAP_VISITED    (14 * 32 * 4  = 1,792 B)
;   $0C4700  MAP_DISCOVERED (14 * 32 * 4  = 1,792 B)
;   $0C4E00  MAP_WALL_SEEN  (14 * 32 * 16 = 7,168 B)
;   $0C6A00  MAP_PINS       (14 * 32 * 16 = 7,168 B, 4-bit nibble 0..8, ends $0C85FF)
;
; Portability invariant:
;   68000-clean code only (movec cacr guarded behind runtime 68020+ check).
;   Never hardcodes A4 or A5 — always uses live A4/A5.
; ============================================================================

        org     $000BE000

CUST_CFG_ADDR   equ     $000BDED0
CUST_CFG_DUN    equ     $000BDED4       ; 48 B NUL-term path
CUST_CFG_SAV    equ     $000BDF04       ; 48 B NUL-term path
CUST_CFG_MAP    equ     $000BDF34       ; 48 B NUL-term path
CUST_CFG_IMP    equ     $000BDF64       ; u16 import_flag (0/1)
CUST_CFG_GEAR   equ     $000BDF66       ; u16 import_keep_gear (0/1)
CUST_CFG_CSB    equ     $000BDF68       ; u16 csb_door_mode (1=authentic CSB Entrance Door)
LOOP_MAGIC      equ     $000C9700       ; 'DMLO' when launched via loop controller
LOOP_EXIT_RC    equ     $000C9704       ; u16: 0=quit, 10=EDITOR(-E), 11=CAMPAIGN(-C), 12=TITLE(-M)
LOOP_PTERM_ENTRY equ    $000C9710       ; Supervisor Pterm trampoline in loop_ctrl_pterm
CUST_IO_BUF     equ     $000B1D44       ; DMLA DMGAME.DAT staging buffer (49,000 B)
CUST_IO_MAX     equ     49000
DMLA_TRAP1_PRE  equ     $002C0E         ; cmpi.w #$3d,(a0); beq.w $2c44 (8 B exact)
BLT_3D_SAVE     equ     $000BDFD8       ; u16 1 if 3D Blitter accel enabled (0 on STfm/TT/MSTE)
SLOT_LABELS     equ     $000BDF80       ; DMN1, 4 x 21 B, ends before BLT_3D_SAVE
SAVE_SLOT_SAVE  equ     $000BDFE0       ; u16 active_save_slot (0..3 -> SLOT 1..4)
AUDIO_MODE_SAVE equ     $000BDFE2       ; u16 audio_mode (0=YM, 1=1MB DMA, 2=2MB+ Res DMA)
LAST_SND_ID     equ     $000BDFE4       ; u8 last_snd_id
LAST_GAIN_L     equ     $000BDFE5       ; u8 last_gain_l (0..16)
LAST_GAIN_R     equ     $000BDFE6       ; u8 last_gain_r (0..16)
DMA_PLAY_CNT    equ     $000BDFE7       ; u8 dma_play_cnt
CAM_PX_SAVE     equ     $000BDFE8
CAM_PY_SAVE     equ     $000BDFEA
BLITTER_SAVE    equ     $000BDFEC
IS_FALCON_SAVE  equ     $000BDFEE       ; u16 1 if _VDO == $00030000
SFX_RES_BASE    equ     $00100000       ; 2MB+ resident DMSFX.BIN (54 KB)
SFX_RES_DMA_BUF equ     $00110000       ; 2MB+ stereo DMA playback buffer (32 KB)
SFX_1M_DMA_BUF  equ     $000C9800       ; 1MB STE stereo DMA playback buffer (15,488 B)
SFX_1M_BANK     equ     $000A4000       ; above shortened DMLA window, below save staging
SFX_1M_CACHE    equ     $000CD500       ; 1MB STE on-demand mono SFX cache (7,712 B)
SFX_1M_HDR      equ     $000C8600       ; 1MB STE resident 180 B DMSFX.BIN header (clean gap)
BLT_MASK_BUF    equ     $000C8700       ; 512 B 1-plane scratch mask buffer (clean gap)
FTR_PTR_SAVE    equ     $000BDFF4
MAGIC_ADDR      equ     $000BDFF8
DM_BASE_SAVE    equ     $000BDFFC
MAP_VISITED     equ     $000C4000
MAP_DISCOVERED  equ     $000C4700
MAP_WALL_SEEN   equ     $000C4E00
MAP_PINS        equ     $000C6A00
MAP_FB          equ     $000B2000
MAP_FB_HI       equ     $0B
MAP_FB_MID      equ     $20
ROW_STRIP       equ     $000B9D00
ROW_STRIDE      equ     168             ; 21 tiles * 8 B
COL_STRIP       equ     $000BA800
COL_STRIDE      equ     16              ; 2 tiles * 8 B
BLT_BASE        equ     $FFFF8A00

; Verified A4-relative DM globals (identical offsets across ST/STE/MSTE/TT/Falcon)
OFF_DB_BASE     equ     -$291C          ; 16 longword pointers DB0..DB15
OFF_OBJ_LIST    equ     -$28DC
OFF_COL_OBJ_IDX equ     -$28D2
OFF_DUN_HDR     equ     -$28CA
OFF_LVL_DESCS   equ     -$28C6
OFF_LOADED_LVL  equ     -$28B6
OFF_MAP_DATA    equ     -$28C2          ; contiguous tiles, all levels
OFF_TEXT_DATA   equ     -$2866
OFF_ESC29       equ     -$275C          ; 2 B/entry ('a'..'x', '0'..'7')
OFF_ESC30_PLAIN equ     -$271C          ; 8 B/entry ("?", "!", "THE ", "YOU ")
OFF_PARTY_LVL   equ     -$2BB8
OFF_PARTY_DIR   equ     -$2BB6
OFF_PARTY_Y     equ     -$2BB4
OFF_PARTY_X     equ     -$2BB2
OFF_DARKNESS    equ     -$2BAE
OFF_GAME_END    equ     -$2BAC
OFF_GAME_TICK   equ     -$2BC2
OFF_VBL_SPLIT   equ     -$2BD6
OFF_VBL_ARM     equ     -$2BD8
OFF_VBL_REDRAW  equ     -$2BDA
OFF_VBL_PALCHG  equ     -$2BFE
OFF_TICK_DUE    equ     -$2BD4
OFF_UI_PAL      equ     -$2CC6
OFF_SCREEN_PTR  equ     -$2CCA
OFF_HITBOX_PTR  equ     -$3FDE          ; active mouse hitbox table pointer
OFF_Q_HEAD      equ     -$3FCC
OFF_Q_TAIL      equ     -$3FCE
OFF_SPELLCASTER  equ     -$4CF0          ; active spellcaster index (0..3 or $FFFF)
OFF_CHAMP_BASE  equ     -$3E5C          ; champion structs (4 * $320 B)
OFF_N_CHAMPS    equ     -$2BB0
OFF_INV_OPEN    equ     -$2BA4          ; non-zero ONLY when mirror Resurrect/Reincarnate open (candidate+1)
OFF_INV_CHAMP   equ     -$3EE0          ; non-zero when champion inventory open (1..4)
OFF_MOVE_KEYS   equ     -$3FEA          ; non-NULL only during active dungeon play
OFF_MOUSE_BTN   equ     -$572E          ; bit 1 = Left, bit 0 = Right
OFF_MOUSE_X     equ     -$5730
OFF_MOUSE_Y     equ     -$5732

; Verified A5-relative (DM_TEXT_BASE) hook offsets
OFF_HOOK_TICK   equ     $073A           ; addq.l #1,-$2bc2(a4); move.l -$2bc2(a4),d0
OFF_HOOK_KEY    equ     $07B4           ; move.l d0,-(sp); jsr $558(a5); addq.l #4,sp
OFF_HOOK_EVT    equ     $07E8           ; jsr $516(a5); move.w -$2bd4(a4),d0
OFF_HOOK_VBL    equ     $0C26           ; tst.w -$2bda(a4); beq.b +6
OFF_VBL_CONT    equ     $0C32           ; tst.w -$2bd6(a4)
OFF_HOOK_VCOPY  equ     $0DAC           ; movea.l -$2b9e(a4),a0 (12 B sig; ends +$34)
OFF_VBL_TAIL    equ     $0E38           ; tst.w -$579a(a4)
OFF_HOOK_VBL_EXIT equ   $0E56           ; addq.w #1,-$2bca(a4); move.w -$2bca(a4),d0 (8 B sig)
OFF_HOOK_BITBLT equ     $86CC           ; link.w a6,#-6; movem.l d4-d7/a2-a5,-(sp) (8 B sig)
OFF_HOOK_MOVE   equ     $11EA4          ; clr.w d6; move.b (a0),d6; move.w d6,d0; asr.w #5,d0
OFF_HOOK_WCLICK equ     $130C6          ; move.w #1,-$8(a6) (wall actuator triggered)
OFF_ADD_RUNE    equ     $1B724          ; AddRune(rune_0_to_5) ($026176 on STE)
OFF_WAIT_VBL_C  equ     $19560          ; $023fb2 on STE (wait pending flip inside CastSpell)
OFF_CAST_SPELL  equ     $1C5A6          ; CastSpell() ($026ff8 on STE)
OFF_HOOK_CAST   equ     $1C5C0          ; jsr $24(a5); jsr $23fb2(pc) (8 B inside CastSpell)
OFF_HOOK_SAVE   equ     $1DF20          ; move.w #1,-$5608(a4) (DMGAME.DAT save succeeded)
OFF_SQUARE_MOVE equ     $10CE2          ; $1B734, move objects on pit/teleporter activation
OFF_HOOK_WIN    equ     $10C90          ; $1B6E2, final wall actuator test
OFF_HOOK_START  equ     $1DFFE          ; DM $28A50, new game only (resume branches to $28A58)
OFF_HOOK_NEWGM  equ     $1E752          ; jsr $354(a5); jsr $2be(a5) (new game start)
OFF_HOOK_LOADGM equ     $1E7A6          ; move.w #1,-$5608(a4) (DMGAME.DAT load succeeded)
OFF_SET_PALETTE equ     $1E858          ; DM palette fade/set routine ($0292aa on STE)
OFF_HOOK_DOORCLK equ    $1A8E4          ; cmpi.w #$ca,d6; bne.b +6; jsr $59a(a5); bra.b $25366
OFF_HOOK_DOORESC equ    $1F0DC          ; cmpi.w #$0063,-$2ba2(a4) (6 B exact in Door wait loop)
OFF_HOOK_SVDLG_P equ    $1DAEC          ; clr.w -(sp); clr.w -(sp); clr.w -(sp) (6 B)
OFF_HOOK_SVDLG_C equ    $1DB2C          ; jsr $28336(pc)..bra.b $285cc (12 B)
OFF_HOOK_TITLE  equ     $1EEF8          ; pea -$168(a4); jsr $292aa(pc); addq.l #4,sp
HAGA_EXIT_LEA   equ     $192A           ; lea $193e(pc),a2 ($45FA0012)

DMMAP_HDR_LEN   equ     16
DMMAP_DATA_LEN  equ     17920           ; $0C4000..$0C85FF contiguous
DMMAP_FILE_LEN  equ     17936           ; $4610 = 16-byte header + 17,920-byte data
HAGA_BASE_PTR   equ     $000608
DMLA_TRAP1_JMP  equ     $002C3E
DMLA_TRAP1_TGT  equ     $002C40
HAGA_STUB_OFF   equ     $3900           ; above TT PMMU table (+$382f), inside 32 KB block

VIEW_COLS       equ     20              ; 20 * 16 = 320 px
VIEW_ROWS       equ     11              ; 11 * 16 = 176 px (y = 12..187)
MAP_Y0          equ     12
MAP_Y1          equ     188
MAX_FTR_LEN     equ     52

; ============================================================================
; Boot Installer — called via jsr $000BE000.l from DMLA+$01E0 (SR=$2700, a2=A5)
; ============================================================================
dmmap_boot_install:
        ; RUNME loads this patch anew on each launch. The install-only
        ; tail may occupy the exploration and wall bitmaps until it returns.
        cmpi.l  #'END!',install_tag
        bne.s   .short
        bsr     install_hooks
        bra     clear_map_arrays
.short: move.w  #2,$04A6.w
        move.l  #'DMMF',MAGIC_ADDR
        rts

; ============================================================================
; Hook 1: map_tick_hook (A5+$073a) — live dungeon clock & visited tracking
; ============================================================================
map_tick_hook:
        tst.b   csb_pending
        beq.s   .ordinary
        bsr     install_csb_events
.ordinary:
        addq.l  #1,OFF_GAME_TICK(a4)    ; clock keeps ticking live!
        movem.l d0-d7/a0-a3,-(sp)

        ; CSB on the accelerated 68000 STE only. The original renderer
        ; often misses a VBL in busy views. Leave the input loop running
        ; for one extra VBL when measured work approaches its deadline.
        ; Never delay an overdue tick, sleep, or a nonstandard clock.
        ; The VBL at $B8A8 increments the counter. A4-$2BCC holds
        ; the threshold (zero while sleeping). Keep the threshold and
        ; tick-due flag intact so commands can still end a turn early.
        tst.b   blt_3d_en
        beq.s   .paced
        tst.b   cpu_is_020
        bne.s   .paced
        cmpi.w  #10,-$2BCC(a4)
        bne.s   .paced
        move.w  -$2BCA(a4),d0
        cmpi.w  #10,d0
        bhi.s   .paced
        cmpi.w  #7,d0
        blo.s   .paced
        bhi.s   .busy
        ; Seven VBLs is the transition band. Apply one correction
        ; every fourth game tick there, never on cheaper frames.
        move.w  OFF_GAME_TICK+2(a4),d0
        andi.w  #3,d0
        bne.s   .paced
.busy:  cmpi.l  #'DMCC',CUST_CFG_ADDR
        bne.s   .paced
        bsr     is_csb_main_active
        beq.s   .paced
        subq.w  #1,-$2BCA(a4)
.paced:
        tst.w   OFF_GAME_END(a4)
        beq.s   .playing
        cmpi.w  #1,map_state
        bne.w   .tk_out
        move.w  #2,map_state            ; auto-close if game ended
        bra.w   .tk_out

.playing:
        move.w  OFF_PARTY_LVL(a4),d4
        move.w  OFF_PARTY_X(a4),d5
        move.w  OFF_PARTY_Y(a4),d6
        move.w  OFF_DARKNESS(a4),d7
        move.w  OFF_PARTY_DIR(a4),d3

        movea.l OFF_DUN_HDR(a4),a0
        moveq   #0,d0
        move.b  4(a0),d0                ; n_lvl
        cmp.w   d0,d4
        bhs.w   .tk_out
        cmpi.w  #14,d4
        bhs.w   .tk_out
        cmpi.w  #32,d5
        bhs.w   .tk_out
        cmpi.w  #32,d6
        bhs.w   .tk_out

        ; Deferred carry-over HUD draw (runs AFTER DM's memset(screen,0,32000))
        tst.b   imp_ui_pending
        beq.s   .tk_no_imp
        clr.b   imp_ui_pending
        movem.l d3-d7/a0-a3,-(sp)
        move.w  -$2BB0(a4),d7           ; n_champions
        beq.s   .tk_imp_done
        cmpi.w  #4,d7
        bhi.s   .tk_imp_done
        ; 1. Set active leader = 0 (draws champ 0 header + both hands)
        clr.w   -(sp)
        jsr     $055E(a5)
        addq.l  #2,sp
        ; 2. Draw remaining champions' headers/bars/hands (ci = 1..d7-1)
        moveq   #1,d4
.tk_imp_lp:
        cmp.w   d7,d4
        bge.s   .tk_imp_hud
        move.w  d4,-(sp)
        jsr     $04A4(a5)
        addq.l  #2,sp
        addq.w  #1,d4
        bra.s   .tk_imp_lp
.tk_imp_hud:
        ; 3. Draw Spellcaster Rune Box ($52E) + Weapon Action Panel ($54C)
        clr.w   -$2BA4(a4)              ; clear mirror candidate+1 (NOT n_champions!)
        move.w  #1,-$4CE0(a4)
        move.w  #$FFFF,-$4CF0(a4)
        clr.w   -(sp)
        jsr     $052E(a5)
        addq.l  #2,sp
        move.w  #1,-$4CE2(a4)
        jsr     $054C(a5)
.tk_imp_done:
        movem.l (sp)+,d3-d7/a0-a3
.tk_no_imp:

        ; A floor can be revisited in the UI even if no terrain was seen.
        move.l  lvl_visited_mask,d0
        bset    d4,d0
        move.l  d0,lvl_visited_mask

        ; Pitch-blackness gating: do NOT record new tiles when darkness >= 5
        cmpi.w  #5,d7
        bge.w   .check_dirty

        move.w  d4,d0
        move.w  d5,d1
        move.w  d6,d2
        lea     MAP_VISITED,a0
        bsr     set_tile_bit

        move.w  d4,d0
        move.w  d5,d1
        move.w  d6,d2
        bsr     set_wall_seen_all

        ; Standing on false wall (6), pit (2), or teleporter (5) discovers it
        move.w  d4,d0
        move.w  d5,d1
        move.w  d6,d2
        bsr     read_tile_byte
        cmpi.b  #$FF,d0
        beq.s   .check_dirty
        lsr.b   #5,d0
        cmpi.b  #6,d0
        beq.s   .mark_disc
        cmpi.b  #2,d0
        beq.s   .mark_disc
        cmpi.b  #5,d0
        bne.s   .check_dirty
.mark_disc:
        move.w  d4,d0
        move.w  d5,d1
        move.w  d6,d2
        lea     MAP_DISCOVERED,a0
        bsr     set_tile_bit

.check_dirty:
        move.w  d4,d0
        lsl.w   #5,d0
        or.w    d5,d0
        lsl.w   #5,d0
        or.w    d6,d0
        swap    d0
        move.w  d3,d0
        lsl.w   #4,d0
        or.w    d7,d0
        cmp.l   prev_state_id,d0
        beq.s   .tk_live
        move.l  d0,prev_state_id
        clr.b   live_refresh_cnt
        cmpi.w  #1,map_state
        bne.s   .tk_out
        move.w  #1,map_dirty
        bra.s   .tk_out
.tk_live:
        tst.w   overview_on
        bne.s   .tk_out
        cmpi.w  #1,map_state
        bne.s   .tk_out
        tst.w   drag_active
        bne.s   .tk_out
        move.w  cam_px,d0
        cmp.w   target_px,d0
        bne.s   .tk_out
        move.w  cam_py,d0
        cmp.w   target_py,d0
        bne.s   .tk_out
        addq.b  #1,live_refresh_cnt
        cmpi.b  #6,live_refresh_cnt
        blo.s   .tk_out
        clr.b   live_refresh_cnt
        move.w  #1,map_dirty

.tk_out:
        movem.l (sp)+,d0-d7/a0-a3
        move.l  OFF_GAME_TICK(a4),d0
        rts

; ============================================================================
; Hook 5: map_move_hook (A5+$11ea4, MoveObject $01c8f6)
; Entry: a0 = dst tile byte ptr, d7 = $FFFF if party, $E(a6)=dx, $10(a6)=dy
; Displaced: clr.w d6; move.b (a0),d6; move.w d6,d0; asr.w #5,d0
; ============================================================================
map_move_hook:
        clr.w   d6
        move.b  (a0),d6
        cmpi.w  #$FFFF,d7               ; party move?
        bne.s   .mm_out
        cmpi.w  #5,OFF_DARKNESS(a4)     ; pitch black -> never map
        bge.s   .mm_out
        move.w  d6,d0
        lsr.w   #5,d0
        cmpi.w  #2,d0                   ; pit
        beq.s   .mm_disc
        cmpi.w  #5,d0                   ; teleporter
        beq.s   .mm_disc
        cmpi.w  #6,d0                   ; false wall stepped through
        bne.s   .mm_out
.mm_disc:
        movem.l d0-d4/a0-a1,-(sp)
        move.w  OFF_LOADED_LVL(a4),d0
        move.w  $0E(a6),d1
        move.w  $10(a6),d2
        cmpi.w  #14,d0
        bhs.s   .mm_pop
        cmpi.w  #32,d1
        bhs.s   .mm_pop
        cmpi.w  #32,d2
        bhs.s   .mm_pop
        move.w  d0,d3
        move.w  d1,d4
        move.w  d2,-(sp)
        lea     MAP_VISITED,a0
        bsr     set_tile_bit
        move.w  d3,d0
        move.w  d4,d1
        move.w  (sp)+,d2
        lea     MAP_DISCOVERED,a0
        bsr     set_tile_bit
        cmpi.w  #1,map_state
        bne.s   .mm_pop
        move.w  #1,map_dirty
.mm_pop:
        movem.l (sp)+,d0-d4/a0-a1
.mm_out:
        move.w  d6,d0
        asr.w   #5,d0
        rts

; ============================================================================
; Hook 6: map_wall_click_hook (A5+$130c6, ClickWallActuator $01db18)
; Fires iff player successfully interacts with wall actuator at ($8(a6),$a(a6))
; Displaced: move.w #1,-$8(a6)
; ============================================================================
map_wall_click_hook:
        move.w  #1,-8(a6)
        movem.l d0-d3/a0,-(sp)
        move.w  OFF_PARTY_LVL(a4),d0
        move.w  8(a6),d1
        move.w  10(a6),d2
        cmpi.w  #14,d0
        bhs.s   .wc_out
        cmpi.w  #32,d1
        bhs.s   .wc_out
        cmpi.w  #32,d2
        bhs.s   .wc_out
        lea     MAP_DISCOVERED,a0
        bsr     set_tile_bit
        cmpi.w  #1,map_state
        bne.s   .wc_out
        move.w  #1,map_dirty
.wc_out:
        movem.l (sp)+,d0-d3/a0
        rts

; ============================================================================
; Hook 12: map_castspell_hook (A5+$1C5C0) — record last cast spell per champion
; Replaces: jsr $24(a5); jsr $23fb2(pc) (8 bytes)
; ============================================================================
map_castspell_hook:
        movem.l d0-d3/a0-a3,-(sp)
        move.w  OFF_SPELLCASTER(a4),d0
        bmi.s   .mcs_done
        cmpi.w  #4,d0
        bhs.s   .mcs_done
        move.w  d0,d1
        mulu.w  #$320,d1
        lea     OFF_CHAMP_BASE(a4),a3
        adda.w  d1,a3
        lea     $22(a3),a0              ; queued runes (NUL-terminated)
        tst.b   (a0)
        beq.s   .mcs_done
        lea     last_spell_buf,a1
        move.w  d0,d2
        lsl.w   #2,d2
        adda.w  d2,a1                   ; &last_spell_buf[champ*4]
        moveq   #0,d2                   ; tier / count (0..3)
        moveq   #$60,d3                 ; tier base ($60, $66, $6C, $72)
.mcs_lp:
        move.b  (a0)+,d1
        beq.s   .mcs_save
        sub.b   d3,d1
        cmpi.b  #6,d1
        bhs.s   .mcs_save
        move.b  d1,(a1)+
        addq.w  #6,d3
        addq.w  #1,d2
        cmpi.w  #4,d2
        blt.s   .mcs_lp
.mcs_save:
        tst.w   d2
        beq.s   .mcs_done
        lea     last_spell_len,a2
        move.b  d2,(a2,d0.w)
.mcs_done:
        movem.l (sp)+,d0-d3/a0-a3
        jsr     $0024(a5)               ; displaced jsr $24(a5)
        movea.l dm_wait_vbl_c(pc),a0
        jmp     (a0)                    ; displaced jsr $23fb2(pc) (tail call)

; Replay active spellcaster's last cast spell on 'R' (or cast already-queued runes)
quick_cast_last_spell:
        tst.w   OFF_INV_OPEN(a4)        ; mirror open?
        bne.s   .qcs_out
        tst.w   OFF_INV_CHAMP(a4)       ; champion inventory open?
        bne.s   .qcs_out
        move.w  OFF_SPELLCASTER(a4),d0
        bmi.s   .qcs_out
        cmp.w   OFF_N_CHAMPS(a4),d0
        bhs.s   .qcs_out
        cmpi.w  #4,d0
        bhs.s   .qcs_out
        move.w  d0,d4                   ; champ index
        move.w  d4,d1
        mulu.w  #$320,d1
        lea     OFF_CHAMP_BASE(a4),a3
        adda.w  d1,a3
        tst.b   $22(a3)                 ; runes already queued? Cast immediately!
        bne.s   .qcs_cast
        lea     last_spell_len,a0
        moveq   #0,d5
        move.b  (a0,d4.w),d5
        beq.s   .qcs_out
        lea     last_spell_buf,a2
        move.w  d4,d1
        lsl.w   #2,d1
        adda.w  d1,a2
        moveq   #0,d6                   ; tier index 0..d5-1
.qcs_add:
        moveq   #0,d0
        move.b  (a2,d6.w),d0
        move.w  d0,-(sp)
        movea.l dm_add_rune(pc),a0
        jsr     (a0)
        addq.l  #2,sp
        tst.b   $22(a3,d6.w)            ; verify rune queued (mana sufficient)
        beq.s   .qcs_out
        addq.w  #1,d6
        cmp.w   d5,d6
        blt.s   .qcs_add
.qcs_cast:
        clr.w   -(sp)
        movea.l dm_cast_spell(pc),a0
        jsr     (a0)
        addq.l  #2,sp
        move.w  d0,OFF_TICK_DUE(a4)
.qcs_out:
        rts

; ============================================================================
; Hook 2: map_key_hook (A5+$07b4) — open/close/pan/center/floor switching
; ============================================================================
map_key_hook:
        movem.l d1-d7/a0-a3,-(sp)
        move.l  d0,d7
        move.b  d0,d6                   ; ascii
        swap    d0
        move.b  d0,d5                   ; scancode

        move.w  map_state,d0
        beq.s   .state_closed
        cmpi.w  #1,d0
        beq.w   .state_open
        bra.w   .consumed

.state_closed:
        cmpi.b  #$32,d5
        beq.w   .try_open
        cmpi.b  #'m',d6
        beq.w   .try_open
        cmpi.b  #'M',d6
        beq.w   .try_open
        cmpi.b  #$0F,d5
        beq.w   .try_open
        cmpi.b  #$09,d6
        beq.w   .try_open

        ; WASD + Q/E movement & R last-spell quick-cast (only during active dungeon play)
        tst.w   OFF_GAME_END(a4)
        bne.s   .pass_through
        tst.l   OFF_MOVE_KEYS(a4)
        beq.s   .pass_through
        move.b  d6,d0
        cmpi.b  #'A',d0
        blo.s   .chk_wasd
        cmpi.b  #'Z',d0
        bhi.s   .chk_wasd
        ori.b   #$20,d0                 ; lowercase ASCII
.chk_wasd:
        cmpi.b  #'w',d0
        bne.s   .cw_s
        move.l  #$00480000,d7           ; Up arrow (Move Forward)
        bra.s   .pass_through
.cw_s:  cmpi.b  #'s',d0
        bne.s   .cw_a
        move.l  #$00500000,d7           ; Down arrow (Move Back)
        bra.s   .pass_through
.cw_a:  cmpi.b  #'a',d0
        bne.s   .cw_d
        move.l  #$004B0000,d7           ; Left arrow (Strafe Left)
        bra.s   .pass_through
.cw_d:  cmpi.b  #'d',d0
        bne.s   .cw_q
        move.l  #$004D0000,d7           ; Right arrow (Strafe Right)
        bra.s   .pass_through
.cw_q:  cmpi.b  #'q',d0
        bne.s   .cw_e
        move.l  #$00520000,d7           ; Insert (Turn Left)
        bra.s   .pass_through
.cw_e:  cmpi.b  #'e',d0
        bne.s   .cw_r
        move.l  #$00470000,d7           ; Clr/Home (Turn Right)
        bra.s   .pass_through
.cw_r:  cmpi.b  #'r',d0
        bne.s   .pass_through
        bsr     quick_cast_last_spell
        bra.w   .consumed

.pass_through:
        move.l  d7,d0
        movem.l (sp)+,d1-d7/a0-a3
        move.l  d0,-(sp)
        jsr     $0558(a5)
        addq.l  #4,sp
        rts

.try_open:
        tst.w   OFF_GAME_END(a4)
        bne.s   .pass_through
        clr.l   floor_views
        clr.w   overview_on
        clr.b   jr_on
        clr.l   pin_menu_pair
        move.w  #-1,pin_index
        move.w  OFF_PARTY_LVL(a4),view_level
        bsr     center_camera_on_party
        move.w  target_px,cam_px
        move.w  target_py,cam_py
        clr.w   cursor_drawn
        clr.w   drag_active
        clr.b   vbl_scroll_flag
        clr.b   live_refresh_cnt
        move.w  OFF_MOUSE_BTN(a4),prev_mouse_btn
        move.l  #$FFFFFFFF,prev_hover_xy
        move.l  #$FFFFFFFF,prev_mouse_xy
        bsr     build_header_str
        bsr     build_hover_str
        bsr     map_render_full         ; draw full map + bars + cursor BEFORE flip
        clr.w   map_dirty
        clr.w   hover_dirty
        move.w  #1,map_state
        bra.w   .consumed

.state_open:
        tst.b   jr_on
        beq.s   .no_journal
        jsr     JR_BASE+jr_key-jr_image
        bra.w   .consumed
.no_journal:
        tst.l   pin_menu_pair
        beq.s   .check_menu
        cmpi.b  #1,d5
        beq.s   .dismiss
        moveq   #0,d2
        move.b  d6,d2
        subi.w  #'0',d2
        cmpi.w  #PIN_MAX,d2
        bhi.w   .consumed
        bsr     pin_menu_apply
        bra.w   .consumed
.dismiss:
        bsr     pin_menu_close
        bra.w   .consumed
.check_menu:
        cmpi.b  #$24,d5
        bne.s   .no_j
        jsr     JR_BASE
        bra.w   .consumed
.no_j:
        cmpi.b  #$18,d5
        bne.s   .detail
        bsr     ov_toggle
        bra.w   .consumed
.detail:
        cmpi.b  #$19,d5                ; P at pointer
        bne.s   .next_pin
        tst.w   overview_on
        bne.w   .consumed
        move.w  OFF_MOUSE_X(a4),d4
        move.w  OFF_MOUSE_Y(a4),d5
        bsr     pin_menu_open
        bra.w   .consumed
.next_pin:
        cmpi.b  #$31,d5                 ; N
        bne.s   .not_pin
        bsr     next_map_pin
        bra.w   .consumed
.not_pin:
        cmpi.b  #$32,d5
        beq.w   .do_close
        cmpi.b  #'m',d6
        beq.w   .do_close
        cmpi.b  #'M',d6
        beq.w   .do_close
        cmpi.b  #$0F,d5
        beq.w   .do_close
        cmpi.b  #$09,d6
        beq.w   .do_close
        cmpi.b  #$01,d5
        beq.w   .do_close
        cmpi.b  #$1B,d6
        beq.w   .do_close

        cmpi.b  #$39,d5
        beq.w   .do_center
        cmpi.b  #'c',d6
        beq.w   .do_center
        cmpi.b  #'C',d6
        beq.w   .do_center

        cmpi.b  #$48,d5
        beq.w   .pan_up
        cmpi.b  #'w',d6
        beq.w   .pan_up
        cmpi.b  #'W',d6
        beq.w   .pan_up

        cmpi.b  #$50,d5
        beq.w   .pan_down
        cmpi.b  #'s',d6
        beq.w   .pan_down
        cmpi.b  #'S',d6
        beq.w   .pan_down

        cmpi.b  #$4B,d5
        beq.w   .pan_left
        cmpi.b  #'a',d6
        beq.w   .pan_left
        cmpi.b  #'A',d6
        beq.w   .pan_left

        cmpi.b  #$4D,d5
        beq.w   .pan_right
        cmpi.b  #'d',d6
        beq.w   .pan_right
        cmpi.b  #'D',d6
        beq.w   .pan_right

        cmpi.b  #$1A,d5
        beq.w   .floor_prev
        cmpi.b  #'[',d6
        beq.w   .floor_prev
        cmpi.b  #'-',d6
        beq.w   .floor_prev
        cmpi.b  #$4A,d5
        beq.w   .floor_prev

        cmpi.b  #$1B,d5
        beq.w   .floor_next
        cmpi.b  #']',d6
        beq.w   .floor_next
        cmpi.b  #'+',d6
        beq.w   .floor_next
        cmpi.b  #'=',d6
        beq.w   .floor_next
        cmpi.b  #$4E,d5
        beq.w   .floor_next

        bra.w   .consumed

.do_close:
        move.w  #2,map_state
        bra.w   .consumed
.do_center:
        bsr     map_return_to_party
        bra.s   .consumed
.pan_up:
        subi.w  #16,target_py
        bsr     clamp_target
        bra.s   .consumed
.pan_down:
        addi.w  #16,target_py
        bsr     clamp_target
        bra.s   .consumed
.pan_left:
        subi.w  #16,target_px
        bsr     clamp_target
        bra.s   .consumed
.pan_right:
        addi.w  #16,target_px
        bsr     clamp_target
        bra.s   .consumed
.floor_prev:
        moveq   #-1,d0
        bsr     switch_visited_floor
        bra.s   .consumed
.floor_next:
        moveq   #1,d0
        bsr     switch_visited_floor
.consumed:
        movem.l (sp)+,d1-d7/a0-a3
        rts

map_return_to_party:
        bsr     ov_leave
        move.w  OFF_PARTY_LVL(a4),d0
        cmp.w   view_level,d0
        beq.s   .ctr_same
        bsr     remember_camera
        move.w  OFF_PARTY_LVL(a4),view_level
        move.w  #-1,pin_index
        bsr     center_camera_on_party
        move.w  target_px,cam_px
        move.w  target_py,cam_py
        move.w  #1,map_dirty
        rts
.ctr_same:
        bsr     center_camera_on_party
        rts

; ============================================================================
; Hook 3: map_event_hook (A5+$07e8) — mouse drag, right-click pin, hover, cursor
; ============================================================================
; Header hit regions indexed by X (d4). Shared by click and footer hint.
map_header_tab:
        moveq   #0,d0
        ; Floor arrows flank the level number. The label itself is inert.
        cmpi.w  #64,d4
        blo.s   .out
        cmpi.w  #80,d4
        blo.s   .prev
        cmpi.w  #96,d4
        blo.s   .out
        cmpi.w  #112,d4
        blo.s   .next
        cmpi.w  #208,d4
        blo.s   .out
        addq.w  #1,d0
        cmpi.w  #246,d4
        blo.s   .out
        addq.w  #1,d0
        cmpi.w  #277,d4
        blo.s   .out
        addq.w  #1,d0
.out:   rts
.prev:  moveq   #4,d0
        rts
.next:  moveq   #5,d0
        rts

map_event_hook:
        tst.w   map_state
        bne.s   .ev_active
        jsr     $0516(a5)
        move.w  OFF_TICK_DUE(a4),d0
        rts

.ev_active:
        ; Flush DM click queue so clicks while map is open never trigger dungeon actions
        move.w  OFF_Q_HEAD(a4),d0
        subq.w  #1,d0
        bpl.s   .qf_ok
        moveq   #4,d0
.qf_ok:
        move.w  d0,OFF_Q_TAIL(a4)

        cmpi.w  #1,map_state
        bne.w   .ev_done

        movem.l d1-d7/a0-a3,-(sp)

        ; Read live IKBD mouse state
        move.w  OFF_MOUSE_X(a4),d4
        move.w  OFF_MOUSE_Y(a4),d5
        move.w  OFF_MOUSE_BTN(a4),d6
        move.w  prev_mouse_btn,d7
        move.w  d6,prev_mouse_btn
        tst.b   jr_on
        beq.s   .no_journal
        jsr     JR_BASE+jr_mouse-jr_image
        bra.w   .ev_pop
.no_journal:
        tst.l   pin_menu_pair
        beq.s   .canvas
        not.w   d7
        and.w   d6,d7
        bne.s   .press
        bsr     pin_menu_hover
        bra.w   .chk_cursor_mv
.press: bsr     pin_menu_click
        bra.w   .ev_pop
.canvas:
        cmpi.w  #MAP_Y0,d5
        bhs.s   .body
        btst    #1,d6
        beq.s   .body
        btst    #1,d7
        bne.s   .body
        cmpi.w  #64,d4
        bhs.s   .detail
        bsr     ov_toggle
        bra.w   .ev_pop
.body:  tst.w   overview_on
        beq.s   .detail
        bsr     ov_event
        bra.w   .ev_pop
.detail:
        ; --- Left-button 1:1 drag-to-pan (bit 1 = $02) ---
        btst    #1,d6
        beq.w   .no_left
        btst    #1,d7
        bne.w   .drag_cont
        ; Header tabs share the keyboard commands. Only the initial press counts.
        cmpi.w  #MAP_Y0,d5
        bge.w   .canvas_press
        bsr     map_header_tab
        tst.w   d0
        beq.w   .chk_hover
        cmpi.w  #2,d0
        bhs.s   .tab_party
        bsr     next_map_pin
        bra.w   .ev_pop
.tab_party:
        cmpi.w  #3,d0
        beq.s   .tab_exit
        bhi.s   .floor
        bsr     map_return_to_party
        bra.w   .ev_pop
.tab_exit:
        move.w  #2,map_state
        bra.w   .ev_pop
.floor: cmpi.w  #4,d0
        beq.s   .prev_floor
        moveq   #1,d0
        bra.s   .switch
.prev_floor:
        moveq   #-1,d0
.switch:
        bsr     switch_visited_floor
        bra.w   .ev_pop
.canvas_press:
        cmpi.w  #MAP_Y1,d5
        bge.w   .chk_right
        move.w  #1,drag_active
        move.w  d4,drag_anchor_x
        move.w  d5,drag_anchor_y
        move.w  cam_px,drag_cam_px
        move.w  cam_py,drag_cam_py
        bra.w   .chk_right
.drag_cont:
        tst.w   drag_active
        beq.w   .chk_right
        ; A drag that returns to its anchor is still a drag.
        cmp.w   drag_anchor_x,d4
        bne.s   .moved
        cmp.w   drag_anchor_y,d5
        beq.w   .chk_right
.moved: move.w  #2,drag_active
        move.w  drag_cam_px,d0
        sub.w   d4,d0
        add.w   drag_anchor_x,d0
        move.w  d0,target_px
        move.w  drag_cam_py,d0
        sub.w   d5,d0
        add.w   drag_anchor_y,d0
        move.w  d0,target_py
        bsr     clamp_target
        move.w  target_px,cam_px
        move.w  target_py,cam_py
        bra.w   .chk_right
.no_left:
        move.w  drag_active,d0
        clr.w   drag_active
        subq.w  #1,d0
        bne.s   .chk_right
        cmp.w   drag_anchor_x,d4
        bne.s   .chk_right
        cmp.w   drag_anchor_y,d5
        bne.s   .chk_right
        bsr     pin_menu_open
        bra.w   .ev_pop

        ; --- Right-button pin cycling (bit 0 = $01 rising edge) ---
.chk_right:
        btst    #0,d6
        beq.s   .chk_hover
        btst    #0,d7
        bne.s   .chk_hover
        bsr     pin_target
        beq.s   .chk_hover
        move.w  view_level,d0
        bsr     cycle_tile_pin
        move.w  #1,map_dirty
        move.w  #1,hover_dirty

        ; --- Smooth 50 Hz camera glide toward target_px / target_py ---
.chk_hover:
        tst.w   overview_on
        bne.w   .ev_pop
        tst.b   vbl_scroll_flag
        beq.s   .no_glide
        clr.b   vbl_scroll_flag
        tst.w   drag_active
        bne.s   .no_glide
        move.w  cam_px,d0
        move.w  target_px,d1
        bsr     step_cam_axis
        move.w  d0,cam_px
        move.w  cam_py,d0
        move.w  target_py,d1
        bsr     step_cam_axis
        move.w  d0,cam_py
.no_glide:

        ; --- Check hover tile change ---
        move.w  d4,d0
        add.w   cam_px,d0
        lsr.w   #4,d0
        swap    d0
        move.w  d5,d1
        cmpi.w  #MAP_Y0,d1
        blt.s   .hov_header
        cmpi.w  #MAP_Y1,d1
        bge.s   .hov_oob
        subi.w  #MAP_Y0,d1
        add.w   cam_py,d1
        lsr.w   #4,d1
        move.w  d1,d0
        bra.s   .hov_cmp
.hov_header:
        bsr     map_header_tab
        not.l   d0                      ; negative keys cannot alias a tile
        bra.s   .hov_cmp
.hov_oob:
        move.l  #$FFFFFFFF,d0
.hov_cmp:
        cmp.l   prev_hover_xy,d0
        beq.s   .chk_redraw
        move.l  d0,prev_hover_xy
        move.w  #1,hover_dirty

.chk_redraw:
        ; Check if full redraw needed
        tst.w   map_dirty
        beq.s   .chk_scroll
        clr.w   map_dirty
        clr.w   hover_dirty
        bsr     build_header_str
        bsr     build_hover_str
        bsr     map_render_full
        bra.s   .ev_pop

.chk_scroll:
        move.w  cam_px,d0
        cmp.w   prev_cam_px,d0
        bne.s   .do_scroll
        move.w  cam_py,d0
        cmp.w   prev_cam_py,d0
        beq.s   .chk_hov_only
.do_scroll:
        bsr     cursor_restore
        bsr     map_scroll_delta
        tst.w   hover_dirty
        beq.s   .scr_done
        clr.w   hover_dirty
        bsr     build_hover_str
        bsr     draw_footer_bar
.scr_done:
        bsr     cursor_draw
        bra.s   .ev_pop

.chk_hov_only:
        tst.w   hover_dirty
        beq.s   .chk_cursor_mv
        clr.w   hover_dirty
        bsr     cursor_restore
        bsr     build_hover_str
        bsr     draw_footer_bar
        bsr     cursor_draw
        bra.s   .ev_pop

.chk_cursor_mv:
        move.w  d4,d0
        swap    d0
        move.w  d5,d0
        cmp.l   prev_mouse_xy,d0
        beq.s   .ev_pop
        bsr     cursor_restore
        bsr     cursor_draw

.ev_pop:
        movem.l (sp)+,d1-d7/a0-a3
.ev_done:
        move.w  OFF_TICK_DUE(a4),d0
        rts

; ============================================================================
; Hook 4: map_vbl_hook (A5+$0c26) — atomic dual-screen & parchment palette
; ============================================================================
map_vbl_hook:
        move.b  #1,in_vbl
        tst.w   map_state
        beq.w   .vbl_normal
        cmpi.w  #2,map_state
        beq.s   .vbl_close

        ; map_state == 1: disable Timer B split, load parchment palette, flip to $0B2000
        move.b  #1,vbl_scroll_flag
        movea.w #$FA00,a0
        clr.b   $1B(a0)
        andi.b  #$FE,$13(a0)
        andi.b  #$FE,$07(a0)

        movem.l d6-d7,-(sp)
        movem.l map_palette(pc),d0-d7
        movem.l d0-d7,$FFFF8240.w
        movem.l (sp)+,d6-d7

        move.b  #MAP_FB_HI,$FFFF8201.w
        move.b  #MAP_FB_MID,$FFFF8203.w

        movea.l dm_vbl_tail(pc),a0
        jmp     (a0)

.vbl_close:
        move.l  OFF_SCREEN_PTR(a4),d0
        lsr.l   #8,d0
        move.b  d0,$FFFF8203.w
        lsr.w   #8,d0
        move.b  d0,$FFFF8201.w

        movem.l d6-d7,-(sp)
        movem.l OFF_UI_PAL(a4),d0-d7
        movem.l d0-d7,$FFFF8240.w
        movem.l (sp)+,d6-d7

        move.w  #1,OFF_VBL_PALCHG(a4)
        move.w  #1,OFF_VBL_REDRAW(a4)
        clr.w   cursor_drawn
        clr.w   map_state

.vbl_normal:
        tst.w   OFF_VBL_REDRAW(a4)
        beq.s   .vbl_skip
        move.w  OFF_VBL_ARM(a4),OFF_VBL_SPLIT(a4)
.vbl_skip:
        movea.l dm_vbl_cont(pc),a0
        jmp     (a0)

map_vbl_exit_hook:
        clr.b   in_vbl
        addq.w  #1,-$2BCA(a4)           ; displaced A5+$0E56
        move.w  -$2BCA(a4),d0           ; displaced A5+$0E5A
        rts

; ============================================================================
; Map Bitmap & Pin Helpers
; ============================================================================
set_tile_bit:
        lsl.w   #7,d0
        lsl.w   #2,d2
        add.w   d2,d0
        move.w  d1,d2
        lsr.w   #3,d2
        add.w   d2,d0
        andi.w  #7,d1
        bset    d1,(a0,d0.w)
        rts

test_tile_bit:
        lsl.w   #7,d0
        lsl.w   #2,d2
        add.w   d2,d0
        move.w  d1,d2
        lsr.w   #3,d2
        add.w   d2,d0
        andi.w  #7,d1
        btst    d1,(a0,d0.w)
        rts

set_wall_seen_all:
        lea     MAP_WALL_SEEN,a0
        lsl.w   #8,d0
        add.w   d0,d0
        lsl.w   #4,d2
        add.w   d2,d0
        move.w  d1,d2
        lsr.w   #1,d2
        add.w   d2,d0
        btst    #0,d1
        bne.s   .odd
        ori.b   #$0F,(a0,d0.w)
        rts
.odd:
        ori.b   #$F0,(a0,d0.w)
        rts

; Both pin controls require a visited square. Return Z clear, d1=x,d2=y.
pin_target:
        cmpi.w  #MAP_Y0,d5
        blt.s   .reject
        cmpi.w  #MAP_Y1,d5
        bge.s   .reject
        ; Compute hovered tile (tx, ty) using pixel cam_px / cam_py
        move.w  d4,d0
        add.w   cam_px,d0
        lsr.w   #4,d0                   ; tx
        cmp.w   cur_lvl_w,d0
        bhs.s   .reject
        move.w  d5,d3
        subi.w  #MAP_Y0,d3
        add.w   cam_py,d3
        lsr.w   #4,d3                   ; ty
        cmp.w   cur_lvl_h,d3
        bhs.s   .reject
        ; MOVEM preserves the visited bit's Z flag, including at X=0.
        move.w  d0,d1
        move.w  d3,d2
        movem.w d1-d2,-(sp)
        move.w  view_level,d0
        lea     MAP_VISITED,a0
        bsr     test_tile_bit
        movem.w (sp)+,d1-d2
        rts
.reject:
        moveq   #0,d0
        rts

PIN_MAX equ 8
; Address of packed pair in a0. Even columns use the low nibble.
pin_pair:
        lea     MAP_PINS,a0
        lsl.w   #8,d0
        add.w   d0,d0
        lsl.w   #4,d2
        add.w   d2,d0
        move.w  d1,d2
        lsr.w   #1,d2
        add.w   d2,d0
        adda.w  d0,a0
        moveq   #0,d0
        move.b  (a0),d0
        btst    #0,d1
        beq.s   .even
        ror.b   #4,d0
.even:  rts

; d0=lvl, d1=x, d2=y. Ignore reserved values from imported saves.
get_tile_pin:
        bsr.s   pin_pair
        andi.w  #15,d0
        cmpi.w  #PIN_MAX,d0
        bls.s   .ok
        moveq   #0,d0
.ok:    rts

cycle_tile_pin:
        bsr.s   pin_pair
        move.b  d0,d2
        andi.b  #15,d2
        addq.b  #1,d2
        cmpi.b  #PIN_MAX,d2
        bls.s   .ok
        moveq   #0,d2
.ok:
pin_write:
        tst.b   d2
        bne.s   .keep
        ; A cleared pin releases its text slot. Preserve the neighbour.
        movem.l d0-d3/a0-a2,-(sp)
        suba.l  #MAP_PINS,a0
        move.w  a0,d0
        add.w   d0,d0
        andi.w  #1,d1
        add.w   d1,d0
        addq.w  #1,d0
        bsr     nt_find
        bne.s   .none
        clr.w   (a0)
.none:  movem.l (sp)+,d0-d3/a0-a2
.keep:
        andi.b  #$f0,d0
        or.b    d2,d0
        btst    #0,d1
        beq.s   .even
        rol.b   #4,d0
.even:  move.b  d0,(a0)
        rts

; Capture the tile on open. Re-read its packed pair on Apply, preserving
; the adjacent pin even if the pointer is over a different tile.
pin_menu_open:
        bsr     pin_target
        beq.s   .out
        clr.w   drag_active
        move.w  d1,pin_menu_x
        move.w  d2,pin_menu_y
        move.w  view_level,d0
        bsr     get_tile_pin
        move.l  a0,pin_menu_pair
        move.w  d0,d7
        bsr     cursor_restore
        move.w  d7,pin_selected
        clr.w   pin_hover
        bsr     pin_menu_draw
        lea     pin_help(pc),a0
        lea     ftr_buf,a1
        bsr     copy_str
        clr.b   (a1)
        bsr     draw_footer_bar
        bra     cursor_draw
.out:   rts
pin_help: dc.b "CLICK OR 1-8 TO MARK   0 CLEAR   ESC OR RMB BACK",0
        even

; d4/d5 pointer -> d2 choice (1..8, Clear=9, Back=10, outside=0).
pin_menu_hit:
        moveq   #0,d2
        move.w  d4,d0
        subi.w  #64,d0
        cmpi.w  #192,d0
        bhs.s   .out
        move.w  d5,d1
        subi.w  #60,d1
        cmpi.w  #100,d1
        bhs.s   .out
        move.w  d1,d2
        divu.w  #20,d2
        add.w   d2,d2
        addq.w  #1,d2
        cmpi.w  #96,d0
        blo.s   .out
        addq.w  #1,d2
.out:   rts

; Only touch the two blank rows of a button when the hover changes.
; Toggle brown (2) or the selected blue (11) to gold (14) and back.
pin_menu_hover:
        bsr.s   pin_menu_hit
        cmp.w   pin_hover,d2
        beq.s   .out
        bsr     cursor_restore
        move.l  #-1,prev_mouse_xy
        move.w  pin_hover,d0
        move.w  d2,pin_hover
        bsr     pin_feedback
        bsr.s   .edge
        move.w  d2,d0
.edge:  tst.w   d0
        beq.s   .out
        moveq   #-1,d3
        moveq   #0,d6
        cmp.w   pin_selected,d0
        bne.s   .brown
        move.l  #$ffff0000,d3
        move.l  d3,d6
.brown: subq.w  #1,d0
        lea     MAP_FB+60*160+32,a0
        lsr.w   #1,d0
        bcc.s   .left
        lea     48(a0),a0
.left:  mulu.w  #20*160,d0
        adda.l  d0,a0
        moveq   #5,d1
.loop:  eor.l   d6,(a0)
        eor.l   d3,4(a0)
        eor.l   d6,19*160(a0)
        eor.l   d3,19*160+4(a0)
        addq.l  #8,a0
        dbf     d1,.loop
.out:   rts

pin_menu_click:
        btst    #0,d7
        bne.s   pin_menu_close
        bsr     pin_menu_hit
        tst.w   d2
        beq.s   pin_menu_close
        cmpi.w  #10,d2
        beq.s   pin_menu_close
        cmpi.w  #9,d2
        bne.s   pin_menu_apply
        moveq   #0,d2
pin_menu_apply:
        movea.l pin_menu_pair,a0
        move.w  pin_menu_x,d1
        move.b  (a0),d0
        btst    #0,d1
        beq.s   .write
        ror.b   #4,d0
.write: bsr     pin_write
pin_menu_close:
        clr.l   pin_menu_pair
        move.w  #1,map_dirty
        rts

; 192 x 120, two 96-pixel buttons per row. Highlight the current pin.
pin_menu_draw:
        lea     .title+12(pc),a0
        move.w  pin_menu_x,d0
        bsr     fmt_2dec
        lea     .title+16(pc),a0
        move.w  pin_menu_y,d0
        bsr     fmt_2dec
        lea     .title(pc),a2
        moveq   #40,d1
        moveq   #0,d6
        moveq   #64,d0
.cell:  lea     MAP_FB,a3
        move.w  d1,d2
        mulu.w  #160,d2
        adda.l  d2,a3
        move.w  d0,d2
        lsr.w   #1,d2
        adda.w  d2,a3
        moveq   #5,d5
        move.l  #$0000ffff,d4          ; brown
        tst.w   d6
        bne.s   .choice
        moveq   #11,d5
        moveq   #-1,d4
        bra.s   .fill
.choice:
        cmp.w   d7,d6
        bne.s   .fill
        moveq   #-1,d4
.fill:  moveq   #19,d3
.line:  movea.l a3,a1
        move.w  d5,d2
.group: move.l  d4,(a1)+
        clr.l   (a1)+
        cmp.w   d7,d6
        bne.s   .ink
        tst.w   d6
        beq.s   .ink
        move.w  #$ffff,-2(a1)          ; blue
.ink:   dbf     d2,.group
        lea     160(a3),a3
        dbf     d3,.line
        ; Ochre rule below the title, ink gutters between menu cells.
        ; Retain the first and last scanlines for the reversible hover.
        tst.w   d6
        bne.s   .divide
        lea     -160(a3),a1
        moveq   #11,d2
.rule:  move.l  #$0000ffff,(a1)+
        move.l  #-1,(a1)+
        dbf     d2,.rule
        bra.s   .plain
.divide:
        lea     -320(a3),a1
        moveq   #5,d2
.rule2: move.l  #$ffff0000,(a1)+
        clr.l   (a1)+
        dbf     d2,.rule2
        lea     -19*160+40(a3),a1
        moveq   #16,d2
.seam:  ori.w   #1,(a1)
        andi.w  #$fffe,2(a1)
        andi.w  #$fffe,6(a1)
        lea     160(a1),a1
        dbf     d2,.seam
        ; Same glyph as the map, on the left of each numbered choice.
        tst.w   d6
        beq.s   .plain
        cmpi.w  #8,d6
        bhi.s   .plain
        movem.l d0-d1/a2,-(sp)
        lea     -18*160(a3),a3
        move.w  d6,d0
        move.w  #160,d2
        bsr     pin_badge
        movem.l (sp)+,d0-d1/a2
        addq.w  #8,d0
.plain: movea.l a2,a0
        addi.w  #10,d0
        addq.w  #6,d1
        bsr     draw_string_c15
.skip:  tst.b   (a2)+
        bne.s   .skip
        subq.w  #6,d1
        move.w  #160,d0
        addq.w  #1,d6
        btst    #0,d6
        beq.s   .again
        moveq   #64,d0
        addi.w  #20,d1
.again: cmpi.w  #11,d6
        blo.w   .cell
        rts
.title: dc.b "MARK TILE  X00 Y00      LIVE",0
        dc.b "1  QUESTION",0,"2  KEY",0
        dc.b "3  STASH",0,"4  DANGER",0
        dc.b "5  PUZZLE",0,"6  WATER",0
        dc.b "7  EXIT",0,"8  BOSS",0
        dc.b "0  CLEAR",0,"ESC  BACK",0
        even

; Preview both sides of a change. Only pin_menu_apply writes the packed pin.
pin_feedback:
        movem.l d0-d2/a0-a2,-(sp)
        lea     ftr_buf,a1
        lea     pin_help(pc),a0
        tst.w   d2
        beq.s   .print
        lea     .back(pc),a0
        cmpi.w  #10,d2
        beq.s   .print
        lea     .clear(pc),a0
        cmpi.w  #9,d2
        beq.s   .print
        lea     pin_lbl_ptrs,a2
        lea     .mark(pc),a0
        move.w  pin_selected,d1
        beq.s   .target
        cmpi.w  #8,d1
        bhi.s   .target
        lea     .change(pc),a0
        bsr     copy_str
        lsl.w   #2,d1
        movea.l (a2,d1.w),a0
        bsr     copy_str
        lea     .to(pc),a0
.target:
        bsr     copy_str
        lsl.w   #2,d2
        movea.l (a2,d2.w),a0
.print: bsr     copy_str
        clr.b   (a1)
        bsr     draw_footer_bar
        movem.l (sp)+,d0-d2/a0-a2
        rts
.clear: dc.b "REMOVE MARK FROM THIS TILE",0
.mark: dc.b "MARK TILE",0
.change: dc.b "CHANGE",0
.to: dc.b " TO",0
.back: dc.b "BACK WITHOUT CHANGING THIS TILE",0
        even

; d0 = 1..8, a3 = 16px cell, d2 = screen or strip stride.
; Preserve the two outer pixels on each side for walls and neighbouring tiles.
pin_badge:
        subq.w  #1,d0
        mulu.w  #28,d0
        lea     pin_glyphs,a2
        adda.w  d0,a2
        move.w  d4,-(sp)
        move.w  (a2)+,d4
        move.w  (a2)+,d1
        adda.w  d2,a3
        adda.w  d2,a3
        moveq   #11,d3
.row:   move.w  d4,d0
        and.w   (a2),d0
        andi.w  #$c003,(a3)
        or.w    d0,(a3)
        move.w  d1,d0
        and.w   (a2),d0
        andi.w  #$c003,2(a3)
        or.w    d0,2(a3)
        move.w  (a2)+,d0
        andi.w  #$c003,4(a3)
        or.w    d0,4(a3)
        ori.w   #$3ffc,6(a3)
        adda.w  d2,a3
        dbf     d3,.row
        move.w  (sp)+,d4
        rts

; get_level_info: d0=lvl -> d1=w, d2=h, d3=col_base (clobbers a0,d4,d5)
get_level_info:
        movea.l OFF_LVL_DESCS(a4),a0
        moveq   #0,d3
        moveq   #0,d4
.sum_lp:
        move.w  8(a0),d5
        move.w  d5,d1
        lsr.w   #6,d1
        andi.w  #$1F,d1
        addq.w  #1,d1
        cmp.w   d0,d4
        beq.s   .found
        add.w   d1,d3
        lea     16(a0),a0
        addq.w  #1,d4
        bra.s   .sum_lp
.found:
        move.w  d5,d2
        rol.w   #5,d2
        andi.w  #$1F,d2
        addq.w  #1,d2
        rts

; read_tile_byte: d0=lvl, d1=x, d2=y -> d0.b ($FF if OOB)
read_tile_byte:
        movem.l d1-d6/a0,-(sp)
        move.w  d1,d6
        move.w  d2,-(sp)
        bsr     get_level_info
        move.w  (sp)+,d4
        tst.w   d6
        bmi.s   .oob
        cmp.w   d1,d6
        bge.s   .oob
        tst.w   d4
        bmi.s   .oob
        cmp.w   d2,d4
        bge.s   .oob
        ; get_level_info leaves a0 on this level's descriptor.
        mulu.w  d2,d6
        moveq   #0,d0
        move.w  (a0),d0                 ; unsigned byte offset into MAP_DATA
        add.l   d0,d6
        movea.l OFF_MAP_DATA(a4),a0
        adda.l  d6,a0
        moveq   #0,d0
        move.b  (a0,d4.w),d0
        bra.s   .rtb_done
.oob:
        moveq   #-1,d0
.rtb_done:
        movem.l (sp)+,d1-d6/a0
        rts

set_view_geometry:
        move.w  view_level,d0
        bsr     get_level_info
        move.w  d1,cur_lvl_w
        move.w  d2,cur_lvl_h
        move.w  d3,cur_col_base
        ; -$28B4 is already biased to the loaded level. Browsing another
        ; floor requires its own base. Only COL_OBJ_IDX is global.
        moveq   #0,d0
        move.w  (a0),d0
        add.l   OFF_MAP_DATA(a4),d0
        move.l  d0,cur_tiles
        rts

; read_cur_tile: uses cur_tiles, d4=tx, d5=ty -> d0.b
read_cur_tile:
        move.w  d4,d0
        mulu.w  cur_lvl_h,d0
        movea.l cur_tiles,a0
        adda.l  d0,a0
        moveq   #0,d0
        move.b  (a0,d5.w),d0
        rts

; get_tile_first_obj: d0=tx, d1=ty (uses cur_col_base) -> d0.w = first oid ($FFFE if none)
get_tile_first_obj:
        movem.l d1-d3/a0-a1,-(sp)
        move.w  cur_col_base,d2
        add.w   d0,d2                   ; col index
        move.w  d0,d3
        mulu.w  cur_lvl_h,d3
        movea.l cur_tiles,a0
        adda.l  d3,a0            ; col byte ptr
        btst    #4,(a0,d1.w)            ; tile has objects?
        beq.s   .gto_none
        ; Read starting OBJ_LIST index from COL_OBJ_IDX[col]
        movea.l OFF_COL_OBJ_IDX(a4),a1
        move.w  d2,d3
        add.w   d3,d3
        move.w  (a1,d3.w),d3            ; oi
        ; Advance oi for each row 0..ty-1 with bit 4 set
        move.w  d1,d0
        beq.s   .gto_fetch
        subq.w  #1,d0
.gto_scan:
        btst    #4,(a0)+
        beq.s   .gto_nxt
        addq.w  #1,d3
.gto_nxt:
        dbf     d0,.gto_scan
.gto_fetch:
        movea.l OFF_OBJ_LIST(a4),a0
        add.w   d3,d3
        move.w  (a0,d3.w),d0
        bra.s   .gto_out
.gto_none:
        move.w  #$FFFE,d0
.gto_out:
        movem.l (sp)+,d1-d3/a0-a1
        rts

; get_db_record: d0.w = oid -> a0 = record ptr (0 if invalid/empty/0-size DB)
get_db_record:
        movem.l d1-d3,-(sp)
        cmpi.w  #$FFFE,d0
        beq.s   .gdr_nil
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #2,d1
        andi.w  #$0F,d1                 ; db index 0..15
        move.w  d0,d2
        andi.w  #$03FF,d2               ; rec index
        ; Validate idx < DUNGEON_HDR+12+db*2
        movea.l OFF_DUN_HDR(a4),a0
        move.w  d1,d3
        add.w   d3,d3
        cmp.w   12(a0,d3.w),d2
        bhs.s   .gdr_nil
        ; Record size lookup
        lea     db_rec_sizes(pc),a0
        moveq   #0,d3
        move.b  (a0,d1.w),d3
        beq.s   .gdr_nil
        ; DB base pointer from OFF_DB_BASE(a4) + db*4
        lsl.w   #2,d1
        lea     OFF_DB_BASE(a4),a0
        movea.l (a0,d1.w),a0
        mulu.w  d3,d2
        adda.l  d2,a0
        bra.s   .gdr_out
.gdr_nil:
        suba.l  a0,a0
.gdr_out:
        movem.l (sp)+,d1-d3
        rts

; is_face_visited: d0=tx, d1=ty, d2=side (0..3) -> Z=0 if neighbor visited & in bounds
is_face_visited:
        movem.l d0-d3/a0,-(sp)
        andi.w  #3,d2
        lea     dir_dx(pc),a0
        move.b  (a0,d2.w),d3
        ext.w   d3
        add.w   d3,d0                   ; nx
        lea     dir_dy(pc),a0
        move.b  (a0,d2.w),d3
        ext.w   d3
        add.w   d3,d1                   ; ny
        cmp.w   cur_lvl_w,d0
        bhs.s   .ifv_no
        cmp.w   cur_lvl_h,d1
        bhs.s   .ifv_no
        move.w  d1,d2
        move.w  d0,d1
        move.w  view_level,d0
        lea     MAP_VISITED,a0
        bsr     test_tile_bit
        bra.s   .ifv_out
.ifv_no:
        moveq   #0,d0                   ; Z=1
.ifv_out:
        movem.l (sp)+,d0-d3/a0
        rts

; has_visited_neighbor: d4=tx, d5=ty -> Z=0 if any N/S/E/W visited
has_visited_neighbor:
        move.w  d4,d0
        move.w  d5,d1
        moveq   #0,d2
        bsr.s   is_face_visited
        bne.s   .hvn_y
        moveq   #1,d2
        bsr.s   is_face_visited
        bne.s   .hvn_y
        moveq   #2,d2
        bsr.s   is_face_visited
        bne.s   .hvn_y
        moveq   #3,d2
        bsr.s   is_face_visited
.hvn_y:
        rts

center_camera_on_party:
        move.w  OFF_PARTY_X(a4),d0
        lsl.w   #4,d0
        addi.w  #8-160,d0
        move.w  d0,target_px
        move.w  OFF_PARTY_Y(a4),d0
        lsl.w   #4,d0
        addi.w  #8-88,d0
        move.w  d0,target_py
        bsr.s   clamp_target
        rts

clamp_target:
        movem.l d0-d5/a0,-(sp)
        move.w  view_level,d0
        bsr     get_level_info
        move.w  d1,d4
        lsl.w   #4,d4
        subi.w  #320,d4
        bpl.s   .cx_pos
        moveq   #0,d4
.cx_pos:
        move.w  target_px,d5
        bpl.s   .cx_lo
        moveq   #0,d5
.cx_lo:
        cmp.w   d4,d5
        ble.s   .cx_hi
        move.w  d4,d5
.cx_hi:
        move.w  d5,target_px
        move.w  d2,d4
        lsl.w   #4,d4
        subi.w  #176,d4
        bpl.s   .cy_pos
        moveq   #0,d4
.cy_pos:
        move.w  target_py,d5
        bpl.s   .cy_lo
        moveq   #0,d5
.cy_lo:
        cmp.w   d4,d5
        ble.s   .cy_hi
        move.w  d4,d5
.cy_hi:
        move.w  d5,target_py
        movem.l (sp)+,d0-d5/a0
        rts

; step_cam_axis: d0.w = cur, d1.w = target -> d0.w = next (step = clamp(|delta|>>2, 1, 8))
step_cam_axis:
        move.w  d1,d2
        sub.w   d0,d2
        beq.s   .sca_done
        bpl.s   .sca_pos
        neg.w   d2
        lsr.w   #2,d2
        bne.s   .sca_n1
        moveq   #1,d2
.sca_n1:
        cmpi.w  #8,d2
        ble.s   .sca_n2
        moveq   #8,d2
.sca_n2:
        sub.w   d2,d0
        rts
.sca_pos:
        lsr.w   #2,d2
        bne.s   .sca_p1
        moveq   #1,d2
.sca_p1:
        cmpi.w  #8,d2
        ble.s   .sca_p2
        moveq   #8,d2
.sca_p2:
        add.w   d2,d0
.sca_done:
        rts

; Remember the pan position for each floor while browsing. On the first
; visit to a different floor find a mapped square, never the raw terrain.
remember_camera:
        move.w  view_level,d0
        move.l  floor_views,d2
        bset    d0,d2
        move.l  d2,floor_views
        lsl.w   #2,d0
        lea     floor_cameras,a0
        move.w  cam_px,(a0,d0.w)
        move.w  cam_py,2(a0,d0.w)
        rts

restore_camera:
        move.w  view_level,d0
        move.l  floor_views,d2
        btst    d0,d2
        beq.s   .first
        lsl.w   #2,d0
        lea     floor_cameras,a0
        move.w  (a0,d0.w),target_px
        move.w  2(a0,d0.w),target_py
        bra     clamp_target
.first: cmp.w   OFF_PARTY_LVL(a4),d0
        beq     center_camera_on_party
        moveq   #0,d7
        bra.s   find_map_tile

; Search one 32x32 bitmap in reading order. d7=1 requires a pin.
next_map_pin:
        bsr     ov_leave
        moveq   #1,d7
find_map_tile:
        bsr     set_view_geometry
        moveq   #-1,d6
        tst.w   d7
        beq.s   .start
        move.w  pin_index,d6
.start: move.w  #1023,d3
        lea     MAP_VISITED,a0
        move.w  view_level,d0
        lsl.w   #7,d0
        adda.w  d0,a0
.loop:  addq.w  #1,d6
        andi.w  #1023,d6
        move.w  d6,d0
        lsr.w   #3,d0
        btst    d6,(a0,d0.w)
        beq.s   .skip
        move.w  d6,d4
        andi.w  #31,d4
        move.w  d6,d5
        lsr.w   #5,d5
        cmp.w   cur_lvl_w,d4
        bhs.s   .skip
        cmp.w   cur_lvl_h,d5
        bhs.s   .skip
        tst.w   d7
        beq.s   .found
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        move.l  a0,-(sp)
        bsr     get_tile_pin
        movea.l (sp)+,a0
        tst.w   d0
        bne.s   .found
.skip:  dbf     d3,.loop
        tst.w   d7
        beq     clamp_target
        lea     no_pins(pc),a0
        lea     ftr_buf,a1
        bsr     copy_str
        clr.b   (a1)
        bsr     cursor_restore
        bsr     draw_footer_bar
        bra     cursor_draw
.found:
zoom_to_tile:
        lsl.w   #4,d4
        addq.w  #8,d4
        lsl.w   #4,d5
        addq.w  #8,d5
        move.w  d4,target_px
        subi.w  #160,target_px
        move.w  d5,target_py
        subi.w  #88,target_py
        bsr     clamp_target
        tst.w   d7
        beq.s   .done
        move.w  d6,pin_index
        sub.w   target_px,d4
        sub.w   target_py,d5
        addi.w  #MAP_Y0,d5
        move.w  d4,OFF_MOUSE_X(a4)
        move.w  d5,OFF_MOUSE_Y(a4)
        move.w  target_px,cam_px
        move.w  target_py,cam_py
        move.w  #1,map_dirty
.done:  rts

switch_visited_floor:
        move.l  lvl_visited_mask,d2
        beq.s   .sw_done
        move.w  view_level,d1
        moveq   #13,d3
.sw_lp:
        add.w   d0,d1
        bpl.s   .sw_lo
        moveq   #13,d1
.sw_lo:
        cmpi.w  #14,d1
        blt.s   .sw_hi
        moveq   #0,d1
.sw_hi:
        btst    d1,d2
        bne.s   .sw_hit
        dbf     d3,.sw_lp
        bra.s   .sw_done
.sw_hit:
        cmp.w   view_level,d1
        beq.s   .sw_done
        bsr     remember_camera
        move.w  d1,view_level
        move.w  #-1,pin_index
        bsr     restore_camera
        move.w  target_px,cam_px
        move.w  target_py,cam_py
        move.w  #1,map_dirty
.sw_done:
        rts

; ============================================================================
; Renderer: map_render_full, draw_header_bar, draw_footer_bar
; Zero-flicker: header and footer clear+draw immediately back-to-back!
; ============================================================================
draw_header_bar:
        movem.l d0-d1/a0,-(sp)
        lea     MAP_FB,a0
        ; Blue label behind LIVE MAP, brown navigation bar.
        moveq   #10,d1
.th_row:
        moveq   #3,d0
.badge:
        move.l  #$FFFFFFFF,(a0)+
        move.l  #$0000FFFF,(a0)+
        dbf     d0,.badge
        ; 64..111 floor control. Two ochre tabs around the level badge.
        move.l  #$ffffffff,(a0)+
        clr.l   (a0)+
        move.l  #$0000ffff,(a0)+
        clr.l   (a0)+
        move.l  #$ffffffff,(a0)+
        clr.l   (a0)+
        moveq   #5,d0
.th_lp:
        move.l  #$0000FFFF,(a0)+
        move.l  #$00000000,(a0)+
        dbf     d0,.th_lp
        ; Navigation tabs, x=208..319. Leave dark gutters at 246 and 277.
        move.l  #$FFFFFFFF,(a0)+
        clr.l   (a0)+
        move.l  #$FFFFFFFF,(a0)+
        clr.l   (a0)+
        move.l  #$FC00FE00,(a0)+
        move.l  #$01FF0000,(a0)+
        clr.l   (a0)+
        move.l  #$FFFF0000,(a0)+
        move.l  #$03FF07FF,(a0)+
        move.l  #$F8000000,(a0)+
        move.l  #$FFFFFFFF,(a0)+
        clr.l   (a0)+
        move.l  #$FFFFFFFF,(a0)+
        clr.l   (a0)+
        dbf     d1,.th_row
        move.w  #20-1,d0
.th_sep:
        move.l  #$0000FFFF,(a0)+
        move.l  #$FFFFFFFF,(a0)+
        dbf     d0,.th_sep
        lea     hdr_buf,a0
        moveq   #4,d0
        moveq   #2,d1
        bsr     draw_string_c15
        movem.l (sp)+,d0-d1/a0
        rts

draw_footer_bar:
        movem.l d0-d1/a0,-(sp)
        lea     MAP_FB+188*160,a0
        move.w  #20-1,d0
.tf_sep:
        move.l  #$0000FFFF,(a0)+
        move.l  #$FFFFFFFF,(a0)+
        dbf     d0,.tf_sep
        move.w  #11*20-1,d0
.tf_lp:
        move.l  #$0000FFFF,(a0)+
        move.l  #$00000000,(a0)+
        dbf     d0,.tf_lp
        lea     ftr_buf,a0
        moveq   #4,d0
        move.w  #190,d1
        bsr     draw_string_c15
        movem.l (sp)+,d0-d1/a0
        rts

; render_single_tile: d4=tx, d5=ty, a3=dst, cur_stride.w set (preserves d4-d7/a3)
render_single_tile:
        movem.l d4-d7/a3,-(sp)
        move.l  a3,cur_tile_dst

        ; Flags: 0=blank, 1=wall border (edge pips), 2=visited walkable (pad+pin), 3=visited special (pin)
        lea     tile_blank,a2
        clr.b   cur_tile_flags
        cmp.w   cur_lvl_w,d4
        bhs.w   .blit_tile
        cmp.w   cur_lvl_h,d5
        bhs.w   .blit_tile

        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_VISITED,a0
        bsr     test_tile_bit
        bne.s   .is_visited

        ; Unvisited tile: draw solid wall ONLY if wall (0 or undiscovered 6) adjacent to visited
        bsr     read_cur_tile
        move.b  d0,d3
        lsr.b   #5,d3
        beq.s   .chk_adj
        cmpi.b  #6,d3
        bne.w   .blit_tile
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_DISCOVERED,a0
        bsr     test_tile_bit
        bne.w   .blit_tile
.chk_adj:
        bsr     has_visited_neighbor
        beq.w   .blit_tile
        lea     tile_wall,a2
        move.b  #1,cur_tile_flags
        bra.w   .blit_tile

.is_visited:
        bsr     read_cur_tile
        move.b  d0,d3
        lsr.b   #5,d0
        beq.s   .t_wall
        cmpi.b  #1,d0
        beq.s   .t_floor
        cmpi.b  #2,d0
        beq.s   .t_pit
        cmpi.b  #3,d0
        beq.s   .t_stairs
        cmpi.b  #4,d0
        beq.w   .t_door
        cmpi.b  #5,d0
        beq.w   .t_tele
        cmpi.b  #6,d0
        beq.w   .t_false
        lea     tile_floor,a2
        move.b  #2,cur_tile_flags
        bra.w   .blit_tile

.t_wall:
        lea     tile_wall,a2
        move.b  #1,cur_tile_flags
        bra.w   .blit_tile
.t_floor:
        lea     tile_floor,a2
        move.b  #2,cur_tile_flags
        bra.w   .blit_tile
.t_pit:
        btst    #0,d3
        beq.s   .pit_vis
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_DISCOVERED,a0
        bsr     test_tile_bit
        beq.s   .t_floor
.pit_vis:
        move.b  #3,cur_tile_flags
        btst    #3,d3
        beq.s   .pit_closed
        lea     tile_pit_open,a2
        bra.w   .blit_tile
.pit_closed:
        lea     tile_pit_closed,a2
        bra.w   .blit_tile
.t_stairs:
        move.b  #3,cur_tile_flags
        btst    #2,d3
        beq.s   .st_down
        lea     tile_stairs_up,a2
        bra.w   .blit_tile
.st_down:
        lea     tile_stairs_dn,a2
        bra.w   .blit_tile
.t_door:
        move.b  #3,cur_tile_flags
        btst    #3,d3
        beq.s   .door_ns
        move.b  d3,d0
        andi.b  #7,d0
        beq.s   .door_ew_o
        lea     tile_door_ew_c,a2
        bra.w   .blit_tile
.door_ew_o:
        lea     tile_door_ew_o,a2
        bra.w   .blit_tile
.door_ns:
        move.b  d3,d0
        andi.b  #7,d0
        beq.s   .door_ns_o
        lea     tile_door_ns_c,a2
        bra.w   .blit_tile
.door_ns_o:
        lea     tile_door_ns_o,a2
        bra.w   .blit_tile
.t_tele:
        btst    #2,d3
        bne.s   .tele_vis
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_DISCOVERED,a0
        bsr     test_tile_bit
        beq.w   .t_floor
.tele_vis:
        move.b  #3,cur_tile_flags
        lea     tile_tele,a2
        bra.w   .blit_tile
.t_false:
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_DISCOVERED,a0
        bsr     test_tile_bit
        beq.w   .t_wall
        move.b  #2,cur_tile_flags
        lea     tile_false_open,a2

.blit_tile:
        move.w  cur_stride,d1
        moveq   #15,d0
.bt_lp:
        move.l  (a2)+,(a3)
        move.l  (a2)+,4(a3)
        adda.w  d1,a3
        dbf     d0,.bt_lp

        move.b  cur_tile_flags,d0
        beq.s   .do_party               ; heading only on blank parchment
        cmpi.b  #1,d0
        beq.s   .do_wall_edges
        cmpi.b  #2,d0
        beq.s   .do_floor_pad
        bra.s   .do_pin

.do_wall_edges:
        bsr     draw_wall_edge_pips
        bra.s   .rst_out

.do_floor_pad:
        bsr     check_vis_floor_pad
        beq.s   .do_pin
        movea.l cur_tile_dst,a3
        lea     pad_overlay,a2
        bsr     blit_masked_16x16

.do_pin:
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        bsr     get_tile_pin
        tst.w   d0
        beq.s   .do_party
        movea.l cur_tile_dst,a3
        move.w  cur_stride,d2
        bsr     pin_badge

.do_party:
        move.w  OFF_PARTY_LVL(a4),d0
        cmp.w   view_level,d0
        bne.s   .rst_out
        cmp.w   OFF_PARTY_X(a4),d4
        bne.s   .rst_out
        cmp.w   OFF_PARTY_Y(a4),d5
        bne.s   .rst_out
        movea.l cur_tile_dst,a3
        move.w  OFF_PARTY_DIR(a4),d0
        andi.w  #3,d0
        mulu.w  #16*10,d0
        lea     arrow_sprites,a2
        adda.w  d0,a2
        bsr     blit_masked_16x16

.rst_out:
        movem.l (sp)+,d4-d7/a3
        rts

; render_tile_row: d0=ty, d1=tx0 -> renders 21 tiles (tx0..tx0+20) into ROW_STRIP (stride 168)
render_tile_row:
        movem.l d4-d7/a3,-(sp)
        move.w  #ROW_STRIDE,cur_stride
        move.w  d0,d5                   ; ty
        move.w  d1,d6                   ; tx0
        lea     ROW_STRIP,a3
        moveq   #20,d7                  ; 21 columns (0..20)
.rtr_lp:
        move.w  d6,d4
        bsr     render_single_tile
        addq.w  #1,d6
        addq.l  #8,a3
        dbf     d7,.rtr_lp
        movem.l (sp)+,d4-d7/a3
        rts

; render_tile_col2: d0=tx0, d1=ty0 -> renders 2 cols x 12 rows into COL_STRIP (stride 16)
render_tile_col2:
        movem.l d4-d7/a3,-(sp)
        move.w  #COL_STRIDE,cur_stride
        move.w  d0,d6                   ; tx0
        move.w  d1,d5                   ; ty
        lea     COL_STRIP,a3
        moveq   #11,d7                  ; 12 tile rows (0..11)
.rtc_lp:
        move.w  d6,d4
        bsr     render_single_tile
        addq.l  #8,a3
        move.w  d6,d4
        addq.w  #1,d4
        bsr     render_single_tile
        lea     248(a3),a3              ; advance 16 lines * 16 B - 8 B = 248 B
        addq.w  #1,d5
        dbf     d7,.rtc_lp
        movem.l (sp)+,d4-d7/a3
        rts

; copy_strip_rows_to_fb: d0=src_row0 (0..15), d1=dst_y (12..187), d2=n_rows (1..16), d3=sub_x (0..15)
copy_strip_rows_to_fb:
        movem.l d0-d7/a0-a6,-(sp)
        tst.w   d2
        ble.s   .csr_out
        move.w  d0,blit_arg0
        move.w  d1,blit_arg1
        move.w  d2,blit_arg2
        move.w  d3,blit_arg3
        tst.b   has_blitter
        beq.s   .csr_cpu
        pea     csr_blt_worker(pc)
        move.w  #$4D4E,-(sp)
        trap    #1
        addq.l  #6,sp
        bra.s   .csr_out
.csr_cpu:
        bsr     csr_cpu_worker
.csr_out:
        movem.l (sp)+,d0-d7/a0-a6
        rts

csr_blt_worker:
        lea     BLT_BASE,a6
        move.w  blit_arg0,d0
        mulu.w  #ROW_STRIDE,d0
        movea.l #ROW_STRIP,a0
        adda.l  d0,a0
        move.w  blit_arg1,d1
        mulu.w  #160,d1
        movea.l #MAP_FB,a1
        adda.l  d1,a1
        move.w  blit_arg2,d2            ; n_rows
        move.w  blit_arg3,d3            ; sub_x

        move.w  #8,$20(a6)              ; SRC_XINC
        move.w  #8,$2E(a6)              ; DST_XINC
        move.w  #8,$30(a6)              ; DST_YINC
        move.w  #$FFFF,$28(a6)
        move.w  #$FFFF,$2A(a6)
        move.w  #$FFFF,$2C(a6)
        move.w  #20,$36(a6)             ; XCOUNT
        move.b  #2,$3A(a6)              ; HOP = source
        move.b  #3,$3B(a6)              ; OP  = source
        tst.w   d3
        bne.s   .cb_sh
        move.w  #16,$22(a6)             ; SRC_YINC (168 - 152)
        clr.b   $3D(a6)                 ; SKEW = 0
        bra.s   .cb_go
.cb_sh:
        move.w  #8,$22(a6)              ; SRC_YINC (168 - 160 w/ FXSR)
        moveq   #16,d4
        sub.w   d3,d4
        ori.w   #$80,d4                 ; FXSR | (16 - sub_x)
        move.b  d4,$3D(a6)
.cb_go:
        moveq   #3,d7                   ; 4 planes
.cb_pl:
        move.l  a0,$24(a6)              ; SRC_ADDR
        move.l  a1,$32(a6)              ; DST_ADDR
        move.w  d2,$38(a6)              ; YCOUNT
.cb_wait:
        move.b  #$80,$3C(a6)            ; non-HOG (yields cleanly to IRQ)
        nop
        btst    #7,$3C(a6)
        bne.s   .cb_wait
        addq.l  #2,a0
        addq.l  #2,a1
        dbf     d7,.cb_pl
        rts

csr_cpu_worker:
        move.w  blit_arg0,d0
        mulu.w  #ROW_STRIDE,d0
        movea.l #ROW_STRIP,a0
        adda.l  d0,a0
        move.w  blit_arg1,d1
        mulu.w  #160,d1
        movea.l #MAP_FB,a1
        adda.l  d1,a1
        move.w  blit_arg2,d2
        subq.w  #1,d2
        move.w  blit_arg3,d3            ; sub_x
        bne.s   .cc_sh
.cc_a_row:
        moveq   #39,d0                  ; 160 B = 40 longs
.cc_a_lp:
        move.l  (a0)+,(a1)+
        dbf     d0,.cc_a_lp
        addq.l  #8,a0                   ; stride 168
        dbf     d2,.cc_a_row
        rts
.cc_sh:
.cc_s_row:
        moveq   #19,d0                  ; 20 word cols
.cc_s_col:
        moveq   #3,d1                   ; 4 planes
.cc_s_pl:
        move.w  (a0),d5
        swap    d5
        move.w  8(a0),d5
        lsl.l   d3,d5
        swap    d5
        move.w  d5,(a1)+
        addq.l  #2,a0
        dbf     d1,.cc_s_pl
        dbf     d0,.cc_s_col
        addq.l  #8,a0                   ; stride 168
        dbf     d2,.cc_s_row
        rts

; scroll_fb_delta: d0=dx (-15..15), d1=dy (-15..15) -> d0.w = 0 ok, 1 fallback full redraw
scroll_fb_delta:
        movem.l d1-d7/a0-a6,-(sp)
        move.w  d0,blit_arg0
        move.w  d1,blit_arg1
        tst.b   has_blitter
        beq.s   .sfd_cpu
        pea     sfd_blt_worker(pc)
        move.w  #$4D4E,-(sp)
        trap    #1
        addq.l  #6,sp
        moveq   #0,d0
        bra.s   .sfd_out
.sfd_cpu:
        bsr     sfd_cpu_worker
.sfd_out:
        movem.l (sp)+,d1-d7/a0-a6
        rts

sfd_blt_worker:
        lea     BLT_BASE,a6
        move.w  blit_arg0,d0            ; dx
        move.w  blit_arg1,d1            ; dy

        ; n_rows = 176 - abs(dy)
        move.w  d1,d2
        bpl.s   .sb_abs
        neg.w   d2
.sb_abs:
        move.w  #176,d3
        sub.w   d2,d3                   ; d3 = n_rows

        move.w  #$FFFF,$28(a6)
        move.w  #$FFFF,$2A(a6)
        move.w  #$FFFF,$2C(a6)
        move.w  #20,$36(a6)             ; XCOUNT
        move.b  #2,$3A(a6)              ; HOP = source
        move.b  #3,$3B(a6)              ; OP  = source

        tst.w   d0
        bne.s   .sb_hx

        ; Pure vertical scroll (dx == 0)
        move.w  #8,$20(a6)              ; SRC_XINC
        move.w  #8,$2E(a6)              ; DST_XINC
        clr.b   $3D(a6)                 ; SKEW = 0
        tst.w   d1
        bmi.s   .sb_v_up
        ; dy > 0: ascending rows
        move.w  #12,d4
        add.w   d1,d4
        mulu.w  #160,d4
        movea.l #MAP_FB,a0
        adda.l  d4,a0
        movea.l #MAP_FB+12*160,a1
        move.w  #8,$22(a6)
        move.w  #8,$30(a6)
        bra.w   .sb_run
.sb_v_up:
        ; dy < 0: descending rows
        move.w  #187,d4
        add.w   d1,d4
        mulu.w  #160,d4
        movea.l #MAP_FB,a0
        adda.l  d4,a0
        movea.l #MAP_FB+187*160,a1
        move.w  #-312,$22(a6)
        move.w  #-312,$30(a6)
        bra.w   .sb_run

.sb_hx:
        bmi.s   .sb_left
        ; dx > 0: screen pixels shift LEFT by dx (ascending X, FXSR=1, skew=16-dx)
        move.w  #8,$20(a6)
        move.w  #8,$2E(a6)
        moveq   #16,d4
        sub.w   d0,d4
        ori.w   #$80,d4
        move.b  d4,$3D(a6)
        tst.w   d1
        bmi.s   .sb_hl_up
        move.w  #12,d4
        add.w   d1,d4
        mulu.w  #160,d4
        movea.l #MAP_FB,a0
        adda.l  d4,a0
        movea.l #MAP_FB+12*160,a1
        move.w  #0,$22(a6)              ; SRC_YINC (160 - 160 w/ FXSR)
        move.w  #8,$30(a6)              ; DST_YINC (160 - 152)
        bra.w   .sb_run
.sb_hl_up:
        move.w  #187,d4
        add.w   d1,d4
        mulu.w  #160,d4
        movea.l #MAP_FB,a0
        adda.l  d4,a0
        movea.l #MAP_FB+187*160,a1
        move.w  #-320,$22(a6)           ; SRC_YINC (-160 - 160 w/ FXSR)
        move.w  #-312,$30(a6)           ; DST_YINC (-160 - 152)
        bra.w   .sb_run

.sb_left:
        ; dx < 0: screen pixels shift RIGHT by r=-dx (descending X from +152, FXSR=1, skew=r)
        move.w  #-8,$20(a6)
        move.w  #-8,$2E(a6)
        neg.w   d0
        ori.w   #$80,d0
        move.b  d0,$3D(a6)
        tst.w   d1
        bmi.s   .sb_hr_up
        move.w  #12,d4
        add.w   d1,d4
        mulu.w  #160,d4
        movea.l #MAP_FB+152,a0
        adda.l  d4,a0
        movea.l #MAP_FB+12*160+152,a1
        move.w  #320,$22(a6)            ; SRC_YINC (+312 - (-8) w/ FXSR)
        move.w  #312,$30(a6)            ; DST_YINC (+312 - 0)
        bra.s   .sb_run
.sb_hr_up:
        move.w  #187,d4
        add.w   d1,d4
        mulu.w  #160,d4
        movea.l #MAP_FB+152,a0
        adda.l  d4,a0
        movea.l #MAP_FB+187*160+152,a1
        move.w  #0,$22(a6)              ; SRC_YINC (-8 - (-8) w/ FXSR)
        move.w  #-8,$30(a6)             ; DST_YINC (-8 - 0)

.sb_run:
        moveq   #3,d7                   ; 4 planes
.sb_pl:
        move.l  a0,$24(a6)
        move.l  a1,$32(a6)
        move.w  d3,$38(a6)              ; YCOUNT = n_rows
.sb_wait:
        move.b  #$80,$3C(a6)            ; non-HOG (yields cleanly to IRQ)
        nop
        btst    #7,$3C(a6)
        bne.s   .sb_wait
        addq.l  #2,a0
        addq.l  #2,a1
        dbf     d7,.sb_pl
        rts

sfd_cpu_worker:
        move.w  blit_arg0,d0            ; dx
        beq.s   .sc_vert
        moveq   #1,d0                   ; CPU fallback: dx != 0 -> full redraw
        rts
.sc_vert:
        move.w  blit_arg1,d1            ; dy
        beq.w   .sc_ok
        bpl.s   .sc_down
        ; dy < 0: copy descending from (187+dy) -> 187
        move.w  #176,d7
        add.w   d1,d7
        subq.w  #1,d7
        move.w  #187,d2
        add.w   d1,d2
        mulu.w  #160,d2
        movea.l #MAP_FB,a0
        adda.l  d2,a0
        movea.l #MAP_FB+187*160,a1
.sc_up_lp:
        movem.l (a0),d0-d6/a2-a4        ; 10 longs = 40 B
        movem.l d0-d6/a2-a4,(a1)
        movem.l 40(a0),d0-d6/a2-a4
        movem.l d0-d6/a2-a4,40(a1)
        movem.l 80(a0),d0-d6/a2-a4
        movem.l d0-d6/a2-a4,80(a1)
        movem.l 120(a0),d0-d6/a2-a4
        movem.l d0-d6/a2-a4,120(a1)
        lea     -160(a0),a0
        lea     -160(a1),a1
        dbf     d7,.sc_up_lp
        bra.s   .sc_ok
.sc_down:
        ; dy > 0: copy ascending from (12+dy) -> 12
        move.w  #176,d7
        sub.w   d1,d7
        subq.w  #1,d7
        move.w  #12,d2
        add.w   d1,d2
        mulu.w  #160,d2
        movea.l #MAP_FB,a0
        adda.l  d2,a0
        movea.l #MAP_FB+12*160,a1
.sc_dn_lp:
        movem.l (a0),d0-d6/a2-a4
        movem.l d0-d6/a2-a4,(a1)
        movem.l 40(a0),d0-d6/a2-a4
        movem.l d0-d6/a2-a4,40(a1)
        movem.l 80(a0),d0-d6/a2-a4
        movem.l d0-d6/a2-a4,80(a1)
        movem.l 120(a0),d0-d6/a2-a4
        movem.l d0-d6/a2-a4,120(a1)
        lea     160(a0),a0
        lea     160(a1),a1
        dbf     d7,.sc_dn_lp
.sc_ok:
        moveq   #0,d0
        rts

; fill_exposed_vstrip: d0=map_y_start, d1=dst_y, d2=n_lines (1..15)
fill_exposed_vstrip:
        movem.l d0-d7/a0-a3,-(sp)
        move.w  d0,d4                   ; map_y_start
        move.w  d1,d5                   ; dst_y
        move.w  d2,d6                   ; n_lines
        move.w  d4,d7
        lsr.w   #4,d7                   ; ty
        andi.w  #15,d4                  ; sy (0..15)
        moveq   #16,d3
        sub.w   d4,d3                   ; avail = 16 - sy
        cmp.w   d6,d3
        ble.s   .fev_c1
        move.w  d6,d3                   ; n1 = min(n_lines, avail)
.fev_c1:
        move.w  d7,d0                   ; ty
        move.w  cam_px,d1
        lsr.w   #4,d1                   ; tx0
        move.w  d3,-(sp)                ; preserve n1 across render_tile_row
        bsr     render_tile_row
        move.w  (sp)+,d2                ; n1
        move.w  d4,d0                   ; src_row0 = sy
        move.w  d5,d1                   ; dst_y
        move.w  cam_px,d3
        andi.w  #15,d3                  ; sub_x
        move.w  d2,-(sp)
        bsr     copy_strip_rows_to_fb
        move.w  (sp)+,d3                ; n1
        sub.w   d3,d6                   ; rem = n_lines - n1
        ble.s   .fev_done
        add.w   d3,d5                   ; dst_y + n1
        addq.w  #1,d7                   ; ty + 1
        move.w  d7,d0
        move.w  cam_px,d1
        lsr.w   #4,d1
        bsr     render_tile_row
        moveq   #0,d0                   ; src_row0 = 0
        move.w  d5,d1
        move.w  d6,d2
        move.w  cam_px,d3
        andi.w  #15,d3
        bsr     copy_strip_rows_to_fb
.fev_done:
        movem.l (sp)+,d0-d7/a0-a3
        rts

; stamp_col_edge_to_fb: d0=is_right (0/1), d1=width (1..15), d2=sub_x (0..15), d3=sub_y (0..15)
stamp_col_edge_to_fb:
        movem.l d0-d7/a0-a6,-(sp)
        move.w  d0,blit_arg0            ; is_right
        move.w  d1,blit_arg1            ; width
        move.w  d2,blit_arg2            ; sub_x
        move.w  d3,blit_arg3            ; sub_y

        move.w  cam_px,d0
        lsr.w   #4,d0
        tst.w   blit_arg0
        beq.s   .sce_tx
        addi.w  #19,d0                  ; col 19 tile base
.sce_tx:
        move.w  cam_py,d1
        lsr.w   #4,d1
        bsr     render_tile_col2

        tst.b   has_blitter
        beq.s   .sce_cpu
        pea     sce_blt_worker(pc)
        move.w  #$4D4E,-(sp)
        trap    #1
        addq.l  #6,sp
        bra.s   .sce_out
.sce_cpu:
        bsr     sce_cpu_worker
.sce_out:
        movem.l (sp)+,d0-d7/a0-a6
        rts

sce_blt_worker:
        lea     BLT_BASE,a6
        move.w  blit_arg0,d0            ; is_right
        move.w  blit_arg1,d1            ; width (1..15)
        move.w  blit_arg2,d2            ; sub_x (0..15)
        move.w  blit_arg3,d3            ; sub_y (0..15)

        moveq   #16,d4
        sub.w   d1,d4
        move.l  #$0000FFFF,d5
        tst.w   d0
        beq.s   .sb_left_m
        lsr.w   d4,d5                   ; right: bottom `width` bits
        movea.l #MAP_FB+12*160+152,a1
        bra.s   .sb_set_m
.sb_left_m:
        lsl.w   d4,d5                   ; left: top `width` bits
        movea.l #MAP_FB+12*160,a1
.sb_set_m:
        move.w  d5,$28(a6)              ; ENDMASK1
        move.w  d5,$2A(a6)
        move.w  d5,$2C(a6)
        move.w  #8,$20(a6)              ; SRC_XINC
        move.w  #8,$2E(a6)              ; DST_XINC
        move.w  #160,$30(a6)            ; DST_YINC (XCOUNT=1)
        move.w  #1,$36(a6)              ; XCOUNT = 1
        move.b  #2,$3A(a6)              ; HOP = source
        move.b  #3,$3B(a6)              ; OP  = source
        tst.w   d2
        bne.s   .sb_sh
        move.w  #16,$22(a6)             ; SRC_YINC (stride 16, XCOUNT=1)
        clr.b   $3D(a6)
        bra.s   .sb_src
.sb_sh:
        move.w  #8,$22(a6)              ; SRC_YINC (16 - 8 w/ FXSR)
        moveq   #16,d4
        sub.w   d2,d4
        ori.w   #$80,d4
        move.b  d4,$3D(a6)
.sb_src:
        mulu.w  #COL_STRIDE,d3
        movea.l #COL_STRIP,a0
        adda.l  d3,a0
        moveq   #3,d7                   ; 4 planes
.sb_pl:
        move.l  a0,$24(a6)
        move.l  a1,$32(a6)
        move.w  #176,$38(a6)            ; YCOUNT = 176
.sb_wait:
        move.b  #$80,$3C(a6)            ; non-HOG (yields cleanly to IRQ)
        nop
        btst    #7,$3C(a6)
        bne.s   .sb_wait
        addq.l  #2,a0
        addq.l  #2,a1
        dbf     d7,.sb_pl
        rts

sce_cpu_worker:
        move.w  blit_arg0,d0
        move.w  blit_arg1,d1
        move.w  blit_arg2,d2            ; sub_x
        move.w  blit_arg3,d3            ; sub_y
        moveq   #16,d4
        sub.w   d1,d4
        move.w  #$FFFF,d5
        tst.w   d0
        beq.s   .sc_lm
        lsr.w   d4,d5
        movea.l #MAP_FB+12*160+152,a1
        bra.s   .sc_m
.sc_lm:
        lsl.w   d4,d5
        movea.l #MAP_FB+12*160,a1
.sc_m:
        move.w  d5,d6
        not.w   d6                      ; ~mask
        mulu.w  #COL_STRIDE,d3
        movea.l #COL_STRIP,a0
        adda.l  d3,a0
        move.w  #175,d7
.sc_row:
        moveq   #3,d4
.sc_pl:
        tst.w   d2
        beq.s   .sc_al
        move.w  (a0),d0
        swap    d0
        move.w  8(a0),d0
        lsl.l   d2,d0
        swap    d0
        bra.s   .sc_wr
.sc_al:
        move.w  (a0),d0
.sc_wr:
        and.w   d5,d0
        and.w   d6,(a1)
        or.w    d0,(a1)
        addq.l  #2,a0
        addq.l  #2,a1
        dbf     d4,.sc_pl
        addq.l  #8,a0                   ; stride 16
        lea     152(a1),a1              ; stride 160
        dbf     d7,.sc_row
        rts

; map_scroll_delta: incremental 1px scroll from (prev_cam_px, prev_cam_py) -> (cam_px, cam_py)
map_scroll_delta:
        movem.l d0-d7/a0-a6,-(sp)
        bsr     set_view_geometry

        move.w  cam_px,d4
        sub.w   prev_cam_px,d4          ; dx
        move.w  cam_py,d5
        sub.w   prev_cam_py,d5          ; dy
        tst.w   d4
        bne.s   .msd_chk
        tst.w   d5
        beq.w   .msd_done
.msd_chk:
        cmpi.w  #15,d4
        bgt.w   .msd_full
        cmpi.w  #-15,d4
        blt.w   .msd_full
        cmpi.w  #15,d5
        bgt.w   .msd_full
        cmpi.w  #-15,d5
        blt.w   .msd_full

        move.w  d4,d0
        move.w  d5,d1
        bsr     scroll_fb_delta
        tst.w   d0
        bne.w   .msd_full

        ; Fill newly exposed vertical strip (top or bottom)
        tst.w   d5
        beq.s   .msd_h
        bmi.s   .msd_top
        move.w  cam_py,d0
        addi.w  #176,d0
        sub.w   d5,d0                   ; map_y_start
        move.w  #188,d1
        sub.w   d5,d1                   ; dst_y
        move.w  d5,d2                   ; n_lines = dy
        bsr     fill_exposed_vstrip
        bra.s   .msd_h
.msd_top:
        move.w  cam_py,d0               ; map_y_start
        moveq   #12,d1                  ; dst_y
        move.w  d5,d2
        neg.w   d2                      ; n_lines = -dy
        bsr     fill_exposed_vstrip

.msd_h:
        ; Stamp newly exposed horizontal edge (left or right)
        tst.w   d4
        beq.s   .msd_save
        bmi.s   .msd_left
        moveq   #1,d0                   ; is_right = 1
        move.w  d4,d1                   ; width = dx
        bra.s   .msd_col
.msd_left:
        moveq   #0,d0                   ; is_right = 0
        move.w  d4,d1
        neg.w   d1                      ; width = -dx
.msd_col:
        move.w  cam_px,d2
        andi.w  #15,d2
        move.w  cam_py,d3
        andi.w  #15,d3
        bsr     stamp_col_edge_to_fb

.msd_save:
        move.w  cam_px,prev_cam_px
        move.w  cam_py,prev_cam_py
        move.w  cam_px,CAM_PX_SAVE
        move.w  cam_py,CAM_PY_SAVE
.msd_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts
.msd_full:
        movem.l (sp)+,d0-d7/a0-a6
        bsr     map_render_canvas
        rts

map_render_full:
        bsr.s   map_render_canvas
        bsr     cursor_draw
        rts

map_render_canvas:
        movem.l d0-d7/a0-a6,-(sp)
        clr.w   cursor_drawn

        bsr     draw_header_bar

        bsr     set_view_geometry

        move.w  cam_px,d4
        lsr.w   #4,d4                   ; tx0
        move.w  cam_px,d5
        andi.w  #15,d5                  ; sub_x
        move.w  cam_py,d6
        lsr.w   #4,d6                   ; ty0
        move.w  cam_py,d7
        andi.w  #15,d7                  ; sub_y

        ; Row 0: [sub_y .. 15] -> dst_y = 12, count = 16 - sub_y
        move.w  d6,d0                   ; ty0
        move.w  d4,d1                   ; tx0
        bsr     render_tile_row
        move.w  d7,d0                   ; src_row0 = sub_y
        moveq   #12,d1                  ; dst_y = 12
        moveq   #16,d2
        sub.w   d7,d2                   ; n_rows = 16 - sub_y
        move.w  d5,d3                   ; sub_x
        bsr     copy_strip_rows_to_fb

        ; Rows 1..10: full 16 lines each
        move.w  #12+16,d2
        sub.w   d7,d2                   ; cur dst_y
        moveq   #1,d3                   ; row index 1..10
.mrf_lp:
        move.w  d6,d0
        add.w   d3,d0                   ; ty0 + r
        move.w  d4,d1                   ; tx0
        move.w  d2,-(sp)
        move.w  d3,-(sp)
        bsr     render_tile_row
        move.w  (sp),d3
        move.w  2(sp),d2
        moveq   #0,d0
        move.w  d2,d1
        moveq   #16,d2
        move.w  d5,d3
        bsr     copy_strip_rows_to_fb
        move.w  (sp)+,d3
        move.w  (sp)+,d2
        addi.w  #16,d2
        addq.w  #1,d3
        cmpi.w  #11,d3
        blt.s   .mrf_lp

        ; Row 11 (only if sub_y != 0): [0 .. sub_y-1] -> dst_y = 188 - sub_y, count = sub_y
        tst.w   d7
        beq.s   .mrf_fin
        move.w  d6,d0
        addi.w  #11,d0                  ; ty0 + 11
        move.w  d4,d1                   ; tx0
        bsr     render_tile_row
        moveq   #0,d0
        move.w  #188,d1
        sub.w   d7,d1
        move.w  d7,d2
        move.w  d5,d3
        bsr     copy_strip_rows_to_fb

.mrf_fin:
        move.w  cam_px,prev_cam_px
        move.w  cam_py,prev_cam_py
        move.w  cam_px,CAM_PX_SAVE
        move.w  cam_py,CAM_PY_SAVE

        bsr     draw_footer_bar

        movem.l (sp)+,d0-d7/a0-a6
        rts

; blit_masked_16x16: a2=16*(mask,p0,p1,p2,p3), a3=dst word0, cur_stride.w
blit_masked_16x16:
        move.w  cur_stride,d2
        moveq   #15,d0
.bm_lp:
        move.w  (a2)+,d1
        not.w   d1
        and.w   d1,(a3)
        and.w   d1,2(a3)
        and.w   d1,4(a3)
        and.w   d1,6(a3)
        move.w  (a2)+,d1
        or.w    d1,(a3)
        move.w  (a2)+,d1
        or.w    d1,2(a3)
        move.w  (a2)+,d1
        or.w    d1,4(a3)
        move.w  (a2)+,d1
        or.w    d1,6(a3)
        adda.w  d2,a3
        dbf     d0,.bm_lp
        rts

; check_vis_floor_pad: d4=tx, d5=ty -> Z=0 if visible DB3 floor pad (gfx>0)
check_vis_floor_pad:
        movem.l d0-d3/a0,-(sp)
        move.w  d4,d0
        move.w  d5,d1
        bsr     get_tile_first_obj
        moveq   #31,d3
.cfp_lp:
        cmpi.w  #$FFFE,d0
        beq.s   .cfp_no
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #2,d1
        andi.w  #$0F,d1
        bsr     get_db_record
        move.l  a0,d2
        beq.s   .cfp_no
        cmpi.w  #3,d1                   ; DB3 actuator?
        bne.s   .cfp_nxt
        move.w  2(a0),d2
        andi.w  #$7F,d2
        beq.s   .cfp_nxt
        move.w  4(a0),d2
        andi.w  #$F000,d2               ; graphic > 0?
        bne.s   .cfp_yes
.cfp_nxt:
        move.w  (a0),d0
        dbf     d3,.cfp_lp
.cfp_no:
        moveq   #0,d0
        bra.s   .cfp_out
.cfp_yes:
        moveq   #1,d0
.cfp_out:
        movem.l (sp)+,d0-d3/a0
        rts

; draw_wall_edge_pips: d4=tx, d5=ty, cur_tile_dst set
; Cyan (12)=mirror (DB3 atype==127), Gold (14)=visible DB2, Crimson (13)=discovered DB3 switch
draw_wall_edge_pips:
        movem.l d0-d7/a0-a3,-(sp)
        ; Check if wall is discovered (for hidden switch spoiler gating)
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_DISCOVERED,a0
        bsr     test_tile_bit
        sne     d7                      ; d7.b = $FF if discovered

        move.w  d4,d0
        move.w  d5,d1
        bsr     get_tile_first_obj
        moveq   #31,d6
.wep_lp:
        cmpi.w  #$FFFE,d0
        beq.w   .wep_done
        move.w  d0,d3                   ; save oid
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #2,d1
        andi.w  #$0F,d1                 ; db
        bsr     get_db_record
        move.l  a0,d2
        beq.w   .wep_done
        move.w  (a0),-(sp)              ; save next oid

        ; Compute side = (oid >> 14) & 3; skip if neighbor not visited
        move.w  d3,d2
        rol.w   #2,d2
        andi.w  #3,d2
        move.w  d4,d0
        move.w  d5,d1
        bsr     is_face_visited
        beq.s   .wep_skip

        move.w  d3,d1
        lsr.w   #8,d1
        lsr.w   #2,d1
        andi.w  #$0F,d1
        cmpi.w  #3,d1
        beq.s   .wep_db3
        cmpi.w  #2,d1
        bne.s   .wep_skip
        ; DB2 visible wall inscription? (w2 & 1 -> low byte at 3(a0)!)
        btst    #0,3(a0)
        beq.s   .wep_skip
        moveq   #14,d1                  ; gold plaque
        bsr     stamp_edge_pip
        bra.s   .wep_skip
.wep_db3:
        move.w  2(a0),d0
        andi.w  #$7F,d0
        beq.s   .wep_skip
        cmpi.w  #127,d0
        beq.s   .wep_mirror
        tst.b   d7                      ; non-mirror switch: ONLY if discovered!
        beq.s   .wep_skip
        moveq   #13,d1                  ; crimson switch pip
        bsr     stamp_edge_pip
        bra.s   .wep_skip
.wep_mirror:
        moveq   #12,d1                  ; cyan champion mirror pip
        bsr     stamp_edge_pip
.wep_skip:
        move.w  (sp)+,d0
        dbf     d6,.wep_lp
.wep_done:
        movem.l (sp)+,d0-d7/a0-a3
        rts

; stamp_edge_pip: d2=side (0=N,1=E,2=S,3=W), d1=color (0..15), cur_tile_dst, cur_stride.w
stamp_edge_pip:
        movem.l d0-d5/a0,-(sp)
        movea.l cur_tile_dst,a0
        move.w  cur_stride,d5
        andi.w  #3,d2
        beq.s   .sep_n
        cmpi.w  #1,d2
        beq.s   .sep_e
        cmpi.w  #2,d2
        beq.s   .sep_s
        ; West edge (left 2 px, y=4..11)
        move.w  d5,d0
        lsl.w   #2,d0
        adda.w  d0,a0
        move.w  #$C000,d3
        bra.s   .sep_vert
.sep_e:
        ; East edge (right 2 px, y=4..11)
        move.w  d5,d0
        lsl.w   #2,d0
        adda.w  d0,a0
        move.w  #$0003,d3
.sep_vert:
        moveq   #7,d4
.sv_lp:
        bsr.s   map_plot_mask
        adda.w  d5,a0
        dbf     d4,.sv_lp
        bra.s   .sep_out
.sep_n:
        ; North edge (top 2 px, x=4..11)
        move.w  #$0FF0,d3
        bsr.s   map_plot_mask
        adda.w  d5,a0
        bsr.s   map_plot_mask
        bra.s   .sep_out
.sep_s:
        ; South edge (bottom 2 px, x=4..11)
        move.w  d5,d0
        mulu.w  #14,d0
        adda.w  d0,a0
        move.w  #$0FF0,d3
        bsr.s   map_plot_mask
        adda.w  d5,a0
        bsr.s   map_plot_mask
.sep_out:
        movem.l (sp)+,d0-d5/a0
        rts

map_plot_mask:
        move.w  d3,d0
        not.w   d0
        and.w   d0,(a0)
        and.w   d0,2(a0)
        and.w   d0,4(a0)
        and.w   d0,6(a0)
        btst    #0,d1
        beq.s   .pm1
        or.w    d3,(a0)
.pm1:   btst    #1,d1
        beq.s   .pm2
        or.w    d3,2(a0)
.pm2:   btst    #2,d1
        beq.s   .pm3
        or.w    d3,4(a0)
.pm3:   btst    #3,d1
        beq.s   .pm4
        or.w    d3,6(a0)
.pm4:   rts

; ============================================================================
; Mouse Cursor Save / Restore / Draw (clips cleanly at right/bottom edge)
; ============================================================================
cursor_restore:
        tst.w   cursor_drawn
        beq.s   .cr_out
        movem.l d0-d3/a0-a1,-(sp)
        move.w  cursor_x,d0
        move.w  cursor_y,d1
        move.w  d0,d2
        lsr.w   #4,d2                   ; word col
        move.w  d1,d3
        mulu.w  #160,d3
        move.w  d2,d0
        lsl.w   #3,d0
        ext.l   d0
        add.l   d0,d3
        movea.l #MAP_FB,a1
        adda.l  d3,a1
        lea     cursor_bg,a0

        moveq   #16,d3
        move.w  #200,d0
        sub.w   d1,d0
        cmp.w   d3,d0
        bge.s   .cr_h_ok
        move.w  d0,d3
.cr_h_ok:
        subq.w  #1,d3
        bmi.s   .cr_clr
.cr_lp:
        move.l  (a0)+,(a1)
        move.l  (a0)+,4(a1)
        cmpi.w  #19,d2
        bge.s   .cr_nosp
        move.l  (a0)+,8(a1)
        move.l  (a0)+,12(a1)
        bra.s   .cr_nxt
.cr_nosp:
        addq.l  #8,a0
.cr_nxt:
        lea     160(a1),a1
        dbf     d3,.cr_lp
.cr_clr:
        clr.w   cursor_drawn
        movem.l (sp)+,d0-d3/a0-a1
.cr_out:
        rts

cursor_draw:
        movem.l d0-d7/a0-a3,-(sp)
        move.w  OFF_MOUSE_X(a4),d4
        move.w  OFF_MOUSE_Y(a4),d5
        cmpi.w  #319,d4
        bls.s   .cd_xok
        move.w  #319,d4
.cd_xok:
        cmpi.w  #199,d5
        bls.s   .cd_yok
        move.w  #199,d5
.cd_yok:
        move.w  d4,cursor_x
        move.w  d5,cursor_y
        move.w  d4,d0
        swap    d0
        move.w  d5,d0
        move.l  d0,prev_mouse_xy

        move.w  d4,d2
        lsr.w   #4,d2                   ; word col
        move.w  d4,d6
        andi.w  #15,d6                  ; pixel shift 0..15

        move.w  d5,d3
        mulu.w  #160,d3
        move.w  d2,d0
        lsl.w   #3,d0
        ext.l   d0
        add.l   d0,d3
        movea.l #MAP_FB,a1
        adda.l  d3,a1
        lea     cursor_bg,a0
        lea     cursor_sprite,a2

        moveq   #16,d3
        move.w  #200,d0
        sub.w   d5,d0
        cmp.w   d3,d0
        bge.s   .cd_h_ok
        move.w  d0,d3
.cd_h_ok:
        subq.w  #1,d3
        bmi.w   .cd_done
.cd_lp:
        ; Save background words
        move.l  (a1),(a0)+
        move.l  4(a1),(a0)+
        cmpi.w  #19,d2
        bge.s   .cd_bg_ns
        move.l  8(a1),(a0)+
        move.l  12(a1),(a0)+
        bra.s   .cd_dr
.cd_bg_ns:
        addq.l  #8,a0
.cd_dr:
        ; Shift mask
        moveq   #0,d0
        move.w  (a2)+,d0
        swap    d0
        lsr.l   d6,d0
        move.w  d0,d7                   ; lo16 mask spill
        not.w   d7
        swap    d0
        not.w   d0                      ; hi16 ~mask
        and.w   d0,(a1)
        and.w   d0,2(a1)
        and.w   d0,4(a1)
        and.w   d0,6(a1)
        cmpi.w  #19,d2
        bge.s   .cd_planes
        and.w   d7,8(a1)
        and.w   d7,10(a1)
        and.w   d7,12(a1)
        and.w   d7,14(a1)
.cd_planes:
        moveq   #0,d1                   ; plane offset 0,2,4,6
.cd_pl:
        moveq   #0,d0
        move.w  (a2)+,d0
        swap    d0
        lsr.l   d6,d0
        cmpi.w  #19,d2
        bge.s   .cd_pl_nosp
        or.w    d0,8(a1,d1.w)
.cd_pl_nosp:
        swap    d0
        or.w    d0,(a1,d1.w)
        addq.w  #2,d1
        cmpi.w  #8,d1
        blt.s   .cd_pl
        lea     160(a1),a1
        dbf     d3,.cd_lp

        move.w  #1,cursor_drawn
.cd_done:
        movem.l (sp)+,d0-d7/a0-a3
        rts

; ============================================================================
; Header & Hover-Inspect Text Builders + 68000 5-bit TEXT_DATA Decoder
; ============================================================================
build_header_str:
        lea     hdr_buf,a0
        lea     hdr_tmpl,a1
        move.w  view_level,d0
        cmp.w   OFF_PARTY_LVL(a4),d0
        beq.s   .cp
        lea     hdr_away,a1
.cp:
        move.b  (a1)+,(a0)+
        bne.s   .cp
        lea     hdr_buf+14,a0
        move.w  view_level,d0
        bsr     fmt_2dec
        move.w  OFF_PARTY_LVL(a4),d0
        cmp.w   view_level,d0
        beq.s   .here
        lea     hdr_buf+26,a0
        bsr     fmt_2dec
        bra.s   .light
.here:  lea     hdr_buf+20,a0
        move.w  OFF_PARTY_X(a4),d0
        bsr     fmt_2dec
        lea     hdr_buf+24,a0
        move.w  OFF_PARTY_Y(a4),d0
        bsr     fmt_2dec
.light: lea     hdr_buf+29,a0
        cmpi.w  #5,OFF_DARKNESS(a4)
        blt.s   .not_dark
        move.b  #'D',(a0)+
        move.b  #'A',(a0)+
        move.b  #'R',(a0)+
        move.b  #'K',(a0)+
        move.b  #'!',(a0)+
        rts
.not_dark:
        move.w  OFF_PARTY_DIR(a4),d0
        andi.w  #3,d0
        mulu.w  #5,d0
        lea     .compass(pc),a1
        adda.w  d0,a1
        moveq   #4,d0
.copy:  move.b  (a1)+,(a0)+
        dbf     d0,.copy
        rts
.compass: dc.b "NORTHEAST SOUTHWEST "

; build_hover_str: inspects hovered tile & fills ftr_buf (max 52 chars)
build_hover_str:
        movem.l d0-d7/a0-a3,-(sp)
        bsr     set_view_geometry

        move.w  OFF_MOUSE_Y(a4),d5
        cmpi.w  #MAP_Y0,d5
        blt.w   .bh_header
        cmpi.w  #MAP_Y1,d5
        bge.w   .bh_default
        move.w  OFF_MOUSE_X(a4),d4
        add.w   cam_px,d4
        lsr.w   #4,d4                   ; hover tx
        subi.w  #MAP_Y0,d5
        add.w   cam_py,d5
        lsr.w   #4,d5                   ; hover ty

        cmp.w   cur_lvl_w,d4
        bhs.w   .bh_default
        cmp.w   cur_lvl_h,d5
        bhs.w   .bh_default

        ; Format "(XX,YY) " into ftr_buf
        lea     ftr_buf,a1
        move.b  #'(',(a1)+
        move.w  d4,d0
        movea.l a1,a0
        bsr     fmt_2dec
        movea.l a0,a1
        move.b  #',',(a1)+
        move.w  d5,d0
        movea.l a1,a0
        bsr     fmt_2dec
        movea.l a0,a1
        move.b  #')',(a1)+
        move.b  #' ',(a1)+

        ; Check visited vs wall border
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_VISITED,a0
        bsr     test_tile_bit
        bne.w   .bh_visited

        ; Unvisited: only describe if wall adjacent to visited
        bsr     read_cur_tile
        move.b  d0,d3
        lsr.b   #5,d3
        beq.s   .bh_wall_chk
        cmpi.b  #6,d3
        bne.w   .bh_default
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_DISCOVERED,a0
        bsr     test_tile_bit
        bne.w   .bh_default
.bh_wall_chk:
        bsr     has_visited_neighbor
        beq.w   .bh_default

.bh_wall:
        bsr     describe_wall_tile
        bra.w   .bh_done

.bh_visited:
        bsr     read_cur_tile
        move.b  d0,d3
        lsr.b   #5,d0
        beq.s   .bh_wall
        cmpi.b  #1,d0
        beq.s   .bh_floor
        cmpi.b  #2,d0
        beq.s   .bh_pit
        cmpi.b  #3,d0
        beq.w   .bh_stairs
        cmpi.b  #4,d0
        beq.w   .bh_door
        cmpi.b  #5,d0
        beq.w   .bh_tele
        cmpi.b  #6,d0
        beq.w   .bh_false
        lea     s_floor(pc),a0
        bsr     copy_str
        bra.w   .bh_pin

.bh_floor:
        ; Check if this floor tile holds a champion mirror DB2 text (w2&1==0)
        bsr     find_floor_mirror_text
        beq.s   .bh_fl_pad
        move.w  d0,-(sp)
        lea     s_floor_sep(pc),a0
        bsr     copy_str
        move.w  (sp)+,d0
        moveq   #1,d1                   ; is_mirror=1
        moveq   #27,d7                  ; leave room for longest pin
        bsr     decode_dm_text
        bra.w   .bh_pin
.bh_fl_pad:
        bsr     check_vis_floor_pad
        beq.s   .bh_fl_plain
        lea     s_pad(pc),a0
        bsr     copy_str
        bra.w   .bh_pin
.bh_fl_plain:
        lea     s_floor(pc),a0
        bsr     copy_str
        bra.w   .bh_pin

.bh_pit:
        btst    #0,d3
        beq.s   .bh_pit_v
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_DISCOVERED,a0
        bsr     test_tile_bit
        beq.s   .bh_fl_plain
.bh_pit_v:
        btst    #3,d3
        beq.s   .bh_pit_c
        lea     s_pit_open(pc),a0
        bsr     copy_str
        bra.w   .bh_pin
.bh_pit_c:
        lea     s_pit_closed(pc),a0
        bsr     copy_str
        bra.s   .bh_pin

.bh_stairs:
        btst    #2,d3
        beq.s   .bh_st_d
        lea     s_stairs_up(pc),a0
        bsr     copy_str
        bra.s   .bh_pin
.bh_st_d:
        lea     s_stairs_dn(pc),a0
        bsr     copy_str
        bra.s   .bh_pin

.bh_door:
        move.b  d3,d0
        andi.b  #7,d0
        beq.s   .bh_dr_o
        lea     s_door_c(pc),a0
        bsr     copy_str
        bra.s   .bh_pin
.bh_dr_o:
        lea     s_door_o(pc),a0
        bsr     copy_str
        bra.s   .bh_pin

.bh_tele:
        btst    #2,d3
        bne.s   .bh_tl_v
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_DISCOVERED,a0
        bsr     test_tile_bit
        beq.w   .bh_fl_plain
.bh_tl_v:
        lea     s_tele(pc),a0
        bsr     copy_str
        bra.s   .bh_pin

.bh_false:
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_DISCOVERED,a0
        bsr     test_tile_bit
        beq.w   .bh_wall
        lea     s_false_wall(pc),a0
        bsr     copy_str

.bh_pin:
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        bsr     get_tile_pin
        lsl.w   #2,d0
        lea     pin_lbl_ptrs(pc),a2
        adda.w  d0,a2
        movea.l (a2)+,a0
        bsr     copy_str
        ; Long mirror names take priority over the right-click hint.
        lea     ftr_buf+32,a0
        cmpa.l  a0,a1
        bhi.s   .bh_done
        lea     pin_hint(pc),a0
        bsr     copy_str
        movea.l (a2),a0
        bsr     copy_str
.bh_done:
        clr.b   (a1)
        movem.l (sp)+,d0-d7/a0-a3
        rts

.bh_header:
        move.w  OFF_MOUSE_X(a4),d4
        lea     ftr_buf,a1
        lea     ov_hint(pc),a0
        cmpi.w  #64,d4
        blo.w   .hint
        bsr     map_header_tab
        tst.w   d0
        beq.s   .bh_default
        lea     ftr_buf,a1
        lea     ftr_pin(pc),a0
        cmpi.w  #1,d0
        beq.s   .hint
        lea     ftr_center(pc),a0
        cmpi.w  #2,d0
        beq.s   .hint
        lea     ftr_exit(pc),a0
        cmpi.w  #3,d0
        beq.s   .hint
        lea     ftr_prev(pc),a0
        cmpi.w  #4,d0
        beq.s   .hint
        lea     ftr_next(pc),a0
        bra.s   .hint
.bh_default:
        lea     ftr_buf,a1
        lea     ftr_default(pc),a0
        cmpi.w  #5,OFF_DARKNESS(a4)
        blo.s   .hint
        move.w  view_level,d0
        cmp.w   OFF_PARTY_LVL(a4),d0
        bne.s   .hint
        lea     ftr_dark(pc),a0
.hint:
        bsr     copy_str
        clr.b   (a1)
        movem.l (sp)+,d0-d7/a0-a3
        rts

; describe_wall_tile: d4=tx, d5=ty, a1=dst ptr -> appends mirror/inscription/switch/stone wall
describe_wall_tile:
        movem.l d0-d3/d6-d7/a0/a2,-(sp)
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_DISCOVERED,a0
        bsr     test_tile_bit
        sne     d7                      ; d7.b = $FF if wall discovered
        clr.b   d6                      ; bit0 = saw switch

        move.w  d4,d0
        move.w  d5,d1
        bsr     get_tile_first_obj
        move.w  #31,-(sp)
.dw_lp:
        cmpi.w  #$FFFE,d0
        beq.w   .dw_end
        move.w  d0,d3                   ; save oid
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #2,d1
        andi.w  #$0F,d1
        bsr     get_db_record
        move.l  a0,d2
        beq.w   .dw_end
        move.w  (a0),-(sp)              ; save next oid

        move.w  d3,d2
        rol.w   #2,d2
        andi.w  #3,d2                   ; side
        move.w  d4,d0
        move.w  d5,d1
        bsr     is_face_visited
        beq.w   .dw_nxt

        move.w  d3,d1
        lsr.w   #8,d1
        lsr.w   #2,d1
        andi.w  #$0F,d1
        cmpi.w  #3,d1
        beq.s   .dw_db3
        cmpi.w  #2,d1
        bne.s   .dw_nxt
        ; Visible wall inscription (DB2 w2&1==1)
        move.w  2(a0),d0
        btst    #0,d0
        beq.s   .dw_nxt
        lsr.w   #3,d0
        andi.w  #$1FFF,d0
        move.w  d0,-(sp)
        lea     s_wall_txt(pc),a0
        bsr     copy_str
        move.w  (sp)+,d0
        moveq   #0,d1                   ; is_mirror=0
        moveq   #36,d7
        bsr     decode_dm_text
        addq.l  #4,sp                   ; pop next oid + loop counter
        bra.s   .dw_out

.dw_db3:
        move.w  2(a0),d0
        andi.w  #$7F,d0
        beq.s   .dw_nxt
        cmpi.w  #127,d0
        beq.s   .dw_mirror
        tst.b   d7
        beq.s   .dw_nxt
        moveq   #1,d6
        bra.s   .dw_nxt

.dw_mirror:
        ; Look at facing visited floor tile (d4+dx[side], d5+dy[side]) for DB2 champion text
        move.w  d4,d0
        move.w  d5,d1
        lea     dir_dx(pc),a2
        move.b  (a2,d2.w),d3
        ext.w   d3
        add.w   d3,d0
        lea     dir_dy(pc),a2
        move.b  (a2,d2.w),d3
        ext.w   d3
        add.w   d3,d1
        bsr     find_tile_db2_text
        beq.s   .dw_nxt
        move.w  d0,-(sp)
        lea     s_mirror(pc),a0
        bsr     copy_str
        move.w  (sp)+,d0
        moveq   #1,d1                   ; is_mirror=1
        moveq   #34,d7
        bsr     decode_dm_text
        addq.l  #4,sp
        bra.s   .dw_out

.dw_nxt:
        move.w  (sp)+,d0
        subq.w  #1,(sp)
        bpl.w   .dw_lp
.dw_end:
        addq.l  #2,sp                   ; pop loop counter
        tst.b   d6
        beq.s   .dw_stone
        lea     s_wall_sw(pc),a0
        bsr     copy_str
        bra.s   .dw_out
.dw_stone:
        lea     s_stone_wall(pc),a0
        bsr     copy_str
.dw_out:
        movem.l (sp)+,d0-d3/d6-d7/a0/a2
        rts

; find_tile_db2_text: d0=x, d1=y -> Z=0 & d0.w = word_off if DB2 found
find_tile_db2_text:
        movem.l d1-d3/a0,-(sp)
        bsr     get_tile_first_obj
        moveq   #31,d3
.ftd_lp:
        cmpi.w  #$FFFE,d0
        beq.s   .ftd_no
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #2,d1
        andi.w  #$0F,d1
        bsr     get_db_record
        move.l  a0,d2
        beq.s   .ftd_no
        cmpi.w  #2,d1
        bne.s   .ftd_nxt
        move.w  2(a0),d0
        lsr.w   #3,d0
        andi.w  #$1FFF,d0
        moveq   #1,d1                   ; Z=0
        bra.s   .ftd_out
.ftd_nxt:
        move.w  (a0),d0
        dbf     d3,.ftd_lp
.ftd_no:
        moveq   #0,d1                   ; Z=1
.ftd_out:
        movem.l (sp)+,d1-d3/a0
        rts

; find_floor_mirror_text: d4=tx, d5=ty -> Z=0 & d0.w = word_off if floor has hidden DB2 (w2&1==0)
find_floor_mirror_text:
        movem.l d1-d3/a0,-(sp)
        move.w  d4,d0
        move.w  d5,d1
        bsr     get_tile_first_obj
        moveq   #31,d3
.ffm_lp:
        cmpi.w  #$FFFE,d0
        beq.s   .ffm_no
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #2,d1
        andi.w  #$0F,d1
        bsr     get_db_record
        move.l  a0,d2
        beq.s   .ffm_no
        cmpi.w  #2,d1
        bne.s   .ffm_nxt
        move.w  2(a0),d0
        btst    #0,d0
        bne.s   .ffm_nxt
        lsr.w   #3,d0
        andi.w  #$1FFF,d0
        moveq   #1,d1                   ; Z=0
        bra.s   .ffm_out
.ffm_nxt:
        move.w  (a0),d0
        dbf     d3,.ffm_lp
.ffm_no:
        moveq   #0,d1                   ; Z=1
.ffm_out:
        movem.l (sp)+,d1-d3/a0
        rts

; decode_dm_text: d0.w = word_off, d1.w = is_mirror (0/1), a1 = dst_buf, d7.w = max_chars
; Stops after line 2 when is_mirror==1 (never exposes encoded gender/stat lines!)
decode_dm_text:
        movem.l d0-d7/a0/a2-a3,-(sp)
        move.l  a1,dt_start_pos
        movea.l OFF_TEXT_DATA(a4),a0
        andi.l  #$1FFF,d0
        add.l   d0,d0
        adda.l  d0,a0                   ; ptr to first packed u16 word

        move.w  d1,d6                   ; d6.w = is_mirror
        moveq   #0,d5                   ; d5.w = escape state (0, 29, 30)
        clr.w   dt_nl_count
        clr.l   dt_sep_pos

.word_lp:
        move.w  (a0)+,d4
        ; Emit 3 x 5-bit codes from d4
        moveq   #2,d3
.code_lp:
        move.w  d4,d2
        tst.w   d3
        beq.s   .c_lo
        cmpi.w  #1,d3
        beq.s   .c_mid
        lsr.w   #8,d2
        lsr.w   #2,d2
        bra.s   .c_mask
.c_mid:
        lsr.w   #5,d2
.c_lo:
.c_mask:
        andi.w  #$1F,d2

        ; Handle pending escape?
        tst.w   d5
        beq.s   .no_esc
        cmpi.w  #30,d5
        bne.s   .esc_29
        ; Escape 30: -$271c(a4) + code*8
        lea     OFF_ESC30_PLAIN(a4),a2
        lsl.w   #3,d2
        adda.w  d2,a2
        bra.s   .esc_copy
.esc_29:
        ; Escape 29: -$275c(a4) + code*2
        lea     OFF_ESC29(a4),a2
        add.w   d2,d2
        adda.w  d2,a2
.esc_copy:
        clr.w   d5
.ec_lp:
        tst.w   d7
        ble.w   .dt_done
        move.b  (a2)+,d0
        beq.w   .next_code
        cmpi.b  #'a',d0
        blo.s   .ec_up
        cmpi.b  #'z',d0
        bhi.s   .ec_up
        subi.b  #$20,d0
.ec_up:
        move.b  d0,(a1)+
        subq.w  #1,d7
        bra.s   .ec_lp

.no_esc:
        cmpi.w  #31,d2
        beq.w   .dt_done
        cmpi.w  #29,d2
        beq.s   .set_esc
        cmpi.w  #30,d2
        beq.s   .set_esc
        cmpi.w  #28,d2
        beq.s   .do_nl
        tst.w   d7
        ble.s   .dt_done
        cmpi.w  #26,d2
        blo.s   .emit_az
        beq.s   .emit_sp
        move.b  #'.',(a1)+
        subq.w  #1,d7
        bra.s   .next_code
.emit_az:
        addi.b  #'A',d2
        move.b  d2,(a1)+
        subq.w  #1,d7
        bra.s   .next_code
.emit_sp:
        move.b  #' ',(a1)+
        subq.w  #1,d7
        bra.s   .next_code
.set_esc:
        move.w  d2,d5
        bra.s   .next_code

.do_nl:
        tst.w   d6                      ; is_mirror?
        beq.s   .nl_plain
        addq.w  #1,dt_nl_count
        cmpi.w  #1,dt_nl_count
        bgt.s   .dt_done                ; 2nd newline -> STOP before gender/stats!
        cmpi.w  #3,d7
        blt.s   .dt_done
        move.l  a1,dt_sep_pos           ; remember separator start in case line 2 is blank
        move.b  #' ',(a1)+
        move.b  #'-',(a1)+
        move.b  #' ',(a1)+
        subq.w  #3,d7
        bra.s   .next_code
.nl_plain:
        tst.w   d7
        ble.s   .dt_done
        move.b  #' ',(a1)+
        subq.w  #1,d7

.next_code:
        dbf     d3,.code_lp
        bra.w   .word_lp

.dt_done:
        ; If mirror line 2 was empty/spaces, trim back to dt_sep_pos
        tst.w   d6
        beq.s   .dt_trim
        move.l  dt_sep_pos,d0
        beq.s   .dt_trim
        movea.l d0,a2
        lea     3(a2),a3                ; after " - "
.chk_blank:
        cmpa.l  a1,a3
        bhs.s   .trim_sep
        cmpi.b  #' ',(a3)+
        beq.s   .chk_blank
        bra.s   .dt_trim
.trim_sep:
        movea.l a2,a1
.dt_trim:
.tr_lp:
        cmpa.l  dt_start_pos(pc),a1
        bls.s   .tr_end
        cmpi.b  #' ',-1(a1)
        bne.s   .tr_end
        subq.l  #1,a1
        bra.s   .tr_lp
.tr_end:
        move.l  a1,dt_out_ptr
        movem.l (sp)+,d0-d7/a0/a2-a3
        movea.l dt_out_ptr(pc),a1
        rts

; Helper copies NUL-term string at a0 to a1 (without NUL)
copy_str:
.cs_lp:
        move.b  (a0)+,d0
        beq.s   .cs_out
        move.b  d0,(a1)+
        bra.s   .cs_lp
.cs_out:
        rts

fmt_2dec:
        andi.l  #$FFFF,d0
        divu.w  #10,d0
        addi.b  #'0',d0
        move.b  d0,(a0)+
        swap    d0
        addi.b  #'0',d0
        move.b  d0,(a0)+
        rts

; draw_string_c15: a0=NUL-term ASCII, d0.w=x, d1.w=y
draw_string_c15:
        movem.l d0-d6/a0-a3,-(sp)
        move.w  d0,d4
        mulu.w  #160,d1
        lea     MAP_FB,a3
        adda.l  d1,a3
.ch_lp:
        moveq   #0,d0
        move.b  (a0)+,d0
        beq.s   .ds_done
        cmpi.b  #$20,d0
        blo.s   .skip_ch
        cmpi.b  #$5F,d0
        bhi.s   .skip_ch
        subi.b  #$20,d0
        lsl.w   #3,d0
        lea     font_6x8,a2
        adda.w  d0,a2
        move.w  d4,d1
        lsr.w   #4,d1
        lsl.w   #3,d1
        lea     (a3,d1.w),a1
        move.w  d4,d2
        andi.w  #15,d2
        moveq   #7,d3
.gl_lp:
        moveq   #0,d5
        move.b  (a2)+,d5
        lsl.l   #8,d5
        swap    d5
        lsr.l   d2,d5
        move.w  d5,d6
        swap    d5
        or.w    d5,(a1)
        or.w    d5,2(a1)
        or.w    d5,4(a1)
        or.w    d5,6(a1)
        tst.w   d6
        beq.s   .no_spill
        or.w    d6,8(a1)
        or.w    d6,10(a1)
        or.w    d6,12(a1)
        or.w    d6,14(a1)
.no_spill:
        lea     160(a1),a1
        dbf     d3,.gl_lp
.skip_ch:
        addq.w  #6,d4
        cmpi.w  #314,d4
        ble.s   .ch_lp
.ds_done:
        movem.l (sp)+,d0-d6/a0-a3
        rts

; ============================================================================
; Phase 5: DMMAP.DAT Sidecar Persistence, Dfree() FAT Flush & Title Credit
; ============================================================================

; Position-independent stub copied to HAGA+$3900
;   +$3900: haga_dfree_stub (called from HAGA+$1122) — Dfree() on target drive after writes
;   +off  : haga_path_stub  (called from HAGA+$1006) — optional full path override for A:\ & CUSTOM\
        even
haga_dfree_stub:
        tst.w   d7                      ; skip if Fopen/Fcreate failed
        bmi.s   .df_out
        cmpi.w  #$5772,$0C(a6)          ; write mode ('Wr')?
        bne.s   .df_out
        movem.l d0-d2/a0-a2,-(sp)
        move.w  hs_last_drv(pc),-(sp)   ; 0=default(\FILES), 1=A:, 2=B:, ...
        pea     hs_df_buf(pc)           ; Dfree(buf, drv) evicts dirty FAT/dir buffers
        move.w  #$36,-(sp)
        trap    #1
        addq.l  #8,sp
        movem.l (sp)+,d0-d2/a0-a2
.df_out:
        move.w  #$2700,sr               ; displaced HAGA+$1122 instruction
        rts

haga_path_stub:
        movea.l (sp)+,a1                ; return address -> HAGA+$100C
        movem.l d0/a2,-(sp)
        lea     $0E(a6),a0              ; displaced lea $0E(a6),a0
        lea     hs_ovr_flag(pc),a2
        tst.b   (a2)
        beq.s   .hp_drv
        clr.b   (a2)
        lea     hs_ovr_path(pc),a0
.hp_drv:
        clr.w   d0                      ; default drive = 0
        cmpi.b  #':',1(a0)
        bne.s   .hp_st
        move.b  (a0),d0
        andi.b  #$DF,d0
        subi.b  #'A'-1,d0
.hp_st:
        lea     hs_last_drv(pc),a2
        move.w  d0,(a2)
        movem.l (sp)+,d0/a2
        pea     (a0)                    ; displaced pea (a0)
        jmp     (a1)
        even
hs_df_buf:
        ds.l    4
hs_last_drv:
        dc.w    0
hs_ovr_flag:
        dc.b    0
hs_ovr_pad:
        dc.b    0
hs_ovr_path:
        ds.b    64
        even
haga_exit_tramp:
        move.w  d7,-(sp)
        pea     (a6)
        pea     (a6)
        move.w  #5,-(sp)                ; Setscreen(a6, a6, d7)
        trap    #14
        lea     12(sp),sp
        cmpi.l  #'DMLO',LOOP_MAGIC.l
        bne.s   .het_plain
        jmp     LOOP_PTERM_ENTRY.l
.het_plain:
        clr.w   -(sp)
        trap    #1
haga_exit_tramp_end:
        ifgt    (haga_exit_tramp_end-haga_exit_tramp)-64
        fail    "haga_exit_tramp exceeded 64-byte HAGA+$1934 copy limit!"
        endc
        even
haga_dfree_stub_end:

HAGA_OVR_FLAG_OFF   equ (HAGA_STUB_OFF+(hs_ovr_flag-haga_dfree_stub))
HAGA_OVR_PATH_OFF   equ (HAGA_STUB_OFF+(hs_ovr_path-haga_dfree_stub))
HAGA_EXIT_TRAMP_OFF equ (HAGA_STUB_OFF+(haga_exit_tramp-haga_dfree_stub))

; Supervisor helper: set HAGA full-path override from NUL-term string at a0
set_haga_ovr_path:
        movem.l d0/a0-a2,-(sp)
        movea.l haga_base(pc),a1
        lea     HAGA_OVR_PATH_OFF(a1),a2
        moveq   #62,d0
.sh_cp:
        move.b  (a0)+,(a2)+
        beq.s   .sh_ok
        dbf     d0,.sh_cp
        clr.b   (a2)
.sh_ok:
        move.b  #1,HAGA_OVR_FLAG_OFF(a1)
        movem.l (sp)+,d0/a0-a2
        rts

set_map_ovr_sup:
        lea     slot_map_path,a0
        bsr.s   set_haga_ovr_path
        rts

; Strip optional "X:\" or "\" prefix from path in a0 -> returns filename ptr in a0
strip_dm_prefix:
        cmpi.b  #'\',2(a0)
        bne.s   .sp_bs
        addq.l  #3,a0
        rts
.sp_bs:
        cmpi.b  #'\',(a0)
        bne.s   .sp_r
        addq.l  #1,a0
.sp_r:  rts

; Classify DM filename at a0 (after strip_dm_prefix):
;   d0 = 0 (other), 1 (DUNGEON.DAT), 2 (DMGAME.DAT), 3 (DMGAME.BAK)
classify_dm_fname:
        move.b  (a0),d0
        andi.b  #$DF,d0
        cmpi.b  #'D',d0
        bne.s   .cf_no
        move.b  1(a0),d0
        andi.b  #$DF,d0
        cmpi.b  #'U',d0
        beq.s   .cf_dun
        cmpi.b  #'M',d0
        bne.s   .cf_no
        move.b  7(a0),d0
        andi.b  #$DF,d0
        cmpi.b  #'B',d0
        beq.s   .cf_bak
        cmpi.b  #'D',d0
        beq.s   .cf_sav
.cf_no: moveq   #0,d0
        rts
.cf_dun:
        moveq   #1,d0
        rts
.cf_sav:
        moveq   #2,d0
        rts
.cf_bak:
        moveq   #3,d0
        rts

; Supervisor Trap #1 pre-filter hooked at DMLA $2C08 (a0 = caller arg frame)
; When CUST_CFG_ADDR == 'DMCC', redirects DUNGEON.DAT (handle 6), DMGAME.DAT read (handle 7),
; and DMGAME.DAT write (handle 8) to CUST_CFG_DUN / CUST_CFG_SAV (HD or A:\ floppy).
dmmap_trap1_pre:
        tst.b   cust_in_haga
        bne.s   .pre_pass
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        beq.s   .pre_chk
        tst.w   active_save_slot
        beq.s   .pre_pass
.pre_chk:
        cmpi.w  #$3D,(a0)               ; Fopen
        beq.w   .pre_fopen
        cmpi.w  #$3C,(a0)               ; Fcreate
        beq.w   .pre_fcreate
        cmpi.w  #$3F,(a0)               ; Fread
        beq.w   .pre_fread
        cmpi.w  #$40,(a0)               ; Fwrite
        beq.w   .pre_fwrite
        cmpi.w  #$42,(a0)               ; Fseek
        beq.w   .pre_fseek
        cmpi.w  #$3E,(a0)               ; Fclose
        beq.w   .pre_fclose
        cmpi.w  #$41,(a0)               ; Fdelete
        beq.s   .pre_delren
        cmpi.w  #$56,(a0)               ; Frename
        beq.s   .pre_delren

.pre_pass:
        cmpi.w  #$3D,(a0)
        bne.s   .pre_nxt
        jmp     $00002C44.l
.pre_nxt:
        jmp     $00002C16.l

.pre_delren:
        movem.l d1/a0-a1,-(sp)
        cmpi.w  #$41,(a0)
        beq.s   .pdr_del
        movea.l 4(a0),a0                ; Frename old path
        bra.s   .pdr_chk
.pdr_del:
        movea.l 2(a0),a0                ; Fdelete path
.pdr_chk:
        bsr     strip_dm_prefix
        bsr     classify_dm_fname
        cmpi.w  #2,d0
        bge.s   .pdr_eat
        movem.l (sp)+,d1/a0-a1
        bra.w   .pre_pass
.pdr_eat:
        movem.l (sp)+,d1/a0-a1
        moveq   #0,d0
        rte

.pre_fopen:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l 2(a0),a0
        bsr     strip_dm_prefix
        bsr     classify_dm_fname
        cmpi.w  #1,d0
        beq.s   .pf_dun
        cmpi.w  #2,d0
        beq.s   .pf_sav
        cmpi.w  #3,d0
        beq.s   .pf_enoent
        movem.l (sp)+,d1-d7/a0-a6
        bra.w   .pre_pass
.pf_enoent:
        moveq   #-33,d0
        movem.l (sp)+,d1-d7/a0-a6
        rte
.pf_dun:
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        beq.s   .pf_dun_go
        movem.l (sp)+,d1-d7/a0-a6
        bra.w   .pre_pass
.pf_dun_go:
        lea     CUST_CFG_DUN,a0
        bsr     set_haga_ovr_path
        lea     cust_pblk,a0
        move.l  #CUST_IO_BUF,(a0)
        clr.l   4(a0)
        move.l  #CUST_IO_MAX,8(a0)
        clr.w   $0C(a0)                 ; read
        move.b  #1,cust_in_haga
        movea.l haga_base(pc),a1
        move.w  8(a1),d1
        jsr     (a1,d1.w)
        clr.b   cust_in_haga
        tst.l   d0
        ble.s   .pf_enoent
        move.l  d0,cust_dun_len
        clr.l   cust_dun_pos
        moveq   #6,d0                   ; custom DUNGEON.DAT handle
        movem.l (sp)+,d1-d7/a0-a6
        rte
.pf_sav:
        lea     slot_sav_path,a0
        bsr     set_haga_ovr_path
        lea     cust_pblk,a0
        move.l  #CUST_IO_BUF,(a0)
        clr.l   4(a0)
        move.l  #CUST_IO_MAX,8(a0)
        clr.w   $0C(a0)                 ; read
        move.b  #1,cust_in_haga
        movea.l haga_base(pc),a1
        move.w  8(a1),d1
        jsr     (a1,d1.w)
        clr.b   cust_in_haga
        tst.l   d0
        ble.w   .pf_enoent
        move.l  d0,cust_sav_len
        clr.l   cust_sav_pos
        moveq   #7,d0                   ; custom DMGAME.DAT read handle
        movem.l (sp)+,d1-d7/a0-a6
        rte

.pre_fcreate:
        movem.l d1/a0-a1,-(sp)
        movea.l 2(a0),a0
        bsr     strip_dm_prefix
        bsr     classify_dm_fname
        cmpi.w  #2,d0
        beq.s   .pfc_ok
        movem.l (sp)+,d1/a0-a1
        bra.w   .pre_pass
.pfc_ok:
        clr.l   cust_sav_pos
        clr.l   cust_sav_len
        movem.l (sp)+,d1/a0-a1
        moveq   #8,d0                   ; custom DMGAME.DAT write handle
        rte

.pre_fread:
        move.w  2(a0),d0
        cmpi.w  #6,d0
        beq.s   .pfr_6
        cmpi.w  #7,d0
        beq.s   .pfr_7
        bra.w   .pre_pass
.pfr_6:
        movem.l d1-d3/a1-a2,-(sp)
        lea     cust_dun_pos,a2
        move.l  cust_dun_len,d2
        bra.s   .pfr_do
.pfr_7:
        movem.l d1-d3/a1-a2,-(sp)
        lea     cust_sav_pos,a2
        move.l  cust_sav_len,d2
.pfr_do:
        move.l  4(a0),d1                ; requested count
        movea.l 8(a0),a1                ; dst buf
        move.l  (a2),d3                 ; cur pos
        sub.l   d3,d2                   ; avail = len - pos
        ble.s   .pfr_eof
        cmp.l   d2,d1
        bls.s   .pfr_len
        move.l  d2,d1
.pfr_len:
        move.l  d1,d0                   ; return byte count
        lea     CUST_IO_BUF,a0
        adda.l  d3,a0
        add.l   d1,(a2)
        bra.s   .pfr_nxt
.pfr_lp:
        move.b  (a0)+,(a1)+
.pfr_nxt:
        subq.l  #1,d1
        bpl.s   .pfr_lp
        movem.l (sp)+,d1-d3/a1-a2
        rte
.pfr_eof:
        moveq   #0,d0
        movem.l (sp)+,d1-d3/a1-a2
        rte

.pre_fwrite:
        cmpi.w  #8,2(a0)
        bne.w   .pre_pass
        movem.l d1-d3/a1-a2,-(sp)
        move.l  4(a0),d1                ; count
        movea.l 8(a0),a1                ; src buf
        move.l  cust_sav_pos,d2
        move.l  #CUST_IO_MAX,d3
        sub.l   d2,d3
        ble.s   .pfw_zero
        cmp.l   d3,d1
        bls.s   .pfw_ok
        move.l  d3,d1
.pfw_ok:
        move.l  d1,d0
        lea     CUST_IO_BUF,a2
        adda.l  d2,a2
        add.l   d1,d2
        move.l  d2,cust_sav_pos
        cmp.l   cust_sav_len,d2
        bls.s   .pfw_nxt
        move.l  d2,cust_sav_len
        bra.s   .pfw_nxt
.pfw_lp:
        move.b  (a1)+,(a2)+
.pfw_nxt:
        subq.l  #1,d1
        bpl.s   .pfw_lp
        movem.l (sp)+,d1-d3/a1-a2
        rte
.pfw_zero:
        moveq   #0,d0
        movem.l (sp)+,d1-d3/a1-a2
        rte

.pre_fseek:
        move.w  6(a0),d0
        cmpi.w  #6,d0
        beq.s   .pfs_6
        cmpi.w  #7,d0
        beq.s   .pfs_7
        bra.w   .pre_pass
.pfs_6:
        movem.l d1-d2/a1,-(sp)
        lea     cust_dun_pos,a1
        move.l  cust_dun_len,d2
        bra.s   .pfs_do
.pfs_7:
        movem.l d1-d2/a1,-(sp)
        lea     cust_sav_pos,a1
        move.l  cust_sav_len,d2
.pfs_do:
        move.l  2(a0),d0                ; offset
        move.w  8(a0),d1                ; mode
        beq.s   .pfs_cl
        cmpi.w  #1,d1
        bne.s   .pfs_end
        add.l   (a1),d0
        bra.s   .pfs_cl
.pfs_end:
        add.l   d2,d0
.pfs_cl:
        bpl.s   .pfs_lo
        moveq   #0,d0
.pfs_lo:
        cmp.l   d2,d0
        ble.s   .pfs_hi
        move.l  d2,d0
.pfs_hi:
        move.l  d0,(a1)
        movem.l (sp)+,d1-d2/a1
        rte

.pre_fclose:
        move.w  2(a0),d0
        cmpi.w  #6,d0
        beq.s   .pcl_ok
        cmpi.w  #7,d0
        beq.s   .pcl_ok
        cmpi.w  #8,d0
        bne.w   .pre_pass
        movem.l d1-d7/a0-a6,-(sp)
        lea     slot_sav_path,a0
        bsr     set_haga_ovr_path
        lea     cust_pblk,a0
        move.l  #CUST_IO_BUF,(a0)
        clr.l   4(a0)
        move.l  cust_sav_len,8(a0)
        move.w  #$6352,$0C(a0)          ; Fcreate + Fwrite + Dfree on target drive
        move.b  #1,cust_in_haga
        movea.l haga_base(pc),a1
        move.w  8(a1),d1
        jsr     (a1,d1.w)
        clr.b   cust_in_haga
        tst.l   d0
        bpl.s   .pcl_w_ok
        movem.l (sp)+,d1-d7/a0-a6
        rte
.pcl_w_ok:
        movem.l (sp)+,d1-d7/a0-a6
.pcl_ok:
        moveq   #0,d0
        rte

; Supervisor Trap #1 fallback hook (called from DMLA+$0258 -> $2c3e with a0=arg frame)
;   #$4D4D ('MM'): forwards 28-byte param block to HAGA resident disk service +$08
;   #$4D4E ('MN'): runs Blitter worker at 2(a0) in Supervisor mode (SR=$2300) + 030 cache flush
dmmap_trap1_hook:
        cmpi.w  #$4D4D,(a0)
        beq.s   .t1_haga
        cmpi.w  #$4D4E,(a0)
        beq.s   .t1_sup
        move.l  orig_trap1(pc),-(sp)
        rts
.t1_haga:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l 2(a0),a0                ; 28-byte HAGA parameter block
        movea.l haga_base(pc),a1
        move.w  8(a1),d1
        jsr     (a1,d1.w)               ; returns byte count or negative GEMDOS error in d0.l
        movem.l (sp)+,d1-d7/a0-a6
        rte
.t1_sup:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l 2(a0),a1
        move.b  #1,blt_busy
        move.w  #$2300,sr               ; keep Timer A sound & IKBD live during Blitter work
        jsr     (a1)
        clr.b   blt_busy
        tst.b   cpu_is_020
        beq.s   .t1_no_fl
        move.l  d0,-(sp)
        dc.w    $4E7A,$0002             ; movec cacr,d0
        ori.w   #$0808,d0               ; flush 68030 I+D caches after Blitter writes
        dc.w    $4E7B,$0002             ; movec d0,cacr
        move.l  (sp)+,d0
.t1_no_fl:
        movem.l (sp)+,d1-d7/a0-a6
        rte

; Slot key is 1 + floor*1024 + row*32 + column. Z indicates match.
; On a miss a2 points to a free slot or is zero.
NT_BASE equ $c8b40
NT_COUNT equ 19
NT_BYTES equ NT_COUNT*64
nt_find:
        lea     NT_BASE,a0
        suba.l  a2,a2
        moveq   #NT_COUNT-1,d1
.scan:  cmp.w   (a0),d0
        beq.s   .done
        tst.w   (a0)
        bne.s   .next
        movea.l a0,a2
.next:  lea     64(a0),a0
        dbf     d1,.scan
        tst.w   d0
.done:  rts
nt_clear:
        lea     NT_BASE,a0
        move.w  #NT_BYTES/4-1,d0
.loop:  clr.l   (a0)+
        dbf     d0,.loop
        rts
clear_map_arrays:
        movem.l d0/a0,-(sp)
        lea     MAP_VISITED,a0
        move.w  #(DMMAP_DATA_LEN/4)-1,d0
.cma_lp:
        clr.l   (a0)+
        dbf     d0,.cma_lp
        bsr     nt_clear
        clr.l   lvl_visited_mask
        move.l  #$FFFFFFFF,prev_state_id
        movem.l (sp)+,d0/a0
        rts

; Helper fills haga_pblk for FILES\DMMAP.DAT; d0.w = cmd ($6352=write, 0=read)
fill_dmmap_pblk:
        lea     haga_pblk,a0
        move.l  #MAP_FB,(a0)
        clr.l   4(a0)
        move.l  #DMMAP_FILE_LEN,8(a0)
        tst.w   d0
        beq.s   .extended
        tst.w   MAP_FB+6
        beq.s   .base
.extended:
        addi.l  #NT_BYTES,8(a0)
.base:
        move.w  d0,$0C(a0)
        lea     $0E(a0),a1
        lea     dmmap_fname(pc),a2
        moveq   #13,d1
.fdp_cp:
        move.b  (a2)+,(a1)+
        dbf     d1,.fdp_cp
        rts

; Hook 7: map_savegame_hook (A5+$1DF20) — write FILES\DMMAP.DAT after DMGAME.DAT save
map_savegame_hook:
        move.w  #1,-$5608(a4)           ; displaced instruction
        movem.l d0-d7/a0-a6,-(sp)
        lea     MAP_FB,a1
        move.l  #'DMM1',(a1)+
        move.w  #1,(a1)+                ; version = 1
        clr.w   (a1)+                   ; reserved = 0
        move.l  OFF_GAME_TICK(a4),(a1)+
        move.l  lvl_visited_mask,(a1)+
        lea     MAP_VISITED,a0
        move.w  #(DMMAP_DATA_LEN/4)-1,d0
.ms_cp:
        move.l  (a0)+,(a1)+
        dbf     d0,.ms_cp
        ; Keep the exact legacy sidecar if no pins have text.
        lea     NT_BASE,a0
        moveq   #NT_COUNT-1,d0
.test:  tst.w   (a0)
        bne.s   .notes
        lea     64(a0),a0
        dbf     d0,.test
        bra.s   .ready
.notes: move.w  #'NT',MAP_FB+6
        lea     NT_BASE,a0
        move.w  #NT_BYTES/4-1,d0
.copy:  move.l  (a0)+,(a1)+
        dbf     d0,.copy
.ready:
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        beq.s   .ms_ovr
        tst.w   active_save_slot
        beq.s   .ms_std
.ms_ovr:
        pea     set_map_ovr_sup(pc)
        move.w  #$4D4E,-(sp)
        trap    #1
        addq.l  #6,sp
.ms_std:
        move.w  #$6352,d0               ; 'cR' = Fcreate + Fwrite
        bsr     fill_dmmap_pblk
        pea     haga_pblk(pc)
        move.w  #$4D4D,-(sp)
        trap    #1
        addq.l  #6,sp
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ST CSB $1B7F4..$1B80E dispatches wall actuator 18. DM ends
; the list at 15. Leave the original BNE at $1B6E8 and its flags intact
; for every ordinary sensor. The equivalent DM end routine is $29C42.
csb_win_hook:
        cmpi.w  #18,-6(a6)
        bne.s   .compare
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        bne.s   .compare
        movem.l d0-d1,-(sp)
        bsr     is_csb_main_active
        movem.l (sp)+,d0-d1
        beq.s   .compare
        clr.w   -$5608(a4)              ; no restart prompt ($29FCC)
        move.w  #1,-$2BAA(a4)           ; victory, display champions
        move.w  #1,-(sp)
        jsr     $057C(a5)
        addq.l  #2,sp
.compare:
        cmpi.w  #15,-6(a6)
        rts

; CSB ST v2.0, Utility Disk Make New Adventure -> Game Disk Resume.
; At GAME LOADED, $3085E..$30867 = level 4, south, y18, x22, one HALK.
; MINI.DAT's dungeon header instead describes the development entrance.
; Override before DM loads map graphics. Leave resume and other maps alone.
map_start_hook:
        clr.b   csb_pending
        move.w  d0,OFF_PARTY_DIR(a4)
        clr.w   OFF_PARTY_LVL(a4)
        movem.l d0-d1/a0,-(sp)
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        bne.s   .done
        bsr     is_csb_main_active
        beq.s   .done
        movea.l OFF_DUN_HDR(a4),a0
        cmpi.l  #$000D223B,(a0)
        bne.s   .done
        cmpi.w  #$0B00,4(a0)           ; text length at +6 grows with edits
        bne.s   .done
        cmpi.l  #$0AC007A9,8(a0)       ; fixed MINI entrance and head capacity
        bne.s   .done
        st      csb_pending
        move.w  #4,OFF_PARTY_LVL(a4)
        move.w  #2,OFF_PARTY_DIR(a4)
        move.w  #18,OFF_PARTY_Y(a4)
        move.w  #22,OFF_PARTY_X(a4)
.done:  movem.l (sp)+,d0-d1/a0
        rts

; A same-square teleporter rotates a missile by removing and appending
; it. With two missiles the original $1B78A loop then revisits each
; forever (CSB L04 3,10). Snapshot the last reference before moving
; anything. Keep it in this invocation's frame, alongside next at -2.
square_first:
        move.w  d6,-(sp)
        move.w  d7,-(sp)
        jsr     $240(a5)
        addq.l  #4,sp
        move.w  d0,d4
.scan:  cmpi.w  #$fffe,d0
        beq.s   .done
        move.w  d0,-4(a6)
        move.w  d0,-(sp)
        jsr     $21c(a5)
        addq.l  #2,sp
        bra.s   .scan
.done:  move.w  d4,d0
        rts
square_next:
        cmp.w   -4(a6),d4
        beq.s   .last
        move.w  d4,-(sp)
        jsr     $21c(a5)
        addq.l  #2,sp
        rts
.last:  moveq   #-2,d0
        rts

; The converted .DUN has no save timeline. Wait until DM has activated
; its eight L04 groups. This is before the first time increment, after
; the new-game pad events were enqueued. Resume never arms this path.
install_csb_events:
        clr.b   csb_pending
        movem.l d0-d1/a0-a1,-(sp)
        tst.l   OFF_GAME_TICK(a4)
        bne.w   .done
        cmpi.w  #8,-$30D0(a4)
        bne.w   .done
        cmpi.l  #$000B000B,-$30C4(a4)
        bne.w   .done
        cmpi.w  #26,-$30B8(a4)
        blo.w   .done
        lea     csb_groups(pc),a0
        movea.l -$30CC(a4),a1
        moveq   #7,d0
.check: move.w  (a0),d1
        cmp.w   (a1),d1
        bne.s   .done
        move.w  8(a0),d1
        cmp.w   8(a1),d1
        bne.s   .done
        lea     16(a0),a0
        lea     16(a1),a1
        dbf     d0,.check
        lea     csb_groups(pc),a0
        movea.l -$30CC(a4),a1
        moveq   #31,d0
.groups: move.l (a0)+,(a1)+
        dbf     d0,.groups
        lea     csb_order(pc),a0
        movea.l -$30C0(a4),a1
        moveq   #12,d0
.order: move.l  (a0)+,(a1)+
        dbf     d0,.order
        lea     csb_events(pc),a0
        movea.l -$30BC(a4),a1
        moveq   #64,d0
.events: move.l (a0)+,(a1)+
        dbf     d0,.events
        move.l  #$001A001A,-$30C4(a4)    ; first unused slot and count
        move.l  #19,OFF_GAME_TICK(a4)   ; reference $30854
        move.b  #25,-$31D1(a4)          ; CSB $30243, decremented at DM $B1A4
.done:  movem.l (sp)+,d0-d1/a0-a1
        rts
        include "csb_events.inc"

; Hook 8: map_newgame_hook (A5+$1E752) — clear map state & optional DMIMPORT.TMP party carry-over
map_newgame_hook:
        jsr     $0354(a5)               ; displaced instructions FIRST
        jsr     $02BE(a5)
        movem.l d0-d7/a0-a6,-(sp)
        clr.l   last_spell_len
        bsr     preload_ste_bank
        bsr     clear_map_arrays
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        bne.w   .ng_done
        tst.w   CUST_CFG_IMP
        bne.s   .ng_imp_go
        ; Auto-provision CSB starter party when launching CSB.DUN without custom import
        bsr     is_csb_main_active
        beq.w   .ng_done
        lea     csbparty_fname(pc),a2
        bra.s   .ng_imp_read
.ng_imp_go:
        clr.w   CUST_CFG_IMP            ; one-shot on NewGame
        lea     dmimport_fname(pc),a2
.ng_imp_read:
        ; Read FILES\DMIMPORT.TMP (or CSBPARTY.IMP) into MAP_FB ($0B2000, idle during NewGame)
        lea     haga_pblk,a0
        move.l  #MAP_FB,(a0)
        clr.l   4(a0)
        move.l  #8192,8(a0)
        clr.w   $0C(a0)                 ; read
        lea     $0E(a0),a1
        moveq   #13,d1
.ng_fn:
        move.b  (a2)+,(a1)+
        dbf     d1,.ng_fn
        pea     haga_pblk(pc)
        move.w  #$4D4D,-(sp)
        trap    #1
        addq.l  #6,sp
        cmpi.l  #12,d0
        blt.w   .ng_done
        lea     MAP_FB,a0
        cmpi.l  #'DMIP',(a0)
        bne.w   .ng_done
        move.w  4(a0),d7                ; n_champions
        beq.w   .ng_done
        cmpi.w  #4,d7
        bhi.w   .ng_done
        move.w  6(a0),d6                ; keep_gear
        move.w  8(a0),d5                ; n_items

        ; Copy n_champions * 800 B into -$3E5C(a4)
        lea     12(a0),a1
        lea     -$3E5C(a4),a2
        move.w  d7,d0
        mulu.w  #200,d0                 ; 800 / 4 = 200 longs per champ
        subq.w  #1,d0
.ng_cp:
        move.l  (a1)+,(a2)+
        dbf     d0,.ng_cp

        move.w  d7,-$2BB0(a4)           ; n_champions
        move.w  #$FFFF,-$3EB2(a4)       ; force SetLeader(0) to draw header+hands
        move.w  #1,-$4CE0(a4)
        clr.w   -$2BA4(a4)

        ; Reset facing/position/flags & clear 30 inventory slots to $FFFF
        lea     -$3E5C(a4),a3
        moveq   #0,d4
.ng_ci:
        move.b  OFF_PARTY_DIR+1(a4),$1C(a3)
        move.b  d4,$1D(a3)
        tst.b   csb_pending
        beq.s   .positioned
        addq.b  #2,$1D(a3)             ; south-facing front row ($2F5D5)
        andi.b  #3,$1D(a3)
.positioned:
        andi.w  #$0010,$30(a3)          ; preserve sex, clear transient flags incl. action lock ($08)
        ori.w   #$FF80,$30(a3)          ; redraw both hands and all champion panels
        lea     $D4(a3),a2
        moveq   #29,d0
.ng_inv:
        move.w  #$FFFF,(a2)+
        dbf     d0,.ng_inv
        lea     $320(a3),a3
        addq.w  #1,d4
        cmp.w   d7,d4
        blt.s   .ng_ci

        ; Optional carried-gear injection (DB5/DB6/DB8/DB10)
        tst.w   d6
        beq.w   .ng_ui
        tst.w   d5
        beq.w   .ng_ui
        lea     MAP_FB+12,a2
        move.w  d7,d0
        mulu.w  #800,d0
        adda.w  d0,a2                   ; item table ptr (12 B/entry)
        subq.w  #1,d5
.ng_it:
        moveq   #0,d0
        move.b  (a2),d0                 ; champ_idx
        cmp.w   d7,d0
        bhs.s   .ng_nxt_it
        moveq   #0,d1
        move.b  1(a2),d1                ; slot_idx
        cmpi.w  #30,d1
        bhs.s   .ng_nxt_it
        moveq   #0,d2
        move.b  2(a2),d2                ; db_idx
        cmpi.w  #15,d2
        bhi.s   .ng_nxt_it
        lea     db_rec_sizes(pc),a0
        moveq   #0,d3
        move.b  (a0,d2.w),d3            ; rec_size (4 or 8)
        beq.s   .ng_nxt_it
        ; Find first free record (word[0] == $FFFF) inside live DB
        movea.l OFF_DUN_HDR(a4),a0
        move.w  d2,d4
        add.w   d4,d4
        move.w  12(a0,d4.w),d4          ; db max count
        beq.s   .ng_nxt_it
        move.w  d2,d6
        lsl.w   #2,d6
        lea     OFF_DB_BASE(a4),a0
        movea.l (a0,d6.w),a0
        moveq   #0,d6                   ; rec_idx
        subq.w  #1,d4
.ng_find:
        cmpi.w  #$FFFF,(a0)
        beq.s   .ng_slot
        adda.w  d3,a0
        addq.w  #1,d6
        dbf     d4,.ng_find
        bra.s   .ng_nxt_it
.ng_slot:
        move.w  #$FFFE,(a0)+            ; allocated, end-of-chain
        lea     4(a2),a1                ; rec payload bytes
        move.w  d3,d4
        subq.w  #3,d4                   ; rec_size - 2 - 1
.ng_rcp:
        move.b  (a1)+,(a0)+
        dbf     d4,.ng_rcp
        ; Compute oid = (db_idx << 10) | rec_idx and store into champ[ci]+$D4+si*2
        lsl.w   #8,d2
        lsl.w   #2,d2
        or.w    d6,d2
        mulu.w  #$320,d0
        lea     -$3E5C(a4),a0
        adda.w  d0,a0
        lea     $D4(a0),a0
        add.w   d1,d1
        move.w  d2,(a0,d1.w)
.ng_nxt_it:
        lea     12(a2),a2
        dbf     d5,.ng_it

.ng_ui:
        ; Defer portrait/hand/attack HUD draw until first live tick (after memset screen=0)
        move.b  #1,imp_ui_pending
.ng_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; Hook 9: map_loadgame_hook (A5+$1E7A6) — load/validate FILES\DMMAP.DAT on Resume
map_loadgame_hook:
        move.w  #1,-$5608(a4)           ; displaced instruction
        movem.l d0-d7/a0-a6,-(sp)
        clr.l   last_spell_len
        bsr     preload_ste_bank
        lea     MAP_FB,a1
        clr.l   (a1)
        clr.l   4(a1)
        clr.l   8(a1)
        clr.l   12(a1)
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        beq.s   .lg_ovr
        tst.w   active_save_slot
        beq.s   .lg_std
.lg_ovr:
        pea     set_map_ovr_sup(pc)
        move.w  #$4D4E,-(sp)
        trap    #1
        addq.l  #6,sp
.lg_std:
        moveq   #0,d0                   ; 0 = Fopen + Fread
        bsr     fill_dmmap_pblk
        pea     haga_pblk(pc)
        move.w  #$4D4D,-(sp)
        trap    #1
        addq.l  #6,sp
        lea     MAP_FB,a1
        move.l  d0,d3
        bsr     nt_clear
        cmpi.l  #DMMAP_FILE_LEN,d3
        beq.s   .header
        cmpi.l  #DMMAP_FILE_LEN+NT_BYTES,d3
        bne.w   .lg_clear
.header:
        cmpi.l  #'DMM1',(a1)
        bne.w   .lg_clear
        cmpi.w  #1,4(a1)
        bne.w   .lg_clear
        move.l  OFF_GAME_TICK(a4),d1
        cmp.l   8(a1),d1
        bne.w   .lg_clear
        move.l  12(a1),lvl_visited_mask
        lea     16(a1),a0
        lea     MAP_VISITED,a2
        move.w  #(DMMAP_DATA_LEN/4)-1,d0
.lg_cp:
        move.l  (a0)+,(a2)+
        dbf     d0,.lg_cp
        cmpi.l  #DMMAP_FILE_LEN+NT_BYTES,d3
        bne.s   .loaded
        cmpi.w  #'NT',MAP_FB+6
        bne.s   .loaded
        lea     NT_BASE,a2
        moveq   #NT_COUNT-1,d1
.record:
        moveq   #15,d0
.nt:    move.l  (a0)+,(a2)+
        dbf     d0,.nt
        clr.b   -47(a2)             ; terminate even malformed records
        clr.b   -1(a2)
        dbf     d1,.record
.loaded:
        move.l  #$FFFFFFFF,prev_state_id
        bra.s   .lg_done
.lg_clear:
        bsr     clear_map_arrays
.lg_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; Hook 10: map_title_credit_hook (A5+$1EEF8) — CSB Door art / clean DM Door + MENU + SLOT pill
map_title_credit_hook:
        movem.l d0-d7/a0-a3,-(sp)
        movea.l OFF_SCREEN_PTR(a4),a3

        ; Authentic Chaos Strikes Back Entrance Door?
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        bne.s   .mt_dm_door
        tst.w   CUST_CFG_CSB
        beq.s   .mt_dm_door
        bsr     load_csb_door_pi1
        tst.l   d0
        bne.s   .mt_dm_door
        move.l  #csb_door_hitbox_tbl,OFF_HITBOX_PTR(a4)
        bra.s   .mt_overlay

.mt_dm_door:
        ; Leave FTL's original DM Entrance Door & emerald ivy 100% untouched!
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        bne.s   .mt_dm_hb
        tst.b   CUST_CFG_DUN
        beq.s   .mt_dm_hb
        bsr     door_draw_badge
.mt_dm_hb:
        move.l  #door_hitbox_tbl,OFF_HITBOX_PTR(a4)

.mt_overlay:
        ; Clear discreet black recessed credit plaque x=42..169, y=191..198 on lower stone threshold
        movea.l OFF_SCREEN_PTR(a4),a3
        lea     191*160(a3),a2
        moveq   #7,d0
.cr_bg:
        move.w  #$FFC0,d1               ; keep x=32..41, clear x=42..47
        and.w   d1,16(a2)
        and.w   d1,18(a2)
        and.w   d1,20(a2)
        and.w   d1,22(a2)
        lea     24(a2),a1
        moveq   #13,d1                  ; 7 full 16-px words (14 longs) = x=48..159
.cr_bgl:
        clr.l   (a1)+
        dbf     d1,.cr_bgl
        move.w  #$003F,d1               ; clear x=160..169, keep x=170..175
        and.w   d1,80(a2)
        and.w   d1,82(a2)
        and.w   d1,84(a2)
        and.w   d1,86(a2)
        lea     160(a2),a2
        dbf     d0,.cr_bg
        lea     192*160(a3),a3
        moveq   #46,d4                  ; x=46..165, centered inside recessed plaque
        lea     credit_text(pc),a0
.cr_ch:
        moveq   #0,d0
        move.b  (a0)+,d0
        beq.s   .cr_done
        lea     credit_chars(pc),a1
        moveq   #0,d1
.cr_find:
        move.b  (a1)+,d2
        beq.s   .cr_nxt
        cmp.b   d2,d0
        beq.s   .cr_got
        addq.w  #1,d1
        bra.s   .cr_find
.cr_got:
        mulu.w  #6,d1
        lea     credit_font(pc),a1
        adda.w  d1,a1
        movea.l a3,a2
        moveq   #5,d3
.cr_row:
        move.b  (a1)+,d0
        move.w  d4,d5
        moveq   #3,d6
.cr_col:
        btst    d6,d0
        beq.s   .cr_np
        move.w  d5,d7
        lsr.w   #4,d7
        lsl.w   #3,d7
        move.w  d5,d1
        andi.w  #15,d1
        move.w  #$8000,d2
        lsr.w   d1,d2
        or.w    d2,2(a2,d7.w)           ; color 2 = %0010 ($444 soft grey on $000 plaque)
.cr_np:
        addq.w  #1,d5
        dbf     d6,.cr_col
        lea     160(a2),a2
        dbf     d3,.cr_row
.cr_nxt:
        addq.w  #5,d4
        bra.s   .cr_ch
.cr_done:
        ; Discreet recessed "MENU" link x=176..211, y=191..198 (returns to Title Selector)
        movea.l OFF_SCREEN_PTR(a4),a3
        move.w  #191,d1
.mn_y:  move.w  #176,d0
.mn_x:  moveq   #0,d4
        bsr     door_put_px
        addq.w  #1,d0
        cmpi.w  #211,d0
        ble.s   .mn_x
        addq.w  #1,d1
        cmpi.w  #198,d1
        ble.s   .mn_y
        lea     s_door_menu(pc),a0
        move.w  #182,d0
        move.w  #192,d1
        moveq   #2,d4                   ; soft grey ($444) matching credit plaque
        bsr     door_draw_str

        ; Draw SLOT 1..4 pill on right pillar
        bsr     door_draw_slot_pill

        movem.l (sp)+,d0-d7/a0-a3
        pea     -$168(a4)               ; displaced Entrance palette fade
        movea.l dm_set_palette(pc),a0
        jsr     (a0)
        addq.l  #4,sp
        rts

; load_csb_door_pi1: loads FILES\CSBDOOR.PI1 (32,034 B) -> MAP_FB, copies palette & bitmap
; Returns d0.l = 0 on success, -1 on failure
load_csb_door_pi1:
        movem.l d1-d7/a0-a3,-(sp)
        lea     haga_pblk,a0
        move.l  #MAP_FB,(a0)
        clr.l   4(a0)
        move.l  #32034,8(a0)
        clr.w   $0C(a0)                 ; read
        lea     s_csbdoor_fn(pc),a1
        lea     $0E(a0),a2
.lcp_fn:
        move.b  (a1)+,(a2)+
        bne.s   .lcp_fn
        pea     haga_pblk(pc)
        move.w  #$4D4D,-(sp)
        trap    #1
        addq.l  #6,sp
        cmpi.l  #32034,d0
        bne.s   .lcp_err
        ; Copy 16-word ST palette from MAP_FB+2 -> -$168(a4)
        lea     MAP_FB+2,a0
        lea     -$168(a4),a1
        moveq   #7,d1
.lcp_p: move.l  (a0)+,(a1)+
        dbf     d1,.lcp_p
        ; Copy 32,000 B bitmap from MAP_FB+34 -> OFF_SCREEN_PTR(a4)
        lea     MAP_FB+34,a0
        movea.l OFF_SCREEN_PTR(a4),a1
        move.w  #7999,d1
.lcp_b: move.l  (a0)+,(a1)+
        dbf     d1,.lcp_b
        moveq   #0,d0
        movem.l (sp)+,d1-d7/a0-a3
        rts
.lcp_err:
        moveq   #-1,d0
        movem.l (sp)+,d1-d7/a0-a3
        rts

; ============================================================================
; Hook 11: map_door_click_hook (A5+$1A8E4) — handle $CA/$CD/$CE/$CF on Door screens
; Returns d0.w = 1 if handled (jumps to click dispatcher exit), 0 otherwise
; ============================================================================
map_door_click_hook:
        cmpi.w  #$00CA,d6               ; CREDITS (original)
        bne.s   .mdc_cd
        jsr     $059A(a5)
        moveq   #1,d0
        rts
.mdc_cd:
        cmpi.w  #$00CD,d6               ; SLOT 1..4 cycle
        bne.s   .mdc_ce
        bsr     cycle_save_slot
        jsr     $0024(a5)               ; hide cursor
        movem.l d1-d7/a0-a3,-(sp)
        movea.l OFF_SCREEN_PTR(a4),a3
        bsr     door_draw_slot_pill
        movem.l (sp)+,d1-d7/a0-a3
        jsr     $00AE(a5)               ; show cursor
        moveq   #1,d0
        rts
.mdc_ce:
        cmpi.w  #$00CE,d6               ; MENU -> Pre-Door Title Selector (-M)
        bne.s   .mdc_cf
        move.w  #12,door_exit_rc
        pea     door_exit_sup(pc)
        move.w  #$4D4E,-(sp)
        trap    #1
        addq.l  #6,sp
        moveq   #1,d0
        rts
.mdc_cf:
        cmpi.w  #$00CF,d6               ; PRISON (CSB Door) -> CUSTOM\CSBPRIS.DUN + NewGame
        bne.s   .mdc_no
        lea     s_csbpris_dun(pc),a0
        lea     CUST_CFG_DUN,a1
.cp_d:  move.b  (a0)+,(a1)+
        bne.s   .cp_d
        lea     s_csbpris_sav(pc),a0
        lea     CUST_CFG_SAV,a1
.cp_s:  move.b  (a0)+,(a1)+
        bne.s   .cp_s
        lea     s_csbpris_map(pc),a0
        lea     CUST_CFG_MAP,a1
.cp_m:  move.b  (a0)+,(a1)+
        bne.s   .cp_m
        clr.w   CUST_CFG_IMP
        move.w  #1,-$2BA2(a4)           ; trigger DM native ENTER action (NewGame)
        moveq   #1,d0
        rts
.mdc_no:
        moveq   #0,d0
        rts

; Hook 12: map_door_esc_hook (A5+$1F0DC) — Esc on Door screen -> Title Selector (-M)
map_door_esc_hook:
        cmpi.w  #$0063,-$2BA2(a4)
        bne.s   .mde_ret
        movem.l d0-d2/a0-a2,-(sp)
        move.w  #$0B,-(sp)              ; Cconis
        trap    #1
        addq.l  #2,sp
        tst.w   d0
        beq.s   .mde_keep
        move.w  #$07,-(sp)              ; Crawcin
        trap    #1
        addq.l  #2,sp
        cmpi.b  #$1B,d0                 ; Esc (ASCII)
        beq.s   .mde_esc
        swap    d0
        cmpi.b  #$01,d0                 ; Esc (scancode)
        bne.s   .mde_keep
.mde_esc:
        move.w  #12,door_exit_rc
        pea     door_exit_sup(pc)
        move.w  #$4D4E,-(sp)
        trap    #1
        addq.l  #6,sp
.mde_keep:
        movem.l (sp)+,d0-d2/a0-a2
        cmpi.w  #$0063,-$2BA2(a4)       ; restore Z flag for beq.s A5+$1F0CE
.mde_ret:
        rts

; Supervisor clean exit via HAGA entry[5] (+$1806) -> haga_exit_tramp -> loop_ctrl_pterm
door_exit_sup:
        tst.w   AUDIO_MODE_SAVE
        beq.s   .des_nodma
        clr.b   $FFFF8901.w             ; stop STE DMA audio cleanly before exit
.des_nodma:
        cmpi.l  #'DMLO',LOOP_MAGIC.l
        bne.s   .des_go
        move.w  door_exit_rc(pc),LOOP_EXIT_RC.l
.des_go:
        movea.l haga_base(pc),a1
        move.w  10(a1),d1
        jmp     (a1,d1.w)

; ---- Entrance Door 4bpp UI Helpers (target a3 = OFF_SCREEN_PTR) ----

; door_put_px: a3=screen, d0.w=x, d1.w=y, d4.w=color (clobbers d2,d3,d6,d7,a2)
door_put_px:
        cmpi.w  #320,d0
        bhs.s   .dpp_r
        cmpi.w  #200,d1
        bhs.s   .dpp_r
        move.w  d1,d6
        mulu.w  #160,d6
        move.w  d0,d7
        lsr.w   #4,d7
        lsl.w   #3,d7
        add.w   d7,d6
        lea     (a3,d6.w),a2
        move.w  d0,d7
        andi.w  #15,d7
        move.w  #$8000,d2
        lsr.w   d7,d2
        move.w  d2,d3
        not.w   d3
        ; Plane 0
        and.w   d3,(a2)
        btst    #0,d4
        beq.s   .dp1
        or.w    d2,(a2)
.dp1:   and.w   d3,2(a2)
        btst    #1,d4
        beq.s   .dp2
        or.w    d2,2(a2)
.dp2:   and.w   d3,4(a2)
        btst    #2,d4
        beq.s   .dp3
        or.w    d2,4(a2)
.dp3:   and.w   d3,6(a2)
        btst    #3,d4
        beq.s   .dpp_r
        or.w    d2,6(a2)
.dpp_r: rts

; door_draw_str: a3=screen, a0=NUL-term ASCII, d0.w=x, d1.w=y, d4.w=color
door_draw_str:
        movem.l d0-d7/a0-a2,-(sp)
        move.w  d0,d5                   ; cur x
        move.w  d1,d6                   ; base y
.dds_ch:
        moveq   #0,d0
        move.b  (a0)+,d0
        beq.s   .dds_done
        cmpi.b  #$20,d0
        blo.s   .dds_adv
        cmpi.b  #$5F,d0
        bhi.s   .dds_adv
        subi.b  #$20,d0
        lsl.w   #3,d0
        lea     font_6x8,a1
        adda.w  d0,a1
        moveq   #0,d2                   ; row 0..7
.dds_row:
        move.b  (a1)+,d3                ; glyph row bits (MSB=left)
        moveq   #5,d7                   ; 6 px wide (bits 7..2)
        move.w  d5,d0
.dds_col:
        move.w  d7,d1
        addq.w  #2,d1
        btst    d1,d3
        beq.s   .dds_np
        move.w  d6,d1
        add.w   d2,d1
        movem.w d2-d3/d6-d7,-(sp)
        movem.l a0-a1,-(sp)
        bsr     door_put_px
        movem.l (sp)+,a0-a1
        movem.w (sp)+,d2-d3/d6-d7
.dds_np:
        addq.w  #1,d0
        dbf     d7,.dds_col
        addq.w  #1,d2
        cmpi.w  #8,d2
        blt.s   .dds_row
.dds_adv:
        addq.w  #6,d5
        bra.s   .dds_ch
.dds_done:
        movem.l (sp)+,d0-d7/a0-a2
        rts

; door_draw_badge: draws box-free chiselled active campaign filename on Brick 3 (y=126)
door_draw_badge:
        movem.l d0-d7/a0-a2,-(sp)
        ; Find basename after last '\' or ':' in CUST_CFG_DUN
        lea     CUST_CFG_DUN,a0
        movea.l a0,a1
.ddb_scan:
        move.b  (a0)+,d0
        beq.s   .ddb_cp_init
        cmpi.b  #'\',d0
        beq.s   .ddb_mark
        cmpi.b  #':',d0
        bne.s   .ddb_scan
.ddb_mark:
        movea.l a0,a1
        bra.s   .ddb_scan
.ddb_cp_init:
        lea     door_badge_buf,a2
        moveq   #0,d7                   ; char count (<= 12)
.ddb_cp:
        cmpi.w  #12,d7
        bge.s   .ddb_term
        move.b  (a1)+,d0
        beq.s   .ddb_term
        cmpi.b  #'a',d0
        blo.s   .ddb_st
        cmpi.b  #'z',d0
        bhi.s   .ddb_st
        subi.b  #$20,d0
.ddb_st:
        move.b  d0,(a2)+
        addq.w  #1,d7
        bra.s   .ddb_cp
.ddb_term:
        clr.b   (a2)
        tst.w   d7
        beq.s   .ddb_done

        ; Center basename cleanly above SLOT 1 (x = 242 + (69 - d7*6)/2, y = 156)
        move.w  d7,-(sp)                ; door_put_px clobbers d7!
        move.w  #242,d0
        move.w  #154,d1
.ddb_by:
        move.w  #242,d0
.ddb_bx:
        moveq   #0,d4
        bsr     door_put_px
        addq.w  #1,d0
        cmpi.w  #310,d0
        ble.s   .ddb_bx
        addq.w  #1,d1
        cmpi.w  #164,d1
        ble.s   .ddb_by
        move.w  (sp)+,d7
        mulu.w  #6,d7
        move.w  #69,d0
        sub.w   d7,d0
        asr.w   #1,d0
        addi.w  #242,d0
        move.w  #156,d1
        lea     door_badge_buf,a0
        moveq   #15,d4                  ; crisp white label inside recessed bar
        bsr     door_draw_str
.ddb_done:
        movem.l (sp)+,d0-d7/a0-a2
        rts

        include "slot_path.inc"

apply_save_slot_paths:
        movem.l d0/a0-a1,-(sp)
        move.w  active_save_slot,d0
        andi.w  #3,d0
        move.w  d0,active_save_slot
        move.w  d0,SAVE_SLOT_SAVE
        move.b  d0,d1
        addi.b  #'1',d1
        lea     s_slot_pill,a0
        move.b  d1,5(a0)                ; "SLOT N"
        lea     s_save_slot,a0
        move.b  d1,10(a0)               ; "SAVE SLOT N"
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        bne.s   .ass_van
        lea     CUST_CFG_SAV,a0
        lea     slot_sav_path,a1
        bsr     build_slot_path
        lea     CUST_CFG_MAP,a0
        lea     slot_map_path,a1
        bsr     build_slot_path
        bra.s   .ass_done
.ass_van:
        lea     dmgame_fname(pc),a0
        lea     slot_sav_path,a1
        bsr     build_slot_path
        lea     dmmap_fname(pc),a0
        lea     slot_map_path,a1
        bsr     build_slot_path
.ass_done:
        movem.l (sp)+,d0/a0-a1
        rts

cycle_save_slot:
        move.w  active_save_slot,d0
        addq.w  #1,d0
        andi.w  #3,d0
        move.w  d0,active_save_slot
        bsr     apply_save_slot_paths
        rts

; Hook at $02853e (A5+$1DAEC, 6 B: clr.w -(sp); clr.w -(sp); clr.w -(sp))
map_savedlg_pre_hook:
        bsr     apply_save_slot_paths
        move.l  #s_save_slot,-$5694(a4) ; replace "FORMAT FLOPPY" with "SAVE SLOT N"
        movea.l (sp)+,a0                ; preserve return address
        clr.w   -(sp)
        clr.w   -(sp)
        clr.w   -(sp)
        jmp     (a0)

; Hook at $02857e (A5+$1DB2C, 12 B) — button 3 cycles save slot & redraws dialog
map_savedlg_slot_cycle:
        movem.l d0-d1/a0-a1,-(sp)
        bsr.s   cycle_save_slot
        movem.l (sp)+,d0-d1/a0-a1
        rts

; Draw carved-stone SLOT N pill at x=242..310, y=168..183 (a3 = OFF_SCREEN_PTR)
door_draw_slot_pill:
        movem.l d0-d7/a0-a2,-(sp)
        move.w  #168,d1
.dsp_y:
        move.w  #242,d0
.dsp_x:
        moveq   #0,d4                   ; dark recessed interior
        cmpi.w  #168,d1
        beq.s   .dsp_tl
        cmpi.w  #242,d0
        beq.s   .dsp_tl
        cmpi.w  #183,d1
        beq.s   .dsp_br
        cmpi.w  #310,d0
        beq.s   .dsp_br
        bra.s   .dsp_px
.dsp_tl:
        moveq   #11,d4                  ; dark top/left recess edge
        bra.s   .dsp_px
.dsp_br:
        moveq   #4,d4                   ; light bottom/right lip
.dsp_px:
        bsr     door_put_px
        addq.w  #1,d0
        cmpi.w  #310,d0
        ble.s   .dsp_x
        addq.w  #1,d1
        cmpi.w  #183,d1
        ble.s   .dsp_y
        ; Centered "SLOT N" (6 chars * 6 px = 36 px -> x = 258, y = 172)
        lea     s_slot_pill,a0
        move.w  #258,d0
        cmpi.l  #'DMN1',SLOT_LABELS
        bne.s   .caption
        move.w  active_save_slot,d2
        mulu.w  #21,d2
        lea     SLOT_LABELS+4,a1
        adda.w  d2,a1
        tst.b   (a1)
        beq.s   .caption
        lea     .name(pc),a2
        move.b  5(a0),(a2)+
        move.b  #' ',(a2)+
        moveq   #7,d2
.char:  move.b  (a1)+,(a2)+
        beq.s   .named
        dbf     d2,.char
        clr.b   (a2)
.named: lea     .name(pc),a0
        move.w  #247,d0
.caption:
        move.w  #172,d1
        moveq   #15,d4                  ; match the high-contrast dungeon label
        bsr     door_draw_str
        movem.l (sp)+,d0-d7/a0-a2
        rts

.name:  ds.b 12
; Check if CUST_CFG_DUN basename is "CSB.DUN" (case-insensitive); returns d0.w=1 if match
is_csb_main_active:
        cmpi.w  #$4353,CUST_CFG_ADDR+154 ; renamed CSB copy
        bne.s   .by_name
        moveq   #1,d0
        rts
.by_name:
        movem.l a0-a1,-(sp)
        lea     CUST_CFG_DUN,a0
        movea.l a0,a1
.ic_sc:
        move.b  (a0)+,d0
        beq.s   .ic_cmp
        cmpi.b  #'\',d0
        beq.s   .ic_mk
        cmpi.b  #':',d0
        bne.s   .ic_sc
.ic_mk:
        movea.l a0,a1
        bra.s   .ic_sc
.ic_cmp:
        lea     .s_csb_dun(pc),a0
.ic_lp:
        move.b  (a0)+,d0
        move.b  (a1)+,d1
        cmpi.b  #'a',d1
        blo.s   .ic_c
        cmpi.b  #'z',d1
        bhi.s   .ic_c
        subi.b  #$20,d1
.ic_c:
        cmp.b   d0,d1
        bne.s   .ic_no
        tst.b   d0
        bne.s   .ic_lp
        movem.l (sp)+,a0-a1
        moveq   #1,d0
        rts
.ic_no:
        movem.l (sp)+,a0-a1
        moveq   #0,d0
        rts
.s_csb_dun: dc.b "CSB.DUN",0
        even

; ============================================================================
; Phase 3: Directional Stereo DMA Audio (Amiga DM v3.6 PCM, 6,258 Hz Stereo)
; ============================================================================

; Bus-error-guarded audio init (Supervisor SR=$2700 at boot)
init_stereo_audio_hw:
        tst.w   AUDIO_MODE_SAVE
        beq.s   .iah_done
        movem.l d0-d1/a0-a3,-(sp)
        move.l  $0008.w,a1
        movea.l sp,a3
        move.l  #.iah_berr,$0008.w
        nop
        clr.b   $FFFF8901.w             ; ensure DMA stopped
        tst.w   IS_FALCON_SAVE
        beq.s   .iah_ste
        ; Falcon 030 crossbar: DMA Play -> Matrix -> DAC, internal 25 MHz, STE compat rate
        tst.w   $FFFF8930.w
        move.w  #$0001,$FFFF8930.w
        clr.w   $FFFF8932.w
        clr.w   $FFFF8934.w
        clr.b   $FFFF8936.w
        move.b  #$03,$FFFF8937.w
        clr.w   $FFFF893A.w
        clr.b   $FFFF8920.w
        bra.s   .iah_ok
.iah_ste:
        ; STE / Mega STE LMC1992 Microwire unmute + mix DMA with YM2149
        move.w  #$07FF,$FFFF8924.w      ; mask
        move.w  #$04C0+40,d0            ; master volume 0 dB
        bsr.s   .mw_send
        move.w  #$0540+20,d0            ; left volume 0 dB
        bsr.s   .mw_send
        move.w  #$0500+20,d0            ; right volume 0 dB
        bsr.s   .mw_send
        move.w  #$0401,d0               ; mix GI/YM2149 + STE DMA
        bsr.s   .mw_send
.iah_ok:
.iah_berr:
        movea.l a3,sp
        move.l  a1,$0008.w
        movem.l (sp)+,d0-d1/a0-a3
.iah_done:
        rts
.mw_send:
        move.w  d0,$FFFF8922.w
.mw_wt:
        cmpi.w  #$07FF,$FFFF8924.w
        bne.s   .mw_wt
        rts

; Hook at $00cd28 (A5+$022D6, 10 B): record queued sound coords when priority wins
map_qsnd_store_hook:
        move.w  8(a6),-$56E2(a4)        ; displaced
        move.w  d7,-$56E4(a4)           ; displaced
        move.w  $0A(a6),queued_snd_x
        move.w  $0C(a6),queued_snd_y
        rts

; Hook at $00cce4 (A5+$02292, 14 B): immediate sound play (args on stack at 4(sp): gfx,period,loud)
map_qsnd_imm_hook:
        movem.l d0-d7/a0-a3,-(sp)
        tst.w   AUDIO_MODE_SAVE
        beq.s   qsi_ym_fallback
        move.w  8(a6),d3                ; snd_id
        move.w  $0A(a6),d0              ; mapX
        move.w  $0C(a6),d1              ; mapY
        bsr.s   try_play_pos_dma
        movem.l (sp)+,d0-d7/a0-a3
        rts
qsi_ym_fallback:
        ; Stack frame: 12 regs = 48 B, ret = 4 B -> gfx|8000 at 52(sp), period at 54(sp), loud at 56(sp)
        move.w  56(sp),-(sp)
        move.w  56(sp),-(sp)
        move.w  56(sp),-(sp)
        jsr     $0612(a5)
        addq.l  #2,sp
        move.l  d0,-(sp)
        movea.l dm_play_sample(pc),a0
        jsr     (a0)
        addq.l  #8,sp
        movem.l (sp)+,d0-d7/a0-a3
        rts

; Hook at $00cd6c (A5+$0231A, 14 B): queued sound flush
map_qsnd_flush_hook:
        movem.l d0-d7/a0-a3,-(sp)
        tst.w   AUDIO_MODE_SAVE
        beq.s   qsi_ym_fallback
        move.w  -$56E2(a4),d3           ; queued snd_id
        move.w  queued_snd_x,d0
        move.w  queued_snd_y,d1
        bsr.s   try_play_pos_dma
        movem.l (sp)+,d0-d7/a0-a3
        rts

; try_play_pos_dma: d3.w=snd_id (0..21), d0.w=mapX, d1.w=mapY
try_play_pos_dma:
        cmpi.w  #22,d3
        bhs.w   .tpp_out
        move.w  d3,dma_snd_id
        ; Compute dx, dy relative to party position
        sub.w   OFF_PARTY_X(a4),d0      ; dx
        sub.w   OFF_PARTY_Y(a4),d1      ; dy
        ; Rotate into (right=d4, fwd=d5) using party_facing (0=N,1=E,2=S,3=W)
        move.w  OFF_PARTY_DIR(a4),d2
        andi.w  #3,d2
        beq.s   .rot_n
        subq.w  #1,d2
        beq.s   .rot_e
        subq.w  #1,d2
        beq.s   .rot_s
.rot_w: move.w  d1,d4
        neg.w   d4                      ; right = -dy
        move.w  d0,d5
        neg.w   d5                      ; fwd = -dx
        bra.s   .rot_ok
.rot_n: move.w  d0,d4                   ; right = dx
        move.w  d1,d5
        neg.w   d5                      ; fwd = -dy
        bra.s   .rot_ok
.rot_e: move.w  d1,d4                   ; right = dy
        move.w  d0,d5                   ; fwd = dx
        bra.s   .rot_ok
.rot_s: move.w  d0,d4
        neg.w   d4                      ; right = -dx
        move.w  d1,d5                   ; fwd = dy
.rot_ok:
        ; dist = |right| + |fwd| (clamped 0..7)
        move.w  d4,d6
        bpl.s   .ar_ok
        neg.w   d6
.ar_ok:
        move.w  d5,d7
        bpl.s   .af_ok
        neg.w   d7
.af_ok:
        move.w  d6,d2
        add.w   d7,d2                   ; dist
        cmpi.w  #7,d2
        bls.s   .d_cl
        moveq   #7,d2
.d_cl:
        ; Base pan (pan_L=d0, pan_R=d1)
        tst.w   d4
        beq.s   .pan_c
        bgt.s   .pan_r
        ; Left
        cmp.w   d7,d6
        bgt.s   .pan_hl
        moveq   #15,d0
        moveq   #7,d1
        bra.s   .pan_sc
.pan_hl:
        moveq   #16,d0
        moveq   #3,d1
        bra.s   .pan_sc
.pan_r:
        cmp.w   d7,d6
        bgt.s   .pan_hr
        moveq   #7,d0
        moveq   #15,d1
        bra.s   .pan_sc
.pan_hr:
        moveq   #3,d0
        moveq   #16,d1
        bra.s   .pan_sc
.pan_c:
        moveq   #12,d0
        moveq   #12,d1
.pan_sc:
        lea     sfx_dist_tbl(pc),a0
        moveq   #0,d6
        move.b  (a0,d2.w),d6            ; scale (3..16)
        tst.w   d5                      ; behind party?
        bge.s   .sc_ok
        mulu.w  #3,d6
        lsr.w   #2,d6
.sc_ok:
        mulu.w  d6,d0
        lsr.w   #4,d0
        bne.s   .gl_ok
        moveq   #1,d0
.gl_ok:
        mulu.w  d6,d1
        lsr.w   #4,d1
        bne.s   .gr_ok
        moveq   #1,d1
.gr_ok:
        move.w  d0,dma_gain_l
        move.w  d1,dma_gain_r
        bsr.w   play_stereo_dma
.tpp_out:
        rts

sfx_dist_tbl:   dc.b 16,15,13,11,9,7,5,3
        even

; On a 1 MB STE, HAGA borrows the interrupt vectors during each disk
; read. Losing Timer B for several frames exposes the UI palette in the
; dark viewport. Reserve the tail of the sliding graphics window once,
; while the entrance is still loading. DMLA $2E8E/$2EA6 use $2F50 as
; the read length, $2F54..$2F5B as bounds. Never move saves at $B1D44.
preload_ste_bank:
        cmpi.w  #1,AUDIO_MODE_SAVE
        bne.w   .done
        tst.b   bank_loaded
        bne.w   .done
        tst.b   $2F4A.w
        bne.w   .done
        cmpi.l  #$81000,$2F4C.w
        bne.w   .done
        cmpi.l  #JR_BASE-$81000,$2F50.w
        bne.w   .done
        move.l  #SFX_1M_BANK-$81000,$2F50.w
        move.l  #-1,$2F54.w             ; force next read to refill
        lea     haga_pblk,a0
        move.l  #SFX_1M_BANK,(a0)
        clr.l   4(a0)
        move.l  #JR_BASE-SFX_1M_BANK,8(a0)
        clr.w   12(a0)
        lea     14(a0),a1
        lea     dmsfx_fname(pc),a2
.copy:  move.b  (a2)+,(a1)+
        bne.s   .copy
        pea     haga_pblk(pc)
        move.w  #$4D4D,-(sp)
        trap    #1
        addq.l  #6,sp
        cmpi.l  #180,d0
        blt.s   .fallback
        lea     SFX_1M_BANK.l,a0
        cmpi.l  #'DMS1',(a0)+
        bne.s   .fallback
        moveq   #21,d1
.check: move.l  (a0)+,d2
        move.l  (a0)+,d3
        cmpi.l  #7744,d3                ; stereo output fits $C9800..$CD4FF
        bhi.s   .fallback
        add.l   d3,d2
        bcs.s   .fallback
        cmp.l   d0,d2
        bhi.s   .fallback
        dbf     d1,.check
        st      bank_loaded
        rts
.fallback:
        move.l  #JR_BASE-$81000,$2F50.w
.done:  rts

; play_stereo_dma: reads dma_snd_id, dma_gain_l, dma_gain_r -> renders & triggers STE DMA
play_stereo_dma:
        move.w  dma_snd_id,d3
        cmpi.w  #22,d3
        bhs.w   .psd_out
        cmpi.w  #2,AUDIO_MODE_SAVE
        beq.w   .psd_res
        tst.b   bank_loaded
        beq.s   .disk
        lea     SFX_1M_BANK.l,a0
        move.w  d3,d0
        lsl.w   #3,d0
        move.l  8(a0,d0.w),d2
        beq.w   .psd_out
        adda.l  4(a0,d0.w),a0
        bra.w   .dst_1m
.disk:  ; On-demand fallback for other DMLA configurations
        lea     SFX_1M_HDR.l,a0
        move.w  d3,d0
        lsl.w   #3,d0
        move.l  4(a0,d0.w),d1           ; offset
        move.l  8(a0,d0.w),d2           ; length
        beq.w   .psd_out
        cmpi.l  #7712,d2
        bls.s   .psd_1l
        move.l  #7712,d2
.psd_1l:
        cmp.w   cached_sfx_id,d3
        beq.s   .psd_1hit
        lea     haga_pblk,a0
        move.l  #SFX_1M_CACHE,(a0)
        move.l  d1,4(a0)
        move.l  d2,8(a0)
        clr.w   $0C(a0)                 ; read
        lea     $0E(a0),a1
        lea     dmsfx_fname(pc),a2
        moveq   #13,d0
.psd_fn:
        move.b  (a2)+,(a1)+
        dbf     d0,.psd_fn
        movem.l d2-d3,-(sp)
        pea     haga_pblk(pc)
        move.w  #$4D4D,-(sp)
        trap    #1
        addq.l  #6,sp
        movem.l (sp)+,d2-d3
        tst.l   d0
        ble.w   .psd_out
        move.w  d3,cached_sfx_id
.psd_1hit:
        lea     SFX_1M_CACHE.l,a0       ; mono src
.dst_1m:
        lea     SFX_1M_DMA_BUF.l,a1     ; stereo dst
        bra.s   .psd_lut
.psd_res:
        lea     SFX_RES_BASE.l,a0
        move.w  d3,d0
        lsl.w   #3,d0
        move.l  4(a0,d0.w),d1           ; offset
        move.l  8(a0,d0.w),d2           ; length
        beq.w   .psd_out
        cmpi.l  #16384,d2
        bls.s   .psd_2l
        move.l  #16384,d2
.psd_2l:
        adda.l  d1,a0                   ; mono src
        lea     SFX_RES_DMA_BUF.l,a1    ; stereo dst
.psd_lut:
        move.l  a1,dma_play_src
        move.l  d2,d4
        add.l   d4,d4
        move.l  d4,dma_play_len
        ; Build 256-byte signed gain LUTs (index = unsigned byte 0..255 -> signed * gain / 16)
        lea     sfx_lut_l,a2
        lea     sfx_lut_r,a3
        move.w  dma_gain_l,d5
        move.w  dma_gain_r,d6
        moveq   #0,d0
.lut_lp:
        move.b  d0,d1
        ext.w   d1
        move.w  d1,d7
        muls.w  d5,d7
        asr.w   #4,d7
        move.b  d7,(a2,d0.w)
        muls.w  d6,d1
        asr.w   #4,d1
        move.b  d1,(a3,d0.w)
        addq.w  #1,d0
        cmpi.w  #256,d0
        blt.s   .lut_lp
        ; Render mono -> interleaved stereo (L, R)
        clr.w   d0
        subq.w  #1,d2
.ren_lp:
        move.b  (a0)+,d0
        move.b  (a2,d0.w),(a1)+
        move.b  (a3,d0.w),(a1)+
        dbf     d2,.ren_lp
        ; Trigger STE DMA in Supervisor mode (+ 68030 D-cache flush before DMA start)
        pea     dma_trigger_sup(pc)
        move.w  #$4D4E,-(sp)
        trap    #1
        addq.l  #6,sp
.psd_out:
        rts

dma_trigger_sup:
        tst.b   cpu_is_020
        beq.s   .dts_nc
        dc.w    $4E7A,$0002             ; movec cacr,d0
        ori.w   #$0800,d0               ; flush D-cache so DMA reads fresh PCM
        dc.w    $4E7B,$0002             ; movec d0,cacr
.dts_nc:
        clr.b   $FFFF8901.w             ; stop previous playback
        move.l  dma_play_src,d0
        move.l  d0,d1
        add.l   dma_play_len,d1
        move.b  d0,$FFFF8907.w
        lsr.l   #8,d0
        move.b  d0,$FFFF8905.w
        lsr.l   #8,d0
        move.b  d0,$FFFF8903.w
        move.b  d1,$FFFF8913.w
        lsr.l   #8,d1
        move.b  d1,$FFFF8911.w
        lsr.l   #8,d1
        move.b  d1,$FFFF890F.w
        move.b  #$00,$FFFF8921.w        ; 6,258 Hz STEREO 8-bit signed
        move.b  #$01,$FFFF8901.w        ; play once
        move.b  dma_snd_id+1,LAST_SND_ID
        move.b  dma_gain_l+1,LAST_GAIN_L
        move.b  dma_gain_r+1,LAST_GAIN_R
        addq.b  #1,DMA_PLAY_CNT
        rts

; ============================================================================
; Data & Assets
; ============================================================================
        even
map_palette:
        dc.w    $0653,$0542,$0210,$0321,$0432,$0764,$0742,$0520
        dc.w    $0111,$0737,$0667,$0047,$0067,$0710,$0760,$0776

db_rec_sizes:
        dc.b    4,6,4,8,16,4,4,4,4,8,4,0,0,0,8,4
dir_dx: dc.b    0,1,0,-1
dir_dy: dc.b    -1,0,1,0

hdr_tmpl:      dc.b "LIVE MAP O < L00 > X00 Y00         N:PIN HOME M:EXIT",0
hdr_away:      dc.b "LIVE MAP O < L00 > PARTY L00       N:PIN HOME M:EXIT",0
ftr_dark:      dc.b "TOO DARK TO MAP  LIGHT A TORCH OR CAST FUL",0
no_pins:       dc.b "NO PINS HERE  CLICK A MAPPED TILE TO MARK IT",0
ftr_pin:       dc.b "N  NEXT PIN ON FLOOR",0
ftr_center:    dc.b "C  RETURN TO THE PARTY",0
ftr_exit:      dc.b "M  CLOSE MAP",0
ftr_prev:      dc.b "[  PREVIOUS VISITED FLOOR",0
ftr_next:      dc.b "]  NEXT VISITED FLOOR",0
ftr_default:   dc.b "DRAG PAN  P MARK  J JOURNAL  [ ] FLOOR",0
dmmap_fname:   dc.b "DMMAP.DAT",0,0,0,0,0
dmgame_fname:  dc.b "DMGAME.DAT",0
dmsfx_fname:   dc.b "DMSFX.BIN",0,0,0,0,0
csbparty_fname: dc.b "CSBPARTY.IMP",0,0
dmimport_fname: dc.b "DMIMPORT.TMP",0,0
s_slot_pill:   dc.b "SLOT 1",0
s_save_slot:   dc.b "SAVE SLOT 1",0
        even
credit_text:   dc.b "v2.0 enhanced by dad_prg",0
credit_chars:  dc.b " .012_abcdeghnprvy",0
credit_font:
        dc.b    %0000,%0000,%0000,%0000,%0000,%0000    ; ' '
        dc.b    %0000,%0000,%0000,%0000,%1000,%0000    ; '.'
        dc.b    %0110,%1001,%1001,%1001,%0110,%0000    ; '0'
        dc.b    %0100,%1100,%0100,%0100,%1110,%0000    ; '1'
        dc.b    %0110,%1001,%0010,%0100,%1111,%0000    ; '2'
        dc.b    %0000,%0000,%0000,%0000,%0000,%1111    ; '_'
        dc.b    %0000,%0110,%0001,%0111,%1011,%0000    ; 'a'
        dc.b    %1000,%1110,%1001,%1001,%1110,%0000    ; 'b'
        dc.b    %0000,%0111,%1000,%1000,%0111,%0000    ; 'c'
        dc.b    %0001,%0111,%1001,%1001,%0111,%0000    ; 'd'
        dc.b    %0000,%0110,%1001,%1111,%0111,%0000    ; 'e'
        dc.b    %0000,%0111,%1001,%0111,%0001,%0110    ; 'g'
        dc.b    %1000,%1110,%1001,%1001,%1001,%0000    ; 'h'
        dc.b    %0000,%1110,%1001,%1001,%1001,%0000    ; 'n'
        dc.b    %0000,%1110,%1001,%1001,%1110,%1000    ; 'p'
        dc.b    %0000,%1011,%1100,%1000,%1000,%0000    ; 'r'
        dc.b    %0000,%1001,%1001,%1001,%0110,%0000    ; 'v'
        dc.b    %0000,%1001,%1001,%0111,%0001,%0110    ; 'y'
s_door_menu:    dc.b "MENU",0
s_csbdoor_fn:   dc.b "CSBDOOR.PI1",0
s_csbpris_dun:  dc.b "CUSTOM\CSBPRIS.DUN",0
s_csbpris_sav:  dc.b "CUSTOM\CSBPRIS.SAV",0
s_csbpris_map:  dc.b "CUSTOM\CSBPRIS.MAP",0
        even
door_hitbox_tbl:
        dc.w    $00C8,244,298, 45, 58,2 ; ENTER
        dc.w    $00C9,244,298, 76, 93,2 ; RESUME
        dc.w    $00CA,248,293,187,199,2 ; CREDITS
        dc.w    $00CD,242,310,168,183,2 ; SLOT 1..4
        dc.w    $00CE,176,211,190,199,2 ; MENU -> Title Selector
        dc.w    0,0,0,0,0,0
csb_door_hitbox_tbl:
        dc.w    $00CF,242,312, 44, 60,2 ; PRISON -> CSBPRIS.DUN
        dc.w    $00C9,242,312, 76, 93,2 ; RESUME -> CSB[2..4].SAV
        dc.w    $00C8,242,312,108,126,2 ; CHAOS  -> CSB.DUN (veteran party)
        dc.w    $00CA,226,280,187,199,2 ; CREDITS
        dc.w    $00CD,242,310,168,183,2 ; SLOT 1..4
        dc.w    $00CE,176,211,190,199,2 ; MENU -> Title Selector
        dc.w    0,0,0,0,0,0
door_exit_rc:     dc.w  0
s_floor:       dc.b "FLOOR",0
s_floor_sep:   dc.b "FLOOR - ",0
s_pad:         dc.b "PRESSURE PAD",0
s_pit_open:    dc.b "OPEN PIT",0
s_pit_closed:  dc.b "CLOSED PIT",0
s_stairs_up:   dc.b "STAIRS UP",0
s_stairs_dn:   dc.b "STAIRS DOWN",0
s_door_o:      dc.b "DOOR (OPEN)",0
s_door_c:      dc.b "DOOR (CLOSED)",0
s_tele:        dc.b "TELEPORTER",0
s_false_wall:  dc.b "FALSE WALL",0
s_wall_sw:     dc.b "WALL SWITCH",0
s_wall_txt:    dc.b "WALL: ",0
s_mirror:      dc.b "MIRROR: ",0
s_stone_wall:  dc.b "STONE WALL",0
pin_hint:      dc.b "  P:MENU R:",0
s_clear:       dc.b " CLEAR",0
s_no_pin:      dc.b 0
s_pin1:        dc.b " [?]",0
s_pin2:        dc.b " [KEY]",0
s_pin3:        dc.b " [STASH]",0
s_pin4:        dc.b " [DANGER]",0
s_pin5:        dc.b " [PUZZLE]",0
s_pin6:        dc.b " [WATER]",0
s_pin7:        dc.b " [EXIT]",0
s_pin8:        dc.b " [BOSS]",0
        even
pin_lbl_ptrs:
        dc.l    s_no_pin,s_pin1,s_pin2,s_pin3,s_pin4,s_pin5,s_pin6,s_pin7,s_pin8,s_clear

        include "dmmap_assets.inc"

; ============================================================================
; Phase 5: Chunked-HOG (<=0.45 ms/burst) STE Blitter 3D Viewport & BitBlt
; ============================================================================
; Hook at A5+$0DAC ($00b7fe on STE): 224x136 viewport copy inside VBL (IPL 4)
map_vbl_copy_hook:
        movea.l -$2B9E(a4),a0           ; src: 224x136 packed (112 B/row = 56 words)
        movea.l -$2CCA(a4),a1           ; dst: screen base
        adda.w  #$14A0,a1               ; y=33*160
        tst.w   BLT_3D_SAVE
        beq.w   .vc_cpu
        tst.b   blt_busy
        bne.w   .vc_cpu
        btst    #7,$FFFF8A3C.w
        bne.s   .vc_cpu
        move.l  a6,-(sp)
        lea     BLT_BASE,a6
        move.w  #2,$20(a6)              ; SRC_XINC
        move.w  #2,$22(a6)              ; SRC_YINC (55*2+2 = 112 B)
        move.l  a0,$24(a6)              ; SRC_ADDR
        move.w  #$FFFF,$28(a6)
        move.w  #$FFFF,$2A(a6)
        move.w  #$FFFF,$2C(a6)
        move.w  #2,$2E(a6)              ; DST_XINC
        move.w  #50,$30(a6)             ; DST_YINC (55*2+50 = 160 B)
        move.l  a1,$32(a6)              ; DST_ADDR
        move.w  #56,$36(a6)             ; XCOUNT
        move.b  #2,$3A(a6)              ; HOP = source
        move.b  #3,$3B(a6)              ; OP  = source
        clr.b   $3D(a6)                 ; SKEW = 0
        move.w  #135,d0                 ; allow Timer B between scanlines
.vc_chunk:
        move.w  #1,$38(a6)              ; 56 words, under one scanline
        move.b  #$C0,$3C(a6)            ; HOG burst (auto-advances SRC/DST)
        dbf     d0,.vc_chunk
        movea.l (sp)+,a6
        tst.b   cpu_is_020
        beq.s   .vc_done
        dc.w    $4E7A,$0002             ; movec cacr,d0
        ori.w   #$0800,d0               ; clear 68030 D-cache after Blitter writes
        dc.w    $4E7B,$0002             ; movec d0,cacr
.vc_done:
        movea.l dm_vcopy_cont(pc),a0
        jmp     (a0)
.vc_cpu:
        move.w  #135,d0
.vc_row:
        movem.l (a0)+,d1-d7/a2-a4
        movem.l d1-d7/a2-a4,(a1)
        movem.l (a0)+,d1-d7/a2-a4
        movem.l d1-d7/a2-a4,$28(a1)
        movem.l (a0)+,d1-d7/a2
        movem.l d1-d7/a2,$50(a1)
        lea     $A0(a1),a1
        dbf     d0,.vc_row
        movea.l dm_vcopy_cont(pc),a0
        jmp     (a0)

; Hook at A5+$86CC ($01311e on STE): BitBlt(src,dst,rect,sx,sy,sstr,dstr,trans)
map_bitblt_hook:
        link.w  a6,#-6
        movem.l d4-d7/a2-a5,-(sp)
        tst.w   BLT_3D_SAVE
        beq.w   .bb_fb_raw
        tst.b   in_vbl
        bne.w   .bb_fb_raw              ; keep VBL mouse BitBlt (sub_00d362) on re-entrant CPU path
        tst.b   blt_busy
        bne.w   .bb_fb_raw
        tst.b   bb_active
        bne.w   .bb_fb_raw
        move.b  #1,bb_active
        move.l  12(a6),d0               ; dst_ptr == 0 -> Physbase fallback
        beq.w   .bb_fb
        movea.l d0,a1
        movea.l 8(a6),a0                ; src_ptr
        move.w  28(a6),d0               ; trans_col (<0 opaque, 0..15 trans)
        cmpi.w  #15,d0
        bgt.w   .bb_fb
        move.w  d0,bb_trans

        ; Decode rect (x1, y1, x2, y2) — bytes if -$56D6(a4) != 0, else words
        movea.l 16(a6),a2
        moveq   #0,d4                   ; x1
        moveq   #0,d5                   ; x2
        moveq   #0,d6                   ; y1
        moveq   #0,d7                   ; y2
        tst.w   -$56D6(a4)
        beq.s   .bb_rw
        move.b  (a2)+,d4
        move.b  (a2)+,d5
        move.b  (a2)+,d6
        move.b  (a2),d7
        bra.s   .bb_rgot
.bb_rw:
        move.w  (a2)+,d4
        move.w  (a2)+,d5
        move.w  (a2)+,d6
        move.w  (a2),d7
.bb_rgot:
        sub.w   d4,d5
        addq.w  #1,d5                   ; d5 = w
        ble.w   .bb_fb
        sub.w   d6,d7
        addq.w  #1,d7                   ; d7 = h
        ble.w   .bb_fb
        move.w  d7,bb_h

        ; dst_sx = x1 & 15, XCOUNT = (dst_sx + w + 15) >> 4
        moveq   #15,d2
        and.w   d4,d2                   ; d2 = dst_sx
        move.w  d2,d3
        add.w   d5,d3
        addi.w  #15,d3
        lsr.w   #4,d3                   ; d3 = XCOUNT
        cmpi.w  #2,d3                   ; avoid XCOUNT==1 && NFSR silicon quirk
        blo.w   .bb_fb
        move.w  d3,bb_xcount

        ; src_sx = src_x & 15, skew = (dst_sx - src_sx) & 15
        move.w  20(a6),d0               ; src_x
        moveq   #15,d1
        and.w   d0,d1                   ; d1 = src_sx
        move.w  d2,d7
        sub.w   d1,d7
        andi.w  #15,d7                  ; d7 = raw skew (0..15)

        ; Speed gate: opaque XCOUNT*h>=8; transparent skew!=0 && XCOUNT*h>=12
        move.w  d3,a3
        mulu.w  bb_h,d3                 ; area = XCOUNT * h
        tst.w   bb_trans
        bmi.s   .bb_gop
        tst.w   d7
        beq.w   .bb_fb                  ; unshifted trans stays on fast CPU movem.w
        cmpi.l  #12,d3
        blo.w   .bb_fb
        bra.s   .bb_gok
.bb_gop:
        cmpi.l  #8,d3
        blo.w   .bb_fb
.bb_gok:
        move.w  a3,d3                   ; restore d3 = XCOUNT

        ; Precompute EM1, EM3
        add.w   d2,d2
        lea     blt_em1_tbl(pc),a2
        move.w  (a2,d2.w),bb_em1
        lsr.w   #1,d2                   ; restore d2 = dst_sx
        move.w  d2,d0
        add.w   d5,d0
        andi.w  #15,d0                  ; end_bit = (dst_sx + w) & 15
        beq.s   .bb_em3f
        neg.w   d0
        addi.w  #16,d0                  ; 16 - end_bit (1..15)
        move.l  d7,-(sp)
        moveq   #-1,d7
        lsl.w   d0,d7
        move.w  d7,bb_em3
        move.l  (sp)+,d7
        bra.s   .bb_em3d
.bb_em3f:
        move.w  #$FFFF,bb_em3
.bb_em3d:

        ; FXSR if dst_sx < src_sx, NFSR if n_src_words < XCOUNT + fxsr
        move.w  d1,d0
        add.w   d5,d0
        subq.w  #1,d0
        lsr.w   #4,d0
        addq.w  #1,d0                   ; d0 = n_src_words
        suba.l  a3,a3                   ; fxsr = 0
        cmp.w   d1,d2
        bhs.s   .bb_nofx
        ori.w   #$80,d7                 ; FXSR
        addq.w  #1,a3
.bb_nofx:
        move.w  d3,d5                   ; XCOUNT
        add.w   a3,d5                   ; XCOUNT + fxsr
        cmp.w   d5,d0
        bhs.s   .bb_nonf
        ori.w   #$40,d7                 ; NFSR
.bb_nonf:
        move.b  d7,bb_skew

        ; SRC_YINC = src_stride - (n_src_words - 1) * 8, DST_YINC = dst_stride - (XCOUNT - 1) * 8
        move.w  24(a6),d5               ; src_stride
        move.w  d5,bb_src_stride
        subq.w  #1,d0
        lsl.w   #3,d0
        sub.w   d0,d5
        move.w  d5,bb_src_yinc

        move.w  26(a6),d5               ; dst_stride
        move.w  d5,bb_dst_stride
        move.w  d3,d0
        subq.w  #1,d0
        lsl.w   #3,d0
        sub.w   d0,d5
        move.w  d5,bb_dst_yinc

        ; src_addr = src_ptr + src_y * src_stride + ((src_x & ~15) >> 1)
        move.w  22(a6),d0               ; src_y
        mulu.w  bb_src_stride,d0
        adda.l  d0,a0
        move.w  20(a6),d0               ; src_x
        andi.w  #$FFF0,d0
        lsr.w   #1,d0
        adda.w  d0,a0
        ; dst_addr = dst_ptr + y1 * dst_stride + ((x1 & ~15) >> 1)
        move.w  d6,d0                   ; y1
        mulu.w  bb_dst_stride,d0
        adda.l  d0,a1
        andi.w  #$FFF0,d4
        lsr.w   #1,d4
        adda.w  d4,a1

        ; Overlap check: fallback if src_addr < dst_end && dst_addr < src_end
        move.l  a0,d0                   ; src_addr
        move.w  bb_h,d2
        mulu.w  bb_src_stride,d2
        add.l   d0,d2                   ; src_end
        move.l  a1,d1                   ; dst_addr
        move.w  bb_h,d3
        mulu.w  bb_dst_stride,d3
        add.l   d1,d3                   ; dst_end
        cmp.l   d3,d0
        bhs.s   .bb_noov
        cmp.l   d2,d1
        blo.w   .bb_fb
.bb_noov:
        move.l  a0,bb_src
        move.l  a1,bb_dst

        pea     bitblt_blt_worker(pc)
        move.w  #$4D4E,-(sp)
        trap    #1
        addq.l  #6,sp
        clr.b   bb_active
        movem.l (sp)+,d4-d7/a2-a5
        unlk    a6
        rts
.bb_fb:
        clr.b   bb_active
.bb_fb_raw:
        movea.l dm_bitblt_cont(pc),a0
        jmp     (a0)

; Supervisor chunked-HOG BitBlt worker (SR=$2300, blt_busy=1, <=0.38 ms/burst)
bitblt_blt_worker:
        lea     BLT_BASE,a6
        movea.l bb_src,a2
        movea.l bb_dst,a3
        move.w  bb_h,d6                 ; remaining rows
        move.w  #32,d5
        divu.w  bb_xcount,d5            ; 32 words/pass to bound split latency
        tst.w   d5
        bne.s   .bw_mr
        moveq   #1,d5
.bw_mr:
        move.w  bb_xcount,$36(a6)       ; XCOUNT constant across all passes
        move.b  #2,$3A(a6)              ; HOP = source
        move.w  bb_trans,d4
        bmi.w   .bw_op_lp

; --- Transparent 0..15 (12 passes/strip: 4 mask + 8 merge, zero tmp_buf) ---
.bw_tr_lp:
        move.w  d6,d7
        cmp.w   d5,d7
        ble.s   .bw_tr_sh
        move.w  d5,d7
.bw_tr_sh:
        ; Step 1: Build 1-plane transparent mask T (1=trans, 0=opaque) at BLT_MASK_BUF
        move.w  #8,$20(a6)              ; SRC_XINC
        move.w  bb_src_yinc,$22(a6)     ; SRC_YINC
        move.w  #2,$2E(a6)              ; DST_XINC
        move.w  #2,$30(a6)              ; DST_YINC
        move.w  #$FFFF,$28(a6)          ; EM1=EM2=EM3=$FFFF
        move.w  #$FFFF,$2A(a6)
        move.w  #$FFFF,$2C(a6)
        move.b  bb_skew,$3D(a6)
        movea.l a2,a0
        moveq   #0,d2                   ; plane index 0..3
.bw_mk_pl:
        move.b  #12,d0                  ; plane 0, bit==0 -> ~S
        tst.w   d2
        beq.s   .bw_mk_p0
        move.b  #4,d0                   ; plane 1..3, bit==0 -> ~S & D
        btst    d2,d4
        beq.s   .bw_mk_op
        move.b  #1,d0                   ; plane 1..3, bit==1 -> S & D
        bra.s   .bw_mk_op
.bw_mk_p0:
        btst    #0,d4
        beq.s   .bw_mk_op
        move.b  #3,d0                   ; plane 0, bit==1 -> S
.bw_mk_op:
        move.b  d0,$3B(a6)
        move.l  a0,$24(a6)              ; SRC = cur_src + 2*p
        move.l  #BLT_MASK_BUF,$32(a6)   ; DST = mask_buf
        move.w  d7,$38(a6)              ; YCOUNT = sh
        move.b  #$C0,$3C(a6)            ; HOG burst
        addq.l  #2,a0
        addq.w  #1,d2
        cmpi.w  #4,d2
        blo.s   .bw_mk_pl

        ; Step 2: Apply mask + merge source onto each plane 0..3
        move.w  bb_em1,$28(a6)
        move.w  #$FFFF,$2A(a6)
        move.w  bb_em3,$2C(a6)
        move.w  #8,$2E(a6)              ; DST_XINC
        move.w  bb_dst_yinc,$30(a6)     ; DST_YINC
        movea.l a2,a0                   ; cur_src
        movea.l a3,a1                   ; cur_dst
        moveq   #0,d2                   ; plane index 0..3
.bw_mg_pl:
        ; Pass A: mask dst[p]
        move.w  #2,$20(a6)              ; SRC_XINC = mask
        move.w  #2,$22(a6)              ; SRC_YINC = mask
        clr.b   $3D(a6)                 ; SKEW = 0
        move.b  #1,d0                   ; bit==0 -> T & D
        move.b  #7,d1                   ; bit==0 -> S | D
        btst    d2,d4
        beq.s   .bw_mg_a
        move.b  #13,d0                  ; bit==1 -> ~T | D
        move.b  #1,d1                   ; bit==1 -> S & D
.bw_mg_a:
        move.b  d0,$3B(a6)
        move.l  #BLT_MASK_BUF,$24(a6)
        move.l  a1,$32(a6)
        move.w  d7,$38(a6)
        move.b  #$C0,$3C(a6)
        ; Pass B: merge src[p]
        move.w  #8,$20(a6)              ; SRC_XINC = src
        move.w  bb_src_yinc,$22(a6)     ; SRC_YINC = src
        move.b  bb_skew,$3D(a6)
        move.b  d1,$3B(a6)
        move.l  a0,$24(a6)
        move.l  a1,$32(a6)
        move.w  d7,$38(a6)
        move.b  #$C0,$3C(a6)
        addq.l  #2,a0
        addq.l  #2,a1
        addq.w  #1,d2
        cmpi.w  #4,d2
        blo.s   .bw_mg_pl

        move.w  d7,d0
        mulu.w  bb_src_stride,d0
        adda.l  d0,a2
        move.w  d7,d0
        mulu.w  bb_dst_stride,d0
        adda.l  d0,a3
        sub.w   d7,d6
        bgt.w   .bw_tr_lp
        rts

; --- Opaque (d0 < 0): 4 plane passes/strip ---
.bw_op_lp:
        move.w  d6,d7
        cmp.w   d5,d7
        ble.s   .bw_op_sh
        move.w  d5,d7
.bw_op_sh:
        move.w  #8,$20(a6)
        move.w  bb_src_yinc,$22(a6)
        move.w  #8,$2E(a6)
        move.w  bb_dst_yinc,$30(a6)
        move.w  bb_em1,$28(a6)
        move.w  #$FFFF,$2A(a6)
        move.w  bb_em3,$2C(a6)
        move.b  #3,$3B(a6)              ; OP = source
        move.b  bb_skew,$3D(a6)
        movea.l a2,a0
        movea.l a3,a1
        moveq   #3,d2
.bw_op_pl:
        move.l  a0,$24(a6)
        move.l  a1,$32(a6)
        move.w  d7,$38(a6)
        move.b  #$C0,$3C(a6)
        addq.l  #2,a0
        addq.l  #2,a1
        dbf     d2,.bw_op_pl
        move.w  d7,d0
        mulu.w  bb_src_stride,d0
        adda.l  d0,a2
        move.w  d7,d0
        mulu.w  bb_dst_stride,d0
        adda.l  d0,a3
        sub.w   d7,d6
        bgt.s   .bw_op_lp
        rts

        even
blt_em1_tbl:
        dc.w    $FFFF,$7FFF,$3FFF,$1FFF,$0FFF,$07FF,$03FF,$01FF
        dc.w    $00FF,$007F,$003F,$001F,$000F,$0007,$0003,$0001

; ============================================================================
; Runtime Variables
; ============================================================================
        even
dm_vbl_cont:      dc.l  0
dm_vbl_tail:      dc.l  0
dm_vcopy_cont:    dc.l  0
dm_bitblt_cont:   dc.l  0
dm_set_palette:   dc.l  0
dm_wait_vbl_c:    dc.l  0
dm_add_rune:      dc.l  0
dm_cast_spell:    dc.l  0
dm_play_sample:   dc.l  0
haga_base:        dc.l  0
orig_trap1:       dc.l  0
; Scratch only. The launcher zeroes through $C8FFF before loading this
; patch. Keep the mask ($C8700..$C88FF) and loop controller ($C9000+) clear.
cursor_bg       equ $000C8900
floor_cameras   equ cursor_bg+256
hdr_buf         equ floor_cameras+56
ftr_buf         equ hdr_buf+56
slot_sav_path   equ ftr_buf+64
slot_map_path   equ slot_sav_path+64
jr_on:          dc.w 0
pin_selected:   dc.w 0
pin_hover:      dc.w 0
pin_menu_pair:  dc.l 0
pin_menu_x:     dc.w 0
pin_menu_y:     dc.w 0
floor_views:      dc.l  0
pin_index:        dc.w  -1
lvl_visited_mask: dc.l  0
prev_state_id:    dc.l  $FFFFFFFF
prev_hover_xy:    dc.l  $FFFFFFFF
prev_mouse_xy:    dc.l  $FFFFFFFF
cur_tile_dst:     dc.l  0
dt_sep_pos:       dc.l  0
dt_start_pos:     dc.l  0
dt_out_ptr:       dc.l  0
map_state:        dc.w  0
map_dirty:        dc.w  0
hover_dirty:      dc.w  0
view_level:       dc.w  0
cam_px:           dc.w  0
cam_py:           dc.w  0
target_px:        dc.w  0
target_py:        dc.w  0
prev_cam_px:      dc.w  0
prev_cam_py:      dc.w  0
cur_stride:       dc.w  0
cur_lvl_w:        dc.w  0
cur_lvl_h:        dc.w  0
cur_col_base:     dc.w  0
cur_tiles:        dc.l  0
cursor_drawn:     dc.w  0
cursor_x:         dc.w  0
cursor_y:         dc.w  0
drag_active:      dc.w  0
drag_anchor_x:    dc.w  0
drag_anchor_y:    dc.w  0
drag_cam_px:      dc.w  0
drag_cam_py:      dc.w  0
blit_arg0:        dc.w  0
blit_arg1:        dc.w  0
blit_arg2:        dc.w  0
blit_arg3:        dc.w  0
prev_mouse_btn:   dc.w  0
dt_nl_count:      dc.w  0
cur_tile_flags:   dc.b  0
cpu_is_020:       dc.b  0
has_blitter:      dc.b  0
blt_3d_en:        dc.b  0
blt_busy:         dc.b  0
in_vbl:           dc.b  0
bb_active:        dc.b  0
vbl_scroll_flag:  dc.b  0
live_refresh_cnt: dc.b  0
cust_in_haga:     dc.b  0
imp_ui_pending:   dc.b  0
        even
cust_dun_len:     dc.l  0
cust_dun_pos:     dc.l  0
cust_sav_len:     dc.l  0
cust_sav_pos:     dc.l  0
haga_pblk:        ds.b  28
cust_pblk:        ds.b  28
door_badge_buf:   ds.b  16
last_spell_len:   ds.b  4               ; per-champion queued rune count (0..4)
last_spell_buf:   ds.b  16              ; 4 champs * 4 rune indices (0..5)
active_save_slot: dc.w  0
csb_pending:      dc.b  0
bank_loaded:      dc.b  0
        even
cached_sfx_id:    dc.w  $FFFF
queued_snd_x:     dc.w  0
queued_snd_y:     dc.w  0
dma_snd_id:       dc.w  0
dma_gain_l:       dc.w  0
dma_gain_r:       dc.w  0
dma_play_len:     dc.l  0
dma_play_src:     dc.l  0
sfx_lut_l:        ds.b  256
sfx_lut_r:        ds.b  256
        even
bb_src:           dc.l  0
bb_dst:           dc.l  0
bb_xcount:        dc.w  0
bb_h:             dc.w  0
bb_src_stride:    dc.w  0
bb_dst_stride:    dc.w  0
bb_src_yinc:      dc.w  0
bb_dst_yinc:      dc.w  0
bb_em1:           dc.w  0
bb_em3:           dc.w  0
bb_trans:         dc.w  0
bb_skew:          dc.b  0
        even
        include "map_overview.inc"
resident_end:
        ; Evaluate the boundary after vasm has shortened branches.
        assert  resident_end<=MAP_VISITED

; No hook may refer to this section once the installer returns.
install_hooks:
        move.w  #2,$04A6.w              ; displaced DMLA+$01E0 instruction
        movem.l d0-d7/a0-a6,-(sp)

        ; DMLA sliding window ends just below the save staging area.
        ; Reserve its tail before the first graphics fill (also on ST).
        move.l  #JR_BASE-$81000,$2F50.w
        move.l  #-1,$2F54.w
        lea     jr_image,a0
        lea     JR_BASE,a1
        move.w  #(jr_end-jr_image)/2-1,d0
.journal:
        move.w  (a0)+,(a1)+
        dbf     d0,.journal
        move.l  a2,DM_BASE_SAVE
        move.l  #ftr_buf,FTR_PTR_SAVE

        ; Runtime 68020+ detection via index scale factor (never trust $5a0!)
        moveq   #2,d0
        lea     .cpu_tbl(pc),a0
        dc.w    $3030,$0200             ; move.w (a0,d0.w*2),d0
        move.b  d0,cpu_is_020

        ; Bus-error-guarded Blitter probe (Supervisor SR=$2700): 0=STfm/TT, 1=STE/MSTE/Falcon
        clr.b   has_blitter
        clr.w   BLITTER_SAVE
        move.l  $0008.w,a1
        movea.l sp,a3
        move.l  #.blt_berr,$0008.w
        nop
        tst.w   $FFFF8A3C.w
        nop
        move.b  #1,has_blitter
        move.w  #1,BLITTER_SAVE
.blt_berr:
        movea.l a3,sp
        move.l  a1,$0008.w

        ; Enable 3D Blitter accel on STE/Falcon; disable on Mega STE (16 KB cache flush penalty!)
        move.b  has_blitter,blt_3d_en
        tst.b   has_blitter
        beq.s   .b3d_done
        tst.b   cpu_is_020
        bne.s   .b3d_done
        move.l  $0008.w,a1
        movea.l sp,a3
        move.l  #.mste_berr,$0008.w
        nop
        tst.b   $FFFF8E21.w             ; Mega STE cache/CPU reg (bus errors on plain STE)
        nop
        clr.b   blt_3d_en               ; Mega STE: keep 16 KB cache warm at 16 MHz
.mste_berr:
        movea.l a3,sp
        move.l  a1,$0008.w
.b3d_done:
        moveq   #0,d0
        move.b  blt_3d_en,d0
        move.w  d0,BLT_3D_SAVE
        clr.b   blt_busy
        clr.b   in_vbl
        clr.b   bb_active

        lea     OFF_VBL_CONT(a2),a0
        move.l  a0,dm_vbl_cont
        lea     OFF_VBL_TAIL(a2),a0
        move.l  a0,dm_vbl_tail
        lea     OFF_HOOK_VCOPY+$34(a2),a0
        move.l  a0,dm_vcopy_cont
        movea.l a2,a0
        adda.l  #OFF_HOOK_BITBLT+8,a0
        move.l  a0,dm_bitblt_cont
        movea.l a2,a0
        adda.l  #OFF_SET_PALETTE,a0
        move.l  a0,dm_set_palette
        movea.l a2,a0
        adda.l  #OFF_WAIT_VBL_C,a0
        move.l  a0,dm_wait_vbl_c
        movea.l a2,a0
        adda.l  #OFF_ADD_RUNE,a0
        move.l  a0,dm_add_rune
        movea.l a2,a0
        adda.l  #OFF_CAST_SPELL,a0
        move.l  a0,dm_cast_spell
        movea.l a2,a0
        adda.l  #$01CD4,a0              ; DM PlaySample ($00c726 on STE)
        move.l  a0,dm_play_sample

        move.l  HAGA_BASE_PTR.w,d0
        beq.w   .fail
        btst    #0,d0
        bne.w   .fail
        move.l  d0,haga_base

        ; All-or-nothing byte verification across all 10 DM hooks + DMLA + HAGA
        lea     OFF_HOOK_VBL(a2),a0
        cmpi.l  #$4A6CD426,(a0)
        bne.w   .fail
        cmpi.w  #$6706,4(a0)
        bne.w   .fail

        lea     OFF_HOOK_VBL_EXIT(a2),a0
        cmpi.l  #$526CD436,(a0)
        bne.w   .fail
        cmpi.l  #$302CD436,4(a0)
        bne.w   .fail

        lea     OFF_HOOK_TICK(a2),a0
        cmpi.l  #$52ACD43E,(a0)
        bne.w   .fail
        cmpi.l  #$202CD43E,4(a0)
        bne.w   .fail

        lea     OFF_HOOK_KEY(a2),a0
        cmpi.l  #$2F004EAD,(a0)
        bne.w   .fail
        cmpi.l  #$0558588F,4(a0)
        bne.w   .fail

        lea     OFF_HOOK_EVT(a2),a0
        cmpi.l  #$4EAD0516,(a0)
        bne.w   .fail
        cmpi.l  #$302CD42C,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_MOVE,a0
        cmpi.l  #$42461C10,(a0)
        bne.w   .fail
        cmpi.l  #$3006EA40,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_WCLICK,a0
        cmpi.l  #$3D7C0001,(a0)
        bne.w   .fail
        cmpi.w  #$FFF8,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_CAST,a0
        cmpi.l  #$4EAD0024,(a0)
        bne.w   .fail
        cmpi.l  #$4EBACF9A,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_SAVE,a0
        cmpi.l  #$397C0001,(a0)
        bne.w   .fail
        cmpi.w  #$A9F8,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_SQUARE_MOVE,a0
        cmpi.l  #$4E56FFFE,(a0)
        bne.w   .fail
        cmpi.l  #$3F063F07,$46(a0)
        bne.w   .fail
        cmpi.l  #$4EAD0240,$4a(a0)
        bne.w   .fail
        cmpi.w  #$588F,$4e(a0)
        bne.w   .fail
        cmpi.l  #$3F044EAD,$56(a0)
        bne.w   .fail
        cmpi.l  #$021C548F,$5a(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_WIN,a0
        cmpi.l  #$0C6E000F,(a0)
        bne.w   .fail
        cmpi.l  #$FFFA662C,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_START,a0
        cmpi.l  #$3940D44A,(a0)
        bne.w   .fail
        cmpi.l  #$426CD448,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_NEWGM,a0
        cmpi.l  #$4EAD0354,(a0)
        bne.w   .fail
        cmpi.l  #$4EAD02BE,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_LOADGM,a0
        cmpi.l  #$397C0001,(a0)
        bne.w   .fail
        cmpi.w  #$A9F8,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_TITLE,a0
        cmpi.l  #$486CFE98,(a0)
        bne.w   .fail
        cmpi.l  #$4EBAF95A,4(a0)
        bne.w   .fail
        cmpi.w  #$588F,8(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_DOORCLK,a0
        cmpi.l  #$0C4600CA,(a0)
        bne.w   .fail
        cmpi.l  #$66064EAD,4(a0)
        bne.w   .fail
        cmpi.l  #$059A6024,8(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_DOORESC,a0
        cmpi.l  #$0C6C0063,(a0)
        bne.w   .fail
        cmpi.w  #$D45E,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_SVDLG_P,a0
        cmpi.l  #$42674267,(a0)
        bne.w   .fail
        cmpi.w  #$4267,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_SVDLG_C,a0
        cmpi.l  #$4EBAFDB6,(a0)
        bne.w   .fail
        cmpi.l  #$4A406604,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #$02292,a0              ; QueueSound immediate play ($00cce4)
        cmpi.l  #$4EAD0612,(a0)
        bne.w   .fail
        cmpi.l  #$548F2F00,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #$022D6,a0              ; QueueSound store ($00cd28)
        cmpi.l  #$396E0008,(a0)
        bne.w   .fail
        cmpi.l  #$A91E3947,4(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #$0231A,a0              ; FlushSound play ($00cd6c)
        cmpi.l  #$4EAD0612,(a0)
        bne.w   .fail
        cmpi.l  #$548F2F00,4(a0)
        bne.w   .fail

        lea     OFF_HOOK_VCOPY(a2),a0   ; VBL 224x136 viewport copy ($00b7fe, 12 B)
        cmpi.l  #$206CD462,(a0)
        bne.w   .fail
        cmpi.l  #$226CD336,4(a0)
        bne.w   .fail
        cmpi.l  #$D2FC14A0,8(a0)
        bne.w   .fail

        movea.l a2,a0
        adda.l  #OFF_HOOK_BITBLT,a0     ; BitBlt ($01311e, 8 B)
        cmpi.l  #$4E56FFFA,(a0)
        bne.w   .fail
        cmpi.l  #$48E70F3C,4(a0)
        bne.w   .fail

        cmpi.w  #$4EF9,DMLA_TRAP1_JMP.w
        bne.w   .fail
        cmpi.l  #$0C50003D,DMLA_TRAP1_PRE.w
        bne.w   .fail
        cmpi.l  #$67000030,DMLA_TRAP1_PRE+4.w
        bne.w   .fail

        movea.l haga_base(pc),a0
        cmpi.l  #$46FC2700,$1122(a0)
        bne.w   .fail
        cmpi.l  #$6100024A,$1126(a0)
        bne.w   .fail
        cmpi.l  #$41EE000E,$1006(a0)
        bne.w   .fail
        cmpi.w  #$4850,$100A(a0)
        bne.w   .fail
        cmpi.l  #$45FA0012,HAGA_EXIT_LEA(a0)
        bne.w   .fail

        ; Install all 10 DM hooks relative to live a2 (DM_TEXT_BASE)
        lea     OFF_HOOK_VBL(a2),a0
        move.w  #$4EF9,(a0)+            ; jmp map_vbl_hook.l
        move.l  #map_vbl_hook,(a0)

        lea     OFF_HOOK_VBL_EXIT(a2),a0
        move.w  #$4EB9,(a0)+            ; jsr map_vbl_exit_hook.l; nop (8 B exact)
        move.l  #map_vbl_exit_hook,(a0)+
        move.w  #$4E71,(a0)

        lea     OFF_HOOK_TICK(a2),a0
        move.w  #$4EB9,(a0)+            ; jsr map_tick_hook.l; nop
        move.l  #map_tick_hook,(a0)+
        move.w  #$4E71,(a0)

        lea     OFF_HOOK_KEY(a2),a0
        move.w  #$4EB9,(a0)+            ; jsr map_key_hook.l; nop
        move.l  #map_key_hook,(a0)+
        move.w  #$4E71,(a0)

        ; STE: arm Timer B two scanlines earlier in the black separator
        ; (rows 30..32). Keep the lower palette boundary at 31+139.
        ; $B696 VBL and $B594 ISR both write an immediate to TBDR.
        tst.b   blt_3d_en
        beq.s   .split_done
        tst.b   cpu_is_020
        bne.s   .split_done
        cmpi.l  #$117C001F,$0C44(a2)
        bne.s   .split_done
        cmpi.w  #$0021,$0C48(a2)
        bne.s   .split_done
        cmpi.l  #$117C008B,$0B42(a2)
        bne.s   .split_done
        cmpi.w  #$0021,$0B46(a2)
        bne.s   .split_done
        move.w  #29,$0C46(a2)
        move.w  #141,$0B44(a2)
.split_done:
        lea     OFF_HOOK_EVT(a2),a0
        move.w  #$4EB9,(a0)+            ; jsr map_event_hook.l; nop
        move.l  #map_event_hook,(a0)+
        move.w  #$4E71,(a0)

        movea.l a2,a0
        adda.l  #OFF_HOOK_MOVE,a0
        move.w  #$4EB9,(a0)+            ; jsr map_move_hook.l; nop
        move.l  #map_move_hook,(a0)+
        move.w  #$4E71,(a0)

        movea.l a2,a0
        adda.l  #OFF_HOOK_WCLICK,a0
        move.w  #$4EB9,(a0)+            ; jsr map_wall_click_hook.l (6 B exact)
        move.l  #map_wall_click_hook,(a0)

        movea.l a2,a0
        adda.l  #OFF_HOOK_CAST,a0
        move.w  #$4EB9,(a0)+            ; jsr map_castspell_hook.l; nop (8 B exact)
        move.l  #map_castspell_hook,(a0)+
        move.w  #$4E71,(a0)

        movea.l a2,a0
        adda.l  #OFF_HOOK_SAVE,a0
        move.w  #$4EB9,(a0)+            ; jsr map_savegame_hook.l (6 B exact)
        move.l  #map_savegame_hook,(a0)

        movea.l a2,a0
        adda.l  #OFF_SQUARE_MOVE,a0
        move.w  #-4,2(a0)               ; extra local for the original tail
        move.w  #$4EB9,$46(a0)
        move.l  #square_first,$48(a0)
        move.l  #$4E714E71,$4c(a0)
        move.w  #$4EB9,$56(a0)
        move.l  #square_next,$58(a0)
        move.w  #$4E71,$5c(a0)

        movea.l a2,a0
        adda.l  #OFF_HOOK_WIN,a0
        move.w  #$4EB9,(a0)+
        move.l  #csb_win_hook,(a0)

        movea.l a2,a0
        adda.l  #OFF_HOOK_START,a0
        move.w  #$4EB9,(a0)+
        move.l  #map_start_hook,(a0)+
        move.w  #$4E71,(a0)

        movea.l a2,a0
        adda.l  #OFF_HOOK_NEWGM,a0
        move.w  #$4EB9,(a0)+            ; jsr map_newgame_hook.l; nop (8 B exact)
        move.l  #map_newgame_hook,(a0)+
        move.w  #$4E71,(a0)

        movea.l a2,a0
        adda.l  #OFF_HOOK_LOADGM,a0
        move.w  #$4EB9,(a0)+            ; jsr map_loadgame_hook.l (6 B exact)
        move.l  #map_loadgame_hook,(a0)

        movea.l a2,a0
        adda.l  #OFF_HOOK_TITLE,a0
        move.w  #$4EB9,(a0)+            ; jsr map_title_credit_hook.l; nop; nop (10 B exact)
        move.l  #map_title_credit_hook,(a0)+
        move.w  #$4E71,(a0)+
        move.w  #$4E71,(a0)

        movea.l a2,a0
        adda.l  #OFF_HOOK_DOORCLK,a0
        move.w  #$4EB9,(a0)+            ; jsr map_door_click_hook.l (6 B)
        move.l  #map_door_click_hook,(a0)+
        move.w  #$4A40,(a0)+            ; tst.w d0 (2 B)
        move.w  #$6626,(a0)+            ; bne.s +$26 -> $025366 (2 B)
        move.w  #$4E71,(a0)             ; nop (2 B)

        movea.l a2,a0
        adda.l  #OFF_HOOK_DOORESC,a0
        move.w  #$4EB9,(a0)+            ; jsr map_door_esc_hook.l (6 B exact)
        move.l  #map_door_esc_hook,(a0)

        movea.l a2,a0
        adda.l  #OFF_HOOK_SVDLG_P,a0
        move.w  #$4EB9,(a0)+            ; jsr map_savedlg_pre_hook.l (6 B exact)
        move.l  #map_savedlg_pre_hook,(a0)

        movea.l a2,a0
        adda.l  #OFF_HOOK_SVDLG_C,a0
        move.w  #$4EB9,(a0)+            ; jsr map_savedlg_slot_cycle.l (6 B)
        move.l  #map_savedlg_slot_cycle,(a0)+
        move.l  #$6000FFB8,(a0)+        ; bra.w $02853e (4 B)
        move.w  #$4E71,(a0)             ; nop (2 B)

        ; Audio hooks (QueueSound immediate, QueueSound store, FlushSound)
        movea.l a2,a0
        adda.l  #$02292,a0              ; $00cce4 (14 B exact)
        move.w  #$4EB9,(a0)+
        move.l  #map_qsnd_imm_hook,(a0)+
        move.w  #$5C8F,(a0)+            ; addq.l #6,sp
        move.l  #$4E714E71,(a0)+
        move.w  #$4E71,(a0)

        movea.l a2,a0
        adda.l  #$022D6,a0              ; $00cd28 (10 B exact)
        move.w  #$4EB9,(a0)+
        move.l  #map_qsnd_store_hook,(a0)+
        move.l  #$4E714E71,(a0)

        movea.l a2,a0
        adda.l  #$0231A,a0              ; $00cd6c (14 B exact)
        move.w  #$4EB9,(a0)+
        move.l  #map_qsnd_flush_hook,(a0)+
        move.w  #$5C8F,(a0)+            ; addq.l #6,sp
        move.l  #$4E714E71,(a0)+
        move.w  #$4E71,(a0)

        lea     OFF_HOOK_VCOPY(a2),a0   ; VBL 224x136 viewport copy ($00b7fe)
        move.w  #$4EF9,(a0)+            ; jmp map_vbl_copy_hook.l (6 B)
        move.l  #map_vbl_copy_hook,(a0)

        movea.l a2,a0
        adda.l  #OFF_HOOK_BITBLT,a0     ; BitBlt ($01311e)
        move.w  #$4EF9,(a0)+            ; jmp map_bitblt_hook.l; nop (8 B exact)
        move.l  #map_bitblt_hook,(a0)+
        move.w  #$4E71,(a0)

        ; Hook DMLA Trap #1 pre-filter ($2c08) and fallback ($2c3e)
        move.w  #$4EF9,DMLA_TRAP1_PRE.w
        move.l  #dmmap_trap1_pre,DMLA_TRAP1_PRE+2.w
        move.w  #$4E71,DMLA_TRAP1_PRE+6.w

        move.l  DMLA_TRAP1_TGT.w,orig_trap1
        move.l  #dmmap_trap1_hook,DMLA_TRAP1_TGT.w

        ; Install position-independent Dfree() + path-override + exit stub at HAGA+$3900
        movea.l haga_base(pc),a0
        lea     HAGA_STUB_OFF(a0),a1
        lea     haga_dfree_stub(pc),a3
        move.w  #((haga_dfree_stub_end-haga_dfree_stub)/2)-1,d0
.cp_df:
        move.w  (a3)+,(a1)+
        dbf     d0,.cp_df
        move.l  #$610027DC,$1122(a0)    ; bsr.w $3900 (replaces move.w #$2700,sr)
        ; Hook HAGA+$1006 (lea $e(a6),a0; pea (a0) -> bsr.w haga_path_stub; nop)
        move.w  #$6100,$1006(a0)
        move.w  #(HAGA_STUB_OFF+(haga_path_stub-haga_dfree_stub)-$1008),$1008(a0)
        move.w  #$4E71,$100A(a0)
        ; Hook HAGA+$192A (lea $193e(pc),a2 -> lea haga_exit_tramp(pc),a2)
        move.w  #(HAGA_EXIT_TRAMP_OFF-(HAGA_EXIT_LEA+2)),HAGA_EXIT_LEA+2(a0)

        ; Select the CSB bank before DMLA fills its DRD cache ($2E68).
        ; The CSB door can enter either Prison or the main adventure.
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        bne.s   .bank_done
        tst.w   CUST_CFG_CSB
        bne.s   .csb_bank
        bsr     is_csb_main_active
        bne.s   .csb_bank
        lea     CUST_CFG_DUN,a0
        lea     s_csbpris_dun(pc),a1
.pr_name:
        move.b  (a0)+,d0
        cmp.b   (a1)+,d0
        bne.s   .bank_done
        tst.b   d0
        bne.s   .pr_name
.csb_bank:
        cmpi.l  #$44524400,$3092.w
        bne.s   .bank_done
        move.l  #$43534400,$3092.w
.bank_done:
        ; Reset runtime state
        clr.w   map_state
        clr.w   map_dirty
        clr.w   hover_dirty
        clr.w   view_level
        clr.w   cam_px
        clr.w   cam_py
        clr.w   target_px
        clr.w   target_py
        clr.w   prev_cam_px
        clr.w   prev_cam_py
        clr.w   CAM_PX_SAVE
        clr.w   CAM_PY_SAVE
        clr.w   cur_stride
        clr.w   cursor_drawn
        clr.w   drag_active
        clr.w   prev_mouse_btn
        clr.b   vbl_scroll_flag
        clr.b   live_refresh_cnt
        clr.b   cust_in_haga
        clr.b   imp_ui_pending
        clr.l   last_spell_len
        clr.w   active_save_slot
        clr.w   SAVE_SLOT_SAVE
        clr.l   LAST_SND_ID
        move.w  #$FFFF,cached_sfx_id
        clr.l   lvl_visited_mask
        bsr     init_stereo_audio_hw
        bsr     apply_save_slot_paths
        move.l  #$FFFFFFFF,prev_state_id
        move.l  #$FFFFFFFF,prev_hover_xy
        move.l  #$FFFFFFFF,prev_mouse_xy

        ; Flush 68030 I+D caches after patch install
        tst.b   cpu_is_020
        beq.s   .no_flush
        dc.w    $4E7A,$0002             ; movec cacr,d0
        ori.w   #$0808,d0
        dc.w    $4E7B,$0002             ; movec d0,cacr
.no_flush:
        move.l  #'DMMP',MAGIC_ADDR
        bra.s   .done

.fail:
        move.l  #'DMMF',MAGIC_ADDR
.done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

        even
.cpu_tbl:
        dc.w    0,0,1,1

        include "map_journal.inc"
        assert  slot_map_path+64<=NT_BASE
        assert  NT_BASE+NT_BYTES<=$c9000
        assert  JR_BASE>=SFX_1M_BANK+53652
        assert  jr_end-jr_image+JR_BASE<=$b1d40
install_tag: dc.l 'END!'
dmmap_end:
        assert  dmmap_end<=MAP_PINS
