#!/usr/bin/env python3
"""Verify Flood 030 Milestone 1 on TT030 and Falcon 030 in Hatari (private Xvfb)."""
import argparse
import shutil
import struct
import sys
import tempfile
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = GAME_DIR.parent.parent.parent.parent
FLOOD_ORIG = GAME_DIR.parent.parent / "4-released" / "flood" / "originals" / "FLOODGX" / "FILES"
OVERLAY = GAME_DIR / "work" / "disk_overlay"
SHOT_DIR = GAME_DIR / "work" / "shots"
TOS_DIR = BENCH_DIR / "tos"

sys.path.insert(0, str(BENCH_DIR / "tools"))
sys.path.insert(0, str(GAME_DIR.parent.parent / "4-released" / "flood" / "tools"))
from stharness import Hatari  # noqa: E402
from check_flood import wait_for  # noqa: E402
import re  # noqa: E402


def read(h: Hatari, address: int, size: int) -> int:
    for _ in range(5):
        data = h.debug(f"m ${address:x} {size}", 0.15)
        row = re.search(rf"^{address:08x}: ((?:[0-9a-f]{{2}} *){{{size}}})", data, re.I | re.M)
        if row:
            return int.from_bytes(bytes.fromhex(row[1]), "big")
        time.sleep(0.1)
    raise RuntimeError(f"read ${address:x} failed: {data!r}")

PATCH_OFF = 0xC330
DIAG_OFF = PATCH_OFF + 244

TARGETS = {
    "tt_ttram": dict(
        machine="tt", memsize_kb=4096,
        tos=TOS_DIR / "TOS_3_06_uk.img",
        extra=["--addr24", "no", "--ttram", "16", "--data-cache", "yes", "--monitor", "rgb", "--joy1", "keys"],
        expect_ttram=True, expect_blitter=False, expect_falcon=False,
    ),
    "tt_nottram": dict(
        machine="tt", memsize_kb=4096,
        tos=TOS_DIR / "TOS_3_06_uk.img",
        extra=["--ttram", "0", "--data-cache", "yes", "--monitor", "rgb", "--joy1", "keys"],
        expect_ttram=False, expect_blitter=False, expect_falcon=False,
    ),
    "tt_nocache": dict(
        machine="tt", memsize_kb=4096,
        tos=TOS_DIR / "TOS_3_06_uk.img",
        extra=["--addr24", "no", "--ttram", "16", "--data-cache", "no", "--monitor", "rgb", "--joy1", "keys"],
        expect_ttram=True, expect_blitter=False, expect_falcon=False,
    ),
    "falcon_rgb": dict(
        machine="falcon", memsize_kb=14336,
        tos=TOS_DIR / "TOS_4_02.img",
        extra=["--data-cache", "yes", "--monitor", "rgb", "--joy1", "keys"],
        expect_ttram=False, expect_blitter=True, expect_falcon=True,
    ),
    "falcon_vga": dict(
        machine="falcon", memsize_kb=14336,
        tos=TOS_DIR / "TOS_4_02.img",
        extra=["--data-cache", "yes", "--monitor", "vga", "--joy1", "keys"],
        expect_ttram=False, expect_blitter=True, expect_falcon=True,
    ),
}


def read_bytes(h: Hatari, addr: int, n: int) -> bytes:
    p = h.R / "rb.bin"
    p.unlink(missing_ok=True)
    h.debug(f"savebin {p} ${addr:x} ${n:x}", 0.08)
    wait_for(p.exists, f"savebin ${addr:x}", 10)
    return p.read_bytes()


