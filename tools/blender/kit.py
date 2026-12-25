"""Small mesh-building helpers for the game's Blender models.

Coordinates are Blender's: X sideways, -Y forward, Z up (glTF export turns this into Godot's
Y-up, +Z-forward). Colours are given as sRGB and stored per face corner, with soft ambient
occlusion baked in so the models read well under the game's flat lighting.
"""
import math
import random

import bpy
import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def V(x, y, z):
    return Vector((x, y, z))


class Tint(tuple):
    """A colour the game swaps per person: it remembers which part it paints (skin, hair, cloth).
    Modelled in mid grey; the game multiplies it by the person's own colour over that grey."""
    BASE = 0.6
    SKIN, HAIR, CLOTH = 1, 2, 3

    def __new__(cls, role, rgb=None):
        self = super().__new__(cls, rgb or (cls.BASE,) * 3)
        self.role = role
        return self


def _like(c, rgb):
    return Tint(c.role, rgb) if isinstance(c, Tint) else rgb


def shade(c, f):
    """Lighter (f > 1) or darker (f < 1) version of a colour."""
    return _like(c, tuple(min(1.0, max(0.0, v * f)) for v in c))


def mix(a, b, t):
    return _like(a, tuple(a[i] * (1 - t) + b[i] * t for i in range(3)))


