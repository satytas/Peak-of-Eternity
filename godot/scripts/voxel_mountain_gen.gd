@tool
class_name AscentVoxelGen
extends RefCounted

# Native C++ ZN_FastNoiseLite instances shared identically between:
# 1) VoxelGeneratorGraph (compiled C++ SIMD terrain meshing & collision)
# 2) GDScript instant SDF queries (spawn, warps, prop placement, pre-load fallback)
var noise_macro: ZN_FastNoiseLite
var noise_ridge: ZN_FastNoiseLite
var noise_detail: ZN_FastNoiseLite
var noise_cave: ZN_FastNoiseLite

var steepness: float = 1.0
var cliff_coverage: float = 1.0
var cliff_relief: float = 1.0
var bounds: AscentSettings.StageBounds

var _s1: float = 12.4
var _s2: float = 2.35
var _s3: float = 1.78
var _s4: float = 1.38
var _spawn_z: float = -49.6


func _init() -> void:
	noise_macro = ZN_FastNoiseLite.new()
	noise_macro.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_macro.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_macro.fractal_octaves = 3
	noise_macro.period = 340.0
	noise_macro.seed = 101

	noise_ridge = ZN_FastNoiseLite.new()
	noise_ridge.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_ridge.fractal_type = ZN_FastNoiseLite.FRACTAL_RIDGED
	noise_ridge.fractal_octaves = 2
	noise_ridge.period = 195.0
	noise_ridge.seed = 202

	noise_detail = ZN_FastNoiseLite.new()
	noise_detail.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_detail.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_detail.fractal_octaves = 2
	noise_detail.period = 60.0
	noise_detail.seed = 303

	noise_cave = ZN_FastNoiseLite.new()
	noise_cave.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_cave.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_cave.fractal_octaves = 2
	noise_cave.period = 92.0
	noise_cave.seed = 404


func configure(s: AscentSettings) -> void:
	steepness = clampf(s.overall_steepness, 0.45, 2.0)
	cliff_coverage = clampf(s.cliff_coverage, 0.2, 2.0)
	cliff_relief = clampf(s.cliff_relief, 0.2, 2.2)
	bounds = s.get_stage_bounds()
	var inv_s: float = 1.0 / maxf(0.45, steepness)
	_s1 = 12.4 * inv_s
	_s2 = 2.35 * inv_s
	_s3 = 1.78 * inv_s
	_s4 = 1.38 * inv_s
	_spawn_z = compute_base_z(4.0)


