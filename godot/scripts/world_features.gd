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
static func stage1_treeline_limit(wx: float, wz: float, stage2_y: float, stage3_y: float = 1600.0) -> float:
	var s2_span: float = maxf(200.0, stage3_y - stage2_y)
	var ux: float = wx + sin(wz * 0.00105 + 1.1) * 380.0 + cos(wx * 0.00085 - 0.7) * 190.0
	var uz: float = wz + cos(wx * 0.00100 - 0.6) * 260.0 + sin(wz * 0.00095 + 1.4) * 140.0
	var w1: float = sin(ux * 0.0022 + uz * 0.0007 + 0.6) * 0.5 + 0.5
	var w2: float = cos(ux * 0.0044 - uz * 0.0018 + 2.0) * 0.5 + 0.5
	var w3: float = sin(ux * 0.0088 + uz * 0.0042 - 1.3) * 0.5 + 0.5
	var blend: float = w1 * 0.56 + w2 * 0.30 + w3 * 0.14
	var wave_t: float = AscentMath.smoothstep_val(0.14, 0.86, blend)
	return stage2_y + lerpf(s2_span * 0.22, s2_span * 0.52, wave_t)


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
	# Deterministic 2x2 macro-cell sub-cell jitter to break checkerboard rock grid regularity
	var macro_x: int = chunk_x >> 1
	var macro_z: int = chunk_z >> 1
	var macro_h: int = absi(hash(Vector2i(macro_x * 92821 + 17, macro_z * 68917 + 31)))
	var pick_a: int = macro_h & 3
	var pick_b: int = (pick_a + 1 + ((macro_h >> 2) % 3)) & 3
	var local_sub: int = (chunk_x & 1) | ((chunk_z & 1) << 1)
	var is_block_a_cell: bool = (local_sub == pick_a)
	var is_block_b_cell: bool = (local_sub == pick_b)

	if use_patch:
		var is_macro_rock_cell: bool = (not far_trees_only) and y_max_est >= b.II + 35.0 and y_min_est < b.IV - 45.0 and (is_block_a_cell or is_block_b_cell)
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
	var alpine_rock_xforms: Array[Array] = [[], [], [], [], [], [], [], [], [], [], [], [], [], [], [], [], [], [], [], [], [], []]
	var ice_spike_xforms: Array[Array] = [[], []]
	var extra_prop_xforms: Array[Array] = [[], [], [], [], [], [], [], [], [], [], [], [], [], []]
	var flag_pole_xforms: Array[Transform3D] = []
	var flag_cloth_xforms: Array[Transform3D] = []
	var ruin_xforms: Array[Transform3D] = []
	var fissure_verts := PackedVector3Array()
	var fissure_norms := PackedVector3Array()
	var fissure_uvs := PackedVector2Array()

	var s2_ext_max: float = maxf(200.0, b.III - b.II) * 0.55 + 60.0
	var forest_ceil_y: float = b.II + s2_ext_max

	# Stage I Cold Alpine Conifer Forest (1:1 synced with voxel_terrain.gdshader treeline; sweeps smoothly up to ~50% of Stage II!)
	if y_max_est >= -80.0 and y_min_est < forest_ceil_y + 40.0:
		for _i in 28:
			var tx: float = x_start + rng.randf() * chunk_w
			var tz: float = z_start + rng.randf() * chunk_d
			var ty: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx, tz) if use_patch else vg.find_surface_y_at(tx, tz)
			if ty < -80.0 or ty > forest_ceil_y:
				continue
			if eval_stage1_trail_weight(tx, ty, tz, b.II) > 0.10:
				continue
			var t_norm: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx, tz) if use_patch else vg.eval_normal(tx, ty, tz)
			var s2_ext_t: float = AscentMath.smoothstep_val(b.II - 16.0, b.II + 90.0, ty)
			var min_tree_ny: float = lerpf(0.74, 0.81, s2_ext_t)
			if t_norm.y < min_tree_ny:
				continue
			var tl_limit: float = stage1_treeline_limit(tx, tz, b.II, b.III)
			var eff_y: float = ty - (t_norm.y - 0.80) * 34.0 + maxf(0.0, 0.84 - t_norm.y) * 180.0 * s2_ext_t
			var above_tl: float = eff_y - tl_limit
			if above_tl > -10.0:
				continue
			var tree_prob: float = 1.0 - AscentMath.smoothstep_val(-55.0 if ty > b.II else -34.0, -10.0, above_tl)
			if ty < b.II - 58.0:
				tree_prob = 1.0
			elif ty > b.II:
				var s2_alt_t: float = clampf((ty - b.II) / maxf(1.0, forest_ceil_y - b.II), 0.0, 1.0)
				var grove_n: float = _shader_noise2d(tx * 0.011 + 2.3, tz * 0.011 - 4.7)
				tree_prob *= lerpf(0.96, 0.68, s2_alt_t) * lerpf(0.82, 1.22, grove_n)
			if rng.randf() > tree_prob:
				continue
			if sqrt(tx * tx + (tz - spawn_z) * (tz - spawn_z)) < 16.0:
				continue

			# Near the winding treeline edge (or anywhere inside the Stage II extension), verify a generous ±8.0m greenery cushion
			# so NO isolated tree ever spawns inside a bare grey stone pocket or cliff rim!
			if above_tl > -38.0 or ty > b.II:
				var stone_pocket: bool = false
				var min_ring_ny: float = lerpf(0.62, 0.74, s2_ext_t)
				for ring_off in [Vector2(8.0, 0.0), Vector2(-8.0, 0.0), Vector2(0.0, 8.0), Vector2(0.0, -8.0)]:
					var rx_c: float = tx + ring_off.x
					var rz_c: float = tz + ring_off.y
					var ry_c: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, rx_c, rz_c) if use_patch else vg.find_surface_y_at(rx_c, rz_c, ty)
					var rn_c: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, rx_c, rz_c) if use_patch else vg.eval_normal(rx_c, ry_c, rz_c)
					var r_ext_t: float = AscentMath.smoothstep_val(b.II - 16.0, b.II + 90.0, ry_c)
					var r_above: float = (ry_c - (rn_c.y - 0.80) * 34.0 + maxf(0.0, 0.84 - rn_c.y) * 180.0 * r_ext_t) - stage1_treeline_limit(rx_c, rz_c, b.II, b.III)
					if rn_c.y < min_ring_ny or r_above > -2.0:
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
	if y_max_est >= -30.0 and y_min_est < forest_ceil_y + 40.0:
		for _gi in 960:
			var gx: float = x_start + rng.randf() * chunk_w
			var gz: float = z_start + rng.randf() * chunk_d
			var gy: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, gx, gz) if use_patch else vg.find_surface_y_at(gx, gz)
			if gy < -28.0 or gy > forest_ceil_y:
				continue
			var trail_w: float = eval_stage1_trail_weight(gx, gy, gz, b.II)
			if trail_w > 0.26:
				continue
			if sqrt(gx * gx + (gz - spawn_z) * (gz - spawn_z)) < 1.8:
				continue

			var slope_up: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, gx, gz) if use_patch else vg.eval_normal(gx, gy, gz, 0.55)
			var g_ext_t: float = AscentMath.smoothstep_val(b.II - 16.0, b.II + 90.0, gy)
			if slope_up.y < lerpf(0.72, 0.80, g_ext_t):
				continue
			var g_tl: float = stage1_treeline_limit(gx, gz, b.II, b.III)
			var g_above: float = (gy - (slope_up.y - 0.80) * 34.0 + maxf(0.0, 0.84 - slope_up.y) * 180.0 * g_ext_t) - g_tl
			if g_above > -2.0:
				continue
			var grass_prob: float = 1.0 - AscentMath.smoothstep_val(-24.0, -2.0, g_above)
			if gy < b.II - 58.0:
				grass_prob = maxf(grass_prob, 0.94)
			grass_prob *= lerpf(1.0, 0.72, g_ext_t)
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
			if ly < -20.0 or ly > b.II + 24.0 or ly > stage1_treeline_limit(lx, lz, b.II, b.III) - 6.0 or eval_stage1_trail_weight(lx, ly, lz, b.II) > 0.16:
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

	# === STAGES II-III HILL-HUGGING GEOLOGICAL FORMATIONS & SHELTERED ALPINE LIFE ===
	# ZERO rocks perched loosely on steep slopes, ZERO 3D rock props in Stage IV (pure moonlit peaks!).
	# (A) Even checkerboard cells (even, even): Strongly prefers the TOE/FOOT of rising hills & mountainsides
	#     with 4 irregular, asymmetric, directional layouts so boulders spill organically away from hills.
	#     Open flat surfaces stay mostly clean (rare solitary rock or rock+spall pair only — NEVER big stamped islands).
	if y_max_est >= b.II + 35.0 and y_min_est < b.IV - 45.0 and is_block_a_cell:
		var best_hf_score: float = -999.0
		var hf_x: float = 0.0
		var hf_y: float = -INF
		var hf_z: float = 0.0
		var hf_norm := Vector3.UP
		var hf_uphill_dir := Vector2(0.0, -1.0)
		var hf_concavity: float = 0.0
		var found_hillfoot: bool = false

		var best_fl_score: float = -999.0
		var fl_x: float = 0.0
		var fl_y: float = -INF
		var fl_z: float = 0.0
		var fl_norm := Vector3.UP
		var fl_uphill_dir := Vector2(0.0, -1.0)
		var fl_concavity: float = 0.0
		var found_flat: bool = false

		var ring_dirs: Array[Vector2] = [
			Vector2(1.0, 0.0), Vector2(0.7071, 0.7071), Vector2(0.0, 1.0), Vector2(-0.7071, 0.7071),
			Vector2(-1.0, 0.0), Vector2(-0.7071, -0.7071), Vector2(0.0, -1.0), Vector2(0.7071, -0.7071),
		]
		for _cand in 22:
			var cx_t: float = x_start + rng.randf_range(16.0, chunk_w - 16.0)
			var cz_t: float = z_start + rng.randf_range(16.0, chunk_d - 16.0)
			var cy_t: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_t, cz_t) if use_patch else vg.find_surface_y_at(cx_t, cz_t)
			if cy_t < b.II + 48.0 or cy_t >= b.IV - 55.0:
				continue
			var n_t: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_t, cz_t) if use_patch else vg.eval_normal(cx_t, cy_t, cz_t)
			var is_s3_t: bool = (cy_t >= b.III - 25.0)
			var min_ny: float = 0.83 if is_s3_t else 0.80
			if n_t.y < min_ny:
				continue

			# Evaluate close 14m ring and mid 26m ring from patch_h (both strictly within pad_m=28m)
			var max_ry14: float = -1e9
			var best_up14 := Vector2(0.0, -1.0)
			var sum_ry26: float = 0.0
			var max_ry26: float = -1e9
			var min_ry26: float = 1e9
			var best_up26 := Vector2(0.0, -1.0)
			for rdir in ring_dirs:
				var rx14: float = cx_t + rdir.x * 14.0
				var rz14: float = cz_t + rdir.y * 14.0
				var ry14: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, rx14, rz14) if use_patch else vg.find_surface_y_at(rx14, rz14, cy_t)
				if ry14 > max_ry14:
					max_ry14 = ry14
					best_up14 = rdir
				var rx26: float = cx_t + rdir.x * 26.0
				var rz26: float = cz_t + rdir.y * 26.0
				var ry26: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, rx26, rz26) if use_patch else vg.find_surface_y_at(rx26, rz26, cy_t)
				sum_ry26 += ry26
				if ry26 > max_ry26:
					max_ry26 = ry26
					best_up26 = rdir
				if ry26 < min_ry26:
					min_ry26 = ry26

			var uphill_rise_14: float = max_ry14 - cy_t
			var uphill_rise_26: float = max_ry26 - cy_t
			var downhill_drop_26: float = cy_t - min_ry26
			var concavity_26: float = (sum_ry26 * 0.125) - cy_t
			var best_up: Vector2 = (best_up14 * 0.65 + best_up26 * 0.35)
			if best_up.length_squared() < 0.01:
				best_up = best_up26
			else:
				best_up = best_up.normalized()

			# Reject convex hilltops & ridge crests
			if downhill_drop_26 > uphill_rise_26 * 0.90:
				continue

			var hx_s: float = cx_t + best_up.x * 14.0
			var hz_s: float = cz_t + best_up.y * 14.0
			var hy_s: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, hx_s, hz_s) if use_patch else vg.find_surface_y_at(hx_s, hz_s, cy_t)
			var hill_steep_ny: float = (_sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, hx_s, hz_s) if use_patch else vg.eval_normal(hx_s, hy_s, hz_s)).y

			var req_rise14: float = 4.8 if is_s3_t else 3.6
			var req_rise26: float = 11.0 if is_s3_t else 8.0
			var req_hill_ny: float = 0.80 if is_s3_t else 0.82
			if uphill_rise_14 >= req_rise14 and uphill_rise_26 >= req_rise26 and hill_steep_ny <= req_hill_ny:
				var hf_score: float = uphill_rise_14 * 1.6 + minf(uphill_rise_26, 26.0) * 0.65 + (0.86 - hill_steep_ny) * 14.0 + clampf(concavity_26, -1.0, 5.0) * 0.85
				if hf_score > best_hf_score:
					best_hf_score = hf_score
					hf_x = cx_t
					hf_y = cy_t
					hf_z = cz_t
					hf_norm = n_t
					hf_uphill_dir = best_up
					hf_concavity = concavity_26
					found_hillfoot = true
			elif n_t.y >= 0.88 and concavity_26 >= -0.25:
				var fl_score: float = concavity_26 * 1.5 + uphill_rise_26 * 0.35 + n_t.y * 2.0
				if fl_score > best_fl_score:
					best_fl_score = fl_score
					fl_x = cx_t
					fl_y = cy_t
					fl_z = cz_t
					fl_norm = n_t
					fl_uphill_dir = best_up
					fl_concavity = concavity_26
					found_flat = true

		var use_site: bool = false
		var site_is_hillfoot: bool = false
		var mx: float = 0.0
		var my: float = -INF
		var mz: float = 0.0
		var m_norm := Vector3.UP
		var uphill_dir := Vector2(0.0, -1.0)
		var best_concavity: float = 0.0
		if found_hillfoot:
			mx = hf_x
			my = hf_y
			mz = hf_z
			m_norm = hf_norm
			uphill_dir = hf_uphill_dir
			best_concavity = hf_concavity
			var is_s3_hf: bool = (my >= b.III - 25.0)
			var rz_hf: float = _shader_noise2d(mx * 0.0052 + 3.1, mz * 0.0052 - 2.4)
			if rz_hf >= (0.46 if is_s3_hf else 0.24):
				use_site = true
				site_is_hillfoot = true
		elif found_flat:
			mx = fl_x
			my = fl_y
			mz = fl_z
			m_norm = fl_norm
			uphill_dir = fl_uphill_dir
			best_concavity = fl_concavity
			var is_s3_fl: bool = (my >= b.III - 25.0)
			var rz_fl: float = _shader_noise2d(mx * 0.0052 + 3.1, mz * 0.0052 - 2.4)
			if rz_fl >= 0.50 and rng.randf() < (0.16 if is_s3_fl else 0.20):
				use_site = true
				site_is_hillfoot = false

		if use_site:
			var is_s3: bool = (my >= b.III - 25.0)
			var away_dir: Vector2 = -uphill_dir.normalized()
			var contour_dir := Vector2(-uphill_dir.y, uphill_dir.x).normalized()
			var side_bias: float = -1.0 if rng.randf() < 0.5 else 1.0
			var up_ang: float = atan2(uphill_dir.y, uphill_dir.x)
			var min_scatter_ny: float = 0.83 if is_s3 else 0.80
			var crease_min_ny: float = 0.85 if is_s3 else 0.83

			# 1) Slide hill-foot anchor snugly to the transition crease (never climbs up steep wall!)
			if site_is_hillfoot:
				var best_cx: float = mx
				var best_cy: float = my
				var best_cz: float = mz
				var best_cn: Vector3 = m_norm
				for slide_d in [2.5, 4.5]:
					var sx_t: float = mx + uphill_dir.x * slide_d
					var sz_t: float = mz + uphill_dir.y * slide_d
					var sy_t: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, sx_t, sz_t) if use_patch else vg.find_surface_y_at(sx_t, sz_t, my)
					var sn_t: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, sx_t, sz_t) if use_patch else vg.eval_normal(sx_t, sy_t, sz_t)
					if sn_t.y >= crease_min_ny and absf(sy_t - my) <= 3.8:
						best_cx = sx_t
						best_cy = sy_t
						best_cz = sz_t
						best_cn = sn_t
				mx = best_cx
				my = best_cy
				mz = best_cz
				m_norm = best_cn

			# 2) Measure actual available gentle ground space from patch_h (left/right along contour, out away from hill)
			var space_left: float = 0.0
			for d_step in [6.0, 12.0, 18.0, 24.0]:
				var px_l: float = mx - contour_dir.x * d_step
				var pz_l: float = mz - contour_dir.y * d_step
				var py_l: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, px_l, pz_l) if use_patch else vg.find_surface_y_at(px_l, pz_l, my)
				var pn_l: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, px_l, pz_l) if use_patch else vg.eval_normal(px_l, py_l, pz_l)
				if pn_l.y < min_scatter_ny or absf(py_l - my) > 6.0:
					break
				space_left = d_step

			var space_right: float = 0.0
			for d_step in [6.0, 12.0, 18.0, 24.0]:
				var px_r: float = mx + contour_dir.x * d_step
				var pz_r: float = mz + contour_dir.y * d_step
				var py_r: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, px_r, pz_r) if use_patch else vg.find_surface_y_at(px_r, pz_r, my)
				var pn_r: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, px_r, pz_r) if use_patch else vg.eval_normal(px_r, py_r, pz_r)
				if pn_r.y < min_scatter_ny or absf(py_r - my) > 6.0:
					break
				space_right = d_step

			var space_out: float = 0.0
			for d_step in [5.0, 10.0, 15.0, 20.0]:
				var px_o: float = mx + away_dir.x * d_step
				var pz_o: float = mz + away_dir.y * d_step
				var py_o: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, px_o, pz_o) if use_patch else vg.find_surface_y_at(px_o, pz_o, my)
				var pn_o: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, px_o, pz_o) if use_patch else vg.eval_normal(px_o, py_o, pz_o)
				if pn_o.y < min_scatter_ny or absf(py_o - my) > 6.0:
					break
				space_out = d_step

			var usable_span: float = space_left + space_right
			var usable_depth: float = space_out

			var up_hero: Vector3 = Vector3.UP.lerp(m_norm, 0.78).normalized()
			var cross_slope := Vector3(contour_dir.x, 0.0, contour_dir.y)
			var fwd_hero: Vector3 = cross_slope.cross(up_hero).normalized()
			if fwd_hero.length_squared() < 0.01:
				fwd_hero = Vector3.FORWARD
			var right_hero: Vector3 = up_hero.cross(fwd_hero).normalized()
			var base_anchor_sc: float = 0.90
			var placed_hero_ok: bool = false

			if not site_is_hillfoot:
				# CLEAN RARE FLAT-BENCH FALLBACK: wide flats outside extended green forest ONLY, ONE clean broad square-wide slab
				var b_ext_t: float = AscentMath.smoothstep_val(b.II - 16.0, b.II + 90.0, my)
				var above_tl_b: float = (my - (m_norm.y - 0.80) * 34.0 + maxf(0.0, 0.84 - m_norm.y) * 180.0 * b_ext_t) - stage1_treeline_limit(mx, mz, b.II, b.III)
				var rz_fl_check: float = _shader_noise2d(mx * 0.0052 + 3.1, mz * 0.0052 - 2.4)
				if above_tl_b > -14.0 and usable_depth >= 12.0 and usable_span >= 18.0 and rz_fl_check >= 0.54 and rng.randf() < (0.45 if is_s3 else 0.72):
					var fl_pool: Array[int] = [13, 14, 15, 16, 19, 21, 10, 5]
					var fl_var: int = fl_pool[rng.randi_range(0, fl_pool.size() - 1)] if rng.randf() < 0.90 else 2
					var fl_sc: float = rng.randf_range(0.76, 1.14)
					# Perimeter ground-fit guard
					var fp_rf: float = 5.5 * fl_sc
					var fy_minf: float = my
					var fy_maxf: float = my
					var steep_fp_f: int = 0
					for fp_off in [Vector2(fp_rf, 0.0), Vector2(-fp_rf, 0.0), Vector2(0.0, fp_rf), Vector2(0.0, -fp_rf)]:
						var f_yf: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mx + fp_off.x, mz + fp_off.y) if use_patch else vg.find_surface_y_at(mx + fp_off.x, mz + fp_off.y, my)
						var f_nf: float = (_sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mx + fp_off.x, mz + fp_off.y) if use_patch else vg.eval_normal(mx + fp_off.x, f_yf, mz + fp_off.y)).y
						fy_minf = minf(fy_minf, f_yf)
						fy_maxf = maxf(fy_maxf, f_yf)
						if f_nf < 0.76:
							steep_fp_f += 1
					if (fy_maxf - fy_minf) > 8.2 * fl_sc or steep_fp_f > 2:
						fl_sc *= 0.72
						fp_rf = 5.5 * fl_sc
						fy_minf = my
						fy_maxf = my
						steep_fp_f = 0
						for fp_off in [Vector2(fp_rf, 0.0), Vector2(-fp_rf, 0.0), Vector2(0.0, fp_rf), Vector2(0.0, -fp_rf)]:
							var f_yf2: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mx + fp_off.x, mz + fp_off.y) if use_patch else vg.find_surface_y_at(mx + fp_off.x, mz + fp_off.y, my)
							var f_nf2: float = (_sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mx + fp_off.x, mz + fp_off.y) if use_patch else vg.eval_normal(mx + fp_off.x, f_yf2, mz + fp_off.y)).y
							fy_minf = minf(fy_minf, f_yf2)
							fy_maxf = maxf(fy_maxf, f_yf2)
							if f_nf2 < 0.76:
								steep_fp_f += 1
					if (fy_maxf - fy_minf) <= 8.2 * fl_sc and steep_fp_f <= 2:
						var lf_rot := Basis(right_hero, up_hero, fwd_hero).rotated(up_hero, rng.randf() * TAU)
						var lf_svec := Vector3(fl_sc * rng.randf_range(0.94, 1.22), fl_sc * rng.randf_range(0.76, 1.02), fl_sc * rng.randf_range(0.94, 1.22))
						alpine_rock_xforms[fl_var].append(Transform3D(lf_rot.scaled(lf_svec), Vector3(mx, lerpf(my, fy_minf, 0.45) - 0.32 * fl_sc, mz)))
						obstacles.append(ObstacleData.new(mx, my, mz, 6.2 * fl_sc, my + 4.2 * fl_sc))
						base_anchor_sc = fl_sc
						placed_hero_ok = true
			else:
				# 3) Size & rock-count directly scaled from measured available space! Heavily favors wide & square-wide slabs (~88%)!
				var space_tier: int = 2 # 0 = tight saddle, 1 = medium shelf, 2 = wide open foot
				if usable_span < 10.0 or usable_depth < 5.0:
					space_tier = 0
				elif usable_span < 22.0 or usable_depth < 10.0:
					space_tier = 1

				var h_var: int = 13
				var h_sc: float = 1.0
				if space_tier == 0:
					# Tight narrow saddle: compact single square-wide block (zero oversized sprawl!)
					if rng.randf() < 0.60:
						h_var = 17
						h_sc = rng.randf_range(0.88, 1.25)
					else:
						var tight_pool: Array[int] = [13, 21, 5]
						h_var = tight_pool[rng.randi_range(0, tight_pool.size() - 1)]
						h_sc = rng.randf_range(0.52, 0.72)
				elif space_tier == 1:
					if rng.randf() < 0.88:
						var mid_pool: Array[int] = [13, 14, 15, 16, 19, 21, 10, 5, 17]
						h_var = mid_pool[rng.randi_range(0, mid_pool.size() - 1)]
						h_sc = rng.randf_range(1.05, 1.40) if h_var == 17 else rng.randf_range(0.78, 1.16)
					else:
						h_var = 1 if rng.randf() < 0.50 else 2
						h_sc = rng.randf_range(0.78, 1.12)
				else:
					if rng.randf() < 0.88:
						var wide_pool: Array[int] = [13, 14, 15, 16, 18, 19, 21, 10, 5]
						h_var = wide_pool[rng.randi_range(0, wide_pool.size() - 1)]
					else:
						h_var = 1 if rng.randf() < 0.50 else 2
					h_sc = rng.randf_range(1.05, 1.58)

				# 4) Perimeter ground-fit guard on every hero rock
				var fp_r: float = (4.2 if h_var == 17 else 5.5) * h_sc
				var fy_min: float = my
				var fy_max: float = my
				var steep_fp: int = 0
				for fp_off in [Vector2(fp_r, 0.0), Vector2(-fp_r, 0.0), Vector2(0.0, fp_r), Vector2(0.0, -fp_r)]:
					var f_y: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mx + fp_off.x, mz + fp_off.y) if use_patch else vg.find_surface_y_at(mx + fp_off.x, mz + fp_off.y, my)
					var f_n: float = (_sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mx + fp_off.x, mz + fp_off.y) if use_patch else vg.eval_normal(mx + fp_off.x, f_y, mz + fp_off.y)).y
					fy_min = minf(fy_min, f_y)
					fy_max = maxf(fy_max, f_y)
					if f_n < 0.76:
						steep_fp += 1
				if (fy_max - fy_min) > 8.2 * h_sc or steep_fp > 2:
					h_sc *= 0.72
					fp_r = (4.2 if h_var == 17 else 5.5) * h_sc
					fy_min = my
					fy_max = my
					steep_fp = 0
					for fp_off in [Vector2(fp_r, 0.0), Vector2(-fp_r, 0.0), Vector2(0.0, fp_r), Vector2(0.0, -fp_r)]:
						var f_y2: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mx + fp_off.x, mz + fp_off.y) if use_patch else vg.find_surface_y_at(mx + fp_off.x, mz + fp_off.y, my)
						var f_n2: float = (_sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, mx + fp_off.x, mz + fp_off.y) if use_patch else vg.eval_normal(mx + fp_off.x, f_y2, mz + fp_off.y)).y
						fy_min = minf(fy_min, f_y2)
						fy_max = maxf(fy_max, f_y2)
						if f_n2 < 0.76:
							steep_fp += 1

				if (fy_max - fy_min) <= 8.2 * h_sc and steep_fp <= 2:
					base_anchor_sc = h_sc
					placed_hero_ok = true
					var h_rot := Basis(right_hero, up_hero, fwd_hero).rotated(up_hero, rng.randf_range(-0.32, 0.32))
					var h_svec := Vector3(h_sc * rng.randf_range(0.94, 1.22), h_sc * rng.randf_range(0.76, 1.04), h_sc * rng.randf_range(0.94, 1.20))
					var seat_y: float = lerpf(my, fy_min, 0.56) - (0.34 if h_var == 17 else 0.42) * h_sc
					alpine_rock_xforms[h_var].append(Transform3D(h_rot.scaled(h_svec), Vector3(mx, seat_y, mz)))
					obstacles.append(ObstacleData.new(mx, my, mz, (3.8 if h_var == 17 else 7.4) * h_sc, my + 5.2 * h_sc))

					# 5) Cohesive Architectural Contour-Hugging Formations (ZERO loose scree/round scatter!)
					var c_min: float = minf(0.0, -space_left + 2.5)
					var c_max: float = maxf(0.0, space_right - 2.5)
					var a_max: float = maxf(0.5, minf(5.5, usable_depth * 0.45))
					var layout_roll: float = rng.randf()
					var layout_type: int = 2
					if space_tier == 0:
						layout_type = 2 # Solitary monumental block in tight saddles
					elif layout_roll < 0.35:
						layout_type = 0 # Style 0: Broad Hill-Hugging Ledge Complex
					elif layout_roll < 0.65:
						layout_type = 1 # Style 1: Stepped Twin-Block Outcrop
					elif layout_roll < 0.90:
						layout_type = 2 # Style 2: Solitary Monumental Slab
					elif best_concavity >= 0.25:
						layout_type = 3 # Style 3: Concave Bowl Bastion
					else:
						layout_type = 2

					if layout_type == 0:
						# Interlocking Wide Bedrock Shelf: 1-2 tightly tucked square-wide partner blocks along contour
						var partner_cnt: int = 1 if space_tier == 1 else rng.randi_range(1, 2)
						var chosen_sides: Array[float] = []
						if partner_cnt == 1:
							chosen_sides.append(1.0 if space_right >= space_left else -1.0)
						else:
							chosen_sides.append(-1.0)
							chosen_sides.append(1.0)
						for p_side in chosen_sides:
							var s_avail: float = space_right if p_side > 0.0 else space_left
							if s_avail < 8.0:
								continue
							var c_off: float = clampf(p_side * rng.randf_range(7.5, minf(14.0, s_avail - 2.0)), c_min, c_max)
							var a_off: float = rng.randf_range(-1.2, minf(2.8, a_max))
							var px_b: float = mx + contour_dir.x * c_off + away_dir.x * a_off
							var pz_b: float = mz + contour_dir.y * c_off + away_dir.y * a_off
							var py_b: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, px_b, pz_b) if use_patch else vg.find_surface_y_at(px_b, pz_b, my)
							if absf(py_b - my) > 5.0:
								continue
							var pn_b: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, px_b, pz_b) if use_patch else vg.eval_normal(px_b, py_b, pz_b)
							if pn_b.y < min_scatter_ny:
								continue
							var pu_b: Vector3 = Vector3.UP.lerp(pn_b, 0.80).normalized()
							var pf_b: Vector3 = cross_slope.cross(pu_b).normalized()
							if pf_b.length_squared() < 0.01:
								pf_b = Vector3.FORWARD
							var pr_b: Vector3 = pu_b.cross(pf_b).normalized()
							var p_var: int = 17
							var p_sc: float = rng.randf_range(0.85, 1.30)
							if space_tier == 2 and rng.randf() < 0.50:
								var slab_partners: Array[int] = [5, 13, 15, 21]
								p_var = slab_partners[rng.randi_range(0, slab_partners.size() - 1)]
								p_sc = rng.randf_range(0.55, 0.72)
							var p_rot := Basis(pr_b, pu_b, pf_b).rotated(pu_b, rng.randf_range(-0.32, 0.32))
							var p_svec := Vector3(p_sc * rng.randf_range(0.92, 1.18), p_sc * rng.randf_range(0.72, 1.00), p_sc * rng.randf_range(0.92, 1.16))
							alpine_rock_xforms[p_var].append(Transform3D(p_rot.scaled(p_svec), Vector3(px_b, py_b - 0.34 * p_sc, pz_b)))
							obstacles.append(ObstacleData.new(px_b, py_b, pz_b, (3.8 if p_var == 17 else 5.8) * p_sc, py_b + 3.2 * p_sc))

						# Optional Stage III blue glacier ice shelf tucked right into the hill-foot shadow
						if is_s3 and space_tier >= 1 and rng.randf() < 0.50:
							var ice_side: float = 1.0 if space_right >= space_left else -1.0
							var ic_span: float = space_right if ice_side > 0.0 else space_left
							if ic_span >= 10.0:
								var ic_c: float = ice_side * rng.randf_range(7.0, minf(16.0, ic_span - 2.5))
								var ic_a: float = rng.randf_range(-1.0, minf(5.0, a_max))
								var ix_b: float = mx + contour_dir.x * ic_c + away_dir.x * ic_a
								var iz_b: float = mz + contour_dir.y * ic_c + away_dir.y * ic_a
								var iy_b: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, ix_b, iz_b) if use_patch else vg.find_surface_y_at(ix_b, iz_b, my)
								var in_b: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, ix_b, iz_b) if use_patch else vg.eval_normal(ix_b, iy_b, iz_b)
								if absf(iy_b - my) < 5.0 and in_b.y >= 0.84:
									var iu_b: Vector3 = Vector3.UP.lerp(in_b, 0.84).normalized()
									var ir_b: Vector3 = iu_b.cross(Vector3.FORWARD).normalized()
									if ir_b.length_squared() < 0.01:
										ir_b = Vector3.RIGHT
									var if_b: Vector3 = ir_b.cross(iu_b).normalized()
									var i_sc: float = rng.randf_range(0.82, 1.35 if space_tier == 2 else 1.08)
									var ixform := Basis(ir_b, iu_b, if_b).rotated(iu_b, rng.randf() * TAU).scaled(Vector3(i_sc * rng.randf_range(0.92, 1.24), i_sc * rng.randf_range(0.76, 1.08), i_sc * rng.randf_range(0.92, 1.24)))
									ice_spike_xforms[rng.randi_range(0, 1)].append(Transform3D(ixform, Vector3(ix_b, iy_b - 0.34 * i_sc, iz_b)))
									obstacles.append(ObstacleData.new(ix_b, iy_b, iz_b, 5.0 * i_sc, iy_b + 2.2 * i_sc))

					elif layout_type == 1:
						# Stepped Twin-Terrace Hill Hugger: 1 large stepped partner slab on the wider side + optional 1 tight shoulder block
						var rib_sign: float = 1.0 if space_right >= space_left else -1.0
						var rib_avail: float = space_right if rib_sign > 0.0 else space_left
						if rib_avail >= 9.0:
							var c_off: float = clampf(rib_sign * rng.randf_range(8.5, minf(14.5, rib_avail - 2.0)), c_min, c_max)
							var a_off: float = rng.randf_range(-1.0, minf(2.5, a_max))
							var tx_t: float = mx + contour_dir.x * c_off + away_dir.x * a_off
							var tz_t: float = mz + contour_dir.y * c_off + away_dir.y * a_off
							var ty_t: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx_t, tz_t) if use_patch else vg.find_surface_y_at(tx_t, tz_t, my)
							if absf(ty_t - my) <= 5.0:
								var tn_t: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, tx_t, tz_t) if use_patch else vg.eval_normal(tx_t, ty_t, tz_t)
								if tn_t.y >= min_scatter_ny:
									var tu_t: Vector3 = Vector3.UP.lerp(tn_t, 0.80).normalized()
									var tf_v: Vector3 = cross_slope.cross(tu_t).normalized()
									if tf_v.length_squared() < 0.01:
										tf_v = Vector3.FORWARD
									var tr_t: Vector3 = tu_t.cross(tf_v).normalized()
									var t_var: int = 17
									var t_sc: float = rng.randf_range(1.05, 1.45)
									if rng.randf() < 0.54:
										var tp_pool: Array[int] = [5, 13, 15, 19]
										t_var = tp_pool[rng.randi_range(0, tp_pool.size() - 1)]
										t_sc = rng.randf_range(0.62, 0.80)
									var t_rot := Basis(tr_t, tu_t, tf_v).rotated(tu_t, rng.randf_range(-0.32, 0.32))
									var t_svec := Vector3(t_sc * rng.randf_range(0.92, 1.18), t_sc * rng.randf_range(0.70, 0.96), t_sc * rng.randf_range(0.92, 1.16))
									alpine_rock_xforms[t_var].append(Transform3D(t_rot.scaled(t_svec), Vector3(tx_t, ty_t - 0.34 * t_sc, tz_t)))
									obstacles.append(ObstacleData.new(tx_t, ty_t, tz_t, (4.0 if t_var == 17 else 6.0) * t_sc, ty_t + 3.4 * t_sc))

							# Optional at most 1 tight shoulder block hugging the opposite flank
							var opp_avail: float = space_left if rib_sign > 0.0 else space_right
							if opp_avail >= 8.0 and rng.randf() < 0.55:
								var oc_off: float = clampf(-rib_sign * rng.randf_range(5.5, minf(8.5, opp_avail - 2.0)), c_min, c_max)
								var oa_off: float = rng.randf_range(-1.0, minf(2.0, a_max))
								var ox_t: float = mx + contour_dir.x * oc_off + away_dir.x * oa_off
								var oz_t: float = mz + contour_dir.y * oc_off + away_dir.y * oa_off
								var oy_t: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, ox_t, oz_t) if use_patch else vg.find_surface_y_at(ox_t, oz_t, my)
								if absf(oy_t - my) <= 4.5:
									var on_t: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, ox_t, oz_t) if use_patch else vg.eval_normal(ox_t, oy_t, oz_t)
									if on_t.y >= min_scatter_ny:
										var ou_t: Vector3 = Vector3.UP.lerp(on_t, 0.80).normalized()
										var of_t: Vector3 = cross_slope.cross(ou_t).normalized()
										if of_t.length_squared() < 0.01:
											of_t = Vector3.FORWARD
										var or_t: Vector3 = ou_t.cross(of_t).normalized()
										var o_sc: float = rng.randf_range(0.58, 0.78)
										var o_rot := Basis(or_t, ou_t, of_t).rotated(ou_t, rng.randf_range(-0.34, 0.34))
										alpine_rock_xforms[17].append(Transform3D(o_rot.scaled(Vector3(o_sc * 1.12, o_sc * 0.82, o_sc * 1.06)), Vector3(ox_t, oy_t - 0.30 * o_sc, oz_t)))

					elif layout_type == 3:
						# Style 3: Concave Bowl Bastion — low broad apron slab nestled beside the hero's lower flank
						var cb_sign: float = 1.0 if space_right >= space_left else -1.0
						var cb_avail: float = space_right if cb_sign > 0.0 else space_left
						if cb_avail >= 8.5:
							var cb_c: float = clampf(cb_sign * rng.randf_range(7.5, minf(12.5, cb_avail - 2.0)), c_min, c_max)
							var cb_a: float = rng.randf_range(0.5, minf(3.5, a_max))
							var bx_c: float = mx + contour_dir.x * cb_c + away_dir.x * cb_a
							var bz_c: float = mz + contour_dir.y * cb_c + away_dir.y * cb_a
							var by_c: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, bx_c, bz_c) if use_patch else vg.find_surface_y_at(bx_c, bz_c, my)
							if absf(by_c - my) <= 4.5:
								var bn_c: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, bx_c, bz_c) if use_patch else vg.eval_normal(bx_c, by_c, bz_c)
								if bn_c.y >= min_scatter_ny:
									var bu_c: Vector3 = Vector3.UP.lerp(bn_c, 0.82).normalized()
									var bf_c: Vector3 = cross_slope.cross(bu_c).normalized()
									if bf_c.length_squared() < 0.01:
										bf_c = Vector3.FORWARD
									var br_c: Vector3 = bu_c.cross(bf_c).normalized()
									var cb_roll: float = rng.randf()
									var cb_var: int = 10 if cb_roll < 0.34 else (15 if cb_roll < 0.68 else 17)
									var cb_sc: float = rng.randf_range(0.95, 1.25) if cb_var == 17 else rng.randf_range(0.62, 0.80)
									var cb_rot := Basis(br_c, bu_c, bf_c).rotated(bu_c, rng.randf_range(-0.28, 0.28))
									var cb_svec := Vector3(cb_sc * rng.randf_range(0.96, 1.20), cb_sc * rng.randf_range(0.68, 0.90), cb_sc * rng.randf_range(0.94, 1.16))
									alpine_rock_xforms[cb_var].append(Transform3D(cb_rot.scaled(cb_svec), Vector3(bx_c, by_c - 0.34 * cb_sc, bz_c)))
									obstacles.append(ObstacleData.new(bx_c, by_c, bz_c, (3.8 if cb_var == 17 else 5.8) * cb_sc, by_c + 2.8 * cb_sc))

			# === SHELTERED LIVING MOUNTAIN DETAILS (Stage II hill-foot micro-habitats ONLY — skip on rare flat-bench stones!) ===
			if placed_hero_ok and site_is_hillfoot and (not is_s3):
				# 1) Wind-Twisted Bleached Alpine Timber Snags (lower Stage II 200m..760m, tucked in boulder wind-shadows!)
				if my < b.II + 580.0 and rng.randf() < 0.44:
					var sn_cnt: int = 2 if (my < b.II + 360.0 and rng.randf() < 0.38) else 1
					for _sni in sn_cnt:
						var sn_ang: float = atan2(0.69, -0.72) + rng.randf_range(-1.35, 1.35)
						var sn_dist: float = rng.randf_range(7.2, 13.5) * clampf(base_anchor_sc, 0.85, 1.55)
						var snx: float = mx + cos(sn_ang) * sn_dist
						var snz: float = mz + sin(sn_ang) * sn_dist
						var sny: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, snx, snz) if use_patch else vg.find_surface_y_at(snx, snz, my)
						var snn: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, snx, snz) if use_patch else vg.eval_normal(snx, sny, snz)
						if absf(sny - my) < 5.5 and snn.y >= 0.81:
							var sn_ext_t: float = AscentMath.smoothstep_val(b.II - 16.0, b.II + 90.0, sny)
							var above_tl_sn: float = (sny - (snn.y - 0.80) * 34.0 + maxf(0.0, 0.84 - snn.y) * 180.0 * sn_ext_t) - stage1_treeline_limit(snx, snz, b.II, b.III)
							if above_tl_sn < -14.0:
								continue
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
						if absf(tgy - my) < 5.0 and tgn.y >= 0.80:
							var tgr: Vector3 = tgn.cross(Vector3.FORWARD).normalized()
							if tgr.length_squared() < 0.01:
								tgr = Vector3.RIGHT
							var tgf: Vector3 = tgr.cross(tgn).normalized()
							var tg_sc: float = rng.randf_range(1.0, 1.65)
							var tg_h: float = rng.randf_range(0.78, 1.30)
							var tg_b := Basis(tgr, tgn, tgf).rotated(tgn, rng.randf() * TAU).scaled(Vector3(tg_sc, tg_sc * tg_h, tg_sc))
							tussock_xforms.append(Transform3D(tg_b, Vector3(tgx, tgy - 0.08, tgz)))

				# 3) Rare Terrain-Matched Alpine Pass Cairn (stacked flat mountain stones matching local granite 1:1!)
				if m_norm.y >= 0.84 and rng.randf() < 0.22:
					var ca_ang: float = up_ang + PI + rng.randf_range(-0.9, 0.9)
					var cax: float = mx + cos(ca_ang) * (10.5 * clampf(base_anchor_sc, 0.9, 1.4))
					var caz: float = mz + sin(ca_ang) * (10.5 * clampf(base_anchor_sc, 0.9, 1.4))
					var cay: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cax, caz) if use_patch else vg.find_surface_y_at(cax, caz, my)
					var can: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cax, caz) if use_patch else vg.eval_normal(cax, cay, caz)
					if absf(cay - my) < 4.0 and can.y >= 0.84:
						var ca_sc: float = rng.randf_range(1.15, 1.55)
						alpine_rock_xforms[9].append(Transform3D(Basis.from_euler(Vector3(0.0, rng.randf() * TAU, 0.0)).scaled(Vector3(ca_sc, ca_sc, ca_sc)), Vector3(cax, cay - 0.14 * ca_sc, caz)))

	# (B) Odd checkerboard cells (odd, odd): TALL-MOUNTAINSIDE BEDROCK BUTTRESSES & RIBS!
	#     Strictly locked to flanks of REAL tall mountains (y_up22 - cy_s >= 11.5m), NEVER small hillocks or crests!
	if y_max_est >= b.II + 55.0 and y_min_est < b.IV - 55.0 and is_block_b_cell:
		var best_sl_err: float = 999.0
		var sx_o: float = 0.0
		var sy_o: float = -INF
		var sz_o: float = 0.0
		var sn_o := Vector3.UP
		var found_slope: bool = false
		for _scand in 16:
			var cx_s: float = x_start + rng.randf_range(18.0, chunk_w - 18.0)
			var cz_s: float = z_start + rng.randf_range(18.0, chunk_d - 18.0)
			var cy_s: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_s, cz_s) if use_patch else vg.find_surface_y_at(cx_s, cz_s)
			if cy_s < b.II + 68.0 or cy_s >= b.IV - 65.0:
				continue
			var n_s: Vector3 = _sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_s, cz_s) if use_patch else vg.eval_normal(cx_s, cy_s, cz_s)
			if n_s.y < 0.68 or n_s.y > 0.80:
				continue
			var dh_xz := Vector2(n_s.x, n_s.z)
			if dh_xz.length_squared() < 0.05:
				continue
			dh_xz = dh_xz.normalized()
			# Verify a REAL tall mountain wall rises behind it (11m AND 22m uphill checks!)
			var y_up11: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_s - dh_xz.x * 11.0, cz_s - dh_xz.y * 11.0) if use_patch else vg.find_surface_y_at(cx_s - dh_xz.x * 11.0, cz_s - dh_xz.y * 11.0, cy_s)
			var y_up22: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_s - dh_xz.x * 22.0, cz_s - dh_xz.y * 22.0) if use_patch else vg.find_surface_y_at(cx_s - dh_xz.x * 22.0, cz_s - dh_xz.y * 22.0, cy_s)
			var y_dn11: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_s + dh_xz.x * 11.0, cz_s + dh_xz.y * 11.0) if use_patch else vg.find_surface_y_at(cx_s + dh_xz.x * 11.0, cz_s + dh_xz.y * 11.0, cy_s)
			if (y_up11 - cy_s) < 5.2 or (y_up22 - cy_s) < 11.5 or (cy_s - y_dn11) < 4.0:
				continue
			# Verify lateral flank continuity (±10m along contour — rejects narrow noses & ridge spines!)
			var lat_xz := Vector2(-dh_xz.y, dh_xz.x)
			var y_lat_l: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_s - lat_xz.x * 10.0, cz_s - lat_xz.y * 10.0) if use_patch else vg.find_surface_y_at(cx_s - lat_xz.x * 10.0, cz_s - lat_xz.y * 10.0, cy_s)
			var y_lat_r: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_s + lat_xz.x * 10.0, cz_s + lat_xz.y * 10.0) if use_patch else vg.find_surface_y_at(cx_s + lat_xz.x * 10.0, cz_s + lat_xz.y * 10.0, cy_s)
			var n_lat_l: float = (_sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_s - lat_xz.x * 10.0, cz_s - lat_xz.y * 10.0) if use_patch else vg.eval_normal(cx_s - lat_xz.x * 10.0, y_lat_l, cz_s - lat_xz.y * 10.0)).y
			var n_lat_r: float = (_sample_patch_normal(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, cx_s + lat_xz.x * 10.0, cz_s + lat_xz.y * 10.0) if use_patch else vg.eval_normal(cx_s + lat_xz.x * 10.0, y_lat_r, cz_s + lat_xz.y * 10.0)).y
			if absf(y_lat_l - cy_s) > 4.5 or absf(y_lat_r - cy_s) > 4.5 or n_lat_l > 0.84 or n_lat_r > 0.84:
				continue
			var sl_err: float = absf(n_s.y - 0.74)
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
			if sl_zone >= (0.48 if sl_is_s3 else 0.32):
				var fwd_s := Vector3(sn_o.x, 0.0, sn_o.z).normalized()
				var up_s: Vector3 = Vector3.UP.lerp(sn_o, 0.24).normalized()
				var right_s: Vector3 = up_s.cross(fwd_s).normalized()
				fwd_s = right_s.cross(up_s).normalized()
				# 42% new wide square hillside bastion (20), 38% tall hillside buttresses (11, 12), 20% broad slope outcrops (7, 8)
				var sl_roll: float = rng.randf()
				var sl_var: int = 20 if sl_roll < 0.42 else (11 if sl_roll < 0.61 else (12 if sl_roll < 0.80 else (7 if sl_roll < 0.90 else 8)))
				var sl_sc: float = rng.randf_range(0.82, 1.25)
				var sl_rot := Basis(right_s, up_s, fwd_s).rotated(up_s, rng.randf_range(-0.16, 0.16))
				var sl_svec := Vector3(sl_sc * rng.randf_range(0.95, 1.22), sl_sc * rng.randf_range(0.88, 1.14), sl_sc * rng.randf_range(0.95, 1.18))
				var sl_pos := Vector3(sx_o, sy_o, sz_o) - sn_o * (1.45 * sl_sc) - Vector3(0.0, 0.55 * sl_sc, 0.0)
				alpine_rock_xforms[sl_var].append(Transform3D(sl_rot.scaled(sl_svec), sl_pos))
				obstacles.append(ObstacleData.new(sx_o, sy_o, sz_o, 5.8 * sl_sc, sy_o + 6.4 * sl_sc))

	# === RESTRAINED GROUNDED LANDMARKS (extra_prop_xforms[0..11]) ===
	# Stage I: Stumps (0) & sparse Trail Signposts (1)
	if y_max_est >= -28.0 and y_min_est < b.II + 24.0:
		for _st_i in 2:
			if rng.randf() > 0.55:
				continue
			var sx: float = x_start + rng.randf() * chunk_w
			var sz: float = z_start + rng.randf() * chunk_d
			var sy: float = _sample_patch_y(patch_h, patch_w, patch_d, patch_x0, patch_z0, patch_inv_vs, sx, sz) if use_patch else vg.find_surface_y_at(sx, sz)
			if sy < -22.0 or sy > b.II + 24.0 or sy > stage1_treeline_limit(sx, sz, b.II, b.III) - 8.0 or eval_stage1_trail_weight(sx, sy, sz, b.II) > 0.16:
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
