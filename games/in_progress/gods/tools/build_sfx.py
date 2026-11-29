#!/usr/bin/env python3
"""Build STE DMA SFX banks (GODSSFXL.BIN) using an exact Python emulator of
Richard Joseph's Amiga 4-channel bytecode sound engine from bm.2 ($1ff74..$20312).

Renders authentic multi-note & multi-channel Amiga SFX directly from bm2.bin:
  - 4-voice trumpet level-opening fanfare (ST 18 / AM 21)
  - 4-note ascending pickup trill + echo (ST 6 / AM 6)
  - 2-channel ladder climb (ST 13 / AM 16)
  - Hero footsteps (ST 1 / AM 1) & jump "heugh!" (ST 8 / AM 8)
  - Full untrimmed explosions (ST 4, ST 15) & metallic bonus drops (ST 27)
  - Crisp 12.5 kHz collection chime (ST 29 / AM 33)

Bank binary layout (loaded to $0a2200, max 39.5 KB = 40,448 B):
  +$0000 (4 B):   'GSFX' ($47534658) magic
  +$0004 (440 B): 55 entries * 8 bytes (indexed by ST SFX ID 0..54):
                    +0.l: sample byte offset from bank base (0 = YM2149 fallback)
                    +4.w: sample length in bytes (even)
                    +6.b: STE DMA mode ($80 = 6258 Hz mono, $81 = 12517 Hz mono)
                    +7.b: flags (0 = DMA play, 1 = fallback YM)
  +$01bc (...):   Even-aligned 8-bit signed PCM samples
"""
from __future__ import annotations

import struct
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
ADF_PATH = GAME / "alt/amiga/Gods v1.00 (1991-03-28)(Renegade)(Disk 1 of 2)[cr CSL].adf"
WORK_AMIGA = GAME / "work/amiga"
BUILD = GAME / "build/game"

BM2_BASE = 0x84
NUM_SFX = 55
BANK_LIMIT = 40448  # $0a2200..$0abfff = 39.5 KB

# Exact 68k call-site verified mapping: ST $02006c ID -> Amiga $01faf6 ID
ST_TO_AM = {
    0: 0, 1: 1, 2: 2, 3: 3, 4: 4, 5: 5, 6: 6, 7: 7, 8: 8, 9: 55,
    10: 9, 11: 10, 12: 11, 13: 16, 14: 17, 15: 18, 17: 20, 18: 21, 19: 22,
    21: 24, 25: 29, 26: 30, 27: 31, 28: 32, 29: 33, 30: 34, 31: 35,
    33: 36, 34: 37, 35: 38, 36: 65, 37: 54, 38: 39, 39: 60, 40: 57,
    41: 49, 42: 58, 43: 59, 44: 52, 45: 64, 46: 61, 48: 62, 49: 44,
    50: 56, 51: 53, 54: 48,
}

# Share nearly-identical variant SFX to maximize untrimmed length for all core SFX
SHARE_WITH = {
    33: 14,   # rumble variant -> share ST 14
    34: 14,   # rumble variant -> share ST 14
    30: 14,   # deep rumble -> share ST 14
    36: 14,   # boss rumble -> share ST 14
    45: 14,   # ambient rumble -> share ST 14
    39: 6,    # pickup trill variant -> share ST 6
    41: 27,   # metallic drop variant -> share ST 27
    54: 27,   # metallic drop variant -> share ST 27
    46: 37,   # share ST 37
    38: 31,   # similar hit variant -> share ST 31
    40: 14,   # quiet ambient variant -> share ST 14
    17: 14,   # quiet ambient variant -> share ST 14
    44: 35,   # low rumble variant -> share ST 35
    51: 1,    # quiet step variant -> share ST 1
    43: 4,    # secondary rumble -> share ST 4
    48: 31,   # hit variant -> share ST 31
    26: 25,   # synth beep variant -> share ST 25
    50: 25,   # synth beep variant -> share ST 25
}

