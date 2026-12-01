#!/usr/bin/env python3
"""Cuts the jointed cut-out characters (man, woman) out of the design sheet `assets/raw/sheet_npcs_props.jpg`.

Every body part comes from the design's standing pose, so the characters look exactly like the drawing:

1. The white background is removed; the anti-aliased rim is un-mixed from the ink so edges stay crisp.
2. The figure is split into the areas the artist enclosed with ink (sleeve, cuff, mitten, scarf…). Each area is
   given to a body part by a seed point; where the drawing has no line between two parts (the hanging arm and the
   jacket), a hand-placed cut decides. Ink goes to the nearest part, and every part also keeps the full width of
   its own outline.
3. Joints get a disc of the parent's original pixels (elbow, wrist, knee), so a bent limb never shows a gap and the
   rest pose is pixel-identical to the design. Hidden parts are filled in (the trouser tops under the jacket, the
   shovel handle inside the fist) and a cut that the design never inked (the shoulder seam) gets an outline.

Output: `Sources/Resources/Sprites/rig/<who>_<part>.png` and `rig.json` with each part's pivot and its child joints,
in the part image's pixels (origin top-left, y down).

    python3 scripts/make_rig.py [--preview <dir>]
"""
import json, math, sys
from collections import deque
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SHEET = ROOT / "assets/raw/sheet_npcs_props.jpg"
OUT = ROOT / "Sources/Resources/Sprites/rig"
LINE = (24, 22, 40)   # the design's ink
INK_WIDTH = 7         # outline thickness in sheet pixels (for outlines the script draws)
INK_LUM = 48          # ink is darker than this (the darkest cloth shading starts around 55)
SHARED = 11           # a pixel this close to two parts (summed) is on the line between them

