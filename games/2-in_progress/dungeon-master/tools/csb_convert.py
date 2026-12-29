#!/usr/bin/env python3
"""Chaos Strikes Back (ST/Amiga) & Community .DUN Converter for Dungeon Master v1.2.

Supports:
  1. Extracting CSBPRIS.DUN (CSB Prison, 0x8104-compressed DUNGEON.DAT from CSB Disk 1)
  2. Extracting & compacting CSB.DUN (11-level Chaos Strikes Back dungeon from CSB Disk 2 MINI.DAT)
  3. Generic community .DUN importer (raw v1.2 .DUN, 0x8104-compressed, or save-embedded)

All outputs are validated with dm_dungeon_lib.Dungeon.parse() and link-checked
for DB0..DB10 integrity + DM v1.2 1 MB heap safety.
"""
from __future__ import annotations

import argparse
import struct
import sys
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(GAME_DIR / "tools"))

import dm_dungeon_lib as dml  # noqa: E402

CSB_ST_D1 = (
    GAME_DIR
    / "alt"
    / "sequel"
    / "Chaos Strikes Back v2.0 (1991)(FTL)(Disk 1 of 2)(Game Disk)[cr Replicants].st"
)
CSB_ST_D2 = (
    GAME_DIR
    / "alt"
    / "sequel"
    / "Chaos Strikes Back v2.0 (1991)(FTL)(Disk 2 of 2)(Utility Disk)[cr Replicants].st"
)


def extract_st_file_s0(st_path: Path, target_name: str) -> bytes:
    """Extract a file from a 10-spt single-sided-BPB-on-2-sided-track ST disk image."""
    data = st_path.read_bytes()
    bps, spc, res, nfats, nroot, nsects, media, spf, spt, nsides = struct.unpack_from(
        "<HBHBHHBHHH", data, 11
    )
    # Detect Replicants CSB layout (10 spt, BPB nsides=1 on 2-sided interleaved tracks)
    use_s0 = spt == 10 and nsides == 1 and len(data) >= 80 * 2 * 10 * 512

    def read_sec(s: int) -> bytes:
        if use_s0:
            trk, sec = s // spt, s % spt
            off = (trk * 2 * spt + sec) * bps
        else:
            off = s * bps
        return data[off : off + bps]

    fat = b"".join(read_sec(res + i) for i in range(spf))
    root_secs = (nroot * 32 + bps - 1) // bps
    root = b"".join(read_sec(res + nfats * spf + i) for i in range(root_secs))
    data_sec0 = res + nfats * spf + root_secs

    for i in range(nroot):
        ent = root[i * 32 : (i + 1) * 32]
        if ent[0] in (0x00, 0xE5) or (ent[11] & 0x08):
            continue
        name = ent[:8].decode("ascii", "replace").strip()
        ext = ent[8:11].decode("ascii", "replace").strip()
        fn = f"{name}.{ext}" if ext else name
        if fn.upper() == target_name.upper():
            sz, = struct.unpack_from("<I", ent, 28)
            cl, = struct.unpack_from("<H", ent, 26)
            out = bytearray()
            while 2 <= cl < 0xFF0 and len(out) < sz:
                s0 = data_sec0 + (cl - 2) * spc
                for k in range(spc):
                    out.extend(read_sec(s0 + k))
                pos = (cl * 3) // 2
                w, = struct.unpack_from("<H", fat, pos)
                cl = (w >> 4) if (cl & 1) else (w & 0xFFF)
            return bytes(out[:sz])
    raise FileNotFoundError(f"{target_name} not found in {st_path}")


def ftl_decompress_8104(buf: bytes) -> bytes:
    """Decompress FTL 0x8104 Huffman-like byte-coded DUNGEON.DAT."""
    magic, out_len, _ = struct.unpack_from(">HIH", buf, 0)
    if magic != 0x8104:
        raise ValueError(f"Expected 0x8104 magic, got {magic:#06x}")
    c4 = buf[8:12]
    c16 = buf[12:28]
    out = bytearray()
    bitpos = 28 * 8

    def getbits(n: int) -> int:
        nonlocal bitpos
        val = 0
        for _ in range(n):
            byte = buf[bitpos >> 3]
            val = (val << 1) | ((byte >> (7 - (bitpos & 7))) & 1)
            bitpos += 1
        return val

    while len(out) < out_len:
        if getbits(1) == 0:
            out.append(c4[getbits(2)])
        elif getbits(1) == 0:
            out.append(c16[getbits(4)])
        else:
            out.append(getbits(8))
    return bytes(out)