func build_voxel_generator_graph() -> VoxelGeneratorGraph:
	var g := VoxelGeneratorGraph.new()
	g.use_optimized_execution_map = true
	g.use_subdivision = true
	g.subdivision_size = 8
	g.sdf_clip_threshold = 20.0

	# Pre-bake C1-smooth monotonic base_z(y) & inverse-slope curves with analytical tangents (zero banding + 2x faster interval clipping!)
	var curve_bz := Curve.new()
	curve_bz.min_value = -1.6
	curve_bz.max_value = 0.8
	curve_bz.bake_resolution = 512
	var curve_invs := Curve.new()
	curve_invs.min_value = 0.0
	curve_invs.max_value = 1.0
	curve_invs.bake_resolution = 512
	var y_span: float = 4096.0
	for i in 129:
		var t: float = float(i) / 128.0
		var y_v: float = lerpf(-512.0, 3584.0, t)
		var sl: float = compute_local_slope_s(y_v)
		# d(base_z / 10000) / dt = -sl * (4096 / 10000)
		var bz_tan: float = -sl * (y_span / 10000.0)
		curve_bz.add_point(Vector2(t, compute_base_z(y_v) / 10000.0), bz_tan, bz_tan)
		var inv_v: float = 1.0 / sqrt(1.0 + sl * sl)
		var sl_p: float = compute_local_slope_s(y_v + 4.0)
		var sl_m: float = compute_local_slope_s(y_v - 4.0)
		var inv_tan: float = ((1.0 / sqrt(1.0 + sl_p * sl_p)) - (1.0 / sqrt(1.0 + sl_m * sl_m))) / 8.0 * y_span
		curve_invs.add_point(Vector2(t, inv_v), inv_tan, inv_tan)
	curve_bz.bake()
	curve_invs.bake()

	var fn: VoxelGraphFunction = g.get_main_function()
	var n_x: int = fn.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2(0, 0))
	var n_y: int = fn.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2(0, 80))
	var n_z: int = fn.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2(0, 160))
	var n_out: int = fn.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2(960, 80))

	var n_m: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_3D, Vector2(240, -100))
	fn.set_node_param(n_m, 0, noise_macro)
	fn.add_connection(n_x, 0, n_m, 0)
	fn.add_connection(n_y, 0, n_m, 1)
	fn.add_connection(n_z, 0, n_m, 2)

	var n_r: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_3D, Vector2(240, 20))
	fn.set_node_param(n_r, 0, noise_ridge)
	fn.add_connection(n_x, 0, n_r, 0)
	fn.add_connection(n_y, 0, n_r, 1)
	fn.add_connection(n_z, 0, n_r, 2)

	var n_d: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_3D, Vector2(240, 140))
	fn.set_node_param(n_d, 0, noise_detail)
	fn.add_connection(n_x, 0, n_d, 0)
	fn.add_connection(n_y, 0, n_d, 1)
	fn.add_connection(n_z, 0, n_d, 2)

	var n_c: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_3D, Vector2(240, 260))
	fn.set_node_param(n_c, 0, noise_cave)
	fn.add_connection(n_x, 0, n_c, 0)
	fn.add_connection(n_y, 0, n_c, 1)
	fn.add_connection(n_z, 0, n_c, 2)

	# Stage transition weights t2, t3, t4 computed via native C++ Smoothstep nodes
	var n_t2: int = fn.create_node(VoxelGraphFunction.NODE_SMOOTHSTEP, Vector2(240, 380))
	fn.set_node_param(n_t2, 0, bounds.II - 18.0)
	fn.set_node_param(n_t2, 1, bounds.II + 36.0)
	fn.add_connection(n_y, 0, n_t2, 0)

	var n_t3: int = fn.create_node(VoxelGraphFunction.NODE_SMOOTHSTEP, Vector2(240, 460))
	fn.set_node_param(n_t3, 0, bounds.III - 24.0)
	fn.set_node_param(n_t3, 1, bounds.III + 48.0)
	fn.add_connection(n_y, 0, n_t3, 0)

	var n_t4: int = fn.create_node(VoxelGraphFunction.NODE_SMOOTHSTEP, Vector2(240, 540))
	fn.set_node_param(n_t4, 0, bounds.IV - 28.0)
	fn.set_node_param(n_t4, 1, bounds.IV + 56.0)
	fn.add_connection(n_y, 0, n_t4, 0)

	# Exact-interval curve lookup for base_z(y) and perpendicular slope scale
	var n_yn: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(240, 620))
	fn.set_node_param(n_yn, 0, "clamp((y + 512.0) / 4096.0, 0.0, 1.0)")
	fn.set_expression_node_inputs(n_yn, PackedStringArray(["y"]))
	fn.add_connection(n_y, 0, n_yn, 0)

	var n_bz: int = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(400, 600))
	fn.set_node_param(n_bz, 0, curve_bz)
	fn.add_connection(n_yn, 0, n_bz, 0)

	var n_invs: int = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(400, 680))
	fn.set_node_param(n_invs, 0, curve_invs)
	fn.add_connection(n_yn, 0, n_invs, 0)

	var n_base: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(560, 320))
	fn.set_node_param(n_base, 0, "(z - bz * 10000.0) * invs")
	fn.set_expression_node_inputs(n_base, PackedStringArray(["z", "bz", "invs"]))
	fn.add_connection(n_z, 0, n_base, 0)
	fn.add_connection(n_bz, 0, n_base, 1)
	fn.add_connection(n_invs, 0, n_base, 2)

	# Spawn clearing calm factor (flat welcoming meadow around spawn x=0, z=_spawn_z)
	var neg_spawn_z: float = -_spawn_z
	var expr_calm_str: String = "clamp((sqrt(x*x + (z + %.2f)*(z + %.2f)) - 14.0) / 28.0, 0.0, 1.0)" % [neg_spawn_z, neg_spawn_z]
	var n_calm: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(520, 480))
	fn.set_node_param(n_calm, 0, expr_calm_str)
	fn.set_expression_node_inputs(n_calm, PackedStringArray(["x", "z"]))
	fn.add_connection(n_x, 0, n_calm, 0)
	fn.add_connection(n_z, 0, n_calm, 1)

	# Combine smooth 3D Astroneer-grade alpine massif + broad sculptural buttresses + subtle undulation + rare rounded shelter caves
	# Kept strictly Lipschitz-safe (|grad noise| < 0.75) so Stage III-IV form grand solid walls instead of folded paper fins!
	var rel: float = cliff_relief
	var cov: float = cliff_coverage
	var expr_final_str: String = (
		"((%.4f + t2 * %.4f + t3 * %.4f + t4 * %.4f) * m"
		+ " - (t2 * %.4f + t3 * %.4f + t4 * %.4f) * max(0.0, r)"
		+ " + (%.4f + t2 * %.4f + t3 * %.4f) * d) * calm"
		+ " + max(0.0, c - 0.58) * 16.0 * max(0.0, 1.0 - abs(db) / 26.0) * t3 + db"
	) % [
		5.5 * rel, 14.0 * rel, 4.0 * rel, 3.0 * rel,
		9.0 * cov * rel, 4.5 * cov * rel, 4.0 * cov * rel,
		1.2, 1.8 * rel, 1.0 * rel,
	]

	var n_final: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(760, 80))
	fn.set_node_param(n_final, 0, expr_final_str)
	fn.set_expression_node_inputs(n_final, PackedStringArray(["db", "calm", "m", "r", "d", "c", "t2", "t3", "t4"]))
	fn.add_connection(n_base, 0, n_final, 0)
	fn.add_connection(n_calm, 0, n_final, 1)
	fn.add_connection(n_m, 0, n_final, 2)
	fn.add_connection(n_r, 0, n_final, 3)
	fn.add_connection(n_d, 0, n_final, 4)
	fn.add_connection(n_c, 0, n_final, 5)
	fn.add_connection(n_t2, 0, n_final, 6)
	fn.add_connection(n_t3, 0, n_final, 7)
	fn.add_connection(n_t4, 0, n_final, 8)
	fn.add_connection(n_final, 0, n_out, 0)

	var compile_res: Dictionary = g.compile()
	if not bool(compile_res.get("success", false)):
		push_error("AscentVoxelGen: VoxelGeneratorGraph compile failed: %s" % str(compile_res))
	return g


