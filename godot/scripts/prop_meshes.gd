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


static func _add_flat_tri_uv(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	uvs: PackedVector2Array,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	col_a: Color,
	col_b: Color,
	col_c: Color,
	uv_a: Vector2,
	uv_b: Vector2,
	uv_c: Vector2
) -> void:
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
	uvs.append(uv_a)
	uvs.append(uv_b)
	uvs.append(uv_c)


static func _finalize_mesh(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	uvs: PackedVector2Array = PackedVector2Array()
) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	if not uvs.is_empty():
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _add_taper_tube(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	p0: Vector3,
	p1: Vector3,
	r0: float,
	r1: float,
	c0: Color,
	c1: Color,
	sides: int = 6,
	cap_ends: bool = true
) -> void:
	var axis: Vector3 = (p1 - p0).normalized()
	var ref_v: Vector3 = Vector3.RIGHT if absf(axis.y) > 0.92 else Vector3.UP
	var tx: Vector3 = ref_v.cross(axis).normalized()
	var tz: Vector3 = axis.cross(tx).normalized()
	for s in sides:
		var a0: float = (float(s) / float(sides)) * TAU
		var a1: float = (float((s + 1) % sides) / float(sides)) * TAU
		var d0: Vector3 = tx * cos(a0) + tz * sin(a0)
		var d1: Vector3 = tx * cos(a1) + tz * sin(a1)
		var v00: Vector3 = p0 + d0 * r0
		var v10: Vector3 = p0 + d1 * r0
		var v01: Vector3 = p1 + d0 * r1
		var v11: Vector3 = p1 + d1 * r1
		_add_flat_tri(verts, norms, cols, v00, v01, v10, c0, c1, c0)
		_add_flat_tri(verts, norms, cols, v10, v01, v11, c0, c1, c1)
		if cap_ends:
			if r0 > 0.008:
				_add_flat_tri(verts, norms, cols, p0, v00, v10, c0, c0, c0)
			if r1 > 0.008:
				_add_flat_tri(verts, norms, cols, p1, v11, v01, c1, c1, c1)


static func _paint_segment(
	img: Image,
	sz: int,
	p0: Vector2,
	p1: Vector2,
	r0: float,
	r1: float,
	col0: Color,
	col1: Color
) -> void:
	var ab: Vector2 = p1 - p0
	var len_sq: float = maxf(ab.length_squared(), 1e-6)
	var r_max: float = maxf(r0, r1) + 0.008
	var x0: int = clampi(int(floorf((minf(p0.x, p1.x) - r_max) * float(sz - 1))), 0, sz - 1)
	var x1: int = clampi(int(ceilf((maxf(p0.x, p1.x) + r_max) * float(sz - 1))), 0, sz - 1)
	var y0: int = clampi(int(floorf((minf(p0.y, p1.y) - r_max) * float(sz - 1))), 0, sz - 1)
	var y1: int = clampi(int(ceilf((maxf(p0.y, p1.y) + r_max) * float(sz - 1))), 0, sz - 1)
	var inv_sz: float = 1.0 / float(sz - 1)
	for py in range(y0, y1 + 1):
		var v: float = float(py) * inv_sz
		for px in range(x0, x1 + 1):
			var u: float = float(px) * inv_sz
			var t: float = clampf((Vector2(u, v) - p0).dot(ab) / len_sq, 0.0, 1.0)
			var d: float = Vector2(u, v).distance_to(p0 + ab * t)
			var r_here: float = lerpf(r0, r1, t)
			if d <= r_here:
				var edge_shade: float = lerpf(0.86, 1.04, 1.0 - d / maxf(r_here, 0.001))
				var c: Color = col0.lerp(col1, t)
				img.set_pixel(px, py, Color(clampf(c.r * edge_shade, 0.0, 1.0), clampf(c.g * edge_shade, 0.0, 1.0), clampf(c.b * edge_shade, 0.0, 1.0), 1.0))


static func _paint_leaf_oval(
	img: Image,
	sz: int,
	center: Vector2,
	dir: Vector2,
	half_len: float,
	half_wid: float,
	col_base: Color,
	col_tip: Color
) -> void:
	var fwd: Vector2 = dir.normalized()
	var side := Vector2(-fwd.y, fwd.x)
	var reach: float = maxf(half_len, half_wid) + 0.01
	var x0: int = clampi(int(floorf((center.x - reach) * float(sz - 1))), 0, sz - 1)
	var x1: int = clampi(int(ceilf((center.x + reach) * float(sz - 1))), 0, sz - 1)
	var y0: int = clampi(int(floorf((center.y - reach) * float(sz - 1))), 0, sz - 1)
	var y1: int = clampi(int(ceilf((center.y + reach) * float(sz - 1))), 0, sz - 1)
	var inv_sz: float = 1.0 / float(sz - 1)
	for py in range(y0, y1 + 1):
		var v: float = float(py) * inv_sz
		for px in range(x0, x1 + 1):
			var rel: Vector2 = Vector2(float(px) * inv_sz, v) - center
			var along: float = rel.dot(fwd) / half_len
			if absf(along) > 1.0:
				continue
			var profile_w: float = sqrt(maxf(0.0, 1.0 - along * along)) * (1.0 - 0.18 * clampf(along, 0.0, 1.0))
			var across: float = absf(rel.dot(side)) / maxf(half_wid * profile_w, 0.001)
			if across <= 1.0:
				var tip_t: float = along * 0.5 + 0.5
				var vein_dark: float = 0.86 if across < 0.12 else 1.0
				var c: Color = col_base.lerp(col_tip, tip_t)
				img.set_pixel(px, py, Color(c.r * vein_dark, c.g * vein_dark, c.b * vein_dark, 1.0))


# Cold Northern Alpine 256x256 conifer bough texture (chilly deep blue-spruce -> muted pine-teal -> cool frosted sage tips)
static func build_pine_needle_texture() -> ImageTexture:
	var sz: int = 256
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	# Bleed cool alpine spruce-teal into transparent pixels so mipmaps match the cold mountain biome
	img.fill(Color(0.14, 0.27, 0.22, 0.0))

	var rng := RandomNumberGenerator.new()
	rng.seed = 4279

	var c_deep := Color(0.085, 0.200, 0.175, 1.0)
	var c_mid := Color(0.145, 0.295, 0.230, 1.0)
	var c_tip := Color(0.245, 0.405, 0.295, 1.0)
	var c_wood := Color(0.20, 0.16, 0.13, 1.0)

	# Structural central bough spine + asymmetric lateral branchlets
	var twigs: Array[Array] = [
		[Vector2(0.50, 0.02), Vector2(0.50, 0.90), 0.016, 0.005],
		[Vector2(0.50, 0.14), Vector2(0.18, 0.34), 0.010, 0.004],
		[Vector2(0.50, 0.19), Vector2(0.84, 0.38), 0.010, 0.004],
		[Vector2(0.50, 0.34), Vector2(0.12, 0.56), 0.010, 0.004],
		[Vector2(0.50, 0.39), Vector2(0.88, 0.60), 0.010, 0.004],
		[Vector2(0.50, 0.55), Vector2(0.19, 0.76), 0.009, 0.004],
		[Vector2(0.50, 0.59), Vector2(0.82, 0.78), 0.009, 0.004],
		[Vector2(0.50, 0.74), Vector2(0.31, 0.92), 0.007, 0.003],
		[Vector2(0.50, 0.76), Vector2(0.70, 0.93), 0.007, 0.003],
	]

	# Layer 1: Bold shaded interior spruce-teal bough mass (gives solid body + crisp Firewatch jagged silhouette)
	for tw in twigs:
		var a: Vector2 = tw[0]
		var b: Vector2 = tw[1]
		var dir: Vector2 = (b - a).normalized()
		var n_steps: int = 9
		for si in n_steps:
			var t: float = float(si) / float(n_steps - 1)
			var pt: Vector2 = a.lerp(b, t)
			for side_s in [-1.0, 1.0]:
				var spread: float = lerpf(0.82, 0.36, t) + (rng.randf() - 0.5) * 0.24
				var ang: float = atan2(dir.y, dir.x) + side_s * spread
				var n_dir := Vector2(cos(ang), sin(ang))
				var n_len: float = (0.088 + rng.randf() * 0.058) * lerpf(1.12, 0.72, t * 0.6)
				var cb: Color = c_deep.lerp(c_mid, rng.randf() * 0.45)
				var ct: Color = c_mid.lerp(c_tip, 0.22 + rng.randf() * 0.35)
				_paint_segment(img, sz, pt, pt + n_dir * n_len, 0.019, 0.0085, cb, ct)

	# Subtle woody core peeking near base
	_paint_segment(img, sz, Vector2(0.50, 0.01), Vector2(0.50, 0.65), 0.014, 0.005, c_wood, c_wood.lerp(c_deep, 0.5))

	# Layer 2: Sunlit painterly olive-pine needle clusters on outer tips for warm Firewatch depth
	for tw in twigs:
		var a: Vector2 = tw[0]
		var b: Vector2 = tw[1]
		var dir: Vector2 = (b - a).normalized()
		var n_steps: int = 8
		for si in n_steps:
			var t: float = 0.14 + 0.84 * (float(si) / float(n_steps - 1))
			var pt: Vector2 = a.lerp(b, t)
			for side_s in [-1.0, 1.0]:
				var spread: float = lerpf(0.68, 0.26, t) + (rng.randf() - 0.5) * 0.22
				var ang: float = atan2(dir.y, dir.x) + side_s * spread
				var n_dir := Vector2(cos(ang), sin(ang))
				var n_len: float = (0.068 + rng.randf() * 0.050) * lerpf(1.06, 0.74, t * 0.55)
				_paint_segment(img, sz, pt, pt + n_dir * n_len, 0.0155, 0.0065, c_mid, c_tip)

	# Terminal feathery bough tip fan
	for ti in 7:
		var ang_t: float = PI * 0.5 + (float(ti - 3) / 3.0) * 0.68 + (rng.randf() - 0.5) * 0.12
		var t_dir := Vector2(cos(ang_t), sin(ang_t))
		var t_len: float = 0.062 + rng.randf() * 0.028
		_paint_segment(img, sz, Vector2(0.50, 0.87), Vector2(0.50, 0.87) + t_dir * t_len, 0.015, 0.006, c_mid, c_tip)

	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# Seamless 256x256 procedural terrain detail (R=alpine turf weave, G=loam/gravel grit, B=granite cracks) + Normal map
