"""Build Fjord's low-poly asset kit in Blender and export it for Godot.

  "C:/Program Files/Blender Foundation/Blender 4.5/blender.exe" -b -P tools/blender/build_assets.py

Writes assets/models/*.glb and art_source/fjord_assets.blend.
Add "-- --preview out.png" to also render a contact sheet, and "--only a,b,c"
to choose which models are on it.

Conventions: 1 unit = 1 m, origin on the ground, models face +Y in Blender
(-Z in Godot). Shapes are flat shaded with a few flat colours each, so light
and haze do the work, as in Firewatch.
"""
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
C = dict(
    wood="8a5a3b", wood_dark="5b3a29", wood_light="b98252", iron="3a3538", canvas="f0dfc0",
    canvas_shade="d9bd93", horn="eadbc0", hoof="2f2627",
    skin="d79a74", shirt="b8483a", trouser="3f4a5e", hat="6b4630", boot="33261f",
    coat="33303a", scarf="c23b2e", bison="4a2f27", bison_mane="2e1e1c", deer="c98750",
    deer_pale="f0d9b5", bark="5a3d30", oak="8d9a3a", oak_lit="b7ab45", cotton="7f9b45",
    cotton_lit="a9b858", pine="2f5a4c", pine_lit="43755a", fir="24473f", fir_lit="356153",
    sage="969a70", sage_lit="b3b083", grass="b9a04c", grass_lit="d8bd62", rock="8c7468",
    rock_lit="ad9180", sandstone="c98d62", sandstone_lit="e0ab7a", sandstone_dark="8a5a3e", berry="b5263a",
    bush="4f7a43", roof="6a3f38", wall="c9a071", wall_red="a4503c", glass="f7c66a",
    trim="ead9b8", rope="cdb07a", wood_warm="9c6a45", canvas_lit="f8ecd2", ox_red="7a4632",
    ox_red_dark="4a2a20", ox_dun="b98d62", ox_dun_dark="7a5639", dress="3f7078", dress_dark="315860",
    apron="ecdcc0", hair="4a2f22", hair_fair="b98a4c", mustard="c9963f", plum="7c4458", plum_dark="613546", straw="dcb767",
    quilt="a63d3a", quilt_blue="47687e", eye="241a18", tin="8f9296",
    bone="e6dcc4", bone_dark="bba98a", ash="5a5350", ember="ff7a2a", flame="ffb347", water="4f8a98",
    water_lit="7db3b5", reed="7f8a45", reed_lit="a3a657", petal_red="d9482f", petal_gold="f0b93a",
    petal_blue="5f6fc0", petal_white="f4ead8", stem="6f8440", cap="b5623c", cap_pale="e9d3ae",
    onion="d58fb0", cactus="6f8a52", elk="8a5d3c", mule="a07c5c", elk_dark="4d3325", wolf="7d7770", wolf_dark="4b4643",
    bear="4a3226", bear_dark="2d1f1a", rabbit="a58a6a", grouse="8c6a48", grouse_dark="5b4332",
    dog="7d553a", dog_pale="ead7b4", hawk="6b4730", moss="75803f", log_dark="6d4a35", log_lit="8e6447")


def hex_linear(h):
    v = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in v] + [1.0]


def material(name):
    m = bpy.data.materials.get(name)
    if not m:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = hex_linear(C[name])
        b.inputs["Roughness"].default_value = 0.95
        m.diffuse_color = hex_linear(C[name])
        glow = {"glass": 1.5, "flame": 3.0, "ember": 2.0}.get(name)
        if glow:
            b.inputs["Emission Color"].default_value = hex_linear(C[name])
            b.inputs["Emission Strength"].default_value = glow
    return m


class Part:
    """One mesh object, assembled from simple shapes."""

    def __init__(self, name, origin=(0, 0, 0)):
        self.name, self.origin, self.bm, self.mats = name, Vector(origin), bmesh.new(), []

    def _paint(self, geom, color, xf):
        verts = [g for g in geom if isinstance(g, bmesh.types.BMVert)]
        bmesh.ops.transform(self.bm, matrix=xf, verts=verts)
        if color not in self.mats:
            self.mats.append(color)
        for f in {f for v in verts for f in v.link_faces}:
            f.material_index = self.mats.index(color)
        return verts

    @staticmethod
    def xf(at, rot=(0, 0, 0), scale=(1, 1, 1)):
        r = Matrix.Rotation(rot[2], 4, "Z") @ Matrix.Rotation(rot[1], 4, "Y") @ Matrix.Rotation(rot[0], 4, "X")
        return Matrix.Translation(at) @ r @ Matrix.Diagonal((*scale, 1))

    def box(self, color, at, size, rot=(0, 0, 0), taper=1.0):
        v = self._paint(bmesh.ops.create_cube(self.bm, size=1)["verts"], color, Matrix())
        for x in v:
            if x.co.z > 0:
                x.co.x *= taper
                x.co.y *= taper
        bmesh.ops.transform(self.bm, matrix=self.xf(at, rot, size), verts=v)
        return self

    def cone(self, color, at, r1, r2, h, seg=7, rot=(0, 0, 0), jitter=0.0):
        g = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=seg, radius1=r1,
                                  radius2=max(r2, 0.001), depth=h)["verts"]
        self._shake(g, jitter)
        self._paint(g, color, self.xf(at, rot))
        return self

    def blob(self, color, at, size, sub=1, jitter=0.0, rot=(0, 0, 0)):
        g = bmesh.ops.create_icosphere(self.bm, subdivisions=sub, radius=0.5)["verts"]
        self._shake(g, jitter)
        self._paint(g, color, self.xf(at, rot, size))
        return self

    def bar(self, color, a, b, w):
        """A square rod from a to b."""
        a, b = Vector(a), Vector(b)
        v = bmesh.ops.create_cube(self.bm, size=1)["verts"]
        turn = (b - a).to_track_quat("Z", "Y").to_matrix().to_4x4()
        self._paint(v, color, Matrix.Translation((a + b) / 2) @ turn @ Matrix.Diagonal((w, w, (b - a).length, 1)))
        return self

    def loft(self, color, rings, seg=8, axis="y", under=None):
        """A skin over rings of (along, x, across, width, depth). Rings stand
        across the body for axis "y" and lie flat, as in a torso, for "z".
        "under" recolours the lower half of a "y" loft."""
        loops = []
        for along, x, across, w, d in rings:
            loop = []
            for i in range(seg):
                a = (i + .5) / seg * math.tau
                u, v = x + math.cos(a) * w / 2, across + math.sin(a) * d / 2
                loop.append(self.bm.verts.new((u, along, v) if axis == "y" else (u, v, along)))
            loops.append(loop)
        for c in (color, under or color):
            if c not in self.mats:
                self.mats.append(c)
        for a, b in zip(loops, loops[1:]):
            for i in range(seg):
                f = self.bm.faces.new((a[i], a[(i + 1) % seg], b[(i + 1) % seg], b[i]))
                low = under and math.sin((i + 1) / seg * math.tau) < -.5
                f.material_index = self.mats.index(under if low else color)
        for loop in (loops[0], loops[-1]):
            self.bm.faces.new(loop).material_index = self.mats.index(color)
        return self

    def tri(self, color, pts):
        """A two-sided blade, for grass."""
        vs = [self.bm.verts.new(p) for p in pts]
        self.bm.faces.new(vs)
        self._paint(vs, color, Matrix())
        return self

    @staticmethod
    def _shake(verts, amount):
        for v in verts:
            v.co += Vector([random.uniform(-amount, amount) for _ in range(3)])

    def build(self, parent=None):
        me = bpy.data.meshes.new(self.name)
        bmesh.ops.transform(self.bm, matrix=Matrix.Translation(-self.origin), verts=self.bm.verts)
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        self.bm.to_mesh(me)
        for m in self.mats:
            me.materials.append(material(m))
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        ob.location = self.origin
        ob.parent = parent
        return ob


# --- wagon and animals -----------------------------------------------------

def wheel(name, at, r):
    p = Part(name, at)
    x, y, z = at
    n = 14
    for i in range(n):  # rim, then iron tyre
        a = (i + .5) / n * math.tau
        chord = 2 * r * math.tan(math.pi / n)
        for col, rr, w, t in (("wood", r - .06, .07, .07), ("iron", r - .012, .08, .024)):
            p.box(col, (x, y + math.cos(a) * rr, z + math.sin(a) * rr), (w, chord, t), (a + math.pi / 2, 0, 0))
    for i in range(10):
        a = i / 10 * math.tau
        p.box("wood_light", (x, y + math.cos(a) * r * .5, z + math.sin(a) * r * .5),
              (.035, .035, r * .92), (a - math.pi / 2, 0, 0))
    p.cone("wood_dark", at, .11, .11, .22, 8, (0, math.pi / 2, 0))
    return p


def empty(name, at, parent, turn=0.0):
    """A named spot the game can look up."""
    ob = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(ob)
    ob.location, ob.rotation_euler, ob.parent = at, (0, 0, turn), parent
    return ob


def sheer(y):
    """The bed sweeps up at both ends, to keep the load in on a slope."""
    return .14 * (y / 1.6) ** 2


