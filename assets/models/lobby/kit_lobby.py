# Lobby para Roblox. Uso (hace falta tener shapely y scipy en el Python de Blender):
#   blender --background --python kit_lobby.py -- <carpeta_salida> [render]
#
# Genera lobby.glb y LobbyLayout.luau (colisiones y lugares donde el juego pone cosas).
# 1 unidad = 1 stud. Todo se escribe en coordenadas de Roblox, con el centro del piso en (0, 0, 0):
# +Z es hacia los portales y el recorrido, +X es la izquierda de quien los mira.
#
# Cada malla es de un solo color: el juego le pone color y material según su nombre (LobbyStyle.luau).
# Las piedras no llevan textura propia; la única que usa las de las torres es "Cuerpo" (la pared de abajo).
import bpy, sys, os, math, random
import numpy as np
from mathutils import Matrix, Vector
from scipy.spatial import ConvexHull, Voronoi
from shapely.geometry import Polygon, Point
from shapely.ops import unary_union

ARGS = sys.argv[sys.argv.index("--") + 1:]
OUT = ARGS[0]; os.makedirs(OUT, exist_ok=True)
rng = random.Random(11)

SIDES, R = 12, 36.0                       # la plataforma: polígono de 12 lados, radio a los vértices
APO = R * math.cos(math.pi / SIDES)
EMBLEM = 8.6                              # radio del emblema del centro
TILE = 14.0                               # studs que cubre la textura de pared
PORTAL_R, PORTAL_A = 27.5, 22             # distancia al centro y ángulo (grados) de cada portal
OPEN_W, SPRING, BASE_H = 7.0, 6.2, 1.8    # hueco del portal, altura donde arranca el arco, altura de la base

# ---------- mallas ----------
class Mesh:
    def __init__(s): s.v, s.f, s.uv = [], [], []
    def face(s, pts, uvs=None):
        o = len(s.v); s.v += [(p[0], -p[2], p[1]) for p in pts]          # Roblox -> Blender
        s.f.append(tuple(range(o, o + len(pts)))); s.uv += uvs or [(0, 0)] * len(pts)
M = {}
def mesh(n): return M.setdefault(n, Mesh())

def hull(name, pts):
    """sólido convexo que encierra los puntos"""
    pts = np.array([tuple(p) for p in pts], float); h = ConvexHull(pts); m = mesh(name)
    for tri, eq in zip(h.simplices, h.equations):
        a, b, c = pts[tri]
        m.face((a, b, c) if np.dot(np.cross(b - a, c - a), eq[:3]) > 0 else (a, c, b))

def tone(p=(.4, .38, .22)): return "Piedra" + rng.choices("123", p)[0]

def block(corners, name=None, ch=.13, jit=.05):
    """8 esquinas (bit 0 = x, 1 = y, 2 = z), con los cantos rebajados y un poco irregulares"""
    c = [Vector(p) + Vector([rng.uniform(-jit, jit) for _ in range(3)]) for p in corners]
    hull(name or tone(), [c[i] + (c[i ^ b] - c[i]).normalized() * min(ch * rng.uniform(.7, 1.5), (c[i ^ b] - c[i]).length * .4)
                          for i in range(8) for b in (1, 2, 4)])

def box(T, size, name=None, ch=.13, jit=.05, taper=1.0):
    w, h, d = size
    block([T @ Vector(((-.5 + (i & 1)) * w * (taper if i & 2 else 1), (-.5 + (i >> 1 & 1)) * h,
                       (-.5 + (i >> 2 & 1)) * d * (taper if i & 2 else 1))) for i in range(8)], name, ch, jit)

def prism(T, n, r0, r1, y0, y1, name=None, ch=.12, jit=.03, tilt=0):
    pts = []
    for y, r, s in ((y0, r0, 1), (y1, r1, -1)):
        for k in range(n):
            a = 2 * math.pi * (k + .5) / n
            for rr, yy in ((r - ch, y), (r, y + s * ch)):
                extra = tilt * math.cos(a) if s < 0 else 0
                pts.append(T @ Vector((math.cos(a) * rr + rng.uniform(-jit, jit), yy + extra, math.sin(a) * rr + rng.uniform(-jit, jit))))
    hull(name or tone(), pts)

def at(x, z, yaw=0, y=0): return Matrix.Translation((x, y, z)) @ Matrix.Rotation(yaw, 4, "Y")
def polar(r, deg): a = math.radians(deg); return math.sin(a) * r, math.cos(a) * r      # 0 = +Z, positivo hacia +X
def facing(x, z): return math.atan2(-x, -z)            # giro para que el +Z local mire al centro
def poly_r(a): sec = 2 * math.pi / SIDES; return APO / math.cos((a % sec) - sec / 2)

COL = []                                               # colisiones: cajas (posición, tamaño, giro en Y, inclinación en X)
def col(x, y, z, w, h, d, yaw=0, pitch=0): COL.append((x, y, z, w, h, d, yaw, pitch))

