@tool
class_name AscentMath
extends RefCounted


static func hash3d(ix: float, iy: float, iz: float) -> float:
	var n: float = sin(ix * 127.1 + iy * 311.7 + iz * 74.7) * 43758.5453123
	return n - floorf(n)


static func noise3d(x: float, y: float, z: float) -> float:
	var ix: float = floorf(x)
	var iy: float = floorf(y)
	var iz: float = floorf(z)
	var fx: float = x - ix
	var fy: float = y - iy
	var fz: float = z - iz
	var ux: float = fx * fx * (3.0 - 2.0 * fx)
	var uy: float = fy * fy * (3.0 - 2.0 * fy)
	var uz: float = fz * fz * (3.0 - 2.0 * fz)

	var base_dot: float = ix * 127.1 + iy * 311.7 + iz * 74.7
	var h: float = sin(base_dot) * 43758.5453123
	var n000: float = h - floorf(h)
	h = sin(base_dot + 127.1) * 43758.5453123
	var n100: float = h - floorf(h)
	h = sin(base_dot + 311.7) * 43758.5453123
	var n010: float = h - floorf(h)
	h = sin(base_dot + 438.8) * 43758.5453123
	var n110: float = h - floorf(h)
	h = sin(base_dot + 74.7) * 43758.5453123
	var n001: float = h - floorf(h)
	h = sin(base_dot + 201.8) * 43758.5453123
	var n101: float = h - floorf(h)
	h = sin(base_dot + 386.4) * 43758.5453123
	var n011: float = h - floorf(h)
	h = sin(base_dot + 513.5) * 43758.5453123
	var n111: float = h - floorf(h)

	var nx00: float = n000 + (n100 - n000) * ux
	var nx10: float = n010 + (n110 - n010) * ux
	var nx01: float = n001 + (n101 - n001) * ux
	var nx11: float = n011 + (n111 - n011) * ux

	var nxy0: float = nx00 + (nx10 - nx00) * uy
	var nxy1: float = nx01 + (nx11 - nx01) * uy
	return nxy0 + (nxy1 - nxy0) * uz


static func fbm3d(x: float, y: float, z: float, octaves: int = 3) -> float:
	var val: float = 0.0
	var amp: float = 0.5
	var freq: float = 1.0
	for _i in octaves:
		val += amp * noise3d(x * freq, y * freq, z * freq)
		freq *= 2.05
		amp *= 0.5
	return val


static func ridged_fbm3d(x: float, y: float, z: float, octaves: int = 3) -> float:
	var val: float = 0.0
	var amp: float = 0.5
	var freq: float = 1.0
	for _i in octaves:
		var r: float = 1.0 - absf(noise3d(x * freq, y * freq, z * freq) * 2.0 - 1.0)
		val += amp * r * r
		freq *= 2.06
		amp *= 0.5
	return val


static func smoothstep_val(e0: float, e1: float, x: float) -> float:
	var denom: float = e1 - e0
	if absf(denom) < 1e-9:
		return 1.0 if x >= e1 else 0.0
	var t: float = clampf((x - e0) / denom, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func closest_point_on_triangle(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var ab: Vector3 = b - a
	var ac: Vector3 = c - a
	var ap: Vector3 = p - a

	var d1: float = ab.dot(ap)
	var d2: float = ac.dot(ap)
	if d1 <= 0.0 and d2 <= 0.0:
		return a

	var bp: Vector3 = p - b
	var d3: float = ab.dot(bp)
	var d4: float = ac.dot(bp)
	if d3 >= 0.0 and d4 <= d3:
		return b

	var vc: float = d1 * d4 - d3 * d2
	if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
		var v: float = d1 / (d1 - d3)
		return a + ab * v

	var cp: Vector3 = p - c
	var d5: float = ab.dot(cp)
	var d6: float = ac.dot(cp)
	if d6 >= 0.0 and d5 <= d6:
		return c

	var vb: float = d5 * d2 - d1 * d6
	if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
		var w: float = d2 / (d2 - d6)
		return a + ac * w

	var va: float = d3 * d6 - d5 * d4
	if va <= 0.0 and (d4 - d3) >= 0.0 and (d5 - d6) >= 0.0:
		var w2: float = (d4 - d3) / ((d4 - d3) + (d5 - d6))
		return b + (c - b) * w2

	var denom: float = 1.0 / (va + vb + vc)
	var v3: float = vb * denom
	var w3: float = vc * denom
	return a + ab * v3 + ac * w3


static func raycast_vertical_tri(px: float, pz: float, a: Vector3, b: Vector3, c: Vector3) -> float:
	var det: float = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
	if absf(det) < 1e-6:
		return NAN
	var l1: float = ((b.z - c.z) * (px - c.x) + (c.x - b.x) * (pz - c.z)) / det
	var l2: float = ((c.z - a.z) * (px - c.x) + (a.x - c.x) * (pz - c.z)) / det
	var l3: float = 1.0 - l1 - l2
	if l1 >= -0.002 and l2 >= -0.002 and l3 >= -0.002:
		return l1 * a.y + l2 * b.y + l3 * c.y
	return NAN


static func ray_triangle_intersect(orig: Vector3, dir: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	var e1: Vector3 = b - a
	var e2: Vector3 = c - a
	var pvec: Vector3 = dir.cross(e2)
	var det: float = e1.dot(pvec)
	if absf(det) < 1e-6:
		return NAN
	var inv_det: float = 1.0 / det
	var tvec: Vector3 = orig - a
	var u: float = tvec.dot(pvec) * inv_det
	if u < 0.0 or u > 1.0:
		return NAN
	var qvec: Vector3 = tvec.cross(e1)
	var v: float = dir.dot(qvec) * inv_det
	if v < 0.0 or u + v > 1.0:
		return NAN
	var t: float = e2.dot(qvec) * inv_det
	return t if t > 0.15 else NAN