static func build_terrain_detail_textures() -> Dictionary:
	var sz: int = 256
	var det_img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var nrm_img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var h_buf := PackedFloat32Array()
	h_buf.resize(sz * sz)

	var inv_sz: float = 1.0 / float(sz)
	for py in sz:
		var v_ang: float = float(py) * inv_sz * TAU
		var cv: float = cos(v_ang)
		var sv: float = sin(v_ang)
		var row_off: int = py * sz
		for px in sz:
			var u_ang: float = float(px) * inv_sz * TAU
			var cu: float = cos(u_ang)
			var su: float = sin(u_ang)
			# Toroidal 3D embedding guarantees 100% seamless tile wrapping with zero edges
			var ax: float = (2.4 + cu) * cv
			var ay: float = (2.4 + cu) * sv
			var az: float = su * 1.45

			var turf_broad: float = AscentMath.fbm3d(ax * 2.2 + 1.3, ay * 2.2 - 2.7, az * 2.2 + 0.8, 3)
			var turf_fine: float = AscentMath.fbm3d(ax * 6.8 - 4.1, ay * 6.8 + 3.4, az * 6.8 - 1.9, 2)
			var r_turf: float = clampf(turf_broad * 0.56 + turf_fine * 0.44, 0.0, 1.0)

			var soil_clump: float = AscentMath.fbm3d(ax * 3.4 + 8.1, ay * 3.4 + 5.2, az * 3.4 - 4.3, 3)
			var pebble: float = AscentMath.ridged_fbm3d(ax * 8.4 - 2.3, ay * 8.4 + 6.1, az * 8.4 + 3.2, 2)
			var g_soil: float = clampf(soil_clump * 0.62 + pebble * 0.38, 0.0, 1.0)

			var rock_strata: float = AscentMath.ridged_fbm3d(ax * 3.1 - 7.4, ay * 5.2 + 2.8, az * 3.1 + 9.2, 3)
			var rock_grain: float = AscentMath.fbm3d(ax * 9.5 + 1.7, ay * 9.5 - 6.3, az * 9.5 + 4.1, 2)
			var b_rock: float = clampf(rock_strata * 0.66 + rock_grain * 0.34, 0.0, 1.0)

			det_img.set_pixel(px, py, Color(r_turf, g_soil, b_rock))
			h_buf[row_off + px] = r_turf * 0.45 + g_soil * 0.30 + b_rock * 0.25

	for py in sz:
		var ym: int = (py - 1 + sz) % sz
		var yp: int = (py + 1) % sz
		var row_off: int = py * sz
		for px in sz:
			var xm: int = (px - 1 + sz) % sz
			var xp: int = (px + 1) % sz
			var dx: float = (h_buf[row_off + xp] - h_buf[row_off + xm]) * 3.2
			var dy: float = (h_buf[yp * sz + px] - h_buf[ym * sz + px]) * 3.2
			var n := Vector3(-dx, -dy, 1.0).normalized()
			nrm_img.set_pixel(px, py, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))

	det_img.generate_mipmaps()
	nrm_img.generate_mipmaps()
	return {
		"detail": ImageTexture.create_from_image(det_img),
		"normal": ImageTexture.create_from_image(nrm_img),
	}


# Cold alpine juniper / mountain heather broadleaf spray texture (256x256, muted cool sage & deep heather greens)
static func build_shrub_texture() -> ImageTexture:
	var sz: int = 256
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.14, 0.24, 0.18, 0.0))

	var rng := RandomNumberGenerator.new()
	rng.seed = 8191

	var c_stem_a := Color(0.20, 0.16, 0.12, 1.0)
	var c_stem_b := Color(0.28, 0.22, 0.16, 1.0)
	var c_leaf_dark := Color(0.10, 0.20, 0.15, 1.0)
	var c_leaf_mid := Color(0.16, 0.29, 0.20, 1.0)
	var c_leaf_lit := Color(0.24, 0.37, 0.25, 1.0)

	var stems: Array[Array] = [
		[Vector2(0.50, 0.03), Vector2(0.50, 0.86)],
		[Vector2(0.50, 0.18), Vector2(0.22, 0.48)],
		[Vector2(0.50, 0.24), Vector2(0.79, 0.52)],
		[Vector2(0.50, 0.44), Vector2(0.20, 0.74)],
		[Vector2(0.50, 0.48), Vector2(0.80, 0.76)],
		[Vector2(0.50, 0.66), Vector2(0.33, 0.90)],
		[Vector2(0.50, 0.68), Vector2(0.68, 0.90)],
	]

	for st in stems:
		_paint_segment(img, sz, st[0], st[1], 0.014, 0.005, c_stem_a, c_stem_b)

	for st in stems:
		var a: Vector2 = st[0]
		var b: Vector2 = st[1]
		var s_dir: Vector2 = (b - a).normalized()
		for li in 7:
			var t: float = 0.22 + 0.78 * (float(li) / 6.0)
			var anchor: Vector2 = a.lerp(b, t)
			for side_s in [-1.0, 1.0]:
				if li == 6 and side_s < 0.0:
					continue
				var leaf_ang: float = atan2(s_dir.y, s_dir.x) + (0.0 if li == 6 else side_s * (0.58 + (rng.randf() - 0.5) * 0.28))
				var l_dir := Vector2(cos(leaf_ang), sin(leaf_ang))
				var hl: float = 0.052 + rng.randf() * 0.032
				var hw: float = hl * (0.46 + rng.randf() * 0.14)
				var l_center: Vector2 = anchor + l_dir * (hl * 0.82)
				var cb: Color = c_leaf_dark.lerp(c_leaf_mid, rng.randf() * 0.65)
				var ct: Color = c_leaf_mid.lerp(c_leaf_lit, 0.35 + rng.randf() * 0.65)
				_paint_leaf_oval(img, sz, l_center, l_dir, hl, hw, cb, ct)

	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# Layered 3D crossed-card needle/leaf bough rosette (arched V-dihedral wing + 2 angled cross planes)
