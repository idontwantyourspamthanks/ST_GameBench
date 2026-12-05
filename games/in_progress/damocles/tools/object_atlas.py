#!/usr/bin/env python3
"""
Damocles (Mercenary II) — 3D Object & Interaction Panel Catalog Generator.

Parses all unique named objects from the master object table ($4bd10 -> 0x35700)
in work/ram_1mb.bin, decodes 3D vertices and ST 9-bit colored faces, resolves live
world placements ($6fa8/$63a8/$6ba8), classifies interactive / panel-bearing objects,
renders 4-angle (SE / SW / NE / NW) 320x200 turntable PNGs, and writes:
  - work/object_atlas/index.html
  - work/object_atlas/objects.json
"""

from __future__ import annotations

import argparse
import html
import json
import math
import re
import struct
import sys
from dataclasses import dataclass, field
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

GAME_DIR = Path(__file__).resolve().parents[1]
RAM_DUMP = GAME_DIR / "work" / "ram_1mb.bin"
OUT_DIR = GAME_DIR / "docs" / "object_atlas"
RENDERS_DIR = OUT_DIR / "renders"

sys.path.insert(0, str(Path(__file__).resolve().parent))
import planet_maps  # noqa: E402


def _u16(buf: bytes, off: int) -> int:
    return struct.unpack_from(">H", buf, off)[0]


def _s16(buf: bytes, off: int) -> int:
    return struct.unpack_from(">h", buf, off)[0]


def _u32(buf: bytes, off: int) -> int:
    return struct.unpack_from(">I", buf, off)[0]


