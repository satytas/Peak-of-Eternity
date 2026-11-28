@tool
class_name AscentPropMeshes
extends RefCounted


static func _add_flat_tri(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	col_a: Color,
	col_b: Color,
	col_c: Color
) -> void:
	# Winding produces outward normal via (c - a).cross(b - a) for clockwise/Godot front-face
	var n: Vector3 = (c - a).cross(b - a)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	verts.append(a)
	verts.append(b)
	verts.append(c)
	norms.append(n)
	norms.append(n)
	norms.append(n)
	cols.append(col_a)
	cols.append(col_b)
	cols.append(col_c)


static func _finalize_mesh(verts: PackedVector3Array, norms: PackedVector3Array, cols: PackedColorArray) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# Tapered organic pine trunk with flared root buttress & subtle bark AO shading
static func build_pine_trunk_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()

	var rings: Array[Dictionary] = [
		{"y": 0.0, "r": 0.42, "col": Color(0.72, 0.68, 0.65)},
		{"y": 0.45, "r": 0.28, "col": Color(0.86, 0.84, 0.82)},
		{"y": 1.65, "r": 0.21, "col": Color(0.96, 0.94, 0.92)},
		{"y": 3.40, "r": 0.11, "col": Color(0.92, 0.90, 0.88)},
	]
	var sides: int = 7

	for ri in rings.size() - 1:
		var r0: float = float(rings[ri]["r"])
		var r1: float = float(rings[ri + 1]["r"])
		var y0: float = float(rings[ri]["y"])
		var y1: float = float(rings[ri + 1]["y"])
		var c0: Color = rings[ri]["col"]
		var c1: Color = rings[ri + 1]["col"]

		for s in sides:
			var a0: float = (float(s) / float(sides)) * TAU
			var a1: float = (float((s + 1) % sides) / float(sides)) * TAU
			var root_flare0: float = 1.0 + (0.24 if (ri == 0 and s % 2 == 0) else 0.0)
			var root_flare1: float = 1.0 + (0.24 if (ri == 0 and ((s + 1) % sides) % 2 == 0) else 0.0)

			var p00 := Vector3(cos(a0) * r0 * root_flare0, y0, sin(a0) * r0 * root_flare0)
			var p10 := Vector3(cos(a1) * r0 * root_flare1, y0, sin(a1) * r0 * root_flare1)
			var p01 := Vector3(cos(a0) * r1, y1, sin(a0) * r1)
			var p11 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)

			_add_flat_tri(verts, norms, cols, p00, p10, p01, c0, c0, c1)
			_add_flat_tri(verts, norms, cols, p10, p11, p01, c0, c1, c1)

	return _finalize_mesh(verts, norms, cols)