# Zero solid diamond/cone wedges; reads plush & airy from ground, side, and overhead views.
static func _add_crossed_bough_cluster(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	uvs: PackedVector2Array,
	origin: Vector3,
	out_dir: Vector3,
	bough_len: float,
	half_w: float,
	mid_y_off: float,
	tip_y_off: float,
	dihedral_y: float,
	c_root: Color,
	c_mid: Color,
	c_tip: Color,
	include_cross: bool = true
) -> void:
	var fwd: Vector3 = Vector3(out_dir.x, 0.0, out_dir.z)
	if fwd.length_squared() < 1e-5:
		fwd = Vector3.RIGHT
	else:
		fwd = fwd.normalized()
	var side := Vector3(-fwd.z, 0.0, fwd.x)

	var p_root := origin - fwd * 0.12
	var p_mid := origin + fwd * (bough_len * 0.52) + Vector3(0.0, mid_y_off, 0.0)
	var p_tip := origin + fwd * bough_len + Vector3(0.0, tip_y_off, 0.0)

	# 1. Primary 2-segment dihedral-creased V canopy wing (4 quads = 8 tris)
	var hw0: float = half_w * 0.78
	var hwm: float = half_w * 1.12
	var hwt: float = half_w * 0.84
	var dy_wing: float = -dihedral_y

	var r_l := p_root - side * hw0 + Vector3(0.0, dy_wing * 0.35, 0.0)
	var r_c := p_root
	var r_r := p_root + side * hw0 + Vector3(0.0, dy_wing * 0.35, 0.0)

	var m_l := p_mid - side * hwm + Vector3(0.0, dy_wing, 0.0)
	var m_c := p_mid
	var m_r := p_mid + side * hwm + Vector3(0.0, dy_wing, 0.0)

	var t_l := p_tip - side * hwt + Vector3(0.0, dy_wing * 0.75, 0.0)
	var t_c := p_tip
	var t_r := p_tip + side * hwt + Vector3(0.0, dy_wing * 0.75, 0.0)

	# Left half-wing (u 0.0..0.5, v 0.0..1.0)
	_add_flat_tri_uv(verts, norms, cols, uvs, r_l, r_c, m_c, c_root, c_root, c_mid, Vector2(0.0, 0.0), Vector2(0.5, 0.0), Vector2(0.5, 0.52))
	_add_flat_tri_uv(verts, norms, cols, uvs, r_l, m_c, m_l, c_root, c_mid, c_mid, Vector2(0.0, 0.0), Vector2(0.5, 0.52), Vector2(0.0, 0.52))
	_add_flat_tri_uv(verts, norms, cols, uvs, m_l, m_c, t_c, c_mid, c_mid, c_tip, Vector2(0.0, 0.52), Vector2(0.5, 0.52), Vector2(0.5, 1.0))
	_add_flat_tri_uv(verts, norms, cols, uvs, m_l, t_c, t_l, c_mid, c_tip, c_tip, Vector2(0.0, 0.52), Vector2(0.5, 1.0), Vector2(0.0, 1.0))

	# Right half-wing (u 0.5..1.0, v 0.0..1.0)
	_add_flat_tri_uv(verts, norms, cols, uvs, r_c, r_r, m_r, c_root, c_root, c_mid, Vector2(0.5, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 0.52))
	_add_flat_tri_uv(verts, norms, cols, uvs, r_c, m_r, m_c, c_root, c_mid, c_mid, Vector2(0.5, 0.0), Vector2(1.0, 0.52), Vector2(0.5, 0.52))
	_add_flat_tri_uv(verts, norms, cols, uvs, m_c, m_r, t_r, c_mid, c_mid, c_tip, Vector2(0.5, 0.52), Vector2(1.0, 0.52), Vector2(1.0, 1.0))
	_add_flat_tri_uv(verts, norms, cols, uvs, m_c, t_r, t_c, c_mid, c_tip, c_tip, Vector2(0.5, 0.52), Vector2(1.0, 1.0), Vector2(0.5, 1.0))

	if not include_cross:
		return

	# 2 & 3. Two angled vertical/diagonal cross planes so branch reads voluminous from eye-level & steep side views
	var spine_dir: Vector3 = (p_tip - p_root).normalized()
	var up_perp: Vector3 = side.cross(spine_dir).normalized()
	for roll_deg in [50.0, -50.0]:
		var roll_rad: float = deg_to_rad(roll_deg)
		var cross_axis: Vector3 = (side * cos(roll_rad) + up_perp * sin(roll_rad)).normalized()
		var cw0: float = half_w * 0.56
		var cwm: float = half_w * 0.78
		var cwt: float = half_w * 0.58
		var cr_a := p_root - cross_axis * cw0
		var cr_b := p_root + cross_axis * cw0
		var cm_a := p_mid - cross_axis * cwm
		var cm_b := p_mid + cross_axis * cwm
		var ct_a := p_tip - cross_axis * cwt
		var ct_b := p_tip + cross_axis * cwt
		_add_flat_tri_uv(verts, norms, cols, uvs, cr_a, cr_b, cm_b, c_root, c_root, c_mid, Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 0.52))
		_add_flat_tri_uv(verts, norms, cols, uvs, cr_a, cm_b, cm_a, c_root, c_mid, c_mid, Vector2(0.0, 0.0), Vector2(1.0, 0.52), Vector2(0.0, 0.52))
		_add_flat_tri_uv(verts, norms, cols, uvs, cm_a, cm_b, ct_b, c_mid, c_mid, c_tip, Vector2(0.0, 0.52), Vector2(1.0, 0.52), Vector2(1.0, 1.0))
		_add_flat_tri_uv(verts, norms, cols, uvs, cm_a, ct_b, ct_a, c_mid, c_tip, c_tip, Vector2(0.0, 0.52), Vector2(1.0, 1.0), Vector2(0.0, 1.0))


# Bushy tapered conifer crown cap (replaces skinny vertical candle spike; reads naturally from above & side)
static func _add_crown_spire_rosette(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	uvs: PackedVector2Array,
	base_pos: Vector3,
	width_r: float,
	height: float,
	c_base: Color,
	c_top: Color
) -> void:
	for pi in 3:
		var ang: float = (float(pi) / 3.0) * PI + 0.25
		var s := Vector3(cos(ang), 0.0, sin(ang))
		var p0 := base_pos - s * (width_r * 1.15)
		var p1 := base_pos + s * (width_r * 1.15)
		var p2 := base_pos + Vector3(0.0, height, 0.0) + s * (width_r * 0.24)
		var p3 := base_pos + Vector3(0.0, height, 0.0) - s * (width_r * 0.24)
		_add_flat_tri_uv(verts, norms, cols, uvs, p0, p1, p2, c_base, c_base, c_top, Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(0.68, 1.0))
		_add_flat_tri_uv(verts, norms, cols, uvs, p0, p2, p3, c_base, c_top, c_top, Vector2(0.0, 0.0), Vector2(0.68, 1.0), Vector2(0.32, 1.0))


