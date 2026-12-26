# Dungeon Master

## Mission
Add a real-time, spoiler-safe scrollable parchment automap (hover-inspect, Hall of Champions mirror names, pins, pitch-blackness gating, DMMAP.DAT sidecar) plus a standalone 68000 Dungeon Editor/Launcher (`DMEDIT.PRG`), party carry-over (`DMIMPORT.TMP`), and 720 KB Campaign Disk (`DM_Campaign_Disk.st` w/ `CRYPT.DUN`) to Dungeon Master v1.2 (`DMHAGA`) across ST, STE, Mega STE, TT030, and Falcon 030.

## Current goal
Phases 1-6 (automap + smooth scrolling + VHD durability) and Phases A-D (pure v1.2 custom dungeons, `CRYPT.DUN` + `DM_Campaign_Disk.st`, party carry-over w/ full HUD redraw, standalone `DMEDIT.PRG` Launcher & 10-tool Editor) complete and verified. Ready for Ryan's review (commit/push or promote to `3-done`).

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
- [done] custom-dungeons P2 | Pure Atari ST v1.2 `.DUN` lib (`tools/dm_dungeon_lib.py`, byte-exact `DRD[0:0x82A2]` `33,442 B`), `DMACTIVE.CFG` hook, isolated `.SAV`/`.MAP`, `DMIMPORT.TMP` carry-over w/ deferred full HUD redraw (`imp_ui_pending`), `DMMAP.BIN` = `16,006 B`.
- [done] campaign-disk P2 | Built `CRYPT.DUN` ("The Crypt of Ashes", `1,903 B`, 3 floors) and 720 KB FAT12 `build/DM_Campaign_Disk.st` (`737,280 B`); verified boot, mirror, pad, hidden switch, isolated floppy save/resume, and `HALK` carry-over via `verify_phase_ab.py`.
- [done] dmedit-editor P1 | Standalone pure-68000 `DMEDIT.PRG` (`39,815 B`): Launcher (`HD<->A:` copy, native `DMGAME.DAT` decryptor, `Mshrink(768)`+`Pexec("RUNME.TOS")`, deferred `A:\` scan) + 10-tool interactive editor, 8 smart Wire presets, 3 modals, verified authoring & live playtesting `MYTEST.DUN` (`766 B`) + STfm/STE/TT030/Falcon 030 boots (`verify_phase_c2.py`) and 4/4 vanilla regressions (`verify_phase2.py`).

## History
- 2026-12-25 · dmedit-editor · done · Built and verified DMEDIT.PRG (39,815 B), CRYPT.DUN (1,903 B), DM_Campaign_Disk.st (737,280 B), and DMMAP.BIN (16,006 B). Fixed `build_cfg_paths` `strip_ext` d0 clobber, `ed_cur_is_a` normalization, and side-2/3 OID check (`cmpi.w #$FFFF,d0`); verified `verify_phase_c2.py` (authored `MYTEST.DUN` 766 B -> `A:\`, resurrected `RYAN`, pad opened gate `0x98`, stairs descended to L1; STfm/TT030/Falcon crisp), `verify_phase_ab.py` ALL PASS, and `verify_phase2.py --machines st,ste,tt,falcon` 4/4 PASS.
- 2026-12-24 · ste-smooth-scroll · done · Added 1-px smooth scroll (DMMAP.BIN 14,224 B, non-HOG Blitter + STfm/TT CPU fallback, #$4D4E trampoline, ROW_STRIP/COL_STRIP, ghost-cursor fix); fixed fill_exposed_vstrip d3 clobber; passed verify_phase2.py 6/6 (lit L1 Blitter 5/5 diffs=0) and verify_phase5.py (A/A3/B1/B2/C1-C3 + ste1/megaste2 VHD).
- 2026-12-24 · re-map · done · Verified A4-relative dungeon pointers, DB0..DB15, TEXT_DATA, Timer B palette split ($b57e), DMGAME.DAT Save/Load ($285d2/$28f78), and decoded all 14 levels + 24 Hall of Champions mirrors via tools/dm_dump_map.py.
- 2026-12-24 · Promoted from 1-queue to 2-in_progress with locked-in real-time, zero-spoiler parchment automap spec.
