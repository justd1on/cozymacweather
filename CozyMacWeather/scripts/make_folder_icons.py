"""Christmas folder icons for Theme Studio's "Folder Themes", in the world objects' toon style (constant 3-step ramp
→ emission, Ink inverted-hull outline). Builds assets/blender/folders.blend and renders one PNG per motif.

    Blender -b --python scripts/make_folder_icons.py -- <render folder>
    python3 scripts/import_folder_icons.py <render folder>
"""
import bpy, bmesh, math, sys
from mathutils import Vector
from pathlib import Path

OUT = Path(sys.argv[sys.argv.index("--") + 1]) if "--" in sys.argv else Path("/tmp/folders")
ROOT = Path(__file__).resolve().parent.parent

# ---- materials (as in world.blend) ----
def toon(name, dark, mid, light):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree; nt.nodes.clear()
    d = nt.nodes.new("ShaderNodeBsdfDiffuse"); s2r = nt.nodes.new("ShaderNodeShaderToRGB")
    ramp = nt.nodes.new("ShaderNodeValToRGB"); em = nt.nodes.new("ShaderNodeEmission"); out = nt.nodes.new("ShaderNodeOutputMaterial")
    r = ramp.color_ramp; r.interpolation = "CONSTANT"
    r.elements[0].position = 0; r.elements[0].color = (*dark, 1)
    r.elements[1].position = 0.28; r.elements[1].color = (*mid, 1)
    e = r.elements.new(0.75); e.color = (*light, 1)
    nt.links.new(d.outputs[0], s2r.inputs[0]); nt.links.new(s2r.outputs[0], ramp.inputs[0])
    nt.links.new(ramp.outputs[0], em.inputs[0]); nt.links.new(em.outputs[0], out.inputs[0])
    return m

def flat(name, color, strength=1.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree; nt.nodes.clear()
    em = nt.nodes.new("ShaderNodeEmission"); out = nt.nodes.new("ShaderNodeOutputMaterial")
    em.inputs[0].default_value = (*color, 1); em.inputs[1].default_value = strength
    nt.links.new(em.outputs[0], out.inputs[0])
    return m

INK = flat("Ink", (0.045, 0.035, 0.07)); INK.use_backface_culling = True

def shade(t, k):  # dark / mid / light from a mid colour
    return (tuple(c * 0.62 for c in t), t, tuple(min(c * 1.12, 1) for c in t))

# ---- geometry ----
def fillet(pts, radii, n=8):
    out = []
    for i, p in enumerate(pts):
        r = radii[i] if isinstance(radii, (list, tuple)) else radii
        P = Vector(p); A = Vector(pts[i - 1]); B = Vector(pts[(i + 1) % len(pts)])
        if r <= 0: out.append(P); continue
        d1 = (A - P).normalized(); d2 = (B - P).normalized()
        th = d1.angle(d2)
        t = r / math.tan(th / 2)
        t = min(t, (A - P).length * 0.49, (B - P).length * 0.49)
        r = t * math.tan(th / 2)
        s = P + d1 * t; e = P + d2 * t
        c = P + (d1 + d2).normalized() * (r / math.sin(th / 2))
        a0 = math.atan2(s.y - c.y, s.x - c.x); a1 = math.atan2(e.y - c.y, e.x - c.x)
        da = a1 - a0
        while da > math.pi: da -= 2 * math.pi
        while da < -math.pi: da += 2 * math.pi
        for k in range(n + 1):
            a = a0 + da * k / n
            out.append(Vector((c.x + r * math.cos(a), c.y + r * math.sin(a))))
    return out

def slab(name, outline, y0, y1, mat, coll, ink=0.022, bevel=0.02):
    """A flat shape (x, z outline) extruded from y0 (front) to y1."""
    me = bpy.data.meshes.new(name); bm = bmesh.new()
    f = [bm.verts.new((p[0], y0, p[1])) for p in outline]
    b = [bm.verts.new((p[0], y1, p[1])) for p in outline]
    bm.faces.new(list(reversed(f))); bm.faces.new(b)
    n = len(outline)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((f[i], f[j], b[j], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4], ngon_method="EAR_CLIP")
    bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); coll.objects.link(ob)
    finish(ob, mat, ink, bevel)
    for p in ob.data.polygons: p.use_smooth = False
    return ob

