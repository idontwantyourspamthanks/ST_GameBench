#!/usr/bin/env python3
"""
Blender 5.0 Python script to procedurally build a museum-grade, real-world-scale
PBR model of the Atari SC1224 RGB Color CRT Monitor, matched to reference photos.

Usage:
  blender --background --python resources/blender/atari-sc1224/scripts/build_atari_sc1224.py -- --render
"""

import argparse
import math
import sys
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector

SCRIPT_DIR = Path(__file__).resolve().parent
BASE_DIR = SCRIPT_DIR.parent
sys.path.insert(0, str(BASE_DIR.parent))
from hardware import Parts, subtract, frame_asset, material
TEX_DIR = BASE_DIR / "textures"
RENDER_DIR = BASE_DIR / "renders"
BLEND_OUT = BASE_DIR / "atari_sc1224.blend"

# Dimensions in meters (origin at bottom center of base, Y- = front, Y+ = rear)
CAB_W = 0.356
CAB_H = 0.290
BASE_H = 0.018
Z_TOP = BASE_H + CAB_H  # 0.308 m
ZC_OUT = BASE_H + CAB_H * 0.5  # 0.163 m

SCR_W = 0.250
SCR_H = 0.188
SCR_ZC = 0.174

Y_FRONT = -0.145
Y_COWL_BACK = -0.028
Y_REAR = 0.230
TILT_TAN = math.tan(math.radians(3.5))


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def get_or_create_collection(name: str, parent=None):
    if name in bpy.data.collections:
        return bpy.data.collections[name]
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
    for f in [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]:
        bm.faces.new([verts[i] for i in f])


def rounded_rect_points(w: float, h: float, r: float, zc: float, per_corner: int = 8):
    """Return ordered (x, z) perimeter points around a rounded rectangle (CCW from top-right)."""
    hw = w * 0.5 - r
    hh = h * 0.5 - r
    corners = [
        (hw, zc + hh, 0.0, math.pi * 0.5),
        (-hw, zc + hh, math.pi * 0.5, math.pi),
        (-hw, zc - hh, math.pi, math.pi * 1.5),
        (hw, zc - hh, math.pi * 1.5, math.pi * 2.0),
    ]
    pts = []
    for cx, cz, a0, a1 in corners:
        for i in range(per_corner + 1):
            a = a0 + (a1 - a0) * (i / per_corner)
            pts.append((cx + r * math.cos(a), cz + r * math.sin(a)))
    return pts


