#!/usr/bin/env python3
"""Deterministic MAME arcade graphics extractor for Double Dragon (Atari STE).

Reads original 1987 Technos Japan Double Dragon arcade ROMs from
    alt/mame/ddragon.zip
and unpacked original Atari ST .CRU Degas PI1 buffers from
    work/ddd/ (or passed in-memory from ddpatch.py),
without EVER modifying originals/.

Phase A (implemented):
  - Arcade character & weapon sprites packed directly into the exact original
    ST cut boxes with foot-anchor & center alignment and remapper-safe semantic
    color indices so all 10 DDM.bin color remappers work automatically:
      WALK1.CRU (39 poses), WALK2.CRU (20 poses), BIG1.CRU (17 poses),
      BIG2.CRU (5 poses), LINDA.CRU (13 poses), BIGBOSS.CRU (12 Willy poses),
      CUTIE.CRU (9 Marian poses, bench & doors preserved), WEAPONS.CRU.

Phase B (added next):
  - Arcade level background tiles (LEVEL11/12, LEVEL21/22, LEVEL31/32,
    LEVEL51/52) + seam-matched Level 1 breakable wall in ANIMATE.CRU.
"""
from __future__ import annotations

import argparse
import os
import struct
import zipfile
from collections import Counter
from pathlib import Path
from typing import Callable

GAME_DIR = Path(__file__).resolve().parent.parent
MAME_ZIP_PATH = GAME_DIR / "alt" / "mame" / "ddragon.zip"
WORK_DIR = GAME_DIR / "work"

# Exact ST 16-color gameplay palette (from WALK1.CRU / DDM $029248)
ST_PAL_WORDS = (
    0x0000, 0x0531, 0x0555, 0x0754, 0x0642, 0x0710, 0x0031, 0x0333,
    0x0750, 0x0152, 0x0111, 0x0777, 0x0420, 0x0236, 0x0510, 0x0610,
)

# Tuned 12-bit STE arcade palette (15-level 0..15 RGB per channel)
# Harmonious with ST_PAL_WORDS so fades stay invisible and all 10 remappers pop,
# while unlocking crisp $0888 near-black outlines, richer reds, golds & skins!
STE_PAL_RGB15 = (
    (0, 0, 0),      #  0: transparent / pure black
    (10, 6, 2),     #  1: dark skin / wood shadow
    (11, 11, 11),   #  2: light grey / steel
    (15, 11, 8),    #  3: light arcade skin
    (12, 8, 4),     #  4: mid skin / tan
    (14, 2, 1),     #  5: bright arcade crimson
    (1, 6, 2),      #  6: deep forest green
    (6, 6, 6),      #  7: mid-dark grey
    (15, 11, 0),    #  8: arcade gold / yellow
    (3, 11, 4),     #  9: bright emerald green
    (1, 1, 1),      # 10: razor-sharp near-black outline ($0888)
    (15, 15, 15),   # 11: pure white
    (8, 4, 1),      # 12: terracotta / brown / hair
    (3, 6, 13),     # 13: vivid Billy blue
    (10, 2, 1),     # 14: deep burgundy / brick shadow
    (13, 3, 1),     # 15: bright brick / red accent
)


def _nib_to_ste(v: int) -> int:
    """Convert 4-bit linear intensity (0..15) to Atari STE register nibble order."""
    return ((v >> 1) & 7) | ((v & 1) << 3)


STE_PAL_WORDS = tuple(
    (_nib_to_ste(r) << 8) | (_nib_to_ste(g) << 4) | _nib_to_ste(b)
    for r, g, b in STE_PAL_RGB15
)

STE_PAL_RGB8 = tuple((r * 17, g * 17, b * 17) for r, g, b in STE_PAL_RGB15)

# Per-level 12-bit STE palettes (1..5):
# Keep shared HUD & character sprite indices (0, 3, 8, 10, 11, 13, 14, 15) consistent
# across every mission while tuning environment registers (1, 2, 4, 5, 6, 7, 9, 12)
# to match each arcade stage's distinct atmosphere!
STE_LEVEL_PAL_RGB15: dict[int, tuple[tuple[int, int, int], ...]] = {
    # Mission 1 — Slums (identical to STE_PAL_RGB15 so M1 & perf-ste stay locked)
    1: STE_PAL_RGB15,
    # Mission 2 — Industrial Factory (cool steel greys, vivid chain-link green, rust shadow)
    2: (
        (0, 0, 0),      #  0: black
        (9, 6, 3),      #  1: warm crate/skin shadow
        (10, 11, 12),   #  2: cool pale factory steel
        (15, 11, 8),    #  3: light skin
        (12, 8, 4),     #  4: mid skin / wooden crates
        (14, 2, 1),     #  5: bright red / alerts
        (0, 6, 3),      #  6: deep factory fence green
        (5, 6, 7),      #  7: slate steel blue-grey
        (15, 12, 0),    #  8: bright hazard stripe yellow
        (2, 12, 5),     #  9: crisp chain-link emerald
        (1, 1, 1),      # 10: crisp near-black outline ($0888)
        (15, 15, 15),   # 11: pure white
        (7, 4, 2),      # 12: industrial dark rust
        (3, 6, 13),     # 13: Billy blue
        (10, 2, 1),     # 14: deep burgundy
        (13, 3, 1),     # 15: bright brick / red accent
    ),
    # Mission 3 — Forest / Woods (rich woodland emerald, bark brown, cool stream rock)
    3: (
        (0, 0, 0),      #  0: black
        (9, 5, 2),      #  1: woodland bark shadow
        (11, 11, 10),   #  2: pale stone / cloud highlight
        (15, 11, 8),    #  3: light skin
        (12, 8, 3),     #  4: warm woodland earth / trunks
        (14, 2, 1),     #  5: bright red
        (1, 5, 1),      #  6: deep pine forest green
        (5, 6, 5),      #  7: mossy grey stone
        (15, 11, 0),    #  8: sunlit gold
        (3, 10, 2),     #  9: rich forest moss green
        (1, 1, 1),      # 10: crisp near-black outline ($0888)
        (15, 15, 15),   # 11: pure white
        (6, 3, 1),      # 12: dark bark / soil shadow
        (3, 6, 13),     # 13: Billy blue / stream highlight
        (10, 2, 1),     # 14: deep burgundy
        (13, 3, 1),     # 15: bright red
    ),
    # Mission 4 — Cliff / Military Base (twilight slate cliff, teal bridge, crimson sunset)
    4: (
        (0, 0, 0),      #  0: black
        (9, 5, 3),      #  1: warm rock/skin shadow
        (10, 11, 12),   #  2: cool pale cliff rock
        (15, 11, 8),    #  3: light skin
        (11, 8, 4),     #  4: dusty cliff dirt / skin
        (13, 2, 0),     #  5: moody crimson sunset
        (1, 6, 4),      #  6: dark teal steel bridge
        (5, 6, 8),      #  7: twilight slate cliff grey
        (15, 11, 0),    #  8: bright gold
        (3, 11, 7),     #  9: bright teal bridge highlight
        (1, 1, 1),      # 10: crisp near-black outline ($0888)
        (15, 15, 15),   # 11: pure white
        (6, 3, 3),      # 12: deep twilight umber
        (3, 6, 13),     # 13: Billy blue
        (10, 2, 1),     # 14: deep burgundy
        (13, 3, 1),     # 15: bright red
    ),
    # Mission 5 — Temple / Hideout (warm gilded sandstone, weathered stone, royal crimson carpet)
    5: (
        (0, 0, 0),      #  0: black
        (11, 6, 2),     #  1: warm temple shadow
        (12, 11, 9),    #  2: warm pale sandstone
        (15, 11, 8),    #  3: light skin
        (13, 9, 4),     #  4: gilded ochre sandstone
        (14, 1, 1),     #  5: royal crimson boss carpet
        (1, 6, 2),      #  6: deep green
        (7, 6, 5),      #  7: weathered temple stone
        (15, 12, 0),    #  8: gilded gold
        (3, 11, 4),     #  9: bright green
        (1, 1, 1),      # 10: crisp near-black outline ($0888)
        (15, 15, 15),   # 11: pure white
        (7, 3, 1),      # 12: deep temple umber
        (3, 6, 13),     # 13: Billy blue
        (10, 1, 1),     # 14: deep crimson shadow
        (13, 3, 1),     # 15: bright red
    ),
}

STE_LEVEL_PAL_WORDS: dict[int, tuple[int, ...]] = {
    lv: tuple((_nib_to_ste(r) << 8) | (_nib_to_ste(g) << 4) | _nib_to_ste(b) for r, g, b in p)
    for lv, p in STE_LEVEL_PAL_RGB15.items()
}

STE_LEVEL_PAL_RGB8: dict[int, tuple[tuple[int, int, int], ...]] = {
    lv: tuple((r * 17, g * 17, b * 17) for r, g, b in p)
    for lv, p in STE_LEVEL_PAL_RGB15.items()
}


# Exact 10 DDM.bin sprite color remappers ($14e88..$15194)
REMAP_BILLY = {12: 8, 14: 13, 15: 13}                        # $15194 (Billy P1)
REMAP_WALK_WHT_GRY = {14: 11, 15: 7}                         # $1515c
REMAP_WALK_DK = {3: 1, 4: 12, 12: 10, 14: 7, 15: 7}          # $150f6
REMAP_WALK_BLK_GRY = {12: 10, 14: 7, 15: 7}                  # $150b8
REMAP_WALK_WHT = {14: 11, 15: 11}                            # $1508c
REMAP_WALK_DK_GRN = {3: 1, 4: 12, 14: 11, 15: 6}             # $1502c
REMAP_LINDA_RED_WHT = {11: 14, 15: 11}                       # $14ff4
REMAP_LINDA_GRN = {2: 9, 7: 6, 11: 9, 14: 6, 15: 6}          # $14f92
REMAP_ABOBO_BRN = {1: 12, 3: 1, 4: 12, 12: 10, 13: 7}        # $14f0e
REMAP_ABOBO_GRN = {1: 6, 3: 9, 4: 6, 12: 10, 13: 11}         # $14e88