def finish(ob, mat, ink=0.022, bevel=0.0):
    ob.data.materials.clear(); ob.data.materials.append(mat); ob.data.materials.append(INK)
    if bevel:
        bv = ob.modifiers.new("Bevel", "BEVEL"); bv.width = bevel; bv.segments = 3; bv.limit_method = "ANGLE"
    if ink:
        so = ob.modifiers.new("Ink", "SOLIDIFY"); so.thickness = -ink; so.use_flip_normals = True
        so.material_offset = 1; so.use_rim = False
    for p in ob.data.polygons: p.use_smooth = True

def prim(kind, name, coll, mat, loc, scale=(1, 1, 1), rot=(0, 0, 0), ink=0.018, **kw):
    getattr(bpy.ops.mesh, f"primitive_{kind}_add")(location=loc, rotation=rot, **kw)
    ob = bpy.context.active_object; ob.name = name; ob.scale = scale
    for c in ob.users_collection: c.objects.unlink(ob)
    coll.objects.link(ob)
    finish(ob, mat, ink)
    return ob

W, BOT, BACK_TOP, TAB_TOP, FRONT_TOP = 1.0, -0.75, 0.62, 0.80, 0.47
BACK = [(-W, BOT), (W, BOT), (W, BACK_TOP), (-0.02, BACK_TOP), (-0.2, TAB_TOP), (-W, TAB_TOP)]
FRONT = [(-W, BOT), (W, BOT), (W, FRONT_TOP), (-W, FRONT_TOP)]

def folder(coll, front_col, back_col, tag):
    slab("Back", fillet(BACK, [0.13, 0.13, 0.1, 0.07, 0.07, 0.1]), 0.0, 0.1, toon(tag + "Back", *shade(back_col, 0)), coll)
    slab("Front", fillet(FRONT, [0.13, 0.13, 0.09, 0.09]), -0.16, -0.04, toon(tag + "Front", *shade(front_col, 0)), coll)

def scene(name):
    sc = bpy.data.scenes.new(name)
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x = sc.render.resolution_y = 1024
    sc.render.film_transparent = True; sc.render.filter_size = 1.5
    sc.view_settings.view_transform = "Standard"
    try: sc.eevee.taa_render_samples = 64
    except Exception: pass
    sc.world = bpy.data.worlds.get("FolderWorld") or bpy.data.worlds.new("FolderWorld")
    coll = sc.collection
    cam = bpy.data.objects.new(name + "Cam", bpy.data.cameras.new(name + "Cam"))
    cam.data.type = "ORTHO"; cam.data.ortho_scale = 2.55
    el = math.radians(7)
    cam.location = (0, -10 * math.cos(el), 10 * math.sin(el) + 0.02)
    cam.rotation_euler = (math.pi / 2 - el, 0, 0)
    coll.objects.link(cam); sc.camera = cam
    sun = bpy.data.objects.new(name + "Sun", bpy.data.lights.new(name + "Sun", "SUN"))
    sun.data.energy = 3.5; sun.rotation_euler = (math.radians(50), math.radians(-28), math.radians(-25))
    coll.objects.link(sun)
    return sc, coll

SNOW = ((0.749, 0.764, 0.842), (0.96, 0.98, 1.0), (0.96, 0.98, 1.0))
GOLD = ((0.62, 0.527, 0.234), (1.0, 0.85, 0.35), (1.0, 0.952, 0.392))

# ---- 1. Snowy ----
sc, c = scene("Snowy")
folder(c, (0.22, 0.48, 0.90), (0.14, 0.34, 0.72), "Snowy")
snow = toon("FolderSnow", *SNOW)
top, bottom = [], []
for i in range(13):
    x = -1.05 + 2.1 * i / 12
    top.append((x, FRONT_TOP + 0.08 + 0.04 * abs(math.sin(i * 1.3 + 0.4))))
