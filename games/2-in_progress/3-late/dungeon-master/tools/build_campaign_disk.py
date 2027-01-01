#!/usr/bin/env python3
"""Compile starter 3-level quest CRYPT.DUN ("THE CRYPT OF ASHES") & 720 KB DM_Campaign_Disk.st.

Outputs:
  - build/hd/FILES/CUSTOM/CRYPT.DUN
  - build/DM_Campaign_Disk.st (FAT12 720 KB Atari ST floppy: CRYPT.DUN + README.TXT)
"""
from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(GAME_DIR / "tools"))

import dm_dungeon_lib as dml  # noqa: E402

BUILD_DIR = GAME_DIR / "build"
CUSTOM_DIR = BUILD_DIR / "hd" / "FILES" / "CUSTOM"
CAMPAIGN_DISK = BUILD_DIR / "DM_Campaign_Disk.st"


def build_crypt_of_ashes() -> bytes:
    b = dml.DungeonBuilder(seed=0x0063)

    # ------------------------------------------------------------------
    # Floor 0 — Chamber of Trials (16x16)
    # ------------------------------------------------------------------
    l0 = b.add_level(16, 16, x_off=0, y_off=0, difficulty=0, door1=0, door2=1)
    b.set_start(2, 2, direction=2)  # face South down Hall of Trials

    # Main entry corridor (2, 2..7)
    b.fill_rect(l0, 2, 2, 2, 6, dml.TILE_FLOOR)
    # Wall inscription & 4 custom Champion Mirrors
    b.place_wall_text(l0, 1, 2, side=1, text="THE CRYPT\nOF ASHES")
    b.place_champion_mirror(
        l0, 3, 2, side=3, name="TORIN", title="THE GUARDIAN", gender="M",
        hp=95, stamina=80, mana=15, luck=42, strength=56, dexterity=42, wisdom=38, vitality=52,
        skills=(3, 1, 0, 0, 3, 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0),
        portrait_id=1,
    )
    b.place_champion_mirror(
        l0, 1, 3, side=1, name="KIRA", title="SHADOWBLADE", gender="F",
        hp=72, stamina=76, mana=28, luck=52, strength=44, dexterity=58, wisdom=42, vitality=40,
        skills=(1, 3, 1, 0, 1, 1, 3, 3, 1, 0, 0, 0, 0, 0, 0, 0),
        portrait_id=14,
    )
    b.place_champion_mirror(
        l0, 3, 3, side=3, name="ALDRIC", title="DAWNBRINGER", gender="M",
        hp=78, stamina=68, mana=55, luck=46, strength=42, dexterity=40, wisdom=54, vitality=46,
        skills=(1, 0, 3, 2, 1, 0, 0, 0, 3, 2, 2, 1, 0, 0, 0, 0),
        portrait_id=4,
    )
    b.place_champion_mirror(
        l0, 1, 4, side=1, name="LYRA", title="STARWEAVER", gender="F",
        hp=60, stamina=62, mana=72, luck=48, strength=34, dexterity=46, wisdom=60, vitality=38,
        skills=(0, 1, 1, 3, 0, 0, 0, 0, 0, 0, 0, 0, 3, 3, 2, 1),
        portrait_id=18,
    )

    # Starter supplies along the entrance corridor
    b.place_weapon(l0, 2, 2, dml.DB5_TORCH, charges=15)
    b.place_misc(l0, 2, 2, dml.DB10_APPLE)
    b.place_misc(l0, 2, 2, dml.DB10_BREAD)
    b.place_weapon(l0, 2, 3, dml.DB5_CLUB)
    b.place_misc(l0, 2, 3, dml.DB10_WATERSKIN)
    b.place_weapon(l0, 2, 4, dml.DB5_DAGGER)

    # Visible pressure pad at (2, 6) opening portcullis gate (2, 7) (E-W door across N-S hall)
    b.place_door(l0, 2, 7, ew=True, closed=True, door_type=1, ornament=dml.DORN_GRATE, button=False)
    b.place_pressure_pad(l0, 2, 6, target_x=2, target_y=7, action=0, visible=True, once=False)

    # Central hall (2..6, 8..10)
    b.fill_rect(l0, 2, 8, 6, 10, dml.TILE_FLOOR)
    b.place_wall_text(l0, 4, 7, side=2, text="LOOK CLOSELY\nFOR SECRETS")

    # Hidden wall switch on (1, 9) East face -> opens false wall (7, 9) to secret alcove (8, 9)
    b.fill_rect(l0, 8, 9, 9, 9, dml.TILE_FLOOR)
    b.place_false_wall(l0, 7, 9, open_now=False, imaginary=False)
    b.place_button(l0, 1, 9, side=1, target_x=7, target_y=9, action=2, gfx_id=dml.WGFX_TINY_SWITCH, sound=True, once=False)
    b.place_misc(l0, 8, 9, dml.DB10_GOLD_KEY)
    b.place_weapon(l0, 8, 9, dml.DB5_VORPAL_BLADE)
    b.place_misc(l0, 9, 9, dml.DB10_CHEESE)

    # Gold-keyed iron door at (6, 11) (E-W across N-S corridor) leading to Stairs Down (6, 13)
    b.place_door(l0, 6, 11, ew=True, closed=True, door_type=0, ornament=dml.DORN_WOOD_BRACE, button=False)
    b.place_keyhole(l0, 5, 11, side=0, key_icon=dml.KEY_ICON_GOLD, target_x=6, target_y=11, action=0, once=True)
    b.fill_rect(l0, 6, 12, 6, 13, dml.TILE_FLOOR)
    b.place_stairs(l0, 6, 13, up=False, ew=False)

    # ------------------------------------------------------------------
    # Floor 1 — The Shifting Halls (20x20)
    # ------------------------------------------------------------------
    l1 = b.add_level(20, 20, x_off=0, y_off=0, difficulty=1, door1=0, door2=1)
    b.fill_rect(l1, 4, 10, 14, 15, dml.TILE_FLOOR)
    b.place_stairs(l1, 6, 13, up=True, ew=False)
    # Inner pillars for tactical DM movement
    b.set_tile(l1, 7, 12, dml.TILE_WALL)
    b.set_tile(l1, 11, 12, dml.TILE_WALL)
    b.place_wall_text(l1, 6, 15, side=0, text="THE SHIFTING\nHALLS")

    # Screamer & Mummy guardians
    b.place_monster(l1, 9, 13, dml.MON_SCREAMER, hp=55)
    b.place_monster(l1, 12, 11, dml.MON_MUMMY, hp=95)
    b.place_misc(l1, 9, 14, dml.DB10_SCREAMER_SLICE)
    b.place_misc(l1, 13, 14, dml.DB10_BREAD)

    # False wall shortcut to north treasury (8..10, 6..8) containing Chest (Turquoise Key + potions)
    b.fill_rect(l1, 8, 6, 10, 8, dml.TILE_FLOOR)
    b.place_false_wall(l1, 9, 9, open_now=False, imaginary=False)
    b.place_button(l1, 8, 10, side=2, target_x=9, target_y=9, action=0, gfx_id=dml.WGFX_SQUARE_BTN, sound=True, once=False)
    b.place_chest(l1, 9, 6, [
        b.make_misc_oid(dml.DB10_TURQUOISE_KEY),
        b.make_potion_oid(dml.DB8_VI_POTION, power=140),
        b.make_potion_oid(dml.DB8_EE_POTION, power=120),
    ])

    # East corridor + button-toggled Teleporter shortcut + pit down to Floor 2 + stairs down
    b.fill_rect(l1, 15, 13, 16, 16, dml.TILE_FLOOR)
    b.fill_rect(l1, 11, 6, 13, 6, dml.TILE_FLOOR)
    b.place_teleporter(l1, 13, 6, dst_lv=1, dst_x=16, dst_y=14, rotation=2, visible_haze=True, open_now=False)
    b.place_button(l1, 12, 5, side=2, target_x=13, target_y=6, action=2, gfx_id=dml.WGFX_SMALL_SWITCH, sound=True)
    b.place_pit(l1, 15, 13, open_pit=True, invisible=False, imaginary=False)
    b.place_stairs(l1, 16, 16, up=False, ew=False)

    # ------------------------------------------------------------------
    # Floor 2 — Sanctum of the Key (20x20)
    # ------------------------------------------------------------------
    l2 = b.add_level(20, 20, x_off=0, y_off=0, difficulty=2, door1=0, door2=1)
    b.fill_rect(l2, 13, 12, 16, 16, dml.TILE_FLOOR)
    b.place_stairs(l2, 16, 16, up=True, ew=False)
    b.fill_rect(l2, 8, 11, 12, 15, dml.TILE_FLOOR)
    b.place_monster(l2, 12, 14, dml.MON_SKELETON, hp=105)
    b.place_monster(l2, 10, 12, dml.MON_GIANT_SCORPION, hp=160)
    b.place_fountain(l2, 11, 10, side=2)
    b.place_misc(l2, 11, 15, dml.DB10_DRUMSTICK)
    b.place_potion(l2, 10, 15, dml.DB8_VI_POTION, power=160)

    # Dual pressure pads opening portcullis (7, 13) -> antechamber (6, 12..14)
    b.set_tile(l2, 7, 11, dml.TILE_WALL)
    b.set_tile(l2, 7, 12, dml.TILE_WALL)
    b.set_tile(l2, 7, 14, dml.TILE_WALL)
    b.set_tile(l2, 7, 15, dml.TILE_WALL)
    b.place_door(l2, 7, 13, ew=False, closed=True, door_type=1, ornament=dml.DORN_GRATE, button=False)
    b.place_pressure_pad(l2, 8, 12, target_x=7, target_y=13, action=0, visible=True, once=False)
    b.place_pressure_pad(l2, 8, 14, target_x=7, target_y=13, action=0, visible=True, once=False)

    # Antechamber (6, 12..14) + Turquoise Keyhole unlocking Sanctum Vault (2..4, 12..14)
    b.fill_rect(l2, 6, 12, 6, 14, dml.TILE_FLOOR)
    b.place_door(l2, 5, 13, ew=False, closed=True, door_type=0, ornament=dml.DORN_IRON_RING, button=False)
    b.place_keyhole(l2, 5, 12, side=1, key_icon=dml.KEY_ICON_TURQUOISE, target_x=5, target_y=13, action=0, once=True, gfx_id=dml.WGFX_KEYHOLE_TURQUOISE)

    b.fill_rect(l2, 2, 12, 4, 14, dml.TILE_FLOOR)
    b.place_wall_text(l2, 1, 13, side=1, text="CHAMPION OF\nTHE CRYPT!\nYOU WIN!")
    b.place_misc(l2, 3, 13, dml.DB10_GOLD_COIN)
    b.place_misc(l2, 4, 12, dml.DB10_SILVER_COIN)
    b.place_teleporter(l2, 2, 13, dst_lv=0, dst_x=2, dst_y=2, rotation=2, visible_haze=True, open_now=True)

    dun = b.compile()
    raw = dun.serialize()
    print(f"Compiled CRYPT.DUN: {len(raw):,} B, {len(dun.descs)} floors, "
          f"DB2={len(dun.dbs[2])} DB3={len(dun.dbs[3])} DB4={len(dun.dbs[4])} "
          f"DB5={len(dun.dbs[5])} DB8={len(dun.dbs[8])} DB9={len(dun.dbs[9])} DB10={len(dun.dbs[10])}")
    return raw