def _st_rgb(c: int) -> tuple[int, int, int]:
    return (((c >> 8) & 7) * 255 // 7, ((c >> 4) & 7) * 255 // 7, (c & 7) * 255 // 7)


def _css_hex(rgb: tuple[int, int, int]) -> str:
    return f"#{rgb[0]:02x}{rgb[1]:02x}{rgb[2]:02x}"


def _parse_documents(ram: bytes) -> dict[int, list[dict[str, str]]]:
    """Parse all ptype=2 document streams from the $73500 offset table."""
    base = 0x73500
    docs: dict[int, list[dict[str, str]]] = {}
    for sub in range(0, 0x26, 2):
        off = _u16(ram, base + sub)
        addr = base + off
        if addr + 5 >= len(ram):
            continue
        length = _u16(ram, addr)
        raw = ram[addr + 5 : addr + 5 + length]
        pages: list[dict[str, str]] = []
        for chunk in raw.split(b"\x00"):
            txt = "".join(chr(b) if 32 <= b < 127 else " " for b in chunk)
            if not txt.strip():
                continue
            tab = txt[:8].strip() or f"PAGE {len(pages)+1}"
            body = " ".join(txt[8:].split())
            if not body:
                body = " ".join(txt.split())
            pages.append({"tab": tab, "text": body})
        docs[sub] = pages
    return docs


def _parse_panel_table(ram: bytes) -> dict[int, dict[str, object]]:
    """Parse the 29-entry 8-byte interaction panel table at $4d2c4."""
    docs = _parse_documents(ram)
    engine_names = {
        2: ("document_reader", ["PAGE UP / DOWN", "READ PAGES"], "Document / Page Reader ($4db9e -> $73500)."),
        3: ("detonator_timer", ["+ / - TIMER", "ENTER (ARM)"], "Countdown Arming Panel ($4d6a0): arms Explosive (oids 75..83)."),
        4: ("authors_console", ["+ / - SCROLL", "ENTER (EXECUTE)"], "Author's Control Console ($4d4d0 -> $4c8d2): toggles live system flags."),
        5: ("directory_browser", ["+ / - BROWSE", "READ ENTRY"], "A-to-Z Directory Browser ($4d506 -> $4d572)."),
        6: ("appliance_panel", ["ACTIVATE / TOGGLE"], "Interactive Appliance / Toggle Panel."),
    }
    preconditions = {
        101: "Requires boarding AUTHOR'S CHAIR (oid=14, $7a90 == $0e); fires message #$2a.",
        102: "Requires NOVAGEN SAFE unlocked ($7a60 != 0) via keypad.",
    }
    panels: dict[int, dict[str, object]] = {}
    q = 0x4D2C4
    while ram[q] != 0:
        oid = ram[q]
        ptype = ram[q + 1]
        sub_idx = ram[q + 2]
        c_dark = _u16(ram, q + 4) & 0x0777
        c_light = _u16(ram, q + 6) & 0x0777
        pname, ctrls, eng_sum = engine_names.get(ptype, (f"ptype_{ptype}", ["ACTIVATE"], f"Panel engine ptype={ptype}."))
        rec: dict[str, object] = {
            "oid": oid,
            "ptype": ptype,
            "sub_idx": f"0x{sub_idx:02x}",
            "panel_type": pname,
            "color_dark": f"0x{c_dark:03x}",
            "color_light": f"0x{c_light:03x}",
            "css_dark": _css_hex(_st_rgb(c_dark)),
            "css_light": _css_hex(_st_rgb(c_light)),
            "controls": list(ctrls),
            "summary": eng_sum,
        }
        if oid in preconditions:
            rec["precondition"] = preconditions[oid]
        if ptype == 2 and sub_idx in docs:
            rec["pages"] = docs[sub_idx]
        panels[oid] = rec
        q += 8
    return panels


def _bcd_price(w: int) -> int:
    # 4-nibble BCD * 1000 or direct BCD digits? In Damocles $0250 -> 250 or 2500 ECU
    val = 0
    for shift in (12, 8, 4, 0):
        nib = (w >> shift) & 0xF
        if nib > 9:
            return w
        val = val * 10 + nib
    return val * 10


def _slug(s: str, fallback: str) -> str:
    out = re.sub(r"[^a-z0-9]+", "_", s.lower()).strip("_")
    return out if out else fallback


# Known interaction-panel / boardable / UI-triggered objects in Damocles
INTERACTION_SPECS: dict[str, dict[str, object]] = {
    "AUTHOR'S CHAIR": {
        "panel_type": "boarding_trigger_chair",
        "controls": ["BOARD / SIT", "WISH ACTIVATION (w/ MAGIC CRYSTAL)", "AUTHOR'S HOUSE TELEMETRY"],
        "summary": "Boardable endgame/easter-egg chair in Author's House (Dion / Birmingham Island). Required to activate the Magic Crystal wish.",
    },
    "NOVAGEN SAFE": {
        "panel_type": "keypad_panel",
        "controls": ["0-9 KEYPAD", "ENTER (OPEN)", "* (RESET/CLEAR)"],
        "summary": "Wall/floor safe with numeric keypad panel (hdr=0x8009). Prompts 'ENTER' to open and '*' to reset.",
    },
    "TELEVISION": {
        "panel_type": "display_screen",
        "controls": ["CHANNEL / POWER (w/ TV CONTROL)", "COMET / NEWS BROADCAST"],
        "summary": "Interactive TV screen (hdr=0x8006) tuned to Eris broadcasts and comet news.",
    },
    "A TO Z COMPUTER": {
        "panel_type": "computer_terminal",
        "controls": ["KEYBOARD / COMMAND PROMPT", "DIRECTORY / FILES"],
        "summary": "Interactive A-to-Z information terminal.",
    },
    "AUTHORS COMPUTER": {
        "panel_type": "computer_terminal",
        "controls": ["KEYBOARD / SYSTEM CONSOLE", "DESTRUCTIBLE"],
        "summary": "Author's personal computer in Author's House; triggers security/president messages if removed or destroyed.",
    },
    "COMMUCAT CONSOLE": {
        "panel_type": "comms_console",
        "controls": ["TRANSMIT / RECEIVE", "MESSAGE LOG"],
        "summary": "Communications console for Gamma System messages.",
    },
    "TRANSPORTER a": {
        "panel_type": "transporter_pad",
        "controls": ["STEP ON PAD", "DESTINATION SELECT (0..9)"],
        "summary": "Fixed Transporter pad (oids 64..73 = Transporters 0..9) linking islands and planets.",
    },
    "NOVABOMB": {
        "panel_type": "detonator_device",
        "controls": ["4 CODED DETONATORS", "ARM / DETONATE"],
        "summary": "Primary NovaBomb device; requires the four coded detonators switched on to detonate.",
    },
    "ANTI-TIME BOMB": {
        "panel_type": "detonator_device",
        "controls": ["ARM / TIME-FREEZE TRIGGER"],
        "summary": "Anti-Time Bomb used to halt or reverse the Damocles comet countdown.",
    },
    "EXPLOSIVE": {
        "panel_type": "inventory_arm",
        "controls": ["SELECT IN INVENTORY -> ARM", "DROP / TIMER"],
        "summary": "Timed explosive armed from the inventory window.",
    },
    "EXPLOSIVE-ARMED!": {
        "panel_type": "active_timer",
        "controls": ["COUNTDOWN ACTIVE"],
        "summary": "Armed explosive state counting down to detonation.",
    },
    "CASH REGISTER": {
        "panel_type": "shop_terminal",
        "controls": ["BUY / SELL / TILL"],
        "summary": "Retail counter till / transaction terminal.",
    },
    "WALL PHONE": {
        "panel_type": "comms_panel",
        "controls": ["PICK UP / CALL"],
        "summary": "Interactive wall-mounted telephone.",
    },
    "TV CONTROL": {
        "panel_type": "remote_control",
        "controls": ["CHANNEL SWITCH"],
        "summary": "Remote control for Television sets.",
    },
    "C.B. RIG": {
        "panel_type": "comms_panel",
        "controls": ["TUNE / BROADCAST"],
        "summary": "Citizen's Band radio transceiver.",
    },
    "DATABANK": {
        "panel_type": "computer_terminal",
        "controls": ["QUERY / READ"],
        "summary": "Portable / fixed databank terminal.",
    },
}


@dataclass
class ObjectDef:
    oids: list[int]
    addr: int
    name: str
    hdr_type: str
    hdr_val: int
    price_ecu: int
    category: str
    verts: list[tuple[int, int, int]]
    faces: list[tuple[int, list[int]]]
    placements: list[dict[str, object]] = field(default_factory=list)
    interaction: dict[str, object] | None = None
    render_file: str = ""

    @property
    def primary_oid(self) -> int:
        return self.oids[0]


def _decode_mesh(ram: bytes, addr: int) -> tuple[str, int, list[tuple[int, int, int]], list[tuple[int, list[int]]]]:
    h = _u16(ram, addr)
    tint = 0
    if (h & 0x8000) and h < 0x8100:
        hdr_type = f"0x{h:04x}"
        if h in (0x8001, 0x8002, 0x8006, 0x8009):
            q = addr + 4
        elif h in (0x8007, 0x800b):
            q = addr + 2
        elif h == 0x8003:
            tint = _u16(ram, addr + 2)
            q = addr + 14 + _u16(ram, addr + 14)
        elif h == 0x8008:
            q = addr + 4 + _u16(ram, addr + 4)
        elif h == 0x800a:
            tint = _u16(ram, addr + 2)
            q = addr + 6 + _u16(ram, addr + 6)
        else:
            q = addr + 4
    else:
        hdr_type = "raw_verts"
        q = addr

    verts: list[tuple[int, int, int]] = []
    while q + 2 <= len(ram):
        vx = _s16(ram, q)
        if vx == -32768:
            q += 2
            break
        if q + 6 > len(ram):
            break
        vy, vz = _s16(ram, q + 2), _s16(ram, q + 4)
        verts.append((vx, vy, vz))
        q += 6
        if len(verts) > 512:
            break

    # Skip optional 2-byte zero pad between verts and faces if present
    if q + 2 <= len(ram) and _u16(ram, q) == 0:
        q += 2

    def _read_faces(start_q: int) -> list[tuple[int, list[int]]]:
        fq = start_q
        out: list[tuple[int, list[int]]] = []
        while fq + 2 <= len(ram):
            pcol = _u16(ram, fq)
            if pcol == 0:
                break
            if pcol == 0x8000:
                fq += 2
                continue
            fq += 2
            idxs: list[int] = []
            while fq < len(ram) and ram[fq] != 0:
                vi = (ram[fq] // 4) - 1
                if 0 <= vi < len(verts):
                    idxs.append(vi)
                fq += 1
            fq += 1  # skip 0 terminator
            if tint and hdr_type in ("0x8003", "0x800a"):
                pcol = tint
            if len(idxs) >= 3:
                out.append((pcol, idxs))
            if len(out) > 512:
                break
        return out

    faces = _read_faces(q)
    if not faces and verts:
        # Some meshes (e.g. INTERSTELLARSHIP, HI-FI) have a small normal/subpart header before faces
        for skip in range(2, 64, 2):
            if q + skip + 6 > len(ram):
                break
            cand_col = _u16(ram, q + skip)
            if 1 <= cand_col <= 0x0777:
                b0 = ram[q + skip + 2]
                if b0 != 0 and b0 % 4 == 0 and 1 <= (b0 // 4) <= len(verts):
                    faces = _read_faces(q + skip)
                    if faces:
                        break

    return hdr_type, h, verts, faces


def _classify(name: str, oids: list[int], hdr_type: str) -> tuple[str, dict[str, object] | None]:
    u = name.upper()
    if u in INTERACTION_SPECS:
        return "Interactive / Panel", dict(INTERACTION_SPECS[u])
    if any(oid in range(1, 14) for oid in oids) and "FUEL" not in u and "CHAIR" not in u:
        return "Vehicle / Boardable", {
            "panel_type": "vehicle_cockpit",
            "controls": ["BOARD (w/ KEY)", "FLIGHT / DRIVE CONTROLS", "HUD / AUTOPILOT"],
            "summary": "Boardable spacecraft or ground vehicle with full cockpit HUD & navigation controls.",
        }
    if "KEY" in u or u == "PASS":
        return "Key / Access", None
    if "BOMB" in u or "EXPLOSIVE" in u:
        return "Explosive / Bomb", INTERACTION_SPECS.get(u)
    if any(k in u for k in ("CHAIR", "DESK", "TABLE", "BENCH", "SETTEE", "BED", "CUPBOARD", "WARDROBE", "DRESSER", "BOOKCASE", "SIDEBOARD", "STOOL")):
        return "Furniture", None
    return "Item / Fixture", None


def parse_objects(ram: bytes) -> list[ObjectDef]:
    planets, _ = planet_maps.parse_gamma_system(ram)
    iid_to_info: dict[int, tuple[str, planet_maps.IslandRec]] = {}
    for pl in planets:
        for isl in pl.islands:
            iid_to_info[isl.iid] = (pl.name, isl)

    # Live world placements for slots 0..127
    slot_places: dict[int, list[dict[str, object]]] = {}
    for k in range(128):
        off4 = k * 4
        w0 = _u16(ram, 0x6FA8 + off4)
        w1 = _u16(ram, 0x6FAA + off4)
        gx = _u32(ram, 0x63A8 + off4) / 65536.0
        gz = _u32(ram, 0x6BA8 + off4) / 65536.0
        iid = w0 & 0xFF
        if w0 == 0 and w1 == 0 and gx == 0.0 and gz == 0.0:
            continue
        if iid in iid_to_info:
            pname, isl = iid_to_info[iid]
            sx = int(gx - isl.x0) & 15
            sy = int(gz - isl.z0) & 15
            slot_places.setdefault(k, []).append(
                {
                    "oid": k,
                    "planet": pname,
                    "island": isl.name,
                    "iid": iid,
                    "sector": f"{sx:02d}-{sy:02d}",
                    "gx": round(gx, 2),
                    "gz": round(gz, 2),
                    "flags": f"0x{w1:04x}",
                }
            )

    tbl = _u32(ram, 0x4BD10)
    by_addr: dict[int, list[tuple[int, str, int]]] = {}
    for oid in range(512):
        off = _u32(ram, tbl + oid * 4)
        if off == 0 or off > 0x100000:
            break
        addr = tbl + off
        if addr < 18 or addr >= len(ram):
            break
        raw_nm = ram[addr - 16 : addr]
        # Keep only printable named objects (skip unnamed room wall/fixture blocks)
        if not all(32 <= b < 127 for b in raw_nm):
            continue
        nm = " ".join(raw_nm.decode("ascii").split())
        if not nm or nm == "NULL":
            continue
        price = _bcd_price(_u16(ram, addr - 18))
        by_addr.setdefault(addr, []).append((oid, nm, price))

    panel_table = _parse_panel_table(ram)
    objs: list[ObjectDef] = []
    for idx, (addr, items) in enumerate(sorted(by_addr.items(), key=lambda kv: kv[1][0][0]), start=1):
        oids = [x[0] for x in items]
        nm = items[0][1]
        price = items[0][2]
        hdr_type, hdr_val, verts, faces = _decode_mesh(ram, addr)
        cat, inter = _classify(nm, oids, hdr_type)
        for oid in oids:
            if oid in panel_table:
                cat = "Interactive / Panel"
                merged = dict(panel_table[oid])
                if inter and "summary" in inter:
                    merged["notes"] = inter["summary"]
                inter = merged
                break
        places = []
        for oid in oids:
            places.extend(slot_places.get(oid, []))
        slug = _slug(nm, f"obj_{oids[0]}")
        objs.append(
            ObjectDef(
                oids=oids,
                addr=addr,
                name=nm,
                hdr_type=hdr_type,
                hdr_val=hdr_val,
                price_ecu=price,
                category=cat,
                verts=verts,
                faces=faces,
                placements=places,
                interaction=inter,
                render_file=f"o_{oids[0]:03d}_{slug}.png",
            )
        )
    return objs


def render_turntable(obj: ObjectDef, out_path: Path) -> None:
    W, H = 320, 200
    im = Image.new("RGB", (W, H), (14, 17, 23))
    draw = ImageDraw.Draw(im)
    font = ImageFont.load_default()

    # 2x2 quadrants: SE, SW, NE, NW
    angles = [
        ("SE", math.radians(45), math.radians(24)),
        ("SW", math.radians(135), math.radians(24)),
        ("NE", math.radians(-45), math.radians(24)),
        ("NW", math.radians(-135), math.radians(24)),
    ]
    pw, ph = 160, 100
    draw.line([(pw, 0), (pw, H)], fill=(38, 46, 62), width=1)
    draw.line([(0, ph), (W, ph)], fill=(38, 46, 62), width=1)

    if not obj.verts:
        draw.text((10, 10), "NO GEOMETRY", fill=(248, 113, 113), font=font)
        im.save(out_path)
        return

    xs = [v[0] for v in obj.verts]
    ys = [v[1] for v in obj.verts]
    zs = [v[2] for v in obj.verts]
    cx = (min(xs) + max(xs)) / 2.0
    cy = (min(ys) + max(ys)) / 2.0
    cz = (min(zs) + max(zs)) / 2.0
    cverts = [(x - cx, y - cy, z - cz) for x, y, z in obj.verts]
    rad = max(math.hypot(x, math.hypot(y, z)) for x, y, z in cverts) or 1.0
    scale = min(pw, ph) * 0.38 / rad

    for qidx, (lbl, yaw, pitch) in enumerate(angles):
        qx = (qidx % 2) * pw
        qy = (qidx // 2) * ph
        ox = qx + pw / 2.0
        oy = qy + ph / 2.0 + 4.0

        cyw, syw = math.cos(yaw), math.sin(yaw)
        cpt, spt = math.cos(pitch), math.sin(pitch)

        proj: list[tuple[float, float, float]] = []
        for x, y, z in cverts:
            xr = x * cyw + z * syw
            zr = -x * syw + z * cyw
            yr = y * cpt - zr * spt
            zz = y * spt + zr * cpt
            # Perspective-ish slight depth foreshortening
            sx = ox + xr * scale
            sy = oy - yr * scale
            proj.append((sx, sy, zz))

        draw.text((qx + 5, qy + 3), lbl, fill=(100, 116, 139), font=font)

        if obj.faces:
            # Painter's algorithm sort by average Z (far to near)
            ordered = sorted(
                obj.faces,
                key=lambda f: sum(proj[i][2] for i in f[1]) / len(f[1]),
            )
            for pcol, idxs in ordered:
                pts = [(proj[i][0], proj[i][1]) for i in idxs]
                rgb = _st_rgb(pcol & 0x0777)
                # Subtle edge contrast
                edge = (max(0, rgb[0] - 40), max(0, rgb[1] - 40), max(0, rgb[2] - 40))
                if edge == rgb:
                    edge = (min(255, rgb[0] + 40), min(255, rgb[1] + 40), min(255, rgb[2] + 40))
                draw.polygon(pts, fill=rgb, outline=edge)
        else:
            for sx, sy, _ in proj:
                draw.rectangle([sx - 1, sy - 1, sx + 1, sy + 1], fill=(148, 163, 184))

    im.save(out_path)


def write_outputs(objs: list[ObjectDef]) -> tuple[Path, Path]:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    total = len(objs)
    panel_cnt = sum(1 for o in objs if o.interaction is not None)
    cats = sorted({o.category for o in objs})
    cat_buttons = "\n        ".join(
        f'<button class="fbtn" data-cat="{html.escape(c)}">{html.escape(c)} ({sum(1 for o in objs if o.category == c)})</button>'
        for c in cats
    )

    cards = []
    json_list = []
    for o in objs:
        oid_str = f"#{o.oids[0]}" if len(o.oids) == 1 else f"#{o.oids[0]}..#{o.oids[-1]} ({len(o.oids)})"
        badges = [f'<span class="badge cat">{html.escape(o.category)}</span>']
        if o.interaction:
            badges.append(f'<span class="badge pan">{html.escape(str(o.interaction["panel_type"]).upper())}</span>')

        place_str = "Template / Shop / Interior"
        if o.placements:
            p0 = o.placements[0]
            place_str = f'{p0["planet"]} / {p0["island"]} {p0["sector"]}'
            if len(o.placements) > 1:
                place_str += f" (+{len(o.placements)-1})"

        inter_html = ""
        if o.interaction:
            ctrls = ", ".join(str(x) for x in o.interaction["controls"])  # type: ignore[index]
            swatches = ""
            if "css_dark" in o.interaction:
                cd = str(o.interaction["css_dark"])
                cl = str(o.interaction["css_light"])
                pt = o.interaction["ptype"]
                si = o.interaction["sub_idx"]
                swatches = (
                    f'<div class="panel-bar">'
                    f'<span class="swatch" style="background:{cd}" title="Dark {o.interaction["color_dark"]}"></span>'
                    f'<span class="swatch" style="background:{cl}" title="Light {o.interaction["color_light"]}"></span>'
                    f'<code>ptype={pt} sub={si}</code>'
                    f'</div>'
                )
            pre_html = ""
            if "precondition" in o.interaction:
                pre_html = f'<div class="precond"><strong>Precondition:</strong> {html.escape(str(o.interaction["precondition"]))}</div>'
            pages_html = ""
            if "pages" in o.interaction and o.interaction["pages"]:
                pages = o.interaction["pages"]  # type: ignore[assignment]
                pg_items = "".join(
                    f'<div class="pg"><span class="pg-tab">{html.escape(p["tab"])}</span> {html.escape(p["text"])}</div>'
                    for p in pages
                )
                pages_html = (
                    f'<details class="docbox"><summary>Read Document ({len(pages)} page(s))</summary>'
                    f'<div class="doc-pages" style="border-left:3px solid {o.interaction.get("css_light", "#38bdf8")};">{pg_items}</div></details>'
                )
            inter_html = (
                f'<div class="inter">{swatches}'
                f'<strong>Panel / Controls:</strong> {html.escape(ctrls)}<br>'
                f'<span class="muted">{html.escape(str(o.interaction["summary"]))}</span>'
                f'{pre_html}{pages_html}</div>'
            )

        sblob = f"{o.name} {o.category} {oid_str} {place_str} {o.hdr_type}".lower()
        cards.append(
            f"""
      <article class="card" data-cat="{html.escape(o.category)}" data-panel="{1 if o.interaction else 0}" data-search="{html.escape(sblob)}">
        <a href="renders/{html.escape(o.render_file)}" target="_blank">
          <img loading="lazy" src="renders/{html.escape(o.render_file)}" alt="{html.escape(o.name)}">
        </a>
        <div class="meta">
          <div class="title-row">
            <h3>{html.escape(o.name)}</h3>
            <div class="badges">{''.join(badges)}</div>
          </div>
          <dl>
            <div><dt>OID(s)</dt><dd>{html.escape(oid_str)}</dd></div>
            <div><dt>Price / Header</dt><dd>{o.price_ecu} ECU / {o.hdr_type}</dd></div>
            <div><dt>Geometry</dt><dd>{len(o.verts)}v / {len(o.faces)}f</dd></div>
            <div><dt>World Slot</dt><dd>{html.escape(place_str)}</dd></div>
          </dl>
          {inter_html}
        </div>
      </article>"""
        )

        xs = [v[0] for v in o.verts] or [0]
        ys = [v[1] for v in o.verts] or [0]
        zs = [v[2] for v in o.verts] or [0]
        json_list.append(
            {
                "name": o.name,
                "oids": o.oids,
                "ram_addr": f"0x{o.addr:06x}",
                "hdr_type": o.hdr_type,
                "hdr_val": f"0x{o.hdr_val:04x}",
                "price_ecu": o.price_ecu,
                "category": o.category,
                "vertices": len(o.verts),
                "faces": len(o.faces),
                "bbox": {"min": [min(xs), min(ys), min(zs)], "max": [max(xs), max(ys), max(zs)]},
                "placements": o.placements,
                "interaction": o.interaction,
                "render_file": f"renders/{o.render_file}",
            }
        )

    page = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Damocles — 3D Objects &amp; Interaction Panels ({total})</title>
<style>
  :root {{ --bg:#0e1116; --card:#171c24; --border:#2a3240; --text:#e6edf3; --muted:#94a3b8; --accent:#38bdf8; }}
  * {{ box-sizing:border-box; }}
  body {{ margin:0; font-family:system-ui,-apple-system,sans-serif; background:var(--bg); color:var(--text); }}
  header {{ position:sticky; top:0; z-index:10; background:#12161e; border-bottom:1px solid var(--border); padding:14px 20px; }}
  h1 {{ margin:0; font-size:20px; }}
  .stats {{ color:var(--muted); font-size:13px; margin-top:4px; }}
  .controls {{ display:flex; flex-wrap:wrap; gap:8px; margin-top:12px; align-items:center; }}
  input[type=search] {{ background:#0b0e13; color:var(--text); border:1px solid var(--border); border-radius:6px; padding:7px 11px; min-width:250px; font-size:13px; }}
  .fbtn {{ background:#1e2633; color:var(--text); border:1px solid var(--border); border-radius:6px; padding:6px 10px; cursor:pointer; font-size:12px; }}
  .fbtn.active {{ background:#0369a1; border-color:var(--accent); }}
  main {{ padding:18px 20px 48px; display:grid; grid-template-columns:repeat(auto-fill, minmax(340px, 1fr)); gap:16px; }}
  .card {{ background:var(--card); border:1px solid var(--border); border-radius:8px; overflow:hidden; display:flex; flex-direction:column; }}
  .card img {{ width:100%; height:auto; display:block; image-rendering:pixelated; background:#000; border-bottom:1px solid var(--border); }}
  .meta {{ padding:12px 14px; }}
  .title-row {{ display:flex; justify-content:space-between; align-items:flex-start; gap:8px; margin-bottom:10px; }}
  .title-row h3 {{ margin:0; font-size:15px; line-height:1.25; }}
  .badges {{ display:flex; flex-wrap:wrap; gap:4px; justify-content:flex-end; }}
  .badge {{ font-size:10px; font-weight:700; padding:2px 6px; border-radius:4px; white-space:nowrap; }}
  .badge.cat {{ background:#1e293b; color:#cbd5e1; }}
  .badge.pan {{ background:#0e7490; color:#cffafe; }}
  dl {{ margin:0; display:grid; grid-template-columns:1fr 1fr; gap:6px 12px; font-size:12px; }}
  dt {{ color:var(--muted); font-size:11px; }}
  dd {{ margin:0; font-family:ui-monospace,monospace; }}
  .inter {{ margin-top:10px; padding:8px 10px; background:#0f172a; border:1px solid #1e3a5f; border-radius:6px; font-size:12px; line-height:1.35; }}
  .panel-bar {{ display:flex; align-items:center; gap:6px; margin-bottom:6px; font-size:11px; color:#cbd5e1; }}
  .swatch {{ display:inline-block; width:14px; height:14px; border-radius:3px; border:1px solid #475569; }}
  .precond {{ margin-top:6px; color:#fbbf24; font-size:11px; }}
  .docbox {{ margin-top:8px; }}
  .docbox summary {{ cursor:pointer; color:#38bdf8; font-weight:600; font-size:12px; }}
  .doc-pages {{ margin-top:6px; padding-left:8px; display:flex; flex-direction:column; gap:6px; max-height:220px; overflow:auto; }}
  .pg {{ font-family:ui-monospace,monospace; font-size:11px; color:#e2e8f0; background:#090d16; padding:5px 7px; border-radius:4px; }}
  .pg-tab {{ color:#fbbf24; font-weight:700; margin-right:6px; }}
  .muted {{ color:var(--muted); }}
</style>
</head>
<body>
<header>
  <h1>Damocles — 3D Object &amp; Interaction Panel Contact Card</h1>
  <div class="stats">{total} unique named objects from $4bd10 | {panel_cnt} interactive / panel-bearing | <span id="visCount">{total}</span> shown | <a style="color:#38bdf8;" href="../atlas/index.html">Gamma Building Atlas</a></div>
  <div class="controls">
    <input id="q" type="search" placeholder="Search object name, OID, planet, panel...">
    <button class="fbtn active" data-cat="all">All ({total})</button>
    {cat_buttons}
    <button class="fbtn" id="btnPanel">Has Interaction Panel ({panel_cnt})</button>
  </div>
</header>
<main id="grid">{"".join(cards)}</main>
<script>
const cards = [...document.querySelectorAll('.card')];
const qEl = document.getElementById('q');
const visEl = document.getElementById('visCount');
const btnPanel = document.getElementById('btnPanel');
let curCat = 'all', onlyPanel = false;
function apply() {{
  const q = qEl.value.trim().toLowerCase();
  let shown = 0;
  for (const c of cards) {{
    const ok = (curCat === 'all' || c.dataset.cat === curCat)
      && (!onlyPanel || c.dataset.panel === '1')
      && (!q || c.dataset.search.includes(q));
    c.style.display = ok ? '' : 'none';
    if (ok) shown++;
  }}
  visEl.textContent = shown;
}}
document.querySelectorAll('.fbtn[data-cat]').forEach(b => b.addEventListener('click', () => {{
  document.querySelectorAll('.fbtn[data-cat]').forEach(x => x.classList.remove('active'));
  b.classList.add('active');
  curCat = b.dataset.cat;
  apply();
}}));
btnPanel.addEventListener('click', () => {{ onlyPanel = !onlyPanel; btnPanel.classList.toggle('active', onlyPanel); apply(); }});
qEl.addEventListener('input', apply);
</script>
</body>
</html>
"""
    html_path = OUT_DIR / "index.html"
    json_path = OUT_DIR / "objects.json"
    html_path.write_text(page, encoding="utf-8")
    json_path.write_text(json.dumps(json_list, indent=2), encoding="utf-8")
    return html_path, json_path


def main() -> int:
    ap = argparse.ArgumentParser(description="Extract and render all Damocles 3D objects")
    ap.add_argument("--html-only", action="store_true", help="Regenerate HTML/JSON without re-rendering PNGs")
    args = ap.parse_args()

    ram = RAM_DUMP.read_bytes()
    objs = parse_objects(ram)
    empty = [o.name for o in objs if not o.verts or not o.faces]
    print(f"Parsed {len(objs)} unique named objects ({len(empty)} without verts/faces).")
    if empty:
        print("  Empty:", empty[:10])

    if not args.html_only:
        RENDERS_DIR.mkdir(parents=True, exist_ok=True)
        for o in objs:
            render_turntable(o, RENDERS_DIR / o.render_file)

    html_path, json_path = write_outputs(objs)
    print(f"Wrote {html_path} and {json_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