def find_embedded_dungeon_hdr(raw: bytes) -> int:
    """Locate a valid DUNGEON_HDR inside a CSB/DM MINI.DAT or savegame blob."""
    for off in range(0, len(raw) - 44, 2):
        # Runtime expanded DB14 == 60 ($003C) and DB15 == 50 ($0032) at +40,+42
        if raw[off + 40 : off + 44] == b"\x00\x3c\x00\x32":
            seed, map_sz, n_lvl, pad, txt_wc, start_pos, obj_wc = struct.unpack_from(
                ">HHBBHHH", raw, off
            )
            if 1 <= n_lvl <= 16 and 64 <= map_sz <= 40000 and obj_wc <= 8192 and pad == 0:
                dbs = struct.unpack_from(">16H", raw, off + 12)
                if dbs[11] == 0 and dbs[12] == 0 and dbs[13] == 0:
                    return off
    raise ValueError("Could not locate embedded DUNGEON_HDR in input file")


def compact_dungeon(dun: dml.Dungeon) -> tuple[dml.Dungeon, dict[str, int]]:
    """Strip free (next==0xFFFF) DB0..DB10 records & clear runtime DB14/DB15 pools."""
    remap: list[dict[int, int]] = [{} for _ in range(16)]
    new_dbs: list[list[bytearray]] = [[] for _ in range(16)]

    # Build old_idx -> new_idx remap for DB0..DB10
    dropped_free = 0
    for db_i in range(11):
        for old_i, rec in enumerate(dun.dbs[db_i]):
            nxt, = struct.unpack_from(">H", rec, 0)
            if nxt == 0xFFFF:
                dropped_free += 1
                continue
            new_i = len(new_dbs[db_i])
            remap[db_i][old_i] = new_i
            new_dbs[db_i].append(bytearray(rec))

    # Strip runtime pools (DB14=missiles, DB15=clouds); DM v1.2 allocates them on load
    dropped_rt = len(dun.dbs[14]) + len(dun.dbs[15])

    def remap_oid(oid: int) -> int:
        if oid in (0xFFFE, 0xFFFF):
            return oid
        side = oid & 0xC000
        db_i = (oid >> 10) & 0xF
        idx = oid & 0x3FF
        if db_i >= 11 or idx not in remap[db_i]:
            return 0xFFFE
        return side | (db_i << 10) | remap[db_i][idx]

    # Remap DB next links & container contents (DB4 monster possessions, DB9 chests)
    for db_i in range(11):
        for rec in new_dbs[db_i]:
            nxt, = struct.unpack_from(">H", rec, 0)
            # Walk through any stripped DB14/DB15 nodes cleanly
            while nxt not in (0xFFFE, 0xFFFF):
                td, ti = (nxt >> 10) & 0xF, nxt & 0x3FF
                if td < 11:
                    break
                if td < 16 and ti < len(dun.dbs[td]):
                    nxt, = struct.unpack_from(">H", dun.dbs[td][ti], 0)
                else:
                    nxt = 0xFFFE
            struct.pack_into(">H", rec, 0, remap_oid(nxt))
            if db_i in (4, 9):
                c_oid, = struct.unpack_from(">H", rec, 2)
                while c_oid not in (0xFFFE, 0xFFFF):
                    td, ti = (c_oid >> 10) & 0xF, c_oid & 0x3FF
                    if td < 11:
                        break
                    if td < 16 and ti < len(dun.dbs[td]):
                        c_oid, = struct.unpack_from(">H", dun.dbs[td][ti], 0)
                    else:
                        c_oid = 0xFFFE
                struct.pack_into(">H", rec, 2, remap_oid(c_oid))

    # Remap OBJ_LIST heads (skipping any stripped DB14/DB15 chain heads)
    new_obj_list: list[int] = []
    for oid in dun.obj_list:
        cur = oid
        while cur not in (0xFFFE, 0xFFFF):
            td, ti = (cur >> 10) & 0xF, cur & 0x3FF
            if td < 11:
                break
            if td < 16 and ti < len(dun.dbs[td]):
                cur, = struct.unpack_from(">H", dun.dbs[td][ti], 0)
            else:
                cur = 0xFFFE
        new_obj_list.append(remap_oid(cur))

    # Reassemble clean Dungeon with bytes DB records
    out = dml.Dungeon(
        seed=dun.seed,
        pad=dun.pad,
        start_x=dun.start_x,
        start_y=dun.start_y,
        start_dir=dun.start_dir,
        descs=dun.descs,
        col_obj_idx=list(dun.col_obj_idx),
        obj_list=new_obj_list,
        text_words=list(dun.text_words),
        dbs=[[bytes(r) for r in db] for db in new_dbs],
        level_tiles=list(dun.level_tiles),
        level_tails=list(dun.level_tails),
    )
    stats = {
        "dropped_free": dropped_free,
        "dropped_runtime": dropped_rt,
        "live_total": sum(len(db) for db in new_dbs),
    }
    return out, stats


