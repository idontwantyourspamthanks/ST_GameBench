; Private diagnostic include, 68000 ST-low. Assemble in writable relocatable
; TEXT. Initialise st_screen (dedicated 32000 bytes, 256-aligned) and
; st_text (runtime TEXT base) before installing the four vectors.
        even
st_bus: move.b  #2,st_vector
        bra.s   st_fault
st_addr: move.b #3,st_vector
        bra.s   st_fault
st_ill: move.b  #4,st_vector
        bra.s   st_fault
st_linef: move.b #11,st_vector
st_fault:
        move.w  #$2700,sr
        movem.l d0-d7/a0-a6,st_regs
        move.l  sp,st_ssp
        move.l  usp,a0
        move.l  a0,st_usp
        lea     st_frame(pc),a0
        moveq   #2,d0
        cmpi.b  #4,st_vector
        bhs.s   st_copy
        moveq   #6,d0
st_copy:
        move.w  (sp)+,(a0)+
        dbra    d0,st_copy
        movea.l st_screen(pc),a0
        move.l  a0,d0
        lsr.l   #8,d0
        move.b  d0,$ffff8203.w
        lsr.w   #8,d0
        move.b  d0,$ffff8201.w
        ; STE only. Omit these three writes on plain ST.
        clr.b   $ffff820d.w
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        clr.w   $ffff8240.w
        move.w  #$777,$ffff8242.w
        lea     st_record(pc),a1
        moveq   #2,d2
st_band:
        moveq   #7,d1
st_line:
        movea.l a1,a2
        moveq   #19,d0
st_pixel:
        move.w  (a2)+,(a0)+
        clr.l   (a0)+
        clr.w   (a0)+
        dbra    d0,st_pixel
        dbra    d1,st_line
        movea.l a2,a1
        dbra    d2,st_band
        move.w  #7039,d0
st_blank:
        clr.l   (a0)+
        dbra    d0,st_blank
st_stop:
        bra.s   st_stop
st_screen: dc.l 0
st_record: dc.b 'ST1'
st_vector: dc.b 0
st_ssp: dc.l 0
st_regs: dcb.l 15,0
st_frame: dcb.w 8,0
st_usp: dc.l 0
st_text: dc.l 0
        dcb.b   28,0
