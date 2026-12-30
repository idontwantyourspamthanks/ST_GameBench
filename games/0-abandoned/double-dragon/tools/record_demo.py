#!/usr/bin/env python3
"""Record a crisp ~40s 50 fps STE demo video of Double Dragon with arcade DMA audio."""
from __future__ import annotations

import argparse
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REPO = ROOT.parents[2]
sys.path.insert(0, str(REPO / "tools"))
from gameplay import HatariControls  # noqa: E402
from stharness import Hatari, TOS  # noqa: E402

AUD_CUR_SONG = 0x0DA014
AUD_RUNNING = 0x0DA016
AUD_SFX_CNT = 0x0DA01C
DMA_CTRL = 0xFF8901
TACR = 0xFFFA19
DDM_TITLE_F = 0x01DFAE
DDM_P1 = 0x02955C
DDM_SCORE1 = 0x01F32C
DDM_CAM_TX = 0x021E22
DDM_MEMTOP = 0x022000

HATARI_JAG_CFG = """\
[Joystick0]
nJoystickMode = 0
[Joystick1]
nJoystickMode = 0
[Joystick2]
nJoystickMode = 2
kUp = Up
kDown = Down
kLeft = Left
kRight = Right
kFire = Right Ctrl
kButtonB = B
kButtonC = C
kButtonOption = O
kButtonPause = P
kButtonStar = F5
kButtonHash = F6
kButton0 = 0
kButton1 = 1
kButton2 = 2
kButton3 = 3
kButton4 = 4
kButton5 = 5
kButton6 = 6
kButton7 = 7
kButton8 = 8
kButton9 = 9
[Joystick3]
nJoystickMode = 2
kUp = W
kDown = S
kLeft = A
kRight = D
kFire = Z
kButtonB = X
kButtonC = V
kButtonOption = M
kButtonPause = L
kButtonStar = F7
kButtonHash = F8
kButton0 = Keypad 0
kButton1 = Keypad 1
kButton2 = Keypad 2
kButton3 = Keypad 3
kButton4 = Keypad 4
kButton5 = Keypad 5
kButton6 = Keypad 6
kButton7 = Keypad 7
kButton8 = Keypad 8
kButton9 = Keypad 9
"""


def key_down(h: Hatari, *keys: str) -> None:
    cmd: list[str] = []
    for k in keys:
        cmd.extend(["keydown", "--window", h.win, k])
    h._xdo(*cmd).check_returncode()


def key_up(h: Hatari, *keys: str) -> None:
    cmd: list[str] = []
    for k in keys:
        cmd.extend(["keyup", "--window", h.win, k])
    h._xdo(*cmd).check_returncode()


def tap(h: Hatari, key: str, dur: float = 0.12) -> None:
    key_down(h, key)
    time.sleep(dur)
    key_up(h, key)


def hold(h: Hatari, key: str, dur: float) -> None:
    key_down(h, key)
    time.sleep(dur)
    key_up(h, key)


def chord(h: Hatari, k1: str, k2: str, dur: float = 0.10) -> None:
    key_down(h, k1, k2)
    time.sleep(dur)
    key_up(h, k2, k1)


def jump_kick(h: Hatari, dir_key: str | None = None) -> None:
    if dir_key:
        key_down(h, dir_key)
    tap(h, "b", 0.08)
    time.sleep(0.11)
    tap(h, "Control_R", 0.10)
    time.sleep(0.28)
    if dir_key:
        key_up(h, dir_key)


def combo(h: Hatari) -> None:
    tap(h, "c", 0.10)
    time.sleep(0.20)
    tap(h, "c", 0.10)
    time.sleep(0.22)
    tap(h, "Control_R", 0.10)
    time.sleep(0.26)


def read_p1(ctrl: HatariControls) -> dict:
    raw = ctrl.read(DDM_P1, 0x26, wait=0.1)
    act, _, x, y, z = struct.unpack(">HHHHH", raw[:10])
    hp = struct.unpack(">H", raw[0x12:0x14])[0]
    state = raw[0x14]
    spr = struct.unpack(">H", raw[0x16:0x18])[0]
    fn = struct.unpack(">I", raw[0x22:0x26])[0]
    return {"act": act, "x": x, "y": y, "z": z, "hp": hp, "state": state, "spr": spr, "fn": fn}


