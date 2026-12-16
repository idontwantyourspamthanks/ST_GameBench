"""Build the wired Atari STM1 and CX40 as separate studio-ready assets."""

from pathlib import Path
from math import sin, cos, pi
import sys
import bpy

BASE = Path(__file__).resolve().parent
sys.path.insert(0, str(BASE))
from hardware import Parts, material, mm, subtract, frame_asset


def plug(p, jacket, dark, metal, joystick):
    # The final tangent runs down the right of the device. Plug points towards -Y.
    x = 101 if joystick else 82
    # A loose coil. Successive turns rise by more than the jacket diameter.
    exit_z = 17 if joystick else 12
    path = [(0, 45, exit_z), (0, 76, exit_z - 1), (1, 88, 8)]
    for i in range(41):
        angle = pi - i * pi / 8
        path.append((53 + 47 * cos(angle), 108 + 45 * sin(angle), 3.2 + i * 0.35))
    path.extend([(x + 10, 73, 14), (x, 46, 9), (x, 21, 7)])
    p.cable("PVC lead", path, 2.15, jacket)
    p.disc("Sleeve core", (0, 54, exit_z - .1), 2.9, 13, jacket).rotation_euler.x = pi / 2
    p.disc("Plug tail", (x, 20, 7), 2.6, 10, jacket).rotation_euler.x = pi / 2
    for i in range(7):
        p.disc(
            "Flex sleeve",
            (0, 51 + i * 1.7, exit_z - i * 0.03),
            4.5 - 0.23 * i,
            1.14,
            jacket,
        ).rotation_euler.x = (
            pi / 2
        )
    p.box("DE9 • grip", (x, 1, 7), (26, 31, 14), jacket, 2)
    for i in range(7):
        p.box("Grip rib", (x, 4 + i * 1.72, 7.35), (26.9, 1, 14.7), jacket, 0.42)
    for i in range(6):
        p.disc(
            "Cord guard", (x, 16 + i * 1.65, 7), 4.9 - 0.45 * i, 1.25, jacket
        ).rotation_euler.x = (pi / 2)
    p.box("Flange", (x, -14, 7), (24, 2, 12), metal, 0.6)
    for w, h, y0, y1, mat in [(17, 9, -15, -21, metal), (15.9, 7.9, -20, -21.3, dark)]:
        p.loft(
            "D connector",
            [
                [
                    (x + s * (w / 2 - (1 - t) * 0.6), y, 7 + t * h / 2)
                    for s, t in [(-1, 1), (1, 1), (1, -1), (-1, -1)]
                ]
                for y in (y0, y1)
            ],
            mat,
            bevel=0.48,
        )
    for n, z in [(5, 8.42), (4, 5.58)]:
        for i in range(n):
            p.disc(
                "Contact",
                (x + 2.77 * (i - (n - 1) / 2), -21.35, z),
                0.87,
                0.22,
                metal,
                0.04,
                0.61,
            ).rotation_euler.x = (
                pi / 2
            )