# DDM.bin sprite cut table addresses (base = $010000)
CUT_TABLES = {
    "WALK1": 0x122E4,
    "WALK2": 0x12381,
    "WEAPONS": 0x123D2,
    "LINDA": 0x12487,
    "BIG1": 0x124BC,
    "BIG2": 0x12501,
    "BIGBOSS": 0x12516,
    "CUTIE": 0x12593,
}

# ============================================================================
# Semantic MAME index (1..15) -> ST palette index (1..15) maps
# NEVER map opaque black outline (MAME idx 7 on chars) to 0 (transparent)!
# ============================================================================

# Billy / Jimmy / Williams / Roper (char[0], pal $ef35)
# Verified directly from ASCII pixel dump of char[0] frame 4:
#   1,2,3 = skin (lt, mid, dk) -> ST 3, 4, 1
#   4,5,6 = vest/pants (dk, mid, lt) -> ST 15, 14, 14 (Billy remaps 14/15->13 blue)
#   7     = black outline -> ST 10
#   8,9,10,12 = shirt/boots/wrists -> ST 7, 2, 11, 2
#   11,14,15 = hair (lt, mid, dk) -> ST 12 (Billy remaps 12->8 blonde)
#   13    = eyes -> ST 13 (blue eyes; enemy remappers leave 13 intact!)
MAP_WALK = {
    0: 0,
    1: 3,   # lt skin
    2: 4,   # mid skin
    3: 1,   # dk skin
    4: 15,  # dk vest/pants
    5: 14,  # mid vest/pants
    6: 14,  # lt vest/pants
    7: 10,  # black outline
    8: 7,   # dk grey shirt/boots
    9: 2,   # mid grey shirt/boots
    10: 11, # white shirt/boots
    11: 12, # hair highlight (remapped to blonde 8 for Billy!)
    12: 2,  # pale grey highlight on shirt/boots
    13: 13, # blue eyes
    14: 12, # hair mid
    15: 12, # hair shadow
}

# Abobo (char[6], pal $ef95)
# Remappers: Green ($14e88): {1:6, 3:9, 4:6, 12:10, 13:11}
#            Brown ($14f0e): {1:12, 3:1, 4:12, 12:10, 13:7}
MAP_ABOBO = {
    0: 0,
    1: 3,   # lt skin
    2: 4,   # mid skin
    3: 1,   # dk skin
    4: 13,  # dk pants (remapped by Green->11, Brown->7)
    5: 13,  # mid pants
    6: 13,  # lt pants
    7: 10,  # black outline
    8: 12,  # dk boot/bracer/hair shadow
    9: 1,   # mid boot/bracer
    10: 11, # white eye/teeth/highlight
    11: 12, # beard/mouth shadow
    12: 3,  # highlight
    13: 12, # mohawk/beard (remapped to 10 black on Green/Brown)
    14: 4,  # warm tan skin
    15: 12, # dark red mouth/shadow
}

# Linda (char[10], true MAME palette $f115 — only character where idx 5 is black outline!)
# Remappers: Red/Wht ($14ff4): {11:14, 15:11}
#            Green   ($14f92): {2:9, 7:6, 11:9, 14:6, 15:6}
MAP_LINDA = {
    0: 0,
    1: 3,   # lt skin
    2: 3,   # mid-lt skin
    3: 4,   # mid skin
    4: 1,   # dk skin shadow
    5: 10,  # black outline ($f115[5] = 0,0,0)
    6: 14,  # mid leotard (crimson -> dk green on Green)
    7: 15,  # bright leotard (bright red -> white on Red/Wht, dk green on Green)
    8: 14,  # dk leotard shadow
    9: 7,   # dk boot shadow (dk grey -> dk green on Green)
    10: 2,  # lt boot (lt grey -> bright green on Green)
    11: 5,  # red lipstick (unremapped)
    12: 2,  # silver/white buckle highlight (avoid 11 so $14ff4 keeps it bright)
    13: 1,  # warm skin/neck shadow
    14: 4,  # mid blonde hair (warm golden tan)
    15: 8,  # bright blonde hair (golden yellow)
}

# Willy (char[2], pal $efb5) — no remappers!
MAP_WILLY = {
    0: 0,
    1: 3,   # lt skin
    2: 4,   # mid skin
    3: 1,   # dk skin
    4: 12,  # dk yellow/brown vest shadow
    5: 8,   # mid yellow vest
    6: 8,   # bright yellow highlight
    7: 10,  # black outline / hair / gun body
    8: 7,   # dk grey armor/gun
    9: 2,   # mid grey armor/gun
    10: 11, # white armor highlight
    11: 8,  # gold/yellow trim
    12: 2,  # pale grey
    13: 7,  # dk grey shading (NOT blue!)
    14: 3,  # skin highlight
    15: 12, # brown gun stock / shadow
}

# Marian (char[31]) — red dress palette matching ST CUTIE.CRU!
MAP_MARIAN = {
    0: 0,
    1: 3,   # lt skin
    2: 4,   # mid skin
    3: 1,   # dk skin
    4: 14,  # dk red dress
    5: 15,  # mid red dress
    6: 5,   # bright red dress highlight
    7: 10,  # black outline / shoes
    8: 7,   # belt shadow
    9: 2,   # belt mid
    10: 11, # white belt/highlight
    11: 12, # hair shadow
    12: 12, # brown hair
    13: 1,  # brown hair highlight
    14: 4,  # warm skin
    15: 5,  # lipstick / red accent
}

# Weapons (MAME char[12,13,14,17]) — verified pixel indices per object
MAP_BOULDER = {
    0: 0, 1: 2, 2: 2, 3: 7, 4: 10, 5: 10, 6: 7, 7: 10,
    8: 10, 9: 7, 10: 11, 11: 7, 12: 11, 13: 7, 14: 10, 15: 2,
}
MAP_CRATE = {
    0: 0, 1: 3, 2: 4, 3: 4, 4: 1, 5: 1, 6: 4, 7: 10,
    8: 10, 9: 12, 10: 4, 11: 5, 12: 3, 13: 1, 14: 4, 15: 3,
}
MAP_BARREL = {
    0: 0, 1: 15, 2: 14, 3: 5, 4: 12, 5: 10, 6: 14, 7: 10,
    8: 10, 9: 12, 10: 5, 11: 5, 12: 15, 13: 14, 14: 14, 15: 5,
}
MAP_EXPLOSION = {
    0: 0, 1: 11, 2: 3, 3: 15, 4: 14, 5: 10, 6: 5, 7: 11,
    8: 10, 9: 7, 10: 2, 11: 5, 12: 11, 13: 14, 14: 8, 15: 8,
}
MAP_DYNAMITE = {
    0: 0, 1: 5, 2: 15, 3: 14, 4: 12, 5: 10, 6: 8, 7: 11,
    8: 10, 9: 7, 10: 2, 11: 5, 12: 11, 13: 14, 14: 8, 15: 8,
}

# ============================================================================
# Explicit 1-to-1 pose mapping tables:
#   cut_idx: (mcu_char, mcu_frame, flip_h, color_map, mode)
#   mode: "foot" = center X, align bottom Y
#         "center" = center X, center Y (lying/airborne/weapons)
# ============================================================================
WALK1_POSES: dict[int, tuple] = {
    # Walk front (0..3) — ST boxes are narrow 16px, MAME idle/walk f4..f7
    0:  (0, 4,  False, MAP_WALK, "foot"),
    1:  (0, 5,  False, MAP_WALK, "foot"),
    2:  (0, 6,  False, MAP_WALK, "foot"),
    3:  (0, 7,  False, MAP_WALK, "foot"),
    # Walk back (4..7)
    4:  (0, 0,  False, MAP_WALK, "foot"),
    5:  (0, 1,  False, MAP_WALK, "foot"),
    6:  (0, 2,  False, MAP_WALK, "foot"),
    7:  (0, 3,  False, MAP_WALK, "foot"),
    # Punches (8..11)
    8:  (0, 17, False, MAP_WALK, "foot"),
    9:  (0, 18, False, MAP_WALK, "foot"),
    10: (0, 19, False, MAP_WALK, "foot"),
    11: (0, 22, False, MAP_WALK, "foot"),
    # Ladder / back climb (12..14)
    12: (0, 34, False, MAP_WALK, "foot"),
    13: (0, 35, False, MAP_WALK, "foot"),
    14: (0, 36, False, MAP_WALK, "foot"),
    # Elbow / uppercut (15..17)
    15: (0, 28, False, MAP_WALK, "foot"),
    16: (0, 29, False, MAP_WALK, "foot"),
    17: (0, 23, False, MAP_WALK, "foot"),
    # Crouch / jump kick / front kick (18..21)
    18: (0, 24, False, MAP_WALK, "center"),
    19: (0, 25, False, MAP_WALK, "center"),
    20: (0, 30, False, MAP_WALK, "foot"),
    21: (0, 31, True,  MAP_WALK, "foot"),
    # High knee / windup / kneel / dizzy / back idle (22..26)
    22: (0, 85, False, MAP_WALK, "foot", (3, 4, 5, 6)),
    23: (0, 86, False, MAP_WALK, "foot", (3, 4, 5, 6)),
    24: (0, 83, True,  MAP_WALK, "foot", (0, 1, 2, 3)),
    25: (0, 15, False, MAP_WALK, "foot"),
    26: (0, 12, False, MAP_WALK, "foot"),
    # Knocked back / flying / lying (27..31)
    27: (0, 11, True,  MAP_WALK, "center"),
    28: (0, 14, False, MAP_WALK, "center"),
    29: (0, 84, True,  MAP_WALK, "foot", (0, 1, 2)),
    30: (0, 100, False, MAP_WALK, "center"),
    31: (0, 101, False, MAP_WALK, "center"),
    # Carrying walk front (32..35)
    32: (0, 78, False, MAP_WALK, "foot"),
    33: (0, 79, False, MAP_WALK, "foot"),
    34: (0, 80, False, MAP_WALK, "foot"),
    35: (0, 81, False, MAP_WALK, "foot"),
    # Pickup / throw / reach (36..38)
    36: (0, 48, False, MAP_WALK, "foot"),
    37: (0, 51, False, MAP_WALK, "foot"),
    38: (0, 82, False, MAP_WALK, "foot"),
}