# ---------- vegetación ----------
def leaf(name, c, n, up, s):
    side = up.cross(n).normalized(); m = mesh(name)
    p = [c + up * s * .55, c + side * s * .5 + up * .1 * s, c + side * s * .28 - up * s * .3,
         c - up * s * .75 + n * s * .15, c - side * s * .28 - up * s * .3, c - side * s * .5 + up * .1 * s]
    m.face([c + n * s * .12, p[0], p[1]]); m.face([c + n * s * .12, p[1], p[2]]); m.face([c + n * s * .12, p[2], p[3]])
    m.face([c + n * s * .12, p[3], p[4]]); m.face([c + n * s * .12, p[4], p[5]]); m.face([c + n * s * .12, p[5], p[0]])

def vine(T, length, width, s=.6, dens=2.6):
    """hiedra que cuelga: en el plano XY local, hacia -Y, mirando a +Z"""
    x = 0; n = (T.to_3x3() @ Vector((0, 0, 1))).normalized()
    for i in range(int(length * dens)):
        y = -i / dens; x += rng.uniform(-.12, .12); k = width * (1 - .6 * i / (length * dens))
        for _ in range(2):
            up = (T.to_3x3() @ Vector((rng.uniform(-.7, .7), 1, 0))).normalized()
            c = T @ Vector((x + rng.uniform(-k, k), y + rng.uniform(-.2, .2), rng.uniform(.06, .22)))
            leaf(rng.choice(("Hiedra1", "Hiedra2")), c, (n + Vector([rng.uniform(-.25, .25) for _ in range(3)])).normalized(), up, s * rng.uniform(.7, 1.2))

def tuft(x, z, s=1.0, y=0.05):
    m = mesh("Pasto")
    for _ in range(rng.randint(5, 8)):
        a = rng.uniform(0, 6.283); d = Vector((math.cos(a), 0, math.sin(a))); w = Vector((-d.z, 0, d.x)) * .13 * s
        b = Vector((x, y, z)) + d * rng.uniform(.05, .3) * s; h = rng.uniform(.9, 1.7) * s; lean = rng.uniform(.25, .7) * s
        mid, tip = b + d * lean * .4 + Vector((0, h * .6, 0)), b + d * lean + Vector((0, h, 0))
        for q in ([b - w, b + w, mid + w * .7, mid - w * .7], [mid - w * .7, mid + w * .7, tip]): m.face(q); m.face(q[::-1])

def bush(x, z, r):
    for _ in range(int(60 * r)):
        a, e = rng.uniform(0, 6.283), rng.uniform(.05, 1.5); n = Vector((math.cos(a) * math.cos(e), math.sin(e), math.sin(a) * math.cos(e)))
        c = Vector((x, .1, z)) + Vector((n.x * r, n.y * r * .85, n.z * r))
        leaf(rng.choice(("Hiedra1", "Hiedra2")), c, n, (Vector((0, 1, 0)) - n * n.y + Vector((.01, 0, .01))).normalized(), rng.uniform(.6, .95))
    prism(at(x, z), 7, r * .85, r * .45, 0, r * .75, "Hiedra2", ch=.2)