# Per character: the standing pose's box in the sheet, then everything in that box's pixels.
CHARACTERS = {
    "man": {
        "box": (110, 50, 490, 530),
        # part: points inside the areas that belong to it
        "seeds": {
            "head": [(114, 68), (123, 107), (157, 117), (141, 162), (92, 145)],
            "pompom": [(76, 42)],
            "torso": [(86, 209), (175, 219), (186, 298), (134, 322), (66, 274)],
            "scarf": [(125, 248)],
            "arm": [(51, 323), (51, 350)],
            "grip": [(271, 246), (296, 250)],
            "shovel": [(286, 187), (287, 308), (287, 410)],
            "legNear": [(106, 386), (100, 434)],
            "legFar": [(183, 385), (177, 432)],
            "drop": [(225, 262), (254, 257), (235, 286)],  # the design's raised arm: replaced by the rigged one
        },
        # (from part, to part, polygon): pixels of `from` inside the polygon go to `to`
        # (from part, to part, polygon, a point in the area it applies to): where the drawing has no line
        "cuts": [("torso", "arm", [(0, 190), (106, 214), (92, 258), (84, 318), (78, 336), (70, 380), (0, 380)], (66, 274)),
                 ("torso", "drop", [(205, 212), (213, 250), (214, 282), (219, 300), (300, 300), (300, 212)], (186, 298)),
                 ("legNear", "legFar", [(143, 350), (143, 420), (220, 420), (220, 350)], (106, 386))],
        # outlines the design never drew, because there was no edge there before the cut
        "inks": {"torso": [[(103, 228), (96, 244), (92, 258), (87, 290), (84, 318), (83, 336), (86, 352)],
                           [(203, 224), (207, 238), (210, 252)]],
                 "upperArm": [[(99, 236), (96, 244), (92, 258)]],
                 "thighNear": [[(139, 340), (139, 382)]], "thighFar": [[(147, 340), (147, 382)]]},
        "under": {"torso": ["scarf"], "head": ["pompom"]},  # parts on top of another: the one below is filled in
        "claims": [("torso", "scarf", [(104, 280), (160, 280), (160, 332), (104, 332)])],  # the scarf's fringe
        "joints": {"neck": (140, 204), "scarf": (124, 208), "pompom": (92, 60), "eyeNear": (129, 150), "eyeFar": (182, 150),
                   "shoulder": (62, 242), "shoulderFar": (198, 246), "elbow": (57, 283),
                   "wrist": (52, 333), "gripWrist": (263, 252), "grip": (287, 250),
                   "hipNear": (108, 352), "kneeNear": (104, 410), "footNear": (104, 452),
                   "hipFar": (182, 352), "kneeFar": (180, 410), "footFar": (180, 450),
                   "handle": (287, 160), "blade": (287, 445)},
        "handleGap": (287, 226, 272),  # x, from y, to y: the handle hidden by the fist
    },
    "woman": {
        "box": (110, 540, 490, 1020),
        "seeds": {
            "head": [(110, 69), (125, 102), (81, 164), (189, 121), (148, 161), (206, 174)],
            "pompom": [(76, 42)],
            "torso": [(137, 211), (60, 270), (199, 281)],
            "scarf": [(122, 271)],
            "arm": [(48, 312), (44, 340)],
            "grip": [(274, 245), (296, 250)],
            "shovel": [(287, 188), (287, 312), (287, 418)],
            "legNear": [(101, 436), (110, 380)],
            "legFar": [(172, 435)],
            "drop": [(258, 263), (235, 290)],
        },
        "cuts": [("torso", "arm", [(0, 190), (101, 220), (90, 262), (74, 302), (70, 322), (64, 380), (0, 380)], (60, 270)),
                 ("torso", "drop", [(197, 215), (203, 262), (212, 302), (300, 302), (300, 215)], (199, 281)),
                 ("legNear", "legFar", [(141, 347), (141, 420), (220, 420), (220, 347)], (110, 380))],
        "inks": {"torso": [[(101, 222), (94, 246), (90, 262), (80, 286), (74, 302), (71, 322), (72, 346)],
                           [(198, 224), (203, 262), (212, 302)]],
                 "upperArm": [[(97, 232), (94, 246), (90, 262)]],
                 "thighNear": [[(137, 336), (137, 382)]], "thighFar": [[(145, 336), (145, 382)]]},
        "under": {"torso": ["scarf"], "head": ["pompom"]},
        "claims": [("torso", "scarf", [(98, 290), (150, 290), (150, 330), (98, 330)])],
        "joints": {"neck": (146, 197), "scarf": (121, 238), "pompom": (90, 60), "eyeNear": (129, 149), "eyeFar": (180, 149),
                   "shoulder": (60, 240), "shoulderFar": (196, 242), "elbow": (54, 274),
                   "wrist": (47, 323), "gripWrist": (265, 252), "grip": (287, 250),
                   "hipNear": (108, 350), "kneeNear": (104, 413), "footNear": (104, 454),
                   "hipFar": (176, 350), "kneeFar": (176, 413), "footFar": (176, 453),
                   "handle": (287, 160), "blade": (287, 450)},
        "handleGap": (287, 226, 270),
    },
}

# How each limb is split along the body and which joint each piece hangs from.
# piece: (source part, joint it rotates around, joint it carries, keep pixels with y in [lo, hi) of the joints)
PIECES = {
    "upperArm": ("arm", "shoulder", "elbow"),
    "forearm": ("arm", "elbow", "wrist"),
    "mitten": ("arm", "wrist", None),
    "thighNear": ("legNear", "hipNear", "kneeNear"),
    "bootNear": ("legNear", "kneeNear", "footNear"),
    "thighFar": ("legFar", "hipFar", "kneeFar"),
    "bootFar": ("legFar", "kneeFar", "footFar"),
}
DISC = {"forearm": 22, "mitten": 15, "bootNear": 20, "bootFar": 20}  # joint disc radius taken from the parent


