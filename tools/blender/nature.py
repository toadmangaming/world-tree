"""The wild things: pine, fir, oak and boulder, in the same style as the people and buildings.
Sizes match the old code-drawn ones (Decor), so they can stand in their places.

Run: python tools/blender/nature.py [out_dir] [name...]   (default: assets/models/nature)
Each is written in full and as a light version (`_lo`) for far off: there are thousands of them,
so the triangle counts matter more here than anywhere else.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import Model, V, shade, mix, clear_scene, export_glb  # noqa: E402 (imports bpy first)
from buildings import G, face, vary  # noqa: E402

BARK = (0.33, 0.23, 0.16)
MOSS = (0.37, 0.45, 0.22)


def trunk(m, path, radii, n=7):
    m.tube([G(*p) for p in path], radii, BARK, n=max(4, n), cap_start=False)


def roots(m, r, n=5):
    for i in range(n):
        a = 2 * math.pi * i / n + m.rng.uniform(-0.3, 0.3)
        c, s = math.cos(a), math.sin(a)
        m.tube([G(c * r * 0.4, 0.34, s * r * 0.4), G(c * r * 1.3, 0.1, s * r * 1.3), G(c * r * 2.3, -0.04, s * r * 2.3)],
               [r * 0.55, r * 0.34, 0.02], vary(m, BARK, 0.1), n=5, cap_start=False)


# ---- conifers ----------------------------------------------------------------------------------

def bough(m, base_y, a, length, width, droop, colour):
    """One flat spray of needles: a raised spine, two drooping sides and a ragged point."""
    c, s = math.cos(a), math.sin(a)

    def at(along, side, y):
        return (c * along - s * side, base_y + y, s * along + c * side)

    root = at(0.04, 0.0, 0.34)
    mid = at(length * 0.58, 0.0, 0.06 - droop * 0.4)
    tip = at(length, 0.0, -droop + 0.06)
    left = at(length * 0.66, width, -droop * 0.95 - 0.02)
    right = at(length * 0.66, -width, -droop * 0.95 - 0.02)
    lit, dim = shade(colour, 1.1), shade(colour, 0.9)
    for pts, col in (([root, left, mid], dim), ([root, mid, right], lit), ([mid, left, tip], lit),
                     ([mid, tip, right], dim)):
        face(m, pts, col, (c * 0.3, 1.0, s * 0.3))
    under = shade(colour, 0.72)
    face(m, [root, right, left], under, (0, -1, 0))
    face(m, [left, right, tip], under, (0, -1, 0))


def cone(m, base_y, radius, height, colour, sides=7, turn=0.0):
    tip = (0.0, base_y + height, 0.0)
    ring = []
    for i in range(sides):
        a = turn + 2 * math.pi * i / sides
        r = radius * m.rng.uniform(0.84, 1.12)
        ring.append((math.cos(a) * r, base_y + m.rng.uniform(-0.14, 0.08), math.sin(a) * r))
    for i in range(sides):
        p, q = ring[i], ring[(i + 1) % sides]
        face(m, [p, q, tip], vary(m, colour, 0.07), (p[0] + q[0], radius, p[2] + q[2]))
        face(m, [q, p, (0.0, base_y + 0.3, 0.0)], shade(colour, 0.7), (0, -1, 0))


def conifer(m, tall):
    colour = (0.19, 0.38, 0.23) if tall else (0.24, 0.43, 0.22)
    top = 6.1 if tall else 5.3
    trunk(m, [(0, -0.1, 0), (0, 1.6, 0), (0, top - 1.4, 0)], [0.21, 0.14, 0.05], n=6)
    if m.lo:
        tiers = 4 if tall else 3
        for t in range(tiers):
            f = t / tiers
            y = 1.0 + f * (4.6 if tall else 3.6)
            cone(m, y, (1.2 if tall else 1.5) * (1 - f) + 0.55 * f, 1.8 - 0.4 * f, shade(colour, 1 + f * 0.18),
                 sides=6, turn=m.rng.random() * 6)
        return
    roots(m, 0.19, 4)
    tiers = 9 if tall else 7
    for t in range(tiers):
        f = t / (tiers - 1)
        y = 1.05 + f * (top - 2.2)
        reach = (1.2 if tall else 1.55) * (1 - f) + 0.48 * f
        tone = shade(colour, 0.92 + 0.3 * f)
        count = 10 if f < 0.45 else 8 if f < 0.75 else 6
        turn = m.rng.random() * 6
        for i in range(count):
            a = turn + 2 * math.pi * i / count + m.rng.uniform(-0.13, 0.13)
            length = reach * m.rng.uniform(0.82, 1.14)
            bough(m, y + m.rng.uniform(-0.09, 0.09), a, length, length * math.pi / count * 1.25,
                  length * 0.3, vary(m, tone, 0.09))
        # A dark heart so no one sees daylight through the middle.
        cone(m, y - 0.12, reach * 0.52, 0.85, shade(tone, 0.85), sides=6, turn=turn)
    cone(m, top - 1.05, 0.34, 1.05, shade(colour, 1.28), sides=6)


def pine(m):
    conifer(m, False)


def fir(m):
    conifer(m, True)


# ---- the oak -----------------------------------------------------------------------------------

def clump(m, centre, size, colour, level):
    """A lumpy mass of leaves (or stone): an icosphere with its points pushed in and out."""
    t = (1 + 5 ** 0.5) / 2
    verts = [V(*p).normalized() for p in ((-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0), (0, -1, t), (0, 1, t),
             (0, -1, -t), (0, 1, -t), (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1))]
    faces = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2),
             (10, 7, 6), (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11),
             (6, 2, 10), (8, 6, 7), (9, 8, 1)]
    for _ in range(level):
        mids = {}

        def mid(i, j):
            key = (min(i, j), max(i, j))
            if key not in mids:
                mids[key] = len(verts)
                verts.append((verts[i] + verts[j]).normalized())
            return mids[key]

        nxt = []
        for a, b, c in faces:
            ab, bc, ca = mid(a, b), mid(b, c), mid(c, a)
            nxt += [(a, ab, ca), (b, bc, ab), (c, ca, bc), (ab, bc, ca)]
        faces = nxt
    lumpy = 0.2 if level else 0.12
    pts = []
    for d in verts:
        k = 1.0 + m.rng.uniform(-lumpy, lumpy)
        flat = 0.7 if d.y < 0 else 1.0
        pts.append((centre[0] + d.x * size[0] * k, centre[1] + d.y * size[1] * k * flat, centre[2] + d.z * size[2] * k))
    for f in faces:
        p = [pts[i] for i in f]
        out = tuple(sum(q[i] for q in p) / 3 - centre[i] for i in range(3))
        up = out[1] / max(size[1], 0.01)
        face(m, p, vary(m, shade(colour, 0.9 + 0.18 * up), 0.08), out)
    return pts


def oak(m):
    leaf = (0.31, 0.5, 0.2)
    trunk(m, [(0, -0.1, 0), (0.02, 0.5, 0), (0.07, 1.4, 0.03), (0.04, 2.2, 0)], [0.36, 0.25, 0.21, 0.17], n=8)
    limbs = (((0.06, 1.7, 0.02), (0.55, 2.5, 0.2), (1.05, 2.95, 0.4)),
             ((0.05, 1.9, 0), (-0.45, 2.55, -0.3), (-0.95, 3.0, -0.55)),
             ((0.05, 2.1, 0), (0.05, 2.9, -0.05), (0.15, 3.8, -0.1)),
             ((0.05, 1.8, 0.02), (-0.4, 2.3, 0.45), (-0.8, 2.8, 0.85)))
    for limb in limbs[:2 if m.lo else 4]:
        trunk(m, list(limb), [0.13, 0.09, 0.04], n=5)
    crowns = (((0.0, 3.45, 0.0), (1.35, 1.05, 1.35), 1.0), ((1.05, 3.05, 0.45), (0.9, 0.72, 0.9), 1.08),
              ((-1.0, 3.15, -0.55), (0.95, 0.76, 0.95), 0.92), ((0.1, 4.35, -0.15), (0.92, 0.72, 0.92), 1.14),
              ((-0.8, 3.0, 0.85), (0.8, 0.65, 0.8), 1.0), ((0.65, 3.55, -0.9), (0.82, 0.7, 0.82), 0.95))
    if m.lo:
        for centre, size, tone in crowns[:4]:
            clump(m, centre, (size[0] * 1.1, size[1] * 1.08, size[2] * 1.1), shade(leaf, tone), 0)
        return
    roots(m, 0.3, 6)
    for centre, size, tone in crowns:
        clump(m, centre, size, shade(leaf, tone), 1)


# ---- the boulder -------------------------------------------------------------------------------

def stone(m, centre, size, colour, level, cuts):
    """A block of rock: a sphere with flat faces sheared off it, mossy where it looks up."""
    probe = Model(seed=m.rng.randrange(1 << 30))
    pts = clump(probe, (0, 0, 0), (1, 1, 1), colour, level)
    planes = []
    for _ in range(cuts):
        n = V(m.rng.uniform(-1, 1), m.rng.uniform(-0.3, 1), m.rng.uniform(-1, 1)).normalized()
        planes.append((n, m.rng.uniform(0.62, 0.84)))
    moved = {}
    for p in pts:
        q = V(*p)
        for n, d in planes:
            over = q.dot(n) - d
            if over > 0:
                q -= n * over
        moved[p] = (centre[0] + q.x * size[0], centre[1] + q.y * size[1], centre[2] + q.z * size[2])
    for f in probe.faces:
        p = []
        for i in f:
            v = probe.verts[i]  # Blender axes back to the game's.
            key = min(pts, key=lambda g: (V(g[0], -g[2], g[1]) - v).length_squared)
            p.append(moved[key])
        a, b, c = (V(*x) for x in p)
        normal = (b - a).cross(c - a)
        out = tuple(sum(x[i] for x in p) / 3 - centre[i] for i in range(3))
        if normal.length < 1e-9:
            continue
        normal.normalize()
        if normal.dot(V(*out)) < 0:
            normal = -normal
        col = vary(m, colour, 0.08)
        if normal.y > 0.72:
            col = mix(col, MOSS, 0.75 if normal.y > 0.88 else 0.45)
        face(m, p, col, out)


def rock(m):
    grey = (0.52, 0.51, 0.48)
    if m.lo:
        stone(m, (0, 0.1, 0), (0.57, 0.52, 0.52), grey, 0, 3)
        return
    stone(m, (0, 0.12, 0), (0.6, 0.55, 0.52), grey, 1, 7)
    stone(m, (0.55, 0.0, 0.22), (0.22, 0.2, 0.2), shade(grey, 0.92), 0, 3)
    stone(m, (-0.42, -0.02, 0.42), (0.15, 0.14, 0.16), shade(grey, 1.06), 0, 3)


NATURE = {"pine": pine, "fir": fir, "oak": oak, "rock": rock}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    out = os.path.abspath(argv[0]) if argv else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "models", "nature")
    os.makedirs(out, exist_ok=True)
    for name, make in NATURE.items():
        if len(argv) > 1 and name not in argv[1:]:
            continue
        sizes = []
        for lo in (False, True):
            clear_scene()
            random.seed(1)
            m = Model(seed=sum(map(ord, name)), lo=lo)
            m.reach = 0.6
            m.shadow = 0.3
            make(m)
            full = name + ("_lo" if lo else "")
            ob = m.to_object(full, sharp_deg=1)  # Flat facets, like the rest of the land.
            ob.data.calc_loop_triangles()
            sizes.append(len(ob.data.loop_triangles))
            export_glb(ob, os.path.join(out, full + ".glb"))
        print("%-6s %6d triangles, %5d light" % (name, sizes[0], sizes[1]))


if __name__ == "__main__":
    main()
