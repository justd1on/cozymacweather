#!/usr/bin/env python3
"""Cuts the raw sprite sheets in assets/raw/ into transparent, named sprites.

    python3 scripts/slice_assets.py [--preview DIR]

Pipeline per sheet (Pillow only, no numpy):
  1. Background = near-white paper flood-filled from the image border, so the white snow *inside* the
     dark outlines survives. The pale ground shadows under figures are removed the same way.
     Sprites whose outline is open at the bottom (snow bursts, snowbank) lose their white interior to the
     flood, so it is filled back in afterwards: every row between the outline's left and right side.
  2. Pixels on the outline next to the background get a soft alpha and are un-mixed from white,
     so sprites have no white halo on dark wallpapers.
  3. 8-connected blobs. Big blobs are sprites and never merge with each other; rows are found from the
     widest gaps between their centres. Small pieces (snow flecks, stars, steam, motion lines) join the
     nearest sprite of their own row. The smallest sprite of an over-full row then joins its neighbour
     until the count matches LAYOUT (speech bubbles, chimney smoke).
  4. Named from LAYOUT, top to bottom and left to right; a mismatch is reported, never mislabelled.

Output: Sources/Resources/Sprites/<sheet>/<name>.png at EXPORT_SCALE, plus Sprites/manifest.json with each
sprite's source rectangle in sheet pixels, so animation frames can be aligned on their common baseline.
"""
import json
import sys
from collections import deque
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
RAW = ROOT / "assets" / "raw"
OUT = ROOT / "Sources" / "Resources" / "Sprites"
EXPORT_SCALE = 0.5          # sheets are 2048 px; half size is still @2x sharp for ~120 pt tall figures
MIN_AREA = 60               # smaller blobs are JPEG noise
BIG = 4000                  # blobs at least this large are sprites in their own right
GAP = 60                    # small pieces further than this from every sprite form their own group
WHITE = 232                 # min channel of the paper background
SHADOW = 168                # min channel of the pale blue-grey ground shadows

# Names per row, top to bottom, left to right.
# fill: outline open at the bottom, refilled from this fraction of the height down.
# split: one blob holding several sprites standing on a shared ledge.  gap: see GAP.
LAYOUT = {
    "sheet_interactions_splats": dict(gap=40, fill={"burst_0": 0, "burst_1": 0, "burst_2": 0, "burst_3": 0, "burst_4": 0, "santa_snowbank": 0.45}, rows=[
        ["snowball_s", "snowball_m", "snowball_l", "snowball_stack", "snowman_birth", "snowman_walk"],
        ["man_angry", "man_stumble", "woman_angry", "woman_stumble"],
        ["man_fall", "man_splat", "woman_fall", "santa_fall", "santa_snowbank"],
        ["burst_0", "burst_1", "burst_2", "burst_3", "burst_4"],
        ["splat_0", "splat_1", "splat_2", "splat_3", "splat_4", "splat_5"],
    ]),
    "sheet_npcs_props": dict(gap=40, rows=[
        ["man_shovel_0", "man_shovel_1", "man_shovel_2", "man_shovel_3"],
        ["woman_shovel_0", "woman_shovel_1", "woman_shovel_2", "woman_shovel_3"],
        ["shovel_grey", "shovel_blue", "shovel_tilted", "drift_s", "drift_m", "drift_l"],
        ["shovel_scoop", "shovel_flat", "snow_fling", "drift_xl", "cabin_large"],
        ["snowman_pot", "snowman_beanie", "cabin_small", "lantern_ground", "tree_0", "tree_1",
         "lantern_hanging_0", "drift_double", "lantern_hanging_1"],
    ]),
    "sheet_reindeer": dict(gap=30, split={"sleighs_on_roof": "sleigh_roof"}, rows=[
        ["silhouette_0", "silhouette_1", "silhouette_2", "silhouette_3", "silhouette_4", "silhouette_5", "moon"],
        ["arrival_0", "arrival_1", "arrival_2"],
        ["sleighs_on_roof"],
        ["reindeer_idle_0", "reindeer_idle_1", "reindeer_idle_2", "reindeer_idle_3",
         "reindeer_idle_4", "reindeer_idle_5", "reindeer_idle_6", "reindeer_idle_7"],
        ["sleigh_empty", "takeoff"],
    ]),
    "sheet_santa": dict(rows=[
        ["santa_carry_0", "santa_carry_1", "santa_carry_2", "santa_carry_3", "santa_set_sack", "gift_sack"],
        ["santa_walk_0", "santa_walk_1", "santa_step_chimney", "santa_crawl", "santa_crouch"],
        ["santa_ready", "santa_jump", "santa_dive_0", "santa_dive_1"],
        ["chimney_stuck_0", "chimney_stuck_1", "chimney_stuck_2", "chimney_stuck_3", "chimney_stuck_4"],
    ]),
    "logo": dict(rows=[["logo"]]),
}


