"""The churchyard (drystone wall, gate, graves and an old yew) and the haystack. Footprints match
VillageBuilder's, so they can stand where the old ones do.

Run: python tools/blender/yard.py [out_dir] [name...]   (default: assets/models/yard)
Each is written in full and as a light version (`_lo`). Game axes: x sideways, y up, +z the front.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import Model, shade, mix, clear_scene, export_glb  # noqa: E402 (imports bpy first)
from buildings import G, face, block, rod, vary, STONE, STONE_DARK, TIMBER, IRON  # noqa: E402
from nature import clump, trunk, roots, MOSS  # noqa: E402

GRASS = (0.36, 0.48, 0.22)
STRAW = (0.7, 0.57, 0.31)
GRAVE = (0.62, 0.61, 0.57)


# ---- the churchyard ----------------------------------------------------------------------------

def drystone(m, a, b, height=0.9, thick=0.5):
    """A wall of fieldstones laid dry in courses from a to b (x, z), capped with stones on edge."""
    dx, dz = b[0] - a[0], b[1] - a[1]
    length = math.hypot(dx, dz)
    turn = math.atan2(-dz, dx)  # block()'s turn that lays its x along the wall.

    def at(u, y):
        return (a[0] + dx * u / length, y, a[1] + dz * u / length)

    if m.lo:
        block(m, at(length / 2, height / 2), (length, height, thick * 0.9), STONE_DARK, turn)
        return
    core = 0.62  # A dark heart, so no daylight shows between the stones.
    block(m, at(length / 2, height * 0.38), (length - 0.1, height * 0.7, thick * core), shade(STONE_DARK, 0.6), turn)
    for course, (y, h) in enumerate(((0.13, 0.27), (0.39, 0.25), (0.62, 0.21))):
        u = 0.0
        while u < length - 0.05:
            s = min(m.rng.uniform(0.34, 0.66), length - u)
            tone = mix(STONE_DARK, STONE, m.rng.random())
            col = vary(m, tone, 0.1)
            if course == 0 and m.rng.random() < 0.18:
                col = mix(col, MOSS, 0.55)
            block(m, at(u + s / 2, y + m.rng.uniform(-0.02, 0.02)),
                  (s * 0.94, h * m.rng.uniform(0.85, 1.05), thick * (1.0 - course * 0.1) * m.rng.uniform(0.9, 1.08)),
                  col, turn + m.rng.uniform(-0.05, 0.05))
            u += s
    u = 0.08
    while u < length - 0.08:  # Coping stones, leaning on one another.
        col = vary(m, STONE, 0.12)
        if m.rng.random() < 0.22:
            col = mix(col, MOSS, 0.6)
        block(m, at(u, height - 0.07 + m.rng.uniform(-0.02, 0.03)), (0.185, m.rng.uniform(0.18, 0.25), thick * 0.82),
              col, turn + m.rng.uniform(-0.06, 0.06), lean=m.rng.uniform(-0.12, 0.12))
        u += 0.19


def slab(m, x, z, w, h, kind, colour, lean, turn):
    """A headstone: round-topped, pointed or shouldered, leaning as the ground has settled."""
    d = 0.11
    if kind == 0:  # Round.
        top = [(w / 2 * math.cos(math.pi * i / 6), h - w / 2 + w / 2 * math.sin(math.pi * i / 6)) for i in range(7)]
    elif kind == 1:  # Pointed.
        top = [(w / 2, h - w * 0.55), (w * 0.25, h - w * 0.18), (0, h), (-w * 0.25, h - w * 0.18), (-w / 2, h - w * 0.55)]
    else:  # Shouldered.
        top = [(w / 2, h - 0.16), (w * 0.3, h - 0.16), (w * 0.24, h - 0.02), (0, h + 0.03), (-w * 0.24, h - 0.02),
               (-w * 0.3, h - 0.16), (-w / 2, h - 0.16)]
    outline = [(w / 2, 0.0)] + top + [(-w / 2, 0.0)]
    ct, st = math.cos(turn), math.sin(turn)

    def put(px, py, pz):
        px += lean * py  # Tip sideways.
        return (x + px * ct + pz * st, py, z - px * st + pz * ct)

    n = len(outline)
    for side in (1, -1):
        face(m, [put(px, py, side * d / 2) for px, py in outline], vary(m, colour, 0.05), (st * side, 0, ct * side))
    for i in range(n - 1):
        (x0, y0), (x1, y1) = outline[i], outline[i + 1]
        nx, ny = y1 - y0, x0 - x1
        if nx * (x0 + x1) / 2 + ny * ((y0 + y1) / 2 - h / 2) < 0:
            nx, ny = -nx, -ny
        col = shade(colour, 1.08) if ny > abs(nx) * 0.5 else shade(colour, 0.86)
        if ny > abs(nx) and m.rng.random() < 0.35:
            col = mix(col, MOSS, 0.6)
        face(m, [put(x0, y0, -d / 2), put(x1, y1, -d / 2), put(x1, y1, d / 2), put(x0, y0, d / 2)], col,
             (nx * ct, ny, -nx * st))
    if not m.lo:  # A cut cross on the face.
        for cw, ch, cy in ((0.05, 0.24, h * 0.6), (0.17, 0.05, h * 0.65)):
            face(m, [put(-cw / 2, cy - ch / 2, d / 2 + 0.004), put(cw / 2, cy - ch / 2, d / 2 + 0.004),
                     put(cw / 2, cy + ch / 2, d / 2 + 0.004), put(-cw / 2, cy + ch / 2, d / 2 + 0.004)],
                 shade(colour, 0.62), (st, 0, ct))


def cross(m, x, z, colour, lean, turn):
    ct, st = math.cos(turn), math.sin(turn)
    wooden = colour == TIMBER
    w, d = (0.09, 0.08) if wooden else (0.14, 0.12)
    h = 1.0 if wooden else 1.15
    block(m, (x + lean * h / 2 * ct, h / 2, z - lean * h / 2 * st), (w, h, d), colour, turn, lean=lean)
    block(m, (x + lean * h * 0.72 * ct, h * 0.72, z - lean * h * 0.72 * st), (w * 4.2, w, d * 1.05), colour, turn, lean=lean)
    if not wooden and not m.lo:
        block(m, (x, 0.07, z), (0.4, 0.14, 0.34), shade(colour, 0.8), turn, bevel=0.03)


def mound(m, x, z, length, turn):
    """A grave's grassy hump, running forward from its stone."""
    ct, st = math.cos(turn), math.sin(turn)

    def put(px, py, pz):
        return (x + px * ct + pz * st, py, z - px * st + pz * ct)

    col = vary(m, mix(GRASS, (0.34, 0.3, 0.2), 0.3), 0.1)
    profile = [(-0.32, 0.0), (-0.2, 0.09), (0.0, 0.13), (0.2, 0.09), (0.32, 0.0)]
    ends = (0.18, length)
    for (x0, y0), (x1, y1) in zip(profile, profile[1:]):
        face(m, [put(x0, y0, ends[0]), put(x1, y1, ends[0]), put(x1, y1, ends[1]), put(x0, y0, ends[1])],
             vary(m, col, 0.05), (ct * (y0 - y1), 1.0, -st * (y0 - y1)))
    for z_at, out in ((ends[0], -1), (ends[1], 1)):
        face(m, [put(px, py, z_at) for px, py in profile], shade(col, 0.9), (st * out, 0.3, ct * out))


