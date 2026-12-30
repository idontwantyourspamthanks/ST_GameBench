#!/usr/bin/env python3
r"""Build standalone auto-booting Atari ST hard-disk (.vhd) release packages for every done game.

    python3 tools/make_game_vhds.py                  # build all 10 done games into games/done/<game>/dist/
    python3 tools/make_game_vhds.py hunter flood     # build only the named game(s)

Each .vhd is an 8 MB raw Atari ST ACSI/IDE/SCSI hard-disk image (same format as tools/make_hd_image.py):
  * LBA 0: HDDRIVER root sector + AHDI partition table (one 8 MB FAT16 BGM partition, bootable, checksum $1234)
  * LBA 2: HDDRIVER partition boot sector + FAT16 BPB
  * C:\HDDRIVER.SYS + DESKTOP.INF (TOS 1.x) + NEWDESK.INF (TOS 2.x/3.x)
  * Desktop-launched games sit in their folder (e.g. C:\HUNTER\START.TOS) with a `#Z` autorun line so they
    boot straight into the game on TOS 1.x/2.x/3.x.
  * Powermonger and Powermonger WW1 sit at C:\ root with C:\AUTO\WAR.PRG / C:\AUTO\WW1.PRG so they auto-boot
    directly from the AUTO phase as required.

Each game's output zip is written to games/done/<game>/dist/ matching that game's release naming, containing
the .vhd image and a README.TXT with Hatari, MiSTer, and real-hardware usage instructions.
"""
from __future__ import annotations

import argparse
import datetime
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HD = ROOT / "hd"
DONE = ROOT / "games" / "done"
SECTOR = 512
FIRST_LBA = 2
DEFAULT_SIZE_KB = 8192  # 8 MB: safely FAT16 (> 4085 clusters) with 4-7 MB free for saves; zeroes compress to ~0 in zip

# Same ROM-default DESKTOP.INF / NEWDESK.INF lines as tools/make_hd_image.py (windows <= 38 cols for 320px ST-Low).
_INF_1X = (
    "#a000000", "#b000000", "#c???000?000<00<?00;;400;0;;;4440??0;;?0?;0;;;0??03111103",
    "#d" + " " * 45, "#E 18 13 ",
    "#W 00 00 00 07 26 0C 00 @", "#W 00 00 02 0B 24 09 00 @",
    "#W 00 00 04 0F 22 09 00 @", "#W 00 00 06 01 20 09 00 @",
    "#C 01 01 00 FF c CARTRIDGE@ @ ", "#M 01 00 00 FF C HARD DISK@ @ ",
    "#M 00 00 00 FF A FLOPPY DISK@ @ ", "#M 00 01 00 FF B FLOPPY DISK@ @ ",
    "#T 00 07 02 FF   TRASH@ @ ", "#F FF 04   @ *.*@ ", "#D FF 01   @ *.*@ ",
    "#G 03 FF   *.APP@ @ ", "#G 03 FF   *.PRG@ @ ", "#P 03 FF   *.TTP@ @ ", "#F 03 04   *.TOS@ @ ",
)
_INF_2X = (
    "#a000000", "#b000000", "#c7770007000600070055200505552220770557075055507703111103",
    "#d" + " " * 45, "#E 18 03 00 06 43",
    "#W 00 00 00 07 26 0C 00 @", "#W 00 00 02 0B 24 09 00 @",
    "#W 00 00 04 0F 22 09 00 @", "#W 00 00 06 01 20 09 00 @",
    "#W 00 00 04 07 22 0C 00 @", "#W 00 00 0C 0B 1A 09 00 @",
    "#W 00 00 08 0F 1E 09 00 @", "#W 00 00 06 01 20 09 00 @",
    "#C 01 01 00 FF c CARTRIDGE@ @ ", "#M 00 01 00 FF C HARD DISK@ @ ",
    "#M 00 00 00 FF A FLOPPY DISK@ @ ", "#M 00 01 00 FF B FLOPPY DISK@ @ ",
    "#T 00 07 02 FF   TRASH@ @ ", "#F FF 04   @ *.*@ ", "#D FF 01   @ *.*@ ",
    "#G 03 FF   *.APP@ @ ", "#G 03 FF   *.PRG@ @ ", "#Y 03 FF   *.GTP@ @ ",
    "#P 03 FF   *.TTP@ @ ", "#F 03 04   *.TOS@ @ ",
)


@dataclass(frozen=True)
class GameSpec:
    slug: str                # directory under games/done/
    title: str               # display name
    version: str             # release version string
    hd_zip: str              # filename inside games/done/<slug>/dist/
    zip_root: str            # top-level folder inside hd_zip
    vhd_name: str            # .vhd filename inside the output zip
    out_zip_tmpl: str        # output zip filename template ({date} substituted if present)
    volume: str              # 11-char max FAT16 volume label
    autorun: str | None      # e.g. "C:\\HUNTER\\START.TOS", or None for AUTO\ booters
    root_install: bool = False  # True: extract zip_root contents directly to C:\ (Powermonger / WW1)
    renames: tuple[tuple[str, str], ...] = ()
    notes: str = ""
    dir_slug: str | None = None  # optional directory name under games/done/ if different from slug