# 4-tiered asymmetric jagged star-fluted pine bough crown (single batched ArrayMesh)
static func build_pine_foliage_mesh(snow_dusted: bool = false) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()

	var tiers: Array[Dictionary] = [
		{"y_bot": 1.35, "y_top": 3.55, "rad": 2.05, "spokes": 7, "rot": 0.12, "lean": Vector2(0.06, -0.04)},
		{"y_bot": 2.45, "y_top": 4.65, "rad": 1.68, "spokes": 7, "rot": 0.56, "lean": Vector2(-0.05, 0.05)},
		{"y_bot": 3.60, "y_top": 5.70, "rad": 1.24, "spokes": 6, "rot": 1.05, "lean": Vector2(0.04, 0.03)},
		{"y_bot": 4.65, "y_top": 6.65, "rad": 0.78, "spokes": 5, "rot": 0.30, "lean": Vector2(0.0, 0.0)},
	]

	for ti in tiers.size():
		var t: Dictionary = tiers[ti]
		var yb: float = float(t["y_bot"])
		var yt: float = float(t["y_top"])
		var rad: float = float(t["rad"])
		var spokes: int = int(t["spokes"])
		var rot_off: float = float(t["rot"])
		var lean: Vector2 = t["lean"]
		var total_pts: int = spokes * 2

		var apex := Vector3(lean.x, yt, lean.y)
		var base_center := Vector3(lean.x * 0.4, yb + 0.16, lean.y * 0.4)
		var col_apex := Color(1.22, 1.32, 1.24) if snow_dusted else Color(1.12, 1.18, 1.08)
		var col_outer := Color(0.95, 1.02, 0.96)
		var col_inner := Color(0.62, 0.68, 0.65)
		var col_under := Color(0.46, 0.52, 0.50)

		var ring_pts: Array[Vector3] = []
		var ring_cols: Array[Color] = []
		for i in total_pts:
			var ang: float = rot_off + (float(i) / float(total_pts)) * TAU
			var is_tip: bool = (i % 2 == 0)
			var jitter: float = 0.92 + 0.16 * sin(float(i * 3 + ti * 5))
			var r_pt: float = rad * (jitter if is_tip else 0.58 * jitter)
			var droop: float = -0.22 * (rad / 2.0) if is_tip else 0.10
			var pt := Vector3(
				cos(ang) * r_pt + lean.x * 0.5,
				yb + droop,
				sin(ang) * r_pt + lean.y * 0.5
			)
			ring_pts.append(pt)
			ring_cols.append(col_outer if is_tip else col_inner)

		for i in total_pts:
			var nxt: int = (i + 1) % total_pts
			var p0: Vector3 = ring_pts[i]
			var p1: Vector3 = ring_pts[nxt]
			var c0: Color = ring_cols[i]
			var c1: Color = ring_cols[nxt]
			# Outer needle slope
			_add_flat_tri(verts, norms, cols, p0, p1, apex, c0, c1, col_apex)
			# Underside bough face (prevents hollow bottom when looking up a steep slope)
			_add_flat_tri(verts, norms, cols, p1, p0, base_center, col_under, col_under, col_under)

	return _finalize_mesh(verts, norms, cols)


# Noise-displaced faceted granite boulder (3 deterministic rock variants)
static func build_boulder_mesh(variant: int = 0) -> ArrayMesh:
	var base := SphereMesh.new()
	base.radius = 1.0
	base.height = 1.85
	base.radial_segments = 8
	base.rings = 4
	var raw_arrays: Array = base.get_mesh_arrays()
	var raw_verts: PackedVector3Array = raw_arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = raw_arrays[Mesh.ARRAY_INDEX]

	var seed_off := Vector3(float(variant) * 11.7 + 2.3, float(variant) * 5.1 + 7.9, float(variant) * 9.3 - 3.4)
	var displaced := PackedVector3Array()
	displaced.resize(raw_verts.size())

	for i in raw_verts.size():
		var v: Vector3 = raw_verts[i]
		var n: float = AscentMath.fbm3d(v.x * 1.45 + seed_off.x, v.y * 1.45 + seed_off.y, v.z * 1.45 + seed_off.z, 2)
		var ridge: float = 1.0 - absf(AscentMath.noise3d(v.x * 2.3 - seed_off.z, v.y * 2.3, v.z * 2.3 + seed_off.x) * 2.0 - 1.0)
		var disp: float = 0.72 + n * 0.42 + ridge * 0.16
		# Flatten bottom slightly so boulders sit naturally in mountain rock
		var y_mod: float = v.y * (0.72 if v.y < 0.0 else 1.0)
		displaced[i] = Vector3(v.x * disp, y_mod * disp, v.z * disp)

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()

	for i in range(0, indices.size(), 3):
		var a: Vector3 = displaced[indices[i]]
		var b: Vector3 = displaced[indices[i + 1]]
		var c: Vector3 = displaced[indices[i + 2]]
		var face_n: Vector3 = (c - a).cross(b - a)
		if face_n.length_squared() < 1e-8:
			continue
		face_n = face_n.normalized()
		var up_shade: float = clampf(0.84 + face_n.y * 0.24, 0.65, 1.12)
		var col := Color(up_shade, up_shade * 1.01, up_shade * 1.04)
		_add_flat_tri(verts, norms, cols, a, b, c, col, col, col)

	return _finalize_mesh(verts, norms, cols)


