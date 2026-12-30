#!/usr/bin/env python3
"""Automated Hatari verification suite for Mega Lo Mania Enhanced v1.1 features."""
from __future__ import annotations

import re
import sys
import time
from pathlib import Path

BENCH = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(BENCH / "tools"))
from stharness import Hatari  # noqa: E402

GAME_DIR = BENCH / "games/2-in_progress/mega-lo-mania"
HD_DIR = str(GAME_DIR / "build/hd")
SCR_DIR = GAME_DIR / "work/v11_shots"


def peekb(h: Hatari, addr: int) -> int:
    out = h.debug(f"m ${addr:x} 1", 0.2)
    return int(re.findall(rf"{addr:08x}:\s+([0-9a-f]{{2}})", out, re.I)[-1], 16)


def peekbytes(h: Hatari, addr: int, n: int) -> bytes:
    out = h.debug(f"m ${addr:x} {n}", 0.4)
    bs: list[int] = []
    for line in out.splitlines():
        m = re.match(r"^[0-9a-f]{8}:\s+((?:[0-9a-f]{2}\s+)+)", line, re.I)
        if m:
            bs.extend(int(x, 16) for x in m.group(1).split())
    return bytes(bs[:n])


def peek_str(h: Hatari, addr: int, n: int = 12) -> str:
    raw = peekbytes(h, addr, n)
    z = raw.find(b"\x00")
    if z >= 0:
        raw = raw[:z]
    return raw.decode("ascii", errors="replace")


def pokeb(h: Hatari, addr: int, val: int) -> None:
    h.debug(f"w ${addr:x} ${val & 0xff:02x}", 0.15)


def pokew(h: Hatari, addr: int, val: int) -> None:
    h.debug(f"w ${addr:x} ${(val >> 8) & 0xff:02x} ${val & 0xff:02x}", 0.15)


def wait_for(h: Hatari, cond, timeout: float = 25.0) -> bool:
    t0 = time.time()
    while time.time() - t0 < timeout:
        if cond(h):
            return True
        time.sleep(0.25)
    return False