def load_img(filename: str, colorspace="sRGB"):
    p = TEX_DIR / filename
    if not p.exists():
        return None
    img = bpy.data.images.load(str(p), check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def setup_materials():
    mats = {}

    # 1. Atari Grey ABS (matched to build_atari_520stfm.py)
    mat = bpy.data.materials.new("MAT_SC1224_Chassis")
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = (0.325, 0.335, 0.315, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.44
    bsdf.inputs["IOR"].default_value = 1.54
    bsdf.inputs["Specular IOR Level"].default_value = 0.50
    bsdf.inputs["Coat Weight"].default_value = 0.05
    bsdf.inputs["Coat Roughness"].default_value = 0.30

    tc = nt.nodes.new("ShaderNodeTexCoord")
    vor = nt.nodes.new("ShaderNodeTexVoronoi")
    vor.inputs["Scale"].default_value = 1850.0
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 600.0
    noise.inputs["Detail"].default_value = 6.0
    mix_grain = nt.nodes.new("ShaderNodeMix")
    mix_grain.data_type = "FLOAT"
    mix_grain.inputs["Factor"].default_value = 0.35
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.095
    bump.inputs["Distance"].default_value = 0.00035

    nt.links.new(tc.outputs["Object"], vor.inputs["Vector"])
    nt.links.new(tc.outputs["Object"], noise.inputs["Vector"])
    nt.links.new(vor.outputs["Distance"], mix_grain.inputs["A"])
    nt.links.new(noise.outputs["Fac"], mix_grain.inputs["B"])
    nt.links.new(mix_grain.outputs["Result"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    mats["chassis"] = mat

    # 2. Dark Charcoal Vent Cavity / Socket / Seam
    m_dark = bpy.data.materials.new("MAT_SC1224_Dark")
    b_dark = m_dark.node_tree.nodes["Principled BSDF"]
    b_dark.inputs["Base Color"].default_value = (0.012, 0.012, 0.014, 1.0)
    b_dark.inputs["Roughness"].default_value = 0.85
    mats["dark"] = m_dark

    # 3. Cream/Beige Thumbwheel Dial
    m_dial = bpy.data.materials.new("MAT_SC1224_Dial")
    b_dial = m_dial.node_tree.nodes["Principled BSDF"]
    b_dial.inputs["Base Color"].default_value = (0.54, 0.512, 0.427, 1.0)
    b_dial.inputs["Roughness"].default_value = 0.42
    mats["dial"] = m_dial

    # 4. Brass Screw
    m_brass = bpy.data.materials.new("MAT_SC1224_Brass")
    b_br = m_brass.node_tree.nodes["Principled BSDF"]
    b_br.inputs["Base Color"].default_value = (0.76, 0.60, 0.25, 1.0)
    b_br.inputs["Metallic"].default_value = 1.0
    b_br.inputs["Roughness"].default_value = 0.28
    mats["brass"] = m_brass

    # 5. Front Parallelogram Brushed Aluminum Badge (PBR maps)
    m_badge = bpy.data.materials.new("MAT_SC1224_Badge")
    nt_b = m_badge.node_tree
    nt_b.nodes.clear()
    out_b = nt_b.nodes.new("ShaderNodeOutputMaterial")
    bsdf_b = nt_b.nodes.new("ShaderNodeBsdfPrincipled")
    tc_b = nt_b.nodes.new("ShaderNodeTexCoord")

    for fname, cs, sock in [
        ("sc1224_badge_color.png", "sRGB", "Base Color"),
        ("sc1224_badge_metallic.png", "Non-Color", "Metallic"),
        ("sc1224_badge_roughness.png", "Non-Color", "Roughness"),
    ]:
        im = load_img(fname, cs)
        if im:
            n = nt_b.nodes.new("ShaderNodeTexImage")
            n.image = im
            nt_b.links.new(tc_b.outputs["UV"], n.inputs["Vector"])
            nt_b.links.new(n.outputs["Color"], bsdf_b.inputs[sock])

    im_bmp = load_img("sc1224_badge_bump.png", "Non-Color")
    if im_bmp:
        nb = nt_b.nodes.new("ShaderNodeTexImage")
        nb.image = im_bmp
        bmp = nt_b.nodes.new("ShaderNodeBump")
        bmp.inputs["Strength"].default_value = 0.16
        bmp.inputs["Distance"].default_value = 0.000075
        nt_b.links.new(tc_b.outputs["UV"], nb.inputs["Vector"])
        nt_b.links.new(nb.outputs["Color"], bmp.inputs["Height"])
        nt_b.links.new(bmp.outputs["Normal"], bsdf_b.inputs["Normal"])

    nt_b.links.new(bsdf_b.outputs["BSDF"], out_b.inputs["Surface"])
    mats["badge"] = m_badge

    # 6. Rear Spec Plate
    m_rear_lbl = bpy.data.materials.new("MAT_SC1224_RearLabel")
    nt_r = m_rear_lbl.node_tree
    br = nt_r.nodes["Principled BSDF"]
    br.inputs["Roughness"].default_value = 0.38
    im_rl = load_img("sc1224_rear_label.png", "sRGB")
    if im_rl:
        nr = nt_r.nodes.new("ShaderNodeTexImage")
        nr.image = im_rl
        nt_r.links.new(nr.outputs["Color"], br.inputs["Base Color"])
    mats["rear_label"] = m_rear_lbl

    # 7. Side Silkscreen Decal (transparent RGBA over chassis)
    m_side = bpy.data.materials.new("MAT_SC1224_SideControls")
    nt_sc = m_side.node_tree
    nt_sc.nodes.clear()
    out_sc = nt_sc.nodes.new("ShaderNodeOutputMaterial")
    bsdf_sc = nt_sc.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf_sc.inputs["Roughness"].default_value = 0.40
    im_sc = load_img("sc1224_side_controls.png", "sRGB")
    if im_sc:
        nsc = nt_sc.nodes.new("ShaderNodeTexImage")
        nsc.image = im_sc
        nt_sc.links.new(nsc.outputs["Color"], bsdf_sc.inputs["Base Color"])
        nt_sc.links.new(nsc.outputs["Alpha"], bsdf_sc.inputs["Alpha"])
    nt_sc.links.new(bsdf_sc.outputs["BSDF"], out_sc.inputs["Surface"])
    mats["side_controls"] = m_side

    # 8. Green Power LED
    m_led = bpy.data.materials.new("MAT_SC1224_PowerLED")
    b_led = m_led.node_tree.nodes["Principled BSDF"]
    b_led.inputs["Base Color"].default_value = (0.018, 0.16, 0.035, 1.0)
    b_led.inputs["Emission Color"].default_value = (0.38, 1.0, 0.055, 1.0)
    b_led.inputs["Emission Strength"].default_value = 1.6
    b_led.inputs["Roughness"].default_value = .21
    b_led.inputs["Coat Weight"].default_value = .38
    mats["led"] = m_led

    # 9. Curved 4:3 CRT Glass Screen (preserves exact name MAT_SC1224_Screen)
    m_scr = bpy.data.materials.new("MAT_SC1224_Screen")
    nt_s = m_scr.node_tree
    nt_s.nodes.clear()
    out_s = nt_s.nodes.new("ShaderNodeOutputMaterial")
    bsdf_s = nt_s.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf_s.inputs["Base Color"].default_value = (0.009, 0.018, 0.015, 1.0)
    bsdf_s.inputs["Roughness"].default_value = 0.115
    bsdf_s.inputs["IOR"].default_value = 1.52
    bsdf_s.inputs["Specular IOR Level"].default_value = 0.5
    bsdf_s.inputs["Coat Weight"].default_value = 0.12
    bsdf_s.inputs["Coat Roughness"].default_value = 0.03
    bsdf_s.inputs["Emission Strength"].default_value = 1.4

    uv = nt_s.nodes.new("ShaderNodeTexCoord")
    img_node = nt_s.nodes.new("ShaderNodeTexImage")
    img_node.name = "CRT_Screen_Image"
    img_node.extension = "CLIP"
    im_scr = load_img("sample_screen.png", "sRGB")
    if not im_scr and BLEND_OUT.exists():
        # A clean checkout has the original sample packed in the monitor file.
        with bpy.data.libraries.load(str(BLEND_OUT)) as (source, dest):
            dest.images = [name for name in source.images if name == "sample_screen.png"]
        im_scr = next(iter(dest.images), None)
        # Appending leaves an unused library ID that would block saving in place.
        for library in list(bpy.data.libraries):
            if Path(library.filepath) == BLEND_OUT:
                bpy.data.libraries.remove(library)
    if im_scr:
        img_node.image = im_scr
    else:
        bsdf_s.inputs["Emission Strength"].default_value = 0

    hsv = nt_s.nodes.new("ShaderNodeHueSaturation")
    hsv.inputs["Saturation"].default_value = 1.035
    hsv.inputs["Value"].default_value = 1.0

    sep = nt_s.nodes.new("ShaderNodeSeparateXYZ")
    mul_y = nt_s.nodes.new("ShaderNodeMath")
    mul_y.operation = "MULTIPLY"
    mul_y.inputs[1].default_value = 200.0 * 2.0 * math.pi
    sin_y = nt_s.nodes.new("ShaderNodeMath")
    sin_y.operation = "SINE"
    scan_map = nt_s.nodes.new("ShaderNodeMapRange")
    scan_map.inputs["From Min"].default_value = -1.0
    scan_map.inputs["From Max"].default_value = 1.0
    scan_map.inputs["To Min"].default_value = 0.89
    scan_map.inputs["To Max"].default_value = 1.0

    mul_col = nt_s.nodes.new("ShaderNodeMixRGB")
    mul_col.blend_type = "MULTIPLY"
    mul_col.inputs[0].default_value = 1.0

    nt_s.links.new(uv.outputs["UV"], img_node.inputs["Vector"])
    nt_s.links.new(img_node.outputs["Color"], hsv.inputs["Color"])
    nt_s.links.new(uv.outputs["UV"], sep.inputs["Vector"])
    nt_s.links.new(sep.outputs["Y"], mul_y.inputs[0])
    nt_s.links.new(mul_y.outputs["Value"], sin_y.inputs[0])
    nt_s.links.new(sin_y.outputs["Value"], scan_map.inputs["Value"])
    nt_s.links.new(hsv.outputs["Color"], mul_col.inputs[1])
    nt_s.links.new(scan_map.outputs["Result"], mul_col.inputs[2])
    nt_s.links.new(mul_col.outputs[0], bsdf_s.inputs["Emission Color"])
    nt_s.links.new(bsdf_s.outputs["BSDF"], out_s.inputs["Surface"])
    mats["screen"] = m_scr

    return mats


def build_front_cowling(root, col, mats):
    """Continuous flat-faced rounded-rect cowling with crisp two-angle bezel & perpendicular CRT wall."""
    pc = 10
    in_back = rounded_rect_points(SCR_W, SCR_H, 0.012, SCR_ZC, pc)
    in_perp = rounded_rect_points(SCR_W, SCR_H, 0.012, SCR_ZC, pc)
    in_knuckle = rounded_rect_points(SCR_W + 0.0012, SCR_H + 0.0012, 0.0125, SCR_ZC, pc)
    in_chamfer = rounded_rect_points(SCR_W + 0.0075, SCR_H + 0.0075, 0.015, SCR_ZC, pc)
    in_lip = rounded_rect_points(SCR_W + 0.0095, SCR_H + 0.0095, 0.016, SCR_ZC, pc)
    in_sup = rounded_rect_points(SCR_W + 0.013, SCR_H + 0.013, 0.0165, SCR_ZC, pc)

    out_sup = rounded_rect_points(CAB_W - 0.013, CAB_H - 0.013, 0.0145, ZC_OUT, pc)
    out_face = rounded_rect_points(CAB_W - 0.0075, CAB_H - 0.0075, 0.015, ZC_OUT, pc)
    out_full = rounded_rect_points(CAB_W, CAB_H, 0.017, ZC_OUT, pc)
    out_groove = rounded_rect_points(CAB_W - 0.003, CAB_H - 0.003, 0.0155, ZC_OUT, pc)
    rear_step = rounded_rect_points(0.328, 0.258, 0.012, ZC_OUT - 0.003, pc)

    def tilt_y(y_base, z):
        return y_base + (z - ZC_OUT) * TILT_TAN

    rings_spec = [
        (in_back,    lambda x, z: Y_FRONT + 0.025),
        (in_perp,    lambda x, z: Y_FRONT + 0.009),
        (in_knuckle, lambda x, z: Y_FRONT + 0.0078),
        (in_chamfer, lambda x, z: tilt_y(Y_FRONT + 0.0015, z)),
        (in_lip,     lambda x, z: tilt_y(Y_FRONT, z)),
        (in_sup,     lambda x, z: tilt_y(Y_FRONT, z)),
        (out_sup,    lambda x, z: tilt_y(Y_FRONT, z)),
        (out_face,   lambda x, z: tilt_y(Y_FRONT, z)),
        (out_full,   lambda x, z: tilt_y(Y_FRONT + 0.007, z)),
        (out_full,   lambda x, z: Y_FRONT + 0.026),
        (out_groove, lambda x, z: Y_FRONT + 0.0272),
        (out_full,   lambda x, z: Y_FRONT + 0.0285),
        (out_full,   lambda x, z: Y_COWL_BACK),
        (rear_step,  lambda x, z: Y_COWL_BACK),
    ]

    bm = bmesh.new()
    rings = []
    for pts, y_fn in rings_spec:
        ring_v = [bm.verts.new((x, y_fn(x, z), z)) for x, z in pts]
        rings.append(ring_v)

    n = len(rings[0])
    for r_idx in range(len(rings) - 1):
        r0 = rings[r_idx]
        r1 = rings[r_idx + 1]
        for i in range(n):
            j = (i + 1) % n
            if r_idx == len(rings)-2 and i == pc:
                # This flat return is replaced by the perforated vent strip.
                continue
            bm.faces.new([r0[i], r0[j], r1[j], r1[i]])

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    sharp_thresh = math.radians(28.0)
    for e in bm.edges:
        if len(e.link_faces) == 2:
            if e.calc_face_angle(0.0) > sharp_thresh:
                e.smooth = False
            else:
                e.smooth = True

    obj = make_mesh_obj("SC1224_Front_Cowling", bm, col, root, mats["chassis"], smooth=True)
    wn = obj.modifiers.new("WeightedNormal", "WEIGHTED_NORMAL")
    wn.keep_sharp = True


def build_front_details(root, col, mats):
    """Parallelogram ATARI SC1224 badge on bottom-left chin + green LED on bottom-right."""
    # Parallelogram badge (slant '/')
    x0, x1 = -0.147, -0.025
    z0, z1 = 0.0355, 0.0505
    slant = 0.015
    y_f = Y_FRONT - 0.0008

    def yb(z):
        return y_f + (z - ZC_OUT) * TILT_TAN

    bm_b = bmesh.new()
    uv_l = bm_b.loops.layers.uv.new("UVMap")
    v0 = bm_b.verts.new((x0, yb(z0), z0))
    v1 = bm_b.verts.new((x1, yb(z0), z0))
    v2 = bm_b.verts.new((x1 + slant, yb(z1), z1))
    v3 = bm_b.verts.new((x0 + slant, yb(z1), z1))
    # Extrude slightly backward into faceplate
    b0 = bm_b.verts.new((x0, yb(z0) + 0.002, z0))
    b1 = bm_b.verts.new((x1, yb(z0) + 0.002, z0))
    b2 = bm_b.verts.new((x1 + slant, yb(z1) + 0.002, z1))
    b3 = bm_b.verts.new((x0 + slant, yb(z1) + 0.002, z1))

    front_face = bm_b.faces.new([v0, v1, v2, v3])
    # Keep UV horizontal axis upright so ATARI / SC1224 letters don't shear with the '/' slant
    u_slant = slant / (x1 + slant - x0)
    for loop, uv_val in zip(front_face.loops, [(0.0, 0.0), (1.0 - u_slant, 0.0), (1.0, 1.0), (u_slant, 1.0)]):
        loop[uv_l].uv = uv_val
    bm_b.faces.new([b0, b3, b2, b1])
    for f in [(v0, b0, b1, v1), (v1, b1, b2, v2), (v2, b2, b3, v3), (v3, b3, b0, v0)]:
        bm_b.faces.new(f)
    make_mesh_obj("SC1224_Badge", bm_b, col, root, mats["badge"], bevel=0.00016)

    # Thin shadow line around the foil and a separate inset indicator lens.
    p = Parts(root, col)
    seat = [(x0-.001,z0-.00065), (x1+.00025,z0-.00065),
            (x1+slant+.001,z1+.00065), (x0+slant-.00025,z1+.00065)]
    p.loft("Badge seat", [[(1000*x,1000*yb(z)+dy,1000*z) for x,z in seat]
                          for dy in (.57,1.4)],
           material("Badge recess", (.085,.089,.083), .64), bevel=.18)
    for name,w,h,offset,mat in [("Indicator aperture",6.7,3.3,.63,mats["dark"]),
                                ("SC1224_Power_LED",5.4,2.35,.35,mats["led"])]:
        ob = p.box(name,(115,1000*yb(.038)+offset,38), (w,.86,h),mat,.28)
        ob.rotation_euler.x = -math.atan(TILT_TAN)


def build_side_controls(root, col, mats):
    """Three partially exposed knurled wheels on the trailing edge of the cowl."""
    p = Parts(root,col)
    for idx,z in enumerate((124,90,56)):
        axis = (170,-28,z)
        ring = p.disc(f"SC1224_Dial_Ring_{idx}",axis,16.2,10,mats["dark"],.35)
        ring.rotation_euler.y = math.pi/2
        # Each flute runs across the width of the rim. The face is flat.
        rings = []
        for x,r,depth in [(170,14,0),(171,14.55,.36),(176.1,14.55,.36),
                          (176.7,14,0),(176.85,13.6,0)]:
            points = []
            for i in range(288):
                a = i*math.tau/288
                radius = r + depth*(.5-.5*math.cos(a*72))
                points.append((x,-28+radius*math.cos(a),z+radius*math.sin(a)))
            rings.append(points)
        dial = p.loft(f"SC1224_Dial_{idx}",rings,mats["dial"])
        for face in dial.data.polygons:
            if abs(face.normal.x) > .999:
                face.use_smooth = False

    # Silkscreen label plane on right flank just in front of dials
    bm_dec = bmesh.new()
    uv_l = bm_dec.loops.layers.uv.new("UVMap")
    xd = CAB_W*.5 + .000045
    y0, y1 = -.077, -.033
    z0, z1 = 0.03525, 0.14475
    face = bm_dec.faces.new([
        bm_dec.verts.new((xd, y0, z0)),
        bm_dec.verts.new((xd, y1, z0)),
        bm_dec.verts.new((xd, y1, z1)),
        bm_dec.verts.new((xd, y0, z1)),
    ])
    for loop, uvv in zip(face.loops, [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]):
        loop[uv_l].uv = uvv
    make_mesh_obj("SC1224_Side_Controls_Decal", bm_dec, col, root, mats["side_controls"])


def build_base_and_rear_housing(root, col, mats):
    """Recessed base plinth + tapered rear CRT housing + cooling vents + rear I/O bay."""
    # 1. Base Plinth
    bm_base = bmesh.new()
    add_box_bm(bm_base, -0.142, 0.142, -0.118, 0.205, 0.0, 0.048)
    make_mesh_obj("SC1224_Base", bm_base, col, root, mats["chassis"], bevel=0.002)

    # 2. Tapered Rear Housing (with recessed lower I/O bay step)
    bm_rear = bmesh.new()
    vf = [
        bm_rear.verts.new((-0.164, Y_COWL_BACK - 0.001, 0.032)),
        bm_rear.verts.new(( 0.164, Y_COWL_BACK - 0.001, 0.032)),
        bm_rear.verts.new(( 0.164, Y_COWL_BACK - 0.001, 0.292)),
        bm_rear.verts.new((-0.164, Y_COWL_BACK - 0.001, 0.292)),
    ]
    vb = [
        bm_rear.verts.new((-0.153, Y_REAR, 0.048)),
        bm_rear.verts.new(( 0.153, Y_REAR, 0.048)),
        bm_rear.verts.new(( 0.153, Y_REAR, 0.264)),
        bm_rear.verts.new((-0.153, Y_REAR, 0.264)),
    ]
    bm_rear.faces.new(vf[::-1])
    bm_rear.faces.new(vb)
    for i in range(4):
        j = (i + 1) % 4
        bm_rear.faces.new([vf[i], vf[j], vb[j], vb[i]])
    housing = make_mesh_obj("SC1224_Rear_Housing", bm_rear, col, root, mats["chassis"], bevel=0.007, bevel_segs=3)

    # Vertical openings in the rear-facing lip of the cowl, between the
    # two recessed fasteners. The sloping roof of the tube housing is solid.
    p = Parts(root,col)
    profile = [(-161,308), (161,308), (152,289), (-152,289)]
    lip = p.loft("Cowl rear vent strip", [[(x,y,z) for x,z in profile]
                                         for y in (-34.2,-28)], mats["chassis"])

    cuts = bmesh.new()
    for sign in (-1,1):
        for i in range(13):
            x = sign*(.026+i*.0061)
            add_box_bm(cuts,x-.0014,x+.0014,-.036,-.026,.293,.305)
        x = sign*.121
        add_box_bm(cuts,x-.006,x+.006,-.036,-.026,.293,.306)
    subtract(lip, make_mesh_obj("Cowl openings",cuts,col,root))
    for face in lip.data.polygons:
        face.use_smooth = False
    p.box("Cowl vent baffle",(0,-35,299),(266,1,16),mats["dark"])
    steel = material("Monitor • plated steel",(.59,.57,.52),.32,1)
    for x in (-121,121):
        cross_screw(p,x,-33,299,steel)

    # The lower central recess exposes the wiring panel while retaining
    # the original outer corners, base footprint and wall slopes.
    subtract(housing, p.box("I/O recess", (0,224,45), (219,46,47),
                            mats["dark"],4.8))
    bm_v = bmesh.new()
    for side in (-1,1):
        for row in range(3):
            z0 = .142 + row*.026
            for i in range(15):
                y = .104 + i*.0054
                x = side*(.164-.011*(y+.029)/.259)
                add_box_bm(bm_v,x-.005,x+.005,y,y+.00255,z0,z0+.022)
        for i in range(18):
            x = side*(.026+i*.00595)
            for bottom,top in [(.224,.251),(.190,.217),(.078,.103)]:
                add_box_bm(bm_v,x-.00156,x+.00156,.223,.233,bottom,top)

    tool = make_mesh_obj("Vent tools", bm_v, col, root, mats["dark"])
    subtract(housing, tool)
    housing.data.materials.append(mats["dark"])
    for face in housing.data.polygons:
        x, y, z = face.center
        wall = .164 - .011*(y+.029)/.259
        if ((abs(y-.223)<.00001 and z>.075) or
                (.103<y<.184 and .141<z<.217 and abs(x)<wall-.0045)):
            face.material_index = 1
    edge = housing.modifiers.new("Louvre radii", "BEVEL")
    edge.width = .00024
    edge.segments = 3
    edge.harden_normals = True

    # 4. Rear Spec Plate
    bm_lbl = bmesh.new()
    uv_l = bm_lbl.loops.layers.uv.new("UVMap")
    p.box("Identification plate rim",(0,230.08,146.5),(259.6,.55,73.5),
          material("Label recess",(.108,.113,.1),.61),.26)
    yr = Y_REAR + 0.00041
    face = bm_lbl.faces.new([
        bm_lbl.verts.new(( 0.129, yr, 0.1105)),
        bm_lbl.verts.new((-0.129, yr, 0.1105)),
        bm_lbl.verts.new((-0.129, yr, 0.1825)),
        bm_lbl.verts.new(( 0.129, yr, 0.1825)),
    ])
    for loop, uvv in zip(face.loops, [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]):
        loop[uv_l].uv = uvv
    make_mesh_obj("SC1224_Rear_Spec_Plate", bm_lbl, col, root, mats["rear_label"])

    # Recessed lower panel. The five adjusters sit behind the apertures.
    black = material("Monitor • nylon",(.006,.007,.008),.47,grain=.09)
    pvc = material("Video cable", (.5,.478,.408), .54, grain=.08)
    body = mats["chassis"]
    panel = p.box("Recess surround",(0,208,41),(201,6.4,58),body,1.65)
    p.box("Rear panel backing",(0,203,54),(219,3.8,30),body,1)
    def moulded_label(text,x,z,size):
        lettering = p.stamp(text,(x,211.24,z),size,body,rear=True)
        lettering.data.extrude = .00023
        lettering.data.bevel_depth = .000055

    for x, label in [(44,"V.Lin"),(27,"V.Size"),(10,"V.Hold"),(-7,"H.Posi"),(-24,"H.Hold")]:
        cutter = p.box("Access cutter",(x,208,25.5),(8.1,12,9.6),black,4)
        subtract(panel,cutter)
        p.disc("Adjuster well", (x,205.45,25.5),5.3,.42,black).rotation_euler.x = math.pi/2
        p.disc("Recessed adjuster", (x,205.8,25.5),2.65,.5,mats["dark"]).rotation_euler.x = math.pi/2
        p.box("Adjuster slot",(x,206.06,25.5),(3.95,.12,.78),black,.05).rotation_euler.y=x*.07
        moulded_label(label,x,16.8,4.25)
    for x,label in [(84,"Power"),(-28,"Video")]:
        moulded_label(label,x,49.5,4.9)

    # Keyed inlet with a chamfered opening, rounded flange and three blades.
    subtract(panel,p.box("Power cutout",(57,208,48),(36,13,25.6),black,3.5))
    for face in panel.data.polygons:
        if abs(face.normal.y) > .999:
            face.use_smooth = False
    p.box("IEC backing",(57,205.28,48),(36,1,25.6),black,.45)
    bezel = p.box("IEC flange",(57,211,48),(36,3.6,25.6),black,1.72)
    outline = [(-14,-8),(14,-8),(14,3),(9,8),(-9,8),(-14,3)]

    def mouth(k,y):
        return [(57+x*k,y,48+z*k) for x,z in outline]

    subtract(bezel,p.loft("IEC cut", [mouth(1,208),mouth(1.07,213)],black,bevel=.75))
    for face in bezel.data.polygons:
        if abs(face.normal.y) > .999:
            face.use_smooth = False
    p.loft("IEC sleeve",[mouth(k,y) for k,y in [(1.18,205.5),(1.18,211.4),
                                                (1,211.4),(1,205.5)]],
           black,bevel=.26,loop=True)
    for x,z,d in [(50,45,3.8),(64,45,3.8),(57,51.3,5.1)]:
        p.box("IEC blade",(x,205.55+d/2,z),(1.92,d,3.9),steel,.32)

    p.box("Cable gland",(-5,211,51.5),(25,5,24),black,2.8)
    for z in (46.25,56.75):
        p.box("Gland moulding",(-5,213.6,z),(21,1.3,10.2),mats["dark"],.6)
    p.disc("Cord collar",(-5,215,51.5),5.3,4.3,pvc,.58).rotation_euler.x = math.pi/2
    p.cable("Captive RGB lead", [(-5,212,51.5),(-5,230,51),(-12,257,31),
                                (-57,281,5),(-140,282,4),(-198,237,4),(-201,171,10)],3.7,pvc)
    for y,r,d,mat in [(165,6,18,pvc),(141,9.6,36,pvc),(117,7.5,13,steel),(118,6.9,12,black)]:
        p.disc("RGB DIN",(-201,y,10),r,d,mat,hole=7 if mat==steel else 0).rotation_euler.x=math.pi/2
    for y in range(128,156,3):
        p.disc("DIN grip rib",(-201,y,10),10,1.15,pvc,.28).rotation_euler.x=math.pi/2
    for row,n in enumerate((4,4,4,1)):
        for i in range(n):
            p.disc("DIN pin",(-201+(i-(n-1)/2)*2.5,110,13.75-2.5*row),
                   .5,5,steel).rotation_euler.x=math.pi/2
    cross_screw(p,110,205,26,mats["brass"])


def cross_screw(p,x,y,z,metal):
    p.disc("Screw seat",(x,y,z),5.7,1,metal,.22).rotation_euler.x = math.pi/2
    head = p.disc("Case screw",(x,y+1,z),4.9,2.6,metal,1.23)
    head.rotation_euler.x = math.pi/2
    for angle in (.42,.42+math.pi/2):
        cut = p.box("Phillips cut",(x,y+2,z),(5.45,3,1.26),metal,.23)
        cut.rotation_euler.y = angle
        subtract(head,cut)


def build_crt_screen(root, col, mats):
    """Curved 4:3 CRT glass tube (exact name SC1224_Screen for trailer compatibility)."""
    bm_scr = bmesh.new()
    uv_layer = bm_scr.loops.layers.uv.new("UVMap")
    nx, nz = 128, 96
    sw, sh = 0.256, 0.192
    y_edge = Y_FRONT + 0.021
    grid = []
    for iz in range(nz + 1):
        v_coord = iz / nz
        z_local = (v_coord - 0.5) * sh
        row = []
        for ix in range(nx + 1):
            u_coord = ix / nx
            x_local = (u_coord - 0.5) * sw
            rx = (u_coord - 0.5) * 2.0
            rz = (v_coord - 0.5) * 2.0
            bulge = 0.0135 * max(0.0, 1.0 - 0.42 * (rx * rx + rz * rz))
            v = bm_scr.verts.new((x_local, y_edge - bulge + z_local * TILT_TAN, SCR_ZC + z_local))
            row.append((v, .5+(u_coord-.5)*1.06, .5+(v_coord-.5)*1.06))
        grid.append(row)

    for iz in range(nz):
        for ix in range(nx):
            v00, u00, w00 = grid[iz][ix]
            v10, u10, w10 = grid[iz][ix + 1]
            v11, u11, w11 = grid[iz + 1][ix + 1]
            v01, u01, w01 = grid[iz + 1][ix]
            face = bm_scr.faces.new([v00, v10, v11, v01])
            for loop, uv_val in zip(face.loops, [(u00, w00), (u10, w10), (u11, w11), (u01, w01)]):
                loop[uv_layer].uv = uv_val

    make_mesh_obj("SC1224_Screen", bm_scr, col, root, mats["screen"], smooth=True)


def configure_gpu_cycles(samples=64, res_x=1280, res_y=720):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for backend in ("OPTIX", "CUDA"):
        try:
            prefs.compute_device_type = backend
            prefs.get_devices()
            devs = [d for d in prefs.devices if d.type == backend]
            if devs:
                for d in prefs.devices:
                    d.use = (d.type == backend)
                scene.cycles.device = "GPU"
                print(f"Using Cycles GPU: {backend} ({devs[0].name})")
                break
        except Exception:
            continue
    else:
        scene.cycles.device = "CPU"

    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - Medium High Contrast"
    except Exception:
        pass


def setup_studio_and_cameras():
    bpy.ops.mesh.primitive_plane_add(size=30.0, location=(0, 0, 0))
    desk = bpy.context.active_object
    m_desk = bpy.data.materials.new("MAT_Studio_Floor")
    b = m_desk.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (0.065, 0.075, 0.091, 1.0)
    b.inputs["Roughness"].default_value = 0.45
    desk.data.materials.append(m_desk)

    world = bpy.data.worlds.new("StudioWorld")
    bpy.context.scene.world = world
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.12, 0.13, 0.15, 1.0)
    bg.inputs["Strength"].default_value = 0.85

    for name, loc, tgt, energy, color, size in [
        ("Key_Front_Left", (-0.46, -0.63, 0.92), (0, 0.04, 0.16), 13.0, (1.0, 0.993, 0.98), 0.78),
        ("Rim_Right", (0.75, 0.35, 0.45), (0, 0.04, 0.16), 10.0, (0.97, 0.99, 1.0), 0.68),
        ("Front bounce", (0.45,-0.63,0.38), (0,0,0.1), 3.3, (1,1,1), .68),
        ("Rear_Fill", (0.0, 0.85, 0.45), (0, 0.22, 0.14), 9.0, (0.95, 0.97, 1.0), 0.7),
    ]:
        bpy.ops.object.light_add(type="AREA", location=loc)
        lt = bpy.context.active_object
        lt.name = name
        lt.visible_glossy = name != "Front bounce"
        lt.data.energy = energy
        lt.data.size = size
        lt.data.color = color
        lt.rotation_euler = (Vector(tgt) - lt.location).to_track_quat("-Z", "Y").to_euler()

    cams = {}
    for cname, loc, tgt, lens in [
        ("hero",          ( 0.52, -0.79, 0.355), ( 0.00,  0.02, 0.145), 45.0),
        ("front",         ( 0.00, -0.82, 0.17), ( 0.00,  0.00, 0.16), 48.0),
        ("right",         ( 0.86,  0.04, 0.17), ( 0.00,  0.04, 0.16), 50.0),
        ("rear",          ( 0.00,  1.045, 0.19), ( 0.00,  0.22, 0.145), 48.0),
        ("controls",      (.398, .059, .115), (.16, -.042, .087), 59.0),
        ("connections",   (.016, .655, .03), (0, .2, .032), 54.0),
        ("rear_three_quarter", (-.54, .876, .534), (0, .06, .14), 59.0),
        ("closeup_badge", (-0.075, -0.415, 0.053), (-0.072, -0.14, 0.04), 61.0),
    ]:
        cd = bpy.data.cameras.new(f"Cam_{cname}")
        cd.lens = lens
        co = bpy.data.objects.new(f"Cam_{cname}", cd)
        bpy.context.scene.collection.objects.link(co)
        co.location = loc
        co.rotation_euler = (Vector(tgt) - co.location).to_track_quat("-Z", "Y").to_euler()
        cams[cname] = co

    bpy.context.scene.camera = cams["hero"]
    return cams


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--render", action="store_true")
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    args = parser.parse_args(argv)

    clear_scene()
    col = get_or_create_collection("Atari_SC1224")
    root = bpy.data.objects.new("Atari_SC1224_Root", None)
    link_obj(root, col)

    mats = setup_materials()
    build_front_cowling(root, col, mats)
    build_front_details(root, col, mats)
    build_side_controls(root, col, mats)
    build_base_and_rear_housing(root, col, mats)
    build_crt_screen(root, col, mats)

    # Korea-made SC1224. Fit the complete assembly to the cabinet envelope.
    # Bake the cabinet dimensions so the asset root is usable at unit scale.
    from mathutils import Matrix
    fit = Matrix.Diagonal((327/356, 367/384, 290/308, 1))
    for ob in root.children:
        if ob.type == "FONT":
            ob.location = fit @ ob.location
            continue
        ob.data.transform(fit @ ob.matrix_basis)
        ob.matrix_basis = Matrix.Identity(4)
    frame_asset(root, (0,40,145), .68)
    cams = setup_studio_and_cameras()
    configure_gpu_cycles(samples=96, res_x=1600, res_y=1100)
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_OUT), compress=True)
    print(f"Saved {BLEND_OUT}")

    if args.render:
        RENDER_DIR.mkdir(parents=True, exist_ok=True)
        for cname, cam in cams.items():
            bpy.context.scene.camera = cam
            out_path = RENDER_DIR / f"{cname}.png"
            bpy.context.scene.render.filepath = str(out_path)
            bpy.ops.render.render(write_still=True)
            print(f"Rendered {out_path}")


if __name__ == "__main__":
    main()