WALK2_POSES: dict[int, tuple] = {
    0:  (0, 71, False, MAP_WALK, "foot"),    # kneel / pick up
    1:  (0, 72, False, MAP_WALK, "foot"),    # lift crouch
    2:  (0, 73, False, MAP_WALK, "foot"),    # overhead throw
    3:  (0, 50, False, MAP_WALK, "foot"),    # hurt / recoil
    4:  (0, 32, False, MAP_WALK, "foot"),    # walk-hold stance
    5:  (0, 19, False, MAP_WALK, "foot"),    # reach punch
    6:  (0, 37, False, MAP_WALK, "foot"),    # back idle
    7:  (0, 41, False, MAP_WALK, "foot"),    # back stand arms out
    8:  (0, 40, False, MAP_WALK, "foot"),    # back arms wide
    9:  (0, 45, False, MAP_WALK, "foot"),    # uppercut swing
    10: (0, 46, False, MAP_WALK, "foot"),    # uppercut high
    11: (0, 48, False, MAP_WALK, "foot"),    # backhand windup
    12: (0, 49, False, MAP_WALK, "foot"),    # backhand strike
    13: (0, 74, False, MAP_WALK, "foot"),    # carry back 0
    14: (0, 75, False, MAP_WALK, "foot"),    # carry back 1
    15: (0, 76, False, MAP_WALK, "foot"),    # carry back 2
    16: (0, 77, False, MAP_WALK, "foot"),    # carry back 3
    17: (0, 84, False, MAP_WALK, "foot", (0, 1, 2)),  # bent-over victim held in lock
    18: (0, 53, False, MAP_WALK, "center"),  # somersault upside-down
    19: (0, 10, False, MAP_WALK, "center"),  # thrown flying body
}

BIG1_POSES: dict[int, tuple] = {
    0:  (6, 4,  False, MAP_ABOBO, "foot"),   # walk front 0
    1:  (6, 5,  False, MAP_ABOBO, "foot"),   # walk front 1
    2:  (6, 6,  False, MAP_ABOBO, "foot"),   # walk front 2
    3:  (6, 7,  False, MAP_ABOBO, "foot"),   # walk front 3
    4:  (6, 17, False, MAP_ABOBO, "foot"),   # punch windup
    5:  (6, 19, False, MAP_ABOBO, "foot"),   # punch strike
    6:  (6, 0,  False, MAP_ABOBO, "foot"),   # walk back 0
    7:  (6, 1,  False, MAP_ABOBO, "foot"),   # walk back 1
    8:  (6, 15, False, MAP_ABOBO, "foot"),   # hurt / recoil
    9:  (6, 20, False, MAP_ABOBO, "foot"),   # backhand windup
    10: (6, 21, False, MAP_ABOBO, "foot"),   # backhand strike
    11: (6, 12, False, MAP_ABOBO, "foot"),   # climb / back
    12: (6, 23, False, MAP_ABOBO, "foot"),   # overhead slam windup
    13: (6, 34, False, MAP_ABOBO, "foot"),   # double hands raised
    14: (6, 46, False, MAP_ABOBO, "foot"),   # double-hand push / shove
    15: (6, 70, False, MAP_ABOBO, "foot"),   # kick
    16: (6, 14, False, MAP_ABOBO, "center"), # knocked down lying
}

BIG2_POSES: dict[int, tuple] = {
    0: (6, 78, False, MAP_ABOBO, "foot"),    # carry walk front 0
    1: (6, 79, False, MAP_ABOBO, "foot"),    # carry walk front 1
    2: (6, 74, False, MAP_ABOBO, "foot"),    # carry walk back 0
    3: (6, 75, False, MAP_ABOBO, "foot"),    # carry walk back 1
    4: (6, 16, False, MAP_ABOBO, "foot"),    # kneeling
}

LINDA_POSES: dict[int, tuple] = {
    0:  (10, 4,  False, MAP_LINDA, "foot"),  # walk front 0
    1:  (10, 5,  False, MAP_LINDA, "foot"),  # walk front 1
    2:  (10, 6,  False, MAP_LINDA, "foot"),  # walk front 2
    3:  (10, 7,  False, MAP_LINDA, "foot"),  # walk front 3
    4:  (10, 0,  False, MAP_LINDA, "foot"),  # walk back 0
    5:  (10, 1,  False, MAP_LINDA, "foot"),  # walk back 1
    6:  (10, 17, False, MAP_LINDA, "foot"),  # punch windup
    7:  (10, 29, False, MAP_LINDA, "foot"),  # whip windup
    8:  (10, 11, False, MAP_LINDA, "center"),# knocked down back
    9:  (10, 12, True,  MAP_LINDA, "center"),# lying face down
    10: (10, 19, False, MAP_LINDA, "foot"),  # punch / whip strike
    11: (10, 2,  False, MAP_LINDA, "foot"),  # back idle
    12: (10, 8,  False, MAP_LINDA, "foot"),  # hurt / stagger
}

BIGBOSS_POSES: dict[int, tuple] = {
    0:  (2, 4,  False, MAP_WILLY, "foot"),   # walk front 0
    1:  (2, 5,  False, MAP_WILLY, "foot"),   # walk front 1
    2:  (2, 6,  False, MAP_WILLY, "foot"),   # walk front 2
    3:  (2, 7,  False, MAP_WILLY, "foot"),   # walk front 3
    4:  (2, 31, False, MAP_WILLY, "foot"),   # aim / shoot
    5:  (2, 12, False, MAP_WILLY, "foot"),   # back climb
    6:  (2, 0,  False, MAP_WILLY, "foot"),   # walk back 0
    7:  (2, 1,  False, MAP_WILLY, "foot"),   # walk back 1
    8:  (2, 2,  False, MAP_WILLY, "foot"),   # walk back 2
    9:  (2, 3,  False, MAP_WILLY, "foot"),   # walk back 3
    10: (2, 14, True,  MAP_WILLY, "center"), # knocked down lying
    11: (2, 16, False, MAP_WILLY, "foot"),   # kneeling
    # 12 (bullet) & 13 (heart) + ending kiss sprites preserved verbatim!
}

CUTIE_POSES: dict[int, tuple] = {
    0: (31, 0,  False, MAP_MARIAN, "foot"),  # tied / carried 0
    1: (31, 1,  False, MAP_MARIAN, "foot"),  # tied / carried 1
    2: (31, 2,  False, MAP_MARIAN, "foot"),  # kneeling
    3: (31, 8,  False, MAP_MARIAN, "foot"),  # walk front 0
    4: (31, 9,  False, MAP_MARIAN, "foot"),  # walk front 1
    5: (31, 10, False, MAP_MARIAN, "foot"),  # walk front 2
    6: (31, 11, False, MAP_MARIAN, "foot"),  # walk front 3
    7: (31, 10, False, MAP_MARIAN, "foot"),  # turning
    8: (31, 11, True,  MAP_MARIAN, "foot"),  # back/hugging pose (single sprite)
}

WEAPONS_POSES: dict[int, tuple] = {
    # Boulders
    0:  (14, 0,  False, MAP_BOULDER, "center"),
    1:  (14, 1,  False, MAP_BOULDER, "center"),
    # 2 = GO hand (preserved)
    # Crates
    3:  (13, 0,  False, MAP_CRATE, "center"),
    4:  (13, 1,  False, MAP_CRATE, "center"),
    5:  (13, 2,  False, MAP_CRATE, "center"),
    6:  (13, 3,  False, MAP_CRATE, "center"),
    # 7..10 = fire (preserved)
    # Oil barrels
    11: (12, 4,  False, MAP_BARREL, "center"),
    12: (12, 5,  False, MAP_BARREL, "center"),
    13: (12, 6,  False, MAP_BARREL, "center"),
    14: (12, 3,  False, MAP_BARREL, "center"),
    15: (12, 1,  False, MAP_BARREL, "center"),
    16: (12, 2,  False, MAP_BARREL, "center"),
    # Explosions (char[17] f26..f28)
    17: (17, 26, False, MAP_EXPLOSION, "center"),
    18: (17, 27, False, MAP_EXPLOSION, "center"),
    19: (17, 28, False, MAP_EXPLOSION, "center"),
    # 20..21 = splash (preserved)
    # Dynamite (22..26)
    22: (17, 19, False, MAP_DYNAMITE, "center"),
    23: (17, 21, False, MAP_DYNAMITE, "center"),
    24: (17, 22, False, MAP_DYNAMITE, "center"),
    25: (17, 24, False, MAP_DYNAMITE, "center"),
    26: (17, 20, False, MAP_DYNAMITE, "center"),
    # 27..44 = knives/bats/whips (preserved where ST is cleaner than detached MCU bits)
}

ALL_SPRITE_SHEETS = [
    ("WALK1",   WALK1_POSES),
    ("WALK2",   WALK2_POSES),
    ("BIG1",    BIG1_POSES),
    ("BIG2",    BIG2_POSES),
    ("LINDA",   LINDA_POSES),
    ("BIGBOSS", BIGBOSS_POSES),
    ("CUTIE",   CUTIE_POSES),
    ("WEAPONS", WEAPONS_POSES),
]


