#!/usr/bin/env python3
"""Build patched Mad Professor Mariarti (MARIARTI.PRG + assets) in build/game/.

Never modifies anything under original/ or alt/.
"""
from __future__ import annotations

import io
import pathlib
import struct
import subprocess
import sys
import zipfile

GAME_DIR = pathlib.Path(__file__).resolve().parent.parent
ORIG_ST = GAME_DIR / "original" / "Medway Boys Menu Disk 084 (1990)(Medway Boys).st"
ORIG_ADF = (
    GAME_DIR
    / "alt"
    / "amiga"
    / "Mad Professor Mariarti (1990-07-26)(Krisalis)(beta)[cr SR][t +1 SR].adf"
)
ARCH_ZIP = (
    GAME_DIR
    / "alt"
    / "archimedes"
    / "Mad_Professor_Mariarti_Acorn-Archimedes_ROM_EN.zip"
)
WORK_UNP = GAME_DIR / "work" / "st_unpacked"
PATCH_SRC = GAME_DIR / "patches" / "mpm_ste.s"
BUILD_DIR = GAME_DIR / "build"
GAME_OUT = BUILD_DIR / "game"

MEDWAY_BASE = 0x10420  # Medway Boys pre-relocated PROF0 to $10420
MPTITLE_OFF, MPTITLE_LEN = 0xB20CE, 119928
PROFY_OFF, PROFY_LEN = 0x11800, 119046


def parse_reloc_table(reloc: bytes) -> list[int]:
    if len(reloc) < 4:
        return []
    first = struct.unpack(">I", reloc[:4])[0]
    if first == 0:
        return []
    offs = [first]
    cur = first
    p = 4
    while p < len(reloc):
        b = reloc[p]
        p += 1
        if b == 0:
            break
        if b == 1:
            cur += 254
        else:
            cur += b
            offs.append(cur)
    return offs


def encode_reloc_table(offs: list[int]) -> bytes:
    if not offs:
        return b"\x00\x00\x00\x00"
    offs = sorted(set(offs))
    out = bytearray(struct.pack(">I", offs[0]))
    prev = offs[0]
    for o in offs[1:]:
        diff = o - prev
        assert diff > 0 and (diff & 1) == 0, f"Invalid reloc diff {diff:#x} at {o:#x}"
        while diff > 254:
            out.append(1)
            diff -= 254
        out.append(diff)
        prev = o
    out.append(0)
    return bytes(out)


def ensure_unpacked() -> None:
    if (WORK_UNP / "PROF0").exists() and all(
        (WORK_UNP / f"PROF{i}").exists() for i in range(1, 8)
    ):
        return
    import machine68k as m

    WORK_UNP.mkdir(parents=True, exist_ok=True)
    tmp_med = GAME_DIR / "work" / "st_medway"
    tmp_med.mkdir(parents=True, exist_ok=True)
    if not (tmp_med / "PROF.PRG").exists():
        subprocess.run(
            ["mcopy", "-n", "-i", str(ORIG_ST), "::/PROF*", str(tmp_med)],
            check=True,
        )
    prg = (tmp_med / "PROF.PRG").read_bytes()
    depacker = prg[28 + 0x194 : 28 + 0x3A4]
    for i in range(8):
        name = f"PROF{i}"
        raw = (tmp_med / name).read_bytes()
        if raw[:4] == b"Ice!":
            _, os_ = struct.unpack(">II", raw[4:12])
            mach = m.Machine(m.CPUType.M68000, 2048)
            mem, cpu = mach.mem, mach.cpu
            mem.w_block(0x10100, depacker)
            buf = 0x20000
            mem.w_block(buf, raw + b"\x00" * (os_ + 0x1000))
            mem.w_block(0x1000, struct.pack(">H", 0x4E75))
            cpu.w_reg(m.Register.A6, buf)
            cpu.w_reg(m.Register.A7, 0x18000)
            mem.w32(0x18000, 0x1000)
            cpu.w_pc(0x10100)
            n = 0
            while cpu.r_pc() != 0x1000 and n < 200_000_000:
                mach.execute(50000)
                n += 50000
            out = bytes(mem.r_block(buf, os_))
        else:
            out = raw
        (WORK_UNP / name).write_bytes(out)


