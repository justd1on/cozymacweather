# Christmas houses (Cottage, Log Cabin, Little Cabin): one model, one style, three colourings.
# Run inside Blender with assets/blender/houses_xmas.blend open (scene "House"):
#   exec(open(".../scripts/make_xmas_houses.py").read())
# It builds the detail into the collection "Xmas" over the base house (walls, roof, door, window, chimney stay
# where they were: the app cuts the door at pixels 172–282 × 455–702 and uses the anchors in world.json).
import bpy, bmesh, math, random
from mathutils import Vector, noise

D = bpy.data
scene = D.scenes["House"]
bpy.context.window.scene = scene
INK = D.materials["Ink"]
BASE = D.materials["HouseWall"]

C = D.collections.get("Xmas") or D.collections.new("Xmas")
if C.name not in scene.collection.children:
    scene.collection.children.link(C)
for o in list(C.objects):
    D.objects.remove(o)

# ---------- materials (toon: the house's own ramp shader, other colours) ----------
def toon(name, dark, mid, light):
    m = D.materials.get(name) or BASE.copy()
    m.name = name
    r = next(n for n in m.node_tree.nodes if n.type == "VALTORGB").color_ramp
    for e, c in zip(r.elements, (dark, mid, light)):
        e.color = (*c, 1)
    return m

def tri(name, c):
    return toon(name, tuple(x * 0.55 for x in c), c, tuple(min(1, x * 1.12) for x in c))

def glow(name, c, s=1.0):
    m = D.materials.get(name) or D.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    e = nt.nodes.new("ShaderNodeEmission")
    e.inputs[0].default_value = (*c, 1)
    e.inputs[1].default_value = s
    o = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(e.outputs[0], o.inputs[0])
    return m

tri("Trim", (0.93, 0.9, 0.82))
tri("HouseRoof", (0.36, 0.17, 0.08)) # the roof's wooden underside, seen at the gable
tri("Accent", (0.12, 0.33, 0.2))
tri("Fir", (0.10, 0.36, 0.17))
tri("Berry", (0.78, 0.06, 0.07))
toon("Ice", (0.55, 0.75, 0.92), (0.78, 0.9, 1.0), (0.92, 0.97, 1.0))
tri("Cord", (0.08, 0.16, 0.09))
tri("Iron", (0.16, 0.15, 0.17))
tri("StoneB", (0.55, 0.55, 0.6))
glow("BulbR", (1, 0.12, 0.1))
glow("BulbG", (0.15, 0.9, 0.3))
glow("BulbB", (0.2, 0.5, 1))
glow("BulbY", (1, 0.8, 0.2))
glow("Warm", (1, 0.72, 0.32))

# ---------- helpers ----------
def grab(name):
    o = bpy.context.active_object
    o.name = name
    for cc in list(o.users_collection):
        cc.objects.unlink(o)
    C.objects.link(o)
    return o

def outline(o, t, mat):
    o.data.materials.clear()
    o.data.materials.append(D.materials[mat])
    o.data.materials.append(INK)
    if t:
        m = o.modifiers.new("Outline", "SOLIDIFY")
        m.thickness = t; m.offset = 1; m.use_flip_normals = True; m.material_offset = 1; m.use_rim = False
    return o

def cube(name, loc, sc, mat, t=-0.01, bev=0.004, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = grab(name)
    o.scale = sc
    bpy.ops.object.transform_apply(scale=True)
    if bev:
        b = o.modifiers.new("Bevel", "BEVEL"); b.width = bev; b.segments = 2; b.limit_method = "ANGLE"
    return outline(o, t, mat)

def sphere(name, loc, r, mat, t=-0.008, sc=(1, 1, 1)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=12, ring_count=8, radius=r, location=loc)
    o = grab(name)
    o.scale = sc
    for p in o.data.polygons:
        p.use_smooth = True
    return outline(o, t, mat)

def blobs(name, specs, mat, voxel=0.016, t=-0.016, smooth=True, extra=None):
    """Spheres (centre, radii) melted into one lumpy shape (snow, fir), with one outline."""
    parts = []
    for loc, sc in specs:
        bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, radius=1, location=loc)
        s = bpy.context.active_object
        s.scale = sc
        parts.append(s)
    if extra:
        parts.append(extra)
    bpy.ops.object.select_all(action="DESELECT")
    for s in parts:
        s.select_set(True)
    # (the joined mesh lives in the active part's space: unscaled, or the voxels would be tiny — millions of them)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    bpy.context.view_layer.objects.active = parts[-1] if extra else parts[0]
    bpy.ops.object.join()
    o = grab(name)
    o.modifiers.clear()
    r = o.modifiers.new("R", "REMESH"); r.mode = "VOXEL"; r.voxel_size = voxel
    bpy.ops.object.modifier_apply(modifier="R")
    if smooth:
        m = o.modifiers.new("S", "SMOOTH"); m.factor = 0.8; m.iterations = 5
        bpy.ops.object.modifier_apply(modifier="S")
    for p in o.data.polygons:
        p.use_smooth = smooth
    return outline(o, t, mat)

