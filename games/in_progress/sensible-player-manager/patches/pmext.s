; ---------------------------------------------------------------------------
; Player Manager v1.3 — External Resident Overlay (FILES/PMEXT.BIN)
; Loaded ONCE at boot into $16c000..$173fff (32 KB free RAM above STE arena
; $0d0000..$16a000 and well below 2 MB screen/HAGA $1f0000..$1fffff).
;
; Keeps FILES/PMLA at its exact original 79,409-byte HAGA ceiling with ~3 KB
; of free slack while giving v1.2/v1.3 (multi-country + 1-4P hotseat) 32 KB!
; ---------------------------------------------------------------------------

        include "build/tmp/pm_base_syms.inc"

        org     $16c000

; Fixed ABI Jump Table ($16c000..$16c03f)
ext_j_init:     bra.w   init_countries_12       ; $16c000
ext_j_apply:    bra.w   apply_country_pack      ; $16c004
ext_j_picker:   bra.w   country_picker_12       ; $16c008
ext_j_newgame:  bra.w   hs_new_game_13          ; $16c00c
ext_j_mmenu:    bra.w   hs_matchday_btn_13      ; $16c010
ext_j_match:    bra.w   hs_match_pre_13         ; $16c014
ext_j_postm:    bra.w   hs_match_post_13        ; $16c018
ext_j_save:     bra.w   hs_post_save_13         ; $16c01c
ext_j_load:     bra.w   hs_post_load_13         ; $16c020
ext_j_scr4:     bra.w   hs_after_scr4_13        ; $16c024
ext_j_kits:     bra.w   hs_get_player_kits      ; $16c028
ext_j_ko2_fit:  bra.w   v14_apply_ko2_fatigue   ; $16c02c
ext_j_wkend:    bra.w   v14_week_end_update     ; $16c030
ext_j_reset14:  bra.w   v14_reset_all           ; $16c034
ext_j_awards:   bra.w   v14_season_awards       ; $16c038
                ds.b    $16c040-*

; Fixed Shared State Block ($16c040..$16c05f) — read by micro_opt/league92/ko2_bridge/ui_fast
lg_pack_ptr:    dc.l    0                       ; $16c040
cur_country_id: dc.w    0                       ; $16c044
cur_num_divs:   dc.w    4                       ; $16c046
cur_total_teams: dc.w   92                      ; $16c048
cur_promo_mode: dc.b    0                       ; $16c04a
cur_curr_mode:  dc.b    0                       ; $16c04b
lg_pack_loaded: dc.b    0                       ; $16c04c
hs_num_players: dc.b    1                       ; $16c04d (1..4)
hs_cur_p:       dc.b    0                       ; $16c04e (0..hs_num_players-1)
hs_in_matchday: dc.b    0                       ; $16c04f (1 while inside Match Day loop)
                ds.b    $16c060-*

; Extended v1.4/v1.5 ABI Jump Table ($16c060..$16c07f)
ext_j_scorers:  bra.w   v14_top_scorers_screen  ; $16c060
ext_j_honours:  bra.w   v14_honours_screen      ; $16c064
ext_j_divclk:   bra.w   v14_div_row_click       ; $16c068
ext_j_form:     bra.w   v14_draw_club_form      ; $16c06c
ext_j_scr3:     bra.w   v15_scr3_menu           ; $16c070
                ds.b    $16c080-*

        include "patches/countries.s"
        include "patches/hotseat.s"
        include "patches/season14.s"
        even
pmext_end:
