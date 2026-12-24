# Dungeon Master

## Mission
Add a real-time, spoiler-safe scrollable parchment automap (hover-inspect, Hall of Champions mirror names, pins, pitch-blackness gating, DMMAP.DAT sidecar) to Dungeon Master v1.2 (DMHAGA) across ST, STE, Mega STE, TT030, and Falcon 030.

## Current goal
Phases 1-6 complete and verified across all 6 GEMDOS configs (st, ste, ste4, megaste, tt, falcon) with 1-pixel smooth scrolling plus ST/STE/Mega STE standalone ACSI .vhd SIGKILL crash-kill durability. Ready for Ryan's review (add to make_game_vhds.py / promote to 3-done).

## Issues
- TT030 standalone ACSI .vhd (stock HDDRIVER.SYS + PP HAGA/D15RF.FIC) hits a double bus error after Fclose(D15RF.FIC), even with CACR=$00000808. TT030 GEMDOS/folder launch passes cleanly.

## Work
- [done] launchers P1 | Create run*.sh + run_vhd.sh launcher suite and verify bash -n plus HATARI=echo dry runs.
- [done] re-map P1 | Unpack DMHAGA, map A4-relative dungeon/DB/TEXT/TimerB/save hooks, and decode all 14 floors plus 24 Hall of Champions mirrors from live STE RAM.
- [done] tt-falcon-boot P1 | Fixed via unpacked RUNME.TOS + tools/haga_68030.py + Falcon VIDEL ST-Low auto-switch + CACR=$00000808; TT030 (--mmu true) and Falcon 030 GEMDOS pass cleanly.
- [done] automap-core P1 | Real-time parchment automap modal (16x16 tiles, drag/arrow pan, floor switcher, zero-spoiler rules, pitch-blackness gating, relocated to $0BE000 above DMGAME.DAT staging buffer).
- [done] inspect-pins P2 | Zero-flicker hover-inspect bar with 68000 5-bit TEXT_DATA decoder (wall plaques + Hall of Champions mirrors truncated before stats) plus right-click pins.
- [done] sidecar-save P2 | FILES/DMMAP.DAT (17,936 B) via custom Trap #1 #$4D4D -> HAGA+$08 with game_tick validation and HAGA+$3900 Dfree() FAT flush; verified with SIGKILL + fsck.fat -n + cold-boot RESUME + vanilla/mismatch fallbacks.
- [done] multi-machine-gates P2 | Verified all 6/6 GEMDOS configs (st, ste, ste4, megaste, tt, falcon) plus 1 MB/4 MB STE & 2 MB Mega STE standalone .vhd cold boots.
- [done] ste-smooth-scroll P3 | 1-px smooth parchment scroll (non-HOG Blitter on STE/MSTE/Falcon via #$4D4E trampoline + 030 cache flush, CPU fallback on STfm/TT, 50 Hz glide, 1:1 drag); 5/5 lit L1 Blitter cases diffs=0 and 6/6 + Phase 5 VHD re-verified.

## History
- 2026-12-24 · ste-smooth-scroll · done · Added 1-px smooth scroll (DMMAP.BIN 14,224 B, non-HOG Blitter + STfm/TT CPU fallback, #$4D4E trampoline, ROW_STRIP/COL_STRIP, ghost-cursor fix); fixed fill_exposed_vstrip d3 clobber; passed verify_phase2.py 6/6 (lit L1 Blitter 5/5 diffs=0) and verify_phase5.py (A/A3/B1/B2/C1-C3 + ste1/megaste2 VHD).
- 2026-12-24 · re-map · done · Verified A4-relative dungeon pointers, DB0..DB15, TEXT_DATA, Timer B palette split ($b57e), DMGAME.DAT Save/Load ($285d2/$28f78), and decoded all 14 levels + 24 Hall of Champions mirrors via tools/dm_dump_map.py.
- 2026-12-24 · Promoted from 1-queue to 2-in_progress with locked-in real-time, zero-spoiler parchment automap spec.