# ---------- piso ----------
def floor():
    m = mesh("Junta")
    ring = [(R * math.cos(2 * math.pi * k / SIDES), -.14, R * math.sin(2 * math.pi * k / SIDES)) for k in range(SIDES)]
    m.face(ring[::-1])
    edge = Polygon([(p[0], p[2]) for p in ring]).buffer(-1.5)
    hole = Point(0, 0).buffer(EMBLEM - .25); z = -R - 1; line = lambda x, k: .22 * math.sin(x * .31 + k * 2.1)
    row = 0
    while z < R + 1:                                    # hileras de losas de ancho y largo desparejo
        dz = rng.uniform(2.3, 3.7); x = -R - rng.uniform(0, 4); lean = rng.uniform(-.25, .25)
        while x < R + 1:
            w = rng.uniform(2.3, 5.2); nx = x + w; j = lambda: rng.uniform(-.13, .13); next_lean = rng.uniform(-.35, .35)
            quads = [[(x - lean, z + line(x, row)), (nx - next_lean, z + line(nx, row)), (nx + next_lean, z + dz + line(nx, row + 1)), (x + lean, z + dz + line(x, row + 1))]]
            if w > 3.6 and rng.random() < .3:          # algunas están partidas en dos
                q = quads[0]; t0, t1 = rng.uniform(.3, .7), rng.uniform(.3, .7); mix = lambda A, B, t: (A[0] + (B[0] - A[0]) * t, A[1] + (B[1] - A[1]) * t)
                m0, m1 = mix(q[0], q[1], t0), mix(q[3], q[2], t1); quads = [[q[0], m0, m1, q[3]], [m0, q[1], q[2], m1]]
            for q in quads:
                p = Polygon([(a + j(), b + j()) for a, b in q]).buffer(0).intersection(edge).difference(hole)
                for p in (p.geoms if hasattr(p, "geoms") else [p]):
                    if p.is_empty or p.area < .8: continue
                    p = p.buffer(-.1, join_style=2); top = p.buffer(-.1, join_style=2)
                    if p.geom_type != "Polygon" or top.geom_type != "Polygon" or p.is_empty or top.is_empty: continue
                    h = rng.uniform(-.05, .03)
                    hull("Losa" + rng.choices("123", (.42, .36, .22))[0],
                         [(a, h - .1, b) for a, b in p.exterior.coords[:-1]] + [(a, h, b) for a, b in top.exterior.coords[:-1]] + [(a, -.5, b) for a, b in p.exterior.coords[:-1]])
            x = nx; lean = next_lean
        z += dz; row += 1
    # borde: una hilera de bloques que sigue el polígono
    for k in range(SIDES):
        a0, a1 = 2 * math.pi * k / SIDES, 2 * math.pi * (k + 1) / SIDES
        P, Q = Vector((R * math.cos(a0), 0, R * math.sin(a0))), Vector((R * math.cos(a1), 0, R * math.sin(a1)))
        cuts = [0] + sorted((i + rng.uniform(-.12, .12)) / 4 for i in range(1, 4)) + [1]
        for u0, u1 in zip(cuts, cuts[1:]):
            c = []
            for i in range(8):
                p = P.lerp(Q, (u1 - .006) if i & 1 else (u0 + .006)); k_in = 1.02 if i & 4 else 1 - 1.75 / R
                c.append((p.x * k_in, .02 if i & 2 else -1.6, p.z * k_in))
            block(c, ch=.16, jit=.04)

def emblem():
    def ring(r0, r1, n, name, y0, y1, off=0, gap=.05):
        for k in range(n):
            a0, a1 = 2 * math.pi * (k + off) / n, 2 * math.pi * (k + 1 + off) / n; mid = max(1, round(48 / n)); g0, g1 = gap / r0, gap / r1
            pts = []
            for r, g in ((r0, g0), (r1, g1)):
                for j in range(mid + 1):
                    a = (a0 + g) + (a1 - a0 - 2 * g) * j / mid
                    pts += [(math.cos(a) * r, y0, math.sin(a) * r), (math.cos(a) * (r + (.07 if r == r0 else -.07)), y1, math.sin(a) * (r + (.07 if r == r0 else -.07)))]
            for j in range(mid):                       # segmentos convexos
                seg = [pts[i] for base in (0, (mid + 1) * 2) for i in range(base + j * 2, base + j * 2 + 4)]
                hull(name, seg)
    disc = [(math.cos(a) * EMBLEM, -.02, math.sin(a) * EMBLEM) for a in np.linspace(0, 2 * math.pi, 49)[:-1]]
    mesh("EmblemaOscuro").face(disc[::-1])
    ring(7.3, 8.6, 20, "EmblemaClaro", -.2, .1)
    ring(5.0, 5.7, 12, "EmblemaClaro", -.2, .07, .5, .02)
    ring(1.5, 2.2, 8, "EmblemaClaro", -.2, .1, 0, .02)
    prism(at(0, 0), 16, 1.15, 1.1, -.2, .12, "EmblemaClaro", ch=.06, jit=0)
    for k in range(8):                                 # estrella de ocho puntas, con filo al medio
        a = math.pi / 4 * k; long = k % 2 == 0; L, w = (7.1, .95) if long else (4.8, .7)
        d, s = Vector((math.cos(a), 0, math.sin(a))), Vector((-math.sin(a), 0, math.cos(a)))
        b, tip = d * 2.25, d * L
        for q, nm in ((s, "EmblemaClaro"), (-s, "EmblemaMedio")):
            hull(nm, [b * .95 + Vector((0, .13, 0)), b * 1.2 + q * w + Vector((0, .02, 0)), tip + Vector((0, .02, 0)), b * .95 - Vector((0, .2, 0)), b * 1.2 + q * w - Vector((0, .2, 0)), tip - Vector((0, .2, 0))])