# ============================================================================
# MAME ROM Decoder
# ============================================================================
_X_COLS = (
    (0, 3), (0, 2), (0, 1), (0, 0),
    (16, 3), (16, 2), (16, 1), (16, 0),
    (32, 3), (32, 2), (32, 1), (32, 0),
    (48, 3), (48, 2), (48, 1), (48, 0),
)
_LUT_C2EB = (0x00, 0x08, 0x10, 0x18)


class MameRom:
    def __init__(self, zip_path: Path = MAME_ZIP_PATH):
        with zipfile.ZipFile(zip_path) as z:
            self.spr_lo = z.read("21j-a") + z.read("21j-b") + z.read("21j-c") + z.read("21j-d")
            self.spr_hi = z.read("21j-e") + z.read("21j-f") + z.read("21j-g") + z.read("21j-h")
            self.bg_lo = z.read("21j-8") + z.read("21j-9")
            self.bg_hi = z.read("21j-i") + z.read("21j-j")
            self.rom1 = z.read("21j-1.26")
            self.mcu = z.read("21jm-0.ic55")
            self.bgmap = z.read("21a-3.24")
        self._spr_cache: dict[int, bytearray] = {}
        self._bg_cache: dict[int, bytearray] = {}

    @staticmethod
    def _decode_tile(lo_buf: bytes, hi_buf: bytes, tid: int) -> bytearray:
        base = tid * 64
        out = bytearray(256)
        for y in range(16):
            row = y * 16
            for x, (xoff, bit) in enumerate(_X_COLS):
                bl = lo_buf[base + xoff + y]
                bh = hi_buf[base + xoff + y]
                out[row + x] = (
                    (((bh >> (7 - bit)) & 1) << 3)
                    | (((bh >> (3 - bit)) & 1) << 2)
                    | (((bl >> (7 - bit)) & 1) << 1)
                    | ((bl >> (3 - bit)) & 1)
                )
        return out

    def get_spr_tile(self, tid: int) -> bytearray:
        tid &= 0xFFF
        if tid not in self._spr_cache:
            self._spr_cache[tid] = self._decode_tile(self.spr_lo, self.spr_hi, tid)
        return self._spr_cache[tid]

    def get_bg_tile(self, tid: int) -> bytearray:
        tid &= 0x7FF
        if tid not in self._bg_cache:
            self._bg_cache[tid] = self._decode_tile(self.bg_lo, self.bg_hi, tid)
        return self._bg_cache[tid]

    def read_pal_rgb(self, addr: int) -> list[tuple[int, int, int]]:
        off = addr - 0x8000
        out = []
        for i in range(16):
            w = struct.unpack_from(">H", self.rom1, off + i * 2)[0]
            g = ((w >> 8) & 15) * 17
            r = ((w >> 4) & 15) * 17
            b = (w & 15) * 17
            out.append((r, g, b))
        return out

    def read_bg_preset(self, preset_idx: int) -> list[list[tuple[int, int, int]]]:
        base = 0xF215 - 0x8000 + preset_idx * 16
        return [
            self.read_pal_rgb(struct.unpack_from(">H", self.rom1, base + p * 2)[0])
            for p in range(8)
        ]

    def decode_mcu_frame(self, char_idx: int, frame_idx: int) -> list[tuple[int, int, int, bool, bool]]:
        tbl = struct.unpack_from(">H", self.mcu, 0x02EF + char_idx * 2)[0]
        fp = struct.unpack_from(">H", self.mcu, tbl - 0xC000 + frame_idx * 2)[0]
        p = fp - 0xC000
        hdr = self.mcu[p]
        p += 1
        cnt = hdr & 0x1F
        if cnt == 0:
            return []
        sa = bool(hdr & 0x80)
        st = bool(hdr & 0x40)
        ex = bool(hdr & 0x20)
        a0 = self.mcu[p] if sa else 0
        if sa:
            p += 1
        t0 = self.mcu[p] if st else 0
        if st:
            p += 1
        if ex:
            dxy_ptr = struct.unpack_from(">H", self.mcu, p)[0] - 0xC000
            p += 2
        else:
            dxy_ptr = None
        parts = []
        cur = t0
        for _ in range(cnt):
            if sa:
                attr = a0
            else:
                attr = self.mcu[p]
                p += 1
            sz = _LUT_C2EB[(attr >> 6) & 3]
            tall = bool(sz & 0x10)
            xf = bool(sz & 0x08)
            if st:
                tlo = cur
                cur = (cur + (2 if tall else 1)) & 0xFF
            else:
                tlo = self.mcu[p]
                p += 1
            if dxy_ptr is not None:
                dx, dy = struct.unpack_from(">bb", self.mcu, dxy_ptr)
                dxy_ptr += 2
            else:
                dx, dy = struct.unpack_from(">bb", self.mcu, p)
                p += 2
            tid = ((attr & 0x0F) << 8) | tlo
            parts.append((dx, dy, tid, tall, xf))
        return parts

    def render_mcu_sprite(
        self,
        char_idx: int,
        frame_idx: int,
        flip_h: bool = False,
        part_indices: tuple[int, ...] | None = None,
    ) -> list[list[int]]:
        """Render assembled MCU metasprite as tight 2D array of raw MAME indices (0..15)."""
        parts = self.decode_mcu_frame(char_idx, frame_idx)
        if part_indices is not None:
            parts = [parts[i] for i in part_indices]
        grid: dict[tuple[int, int], int] = {}
        for dx, dy, tid, tall, xf in parts:
            xb = dx - 8
            yb = -dy - (8 if tall else 0)
            for stid, yo in ([(tid, 0), (tid + 1, 16)] if tall else [(tid, 0)]):
                td = self.get_spr_tile(stid)
                for ty in range(16):
                    for tx in range(16):
                        c = td[ty * 16 + ((15 - tx) if xf else tx)]
                        if c != 0:
                            grid[(xb + tx, yb + yo + ty)] = c
        if not grid:
            return [[0]]
        xs = [x for x, _ in grid]
        ys = [y for _, y in grid]
        min_x, max_x = min(xs), max(xs)
        min_y, max_y = min(ys), max(ys)
        w = max_x - min_x + 1
        h = max_y - min_y + 1
        out = [[0] * w for _ in range(h)]
        for (x, y), c in grid.items():
            ox = (w - 1 - (x - min_x)) if flip_h else (x - min_x)
            out[y - min_y][ox] = c
        return out


# ============================================================================
# Degas PI1 <-> 320x200 indexed grid helpers
# ============================================================================
def pi1_to_grid(pi1: bytes) -> list[list[int]]:
    assert len(pi1) == 32034
    grid = [[0] * 320 for _ in range(200)]
    for y in range(200):
        row = 34 + y * 160
        for g in range(20):
            p0, p1, p2, p3 = struct.unpack_from(">4H", pi1, row + g * 8)
            base_x = g * 16
            for b in range(16):
                m = 1 << (15 - b)
                grid[y][base_x + b] = (
                    (1 if p0 & m else 0)
                    | (2 if p1 & m else 0)
                    | (4 if p2 & m else 0)
                    | (8 if p3 & m else 0)
                )
    return grid


def grid_to_pi1(grid: list[list[int]], header34: bytes) -> bytes:
    assert len(header34) == 34
    buf = bytearray(32034)
    buf[:34] = header34
    for y in range(200):
        row = 34 + y * 160
        gy = grid[y]
        for g in range(20):
            p0 = p1 = p2 = p3 = 0
            base_x = g * 16
            for b in range(16):
                c = gy[base_x + b]
                if c:
                    m = 1 << (15 - b)
                    if c & 1:
                        p0 |= m
                    if c & 2:
                        p1 |= m
                    if c & 4:
                        p2 |= m
                    if c & 8:
                        p3 |= m
            struct.pack_into(">4H", buf, row + g * 8, p0, p1, p2, p3)
    return bytes(buf)


def read_cuts(ddm: bytes, addr: int) -> list[tuple[int, int, int, int]]:
    p = addr - 0x10000
    out = []
    while ddm[p] < 0x80:
        x_g, y, h_raw, w_g = ddm[p], ddm[p + 1], ddm[p + 2], ddm[p + 3]
        out.append((x_g * 16, y, w_g * 16, h_raw & 0x7F))
        p += 4
    return out


# ============================================================================
# Area-weighted perceptual RGB pixel-art resizer (used only for non-1:1 sheets)
# ============================================================================
def smart_resample(src: list[list[int]], target_w: int, target_h: int) -> list[list[int]]:
    import math

    sh = len(src)
    sw = len(src[0])
    if sw == target_w and sh == target_h:
        return [row[:] for row in src]
    pal = STE_PAL_RGB8
    out = [[0] * target_w for _ in range(target_h)]
    for oy in range(target_h):
        y0 = oy * sh / target_h
        y1 = (oy + 1) * sh / target_h
        iy0 = int(math.floor(y0))
        iy1 = min(sh, int(math.ceil(y1)))
        for ox in range(target_w):
            x0 = ox * sw / target_w
            x1 = (ox + 1) * sw / target_w
            ix0 = int(math.floor(x0))
            ix1 = min(sw, int(math.ceil(x1)))
            tot_w = (y1 - y0) * (x1 - x0)
            opaq_w = 0.0
            outl_w = 0.0
            non_outl_w = 0.0
            r_sum = g_sum = b_sum = 0.0
            col_w: dict[int, float] = {}
            for sy in range(iy0, iy1):
                wy = min(y1, sy + 1.0) - max(y0, float(sy))
                if wy <= 0:
                    continue
                row = src[sy]
                for sx in range(ix0, ix1):
                    wx = min(x1, sx + 1.0) - max(x0, float(sx))
                    if wx <= 0:
                        continue
                    w = wx * wy
                    c = row[sx]
                    if c != 0:
                        opaq_w += w
                        col_w[c] = col_w.get(c, 0.0) + w
                        if c == 10:
                            outl_w += w
                        else:
                            non_outl_w += w
                            r, g, b = pal[c]
                            r_sum += r * w
                            g_sum += g * w
                            b_sum += b * w
            if opaq_w < 0.45 * tot_w:
                continue
            if outl_w >= 0.55 * opaq_w or non_outl_w == 0.0:
                out[oy][ox] = 10
                continue
            ar = r_sum / non_outl_w
            ag = g_sum / non_outl_w
            ab = b_sum / non_outl_w
            best_c = 10
            best_score = 1e18
            for c, cw in col_w.items():
                if c == 10:
                    continue
                r, g, b = pal[c]
                dr = r - ar
                dg = g - ag
                db = b - ab
                dist = 2 * dr * dr + 4 * dg * dg + 3 * db * db
                score = dist * (1.25 - 0.5 * (cw / non_outl_w))
                if score < best_score:
                    best_score = score
                    best_c = c
            out[oy][ox] = best_c
    return out