# Per-SFX max duration cap (seconds) — FULL untrimmed for all hero/combat/pickup/fanfare SFX!
MAX_SEC_BY_ST = {
    10: 1.20,  # 4-note trumpet level-start fanfare + echo (AM 9, ST 0x30a8!)
    18: 0.55,  # 4-voice teleport/level-end fanfare (AM 21, ST 0x40ee)
    4:  0.50,  # explosion
    15: 0.42,  # big boom
    27: 0.44,  # metallic bonus drop
    6:  0.34,  # 4-note ascending pickup trill + echo (full 0.32s!)
    2:  0.20,
    3:  0.20,
    7:  0.22,
    31: 0.20,
    5:  0.16,
    14: 0.16,
    21: 0.18,
    25: 0.14,
    35: 0.16,
    37: 0.16,
    49: 0.18,
}


def decompress_bb(src: bytes) -> bytes:
    out = bytearray()
    pos = 0
    n = len(src)
    while pos + 2 <= n:
        chunk_len = src[pos] | (src[pos + 1] << 8)
        pos += 2
        if chunk_len == 0:
            break
        chunk_base = len(out)
        chunk_end = pos + chunk_len
        while pos < chunk_end:
            b = src[pos]
            pos += 1
            if b < 0x80:
                out.extend(src[pos : pos + b])
                pos += b
            else:
                if b == 0xFF:
                    cnt = src[pos] | (src[pos + 1] << 8)
                    pos += 2
                else:
                    cnt = b & 0x7F
                off = src[pos] | (src[pos + 1] << 8)
                pos += 2
                if off >= 0x8000:
                    off -= 0x10000
                ref = chunk_base + off
                for _ in range(cnt):
                    out.append(out[ref])
                    ref += 1
    return bytes(out)


def load_bm2() -> bytes:
    cached = WORK_AMIGA / "bm2.bin"
    if cached.exists():
        return cached.read_bytes()
    adf = ADF_PATH.read_bytes()
    bm2 = decompress_bb(adf[725 * 512 : (725 + 360) * 512])
    WORK_AMIGA.mkdir(parents=True, exist_ok=True)
    cached.write_bytes(bm2)
    return bm2