def flowers(m, x, z):
    colours = ((0.86, 0.78, 0.3), (0.8, 0.32, 0.3), (0.85, 0.85, 0.88), (0.56, 0.42, 0.75))
    col = colours[m.rng.randrange(len(colours))]
    was, m.keep_small = m.keep_small, True
    for _ in range(7):
        px, pz = x + m.rng.uniform(-0.16, 0.16), z + m.rng.uniform(-0.12, 0.12)
        h = m.rng.uniform(0.2, 0.3)
        rod(m, (px, 0.12, pz), (px, h, pz), 0.008, shade(GRASS, 0.8), n=4)
        m.blob(G(px, h + 0.01, pz), (0.04, 0.04, 0.03), col, nu=5, nv=3)
    m.keep_small = was


def yew(m, x, z):
    """Old, short and wide: a fluted trunk and dark tiers of foliage."""
    bark = (0.34, 0.22, 0.16)
    if not m.lo:
        for i in range(5):
            a = 2 * math.pi * i / 5 + 0.4
            c, s = math.cos(a) * 0.22, math.sin(a) * 0.22
            m.tube([G(x + c * 1.7, -0.02, z + s * 1.7), G(x + c, 0.5, z + s), G(x + c * 0.7, 1.3, z + s * 0.7),
                    G(x + c * 1.2, 2.1, z + s * 1.2)], [0.13, 0.19, 0.16, 0.07], vary(m, bark, 0.12), n=6)
    else:
        rod(m, (x, 0.0, z), (x, 2.0, z), 0.38, bark, n=6)
    green = (0.17, 0.31, 0.18)
    crowns = (((0.0, 2.6, 0.0), (1.75, 1.0, 1.75), 0.95), ((0.9, 2.35, 0.55), (1.05, 0.75, 1.05), 1.05),
              ((-0.95, 2.45, -0.3), (1.1, 0.78, 1.1), 0.9), ((0.05, 3.55, 0.1), (1.3, 0.95, 1.3), 1.1),
              ((-0.35, 2.3, 0.95), (0.9, 0.65, 0.9), 1.0), ((0.35, 4.4, -0.1), (0.8, 0.8, 0.8), 1.2))
    for (cx, cy, cz), size, tone in crowns[::2] if m.lo else crowns:
        if m.lo:
            size = (size[0] * 1.25, size[1] * 1.2, size[2] * 1.25)
        clump(m, (x + cx, cy, z + cz), size, shade(green, tone), 0 if m.lo else 1)