def wagon():
    """Two seats on the front bench and two on the lowered tailgate."""
    body = Part("Body")
    ys = [-1.62 + i * .52 for i in range(7)]
    for i in range(6):                                                   # floor and planked sides
        y, lift = (ys[i] + ys[i + 1]) / 2, sheer((ys[i] + ys[i + 1]) / 2)
        tilt = math.atan2(sheer(ys[i + 1]) - sheer(ys[i]), .52)
        body.box("wood", (0, y, .94 + lift), (1.14, .54, .07), (tilt, 0, 0))
        for sx in (-1, 1):
            for row, col in enumerate(("wood", "wood_warm", "wood")):
                body.box(col, (sx * (.585 + row * .018), y, 1.05 + row * .165 + lift), (.05, .535, .15), (tilt, sx * .1, 0))
            body.box("wood_light", (sx * .64, y, 1.49 + lift), (.09, .54, .055), (tilt, 0, 0))
    for sx in (-1, 1):
        for y in (-1.5, -.75, 0, .75, 1.38):
            body.box("wood_dark", (sx * .65, y, 1.14 + sheer(y)), (.05, .08, .54), (0, sx * .1, 0))
    for row, col in enumerate(("wood", "wood_warm", "wood")):             # front wall
        body.box(col, (0, 1.5, 1.17 + row * .165), (1.22, .06, .15))

    # Front bench on iron springs, with a back rail and a footboard.
    body.box("wood_light", (0, 1.66, 1.56), (1.56, .42, .06))
    for sx in (-1, 1):
        body.bar("iron", (sx * .6, 1.5, 1.42), (sx * .6, 1.86, 1.52), .035)
        body.bar("iron", (sx * .6, 1.5, 1.42), (sx * .6, 1.5, 1.55), .035)
        body.bar("wood_dark", (sx * .72, 1.46, 1.55), (sx * .74, 1.40, 1.92), .05)
        body.bar("iron", (sx * .74, 1.43, 1.76), (sx * .76, 1.84, 1.72), .03)
        body.bar("iron", (sx * .76, 1.84, 1.72), (sx * .74, 1.84, 1.58), .03)
        body.bar("wood_dark", (sx * .5, 1.5, 1.02), (sx * .5, 2.1, 1.04), .07)
    body.box("wood_warm", (0, 1.41, 1.86), (1.54, .035, .13), (.1, 0, 0))
    for i in range(3):
        body.box("wood" if i % 2 else "wood_light", (0, 1.9 + i * .13, 1.08 + i * .045), (1.3, .12, .035), (.34, 0, 0))
    body.box("quilt_blue", (.36, 1.65, 1.6), (.6, .4, .03))
    body.bar("wood_dark", (.72, 1.2, .9), (.86, 1.36, 1.85), .045)          # brake lever
    body.bar("iron", (.72, 1.2, .9), (.8, .62, .72), .03)

    # The tailgate, let down on chains, with a quilt to sit on.
    for i in range(4):
        body.box("wood_warm" if i % 2 else "wood", (0, -1.74 - i * .15, 1.09), (1.24, .14, .055))
    for sx in (-1, 1):
        body.box("wood_dark", (sx * .42, -1.97, 1.045), (.07, .62, .045))
        for k in range(5):
            f, g = k / 5, (k + .7) / 5
            at = lambda s: (sx * .62, -1.62 - s * .6, 1.62 - s * .5 - .22 * s * (1 - s))
            body.bar("iron", at(f), at(g), .028)
    body.box("quilt", (0, -1.95, 1.13), (1.12, .46, .035))
    for x in (-.4, -.13, .13, .4):
        body.box("canvas" if abs(x) > .2 else "quilt_blue", (x, -1.95, 1.137), (.13, .465, .035))

    # Running gear.
    body.box("wood_dark", (0, 0, .78), (.16, 2.6, .14))
    for y, r in ((1.15, .52), (-1.15, .64)):
        body.box("wood_dark", (0, y, r), (1.46, .12, .12))
        body.box("wood_dark", (0, y, .82), (.95, .17, .17))
        for sx in (-1, 1):
            body.bar("iron", (sx * .5, y, r), (sx * .12, 0, .76), .035)

    # What the family brought.
    body.box("wood_dark", (.8, .06, .92), (.44, .5, .05))                  # water barrel on its shelf
    body.loft("wood_warm", [(.95, .82, .06, .34, .34), (1.1, .82, .06, .42, .42), (1.32, .82, .06, .42, .42),
                            (1.5, .82, .06, .34, .34)], 10, "z")
    for z in (1.03, 1.4):
        body.cone("iron", (.82, .06, z), .207, .207, .035, 10)
    body.box("wood_warm", (-.81, .06, 1.1), (.26, .84, .28))               # tool chest
    body.box("wood_light", (-.82, .06, 1.255), (.3, .9, .04), (0, -.08, 0))
    for y in (-.24, .36):
        body.box("iron", (-.945, .06 + y - .06, 1.18), (.02, .06, .14))
    body.bar("wood_light", (-.84, -.95, 1.32), (-.84, .2, 1.30), .035)   # shovel
    body.box("tin", (-.84, .32, 1.29), (.19, .26, .025))
    body.cone("iron", (.74, -1.42, 1.32), .15, .13, .04, 9, (0, math.pi / 2, 0))   # skillet
    body.bar("iron", (.74, -1.42, 1.45), (.72, -1.42, 1.62), .03)
    body.cone("wood_dark", (-.36, -1.45, .56), .09, .12, .2, 8)            # tar bucket
    body.bar("rope", (-.36, -1.45, .64), (-.36, -1.45, .92), .02)
    body.bar("iron", (-.78, 1.36, 2.02), (-.95, 1.5, 2.04), .025)          # lantern on a hook
    body.cone("glass", (-.95, 1.5, 1.88), .055, .045, .13, 6)
    for z in (1.8, 1.96):
        body.cone("iron", (-.95, 1.5, z), .07, .05, .035, 6)
    body.box("wood_light", (-.28, -1.2, 1.22), (.5, .5, .42))              # load, seen from behind
    body.box("wood_dark", (-.28, -1.46, 1.22), (.52, .03, .07))
    body.loft("canvas_shade", [(1.02, .28, -1.2, .4, .4), (1.2, .3, -1.2, .5, .46), (1.42, .28, -1.2, .4, .38),
                               (1.52, .28, -1.2, .14, .14)], 8, "z")
    body.loft("wood", [(1.02, .24, -.6, .4, .4), (1.3, .24, -.6, .5, .5), (1.6, .24, -.6, .4, .4)], 9, "z")
    body.box("wood", (-.26, -.5, 1.3), (.54, .7, .6))
    body.loft("quilt", [(-.62, 0, 1.62, .2, .2), (-.6, 0, 1.62, .27, .27), (-.2, 0, 1.62, .27, .27)], 8, "y")
    body.cone("quilt_blue", (-.1, -1.15, 1.52), .11, .11, .62, 8, (0, math.pi / 2, 0))
    root = body.build()

    # Canvas bonnet over bowed hoops, sagging in between.
    cover = Part("Cover")
    seg, hoops = 10, [-1.5, -.8, -.1, .6, 1.24]

    def arch(y, k, drop=.0):
        pts = []
        for i in range(seg + 1):
            a = i / seg * math.pi
            pts.append(Vector((-math.cos(a) * .715 * k, y, 1.47 + sheer(y) - drop + math.sin(a) ** .75 * 1.12 * k)))
        return pts
    rings = [arch(-1.68, 1.07)]
    for i, y in enumerate(hoops):
        rings.append(arch(y, 1.0))
        if i < 4:
            rings.append(arch((y + hoops[i + 1]) / 2, .965))
    rings.append(arch(1.38, 1.07))
    for a, b in zip(rings, rings[1:]):
        n = rings.index(a)
        for i in range(seg):
            q = [a[i], a[i + 1], b[i + 1], b[i]]
            hem = n in (0, len(rings) - 2)
            patch = (n, i) in ((3, 2), (6, 7))
            cover.tri("canvas_shade" if hem or patch else "canvas_lit" if i in (4, 5) else "canvas", q)
            cover.tri("canvas_shade", [Vector((v.x * .975, v.y, 1.45 + (v.z - 1.45) * .975)) for v in q][::-1])
    for sx in (0, seg):                                                  # skirt, tied down over the sides
        for a, b in zip(rings[1:-1], rings[2:-1]):
            p0, p1 = a[sx], b[sx]
            out = Vector((.03 if sx else -.03, 0, -.16))
            mid = (p0 + p1) / 2 + out
            cover.tri("canvas", [p0, p1, p1 + out / 2, mid, p0 + out / 2])
            cover.bar("rope", mid + Vector((0, 0, .03)), mid + Vector((0, 0, -.2)), .02)
    for y in hoops:
        pts = [Vector((v.x * .955, v.y, 1.45 + (v.z - 1.45) * .955)) for v in arch(y, 1.0)]
        for a, b in zip(pts, pts[1:]):
            cover.bar("wood_light", a, b, .04)
    cover.build(root)

    # Tongue, yokes and bows turn with the oxen, so they are a part of their own.
    h = Part("Harness", (0, 1.15, .72))
    h.bar("wood_dark", (0, 1.2, .74), (0, 6.8, .78), .1)
    for y in (4.02, 6.72):
        for sx in (-1, 1):
            h.bar("wood_light", (0, y, 1.60), (sx * .34, y, 1.66), .1)
            h.bar("wood_light", (sx * .33, y, 1.66), (sx * .78, y, 1.66), .105)
            h.bar("wood_light", (sx * .77, y, 1.66), (sx * .93, y, 1.60), .09)
            for x in (.34, .76):
                h.bar("wood_warm", (sx * x, y, 1.76), (sx * x, y, 1.06), .04)
            h.bar("wood_warm", (sx * .34, y, 1.07), (sx * .55, y, .95), .045)
            h.bar("wood_warm", (sx * .76, y, 1.07), (sx * .55, y, .95), .045)
        h.cone("iron", (0, y, 1.52), .07, .07, .03, 8, (math.pi / 2, 0, 0))
        h.bar("iron", (0, y, 1.5), (0, y - .1, .8), .035)
    h.build(root)

    for n, (x, y, z, turn) in enumerate(((-.37, 1.63, 1.6, 0), (.37, 1.63, 1.62, 0),
                                         (-.31, -1.97, 1.155, math.pi), (.31, -1.97, 1.155, math.pi))):
        empty(f"Seat{n + 1}", (x, y, z), root, turn)
    for name, at, r in (("WheelFL", (-.8, 1.15, .52), .52), ("WheelFR", (.8, 1.15, .52), .52),
                        ("WheelRL", (-.8, -1.15, .64), .64), ("WheelRR", (.8, -1.15, .64), .64)):
        wheel(name, at, r).build(root)
    return root


