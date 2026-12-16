"""Assemble the seven source collections with one computer visible at a time."""

from pathlib import Path
import sys
import bpy
from mathutils import Vector

BASE = Path(__file__).resolve().parent
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
bpy.context.preferences.filepaths.save_version = 0
scene.render.engine = "CYCLES"
scene.cycles.samples = 128
scene.cycles.use_denoising = True
scene.render.resolution_x = 2000
scene.render.resolution_y = 1320
scene.view_settings.look = "AgX - Medium High Contrast"


def instance(folder, name, location, angle=0, visible=True):
    path = BASE / folder / f"atari_{name.lower()}.blend"
    with bpy.data.libraries.load(str(path), link=True) as (src, dest):
        assert "Atari_" + name in src.collections
        dest.collections = ["Atari_" + name]
    ob = bpy.data.objects.new(name, None)
    scene.collection.objects.link(ob)
    ob.instance_type = "COLLECTION"
    ob.instance_collection = dest.collections[0]
    ob.location = location
    ob.rotation_euler.z = angle
    ob.hide_render = ob.hide_viewport = not visible
    ob.empty_display_size = 0.02


for model in ("520STFM", "1040STFM", "520STE", "1040STE"):
    instance("atari-st", model, (0, -0.145, 0), visible=model == "520STFM")
instance("atari-sc1224", "SC1224", (0, 0.273, 0))
instance("atari-mouse", "STM1", (0.305, -0.15, 0), -0.12)
instance("atari-joystick", "CX40", (-0.383, -0.141, 0), 0.14)

scene.world = bpy.data.worlds.new("Studio")
scene.world.node_tree.nodes["Background"].inputs["Color"].default_value = (
    0.155,
    0.165,
    0.19,
    1,
)
bpy.ops.mesh.primitive_plane_add(size=40, location=(0, 0, -0.0001))
floor = bpy.context.object
floor.name = "Slate"
mat = bpy.data.materials.new("Table")
mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (
    0.045,
    0.055,
    0.072,
    1,
)
mat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.64
floor.data.materials.append(mat)
for pos, energy, size, color in [
    ((-0.48, -0.64, 1.22), 27, 0.95, (1, 0.98, 0.94)),
    ((0.85, -0.30, 0.72), 11, 0.64, (0.88, 0.94, 1)),
    ((-0.17, 0.89, 0.86), 18, 0.7, (0.91, 0.95, 1)),
]:
    bpy.ops.object.light_add(type="AREA", location=pos)
    lamp = bpy.context.object
    lamp.data.size = size
    lamp.data.energy = energy
    lamp.data.color = color
    lamp.rotation_euler = (-lamp.location).to_track_quat("-Z", "Y").to_euler()

bpy.ops.object.camera_add(location=(0.43, -1.46, 0.815))
cam = scene.camera = bpy.context.object
cam.data.lens = 54
cam.rotation_euler = (
    (Vector((0, 0.036, 0.095)) - cam.location).to_track_quat("-Z", "Y").to_euler()
)
for area in bpy.context.screen.areas:
    if area.type == "VIEW_3D":
        space = area.spaces.active
        space.region_3d.view_perspective = "CAMERA"
        space.overlay.show_overlays = False
        space.shading.color_type = "MATERIAL"
        space.clip_start = 0.001
scene.render.image_settings.file_format = "JPEG"
scene.render.image_settings.quality = 96
scene.render.filepath = "//studio.jpg"
# Make links relative to the saved scene, even when Blender was started elsewhere.
for library in bpy.data.libraries:
    library.filepath = "//" + str(Path(library.filepath).relative_to(BASE))
bpy.ops.wm.save_as_mainfile(
    filepath=str(BASE / "studio.blend"), compress=True, relative_remap=False
)
if "--render" in sys.argv:
    bpy.ops.render.render(write_still=True)