def cutout(img):
    """White background → transparent; the rim is un-mixed from the ink."""
    w, h = img.size
    px = img.load()
    light = lambda c: min(c) > 205 and max(c) - min(c) < 40
    bg = bytearray(w * h)
    q = deque()
    for x in range(w):
        q.append((x, 0)); q.append((x, h - 1))
    for y in range(h):
        q.append((0, y)); q.append((w - 1, y))
    while q:
        x, y = q.popleft()
        if x < 0 or y < 0 or x >= w or y >= h or bg[y * w + x] or not light(px[x, y]):
            continue
        bg[y * w + x] = 1
        q.extend(((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)))
    out = Image.new("RGBA", (w, h))
    o = out.load()
    for y in range(h):
        for x in range(w):
            c = px[x, y]
            if bg[y * w + x]:
                o[x, y] = (0, 0, 0, 0)
                continue
            rim = any(0 <= x + dx < w and 0 <= y + dy < h and bg[(y + dy) * w + x + dx]
                      for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            if rim:
                a = max(0.0, min(1.0, (255 - sum(c) / 3) / (255 - sum(LINE) / 3)))
                o[x, y] = LINE + (int(a * 255),)
            else:
                o[x, y] = c + (255,)
    return out


def inside(poly, x, y):
    hit = False
    for (x1, y1), (x2, y2) in zip(poly, poly[1:] + poly[:1]):
        if (y1 > y) != (y2 > y) and x < x1 + (y - y1) * (x2 - x1) / (y2 - y1):
            hit = not hit
    return hit


def split(cut, spec):
    """Gives every opaque pixel to a part. Returns {part: set of (x, y)}."""
    w, h = cut.size
    p = cut.load()
    ink = lambda x, y: p[x, y][3] < 255 or (sum(p[x, y][:3]) / 3 < INK_LUM and p[x, y][0] - p[x, y][2] < 12)
    owner, region = {}, {}
    # Areas enclosed by ink, flood-filled from the seeds.
    for part, seeds in spec["seeds"].items():
        for sx, sy in seeds:
            assert not ink(sx, sy), f"seed {(sx, sy)} of {part} is on a line"
            if (sx, sy) in owner:
                continue
            q = deque([(sx, sy)])
            owner[(sx, sy)], region[(sx, sy)] = part, (sx, sy)
            while q:
                x, y = q.popleft()
                for n in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                    if 0 <= n[0] < w and 0 <= n[1] < h and n not in owner and p[n][3] == 255 and not ink(*n):
                        owner[n], region[n] = part, (sx, sy)
                        q.append(n)
    # Hand-placed cuts, each limited to one area.
    for src, dst, poly, seed in spec["cuts"]:
        area = region.get(seed)
        for xy, part in list(owner.items()):
            if part == src and region.get(xy) == area and inside(poly, *xy):
                owner[xy] = dst
    core = dict(owner)
    # Ink and tiny unseeded areas (eyes, creases) go to the nearest part.
    q = deque(owner.keys())
    while q:
        x, y = q.popleft()
        for n in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= n[0] < w and 0 <= n[1] < h and n not in owner and p[n][3] > 0:
                owner[n] = owner[(x, y)]
                if not ink(*n):
                    core[n] = owner[n]
                q.append(n)
    # A line between two parts belongs to both (each keeps its full outline when they move apart); a line between a
    # part and the background stays with that part only. A pixel lies on the line between A and B when the paths
    # from it to A's and to B's colour add up to about one line width.
    # The two colours must also lie on opposite sides of it: in a corner where B's outline meets A, they don't.
    reach = {}
    for part in set(owner.values()):
        dist = {xy: (0, xy) for xy, o in core.items() if o == part}  # steps, nearest pixel of the part's colour
        frontier = list(dist)
        for step in range(1, SHARED + 1):
            nxt = []
            for x, y in frontier:
                src = dist[(x, y)][1]
                for dx in (-1, 0, 1):
                    for dy in (-1, 0, 1):
                        n = (x + dx, y + dy)
                        if n not in dist and 0 <= n[0] < w and 0 <= n[1] < h and p[n][3] > 0 and n not in core:
                            dist[n] = (step, src)
                            nxt.append(n)
            frontier = nxt
        reach[part] = dist
    # An outline stays with a part only within one line width of its colour: where another part's outline runs into
    # it (an armpit), the far end goes to the part it really outlines.
    for xy, a in list(owner.items()):
        if xy not in core and xy not in reach[a]:
            near = [(d[xy][0], b) for b, d in reach.items() if xy in d]
            if near:
                owner[xy] = min(near)[1]
    for src, dst, poly in spec.get("claims", []):  # hand-placed: everything inside goes to `dst`
        for xy, part in list(owner.items()):
            if part == src and xy not in core and inside(poly, *xy):  # its lines; the jacket between them stays
                owner[xy] = dst
    parts = {}
    for xy, part in owner.items():
        parts.setdefault(part, set()).add(xy)
    for xy, b in owner.items():
        if xy in core or xy not in reach[b]:
            continue
        db, sb = reach[b][xy]
        for a, dist in reach.items():
            if a == b or xy not in dist or dist[xy][0] + db > SHARED:
                continue
            sa = dist[xy][1]
            ua, ub = (sa[0] - xy[0], sa[1] - xy[1]), (sb[0] - xy[0], sb[1] - xy[1])
            na, nb = math.hypot(*ua) or 1, math.hypot(*ub) or 1
            if (ua[0] * ub[0] + ua[1] * ub[1]) / (na * nb) < -0.55:
                parts[a].add(xy)
    return parts, core


def render(cut, pixels):
    w, h = cut.size
    img = Image.new("RGBA", (w, h))
    src, dst = cut.load(), img.load()
    for xy in pixels:
        dst[xy] = src[xy]
    return img


def stroke(img, line):
    """An outline the design never drew, in its ink and line weight (supersampled for smooth edges)."""
    k = 4
    layer = Image.new("RGBA", (img.width * k, img.height * k))
    d = ImageDraw.Draw(layer)
    pts = [(x * k, y * k) for x, y in line]
    d.line(pts, fill=LINE + (255,), width=INK_WIDTH * k, joint="curve")
    for x, y in pts[:1] + pts[-1:]:
        r = INK_WIDTH * k / 2
        d.ellipse((x - r, y - r, x + r, y + r), fill=LINE + (255,))
    img.alpha_composite(layer.resize(img.size, Image.LANCZOS))


def extend_up(img, y0, rows):
    """Repeats row y0 upwards: the part of a limb hidden under the jacket, so a raised leg shows no gap."""
    px = img.load()
    for x in range(img.width):
        c = px[x, y0]
        if c[3] == 0:
            continue
        for y in range(max(y0 - rows, 0), y0):
            px[x, y] = c


def fill_under(img, hole):
    """Paints the part where another part covered it, blending each row between its nearest pixels on the left and
    right (so its lines run on underneath too)."""
    px = img.load()
    knot = min(y for _, y in hole) + 16  # the covering part hangs from here: above it, it never moves away
    seen = lambda xy: (xy not in hole and 0 <= xy[0] < img.width and xy[1] >= knot and px[xy][3] == 255
                       and sum(px[xy][:3]) / 3 > 90)  # cloth colour, not a line or its dark rim
    for x, y in sorted(hole, key=lambda t: t[1]):
        left = next(((x - d, y) for d in range(1, 60) if seen((x - d, y))), None)
        right = next(((x + d, y) for d in range(1, 60) if seen((x + d, y))), None)
        if not (left and right):
            continue  # outside the part's outline: stays empty
        t = (x - left[0]) / (right[0] - left[0])
        a, b = px[left], px[right]
        px[x, y] = tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3)) + (255,)
    # Smooth it like cloth: each pixel becomes the average of its neighbours, many times over (no streaks).
    value = {xy: list(px[xy][:3]) for xy in hole if px[xy][3] == 255}
    for _ in range(120):
        for x, y in value:
            acc, n = [0.0, 0.0, 0.0], 0
            for nb in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                c = value.get(nb) if nb in hole else (px[nb][:3] if 0 <= nb[0] < img.width and 0 <= nb[1] < img.height
                                                      and seen(nb) else None)
                if c is not None:
                    acc[0] += c[0]; acc[1] += c[1]; acc[2] += c[2]; n += 1
            if n:
                value[(x, y)] = [v / n for v in acc]
    for xy, c in value.items():
        px[xy] = (round(c[0]), round(c[1]), round(c[2]), 255)