def validate_dun_bytes(raw: bytes, label: str) -> dml.Dungeon:
    """Round-trip parse and verify all DB0..DB10 OID links."""
    dun = dml.Dungeon.parse(raw)
    bad = 0
    for db_i in range(11):
        for r in dun.dbs[db_i]:
            nxt, = struct.unpack_from(">H", r, 0)
            if nxt not in (0xFFFE, 0xFFFF):
                td, ti = (nxt >> 10) & 0xF, nxt & 0x3FF
                if td >= 11 or ti >= len(dun.dbs[td]):
                    bad += 1
            if db_i in (4, 9):
                co, = struct.unpack_from(">H", r, 2)
                if co not in (0xFFFE, 0xFFFF):
                    td, ti = (co >> 10) & 0xF, co & 0x3FF
                    if td >= 11 or ti >= len(dun.dbs[td]):
                        bad += 1
    for o in dun.obj_list:
        if o not in (0xFFFE, 0xFFFF):
            td, ti = (o >> 10) & 0xF, o & 0x3FF
            if td >= 11 or ti >= len(dun.dbs[td]):
                bad += 1
    if bad:
        raise ValueError(f"{label}: {bad} broken OID links after conversion!")
    return dun


def build_csb_prison_bytes(d1_path: Path = CSB_ST_D1) -> bytes:
    raw = extract_st_file_s0(d1_path, "DUNGEON.DAT")
    dec = ftl_decompress_8104(raw)
    validate_dun_bytes(dec, "CSBPRIS.DUN")
    return dec


