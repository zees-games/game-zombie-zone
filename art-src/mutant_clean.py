"""The cleanup mutant.py runs on its export: the decimated mutant GLB in, the shipped one out.

    python3 art-src/mutant_clean.py <in.glb> <out.glb>
    python3 art-src/mutant_clean.py --paint <cleaned.glb> <out.glb>

Edits the arrays in place (numpy only, no Blender round trip), so skins and vertex colours stay as exported:
armour pieces that hung off the legs and jetpack move to the arms, decimation shards go, and each gun pod,
which decimation folds into a ball of creases, is rebuilt as a clean one on the same joint.
"""
import json
import struct
import sys

import numpy as np

DT = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
SIDES = 16
# per gun: where the strut leaves the shoulder, where it meets the pod, then the pod's back and mouth
GUNS = {
    "GunL": ((0.40, 1.70, -0.08), (0.70, 2.04, -0.06), (0.585, 2.012, -0.292), (0.775, 2.065, -0.022)),
    "GunR": ((-0.40, 1.70, 0.02), (-0.65, 2.02, 0.22), (-0.624, 1.980, 0.030), (-0.655, 2.063, 0.358)),
}
# linear vertex colours over the source's one grey: painted plate, bare steel trim, trousers
PLATE, TRIM, CLOTH = (0.062, 0.078, 0.032), (0.17, 0.13, 0.09), (0.085, 0.056, 0.028)
# how light each plate is against the next, so two that overlap still read as two
TONES = (1.0, 0.72, 1.3, 0.86, 1.15)
# arm, leg and jetpack pieces under this many triangles, or this many metres across, are what decimation left behind
SHARD_TRIS, SHARD_SIZE = 16, 0.09


def load(path):
    with open(path, "rb") as f:
        data = f.read()
    length = struct.unpack_from("<I", data, 12)[0]
    return json.loads(data[20:20 + length]), data[28 + length:]


def arr(j, b, i):
    a = j["accessors"][i]
    v = j["bufferViews"][a["bufferView"]]
    n, d = WIDTH[a["type"]], np.dtype(DT[a["componentType"]])
    step = v.get("byteStride", n * d.itemsize)
    at = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    return np.stack([np.frombuffer(b, d, n, at + k * step) for k in range(a["count"])]).copy()


def save(path, j, b, edits):
    """Rewrite the buffer: every accessor gets its own tight view; edits replaces accessor data."""
    out, views = bytearray(), []
    for i, a in enumerate(j["accessors"]):
        data = edits[i] if i in edits else arr(j, b, i)
        old = j["bufferViews"][a["bufferView"]]
        a["count"], a["bufferView"] = len(data), len(views)
        a.pop("byteOffset", None)
        if "min" in a:
            a["min"], a["max"] = data.min(0).tolist(), data.max(0).tolist()
        raw = np.ascontiguousarray(data, np.dtype(DT[a["componentType"]])).tobytes()
        view = {"buffer": 0, "byteOffset": len(out), "byteLength": len(raw)}
        if "target" in old:
            view["target"] = old["target"]
        views.append(view)
        out += raw + b"\0" * (-len(raw) % 4)
    j["bufferViews"], j["buffers"] = views, [{"byteLength": len(out)}]
    text = json.dumps(j, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 28 + len(text) + len(out)))
        f.write(struct.pack("<II", len(text), 0x4E4F534A) + text + struct.pack("<II", len(out), 0x004E4942) + out)


class Part:
    """One mesh node's single primitive, as arrays."""
    def __init__(self, j, b, node):
        pr = j["meshes"][node["mesh"]]["primitives"][0]
        self.acc = dict(pr["attributes"], indices=pr["indices"])
        self.a = {k: arr(j, b, i) for k, i in self.acc.items()}
        self.pieces = []

    def split(self):
        """self.pieces: (vertices, triangles) of each connected piece, welded by position."""
        pos, idx = self.a["POSITION"], self.a["indices"][:, 0]
        key = {}
        weld = [key.setdefault(tuple(np.round(q, 4)), len(key)) for q in pos]
        par = list(range(len(key)))

        def find(x):
            while par[x] != x:
                par[x] = par[par[x]]
                x = par[x]
            return x
        for t in range(0, len(idx), 3):
            for k in (1, 2):
                par[find(weld[idx[t + k]])] = find(weld[idx[t]])
        verts, tris = {}, {}
        for v in range(len(pos)):
            verts.setdefault(find(weld[v]), []).append(v)
        for t in range(0, len(idx), 3):
            tris.setdefault(find(weld[idx[t]]), []).append(idx[t:t + 3])
        self.pieces = [(np.array(verts[c]), np.array(tris[c])) for c in tris]

    def drop(self, gone):
        """Remove the pieces numbered in gone, and the vertices nothing uses."""
        self.pieces = [p for k, p in enumerate(self.pieces) if k not in gone]
        tris = np.concatenate([t for _, t in self.pieces])
        used, inv = np.unique(tris, return_inverse=True)
        for k in self.a:
            if k != "indices":
                self.a[k] = self.a[k][used]
        self.a["indices"] = inv.reshape(-1, 1).astype(self.a["indices"].dtype)

    def append(self, verts, tris):
        n = len(self.a["POSITION"])
        for k in verts:
            self.a[k] = np.concatenate([self.a[k], verts[k]])
        self.a["indices"] = np.concatenate([self.a["indices"], (tris + n).reshape(-1, 1)]).astype(self.a["indices"].dtype)