# ---------------------------------------------------------------- matte

def flood(mask: bytearray, allowed: bytearray, w: int, h: int, seeds) -> None:
    """Grows `mask` (1 = background) into 4-connected `allowed` pixels from `seeds`."""
    q = deque(seeds)
    n = w * h
    while q:
        i = q.popleft()
        x = i % w
        for j in (i - w, i + w, i - 1 if x else -1, i + 1 if x < w - 1 else -1):
            if 0 <= j < n and allowed[j] and not mask[j]:
                mask[j] = 1
                q.append(j)


def matte(img: Image.Image) -> Image.Image:
    """White paper and pale ground shadows → transparent, with soft un-mixed outline edges."""
    rgb = img.convert("RGB")
    w, h = rgb.size
    r, g, b = rgb.split()
    lo = ImageChops.darker(ImageChops.darker(r, g), b)
    hi = ImageChops.lighter(ImageChops.lighter(r, g), b)
    lo_b = lo.tobytes()
    sat_b = ImageChops.difference(hi, lo).tobytes()
    warm_b = ImageChops.subtract(r, b).tobytes()


    n = w * h
    paper = bytearray(1 if lo_b[i] >= WHITE and sat_b[i] <= 24 else 0 for i in range(n))
    bg = bytearray(n)
    border = list(range(w)) + [i + (h - 1) * w for i in range(w)] + \
        [y * w for y in range(h)] + [y * w + w - 1 for y in range(h)]
    seeds = [i for i in border if paper[i]]
    for i in seeds:
        bg[i] = 1
    flood(bg, paper, w, h, seeds)
    # Ground shadows: pale, unsaturated, bluish, and touching the paper.
    shade = bytearray(1 if lo_b[i] >= SHADOW and sat_b[i] <= 48 and warm_b[i] <= 6 else 0
                      for i in range(n))
    flood(bg, shade, w, h, [i for i in range(n) if bg[i]])

    # Soft edge: non-background pixels within 2 px of the background.
    near = Image.frombytes("L", (w, h), bytes(v * 255 for v in bg)).filter(ImageFilter.MaxFilter(5)).tobytes()
    px = bytearray(rgb.tobytes())
    alpha = bytearray(0 if v else 255 for v in bg)
    for i in range(n):
        if bg[i] or not near[i]:
            continue
        a = min(1.0, max(0.0, (250 - lo_b[i]) / 190))
        alpha[i] = int(a * 255)
        if 0 < a < 1:  # un-mix from white so no light halo is left on dark wallpapers
            for c in range(3):
                k = i * 3 + c
                px[k] = int(min(255, max(0, (px[k] - (1 - a) * 255) / a)))
    out = Image.frombytes("RGB", (w, h), bytes(px)).convert("RGBA")
    out.putalpha(Image.frombytes("L", (w, h), bytes(alpha)))
    return out


def fill_open(cut: Image.Image, raw: Image.Image, rect, start: float) -> None:
    """Restores the white interior of an outline that is open at the bottom: on every row (from `start`
    of the height down) everything between the left and right side of the blobs that reach the bottom
    (the snow mound's outline, not the flying flecks or motion lines)."""
    x0, y0, x1, y1 = rect
    w, h = x1 - x0, y1 - y0
    alpha = cut.getchannel("A").crop(rect).tobytes()
    label = [0] * (w * h)
    mound, k = set(), 0
    for seed in range(w * h):
        if label[seed] or alpha[seed] < 128:
            continue
        k += 1
        label[seed] = k
        q, area, bottom = deque([seed]), 0, 0
        while q:
            i = q.popleft()
            area += 1
            x, y = i % w, i // w
            bottom = max(bottom, y)
            for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                j = ny * w + nx
                if 0 <= nx < w and 0 <= ny < h and not label[j] and alpha[j] >= 128:
                    label[j] = k
                    q.append(j)
        if area >= 200 and bottom >= h * 0.85:
            mound.add(k)
    src, dst = raw.convert("RGB").load(), cut.load()
    for y in range(int(h * start), h):
        xs = [x for x in range(w) if label[y * w + x] in mound]
        if xs:
            for x in range(xs[0], xs[-1] + 1):
                if dst[x0 + x, y0 + y][3] < 255:
                    dst[x0 + x, y0 + y] = src[x0 + x, y0 + y] + (255,)