def fir_rope(name, pts, thick=0.036, seed=1):
    random.seed(seed)
    specs = []
    for a, b in zip(pts, pts[1:]):
        n = max(1, int((b - a).length / (thick * 0.7)))
        for k in range(n):
            p = a + (b - a) * (k / n) + Vector([random.uniform(-1, 1) * thick * 0.25 for _ in range(3)])
            r = thick * random.uniform(0.75, 1.05)
            specs.append((p, (r, r, r)))
    return blobs(name, specs, "Fir", voxel=0.012, t=-0.009, smooth=False)

def poly_curve(name, pts, r, mat):
    cu = D.curves.new(name, "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = r; cu.bevel_resolution = 1
    sp = cu.splines.new("POLY"); sp.points.add(len(pts) - 1)
    for p, q in zip(sp.points, pts):
        p.co = (*q, 1)
    o = D.objects.new(name, cu)
    C.objects.link(o)
    o.data.materials.append(D.materials[mat])
    return o

def hide(*names):
    for n in names:
        if n in D.objects:
            D.objects[n].hide_render = True; D.objects[n].hide_viewport = True

hide("Plank1", "Plank2", "Plank3", "Plank4", "RoofSnow", "Wreath", "Sphere.001", *[f"Drip{i}" for i in range(9)])

# ---------- roof: no end caps (the gable shows), a dark shingle edge ----------
roof = D.objects["Roof"]
if len(roof.data.polygons) > 2:
    bm = bmesh.new(); bm.from_mesh(roof.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if abs(f.normal.x) > 0.9 or f.normal.z < -0.9], context="FACES_ONLY")
    bm.to_mesh(roof.data); bm.free()

# ---------- walls: board and batten, white corner boards, a frieze ----------
FY = -0.75
x = -0.93; i = 0
while x < 0.95:
    if not (-0.70 < x < -0.20):
        if 0.12 < x < 0.84:  # under and over the window
            cube(f"BattenFl{i}", (x, FY - 0.009, 0.22), (0.04, 0.018, 0.26), "HousePlank", t=-0.014, bev=0.006)
            cube(f"BattenFh{i}", (x, FY - 0.009, 1.06), (0.04, 0.018, 0.2), "HousePlank", t=-0.014, bev=0.006)
        else:
            cube(f"BattenF{i}", (x, FY - 0.009, 0.62), (0.04, 0.018, 1.06), "HousePlank", t=-0.014, bev=0.006)
    x += 0.17; i += 1
y = -0.58
while y < 0.7:
    cube(f"BattenS{i}", (1.009, y, 0.62), (0.018, 0.04, 1.06), "HousePlank", t=-0.014, bev=0.006)
    y += 0.17; i += 1
for cx_, cy_ in [(-1, -0.75), (1, -0.75), (1, 0.75)]:
    cube(f"Corner{cx_}{cy_}", (cx_, cy_, 0.63), (0.09, 0.09, 1.12), "Trim", t=-0.016, bev=0.006)
cube("FriezeF", (0, FY - 0.012, 1.13), (2.04, 0.025, 0.07), "Trim", t=-0.014, bev=0.006)

# ---------- stone footing ----------
random.seed(4)
x = -1.02
while x < 1.04:
    w = random.uniform(0.11, 0.17)
    cube(f"Cob{x:.2f}", (x + w / 2, -0.80, 0.045), (w - 0.015, 0.05, random.uniform(0.07, 0.095)), "StoneB", t=-0.01, bev=0.015)
    x += w
y = -0.78
while y < 0.78:
    w = random.uniform(0.11, 0.17)
    cube(f"CobS{y:.2f}", (1.05, y + w / 2, 0.045), (0.05, w - 0.015, random.uniform(0.07, 0.095)), "StoneB", t=-0.01, bev=0.015)
    y += w

