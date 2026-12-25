@tool
class_name AscentWorldFeatures
extends RefCounted


class ObstacleData:
	var x: float
	var y: float
	var z: float
	var radius: float
	var top_y: float

	func _init(px: float, py: float, pz: float, pr: float, ptop: float) -> void:
		x = px
		y = py
		z = pz
		radius = pr
		top_y = ptop


class ShelterData:
	var x: float
	var y: float
	var z: float
	var radius: float

	func _init(px: float, py: float, pz: float, pr: float) -> void:
		x = px
		y = py
		z = pz
		radius = pr


class AnchorPointData:
	var pos: Vector3
	var normal: Vector3

	func _init(p_pos: Vector3, p_norm: Vector3) -> void:
		pos = p_pos
		normal = p_norm


class CaveColliderData:
	var pos: Vector3
	var verts: PackedVector3Array
	var norms: PackedVector3Array
	var bound_r: float

	func _init(p_pos: Vector3, p_verts: PackedVector3Array, p_norms: PackedVector3Array, p_bound_r: float) -> void:
		pos = p_pos
		verts = p_verts
		norms = p_norms
		bound_r = p_bound_r


static func _dist_to_seg_2d(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var denom: float = ab.length_squared()
	if denom < 0.000001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / denom, 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func make_fissure_texture() -> ImageTexture:
	var sz: int = 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var main_pts: Array[Vector2] = [
		Vector2(0.46, 0.12),
		Vector2(0.52, 0.27),
		Vector2(0.44, 0.43),
		Vector2(0.54, 0.59),
		Vector2(0.47, 0.75),
		Vector2(0.51, 0.89),
	]
	var branch_a: Array[Vector2] = [
		Vector2(0.44, 0.43),
		Vector2(0.28, 0.36),
		Vector2(0.18, 0.28),
	]
	var branch_b: Array[Vector2] = [
		Vector2(0.54, 0.59),
		Vector2(0.69, 0.66),
		Vector2(0.80, 0.74),
	]
	var chalk_center := Vector2(0.62, 0.45)

	for y in sz:
		for x in sz:
			var u: float = float(x) / float(sz - 1)
			var v: float = float(y) / float(sz - 1)
			var p := Vector2(u, v)

			var n_jit: float = (AscentMath.fbm3d(u * 14.0 + 2.3, v * 14.0 - 1.7, 1.1, 2) - 0.5) * 0.028
			var d_main: float = 9.0
			for i in main_pts.size() - 1:
				d_main = minf(d_main, _dist_to_seg_2d(p, main_pts[i], main_pts[i + 1]))
			var d_sub: float = 9.0
			for i in branch_a.size() - 1:
				d_sub = minf(d_sub, _dist_to_seg_2d(p, branch_a[i], branch_a[i + 1]))
			for i in branch_b.size() - 1:
				d_sub = minf(d_sub, _dist_to_seg_2d(p, branch_b[i], branch_b[i + 1]))

			var d: float = minf(d_main, d_sub * 1.35) + n_jit
			var core: float = 1.0 - AscentMath.smoothstep_val(0.012, 0.032, d)
			var lip: float = 1.0 - AscentMath.smoothstep_val(0.025, 0.072, d)

			var col := Color(0.16, 0.19, 0.24, 0.0)
			if lip > 0.01:
				col = Color(0.18, 0.21, 0.26, lip * 0.65)
			if core > 0.01:
				col = col.lerp(Color(0.03, 0.04, 0.06, 0.96), core)
				col.a = maxf(col.a, core * 0.96)

			var chalk_noise: float = AscentMath.fbm3d(u * 22.0 + 9.4, v * 22.0 + 3.2, 4.7, 2)
			var dc: float = p.distance_to(chalk_center) + (chalk_noise - 0.5) * 0.08
			var chalk_w: float = (1.0 - AscentMath.smoothstep_val(0.035, 0.11, dc)) * 0.52
			if chalk_w > 0.02:
				var chalk_col := Color(0.88, 0.91, 0.96, chalk_w)
				col.r = lerpf(col.r, chalk_col.r, chalk_w)
				col.g = lerpf(col.g, chalk_col.g, chalk_w)
				col.b = lerpf(col.b, chalk_col.b, chalk_w)
				col.a = clampf(maxf(col.a, chalk_w * 0.85), 0.0, 0.98)

			var edge: float = minf(minf(u, 1.0 - u), minf(v, 1.0 - v))
			col.a *= AscentMath.smoothstep_val(0.01, 0.12, edge)
			img.set_pixel(x, y, col)

	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _sample_chunk_or_gen_z(
	wx: float,
	wy: float,
	x_start: float,
	y_start: float,
	heights: PackedFloat32Array,
	sub_y: int,
	steepness: float,
	cliff_cov: float,
	pass_w: float,
	cliff_rel: float,
	b: AscentSettings.StageBounds
) -> float:
	if not heights.is_empty():
		var band_rows: int = AscentTerrainGen.ROWS_PER_BAND * sub_y
		var dy_step: float = AscentTerrainGen.DY / float(sub_y)
		var fx: float = (wx - x_start) / AscentTerrainGen.DX
		var fy: float = (wy - y_start) / dy_step
		if fx >= 0.0 and fx <= float(AscentTerrainGen.CHUNK_COLS) and fy >= 0.0 and fy <= float(band_rows):
			var c0: int = mini(int(floorf(fx)), AscentTerrainGen.CHUNK_COLS - 1)
			var r0: int = mini(int(floorf(fy)), band_rows - 1)
			var tx: float = fx - float(c0)
			var ty: float = fy - float(r0)
			var stride: int = AscentTerrainGen.CHUNK_COLS + 1
			var i00: int = r0 * stride + c0
			var z00: float = heights[i00]
			var z10: float = heights[i00 + 1]
			var z01: float = heights[i00 + stride]
			var z11: float = heights[i00 + stride + 1]
			return lerpf(lerpf(z00, z10, tx), lerpf(z01, z11, tx), ty)
	return AscentTerrainGen.compute_mountain_z(wx, wy, steepness, cliff_cov, pass_w, cliff_rel, b)


static func populate_chunk_features(
	chunk_x: int,
	band_idx: int,
	steepness: float,
	cliff_cov: float,
	pass_w: float,
	cliff_rel: float,
	b: AscentSettings.StageBounds,
	heights: PackedFloat32Array = PackedFloat32Array(),
	sub_y: int = 1
) -> Dictionary:
	var x_start: float = float(chunk_x) * AscentTerrainGen.CHUNK_W
	var y_start: float = float(band_idx) * AscentTerrainGen.BAND_H
	var half_w: float = AscentTerrainGen.CHUNK_W * 0.5
	var half_h: float = AscentTerrainGen.BAND_H * 0.5

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(chunk_x * 31337 + 13, band_idx * 7919 + 7))
	var spawn_z: float = AscentTerrainGen.compute_mountain_z(0.0, 4.0, steepness, cliff_cov, pass_w, cliff_rel, b)

	var obstacles: Array[ObstacleData] = []
	var shelters: Array[ShelterData] = []
	var anchors: Array[AnchorPointData] = []
	var tree_xforms: Array[Array] = [[], [], [], []]
	var snag_xforms: Array[Transform3D] = []
	var shrub_xforms: Array[Transform3D] = []
	var grass_xforms: Array[Transform3D] = []
	var log_xforms: Array[Transform3D] = []
	var boulder_xforms: Array[Array] = [[], [], [], [], [], [], [], [], []]
	var alpine_rock_xforms: Array[Array] = [[], [], [], []]
	var ice_spike_xforms: Array[Array] = [[], []]
	var caves: Array[Dictionary] = []
	var flag_pole_xforms: Array[Transform3D] = []
	var flag_cloth_xforms: Array[Transform3D] = []
	var ruin_xforms: Array[Transform3D] = []
	var fissure_verts := PackedVector3Array()
	var fissure_norms := PackedVector3Array()
	var fissure_uvs := PackedVector2Array()
	var water_verts := PackedVector3Array()
	var water_norms := PackedVector3Array()
	var water_uvs := PackedVector2Array()
	var water_cols := PackedColorArray()

	# Dense, varied Cold Alpine conifer forest: lush clustered pine groves with wide height/width/archetype variance
	if y_start >= -80.0 and y_start < b.II + 28.0:
		for _i in 245:
			var tx: float = x_start + rng.randf() * AscentTerrainGen.CHUNK_W
			var ty: float = y_start + rng.randf() * AscentTerrainGen.BAND_H
			var tree_warp: float = (AscentMath.fbm3d(tx * 0.0058 + 3.1, ty * 0.0068 - 1.7, 1.4, 3) - 0.5) * 115.0
			var tree_prob: float = 1.0 - AscentMath.smoothstep_val(b.II - 24.0, b.II + 8.0, ty + tree_warp)
			if rng.randf() > tree_prob:
				continue
			if AscentTerrainGen.get_trail_info_at(tx, ty, b).y > 0.24:
				continue
			if AscentTerrainGen.ENABLE_STAGE1_WATER and AscentTerrainGen.get_river_info_at(tx, ty, b).y > 0.06:
				continue
			var z_cur: float = _sample_chunk_or_gen_z(tx, ty, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
			# Natural grove clustering: dense alpine timber stands + organic sunlit clearings
			var grove_n: float = AscentMath.fbm3d(tx * 0.014 + 4.2, z_cur * 0.010 - 6.8, 2.7, 2)
			var grove_prob: float = AscentMath.smoothstep_val(0.24, 0.58, grove_n)
			if rng.randf() > 0.18 + grove_prob * 0.82:
				continue
			if AscentMath.fbm3d(tx * 0.018 - 11.4, z_cur * 0.014 + 8.9, 6.3, 3) > 0.59:
				continue
			var z_next: float = _sample_chunk_or_gen_z(tx, ty + 2.0, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
			if z_cur - z_next < 2.1:
				continue
			if sqrt(tx * tx + (z_cur - spawn_z) * (z_cur - spawn_z)) < 16.0:
				continue

			var kind_roll: float = rng.randf()
			var rot_y: float = rng.randf() * TAU
			var alt_mod: float = 0.72 + 0.30 * tree_prob
			# Rich natural width/height/lean asymmetry so no two conifers look copy-pasted
			var lean_x: float = (rng.randf() - 0.5) * 0.052
			var lean_z: float = (rng.randf() - 0.5) * 0.052
			if kind_roll < 0.42:
				var sc0: float = (0.82 + rng.randf() * 0.88) * alt_mod
				var h0: float = 0.84 + rng.randf() * 0.38
				var w0: float = 0.86 + rng.randf() * 0.30
				var tb0 := Basis.from_euler(Vector3(lean_x, rot_y, lean_z)).scaled(Vector3(sc0 * w0, sc0 * h0, sc0 * (2.0 - w0)))
				tree_xforms[0].append(Transform3D(tb0, Vector3(tx, ty - 0.24 * sc0, z_cur)))
				obstacles.append(ObstacleData.new(tx, ty, z_cur, 0.50 * sc0, ty + 10.0 * sc0))
			elif kind_roll < 0.76:
				var sc1: float = (0.80 + rng.randf() * 0.86) * alt_mod
				var h1: float = 0.84 + rng.randf() * 0.40
				var w1: float = 0.85 + rng.randf() * 0.32
				var tb1 := Basis.from_euler(Vector3(lean_x, rot_y, lean_z)).scaled(Vector3(sc1 * w1, sc1 * h1, sc1 * (2.0 - w1)))
				tree_xforms[1].append(Transform3D(tb1, Vector3(tx, ty - 0.22 * sc1, z_cur)))
				obstacles.append(ObstacleData.new(tx, ty, z_cur, 0.42 * sc1, ty + 9.0 * sc1))
			elif kind_roll < 0.93:
				var sc2: float = (0.82 + rng.randf() * 0.74) * alt_mod
				var h2: float = 0.86 + rng.randf() * 0.32
				var tb2 := Basis.from_euler(Vector3(lean_x * 1.1, rot_y, lean_z * 1.1)).scaled(Vector3(sc2, sc2 * h2, sc2))
				tree_xforms[2].append(Transform3D(tb2, Vector3(tx, ty - 0.20 * sc2, z_cur)))
				obstacles.append(ObstacleData.new(tx, ty, z_cur, 0.44 * sc2, ty + 7.5 * sc2))
			else:
				var sc_s: float = (0.88 + rng.randf() * 0.78) * alt_mod
				var snag_basis := Basis.from_euler(Vector3((rng.randf() - 0.5) * 0.08, rot_y, (rng.randf() - 0.5) * 0.08)).scaled(Vector3(sc_s, sc_s, sc_s))
				snag_xforms.append(Transform3D(snag_basis, Vector3(tx, ty - 0.18 * sc_s, z_cur)))
				obstacles.append(ObstacleData.new(tx, ty, z_cur, 0.38 * sc_s, ty + 6.0 * sc_s))

	# Stage I shrubs removed for cleaner cold-alpine meadow & timberline readability
	if false:
		for _si in 0:
			var sx_f: float = x_start + rng.randf() * AscentTerrainGen.CHUNK_W
			var sy_f: float = y_start + rng.randf() * AscentTerrainGen.BAND_H
			if sy_f < -40.0 or sy_f > b.II + 14.0:
				continue
			var shrub_prob: float = 1.0 - AscentMath.smoothstep_val(b.II - 18.0, b.II + 10.0, sy_f)
			var r_s: float = AscentTerrainGen.get_river_info_at(sx_f, sy_f, b).y
			if r_s > 0.18:
				continue
			var t_s: float = AscentTerrainGen.get_trail_info_at(sx_f, sy_f, b).y
			if t_s > 0.30:
				continue
			var bank_boost: float = 1.45 if ((r_s >= 0.02 and r_s <= 0.18) or (t_s >= 0.10 and t_s <= 0.30)) else 0.78
			if rng.randf() > shrub_prob * bank_boost:
				continue
			var sz_cur: float = _sample_chunk_or_gen_z(sx_f, sy_f, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
			var sz_next: float = _sample_chunk_or_gen_z(sx_f, sy_f + 1.5, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
			if sz_cur - sz_next < 1.8:
				continue
			if sqrt(sx_f * sx_f + (sz_cur - spawn_z) * (sz_cur - spawn_z)) < 5.5:
				continue
			var sc_f: float = 0.90 + rng.randf() * 0.95
			var sh_basis := Basis.from_euler(Vector3((rng.randf() - 0.5) * 0.14, rng.randf() * TAU, (rng.randf() - 0.5) * 0.14)).scaled(Vector3(sc_f, sc_f * (0.85 + rng.randf() * 0.32), sc_f))
			shrub_xforms.append(Transform3D(sh_basis, Vector3(sx_f, sy_f - 0.08 * sc_f, sz_cur)))

	# Dense lush billowing 3D meadow grass fields & riverbank sedge across Stage I (79,360 m^2/chunk)
	if y_start + AscentTerrainGen.BAND_H >= -30.0 and y_start < b.II + 6.0:
		for _gi in 3600:
			var gx: float = x_start + rng.randf() * AscentTerrainGen.CHUNK_W
			var gy: float = y_start + rng.randf() * AscentTerrainGen.BAND_H
			if gy < -28.0 or gy > b.II + 4.0:
				continue
			var grass_warp: float = (AscentMath.fbm3d(gx * 0.0055 + 3.1, gy * 0.0065 - 1.7, 1.4, 2) - 0.5) * 90.0
			var grass_prob: float = 1.0 - AscentMath.smoothstep_val(b.II - 24.0, b.II + 2.0, gy + grass_warp)
			if rng.randf() > grass_prob:
				continue
			var r_g: float = AscentTerrainGen.get_river_info_at(gx, gy, b).y
			if r_g > 0.14:
				continue
			var t_g: float = AscentTerrainGen.get_trail_info_at(gx, gy, b).y
			if t_g > 0.34:
				continue
			var gz_cur: float = _sample_chunk_or_gen_z(gx, gy, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
			var glade_n: float = AscentMath.fbm3d(gx * 0.020 + 5.7, gz_cur * 0.014 - 4.3, 3.1, 2)
			var bank_n: bool = (r_g >= 0.02 and r_g <= 0.14)
			var trail_edge: bool = (t_g >= 0.12 and t_g <= 0.34)
			# Only clear grass on true bare dirt clearings & dense pine duff patches (no artificial bald green spots)
			if AscentMath.fbm3d(gx * 0.018 - 11.4, gz_cur * 0.014 + 8.9, 6.3, 2) > 0.61:
				continue
			if AscentMath.fbm3d(gx * 0.019 + 9.3, gz_cur * 0.015 - 3.4, 5.1, 2) > 0.72:
				continue
			var gz_next: float = _sample_chunk_or_gen_z(gx, gy + 1.2, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
			var dz_dy: float = gz_cur - gz_next
			if dz_dy < 1.25:
				continue
			if sqrt(gx * gx + (gz_cur - spawn_z) * (gz_cur - spawn_z)) < 1.8:
				continue

			var slope_up := Vector3(0.0, dz_dy, 1.2).normalized()
			var slope_fwd := Vector3.RIGHT.cross(slope_up).normalized()
			var slope_basis := Basis(Vector3.RIGHT, slope_up, slope_fwd)

			var patch_h: float = AscentMath.smoothstep_val(0.28, 0.78, AscentMath.fbm3d(gx * 0.028 - 3.1, gz_cur * 0.022 + 7.4, 1.9, 2))
			var cluster_count: int = 2 if (glade_n > 0.50 or bank_n or trail_edge) else 1
			for _ci in cluster_count:
				var cx_g: float = gx + (0.0 if _ci == 0 else (rng.randf() - 0.5) * 4.2)
				var cy_g: float = gy + (0.0 if _ci == 0 else (rng.randf() - 0.5) * 0.34)
				var cz_g: float = gz_cur if _ci == 0 else _sample_chunk_or_gen_z(cx_g, cy_g, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
				var g_sc: float = 0.90 + rng.randf() * 0.78
				# Dramatic natural height variety: short alpine turf patches vs. tall swaying sedge pockets
				var g_h: float = lerpf(0.58, 1.48, patch_h) * (0.82 + rng.randf() * 0.36)
				var g_basis := slope_basis.rotated(slope_up, rng.randf() * TAU).scaled(Vector3(g_sc, g_sc * g_h, g_sc))
				grass_xforms.append(Transform3D(g_basis, Vector3(cx_g, cy_g - 0.06, cz_g)))

	# Full-scale fallen alpine conifer trunks aligned cleanly to the hillside slope (never floating!)
	if y_start + AscentTerrainGen.BAND_H >= -20.0 and y_start < b.II + 8.0:
		for _li in 4:
			if rng.randf() >= 0.52:
				continue
			var lx: float = x_start + rng.randf() * AscentTerrainGen.CHUNK_W
			var ly: float = y_start + rng.randf() * AscentTerrainGen.BAND_H
			if ly < -18.0 or ly > b.II + 4.0:
				continue
			if AscentTerrainGen.get_trail_info_at(lx, ly, b).y > 0.28:
				continue
			var lz_cur: float = _sample_chunk_or_gen_z(lx, ly, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
			var lz_next: float = _sample_chunk_or_gen_z(lx, ly + 1.8, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
			var l_dz_dy: float = lz_cur - lz_next
			if l_dz_dy < 2.6:
				continue
			if sqrt(lx * lx + (lz_cur - spawn_z) * (lz_cur - spawn_z)) < 18.0:
				continue
			var sc_l: float = 0.90 + rng.randf() * 0.36
			var yaw_l: float = rng.randf() * TAU
			var l_up := Vector3(0.0, l_dz_dy, 1.8).normalized()
			var l_fwd := Vector3.RIGHT.cross(l_up).normalized()
			var l_rot := Basis(Vector3.RIGHT, l_up, l_fwd).rotated(l_up, yaw_l)
			var l_basis := l_rot.scaled(Vector3(sc_l, sc_l, sc_l))
			log_xforms.append(Transform3D(l_basis, Vector3(lx, ly - 0.14 * sc_l, lz_cur)))
			for seg_off in [-6.0, -3.0, 0.0, 3.0, 6.0]:
				var w_off: Vector3 = l_rot * Vector3(seg_off * sc_l, 0.0, 0.0)
				obstacles.append(ObstacleData.new(lx + w_off.x, ly + w_off.y, lz_cur + w_off.z, 0.36 * sc_l, ly + w_off.y + 0.46 * sc_l))

	# Large faceted granite boulders, glacial erratic slabs & crag stones (2x2 sub-quadrants, MultiMesh batched)
	if y_start + AscentTerrainGen.BAND_H >= -40.0:
		for sy_q in 2:
			for sx_q in 2:
				if rng.randf() >= 0.36:
					continue
				var bx: float = x_start + (float(sx_q) + rng.randf()) * half_w
				var by: float = y_start + (float(sy_q) + rng.randf()) * half_h
				if by < -40.0:
					continue
				if by < b.II + 12.0:
					if AscentTerrainGen.get_trail_info_at(bx, by, b).y > 0.45:
						continue
					if AscentTerrainGen.get_river_info_at(bx, by, b).y > 0.48:
						continue
				var z_cur: float = _sample_chunk_or_gen_z(bx, by, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
				var z_next: float = _sample_chunk_or_gen_z(bx, by + 1.5, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
				if z_cur - z_next >= 1.3 and sqrt(bx * bx + (z_cur - spawn_z) * (z_cur - spawn_z)) >= 16.0:
					var rad: float = 1.9 + rng.randf() * 2.4
					var b_pick: Array[int] = [0, 1, 2, 6, 7]
					var variant: int = b_pick[rng.randi_range(0, b_pick.size() - 1)]
					var b_pos := Vector3(bx, by - rad * 0.16, z_cur - rad * 0.22)
					var b_scale := Vector3(rad * (0.9 + rng.randf() * 0.5), rad * (0.68 + rng.randf() * 0.35), rad * (0.9 + rng.randf() * 0.5))
					var b_rot := Vector3((rng.randf() - 0.5) * 0.5, rng.randf() * TAU, (rng.randf() - 0.5) * 0.5)
					var b_basis := Basis.from_euler(b_rot).scaled(b_scale)
					boulder_xforms[variant].append(Transform3D(b_basis, b_pos))
					obstacles.append(ObstacleData.new(bx, by, z_cur - rad * 0.15, rad * 0.94, by + rad * 0.65))

	# Stage I clustered alpine outcrops (mossy slabs 3, cobbles 4, angular 5, erratic ledge 6, crag 7, scree 8)
	if y_start + AscentTerrainGen.BAND_H >= -30.0 and y_start < b.II + 14.0:
		for _ri in 30:
			var stx: float = x_start + rng.randf() * AscentTerrainGen.CHUNK_W
			var sty: float = y_start + rng.randf() * AscentTerrainGen.BAND_H
			if sty < -28.0 or sty > b.II + 12.0:
				continue
			var t_w_s: float = AscentTerrainGen.get_trail_info_at(stx, sty, b).y
			if t_w_s > 0.34:
				continue
			var r_w_s: float = AscentTerrainGen.get_river_info_at(stx, sty, b).y
			if r_w_s > 0.04:
				continue
			var stz: float = _sample_chunk_or_gen_z(stx, sty, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
			var stz_n: float = _sample_chunk_or_gen_z(stx, sty + 1.5, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
			if stz - stz_n < 1.55:
				continue
			if sqrt(stx * stx + (stz - spawn_z) * (stz - spawn_z)) < 12.0:
				continue
			var s_var: int = rng.randi_range(3, 8)
			var s_rad: float = 0.85 + rng.randf() * 1.35
			var s_pos := Vector3(stx, sty - s_rad * 0.22, stz - s_rad * 0.18)
			var s_scale := Vector3(s_rad * (0.95 + rng.randf() * 0.45), s_rad * (0.62 if (s_var == 3 or s_var == 6) else (0.82 + rng.randf() * 0.32)), s_rad * (0.95 + rng.randf() * 0.45))
			var s_rot := Vector3((rng.randf() - 0.5) * 0.22, rng.randf() * TAU, (rng.randf() - 0.5) * 0.22)
			boulder_xforms[s_var].append(Transform3D(Basis.from_euler(s_rot).scaled(s_scale), s_pos))
			if s_rad > 1.15:
				obstacles.append(ObstacleData.new(stx, sty, stz - s_rad * 0.12, s_rad * 0.85, sty + s_rad * (0.42 if (s_var == 3 or s_var == 6) else 0.72)))
			# Nestle 1-2 smaller companion stones tightly against the main outcrop
			var n_comp_f: int = 1 + (1 if rng.randf() < 0.55 else 0)
			for _fci in n_comp_f:
				var fa: float = rng.randf() * TAU
				var fd: float = s_rad * (0.85 + rng.randf() * 0.65)
				var fx_c: float = stx + cos(fa) * fd
				var fy_c: float = sty + sin(fa) * fd * 0.08
				if fx_c < x_start or fx_c >= x_start + AscentTerrainGen.CHUNK_W:
					continue
				var fz_c: float = _sample_chunk_or_gen_z(fx_c, fy_c, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
				var fr_c: float = s_rad * (0.38 + rng.randf() * 0.30)
				var fv_c: int = 8 if rng.randf() < 0.45 else (4 if rng.randf() < 0.6 else 3)
				boulder_xforms[fv_c].append(Transform3D(Basis.from_euler(Vector3(0.0, rng.randf() * TAU, 0.0)).scaled(Vector3(fr_c * 1.1, fr_c * 0.70, fr_c)), Vector3(fx_c, fy_c - fr_c * 0.20, fz_c - fr_c * 0.12)))

		# Bank-hugging rock clusters & occasional shallow riffle shoals (only when Stage I water is enabled)
		for _wri in (34 if AscentTerrainGen.ENABLE_STAGE1_WATER else 0):
			var wry: float = y_start + rng.randf() * AscentTerrainGen.BAND_H
			if wry < -22.0 or wry > b.II + 8.0:
				continue
			var rcx_cand: float = AscentTerrainGen.get_river_center_x(wry)
			var tbx_cand: float = AscentTerrainGen.get_west_trib_center_x(wry)
			var epx_cand: float = AscentTerrainGen.get_east_brook_center_x(wry)
			var chunk_mid_x: float = x_start + half_w
			var wr_cx: float = rcx_cand
			if absf(tbx_cand - chunk_mid_x) < absf(wr_cx - chunk_mid_x):
				wr_cx = tbx_cand
			if absf(epx_cand - chunk_mid_x) < absf(wr_cx - chunk_mid_x):
				wr_cx = epx_cand

			var want_riffle: bool = (rng.randf() < 0.28)
			var side_sign: float = -1.0 if rng.randf() < 0.5 else 1.0
			var wrx: float = wr_cx + ((rng.randf() - 0.5) * 7.5 if want_riffle else side_sign * (3.2 + rng.randf() * 5.8))
			if wrx < x_start or wrx >= x_start + AscentTerrainGen.CHUNK_W:
				continue
			if AscentTerrainGen.get_trail_info_at(wrx, wry, b).y > 0.22:
				continue
			var wr_info: Vector4 = AscentTerrainGen.get_river_info_at(wrx, wry, b)
			if want_riffle:
				if wr_info.y < 0.35 or wr_info.y > 0.85 or wr_info.w > 0.35:
					continue
			elif wr_info.y < 0.06 or wr_info.y > 0.54:
				continue

			var wrz: float = _sample_chunk_or_gen_z(wrx, wry, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
			var wr_var: int = 3 if rng.randf() < 0.45 else 4
			var wr_rad: float = (0.72 + rng.randf() * 0.78) if want_riffle else (0.75 + rng.randf() * 1.05)
			var z_seat: float = wrz + (0.04 if want_riffle else -0.10)
			var wr_pos := Vector3(wrx, wry - wr_rad * 0.16, z_seat)
			var wr_scale := Vector3(wr_rad * (1.12 + rng.randf() * 0.42), wr_rad * (0.64 if wr_var == 3 else (0.78 + rng.randf() * 0.25)), wr_rad * (1.05 + rng.randf() * 0.38))
			var wr_rot := Vector3((rng.randf() - 0.5) * 0.18, rng.randf() * TAU, (rng.randf() - 0.5) * 0.18)
			boulder_xforms[wr_var].append(Transform3D(Basis.from_euler(wr_rot).scaled(wr_scale), wr_pos))

			# Always group 2-3 smaller cobbles tightly around each shoreline/riffle rock so rocks read as natural geological clusters
			var companions: int = 2 + (1 if rng.randf() < 0.50 else 0)
			for _ci in companions:
				var c_ang: float = rng.randf() * TAU
				var c_dist: float = wr_rad * (0.70 + rng.randf() * 0.80)
				var crx: float = wrx + cos(c_ang) * c_dist
				var cry: float = wry + sin(c_ang) * c_dist * 0.07
				if crx < x_start or crx >= x_start + AscentTerrainGen.CHUNK_W:
					continue
				var cz_bed: float = _sample_chunk_or_gen_z(crx, cry, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
				var c_rad: float = 0.34 + rng.randf() * 0.44
				var c_var: int = 4 if rng.randf() < 0.72 else 3
				var c_pos := Vector3(crx, cry - c_rad * 0.14, cz_bed - 0.04)
				var c_sc := Vector3(c_rad * 1.15, c_rad * 0.68, c_rad * 1.05)
				boulder_xforms[c_var].append(Transform3D(Basis.from_euler(Vector3(0.0, rng.randf() * TAU, 0.0)).scaled(c_sc), c_pos))

	# Flowing West River + East Mountain Brook + Lakes + Secluded Forest Ponds (disabled while ENABLE_STAGE1_WATER is false)
	if AscentTerrainGen.ENABLE_STAGE1_WATER and y_start < b.II + 16.0 and y_start + AscentTerrainGen.BAND_H > -26.0:
		var band_rows: int = AscentTerrainGen.ROWS_PER_BAND * sub_y
		var dy_step: float = AscentTerrainGen.DY / float(sub_y)
		var stride: int = AscentTerrainGen.CHUNK_COLS + 1
		var w_pts := PackedVector3Array()
		var w_norms_g := PackedVector3Array()
		var w_cols := PackedColorArray()
		var w_uvs_g := PackedVector2Array()
		var w_masks := PackedFloat32Array()
		w_pts.resize((band_rows + 1) * stride)
		w_norms_g.resize((band_rows + 1) * stride)
		w_cols.resize((band_rows + 1) * stride)
		w_uvs_g.resize((band_rows + 1) * stride)
		w_masks.resize((band_rows + 1) * stride)
		var any_water: bool = false

		for r in band_rows + 1:
			var wy: float = y_start + float(r) * dy_step
			var base_z_w: float = AscentTerrainGen.compute_base_mountain_z(wy, steepness, b)
			var arc_y: float = wy + absf(base_z_w) * 0.92
			var r_base: int = r * stride
			for c in stride:
				var wx: float = x_start + float(c) * AscentTerrainGen.DX
				var r_info_w: Vector4 = AscentTerrainGen.get_river_info_at(wx, wy, b)
				var rw: float = r_info_w.y
				var pw: float = r_info_w.w
				var z_surf: float = AscentTerrainGen.get_water_surface_z_at(wx, wy, steepness, b)
				var z_dn: float = AscentTerrainGen.get_water_surface_z_at(wx, wy - dy_step, steepness, b)
				var z_up: float = AscentTerrainGen.get_water_surface_z_at(wx, wy + dy_step, steepness, b)
				var dz_dy: float = (z_up - z_dn) / (2.0 * dy_step)
				var smooth_n := Vector3(0.0, -dz_dy, 1.0).normalized()
				var g_i: int = r_base + c
				w_pts[g_i] = Vector3(wx, wy, z_surf)
				w_norms_g[g_i] = smooth_n
				w_masks[g_i] = rw
				w_cols[g_i] = Color(clampf(rw * 1.45, 0.0, 1.0), clampf(pw, 0.0, 1.0), 0.0, 1.0)
				w_uvs_g[g_i] = Vector2(wx, arc_y)
				if rw > 0.015:
					any_water = true

		if any_water:
			for r in band_rows:
				var r0: int = r * stride
				var r1: int = (r + 1) * stride
				var wy0: float = y_start + float(r) * dy_step
				var wy1: float = wy0 + dy_step
				var wym: float = (wy0 + wy1) * 0.5
				var bzm: float = AscentTerrainGen.compute_base_mountain_z(wym, steepness, b)
				var arc_ym: float = wym + absf(bzm) * 0.92
				for c in AscentTerrainGen.CHUNK_COLS:
					var i00: int = r0 + c
					var i10: int = i00 + 1
					var i01: int = r1 + c
					var i11: int = i01 + 1
					if maxf(maxf(w_masks[i00], w_masks[i10]), maxf(w_masks[i01], w_masks[i11])) <= 0.015:
						continue
					# Subdivide active water quads 2x2 with adaptive diagonal matching to prevent shoreline triangle kinks
					var wx0: float = x_start + float(c) * AscentTerrainGen.DX
					var wx1: float = wx0 + AscentTerrainGen.DX
					var wxm: float = (wx0 + wx1) * 0.5
					var p00: Vector3 = w_pts[i00]
					var p10: Vector3 = w_pts[i10]
					var p01: Vector3 = w_pts[i01]
					var p11: Vector3 = w_pts[i11]
					var pm0: Vector3 = (p00 + p10) * 0.5
					var pm1: Vector3 = (p01 + p11) * 0.5
					var p0m: Vector3 = (p00 + p01) * 0.5
					var p1m: Vector3 = (p10 + p11) * 0.5
					var zmm: float = AscentTerrainGen.get_water_surface_z_at(wxm, wym, steepness, b)
					var pmm := Vector3(wxm, wym, zmm)

					var n00: Vector3 = w_norms_g[i00]
					var n10: Vector3 = w_norms_g[i10]
					var n01: Vector3 = w_norms_g[i01]
					var n11: Vector3 = w_norms_g[i11]
					var nm0: Vector3 = (n00 + n10).normalized()
					var nm1: Vector3 = (n01 + n11).normalized()
					var n0m: Vector3 = (n00 + n01).normalized()
					var n1m: Vector3 = (n10 + n11).normalized()
					var nmm: Vector3 = (n00 + n10 + n01 + n11).normalized()

					var uv00: Vector2 = w_uvs_g[i00]
					var uv10: Vector2 = w_uvs_g[i10]
					var uv01: Vector2 = w_uvs_g[i01]
					var uv11: Vector2 = w_uvs_g[i11]
					var uvm0 := Vector2(wxm, uv00.y)
					var uvm1 := Vector2(wxm, uv01.y)
					var uv0m := Vector2(wx0, arc_ym)
					var uv1m := Vector2(wx1, arc_ym)
					var uvmm := Vector2(wxm, arc_ym)

					var c00: Color = w_cols[i00]
					var c10: Color = w_cols[i10]
					var c01: Color = w_cols[i01]
					var c11: Color = w_cols[i11]
					var r_m0: Vector4 = AscentTerrainGen.get_river_info_at(wxm, wy0, b)
					var r_m1: Vector4 = AscentTerrainGen.get_river_info_at(wxm, wy1, b)
					var r_0m: Vector4 = AscentTerrainGen.get_river_info_at(wx0, wym, b)
					var r_1m: Vector4 = AscentTerrainGen.get_river_info_at(wx1, wym, b)
					var r_mm: Vector4 = AscentTerrainGen.get_river_info_at(wxm, wym, b)
					var cm0 := Color(clampf(r_m0.y * 1.45, 0.0, 1.0), clampf(r_m0.w, 0.0, 1.0), 0.0, 1.0)
					var cm1 := Color(clampf(r_m1.y * 1.45, 0.0, 1.0), clampf(r_m1.w, 0.0, 1.0), 0.0, 1.0)
					var c0m := Color(clampf(r_0m.y * 1.45, 0.0, 1.0), clampf(r_0m.w, 0.0, 1.0), 0.0, 1.0)
					var c1m := Color(clampf(r_1m.y * 1.45, 0.0, 1.0), clampf(r_1m.w, 0.0, 1.0), 0.0, 1.0)
					var cmm := Color(clampf(r_mm.y * 1.45, 0.0, 1.0), clampf(r_mm.w, 0.0, 1.0), 0.0, 1.0)

					var sub_quads: Array[Array] = [
						[[p00, pm0, p0m, pmm], [n00, nm0, n0m, nmm], [uv00, uvm0, uv0m, uvmm], [c00, cm0, c0m, cmm]],
						[[pm0, p10, pmm, p1m], [nm0, n10, nmm, n1m], [uvm0, uv10, uvmm, uv1m], [cm0, c10, cmm, c1m]],
						[[p0m, pmm, p01, pm1], [n0m, nmm, n01, nm1], [uv0m, uvmm, uv01, uvm1], [c0m, cmm, c01, cm1]],
						[[pmm, p1m, pm1, p11], [nmm, n1m, nm1, n11], [uvmm, uv1m, uvm1, uv11], [cmm, c1m, cm1, c11]],
					]
					for sq in sub_quads:
						var sp: Array = sq[0]
						var sn: Array = sq[1]
						var su: Array = sq[2]
						var sc_a: Array = sq[3]
						var va: Vector3 = sp[0]
						var vd: Vector3 = sp[3]
						var vc: Vector3 = sp[2]
						var vb: Vector3 = sp[1]
						if absf(va.z - vd.z) < absf(vc.z - vb.z):
							water_verts.append(va)
							water_verts.append(vc)
							water_verts.append(vd)
							water_verts.append(va)
							water_verts.append(vd)
							water_verts.append(vb)
							water_norms.append(sn[0])
							water_norms.append(sn[2])
							water_norms.append(sn[3])
							water_norms.append(sn[0])
							water_norms.append(sn[3])
							water_norms.append(sn[1])
							water_uvs.append(su[0])
							water_uvs.append(su[2])
							water_uvs.append(su[3])
							water_uvs.append(su[0])
							water_uvs.append(su[3])
							water_uvs.append(su[1])
							water_cols.append(sc_a[0])
							water_cols.append(sc_a[2])
							water_cols.append(sc_a[3])
							water_cols.append(sc_a[0])
							water_cols.append(sc_a[3])
							water_cols.append(sc_a[1])
						else:
							water_verts.append(va)
							water_verts.append(vc)
							water_verts.append(vb)
							water_verts.append(vb)
							water_verts.append(vc)
							water_verts.append(vd)
							water_norms.append(sn[0])
							water_norms.append(sn[2])
							water_norms.append(sn[1])
							water_norms.append(sn[1])
							water_norms.append(sn[2])
							water_norms.append(sn[3])
							water_uvs.append(su[0])
							water_uvs.append(su[2])
							water_uvs.append(su[1])
							water_uvs.append(su[1])
							water_uvs.append(su[2])
							water_uvs.append(su[3])
							water_cols.append(sc_a[0])
							water_cols.append(sc_a[2])
							water_cols.append(sc_a[1])
							water_cols.append(sc_a[1])
							water_cols.append(sc_a[2])
							water_cols.append(sc_a[3])

	# Sparse, spacious terrain-carved caves & rock bulges (deterministic macro-grid, Stage III+)
	var min_cx_cell: int = floori(x_start / AscentTerrainGen.CAVE_CELL_W)
	var max_cx_cell: int = floori((x_start + AscentTerrainGen.CHUNK_W) / AscentTerrainGen.CAVE_CELL_W)
	var min_cy_cell: int = floori(y_start / AscentTerrainGen.CAVE_CELL_H)
	var max_cy_cell: int = floori((y_start + AscentTerrainGen.BAND_H) / AscentTerrainGen.CAVE_CELL_H)
	for ccx in range(min_cx_cell, max_cx_cell + 1):
		for ccy in range(min_cy_cell, max_cy_cell + 1):
			var spec: Dictionary = AscentTerrainGen.compute_cave_spec_for_cell(ccx, ccy, b)
			if spec.is_empty():
				continue
			var sx: float = float(spec["cx"])
			var sy: float = float(spec["cy"])
			if sx < x_start or sx >= x_start + AscentTerrainGen.CHUNK_W or sy < y_start or sy >= y_start + AscentTerrainGen.BAND_H:
				continue

			var cave_type: int = int(spec["cave_type"])
			var rx: float = float(spec["rx"])
			var ry: float = float(spec["ry"])
			var recess: float = float(spec["recess"])
			var hood_protrude: float = float(spec["hood_protrude"])
			var yaw_off: float = float(spec["yaw"])
			var seed_v: float = float(spec["seed_v"])

			var z_carved: float = AscentTerrainGen.compute_mountain_z(sx, sy, steepness, cliff_cov, pass_w, cliff_rel, b)
			var carve_here: float = AscentTerrainGen.compute_cave_carve_at(sx, sy, b).x
			var sz_surface: float = z_carved + carve_here

			var z_fn := func(wx: float, wy: float) -> float:
				return AscentTerrainGen.compute_mountain_z(wx, wy, steepness, cliff_cov, pass_w, cliff_rel, b)
			var col_fn := func(wx: float, wy: float, wz: float, zb: float) -> Color:
				return AscentTerrainGen.compute_vertex_color(wx, wy, wz, zb, steepness, b)

			var cave_arrays: Dictionary = AscentPropMeshes.build_terrain_cave_arrays(
				sx, sy, sz_surface, yaw_off, rx, ry, recess, hood_protrude, cave_type, seed_v, z_fn, col_fn
			)
			caves.append({
				"pos": Vector3(sx, sy, sz_surface),
				"verts": cave_arrays["verts"],
				"normals": cave_arrays["normals"],
				"colors": cave_arrays["colors"],
				"bound_r": maxf(rx * 1.75, maxf(ry * 1.35, maxf(recess, hood_protrude) + 2.5)),
			})

			var shelter_z: float = z_carved + hood_protrude * 0.22 + recess * 0.14
			shelters.append(ShelterData.new(sx, sy, shelter_z, maxf(5.5, rx * 0.98)))

	# Expedition marker flags (2x2 sub-quadrants, MultiMesh batched)
	if y_start + AscentTerrainGen.BAND_H >= b.II + 20.0 and y_start < b.IV:
		for sy_q in 2:
			for sx_q in 2:
				if rng.randf() >= 0.14:
					continue
				var fx: float = x_start + (float(sx_q) + rng.randf()) * half_w
				var fy: float = y_start + (float(sy_q) + rng.randf()) * half_h
				if fy < b.II + 20.0 or fy >= b.IV:
					continue
				var fz: float = _sample_chunk_or_gen_z(fx, fy, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
				var f_basis := Basis.from_euler(Vector3(0.0, rng.randf() * TAU, (rng.randf() - 0.5) * 0.2))
				var f_pos := Vector3(fx, fy - 0.1, fz)
				flag_pole_xforms.append(Transform3D(f_basis, f_pos))
				flag_cloth_xforms.append(Transform3D(f_basis, f_pos + f_basis * Vector3(0.0, 3.15, 0.0)))

	# High-altitude monoliths / ruins (2x2 sub-quadrants, MultiMesh batched)
	if y_start + AscentTerrainGen.BAND_H >= b.IV + 20.0:
		for sy_q in 2:
			for sx_q in 2:
				if rng.randf() >= 0.075:
					continue
				var rx_ruin: float = x_start + (float(sx_q) + rng.randf()) * half_w
				var ry_ruin: float = y_start + (float(sy_q) + rng.randf()) * half_h
				if ry_ruin < b.IV + 20.0:
					continue
				var rz_ruin: float = AscentTerrainGen.compute_mountain_z(rx_ruin, ry_ruin, steepness, cliff_cov, pass_w, cliff_rel, b)
				var visible_h: float = 10.5 + rng.randf() * 8.0
				var w_scale: float = 2.6 + rng.randf() * 1.5
				var rz_base: float = rz_ruin - w_scale * 0.32
				var half_r: float = w_scale * 0.64

				var embed_depth: float = 4.5
				var fully_buried: bool = false
				for step_d in 22:
					embed_depth = 4.5 + float(step_d) * 2.0
					var test_y: float = ry_ruin - embed_depth
					var ok: bool = true
					for corner in [
						Vector2(0.0, half_r),
						Vector2(-half_r, half_r),
						Vector2(half_r, half_r),
						Vector2(-half_r, -half_r),
						Vector2(half_r, -half_r),
					]:
						var pt_x: float = rx_ruin + corner.x
						var pt_z: float = rz_base + corner.y
						var gz: float = AscentTerrainGen.compute_mountain_z(pt_x, test_y, steepness, cliff_cov, pass_w, cliff_rel, b)
						if pt_z > gz - 0.55:
							ok = false
							break
					if ok:
						fully_buried = true
						break

				if fully_buried:
					var total_h: float = visible_h + embed_depth
					var r_pos := Vector3(rx_ruin, ry_ruin - embed_depth, rz_base)
					var r_scale := Vector3(w_scale, total_h, w_scale)
					var r_rot := Vector3((rng.randf() - 0.5) * 0.08, rng.randf() * TAU, (rng.randf() - 0.5) * 0.08)
					ruin_xforms.append(Transform3D(Basis.from_euler(r_rot).scaled(r_scale), r_pos))
					obstacles.append(ObstacleData.new(rx_ruin, ry_ruin, rz_base, w_scale * 0.58, ry_ruin + visible_h * 0.9))

	# Sparse natural granite anchor fissures (4x4 cells across 80x80 chunk, Stage II+)
	if y_start + AscentTerrainGen.BAND_H >= b.II - 12.0:
		var cell_w: float = AscentTerrainGen.CHUNK_W * 0.25
		var cell_h: float = AscentTerrainGen.BAND_H * 0.25
		for sy_cell in 4:
			for sx_cell in 4:
				var ax: float = x_start + (float(sx_cell) + lerpf(0.22, 0.78, rng.randf())) * cell_w
				var ay: float = y_start + (float(sy_cell) + lerpf(0.22, 0.78, rng.randf())) * cell_h
				if ay < b.II - 4.0:
					continue
				if AscentTerrainGen.compute_ice_factor(ax, ay, steepness, b) > 0.42:
					continue
				if AscentTerrainGen.compute_cave_carve_at(ax, ay, b).y > 0.35:
					continue
				var az: float = _sample_chunk_or_gen_z(ax, ay, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
				var az_dx: float = _sample_chunk_or_gen_z(ax + 1.4, ay, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
				var az_dy: float = _sample_chunk_or_gen_z(ax, ay + 1.4, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
				var p0 := Vector3(ax, ay, az)
				var px_pt := Vector3(ax + 1.4, ay, az_dx)
				var py_pt := Vector3(ax, ay + 1.4, az_dy)
				var a_norm: Vector3 = (px_pt - p0).cross(py_pt - p0).normalized()
				if a_norm.z < 0.0:
					a_norm = -a_norm
				if a_norm.y < 0.08 or a_norm.y > 0.72:
					continue
				if rng.randf() > 0.65:
					continue

				anchors.append(AnchorPointData.new(p0, a_norm))

				var ref_up := Vector3.RIGHT if absf(a_norm.y) > 0.95 else Vector3.UP
				var tang_x: Vector3 = ref_up.cross(a_norm).normalized()
				var tang_y: Vector3 = a_norm.cross(tang_x).normalized()
				var roll_a: float = (rng.randf() - 0.5) * 0.85
				var cr: float = cos(roll_a)
				var sr: float = sin(roll_a)
				var rx_dir: Vector3 = tang_x * cr + tang_y * sr
				var ry_dir: Vector3 = -tang_x * sr + tang_y * cr

				var patch_pts: Array[Vector3] = []
				var patch_uvs: Array[Vector2] = []
				var half_s: float = 0.50
				for gr in 3:
					var fv: float = float(gr) * 0.5
					var oy: float = (fv - 0.5) * 2.0 * half_s
					for gc in 3:
						var fu: float = float(gc) * 0.5
						var ox: float = (fu - 0.5) * 2.0 * half_s
						var wx: float = p0.x + rx_dir.x * ox + ry_dir.x * oy
						var wy: float = p0.y + rx_dir.y * ox + ry_dir.y * oy
						var wz: float = _sample_chunk_or_gen_z(wx, wy, x_start, y_start, heights, sub_y, steepness, cliff_cov, pass_w, cliff_rel, b)
						patch_pts.append(Vector3(wx, wy, wz) + a_norm * 0.045)
						patch_uvs.append(Vector2(fu, 1.0 - fv))

				for gr in 2:
					for gc in 2:
						var i00: int = gr * 3 + gc
						var i10: int = i00 + 1
						var i01: int = i00 + 3
						var i11: int = i01 + 1
						for tri_i in [i00, i01, i10, i10, i01, i11]:
							fissure_verts.append(patch_pts[tri_i])
							fissure_norms.append(a_norm)
							fissure_uvs.append(patch_uvs[tri_i])

	return {
		"obstacles": obstacles,
		"shelters": shelters,
		"anchors": anchors,
		"tree_xforms": tree_xforms,
		"snag_xforms": snag_xforms,
		"shrub_xforms": shrub_xforms,
		"grass_xforms": grass_xforms,
		"log_xforms": log_xforms,
		"boulder_xforms": boulder_xforms,
		"caves": caves,
		"flag_pole_xforms": flag_pole_xforms,
		"flag_cloth_xforms": flag_cloth_xforms,
		"ruin_xforms": ruin_xforms,
		"fissure_verts": fissure_verts,
		"fissure_norms": fissure_norms,
		"fissure_uvs": fissure_uvs,
		"water_verts": water_verts,
		"water_norms": water_norms,
		"water_uvs": water_uvs,
		"water_cols": water_cols,
	}


static func pack_xforms_buffer(xforms: Array) -> PackedFloat32Array:
	var n: int = xforms.size()
	var buf := PackedFloat32Array()
	if n <= 0:
		return buf
	buf.resize(n * 12)
	for i in n:
		var t: Transform3D = xforms[i]
		var b: Basis = t.basis
		var o: Vector3 = t.origin
		var k: int = i * 12
		buf[k + 0] = b.x.x
		buf[k + 1] = b.y.x
		buf[k + 2] = b.z.x
		buf[k + 3] = o.x
		buf[k + 4] = b.x.y
		buf[k + 5] = b.y.y
		buf[k + 6] = b.z.y
		buf[k + 7] = o.y
		buf[k + 8] = b.x.z
		buf[k + 9] = b.y.z
		buf[k + 10] = b.z.z
		buf[k + 11] = o.z
	return buf


static func make_prop_multimesh_from_buffer(mesh_res: Mesh, mat: ShaderMaterial, count: int, buf: PackedFloat32Array, cast_shadows: bool = true) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh_res
	mm.instance_count = count
	mm.buffer = buf
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = mm
	inst.material_override = mat
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inst.extra_cull_margin = 14.0
	return inst


static func make_prop_multimesh(mesh_res: Mesh, mat: ShaderMaterial, xforms: Array, cast_shadows: bool = true) -> MultiMeshInstance3D:
	return make_prop_multimesh_from_buffer(mesh_res, mat, xforms.size(), pack_xforms_buffer(xforms), cast_shadows)


static func build_chunk_debug_lines_mesh(cx: int, band_idx: int, heights: PackedFloat32Array, sub_y: int = 1) -> ArrayMesh:
	var x_start: float = float(cx) * AscentTerrainGen.CHUNK_W
	var y_start: float = float(band_idx) * AscentTerrainGen.BAND_H
	var stride: int = AscentTerrainGen.CHUNK_COLS + 1
	var band_rows: int = AscentTerrainGen.ROWS_PER_BAND * sub_y
	var dy_step: float = AscentTerrainGen.DY / float(sub_y)

	var pts := PackedVector3Array()
	var cols := PackedColorArray()
	var line_col := Color(0.24, 0.84, 0.96, 1.0)
	var major_col := Color(0.95, 0.95, 0.98, 1.0) if (cx % 2 == 0 or band_idx % 2 == 0) else line_col
	var z_lift: float = 0.18
	var y_lift: float = 0.12

	# Bottom border edge (r = 0, c = 0 .. CHUNK_COLS)
	for c in AscentTerrainGen.CHUNK_COLS:
		var x0: float = x_start + float(c) * AscentTerrainGen.DX
		var x1: float = x0 + AscentTerrainGen.DX
		var p0 := Vector3(x0, y_start + y_lift, heights[c] + z_lift)
		var p1 := Vector3(x1, y_start + y_lift, heights[c + 1] + z_lift)
		var c_use: Color = major_col if band_idx % 2 == 0 else line_col
		pts.append(p0)
		pts.append(p1)
		cols.append(c_use)
		cols.append(c_use)

	# Left border edge (c = 0, r = 0 .. band_rows)
	for r in band_rows:
		var y0: float = y_start + float(r) * dy_step + y_lift
		var y1: float = y0 + dy_step
		var z0: float = heights[r * stride] + z_lift
		var z1: float = heights[(r + 1) * stride] + z_lift
		var c_use: Color = major_col if cx % 2 == 0 else line_col
		pts.append(Vector3(x_start, y0, z0))
		pts.append(Vector3(x_start, y1, z1))
		cols.append(c_use)
		cols.append(c_use)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pts
	arrays[Mesh.ARRAY_COLOR] = cols

	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	return m


static func _fractf(v: float) -> float:
	return v - floorf(v)


static func _shader_hash21(px: float, py: float) -> float:
	var x: float = _fractf(px * 127.1)
	var y: float = _fractf(py * 311.7)
	var d: float = x * (x + 41.7) + y * (y + 41.7)
	x += d
	y += d
	return _fractf(x * y)


static func _shader_noise2d(px: float, py: float) -> float:
	var ix: float = floorf(px)
	var iy: float = floorf(py)
	var fx: float = px - ix
	var fy: float = py - iy
	var ux: float = fx * fx * (3.0 - 2.0 * fx)
	var uy: float = fy * fy * (3.0 - 2.0 * fy)
	var a: float = _shader_hash21(ix, iy)
	var b: float = _shader_hash21(ix + 1.0, iy)
	var c: float = _shader_hash21(ix, iy + 1.0)
	var d: float = _shader_hash21(ix + 1.0, iy + 1.0)
	return lerpf(lerpf(a, b, ux), lerpf(c, d, ux), uy)


# Exact 1:1 bit-consistent mirror of stage1_treeline_limit() in voxel_terrain.gdshader
static func stage1_treeline_limit(wx: float, wz: float, stage2_y: float) -> float:
	var dwx: float = wx + sin(wz * 0.0024 + 1.1) * 210.0 + cos(wx * 0.0017 - 0.8) * 140.0
	var dwz: float = wz + cos(wx * 0.0022 - 0.7) * 210.0 + sin(wz * 0.0019 + 1.4) * 120.0
	var w1: float = sin(dwx * 0.0036 + dwz * 0.0021 + 0.6) * 0.5 + 0.5
	var w2: float = cos(dwx * 0.0064 - dwz * 0.0052 + 2.0) * 0.5 + 0.5
	var w3: float = sin(dwx * 0.0135 + dwz * 0.0110 - 1.3) * 0.5 + 0.5
	var blend: float = w1 * 0.52 + w2 * 0.32 + w3 * 0.16
	return stage2_y + (AscentMath.smoothstep_val(0.14, 0.86, blend) - 0.35) * 96.0


# Exact 1:1 mirror of stage1_trail_metrics().x in voxel_terrain.gdshader
static func eval_stage1_trail_weight(wx: float, wy: float, wz: float, stage2_y: float) -> float:
	var elev_mask: float = (1.0 - AscentMath.smoothstep_val(stage2_y - 10.0, stage2_y + 14.0, wy)) * AscentMath.smoothstep_val(-32.0, -8.0, wy)
	if elev_mask <= 0.001:
		return 0.0
	var main_cx: float = -4.0 + sin(wz * 0.0042 + 0.35) * 44.0 + sin(wz * 0.0108 - 1.15) * 19.0 + cos(wz * 0.0021 + 0.80) * 28.0
	var main_w: float = 4.6 + sin(wz * 0.017 + 0.6) * 0.85
	var d_main: float = absf(wx - main_cx) / main_w

	var west_cx: float = -165.0 + sin(wz * 0.0051 - 0.90) * 52.0 + cos(wz * 0.0124 + 1.40) * 18.0
	var d_west: float = absf(wx - west_cx) / 3.8

	var east_cx: float = 195.0 + cos(wz * 0.0046 + 1.25) * 48.0 + sin(wz * 0.0115 - 0.70) * 17.0
	var d_east: float = absf(wx - east_cx) / 3.8

	var d_min: float = minf(d_main, minf(d_west, d_east))
	if d_min > 1.55:
		return 0.0
	var edge_jit: float = (_shader_noise2d(wx * 0.095 + 2.7, wz * 0.095 - 5.3) - 0.5) * 0.28
	return (1.0 - AscentMath.smoothstep_val(0.68, 1.20, d_min + edge_jit)) * elev_mask


static func _sample_patch_y(h: PackedFloat32Array, pw: int, pd: int, x0: float, z0: float, inv_vs: float, wx: float, wz: float) -> float:
	var fx: float = clampf((wx - x0) * inv_vs, 0.0, float(pw - 2) + 0.999)
	var fz: float = clampf((wz - z0) * inv_vs, 0.0, float(pd - 2) + 0.999)
	var ix: int = int(fx)
	var iz: int = int(fz)
	var tx: float = fx - float(ix)
	var tz: float = fz - float(iz)
	var idx: int = iz * pw + ix
	var h00: float = h[idx]
	var h10: float = h[idx + 1]
	var h01: float = h[idx + pw]
	var h11: float = h[idx + pw + 1]
	var hx0: float = h00 + (h10 - h00) * tx
	var hx1: float = h01 + (h11 - h01) * tx
	return hx0 + (hx1 - hx0) * tz


static func _sample_patch_normal(h: PackedFloat32Array, pw: int, pd: int, x0: float, z0: float, inv_vs: float, wx: float, wz: float) -> Vector3:
	var fx: float = clampf((wx - x0) * inv_vs, 0.0, float(pw - 2) + 0.999)
	var fz: float = clampf((wz - z0) * inv_vs, 0.0, float(pd - 2) + 0.999)
	var ix: int = int(fx)
	var iz: int = int(fz)
	var tx: float = fx - float(ix)
	var tz: float = fz - float(iz)
	var idx: int = iz * pw + ix
	var h00: float = h[idx]
	var h10: float = h[idx + 1]
	var h01: float = h[idx + pw]
	var h11: float = h[idx + pw + 1]
	var dhdx: float = ((h10 - h00) * (1.0 - tz) + (h11 - h01) * tz) * inv_vs
	var dhdz: float = ((h01 - h00) * (1.0 - tx) + (h11 - h10) * tx) * inv_vs
	var inv_l: float = 1.0 / sqrt(dhdx * dhdx + 1.0 + dhdz * dhdz)
	return Vector3(-dhdx * inv_l, inv_l, -dhdz * inv_l)


static func populate_voxel_chunk_features(
	chunk_x: int,
	chunk_z: int,
	vg: AscentVoxelGen,
	height_graph: VoxelGeneratorGraph = null,
	far_trees_only: bool = false
) -> Dictionary:
	var chunk_w: float = 80.0
	var chunk_d: float = 80.0
	var x_start: float = float(chunk_x) * chunk_w
	var z_start: float = float(chunk_z) * chunk_d
	var half_w: float = chunk_w * 0.5
	var half_d: float = chunk_d * 0.5
	var b: AscentSettings.StageBounds = vg.bounds

	var y_lo_base: float = vg.compute_base_y(z_start + chunk_d)
	var y_hi_base: float = vg.compute_base_y(z_start)
	var y_min_est: float = y_lo_base - 65.0
	var y_max_est: float = y_hi_base + 65.0
	var spawn_z: float = vg.compute_base_z(4.0)

	# Sample an 80m x 80m (+9m pad) C++ SIMD heightfield patch ONCE (~0.3ms) to eliminate ~35,000
	# GDScript eval_sdf calls per Stage I chunk (~50x faster Stage I streaming + exact mesh seating!)
	var use_patch: bool = (height_graph != null)
	var patch_h := PackedFloat32Array()
	var patch_w: int = 0
	var patch_d: int = 0
	var patch_x0: float = 0.0
	var patch_z0: float = 0.0
	var patch_vs: float = 2.25
	var patch_inv_vs: float = 1.0 / patch_vs
	if use_patch:
		var ox_c: int = int(floorf((x_start - 11.0) * patch_inv_vs))
		var oz_c: int = int(floorf((z_start - 11.0) * patch_inv_vs))
		var ex_c: int = int(ceilf((x_start + chunk_w + 11.0) * patch_inv_vs))
		var ez_c: int = int(ceilf((z_start + chunk_d + 11.0) * patch_inv_vs))
		patch_w = ex_c - ox_c + 1
		patch_d = ez_c - oz_c + 1
		patch_x0 = float(ox_c) * patch_vs
		patch_z0 = float(oz_c) * patch_vs
		var vb_p := VoxelBuffer.new()
		vb_p.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
		vb_p.create(patch_w, 1, patch_d)
		vb_p.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
		height_graph.generate_block(vb_p, Vector3i(ox_c, 0, oz_c), 0)
		patch_h.resize(patch_w * patch_d)
		var phi: int = 0
		for rz in range(patch_d):
			for rx in range(patch_w):
				patch_h[phi] = vb_p.get_voxel_f(rx, 0, rz, VoxelBuffer.CHANNEL_SDF)
				phi += 1

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(chunk_x * 31337 + 13, chunk_z * 7919 + 7))

	var obstacles: Array[ObstacleData] = []
	var shelters: Array[ShelterData] = []
	var anchors: Array[AnchorPointData] = []
	var tree_xforms: Array[Array] = [[], [], [], []]
	var snag_xforms: Array[Transform3D] = []
	var grass_xforms: Array[Transform3D] = []
	var log_xforms: Array[Transform3D] = []
	var boulder_xforms: Array[Array] = [[], [], [], [], [], [], [], [], []]
	var alpine_rock_xforms: Array[Array] = [[], [], [], []]
	var ice_spike_xforms: Array[Array] = [[], []]
	var extra_prop_xforms: Array[Array] = [[], [], [], [], [], [], [], [], [], [], [], []]
	var flag_pole_xforms: Array[Transform3D] = []
	var flag_cloth_xforms: Array[Transform3D] = []
	var ruin_xforms: Array[Transform3D] = []
	var fissure_verts := PackedVector3Array()
	var fissure_norms := PackedVector3Array()
	var fissure_uvs := PackedVector2Array()

	# Stage I Cold Alpine Conifer Forest (1:1 synced with voxel_terrain.gdshader treeline; ZERO isolated trees on stone!)
	if y_max_est >= -80.0 and y_min_est < b.II + 92.0:
		for _i in 28:
			var tx: float = x_start + rng.randf() * chunk_w
			var tz: float = z_start + rng.randf() * chunk_d
			var ty: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx, tz) if use_patch else vg.find_surface_y_at(tx, tz)
			if ty < -80.0 or ty > b.II + 74.0:
				continue
			if eval_stage1_trail_weight(tx, ty, tz, b.II) > 0.10:
				continue
			var t_norm: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx, tz) if use_patch else vg.eval_normal(tx, ty, tz)
			if t_norm.y < 0.74:
				continue
			var tl_limit: float = stage1_treeline_limit(tx, tz, b.II)
			var eff_y: float = ty - (t_norm.y - 0.80) * 34.0
			var above_tl: float = eff_y - tl_limit
			if above_tl > -10.0:
				continue
			var tree_prob: float = 1.0 - AscentMath.smoothstep_val(-34.0, -10.0, above_tl)
			if ty < b.II - 58.0:
				tree_prob = 1.0
			if rng.randf() > tree_prob:
				continue
			if sqrt(tx * tx + (tz - spawn_z) * (tz - spawn_z)) < 16.0:
				continue

			# Near the winding treeline edge, verify a generous ±8.0m surrounding greenery cushion
			# so NO isolated tree ever spawns inside a bare grey stone pocket!
			if above_tl > -28.0:
				var stone_pocket: bool = false
				for ring_off in [Vector2(8.0, 0.0), Vector2(-8.0, 0.0), Vector2(0.0, 8.0), Vector2(0.0, -8.0)]:
					var rx_c: float = tx + ring_off.x
					var rz_c: float = tz + ring_off.y
					var ry_c: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, rx_c, rz_c) if use_patch else vg.find_surface_y_at(rx_c, rz_c, ty)
					var rn_c: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, rx_c, rz_c) if use_patch else vg.eval_normal(rx_c, ry_c, rz_c)
					var r_above: float = (ry_c - (rn_c.y - 0.80) * 34.0) - stage1_treeline_limit(rx_c, rz_c, b.II)
					if rn_c.y < 0.62 or r_above > -2.0:
						stone_pocket = true
						break
				if stone_pocket:
					continue

			# Sample trunk footprint ring (±0.85m) to match exact hillside elevation & reject sharp cliff edges
			var ty_px: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx + 0.85, tz) if use_patch else vg.find_surface_y_at(tx + 0.85, tz, ty)
			var ty_mx: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx - 0.85, tz) if use_patch else vg.find_surface_y_at(tx - 0.85, tz, ty)
			var ty_pz: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx, tz + 0.85) if use_patch else vg.find_surface_y_at(tx, tz + 0.85, ty)
			var ty_mz: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx, tz - 0.85) if use_patch else vg.find_surface_y_at(tx, tz - 0.85, ty)
			var ty_min: float = minf(ty, minf(minf(ty_px, ty_mx), minf(ty_pz, ty_mz)))
			var ty_max: float = maxf(ty, maxf(maxf(ty_px, ty_mx), maxf(ty_pz, ty_mz)))
			if ty_max - ty_min > 1.80:
				continue
			# Seat base slightly below average-to-low perimeter; deep -1.35m trunk root skirt hides any downhill gap
			var tree_seat_y: float = clampf(lerpf(ty, ty_min, 0.45) - 0.06, ty - 0.52, ty - 0.05)

			var kind_roll: float = rng.randf()
			var rot_y: float = rng.randf() * TAU
			var alt_mod: float = 0.70 + 0.32 * tree_prob
			var lean_x: float = (rng.randf() - 0.5) * 0.045
			var lean_z: float = (rng.randf() - 0.5) * 0.045
			if kind_roll < 0.42:
				var sc0: float = (0.82 + rng.randf() * 0.88) * alt_mod
				var h0: float = 0.84 + rng.randf() * 0.38
				var w0: float = 0.86 + rng.randf() * 0.30
				var tb0 := Basis.from_euler(Vector3(lean_x, rot_y, lean_z)).scaled(Vector3(sc0 * w0, sc0 * h0, sc0 * (2.0 - w0)))
				tree_xforms[0].append(Transform3D(tb0, Vector3(tx, tree_seat_y, tz)))
				obstacles.append(ObstacleData.new(tx, ty, tz, 0.50 * sc0, ty + 10.0 * sc0))
			elif kind_roll < 0.76:
				var sc1: float = (0.80 + rng.randf() * 0.86) * alt_mod
				var h1: float = 0.84 + rng.randf() * 0.40
				var w1: float = 0.85 + rng.randf() * 0.32
				var tb1 := Basis.from_euler(Vector3(lean_x, rot_y, lean_z)).scaled(Vector3(sc1 * w1, sc1 * h1, sc1 * (2.0 - w1)))
				tree_xforms[1].append(Transform3D(tb1, Vector3(tx, tree_seat_y, tz)))
				obstacles.append(ObstacleData.new(tx, ty, tz, 0.42 * sc1, ty + 9.0 * sc1))
			elif kind_roll < 0.93:
				var sc2: float = (0.82 + rng.randf() * 0.74) * alt_mod
				var h2: float = 0.86 + rng.randf() * 0.32
				var tb2 := Basis.from_euler(Vector3(lean_x * 1.1, rot_y, lean_z * 1.1)).scaled(Vector3(sc2, sc2 * h2, sc2))
				tree_xforms[2].append(Transform3D(tb2, Vector3(tx, tree_seat_y, tz)))
				obstacles.append(ObstacleData.new(tx, ty, tz, 0.44 * sc2, ty + 7.5 * sc2))
			else:
				var sc_s: float = (0.88 + rng.randf() * 0.78) * alt_mod
				var snag_basis := Basis.from_euler(Vector3((rng.randf() - 0.5) * 0.06, rot_y, (rng.randf() - 0.5) * 0.06)).scaled(Vector3(sc_s, sc_s, sc_s))
				snag_xforms.append(Transform3D(snag_basis, Vector3(tx, tree_seat_y, tz)))
				obstacles.append(ObstacleData.new(tx, ty, tz, 0.38 * sc_s, ty + 6.0 * sc_s))

	# Fast-path for distant forest vista chunks (420m..960m): pack trees & snags ONLY (~0.3ms!)
	if far_trees_only:
		var far_tree_bufs: Array[PackedFloat32Array] = []
		var far_tree_counts: Array[int] = []
		for tv in tree_xforms:
			far_tree_counts.append(tv.size())
			far_tree_bufs.append(pack_xforms_buffer(tv))
		return {
			"far_only": true,
			"obstacles": [] as Array[ObstacleData],
			"shelters": [] as Array[ShelterData],
			"anchors": [] as Array[AnchorPointData],
			"tree_counts": far_tree_counts,
			"tree_bufs": far_tree_bufs,
			"snag_count": snag_xforms.size(),
			"snag_buf": pack_xforms_buffer(snag_xforms),
			"grass_count": 0,
			"grass_buf": PackedFloat32Array(),
			"log_count": 0,
			"log_buf": PackedFloat32Array(),
			"boulder_counts": [],
			"boulder_bufs": [],
			"alpine_rock_counts": [],
			"alpine_rock_bufs": [],
			"ice_spike_counts": [],
			"ice_spike_bufs": [],
			"extra_prop_counts": [],
			"extra_prop_bufs": [],
			"flag_pole_count": 0,
			"flag_pole_buf": PackedFloat32Array(),
			"flag_cloth_buf": PackedFloat32Array(),
			"ruin_count": 0,
			"ruin_buf": PackedFloat32Array(),
			"fissure_verts": PackedVector3Array(),
			"fissure_norms": PackedVector3Array(),
			"fissure_uvs": PackedVector2Array(),
		}

	# Stage I Lush Billowing 3D Meadow Grass (denser pure 3D grass tufts, 1:1 synced to shader treeline!)
	if y_max_est >= -30.0 and y_min_est < b.II + 92.0:
		for _gi in 960:
			var gx: float = x_start + rng.randf() * chunk_w
			var gz: float = z_start + rng.randf() * chunk_d
			var gy: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, gx, gz) if use_patch else vg.find_surface_y_at(gx, gz)
			if gy < -28.0 or gy > b.II + 76.0:
				continue
			var trail_w: float = eval_stage1_trail_weight(gx, gy, gz, b.II)
			if trail_w > 0.26:
				continue
			if sqrt(gx * gx + (gz - spawn_z) * (gz - spawn_z)) < 1.8:
				continue

			var slope_up: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, gx, gz) if use_patch else vg.eval_normal(gx, gy, gz, 0.55)
			if slope_up.y < 0.72:
				continue
			var g_tl: float = stage1_treeline_limit(gx, gz, b.II)
			var g_above: float = (gy - (slope_up.y - 0.80) * 34.0) - g_tl
			if g_above > -2.0:
				continue
			var grass_prob: float = 1.0 - AscentMath.smoothstep_val(-24.0, -2.0, g_above)
			if gy < b.II - 58.0:
				grass_prob = maxf(grass_prob, 0.94)
			if rng.randf() > grass_prob:
				continue

			var slope_right: Vector3 = slope_up.cross(Vector3.FORWARD).normalized()
			if slope_right.length_squared() < 0.01:
				slope_right = Vector3.RIGHT
			var slope_fwd: Vector3 = slope_right.cross(slope_up).normalized()
			var slope_basis := Basis(slope_right, slope_up, slope_fwd)

			var patch_h_val: float = AscentMath.smoothstep_val(0.28, 0.78, _shader_noise2d(gx * 0.024 - 3.1, gz * 0.024 + 7.4))
			var glade_n: float = _shader_noise2d(gx * 0.022 + 5.7, gz * 0.022 - 4.3)
			var trail_edge: bool = (trail_w >= 0.08 and trail_w <= 0.26)
			var cluster_count: int = 2 if (grass_prob > 0.60 and (glade_n > 0.50 or trail_edge)) else 1
			for _ci in cluster_count:
				var cx_g: float = gx if _ci == 0 else (gx + (rng.randf() - 0.5) * 2.4)
				var cz_g: float = gz if _ci == 0 else (gz + (rng.randf() - 0.5) * 2.4)
				var cy_g: float = gy if _ci == 0 else (_sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_g, cz_g) if use_patch else vg.find_surface_y_at(cx_g, cz_g, gy))
				if _ci > 0 and absf(cy_g - gy) > 0.80:
					continue
				var g_sc: float = (0.86 + rng.randf() * 0.52) * lerpf(0.74, 1.04, grass_prob)
				var g_h: float = lerpf(0.60, 1.38, patch_h_val) * (0.84 + rng.randf() * 0.34)
				var g_basis := slope_basis.rotated(slope_up, rng.randf() * TAU).scaled(Vector3(g_sc, g_sc * g_h, g_sc))
				grass_xforms.append(Transform3D(g_basis, Vector3(cx_g, cy_g - 0.06, cz_g)))

	# Stage I Fallen Conifer Logs
	if y_max_est >= -20.0 and y_min_est < b.II + 32.0 and rng.randf() < 0.22:
		var lx: float = x_start + rng.randf() * chunk_w
		var lz: float = z_start + rng.randf() * chunk_d
		var ly: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, lx, lz) if use_patch else vg.find_surface_y_at(lx, lz)
		if ly >= -18.0 and ly <= stage1_treeline_limit(lx, lz, b.II) - 6.0 and eval_stage1_trail_weight(lx, ly, lz, b.II) <= 0.16:
			var l_up: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, lx, lz) if use_patch else vg.eval_normal(lx, ly, lz)
			if l_up.y >= 0.84 and sqrt(lx * lx + (lz - spawn_z) * (lz - spawn_z)) >= 18.0:
				var sc_l: float = 0.90 + rng.randf() * 0.36
				var yaw_l: float = rng.randf() * TAU
				var l_right: Vector3 = l_up.cross(Vector3.FORWARD).normalized()
				var l_fwd: Vector3 = l_right.cross(l_up).normalized()
				var l_rot := Basis(l_right, l_up, l_fwd).rotated(l_up, yaw_l)
				# Verify both log ends sit close to terrain so fallen logs never bridge over dips
				var end_a: Vector3 = Vector3(lx, ly, lz) + l_rot * Vector3(-6.5 * sc_l, 0.0, 0.0)
				var end_b: Vector3 = Vector3(lx, ly, lz) + l_rot * Vector3(6.5 * sc_l, 0.0, 0.0)
				var ya: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, end_a.x, end_a.z) if use_patch else vg.find_surface_y_at(end_a.x, end_a.z, ly)
				var yb: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, end_b.x, end_b.z) if use_patch else vg.find_surface_y_at(end_b.x, end_b.z, ly)
				if absf(ya - end_a.y) < 0.85 and absf(yb - end_b.y) < 0.85:
					var log_y: float = minf(ly, (ya + yb) * 0.5) - 0.12 * sc_l
					log_xforms.append(Transform3D(l_rot.scaled(Vector3(sc_l, sc_l, sc_l)), Vector3(lx, log_y, lz)))
					for seg_off in [-6.0, -3.0, 0.0, 3.0, 6.0]:
						var w_off: Vector3 = l_rot * Vector3(seg_off * sc_l, 0.0, 0.0)
						obstacles.append(ObstacleData.new(lx + w_off.x, log_y + w_off.y, lz + w_off.z, 0.36 * sc_l, log_y + w_off.y + 0.46 * sc_l))

	# Stage I Large Faceted Granite Boulders (kept strictly in Stage I & off winding trails; Stages II-IV stay clean rock/snow)
	if y_max_est >= -40.0 and y_min_est < b.II:
		for sz_q in 2:
			for sx_q in 2:
				var bx: float = x_start + (float(sx_q) + rng.randf()) * half_w
				var bz: float = z_start + (float(sz_q) + rng.randf()) * half_d
				var by: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, bx, bz) if use_patch else vg.find_surface_y_at(bx, bz)
				if by < -40.0 or by >= b.II or rng.randf() >= 0.08:
					continue
				if eval_stage1_trail_weight(bx, by, bz, b.II) > 0.16:
					continue
				var b_norm: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, bx, bz) if use_patch else vg.eval_normal(bx, by, bz)
				if b_norm.y >= 0.62 and sqrt(bx * bx + (bz - spawn_z) * (bz - spawn_z)) >= 16.0:
					var rad: float = 1.9 + rng.randf() * 2.4
					var b_pick: Array[int] = [0, 1, 2, 6, 7]
					var variant: int = b_pick[rng.randi_range(0, b_pick.size() - 1)]
					var b_pos := Vector3(bx, by - rad * 0.24, bz)
					var b_scale := Vector3(rad * (0.9 + rng.randf() * 0.5), rad * (0.68 + rng.randf() * 0.35), rad * (0.9 + rng.randf() * 0.5))
					var b_rot := Vector3((rng.randf() - 0.5) * 0.5, rng.randf() * TAU, (rng.randf() - 0.5) * 0.5)
					boulder_xforms[variant].append(Transform3D(Basis.from_euler(b_rot).scaled(b_scale), b_pos))
					obstacles.append(ObstacleData.new(bx, by, bz, rad * 0.94, by + rad * 0.65))

	# Stage I Clustered Alpine Outcrops
	if y_max_est >= -30.0 and y_min_est < b.II:
		for _ri in 3:
			var stx: float = x_start + rng.randf() * chunk_w
			var stz: float = z_start + rng.randf() * chunk_d
			var sty: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, stx, stz) if use_patch else vg.find_surface_y_at(stx, stz)
			if sty < -28.0 or sty >= b.II:
				continue
			if eval_stage1_trail_weight(stx, sty, stz, b.II) > 0.16:
				continue
			var st_n: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, stx, stz) if use_patch else vg.eval_normal(stx, sty, stz)
			if st_n.y < 0.70 or sqrt(stx * stx + (stz - spawn_z) * (stz - spawn_z)) < 12.0:
				continue
			var s_var: int = rng.randi_range(3, 8)
			var s_rad: float = 0.85 + rng.randf() * 1.35
			var s_scale := Vector3(s_rad * (0.95 + rng.randf() * 0.45), s_rad * (0.62 if (s_var == 3 or s_var == 6) else (0.82 + rng.randf() * 0.32)), s_rad * (0.95 + rng.randf() * 0.45))
			var s_rot := Vector3((rng.randf() - 0.5) * 0.22, rng.randf() * TAU, (rng.randf() - 0.5) * 0.22)
			boulder_xforms[s_var].append(Transform3D(Basis.from_euler(s_rot).scaled(s_scale), Vector3(stx, sty - s_rad * 0.24, stz)))
			if s_rad > 1.15:
				obstacles.append(ObstacleData.new(stx, sty, stz, s_rad * 0.85, sty + s_rad * (0.42 if (s_var == 3 or s_var == 6) else 0.72)))

	# Batch 1 Blender outcrops & Ice Spikes (with high random variation + procedural companion clustering)
	var spawn_batch1_props: bool = true
	# Stages II-IV Blender Stylized Granite Rock Outcrops & Boulders (Batch 1 .glb kit)
	if spawn_batch1_props and y_max_est >= b.II + 25.0:
		for _ar in 4:
			var rx: float = x_start + rng.randf() * chunk_w
			var rz: float = z_start + rng.randf() * chunk_d
			var ry: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, rx, rz) if use_patch else vg.find_surface_y_at(rx, rz)
			if ry < b.II + 38.0:
				continue
			var r_norm: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, rx, rz) if use_patch else vg.eval_normal(rx, ry, rz)
			# Place on scenic sloped shoulders & rocky flanks (keep calm flat valleys open for driving!)
			if r_norm.y < 0.34 or r_norm.y > 0.90:
				continue
			var is_outcrop: bool = rng.randf() < 0.56
			var r_var: int = rng.randi_range(0, 1) if is_outcrop else rng.randi_range(2, 3)
			var r_sc: float = (1.25 + rng.randf() * 0.95) if is_outcrop else (0.95 + rng.randf() * 0.85)
			var up_tilt: Vector3 = Vector3.UP.lerp(r_norm, rng.randf_range(0.25, 0.55)).normalized()
			var r_right: Vector3 = up_tilt.cross(Vector3.FORWARD).normalized()
			if r_right.length_squared() < 0.01:
				r_right = Vector3.RIGHT
			var r_fwd: Vector3 = r_right.cross(up_tilt).normalized()
			var r_svec := Vector3(r_sc * rng.randf_range(0.76, 1.38), r_sc * rng.randf_range(0.68, 1.32), r_sc * rng.randf_range(0.76, 1.38))
			var r_basis := Basis(r_right, up_tilt, r_fwd).rotated(up_tilt, rng.randf() * TAU).scaled(r_svec)
			var sink_d: float = (rng.randf_range(0.55, 0.95) if is_outcrop else rng.randf_range(0.28, 0.58)) * r_sc
			var r_pos := Vector3(rx, ry, rz) - r_norm * sink_d
			alpine_rock_xforms[r_var].append(Transform3D(r_basis, r_pos))
			var col_r: float = (2.1 if is_outcrop else 1.2) * r_sc
			var col_h: float = (3.4 if is_outcrop else 1.5) * r_sc
			obstacles.append(ObstacleData.new(rx, ry, rz, col_r, ry + col_h))
			# 40% chance to scatter 1-2 smaller randomly offset/rotated companion stones for natural clusters
			if rng.randf() < 0.40:
				var comp_cnt: int = 1 if rng.randf() < 0.6 else 2
				for _cc in comp_cnt:
					var c_ang: float = rng.randf() * TAU
					var c_dist: float = rng.randf_range(1.8, 4.2) * r_sc
					var cx2: float = rx + cos(c_ang) * c_dist
					var cz2: float = rz + sin(c_ang) * c_dist
					var cy2: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx2, cz2) if use_patch else vg.find_surface_y_at(cx2, cz2, ry)
					if absf(cy2 - ry) > 3.2:
						continue
					var cn2: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx2, cz2) if use_patch else vg.eval_normal(cx2, cy2, cz2)
					var c_sc: float = r_sc * rng.randf_range(0.38, 0.68)
					var c_up: Vector3 = Vector3.UP.lerp(cn2, 0.45).normalized()
					var cr2: Vector3 = c_up.cross(Vector3.FORWARD).normalized()
					if cr2.length_squared() < 0.01:
						cr2 = Vector3.RIGHT
					var cf2: Vector3 = cr2.cross(c_up).normalized()
					var cb2 := Basis(cr2, c_up, cf2).rotated(c_up, rng.randf() * TAU).scaled(Vector3(c_sc * rng.randf_range(0.8, 1.3), c_sc * rng.randf_range(0.65, 1.2), c_sc * rng.randf_range(0.8, 1.3)))
					alpine_rock_xforms[rng.randi_range(2, 3)].append(Transform3D(cb2, Vector3(cx2, cy2, cz2) - cn2 * (0.35 * c_sc)))

	# Stages III-IV Blender Crystalline Ice Spikes (bursting between rocks & across glacier slopes!)
	if spawn_batch1_props and y_max_est >= b.III + 10.0:
		for _is in 3:
			var ix: float = x_start + rng.randf() * chunk_w
			var iz: float = z_start + rng.randf() * chunk_d
			var iy: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, ix, iz) if use_patch else vg.find_surface_y_at(ix, iz)
			if iy < b.III + 28.0:
				continue
			var i_norm: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, ix, iz) if use_patch else vg.eval_normal(ix, iy, iz)
			if i_norm.y < 0.30 or i_norm.y > 0.92:
				continue
			var i_var: int = 1 if (rng.randf() < 0.45 or iy >= b.IV) else 0
			var i_sc: float = 1.05 + rng.randf() * 0.85
			var i_up: Vector3 = Vector3.UP.lerp(i_norm, rng.randf_range(0.35, 0.60)).normalized()
			var i_right: Vector3 = i_up.cross(Vector3.FORWARD).normalized()
			if i_right.length_squared() < 0.01:
				i_right = Vector3.RIGHT
			var i_fwd: Vector3 = i_right.cross(i_up).normalized()
			var i_yaw: float = rng.randf() * TAU
			var i_basis := Basis(i_right, i_up, i_fwd).rotated(i_up, i_yaw).scaled(Vector3(i_sc * rng.randf_range(0.78, 1.32), i_sc * rng.randf_range(0.80, 1.42), i_sc * rng.randf_range(0.78, 1.32)))
			var i_pos := Vector3(ix, iy, iz) - i_norm * (rng.randf_range(0.32, 0.58) * i_sc)
			ice_spike_xforms[i_var].append(Transform3D(i_basis, i_pos))
			obstacles.append(ObstacleData.new(ix, iy, iz, 1.55 * i_sc, iy + 3.6 * i_sc))

			# Per concept sketch: flank ~65% of Ice Spike fields with companion fractured granite rocks!
			if rng.randf() < 0.65:
				var side_ang: float = i_yaw + rng.randf_range(-0.6, 0.6)
				var fx: float = ix + cos(side_ang) * (4.4 * i_sc)
				var fz: float = iz + sin(side_ang) * (4.4 * i_sc)
				var fy: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, fx, fz) if use_patch else vg.find_surface_y_at(fx, fz, iy)
				if absf(fy - iy) < 4.8:
					var fn: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, fx, fz) if use_patch else vg.eval_normal(fx, fy, fz)
					var f_sc: float = 0.95 + rng.randf() * 0.55
					var f_up: Vector3 = Vector3.UP.lerp(fn, 0.35).normalized()
					var fr: Vector3 = f_up.cross(Vector3.FORWARD).normalized()
					if fr.length_squared() < 0.01:
						fr = Vector3.RIGHT
					var ff: Vector3 = fr.cross(f_up).normalized()
					var fb := Basis(fr, f_up, ff).rotated(f_up, rng.randf() * TAU).scaled(Vector3(f_sc * rng.randf_range(0.8, 1.25), f_sc * rng.randf_range(0.75, 1.2), f_sc * rng.randf_range(0.8, 1.25)))
					alpine_rock_xforms[rng.randi_range(0, 2)].append(Transform3D(fb, Vector3(fx, fy, fz) - fn * (0.55 * f_sc)))
					obstacles.append(ObstacleData.new(fx, fy, fz, 1.8 * f_sc, fy + 2.8 * f_sc))

	# === WORLD-ALIVE STAGES I-IV PROPS (extra_prop_xforms[0..11]) ===
	# Stage I (restrained density so existing trees & grass stay breathable): Stumps (0), Trail Signposts (1), Alpine Ferns (2)
	if y_max_est >= -28.0 and y_min_est < b.II + 24.0:
		# 0: Weathered Tree Stumps (1-2 attempts/chunk, off trails)
		for _st_i in 2:
			if rng.randf() > 0.55:
				continue
			var sx: float = x_start + rng.randf() * chunk_w
			var sz: float = z_start + rng.randf() * chunk_d
			var sy: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, sx, sz) if use_patch else vg.find_surface_y_at(sx, sz)
			if sy < -22.0 or sy > stage1_treeline_limit(sx, sz, b.II) - 8.0 or eval_stage1_trail_weight(sx, sy, sz, b.II) > 0.16:
				continue
			if sqrt(sx * sx + (sz - spawn_z) * (sz - spawn_z)) < 14.0:
				continue
			var sn_s: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, sx, sz) if use_patch else vg.eval_normal(sx, sy, sz)
			if sn_s.y < 0.78:
				continue
			var st_sc: float = rng.randf_range(0.85, 1.45)
			var st_b := Basis.from_euler(Vector3(rng.randf_range(-0.08, 0.08), rng.randf() * TAU, rng.randf_range(-0.08, 0.08))).scaled(Vector3(st_sc, st_sc * rng.randf_range(0.82, 1.25), st_sc))
			extra_prop_xforms[0].append(Transform3D(st_b, Vector3(sx, sy - 0.10 * st_sc, sz)))
			obstacles.append(ObstacleData.new(sx, sy, sz, 0.60 * st_sc, sy + 0.95 * st_sc))

		# 1: Wooden Trail Signposts (sparse, right beside Stage I winding dirt trails)
		if rng.randf() < 0.28:
			for _sg_try in 6:
				var px_s: float = x_start + rng.randf() * chunk_w
				var pz_s: float = z_start + rng.randf() * chunk_d
				var py_s: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, px_s, pz_s) if use_patch else vg.find_surface_y_at(px_s, pz_s)
				if py_s < -14.0 or py_s > b.II - 8.0:
					continue
				var tw_s: float = eval_stage1_trail_weight(px_s, py_s, pz_s, b.II)
				if tw_s < 0.16 or tw_s > 0.36:
					continue
				if sqrt(px_s * px_s + (pz_s - spawn_z) * (pz_s - spawn_z)) < 16.0:
					continue
				var sgn_n: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, px_s, pz_s) if use_patch else vg.eval_normal(px_s, py_s, pz_s)
				if sgn_n.y < 0.80:
					continue
				var sg_sc: float = rng.randf_range(0.92, 1.15)
				var sg_b := Basis.from_euler(Vector3(rng.randf_range(-0.05, 0.05), rng.randf() * TAU, rng.randf_range(-0.05, 0.05))).scaled(Vector3(sg_sc, sg_sc, sg_sc))
				extra_prop_xforms[1].append(Transform3D(sg_b, Vector3(px_s, py_s - 0.08, pz_s)))
				obstacles.append(ObstacleData.new(px_s, py_s, pz_s, 0.32, py_s + 2.2 * sg_sc))
				break

		# 2: Restrained Alpine Fern & Wildflower Clusters (4 attempts/chunk in forest clearings)
		for _fn_i in 4:
			var fx_f: float = x_start + rng.randf() * chunk_w
			var fz_f: float = z_start + rng.randf() * chunk_d
			var fy_f: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, fx_f, fz_f) if use_patch else vg.find_surface_y_at(fx_f, fz_f)
			if fy_f < -20.0 or fy_f > stage1_treeline_limit(fx_f, fz_f, b.II) - 6.0 or eval_stage1_trail_weight(fx_f, fy_f, fz_f, b.II) > 0.22:
				continue
			var fn_up: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, fx_f, fz_f) if use_patch else vg.eval_normal(fx_f, fy_f, fz_f)
			if fn_up.y < 0.76:
				continue
			var fn_r: Vector3 = fn_up.cross(Vector3.FORWARD).normalized()
			if fn_r.length_squared() < 0.01:
				fn_r = Vector3.RIGHT
			var fn_f: Vector3 = fn_r.cross(fn_up).normalized()
			var fn_sc: float = rng.randf_range(0.80, 1.35)
			var fn_b := Basis(fn_r, fn_up, fn_f).rotated(fn_up, rng.randf() * TAU).scaled(Vector3(fn_sc, fn_sc * rng.randf_range(0.85, 1.25), fn_sc))
			extra_prop_xforms[2].append(Transform3D(fn_b, Vector3(fx_f, fy_f - 0.05, fz_f)))

	# Stage II (Granite Slopes): Cairns (3), Marker Poles (4), Dried Alpine Shrubs (5), Abandoned Crates (6)
	if y_max_est >= b.II + 20.0 and y_min_est < b.III + 40.0:
		# 3: Stacked Stone Trail Cairns
		if rng.randf() < 0.36:
			var cx_c: float = x_start + rng.randf() * chunk_w
			var cz_c: float = z_start + rng.randf() * chunk_d
			var cy_c: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_c, cz_c) if use_patch else vg.find_surface_y_at(cx_c, cz_c)
			if cy_c >= b.II + 25.0 and cy_c < b.III + 20.0:
				var cn_c: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_c, cz_c) if use_patch else vg.eval_normal(cx_c, cy_c, cz_c)
				if cn_c.y >= 0.76:
					var c_sc2: float = rng.randf_range(0.88, 1.38)
					var cb_c := Basis.from_euler(Vector3(rng.randf_range(-0.04, 0.04), rng.randf() * TAU, rng.randf_range(-0.04, 0.04))).scaled(Vector3(c_sc2, c_sc2 * rng.randf_range(0.88, 1.22), c_sc2))
					extra_prop_xforms[3].append(Transform3D(cb_c, Vector3(cx_c, cy_c - 0.08 * c_sc2, cz_c)))
					obstacles.append(ObstacleData.new(cx_c, cy_c, cz_c, 0.65 * c_sc2, cy_c + 1.15 * c_sc2))

		# 4: Weathered Route Marker Poles with Orange Ribbons
		if rng.randf() < 0.32:
			var mx_p: float = x_start + rng.randf() * chunk_w
			var mz_p: float = z_start + rng.randf() * chunk_d
			var my_p: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mx_p, mz_p) if use_patch else vg.find_surface_y_at(mx_p, mz_p)
			if my_p >= b.II + 30.0 and my_p < b.III + 80.0:
				var mn_p: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mx_p, mz_p) if use_patch else vg.eval_normal(mx_p, my_p, mz_p)
				if mn_p.y >= 0.68:
					var mp_sc: float = rng.randf_range(0.95, 1.28)
					var mp_b := Basis.from_euler(Vector3(rng.randf_range(-0.08, 0.08), rng.randf() * TAU, rng.randf_range(-0.08, 0.08))).scaled(Vector3(mp_sc, mp_sc, mp_sc))
					extra_prop_xforms[4].append(Transform3D(mp_b, Vector3(mx_p, my_p - 0.12, mz_p)))

		# 5: Dried High-Altitude Alpine Shrubs (4 attempts/chunk on rocky lower/mid Stage II slopes)
		for _sh_i in 4:
			var hx: float = x_start + rng.randf() * chunk_w
			var hz: float = z_start + rng.randf() * chunk_d
			var hy: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, hx, hz) if use_patch else vg.find_surface_y_at(hx, hz)
			if hy < b.II + 18.0 or hy > b.III - 120.0:
				continue
			var hn: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, hx, hz) if use_patch else vg.eval_normal(hx, hy, hz)
			if hn.y < 0.55 or hn.y > 0.90:
				continue
			var h_up: Vector3 = Vector3.UP.lerp(hn, 0.50).normalized()
			var h_r: Vector3 = h_up.cross(Vector3.FORWARD).normalized()
			if h_r.length_squared() < 0.01:
				h_r = Vector3.RIGHT
			var h_f: Vector3 = h_r.cross(h_up).normalized()
			var h_sc: float = rng.randf_range(0.75, 1.42)
			var h_b := Basis(h_r, h_up, h_f).rotated(h_up, rng.randf() * TAU).scaled(Vector3(h_sc * rng.randf_range(0.85, 1.25), h_sc * rng.randf_range(0.75, 1.15), h_sc * rng.randf_range(0.85, 1.25)))
			extra_prop_xforms[5].append(Transform3D(h_b, Vector3(hx, hy - 0.08 * h_sc, hz)))

		# 6: Rare Abandoned Supply Crates + Coiled Rope on flat benches
		if rng.randf() < 0.11:
			var kx: float = x_start + rng.randf() * chunk_w
			var kz: float = z_start + rng.randf() * chunk_d
			var ky: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, kx, kz) if use_patch else vg.find_surface_y_at(kx, kz)
			if ky >= b.II + 60.0 and ky < b.III - 20.0:
				var kn: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, kx, kz) if use_patch else vg.eval_normal(kx, ky, kz)
				if kn.y >= 0.86:
					var k_r: Vector3 = kn.cross(Vector3.FORWARD).normalized()
					if k_r.length_squared() < 0.01:
						k_r = Vector3.RIGHT
					var k_f: Vector3 = k_r.cross(kn).normalized()
					var k_sc: float = rng.randf_range(0.95, 1.22)
					var k_b := Basis(k_r, kn, k_f).rotated(kn, rng.randf() * TAU).scaled(Vector3(k_sc, k_sc, k_sc))
					extra_prop_xforms[6].append(Transform3D(k_b, Vector3(kx, ky - 0.08 * k_sc, kz)))
					obstacles.append(ObstacleData.new(kx, ky, kz, 0.78 * k_sc, ky + 0.90 * k_sc))

	# Stage III-IV: Cracked Blue Glacier Slabs (7), Rescue Beacons (8), Wind-Bent Torn Tents (9)
	if y_max_est >= b.III + 20.0:
		# 7: Cracked Blue Glacier Slabs (2 attempts/chunk across Stage III & IV)
		for _gl_i in 2:
			var glx: float = x_start + rng.randf() * chunk_w
			var glz: float = z_start + rng.randf() * chunk_d
			var gly: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, glx, glz) if use_patch else vg.find_surface_y_at(glx, glz)
			if gly < b.III + 35.0:
				continue
			var gln: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, glx, glz) if use_patch else vg.eval_normal(glx, gly, glz)
			if gln.y < 0.36 or gln.y > 0.90:
				continue
			var gl_up: Vector3 = Vector3.UP.lerp(gln, 0.45).normalized()
			var gl_r: Vector3 = gl_up.cross(Vector3.FORWARD).normalized()
			if gl_r.length_squared() < 0.01:
				gl_r = Vector3.RIGHT
			var gl_f: Vector3 = gl_r.cross(gl_up).normalized()
			var gl_sc: float = rng.randf_range(1.05, 1.85)
			var gl_b := Basis(gl_r, gl_up, gl_f).rotated(gl_up, rng.randf() * TAU).scaled(Vector3(gl_sc * rng.randf_range(0.80, 1.35), gl_sc * rng.randf_range(0.75, 1.30), gl_sc * rng.randf_range(0.80, 1.35)))
			extra_prop_xforms[7].append(Transform3D(gl_b, Vector3(glx, gly, glz) - gln * (0.48 * gl_sc)))
			obstacles.append(ObstacleData.new(glx, gly, glz, 1.55 * gl_sc, gly + 2.2 * gl_sc))

		# 8: Half-Buried Rescue Beacons (Stage III & lower Stage IV visible shoulders)
		if rng.randf() < 0.14:
			var bcx: float = x_start + rng.randf() * chunk_w
			var bcz: float = z_start + rng.randf() * chunk_d
			var bcy: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, bcx, bcz) if use_patch else vg.find_surface_y_at(bcx, bcz)
			if bcy >= b.III + 40.0 and bcy < b.IV + 260.0:
				var bcn: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, bcx, bcz) if use_patch else vg.eval_normal(bcx, bcy, bcz)
				if bcn.y >= 0.74:
					var bc_sc: float = rng.randf_range(0.95, 1.25)
					var bc_b := Basis.from_euler(Vector3(rng.randf_range(-0.10, 0.10), rng.randf() * TAU, rng.randf_range(-0.10, 0.10))).scaled(Vector3(bc_sc, bc_sc, bc_sc))
					extra_prop_xforms[8].append(Transform3D(bc_b, Vector3(bcx, bcy - 0.18, bcz)))
					obstacles.append(ObstacleData.new(bcx, bcy, bcz, 0.65 * bc_sc, bcy + 2.2 * bc_sc))

		# 9: Rare Wind-Bent Torn Expedition Tents on flat snowy Stage III benches
		if rng.randf() < 0.07:
			var tnx: float = x_start + rng.randf() * chunk_w
			var tnz: float = z_start + rng.randf() * chunk_d
			var tny: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tnx, tnz) if use_patch else vg.find_surface_y_at(tnx, tnz)
			if tny >= b.III + 60.0 and tny < b.IV + 100.0:
				var tnn: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tnx, tnz) if use_patch else vg.eval_normal(tnx, tny, tnz)
				if tnn.y >= 0.86:
					var tn_r: Vector3 = tnn.cross(Vector3.FORWARD).normalized()
					if tn_r.length_squared() < 0.01:
						tn_r = Vector3.RIGHT
					var tn_f: Vector3 = tn_r.cross(tnn).normalized()
					var tn_sc: float = rng.randf_range(1.05, 1.32)
					var tn_b := Basis(tn_r, tnn, tn_f).rotated(tnn, rng.randf() * TAU).scaled(Vector3(tn_sc, tn_sc, tn_sc))
					extra_prop_xforms[9].append(Transform3D(tn_b, Vector3(tnx, tny - 0.12 * tn_sc, tnz)))
					obstacles.append(ObstacleData.new(tnx, tny, tnz, 1.45 * tn_sc, tny + 1.35 * tn_sc))

	# Stage IV (Above the Clouds): Tattered Prayer Flags (10), Carved Alpine Stone Monoliths (11)
	if y_max_est >= b.IV + 15.0:
		# 10: Tattered Prayer Flags strung between poles on high ridges
		if rng.randf() < 0.14:
			var pfx: float = x_start + rng.randf() * chunk_w
			var pfz: float = z_start + rng.randf() * chunk_d
			var pfy: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, pfx, pfz) if use_patch else vg.find_surface_y_at(pfx, pfz)
			if pfy >= b.IV + 25.0:
				var pfn: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, pfx, pfz) if use_patch else vg.eval_normal(pfx, pfy, pfz)
				if pfn.y >= 0.76:
					var pf_sc: float = rng.randf_range(1.00, 1.30)
					var pf_b := Basis.from_euler(Vector3(rng.randf_range(-0.06, 0.06), rng.randf() * TAU, rng.randf_range(-0.06, 0.06))).scaled(Vector3(pf_sc, pf_sc, pf_sc))
					extra_prop_xforms[10].append(Transform3D(pf_b, Vector3(pfx, pfy - 0.14, pfz)))

		# 11: Ancient Carved Alpine Stone Monoliths on dramatic Stage IV shoulders
		if rng.randf() < 0.11:
			var mnx: float = x_start + rng.randf() * chunk_w
			var mnz: float = z_start + rng.randf() * chunk_d
			var mny: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mnx, mnz) if use_patch else vg.find_surface_y_at(mnx, mnz)
			if mny >= b.IV + 35.0:
				var mnn: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mnx, mnz) if use_patch else vg.eval_normal(mnx, mny, mnz)
				if mnn.y >= 0.70:
					var mn_sc: float = rng.randf_range(1.05, 1.65)
					var mn_b := Basis.from_euler(Vector3(rng.randf_range(-0.08, 0.08), rng.randf() * TAU, rng.randf_range(-0.08, 0.08))).scaled(Vector3(mn_sc * rng.randf_range(0.85, 1.20), mn_sc * rng.randf_range(0.90, 1.35), mn_sc * rng.randf_range(0.85, 1.20)))
					extra_prop_xforms[11].append(Transform3D(mn_b, Vector3(mnx, mny - 0.25 * mn_sc, mnz)))
					obstacles.append(ObstacleData.new(mnx, mny, mnz, 0.90 * mn_sc, mny + 3.4 * mn_sc))

	# Stage II+ Climbing Anchor Fissures (projected onto steep rock!)
	if y_max_est >= b.II - 12.0:
		var cell_w: float = chunk_w / 3.0
		var cell_d: float = chunk_d / 3.0
		for sz_cell in 3:
			for sx_cell in 3:
				var ax: float = x_start + (float(sx_cell) + lerpf(0.22, 0.78, rng.randf())) * cell_w
				var az: float = z_start + (float(sz_cell) + lerpf(0.22, 0.78, rng.randf())) * cell_d
				var ay: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, ax, az) if use_patch else vg.find_surface_y_at(ax, az)
				if ay < b.II - 4.0:
					continue
				var a_norm: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, ax, az) if use_patch else vg.eval_normal(ax, ay, az)
				if a_norm.y < 0.05 or a_norm.y > 0.72:
					continue
				if rng.randf() > 0.65:
					continue
				var p0 := Vector3(ax, ay, az)
				anchors.append(AnchorPointData.new(p0, a_norm))

				var ref_up := Vector3.RIGHT if absf(a_norm.y) > 0.95 else Vector3.UP
				var tang_x: Vector3 = ref_up.cross(a_norm).normalized()
				var tang_y: Vector3 = a_norm.cross(tang_x).normalized()
				var roll_a: float = (rng.randf() - 0.5) * 0.85
				var cr: float = cos(roll_a)
				var sr: float = sin(roll_a)
				var rx_dir: Vector3 = tang_x * cr + tang_y * sr
				var ry_dir: Vector3 = -tang_x * sr + tang_y * cr

				var patch_pts: Array[Vector3] = []
				var patch_uvs: Array[Vector2] = []
				var half_s: float = 0.50
				for gr in 3:
					var fv: float = float(gr) * 0.5
					var oy: float = (fv - 0.5) * 2.0 * half_s
					for gc in 3:
						var fu: float = float(gc) * 0.5
						var ox: float = (fu - 0.5) * 2.0 * half_s
						var p_try: Vector3 = p0 + rx_dir * ox + ry_dir * oy
						var p_surf: Vector3
						if use_patch:
							var sy_p: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, p_try.x, p_try.z)
							p_surf = Vector3(p_try.x, sy_p, p_try.z)
						else:
							var hit: Dictionary = vg.raycast_sdf(p_try + a_norm * 1.2, -a_norm, 2.8)
							p_surf = (hit["pos"] as Vector3) if not hit.is_empty() else p_try
						patch_pts.append(p_surf + a_norm * 0.06)
						patch_uvs.append(Vector2(fu, 1.0 - fv))

				for gr in 2:
					for gc in 2:
						var i00: int = gr * 3 + gc
						var i10: int = i00 + 1
						var i01: int = i00 + 3
						var i11: int = i01 + 1
						for tri_i in [i00, i01, i10, i10, i01, i11]:
							fissure_verts.append(patch_pts[tri_i])
							fissure_norms.append(a_norm)
							fissure_uvs.append(patch_uvs[tri_i])

	# Pre-pack MultiMesh transform buffers on the worker thread so main-thread commits do 1 bulk upload instead of 400+ GDScript calls
	var tree_bufs: Array[PackedFloat32Array] = []
	var tree_counts: Array[int] = []
	for tv in tree_xforms:
		tree_counts.append(tv.size())
		tree_bufs.append(pack_xforms_buffer(tv))
	var boulder_bufs: Array[PackedFloat32Array] = []
	var boulder_counts: Array[int] = []
	for bv in boulder_xforms:
		boulder_counts.append(bv.size())
		boulder_bufs.append(pack_xforms_buffer(bv))
	var alpine_rock_bufs: Array[PackedFloat32Array] = []
	var alpine_rock_counts: Array[int] = []
	for arv in alpine_rock_xforms:
		alpine_rock_counts.append(arv.size())
		alpine_rock_bufs.append(pack_xforms_buffer(arv))
	var ice_spike_bufs: Array[PackedFloat32Array] = []
	var ice_spike_counts: Array[int] = []
	for isv in ice_spike_xforms:
		ice_spike_counts.append(isv.size())
		ice_spike_bufs.append(pack_xforms_buffer(isv))
	var extra_prop_bufs: Array[PackedFloat32Array] = []
	var extra_prop_counts: Array[int] = []
	for epv in extra_prop_xforms:
		extra_prop_counts.append(epv.size())
		extra_prop_bufs.append(pack_xforms_buffer(epv))

	return {
		"obstacles": obstacles,
		"shelters": shelters,
		"anchors": anchors,
		"tree_counts": tree_counts,
		"tree_bufs": tree_bufs,
		"snag_count": snag_xforms.size(),
		"snag_buf": pack_xforms_buffer(snag_xforms),
		"grass_count": grass_xforms.size(),
		"grass_buf": pack_xforms_buffer(grass_xforms),
		"log_count": log_xforms.size(),
		"log_buf": pack_xforms_buffer(log_xforms),
		"boulder_counts": boulder_counts,
		"boulder_bufs": boulder_bufs,
		"alpine_rock_counts": alpine_rock_counts,
		"alpine_rock_bufs": alpine_rock_bufs,
		"ice_spike_counts": ice_spike_counts,
		"ice_spike_bufs": ice_spike_bufs,
		"extra_prop_counts": extra_prop_counts,
		"extra_prop_bufs": extra_prop_bufs,
		"flag_pole_count": flag_pole_xforms.size(),
		"flag_pole_buf": pack_xforms_buffer(flag_pole_xforms),
		"flag_cloth_buf": pack_xforms_buffer(flag_cloth_xforms),
		"ruin_count": ruin_xforms.size(),
		"ruin_buf": pack_xforms_buffer(ruin_xforms),
		"fissure_verts": fissure_verts,
		"fissure_norms": fissure_norms,
		"fissure_uvs": fissure_uvs,
	}
