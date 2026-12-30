#!/usr/bin/env python3
"""Build SB2SFX.BIN by packing the COMPLETE original Amiga Speedball 2 sound bank
(amtunenew.bin.unp + SFX table + Paula period step tables + presets + ST->AM map).

This gives the STe 4-channel 68000 bytecode engine ALL 43 original Amiga samples,
ALL 78 original channel scripts, ALL 56 Amiga SFX IDs, and ALL 3 Paula period
tables (precomputed as 8.8 fixed-point phase increments for 12,517 Hz STe DMA).

SB2SFX.BIN layout (loaded at $0ba000, max 114,688 B -> $0ba000..$0d5fff):
  +$00: magic 'SB2S' ($53423253)
  +$04: sfx_count (u16 = 56)
  +$06: default_mode (u8 = $81 = 12,517 Hz mono)
  +$07: flags (u8 = 1 = 4-channel bytecode engine)
  +$08: sfx_tab_off.l   (56 x 6 B, exact copy of Amiga $013958)
  +$0c: step_tab_off.l  (3 x 400 x u16 8.8 phase step @ 12,517 Hz)
  +$10: preset_off.l    (23 x 15 B, exact copy of Amiga $013b5a)
  +$14: amt_off.l       (amtunenew.bin.unp[0:0x1a598], 107,928 B)
  +$18: st_map_off.l    (42 x u8 default ST ID -> Amiga ID)
  +$1c: reserved.l      (0)
"""
from __future__ import annotations

import struct
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
AMTUNE = GAME / "work/amiga_cd32/amtunenew.bin.unp"
AM_RAM = GAME / "work/amiga_v100_ram.bin"
AM_ADF_V100 = (
    GAME
    / "alt/amiga/Speedball 2 - Brutal Deluxe v1.00 (1991-01-07)(Image Works)[b uncracked].adf"
)
OUT_BIN = GAME / "build/SPEEDB2/FILES/SB2SFX.BIN"
OUT_ICE = GAME / "build/SPEEDB2/FILES/SB2ICE.BIN"

# Exact Amiga v1.00 overlay slot at amt+$15118:
#   - Loader $0083f0 loads file $1b (ICE CREAM!, $2a22 = 10,786 B) for match play.
#   - Loader $0082b4 loads file $1c (AM 30 fanfare, $379e = 14,238 B) for win screen.
# amtunenew.bin.unp stores file $1c at $15118; SB2ICE.BIN keeps file $1b resident
# alongside it at $0b5000 so both AM 10 ("Ice cream!") and AM 30 work simultaneously.
ICE_ADF_OFF = 0x0D1600
ICE_LEN = 0x2A22
FANFARE_ADF_OFF = 0x0D4200
FANFARE_LEN = 0x379E
ICE_MAGIC = b"ICEC"
MAX_ICE_BYTES = 0x3000  # $0b5000..$0b7fff (strictly below SB2PAT at $0b8000)

PAULA_PAL_CLK = 3546895.0
OUT_RATE = 12517.0
MAX_SFX_BYTES = 0x1BC00  # 113,664 bytes ($0ba000..$0d5bff; $0d5c00..$0d5fff = VOL_LUTS)
AMT_TRIM_END = 0x1A598   # exact end of smp_tab[43] (drops trailing zero padding)
N_AM_SFX = 56
N_ST_SLOTS = 42

