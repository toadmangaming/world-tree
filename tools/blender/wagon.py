"""The trade wagon's cart: plank bed, canvas tilt on hoops, spoked wheels, shafts up to the ox's
yoke, and a load. The ox is its own model (animals.py) and stands 3.4 m ahead, as before.

Run: python tools/blender/wagon.py [out_dir]   (default: assets/models/wagon)
Written in full and as a light version (`_lo`). Game axes: x sideways, y up, +z the front.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import Model, shade, clear_scene, export_glb  # noqa: E402 (imports bpy first)
from buildings import G, face, block, rod, vary, barrel, IRON  # noqa: E402

WOOD = (0.45, 0.31, 0.19)
PLANK = (0.55, 0.39, 0.23)
CANVAS = (0.88, 0.83, 0.7)


def wheel(m, x, z, r, side):
    """A spoked wheel with an iron tyre, facing along x."""
    n, spokes = (10, 4) if m.lo else (16, 10)
    y = r
    ring = lambda rr, a: (math.sin(a) * rr + y, math.cos(a) * rr + z)  # noqa: E731
    for i in range(n):
        a0, a1 = 2 * math.pi * i / n, 2 * math.pi * (i + 1) / n
        for x0, x1, inner, outer, col in ((-0.05, 0.05, r - 0.11, r - 0.02, vary(m, WOOD, 0.12)),
                                          (-0.062, 0.062, r - 0.025, r, IRON)):
            o0, o1, i0, i1 = ring(outer, a0), ring(outer, a1), ring(inner, a0), ring(inner, a1)
            am = (a0 + a1) / 2
            face(m, [(x + x0, *o0), (x + x1, *o0), (x + x1, *o1), (x + x0, *o1)], col, (0, math.sin(am), math.cos(am)))
            for xx, d in ((x0, -1), (x1, 1)):
                face(m, [(x + xx, *i0), (x + xx, *o0), (x + xx, *o1), (x + xx, *i1)], col, (d, 0, 0))
            if not m.lo and col != IRON:
                face(m, [(x + x0, *i0), (x + x1, *i0), (x + x1, *i1), (x + x0, *i1)], shade(col, 0.8),
                     (0, -math.sin(am), -math.cos(am)))
    for i in range(spokes):
        a = 2 * math.pi * (i + 0.3) / spokes
        end = ring(r - 0.09, a)
        rod(m, (x, y, z), (x, *end), 0.026, WOOD, n=4 if m.lo else 6, r2=0.02)
    rod(m, (x - side * 0.09, y, z), (x + side * 0.14, y, z), 0.085, shade(WOOD, 0.8), n=8 if m.lo else 10, r2=0.06)
    if not m.lo:
        rod(m, (x + side * 0.14, y, z), (x + side * 0.165, y, z), 0.045, IRON, n=8)


def sack(m, x, y, z, r, colour, turn):
    m.tube([G(x, y, z), G(x, y + r * 0.7, z), G(x + turn * 0.05, y + r * 1.5, z), G(x + turn * 0.07, y + r * 1.8, z),
            G(x + turn * 0.09, y + r * 2.1, z)], [r * 0.8, r, r * 0.66, r * 0.2, r * 0.34], colour, n=8)


def tilt(m, z0, z1, floor, w, h):
    """Canvas over hoops, sagging between them, open at both ends, darker inside."""
    hoops = 4
    steps = 1 if m.lo else 4
    arc = 6 if m.lo else 12
    rows = []
    for i in range((hoops - 1) * steps + 1):
        f = i / ((hoops - 1) * steps)
        sag = 0.0 if m.lo else math.sin(math.pi * (i % steps) / steps)
        row = []
        for k in range(arc + 1):
            a = math.pi * k / arc
            c, s = math.cos(a), math.sin(a)
            x = math.copysign(abs(c) ** 0.7, c) * w * (1.0 - 0.035 * sag)
            y = floor + abs(s) ** 0.8 * h * (1.0 - 0.07 * sag)
            row.append((x, y, z0 + (z1 - z0) * f))
        rows.append(row)
    for i in range(len(rows) - 1):
        band = vary(m, CANVAS, 0.04)
        for k in range(arc):
            p = [rows[i][k], rows[i][k + 1], rows[i + 1][k + 1], rows[i + 1][k]]
            mx = sum(q[0] for q in p) / 4
            my = sum(q[1] for q in p) / 4 - floor
            col = shade(vary(m, band, 0.035), 0.82 if k in (0, arc - 1) else 1.0)
            face(m, p, col, (mx, my, 0))
            inner = [(q[0] * 0.975, floor + (q[1] - floor) * 0.975, q[2]) for q in p]
            face(m, inner, shade(col, 0.5), (-mx, -my, 0))
    for i in range(0, len(rows), steps):  # The hoops show at each rib.
        row = rows[i]
        for k in range(arc):
            a = (row[k][0] * 1.015, floor + (row[k][1] - floor) * 1.015, row[k][2])
            b = (row[k + 1][0] * 1.015, floor + (row[k + 1][1] - floor) * 1.015, row[k + 1][2])
            rod(m, a, b, 0.028, shade(CANVAS, 0.68), n=4)


def cart(m):
    # The bed: cross planks on two beams, sides of boards held by stakes.
    for x in (-0.55, 0.55):
        block(m, (x, 0.68, 0.0), (0.12, 0.12, 2.9), shade(WOOD, 0.8))
    boards = 1 if m.lo else 11
    for i in range(boards):
        d = 2.8 / boards
        block(m, (0, 0.78, -1.4 + d * (i + 0.5)), (1.5, 0.08, d * 0.95), vary(m, PLANK, 0.12))
    for x in (-0.74, 0.74):
        for j, y in enumerate((0.93, 1.13)):
            block(m, (x, y if not m.lo else 1.02, 0), (0.07, 0.17 if not m.lo else 0.4, 2.8), vary(m, PLANK, 0.1))
            if m.lo:
                break
        for z in () if m.lo else (-1.36, -0.45, 0.45, 1.36):
            block(m, (x * 1.06, 1.02, z), (0.07, 0.6, 0.09), shade(WOOD, 0.85), bevel=0.012)
            block(m, (x * 1.11, 1.0, z), (0.015, 0.06, 0.05), IRON)
    for z in (-1.4, 1.4):
        for y in (0.93, 1.13):
            block(m, (0, y, z), (1.44, 0.17, 0.06), vary(m, PLANK, 0.1))
    tilt(m, -1.3, 0.85, 1.2, 0.79, 1.05)
    # Axles and wheels: the back pair larger than the front.
    for z, r in ((-0.9, 0.56), (0.95, 0.44)):
        rod(m, (-0.93, r, z), (0.93, r, z), 0.055, shade(WOOD, 0.7), n=6)
        block(m, (0, (r + 0.68) / 2, z), (1.3, max(0.68 - r, 0.06), 0.14), shade(WOOD, 0.75))
        for side in (-1, 1):
            wheel(m, side * 0.86, z, r, side)
    # Shafts either side of the ox, up to the ends of its yoke.
    for s in (-1, 1):
        pts = [(s * 0.5, 0.7, 1.38), (s * 0.58, 0.92, 2.5), (s * 0.57, 1.2, 3.4), (s * 0.45, 1.41, 4.16)]
        m.tube([G(*p) for p in pts], [0.055, 0.05, 0.046, 0.04], WOOD, n=6)
    block(m, (0, 0.71, 1.46), (1.15, 0.08, 0.1), shade(WOOD, 0.85))
    # The driver's bench and footboard.
    block(m, (0, 1.32, 1.2), (1.3, 0.08, 0.34), PLANK, bevel=0.015)
    for x in (-0.55, 0.55):
        block(m, (x, 1.22, 1.2), (0.08, 0.16, 0.26), WOOD)
    block(m, (0, 0.86, 1.56), (1.3, 0.06, 0.3), vary(m, PLANK, 0.1))
    # The load.
    barrel_at(m, 0.34, -0.98, 0.82)
    block(m, (-0.36, 1.04, -1.0), (0.52, 0.44, 0.52), (0.6, 0.45, 0.27), turn=0.12, bevel=0.015)
    sack(m, -0.34, 0.82, -0.38, 0.24, (0.72, 0.6, 0.42), 1)
    sack(m, 0.33, 0.82, -0.36, 0.22, (0.66, 0.55, 0.38), -1)
    sack(m, 0.0, 0.82, 0.3, 0.25, (0.76, 0.66, 0.46), 1)
    block(m, (0.3, 1.0, 0.55), (0.45, 0.36, 0.45), (0.5, 0.36, 0.22), turn=-0.2, bevel=0.015)
    if not m.lo:  # Lantern by the bench, bucket under the tail.
        block(m, (0.82, 1.3, 1.34), (0.13, 0.17, 0.13), (0.95, 0.72, 0.3))
        block(m, (0.82, 1.41, 1.34), (0.17, 0.05, 0.17), IRON)
        rod(m, (0.3, 0.42, -1.5), (0.3, 0.64, -1.5), 0.11, shade(WOOD, 0.9), n=10, r2=0.14)
        rod(m, (0.3, 0.64, -1.5), (0.3, 0.72, -1.42), 0.008, IRON, n=4)


def barrel_at(m, x, z, y):
    """The building barrel, lifted onto the cart bed."""
    start = len(m.verts)
    barrel(m, x, z, 0.24, 0.58, water=False)
    for v in m.verts[start:]:
        v.z += y


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    out = os.path.abspath(argv[0]) if argv else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "models", "wagon")
    os.makedirs(out, exist_ok=True)
    sizes = []
    for lo in (False, True):
        clear_scene()
        m = Model(seed=7, lo=lo)
        m.reach = 0.4
        m.shadow = 0.45
        cart(m)
        full = "cart" + ("_lo" if lo else "")
        ob = m.to_object(full)
        ob.data.calc_loop_triangles()
        sizes.append(len(ob.data.loop_triangles))
        export_glb(ob, os.path.join(out, full + ".glb"))
    print("cart   %6d triangles, %5d light" % (sizes[0], sizes[1]))


if __name__ == "__main__":
    main()