def mouse(p, dark, metal):
    shell = material("Warm grey ABS", (0.321, 0.326, 0.307), grain=0.13)
    logo = material("Base label", (0.135, 0.13, 0.12))
    slider = material("Nylon glides", (0.56, 0.54, 0.48))
    # Side view in The Backoffice STM1 video (O2PlfpM-mH0). The seam
    # peaks 39% of the body length from the cord, with two straight falls.
    def ramp(y):
        return 31.75 - .19 * abs(y - 10.5)

    seam = [(y, ramp(y) - 6.3) for y in (-48.41, 10.5, 48.41)]
    profile = [(-43, 1), (48.41, 1), *reversed(seam), (-48.41, 8), (-43, 8)]
    bottom = p.loft("Lower shell", [[(x, y, z) for y, z in profile]
                                   for x in (-37.25, 37.25)], shell, bevel=.85)
    p.loft("Parting line", [[(x, y, z + dz) for x, dz in
                             [(-36.8,-.35), (36.8,-.35), (36.8,.8), (-36.8,.8)]]
                            for y, z in seam], dark)

    # Both buttons descend towards the lead. Only the shoulders roll over.
    def section(x0, x1, y, z):
        points = [(x0, y, z - 5.9), (x1, y, z - 5.9)]
        for side, x in [(1, x1), (-1, x0)]:
            if abs(x) < 1:
                points.append((x, y, z))
                continue
            for i in range(17):
                a = (i if side == 1 else 16 - i) * pi / 32
                points.append((x + side * 4.9 * (cos(a) - 1), y, z + 4.9 * (sin(a) - 1)))
        return points

    p.loft("Sloping palm rest", [section(-37.25, 37.25, y, ramp(y))
                                 for y in (-48.41, 10.15)], shell, bevel=.65)
    for name, x0, x1 in [("Left switch", -37.25, -.4), ("Right switch", .4, 37.25)]:
        p.loft(name, [section(x0, x1, y, ramp(y)) for y in (10.85, 48.41)],
               shell, bevel=.42)

    # The Fuji is moulded in relief in the same ABS as the palm rest.
    for sign in (-1, 0, 1):
        rings = []
        for i in range(25):
            t = i / 24
            x = sign * (1.74 + 5 * t**3.1)
            y = -34 - 9.3 * t
            w = 0.65 + abs(sign) * 0.65 * t**3
            rings.append(
                [
                    (xx, y, ramp(y) + dz)
                    for xx, dz in [
                        (x - w, -0.25),
                        (x + w, -0.25),
                        (x + w, 0.4),
                        (x - w, 0.4),
                    ]
                ]
            )
        p.loft("Raised Fuji", rings, shell, bevel=.14)
    subtract(bottom, p.disc("Ball well", (0, -2, 5), 19, 16, dark))
    for f in bottom.data.polygons:
        if abs(f.normal.z) > .999:
            f.use_smooth = False
    p.disc("Retaining ring", (0, -2, 1.65), 18.55, 1.75, dark, 0.22, 9.4)
    p.disc("Twist lock", (0, -2, 0.79), 17.9, 0.62, shell, 0.16, 10)
    for x in (-14, 14):
        p.box("Tool slot", (x, -2, 0.47), (2, 6, 0.25), dark, 0.12)
    bpy.ops.mesh.primitive_uv_sphere_add(
        segments=96, ring_count=64, radius=0.011, location=(0, -0.002, 0.011)
    )
    ball = bpy.context.object
    ball.name = "Rubber coated tracking ball"
    ball.parent = p.root
    for col in list(ball.users_collection):
        col.objects.unlink(ball)
    p.collection.objects.link(ball)
    ball.data.materials.append(material("Ball", (0.105, 0.11, 0.11), 0.76, grain=0.32))
    bpy.ops.object.shade_smooth()
    for x in (-27, 27):
        for y in (-37, 37):
            p.disc("Glide", (x, y, 0.62), 4.4, 1.24, slider)
    p.stamp("ATARI   STM1", (0, -34, 0.98), 4, logo).rotation_euler.x = pi
    return material("Mouse cord", (0.255, 0.253, 0.23), 0.53)


def joystick(p, dark, metal):
    body = material("Textured black ABS", (0.018, 0.018, 0.019), 0.48, grain=0.32)
    boot = material("Vulcanised rubber", (0.012, 0.012, 0.013), 0.57, grain=0.18)
    lip = material("Polished edges", (0.023, 0.023, 0.024), 0.29)
    red = material("Fire • vermilion", (0.62, 0.014, 0.004), 0.28)
    orange = material("Direction print", (0.9, 0.265, 0.008), 0.39)
    p.box("Lower tub", (0, 0, 11.2), (95, 95, 20), body, 4)
    p.box("Case reveal", (0, 0, 20.4), (97, 97, 1.4), dark, 0.5)
    p.box("Upper case", (0, 0, 26.6), (101.6, 101.6, 11.4), body, 2.2)
    for x in (-37, 37):
        for y in (-37, 37):
            p.disc("Foot", (x, y, 1), 6.2, 2, boot)
            p.disc("Screw well", (x * 0.72, y * 0.72, 1.2), 3.7, 0.4, dark)
            p.disc("Screw", (x * 0.72, y * 0.72, 1.05), 2, 0.4, metal)
            for a in (0, pi / 2):
                p.box(
                    "Cross", (x * 0.72, y * 0.72, 0.82), (3.2, 0.6, 0.12), dark, 0.04
                ).rotation_euler.z = a
    p.stamp("ATARI", (0, 0, 1.2), 11, lip).rotation_euler.x = pi
    p.disc("Direction bezel", (0, 0, 32.5), 41, 1.8, lip, 0.54, 34)
    p.disc("Printed annulus", (0, 0, 33.32), 40.1, 0.4, body, 0.14, 34.8)
    for i in range(64):
        a = i * pi / 32
        if i in (15, 16, 17):
            continue
        if i % 16 == 0:
            p.loft(
                "Direction",
                [[(35, -2, z), (39.8, 0, z), (35, 2, z)] for z in (33.49, 33.61)],
                orange,
            ).rotation_euler.z = a
        else:
            p.box(
                "Index",
                (37.4 * cos(a), 37.4 * sin(a), 33.55),
                (3.3, 2.25, 0.11),
                orange,
                0.04,
            ).rotation_euler.z = a
    p.stamp("TOP", (0, 37.4, 33.55), 4.6, orange)
    p.disc("Fire escutcheon", (-36, 36, 32.65), 11.8, 2.1, lip, 0.55, 9.5)
    p.disc("Button clearance", (-36, 36, 32.82), 9.7, 1.3, dark)
    p.turn(
        "Fire button",
        (-36, 36, 0),
        [(9, 32), (9, 36), (8.8, 36.9), (8.1, 37.5), (7, 37.7), (3, 37.9)],
        red,
    )
    profile = [(34.8, 32), (34.8, 33.4)]
    for i in range(4):
        r = 34.8 - 5.6 * i
        z = 33.4 + 3 * i
        for j in range(1, 25):
            t = j / 24
            profile.append((r - 5.6 * t, z + 3 * t + 2.4 * sin(pi * t)))
    profile.extend([(12, 46), (11.7, 48), (11.7, 51), (10.9, 52)])
    p.turn("Concentric bellows", (0, 0, 0), profile, boot, sides=160)
    grip = [
        (10.75, 49),
        (10.75, 52),
        (10.35, 53),
        (10.35, 120),
        (10.2, 123),
        (9.5, 125),
        (8.2, 126.5),
        (6.6, 127),
    ]
    # Rounded octagonal cross section, with broad shallow flats.
    rings = []
    for r, z in grip:
        ring = []
        for k in range(8):
            a = k * pi / 4
            for j in range(9):
                b = a + (j / 8 - 0.5) * pi / 4
                ring.append(
                    (
                        r * (0.66 * cos(a) + 0.34 * cos(b)),
                        r * (0.66 * sin(a) + 0.34 * sin(b)),
                        z,
                    )
                )
        rings.append(ring)
    p.loft("Octagonal grip", rings, boot)
    return boot