def grass():
    """manchones de pasto, apenas por encima de las losas"""
    spots = [(15, 20, 6), (21, 15, 5.5), (26, 9, 3.5), (-16, 20, 6), (-20, 13, 6.5), (-13, 14, 3), (-26, 9, 4), (0, 25, 4), (0, 29, 5),
             (16, -14, 6), (21, -17, 5.5), (12, -20, 4.5), (10, -27, 3.5), (-16, -15, 6.5), (-21, -10, 5), (-13, -23, 5), (-9, -11, 2.4),
             (30, -8, 3), (-30, -9, 3.5), (-31, 3, 2.2), (9, 12, 2), (-10, -29, 3.5), (28, 16, 4), (-28, 17, 3.5)]
    shapes = []
    for x, z, r in spots:
        ph = [rng.uniform(0, 6.28) for _ in range(4)]; n = 46
        shapes.append(Polygon([(x + math.cos(a) * rr, z + math.sin(a) * rr) for a in np.linspace(0, 2 * math.pi, n + 1)[:-1]
                               for rr in [r * (1 + .16 * math.sin(2 * a + ph[0]) + .1 * math.sin(5 * a + ph[1]) + .08 * math.sin(9 * a + ph[2]) + rng.uniform(-.07, .07))]]).buffer(0))
    area = unary_union(shapes).intersection(Polygon([(APO * .955 * math.cos(a), APO * .955 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 49)[:-1]]))
    area = area.difference(Point(0, 0).buffer(EMBLEM + .15))
    geoms = list(area.geoms) if hasattr(area, "geoms") else [area]
    import shapely
    for g in geoms:
        g = Polygon(g.exterior)                        # sin agujeros
        for y, inset, name in ((.045, 0, "Cesped1"), (.09, .75, "Cesped2")):
            gg = g.buffer(-inset).simplify(.12)
            for q in (gg.geoms if hasattr(gg, "geoms") else [gg]):
                if q.is_empty or q.area < 2: continue
                for t in shapely.constrained_delaunay_triangles(q).geoms:
                    p = [(x, y, z) for x, z in list(t.exterior.coords)[:3]]
                    if (Vector(p[1]) - Vector(p[0])).cross(Vector(p[2]) - Vector(p[0])).y < 0: p.reverse()
                    mesh(name).face(p)
    n = 0
    while n < 85:
        x, z = rng.uniform(-R, R), rng.uniform(-R, R)
        if area.buffer(-.4).contains(Point(x, z)): tuft(x, z, rng.uniform(.55, 1.15)); n += 1

# ---------- pared de abajo ----------
def body():
    def band(name, y0, y1, k0, k1):
        m = mesh(name); per = 2 * SIDES * R * math.sin(math.pi / SIDES); rep = round(per / TILE)
        for i in range(SIDES):
            a, b = [2 * math.pi * j / SIDES for j in (i, i + 1)]
            q = [(R * k0 * math.cos(a), y0, R * k0 * math.sin(a)), (R * k1 * math.cos(a), y1, R * k1 * math.sin(a)),
                 (R * k1 * math.cos(b), y1, R * k1 * math.sin(b)), (R * k0 * math.cos(b), y0, R * k0 * math.sin(b))]
            u0, u1 = i / SIDES * rep, (i + 1) / SIDES * rep
            m.face(q, [(u0, y0 / TILE), (u0, y1 / TILE), (u1, y1 / TILE), (u1, y0 / TILE)])
    band("Cuerpo", -3.4, -1.5, .985, .985); band("Cuerpo", -3.4, -3.4, .955, .985)
    band("Cuerpo", -40, -3.4, .955, .955)
    band("Cuerpo", -40, -40, 1.0, .955); band("Cuerpo", -43, -40, 1.0, 1.0); band("Cuerpo", -43, -43, .955, 1.0)
    band("Cuerpo", -160, -43, .955, .955)
    band("Fuste", -900, -160, .955, .955)
    for a in (-34, -52, 38, 60, 95, 140, 168, 205, 236, 262, 300, 325):   # hiedra que cuelga del borde
        for _ in range(3):
            aa = a + rng.uniform(-5, 5); t = math.radians(aa); r = poly_r(math.pi / 2 - t) * 1.025
            x, z = polar(r, aa); near = round((90 - aa) / 30 - .5) * 30 + 15        # normal del lado
            T = Matrix.Translation((x, .25, z)) @ Matrix.Rotation(math.radians(90 - near), 4, "Y")
            vine(T, rng.uniform(3, 8), .9, .95, 1.7)

# ---------- portales ----------
RUNES = [  # trazos en un cuadro de -1 a 1
    [((-.5, .7), (.4, .9)), ((.4, .9), (-.4, .2)), ((-.4, .2), (.5, -.1)), ((.5, -.1), (-.3, -.9))],
    [((-.6, -.7), (-.6, .7)), ((-.6, .7), (.6, -.7)), ((.6, -.7), (.6, .7)), ((.6, .7), (-.6, -.7))],
    [((-.2, .9), (-.5, .1)), ((-.5, .1), (.4, .3)), ((.4, .3), (.1, -.9))],
    [((0, 1), (.7, .25)), ((.7, .25), (-.6, -.95)), ((0, 1), (-.7, .25)), ((-.7, .25), (.6, -.95))],
    [((-.5, .8), (.6, .5)), ((.6, .5), (.2, -.1)), ((.2, -.1), (-.6, .1)), ((-.6, .1), (-.5, .8)), ((.2, -.1), (.5, -.9))],
    [((-.5, -.9), (-.3, .9)), ((-.3, .9), (.5, .4)), ((.5, .4), (-.4, 0)), ((-.4, 0), (.5, -.8))],
    [((.5, .7), (-.4, .6)), ((-.4, .6), (-.5, -.6)), ((-.5, -.6), (.5, -.5)), ((.5, -.5), (.4, .1)), ((.4, .1), (-.1, 0))],
]
def rune(T, strokes, s, name):
    for a, b in strokes:
        a, b = Vector((*a, 0)) * s, Vector((*b, 0)) * s; d = (b - a).normalized(); w = Vector((-d.y, d.x, 0)) * .085; a, b = a - d * .06, b + d * .06
        hull(name, [T @ (p + q + Vector((0, 0, z))) for p in (a, b) for q in (w, -w) for z in (-.15, .07)])

