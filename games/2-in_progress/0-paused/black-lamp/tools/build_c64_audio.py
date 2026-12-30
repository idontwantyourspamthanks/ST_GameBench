#!/usr/bin/env python3
"""Extract Tim Follin's C64 Black Lamp soundtrack -> FILES/BLC64.BIN ($0e3800..$0e7dff).

Reads alt/c64/black lamp.d64 (never modifies alt/), extracts 'BLACK LAMP+ <PE>'
(Track 17, Sector 0, load $0800), decrunches via a minimal deterministic 6502
emulator until exit to $cb00, and records both Tim Follin tunes from his SID
driver at $e000 ($e017 = 50 Hz play, $e03d = section dispatcher, $e992 = init):
  - Title tune (section $19 -> $e378..$e451)
  - In-game tune (section $01 -> $e0df..$e36f)

Runs an authentic MOS 6581/8580 per-voice ADSR envelope follower while sampling
$d400..$d418 at 50 Hz, quantizes frequencies to a compact 256-entry PAL phase-step
LUT @ 6,258.5 Hz, and encodes compact RLE-wait + delta voice bytecode with optional
1-level phrase compression so the entire bank fits inside 17,920 B ($0e3800..$0e7dff).

Header (32 B, big-endian) at $0e3800:
  +$00  4s  'BLC6'
  +$04  H   version = 1
  +$06  H   n_songs = 2
  +$08  I   waves_addr  (2 x 16 x 256 B = 8,192 B: bank0=25% pulse, bank1=triangle)
  +$0c  I   flut_addr   (256 x 2 B = 512 B: phase step @ 6,258.5 Hz)
  +$10  I   title_addr
  +$14  I   title_loop_addr
  +$18  I   game_addr
  +$1c  I   game_loop_addr

Bytecode stream (interpreted at 50 Hz):
  $00        END (jump to loop_addr)
  $01..$7f   WAIT n frames (after current frame emits)
  $80..$82   SET voice v=(b & 3): next byte = packed vol(0..15) | (wave<<4)
               wave: 0 = pulse (bank 0), 1 = triangle (bank 1), 2 = noise (BLAUD)
               if vol > 0: followed by 1 byte flut_idx (0..255)
  $fd lo hi  LONG WAIT? No: $80..$bf bits!
  Actually exact clean encoding:
    $00             END -> restart from loop_addr
    $01..$7f        WAIT n frames (emit n VBL frames with current voices)
    $80 | (v<<5)    (wait: v=0,1,2 -> prefix $80/$a0/$c0) — simpler & faster in 68k:
    $80..$82        VOICE v=(b-0x80) vol=0 (silent / off)
    $90..$92        VOICE v=(b-0x90) pulse  : next 2 B = vol (0..15), flut_idx (0..255)
    $a0..$a2        VOICE v=(b-0xa0) tri    : next 2 B = vol (0..15), flut_idx (0..255)
    $b0..$b2        VOICE v=(b-0xb0) noise  : next 2 B = vol (0..15), nstep_hi (0..255, step = val<<5)
    $c0..$c2        VOICE v=(b-0xc0) vol_only: next 1 B = vol (1..15) [keeps wave & pitch]
    $ff off_hi off_lo len  CALL phrase at (stream_start + off) for len bytes (1-level)
"""
from __future__ import annotations

import math
import struct
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
D64_PATH = GAME_DIR / "alt" / "c64" / "black lamp.d64"

BLC64_BASE = 0x0E5400
BLC64_MAX = 0x002E00  # 11,776 B ($0e5400..$0e81ff)
SR_LOW = 6258.5
PAL_CLK = 985248.0

# 1541 D64 tracks (35 tracks)
_SPT = [0] + [21] * 17 + [19] * 7 + [18] * 6 + [17] * 5

# MOS 6581/8580 PAL ADSR timing (in 50 Hz frames, tuned for clean musical decay)
# Nominal attack ms: [2, 8, 16, 24, 38, 56, 68, 80, 100, 250, 500, 800, 1000, 3000, 5000, 8000]
# Decay/release = 3x attack
_ADSR_ATT_MS = [2, 8, 16, 24, 38, 56, 68, 80, 100, 250, 500, 800, 1000, 3000, 5000, 8000]
_ADSR_DR_MS = [6, 24, 48, 72, 114, 168, 204, 240, 300, 750, 1500, 2400, 3000, 9000, 15000, 24000]


