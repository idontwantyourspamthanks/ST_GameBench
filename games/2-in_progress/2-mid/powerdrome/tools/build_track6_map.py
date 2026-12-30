#!/usr/bin/env python3
"""Generate native-style Powerdrome Track 6 (ESTORICA) mini-map sprite include.

Reads Champ6.Trk XZ centerline (76 segments) and renders a 112x84 4-bitplane
masked sprite matching Track 0..5's exact $11450 blitter format and P4.PCC palette:
  - 1 px red frame matching Track 0 (x=0..101, y=0..83)
  - 3D beveled track ribbon with directional lighting (idx 1/2/4/8/15)
  - Red start/finish line across segment 0 + checkered flag arrow from Track 0
Outputs:
  - patches/track6_map.s  (included by pd_payload.s, 5,922 B)
  - work/track6_sprite_preview.png
"""
from __future__ import annotations

import math
import struct
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
C6_PATH = ROOT / "work" / "amiga" / "Powerdrome" / "PDData" / "Champ6.Trk"
P4_PATH = ROOT / "build" / "game" / "AWK" / "P4.PCC"
OUT_ASM = ROOT / "patches" / "track6_map.s"
OUT_PNG = ROOT / "work" / "track6_sprite_preview.png"

W, H = 112, 84
WW = W // 16  # 7 words per row
HOT_X, HOT_Y = 51, 42
BOX_W, BOX_H = 102, 84  # matches Track 0 red frame (x=0..101, y=0..83)


def ste_to_rgb(wd: int) -> tuple[int, int, int]:
    def n(v: int) -> int:
        v4 = ((v & 7) << 1) | ((v >> 3) & 1)
        return (v4 << 4) | v4
    return n((wd >> 8) & 0xF), n((wd >> 4) & 0xF), n(wd & 0xF)


def load_track_xz(path: Path) -> np.ndarray:
    d = path.read_bytes()
    nseg, nvert = struct.unpack_from(">II", d, 0)
    # Check Track 6 layout (8 + 3*nvert*2)
    # Let's confirm: x[nvert], y[nvert], z[nvert] as big-endian int16
    xs = np.frombuffer(d, dtype=">i2", count=nvert, offset=8).astype(np.float64)
    ys = np.frombuffer(d, dtype=">i2", count=nvert, offset=8 + nvert * 2).astype(np.float64)
    zs = np.frombuffer(d, dtype=">i2", count=nvert, offset=8 + nvert * 4).astype(np.float64)
    # Average vertices per segment (4 verts/seg)
    v_per_seg = nvert // nseg
    pts = []
    for s in range(nseg):
        i0 = s * v_per_seg
        i1 = i0 + v_per_seg
        pts.append((float(xs[i0:i1].mean()), float(zs[i0:i1].mean())))
    return np.array(pts, dtype=np.float64)