def ox(coat, dark):
    b = Part("Body")
    b.loft(coat, [(-1.0, 0, 1.24, .22, .3), (-.9, 0, 1.2, .54, .62), (-.55, 0, 1.13, .7, .78), (-.05, 0, 1.08, .8, .86),
                  (.35, 0, 1.12, .74, .88), (.6, 0, 1.2, .58, .78), (.82, 0, 1.27, .4, .56), (1.02, 0, 1.34, .32, .42)], 10, under=dark)
    b.loft(dark, [(.5, 0, .84, .08, .2), (.8, 0, .98, .07, .3), (1.0, 0, 1.12, .05, .2)], 6)   # dewlap
    b.bar(dark, (0, -1.0, 1.3), (0, -1.09, .72), .05)
    b.blob("hoof", (0, -1.1, .64), (.1, .1, .26), 1)
    root = b.build()
    h = Part("Head", (0, 1.0, 1.36))
    h.loft(coat, [(.95, 0, 1.38, .26, .3), (1.08, 0, 1.40, .32, .36), (1.24, 0, 1.31, .29, .32), (1.42, 0, 1.19, .21, .24)], 8)
    h.loft(dark, [(1.40, 0, 1.2, .22, .24), (1.5, 0, 1.13, .23, .21), (1.56, 0, 1.1, .17, .14)], 8)
    h.box("horn", (0, 1.29, 1.445), (.11, .24, .03), (-.55, 0, 0), .7)                    # blaze
    for s in (-1, 1):
        base, mid, tip = Vector((s * .12, 1.05, 1.53)), Vector((s * .36, 1.08, 1.6)), Vector((s * .46, 1.14, 1.82))
        for p, q, r1, r2 in ((base, mid, .042, .032), (mid - Vector((s * .012, 0, .012)), tip, .032, .006)):
            turn = (q - p).to_track_quat("Z", "Y").to_euler()
            h.cone("horn", (p + q) / 2, r1, r2, (q - p).length, 6, tuple(turn))
        h.box(dark, (s * .25, 1.03, 1.43), (.2, .05, .11), (0, s * .35, s * -.2), .8)
        h.box("eye", (s * .148, 1.2, 1.38), (.02, .05, .045))
    h.build(root)
    for name, sx, y in (("LegFL", -1, .5), ("LegFR", 1, .5), ("LegBL", -1, -.72), ("LegBR", 1, -.72)):
        x, back = sx * .23, y < 0
        leg = Part(name, (x, y, 1.05))
        leg.loft(coat, [(1.2, x, y, .16, .34 if back else .26), (.9, x, y, .2, .36 if back else .26),
                        (.58, x, y - (.04 if back else 0), .13, .17)], 7, "z")
        leg.loft(dark, [(.6, x, y - (.04 if back else 0), .13, .165), (.3, x, y - (.03 if back else 0), .09, .1),
                        (.08, x, y, .12, .14)], 7, "z")
        leg.box("hoof", (x, y + .015, .045), (.14, .17, .09), (0, 0, 0), .85)
        leg.build(root)
    return root


def beast(coat, dark, h, length, width, depth, neck, head, under=None, leg=.1, ear=(.05, .12), horn=None,
          tail="short", hump=0.0, mane=None, paw=False, snout=.55, pet=False):
    """A four-legged animal. h is shoulder height; neck is (forward, up) from
    the chest and head is (length, width, depth). Head and legs are parts."""
    b, zc, back, front = Part("Body"), h - depth / 2, -length / 2, length / 2
    b.loft(coat, [(back, 0, zc + depth * .12, width * .3, depth * .36), (back + length * .07, 0, zc + depth * .06, width * .78, depth * .8),
                  (-length * .16, 0, zc, width * .96, depth * .92), (length * .14, 0, zc, width, depth)], 9, under=under)
    b.loft(mane or coat, [(length * .1, 0, zc, width * .98, depth * .98), (length * .32, 0, zc + hump * .5, width * .95, depth + hump),
                          (front - length * .06, 0, zc + hump * .4, width * .72, depth * .84 + hump * .6),
                          (front + length * .02, 0, zc + hump * .3, width * .42, depth * .5)], 9, under=None if mane else under)
    ny, nz = front + neck[0], zc + depth * .2 + neck[1]
    b.loft(mane or coat, [(front - length * .16, 0, zc + depth * .1 + hump * .4, width * .62, depth * .74),
                          (front + neck[0] * .45, 0, zc + depth * .18 + neck[1] * .45, head[1] * 1.15, head[2] * 1.55),
                          (ny + head[0] * .08, 0, nz, head[1] * .92, head[2] * 1.05)], 8)
    if tail == "short":
        b.box(under or dark, (0, back - .03, zc + depth * .28), (width * .16, .06, depth * .3), (-.5, 0, 0))
    elif tail == "tuft":
        b.bar(dark, (0, back, zc + depth * .3), (0, back - .1, zc - depth * .25), .05)
        b.blob(dark, (0, back - .11, zc - depth * .3), (.1, .1, .22), 1)
    elif tail == "bushy":
        b.loft(coat, [(back - length * .5, 0, zc - depth * .5, .03, .04), (back - length * .3, 0, zc - depth * .25, .12, .13),
                      (back - length * .08, 0, zc + depth * .12, .08, .09), (back + .05, 0, zc + depth * .25, .06, .07)], 6)
    elif tail == "up":
        b.loft(coat, [(back - .12, 0, zc + depth * 1.05, .03, .05), (back - .13, 0, zc + depth * .75, .06, .08), (back + .04, 0, zc + depth * .3, .05, .06)], 6)
    if pet:                                                              # a dark saddle, and a child's red kerchief
        b.loft(dark, [(-length * .34, 0, zc + depth * .3, width * .5, depth * .3), (-length * .1, 0, zc + depth * .3, width * .8, depth * .5),
                      (length * .16, 0, zc + depth * .32, width * .55, depth * .36)], 8)
        b.loft("quilt", [(front + .0, 0, nz - .09, head[1] * 1.25, head[2] * 1.6), (front + .05, 0, nz - .06, head[1] * 1.2, head[2] * 1.45)], 8)
        b.tri("quilt", [(-.08, front + .06, nz - .12), (.08, front + .06, nz - .12), (0, front + .09, nz - .27)])
    root = b.build()

    hd, (hl, hw, hh) = Part("Head", (0, ny, nz)), head
    hd.loft(mane or coat, [(ny - hl * .12, 0, nz + hh * .02, hw * .7, hh * .8), (ny + hl * .12, 0, nz + hh * .05, hw, hh),
                           (ny + hl * .42, 0, nz - hh * .08, hw * .86, hh * .82), (ny + hl * .78, 0, nz - hh * .3, hw * snout, hh * snout)], 8)
    hd.loft(dark, [(ny + hl * .77, 0, nz - hh * .3, hw * snout, hh * snout), (ny + hl * .95, 0, nz - hh * .36, hw * snout * .85, hh * snout * .8),
                   (ny + hl, 0, nz - hh * .38, hw * snout * .5, hh * snout * .5)], 7)
    for s in (-1, 1):
        hd.box("eye", (s * hw * .47, ny + hl * .3, nz + hh * .14), (hw * .1, hl * .08, hh * .13))
        ew, el = ear
        if pet:                                                          # ears that flop, darker than the coat
            hd.box(dark, (s * hw * .56, ny + hl * .02, nz + hh * .16), (.03, ew * 1.2, el), (0, s * -.22, 0), 1.25)
        else:
            hd.box(coat, (s * (hw * .38 + el * .22), ny - hl * .02, nz + hh * .45 + el * .35), (ew, ew * .45, el), (0, s * .55, 0), .45)
        if horn == "short":
            hd.cone("horn", (s * hw * .62, ny + hl * .1, nz + hh * .45), .05, .035, .18, 6, (0, s * 1.2, 0))
            hd.cone("horn", (s * (hw * .62 + .1), ny + hl * .1, nz + hh * .45 + .12), .035, .005, .22, 6, (0, s * .1, 0))
        elif horn == "prong":
            hd.cone("hoof", (s * hw * .3, ny + hl * .08, nz + hh * .5 + .12), .022, .008, .28, 5, (.15, s * .25, 0))
            hd.cone("hoof", (s * hw * .32, ny + hl * .08 + .05, nz + hh * .5 + .1), .012, .003, .12, 4, (-.8, s * .2, 0))
        elif horn in ("antler", "rack"):
            k = 1.0 if horn == "antler" else 1.9
            p0 = Vector((s * hw * .3, ny + hl * .05, nz + hh * .45))
            p1, p2 = p0 + Vector((s * .12, -.10, .2)) * k, p0 + Vector((s * .2, -.04, .42)) * k
            hd.bar("bone_dark", p0, p1, .03 * k ** .5)
            hd.bar("bone_dark", p1, p2, .024 * k ** .5)
            for q, tip in ((p0.lerp(p1, .4), Vector((s * .02, .14, .1))), (p1, Vector((s * .05, .12, .12))), (p1.lerp(p2, .55), Vector((s * .08, .1, .1)))):
                hd.bar("bone_dark", q, q + tip * k, .018 * k ** .5)
    hd.build(root)
    belly = zc - depth * .3
    for name, sx, y in (("LegFL", -1, front - length * .16), ("LegFR", 1, front - length * .16),
                        ("LegBL", -1, back + length * .13), ("LegBR", 1, back + length * .13)):
        x, rear = sx * width * .3, y < 0
        knee, lean = belly * .55, (-.05 * h if rear else 0)
        l = Part(name, (x, y, belly))
        l.loft(mane if mane and not rear else coat, [(belly + depth * .3, x, y, leg * 1.7, leg * (3.2 if rear else 2.4)), (belly, x, y, leg * 1.5, leg * (2.3 if rear else 1.7)),
                      (knee, x, y + lean, leg * .95, leg * 1.15)], 6, "z")
        l.loft(dark if not paw else coat, [(knee * 1.02, x, y + lean, leg * .95, leg * 1.12), (belly * .22, x, y + lean * .7, leg * .72, leg * .8),
                      (.05 * h, x, y, leg * .85, leg)], 6, "z")
        l.box(dark if paw else "hoof", (x, y + leg * (.35 if paw else .1), .03 * h), (leg * 1.1, leg * (1.9 if paw else 1.3), .06 * h), (0, 0, 0), .85)
        l.build(root)
    return root