def clamp_i8(v: float) -> int:
    return max(-127, min(127, int(round(v))))


def _ts_off(t: int, s: int) -> int:
    return (sum(_SPT[1:t]) + s) * 256


def _extract_prg(d64: bytes, ft: int, fs: int) -> bytes:
    out = bytearray()
    ct, cs = ft, fs
    seen = set()
    while ct != 0 and (ct, cs) not in seen:
        seen.add((ct, cs))
        b = d64[_ts_off(ct, cs) : _ts_off(ct, cs) + 256]
        nt, ns = b[0], b[1]
        out.extend(b[2 : ns + 1] if nt == 0 else b[2:256])
        ct, cs = nt, ns
    return bytes(out)


class CPU6502:
    def __init__(self, mem: bytearray):
        self.m = mem
        self.a = self.x = self.y = 0
        self.sp = 0xFF
        self.p = 0x24
        self.pc = 0x0810
        self.sid = bytearray(25)

    def rd(self, a: int) -> int:
        return self.m[a & 0xFFFF]

    def wr(self, a: int, v: int):
        a &= 0xFFFF
        v &= 0xFF
        self.m[a] = v
        if 0xD400 <= a <= 0xD418:
            self.sid[a - 0xD400] = v

    def r16(self, a: int) -> int:
        return self.rd(a) | (self.rd(a + 1) << 8)

    def nz(self, v: int) -> int:
        v &= 0xFF
        self.p = (self.p & 0x7D) | (0x80 if v & 0x80 else 0) | (2 if v == 0 else 0)
        return v

    def push(self, v: int):
        self.wr(0x100 + self.sp, v)
        self.sp = (self.sp - 1) & 0xFF

    def pull(self) -> int:
        self.sp = (self.sp + 1) & 0xFF
        return self.rd(0x100 + self.sp)

    def step(self):
        op = self.rd(self.pc)
        self.pc = (self.pc + 1) & 0xFFFF

        def imm():
            v = self.rd(self.pc)
            self.pc = (self.pc + 1) & 0xFFFF
            return v

        def zp():
            return imm()

        def zpx():
            return (imm() + self.x) & 0xFF

        def zpy():
            return (imm() + self.y) & 0xFF

        def ab():
            a = self.r16(self.pc)
            self.pc = (self.pc + 2) & 0xFFFF
            return a

        def abx():
            return (ab() + self.x) & 0xFFFF

        def aby():
            return (ab() + self.y) & 0xFFFF

        def indy():
            z = imm()
            return ((self.rd(z) | (self.rd((z + 1) & 0xFF) << 8)) + self.y) & 0xFFFF

        def indx():
            z = (imm() + self.x) & 0xFF
            return self.rd(z) | (self.rd((z + 1) & 0xFF) << 8)

        def rel():
            d = imm()
            return (self.pc + (d - 256 if d >= 128 else d)) & 0xFFFF

        def cmp(r, v):
            self.p = (self.p & 0xFE) | (1 if r >= v else 0)
            self.nz(r - v)

        def adc(v):
            c = self.p & 1
            t = self.a + v + c
            ov = (~(self.a ^ v) & (self.a ^ t) & 0x80) != 0
            self.p = (self.p & 0xBE) | (1 if t > 0xFF else 0) | (0x40 if ov else 0)
            self.a = self.nz(t)

        if op == 0x78: self.p |= 4
        elif op == 0x58: self.p &= ~4
        elif op == 0x18: self.p &= ~1
        elif op == 0x38: self.p |= 1
        elif op == 0xD8: self.p &= ~8
        elif op == 0xF8: self.p |= 8
        elif op == 0xEA: pass
        elif op == 0x9A: self.sp = self.x
        elif op == 0xBA: self.x = self.nz(self.sp)
        elif op == 0xAA: self.x = self.nz(self.a)
        elif op == 0xA8: self.y = self.nz(self.a)
        elif op == 0x8A: self.a = self.nz(self.x)
        elif op == 0x98: self.a = self.nz(self.y)
        elif op == 0x48: self.push(self.a)
        elif op == 0x68: self.a = self.nz(self.pull())
        elif op == 0x08: self.push(self.p | 0x30)
        elif op == 0x28: self.p = (self.pull() & 0xEF) | 0x20
        elif op == 0xE8: self.x = self.nz(self.x + 1)
        elif op == 0xC8: self.y = self.nz(self.y + 1)
        elif op == 0xCA: self.x = self.nz(self.x - 1)
        elif op == 0x88: self.y = self.nz(self.y - 1)
        elif op == 0xA9: self.a = self.nz(imm())
        elif op == 0xA5: self.a = self.nz(self.rd(zp()))
        elif op == 0xB5: self.a = self.nz(self.rd(zpx()))
        elif op == 0xAD: self.a = self.nz(self.rd(ab()))
        elif op == 0xBD: self.a = self.nz(self.rd(abx()))
        elif op == 0xB9: self.a = self.nz(self.rd(aby()))
        elif op == 0xA1: self.a = self.nz(self.rd(indx()))
        elif op == 0xB1: self.a = self.nz(self.rd(indy()))
        elif op == 0xA2: self.x = self.nz(imm())
        elif op == 0xA6: self.x = self.nz(self.rd(zp()))
        elif op == 0xB6: self.x = self.nz(self.rd(zpy()))
        elif op == 0xAE: self.x = self.nz(self.rd(ab()))
        elif op == 0xBE: self.x = self.nz(self.rd(aby()))
        elif op == 0xA0: self.y = self.nz(imm())
        elif op == 0xA4: self.y = self.nz(self.rd(zp()))
        elif op == 0xB4: self.y = self.nz(self.rd(zpx()))
        elif op == 0xAC: self.y = self.nz(self.rd(ab()))
        elif op == 0xBC: self.y = self.nz(self.rd(abx()))
        elif op == 0x85: self.wr(zp(), self.a)
        elif op == 0x95: self.wr(zpx(), self.a)
        elif op == 0x8D: self.wr(ab(), self.a)
        elif op == 0x9D: self.wr(abx(), self.a)
        elif op == 0x99: self.wr(aby(), self.a)
        elif op == 0x81: self.wr(indx(), self.a)
        elif op == 0x91: self.wr(indy(), self.a)
        elif op == 0x86: self.wr(zp(), self.x)
        elif op == 0x96: self.wr(zpy(), self.x)
        elif op == 0x8E: self.wr(ab(), self.x)
        elif op == 0x84: self.wr(zp(), self.y)
        elif op == 0x94: self.wr(zpx(), self.y)
        elif op == 0x8C: self.wr(ab(), self.y)
        elif op == 0x29: self.a = self.nz(self.a & imm())
        elif op == 0x25: self.a = self.nz(self.a & self.rd(zp()))
        elif op == 0x35: self.a = self.nz(self.a & self.rd(zpx()))
        elif op == 0x2D: self.a = self.nz(self.a & self.rd(ab()))
        elif op == 0x3D: self.a = self.nz(self.a & self.rd(abx()))
        elif op == 0x39: self.a = self.nz(self.a & self.rd(aby()))
        elif op == 0x31: self.a = self.nz(self.a & self.rd(indy()))
        elif op == 0x09: self.a = self.nz(self.a | imm())
        elif op == 0x05: self.a = self.nz(self.a | self.rd(zp()))
        elif op == 0x15: self.a = self.nz(self.a | self.rd(zpx()))
        elif op == 0x0D: self.a = self.nz(self.a | self.rd(ab()))
        elif op == 0x1D: self.a = self.nz(self.a | self.rd(abx()))
        elif op == 0x19: self.a = self.nz(self.a | self.rd(aby()))
        elif op == 0x11: self.a = self.nz(self.a | self.rd(indy()))
        elif op == 0x49: self.a = self.nz(self.a ^ imm())
        elif op == 0x45: self.a = self.nz(self.a ^ self.rd(zp()))
        elif op == 0x4D: self.a = self.nz(self.a ^ self.rd(ab()))
        elif op == 0x5D: self.a = self.nz(self.a ^ self.rd(abx()))
        elif op == 0x59: self.a = self.nz(self.a ^ self.rd(aby()))
        elif op == 0x69: adc(imm())
        elif op == 0x65: adc(self.rd(zp()))
        elif op == 0x75: adc(self.rd(zpx()))
        elif op == 0x6D: adc(self.rd(ab()))
        elif op == 0x7D: adc(self.rd(abx()))
        elif op == 0x79: adc(self.rd(aby()))
        elif op == 0x71: adc(self.rd(indy()))
        elif op == 0xE9: adc(imm() ^ 0xFF)
        elif op == 0xE5: adc(self.rd(zp()) ^ 0xFF)
        elif op == 0xF5: adc(self.rd(zpx()) ^ 0xFF)
        elif op == 0xED: adc(self.rd(ab()) ^ 0xFF)
        elif op == 0xFD: adc(self.rd(abx()) ^ 0xFF)
        elif op == 0xF9: adc(self.rd(aby()) ^ 0xFF)
        elif op == 0xF1: adc(self.rd(indy()) ^ 0xFF)
        elif op == 0xC9: cmp(self.a, imm())
        elif op == 0xC5: cmp(self.a, self.rd(zp()))
        elif op == 0xCD: cmp(self.a, self.rd(ab()))
        elif op == 0xDD: cmp(self.a, self.rd(abx()))
        elif op == 0xD9: cmp(self.a, self.rd(aby()))
        elif op == 0xD1: cmp(self.a, self.rd(indy()))
        elif op == 0xE0: cmp(self.x, imm())
        elif op == 0xE4: cmp(self.x, self.rd(zp()))
        elif op == 0xEC: cmp(self.x, self.rd(ab()))
        elif op == 0xC0: cmp(self.y, imm())
        elif op == 0xC4: cmp(self.y, self.rd(zp()))
        elif op == 0xCC: cmp(self.y, self.rd(ab()))
        elif op == 0x0A: self.p = (self.p & 0xFE) | (self.a >> 7); self.a = self.nz(self.a << 1)
        elif op == 0x4A: self.p = (self.p & 0xFE) | (self.a & 1); self.a = self.nz(self.a >> 1)
        elif op == 0x2A: c = self.p & 1; self.p = (self.p & 0xFE) | (self.a >> 7); self.a = self.nz((self.a << 1) | c)
        elif op == 0x6A: c = self.p & 1; self.p = (self.p & 0xFE) | (self.a & 1); self.a = self.nz((self.a >> 1) | (c << 7))
        elif op in (0x06, 0x16, 0x0E, 0x1E):
            a = {0x06: zp, 0x16: zpx, 0x0E: ab, 0x1E: abx}[op]()
            v = self.rd(a); self.p = (self.p & 0xFE) | (v >> 7); self.wr(a, self.nz(v << 1))
        elif op in (0x46, 0x56, 0x4E, 0x5E):
            a = {0x46: zp, 0x56: zpx, 0x4E: ab, 0x5E: abx}[op]()
            v = self.rd(a); self.p = (self.p & 0xFE) | (v & 1); self.wr(a, self.nz(v >> 1))
        elif op in (0x26, 0x36, 0x2E, 0x3E):
            a = {0x26: zp, 0x36: zpx, 0x2E: ab, 0x3E: abx}[op]()
            v = self.rd(a); c = self.p & 1; self.p = (self.p & 0xFE) | (v >> 7); self.wr(a, self.nz((v << 1) | c))
        elif op in (0x66, 0x76, 0x6E, 0x7E):
            a = {0x66: zp, 0x76: zpx, 0x6E: ab, 0x7E: abx}[op]()
            v = self.rd(a); c = self.p & 1; self.p = (self.p & 0xFE) | (v & 1); self.wr(a, self.nz((v >> 1) | (c << 7)))
        elif op in (0xE6, 0xF6, 0xEE, 0xFE):
            a = {0xE6: zp, 0xF6: zpx, 0xEE: ab, 0xFE: abx}[op]()
            self.wr(a, self.nz(self.rd(a) + 1))
        elif op in (0xC6, 0xD6, 0xCE, 0xDE):
            a = {0xC6: zp, 0xD6: zpx, 0xCE: ab, 0xDE: abx}[op]()
            self.wr(a, self.nz(self.rd(a) - 1))
        elif op in (0x24, 0x2C):
            v = self.rd(zp() if op == 0x24 else ab())
            self.p = (self.p & 0x3D) | (v & 0xC0) | (2 if (self.a & v) == 0 else 0)
        elif op == 0x10: t = rel(); (setattr(self, "pc", t) if not (self.p & 0x80) else None)
        elif op == 0x30: t = rel(); (setattr(self, "pc", t) if (self.p & 0x80) else None)
        elif op == 0x50: t = rel(); (setattr(self, "pc", t) if not (self.p & 0x40) else None)
        elif op == 0x70: t = rel(); (setattr(self, "pc", t) if (self.p & 0x40) else None)
        elif op == 0x90: t = rel(); (setattr(self, "pc", t) if not (self.p & 1) else None)
        elif op == 0xB0: t = rel(); (setattr(self, "pc", t) if (self.p & 1) else None)
        elif op == 0xD0: t = rel(); (setattr(self, "pc", t) if not (self.p & 2) else None)
        elif op == 0xF0: t = rel(); (setattr(self, "pc", t) if (self.p & 2) else None)
        elif op == 0x4C: self.pc = ab()
        elif op == 0x6C:
            a = ab()
            self.pc = self.rd(a) | (self.rd((a & 0xFF00) | ((a + 1) & 0xFF)) << 8)
        elif op == 0x20:
            t = ab(); r = (self.pc - 1) & 0xFFFF
            self.push(r >> 8); self.push(r & 0xFF); self.pc = t
        elif op == 0x60:
            lo = self.pull(); hi = self.pull()
            self.pc = ((lo | (hi << 8)) + 1) & 0xFFFF
        else:
            raise RuntimeError(f"Unknown 6502 opcode ${op:02x} at ${(self.pc - 1) & 0xFFFF:04x}")

    def call(self, addr: int, max_steps: int = 50000) -> bool:
        self.sp = 0xFF
        self.push(0xFF)
        self.push(0xFE)
        self.pc = addr
        for _ in range(max_steps):
            if self.pc == 0xFFFF:
                return True
            self.step()
        return False