# Firewatch-inspired conifer trunks + exposed woody structural limbs (variants 0..3)
# 0: Towering Old-Growth Fir, 1: Dense Alpine Spruce, 2: Open-Crown Ponderosa Pine, 3: Young Fir Sapling
static func build_pine_trunk_mesh(variant: int = 0) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()

	var rings: Array[Dictionary]
	var sides: int = 8
	if variant == 0:
		# Archetype 0: Towering Shoshone Old-Growth Douglas Fir (15.2m tall, wide majestic furrowed trunk + deep root skirt)
		rings = [
			{"y": -1.35, "r": 0.94, "off": Vector2.ZERO, "col": Color(0.38, 0.28, 0.21)},
			{"y": 0.0, "r": 0.80, "off": Vector2.ZERO, "col": Color(0.50, 0.37, 0.28)},
			{"y": 1.15, "r": 0.56, "off": Vector2(0.04, -0.02), "col": Color(0.70, 0.52, 0.39)},
			{"y": 4.40, "r": 0.42, "off": Vector2(0.10, -0.05), "col": Color(0.84, 0.64, 0.47)},
			{"y": 8.40, "r": 0.28, "off": Vector2(0.05, -0.02), "col": Color(0.86, 0.66, 0.49)},
			{"y": 12.20, "r": 0.14, "off": Vector2(-0.02, 0.02), "col": Color(0.78, 0.60, 0.45)},
			{"y": 15.20, "r": 0.04, "off": Vector2(-0.04, 0.03), "col": Color(0.70, 0.54, 0.40)},
		]
	elif variant == 1:
		# Archetype 1: Tall Slender Firewatch Lodgepole Pine (13.6m tall, graceful high crown + deep root skirt)
		rings = [
			{"y": -1.20, "r": 0.54, "off": Vector2.ZERO, "col": Color(0.36, 0.29, 0.24)},
			{"y": 0.0, "r": 0.44, "off": Vector2.ZERO, "col": Color(0.48, 0.39, 0.32)},
			{"y": 1.00, "r": 0.31, "off": Vector2(-0.03, 0.02), "col": Color(0.66, 0.54, 0.45)},
			{"y": 4.60, "r": 0.23, "off": Vector2(-0.07, 0.05), "col": Color(0.78, 0.64, 0.52)},
			{"y": 9.20, "r": 0.14, "off": Vector2(-0.01, 0.02), "col": Color(0.76, 0.62, 0.50)},
			{"y": 13.60, "r": 0.04, "off": Vector2(0.03, -0.01), "col": Color(0.70, 0.58, 0.48)},
		]
	elif variant == 2:
		# Archetype 2: Sunlit Open-Crown Ponderosa Pine (10.8m tall, warm cinnamon-orange bark + deep root skirt)
		rings = [
			{"y": -1.25, "r": 0.64, "off": Vector2.ZERO, "col": Color(0.42, 0.30, 0.21)},
			{"y": 0.0, "r": 0.52, "off": Vector2.ZERO, "col": Color(0.56, 0.40, 0.28)},
			{"y": 1.15, "r": 0.38, "off": Vector2(0.09, 0.03), "col": Color(0.80, 0.58, 0.40)},
			{"y": 4.00, "r": 0.28, "off": Vector2(0.24, 0.07), "col": Color(0.94, 0.70, 0.48)},
			{"y": 7.40, "r": 0.19, "off": Vector2(0.28, 0.02), "col": Color(0.90, 0.68, 0.46)},
			{"y": 10.60, "r": 0.07, "off": Vector2(0.18, -0.05), "col": Color(0.82, 0.62, 0.44)},
		]
	else:
		# Archetype 3: Young Understory Pine Sapling (5.2m tall + root skirt)
		sides = 6
		rings = [
			{"y": -0.90, "r": 0.30, "off": Vector2.ZERO, "col": Color(0.40, 0.30, 0.24)},
			{"y": 0.0, "r": 0.24, "off": Vector2.ZERO, "col": Color(0.52, 0.40, 0.32)},
			{"y": 0.75, "r": 0.17, "off": Vector2(0.02, 0.0), "col": Color(0.70, 0.56, 0.44)},
			{"y": 2.90, "r": 0.11, "off": Vector2(0.04, 0.02), "col": Color(0.78, 0.64, 0.50)},
			{"y": 5.20, "r": 0.035, "off": Vector2(0.01, 0.01), "col": Color(0.74, 0.60, 0.48)},
		]

	for ri in rings.size() - 1:
		var r0: float = float(rings[ri]["r"])
		var r1: float = float(rings[ri + 1]["r"])
		var y0: float = float(rings[ri]["y"])
		var y1: float = float(rings[ri + 1]["y"])
		var o0: Vector2 = rings[ri]["off"]
		var o1: Vector2 = rings[ri + 1]["off"]
		var c0: Color = rings[ri]["col"]
		var c1: Color = rings[ri + 1]["col"]

		for s in sides:
			var a0: float = (float(s) / float(sides)) * TAU
			var a1: float = (float((s + 1) % sides) / float(sides)) * TAU
			var root_flare0: float = 1.0 + (0.28 if (ri <= 1 and s % 2 == 0) else 0.0)
			var root_flare1: float = 1.0 + (0.28 if (ri <= 1 and ((s + 1) % sides) % 2 == 0) else 0.0)
			var ridge0: float = 0.87 if s % 2 == 0 else 1.04
			var ridge1: float = 0.87 if ((s + 1) % sides) % 2 == 0 else 1.04
			var ca0 := Color(c0.r * ridge0, c0.g * ridge0, c0.b * ridge0)
			var ca1 := Color(c0.r * ridge1, c0.g * ridge1, c0.b * ridge1)
			var cb0 := Color(c1.r * ridge0, c1.g * ridge0, c1.b * ridge0)
			var cb1 := Color(c1.r * ridge1, c1.g * ridge1, c1.b * ridge1)

			var p00 := Vector3(o0.x + cos(a0) * r0 * root_flare0, y0, o0.y + sin(a0) * r0 * root_flare0)
			var p10 := Vector3(o0.x + cos(a1) * r0 * root_flare1, y0, o0.y + sin(a1) * r0 * root_flare1)
			var p01 := Vector3(o1.x + cos(a0) * r1, y1, o1.y + sin(a0) * r1)
			var p11 := Vector3(o1.x + cos(a1) * r1, y1, o1.y + sin(a1) * r1)

			_add_flat_tri(verts, norms, cols, p00, p10, p01, ca0, ca1, cb0)
			_add_flat_tri(verts, norms, cols, p10, p11, p01, ca1, cb1, cb0)

	var c_limb_a := Color(0.68, 0.55, 0.42)
	var c_limb_b := Color(0.50, 0.41, 0.32)
	# Flared structural roots plunging steeply into alpine slopes (never hanging in mid-air on hills)
	var n_roots: int = 3 if variant == 3 else 4
	var root_r: float = 0.24 if variant == 3 else (0.50 if variant == 0 else 0.42)
	for r_i in n_roots:
		var ra: float = float(r_i) * (TAU / float(n_roots)) + 0.45 * float(variant)
		var r_dir := Vector3(cos(ra), 0.0, sin(ra))
		_add_taper_tube(verts, norms, cols, r_dir * (root_r * 0.35) + Vector3(0.0, 0.65, 0.0), r_dir * (root_r * 1.55) + Vector3(0.0, -0.78, 0.0), root_r * 0.44, root_r * 0.16, c_limb_a, c_limb_b, 5, false)

	if variant == 0:
		# Structural woody limbs tucked cleanly inside the foliage canopy (no goofy bare lower sticks!)
		_add_taper_tube(verts, norms, cols, Vector3(0.08, 4.10, -0.04), Vector3(1.85, 3.85, 0.65), 0.11, 0.032, c_limb_a, c_limb_b, 5)
		_add_taper_tube(verts, norms, cols, Vector3(0.08, 4.35, -0.04), Vector3(-1.75, 4.05, -0.78), 0.11, 0.032, c_limb_a, c_limb_b, 5)
		_add_taper_tube(verts, norms, cols, Vector3(0.06, 5.75, -0.02), Vector3(-0.48, 5.65, 1.85), 0.10, 0.028, c_limb_a, c_limb_b, 5)
		_add_taper_tube(verts, norms, cols, Vector3(0.05, 7.10, -0.02), Vector3(1.55, 7.05, -1.20), 0.09, 0.025, c_limb_a, c_limb_b, 5)
		_add_taper_tube(verts, norms, cols, Vector3(0.04, 8.60, -0.01), Vector3(-1.35, 8.70, 0.68), 0.08, 0.022, c_limb_a, c_limb_b, 5)
	elif variant == 1:
		# Slender Lodgepole limbs tucked cleanly into upper bough crown
		_add_taper_tube(verts, norms, cols, Vector3(-0.05, 4.65, 0.04), Vector3(1.25, 4.45, 0.52), 0.08, 0.022, c_limb_a, c_limb_b, 5)
		_add_taper_tube(verts, norms, cols, Vector3(-0.04, 5.90, 0.03), Vector3(-1.18, 5.75, -0.48), 0.075, 0.020, c_limb_a, c_limb_b, 5)
		_add_taper_tube(verts, norms, cols, Vector3(-0.02, 7.25, 0.02), Vector3(0.32, 7.15, -1.10), 0.07, 0.018, c_limb_a, c_limb_b, 5)
	elif variant == 2:
		# Ponderosa Pine sculptural limbs supporting asymmetric needle bough cushions
		_add_taper_tube(verts, norms, cols, Vector3(0.22, 3.65, 0.06), Vector3(1.62, 4.15, 0.56), 0.125, 0.036, c_limb_a, c_limb_b, 5)
		_add_taper_tube(verts, norms, cols, Vector3(0.25, 4.80, 0.05), Vector3(-1.28, 5.30, -0.92), 0.115, 0.034, c_limb_a, c_limb_b, 5)
		_add_taper_tube(verts, norms, cols, Vector3(0.26, 6.00, 0.03), Vector3(1.48, 6.50, -0.88), 0.105, 0.030, c_limb_a, c_limb_b, 5)
		_add_taper_tube(verts, norms, cols, Vector3(0.24, 7.15, 0.00), Vector3(-0.98, 7.75, 1.05), 0.095, 0.026, c_limb_a, c_limb_b, 5)
		_add_taper_tube(verts, norms, cols, Vector3(0.20, 8.20, -0.02), Vector3(0.88, 8.80, 0.88), 0.085, 0.024, c_limb_a, c_limb_b, 5)
	else:
		_add_taper_tube(verts, norms, cols, Vector3(0.02, 1.35, 0.01), Vector3(0.68, 1.28, 0.30), 0.048, 0.015, c_limb_a, c_limb_b, 4)
		_add_taper_tube(verts, norms, cols, Vector3(0.03, 2.25, 0.02), Vector3(-0.62, 2.20, -0.28), 0.042, 0.014, c_limb_a, c_limb_b, 4)

	return _finalize_mesh(verts, norms, cols)