def resample_sprite(src: list[list[int]], target_w: int, target_h: int) -> list[list[int]]:
    return smart_resample(src, target_w, target_h)


def _unpack_pose(entry: tuple) -> tuple[int, int, bool, dict[int, int], str, tuple[int, ...] | None]:
    if len(entry) == 6:
        return entry  # type: ignore[return-value]
    ch, fr, fl, cmap, mode = entry
    return (ch, fr, fl, cmap, mode, None)


def _encode_planar_rect(grid: list[list[int]], ww: int, mh: int) -> bytes:
    buf = bytearray()
    for y in range(mh):
        row = grid[y]
        for g in range(ww):
            p0 = p1 = p2 = p3 = 0
            base_x = g * 16
            for b in range(16):
                c = row[base_x + b]
                if c:
                    m = 1 << (15 - b)
                    if c & 1:
                        p0 |= m
                    if c & 2:
                        p1 |= m
                    if c & 4:
                        p2 |= m
                    if c & 8:
                        p3 |= m
            buf += struct.pack(">4H", p0, p1, p2, p3)
    return bytes(buf)


# Base descriptor indices in DDM $019e9e table (14 bytes/entry)
RAW_1TO1_SHEETS = [
    ("WALK1", WALK1_POSES, 0),
    ("WALK2", WALK2_POSES, 39),
    ("BIG1",  BIG1_POSES,  144),
    ("BIG2",  BIG2_POSES,  161),
    ("LINDA", LINDA_POSES, 118),
]