class VoiceADSR:
    def __init__(self):
        self.state = "idle"  # idle, atk, dec, rel
        self.level = 0.0
        self.prev_gate = 0

    def step(self, gate: int, ad: int, sr: int) -> int:
        atk = (ad >> 4) & 0xF
        dec = ad & 0xF
        sus = ((sr >> 4) & 0xF) / 15.0
        rel = sr & 0xF
        if gate and not self.prev_gate:
            self.state = "atk"
        elif not gate and self.prev_gate:
            self.state = "rel"
        self.prev_gate = gate

        if self.state == "atk":
            inc = 20.0 / max(1.0, _ADSR_ATT_MS[atk])
            self.level += inc
            if self.level >= 1.0:
                self.level = 1.0
                self.state = "dec"
        elif self.state == "dec":
            stp = 20.0 / max(1.0, _ADSR_DR_MS[dec])
            self.level -= stp
            if self.level <= sus:
                self.level = sus
        elif self.state == "rel":
            stp = 20.0 / max(1.0, _ADSR_DR_MS[rel])
            self.level -= stp
            if self.level <= 0.0:
                self.level = 0.0
                self.state = "idle"
        return max(0, min(15, int(round(self.level * 15.0))))


def decrunch_c64_game(d64_path: Path) -> bytes:
    d64 = d64_path.read_bytes()
    prg = _extract_prg(d64, 17, 0)
    load = prg[0] | (prg[1] << 8)
    mem = bytearray(65536)
    mem[load : load + len(prg) - 2] = prg[2:]
    cpu = CPU6502(mem)
    for i in range(2_000_000):
        if i > 1000 and not (0x0100 <= cpu.pc <= 0x02FF or 0x0800 <= cpu.pc <= 0x0900):
            break
        cpu.step()
    assert mem[0xE017] == 0xA9 and mem[0xE019] == 0x8D and mem[0xE01A] == 0x18 and mem[0xE01B] == 0xD4, (
        "Tim Follin SID driver not found at $e017!"
    )
    return bytes(mem)


