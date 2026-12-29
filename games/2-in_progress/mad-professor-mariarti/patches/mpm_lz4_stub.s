; Position-independent MC68000 in-place LZ4 self-unpacking GEMDOS PRG stub
; Used for the single-disk 720 KB floppy release (AUTO\MARIARTI.PRG).
;
; Assembled with: vasmm68k_mot -Fbin -m68000 -o build/mpm_lz4_stub.bin patches/mpm_lz4_stub.s
; Followed immediately in the PRG text segment by the 24-byte header (stub_hdr)
; and the raw LZ4 block compressed payload (text + data + reloc).
;
; Header layout at stub_hdr (24 bytes, appended by tools/mkfloppy.py):
;   +0x00: orig_text_sz.l   (unpacked PRG text length)
;   +0x04: orig_data_sz.l   (unpacked PRG data length, 0)
;   +0x08: orig_bss_sz.l    (unpacked PRG bss length)
;   +0x0c: comp_sz.l        (LZ4 block compressed byte length)
;   +0x10: raw_sz.l         (orig_text + orig_data + orig_reloc length)
;   +0x14: margin.l         (verified overlap margin in bytes)

stub_entry:
        movea.l 4(a7),a6                ; basepage pointer (kept untouched at 4(a7)!)
        lea     $100(a6),a4             ; a4 = dest_base (p_tbase)
        lea     stub_hdr(pc),a0
        move.l  (a0)+,d4                ; d4 = orig_text_sz
        move.l  (a0)+,d5                ; d5 = orig_data_sz
        move.l  (a0)+,d6                ; d6 = orig_bss_sz
        move.l  (a0)+,d3                ; d3 = comp_sz
        move.l  (a0)+,d2                ; d2 = raw_sz
        move.l  (a0)+,d1                ; d1 = margin
        ; a0 now points to compressed data start (stub_data)

        ; Compute safe work address strictly above both depack buffer and unpacked BSS
        move.l  d2,d7
        add.l   d1,d7                   ; d7 = raw_sz + margin
        move.l  d4,d0
        add.l   d5,d0
        add.l   d6,d0                   ; d0 = orig_text + orig_data + orig_bss
        cmp.l   d7,d0
        ble.s   .top_ok
        move.l  d0,d7
.top_ok:
        addq.l  #3,d7
        and.l   #$fffffffc,d7
        lea     0(a4,d7.l),a5           ; a5 = safe destination for depack_code

        ; Compute compressed stream source/dest endpoints for backwards copy
        lea     0(a0,d3.l),a2           ; a2 = comp_src_end
        move.l  d2,d0
        add.l   d1,d0
        sub.l   d3,d0                   ; d0 = raw_sz + margin - comp_sz
        lea     0(a4,d0.l),a1           ; a1 = comp_dst_start
        lea     0(a1,d3.l),a3           ; a3 = comp_dst_end

        ; Copy position-independent depack_code..depack_end to a5
        move.l  a5,-(a7)
        lea     depack_code(pc),a0
        move.w  #((depack_end-depack_code+3)/4)-1,d0
.cp_stub:
        move.l  (a0)+,(a5)+
        dbra    d0,.cp_stub
        movea.l (a7)+,a5

        ; Jump to relocated depacker
        ; Entry regs: a1=comp_dst_start, a2=comp_src_end, a3=comp_dst_end,
        ;             a4=dest_base, a6=basepage,
        ;             d3=comp_sz, d4=orig_text_sz, d5=orig_data_sz, d6=orig_bss_sz
        jmp     (a5)

; ============================================================================
; Position-independent depacker + relocator + BSS clear + 030 cache flush
; Runs strictly above dest_base + max(raw_sz + margin, orig_text+data+bss).
; ============================================================================
        even
depack_code:
        ; 1) Copy compressed bytes backwards from a2 (src_end) to a3 (dst_end)
        move.l  d3,d0
        beq.s   .dp_go
        movea.l a3,a5
.cp_back:
        move.b  -(a2),-(a5)
        subq.l  #1,d0
        bne.s   .cp_back

        ; 2) Standard LZ4 block depack: a1 (in) -> a0 (out = dest_base), stop at a1 >= a3
.dp_go:
        movea.l a4,a0
.lz_tok:
        cmpa.l  a3,a1
        bhs.s   .lz_done
        moveq   #0,d0
        move.b  (a1)+,d0                ; token: hi=lit_len, lo=match_len-4
        move.w  d0,d1
        lsr.w   #4,d1                   ; d1 = literal length
        beq.s   .lz_chk_end
        cmp.w   #15,d1
        bne.s   .lz_lit_cp
        bsr.s   .lz_ext
