#!/usr/bin/env python3
"""Build patched OPSTEAL.PRG from build/base/DELPHINE.PRG + patches/ste_patch.s."""

import struct
import subprocess
from pathlib import Path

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
    root = Path(__file__).resolve().parent.parent
    base_prg = root / "build/base/DELPHINE.PRG"
    patch_s = root / "patches/ste_patch.s"
    patch_bin = root / "build/ste_patch.bin"
    out_prg = root / "build/hd/OPSTEAL/OPSTEAL.PRG"
    out_prg.parent.mkdir(parents=True, exist_ok=True)

    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-I", str(root / "build"), "-o", str(patch_bin), str(patch_s)],
        check=True,
    )
    patch_data = patch_bin.read_bytes()
    if len(patch_data) & 1:
        patch_data += b"\x00"

    raw = base_prg.read_bytes()
    magic, tlen, dlen, blen, slen, flags = struct.unpack_from(">HIIIIII", raw, 0)[:6]
    assert tlen == PATCH_BASE, f"Unexpected TEXT size {tlen:#x}"

    text_sec = bytearray(raw[28 : 28 + tlen])
    data_sec = raw[28 + tlen : 28 + tlen + dlen]
    relocs = decode_relocs(raw[28 + tlen + dlen + slen :])

    # Milestone 1: Remove unused AES/VDI calls (and hook vq_mouse via Line-A below)
    text_sec[0x00FE2 : 0x00FE6] = bytes.fromhex("60000070")
    text_sec[0x01096 : 0x0109A] = bytes.fromhex("a00a4e71")
    text_sec[0x010E4 : 0x010E8] = bytes.fromhex("4e714e71")

    # Milestone 3: Hook initSound, playSong, stopSong, fadeSong, exitSound, playSample
    def hook_jsr(off: int, target_off: int, nops: int = 0) -> None:
        code = struct.pack(">HI", 0x4EB9, PATCH_BASE + target_off) + b"\x4e\x71" * nops
        text_sec[off : off + len(code)] = code
        relocs.append(off + 2)

    def hook_jmp(off: int, target_off: int) -> None:
        code = struct.pack(">HI", 0x4EF9, PATCH_BASE + target_off)
        text_sec[off : off + len(code)] = code
        relocs.append(off + 2)

    hook_jsr(0x05F80, 0x00, nops=1)  # replaces jsr $b4(a5); jsr $30(a5) (8 bytes)
    hook_jsr(0x0489A, 0x20, nops=0)  # replaces move.w #1,-$28c(a4) (6 bytes) -> ste_load_insts
    hook_jmp(0x0453A, 0x04)          # playSong
    hook_jmp(0x045A2, 0x0C)          # fadeOutSong -> ste_fade_song
    hook_jmp(0x045B8, 0x08)          # stopSong    -> ste_stop_song
    text_sec[0x045F2 : 0x045F4] = b"\x4e\x75"  # rts (per-frame fade poll handled in VBL)
    patch_bytes(
        text_sec,
        0x0DDFE,
        bytes.fromhex("302efffa6700d5ec"),
        struct.pack(">HI", 0x4EF9, PATCH_BASE + 0x4A) + b"\x4e\x71",
    )
    relocs.append(0x0DE00)
    # Hook both-mouse-buttons system menu (0x0099F4: pea -$70b2(a4); jsr $34e(a5); adda.w #$c,a7)
    patch_bytes(
        text_sec,
        0x099F4,
        bytes.fromhex("486c8f4e4ead034edefc000c"),
        struct.pack(">HI", 0x4EB9, PATCH_BASE + 0x4E) + bytes.fromhex("508f4e714e71"),
    )
    relocs.append(0x099F6)
    hook_jmp(0x08626, 0x14)          # playSample
    hook_jmp(0x03268, 0x2E)          # vq_mouse -> ste_vq_mouse (Line-A)
    hook_jmp(0x031F0, 0x32)          # vsc_form -> ste_vsc_form (Line-A $a00b)
    hook_jmp(0x03220, 0x36)          # v_show_c -> ste_v_show_c (Line-A $a009)
    hook_jmp(0x03248, 0x3A)          # v_hide_c -> ste_v_hide_c (Line-A $a00a)
    # Allow SFX on all channels and while music is playing (NOP out ST YM2149 gates)
    patch_bytes(text_sec, 0x0DA5E, bytes.fromhex("6600008e"), bytes.fromhex("4e714e71"))
    patch_bytes(text_sec, 0x0DAA8, bytes.fromhex("66000032"), bytes.fromhex("4e714e71"))
    # Hook exit at 0x01f4c (appl_exit) -> ste_exit_sound
    text_sec[0x01F4C : 0x01F52] = struct.pack(">HI", 0x4EF9, PATCH_BASE + 0x10)
    relocs.append(0x01F4C + 2)

    # Milestone 5: STe Blitter 32KB screen copy, rect background restore, & 4096-color 16-step smooth fades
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

    new_tlen = tlen + len(patch_data)
    new_hdr = struct.pack(">HIIIIII", magic, new_tlen, dlen, blen, slen, flags, 0)
    # Preserve exact 28-byte header fields 18..28 from base_prg
    hdr_buf = bytearray(raw[:28])
    struct.pack_into(">I", hdr_buf, 2, new_tlen)

    out_bytes = bytes(hdr_buf) + bytes(text_sec) + patch_data + data_sec + encode_relocs(relocs)
    out_prg.write_bytes(out_bytes)
    print(f"Wrote {out_prg} ({len(out_bytes)} bytes, TEXT={new_tlen:#x}, patch={len(patch_data)}B)")


if __name__ == "__main__":
    main()