def churchyard(m):
    """Round the church, which stands in the middle (it reaches |z| 3.7, its porch to z 5.5 at x -2.6):
    the gate faces the porch and the graves keep to the strips along the walls."""
    hx, hz, gate, door = 12.5, 6.0, 1.6, -2.6
    for a, b in (((-hx, -hz), (hx, -hz)), ((-hx, -hz), (-hx, hz)), ((hx, -hz), (hx, hz)),
                 ((-hx, hz), (door - gate / 2 - 0.2, hz)), ((door + gate / 2 + 0.2, hz), (hx, hz))):
        drystone(m, a, b)
    # Gate posts, and the gate itself standing open.
    for s in (-1, 1):
        x = door + s * (gate / 2 + 0.16)
        block(m, (x, 0.66, hz), (0.34, 1.32, 0.42), STONE, bevel=0.04)
        block(m, (x, 1.38, hz), (0.46, 0.14, 0.56), shade(STONE, 1.08), bevel=0.04)
    swing = 1.35
    ct, st = math.cos(swing), math.sin(swing)
    hinge = door - gate / 2

    def on_gate(u, y):
        return (hinge + u * ct, y, hz + u * st)

    for y in (0.3, 0.85):
        rod(m, on_gate(0.02, y), on_gate(gate * 0.94, y), 0.035, TIMBER, n=4)
    rod(m, on_gate(0.05, 0.3), on_gate(gate * 0.9, 0.85), 0.03, TIMBER, n=4)
    for i in range(2 if m.lo else 7):
        u = 0.06 + i * (gate * 0.86) / (1 if m.lo else 6)
        rod(m, on_gate(u, 0.12), on_gate(u, 1.0), 0.028, vary(m, TIMBER, 0.12), n=4)
    # Flags from the gate to the porch.
    for z in (hz + 0.25, hz - 0.35):
        for x in (-0.36, 0.36):
            block(m, (door + x, 0.02, z), (0.62, 0.05, 0.56), vary(m, STONE_DARK, 0.12),
                  m.rng.uniform(-0.12, 0.12), bevel=0.015)
    # Graves, all facing the same way: north of the church, south of it, and west of the tower.
    spots = [(-11.2 + i * 1.75, -5.45) for i in range(12)]
    spots += [(x, 4.15) for x in (-10.8, -9.0, -7.2, -5.4, 0.4, 2.2, 4.0, 5.8, 7.6, 9.4, 11.2)]
    spots += [(-11.3, z) for z in (-3.0, -0.7, 1.6)]
    for gx, gz in spots:
        if m.rng.random() < 0.18:
            continue
        x = gx + m.rng.uniform(-0.2, 0.2)
        z = gz + m.rng.uniform(-0.12, 0.12)
        lean = m.rng.uniform(-0.1, 0.1)
        turn = m.rng.uniform(-0.1, 0.1)
        colour = vary(m, mix(GRAVE, STONE_DARK, m.rng.random()), 0.08)
        r = m.rng.random()
        if r < 0.14:
            cross(m, x, z, colour, lean, turn)
        elif r < 0.22:
            cross(m, x, z, TIMBER, lean * 1.5, turn)
        else:
            slab(m, x, z, m.rng.uniform(0.46, 0.66), m.rng.uniform(0.68, 1.02), m.rng.randrange(3), colour, lean, turn)
        mound(m, x, z, m.rng.uniform(1.0, 1.4), turn)
        if m.rng.random() < 0.2 and not m.lo:
            flowers(m, x + m.rng.uniform(-0.1, 0.1), z + 0.3)
    yew(m, 10.6, -4.1)


