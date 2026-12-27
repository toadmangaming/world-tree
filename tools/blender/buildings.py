"""Village buildings in the same style as the people: thatched longhouse and cot, stone church,
smithy and well. Footprints match VillageBuilder's so they can stand where the old ones do.

Run: python tools/blender/buildings.py [out_dir] [name...]   (default: assets/models/buildings)
Each building is written in full and as a light version (`_lo`) for towns and far off.
The thatch and daub of the houses are Tints, so the game colours each house its own way.
Everything below is written in the game's axes (x sideways, y up, +z the front).
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import Model, Tint, V, shade, mix, clear_scene, export_glb  # noqa: E402 (imports bpy first)

TIMBER = (0.3, 0.21, 0.14)
THATCH = Tint(Tint.HAIR)  # Coloured per house, as is the daub.
STONE = (0.58, 0.55, 0.5)
STONE_DARK = (0.45, 0.43, 0.39)
SLATE = (0.34, 0.36, 0.42)
DOOR = (0.34, 0.23, 0.14)
IRON = (0.17, 0.17, 0.19)
DARK = (0.09, 0.08, 0.09)


def G(x, y, z):
    return V(x, -z, y)


def face(m, pts, colour, out):
    """One flat face looking towards `out` (all in game axes)."""
    o = G(*out).normalized()
    m.add([G(*p) for p in pts], [list(range(len(pts)))], colour, centre=lambda c: c - o)


def block(m, centre, size, colour, turn=0.0, bevel=0.0, lean=0.0):
    """A box; `turn` spins it about the up axis, `lean` rolls it about the front axis."""
    from mathutils import Matrix
    rot = Matrix.Rotation(turn, 3, 'Z') @ Matrix.Rotation(-lean, 3, 'Y')
    m.box(G(*centre), (size[0], size[2], size[1]), colour, rot=rot, bevel=bevel)


def rod(m, a, b, r, colour, n=6, r2=None):
    m.tube([G(*a), G(*b)], [r, r if r2 is None else r2], colour, n=n)


def beam(m, a, b, width, depth, out, colour):
    """A squared timber from a to b lying against a wall that faces `out`."""
    pa, pb, o = G(*a), G(*b), G(*out).normalized()
    side = (pb - pa).normalized().cross(o).normalized() * (width / 2)
    front = o * depth
    if m.lo:
        m.add([pa + side + front, pb + side + front, pb - side + front, pa - side + front], [[0, 1, 2, 3]], colour,
              centre=lambda c: c - o)
        return
    rings = [[p + side, p + side + front, p - side + front, p - side] for p in (pa, pb)]
    m.loft(rings, colour)


def vary(m, colour, f=0.1):
    return shade(colour, 1.0 + m.rng.uniform(-f, f))


# ---- roofs -------------------------------------------------------------------------------------

def thatch_roof(m, cx, cz, ex, ez, y0, rise, ridge, colour, courses=6, step=0.34):
    """A hipped thatch roof laid in overlapping courses with a ragged lower edge."""
    if m.lo:
        courses, step = 3, 1.3
    nx = max(2, int(ex / step))
    nz = max(2, int(ez / step))

    def ring(t, out, drop, ragged):
        hx = ex / 2 + (ridge / 2 - ex / 2) * t + out
        hz = ez / 2 + (0.04 - ez / 2) * t + out
        y = y0 + rise * t ** 0.94 - drop
        pts = []
        for side, count in ((0, nx), (1, nz), (2, nx), (3, nz)):
            for i in range(count):
                s = i / count * 2 - 1
                x, z = ((s * hx, hz), (hx, -s * hz), (-s * hx, -hz), (-hx, s * hz))[side]
                j = m.rng.uniform(-ragged, ragged) if ragged else 0.0
                # The corners are rounded off and the whole surface a little lumpy.
                soft = 1.0 - 0.07 * abs(s) ** 4
                pts.append((cx + x * soft, y + j, cz + z * soft))
        return pts

    n = 2 * (nx + nz)
    tops = []
    for c in range(courses):
        t0, t1 = c / courses, (c + 1) / courses
        low = ring(t0, 0.09, 0.05 if c else 0.0, 0.0 if m.lo else 0.07 if c else 0.05)
        mid = ring(t0 + (t1 - t0) * 0.5, 0.06, 0.0, 0.0 if m.lo else 0.03)
        high = ring(t1, 0.0, 0.0, 0.0 if m.lo else 0.015)
        tone = shade(colour, 0.93 + 0.14 * c / courses)
        for k in range(n):
            k2 = (k + 1) % n
            col = vary(m, tone, 0.09)
            for a, b, f in ((low, high, 1.0),) if m.lo else ((low, mid, 0.92), (mid, high, 1.05)):
                p = [a[k], a[k2], b[k2], b[k]]
                mx = sum(q[0] for q in p) / 4 - cx
                mz = sum(q[2] for q in p) / 4 - cz
                face(m, p, shade(col, f), (mx * 0.5, 1.0, mz))
            if c and not m.lo:  # The cut ends of this course's straw, seen from below.
                under = [tops[k], tops[k2], low[k2], low[k]]
                face(m, under, shade(tone, 0.58), (low[k][0] - cx, -0.4, low[k][2] - cz))
        tops = high
    eave = ring(0.0, 0.09, 0.0, 0.0)
    base = ring(0.0, -0.12, 0.2, 0.05)
    wall = ring(0.0, -0.62, 0.02, 0.0)
    for k in range(n):
        k2 = (k + 1) % n
        out = (eave[k][0] - cx, 0.0, eave[k][2] - cz)
        face(m, [base[k], base[k2], eave[k2], eave[k]], vary(m, shade(colour, 0.72), 0.12), out)
        face(m, [wall[k], wall[k2], base[k2], base[k]], shade(colour, 0.5), (0, -1, 0))
    # A rolled ridge, pinned down with crossed hazel spars.
    top = y0 + rise
    half = ridge / 2 + 0.12
    m.tube([G(cx - half - 0.1, top - 0.08, cz), G(cx - half, top + 0.03, cz), G(cx + half, top + 0.03, cz),
            G(cx + half + 0.1, top - 0.08, cz)], [0.1, 0.19, 0.19, 0.1], shade(colour, 0.8), n=10, squash=1.0)
    count = max(2, int(ridge / 0.45))
    if m.lo:
        return
    for i in range(count + 1):
        x = cx - ridge / 2 + ridge * i / count
        for s in (-1, 1):
            for lean in (-0.2, 0.2):
                rod(m, (x - lean, top + 0.2, cz + s * 0.06), (x + lean, top - 0.14, cz + s * 0.25), 0.017, TIMBER, n=4)


def tiled_slope(m, a, b, c, d, colour, rows, step, lift=0.035):
    """A roof slope (eave a-b, ridge d-c) covered in staggered overlapping slates or shingles."""
    A, B, C, D = (V(*p) for p in (a, b, c, d))
    normal = (B - A).cross(D - A).normalized()
    if normal.y < 0:
        normal = -normal
    length = (B - A).length
    if m.lo:
        rows, step = max(2, rows // 3), length * 2
    cols = max(1, int(length / step))
    under = normal * -0.012
    face(m, [tuple(q + under) for q in (A, B, C, D)] if (C - D).length > 1e-4 else [tuple(q + under) for q in (A, B, C)],
         shade(colour, 0.6), tuple(normal))
    for r in range(rows):
        t0, t1 = r / rows, (r + 1) / rows
        l0, r0 = A.lerp(D, t0), B.lerp(C, t0)
        l1, r1 = A.lerp(D, t1), B.lerp(C, t1)
        shift = 0.5 if r % 2 else 0.0
        edges = [0.0] + [(i + shift) / cols for i in range(cols + 1) if 0.01 < (i + shift) / cols < 0.99] + [1.0]
        tone = shade(colour, 0.92 + 0.16 * r / rows)
        for i in range(len(edges) - 1):
            u0, u1 = edges[i], edges[i + 1]
            up = normal * (lift * m.rng.uniform(0.6, 1.4))
            p = [l0.lerp(r0, u0 + 0.004) + up, l0.lerp(r0, u1 - 0.004) + up, l1.lerp(r1, u1), l1.lerp(r1, u0)]
            col = vary(m, tone, 0.11)
            face(m, [tuple(q) for q in p], col, tuple(normal))
            if m.lo:
                continue
            face(m, [tuple(p[0] - up), tuple(p[1] - up), tuple(p[1]), tuple(p[0])], shade(col, 0.55),
                 tuple((A - D).normalized()))


# ---- walls -------------------------------------------------------------------------------------

def framed_wall(m, a, b, h, daub, out, posts_every=1.35):
    """Wattle and daub in an exposed oak frame, from corner a to corner b."""
    A, B = V(a[0], 0, a[1]), V(b[0], 0, b[1])
    o = (out[0], 0.0, out[1])
    length = (B - A).length
    d = (B - A).normalized()
    if m.lo:
        posts_every = 2.6
    bays = max(1, int(round(length / posts_every)))
    for i in range(bays):  # Each panel of daub weathers its own way.
        p, q = A.lerp(B, i / bays), A.lerp(B, (i + 1) / bays)
        col = vary(m, daub, 0.05)
        # A grid, not one sheet: shade is baked at the corners, and the corners sit in the frame.
        ys = [0.0, 0.25, h - 0.3, h] if m.lo else [0.0, 0.2, 0.55, h - 0.35, h - 0.12, h]
        us = [0.0, 0.12, 0.88, 1.0] if m.lo else [0.0, 0.1, 0.5, 0.9, 1.0]
        for k in range(len(ys) - 1):
            for u0, u1 in zip(us, us[1:]):
                a, b = p.lerp(q, u0), p.lerp(q, u1)
                face(m, [(a.x, ys[k], a.z), (b.x, ys[k], b.z), (b.x, ys[k + 1], b.z), (a.x, ys[k + 1], a.z)],
                     shade(col, 0.88 if ys[k] < 0.5 and not m.lo else 1.0), o)
    for i in range(bays + 1):
        p = A.lerp(B, i / bays)
        beam(m, (p.x, 0.0, p.z), (p.x, h, p.z), 0.17 if i in (0, bays) else 0.12, 0.055, o, vary(m, TIMBER, 0.12))
    for y, w in ((0.3, 0.15), (h - 0.07, 0.15), (h * 0.62, 0.09))[:2 if m.lo else 3]:
        beam(m, (A.x, y, A.z), (B.x, y, B.z), w, 0.04, o, vary(m, TIMBER, 0.1))
    for i in () if m.lo else (0, bays - 1):  # Braces at the ends.
        p, q = A.lerp(B, i / bays), A.lerp(B, (i + 1) / bays)
        lo, hi = (p, q) if i == 0 else (q, p)
        beam(m, (lo.x, h * 0.62, lo.z), (hi.x, h - 0.1, hi.z), 0.1, 0.035, o, TIMBER)


def footing(m, w, d, h=0.3, proud=0.1):
    """A rubble footing of fieldstones round the walls."""
    corners = [(-w / 2, d / 2), (w / 2, d / 2), (w / 2, -d / 2), (-w / 2, -d / 2)]
    if m.lo:
        block(m, (0, h / 2, 0), (w + proud, h, d + proud), STONE_DARK)
        return
    for i in range(4):
        a, b = V(corners[i][0], 0, corners[i][1]), V(corners[(i + 1) % 4][0], 0, corners[(i + 1) % 4][1])
        turn = 0.0 if i % 2 == 0 else math.pi / 2
        x = 0.0
        length = (b - a).length
        while x < length - 0.1:
            s = min(m.rng.uniform(0.28, 0.55), length - x)
            p = a.lerp(b, (x + s / 2) / length)
            ht = m.rng.uniform(h * 0.7, h * 1.2)
            out = 1.0 + proud / max(abs(p.z if i % 2 == 0 else p.x), 0.5) * 0.5
            px, pz = (p.x, p.z * out) if i % 2 == 0 else (p.x * out, p.z)
            block(m, (px, ht / 2, pz), (s * 0.95, ht, 0.2), vary(m, STONE_DARK, 0.14),
                  turn + m.rng.uniform(-0.08, 0.08), bevel=0.05)
            x += s


def plank_door(m, x, z, w, h, colour=DOOR):
    """A door of upright boards on iron straps, in a heavy oak frame, on a wall facing +z."""
    if m.lo:
        face(m, [(x - w / 2, 0, z + 0.06), (x + w / 2, 0, z + 0.06), (x + w / 2, h, z + 0.06), (x - w / 2, h, z + 0.06)],
             colour, (0, 0, 1))
        block(m, (x, h + 0.08, z + 0.07), (w + 0.42, 0.16, 0.17), TIMBER)
        return
    n = max(3, int(w / 0.24))
    for i in range(n):
        bw = w / n
        block(m, (x - w / 2 + bw * (i + 0.5), h / 2, z + 0.03), (bw * 0.93, h, 0.05), vary(m, colour, 0.14))
    for y in (h * 0.22, h * 0.76):
        block(m, (x - w * 0.06, y, z + 0.062), (w * 0.86, 0.06, 0.02), IRON)
    block(m, (x + w * 0.3, h * 0.48, z + 0.075), (0.05, 0.11, 0.04), IRON)
    for s in (-1, 1):
        block(m, (x + s * (w / 2 + 0.07), h / 2, z + 0.05), (0.13, h + 0.04, 0.13), TIMBER, bevel=0.015)
    block(m, (x, h + 0.08, z + 0.07), (w + 0.42, 0.16, 0.17), shade(TIMBER, 1.1), bevel=0.02)
    block(m, (x, 0.05, z + 0.3), (w + 0.2, 0.1, 0.42), STONE, bevel=0.03)


def window(m, x, y, z, w=0.55, h=0.5):
    block(m, (x, y, z + 0.015), (w, h, 0.02), DARK)
    if m.lo:
        block(m, (x + w / 2 + 0.26, y, z + 0.085), (0.31, h + 0.06, 0.035), (0.42, 0.3, 0.18))
        return
    for s in (-1, 1):
        block(m, (x + s * (w / 2 + 0.035), y, z + 0.06), (0.07, h + 0.14, 0.09), TIMBER)
        block(m, (x, y + s * (h / 2 + 0.035), z + 0.06 + 0.012), (w + 0.14, 0.07, 0.1), TIMBER)
    for i in (-1, 1):
        block(m, (x + i * w / 6, y, z + 0.04), (0.03, h, 0.03), shade(TIMBER, 1.2))
    for i in range(3):  # A shutter folded back.
        block(m, (x + w / 2 + 0.15 + i * 0.105, y, z + 0.085), (0.095, h + 0.06, 0.035), vary(m, (0.42, 0.3, 0.18), 0.1))
    block(m, (x + w / 2 + 0.26, y, z + 0.11), (0.33, 0.05, 0.02), TIMBER)


def log_pile(m, x, z, length=1.3):
    """Split logs stacked along the z axis, their pale ends showing."""
    bark, wood = (0.36, 0.25, 0.16), (0.74, 0.58, 0.36)
    for row, count in enumerate((4, 3, 2)):
        for i in range(count):
            lx = x + (i - (count - 1) / 2) * 0.24
            y = 0.13 + row * 0.2
            r = m.rng.uniform(0.1, 0.125)
            jitter = m.rng.uniform(-0.07, 0.07)
            rod(m, (lx, y, z - length / 2 + jitter), (lx, y, z + length / 2 + jitter), r, vary(m, bark, 0.15), n=8)
            for end in () if m.lo else (-1, 1):
                rod(m, (lx, y, z + end * length / 2 + jitter), (lx, y, z + end * (length / 2 + 0.012) + jitter),
                    r * 0.78, vary(m, wood, 0.1), n=8)


def barrel(m, x, z, r=0.3, h=0.75, water=True):
    wood = (0.46, 0.32, 0.18)
    if m.lo:
        rod(m, (x, 0.0, z), (x, h, z), r, wood, n=12)
        return
    n = 12
    for i in range(n):
        a0, a1 = 2 * math.pi * i / n, 2 * math.pi * (i + 0.94) / n
        col = vary(m, wood, 0.13)
        profile = [(0.0, r * 0.86), (h * 0.3, r), (h * 0.7, r), (h, r * 0.88)]
        for (y0, r0), (y1, r1) in zip(profile, profile[1:]):
            face(m, [(x + math.cos(a0) * r0, y0, z + math.sin(a0) * r0), (x + math.cos(a1) * r0, y0, z + math.sin(a1) * r0),
                     (x + math.cos(a1) * r1, y1, z + math.sin(a1) * r1), (x + math.cos(a0) * r1, y1, z + math.sin(a0) * r1)],
                 col, (math.cos(a0), 0, math.sin(a0)))
    for y, rr in ((h * 0.16, r * 0.95), (h * 0.82, r * 0.97)):
        ring = [(x + math.cos(2 * math.pi * i / n) * rr, z + math.sin(2 * math.pi * i / n) * rr) for i in range(n + 1)]
        for (x0, z0), (x1, z1) in zip(ring, ring[1:]):
            rod(m, (x0, y, z0), (x1, y, z1), 0.022, IRON, n=4)
    face(m, [(x + math.cos(2 * math.pi * i / n) * r * 0.85, h * 0.9, z + math.sin(2 * math.pi * i / n) * r * 0.85)
             for i in range(n)], (0.2, 0.3, 0.36) if water else shade(wood, 0.5), (0, 1, 0))


# ---- the buildings -----------------------------------------------------------------------------

def house(m, w, d, h, rise, daub, longhouse):
    for a, b, out in (((-w / 2, d / 2), (w / 2, d / 2), (0, 1)), ((w / 2, d / 2), (w / 2, -d / 2), (1, 0)),
                      ((w / 2, -d / 2), (-w / 2, -d / 2), (0, -1)), ((-w / 2, -d / 2), (-w / 2, d / 2), (-1, 0))):
        framed_wall(m, a, b, h, daub, out)
    footing(m, w, d)
    thatch_roof(m, 0, 0, w + 1.1, d + 1.2, h - 0.12, rise, max(w - d * 0.85, 0.5), THATCH)
    door_x = -w * 0.12 if longhouse else -w * 0.08
    plank_door(m, door_x, d / 2 + 0.04, 0.92, 1.55)
    if longhouse:
        plank_door(m, w * 0.31, d / 2 + 0.04, 1.45, 1.5, shade(DOOR, 1.15))
        window(m, -w * 0.35, 1.05, d / 2 + 0.05)
        log_pile(m, -w / 2 - 0.55, 0.0)
        for bx in (-0.42, 0.42):  # A bench by the door.
            block(m, (-w * 0.35 + bx, 0.16, d / 2 + 0.52), (0.09, 0.32, 0.26), TIMBER)
        block(m, (-w * 0.35, 0.35, d / 2 + 0.52), (1.15, 0.07, 0.32), (0.45, 0.32, 0.2), bevel=0.015)
    else:
        window(m, w * 0.22, 1.05, d / 2 + 0.05)
        barrel(m, w / 2 - 0.1, d / 2 + 0.55)


def longhouse(m):
    house(m, 7.8, 4.5, 1.85, 2.9, Tint(Tint.CLOTH), True)


def cottage(m):
    house(m, 5.0, 3.65, 1.85, 2.35, Tint(Tint.CLOTH), False)


def well(m):
    courses = ((0.36, 9),) if m.lo else ((0.12, 16), (0.36, 16), (0.58, 16))
    for course, (y, n) in enumerate(courses):
        for i in range(n):
            a = 2 * math.pi * (i + 0.5 * (course % 2)) / n
            tall, wide = (0.7, 0.62) if m.lo else (0.23, 0.33)
            block(m, (math.cos(a) * 0.86, y, math.sin(a) * 0.86), (0.2, tall, wide), vary(m, STONE, 0.14),
                  -a, bevel=0.035)
    coping = 9 if m.lo else 12
    for i in range(coping):
        a = 2 * math.pi * (i + 0.25) / coping
        block(m, (math.cos(a) * 0.87, 0.75, math.sin(a) * 0.87), (0.32, 0.11, 0.62 if m.lo else 0.45),
              vary(m, (0.6, 0.57, 0.5), 0.08), -a, bevel=0.03)
    face(m, [(math.cos(2 * math.pi * i / 16) * 0.77, 0.42, math.sin(2 * math.pi * i / 16) * 0.77) for i in range(16)],
         (0.12, 0.2, 0.25), (0, 1, 0))
    for s in (-1, 1):
        block(m, (s * 0.92, 1.05, 0), (0.14, 2.1, 0.14), TIMBER, bevel=0.02)
        beam(m, (s * 0.92, 1.7, 0), (s * 0.55, 2.05, 0), 0.07, 0.04, (0, 0, 1), TIMBER)
    rod(m, (-0.92, 1.5, 0), (0.92, 1.5, 0), 0.07, (0.46, 0.33, 0.2), n=10)  # Windlass.
    for i in () if m.lo else range(9):
        x = -0.16 + i * 0.04
        rod(m, (x - 0.014, 1.5, 0), (x + 0.014, 1.5, 0), 0.093, (0.72, 0.6, 0.4), n=10)  # Coiled rope.
    rod(m, (0.02, 1.5, 0.09), (0.02, 1.05, 0.09), 0.012, (0.72, 0.6, 0.4), n=4)
    rod(m, (1.0, 1.5, 0), (1.13, 1.5, 0), 0.025, IRON)
    rod(m, (1.12, 1.5, 0), (1.12, 1.28, 0.1), 0.025, IRON)
    rod(m, (1.1, 1.28, 0.1), (1.26, 1.28, 0.1), 0.03, TIMBER)
    for i in range(10):  # The bucket.
        a0, a1 = 2 * math.pi * i / 10, 2 * math.pi * (i + 1) / 10
        face(m, [(0.02 + math.cos(a0) * 0.12, 0.82, 0.09 + math.sin(a0) * 0.12),
                 (0.02 + math.cos(a1) * 0.12, 0.82, 0.09 + math.sin(a1) * 0.12),
                 (0.02 + math.cos(a1) * 0.16, 1.05, 0.09 + math.sin(a1) * 0.16),
                 (0.02 + math.cos(a0) * 0.16, 1.05, 0.09 + math.sin(a0) * 0.16)],
             vary(m, (0.46, 0.32, 0.18), 0.15), (math.cos(a0), 0, math.sin(a0)))
    block(m, (0, 2.1, 0), (2.15, 0.12, 0.12), TIMBER)
    for s in (-1, 1):  # A little shingled roof.
        tiled_slope(m, (-1.15, 2.02, s * 0.78), (1.15, 2.02, s * 0.78), (1.15, 2.68, 0), (-1.15, 2.68, 0),
                    (0.5, 0.36, 0.22), 4, 0.24)
        for x in (-1.0, 1.0):
            face(m, [(x, 2.08, s * 0.68), (x, 2.08, 0), (x, 2.62, 0)], (0.4, 0.28, 0.17), (x, 0, 0))
    rod(m, (-1.18, 2.7, 0), (1.18, 2.7, 0), 0.06, TIMBER, n=6)


def smithy(m):
    w, d, h = 5.0, 3.8, 2.2
    daub = (0.62, 0.55, 0.45)
    framed_wall(m, (w / 2, -d / 2), (-w / 2, -d / 2), h, daub, (0, -1))
    framed_wall(m, (-w / 2, -d / 2), (-w / 2, d / 2), h, daub, (-1, 0))
    framed_wall(m, (-w / 2 + 0.14, d / 2), (-w / 2 + 0.14, -d / 2 + 0.14), h, daub, (1, 0))  # Their inner faces.
    framed_wall(m, (-w / 2 + 0.14, -d / 2 + 0.14), (w / 2, -d / 2 + 0.14), h, daub, (0, 1))
    for x in (-w / 2, 0.15, w / 2):
        block(m, (x, h / 2, d / 2), (0.2, h, 0.2), TIMBER, bevel=0.03)
    block(m, (w / 2, h / 2, -d / 2), (0.2, h, 0.2), TIMBER, bevel=0.03)
    block(m, (0, h - 0.05, d / 2), (w + 0.2, 0.18, 0.18), TIMBER, bevel=0.02)
    block(m, (w / 2, h - 0.05, 0), (0.18, 0.18, d + 0.2), TIMBER, bevel=0.02)
    for x in (0.15, w / 2):
        beam(m, (x, h - 0.6, d / 2), (x - 0.5, h - 0.1, d / 2), 0.1, 0.05, (0, 0, 1), TIMBER)
    # A hipped roof of weathered shingles.
    e = (w / 2 + 0.55, d / 2 + 0.55)
    y0, y1, r = h - 0.02, h + 1.65, 1.0
    shingle = (0.46, 0.34, 0.24)
    tiled_slope(m, (-e[0], y0, e[1]), (e[0], y0, e[1]), (r, y1, 0), (-r, y1, 0), shingle, 7, 0.32)
    tiled_slope(m, (e[0], y0, -e[1]), (-e[0], y0, -e[1]), (-r, y1, 0), (r, y1, 0), shingle, 7, 0.32)
    tiled_slope(m, (e[0], y0, e[1]), (e[0], y0, -e[1]), (r, y1, 0), (r, y1, 0), shingle, 7, 0.32)
    tiled_slope(m, (-e[0], y0, -e[1]), (-e[0], y0, e[1]), (-r, y1, 0), (-r, y1, 0), shingle, 7, 0.32)
    face(m, [(-e[0], y0 - 0.01, e[1]), (e[0], y0 - 0.01, e[1]), (e[0], y0 - 0.01, -e[1]), (-e[0], y0 - 0.01, -e[1])],
         (0.24, 0.17, 0.11), (0, -1, 0))
    rod(m, (-r - 0.05, y1 + 0.02, 0), (r + 0.05, y1 + 0.02, 0), 0.09, TIMBER, n=8)
    # Forge: a stone hearth with glowing coals and a chimney through the roof.
    if m.lo:
        block(m, (-1.2, 0.45, -1.0), (1.7, 0.9, 1.28), STONE_DARK)
    for row in () if m.lo else range(4):
        y = 0.12 + row * 0.23
        for i in range(4):
            x = -1.85 + i * 0.42 + (0.1 if row % 2 else 0.0)
            block(m, (x, y, -0.45), (0.4, 0.22, 0.18), vary(m, STONE_DARK, 0.15), bevel=0.03)
            block(m, (x, y, -1.55), (0.4, 0.22, 0.18), vary(m, STONE_DARK, 0.15), bevel=0.03)
        for x in (-1.95, -0.45):
            block(m, (x, y, -1.0), (0.2, 0.22, 0.92), vary(m, STONE_DARK, 0.15), bevel=0.03)
    block(m, (-1.2, 0.9, -1.0), (1.35, 0.12, 0.95), (0.16, 0.14, 0.13))
    if m.lo:
        block(m, (-1.2, 1.0, -1.0), (0.85, 0.08, 0.55), (0.93, 0.34, 0.08))
        block(m, (-1.2, 2.7, -1.3), (0.62, 2.5, 0.62), STONE_DARK)
    for i in () if m.lo else range(26):
        x, z = -1.2 + m.rng.uniform(-0.42, 0.42), -1.0 + m.rng.uniform(-0.28, 0.28)
        hot = m.rng.random()
        colour = (1.0, 0.72, 0.2) if hot > 0.75 else (0.93, 0.34, 0.08) if hot > 0.35 else (0.18, 0.13, 0.12)
        m.blob(G(x, 0.98, z), (0.075, 0.075, 0.05), colour, nu=6, nv=4)
    for row in () if m.lo else range(10):
        y = 1.55 + row * 0.24
        s = max(0.56, 1.1 - row * 0.12)
        for i, (dx, dz, sx, sz) in enumerate(((0, 1, s, 0.16), (0, -1, s, 0.16), (1, 0, 0.16, s - 0.32), (-1, 0, 0.16, s - 0.32))):
            block(m, (-1.2 + dx * (s / 2 - 0.08), y, -1.3 + dz * (s / 2 - 0.08)), (max(sx, 0.16), 0.22, max(sz, 0.16)),
                  vary(m, STONE_DARK, 0.15), bevel=0.025)
    block(m, (-1.2, 3.96, -1.3), (0.72, 0.12, 0.72), STONE, bevel=0.03)
    face(m, [(-1.4, 4.03, -1.1), (-1.0, 4.03, -1.1), (-1.0, 4.03, -1.5), (-1.4, 4.03, -1.5)], DARK, (0, 1, 0))
    # Bellows beside the hearth.
    for y, col in ((0.66, TIMBER), (0.86, (0.45, 0.32, 0.2))):
        face(m, [(-2.3, y, -1.25), (-2.3, y, -0.75), (-1.95, y + 0.02, -0.98), (-1.95, y + 0.02, -1.02)], col, (0, 1, 0))
    face(m, [(-2.3, 0.66, -0.75), (-1.95, 0.68, -0.98), (-1.95, 0.88, -0.98), (-2.3, 0.86, -0.75)], (0.3, 0.2, 0.13), (0, 0, 1))
    # Anvil on its stump.
    m.tube([G(0.8, 0, 0.6), G(0.8, 0.46, 0.6)], [0.27, 0.23], (0.45, 0.32, 0.2), n=10)
    block(m, (0.8, 0.5, 0.6), (0.36, 0.08, 0.26), IRON, bevel=0.02)
    block(m, (0.8, 0.59, 0.6), (0.2, 0.12, 0.14), IRON, bevel=0.02)
    block(m, (0.76, 0.7, 0.6), (0.5, 0.12, 0.2), (0.27, 0.27, 0.3), bevel=0.025)
    m.tube([G(1.0, 0.71, 0.6), G(1.32, 0.72, 0.6)], [0.065, 0.006], (0.27, 0.27, 0.3), n=8)
    rod(m, (0.62, 0.78, 0.5), (0.84, 0.79, 0.76), 0.018, (0.5, 0.36, 0.22))  # A hammer left on it.
    block(m, (0.6, 0.8, 0.48), (0.14, 0.08, 0.09), IRON, 0.8)
    barrel(m, 1.85, -0.9, 0.33, 0.68)
    # Tools on the back wall and iron stock leaning by the post.
    rod(m, (0.2, 1.65, -d / 2 + 0.1), (1.9, 1.65, -d / 2 + 0.1), 0.035, TIMBER)
    for i in () if m.lo else range(5):
        x = 0.35 + i * 0.35
        rod(m, (x, 1.64, -d / 2 + 0.14), (x + 0.02, 1.1 + 0.08 * (i % 2), -d / 2 + 0.14), 0.016, IRON, n=4)
        if i % 2 == 0:
            block(m, (x, 1.14, -d / 2 + 0.15), (0.16, 0.07, 0.06), IRON)
        else:
            rod(m, (x + 0.07, 1.64, -d / 2 + 0.14), (x + 0.02, 1.18, -d / 2 + 0.14), 0.014, IRON, n=4)
    for i in () if m.lo else range(5):
        rod(m, (2.25 + i * 0.05, 0.0, 1.55 - i * 0.03), (2.47, 1.3 + i * 0.08, 1.75 - i * 0.02), 0.018, IRON, n=4)
    log_pile(m, w / 2 + 0.6, -0.3, 1.1)


# ---- the church --------------------------------------------------------------------------------

def masonry(m, a, b, y0, y1, out, clip=None, course=0.36, length=0.72, colour=STONE):
    """Coursed stonework on a wall from a to b (x, z); `clip(y)` gives the (start, end) kept, 0..1."""
    A, B = V(a[0], 0, a[1]), V(b[0], 0, b[1])
    o = (out[0], 0.0, out[1])
    total = (B - A).length
    if m.lo:
        course, length = course * 3.2, length * 3.5
    back = V(out[0], 0, out[1]) * -0.012
    rows = max(1, int(round((y1 - y0) / course)))
    rh = (y1 - y0) / rows
    for r in range(rows):
        lo, hi = y0 + r * rh, y0 + (r + 1) * rh
        s, e = clip(lo) if clip else (0.0, 1.0)
        s1, e1 = clip(hi) if clip else (0.0, 1.0)
        if e - s <= 0.01:
            continue
        pa, pb, pc, pd = A.lerp(B, s) + back, A.lerp(B, e) + back, A.lerp(B, e1) + back, A.lerp(B, s1) + back
        if not m.lo:  # Mortar.
            face(m, [(pa.x, lo, pa.z), (pb.x, lo, pb.z), (pc.x, hi, pc.z), (pd.x, hi, pd.z)], shade(colour, 0.72), o)
        u = s * total
        first = True
        while u < e * total - 0.02:
            ln = length * m.rng.uniform(0.7, 1.35) * (0.55 if first and r % 2 else 1.0)
            first = False
            v = min(u + ln, e * total)
            if e * total - v < 0.2:
                v = e * total
            tu0, tu1 = u / total, v / total
            top0 = max(tu0, s1)
            top1 = min(tu1, e1)
            gap = 0.0 if m.lo else 0.008
            p, q = A.lerp(B, tu0 + gap / total), A.lerp(B, tu1 - gap / total)
            p1, q1 = A.lerp(B, top0 + gap / total), A.lerp(B, max(top1 - gap / total, top0))
            face(m, [(p.x, lo + gap * 1.75, p.z), (q.x, lo + gap * 1.75, q.z), (q1.x, hi - gap * 1.75, q1.z),
                     (p1.x, hi - gap * 1.75, p1.z)],
                 vary(m, colour, 0.11), o)
            u = v


def stone_box(m, cx, cz, w, d, y0, y1, colour=STONE):
    for a, b, out in (((cx - w / 2, cz + d / 2), (cx + w / 2, cz + d / 2), (0, 1)),
                      ((cx + w / 2, cz + d / 2), (cx + w / 2, cz - d / 2), (1, 0)),
                      ((cx + w / 2, cz - d / 2), (cx - w / 2, cz - d / 2), (0, -1)),
                      ((cx - w / 2, cz - d / 2), (cx - w / 2, cz + d / 2), (-1, 0))):
        masonry(m, a, b, y0, y1, out, colour=colour)


def gable_roof(m, x0, x1, half, y0, rise, rows=11, gables=(True, True), overhang=0.3):
    """A slate roof with its ridge along x, over walls of half-depth `half`."""
    eave_z = half + 0.4
    eave_y = y0 - 0.4 * rise / half
    for s in (1, -1):
        a, b = (x0 - overhang, eave_y, s * eave_z), (x1 + overhang, eave_y, s * eave_z)
        c, d = (x1 + overhang, y0 + rise, 0.0), (x0 - overhang, y0 + rise, 0.0)
        tiled_slope(m, a, b, c, d, SLATE, rows, 0.42)
        face(m, [(p[0], p[1] - 0.05, p[2]) for p in (a, b, c, d)], (0.3, 0.22, 0.15), (0, -1, -s * 0.5))
        for x in (x0 - overhang, x1 + overhang):  # Barge boards.
            beam(m, (x, eave_y - 0.03, s * eave_z), (x, y0 + rise - 0.03, 0), 0.14, 0.06, (1 if x > x0 else -1, 0, 0), TIMBER)
    rod(m, (x0 - overhang, y0 + rise + 0.05, 0), (x1 + overhang, y0 + rise + 0.05, 0), 0.11, STONE_DARK, n=8)
    for x, on, out in ((x0, gables[0], -1), (x1, gables[1], 1)):
        if on:
            a, b = (x, half * out), (x, -half * out)
            masonry(m, a, b, y0, y0 + rise - 0.1, (out, 0),
                    clip=lambda y: (max(0.0, (y - y0) / rise) / 2, 1.0 - max(0.0, (y - y0) / rise) / 2))


def arch(w, h, spring, n=5):
    """Outline of a pointed arch w wide and h tall whose curves start at `spring`."""
    pts = [(-w / 2, 0.0), (w / 2, 0.0)]
    for i in range(n + 1):
        t = i / n
        pts.append((w / 2 * math.cos(t * math.pi / 2), spring + (h - spring) * math.sin(t * math.pi / 2) ** 0.9))
    for i in range(1, n + 1):
        t = 1 - i / n
        pts.append((-w / 2 * math.cos(t * math.pi / 2), spring + (h - spring) * math.sin(t * math.pi / 2) ** 0.9))
    return pts


def lancet(m, centre, facing, w, h, glass=(0.14, 0.2, 0.34), door=False):
    """A pointed window (or door) in a dressed-stone surround, on a wall facing `facing` (x, z)."""
    cx, cy, cz = centre
    out = V(facing[0], 0, facing[1])
    side = V(facing[1], 0, -facing[0])

    def at(u, v, depth):
        p = V(cx, cy + v, cz) + side * u + out * depth
        return (p.x, p.y, p.z)

    inner = arch(w, h, h * 0.66, 2 if m.lo else 5)
    face(m, [at(u, v, 0.02) for u, v in inner], glass, (facing[0], 0, facing[1]))
    outline = inner[1:] + [inner[0]]
    for (u0, v0), (u1, v1) in zip(outline, outline[1:]):
        beam(m, at(u0, v0, 0.0), at(u1, v1, 0.0), 0.15, 0.11, (facing[0], 0, facing[1]), vary(m, (0.7, 0.66, 0.58), 0.07))
    beam(m, at(-w / 2 - 0.14, -0.05, 0), at(w / 2 + 0.14, -0.05, 0), 0.13, 0.17, (facing[0], 0, facing[1]), (0.66, 0.62, 0.54))
    if m.lo:
        return
    if door:
        for i in range(1, 6):
            u = -w / 2 + w * i / 6
            beam(m, at(u, 0.02, 0.02), at(u, h * (0.68 + 0.22 * (1 - abs(u) / (w / 2))), 0.02), 0.025, 0.02,
                 (facing[0], 0, facing[1]), shade(glass, 0.6))
        for v in (h * 0.2, h * 0.6):
            beam(m, at(-w / 2 + 0.05, v, 0.03), at(w / 2 - 0.2, v, 0.03), 0.07, 0.025, (facing[0], 0, facing[1]), IRON)
    else:
        lead = (0.44, 0.45, 0.48)
        beam(m, at(0, 0.02, 0.02), at(0, h * 0.95, 0.02), 0.045, 0.035, (facing[0], 0, facing[1]), lead)
        for v in (h * 0.25, h * 0.5, h * 0.72):
            beam(m, at(-w / 2 + 0.02, v, 0.02), at(w / 2 - 0.02, v, 0.02), 0.022, 0.02, (facing[0], 0, facing[1]), lead)


def buttress(m, x, z, s, height=3.6):
    """A stepped buttress against a wall facing s along z."""
    for y0, y1, depth, width in ((0.0, height * 0.55, 0.62, 0.62), (height * 0.55, height, 0.38, 0.52)):
        stone_box(m, x, z + s * depth / 2, width, depth, y0, y1, STONE_DARK)
        face(m, [(x - width / 2 - 0.04, y1, z + s * (depth + 0.05)), (x + width / 2 + 0.04, y1, z + s * (depth + 0.05)),
                 (x + width / 2 + 0.04, y1 + 0.34, z), (x - width / 2 - 0.04, y1 + 0.34, z)], (0.66, 0.62, 0.54), (0, 1, s))
        for dx in (-1, 1):
            face(m, [(x + dx * width / 2, y1, z), (x + dx * width / 2, y1, z + s * depth), (x + dx * width / 2, y1 + 0.34, z)],
                 STONE_DARK, (dx, 0, 0))


def cross(m, x, y, z, along="z", size=0.8):
    block(m, (x, y + size / 2, z), (0.13, size, 0.13), (0.68, 0.64, 0.55), bevel=0.02)
    arm = (0.13, 0.13, size * 0.62) if along == "z" else (size * 0.62, 0.13, 0.13)
    block(m, (x, y + size * 0.66, z), arm, (0.68, 0.64, 0.55), bevel=0.02)


def church(m):
    # Nave and chancel.
    stone_box(m, 0, 0, 12.0, 6.2, 0.45, 4.8)
    stone_box(m, 8.2, 0, 4.6, 4.6, 0.4, 3.8)
    stone_box(m, 0, 0, 12.3, 6.5, 0.0, 0.45, STONE_DARK)
    stone_box(m, 8.3, 0, 4.75, 4.85, 0.0, 0.4, STONE_DARK)
    for w, d, x, y in ((12.3, 6.5, 0, 0.45), (4.75, 4.85, 8.3, 0.4)):
        face(m, [(x - w / 2, y, d / 2), (x + w / 2, y, d / 2), (x + w / 2, y, -d / 2), (x - w / 2, y, -d / 2)], STONE, (0, 1, 0))
    gable_roof(m, -5.8, 6.0, 3.1, 4.8, 3.3, gables=(False, True), overhang=0.1)
    gable_roof(m, 6.0, 10.5, 2.3, 3.8, 2.5, rows=9, gables=(False, True), overhang=0.15)
    cross(m, 10.65, 6.3, 0)
    cross(m, 6.1, 8.1, 0, size=0.7)
    for x in (-5.6, -0.0, 2.9, 5.6):
        buttress(m, x, 3.1, 1)
    for x in (-5.6, -2.9, -0.0, 2.9, 5.6):
        buttress(m, x, -3.1, -1)
    for x in (1.45, 4.25):
        lancet(m, (x, 1.7, 3.11), (0, 1), 0.72, 2.1)
    for x in (-4.25, -1.45, 1.45, 4.25):
        lancet(m, (x, 1.7, -3.11), (0, -1), 0.72, 2.1)
    lancet(m, (10.51, 1.25, 0), (1, 0), 1.6, 2.2)  # East window.
    for z, s in ((2.31, 1), (-2.31, -1)):
        lancet(m, (8.3, 1.3, z), (0, s), 0.55, 1.5)
    # South porch.
    stone_box(m, -2.6, 4.2, 2.3, 2.1, 0.0, 2.6)
    for s in (1, -1):
        tiled_slope(m, (-2.6 + s * 1.4, 2.42, 3.1), (-2.6 + s * 1.4, 2.42, 5.5), (-2.6, 3.95, 5.5), (-2.6, 3.95, 3.1),
                    SLATE, 6, 0.36)
        beam(m, (-2.6 + s * 1.4, 2.4, 5.5), (-2.6, 3.94, 5.5), 0.14, 0.06, (0, 0, 1), TIMBER)
    masonry(m, (-3.75, 5.25), (-1.45, 5.25), 2.6, 3.8, (0, 1),
            clip=lambda y: (max(0.0, (y - 2.6) / 1.25) / 2, 1.0 - max(0.0, (y - 2.6) / 1.25) / 2))
    lancet(m, (-2.6, 0.13, 5.27), (0, 1), 1.15, 2.15, glass=DOOR, door=True)
    cross(m, -2.6, 3.9, 5.45, along="x", size=0.55)
    # West tower.
    stone_box(m, -7.6, 0, 4.0, 4.0, 0.0, 0.9, STONE_DARK)
    stone_box(m, -7.6, 0, 3.6, 3.6, 0.9, 11.0)
    for y, grow in ((0.9, 0.42), (4.9, 0.24), (8.3, 0.24), (10.95, 0.4)):
        block(m, (-7.6, y, 0), (3.6 + grow, 0.18, 3.6 + grow), (0.66, 0.62, 0.54), bevel=0.05)
    for sx in (-1, 1):
        for sz in (-1, 1):
            for i in () if m.lo else range(17):  # Dressed corner stones.
                long = 0.52 if i % 2 else 0.32
                block(m, (-7.6 + sx * (1.8 - long / 2 + 0.03), 1.2 + i * 0.58, sz * 1.8), (long, 0.3, 0.07), vary(m, (0.68, 0.64, 0.56), 0.07))
                block(m, (-7.6 + sx * 1.8, 1.2 + i * 0.58, sz * (1.8 - (0.84 - long) / 2 + 0.03)), (0.07, 0.3, 0.84 - long),
                      vary(m, (0.68, 0.64, 0.56), 0.07))
    for out in ((0, 1), (1, 0), (0, -1), (-1, 0)):
        x, z = -7.6 + out[0] * 1.81, out[1] * 1.81
        lancet(m, (x, 8.75, z), out, 0.85, 1.7, glass=DARK, door=True)
    lancet(m, (-9.41, 5.6, 0), (-1, 0), 0.6, 1.6)
    lancet(m, (-7.6, 5.8, 1.81), (0, 1), 0.3, 1.0)
    lancet(m, (-9.45, 0.9, 0), (-1, 0), 1.3, 2.4, glass=DOOR, door=True)
    # Battlements and corner pinnacles.
    for i in range(4):
        a = math.pi / 2 * i
        out = (round(math.cos(a)), round(math.sin(a)))
        side = (-out[1], out[0])
        for j in (-1, 0, 1):
            x = -7.6 + out[0] * 1.72 + side[0] * j * 0.95
            z = out[1] * 1.72 + side[1] * j * 0.95
            size = (0.3, 0.62, 0.52) if out[0] else (0.52, 0.62, 0.3)
            block(m, (x, 11.36, z), size, vary(m, STONE, 0.08), bevel=0.03)
            block(m, (x, 11.71, z), (size[0] + 0.08, 0.1, size[2] + 0.08), (0.66, 0.62, 0.54), bevel=0.02)
        corner = (-7.6 + (out[0] + side[0]) * 1.72, (out[1] + side[1]) * 1.72)
        block(m, (corner[0], 11.45, corner[1]), (0.42, 0.85, 0.42), STONE_DARK, bevel=0.04)
        m.tube([G(corner[0], 11.86, corner[1]), G(corner[0], 12.75, corner[1])], [0.29, 0.01], (0.66, 0.62, 0.54), n=4)
    face(m, [(-9.3, 11.1, 1.7), (-5.9, 11.1, 1.7), (-5.9, 11.1, -1.7), (-9.3, 11.1, -1.7)], (0.36, 0.37, 0.4), (0, 1, 0))
    rod(m, (-7.6, 11.1, 0), (-7.6, 13.3, 0), 0.04, IRON)  # A weathercock.
    rod(m, (-8.0, 12.9, 0), (-7.2, 12.9, 0), 0.025, IRON, n=4)
    face(m, [(-7.85, 13.15, 0), (-7.55, 13.5, 0), (-7.2, 13.45, 0), (-7.3, 13.2, 0)], (0.82, 0.65, 0.22), (0, 0, 1))
    face(m, [(-7.85, 13.15, -0.01), (-7.55, 13.5, -0.01), (-7.2, 13.45, -0.01), (-7.3, 13.2, -0.01)], (0.82, 0.65, 0.22), (0, 0, -1))


# ---- the manor, the barn and the alehouse -----------------------------------------------------

def quoins(m, x, z, sx, sz, y0, y1, colour=(0.7, 0.66, 0.57)):
    """Dressed stones up a corner whose outward directions are sx and sz."""
    if m.lo:
        return
    i = 0
    y = y0 + 0.17
    while y < y1 - 0.1:
        a, b = (0.55, 0.32) if i % 2 else (0.32, 0.55)
        block(m, (x - sx * (a / 2 - 0.03), y, z), (a, 0.29, 0.07), vary(m, colour, 0.07))
        block(m, (x, y, z - sz * (b / 2 - 0.03)), (0.07, 0.29, b), vary(m, colour, 0.07))
        y += 0.36
        i += 1


def mullioned(m, x, y, z, w, h, lights=2, facing=1):
    """A square-headed stone window of several lights with a drip mould over it, facing +-z."""
    f = facing
    dressed = (0.7, 0.66, 0.57)
    block(m, (x, y, z + f * 0.02), (w, h, 0.02), (0.13, 0.17, 0.28))
    for s in (-1, 1):
        block(m, (x + s * (w / 2 + 0.06), y, z + f * 0.06), (0.12, h + 0.2, 0.11), vary(m, dressed, 0.05))
    block(m, (x, y - h / 2 - 0.07, z + f * 0.08), (w + 0.34, 0.11, 0.17), dressed)
    block(m, (x, y + h / 2 + 0.07, z + f * 0.06), (w + 0.24, 0.12, 0.11), dressed)
    block(m, (x, y + h / 2 + 0.19, z + f * 0.09), (w + 0.42, 0.08, 0.18), shade(dressed, 0.9))
    if m.lo:
        return
    for i in range(1, lights):
        block(m, (x - w / 2 + w * i / lights, y, z + f * 0.05), (0.07, h, 0.07), dressed)
    block(m, (x, y + h * 0.12, z + f * 0.04), (w, 0.05, 0.05), dressed)
    for i in range(lights):
        for k in (-1, 1):
            block(m, (x - w / 2 + w * (i + 0.5) / lights + k * w / lights / 6, y, z + f * 0.035), (0.016, h, 0.012),
                  (0.42, 0.43, 0.47))


def manor(m):
    tile = (0.6, 0.33, 0.23)
    warm = (0.62, 0.57, 0.48)
    # Hall and solar wing in coursed stone.
    stone_box(m, 0, 0, 11.0, 6.5, 0.45, 4.2, warm)
    stone_box(m, 6.6, 0.5, 3.0, 4.5, 0.4, 3.2, warm)
    stone_box(m, 0, 0, 11.3, 6.8, 0.0, 0.45, STONE_DARK)
    stone_box(m, 6.65, 0.5, 3.15, 4.65, 0.0, 0.4, STONE_DARK)
    for cx, cz, sx, sz, y in ((0, 0, 11.3, 6.8, 0.45), (6.65, 0.5, 3.15, 4.65, 0.4)):  # Plinth ledges.
        face(m, [(cx - sx / 2, y, cz + sz / 2), (cx + sx / 2, y, cz + sz / 2), (cx + sx / 2, y, cz - sz / 2),
                 (cx - sx / 2, y, cz - sz / 2)], STONE, (0, 1, 0))
    block(m, (0, 2.3, 0), (11.16, 0.15, 6.66), (0.7, 0.66, 0.57), bevel=0.04)
    block(m, (0, 4.12, 0), (11.3, 0.18, 6.8), (0.66, 0.62, 0.54), bevel=0.04)
    for sx in (-1, 1):
        for sz in (-1, 1):
            quoins(m, sx * 5.5, sz * 3.25, sx, sz, 0.45, 4.1)
    quoins(m, 8.1, 2.75, 1, 1, 0.4, 3.1)
    quoins(m, 8.1, -1.75, 1, -1, 0.4, 3.1)
    # Tiled hip roofs.
    e = (5.9, 3.65)
    y0, y1, r = 4.1, 7.3, 3.3
    tiled_slope(m, (-e[0], y0, e[1]), (e[0], y0, e[1]), (r, y1, 0), (-r, y1, 0), tile, 10, 0.34)
    tiled_slope(m, (e[0], y0, -e[1]), (-e[0], y0, -e[1]), (-r, y1, 0), (r, y1, 0), tile, 10, 0.34)
    tiled_slope(m, (e[0], y0, e[1]), (e[0], y0, -e[1]), (r, y1, 0), (r, y1, 0), tile, 10, 0.34)
    tiled_slope(m, (-e[0], y0, -e[1]), (-e[0], y0, e[1]), (-r, y1, 0), (-r, y1, 0), tile, 10, 0.34)
    rod(m, (-r - 0.05, y1 + 0.04, 0), (r + 0.05, y1 + 0.04, 0), 0.12, shade(tile, 0.7), n=8)
    for x in (-r, r):
        m.tube([G(x, y1, 0), G(x, y1 + 0.35, 0), G(x, y1 + 0.62, 0)], [0.1, 0.14, 0.01], shade(tile, 0.8), n=6)
    wx, wz, wy0, wy1, wr = (5.0, 8.4), (-2.05, 3.05), 3.1, 5.3, 6.6
    tiled_slope(m, (wx[0], wy0, wz[1]), (wx[1], wy0, wz[1]), (wr, wy1, 0.5), (wx[0], wy1, 0.5), tile, 7, 0.34)
    tiled_slope(m, (wx[1], wy0, wz[0]), (wx[0], wy0, wz[0]), (wx[0], wy1, 0.5), (wr, wy1, 0.5), tile, 7, 0.34)
    tiled_slope(m, (wx[1], wy0, wz[1]), (wx[1], wy0, wz[0]), (wr, wy1, 0.5), (wr, wy1, 0.5), tile, 7, 0.34)
    rod(m, (wx[0], wy1 + 0.03, 0.5), (wr + 0.05, wy1 + 0.03, 0.5), 0.1, shade(tile, 0.7), n=8)
    # A tall chimney stack with two pots.
    stone_box(m, -3.0, -1.2, 0.95, 0.95, 4.4, 7.9, STONE_DARK)
    block(m, (-3.0, 7.98, -1.2), (1.2, 0.18, 1.2), (0.66, 0.62, 0.54), bevel=0.05)
    for dx in (-0.25, 0.25):
        m.tube([G(-3.0 + dx, 8.05, -1.2), G(-3.0 + dx, 8.55, -1.2)], [0.17, 0.13], shade(tile, 0.9), n=8)
    # Windows: two floors front and back.
    for x in (-3.9, -1.9, 1.9, 3.9):
        mullioned(m, x, 1.4, 3.26, 0.95, 1.05)
    for x in (-3.9, -1.9, 0.0, 1.9, 3.9):
        if x:
            mullioned(m, x, 3.2, 3.26, 0.95, 0.95)
    for x in (-3.3, 0.0, 3.3):
        mullioned(m, x, 1.5, -3.26, 1.2, 1.0, 3, -1)
        mullioned(m, x, 3.2, -3.26, 1.2, 0.9, 3, -1)
    mullioned(m, 6.6, 1.6, 2.76, 1.3, 1.0, 3)
    # A gabled porch round the great door, up two steps.
    stone_box(m, 0.0, 3.85, 2.3, 1.2, 0.0, 3.0, warm)
    for sx in (-1, 1):
        quoins(m, sx * 1.15, 4.45, sx, 1, 0.1, 2.9)
    lancet(m, (0.0, 0.34, 4.47), (0, 1), 1.3, 2.3, glass=DOOR, door=True)
    mullioned(m, 0.0, 3.55, 4.46, 0.55, 0.5)
    masonry(m, (-1.15, 4.45), (1.15, 4.45), 3.0, 4.3, (0, 1), colour=warm,
            clip=lambda y: (max(0.0, (y - 3.0) / 1.35) / 2, 1.0 - max(0.0, (y - 3.0) / 1.35) / 2))
    for sx in (-1, 1):
        tiled_slope(m, (sx * 1.38, 2.86, 3.2), (sx * 1.38, 2.86, 4.68), (0, 4.45, 4.68), (0, 4.45, 3.2), tile, 6, 0.3)
        beam(m, (sx * 1.38, 2.84, 4.6), (0, 4.43, 4.6), 0.16, 0.1, (0, 0, 1), (0.7, 0.66, 0.57))
    block(m, (0, 0.09, 4.72), (2.3, 0.18, 0.6), STONE, bevel=0.04)
    block(m, (0, 0.24, 4.56), (1.8, 0.13, 0.32), STONE, bevel=0.04)


STRAW = (0.62, 0.52, 0.3)


def thatch_slope(m, a, b, c, d, colour, courses=5, step=0.34):
    """One side of a thatched gable: eave a-b, ridge d-c, in ragged overlapping courses."""
    A, B, C, D = (V(*p) for p in (a, b, c, d))
    normal = (B - A).cross(D - A).normalized()
    if normal.y < 0:
        normal = -normal
    if m.lo:
        courses, step = 2, 1.4
    count = max(1, int((B - A).length / step))
    down = (A - D).normalized()
    # A backing just under the straw: the ragged courses leave slits that would else show the ground.
    face(m, [tuple(q - normal * 0.012) for q in (A, B, C, D)], shade(colour, 0.55), tuple(normal))
    for c_ in range(courses):
        t0, t1 = c_ / courses, (c_ + 1) / courses
        low, high = [], []
        for i in range(count + 1):
            u = i / count
            j = 0.0 if m.lo else m.rng.uniform(-0.09, 0.09)
            low.append(A.lerp(D, t0).lerp(B.lerp(C, t0), u) + normal * 0.11 + down * j)
            high.append(A.lerp(D, t1).lerp(B.lerp(C, t1), u))
        tone = shade(colour, 0.93 + 0.14 * t0)
        for i in range(count):
            col = vary(m, tone, 0.09)
            face(m, [tuple(low[i]), tuple(low[i + 1]), tuple(high[i + 1]), tuple(high[i])], col, tuple(normal))
            if not m.lo:
                face(m, [tuple(low[i] - normal * 0.11), tuple(low[i + 1] - normal * 0.11), tuple(low[i + 1]),
                         tuple(low[i])], shade(col, 0.55), tuple(down))


def boarded(m, a, b, y0, y1, out, colour=(0.45, 0.33, 0.22), clip=None, width=0.3):
    """Upright weatherboards on a wall from a to b (x, z); `clip(x01)` gives the top at that point."""
    A, B = V(a[0], 0, a[1]), V(b[0], 0, b[1])
    o = (out[0], 0.0, out[1])
    proud = V(out[0], 0, out[1])
    n = max(1, int((B - A).length / (width * (4 if m.lo else 1))))
    if not m.lo:  # A backing, so no daylight shows between the boards.
        back = proud * -0.015
        for i in range(n):
            p, q = A.lerp(B, i / n) + back, A.lerp(B, (i + 1) / n) + back
            ha, hb = (clip(i / n), clip((i + 1) / n)) if clip else (y1, y1)
            face(m, [(p.x, y0, p.z), (q.x, y0, q.z), (q.x, hb, q.z), (p.x, ha, p.z)], shade(colour, 0.45), o)
    for i in range(n):
        u0, u1 = i / n, (i + 1) / n
        lift = proud * (0.0 if m.lo else m.rng.uniform(0.0, 0.025))
        p, q = A.lerp(B, u0 + 0.0015) + lift, A.lerp(B, u1 - 0.0015) + lift
        col = vary(m, colour, 0.13)
        ha, hb = (clip(u0), clip(u1)) if clip else (y1, y1)
        ys = [y0, y0 + 0.35] if m.lo else [y0, y0 + 0.25]
        face(m, [(p.x, ys[0], p.z), (q.x, ys[0], q.z), (q.x, ys[1], q.z), (p.x, ys[1], p.z)], shade(col, 0.82), o)
        face(m, [(p.x, ys[1], p.z), (q.x, ys[1], q.z), (q.x, hb, q.z), (p.x, ha, p.z)], col, o)


def barn(m):
    w, d, h = 13.0, 6.0, 3.0
    for a, b, out in (((-w / 2, d / 2), (w / 2, d / 2), (0, 1)), ((w / 2, d / 2), (w / 2, -d / 2), (1, 0)),
                      ((w / 2, -d / 2), (-w / 2, -d / 2), (0, -1)), ((-w / 2, -d / 2), (-w / 2, d / 2), (-1, 0))):
        boarded(m, a, b, 0.3, h, out)
        A, B = V(a[0], 0, a[1]), V(b[0], 0, b[1])
        bays = 1 if m.lo else max(1, int(round((B - A).length / 2.2)))
        o = (out[0], 0.0, out[1])
        for i in range(bays + 1):
            p = A.lerp(B, i / bays) + V(out[0], 0, out[1]) * 0.02
            beam(m, (p.x, 0.3, p.z), (p.x, h, p.z), 0.2, 0.08, o, TIMBER)
        beam(m, (A.x, h - 0.1, A.z), (B.x, h - 0.1, B.z), 0.2, 0.09, o, TIMBER)
    footing(m, w, d, 0.38, 0.14)
    # The great gabled roof.
    e, x0, ridge_y = d / 2 + 0.65, w / 2 + 0.35, h + 4.3
    for s in (1, -1):
        thatch_slope(m, (-x0, h - 0.25, s * e), (x0, h - 0.25, s * e), (x0, ridge_y, 0), (-x0, ridge_y, 0), STRAW, 7)
        face(m, [(-x0, h - 0.3, s * e), (x0, h - 0.3, s * e), (x0, ridge_y - 0.06, 0), (-x0, ridge_y - 0.06, 0)],
             shade(STRAW, 0.5), (0, -1, -s * 0.5))
    for x, out in ((-w / 2, -1), (w / 2, 1)):
        boarded(m, (x, d / 2), (x, -d / 2), h, ridge_y, (out, 0),
                clip=lambda u: h + (ridge_y - h - 0.45) * (1.0 - abs(u * 2 - 1)))
        lancet_slot = (x + out * 0.06, h + 1.2, 0)
        block(m, lancet_slot, (0.06, 0.8, 0.16), DARK)
    m.tube([G(-x0 - 0.1, ridge_y - 0.05, 0), G(-x0, ridge_y + 0.08, 0), G(x0, ridge_y + 0.08, 0),
            G(x0 + 0.1, ridge_y - 0.05, 0)], [0.1, 0.22, 0.22, 0.1], shade(STRAW, 0.8), n=10)
    if not m.lo:
        for i in range(27):
            x = -x0 + 0.2 + i * (2 * x0 - 0.4) / 26
            for s in (-1, 1):
                for lean in (-0.22, 0.22):
                    rod(m, (x - lean, ridge_y + 0.28, s * 0.07), (x + lean, ridge_y - 0.1, s * 0.3), 0.018, TIMBER, n=4)
    # The threshing porch with its great doors.
    for sx in (-1, 1):
        boarded(m, (sx * 1.8, d / 2), (sx * 1.8, 3.95), 0.0, 3.0, (sx, 0))
        block(m, (sx * 1.78, 1.55, 3.95), (0.24, 3.1, 0.24), TIMBER, bevel=0.03)
    boarded(m, (-1.8, 3.9), (1.8, 3.9), 0.0, 3.0, (0, 1))
    boarded(m, (-1.8, 3.95), (1.8, 3.95), 3.0, 4.6, (0, 1), clip=lambda u: 3.0 + 1.45 * (1.0 - abs(u * 2 - 1)))
    block(m, (0, 3.0, 3.98), (3.8, 0.22, 0.2), TIMBER, bevel=0.03)
    for sx in (-1, 1):
        plank_door(m, sx * 0.66, 3.93, 1.24, 2.6, (0.33, 0.22, 0.13))
        thatch_slope(m, (sx * 2.2, 2.82, 2.6), (sx * 2.2, 2.82, 4.3), (0, 4.75, 4.3), (0, 4.75, 2.0), STRAW, 4)
        beam(m, (sx * 2.15, 2.82, 4.22), (0, 4.72, 4.22), 0.14, 0.07, (0, 0, 1), TIMBER)
    for x in (-5.0, -3.3, 3.3, 5.0):
        block(m, (x, 1.8, d / 2 + 0.05), (0.14, 0.75, 0.05), DARK)
    # Sheaves and a cart wheel leaning on the wall.
    for i, (x, z) in enumerate(((3.0, 3.55), (3.55, 3.45), (3.3, 3.9))):
        m.tube([G(x, 0.0, z), G(x, 0.45, z), G(x, 0.62, z), G(x, 0.95, z)], [0.27, 0.15, 0.1, 0.25],
               vary(m, (0.8, 0.66, 0.3), 0.08), n=9)
        rod(m, (x, 0.47, z), (x, 0.57, z), 0.16, (0.45, 0.33, 0.18), n=8)
    ring = [(-3.9 + math.cos(2 * math.pi * i / 12) * 0.62, 0.68 + math.sin(2 * math.pi * i / 12) * 0.62) for i in range(13)]
    for (xa, ya), (xb, yb) in zip(ring, ring[1:]):
        rod(m, (xa, ya, 3.25), (xb, yb, 3.25), 0.06, (0.34, 0.23, 0.14), n=5)
    for i in range(0, 12, 2):
        rod(m, (-3.9, 0.68, 3.25), (ring[i][0], ring[i][1], 3.25), 0.03, (0.45, 0.32, 0.2), n=4)


def alehouse(m):
    w, d = 7.8, 4.5
    house(m, w, d, 1.85, 2.9, Tint(Tint.CLOTH), True)
    green = (0.27, 0.42, 0.18)
    # The ale-stake: a pole out over the street with a green bush on the end.
    rod(m, (-1.5, 1.75, d / 2 + 0.05), (-1.5, 2.75, d / 2 + 2.1), 0.055, TIMBER)
    rod(m, (-1.5, 1.15, d / 2 + 0.05), (-1.5, 2.15, d / 2 + 0.85), 0.035, TIMBER)
    for i in range(7 if m.lo else 46):
        dx, dy, dz = (m.rng.gauss(0, 0.19) for _ in range(3))
        r = m.rng.uniform(0.2, 0.3) if m.lo else m.rng.uniform(0.11, 0.18)
        m.blob(G(-1.5 + dx, 2.72 + dy * 0.8, d / 2 + 2.12 + dz), (r, r, r * 0.8), vary(m, green, 0.25), nu=7, nv=4)
    # A painted board with a jug on it.
    for x in (-0.22, 0.22):
        rod(m, (-1.5 + x * 0.3, 2.28, d / 2 + 1.15), (-1.5 + x * 0.3, 2.0, d / 2 + 1.15), 0.008, IRON, n=4)
    block(m, (-1.5, 1.78, d / 2 + 1.15), (0.05, 0.46, 0.5), (0.62, 0.2, 0.14), bevel=0.015)
    for sx in (-1, 1):
        block(m, (-1.5 + sx * 0.032, 1.74, d / 2 + 1.15), (0.008, 0.2, 0.17), (0.86, 0.68, 0.25))
        block(m, (-1.5 + sx * 0.032, 1.87, d / 2 + 1.15), (0.008, 0.08, 0.09), (0.86, 0.68, 0.25))
    # A trestle table with its benches, jugs and mugs, and barrels by the byre door.
    wood = (0.48, 0.34, 0.2)
    tz = d / 2 + 1.35
    block(m, (1.15, 0.62, tz), (1.7, 0.08, 0.66), wood, bevel=0.015)
    for x in (0.5, 1.8):
        for s in (-1, 1):
            rod(m, (x, 0.0, tz + s * 0.26), (x, 0.6, tz - s * 0.1), 0.04, TIMBER)
    for s in (-1, 1):
        block(m, (1.15, 0.36, tz + s * 0.62), (1.6, 0.07, 0.24), wood, bevel=0.012)
        for x in (0.55, 1.75):
            block(m, (x, 0.17, tz + s * 0.62), (0.08, 0.34, 0.18), TIMBER)
    for x, z, tall in ((0.7, 0.05, 0.26), (1.25, -0.14, 0.13), (1.55, 0.16, 0.13), (0.95, 0.18, 0.13)):
        m.tube([G(x, 0.66, tz + z), G(x, 0.66 + tall, tz + z)], [0.07 if tall > 0.2 else 0.05, 0.045],
               (0.55, 0.36, 0.24) if tall > 0.2 else (0.72, 0.6, 0.42), n=8)
    for x, z in ((3.55, d / 2 + 0.42), (4.15, d / 2 + 0.3)):
        barrel(m, x, z, 0.3, 0.72, water=False)


BUILDINGS = {"longhouse": longhouse, "cottage": cottage, "church": church, "smithy": smithy, "well": well,
             "manor": manor, "barn": barn, "alehouse": alehouse}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    out = os.path.abspath(argv[0]) if argv else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "models", "buildings")
    os.makedirs(out, exist_ok=True)
    for name, make in BUILDINGS.items():
        if len(argv) > 1 and name not in argv[1:]:
            continue
        sizes = []
        for lo in (False, True):
            clear_scene()
            m = Model(seed=sum(map(ord, name)), lo=lo)
            m.reach = 0.55
            m.shadow = 0.42
            make(m)
            full = name + ("_lo" if lo else "")
            ob = m.to_object(full)
            ob.data.calc_loop_triangles()
            sizes.append(len(ob.data.loop_triangles))
            export_glb(ob, os.path.join(out, full + ".glb"))
        print("%-9s %6d triangles, %5d light" % (name, sizes[0], sizes[1]))


if __name__ == "__main__":
    main()