def build(model, builder, folder):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    col = bpy.data.collections.new("Atari_" + model)
    scene.collection.children.link(col)
    root = bpy.data.objects.new(col.name + "_Root", None)
    col.objects.link(root)
    p = Parts(root, col)
    dark = material("Shadow", (0.003, 0.003, 0.004), 0.76)
    metal = material("Nickel", (0.57, 0.55, 0.51), 0.3, 0.9)
    jacket = builder(p, dark, metal)
    stick = builder == joystick
    plug(p, jacket, dark, metal, stick)
    target = (0, 0, 51 if stick else 15)
    frame_asset(root, target, 0.31)
    studio = bpy.data.collections.new("Studio")
    scene.collection.children.link(studio)
    Parts(None, studio).box(
        "Table",
        (0, 0, -5.1),
        (3000, 3000, 10),
        material("Slate", (0.09, 0.105, 0.13), 0.65),
    )
    for pos, power, size in [
        ((-230, -160, 310), 2.3, 0.26),
        ((195, 180, 250), 2.6, 0.19),
        ((210, -120, 100), 0.65, 0.23),
    ]:
        light = bpy.data.lights.new("Softbox", "AREA")
        light.energy = power
        light.size = size
        ob = bpy.data.objects.new(light.name, light)
        studio.objects.link(ob)
        ob.location = mm(pos)
        ob.rotation_euler = (
            (mm(target) - ob.location).to_track_quat("-Z", "Y").to_euler()
        )
    for name, pos, aim in [
        ("Portrait", (160, -340, 260 if stick else 345), (25, 31, 36 if stick else 8)),
        ("Plan", (35, 42, 470), (35, 43, 0)),
        ("Detail", (-145, -218, 210), target),
        ("Reverse", (-218, 326, 210), (30, 30, 35)),
    ]:
        cam = bpy.data.cameras.new(name)
        cam.lens = 55
        cam.clip_start = 0.001
        ob = bpy.data.objects.new(name, cam)
        studio.objects.link(ob)
        ob.location = mm(pos)
        ob.rotation_euler = (mm(aim) - ob.location).to_track_quat("-Z", "Y").to_euler()
        if name == "Portrait":
            scene.camera = ob
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 96
    scene.render.resolution_x = scene.render.resolution_y = 1400
    scene.view_settings.look = "AgX - Medium High Contrast"
    dest = BASE / folder
    dest.mkdir(exist_ok=True)
    bpy.ops.wm.save_as_mainfile(
        filepath=str(dest / f"atari_{model.lower()}.blend"), compress=True
    )


if __name__ == "__main__":
    build("STM1", mouse, "atari-mouse")
    build("CX40", joystick, "atari-joystick")
