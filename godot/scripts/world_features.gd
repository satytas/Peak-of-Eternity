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
	var alpine_rock_xforms: Array[Array] = [[], [], [], [], []]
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
		var is_macro_rock_cell: bool = (not far_trees_only) and y_max_est >= b.II + 35.0 and y_min_est < b.IV - 45.0 and ((chunk_x & 1) == (chunk_z & 1))
		var pad_m: float = 28.0 if is_macro_rock_cell else 11.0
		var ox_c: int = int(floorf((x_start - pad_m) * patch_inv_vs))
		var oz_c: int = int(floorf((z_start - pad_m) * patch_inv_vs))
		var ex_c: int = int(ceilf((x_start + chunk_w + pad_m) * patch_inv_vs))
		var ez_c: int = int(ceilf((z_start + chunk_d + pad_m) * patch_inv_vs))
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
	var tussock_xforms: Array[Transform3D] = []
	var log_xforms: Array[Transform3D] = []
	var boulder_xforms: Array[Array] = [[], [], [], [], [], [], [], [], []]
	var alpine_rock_xforms: Array[Array] = [[], [], [], [], [], [], [], [], [], []]
	var ice_spike_xforms: Array[Array] = [[], []]
	var extra_prop_xforms: Array[Array] = [[], [], [], [], [], [], [], [], [], [], [], [], [], []]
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
			"tussock_count": 0,
			"tussock_buf": PackedFloat32Array(),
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

	# Stage I Full Grounded Fallen Conifer Logs (aligned tip-to-tip along exact slope)
	if y_max_est >= -22.0 and y_min_est < b.II + 24.0:
		for _li in 2:
			if rng.randf() > 0.58:
				continue
			var lx: float = x_start + rng.randf() * chunk_w
			var lz: float = z_start + rng.randf() * chunk_d
			var ly: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, lx, lz) if use_patch else vg.find_surface_y_at(lx, lz)
			if ly < -20.0 or ly > stage1_treeline_limit(lx, lz, b.II) - 6.0 or eval_stage1_trail_weight(lx, ly, lz, b.II) > 0.16:
				continue
			var l_up: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, lx, lz) if use_patch else vg.eval_normal(lx, ly, lz)
			if l_up.y < 0.76 or sqrt(lx * lx + (lz - spawn_z) * (lz - spawn_z)) < 16.0:
				continue
			var sc_l: float = rng.randf_range(0.88, 1.24)
			var yaw_l: float = rng.randf() * TAU
			var dir_xz := Vector3(cos(yaw_l), 0.0, sin(yaw_l))
			var ax_l: float = lx - dir_xz.x * (4.4 * sc_l)
			var az_l: float = lz - dir_xz.z * (4.4 * sc_l)
			var bx_l: float = lx + dir_xz.x * (4.4 * sc_l)
			var bz_l: float = lz + dir_xz.z * (4.4 * sc_l)
			var ya: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, ax_l, az_l) if use_patch else vg.find_surface_y_at(ax_l, az_l, ly)
			var yb: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, bx_l, bz_l) if use_patch else vg.find_surface_y_at(bx_l, bz_l, ly)
			if absf(ya - ly) > 2.6 or absf(yb - ly) > 2.6:
				continue
			var end_a_gnd := Vector3(ax_l, ya, az_l)
			var end_b_gnd := Vector3(bx_l, yb, bz_l)
			var x_axis: Vector3 = (end_b_gnd - end_a_gnd).normalized()
			var z_axis: Vector3 = x_axis.cross(l_up).normalized()
			if z_axis.length_squared() < 0.01:
				continue
			var y_axis: Vector3 = z_axis.cross(x_axis).normalized()
			var l_rot := Basis(x_axis, y_axis, z_axis)
			var log_y: float = minf(ly, (ya + yb) * 0.5) - 0.08 * sc_l
			log_xforms.append(Transform3D(l_rot.scaled(Vector3(sc_l, sc_l, sc_l)), Vector3(lx, log_y, lz)))
			for seg_off in [-4.2, -2.1, 0.0, 2.1, 4.2]:
				var w_off: Vector3 = l_rot * Vector3(seg_off * sc_l, 0.0, 0.0)
				obstacles.append(ObstacleData.new(lx + w_off.x, log_y + w_off.y, lz + w_off.z, 0.42 * sc_l, log_y + w_off.y + 0.65 * sc_l))

	# Stage I Grounded Chiseled Mossy Boulders (framing winding trails & wooded rocky pockets — zero ny > 0.94 bug!)
	if y_max_est >= -40.0 and y_min_est < b.II:
		# A) Trail-shoulder framing boulders (like Over the Hill & Firewatch routes!)
		if rng.randf() < 0.42:
			for _tb_try in 8:
				var bx: float = x_start + rng.randf() * chunk_w
				var bz: float = z_start + rng.randf() * chunk_d
				var by: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, bx, bz) if use_patch else vg.find_surface_y_at(bx, bz)
				if by < -30.0 or by >= b.II - 8.0 or sqrt(bx * bx + (bz - spawn_z) * (bz - spawn_z)) < 18.0:
					continue
				var tw_b: float = eval_stage1_trail_weight(bx, by, bz, b.II)
				if tw_b < 0.02 or tw_b > 0.16:
					continue
				var b_norm: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, bx, bz) if use_patch else vg.eval_normal(bx, by, bz)
				if b_norm.y < 0.65:
					continue
				var b_up: Vector3 = Vector3.UP.lerp(b_norm, 0.55).normalized()
				var b_r: Vector3 = b_up.cross(Vector3.FORWARD).normalized()
				if b_r.length_squared() < 0.01:
					b_r = Vector3.RIGHT
				var b_f: Vector3 = b_r.cross(b_up).normalized()
				var variant: int = rng.randi_range(0, 2)
				var b_sc: float = rng.randf_range(0.65, 1.05)
				var b_basis := Basis(b_r, b_up, b_f).rotated(b_up, rng.randf() * TAU).scaled(Vector3(b_sc * rng.randf_range(0.95, 1.32), b_sc * rng.randf_range(0.52, 0.78), b_sc * rng.randf_range(0.95, 1.32)))
				boulder_xforms[variant].append(Transform3D(b_basis, Vector3(bx, by - 0.12 * b_sc, bz)))
				obstacles.append(ObstacleData.new(bx, by, bz, 1.9 * b_sc, by + 2.2 * b_sc))
				# Tuck 1 companion low boulder cluster tightly next to it
				var c_ang: float = rng.randf() * TAU
				var cx_b: float = bx + cos(c_ang) * (2.9 * b_sc)
				var cz_b: float = bz + sin(c_ang) * (2.9 * b_sc)
				var cy_b: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_b, cz_b) if use_patch else vg.find_surface_y_at(cx_b, cz_b, by)
				if absf(cy_b - by) < 1.8 and eval_stage1_trail_weight(cx_b, cy_b, cz_b, b.II) < 0.14:
					var cn_b: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_b, cz_b) if use_patch else vg.eval_normal(cx_b, cy_b, cz_b)
					var cu: Vector3 = Vector3.UP.lerp(cn_b, 0.60).normalized()
					var cr_b: Vector3 = cu.cross(Vector3.FORWARD).normalized()
					if cr_b.length_squared() < 0.01:
						cr_b = Vector3.RIGHT
					var cf_b: Vector3 = cr_b.cross(cu).normalized()
					var cs: float = b_sc * rng.randf_range(0.65, 0.92)
					boulder_xforms[2].append(Transform3D(Basis(cr_b, cu, cf_b).rotated(cu, rng.randf() * TAU).scaled(Vector3(cs, cs * 0.85, cs)), Vector3(cx_b, cy_b - 0.12 * cs, cz_b)))
				break

		# B) Wooded rocky glades (cohesive 2-3 boulder mossy formations off the trail)
		for sz_q in 2:
			for sx_q in 2:
				var bx: float = x_start + (float(sx_q) + rng.randf()) * half_w
				var bz: float = z_start + (float(sz_q) + rng.randf()) * half_d
				var by: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, bx, bz) if use_patch else vg.find_surface_y_at(bx, bz)
				if by < -40.0 or by >= b.II - 4.0 or eval_stage1_trail_weight(bx, by, bz, b.II) > 0.16:
					continue
				var pocket_n: float = _shader_noise2d(bx * 0.014 + 1.9, bz * 0.014 - 3.2)
				if pocket_n < 0.56 or rng.randf() > 0.45:
					continue
				var b_norm: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, bx, bz) if use_patch else vg.eval_normal(bx, by, bz)
				if b_norm.y < 0.58 or sqrt(bx * bx + (bz - spawn_z) * (bz - spawn_z)) < 16.0:
					continue
				var b_up: Vector3 = Vector3.UP.lerp(b_norm, 0.55).normalized()
				var b_r: Vector3 = b_up.cross(Vector3.FORWARD).normalized()
				if b_r.length_squared() < 0.01:
					b_r = Vector3.RIGHT
				var b_f: Vector3 = b_r.cross(b_up).normalized()
				var variant: int = rng.randi_range(0, 1)
				var b_sc: float = rng.randf_range(0.72, 1.22)
				var b_basis := Basis(b_r, b_up, b_f).rotated(b_up, rng.randf() * TAU).scaled(Vector3(b_sc * rng.randf_range(0.95, 1.32), b_sc * rng.randf_range(0.50, 0.76), b_sc * rng.randf_range(0.95, 1.32)))
				boulder_xforms[variant].append(Transform3D(b_basis, Vector3(bx, by - 0.14 * b_sc, bz)))
				obstacles.append(ObstacleData.new(bx, by, bz, 2.0 * b_sc, by + 2.3 * b_sc))
				for _bc in 2:
					var c_ang: float = rng.randf() * TAU
					var c_dist: float = rng.randf_range(2.2, 4.0) * b_sc
					var cx_b: float = bx + cos(c_ang) * c_dist
					var cz_b: float = bz + sin(c_ang) * c_dist
					var cy_b: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_b, cz_b) if use_patch else vg.find_surface_y_at(cx_b, cz_b, by)
					if absf(cy_b - by) > 2.2 or eval_stage1_trail_weight(cx_b, cy_b, cz_b, b.II) > 0.16:
						continue
					var cn_b: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_b, cz_b) if use_patch else vg.eval_normal(cx_b, cy_b, cz_b)
					var cu: Vector3 = Vector3.UP.lerp(cn_b, 0.60).normalized()
					var cr_b: Vector3 = cu.cross(Vector3.FORWARD).normalized()
					if cr_b.length_squared() < 0.01:
						cr_b = Vector3.RIGHT
					var cf_b: Vector3 = cr_b.cross(cu).normalized()
					var cs: float = b_sc * rng.randf_range(0.55, 0.85)
					boulder_xforms[2 if _bc == 0 else rng.randi_range(0, 2)].append(Transform3D(Basis(cr_b, cu, cf_b).rotated(cu, rng.randf() * TAU).scaled(Vector3(cs, cs * 0.82, cs)), Vector3(cx_b, cy_b - 0.15 * cs, cz_b)))

	# === STAGES II-III VARIED GEOLOGICAL FORMATIONS & SHELTERED ALPINE LIFE ===
	# ZERO rocks perched loosely on steep slopes, ZERO 3D rock props in Stage IV (pure moonlit peaks!).
	# (A) Even checkerboard cells (even, even): Concave valley & alpine bench formations across 4 distinct archetypes:
	#     1) Grand Valley Basin / "Boulder Lake" (interlocking megas + companions + sprawling talus + Stage III blue-ice shelves!)
	#     2) Broad Flat Stratified Bedrock Table (wide, low-profile flat rock shelf + flanking stones)
	#     3) Solitary / Lone Monumental Glacial Erratic (quiet standalone monolith on flat bench/pass)
	#     4) Concave Dry Rock-Stream / Talus Boulder Field (elongated downhill-graded boulder river, Stage II)
	#     + Sheltered lee-side bleached timber snags, golden-olive tussock grass pockets & rare rock-matched cairns (Stage II)!
	if y_max_est >= b.II + 35.0 and y_min_est < b.IV - 45.0 and (chunk_x & 1) == 0 and (chunk_z & 1) == 0:
		var best_score: float = -999.0
		var mx: float = 0.0
		var my: float = -INF
		var mz: float = 0.0
		var m_norm := Vector3.UP
		var uphill_dir := Vector2(0.0, -1.0)
		var best_concavity: float = 0.0
		var best_uphill_rise: float = 0.0
		var found_basin: bool = false
		var ring_r: float = 22.0
		var ring_dirs: Array[Vector2] = [
			Vector2(1.0, 0.0), Vector2(0.7071, 0.7071), Vector2(0.0, 1.0), Vector2(-0.7071, 0.7071),
			Vector2(-1.0, 0.0), Vector2(-0.7071, -0.7071), Vector2(0.0, -1.0), Vector2(0.7071, -0.7071),
		]
		for _cand in 16:
			var cx_t: float = x_start + rng.randf_range(16.0, chunk_w - 16.0)
			var cz_t: float = z_start + rng.randf_range(16.0, chunk_d - 16.0)
			var cy_t: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_t, cz_t) if use_patch else vg.find_surface_y_at(cx_t, cz_t)
			if cy_t < b.II + 48.0 or cy_t >= b.IV - 55.0:
				continue
			var n_t: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_t, cz_t) if use_patch else vg.eval_normal(cx_t, cy_t, cz_t)
			var is_s3_t: bool = (cy_t >= b.III - 25.0)
			var min_ny: float = 0.87 if is_s3_t else 0.85
			if n_t.y < min_ny:
				continue

			var sum_ry: float = 0.0
			var max_ry: float = -1e9
			var min_ry: float = 1e9
			var best_up := Vector2(0.0, -1.0)
			for rdir in ring_dirs:
				var rx_r: float = cx_t + rdir.x * ring_r
				var rz_r: float = cz_t + rdir.y * ring_r
				var ry_r: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, rx_r, rz_r) if use_patch else vg.find_surface_y_at(rx_r, rz_r, cy_t)
				sum_ry += ry_r
				if ry_r > max_ry:
					max_ry = ry_r
					best_up = rdir
				if ry_r < min_ry:
					min_ry = ry_r

			var avg_ry: float = sum_ry * 0.125
			var concavity: float = avg_ry - cy_t
			var uphill_rise: float = max_ry - cy_t
			var downhill_drop: float = cy_t - min_ry

			if downhill_drop > uphill_rise * 1.05:
				continue
			if is_s3_t:
				if concavity < 0.25 or (concavity < 1.15 and uphill_rise < 8.5):
					continue
			else:
				if concavity < 0.05 or (concavity < 0.55 and uphill_rise < 5.0):
					continue

			var basin_score: float = concavity * 2.3 + minf(uphill_rise, 22.0) * 0.44 + (n_t.y - min_ny) * 6.0
			if basin_score > best_score:
				best_score = basin_score
				mx = cx_t
				my = cy_t
				mz = cz_t
				m_norm = n_t
				uphill_dir = best_up
				best_concavity = concavity
				best_uphill_rise = uphill_rise
				found_basin = true

		if found_basin:
			var rock_zone: float = _shader_noise2d(mx * 0.0052 + 3.1, mz * 0.0052 - 2.4)
			var is_s3: bool = (my >= b.III - 25.0)
			var zone_req: float = 0.48 if is_s3 else 0.24
			if rock_zone >= zone_req:
				var up_ang: float = atan2(uphill_dir.y, uphill_dir.x)
				var arch_roll: float = rng.randf()
				# Choose archetype guided by real local geology (deep bowl -> lake/ice, gentle bench -> lone/flat, gully -> rock-stream)
				var arch_type: int = 0
				if is_s3:
					if arch_roll < 0.40:
						arch_type = 0 # Grand Snow Basin (with optional Stage III blue glacier ice shelf!)
					elif arch_roll < 0.66:
						arch_type = 1 # Wide Flat Snow-Capped Bedrock Table
					else:
						arch_type = 2 # Solitary Glacial Erratic Monolith
				else:
					if best_concavity < 0.38 and m_norm.y >= 0.86 and arch_roll < 0.56:
						arch_type = 2 # Solitary Lone Erratic on open flat alpine bench
					elif arch_roll < 0.34:
						arch_type = 0 # Grand Valley Basin / "Boulder Lake"
					elif arch_roll < 0.58:
						arch_type = 1 # Broad Flat Stratified Bedrock Table
					elif arch_roll < 0.82:
						arch_type = 2 # Solitary / Lone Monumental Erratic
					else:
						arch_type = 3 # Concave Rock-Stream / Dry Talus Boulder Field

				var up_hero: Vector3 = Vector3.UP.lerp(m_norm, 0.76).normalized()
				var cross_slope := Vector3(-uphill_dir.y, 0.0, uphill_dir.x)
				var fwd_hero: Vector3 = cross_slope.cross(up_hero).normalized()
				if fwd_hero.length_squared() < 0.01:
					fwd_hero = Vector3.FORWARD
				var right_hero: Vector3 = up_hero.cross(fwd_hero).normalized()
				var base_anchor_sc: float = 1.25

				if arch_type == 0:
					# ARCHETYPE 0: Grand Valley Basin / "Boulder Lake" (varied scale, count & interlocking layout!)
					var h_var: int = rng.randi_range(0, 2)
					var h_sc: float = rng.randf_range(1.22, 1.88) if is_s3 else rng.randf_range(1.20, 2.08)
					base_anchor_sc = h_sc
					var fp_r: float = 6.6 * h_sc
					var fy_min: float = my
					for fp_off in [Vector2(fp_r, 0.0), Vector2(-fp_r, 0.0), Vector2(0.0, fp_r), Vector2(0.0, -fp_r)]:
						var f_y: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mx + fp_off.x, mz + fp_off.y) if use_patch else vg.find_surface_y_at(mx + fp_off.x, mz + fp_off.y, my)
						fy_min = minf(fy_min, f_y)
					var h_rot := Basis(right_hero, up_hero, fwd_hero).rotated(up_hero, rng.randf_range(-0.75, 0.75))
					var h_svec := Vector3(h_sc * rng.randf_range(0.92, 1.24), h_sc * rng.randf_range(0.76, 1.06), h_sc * rng.randf_range(0.92, 1.24))
					var seat_y: float = lerpf(my, fy_min, 0.45) - 0.36 * h_sc
					alpine_rock_xforms[h_var].append(Transform3D(h_rot.scaled(h_svec), Vector3(mx, seat_y, mz)))
					obstacles.append(ObstacleData.new(mx, my, mz, 7.6 * h_sc, my + 6.0 * h_sc))

					# 1-2 interlocking secondary mega shoulders (mix in flat slabs & megas for varied silhouettes!)
					var sec_cnt: int = rng.randi_range(1, 2) if (not is_s3 and rng.randf() < 0.78) else (1 if rng.randf() < 0.65 else 0)
					for si in sec_cnt:
						var side_sign: float = (-1.0 if si == 0 else 1.0) * (1.0 if rng.randf() < 0.5 else -1.0)
						var s_ang: float = up_ang + side_sign * rng.randf_range(0.95, 1.95)
						var s_dist: float = rng.randf_range(7.2, 11.4) * h_sc
						var sx_m: float = mx + cos(s_ang) * s_dist
						var sz_m: float = mz + sin(s_ang) * s_dist
						var sy_m: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, sx_m, sz_m) if use_patch else vg.find_surface_y_at(sx_m, sz_m, my)
						var sn_m: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, sx_m, sz_m) if use_patch else vg.eval_normal(sx_m, sy_m, sz_m)
						if absf(sy_m - my) < 7.5 and sn_m.y >= 0.82:
							var su_m: Vector3 = Vector3.UP.lerp(sn_m, 0.78).normalized()
							var sr_m: Vector3 = su_m.cross(Vector3.FORWARD).normalized()
							if sr_m.length_squared() < 0.01:
								sr_m = Vector3.RIGHT
							var sf_m: Vector3 = sr_m.cross(su_m).normalized()
							var s_sc: float = h_sc * rng.randf_range(0.52, 0.80)
							var s_var: int = 5 if rng.randf() < 0.35 else ((h_var + rng.randi_range(1, 2)) % 3)
							var sm_xform := Basis(sr_m, su_m, sf_m).rotated(su_m, rng.randf() * TAU).scaled(Vector3(s_sc * rng.randf_range(0.92, 1.22), s_sc * rng.randf_range(0.72, 1.02), s_sc * rng.randf_range(0.92, 1.22)))
							alpine_rock_xforms[s_var].append(Transform3D(sm_xform, Vector3(sx_m, sy_m - 0.40 * s_sc, sz_m)))
							obstacles.append(ObstacleData.new(sx_m, sy_m, sz_m, 6.0 * s_sc, sy_m + 4.5 * s_sc))

					# Stage III Deep Glacial Bowls: nestle 1-2 broad wind-fluted blue glacier ice shelves beside the erratics!
					if is_s3 and best_concavity >= 0.65 and rng.randf() < 0.62:
						var ice_cnt: int = 2 if rng.randf() < 0.42 else 1
						for _ii in ice_cnt:
							var i_ang: float = up_ang + PI + rng.randf_range(-1.45, 1.45)
							var i_dist: float = rng.randf_range(9.5, 16.5) * h_sc
							var ix_b: float = mx + cos(i_ang) * i_dist
							var iz_b: float = mz + sin(i_ang) * i_dist
							var iy_b: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, ix_b, iz_b) if use_patch else vg.find_surface_y_at(ix_b, iz_b, my)
							var in_b: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, ix_b, iz_b) if use_patch else vg.eval_normal(ix_b, iy_b, iz_b)
							if absf(iy_b - my) < 6.5 and in_b.y >= 0.86:
								var iu_b: Vector3 = Vector3.UP.lerp(in_b, 0.84).normalized()
								var ir_b: Vector3 = iu_b.cross(Vector3.FORWARD).normalized()
								if ir_b.length_squared() < 0.01:
									ir_b = Vector3.RIGHT
								var if_b: Vector3 = ir_b.cross(iu_b).normalized()
								var i_sc: float = rng.randf_range(0.95, 1.55)
								var i_var: int = rng.randi_range(0, 1)
								var ixform := Basis(ir_b, iu_b, if_b).rotated(iu_b, rng.randf() * TAU).scaled(Vector3(i_sc * rng.randf_range(0.92, 1.25), i_sc * rng.randf_range(0.78, 1.12), i_sc * rng.randf_range(0.92, 1.25)))
								ice_spike_xforms[i_var].append(Transform3D(ixform, Vector3(ix_b, iy_b - 0.34 * i_sc, iz_b)))
								obstacles.append(ObstacleData.new(ix_b, iy_b, iz_b, 5.2 * i_sc, iy_b + 2.4 * i_sc))

					# Companions & sprawling talus fan (varied density: tight modest clusters vs big rocky basins!)
					var comp_cnt: int = rng.randi_range(1, 3) if is_s3 else rng.randi_range(2, 5)
					for _ci in comp_cnt:
						var c_ang: float = up_ang + rng.randf_range(-2.4, 2.4)
						var c_dist: float = rng.randf_range(8.0, 17.5) * h_sc
						var cx_b: float = mx + cos(c_ang) * c_dist
						var cz_b: float = mz + sin(c_ang) * c_dist
						var cy_b: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_b, cz_b) if use_patch else vg.find_surface_y_at(cx_b, cz_b, my)
						if absf(cy_b - my) > 7.5:
							continue
						var cn_b: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_b, cz_b) if use_patch else vg.eval_normal(cx_b, cy_b, cz_b)
						if cn_b.y < (0.85 if is_s3 else 0.82):
							continue
						var cu_b: Vector3 = Vector3.UP.lerp(cn_b, 0.78).normalized()
						var cr_b: Vector3 = cu_b.cross(Vector3.FORWARD).normalized()
						if cr_b.length_squared() < 0.01:
							cr_b = Vector3.RIGHT
						var cf_b: Vector3 = cr_b.cross(cu_b).normalized()
						var c_sc: float = h_sc * rng.randf_range(0.68, 1.32)
						var cb_xform := Basis(cr_b, cu_b, cf_b).rotated(cu_b, rng.randf() * TAU).scaled(Vector3(c_sc * rng.randf_range(0.90, 1.26), c_sc * rng.randf_range(0.68, 1.02), c_sc * rng.randf_range(0.90, 1.26)))
						alpine_rock_xforms[3].append(Transform3D(cb_xform, Vector3(cx_b, cy_b - 0.30 * c_sc, cz_b)))
						obstacles.append(ObstacleData.new(cx_b, cy_b, cz_b, 2.6 * c_sc, cy_b + 2.3 * c_sc))

					var tal_cnt: int = rng.randi_range(2, 4) if is_s3 else rng.randi_range(4, 8)
					for _ti in tal_cnt:
						var t_ang: float = rng.randf() * TAU
						var t_dist: float = rng.randf_range(6.5, 20.5) * h_sc
						var tx_b: float = mx + cos(t_ang) * t_dist
						var tz_b: float = mz + sin(t_ang) * t_dist
						var ty_b: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx_b, tz_b) if use_patch else vg.find_surface_y_at(tx_b, tz_b, my)
						if absf(ty_b - my) > 7.5:
							continue
						var tn_b: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx_b, tz_b) if use_patch else vg.eval_normal(tx_b, ty_b, tz_b)
						if tn_b.y < (0.85 if is_s3 else 0.82):
							continue
						var tu_b: Vector3 = Vector3.UP.lerp(tn_b, 0.86).normalized()
						var tr_b: Vector3 = tu_b.cross(Vector3.FORWARD).normalized()
						if tr_b.length_squared() < 0.01:
							tr_b = Vector3.RIGHT
						var tf_b: Vector3 = tr_b.cross(tu_b).normalized()
						var t_sc: float = h_sc * rng.randf_range(0.75, 1.38)
						var tb_xform := Basis(tr_b, tu_b, tf_b).rotated(tu_b, rng.randf() * TAU).scaled(Vector3(t_sc * rng.randf_range(0.92, 1.24), t_sc * rng.randf_range(0.68, 1.00), t_sc * rng.randf_range(0.92, 1.24)))
						alpine_rock_xforms[4].append(Transform3D(tb_xform, Vector3(tx_b, ty_b - 0.18 * t_sc, tz_b)))

				elif arch_type == 1:
					# ARCHETYPE 1: Broad Low-Profile Flat Bedrock Shelf / Stratified Table (22m-36m wide, low & sweeping!)
					var fl_sc: float = rng.randf_range(1.18, 1.82)
					base_anchor_sc = fl_sc
					var fp_r1: float = 7.4 * fl_sc
					var fy_min1: float = my
					for fp_off in [Vector2(fp_r1, 0.0), Vector2(-fp_r1, 0.0), Vector2(0.0, fp_r1), Vector2(0.0, -fp_r1)]:
						var f_y1: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mx + fp_off.x, mz + fp_off.y) if use_patch else vg.find_surface_y_at(mx + fp_off.x, mz + fp_off.y, my)
						fy_min1 = minf(fy_min1, f_y1)
					var fl_rot := Basis(right_hero, up_hero, fwd_hero).rotated(up_hero, rng.randf() * TAU)
					var fl_svec := Vector3(fl_sc * rng.randf_range(0.95, 1.25), fl_sc * rng.randf_range(0.76, 1.08), fl_sc * rng.randf_range(0.95, 1.25))
					alpine_rock_xforms[5].append(Transform3D(fl_rot.scaled(fl_svec), Vector3(mx, lerpf(my, fy_min1, 0.45) - 0.34 * fl_sc, mz)))
					obstacles.append(ObstacleData.new(mx, my, mz, 8.2 * fl_sc, my + 3.4 * fl_sc))

					# Flank with 1-3 asymmetric stones & 3-5 flat talus clusters (or a Stage III blue ice shelf!)
					if is_s3 and rng.randf() < 0.55:
						var i_ang1: float = rng.randf() * TAU
						var ix1: float = mx + cos(i_ang1) * (12.0 * fl_sc)
						var iz1: float = mz + sin(i_ang1) * (12.0 * fl_sc)
						var iy1: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, ix1, iz1) if use_patch else vg.find_surface_y_at(ix1, iz1, my)
						var in1: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, ix1, iz1) if use_patch else vg.eval_normal(ix1, iy1, iz1)
						if absf(iy1 - my) < 5.5 and in1.y >= 0.86:
							var iu1: Vector3 = Vector3.UP.lerp(in1, 0.85).normalized()
							var ir1: Vector3 = iu1.cross(Vector3.FORWARD).normalized()
							if ir1.length_squared() < 0.01:
								ir1 = Vector3.RIGHT
							var if1: Vector3 = ir1.cross(iu1).normalized()
							var isc1: float = rng.randf_range(1.0, 1.48)
							ice_spike_xforms[rng.randi_range(0, 1)].append(Transform3D(Basis(ir1, iu1, if1).rotated(iu1, rng.randf() * TAU).scaled(Vector3(isc1, isc1 * 0.9, isc1)), Vector3(ix1, iy1 - 0.30 * isc1, iz1)))
					var fc_cnt: int = rng.randi_range(1, 3)
					for _fci in fc_cnt:
						var fa: float = rng.randf() * TAU
						var fd: float = rng.randf_range(9.0, 16.0) * fl_sc
						var fcx: float = mx + cos(fa) * fd
						var fcz: float = mz + sin(fa) * fd
						var fcy: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, fcx, fcz) if use_patch else vg.find_surface_y_at(fcx, fcz, my)
						var fcn: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, fcx, fcz) if use_patch else vg.eval_normal(fcx, fcy, fcz)
						if absf(fcy - my) < 6.0 and fcn.y >= 0.84:
							var fcu: Vector3 = Vector3.UP.lerp(fcn, 0.82).normalized()
							var fcr: Vector3 = fcu.cross(Vector3.FORWARD).normalized()
							if fcr.length_squared() < 0.01:
								fcr = Vector3.RIGHT
							var fcf: Vector3 = fcr.cross(fcu).normalized()
							var fcs: float = fl_sc * rng.randf_range(0.75, 1.18)
							alpine_rock_xforms[3].append(Transform3D(Basis(fcr, fcu, fcf).rotated(fcu, rng.randf() * TAU).scaled(Vector3(fcs * 1.15, fcs * 0.72, fcs)), Vector3(fcx, fcy - 0.28 * fcs, fcz)))
					for _fti in rng.randi_range(3, 5):
						var ta1: float = rng.randf() * TAU
						var td1: float = rng.randf_range(7.5, 18.5) * fl_sc
						var tx1: float = mx + cos(ta1) * td1
						var tz1: float = mz + sin(ta1) * td1
						var ty1: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx1, tz1) if use_patch else vg.find_surface_y_at(tx1, tz1, my)
						var tn1: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx1, tz1) if use_patch else vg.eval_normal(tx1, ty1, tz1)
						if absf(ty1 - my) < 6.0 and tn1.y >= 0.84:
							var tu1: Vector3 = Vector3.UP.lerp(tn1, 0.88).normalized()
							var tr1: Vector3 = tu1.cross(Vector3.FORWARD).normalized()
							if tr1.length_squared() < 0.01:
								tr1 = Vector3.RIGHT
							var tf1: Vector3 = tr1.cross(tu1).normalized()
							var ts1: float = fl_sc * rng.randf_range(0.80, 1.28)
							alpine_rock_xforms[4].append(Transform3D(Basis(tr1, tu1, tf1).rotated(tu1, rng.randf() * TAU).scaled(Vector3(ts1, ts1 * 0.80, ts1)), Vector3(tx1, ty1 - 0.16 * ts1, tz1)))

				elif arch_type == 2:
					# ARCHETYPE 2: Solitary / Lone Monumental Glacial Erratic (quiet standalone rock on gentle bench/saddle!)
					var lone_var: int = 6 if rng.randf() < 0.65 else (1 if rng.randf() < 0.55 else 0)
					var l_sc: float = rng.randf_range(0.82, 1.65)
					base_anchor_sc = l_sc
					var fp_rl: float = 5.6 * l_sc
					var fy_minl: float = my
					for fp_off in [Vector2(fp_rl, 0.0), Vector2(-fp_rl, 0.0), Vector2(0.0, fp_rl), Vector2(0.0, -fp_rl)]:
						var f_yl: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mx + fp_off.x, mz + fp_off.y) if use_patch else vg.find_surface_y_at(mx + fp_off.x, mz + fp_off.y, my)
						fy_minl = minf(fy_minl, f_yl)
					var l_rot := Basis(right_hero, up_hero, fwd_hero).rotated(up_hero, rng.randf() * TAU)
					var l_svec := Vector3(l_sc * rng.randf_range(0.92, 1.24), l_sc * rng.randf_range(0.78, 1.08), l_sc * rng.randf_range(0.92, 1.24))
					alpine_rock_xforms[lone_var].append(Transform3D(l_rot.scaled(l_svec), Vector3(mx, lerpf(my, fy_minl, 0.45) - 0.32 * l_sc, mz)))
					obstacles.append(ObstacleData.new(mx, my, mz, 6.2 * l_sc, my + 5.2 * l_sc))
					# ~45% completely pure solitary stone; ~55% just 1 tiny frost-spall cluster hugging its foot!
					if rng.randf() < 0.55:
						var sa_l: float = rng.randf() * TAU
						var sx_l: float = mx + cos(sa_l) * (7.2 * l_sc)
						var sz_l: float = mz + sin(sa_l) * (7.2 * l_sc)
						var sy_l: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, sx_l, sz_l) if use_patch else vg.find_surface_y_at(sx_l, sz_l, my)
						var sn_l: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, sx_l, sz_l) if use_patch else vg.eval_normal(sx_l, sy_l, sz_l)
						if absf(sy_l - my) < 4.5 and sn_l.y >= 0.84:
							var su_l: Vector3 = Vector3.UP.lerp(sn_l, 0.85).normalized()
							var sr_l: Vector3 = su_l.cross(Vector3.FORWARD).normalized()
							if sr_l.length_squared() < 0.01:
								sr_l = Vector3.RIGHT
							var sf_l: Vector3 = sr_l.cross(su_l).normalized()
							var sp_sc: float = l_sc * rng.randf_range(0.65, 1.05)
							alpine_rock_xforms[4].append(Transform3D(Basis(sr_l, su_l, sf_l).rotated(su_l, rng.randf() * TAU).scaled(Vector3(sp_sc, sp_sc * 0.82, sp_sc)), Vector3(sx_l, sy_l - 0.16 * sp_sc, sz_l)))

				else:
					# ARCHETYPE 3: Concave Rock-Stream / Dry Alpine Talus Boulder Field (Stage II downhill-graded boulder river!)
					base_anchor_sc = 1.15
					var stream_dir := -uphill_dir.normalized()
					var perp_dir := Vector2(-stream_dir.y, stream_dir.x)
					var stream_cnt: int = rng.randi_range(8, 12)
					for rk_i in stream_cnt:
						var frac_d: float = float(rk_i) / float(maxi(1, stream_cnt - 1)) # 0 = uphill head, 1 = downhill fan
						var along_m: float = lerpf(-12.0, 18.0, frac_d) + rng.randf_range(-2.6, 2.6)
						var spread_w: float = lerpf(4.2, 13.5, frac_d)
						var across_m: float = rng.randf_range(-spread_w, spread_w)
						var rx_s: float = mx + stream_dir.x * along_m + perp_dir.x * across_m
						var rz_s: float = mz + stream_dir.y * along_m + perp_dir.y * across_m
						var ry_s: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, rx_s, rz_s) if use_patch else vg.find_surface_y_at(rx_s, rz_s, my)
						if absf(ry_s - my) > 8.5:
							continue
						var rn_s: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, rx_s, rz_s) if use_patch else vg.eval_normal(rx_s, ry_s, rz_s)
						if rn_s.y < 0.81:
							continue
						var ru_s: Vector3 = Vector3.UP.lerp(rn_s, 0.84).normalized()
						var rr_s: Vector3 = ru_s.cross(Vector3.FORWARD).normalized()
						if rr_s.length_squared() < 0.01:
							rr_s = Vector3.RIGHT
						var rf_s: Vector3 = rr_s.cross(ru_s).normalized()
						var is_head_block: bool = (frac_d < 0.42 and rng.randf() < 0.65)
						var r_var: int = 3 if is_head_block else 4
						var r_sc: float = lerpf(1.48, 0.82, frac_d) * rng.randf_range(0.84, 1.18)
						var r_xform := Basis(rr_s, ru_s, rf_s).rotated(ru_s, rng.randf() * TAU).scaled(Vector3(r_sc * rng.randf_range(0.90, 1.24), r_sc * rng.randf_range(0.68, 0.98), r_sc * rng.randf_range(0.90, 1.24)))
						alpine_rock_xforms[r_var].append(Transform3D(r_xform, Vector3(rx_s, ry_s - (0.28 if is_head_block else 0.16) * r_sc, rz_s)))
						if is_head_block:
							obstacles.append(ObstacleData.new(rx_s, ry_s, rz_s, 2.5 * r_sc, ry_s + 2.2 * r_sc))

				# === SHELTERED LIVING MOUNTAIN DETAILS (Stage II valleys ONLY, strictly anchored to boulder micro-habitats!) ===
				if not is_s3:
					# 1) Wind-Twisted Bleached Alpine Timber Snags (lower Stage II 200m..760m, tucked in boulder wind-shadows!)
					if my < b.II + 580.0 and rng.randf() < 0.44:
						var sn_cnt: int = 2 if (my < b.II + 360.0 and rng.randf() < 0.38) else 1
						for _sni in sn_cnt:
							# Prevailing alpine wind blows toward (-0.72, 0.69): nestle snags in sheltered downwind/flank side
							var sn_ang: float = atan2(0.69, -0.72) + rng.randf_range(-1.35, 1.35)
							var sn_dist: float = rng.randf_range(7.2, 13.5) * clampf(base_anchor_sc, 0.85, 1.55)
							var snx: float = mx + cos(sn_ang) * sn_dist
							var snz: float = mz + sin(sn_ang) * sn_dist
							var sny: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, snx, snz) if use_patch else vg.find_surface_y_at(snx, snz, my)
							var snn: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, snx, snz) if use_patch else vg.eval_normal(snx, sny, snz)
							if absf(sny - my) < 5.5 and snn.y >= 0.83:
								var sn_sc: float = rng.randf_range(0.95, 1.55)
								var sn_yaw: float = atan2(-0.69, -0.72) + rng.randf_range(-0.55, 0.55)
								var sn_b := Basis.from_euler(Vector3(rng.randf_range(-0.08, 0.08), sn_yaw, rng.randf_range(-0.08, 0.08))).scaled(Vector3(sn_sc, sn_sc * rng.randf_range(0.88, 1.18), sn_sc))
								extra_prop_xforms[12 if rng.randf() < 0.52 else 13].append(Transform3D(sn_b, Vector3(snx, sny - 0.18 * sn_sc, snz)))
								obstacles.append(ObstacleData.new(snx, sny, snz, 0.55 * sn_sc, sny + 2.6 * sn_sc))

					# 2) Sheltered Golden-Olive Alpine Cushion-Tussock Grass Pockets (clustered tightly right around boulder crevices!)
					if my < b.II + 680.0 and rng.randf() < 0.78:
						var tuss_cnt: int = rng.randi_range(10, 18)
						for _tui in tuss_cnt:
							var ta_g: float = rng.randf() * TAU
							var td_g: float = rng.randf_range(3.2, 9.8) * clampf(base_anchor_sc, 0.85, 1.38)
							var tgx: float = mx + cos(ta_g) * td_g
							var tgz: float = mz + sin(ta_g) * td_g
							var tgy: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tgx, tgz) if use_patch else vg.find_surface_y_at(tgx, tgz, my)
							var tgn: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tgx, tgz) if use_patch else vg.eval_normal(tgx, tgy, tgz)
							if absf(tgy - my) < 5.0 and tgn.y >= 0.82:
								var tgr: Vector3 = tgn.cross(Vector3.FORWARD).normalized()
								if tgr.length_squared() < 0.01:
									tgr = Vector3.RIGHT
								var tgf: Vector3 = tgr.cross(tgn).normalized()
								var tg_sc: float = rng.randf_range(1.0, 1.65)
								var tg_h: float = rng.randf_range(0.78, 1.30)
								var tg_b := Basis(tgr, tgn, tgf).rotated(tgn, rng.randf() * TAU).scaled(Vector3(tg_sc, tg_sc * tg_h, tg_sc))
								tussock_xforms.append(Transform3D(tg_b, Vector3(tgx, tgy - 0.08, tgz)))

					# 3) Rare Terrain-Matched Alpine Pass Cairn (stacked flat mountain stones matching local granite 1:1!)
					if m_norm.y >= 0.87 and rng.randf() < 0.22:
						var ca_ang: float = up_ang + PI + rng.randf_range(-0.9, 0.9)
						var cax: float = mx + cos(ca_ang) * (10.5 * clampf(base_anchor_sc, 0.9, 1.4))
						var caz: float = mz + sin(ca_ang) * (10.5 * clampf(base_anchor_sc, 0.9, 1.4))
						var cay: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cax, caz) if use_patch else vg.find_surface_y_at(cax, caz, my)
						var can: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cax, caz) if use_patch else vg.eval_normal(cax, cay, caz)
						if absf(cay - my) < 4.0 and can.y >= 0.87:
							var ca_sc: float = rng.randf_range(1.15, 1.55)
							alpine_rock_xforms[9].append(Transform3D(Basis.from_euler(Vector3(0.0, rng.randf() * TAU, 0.0)).scaled(Vector3(ca_sc, ca_sc, ca_sc)), Vector3(cax, cay - 0.14 * ca_sc, caz)))

	# (B) Odd checkerboard cells (odd, odd): THICK SLOPE-EMBEDDED MOUNTAINSIDE BEDROCK OUTCROPS!
	#     Engineered specifically to emerge horizontally OUT of 30-46 deg mountain flanks (ny = 0.68..0.84):
	#     sloped rear tail (-Z local) drives deep INTO the rising hillside while the thick blocky granite prow
	#     (+Z local, -6.5m root) plunges solidly into the downhill slope — ZERO floating, 100% real alpine bedrock!
	if y_max_est >= b.II + 55.0 and y_min_est < b.IV - 55.0 and (chunk_x & 1) == 1 and (chunk_z & 1) == 1:
		var best_sl_err: float = 999.0
		var sx_o: float = 0.0
		var sy_o: float = -INF
		var sz_o: float = 0.0
		var sn_o := Vector3.UP
		var found_slope: bool = false
		for _scand in 14:
			var cx_s: float = x_start + rng.randf_range(18.0, chunk_w - 18.0)
			var cz_s: float = z_start + rng.randf_range(18.0, chunk_d - 18.0)
			var cy_s: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_s, cz_s) if use_patch else vg.find_surface_y_at(cx_s, cz_s)
			if cy_s < b.II + 68.0 or cy_s >= b.IV - 65.0:
				continue
			var n_s: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_s, cz_s) if use_patch else vg.eval_normal(cx_s, cy_s, cz_s)
			if n_s.y < 0.70 or n_s.y > 0.82:
				continue
			# Verify clean continuous mid-mountainside flank (NEVER a convex ridge crest!)
			var dh_xz := Vector2(n_s.x, n_s.z)
			if dh_xz.length_squared() < 0.05:
				continue
			dh_xz = dh_xz.normalized()
			var y_up: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_s - dh_xz.x * 11.0, cz_s - dh_xz.y * 11.0) if use_patch else vg.find_surface_y_at(cx_s - dh_xz.x * 11.0, cz_s - dh_xz.y * 11.0, cy_s)
			var y_dn: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_s + dh_xz.x * 11.0, cz_s + dh_xz.y * 11.0) if use_patch else vg.find_surface_y_at(cx_s + dh_xz.x * 11.0, cz_s + dh_xz.y * 11.0, cy_s)
			if (y_up - cy_s) < 4.5 or (cy_s - y_dn) < 4.0:
				continue
			var sl_err: float = absf(n_s.y - 0.76)
			if sl_err < best_sl_err:
				best_sl_err = sl_err
				sx_o = cx_s
				sy_o = cy_s
				sz_o = cz_s
				sn_o = n_s
				found_slope = true

		if found_slope:
			var sl_zone: float = _shader_noise2d(sx_o * 0.0056 - 4.7, sz_o * 0.0056 + 6.2)
			var sl_is_s3: bool = (sy_o >= b.III - 25.0)
			if sl_zone >= (0.54 if sl_is_s3 else 0.38):
				# Align local +Z (thick downhill cliff brow with -7.2m root) straight DOWNHILL along (sn_o.x, 0, sn_o.z)!
				# Local -Z (sloped uphill tail) drives deep BACK INTO the rising mountainside!
				var fwd_s := Vector3(sn_o.x, 0.0, sn_o.z).normalized()
				var up_s: Vector3 = Vector3.UP.lerp(sn_o, 0.28).normalized()
				var right_s: Vector3 = up_s.cross(fwd_s).normalized()
				fwd_s = right_s.cross(up_s).normalized()
				var sl_var: int = 7 if rng.randf() < 0.52 else 8
				var sl_sc: float = rng.randf_range(1.12, 1.62)
				var sl_rot := Basis(right_s, up_s, fwd_s).rotated(up_s, rng.randf_range(-0.18, 0.18))
				# Thick, chunky, broad horizontal bedrock stratum emerging boldly out of the mountain flank!
				var sl_svec := Vector3(sl_sc * rng.randf_range(1.12, 1.40), sl_sc * rng.randf_range(0.92, 1.18), sl_sc * rng.randf_range(1.00, 1.24))
				var sl_pos := Vector3(sx_o, sy_o, sz_o) - sn_o * (0.85 * sl_sc) - Vector3(0.0, 0.30 * sl_sc, 0.0)
				alpine_rock_xforms[sl_var].append(Transform3D(sl_rot.scaled(sl_svec), sl_pos))
				obstacles.append(ObstacleData.new(sx_o, sy_o, sz_o, 7.2 * sl_sc, sy_o + 4.8 * sl_sc))

				# ~52% chance: add a secondary overlapping bedrock shoulder stepping along the contour line!
				if rng.randf() < 0.52:
					var c_side: float = -1.0 if rng.randf() < 0.5 else 1.0
					var fx_s: float = sx_o + right_s.x * (c_side * rng.randf_range(8.5, 13.0) * sl_sc)
					var fz_s: float = sz_o + right_s.z * (c_side * rng.randf_range(8.5, 13.0) * sl_sc)
					var fy_s: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, fx_s, fz_s) if use_patch else vg.find_surface_y_at(fx_s, fz_s, sy_o)
					var fn_s: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, fx_s, fz_s) if use_patch else vg.eval_normal(fx_s, fy_s, fz_s)
					if absf(fy_s - sy_o) < 6.5 and fn_s.y >= 0.68 and fn_s.y <= 0.84:
						var ff_s := Vector3(fn_s.x, 0.0, fn_s.z).normalized()
						var fu_s: Vector3 = Vector3.UP.lerp(fn_s, 0.28).normalized()
						var fr_s: Vector3 = fu_s.cross(ff_s).normalized()
						ff_s = fr_s.cross(fu_s).normalized()
						var f_sc: float = sl_sc * rng.randf_range(0.65, 0.88)
						var f_var: int = 8 if sl_var == 7 else 7
						var f_pos := Vector3(fx_s, fy_s, fz_s) - fn_s * (0.75 * f_sc) - Vector3(0.0, 0.25 * f_sc, 0.0)
						alpine_rock_xforms[f_var].append(Transform3D(Basis(fr_s, fu_s, ff_s).rotated(fu_s, rng.randf_range(-0.20, 0.20)).scaled(Vector3(f_sc * 1.20, f_sc * 0.96, f_sc * 1.05)), f_pos))

	# === RESTRAINED GROUNDED LANDMARKS (extra_prop_xforms[0..11]) ===
	# Stage I: Stumps (0) & sparse Trail Signposts (1)
	if y_max_est >= -28.0 and y_min_est < b.II + 24.0:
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

		if rng.randf() < 0.24:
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
		"tussock_count": tussock_xforms.size(),
		"tussock_buf": pack_xforms_buffer(tussock_xforms),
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
