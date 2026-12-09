# The Christmas Cannon: a red, gold-trimmed field cannon with snow on it, in the houses' toon style.
# Renders two pictures that the app puts together: the carriage (wheels, trail) and the barrel, which the app turns
# about its trunnion to aim it. Run headless with the houses file (for its toon material, ink, sun and world):
#   Blender -b assets/blender/houses_xmas.blend --python scripts/make_xmas_cannon.py -- <out dir>
# Writes <out>/cannon_base.png (behind the barrel), cannon_barrel.png and cannon_front.png (the near cheek and wheel), prints the anchors for world.json, and saves the model
# as assets/blender/cannon_xmas.blend.
import bpy, math, sys, random
from pathlib import Path
from mathutils import Vector

OUT = Path(sys.argv[sys.argv.index("--") + 1]) if "--" in sys.argv else Path("/tmp")
ROOT = Path(bpy.data.filepath).resolve().parent.parent.parent
D = bpy.data
scene = D.scenes["House"]          # built beside the houses (hidden from these renders); only the copy is saved
C = D.collections.new("Cannon")
scene.collection.children.link(C)
for o in scene.objects:
    if o.type != "LIGHT":
        o.hide_render = True
bpy.context.view_layer.active_layer_collection = bpy.context.view_layer.layer_collection.children["Cannon"]
INK = D.materials["Ink"]
BASE = D.materials["HouseWall"]

def toon(name, c):
    m = BASE.copy(); m.name = name
    r = next(n for n in m.node_tree.nodes if n.type == "VALTORGB").color_ramp
    for e, k in zip(r.elements, (tuple(x * 0.55 for x in c), c, tuple(min(1, x * 1.12) for x in c))):
        e.color = (*k, 1)
    return m

MAT = {
    "Red": toon("CRed", (0.62, 0.07, 0.06)),
    "RedDark": toon("CRedDark", (0.40, 0.04, 0.04)),
    "Gold": toon("CGold", (0.95, 0.70, 0.18)),
    "Green": toon("CGreen", (0.10, 0.34, 0.19)),
    "Wood": toon("CWood", (0.45, 0.24, 0.11)),
    "Iron": toon("CIron", (0.17, 0.16, 0.18)),
    "Snow": toon("CSnow", (0.93, 0.96, 1.0)),
    "Berry": toon("CBerry", (0.80, 0.06, 0.07)),
    "White": toon("CWhite", (0.96, 0.95, 0.92)),
}

def link(o):
    for c in list(o.users_collection):
        c.objects.unlink(o)
    C.objects.link(o)
    return o

def finish(o, mat, t=-0.012, smooth=False):
    o.data.materials.clear()
    o.data.materials.append(MAT[mat])
    o.data.materials.append(INK)
    for p in o.data.polygons:
        p.use_smooth = smooth
    if t:
        m = o.modifiers.new("Outline", "SOLIDIFY")
        m.thickness = t; m.offset = 1; m.use_flip_normals = True; m.material_offset = 1; m.use_rim = False
    return o

def box(name, loc, size, mat, rot=(0, 0, 0), bev=0.012, t=-0.012):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = link(bpy.context.active_object); o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    if bev:
        b = o.modifiers.new("Bevel", "BEVEL"); b.width = bev; b.segments = 2; b.limit_method = "ANGLE"
    return finish(o, mat, t)

def cyl(name, a, b, r, mat, r2=None, verts=28, t=-0.012, smooth=True):
    """A cylinder (a cone when r2 is given) from point a to point b."""
    a, b = Vector(a), Vector(b)
    d = b - a
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r, radius2=r if r2 is None else r2, depth=d.length,
                                    location=(a + b) / 2)
    o = link(bpy.context.active_object); o.name = name
    o.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    bpy.ops.object.transform_apply(rotation=True)
    return finish(o, mat, t, smooth)

def ball(name, loc, r, mat, sc=(1, 1, 1), t=-0.01):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, radius=r, location=loc)
    o = link(bpy.context.active_object); o.name = name
    o.scale = sc
    bpy.ops.object.transform_apply(scale=True)
    return finish(o, mat, t, True)

def torus(name, loc, R, r, mat, axis="Y", t=-0.01):
    rot = {"Y": (math.pi / 2, 0, 0), "X": (0, math.pi / 2, 0), "Z": (0, 0, 0)}[axis]
    bpy.ops.mesh.primitive_torus_add(major_radius=R, minor_radius=r, major_segments=32, minor_segments=8, location=loc, rotation=rot)
    o = link(bpy.context.active_object); o.name = name
    return finish(o, mat, t, True)