# ---------- roof snow: one puffy blanket with lumps hanging over the eave (lifted over the door) ----------
B0 = Vector((0, -0.967, 1.15)); B1 = Vector((0, 0.018, 2.016))
along = (B1 - B0).normalized(); nrm = Vector((0, -0.651, 0.759)).normalized(); L = (B1 - B0).length
me = D.meshes.new("SnowSlab"); bm = bmesh.new()
NX, NV = 16, 5
g = {}
for k, off in enumerate([0.0, 0.19]):
    for a in range(NX + 1):
        for b in range(NV + 1):
            u = -1.2 + 2.47 * a / NX; v = -0.07 + (L + 0.10) * b / NV
            p = Vector((u, 0, 0)) + B0 + along * v + nrm * off
            if k == 1:
                p += nrm * (0.03 * noise.noise(Vector((u * 2.3, v * 2.1, 0.5))))
            g[(k, a, b)] = bm.verts.new(p)
def quad(*ks): bm.faces.new([g[k] for k in ks])
for a in range(NX):
    for b in range(NV):
        quad((1, a, b), (1, a + 1, b), (1, a + 1, b + 1), (1, a, b + 1)); quad((0, a, b), (0, a, b + 1), (0, a + 1, b + 1), (0, a + 1, b))
for a in range(NX):
    quad((0, a, 0), (0, a + 1, 0), (1, a + 1, 0), (1, a, 0)); quad((0, a, NV), (1, a, NV), (1, a + 1, NV), (0, a + 1, NV))
for b in range(NV):
    quad((0, 0, b), (1, 0, b), (1, 0, b + 1), (0, 0, b + 1)); quad((0, NX, b), (0, NX, b + 1), (1, NX, b + 1), (1, NX, b))
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
bm.to_mesh(me); bm.free()
slab = D.objects.new("SnowSlab", me); C.objects.link(slab)
bpy.context.view_layer.objects.active = slab
sub = slab.modifiers.new("Sub", "SUBSURF"); sub.levels = 2
bpy.ops.object.select_all(action="DESELECT"); slab.select_set(True)
bpy.ops.object.modifier_apply(modifier="Sub")

def over_door(x):  # 1 over the door, fading out either side
    a, b, f = -0.80, -0.10, 0.12
    if x < a - f or x > b + f: return 0.0
    if x < a: return (x - (a - f)) / f
    if x > b: return ((b + f) - x) / f
    return 1.0
edge0 = B0 + nrm * 0.10 - along * 0.07
random.seed(11)
specs = []
x = -1.1
while x < 1.2:
    r = random.uniform(0.07, 0.13)
    drop = random.uniform(0.02, 0.09) * (1 - 0.8 * over_door(x))
    specs.append(((x, edge0.y + 0.035, edge0.z - drop), (r * 1.5, 0.075, 0.075 + drop * 0.6)))
    x += r * 1.6
for t in [i / 9 for i in range(10)]:  # over the gable's edge
    p = B0 + along * (t * L) + nrm * 0.10
    r = random.uniform(0.06, 0.1)
    specs.append(((1.2, p.y, p.z - 0.05 - random.uniform(0, 0.04)), (0.075, r * 1.5, 0.08)))
snow = blobs("SnowRoof", specs, "HouseSnow", voxel=0.018, t=-0.022, extra=slab)
for v in snow.data.vertices:  # keep the left end inside the picture
    if v.co.x < -1.08:
        v.co.x = -1.08 + (v.co.x + 1.08) * 0.55
    if v.co.x > 1.12: # and the gable end
        v.co.x = 1.12 + (v.co.x - 1.12) * 0.45
    if v.co.y < -0.9 and v.co.z < 1.2:
        k = over_door(v.co.x)
        if k > 0:
            v.co.z = 1.2 - (1.2 - v.co.z) * (1 - 0.6 * k)
back = snow.copy(); back.data = snow.data; back.name = "SnowBack"; C.objects.link(back)
back.scale = (0.97, -0.8, 1); back.location.z = -0.08  # the far slope: only its edge shows, at the gable