# ---- the haystack ------------------------------------------------------------------------------

def ring(m, y, r, n, jag, turn):
    pts = []
    for i in range(n):
        a = turn + 2 * math.pi * i / n
        k = r * (1.0 + (m.rng.uniform(-jag, jag) if jag else 0.0))
        pts.append((math.cos(a) * k, y + (m.rng.uniform(-jag, jag) * 0.5 if jag else 0.0), math.sin(a) * k))
    return pts


def band(m, low, high, colour, jitter=0.1):
    for i in range(len(low)):
        j = (i + 1) % len(low)
        p = [low[i], low[j], high[j], high[i]]
        out = (low[i][0] + low[j][0], 0.3, low[i][2] + low[j][2])
        face(m, p, vary(m, colour, jitter), out)


def fringe(m, edge, colour):
    """Straw ends hanging ragged below the edge of a layer."""
    for i in range(len(edge)):
        a, b = edge[i], edge[(i + 1) % len(edge)]
        for k in range(3):
            p = tuple(a[c] + (b[c] - a[c]) * k / 3 for c in range(3))
            q = tuple(a[c] + (b[c] - a[c]) * (k + 1) / 3 for c in range(3))
            tip = [(p[c] + q[c]) / 2 for c in range(3)]
            tip[1] -= m.rng.uniform(0.06, 0.17)
            tip[0] *= 1.015
            tip[2] *= 1.015
            face(m, [p, q, tuple(tip)], vary(m, colour, 0.14), (p[0] + q[0], 0.2, p[2] + q[2]))


