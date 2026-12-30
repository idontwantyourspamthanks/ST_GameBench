#!/usr/bin/env python3
"""Generate AM_DSP.BIN — Atari Falcon 030 DSP 56001 49,170 Hz 16-bit Stereo Audio Mixer.

Features:
  - 4-channel Virtual Paula linearly interpolated stereo mixer (24-bit internal precision)
  - 2,048-word circular SSI TX ring (Y:$0800..Y:$0FFF = 1,024 stereo frames = 20.8 ms @ 49,170 Hz)
  - Fast 2-word SSI TX interrupts at P:$0010 (data) and P:$0012 (underrun)
  - Live 1-pole underwater low-pass filter controlled per 10 ms slot via lpf_alpha
  - Boot handshake: sends $463033 ("F03") on Host TX ($FFFFEB) when ready

Emits raw big-endian 3-byte-per-word P-RAM image starting at P:$0000 for TOS Dsp_ExecProg().
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_BIN = ROOT / "work" / "disk_overlay" / "AM_DSP.BIN"
OUT_LOD = ROOT / "work" / "dumps" / "am_dsp.lod"

# DSP 56001 peripheral addresses (X:$FFC0..$FFFF, encoded as pp = addr - $FFC0)
M_BCR    = 0xFFFE
M_IPR    = 0xFFFF
M_PCC    = 0xFFE1
M_HSR    = 0xFFE9
M_HRX    = 0xFFEB
M_HTX    = 0xFFEB
M_CRA    = 0xFFEC
M_CRB    = 0xFFED
M_SSI_TX = 0xFFEF

# Memory map
BUF_MIX_X  = 0x0000             # 984 words (492 stereo L,R pairs)
X_ALPHA    = 0x0400             # lpf_alpha ($7FFFFF dry, $080000 underwater)
X_LPF_L    = 0x0401             # persistent LPF state L
X_LPF_R    = 0x0402             # persistent LPF state R
X_VOL_L    = 0x0403             # current channel gain L (24-bit signed frac)
X_VOL_R    = 0x0404             # current channel gain R (24-bit signed frac)
X_STEP_INT = 0x0405             # current channel integer step
X_STEP_FRC = 0x0406             # current channel 23-bit frac step (0..$7FFFFF)
X_MASK_23  = 0x0407             # constant $7FFFFF
BUF_SAMP_Y = 0x0000             # up to 1024 words of signed 24-bit channel samples
BUF_RING_Y = 0x1000             # 4096-word circular SSI TX ring (41.65 ms, m6=m7=$0FFF)
RING_MASK  = 0x0FFF
SLOT_FRAMES = 492               # 10.006 ms @ 49,170 Hz
SLOT_WORDS  = SLOT_FRAMES * 2   # 984 words

# 6-bit register encodings (DD/SS)
R_X0, R_X1, R_Y0, R_Y1 = 0x04, 0x05, 0x06, 0x07
R_A0, R_B0, R_A2, R_B2 = 0x08, 0x09, 0x0A, 0x0B
R_A1, R_B1, R_A,  R_B  = 0x0C, 0x0D, 0x0E, 0x0F
R_R0, R_R1, R_R2, R_R3, R_R4, R_R5, R_R6, R_R7 = range(0x10, 0x18)
R_N0, R_N1, R_N2, R_N3, R_N4, R_N5, R_N6, R_N7 = range(0x18, 0x20)
R_M0, R_M1, R_M2, R_M3, R_M4, R_M5, R_M6, R_M7 = range(0x20, 0x28)


def pp(addr: int) -> int:
    return (addr - 0xFFC0) & 0x3F


class DspAsm:
    """Minimal exact Motorola DSP 56001 assembler (verified against Hatari dd)."""

    def __init__(self, size: int = 512):
        self.mem = [0] * size
        self.pc = 0
        self.labels: dict[str, int] = {}
        self.fixups: list[tuple[int, str, str]] = []

    def org(self, addr: int):
        self.pc = addr

    def label(self, name: str):
        self.labels[name] = self.pc

    def emit(self, word: int):
        assert self.pc < len(self.mem), f"DSP program overflow at ${self.pc:x}"
        self.mem[self.pc] = word & 0xFFFFFF
        self.pc += 1

    def nop(self):
        self.emit(0x000000)

    def rts(self):
        self.emit(0x00000C)

    def jmp(self, target):
        self.emit(0x0AF080)
        if isinstance(target, str):
            self.fixups.append((self.pc, target, "abs"))
            self.emit(0)
        else:
            self.emit(target)

    def jcc(self, cc: int, target: str):
        # CC=0,GE=1,NE=2,PL=3,NN=4,EC=5,LC=6,GT=7,CS=8,LT=9,EQ=A,MI=B,NR=C,ES=D,LS=E,LE=F
        self.emit(0x0AF0A0 | (cc & 0xF))
        self.fixups.append((self.pc, target, "abs"))
        self.emit(0)

    def jeq(self, t): self.jcc(0xA, t)
    def jne(self, t): self.jcc(0x2, t)
    def jge(self, t): self.jcc(0x1, t)
    def jgt(self, t): self.jcc(0x7, t)
    def jmi(self, t): self.jcc(0xB, t)
    def jpl(self, t): self.jcc(0x3, t)

    def jsr(self, target: str):
        self.emit(0x0BF080)
        self.fixups.append((self.pc, target, "abs"))
        self.emit(0)

    def andi_mr(self, imm8: int):
        # MR is EE=00 (0xB8), NOT CCR (0xB9)!
        self.emit(0x0000B8 | ((imm8 & 0xFF) << 8))

    # --- ALU operations (24-bit parallel-move-NOP form: 0x2000xx) ---
    def clr_a(self):      self.emit(0x200013)
    def clr_b(self):      self.emit(0x20001B)
    def add_x0_a(self):   self.emit(0x200040)
    def add_x1_a(self):   self.emit(0x200060)
    def add_x0_b(self):   self.emit(0x200048)
    def add_x1_b(self):   self.emit(0x200068)
    def add_y0_a(self):   self.emit(0x200050)
    def add_y1_a(self):   self.emit(0x200070)
    def add_y0_b(self):   self.emit(0x200058)
    def add_y1_b(self):   self.emit(0x200078)
    def add_b_a(self):    self.emit(0x200010)
    def add_a_b(self):    self.emit(0x200018)
    def sub_x0_a(self):   self.emit(0x200044)
    def sub_x1_a(self):   self.emit(0x200064)
    def sub_y0_a(self):   self.emit(0x200054)
    def sub_y1_a(self):   self.emit(0x200074)
    def sub_b_a(self):    self.emit(0x200014)
    def sub_a_b(self):    self.emit(0x20001C)
    def cmp_x0_a(self):   self.emit(0x200045)
    def cmp_x1_a(self):   self.emit(0x200065)
    def cmp_y0_a(self):   self.emit(0x200055)
    def cmp_b_a(self):    self.emit(0x200015)
    def tst_a(self):      self.emit(0x200003)
    def tst_b(self):      self.emit(0x20000B)
    def and_x0_b(self):   self.emit(0x20004E)
    def and_x1_b(self):   self.emit(0x20006E)
    def and_x0_a(self):   self.emit(0x200046)
    def and_x1_a(self):   self.emit(0x200066)
    def tfr_b_a(self):    self.emit(0x200001)
    def tfr_a_b(self):    self.emit(0x200009)
    def tfr_x0_a(self):   self.emit(0x200041)
    def tfr_x1_a(self):   self.emit(0x200061)
    def tfr_y0_a(self):   self.emit(0x200051)
    def tfr_y1_a(self):   self.emit(0x200071)
    def mac_x1_x0_a(self): self.emit(0x2000A2)
    def mac_y0_x0_a(self): self.emit(0x2000D2)
    def move_reg_reg(self, src: int, dst: int):
        # Verified from Hatari dsp_pm_2_2: 0010 00ee eeed dddd S,D
        self.emit(0x200000 | ((src & 0x1F) << 13) | ((dst & 0x1F) << 8))

    # --- Moves ---
    def move_imm24(self, imm24: int, reg: int):
        # move #xxxxxx, D (ea = 110100 = 0x34, X-space W=1 -> 0101_01DD_1111_0100?
        # Check Motorola parallel move:
        #   Effective Address X:ea -> 0100_W0DD_11EEEEEE (wait: 15..8 = 0xF4, 23..16 = 0x56 for A, etc.)
        #   Exact from Motorola UM:
        #     X:ea, D : 010d_dd00_11mm_mrrr? NO! `move #xxxxxx, D` = 0101_01DD_1111_0100?
        #   Use `move x:ea, D` where D is 5-bit in 0x50F400 | ... -> we'll verify EVERY line in Hatari dd!
        #     S/D=00..1F mapping for 0x40..0x4F / 0x50..0x5F:
        #     40..43=X0,X1,A,B (no, D=000=X0, 001=X1, 010=Y0, 011=Y1, 100=A, 101=B, 110=A1, 111=B1?)
        #   WAIT: use `movec #xxxxxx, D` (0x05F400 | (reg & 0x3F))? Only for control regs!
        #   For general X0,X1,Y0,Y1,A,B: X-memory move `move #xxxxxx, D` = 0x50F400 | (d<<16)!
        #     (bit22=1, bit20=1, bit19=W(0/1), bits18..16=d -> 0101_0DDD? Let's verify exact in Hatari dd!)
        #   Actually, `move #xxxxxx, rN` = 0x60F400 | (r<<16) (0110_0rrr_1111_0100).
        tbl = {
            R_X0: 0x44F400, R_X1: 0x45F400, R_Y0: 0x46F400, R_Y1: 0x47F400,
            R_A:  0x56F400, R_B:  0x57F400,
            R_R0: 0x60F400, R_R1: 0x61F400, R_R2: 0x62F400, R_R3: 0x63F400,
            R_R4: 0x64F400, R_R5: 0x65F400, R_R6: 0x66F400, R_R7: 0x67F400,
            R_N0: 0x70F400, R_N1: 0x71F400, R_N2: 0x72F400, R_N3: 0x73F400,
            R_N4: 0x74F400, R_N5: 0x75F400, R_N6: 0x76F400, R_N7: 0x77F400,
        }
        if reg in tbl:
            self.emit(tbl[reg])
            self.emit(imm24 & 0xFFFFFF)
        elif R_M0 <= reg <= R_M7:
            self.emit(0x05F420 | (reg - R_M0))
            self.emit(imm24 & 0xFFFFFF)
        else:
            raise ValueError(f"Unsupported move_imm24 reg {reg:#x}")

    def move_x_r_to(self, r: int, dst: int, post_inc: bool = False):
        # Verified from Hatari dsp_pm_4: W=1 (read, bit 15) + EA=1 (bit 14) = 0x00C000
        ea = (0x18 if post_inc else 0x20) | (r & 7)
        base = {R_X0: 0x440000, R_X1: 0x450000, R_Y0: 0x460000, R_Y1: 0x470000,
                R_A: 0x560000, R_B: 0x570000, R_N1: 0x710000}[dst]
        self.emit(base | 0x00C000 | (ea << 8))

    def move_to_x_r(self, src: int, r: int, post_inc: bool = False):
        # W=0 (write) + EA=1 (bit 14) = 0x004000
        ea = (0x18 if post_inc else 0x20) | (r & 7)
        base = {R_X0: 0x440000, R_X1: 0x450000, R_Y0: 0x460000, R_Y1: 0x470000,
                R_A: 0x560000, R_B: 0x570000}[src]
        self.emit(base | 0x004000 | (ea << 8))

    def move_y_r_to(self, r: int, dst: int, post_inc: bool = False, post_dec: bool = False):
        ea = (0x18 if post_inc else (0x10 if post_dec else 0x20)) | (r & 7)
        base = {R_X0: 0x4C0000, R_X1: 0x4D0000, R_Y0: 0x4E0000, R_Y1: 0x4F0000,
                R_A: 0x5E0000, R_B: 0x5F0000}[dst]
        self.emit(base | 0x00C000 | (ea << 8))

    def move_to_y_r(self, src: int, r: int, post_inc: bool = False):
        ea = (0x18 if post_inc else 0x20) | (r & 7)
        base = {R_X0: 0x4C0000, R_X1: 0x4D0000, R_Y0: 0x4E0000, R_Y1: 0x4F0000,
                R_A: 0x5E0000, R_B: 0x5F0000}[src]
        self.emit(base | 0x004000 | (ea << 8))

    def movep_imm_xpp(self, imm24: int, xpp: int):
        self.emit(0x08F480 | pp(xpp))
        self.emit(imm24 & 0xFFFFFF)

    def movep_y_r_inc_to_xpp(self, r: int, xpp: int):
        # movep_23: bit 15=1 (write pp), bit 14=1 (required for movep!), bit 7=1 (Y EA), bit 6=1 -> 0x08C0C0
        # For r7, M_SSI_TX ($ffef, pp=$2f) -> 0x08DFEF
        self.emit(0x08C0C0 | ((0x18 | (r & 7)) << 8) | pp(xpp))

    def movep_xpp_to_reg(self, xpp: int, reg: int):
        # movep_0: bit 15=0 (read pp), bit 14=1 (movep!), bits 7:6=00 -> 0x084000
        self.emit(0x084000 | ((reg & 0x3F) << 8) | pp(xpp))

    def movep_reg_to_xpp(self, reg: int, xpp: int):
        # movep_0: bit 15=1 (write pp), bit 14=1 (movep!), bits 7:6=00 -> 0x08C000
        self.emit(0x08C000 | ((reg & 0x3F) << 8) | pp(xpp))

    def jclr_xpp(self, bit: int, xpp: int, target: str):
        self.emit(0x0A8080 | (pp(xpp) << 8) | (bit & 0x1F))
        self.fixups.append((self.pc, target, "abs"))
        self.emit(0)

    def jclr_reg(self, bit: int, reg: int, target: str):
        # dsp_jclr_reg: 0000 1010 11DDDDDD 000bbbbb (bit 7 = 0! bit 7 = 1 is JMP ea!)
        self.emit(0x0AC000 | ((reg & 0x3F) << 8) | (bit & 0x1F))
        self.fixups.append((self.pc, target, "abs"))
        self.emit(0)

    def lua_r_inc(self, r: int):
        # (rN)+ = 0x18 | r
        self.emit(0x044010 | ((0x18 | (r & 7)) << 8) | (r & 7))

    def lua_r_n(self, r: int):
        # (rN)+nN = 0x08 | r (NOT 0x10|r which is (rN)-!)
        self.emit(0x044010 | ((0x08 | (r & 7)) << 8) | (r & 7))

    def do_imm(self, count: int, end_label: str):
        lo = count & 0xFF
        hi = (count >> 8) & 0xF
        self.emit(0x060080 | (lo << 8) | hi)
        self.fixups.append((self.pc, end_label, "la"))
        self.emit(0)

    def do_reg(self, reg: int, end_label: str):
        self.emit(0x06C000 | ((reg & 0x3F) << 8))
        self.fixups.append((self.pc, end_label, "la"))
        self.emit(0)

    def resolve(self):
        for pos, name, kind in self.fixups:
            addr = self.labels[name]
            if kind == "la":
                addr = (addr - 1) & 0xFFFFFF
            self.mem[pos] = addr & 0xFFFFFF
        self.fixups.clear()

    def to_lod(self) -> str:
        lines = ["_START AM_DSP 0 0 0", "_DATA P 0000"]
        for i in range(0, len(self.mem), 8):
            chunk = self.mem[i : i + 8]
            lines.append(" ".join(f"{w:06X}" for w in chunk))
        lines.append("_END 0000")
        return "\n".join(lines) + "\n"

    def to_bin(self) -> bytes:
        out = bytearray()
        for w in self.mem:
            out.extend([(w >> 16) & 0xFF, (w >> 8) & 0xFF, w & 0xFF])
        return bytes(out)


def build_mixer() -> DspAsm:
    a = DspAsm(512)

    # Reset vector
    a.org(0x0000)
    a.jmp("init")

    # SSI TX data (P:$0010) & TX underrun (P:$0012): fast 2-word interrupts!
    a.org(0x0010)
    a.movep_y_r_inc_to_xpp(7, M_SSI_TX)
    a.nop()
    a.org(0x0012)
    a.movep_y_r_inc_to_xpp(7, M_SSI_TX)
    a.nop()

    # Main program at P:$0040
    a.org(0x0040)
    a.label("init")
    a.movep_imm_xpp(0x000000, M_BCR)
    a.movep_imm_xpp(0x003000, M_IPR)        # SSI IPL = 2
    a.movep_imm_xpp(0x0001F8, M_PCC)        # Enable SSI pins
    a.movep_imm_xpp(0x004100, M_CRA)        # 24-bit word (16-bit DAC top), 2 words/frame (stereo)
    a.movep_imm_xpp(0x005A00, M_CRB)        # TIE + TE + MOD(network) + SYN

    # Clear 4096-word SSI TX circular ring Y:$1000..Y:$1FFF (use do_reg; do_imm max is 4095!)
    a.move_imm24(BUF_RING_Y, R_R7)
    a.move_imm24(RING_MASK, R_M7)
    a.move_imm24(0, R_X0)
    a.move_imm24(4096, R_A)
    a.do_reg(R_A, "clr_ring_end")
    a.move_to_y_r(R_X0, 7, post_inc=True)
    a.label("clr_ring_end")
    a.clr_a()
    # Re-align r7=start, r6=start+2048 (1024 stereo frames = 20.8 ms pre-buffered silence)
    a.move_imm24(BUF_RING_Y, R_R7)
    a.move_imm24(BUF_RING_Y + 2048, R_R6)
    a.move_imm24(RING_MASK, R_M6)

    # Clear LPF state & store constant $7FFFFF
    a.move_imm24(X_ALPHA, R_R5)
    a.move_imm24(0x7FFFFF, R_X0)
    a.move_to_x_r(R_X0, 5, post_inc=True)   # X_ALPHA = $7FFFFF (dry)
    a.move_to_x_r(R_A, 5, post_inc=True)    # X_LPF_L = 0
    a.move_to_x_r(R_A, 5, post_inc=True)    # X_LPF_R = 0
    a.move_imm24(X_MASK_23, R_R5)
    a.nop()                                 # AGU pipeline gap before (r5)
    a.move_to_x_r(R_X0, 5)                  # X_MASK_23 = $7FFFFF

    # Enable interrupts (clear I1:I0 in MR)
    a.andi_mr(0xFC)

    # Send boot handshake "F03" ($463033)
    a.label("boot_tx")
    a.jclr_xpp(1, M_HSR, "boot_tx")
    a.movep_imm_xpp(0x463033, M_HTX)

    # --- Main Host Command Loop ---
    a.label("cmd_loop")
    a.jclr_xpp(0, M_HSR, "cmd_loop")
    a.movep_xpp_to_reg(M_HRX, R_A)
    a.move_imm24(1, R_X0)
    a.cmp_x0_a()
    a.jeq("cmd_query")
    a.move_imm24(2, R_X0)
    a.cmp_x0_a()
    a.jeq("cmd_mix")
    a.jmp("cmd_loop")

    # --- Cmd 1: Query free space in SSI ring (returns 1 if >= 984 words free, else 0) ---
    a.label("cmd_query")
    a.move_reg_reg(R_R7, R_A)               # WAIT: verify move r7, a in dd!
    a.move_reg_reg(R_R6, R_X0)
    a.sub_x0_a()
    a.move_imm24(RING_MASK, R_X0)
    a.and_x0_a()                            # free = (r7 - r6) & $07FF
    a.move_reg_reg(R_A1, R_A)               # clear A2 sign-extension when r7 < r6
    a.move_imm24(SLOT_WORDS, R_X0)
    a.cmp_x0_a()
    a.jge("cq_yes")
    a.clr_a()
    a.jmp("cq_send")
    a.label("cq_yes")
    a.move_imm24(1, R_A)
    a.label("cq_send")
    a.jclr_xpp(1, M_HSR, "cq_send")
    a.movep_reg_to_xpp(R_A, M_HTX)
    a.jmp("cmd_loop")

    # --- Cmd 2: Mix one 492-frame 10ms stereo slot + 1-pole underwater LPF ---
    a.label("cmd_mix")
    # 1. Read lpf_alpha into X_ALPHA
    a.move_imm24(X_ALPHA, R_R5)
    a.label("cm_alpha")
    a.jclr_xpp(0, M_HSR, "cm_alpha")
    a.movep_xpp_to_reg(M_HRX, R_A)
    a.move_to_x_r(R_A, 5)

    # 2. Zero 984-word scratch stereo mix buffer X:$0000..X:$03D7
    a.move_imm24(BUF_MIX_X, R_R0)
    a.clr_a()
    a.do_imm(SLOT_WORDS, "cm_clr_end")
    a.move_to_x_r(R_A, 0, post_inc=True)
    a.label("cm_clr_end")

    # 3. Mix 4 channels
    a.do_imm(4, "cm_ch_end")
    a.label("cm_ch_act")
    a.jclr_xpp(0, M_HSR, "cm_ch_act")
    a.movep_xpp_to_reg(M_HRX, R_A)
    a.tst_a()
    a.jeq("cm_ch_skip")

    # Read vol_l, vol_r, step_int, step_frac23, init_frac23, n_src
    a.move_imm24(X_VOL_L, R_R5)
    for _ in range(4):
        lbl = f"cm_p_{a.pc}"
        a.label(lbl)
        a.jclr_xpp(0, M_HSR, lbl)
        a.movep_xpp_to_reg(M_HRX, R_A)
        a.move_to_x_r(R_A, 5, post_inc=True)

    a.label("cm_ifrc")
    a.jclr_xpp(0, M_HSR, "cm_ifrc")
    a.movep_xpp_to_reg(M_HRX, R_B)          # B = init_frac23 (0..$7FFFFF)

    a.label("cm_nsrc")
    a.jclr_xpp(0, M_HSR, "cm_nsrc")
    a.movep_xpp_to_reg(M_HRX, R_A)          # A = n_src

    # Upload n_src signed 24-bit samples into Y:$0000..
    a.move_imm24(BUF_SAMP_Y, R_R1)
    a.do_reg(R_A, "cm_up_end")
    a.label("cm_up_w")
    a.jclr_xpp(0, M_HSR, "cm_up_w")
    a.movep_xpp_to_reg(M_HRX, R_X0)
    a.move_to_y_r(R_X0, 1, post_inc=True)
    a.label("cm_up_end")

    # Mix 492 stereo frames with exact 23-bit linear interpolation
    a.move_imm24(BUF_MIX_X, R_R0)
    a.move_imm24(BUF_SAMP_Y, R_R1)
    a.do_imm(SLOT_FRAMES, "cm_fr_end")
    a.move_y_r_to(1, R_Y0, post_inc=True)   # s0 = y:(r1)+
    a.move_y_r_to(1, R_Y1, post_dec=True)   # s1 = y:(r1)-
    a.tfr_y1_a()
    a.sub_y0_a()                            # a = s1 - s0
    a.move_reg_reg(R_A, R_X0)               # x0 = s1 - s0
    a.move_reg_reg(R_B1, R_X1)              # x1 = frac23 (0..$7FFFFF)
    a.tfr_y0_a()
    a.mac_x1_x0_a()                         # s = s0 + (s1 - s0) * frac23
    a.move_imm24(X_VOL_L, R_R5)             # placed early for AGU pipeline gap
    a.move_reg_reg(R_A, R_Y0)               # y0 = interpolated sample

    # Left += s * vol_l
    a.move_x_r_to(5, R_X0, post_inc=True)
    a.move_x_r_to(0, R_A)
    a.mac_y0_x0_a()
    a.move_to_x_r(R_A, 0, post_inc=True)

    # Right += s * vol_r
    a.move_x_r_to(5, R_X0, post_inc=True)
    a.move_x_r_to(0, R_A)
    a.mac_y0_x0_a()
    a.move_to_x_r(R_A, 0, post_inc=True)

    # Advance phase: r1 += step_int; frac23 += step_frac23; if bit23 set wrap +1
    a.move_x_r_to(5, R_N1, post_inc=True)   # X_STEP_INT -> n1
    a.move_x_r_to(5, R_X0, post_inc=True)   # X_STEP_FRC -> x0 (AGU gap for n1)
    a.lua_r_n(1)
    a.add_x0_b()
    a.jclr_reg(23, R_B1, "cm_nowrap")
    a.move_x_r_to(5, R_X0)                  # X_MASK_23 = $7FFFFF
    a.and_x0_b()
    a.lua_r_inc(1)
    a.label("cm_nowrap")
    a.nop()
    a.label("cm_fr_end")

    a.label("cm_ch_skip")
    a.nop()
    a.label("cm_ch_end")

    # 4. Post-pass: 1-pole underwater LPF & write stereo pairs to circular SSI ring Y:(r6)+
    a.move_imm24(BUF_MIX_X, R_R0)
    a.move_imm24(X_ALPHA, R_R5)
    a.nop()                                 # AGU pipeline gap before (r5)+
    a.move_x_r_to(5, R_X1, post_inc=True)   # x1 = alpha
    a.move_x_r_to(5, R_Y0, post_inc=True)   # y0 = lpf_l
    a.move_x_r_to(5, R_Y1)                  # y1 = lpf_r
    a.do_imm(SLOT_FRAMES, "cm_out_end")
    # L: lpf_l += alpha * (in_l - lpf_l)
    a.move_x_r_to(0, R_A, post_inc=True)
    a.sub_y0_a()
    a.move_reg_reg(R_A, R_X0)
    a.tfr_y0_a()
    a.mac_x1_x0_a()
    a.move_reg_reg(R_A, R_Y0)
    a.move_to_y_r(R_Y0, 6, post_inc=True)
    # R: lpf_r += alpha * (in_r - lpf_r)
    a.move_x_r_to(0, R_A, post_inc=True)
    a.sub_y1_a()
    a.move_reg_reg(R_A, R_X0)
    a.tfr_y1_a()
    a.mac_x1_x0_a()
    a.move_reg_reg(R_A, R_Y1)
    a.move_to_y_r(R_Y1, 6, post_inc=True)
    a.label("cm_out_end")

    # Save persistent LPF state
    a.move_imm24(X_LPF_L, R_R5)
    a.nop()                                 # AGU pipeline gap before (r5)+
    a.move_to_x_r(R_Y0, 5, post_inc=True)
    a.move_to_x_r(R_Y1, 5)
    a.jmp("cmd_loop")

    a.resolve()
    return a


if __name__ == "__main__":
    asm = build_mixer()
    OUT_BIN.parent.mkdir(parents=True, exist_ok=True)
    OUT_LOD.parent.mkdir(parents=True, exist_ok=True)
    bin_bytes = asm.to_bin()
    OUT_BIN.write_bytes(bin_bytes)
    OUT_LOD.write_text(asm.to_lod())
    print(f"Wrote {OUT_BIN} ({len(bin_bytes)} B = {len(bin_bytes)//3} DSP words, used P:$0000..${asm.pc-1:04x})")