# ---------- gable: round warm attic window, trim ----------
cz = 1.48
bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=0.15, depth=0.02, location=(1.012, 0, cz), rotation=(0, math.pi / 2, 0))
outline(grab("AtticGlass"), 0, "Warm")
bpy.ops.mesh.primitive_torus_add(major_radius=0.165, minor_radius=0.028, major_segments=32, minor_segments=8, location=(1.02, 0, cz), rotation=(0, math.pi / 2, 0))
outline(grab("AtticFrame"), -0.012, "Trim")
cube("AtticBarV", (1.025, 0, cz), (0.02, 0.022, 0.3), "Trim", t=-0.008)
cube("AtticBarH", (1.025, 0, cz), (0.02, 0.3, 0.022), "Trim", t=-0.008)
for sgn in (-1, 1):
    a = Vector((1.17, -0.91, 1.12)) if sgn < 0 else Vector((1.17, 0.72, 1.28)); b = Vector((1.17, 0, 1.9))
    cube(f"Barge{sgn}", (a + b) / 2, (0.04, (b - a).length, 0.08), "Trim", t=-0.012, rot=(math.atan2((b - a).z, (b - a).y), 0, 0))

# ---------- string lights on the snow's edge and the gable (none in front of the door) ----------
COLS = ["BulbR", "BulbY", "BulbG", "BulbB"]
bulbs = []
def string(P0, P1, n, sag, name, skip=None):
    pts = []
    for k in range(n):
        a = P0 + (P1 - P0) * (k / n); c = P0 + (P1 - P0) * ((k + 1) / n)
        sg = 0 if skip and skip[0] < (a.x + c.x) / 2 < skip[1] else sag
        for t in [i / 8 for i in range(9)]:
            pts.append(tuple(a + (c - a) * t - Vector((0, 0, sg * 4 * t * (1 - t)))))
        for t in (0.25, 0.75):
            p = a + (c - a) * t - Vector((0, 0, sg * 4 * t * (1 - t)))
            if skip and skip[0] < p.x < skip[1]:
                continue
            bulbs.append((p, COLS[len(bulbs) % 4]))
    poly_curve(name, pts, 0.008, "Cord")
string(Vector((-1.1, -1.16, 1.23)), Vector((1.2, -1.16, 1.23)), 8, 0.045, "CordFront", skip=(-0.78, -0.12))
R0 = Vector((1.21, -0.93, 1.08)); RR = Vector((1.21, 0.0, 1.86)); R1 = Vector((1.21, 0.62, 1.34))
string(R0, RR, 3, 0.035, "CordRake1"); string(RR, R1, 3, 0.035, "CordRake2")
for i, (p, c) in enumerate(bulbs):
    sphere(f"Bulb{i}", p - Vector((0, 0, 0.04)), 1, c, t=-0.3, sc=(0.032, 0.032, 0.046))
    bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.016, depth=0.026, location=p - Vector((0, 0, 0.006)))
    grab(f"BulbCap{i}").data.materials.append(D.materials["Cord"])

# icicles (not over the door)
random.seed(3)
x = -1.05; i = 0
while x < 1.1:
    Lc = random.uniform(0.06, 0.16)
    if not (-0.85 < x < -0.05):
        bpy.ops.mesh.primitive_cone_add(vertices=8, radius1=0.022, radius2=0.0, depth=Lc, location=(x, -1.06, 1.0 - Lc / 2), rotation=(math.pi, 0, 0))
        outline(grab(f"Icicle{i}"), -0.008, "Ice")
    x += random.uniform(0.13, 0.24); i += 1

# ---------- door: planks, iron straps, white arched frame, garland; a new wreath ----------
cx = -0.45; DY = -0.78
for dx in (-0.1, 0.0, 0.1):
    top = 0.78 + math.sqrt(0.2 ** 2 - dx ** 2) - 0.03
    cube(f"DoorLine{dx}", (cx + dx, DY - 0.003, (0.08 + top) / 2), (0.008, 0.006, top - 0.08), "Iron", t=0, bev=0)
for z in (0.22, 0.62):
    cube(f"Hinge{z}", (cx - 0.1, DY - 0.008, z), (0.17, 0.01, 0.03), "Iron", t=-0.006)
pts = [(cx - 0.235, DY - 0.01, 0.06), (cx - 0.235, DY - 0.01, 0.78)]
for k in range(1, 16):
    a = math.pi - math.pi * k / 16
    pts.append((cx + 0.235 * math.cos(a), DY - 0.01, 0.78 + 0.235 * math.sin(a)))
pts += [(cx + 0.235, DY - 0.01, 0.78), (cx + 0.235, DY - 0.01, 0.06)]
fr = poly_curve("DoorFrame", pts, 0.032, "Trim")
bpy.ops.object.select_all(action="DESELECT"); fr.select_set(True); bpy.context.view_layer.objects.active = fr
bpy.ops.object.convert(target="MESH")
outline(bpy.context.active_object, -0.012, "Trim")
gp = ([Vector((cx - 0.29, DY - 0.05, 0.46))]
      + [Vector((cx + 0.27 * math.cos(math.pi - math.pi * k / 18), DY - 0.05, 0.78 + 0.27 * math.sin(math.pi - math.pi * k / 18))) for k in range(19)]
      + [Vector((cx + 0.29, DY - 0.05, 0.46))])