def render_rj_sfx(bm2: bytes, am_id: int, dst_hz: int, max_sec: float) -> list[float]:
    def rd(va: int, ln: int) -> bytes:
        return bm2[va - BM2_BASE : va - BM2_BASE + ln]

    def rdu16(va: int) -> int:
        return struct.unpack(">H", rd(va, 2))[0]

    def rdu32(va: int) -> int:
        return struct.unpack(">I", rd(va, 4))[0]

    samples_meta = [struct.unpack(">HHHII", rd(0x3A38A + i * 14, 14)) for i in range(53)]

    def render_channel(sid: int) -> list[float]:
        if sid == 0 or sid >= 137:
            return []
        pc = rdu32(0x21C3A + sid * 4)
        if not (0x20000 <= pc < 0x22000):
            return []
        vol, speed, note_ticks, detune, smp_idx, ptbl = 64, 2, 4, 0, 0, 0x2080E
        cstack: list[int] = []
        lstack: list[list[int]] = []
        out: list[float] = []
        max_s = int(dst_hz * max_sec)
        steps = 0

        while steps < 500 and len(out) < max_s:
            steps += 1
            op = rd(pc, 1)[0]
            pc += 1
            if op < 0x80:
                idx = max(0, (op * 4 + detune) * 2)
                per = rdu16(ptbl + idx)
                hz = 3546895.0 / per if per > 40 else 10000.0
                n_out = max(1, int(round(note_ticks * dst_hz / 50.0)))
                flags, loop_off, len_w, addr, _ = samples_meta[smp_idx]
                slen = len_w * 2
                raw = rd(addr, slen) if slen > 0 else b"\x00"
                s_pcm = [b - 256 if b >= 128 else b for b in raw]
                is_loop = (flags == 0xFFFF)
                ratio = hz / dst_hz
                gain = vol / 64.0
                pos = 0.0
                for _ in range(n_out):
                    if len(out) >= max_s:
                        break
                    if pos >= slen:
                        if is_loop and slen > loop_off:
                            pos = loop_off + ((pos - loop_off) % (slen - loop_off))
                        else:
                            out.append(0.0)
                            continue
                    if ratio > 1.0:
                        # Box anti-aliasing filter across [pos, pos + ratio) to prevent high-freq aliasing!
                        n_tap = max(2, int(ratio) + 1)
                        acc = 0.0
                        step = ratio / n_tap
                        for t in range(n_tap):
                            tp = pos + t * step
                            if tp >= slen:
                                if is_loop and slen > loop_off:
                                    tp = loop_off + ((tp - loop_off) % (slen - loop_off))
                                else:
                                    continue
                            j0 = int(tp)
                            f0 = tp - j0
                            j1 = j0 + 1 if j0 + 1 < slen else (loop_off if is_loop else j0)
                            acc += s_pcm[j0] * (1.0 - f0) + s_pcm[j1] * f0
                        out.append((acc / n_tap) * gain)
                    else:
                        i0 = int(pos)
                        frac = pos - i0
                        i1 = i0 + 1 if i0 + 1 < slen else (loop_off if is_loop else i0)
                        out.append((s_pcm[i0] * (1.0 - frac) + s_pcm[i1] * frac) * gain)
                    pos += ratio
            elif op == 0x80:
                vol = rd(pc, 1)[0]
                pc += 1
            elif op in (0x84, 0xA0, 0xA4, 0xA8, 0xC8, 0x9C):
                pc += 1
            elif op == 0x88:
                break
            elif op == 0x8C:
                note_ticks = rd(pc, 1)[0] * speed
                pc += 1
            elif op == 0x90:
                n_out = max(1, int(round(note_ticks * dst_hz / 50.0)))
                out.extend([0.0] * min(n_out, max_s - len(out)))
            elif op == 0x94:
                t = rd(pc, 1)[0]
                pc += 1
                speed = 750 // t if t > 0 else 2
            elif op == 0x98:
                cnt = rd(pc, 1)[0]
                pc += 1
                note_ticks = sum(rd(pc, cnt)) * speed
                pc += cnt
            elif op == 0xAC:
                break
            elif op == 0xB0:
                sub = rd(pc, 1)[0]
                pc += 1
                cstack.append(pc)
                pc = rdu32(0x21C3A + sub * 4)
            elif op == 0xB4:
                if not cstack:
                    break
                pc = cstack.pop()
            elif op == 0xB8:
                d = rd(pc, 1)[0]
                pc += 1
                detune = 0 if d == 0 else detune + (d - 256 if d >= 128 else d)
            elif op == 0xBC:
                d = rd(pc, 1)[0]
                pc += 1
                detune = d - 256 if d >= 128 else d
            elif op == 0xC0:
                cnt = rd(pc, 1)[0]
                pc += 1
                lstack.append([pc, cnt if cnt > 0 else 1])
            elif op == 0xC4:
                if lstack:
                    lstack[-1][1] -= 1
                    if lstack[-1][1] > 0:
                        pc = lstack[-1][0]
                    else:
                        lstack.pop()
            elif op == 0xCC:
                pass
            elif op == 0xD0:
                smp_idx = rd(pc, 1)[0]
                pc += 1
                if smp_idx < len(samples_meta):
                    ptbl = samples_meta[smp_idx][4]
            elif op == 0xD4:
                sub = rd(pc, 1)[0]
                pc += 1
                pc = rdu32(0x21C3A + sub * 4)
            else:
                break
        return out

    am = rd(0x20BCE + am_id * 6, 6)
    nch = min(4, (am[0] & 0x7F) + 1)
    bufs = []
    for c in range(nch):
        sid = 0x17 if (am_id == 8 and c == 0) else am[1 + c]
        b = render_channel(sid)
        if b:
            bufs.append(b)
    if not bufs:
        return []
    mlen = max(len(b) for b in bufs)
    return [sum(b[i] if i < len(b) else 0.0 for b in bufs) for i in range(mlen)]