# Distant LOD tiered conifer silhouette (matches exact tiered outline & dark spruce tone of near trees — zero pop!)
static func _add_lod_pine_silhouette(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	uvs: PackedVector2Array,
	y_bot: float,
	y_top: float,
	base_r: float,
	c_bot: Color,
	c_top: Color
) -> void:
	var h: float = y_top - y_bot
	var n_tiers: int = 5
	# Darken LOD slightly to match self-shadowed dense boughs of the full-detail tree
	var cb_m: Color = c_bot * 0.78
	var ct_m: Color = c_top * 0.84
	for ti in n_tiers:
		var t0: float = float(ti) / float(n_tiers)
		var yb: float = y_bot + h * t0
		var tier_h: float = (h / float(n_tiers)) * 1.32
		var r_here: float = base_r * lerpf(1.02, 0.24, pow(t0, 0.88))
		var c0: Color = cb_m.lerp(ct_m, t0 * 0.75)
		var c1: Color = cb_m.lerp(ct_m, minf(1.0, t0 * 0.75 + 0.25))
		# 3 radially angled bough wings per tier (matches full tree's horizontal bough silhouette from side & top)
		for bi in 3:
			var ang: float = (float(bi) / 3.0) * TAU + float(ti) * 0.78
			var fwd := Vector3(cos(ang), 0.0, sin(ang))
			var side := Vector3(-fwd.z, 0.0, fwd.x)
			var p_in := Vector3(0.0, yb + tier_h * 0.35, 0.0) - fwd * (r_here * 0.18)
			var p_out := Vector3(0.0, yb - tier_h * 0.22, 0.0) + fwd * r_here
			var hw: float = r_here * 0.68
			# Angled canopy card
			var q0 := p_in - side * (hw * 0.55)
			var q1 := p_in + side * (hw * 0.55)
			var q2 := p_out + side * hw
			var q3 := p_out - side * hw
			_add_flat_tri_uv(verts, norms, cols, uvs, q0, q1, q2, c0, c0, c1, Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0))
			_add_flat_tri_uv(verts, norms, cols, uvs, q0, q2, q3, c0, c1, c1, Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0))
			# Vertical cross-card so side silhouette is 100% full
			var v0 := p_in + Vector3(0.0, -tier_h * 0.35, 0.0)
			var v1 := p_in + Vector3(0.0, tier_h * 0.45, 0.0)
			var v2 := p_out + Vector3(0.0, tier_h * 0.32, 0.0)
			var v3 := p_out + Vector3(0.0, -tier_h * 0.30, 0.0)
			_add_flat_tri_uv(verts, norms, cols, uvs, v0, v1, v2, c0, c1, c1, Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0))
			_add_flat_tri_uv(verts, norms, cols, uvs, v0, v2, v3, c0, c1, c0, Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0))


