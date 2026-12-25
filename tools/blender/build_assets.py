"""Build Fjord's low-poly asset kit in Blender and export it for Godot.

  "C:/Program Files/Blender Foundation/Blender 4.5/blender.exe" -b -P tools/blender/build_assets.py

Writes assets/models/*.glb and art_source/fjord_assets.blend.
Add "-- --preview out.png" to also render a contact sheet.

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
    canvas_shade="d9bd93", ox="a5603c", ox_dark="6e3b2a", horn="eadbc0", hoof="2f2627",
    skin="d79a74", shirt="b8483a", trouser="3f4a5e", hat="6b4630", boot="33261f",
    coat="33303a", scarf="c23b2e", bison="4a2f27", bison_mane="2e1e1c", deer="c98750",
    deer_pale="f0d9b5", bark="5a3d30", oak="8d9a3a", oak_lit="b7ab45", cotton="7f9b45",
    cotton_lit="a9b858", pine="2f5a4c", pine_lit="43755a", fir="24473f", fir_lit="356153",
    sage="969a70", sage_lit="b3b083", grass="b9a04c", grass_lit="d8bd62", rock="8c7468",
    rock_lit="ad9180", sandstone="c98d62", sandstone_lit="e0ab7a", berry="b5263a",
    bush="4f7a43", roof="6a3f38", wall="c9a071", wall_red="a4503c", glass="f7c66a",
    trim="ead9b8", rope="cdb07a")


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
        if name == "glass":
            b.inputs["Emission Color"].default_value = hex_linear(C[name])
            b.inputs["Emission Strength"].default_value = 1.5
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


def wagon():
    body = Part("Body")
    body.box("wood", (0, 0, .92), (1.12, 3.3, .1))
    for sx in (-1, 1):
        body.box("wood", (sx * .58, 0, 1.2), (.06, 3.4, .5), (0, sx * .10, 0))
        body.box("wood_light", (sx * .61, 0, 1.47), (.08, 3.46, .06))
        for y in (-1.4, -.5, .5, 1.4):
            body.box("wood_dark", (sx * .63, y, 1.18), (.06, .08, .56), (0, sx * .10, 0))
    for sy in (-1, 1):
        body.box("wood", (0, sy * 1.68, 1.2), (1.2, .06, .5), (-sy * .12, 0, 0))
    body.box("wood_light", (0, 1.25, 1.52), (1.24, .34, .07))            # driver's bench
    body.box("wood_dark", (0, 0, .78), (.16, 2.6, .14))                   # reach
    for y, r in ((1.15, .52), (-1.15, .64)):
        body.box("wood_dark", (0, y, r), (1.46, .12, .12))
        body.box("wood_dark", (0, y, .8), (.9, .16, .16))
    body.box("wood_dark", (0, 3.45, .72), (.1, 4.3, .1))                  # tongue
    for y in (3.3, 5.35):
        body.box("wood_light", (0, y, 1.38), (1.9, .13, .13))             # yokes
        body.box("wood_dark", (0, y, 1.05), (.08, .08, .6))
    body.cone("wood", (.86, -.55, 1.12), .2, .2, .55, 9)                  # water barrel
    body.cone("iron", (.86, -.55, 1.25), .21, .21, .04, 9)
    body.cone("iron", (.86, -.55, .98), .21, .21, .04, 9)
    body.box("wood_light", (0, -1.95, 1.12), (.95, .4, .34))              # tool box
    body.cone("iron", (-.8, -.3, 1.2), .15, .15, .05, 8, (0, math.pi / 2, 0))
    body.cone("glass", (.5, 1.72, 1.62), .06, .05, .14, 6)                # lantern
    root = body.build()

    # Canvas bonnet: ribbed arches, flaring out at both ends.
    cover = Part("Cover")
    ys, seg = [-1.95, -1.5, -.75, 0, .75, 1.15, 1.45], 9
    rings = []
    for k, y in enumerate(ys):
        flare = 1.12 if k in (0, len(ys) - 1) else (1.0 if k % 2 else .965)
        rings.append([Vector((-math.cos(i / seg * math.pi) * .70 * flare, y,
                              1.45 + math.sin(i / seg * math.pi) ** .8 * 1.12 * flare)) for i in range(seg + 1)])
    for col, inset in (("canvas", 1.0), ("canvas_shade", .97)):
        for a, b in zip(rings, rings[1:]):
            for i in range(seg):
                q = [a[i], a[i + 1], b[i + 1], b[i]]
                q = [Vector((v.x * inset, v.y, 1.45 + (v.z - 1.45) * inset)) for v in q]
                cover.tri(col, q if inset == 1.0 else q[::-1])
    bm = cover.bm
    ob = cover.build(root)
    for name, at, r in (("WheelFL", (-.8, 1.15, .52), .52), ("WheelFR", (.8, 1.15, .52), .52),
                        ("WheelRL", (-.8, -1.15, .64), .64), ("WheelRR", (.8, -1.15, .64), .64)):
        wheel(name, at, r).build(root)
    return root


def quadruped(body, dark, h, length, girth, horns=None, mane=None, neck_up=0.0, belly=None):
    """Four-legged animal with separate legs so the game can walk it."""
    b = Part("Body")
    b.blob(body, (0, -length * .18, h), (girth * .95, length * .62, girth * 1.05), 2)
    b.blob(mane or body, (0, length * .16, h * 1.04), (girth * 1.02, length * .56, girth * 1.18), 2)
    if belly:
        b.blob(belly, (0, 0, h - girth * .22), (girth * .8, length * .7, girth * .7), 2)
    hz, hy = h * 1.08 + neck_up, length * .56
    b.box(mane or body, (0, length * .42, (h * 1.06 + hz) / 2), (girth * .46, length * .3, girth * .62 + neck_up * .8),
          (.25 if neck_up else -.1, 0, 0), .8)
    b.box(body if not mane else mane, (0, hy, hz), (girth * .42, length * .2, girth * .48), (-.35, 0, 0), .85)
    b.box(dark, (0, hy + length * .12, hz - girth * .13), (girth * .3, length * .12, girth * .3), (-.35, 0, 0), .85)
    for s in (-1, 1):
        b.box(body, (s * girth * .31, hy - length * .05, hz + girth * .1), (girth * .24, .05, girth * .13), (0, s * .3, 0))
        if horns == "wide":
            b.cone("horn", (s * girth * .38, hy, hz + girth * .27), .035, .02, girth * .42, 5, (0, s * 1.2, 0))
            b.cone("horn", (s * girth * .60, hy + .02, hz + girth * .42), .02, .003, girth * .3, 5, (0, s * .25, 0))
        elif horns == "short":
            b.cone("horn", (s * girth * .27, hy, hz + girth * .27), .035, .004, girth * .26, 5, (0, s * .5, 0))
        elif horns == "prong":
            b.cone("hoof", (s * girth * .14, hy - .03, hz + girth * .42), .02, .004, girth * .5, 4, (.2, s * .25, 0))
    b.box(dark, (0, -length * .5, h * .92), (.05, .06, h * .55), (-.12, 0, 0))
    root = b.build()
    lw = girth * .19
    for name, sx, y in (("LegFL", -1, .27), ("LegFR", 1, .27), ("LegBL", -1, -.36), ("LegBR", 1, -.36)):
        x, y, top = sx * girth * .28, y * length, h * .92
        leg = Part(name, (x, y, top))
        leg.box(body, (x, y, top * .72), (lw * 1.5, lw * 1.9, top * .56), (math.pi, 0, 0), .65)
        leg.box(dark, (x, y, top * .27), (lw * .85, lw * .95, top * .44))
        leg.box("hoof", (x, y + .01, .04), (lw * 1.05, lw * 1.2, .08))
        leg.build(root)
    return root


def person(shirt, trouser, hat, scarf=None, long_coat=False):
    b = Part("Body")
    b.box(shirt, (0, 0, 1.16), (.42, .24, .56), (0, 0, 0), 1.12)
    b.box("boot", (0, 0, .89), (.39, .25, .07))
    if long_coat:
        b.box(shirt, (0, -.02, .72), (.5, .32, .44), (0, 0, 0), .84)
    else:
        for s in (-1, 1):
            b.box(hat, (s * .12, .0, 1.2), (.045, .275, .5))
    b.cone("skin", (0, 0, 1.49), .07, .07, .12, 6)
    b.box("skin", (0, .01, 1.63), (.2, .22, .25), (0, 0, 0), .92)
    b.box("skin", (0, .13, 1.61), (.04, .05, .06))
    if scarf:
        b.box(scarf, (0, .03, 1.56), (.23, .25, .12))
        b.box(scarf, (0, .02, 1.46), (.27, .27, .07))
    b.cone(hat, (0, 0, 1.745), .25, .24, .03, 9)
    b.cone(hat, (0, 0, 1.83), .14, .11, .16, 8)
    root = b.build()
    for name, s in (("ArmL", -1), ("ArmR", 1)):
        a = Part(name, (s * .27, 0, 1.4))
        a.box(shirt, (s * .285, 0, 1.2), (.12, .14, .46), (0, 0, 0), 1.1)
        a.box("skin", (s * .285, 0, .93), (.09, .1, .12))
        a.build(root)
    for name, s in (("LegL", -1), ("LegR", 1)):
        l = Part(name, (s * .11, 0, .88))
        l.box(trouser, (s * .11, 0, .56), (.17, .19, .66), (0, 0, 0), 1.1)
        l.box("boot", (s * .11, .03, .13), (.17, .29, .26), (0, 0, 0), .8)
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
    "ox": lambda: quadruped("ox", "ox_dark", 1.12, 2.1, .78, "wide"),
    "bison": lambda: quadruped("bison", "bison_mane", 1.25, 2.6, 1.05, "short", "bison_mane"),
    "pronghorn": lambda: quadruped("deer", "bison_mane", .82, 1.25, .42, "prong", neck_up=.32, belly="deer_pale"),
    "settler": lambda: person("shirt", "trouser", "hat"),
    "bandit": lambda: person("coat", "trouser", "boot", "scarf", True),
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
        tris = sum(len(p.vertices) - 2 for ob in tree_of(root) for p in ob.data.polygons)
        size = [max((ob.matrix_world @ v.co)[k] for ob in tree_of(root) for v in ob.data.vertices)
                - min((ob.matrix_world @ v.co)[k] for ob in tree_of(root) for v in ob.data.vertices) for k in range(3)]
        print(f"ASSET {name:12s} {tris:5d} tris  {size[0]:.1f} x {size[1]:.1f} x {size[2]:.1f} m")
        for ob in tree_of(root):  # unique names in the .blend, clean names in the .glb
            ob.name = f"{name}.{ob.name.split('.')[0]}"
        for ob in tree_of(root):
            ob.hide_render = False
    if "--preview" in args:
        preview(roots, args[args.index("--preview") + 1])
    for n, root in enumerate(roots.values()):
        root.scale = (1, 1, 1)
        root.rotation_euler = (0, 0, 0)
        root.location = ((n % 6) * 30, (n // 6) * 30, 0)
    (ROOT / "art_source").mkdir(exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0
    blend = ROOT / "art_source" / "fjord_assets.blend"
    sc = bpy.context.scene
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
        objs = tree_of(root)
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