def portal(ang, active):
    x, z = polar(PORTAL_R, ang); T0 = at(x, z, facing(x, z))          # +Z local mira al centro
    T = T0 @ Matrix.Translation((0, BASE_H, 0)); D = 2.3; pw = 2.15; hw = OPEN_W / 2; px = hw + pw / 2
    L = lambda a, b, c: T @ Matrix.Translation((a, b, c))
    # base y escalones
    for i, w in ((-1, 6.9), (0, 6.9)): box(T0 @ Matrix.Translation((i * 6.95 + 3.48, BASE_H / 2 - .1, -.2)), (w, BASE_H + .2, 4.2), ch=.16)
    for s in range(3):
        h = BASE_H * (3 - s) / 3 - .02; zc = 1.9 + s * 1.15 + .55; cuts = [-3.6, rng.uniform(-1.9, -.8), rng.uniform(.8, 1.9), 3.6]
        for a, b in zip(cuts, cuts[1:]): box(T0 @ Matrix.Translation(((a + b) / 2, h / 2 - .15, zc)), (b - a - .06, h + .3, 1.3), ch=.12)
    for s in (-1, 1):                                                  # rampas de los costados
        c = [(s * 4.45 + (-.75 if not i & 1 else .75), (-.3 if not i & 2 else (BASE_H + .45 if not i & 4 else .75)), 1.7 if not i & 4 else 6.0) for i in range(8)]
        block([T0 @ Vector(p) for p in c], ch=.18)
        # pilares
        box(L(s * px, .35, 0), (pw + .8, .9, D + .9)); y = .8; hs = [1.35, 1.2, 1.3, 1.2]; k = (SPRING - .95 - .8) / sum(hs)
        for h in hs: box(L(s * px + rng.uniform(-.05, .05), y + h * k / 2, 0), (pw + rng.uniform(-.1, .14), h * k - .05, D + rng.uniform(-.1, .1)), ch=.17); y += h * k
        box(L(s * px, SPRING - .48, 0), (pw + .95, .95, D + .8), ch=.17)
    # dovelas del arco y clave
    n, rin, rout = 7, hw, hw + 2.25; spans = [1, 1, 1, 1.12, 1, 1, 1]; tot = sum(spans); a = 0
    for i, sp in enumerate(spans):
        a0, a1 = math.pi * a / tot, math.pi * (a + sp) / tot; a += sp; key = i == 3; e = .008
        r0, r1, dz = (rin - .22, rout + .75, D / 2 + .28) if key else (rin, rout + rng.uniform(-.08, .1), D / 2 + rng.uniform(-.05, .08))
        c = []
        for j in range(8):
            t = (a0 + e) if not j & 1 else (a1 - e)
            if key and j & 2: t += (-.05 if not j & 1 else .05)
            r = r1 if j & 2 else r0; c.append(L(0, SPRING, 0) @ Vector((math.cos(t) * r, math.sin(t) * r, dz if j & 4 else -dz)))
        block(c, ch=.2)
        am = (a0 + a1) / 2; rm = (r0 + r1) / 2 + (.1 if key else .05)
        for face in ((1,) if not active else (1, -1)):
            Tr = L(math.cos(am) * rm, SPRING + math.sin(am) * rm, face * (dz + .02)) @ Matrix.Rotation(0 if face > 0 else math.pi, 4, "Y") @ Matrix.Rotation((am - math.pi / 2) * face, 4, "Z")
            rune(Tr, RUNES[i], .85 if key else .58, "RunasActivas" if active else "RunasApagadas")
    # hiedra
    f = D / 2 + .3
    vine(L(px + .2, SPRING - .1, f + .1), 5.2, .45, .62); vine(L(-px - .1, SPRING - .1, f + .1), 5.6, .45, .62)
    nz = (T.to_3x3() @ Vector((0, 0, 1))).normalized()                 # y otra acostada sobre el arco
    for i in range(46):
        t = math.radians(rng.uniform(18, 68)); r = rout + rng.uniform(-.75, .22) * (1 - abs(t - .75) * .6); out = T.to_3x3() @ Vector((math.cos(t), math.sin(t), 0))
        front = r < rout; c = L(math.cos(t) * r, SPRING + math.sin(t) * r, (D / 2 + .22) if front else rng.uniform(-.6, D / 2 + .1)) @ Vector()
        leaf(rng.choice(("Hiedra1", "Hiedra2")), c, ((nz if front else out) + Vector([rng.uniform(-.3, .3) for _ in range(3)])).normalized(),
             (T.to_3x3() @ Vector((rng.uniform(-.8, .8), 1, .01))).normalized(), rng.uniform(.5, .8))
    # interior: arco relleno
    arch = [(-hw - .3, 0), (hw + .3, 0)] + [((hw + .3) * math.cos(t), SPRING + (hw + .3) * math.sin(t)) for t in np.linspace(0, math.pi, 19)]
    if active:
        m = mesh("EnergiaFondo")
        m.face([L(a, b, .12) @ Vector() for a, b in arch]); m.face([L(a, b, -.12) @ Vector() for a, b in arch[::-1]])
    else:
        A = Polygon(arch); pts = [(rng.uniform(-4, 4), rng.uniform(-.5, 10.5)) for _ in range(15)]
        for _ in range(12):                            # piedras de tamaño parejo
            v = Voronoi(pts + [(-60, 0), (60, 0), (0, 80), (0, -80)]); q = []
            for i in range(len(pts)):
                p = Polygon([v.vertices[j] for j in v.regions[v.point_region[i]]]).intersection(A); q.append((p.centroid.x, p.centroid.y) if not p.is_empty else pts[i])
            pts = q
        for i in range(len(pts)):
            p = Polygon([v.vertices[j] for j in v.regions[v.point_region[i]]]).intersection(A).buffer(-.05, join_style=2)
            if p.is_empty or p.geom_type != "Polygon": continue
            d = rng.uniform(.25, .5); t = p.buffer(-.16, join_style=2)
            if t.geom_type != "Polygon" or t.is_empty: t = p
            hull("Sello" + rng.choice("12"), [L(a, b, zz) @ Vector() for a, b in p.exterior.coords[:-1] for zz in (-.3, d - .16)] + [L(a, b, d) @ Vector() for a, b in t.exterior.coords[:-1]])
        m = mesh("Junta"); m.face([L(a, b, .02) @ Vector() for a, b in arch]); m.face([L(a, b, -.25) @ Vector() for a, b in arch[::-1]])
    # colisiones: base, rampa sobre los escalones, pilares y (si está cerrado) el sello
    yaw = facing(x, z); W = lambda a, b, c: tuple(T0 @ Vector((a, b, c)))
    col(*W(0, BASE_H / 2, -.2), 13.9, BASE_H, 4.2, yaw)
    run, th = 3.9, 1.0; pit = math.atan2(BASE_H, run); mid = Vector((0, BASE_H / 2, 1.85 + run / 2)) - Vector((0, math.cos(pit), math.sin(pit))) * th / 2
    col(*W(*mid), 7.2, th, math.hypot(run, BASE_H), yaw, pit)
    for s in (-1, 1):
        col(*W(s * px, BASE_H + 5.6, 0), pw + .3, 11.2, D, yaw); col(*W(s * 4.45, (BASE_H + .45) / 2, 3.6), 1.5, BASE_H + .45, 4.2, yaw)
    if not active: col(*W(0, BASE_H + 5, 0), OPEN_W, 10, .8, yaw)
    return T

