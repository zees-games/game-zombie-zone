#!/usr/bin/env python3
"""Gives the common infected a shoe that turns on its own ankle: a `Shoe.L`/`Shoe.R` bone under each shin, the shoe's skin on it.

  python3 art-src/shoe_ankles.py [assets/zombies/zombie_city.glb ...]     (all of ANKLES without arguments)

The builders (zombie_city.py, zombie_sketchfab.py) weigh a shoe wholly to its shin, so a toe can only go where the shin points it.
The rig's `Foot` bone cannot carry the shoe: it hangs from Root and these bodies' clips key it metres off the leg. A `Shoe` bone is
keyed by no clip, so it stays on the shin wherever the leg goes (a crawl, a fall, a severed leg) until the gait turns it.
Run it again after rebuilding a body; one that already has the bones is left alone.
"""
import json
import struct
import sys
from pathlib import Path

import numpy as np

ZOMBIES = Path(__file__).resolve().parent.parent / "assets" / "zombies"
# Each body's left ankle at rest (metres, facing +Z); the right one is its mirror unless given.
ANKLES = {
    "city": [(0.083, 0.102, -0.363)],
    "gent": [(0.086, 0.084, -0.289)],
    "cop": [(0.078, 0.088, -0.287)],
    "punk": [(0.081, 0.094, -0.277)],
    "convict": [(0.071, 0.072, -0.280)],
    "hazmat": [(0.294, 0.135, -0.380)],
    "walker": [(0.154, 0.191, -0.651), (-0.154, 0.191, -0.665)],
}
# The skin goes from shoe to shin between these heights around the ankle (m).
BLEND = (-0.02, 0.04)
TYPES = {5121: np.uint8, 5123: np.uint16, 5126: np.float32}
WIDTH = {"VEC3": 3, "VEC4": 4, "MAT4": 16}


def view(gltf, data, index):
    a = gltf["accessors"][index]
    v = gltf["bufferViews"][a["bufferView"]]
    if v.get("byteStride"):
        raise SystemExit("interleaved vertices are not read here")
    n = WIDTH[a["type"]]
    at = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    return np.frombuffer(data, TYPES[a["componentType"]], a["count"] * n, at).reshape(a["count"], n)


def reskin(path, ankles):
    raw = path.read_bytes()
    size = struct.unpack("<I", raw[12:16])[0]
    gltf, data = json.loads(raw[20:20 + size]), bytearray(raw[28 + size:])
    skin, nodes = gltf["skins"][0], gltf["nodes"]
    names = [nodes[i]["name"] for i in skin["joints"]]
    if "Shoe.L" in names:
        return "has its shoes already"
    binds = [m.reshape(4, 4).T for m in view(gltf, data, skin["inverseBindMatrices"]).astype(np.float64)]
    ankles = ankles if len(ankles) == 2 else [ankles[0], (-ankles[0][0],) + ankles[0][1:]]
    moved = 0
    for side, ankle in zip("LR", ankles):
        lower = names.index("LowerLeg." + side)
        at = np.eye(4)
        at[:3, 3] = ankle
        local = binds[lower] @ at
        shoe = len(skin["joints"])
        nodes.append({"name": "Shoe." + side, "matrix": [float(x) for x in local.T.reshape(-1)]})
        nodes[skin["joints"][lower]].setdefault("children", []).append(len(nodes) - 1)
        skin["joints"].append(len(nodes) - 1)
        binds.append(np.linalg.inv(at))
        for mesh in gltf["meshes"]:
            for prim in mesh["primitives"]:
                attrs = prim["attributes"]
                height = view(gltf, data, attrs["POSITION"])[:, 1] - ankle[1]
                joints, weights = view(gltf, data, attrs["JOINTS_0"]), view(gltf, data, attrs["WEIGHTS_0"])
                share = np.clip((BLEND[1] - height) / (BLEND[1] - BLEND[0]), 0.0, 1.0)
                share = share * share * (3.0 - 2.0 * share)
                for v, k in zip(*np.nonzero((joints == lower) & (weights > 0))):
                    part = weights[v, k] * share[v]
                    if share[v] >= 1.0:
                        joints[v, k] = shoe
                    elif share[v] > 0.0:
                        free = int(np.argmin(weights[v]))
                        if weights[v, free] > 0:
                            raise SystemExit("%s: vertex %d has no free influence" % (path.name, v))
                        joints[v, free], weights[v, free] = shoe, part
                        weights[v, k] -= weights[v, free]
                    moved += bool(share[v] > 0.5)
    data = data + bytes(-len(data) % 4)
    matrices = np.array([b.T for b in binds], np.float32).tobytes()
    gltf["bufferViews"].append({"buffer": 0, "byteOffset": len(data), "byteLength": len(matrices)})
    gltf["accessors"][skin["inverseBindMatrices"]].update(
        {"bufferView": len(gltf["bufferViews"]) - 1, "byteOffset": 0, "count": len(binds)})
    data += matrices
    gltf["buffers"][0]["byteLength"] = len(data)
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    path.write_bytes(struct.pack("<III", 0x46546C67, 2, 28 + len(text) + len(data)) + struct.pack("<II", len(text), 0x4E4F534A)
        + text + struct.pack("<II", len(data), 0x004E4942) + data)
    return "%d vertices on its shoes" % moved


if __name__ == "__main__":
    for path in [Path(p) for p in sys.argv[1:]] or [ZOMBIES / ("zombie_%s.glb" % n) for n in ANKLES]:
        print(path.name, reskin(path, ANKLES[path.stem.removeprefix("zombie_")]))
