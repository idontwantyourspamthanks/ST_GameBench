"""Run with blender -b studio.blend -P gallery.py -- [--proof] [shot names]."""
from pathlib import Path
import sys
import bpy
from mathutils import Vector

args = sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
proof = "--proof" in args
out = Path("/tmp/st-proofs") if proof else Path(__file__).resolve().parent / "gallery"
out.mkdir(exist_ok=True)
# Camera, subject, focal length, aperture, light set, visible equipment.
shots = {
    "01-520stfm": ((.56,-.85,.46), (0,.006,.035), 58, 13, "night", "solo"),
    "02-workstation": ((-.21,-1.49,.71), (0,.035,.096), 51, 13, "night", "all"),
    "03-keyboard": ((-.283,-.295,.145), (-.074,-.025,.045), 73, 12, "night", "solo"),
    "04-floppy": ((.57,-.12,.122), (.226,.087,.037), 65, 10, "day", "solo"),
    "05-left": ((-.75,-.57,.61), (0,.012,.027), 54, 16, "day", "solo"),
    "06-badge": ((.263,-.207,.193), (.171,.014,.060), 79, 10, "night", "solo"),
    "07-rear": ((-.41,1.05,.295), (0,.075,.035), 58, 16, "night", "solo"),
    "08-vents": ((-.36,.429,.157), (-.155,.156,.058), 76, 12, "night", "solo"),
    "09-midi": ((-.59,.221,.085), (-.223,.105,.032), 68, 12, "night", "solo"),
    "10-controls": ((.39,-.63,.49), (0,.0,.034), 56, 13, "day", "pair"),
    "11-overhead": ((0,-.121,1.52), (0,-.12,.025), 54, 22, "day", "desk"),
    "12-dusk": ((.74,-1.25,.495), (0,.04,.1), 49, 11, "dusk", "all"),
}
s = bpy.context.scene
cam = s.camera
cam.data.clip_start = .001
prefs = bpy.context.preferences.addons["cycles"].preferences
prefs.compute_device_type = "CUDA"
prefs.get_devices()
if any(d.type == "CUDA" for d in prefs.devices):
    for d in prefs.devices:
        d.use = d.type == "CUDA"
    s.cycles.device = "GPU"
s.cycles.samples = 24 if proof else 128
s.cycles.use_denoising = True
s.cycles.adaptive_threshold = .04 if proof else .015
s.render.resolution_x = 640 if proof else 2880
s.render.resolution_y = 400 if proof else 1800
s.render.image_settings.quality = 97
floor = bpy.data.objects["Slate"].data.materials[0].node_tree.nodes["Principled BSDF"]
bg = s.world.node_tree.nodes["Background"]
for ob in list(s.objects):
    if ob.type == "LIGHT":
        bpy.data.objects.remove(ob, do_unlink=True)
lights = []
for pos, width, height in [
    ((-.52,-.47,.77),.63,.42), ((.7,-.16,.38),.55,.33),
    ((.14,.63,.43),.74,.135), ((-.66,.27,.18),.42,.12),
]:
    bpy.ops.object.light_add(type="AREA", location=pos)
    ob = bpy.context.object
    ob.rotation_euler = (Vector((0,0,.035))-ob.location).to_track_quat('-Z','Y').to_euler()
    ob.data.shape = "RECTANGLE"
    ob.data.size, ob.data.size_y = width, height
    lights.append(ob.data)
warm, cool, white = (1,.80,.60), (.48,.7,1), (1,.96,.91)
sets = {
    "night": ((.009,.016,.03), .038, [(12,white),(2.7,cool),(11,cool),(1.75,warm)]),
    "day": ((.18,.167,.15), .14, [(16,white),(4,white),(8,white),(2,white)]),
    "dusk": ((.012,.011,.025), .018, [(6,cool),(3,(1,.26,.08)),(13,(.22,.42,1)),(2.2,warm)]),
}
positions = {
    "pair": {"CX40": (-.133,-.035,0), "STM1": (.085,-.025,0)},
    "desk": {"CX40": (-.383,-.141,0), "STM1": (.319,-.15,0)},
}
selected = set(args) - {"--proof"}
if selected - shots.keys():
    raise ValueError(f"Unknown shots: {selected - shots.keys()}")
for name, (eye, aim, lens, aperture, style, group) in shots.items():
    if selected and name not in selected:
        continue
    surface, ambient, rig = sets[style]
    floor.inputs["Base Color"].default_value = (*surface,1)
    floor.inputs["Roughness"].default_value = .72
    bg.inputs["Strength"].default_value = ambient/.16
    for light, (power, color) in zip(lights, rig):
        light.energy, light.color = power, color
    for model in ("520STFM","STM1","CX40","SC1224"):
        ob = bpy.data.objects[model]
        ob.hide_render = group not in {
            "520STFM": ("solo","desk","all"), "SC1224": ("all",),
            "STM1": ("desk","all","pair"), "CX40": ("desk","all","pair"),
        }[model]
        if model == "520STFM":
            ob.location.y = 0 if group == "solo" else -.145
        if model in ("CX40","STM1"):
            ob.location = positions["pair" if group == "pair" else "desk"][model]
    cam.location = eye
    cam.rotation_euler = (Vector(aim)-cam.location).to_track_quat('-Z','Y').to_euler()
    cam.data.lens = lens
    cam.data.dof.use_dof = True
    cam.data.dof.focus_distance = (Vector(aim)-cam.location).length
    cam.data.dof.aperture_fstop = aperture
    s.render.filepath = str(out / (name+".jpg"))
    bpy.ops.render.render(write_still=True)
