; name: pop_snd_stop
; default: yes
; prog: populous
; machine: ste, tt, falcon
; site: $16fb6
; orig: 51f900024990
; note: Companion to pop_snd: clears STE DMA loop/playback when the game stops a looping SFX ($16fb6).
;       Blob $b9300.

        org     $16fb6
        jmp     $b9300.l

        org     $b9300
sstop:  sf.b    $024990.l
        clr.b   $ffff8901.w             ; stop DMA playback
        rts