def build(who, spec, sheet):
    cut = cutout(sheet.crop(spec["box"]).convert("RGB"))
    parts, core = split(cut, spec)
    j = spec["joints"]
    images = {}
    for name in ("head", "pompom", "torso", "scarf", "grip", "shovel"):
        pixels = parts[name]
        for top in spec.get("under", {}).get(name, []):
            pixels = pixels - parts[top]  # the covering part's outline is not ours
        images[name] = render(cut, pixels)
        for top in spec.get("under", {}).get(name, []):
            fill_under(images[name], parts[top])
    # The handle inside the fist: the row right above the fist, repeated down to where it shows again.
    x, top, bottom = spec["handleGap"]
    sh = images["shovel"].load()
    for y in range(top, bottom):
        for dx in range(-9, 10):
            sh[x + dx, y] = sh[x + dx, top - 1]
    # Limbs: split along the bone at the joints, then give each child a disc of its parent at the joint.
    for piece, (src, root, tip) in PIECES.items():
        lo = j[root][1] if piece in ("forearm", "mitten") or piece.startswith("boot") else -1
        hi = j[tip][1] if piece in ("upperArm", "forearm") or piece.startswith("thigh") else 10_000
        mine = {xy for xy in parts[src] if lo <= xy[1] < hi}
        if piece in DISC:
            r, (cx, cy) = DISC[piece], j[root]
            mine |= {xy for xy in parts[src] if (xy[0] - cx) ** 2 + (xy[1] - cy) ** 2 <= r * r}
        if piece.startswith("thigh"):
            # Trouser tops under the jacket: drop the jacket's hem line, repeat the first clean row upwards.
            hx, hy = j[root]
            clean = next(y for y in range(hy, hy + 40) if (hx, y) in core and core[(hx, y)] == src)
            mine = {xy for xy in mine if xy[1] >= clean}
            images[piece] = render(cut, mine)
            extend_up(images[piece], clean + 1, 28)
        else:
            images[piece] = render(cut, mine)
    for name, lines in spec["inks"].items():
        for line in lines:
            stroke(images[name], line)
    # The standing figure exactly as drawn, minus the legs (they step underneath it): head, torso, both arms and the
    # shovel in the raised hand, every pixel from the design.
    legs = parts["legNear"] | parts["legFar"]
    keep = set().union(*(pix for name, pix in parts.items() if name not in ("legNear", "legFar")))
    images["upper"] = render(cut, keep | {xy for xy in legs if xy in keep})
    return cut, parts, images