def read_diag(h: Hatari, base: int) -> dict:
    raw = read_bytes(h, base + DIAG_OFF, 76)
    vals = struct.unpack(">4s18I", raw)
    return {
        "magic": vals[0],
        "mch": vals[1],
        "flags": vals[2],
        "audio_rate": vals[3],
        "dma_ring": vals[4],
        "am_mus": vals[5],
        "am_sfx": vals[6],
        "lin_flips": vals[7],
        "logic_ticks": vals[8],
        "sf1_count": vals[9],
        "dma_slots": vals[10],
        "lin_buf0": vals[11],
        "lin_buf1": vals[12],
        "bg_cache": vals[13],
        "gfx_buf": vals[14],
        "v256_buf0": vals[15],
        "intro_frames": vals[16],
        "end_frames": vals[17],
        "end_trigger": vals[18],
    }


def wait_pc(h: Hatari, addr: int, timeout: float = 40.0):
    marker = h.R / "hit"
    marker.unlink(missing_ok=True)
    cfg = h.R / "mark.ini"
    cfg.write_text("savebin hit $70 4\n")
    h.debug(f"b pc = ${addr:x} :once :trace :file {cfg}", 0.05)
    wait_for(marker.exists, f"PC ${addr:x}", timeout)


def screenshot(h: Hatari, out_path: Path):
    from PIL import Image
    out_path.parent.mkdir(parents=True, exist_ok=True)
    p = h.shot()
    shutil.copy2(p, out_path)
    return Image.open(out_path)


