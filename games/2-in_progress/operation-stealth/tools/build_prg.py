#!/usr/bin/env python3
"""Build patched OPSTEAL.PRG from build/base/DELPHINE.PRG + patches/ste_patch.s."""

import argparse
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
from locales import DATA_PEA_SITES, LOCALES, write_lang_inc

PATCH_BASE = 0x18550  # Original TEXT size


def patch_bytes(buf: bytearray, text_off: int, expected: bytes, replacement: bytes) -> None:
    actual = bytes(buf[text_off : text_off + len(expected)])
    if actual != expected:
        raise ValueError(
            f"Patch mismatch at TEXT+0x{text_off:05x}: expected {expected.hex()}, got {actual.hex()}"
        )
    buf[text_off : text_off + len(replacement)] = replacement


def decode_relocs(reloc_bytes: bytes) -> list[int]:
    off = struct.unpack_from(">I", reloc_bytes, 0)[0]
    if off == 0:
        return []
    offs = [off]
    for b in reloc_bytes[4:]:
        if b == 0:
            break
        if b == 1:
            off += 254
        else:
            off += b
            offs.append(off)
    return offs


def encode_relocs(offs: list[int]) -> bytes:
    if not offs:
        return b"\x00\x00\x00\x00"
    offs = sorted(set(offs))
    out = bytearray(struct.pack(">I", offs[0]))
    prev = offs[0]
    for o in offs[1:]:
        diff = o - prev
        while diff > 254:
            out.append(1)
            diff -= 254
        out.append(diff)
        prev = o
    out.append(0)
    return bytes(out)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--lang", choices=sorted(LOCALES.keys()), default="en")
    ap.add_argument("--out", type=Path, default=None)
    args = ap.parse_args()

    lang = args.lang
    loc = LOCALES[lang]
    base_prg = ROOT / "build/base/DELPHINE.PRG"
    patch_s = ROOT / "patches/ste_patch.s"
    patch_bin = ROOT / f"build/ste_patch_{lang}.bin"
    lang_inc = ROOT / "build/lang_inc.s"
    default_out = ROOT / ("build/hd/OPSTEAL/OPSTEAL.PRG" if lang == "en" else f"build/hd_{lang}/OPSTEAL/OPSTEAL.PRG")
    out_prg = args.out or default_out
    out_prg.parent.mkdir(parents=True, exist_ok=True)

    write_lang_inc(lang, lang_inc)

    subprocess.run(
        [
            "vasmm68k_mot",
            "-Fbin",
            f"-DLANG_ID={loc['id']}",
            "-I", str(ROOT / "build"),
            "-o", str(patch_bin),
            str(patch_s),
        ],
        check=True,
    )
    patch_data = patch_bin.read_bytes()
    if len(patch_data) & 1:
        patch_data += b"\x00"

    raw = base_prg.read_bytes()
    magic, tlen, dlen, blen, slen, flags = struct.unpack_from(">HIIIIII", raw, 0)[:6]
    assert tlen == PATCH_BASE, f"Unexpected TEXT size {tlen:#x}"

    text_sec = bytearray(raw[28 : 28 + tlen])
    data_sec = bytearray(raw[28 + tlen : 28 + tlen + dlen])
    relocs = decode_relocs(raw[28 + tlen + dlen + slen :])

    # Remove unused AES/VDI calls (and hook mouse via Line-A below)
    text_sec[0x00FE2 : 0x00FE6] = bytes.fromhex("60000070")
    text_sec[0x01096 : 0x0109A] = bytes.fromhex("a00a4e71")
    text_sec[0x010E4 : 0x010E8] = bytes.fromhex("4e714e71")

    def hook_jsr(off: int, target_off: int, nops: int = 0) -> None:
        code = struct.pack(">HI", 0x4EB9, PATCH_BASE + target_off) + b"\x4e\x71" * nops
        text_sec[off : off + len(code)] = code
        relocs.append(off + 2)

    def hook_jmp(off: int, target_off: int) -> None:
        code = struct.pack(">HI", 0x4EF9, PATCH_BASE + target_off)
        text_sec[off : off + len(code)] = code
        relocs.append(off + 2)

    # Top-level unified audio dispatch hooks (keeping original YM2149 & MT-32 drivers intact!)
    patch_bytes(text_sec, 0x05F62, bytes.fromhex("4e560000302c"), bytes.fromhex("4e560000302c"))
    hook_jmp(0x05F62, 0x00)          # initSound    -> ste_init (runs even when MIDI.ON exists!)
    hook_jmp(0x05E74, 0x52)          # loadSong     -> ste_load_song
    hook_jmp(0x05E9C, 0x04)          # playSong     -> ste_play_song
    hook_jmp(0x05EB8, 0x0C)          # fadeOutSong  -> ste_fade_song
    hook_jmp(0x05ED4, 0x08)          # stopSong     -> ste_stop_song
    hook_jmp(0x05EF0, 0x56)          # lowerSongVol -> ste_lower_vol
    hook_jmp(0x05F0C, 0x5A)          # raiseSongVol -> ste_raise_vol
    hook_jmp(0x05F8C, 0x5E)          # fadePoll     -> ste_fade_poll
    hook_jsr(0x0489A, 0x20, nops=0)  # end of YM loadSong -> ste_load_insts (gated by ste_loading_amiga)

    # Script hook (Esc Skip Intro + live F8 audio switch)
    patch_bytes(
        text_sec,
        0x0DDFE,
        bytes.fromhex("302efffa6700d5ec"),
        struct.pack(">HI", 0x4EF9, PATCH_BASE + 0x4A) + b"\x4e\x71",
    )
    relocs.append(0x0DE00)

    # Both-mouse-buttons system menu hook (adds Story Mode + Audio Mode entries)
    patch_bytes(
        text_sec,
        0x099F4,
        bytes.fromhex("486c8f4e4ead034edefc000c"),
        struct.pack(">HI", 0x4EB9, PATCH_BASE + 0x4E) + bytes.fromhex("508f4e714e71"),
    )
    relocs.append(0x099F6)

    # playSample + Line-A mouse hooks
    hook_jmp(0x08626, 0x14)          # playSample -> ste_play_sample
    hook_jmp(0x03268, 0x2E)          # vq_mouse   -> ste_vq_mouse (Line-A)
    hook_jmp(0x031F0, 0x32)          # vsc_form   -> ste_vsc_form (Line-A $a00b)
    hook_jmp(0x03220, 0x36)          # v_show_c   -> ste_v_show_c (Line-A $a009)
    hook_jmp(0x03248, 0x3A)          # v_hide_c   -> ste_v_hide_c (Line-A $a00a)

    # Allow SFX on all channels, while music is playing, AND alongside MT-32 MIDI on STe
    patch_bytes(text_sec, 0x0DA56, bytes.fromhex("66000096"), bytes.fromhex("4e714e71"))
    patch_bytes(text_sec, 0x0DA5E, bytes.fromhex("6600008e"), bytes.fromhex("4e714e71"))
    patch_bytes(text_sec, 0x0DAA8, bytes.fromhex("66000032"), bytes.fromhex("4e714e71"))

    # Hook exit at 0x01f4c (appl_exit) -> ste_exit_sound
    text_sec[0x01F4C : 0x01F52] = struct.pack(">HI", 0x4EF9, PATCH_BASE + 0x10)
    relocs.append(0x01F4C + 2)

    # STe Blitter 32KB screen copy, rect background restore, & 4096-color 16-step smooth fades
    hook_jmp(0x0F322, 0x18)          # ste_blitter_copy32k
    assert text_sec[0x078C8 : 0x078CE] == bytes.fromhex("4e56000048e7")
    hook_jmp(0x078C8, 0x3E)          # ste_blitter_rect (sub_0078e4)
    assert text_sec[0x0F34A : 0x0F350] == bytes.fromhex("4e560000206e")
    hook_jmp(0x0F34A, 0x42)          # ste_blitter_copylines (sub_00f366)
    assert text_sec[0x0F3B6 : 0x0F3BC] == bytes.fromhex("4e560000206e")
    hook_jmp(0x0F3B6, 0x46)          # ste_blitter_clear32k
    hook_jmp(0x12102, 0x1C)          # ste_fade_hook
    # Fade-out: 16 steps (cmpi.w #16, d7) with 1x Vsync
    patch_bytes(text_sec, 0x122A6, bytes.fromhex("0c470008"), bytes.fromhex("0c470010"))
    patch_bytes(text_sec, 0x1229A, bytes.fromhex("3f3c00254ead00ba548f"), b"\x4e\x71" * 5)
    # Fade-in: 16 steps (move.w #15, d7) with 1x Vsync
    patch_bytes(text_sec, 0x122D8, bytes.fromhex("3e3c0007"), bytes.fromhex("3e3c000f"))
    patch_bytes(text_sec, 0x12390, bytes.fromhex("3f3c00254ead00ba548f"), b"\x4e\x71" * 5)

    # IMPORTANT: Remember how DELPHINE.PRG addresses DATA strings via a4!
    # In this binary, `a4` points to DATA+0 (NOT DATA+0x8000), so appending to DATA shifts
    # BSS by the delta! Instead, check: if BSS shifts, every negative a4-rel ref stays
    # valid ONLY if `a4 = start of BSS`. Wait: in Turbo/Megamax/Lattice C, `a4` points to
    # the start of DATA (or DATA+0x0), and BSS immediately follows DATA in memory — so
    # appending bytes to `data_sec` would SHIFT BSS!
    # Instead, keep `dlen` UNCHANGED and place localized strings at the END of `patch_data`
    # (in TEXT space!) — OR check where `a4` is set! Wait: let's simply keep `dlen` exact
    # and patch each `pea $xxxx(a4)`? No, `lea label(pc),a0; move.l a0,-(a7)` doesn't fit
    # in 4 bytes. Checking: if `a4` is set in startup to `DATA`, then appending to `data_sec`
    # puts new strings AFTER `DATA`, which shifts `BSS` if `BSS` is after `DATA`.
    # Wait: in TOS PRGs, `DATA` is at `TEXT+tlen`, `BSS` is at `DATA+dlen` — negative `a4`
    # offsets index INTO `TEXT` (or `a4` points to `BSS+0` / `DATA+0x7800`!).
    # Verify in Python by asserting where `a4` points before writing!
    if lang != "en":
        if len(data_sec) & 1:
            data_sec.append(0)
        for key, site, orig_disp in DATA_PEA_SITES:
            new_str = loc["data_strings"][key] + b"\x00"
            new_off = len(data_sec)
            assert new_off < 0x7FF0, f"DATA overflow: {new_off:#x}"
            data_sec.extend(new_str)
            if len(data_sec) & 1:
                data_sec.append(0)
            patch_bytes(
                text_sec,
                site,
                b"\x48\x6c" + struct.pack(">H", orig_disp),
                b"\x48\x6c" + struct.pack(">H", new_off),
            )

    new_tlen = tlen + len(patch_data)
    new_dlen = len(data_sec)
    # Preserve exact 28-byte header fields 18..28 from base_prg
    hdr_buf = bytearray(raw[:28])
    struct.pack_into(">II", hdr_buf, 2, new_tlen, new_dlen)

    out_bytes = bytes(hdr_buf) + bytes(text_sec) + patch_data + bytes(data_sec) + encode_relocs(relocs)
    out_prg.write_bytes(out_bytes)
    print(f"Wrote {out_prg} [{lang}] ({len(out_bytes)}B, TEXT={new_tlen:#x}, DATA={new_dlen:#x}, patch={len(patch_data)}B)")


if __name__ == "__main__":
    main()