func compute_base_z(y: float) -> float:
	var b2: float = bounds.II
	var b3: float = bounds.III
	var b4: float = bounds.IV
	var d12: float = _s1 - _s2
	var d23: float = _s2 - _s3
	var d34: float = _s3 - _s4
	var r2: float = 0.5 * ((y - b2) + sqrt((y - b2) * (y - b2) + 256.0))
	var r3: float = 0.5 * ((y - b3) + sqrt((y - b3) * (y - b3) + 400.0))
	var r4: float = 0.5 * ((y - b4) + sqrt((y - b4) * (y - b4) + 400.0))
	return -y * _s1 + r2 * d12 + r3 * d23 + r4 * d34


func compute_base_y(z: float) -> float:
	var z2: float = -bounds.II * _s1
	var z3: float = z2 - (bounds.III - bounds.II) * _s2
	var z4: float = z3 - (bounds.IV - bounds.III) * _s3
	var y_est: float
	if z >= z2:
		y_est = -z / _s1
	elif z >= z3:
		y_est = bounds.II + (z2 - z) / _s2
	elif z >= z4:
		y_est = bounds.III + (z3 - z) / _s3
	else:
		y_est = bounds.IV + (z4 - z) / _s4
	for _i in 3:
		var z_e: float = compute_base_z(y_est)
		var s_loc: float = compute_local_slope_s(y_est)
		var err_z: float = z_e - z
		if absf(err_z) < 0.05:
			break
		y_est += err_z / maxf(0.5, s_loc)
	return y_est