# Exact ST ID -> dominant Amiga ID mapping (verified across all 85 S2B call sites).
# Special per-PC overrides (e.g. $00f32c -> AM 43, $00c92c -> AM 53, $00cff8 -> AM 52,
# plus 50/50 AM 10 "Ice Cream!" triggers) are applied inside sb2_ste.s hook_play_sfx.
ST_TO_AM_MAP: list[int] = [
    0,   # ST  0 -> AM  0 (stop SFX ch0..2, keep ch3 crowd!)
    14,  # ST  1 -> AM 14 (verified score 16)
    50,  # ST  2 -> AM 50 (override: $00c92c->53)
    42,  # ST  3 -> AM 42 (crowd roar -> quiet sc63)
    1,   # ST  4 -> AM  1 (big roar -> loud sc64; 6 sites!)
    3,   # ST  5 -> AM  3 (throw/kick)
    5,   # ST  6 -> AM  5 (tackle/catch)
    6,   # ST  7 -> AM  6 (pass/hit)
    8,   # ST  8 -> AM  8 (bounce/hit)
    17,  # ST  9 -> AM 17 (star/bumper)
    32,  # ST 10 -> AM 32 (big hit/slam; +50/50 AM 10 Ice Cream at $00c6e0)
    21,  # ST 11 -> AM 21 (impact/warp)
    34,  # ST 12 -> AM 34 (high hit)
    0,   # ST 13 -> unused
    11,  # ST 14 -> AM 11 (verified AM $00e53c!)
    9,   # ST 15 -> AM  9 (power/bounce)
    12,  # ST 16 -> AM 12 (whistle/kickoff + ch3 sc63 roar)
    2,   # ST 17 -> AM  2 (goal! + ch3 sc63 roar + 50/50 AM 10 Ice Cream)
    11,  # ST 18 -> AM 11 (multiplier/chime)
    20,  # ST 19 -> AM 20 (menu nav click, 20 sites)
    22,  # ST 20 -> AM 22 (menu confirm)
    23,  # ST 21 -> AM 23 (menu cancel)
    25,  # ST 22 -> AM 25 (star/dome ping)
    24,  # ST 23 -> AM 24 (siren/dome)
    28,  # ST 24 -> AM 28 (warp/chime)
    27,  # ST 25 -> AM 27 (pickup/hit)
    33,  # ST 26 -> AM 33 (heavy bounce)
    36,  # ST 27 -> AM 36 (metallic crunch)
    16,  # ST 28 -> AM 16 (electro/shield)
    18,  # ST 29 -> AM 18 (multi-ch fanfare/token)
    31,  # ST 30 -> AM 31 (low synth)
    37,  # ST 31 -> AM 37 (chime)
    0,   # ST 32 -> unused
    29,  # ST 33 -> AM 29 (low thud/hit)
    37,  # ST 34 -> AM 37 (chime)
    0,   # ST 35 -> unused
    28,  # ST 36 -> AM 28 (warp alt)
    0,   # ST 37 -> unused
    37,  # ST 38 -> AM 37 (chime)
    8,   # ST 39 -> AM  8 (screen transition)
    0,   # ST 40 -> unused
    0,   # ST 41 -> unused
]
assert len(ST_TO_AM_MAP) == N_ST_SLOTS