PIVOT = Vector((0.0, 0.0, 0.62))   # the trunnion: the barrel turns about it
BARREL = []                         # objects of the barrel (rendered on their own)

# ---------- carriage: two cheeks over the axle, a trail to the ground, two big wheels ----------
for side, y in (("L", -0.17), ("R", 0.17)):
    # the cheek: a slab from the trunnion down and back to the trail
    import bmesh
    o = D.objects.new(f"Cheek{side}", D.meshes.new(f"Cheek{side}"))
    C.objects.link(o)
    pts = [(-0.78, -0.03), (-0.70, 0.10), (0.10, 0.70), (0.24, 0.66), (0.26, 0.40), (0.02, 0.28)]
    bm = bmesh.new()
    front = [bm.verts.new((x, y - 0.045, z)) for x, z in pts]
    back = [bm.verts.new((x, y + 0.045, z)) for x, z in pts]
    bm.faces.new(front[::-1]); bm.faces.new(back)
    n = len(pts)
    for i in range(n):
        bm.faces.new([front[i], front[(i + 1) % n], back[(i + 1) % n], back[i]])
    bm.to_mesh(o.data); bm.free()
    b = o.modifiers.new("Bevel", "BEVEL"); b.width = 0.015; b.segments = 2; b.limit_method = "ANGLE"
    finish(o, "Red")
    # gold trim along the cheek's top edge, and gold bolts
    cyl(f"Trim{side}", (-0.70, y - 0.05, 0.115), (0.10, y - 0.05, 0.715), 0.016, "Gold", verts=10)
    for x, z in ((-0.45, 0.24), (-0.15, 0.40), (0.14, 0.52)):
        ball(f"Bolt{side}{x}", (x, y - 0.052, z), 0.022, "Gold", t=-0.006)
box("Transom", (-0.20, 0, 0.30), (0.12, 0.30, 0.10), "RedDark")
box("TrailEnd", (-0.74, 0, 0.04), (0.10, 0.36, 0.08), "RedDark")
cyl("Axle", (0.05, -0.36, 0.30), (0.05, 0.36, 0.30), 0.035, "Iron", verts=12)

for side, y in (("L", -0.31), ("R", 0.31)):
    c = Vector((0.05, y, 0.30))
    torus(f"Tyre{side}", c, 0.27, 0.035, "Iron")
    torus(f"Rim{side}", c, 0.235, 0.022, "Wood", t=-0.008)
    for k in range(10):
        a = k * math.tau / 10
        tip = c + Vector((math.cos(a) * 0.235, 0, math.sin(a) * 0.235))
        cyl(f"Spoke{side}{k}", c, tip, 0.016, "Wood", verts=8, t=-0.006)
    cyl(f"Hub{side}", c + Vector((0, -0.05, 0)), c + Vector((0, 0.05, 0)), 0.06, "Gold", verts=16)
    ball(f"HubCap{side}", c + Vector((0, -0.055 if y < 0 else 0.055, 0)), 0.03, "Red", t=-0.006)

# snow on the trail and the cheeks
random.seed(5)
for x, z, s in ((-0.62, 0.13, 0.07), (-0.48, 0.22, 0.06), (-0.73, 0.09, 0.06), (-0.30, 0.37, 0.055)):
    for side in (-0.17, 0.17):
        ball(f"Snow{x}{side}", (x, side, z + s * 0.45), s, "Snow", sc=(1.25, 0.8, 0.55))
ball("SnowTrail", (-0.74, 0, 0.11), 0.09, "Snow", sc=(1.2, 2.0, 0.45))

# ---------- the barrel (pointing along +x, turning about PIVOT) ----------
P = PIVOT
BARREL += [
    cyl("Barrel", P + Vector((-0.34, 0, 0)), P + Vector((0.74, 0, 0)), 0.15, "Green", r2=0.11, verts=32),
    cyl("Breech", P + Vector((-0.42, 0, 0)), P + Vector((-0.30, 0, 0)), 0.16, "Green", r2=0.155, verts=32),
    ball("Cascabel", P + Vector((-0.47, 0, 0)), 0.065, "Gold"),
    cyl("Muzzle", P + Vector((0.70, 0, 0)), P + Vector((0.80, 0, 0)), 0.135, "Gold", verts=32),
    cyl("Bore", P + Vector((0.79, 0, 0)), P + Vector((0.805, 0, 0)), 0.085, "Iron", verts=24, t=0),
    cyl("Trunnion", P + Vector((0, -0.21, 0)), P + Vector((0, 0.21, 0)), 0.045, "Gold", verts=14),
]
for k, x in enumerate((-0.28, 0.02, 0.38, 0.62)):
    r = 0.15 - (x + 0.34) / 1.08 * 0.04 + 0.012
    BARREL.append(cyl(f"Band{k}", P + Vector((x - 0.02, 0, 0)), P + Vector((x + 0.02, 0, 0)), r, "Gold", verts=32))