def assemble_payload(out_bin: pathlib.Path) -> bytes:
    cmd = [
        "vasmm68k_mot",
        "-Fbin",
        "-m68000",
        "-o",
        str(out_bin),
        str(PATCH_SRC),
    ]
    subprocess.run(cmd, check=True)
    return out_bin.read_bytes()


def main() -> int:
    ensure_unpacked()
    BUILD_DIR.mkdir(parents=True, exist_ok=True)
    GAME_OUT.mkdir(parents=True, exist_ok=True)

    prof0 = (WORK_UNP / "PROF0").read_bytes()
    magic, text_sz, data_sz, bss_sz, sym_sz = struct.unpack(">HIIII", prof0[:18])
    assert magic == 0x601A and data_sz == 0 and sym_sz == 0
    text = bytearray(prof0[28 : 28 + text_sz])
    reloc_offs = parse_reloc_table(prof0[28 + text_sz + data_sz + sym_sz :])
    assert len(reloc_offs) == 1009, f"Unexpected reloc count: {len(reloc_offs)}"

    # Assemble STE payload
    payload = bytearray(assemble_payload(BUILD_DIR / "mpm_ste.bin"))
    pad_len = (len(payload) + 15) & ~15
    payload.extend(b"\x00" * (pad_len - len(payload)))
    payload_off = text_sz  # appended immediately after PROF0 text

    # Fill payload config header at +$5c..+$60 (+$58 is mpm_pause_key_hook)
    struct.pack_into(">I", payload, 0x60, payload_off)

    # 1) Un-relocate all 1,009 PROF0 entries by subtracting MEDWAY_BASE ($10420)
    #    and shift any BSS reference (>= text_sz) forward by +pad_len.
    reloc_set = set(reloc_offs)
    for o in reloc_offs:
        val = struct.unpack_from(">I", text, o)[0]
        assert val >= MEDWAY_BASE, f"Reloc {o:#x} has low value {val:#x}"
        unrel = val - MEDWAY_BASE
        if unrel >= text_sz:
            unrel += pad_len
        struct.pack_into(">I", text, o, unrel)

    # 2) Patch Phase 1 hook sites (always use absolute long + GEMDOS reloc entry!)
    #    - rel 0x0006: jmp <mpm_boot_init = payload_off + 0x00>
    assert text[0x0006:0x0008] == b"\x4e\xf9"
    struct.pack_into(">I", text, 0x0008, payload_off + 0x00)
    assert 0x0008 in reloc_set

    #    - rel 0x916c: jsr $10000.l -> jsr <mpm_load_file = payload_off + 0x04>
    assert text[0x916C:0x916E] == b"\x4e\xb9"
    struct.pack_into(">I", text, 0x916E, payload_off + 0x04)
    reloc_set.add(0x916E)

    #    - rel 0x76fa: bsr.w $7788 -> jsr <mpm_title_hook = payload_off + 0x08>
    #      Note: rel 0x76fa is 4 bytes (6100 008c); replace with jsr abs.l (6B) by
    #      redirecting via a 6-byte stub at unused pad? Even cleaner: rel 0x76fa..0x7700
    #      is 8 bytes? No, 0x76fe is st.b $118(a6). Put a tiny hook at rel 0x9174?
    #      No — we have payload right at payload_off; overwrite rel 0x76fa (4 bytes)
    #      Wait: rel 0x76fa is inside PROF0 text, so jump via `jsr` into rel 0x7788?
    #      Check rel 0x7788: it's 4 bytes `43e9 7a80` (lea $7a80(a1),a1) followed by `3e3c 0031`!
    #      Replacing 6 bytes at rel 0x7788 with `jmp (mpm_title_hook).l` works AND keeps
    #      0x76fa untouched — wait: mpm_title_hook must run orig instructions first!
    #      We can overwrite rel 0x7788..0x778e (8 bytes) with:
    #        jmp <payload_off + 0x08>.l ; nop
    #      and patch cfg_orig_titlecpy in payload to 0x7790 after doing lea $7a80(a1),a1 + move.w #$31,d7!
    #      Actually even simpler: check rel 0x7788:
    #        07788: 43e9 7a80  lea $7a80(a1), a1
    #        0778c: 3e3c 0031  move.w #$31, d7
    #      We'll just copy those 8 bytes in mpm_title_hook? No — replace rel 0x77ae?
    #      EVEN BETTER: `077aa: dbra d7,$7794; 077ae: rts` — let's hook `076fa` via
    #      rel 0x7788 = `jmp mpm_title_hook.l` and patch `mpm_title_hook` to do `lea $7a80(a1),a1`
    #      + `move.w #$31,d7` + `jsr 0x7790`! Zero lost bytes, wait 0x7788 is 6 bytes (`4ef9 xx xx xx xx`)
    #      + 2 bytes `4e71` = exact match for 0x7788..0x7790!
    assert text[0x7788:0x7790] == bytes.fromhex("43e97a803e3c0031"), text[0x7788:0x7790].hex()
    text[0x7788:0x7790] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x08) + b"\x4e\x71"
    reloc_set.add(0x778A)

    # 3) Phase 2: STE Blitter hooks (with non-Blitter fallback)
    #    - rel 0x062c (6 bytes: tst.w d1 [4a41], bpl.b $642 [6a12], neg.w d1 [4441])
    assert text[0x062C:0x0632] == bytes.fromhex("4a416a124441"), text[0x062C:0x0632].hex()
    text[0x062C:0x0632] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x0C)
    reloc_set.add(0x062E)

    #    - rel 0x1e2a (enemy bg save: 4 bytes lea + 6 bytes lea = overwrite first 6, fallback skips to 0x1e2e)
    assert text[0x1E2A:0x1E2E] == bytes.fromhex("49faff3a"), text[0x1E2A:0x1E2E].hex()
    text[0x1E2A:0x1E34] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x14) + b"\x4e\x71\x4e\x71"
    reloc_set.add(0x1E2C)
    reloc_set.discard(0x1E30)  # was the $5323a address inside overwritten lea!

    #    - rel 0x1e80 (enemy bg restore: overwrite 0x1e80..0x1e8a)
    assert text[0x1E80:0x1E84] == bytes.fromhex("49fafee4"), text[0x1E80:0x1E84].hex()
    text[0x1E80:0x1E8A] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x18) + b"\x4e\x71\x4e\x71"
    reloc_set.add(0x1E82)
    reloc_set.discard(0x1E86)  # was the $5323a address inside overwritten lea!

    # 4) Phase 3: STE hardware horizontal scroll hooks
    #    - rel 0x2ec2 (16x16 coin/shot draw: 6 bytes tst.w d1; bpl.b; neg.w d1)
    assert text[0x2EC2:0x2EC8] == bytes.fromhex("4a416a124441"), text[0x2EC2:0x2EC8].hex()
    text[0x2EC2:0x2EC8] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x10)
    reloc_set.add(0x2EC4)

    #    - rel 0x31e4 (camera scroll/flip: 8 bytes move.w $190(a6),d0; move.w $192(a6),d1)
    assert text[0x31E4:0x31EC] == bytes.fromhex("302e0190322e0192"), text[0x31E4:0x31EC].hex()
    text[0x31E4:0x31EC] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x1C) + b"\x4e\x71"
    reloc_set.add(0x31E6)

    #    - rel 0xb1d4 (full room draw: 8 bytes moveq #0,d0; moveq #0,d1; move.w $198(a6),d0)
    assert text[0xB1D4:0xB1DC] == bytes.fromhex("70007200302e0198"), text[0xB1D4:0xB1DC].hex()
    text[0xB1D4:0xB1DC] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x20) + b"\x4e\x71"
    reloc_set.add(0xB1D6)

    #    - rel 0xb2cc (animated tiles: 8 bytes moveq #0,d0; moveq #0,d1; move.w $198(a6),d0)
    assert text[0xB2CC:0xB2D4] == bytes.fromhex("70007200302e0198"), text[0xB2CC:0xB2D4].hex()
    text[0xB2CC:0xB2D4] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x24) + b"\x4e\x71"
    reloc_set.add(0xB2CE)

    #    - rel 0x28e4 (Timer B ISR: 6 bytes tst.w $12354.l)
    assert text[0x28E4:0x28E6] == b"\x4a\x79", text[0x28E4:0x28EA].hex()
    text[0x28E4:0x28EA] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x28)
    reloc_set.add(0x28E6)
    reloc_set.discard(0x28E6 + 0)  # keep 0x28e6 as our jmp target; remove old 0x28e6
    reloc_set.add(0x28E6)

    #    - rel 0x1f36..0x1f40 (VBL ISR: 4B movem.l + 6B tst.b $123c6.l = 10 bytes)
    assert text[0x1F36:0x1F3C] == bytes.fromhex("48e7fffe4a39"), text[0x1F36:0x1F3C].hex()
    text[0x1F36:0x1F40] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x2C) + b"\x4e\x71\x4e\x71"
    reloc_set.add(0x1F38)
    reloc_set.discard(0x1F3C)  # overwritten $123c6 pointer

    #    - rel 0x2584..0x258c (player bg save inside VBL: 4B movem.l + 4B bsr.w $5d4 = 8 bytes)
    assert text[0x2584:0x258C] == bytes.fromhex("48e7fdc06100e04a"), text[0x2584:0x258C].hex()
    text[0x2584:0x258C] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x30) + b"\x4e\x71"
    reloc_set.add(0x2586)

    # 5) Phase 4: STE DMA 4-ch ProTracker audio + 15 Amiga SFX hooks
    #    - rel 0x6e58..0x6e62 (YM tick: 4B movem.l + 6B lea $ff8800.l,a5 = 10 bytes)
    assert text[0x6E58:0x6E62] == bytes.fromhex("48e7fffe4bf900ff8800"), text[0x6E58:0x6E62].hex()
    text[0x6E58:0x6E62] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x34) + b"\x4e\x71\x4e\x71"
    reloc_set.add(0x6E5A)

    #    - rel 0x6f92..0x6f98 (SFX priority gate: tst.w $75ec.l = 6 bytes)
    assert text[0x6F92:0x6F98] == bytes.fromhex("4a79000075ec"), text[0x6F92:0x6F98].hex()
    text[0x6F92:0x6F98] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x44)
    reloc_set.add(0x6F94)

    #    - rel 0x6f9e..0x6fa6 (SFX force trigger: 8 bytes)
    assert text[0x6F9E:0x6FA6] == bytes.fromhex("2f0933c0000075ec"), text[0x6F9E:0x6FA6].hex()
    text[0x6F9E:0x6FA6] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x38) + b"\x4e\x71"
    reloc_set.add(0x6FA0)
    reloc_set.discard(0x6FA2)  # overwritten $17a0c pointer

    #    - rel 0x7440..0x7448 (music start: move.w #$7f,$75ee.l = 8 bytes)
    assert text[0x7440:0x7448] == bytes.fromhex("33fc007f000075ee"), text[0x7440:0x7448].hex()
    text[0x7440:0x7448] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x3C) + b"\x4e\x71"
    reloc_set.add(0x7442)
    reloc_set.discard(0x7444)  # overwritten $17a0e pointer

    #    - rel 0x74a8..0x74ae (music stop: lea $ff8800.l,a5 = 6 bytes)
    assert text[0x74A8:0x74AE] == bytes.fromhex("4bf900ff8800"), text[0x74A8:0x74AE].hex()
    text[0x74A8:0x74AE] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x40)
    reloc_set.add(0x74AA)

    #    - rel 0xb180..0xb186 (flip/pace wait: move.w #-1,$1a8(a6) = 6 bytes)
    assert text[0xB180:0xB186] == bytes.fromhex("3d7cffff01a8"), text[0xB180:0xB186].hex()
    text[0xB180:0xB186] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x48)
    reloc_set.add(0xB182)

    # 6) Phase 5: STE Enhanced Joypad / JagPad + 2+ button controller hook
    #    - rel 0x20d4..0x20dc (HW input read: 2B moveq #0,d0 + 6B move.b $0231.l,d0 = 8 bytes)
    assert text[0x20D4:0x20DC] == bytes.fromhex("7000103900000231"), text[0x20D4:0x20DC].hex()
    text[0x20D4:0x20DC] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x4C) + b"\x4e\x71"
    reloc_set.add(0x20D6)
    reloc_set.discard(0x20D8)  # overwritten $0231 pointer

    # 7) Phase 6 (v1.1): Pause Lab Map overlay, JagPad Pause key, & Persistent High Scores
    #    - rel 0x998a..0x9990 (Pause entry: lea $6ba0.l,a0 = 6 bytes)
    assert text[0x998A:0x9990] == bytes.fromhex("41f900006ba0"), text[0x998A:0x9990].hex()
    text[0x998A:0x9990] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x50)
    assert 0x998C in reloc_set

    #    - rel 0x80f6..0x80fe (High-score sort + clear: bsr.w $8306; bsr.w $79ba = 8 bytes)
    assert text[0x80F6:0x80FE] == bytes.fromhex("6100020c6100f8bc"), text[0x80F6:0x80FE].hex()
    text[0x80F6:0x80FE] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x54) + b"\x4e\x71"
    reloc_set.add(0x80F8)

    #    - rel 0x97f4..0x97fa (F1 Pause key check: tst.b $01e9.l = 6 bytes)
    assert text[0x97F4:0x97FA] == bytes.fromhex("4a39000001e9"), text[0x97F4:0x97FA].hex()
    text[0x97F4:0x97FA] = b"\x4e\xf9" + struct.pack(">I", payload_off + 0x58)
    assert 0x97F6 in reloc_set

    # Assemble updated GEMDOS PRG
    new_text = bytes(text) + bytes(payload)
    new_text_sz = len(new_text)
    new_reloc = encode_reloc_table(sorted(reloc_set))
    hdr = struct.pack(">HIIIIIIH", 0x601A, new_text_sz, 0, bss_sz, 0, 0, 0, 0)
    out_prg = GAME_OUT / "MARIARTI.PRG"
    out_prg.write_bytes(hdr + new_text + new_reloc)
    print(
        f"Built {out_prg.name}: text={new_text_sz:#x} (payload={pad_len:#x} @ {payload_off:#x}), "
        f"bss={bss_sz:#x}, relocs={len(reloc_set)}"
    )

    # Copy PROF1..PROF7 (trim trailing $e5 padding from ByteKiller files? No, keep exact unpacked bytes!)
    for i in range(1, 8):
        src = WORK_UNP / f"PROF{i}"
        dst = GAME_OUT / f"PROF{i}"
        data = src.read_bytes()
        if i >= 2:
            plen = struct.unpack(">I", data[:4])[0]
            data = data[: 4 + plen]  # exact ByteKiller stream
        dst.write_bytes(data)
        print(f"  Copied {dst.name}: {len(data):6d} B")

    # Extract Amiga MODs into build/game/
    adf = ORIG_ADF.read_bytes()
    mptitle = adf[MPTITLE_OFF : MPTITLE_OFF + MPTITLE_LEN]
    profy = adf[PROFY_OFF : PROFY_OFF + PROFY_LEN]
    assert mptitle[1080:1084] == b"M.K."
    assert profy[1080:1084] == b"M.K."
    (GAME_OUT / "MPTITLE.MOD").write_bytes(mptitle)
    (GAME_OUT / "PROFY.MOD").write_bytes(profy)
    print(f"  Extracted MPTITLE.MOD ({len(mptitle)} B) & PROFY.MOD ({len(profy)} B)")

    # Extract deduplicated music-only ARCPROF.MOD (S01..S12 + 34 patterns; shares S13..S27 SFX from PROFY.MOD)
    if ARCH_ZIP.exists():
        with zipfile.ZipFile(ARCH_ZIP) as oz:
            inner_raw = oz.read("Game Files/Mad Professor Mariarti (1990)(Krisalis).zip")
        with zipfile.ZipFile(io.BytesIO(inner_raw)) as iz:
            arch_adf = iz.read("Mad Professor Mariarti (1990)(Krisalis).adf")
        arc_base = 0x2000
        assert arch_adf[arc_base + 1080 : arc_base + 1084] == b"M.K."
        assert arch_adf[arc_base : arc_base + 9] == b"archiprof"
        maxpat = max(arch_adf[arc_base + 952 : arc_base + 1080])
        s01_12_len = sum(
            struct.unpack_from(">H", arch_adf, arc_base + 20 + s * 30 + 22)[0] * 2
            for s in range(12)
        )
        music_end = 1084 + (maxpat + 1) * 1024 + s01_12_len
        arc_mod = bytearray(arch_adf[arc_base : arc_base + music_end])
        for s in range(12, 31):
            so = 20 + s * 30
            arc_mod[so + 22 : so + 24] = b"\x00\x00"  # length
            arc_mod[so + 26 : so + 30] = b"\x00\x00\x00\x00"  # rep_st + rep_len
        (GAME_OUT / "ARCPROF.MOD").write_bytes(arc_mod)
        print(f"  Extracted ARCPROF.MOD ({len(arc_mod)} B, music-only, pats={maxpat + 1})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