def capture_song(base_mem: bytes, start_sec: int, max_frames: int = 3600) -> tuple[list[tuple], int]:
    """Capture 50 Hz (wave, vol, sid_freq) x 3 frames for a Tim Follin section range."""
    mem = bytearray(base_mem)
    cpu = CPU6502(mem)
    # Initialize driver cleanly to start_sec
    mem[0xE000] = start_sec
    mem[0xE001] = 0x80 | (start_sec & 0x7F)
    cpu.call(0xE992)
    mem[0xE000] = start_sec
    mem[0xE001] = 0

    adsrs = [VoiceADSR(), VoiceADSR(), VoiceADSR()]
    frames: list[tuple] = []
    seen_other = False
    prev_sec = -1
    for f in range(max_frames):
        cpu.call(0xE017)
        sec = mem[0xE0BE]
        if sec != start_sec and f > 20:
            seen_other = True
        if seen_other and sec == start_sec and prev_sec != start_sec and f > 250:
            # Clean loop back to start section!
            break
        prev_sec = sec
        s = cpu.sid
        vstate = []
        for v in range(3):
            b = v * 7
            fr = s[b] | (s[b + 1] << 8)
            cr = s[b + 4]
            ad = s[b + 5]
            sr = s[b + 6]
            vol = adsrs[v].step(cr & 1, ad, sr)
            if cr & 0x80:
                wave = 2  # noise
            elif cr & 0x10:
                wave = 1  # triangle
            elif cr & 0x40:
                wave = 0  # pulse
            elif cr & 0x20:
                wave = 0  # saw -> pulse
            else:
                wave = 0
                vol = 0
            if vol == 0 or fr == 0:
                vstate.append((0, 0, 0))
            else:
                vstate.append((wave, vol, fr))
        frames.append(tuple(vstate))
    return frames, len(frames)