# ---------------------------------------------------------------- grouping

def components(alpha: bytes, w: int, h: int, ox=0, oy=0):
    """[x0, y0, x1, y1, area] of 8-connected opaque blobs (offset by ox, oy)."""
    seen = bytearray(w * h)
    boxes = []
    for start in range(w * h):
        if seen[start] or alpha[start] < 40:
            continue
        seen[start] = 1
        q = deque([start])
        x0 = y0 = 1 << 30
        x1 = y1 = area = 0
        while q:
            i = q.popleft()
            x, y = i % w, i // w
            x0, x1, y0, y1, area = min(x0, x), max(x1, x), min(y0, y), max(y1, y), area + 1
            for dy in (-1, 0, 1):
                ny = y + dy
                if 0 <= ny < h:
                    for dx in (-1, 0, 1):
                        nx = x + dx
                        if 0 <= nx < w:
                            j = ny * w + nx
                            if not seen[j] and alpha[j] >= 40:
                                seen[j] = 1
                                q.append(j)
        if area >= MIN_AREA:
            boxes.append([x0 + ox, y0 + oy, x1 + 1 + ox, y1 + 1 + oy, area])
    return boxes


def dist(a, b) -> float:
    dx = max(0, a[0] - b[2], b[0] - a[2])
    dy = max(0, a[1] - b[3], b[1] - a[3])
    return (dx * dx + dy * dy) ** 0.5


def centre_dist(a, b) -> float:
    return abs((a[0] + a[2]) - (b[0] + b[2])) + abs((a[1] + a[3]) - (b[1] + b[3]))


def union(a, b):
    return [min(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3]), a[4] + b[4]]


def cluster(pieces, gap):
    """Unions small pieces that lie within `gap` of each other."""
    pieces = [p[:] for p in pieces]
    merged = True
    while merged:
        merged = False
        for i in range(len(pieces)):
            for j in range(i + 1, len(pieces)):
                if dist(pieces[i], pieces[j]) <= gap:
                    pieces[i] = union(pieces[i], pieces.pop(j))
                    merged = True
                    break
            if merged:
                break
    return pieces


def rows_of(boxes, count, gap=GAP):
    """Big blobs → `count` rows split at the widest gaps between their centres. Each small piece joins
    the nearest sprite of the row its centre falls in, or clusters with other loose pieces there."""
    cy = lambda g: (g[1] + g[3]) / 2
    bigs = sorted((b[:] for b in boxes if b[4] >= BIG), key=cy)
    cuts = sorted(sorted(range(1, len(bigs)), key=lambda i: cy(bigs[i - 1]) - cy(bigs[i]))[:count - 1])
    rows = [bigs[a:b] for a, b in zip([0] + cuts, cuts + [len(bigs)])]
    bounds = [(cy(bigs[c - 1]) + cy(bigs[c])) / 2 for c in cuts]
    loose = [[] for _ in rows]
    cores = [[g[:] for g in row] for row in rows]  # distances use the blob itself, so attachments never chain
    for s in sorted((b for b in boxes if b[4] < BIG), key=lambda b: -b[4]):
        r = sum(cy(s) > y for y in bounds)
        best = min(range(len(rows[r])), key=lambda i: (dist(s, cores[r][i]), centre_dist(s, cores[r][i])), default=None)
        if best is not None and dist(s, cores[r][best]) <= gap:
            rows[r][best] = union(rows[r][best], s)
        else:
            loose[r].append(s)
    return [sorted(row + [l for l in cluster(extra, gap) if l[4] >= 400], key=lambda g: (g[0] + g[2]) / 2)
            for row, extra in zip(rows, loose)]


def fit(row, count):
    """Folds the smallest sprite of an over-full row into its nearest neighbour (bubbles, smoke)."""
    row = [g[:] for g in row]
    while len(row) > count:
        s = min(range(len(row)), key=lambda i: row[i][4])
        t = min((i for i in range(len(row)) if i != s), key=lambda i: dist(row[s], row[i]))
        row[t] = union(row[t], row[s])
        del row[s]
    return sorted(row, key=lambda g: (g[0] + g[2]) / 2)


# ---------------------------------------------------------------- export