# Which joint each piece rotates around, which joints it carries, and its drawing order (back to front)
# when the character faces right. The far arm and leg reuse the near art, a little darker.
LAYOUT = {
    "shovel": ("grip", {"handle": "handle", "blade": "blade"}),
    "upperArm": ("shoulder", {"elbow": "elbow"}),
    "forearm": ("elbow", {"wrist": "wrist"}),
    "mitten": ("wrist", {}),
    "grip": ("gripWrist", {"grip": "grip"}),
    "thighNear": ("hipNear", {"knee": "kneeNear"}),
    "bootNear": ("kneeNear", {"foot": "footNear"}),
    "thighFar": ("hipFar", {"knee": "kneeFar"}),
    "bootFar": ("kneeFar", {"foot": "footFar"}),
    "torso": ("neck", {"neck": "neck", "scarf": "scarf", "shoulder": "shoulder", "shoulderFar": "shoulderFar",
                       "hipNear": "hipNear", "hipFar": "hipFar"}),
    "scarf": ("scarf", {}),
    "head": ("neck", {"pompom": "pompom", "eyeNear": "eyeNear", "eyeFar": "eyeFar"}),
    "upper": ("hipMid", {"hipNear": "hipNear", "hipFar": "hipFar", "eyeNear": "eyeNear", "eyeFar": "eyeFar"}),
    "pompom": ("pompom", {}),
}


def save(who, spec, images, rig):
    j = dict(spec["joints"])
    j["hipMid"] = ((j["hipNear"][0] + j["hipFar"][0]) / 2, (j["hipNear"][1] + j["hipFar"][1]) / 2)
    entry = {}
    for name, img in images.items():
        box = img.getbbox()
        part = img.crop(box)
        part.save(OUT / f"{who}_{name}.png", optimize=True)
        pivot_name, carried = LAYOUT[name]
        pivot = j[pivot_name]
        entry[name] = {
            "size": [part.width, part.height],
            "pivot": [pivot[0] - box[0], pivot[1] - box[1]],
            "joints": {k: [j[v][0] - box[0], j[v][1] - box[1]] for k, v in carried.items()},
            "origin": [box[0], box[1]],  # where it sits in the design's standing pose
        }
    rig[who] = entry


