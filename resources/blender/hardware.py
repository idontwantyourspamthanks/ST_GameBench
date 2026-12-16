"""Small mechanical features for the ST models. Dimensions in mm, Blender in metres."""

from math import cos, sin, pi
import bpy
import bmesh
from mathutils import Vector


def material(name, rgb, rough=0.42, metal=0, grain=0):
    m = bpy.data.materials.new(name)
    tree = m.node_tree
    shader = tree.nodes["Principled BSDF"]
    m.diffuse_color = (*rgb, 1)
    shader.inputs["Base Color"].default_value = m.diffuse_color
    shader.inputs["Roughness"].default_value = rough
    shader.inputs["Metallic"].default_value = metal
    if grain:
        noise = tree.nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = 4200
        noise.inputs["Detail"].default_value = 2
        bump = tree.nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = grain
        bump.inputs["Distance"].default_value = 0.00011
        tree.links.new(
            tree.nodes.new("ShaderNodeTexCoord").outputs["Object"],
            noise.inputs["Vector"],
        )
        tree.links.new(noise.outputs["Fac"], bump.inputs["Height"])
        tree.links.new(bump.outputs["Normal"], shader.inputs["Normal"])
    return m


def mm(v):
    return Vector(v) * 0.001


class Parts:
    def __init__(self, root, collection):
        self.root, self.collection = root, collection

    def add(self, name, data, mat, pos):
        ob = bpy.data.objects.new(name, data)
        self.collection.objects.link(ob)
        ob.parent = self.root
        ob.location = mm(pos)
        data.materials.append(mat)
        return ob

    def mesh(self, name, verts, faces, mat, pos=(0, 0, 0), bevel=0):
        data = bpy.data.meshes.new(name)
        data.from_pydata([mm(v) for v in verts], [], faces)
        bm = bmesh.new()
        bm.from_mesh(data)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        for e in bm.edges:
            e.smooth = e.is_manifold and e.calc_face_angle() < 0.6
        for f in bm.faces:
            f.smooth = True
        bm.to_mesh(data)
        bm.free()
        ob = self.add(name, data, mat, pos)
        if bevel:
            mod = ob.modifiers.new("Mould radius", "BEVEL")
            mod.width = bevel * 0.001
            mod.segments = 5
            mod.harden_normals = True
            ob.modifiers.new("Face normals", "WEIGHTED_NORMAL").keep_sharp = True
        return ob

    def loft(self, name, rings, mat, pos=(0, 0, 0), bevel=0, loop=False):
        n = len(rings[0])
        total = n * len(rings)
        faces = (
            [] if loop else [list(reversed(range(n))), list(range(total - n, total))]
        )
        for i in range(0, total if loop else total - n, n):
            for j in range(n):
                a, b = i + j, i + (j + 1) % n
                faces.append((a, b, (b + n) % total, (a + n) % total))
        return self.mesh(name, sum(rings, []), faces, mat, pos, bevel)

    def box(self, name, pos, size, mat, bevel=0.2):
        x, y, z = Vector(size) * 0.5
        return self.loft(
            name,
            [[(-x, -y, h), (x, -y, h), (x, y, h), (-x, y, h)] for h in (-z, z)],
            mat,
            pos,
            bevel,
        )

    def turn(self, name, pos, profile, mat, bevel=0, loop=False, sides=96):
        angles = [2 * pi * i / sides for i in range(sides)]
        return self.loft(
            name,
            [[(r * cos(a), r * sin(a), z) for a in angles] for r, z in profile],
            mat,
            pos,
            bevel,
            loop,
        )

    def disc(self, name, pos, r, depth, mat, bevel=0.12, hole=0):
        profile = [(r, -depth / 2), (r, depth / 2)]
        if hole:
            profile.extend([(hole, depth / 2), (hole, -depth / 2)])
        return self.turn(name, pos, profile, mat, bevel, bool(hole), 64)

    def cable(self, name, path, radius, mat):
        data = bpy.data.curves.new(name, "CURVE")
        data.dimensions = "3D"
        data.resolution_u = 32
        data.bevel_depth = radius * 0.001
        data.bevel_resolution = 6
        data.use_fill_caps = True
        spline = data.splines.new("BEZIER")
        spline.bezier_points.add(len(path) - 1)
        for point, co in zip(spline.bezier_points, path):
            point.co = mm(co)
            point.handle_left_type = point.handle_right_type = "AUTO"
        return self.add(name, data, mat, (0, 0, 0))

    def stamp(self, text, pos, size, mat, rear=False):
        data = bpy.data.curves.new(text, "FONT")
        data.body = text
        data.size = size * 0.001
        data.align_x = data.align_y = "CENTER"
        data.extrude = 0.000075
        data.bevel_depth = 0.000025
        ob = self.add("Legend • " + text, data, mat, pos)
        if rear:
            ob.rotation_euler = (pi / 2, 0, pi)
        return ob


def subtract(target, tool):
    mod = target.modifiers.new("Recess", "BOOLEAN")
    while target.modifiers[0] != mod:
        bpy.context.view_layer.objects.active = target
        bpy.ops.object.modifier_apply(modifier=target.modifiers[0].name)
    mod.operation = "DIFFERENCE"
    mod.object = tool
    bpy.context.view_layer.objects.active = target
    bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.data.objects.remove(tool, do_unlink=True)


def frame_asset(root, target, distance):
    root.empty_display_size = 0.025
    bpy.context.preferences.filepaths.save_version = 0
    for area in bpy.context.screen.areas:
        if area.type == "VIEW_3D":
            view = area.spaces.active
            view.clip_start = 0.001
            view.region_3d.view_location = mm(target)
            view.region_3d.view_distance = distance
            view.overlay.show_overlays = False
            view.shading.color_type = "MATERIAL"
    for m in bpy.data.materials:
        if m.node_tree:
            for node in m.node_tree.nodes:
                if node.type == "BSDF_PRINCIPLED":
                    m.diffuse_color = node.inputs["Base Color"].default_value