drips = {2: 0.2, 5: 0.12, 8: 0.24, 10: 0.1}
for i in range(12, -1, -1):
    x = -1.05 + 2.1 * i / 12
    d = drips.get(i, 0)
    if d:
        bottom += [(x + 0.07, FRONT_TOP - 0.06), (x + 0.035, FRONT_TOP - 0.06 - d), (x - 0.035, FRONT_TOP - 0.06 - d), (x - 0.07, FRONT_TOP - 0.06)]
    else:
        bottom.append((x, FRONT_TOP - 0.05 - 0.015 * (i % 2)))
slab("SnowCap", fillet(top + bottom, 0.035, 6), -0.21, -0.02, snow, c, bevel=0.02)
tab = [(-1.05, TAB_TOP - 0.06)] + [(-1.05 + 0.82 * i / 5, TAB_TOP + 0.05 + 0.03 * abs(math.sin(i * 1.7))) for i in range(6)] + \
      [(-0.15, TAB_TOP - 0.02), (-0.2, TAB_TOP - 0.06), (-0.5, TAB_TOP - 0.05), (-0.55, TAB_TOP - 0.14), (-0.62, TAB_TOP - 0.05)]
slab("TabSnow", fillet(tab, 0.03, 5), -0.03, 0.13, snow, c, bevel=0.015)
flake = toon("Flake", (0.80, 0.88, 0.98), (0.97, 0.99, 1.0), (1, 1, 1))
for k in range(6):
    a = k * math.pi / 3
    arm = prim("cube", f"Arm{k}", c, flake, (0.26 * math.sin(a) / 2, -0.19, -0.12 + 0.26 * math.cos(a) / 2), (0.028, 0.02, 0.15), (0, a, 0), ink=0.012)
    for side in (-1, 1):
        bx, bz = 0.17 * math.sin(a), -0.12 + 0.17 * math.cos(a)
        prim("cube", f"Twig{k}{side}", c, flake, (bx + 0.04 * math.sin(a + side * 0.9), -0.19, bz + 0.04 * math.cos(a + side * 0.9)),
             (0.022, 0.02, 0.06), (0, a + side * 0.9, 0), ink=0.012)
prim("uv_sphere", "FlakeHub", c, flake, (0, -0.19, -0.12), (0.06, 0.03, 0.06), ink=0.012, segments=24, ring_count=12)

# ---- 2. Gift ----
sc, c = scene("Gift")
folder(c, (0.78, 0.05, 0.07), (0.52, 0.03, 0.05), "Gift")
gold = toon("FolderGold", *GOLD)
slab("RibbonV", [(-0.1, BOT - 0.005), (0.1, BOT - 0.005), (0.1, FRONT_TOP + 0.005), (-0.1, FRONT_TOP + 0.005)], -0.185, -0.02, gold, c, bevel=0.01)
slab("RibbonH", [(-W - 0.005, -0.28), (W + 0.005, -0.28), (W + 0.005, -0.1), (-W - 0.005, -0.1)], -0.18, -0.02, gold, c, bevel=0.01)
slab("RibbonBack", [(-0.1, FRONT_TOP - 0.1), (0.1, FRONT_TOP - 0.1), (0.1, BACK_TOP + 0.005), (-0.1, BACK_TOP + 0.005)], -0.02, 0.12, gold, c, bevel=0.01)
for side in (-1, 1):
    prim("torus", f"Loop{side}", c, gold, (side * 0.2, -0.21, FRONT_TOP + 0.14), (1, 0.55, 0.72), (math.pi / 2, side * math.radians(-28), 0),
         major_radius=0.2, minor_radius=0.06, major_segments=40, minor_segments=14)
    t = FRONT_TOP
    slab(f"Tail{side}", fillet([(side * -0.02, t - 0.02), (side * 0.09, t - 0.0), (side * 0.3, t - 0.27), (side * 0.22, t - 0.25),
                                (side * 0.2, t - 0.36)], [0.02, 0.02, 0.0, 0.0, 0.0], 3), -0.24, -0.19, gold, c, bevel=0.008)
prim("uv_sphere", "Knot", c, gold, (0, -0.25, FRONT_TOP + 0.03), (0.1, 0.07, 0.09), segments=32, ring_count=16)