# Natural terrain-integrated mountain cave overhang / rock bulge (returns raw arrays for thread-safe chunk building)
static func build_terrain_cave_arrays(
	sx: float,
	sy: float,
	sz_surface: float,
	yaw: float,
	rx: float,
	ry: float,
	recess: float,
	hood_protrude: float,
	cave_type: int,
	seed_v: float,
	z_fn: Callable,
	col_fn: Callable
) -> Dictionary:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()

	const U_SEGS: int = 5
	const T_SEGS: int = 12
	var cos_y: float = cos(yaw)
	var sin_y: float = sin(yaw)

	var rng := RandomNumberGenerator.new()
	rng.seed = int(absf(seed_v) * 9973.0) + 17
	var skew_x: float = (rng.randf() - 0.5) * rx * 0.36
	var brow_droop: float = (0.06 + rng.randf() * 0.16) * ry

	var outer_pts: Array[Array] = []
	var outer_cols: Array[Array] = []
	var inner_pts: Array[Array] = []
	var inner_cols: Array[Array] = []

	for ui in U_SEGS + 1:
		var u: float = float(ui) / float(U_SEGS)
		var o_ring: Array[Vector3] = []
		var o_col_ring: Array[Color] = []
		var i_ring: Array[Vector3] = []
		var i_col_ring: Array[Color] = []

		for ti in T_SEGS + 1:
			var t: float = float(ti) / float(T_SEGS)
			var theta: float = lerpf(-0.08 * PI, 1.08 * PI, t)
			var cos_t: float = cos(theta)
			var sin_t: float = sin(theta)
			var arch_h: float = maxf(0.0, sin_t)

			# Wide sloped outer shoulder flare (1.58x cave interior width) so mound melts naturally into mountain
			var shoulder_flare: float = lerpf(1.58, 1.18, pow(arch_h, 0.75))
			var bulge_lift: float = (1.18 if cave_type == 1 else 0.96) * ry
			var out_w: float = rx * shoulder_flare * (1.06 - 0.08 * u)
			var out_h: float = bulge_lift * (1.05 - 0.10 * u * u)

			var lx_out: float = -cos_t * out_w + skew_x * arch_h
			var foot_drop: float = AscentMath.smoothstep_val(0.24, -0.08, sin_t) * 2.6
			var ly_out: float = sin_t * out_h - (brow_droop * u * u * arch_h * 0.35) - foot_drop

			var lz_start: float = -recess * 0.55 if cave_type == 0 else -recess * 0.70
			var lz_end: float = hood_protrude
			var lz_local: float = lerpf(lz_start, lz_end, pow(u, 0.85))
			var rx_out: float = lx_out * cos_y + lz_local * sin_y
			var rz_out: float = -lx_out * sin_y + lz_local * cos_y
			var wx_out: float = sx + rx_out
			var wy_out: float = sy + ly_out

			var z_ground: float = float(z_fn.call(wx_out, wy_out))
			# Back crest (u=0) & outer side skirts (near t=0 or t=1) sink seamlessly below terrain mesh
			var back_sink: float = AscentMath.smoothstep_val(0.32, 0.0, u)
			var skirt_sink: float = AscentMath.smoothstep_val(0.22, -0.04, sin_t)
			var sink_blend: float = maxf(back_sink, skirt_sink * (1.0 - u * 0.55))

			var target_z_free: float = maxf(z_ground + 0.45, sz_surface + rz_out)
			var wz_out: float = lerpf(target_z_free, z_ground - 0.95, sink_blend)
			if sin_t < 0.06 and wz_out > z_ground - 0.25:
				wy_out -= clampf((wz_out - z_ground) * 0.65 + 0.8, 0.0, 2.8)

			# Multi-octave craggy granite & drift sculpting
			var rock_n: float = (AscentMath.fbm3d(wx_out * 0.20 + seed_v, wy_out * 0.22, wz_out * 0.20 - seed_v, 2) - 0.5) * 2.0
			var ridge_n: float = (AscentMath.noise3d(wx_out * 0.52 - seed_v, wy_out * 0.52, wz_out * 0.52) - 0.5) * 2.0
			var exp_w: float = 1.0 - sink_blend * 0.90
			wx_out += rock_n * 0.72 * exp_w
			wy_out += (rock_n * 0.55 + ridge_n * 0.22) * exp_w
			wz_out += (rock_n * 0.60 + ridge_n * 0.24) * exp_w

			# Exact terrain snow/rock vertex coloring blended across outer mound slope
			var slope_flatness: float = clampf(lerpf(0.22, 0.92, pow(arch_h, 0.65)) * (1.0 - u * 0.28), 0.12, 0.95)
			var z_below_est: float = wz_out + lerpf(0.55, 3.9, slope_flatness)
			var c_out: Color = col_fn.call(wx_out, wy_out, wz_out, z_below_est)
			if u > 0.88 and arch_h < 0.40:
				c_out = c_out.lerp(Color(0.055, 0.060, 0.072), 0.42)

			o_ring.append(Vector3(wx_out - sx, wy_out - sy, wz_out - sz_surface))
			o_col_ring.append(c_out)

			# Spacious inner cave ceiling & rocky walls over the carved terrain pocket
			var arch_width: float = rx * (0.94 - 0.06 * u)
			var arch_height: float = ry * (0.95 - 0.08 * u * u)
			var lx_in: float = -cos_t * arch_width + skew_x * arch_h * 0.75
			var ly_in: float = sin_t * arch_height - (brow_droop * u * u * arch_h * 0.45) - (AscentMath.smoothstep_val(0.18, -0.08, sin_t) * 2.8)

			var lz_in_local: float = lerpf(-recess * 0.82, hood_protrude - 0.55, u)
			var rx_in: float = lx_in * cos_y + lz_in_local * sin_y
			var rz_in: float = -lx_in * sin_y + lz_in_local * cos_y
			var wx_in: float = sx + rx_in + ridge_n * 0.42
			var wy_in: float = sy + ly_in + rock_n * 0.36
			var wz_in: float = sz_surface + rz_in + ridge_n * 0.32
			wz_in = minf(wz_in, wz_out - 0.48)
			if wy_in > wy_out - 0.45 and arch_h > 0.2:
				wy_in = wy_out - 0.45

			var ao_dark: float = lerpf(0.35, 0.88, u)
			var stone_v: float = clampf(0.84 + ridge_n * 0.24, 0.56, 1.15)
			var c_in := Color(0.052 * ao_dark * stone_v, 0.056 * ao_dark * stone_v, 0.068 * ao_dark * stone_v)

			i_ring.append(Vector3(wx_in - sx, wy_in - sy, wz_in - sz_surface))
			i_col_ring.append(c_in)

		outer_pts.append(o_ring)
		outer_cols.append(o_col_ring)
		inner_pts.append(i_ring)
		inner_cols.append(i_col_ring)

	# 1. Outer snow/granite mound shell
	for ui in U_SEGS:
		for ti in T_SEGS:
			var o00: Vector3 = outer_pts[ui][ti]
			var o10: Vector3 = outer_pts[ui + 1][ti]
			var o01: Vector3 = outer_pts[ui][ti + 1]
			var o11: Vector3 = outer_pts[ui + 1][ti + 1]
			var co00: Color = outer_cols[ui][ti]
			var co10: Color = outer_cols[ui + 1][ti]
			var co01: Color = outer_cols[ui][ti + 1]
			var co11: Color = outer_cols[ui + 1][ti + 1]
			_add_flat_tri(verts, norms, cols, o00, o01, o10, co00, co01, co10)
			_add_flat_tri(verts, norms, cols, o01, o11, o10, co01, co11, co10)

			# 2. Inner granite cave chamber ceiling/walls
			var i00: Vector3 = inner_pts[ui][ti]
			var i10: Vector3 = inner_pts[ui + 1][ti]
			var i01: Vector3 = inner_pts[ui][ti + 1]
			var i11: Vector3 = inner_pts[ui + 1][ti + 1]
			var ci00: Color = inner_cols[ui][ti]
			var ci10: Color = inner_cols[ui + 1][ti]
			var ci01: Color = inner_cols[ui][ti + 1]
			var ci11: Color = inner_cols[ui + 1][ti + 1]
			_add_flat_tri(verts, norms, cols, i00, i10, i01, ci00, ci10, ci01)
			_add_flat_tri(verts, norms, cols, i01, i10, i11, ci01, ci10, ci11)

	# 3. Craggy rock cave brow / entrance lip
	for ti in T_SEGS:
		var o0: Vector3 = outer_pts[U_SEGS][ti]
		var o1: Vector3 = outer_pts[U_SEGS][ti + 1]
		var i0: Vector3 = inner_pts[U_SEGS][ti]
		var i1: Vector3 = inner_pts[U_SEGS][ti + 1]
		var co0: Color = outer_cols[U_SEGS][ti].lerp(inner_cols[U_SEGS][ti], 0.45)
		var co1: Color = outer_cols[U_SEGS][ti + 1].lerp(inner_cols[U_SEGS][ti + 1], 0.45)
		var ci0: Color = inner_cols[U_SEGS][ti]
		var ci1: Color = inner_cols[U_SEGS][ti + 1]
		_add_flat_tri(verts, norms, cols, o0, o1, i0, co0, co1, ci0)
		_add_flat_tri(verts, norms, cols, o1, i1, i0, co1, ci1, ci0)

	# 4. Back chamber closure inside carved pocket
	var back_center := Vector3(skew_x * 0.25, -0.6, -recess * 0.92)
	var back_col := Color(0.018, 0.020, 0.028)
	for ti in T_SEGS:
		var ib0: Vector3 = inner_pts[0][ti]
		var ib1: Vector3 = inner_pts[0][ti + 1]
		var cb0: Color = inner_cols[0][ti]
		var cb1: Color = inner_cols[0][ti + 1]
		_add_flat_tri(verts, norms, cols, ib0, ib1, back_center, cb0, cb1, back_col)

	return {"verts": verts, "normals": norms, "colors": cols}


