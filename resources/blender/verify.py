"""Reopen the seven generated assets and check PBR maps and scene dependencies."""

import bpy
from pathlib import Path


def check_case_profile(col):
    """Check the shared STFM/STE side profile in millimetres, including the seam."""

    def profile(name):
        ob = col.all_objects[name]
        return {
            (round(p.y * 1000, 2), round(p.z * 1000, 2))
            for v in ob.data.vertices
            for p in [ob.matrix_world @ v.co]
        }

    rear = profile("Chassis_Rear_Block")
    fascia = profile("Chassis_Middle_Fascia")
    deck = profile("Chassis_Keyboard_Deck")
    fins = profile("Vent_Fins")
    assert {(-120, 25), (-10.5, 50.28)} <= deck
    assert max(y for y, z in rear) - min(y for y, z in deck) == 290
    assert (30.5, 63) in fascia and (32, 63) in rear
    assert all(max(z for y, z in part) == 63 for part in (fascia, rear, fins))
    assert (min(y for y, z in fins), max(y for y, z in fins)) == (57, 170)
    # Flat deck up to the quarter-round, then a vertical face at the rear.
    assert max(y for y, z in fins if z == 63) == 166.5
    assert max(z for y, z in fins if y == 170) == 59.5
    # Compare the front edges of the ribs, excluding the two clipped ends.
    edges = sorted({round(v.co.x*1000, 3) for v in col.all_objects["Vent_Fins"].data.vertices
                    if abs(v.co.y*1000 - 57) < .01 and abs(v.co.x) < .219})
    assert len(edges) >= 122
    assert all(abs(b-a-7) < .01 for a, b in zip(edges, edges[2:]))
    keys = col.all_objects["Keyboard_FKeys"]
    assert round(keys.dimensions.y*1000, 1) == 19.8
    starts = sorted({round(v.co.x*1000, 2) for v in keys.data.vertices
                     if abs(v.co.y*1000 + 8.8) < .01})[::2]
    assert starts == [round(-215.84 + i*29.4, 2) for i in range(10)]
    badge = col.all_objects[col.name + "_Badge"]
    assert {(round(v.co.x*1000), round(v.co.y*1000)) for v in badge.data.vertices} == {
        (122, 9), (211, 9), (221, 19), (132, 19)}
    for name in ("Chassis_Keyboard_Deck", "Chassis_Middle_Fascia", "Chassis_Rear_Block"):
        assert round(col.all_objects[name].dimensions.x * 1000, 2) == 470
    assert round(col.all_objects["Disk shutter"].dimensions.y * 1000, 1) == 94.6
    # Verify the finished surfaces after bevels, as well as the control meshes.
    graph = bpy.context.evaluated_depsgraph_get()
    for name, start, stop in [("Chassis_Middle_Fascia", 29, 30.5),
                              ("Chassis_Rear_Block", 32, 35)]:
        ob = col.all_objects[name].evaluated_get(graph)
        top = max(v.co.z for v in ob.data.vertices if start <= v.co.y*1000 <= stop)
        assert abs(top*1000 - 63) < .01, (name, top)


base = Path(__file__).resolve().parent
variants = {}
for path in sorted(base.glob("atari-*/atari_*.blend")):
    bpy.ops.wm.open_mainfile(filepath=str(path))
    scene = bpy.context.scene
    model = path.stem[6:].upper()
    col = bpy.data.collections["Atari_" + model]
    assert scene.camera and len(col.all_objects) > 5
    assert not [
        im for im in bpy.data.images if im.source == "FILE" and not im.packed_file
    ]
    for im in bpy.data.images:
        if im.source == "FILE":
            assert im.size[0] > 0
            data = any(n in im.name for n in ["roughness", "metallic", "bump"])
            assert im.colorspace_settings.name == ("Non-Color" if data else "sRGB")
    if "ST" in model and model != "STM1":
        check_case_profile(col)
        for port in (0, 1):
            prefix = f"DE9 port {port} pin "
            pins = [ob for ob in col.all_objects if ob.name.startswith(prefix)]
            assert len(pins) == 9
            rows = [round(ob.location.z * 1000, 2) for ob in pins]
            assert rows.count(min(rows)) == 5 and rows.count(max(rows)) == 4
            assert all(
                ob.data.materials[0].node_tree.nodes["Principled BSDF"]
                .inputs["Metallic"].default_value == 1 for ob in pins
            )
        assert "UK rating plate" in col.all_objects
        assert any(ob.type == "FONT" and ob.data.body == model for ob in col.all_objects)
        assert ("Stereo_L" in col.all_objects) == model.endswith("E")
        assert ("STE_Paddles_metal" in col.all_objects) == model.endswith("E")
        assert f"Atari_{model}_Badge" in col.all_objects
        assert len(bpy.data.images) == 6
        v = sorted(
            (len(ob.data.polygons), len(ob.data.vertices))
            for ob in col.all_objects
            if ob.type == "MESH"
        )
        assert variants.setdefault(model[-1], v) == v
    if model == "SC1224":
        assert len(bpy.data.images) == 7
        assert (
            bpy.data.materials["MAT_SC1224_Screen"]
            .node_tree.nodes["CRT_Screen_Image"]
            .image
        )
    print("OK", model, len(col.all_objects), len(bpy.data.images))
bpy.ops.wm.open_mainfile(filepath=str(base / "studio.blend"))
assert len(bpy.data.libraries) == 7
assert all(
    lib.filepath.startswith("//") and not lib.is_missing for lib in bpy.data.libraries
)
print("All links verified")