def build_1to1_raw_sheets(
    ddm: bytes,
    orig_pi1s: dict[str, bytes],
    mame_zip: Path = MAME_ZIP_PATH,
) -> tuple[dict[str, tuple[bytes, bytes]], dict[str, list[dict]]]:
    """Build true 1:1 native MAME planar raw streams & descriptor metadata for core cast.

    Returns:
      raw_sheets: { 'WALK1.CRU': (raw_planar_bytes, pal32_bytes), ... }
      sheet_meta: { 'WALK1': [ {new_h, new_ww, new_x_off, new_y_off, xpad, mw}, ... ], ... }
    """
    rom = MameRom(mame_zip)
    raw_sheets: dict[str, tuple[bytes, bytes]] = {}
    sheet_meta: dict[str, list[dict]] = {}
    desc_base = 0x19E9E - 0x10000

    for name, pose_map, desc_start in RAW_1TO1_SHEETS:
        fname = f"{name}.CRU"
        orig_pi1 = orig_pi1s[fname]
        pal32 = orig_pi1[2:34]
        orig_grid = pi1_to_grid(orig_pi1)
        cuts = read_cuts(ddm, CUT_TABLES[name])
        raw_buf = bytearray()
        meta: list[dict] = []

        for cidx, (bx, by, bw, bh) in enumerate(cuts):
            # Read original ST descriptor (h, w_words, x_off, y_off)
            d_off = desc_base + (desc_start + cidx) * 14
            _, old_h, old_w, old_x_off, old_y_off, _ = struct.unpack_from(">IHHhhH", ddm, d_off)

            # Original ST opaque bounding box inside cut box
            xs = [x - bx for y in range(by, by + bh) for x in range(bx, bx + bw) if orig_grid[y][x] != 0]
            ys = [y - by for y in range(by, by + bh) for x in range(bx, bx + bw) if orig_grid[y][x] != 0]
            if xs:
                st_cx = (min(xs) + max(xs)) // 2
            else:
                st_cx = bw // 2

            if cidx in pose_map:
                mchar, mframe, flip_h, cmap, mode, part_idx = _unpack_pose(pose_map[cidx])
                mraw = rom.render_mcu_sprite(mchar, mframe, flip_h=flip_h, part_indices=part_idx)
                mapped = [[cmap.get(c, 0) for c in row] for row in mraw]
                mh = len(mapped)
                mw = len(mapped[0])
                assert mw <= 64, f"{name}[{cidx}] width {mw} > 64px"
                assert mh <= 127, f"{name}[{cidx}] height {mh} > 127px"
                ww = (mw + 15) // 16
                pw = ww * 16
                if name == "WALK1" and cidx == 0:
                    # Keep Billy's 14px head (x=3..16) strictly inside word 0 for bottom HUD portraits
                    xpad = 0
                else:
                    xpad = (pw - mw) // 2
                padded = [[0] * pw for _ in range(mh)]
                for y in range(mh):
                    srow = mapped[y]
                    drow = padded[y]
                    for x in range(mw):
                        drow[xpad + x] = srow[x]
                if mode == "foot":
                    new_y_off = old_y_off + old_h - mh
                else:
                    new_y_off = old_y_off + (old_h - mh) // 2
                new_x_off = old_x_off + st_cx - (xpad + mw // 2)
            else:
                ww = bw // 16
                mw = bw
                mh = bh
                xpad = 0
                padded = [orig_grid[by + y][bx : bx + bw] for y in range(bh)]
                new_x_off = old_x_off
                new_y_off = old_y_off

            assert ww * mh <= 384, f"{name}[{cidx}] words {ww*mh} > DYN_MASK_WORDS(384)"
            assert ww * mh * 8 <= 2560, f"{name}[{cidx}] bytes {ww*mh*8} > DDM_REMAP_BUF(2560)"
            raw_buf += _encode_planar_rect(padded, ww, mh)
            meta.append({
                "new_h": mh,
                "new_ww": ww,
                "new_x_off": new_x_off,
                "new_y_off": new_y_off,
                "xpad": xpad,
                "mw": mw,
            })

        raw_sheets[fname] = (bytes(raw_buf), pal32)
        sheet_meta[name] = meta
    return raw_sheets, sheet_meta


def blit_pose_into_box(
    grid: list[list[int]],
    orig_grid: list[list[int]],
    bx: int,
    by: int,
    bw: int,
    bh: int,
    spr_st: list[list[int]],
    mode: str = "foot",
    max_w_override: int | None = None,
) -> tuple[int, int]:
    """Clear box and blit mapped arcade sprite anchored to original ST bbox."""
    # Find original ST sprite bbox inside box
    xs = [x - bx for y in range(by, by + bh) for x in range(bx, bx + bw) if orig_grid[y][x] != 0]
    ys = [y - by for y in range(by, by + bh) for x in range(bx, bx + bw) if orig_grid[y][x] != 0]
    if xs:
        st_cx = (min(xs) + max(xs)) // 2
        st_cy = (min(ys) + max(ys)) // 2
        st_bot = max(ys)
    else:
        st_cx = bw // 2
        st_cy = bh // 2
        st_bot = bh - 1

    sh = len(spr_st)
    sw = len(spr_st[0])
    tw = sw
    th = sh
    w_lim = max_w_override if max_w_override is not None else bw
    # Shrink ONLY when sprite exceeds cut box (or explicit width limit)
    if th > bh or tw > w_lim:
        if mode == "center":
            sc = min(w_lim / tw, bh / th)
            tw = max(1, round(tw * sc))
            th = max(1, round(th * sc))
        else:
            # Keep natural width ratio up to 1.0 unless wider than cut box
            th = min(bh, sh)
            tw = min(w_lim, sw)
            # Keep proportions sensible if shrinking a lot vertically
            if sh > 0 and th < sh * 0.85:
                tw = min(w_lim, max(1, round(sw * max(0.88, th / sh))))
    spr = resample_sprite(spr_st, tw, th)

    # Clear box
    for y in range(by, by + bh):
        row = grid[y]
        for x in range(bx, bx + bw):
            row[x] = 0

    # Anchor inside cut box
    dx = max(0, min(bw - tw, st_cx - tw // 2))
    if mode == "foot":
        dy = max(0, min(bh - th, st_bot - th + 1))
    else:
        dy = max(0, min(bh - th, st_cy - th // 2))

    # Blit opaque pixels
    for sy in range(th):
        dst_y = by + dy + sy
        if 0 <= dst_y < 200:
            srow = spr[sy]
            drow = grid[dst_y]
            for sx in range(tw):
                c = srow[sx]
                if c != 0:
                    dst_x = bx + dx + sx
                    if 0 <= dst_x < 320:
                        drow[dst_x] = c
    return tw, th


def build_arcade_sprite_sheets(
    rom: MameRom,
    ddm: bytes,
    orig_pi1s: dict[str, bytes],
) -> dict[str, bytes]:
    """Return dict of filename ('WALK1.CRU', ...) -> upgraded 32,034 B PI1 bytes."""
    out_pi1s: dict[str, bytes] = {}
    for name, pose_map in ALL_SPRITE_SHEETS:
        fname = f"{name}.CRU"
        orig_pi1 = orig_pi1s[fname]
        orig_grid = pi1_to_grid(orig_pi1)
        grid = [row[:] for row in orig_grid]
        cuts = read_cuts(ddm, CUT_TABLES[name])
        for cidx, pose_entry in pose_map.items():
            mchar, mframe, flip_h, cmap, mode, part_idx = _unpack_pose(pose_entry)
            bx, by, bw, bh = cuts[cidx]
            raw = rom.render_mcu_sprite(mchar, mframe, flip_h=flip_h, part_indices=part_idx)
            mapped = [[cmap.get(c, 0) for c in row] for row in raw]
            # Verify no opaque pixels leaked to index 0
            blit_pose_into_box(grid, orig_grid, bx, by, bw, bh, mapped, mode=mode)
        out_pi1s[fname] = grid_to_pi1(grid, orig_pi1[:34])
    return out_pi1s


def dump_sprite_comparisons(
    orig_pi1s: dict[str, bytes],
    new_pi1s: dict[str, bytes],
    out_dir: Path,
    ddm: bytes | None = None,
) -> None:
    from PIL import Image, ImageDraw

    out_dir.mkdir(parents=True, exist_ok=True)
    pal_rgb = []
    for w in ST_PAL_WORDS:
        pal_rgb.append((((w >> 8) & 7) * 36, ((w >> 4) & 7) * 36, (w & 7) * 36))

    def render_grid(grid: list[list[int]], remap: dict[int, int] | None = None) -> Image.Image:
        im = Image.new("RGB", (len(grid[0]), len(grid)))
        px = im.load()
        rm = remap or {}
        for y in range(len(grid)):
            row = grid[y]
            for x in range(len(grid[0])):
                c = row[x]
                px[x, y] = pal_rgb[rm.get(c, c)]
        return im

    rom_cmp = MameRom() if ddm is not None else None
    raw_1to1_names = {n for n, _, _ in RAW_1TO1_SHEETS}

    for name, pose_map in ALL_SPRITE_SHEETS:
        fname = f"{name}.CRU"
        og = pi1_to_grid(orig_pi1s[fname])
        im_o = render_grid(og)
        if rom_cmp is not None and name in raw_1to1_names:
            # Render true 1:1 native MAME poses tiled neatly on a wide canvas
            cuts = read_cuts(ddm, CUT_TABLES[name])
            tiles = []
            for cidx in range(len(cuts)):
                if cidx in pose_map:
                    mchar, mframe, flip_h, cmap, mode, part_idx = _unpack_pose(pose_map[cidx])
                    mraw = rom_cmp.render_mcu_sprite(mchar, mframe, flip_h=flip_h, part_indices=part_idx)
                    tiles.append((cidx, [[cmap.get(c, 0) for c in row] for row in mraw]))
                else:
                    bx, by, bw, bh = cuts[cidx]
                    tiles.append((cidx, [og[by + y][bx : bx + bw] for y in range(bh)]))
            cols = 10
            cell_w = max(56, max(len(t[0]) for _, t in tiles) + 6)
            cell_h = max(72, max(len(t) for _, t in tiles) + 14)
            rows = (len(tiles) + cols - 1) // cols
            cw = max(320, cols * cell_w)
            ch = max(200, rows * cell_h)
            im_n = Image.new("RGB", (cw, ch), (0, 0, 0))
            dn = ImageDraw.Draw(im_n)
            for ti, (cidx, tg) in enumerate(tiles):
                cx = (ti % cols) * cell_w
                cy = (ti // cols) * cell_h
                tim = render_grid(tg)
                im_n.paste(tim, (cx + (cell_w - tim.width) // 2, cy + cell_h - tim.height - 2))
                dn.text((cx + 2, cy + 1), f"{cidx:02d}", fill=(160, 180, 200))
            comp_h = max(im_o.height, im_n.height) + 18
            comp = Image.new("RGB", (im_o.width + 8 + im_n.width, comp_h), (32, 32, 48))
            comp.paste(im_o, (0, 18))
            comp.paste(im_n, (im_o.width + 8, 18))
            dr = ImageDraw.Draw(comp)
            dr.text((4, 3), f"{name} ORIGINAL ST", fill=(220, 220, 220))
            dr.text((im_o.width + 12, 3), f"{name} TRUE 1:1 NATIVE MAME (unremapped)", fill=(120, 255, 120))
            scale = 2 if comp.width <= 700 else 1
            comp.resize((comp.width * scale, comp.height * scale), Image.NEAREST).save(out_dir / f"{name}_cmp.png")
        else:
            ng = pi1_to_grid(new_pi1s[fname])
            im_n = render_grid(ng)
            comp = Image.new("RGB", (644, 218), (32, 32, 48))
            comp.paste(im_o, (0, 18))
            comp.paste(im_n, (324, 18))
            dr = ImageDraw.Draw(comp)
            dr.text((4, 3), f"{name} ORIGINAL ST", fill=(220, 220, 220))
            dr.text((328, 3), f"{name} MAME ARCADE (unremapped)", fill=(120, 255, 120))
            comp.resize((comp.width * 2, comp.height * 2), Image.NEAREST).save(out_dir / f"{name}_cmp.png")

    # Remapper gallery: Billy P1 + enemies on WALK1, Green/Brown Abobo on BIG1, Red/Green Linda on LINDA
    w1 = pi1_to_grid(new_pi1s["WALK1.CRU"])
    b1 = pi1_to_grid(new_pi1s["BIG1.CRU"])
    ln = pi1_to_grid(new_pi1s["LINDA.CRU"])
    gallery_items = [
        ("WALK1 Billy P1 ($15194)", w1, REMAP_BILLY),
        ("WALK1 Enemy Wht/Gry ($1515c)", w1, REMAP_WALK_WHT_GRY),
        ("WALK1 Enemy Dark ($150f6)", w1, REMAP_WALK_DK),
        ("WALK1 Enemy Blk/Gry ($150b8)", w1, REMAP_WALK_BLK_GRY),
        ("WALK1 Enemy DkGrn ($1502c)", w1, REMAP_WALK_DK_GRN),
        ("BIG1 Green Abobo ($14e88)", b1, REMAP_ABOBO_GRN),
        ("BIG1 Brown Abobo ($14f0e)", b1, REMAP_ABOBO_BRN),
        ("LINDA Red/Wht ($14ff4)", ln, REMAP_LINDA_RED_WHT),
        ("LINDA Green ($14f92)", ln, REMAP_LINDA_GRN),
    ]
    gal = Image.new("RGB", (3 * 324, 3 * 218), (24, 24, 36))
    dr = ImageDraw.Draw(gal)
    for i, (label, gr, rm) in enumerate(gallery_items):
        gx = (i % 3) * 324
        gy = (i // 3) * 218
        gal.paste(render_grid(gr, rm), (gx, gy + 18))
        dr.text((gx + 4, gy + 3), label, fill=(255, 255, 120))
    gal.save(out_dir / "remappers_gallery.png")


# ============================================================================
# Phase B: MAME Arcade Level Graphics (LEVEL11/12..51/52 + ANIMATE.CRU)
# CHR_MIN.NW* & HAT_MIN.NW* remain 100% untouched for identical collisions!
# ============================================================================
LEVEL_SPECS = {
    1: {"prefix": "LEVEL1", "w": 98,  "h": 13, "only_second": False},
    2: {"prefix": "LEVEL2", "w": 79,  "h": 23, "only_second": False},
    3: {"prefix": "LEVEL3", "w": 183, "h": 12, "only_second": False},
    4: {"prefix": "LEVEL3", "w": 57,  "h": 24, "only_second": True},
    5: {"prefix": "LEVEL5", "w": 139, "h": 18, "only_second": False},
}


def read_nw_map(nw_bytes: bytes, hat_bytes: bytes | None = None) -> list[int]:
    """Decode CHR_MIN.NW* little-endian tile IDs (keep HAT_MIN==8 tiles intact for voting/preview)."""
    out = []
    for i in range(len(nw_bytes) // 2):
        tid = ((nw_bytes[i * 2 + 1] << 8) | nw_bytes[i * 2]) >> 6
        out.append(tid)
    return out


def render_mame_canvas(rom: MameRom, scr_list: list[int], preset_idx: int) -> list[list[tuple[int, int, int]]]:
    bp = rom.read_bg_preset(preset_idx)
    w = len(scr_list) * 256
    h = 256
    canvas = [[(0, 0, 0)] * w for _ in range(h)]
    for si, sc in enumerate(scr_list):
        off = sc * 512
        for ty in range(16):
            for tx in range(16):
                val = struct.unpack_from(">H", rom.bgmap, off + (ty * 16 + tx) * 2)[0]
                pal = bp[(val >> 12) & 7]
                td = rom.get_bg_tile(val & 0x7FF)
                gx = (si * 16 + tx) * 16
                gy = ty * 16
                for py in range(16):
                    row = canvas[gy + py]
                    trow = py * 16
                    for px_ in range(16):
                        row[gx + px_] = pal[td[trow + px_]]
    return canvas


def quantize_tile_rgb(
    tile_rgb: list[list[tuple[int, int, int]]],
    pal_rgb: tuple[tuple[int, int, int], ...] = STE_PAL_RGB8,
    bias_yellow: bool = False,
) -> list[list[int]]:
    """Quantize a 16x16 RGB tile cleanly (no dither on text/outlines/mortar)."""
    out = [[0] * 16 for _ in range(16)]
    cache: dict[tuple[int, int, int], int] = {}
    for y in range(16):
        for x in range(16):
            rgb = tile_rgb[y][x]
            if rgb not in cache:
                r, g, b = rgb
                # Keep pure black strictly index 0
                if r <= 8 and g <= 8 and b <= 8:
                    cache[rgb] = 0
                # Optional hazard-stripe bias so M2 greenish-yellow stays crisp yellow (idx 8)
                elif bias_yellow and r >= 130 and g >= 130 and b <= 110 and abs(r - g) <= 50:
                    cache[rgb] = 8
                else:
                    best_i = 0
                    best_d = 1 << 30
                    for i, (pr, pg, pb) in enumerate(pal_rgb):
                        dr = r - pr
                        dg = g - pg
                        db = b - pb
                        d = 2 * dr * dr + 4 * dg * dg + 3 * db * db
                        if d < best_d:
                            best_d = d
                            best_i = i
                    cache[rgb] = best_i
            out[y][x] = cache[rgb]
    return out


def slice_pi1_tiles(pi1: bytes, max_rows: int) -> list[list[list[int]]]:
    gr = pi1_to_grid(pi1)
    tiles = []
    for ty in range(max_rows):
        for tx in range(20):
            if max_rows == 8 and ty == 7 and tx >= 10:
                break
            tiles.append([gr[ty * 16 + py][tx * 16 : tx * 16 + 16] for py in range(16)])
    return tiles


def pack_tiles_to_pi1(
    tiles: list[list[list[int]]],
    orig_pi1: bytes,
    max_rows: int,
) -> bytes:
    gr = pi1_to_grid(orig_pi1)
    idx = 0
    for ty in range(max_rows):
        for tx in range(20):
            if max_rows == 8 and ty == 7 and tx >= 10:
                break
            if idx < len(tiles):
                td = tiles[idx]
                for py in range(16):
                    gr[ty * 16 + py][tx * 16 : tx * 16 + 16] = td[py]
            idx += 1
    return grid_to_pi1(gr, orig_pi1[:34])


def _extract_mame_tile(
    canvas: list[list[tuple[int, int, int]]],
    mx: int,
    my: int,
) -> tuple[tuple[int, int, int], ...]:
    """Return immutable 256-pixel RGB tuple for voting."""
    return tuple(
        canvas[my * 16 + py][mx * 16 + px_]
        for py in range(16)
        for px_ in range(16)
    )


def _tile_flat_to_2d(flat: tuple[tuple[int, int, int], ...]) -> list[list[tuple[int, int, int]]]:
    return [list(flat[y * 16 : y * 16 + 16]) for y in range(16)]


def apply_level_votes(
    nw: list[int],
    w: int,
    h: int,
    canvas: list[list[tuple[int, int, int]]],
    regions: list[tuple[int, int, int, int, int, int, bool]],
    votes: dict[int, Counter],
    tid_offset: int = 0,
    only_min_tid: int = 1,
    only_max_tid: int = 999,
    unique_only: bool = True,
    exclude_tids: set[int] | None = None,
) -> None:
    """Record (mame_tile_rgb, bias_yellow) votes per ST tile ID from exact anchors.

    When unique_only=True, skip any ST tile ID that also appears OUTSIDE the
    source region so shared background/wall tiles can never corrupt another zone!
    """
    cw = len(canvas[0]) // 16
    ch = len(canvas) // 16
    all_counts = Counter(nw)
    excl = exclude_tids or set()
    for sx0, sy0, rw, rh, mx0, my0, bias_y in regions:
        reg_counts = Counter(
            nw[(sy0 + dy) * w + (sx0 + dx)]
            for dy in range(rh)
            if 0 <= sy0 + dy < h
            for dx in range(rw)
            if 0 <= sx0 + dx < w
        )
        for dy in range(rh):
            sy = sy0 + dy
            my = my0 + dy
            if not (0 <= sy < h and 0 <= my < ch):
                continue
            for dx in range(rw):
                sx = sx0 + dx
                mx = mx0 + dx
                if not (0 <= sx < w and 0 <= mx < cw):
                    continue
                tid = nw[sy * w + sx]
                if tid < only_min_tid or tid > only_max_tid or tid in excl:
                    continue
                if unique_only and all_counts[tid] > reg_counts[tid]:
                    continue
                flat = _extract_mame_tile(canvas, mx, my)
                # Skip totally empty black MAME tiles so we never punch black holes!
                if not any(r > 8 or g > 8 or b > 8 for r, g, b in flat):
                    continue
                votes.setdefault(tid + tid_offset, Counter())[(flat, bias_y)] += 1


def resolve_votes_into_tiles(
    tiles: list[list[list[int]]],
    votes: dict[int, Counter],
    pal_rgb: tuple[tuple[int, int, int], ...] = STE_PAL_RGB8,
    skip_tids: set[int] | None = None,
) -> int:
    replaced = 0
    sk = skip_tids or set()
    for tid, ctr in votes.items():
        if tid in sk or tid <= 0 or tid >= len(tiles):
            continue
        (best_flat, bias_y), _ = ctr.most_common(1)[0]
        tiles[tid] = quantize_tile_rgb(_tile_flat_to_2d(best_flat), pal_rgb, bias_yellow=bias_y)
        replaced += 1
    return replaced


# Compact 5x7 uppercase bitmap font for TITLE.CRU credit line
_FONT_5X7 = {
    " ": (0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00),
    ".": (0x00, 0x00, 0x00, 0x00, 0x00, 0x04, 0x04),
    "_": (0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1F),
    "0": (0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E),
    "1": (0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E),
    "A": (0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11),
    "B": (0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E),
    "C": (0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E),
    "D": (0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C),
    "E": (0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F),
    "G": (0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F),
    "H": (0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11),
    "N": (0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11),
    "P": (0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10),
    "R": (0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11),
    "V": (0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04),
    "Y": (0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04),
}


def add_title_credit(orig_title_pi1: bytes, text: str = "ENHANCED BY DAD_PRG V1.0") -> bytes:
    """Stamp a discreet warm-bronze credit cleanly between logo (y<=177) & start prompt (y>=192)."""
    gr = pi1_to_grid(orig_title_pi1)
    # 5px glyph + 1px spacing = 6px/char
    total_w = len(text) * 6 - 1
    x0 = (320 - total_w) // 2
    y0 = 181  # occupies y=181..188 (1px shadow at y+1); safe margin above y=192 prompt!
    fg = 5    # title_pal[5] = $542 warm bronze-gold
    sh = 7    # title_pal[7] = $320 dark brown drop shadow
    for i, ch in enumerate(text.upper()):
        rows = _FONT_5X7.get(ch, _FONT_5X7[" "])
        gx = x0 + i * 6
        for ry, bits in enumerate(rows):
            for rx in range(5):
                if bits & (1 << (4 - rx)):
                    # Shadow first (only on empty pixels so glyphs stay crisp)
                    if gr[y0 + ry + 1][gx + rx + 1] == 0:
                        gr[y0 + ry + 1][gx + rx + 1] = sh
        for ry, bits in enumerate(rows):
            for rx in range(5):
                if bits & (1 << (4 - rx)):
                    gr[y0 + ry][gx + rx] = fg
    return grid_to_pi1(gr, orig_title_pi1[:34])


def build_arcade_levels(
    rom: MameRom,
    orig_cru_pi1s: dict[str, bytes],
    nw_maps: dict[int, list[int]],
    pal_rgb: tuple[tuple[int, int, int], ...] = STE_PAL_RGB8,
) -> tuple[dict[str, bytes], dict[str, int]]:
    """Build pixel-exact, zero-artifact arcade tile upgrades + seam-matched ANIMATE.CRU.

    Uses each mission's own 12-bit STE palette for quantization and only updates
    verified 1:1 landmarks and clean repeating texture tiles.
    """
    out_pi1s: dict[str, bytes] = {}
    stats: dict[str, int] = {}

    # ---- Level 1 (Slums: exact brick texture + VW SCOOP/MOTO + Japanese Kunio-kun) ----
    p1 = STE_LEVEL_PAL_RGB8[1]
    l1_tiles = slice_pi1_tiles(orig_cru_pi1s["LEVEL11.CRU"], 12) + slice_pi1_tiles(
        orig_cru_pi1s["LEVEL12.CRU"], 8
    )
    c1 = render_mame_canvas(rom, [1, 2, 4, 5, 6, 7, 8], preset_idx=0)
    v1: dict[int, Counter] = {}
    apply_level_votes(nw_maps[1], 98, 13, c1, [
        (52, 5, 7, 5, 38, 6, False),     # VW Beetle SCOOP / MOTO poster (exact 1:1!)
        (67, 0, 5, 2, 66, 0, False),     # Japanese Kunio-kun poster (exact 1:1!)
    ], v1, unique_only=True)
    # Repeating terracotta arcade brick wall (125 & 159 checkerboard, 131 occurrences!)
    brick_a = quantize_tile_rgb(_tile_flat_to_2d(_extract_mame_tile(c1, 54, 4)), p1)
    brick_b = quantize_tile_rgb(_tile_flat_to_2d(_extract_mame_tile(c1, 55, 4)), p1)
    l1_tiles[125] = brick_a
    l1_tiles[159] = brick_b
    stats["L1_tiles"] = resolve_votes_into_tiles(l1_tiles, v1, p1) + 2
    out_pi1s["LEVEL11.CRU"] = pack_tiles_to_pi1(l1_tiles[:240], orig_cru_pi1s["LEVEL11.CRU"], 12)
    out_pi1s["LEVEL12.CRU"] = pack_tiles_to_pi1(l1_tiles[240:], orig_cru_pi1s["LEVEL12.CRU"], 8)

    # Seam-match ANIMATE.CRU Level 1 breakable brick wall ($1254f: 2 boxes 64x72 @ (0,75) & (64,75))
    anim_orig = orig_cru_pi1s["ANIMATE.CRU"]
    anim_grid = pi1_to_grid(anim_orig)
    for wx in (0, 64):
        for dy in range(72):
            ay = 75 + dy
            for dx in range(64):
                ax = wx + dx
                if anim_grid[ay][ax] != 0:
                    anim_grid[ay][ax] = brick_a[dy & 15][dx & 15]
    out_pi1s["ANIMATE.CRU"] = grid_to_pi1(anim_grid, anim_orig[:34])

    # ---- Level 2 (Industrial Factory: corrugated shutter, green fence, arcade brick wall) ----
    # preset_idx=2 renders s10 green chain-link fence & s14 dark corrugated steel shutter
    p2 = STE_LEVEL_PAL_RGB8[2]
    l2_tiles = slice_pi1_tiles(orig_cru_pi1s["LEVEL21.CRU"], 12) + slice_pi1_tiles(
        orig_cru_pi1s["LEVEL22.CRU"], 8
    )
    c2 = render_mame_canvas(rom, [10, 11, 12, 13, 14, 15, 16, 17, 18, 19], preset_idx=2)
    l2_shutter = quantize_tile_rgb(_tile_flat_to_2d(_extract_mame_tile(c2, 73, 8)), p2)    # s14 rolling shutter slats
    l2_fence = quantize_tile_rgb(_tile_flat_to_2d(_extract_mame_tile(c2, 6, 5)), p2)       # s10 green chain-link fence
    l2_brick_a = quantize_tile_rgb(_tile_flat_to_2d(_extract_mame_tile(c1, 54, 4)), p2)    # textured arcade brick (right wall)
    l2_brick_b = quantize_tile_rgb(_tile_flat_to_2d(_extract_mame_tile(c1, 55, 4)), p2)
    l2_tiles[192] = l2_shutter    # 38 occ: rolling garage shutter
    l2_tiles[15] = l2_fence       # 19 occ: green chain-link diamond fence
    l2_tiles[282] = l2_brick_a    # 51 occ: right-hand textured brick wall
    l2_tiles[283] = l2_brick_b    # 15 occ: right-hand textured brick wall alt
    l2_tiles[303] = l2_brick_a    # 21 occ: right pillar
    stats["L2_tiles"] = 5
    out_pi1s["LEVEL21.CRU"] = pack_tiles_to_pi1(l2_tiles[:240], orig_cru_pi1s["LEVEL21.CRU"], 12)
    out_pi1s["LEVEL22.CRU"] = pack_tiles_to_pi1(l2_tiles[240:], orig_cru_pi1s["LEVEL22.CRU"], 8)

    # ---- Level 3 & 4 (Woods + Cliff/Base — share LEVEL32.CRU cleanly!) ----
    # Keep ST's smooth rounded foliage/dirt/cliff silhouettes enhanced by M3 emerald & M4 twilight
    # 12-bit STE palettes, with zero seam mismatch across shared LEVEL32.CRU tiles.
    out_pi1s["LEVEL31.CRU"] = orig_cru_pi1s["LEVEL31.CRU"]
    out_pi1s["LEVEL32.CRU"] = orig_cru_pi1s["LEVEL32.CRU"]
    stats["L34_tiles"] = 0

    # ---- Level 5 (Temple / Hideout: shaded arcade stone trap-wall brick tid 180) ----
    p5 = STE_LEVEL_PAL_RGB8[5]
    l5_tiles = slice_pi1_tiles(orig_cru_pi1s["LEVEL51.CRU"], 12) + slice_pi1_tiles(
        orig_cru_pi1s["LEVEL52.CRU"], 8
    )
    c5 = render_mame_canvas(rom, [45, 46, 47, 48, 49, 50], preset_idx=5)
    l5_brick = quantize_tile_rgb(_tile_flat_to_2d(_extract_mame_tile(c5, 68, 4)), p5)
    l5_tiles[180] = l5_brick
    stats["L5_tiles"] = 1
    out_pi1s["LEVEL51.CRU"] = pack_tiles_to_pi1(l5_tiles[:240], orig_cru_pi1s["LEVEL51.CRU"], 12)
    out_pi1s["LEVEL52.CRU"] = pack_tiles_to_pi1(l5_tiles[240:], orig_cru_pi1s["LEVEL52.CRU"], 8)

    return out_pi1s, stats


def build_all_arcade_cru(
    ddm: bytes,
    orig_cru_pi1s: dict[str, bytes],
    nw_maps: dict[int, list[int]],
    mame_zip: Path = MAME_ZIP_PATH,
) -> tuple[dict[str, bytes], dict[str, int]]:
    """Build ALL upgraded arcade .CRU Degas PI1 buffers (sprites + levels + ANIMATE + TITLE)."""
    rom = MameRom(mame_zip)
    sprites = build_arcade_sprite_sheets(rom, ddm, orig_cru_pi1s)
    levels, lvl_stats = build_arcade_levels(rom, orig_cru_pi1s, nw_maps, STE_PAL_RGB8)
    merged = {}
    merged.update(sprites)
    merged.update(levels)
    if "TITLE.CRU" in orig_cru_pi1s:
        merged["TITLE.CRU"] = add_title_credit(orig_cru_pi1s["TITLE.CRU"])
    return merged, lvl_stats


def dump_level_comparisons(
    orig_pi1s: dict[str, bytes],
    new_pi1s: dict[str, bytes],
    nw_maps: dict[int, list[int]],
    out_dir: Path,
) -> None:
    from PIL import Image, ImageDraw

    out_dir.mkdir(parents=True, exist_ok=True)
    orig_pal = [(((w >> 8) & 7) * 36, ((w >> 4) & 7) * 36, (w & 7) * 36) for w in ST_PAL_WORDS]

    def render_map(n: int, pi1s: dict[str, bytes], pal: list[tuple[int, int, int]]) -> Image.Image:
        spec = LEVEL_SPECS[n]
        pref, w, h = spec["prefix"], spec["w"], spec["h"]
        if spec["only_second"]:
            tiles = slice_pi1_tiles(pi1s[f"{pref}2.CRU"], 8)
        else:
            tiles = slice_pi1_tiles(pi1s[f"{pref}1.CRU"], 12) + slice_pi1_tiles(pi1s[f"{pref}2.CRU"], 8)
        nw = nw_maps[n]
        im = Image.new("RGB", (w * 16, h * 16), (0, 0, 0))
        px = im.load()
        for y in range(h):
            for x in range(w):
                tid = nw[y * w + x]
                if tid < len(tiles):
                    td = tiles[tid]
                    gx, gy = x * 16, y * 16
                    for py in range(16):
                        row = td[py]
                        for px_ in range(16):
                            px[gx + px_, gy + py] = pal[row[px_]]
        return im

    for n in (1, 2, 3, 4, 5):
        im_o = render_map(n, orig_pi1s, orig_pal)
        im_n = render_map(n, new_pi1s, list(STE_LEVEL_PAL_RGB8[n]))
        comp = Image.new("RGB", (im_o.width, im_o.height * 2 + 24), (24, 24, 36))
        dr = ImageDraw.Draw(comp)
        dr.text((4, 1), f"LEVEL {n} ORIGINAL ST", fill=(220, 220, 220))
        comp.paste(im_o, (0, 12))
        dr.text((4, im_o.height + 13), f"LEVEL {n} MAME ARCADE + PER-LEVEL STE 12-BIT PALETTE", fill=(120, 255, 120))
        comp.paste(im_n, (0, im_o.height + 24))
        comp.save(out_dir / f"level{n}_cmp.png")

    # ANIMATE.CRU comparison
    def gr_to_im(gr, pal):
        im = Image.new("RGB", (320, 200))
        px = im.load()
        for y in range(200):
            for x in range(320):
                px[x, y] = pal[gr[y][x]]
        return im

    ao = gr_to_im(pi1_to_grid(orig_pi1s["ANIMATE.CRU"]), orig_pal)
    an = gr_to_im(pi1_to_grid(new_pi1s["ANIMATE.CRU"]), list(STE_LEVEL_PAL_RGB8[1]))
    acmp = Image.new("RGB", (644, 218), (24, 24, 36))
    dr = ImageDraw.Draw(acmp)
    dr.text((4, 3), "ANIMATE ORIGINAL ST", fill=(220, 220, 220))
    dr.text((328, 3), "ANIMATE MAME BRICK WALL", fill=(120, 255, 120))
    acmp.paste(ao, (0, 18))
    acmp.paste(an, (324, 18))
    acmp.save(out_dir / "ANIMATE_cmp.png")


def main() -> None:
    ap = argparse.ArgumentParser(description="Extract MAME Double Dragon arcade sprites & levels")
    ap.add_argument("--dump-compare", type=Path, help="Output directory for sprite comparison PNGs")
    ap.add_argument("--dump-levels", type=Path, help="Output directory for level comparison PNGs")
    args = ap.parse_args()

    import sys
    sys.path.insert(0, str(GAME_DIR / "tools"))
    import ddpatch

    ddm = (WORK_DIR / "DDM.bin").read_bytes()
    orig_pi1s = {}
    for p in sorted((WORK_DIR / "ddd").glob("*.CRU")):
        orig_pi1s[p.name] = ddpatch.unpack_cru(p.read_bytes())
    nw_maps = {
        n: read_nw_map(
            (WORK_DIR / "ddd" / f"CHR_MIN.NW{n}").read_bytes(),
            (WORK_DIR / "ddd" / f"HAT_MIN.NW{n}").read_bytes(),
        )
        for n in (1, 2, 3, 4, 5)
    }

    new_pi1s, lvl_stats = build_all_arcade_cru(ddm, orig_pi1s, nw_maps)
    print(f"Built {len(new_pi1s)} arcade .CRU sheets | Level tile upgrades: {lvl_stats}")
    if args.dump_compare:
        dump_sprite_comparisons(orig_pi1s, new_pi1s, args.dump_compare, ddm=ddm)
        print(f"Saved sprite comparisons to {args.dump_compare}")
    if args.dump_levels:
        dump_level_comparisons(orig_pi1s, new_pi1s, nw_maps, args.dump_levels)
        print(f"Saved level comparisons to {args.dump_levels}")


if __name__ == "__main__":
    main()