def bird():
    """A grouse. The wings are the arms, so the walk cycle can flap them."""
    b = Part("Body")
    b.loft("grouse", [(-.2, 0, .24, .05, .03), (-.12, 0, .2, .15, .13), (0, 0, .19, .2, .19), (.1, 0, .22, .14, .16), (.15, 0, .3, .07, .09),
                      (.17, 0, .35, .07, .07), (.21, 0, .35, .03, .03)], 7, under="grouse_dark")
    for i in (-1, 0, 1):
        b.box("grouse_dark", (i * .04, -.24, .27), (.05, .14, .012), (-.4, 0, i * -.3))
    b.cone("horn", (0, .225, .345), .014, .002, .04, 4, (-math.pi / 2, 0, 0))
    root = b.build()
    for name, s in (("ArmL", -1), ("ArmR", 1)):
        w = Part(name, (s * .09, .02, .24))
        w.box("grouse_dark", (s * .1, -.04, .2), (.03, .24, .13), (0, s * -.2, 0), .7)
        w.build(root)
    for name, s in (("LegL", -1), ("LegR", 1)):
        l = Part(name, (s * .04, 0, .12))
        l.bar("horn", (s * .04, 0, .12), (s * .04, .02, 0), .018)
        l.build(root)
    return root


def hawk():
    b = Part("Body")
    b.loft("hawk", [(-.35, 0, 0, .22, .015), (-.2, 0, 0, .08, .05), (0, 0, 0, .14, .13), (.16, 0, .02, .08, .09), (.24, 0, 0, .02, .02)], 6)
    for s in (-1, 1):
        b.tri("hawk", [(s * .05, .1, .02), (s * .45, .16, .1), (s * .45, -.12, .1), (s * .05, -.12, .02)][::s])
        b.tri("wolf_dark", [(s * .45, .16, .1), (s * .85, .02, .12), (s * .78, -.14, .12), (s * .45, -.12, .1)][::s])
    return b.build()


def rifle():
    p = Part("Rifle")
    p.bar("wood", (0, -.32, -.05), (0, .05, 0), .05)
    p.box("wood", (0, -.36, -.07), (.045, .1, .12), (.15, 0, 0))
    p.bar("wood", (0, .05, 0), (0, .55, .015), .038)
    p.bar("iron", (0, .02, .03), (0, .85, .035), .024)
    p.box("iron", (.02, .02, .045), (.02, .07, .04))
    return p.build()


def human(top, bottom, hat, hair="hair", style="hat", seated=False, dress=False, braces=None, scarf=None, coat=False, apron=False):
    """A settler, standing with the feet at the origin or seated with the hips
    there. Arms, legs and head are parts of their own so the game can move them."""
    z = .02 if seated else .88
    b = Part("Body")
    b.loft(top, [(z, 0, 0, .35, .23), (z + .16, 0, 0, .33, .22), (z + .4, 0, 0, .43, .25),
                 (z + .53, 0, 0, .43, .21), (z + .6, 0, 0, .2, .15)], 8, "z")
    if not dress:
        b.box("boot", (0, 0, z + .03), (.37, .25, .06))
    if braces:
        for s in (-1, 1):
            b.box(braces, (s * .11, .0, z + .3), (.04, .262, .54))
    if dress:
        b.loft("apron", [(z + .535, 0, 0, .32, .215), (z + .585, 0, 0, .24, .18)], 8, "z")   # collar
    if coat:
        b.loft(top, [(z - .42, 0, -.01, .54, .36), (z - .1, 0, 0, .43, .29), (z + .1, 0, 0, .37, .25)], 8, "z")
    b.cone("skin", (0, 0, z + .62), .062, .062, .12, 7)
    if scarf:
        b.loft(scarf, [(z + .53, 0, .01, .27, .25), (z + .62, 0, .01, .22, .22), (z + .74, 0, .025, .235, .25)], 8, "z")
    if seated:
        if dress:
            b.loft(bottom, [(-.1, 0, .09, .4, .24), (.12, 0, .11, .42, .24), (.36, 0, .1, .44, .22), (.52, 0, .04, .42, .16)], 8)
            b.loft(bottom, [(.13, 0, .43, .43, .2), (-.12, 0, .45, .48, .25), (-.34, 0, .45, .53, .3)], 8, "z")
            if apron:                                                    # over the lap and down the front
                b.loft("apron", [(-.02, 0, .1, .27, .25), (.12, 0, .11, .32, .265), (.36, 0, .1, .33, .245), (.5, 0, .05, .31, .19)], 8)
                b.loft("apron", [(.12, 0, .43, .3, .225), (-.12, 0, .45, .33, .285), (-.27, 0, .45, .35, .32)], 8, "z")
        for s in (-1, 1):
            if not dress:
                b.loft(bottom, [(-.09, s * .1, .09, .17, .18), (.2, s * .105, .1, .18, .18), (.47, s * .11, .09, .15, .16)], 7)
                b.loft(bottom, [(.12, s * .11, .43, .15, .15), (-.14, s * .11, .43, .15, .16), (-.32, s * .11, .43, .14, .15)], 7, "z")
            b.box("boot", (s * .11, .43, -.33), (.14, .15, .18))
            b.box("boot", (s * .11, .49, -.45), (.14, .28, .1), (0, 0, 0), .85)
    elif dress:
        b.loft(bottom, [(.08, 0, 0, .66, .6), (.45, 0, 0, .54, .46), (.8, 0, 0, .39, .28), (.93, 0, 0, .35, .235)], 9, "z")
        if apron:
            b.loft("apron", [(.2, 0, .05, .4, .51), (.5, 0, .03, .34, .43), (.92, 0, .015, .27, .235)], 9, "z")
    root = b.build()

    h = Part("Head", (0, 0, z + .64))
    h.loft("skin", [(z + .65, 0, .02, .11, .13), (z + .7, 0, .012, .17, .2), (z + .82, 0, 0, .19, .215),
                    (z + .91, 0, 0, .15, .17)], 8, "z")
    h.box("skin", (0, .118, z + .775), (.035, .04, .055))
    for s in (-1, 1):
        h.box("eye", (s * .045, .102, z + .81), (.022, .014, .028))
    h.loft(hair, [(z + .69, 0, -.045, .17, .15), (z + .8, 0, -.035, .215, .2), (z + .9, 0, -.02, .2, .21),
                  (z + .945, 0, -.01, .12, .13)], 8, "z")
    if style == "hat":
        h.loft(hat, [(z + .885, 0, 0, .46, .5), (z + .9, 0, 0, .5, .54), (z + .912, 0, 0, .46, .5)], 10, "z")
        h.loft(hat, [(z + .9, 0, 0, .25, .28), (z + 1.0, 0, 0, .235, .26), (z + 1.06, 0, 0, .16, .2)], 9, "z")
        h.loft("boot", [(z + .905, 0, 0, .262, .292), (z + .94, 0, 0, .255, .285)], 9, "z")
    elif style == "cap":
        h.loft(hat, [(z + .87, 0, -.01, .24, .26), (z + .93, 0, -.01, .27, .29), (z + .975, 0, -.01, .19, .21)], 9, "z")
        h.box(hat, (0, .15, z + .885), (.18, .13, .02), (-.2, 0, 0))
    else:                                                                # bonnet, or a straw hat over plaits
        if style == "bonnet":
            h.loft(hat, [(-.18, 0, z + .8, .14, .16), (-.13, 0, z + .81, .26, .29), (.03, 0, z + .82, .28, .31),
                         (.06, 0, z + .82, .25, .28)], 9)
            for i in range(7):                                           # stiff brim around the face
                a = math.pi * (-.12 + i / 6 * 1.24)
                h.box(hat, (math.cos(a) * .155, .11, z + .805 + math.sin(a) * .165), (.105, .17, .02), (.2, -(a - math.pi / 2), 0))
            h.box(scarf or "apron", (0, .06, z + .655), (.12, .05, .035))
        else:
            h.loft(hat, [(z + .885, 0, 0, .4, .43), (z + .91, 0, 0, .4, .43)], 10, "z")
            h.loft(hat, [(z + .9, 0, 0, .24, .26), (z + 1.0, 0, 0, .19, .21)], 9, "z")
            h.loft("quilt", [(z + .908, 0, 0, .25, .27), (z + .94, 0, 0, .245, .265)], 9, "z")
            for s in (-1, 1):
                h.loft(hair, [(z + .8, s * .1, -.05, .06, .06), (z + .62, s * .125, .02, .06, .06), (z + .48, s * .125, .08, .035, .035)], 6, "z")
                h.box("quilt", (s * .125, .075, z + .5), (.055, .055, .025))
    h.build(root)

    for name, s in (("ArmL", -1), ("ArmR", 1)):
        a = Part(name, (s * .23, 0, z + .5))
        if seated:
            a.loft(top, [(z + .54, s * .23, 0, .12, .14), (z + .4, s * .26, .01, .125, .14), (z + .22, s * .265, .05, .105, .12)], 7, "z")
            a.loft(top, [(.0, s * .265, z + .235, .1, .1), (.16, s * .24, z + .24, .1, .1), (.3, s * .19, z + .25, .085, .085)], 7)
            a.box("skin", (s * .175, .345, z + .255), (.075, .1, .07), (0, 0, s * .3))
        else:
            a.loft(top, [(z + .54, s * .23, 0, .12, .14), (z + .4, s * .265, 0, .125, .14), (z + .2, s * .285, 0, .11, .12),
                         (z + .04, s * .285, .02, .095, .1)], 7, "z")
            a.box("skin", (s * .285, .025, z - .01), (.075, .09, .11))
        a.build(root)
    if not seated:
        for name, s in (("LegL", -1), ("LegR", 1)):
            l = Part(name, (s * .1, 0, .88))
            l.loft(bottom, [(.92, s * .095, 0, .18, .2), (.6, s * .105, 0, .165, .18), (.24, s * .11, 0, .145, .155)], 7, "z")
            l.box("boot", (s * .11, 0, .19), (.15, .17, .2))
            l.box("boot", (s * .11, .055, .055), (.15, .29, .11), (0, 0, 0), .85)
            l.build(root)
    return root


# --- plants and rocks ------------------------------------------------------

def broadleaf(dark, lit, h, spread):
    p = Part("Tree")
    p.cone("bark", (0, 0, h * .24), .3, .17, h * .5, 6, jitter=.02)
    for i in range(3):
        a = i * 2.1 + .4
        p.cone("bark", (math.cos(a) * .5, math.sin(a) * .5, h * .5), .11, .06, h * .3, 5,
               (-math.sin(a) * .6, math.cos(a) * .6, 0))
    for i in range(6):
        a, r = i / 6 * math.tau, spread * .3
        p.blob(dark, (math.cos(a) * r, math.sin(a) * r, h * random.uniform(.56, .66)),
               (spread * .62, spread * .62, h * .34), 2, .035)
    p.blob(lit, (0, 0, h * .82), (spread * .8, spread * .8, h * .36), 2, .035)
    p.blob(lit, (spread * .22, -spread * .15, h * .74), (spread * .5, spread * .5, h * .3), 2, .035)
    return p.build()


