Toyota Celica GT Rally Enhanced v1.0
enhanced by dad_prg v1.0
======================================

Clean GEMDOS HD / VHD / 720 KB Floppy Edition of the 1990 Gremlin rally game.

What's Enhanced:
  * Clean GEMDOS launcher (RUNME.TOS + FILES\): strips the Empire cracktro,
    all raw FDC ($8604/$8606) copy-protection seeks, and the manual road-sign
    password screen. Boots straight into the game with zero disk swaps.
  * Whole-game RAM cache (all 17 asset files preloaded at boot - works even
    on stock 1 MB ST/STE by moving display base to $070600).
  * STE Blitter acceleration (non-HOG $80, IKBD-safe) for $0065e2 opaque 4bpp
    horizontal spans, with early X/Y reject, 129-byte rmask+1 LUT, and
    ENDMASK/YINC tables. Automatic 68000 fallback on plain ST & TT 030.
  * 12,517 Hz mono STE/TT/Falcon DMA hardware audio ($ff8901, 512-byte
    double-buffered ring, 4x-unrolled eor.l engine fill, clip-free averaged
    co-driver speech & skid/gravel). Eliminates Timer A YM2149 audio (7.9%
    CPU -> ~2.6%). Automatic YM2149 Timer A fallback on plain ST.
  * 4 KB reciprocal-Z LUT ($0ff000) replacing the 3D projection divs.w pairs
    ($0dc88, $0de1a, $0ba6c) for ~3x faster projection math.
  * Measured +10% real FPS on stock 1 MB STE (5.00 -> 5.50 FPS active driving).
  * 68010+/68030 compatibility: trap #7 emulation for all 5 legacy 68000
    `move.w sr,-(sp) ... rte` sites, non-SMC replacements for both self-
    modifying routines ($005294 vline drawer & $0017e6/$0018f2 trap #0 glyph
    plotter), cookie-free I+D cache flush, Falcon 030 VIDEL ST-Low auto-switch
    (RGB & VGA), DMA sound crossbar init ($ff8930), and trap #6 YM2149 split
    for MUSIC's movep.l write.
  * Discreet `enhanced by dad_prg v1.0` credit on the What now ? menu.

Note on Hatari TT 030 / Falcon 030 Emulation:
  * Timer B ($0065ac) fires cleanly at exact scanlines (verified HBL=79 on
    Falcon RGB), writing the sky-to-grass split into $ff825e. Hatari's VIDEL
    and TT Shifter renderers sample the ST palette once per frame instead of
    per scanline, so the sky/ground appear uniform cyan in Hatari on TT/Falcon.

Controls:
  * Joystick (or Hatari --joy1 keys: arrows + Right Ctrl for throttle/fire)
  * Up / Down: shift gears (Manual gearbox)
  * Space: exit control preferences screen
  * HELP: return to setup screen during driving
  * Note: in-session high scores/saves ("records", "Toyota") stay in RAM cache.

Hardware Matrix:
  * Atari ST (1 MB, TOS 1.04): 68000 fallback + YM2149 Timer A + 3D LUT.
  * Atari STE (1 MB / 4 MB, TOS 1.62): Full Blitter + DMA + 3D LUT.
  * Atari Mega STE (4 MB, TOS 2.06): Full Blitter + DMA + 3D LUT.
  * Atari TT 030 (4 MB, TOS 3.06): 68030 rte/cache + DMA + 3D LUT.
  * Atari Falcon 030 (14 MB, TOS 4.02, RGB & VGA): Copy CELICA folder from
    the HD zip to IDE/SCSI/CF (real Falcon has no ACSI port).

Launching:
  * HD: copy the CELICA folder to your hard drive and run RUNME.TOS.
  * VHD: boot standalone ToyotaCelicaGTRally_v1.0.vhd on ACSI 0 / MiSTer / Hatari.
  * Floppy: write ToyotaCelicaGTRally_v1.0.st / .msa (standard 720 KB 80x2x9)
    and cold boot - auto-starts from A:\AUTO\RUNME.PRG.