def haystack(m):
    n = 9 if m.lo else 22
    if m.lo:
        profile = [(0.0, 0.98), (0.8, 1.14), (1.5, 1.05)]
        rings = [ring(m, y, r, n, 0.0, 0) for y, r in profile]
        for a, b in zip(rings, rings[1:]):
            band(m, a, b, STRAW, 0.06)
        tip = (0.0, 2.5, 0.0)
        for i in range(n):
            p, q = rings[-1][i], rings[-1][(i + 1) % n]
            face(m, [p, q, tip], vary(m, shade(STRAW, 0.92), 0.06), (p[0] + q[0], 0.8, p[2] + q[2]))
        rod(m, (0, 2.3, 0), (0, 2.85, 0), 0.06, TIMBER, n=4)
        return
    # Stones under it, to keep the damp out.
    for i in range(12):
        a = 2 * math.pi * i / 12
        block(m, (math.cos(a) * 0.86, 0.07, math.sin(a) * 0.86), (0.34, 0.15, 0.3), vary(m, STONE_DARK, 0.14), -a, bevel=0.04)
    # The body swells out above its foot, in ragged layers each hanging over the one below.
    layers = [(0.1, 0.98, 0.52, 1.1), (0.48, 1.12, 0.96, 1.17), (0.92, 1.18, 1.42, 1.08)]
    for k, (y0, r0, y1, r1) in enumerate(layers):
        low = ring(m, y0, r0, n, 0.06, k * 0.13)
        high = ring(m, y1, r1, n, 0.03, k * 0.13)
        band(m, low, high, shade(STRAW, 0.9 + 0.05 * k), 0.16)
        fringe(m, low, shade(STRAW, 0.86 + 0.05 * k))
        inner = ring(m, y0 + 0.03, r0 - 0.16, n, 0.0, k * 0.13)
        for i in range(n):  # The cut ends underneath.
            j = (i + 1) % n
            face(m, [inner[i], inner[j], low[j], low[i]], shade(STRAW, 0.6), (0, -1, 0))
    # The thatched cap.
    cap = [(1.3, 1.3), (1.78, 0.92), (2.16, 0.54), (2.45, 0.16)]
    for k, ((y0, r0), (y1, r1)) in enumerate(zip(cap, cap[1:])):
        low = ring(m, y0 - 0.06, r0 + 0.06, n, 0.06, k * 0.2)
        high = ring(m, y1 + 0.04, r1, n, 0.0, k * 0.2)
        band(m, low, high, shade(STRAW, 0.8 + 0.09 * k), 0.16)
        fringe(m, low, shade(STRAW, 0.76 + 0.09 * k))
        inner = ring(m, y0, r0 - 0.2, n, 0.0, k * 0.2)
        for i in range(n):
            j = (i + 1) % n
            face(m, [inner[i], inner[j], low[j], low[i]], shade(STRAW, 0.55), (0, -1, 0))
    top = ring(m, 2.45, 0.2, n, 0.0, 0.4)
    for i in range(n):
        face(m, [top[i], top[(i + 1) % n], (0, 2.62, 0)], vary(m, STRAW, 0.08), (top[i][0], 1, top[i][2]))
    rod(m, (0, 2.5, 0), (0, 2.98, 0), 0.055, TIMBER, n=6, r2=0.035)
    m.tube([G(math.cos(a) * 0.3, 2.34, math.sin(a) * 0.3) for a in [2 * math.pi * i / 12 for i in range(13)]],
           [0.03] * 13, shade(STRAW, 0.55), n=4)  # The rope that ties the cap down.
    # Loose straw round the foot, and a fork left leaning.
    for _ in range(46):
        a, d = m.rng.uniform(0, 2 * math.pi), m.rng.uniform(1.05, 1.65)
        x, z, t = math.cos(a) * d, math.sin(a) * d, m.rng.uniform(0, math.pi)
        dx, dz = math.cos(t) * 0.17, math.sin(t) * 0.17
        face(m, [(x - dx, 0.012, z - dz), (x + dz * 0.12, 0.014, z - dx * 0.12), (x + dx, 0.016, z + dz),
                 (x - dz * 0.12, 0.014, z + dx * 0.12)], vary(m, STRAW, 0.15), (0, 1, 0))
    foot, head = (0.55, 0.02, 1.62), (0.42, 1.5, 1.12)
    rod(m, foot, head, 0.028, (0.55, 0.4, 0.24), n=6)
    for s in (-1, 0, 1):
        rod(m, (head[0] + s * 0.09, head[1], head[2]), (head[0] + s * 0.11, head[1] + 0.27, head[2] - 0.09), 0.013, IRON, n=4)
    rod(m, (head[0] - 0.1, head[1], head[2]), (head[0] + 0.1, head[1], head[2]), 0.018, IRON, n=4)


YARD = {"churchyard": churchyard, "haystack": haystack}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    out = os.path.abspath(argv[0]) if argv else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "models", "yard")
    os.makedirs(out, exist_ok=True)
    for name, make in YARD.items():
        if len(argv) > 1 and name not in argv[1:]:
            continue
        sizes = []
        for lo in (False, True):
            clear_scene()
            m = Model(seed=sum(map(ord, name)), lo=lo)
            m.reach = 0.45
            m.shadow = 0.4
            make(m)
            full = name + ("_lo" if lo else "")
            ob = m.to_object(full, sharp_deg=1 if name == "haystack" else 30)
            ob.data.calc_loop_triangles()
            sizes.append(len(ob.data.loop_triangles))
            export_glb(ob, os.path.join(out, full + ".glb"))
        print("%-10s %6d triangles, %5d light" % (name, sizes[0], sizes[1]))


if __name__ == "__main__":
    main()