def run_target(name: str, skip_restart: bool = False, skip_256: bool = False, no_am_gfx: bool = False):
    spec = TARGETS[name]
    out_dir = SHOT_DIR / ("v03_fallback" if no_am_gfx else "v03_verify")
    out_dir.mkdir(parents=True, exist_ok=True)
    print(f"\n=== [{name}{' (ST-Low fallback)' if no_am_gfx else ''}] ===", flush=True)
    with tempfile.TemporaryDirectory(prefix=f"flood030-{name}-") as td:
        cdrive = Path(td) / "c"
        shutil.copytree(FLOOD_ORIG, cdrive)
        for f in OVERLAY.iterdir():
            if no_am_gfx and f.name == "AM_GFX.BIN":
                continue
            shutil.copy2(f, cdrive / f.name)

        extra = list(spec["extra"]) + ["--debug-except", "none"]
        if spec["expect_falcon"]:
            extra += ["--trace", "crossbar"]

        h = Hatari(
            cdrive,
            memsize_kb=spec["memsize_kb"],
            tos=spec["tos"],
            machine=spec["machine"],
            autorun="C:\\FLO_030.PRG",
            extra=extra,
            sound=True,
            strict=False,
        )
        try:
            def started():
                try:
                    v70 = read(h, 0x70, 4)
                except RuntimeError:
                    return False
                if v70 < 0x1000 or v70 > 0x100000:
                    return False
                base = v70 - 0xE0
                return read_bytes(h, base + DIAG_OFF, 4) == b"F030"

            wait_for(started, f"{name} FLO_030 boot", 90)
            base = read(h, 0x70, 4) - 0xE0
            wait_pc(h, base + 0x27D0, 40)
            time.sleep(0.8)

            d0 = read_diag(h, base)
            flags = d0["flags"]
            dma_mode = read(h, 0xFFFF8921, 1)
            print(f"  TEXT=${base:x}  _MCH=${d0['mch']:08x}  flags=${flags:02x}  DMA_MODE=${dma_mode:02x}", flush=True)
            print(f"  dma_ring=${d0['dma_ring']:08x}  lin_buf0=${d0['lin_buf0']:08x}  lin_buf1=${d0['lin_buf1']:08x}", flush=True)
            print(f"  bg_cache=${d0['bg_cache']:08x}  am_mus=${d0['am_mus']:08x}  am_sfx=${d0['am_sfx']:08x}", flush=True)
            print(f"  gfx_buf=${d0['gfx_buf']:08x}  v256_buf0=${d0['v256_buf0']:08x}  intro_frames={d0['intro_frames']}", flush=True)

            assert d0["magic"] == b"F030"
            assert d0["audio_rate"] == 25033
            assert dma_mode == 0x02, f"Expected DMA_MODE=$02 (25033 Hz stereo), got ${dma_mode:02x}"
            assert 0 < d0["dma_ring"] < 0x01000000, f"dma_ring not ST-RAM: ${d0['dma_ring']:x}"
            assert 0 < d0["lin_buf0"] < 0x01000000, f"lin_buf0 not ST-RAM: ${d0['lin_buf0']:x}"
            assert 0 < d0["lin_buf1"] < 0x01000000, f"lin_buf1 not ST-RAM: ${d0['lin_buf1']:x}"
            assert (d0["lin_buf0"] & 0xFF) == 0 and (d0["lin_buf1"] & 0xFF) == 0, "lin_buf not 256B-aligned!"
            assert (flags & 0x40) != 0, "am_dma_ready not set!"
            assert (flags & 0x20) != 0, "lin50_ready not set!"
            assert (flags & 0x80) != 0, "cache_flush_030 did not complete!"
            if no_am_gfx:
                assert (flags & 0x100) == 0, "Expected ST-Low fallback (has_256=0) without AM_GFX.BIN!"
            elif not skip_256:
                assert (flags & 0x100) != 0, "has_256 bit 8 not set!"
                assert 0 < d0["v256_buf0"] < 0x01000000, f"v256_buf0 not ST-RAM: ${d0['v256_buf0']:x}"
                assert (d0["v256_buf0"] & 0xFF) == 0, "v256_buf0 not 256B-aligned!"
                assert d0["intro_frames"] >= 1, "BIG_PIC. intro did not play!"
                if spec["expect_ttram"]:
                    assert d0["gfx_buf"] >= 0x01000000, f"Expected TT-RAM gfx_buf, got ${d0['gfx_buf']:x}"
            if spec["expect_ttram"]:
                assert d0["am_mus"] >= 0x01000000, f"Expected TT-RAM am_mus, got ${d0['am_mus']:x}"
                assert d0["am_sfx"] >= 0x01000000, f"Expected TT-RAM am_sfx, got ${d0['am_sfx']:x}"
                assert d0["bg_cache"] >= 0x01000000, f"Expected TT-RAM bg_cache, got ${d0['bg_cache']:x}"
                assert (flags & 0x10) != 0, "TT-RAM flag bit 4 not set!"
            else:
                assert 0 < d0["am_mus"] < 0x01000000, f"Expected ST-RAM fallback am_mus, got ${d0['am_mus']:x}"
                assert 0 < d0["am_sfx"] < 0x01000000, f"Expected ST-RAM fallback am_sfx, got ${d0['am_sfx']:x}"
            if spec["expect_blitter"]:
                assert (flags & 0x04) != 0, "has_blitter not set on Falcon!"
                assert 0 < d0["bg_cache"] < 0x01000000, f"Falcon bg_cache must be ST-RAM: ${d0['bg_cache']:x}"
            else:
                assert (flags & 0x04) == 0, "TT030 must not report Blitter!"
            if spec["expect_falcon"]:
                assert (flags & 0x02) != 0, "is_falcon not set!"
                xbar = read(h, 0xFFFF8930, 2)
                print(f"  Falcon crossbar $ff8930=${xbar:04x}", flush=True)
                assert xbar == 0x0001, f"Expected crossbar $0001, got ${xbar:04x}"
            else:
                assert (flags & 0x01) != 0, "is_tt not set!"

            # Save title screenshot
            title_img = screenshot(h, out_dir / f"title_{name}.png")
            print(f"  Saved title_{name}.png ({title_img.size})", flush=True)

            # Start Level 1 (tap Fire = Control_R)
            h._xdo("keydown", "--window", h.win, "Control_R")
            time.sleep(0.15)
            h._xdo("keyup", "--window", h.win, "Control_R")
            wait_pc(h, base + 0x9AC4, 45)
            assert read(h, base + 0xC226, 2) == 1, "Not on Level 1!"

            # Measure live 50 Hz flips / 25 Hz logic / interpolated SF1 / audio slots while scrolling
            # Wait for the LEVEL 01 intro banner (~2.5s) to transition into live gameplay
            time.sleep(3.0)
            t_start = time.monotonic()
            d_a = read_diag(h, base)
            h._xdo("keydown", "--window", h.win, "Right")
            time.sleep(1.5)
            px_r = read(h, base + 0xC182, 2)
            cx_r = read(h, base + 0xC2FE, 2)
            h._xdo("keyup", "--window", h.win, "Right")
            h._xdo("keydown", "--window", h.win, "Left")
            time.sleep(1.0)
            h._xdo("keyup", "--window", h.win, "Left")
            d_b = read_diag(h, base)
            dt = time.monotonic() - t_start

            flips = d_b["lin_flips"] - d_a["lin_flips"]
            ticks = d_b["logic_ticks"] - d_a["logic_ticks"]
            sf1 = d_b["sf1_count"] - d_a["sf1_count"]
            slots = d_b["dma_slots"] - d_a["dma_slots"]
            print(
                f"  Live ({dt:.2f}s): flips={flips} ({flips/dt:.1f}/s)  "
                f"logic={ticks} ({ticks/dt:.1f}/s)  sf1={sf1} ({sf1/dt:.1f}/s)  "
                f"dma_slots={slots} ({slots/dt:.1f}/s)  peak_right=({px_r}, cam_x={cx_r})",
                flush=True,
            )
            game_img = screenshot(h, out_dir / f"game_{name}.png")
            print(f"  Saved game_{name}.png ({game_img.size})", flush=True)
            assert flips > 0 and ticks > 0, "No 50 Hz flips recorded!"
            assert slots > 0, "No 25 kHz audio slots mixed!"

            # Check scroll position & player movement
            px0 = read(h, base + 0xC182, 2)
            py0 = read(h, base + 0xC186, 2)
            cam_x = read(h, base + 0xC2FE, 2)
            print(f"  pos=({px0},{py0})  cam_x={cam_x}", flush=True)

            if not skip_restart:
                # Verify Level 42 win sentinel ($c24a = $fffd) -> END_SCRE -> TEMPFILE HSS -> Title
                c24a = base + 0xC24A
                if not no_am_gfx and not skip_256:
                    # Wait for HSS entry ($06b0) in parallel while END_SCRE plays out naturally
                    h.debug(f"w ${c24a:x} $ff $fd", 0.05)
                    wait_for(lambda: read_diag(h, base)["end_frames"] >= 1, f"{name} L42 END_SCRE", 25)
                    time.sleep(1.2)
                    screenshot(h, out_dir / f"ending_{name}.png")
                    print(f"  L42 -> END_SCRE OK (frames={read_diag(h, base)['end_frames']})", flush=True)
                    wait_pc(h, base + 0x06B0, 30)
                else:
                    # ST-Low fallback: trigger game over -> HSS directly
                    h.debug(f"w ${c24a:x} $ff $fe", 0.05)
                    wait_pc(h, base + 0x06B0, 25)
                time.sleep(1.0)
                screenshot(h, out_dir / f"hss_{name}.png")
                h._xdo("keydown", "--window", h.win, "Control_R")
                time.sleep(0.15)
                h._xdo("keyup", "--window", h.win, "Control_R")
                wait_pc(h, base + 0x27D0, 30)
                print(f"  HSS -> Title OK", flush=True)

            print(f"  PASS [{name}]", flush=True)
        finally:
            h.close()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("targets", nargs="*", default=["tt_ttram", "tt_nottram", "tt_nocache", "falcon_rgb", "falcon_vga"])
    ap.add_argument("--no-restart", action="store_true")
    ap.add_argument("--no-am-gfx", action="store_true")
    args = ap.parse_args()
    for t in args.targets:
        run_target(t, skip_restart=args.no_restart, no_am_gfx=args.no_am_gfx)


if __name__ == "__main__":
    main()
