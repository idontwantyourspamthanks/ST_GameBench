Super Hang-On 2MB+ Arcade Edition v2.0
enhanced by dad_prg v2.0
======================================

Full-blown 2 MB+ Atari STE / Mega STE / TT030 / Falcon 030 edition featuring
authentic Sega arcade audio, horizons, skies, roadside sprites, bikes, and
48-stage course pack - plus the upgraded 2 MB WYSIWYG Track Editor!

Requirements:
  * >= 2 MB RAM (Atari STE, Mega STE, TT030, Falcon 030).
  * 2 MB STfm supported with automatic YM2149 SFX fallback.
  * 1 MB STfm/STE machines should run Super Hang-On Enhanced v1.1 instead.

What's New in 2MB+ Arcade Edition v2.0:
  * Authentic Sega Arcade Music & 12.5 kHz DMA PCM Audio ($ff8900):
      - All 7 original Sega arcade songs (Select Your Music, Outride a
        Crisis, Sprinter, Winning Run, Hard Road, Name Entry, Goal Fanfare)
        compiled from the arcade Z80 ROM with 8 4-op YM2151 FM instruments
        and an 8-piece SegaPCM drum kit (SHOMUS.DAT, 58,304 B).
      - 6-ch 6,258 Hz Mono default on plain 8 MHz STE (~16% CPU); 7-ch 12,517 Hz
        Warm Stereo default on 16 MHz+ Mega STE / TT030 / Falcon 030.
      - Boot Menu & live Music Select [A] audio cycle: 6KHZ MONO -> 12KHZ MONO
        -> 12KHZ STEREO -> YM2149 (OFF) (restarts the Music Select preview
        track immediately at the new rate/mode).
      - Mega STE cold-boot auto-enable: safely sets $ff8e21=$03 (16 MHz + 16 KB
        cache) under a bus-error trap; real hardware DMA cache note: STE DMA
        sound reads ST-RAM directly while the 16 KB CPU cache stays coherent
        only via Mega STE hardware snoop/clear on DMA/Blitter activity.
      - Real pitch-tracked SegaPCM superbike engine loop (Ch 6, speed-mapped
        0.53x idle to 2.42x top speed; muted during CRASH and menus).
      - Balanced arcade PCM SFX (Ch 5): Crash, Curb/Off-road Skid (low-pass,
        30-frame cooldown), authentic Sega YM2151 FM Start Lights (cmd $94/$95
        patch p3: Red/Yellow BOOP, Green/GO BEEP), Doppler Pass Swoosh,
        Checkpoint/Extended Play chime (v14), Goal Crowd Cheer (v15, 5x tiled),
        and Nitro/Turbo roar (v11, low-pass + +6% engine pitch boost).
      - Falcon 030 XBIOS crossbar mixing (Devconnect + Soundcmd) built in.
      - Clean YM2149 music/SFX fallback on 2 MB STfm (no DMA hardware).
  * 17 Real Horizons (BG 0..16):
      - 8 new Sega arcade-inspired ST horizons: MTFJ (Mt. Fuji), TOKY,
        MANH (Manhattan), PYRM (Pyramids), ALPS, MESA, CLDS, NITE.
  * 24 12-Bit STE Timer-B Sky Gradients (SKY 0..23):
      - 14 new arcade skies incl. NITE, OSUN, VDUS, PSUN, DAWN, COBL, LIME
        in full 12-bit STE 4,096-color gradients (clean 9-bit fallback on STfm).
  * 47 Roadside Sprites (0..46, all 25 scales):
      - 20 new arcade props/billboards/trees: SUSHI, RUINS, STEAK, NOVA,
        HLAMP, BOOT, BIRDL, CRUSH, BRDG2, RKCHN, NGK2, KEIH2, ACACA, PINE,
        CYPRS, BONSA, OAK, BCACT, VLAMP, LOGS.
  * Full-Size Arcade Bikes:
      - Chunky arcade player bike (7 poses), 8-frame arcade crash/tumble,
        and 4 distinct 1:1 full-size (54/48 px) 1-px smooth rival liveries
        (BLUE, GREEN, GOLD, SILVR): 8-shift pre-shifted 1-px pool across all
        2 MB+ machines including 2 MB STE / Mega STE / TT030 / Falcon 030
        ($100000..$19df20), eliminating 8-px edge snapping on clipped rivals.
  * 48-Stage Arcade Course Pack (COURSES\ARCADE.SHC):
      - Derived from Sega's 44 road splines and 24 arcade stage biomes
        across Africa (6), Asia (10), America (14), and Europe (18), with
        authentic 12-bit STE dark asphalt palettes and bright curbs/dashes.
  * Upgraded 2 MB WYSIWYG Track Editor (EDITOR.TOS):
      - Unlocks all 17 horizons (2 pages), 24 skies, 47 sprites (4 pages),
        and 8 new arcade biome presets (MT FUJI, TOKYO NT, MANHATN, PYRAMID,
        ALPS, CANYON, V.DUSK). Saves flags=$03 SHC1 packs and supports direct
        Test Drive ([R] restart, [P] pause, [ESC] auto-resume to editor).
  * Chrome SUPER HANG-ON Arcade Boot Menu Logo & Title Credit:
      - Seamless dark navy chrome logo on Boot Menu.
      - Discreet `ARCADE 2MB  BY DAD PRG V2.0` credit on title screen.

