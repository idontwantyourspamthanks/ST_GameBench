#!/usr/bin/env python3
"""Deterministic visual and audio verification helpers for gamebench routes and CLI checks."""
from __future__ import annotations

import argparse
from hashlib import sha256
import json
import math
from pathlib import Path
import struct
import subprocess
import sys
import time
import wave

from PIL import Image, ImageChops, ImageDraw

Box = tuple[int, int, int, int]  # (x, y, w, h)


def _load_rgb(img_or_path: Image.Image | str | Path) -> Image.Image:
    if isinstance(img_or_path, Image.Image):
        return img_or_path.convert("RGB")
    with Image.open(img_or_path) as im:
        return im.convert("RGB")


def _crop_xywh(img: Image.Image, box: Box | None) -> Image.Image:
    if box is None:
        return img
    x, y, w, h = box
    if not (0 <= x < x + w <= img.width and 0 <= y < y + h <= img.height):
        raise ValueError(f"box {box} outside image size {img.size}")
    return img.crop((x, y, x + w, y + h))


def _changed_pixel_ratio(img_a: Image.Image, img_b: Image.Image) -> float:
    if img_a.size != img_b.size:
        raise ValueError(f"image size mismatch: {img_a.size} vs {img_b.size}")
    diff = ImageChops.difference(img_a, img_b)
    # Collapse RGB max-channel difference to a single grayscale image where 0 == identical pixel.
    r, g, b = diff.split()
    any_diff = ImageChops.lighter(ImageChops.lighter(r, g), b)
    hist = any_diff.histogram()
    total = img_a.width * img_a.height
    unchanged = hist[0] if hist else 0
    return (total - unchanged) / total if total else 0.0


def _mean_luma(img: Image.Image) -> float:
    # Rec.601 luma via PIL's fast C converter ("L" uses 299/587/114 weights).
    gray = img.convert("L")
    hist = gray.histogram()
    total = gray.width * gray.height
    if not total:
        return 0.0
    return sum(i * count for i, count in enumerate(hist)) / total


def analyze_frame_sequence(
    images: list[Image.Image | str | Path] | tuple[Image.Image | str | Path, ...],
    *,
    playfield_box: Box | None = None,
    hud_box: Box | None = None,
    min_motion_ratio: float = 0.001,
    max_flash_luma_jump: float = 80.0,
    black_luma_threshold: float = 5.0,
    require_motion: bool = True,
    require_hud_stable: bool = True,
    require_no_flash: bool = True,
) -> dict:
    """Analyze consecutive RGB frames for frozen playfield, HUD judder, and single-frame flashes."""
    if len(images) < 2:
        raise ValueError("analyze_frame_sequence requires at least 2 frames")

    frames = [_load_rgb(item) for item in images]
    playfields = [_crop_xywh(f, playfield_box) for f in frames]
    changed_ratios = [
        round(_changed_pixel_ratio(playfields[i], playfields[i + 1]), 6)
        for i in range(len(playfields) - 1)
    ]
    max_changed_ratio = max(changed_ratios) if changed_ratios else 0.0
    moving = max_changed_ratio >= min_motion_ratio
    frozen = not moving

    hud_hashes: list[str] = []
    hud_unique_hashes: int | None = None
    hud_stable: bool | None = None
    if hud_box is not None:
        for f in frames:
            crop = _crop_xywh(f, hud_box)
            hud_hashes.append(sha256(f"{crop.width}x{crop.height}:".encode() + crop.tobytes()).hexdigest())
        hud_unique_hashes = len(set(hud_hashes))
        hud_stable = hud_unique_hashes == 1

    lumas = [round(_mean_luma(p), 3) for p in playfields]
    flash_frames: list[int] = []
    for i, lum in enumerate(lumas):
        neighbors = []
        if i > 0:
            neighbors.append(lumas[i - 1])
        if i + 1 < len(lumas):
            neighbors.append(lumas[i + 1])
        blackout = lum <= black_luma_threshold and any(n >= 25.0 for n in neighbors)
        spike = (
            len(lumas) >= 3
            and 0 < i < len(lumas) - 1
            and abs(lum - 0.5 * (lumas[i - 1] + lumas[i + 1])) >= max_flash_luma_jump
        )
        if blackout or spike:
            flash_frames.append(i)

    failures: list[str] = []
    if require_motion and frozen:
        failures.append(f"frozen_playfield(max_changed_ratio={max_changed_ratio:.6f} < {min_motion_ratio})")
    if require_hud_stable and hud_box is not None and not hud_stable:
        failures.append(f"hud_unstable(unique_hashes={hud_unique_hashes})")
    if require_no_flash and flash_frames:
        failures.append(f"flash_frames({flash_frames})")

    return {
        "ok": len(failures) == 0,
        "frame_count": len(frames),
        "changed_ratios": changed_ratios,
        "max_changed_ratio": max_changed_ratio,
        "moving": moving,
        "frozen": frozen,
        "hud_unique_hashes": hud_unique_hashes,
        "hud_stable": hud_stable,
        "mean_luma": lumas,
        "flash_frames": flash_frames,
        "failures": failures,
    }


