Sensible Player Manager v1.5.3 enhanced by dad_prg
===================================================

Changes in v1.5.3
Fixed blue rectangles appearing over text when moving the mouse while
editing names in the Custom Nation Editor.

Changes in v1.5.2
Fixed Custom Nation Editor text entry. Typed names display correctly and
pressing Return keeps the edited value. Use Save Now to write the slot.

Copy the SENSPM folder to your Atari STE / Mega STE hard disk (or Hatari GEMDOS
drive) and run RUNME.TOS. Alternatively, boot the standalone 8 MB auto-booting
ACSI .vhd image directly on MiSTerFPGA, Hatari, or ACSI2STM / HDDRIVER hardware.

Requirements & Compatibility
----------------------------
- Requires 2 MB+ RAM on Atari STE, Mega STE (TOS 1.62 / 2.06), TT 030
  (TOS 3.06, 4 MB+), or Falcon 030 (TOS 4.02, 14 MB, RGB & VGA).
- Plain 68000 ST (2 MB+): menus run, but STE DMA audio & 12-bit palettes are
  STE/Falcon-specific (not recommended).
- Atari TT 030 & Falcon 030: FULL Sensible Soccer v1.1 ('SOCCERE.BIN') support
  via 68030-clean D15RF/D15RH vectors, HAGA PMMU bypass, $080000 PMCODE reload
  bounce above HAGA's TOS 3/4 swap ceiling, Falcon VIDEL ST-Low auto-switch,
  Falcon DMA crossbar ($ff8930/$ff8937), cookie-free I+D cflush, and replacement
  of all 4 self-modifying `rts`-in-movem-table loops in SOCCERE.BIN.
  (Minor cosmetic note: Falcon VGA screen is shifted ~30px right; RGB is centered.)

What Is Included
----------------
- Full Player Manager v1.5.1 management career grafted with the Sensible Soccer
  v1.1 match engine, Amiga 12-bit STE palettes, and STE Hardware DMA Amiga
  8SVX audio (12,517 Hz mono signed 8-bit PCM):
  * 92-club 1989-90 English league (20/24/24/24) + Scotland (38 clubs, 3 divs),
    Italy (74 clubs, Serie A/B + parallel C1/A & C1/B), and Spain (80 clubs).
  * In-Game Custom Nation Editor ('C' off Main Menu): flags, league structure,
    currency, clubs, kits, 183-surname pool, 4 custom slots, and shareable
    ~3.3 KB .PMN export/import packs.
  * 1-4 player hotseat careers in the same Tier 3 division with live
    pass-the-mouse transfer negotiations and 2-player head-to-head matches.
  * Match Fitness (0-100%) with colour-coded Select Team bars and in-match
    fatigue scaling, benched-player morale/transfer requests, LAST XI ('L'),
    Division Top Scorers ('S'), 5-match Form, Career Honours ('H'), and
    Transfer Deadline countdown.
  * Sensible Soccer v1.1 match engine ('SOCCERE.BIN') with genuine Amiga
    12-bit pitch palettes, squad kits, and STE DMA crowd/whistle/kick SFX.

Fixes in This Build (2026-12-21)
--------------------------------
- Fixed BOUNCE.ST audio corruption in AMIGASFX.BIN: BOUNCE.ST is an IFF 8SVX
  file (FORM....8SVXVHDR), and the previous build XOR-flipped the header and
  zero padding with $80, causing full-scale -128 DC slams on every bounce.
  Now parsed cleanly via _extract_8svx_pcm() (rms 0.959 -> 0.060, DC ~0.000).
- Smoothed and level-trimmed the looping goal1e crowd roar (slot 0) and its
  fade-out tail (slot 1) with a 256-sample wraparound crossfade and 0.55x gain
  (rms 0.406 -> 0.223) so it sits cleanly alongside whistles, kicks & chants.
- Added full Atari TT 030 (TOS 3.06) & Falcon 030 (TOS 4.02, RGB & VGA) support:
  * Shared tools/haga_68030.py: D15RF/D15RH 68030-clean vectors, HAGA PMMU
    bypass (forcing $081000 cache), and RUNME.TOS Falcon VIDEL ST-Low switch.
  * Bounced PMCODE.BIN match-exit reload via $080000 (above HAGA's TOS 3/4
    low-RAM swap ceiling at $016868 TT / $01e800 Falcon) + cookie-free cflush.
  * Replaced all 4 self-modifying `rts`-in-movem-table loops in SOCCERE.BIN
    ($082c72, $08315a, $083692, $083d00) with 68030 I-cache-safe loops.

Notes
-----
- Uses PP's HAGA loader with pp_nofade, pp_bigram_cache (4 MB+ safe), and
  32-bit-clean phystop>>19 RAM clamp.
- Original games: Player Manager (Dino Dini / Anco, 1990) and Sensible Soccer
  (Sensible Software / Renegade, 1992). Enhanced by dad_prg.
