"""Reopen the seven generated assets and check PBR maps and scene dependencies."""

import bpy
from pathlib import Path


def check_case_profile(col):
    """Check the original 520STFM shell in millimetres, independent of port layout."""

    def profile(name):
        ob = col.all_objects[name]
        return {
            (round(p.y * 1000, 2), round(p.z * 1000, 2))
            for v in ob.data.vertices
            for p in [ob.matrix_world @ v.co]
        }

    rear = profile("Chassis_Rear_Block")
    fascia = profile("Chassis_Middle_Fascia")
    assert max(y for y, z in rear) == 120
    assert max(z for y, z in rear) == 45
    assert (25.5, 40.23) in fascia
    # The leading radius starts slightly below the fascia and rolls up to the vent bed.
    assert {(27, 39.2), (28.2, 41.8), (30, 43.3), (32, 43.9), (42, 44.2)} <= rear
    assert max(z for y, z in profile("Vent_Fins")) <= 45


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