def conifer(dark, lit, h, r, layers, bare):
    p = Part("Tree")
    p.cone("bark", (0, 0, h * .3), .26, .1, h * .6, 6)
    for i in range(layers):
        t = i / layers
        z, rr, d = h * (bare + (1 - bare) * t), r * (1 - t) ** .85 + .12, h * (1 - bare) / layers * 1.75
        p.cone(lit if i % 2 else dark, (0, 0, z + d / 2), rr, rr * .12, d, 9, (random.uniform(-.04, .04), random.uniform(-.04, .04), i), .05)
    return p.build()


def shrub(dark, lit, size, n, berries=0):
    p = Part("Shrub")
    for i in range(n):
        a, r = i / n * math.tau, size * .32
        p.blob(lit if i % 3 == 0 else dark, (math.cos(a) * r, math.sin(a) * r, size * random.uniform(.26, .42)),
               (size * .62, size * .62, size * .6), 1, .06)
    for i in range(berries):
        a, e = random.uniform(0, math.tau), random.uniform(.2, 1.2)
        p.blob("berry", (math.cos(a) * math.cos(e) * size * .6, math.sin(a) * math.cos(e) * size * .6,
                         size * .32 + math.sin(e) * size * .36), (.09, .09, .09), 1)
    return p.build()


def grass():
    p = Part("Grass")
    for i in range(22):
        a, r = random.uniform(0, math.tau), random.uniform(0, .5)
        x, y, h, w = math.cos(a) * r, math.sin(a) * r, random.uniform(.35, .7), .035
        t = random.uniform(0, math.pi)
        dx, dy = math.cos(t) * w, math.sin(t) * w
        p.tri("grass_lit" if i % 3 == 0 else "grass",
              [(x - dx, y - dy, 0), (x + dx, y + dy, 0), (x + math.cos(a) * h * .35, y + math.sin(a) * h * .35, h)])
    return p.build()


def rock(size):
    p = Part("Rock")
    p.blob("rock", (0, 0, size * .3), (size * 1.2, size, size * .8), 1, .09)
    p.blob("rock_lit", (size * .4, size * .25, size * .16), (size * .6, size * .5, size * .45), 1, .09)
    return p.build()


def log():
    p = Part("Log")
    p.cone("bark", (0, 0, .2), .2, .17, 2.4, 7, (0, math.pi / 2, .2), .015)
    p.cone("wood_light", (0, 0, .2), .165, .14, 2.43, 7, (0, math.pi / 2, .2))
    p.cone("bark", (.3, .25, .32), .07, .03, .7, 5, (-.9, .2, 0))
    return p.build()


# --- buildings and landmarks -----------------------------------------------

def building(wall, sign, w=7.0, d=8.0, h=3.6):
    p = Part("Building")
    p.box(wall, (0, 0, h / 2), (w, d, h))
    for i in range(int(d)):
        for s in (-1, 1):
            p.box("wood_dark", (s * (w / 2 + .01), -d / 2 + i + .5, h / 2), (.04, .05, h))
    for s in (-1, 1):
        p.box("roof", (s * w * .26, 0, h + w * .17), (w * .62, d + .7, .16), (0, s * .58, 0))
    p.box(wall, (0, d / 2 - .1, h + .8), (w + .2, .22, 2.0) if sign else (w * .55, .2, 1.4), (0, 0, 0), 1 if sign else .3)
    if sign:
        p.box("trim", (0, d / 2 + .06, h + .85), (w * .72, .08, .9))
        p.box("trim", (0, d / 2, h + 1.86), (w + .5, .4, .14))
    p.box("wood_light", (0, d / 2 + 1.1, .12), (w + .4, 2.2, .24))
    p.box("roof", (0, d / 2 + 1.1, 2.75), (w + .5, 2.4, .12), (-.12, 0, 0))
    for x in (-w / 2, -w / 6, w / 6, w / 2):
        p.box("wood_dark", (x, d / 2 + 2.0, 1.4), (.14, .14, 2.6))
    p.box("wood_dark", (0, d / 2 + .04, 1.25), (1.2, .1, 2.2))
    for x in (-w * .3, w * .3):
        p.box("trim", (x, d / 2 + .03, 1.6), (1.3, .1, 1.3))
        p.box("glass", (x, d / 2 + .07, 1.6), (1.1, .08, 1.1))
    return p.build()


def fort():
    p = Part("Fort")
    n, s = 22, 22.0
    for side in range(4):
        rot = side * math.pi / 2
        for i in range(n):
            u = -s / 2 + (i + .5) * s / n
            if side == 0 and abs(u) < 2.2:
                continue
            x, y = u * math.cos(rot) - s / 2 * math.sin(rot), u * math.sin(rot) + s / 2 * math.cos(rot)
            p.cone("wood" if i % 2 else "wood_dark", (x, y, 1.9), .5, .5, 3.8, 6)
            p.cone("wood_light", (x, y, 4.1), .5, .02, .6, 6)
    for x, y in ((1, 1), (-1, -1)):
        p.box("wood", (x * s / 2, y * s / 2, 2.8), (4, 4, 5.6))
        p.cone("roof", (x * s / 2, y * s / 2, 6.6), 3.5, .1, 2.2, 4, (0, 0, math.pi / 4))
    p.box("wall", (0, -5, 1.7), (12, 5, 3.4))
    p.box("roof", (0, -5, 3.6), (12.6, 5.8, .4))
    p.cone("wood_light", (5, 6, 5.5), .12, .08, 11, 6)
    p.box("scarf", (6.2, 6, 10.2), (2.4, .06, 1.3))
    return p.build()


def chimney_rock():
    """Spire on a cone: about 90 m from base to tip, as it is thought to have stood."""
    p = Part("ChimneyRock")
    p.cone("sandstone", (0, 0, 9), 105, 78, 24, 13, jitter=3)
    p.cone("sandstone_lit", (0, 0, 32), 74, 20, 32, 11, jitter=2.5)
    p.cone("sandstone", (0, 0, 50), 21, 9, 14, 9, jitter=1.2)
    p.cone("sandstone_lit", (0, 0, 72), 7.5, 4.0, 38, 7, jitter=.8)
    return p.build()


def dome_rock():
    p = Part("DomeRock")
    p.blob("rock", (0, 0, 4), (560, 260, 74), 3, .012)
    p.blob("rock_lit", (120, 20, 0), (320, 200, 60), 3, .012)
    return p.build()


# --- places to find off the road --------------------------------------------
# Empties named Spot* are where the game puts something to do; Fire, Smoke and
# Stand* are used the same way.

def torn_canvas(p, pts, color="canvas_shade"):
    p.tri(color, pts)
    p.tri("canvas", [Vector(q) + Vector((0, 0, .012)) for q in pts][::-1])


def wreck():
    """A wagon that got no further."""
    root = Part("Ground")
    root.box("wood", (1.7, -1.5, .06), (.16, 1.4, .05), (0, .04, .7))
    root.box("wood_warm", (-1.9, .9, .05), (.16, 1.1, .05), (0, 0, -.4))
    root.box("wood_dark", (-1.4, 2.3, .1), (.1, 2.6, .1), (.03, 0, .5))
    for at, rot, s in (((1.9, .7, .28), .3, .56), ((2.3, 1.3, .22), 1.0, .42)):
        root.box("wood_light", at, (s, s * .8, s), (0, 0, rot))
        root.box("wood_dark", (at[0], at[1], at[2] + s * .5), (s * 1.06, s * .86, .05), (0, 0, rot))
    root.loft("canvas_shade", [(0, 1.3, 1.7, .5, .5), (.2, 1.3, 1.7, .56, .5), (.36, 1.32, 1.7, .3, .28)], 8, "z")
    root.box("quilt", (-1.7, -.7, .05), (.9, .6, .05), (0, 0, .4))
    r = root.build()
    body = Part("Bed")
    for i in range(6):
        y = -1.36 + i * .52
        if i != 4:
            body.box("log_dark", (0, y, .94), (1.14, .5, .07))
        for sx in (-1, 1):
            for row, col in enumerate(("log_dark", "wood", "log_dark")):
                if (i, row, sx) not in ((4, 2, 1), (5, 2, 1), (5, 1, 1), (0, 2, -1), (3, 2, 1)):
                    body.box(col, (sx * (.585 + row * .018), y, 1.05 + row * .165), (.05, .52, .15), (0, sx * .1, 0))
    for sx in (-1, 1):
        for y in (-1.4, 0, 1.4):
            body.box("wood_dark", (sx * .655, y, 1.16), (.05, .08, .56), (0, sx * .1, 0))
    body.box("wood_dark", (0, 0, .78), (.16, 2.6, .14))
    for y, rr in ((1.15, .52), (-1.15, .64)):
        body.box("wood_dark", (0, y, rr), (1.46, .12, .12))
    for k, y in enumerate((-1.4, -.6, .2)):                              # bare hoops, one snapped
        pts = [Vector((-math.cos(i / 8 * math.pi) * .69, y, 1.45 + math.sin(i / 8 * math.pi) ** .75 * 1.08)) for i in range(9)]
        for a, b in list(zip(pts, pts[1:]))[:8 if k != 1 else 5]:
            body.bar("wood_light", a, b, .04)
    torn_canvas(body, [(-.70, -1.45, 1.4), (-.70, .3, 1.35), (-.55, .1, 1.95), (-.62, -.4, 1.75), (-.42, -.8, 2.3), (-.3, -1.4, 2.42)])
    torn_canvas(body, [(.70, -1.45, 1.4), (.45, -1.4, 2.25), (.5, -1.0, 2.1), (.66, -.7, 1.6)])
    ob = body.build(r)
    ob.rotation_euler, ob.location = (math.radians(-5), math.radians(15), 0), (0, 0, -.12)
    for name, at, rr in (("W1", (-.8, 1.15, .52), .52), ("W2", (-.8, -1.15, .64), .64)):
        w = wheel(name, at, rr).build(ob)
    w = wheel("W3", (0, 0, 0), .52).build(r)
    w.location, w.rotation_euler = (2.0, -.4, .1), (.12, math.pi / 2 - .1, .3)
    trunk = Part("Trunk")
    trunk.box("wood_dark", (-1.55, -.2, .24), (.55, .85, .44))
    trunk.box("quilt_blue", (-1.55, -.2, .49), (.57, .87, .08), (0, 0, 0), .9)
    for y in (-.5, .1):
        trunk.box("iron", (-1.55, y, .26), (.58, .05, .5))
    trunk.build(r)
    empty("SpotA", (-1.75, -.2, .3), r)
    empty("SpotB", (1.9, .9, .3), r)
    return r