.lz_lit_cp:
        move.b  (a1)+,(a0)+
        subq.l  #1,d1
        bne.s   .lz_lit_cp

.lz_chk_end:
        cmpa.l  a3,a1
        bhs.s   .lz_done

        ; Read 16-bit little-endian match offset
        moveq   #0,d2
        move.b  (a1)+,d2
        moveq   #0,d7
        move.b  (a1)+,d7
        lsl.w   #8,d7
        or.w    d7,d2
        movea.l a0,a5
        suba.l  d2,a5                   ; a5 = match source pointer

        ; Match length = (token & 15) + 4 (+ ext if == 15)
        moveq   #15,d1
        and.w   d0,d1
        cmp.w   #15,d1
        bne.s   .lz_m4
        bsr.s   .lz_ext
.lz_m4:
        addq.l  #4,d1
.lz_m_cp:
        move.b  (a5)+,(a0)+
        subq.l  #1,d1
        bne.s   .lz_m_cp
        bra.s   .lz_tok

; Add extended LZ4 length bytes to d1.l (uses d7.l)
.lz_ext:
        moveq   #0,d7
        move.b  (a1)+,d7
        add.l   d7,d1
        cmp.b   #255,d7
        beq.s   .lz_ext
        rts

.lz_done:
        ; 3) Apply GEMDOS relocation table at dest_base + orig_text + orig_data
        move.l  d4,d0
        add.l   d5,d0                   ; d0 = orig_text + orig_data
        lea     0(a4,d0.l),a0           ; a0 = reloc table ptr
        move.l  a4,d2                   ; d2 = runtime base address
        move.l  (a0)+,d1                ; first offset (long)
        beq.s   .rel_done
        lea     0(a4,d1.l),a5
        add.l   d2,(a5)
        moveq   #0,d1
.rel_lp:
        move.b  (a0)+,d1
        beq.s   .rel_done
        cmp.b   #1,d1
        bne.s   .rel_add
        adda.w  #254,a5
        bra.s   .rel_lp
.rel_add:
        adda.w  d1,a5
        add.l   d2,(a5)
        bra.s   .rel_lp
.rel_done:

        ; 4) Clear orig_bss bytes at dest_base + orig_text + orig_data
        lea     0(a4,d0.l),a0
        move.l  d6,d1
        beq.s   .bss_done
        move.l  d1,d2
        lsr.l   #2,d2
        beq.s   .bss_tail
.bss_l:
        clr.l   (a0)+
        subq.l  #1,d2
        bne.s   .bss_l
.bss_tail:
        andi.w  #3,d1
        beq.s   .bss_done
.bss_b:
        clr.b   (a0)+
        subq.w  #1,d1
        bne.s   .bss_b
.bss_done:

        ; 5) Update basepage fields (p_tbase..p_blen) so Mshrink() in PRG uses exact size
        move.l  a4,$08(a6)              ; p_tbase
        move.l  d4,$0c(a6)              ; p_tlen
        lea     0(a4,d4.l),a0
        move.l  a0,$10(a6)              ; p_dbase
        move.l  d5,$14(a6)              ; p_dlen
        lea     0(a0,d5.l),a0
        move.l  a0,$18(a6)              ; p_bbase
        move.l  d6,$1c(a6)              ; p_blen

        ; 6) Flush 68020/030+ I/D caches via Supexec (no-op on plain 68000)
        move.l  a4,-(a7)
        pea     .cache_flush(pc)
        move.w  #$26,-(a7)              ; XBIOS Supexec
        trap    #14
        addq.l  #6,a7
        movea.l (a7)+,a4

        ; 7) Hand off to unpacked PRG with original stack & basepage intact!
        jmp     (a4)

.cache_flush:
        move.l  $5a0.w,d0               ; _p_cookies
        beq.s   .cf_done
        movea.l d0,a0
.cf_lp:
        move.l  (a0)+,d1
        beq.s   .cf_done
        move.l  (a0)+,d2
        cmp.l   #'_CPU',d1
        bne.s   .cf_lp
        cmp.l   #20,d2
        blo.s   .cf_done
        dc.w    $4e7a,$0002             ; movec cacr,d0
        ori.w   #$0808,d0               ; CI | CD (68020/030 flush I+D caches)
        dc.w    $4e7b,$0002             ; movec d0,cacr
.cf_done:
        rts

        even
depack_end:
stub_hdr:
        ; 24-byte header + LZ4 block payload appended by tools/mkfloppy.py