def swirl():
    """remolino: brazos en espiral que el juego hace girar. Se apoya en el origen, mirando a +Z"""
    for name, arms, r0, r1, turn, w, zz, seed in (("EnergiaA", 5, .9, 5.0, 2.5, .62, .2, 1), ("EnergiaB", 6, 1.7, 5.05, 1.9, .34, .28, 2)):
        m, g = mesh(name), random.Random(seed)
        for k in range(arms):
            base = 2 * math.pi * k / arms + g.uniform(-.25, .25); a, b = r0 * g.uniform(.85, 1.3), r1 * g.uniform(.9, 1); N = 16; pts = []
            for i in range(N + 1):
                t = i / N; r = a + (b - a) * t; th = base + turn * t ** .8; ww = w * math.sin(math.pi * min(1, t * 1.02)) ** .7 * (.5 + .8 * t)
                pts.append((Vector((math.cos(th) * (r - ww), math.sin(th) * (r - ww), 0)), Vector((math.cos(th) * (r + ww), math.sin(th) * (r + ww), 0))))
            for (a0, b0), (a1, b1) in zip(pts, pts[1:]):
                for sg in (1, -1):
                    q = [p + Vector((0, 0, zz * sg)) for p in (a0, b0, b1, a1)]; m.face(q if sg > 0 else q[::-1])