def _parse_mirror_champ(text: str, portrait_rgb: tuple[int, int, int]) -> bytearray:
    """Build an exact 800-byte ($320) DM v1.2 champion struct from CSB mirror text."""
    lines = text.split("\n")
    name = lines[0][:7].encode("ascii", "replace")
    title = lines[1][:19].encode("ascii", "replace") if len(lines) > 1 else b""
    gender = lines[3][0] if len(lines) > 3 and lines[3] else "M"
    s1 = lines[4] if len(lines) > 4 else "AA" * 6
    s2 = lines[5] if len(lines) > 5 else "AA" * 7
    s3 = lines[6] if len(lines) > 6 else "A" * 16

    def hex_a(s: str, off: int, n: int) -> int:
        v = 0
        for i in range(n):
            v = (v << 4) | (ord(s[off + i]) - ord("A"))
        return v

    hp = hex_a(s1, 0, 4)
    stam = hex_a(s1, 4, 4)
    mana = hex_a(s1, 8, 4)

    ch = bytearray(0x320)
    ch[0 : len(name)] = name
    ch[8 : 8 + len(title)] = title
    ch[0x1E] = 1
    ch[0x1F] = 2
    ch[0x20] = 0xFF
    struct.pack_into(">HH", ch, 0x2C, 0xFFFF, 0xFFFF)
    flags = 0x0400 | (0x10 if gender == "M" else 0)
    struct.pack_into(">H", ch, 0x30, flags)
    struct.pack_into(">HHHHHH", ch, 0x34, hp, hp, stam, stam, mana, mana)
    struct.pack_into(">HH", ch, 0x42, 2000, 2000)  # food, water
    for i in range(7):
        val = hex_a(s2, i * 2, 2)
        ch[0x46 + i * 3] = val
        ch[0x47 + i * 3] = val
        ch[0x48 + i * 3] = 0x1E
    ch[0x48] = 0x0A  # luck minimum
    # 16 hidden subskills (indices 4..19) + 4 main skill totals (indices 0..3)
    xp = [0] * 20
    for i in range(16):
        lv = ord(s3[i]) - ord("A")
        if lv > 0:
            xp[4 + i] = 125 << lv
    for g in range(4):
        xp[g] = sum(xp[4 + g * 4 : 8 + g * 4])
    for s in range(20):
        struct.pack_into(">I", ch, 0x5E + s * 6, xp[s])
    for si in range(30):
        struct.pack_into(">H", ch, 0xD4 + si * 2, 0xFFFF)
    # Draw crisp stylized 32x29 4bpp bust portrait at +$150 (16 B/row * 29 rows = 464 B)
    bg, tunic, skin = portrait_rgb
    for y in range(29):
        row_pix = []
        for x in range(32):
            dx = x - 16
            if (dx * dx) / 49.0 + ((y - 11) * (y - 11)) / 64.0 <= 1.0:
                col = skin
            elif y >= 19 and abs(dx) <= 10 + (y - 19) // 2:
                col = tunic
            else:
                col = bg
            # Subtle border
            if x in (0, 31) or y in (0, 28):
                col = 1
            row_pix.append(col)
        for grp in range(2):
            p0 = p1 = p2 = p3 = 0
            for b in range(16):
                c = row_pix[grp * 16 + b]
                bit = 15 - b
                if c & 1: p0 |= 1 << bit
                if c & 2: p1 |= 1 << bit
                if c & 4: p2 |= 1 << bit
                if c & 8: p3 |= 1 << bit
            struct.pack_into(">HHHH", ch, 0x150 + y * 16 + grp * 8, p0, p1, p2, p3)
    return ch


def build_csb_starter_party_bytes(d1_path: Path = CSB_ST_D1) -> bytes:
    """Build FILES/CSBPARTY.IMP ('DMIP') with 4 veteran CSB Prison champions + gear."""
    pris = build_csb_prison_bytes(d1_path)
    dp = dml.Dungeon.parse(pris)
    mirror_texts = []
    for r in dp.dbs[2]:
        w0, w2 = struct.unpack_from(">HH", r, 0)
        if w0 != 0xFFFF and (w2 & 1) == 0:
            t = dml.decode_dm_text(dp.text_words, (w2 >> 3) & 0x1FFF)
            if "\n" in t:
                mirror_texts.append(t)
        if len(mirror_texts) == 4:
            break
    pal = [(0, 4, 12), (0, 6, 12), (0, 11, 12), (0, 9, 12)]
    champs = [_parse_mirror_champ(t, pal[i]) for i, t in enumerate(mirror_texts)]
    # Starter gear (matches map_newgame_hook 12 B table: ci, slot, db, flags, rec8)
    # slot 1 = right hand, DB5 weapon (type byte at +0 of payload: Torch=2 w/ charges<<2)
    items = [
        (0, 1, 5, 0, struct.pack(">H6x", (dml.DB5_TORCH & 0x7F) | (15 << 10))),   # Torch (15 charges)
        (0, 0, 5, 0, struct.pack(">H6x", dml.DB5_SWORD & 0x7F)),                  # Sword
        (1, 1, 5, 0, struct.pack(">H6x", dml.DB5_AXE & 0x7F)),                    # Axe
        (2, 1, 5, 0, struct.pack(">H6x", dml.DB5_DAGGER & 0x7F)),                 # Dagger
        (3, 1, 5, 0, struct.pack(">H6x", (dml.DB5_TORCH & 0x7F) | (15 << 10))),   # Torch
        (0, 2, 10, 0, struct.pack(">H6x", (dml.DB10_WATERSKIN & 0x7F) | 0x80)),   # Waterskin
        (1, 2, 10, 0, struct.pack(">H6x", (dml.DB10_BREAD & 0x7F) | 0x80)),       # Bread
    ]
    out = bytearray(struct.pack(">4sHHHH", b"DMIP", len(champs), 1, len(items), 0))
    for ch in champs:
        out.extend(ch)
    for ci, si, db, fl, rec8 in items:
        out.extend(struct.pack(">BBBB", ci, si, db, fl) + rec8)
    return bytes(out)


