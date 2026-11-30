; =============================================================================
; Mouse Trap Enhanced: patch code appended after the original MOUSE.PRG TEXT.
; Built by tools/build_mousetrap.py (vasmm68k_mot -Ftos, -DPATCH_OFF=<offset>).
;
; ORIG+<offset> addresses the original code/variables (offsets as in the notes).
; The hook table must stay first: hook N is at patch start + 4*N (see HOOKS in
; build_mousetrap.py).
; =============================================================================

        section text

patch_start:
ORIG    equ     patch_start-PATCH_OFF

; ---- Hook table --------------------------------------------------------------
        bra.w   hook_frame_wait         ; [0] $1e6c frame wait

; ---- [0] Frame wait ($1e6c) --------------------------------------------------
; Original: wait until bit 1 of the VBL counter $18c is set (2 VBLs), clear it.
; Same behaviour for now; step 3 makes it 1 VBL.
hook_frame_wait:
.wait:  btst.b  #1,ORIG+$18d
        beq.s   .wait
        clr.w   ORIG+$18c
        rts
