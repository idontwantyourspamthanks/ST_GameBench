Toyota Celica GT Rally Enhanced v1.1
enhanced by dad_prg v1.1
======================================

Clean GEMDOS HD / VHD / 720 KB Floppy Edition of the 1990 Gremlin rally game.

New in v1.1:
  * Gremlin MENUBACK Boot Menu: reuses the game's own Celica GT-Four backdrop,
    16-color palette, and bold 8x8 rally font (1. Original Game, 2. 1990 WRC
    Season, 3. Load Campaign Disk, 4. Track & Campaign Editor, 5. Car).
  * Full 12-Round 1990 WRC Season (CAMPAIGN\1990WRC.CRG): Monte-Carlo, Portugal,
    Safari Kenya, Tour de Corse, Acropolis, New Zealand, Argentina, 1000 Lakes,
    Australia, Sanremo, Cote d'Ivoire, and Lombard RAC GB. Custom 16-color
    palette per round, dynamic terrain switching from RAM cache, super-rally
    stage timing, and authentic 1990 WRC points (20-15-12-10-8-6-4-3-2-1) with
    descending standings and Round 12 Trophy finale (2 MB+ plays all 12 rounds;
    1 MB STE lets you pick any individual round 01..12).
  * Tier 1 Group A 1990 Car Selector: 6 cars (Celica GT-Four, Delta Integrale,
    Galant VR-4, Sierra Cosworth, Legacy RS, Mazda 323 GT-X) with tuned accel,
    gear ratios, brakes, grip, and car name badge.
  * 1990 Gremlin-style driver roster (Didier Oreo, Miki Bison, Markku Allen-Key,
    Ari Flatanan, Bjorn Tobewild, Mikael Hairicsson, Possum Born, Mike Kwikland,
    Patrick Two-Zac, Timo Salon-On, Alex Floor-io, Carlos Signs, Juha Cant-kunen).
  * Visual ST-Low Track & Campaign Editor (EDITOR.TOS): live 2D spline map,
    elevation profile, pacenotes, read-only import from FILES\ORIGSTG.DAT,
    export to CAMPAIGN\ or A:\ (CRG1 format w/ CRC-32), and F7 Test Drive.
  * Double-buffered zero-flicker gearbox sprite fix + single-step Fire+Up/Down.
  * Jaguar Joypad (STE/Mega STE/Falcon, _MCH-gated) & 2-button joystick
    dedicated Gear UP/DOWN support.

Core v1.0 Enhancements:
  * Clean GEMDOS launcher (RUNME.TOS + FILES\): strips Empire cracktro, raw FDC
    checks, and manual password prompt. Zero disk swaps.
  * Whole-game RAM cache on 1 MB+ (display base moved to $070600 on 1 MB).
  * Non-HOG ($80) STE Blitter span acceleration + 12,517 Hz mono STE/TT/Falcon
    DMA hardware audio + 4 KB 3D reciprocal-Z LUT (+10% real FPS on 1 MB STE).
  * Automatic 68000 / YM2149 fallback on plain ST.
  * 68010+/68030 compatibility: trap #7 SR/rte emulation, non-SMC replacements,
    cookie-free I+D cache flush, Falcon VIDEL ST-Low auto-switch, DMA crossbar
    init, and trap #6 YM2149 split for MUSIC's movep.l write.
  * Discreet `enhanced by dad_prg v1.1` credit on Boot Menu and What now ?.

Controls:
  * Boot Menu: Up/Down pick, Left/Right cycle car, Enter/Space or 1..5 launch.
  * Driving: Joystick (or Hatari --joy1 keys: arrows + Right Ctrl fire/throttle).
    Fire+Up/Down: single-step shift. Jagpad B/C or 2-btn joy: dedicated UP/DOWN.
  * Space: exit control preferences screen. HELP: return to setup screen.
  * Editor (EDITOR.TOS): F1 Help, F2 Settings, F3 Load, F4 Save/Export,
    F5 Import Original (read-only), F6 Random, F7 Test Drive, ESC Exit.

Launching:
  * HD: copy CELICA\ to your hard drive and run RUNME.TOS.
  * VHD: boot standalone ToyotaCelicaGTRally_v1.1.vhd on ACSI 0 / MiSTer / Hatari.
  * Floppy: write ToyotaCelicaGTRally_v1.1.st/.msa (720 KB 80x2x9) and cold boot.
    Insert CelicaRally_Campaign_Disk.st/.msa in Drive A: to load 1990WRC.CRG or
    DADPRG.CRG on floppy-only systems.