SPECS: tuple[GameSpec, ...] = (
    GameSpec(
        slug="entombed",
        title="Entombed",
        version="2.7",
        hd_zip="Entombed_Enhanced_v2.7_HD.zip",
        zip_root="ENTOMBED",
        vhd_name="Entombed_v2.7.vhd",
        out_zip_tmpl="Entombed_Enhanced_v2.7_VHD.zip",
        volume="ENTOMBED",
        autorun="C:\\ENTOMBED\\ENTOMBED.PRG",
        notes="Requires Atari STE or Mega STE (1 MB+ RAM) for hardware fine scrolling, Blitter, 4096-color depth lighting, and 12.5 kHz DMA SFX. Supports Atari Jaguar joypad (Port A). On Tomb Select: 1-4 = Direct Custom Disk Tombs, E = Tomb Architect, C = Custom Tomb, F = Normal / Fast (+50%), H = 50/60 Hz. In-game: S = DMA/YM SFX, L = STe/Classic Lighting.",
    ),
    GameSpec(
        slug="f19-stealth-fighter",
        title="F-19 Stealth Fighter",
        version="1.0",
        hd_zip="F19StealthFighter_Enhanced_v1.0_HD.zip",
        zip_root="F19SF",
        vhd_name="F19StealthFighter_v1.0.vhd",
        out_zip_tmpl="F19StealthFighter_Enhanced_v1.0_VHD.zip",
        volume="F19STEALTH",
        autorun="C:\\F19SF\\RUNME.TOS",
        notes="1 MB+ ST, STE, Mega STE, TT 030, and Falcon 030. Unified 1 MB-14 MB build: all 9 theaters (incl. Vietnam, Middle East, Desert Storm, Cuba, Korea), 82 missions, briefing maps, thumbnails, Amiga F-117A 3D models (F-117A, MiG-29, Su-27, MiG-23, Mirage, MiG-21), Amiga AI/balance/29-aircraft roster, 12.5 kHz OctaMED title music & flight jet/SFX DMA audio (YM fallback on ST/TT), tilted horizon-parallel 12-bit STE sky + y=108 cockpit split, and Pause Config Menu (P or Alt+P in flight). Note: Falcon 030 has no ACSI port - copy F19SF from the HD zip to Falcon IDE/SCSI/CF instead.",
    ),
    GameSpec(
        slug="flood",
        title="Flood",
        version="1.2.4",
        hd_zip="Flood_hd_v1.2.4.zip",
        zip_root="FLOOD",
        vhd_name="Flood_v1.2.4.vhd",
        out_zip_tmpl="Flood_vhd_v1.2.4.zip",
        volume="FLOOD",
        autorun="C:\\FLOOD\\FLO.PRG",
    ),
    GameSpec(
        slug="flood-030",
        title="Flood 030 (TT030 / Falcon 030 Deluxe Edition)",
        version="0.7",
        hd_zip="Flood030_hd_v0.7.zip",
        zip_root="FLOOD030",
        vhd_name="Flood030_v0.7.vhd",
        out_zip_tmpl="Flood030_vhd_v0.7.zip",
        volume="FLOOD030",
        autorun=None,
        root_install=True,
        renames=(("FLO_030.PRG", "AUTO/FLO_030.PRG"),),
        notes="Auto-boots directly from C:\\AUTO\\FLO_030.PRG on Atari TT030 (TOS 3.06, 4 MB+ RAM; auto-uses TT-RAM when present). Requires TT030 or Falcon 030 (TOS 4.02+, RGB or VGA). Runs native 68030 code, 256-color TT Low / Falcon VIDEL engine, restored Amiga BIG_PIC./TITLE.SC/TEMPFILE/END_SCRE artwork, 32-step cavern gradient (18-bit Falcon / 12-bit TT030), Falcon DSP 56001 49,170 Hz 16-bit stereo audio (AM_DSP.BIN, 4,096-word ring + underwater LPF + 25 kHz DMA fallback), TT030 25,033 / 50,066 Hz DMA audio + underwater LPF, Falcon Jaguar Joypad Port A, persistent FLOOD030.HIS high scores, incremental +/-1-col scroll cache, scroll-safe shimmer, underwater-only bubbles, gold LOADING LEVEL box, and F7/F8/F9 toggles with on-screen toasts. Note: Falcon 030 has no ACSI port - copy the FLOOD030 folder from the HD zip to Falcon IDE/SCSI/CF instead.",
    ),
    GameSpec(
        slug="gods",
        title="Gods",
        version="1.1",
        hd_zip="Gods_Enhanced_v1.1_HD.zip",
        zip_root="GODS",
        vhd_name="Gods_v1.1.vhd",
        out_zip_tmpl="Gods_Enhanced_v1.1_VHD.zip",
        volume="GODS",
        autorun="C:\\GODS\\START.TOS",
        notes="Requires a real ACSI/IDE/SCSI hard-disk image with an HD driver (PP's Gamex loader cannot run from Hatari's GEMDOS folder emulation). On Atari STE and Mega STE (1 MB+ RAM): runs Tier 2 hardware fine scrolling (locked 25 fps with 25 fps sprite interpolation), directional look-ahead & vertical peek camera, instant 0-tick turn-around, coyote time + full mid-air steering, arcade enemy hit-flash & recoil, reactive tactical AI, 50 Hz PAL lock, and Richard Joseph Amiga DMA in-game SFX. On 1 MB STE, the original full-length ST intro music plays at 50 Hz PAL; on 2 MB+ STE/Mega STE, the full 61.44 s Nation 12 Amiga DMA intro track plays automatically.",
    ),
    GameSpec(
        slug="hunter",
        title="Hunter",
        version="1.4.2",
        hd_zip="Hunter_v1.4.2_patched_hd_2026-12-05.zip",
        zip_root="HUNTER",
        vhd_name="Hunter_v1.4.2.vhd",
        out_zip_tmpl="Hunter_v1.4.2_patched_vhd_{date}.zip",
        volume="HUNTER",
        autorun="C:\\HUNTER\\START.TOS",
        notes="Hunter's loader requires a real ACSI/IDE/SCSI hard-disk image with an HD driver (it cannot run from Hatari's GEMDOS folder emulation).",
    ),
    GameSpec(
        slug="kick-off-2",
        title="Kick Off 2 + World Cup 90",
        version="1.1.1",
        hd_zip="KickOff2_Enhanced_v1.1.1_HD.zip",
        zip_root="KICKOFF2",
        vhd_name="KickOff2_v1.1.1.vhd",
        out_zip_tmpl="KickOff2_Enhanced_v1.1.1_VHD.zip",
        volume="KICKOFF2",
        autorun="C:\\KICKOFF2\\RUNME.TOS",
        notes="2 MB+ STE for enhanced play on hard disk. Plain ST and 1 MB use Classic mode.",
    ),
    GameSpec(
        slug="mouse-trap",
        title="Mouse Trap",
        version="1.0.1",
        hd_zip="MouseTrap_Enhanced_v1.0.1_HD.zip",
        zip_root="MOUSETRP",
        vhd_name="MouseTrap_v1.0.1.vhd",
        out_zip_tmpl="MouseTrap_Enhanced_v1.0.1_VHD.zip",
        volume="MOUSETRAP",
        autorun=None,
        root_install=True,
        notes="Mouse Trap Enhanced v1.0.1 boots automatically from C:\\AUTO\\MOUSE.PRG. Locked 50 fps + 12.5 kHz DMA SFX on Atari STE/Mega STE/TT/Falcon (falls back cleanly to 25 fps + YM SFX on plain STfm). Includes 2-Player Co-op (FIFA-style controller side-picker), 7 Lost Levels, custom .MTL level packs, and the in-game Level Editor.",
    ),
    GameSpec(
        slug="mega-lo-mania",
        title="Mega Lo Mania",
        version="1.1",
        hd_zip="MegaLoMania_Enhanced_v1.1_HD.zip",
        zip_root="MLM",
        vhd_name="MegaLoMania_v1.1.vhd",
        out_zip_tmpl="MegaLoMania_Enhanced_v1.1_VHD.zip",
        volume="MLMANIA",
        autorun="C:\\MLM\\MLM.PRG",
        notes="Enhanced STE / Mega STE / Falcon edition: Amiga WARINTRO.MOD intro + in-game MOD on stereo DMA (12.5 kHz STE / 25 kHz Mega STE 16 MHz & Falcon) with Sector-X SFX panning, 20 Amiga SFX, 34 Amiga speech phrases (2 MB+ RAM preload / 1 MB 72 KB IMA-ADPCM LRU cache), full STE Blitter offload (incl. >16 px sprites), 12-bit Amiga palettes, RTS hotkeys + Shift+Click +-10 men, AI difficulty, Skirmish & Custom Pack Creator, and 2-4P MIDI Ring or 19200 bps MFP RS-232 / WiFi232 multiplayer with live chat.",
    ),
    GameSpec(
        slug="midwinter",
        title="Midwinter",
        version="1.3.2",
        hd_zip="Midwinter_v1.3.2_patched_2026-12-23.zip",
        zip_root="MW1PATCH",
        vhd_name="Midwinter_v1.3.2.vhd",
        out_zip_tmpl="Midwinter_v1.3.2_patched_vhd_{date}.zip",
        volume="MIDWINTER",
        autorun="C:\\MW1PATCH\\RUNME.TOS",
    ),
    GameSpec(
        slug="midwinter2",
        title="Midwinter 2: Flames of Freedom",
        version="1.7.2",
        hd_zip="Midwinter2_v1.7.2_patched_2026-12-23.zip",
        zip_root="MW2PATCH",
        vhd_name="Midwinter2_v1.7.2.vhd",
        out_zip_tmpl="Midwinter2_v1.7.2_patched_vhd_{date}.zip",
        volume="MIDWINT2",
        autorun="C:\\MW2PATCH\\RUNME.TOS",
    ),
    GameSpec(
        slug="moonshine-racers",
        title="Moonshine Racers",
        version="1.4.5",
        hd_zip="MoonshineRacers_hd_v1.4.5.zip",
        zip_root="MOONSHR",
        vhd_name="MoonshineRacers_v1.4.5.vhd",
        out_zip_tmpl="MoonshineRacers_vhd_v1.4.5.zip",
        volume="MOONSHR",
        autorun="C:\\MOONSHR\\RUNME.TOS",
    ),
    GameSpec(
        slug="moonshine-racers-2x",
        dir_slug="moonshine-racers",
        title="Moonshine Racers (2x Speed)",
        version="1.4.5",
        hd_zip="MoonshineRacers_2x_hd_v1.4.5.zip",
        zip_root="MOONSHR",
        vhd_name="MoonshineRacers_2x_v1.4.5.vhd",
        out_zip_tmpl="MoonshineRacers_2x_vhd_v1.4.5.zip",
        volume="MOONSHR2X",
        autorun="C:\\MOONSHR\\RUNME.TOS",
        notes="2x speed variant (TICK=15): target game speed is doubled from 10 to 20 logic steps/s (~17.3 steps/s on 8 MHz STE, 20.0 steps/s exact on 16 MHz+ Mega STE/TT/Falcon).",
    ),
    GameSpec(
        slug="nebulus",
        title="Nebulus",
        version="1.2.2",
        hd_zip="Nebulus_hd_v1.2.2.zip",
        zip_root="NEBULUS",
        vhd_name="Nebulus_v1.2.2.vhd",
        out_zip_tmpl="Nebulus_vhd_v1.2.2.zip",
        volume="NEBULUS",
        autorun="C:\\NEBULUS\\START.TOS",
        renames=(("Nebulus_campaign_disk.st", "NEBCAMP.ST"),),
        notes="The blank campaign disk is stored on the drive as C:\\NEBULUS\\NEBCAMP.ST (8.3 filename).",
    ),
    GameSpec(
        slug="overlander",
        title="Overlander",
        version="1.0.1",
        hd_zip="Overlander_hd_v1.0.1.zip",
        zip_root="OVERLAND",
        vhd_name="Overlander_v1.0.1.vhd",
        out_zip_tmpl="Overlander_vhd_v1.0.1.zip",
        volume="OVERLAND",
        autorun="C:\\OVERLAND\\OVERLAND.PRG",
        notes="1 MB+ ST, STE, Mega STE, TT, and Falcon. On STE/Mega STE/Falcon: Blitter-accelerated locked 25 fps, full 12.5 kHz 4-channel stereo Amiga DMA music & SFX (Mark Cooksey), 4,096-color 12-bit Timer B sunset sky gradients, and plug-and-play Jaguar PowerPad support (automatic YM2149 and CPU fallback on plain ST/TT).",
    ),
    GameSpec(
        slug="player-manager",
        title="Player Manager",
        version="1.5.10",
        hd_zip="PlayerManager_v1.5.10_patched_hd_{date}.zip",
        zip_root="PLAYERME",
        vhd_name="PlayerManager_v1.5.10.vhd",
        out_zip_tmpl="PlayerManager_v1.5.10_patched_vhd_{date}.zip",
        volume="PLAYMGR15",
        autorun="C:\\PLAYERME\\RUNME.TOS",
        notes="Requires 2 MB RAM minimum. v1.5 Custom Nation Editor Edition: full in-game Custom Nation Editor off the Main Menu (country name, custom pixel flag, 3-4 div league structure, cup, 183-surname pool, clubs with Home & Away kits, custom currency & exchange rate, 4 saveable slots, plus shareable .PMN export/import to blank floppy or CUSTOM\\ on HD), plus all v1.4 Squad & Season features, 1-4P hotseat + 2P H2H Kick Off 2 across England/Scotland/Italy/Spain, and 50 fps STE Amiga visuals & DMA audio.",
    ),
    GameSpec(
        slug="brutal-kick-off",
        title="Brutal Kick Off",
        version="1.0",
        hd_zip="BrutalKickOff_v1.0_HD.zip",
        zip_root="BRUTALKO",
        vhd_name="BrutalKickOff_v1.0.vhd",
        out_zip_tmpl="BrutalKickOff_v1.0_VHD.zip",
        volume="BRUTALKO",
        autorun="C:\\BRUTALKO\\RUNME.TOS",
        notes="Requires 2 MB+ Atari STE, Mega STE, or Falcon 030 (TOS 1.62 / 2.06 / 4.02). True Dual-Binary Co-Execution fusing Kick Off 2 + World Cup 90 (KO2STE) with Speedball 2: Brutal Deluxe's actual relocated 68000 simulation & YM2149 PSG SFX engine: 640x544 steel North arena (bounce dome, 5-star banks, warps, electro-bumpers, medic stretcher robots, lawless ricochet walls) vs 912x696 grass South pitch (refereed Kick Off 2 rules, throw-ins, corners, fouls, cards), 32x32 Brutal Deluxe cyborgs vs 16x16 footballers, Timer B halfway palette split, unified 10-pt x multiplier scoring, and simultaneous STE DMA + YM2149 audio.",
    ),
    GameSpec(
        slug="sensible-kick-off",
        title="Sensible Kick Off",
        version="1.0",
        hd_zip="SensibleKickOff_v1.0_HD.zip",
        zip_root="SENSKO",
        vhd_name="SensibleKickOff_v1.0.vhd",
        out_zip_tmpl="SensibleKickOff_v1.0_VHD.zip",
        volume="SENSKO",
        autorun="C:\\SENSKO\\RUNME.TOS",
        notes="Requires 2 MB+ Atari STE / Mega STE / Falcon 030. Hybrid crossover fusing Kick Off 2 + Sensible Soccer: cursed T-shaped pitch (narrow short Sensi North half w/ 64px 3D goal vs wide tall KO2 South half w/ 96px goal), Timer B halfway-line palette split, 4-mode dispatcher (KO2vKO2, KO2vSensi, SensivKO2, SensivSensi) + Practice selector, 4 KO2 + 4 Sensi Classics roster, PhotoChrome loading screen, 'Goal Scoring Superstar Hero' menu music (SKOMUS.SMU), dynamic 4-4-2/4-3-3/5-3-2 formations ('F'), sticky-ball/aftertouch/slide-tackle physics, and 32-slot hybrid STE DMA audio with 12.5 kHz Sensi SFX & Amiga crowd samples.",
    ),
    GameSpec(
        slug="sensible-player-manager",
        title="Sensible Player Manager",
        version="1.5.3",
        hd_zip="SensiblePlayerManager_v1.5.3_patched_hd_{date}.zip",
        zip_root="SENSPM",
        vhd_name="SensiblePlayerManager_v1.5.3.vhd",
        out_zip_tmpl="SensiblePlayerManager_v1.5.3_patched_vhd_{date}.zip",
        volume="SENSPM15",
        autorun="C:\\SENSPM\\RUNME.TOS",
        notes="Player Manager v1.5.1 grafted with Sensible Soccer v1.1 match engine, Amiga 12-bit STE graphics, and STE Hardware DMA Amiga 8SVX audio. Requires 2 MB+ STE/Mega STE.",
    ),
    GameSpec(
        slug="populous",
        title="Populous",
        version="1.1.3",
        hd_zip="Populous_v1.1.3_patched_hd_2026-12-23.zip",
        zip_root="POPULOUS",
        vhd_name="Populous_v1.1.3.vhd",
        out_zip_tmpl="Populous_v1.1.3_patched_vhd_{date}.zip",
        volume="POPULOUS",
        autorun="C:\\POPULOUS\\RUNME.TOS",
    ),
    GameSpec(
        slug="populous-2",
        title="Populous 2",
        version="1.1.2",
        hd_zip="Populous2_v1.1.2_patched_2026-12-05.zip",
        zip_root="POPS2",
        vhd_name="Populous2_v1.1.2.vhd",
        out_zip_tmpl="Populous2_v1.1.2_patched_vhd_{date}.zip",
        volume="POPULOUS2",
        autorun="C:\\POPS2\\RUNME.TOS",
    ),
    GameSpec(
        slug="powermonger",
        title="Powermonger",
        version="1.3.2",
        hd_zip="Powermonger_v1.3.2_patched_hd_2026-12-05.zip",
        zip_root="POWERMONGER",
        vhd_name="Powermonger_v1.3.2.vhd",
        out_zip_tmpl="Powermonger_v1.3.2_patched_vhd_{date}.zip",
        volume="POWERMON",
        autorun=None,
        root_install=True,
        notes="Powermonger boots automatically from C:\\AUTO\\WAR.PRG before the GEM desktop starts (required by the game).",
    ),
    GameSpec(
        slug="powermonger-ww1",
        title="Powermonger WW1 Edition",
        version="1.0.1",
        hd_zip="PowermongerWW1_v1.0.1_patched_hd_2026-12-05.zip",
        zip_root="POWERMONGER_WW1",
        vhd_name="PowermongerWW1_v1.0.1.vhd",
        out_zip_tmpl="PowermongerWW1_v1.0.1_patched_vhd_{date}.zip",
        volume="PMWW1",
        autorun=None,
        root_install=True,
        notes="Powermonger WW1 boots automatically from C:\\AUTO\\WW1.PRG before the GEM desktop starts (required by the game).",
    ),
    GameSpec(
        slug="seconds-out",
        title="Seconds Out",
        version="1.4",
        hd_zip="SecondsOut_Enhanced_v1.4_HD.zip",
        zip_root="SECONDS",
        vhd_name="SecondsOut_v1.4.vhd",
        out_zip_tmpl="SecondsOut_Enhanced_v1.4_VHD.zip",
        volume="SECOUT",
        autorun=None,
        root_install=True,
        renames=(("SECONDS.PRG", "AUTO/SECONDS.PRG"),),
        notes="Seconds Out boots automatically from C:\\AUTO\\SECONDS.PRG before the GEM desktop starts (required for TOS 2.06 / EmuTOS / MiSTer compatibility).",
    ),
    GameSpec(
        slug="super-hang-on",
        title="Super Hang-On",
        version="1.1",
        hd_zip="SuperHangOn_Enhanced_v1.1_HD.zip",
        zip_root="SHO",
        vhd_name="SuperHangOn_v1.1.vhd",
        out_zip_tmpl="SuperHangOn_Enhanced_v1.1_VHD.zip",
        volume="SUPERHANG",
        autorun="C:\\SHO\\RUNME.TOS",
        notes="Clean GEMDOS port (zero raw FDC I/O, zero disk swaps) with authentic Boot Menu ('1. PLAY ENHANCED GAME'), unified SHC1 custom courses (per-stage biomes, WORLDTR.SHC & SPRNTGP.SHC included), WYSIWYG mouse-driven Track Editor (EDITOR.TOS), exact 200 Hz race-speed parity across ST/STE/Mega STE/TT030/Falcon 030, true 1-px smooth rival bikes on 1 MB STE via Blitter barrel shifter (2-px on STfm, 1-px 8-shift on 2 MB+), Timer-B-gated triple buffering, adaptive plain-STE Blitter, and 34.7-36.0 / 30.7-31.3 fps on 1 MB 8 MHz STfm/STE (50 & 60 Hz) / locked 50-60 fps on Mega STE, TT030, and Falcon 030. Note: Falcon 030 has no ACSI port - copy the SHO folder from the HD zip to Falcon IDE/SCSI/CF instead (or use --ide-master in Hatari).",
    ),
    GameSpec(
        slug="super-hang-on-2mb",
        dir_slug="super-hang-on",
        title="Super Hang-On (2MB Arcade Edition)",
        version="2.0",
        hd_zip="SuperHangOn_Arcade2MB_v2.0_HD.zip",
        zip_root="SHO2MB",
        vhd_name="SuperHangOn_2MB_v2.0.vhd",
        out_zip_tmpl="SuperHangOn_Arcade2MB_v2.0_VHD.zip",
        volume="SHO2MBV20",
        autorun="C:\\SHO2MB\\RUNME.TOS",
        notes="Requires >= 2 MB RAM (STE / Mega STE / TT030 / Falcon 030; 2 MB STfm supported with YM2149 fallback; 1 MB machines should use Enhanced Edition v1.1). 5-item Boot Menu defaults to '1. PLAY ARCADE EDITION' (48-stage ARCADE.SHC) with '2. PLAY ORIGINAL ST COURSES', '3. PLAY CUSTOM COURSES', '4. TRACK EDITOR', and [A] audio toggle (6KHZ MONO default on 8 MHz STE, 12KHZ STEREO default on 16 MHz+ Mega STE / TT030 / Falcon 030; cycles 6KHZ MONO -> 12KHZ MONO -> 12KHZ STEREO -> YM2149 OFF). Auto-enables Mega STE 16 MHz + 16 KB cache ($ff8e21=$03). Features authentic Sega arcade audio via DMA (all 7 arcade songs, 8 4-op YM2151 FM instruments, 8-piece SegaPCM drum kit, pitch-tracked SegaPCM superbike engine, YM2151 FM start lights, balanced Crash/Skid/Pass SFX, Falcon XBIOS crossbar), 17 real horizons (BG 0..16), 24 Timer-B skies (SKY 0..23), 47 roadside sprites (0..46), chunky arcade player bike, 8-frame crash/tumble, 4 full-size 1:1 rival liveries (STE HW-Blitter 1-px skew on plain 2 MB STE, 8-shift 1-px on non-STE), chrome Boot Menu logo, and upgraded 2 MB WYSIWYG Track Editor. Note: Falcon 030 has no ACSI port - copy SHO2MB from the HD zip to IDE/SCSI/CF instead (or use --ide-master in Hatari).",
    ),
    GameSpec(
        slug="mercenary",
        title="Mercenary: Escape From Targ & The Second City",
        version="1.2",
        hd_zip="Mercenary_v1.2_patched_hd_2026-12-16.zip",
        zip_root="MERCEN1",
        vhd_name="Mercenary_v1.2.vhd",
        out_zip_tmpl="Mercenary_v1.2_patched_vhd_{date}.zip",
        volume="MERCEN1",
        autorun="C:\\MERCEN1\\MERC.PRG",
        notes="Includes Escape From Targ (MERC1.PRG / MERC.PRG) and The Second City (SECOND.PRG). Flat-shaded 3D polygons, STE Blitter clear, 6-tab HUD overlay (Map/Inventory/Log/Teleports/Keys), ST/STE/Mega STE/TT/Falcon compatible.",
    ),
    GameSpec(
        slug="damocles",
        title="Damocles (Mercenary II)",
        version="1.2",
        hd_zip="Damocles_v1.2_patched_hd_2026-12-13.zip",
        zip_root="DAMOCLES",
        vhd_name="Damocles_v1.2.vhd",
        out_zip_tmpl="Damocles_v1.2_patched_vhd_{date}.zip",
        volume="DAMOCLES",
        autorun="C:\\DAMOCLES\\START.TOS",
        notes="5-tab HUD overlay (Map with Space Map click-to-autopilot & HUD indicator, Inventory, Benson Log, Teleports, Controls), 4-slot Quick Save/Load (Shift+F1-F8), native HELP menu, ST/STE/Mega STE/TT/Falcon compatible.",
    ),
    GameSpec(
        slug="mercenary-3",
        title="Mercenary III: The Dion Crisis",
        version="1.2",
        hd_zip="Mercenary3_v1.2_patched_hd_2026-12-13.zip",
        zip_root="MERCEN3",
        vhd_name="Mercenary3_v1.2.vhd",
        out_zip_tmpl="Mercenary3_v1.2_patched_vhd_{date}.zip",
        volume="MERCEN3",
        autorun="C:\\MERCEN3\\START.TOS",
        notes="6-tab HUD overlay (Map with Bus/Taxi route highlight & Space Map click-to-autopilot, Inventory, Benson Log, Teleports, Public Transport, Controls), 4-slot Quick Save/Load (Shift+F1-F8), native HELP menu, ST/STE/Mega STE/TT/Falcon compatible.",
    ),
    GameSpec(
        slug="operation-stealth",
        title="Operation Stealth",
        version="1.1",
        hd_zip="OperationStealth_STe_v1.1_HD.zip",
        zip_root="OPSTEAL",
        vhd_name="OperationStealth_STe_v1.1.vhd",
        out_zip_tmpl="OperationStealth_STe_v1.1_VHD.zip",
        volume="OPSTEAL",
        autorun="C:\\OPSTEAL\\OPSTEAL.PRG",
        notes="1 MB+ ST/STE/Mega STE/TT/Falcon Enhanced Edition (English): 12.5 kHz stereo DMA 4-channel Amiga SoundFX music & full SFX on STe, restored native Roland MT-32 MIDI (rename MIDI.OFF to MIDI.ON to auto-boot in MT-32 mode) & YM2149 PSG music + Timer-D digidrum SFX fallback on plain ST, non-HOG Blitter 32 KB screen copies, 4096-color 16-step smooth fades, auto-coloured copy protection, HD save/load, and toggleable Story Mode minigame fixes (F6=Skip Maze, F7=Story/Full Mode, F8=Cycle Audio: STe DMA / MT-32 MIDI / YM2149 / SFX Only / Mute).",
    ),
    GameSpec(
        slug="operation-stealth-fr",
        dir_slug="operation-stealth",
        title="Operation Stealth (FR)",
        version="1.1",
        hd_zip="OperationStealth_STe_v1.1_FR_HD.zip",
        zip_root="OPSTEAL",
        vhd_name="OperationStealth_STe_v1.1_FR.vhd",
        out_zip_tmpl="OperationStealth_STe_v1.1_FR_VHD.zip",
        volume="OPSTEALFR",
        autorun="C:\\OPSTEAL\\OPSTEAL.PRG",
        notes="French Edition (native Atari ST OPSTEALF text/assets): 1 MB+ ST/STE/Mega STE/TT/Falcon Enhanced Edition with STe DMA Amiga music & SFX, native Roland MT-32 MIDI (MIDI.OFF->MIDI.ON), YM2149 PSG / plain ST support, Blitter offload, 4096-color fades, and Story Mode (F6/F7/F8).",
    ),
    GameSpec(
        slug="operation-stealth-es",
        dir_slug="operation-stealth",
        title="Operation Stealth (ES)",
        version="1.1",
        hd_zip="OperationStealth_STe_v1.1_ES_HD.zip",
        zip_root="OPSTEAL",
        vhd_name="OperationStealth_STe_v1.1_ES.vhd",
        out_zip_tmpl="OperationStealth_STe_v1.1_ES_VHD.zip",
        volume="OPSTEALES",
        autorun="C:\\OPSTEAL\\OPSTEAL.PRG",
        notes="Spanish Edition (Amiga ES scripts + localized ST UI/ERRMESS): 1 MB+ ST/STE/Mega STE/TT/Falcon Enhanced Edition with STe DMA Amiga music & SFX, native Roland MT-32 MIDI (MIDI.OFF->MIDI.ON), YM2149 PSG / plain ST support, Blitter offload, 4096-color fades, and Story Mode (F6/F7/F8).",
    ),
    GameSpec(
        slug="operation-stealth-it",
        dir_slug="operation-stealth",
        title="Operation Stealth (IT)",
        version="1.1",
        hd_zip="OperationStealth_STe_v1.1_IT_HD.zip",
        zip_root="OPSTEAL",
        vhd_name="OperationStealth_STe_v1.1_IT.vhd",
        out_zip_tmpl="OperationStealth_STe_v1.1_IT_VHD.zip",
        volume="OPSTEALIT",
        autorun="C:\\OPSTEAL\\OPSTEAL.PRG",
        notes="Italian Edition (Amiga IT scripts + localized ST UI/ERRMESS): 1 MB+ ST/STE/Mega STE/TT/Falcon Enhanced Edition with STe DMA Amiga music & SFX, native Roland MT-32 MIDI (MIDI.OFF->MIDI.ON), YM2149 PSG / plain ST support, Blitter offload, 4096-color fades, and Story Mode (F6/F7/F8).",
    ),
    GameSpec(
        slug="powerdrome",
        title="Powerdrome",
        version="1.5",
        hd_zip="Powerdrome_v1.5_patched_{date}.zip",
        zip_root="POWERDROME",
        vhd_name="Powerdrome_v1.5.vhd",
        out_zip_tmpl="Powerdrome_v1.5_patched_vhd_{date}.zip",
        volume="POWERDROME",
        autorun=None,
        root_install=True,
        notes="ST/STE/Mega STE/TT/Falcon Enhanced v1.5: Track 6 (ESTORICA) H.DAT lap record persistence, runtime MIDI/RS-232 2P datalink toggle (Pause L, ST-Amiga null-modem ready), AI & 2P opponent ship interpolation (+ $568c swerve fix), STE/Falcon JagPad Port A matrix support, live-3D triple-buffering (+20% STE, +95% TT030, +17.5% Falcon), 2-channel 12.5 kHz DMA software mixer + pitch-tracked Amiga turbine (MIX default on Falcon 030, selectable via Pause A), Direct Mouse control (Yoke toggle M), Pitch Y-invert (I), persistent AWK\\PD.CFG, fast 68000 polygon rasterizer, y=150 32-color STE/Mega STE cockpit split, 3-band Timer-B LoadScrn32 title screen, decoupled 12.5 Hz physics, 32-bit I/O fixes, and auto ST-Low on TT030/Falcon 030.",
    ),
    GameSpec(
        slug="toyota-celica-gt-rally",
        title="Toyota Celica GT Rally",
        version="1.1",
        hd_zip="ToyotaCelicaGTRally_Enhanced_v1.1_HD.zip",
        zip_root="CELICA",
        vhd_name="ToyotaCelicaGTRally_v1.1.vhd",
        out_zip_tmpl="ToyotaCelicaGTRally_Enhanced_v1.1_VHD.zip",
        volume="CELICA",
        autorun="C:\\CELICA\\RUNME.TOS",
        notes="v1.1: Full 12-round 1990 WRC Season (20-15-12-10-8-6-4-3-2-1 pts, custom palettes, dynamic terrain switch, super-rally scoring), 6 Group A 1990 cars, 1990 Gremlin parody driver roster, visual ST-Low Track & Campaign Editor (EDITOR.TOS), CRG1 Campaign Disk loader/exporter, Gremlin MENUBACK Boot Menu, double-buffered gearbox fix, Jaguar Joypad & 2-button joystick dedicated Gear UP/DOWN. Clean GEMDOS port (no Empire cracktro, no raw FDC checks, no manual prompt). Whole-game RAM cache on 1 MB+ ST/STE. STE Blitter span accel + 12.5 kHz mono DMA audio + 4 KB 3D reciprocal-Z LUT. Plain ST, Mega STE, TT 030 & Falcon 030 compatible (note: Falcon has no ACSI port - copy CELICA from HD zip to IDE/SCSI/CF).",
    ),
    GameSpec(
        slug="mad-professor-mariarti",
        title="Mad Professor Mariarti",
        version="1.1",
        hd_zip="MadProfessorMariarti_v1.1_HD.zip",
        zip_root="MARIARTI",
        vhd_name="MadProfessorMariarti_v1.1.vhd",
        out_zip_tmpl="MadProfessorMariarti_v1.1_VHD.zip",
        volume="MARIARTI",
        autorun="C:\\MARIARTI\\MARIARTI.PRG",
        notes="v1.1 for 1 MB+ Atari STE / Mega STE / Falcon 030 (falls back cleanly to 512 KB STfm YM/GEMDOS). Adds live in-game Pause Lab Map overlay (F1 / JagPad Pause) with viewport box, blinking player dot, 5-lab shutdown status & key legend; persistent Top-10 high scores (MARIARTI.HIS); ST Arrow keys, Q/A/[/] inventory keys & JagPad Pause; F9/F10 hints on all 4 language title cards (EN/FR/IT/DE); and single-disk 720 KB AUTO\\ floppy release. Includes v1.0 STE Blitter, smooth hardware horizontal scrolling with Timer B line-144 HUD split, 12.5 kHz 4-ch Mono DMA audio (ARCPROF.MOD default + PROFY.MOD + 15 Amiga SFX), and JagPad Port A support. Note: Falcon 030 has no ACSI port - copy MARIARTI from the HD zip to Falcon IDE/SCSI/CF instead.",
    ),
)


