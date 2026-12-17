#!/usr/bin/env python3
"""
Blender 5.0 Python script to procedurally build a high-quality, real-world-scale
PBR model of the Atari 520STFM (UK QWERTY, clean factory-fresh Atari grey).

Usage:
  blender --background --python resources/blender/atari-st/scripts/build_atari_520stfm.py
  blender --background --python resources/blender/atari-st/scripts/build_atari_520stfm.py -- --render-fast
  blender --background --python resources/blender/atari-st/scripts/build_atari_520stfm.py -- --render-final
"""

import argparse
import json
import math
import os
import sys
from pathlib import Path

import bpy
import bmesh
from mathutils import Euler, Matrix, Vector

SCRIPT_DIR = Path(__file__).resolve().parent
BASE_DIR = SCRIPT_DIR.parent
sys.path.insert(0, str(BASE_DIR.parent))
from hardware import Parts, frame_asset, material, subtract, mm
TEX_DIR = BASE_DIR / "textures"
RENDER_DIR = BASE_DIR / "renders"


# Real-world dimensions (meters)
W = 0.470
HALF_W = W * 0.5  # 0.235
D = 0.290
Y_FRONT = -0.120
Y_REAR = Y_FRONT + D

# Side profile stations measured from the front edge. Keep the keyboard
# origin and pitch fixed. The extra depth is behind the function keys.
U = 0.0188
KEY_DECK_Y0 = Y_FRONT
KEY_DECK_Y1 = -0.0105
KEY_DECK_Z0 = 0.025
DECK_SLOPE = math.radians(13)
DECK_TAN = math.tan(DECK_SLOPE)
FASCIA_END = 0.0305
REAR_START = 0.032
VENT_START = 0.057

# UK overhead photo, scaled at the fascia seam. The mould opening follows
# the key edges, including the curved front lip and shallower shear.
FK_LEFT = -.216
FK_FRONT, FK_BACK = -.009, .011
FK_STEP, FK_WIDTH = .0294, .0283
FK_SHEAR = .80
FK_CLEARANCE = .0008
RIDGE_Z = 0.063
PANEL_Y = Y_REAR - .006
PANEL_RISE = .0075

# Key grid origin (top-left of Row 1, Esc)
CAP_HEIGHT = .0102
CAP_INSET = .0012
CAP_TAPER = .00155
K_X0 = -0.2190
K_Y0 = -0.0170  # top edge of Row 1


def deck_z(y: float) -> float:
    return KEY_DECK_Z0 + (y - KEY_DECK_Y0) * DECK_TAN


def fascia_z(y: float) -> float:
    # Both sides of the joint terminate at the same height.
    return RIDGE_Z + min(0, y - (FASCIA_END - .0011)) * DECK_TAN


# ---------------------------------------------------------------------------
# Scene & Collection Helpers
# ---------------------------------------------------------------------------

def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def get_or_create_collection(name: str, parent=None):
    if name in bpy.data.collections:
        col = bpy.data.collections[name]
    else:
        col = bpy.data.collections.new(name)
        if parent is None:
            bpy.context.scene.collection.children.link(col)
        else:
            parent.children.link(col)
    return col


def link_obj(obj, col, parent=None):
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    col.objects.link(obj)
    if parent is not None:
        obj.parent = parent
    return obj


def make_mesh_obj(name: str, bm: bmesh.types.BMesh, col, parent=None, mat=None, bevel=0.0, bevel_segs=2, smooth=False):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    link_obj(obj, col, parent)

    if mat is not None:
        obj.data.materials.append(mat)

    if smooth:
        for p in mesh.polygons:
            p.use_smooth = True

    if bevel > 0.0:
        mod = obj.modifiers.new("Bevel", "BEVEL")
        mod.width = bevel
        mod.segments = bevel_segs
        mod.limit_method = "ANGLE"
        mod.angle_limit = math.radians(30.0)
        mod.harden_normals = False

    return obj


def add_box_bm(bm: bmesh.types.BMesh, x0, x1, y0, y1, z0, z1):
    verts = [
        bm.verts.new((x0, y0, z0)),
        bm.verts.new((x1, y0, z0)),
        bm.verts.new((x1, y1, z0)),
        bm.verts.new((x0, y1, z0)),
        bm.verts.new((x0, y0, z1)),
        bm.verts.new((x1, y0, z1)),
        bm.verts.new((x1, y1, z1)),
        bm.verts.new((x0, y1, z1)),
    ]
    faces = [
        (0, 3, 2, 1),  # bottom
        (4, 5, 6, 7),  # top
        (0, 1, 5, 4),  # front
        (1, 2, 6, 5),  # right
        (2, 3, 7, 6),  # rear
        (3, 0, 4, 7),  # left
    ]
    for f in faces:
        bm.faces.new([verts[i] for i in f])


# ---------------------------------------------------------------------------
# PBR Materials (Blender 5.0 Principled BSDF)
# ---------------------------------------------------------------------------