# Firewatch-inspired feathery layered conifer boughs (variants 0..3) + full-silhouette distant LOD
static func build_pine_foliage_mesh(variant: int = 0, lod: bool = false) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()

	# Balanced sunlit-to-shaded vertex modulation (pairs with painterly spruce-teal -> olive-pine bough texture)
	var c_root := Color(0.82, 0.88, 0.86)
	var c_mid := Color(1.02, 1.06, 1.00)
	var c_tip := Color(1.18, 1.18, 1.04)

	if lod:
		if variant == 0:
			_add_lod_pine_silhouette(verts, norms, cols, uvs, 3.6, 16.4, 3.8, c_root, c_tip)
		elif variant == 1:
			_add_lod_pine_silhouette(verts, norms, cols, uvs, 4.2, 14.6, 2.5, c_root, c_tip)
		elif variant == 2:
			_add_lod_pine_silhouette(verts, norms, cols, uvs, 4.0, 11.8, 3.4, Color(0.88, 0.90, 0.78), Color(1.22, 1.18, 0.96))
		else:
			_add_lod_pine_silhouette(verts, norms, cols, uvs, 1.1, 6.0, 1.7, c_root, c_tip)
		return _finalize_mesh(verts, norms, cols, uvs)

	if variant == 0:
		# Archetype 0: Towering Shoshone Old-Growth Douglas Fir (tall, feathery irregular drooping boughs + sky gaps)
		var tiers: Array[Dictionary] = [
			{"y": 3.80, "len": 4.05, "hw": 1.65, "my": 0.08, "ty": -0.78, "dh": 0.30, "n": 6, "rot": 0.18, "lean": Vector2(0.08, -0.04)},
			{"y": 5.35, "len": 3.70, "hw": 1.54, "my": 0.10, "ty": -0.58, "dh": 0.28, "n": 6, "rot": 0.76, "lean": Vector2(0.06, -0.03)},
			{"y": 6.85, "len": 3.30, "hw": 1.42, "my": 0.14, "ty": -0.40, "dh": 0.24, "n": 5, "rot": 1.32, "lean": Vector2(0.05, -0.02)},
			{"y": 8.35, "len": 2.85, "hw": 1.28, "my": 0.16, "ty": -0.22, "dh": 0.22, "n": 5, "rot": 0.40, "lean": Vector2(0.03, -0.01)},
			{"y": 9.80, "len": 2.38, "hw": 1.12, "my": 0.18, "ty": -0.06, "dh": 0.20, "n": 5, "rot": 1.02, "lean": Vector2(0.01, 0.00)},
			{"y": 11.20, "len": 1.90, "hw": 0.95, "my": 0.20, "ty": 0.10, "dh": 0.17, "n": 4, "rot": 0.24, "lean": Vector2(-0.01, 0.01)},
			{"y": 12.60, "len": 1.48, "hw": 0.80, "my": 0.16, "ty": 0.12, "dh": 0.14, "n": 4, "rot": 0.88, "lean": Vector2(-0.02, 0.02)},
			{"y": 13.75, "len": 1.06, "hw": 0.62, "my": 0.14, "ty": 0.22, "dh": 0.12, "n": 4, "rot": 0.32, "lean": Vector2(-0.03, 0.03)},
			{"y": 14.60, "len": 0.68, "hw": 0.44, "my": 0.12, "ty": 0.26, "dh": 0.10, "n": 4, "rot": 0.95, "lean": Vector2(-0.04, 0.03)},
		]
		for ti in tiers.size():
			var t: Dictionary = tiers[ti]
			var yb: float = float(t["y"])
			var n_b: int = int(t["n"])
			var lean: Vector2 = t["lean"]
			var top_w: float = float(ti) / float(tiers.size() - 1)
			var tc_mid: Color = c_mid.lerp(c_tip, top_w * 0.22)
			var tc_tip: Color = c_tip * (1.0 + top_w * 0.06)
			for bi in n_b:
				var ang: float = float(t["rot"]) + (float(bi) / float(n_b)) * TAU + sin(float(bi * 7 + ti * 11)) * 0.28
				var b_len: float = float(t["len"]) * (0.78 + 0.34 * cos(float(bi * 5 + ti * 3)))
				var y_jit: float = sin(float(bi * 9 + ti * 5)) * 0.26
				_add_crossed_bough_cluster(
					verts, norms, cols, uvs,
					Vector3(lean.x, yb + y_jit, lean.y), Vector3(cos(ang), 0.0, sin(ang)),
					b_len, float(t["hw"]), float(t["my"]), float(t["ty"]), float(t["dh"]),
					c_root, tc_mid, tc_tip, true
				)
		_add_crown_spire_rosette(verts, norms, cols, uvs, Vector3(-0.04, 14.95, 0.03), 0.56, 1.25, c_root.lerp(c_mid, 0.5), c_mid.lerp(c_tip, 0.65))

	elif variant == 1:
		# Archetype 1: Tall Slender Firewatch Lodgepole Pine (narrow towering spire with irregular clustered boughs)
		c_root = Color(0.76, 0.86, 0.88)
		c_mid = Color(0.96, 1.04, 1.02)
		c_tip = Color(1.12, 1.16, 1.06)
		var tiers: Array[Dictionary] = [
			{"y": 4.20, "len": 2.45, "hw": 1.15, "my": 0.05, "ty": -0.62, "dh": 0.22, "n": 5, "rot": 0.14, "lean": Vector2(-0.06, 0.04)},
			{"y": 5.55, "len": 2.30, "hw": 1.10, "my": 0.08, "ty": -0.46, "dh": 0.20, "n": 5, "rot": 0.78, "lean": Vector2(-0.05, 0.04)},
			{"y": 6.90, "len": 2.15, "hw": 1.04, "my": 0.12, "ty": -0.32, "dh": 0.19, "n": 5, "rot": 1.42, "lean": Vector2(-0.03, 0.03)},
			{"y": 8.20, "len": 1.92, "hw": 0.96, "my": 0.14, "ty": -0.18, "dh": 0.18, "n": 4, "rot": 0.35, "lean": Vector2(-0.01, 0.02)},
			{"y": 9.45, "len": 1.65, "hw": 0.86, "my": 0.16, "ty": -0.04, "dh": 0.16, "n": 4, "rot": 1.05, "lean": Vector2(0.00, 0.01)},
			{"y": 10.65, "len": 1.32, "hw": 0.72, "my": 0.18, "ty": 0.10, "dh": 0.14, "n": 4, "rot": 0.26, "lean": Vector2(0.01, 0.00)},
			{"y": 11.75, "len": 1.02, "hw": 0.58, "my": 0.14, "ty": 0.16, "dh": 0.12, "n": 4, "rot": 0.92, "lean": Vector2(0.02, -0.01)},
			{"y": 12.68, "len": 0.68, "hw": 0.44, "my": 0.12, "ty": 0.22, "dh": 0.10, "n": 4, "rot": 0.35, "lean": Vector2(0.03, -0.01)},
		]
		for ti in tiers.size():
			var t: Dictionary = tiers[ti]
			var yb: float = float(t["y"])
			var n_b: int = int(t["n"])
			var lean: Vector2 = t["lean"]
			var top_w: float = float(ti) / float(tiers.size() - 1)
			for bi in n_b:
				var ang: float = float(t["rot"]) + (float(bi) / float(n_b)) * TAU + cos(float(bi * 5 + ti * 9)) * 0.25
				var b_len: float = float(t["len"]) * (0.76 + 0.36 * sin(float(bi * 3 + ti * 2)))
				_add_crossed_bough_cluster(
					verts, norms, cols, uvs,
					Vector3(lean.x, yb + sin(float(bi * 7 + ti)) * 0.22, lean.y), Vector3(cos(ang), 0.0, sin(ang)),
					b_len, float(t["hw"]), float(t["my"]), float(t["ty"]), float(t["dh"]),
					c_root, c_mid.lerp(c_tip, top_w * 0.22), c_tip, true
				)
		_add_crown_spire_rosette(verts, norms, cols, uvs, Vector3(0.03, 13.15, -0.01), 0.48, 1.15, c_root.lerp(c_mid, 0.5), c_mid.lerp(c_tip, 0.65))

	elif variant == 2:
		# Archetype 2: Sunlit Open-Crown Ponderosa Pine (warm olive-pine boughs perched on exposed limbs + broad crown)
		c_root = Color(0.86, 0.88, 0.76)
		c_mid = Color(1.06, 1.08, 0.92)
		c_tip = Color(1.22, 1.20, 0.98)
		var pads: Array[Dictionary] = [
			{"orig": Vector3(1.05, 3.60, 0.36), "dir": Vector3(0.94, 0.0, 0.34), "len": 2.35, "hw": 1.32, "my": 0.22, "ty": -0.18},
			{"orig": Vector3(1.65, 3.85, 0.58), "dir": Vector3(0.45, 0.0, -0.89), "len": 1.95, "hw": 1.18, "my": 0.20, "ty": -0.10},
			{"orig": Vector3(-0.82, 4.90, -0.62), "dir": Vector3(-0.80, 0.0, -0.60), "len": 2.45, "hw": 1.35, "my": 0.24, "ty": -0.12},
			{"orig": Vector3(-1.35, 5.20, -0.96), "dir": Vector3(-0.18, 0.0, 0.98), "len": 2.00, "hw": 1.18, "my": 0.18, "ty": -0.06},
			{"orig": Vector3(0.98, 6.20, -0.60), "dir": Vector3(0.85, 0.0, -0.52), "len": 2.48, "hw": 1.36, "my": 0.24, "ty": -0.06},
			{"orig": Vector3(1.55, 6.55, -0.92), "dir": Vector3(-0.32, 0.0, 0.94), "len": 1.98, "hw": 1.16, "my": 0.20, "ty": 0.02},
			{"orig": Vector3(-0.68, 7.65, 0.82), "dir": Vector3(-0.64, 0.0, 0.76), "len": 2.25, "hw": 1.26, "my": 0.24, "ty": 0.04},
			{"orig": Vector3(0.68, 8.75, 0.68), "dir": Vector3(0.70, 0.0, 0.71), "len": 2.10, "hw": 1.20, "my": 0.24, "ty": 0.10},
		]
		for p in pads:
			_add_crossed_bough_cluster(
				verts, norms, cols, uvs, p["orig"], p["dir"],
				float(p["len"]), float(p["hw"]), float(p["my"]), float(p["ty"]), 0.22,
				c_root, c_mid, c_tip, true
			)
		for bi in 6:
			var ang: float = (float(bi) / 6.0) * TAU + 0.3
			_add_crossed_bough_cluster(
				verts, norms, cols, uvs,
				Vector3(0.18, 9.65, -0.05), Vector3(cos(ang), 0.0, sin(ang)),
				2.25, 1.22, 0.28, 0.10, 0.18, c_root, c_mid, c_tip, true
			)
		_add_crown_spire_rosette(verts, norms, cols, uvs, Vector3(0.18, 10.05, -0.05), 1.05, 1.55, c_root.lerp(c_mid, 0.55), c_tip)

	else:
		# Archetype 3: Feathery Young Understory Pine Sapling (like foreground right of Firewatch!)
		var sap_tiers: Array[Dictionary] = [
			{"y": 1.05, "len": 1.75, "hw": 0.84, "my": 0.10, "ty": -0.22, "n": 5, "rot": 0.22},
			{"y": 1.95, "len": 1.52, "hw": 0.76, "my": 0.12, "ty": -0.10, "n": 5, "rot": 0.88},
			{"y": 2.85, "len": 1.25, "hw": 0.64, "my": 0.14, "ty": 0.02, "n": 4, "rot": 0.42},
			{"y": 3.70, "len": 0.94, "hw": 0.50, "my": 0.14, "ty": 0.14, "n": 4, "rot": 1.05},
			{"y": 4.45, "len": 0.64, "hw": 0.38, "my": 0.12, "ty": 0.22, "n": 3, "rot": 0.35},
		]
		for ti in sap_tiers.size():
			var t: Dictionary = sap_tiers[ti]
			var n_b: int = int(t["n"])
			for bi in n_b:
				var ang: float = float(t["rot"]) + (float(bi) / float(n_b)) * TAU
				_add_crossed_bough_cluster(
					verts, norms, cols, uvs,
					Vector3(0.02, float(t["y"]), 0.01), Vector3(cos(ang), 0.0, sin(ang)),
					float(t["len"]), float(t["hw"]), float(t["my"]), float(t["ty"]), 0.14,
					c_root, c_mid, c_tip, true
				)
		_add_crown_spire_rosette(verts, norms, cols, uvs, Vector3(0.01, 4.75, 0.01), 0.46, 1.15, c_root.lerp(c_mid, 0.50), c_tip)

	return _finalize_mesh(verts, norms, cols, uvs)