# candy-cane stripes between the middle bands
for k in range(5):
    x = 0.08 + k * 0.055
    r = 0.15 - (x + 0.34) / 1.08 * 0.04 + 0.004
    BARREL.append(cyl(f"Stripe{k}", P + Vector((x, 0, 0)), P + Vector((x + 0.025, 0, 0)), r, "White", verts=32, t=-0.004))
# a red bow on top, a little snow on the breech
BARREL.append(ball("BowL", P + Vector((0.12, -0.03, 0.17)), 0.06, "Berry", sc=(1.0, 0.5, 0.6)))
BARREL.append(ball("BowR", P + Vector((0.25, -0.03, 0.16)), 0.06, "Berry", sc=(1.0, 0.5, 0.6)))
BARREL.append(ball("BowKnot", P + Vector((0.185, -0.05, 0.155)), 0.03, "RedDark", t=-0.006))
BARREL.append(ball("BarrelSnow", P + Vector((-0.30, 0, 0.15)), 0.09, "Snow", sc=(1.3, 1.2, 0.45)))

# ---------- camera: from the side, a little above (ortho, the houses' pixel weight) ----------
cam = D.objects.new("CannonCam", D.cameras.new("CannonCam"))
C.objects.link(cam)
cam.data.type = "ORTHO"
cam.data.ortho_scale = 2.0
PITCH = math.radians(8)
cam.rotation_euler = (math.pi / 2 - PITCH, 0, 0)
scene.camera = cam
scene.render.resolution_percentage = 100

def aim_at(target):
    """Puts the camera in front of `target` (a world point), looking along its view direction."""
    back = Vector((0, -math.cos(PITCH), math.sin(PITCH)))
    cam.location = Vector(target) + back * 6

def side(o):
    """Which picture a carriage part goes in: in front of the barrel (the near cheek and wheel) or behind it."""
    y = sum((o.matrix_world @ Vector(c)).y for c in o.bound_box) / 8
    return "front" if y < -0.05 else "back"

def render(path, part, size, centre):
    for o in C.objects:
        if o.type == "MESH":
            o.hide_render = ("barrel" if o in BARREL else side(o)) != part
    scene.render.resolution_x, scene.render.resolution_y = size
    cam.data.ortho_scale = 2.0 * max(size) / 800
    aim_at(centre)
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)

from bpy_extras.object_utils import world_to_camera_view
def px(point, size):
    p = world_to_camera_view(scene, cam, Vector(point))
    return p.x * size[0], p.y * size[1] # from the bottom left

OUT.mkdir(parents=True, exist_ok=True)
BASE_SIZE = (800, 420)                  # 400 px per metre: x -1…1 m, z -0.05…1.0 m
render(OUT / "cannon_base.png", "back", BASE_SIZE, (0, 0, 0.475))
render(OUT / "cannon_front.png", "front", BASE_SIZE, (0, 0, 0.475))
pivot_px = px(PIVOT, BASE_SIZE)
BARREL_SIZE = (760, 180)                # centred on the trunnion: it turns about the picture's centre
render(OUT / "cannon_barrel.png", "barrel", BARREL_SIZE, PIVOT)
muzzle_px = px(PIVOT + Vector((0.80, 0, 0)), BARREL_SIZE)
centre_px = px(PIVOT, BARREL_SIZE)
print("ANCHORS pivot", [round(pivot_px[0] / BASE_SIZE[0], 4), round(pivot_px[1] / BASE_SIZE[1], 4)],
      "barrel_centre", [round(centre_px[0] / BARREL_SIZE[0], 4), round(centre_px[1] / BARREL_SIZE[1], 4)],
      "muzzle", [round(muzzle_px[0] / BARREL_SIZE[0], 4), round(muzzle_px[1] / BARREL_SIZE[1], 4)])
print("VERTS", sum(len(o.data.vertices) for o in C.objects if o.type == "MESH"))
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / "assets/blender/cannon_xmas.blend"), copy=True)
