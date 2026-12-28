#!/usr/bin/env python3
"""Reproducible patch builder for Powerdrome (Atari ST, English STCS base).

Assembles patches/pd_payload.s with vasmm68k_mot, appends it to the end of
ACTARUS.PRG's TEXT segment (padded to 4-byte alignment), updates tlen, appends
new relocation entries for the jmp/jsr abs.l hooks, verifies every hook site's
original bytes before patching, and writes build/game/{AUTO/ACTARUS.PRG, AWK/*}.

Usage:
  python3 tools/pdpatch.py build
  python3 tools/pdpatch.py verify
"""
from __future__ import annotations

import hashlib
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ORIG_DIR = ROOT / "work" / "orig"
ORIG_PRG = ORIG_DIR / "AUTO" / "ACTARUS.PRG"
ORIG_PRG_MD5 = "00fac935069a41757136a226d9f294ed"

PATCH_SRC = ROOT / "patches" / "pd_payload.s"
BUILD_DIR = ROOT / "build"
BUILD_GAME = BUILD_DIR / "game"
PAYLOAD_BIN = BUILD_DIR / "pd_payload.bin"

ORIG_TLEN = 0x1EB82
PAYLOAD_ORG = 0x1EB84  # 4-byte aligned


def decode_reloc(reloc: bytes) -> list[int]:
    if len(reloc) < 4:
        return []
    first = struct.unpack_from(">I", reloc, 0)[0]
    if first == 0:
        return []
    offsets = [first]
    cur = first
    i = 4
    while i < len(reloc):
        b = reloc[i]
        i += 1
        if b == 0:
            break
        elif b == 1:
            cur += 254
        else:
            cur += b
            offsets.append(cur)
    return offsets


def encode_reloc(offsets: list[int]) -> bytes:
    if not offsets:
        return b"\x00\x00\x00\x00"
    offs = sorted(set(offsets))
    out = bytearray(struct.pack(">I", offs[0]))
    prev = offs[0]
    for off in offs[1:]:
        diff = off - prev
        assert diff > 0, f"Duplicate/unsorted reloc offset: {off} <= {prev}"
        while diff > 254:
            out.append(1)
            diff -= 254
        out.append(diff)
        prev = off
    out.append(0)
    return bytes(out)