def make_sid_waves() -> bytes:
    """1 bank x 16 vols x 256 B = 4,096 B (max |s| <= 36 for clip-free DMA mix).
    Triangle voices reuse BLAUD.BIN's smooth wave 1 (aud_waves + $1000)."""
    def norm_wave(vals: list[float]) -> list[int]:
        pk = max(abs(x) for x in vals) or 1.0
        return [clamp_i8(x * 112.0 / pk) for x in vals]

    # Bank 0: band-limited 25% pulse (iconic Tim Follin bright lead / prog-rock chords)
    pulse = []
    for i in range(256):
        t = 2.0 * math.pi * i / 256.0
        s = sum((math.sin(h * math.pi * 0.25) / h) * math.cos(h * t) for h in range(1, 9))
        pulse.append(s)

    out = bytearray()
    base = norm_wave(pulse)
    for v in range(16):
        gain = 0.0 if v == 0 else ((v / 15.0) ** 1.30) * 0.32
        out.extend(clamp_i8(s * gain) & 0xFF for s in base)
    assert len(out) == 16 * 256
    return bytes(out)


def sid_freq_to_step(sid_fr: int) -> int:
    hz = sid_fr * PAL_CLK / 16777216.0
    if hz > 2600.0:
        hz = 2600.0
    step = int(round(hz * 65536.0 / SR_LOW))
    return max(0, min(65535, step))