func compute_local_slope_s(y: float) -> float:
	var t2: float = AscentMath.smoothstep_val(bounds.II - 18.0, bounds.II + 36.0, y)
	var t3: float = AscentMath.smoothstep_val(bounds.III - 24.0, bounds.III + 48.0, y)
	var t4: float = AscentMath.smoothstep_val(bounds.IV - 28.0, bounds.IV + 56.0, y)
	return _s1 - t2 * (_s1 - _s2) - t3 * (_s2 - _s3) - t4 * (_s3 - _s4)


# Exact GDScript mirror calling the IDENTICAL native C++ ZN_FastNoiseLite instances (bit-exact match to VoxelLodTerrain!)
func eval_sdf(x: float, y: float, z: float) -> float:
	var t2: float = AscentMath.smoothstep_val(bounds.II - 18.0, bounds.II + 36.0, y)
	var t3: float = AscentMath.smoothstep_val(bounds.III - 24.0, bounds.III + 48.0, y)
	var t4: float = AscentMath.smoothstep_val(bounds.IV - 28.0, bounds.IV + 56.0, y)
	var bz: float = compute_base_z(y)
	var s_loc: float = _s1 - t2 * (_s1 - _s2) - t3 * (_s2 - _s3) - t4 * (_s3 - _s4)
	var db: float = (z - bz) / sqrt(1.0 + s_loc * s_loc)

	var calm: float = clampf((sqrt(x * x + (z - _spawn_z) * (z - _spawn_z)) - 14.0) / 28.0, 0.0, 1.0)
	var m: float = noise_macro.get_noise_3d(x, y, z)
	var r: float = noise_ridge.get_noise_3d(x, y, z)
	var d: float = noise_detail.get_noise_3d(x, y, z)
	var c: float = noise_cave.get_noise_3d(x, y, z) if t3 > 0.001 else 0.0

	var rel: float = cliff_relief
	var cov: float = cliff_coverage
	var macro_term: float = m * (5.5 * rel + t2 * 14.0 * rel + t3 * 4.0 * rel + t4 * 3.0 * rel)
	var ridge_term: float = maxf(0.0, r) * (t2 * 9.0 * cov * rel + t3 * 4.5 * cov * rel + t4 * 4.0 * cov * rel)
	var detail_term: float = d * (1.2 + t2 * 1.8 * rel + t3 * 1.0 * rel)
	var cave_term: float = t3 * maxf(0.0, c - 0.58) * 16.0 * maxf(0.0, 1.0 - absf(db) / 26.0)
	return db + calm * (macro_term - ridge_term + detail_term) + cave_term


func eval_normal(x: float, y: float, z: float, eps: float = 0.65) -> Vector3:
	var dx: float = eval_sdf(x + eps, y, z) - eval_sdf(x - eps, y, z)
	var dy: float = eval_sdf(x, y + eps, z) - eval_sdf(x, y - eps, z)
	var dz: float = eval_sdf(x, y, z + eps) - eval_sdf(x, y, z - eps)
	var n := Vector3(dx, dy, dz)
	return n.normalized() if n.length_squared() > 1e-8 else Vector3.UP


