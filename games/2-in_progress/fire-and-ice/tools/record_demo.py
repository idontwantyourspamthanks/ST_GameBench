#!/usr/bin/env python3
"""Record a 50 fps stereo demo video of Fire and Ice (1 MB 8 MHz STE Phase 2).

Captures 4 clean, borderless Hatari PNG+PCM AVI clips (zero statusbar, zero drive LED,
zero debugger commands during recording, zero black loading gaps):
  1. clip1_title_map: Cool Coyote Amiga splash (FI0), Title screen (TI01) with 80-band
     copper bars + 12.5 kHz stereo FA0 music, and World Map (TE01) + 12.5 kHz FAT music.
  2. clip2_w1_day: World 1 Arctic day (SN01 / FA1) — 320x160 widescreen, 40-band copper sky,
     6.25 kHz stereo DMA music + SFX, running, jumping, firing, combat, waterfall.
  3. clip3_w1_night: World 1 midnight night sky ($216a=$0010) with dimmed copper sky and
     40 twinkling stars (zero scroll trails) while scrolling right/left.
  4. clip4_w2: World 2 (CA01 / FA2) — green hills, oak tree, violet-to-spring-green
     copper sky, 6.25 kHz stereo DMA music + SFX, active scrolling & combat.

Encodes & concatenates into work/fire_and_ice_ste_demo.mp4 (1280x800, 50 fps, H.264 + AAC 48k stereo).
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = GAME_DIR.parents[2]
BUILD_DIR = GAME_DIR / "build" / "game"
OUT_MP4 = GAME_DIR / "work" / "fire_and_ice_ste_demo.mp4"

sys.path.insert(0, str(BENCH_DIR / "tools"))
from stharness import Hatari, TOS  # noqa: E402

AVI_ARGS = [
    "--joy1", "keys",
    "--avi-vcodec", "png",
    "--png-level", "1",
    "--avi-fps", "50",
    "--statusbar", "false",
    "--drive-led", "false",
    "--borders", "false",
    "--crop", "true",
    "--zoom", "1",
]


def hold_key(h: Hatari, key: str, dur: float = 0.3, pause: float = 0.15):
    h._xdo("keydown", key)
    time.sleep(dur)
    h._xdo("keyup", key)
    if pause:
        time.sleep(pause)


def make_hatari(wd: Path, avi_path: Path) -> Hatari:
    return Hatari(
        game_dir=BUILD_DIR,
        snapshot=None,
        workdir=str(wd),
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        files=[p.name for p in BUILD_DIR.iterdir()],
        autorun="C:\\RUNME.TOS",
        extra=AVI_ARGS + ["--avi-file", str(avi_path)],
        sound=True,
    )


def boot_to_play(h: Hatari, trainer_keys: tuple[str, ...] = ("l",)):
    time.sleep(8.0)
    for k in trainer_keys:
        hold_key(h, k, 0.25, 0.25)
    hold_key(h, "space", 0.35)
    time.sleep(10.0)
    hold_key(h, "space", 0.35)
    time.sleep(5.0)
    hold_key(h, "Control_R", 0.35)
    time.sleep(5.0)
    hold_key(h, "Control_R", 0.45)
    time.sleep(11.5)
    hold_key(h, "Control_R", 0.35)
    time.sleep(2.0)


def start_rec(h: Hatari):
    h.cmd("hatari-shortcut recanim")
    time.sleep(0.1)


def stop_rec(h: Hatari):
    h.cmd("hatari-shortcut recanim")
    time.sleep(1.0)


def record_clip1_title_map(tmp: Path) -> Path:
    avi = tmp / "clip1_title_map.avi"
    print("[1/4] Recording FI0 splash + Title copper bars + World Map...", flush=True)
    h = make_hatari(tmp / "h1", avi)
    try:
        # Exit PP's green trainer screen and immediately start recording:
        # Graftgold clean cut -> FI0 (Cool Coyote) -> brief 'in FIRE and ICE' -> full Title music!
        time.sleep(8.0)
        hold_key(h, "l", 0.25, 0.25)
        hold_key(h, "space", 0.35, 0.0)
        start_rec(h)
        # Cool Coyote FI0 splash (~3s) + brief 'in FIRE and ICE' splash (~2s)
        time.sleep(5.0)
        hold_key(h, "Control_R", 0.35, 0.0)
        # Title screen (TI01): let 80-band copper bars + 12.5 kHz stereo FA0 music play >= 11s!
        time.sleep(13.5)
        hold_key(h, "Control_R", 0.35, 0.0)
        # World Map (TE01): 12.5 kHz stereo FAT music
        time.sleep(4.8)
        stop_rec(h)
    finally:
        h.close()
    return avi


def record_clip2_w1_day(tmp: Path) -> Path:
    avi = tmp / "clip2_w1_day.avi"
    print("[2/4] Recording World 1 Arctic Day gameplay...", flush=True)
    h = make_hatari(tmp / "h2", avi)
    try:
        boot_to_play(h, trainer_keys=("l",))
        start_rec(h)
        # Brief pause on igloo/puppy/waterfall opening view
        time.sleep(1.0)
        # Run right across waterfall & ice fountain, firing ice shots and hopping
        h._xdo("keydown", "Right")
        try:
            time.sleep(0.8)
            hold_key(h, "Control_R", 0.14, 0.45)
            hold_key(h, "Control_R", 0.14, 0.45)
            hold_key(h, "Up", 0.35, 0.2)
            hold_key(h, "Control_R", 0.14, 0.55)
            hold_key(h, "Control_R", 0.14, 0.75)
            hold_key(h, "Up", 0.35, 0.25)
            hold_key(h, "Control_R", 0.14, 0.8)
        finally:
            h._xdo("keyup", "Right")
        time.sleep(0.25)
        # Reverse left past waterfall back toward igloo
        h._xdo("keydown", "Left")
        try:
            time.sleep(0.7)
            hold_key(h, "Up", 0.4, 0.25)
            hold_key(h, "Control_R", 0.14, 0.55)
            hold_key(h, "Up", 0.35, 0.2)
            time.sleep(1.6)
        finally:
            h._xdo("keyup", "Left")
        time.sleep(0.6)
        stop_rec(h)
    finally:
        h.close()
    return avi


def record_clip3_w1_night(tmp: Path) -> Path:
    avi = tmp / "clip3_w1_night.avi"
    print("[3/4] Recording World 1 Night Sky + twinkling stars...", flush=True)
    h = make_hatari(tmp / "h3", avi)
    try:
        boot_to_play(h, trainer_keys=("l",))
        # Set night sky ($216a = $0010) BEFORE recording so zero debugger hitches appear in clip
        h.debug("w $216a $00 $10", 0.15)
        time.sleep(0.6)
        start_rec(h)
        time.sleep(1.2)
        h._xdo("keydown", "Right")
        try:
            time.sleep(0.7)
            hold_key(h, "Control_R", 0.14, 0.5)
            hold_key(h, "Up", 0.35, 0.25)
            hold_key(h, "Control_R", 0.14, 0.65)
            time.sleep(0.9)
        finally:
            h._xdo("keyup", "Right")
        time.sleep(0.25)
        h._xdo("keydown", "Left")
        try:
            time.sleep(0.6)
            hold_key(h, "Up", 0.4, 0.25)
            time.sleep(1.5)
        finally:
            h._xdo("keyup", "Left")
        time.sleep(0.7)
        stop_rec(h)
    finally:
        h.close()
    return avi


def record_clip4_w2(tmp: Path) -> Path:
    avi = tmp / "clip4_w2.avi"
    print("[4/4] Recording World 2 (green hills + copper sky + FA2)...", flush=True)
    h = make_hatari(tmp / "h4", avi)
    try:
        boot_to_play(h, trainer_keys=("2", "l"))
        start_rec(h)
        time.sleep(1.0)
        h._xdo("keydown", "Right")
        try:
            time.sleep(0.8)
            hold_key(h, "Control_R", 0.14, 0.45)
            hold_key(h, "Control_R", 0.14, 0.5)
            hold_key(h, "Up", 0.35, 0.25)
            hold_key(h, "Control_R", 0.14, 0.6)
            hold_key(h, "Control_R", 0.14, 0.8)
            hold_key(h, "Up", 0.35, 0.25)
            time.sleep(1.0)
        finally:
            h._xdo("keyup", "Right")
        time.sleep(0.25)
        h._xdo("keydown", "Left")
        try:
            time.sleep(0.7)
            hold_key(h, "Up", 0.4, 0.25)
            hold_key(h, "Control_R", 0.14, 0.55)
            time.sleep(1.4)
        finally:
            h._xdo("keyup", "Left")
        time.sleep(0.6)
        stop_rec(h)
    finally:
        h.close()
    return avi


def probe(path: Path) -> dict:
    out = subprocess.check_output(
        [
            "ffprobe", "-v", "error", "-print_format", "json",
            "-show_format", "-show_streams", str(path),
        ],
        text=True,
    )
    return json.loads(out)


def encode_clip(src: Path, dst: Path, fade: float = 0.25) -> float:
    info = probe(src)
    dur = float(info["format"]["duration"])
    vstreams = [s for s in info["streams"] if s["codec_type"] == "video"]
    astreams = [s for s in info["streams"] if s["codec_type"] == "audio"]
    assert vstreams, f"No video stream in {src}"
    assert astreams, f"No audio stream in {src}"
    vw, vh = vstreams[0]["width"], vstreams[0]["height"]
    print(f"  {src.name}: {vw}x{vh}, {dur:.2f}s, size={src.stat().st_size / 1e6:.1f} MB", flush=True)

    fade_out_st = max(0.0, dur - fade)
    vf = (
        f"scale=1280:800:flags=neighbor,"
        f"fps=50,"
        f"fade=t=in:st=0:d={fade},"
        f"fade=t=out:st={fade_out_st:.3f}:d={fade}"
    )
    af = (
        f"aresample=48000,"
        f"volume=4dB,"
        f"afade=t=in:st=0:d={fade},"
        f"afade=t=out:st={fade_out_st:.3f}:d={fade}"
    )
    subprocess.run(
        [
            "ffmpeg", "-v", "error", "-y", "-i", str(src),
            "-vf", vf,
            "-af", af,
            "-c:v", "libx264", "-crf", "14", "-preset", "medium", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-ar", "48000", "-ac", "2", "-b:a", "192k",
            "-shortest",
            str(dst),
        ],
        check=True,
    )
    return dur


def main():
    assert BUILD_DIR.is_dir(), f"Missing {BUILD_DIR}"
    OUT_MP4.parent.mkdir(parents=True, exist_ok=True)
    tmp = Path(tempfile.mkdtemp(prefix="fi-demo-"))
    try:
        avis = [
            record_clip1_title_map(tmp),
            record_clip2_w1_day(tmp),
            record_clip3_w1_night(tmp),
            record_clip4_w2(tmp),
        ]
        segs = []
        print("Encoding segments to 1280x800 @ 50 fps H.264 + AAC 48k stereo...", flush=True)
        for i, avi in enumerate(avis, 1):
            assert avi.exists() and avi.stat().st_size > 100_000, f"AVI missing/tiny: {avi}"
            seg = tmp / f"seg{i}.mp4"
            encode_clip(avi, seg)
            segs.append(seg)

        concat_txt = tmp / "concat.txt"
        concat_txt.write_text("".join(f"file '{s}'\n" for s in segs))
        subprocess.run(
            [
                "ffmpeg", "-v", "error", "-y",
                "-f", "concat", "-safe", "0", "-i", str(concat_txt),
                "-c", "copy", "-movflags", "+faststart",
                str(OUT_MP4),
            ],
            check=True,
        )

        final_info = probe(OUT_MP4)
        print("FINAL:", OUT_MP4, f"({OUT_MP4.stat().st_size / 1e6:.2f} MB)", flush=True)
        print(json.dumps({
            "duration": final_info["format"]["duration"],
            "streams": [
                {
                    "type": s["codec_type"],
                    "codec": s["codec_name"],
                    "width": s.get("width"),
                    "height": s.get("height"),
                    "r_frame_rate": s.get("r_frame_rate"),
                    "pix_fmt": s.get("pix_fmt"),
                    "sample_rate": s.get("sample_rate"),
                    "channels": s.get("channels"),
                }
                for s in final_info["streams"]
            ],
        }, indent=2), flush=True)

        vol = subprocess.run(
            ["ffmpeg", "-i", str(OUT_MP4), "-af", "volumedetect", "-f", "null", "-"],
            capture_output=True, text=True, check=True,
        )
        for line in vol.stderr.splitlines():
            if "volume:" in line:
                print("AUDIO:", line.strip(), flush=True)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