# ---------- alrededor ----------
def walls():
    """muro bajo y roto: cada tramo es (desde, hasta) en grados y la altura en hileras en cada punta"""
    for a0, a1, h0, h1 in ((-9, 9, 2, 2), (37, 66, 3.4, 2), (68, 100, 3.2, 3.4), (101, 128, 2.4, 1.6), (129, 154, 1.7, .8),
                           (-60, -37, 2, 3.2), (-76, -62, 2.6, 1.6), (-125, -94, 1.6, 3.6), (-154, -127, .8, 1.9)):
        r = 33.3; bl, bh, bd = 3.0, 1.3, 1.7; n = max(1, round(math.radians(a1 - a0) * r / bl)); tops = []
        for row in range(4):
            off = .5 if row % 2 else 0
            for i in range(n + (1 if off else 0)):
                u0, u1 = max(0, (i - off) / n), min(1, (i + 1 - off) / n)
                if u1 - u0 < .2 / n: continue
                um = (u0 + u1) / 2; want = h0 + (h1 - h0) * um + .55 * math.sin(um * 11 + a0)
                if row and row + .5 > want: continue
                ang = a0 + (a1 - a0) * um; x, z = polar(r + rng.uniform(-.08, .08), ang); w = math.radians((a1 - a0) * (u1 - u0)) * r - .07
                box(at(x, z, facing(x, z) + rng.uniform(-.03, .03), bh * (row + .5)), (w, bh - .05, bd + rng.uniform(-.12, .12)), ch=.17); tops.append((ang, row))
        for i in range(n):
            am = a0 + (a1 - a0) * (i + .5) / n; hh = max([t[1] for t in tops if abs(t[0] - am) < (a1 - a0) / n], default=0) + 1; x, z = polar(r, am)
            col(x, bh * hh / 2, z, bl + .1, bh * hh, bd, facing(x, z))
        x, z = polar(r - 1, (a0 + a1) / 2 + rng.uniform(-6, 6))
        if h0 + h1 > 4: vine(at(x, z, facing(x, z), 2.4), 2.2, .7, .6)

def column(x, z, h, broken, r=1.05):
    T = at(x, z, rng.uniform(0, 1)); box(T @ Matrix.Translation((0, .35, 0)), (3.3, .8, 3.3)); prism(T, 8, 1.45, 1.25, .7, 1.4); y = 1.4
    while y < h - .3:
        s = min(rng.uniform(2.2, 3.0), h - y); last = y + s >= h - .3
        prism(T, 8, r, r * .97, y, y + s - .04, ch=.12, tilt=.35 if broken and last else 0); y += s
    if not broken: prism(T, 8, 1.1, 1.5, h, h + .6); box(T @ Matrix.Translation((0, h + .95, 0)), (3.4, .75, 3.4))
    col(x, h / 2, z, 2.2, h, 2.2); col(x, .37, z, 3.3, .75, 3.3)

def pedestal(x, z):
    T = at(x, z, facing(x, z)); box(T @ Matrix.Translation((0, .3, 0)), (3.4, .7, 3.0)); box(T @ Matrix.Translation((0, .85, 0)), (3.0, .5, 2.6))
    box(T @ Matrix.Translation((0, 2.55, 0)), (2.4, 3.0, 2.0)); box(T @ Matrix.Translation((0, 4.3, 0)), (3.2, .7, 2.8)); col(x, 2.3, z, 3, 4.6, 2.6, facing(x, z))

def bench(x, z, yaw):
    T = at(x, z, yaw)
    for s in (-1, 1): box(T @ Matrix.Translation((s * 2.2, .65, 0)), (.9, 1.4, 1.7))
    box(T @ Matrix.Translation((0, 1.6, 0)), (6.4, .6, 2.2), ch=.16); col(x, .95, z, 6.4, 1.9, 2.2, yaw)

def brazier(x, z):
    T = at(x, z)
    for k in range(3):
        a = 2.094 * k; box(T @ Matrix.Rotation(a, 4, "Y") @ Matrix.Translation((0, .8, .75)) @ Matrix.Rotation(-.25, 4, "X"), (.35, 1.8, .35), "Hierro", .04, .01)
    prism(T, 10, .75, 1.6, 1.5, 2.3, "Bronce"); prism(T, 10, 1.75, 1.75, 2.3, 2.65, "Bronce"); prism(T, 10, 1.35, .7, 2.6, 2.95, "Brasas")
    col(x, 1.3, z, 2.6, 2.6, 2.6)

def side_arch(ang):
    x, z = polar(33.2, ang); T = at(x, z, facing(x, z)); w = 2.3
    for s in (-1, 1):
        y = 0
        for h in (1.7, 1.5, 1.6, 1.4): box(T @ Matrix.Translation((s * (w + .95), y + h / 2, 0)), (1.9, h - .05, 1.9), ch=.16); y += h
        box(T @ Matrix.Translation((s * (w + .95), y + .3, 0)), (2.5, .6, 2.4)); col(*(T @ Vector((s * (w + .95), 3.4, 0))), 1.9, 6.8, 1.9, facing(x, z))
    for i in range(7):
        a0, a1 = math.pi * i / 7 + .01, math.pi * (i + 1) / 7 - .01
        block([T @ Vector((math.cos(a1 if j & 1 else a0) * (w + (1.7 if j & 2 else 0)), 6.8 + math.sin(a1 if j & 1 else a0) * (w + (1.7 if j & 2 else 0)), .85 if j & 4 else -.85)) for j in range(8)], ch=.17)
    vine(T @ Matrix.Translation((1.4, 10.4, 1.0)), 3.2, .7, .6)