fir_rope("GarlandDoor", gp, 0.036, seed=2)
for i, p in enumerate(gp[1::3]):
    sphere(f"BerryD{i}", p + Vector((0.01, -0.035, -0.01)), 0.015, "Berry")
for i, p in enumerate(gp[::4]):
    sphere(f"GBulbD{i}", p + Vector((0, -0.04, -0.025)), 0.016, COLS[(i + 1) % 4], t=-0.005, sc=(1, 1, 1.3))
wc = Vector((cx, DY - 0.04, 0.70))
fir_rope("WreathN", [wc + Vector((0.105 * math.cos(2 * math.pi * k / 20), 0, 0.105 * math.sin(2 * math.pi * k / 20))) for k in range(21)], 0.042, seed=9)
for k in range(7):
    a = 2 * math.pi * k / 7 + 0.3
    sphere(f"BerryW{k}", wc + Vector((0.105 * math.cos(a), -0.045, 0.105 * math.sin(a))), 0.017, "Berry")
sphere("BowN1", wc + Vector((-0.04, -0.06, -0.095)), 0.035, "Berry", sc=(1.2, 0.5, 0.8))
sphere("BowN2", wc + Vector((0.04, -0.06, -0.095)), 0.035, "Berry", sc=(1.2, 0.5, 0.8))
sphere("BowN3", wc + Vector((0, -0.07, -0.095)), 0.02, "Berry", t=-0.006)

# ---------- window: shutters with a tree cut-out, a flower box of fir and berries ----------
for nm, x0 in (("L", 0.07), ("R", 0.89)):
    cube(f"Shutter{nm}", (x0, -0.79, 0.66), (0.15, 0.025, 0.5), "Accent", t=-0.012)
    for z in (0.50, 0.56, 0.62):
        cube(f"Louver{nm}{z}", (x0, -0.805, z), (0.11, 0.01, 0.012), "Iron", t=0, bev=0)
    bm = bmesh.new()
    bm.faces.new([bm.verts.new(v) for v in [(-0.04, 0, -0.05), (0.04, 0, -0.05), (0, 0, 0.06)]])
    tm = D.meshes.new(f"Tree{nm}"); bm.to_mesh(tm); bm.free()
    to = D.objects.new(f"Tree{nm}", tm); C.objects.link(to); to.location = (x0, -0.806, 0.78)
    outline(to, 0, "Iron")
cube("Box", (0.48, -0.86, 0.34), (0.58, 0.12, 0.11), "Accent", t=-0.012)
random.seed(8)
blobs("Sprigs", [((0.22 + 0.52 * k / 13, -0.86 + random.uniform(-0.03, 0.03), 0.43 + random.uniform(0, 0.05)), (0.05, 0.04, 0.07)) for k in range(14)],
      "Fir", voxel=0.014, t=-0.01, smooth=False)
for k in range(6):
    sphere(f"BerryB{k}", (0.26 + 0.09 * k + random.uniform(-0.02, 0.02), -0.91, 0.44 + random.uniform(0, 0.05)), 0.017, "Berry")
blobs("BoxSnow", [((0.30 + 0.09 * k, -0.86, 0.47 + random.uniform(0, 0.03)), (0.07, 0.05, 0.03)) for k in range(5)], "HouseSnow", voxel=0.012, t=-0.01)

# ---------- wall lantern, doorstep, snow drifts ----------
lx = -0.08
cube("LanternArm", (lx, -0.80, 0.86), (0.02, 0.08, 0.02), "Iron", t=-0.006)
cube("LanternTop", (lx, -0.84, 0.80), (0.10, 0.10, 0.025), "Iron", t=-0.008)
cube("LanternGlass", (lx, -0.84, 0.72), (0.075, 0.075, 0.13), "Warm", t=-0.008, bev=0.002)
cube("LanternBase", (lx, -0.84, 0.645), (0.09, 0.09, 0.02), "Iron", t=-0.008)
for dx in (-0.038, 0.038):
    cube(f"LanternBar{dx}", (lx + dx, -0.88, 0.72), (0.008, 0.008, 0.13), "Iron", t=0, bev=0)