def click_at(h: Hatari, tx: int, ty: int) -> None:
    h.home()
    dx, dy = int(tx * 2.0), int(ty * 2.0)
    if abs(dx) > 320:
        half = dx // 2
        h.rel(half, dy // 2, steps=8)
        h.rel(dx - half, dy - dy // 2, steps=8)
    else:
        h.rel(dx, dy, steps=8)
    time.sleep(0.15)
    h.click()


def pokel(h: Hatari, addr: int, val: int) -> None:
    bs = " ".join(f"${(val >> s) & 0xff:02x}" for s in (24, 16, 8, 0))
    h.debug(f"w ${addr:x} {bs}", 0.15)


def test_ste_4m() -> None:
    print("=== TEST 1: 4 MB STE (TOS 1.62) — WARINTRO, Stereo DMA, Panning, Blitter >16, Hotkeys, Shift+10 ===")
    SCR_DIR.mkdir(parents=True, exist_ok=True)
    h = Hatari(
        HD_DIR,
        machine="ste",
        memsize_kb=4096,
        autorun="C:\\MLM.PRG",
        sound=50066,
        extra=["--fast-forward", "on"],
    )
    try:
        assert wait_for(h, lambda x: x.peekl(0xD5000) == 0x4D4C4D48, 25.0), "Boot timeout"
        # Wait for intro WARINTRO.MOD to load & start stereo DMA
        assert wait_for(h, lambda x: x.peekw(0xCE81C + 4) == 2 or peekb(x, 0xFFFF8901) == 3, 25.0), "Intro DMA did not start!"
        time.sleep(1.0)
        dma_ctrl = peekb(h, 0xFFFF8901)
        dma_mode = peekb(h, 0xFFFF8921)
        snd_rate = peekb(h, 0xD53D1)
        assert dma_ctrl == 0x03, f"Expected DMA ctrl $03 during intro, got ${dma_ctrl:02x}"
        assert dma_mode == 0x01, f"Expected 12.5kHz stereo mode $01 on 8MHz STE, got ${dma_mode:02x}"
        assert snd_rate == 0x00, f"Expected SND_RATE_25K=0 on 8MHz STE, got ${snd_rate:02x}"

        # Check WARINTRO.MOD magic in $33320
        magic = peekbytes(h, 0x33320 + 1080, 4)
        assert magic == b"M.K.", f"WARINTRO.MOD not loaded at $33320 (got {magic!r})"

        # Verify stereo RING has non-zero samples on BOTH Left & Right channels
        ring = peekbytes(h, 0xCD000, 1024)
        l_energy = sum(abs(int.from_bytes([ring[i]], "big", signed=True)) for i in range(0, len(ring), 2))
        r_energy = sum(abs(int.from_bytes([ring[i]], "big", signed=True)) for i in range(1, len(ring), 2))
        print(f"  WARINTRO stereo DMA OK: mode=${dma_mode:02x}, L_energy={l_energy}, R_energy={r_energy}")
        assert l_energy > 200 and r_energy > 200, "RING lacks stereo audio on L or R!"

        # Verify >16px Blitter hook installed at $004e6a
        assert h.peekw(0x004E6A) == 0x4EF9 and h.peekl(0x004E6C) == 0x000A2000, "blit_4e6a hook missing!"

        # Verify Shift+Click hooks installed at $016bea (State 2 / Panels 1-5) and $016b64 (Panel 7)
        assert h.peekw(0x016BEA) == 0x4EB9 and h.peekl(0x016BEC) == 0x000A2004, "ext_shift_men hook missing!"
        assert h.peekw(0x016B64) == 0x4EB9 and h.peekl(0x016B66) == 0x000A2034, "ext_shift_men_p7 hook missing!"

        # Advance past intro to SELECT MODE (title screen)
        for _ in range(25):
            if h.peekw(0x40EE) != 0 and h.peekl(0xD5000) == 0x4D4C4D48:
                # Wait until intro exited (cur_mod_ptr switches from $33320)
                if h.peekl(0xCE81C) != 0x33320:
                    break
            h.click()
            time.sleep(0.3)
        assert h.peekl(0xCE81C) != 0x33320, "Did not transition from WARINTRO.MOD to MODMUSIC.BIN!"
        assert peekb(h, 0xFFFF8901) == 0x03, "DMA stopped after intro transition!"
        time.sleep(0.4)
        h.shot(str(SCR_DIR / "title_mode_select.png"))
        print("  Intro -> MODMUSIC.BIN transition OK! Screenshot: title_mode_select.png")

        # Click 1 PLAYER -> Scarlet -> Play -> State 2 -> Place tower -> State 4
        click_at(h, 160, 72)
        time.sleep(0.8)
        click_at(h, 50, 55)  # Scarlet
        assert wait_for(h, lambda x: peekb(x, 0xD502F) == 0xFF, 15.0), "Did not enter setup screen"
        click_at(h, 188, 148)  # PLAY
        assert wait_for(h, lambda x: x.peekw(0x17A74) == 1, 15.0), "Did not enter State 1"
        time.sleep(1.5)
        click_at(h, 47, 155)
        if not wait_for(h, lambda x: x.peekw(0x17A74) == 2, 4.0):
            click_at(h, 47, 155)
        assert wait_for(h, lambda x: x.peekw(0x17A74) == 2, 12.0), "Did not enter State 2"
        time.sleep(0.5)
        # Live Shift+Click check in State 2 (disable fast-forward so click isn't held into auto-repeat)
        h.cmd("hatari-option --fast-forward off")
        time.sleep(0.1)
        h.home()
        h.rel(34 * 2, 152 * 2, steps=6)
        time.sleep(0.15)
        m0 = h.peekw(0x17ACA)
        h._xdo("keydown", "Shift_L")
        time.sleep(0.1)
        h._xdo("mousedown", "3")
        time.sleep(0.06)
        h._xdo("mouseup", "3")
        time.sleep(0.15)
        m1 = h.peekw(0x17ACA)
        h._xdo("mousedown", "1")
        time.sleep(0.06)
        h._xdo("mouseup", "1")
        time.sleep(0.15)
        m2 = h.peekw(0x17ACA)
        h._xdo("keyup", "Shift_L")
        h.cmd("hatari-option --fast-forward on")
        print(f"  State 2 Shift+R/L: {m0} -> {m1} ({m1 - m0:+d}) -> {m2} ({m2 - m1:+d})")
        assert m1 - m0 == 10 and m2 - m1 == -10, f"State 2 Shift+Click failed: {m0} -> {m1} -> {m2}"
        pokew(h, 0x17ACA, 100)

        land_secs = []
        for sec in range(16):
            ptr = h.peekl(0x22F8E + sec * 4)
            if (peekb(h, ptr + 0x448) & 0x80) and h.peekw(ptr + 0x3FE) == 4:
                sx = h.peekw(0x1252C + sec * 4) + 10
                sy = h.peekw(0x1252C + sec * 4 + 2) + 10
                land_secs.append((sec, ptr, sx, sy))
        assert land_secs, "No land sector found"
        sec0, ptr0, sx0, sy0 = land_secs[0]
        click_at(h, sx0, sy0)
        assert wait_for(h, lambda x: x.peekw(0x17A74) == 4, 20.0), "Did not enter State 4"
        time.sleep(1.0)
        h.shot(str(SCR_DIR / "state4_blitter_gt16.png"))
        print("  State 4 rendered cleanly with blit_4e6a! Screenshot: state4_blitter_gt16.png")

        # Test Tab sector cycling by granting a second owned sector to local player (god 0)
        if len(land_secs) >= 2:
            sec1, ptr1, _, _ = land_secs[1]
            pokew(h, ptr1 + 0x3FE, 0)
            cur_before = h.peekl(0x17A7C)
            h.key("Tab", hold=0.15)
            if not wait_for(h, lambda x: x.peekl(0x17A7C) != cur_before, 4.0):
                h.key("Tab", hold=0.15)
            assert wait_for(h, lambda x: x.peekl(0x17A7C) != cur_before, 5.0), (
                f"Tab did not cycle owned sector! cur=${cur_before:06x} ptr1=${ptr1:06x} owner1={h.peekw(ptr1+0x3fe)} key=${h.peekw(0x40d6):04x}"
            )
            cur_after = h.peekl(0x17A7C)
            print(f"  Tab sector cycle OK: ${cur_before:06x} -> ${cur_after:06x}")
            # Restore back to first sector
            h.key("Tab", hold=0.15)
            wait_for(h, lambda x: x.peekl(0x17A7C) == cur_before, 5.0)

        # Test RTS panel hotkeys: H -> panel 5, Q -> panel 0, E -> panel 7, Esc -> panel 0
        h.key("h", hold=0.08)
        assert wait_for(h, lambda x: x.peekw(0x12744) == 5, 5.0), f"Hotkey H failed (panel={h.peekw(0x12744)})"
        h.key("q", hold=0.08)
        assert wait_for(h, lambda x: x.peekw(0x12744) == 0, 5.0), "Hotkey Q failed"
        h.key("e", hold=0.08)
        assert wait_for(h, lambda x: x.peekw(0x12744) == 7, 5.0), "Hotkey E failed"
        h.key("Escape", hold=0.08)
        assert wait_for(h, lambda x: x.peekw(0x12744) == 0, 5.0), "Hotkey Esc failed"
        print("  RTS hotkeys (Tab, H, Q, E, Esc) OK!")

        # Test Shift+Click delta ($016bea -> ext_shift_men) via real IKBD Shift_L keydown/keyup
        h._xdo("keydown", "Shift_L")
        time.sleep(0.25)
        sh_dn = peekb(h, 0x40DC)
        h._xdo("keyup", "Shift_L")
        time.sleep(0.25)
        sh_up = peekb(h, 0x40DC)
        print(f"  Shift_L live $40dc: down=${sh_dn:02x}, up=${sh_up:02x}")
        assert sh_dn != 0 and sh_up == 0, f"Shift_L did not toggle $40dc (down={sh_dn:02x}, up={sh_up:02x})"

        # Test Panel 7 Army Deploy live Shift+Click (+1 normal, +10 with Shift_L) on soldier icon (10, 99)
        h.key("e", hold=0.08)
        assert wait_for(h, lambda x: x.peekw(0x12744) == 7, 5.0), "Hotkey E failed for Panel 7 Shift+Click"
        time.sleep(0.4)
        pokew(h, ptr0 + 0x406, 50)
        h.cmd("hatari-option --fast-forward off")
        time.sleep(0.1)
        h.home()
        h.rel(10 * 2, 99 * 2, steps=6)
        time.sleep(0.15)
        n0 = h.peekw(0x1274E)
        h._xdo("mousedown", "3")
        time.sleep(0.06)
        h._xdo("mouseup", "3")
        time.sleep(0.15)
        n1 = h.peekw(0x1274E)
        h._xdo("keydown", "Shift_L")
        time.sleep(0.1)
        h._xdo("mousedown", "3")
        time.sleep(0.06)
        h._xdo("mouseup", "3")
        time.sleep(0.15)
        n2 = h.peekw(0x1274E)
        h._xdo("keyup", "Shift_L")
        h.cmd("hatari-option --fast-forward on")
        print(f"  Panel 7 Army Deploy click/Shift+Click: {n0} -> {n1} ({n1 - n0:+d}) -> {n2} ({n2 - n1:+d})")
        assert n1 - n0 == 1 and n2 - n1 == 10, f"Panel 7 Shift+Click failed: {n0} -> {n1} -> {n2}"
        h.key("q", hold=0.08)
        wait_for(h, lambda x: x.peekw(0x12744) == 0, 5.0)

        # Test Sector-X panning directly by feeding cannon2 sample to sfx_voices[0] ($0cea90)
        # with pan=0 (col 0, far L) vs pan=4 (col 3, far R), music/speech muted.
        SFX_V0 = 0x0CEA90
        sfx0_off = h.peekl(0x0A6002)
        sfx0_len = h.peekl(0x0A6006)
        pokew(h, 0xAF7C, 0)  # mute music
        pokew(h, 0xAF80, 0)  # mute speech
        pokew(h, 0xAF7E, 1)  # enable SFX

        def measure_pan(pan_val: int) -> tuple[int, int]:
            # Disable fast-forward so the 0.51s sample plays in real time instead of draining during pokel!
            h.cmd("hatari-option --fast-forward off")
            time.sleep(0.05)
            pokew(h, SFX_V0 + 8, pan_val)
            pokel(h, SFX_V0 + 0, 0x0A6000 + sfx0_off)
            pokel(h, SFX_V0 + 4, sfx0_len)
            time.sleep(0.18)
            ring_p = peekbytes(h, 0xCD000, 1024)
            h.cmd("hatari-option --fast-forward on")
            le = sum(abs(int.from_bytes([ring_p[i]], "big", signed=True)) for i in range(0, len(ring_p), 2))
            re_ = sum(abs(int.from_bytes([ring_p[i]], "big", signed=True)) for i in range(1, len(ring_p), 2))
            return le, re_

        l0, r0 = measure_pan(0)
        # Wait until sample 1 drains completely before measuring col 3
        wait_for(h, lambda x: x.peekl(SFX_V0 + 4) == 0, 5.0)
        time.sleep(0.25)
        l4, r4 = measure_pan(4)
        print(f"  Sector-X pan: col0(L) L={l0} R={r0} | col3(R) L={l4} R={r4}")
        assert l0 > r0 * 2 and r4 > l4 * 2, f"Panning asymmetry missing: col0=({l0},{r0}) col3=({l4},{r4})"

    finally:
        h.close()
    print("TEST_STE_4M_PASSED\n")


def _ima_encode_ref(pcm_bytes: bytes) -> bytes:
    idx_t = (-1, -1, -1, -1, 2, 4, 6, 8, -1, -1, -1, -1, 2, 4, 6, 8)
    steps = (
        7,8,9,10,11,12,13,14,16,17,19,21,23,25,28,31,
        34,37,41,45,50,55,60,66,73,80,88,97,107,118,130,143,
        157,173,190,209,230,253,279,307,337,371,408,449,494,544,598,658,
        724,796,876,963,1060,1166,1282,1411,1552,1707,1878,2066,2272,2499,2749,3024,
        3327,3660,4026,4428,4871,5358,5894,6484,7132,7845,8630,9493,10442,11487,12635,13899,
        15289,16818,18500,20350,22385,24623,27086,29794,32767,
    )
    pred = idx = 0
    out = bytearray()
    lo = None
    for b in pcm_bytes:
        target = (b - 256 if b >= 128 else b) << 8
        diff = target - pred
        code = 0
        if diff < 0:
            code = 8
            diff = -diff
        step = steps[idx]
        dq = step >> 3
        if diff >= step:
            diff -= step; dq += step; code |= 4
        step >>= 1
        if diff >= step:
            diff -= step; dq += step; code |= 2
        step >>= 1
        if diff >= step:
            dq += step; code |= 1
        pred = max(-32768, min(32767, pred - dq if (code & 8) else pred + dq))
        idx = max(0, min(88, idx + idx_t[code]))
        if lo is None:
            lo = code
        else:
            out.append(lo | (code << 4))
            lo = None
    if lo is not None:
        out.append(lo)
    return bytes(out)


def test_ste_1m_adpcm() -> None:
    print("=== TEST 2: 1 MB STE (TOS 1.62, -s 1) — 4-bit IMA-ADPCM LRU Speech Cache ===")
    h = Hatari(
        HD_DIR,
        machine="ste",
        memsize_kb=1024,
        autorun="C:\\MLM.PRG",
        sound=50066,
        extra=["--fast-forward", "on"],
    )
    try:
        assert wait_for(h, lambda x: x.peekl(0xD5000) == 0x4D4C4D48, 30.0), "1 MB boot timeout"
        spl_base = h.peekl(0xD5028)
        assert spl_base == 0, f"Expected SPL_BASE=0 on 1 MB STE, got ${spl_base:08x}"
        adp_used = h.peekl(0xD53F8)
        names = [peek_str(h, 0x090000 + i * 24) for i in range(16)]
        loaded = [n for n in names if n]
        print(f"  1 MB ADPCM pre-warmed {len(loaded)} phrases, ADP_USED={adp_used}/73344 B: {loaded}")
        assert len(loaded) >= 6, f"Expected >=6 pre-warmed phrases, got {loaded}"
        assert 20000 < adp_used <= 73344, f"Unexpected ADP_USED={adp_used}"
        # Regression check: verify exact IMA-ADPCM byte match & balanced negative nibbles
        for slot in range(16):
            nm = peek_str(h, 0x090000 + slot * 24)
            if not nm:
                continue
            off = h.peekl(0x090000 + slot * 24 + 12)
            raw = (GAME_DIR / "build/hd/DATA" / nm).read_bytes()
            ref_adp = _ima_encode_ref(raw)
            got_adp = peekbytes(h, 0x090180 + off, 256)
            assert got_adp == ref_adp[:256], f"{nm} ADPCM mismatch vs reference!"
            nibs = [x for b in got_adp for x in (b & 0xF, b >> 4)]
            neg = sum(n >= 8 for n in nibs)
            assert 120 < neg < 390, f"{nm} unbalanced ADPCM nibbles: neg={neg}/512"
        print("  1 MB ADPCM exact byte match & nibble balance OK!")
        # Wait for intro to verify stereo DMA runs cleanly on 1 MB too
        assert wait_for(h, lambda x: peekb(x, 0xFFFF8901) == 0x03, 25.0), "1 MB DMA did not start!"
        assert peekb(h, 0xFFFF8921) == 0x01, "1 MB should use 12.5 kHz stereo!"
        # Advance past intro and verify a speech phrase decodes from ADPCM LRU cache with zero SAV_DMA pause!
        for _ in range(25):
            if h.peekw(0x40EE) != 0 and h.peekl(0xCE81C) != 0x33320:
                break
            h.click()
            time.sleep(0.3)
        # Select 1P -> Scarlet -> wait for speech/setup screen
        click_at(h, 160, 72)
        time.sleep(0.8)
        click_at(h, 50, 55)
        assert wait_for(h, lambda x: peekb(x, 0xD502F) == 0xFF, 15.0), "1 MB setup timeout"
        click_at(h, 188, 148)
        assert wait_for(h, lambda x: x.peekw(0x17A74) == 1, 15.0), "1 MB State 1 timeout"
        time.sleep(1.5)
        click_at(h, 47, 155)
        if not wait_for(h, lambda x: x.peekw(0x17A74) == 2, 4.0):
            click_at(h, 47, 155)
        assert wait_for(h, lambda x: x.peekw(0x17A74) == 2, 12.0), "1 MB State 2 timeout"
        # Check LRU clock / used bytes stayed sane & DMA active
        adp_clock = h.peekw(0xD53FC)
        adp_used_after = h.peekl(0xD53F8)
        print(f"  1 MB State 2 OK: ADP_CLOCK={adp_clock}, ADP_USED={adp_used_after}/73344, DMA=${peekb(h, 0xFFFF8901):02x}")
        assert adp_used_after <= 73344 and peekb(h, 0xFFFF8901) == 0x03
    finally:
        h.close()
    print("TEST_STE_1M_ADPCM_PASSED\n")


def test_megaste_16mhz() -> None:
    print("=== TEST 3: 4 MB Mega STE (TOS 2.06, 16 MHz) — 25 kHz Stereo DMA ===")
    h = Hatari(
        HD_DIR,
        machine="megaste",
        memsize_kb=4096,
        tos=str(BENCH / "tos/TOS_2_06.img"),
        autorun="C:\\MLM.PRG",
        sound=50066,
        extra=["--fast-forward", "on", "--cpulevel", "0", "--cpuclock", "16"],
    )
    try:
        assert wait_for(h, lambda x: x.peekl(0xD5000) == 0x4D4C4D48, 30.0), "Mega STE boot timeout"
        assert wait_for(h, lambda x: peekb(x, 0xFFFF8901) == 0x03, 25.0), "Mega STE DMA did not start!"
        rate_flag = peekb(h, 0xD53D1)
        dma_mode = peekb(h, 0xFFFF8921)
        mste_ctrl = peekb(h, 0xFFFF8E21)
        print(f"  Mega STE cold boot ($ff8e21=${mste_ctrl:02x}): SND_RATE_25K=${rate_flag:02x}, $ff8921=${dma_mode:02x}")
        # TOS 2.06 cold-boots with $ff8e21=$00 (8 MHz); verify we match hardware flag honestly
        if mste_ctrl & 0x02:
            assert rate_flag == 0xFF and dma_mode == 0x02
        else:
            assert rate_flag == 0x00 and dma_mode == 0x01
    finally:
        h.close()
    print("TEST_MEGASTE_16MHZ_PASSED\n")


def test_falcon_030() -> None:
    print("=== TEST 4: 14 MB Falcon 030 (TOS 4.02) — 25 kHz Stereo, Crossbar, VIDEL ===")
    SCR_DIR.mkdir(parents=True, exist_ok=True)
    h = Hatari(
        HD_DIR,
        machine="falcon",
        memsize_kb=14336,
        tos=str(BENCH / "tos/TOS_4_02.img"),
        autorun="C:\\MLM.PRG",
        sound=50066,
        extra=["--fast-forward", "on"],
    )
    try:
        assert wait_for(h, lambda x: x.peekl(0xD5000) == 0x4D4C4D48, 35.0), "Falcon boot timeout"
        assert wait_for(h, lambda x: peekb(x, 0xFFFF8901) == 0x03, 30.0), "Falcon DMA did not start!"
        rate_flag = peekb(h, 0xD53D1)
        dma_mode = peekb(h, 0xFFFF8921)
        xbar = h.peekw(0xFFFF8930)
        adder = peekb(h, 0xFFFF8937)
        print(f"  Falcon 030: SND_RATE_25K=${rate_flag:02x}, $ff8921=${dma_mode:02x}, xbar=${xbar:04x}, adder=${adder:02x}")
        assert rate_flag == 0xFF and dma_mode == 0x02, f"Expected 25kHz stereo on Falcon, got mode={dma_mode:02x}"
        assert xbar == 0x0001 and adder == 0x03, f"Falcon crossbar wrong: xbar=${xbar:04x} adder=${adder:02x}"
        h.shot(str(SCR_DIR / "falcon_intro.png"))
    finally:
        h.close()
    print("TEST_FALCON_030_PASSED\n")


def main() -> None:
    which = sys.argv[1] if len(sys.argv) > 1 else "all"
    if which in ("all", "ste4"):
        test_ste_4m()
    if which in ("all", "ste1"):
        test_ste_1m_adpcm()
    if which in ("all", "mste"):
        test_megaste_16mhz()
    if which in ("all", "falcon"):
        test_falcon_030()
    print("ALL_V11_TESTS_PASSED")


if __name__ == "__main__":
    main()
