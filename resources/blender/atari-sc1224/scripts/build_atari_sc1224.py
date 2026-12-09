#!/usr/bin/env python3
"""
Blender 5.0 Python script to procedurally build a high-quality, real-world-scale
PBR model of the Atari SC1224 RGB Color CRT Monitor (matching the Atari ST line).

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
TEX_DIR = BASE_DIR / "textures"
RENDER_DIR = BASE_DIR / "renders"
BLEND_OUT = BASE_DIR / "atari_sc1224.blend"

# Dimensions in meters (origin at bottom center of pedestal base, Y- = front, Y+ = rear)
CAB_W = 0.356
CAB_H = 0.305
PED_H = 0.032
CAB_Z0 = PED_H
CAB_Z1 = PED_H + CAB_H  # 0.337 m total height
Y_FRONT = -0.145
Y_MID = 0.085
Y_REAR = 0.225

SCR_W = 0.244
SCR_H = 0.183  # exact 4:3
SCR_ZC = CAB_Z0 + 0.168
SCR_Y = Y_FRONT + 0.016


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
    faces = [
        (0, 3, 2, 1),
        (4, 5, 6, 7),
        (0, 1, 5, 4),
        (1, 2, 6, 5),
        (2, 3, 7, 6),
        (3, 0, 4, 7),
    ]
    for f in faces:
        bm.faces.new([verts[i] for i in f])


def setup_materials():
    mats = {}

    # 1. Atari Grey ABS (matched to build_atari_520stfm.py)
    mat = bpy.data.materials.new("MAT_SC1224_Chassis")
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = (0.315, 0.312, 0.298, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.44
    bsdf.inputs["IOR"].default_value = 1.54
    bsdf.inputs["Specular IOR Level"].default_value = 0.50
    bsdf.inputs["Coat Weight"].default_value = 0.05
    bsdf.inputs["Coat Roughness"].default_value = 0.30

    tex_coord = nt.nodes.new("ShaderNodeTexCoord")
    vor = nt.nodes.new("ShaderNodeTexVoronoi")
    vor.inputs["Scale"].default_value = 1850.0
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 600.0
    noise.inputs["Detail"].default_value = 6.0
    mix_grain = nt.nodes.new("ShaderNodeMix")
    mix_grain.data_type = "FLOAT"
    mix_grain.inputs["Factor"].default_value = 0.35
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.075
    bump.inputs["Distance"].default_value = 0.00035

    nt.links.new(tex_coord.outputs["Object"], vor.inputs["Vector"])
    nt.links.new(tex_coord.outputs["Object"], noise.inputs["Vector"])
    nt.links.new(vor.outputs["Distance"], mix_grain.inputs["A"])
    nt.links.new(noise.outputs["Fac"], mix_grain.inputs["B"])
    nt.links.new(mix_grain.outputs["Result"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    mats["chassis"] = mat

    # 2. Dark Charcoal Inner Bezel & Vents
    m_dark = bpy.data.materials.new("MAT_SC1224_DarkBezel")
    b_dark = m_dark.node_tree.nodes["Principled BSDF"]
    b_dark.inputs["Base Color"].default_value = (0.042, 0.042, 0.045, 1.0)
    b_dark.inputs["Roughness"].default_value = 0.48
    mats["dark"] = m_dark

    # 3. Brushed Silver Front Badge
    m_badge = bpy.data.materials.new("MAT_SC1224_Badge")
    b_badge = m_badge.node_tree.nodes["Principled BSDF"]
    b_badge.inputs["Base Color"].default_value = (0.68, 0.70, 0.72, 1.0)
    b_badge.inputs["Metallic"].default_value = 0.88
    b_badge.inputs["Roughness"].default_value = 0.28
    mats["badge"] = m_badge

    # 4. Green Power LED
    m_led = bpy.data.materials.new("MAT_SC1224_PowerLED")
    b_led = m_led.node_tree.nodes["Principled BSDF"]
    b_led.inputs["Base Color"].default_value = (0.1, 0.95, 0.25, 1.0)
    b_led.inputs["Emission Color"].default_value = (0.12, 1.0, 0.28, 1.0)
    b_led.inputs["Emission Strength"].default_value = 4.5
    mats["led"] = m_led

    # 5. Curved CRT Glass Screen with subtle scanlines + real emission
    m_scr = bpy.data.materials.new("MAT_SC1224_Screen")
    nt_s = m_scr.node_tree
    nt_s.nodes.clear()
    out_s = nt_s.nodes.new("ShaderNodeOutputMaterial")
    bsdf_s = nt_s.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf_s.inputs["Base Color"].default_value = (0.015, 0.018, 0.022, 1.0)
    bsdf_s.inputs["Roughness"].default_value = 0.045
    bsdf_s.inputs["IOR"].default_value = 1.52
    bsdf_s.inputs["Specular IOR Level"].default_value = 0.55
    bsdf_s.inputs["Coat Weight"].default_value = 0.65
    bsdf_s.inputs["Coat Roughness"].default_value = 0.03
    bsdf_s.inputs["Emission Strength"].default_value = 3.8

    uv = nt_s.nodes.new("ShaderNodeTexCoord")
    img_node = nt_s.nodes.new("ShaderNodeTexImage")
    img_node.name = "CRT_Screen_Image"
    img_node.extension = "CLIP"
    sample_path = TEX_DIR / "sample_screen.png"
    if sample_path.exists():
        img = bpy.data.images.load(str(sample_path), check_existing=True)
        img.colorspace_settings.name = "sRGB"
        img_node.image = img

    hsv = nt_s.nodes.new("ShaderNodeHueSaturation")
    hsv.inputs["Saturation"].default_value = 1.12
    hsv.inputs["Value"].default_value = 1.0

    # Subtle CRT horizontal scanline modulation (~220 lines)
    sep = nt_s.nodes.new("ShaderNodeSeparateXYZ")
    mul_y = nt_s.nodes.new("ShaderNodeMath")
    mul_y.operation = "MULTIPLY"
    mul_y.inputs[1].default_value = 220.0 * 2.0 * math.pi
    sin_y = nt_s.nodes.new("ShaderNodeMath")
    sin_y.operation = "SINE"
    scan_map = nt_s.nodes.new("ShaderNodeMapRange")
    scan_map.inputs["From Min"].default_value = -1.0
    scan_map.inputs["From Max"].default_value = 1.0
    scan_map.inputs["To Min"].default_value = 0.84
    scan_map.inputs["To Max"].default_value = 1.0

    mul_col = nt_s.nodes.new("ShaderNodeMix")
    mul_col.data_type = "RGBA"
    mul_col.blend_type = "MULTIPLY"
    mul_col.inputs["Factor"].default_value = 1.0

    nt_s.links.new(uv.outputs["UV"], img_node.inputs["Vector"])
    nt_s.links.new(img_node.outputs["Color"], hsv.inputs["Color"])
    nt_s.links.new(uv.outputs["UV"], sep.inputs["Vector"])
    nt_s.links.new(sep.outputs["Y"], mul_y.inputs[0])
    nt_s.links.new(mul_y.outputs["Value"], sin_y.inputs[0])
    nt_s.links.new(sin_y.outputs["Value"], scan_map.inputs["Value"])
    nt_s.links.new(hsv.outputs["Color"], mul_col.inputs["A"])
    nt_s.links.new(scan_map.outputs["Result"], mul_col.inputs["B"])
    nt_s.links.new(mul_col.outputs["Result"], bsdf_s.inputs["Emission Color"])
    nt_s.links.new(bsdf_s.outputs["BSDF"], out_s.inputs["Surface"])
    mats["screen"] = m_scr

    return mats


def build_sc1224(root, col, mats):
    # 1. Pedestal Swivel Base
    bm_ped = bmesh.new()
    add_box_bm(bm_ped, -0.135, 0.135, -0.100, 0.125, 0.0, 0.014)
    add_box_bm(bm_ped, -0.115, 0.115, -0.080, 0.105, 0.014, PED_H)
    make_mesh_obj("SC1224_Pedestal", bm_ped, col, root, mats["chassis"], bevel=0.003)

    # 2. Main Front Cabinet (outer shell with hollow front bezel surround around screen)
    hw = CAB_W * 0.5
    sw = SCR_W * 0.5 + 0.008  # inner dark surround opening
    sh_top = SCR_ZC + SCR_H * 0.5 + 0.008
    sh_bot = SCR_ZC - SCR_H * 0.5 - 0.008

    bm_cab = bmesh.new()
    # Left pillar, right pillar, top brow, bottom chin (around bezel opening)
    add_box_bm(bm_cab, -hw, -sw, Y_FRONT, Y_MID, CAB_Z0, CAB_Z1)
    add_box_bm(bm_cab, sw, hw, Y_FRONT, Y_MID, CAB_Z0, CAB_Z1)
    add_box_bm(bm_cab, -sw, sw, Y_FRONT, Y_MID, sh_top, CAB_Z1)
    add_box_bm(bm_cab, -sw, sw, Y_FRONT, Y_MID, CAB_Z0, sh_bot)
    # Backing core behind screen
    add_box_bm(bm_cab, -sw, sw, Y_FRONT + 0.040, Y_MID, sh_bot, sh_top)
    make_mesh_obj("SC1224_Main_Cabinet", bm_cab, col, root, mats["chassis"], bevel=0.005, bevel_segs=3)

    # 3. Tapered Rear CRT Neck Enclosure
    bm_rear = bmesh.new()
    v_front = [
        bm_rear.verts.new((-hw + 0.012, Y_MID - 0.005, CAB_Z0 + 0.010)),
        bm_rear.verts.new((hw - 0.012, Y_MID - 0.005, CAB_Z0 + 0.010)),
        bm_rear.verts.new((hw - 0.012, Y_MID - 0.005, CAB_Z1 - 0.010)),
        bm_rear.verts.new((-hw + 0.012, Y_MID - 0.005, CAB_Z1 - 0.010)),
    ]
    v_back = [
        bm_rear.verts.new((-0.115, Y_REAR, CAB_Z0 + 0.055)),
        bm_rear.verts.new((0.115, Y_REAR, CAB_Z0 + 0.055)),
        bm_rear.verts.new((0.115, Y_REAR, CAB_Z1 - 0.050)),
        bm_rear.verts.new((-0.115, Y_REAR, CAB_Z1 - 0.050)),
    ]
    bm_rear.faces.new(v_front[::-1])
    bm_rear.faces.new(v_back)
    for i in range(4):
        j = (i + 1) % 4
        bm_rear.faces.new([v_front[i], v_front[j], v_back[j], v_back[i]])
    make_mesh_obj("SC1224_Rear_Neck", bm_rear, col, root, mats["chassis"], bevel=0.006, bevel_segs=3)

    # 4. Top Cooling Louvers (slatted dark recesses on top deck)
    bm_vents = bmesh.new()
    for i in range(12):
        vy = Y_MID - 0.075 + i * 0.006
        add_box_bm(bm_vents, -0.145, 0.145, vy, vy + 0.0028, CAB_Z1 - 0.002, CAB_Z1 + 0.001)
    make_mesh_obj("SC1224_Top_Vents", bm_vents, col, root, mats["dark"])

    # 5. Recessed Dark Charcoal CRT Surround Frame
    bm_bez = bmesh.new()
    bsw = SCR_W * 0.5 + 0.001
    bsh_t = SCR_ZC + SCR_H * 0.5 + 0.001
    bsh_b = SCR_ZC - SCR_H * 0.5 - 0.001
    add_box_bm(bm_bez, -sw - 0.002, -bsw, Y_FRONT + 0.003, Y_FRONT + 0.036, sh_bot - 0.002, sh_top + 0.002)
    add_box_bm(bm_bez, bsw, sw + 0.002, Y_FRONT + 0.003, Y_FRONT + 0.036, sh_bot - 0.002, sh_top + 0.002)
    add_box_bm(bm_bez, -bsw, bsw, Y_FRONT + 0.003, Y_FRONT + 0.036, bsh_t, sh_top + 0.002)
    add_box_bm(bm_bez, -bsw, bsw, Y_FRONT + 0.003, Y_FRONT + 0.036, sh_bot - 0.002, bsh_b)
    make_mesh_obj("SC1224_Inner_Bezel", bm_bez, col, root, mats["dark"], bevel=0.002)

    # 6. Front Control Strip / Flap & Badge & Green Power LED
    bm_ctrl = bmesh.new()
    add_box_bm(bm_ctrl, -0.155, 0.155, Y_FRONT - 0.001, Y_FRONT + 0.004, CAB_Z0 + 0.010, CAB_Z0 + 0.042)
    make_mesh_obj("SC1224_Control_Door", bm_ctrl, col, root, mats["chassis"], bevel=0.0015)

    bm_badge = bmesh.new()
    add_box_bm(bm_badge, -0.145, -0.055, Y_FRONT - 0.002, Y_FRONT + 0.001, CAB_Z0 + 0.020, CAB_Z0 + 0.034)
    make_mesh_obj("SC1224_Badge", bm_badge, col, root, mats["badge"], bevel=0.0005)

    bm_led = bmesh.new()
    add_box_bm(bm_led, 0.125, 0.136, Y_FRONT - 0.0025, Y_FRONT + 0.001, CAB_Z0 + 0.024, CAB_Z0 + 0.029)
    make_mesh_obj("SC1224_Power_LED", bm_led, col, root, mats["led"])

    # 7. Curved 4:3 CRT Glass Screen with clean [0..1] UV
    bm_scr = bmesh.new()
    uv_layer = bm_scr.loops.layers.uv.new("UVMap")
    nx, nz = 24, 18
    grid = []
    for iz in range(nz + 1):
        v_coord = iz / nz
        z_local = (v_coord - 0.5) * SCR_H
        row = []
        for ix in range(nx + 1):
            u_coord = ix / nx
            x_local = (u_coord - 0.5) * SCR_W
            # Gentle spherical CRT bulge outward toward -Y (~8.5 mm at center)
            rx = (u_coord - 0.5) * 2.0
            rz = (v_coord - 0.5) * 2.0
            bulge = 0.0085 * max(0.0, 1.0 - 0.45 * (rx * rx + rz * rz))
            v = bm_scr.verts.new((x_local, SCR_Y - bulge, SCR_ZC + z_local))
            row.append((v, u_coord, v_coord))
        grid.append(row)

    for iz in range(nz):
        for ix in range(nx):
            v00, u00, w00 = grid[iz][ix]
            v10, u10, w10 = grid[iz][ix + 1]
            v11, u11, w11 = grid[iz + 1][ix + 1]
            v01, u01, w01 = grid[iz + 1][ix]
            # Face normal pointing toward -Y (viewer)
            face = bm_scr.faces.new([v00, v10, v11, v01])
            uvs = [(u00, w00), (u10, w10), (u11, w11), (u01, w01)]
            for loop, uv_val in zip(face.loops, uvs):
                loop[uv_layer].uv = uv_val

    make_mesh_obj("SC1224_Screen", bm_scr, col, root, mats["screen"], smooth=True)


def configure_optix_cycles(samples=64, res_x=1280, res_y=720):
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
                print(f"Using Cycles GPU backend: {backend} ({devs[0].name})")
                break
        except Exception:
            continue
    else:
        scene.cycles.device = "CPU"
        print("Fallback to Cycles CPU")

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


def setup_hero_studio():
    # Desk plane
    bpy.ops.mesh.primitive_plane_add(size=2.5, location=(0, 0, 0))
    desk = bpy.context.active_object
    m_desk = bpy.data.materials.new("MAT_Hero_Desk")
    b = m_desk.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (0.06, 0.055, 0.05, 1.0)
    b.inputs["Roughness"].default_value = 0.35
    desk.data.materials.append(m_desk)

    # Soft dim studio fill + warm rim
    world = bpy.data.worlds.new("HeroWorld")
    bpy.context.scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.03, 0.035, 0.05, 1.0)
    bg.inputs["Strength"].default_value = 0.6

    bpy.ops.object.light_add(type="AREA", location=(-0.55, -0.45, 0.55))
    key = bpy.context.active_object
    key.data.energy = 18.0
    key.data.size = 0.7
    key.data.color = (0.85, 0.90, 1.0)
    d = Vector((0, 0, 0.17)) - key.location
    key.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()

    bpy.ops.object.light_add(type="AREA", location=(0.55, 0.25, 0.45))
    rim = bpy.context.active_object
    rim.data.energy = 24.0
    rim.data.size = 0.6
    rim.data.color = (1.0, 0.55, 0.25)
    d2 = Vector((0, 0, 0.17)) - rim.location
    rim.rotation_euler = d2.to_track_quat("-Z", "Y").to_euler()

    # Camera
    cam_data = bpy.data.cameras.new("Cam_SC1224_Hero")
    cam_data.lens = 45.0
    cam = bpy.data.objects.new("Cam_SC1224_Hero", cam_data)
    bpy.context.scene.collection.objects.link(cam)
    cam.location = (-0.28, -0.62, 0.28)
    direction = Vector((0.0, 0.0, 0.18)) - cam.location
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.camera = cam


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
    build_sc1224(root, col, mats)

    # Save clean asset .blend (without studio lights/desk)
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_OUT))
    print(f"Saved {BLEND_OUT}")

    if args.render:
        setup_hero_studio()
        configure_optix_cycles(samples=64, res_x=1280, res_y=720)
        RENDER_DIR.mkdir(parents=True, exist_ok=True)
        out_path = RENDER_DIR / "hero.png"
        bpy.context.scene.render.filepath = str(out_path)
        bpy.ops.render.render(write_still=True)
        print(f"Rendered {out_path}")


if __name__ == "__main__":
    main()