def encode_frames(
    frames: list[tuple],
    freq_to_idx: dict[int, int],
    max_vol_delta: int = 1,
) -> bytes:
    """Encode 50 Hz frames into compact RLE-wait + delta voice bytecode."""
    cur = [(0, 0, 0), (0, 0, 0), (0, 0, 0)]  # (wave, vol, idx_or_nstep)
    buf = bytearray()
    wait = 0

    def flush_wait():
        nonlocal wait
        while wait > 0:
            chunk = min(127, wait)
            buf.append(chunk)
            wait -= chunk

    for fr in frames:
        cmds = bytearray()
        for v in range(3):
            w, vol, sfreq = fr[v]
            if vol == 0:
                pidx = 0
            elif w == 2:
                # Noise step compressed to 1 byte (val << 5 at runtime)
                step = sid_freq_to_step(sfreq)
                pidx = max(1, min(255, step >> 5))
            else:
                pidx = freq_to_idx[sfreq]
            cw, cv, ci = cur[v]
            if vol == 0:
                if cv != 0:
                    cmds.append(0x80 + v)
                    cur[v] = (cw, 0, ci)
            elif w == cw and pidx == ci:
                if abs(vol - cv) >= max_vol_delta or (cv == 0 and vol > 0):
                    cmds.append(0xC0 + v)
                    cmds.append(vol)
                    cur[v] = (w, vol, pidx)
            else:
                cmds.append((0x90 if w == 0 else 0xA0 if w == 1 else 0xB0) + v)
                cmds.append(vol)
                cmds.append(pidx)
                cur[v] = (w, vol, pidx)
        if cmds:
            flush_wait()
            buf.extend(cmds)
        wait += 1
    flush_wait()
    buf.append(0x00)  # END -> loop
    return bytes(buf)