static func build_cave_preview_mesh() -> ArrayMesh:
	var data: Dictionary = build_terrain_cave_arrays(
		0.0, 0.0, 0.0, 0.0, 6.8, 4.4, 5.5, 4.2, 1, 4.2,
		func(_x: float, y: float) -> float: return -y * 0.65,
		func(_x: float, _y: float, _z: float, _zb: float) -> Color: return Color(0.75, 0.80, 0.88)
	)
	return _finalize_mesh(data["verts"], data["normals"], data["colors"])


# Tapered expedition flag pole
static func build_flag_pole_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var sides: int = 6
	var h: float = 3.6
	var r_bot: float = 0.085
	var r_top: float = 0.045

	for s in sides:
		var a0: float = (float(s) / float(sides)) * TAU
		var a1: float = (float((s + 1) % sides) / float(sides)) * TAU
		var p00 := Vector3(cos(a0) * r_bot, 0.0, sin(a0) * r_bot)
		var p10 := Vector3(cos(a1) * r_bot, 0.0, sin(a1) * r_bot)
		var p01 := Vector3(cos(a0) * r_top, h, sin(a0) * r_top)
		var p11 := Vector3(cos(a1) * r_top, h, sin(a1) * r_top)
		var cb := Color(0.85, 0.85, 0.85)
		var ct := Color(1.0, 1.0, 1.0)
		_add_flat_tri(verts, norms, cols, p00, p10, p01, cb, cb, ct)
		_add_flat_tri(verts, norms, cols, p10, p11, p01, cb, ct, ct)

	return _finalize_mesh(verts, norms, cols)