def point_tri_near(p, tri, limit):
    """Whether any of the points p lies within limit of any triangle (sampled on a barycentric grid)."""
    s = np.array([(u, v, 6 - u - v) for u in range(7) for v in range(7 - u)]) / 6.0
    cloud = np.einsum("sk,tkc->tsc", s, tri).reshape(-1, 3)
    for q in range(0, len(p), 64):
        if (np.linalg.norm(p[q:q + 64, None] - cloud[None], axis=2) < limit).any():
            return True
    return False


def floating(parts, big=40, limit=0.035):
    """(part name, piece index) of pieces under `big` triangles that no chain of pieces joins to a big one."""
    every = [(n, k) for n, p in parts.items() for k in range(len(p.pieces))]
    pts = {(n, k): parts[n].a["POSITION"][parts[n].pieces[k][0]] for n, k in every}
    tri = {(n, k): parts[n].a["POSITION"][parts[n].pieces[k][1]] for n, k in every}
    front = [key for key in every if len(tri[key]) >= big]
    loose = set(every) - set(front)
    while front:
        cloud = np.concatenate([tri[key] for key in front])
        lo, hi = cloud.reshape(-1, 3).min(0) - limit, cloud.reshape(-1, 3).max(0) + limit
        front = [key for key in sorted(loose)
                 if (pts[key].max(0) >= lo).all() and (pts[key].min(0) <= hi).all()
                 and point_tri_near(pts[key], cloud, limit)]
        loose -= set(front)
    return loose


def rigid(part, verts, joint):
    part.a["JOINTS_0"][verts] = [joint, 0, 0, 0]
    w = part.a["WEIGHTS_0"]
    w[verts] = 0
    w[verts, 0] = 1.0 if w.dtype.kind == "f" else np.iinfo(w.dtype).max


class Faces:
    """Flat-shaded faces to add to a part, each a copy of one of its vertices with a new place and colour."""
    def __init__(self, part):
        self.part, self.pos, self.nor, self.col, self.tris = part, [], [], [], []
        full = part.a["COLOR_0"]
        self.full = 1.0 if full.dtype.kind == "f" else np.iinfo(full.dtype).max

    def quad(self, corners, out, colour):
        """Four corners in order round the face; out is the side it is seen from."""
        a, b, c, d = corners
        n = np.cross(c - a, d - b)
        if np.dot(n, out) < 0:
            a, b, c, d, n = a, d, c, b, -n
        n = n / max(np.linalg.norm(n), 1e-9)
        o = len(self.pos)
        self.pos += [a, b, c, d]
        self.nor += [n] * 4
        self.col += [colour] * 4
        self.tris += [(o, o + 1, o + 2), (o, o + 2, o + 3)]

    def add(self, joint):
        part, count = self.part, len(self.pos)
        new = {k: np.repeat(part.a[k][:1], count, 0) for k in part.a if k != "indices"}
        new["POSITION"] = np.array(self.pos, part.a["POSITION"].dtype)
        new["NORMAL"] = np.array(self.nor, part.a["NORMAL"].dtype)
        c = new["COLOR_0"]
        c[:, :3] = np.array(self.col) * self.full
        start = len(part.a["POSITION"])
        part.append(new, np.array(self.tris))
        rigid(part, np.arange(start, start + count), joint)


def frame(axis):
    u = np.cross(axis, [0.0, 1.0, 0.0])
    u /= np.linalg.norm(u)
    return u, np.cross(axis, u)


def ring(centre, axis, radius, turn=0.0):
    u, v = frame(axis)
    return [centre + (np.cos(t) * u + np.sin(t) * v) * radius
            for t in np.linspace(0, 2 * np.pi, SIDES, endpoint=False) + turn]