def props():
    column(23.5, 19, 9.2, False); column(-22.5, 18, 4.6, True); column(12.5, -30, 6.0, True); column(-12.5, -30, 6.4, True)
    pedestal(29.3, 10.5); pedestal(29.3, -9.5)         # a los costados del cartel de récords
    brazier(27, -15.5); brazier(-28, -14.5)
    bench(-26.5, 13.2, facing(-26.5, 13.2)); bench(-20.5, -20.5, facing(-20.5, -20.5))
    side_arch(-85)
    bush(19, 22.5, 1.7); bush(-19, 22.3, 1.8); bush(30.2, 5.2, 1.0)
    for x, z, s, yaw in ((10.5, -24.5, (4.4, 1.9, 2.0), .9), (-18.3, 16.2, (3.4, 1.7, 1.8), -.6), (-16.2, 17.6, (2, 1.4, 1.6), .5), (21, 16, (1.6, 1.0, 1.2), .3),
                         (24.5, -21, (1.6, 1.1, 1.3), .7), (22.6, -23, (1.3, .9, 1.1), .2), (15.5, 10.5, (1.2, .7, 1.0), .4), (-29.5, 8.3, (1.5, .9, 1.2), .9)):
        box(at(x, z, yaw, s[1] / 2 - .1) @ Matrix.Rotation(rng.uniform(-.12, .12), 4, "Z"), s, ch=.22, jit=.12)
        if s[0] > 3: col(x, s[1] / 2 - .1, z, *s, yaw)

floor(); emblem(); grass(); body()
P_ON = portal(PORTAL_A, True); P_OFF = portal(-PORTAL_A, False)
swirl(); walls(); props()

# ---------- exportar ----------
bpy.ops.wm.read_factory_settings(use_empty=True)
root = bpy.data.objects.new("Lobby", None); bpy.context.scene.collection.objects.link(root); total = 0; objs = {}
for name, m in M.items():
    me = bpy.data.meshes.new(name); me.from_pydata(m.v, [], m.f); me.update()
    if name in ("Cuerpo", "Fuste"): me.uv_layers.new(name="UVMap").data.foreach_set("uv", [c for uv in m.uv for c in uv])
    me.materials.append(bpy.data.materials.new(name)); ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob); ob.parent = root; objs[name] = ob
    t = sum(len(p.vertices) - 2 for p in me.polygons); total += t; print("TRIS", name, t)
    assert t < 20000, f"{name}: Roblox no importa mallas de más de 20000 triángulos"
print("TRIS total", total, "| colisiones", len(COL))
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "lobby.glb"), export_format="GLB", export_yup=True)

# El juego pone los portales y las colisiones con estos números
n = lambda v: f"{v:.3f}".rstrip("0").rstrip(".").replace("-0", "0") if abs(v) < .0005 else f"{v:.3f}".rstrip("0").rstrip(".")
def spot(T): p = T.translation; return f"CFrame.new({n(p.x)}, {n(p.y)}, {n(p.z)}) * CFrame.Angles(0, {n(facing(p.x, p.z))}, 0)"
with open(os.path.join(OUT, "LobbyLayout.luau"), "w") as f:
    f.write("--!strict\n-- Generado por assets/models/lobby/kit_lobby.py: no editar a mano.\n-- Medidas respecto del centro del piso del lobby. En los portales, +Z local mira al centro.\n\n"
            "export type Box = { x: number, y: number, z: number, w: number, h: number, d: number, yaw: number, pitch: number }\n\nlocal LobbyLayout = {\n")
    f.write(f"\tSides = {SIDES},\n\tRadius = {n(R)},\n\tPortalWidth = {n(OPEN_W)},\n\tPortalSpring = {n(SPRING)}, -- altura donde arranca el arco\n")
    f.write(f"\tActivePortal = {spot(P_ON)},\n\tSealedPortal = {spot(P_OFF)},\n\tBraziers = {{ Vector3.new(27, 2.9, -15.5), Vector3.new(-28, 2.9, -14.5) }},\n")
    f.write("\tBoxes = {\n" + "".join("\t\t{ x = %s, y = %s, z = %s, w = %s, h = %s, d = %s, yaw = %s, pitch = %s },\n" % tuple(map(n, c)) for c in COL) + "\t} :: { Box },\n}\n\nreturn LobbyLayout\n")

if len(ARGS) > 1:
    exec(open(ARGS[1]).read())