# Triangular double-sided fluttering expedition pennant
static func build_flag_pennant_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()

	var p0 := Vector3(0.0, 0.34, 0.0)
	var p1 := Vector3(0.0, -0.30, 0.0)
	var p2 := Vector3(0.62, 0.18, 0.08)
	var p3 := Vector3(0.58, -0.14, -0.05)
	var tip := Vector3(1.22, 0.03, 0.14)

	var c_root := Color(0.85, 0.85, 0.85)
	var c_mid := Color(1.0, 0.96, 0.92)
	var c_tip := Color(1.12, 1.0, 0.95)

	_add_flat_tri(verts, norms, cols, p0, p2, p1, c_root, c_mid, c_root)
	_add_flat_tri(verts, norms, cols, p1, p2, p3, c_root, c_mid, c_mid)
	_add_flat_tri(verts, norms, cols, p2, tip, p3, c_mid, c_tip, c_mid)

	_add_flat_tri(verts, norms, cols, p0, p1, p2, c_root, c_root, c_mid)
	_add_flat_tri(verts, norms, cols, p1, p3, p2, c_root, c_mid, c_mid)
	_add_flat_tri(verts, norms, cols, p2, p3, tip, c_mid, c_mid, c_tip)

	return _finalize_mesh(verts, norms, cols)