def grave():
    p = Part("Grave")
    p.blob("bark", (0, 0, 0), (1.1, 2.3, .5), 2, .02)
    for i in range(16):
        a = i / 16 * math.tau
        p.blob("rock_lit" if i % 3 else "rock", (math.cos(a) * .62, math.sin(a) * 1.22, .05), (.26, .24, .2), 1, .06, (0, 0, i))
    p.box("wood", (0, 1.2, .55), (.1, .06, 1.1), (.05, .04, 0))
    p.box("wood_light", (0, 1.17, .82), (.62, .05, .26), (.05, .06, 0))
    for i, c in enumerate(("petal_red", "petal_gold", "petal_white")):
        p.blob(c, (-.12 + i * .11, .75, .3), (.08, .08, .07), 1)
        p.bar("stem", (-.12 + i * .11, .75, .28), (-.02 + i * .03, .5, .26), .015)
    r = p.build()
    empty("SpotA", (0, .6, .4), r)
    return r


def cabin():
    """One room, with a door you can walk through. The door faces +Y."""
    p, w, d, rr = Part("Walls"), 5.4, 6.2, .15
    for row in range(9):
        z, col = .16 + row * .285, "log_lit" if row % 2 else "log_dark"
        for sy in (-1, 1):
            y, runs = sy * d / 2, [(-w / 2 - .3, w / 2 + .3)]
            if sy > 0 and row < 7:                                       # the doorway
                runs = [(-w / 2 - .3, -.62), (.62, w / 2 + .3)]
            for a, b in runs:
                p.cone(col, ((a + b) / 2, y, z), rr, rr * .93, b - a, 7, (0, math.pi / 2, 0))
        for sx in (-1, 1):
            x, runs = sx * w / 2, [(-d / 2 - .3, d / 2 + .3)]
            if 3 <= row <= 5:                                            # windows
                runs = [(-d / 2 - .3, -.5), (.5, d / 2 + .3)]
            for a, b in runs:
                p.cone(col, (x, (a + b) / 2, z + .14), rr, rr * .93, b - a, 7, (math.pi / 2, 0, 0))
    for sy in (-1, 1):                                                   # gables
        for k in range(5):
            half = (w / 2) * (1 - k / 5.2)
            p.cone("log_dark" if k % 2 else "log_lit", (0, sy * d / 2, 2.76 + k * .28), rr, rr, half * 2, 7, (0, math.pi / 2, 0))
    p.box("wood_dark", (0, 0, .05), (w - .2, d - .2, .1))
    for sx in (-1, 1):
        for i in range(8):                                               # shake roof with a hole in it
            for k in range(3):
                if (sx, i, k) in ((1, 2, 1), (1, 3, 1), (1, 3, 2)):
                    continue
                t0 = (k + .5) / 3
                p.box("roof" if (i + k) % 2 else "wood_dark", (sx * (w / 2 + .35) * (1 - t0), -d / 2 - .15 + i * .93, 2.62 + 1.62 * t0),
                      (1.14, .9, .07), (0, sx * .49, 0))
        p.box("wood_dark", (sx * .66, d / 2, 1.05), (.1, .34, 2.0))
    p.box("wood_dark", (0, d / 2, 2.1), (1.42, .34, .1))
    p.box("wood", (-1.12, d / 2 + .42, 1.04), (1.1, .07, 1.92), (0, 0, .75))      # door, standing open
    p.box("rock", (0, d / 2 + .6, .06), (1.3, .7, .14))
    for i in range(5):                                                   # hearth and chimney
        p.box("rock" if i % 2 else "rock_lit", (0, -d / 2 + .25 - (.2 if i > 2 else 0), .3 + i * .55), (1.7 - i * .2, .8 - i * .05, .58))
    p.box("eye", (0, -d / 2 + .67, .5), (.8, .06, .7))
    for i in range(4):
        p.box("rock_lit" if i % 2 else "rock", (0, -d / 2 - .1, 3.0 + i * .5), (.85, .7, .52))
    p.box("wood", (-1.95, -1.0, .42), (1.0, 2.1, .12))                   # bed
    p.box("quilt", (-1.95, -1.2, .52), (.96, 1.5, .1))
    p.box("canvas", (-1.95, -.2, .55), (.7, .4, .14))
    for y in (-2.0, 0):
        for x in (-2.4, -1.5):
            p.box("wood_dark", (x, y, .28), (.09, .09, .5))
    p.box("wood_light", (1.7, .3, .78), (.9, 1.3, .06))                  # table, stool, shelf
    for x in (1.35, 2.05):
        for y in (-.25, .85):
            p.box("wood_dark", (x, y, .4), (.07, .07, .72))
    p.cone("wood", (.95, .5, .45), .19, .19, .06, 8)
    p.cone("wood_dark", (.95, .5, .23), .05, .08, .4, 5)
    p.box("wood_light", (2.42, -1.6, 1.5), (.3, 1.3, .05))
    for i, c in enumerate(("tin", "quilt_blue", "glass", "tin")):
        p.cone(c, (2.42, -2.05 + i * .3, 1.6), .07, .06, .17, 7)
    p.cone("tin", (1.75, .05, .86), .05, .06, .1, 7)
    p.box("canvas", (1.6, .5, .82), (.24, .32, .02), (0, 0, .3))
    p.box("wood_warm", (1.9, -2.3, .33), (.9, .55, .5))                  # chest
    p.box("iron", (1.9, -2.02, .4), (.12, .03, .16))
    p.box("wood_dark", (1.9, -2.3, .6), (.94, .59, .07))
    r = p.build()
    for n, at in (("SpotA", (1.9, -1.9, .5)), ("SpotB", (1.6, .5, .9)), ("SpotC", (-1.6, -.9, .6)), ("Smoke", (0, -3.2, 5.0)), ("Fire", (0, -2.2, .4))):
        empty(n, at, r)
    return r


def cairn():
    p, z = Part("Cairn"), 0.0
    for i, s in enumerate((1.5, 1.25, 1.0, .8, .6, .42)):
        for k in range(max(1, 5 - i)):
            a = k / max(1, 5 - i) * math.tau + i
            q = s * .32 if i < 4 else 0
            p.blob("rock_lit" if (i + k) % 3 == 0 else "rock", (math.cos(a) * q, math.sin(a) * q, z + s * .17), (s * .62, s * .55, s * .42), 1, .07, (0, 0, a))
        z += s * .3
    p.bar("wood_light", (0, 0, .6), (.08, 0, 3.0), .06)
    p.tri("scarf", [(.08, 0, 2.95), (.9, .1, 2.8), (.75, .06, 2.62), (.95, .1, 2.45), (.07, 0, 2.5)])
    p.tri("scarf", [(.08, .01, 2.95), (.9, .11, 2.8), (.75, .07, 2.62), (.95, .11, 2.45), (.07, .01, 2.5)][::-1])
    r = p.build()
    empty("SpotA", (0, .5, .8), r)
    return r


def spring():
    """A pool that sits on level ground inside its own low bank."""
    p, n = Part("Bank"), 18
    prof = [(8.4, -.25), (7.4, .16), (6.5, .26), (5.9, .04), (5.0, -.3)]
    wob = [1 + .1 * math.sin(i * 1.7) + .06 * math.sin(i * 2.9 + 1) for i in range(n)]
    wob[-1] = (wob[-2] + wob[0]) / 2
    ring = lambda q: [(math.cos(i / n * math.tau) * q[0] * wob[i], math.sin(i / n * math.tau) * q[0] * wob[i], q[1]) for i in range(n)]
    for a, b in zip(prof, prof[1:]):
        ra, rb = ring(a), ring(b)
        for i in range(n):
            j = (i + 1) % n
            p.tri("moss" if a[0] > 6.4 else "bark", [ra[i], ra[j], rb[j], rb[i]])
    for i in range(12):
        a = i / 12 * math.tau + .3
        p.blob("rock" if i % 2 else "rock_lit", (math.cos(a) * 6.5, math.sin(a) * 6.5, .22), (random.uniform(.5, 1.1), random.uniform(.5, .9), .55), 1, .07, (0, 0, i))
    for i in range(46):
        a = random.choice((.9, 2.4, 4.6)) + random.uniform(-.4, .4)
        q, h = random.uniform(5.3, 6.6), random.uniform(.8, 1.7)
        x, y = math.cos(a) * q, math.sin(a) * q
        p.tri("reed_lit" if i % 3 == 0 else "reed", [(x - .03, y, 0), (x + .03, y + .02, 0), (x + random.uniform(-.2, .2), y + random.uniform(-.2, .2), h)])
        if i % 6 == 0:
            p.cone("bark", (x, y, h * .8), .035, .03, .22, 5)
    r = p.build()
    w = Part("Water")
    pts = [(math.cos(i / n * math.tau) * 6.0 * wob[i], math.sin(i / n * math.tau) * 6.0 * wob[i], .1) for i in range(n)]
    for i in range(n):
        j = (i + 1) % n
        w.tri("water", [(0, 0, .1), pts[i], pts[j]])
        if i % 3 == 0:                                                   # broken glints, not wedges
            q = lambda k, f: tuple(c * f for c in pts[k % n][:2]) + (.115,)
            f = .35 + .4 * random.random()
            w.tri("water_lit", [q(i, f), q(j, f + .05), q(j, f + .1), q(i, f + .03)])
    w.build(r)
    empty("SpotA", (6.6, 0, .4), r)
    empty("SpotB", (-4.8, 4.6, .4), r)
    return r


