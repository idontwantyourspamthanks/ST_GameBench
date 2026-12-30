Sensible Kick Off v1.0 (enhanced by dad_prg)
=============================================

What happens when you fuse Kick Off 2 + World Cup 90 with Sensible Soccer v1.1?
A glorious 2 MB+ Atari STE abomination:

- PHOTOCHROME LOADING SCREEN & BRANDING:
  * Flicker-free STE PhotoChrome loading screen (KICKOFF2.PCH)
  * Discreet "enhanced by dad_prg v1.0" credit on loading & title screens

- CURSED T-SHAPED PITCH:
  * North Half = Sensible Soccer (528x328 px, 20px mowed stripes, 64px 3D
    angled net with crossbar overlay, Sensi penalty box, red corner flags,
    smaller r=64 centre semicircle, advertising hoardings right behind the
    step-in ledges!)
  * South Half = Kick Off 2 (912x696 px, Amiga textured grass, 96px wide goal,
    giant r=108 centre semicircle!)
  * Crisp Timer B HBL palette split right across the halfway line (colors 0..7)
    leaving sprite colors 8..15 untouched so players never glitch crossing it!
  * Cursed T-shaped live vector radar!

- 4-MODE DISPATCHER & 4+4 CLASSIC TEAMS:
  * Mode 0: KO2 vs KO2
  * Mode 1: KO2 vs Sensi (Single Game default: BRIGHTON & HOVE vs SENSIBLE XI)
  * Mode 2: Sensi vs KO2 (play as Sensi! Also in Practice via SENSIBLE SOCCER)
  * Mode 3: Sensi vs Sensi (dual Bank A / Bank B sprites & state blocks)
  * 4 KO2 teams: BRIGHTON, ENGLAND, ITALY, GERMANY
  * 4 Sensi Classics: SENSIBLE XI, AC MILAN 92, BARCELONA 92, MAN UTD 92
  * Sensi teams feature TEAM1MK2/TEAMG2 sprites (warm skin on index 8),
    sticky-ball dribbling, short-tap pass, hold-fire powered shot + 18-VBL
    banana-curl aftertouch, slide tackles, diving headers, diving GK, and
    dynamic 4-4-2 / 4-3-3 / 5-3-2 formations!

- MUSIC & 12.5 kHz HYBRID STE DMA AUDIO:
  * Menu Music: "Goal Scoring Superstar Hero" (SKOMUS.SMU) streamed via a
    zero-click 2048-byte circular STE DMA ring at 12,517 Hz in menus
  * SFX Bank (SKOSND.SND): 32 slots combining all 17 KO2 Amiga samples at
    6,258 Hz + 15 Sensible Soccer Amiga 8SVX / crowd samples at 12,517 Hz!

Requirements: 2 MB+ Atari STE, Mega STE, or Falcon 030 (TOS 1.62 / 2.06 / 4.02).
Controls: Standard Kick Off 2 menus.
          Esc = return to menu (resumes menu music; Fire exits Stats screen).
          H   = toggle 50 Hz / 60 Hz live.
          F   = cycle Sensi formation (4-4-2 / 4-3-3 / 5-3-2) live.