def pod(faces, back, mouth, steel, dark, trim):
    """A gun pod from back to mouth: stepped housing, a lip round a recessed bore, a core and trim strips."""
    back, mouth = np.array(back), np.array(mouth)
    length = np.linalg.norm(mouth - back)
    axis = (mouth - back) / length
    # (distance along the axis, radius, colour of the band that ends here)
    profile = [(0.0, 0.0, dark), (0.0, 0.070, dark), (0.04, 0.105, steel), (0.17, 0.105, steel),
               (0.17, 0.090, dark), (0.21, 0.090, dark), (0.21, 0.125, steel), (length, 0.125, steel),
               (length, 0.085, steel * 1.5), (length - 0.07, 0.070, dark), (length - 0.07, 0.0, dark * 0.3)]
    for (s0, r0, _), (s1, r1, colour) in zip(profile, profile[1:]):
        a, b = ring(back + axis * s0, axis, r0), ring(back + axis * s1, axis, r1)
        for i in range(SIDES):
            k = (i + 1) % SIDES
            middle = (a[i] + a[k] + b[i] + b[k]) / 4
            radial = middle - back - axis * np.dot(middle - back, axis)
            radial /= max(np.linalg.norm(radial), 1e-9)
            # outward of a profile running (ds, dr) is (-dr, ds) in (axis, radial)
            out = radial * (s1 - s0) - axis * (r1 - r0)
            faces.quad((a[i], a[k], b[k], b[i]), out, colour)
    # the core standing in the bore
    for (s0, r0), (s1, r1) in (((length - 0.07, 0.032), (length - 0.02, 0.024)), ((length - 0.02, 0.024), (length - 0.01, 0.0))):
        a, b = ring(back + axis * s0, axis, r0), ring(back + axis * s1, axis, r1)
        for i in range(SIDES):
            k = (i + 1) % SIDES
            radial = (a[i] + a[k]) / 2 - back - axis * s0
            faces.quad((a[i], a[k], b[k], b[i]), radial / r0 * (s1 - s0) + axis * (r0 - r1), trim)
    # six rails over the front drum, each with an orange top
    u, v = frame(axis)
    for i in range(6):
        t = np.pi * 2 * i / 6 + np.pi / 6
        out, across = np.cos(t) * u + np.sin(t) * v, np.cos(t) * v - np.sin(t) * u
        box(faces, back + axis * 0.19 + out * 0.132, axis * (length - 0.17), across * 0.018, out * 0.014, steel * 0.7)
        box(faces, back + axis * 0.24 + out * 0.149, axis * (length - 0.27), across * 0.010, out * 0.004, trim)


def box(faces, start, along, across, up, colour):
    """A closed box from start, `along` long, reaching `across` and `up` either side of the line."""
    c = [start + along * i + across * j + up * k for i in (0, 1) for j in (-1, 1) for k in (-1, 1)]
    middle = start + along * 0.5
    for f in ((0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5)):
        corners = [c[i] for i in f]
        faces.quad(corners, sum(corners) / 4 - middle, colour)


def strut(faces, a, b, radius, colour, sides=8):
    """The arm that carries a pod: a tapered prism from a to b."""
    a, b = np.array(a), np.array(b)
    d = (b - a) / np.linalg.norm(b - a)
    u = np.cross(d, [0.0, 0.0, 1.0])
    u /= np.linalg.norm(u)
    v = np.cross(d, u)
    at = [np.cos(t) * u + np.sin(t) * v for t in np.linspace(0, 2 * np.pi, sides, endpoint=False)]
    for i in range(sides):
        r0, r1 = at[i], at[(i + 1) % sides]
        faces.quad((a + r0 * radius * 1.25, a + r1 * radius * 1.25, b + r1 * radius, b + r0 * radius), r0 + r1, colour)


def rearm(part):
    """Move the armour that the leg and jetpack boxes of mutant.py took from the arms back onto them."""
    part.split()
    take = set()
    for k, (verts, _) in enumerate(part.pieces):
        lo, hi = part.a["POSITION"][verts].min(0), part.a["POSITION"][verts].max(0)
        if abs((lo + hi)[0] / 2) > 0.3 and lo[1] > 0.85:
            take.add(k)
    return take


