; ============================================================================
; Dungeon Master Enhanced — Real-Time Spoiler-Safe Automap (Phases 2–5)
; Assembled: vasmm68k_mot -Fbin -m68000 -quiet -o build/hd/FILES/DMMAP.BIN
; Staged at: $000BE000 (above DMLA's $0B1D44..$0BDCAC DMGAME.DAT staging buffer!)
;
; Memory map (clean zero gap $0B1D40..$0CFC36 on 1 MB STfm/STE):
;   $0B2000  MAP_FB         (320x200 4bpp = 32,000 B, mutually exclusive w/ Save/Load)
;   $0B9D00  ROW_STRIP      (21x16 tile row strip, stride 168 B = 2,688 B)
;   $0BA800  COL_STRIP      (2x12 tile col strip, stride 16 B = 3,072 B)
;   $0BDFE8  Saved cam_px   (u16 diagnostic metadata)
;   $0BDFEA  Saved cam_py   (u16 diagnostic metadata)
;   $0BDFEC  Saved has_blitter (u16: 0=CPU STfm/TT, 1=Blitter STE/MSTE/Falcon)
;   $0BDFF4  Pointer to ftr_buf (for live hover-text test assertions)
;   $0BDFF8  Magic status ('DMMP' ok, 'DMMF' byte-verify mismatch)
;   $0BDFFC  Saved DM_TEXT_BASE (a2 == A5 at boot; shifts per TOS/machine!)
;   $0BE000  DMMAP.BIN code + data (max 24 KB: $0BE000..$0C3FFF)
;   $0C4000  MAP_VISITED    (14 * 32 * 4  = 1,792 B)
;   $0C4700  MAP_DISCOVERED (14 * 32 * 4  = 1,792 B)
;   $0C4E00  MAP_WALL_SEEN  (14 * 32 * 16 = 7,168 B)
;   $0C6A00  MAP_PINS       (14 * 32 * 16 = 7,168 B, 4-bit nibble 0..4, ends $0C85FF)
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
LOOP_MAGIC      equ     $000C9700       ; 'DMLO' when launched via loop controller
LOOP_EXIT_RC    equ     $000C9704       ; u16: 0=quit, 10=EDITOR(-E), 11=CAMPAIGN(-C)
LOOP_PTERM_ENTRY equ    $000C9710       ; Supervisor Pterm trampoline in loop_ctrl_pterm
CUST_IO_BUF     equ     $000B1D44       ; DMLA DMGAME.DAT staging buffer (49,000 B)
CUST_IO_MAX     equ     49000
DMLA_TRAP1_PRE  equ     $002C0E         ; cmpi.w #$3d,(a0); beq.w $2c44 (8 B exact)
CAM_PX_SAVE     equ     $000BDFE8
CAM_PY_SAVE     equ     $000BDFEA
BLITTER_SAVE    equ     $000BDFEC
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
OFF_COL_PTRS    equ     -$28B4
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
OFF_MOUSE_BTN   equ     -$572E          ; bit 1 = Left, bit 0 = Right
OFF_MOUSE_X     equ     -$5730
OFF_MOUSE_Y     equ     -$5732

; Verified A5-relative (DM_TEXT_BASE) hook offsets
OFF_HOOK_TICK   equ     $073A           ; addq.l #1,-$2bc2(a4); move.l -$2bc2(a4),d0
OFF_HOOK_KEY    equ     $07B4           ; move.l d0,-(sp); jsr $558(a5); addq.l #4,sp
OFF_HOOK_EVT    equ     $07E8           ; jsr $516(a5); move.w -$2bd4(a4),d0
OFF_HOOK_VBL    equ     $0C26           ; tst.w -$2bda(a4); beq.b +6
OFF_VBL_CONT    equ     $0C32           ; tst.w -$2bd6(a4)
OFF_VBL_TAIL    equ     $0E38           ; tst.w -$579a(a4)
OFF_HOOK_MOVE   equ     $11EA4          ; clr.w d6; move.b (a0),d6; move.w d6,d0; asr.w #5,d0
OFF_HOOK_WCLICK equ     $130C6          ; move.w #1,-$8(a6) (wall actuator triggered)
OFF_HOOK_SAVE   equ     $1DF20          ; move.w #1,-$5608(a4) (DMGAME.DAT save succeeded)
OFF_HOOK_NEWGM  equ     $1E752          ; jsr $354(a5); jsr $2be(a5) (new game start)
OFF_HOOK_LOADGM equ     $1E7A6          ; move.w #1,-$5608(a4) (DMGAME.DAT load succeeded)
OFF_SET_PALETTE equ     $1E858          ; DM palette fade/set routine ($0292aa on STE)
OFF_HOOK_DOORCLK equ    $1A8E4          ; cmpi.w #$ca,d6; bne.b +6; jsr $59a(a5); bra.b $25366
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
        move.w  #2,$04A6.w              ; displaced DMLA+$01E0 instruction
        movem.l d0-d7/a0-a6,-(sp)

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

        lea     OFF_VBL_CONT(a2),a0
        move.l  a0,dm_vbl_cont
        lea     OFF_VBL_TAIL(a2),a0
        move.l  a0,dm_vbl_tail
        movea.l a2,a0
        adda.l  #OFF_SET_PALETTE,a0
        move.l  a0,dm_set_palette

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
        adda.l  #OFF_HOOK_SAVE,a0
        cmpi.l  #$397C0001,(a0)
        bne.w   .fail
        cmpi.w  #$A9F8,4(a0)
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

        lea     OFF_HOOK_TICK(a2),a0
        move.w  #$4EB9,(a0)+            ; jsr map_tick_hook.l; nop
        move.l  #map_tick_hook,(a0)+
        move.w  #$4E71,(a0)

        lea     OFF_HOOK_KEY(a2),a0
        move.w  #$4EB9,(a0)+            ; jsr map_key_hook.l; nop
        move.l  #map_key_hook,(a0)+
        move.w  #$4E71,(a0)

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
        adda.l  #OFF_HOOK_SAVE,a0
        move.w  #$4EB9,(a0)+            ; jsr map_savegame_hook.l (6 B exact)
        move.l  #map_savegame_hook,(a0)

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
        clr.l   lvl_visited_mask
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

; ============================================================================
; Hook 1: map_tick_hook (A5+$073a) — live dungeon clock & visited tracking
; ============================================================================
map_tick_hook:
        addq.l  #1,OFF_GAME_TICK(a4)    ; clock keeps ticking live!
        movem.l d0-d7/a0-a3,-(sp)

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
        move.w  d7,-$2BA4(a4)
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

        ; Pitch-blackness gating: do NOT record new tiles when darkness >= 5
        cmpi.w  #5,d7
        bge.w   .check_dirty

        move.l  lvl_visited_mask,d0
        bset    d4,d0
        move.l  d0,lvl_visited_mask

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
        beq.s   .try_open
        cmpi.b  #'m',d6
        beq.s   .try_open
        cmpi.b  #'M',d6
        beq.s   .try_open
        cmpi.b  #$0F,d5
        beq.s   .try_open
        cmpi.b  #$09,d6
        beq.s   .try_open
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
        bra.s   .consumed
.do_center:
        move.w  OFF_PARTY_LVL(a4),d0
        cmp.w   view_level,d0
        beq.s   .ctr_same
        move.w  d0,view_level
        bsr     center_camera_on_party
        move.w  target_px,cam_px
        move.w  target_py,cam_py
        move.w  #1,map_dirty
        bra.s   .consumed
.ctr_same:
        bsr     center_camera_on_party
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

; ============================================================================
; Hook 3: map_event_hook (A5+$07e8) — mouse drag, right-click pin, hover, cursor
; ============================================================================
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

        ; --- Left-button 1:1 drag-to-pan (bit 1 = $02) ---
        btst    #1,d6
        beq.w   .no_left
        btst    #1,d7
        bne.s   .drag_cont
        ; Rising edge: start drag if inside map canvas
        cmpi.w  #MAP_Y0,d5
        blt.w   .chk_right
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
        clr.w   drag_active

        ; --- Right-button pin cycling (bit 0 = $01 rising edge) ---
.chk_right:
        btst    #0,d6
        beq.s   .chk_hover
        btst    #0,d7
        bne.s   .chk_hover
        cmpi.w  #MAP_Y0,d5
        blt.s   .chk_hover
        cmpi.w  #MAP_Y1,d5
        bge.s   .chk_hover
        ; Compute hovered tile (tx, ty) using pixel cam_px / cam_py
        move.w  d4,d0
        add.w   cam_px,d0
        lsr.w   #4,d0                   ; tx
        cmp.w   cur_lvl_w,d0
        bhs.s   .chk_hover
        move.w  d5,d3
        subi.w  #MAP_Y0,d3
        add.w   cam_py,d3
        lsr.w   #4,d3                   ; ty
        cmp.w   cur_lvl_h,d3
        bhs.s   .chk_hover
        ; Only allow pinning visited tiles
        move.w  d0,-(sp)
        move.w  d3,-(sp)
        move.w  view_level,d0
        move.w  2(sp),d1
        move.w  (sp),d2
        lea     MAP_VISITED,a0
        bsr     test_tile_bit
        move.w  (sp)+,d2
        move.w  (sp)+,d1
        beq.s   .chk_hover
        move.w  view_level,d0
        bsr     cycle_tile_pin
        move.w  #1,map_dirty
        move.w  #1,hover_dirty

        ; --- Smooth 50 Hz camera glide toward target_px / target_py ---
.chk_hover:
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
        blt.s   .hov_oob
        cmpi.w  #MAP_Y1,d1
        bge.s   .hov_oob
        subi.w  #MAP_Y0,d1
        add.w   cam_py,d1
        lsr.w   #4,d1
        move.w  d1,d0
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

; get_tile_pin: d0=lvl, d1=x, d2=y -> d0.w = 0..4
get_tile_pin:
        lea     MAP_PINS,a0
        lsl.w   #8,d0
        add.w   d0,d0
        lsl.w   #4,d2
        add.w   d2,d0
        move.w  d1,d2
        lsr.w   #1,d2
        add.w   d2,d0
        moveq   #0,d2
        move.b  (a0,d0.w),d2
        btst    #0,d1
        bne.s   .gp_odd
        andi.w  #$0F,d2
        move.w  d2,d0
        rts
.gp_odd:
        lsr.w   #4,d2
        move.w  d2,d0
        rts

; cycle_tile_pin: d0=lvl, d1=x, d2=y -> cycles nibble 0->1->2->3->4->0
cycle_tile_pin:
        lea     MAP_PINS,a0
        lsl.w   #8,d0
        add.w   d0,d0
        lsl.w   #4,d2
        add.w   d2,d0
        move.w  d1,d2
        lsr.w   #1,d2
        add.w   d2,d0
        move.b  (a0,d0.w),d2
        btst    #0,d1
        bne.s   .cp_odd
        move.b  d2,d3
        andi.b  #$0F,d3
        addq.b  #1,d3
        cmpi.b  #5,d3
        blo.s   .cp_ev_ok
        moveq   #0,d3
.cp_ev_ok:
        andi.b  #$F0,d2
        or.b    d3,d2
        move.b  d2,(a0,d0.w)
        rts
.cp_odd:
        move.b  d2,d3
        lsr.b   #4,d3
        addq.b  #1,d3
        cmpi.b  #5,d3
        blo.s   .cp_od_ok
        moveq   #0,d3
.cp_od_ok:
        lsl.b   #4,d3
        andi.b  #$0F,d2
        or.b    d3,d2
        move.b  d2,(a0,d0.w)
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
        add.w   d6,d3
        lsl.w   #2,d3
        movea.l OFF_COL_PTRS(a4),a0
        movea.l (a0,d3.w),a0
        moveq   #0,d0
        move.b  (a0,d4.w),d0
        bra.s   .rtb_done
.oob:
        moveq   #-1,d0
.rtb_done:
        movem.l (sp)+,d1-d6/a0
        rts

; read_cur_tile: uses cur_col_base, d4=tx, d5=ty -> d0.b
read_cur_tile:
        move.w  cur_col_base,d0
        add.w   d4,d0
        lsl.w   #2,d0
        movea.l OFF_COL_PTRS(a4),a0
        movea.l (a0,d0.w),a0
        moveq   #0,d0
        move.b  (a0,d5.w),d0
        rts

; get_tile_first_obj: d0=tx, d1=ty (uses cur_col_base) -> d0.w = first oid ($FFFE if none)
get_tile_first_obj:
        movem.l d1-d3/a0-a1,-(sp)
        move.w  cur_col_base,d2
        add.w   d0,d2                   ; col index
        move.w  d2,d3
        lsl.w   #2,d3
        movea.l OFF_COL_PTRS(a4),a0
        movea.l (a0,d3.w),a0            ; col byte ptr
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
        move.w  d1,view_level
        bsr     clamp_target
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
        move.w  #11*20-1,d0
.th_lp:
        move.l  #$0000FFFF,(a0)+
        move.l  #$00000000,(a0)+
        dbf     d0,.th_lp
        move.w  #20-1,d0
.th_sep:
        move.l  #$FFFF0000,(a0)+
        move.l  #$00000000,(a0)+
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
        move.l  #$FFFF0000,(a0)+
        move.l  #$00000000,(a0)+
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
        beq.s   .rst_out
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
        subq.w  #1,d0
        mulu.w  #16*10,d0
        lea     pin_sprites,a2
        adda.w  d0,a2
        movea.l cur_tile_dst,a3
        bsr     blit_masked_16x16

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
        move.w  view_level,d0
        bsr     get_level_info
        move.w  d1,cur_lvl_w
        move.w  d2,cur_lvl_h
        move.w  d3,cur_col_base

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

        move.w  view_level,d0
        bsr     get_level_info
        move.w  d1,cur_lvl_w
        move.w  d2,cur_lvl_h
        move.w  d3,cur_col_base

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
        bsr.s   .plot_mask
        adda.w  d5,a0
        dbf     d4,.sv_lp
        bra.s   .sep_out
.sep_n:
        ; North edge (top 2 px, x=4..11)
        move.w  #$0FF0,d3
        bsr.s   .plot_mask
        adda.w  d5,a0
        bsr.s   .plot_mask
        bra.s   .sep_out
.sep_s:
        ; South edge (bottom 2 px, x=4..11)
        move.w  d5,d0
        mulu.w  #14,d0
        adda.w  d0,a0
        move.w  #$0FF0,d3
        bsr.s   .plot_mask
        adda.w  d5,a0
        bsr.s   .plot_mask
.sep_out:
        movem.l (sp)+,d0-d5/a0
        rts

.plot_mask:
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
.cp:
        move.b  (a1)+,(a0)+
        bne.s   .cp
        lea     hdr_buf+14,a0
        move.w  view_level,d0
        bsr     fmt_2dec
        lea     hdr_buf+20,a0
        move.w  OFF_PARTY_X(a4),d0
        bsr     fmt_2dec
        lea     hdr_buf+25,a0
        move.w  OFF_PARTY_Y(a4),d0
        bsr     fmt_2dec
        lea     hdr_buf+29,a0
        cmpi.w  #5,OFF_DARKNESS(a4)
        blt.s   .not_dark
        move.b  #'D',(a0)+
        move.b  #'A',(a0)+
        move.b  #'R',(a0)+
        move.b  #'K',(a0)+
        move.b  #'!',(a0)+
        rts
.not_dark:
        move.b  #' ',(a0)+
        move.b  #' ',(a0)+
        move.b  #' ',(a0)+
        move.b  #' ',(a0)+
        move.b  #' ',(a0)+
        rts

; build_hover_str: inspects hovered tile & fills ftr_buf (max 52 chars)
build_hover_str:
        movem.l d0-d7/a0-a3,-(sp)
        move.w  view_level,d0
        bsr     get_level_info
        move.w  d1,cur_lvl_w
        move.w  d2,cur_lvl_h
        move.w  d3,cur_col_base

        move.w  OFF_MOUSE_Y(a4),d5
        cmpi.w  #MAP_Y0,d5
        blt.w   .bh_default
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
        moveq   #34,d7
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
        tst.w   d0
        beq.s   .bh_done
        subq.w  #1,d0
        lsl.w   #2,d0
        lea     pin_lbl_ptrs(pc),a0
        movea.l (a0,d0.w),a0
        bsr     copy_str
.bh_done:
        clr.b   (a1)
        movem.l (sp)+,d0-d7/a0-a3
        rts

.bh_default:
        lea     ftr_buf,a1
        lea     ftr_default(pc),a0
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
        lea     CUST_CFG_MAP,a0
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
        bne.s   .pre_pass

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
        lea     CUST_CFG_SAV,a0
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
        lea     CUST_CFG_SAV,a0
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
        move.w  #$2300,sr               ; keep Timer A sound & IKBD live during Blitter work
        jsr     (a1)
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

clear_map_arrays:
        movem.l d0/a0,-(sp)
        lea     MAP_VISITED,a0
        move.w  #(DMMAP_DATA_LEN/4)-1,d0
.cma_lp:
        clr.l   (a0)+
        dbf     d0,.cma_lp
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
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        bne.s   .ms_std
        tst.b   CUST_CFG_MAP
        beq.s   .ms_std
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

; Hook 8: map_newgame_hook (A5+$1E752) — clear map state & optional DMIMPORT.TMP party carry-over
map_newgame_hook:
        jsr     $0354(a5)               ; displaced instructions FIRST
        jsr     $02BE(a5)
        movem.l d0-d7/a0-a6,-(sp)
        bsr     clear_map_arrays
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        bne.w   .ng_done
        tst.w   CUST_CFG_IMP
        beq.w   .ng_done
        clr.w   CUST_CFG_IMP            ; one-shot on NewGame

        ; Read FILES\DMIMPORT.TMP into MAP_FB ($0B2000, idle during NewGame)
        lea     haga_pblk,a0
        move.l  #MAP_FB,(a0)
        clr.l   4(a0)
        move.l  #8192,8(a0)
        clr.w   $0C(a0)                 ; read
        lea     $0E(a0),a1
        lea     dmimport_fname(pc),a2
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
        move.w  #$FFFF,$30(a3)          ; full redraw bitmask incl. bit 15 (both hands)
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
        lea     MAP_FB,a1
        clr.l   (a1)
        clr.l   4(a1)
        clr.l   8(a1)
        clr.l   12(a1)
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        bne.s   .lg_std
        tst.b   CUST_CFG_MAP
        beq.s   .lg_std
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
        cmpi.l  #DMMAP_FILE_LEN,d0
        bne.s   .lg_clear
        cmpi.l  #'DMM1',(a1)
        bne.s   .lg_clear
        cmpi.w  #1,4(a1)
        bne.s   .lg_clear
        move.l  OFF_GAME_TICK(a4),d1
        cmp.l   8(a1),d1
        bne.s   .lg_clear
        move.l  12(a1),lvl_visited_mask
        lea     16(a1),a0
        lea     MAP_VISITED,a2
        move.w  #(DMMAP_DATA_LEN/4)-1,d0
.lg_cp:
        move.l  (a0)+,(a2)+
        dbf     d0,.lg_cp
        move.l  #$FFFFFFFF,prev_state_id
        bra.s   .lg_done
.lg_clear:
        bsr     clear_map_arrays
.lg_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; Hook 10: map_title_credit_hook (A5+$1EEF8) — discreet recessed credit plaque on Entrance screen
map_title_credit_hook:
        movem.l d0-d7/a0-a3,-(sp)
        movea.l OFF_SCREEN_PTR(a4),a3
        ; Clear subtle black recessed box x=42..169, y=191..198 on lower stone threshold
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
        ; Draw native FTL-style carved stone CAMPAIGN and EDITOR options on right pillar
        movea.l OFF_SCREEN_PTR(a4),a3
        bsr     door_clear_stone_bricks

        ; CAMPAIGN (Brick 3: y=102..139)
        move.w  #244,d0
        move.w  #111,d1
        lea     gem_pal_amber(pc),a0
        bsr     door_draw_gem_ftl
        move.w  #260,d0
        move.w  #114,d1
        lea     s_door_campaign(pc),a0
        bsr     door_draw_runic_str

        ; EDITOR (Brick 4: y=140..165)
        move.w  #244,d0
        move.w  #144,d1
        lea     gem_pal_silver(pc),a0
        bsr     door_draw_gem_ftl
        move.w  #260,d0
        move.w  #147,d1
        lea     s_door_editor(pc),a0
        bsr     door_draw_runic_str

        ; Draw active custom campaign badge if CUST_CFG_ADDR == 'DMCC'
        cmpi.l  #'DMCC',CUST_CFG_ADDR
        bne.s   .cr_no_badge
        tst.b   CUST_CFG_DUN
        beq.s   .cr_no_badge
        bsr     door_draw_badge
.cr_no_badge:

        ; Activate extended hitbox table (adds $CB CAMPAIGN and $CC EDITOR)
        move.l  #door_hitbox_tbl,OFF_HITBOX_PTR(a4)

        movem.l (sp)+,d0-d7/a0-a3
        pea     -$168(a4)               ; displaced Entrance palette fade
        movea.l dm_set_palette(pc),a0
        jsr     (a0)
        addq.l  #4,sp
        rts

; ============================================================================
; Hook 11: map_door_click_hook (A5+$1A8E4) — handle $CA/$CB/$CC on Door screen
; Returns d0.w = 1 if handled (jumps to click dispatcher exit), 0 otherwise
; ============================================================================
map_door_click_hook:
        cmpi.w  #$00CA,d6               ; CREDITS (original)
        bne.s   .mdc_cb
        jsr     $059A(a5)
        moveq   #1,d0
        rts
.mdc_cb:
        cmpi.w  #$00CB,d6               ; CAMPAIGN -> DMEDIT.PRG -C
        bne.s   .mdc_cc
        move.w  #11,door_exit_rc
        pea     door_exit_sup(pc)
        move.w  #$4D4E,-(sp)
        trap    #1
        addq.l  #6,sp
        moveq   #1,d0
        rts
.mdc_cc:
        cmpi.w  #$00CC,d6               ; EDITOR -> DMEDIT.PRG -E
        bne.s   .mdc_no
        move.w  #10,door_exit_rc
        pea     door_exit_sup(pc)
        move.w  #$4D4E,-(sp)
        trap    #1
        addq.l  #6,sp
        moveq   #1,d0
        rts
.mdc_no:
        moveq   #0,d0
        rts

; Supervisor clean exit via HAGA entry[5] (+$1806) -> haga_exit_tramp -> loop_ctrl_pterm
door_exit_sup:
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

; door_get_px: a3=screen, d0.w=x, d1.w=y -> d4.w=color (0..15)
; (clobbers d2,d3,d6,d7,a2)
door_get_px:
        moveq   #0,d4
        cmpi.w  #320,d0
        bhs.s   .dgp_r
        cmpi.w  #200,d1
        bhs.s   .dgp_r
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
        move.w  (a2),d3
        and.w   d2,d3
        beq.s   .dgp1
        bset    #0,d4
.dgp1:  move.w  2(a2),d3
        and.w   d2,d3
        beq.s   .dgp2
        bset    #1,d4
.dgp2:  move.w  4(a2),d3
        and.w   d2,d3
        beq.s   .dgp3
        bset    #2,d4
.dgp3:  move.w  6(a2),d3
        and.w   d2,d3
        beq.s   .dgp_r
        bset    #3,d4
.dgp_r: rts

; door_is_stone: tests d4.w in {4, 8, 10, 11}; returns Z=0 if stone, Z=1 if not
door_is_stone:
        cmpi.w  #4,d4
        beq.s   .dis_y
        cmpi.w  #8,d4
        beq.s   .dis_y
        cmpi.w  #10,d4
        beq.s   .dis_y
        cmpi.w  #11,d4
        beq.s   .dis_y
        moveq   #0,d2
        rts
.dis_y: moveq   #1,d2
        rts

; door_clear_stone_bricks: a3=screen
; Restores weathered sandstone on Bricks 3 (y=102..139) and 4 (y=140..165)
; by sampling FTL's own clean Brick 2 sandstone (x=242..301, y=67..101).
door_clear_stone_bricks:
        movem.l d0-d7/a0-a2,-(sp)

        ; ---- Brick 3: y=102..139, x=240..319 (preserve ivy on x>=315) ----
        move.w  #102,d1                 ; dst_y
.b3_y:
        move.w  #240,d0                 ; dst_x
.b3_x:
        movem.w d0-d1,-(sp)
        cmpi.w  #315,d0
        blt.s   .b3_not_vine
        bsr     door_get_px
        cmpi.w  #5,d4
        beq.w   .b3_skip
        cmpi.w  #6,d4
        beq.w   .b3_skip
        cmpi.w  #7,d4
        beq.w   .b3_skip
        movem.w (sp),d0-d1
.b3_not_vine:
        cmpi.w  #103,d1
        bgt.s   .b3_body
        ; Top bright sandstone bevel y=102..103: only replace ivy (5,6,7)
        bsr     door_get_px
        cmpi.w  #5,d4
        beq.s   .b3_top_rep
        cmpi.w  #6,d4
        beq.s   .b3_top_rep
        cmpi.w  #7,d4
        bne.w   .b3_skip
.b3_top_rep:
        move.w  (sp),d0
        subi.w  #240,d0
        ext.l   d0
        divu.w  #60,d0
        swap    d0
        addi.w  #242,d0
        move.w  2(sp),d1
        subi.w  #102,d1
        addi.w  #67,d1
        bsr     door_get_px
        bsr     door_is_stone
        bne.s   .b3_wr
        moveq   #4,d4
        bra.s   .b3_wr

.b3_body:
        cmpi.w  #136,d1
        bgt.s   .b3_mortar
        ; Weathered sandstone body y=104..136
        move.w  2(sp),d5
        subi.w  #104,d5
        ext.l   d5
        divu.w  #9,d5                   ; low=q, high=r
        move.w  d5,d3                   ; q = (y-104)/9
        swap    d5                      ; r = (y-104)%9
        addi.w  #69,d5                  ; src_y
        mulu.w  #17,d3
        move.w  (sp),d0
        subi.w  #240,d0
        add.w   d3,d0
        ext.l   d0
        divu.w  #60,d0
        swap    d0
        addi.w  #242,d0                 ; src_x
        move.w  d5,d1                   ; src_y
        bsr     door_get_px
        bsr     door_is_stone
        bne.s   .b3_wr
        moveq   #10,d4
        bra.s   .b3_wr

.b3_mortar:
        ; Mortar 3-4: y=137..139 sampled from y=99..101
        move.w  (sp),d0
        subi.w  #240,d0
        ext.l   d0
        divu.w  #60,d0
        swap    d0
        addi.w  #242,d0
        move.w  2(sp),d1
        subi.w  #137,d1
        addi.w  #99,d1
        bsr     door_get_px
        bsr     door_is_stone
        bne.s   .b3_wr
        moveq   #8,d4
        cmpi.w  #139,2(sp)
        bne.s   .b3_wr
        moveq   #11,d4

.b3_wr:
        movem.w (sp),d0-d1
        bsr     door_put_px
.b3_skip:
        movem.w (sp)+,d0-d1
        addq.w  #1,d0
        cmpi.w  #319,d0
        ble.w   .b3_x
        addq.w  #1,d1
        cmpi.w  #139,d1
        ble.w   .b3_y

        ; ---- Brick 4: y=140..165, organic ivy & rock fringe (preserve vine/rock on x>=306) ----
        lea     brick4_bot_y(pc),a0
        move.w  #140,d1                 ; dst_y
.b4_y:
        move.w  #319,d5                 ; x_max (vine/rock mask handles organic right edge)
        move.w  #240,d0                 ; dst_x
.b4_x:
        cmp.w   d5,d0
        bgt.w   .b4_ny
        ; Look up organic bottom contour y for (x-240)>>2 (clamped 0..15)
        move.w  d0,d7
        subi.w  #240,d7
        lsr.w   #2,d7
        cmpi.w  #15,d7
        ble.s   .b4_ci
        moveq   #15,d7
.b4_ci: moveq   #0,d6
        move.b  (a0,d7.w),d6
        cmp.w   d6,d1
        bgt.w   .b4_nx                  ; preserve lower ivy bush

        movem.w d0-d1/d5,-(sp)
        move.l  a0,-(sp)
        cmpi.w  #306,d0
        blt.s   .b4_not_edge
        bsr     door_get_px
        cmpi.w  #5,d4
        beq.w   .b4_skip
        cmpi.w  #6,d4
        beq.w   .b4_skip
        cmpi.w  #7,d4
        beq.w   .b4_skip
        cmpi.w  #0,d4
        beq.w   .b4_skip
        cmpi.w  #1,d4
        beq.w   .b4_skip
        cmpi.w  #2,d4
        beq.w   .b4_skip
        cmpi.w  #12,d4
        beq.w   .b4_skip
        cmpi.w  #13,d4
        beq.w   .b4_skip
        movem.w 4(sp),d0-d1
.b4_not_edge:
        cmpi.w  #141,d1
        bgt.s   .b4_body
        ; Top bright sandstone bevel y=140..141
        subi.w  #240,d0
        ext.l   d0
        divu.w  #60,d0
        swap    d0
        addi.w  #242,d0
        subi.w  #140,d1
        addi.w  #67,d1
        bsr     door_get_px
        bsr     door_is_stone
        bne.s   .b4_wr
        moveq   #4,d4
        bra.s   .b4_wr

.b4_body:
        ; src_y = 69 + ((y - 142 + 4) % 9)
        ; src_x = 242 + ((x - 240 + ((y - 142)/9)*23 + 11) % 60)
        move.w  d1,d5
        subi.w  #142,d5
        move.w  d5,d3
        ext.l   d3
        divu.w  #9,d3                   ; q = (y-142)/9
        addq.w  #4,d5
        ext.l   d5
        divu.w  #9,d5
        swap    d5
        addi.w  #69,d5                  ; src_y
        mulu.w  #23,d3
        subi.w  #240,d0
        add.w   d3,d0
        addi.w  #11,d0
        ext.l   d0
        divu.w  #60,d0
        swap    d0
        addi.w  #242,d0                 ; src_x
        move.w  d5,d1
        bsr     door_get_px
        bsr     door_is_stone
        bne.s   .b4_wr
        moveq   #10,d4

.b4_wr:
        movea.l (sp),a0
        movem.w 4(sp),d0-d1
        bsr     door_put_px
.b4_skip:
        movea.l (sp)+,a0
        movem.w (sp)+,d0-d1/d5
.b4_nx:
        addq.w  #1,d0
        bra.w   .b4_x
.b4_ny:
        addq.w  #1,d1
        cmpi.w  #165,d1
        ble.w   .b4_y

        movem.l (sp)+,d0-d7/a0-a2
        rts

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

; door_draw_gem_ftl: a3=screen, d0.w=x0, d1.w=y0, a0=pal2 (body, dark)
; Draws exact FTL 14x14 recessed stone-socket diamond gem (matching ENTER/RESUME)
door_draw_gem_ftl:
        movem.l d0-d7/a0-a2,-(sp)
        move.w  d0,-(sp)                ; x0 at 2(sp)
        move.w  d1,-(sp)                ; y0 at 0(sp)
        lea     ftl_gem_14x14(pc),a1
        moveq   #0,d5                   ; row 0..13
.dgf_y:
        moveq   #0,d6                   ; col 0..13
.dgf_x:
        moveq   #0,d4
        move.b  (a1)+,d4
        beq.s   .dgf_nx                 ; 0 = transparent
        cmpi.w  #1,d4
        bne.s   .dgf_c2
        moveq   #11,d4                  ; 1 = stone dark (11)
        bra.s   .dgf_pl
.dgf_c2: cmpi.w #2,d4
        bne.s   .dgf_c3
        moveq   #8,d4                   ; 2 = stone mid (8)
        bra.s   .dgf_pl
.dgf_c3: cmpi.w #3,d4
        bne.s   .dgf_c4
        moveq   #4,d4                   ; 3 = stone light (4)
        bra.s   .dgf_pl
.dgf_c4: cmpi.w #4,d4
        bne.s   .dgf_c5
        moveq   #0,d4                   ; 4 = black outline (0)
        bra.s   .dgf_pl
.dgf_c5: cmpi.w #5,d4
        bne.s   .dgf_c6
        moveq   #15,d4                  ; 5 = white specular glint (15)
        bra.s   .dgf_pl
.dgf_c6: cmpi.w #6,d4
        bne.s   .dgf_c7
        moveq   #0,d4
        move.b  (a0),d4                 ; 6 = gem body
        bra.s   .dgf_pl
.dgf_c7:
        moveq   #0,d4
        move.b  1(a0),d4                ; 7 = gem dark facet
.dgf_pl:
        move.w  2(sp),d0
        add.w   d6,d0
        move.w  (sp),d1
        add.w   d5,d1
        movem.w d5-d6,-(sp)
        movem.l a0-a1,-(sp)
        bsr     door_put_px
        movem.l (sp)+,a0-a1
        movem.w (sp)+,d5-d6
.dgf_nx:
        addq.w  #1,d6
        cmpi.w  #14,d6
        blt.s   .dgf_x
        addq.w  #1,d5
        cmpi.w  #14,d5
        blt.s   .dgf_y
        addq.l  #4,sp
        movem.l (sp)+,d0-d7/a0-a2
        rts

; door_draw_runic_str: a3=screen, a0=NUL-term ASCII, d0.w=x, d1.w=y
; Draws 8px-tall 2bpp FTL chiselled runic text transparently onto sandstone
door_draw_runic_str:
        movem.l d0-d7/a0-a2,-(sp)
        move.w  d0,d5                   ; cur_x
        move.w  d1,d6                   ; base_y
.drs_ch:
        moveq   #0,d0
        move.b  (a0)+,d0
        beq.w   .drs_done
        lea     runic_font_tbl(pc),a1
.drs_find:
        move.b  (a1),d1
        beq.s   .drs_sp                 ; end of table -> advance
        cmp.b   d1,d0
        beq.s   .drs_got
        lea     18(a1),a1               ; 2B header + 8*2B rows
        bra.s   .drs_find
.drs_sp:
        addq.w  #4,d5
        bra.s   .drs_ch
.drs_got:
        moveq   #0,d7
        move.b  1(a1),d7                ; glyph width
        addq.l  #2,a1                   ; -> 8 row words
        moveq   #0,d2                   ; row 0..7
.drs_row:
        move.w  (a1)+,d3                ; 16 bits = 8 x 2bpp MSB-first
        moveq   #0,d4                   ; col 0..width-1 (temp)
        movem.w d4-d7,-(sp)
        move.w  d7,-(sp)                ; save width at (sp)
        moveq   #0,d7                   ; col idx
.drs_col:
        cmp.w   (sp),d7
        bge.s   .drs_col_done
        rol.w   #2,d3
        move.w  d3,d4
        andi.w  #3,d4
        beq.s   .drs_np
        cmpi.w  #3,d4
        bne.s   .drs_pal_ok
        moveq   #15,d4                  ; 3 -> color 15 ($777 lit lip)
.drs_pal_ok:
        move.w  d5,d0
        add.w   d7,d0
        move.w  d6,d1
        add.w   d2,d1
        movem.w d2-d3/d5-d7,-(sp)
        movem.l a0-a1,-(sp)
        bsr     door_put_px
        movem.l (sp)+,a0-a1
        movem.w (sp)+,d2-d3/d5-d7
.drs_np:
        addq.w  #1,d7
        bra.s   .drs_col
.drs_col_done:
        addq.l  #2,sp                   ; pop width
        movem.w (sp)+,d4-d7
        addq.w  #1,d2
        cmpi.w  #8,d2
        blt.s   .drs_row
        add.w   d7,d5
        addq.w  #1,d5                   ; +1 px inter-letter gap
        bra.w   .drs_ch
.drs_done:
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

        ; Center basename across Brick 3 (x = 242 + (72 - d7*6) / 2, y = 127)
        mulu.w  #6,d7
        move.w  #72,d0
        sub.w   d7,d0
        asr.w   #1,d0
        addi.w  #242,d0
        move.w  #127,d1
        lea     door_badge_buf,a0
        moveq   #1,d4                   ; dark carved groove ($333)
        bsr     door_draw_str
        addq.w  #1,d0
        addq.w  #1,d1
        moveq   #15,d4                  ; bright lit lip ($777)
        bsr     door_draw_str
.ddb_done:
        movem.l (sp)+,d0-d7/a0-a2
        rts

; ============================================================================
; Data & Assets
; ============================================================================
        even
map_palette:
        dc.w    $0653,$0542,$0210,$0321,$0432,$0764,$0742,$0520
        dc.w    $0111,$0445,$0667,$0047,$0067,$0710,$0760,$0776

db_rec_sizes:
        dc.b    4,6,4,8,16,4,4,4,4,8,4,0,0,0,8,4
dir_dx: dc.b    0,1,0,-1
dir_dy: dc.b    -1,0,1,0

hdr_tmpl:      dc.b "DUNGEON MAP  L00  X:00 Y:00        M:EXIT",0
ftr_default:   dc.b "DRAG/ARROWS:PAN  RCLICK:PIN  [ ]:FLR  M:EXIT",0
dmmap_fname:   dc.b "DMMAP.DAT",0,0,0,0,0
dmimport_fname: dc.b "DMIMPORT.TMP",0,0
credit_text:   dc.b "v1.0 enhanced by dad_prg",0
credit_chars:  dc.b " .01_abcdeghnprvy",0
credit_font:
        dc.b    %0000,%0000,%0000,%0000,%0000,%0000    ; ' '
        dc.b    %0000,%0000,%0000,%0000,%1000,%0000    ; '.'
        dc.b    %0110,%1001,%1001,%1001,%0110,%0000    ; '0'
        dc.b    %0100,%1100,%0100,%0100,%1110,%0000    ; '1'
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
s_door_campaign: dc.b "CAMPAIGN",0
s_door_editor:   dc.b "EDITOR",0
gem_pal_amber:   dc.b 3,14
gem_pal_silver:  dc.b 13,1
brick4_bot_y:
        dc.b    164,165,164,162,164,166,165,163
        dc.b    162,164,165,163,161,162,160,159
ftl_gem_14x14:
        dc.b    0,0,0,0,0,0,1,1,0,0,0,2,0,0
        dc.b    0,0,0,0,0,1,4,4,2,0,0,2,3,0
        dc.b    0,0,0,0,1,4,5,6,4,2,2,3,0,0
        dc.b    0,0,1,1,4,5,5,6,6,4,2,3,0,0
        dc.b    0,1,1,4,5,5,5,6,6,6,4,2,0,0
        dc.b    0,1,4,5,5,5,6,6,6,6,6,4,2,0
        dc.b    1,4,5,5,5,6,6,6,6,6,6,6,4,3
        dc.b    1,4,6,6,6,6,6,6,6,7,7,7,4,3
        dc.b    0,2,4,6,6,6,6,6,7,7,7,4,3,0
        dc.b    0,0,2,4,6,6,6,7,7,7,4,3,3,3
        dc.b    0,0,0,2,4,6,6,7,7,4,3,3,0,0
        dc.b    0,0,0,0,2,4,6,7,4,3,0,0,0,0
        dc.b    0,0,0,0,0,2,4,4,3,0,0,0,0,0
        dc.b    0,0,0,0,0,0,3,3,0,0,0,0,0,0
        even
runic_font_tbl:
        dc.b    'E',7
        dc.w    $009C,$097C,$97C0,$555C,$D7FC,$3D40,$03DC,$003C
        dc.b    'R',7
        dc.w    $5800,$7580,$7F5C,$75F0,$5F00,$7580,$7F5C,$F0FC
        dc.b    'T',7
        dc.w    $555C,$F7FC,$0700,$0700,$0700,$0700,$0700,$0F00
        dc.b    'N',7
        dc.w    $701C,$5C1C,$771C,$7DDC,$735C,$70DC,$701C,$F03C
        dc.b    'M',7
        dc.w    $709C,$5E5C,$75DC,$7F1C,$701C,$701C,$701C,$F03C
        dc.b    'C',6
        dc.w    $0270,$25F0,$97C0,$5F00,$D700,$3D40,$0F70,$00F0
        dc.b    'A',6
        dc.w    $09C0,$1770,$7070,$5570,$7FF0,$7070,$7070,$F0F0
        dc.b    'P',6
        dc.w    $5800,$7580,$7F70,$75F0,$5F00,$7000,$7000,$F000
        dc.b    'I',4
        dc.w    $5700,$DF00,$1C00,$1C00,$1C00,$1C00,$5700,$FF00
        dc.b    'G',6
        dc.w    $0270,$25F0,$97C0,$5D70,$DF70,$3C70,$3570,$0FF0
        dc.b    'D',6
        dc.w    $5600,$7D40,$7070,$7070,$7070,$7170,$57C0,$FF00
        dc.b    'O',7
        dc.w    $0970,$17DC,$701C,$701C,$701C,$701C,$3570,$0FF0
        dc.b    0,0
        even
door_hitbox_tbl:
        dc.w    $00C8,244,298, 45, 58,2 ; ENTER
        dc.w    $00C9,244,298, 76, 93,2 ; RESUME
        dc.w    $00CA,248,293,187,199,2 ; CREDITS
        dc.w    $00CB,242,315,108,134,2 ; CAMPAIGN
        dc.w    $00CC,242,310,142,162,2 ; EDITOR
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
s_pin1:        dc.b " [?]",0
s_pin2:        dc.b " [KEY]",0
s_pin3:        dc.b " [STASH]",0
s_pin4:        dc.b " [DANGER]",0
        even
pin_lbl_ptrs:
        dc.l    s_pin1,s_pin2,s_pin3,s_pin4

        include "dmmap_assets.inc"

; ============================================================================
; Runtime Variables
; ============================================================================
        even
dm_vbl_cont:      dc.l  0
dm_vbl_tail:      dc.l  0
dm_set_palette:   dc.l  0
haga_base:        dc.l  0
orig_trap1:       dc.l  0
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
vbl_scroll_flag:  dc.b  0
live_refresh_cnt: dc.b  0
cust_in_haga:     dc.b  0
imp_ui_pending:   dc.b  0
        even
hdr_buf:          ds.b  48
ftr_buf:          ds.b  64
cust_dun_len:     dc.l  0
cust_dun_pos:     dc.l  0
cust_sav_len:     dc.l  0
cust_sav_pos:     dc.l  0
haga_pblk:        ds.b  28
cust_pblk:        ds.b  28
door_badge_buf:   ds.b  16
cursor_bg:        ds.b  256
        even
dmmap_end:
