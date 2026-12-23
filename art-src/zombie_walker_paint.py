"""Regrades the walker's baked colour: the source is near-white with teal stains, which reads as an untextured mannequin.

    python3 art-src/zombie_walker_paint.py <baked walker_albedo.png> assets/zombies/walker_albedo.png

Run it once, on the raw bake of `zombie_sketchfab.py` (never on its own output). Pale skin becomes sallow dead flesh with
bruised patches (the bake's shading and creases kept and pushed), the teal stains become rot, the khaki is dirtied, and
dried blood is splashed over all of it. The noise is
sampled at each texel's place on the body (read from the GLB), not in the atlas, so patches do not break at UV seams. Seeded, so the same bake gives the same picture. Black (unused atlas) stays black.
"""
import json
import os
import struct
import sys
import numpy as np
from PIL import Image, ImageFilter

src, dst = sys.argv[1:3]
rgb = np.asarray(Image.open(src).convert("RGB"), np.float32) / 255.0
size = rgb.shape[0]
rng = np.random.default_rng(7)


def body_positions(glb):
	"""The bind-pose position (metres) behind every texel of the atlas, gutters filled from their neighbours."""
	data = open(glb, "rb").read()
	n = struct.unpack_from("<I", data, 12)[0]
	doc = json.loads(data[20:20 + n])
	blob = data[28 + n:]

	def read(i):
		a = doc["accessors"][i]
		view = doc["bufferViews"][a["bufferView"]]
		kind = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}[a["componentType"]]
		width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
		step = view.get("byteStride", width * kind().itemsize)
		at = view.get("byteOffset", 0) + a.get("byteOffset", 0)
		raw = np.frombuffer(blob, np.uint8, (a["count"] - 1) * step + width * kind().itemsize, at)
		rows = np.lib.stride_tricks.sliding_window_view(raw, width * kind().itemsize)[::step]
		return np.frombuffer(rows.tobytes(), kind).reshape(a["count"], width)

	pos = np.zeros((size, size, 3), np.float32)
	filled = np.zeros((size, size), bool)
	for mesh in doc["meshes"]:
		for prim in mesh["primitives"]:
			p = read(prim["attributes"]["POSITION"])
			uv = read(prim["attributes"]["TEXCOORD_0"]) * size - 0.5
			for tri in read(prim["indices"]).reshape(-1, 3):
				a, b, c = uv[tri]
				lo = np.clip(np.floor(np.minimum(np.minimum(a, b), c)).astype(int), 0, size - 1)
				hi = np.clip(np.ceil(np.maximum(np.maximum(a, b), c)).astype(int), 0, size - 1)
				det = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
				if abs(det) < 1e-9:
					continue
				x, y = np.meshgrid(np.arange(lo[0], hi[0] + 1), np.arange(lo[1], hi[1] + 1))
				u = ((b[1] - c[1]) * (x - c[0]) + (c[0] - b[0]) * (y - c[1])) / det
				v = ((c[1] - a[1]) * (x - c[0]) + (a[0] - c[0]) * (y - c[1])) / det
				w = 1.0 - u - v
				inside = (u >= -0.01) & (v >= -0.01) & (w >= -0.01)
				at = u[..., None] * p[tri[0]] + v[..., None] * p[tri[1]] + w[..., None] * p[tri[2]]
				pos[y[inside], x[inside]] = at[inside]
				filled[y[inside], x[inside]] = True
	for _ in range(8):
		for shift, axis in ((1, 0), (-1, 0), (1, 1), (-1, 1)):
			grow = np.roll(filled, shift, axis) & ~filled
			pos[grow] = np.roll(pos, shift, axis)[grow]
			filled |= grow
	return pos


places = body_positions(os.path.join(os.path.dirname(dst) or ".", "zombie_walker.glb"))
# Patch sizes are in body heights, so they do not depend on the unit the mesh is stored in.
places = places / np.ptp(places.reshape(-1, 3), axis=0).max() * 1.8


def noise(cell):
	"""Smooth value noise, 0..1, features about `cell` metres across on a 1.8 m body."""
	q = places / cell
	base = np.floor(q).astype(np.int64)
	f = q - base
	f = f * f * (3.0 - 2.0 * f)
	table = rng.random(1 << 16).astype(np.float32)
	out = np.zeros((size, size), np.float32)
	for corner in np.ndindex(2, 2, 2):
		at = base + corner
		key = (at[..., 0] * 73856093 ^ at[..., 1] * 19349663 ^ at[..., 2] * 83492791) & 0xFFFF
		weight = np.prod(np.where(np.array(corner, bool), f, 1.0 - f), axis=-1)
		out += table[key] * weight
	return out


def smooth(x, a, b):
	t = np.clip((x - a) / (b - a), 0.0, 1.0)
	return (t * t * (3.0 - 2.0 * t))[..., None]


def blend(a, b, w):
	return a * (1.0 - w) + np.asarray(b, np.float32) * w


r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
lum = rgb @ np.array([0.299, 0.587, 0.114], np.float32)
# Fine detail the bake carries (creases, seams): what a pixel differs from its neighbourhood, pushed up.
blurred = np.asarray(Image.fromarray((lum * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(5)), np.float32) / 255.0
detail = np.clip(1.0 + (lum - blurred) * 2.5, 0.6, 1.3)[..., None]

skin = smooth(lum, 0.58, 0.70) * smooth(0.16 - (rgb.max(-1) - rgb.min(-1)), 0.0, 0.05)
teal = smooth(np.minimum(g, b) - r, 0.015, 0.07)

shade = np.clip(lum / 0.80, 0.0, 1.15)[..., None]
flesh = np.array([0.45, 0.48, 0.39], np.float32) * shade * detail
flesh = blend(flesh, np.array([0.42, 0.33, 0.36]) * shade, smooth(noise(0.12), 0.55, 0.75) * 0.8)
flesh = blend(flesh, np.array([0.36, 0.40, 0.26]) * shade, smooth(noise(0.06), 0.60, 0.80) * 0.7)
flesh *= (0.80 + 0.35 * noise(0.02))[..., None]

out = rgb * 0.68 * detail
out *= (0.72 + 0.45 * noise(0.10))[..., None]
out = blend(out, flesh, skin)
out = blend(out, np.array([0.20, 0.12, 0.09]) * (0.6 + noise(0.018))[..., None], teal)

# Dried blood: broad soaked patches with darker hearts, and fine spatter around them.
wet = noise(0.16) * 0.7 + noise(0.045) * 0.3
out = blend(out, [0.23, 0.07, 0.04], smooth(wet, 0.63, 0.73) * 0.85)
out = blend(out, [0.13, 0.03, 0.02], smooth(wet, 0.74, 0.82) * 0.9)
out = blend(out, [0.25, 0.04, 0.02], smooth(noise(0.015), 0.70, 0.80) * smooth(wet, 0.52, 0.64))

out[rgb.max(-1) < 0.02] = 0.0
Image.fromarray((np.clip(out, 0.0, 1.0) * 255).astype(np.uint8)).save(dst, optimize=True)