Core v1.1 Engine Included:
  * Clean GEMDOS/HD port: zero raw FDC sector I/O, zero disk swaps.
  * Multi-machine support: STE (TOS 1.62), Mega STE (16 MHz, TOS 2.06),
    TT030 (32 MHz, TOS 3.06, VGA/MMU), Falcon 030 (14 MB, TOS 4.02, RGB/VGA).
  * Exact 200 Hz race-speed parity across CPUs and 50/60 Hz refresh rates.
  * Timer-B-gated triple buffering, adaptive plain-STE Blitter, lazy 3-bit
    HUD diff-skip, generation-cached horizons, and IKBD/MIDI ACIA reset.

  * 5-Item Arcade Boot Menu:
      1. PLAY ARCADE EDITION (default: loads COURSES\ARCADE.SHC, 48 stages)
      2. PLAY ORIGINAL ST COURSES (stock ST layouts with arcade GFX/audio)
      3. PLAY CUSTOM COURSES (scans COURSES\*.SHC and A:\ drive)
      4. TRACK EDITOR (launches EDITOR.TOS)
      5. EXIT TO DESKTOP
  * Measured Performance (ARCADE.SHC Africa Stage 1, 3s straight):
      - 8 MHz STE (2 MB, 50/60 Hz): 24.0 / 23.3 fps (6KHZ MONO default),
        ~17.5 fps (12KHZ MONO), ~25.0 fps (YM2149 OFF)
      - Mega STE (16 MHz + 16 KB cache, $ff8e21=$03): 32.0 fps (12KHZ STEREO
        default), ~36.6 fps (6KHZ MONO), ~41.0 fps (YM2149 OFF); cache OFF
        ($ff8e21=$02): 15.7 fps
      - TT030 (32 MHz, VGA 60 Hz, 12KHZ STEREO): 59.7 / 60.0 fps
      - Falcon 030 (16 MHz, RGB 50 Hz, 12KHZ STEREO): 49.7 / 50.0 fps

Controls:
  * Boot Menu: Up/Down + Return/Space, keys 1-5 / C / E, [A] Audio Mode.
  * Music Select: Accelerate/Up = track, Nitro/Right-click = select,
    Space = no music, [A] = live Audio Mode cycle (DMA machines).
  * Editor: Mouse click/drag, Right-click reset/close, Arrows nav, [/]/Space
    page pickers, Z Undo, D Drive Preview, M Map, 1-4 modes, C/T/F, ESC.
  * Test Drive: R = instant restart, P = pause, ESC = return to editor.
  * Racing: Joystick (or Hatari --joy1 keys: Left/Right steer, Up or
    Right Ctrl throttle/start), [P] = pause/resume, [A] = live Audio Mode
    cycle (DMA machines), or Atari JagPad 3-button (B=Gas, A=Brake, C=Turbo,
    Pause=pause, Option=audio mode cycle on STE/Mega STE/Falcon).

Launching:
  * HD: copy the SHO2MB\ folder to your hard drive and run SHO2MB\RUNME.TOS.
  * VHD: boot standalone SuperHangOn_2MB_v2.0.vhd on ACSI 0 / MiSTer / Hatari
    (on Falcon 030 copy SHO2MB\ to IDE/SCSI/CF or use --ide-master in Hatari).