def assemble_payload() -> tuple[bytes, dict[str, int]]:
    BUILD_DIR.mkdir(parents=True, exist_ok=True)
    lst_path = BUILD_DIR / "pd_payload.lst"
    cmd = [
        "vasmm68k_mot",
        "-m68000",
        "-Fbin",
        "-spaces",
        "-opt-allbra",
        "-I", str(PATCH_SRC.parent),
        "-L", str(lst_path),
        "-o", str(PAYLOAD_BIN),
        str(PATCH_SRC),
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        print("vasm stdout:\n" + res.stdout, file=sys.stderr)
        print("vasm stderr:\n" + res.stderr, file=sys.stderr)
        raise SystemExit(1)

    payload = PAYLOAD_BIN.read_bytes()
    syms: dict[str, int] = {}
    lst_text = lst_path.read_text()
    # Parse symbols section of vasmm68k_mot listing ("0001EF90 pd_joystick")
    in_syms = False
    for line in lst_text.splitlines():
        s = line.strip()
        if s.startswith("Symbols"):
            in_syms = True
            continue
        if in_syms and s:
            m = re.match(r"^([0-9a-fA-F]{8})\s+([A-Za-z_][A-Za-z0-9_.]*)$", s)
            if m:
                syms[m.group(2)] = int(m.group(1), 16)
    return payload, syms


def nop_pad(n: int) -> bytes:
    assert n % 2 == 0 and n >= 0
    return b"\x4e\x71" * (n // 2)


def patch_abs_branch(
    text: bytearray,
    relocs: list[int],
    off: int,
    expected: bytes,
    opcode: int,
    target: int,
    desc: str,
) -> None:
    """Verify original bytes at `off`, write `jsr/jmp abs.l target` + NOP pad, add reloc."""
    actual = bytes(text[off : off + len(expected)])
    if actual != expected:
        raise RuntimeError(
            f"Hook mismatch at TEXT+0x{off:05x} ({desc}):\n"
            f"  expected: {expected.hex()}\n"
            f"  actual:   {actual.hex()}"
        )
    assert len(expected) >= 6, f"Hook site too small ({len(expected)} B) at 0x{off:x}"
    repl = struct.pack(">HI", opcode, target) + nop_pad(len(expected) - 6)
    text[off : off + len(repl)] = repl
    relocs.append(off + 2)


def verify_and_patch(text: bytearray, off: int, expected: bytes, repl: bytes, desc: str) -> None:
    actual = bytes(text[off : off + len(expected)])
    if actual != expected:
        raise RuntimeError(
            f"Hook mismatch at TEXT+0x{off:05x} ({desc}):\n"
            f"  expected: {expected.hex()}\n"
            f"  actual:   {actual.hex()}"
        )
    assert len(repl) == len(expected)
    text[off : off + len(repl)] = repl


def build_prg() -> bytes:
    raw = ORIG_PRG.read_bytes()
    md5 = hashlib.md5(raw).hexdigest()
    if md5 != ORIG_PRG_MD5:
        raise RuntimeError(f"Unexpected ACTARUS.PRG md5: {md5} (expected {ORIG_PRG_MD5})")

    magic, tlen, dlen, blen, slen = struct.unpack_from(">HLLLL", raw, 0)
    assert magic == 0x601A and tlen == ORIG_TLEN and dlen == 0 and blen == 0 and slen == 0
    hdr_tail = raw[18:28]  # prgflags (4) + absflag (2) + reserved (4) = 10 bytes
    text = bytearray(raw[28 : 28 + tlen])
    relocs = decode_reloc(raw[28 + tlen :])

    # Double-check msg termination in original PRG ($2524 = "PITCH LOCK ENGAGED")
    end_b = text[0x2524 + 18]
    print(f"Original HUD msg terminator byte at $2524+18: 0x{end_b:02x}")

    payload, syms = assemble_payload()
    def sym(name: str) -> int:
        if name not in syms:
            raise KeyError(f"Missing symbol {name!r}. Available: {sorted(syms)[:30]}")
        return syms[name]

    JMP_L = 0x4EF9
    JSR_L = 0x4EB9

    # --- 1. 24-bit I/O -> 32-bit sign-extended I/O (TT030 / Falcon 030 compat) ---
    for site in (0x410A, 0x4150, 0x4224, 0x423C, 0xF83E, 0xF85E, 0xF882, 0xFA86):
        assert text[site + 2 : site + 6] == b"\x00\xff\x82\x40", f"Bad PAL0 at 0x{site:x}"
        text[site + 2 : site + 6] = b"\xff\xff\x82\x40"
    for site in (0x4126, 0x44F2, 0x450E, 0x45A2, 0x4670, 0x498A):
        assert text[site + 4 : site + 8] == b"\x00\xff\xfa\x0f", f"Bad MFP_ISRA at 0x{site:x}"
        text[site + 4 : site + 8] = b"\xff\xff\xfa\x0f"

    # --- 2. Credit string replacement on Race Control panel ---
    verify_and_patch(
        text, 0x016E6,
        b" CRACKED BY STCS  ",
        b"ENHANCED: DAD v1.5",
        "Race Control credit string",
    )

    # --- 3. Amiga Controls hooks ---
    patch_abs_branch(
        text, relocs, 0x08970,
        bytes.fromhex("4e713d7c000003b4"),
        JMP_L, sym("pd_joystick"),
        "Joystick routine hook",
    )
    patch_abs_branch(
        text, relocs, 0x08624,
        bytes.fromhex("3e2e03b408070000670000ce48e760e03f3cffff3f3c000b4e4d588f4cdf0706020000036612"),
        JMP_L, sym("pd_accel_check"),
        "Mouse/Joy afterburner check hook",
    )
    patch_abs_branch(
        text, relocs, 0x08376,
        bytes.fromhex("da41dc42de43"),
        JSR_L, sym("pd_force_field_pos"),
        "Force field / autopilot position assist hook",
    )
    patch_abs_branch(
        text, relocs, 0x08298,
        bytes.fromhex("6100e4266100e36e6100e4d8"),
        JSR_L, sym("pd_force_field_steer"),
        "Force field / autopilot steering hook",
    )
    patch_abs_branch(
        text, relocs, 0x0873E,
        bytes.fromhex("3e2e0170be6e03d46f0a9e6e03d4e2479f6e0170"),
        JSR_L, sym("pd_speed_cap"),
        "Force field speed cap hook",
    )
    patch_abs_branch(
        text, relocs, 0x07738,
        bytes.fromhex("b03c000967000664"),
        JMP_L, sym("pd_race_key"),
        "Main race loop key dispatch hook",
    )
    patch_abs_branch(
        text, relocs, 0x0EAC8,
        bytes.fromhex("4a6e00f46600004c"),
        JMP_L, sym("pd_pitch_lock_hook"),
        "Pitch lock mutual exclusion hook",
    )

    # --- 4. Fixed-timestep physics / decoupled high-FPS render hooks ---
    patch_abs_branch(
        text, relocs, 0x075DA,
        bytes.fromhex("4a6e00a867046100d74c61000a16"),
        JSR_L, sym("pd_race_tick"),
        "Main race loop decoupled tick hook",
    )
    verify_and_patch(
        text, 0x0761C,
        bytes.fromhex("52ae0058"),
        nop_pad(4),
        "Suppress per-render-frame counter increment",
    )
    patch_abs_branch(
        text, relocs, 0x07FFC,
        bytes.fromhex("4df9000001b4"),
        JMP_L, sym("pd_7ffc_entry"),
        "$7ffc entry hook",
    )
    patch_abs_branch(
        text, relocs, 0x084A8,
        bytes.fromhex("610038c061004136"),
        JMP_L, sym("pd_render_gate"),
        "$84a8 render gate hook",
    )
    patch_abs_branch(
        text, relocs, 0x08548,
        bytes.fromhex("61001e9c6100c4c8"),
        JMP_L, sym("pd_hud_gate"),
        "$8548 HUD gate hook",
    )

    # --- 5. Startup ST-Low / Falcon VIDEL compatibility hook ($000188) ---
    patch_abs_branch(
        text, relocs, 0x00188,
        bytes.fromhex("4eb90001c2f4"),
        JSR_L, sym("pd_init_video"),
        "Startup ST-Low / Falcon VIDEL video init hook",
    )

    # --- 6. UX: Race Control tooltips, Tune-Up tooltips, Pit hint, Pause controls ---
    patch_abs_branch(
        text, relocs, 0x0CAC2,
        bytes.fromhex("266e025a6100165e"),
        JSR_L, sym("pd_menu_refresh"),
        "Race Control menu text refresh tooltip reset hook",
    )
    patch_abs_branch(
        text, relocs, 0x0DAF2,
        bytes.fromhex("22790001eb12206900747e0161003950"),
        JSR_L, sym("pd_menu_tooltip"),
        "Race Control hover tooltip hook",
    )
    patch_abs_branch(
        text, relocs, 0x0DD70,
        bytes.fromhex("22790001eb12206900747e01610036d2"),
        JSR_L, sym("pd_tune_tooltip"),
        "Tune-Up hover tooltip hook",
    )
    patch_abs_branch(
        text, relocs, 0x0E5F4,
        bytes.fromhex("52ae00584a6e029c"),
        JSR_L, sym("pd_pit_hint"),
        "Pit Garage SPACE launch hint hook",
    )
    patch_abs_branch(
        text, relocs, 0x077C2,
        bytes.fromhex("3f3c00023f3c00024e4d588fb03c00736706b03c005366e8"),
        JSR_L, sym("pd_pause_overlay"),
        "Pause + Controls overlay hook",
    )

    # --- 7. Bypass P1/P2/P3.PCC byte-sum check so upgraded STE artwork loads ---
    verify_and_patch(
        text, 0x03A9E,
        bytes.fromhex("6706"),
        bytes.fromhex("6006"),
        "Bypass PCC byte-sum copy-protection check",
    )

    # --- 8. STE DMA audio: intercept all 51 Dosound trap #14 call sites ---
    ds_pat = bytes.fromhex("2f083f3c00204e4e5c8f")
    ds_hits = [m.start() for m in re.finditer(re.escape(ds_pat), bytes(text))]
    assert len(ds_hits) == 51, f"Expected 51 Dosound sites, found {len(ds_hits)}"
    ds_target = sym("pd_dosound")
    for off in ds_hits:
        patch_abs_branch(text, relocs, off, ds_pat, JSR_L, ds_target, "Dosound -> STE DMA hook")
    print(f"Patched {len(ds_hits)} Dosound sites -> pd_dosound (0x{ds_target:x})")

    # --- 9. Bonus Track 6 (ESTORICA — AWK\C6.TRK) ---
    verify_and_patch(
        text, 0x0CCF6,
        bytes.fromhex("ba7c0006"),
        bytes.fromhex("ba7c0007"),
        "Cycle Tracks button 0..6 (include ESTORICA)",
    )
    patch_abs_branch(
        text, relocs, 0x1B93E,
        bytes.fromhex("4eb90001de0a"),
        JSR_L, sym("pd_c6_seek_fix"),
        "Reset seek offset to 0 when loading AWK\\C6.TRK (preserves $1b948 branch target)",
    )
    patch_abs_branch(
        text, relocs, 0x0CDBC,
        bytes.fromhex("3a2e00f4e54520705000"),
        JSR_L, sym("pd_track_map"),
        "Track 6 mini-map fallback (avoid $1eb12[6] OOB)",
    )
    patch_abs_branch(
        text, relocs, 0x0CDD8,
        bytes.fromhex("302e00f46100d2da"),
        JSR_L, sym("pd_track_record"),
        "Track 6 lap record display from H.DAT slot 6",
    )
    patch_abs_branch(
        text, relocs, 0x07C70,
        bytes.fromhex("22300000b2ae01e66f24"),
        JMP_L, sym("pd_hdat_cmp"),
        "Treat H.DAT slot==0 as unset when recording new lap record",
    )
    patch_abs_branch(
        text, relocs, 0x0CDE2,
        bytes.fromhex("3a2e00f4e5454a6e02de"),
        JMP_L, sym("pd_track_desc"),
        "Track 6 ESTORICA description hook",
    )

    # --- 10. Mshrink reserve ($00118) for STE.DAT Malloc on >= 512 KB free ---
    patch_abs_branch(
        text, relocs, 0x00118,
        bytes.fromhex("048300001000"),
        JSR_L, sym("pd_mshrink_reserve"),
        "Reserve 100 KB for STE.DAT Malloc on >= 512 KB free",
    )

    # --- 11. Smooth 12-bit STE brightness-ordered palette fades ($f8ae / $f928) ---
    # Note: $f924 loads a1=4(a7) and falls into $f928; 8 other callers enter $f928 directly with a1 set!
    patch_abs_branch(
        text, relocs, 0x0F8AE,
        bytes.fromhex("45f9000036d461c8"),
        JMP_L, sym("pd_fade_out"),
        "Smooth STE 12-bit fade-out hook",
    )
    patch_abs_branch(
        text, relocs, 0x0F928,
        bytes.fromhex("45f9000036d4"),
        JMP_L, sym("pd_fade_in"),
        "Smooth STE 12-bit fade-in hook (preserves $f924 entry and $f928 entry)",
    )
    patch_abs_branch(
        text, relocs, 0x0708C,
        bytes.fromhex("e54024700000"),
        JSR_L, sym("pd_track_pal"),
        "Track 6 palette table fallback (avoid $b06[6] OOB)",
    )

    # --- 12. Title screen 3-band Timer-B LoadScrn32 raster split (STE/MegaSTE/Falcon) ---
    patch_abs_branch(
        text, relocs, 0x1ABE8,
        bytes.fromhex("48790001e54a"),
        JSR_L, sym("pd_p1_name_hook"),
        "Load PS.PCC (3-band Timer-B LoadScrn32) on STE/MegaSTE/Falcon",
    )
    patch_abs_branch(
        text, relocs, 0x1AC1A,
        bytes.fromhex("4eb90000f924"),
        JSR_L, sym("pd_title_fade_in"),
        "Simultaneous 3-band Timer-B title fade-in",
    )

    # --- 13. Mouse sensitivity (5 levels: 0.25x..2.00x) ---
    patch_abs_branch(
        text, relocs, 0x08794,
        bytes.fromhex("3d4203b63d4303b84442"),
        JSR_L, sym("pd_mouse_scale"),
        "Mouse sensitivity scaling hook (preserves raw $3b6/$3b8)",
    )
    patch_abs_branch(
        text, relocs, 0x0CC26,
        bytes.fromhex("6100105460bc"),
        JMP_L, sym("pd_mouse_btn"),
        "Race Control Mouse icon cycles sensitivity 1-5 (dispatch 1)",
    )
    patch_abs_branch(
        text, relocs, 0x0CCBA,
        bytes.fromhex("61000fc060c4"),
        JMP_L, sym("pd_mouse_btn2"),
        "Race Control Mouse icon cycles sensitivity 1-5 (dispatch 2)",
    )

    # --- 14. Runtime 2P datalink BIOS calls: MIDI(3) default <-> AUX/RS-232(1) ---
    link_sites = [
        (0x04D68, "0001", "588f", "pd_link_bconstat"),
        (0x04D7A, "0002", "588f", "pd_link_bconin"),
        (0x04DBA, "0001", "588f", "pd_link_bconstat"),
        (0x04DCA, "0002", "588f", "pd_link_bconin"),
        (0x04DF0, "0001", "588f", "pd_link_bconstat"),
        (0x04E00, "0002", "588f", "pd_link_bconin"),
        (0x04E18, "0001", "588f", "pd_link_bconstat"),
        (0x04E28, "0002", "588f", "pd_link_bconin"),
        (0x04E50, "0008", "588f", "pd_link_bcostat"),
        (0x04E66, "0003", "5c8f", "pd_link_bconout"),
        (0x05586, "0008", "588f", "pd_link_bcostat"),
        (0x0559E, "0003", "5c8f", "pd_link_bconout"),
        (0x055C2, "0001", "588f", "pd_link_bconstat"),
        (0x055D2, "0002", "588f", "pd_link_bconin"),
    ]
    for off, fn_hex, add_hex, helper in link_sites:
        patch_abs_branch(
            text, relocs, off,
            bytes.fromhex(f"3f3c00013f3c{fn_hex}4e4d{add_hex}"),
            JSR_L, sym(helper),
            f"BIOS datalink fn=${fn_hex} -> {helper} at 0x{off:05x}",
        )
    print(f"Patched {len(link_sites)} datalink BIOS sites -> runtime pd_link_dev (MIDI/RS-232)")

    # --- 15. In-game 32-color 12-bit STE palettes (Amiga COCKPIT + track atmospheres + STE-safe $f9b2) ---
    patch_abs_branch(
        text, relocs, 0x0F9B2,
        bytes.fromhex("246e042247f900003714"),
        JMP_L, sym("pd_f9b2_ste"),
        "STE linear-brightness darkening in $f9b2 (prevents bit-3 flash)",
    )
    # Upgrade cockpit ($9a2, exact Amiga COCKPIT CMAP) and track palettes ($a66..$ae6)
    ste_pals = [
        (0x009A2, "000002220bbb0f000ccc00bf0c000fcc0ddd07770ff00f2000c001110cc00fff", "Cockpit / Track 0,1,4 (Amiga COCKPIT 12-bit STE)"),
        (0x00A66, "0000020003000f000400020204000f33050006000ff00f400250010004400fff", "In-game palette $a66 (12-bit STE)"),
        (0x00A86, "0000030004000f0005100f4404000f3306320f430ff00f400250020004400fff", "In-game palette $a86 (12-bit STE)"),
        (0x00AA6, "0000011202230f000334000104000f330556066f0ff00f400250000204400fff", "Track 5 twilight blue/steel (12-bit STE)"),
        (0x00AC6, "0000012102320f000343044404000f33056506f60ff00f400250001004400fff", "Track 2 emerald (12-bit STE)"),
        (0x00AE6, "0000022103320f000442045f04000f3306630ff40ff00f400250011004400fff", "Track 3 desert ochre (12-bit STE)"),
    ]
    for off, hex_pal, desc in ste_pals:
        pal_b = bytes.fromhex(hex_pal)
        assert len(pal_b) == 32
        text[off : off + 32] = pal_b
    print(f"Upgraded {len(ste_pals)} in-game palettes to 12-bit STE (+ Track 6 ESTORICA twilight)")

    # --- 16. Fast 68000 polygon rasterizer (add.w/addx.w edge-walk + unrolled span fill) ---
    patch_abs_branch(
        text, relocs, 0x10F5C,
        bytes.fromhex("24790001eaca"),
        JMP_L, sym("pd_fast_poly"),
        "Fast 68000 polygon rasterizer (pd_fast_poly)",
    )

    # --- 17. Persistent lean/bank target in Direct Mouse mode ($088d8) ---
    patch_abs_branch(
        text, relocs, 0x088D8,
        bytes.fromhex("3d40016a3d41016e3d42016c"),
        JSR_L, sym("pd_set_angles"),
        "Hold persistent ship lean/bank in Direct Mouse mode",
    )

    # --- 18. Stage 2: Fix $568c frame-rate-dependent AI swerve/collision bug ---
    patch_abs_branch(
        text, relocs, 0x0568C,
        bytes.fromhex("48e7fff820790001eaba"),
        JMP_L, sym("pd_ai_568c"),
        "AI $568c render-only bypass -> $5b5e",
    )
    patch_abs_branch(
        text, relocs, 0x05B5E,
        bytes.fromhex("302d00204a6e00a8"),
        JMP_L, sym("pd_ai_5b5e"),
        "AI $5b5e physics-only early return",
    )

    # --- 19. Stage 3: Triple-buffering + STE Blitter masked sprite accelerator ---
    patch_abs_branch(
        text, relocs, 0x070EA,
        bytes.fromhex("4eb90000fbe861000158"),
        JSR_L, sym("pd_race_scr3_init"),
        "Copy initial cockpit screen into 3rd buffer (pd_scr3)",
    )
    patch_abs_branch(
        text, relocs, 0x095BA,
        bytes.fromhex("4a6e01ba663a"),
        JMP_L, sym("pd_tb_flip"),
        "Lock-free triple-buffer screen flip (live 3D only)",
    )
    patch_abs_branch(
        text, relocs, 0x0402A,
        bytes.fromhex("2f0e4dfac1863d7cffff04062c5f4e75"),
        JMP_L, sym("pd_tb_vbl"),
        "Triple-buffer _vblqueue latch (replaces $0402a, 68000/68030 safe)",
    )
    patch_abs_branch(
        text, relocs, 0x0A70C,
        bytes.fromhex("2f2e034c2d790001ea92034c610000142d790001ea96034c610000082d5f034c4e75"),
        JMP_L, sym("pd_hud_scr3"),
        "Mirror dual-buffer HUD updates ($0a70c) to pd_scr3",
    )

    # --- 20. Stage 4: Mute YM2149 engine buzz while MIX Amiga turbine is active ---
    patch_abs_branch(
        text, relocs, 0x08884,
        bytes.fromhex("48e7e0e03f3c0086"),
        JMP_L, sym("pd_ym_engine_gate"),
        "Mute YM2149 engine in MIX mode (2-ch DMA turbine active)",
    )
    for xb_off in (0x043FE, 0x046DE):
        patch_abs_branch(
            text, relocs, xb_off,
            bytes.fromhex("3f3c00003f3c001f4e4e"),
            JSR_L, sym("pd_xbtimer0_gate"),
            f"Guard Timer-A Xbtimer(0) from clobbering MIX ISR at 0x{xb_off:05x}",
        )

    # Check none of the new reloc offsets collide with existing ones
    pad_len = PAYLOAD_ORG - ORIG_TLEN
    new_text = bytes(text) + (b"\x00" * pad_len) + payload
    if len(new_text) % 2 != 0:
        new_text += b"\x00"
    new_reloc = encode_reloc(relocs)
    # Sanity round-trip
    assert decode_reloc(new_reloc) == sorted(set(relocs))
    new_hdr = struct.pack(">HLLLL", magic, len(new_text), dlen, blen, slen) + hdr_tail
    return new_hdr + new_text + new_reloc


def cmd_build() -> None:
    prg = build_prg()
    if BUILD_GAME.exists():
        shutil.rmtree(BUILD_GAME)
    (BUILD_GAME / "AUTO").mkdir(parents=True, exist_ok=True)
    shutil.copytree(ORIG_DIR / "AWK", BUILD_GAME / "AWK")
    # Build STE / Amiga enhanced assets (12-bit palettes, LoadScrn32 P1.PCC, STE.DAT, C6.TRK)
    subprocess.run([sys.executable, str(ROOT / "tools" / "build_amiga_assets.py"), str(BUILD_GAME / "AWK")], check=True)
    out_prg = BUILD_GAME / "AUTO" / "ACTARUS.PRG"
    out_prg.write_bytes(prg)
    shutil.copy2(out_prg, BUILD_GAME / "AWK" / "ACTARUS.PRG")
    print(f"Built {out_prg} ({len(prg)} bytes, payload +{len(prg) - ORIG_PRG.stat().st_size} bytes)")


def cmd_verify() -> None:
    raw = ORIG_PRG.read_bytes()
    md5 = hashlib.md5(raw).hexdigest()
    assert md5 == ORIG_PRG_MD5, f"Original MD5 mismatch: {md5}"
    prg = build_prg()
    print(f"Verified OK: original MD5={md5}, patched size={len(prg)} bytes")


if __name__ == "__main__":
    action = sys.argv[1] if len(sys.argv) > 1 else "build"
    if action == "build":
        cmd_build()
    elif action == "verify":
        cmd_verify()
    else:
        raise SystemExit(f"Usage: {sys.argv[0]} [build|verify]")