# ---- 3. Holly ----
sc, c = scene("Holly")
folder(c, (0.07, 0.40, 0.17), (0.04, 0.27, 0.12), "Holly")
wire = flat("Wire", (0.07, 0.12, 0.08))
cu = bpy.data.curves.new("Wire", "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = 0.014; cu.bevel_resolution = 4
sp = cu.splines.new("POLY"); N = 40
pts = [(-1.0 + 2 * i / N, -0.18, 0.40 - 0.3 * (1 - (2 * i / N - 1) ** 2)) for i in range(N + 1)]
sp.points.add(N)
for p, q in zip(sp.points, pts): p.co = (*q, 1)
wob = bpy.data.objects.new("Wire", cu); c.objects.link(wob); cu.materials.append(wire)
bulbs = [toon("BulbR", (0.6, 0.08, 0.1), (0.95, 0.2, 0.22), (1, 0.55, 0.5)), toon("BulbY", (0.75, 0.55, 0.1), (1, 0.82, 0.25), (1, 0.95, 0.6)),
         toon("BulbB", (0.15, 0.3, 0.7), (0.3, 0.55, 1.0), (0.6, 0.8, 1)), toon("BulbP", (0.6, 0.15, 0.45), (0.95, 0.4, 0.75), (1, 0.7, 0.9))]
cap = toon("BulbCap", (0.3, 0.32, 0.3), (0.55, 0.58, 0.55), (0.7, 0.72, 0.7))
for k in range(7):
    i = 3 + k * 5.7
    x, _, z = pts[int(i)]
    prim("cube", f"Cap{k}", c, cap, (x, -0.2, z - 0.035), (0.03, 0.03, 0.03), ink=0.01)
    prim("uv_sphere", f"Bulb{k}", c, bulbs[k % 4], (x, -0.2, z - 0.12), (0.055, 0.05, 0.085), ink=0.014, segments=24, ring_count=12)
leaf = toon("Holly", (0.03, 0.2, 0.08), (0.1, 0.5, 0.16), (0.2, 0.66, 0.26))
berry = toon("Berry", (0.55, 0.05, 0.08), (0.88, 0.12, 0.15), (1, 0.45, 0.42))
def holly_leaf():
    o = []
    for i in range(11):
        x = -0.24 + 0.48 * i / 10
        w = 0.085 * math.sin(math.pi * i / 10) ** 0.7 + 0.004
        o.append((x, w + (0.04 if 0 < i < 10 and i % 2 == 1 else -0.01 if 0 < i < 10 else 0)))
    lo = [(x, -w) for x, w in o[::-1]]
    return o + lo[1:-1]
for k, (ang, dx, dz) in enumerate(((25, -0.17, 0.02), (-35, 0.12, 0.06))):
    o = [(dx + x * math.cos(math.radians(ang)) - z * math.sin(math.radians(ang)), FRONT_TOP + dz + x * math.sin(math.radians(ang)) + z * math.cos(math.radians(ang)))
         for x, z in holly_leaf()]
    o = [(x + 0.68, z) for x, z in o]
    slab(f"Leaf{k}", o, -0.24, -0.2, leaf, c, ink=0.016, bevel=0.006)
for k, (bx, bz) in enumerate(((0.64, FRONT_TOP + 0.06), (0.73, FRONT_TOP + 0.09), (0.69, FRONT_TOP - 0.01))):
    prim("uv_sphere", f"Berry{k}", c, berry, (bx, -0.27, bz), (0.06, 0.05, 0.06), ink=0.014, segments=24, ring_count=12)

bpy.data.scenes.remove(bpy.data.scenes["Scene"]) if "Scene" in bpy.data.scenes and len(bpy.data.scenes) > 1 else None
OUT.mkdir(parents=True, exist_ok=True)
for name in ("Snowy", "Gift", "Holly"):
    s = bpy.data.scenes[name]
    bpy.context.window.scene = s if bpy.context.window else None
    s.render.filepath = str(OUT / f"folder_{name.lower()}.png")
    bpy.ops.render.render(write_still=True, scene=name)
    print("rendered", s.render.filepath)
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / "assets/blender/folders.blend"))