cube("Step", (cx, -0.86, 0.035), (0.52, 0.16, 0.07), "StoneB", t=-0.012, bev=0.012)
random.seed(21)
spec = []
for x in [-1.0, -0.9, -0.82, 0.0, 0.18, 0.36, 0.54, 0.72, 0.88]:
    h = 0.06 if x in (-0.82, 0.0) else random.uniform(0.08, 0.13)
    spec.append(((x, -0.82, 0.0), (random.uniform(0.11, 0.15), 0.06, h)))
for y in [-0.5, -0.25, 0.0, 0.25, 0.5]:
    spec.append(((1.07, y, 0.0), (0.05, random.uniform(0.14, 0.2), random.uniform(0.08, 0.12))))
drift = blobs("Drift", spec, "HouseSnow", voxel=0.016, t=-0.016)
for v in drift.data.vertices: # sitting on the ground, nothing below it
    v.co.z = max(v.co.z, 0.0)

# ---------- chimney: brick courses, a puffy cap of snow (same top: the smoke starts there) ----------
hide("ChimneySnow")
ch = D.objects["Chimney"]; chx, chy = ch.location.x, ch.location.y
z = 1.70; row = 0
while z < 2.37:
    cube(f"Course{row}F", (chx, chy - 0.153, z), (0.3, 0.008, 0.01), "Trim", t=0, bev=0)
    cube(f"Course{row}S", (chx + 0.153, chy, z), (0.008, 0.3, 0.01), "Trim", t=0, bev=0)
    for k, off in enumerate((-0.075, 0.075) if row % 2 else (0.0,)):
        cube(f"Joint{row}F{k}", (chx + off, chy - 0.153, z + 0.037), (0.008, 0.008, 0.075), "Trim", t=0, bev=0)
        cube(f"Joint{row}S{k}", (chx + 0.153, chy + off, z + 0.037), (0.008, 0.008, 0.075), "Trim", t=0, bev=0)
    z += 0.075; row += 1
random.seed(31)
blobs("ChimneyCapSnow", [((chx + random.uniform(-0.1, 0.1), chy + random.uniform(-0.1, 0.1), 2.47), (0.12, 0.12, 0.045)) for _ in range(6)]
      + [((chx - 0.17, chy - 0.1, 2.43), (0.05, 0.06, 0.06)), ((chx + 0.05, chy - 0.19, 2.42), (0.07, 0.04, 0.07))],
      "HouseSnow", voxel=0.012, t=-0.014)

print("built", len(C.objects), "objects,", sum(len(o.data.vertices) for o in C.objects if o.type == "MESH"), "verts")

# ---------- the three houses: same model, own colours ----------
VARIANTS = {
    "house":       dict(wall=(0.55, 0.11, 0.08), batten=(0.40, 0.07, 0.05), accent=(0.12, 0.33, 0.2), door=(0.12, 0.30, 0.18)),  # Cottage: falu red
    "house_xmas2": dict(wall=(0.55, 0.27, 0.13), batten=(0.36, 0.16, 0.07), accent=(0.66, 0.10, 0.08), door=(0.62, 0.10, 0.08)),  # Log Cabin: wood
    "house_xmas3": dict(wall=(0.16, 0.38, 0.25), batten=(0.10, 0.27, 0.17), accent=(0.70, 0.12, 0.09), door=(0.55, 0.30, 0.12)),  # Little Cabin: green
}

def paint(v):
    tri("HouseWall", v["wall"]); tri("HousePlank", v["batten"]); tri("Accent", v["accent"]); tri("Door", v["door"])

def render_all(folder):
    """Renders every house at 900 × 900 into `folder` (cropped to the app's box afterwards: 19, 45, 835, 812)."""
    for name, v in VARIANTS.items():
        paint(v)
        scene.render.filepath = f"{folder}/{name}_full.png"
        bpy.ops.render.render(write_still=True)

def light_points():
    """Where the bulbs are in the cropped picture (fractions, y from the bottom), for world.json's twinkling lights."""
    from bpy_extras.object_utils import world_to_camera_view
    cam = scene.camera
    out = []
    for o in C.objects:
        if (o.name.startswith("Bulb") and not o.name.startswith("BulbCap")) or o.name.startswith("GBulbD"):
            p = world_to_camera_view(scene, cam, o.matrix_world.translation)
            px, py = p.x * 900, (1 - p.y) * 900
            out.append(([round((px - 19) / 816, 4), round((812 - py) / 767, 4)], o.data.materials[0].name[-1]))
    return out
