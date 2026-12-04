#!/usr/bin/env python3
"""Build FILES/SENSIDAT.BIN (preloaded Disk 2 RAM cache) and patched FILES/SOCCERE.BIN."""
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DISK1 = ROOT / "work" / "sensi" / "disk1"
DISK2 = ROOT / "work" / "sensi" / "disk2"
BUILD_FILES = ROOT / "build" / "game" / "FILES"

CACHE_BASE = 0x0D286C
CACHE_DIR_BYTES = 0x0FA0  # 4000 bytes (up to 100 x 40B entries)
CACHE_DATA_BASE = CACHE_BASE + CACHE_DIR_BYTES
CACHE_MAX_BYTES = 0x02D794  # $0D286C..$0FFFFF (186,260 bytes)

# Fixed 8-byte vector slots at $159000 (SENSI_RUN)
SENSI_RUN_ENTRY = 0x159000
SENSI_RUN_MENU  = 0x159008
SENSI_SPD_NORM  = 0x159010
SENSI_SPD_PITCH = 0x159018
SENSI_SPD_DRIB  = 0x159020
SENSI_PIP_1C    = 0x159028
SENSI_PIP_20    = 0x159030

MATCH_ASSETS = [
    "GRAFSMK2.CJC",
    "BENCH11.CJC",
    "BITS11.CJC",
    "TEAM1MK2.CJC",
    "TEAM2MK2.CJC",
    "TEAM3MK2.CJC",
    "TEAMG2.CJC",
    "STSOCPIC",
    "STPITCHR",
    "MARBLE",
    "TEXT0",
    "GOAL4.ST",
    "KICK.ST",
    "BOUNCE.ST",
    "SHORTWH.ST",
    "LONGWH.ST",
    "MISS3C1.ST",
]


def build_sensidat() -> tuple[bytes, int, int]:
    """Pack the 17 match assets into SOCCERE's native $0D286C RAM cache layout."""
    dir_buf = bytearray(CACHE_DIR_BYTES)
    data_buf = bytearray()
    for idx, fname in enumerate(MATCH_ASSETS):
        blob = (DISK2 / fname).read_bytes()
        name_b = fname.encode("ascii") + b"\x00"
        assert len(name_b) <= 32
        ent_off = idx * 40
        dir_buf[ent_off : ent_off + len(name_b)] = name_b
        struct.pack_into(">II", dir_buf, ent_off + 32, CACHE_DATA_BASE + len(data_buf), len(blob))
        data_buf.extend(blob)
        if len(data_buf) & 1:
            data_buf.append(0)
    out = bytes(dir_buf + data_buf)
    assert len(out) <= CACHE_MAX_BYTES, f"SENSIDAT.BIN too large: {len(out)} > {CACHE_MAX_BYTES}"
    return out, len(MATCH_ASSETS), CACHE_BASE + len(out)


def patch_soccere() -> bytes:
    """Apply minimal non-relocating patches to SOCCERE ($080000..$0A9F0B)."""
    se = bytearray((DISK1 / "SOCCERE").read_bytes())

    def put(addr: int, orig_hex: str, new_bytes: bytes):
        off = addr - 0x080000
        orig = bytes.fromhex(orig_hex)
        assert len(orig) == len(new_bytes), f"len mismatch at ${addr:06x}"
        assert se[off : off + len(orig)] == orig, (
            f"orig mismatch at ${addr:06x}: {se[off:off+len(orig)].hex()} != {orig_hex}"
        )
        se[off : off + len(new_bytes)] = new_bytes

    def jsr_nop(target: int) -> bytes:
        return struct.pack(">HIH", 0x4EB9, target, 0x4E71)

    def jmp_abs(target: int) -> bytes:
        return struct.pack(">HI", 0x4EF9, target)

    # 1. Bypass copy-protection & disk-serial check (sets $4178 = #$59120482 and $1EA9E = #$36AA1B3C)
    put(0x080B64, "4a79", b"\x4e\x75")  # rts
    # $0801CC: move.l #$59120482, $4178.l; move.l #$36AA1B3C, $1EA9E.l; rts (22 bytes)
    put(
        0x0801CC,
        "48e7fffe4eb90008146666f842b900004178303c0028",
        struct.pack(">HIIHIIH", 0x23FC, 0x59120482, 0x00004178, 0x23FC, 0x36AA1B3C, 0x0001EA9E, 0x4E75),
    )

    # 2. Preserve pre-populated SENSIDAT.BIN RAM cache & route all $080F34 file reads through $080E7E cache
    put(0x080C32, "4279", b"\x4e\x75")  # rts (skip cache reset)
    put(0x08F172, "4ab9", b"\x4e\x75")  # rts (skip Disk 2 preload loop)
    put(0x080F34, "42b9000801bc", b"\x60\x00\xff\x48\x4e\x71")  # bra.w $080E7E; nop (SFX + IFF + all reads!)
    put(0x080F26, "6000000c", b"\x70\x00\x4e\x75")  # break $080E7E->$080F34 loop on miss/d0=0 -> moveq #0,d0; rts
    put(0x081058, "6600", b"\x60\x00")  # bne.w $81064 -> bra.w $81064 (always use $080E7E RAM cache!)
    put(0x081A94, "b07c0000", b"\x70\x00\x4e\x75")  # moveq #0,d0; rts (no FDC!)

    # 3. Bypass Sensi menus -> jump to SENSI_RUN_MENU ($159008)
    put(0x08E5B4, "4ef9000a0920", jmp_abs(SENSI_RUN_MENU))

    # 4. Per-player PM Pace + Fitness speed hooks (5 write sites to $26(a1))
    put(0x092CE4, "33790008e3c80026", jsr_nop(SENSI_SPD_NORM))
    put(0x092CEC, "33790008e4660026", jsr_nop(SENSI_SPD_PITCH))
    put(0x09369C, "33790008e3c80026", jsr_nop(SENSI_SPD_NORM))
    put(0x09412A, "33790008e3c80026", jsr_nop(SENSI_SPD_NORM))
    put(0x093798, "33790008e3ca0026", jsr_nop(SENSI_SPD_DRIB))

    # 5. Play-in-Position control lock hooks ($08FD8A and $08FE68)
    put(0x08FD8A, "2d4b001cb7ee0020", jsr_nop(SENSI_PIP_1C))
    put(0x08FE68, "b7fc00000000", jmp_abs(SENSI_PIP_20))

    return bytes(se)


def build_all(out_dir: Path = BUILD_FILES):
    out_dir.mkdir(parents=True, exist_ok=True)
    sensidat, count, cache_end = build_sensidat()
    soccere = patch_soccere()
    (out_dir / "SENSIDAT.BIN").write_bytes(sensidat)
    (out_dir / "SOCCERE.BIN").write_bytes(soccere)
    print(f"Built SENSIDAT.BIN: {len(sensidat)} bytes ({count} assets, cache_end=${cache_end:06x})")
    print(f"Built SOCCERE.BIN:  {len(soccere)} bytes (patched @ $080000)")
    return count, cache_end


if __name__ == "__main__":
    build_all()