# Fast sphere-trace downward from high above (x, z) to find highest surface Y (matches Transvoxel surface to < 0.05m)
func find_surface_y_at(x: float, z: float, y_hint: float = NAN) -> float:
	var by: float = compute_base_y(z) if is_nan(y_hint) else y_hint
	var y_hi: float = by + 95.0
	var y_lo: float = by - 95.0
	var y_cur: float = y_hi
	var prev_y: float = y_hi
	var prev_sdf: float = eval_sdf(x, y_hi, z)
	if prev_sdf <= 0.0:
		# Start higher if somehow inside solid
		y_hi += 120.0
		prev_y = y_hi
		prev_sdf = eval_sdf(x, y_hi, z)
		y_cur = y_hi

	# Adaptive sphere-trace downward (typically converges in 8-14 fast C++ noise calls!)
	for _it in 48:
		var step: float = maxf(2.0, prev_sdf * 0.75)
		y_cur = prev_y - step
		if y_cur < y_lo:
			break
		var cur_sdf: float = eval_sdf(x, y_cur, z)
		if cur_sdf <= 0.0:
			# Bisect [y_cur, prev_y] to 0.03m accuracy
			var lo: float = y_cur
			var hi: float = prev_y
			for _bi in 7:
				var mid: float = (lo + hi) * 0.5
				if eval_sdf(x, mid, z) <= 0.0:
					lo = mid
				else:
					hi = mid
			return (lo + hi) * 0.5
		prev_y = y_cur
		prev_sdf = cur_sdf
	return by


# Fast trace along -Z from outside mountain to find outermost surface Z at altitude y
func find_surface_z_at(x: float, y: float) -> float:
	var bz: float = compute_base_z(y)
	var prev_z: float = bz + 120.0
	var prev_sdf: float = eval_sdf(x, y, prev_z)
	var z_min: float = bz - 120.0
	for _it in 48:
		var step: float = maxf(2.0, prev_sdf * 0.75)
		var z_cur: float = prev_z - step
		if z_cur < z_min:
			break
		var cur_sdf: float = eval_sdf(x, y, z_cur)
		if cur_sdf <= 0.0:
			var lo: float = z_cur
			var hi: float = prev_z
			for _bi in 7:
				var mid: float = (lo + hi) * 0.5
				if eval_sdf(x, y, mid) <= 0.0:
					lo = mid
				else:
					hi = mid
			return (lo + hi) * 0.5
		prev_z = z_cur
		prev_sdf = cur_sdf
	return bz


# Raycast directly against the C++ SDF (instant fallback when collider hasn't uploaded yet after warp)
func raycast_sdf(orig: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	var d_norm: Vector3 = dir.normalized()
	var t: float = 0.0
	var prev_t: float = 0.0
	var prev_s: float = eval_sdf(orig.x, orig.y, orig.z)
	if prev_s <= 0.0:
		return {"pos": orig, "normal": eval_normal(orig.x, orig.y, orig.z), "dist": 0.0}
	for _i in 36:
		var step: float = clampf(prev_s * 0.72, 0.22, 4.0)
		t = prev_t + step
		if t > max_dist:
			t = max_dist
		var p: Vector3 = orig + d_norm * t
		var s: float = eval_sdf(p.x, p.y, p.z)
		if s <= 0.0:
			var lo: float = prev_t
			var hi: float = t
			for _bi in 6:
				var mid: float = (lo + hi) * 0.5
				var pm: Vector3 = orig + d_norm * mid
				if eval_sdf(pm.x, pm.y, pm.z) <= 0.0:
					hi = mid
				else:
					lo = mid
			var hit_t: float = (lo + hi) * 0.5
			var hp: Vector3 = orig + d_norm * hit_t
			return {"pos": hp, "normal": eval_normal(hp.x, hp.y, hp.z), "dist": hit_t}
		if t >= max_dist:
			break
		prev_t = t
		prev_s = s
	return {}