def skull():
    p = Part("Skull")
    p.loft("bone", [(-.22, 0, .2, .2, .2), (-.12, 0, .24, .34, .28), (.08, 0, .2, .28, .24), (.3, 0, .12, .16, .16), (.44, 0, .08, .13, .1)], 8)
    for s in (-1, 1):
        p.box("eye", (s * .13, .06, .23), (.06, .1, .09), (0, 0, s * .2))
        p.cone("bone_dark", (s * .27, -.12, .3), .06, .045, .22, 6, (0, s * 1.25, 0))
        p.cone("bone_dark", (s * .41, -.12, .42), .045, .006, .26, 6, (0, s * .2, 0))
    for i in range(7):                                                   # ribs half in the ground
        for s in (-1, 1):
            p.bar("bone", (.9 + s * .05, -.8 + i * .22, .34), (.9 + s * .34, -.8 + i * .22, .26), .035)
            p.bar("bone", (.9 + s * .34, -.8 + i * .22, .26), (.9 + s * .38, -.78 + i * .22, -.05), .032)
    p.bar("bone_dark", (.9, -.95, .33), (.9, .65, .36), .07)
    r = p.build()
    empty("SpotA", (0, .2, .3), r)
    return r


def register_rock():
    """Soft stone where travellers cut their names."""
    p = Part("Rock")
    p.loft("sandstone", [(-.5, 0, 0, 8.6, 4.6), (1.2, 0, 0, 8.0, 4.0), (2.6, .2, -.1, 7.2, 3.6), (4.0, .3, -.2, 6.0, 2.9), (4.8, .4, -.2, 3.8, 1.8)], 10, "z")
    p.loft("sandstone_lit", [(2.5, .2, -.1, 7.34, 3.74), (3.0, .22, -.12, 7.0, 3.55)], 10, "z")
    p.blob("sandstone", (4.6, 1.2, .3), (2.4, 2.0, 1.7), 1, .06)
    p.blob("sandstone_lit", (-4.4, 1.6, .2), (1.6, 1.5, 1.1), 1, .06)
    p.loft("sandstone_lit", [(.55, 0, 1.56, 2.6, .8), (1.0, 0, 1.52, 3.4, .84), (2.1, 0, 1.42, 3.1, .82), (2.6, .1, 1.3, 1.9, .7)], 9, "z")  # a worn, paler face
    for row in range(5):                                                 # scratches that read as names from afar
        x = -1.15 + random.uniform(-.1, .35)
        while x < 1.0:
            wd = random.uniform(.08, .3)
            p.box("sandstone_dark", (x + wd / 2, 1.86 + row * .015 - abs(x + wd / 2) * .1, 2.1 - row * .28 + random.uniform(-.05, .05)), (wd, .12, random.uniform(.04, .1)), (.1, random.uniform(-.12, .12), 0))
            x += wd + random.uniform(.04, .16)
    r = p.build()
    empty("SpotA", (0, 2.6, .9), r)
    return r


def dead_tree(hive=False):
    p = Part("Tree")
    p.loft("bone_dark" if not hive else "bark", [(-.1, 0, 0, 1.0, 1.0), (.5, 0, 0, .66, .64), (2.2, .05, 0, .5, .5), (3.6, .1, .05, .36, .36), (4.6, .2, .05, .12, .12)], 8, "z")
    for a, z, l, up in ((.4, 2.2, 1.9, .8), (2.4, 2.8, 1.6, .9), (4.2, 3.3, 1.5, 1.0), (5.3, 1.7, 1.0, .5), (1.4, 3.7, 1.0, .9)):
        q0, q1 = Vector((.05, 0, z)), Vector((math.cos(a) * l * .6, math.sin(a) * l * .6, z + up * .5))
        q2 = Vector((math.cos(a + .3) * l, math.sin(a + .3) * l, z + up * 1.3))
        p.bar("bark", q0, q1, .13)
        p.bar("bark", q1, q2, .07)
        p.bar("bark", q1, q1 + Vector((math.cos(a - .8) * .5, math.sin(a - .8) * .5, .35)), .045)
    if hive:
        p.box("eye", (0, .29, 1.5), (.24, .08, .5), (0, 0, 0), .7)
        p.blob("petal_gold", (0, .36, 1.32), (.26, .16, .3), 1, .04)
        p.box("petal_gold", (.03, .35, 1.02), (.08, .06, .4), (0, 0, 0), .4)
    r = p.build()
    empty("SpotA", (0, .7, 1.2), r)
    return r


def campfire():
    p = Part("Ring")
    for i in range(10):
        a = i / 10 * math.tau
        p.blob("rock" if i % 2 else "rock_lit", (math.cos(a) * .55, math.sin(a) * .55, .07), (.28, .24, .22), 1, .05, (0, 0, a))
    p.cone("ash", (0, 0, .02), .5, .42, .06, 10)
    for i in range(5):
        a = i / 5 * math.tau
        p.bar("bark", (math.cos(a) * .42, math.sin(a) * .42, .06), (math.cos(a + .2) * -.05, math.sin(a + .2) * -.05, .38), .085)
    for s in (-1, 1):                                                    # pot on a tripod bar
        p.bar("iron", (s * .75, 0, 0), (s * .62, 0, 1.05), .035)
    p.bar("iron", (-.64, 0, 1.03), (.64, 0, 1.03), .03)
    p.bar("iron", (0, 0, 1.03), (0, 0, .82), .015)
    p.loft("iron", [(.52, 0, 0, .2, .2), (.6, 0, 0, .3, .3), (.74, 0, 0, .32, .32), (.82, 0, 0, .27, .27)], 9, "z")
    r = p.build()
    f = Part("Flame", (0, 0, .08))
    f.cone("ember", (0, 0, .24), .24, .02, .42, 6)
    for i in range(4):
        a = i * 1.6
        f.cone("flame", (math.cos(a) * .12, math.sin(a) * .12, .26), .11, .005, random.uniform(.36, .6), 5, (math.sin(a) * .15, -math.cos(a) * .15, 0))
    f.build(r)
    return r


def log_seat():
    p = Part("Log")
    p.cone("bark", (0, 0, .2), .22, .21, 1.5, 8, (0, math.pi / 2, 0), .01)
    p.cone("wood_light", (0, 0, .2), .185, .175, 1.52, 8, (0, math.pi / 2, 0))
    return p.build()


def tent():
    p, l, w, h = Part("Tent"), 2.9, 1.25, 1.75
    for s in (-1, 1):
        n = 5
        for i in range(n):
            y0, y1 = -l / 2 + i * l / n, -l / 2 + (i + 1) * l / n
            sag = lambda y: h - .1 * math.sin((y + l / 2) / l * math.pi)
            q = [(s * w, y0, .02), (s * w, y1, .02), (0, y1, sag(y1)), (0, y0, sag(y0))]
            p.tri("canvas_lit" if i % 2 else "canvas", q)
            p.tri("canvas_shade", [Vector(v) * .985 for v in q][::-1])
        p.tri("canvas_shade", [(s * w, l / 2, .02), (s * .5, l / 2 + .25, .02), (0, l / 2, h)])
        p.tri("canvas_shade", [(s * w, l / 2, .02), (s * .5, l / 2 + .24, .02), (0, l / 2 - .01, h)][::-1])
        p.tri("canvas_shade", [(s * w, -l / 2, .02), (0, -l / 2, .02), (0, -l / 2, h)])
        p.tri("canvas", [(s * w, -l / 2 - .01, .02), (0, -l / 2 - .01, .02), (0, -l / 2 - .01, h)][::-1])
        for y in (-l / 2, 0, l / 2):
            p.bar("rope", (s * w * .8, y, .4), (s * (w + .7), y, 0), .018)
        p.bar("wood_dark", (0, s * l / 2, 0), (0, s * l / 2, h + .15), .06)
    p.box("quilt_blue", (.5, -.2, .07), (.7, 1.9, .12))
    p.box("quilt", (-.5, -.2, .07), (.7, 1.9, .12))
    return p.build()


# --- small plants -----------------------------------------------------------

def flower(petal, n=5):
    p = Part("Flower")
    for i in range(n):
        a, r, h = random.uniform(0, math.tau), random.uniform(.05, .32), random.uniform(.28, .5)
        x, y = math.cos(a) * r, math.sin(a) * r
        p.tri("stem", [(x - .012, y, 0), (x + .012, y, 0), (x * 1.15, y * 1.15, h)])
        p.cone(petal, (x * 1.15, y * 1.15, h), .02, .07, .06, 5)
    return p.build()


def herb(kind):
    p = Part("Herb")
    if kind == "yarrow":
        for i in range(7):
            a, r, h = i * .9, .06 + i * .03, .42 + (i % 3) * .1
            x, y = math.cos(a) * r, math.sin(a) * r
            p.bar("stem", (x * .4, y * .4, 0), (x, y, h), .018)
            p.cone("petal_white", (x, y, h), .11, .1, .035, 7)
        for i in range(8):
            a = i / 8 * math.tau
            p.tri("moss", [(0, .02, .02), (0, -.02, .02), (math.cos(a) * .3, math.sin(a) * .3, .16)])
    elif kind == "wild_onion":
        for i in range(11):
            a, h = i / 11 * math.tau, .3 + (i % 3) * .06
            p.tri("stem", [(math.cos(a) * .03 - .015, math.sin(a) * .03, 0), (math.cos(a) * .03 + .015, math.sin(a) * .03, 0), (math.cos(a) * .18, math.sin(a) * .18, h)])
        for i in range(3):
            a = i * 2.1
            p.bar("stem", (0, 0, 0), (math.cos(a) * .1, math.sin(a) * .1, .42), .015)
            p.blob("onion", (math.cos(a) * .1, math.sin(a) * .1, .45), (.13, .13, .12), 1, .03)
    elif kind == "mushroom":
        for x, y, s in ((0, 0, 1), (.14, .08, .7), (-.12, .1, .6), (.05, -.14, .5)):
            p.cone("cap_pale", (x, y, .08 * s), .04 * s, .035 * s, .18 * s, 7)
            p.loft("cap", [(.14 * s, x, y, .22 * s, .22 * s), (.19 * s, x, y, .24 * s, .24 * s), (.26 * s, x, y, .12 * s, .12 * s)], 8, "z")
    else:                                                                # prickly pear, for its fruit
        for x, y, z, s, r in ((0, 0, .2, 1, .3), (.17, .02, .42, .8, 1.2), (-.15, .03, .44, .85, -.7), (.05, .12, .5, .7, 2.0), (-.26, -.04, .22, .8, .2)):
            p.blob("cactus", (x, y, z), (.32 * s, .12 * s, .42 * s), 1, .015, (0, 0, r))
        for x, y, z in ((.2, .02, .62), (-.14, .03, .66), (-.22, .05, .62), (.07, .13, .67)):
            p.blob("berry", (x, y, z), (.07, .07, .1), 1)
    return p.build()