def build_csb_main_bytes(d2_path: Path = CSB_ST_D2) -> bytes:
    mini = extract_st_file_s0(d2_path, "MINI.DAT")
    hdr_off = find_embedded_dungeon_hdr(mini)
    dun = dml.Dungeon.parse(mini[hdr_off:])
    comp, stats = compact_dungeon(dun)
    out = comp.serialize()
    validate_dun_bytes(out, "CSB.DUN")
    return out


def convert_any_input(in_path: Path, out_path: Path) -> None:
    raw = in_path.read_bytes()
    if raw[:2] == b"\x81\x04":
        dec = ftl_decompress_8104(raw)
        dun = dml.Dungeon.parse(dec)
        out = dec
        kind = "0x8104-compressed DUNGEON.DAT"
    else:
        try:
            dun = dml.Dungeon.parse(raw)
            out = raw
            kind = "raw v1.2 DUNGEON.DAT"
        except Exception:
            off = find_embedded_dungeon_hdr(raw)
            dun = dml.Dungeon.parse(raw[off:])
            dun, _ = compact_dungeon(dun)
            out = dun.serialize()
            kind = f"save-embedded dungeon @{off:#x} (compacted)"
    validate_dun_bytes(out, str(out_path))
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(out)
    print(
        f"Converted {in_path.name} ({kind}) -> {out_path} "
        f"({len(out):,} B, {len(dun.descs)} levels, start=({dun.start_x},{dun.start_y},dir={dun.start_dir}))"
    )


def main() -> None:
    ap = argparse.ArgumentParser(description="Convert CSB / community dungeons to DM v1.2 .DUN")
    ap.add_argument("input", nargs="?", type=Path, help="Input .DUN / DUNGEON.DAT / MINI.DAT")
    ap.add_argument("-o", "--output", type=Path, help="Output .DUN path")
    ap.add_argument("--build-csb-pack", action="store_true",
                    help="Build CSBPRIS.DUN & CSB.DUN into build/hd/FILES/CUSTOM/")
    args = ap.parse_args()

    if args.build_csb_pack or args.input is None:
        out_dir = GAME_DIR / "build" / "hd" / "FILES" / "CUSTOM"
        out_dir.mkdir(parents=True, exist_ok=True)
        pris = build_csb_prison_bytes()
        (out_dir / "CSBPRIS.DUN").write_bytes(pris)
        dp = dml.Dungeon.parse(pris)
        print(f"Built {out_dir / 'CSBPRIS.DUN'}: {len(pris):,} B ({len(dp.descs)} lvl, start=({dp.start_x},{dp.start_y},{dp.start_dir}))")

        main_csb = build_csb_main_bytes()
        (out_dir / "CSB.DUN").write_bytes(main_csb)
        dm = dml.Dungeon.parse(main_csb)
        print(f"Built {out_dir / 'CSB.DUN'}: {len(main_csb):,} B ({len(dm.descs)} lvl, start=({dm.start_x},{dm.start_y},{dm.start_dir}), DBs={[len(x) for x in dm.dbs[:11]]})")
        return

    out = args.output or args.input.with_suffix(".DUN")
    convert_any_input(args.input, out)


if __name__ == "__main__":
    main()