# Weathered pale dead snag with broken jagged limbs & solid roots
static func build_dead_snag_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()

	var c_root := Color(0.42, 0.37, 0.32)
	var c_base := Color(0.58, 0.52, 0.45)
	var c_mid := Color(0.76, 0.71, 0.63)
	var c_top := Color(0.88, 0.84, 0.76)
	_add_taper_tube(verts, norms, cols, Vector3(0.0, -1.25, 0.0), Vector3(0.0, 0.0, 0.0), 0.58, 0.48, c_root, c_base, 7, false)
	_add_taper_tube(verts, norms, cols, Vector3(0.0, 0.0, 0.0), Vector3(0.08, 2.35, -0.05), 0.48, 0.27, c_base, c_mid, 7)
	_add_taper_tube(verts, norms, cols, Vector3(0.08, 2.35, -0.05), Vector3(0.22, 5.10, 0.10), 0.27, 0.16, c_mid, c_top, 6)
	_add_taper_tube(verts, norms, cols, Vector3(0.22, 5.10, 0.10), Vector3(0.08, 7.10, 0.04), 0.16, 0.04, c_top, c_top, 5)
	_add_taper_tube(verts, norms, cols, Vector3(0.11, 2.60, 0.00), Vector3(1.38, 3.45, 0.54), 0.12, 0.03, c_mid, c_top, 5)
	_add_taper_tube(verts, norms, cols, Vector3(0.15, 3.85, 0.06), Vector3(-1.20, 4.70, -0.42), 0.10, 0.025, c_mid, c_top, 5)
	_add_taper_tube(verts, norms, cols, Vector3(0.17, 4.90, 0.08), Vector3(0.75, 5.95, -0.58), 0.08, 0.02, c_top, c_top, 5)
	_add_taper_tube(verts, norms, cols, Vector3(0.13, 3.30, 0.04), Vector3(-0.35, 4.05, 0.92), 0.09, 0.025, c_mid, c_top, 5)

	return _finalize_mesh(verts, norms, cols)


# Low, grounded cold-alpine juniper & mountain heather shrub (muted blue-sage/heather greens, sits naturally in meadow)
static func build_shrub_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()

	var c_root := Color(0.68, 0.74, 0.72)
	var c_mid := Color(0.88, 0.94, 0.90)
	var c_tip := Color(1.00, 1.04, 0.96)

	for si in 6:
		var ang: float = (float(si) / 6.0) * TAU + sin(float(si) * 2.3) * 0.28
		var is_upper: bool = (si % 2 == 0)
		var b_len: float = 0.78 if is_upper else 1.05
		var mid_y: float = 0.30 if is_upper else 0.16
		var tip_y: float = 0.48 if is_upper else 0.22
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		_add_crossed_bough_cluster(
			verts, norms, cols, uvs,
			Vector3(0.0, -0.04, 0.0), dir,
			b_len, 0.46 if is_upper else 0.56,
			mid_y, tip_y, 0.10, c_root, c_mid, c_tip, true
		)

	return _finalize_mesh(verts, norms, cols, uvs)


# Compact, hillside-hugging alpine meadow grass cluster (6 tight sub-tufts within 0.52m radius, 30 slender blades)
static func build_grass_tuft_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()

	var rng := RandomNumberGenerator.new()
	rng.seed = 2029

	var clump_offsets: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(0.36, 0.16),
		Vector2(-0.34, 0.24),
		Vector2(0.12, -0.38),
		Vector2(-0.32, -0.28),
		Vector2(0.46, -0.22),
	]
	for ci in clump_offsets.size():
		var off: Vector2 = clump_offsets[ci]
		var tuft_scale: float = 1.05 if ci == 0 else (0.78 + rng.randf() * 0.34)
		var n_blades: int = 5
		for bi in n_blades:
			var ang: float = (float(bi) / float(n_blades)) * TAU + (rng.randf() - 0.5) * 0.65
			var dist_off: float = 0.02 + rng.randf() * 0.14
			var dir := Vector3(cos(ang), 0.0, sin(ang))
			var side := Vector3(-sin(ang), 0.0, cos(ang))
			# Root sits 5cm below origin so every blade anchors seamlessly into ground without burying short blades
			var base_c := Vector3(off.x, -0.05, off.y) + dir * dist_off
			var h: float = (0.46 + rng.randf() * 0.44) * tuft_scale
			var lean: float = (0.18 + rng.randf() * 0.28) * tuft_scale
			var hw: float = 0.050 + rng.randf() * 0.024
			var warm_v: float = rng.randf()

			# Soft grounded root-to-sunlit-tip gradient (eliminates sharp pasted-on triangles)
			var c_root := Color(0.56, 0.60, 0.50)
			var c_mid := Color(lerpf(0.88, 0.98, warm_v), lerpf(0.94, 0.96, warm_v), 0.84)
			var c_tip := Color(lerpf(1.04, 1.16, warm_v), lerpf(1.10, 1.12, warm_v), 0.92)

			var p0 := base_c - side * hw
			var p1 := base_c + side * hw
			var m_c := base_c + dir * (lean * 0.44) + Vector3(0.0, h * 0.58, 0.0)
			var m0 := m_c - side * (hw * 0.52)
			var m1 := m_c + side * (hw * 0.52)
			var tip := base_c + dir * lean + Vector3(0.0, h, 0.0)

			_add_flat_tri_uv(verts, norms, cols, uvs, p0, p1, m1, c_root, c_root, c_mid, Vector2(warm_v, 0.0), Vector2(warm_v, 0.0), Vector2(warm_v, 0.55))
			_add_flat_tri_uv(verts, norms, cols, uvs, p0, m1, m0, c_root, c_mid, c_mid, Vector2(warm_v, 0.0), Vector2(warm_v, 0.55), Vector2(warm_v, 0.55))
			_add_flat_tri_uv(verts, norms, cols, uvs, m0, m1, tip, c_mid, c_mid, c_tip, Vector2(warm_v, 0.55), Vector2(warm_v, 0.55), Vector2(warm_v, 1.0))

	return _finalize_mesh(verts, norms, cols, uvs)


# Solid watertight fallen full-length alpine conifer trunk (16.5m long, slimmer realistic taper + cold moss on top)
static func build_fallen_log_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()

	var segs: int = 8
	var sides: int = 7
	var log_len: float = 16.5
	for si in segs:
		var t0: float = float(si) / float(segs)
		var t1: float = float(si + 1) / float(segs)
		var x0: float = (t0 - 0.5) * log_len
		var x1: float = (t1 - 0.5) * log_len
		var r0: float = lerpf(0.36, 0.13, t0)
		var r1: float = lerpf(0.36, 0.13, t1)
		for s in sides:
			var a0: float = (float(s) / float(sides)) * TAU
			var a1: float = (float((s + 1) % sides) / float(sides)) * TAU
			var moss0: float = clampf(sin(a0) * 0.5 + 0.5, 0.0, 1.0)
			var moss1: float = clampf(sin(a1) * 0.5 + 0.5, 0.0, 1.0)
			var c0 := Color(lerpf(0.64, 0.44, moss0 * 0.58), lerpf(0.56, 0.62, moss0 * 0.58), lerpf(0.48, 0.48, moss0 * 0.58))
			var c1 := Color(lerpf(0.64, 0.44, moss1 * 0.58), lerpf(0.56, 0.62, moss1 * 0.58), lerpf(0.48, 0.48, moss1 * 0.58))
			var p00 := Vector3(x0, sin(a0) * r0 + r0 * 0.55, cos(a0) * r0)
			var p10 := Vector3(x0, sin(a1) * r0 + r0 * 0.55, cos(a1) * r0)
			var p01 := Vector3(x1, sin(a0) * r1 + r1 * 0.55, cos(a0) * r1)
			var p11 := Vector3(x1, sin(a1) * r1 + r1 * 0.55, cos(a1) * r1)
			_add_flat_tri(verts, norms, cols, p00, p10, p01, c0, c1, c0)
			_add_flat_tri(verts, norms, cols, p10, p11, p01, c1, c1, c0)

	# Solid wood-grain end caps so the log never looks hollow
	var c_heart := Color(0.78, 0.68, 0.54)
	var x_a: float = -0.5 * log_len
	var x_b: float = 0.5 * log_len
	var ca_center := Vector3(x_a, 0.36 * 0.55, 0.0)
	var cb_center := Vector3(x_b, 0.13 * 0.55, 0.0)
	for s in sides:
		var a0: float = (float(s) / float(sides)) * TAU
		var a1: float = (float((s + 1) % sides) / float(sides)) * TAU
		var pa0 := Vector3(x_a, sin(a0) * 0.36 + 0.36 * 0.55, cos(a0) * 0.36)
		var pa1 := Vector3(x_a, sin(a1) * 0.36 + 0.36 * 0.55, cos(a1) * 0.36)
		_add_flat_tri(verts, norms, cols, ca_center, pa1, pa0, c_heart, c_heart, c_heart)
		var pb0 := Vector3(x_b, sin(a0) * 0.13 + 0.13 * 0.55, cos(a0) * 0.13)
		var pb1 := Vector3(x_b, sin(a1) * 0.13 + 0.13 * 0.55, cos(a1) * 0.13)
		_add_flat_tri(verts, norms, cols, cb_center, pb0, pb1, c_heart, c_heart, c_heart)

	# Subtle snapped branch stubs along the fallen conifer trunk
	_add_taper_tube(verts, norms, cols, Vector3(-1.4, 0.26, 0.0), Vector3(-0.6, 0.72, 0.38), 0.11, 0.035, Color(0.62, 0.56, 0.50), Color(0.76, 0.70, 0.62), 5, true)
	_add_taper_tube(verts, norms, cols, Vector3(2.8, 0.20, 0.0), Vector3(3.5, 0.58, -0.32), 0.085, 0.028, Color(0.62, 0.56, 0.50), Color(0.76, 0.70, 0.62), 5, true)
	return _finalize_mesh(verts, norms, cols)