def check_route_burst(
    route,
    name: str,
    *,
    count: int = 6,
    interval: float = 0.05,
    playfield_box: Box | None = None,
    hud_box: Box | None = None,
    require_motion: bool = True,
    require_hud_stable: bool = True,
    require_no_flash: bool = True,
    min_motion_ratio: float = 0.001,
) -> dict:
    """Capture a burst of frames from a gameplay Route, persist PNGs, and assert stability/motion."""
    if count < 2:
        raise ValueError("count must be >= 2")
    images: list[Image.Image] = []
    for idx in range(1, count + 1):
        img = route.adapter.screenshot().convert("RGB")
        img.save(route.out / f"{name}-{idx}.png")
        images.append(img)
        if idx < count and interval > 0:
            time.sleep(interval)

    result = analyze_frame_sequence(
        images,
        playfield_box=playfield_box,
        hud_box=hud_box,
        min_motion_ratio=min_motion_ratio,
        require_motion=require_motion,
        require_hud_stable=require_hud_stable,
        require_no_flash=require_no_flash,
    )
    route.record("media_burst", name=name, **result)
    route.require(
        name,
        result["ok"],
        failures=result["failures"],
        max_changed_ratio=result["max_changed_ratio"],
        hud_stable=result["hud_stable"],
        flash_frames=result["flash_frames"],
    )
    return result


def make_comparison_sheet(
    pairs: list[tuple[str, Image.Image | str | Path, Image.Image | str | Path]],
    out_path: str | Path,
    *,
    gap: int = 8,
    header_h: int = 20,
    bg: tuple[int, int, int] = (24, 24, 24),
) -> Path:
    """Stitch [reference | capture] pairs vertically into a single side-by-side PNG contact sheet."""
    if not pairs:
        raise ValueError("pairs must be non-empty")

    rows: list[tuple[str, Image.Image, Image.Image]] = []
    max_w = 0
    total_h = gap
    for label, left_in, right_in in pairs:
        left = _load_rgb(left_in)
        right = _load_rgb(right_in)
        if right.height != left.height:
            new_w = max(1, round(right.width * (left.height / right.height)))
            right = right.resize((new_w, left.height), Image.Resampling.NEAREST)
        row_w = left.width + gap + right.width + 2 * gap
        max_w = max(max_w, row_w)
        total_h += header_h + left.height + gap
        rows.append((label, left, right))

    sheet = Image.new("RGB", (max_w, total_h), bg)
    draw = ImageDraw.Draw(sheet)
    y = gap
    for label, left, right in rows:
        draw.text((gap, y + 3), label, fill=(235, 235, 235))
        y += header_h
        sheet.paste(left, (gap, y))
        sheet.paste(right, (gap + left.width + gap, y))
        y += left.height + gap

    out = Path(out_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out)
    return out