def main() -> None:
    if not AMTUNE.exists() or not AM_RAM.exists():
        raise SystemExit("Missing amtunenew.bin.unp or amiga_v100_ram.bin in work/")
    amt_full = AMTUNE.read_bytes()
    am = AM_RAM.read_bytes()

    sc_tab, smp_tab = struct.unpack(">II", amt_full[:8])
    assert sc_tab == 0x8BC, f"Unexpected sc_tab: 0x{sc_tab:x}"
    assert smp_tab == 0x1A33E, f"Unexpected smp_tab: 0x{smp_tab:x}"
    assert smp_tab + 43 * 14 == AMT_TRIM_END
    amt = amt_full[:AMT_TRIM_END]

    # Exact 56 x 6 B Amiga SFX table ($013958)
    sfx_tab = am[0x13958 : 0x13958 + N_AM_SFX * 6]
    assert len(sfx_tab) == N_AM_SFX * 6

    # Precompute 3 x 400 x u16 8.8 fixed-point phase steps for 12,517 Hz
    step_tab = bytearray()
    for base in (0x14A9A, 0x14AFA, 0x14B5A):
        periods = struct.unpack(">400H", am[base : base + 800])
        for per in periods:
            p = max(124, per)
            step = int(round((PAULA_PAL_CLK / p) / OUT_RATE * 256.0))
            step = max(1, min(0xFFFF, step))
            step_tab.extend(struct.pack(">H", step))
    assert len(step_tab) == 3 * 400 * 2

    # Exact 23 x 15 B Amiga envelope/vibrato presets ($013b5a)
    presets = am[0x13B5A : 0x13B5A + 23 * 15]
    assert len(presets) == 23 * 15

    st_map = bytes(ST_TO_AM_MAP)

    def pad_even(buf: bytearray) -> None:
        if len(buf) & 1:
            buf.append(0)

    body = bytearray()
    sfx_tab_off = 32 + len(body)
    body.extend(sfx_tab)
    pad_even(body)

    step_tab_off = 32 + len(body)
    body.extend(step_tab)
    pad_even(body)

    preset_off = 32 + len(body)
    body.extend(presets)
    pad_even(body)

    st_map_off = 32 + len(body)
    body.extend(st_map)
    pad_even(body)

    amt_off = 32 + len(body)
    body.extend(amt)
    pad_even(body)

    hdr = struct.pack(
        ">4sHBBIIIIII",
        b"SB2S",
        N_AM_SFX,
        0x81,
        1,
        sfx_tab_off,
        step_tab_off,
        preset_off,
        amt_off,
        st_map_off,
        0,
    )
    assert len(hdr) == 32
    blob = hdr + bytes(body)

    print(f"Packed full Amiga sound bank into {OUT_BIN}:")
    print(f"  sfx_tab  (56 x 6 B)  @ +0x{sfx_tab_off:05x} ({len(sfx_tab)} B)")
    print(f"  step_tab (3 x 400 u16) @ +0x{step_tab_off:05x} ({len(step_tab)} B @ 12,517 Hz)")
    print(f"  presets  (23 x 15 B) @ +0x{preset_off:05x} ({len(presets)} B)")
    print(f"  st_map   (42 B)      @ +0x{st_map_off:05x} ({len(st_map)} B)")
    print(f"  amt_data (43 smp, 78 sc) @ +0x{amt_off:05x} ({len(amt)} B)")
    print(f"Total SB2SFX.BIN size: {len(blob):6d} / {MAX_SFX_BYTES} bytes (headroom: {MAX_SFX_BYTES - len(blob):,} B)")
    assert len(blob) <= MAX_SFX_BYTES, f"SB2SFX.BIN exceeds MAX_SFX_BYTES: {len(blob)} > {MAX_SFX_BYTES}"

    OUT_BIN.parent.mkdir(parents=True, exist_ok=True)
    OUT_BIN.write_bytes(blob)

    # Extract & verify the REAL "Ice Cream!" sample (file $1b) from v1.00 ADF
    if not AM_ADF_V100.exists():
        raise SystemExit(f"Missing Amiga v1.00 ADF: {AM_ADF_V100}")
    adf = AM_ADF_V100.read_bytes()
    assert adf[FANFARE_ADF_OFF : FANFARE_ADF_OFF + FANFARE_LEN] == amt[0x15118 : 0x15118 + FANFARE_LEN], (
        "AM 30 fanfare mismatch between v1.00 ADF and amtunenew.bin.unp"
    )
    ice_pcm = adf[ICE_ADF_OFF : ICE_ADF_OFF + ICE_LEN]
    assert len(ice_pcm) == ICE_LEN
    ice_blob = ICE_MAGIC + ice_pcm
    assert len(ice_blob) <= MAX_ICE_BYTES
    OUT_ICE.write_bytes(ice_blob)
    print(f"Packed real Amiga v1.00 'Ice Cream!' sample into {OUT_ICE}:")
    print(f"  source   ADF[0x{ICE_ADF_OFF:06x}:0x{ICE_ADF_OFF + ICE_LEN:06x}] ({ICE_LEN:,} B) + 4 B magic")
    print(f"Total SB2ICE.BIN size: {len(ice_blob):6d} / {MAX_ICE_BYTES} bytes (headroom: {MAX_ICE_BYTES - len(ice_blob):,} B)")


if __name__ == "__main__":
    main()