def run(cmd, env=None):
    r = subprocess.run([str(c) for c in cmd], env=env, capture_output=True, text=True)
    if r.returncode:
        sys.exit(f"command failed ({r.returncode}): {' '.join(map(str, cmd))}\n{r.stdout}{r.stderr}")
    return r.stdout


def fix_sum(sec: bytearray, want: int = 0x1234) -> None:
    sec[510:512] = b"\0\0"
    s = sum(struct.unpack(">256H", bytes(sec))) & 0xFFFF
    struct.pack_into(">H", sec, 510, (want - s) & 0xFFFF)


def check_83(tree: Path) -> None:
    bad = []
    for p in tree.rglob("*"):
        stem, _, ext = p.name.partition(".")
        if p.name != p.name.upper() or len(stem) > 8 or len(ext) > 3 or "." in ext:
            bad.append(str(p.relative_to(tree)))
    if bad:
        sys.exit("not plain upper-case 8.3 names: " + ", ".join(bad))


def inf_files(autorun: str | None) -> dict[str, bytes]:
    extra = (f"#Z 01 {autorun}@ @",) if autorun else ()
    crlf = lambda lines: "".join(l + "\r\n" for l in lines).encode("latin-1")
    return {
        "DESKTOP.INF": crlf(_INF_1X + extra) + b"\x1a",
        "NEWDESK.INF": crlf(_INF_2X + extra),
    }


