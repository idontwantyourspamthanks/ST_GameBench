Super Hang-On Enhanced v1.1
enhanced by dad_prg v1.1
============================

Clean GEMDOS HD / VHD / 800 KB Floppy Edition of the 1988 Sega / Electric
Dreams Atari ST arcade racer - now with a unified SHC1 Custom Course Engine,
per-stage biome transitions, Boot Menu, and WYSIWYG Mouse-Driven Track Editor!

New in v1.1:
  * Authentic Arcade Boot Menu (RUNME.TOS):
      1. PLAY ENHANCED GAME (stock arcade courses, 1-px rivals on STE, 30+ fps)
      2. PLAY CUSTOM COURSES (scans COURSES\*.SHC and A:\ drive)
      3. TRACK EDITOR (launches EDITOR.TOS)
      4. EXIT TO DESKTOP
  * Unified SHC1 Custom Course Format (1..4 courses, 2..18 stages each):
      - Per-stage biome switching (horizon, sky, ground, road, curb colors)
      - Custom course name, crowd (AFCR/AMCR), init timer & checkpoint bonus
      - Bundled starter packs: WORLDTR.SHC (4 courses) & SPRNTGP.SHC (4 stages)
  * WYSIWYG Mouse-Driven Track Editor (EDITOR.TOS, ~221 KB RAM on 1 MB STfm):
      - Live 3D Vista (real horizons, real roadside sprites, live colors)
      - Interactive 2D track map (click to jump anywhere on the course)
      - 8-segment clickable/draggable timeline + elevation ribbon + H7 fixer
      - Visual 27-sprite picker, 9-horizon picker, RGB sliders & 8 biome presets
      - 8-level Undo, Course Manager, Remix Original (Africa/Asia/America/Europe)
      - Test Drive: Test This Stage or Full Course ([R] restart, [ESC] editor)

Core v1.0 Features:
  * Clean GEMDOS launcher (RUNME.TOS + FILES\): zero raw FDC sector I/O,
    zero disk swaps, loads all 34 preloaded graphics chunks into RAM once
    at boot. Safe fallback to parent dir if double-clicked from AUTO\.
  * Multi-machine compatibility: Atari STfm (TOS 1.04), STE (TOS 1.62),
    Mega STE (16 MHz, TOS 2.06), TT030 (32 MHz, TOS 3.06, VGA/MMU), and
    Falcon 030 (14 MB, TOS 4.02, RGB & VGA VIDEL ST-Low auto-switch +
    DMA sound crossbar init + 68030 I+D cache flush).
  * Exact 200 Hz race-speed parity across all CPUs and refresh rates.
  * Boot-time pre-shifted smooth bikes (1-px smooth on 1 MB STE via Blitter
    hardware barrel shifter, 2-px on 1 MB STfm, 1-px 8-shift on 2 MB+).
  * Frame-rate engine: 36.0 / 31.3 fps (50 Hz) and 35.7 / 30.7 fps (60 Hz)
    on 1 MB 8 MHz STE (1-px smooth rivals, ~194 KB RAM saved), 34.7 / 30.7 fps
    on 1 MB 8 MHz STfm 60 Hz, locked 50-60 fps on Mega STE / TT030 / Falcon 030.
  * Discreet `ENHANCED BY DAD PRG V1.1` credit on Boot Menu & title screen.

Controls:
  * Boot Menu: Up/Down + Return/Space, or keys 1-4 / C / E.
  * Editor: Mouse click/drag, Right-click reset/close, Arrows nav, Z Undo,
    D Drive Preview, M Map toggle, 1-4 modes, C Course, T Test, F File, ESC.
  * Test Drive: R = instant restart, P = pause, ESC = return to editor.
  * Racing: Joystick (or Hatari --joy1 keys: Left/Right steer,
    Up or Right Ctrl throttle/start).

Launching:
  * HD: copy the SHO\ folder to your hard drive and run SHO\RUNME.TOS.
  * VHD: boot standalone SuperHangOn_v1.1.vhd on ACSI 0 / MiSTer / Hatari
    (on Falcon 030 copy SHO\ to IDE/SCSI/CF or use --ide-master in Hatari).
  * Floppy: write SuperHangOn_v1.1.st or SuperHangOn_v1.1.msa
    (800 KB DD, 80 tracks x 2 sides x 10 sectors) and cold boot.