def build_freq_lut(all_frames: list[list[tuple]]) -> tuple[bytes, dict[int, int]]:
    """Quantize all melodic SID freqs used across songs into <= 256 phase-step entries."""
    mel_freqs = sorted({
        sfreq
        for frames in all_frames
        for fr in frames
        for w, vol, sfreq in fr
        if vol > 0 and w != 2 and sfreq > 0
    })
    steps = sorted({sid_freq_to_step(f) for f in mel_freqs})
    # If > 256 unique steps (e.g. vibrato/slides), cluster uniformly in log-step space
    if len(steps) > 255:
        lo = math.log(max(1, steps[0]))
        hi = math.log(max(2, steps[-1]))
        palette = [0] + [
            int(round(math.exp(lo + (hi - lo) * i / 254.0))) for i in range(255)
        ]
    else:
        palette = [0] + steps + [0] * (255 - len(steps))
    assert len(palette) == 256

    fmap: dict[int, int] = {}
    for f in mel_freqs:
        st = sid_freq_to_step(f)
        best_i = min(range(1, 256), key=lambda i: abs(palette[i] - st) if palette[i] > 0 else 1 << 30)
        fmap[f] = best_i
    return struct.pack(">256H", *palette), fmap


def compress_phrases(stream: bytes, min_len: int = 8, max_len: int = 40) -> bytes:
    """Lightweight 1-level LZ phrase CALL ($ff off_hi off_lo len) over bytecode stream.

    Keeps full bytecode self-contained at its start offset so caller only needs
    a 1-level return stack (return_ptr, return_len). Only emits CALL if it saves bytes.
    """
    # Tokenize into instruction units so we never cut inside a multi-byte command!
    units: list[bytes] = []
    pos = 0
    n = len(stream)
    while pos < n:
        b = stream[pos]
        if b == 0x00:
            units.append(stream[pos : pos + 1]); pos += 1
        elif 0x01 <= b <= 0x7F:
            units.append(stream[pos : pos + 1]); pos += 1
        elif 0x80 <= b <= 0x82:
            units.append(stream[pos : pos + 1]); pos += 1
        elif 0xC0 <= b <= 0xC2:
            units.append(stream[pos : pos + 2]); pos += 2
        elif (0x90 <= b <= 0x92) or (0xA0 <= b <= 0xA2) or (0xB0 <= b <= 0xB2):
            units.append(stream[pos : pos + 3]); pos += 3
        else:
            raise ValueError(f"Unexpected bytecode byte ${b:02x} at {pos}")

    out = bytearray()
    unit_offs: list[int] = []  # output byte offset of each emitted unit
    raw_idx_by_hash: dict[bytes, list[int]] = {}
    # Actually simplest exact safe compression: operate on original emitted bytes using
    # only previously emitted NON-CALL regions tracked by raw byte offset.
    is_literal = bytearray()  # 1 if byte at out[k] is a raw command byte (no CALL inside)
    i = 0
    while i < len(units):
        u = units[i]
        if u == b"\x00":
            out.extend(u)
            is_literal.append(1)
            i += 1
            continue
        # Try to find a matching sequence of units already in out (up to max_len bytes)
        best_off = -1
        best_ulen = 0
        best_blen = 0
        cand = bytearray()
        for k in range(i, min(len(units) - 1, i + 24)):
            cand.extend(units[k])
            if len(cand) > max_len:
                break
            if len(cand) < min_len:
                continue
            # Search previous literal-only slice of out
            key = bytes(cand)
            idx = out.find(key)
            while idx != -1:
                if all(is_literal[idx : idx + len(key)]):
                    if len(key) > best_blen:
                        best_off = idx
                        best_ulen = k - i + 1
                        best_blen = len(key)
                    break
                idx = out.find(key, idx + 1)
        if best_blen >= 6 and best_off >= 0 and best_off < 65536:
            out.extend(struct.pack(">BHB", 0xFF, best_off, best_blen))
            is_literal.extend(b"\x00\x00\x00\x00")
            i += best_ulen
        else:
            out.extend(u)
            is_literal.extend(b"\x01" * len(u))
            i += 1
    return bytes(out)