def make_readme(spec: GameSpec, date: str) -> str:
    boot_line = (
        f"Auto-boots straight into {spec.title} via {spec.autorun}."
        if spec.autorun
        else f"Auto-boots straight into {spec.title} from C:\\AUTO\\."
    )
    extra = f"\nNote:\n  {spec.notes}\n" if spec.notes else ""
    text = f"""{spec.title} v{spec.version} (enhanced by dad_prg) - Bootable Hard-Disk Image (.vhd)
Built {date}

Contents:
  {spec.vhd_name}   8 MB bootable Atari ST hard-disk image (HDDRIVER + FAT16 BGM partition).
  {boot_line}
  Saves persist directly inside the .vhd image.

How to use:
  Hatari (important: disable GEMDOS hard-drive emulation so C: boots from the VHD):
    hatari --machine ste --tos TOS_1_62.img --memsize 4096 --gemdos-drive skip --acsi 0={spec.vhd_name}
    (Also works with --machine st/megast/megaste/tt and TOS 1.04 - 3.06; on Falcon use --ide-master {spec.vhd_name}.)

  MiSTer (Atari ST core):
    Copy {spec.vhd_name} into games/ATARI_ST/ and mount it as the ACSI hard disk.

  Real Atari ST/STE/Mega STE/TT (UltraSatan, ACSI2STM, SCSI2SD, etc.):
    Write the raw image directly to an SD card or mount it as an ACSI disk image:
      dd if={spec.vhd_name} of=/dev/sdX bs=1M conv=fsync
{extra}
For the full patch list and controls, see README.TXT / PATCHES.TXT inside the game folder on C:.
"""
    return text.replace("\n", "\r\n")