def build_campaign_floppy(crypt_bytes: bytes) -> None:
    import csb_convert  # noqa: E402
    extra: dict[str, bytes] = {}
    if csb_convert.CSB_ST_D1.is_file() and csb_convert.CSB_ST_D2.is_file():
        extra["CSBPRIS.DUN"] = csb_convert.build_csb_prison_bytes()
        extra["CSB.DUN"] = csb_convert.build_csb_main_bytes()

    readme = (
        "DUNGEON MASTER ENHANCED - CAMPAIGN DISK\r\n"
        "=======================================\r\n\r\n"
        "Pure Atari ST v1.2 .DUN dungeons live in the root of A:\\.\r\n"
        "Drop any custom dungeon built in DMEDIT.PRG (or CSBuild/DMute\r\n"
        "DUNGEON.DAT renamed to 8.3 *.DUN) onto this disk to play.\r\n\r\n"
        "Included campaigns:\r\n"
        "  CRYPT.DUN    - The Crypt of Ashes (3 floors)\r\n"
        "                 4 custom champions, secret switch, Gold & Turquoise\r\n"
        "                 keys, Screamer/Mummy/Skeleton/Scorpion encounters,\r\n"
        "                 fountain, chest, and return portal.\r\n"
        "  CSBPRIS.DUN  - Chaos Strikes Back Prison (2 floors, 24 champions)\r\n"
        "  CSB.DUN      - Chaos Strikes Back main quest (11 floors)\r\n"
        "                 Auto-provisions starter party or import your own!\r\n\r\n"
        "Saves & automaps are stored per dungeon as <NAME>.SAV / <NAME>.MAP\r\n"
        "(with SLOT 1..4 support) and never overwrite DMGAME.DAT/DMMAP.DAT.\r\n"
    ).encode("ascii")

    if CAMPAIGN_DISK.exists():
        CAMPAIGN_DISK.unlink()
    # Standard Atari ST 720 KB DS/DD FAT12 floppy (80 tracks, 9 sectors/track, 2 sides)
    subprocess.run(
        ["mkfs.fat", "-C", "-F", "12", "-n", "DMCAMPAIGN", str(CAMPAIGN_DISK), "720"],
        check=True,
        stdout=subprocess.DEVNULL,
    )
    env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
    with tempfile.TemporaryDirectory() as td:
        td_p = Path(td)
        (td_p / "CRYPT.DUN").write_bytes(crypt_bytes)
        (td_p / "README.TXT").write_bytes(readme)
        subprocess.run(["mcopy", "-i", str(CAMPAIGN_DISK), str(td_p / "CRYPT.DUN"), "::CRYPT.DUN"], check=True, env=env)
        for fn, blob in extra.items():
            (td_p / fn).write_bytes(blob)
            subprocess.run(["mcopy", "-i", str(CAMPAIGN_DISK), str(td_p / fn), f"::{fn}"], check=True, env=env)
        subprocess.run(["mcopy", "-i", str(CAMPAIGN_DISK), str(td_p / "README.TXT"), "::README.TXT"], check=True, env=env)
    listing = subprocess.run(["mdir", "-i", str(CAMPAIGN_DISK), "::"], check=True, capture_output=True, text=True, env=env).stdout
    print(f"[OK] Built {CAMPAIGN_DISK} ({CAMPAIGN_DISK.stat().st_size:,} B):\n{listing}")


def main() -> None:
    crypt = build_crypt_of_ashes()
    CUSTOM_DIR.mkdir(parents=True, exist_ok=True)
    out_dun = CUSTOM_DIR / "CRYPT.DUN"
    if not out_dun.exists():
        out_dun.write_bytes(crypt)
        print(f"[OK] Wrote {out_dun}")
    build_campaign_floppy(crypt)


if __name__ == "__main__":
    main()