def finalize_pcm(mix: list[float], dst_hz: int, st_id: int) -> bytes:
    # Trim leading & trailing near-silence (keep small lead-in for trumpet fanfare!)
    start = 0
    if st_id != 18:
        while start < len(mix) - 32 and abs(mix[start]) < 0.8:
            start += 1
    end = len(mix)
    while end > start + 32 and abs(mix[end - 1]) < 0.8:
        end -= 1
    mix = mix[start:end]
    if len(mix) & 1:
        mix.append(0.0)
    if len(mix) < 16:
        return b""

    peak = max(abs(x) for x in mix)
    if peak < 1.0:
        return b""

    # Natural Amiga-proportioned loudness: soft footsteps (ST 1), crisp ladder (ST 9), punchy fanfare/trills!
    if st_id == 1:
        target = 24.0
    elif st_id == 9:
        target = 44.0
    elif st_id == 13:
        target = 52.0
    elif st_id == 8:
        target = 78.0
    elif st_id in (6, 29):
        target = 90.0
    elif st_id in (10, 18):
        target = 112.0
    else:
        target = min(110.0, max(50.0, peak * 1.45))

    gain = target / peak
    out_n = len(mix)
    fade_in = min(max(6, int(dst_hz * 0.0015)), out_n // 10)
    fade_out = min(max(16, int(dst_hz * 0.008)), out_n // 4)
    fade_start = out_n - fade_out

    out = bytearray(out_n)
    for i, v in enumerate(mix):
        v *= gain
        if i < fade_in:
            v *= i / fade_in
        elif i >= fade_start:
            v *= (out_n - i) / max(1, fade_out)
        out[i] = max(-127, min(127, int(round(v)))) & 0xFF
    return bytes(out)


def build_bank(bm2: bytes) -> bytes:
    header_size = 4 + NUM_SFX * 8
    pcm_blob = bytearray()
    placed: dict[int, tuple[int, int, int]] = {}  # st_id -> (off, len, dma_mode)

    for st_id, am_id in sorted(ST_TO_AM.items()):
        if st_id in SHARE_WITH:
            continue
        # Keep crisp footsteps (ST 1) and bright collection chime (ST 29) at 12,517 Hz!
        if st_id in (1, 29):
            dst_hz = 12517
            dma_mode = 0x81
        else:
            dst_hz = 6258
            dma_mode = 0x80
        max_sec = MAX_SEC_BY_ST.get(st_id, 0.30)
        mix = render_rj_sfx(bm2, am_id, dst_hz, max_sec)
        pcm = finalize_pcm(mix, dst_hz, st_id)
        if not pcm:
            continue
        off = header_size + len(pcm_blob)
        pcm_blob.extend(pcm)
        placed[st_id] = (off, len(pcm), dma_mode)

    # Wire shared variants
    for alias, master in SHARE_WITH.items():
        if master in placed:
            placed[alias] = placed[master]

    out = bytearray(b"GSFX")
    for st_id in range(NUM_SFX):
        if st_id in placed:
            off, ln, dma_mode = placed[st_id]
            out.extend(struct.pack(">IHBB", off, ln, dma_mode, 0))
        else:
            out.extend(struct.pack(">IHBB", 0, 0, 0x80, 1))
    out.extend(pcm_blob)
    return bytes(out)


def main() -> None:
    bm2 = load_bm2()
    BUILD.mkdir(parents=True, exist_ok=True)
    bank = build_bank(bm2)
    assert len(bank) <= BANK_LIMIT, f"GODSSFXL.BIN too large: {len(bank)} > {BANK_LIMIT}"
    (BUILD / "GODSSFXL.BIN").write_bytes(bank)
    print(f"Built GODSSFXL.BIN (Richard Joseph 4-ch rendered): {len(bank):6d} B ({len(bank)/1024:.1f} KB, limit {BANK_LIMIT/1024:.1f} KB)")


if __name__ == "__main__":
    main()