def build_vhd(spec: GameSpec, date: str, size_kb: int = DEFAULT_SIZE_KB) -> Path:
    folder = spec.dir_slug or spec.slug
    gdir = None
    in_progress_buckets = ("0-paused", "1-early", "2-mid", "3-late")
    for sub in ("3-done", "4-released", "2-in_progress", "0-abandoned", "done", "in_progress"):
        cand = ROOT / "games" / sub / folder
        if cand.is_dir():
            gdir = cand
            break
        if sub in ("2-in_progress", "in_progress"):
            for bucket in in_progress_buckets:
                nested = ROOT / "games" / sub / bucket / folder
                if nested.is_dir():
                    gdir = nested
                    break
            if gdir is not None:
                break
    if gdir is None:
        gdir = DONE / folder
    src_zip = gdir / "dist" / spec.hd_zip.format(date=date)
    if not src_zip.is_file():
        sys.exit(f"missing source HD zip: {src_zip}")

    env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
    with tempfile.TemporaryDirectory(prefix=f"vhd-{spec.slug}-") as td:
        tmp = Path(td)
        extract = tmp / "extract"
        with zipfile.ZipFile(src_zip) as z:
            z.extractall(extract)
        src_root = extract / spec.zip_root
        if not src_root.is_dir():
            sys.exit(f"{src_zip}: expected folder {spec.zip_root}")

        for old_rel, new_rel in spec.renames:
            p = src_root / old_rel
            if p.exists():
                dst = src_root / new_rel
                dst.parent.mkdir(parents=True, exist_ok=True)
                p.rename(dst)

        check_83(src_root)

        vhd = tmp / spec.vhd_name
        psz = size_kb * 2
        total = FIRST_LBA + psz
        root = bytearray((HD / "hddriver_root.bin").read_bytes()[:SECTOR])
        pboot = (HD / "hddriver_pboot.bin").read_bytes()[:SECTOR]
        with open(vhd, "wb") as f:
            f.truncate(total * SECTOR)

        run([
            "mkfs.fat", "-F", "16", "-s", "2", "-S", "512", "-R", "1", "-f", "2", "-r", "512",
            "-i", "41544d53", "--offset", FIRST_LBA, "-n", spec.volume, vhd, psz // 2,
        ])
        with open(vhd, "rb") as f:
            f.seek(FIRST_LBA * SECTOR)
            mk = f.read(SECTOR)

        root[0x1B6:0x200] = b"\0" * (0x200 - 0x1B6)
        struct.pack_into(">L", root, 0x1C2, total)
        root[0x1C6] = 0x81
        root[0x1C7:0x1CA] = b"BGM"
        struct.pack_into(">LL", root, 0x1CA, FIRST_LBA, psz)
        fix_sum(root)

        pb = bytearray(pboot)
        pb[3:0x34] = mk[3:0x34]
        fix_sum(pb)
        with open(vhd, "r+b") as f:
            f.write(root)
            f.seek(FIRST_LBA * SECTOR)
            f.write(pb)

        tgt = f"{vhd}@@{FIRST_LBA * SECTOR}"
        run(["mcopy", "-i", tgt, "-m", HD / "HDDRIVER.SYS", "::HDDRIVER.SYS"], env=env)

        infs = tmp / "infs"
        infs.mkdir()
        for name, data in inf_files(spec.autorun).items():
            (infs / name).write_bytes(data)
            run(["mcopy", "-i", tgt, "-m", infs / name, f"::{name}"], env=env)

        if spec.root_install:
            for p in sorted(src_root.iterdir()):
                run(["mcopy", "-i", tgt, "-s", "-m", p, "::"], env=env)
        else:
            run(["mmd", "-i", tgt, f"::{spec.zip_root}"], env=env)
            for p in sorted(src_root.iterdir()):
                run(["mcopy", "-i", tgt, "-s", "-m", p, f"::{spec.zip_root}/"], env=env)

        out_zip = gdir / "dist" / spec.out_zip_tmpl.format(date=date)
        readme = make_readme(spec, date).encode("ascii")
        with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as z:
            z.write(vhd, arcname=spec.vhd_name)
            z.writestr("README.TXT", readme)

        print(f"OK {spec.slug:<18} -> {out_zip.relative_to(ROOT)} ({out_zip.stat().st_size:,} bytes)")
        return out_zip


def main() -> None:
    ap = argparse.ArgumentParser(description="Build standalone auto-booting VHD release zips for done games.")
    ap.add_argument("games", nargs="*", help="optional game slugs (default: all done games)")
    ap.add_argument("--date", default=datetime.date.today().isoformat())
    ap.add_argument("--size-kb", type=int, default=DEFAULT_SIZE_KB)
    a = ap.parse_args()

    for f in ("HDDRIVER.SYS", "hddriver_root.bin", "hddriver_pboot.bin"):
        if not (HD / f).is_file():
            sys.exit(f"hd/{f} is missing")
    for tool in ("mkfs.fat", "mcopy", "mmd"):
        if not shutil.which(tool):
            sys.exit(f"{tool} not found")

    wanted = set(a.games)
    by_slug = {s.slug: s for s in SPECS}
    unknown = wanted - set(by_slug)
    if unknown:
        sys.exit(f"unknown game(s): {', '.join(sorted(unknown))}")

    selected = [s for s in SPECS if not wanted or s.slug in wanted]
    for spec in selected:
        build_vhd(spec, a.date, a.size_kb)


if __name__ == "__main__":
    main()