class Model:
    def __init__(self, seed=1, lo=False):
        self.lo = lo  # The light version for crowds and far off: fewer sides, no tiny parts.
        self.verts = []
        self.faces = []
        self.colors = []  # one colour per face
        self.rng = random.Random(seed)
        self.jitter = 0.018
        self.occluder = []  # per face: does it cast ambient shadow on the others?
        self.keep_small = False  # set True for small things the light version still needs
        self.casts = True  # set False around small details that shouldn't smudge what's under them
        self.reach = 0.22  # how far ambient shadow reaches (buildings want more than people)
        self.shadow = 0.6  # how dark it gets

    # ---- raw parts ----
    def add(self, verts, faces, color, centre=None):
        """Adds a part, turning its faces outward (from `centre` for open shells)."""
        if self.lo and not self.keep_small and max(max(v[i] for v in verts) - min(v[i] for v in verts) for i in range(3)) < 0.075:
            return
        bm = bmesh.new()
        bv = [bm.verts.new(v) for v in verts]
        bm.verts.index_update()
        made = []
        cols = []
        for i, f in enumerate(faces):
            try:
                made.append(bm.faces.new([bv[j] for j in f]))
            except ValueError:
                continue
            cols.append(color[i] if isinstance(color, list) else color)
        bm.normal_update()
        if centre is None:
            bmesh.ops.recalc_face_normals(bm, faces=made)
        else:
            for face in made:
                c = face.calc_center_median()
                if face.normal.dot(c - centre(c)) < 0:
                    face.normal_flip()
        base = len(self.verts)
        bm.verts.index_update()
        self.verts.extend(v.co.copy() for v in bm.verts)
        for face, col in zip(made, cols):
            self.faces.append([base + v.index for v in face.verts])
            j = self.rng.uniform(-self.jitter, self.jitter)
            self.colors.append(shade(col, 1.0 + j))
            self.occluder.append(self.casts)
        bm.free()

    def loft(self, rings, color, cap_start=True, cap_end=True):
        """Skins a stack of rings (equal point counts). `color` is one colour or one per band."""
        if self.lo and len(rings[0]) >= 12:
            rings = [r[::2] for r in rings]
        n = len(rings[0])
        verts = [p for r in rings for p in r]
        faces, cols = [], []
        per_band = isinstance(color, list)
        for i in range(len(rings) - 1):
            for k in range(n):
                k2 = (k + 1) % n
                faces.append([i * n + k, i * n + k2, (i + 1) * n + k2, (i + 1) * n + k])
                cols.append(color[i] if per_band else color)
        if cap_start:
            faces.append([k for k in range(n)][::-1])
            cols.append(shade(color[0] if per_band else color, 0.6))
        if cap_end:
            faces.append([(len(rings) - 1) * n + k for k in range(n)])
            cols.append(color[-1] if per_band else color)
        centre = None
        if not cap_start and not cap_end:
            # An open band can't work out which way is out by itself: face away from its axis.
            mid = sum(verts, Vector((0, 0, 0))) / len(verts)
            centre = lambda p: Vector((mid.x, mid.y, p.z))  # noqa: E731
        self.add(verts, faces, cols, centre=centre)

    def tube(self, path, radii, color, n=8, cap_start=True, cap_end=True, squash=1.0):
        """A tube along a polyline with a radius at each point."""
        if self.lo:
            n = max(4, n // 2)
            if len(path) > 4:
                keep = [0] + list(range(2, len(path) - 1, 2)) + [len(path) - 1]
                path = [path[i] for i in keep]
                radii = [radii[i] for i in keep]
        rings = []
        u_prev = None
        for i, p in enumerate(path):
            d = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
            if u_prev is None:
                ref = V(1, 0, 0) if abs(d.x) < 0.9 else V(0, 1, 0)
                u = (ref - d * ref.dot(d)).normalized()
            else:
                u = (u_prev - d * u_prev.dot(d)).normalized()
            u_prev = u
            w = d.cross(u)
            r = radii[i]
            rings.append([p + u * math.cos(2 * math.pi * k / n) * r + w * math.sin(2 * math.pi * k / n) * r * squash
                          for k in range(n)])
        self.loft(rings, color, cap_start, cap_end)

    def blob(self, c, radii, color, nu=10, nv=7, deform=None, keep=None, lining=False):
        """An ellipsoid. `deform(unit)` moves points, `keep(unit)` cuts it into an open shell."""
        if self.lo:
            nu, nv = max(6, nu // 2), max(4, nv // 2)
        verts, unit = [], []
        for j in range(nv + 1):
            t = math.pi * j / nv
            for i in range(nu):
                a = 2 * math.pi * i / nu
                d = V(math.sin(t) * math.cos(a), math.sin(t) * math.sin(a), math.cos(t))
                s = deform(d) if deform else V(1, 1, 1)
                unit.append(d)
                verts.append(c + V(d.x * radii[0] * s.x, d.y * radii[1] * s.y, d.z * radii[2] * s.z))
        faces = []
        for j in range(nv):
            for i in range(nu):
                i2 = (i + 1) % nu
                a, b, cc, d = j * nu + i, (j + 1) * nu + i, (j + 1) * nu + i2, j * nu + i2
                f = [a, b, cc, d]
                if j == 0:
                    f = [a, b, cc]
                elif j == nv - 1:
                    f = [a, b, d]
                if keep:
                    mid = V(0, 0, 0)
                    for k in f:
                        mid += unit[k]
                    if not keep(mid / len(f)):
                        continue
                faces.append(f)
        # Weld the poles so normals stay smooth.
        for i in range(nu):
            verts[i] = verts[0]
            verts[nv * nu + i] = verts[nv * nu]
        used = sorted({k for f in faces for k in f})
        remap, pts, seen = {}, [], {}
        for k in used:
            key = tuple(round(x, 6) for x in verts[k])
            if key not in seen:
                seen[key] = len(pts)
                pts.append(verts[k])
            remap[k] = seen[key]
        final = [[remap[k] for k in f] for f in faces]
        self.add(pts, final, color, centre=lambda _p: c)
        if lining:
            inner = [c + (q - c) * 0.93 for q in pts]
            self.casts, was = False, self.casts
            self.add(inner, final, shade(color, 0.55), centre=lambda p: c + (p - c) * 2.0)
            self.casts = was

    def cap(self, c, radii, color, hem, nu=28, nv=9, deform=None):
        """Hair, hoods and coifs: a shell from the crown down to a smooth edge. `hem(dx, dy)` gives
        the lowest height (-1..1 on the unit sphere) in each direction round the head."""
        if self.lo:
            nu, nv = 12, 4
        verts = []
        for j in range(nv + 1):
            for i in range(nu):
                a = 2 * math.pi * i / nu
                low = math.acos(max(-1.0, min(1.0, hem(math.cos(a), math.sin(a)))))
                t = low * j / nv
                d = V(math.sin(t) * math.cos(a), math.sin(t) * math.sin(a), math.cos(t))
                k = deform(d) if deform else V(1, 1, 1)
                verts.append(c + V(d.x * radii[0] * k.x, d.y * radii[1] * k.y, d.z * radii[2] * k.z))
        pts = [verts[0]] + verts[nu:]
        faces = [[0, 1 + i, 1 + (i + 1) % nu] for i in range(nu)]
        for j in range(nv - 1):
            a, b = 1 + j * nu, 1 + (j + 1) * nu
            faces += [[a + i, b + i, b + (i + 1) % nu, a + (i + 1) % nu] for i in range(nu)]
        self.add(pts, faces, color, centre=lambda _p: c)
        # A darker inside, so the shell doesn't vanish when seen from below or behind.
        if self.lo:
            return
        was, self.casts = self.casts, False
        self.add([c + (q - c) * 0.94 for q in pts], faces, shade(color, 0.55),
                 centre=lambda p: c + (p - c) * 2.0)
        self.casts = was

    def box(self, c, size, color, rot=None, bevel=0.0):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        for v in bm.verts:
            v.co = V(v.co.x * size[0], v.co.y * size[1], v.co.z * size[2])
        if bevel > 0 and not self.lo:
            bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=1, affect='EDGES', profile=0.5)
        if rot is not None:
            for v in bm.verts:
                v.co = rot @ v.co
        bm.verts.index_update()
        verts = [c + v.co for v in bm.verts]
        faces = [[v.index for v in f.verts] for f in bm.faces]
        bm.free()
        self.add(verts, faces, color)

    # ---- finishing ----
    def occlusion(self, rays=28, reach=0.22, strength=0.6):
        """Per-corner light: how open the space in front of each corner is."""
        bvh = BVHTree.FromPolygons(self.verts, [f for f, c in zip(self.faces, self.occluder) if c])
        golden = math.pi * (3 - math.sqrt(5))
        dirs = []
        for i in range(rays):
            z = 1 - (i + 0.5) / rays
            r = math.sqrt(1 - z * z)
            dirs.append(V(math.cos(golden * i) * r, math.sin(golden * i) * r, z))
        cache = {}
        out = []
        for f in self.faces:
            pts = [self.verts[i] for i in f]
            mid = sum(pts, V(0, 0, 0)) / len(pts)
            n = (pts[1] - pts[0]).cross(pts[2] - pts[0]).normalized()
            quat = V(0, 0, 1).rotation_difference(n)
            light = []
            for p in pts:
                at = p.lerp(mid, 0.12) + n * 0.003
                key = (round(at.x, 3), round(at.y, 3), round(at.z, 3), round(n.x, 1), round(n.y, 1), round(n.z, 1))
                if key not in cache:
                    hit = 0.0
                    for d in dirs:
                        h = bvh.ray_cast(at, quat @ d, reach)
                        if h[0] is not None:
                            hit += 1.0 - 0.5 * h[3] / reach
                    cache[key] = 1.0 - strength * hit / rays
                light.append(cache[key])
            out.append(light)
        return out

    def to_object(self, name, sharp_deg=48):
        light = self.occlusion(rays=14 if self.lo else 28, reach=self.reach, strength=self.shadow)
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.verts, [], self.faces)
        me.update()
        attr = me.color_attributes.new("col", 'BYTE_COLOR', 'CORNER')
        li = 0
        for fi, poly in enumerate(me.polygons):
            col = self.colors[fi]
            for ci in range(poly.loop_total):
                z = self.verts[self.faces[fi][ci]].z
                ground = 0.82 + 0.18 * min(1.0, max(0.0, z / 0.35))
                k = light[fi][ci] * ground
                alpha = 1.0 - 0.25 * getattr(col, "role", 0)
                attr.data[li].color_srgb = (col[0] * k, col[1] * k, col[2] * k, alpha)
                li += 1
        me.color_attributes.active_color = attr
        for poly in me.polygons:
            poly.use_smooth = True
        me.set_sharp_from_angle(angle=math.radians(sharp_deg))
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def export_glb(ob, path):
    for o in bpy.context.scene.objects:
        o.select_set(o == ob)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True,
                              export_vertex_color='ACTIVE', export_active_vertex_color_when_no_material=True,
                              export_materials='EXPORT', export_yup=True, export_apply=True)
