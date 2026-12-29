Mad Professor Mariarti Enhanced v1.1
enhanced by dad_prg v1.1
------------------------------------

Relocatable GEMDOS enhancement of Krisalis Software's Mad Professor Mariarti
(1990) targeting Atari STE / Mega STE / Falcon 030, with graceful fallback on
plain 512 KB Atari ST (TOS 1.04).

Requirements:
  - Recommended: 1 MB+ Atari STE, Mega STE, or Falcon 030 (TOS 1.62+)
  - Supported:   512 KB Atari ST / STfm (TOS 1.04, YM2149 + disk fallback)
  - Media:       HD folder (MARIARTI), standalone auto-booting VHD image, or
                 single-disk 720 KB AUTO\ floppy (.st + .msa).

Enhancements (v1.1):
  - Live In-Game Lab Map & Pause Overlay (F1 or JagPad Pause): renders the
    current room tilemap blueprint, viewport outline, blinking player marker,
    5-lab shutdown indicators, and key legend (F9/F10/F4-F7/F2/Pause).
  - Persistent Top-10 High Scores (MARIARTI.HIS): automatically loaded on boot
    and saved whenever the sorted table changes (write-protected disks safe).
  - ST Arrow keys + keyboard inventory controls (Q/[ = Up, A/] = Down) plus
    JagPad Pause button support.
  - F9/F10 audio hints on all 4 language title cards (EN/FR/IT/DE).
  - Single-disk 720 KB AUTO\ floppy release (LZ4 self-unpacking stub with
    Dsetpath("..") asset lookup; fits game + all 3 MODs on one DD disk!).

Core Enhancements (v1.0):
  - Clean relocatable GEMDOS PRG (MARIARTI.PRG) with safe Mshrink() and RAM
    caching (all 3 MODs + Door Hub PROF7 on 1 MB STE; all 7 PROF files on
    2 MB+ systems) with automatic per-file GEMDOS fallback.
  - STE Blitter acceleration (non-HOG $80 shared-bus mode for crisp IKBD
    and Timer B response) for 32px/16px masked sprites, enemy BG save/restore,
    and 16x16 background & animated tiles.
  - Amiga-matched smooth STE hardware horizontal scrolling using dual-mirror
    704x145 buffers with a rock-steady HBLANK Timer B HUD split at line 144,
    locked 25.00 Hz (dt=2 VBL) frame pacing, flip-VBL phase-locked player
    sprite position, and fast vertical screen transitions.
  - 12,517 Hz 4-channel Mono STE DMA ProTracker audio (mirrors identically
    to both Left & Right outputs) with bus-error-safe Microwire/LMC1992 and
    Falcon 030 crossbar setup:
      * Title screen:  MPTITLE.MOD (43 patterns)
      * In-game:       ARCPROF.MOD (Archimedes full-PCM remix, DEFAULT)
                       or PROFY.MOD (Amiga original), toggled live with F9!
      * Sound FX:      All 15 digitized Amiga SFX on channel 3
      * Live controls: F9/F10 hint shown on Title & cards + 2-sec yellow HUD
                       bar toast when toggling in-game
  - STE Enhanced Joypad / Atari Jaguar Joypad (Port A) support alongside
    standard 1-button joystick and keyboard.
  - Falcon 030 VIDEL ST-Low compatibility mode & DMA crossbar init.

Controls:
  Action                 Keyboard        Joystick 1    STE/JagPad (Port A)
  ---------------------  --------------  ------------  --------------------
  Left / Right           Z / X or Arrows Left / Right  D-Pad Left / Right
  Jump / Up / Enter Door P or Up Arrow   Up            D-Pad Up or Fire B
  Down / Duck            L or Down Arrow Down          D-Pad Down
  Use / Action / Start   Space           Fire          Fire A (or B on Title)
  Inventory Down / Up    A/]  /  Q/[     (auto)        Fire C / Option
  Toggle ARC/AMI Music   F9              --            --
  Cycle DMA/YM+SFX/YM    F10             --            --
  Language EN/DE/FR/IT   F4/F5/F6/F7     --            --
  Pause (Lab Map)/Resume F1 / F2         --            Pause

Audio Modes:
  - F9 toggles live between Archimedes ARCPROF.MOD (default) and Amiga
    PROFY.MOD (sharing the exact same 15 Amiga SFX on channel 3).
  - F10 cycles: 0 = DMA MOD + DMA SFX, 1 = YM2149 + DMA SFX, 2 = Original YM.

Original game (c) 1990 Krisalis Software.
Enhancement patch by dad_prg (v1.1).