def build(out_path: Path) -> bytes:
    assert D64_PATH.exists(), f"Missing C64 D64: {D64_PATH}"
    base_mem = decrunch_c64_game(D64_PATH)

    # Capture Title tune (section $19) and In-game tune (section $05 — full 3-voice prog-rock!)
    title_frames, n_t = capture_song(base_mem, 25, max_frames=2200)
    game_frames, n_g = capture_song(base_mem, 5, max_frames=2200)

    # Build shared 256-entry PAL phase-step LUT + 8 KB SID wavetables
    flut, fmap = build_freq_lut([title_frames, game_frames])
    waves = make_sid_waves()

    hdr_sz = 32
    budget = BLC64_MAX - hdr_sz - len(waves) - len(flut)

    # Try progressively tighter quantization/length only if needed to fit inside $0e4400..$0e81ff
    chosen = None
    for vd, t_lim, g_lim in [
        (2, min(n_t, 950), min(n_g, 950)),
        (2, min(n_t, 850), min(n_g, 850)),
        (3, min(n_t, 850), min(n_g, 850)),
        (3, min(n_t, 800), min(n_g, 800)),
        (4, min(n_t, 750), min(n_g, 750)),
    ]:
        raw_t = encode_frames(title_frames[:t_lim], fmap, max_vol_delta=vd)
        raw_g = encode_frames(game_frames[:g_lim], fmap, max_vol_delta=vd)
        enc_t = compress_phrases(raw_t, min_len=6, max_len=48)
        enc_g = compress_phrases(raw_g, min_len=6, max_len=48)
        if len(enc_t) + len(enc_g) <= budget:
            chosen = (enc_t, enc_g, raw_t, raw_g, vd, t_lim, g_lim)
            break
    assert chosen is not None, f"Could not fit Tim Follin songs into {budget} B!"
    enc_t, enc_g, raw_t, raw_g, vd, t_lim, g_lim = chosen

    # Word-align sections
    if len(enc_t) & 1:
        enc_t += b"\x00"
    if len(enc_g) & 1:
        enc_g += b"\x00"

    off_waves = hdr_sz
    off_flut = off_waves + len(waves)
    off_title = off_flut + len(flut)
    off_game = off_title + len(enc_t)

    header = struct.pack(
        ">4sHHIIIIII",
        b"BLC6",
        1,
        2,
        BLC64_BASE + off_waves,
        BLC64_BASE + off_flut,
        BLC64_BASE + off_title,
        BLC64_BASE + off_title,  # title_loop_addr
        BLC64_BASE + off_game,
        BLC64_BASE + off_game,   # game_loop_addr
    )
    assert len(header) == hdr_sz
    blob = header + waves + flut + enc_t + enc_g
    assert len(blob) <= BLC64_MAX, f"BLC64.BIN too big: {len(blob)} > {BLC64_MAX}"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(blob)
    print(
        f"BLC64.BIN OK: {len(blob)}/{BLC64_MAX} B "
        f"(title={t_lim}f/{t_lim/50:.1f}s raw={len(raw_t)} enc={len(enc_t)}, "
        f"game={g_lim}f/{g_lim/50:.1f}s raw={len(raw_g)} enc={len(enc_g)}, vd={vd})"
    )
    return blob


if __name__ == "__main__":
    out = GAME_DIR / "build" / "game" / "FILES" / "BLC64.BIN"
    build(out)