def draw_checkered_arrow(idx: np.ndarray, msk: np.ndarray, cx: int, cy: int, up: bool = True) -> None:
    """Draw a compact native-style red arrow + checkered flag marker centered at (cx, cy)."""
    # Simple crisp 9x19 marker matching Track 0's silhouette:
    # arrow tip (top), checkered box (middle), red stem (bottom)
    dy_sign = -1 if up else 1
    # Stem / arrow
    for dy in range(-9, 10):
        y = cy + dy * dy_sign
        if not (1 <= y < BOX_H - 1):
            continue
        if dy <= -5:  # crisp pointed red arrowhead
            hw = 0 if dy <= -8 else (1 if dy == -7 else 2)
            for dx in range(-hw, hw + 1):
                x = cx + dx
                if 1 <= x < BOX_W - 1:
                    idx[y, x] = 3
                    msk[y, x] = 1
        elif dy == -4:
            for dx in range(-1, 2):
                x = cx + dx
                if 1 <= x < BOX_W - 1:
                    idx[y, x] = 3
                    msk[y, x] = 1
        elif dy >= 4 and dy <= 6:  # red bottom tail
            for dx in range(-1, 2):
                x = cx + dx
                if 1 <= x < BOX_W - 1:
                    idx[y, x] = 3
                    msk[y, x] = 1
    # Checkered box 9x7 around (cx, cy)
    for dy in range(-3, 4):
        for dx in range(-4, 5):
            x, y = cx + dx, cy + dy
            if not (1 <= x < BOX_W - 1 and 1 <= y < BOX_H - 1):
                continue
            if abs(dx) == 4 or abs(dy) == 3:
                idx[y, x] = 11  # dark outline
                msk[y, x] = 1
            else:
                cell = ((dx + 4) // 2 + (dy + 3) // 2) & 1
                if cell == 0:
                    idx[y, x] = 15  # white square
                    msk[y, x] = 1
                else:
                    idx[y, x] = 0   # black transparent square (matches Track 0!)
                    msk[y, x] = 0


def build_map():
    pts = load_track_xz(C6_PATH)
    # Match Track 0 orientation (X right, Z up -> screen Y = -Z)
    sx = pts[:, 0].copy()
    sy = -pts[:, 1].copy()
    xmin, xmax = sx.min(), sx.max()
    ymin, ymax = sy.min(), sy.max()
    tw = xmax - xmin
    th = ymax - ymin

    # Fit cleanly inside red box leaving margins for ribbon + start flag on left
    pad_l, pad_r, pad_t, pad_b = 22, 12, 9, 9
    avail_w = BOX_W - pad_l - pad_r
    avail_h = BOX_H - pad_t - pad_b
    scale = min(avail_w / tw, avail_h / th)
    cx = (xmin + xmax) * 0.5
    cy = (ymin + ymax) * 0.5
    ox = pad_l + avail_w * 0.5
    oy = pad_t + avail_h * 0.5
    px = (sx - cx) * scale + ox
    py = (sy - cy) * scale + oy
    screen_pts = np.stack([px, py], axis=1)

    # Render supersampled? Better: crisp integer pixel distance & bevel via normal!
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float64)
    n = len(screen_pts)

    # For each pixel inside box, find closest point on closed polyline and its segment tangent/side
    best_d2 = np.full((H, W), 1e18, dtype=np.float64)
    best_side = np.zeros((H, W), dtype=np.float64)
    best_nx = np.zeros((H, W), dtype=np.float64)
    best_ny = np.zeros((H, W), dtype=np.float64)

    # Compute signed area to orient normals consistently (inward vs outward)
    area = 0.0
    for i in range(n):
        j = (i + 1) % n
        area += screen_pts[i, 0] * screen_pts[j, 1] - screen_pts[j, 0] * screen_pts[i, 1]
    orient = 1.0 if area > 0 else -1.0  # >0 = CW in screen coords (Y down)

    for i in range(n):
        p0 = screen_pts[i]
        p1 = screen_pts[(i + 1) % n]
        vx, vy = p1[0] - p0[0], p1[1] - p0[1]
        seg_l2 = vx * vx + vy * vy
        if seg_l2 < 1e-6:
            continue
        t = ((xx - p0[0]) * vx + (yy - p0[1]) * vy) / seg_l2
        t = np.clip(t, 0.0, 1.0)
        qx = p0[0] + t * vx
        qy = p0[1] + t * vy
        dx = xx - qx
        dy = yy - qy
        d2 = dx * dx + dy * dy
        upd = d2 < best_d2
        best_d2[upd] = d2[upd]
        seg_len = math.sqrt(seg_l2)
        # Inward normal (pointing right of CW tangent)
        inx = -vy / seg_len * orient
        iny = vx / seg_len * orient
        # Signed distance along inward normal
        best_side[upd] = dx[upd] * inx + dy[upd] * iny
        best_nx[upd] = inx
        best_ny[upd] = iny

    dist = np.sqrt(best_d2)
    idx = np.zeros((H, W), dtype=np.uint8)
    msk = np.zeros((H, W), dtype=np.uint8)

    # Track ribbon geometry matching Track 0 thickness
    HALF_ROAD = 3.0
    HALF_OUTER = 5.2
    # Match Track 0 bevel lighting: faces pointing DOWN (+y) and slightly RIGHT (+x) are brightest!
    in_light = np.clip((best_nx * 0.25 + best_ny * 0.968), -1.0, 1.0)
    out_light = -in_light

    road_mask = dist <= HALF_ROAD
    wall_mask = (dist > HALF_ROAD) & (dist <= HALF_OUTER)

    # Draw road surface (dark grey idx 1 like Track 0)
    idx[road_mask] = 1
    msk[road_mask] = 1

    # Draw inner & outer bevel walls (lit = white/light grey, unlit = mid/dark grey)
    for is_inner in (True, False):
        side_sel = wall_mask & ((best_side >= 0) if is_inner else (best_side < 0))
        lval = in_light if is_inner else out_light
        # Quantize to P4 grey ramp: 1 (dark), 2 (mid-dark), 4 (mid-light), 8 (light), 15 (white)
        col = np.where(lval > 0.55, 15, np.where(lval > 0.2, 8, np.where(lval > -0.2, 4, np.where(lval > -0.55, 2, 1))))
        idx[side_sel] = col[side_sel]
        msk[side_sel] = 1

    # Red start/finish line across segment 0
    p0 = screen_pts[0]
    p1 = screen_pts[1]
    vx, vy = p1[0] - p0[0], p1[1] - p0[1]
    sl = math.hypot(vx, vy)
    tx, ty = vx / sl, vy / sl
    nx, ny = -ty * orient, tx * orient
    for s in np.linspace(-HALF_OUTER - 0.5, HALF_OUTER + 0.5, 40):
        for w_off in (-0.4, 0.4):
            rx = int(round(p0[0] + nx * s + tx * w_off))
            ry = int(round(p0[1] + ny * s + ty * w_off))
            if 1 <= rx < BOX_W - 1 and 1 <= ry < BOX_H - 1:
                idx[ry, rx] = 3
                msk[ry, rx] = 1

    # Checkered start/finish flag arrow just outside segment 0 (to the left)
    flag_x = max(8, int(round(p0[0] - 13)))
    flag_y = min(BOX_H - 12, max(12, int(round(p0[1]))))
    draw_checkered_arrow(idx, msk, flag_x, flag_y, up=(ty < 0))

    # Crisp 1-pixel red frame matching Track 0 (x=0..101, y=0..83)
    idx[0, :BOX_W] = 3; msk[0, :BOX_W] = 1
    idx[BOX_H - 1, :BOX_W] = 3; msk[BOX_H - 1, :BOX_W] = 1
    idx[:BOX_H, 0] = 3; msk[:BOX_H, 0] = 1
    idx[:BOX_H, BOX_W - 1] = 3; msk[:BOX_H, BOX_W - 1] = 1

    # Ensure strictly 0 where mask == 0 (except checkered box holes)
    idx[msk == 0] = 0

    # Save preview PNG using P4.PCC palette
    p4 = P4_PATH.read_bytes()
    pal = struct.unpack_from(">16H", p4, 2)
    prgb = np.array([ste_to_rgb(w) for w in pal], dtype=np.uint8)
    Image.fromarray(prgb[idx]).save(OUT_PNG)
    print(f"Saved preview -> {OUT_PNG}")

    # Encode 4-bitplane interleaved words & 1-bitplane mask matching $11450
    data_words: list[int] = []
    mask_words: list[int] = []
    for y in range(H):
        for wx in range(WW):
            p = [0, 0, 0, 0]
            mv = 0
            for b in range(16):
                ci = int(idx[y, wx * 16 + b])
                bit = 15 - b
                if int(msk[y, wx * 16 + b]):
                    mv |= (1 << bit)
                for pl in range(4):
                    if (ci >> pl) & 1:
                        p[pl] |= (1 << bit)
            data_words.extend(p)
            mask_words.append(mv)

    # Write assembly include (zero relocs; pointers filled at runtime by pd_track_map)
    lines = [
        "; Auto-generated by tools/build_track6_map.py from Champ6.Trk (ESTORICA)",
        "; Exact $11450 sprite descriptor layout: 112x84 4bpp interleaved + 1bpp mask",
        "                even",
        "t6_map_desc:",
        "                dc.l 0                  ; +$00: data ptr (patched PC-rel at runtime)",
        f"                dc.w {W},{H},{WW},0,4,0,0,0",
        "                dc.l 0                  ; +$14: mask ptr (patched PC-rel at runtime)",
        f"                dc.w {W},{H},{WW},0,1,0,0,0",
        f"                dc.b {HOT_X},{HOT_Y}              ; +$28: hotspot (x, y)",
        "                even",
        "",
        "t6_map_data:",
    ]
    for i in range(0, len(data_words), 16):
        chunk = ",".join(f"${w:04x}" for w in data_words[i : i + 16])
        lines.append(f"                dc.w {chunk}")
    lines.append("")
    lines.append("t6_map_mask:")
    for i in range(0, len(mask_words), 16):
        chunk = ",".join(f"${w:04x}" for w in mask_words[i : i + 16])
        lines.append(f"                dc.w {chunk}")
    lines.append("                even")
    OUT_ASM.write_text("\n".join(lines) + "\n")
    print(f"Wrote {OUT_ASM} ({len(data_words)*2} B data + {len(mask_words)*2} B mask + 42 B desc = {len(data_words)*2 + len(mask_words)*2 + 42} B)")


if __name__ == "__main__":
    build_map()