def preview(who, cut, images, out):
    """Rest pose rebuilt from the parts next to the design, plus the parts pulled apart."""
    order = ["thighFar", "bootFar", "upperArm", "forearm", "mitten", "thighNear", "bootNear", "torso", "scarf",
             "head", "pompom", "shovel", "grip"]
    w, h = cut.size
    rebuilt = Image.new("RGBA", (w, h))
    for name in order:
        rebuilt.alpha_composite(images[name])
    sheet = Image.new("RGBA", (w * 3, h), (90, 130, 190, 255))
    sheet.alpha_composite(cut, (0, 0))
    sheet.alpha_composite(rebuilt, (w, 0))
    exploded = Image.new("RGBA", (w, h))
    spread = {"head": (0, -40), "scarf": (-30, 0), "upperArm": (-60, -10), "forearm": (-70, 10), "mitten": (-80, 30),
              "shovel": (40, 0), "grip": (60, -20), "thighNear": (-20, 20), "bootNear": (-30, 40),
              "thighFar": (25, 20), "bootFar": (35, 40)}
    for name in order:
        dx, dy = spread.get(name, (0, 0))
        exploded.alpha_composite(images[name], (dx + 40, dy + 20))
    sheet.alpha_composite(exploded.crop((0, 0, w, h)), (w * 2, 0))
    sheet.save(out / f"{who}_check.png")


# The design's other drawings of each character (already cut out at half size by slice_assets.py). For each, the
# point that goes on the ground (between the boots) or, for poses in the air, the point it turns around.
POSES = {
    "man": {"stand": "npcs_props/man_shovel_0", "scoop": "npcs_props/man_shovel_1", "carry": "npcs_props/man_shovel_2",
            "throw": "npcs_props/man_shovel_3", "angry": "interactions_splats/man_angry",
            "stumble": "interactions_splats/man_stumble", "fall": "interactions_splats/man_fall",
            "lying": "interactions_splats/man_splat"},
    "woman": {"stand": "npcs_props/woman_shovel_0", "scoop": "npcs_props/woman_shovel_1", "carry": "npcs_props/woman_shovel_2",
              "throw": "npcs_props/woman_shovel_3", "angry": "interactions_splats/woman_angry",
              "stumble": "interactions_splats/woman_stumble", "fall": "interactions_splats/woman_fall",
              "lying": "interactions_splats/woman_fall"},
}
AIRBORNE = {"stumble", "fall"}


def pose_anchor(img, pose):
    """Ground point: the middle of the boots (brown, along the bottom). In the air: the middle of the figure."""
    w, h = img.size
    px = img.load()
    if pose in AIRBORNE:
        xs = ys = n = 0
        for y in range(h):
            for x in range(w):
                if px[x, y][3] > 128:
                    xs += x; ys += y; n += 1
        return [xs / n, ys / n]
    if pose == "lying":
        bottom = max(y for y in range(h) for x in range(0, w, 2) if px[x, y][3] > 128)
        return [w / 2, bottom - 6]
    boots = [(x, y) for y in range(int(h * 0.7), h) for x in range(w)
             if px[x, y][3] > 200 and 70 < px[x, y][0] < 170 and px[x, y][0] > px[x, y][1] + 25 > px[x, y][2] + 25]
    xs = sorted(x for x, _ in boots)
    return [sum(xs) / len(xs), max(y for _, y in boots) + 1]


def main():
    args = sys.argv[1:]
    out = Path(args[args.index("--preview") + 1]) if "--preview" in args else None
    OUT.mkdir(parents=True, exist_ok=True)
    sheet = Image.open(SHEET)
    # The far arm hangs from the other shoulder: the same art mirrored, so its rounded shoulder faces outwards.
    rig = {"inkWidth": INK_WIDTH, "mirrorFar": ["upperArm", "forearm", "mitten"]}
    for who, spec in CHARACTERS.items():
        cut, parts, images = build(who, spec, sheet)
        images.pop("drop", None)
        save(who, spec, {k: v for k, v in images.items() if k in LAYOUT}, rig)
        if out:
            preview(who, cut, images, out)
        print(who, "parts:", ", ".join(sorted(k for k in images if k in LAYOUT)))
    sprites = ROOT / "Sources/Resources/Sprites"
    rig["poses"] = {}
    for who, poses in POSES.items():
        rig["poses"][who] = {}
        for pose, path in poses.items():
            img = Image.open(sprites / f"{path}.png").convert("RGBA")
            rig["poses"][who][pose] = {"sprite": path, "size": list(img.size), "anchor": pose_anchor(img, pose),
                                      "airborne": pose in AIRBORNE}
    rig["poseScale"] = 2.0  # pose sprites are half the design's resolution
    (OUT / "rig.json").write_text(json.dumps(rig, indent=1))


if __name__ == "__main__":
    main()