def choreograph_demo(h: Hatari) -> None:
    """Run uninterrupted Title -> Mission 1 showcase (~38s total, zero debugger pauses)."""
    # 0.0 - 4.2 s: Dragon title logo + arcade Title/Credits theme (song=5)
    # Press Option before the title screen rotates to BRAVEST FIGHTERS (~5.5s).
    print("  [0.0s] Title screen + arcade theme...", flush=True)
    time.sleep(4.2)

    # 4.2 - 9.0 s: Port A Option ('o') starts 1P Mission 1, garage opens, song=0 starts
    print("  [4.2s] Starting 1P Mission 1 via JagPad Option...", flush=True)
    tap(h, "o", 0.20)
    time.sleep(4.8)

    # 9.0 - 38.0 s: Choreographed Mission 1 scrolling & JagPad 3-button arcade combat (~29s)
    t0 = time.monotonic()

    def ts() -> str:
        return f"[{9.0 + (time.monotonic() - t0):.1f}s]"

    # Clear the garage immediately and gain distance before Williams corners Billy
    print(f"  {ts()} Walking out of garage...", flush=True)
    hold(h, "Right", 1.1)
    jump_kick(h, "Right")

    # Quick punch/kick combo then jump-kick over/through first wave
    combo(h)
    hold(h, "Down", 0.30)
    print(f"  {ts()} Flying jump kick past ENGLISH TEAR...", flush=True)
    jump_kick(h, "Right")
    hold(h, "Right", 1.1)
    tap(h, "c", 0.10)
    time.sleep(0.16)
    tap(h, "c", 0.10)
    time.sleep(0.18)
    tap(h, "Control_R", 0.12)
    time.sleep(0.20)

    # Shift lanes to avoid getting sandwiched, keep advancing right
    print(f"  {ts()} Lane shift & advancing past WANTED posters...", flush=True)
    hold(h, "Up", 0.38)
    hold(h, "Right", 1.2)
    jump_kick(h, "Right")
    combo(h)
    chord(h, "Left", "c", 0.12)
    time.sleep(0.26)
    hold(h, "Right", 1.4)
    jump_kick(h, "Right")

    # Brawl further down the street
    print(f"  {ts()} Street brawl & jump kicks...", flush=True)
    hold(h, "Down", 0.36)
    hold(h, "Right", 1.3)
    tap(h, "c", 0.10)
    time.sleep(0.18)
    tap(h, "Control_R", 0.12)
    time.sleep(0.22)
    jump_kick(h, "Right")
    hold(h, "Right", 1.5)
    combo(h)
    hold(h, "Up", 0.35)
    jump_kick(h, "Right")
    hold(h, "Right", 1.5)
    combo(h)
    chord(h, "Left", "c", 0.12)
    time.sleep(0.26)

    # Keep scrolling smoothly right to the end of the clip
    while True:
        rem = 29.0 - (time.monotonic() - t0)
        if rem <= 0.2:
            break
        if rem >= 1.2:
            jump_kick(h, "Right")
        else:
            hold(h, "Right", min(rem, 0.8))
    rem = 29.0 - (time.monotonic() - t0)
    if rem > 0.0:
        time.sleep(rem)
    print(f"  {ts()} Showcase choreography finished.", flush=True)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument(
        "--out",
        type=Path,
        default=ROOT / "work" / "double_dragon_ste_demo.mp4",
        help="Output MP4 path",
    )
    ap.add_argument("--no-build", action="store_true", help="Skip running tools/ddpatch.py first")
    args = ap.parse_args()

    if not args.no_build:
        print("Rebuilding build/game via tools/ddpatch.py...", flush=True)
        subprocess.run([sys.executable, str(ROOT / "tools" / "ddpatch.py")], cwd=ROOT, check=True)

    game_dir = ROOT / "build" / "game"
    assert game_dir.is_dir(), f"Missing {game_dir}"

    work_rec = ROOT / "work" / "record"
    work_rec.mkdir(parents=True, exist_ok=True)
    args.out.parent.mkdir(parents=True, exist_ok=True)

    raw_avi = work_rec / "raw_demo.avi"
    raw_avi.unlink(missing_ok=True)
    run_dir = work_rec / "run_ste"
    if run_dir.exists():
        shutil.rmtree(run_dir)

    cfg_fd, cfg_path = tempfile.mkstemp(prefix="dd-demo-jag-", suffix=".cfg")
    os.close(cfg_fd)
    Path(cfg_path).write_text(HATARI_JAG_CFG)

    extra = [
        "--configfile", cfg_path,
        "--cpuclock", "8",
        "--fast-forward", "no",
        "--debug-except", "none",
        "--borders", "no",
        "--statusbar", "no",
        "--drive-led", "no",
        "--avi-vcodec", "png",
        "--png-level", "1",
        "--avi-fps", "50",
        "--avi-file", str(raw_avi),
    ]

    print("Booting 1 MB STE (TOS 1.62, 50,066 Hz stereo sound)...", flush=True)
    h = Hatari(
        game_dir=game_dir,
        workdir=str(run_dir),
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        sound=50066,
        autorun=r"C:\RUNME.TOS",
        extra=extra,
    )
    rec_started = False
    ok_transcode = False
    try:
        ctrl = HatariControls(h, {"space": "space"})

        # Wait for DDM startup (memtop == $80000)
        end = time.monotonic() + 45
        while True:
            memtop = struct.unpack(">I", ctrl.read(DDM_MEMTOP, 4, wait=0.15))[0]
            if memtop == 0x80000:
                print("DDM started (memtop=0x80000)", flush=True)
                break
            if time.monotonic() >= end:
                raise TimeoutError(f"DDM boot timeout (memtop=0x{memtop:x})")
            tap(h, "space", 0.20)
            time.sleep(0.8)

        # Skip cover art and wait for live Title screen + arcade Title music (song=5)
        time.sleep(10.0)
        tap(h, "space", 0.20)
        end = time.monotonic() + 35
        while True:
            title_f = ctrl.read(DDM_TITLE_F, 1, wait=0.08)[0]
            song = struct.unpack(">h", ctrl.read(AUD_CUR_SONG, 2, wait=0.08))[0]
            aud_run = struct.unpack(">H", ctrl.read(AUD_RUNNING, 2, wait=0.08))[0]
            if title_f != 0 and song == 5 and aud_run == 1:
                print(f"Title screen ready (title_f={title_f}, song={song}, aud_run={aud_run})", flush=True)
                break
            if time.monotonic() >= end:
                raise TimeoutError(f"Title/audio timeout (title_f={title_f}, song={song}, aud_run={aud_run})")
            time.sleep(0.4)

        time.sleep(0.5)

        # Uninterrupted AVI recording (no h.debug() calls until stopped!)
        h.cmd("hatari-shortcut recanim")
        rec_started = True
        print(f"Recording AVI -> {raw_avi}", flush=True)
        choreograph_demo(h)
        h.cmd("hatari-shortcut recanim")
        rec_started = False
        time.sleep(1.5)

        # Post-recording telemetry
        song_end = struct.unpack(">h", ctrl.read(AUD_CUR_SONG, 2))[0]
        sfx_cnt = struct.unpack(">H", ctrl.read(AUD_SFX_CNT, 2))[0]
        dma_ctrl = ctrl.read(DMA_CTRL, 1)[0]
        tacr = ctrl.read(TACR, 1)[0]
        score1 = struct.unpack(">I", ctrl.read(DDM_SCORE1, 4))[0]
        cam_tx = struct.unpack(">h", ctrl.read(DDM_CAM_TX, 2))[0]
        p1 = read_p1(ctrl)
        print(
            f"Post-capture: song={song_end} dma_ctrl={dma_ctrl} tacr={tacr} "
            f"sfx_cnt={sfx_cnt} score1={score1} (0x{score1:08x}) cam_tx={cam_tx} p1={p1}",
            flush=True,
        )
        assert song_end == 0, f"Expected Mission 1 song=0, got {song_end}"
        assert dma_ctrl == 3, f"Expected DMA_CTRL=3, got {dma_ctrl}"
        assert tacr == 0, f"Expected Timer A stopped (0), got {tacr}"
        assert p1["x"] > 260 or cam_tx >= 12, f"Expected Billy scrolled right past x=260 (or cam_tx>=12), got x={p1['x']} cam_tx={cam_tx}"
    finally:
        if rec_started:
            try:
                h.cmd("hatari-shortcut recanim")
                time.sleep(1.0)
            except OSError:
                pass
        h.close()
        Path(cfg_path).unlink(missing_ok=True)
        log_path = run_dir / "log.txt"
        if log_path.is_file():
            log_text = log_path.read_text(errors="replace")
            for line in log_text.splitlines():
                if "avi" in line.lower() or "record" in line.lower():
                    print(f"  log: {line}", flush=True)
            bad = [
                line
                for line in log_text.splitlines()
                if any(
                    tok in line
                    for tok in ("Bus Error", "Address Error", "Illegal Instruction", "Privilege Violation")
                )
                and "at address $ffff8e01" not in line  # expected jag_probe SCU check in dd_ste.s
                and "at address $ffff8e21" not in line
                and "at address $fffffc3b" not in line
                and not ("Bus Error" in line and re.search(r"PC=\$e[0-7][0-9a-f]{4}", line, re.I))
            ]
            if bad:
                print(f"CPU EXCEPTION(S) in {log_path}:", flush=True)
                for line in bad[:10]:
                    print(f"  {line}", flush=True)
                if sys.exc_info()[0] is None:
                    raise RuntimeError(f"{len(bad)} CPU exception(s) in {log_path}")

    assert raw_avi.is_file() and raw_avi.stat().st_size > 0, f"Raw AVI missing or empty: {raw_avi}"
    print(f"Raw AVI size: {raw_avi.stat().st_size:,} bytes", flush=True)

    probe_raw = subprocess.run(
        [
            "ffprobe",
            "-v",
            "error",
            "-show_entries",
            "stream=codec_type,codec_name,width,height,r_frame_rate,sample_rate,channels",
            "-of",
            "compact",
            str(raw_avi),
        ],
        check=True,
        capture_output=True,
        text=True,
    )
    print("Raw AVI streams:\n" + probe_raw.stdout.strip(), flush=True)

    ffmpeg_cmd = [
        "ffmpeg",
        "-y",
        "-i",
        str(raw_avi),
        "-vf",
        "scale=1280:800:flags=neighbor",
        "-c:v",
        "libx264",
        "-crf",
        "24",
        "-preset",
        "medium",
        "-tune",
        "animation",
        "-pix_fmt",
        "yuv420p",
        "-r",
        "50",
        "-c:a",
        "aac",
        "-ar",
        "48000",
        "-b:a",
        "192k",
        "-movflags",
        "+faststart",
        str(args.out),
    ]
    print(f"Transcoding -> {args.out}...", flush=True)
    subprocess.run(ffmpeg_cmd, check=True)
    assert args.out.is_file() and args.out.stat().st_size > 0

    probe_mp4 = subprocess.run(
        [
            "ffprobe",
            "-v",
            "error",
            "-show_entries",
            "format=duration,size:stream=codec_type,codec_name,width,height,r_frame_rate,sample_rate,channels",
            "-of",
            "compact",
            str(args.out),
        ],
        check=True,
        capture_output=True,
        text=True,
    )
    print("MP4 info:\n" + probe_mp4.stdout.strip(), flush=True)

    vol = subprocess.run(
        ["ffmpeg", "-i", str(args.out), "-af", "volumedetect", "-f", "null", "-"],
        capture_output=True,
        text=True,
    )
    mean_db = None
    max_db = None
    for line in vol.stderr.splitlines():
        if "mean_volume" in line:
            print(f"Audio: {line.strip()}", flush=True)
            m = re.search(r"mean_volume:\s*([-0-9.]+)\s*dB", line)
            if m:
                mean_db = float(m.group(1))
        elif "max_volume" in line:
            print(f"Audio: {line.strip()}", flush=True)
            m = re.search(r"max_volume:\s*([-0-9.]+)\s*dB", line)
            if m:
                max_db = float(m.group(1))
    assert mean_db is not None and mean_db > -35.0, f"Audio too quiet or missing: mean={mean_db} dB"
    assert max_db is not None and max_db <= 0.0, f"Audio clipping: max={max_db} dB"

    ok_transcode = True
    if ok_transcode:
        raw_avi.unlink(missing_ok=True)
        shutil.rmtree(run_dir, ignore_errors=True)
        try:
            work_rec.rmdir()
        except OSError:
            pass
    print(f"DONE! Saved {args.out} ({args.out.stat().st_size:,} bytes)", flush=True)


if __name__ == "__main__":
    main()