# Noise-displaced faceted granite boulders & alpine rock formations:
# 0-2 = boulders, 3 = mossy slab, 4 = 3-stone cluster, 5 = angular outcrop, 6 = stratified erratic ledge, 7 = jagged crag spire, 8 = 4-stone alpine scree
static func build_boulder_mesh(variant: int = 0) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()

	var parts: Array[Dictionary] = []
	if variant == 4:
		parts = [
			{"off": Vector3(-0.42, -0.05, 0.15), "sc": Vector3(0.68, 0.46, 0.62), "seed": 31.4},
			{"off": Vector3(0.45, -0.08, -0.18), "sc": Vector3(0.56, 0.42, 0.52), "seed": 47.2},
			{"off": Vector3(0.06, -0.10, 0.48), "sc": Vector3(0.48, 0.34, 0.45), "seed": 63.9},
		]
	elif variant == 6:
		# Layered wide glacial erratic slab
		parts = [
			{"off": Vector3(0.0, -0.08, 0.0), "sc": Vector3(1.45, 0.48, 1.15), "seed": 77.3},
			{"off": Vector3(0.32, 0.22, -0.16), "sc": Vector3(0.92, 0.36, 0.78), "seed": 91.6},
		]
	elif variant == 7:
		# Tall angular crag stone + shoulder buttress
		parts = [
			{"off": Vector3(0.0, 0.18, 0.0), "sc": Vector3(0.86, 1.55, 0.78), "seed": 114.2},
			{"off": Vector3(-0.52, -0.15, 0.22), "sc": Vector3(0.65, 0.72, 0.62), "seed": 129.8},
		]
	elif variant == 8:
		# 4-stone half-buried alpine scree cluster
		parts = [
			{"off": Vector3(-0.55, -0.12, 0.24), "sc": Vector3(0.64, 0.42, 0.58), "seed": 141.5},
			{"off": Vector3(0.48, -0.14, 0.35), "sc": Vector3(0.52, 0.34, 0.48), "seed": 157.1},
			{"off": Vector3(0.15, -0.10, -0.45), "sc": Vector3(0.72, 0.48, 0.60), "seed": 173.4},
			{"off": Vector3(-0.18, -0.18, -0.12), "sc": Vector3(0.44, 0.30, 0.42), "seed": 189.9},
		]
	else:
		parts = [{"off": Vector3.ZERO, "sc": Vector3.ONE, "seed": float(variant) * 11.7 + 2.3}]

	for pt in parts:
		var base := SphereMesh.new()
		base.radius = 1.0
		base.height = 1.85
		base.radial_segments = 8
		base.rings = 4
		var raw_arrays: Array = base.get_mesh_arrays()
		var raw_verts: PackedVector3Array = raw_arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = raw_arrays[Mesh.ARRAY_INDEX]

		var seed_v: float = float(pt["seed"])
		var seed_off := Vector3(seed_v, seed_v * 0.7 + 7.9, seed_v * 1.1 - 3.4)
		var pt_off: Vector3 = pt["off"]
		var pt_sc: Vector3 = pt["sc"]
		var displaced := PackedVector3Array()
		displaced.resize(raw_verts.size())

		for i in raw_verts.size():
			var v: Vector3 = raw_verts[i]
			var n: float = AscentMath.fbm3d(v.x * 1.45 + seed_off.x, v.y * 1.45 + seed_off.y, v.z * 1.45 + seed_off.z, 2)
			var ridge: float = 1.0 - absf(AscentMath.noise3d(v.x * 2.3 - seed_off.z, v.y * 2.3, v.z * 2.3 + seed_off.x) * 2.0 - 1.0)
			var disp: float = 0.72 + n * 0.42 + ridge * 0.16
			var y_mod: float = v.y * (0.72 if v.y < 0.0 else 1.0)
			if variant == 3:
				y_mod *= 0.48
			elif variant == 5:
				y_mod *= 1.38
			elif variant == 6 and v.y > 0.25:
				# Flatten top of glacial erratic ledge
				y_mod = lerpf(y_mod, 0.42, 0.55)
			displaced[i] = Vector3(v.x * disp * pt_sc.x, y_mod * disp * pt_sc.y, v.z * disp * pt_sc.z) + pt_off

		for i in range(0, indices.size(), 3):
			var a: Vector3 = displaced[indices[i]]
			var b: Vector3 = displaced[indices[i + 1]]
			var c: Vector3 = displaced[indices[i + 2]]
			var face_n: Vector3 = (c - a).cross(b - a)
			if face_n.length_squared() < 1e-8:
				continue
			face_n = face_n.normalized()
			var up_shade: float = clampf(0.80 + face_n.y * 0.26, 0.60, 1.12)
			var col := Color(up_shade * 0.96, up_shade * 1.00, up_shade * 1.06)
			if (variant == 3 or variant == 6) and face_n.y > 0.42:
				col = col.lerp(Color(0.46, 0.62, 0.50), clampf((face_n.y - 0.42) * 1.0, 0.0, 0.52))
			elif variant == 7:
				col *= Color(0.86, 0.90, 0.98)
			_add_flat_tri(verts, norms, cols, a, b, c, col, col, col)

	return _finalize_mesh(verts, norms, cols)


# Sleek alpine bird silhouette for circling above Stage I canopy
static func build_bird_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()

	var c_body := Color(0.16, 0.17, 0.20)
	var c_wing := Color(0.24, 0.25, 0.29)
	var nose := Vector3(0.0, 0.0, -0.45)
	var tail_l := Vector3(-0.14, 0.02, 0.36)
	var tail_r := Vector3(0.14, 0.02, 0.36)
	var mid_c := Vector3(0.0, 0.04, 0.05)
	var lw_mid := Vector3(-0.34, 0.08, -0.05)
	var lw_tip := Vector3(-0.72, 0.02, 0.16)
	var rw_mid := Vector3(0.34, 0.08, -0.05)
	var rw_tip := Vector3(0.72, 0.02, 0.16)

	_add_flat_tri(verts, norms, cols, nose, tail_l, mid_c, c_body, c_body, c_body)
	_add_flat_tri(verts, norms, cols, nose, mid_c, tail_r, c_body, c_body, c_body)
	_add_flat_tri(verts, norms, cols, nose, lw_mid, mid_c, c_body, c_wing, c_body)
	_add_flat_tri(verts, norms, cols, lw_mid, lw_tip, mid_c, c_wing, c_wing, c_body)
	_add_flat_tri(verts, norms, cols, nose, mid_c, rw_mid, c_body, c_body, c_wing)
	_add_flat_tri(verts, norms, cols, rw_mid, mid_c, rw_tip, c_wing, c_body, c_wing)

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