def analyze_wav(
    wav_path: str | Path,
    *,
    min_rms: float = 0.003,
    max_dc_offset: float = 0.08,
    max_clip_ratio: float = 0.05,
    require_both_channels: bool = True,
    max_channel_imbalance_db: float = 18.0,
) -> dict:
    """Analyze a PCM WAV file (8-bit unsigned or 16-bit signed) for silence, clipping, DC bias, and stereo balance."""
    path = Path(wav_path)
    with wave.open(str(path), "rb") as wf:
        channels = wf.getnchannels()
        sampwidth = wf.getsampwidth()
        sample_rate = wf.getframerate()
        nframes = wf.getnframes()
        raw = wf.readframes(nframes)

    if channels < 1:
        raise ValueError(f"invalid channel count: {channels}")
    if sampwidth not in (1, 2):
        raise ValueError(f"unsupported PCM sample width: {sampwidth} bytes (expected 1 or 2)")

    duration_s = round(nframes / sample_rate, 4) if sample_rate else 0.0
    if nframes == 0:
        return {
            "ok": False,
            "failures": ["silent(empty_wav)"],
            "sample_rate": sample_rate,
            "channels": channels,
            "nframes": 0,
            "duration_s": duration_s,
            "rms": [0.0] * channels,
            "peak": [0.0] * channels,
            "dc_offset": [0.0] * channels,
            "clip_ratio": [0.0] * channels,
            "channel_imbalance_db": None,
        }

    total_samples = nframes * channels
    if sampwidth == 1:
        unpacked = struct.unpack(f"<{total_samples}B", raw)
        scale = 128.0
        bias = 128.0
    else:
        unpacked = struct.unpack(f"<{total_samples}h", raw)
        scale = 32768.0
        bias = 0.0

    sums = [0.0] * channels
    sq_sums = [0.0] * channels
    peaks = [0.0] * channels
    clips = [0] * channels

    for ch in range(channels):
        ch_vals = unpacked[ch::channels]
        s = 0.0
        sq = 0.0
        pk = 0.0
        cl = 0
        for raw_v in ch_vals:
            v = (raw_v - bias) / scale
            s += v
            sq += v * v
            av = abs(v)
            if av > pk:
                pk = av
            if av >= 0.99:
                cl += 1
        sums[ch] = s
        sq_sums[ch] = sq
        peaks[ch] = pk
        clips[ch] = cl

    rms = [math.sqrt(sq / nframes) for sq in sq_sums]
    dc_offset = [s / nframes for s in sums]
    clip_ratio = [cl / nframes for cl in clips]

    failures: list[str] = []
    max_rms = max(rms)
    min_ch_rms = min(rms)
    imbalance_db: float | None = None

    if max_rms < min_rms:
        failures.append(f"silent(max_rms={max_rms:.6f} < {min_rms})")
    for ch in range(channels):
        if clip_ratio[ch] > max_clip_ratio:
            failures.append(f"clipped(ch{ch}_ratio={clip_ratio[ch]:.4f} > {max_clip_ratio})")
        if abs(dc_offset[ch]) > max_dc_offset:
            failures.append(f"dc_biased(ch{ch}_dc={dc_offset[ch]:.4f})")

    if channels >= 2 and max_rms >= min_rms:
        if min_ch_rms <= 0.0:
            imbalance_db = 999.0
        else:
            imbalance_db = round(20.0 * math.log10(max_rms / min_ch_rms), 2)
        if require_both_channels:
            if min_ch_rms < min_rms:
                dead = [f"ch{ch}" for ch, r in enumerate(rms) if r < min_rms]
                failures.append(f"dead_channel({','.join(dead)})")
            elif imbalance_db > max_channel_imbalance_db:
                failures.append(f"channel_imbalance({imbalance_db:.2f}dB > {max_channel_imbalance_db}dB)")

    return {
        "ok": len(failures) == 0,
        "failures": failures,
        "sample_rate": sample_rate,
        "channels": channels,
        "nframes": nframes,
        "duration_s": duration_s,
        "rms": [round(r, 6) for r in rms],
        "peak": [round(p, 6) for p in peaks],
        "dc_offset": [round(d, 6) for d in dc_offset],
        "clip_ratio": [round(c, 6) for c in clip_ratio],
        "channel_imbalance_db": imbalance_db,
    }