def firewood():
    p = Part("Wood")
    for i in range(7):
        a = random.uniform(-.5, .5)
        x, y, z = random.uniform(-.15, .15), random.uniform(-.2, .2), .05 + (i // 3) * .08
        l = random.uniform(.4, .65)
        p.bar("bark" if i % 2 else "log_lit", (x - math.cos(a) * l, y - math.sin(a) * l, z), (x + math.cos(a) * l, y + math.sin(a) * l, z + .03), .07)
    return p.build()


def crate():
    p = Part("Crate")
    p.box("wood_light", (0, 0, .35), (.8, .6, .64))
    for s in (-1, 1):
        p.box("wood_dark", (s * .36, 0, .35), (.1, .66, .7))
    p.box("wood", (0, 0, .7), (.86, .66, .06))
    p.box("canvas", (.55, .35, .22), (.42, .34, .44), (0, 0, .5), .7)
    return p.build()


def milepost():
    p = Part("Milepost")
    p.box("wood", (0, 0, .9), (.16, .16, 1.8))
    p.box("wood_light", (0, .1, 1.5), (1.0, .07, .34))
    return p.build()


ASSETS = {
    "wagon": wagon,
    "ox": lambda: ox("ox_red", "ox_red_dark"),
    "ox_dun": lambda: ox("ox_dun", "ox_dun_dark"),
    "bison": lambda: beast("bison", "bison_mane", 1.55, 2.3, .95, 1.0, (.18, -.15), (.62, .42, .5), leg=.13, horn="short",
                           tail="tuft", hump=.34, mane="bison_mane"),
    "pronghorn": lambda: beast("deer", "bison_mane", .92, 1.15, .36, .46, (.16, .34), (.32, .15, .17), "deer_pale", .05, (.04, .13), "prong"),
    "deer": lambda: beast("mule", "bison_mane", 1.0, 1.25, .36, .46, (.17, .4), (.34, .15, .18), "deer_pale", .052, (.07, .2), "antler"),
    "elk": lambda: beast("elk", "elk_dark", 1.45, 1.8, .52, .66, (.24, .5), (.48, .2, .25), "deer_pale", .075, (.08, .2), "rack", mane=None),
    "wolf": lambda: beast("wolf", "wolf_dark", .78, .95, .27, .33, (.14, .12), (.3, .16, .17), "dog_pale", .045, (.07, .11), None, "bushy", paw=True, snout=.45),
    "bear": lambda: beast("bear", "bear_dark", 1.15, 1.6, .74, .8, (.16, .02), (.46, .34, .34), None, .125, (.1, .09), None, "none", .12, paw=True, snout=.48),
    "rabbit": lambda: beast("rabbit", "grouse_dark", .2, .28, .12, .13, (.02, .06), (.11, .075, .08), "dog_pale", .02, (.028, .12), None, "short", paw=True, snout=.6),
    "dog": lambda: beast("dog", "bear_dark", .5, .7, .24, .28, (.08, .13), (.27, .17, .18), "dog_pale", .045, (.07, .15), None, "up", paw=True, snout=.56, pet=True),
    "grouse": bird, "hawk": hawk, "rifle": rifle,
    "settler": lambda: human("shirt", "trouser", "hat", braces="hat"),
    "bandit": lambda: human("coat", "trouser", "boot", scarf="scarf", coat=True),
    "walker_2": lambda: human("dress", "dress_dark", "canvas", style="bonnet", dress=True, apron=True),
    "walker_3": lambda: human("mustard", "bark", "trouser", style="cap", braces="boot"),
    "walker_4": lambda: human("plum", "plum_dark", "straw", "hair_fair", "straw", dress=True),
    "emigrant_1": lambda: human("moss", "wood_dark", "bark", "hair", braces="boot", scarf="quilt"),
    "emigrant_2": lambda: human("quilt", "bark", "canvas_shade", "hair_fair", "bonnet", dress=True, apron=True),
    "trapper": lambda: human("elk", "elk_dark", "bear", "bone_dark", scarf="bone_dark", coat=True),
    "rider_1": lambda: human("shirt", "trouser", "hat", braces="hat", seated=True),
    "rider_2": lambda: human("dress", "dress_dark", "canvas", style="bonnet", seated=True, dress=True, apron=True),
    "rider_3": lambda: human("mustard", "bark", "trouser", style="cap", seated=True, braces="boot"),
    "rider_4": lambda: human("plum", "plum_dark", "straw", "hair_fair", "straw", True, True),
    "oak": lambda: broadleaf("oak", "oak_lit", 7.5, 6.0),
    "cottonwood": lambda: broadleaf("cotton", "cotton_lit", 11.0, 5.5),
    "pine": lambda: conifer("pine", "pine_lit", 14.0, 2.7, 6, .34),
    "fir": lambda: conifer("fir", "fir_lit", 19.0, 3.3, 9, .12),
    "sagebrush": lambda: shrub("sage", "sage_lit", .95, 6),
    "berry_bush": lambda: shrub("bush", "oak_lit", 1.2, 6, 16),
    "grass": grass, "rock": lambda: rock(1.1), "boulder": lambda: rock(3.2), "log": log,
    "store": lambda: building("wall_red", True), "house": lambda: building("wall", False, 6.0, 7.0, 3.0),
    "fort": fort, "chimney_rock": chimney_rock, "dome_rock": dome_rock,
    "crate": crate, "milepost": milepost,
    "wreck": wreck, "grave": grave, "cabin": cabin, "cairn": cairn, "spring": spring, "skull": skull,
    "register_rock": register_rock, "dead_tree": dead_tree, "bee_tree": lambda: dead_tree(True),
    "campfire": campfire, "log_seat": log_seat, "tent": tent, "firewood": firewood,
    "yarrow": lambda: herb("yarrow"), "wild_onion": lambda: herb("wild_onion"),
    "mushroom": lambda: herb("mushroom"), "prickly_pear": lambda: herb("prickly_pear"),
    "flower_red": lambda: flower("petal_red"), "flower_gold": lambda: flower("petal_gold"),
    "flower_blue": lambda: flower("petal_blue"), "flower_white": lambda: flower("petal_white"),
}


def tree_of(ob):
    return [ob] + [c for ch in ob.children for c in tree_of(ch)]


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    bpy.ops.wm.read_factory_settings(use_empty=True)
    out = ROOT / "assets" / "models"
    out.mkdir(parents=True, exist_ok=True)
    roots = {}
    for n, (name, make) in enumerate(ASSETS.items()):
        random.seed(name)  # each asset is stable whatever order they build in
        roots[name] = root = make()
        for ob in bpy.data.objects:
            ob.select_set(False)
        for ob in tree_of(root):
            ob.select_set(True)
        bpy.ops.export_scene.gltf(filepath=str(out / f"{name}.glb"), use_selection=True,
                                  export_format="GLB", export_yup=True, export_animations=False)
        solid = [ob for ob in tree_of(root) if ob.data]
        tris = sum(len(p.vertices) - 2 for ob in solid for p in ob.data.polygons)
        size = [max((ob.matrix_world @ v.co)[k] for ob in solid for v in ob.data.vertices)
                - min((ob.matrix_world @ v.co)[k] for ob in solid for v in ob.data.vertices) for k in range(3)]
        print(f"ASSET {name:12s} {tris:5d} tris  {size[0]:.1f} x {size[1]:.1f} x {size[2]:.1f} m")
        for ob in tree_of(root):  # unique names in the .blend, clean names in the .glb
            ob.name = f"{name}.{ob.name.split('.')[0]}"
        for ob in tree_of(root):
            ob.hide_render = False
    if "--preview" in args:
        chosen = args[args.index("--only") + 1].split(",") if "--only" in args else list(roots)
        for name, root in roots.items():
            for ob in tree_of(root):
                ob.hide_render = name not in chosen
        preview({name: roots[name] for name in chosen}, args[args.index("--preview") + 1])
    for n, root in enumerate(roots.values()):
        root.scale = (1, 1, 1)
        root.rotation_euler = (0, 0, 0)
        root.location = ((n % 6) * 30, (n // 6) * 30, 0)
    (ROOT / "art_source").mkdir(exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0
    blend = ROOT / "art_source" / "fjord_assets.blend"
    sc = bpy.context.scene
    sc.render.filepath = " " * 1000                                     # overwrite any private path left by --preview
    sc.render.filepath = "//"
    bpy.ops.wm.save_as_mainfile(filepath=str(blend), compress=False)
    # Blender records the full path it saved to. This is a public repository,
    # so blank out whichever home folder it was built in.
    data = blend.read_bytes()
    for path in (str(ROOT), ROOT.as_posix(), str(Path.home()), Path.home().as_posix()):
        data = data.replace(path.encode(), b"_" * len(path.encode()))
    blend.write_bytes(data)


def preview(roots, path):
    sc = bpy.context.scene
    for n, root in enumerate(roots.values()):
        objs = [ob for ob in tree_of(root) if ob.data]
        bpy.context.view_layer.update()
        pts = [ob.matrix_world @ v.co for ob in objs for v in ob.data.vertices]
        big = max(max(p[k] for p in pts) - min(p[k] for p in pts) for k in range(3))
        root.scale = [2.5 / big] * 3
        root.rotation_euler = (0, 0, math.radians(215))
        root.location = ((n % 6) * 3.4, 0, -(n // 6) * 3.2)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    cam.data.type, cam.data.ortho_scale = "ORTHO", 21
    cam.location, cam.rotation_euler = (8.5, -40, -1.0), (math.radians(87), 0, 0)
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sc.collection.objects.link(sun)
    sun.data.energy, sun.rotation_euler = 3.5, (math.radians(55), 0, math.radians(-40))
    w = bpy.data.worlds.new("w")
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (.55, .45, .5, 1)
    sc.world, sc.camera = w, cam
    sc.render.engine = "BLENDER_EEVEE_NEXT"
    sc.view_settings.view_transform = "Standard"
    sc.render.resolution_x, sc.render.resolution_y = 1500, 1000
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    for ob in (cam, sun):
        bpy.data.objects.remove(ob)


main()