# Solid watertight chamfered stone monolith obelisk (normalized 1m height)
static func build_monolith_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()

	var rings: Array[Dictionary] = [
		{"y": 0.0, "rx": 0.56, "rz": 0.56, "col": Color(0.72, 0.74, 0.78)},
		{"y": 0.18, "rx": 0.48, "rz": 0.48, "col": Color(0.86, 0.88, 0.92)},
		{"y": 0.88, "rx": 0.34, "rz": 0.34, "col": Color(0.96, 0.98, 1.02)},
		{"y": 1.0, "rx": 0.10, "rz": 0.10, "col": Color(1.08, 1.10, 1.14)},
	]

	for ri in rings.size() - 1:
		var y0: float = float(rings[ri]["y"])
		var y1: float = float(rings[ri + 1]["y"])
		var rx0: float = float(rings[ri]["rx"])
		var rz0: float = float(rings[ri]["rz"])
		var rx1: float = float(rings[ri + 1]["rx"])
		var rz1: float = float(rings[ri + 1]["rz"])
		var c0: Color = rings[ri]["col"]
		var c1: Color = rings[ri + 1]["col"]

		var b_pts: Array[Vector3] = [
			Vector3(-rx0, y0, -rz0),
			Vector3(rx0, y0, -rz0),
			Vector3(rx0, y0, rz0),
			Vector3(-rx0, y0, rz0),
		]
		var t_pts: Array[Vector3] = [
			Vector3(-rx1, y1, -rz1),
			Vector3(rx1, y1, -rz1),
			Vector3(rx1, y1, rz1),
			Vector3(-rx1, y1, rz1),
		]

		for s in 4:
			var nxt: int = (s + 1) % 4
			_add_flat_tri(verts, norms, cols, b_pts[s], b_pts[nxt], t_pts[s], c0, c0, c1)
			_add_flat_tri(verts, norms, cols, b_pts[nxt], t_pts[nxt], t_pts[s], c0, c1, c1)

	# Bottom cap (facing -Y) & Top cap (facing +Y) so monolith is 100% solid & never hollow
	var bot_r: float = float(rings[0]["rx"])
	var bot_c: Color = rings[0]["col"]
	var bc := [
		Vector3(-bot_r, 0.0, -bot_r),
		Vector3(bot_r, 0.0, -bot_r),
		Vector3(bot_r, 0.0, bot_r),
		Vector3(-bot_r, 0.0, bot_r),
	]
	_add_flat_tri(verts, norms, cols, bc[0], bc[2], bc[1], bot_c, bot_c, bot_c)
	_add_flat_tri(verts, norms, cols, bc[0], bc[3], bc[2], bot_c, bot_c, bot_c)

	var top_r: float = float(rings[rings.size() - 1]["rx"])
	var top_c: Color = rings[rings.size() - 1]["col"]
	var tc := [
		Vector3(-top_r, 1.0, -top_r),
		Vector3(top_r, 1.0, -top_r),
		Vector3(top_r, 1.0, top_r),
		Vector3(-top_r, 1.0, top_r),
	]
	_add_flat_tri(verts, norms, cols, tc[0], tc[1], tc[2], top_c, top_c, top_c)
	_add_flat_tri(verts, norms, cols, tc[0], tc[2], tc[3], top_c, top_c, top_c)

	return _finalize_mesh(verts, norms, cols)