def extract_wav(avi_path: str | Path, wav_path: str | Path, *, ffmpeg: str = "ffmpeg") -> Path:
    """Extract PCM 16-bit WAV audio from a Hatari AVI recording."""
    out = Path(wav_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [ffmpeg, "-y", "-i", str(avi_path), "-vn", "-acodec", "pcm_s16le", str(out)],
        check=True,
    )
    return out


def _parse_box(spec: str | None) -> Box | None:
    if not spec:
        return None
    parts = [int(p.strip()) for p in spec.split(",")]
    if len(parts) != 4:
        raise ValueError(f"box must be x,y,w,h (got {spec!r})")
    return (parts[0], parts[1], parts[2], parts[3])


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Gamebench deterministic visual & audio checks")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_frames = sub.add_parser("frames", help="Analyze consecutive PNG frames")
    p_frames.add_argument("images", nargs="+", help="Two or more PNG paths in chronological order")
    p_frames.add_argument("--playfield", help="x,y,w,h box for motion and flash checks")
    p_frames.add_argument("--hud", help="x,y,w,h box that must remain identical across frames")
    p_frames.add_argument("--min-motion-ratio", type=float, default=0.001)
    p_frames.add_argument("--allow-frozen", action="store_true")
    p_frames.add_argument("--allow-hud-change", action="store_true")
    p_frames.add_argument("--allow-flash", action="store_true")

    p_wav = sub.add_parser("wav", help="Analyze a PCM WAV audio capture")
    p_wav.add_argument("path", help="Path to PCM WAV file")
    p_wav.add_argument("--mono-ok", action="store_true", help="Do not fail on dead/imbalanced stereo channel")
    p_wav.add_argument("--min-rms", type=float, default=0.003)
    p_wav.add_argument("--max-clip", type=float, default=0.05)
    p_wav.add_argument("--max-dc", type=float, default=0.08)
    p_wav.add_argument("--max-imbalance-db", type=float, default=18.0)

    p_cmp = sub.add_parser("compare", help="Create a side-by-side [reference | capture] PNG sheet")
    p_cmp.add_argument("ref", help="Reference PNG path")
    p_cmp.add_argument("cap", help="Capture PNG path")
    p_cmp.add_argument("out", help="Output contact sheet PNG path")
    p_cmp.add_argument("--label", default="Reference | Capture")

    args = parser.parse_args(argv)
    if args.cmd == "frames":
        res = analyze_frame_sequence(
            args.images,
            playfield_box=_parse_box(args.playfield),
            hud_box=_parse_box(args.hud),
            min_motion_ratio=args.min_motion_ratio,
            require_motion=not args.allow_frozen,
            require_hud_stable=not args.allow_hud_change,
            require_no_flash=not args.allow_flash,
        )
        print(json.dumps(res, indent=2))
        return 0 if res["ok"] else 1

    if args.cmd == "wav":
        res = analyze_wav(
            args.path,
            min_rms=args.min_rms,
            max_dc_offset=args.max_dc,
            max_clip_ratio=args.max_clip,
            require_both_channels=not args.mono_ok,
            max_channel_imbalance_db=args.max_imbalance_db,
        )
        print(json.dumps(res, indent=2))
        return 0 if res["ok"] else 1

    if args.cmd == "compare":
        out = make_comparison_sheet([(args.label, args.ref, args.cap)], args.out)
        print(json.dumps({"ok": True, "out": str(out)}))
        return 0

    return 2


if __name__ == "__main__":
    raise SystemExit(main())