def export(sprite: Image.Image, path: Path) -> None:
    w, h = sprite.size
    size = (max(1, round(w * EXPORT_SCALE)), max(1, round(h * EXPORT_SCALE)))
    # Resample premultiplied so transparent pixels never bleed dark/white fringes into the edge.
    sprite.convert("RGBa").resize(size, Image.LANCZOS).convert("RGBA").save(path, optimize=True)


def padded(rect, w, h, pad=3):
    return (max(0, rect[0] - pad), max(0, rect[1] - pad), min(w, rect[2] + pad), min(h, rect[3] + pad))


def split_ledge(cut: Image.Image, rect):
    """Several sprites standing on one shared ledge: cut above the ledge and separate them."""
    x0, y0, x1, y1 = rect
    a = cut.getchannel("A").crop(rect)
    w, h = a.size
    data = a.tobytes()
    ledge = next(y for y in range(h) if sum(1 for x in range(w) if data[y * w + x] >= 128) > 0.8 * w)
    top = a.crop((0, 0, w, ledge - 2))
    parts = rows_of(components(top.tobytes(), w, ledge - 2, x0, y0), 1)[0]
    return sorted(parts, key=lambda g: g[0]), (x0, y0 + ledge - 6, x1, y1)


def main() -> None:
    preview_dir = Path(sys.argv[sys.argv.index("--preview") + 1]) if "--preview" in sys.argv else None
    manifest, problems = {}, []
    for sheet, spec in LAYOUT.items():
        raw = Image.open(next(RAW.glob(sheet + ".*")))
        cut = matte(raw)
        w, h = cut.size
        names = spec["rows"]
        rows = rows_of(components(cut.getchannel("A").tobytes(), w, h), len(names), spec.get("gap", GAP))
        sprites = {}
        for r, row in enumerate(rows):
            row = fit(row, len(names[r]))
            if len(row) != len(names[r]):
                problems.append(f"{sheet} row {r + 1}: expected {len(names[r])} sprites, found {len(row)}")
            for c, g in enumerate(row):
                name = names[r][c] if len(row) == len(names[r]) else f"{sheet}_r{r + 1}_{c + 1}"
                sprites[name] = (g[:4], r + 1)

        for name, start in spec.get("fill", {}).items():
            if name in sprites:
                fill_open(cut, raw, sprites[name][0], start)
        for name, prefix in spec.get("split", {}).items():
            if name in sprites:
                rect, r = sprites.pop(name)
                parts, ledge = split_ledge(cut, rect)
                for i, p in enumerate(parts):
                    sprites[f"{prefix}_{i}"] = (p[:4], r)
                sprites["roof_ledge"] = (list(ledge), r)

        folder = OUT / sheet.removeprefix("sheet_")
        folder.mkdir(parents=True, exist_ok=True)
        for old in folder.glob("*.png"):
            old.unlink()
        entries = {}
        for name, (rect, r) in sprites.items():
            box = padded(rect, w, h)
            export(cut.crop(box), folder / f"{name}.png")
            entries[name] = dict(rect=list(box), row=r)
        manifest[folder.name] = dict(scale=EXPORT_SCALE, sprites=entries)
        if preview_dir:
            preview(cut, entries, preview_dir / f"{sheet}.png")
        print(f"{sheet}: {len(entries)} sprites")
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=1) + "\n")
    for p in problems:
        print("WARNING:", p)
    if problems:
        sys.exit(1)


def preview(cut: Image.Image, entries, path: Path) -> None:
    """Cut-out sheet over a dark checkerboard with labelled boxes, for eyeballing the matte and grouping."""
    w, h = cut.size
    board = Image.new("RGB", (w, h), (40, 44, 58))
    d = ImageDraw.Draw(board)
    for y in range(0, h, 32):
        for x in range((y // 32) % 2 * 32, w, 64):
            d.rectangle((x, y, x + 31, y + 31), fill=(52, 58, 74))
    board.paste(cut, mask=cut)
    d = ImageDraw.Draw(board)
    for name, e in entries.items():
        x0, y0, x1, y1 = e["rect"]
        d.rectangle((x0, y0, x1 - 1, y1 - 1), outline=(255, 80, 80), width=3)
        d.text((x0 + 4, y0 + 4), name, fill=(255, 230, 0))
    path.parent.mkdir(parents=True, exist_ok=True)
    board.resize((w // 2, h // 2), Image.LANCZOS).save(path)


if __name__ == "__main__":
    main()