def load_image(filename: str, colorspace="sRGB"):
    path = str(TEX_DIR / filename)
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def setup_materials(model):
    badge = "badge" if model == "520STFM" else "badge_" + model.lower()
    mats = {}

    # 1. Chassis ABS: Clean factory-fresh Atari ST cool-warm light grey
    mat = bpy.data.materials.new("MAT_Chassis_ABS")
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    # Clean factory-fresh Atari grey (non-yellowed, neutral-warm medium-light grey)
    bsdf.inputs["Base Color"].default_value = (0.298, 0.309, 0.304, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Roughness"].default_value = 0.44
    bsdf.inputs["IOR"].default_value = 1.54
    bsdf.inputs["Specular IOR Level"].default_value = 0.50
    bsdf.inputs["Coat Weight"].default_value = 0.05
    bsdf.inputs["Coat Roughness"].default_value = 0.30

    tex_coord = nt.nodes.new("ShaderNodeTexCoord")
    # Fine molded ABS pebble grain
    vor = nt.nodes.new("ShaderNodeTexVoronoi")
    vor.inputs["Scale"].default_value = 1850.0
    vor.inputs["Randomness"].default_value = 0.85

    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 600.0
    noise.inputs["Detail"].default_value = 6.0
    noise.inputs["Roughness"].default_value = 0.65

    mix_grain = nt.nodes.new("ShaderNodeMix")
    mix_grain.data_type = "FLOAT"
    mix_grain.inputs["Factor"].default_value = 0.35

    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.075
    bump.inputs["Distance"].default_value = 0.00035

    # Subtle roughness variation
    r_noise = nt.nodes.new("ShaderNodeTexNoise")
    r_noise.inputs["Scale"].default_value = 45.0
    r_noise.inputs["Detail"].default_value = 3.0
    r_map = nt.nodes.new("ShaderNodeMapRange")
    r_map.inputs["From Min"].default_value = 0.3
    r_map.inputs["From Max"].default_value = 0.7
    r_map.inputs["To Min"].default_value = 0.40
    r_map.inputs["To Max"].default_value = 0.49

    nt.links.new(tex_coord.outputs["Object"], vor.inputs["Vector"])
    nt.links.new(tex_coord.outputs["Object"], noise.inputs["Vector"])
    nt.links.new(tex_coord.outputs["Object"], r_noise.inputs["Vector"])
    nt.links.new(vor.outputs["Distance"], mix_grain.inputs["A"])
    nt.links.new(noise.outputs["Fac"], mix_grain.inputs["B"])
    nt.links.new(mix_grain.outputs["Result"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(r_noise.outputs["Fac"], r_map.inputs["Value"])
    nt.links.new(r_map.outputs["Result"], bsdf.inputs["Roughness"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    mats["chassis"] = mat

    # 2. Keycap Base ABS (sides/skirts of keycaps - clean off-white)
    mat_kc_side = bpy.data.materials.new("MAT_Keycap_Side_ABS")
    nt = mat_kc_side.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.645, 0.630, 0.582, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.38
    bsdf.inputs["IOR"].default_value = 1.54
    bsdf.inputs["Specular IOR Level"].default_value = 0.52
    tc = nt.nodes.new("ShaderNodeTexCoord")
    ns = nt.nodes.new("ShaderNodeTexNoise")
    ns.inputs["Scale"].default_value = 1800.0
    ns.inputs["Detail"].default_value = 4.0
    bmp = nt.nodes.new("ShaderNodeBump")
    bmp.inputs["Strength"].default_value = 0.03
    bmp.inputs["Distance"].default_value = 0.0002
    nt.links.new(tc.outputs["Object"], ns.inputs["Vector"])
    nt.links.new(ns.outputs["Fac"], bmp.inputs["Height"])
    nt.links.new(bmp.outputs["Normal"], bsdf.inputs["Normal"])
    mats["keycap_side"] = mat_kc_side

    # 3. Keycap Top (UV mapped to keycaps_atlas.png)
    mat_kc_top = bpy.data.materials.new("MAT_Keycap_Top_ABS")
    nt = mat_kc_top.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.35
    bsdf.inputs["IOR"].default_value = 1.54
    bsdf.inputs["Specular IOR Level"].default_value = 0.52
    img_node = nt.nodes.new("ShaderNodeTexImage")
    img_node.image = load_image("keycaps_atlas.png", "sRGB")
    img_node.extension = "EXTEND"
    nt.links.new(img_node.outputs["Color"], bsdf.inputs["Base Color"])
    tc = nt.nodes.new("ShaderNodeTexCoord")
    ns = nt.nodes.new("ShaderNodeTexNoise")
    ns.inputs["Scale"].default_value = 1800.0
    ns.inputs["Detail"].default_value = 4.0
    bmp = nt.nodes.new("ShaderNodeBump")
    bmp.inputs["Strength"].default_value = 0.025
    bmp.inputs["Distance"].default_value = 0.0002
    nt.links.new(tc.outputs["Object"], ns.inputs["Vector"])
    nt.links.new(ns.outputs["Fac"], bmp.inputs["Height"])
    nt.links.new(bmp.outputs["Normal"], bsdf.inputs["Normal"])
    mats["keycap_top"] = mat_kc_top

    # 4. F-Key Side ABS (silver-grey)
    mat_fk_side = bpy.data.materials.new("MAT_FKey_Side_ABS")
    bsdf = mat_fk_side.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.305, 0.322, 0.318, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.42
    bsdf.inputs["IOR"].default_value = 1.54
    mats["fkey_side"] = mat_fk_side

    # 5. F-Key Top (UV mapped to fkeys_atlas.png)
    mat_fk_top = bpy.data.materials.new("MAT_FKey_Top_ABS")
    nt = mat_fk_top.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.40
    bsdf.inputs["IOR"].default_value = 1.54
    img_fk = nt.nodes.new("ShaderNodeTexImage")
    img_fk.image = load_image("fkeys_atlas.png", "sRGB")
    img_fk.extension = "EXTEND"
    nt.links.new(img_fk.outputs["Color"], bsdf.inputs["Base Color"])
    mats["fkey_top"] = mat_fk_top

    # 6. Brushed Aluminum Badge with Clear Soft-Plastic Laminate Topcoat
    mat_badge = bpy.data.materials.new("MAT_Badge_Metal")
    nt = mat_badge.node_tree
    bsdf = nt.nodes["Principled BSDF"]

    n_col = nt.nodes.new("ShaderNodeTexImage")
    n_col.image = load_image(f"{badge}_color.png", "sRGB")
    n_met = nt.nodes.new("ShaderNodeTexImage")
    n_met.image = load_image(f"{badge}_metallic.png", "Non-Color")
    n_rgh = nt.nodes.new("ShaderNodeTexImage")
    n_rgh.image = load_image(f"{badge}_roughness.png", "Non-Color")
    n_bmp = nt.nodes.new("ShaderNodeTexImage")
    n_bmp.image = load_image(f"{badge}_bump.png", "Non-Color")

    bmp = nt.nodes.new("ShaderNodeBump")
    bmp.inputs["Strength"].default_value = 0.16
    bmp.inputs["Distance"].default_value = 0.0004

    # Protective clear laminate over the foil and printed lettering
    # Satin foil has a directional reflection along the brushed grain.
    tangent = nt.nodes.new("ShaderNodeTangent")
    tangent.direction_type = 'UV_MAP'
    nt.links.new(tangent.outputs["Tangent"], bsdf.inputs["Tangent"])
    bsdf.inputs["Anisotropic"].default_value = .42
    bsdf.inputs["Coat Weight"].default_value = .12
    bsdf.inputs["Coat Roughness"].default_value = 0.19
    bsdf.inputs["Coat IOR"].default_value = 1.52

    tc_coat = nt.nodes.new("ShaderNodeTexCoord")
    ns_coat = nt.nodes.new("ShaderNodeTexNoise")
    ns_coat.inputs["Scale"].default_value = 35.0
    ns_coat.inputs["Detail"].default_value = 2.0
    bmp_coat = nt.nodes.new("ShaderNodeBump")
    bmp_coat.inputs["Strength"].default_value = 0.018
    bmp_coat.inputs["Distance"].default_value = 0.0003

    nt.links.new(n_col.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(n_met.outputs["Color"], bsdf.inputs["Metallic"])
    nt.links.new(n_rgh.outputs["Color"], bsdf.inputs["Roughness"])
    nt.links.new(n_bmp.outputs["Color"], bmp.inputs["Height"])
    nt.links.new(bmp.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(tc_coat.outputs["Object"], ns_coat.inputs["Vector"])
    nt.links.new(ns_coat.outputs["Fac"], bmp_coat.inputs["Height"])
    nt.links.new(bmp_coat.outputs["Normal"], bsdf.inputs["Coat Normal"])
    mats["badge"] = mat_badge

    # 7. Dark Interior Switch Plate & Vent Plenum
    mat_dark = bpy.data.materials.new("MAT_Dark_Interior")
    bsdf = mat_dark.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.012, 0.012, 0.012, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.72
    mats["dark_interior"] = mat_dark

    # 8. Matte Black Port Nylon/ABS (charcoal-black so pure-black pin holes read clearly)
    mat_port = bpy.data.materials.new("MAT_Port_Black_ABS")
    bsdf = mat_port.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.023, 0.023, 0.026, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.48
    bsdf.inputs["IOR"].default_value = 1.52
    mats["port_black"] = mat_port

    # Left-side connectors. Keep the deep black mouldings and recessed contacts
    # independent of the much brighter plating on the exposed rear D-subs.
    mats["socket_shell"] = material("MAT_Socket_Black_Nylon", (.005, .006, .008), .47, grain=.12)
    mats["socket_insert"] = material("MAT_Socket_Insulator", (.009, .011, .014), .62, grain=.16)
    mats["midi_contact"] = material("MAT_MIDI_Recessed_Contact", (.37, .36, .33), .59, 1)
    mats["cart_contact"] = material("MAT_Cartridge_Contact", (.61, .57, .49), .39, 1)
    mats["cart_shield"] = material("MAT_Cartridge_Shield", (.39, .40, .40), .56, 1)

    # 9. Stamped D-Sub Metal (realistic brushed galvanized steel with crisp highlights)
    mat_metal = bpy.data.materials.new("MAT_DSub_Metal")
    nt_m = mat_metal.node_tree
    bsdf = nt_m.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.70, 0.72, 0.74, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.98
    bsdf.inputs["Roughness"].default_value = 0.24
    tc_m = nt_m.nodes.new("ShaderNodeTexCoord")
    ns_m = nt_m.nodes.new("ShaderNodeTexNoise")
    ns_m.inputs["Scale"].default_value = 240.0
    ns_m.inputs["Detail"].default_value = 4.0
    bmp_m = nt_m.nodes.new("ShaderNodeBump")
    bmp_m.inputs["Strength"].default_value = 0.04
    bmp_m.inputs["Distance"].default_value = 0.0002
    nt_m.links.new(tc_m.outputs["Object"], ns_m.inputs["Vector"])
    nt_m.links.new(ns_m.outputs["Fac"], bmp_m.inputs["Height"])
    nt_m.links.new(bmp_m.outputs["Normal"], bsdf.inputs["Normal"])
    mats["metal"] = mat_metal

    # 10. Gold/Brass Contact Pins
    mat_gold = bpy.data.materials.new("MAT_Pin_Gold")
    bsdf = mat_gold.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.85, 0.68, 0.28, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.98
    bsdf.inputs["Roughness"].default_value = 0.25
    mats["gold"] = mat_gold

    # 11. Rubber Feet
    mat_rubber = bpy.data.materials.new("MAT_Rubber_Foot")
    bsdf = mat_rubber.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.035, 0.035, 0.035, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.85
    mats["rubber"] = mat_rubber

    # 12. Off-White Switch / Reset Button
    mat_sw = bpy.data.materials.new("MAT_Switch_White")
    bsdf = mat_sw.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.62, 0.62, 0.59, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.36
    mats["switch_white"] = mat_sw

    # 13. LEDs (glossy dark-tinted translucent acrylic, unlit by default)
    for key, col in [("led_green", (0.05, 0.32, 0.09, 1.0)), ("led_amber", (0.38, 0.16, 0.02, 1.0))]:
        m_led = bpy.data.materials.new(f"MAT_{key.upper()}")
        bsdf = m_led.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = col
        bsdf.inputs["Roughness"].default_value = 0.10
        bsdf.inputs["IOR"].default_value = 1.49
        bsdf.inputs["Transmission Weight"].default_value = 0.16
        bsdf.inputs["Emission Color"].default_value = col
        bsdf.inputs["Emission Strength"].default_value = 0.0  # Clean unlit studio look
        mats[key] = m_led

    return mats


# ---------------------------------------------------------------------------
# 1. Chassis & Vents
# ---------------------------------------------------------------------------

def rear_layout(ste):
    """Panel centres and cutout sizes in mm. Positive X is left in rear view."""
    # UK STFM photographs: iansretromuseum.co.uk/computers/ataristfm/
    xs = (175,112,52,4,-36,-76,-128,-176,-212) if ste else (
          178,117,64,29,-8,-49,-87,-147,-180)
    ports = dict(zip(("Modem", "Printer", "Hard Disk", "Floppy Disk", "Television",
                      "Monitor", "Switch", "Power", "Reset"), xs))
    sizes = [(13.6,56,13), (13.6,56,13), (13.6,47,13), (16,18,18),
             (13,10,10), (15.5,17,17), (25 if ste else 23,27,7),
             (20.75,31,19), (11.5,6.5,6.5)]
    layout = {name: (x, *size) for (name,x), size in zip(ports.items(), sizes)}
    if ste:
        layout.update(R=(-120,10,10,10), L=(-136,10,10,10))
    return layout


def rear_legends(p, layout, plastic):
    """Low relief moulded into the rear wall."""
    for label, (x, z, w, h) in layout.items():
        if label == "Switch" and "L" in layout:
            continue
        label_z = 17 if label in ("L", "R") else 4.95
        legend = p.stamp("Power" if label == "Switch" else label,
                         (x,114,label_z), 3.25, plastic, rear=True)
        legend.data.extrude = .00018
        legend.data.bevel_depth = .000055

    def mark(label, paths, height=26):
        cx = layout[label][0]
        for path in paths:
            line = p.cable(label + " emblem",
                           [(cx-.78*x,114.05,height+.68*z) for x,z in path], .185, plastic)
            line.data.resolution_u = 1
            for point in line.data.splines[0].bezier_points:
                point.handle_left_type = point.handle_right_type = "VECTOR"

    cube = [[(-2.6,1),(0,3.2),(2.6,1),(0,-1.2),(-2.6,1),(-2.6,-1.3),
             (0,-3.5),(2.6,-1.3),(2.6,1)], [(0,-1.2),(0,-3.5)]]
    mark("Modem", [[(-3,2),(-2,3),(-.6,1.6),(-1.4,.8),(.8,-1.4),(1.6,-.6),
                     (3,-2),(2,-3),(-.8,-1.4),(-3,2)]])
    mark("Printer", [[(-3,1),(-3,-.4),(1,-3.6),(3,-2),(3,-.6),(1,-2.2),(-3,1),
                       (-1.8,2),(-1.8,3.6)], [(1,-2.2),(1,-3.6)],
                     [(2,-1.3),(2,.2),(3,1)]])
    mark("Hard Disk", cube)
    mark("Floppy Disk", cube + [[(-1.6,1),(-.2,2.2)]], 28)
    mark("Television", cube + [[(0,3),(-1,5)],[(0,3),(1,5)]], 25.4)
    mark("Monitor", cube, 27.5)
    mark("Reset", [[(-3,-2),(0,2),(1,2),(-2,-2),(-3,-2)], [(-.8,-2),(2.2,2)]])
    mark("Power", [[(i*.5, .9*math.sin(i*math.pi/8)) for i in range(-8,9)]], 8.5)
    sx, sz, _, _ = layout["Switch"]
    for dx, symbol in [(11,"O"), (-11,"I")]:
        p.stamp(symbol, (sx+dx,114,sz-6.4), 4, plastic, rear=True)


def build_chassis_and_vents(root, cols, mats, ste):
    c_chas = cols["Chassis"]
    c_vent = cols["Vents"]

    # --- B. Rear vent and drive housing ---
    bm_rear = bmesh.new()
    y_r0, y_r1 = REAR_START, Y_REAR
    z_bot = .011
    z_top_r = RIDGE_Z

    ux = [-HALF_W, -0.220, 0.220, HALF_W]
    # Flat land on the rear side of the seam, followed by the vent bank.
    uy_arc = [y_r0, .033, .034, .035]
    uz_arc = [RIDGE_Z] * len(uy_arc)

    arc_v = {}
    for ix, xv in enumerate(ux):
        for ia, (yv, zv) in enumerate(zip(uy_arc, uz_arc)):
            arc_v[(ix, ia)] = bm_rear.verts.new((xv, yv, zv))
    for ix in range(3):
        for ia in range(len(uy_arc) - 1):
            f = bm_rear.faces.new([arc_v[(ix, ia)], arc_v[(ix + 1, ia)], arc_v[(ix + 1, ia + 1)], arc_v[(ix, ia + 1)]])
            f.smooth = True

    uy = [uy_arc[-1], VENT_START, y_r1]
    uz = [RIDGE_Z] * 3
    top_u = {}
    for ix, xv in enumerate(ux):
        top_u[(ix, 0)] = arc_v[(ix, len(uy_arc) - 1)]
        for iy in (1, 2):
            top_u[(ix, iy)] = bm_rear.verts.new((xv, uy[iy], uz[iy]))

    for ix in range(3):
        for iy in range(2):
            if not (ix == 1 and iy == 1):
                bm_rear.faces.new([top_u[(ix, iy)], top_u[(ix + 1, iy)], top_u[(ix + 1, iy + 1)], top_u[(ix, iy + 1)]])

    z_plenum = RIDGE_Z - .012
    vi_11 = bm_rear.verts.new((-0.220, VENT_START, z_plenum))
    vi_21 = bm_rear.verts.new((0.220, VENT_START, z_plenum))
    vi_12 = bm_rear.verts.new((-0.220, y_r1, z_plenum))
    vi_22 = bm_rear.verts.new((0.220, y_r1, z_plenum))
    bm_rear.faces.new([top_u[(1, 1)], top_u[(2, 1)], vi_21, vi_11])
    bm_rear.faces.new([top_u[(1, 2)], top_u[(1, 1)], vi_11, vi_12])
    bm_rear.faces.new([top_u[(2, 1)], top_u[(2, 2)], vi_22, vi_21])

    # Front wall of the drive housing
    vf_bl = bm_rear.verts.new((-HALF_W, y_r0, 0.011))
    vf_bm1 = bm_rear.verts.new((-0.220, y_r0, 0.011))
    vf_bm2 = bm_rear.verts.new((0.220, y_r0, 0.011))
    vf_br = bm_rear.verts.new((HALF_W, y_r0, 0.011))
    bm_rear.faces.new([vf_bl, vf_bm1, arc_v[(1, 0)], arc_v[(0, 0)]])
    bm_rear.faces.new([vf_bm1, vf_bm2, arc_v[(2, 0)], arc_v[(1, 0)]])
    bm_rear.faces.new([vf_bm2, vf_br, arc_v[(3, 0)], arc_v[(2, 0)]])

    # Left outer wall (X = -0.235) with MIDI/Cartridge bay cutout (Y: 0.052..0.164, Z: 0.002..0.021)
    # Plus matching rear-left corner leg (Y: 0.164..0.170, Z: 0.002..0.021)
    vl_01 = bm_rear.verts.new((-HALF_W, 0.052, 0.002))
    vl_02 = bm_rear.verts.new((-HALF_W, 0.052, 0.021))
    vl_04 = bm_rear.verts.new((-HALF_W, 0.164, 0.021))
    vl_r_top = bm_rear.verts.new((-HALF_W, y_r1, 0.021))
    vl_r_bot = bm_rear.verts.new((-HALF_W, y_r1, 0.002))
    vl_r_fbot = bm_rear.verts.new((-HALF_W, 0.164, 0.002))
    vl_f_bot = bm_rear.verts.new((-HALF_W, 0.036, 0.002))
    bm_rear.faces.new([vl_f_bot, vl_01, vl_02, vf_bl])
    # Connect left side wall seamlessly up to arc_v[(0, ...)] and top_u[(0, ...)]
    bm_rear.faces.new([vf_bl, vl_02, arc_v[(0, 3)], arc_v[(0, 2)], arc_v[(0, 1)], arc_v[(0, 0)]])
    bm_rear.faces.new([vl_02, vl_04, vl_r_top, top_u[(0, 2)], top_u[(0, 1)], arc_v[(0, 3)]])
    # Rear-left corner leg outer face (Y: 0.164..0.170, Z: 0.002..0.021)
    bm_rear.faces.new([vl_r_fbot, vl_r_bot, vl_r_top, vl_04])

    # Stepped Left Bay Interior:
    # - Front pillar inner face at X=-0.229 (Y: 0.052)
    # - Deep Cartridge alcove (Y: 0.052..0.112, recessed to X=-0.214, Z: 0.002..0.021)
    # - MIDI port face (Y: 0.112..0.164, at X=-0.229 with REAL OPEN CUTOUTS for both 5-pin MIDI ports!)
    # - Rear-left corner leg inner/rear faces (Y: 0.164..0.170)
    x_mid = -0.229
    x_cart = -0.214
    vc_f_o = bm_rear.verts.new((x_mid, 0.052, 0.002))
    vc_f_ot = bm_rear.verts.new((x_mid, 0.052, 0.021))
    vc_f_i = bm_rear.verts.new((x_cart, 0.052, 0.002))
    vc_f_it = bm_rear.verts.new((x_cart, 0.052, 0.021))
    vc_b_i = bm_rear.verts.new((x_cart, 0.112, 0.002))
    vc_b_it = bm_rear.verts.new((x_cart, 0.112, 0.021))
    vc_b_o = bm_rear.verts.new((x_mid, 0.112, 0.002))
    vc_b_ot = bm_rear.verts.new((x_mid, 0.112, 0.021))
    vc_r_o = bm_rear.verts.new((x_mid, 0.164, 0.002))
    vc_r_ot = bm_rear.verts.new((x_mid, 0.164, 0.021))
    vc_r_in = bm_rear.verts.new((-0.220, y_r1, 0.002))
    vc_r_o_back = bm_rear.verts.new((x_mid, y_r1, 0.002))
    vc_r_ot_back = bm_rear.verts.new((x_mid, y_r1, 0.021))

    # Front pillar step + ceiling overhang
    bm_rear.faces.new([vl_01, vc_f_o, vc_f_ot, vl_02])
    bm_rear.faces.new([vl_02, vc_f_ot, vc_b_ot, vc_r_ot, vl_04])
    # Deep Cartridge alcove walls (front, back, inner backplate, floor, ceiling)
    bm_rear.faces.new([vc_f_o, vc_f_i, vc_f_it, vc_f_ot])
    bm_rear.faces.new([vc_f_i, vc_b_i, vc_b_it, vc_f_it])
    bm_rear.faces.new([vc_b_i, vc_b_o, vc_b_ot, vc_b_it])
    bm_rear.faces.new([vc_f_ot, vc_f_it, vc_b_it, vc_b_ot])
    bm_rear.faces.new([vc_f_o, vc_b_o, vc_b_i, vc_f_i])

    # MIDI section face at X = -0.229 (Y: 0.112..0.164, Z: 0.002..0.021) with REAL OPEN CUTOUTS
    m_ys = [0.112, 0.1195, 0.1325, 0.1425, 0.1555, 0.164]
    m_zs = [0.002, 0.0070, 0.0200, 0.021]
    def is_midi_hole(iy, iz):
        return (iy in (1, 3)) and (iz == 1)
    mg = {}
    for iy, yv in enumerate(m_ys):
        for iz, zv in enumerate(m_zs):
            mg[(iy, iz)] = bm_rear.verts.new((x_mid, yv, zv))
    for iy in range(len(m_ys) - 1):
        for iz in range(len(m_zs) - 1):
            if not is_midi_hole(iy, iz):
                bm_rear.faces.new([mg[(iy, iz)], mg[(iy + 1, iz)], mg[(iy + 1, iz + 1)], mg[(iy, iz + 1)]])

    # Rear-left corner leg (Y: 0.164..0.170, X: -0.235..-0.229) & solid convex-quad rear-left cap
    bm_rear.faces.new([vl_r_fbot, vc_r_o, vc_r_ot, vl_04])  # front inner step of rear-left leg
    bm_rear.faces.new([vc_r_o, vc_r_o_back, vc_r_ot_back, vc_r_ot])  # inner face of leg
    bm_rear.faces.new([vl_r_bot, vc_r_o_back, vc_r_ot_back, vl_r_top])  # lower-outer rear cap (X:-0.235..-0.229)
    vc_r_in_mid = bm_rear.verts.new((-0.220, y_r1, 0.021))
    vc_r_top_mid = bm_rear.verts.new((x_mid, y_r1, z_top_r))
    bm_rear.faces.new([vc_r_o_back, vc_r_in, vc_r_in_mid, vc_r_ot_back])  # lower-inner rear cap (X:-0.229..-0.220)
    bm_rear.faces.new([vl_r_top, vc_r_ot_back, vc_r_top_mid, top_u[(0, 2)]])  # upper-outer rear cap
    bm_rear.faces.new([vc_r_ot_back, vc_r_in_mid, top_u[(1, 2)], vc_r_top_mid])  # upper-inner rear cap

    # Right outer wall (X = +0.235) with Floppy Drive opening (Y: 0.040..0.142, Z: 0.024..0.049)
    r_ys = [y_r0, 0.040, VENT_START, 0.142, y_r1]
    r_zs = [z_bot, 0.024, 0.049]
    vr_out = {}
    for iy, yv in enumerate(r_ys):
        for iz, zv in enumerate(r_zs):
            if iy == 0 and iz == 0:
                vr_out[(iy, iz)] = bm_rear.verts.new((HALF_W, 0.036, z_bot))
            else:
                vr_out[(iy, iz)] = bm_rear.verts.new((HALF_W, yv, zv))
    vr_out[(0, 1)] = vf_br
    vr_out[(0, 3)] = arc_v[(3, 0)]
    vr_out[(2, 3)] = top_u[(3, 1)]
    vr_out[(4, 3)] = top_u[(3, 2)]
    vr_out[(1, 3)] = bm_rear.verts.new((HALF_W, 0.040, RIDGE_Z))
    vr_out[(3, 3)] = bm_rear.verts.new((HALF_W, 0.142, RIDGE_Z))
    r_solid = [(iy, iz) for iy in range(4) for iz in range(3) if not (1 <= iy <= 2 and iz == 1)]
    for iy, iz in r_solid:
        if iy == 0 and iz == 2:
            bm_rear.faces.new([vr_out[(0, 2)], vr_out[(1, 2)], vr_out[(1, 3)], arc_v[(3, 3)], arc_v[(3, 2)], arc_v[(3, 1)], arc_v[(3, 0)]])
        else:
            bm_rear.faces.new([vr_out[(iy, iz)], vr_out[(iy + 1, iz)], vr_out[(iy + 1, iz + 1)], vr_out[(iy, iz + 1)]])
    vr_in = {
        (1, 1): bm_rear.verts.new((0.220, 0.040, 0.024)),
        (3, 1): bm_rear.verts.new((0.220, 0.142, 0.024)),
        (1, 2): bm_rear.verts.new((0.220, 0.040, 0.049)),
        (3, 2): bm_rear.verts.new((0.220, 0.142, 0.049)),
    }
    bm_rear.faces.new([vr_out[(1, 1)], vr_in[(1, 1)], vr_in[(1, 2)], vr_out[(1, 2)]])
    bm_rear.faces.new([vr_out[(3, 2)], vr_in[(3, 2)], vr_in[(3, 1)], vr_out[(3, 1)]])
    bm_rear.faces.new([vr_out[(1, 1)], vr_out[(3, 1)], vr_in[(3, 1)], vr_in[(1, 1)]])
    bm_rear.faces.new([vr_out[(3, 2)], vr_out[(1, 2)], vr_in[(1, 2)], vr_in[(3, 2)]])
    bm_rear.faces.new([vr_out[(4, 0)], bm_rear.verts.new((0.220, y_r1, z_bot)), top_u[(2, 2)], top_u[(3, 2)]])

    # Close the return from the recessed rear panel to the housing sides.
    walls = Parts(root, c_chas)
    for x in (-221,221):
        walls.box("Panel return",(x,166.8,28),(2,6,47),mats["chassis"],.2)

    # Recessed Rear I/O Panel (Y = 0.164) as a clean 2D (X, Z) grid with REAL OPEN CUTOUTS!
    layout = rear_layout(ste)
    io_holes = [((x-w/2)/1000, (x+w/2)/1000, PANEL_RISE+(z-h/2)/1000, PANEL_RISE+(z+h/2)/1000)
                for x,z,w,h in layout.values()]
    io_xs = sorted({-.220, .220}.union(*(hole[:2] for hole in io_holes)))
    io_zs = sorted({.002, z_plenum}.union(*(hole[2:] for hole in io_holes)))

    def is_io_hole(ix, iz):
        cx = 0.5 * (io_xs[ix] + io_xs[ix + 1])
        cz = 0.5 * (io_zs[iz] + io_zs[iz + 1])
        for hx0, hx1, hz0, hz1 in io_holes:
            if hx0 < cx < hx1 and hz0 < cz < hz1:
                return True
        return False

    io_f = {}
    io_b = {}
    for ix, xv in enumerate(io_xs):
        for iz, zv in enumerate(io_zs):
            io_f[(ix, iz)] = bm_rear.verts.new((xv, PANEL_Y, zv))
            io_b[(ix, iz)] = bm_rear.verts.new((xv, PANEL_Y-.003, zv))

    for ix in range(len(io_xs) - 1):
        for iz in range(len(io_zs) - 1):
            if not is_io_hole(ix, iz):
                bm_rear.faces.new([io_f[(ix, iz)], io_f[(ix + 1, iz)], io_f[(ix + 1, iz + 1)], io_f[(ix, iz + 1)]])
                if ix > 0 and is_io_hole(ix - 1, iz):
                    bm_rear.faces.new([io_b[(ix, iz)], io_f[(ix, iz)], io_f[(ix, iz + 1)], io_b[(ix, iz + 1)]])
                if ix < len(io_xs) - 2 and is_io_hole(ix + 1, iz):
                    bm_rear.faces.new([io_f[(ix + 1, iz)], io_b[(ix + 1, iz)], io_b[(ix + 1, iz + 1)], io_f[(ix + 1, iz + 1)]])
                if iz > 0 and is_io_hole(ix, iz - 1):
                    bm_rear.faces.new([io_b[(ix, iz)], io_b[(ix + 1, iz)], io_f[(ix + 1, iz)], io_f[(ix, iz)]])
                if iz < len(io_zs) - 2 and is_io_hole(ix, iz + 1):
                    bm_rear.faces.new([io_f[(ix, iz + 1)], io_f[(ix + 1, iz + 1)], io_b[(ix + 1, iz + 1)], io_b[(ix, iz + 1)]])

    make_mesh_obj("Chassis_Rear_Block", bm_rear, c_chas, root, mats["chassis"], bevel=0.0012, bevel_segs=2)

    rear_legends(Parts(root, cols["Ports_Rear"]), layout, mats["chassis"])

    # Dark vent plenum floor under the fins
    bm_plenum = bmesh.new()
    add_box_bm(bm_plenum, -0.2205, 0.2205, VENT_START-.0005, PANEL_Y, z_plenum-.002, z_plenum)
    make_mesh_obj("Vent_Plenum_Floor", bm_plenum, c_vent, root, mats["dark_interior"])

    # Diagonal fins with a rolled rear edge
    bm_fins = bmesh.new()
    x_min, x_max = -0.220, 0.220
    y_min, y_max = VENT_START, Y_REAR
    # Short quarter-round above a vertical return, estimated from the
    # rear photograph (reference-photos/french-keyboard-version/s-l960n.jpg).
    radius = .0035
    y_curve_start = y_max - radius
    arc_stations = [y_curve_start + radius * math.sin(math.pi * k / 20)
                    for k in range(10)]
    # About 63 repeats across the 440 mm opening. Pitch is measured
    # horizontally, rib thickness normal to the diagonal.
    pitch = .007
    half_span = (pitch - .00055 * math.sqrt(2)) / 2
    n_fins = round((x_max - x_min + y_max - y_min) / pitch)
    s_start = (x_min + x_max - y_min - y_max - (n_fins - 1)*pitch) / 2

    def fin_profile_z(y_val):
        if y_val <= y_curve_start:
            return RIDGE_Z
        dy = y_val - y_curve_start
        return RIDGE_Z - radius + math.sqrt(max(0.0, radius**2 - dy**2))

    for i in range(n_fins):
        s = s_start + i * pitch
        # Slice across the aperture. Seat each tip just inside the rim so
        # the diagonal slots keep their width up to all four edges.
        ya = max(y_min, x_min - s - half_span + .0001)
        yb = min(y_max, x_max - s + half_span - .0001)
        stations = [x_min - s + half_span, x_max - s - half_span]
        stations.extend(arc_stations)
        ys_fin = [ya] + sorted(y for y in stations if ya < y < yb) + [yb]

        rings = []
        for yv in ys_fin:
            xv = yv + s
            zt = fin_profile_z(yv)
            zb = z_plenum - .0005
            left = (min(x_max, xv + half_span), yv)
            right = (max(x_min, xv - half_span), yv)
            rings.append([bm_fins.verts.new((*pt, z)) for pt,z in
                          [(left,zb), (right,zb), (right,zt), (left,zt)]])
        bm_fins.faces.new([rings[0][0], rings[0][3], rings[0][2], rings[0][1]])
        bm_fins.faces.new([rings[-1][0], rings[-1][1], rings[-1][2], rings[-1][3]])
        for r_idx in range(len(rings) - 1):
            r0, r1 = rings[r_idx], rings[r_idx + 1]
            for k in range(4):
                kn = (k + 1) % 4
                f = bm_fins.faces.new([r0[k], r1[k], r1[kn], r0[kn]])
                if k == 2:
                    f.smooth = True

    make_mesh_obj("Vent_Fins", bm_fins, c_vent, root, mats["chassis"], bevel=0.0004, bevel_segs=1)

    # --- C. Middle fascia and function-key trough ---
    # Open-front F-key trough extending all the way to the front edge (Y = -0.0090)
    bm_fas = bmesh.new()

    ty0, ty1 = FK_FRONT, FK_BACK + FK_CLEARANCE
    x_l_ref = FK_LEFT - FK_CLEARANCE
    x_r_ref = FK_LEFT + 9 * FK_STEP + FK_WIDTH + FK_CLEARANCE

    # Roll the lower edge into the back wall and finish the slope with a
    # short level land, so the mould radius cannot lower the joint.
    y_stations = [-.009, -.0082, -.0068, -.005, ty1, .024, .026, .028, .0294, FASCIA_END]
    nose_z_top = [.047, .0502, .0524] + [fascia_z(y) for y in y_stations[3:]]
    nose_z_bot = [.039, .036, .0335, .031, .023, .014, .0134, .0138, .015, .0175]
    end = len(y_stations) - 1

    def col_x(ix, yv):
        if ix == 0:
            return -HALF_W
        if ix == 3:
            return HALF_W
        y_clamped = max(ty0, min(ty1, yv))
        if ix == 1:
            return x_l_ref + FK_SHEAR * (y_clamped - ty0)
        return x_r_ref + FK_SHEAR * (y_clamped - ty0)

    v_top = {}
    v_bot = {}
    for ix in range(4):
        for iy, yv in enumerate(y_stations):
            xv = col_x(ix, yv)
            v_top[(ix, iy)] = bm_fas.verts.new((xv, yv, nose_z_top[iy]))
            v_bot[(ix, iy)] = bm_fas.verts.new((xv, yv, nose_z_bot[iy]))

    # Open-front trough floor follows the key shear.
    z_tr_f = nose_z_top[0] - 0.0015
    z_tr_r = nose_z_top[4] - 0.0058
    tf_verts = [
        bm_fas.verts.new((x_l_ref, ty0, z_tr_f)),
        bm_fas.verts.new((x_r_ref, ty0, z_tr_f)),
        bm_fas.verts.new((x_r_ref + FK_SHEAR * (ty1 - ty0), ty1, z_tr_r)),
        bm_fas.verts.new((x_l_ref + FK_SHEAR * (ty1 - ty0), ty1, z_tr_r)),
    ]

    for ix in range(3):
        for iy in range(end):
            f_b = bm_fas.faces.new([v_bot[(ix, iy)], v_bot[(ix, iy + 1)], v_bot[(ix + 1, iy + 1)], v_bot[(ix + 1, iy)]])
            if iy <= 2:
                f_b.smooth = True
            if ix == 1 and iy <= 3:
                # Skip top fascia surface across entire open-front trough (iy=0..3)
                continue
            f = bm_fas.faces.new([v_top[(ix, iy)], v_top[(ix + 1, iy)], v_top[(ix + 1, iy + 1)], v_top[(ix, iy + 1)]])
            if iy <= 2:
                f.smooth = True

    # Trough floor + left/right/rear trough walls + front lip under trough
    bm_fas.faces.new([tf_verts[0], tf_verts[1], tf_verts[2], tf_verts[3]])
    bm_fas.faces.new([v_top[(1, 4)], v_top[(2, 4)], tf_verts[2], tf_verts[3]])  # rear trough wall
    # Follow the curved nose in order on both cheeks. Split the front
    # panels at the trough floor so each edge has two incident faces.
    bm_fas.faces.new([v_top[1,i] for i in reversed(range(5))] + [tf_verts[0], tf_verts[3]])
    bm_fas.faces.new([v_top[2,i] for i in range(5)] + [tf_verts[2], tf_verts[1]])
    bm_fas.faces.new([v_bot[0,0], v_bot[1,0], tf_verts[0], v_top[1,0], v_top[0,0]])
    bm_fas.faces.new([v_bot[1,0], v_bot[2,0], tf_verts[1], tf_verts[0]])
    bm_fas.faces.new([v_bot[2,0], v_bot[3,0], v_top[3,0], v_top[2,0], tf_verts[1]])
    for ix in range(3):
        bm_fas.faces.new([v_bot[(ix + 1, end)], v_bot[(ix, end)], v_top[(ix, end)], v_top[(ix + 1, end)]])
    for iy in range(end):
        bm_fas.faces.new([v_bot[(0, iy + 1)], v_bot[(0, iy)], v_top[(0, iy)], v_top[(0, iy + 1)]])
        bm_fas.faces.new([v_bot[(3, iy)], v_bot[(3, iy + 1)], v_top[(3, iy + 1)], v_top[(3, iy)]])

    assert all(edge.is_manifold for edge in bm_fas.edges)
    make_mesh_obj("Chassis_Middle_Fascia", bm_fas, c_chas, root, mats["chassis"], bevel=0.0010, bevel_segs=2)

    # Inset lips keep the two mould lines closed from side and top views.
    lips = Parts(root, c_chas)
    lips.box("Fascia rear return",(0,31.25,38.5),(465,3,45),mats["chassis"],.55)
    lips.box("Keyboard rear return",(0,-9.75,43.5),(465,2.8,8.5),mats["chassis"],.5)

    # --- D. Front Keyboard Deck (Y in [-0.120, -0.0105]) & Continuous Flat Lower Wedge ---
    bm_deck = bmesh.new()

    wx_main0, wx_main1 = -0.2200, 0.0734
    wx_nav0, wx_nav1 = 0.0790, 0.1373
    wx_num0, wx_num1 = 0.1430, 0.2200
    wx_r5_0 = K_X0 + 1.25 * U - 0.0010
    wx_r5_1 = K_X0 + 13.25 * U + 0.0010
    wx_r4_1 = K_X0 + 14.50 * U + 0.0010

    r_edge = 0.0035
    xs = [-HALF_W + r_edge, wx_main0, wx_r5_0, wx_r5_1, wx_r4_1, wx_main1, wx_nav0, wx_nav1, wx_num0, wx_num1, HALF_W - r_edge]
    ys = [KEY_DECK_Y0, -0.1117, -0.0927, -0.0739, -0.0163, KEY_DECK_Y1]

    def is_well_cell(ix, iy):
        if 1 <= ix <= 4 and iy == 3:
            return True
        if 1 <= ix <= 3 and iy == 2:
            return True
        if ix == 2 and iy == 1:
            return True
        if ix == 6 and iy == 3:
            return True
        if ix == 8 and 1 <= iy <= 3:
            return True
        return False

    nx = len(xs)
    ny = len(ys)
    top_v = {}
    for ix, xv in enumerate(xs):
        for iy, yv in enumerate(ys):
            top_v[(ix, iy)] = bm_deck.verts.new((xv, yv, deck_z(yv)))

    for ix in range(nx - 1):
        for iy in range(ny - 1):
            if not is_well_cell(ix, iy):
                bm_deck.faces.new([top_v[(ix, iy)], top_v[(ix + 1, iy)], top_v[(ix + 1, iy + 1)], top_v[(ix, iy + 1)]])

    well_drop = 0.0105
    bot_well_v = {}
    def get_well_bot(ix, iy):
        if (ix, iy) not in bot_well_v:
            tv = top_v[(ix, iy)]
            bot_well_v[(ix, iy)] = bm_deck.verts.new((tv.co.x, tv.co.y, tv.co.z - well_drop))
        return bot_well_v[(ix, iy)]

    for ix in range(nx - 1):
        for iy in range(ny - 1):
            if is_well_cell(ix, iy):
                if iy - 1 < 0 or not is_well_cell(ix, iy - 1):
                    bm_deck.faces.new([top_v[(ix, iy)], top_v[(ix + 1, iy)], get_well_bot(ix + 1, iy), get_well_bot(ix, iy)])
                if iy + 1 >= ny - 1 or not is_well_cell(ix, iy + 1):
                    bm_deck.faces.new([top_v[(ix + 1, iy + 1)], top_v[(ix, iy + 1)], get_well_bot(ix, iy + 1), get_well_bot(ix + 1, iy + 1)])
                if ix - 1 < 0 or not is_well_cell(ix - 1, iy):
                    bm_deck.faces.new([top_v[(ix, iy + 1)], top_v[(ix, iy)], get_well_bot(ix, iy), get_well_bot(ix, iy + 1)])
                if ix + 1 >= nx - 1 or not is_well_cell(ix + 1, iy):
                    bm_deck.faces.new([top_v[(ix + 1, iy)], top_v[(ix + 1, iy + 1)], get_well_bot(ix + 1, iy + 1), get_well_bot(ix + 1, iy)])

    # Outer perimeter of ~10.5 mm cantilevered keyboard slab:
    # Clean flat front face + smooth 4-segment quarter-round curve (R=3.5mm) on LEFT and RIGHT top-outer edges!
    def slab_bot_z(yv):
        return deck_z(yv) - 0.0105

    bot_perim = {}
    for ix, xv in enumerate(xs):
        for iy, yv in enumerate(ys):
            if iy in (0, ny - 1):
                bot_perim[(ix, iy)] = bm_deck.verts.new((xv, yv, slab_bot_z(yv)))

    # 4-segment quarter-round curve on BOTH top and bottom of left (X: -HALF_W+r_edge -> -HALF_W) and right (X: +HALF_W-r_edge -> +HALF_W)
    l_arc = {}
    r_arc = {}
    l_barc = {}
    r_barc = {}
    for iy, yv in enumerate(ys):
        zt = deck_z(yv)
        zb = slab_bot_z(yv)
        l_arc[(iy, 0)] = top_v[(0, iy)]
        r_arc[(iy, 0)] = top_v[(nx - 1, iy)]
        for s in (1, 2, 3, 4):
            ang = math.radians(s * 22.5)  # 0 to 90 deg
            dx = r_edge * math.sin(ang)
            dz = r_edge * (1.0 - math.cos(ang))
            l_arc[(iy, s)] = bm_deck.verts.new((-HALF_W + r_edge - dx, yv, zt - dz))
            r_arc[(iy, s)] = bm_deck.verts.new((HALF_W - r_edge + dx, yv, zt - dz))
        for s in (0, 1, 2, 3):
            ang = math.radians(s * 22.5)  # 0 (outer vertical) to 90 (bottom flat)
            dx = r_edge * (1.0 - math.cos(ang))
            dz = r_edge * (1.0 - math.sin(ang))
            l_barc[(iy, s)] = bm_deck.verts.new((-HALF_W + dx, yv, zb + dz))
            r_barc[(iy, s)] = bm_deck.verts.new((HALF_W - dx, yv, zb + dz))
        if iy in (0, ny - 1):
            l_barc[(iy, 4)] = bot_perim[(0, iy)]
            r_barc[(iy, 4)] = bot_perim[(nx - 1, iy)]
        else:
            l_barc[(iy, 4)] = bm_deck.verts.new((-HALF_W + r_edge, yv, zb))
            r_barc[(iy, 4)] = bm_deck.verts.new((HALF_W - r_edge, yv, zb))

    # Front & Rear faces across flat middle of deck
    for ix in range(nx - 1):
        bm_deck.faces.new([bot_perim[(ix, 0)], bot_perim[(ix + 1, 0)], top_v[(ix + 1, 0)], top_v[(ix, 0)]])
        bm_deck.faces.new([bot_perim[(ix + 1, ny - 1)], bot_perim[(ix, ny - 1)], top_v[(ix, ny - 1)], top_v[(ix + 1, ny - 1)]])

    # Curved Left & Right top/bottom edge strips + vertical mid flat
    for iy in range(ny - 1):
        for s in range(4):
            fl = bm_deck.faces.new([l_arc[(iy, s + 1)], l_arc[(iy + 1, s + 1)], l_arc[(iy + 1, s)], l_arc[(iy, s)]])
            fr = bm_deck.faces.new([r_arc[(iy, s)], r_arc[(iy + 1, s)], r_arc[(iy + 1, s + 1)], r_arc[(iy, s + 1)]])
            fbl = bm_deck.faces.new([l_barc[(iy, s + 1)], l_barc[(iy + 1, s + 1)], l_barc[(iy + 1, s)], l_barc[(iy, s)]])
            fbr = bm_deck.faces.new([r_barc[(iy, s)], r_barc[(iy + 1, s)], r_barc[(iy + 1, s + 1)], r_barc[(iy, s + 1)]])
            fl.smooth = True
            fr.smooth = True
            fbl.smooth = True
            fbr.smooth = True
        bm_deck.faces.new([l_barc[(iy, 0)], l_barc[(iy + 1, 0)], l_arc[(iy + 1, 4)], l_arc[(iy, 4)]])
        bm_deck.faces.new([r_barc[(iy + 1, 0)], r_barc[(iy, 0)], r_arc[(iy, 4)], r_arc[(iy + 1, 4)]])

    # Front & Rear end caps for left & right double-rounded shoulders
    for iy, flip in [(0, False), (ny - 1, True)]:
        pts_l = [l_arc[(iy, s)] for s in range(5)] + [l_barc[(iy, s)] for s in range(5)]
        pts_r = [r_barc[(iy, s)] for s in range(4, -1, -1)] + [r_arc[(iy, s)] for s in range(4, -1, -1)]
        if flip:
            pts_l.reverse()
            pts_r.reverse()
        bm_deck.faces.new(pts_l)
        bm_deck.faces.new(pts_r)

    # Bottom face of the cantilevered keyboard slab
    bm_deck.faces.new([l_barc[(0, 4)], l_barc[(ny - 1, 4)], r_barc[(ny - 1, 4)], r_barc[(0, 4)]])

    make_mesh_obj("Chassis_Keyboard_Deck", bm_deck, c_chas, root, mats["chassis"], bevel=0.0012, bevel_segs=2)

    # --- E. Inset lower body ---
    # The front return slopes under the keyboard lip.
    bm_low = bmesh.new()
    x_in_l, x_in_r = -0.229, 0.229
    low_pts = [
        (-.114, .015, deck_z(-.114)-.009),
        (-.096, .0084, deck_z(-.096)-.009),
        (-.025, .002, deck_z(-.025)-.009),
        (-.009, .002, .042),
        (.032, .002, .038),
    ]
    vl_arr = [bm_low.verts.new((x_in_l, yv, zb)) for yv, zb, _ in low_pts]
    vr_arr = [bm_low.verts.new((x_in_r, yv, zb)) for yv, zb, _ in low_pts]
    vlt_arr = [bm_low.verts.new((x_in_l, yv, zt)) for yv, _, zt in low_pts]
    vrt_arr = [bm_low.verts.new((x_in_r, yv, zt)) for yv, _, zt in low_pts]
    for k in range(len(low_pts)-1):
        bm_low.faces.new([vl_arr[k], vl_arr[k + 1], vlt_arr[k + 1], vlt_arr[k]])
        bm_low.faces.new([vr_arr[k + 1], vr_arr[k], vrt_arr[k], vrt_arr[k + 1]])
        bm_low.faces.new([vl_arr[k + 1], vl_arr[k], vr_arr[k], vr_arr[k + 1]])
        bm_low.faces.new([vlt_arr[k], vlt_arr[k + 1], vrt_arr[k + 1], vrt_arr[k]])
    bm_low.faces.new([vl_arr[0], vlt_arr[0], vrt_arr[0], vr_arr[0]])
    bm_low.faces.new([vr_arr[-1], vrt_arr[-1], vlt_arr[-1], vl_arr[-1]])
    make_mesh_obj("Chassis_Lower_Body", bm_low, c_chas, root, mats["chassis"], bevel=0.0008, bevel_segs=2)

    # Black switch carrier, just inside each opening. Keep the external deck unchanged.
    plate = bmesh.new()
    for ix in range(nx-1):
        for iy in range(ny-1):
            if is_well_cell(ix, iy):
                corners = [(xs[i], ys[j]) for i,j in
                           [(ix,iy), (ix+1,iy), (ix+1,iy+1), (ix,iy+1)]]
                plate.faces.new([plate.verts.new((x,y,deck_z(y)-.00045)) for x,y in corners])
    bmesh.ops.remove_doubles(plate, verts=list(plate.verts), dist=.000001)
    make_mesh_obj("Keyboard_Switch_Plate", plate, c_chas, root, mats["dark_interior"])


# ---------------------------------------------------------------------------
# 2. Keyboard (94 UK QWERTY Keycaps + 10 F-Keys)
# ---------------------------------------------------------------------------

def create_sculpted_keycap(bm: bmesh.types.BMesh, uv_layer, x0: float, y_top: float, w_u: float, h_u: float, uv_bounds, mat_side_idx=0, mat_top_idx=1, is_space=False):
    """
    Create a single tapered, sculpted keycap in local keyboard-deck space (XY plane, Z up).
    x0, y_top are in keyboard-plane coordinates (y decreases downward).
    """
    gap = 0.0008  # 0.8 mm gap between keycap bases
    w_bot = w_u * U - gap
    h_bot = h_u * U - gap
    taper_x = CAP_TAPER
    taper_y_top = .0012
    taper_y_bot = .00155

    cx = x0 + (w_u * U) * 0.5
    cy = y_top - (h_u * U) * 0.5

    bx0, bx1 = cx - w_bot * 0.5, cx + w_bot * 0.5
    by0, by1 = cy - h_bot * 0.5, cy + h_bot * 0.5

    tx0, tx1 = bx0 + taper_x, bx1 - taper_x
    ty0, ty1 = by0 + taper_y_bot, by1 - taper_y_top

    z0 = 0.0
    z_top = CAP_HEIGHT
    # Cylindrical dish (concave) or convex for spacebar
    dish = -.0006 if not is_space else .0003
    nx_segs = 14

    # Build top grid for smooth cylindrical dish
    top_verts = []
    for iy in range(2):
        vy = ty0 if iy == 0 else ty1
        row_v = []
        for ix in range(nx_segs + 1):
            fx = ix / nx_segs
            vx = tx0 + fx * (tx1 - tx0)
            # Parabolic dish across X
            dx = (fx - 0.5) * 2.0
            vz = z_top + dish * (1.0 - dx * dx)
            row_v.append(bm.verts.new((vx, vy, vz)))
        top_verts.append(row_v)

    # Bottom ring (matching subdivisions on front/back for clean quads)
    bot_verts = []
    for iy in range(2):
        vy = by0 if iy == 0 else by1
        row_v = []
        for ix in range(nx_segs + 1):
            fx = ix / nx_segs
            vx = bx0 + fx * (bx1 - bx0)
            row_v.append(bm.verts.new((vx, vy, z0)))
        bot_verts.append(row_v)

    u0, v0, u1, v1 = uv_bounds

    # Top faces (material 1 = UV-mapped legend atlas)
    for ix in range(nx_segs):
        f = bm.faces.new([top_verts[0][ix], top_verts[0][ix + 1], top_verts[1][ix + 1], top_verts[1][ix]])
        f.material_index = mat_top_idx
        f.smooth = True
        fx0 = ix / nx_segs
        fx1 = (ix + 1) / nx_segs
        uvs = [
            (u0 + fx0 * (u1 - u0), v0),
            (u0 + fx1 * (u1 - u0), v0),
            (u0 + fx1 * (u1 - u0), v1),
            (u0 + fx0 * (u1 - u0), v1),
        ]
        for loop, uv in zip(f.loops, uvs):
            loop[uv_layer].uv = uv

    # Front & Back side walls
    for ix in range(nx_segs):
        # Front (iy = 0)
        f_fr = bm.faces.new([bot_verts[0][ix], bot_verts[0][ix + 1], top_verts[0][ix + 1], top_verts[0][ix]])
        f_fr.material_index = mat_side_idx
        # Back (iy = 1)
        f_bk = bm.faces.new([top_verts[1][ix], top_verts[1][ix + 1], bot_verts[1][ix + 1], bot_verts[1][ix]])
        f_bk.material_index = mat_side_idx

    # Left & Right side walls
    f_l = bm.faces.new([bot_verts[1][0], bot_verts[0][0], top_verts[0][0], top_verts[1][0]])
    f_l.material_index = mat_side_idx
    f_r = bm.faces.new([bot_verts[0][nx_segs], bot_verts[1][nx_segs], top_verts[1][nx_segs], top_verts[0][nx_segs]])
    f_r.material_index = mat_side_idx


def create_iso_return_keycap(bm: bmesh.types.BMesh, uv_layer, x_top_left: float, y_top: float, uv_bounds):
    """
    Create the inverted-L ISO Return keycap (top arm 1.0u, bottom arm 1.75u extending left).
    """
    gap = 0.0008
    z0 = 0.0
    z_top = CAP_HEIGHT
    t = CAP_TAPER

    # Outer bottom polygon (6 vertices, CCW in XY)
    # Top arm: [x_top_left, x_top_left + 1.0*U], [y_top - U, y_top]
    # Bottom arm: [x_top_left - 0.75*U, x_top_left + 1.0*U], [y_top - 2*U, y_top - U]
    xr = x_top_left + U - gap * 0.5
    xtl = x_top_left + gap * 0.5
    xbl = x_top_left - 0.75 * U + gap * 0.5
    yt = y_top - gap * 0.5
    ym = y_top - U
    yb = y_top - 2.0 * U + gap * 0.5

    bot_pts = [
        (xbl, yb),
        (xr, yb),
        (xr, yt),
        (xtl, yt),
        (xtl, ym),
        (xbl, ym),
    ]
    top_pts = [
        (xbl + t, yb + t),
        (xr - t, yb + t),
        (xr - t, yt - t),
        (xtl + t, yt - t),
        (xtl + t, ym - t),
        (xbl + t, ym - t),
    ]

    bv = [bm.verts.new((x, y, z0)) for x, y in bot_pts]
    tv = [bm.verts.new((x, y, z_top)) for x, y in top_pts]

    # Share both vertices of the arm seam so the bevel follows only the perimeter.
    tv_mr = bm.verts.new((xr - t, ym - t, z_top))

    u0, v0, u1, v1 = uv_bounds
    vm = (v0 + v1) * 0.5
    um = u0 + (0.75 / 1.75) * (u1 - u0)

    f1 = bm.faces.new([tv[0], tv[1], tv_mr, tv[4], tv[5]])
    f1.material_index = 1
    for loop, uv in zip(f1.loops, [(u0, v0), (u1, v0), (u1, vm), (um, vm), (u0, vm)]):
        loop[uv_layer].uv = uv

    # Top arm quad
    f2 = bm.faces.new([tv[4], tv_mr, tv[2], tv[3]])
    f2.material_index = 1
    for loop, uv in zip(f2.loops, [(um, vm), (u1, vm), (u1, v1), (um, v1)]):
        loop[uv_layer].uv = uv

    # Side walls around 6-gon
    n = len(bot_pts)
    for i in range(n):
        j = (i + 1) % n
        # Special case for edge 1->2 which passes tv_mr
        if i == 1:
            f_a = bm.faces.new([bv[1], bv[2], tv[2], tv_mr])
            f_b = bm.faces.new([bv[1], tv_mr, tv[1]])
            f_a.material_index = 0
            f_b.material_index = 0
        else:
            f_s = bm.faces.new([bv[i], bv[j], tv[j], tv[i]])
            f_s.material_index = 0


def build_keyboard(root, cols, mats):
    c_kbd = cols["Keyboard"]
    uv_keys = json.loads((TEX_DIR / "keycaps_uv.json").read_text())
    uv_fkeys = json.loads((TEX_DIR / "fkeys_uv.json").read_text())

    # Build all 85 regular + ISO Return keycaps in local XY plane, then tilt to match deck
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")

    def add_row(row_idx: int, x_start_u: float, items):
        cur_x = K_X0 + x_start_u * U
        y_top = -(row_idx * U)
        for kid, w_u, h_u in items:
            create_sculpted_keycap(
                bm, uv_layer, cur_x, y_top, w_u, h_u,
                uv_keys[kid], mat_side_idx=0, mat_top_idx=1,
                is_space=(kid == "SPACE"),
            )
            cur_x += w_u * U

    # Row 1 (Main)
    r1 = [
        ("ESC", 1.0, 1.0), ("1", 1.0, 1.0), ("2", 1.0, 1.0), ("3", 1.0, 1.0),
        ("4", 1.0, 1.0), ("5", 1.0, 1.0), ("6", 1.0, 1.0), ("7", 1.0, 1.0),
        ("8", 1.0, 1.0), ("9", 1.0, 1.0), ("0", 1.0, 1.0), ("MINUS", 1.0, 1.0),
        ("EQUAL", 1.0, 1.0), ("GRAVE", 1.0, 1.0), ("BACKSPACE", 1.5, 1.0),
    ]
    add_row(0, 0.0, r1)

    # Row 2 (Main, excluding Return)
    r2_left = [
        ("TAB", 1.5, 1.0), ("Q", 1.0, 1.0), ("W", 1.0, 1.0), ("E", 1.0, 1.0),
        ("R", 1.0, 1.0), ("T", 1.0, 1.0), ("Y", 1.0, 1.0), ("U", 1.0, 1.0),
        ("I", 1.0, 1.0), ("O", 1.0, 1.0), ("P", 1.0, 1.0), ("LBRACKET", 1.0, 1.0),
        ("RBRACKET", 1.0, 1.0),
    ]
    add_row(1, 0.0, r2_left)
    add_row(1, 14.5, [("DELETE", 1.0, 1.0)])

    # Row 3 (Main, excluding Return)
    r3_left = [
        ("CONTROL", 1.75, 1.0), ("A", 1.0, 1.0), ("S", 1.0, 1.0), ("D", 1.0, 1.0),
        ("F", 1.0, 1.0), ("G", 1.0, 1.0), ("H", 1.0, 1.0), ("J", 1.0, 1.0),
        ("K", 1.0, 1.0), ("L", 1.0, 1.0), ("SEMICOLON", 1.0, 1.0), ("APOSTROPHE", 1.0, 1.0),
    ]
    add_row(2, 0.0, r3_left)
    add_row(2, 14.5, [("HASH", 1.0, 1.0)])

    # Inverted-L ISO Return
    create_iso_return_keycap(bm, uv_layer, K_X0 + 13.5 * U, -1.0 * U, uv_keys["RETURN"])

    # Row 4 (Main)
    r4 = [
        ("LSHIFT", 1.25, 1.0), ("BACKSLASH", 1.0, 1.0), ("Z", 1.0, 1.0), ("X", 1.0, 1.0),
        ("C", 1.0, 1.0), ("V", 1.0, 1.0), ("B", 1.0, 1.0), ("N", 1.0, 1.0),
        ("M", 1.0, 1.0), ("COMMA", 1.0, 1.0), ("PERIOD", 1.0, 1.0), ("SLASH", 1.0, 1.0),
        ("RSHIFT", 2.25, 1.0),
    ]
    add_row(3, 0.0, r4)

    # Row 5 (Main)
    r5 = [
        ("ALTERNATE", 1.5, 1.0), ("SPACE", 9.0, 1.0), ("CAPSLOCK", 1.5, 1.0),
    ]
    add_row(4, 1.25, r5)

    # Nav Cluster (starts at X = +0.0799)
    nav_x0_u = (0.0799 - K_X0) / U
    add_row(0, nav_x0_u, [("HELP", 1.5, 1.0), ("UNDO", 1.5, 1.0)])
    add_row(1, nav_x0_u, [("INSERT", 1.0, 1.0), ("UP", 1.0, 1.0), ("CLRHOME", 1.0, 1.0)])
    add_row(2, nav_x0_u, [("LEFT", 1.0, 1.0), ("DOWN", 1.0, 1.0), ("RIGHT", 1.0, 1.0)])

    # Numpad Cluster (starts at X = +0.1438)
    num_x0_u = (0.1438 - K_X0) / U
    add_row(0, num_x0_u, [("KP_LPAREN", 1.0, 1.0), ("KP_RPAREN", 1.0, 1.0), ("KP_DIV", 1.0, 1.0), ("KP_MUL", 1.0, 1.0)])
    add_row(1, num_x0_u, [("KP_7", 1.0, 1.0), ("KP_8", 1.0, 1.0), ("KP_9", 1.0, 1.0), ("KP_MINUS", 1.0, 1.0)])
    add_row(2, num_x0_u, [("KP_4", 1.0, 1.0), ("KP_5", 1.0, 1.0), ("KP_6", 1.0, 1.0), ("KP_PLUS", 1.0, 1.0)])
    add_row(3, num_x0_u, [("KP_1", 1.0, 1.0), ("KP_2", 1.0, 1.0), ("KP_3", 1.0, 1.0), ("KP_ENTER", 1.0, 2.0)])
    add_row(4, num_x0_u, [("KP_0", 2.0, 1.0), ("KP_DOT", 1.0, 1.0)])

    obj_keys = make_mesh_obj("Keyboard_Keycaps", bm, c_kbd, root, mats["keycap_side"], bevel=0.00072, bevel_segs=5)
    obj_keys.data.materials.append(mats["keycap_top"])
    # Position at top of Row 1 on the sloped keyboard deck
    obj_keys.location = (0.0, K_Y0, deck_z(K_Y0) - CAP_INSET)
    obj_keys.rotation_euler = (DECK_SLOPE, 0.0, 0.0)

    # --- F1-F10 Parallelogram Keys (right at front edge, incorporating front nose curve!) ---
    bm_fk = bmesh.new()
    uv_fk = bm_fk.loops.layers.uv.new("UVMap")

    fk_ys = [FK_FRONT + .0002, -.0080, -.0067, -.0050, FK_BACK]
    fk_zs = [.0474, .0506, .0528] + [fascia_z(y) + .0005 for y in fk_ys[3:]]
    z_bot = 0.0458

    for i in range(10):
        u0, v0, u1, v1 = uv_fkeys[f"F{i + 1}"]
        # Build 5 Y-stations so the front lip curves smoothly along the middle fascia nose
        rings = []
        for idx, (yv, zt) in enumerate(zip(fk_ys, fk_zs)):
            xl = FK_LEFT + i * FK_STEP + FK_SHEAR * (yv - FK_FRONT)
            xr = xl + FK_WIDTH
            rings.append([
                bm_fk.verts.new((xl, yv, z_bot)),
                bm_fk.verts.new((xr, yv, z_bot)),
                bm_fk.verts.new((xr, yv, zt)),
                bm_fk.verts.new((xl, yv, zt)),
            ])
        # Front & rear end caps
        f_front = bm_fk.faces.new([rings[0][0], rings[0][1], rings[0][2], rings[0][3]])
        f_rear = bm_fk.faces.new([rings[-1][0], rings[-1][3], rings[-1][2], rings[-1][1]])
        f_front.material_index = 0
        f_rear.material_index = 0
        # Bridge 4 Y-segments
        for s in range(len(rings) - 1):
            r0, r1 = rings[s], rings[s + 1]
            # Top face (last segment is flat UV-mapped legend top; front segments are curved nose)
            f_top = bm_fk.faces.new([r0[3], r0[2], r1[2], r1[3]])
            if s == len(rings) - 2:
                f_top.material_index = 1
                for loop, uv in zip(f_top.loops, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]):
                    loop[uv_fk].uv = uv
            else:
                f_top.material_index = 0
                f_top.smooth = True
            # Side & bottom walls
            f_r = bm_fk.faces.new([r0[1], r1[1], r1[2], r0[2]])
            f_l = bm_fk.faces.new([r1[0], r0[0], r0[3], r1[3]])
            f_b = bm_fk.faces.new([r1[0], r1[1], r0[1], r0[0]])
            f_r.material_index = 0
            f_l.material_index = 0
            f_b.material_index = 0

    obj_fk = make_mesh_obj("Keyboard_FKeys", bm_fk, c_kbd, root, mats["fkey_side"], bevel=0.0006, bevel_segs=2)
    obj_fk.data.materials.append(mats["fkey_top"])


# ---------------------------------------------------------------------------
# 3. Badge & LEDs
# ---------------------------------------------------------------------------

def build_badge_and_leds(root, cols, mats):
    c_badge = cols["Badge_and_LEDs"]

    # Parallelogram brushed-aluminum badge seated near the rear of middle fascia
    # Orthogonal UV projection so text is upright (not italic/sheared)!
    bm_b = bmesh.new()
    uv_b = bm_b.loops.layers.uv.new("UVMap")

    bx0, bx1 = .122, .211
    by0, by1 = .009, .019
    slant = by1 - by0  # 45 deg '/'
    u_span = (bx1 + slant) - bx0
    v_span = by1 - by0

    z0 = fascia_z(by0) + 0.00018
    z1 = fascia_z(by1) + 0.00018
    zb0 = z0 - 0.0005
    zb1 = z1 - 0.0005

    pts_2d = [(bx0, by0), (bx1, by0), (bx1 + slant, by1), (bx0 + slant, by1)]
    bv = [
        bm_b.verts.new((pts_2d[0][0], pts_2d[0][1], zb0)),
        bm_b.verts.new((pts_2d[1][0], pts_2d[1][1], zb0)),
        bm_b.verts.new((pts_2d[2][0], pts_2d[2][1], zb1)),
        bm_b.verts.new((pts_2d[3][0], pts_2d[3][1], zb1)),
    ]
    tv = [
        bm_b.verts.new((pts_2d[0][0], pts_2d[0][1], z0)),
        bm_b.verts.new((pts_2d[1][0], pts_2d[1][1], z0)),
        bm_b.verts.new((pts_2d[2][0], pts_2d[2][1], z1)),
        bm_b.verts.new((pts_2d[3][0], pts_2d[3][1], z1)),
    ]
    bm_b.faces.new(bv[::-1])
    f_top = bm_b.faces.new(tv)
    for loop, (px, py) in zip(f_top.loops, pts_2d):
        loop[uv_b].uv = ((px - bx0) / u_span, (py - by0) / v_span)
    for k in range(4):
        kn = (k + 1) % 4
        bm_b.faces.new([bv[k], bv[kn], tv[kn], tv[k]])

    make_mesh_obj(root.name.removesuffix("_Root") + "_Badge", bm_b, c_badge, root, mats["badge"], bevel=.0001, bevel_segs=3)

    # Thin shadow line at the perimeter of the inlaid foil.
    parts = Parts(root, c_badge)
    def inset(name, points, plane, height, mat):
        rings = [[(x, y, plane(y*.001)*1000 + h) for x,y in points]
                 for h in (-.22, height)]
        return parts.loft(name, rings, mat, bevel=.045)

    x0, x1, y0, y1, dx = [v*1000 for v in (bx0, bx1, by0, by1, slant)]
    inset("Badge reveal", [(x0-.8,y0-.35),(x1+.2,y0-.35),
                           (x1+dx+.8,y1+.35),(x0+dx-.2,y1+.35)],
          fascia_z, .065, mats["port_black"])
    for label, x, y, plane, tint in [("Power_Green",-220,-110,deck_z,"led_green"),
                                     ("Floppy_Amber",184,-.65,fascia_z,"led_amber")]:
        def lens(margin):
            return [(x-margin,y-margin),(x+10+margin,y-margin),
                    (x+12+margin,y+1.8+margin),(x+2-margin,y+1.8+margin)]
        inset(label + "_trim", lens(.27), plane, .10, mats["dark_interior"])
        inset("LED_" + label, lens(0), plane, .18, mats[tint])

    # Embossed disk symbol beside the activity window.
    for stroke in [[(207,-.1),(211,3.6),(214,1.1),(210,-2.5),(207,-.1)],
                                [(207,-1.7),(210,-4.1),(214,-.5)],
                                [(207,-3.1),(210,-5.5),(214,-1.9)]]:
        for a,b in zip(stroke,stroke[1:]):
            parts.cable("Disk relief", [(x,y,1000*fascia_z(y*.001)+.035)
                                        for x,y in (a,b)], .22, mats["chassis"])
    inset("Disk hub", [(209.5,.6),(210.7,1.7),(211.6,.95),(210.4,-.15)],
          fascia_z, .26, mats["chassis"])


# ---------------------------------------------------------------------------
# 4. Right Side 3.5" Floppy Drive
# ---------------------------------------------------------------------------

def build_floppy_drive(root, cols, mats):
    """Small-button STFM drive within the 102 by 25 mm side opening."""
    p = Parts(root, cols["Floppy_Drive"])
    body = mats["chassis"]
    shadow = mats["dark_interior"]
    trim = material("Drive • grey ABS", (.354, .365, .354), .46, grain=.095)
    flap = material("Drive • satin shutter", (.314, .325, .315), .36, grain=.055)

    def extrusion(name, outline, start, end, mat, bevel=0):
        return p.loft(name, [[(x, y, z) for y, z in outline] for x in (start, end)],
                      mat, bevel=bevel)

    def bezel(inset):
        # The central thumb recess extends both above and below the slot.
        left, right = 41 + inset, 141 - inset
        a, b = 70.5 + inset, 111.5 - inset
        low, high = 32.5 + inset, 41.5 - inset
        bottom, top = 24.85 + inset, 48.1 - inset
        corners = [(left,low), (a,low), (a,bottom), (b,bottom), (b,low),
                   (right,low), (right,high), (b,high), (b,top), (a,top),
                   (a,high), (left,high)]
        outline = []
        for i, pt in enumerate(corners):
            # Quarter-circle returns, including the four inside corners.
            u = (Vector(corners[i-1]) - Vector(pt)).normalized()
            v = (Vector(corners[(i+1) % len(corners)]) - Vector(pt)).normalized()
            radius = 1.1 + (inset if u.cross(v) > 0 else -inset)
            centre = Vector(pt) + radius * (u + v)
            for k in range(9):
                angle = k * math.pi / 16
                outline.append(centre - radius * (v*math.cos(angle) + u*math.sin(angle)))
        return outline

    # Flush infill in the existing wall. Only the moulded opening has a lip.
    surround = p.box("Floppy_Faceplate", (233.502,91,36.5), (3,102.48,25), body, 0)
    subtract(surround, extrusion("Bezel cut", bezel(0), 230, 237, body))
    button = [(115,25.5), (130,25.5), (135.5,31), (120.5,31)]
    subtract(surround, extrusion("Button cut", button, 230, 237, body, .24))
    p.box("Floppy_Slot_Cavity", (224,91,36.5), (4,102,25), shadow)
    insert = extrusion("Floppy • floating bezel", bezel(.37), 226, 234.65, trim)
    subtract(insert, p.box("Disk opening", (234,91,37), (9,95,5.2), shadow, .48))

    # Form both guides in the bezel itself, with rounded transitions at
    # the sides of the thumb recess and a narrow lip ahead of the flap.
    recess = [(230.1,34.1), (234.65,26), (236,26), (236,47),
              (234.65,47), (230.1,39.9)]
    subtract(insert, p.loft("Thumb recess", [[(x,y,z) for x,z in recess]
                                              for y in (71.5,110.5)], shadow, bevel=.55))
    p.box("Disk shutter", (230.25,91,37), (1.1,94.6,4.55), flap, .15)
    for obj in (surround, insert):
        radius = obj.modifiers.new("Moulded lip", "BEVEL")
        radius.width = .00013
        radius.segments = 4
        radius.harden_normals = True
        for face in obj.data.polygons:
            if abs(face.normal.x) > .999:
                face.use_smooth = False

    cap = [(116.5,26.1), (129.7,26.1), (134,30.4), (120.8,30.4)]
    extrusion("Floppy_Eject_Button", cap, 225.5, 237, trim, .28)

    # Raised diskette emblem to the right of the drive.
    for path in [[(-2.6,0), (0,2.25), (2.6,0), (0,-2.25), (-2.6,0)],
                 [(-1.55,.8), (0,-.55), (1.55,.8)], [(-.5,1.25), (.45,.42)]]:
        line = p.cable("Diskette emblem", [(235.035,156+y,37+z) for y,z in path],
                       .17, body)
        line.data.resolution_u = 1
        for point in line.data.splines[0].bezier_points:
            point.handle_left_type = point.handle_right_type = "VECTOR"


# ---------------------------------------------------------------------------
# 5. Left Side MIDI & Cartridge Ports
# ---------------------------------------------------------------------------

def circular_trim(parts, name, size, outer, inner, mat):
    """Fill the corners of a rectangular panel opening around a circular socket (mm)."""
    rings = []
    for square, r, depth in [(True, outer, -.65), (True, outer, .015),
                              (False, outer, .015), (False, inner, -.4),
                              (False, inner, -.65)]:
        points = []
        for k in range(64):
            a = k * math.tau / 64
            x, y = math.cos(a), math.sin(a)
            radius = size / max(abs(x), abs(y)) if square else r
            points.append((radius*x, radius*y, depth))
        rings.append(points)
    ob = parts.loft(name, rings, mat, loop=True)
    for face in ob.data.polygons:
        if abs(face.normal.z) > .99:
            face.use_smooth = False


def build_din(root, col, mats, name, position, pins):
    """Keyed socket, with local X right, Y up and Z pointing out of the panel."""
    mount = bpy.data.objects.new(name, None)
    link_obj(mount, col, root)
    mount.empty_display_size = .004
    parts = Parts(mount, col)
    midi = pins == 5
    radius = 6.3 if midi else (8.6 if pins == 14 else 8.1)
    black = mats["socket_shell"]
    insert = mats["socket_insert"]
    contact = mats["midi_contact"]
    circular_trim(parts, "DIN surround", 6.82 if midi else radius + .4,
                  radius + .18, radius - .15, mats["chassis"])
    parts.disc("DIN outer sleeve", (0,0,-1.65), radius, 3, black, .12, radius-1.05)
    parts.disc("DIN backing", (0,0,-3.3), radius, .55, mats["dark_interior"])
    parts.box("Polarising key", (0,radius-1.68,-1.85), (2.3,2,2.75), black, .14)
    face = parts.disc("DIN insert", (0,0,-1.99), radius-1.88, 2.36, insert, .12)
    # Socket views in Atari's service manual, figures for MIDI, video and floppy.
    if midi:
        contacts = [(3.1*math.cos(a*math.pi/4), -3.1*math.sin(a*math.pi/4)) for a in range(5)]
    elif pins == 14:
        contacts = [(4.8*math.sin(i*math.pi/6), -4.8*math.cos(i*math.pi/6))
                    for i in range(-5,6)]
        contacts.extend([(-1.83,0), (1.83,0), (0,-2)])
    else:
        contacts = [(x,y) for y in (3.5,1,-1.5) for x in (-3.75,-1.25,1.25,3.75)]
        contacts.append((0,-4.55))

    # Drill all contact openings in one operation, with a bevel at each mouth.
    cutters = bmesh.new()
    for x,y in contacts:
        transform = Matrix.Translation(mm((x,y,-2)))
        if pins == 14:
            # Radial slots in the floppy socket moulding.
            transform @= Matrix.Rotation(math.atan2(y,x), 4, "Z")
            transform @= Matrix.Diagonal((1.47, .83, 1, 1))
        bmesh.ops.create_cone(cutters, cap_ends=True, segments=24, radius1=.00066,
                              radius2=.00066, depth=.004, matrix=transform)
        parts.disc("Socket ferrule", (x,y,-2.25), .67, 1.2, contact, .035, .51)
    tool = make_mesh_obj("Contact cutters", cutters, col, mount)
    subtract(face, tool)
    for poly in face.data.polygons:
        if abs(poly.normal.z) > .999:
            poly.use_smooth = False
    rim = face.modifiers.new("Contact chamfers", "BEVEL")
    rim.width, rim.segments = .000095, 3
    mount.location = mm(position)
    if not midi:
        mount.location.y -= .000015
    mount.rotation_euler = (math.pi/2, 0, -math.pi/2 if midi else math.pi)


def build_left_ports(root, cols, mats):
    c_left = cols["Ports_Left"]
    parts = Parts(root, c_left)
    for y, label in [(149, "Out"), (126, "In")]:
        build_din(root, c_left, mats, "MIDI " + label, (-229,y,13.5), 5)
        stamp = parts.stamp(label, (-229.04,y,4.55), 3.6, mats["chassis"])
        stamp.rotation_euler = (math.pi/2,0,-math.pi/2)

        # Moulded musical note, offset from the direction legend.
        stem = y + (5 if label == "In" else 6)
        note = parts.disc("MIDI note", (-229.08,stem,3.86), .61, .16, mats["chassis"], .04)
        note.rotation_euler.y = math.pi/2
        parts.box("Note stem", (-229.08,stem-.48,4.95), (.15,.26,2.35), mats["chassis"], .04)
        parts.cable("Note flag", [(-229.08,stem-.48,6.05),(-229.08,stem-1.5,5.65)],
                    .16, mats["chassis"])

    # Deeply recessed 40-Pin Cartridge Port inside X = -0.214 alcove (Y = 0.054..0.110, Z = 0.009..0.018)
    # Real 3D physical divider ribs + 40 physical 3D metallic spring-contact blades!
    bm_cart_blk = bmesh.new()
    bm_cart_mtl = bmesh.new()
    cy0, cy1 = 0.054, 0.110
    cz0, cz1 = 0.0095, 0.0175
    x_cb = -0.2140  # back of alcove
    x_cf = -0.2195  # front of connector housing (still 15.5 mm recessed inside outer -0.235 skirt!)

    # Keep the existing frame and contact topology. Only the lower edge
    # exposes the dull shield, the top and side lips are moulded nylon.
    for y0, y1, z0, z1, slot in [
        (cy0-.0015, cy1+.0015, cz1, cz1+.0010, 2),
        (cy0-.0015, cy1+.0015, cz0-.0010, cz0, 1),
        (cy0-.0015, cy0, cz0-.0010, cz1+.0010, 2),
        (cy1, cy1+.0015, cz0-.0010, cz1+.0010, 2),
    ]:
        start = len(bm_cart_mtl.faces)
        add_box_bm(bm_cart_mtl, x_cf-.0015, x_cb, y0, y1, z0, z1)
        for face in list(bm_cart_mtl.faces)[start:]:
            face.material_index = slot

    # Molded black 40-pin card-edge socket: solid top/bottom walls + end cheeks + back wall
    z_slot0, z_slot1 = 0.0122, 0.0148  # 2.6 mm horizontal card slot
    add_box_bm(bm_cart_blk, x_cf, x_cb, cy0, cy1, z_slot1 + 0.0012, cz1)
    add_box_bm(bm_cart_blk, x_cf, x_cb, cy0, cy1, cz0, z_slot0 - 0.0012)
    add_box_bm(bm_cart_blk, x_cf, x_cb, cy0, cy0 + 0.0018, z_slot0 - 0.0012, z_slot1 + 0.0012)
    add_box_bm(bm_cart_blk, x_cf, x_cb, cy1 - 0.0018, cy1, z_slot0 - 0.0012, z_slot1 + 0.0012)
    add_box_bm(bm_cart_blk, x_cb - 0.0012, x_cb, cy0, cy1, cz0, cz1)

    # 21 physical plastic divider ribs along top & bottom edges of the slot + 20 physical 3D metal pins each!
    y_span_start = cy0 + 0.0022
    y_span_end = cy1 - 0.0022
    pitch_y = (y_span_end - y_span_start) / 20.0
    for r_idx in range(21):
        ry = y_span_start + r_idx * pitch_y
        add_box_bm(bm_cart_blk, x_cf, x_cb - 0.0012, ry - 0.00028, ry + 0.00028, z_slot1, z_slot1 + 0.0012)
        add_box_bm(bm_cart_blk, x_cf, x_cb - 0.0012, ry - 0.00028, ry + 0.00028, z_slot0 - 0.0012, z_slot0)

    for p_idx in range(20):
        py = y_span_start + (p_idx + 0.5) * pitch_y
        # Physical 3D metallic spring-contact blades recessed inside each slot
        add_box_bm(bm_cart_mtl, x_cf + 0.0008, x_cb - 0.0012, py - 0.00022, py + 0.00022, z_slot1 - 0.0004, z_slot1 + 0.0008)
        add_box_bm(bm_cart_mtl, x_cf + 0.0008, x_cb - 0.0012, py - 0.00022, py + 0.00022, z_slot0 - 0.0008, z_slot0 + 0.0004)

    make_mesh_obj("Left_Cartridge_Housing", bm_cart_blk, c_left, root, mats["socket_shell"])
    pins = make_mesh_obj("Left_Cartridge_Pins", bm_cart_mtl, c_left, root, mats["cart_contact"])
    pins.data.materials.append(mats["cart_shield"])
    pins.data.materials.append(mats["socket_shell"])


# ---------------------------------------------------------------------------
# 6. Rear I/O Panel & Underside Mouse/Joystick Ports
# ---------------------------------------------------------------------------

def dsub_loop_pts(cx, cz, w_top, w_bot, hh, r_corner=0.0022):
    """Generate a smooth rounded-corner D-shaped trapezoidal loop in XZ."""
    pts = []
    # Top-right, Bottom-right, Bottom-left, Top-left rounded corners (CCW)
    ht = w_top * 0.5
    hb = w_bot * 0.5
    corners = [
        (cx + ht - r_corner, cz + hh - r_corner, 0.0, math.pi * 0.5),
        (cx - ht + r_corner, cz + hh - r_corner, math.pi * 0.5, math.pi),
        (cx - hb + r_corner, cz - hh + r_corner, math.pi, math.pi * 1.5),
        (cx + hb - r_corner, cz - hh + r_corner, math.pi * 1.5, math.pi * 2.0),
    ]
    for ccx, ccz, a0, a1 in corners:
        for s in range(10):
            ang = a0 + (a1 - a0) * (s / 9.0)
            pts.append((ccx + r_corner * math.cos(ang), ccz + r_corner * math.sin(ang)))
    return pts


def add_hollow_hex_standoff(bm_metal, bm_black, x, y_base, z, r_outer=0.0025, r_inner=0.0012, length=0.0040):
    """Add a true 3D hollow metallic hex jackscrew standoff with dark threaded center hole."""
    # Base circular washer collar
    bmesh.ops.create_cone(
        bm_metal, cap_ends=True, cap_tris=False, segments=16,
        radius1=r_outer * 1.15, radius2=r_outer * 1.15, depth=0.0008,
        matrix=Matrix.Translation((x, y_base + 0.0004, z)) @ Matrix.Rotation(math.radians(90.0), 4, "X"),
    )
    # Hollow 6-sided hex prism (outer hex + inner circular bore)
    y0 = y_base + 0.0008
    y1 = y_base + 0.0008 + length
    v_o0, v_o1, v_i0, v_i1 = [], [], [], []
    for k in range(6):
        ang = 2.0 * math.pi * k / 6.0
        ca, sa = math.cos(ang), math.sin(ang)
        v_o0.append(bm_metal.verts.new((x + r_outer * ca, y0, z + r_outer * sa)))
        v_o1.append(bm_metal.verts.new((x + r_outer * ca, y1, z + r_outer * sa)))
        v_i0.append(bm_metal.verts.new((x + r_inner * ca, y0, z + r_inner * sa)))
        v_i1.append(bm_metal.verts.new((x + r_inner * ca, y1, z + r_inner * sa)))
    for k in range(6):
        kn = (k + 1) % 6
        bm_metal.faces.new([v_o0[k], v_o0[kn], v_o1[kn], v_o1[k]])
        bm_metal.faces.new([v_i0[kn], v_i0[k], v_i1[k], v_i1[kn]])
        bm_metal.faces.new([v_i1[k], v_o1[k], v_o1[kn], v_i1[kn]])
    # Dark threaded inner core at bottom of bore
    bmesh.ops.create_cone(
        bm_black, cap_ends=True, cap_tris=False, segments=8,
        radius1=r_inner * 0.98, radius2=r_inner * 0.98, depth=0.0012,
        matrix=Matrix.Translation((x, y0 + 0.0008, z)) @ Matrix.Rotation(math.radians(90.0), 4, "X"),
    )


def add_curved_dsub_shroud(bm_metal, bm_black, bm_pins, x_center, z_center, width, n_top=13, n_bot=12, is_male=True, hd15=False):
    """Add a realistic curved D-shaped trapezoidal hollow silver metal D-sub port recessed in cutout."""
    y_back = 0.1125  # recessed 1.5 mm inside Y=0.114 rear panel
    rear = not hd15
    if rear:
        y_back = .1096
    y_front = .1164 if rear else .1185
    wall_t = .0005 if rear else .00085
    w_top = width * 0.96
    w_bot = width * 0.84
    hh = 0.0052

    # Stamped silver mounting flange
    fw = width * 0.64
    fh = 0.0070
    if not rear:
        add_box_bm(bm_metal, x_center - fw, x_center + fw, y_back, y_back + 0.0014, z_center - fh, z_center + fh)

    # True curved D-shaped HOLLOW rolled-steel shroud
    out_pts = dsub_loop_pts(x_center, z_center, w_top, w_bot, hh, r_corner=0.0022)
    in_pts = dsub_loop_pts(x_center, z_center, w_top - 2 * wall_t, w_bot - 2 * wall_t, hh - wall_t, r_corner=0.0014)
    n = len(out_pts)

    vo0 = [bm_metal.verts.new((px, y_back + 0.0014, pz)) for px, pz in out_pts]
    vo1 = [bm_metal.verts.new((px, y_front, pz)) for px, pz in out_pts]
    vi0 = [bm_metal.verts.new((px, y_back + 0.0014, pz)) for px, pz in in_pts]
    vi1 = [bm_metal.verts.new((px, y_front, pz)) for px, pz in in_pts]

    for i in range(n):
        j = (i + 1) % n
        f_out = bm_metal.faces.new([vo0[i], vo0[j], vo1[j], vo1[i]])
        f_in = bm_metal.faces.new([vi0[j], vi0[i], vi1[i], vi1[j]])
        bm_metal.faces.new([vi1[i], vo1[i], vo1[j], vi1[j]])
        f_out.smooth = True
        f_in.smooth = True

    # Recessed dark pin/socket insulator block inside the hollow D-shaped shroud
    y_ins = y_back + 0.0026 if is_male else y_front - (.00025 if rear else .0012)
    v_ins0 = [bm_black.verts.new((px, y_back + 0.0012, pz)) for px, pz in in_pts]
    v_ins1 = [bm_black.verts.new((px, y_ins, pz)) for px, pz in in_pts]
    if is_male:
        bm_black.faces.new(v_ins1)
    else:
        # The sockets share one perforated face. Triangulate around all the bores.
        boundary = [bm_black.edges.new((v_ins1[i], v_ins1[(i+1)%n])) for i in range(n)]
    for i in range(n):
        j = (i + 1) % n
        bm_black.faces.new([v_ins0[i], v_ins0[j], v_ins1[j], v_ins1[i]])

    # Mounting screws on the enhanced joystick connectors.
    if hd15:
        for sx in (-width * 0.56, width * 0.56):
            add_hollow_hex_standoff(bm_metal, bm_black, x_center + sx, y_back + 0.0014, z_center)

    # Pins (male) or real dark recessed socket holes (female - NO protruding white dots!)
    # HD-15 uses three staggered rows in a DE shell. Standard D-subs use two.
    if hd15:
        pitch = .00229
        rows = [(5, .00198, -.00057), (5, 0, .00057), (5, -.00198, -.00057)]
    else:
        pitch = .00277
        rows = [(n_top, .0014, 0), (n_bot, -.0014, 0)]
    for count, dz, stagger in rows:
        pz = z_center + dz
        for c in range(count):
            px = x_center + stagger + (c - (count - 1) / 2) * pitch
            if is_male:
                bmesh.ops.create_cone(
                    bm_pins,
                    cap_ends=True,
                    cap_tris=False,
                    segments=16,
                    radius1=0.00042,
                    radius2=0.00038,
                    depth=0.0032,
                    matrix=Matrix.Translation((px, y_ins + 0.0014, pz)) @ Matrix.Rotation(math.radians(90.0), 4, "X"),
                )
            else:
                rings = []
                for r,y in [(.00079,y_ins),(.00059,y_ins-.00019),(.00059,y_ins-.0016)]:
                    rings.append([bm_black.verts.new((px+r*math.cos(k*math.tau/20),y,
                                                       pz+r*math.sin(k*math.tau/20)))
                                  for k in range(20)])
                for k in range(20):
                    k1 = (k+1) % 20
                    boundary.append(bm_black.edges.new((rings[0][k], rings[0][k1])))
                    for a,b in zip(rings, rings[1:]):
                        bm_black.faces.new([a[k], a[k1], b[k1], b[k]])
                bm_black.faces.new(rings[-1])
                add_hollow_ring_bm(bm_metal, (px, y_ins-.00095, pz), .0006, .00046, .0008, 20)
    if not is_male:
        bmesh.ops.triangle_fill(bm_black, edges=boundary, normal=Vector((0,1,0)),
                                use_beauty=True, use_dissolve=False)


def add_hollow_ring_bm(bm, center, r_outer, r_inner, depth, segments=24):
    """Add a hollow cylindrical collar/barrel oriented along +Y."""
    cx, cy, cz = center
    y0 = cy - depth * 0.5
    y1 = cy + depth * 0.5
    v_out0, v_out1, v_in0, v_in1 = [], [], [], []
    for i in range(segments):
        ang = 2.0 * math.pi * i / segments
        ca, sa = math.cos(ang), math.sin(ang)
        v_out0.append(bm.verts.new((cx + r_outer * ca, y0, cz + r_outer * sa)))
        v_out1.append(bm.verts.new((cx + r_outer * ca, y1, cz + r_outer * sa)))
        v_in0.append(bm.verts.new((cx + r_inner * ca, y0, cz + r_inner * sa)))
        v_in1.append(bm.verts.new((cx + r_inner * ca, y1, cz + r_inner * sa)))
    for i in range(segments):
        j = (i + 1) % segments
        f_out = bm.faces.new([v_out0[i], v_out0[j], v_out1[j], v_out1[i]])
        f_in = bm.faces.new([v_in0[j], v_in0[i], v_in1[i], v_in1[j]])
        f_f = bm.faces.new([v_in1[i], v_out1[i], v_out1[j], v_in1[j]])
        f_b = bm.faces.new([v_out0[i], v_in0[i], v_in0[j], v_out0[j]])
        f_out.smooth = True
        f_in.smooth = True


def build_rear_ports(root, cols, mats, ste):
    c_rear = cols["Ports_Rear"]

    layout = rear_layout(ste)
    p = Parts(root, c_rear)
    nickel = material("Socket • satin nickel", (.56,.54,.51), .29, 1)
    plate = material("Socket • dull zinc", (.43,.42,.40), .44, 1, .035)
    pins = material("Contacts • pale gold", (.76,.56,.31), .31, 1)
    nylon = mats["socket_insert"]
    black = mats["socket_shell"]
    ivory = mats["switch_white"]

    def axial(name, pos, *args):
        obj = p.disc(name, pos, *args)
        obj.rotation_euler.x = -math.pi/2
        return obj

    metal_mesh, insert_mesh, pin_mesh = (bmesh.new() for _ in range(3))
    for name in ("Modem", "Printer", "Hard Disk"):
        x,z,w,h = layout[name]
        small = name == "Hard Disk"
        count = 10 if small else 13
        add_curved_dsub_shroud(metal_mesh, insert_mesh, pin_mesh, x/1000, z/1000,
                               .035 if small else .043, count, count-1, name=="Modem")
        p.box(name+" shadow", (x,108,z), (w+1,2,h+1), black)
        p.box(name+" flange", (x,110.25,z), (w-.55,1.5,h-1), plate, .47)
        for side in (-1,1):
            cx = x + side*(19.3 if small else 23.52)
            axial("Spring washer", (cx,111.3,z), 3.05,.6,plate,.07)
            stud = p.turn("Jack screw", (cx,111.6,z),
                          [(2.72,0),(2.72,4.4),(2.48,4.65)],
                          nickel, sides=6)
            stud.rotation_euler.x = -math.pi/2
            subtract(stud, axial("Bore", (cx,114,z), 1.24,6,black,0))
            axial("Thread shadow", (cx,112,z), 1.26,.3,black,.02)
    make_mesh_obj("Rear_Ports_Metal", metal_mesh, c_rear, root, nickel, bevel=.00009)
    make_mesh_obj("Rear_Ports_Black", insert_mesh, c_rear, root, nylon)
    make_mesh_obj("Rear_Ports_Pins", pin_mesh, c_rear, root, pins, bevel=.00009)

    for name, count in [("Floppy Disk",14),("Monitor",13)]:
        x,z,_,_ = layout[name]
        build_din(root, c_rear, mats, name+" DIN", (x,114,z), count)

    x,z,_,_ = layout["Television"]
    rf = bpy.data.objects.new("Television RF", None)
    link_obj(rf, c_rear, root)
    rf.location = mm((x,113.985,z))
    rf.rotation_euler = (math.pi/2,0,math.pi)
    trim = Parts(rf, c_rear)
    circular_trim(trim, "RF surround", 5, 4.95, 4.82, mats["chassis"])
    trim.disc("RF backing", (0,0,-3), 5,.7,black)
    trim.disc("RF barrel", (0,0,-.8), 4.15,4.2,nickel,.12,3.48)
    trim.disc("RF rolled lip", (0,0,1.2), 4.27,.55,nickel,.1,3.44)
    phenolic = material("RF • phenolic", (.084,.043,.029), .46)
    trim.disc("RF dielectric", (0,0,-.95), 3.5,3.4,phenolic,.08,1.55)
    trim.disc("RF contact", (0,0,-1), 1.56,3,pins,.06,1.22)

    if ste:
        for channel, colour in [("R", (.54,.012,.008)), ("L", (.84,.81,.74))]:
            x,z,_,_ = layout[channel]
            insulator = material("RCA "+channel, colour)
            axial("Stereo barrel", (x,115,z), 4.7,9,nickel,.1,3.5)
            axial("Stereo_"+channel, (x,115,z), 3.5,8,insulator,.08,1.6)
            axial("Stereo contact", (x,114,z), 1.6,8,nickel,.05,1.3)
            p.box("Audio backing", (x,110,z), (10,2,10), black)

    x,z,w,h = layout["Switch"]
    p.box("Switch recess", (x,108,z), (w+1,3,h+1), black)
    rocker = p.box("Power rocker", (x,112.4,z), (21,7.6,5.6), ivory, .46)
    rocker.rotation_euler.z = -.216
    x,z,w,h = layout["Reset"]
    p.box("Reset recess", (x,110,z), (w+1,2,h+1), black)
    button = p.box("Reset cap", (x,114,z), (5,7,5), ivory,.38)
    subtract(button, axial("Mould dimple", (x,117.65,z), 1.15,1.15,ivory,.2))

    x,z,w,h = layout["Power"]
    # Keyed IEC C14 inlet with a recessed face and longer earth blade.
    p.box("IEC backing", (x,99.5,z), (w,2,h), black,.6)
    # Round the moulded bezel independently of the keyway.
    bezel = p.box("IEC bezel", (x,113,z), (w+.8,3,h+.8), black, 1.45)
    subtract(bezel, p.box("IEC mouth", (x,113,z), (28,5,16), black, 1.1))
    outer = [(-15.5,-9.5),(15.5,-9.5),(15.5,8),(14,9.5),(-14,9.5),(-15.5,8)]
    inner = [(-13.6,-7.7),(13.6,-7.7),(13.6,3.1),(9,7.7),(-9,7.7),(-13.6,3.1)]
    p.loft("IEC collar", [[(x+u,y,z+v) for u,v in shape]
                          for shape,y in [(outer,100),(outer,113.3),
                                          (inner,113.3),(inner,100)]],
           black, bevel=.7, loop=True)
    blade = material("IEC • brushed contacts", (.42,.41,.39), .48, 1)
    for dx,dz,length in [(-7,-2.7,9),(7,-2.7,9),(0,3.3,11)]:
        p.box("IEC blade", (x+dx,100+length/2,z+dz), (2,length,4), blade,.5)


def underside_z(y):
    """The original lower case taper, in millimetres."""
    return 8.4 + (-96-y)*6.6/18 if y < -96 else 2 + max(0, -25-y)*6.4/71


def controller_bay(p, lower, mats, steel):
    """UK 520STFM underside, viewed from the front edge of the keyboard."""
    plastic = mats["chassis"]
    nylon = mats["socket_shell"]
    # Narrow the cable exit around the foot and round the two inner shoulders.
    path = [(151,-38), (223,-38), (223,-79), (219,-79)]
    for i in range(1,13):
        a = math.pi*i/24
        path.append((219-10*math.sin(a), -89+10*math.cos(a)))
    path.extend([(209,-116), (164,-116), (164,-89)])
    for i in range(1,13):
        a = math.pi*i/24
        path.append((154+10*math.cos(a), -89+10*math.sin(a)))
    path.append((151,-79))
    subtract(lower, p.loft("Cable well", [[(x,y,z) for x,y in path]
                                          for z in (-2,36)], plastic, bevel=1.35))

    # The grey keyboard shield follows the underside of the sloping deck.
    def shield_z(y):
        return deck_z(y/1000)*1000 - 10.8

    shield = material("Keyboard • passivated steel", (.39,.406,.403), .58, .83, .04)
    p.loft("Keyboard shield", [[(x,y,shield_z(y)+dz) for x,dz in
                                [(150,0),(224,0),(224,.65),(150,.65)]]
                               for y in (-96,-34)], shield, bevel=.16)
    p.disc("Shield screw", (180,-60,shield_z(-60)-.12), 1.95,.72,steel,.22).rotation_euler.x = DECK_SLOPE
    for angle in (0, math.pi/2):
        slot = p.box("Shield cross", (180,-60,shield_z(-60)-.48),
                     (2.35,.43,.09),nylon,.04)
        slot.rotation_euler = (Matrix.Rotation(DECK_SLOPE,3,'X') @
                               Matrix.Rotation(angle+.4,3,'Z')).to_euler()

    for x, port in [(203,1), (171,0)]:
        # Separate openings and a solid ABS web between the two plugs.
        subtract(lower, p.box("Socket opening", (x,-36,28.45), (21.6,14,12.6),plastic,1.05))
        p.box("Controller socket "+str(port), (x,-30,27.1), (21.5,4.2,12),nylon,.54)

        def ring(y, inset):
            # Wide side and five pins towards the outside of the base.
            outline = dsub_loop_pts(x, -27.25, 17.3-2*inset, 15-2*inset,
                                    4.84-inset, 2.05-inset)
            return [(u,y,-v) for u,v in outline]

        p.loft("DE9 moulded rim "+str(port),
               [ring(-32,0), ring(-37.25,0), ring(-37.25,.84), ring(-32,.84)],
               nylon, bevel=.13, loop=True)
        p.loft("DE9 contact carrier", [ring(-32,.8), ring(-33,.8)], mats["socket_insert"])
        for row, count in enumerate((5,4)):
            for i in range(count):
                pos = (x+(i-(count-1)/2)*2.77, -32.85, 25.83+row*2.84)
                pin = p.turn("DE9 port %d pin %d" % (port, row*5+i+1), pos,
                             [(.49,0),(.49,.55),(.435,.68),(.435,4.02),
                              (.38,4.17),(.27,4.29),(.14,4.36)], steel, sides=24)
                pin.rotation_euler.x = math.pi/2

    # Raised legends read left to right when the machine is turned over.
    def relief(cx, cy, lines):
        for line in lines:
            ob = p.cable("Controller legend",
                         [(cx-u,cy+v,underside_z(cy+v)-.03) for u,v in line], .2, plastic)
            ob.data.resolution_u = 1
            for point in ob.data.splines[0].bezier_points:
                point.handle_left_type = point.handle_right_type = "VECTOR"

    stick = [[(-2.8,-.2),(0,-2.3),(2.8,-.2),(1,1.35)], [(-2.8,-.2),(-1,1.35)],
             [(-2.8,-.2),(-2.8,-1.5),(0,-3.6),(2.8,-1.5),(2.8,-.2)],
             [(0,-2.3),(0,-3.6)], [(-.5,0),(-.4,2.4),(.4,2.4),(.5,0),(-.5,0)]]
    for x in (203,174.5):
        relief(x,-28,stick)
        p.disc("Joystick ball", (x,-24.9,1.91),.94,.46,plastic,.22)
    relief(167.5,-28, [[(-2,.2),(-2,-1.3),(0,-3),(2,-1.3),(2,.2),(0,2.5),(-2,.2),
                        (0,-1.6),(2,.2)], [(-1,1.4),(1,-.4)], [(0,.5),(.95,1.5)]])
    relief(203,-35, [[(0,-1.25),(0,1.25)]])
    relief(171,-35, [[(1.2*math.cos(i*math.pi/12),1.15*math.sin(i*math.pi/12))
                      for i in range(25)]])


def rating_plate(p, model, plastic):
    """Screen-printed UK plate. Leave the individual machine number unstamped."""
    film = material("Rating plate • warm grey", (.246,.244,.234), .41, .17, .06)
    ink = material("Rating plate • ivory ink", (.84,.83,.79), .52)
    p.box("Rating plate rim", (0,29,1.89), (208,46.5,1.6), plastic,.79)
    p.box("Rating plate edge", (0,29,1.16), (204.6,43.4,.5),
          material("Plate edge", (.068,.063,.058),.6),.24)
    p.box("UK rating plate", (0,29,.96), (204,43,.56), film,.27)

    def print_line(text, x, y, size, mat=ink):
        ob = p.stamp(text, (-x,y,.6 if mat == film else .651), size, mat)
        ob.rotation_euler.y = math.pi
        ob.data.extrude = .000012
        ob.data.bevel_depth = .000006
        ob.data.align_x = "LEFT"
        ob.data.space_character = 1.12

    for x,y,w in [(0,37.8,196),(-49.5,19.1,97)]:
        p.box("Printed rule", (x,y,.65), (w,.22,.04), ink,0)
    for sign in (-1,0,1):
        strokes = []
        for i in range(20):
            t = i/19
            x = 93 + sign*(1.58 + 3.4*t**3)
            y = 48.6 - t*8.6
            width = .57 + abs(sign)*.25*t
            strokes.append([(x+u,y,z) for u,z in
                            [(-width,.63),(width,.63),(width,.68),(-width,.68)]])
        p.loft("Printed Fuji", strokes, ink)
    print_line("ATARI", -86.5,44.2,11.8)
    print_line(model, -97.8,34.4,4.25)
    print_line("ATARI  CORPORATION", -96,28.6,2.42)
    print_line("MADE  IN  TAIWAN", -96,24.6,2.42)
    for y in (22.5,30.8):
        p.box("Origin rule", (78,y,.65), (40,.18,.04), ink,0)
    for x in (58,98):
        p.box("Origin rule", (x,26.65,.65), (.18,8.3,.04), ink,0)
    print_line("220–240V~     50Hz     0.5A    120W", 27,44.1,3.65)
    p.box("Warning stripe", (-49,33,.65), (98,3.95,.04), ink,0)
    print_line("CAUTION", 1,33,3.25,film)
    print_line("WARNING", 52,33,3.25,film)
    print_line("To prevent electric shock, do not", 1,28.4,2.3)
    print_line("remove cover. Refer servicing to", 1,25.8,2.3)
    print_line("qualified service personnel.", 1,23.2,2.3)
    print_line("THIS EQUIPMENT MUST BE EARTHED", 53,28.4,2.03)
    print_line("ATARI  CORPORATION,  SUNNYVALE,  CA.  94086", 20,16.6,2.73)
    print_line("SERIAL  NUMBER:", 15,11.1,3)


def build_underside(root, cols, mats, model):
    p = Parts(root, cols["Underside"])
    lower = bpy.data.objects["Chassis_Lower_Body"]
    steel = material("DE9 • bright tin", (.69,.68,.64), .23, 1)
    controller_bay(p, lower, mats, steel)
    plastic = mats["chassis"]
    dark = mats["dark_interior"]
    # Complete the underside inside the original rear outline, allowing for
    # the step at the cartridge socket and the MIDI connector wall.
    contour = [(-234.6,32.04),(229,32.04),(229,169.6),(-234.6,169.6),(-234.6,164),
               (-228.65,164),(-228.65,112),(-213.95,112),(-213.95,52),(-234.6,52)]
    p.box("Drive sill", (231.55,101,11.6), (6.4,137.9,1.3), plastic,.35)
    p.box("Inset base wall", (227,101,8.3), (4,137.9,6.2), plastic,.35)
    floor = p.loft("Drive bay floor", [[(x,y,z) for x,y in contour] for z in (2,5.6)],
                   plastic, bevel=.28)

    # Machine the slots in banks. Their end cuts run parallel to the case edge.
    def vents(target, banks):
        cutters = bmesh.new()
        for x,y,count,length in banks:
            for n in range(count):
                x0 = x - 5.65*n
                corners = [(x0,y), (x0+1.52,y), (x0+1.52+length,y+length),
                           (x0+length,y+length)]
                rings = [[cutters.verts.new(mm((u,v,z))) for u,v in corners]
                         for z in (-1,underside_z(y)+3)]
                for ring in rings:
                    cutters.faces.new(ring)
                for i in range(4):
                    cutters.faces.new([rings[0][i-1],rings[0][i],rings[1][i],rings[1][i-1]])
        tool = make_mesh_obj("Cooling slot cutters", cutters, cols["Underside"], root)
        subtract(target, tool)
        for face in target.data.polygons:
            if abs(face.normal.z) > .99:
                face.use_smooth = False
        # Limit the lip radius to new cuts. The perimeter already has its
        # original edge treatment and must stay identical across builds.
        group = target.vertex_groups.new(name="Vent lips")
        indices = [v.index for v in target.data.vertices
                   if any(y-.01 <= v.co.y*1000 <= y+length+.01 and
                          x-5.65*(count-1)-.01 <= v.co.x*1000 <= x+length+1.54
                          for x,y,count,length in banks)]
        group.add(indices, 1, 'REPLACE')
        edge = target.modifiers.new("Slot edge radius", "BEVEL")
        edge.limit_method, edge.vertex_group = "VGROUP", group.name
        edge.width, edge.segments = .00011, 3

    vents(floor, [(169,89,66,29)])
    p.box("Vent shadow", (0,103,6.6), (416,34,1), dark, .18)
    vents(lower, [(169,-20,66,23.5), (72,-92,22,23), (-65,-92,25,23)])

    # Keep the port apertures flat after the booleans.
    for face in lower.data.polygons:
        if abs(face.normal.y) > .999:
            face.use_smooth = False

    # The countersunk screws around the disk drive have round wells.
    # Shell screws have rounded square wells.
    for x,y,square in [(161,156,True),(130,143,False),(49,148,True),
                       (-61,132,True),(-195,137,True),(205,21,False),(130,21,False),
                       (44,-96,True)]:
        z = underside_z(y) - (1.18 if y < -90 else 0)
        target = floor if y > 31 else lower
        if square:
            cutter = p.box("Screw recess", (x,y,z), (7.4,7.4,6.4), dark,1.35)
        else:
            cutter = p.disc("Screw recess", (x,y,z),3.55,6.4,dark,.16)
        subtract(target, cutter)
        p.disc("Screw seat", (x,y,z+3),3.36,.38,dark,.1)
        head = p.disc("Case screw", (x,y,z+2.42),2.48,1.08,steel,.43)
        for a in (.34, .34+math.pi/2):
            cutter = p.box("Phillips recess", (x,y,z+1.94), (3.42,.74,.96),dark,.09)
            cutter.rotation_euler.z = a
            subtract(head, cutter)

    subtract(floor, p.disc("Access hole", (-30,137,3), 2.67,8,dark))
    p.disc("Access backing", (-30,137,6), 3.3,.7,dark)
    for x in (-217,217):
        for y in (-88,159):
            h = underside_z(y)
            if y < 0:
                p.disc("Front foot boss", (x,y,(h+3)/2),7.65,h-1,plastic,.75)
            p.disc("Foot seat", (x,y,1.97),6.96,.59,plastic,.21)
            p.disc("Rubber_Feet", (x,y,1),6.19,2,mats["rubber"],.79)
    existing = set(cols["Underside"].objects)
    rating_plate(p, model, plastic)
    for ob in set(cols["Underside"].objects) - existing:
        ob.location.y += .017


# ---------------------------------------------------------------------------
# 7. Studio Lighting & Cameras
# ---------------------------------------------------------------------------

def setup_studio_and_cameras():
    c_env = get_or_create_collection("Studio_Environment")

    # World neutral light grey studio
    world = bpy.data.worlds.new("Studio_World")
    bpy.context.scene.world = world
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.16, 0.165, 0.175, 1.0)
    bg.inputs["Strength"].default_value = 0.35

    # Studio backdrop floor plane
    bm_floor = bmesh.new()
    bmesh.ops.create_grid(bm_floor, x_segments=4, y_segments=4, size=30.0)
    mat_floor = bpy.data.materials.new("MAT_Studio_Floor")
    bsdf = mat_floor.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.075, 0.086, 0.1, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.70
    make_mesh_obj("Studio_Floor", bm_floor, c_env, mat=mat_floor)

    def add_area_light(name, loc, rot_deg, energy, size, color=(1.0, 1.0, 1.0)):
        ldata = bpy.data.lights.new(name, type="AREA")
        ldata.energy = energy
        ldata.size = size
        ldata.color = color
        lobj = bpy.data.objects.new(name, ldata)
        lobj.location = loc
        lobj.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        link_obj(lobj, c_env)

    # 3-point soft studio lighting (balanced for AgX)
    add_area_light("Light_Key", (-0.55, -0.56, 0.85), (42, 0, -35), energy=11.0, size=0.62, color=(1.0, 0.99, 0.97))
    add_area_light("Light_Fill", (0.75, -0.45, 0.55), (55, 0, 52), energy=4.5, size=1.10, color=(0.94, 0.97, 1.0))
    add_area_light("Light_Rim", (0.64, 0.65, 0.53), (-48, 0, 0), energy=6.0, size=0.65, color=(1.0, 1.0, 1.0))

    add_area_light("Light_Left", (-.62, .308, .23), (0, -64, -31), energy=2.2, size=.47)

    add_area_light("Light_IO", (0, .58, .085), (-82, 0, 0), energy=1.45, size=.4)

    # Target empty for camera aiming
    target = bpy.data.objects.new("Cam_Target", None)
    target.location = (0.0, 0.0, 0.030)
    link_obj(target, c_env)

    def add_cam(name, loc, target_loc=(0.0, 0.0, 0.030), lens=55.0):
        cdata = bpy.data.cameras.new(name)
        cdata.lens = lens
        cdata.clip_start = 0.01
        cobj = bpy.data.objects.new(name, cdata)
        cobj.location = loc
        direction = Vector(target_loc) - Vector(loc)
        cobj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        link_obj(cobj, c_env)
        return cobj

    cams = {
        "reference": add_cam("Cam_UK_STFM", (.39, -1.02, .69), (0, .018, .032), lens=74),
        "hero": add_cam("Cam_Hero_34", (0.42, -0.83, 0.54), (0.0, 0.0, 0.022), lens=59.0),
        "top": add_cam("Cam_Top", (0.0, -0.005, 0.95), (0.0, 0.0, 0.024), lens=55.0),
        "rear": add_cam("Cam_Rear", (0.0, 0.84, 0.12), (0.0, 0.11, 0.022), lens=50.0),
        "left": add_cam("Cam_Left", (-0.7, 0.0, 0.075), (-0.18, 0.0, 0.022), lens=55.0),
        "right": add_cam("Cam_Right", (0.70, -0.05, 0.09), (0.18, 0.0, 0.022), lens=55.0),
        "closeup": add_cam("Cam_Closeup_Badge_Keys", (0.16, -0.21, 0.235), (0.156, 0.012, 0.059), lens=65.0),
        "left_closeup": add_cam("Cam_Left_Closeup", (-0.5, 0.11, 0.035), (-0.21, 0.11, 0.021), lens=75.0),
        "rear_closeup": add_cam("Cam_Rear_Closeup", (0.05, 0.41, 0.05), (0.04, 0.16, 0.028), lens=70.0),
    }
    bpy.context.scene.camera = cams["reference"]
    return cams


def configure_cycles(samples=96, res_x=1600, res_y=1000):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"

    # AgX color management
    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - Medium High Contrast"
    except Exception:
        pass
    scene.view_settings.exposure = 0.0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=str.upper, default="520STFM",
                        choices=("520STFM", "1040STFM", "520STE", "1040STE"))
    parser.add_argument("--render-fast", action="store_true")
    parser.add_argument("--render-final", action="store_true")
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    args = parser.parse_args(argv)

    clear_scene()
    bpy.context.preferences.filepaths.save_version = 0
    model = args.model
    ste = model.endswith("E")
    output = BASE_DIR / f"atari_{model.lower()}.blend"

    c_root = get_or_create_collection(f"Atari_{model}")
    sub_names = [
        "Chassis", "Vents", "Keyboard", "Badge_and_LEDs",
        "Floppy_Drive", "Ports_Left", "Ports_Rear", "Underside",
    ]
    cols = {n: get_or_create_collection(n, c_root) for n in sub_names}

    root = bpy.data.objects.new(f"Atari_{model}_Root", None)
    link_obj(root, c_root)

    mats = setup_materials(model)
    build_chassis_and_vents(root, cols, mats, ste)
    build_keyboard(root, cols, mats)
    build_badge_and_leds(root, cols, mats)
    build_floppy_drive(root, cols, mats)
    build_left_ports(root, cols, mats)
    build_rear_ports(root, cols, mats, ste)
    # Move the rigid connector assemblies and their legends as a unit.
    for ob in cols["Ports_Rear"].objects:
        if ob.parent == root:
            ob.location += Vector((0, PANEL_Y-.114, PANEL_RISE))
    build_underside(root, cols, mats, model)
    if ste:
        # Enhanced joystick ports B and A, seen from the left (fig 1-3).
        parts = [bmesh.new() for _ in range(3)]
        for y in (-.018, -.053):
            add_curved_dsub_shroud(*parts, y, .0135, .019, is_male=False, hd15=True)
        for bm, mat in zip(parts[:2], ("metal", "port_black")):
            for v in bm.verts:
                v.co = (.1125 - v.co.y - .2291, v.co.x, v.co.z)
            make_mesh_obj("STE_Paddles_" + mat, bm, cols["Ports_Left"], root, mats[mat])
        parts[2].free()
        p = Parts(root, cols["Ports_Left"])
        for y, label in [(-18,"B"), (-53,"A")]:
            stamp = p.stamp(label, (-229.04,y,21.6), 3.2, mats["chassis"])
            stamp.rotation_euler = (math.pi/2,0,-math.pi/2)
    cams = setup_studio_and_cameras()
    frame_asset(root, (0, 25, 32), .68)

    if args.render_fast:
        configure_cycles(samples=24, res_x=960, res_y=600)
    else:
        configure_cycles(samples=96, res_x=1920, res_y=1200)

    # The regular key tops are albedo textures, so give solid view a matching swatch.
    mats["keycap_top"].diffuse_color = mats["keycap_side"].diffuse_color
    mats["fkey_top"].diffuse_color = mats["fkey_side"].diffuse_color
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=str(output), compress=True)
    print(f"Saved {output}")

    if args.render_fast or args.render_final:
        RENDER_DIR.mkdir(parents=True, exist_ok=True)
        for key, cam in cams.items():
            bpy.context.scene.camera = cam
            out_path = RENDER_DIR / f"{key}.png"
            bpy.context.scene.render.filepath = str(out_path)
            bpy.ops.render.render(write_still=True)
            print(f"Rendered {out_path}")


if __name__ == "__main__":
    main()