def paint(parts):
    """Colour the armour and trousers, which the source model leaves one flat grey: each piece its own tone,
    darker towards its foot. Skin, black, the head and the gun pods keep theirs."""
    for name, part in parts.items():
        if name == "Head" or name.startswith("Gun"):
            continue
        part.split()
        colour = part.a["COLOR_0"]
        for k, (verts, _) in enumerate(part.pieces):
            rgb = colour[verts, :3]
            grey = verts[(np.ptp(rgb, axis=1) < 0.02) & (rgb[:, 0] > 0.05)]
            if not len(grey):
                continue
            y = part.a["POSITION"][:, 1]
            low, high = y[verts].min(), y[verts].max()
            # on a leg only a short piece off the ground is a guard; the long one is the trousers
            cloth = name.startswith("Leg") and not (high < 0.75 and low > 0.08)
            shade = (0.6 + 0.55 * (y[grey] - low) / max(high - low, 0.01)) * TONES[k % len(TONES)]
            base = np.where(colour[grey, :1] > 0.15, TRIM, CLOTH if cloth else PLATE)
            colour[grey, :3] = base * shade[:, None]


def repaint(src, dst):
    j, b = load(src)
    parts = {n["name"][5:]: Part(j, b, n) for n in j["nodes"] if "mesh" in n}
    paint(parts)
    save(dst, j, b, {part.acc["COLOR_0"]: part.a["COLOR_0"] for part in parts.values()})


def clean(src, dst):
    j, b = load(src)
    joints = [j["nodes"][x]["name"] for x in j["skins"][0]["joints"]]
    parts = {n["name"][5:]: Part(j, b, n) for n in j["nodes"] if "mesh" in n}

    moved = {"ArmL": [], "ArmR": []}
    for name in ("LegL", "LegR", "Jetpack"):
        part = parts[name]
        take = rearm(part)
        if name == "Jetpack":
            take = {k for k in take if part.a["POSITION"][part.pieces[k][0], 2].max() > -0.1}
        for k in take:
            verts, tris = part.pieces[k]
            side = "ArmL" if part.a["POSITION"][verts, 0].mean() > 0 else "ArmR"
            local = {v: i for i, v in enumerate(verts)}
            moved[side].append(({key: part.a[key][verts] for key in part.a if key != "indices"},
                                np.vectorize(local.get)(tris)))
        if take:
            part.drop(take)
    for side, chunks in moved.items():
        for verts, tris in chunks:
            start = len(parts[side].a["POSITION"])
            parts[side].append(verts, tris)
            rigid(parts[side], np.arange(start, start + len(verts["POSITION"])), joints.index(side))

    for part in parts.values():
        part.split()
    gone = floating(parts)
    for name, part in parts.items():
        mine = {k for n, k in gone if n == name}
        for k, (verts, tris) in enumerate(part.pieces):
            pos = part.a["POSITION"][verts]
            crumb = len(tris) < SHARD_TRIS or np.ptp(pos, axis=0).max() < SHARD_SIZE
            # a jetpack piece up at pod height is a bit of pod housing, left floating once the pod is rebuilt
            stray = name == "Jetpack" and pos[:, 1].min() > 1.85
            if (name.startswith(("Arm", "Leg", "Jetpack")) and crumb) or stray or (name == "Spine" and len(tris) < 3):
                mine.add(k)
        if mine and not name.startswith("Gun"):
            part.drop(mine)

    for name, (shoulder, hold, back, mouth) in GUNS.items():
        part = parts[name]
        colour = part.a["COLOR_0"][:, :3].astype(float)
        colour /= 1.0 if part.a["COLOR_0"].dtype.kind == "f" else np.iinfo(part.a["COLOR_0"].dtype).max
        warm = (colour[:, 0] > colour[:, 2] * 2) & (colour[:, 0] > 0.1)
        steel = np.median(colour[~warm], axis=0)
        trim = np.median(colour[warm], axis=0)
        # nothing of the folded pod is kept
        for k in part.a:
            part.a[k] = part.a[k][:1] if k != "indices" else part.a[k][:0]
        faces = Faces(part)
        strut(faces, shoulder, hold, 0.05, np.full(3, 0.06))
        pod(faces, back, mouth, steel, steel * 0.35, trim)
        faces.add(joints.index(name))
        # the seed vertex kept above has no triangle
        for k in part.a:
            if k != "indices":
                part.a[k] = part.a[k][1:]
        part.a["indices"] = (part.a["indices"] - 1).astype(part.a["indices"].dtype)

    paint(parts)
    edits = {}
    for part in parts.values():
        edits.update({part.acc[k]: part.a[k] for k in part.a})
    print("mutant tris", sum(len(p.a["indices"]) // 3 for p in parts.values()))
    save(dst, j, b, edits)


if __name__ == "__main__":
    # --paint recolours a model already cleaned
    if sys.argv[1] == "--paint":
        repaint(sys.argv[2], sys.argv[3])
    else:
        clean(sys.argv[1], sys.argv[2])
