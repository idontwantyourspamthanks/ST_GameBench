; name: p4_hud_pfx_txt
; default: yes
; site: $4ed0
; orig: 4ef90002abd2
; phase: boot
; note: Whenever the game draws text inside the 3D window (y = $771e.w >= 58, e.g. sector/date
;       banners like "1 January" / "Mercy" or HUD messages), clear p4_hud_pfx_fill's clean-prefix
;       table KB[0..1] ($b4680) and p7_skip_render's VAL[0..1] ($b6000) so both buffers get a
;       full sky refill once the text expires (no lingering or flickering text in the sky).
KB      equ     $b4680
SKIPVAL equ     $b6000

        org     $4ed0
        jmp     $b9a00.l

        org     $b9a00
txthk:  cmpi.w  #58,$771e.w
        blt.s   .go
        clr.l   KB.l
        clr.l   SKIPVAL.l
.go:    jmp     $2abd2.l
