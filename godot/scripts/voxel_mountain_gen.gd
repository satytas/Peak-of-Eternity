@tool
class_name AscentVoxelGen
extends RefCounted

# Native 1:1 world-meter voxel scale (required by VoxelLodTerrain clipbox streaming & culling)
const VOXEL_SCALE: float = 1.0
const INV_VOXEL_SCALE: float = 1.0

# Native C++ ZN_FastNoiseLite instances shared identically between:
# 1) VoxelGeneratorGraph (compiled C++ SIMD terrain meshing & collision)
# 2) GDScript instant SDF queries (spawn, warps, prop placement, wall collision)
var noise_macro: ZN_FastNoiseLite
var noise_warp_x: ZN_FastNoiseLite
var noise_warp_y: ZN_FastNoiseLite
var noise_region: ZN_FastNoiseLite
var noise_zone: ZN_FastNoiseLite
var noise_pass: ZN_FastNoiseLite
var noise_style: ZN_FastNoiseLite
var noise_boulder: ZN_FastNoiseLite
var noise_ridge: ZN_FastNoiseLite
var noise_detail: ZN_FastNoiseLite
var noise_cave: ZN_FastNoiseLite
var noise_canyon: ZN_FastNoiseLite

var steepness: float = 1.0
var stage1_steepness: float = 1.0
var stage2_steepness: float = 1.0
var stage3_steepness: float = 1.0
var stage4_steepness: float = 1.0
var cliff_coverage: float = 1.0
var pass_width: float = 1.0
var cliff_relief: float = 1.0
var hill_height: float = 1.0
var hill_scale: float = 1.0
var ridge_sharpness: float = 1.0
var terrace_strength: float = 0.45
var surface_roughness: float = 1.0
var pass_flatness: float = 1.0
var canyon_strength: float = 0.0
var canyon_width: float = 1.0
var canyon_winding: float = 1.0
var cave_frequency: float = 0.75
var stage_contrast: float = 1.0
var warp_strength: float = 1.0
var biome_balance: float = 0.0
var boulder_strength: float = 1.0
var bastion_height: float = 1.0
var terrain_seed: int = 101
var bounds: AscentSettings.StageBounds

var _s1: float = 12.4
var _s2: float = 2.35
var _s3: float = 1.78
var _s4: float = 1.38
var _spawn_z: float = -49.6


func _init() -> void:
	# Preserved Stage I macro rolling hills & Stage II-IV wide sweeping mountain hills (isotropic ground X, Z)
	noise_macro = ZN_FastNoiseLite.new()
	noise_macro.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_macro.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_macro.fractal_octaves = 2
	noise_macro.period = 330.0
	noise_macro.seed = 101

	# Organic 2-octave horizontal domain warping so hills & ridges curve naturally
	noise_warp_x = ZN_FastNoiseLite.new()
	noise_warp_x.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_warp_x.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_warp_x.fractal_octaves = 2
	noise_warp_x.period = 270.0
	noise_warp_x.seed = 808

	noise_warp_y = ZN_FastNoiseLite.new()
	noise_warp_y.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_warp_y.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_warp_y.fractal_octaves = 2
	noise_warp_y.period = 250.0
	noise_warp_y.seed = 909

	# Scattered mini-biome regions: broad calm walkable alpine zones vs dense steep climbable hill massifs
	noise_region = ZN_FastNoiseLite.new()
	noise_region.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_region.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_region.fractal_octaves = 2
	noise_region.period = 420.0
	noise_region.seed = 1010

	# Wide rounded mountain massifs & climbable rocky shoulders (isotropic X, Z)
	noise_zone = ZN_FastNoiseLite.new()
	noise_zone.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_zone.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_zone.fractal_octaves = 2
	noise_zone.period = 240.0
	noise_zone.seed = 505

	# Wide natural connecting saddle/pass calmer (reduces hill height smoothly — zero trench carving!)
	noise_pass = ZN_FastNoiseLite.new()
	noise_pass.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_pass.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_pass.fractal_octaves = 2
	noise_pass.period = 310.0
	noise_pass.seed = 606

	# Regional hill-height prominence variation (makes some hills/massifs tower taller while others stay modest)
	noise_style = ZN_FastNoiseLite.new()
	noise_style.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_style.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_style.fractal_octaves = 2
	noise_style.period = 260.0
	noise_style.seed = 1111

	# Secondary smaller hills, knolls & natural hillside bumps (kept calmer so Stage II breathes)
	noise_boulder = ZN_FastNoiseLite.new()
	noise_boulder.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_boulder.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_boulder.fractal_octaves = 2
	noise_boulder.period = 84.0
	noise_boulder.seed = 1212

	# Smooth FBM base for wide diagonal alpine ridges & arêtes
	noise_ridge = ZN_FastNoiseLite.new()
	noise_ridge.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_ridge.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_ridge.fractal_octaves = 2
	noise_ridge.period = 175.0
	noise_ridge.seed = 202

	# Broad natural surface undulation
	noise_detail = ZN_FastNoiseLite.new()
	noise_detail.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_detail.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_detail.fractal_octaves = 1
	noise_detail.period = 52.0
	noise_detail.seed = 303

	noise_cave = ZN_FastNoiseLite.new()
	noise_cave.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_cave.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_cave.fractal_octaves = 1
	noise_cave.period = 115.0
	noise_cave.seed = 404

	noise_canyon = ZN_FastNoiseLite.new()
	noise_canyon.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_canyon.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_canyon.fractal_octaves = 1
	noise_canyon.period = 290.0
	noise_canyon.seed = 707


func configure(s: AscentSettings) -> void:
	steepness = clampf(s.overall_steepness, 0.35, 2.2)
	stage1_steepness = clampf(s.stage1_steepness, 0.35, 2.2)
	stage2_steepness = clampf(s.stage2_steepness, 0.35, 2.2)
	stage3_steepness = clampf(s.stage3_steepness, 0.35, 2.2)
	stage4_steepness = clampf(s.stage4_steepness, 0.35, 2.2)
	cliff_coverage = clampf(s.cliff_coverage, 0.0, 2.2)
	pass_width = clampf(s.pass_width, 0.3, 2.5)
	cliff_relief = clampf(s.cliff_relief, 0.15, 2.4)
	hill_height = clampf(s.hill_height, 0.1, 2.5)
	hill_scale = clampf(s.hill_scale, 0.3, 2.5)
	ridge_sharpness = clampf(s.ridge_sharpness, 0.0, 2.5)
	terrace_strength = clampf(s.terrace_strength, 0.0, 2.0)
	surface_roughness = clampf(s.surface_roughness, 0.0, 2.5)
	pass_flatness = clampf(s.pass_flatness, 0.0, 1.8)
	canyon_strength = clampf(s.canyon_strength, 0.0, 2.5)
	canyon_width = clampf(s.canyon_width, 0.3, 2.5)
	canyon_winding = clampf(s.canyon_winding, 0.3, 2.5)
	cave_frequency = clampf(s.cave_frequency, 0.0, 2.5)
	stage_contrast = clampf(s.stage_contrast, 0.3, 2.5)
	warp_strength = clampf(s.warp_strength, 0.0, 2.5)
	biome_balance = clampf(s.biome_balance, -1.0, 1.0)
	boulder_strength = clampf(s.boulder_strength, 0.0, 2.5)
	bastion_height = clampf(s.bastion_height, 0.0, 2.5)
	terrain_seed = clampi(s.terrain_seed, 1, 9999)
	bounds = s.get_stage_bounds()

	var base_seed: int = terrain_seed * 17
	noise_macro.seed = base_seed + 101
	noise_warp_x.seed = base_seed + 808
	noise_warp_y.seed = base_seed + 909
	noise_region.seed = base_seed + 1010
	noise_zone.seed = base_seed + 505
	noise_pass.seed = base_seed + 606
	noise_style.seed = base_seed + 1111
	noise_boulder.seed = base_seed + 1212
	noise_ridge.seed = base_seed + 202
	noise_detail.seed = base_seed + 303
	noise_cave.seed = base_seed + 404
	noise_canyon.seed = base_seed + 707

	noise_macro.period = 330.0 * hill_scale
	noise_warp_x.period = 270.0 * hill_scale
	noise_warp_y.period = 250.0 * hill_scale
	noise_region.period = 420.0 * hill_scale
	noise_zone.period = 240.0 * hill_scale
	noise_pass.period = 310.0 * hill_scale
	noise_style.period = 260.0 * hill_scale
	noise_boulder.period = 84.0 * hill_scale
	noise_ridge.period = 175.0 * hill_scale
	noise_detail.period = 52.0
	noise_cave.period = 115.0
	noise_canyon.period = 290.0 / clampf(canyon_winding, 0.35, 2.4)

	_s1 = 12.4 / maxf(0.25, steepness * stage1_steepness)
	_s2 = 2.35 / maxf(0.25, steepness * stage2_steepness)
	_s3 = 1.78 / maxf(0.25, steepness * stage3_steepness)
	_s4 = 1.38 / maxf(0.25, steepness * stage4_steepness)
	_spawn_z = compute_base_z(4.0)


func build_voxel_generator_graph(voxel_scale: float = 1.0) -> VoxelGeneratorGraph:
	var g := VoxelGeneratorGraph.new()
	g.use_optimized_execution_map = true
	g.use_subdivision = true
	g.subdivision_size = 16
	g.sdf_clip_threshold = 2.0

	var fn: VoxelGraphFunction = g.get_main_function()
	var n_in_x: int = fn.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2(-340, 0))
	var n_in_y: int = fn.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2(-340, 80))
	var n_in_z: int = fn.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2(-340, 160))
	var n_x: int = n_in_x
	var n_y: int = n_in_y
	var n_z: int = n_in_z
	var use_scale: bool = absf(voxel_scale - 1.0) > 0.001
	if use_scale:
		n_x = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(-180, 0))
		fn.set_node_param(n_x, 0, "vx * %.4f" % voxel_scale)
		fn.set_expression_node_inputs(n_x, PackedStringArray(["vx"]))
		fn.add_connection(n_in_x, 0, n_x, 0)

		n_y = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(-180, 80))
		fn.set_node_param(n_y, 0, "vy * %.4f" % voxel_scale)
		fn.set_expression_node_inputs(n_y, PackedStringArray(["vy"]))
		fn.add_connection(n_in_y, 0, n_y, 0)

		n_z = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(-180, 160))
		fn.set_node_param(n_z, 0, "vz * %.4f" % voxel_scale)
		fn.set_expression_node_inputs(n_z, PackedStringArray(["vz"]))
		fn.add_connection(n_in_z, 0, n_z, 0)

	var n_out: int = fn.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2(2260, 140))

	# Isotropic horizontal (x, z) mountain noises eliminate uphill stretching, pinched folds & worm-grooves!
	var n_m: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(120, -240))
	fn.set_node_param(n_m, 0, noise_macro)
	fn.add_connection(n_x, 0, n_m, 0)
	fn.add_connection(n_z, 0, n_m, 1)

	var n_wx: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(120, -140))
	fn.set_node_param(n_wx, 0, noise_warp_x)
	fn.add_connection(n_x, 0, n_wx, 0)
	fn.add_connection(n_z, 0, n_wx, 1)

	var n_wz: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(120, -50))
	fn.set_node_param(n_wz, 0, noise_warp_y)
	fn.add_connection(n_x, 0, n_wz, 0)
	fn.add_connection(n_z, 0, n_wz, 1)

	var n_reg_n: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(120, 40))
	fn.set_node_param(n_reg_n, 0, noise_region)
	fn.add_connection(n_x, 0, n_reg_n, 0)
	fn.add_connection(n_z, 0, n_reg_n, 1)

	var n_d: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(120, 140))
	fn.set_node_param(n_d, 0, noise_detail)
	fn.add_connection(n_x, 0, n_d, 0)
	fn.add_connection(n_z, 0, n_d, 1)

	# Gentle horizontal domain-warped coordinates (px, pz) for organic curving alpine ridges & valleys
	var wx_amp: float = 32.0 * warp_strength
	var wz_amp: float = 32.0 * warp_strength
	var n_px: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(300, -140))
	fn.set_node_param(n_px, 0, "x + wx * %.4f" % wx_amp)
	fn.set_expression_node_inputs(n_px, PackedStringArray(["x", "wx"]))
	fn.add_connection(n_x, 0, n_px, 0)
	fn.add_connection(n_wx, 0, n_px, 1)

	var n_pz: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(300, -50))
	fn.set_node_param(n_pz, 0, "z + wz * %.4f" % wz_amp)
	fn.set_expression_node_inputs(n_pz, PackedStringArray(["z", "wz"]))
	fn.add_connection(n_z, 0, n_pz, 0)
	fn.add_connection(n_wz, 0, n_pz, 1)

	# Warped 2D ground geology noises: massif shoulders, hill prominence, smaller hills & ridges
	var n_zn: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(480, -260))
	fn.set_node_param(n_zn, 0, noise_zone)
	fn.add_connection(n_px, 0, n_zn, 0)
	fn.add_connection(n_pz, 0, n_zn, 1)

	var n_st: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(480, -100))
	fn.set_node_param(n_st, 0, noise_style)
	fn.add_connection(n_px, 0, n_st, 0)
	fn.add_connection(n_pz, 0, n_st, 1)

	var n_bld: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(480, -20))
	fn.set_node_param(n_bld, 0, noise_boulder)
	fn.add_connection(n_px, 0, n_bld, 0)
	fn.add_connection(n_pz, 0, n_bld, 1)

	# Diagonal rotated ground coordinates for natural cross-slope alpine ridges & spurs
	var n_rx: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(480, 60))
	fn.set_node_param(n_rx, 0, "px + pz * 0.42")
	fn.set_expression_node_inputs(n_rx, PackedStringArray(["px", "pz"]))
	fn.add_connection(n_px, 0, n_rx, 0)
	fn.add_connection(n_pz, 0, n_rx, 1)

	var n_rz: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(480, 140))
	fn.set_node_param(n_rz, 0, "pz - px * 0.35")
	fn.set_expression_node_inputs(n_rz, PackedStringArray(["px", "pz"]))
	fn.add_connection(n_px, 0, n_rz, 0)
	fn.add_connection(n_pz, 0, n_rz, 1)

	var n_r: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(660, 100))
	fn.set_node_param(n_r, 0, noise_ridge)
	fn.add_connection(n_rx, 0, n_r, 0)
	fn.add_connection(n_rz, 0, n_r, 1)

	# Stage transition weights ta, tb, tc via native C++ Smoothstep nodes (gentle natural foothill rise out of Stage I)
	var n_ta: int = fn.create_node(VoxelGraphFunction.NODE_SMOOTHSTEP, Vector2(120, 350))
	fn.set_node_param(n_ta, 0, bounds.II - 5.0)
	fn.set_node_param(n_ta, 1, bounds.II + 95.0)
	fn.add_connection(n_y, 0, n_ta, 0)

	var n_tb: int = fn.create_node(VoxelGraphFunction.NODE_SMOOTHSTEP, Vector2(120, 430))
	fn.set_node_param(n_tb, 0, bounds.III - 24.0)
	fn.set_node_param(n_tb, 1, bounds.III + 48.0)
	fn.add_connection(n_y, 0, n_tb, 0)

	var n_tc: int = fn.create_node(VoxelGraphFunction.NODE_SMOOTHSTEP, Vector2(120, 510))
	fn.set_node_param(n_tc, 0, bounds.IV - 28.0)
	fn.set_node_param(n_tc, 1, bounds.IV + 56.0)
	fn.add_connection(n_y, 0, n_tc, 0)

	# Exclusive stage blend weights (pure-letter names, zero parentheses!)
	var n_wa: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(300, 350))
	fn.set_node_param(n_wa, 0, "1.0 - ta")
	fn.set_expression_node_inputs(n_wa, PackedStringArray(["ta"]))
	fn.add_connection(n_ta, 0, n_wa, 0)

	var n_wb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(300, 420))
	fn.set_node_param(n_wb, 0, "ta - ta * tb")
	fn.set_expression_node_inputs(n_wb, PackedStringArray(["ta", "tb"]))
	fn.add_connection(n_ta, 0, n_wb, 0)
	fn.add_connection(n_tb, 0, n_wb, 1)

	var n_wc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(300, 490))
	fn.set_node_param(n_wc, 0, "tb - tb * tc")
	fn.set_expression_node_inputs(n_wc, PackedStringArray(["tb", "tc"]))
	fn.add_connection(n_tb, 0, n_wc, 0)
	fn.add_connection(n_tc, 0, n_wc, 1)

	# EXACT analytical base_z(y) and analytic derivative slope(y) — ZERO Curve overshoot, ZERO unary minus, ZERO ident-op-paren!
	var b2: float = bounds.II
	var b3: float = bounds.III
	var b4: float = bounds.IV
	var d12: float = _s1 - _s2
	var d23: float = _s2 - _s3
	var d34: float = _s3 - _s4

	var n_dya: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(220, 580))
	fn.set_node_param(n_dya, 0, "y - %.3f" % b2)
	fn.set_expression_node_inputs(n_dya, PackedStringArray(["y"]))
	fn.add_connection(n_y, 0, n_dya, 0)

	var n_dyb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(220, 640))
	fn.set_node_param(n_dyb, 0, "y - %.3f" % b3)
	fn.set_expression_node_inputs(n_dyb, PackedStringArray(["y"]))
	fn.add_connection(n_y, 0, n_dyb, 0)

	var n_dyc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(220, 700))
	fn.set_node_param(n_dyc, 0, "y - %.3f" % b4)
	fn.set_expression_node_inputs(n_dyc, PackedStringArray(["y"]))
	fn.add_connection(n_y, 0, n_dyc, 0)

	var n_sqa: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(360, 580))
	fn.set_node_param(n_sqa, 0, "sqrt(dy * dy + 256.0)")
	fn.set_expression_node_inputs(n_sqa, PackedStringArray(["dy"]))
	fn.add_connection(n_dya, 0, n_sqa, 0)

	var n_sqb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(360, 640))
	fn.set_node_param(n_sqb, 0, "sqrt(dy * dy + 400.0)")
	fn.set_expression_node_inputs(n_sqb, PackedStringArray(["dy"]))
	fn.add_connection(n_dyb, 0, n_sqb, 0)

	var n_sqc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(360, 700))
	fn.set_node_param(n_sqc, 0, "sqrt(dy * dy + 400.0)")
	fn.set_expression_node_inputs(n_sqc, PackedStringArray(["dy"]))
	fn.add_connection(n_dyc, 0, n_sqc, 0)

	var n_ga: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(500, 580))
	var g12: float = 0.5 * d12
	var ga_expr: String = ("(dy + sq) * %.6f" % g12) if g12 >= 0.0 else ("0.0 - (dy + sq) * %.6f" % absf(g12))
	fn.set_node_param(n_ga, 0, ga_expr)
	fn.set_expression_node_inputs(n_ga, PackedStringArray(["dy", "sq"]))
	fn.add_connection(n_dya, 0, n_ga, 0)
	fn.add_connection(n_sqa, 0, n_ga, 1)

	var n_gb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(500, 640))
	var g23: float = 0.5 * d23
	var gb_expr: String = ("(dy + sq) * %.6f" % g23) if g23 >= 0.0 else ("0.0 - (dy + sq) * %.6f" % absf(g23))
	fn.set_node_param(n_gb, 0, gb_expr)
	fn.set_expression_node_inputs(n_gb, PackedStringArray(["dy", "sq"]))
	fn.add_connection(n_dyb, 0, n_gb, 0)
	fn.add_connection(n_sqb, 0, n_gb, 1)

	var n_gc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(500, 700))
	var g34: float = 0.5 * d34
	var gc_expr: String = ("(dy + sq) * %.6f" % g34) if g34 >= 0.0 else ("0.0 - (dy + sq) * %.6f" % absf(g34))
	fn.set_node_param(n_gc, 0, gc_expr)
	fn.set_expression_node_inputs(n_gc, PackedStringArray(["dy", "sq"]))
	fn.add_connection(n_dyc, 0, n_gc, 0)
	fn.add_connection(n_sqc, 0, n_gc, 1)

	var n_bz: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(660, 620))
	fn.set_node_param(n_bz, 0, "ga + gb + gc - y * %.6f" % _s1)
	fn.set_expression_node_inputs(n_bz, PackedStringArray(["ga", "gb", "gc", "y"]))
	fn.add_connection(n_ga, 0, n_bz, 0)
	fn.add_connection(n_gb, 0, n_bz, 1)
	fn.add_connection(n_gc, 0, n_bz, 2)
	fn.add_connection(n_y, 0, n_bz, 3)

	var n_dra: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(500, 770))
	fn.set_node_param(n_dra, 0, "0.5 + 0.5 * dy / sq")
	fn.set_expression_node_inputs(n_dra, PackedStringArray(["dy", "sq"]))
	fn.add_connection(n_dya, 0, n_dra, 0)
	fn.add_connection(n_sqa, 0, n_dra, 1)

	var n_drb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(500, 830))
	fn.set_node_param(n_drb, 0, "0.5 + 0.5 * dy / sq")
	fn.set_expression_node_inputs(n_drb, PackedStringArray(["dy", "sq"]))
	fn.add_connection(n_dyb, 0, n_drb, 0)
	fn.add_connection(n_sqb, 0, n_drb, 1)

	var n_drc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(500, 890))
	fn.set_node_param(n_drc, 0, "0.5 + 0.5 * dy / sq")
	fn.set_expression_node_inputs(n_drc, PackedStringArray(["dy", "sq"]))
	fn.add_connection(n_dyc, 0, n_drc, 0)
	fn.add_connection(n_sqc, 0, n_drc, 1)

	var s12_op: String = ("- dra * %.6f" % d12) if d12 >= 0.0 else ("+ dra * %.6f" % absf(d12))
	var s23_op: String = ("- drb * %.6f" % d23) if d23 >= 0.0 else ("+ drb * %.6f" % absf(d23))
	var s34_op: String = ("- drc * %.6f" % d34) if d34 >= 0.0 else ("+ drc * %.6f" % absf(d34))
	var n_sl: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(660, 820))
	fn.set_node_param(n_sl, 0, "%.6f %s %s %s" % [_s1, s12_op, s23_op, s34_op])
	fn.set_expression_node_inputs(n_sl, PackedStringArray(["dra", "drb", "drc"]))
	fn.add_connection(n_dra, 0, n_sl, 0)
	fn.add_connection(n_drb, 0, n_sl, 1)
	fn.add_connection(n_drc, 0, n_sl, 2)

	var n_base: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(840, 720))
	fn.set_node_param(n_base, 0, "(z - bz) / sqrt(1.0 + sl * sl)")
	fn.set_expression_node_inputs(n_base, PackedStringArray(["z", "bz", "sl"]))
	fn.add_connection(n_z, 0, n_base, 0)
	fn.add_connection(n_bz, 0, n_base, 1)
	fn.add_connection(n_sl, 0, n_base, 2)

	# Spawn clearing calm factor
	var neg_spawn_z: float = -_spawn_z
	var dz_expr: String = ("z + %.3f" % neg_spawn_z) if neg_spawn_z >= 0.0 else ("z - %.3f" % absf(neg_spawn_z))
	var n_dz: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(460, 440))
	fn.set_node_param(n_dz, 0, dz_expr)
	fn.set_expression_node_inputs(n_dz, PackedStringArray(["z"]))
	fn.add_connection(n_z, 0, n_dz, 0)

	var n_calm: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(600, 440))
	fn.set_node_param(n_calm, 0, "clamp((sqrt(x * x + dz * dz) - 14.0) / 28.0, 0.0, 1.0)")
	fn.set_expression_node_inputs(n_calm, PackedStringArray(["x", "dz"]))
	fn.add_connection(n_x, 0, n_calm, 0)
	fn.add_connection(n_dz, 0, n_calm, 1)

	# Scattered mini-biome regions (broad calm walkable alpine basins vs dense tall hill massifs)
	# Smooth broad transition (no narrow abs(p) cuts slicing through hills!)
	var gentle_floor: float = 0.80 if (steepness <= 0.85 and cliff_coverage <= 0.80) else 0.0
	var rg_off: float = 0.06 - 0.28 * biome_balance + 0.16 * (pass_width - 1.0)
	var rg_inner: String = ("reg + %.4f" % rg_off) if rg_off >= 0.0 else ("reg - %.4f" % absf(rg_off))
	var n_rg_lin: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(520, 310))
	fn.set_node_param(n_rg_lin, 0, "max(%.4f, clamp((%s) / 0.44, 0.0, 1.0))" % [gentle_floor, rg_inner])
	fn.set_expression_node_inputs(n_rg_lin, PackedStringArray(["reg"]))
	fn.add_connection(n_reg_n, 0, n_rg_lin, 0)

	var n_rg: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(680, 310))
	fn.set_node_param(n_rg, 0, "(3.0 - 2.0 * rt) * rt * rt")
	fn.set_expression_node_inputs(n_rg, PackedStringArray(["rt"]))
	fn.add_connection(n_rg_lin, 0, n_rg, 0)

	# Broad gently-sloped mountain massif footprint cm in [0, 1] (wide 0.72 apron eliminates vertical thumb/stump edges!)
	var cov_shift: float = 0.20 * (cliff_coverage - 1.0)
	var zn_base: float = -0.02 - cov_shift - 0.14 * biome_balance
	var zn_head: String = ("%.4f" % zn_base) if zn_base >= 0.0 else ("0.0 - %.4f" % absf(zn_base))
	var n_zn_th: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(820, -290))
	fn.set_node_param(n_zn_th, 0, "%s + 0.22 * rg - tb * 0.07 - tc * 0.07" % zn_head)
	fn.set_expression_node_inputs(n_zn_th, PackedStringArray(["rg", "tb", "tc"]))
	fn.add_connection(n_rg, 0, n_zn_th, 0)
	fn.add_connection(n_tb, 0, n_zn_th, 1)
	fn.add_connection(n_tc, 0, n_zn_th, 2)

	var n_cliff_t: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(920, -270))
	fn.set_node_param(n_cliff_t, 0, "clamp((zn - th) / 0.72, 0.0, 1.0)")
	fn.set_expression_node_inputs(n_cliff_t, PackedStringArray(["zn", "th"]))
	fn.add_connection(n_zn, 0, n_cliff_t, 0)
	fn.add_connection(n_zn_th, 0, n_cliff_t, 1)

	var n_cliff: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1020, -270))
	fn.set_node_param(n_cliff, 0, "(3.0 - 2.0 * ct) * ct * ct * ta * calm")
	fn.set_expression_node_inputs(n_cliff, PackedStringArray(["ct", "ta", "calm"]))
	fn.add_connection(n_cliff_t, 0, n_cliff, 0)
	fn.add_connection(n_ta, 0, n_cliff, 1)
	fn.add_connection(n_calm, 0, n_cliff, 2)

	var sc: float = stage_contrast
	var hh: float = hill_height
	var cr: float = cliff_relief
	var rs: float = ridge_sharpness
	var sr: float = surface_roughness
	var bh: float = bastion_height
	var bs: float = boulder_strength
	var rg_damp_m: float = clampf(0.68 * pass_flatness, 0.0, 0.82)
	var rg_damp_b: float = clampf(0.68 * pass_flatness, 0.0, 0.84)
	var rg_damp_c2: float = clampf(0.90 * pass_flatness, 0.0, 0.96)
	var rg_damp_c3: float = clampf(0.76 * pass_flatness, 0.0, 0.88)
	var rg_damp_c4: float = clampf(0.62 * pass_flatness, 0.0, 0.78)

	# Smooth knoll, rounded ridge spine & gentle regional hill-height variation (some hills taller, some smaller)
	var n_bp: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(840, -20))
	fn.set_node_param(n_bp, 0, "clamp((bld + 0.40) / 0.90, 0.0, 1.0)")
	fn.set_expression_node_inputs(n_bp, PackedStringArray(["bld"]))
	fn.add_connection(n_bld, 0, n_bp, 0)

	var n_rp: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(840, 40))
	fn.set_node_param(n_rp, 0, "clamp((0.74 - sqrt(r * r + 0.14)) / 0.56, 0.0, 1.0)")
	fn.set_expression_node_inputs(n_rp, PackedStringArray(["r"]))
	fn.add_connection(n_r, 0, n_rp, 0)

	var n_pi: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(840, 100))
	fn.set_node_param(n_pi, 0, "0.62 + 0.72 * clamp((st + 0.40) / 0.80, 0.0, 1.0)")
	fn.set_expression_node_inputs(n_pi, PackedStringArray(["st"]))
	fn.add_connection(n_st, 0, n_pi, 0)

	# Stage-aware calm-biome damping: Stage II walkable mini-biomes stay genuinely open & calm, while Stage III/IV ramp steeper
	var n_cdamp: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(980, 160))
	fn.set_node_param(n_cdamp, 0, "1.0 - (wb * %.4f + wc * %.4f + tc * %.4f) * rg" % [rg_damp_c2, rg_damp_c3, rg_damp_c4])
	fn.set_expression_node_inputs(n_cdamp, PackedStringArray(["wb", "wc", "tc", "rg"]))
	fn.add_connection(n_wb, 0, n_cdamp, 0)
	fn.add_connection(n_wc, 0, n_cdamp, 1)
	fn.add_connection(n_tc, 0, n_cdamp, 2)
	fn.add_connection(n_rg, 0, n_cdamp, 3)

	# Broad natural mountain shoulders & tall massifs (balanced height vs width => zero vertical stumps!)
	var n_bsa: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, -320))
	fn.set_node_param(n_bsa, 0, "(0.58 + 0.42 * bp) * %.4f * wb" % (18.5 * cr * bh))
	fn.set_expression_node_inputs(n_bsa, PackedStringArray(["bp", "wb"]))
	fn.add_connection(n_bp, 0, n_bsa, 0)
	fn.add_connection(n_wb, 0, n_bsa, 1)

	var n_bsb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, -250))
	fn.set_node_param(n_bsb, 0, "(0.50 + 0.50 * rp) * %.4f * wc" % (23.0 * cr * sc * bh))
	fn.set_expression_node_inputs(n_bsb, PackedStringArray(["rp", "wc"]))
	fn.add_connection(n_rp, 0, n_bsb, 0)
	fn.add_connection(n_wc, 0, n_bsb, 1)

	var n_bsc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, -180))
	fn.set_node_param(n_bsc, 0, "(0.48 + 0.34 * rp + 0.22 * bp) * %.4f * tc" % (27.0 * cr * sc * bh))
	fn.set_expression_node_inputs(n_bsc, PackedStringArray(["rp", "bp", "tc"]))
	fn.add_connection(n_rp, 0, n_bsc, 0)
	fn.add_connection(n_bp, 0, n_bsc, 1)
	fn.add_connection(n_tc, 0, n_bsc, 2)

	var n_bast: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1340, -250))
	fn.set_node_param(n_bast, 0, "(bsa + bsb + bsc) * cd * cm * pi")
	fn.set_expression_node_inputs(n_bast, PackedStringArray(["bsa", "bsb", "bsc", "cd", "cm", "pi"]))
	fn.add_connection(n_bsa, 0, n_bast, 0)
	fn.add_connection(n_bsb, 0, n_bast, 1)
	fn.add_connection(n_bsc, 0, n_bast, 2)
	fn.add_connection(n_cdamp, 0, n_bast, 3)
	fn.add_connection(n_cliff, 0, n_bast, 4)
	fn.add_connection(n_pi, 0, n_bast, 5)

	# Wide sweeping alpine hills & tall broad peaks (main hero landform — natural sloping flanks!)
	var n_ma: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, -100))
	fn.set_node_param(n_ma, 0, "wa * %.4f + wb * %.4f + wc * %.4f + tc * %.4f" % [5.8 * hh, 31.0 * hh, 36.0 * hh * sc, 40.0 * hh * sc])
	fn.set_expression_node_inputs(n_ma, PackedStringArray(["wa", "wb", "wc", "tc"]))
	fn.add_connection(n_wa, 0, n_ma, 0)
	fn.add_connection(n_wb, 0, n_ma, 1)
	fn.add_connection(n_wc, 0, n_ma, 2)
	fn.add_connection(n_tc, 0, n_ma, 3)

	var n_macro_t: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1340, -100))
	fn.set_node_param(n_macro_t, 0, "(1.0 - %.4f * rg * ta) * (0.72 + 0.36 * pi * ta) * ma * m" % rg_damp_m)
	fn.set_expression_node_inputs(n_macro_t, PackedStringArray(["rg", "ta", "pi", "ma", "m"]))
	fn.add_connection(n_rg, 0, n_macro_t, 0)
	fn.add_connection(n_ta, 0, n_macro_t, 1)
	fn.add_connection(n_pi, 0, n_macro_t, 2)
	fn.add_connection(n_ma, 0, n_macro_t, 3)
	fn.add_connection(n_m, 0, n_macro_t, 4)

	# Broad diagonal alpine ridges & climbable mountain spurs (natural angled faces, zero vertical columns!)
	var n_ra: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, 40))
	fn.set_node_param(n_ra, 0, "wb * %.4f + wc * %.4f + tc * %.4f" % [16.5 * rs, 22.5 * rs * sc, 26.5 * rs * sc])
	fn.set_expression_node_inputs(n_ra, PackedStringArray(["wb", "wc", "tc"]))
	fn.add_connection(n_wb, 0, n_ra, 0)
	fn.add_connection(n_wc, 0, n_ra, 1)
	fn.add_connection(n_tc, 0, n_ra, 2)

	var n_ridge_t: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1340, 40))
	fn.set_node_param(n_ridge_t, 0, "(0.35 + 0.65 * cm) * cd * ra * rp")
	fn.set_expression_node_inputs(n_ridge_t, PackedStringArray(["cm", "cd", "ra", "rp"]))
	fn.add_connection(n_cliff, 0, n_ridge_t, 0)
	fn.add_connection(n_cdamp, 0, n_ridge_t, 1)
	fn.add_connection(n_ra, 0, n_ridge_t, 2)
	fn.add_connection(n_rp, 0, n_ridge_t, 3)

	# Secondary smaller hills & knolls (subtle small hills mixed naturally across the landscape)
	var n_ba: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, 160))
	fn.set_node_param(n_ba, 0, "wb * %.4f + wc * %.4f + tc * %.4f" % [5.2 * cr * bs, 6.8 * cr * bs, 7.8 * cr * sc * bs])
	fn.set_expression_node_inputs(n_ba, PackedStringArray(["wb", "wc", "tc"]))
	fn.add_connection(n_wb, 0, n_ba, 0)
	fn.add_connection(n_wc, 0, n_ba, 1)
	fn.add_connection(n_tc, 0, n_ba, 2)

	var n_bld_t: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1340, 160))
	fn.set_node_param(n_bld_t, 0, "(1.0 - %.4f * rg) * (0.45 + 0.55 * cm) * ba * bld" % rg_damp_b)
	fn.set_expression_node_inputs(n_bld_t, PackedStringArray(["rg", "cm", "ba", "bld"]))
	fn.add_connection(n_rg, 0, n_bld_t, 0)
	fn.add_connection(n_cliff, 0, n_bld_t, 1)
	fn.add_connection(n_ba, 0, n_bld_t, 2)
	fn.add_connection(n_bld, 0, n_bld_t, 3)

	# Natural fine surface undulation (calmer in Stage II so hills read clean & grand)
	var n_da: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, 270))
	fn.set_node_param(n_da, 0, "wa * %.4f + wb * %.4f + wc * %.4f + tc * %.4f" % [1.10 * sr, 1.25 * sr, 1.60 * sr, 1.85 * sr])
	fn.set_expression_node_inputs(n_da, PackedStringArray(["wa", "wb", "wc", "tc"]))
	fn.add_connection(n_wa, 0, n_da, 0)
	fn.add_connection(n_wb, 0, n_da, 1)
	fn.add_connection(n_wc, 0, n_da, 2)
	fn.add_connection(n_tc, 0, n_da, 3)

	var n_det_t: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1340, 270))
	fn.set_node_param(n_det_t, 0, "da * d")
	fn.set_expression_node_inputs(n_det_t, PackedStringArray(["da", "d"]))
	fn.add_connection(n_da, 0, n_det_t, 0)
	fn.add_connection(n_d, 0, n_det_t, 1)

	var n_raw_surf: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1560, 60))
	fn.set_node_param(n_raw_surf, 0, "mt - bast - rt - bt + dt")
	fn.set_expression_node_inputs(n_raw_surf, PackedStringArray(["mt", "bast", "rt", "bt", "dt"]))
	fn.add_connection(n_macro_t, 0, n_raw_surf, 0)
	fn.add_connection(n_bast, 0, n_raw_surf, 1)
	fn.add_connection(n_ridge_t, 0, n_raw_surf, 2)
	fn.add_connection(n_bld_t, 0, n_raw_surf, 3)
	fn.add_connection(n_det_t, 0, n_raw_surf, 4)

	# Smooth rational soft-cap (76m ceiling keeps tall wide peaks grand with zero vertical spikes!)
	var n_surf_d: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1680, 15))
	fn.set_node_param(n_surf_d, 0, "1.0 + abs(rs) / 76.0")
	fn.set_expression_node_inputs(n_surf_d, PackedStringArray(["rs"]))
	fn.add_connection(n_raw_surf, 0, n_surf_d, 0)

	var n_surf: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1770, 60))
	fn.set_node_param(n_surf, 0, "rs / sd")
	fn.set_expression_node_inputs(n_surf, PackedStringArray(["rs", "sd"]))
	fn.add_connection(n_raw_surf, 0, n_surf, 0)
	fn.add_connection(n_surf_d, 0, n_surf, 1)

	# Optional winding canyons in Stage II+ (off by default at canyon_strength = 0.0)
	var n_cn_val: int = -1
	if canyon_strength > 0.01:
		var n_cn_noise: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(660, -380))
		fn.set_node_param(n_cn_noise, 0, noise_canyon)
		fn.add_connection(n_px, 0, n_cn_noise, 0)
		fn.add_connection(n_pz, 0, n_cn_noise, 1)

		var cw_in: float = 0.036 * canyon_width
		var cw_fade: float = maxf(0.02, 0.065 * canyon_width)
		var c_amp: float = 19.0 * canyon_strength
		n_cn_val = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(920, -380))
		fn.set_node_param(
			n_cn_val,
			0,
			"(1.0 - clamp((abs(cn) - %.5f) / %.5f, 0.0, 1.0)) * (1.0 - tc * 0.65) * max(0.0, 1.0 - sqrt(db * db + 16.0) / 36.0) * %.4f * ta" % [cw_in, cw_fade, c_amp]
		)
		fn.set_expression_node_inputs(n_cn_val, PackedStringArray(["cn", "tc", "db", "ta"]))
		fn.add_connection(n_cn_noise, 0, n_cn_val, 0)
		fn.add_connection(n_tc, 0, n_cn_val, 1)
		fn.add_connection(n_base, 0, n_cn_val, 2)
		fn.add_connection(n_ta, 0, n_cn_val, 3)

	var n_final: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1860, 140))
	if canyon_strength > 0.01:
		fn.set_node_param(n_final, 0, "surf * calm + can + db")
		fn.set_expression_node_inputs(n_final, PackedStringArray(["surf", "calm", "can", "db"]))
		fn.add_connection(n_surf, 0, n_final, 0)
		fn.add_connection(n_calm, 0, n_final, 1)
		fn.add_connection(n_cn_val, 0, n_final, 2)
		fn.add_connection(n_base, 0, n_final, 3)
	else:
		fn.set_node_param(n_final, 0, "surf * calm + db")
		fn.set_expression_node_inputs(n_final, PackedStringArray(["surf", "calm", "db"]))
		fn.add_connection(n_surf, 0, n_final, 0)
		fn.add_connection(n_calm, 0, n_final, 1)
		fn.add_connection(n_base, 0, n_final, 2)
	# Scale SDF by 0.04/voxel_scale so even vertical 80-deg canyon walls stay strictly inside (-1, +1)
	# with zero VoxelBuffer saturation/clamping (eliminates 90-degree voxel staircases completely!)
	var n_scaled_out: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(2060, 140))
	fn.set_node_param(n_scaled_out, 0, "val * %.6f" % (0.04 / maxf(0.1, voxel_scale)))
	fn.set_expression_node_inputs(n_scaled_out, PackedStringArray(["val"]))
	fn.add_connection(n_final, 0, n_scaled_out, 0)
	fn.add_connection(n_scaled_out, 0, n_out, 0)

	var compile_res: Dictionary = g.compile()
	if not bool(compile_res.get("success", false)):
		print("[AscentVoxelGen] VoxelGeneratorGraph compile FAILED: ", compile_res)
		push_error("AscentVoxelGen: VoxelGeneratorGraph compile failed: %s" % str(compile_res))
	return g


func compute_base_z_core(y: float) -> float:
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


func compute_base_z(y: float) -> float:
	return compute_base_z_core(y)


# Exact analytical derivative -d(compute_base_z_core)/dy (matches VoxelGeneratorGraph bit-for-bit!)
func compute_local_slope_s(y: float) -> float:
	var b2: float = bounds.II
	var b3: float = bounds.III
	var b4: float = bounds.IV
	var d12: float = _s1 - _s2
	var d23: float = _s2 - _s3
	var d34: float = _s3 - _s4
	var dr2: float = 0.5 * (1.0 + (y - b2) / sqrt((y - b2) * (y - b2) + 256.0))
	var dr3: float = 0.5 * (1.0 + (y - b3) / sqrt((y - b3) * (y - b3) + 400.0))
	var dr4: float = 0.5 * (1.0 + (y - b4) / sqrt((y - b4) * (y - b4) + 400.0))
	return _s1 - dr2 * d12 - dr3 * d23 - dr4 * d34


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
	for _i in 6:
		var z_e: float = compute_base_z_core(y_est)
		var s_loc: float = compute_local_slope_s(y_est)
		var err_z: float = z_e - z
		if absf(err_z) < 0.02:
			break
		y_est += err_z / maxf(0.5, s_loc)
	return y_est


# Exact GDScript mirror in WORLD METERS calling the IDENTICAL native C++ ZN_FastNoiseLite instances.
# Matches VoxelGeneratorGraph visual & physics surface bit-for-bit across all altitudes!
func eval_sdf(x: float, y: float, z: float) -> float:
	var t2: float = AscentMath.smoothstep_val(bounds.II - 5.0, bounds.II + 95.0, y)
	var t3: float = AscentMath.smoothstep_val(bounds.III - 24.0, bounds.III + 48.0, y)
	var t4: float = AscentMath.smoothstep_val(bounds.IV - 28.0, bounds.IV + 56.0, y)

	var bz: float = compute_base_z_core(y)
	var s_loc: float = compute_local_slope_s(y)
	var db: float = (z - bz) / sqrt(1.0 + s_loc * s_loc)

	var calm: float = clampf((sqrt(x * x + (z - _spawn_z) * (z - _spawn_z)) - 14.0) / 28.0, 0.0, 1.0)
	var m: float = noise_macro.get_noise_2d(x, z)
	var d: float = noise_detail.get_noise_2d(x, z)

	var rg: float = 0.0
	var zn: float = 0.0
	var st: float = 0.0
	var bld: float = 0.0
	var r: float = 0.0
	var px: float = x
	var pz: float = z
	if t2 > 0.0001:
		var wx_n: float = noise_warp_x.get_noise_2d(x, z)
		var wz_n: float = noise_warp_y.get_noise_2d(x, z)
		px = x + wx_n * (32.0 * warp_strength)
		pz = z + wz_n * (32.0 * warp_strength)
		var reg_n: float = noise_region.get_noise_2d(x, z)
		var gentle_floor: float = 0.80 if (steepness <= 0.85 and cliff_coverage <= 0.80) else 0.0
		var rg_off: float = 0.06 - 0.28 * biome_balance + 0.16 * (pass_width - 1.0)
		var rg_lin: float = maxf(gentle_floor, clampf((reg_n + rg_off) / 0.44, 0.0, 1.0))
		rg = rg_lin * rg_lin * (3.0 - 2.0 * rg_lin)
		zn = noise_zone.get_noise_2d(px, pz)
		st = noise_style.get_noise_2d(px, pz)
		bld = noise_boulder.get_noise_2d(px, pz)
		r = noise_ridge.get_noise_2d(px + pz * 0.42, pz - px * 0.35)

	var cov_shift: float = 0.20 * (cliff_coverage - 1.0)
	var zn_base: float = -0.02 - cov_shift - 0.14 * biome_balance
	var cm_raw: float = clampf((zn - (zn_base + 0.22 * rg - t3 * 0.07 - t4 * 0.07)) / 0.72, 0.0, 1.0)
	var cm: float = cm_raw * cm_raw * (3.0 - 2.0 * cm_raw) * t2 * calm

	var sc: float = stage_contrast
	var hh: float = hill_height
	var cr: float = cliff_relief
	var rs: float = ridge_sharpness
	var sr: float = surface_roughness
	var bh: float = bastion_height
	var bs: float = boulder_strength
	var rg_damp_m: float = clampf(0.68 * pass_flatness, 0.0, 0.82)
	var rg_damp_b: float = clampf(0.68 * pass_flatness, 0.0, 0.84)
	var rg_damp_c2: float = clampf(0.90 * pass_flatness, 0.0, 0.96)
	var rg_damp_c3: float = clampf(0.76 * pass_flatness, 0.0, 0.88)
	var rg_damp_c4: float = clampf(0.62 * pass_flatness, 0.0, 0.78)

	var w1: float = 1.0 - t2
	var w2: float = t2 * (1.0 - t3)
	var w3: float = t3 * (1.0 - t4)
	var w4: float = t4

	var bp: float = clampf((bld + 0.40) / 0.90, 0.0, 1.0)
	var rp: float = clampf((0.74 - sqrt(r * r + 0.14)) / 0.56, 0.0, 1.0)
	var pi: float = 0.62 + 0.72 * clampf((st + 0.40) / 0.80, 0.0, 1.0)
	var cd: float = 1.0 - (w2 * rg_damp_c2 + w3 * rg_damp_c3 + w4 * rg_damp_c4) * rg

	var bsa: float = (0.58 + 0.42 * bp) * (18.5 * cr * bh) * w2
	var bsb: float = (0.50 + 0.50 * rp) * (23.0 * cr * sc * bh) * w3
	var bsc: float = (0.48 + 0.34 * rp + 0.22 * bp) * (27.0 * cr * sc * bh) * w4
	var bast: float = (bsa + bsb + bsc) * cd * cm * pi

	var ma: float = w1 * (5.8 * hh) + w2 * (31.0 * hh) + w3 * (36.0 * hh * sc) + w4 * (40.0 * hh * sc)
	var macro_term: float = (1.0 - rg_damp_m * rg * t2) * (0.72 + 0.36 * pi * t2) * ma * m

	var ra: float = w2 * (16.5 * rs) + w3 * (22.5 * rs * sc) + w4 * (26.5 * rs * sc)
	var ridge_term: float = (0.35 + 0.65 * cm) * cd * ra * rp

	var ba: float = w2 * (5.2 * cr * bs) + w3 * (6.8 * cr * bs) + w4 * (7.8 * cr * sc * bs)
	var boulder_term: float = (1.0 - rg_damp_b * rg) * (0.45 + 0.55 * cm) * ba * bld

	var da: float = w1 * (1.10 * sr) + w2 * (1.25 * sr) + w3 * (1.60 * sr) + w4 * (1.85 * sr)
	var detail_term: float = da * d

	var canyon_term: float = 0.0
	if canyon_strength > 0.01 and t2 > 0.0001:
		var cn: float = noise_canyon.get_noise_2d(px, pz)
		var cw_in: float = 0.036 * canyon_width
		var cw_fade: float = maxf(0.02, 0.065 * canyon_width)
		var c_mask: float = 1.0 - clampf((absf(cn) - cw_in) / cw_fade, 0.0, 1.0)
		canyon_term = c_mask * (1.0 - t4 * 0.65) * (19.0 * canyon_strength) * t2 * maxf(0.0, 1.0 - sqrt(db * db + 16.0) / 36.0)

	var raw_surf: float = macro_term - bast - ridge_term - boulder_term + detail_term
	var surf: float = raw_surf / (1.0 + absf(raw_surf) / 76.0)
	return surf * calm + canyon_term + db


func eval_normal(x: float, y: float, z: float, eps: float = 0.65) -> Vector3:
	var dx: float = eval_sdf(x + eps, y, z) - eval_sdf(x - eps, y, z)
	var dy: float = eval_sdf(x, y + eps, z) - eval_sdf(x, y - eps, z)
	var dz: float = eval_sdf(x, y, z + eps) - eval_sdf(x, y, z - eps)
	var n := Vector3(dx, dy, dz)
	return n.normalized() if n.length_squared() > 1e-8 else Vector3.UP


# Live terrain property readout for the F4 Terrain Diagnostic Inspector HUD
func eval_debug_info(x: float, y: float, z: float) -> Dictionary:
	var t2: float = AscentMath.smoothstep_val(bounds.II - 5.0, bounds.II + 95.0, y)
	var t3: float = AscentMath.smoothstep_val(bounds.III - 24.0, bounds.III + 48.0, y)
	var t4: float = AscentMath.smoothstep_val(bounds.IV - 28.0, bounds.IV + 56.0, y)
	var bz: float = compute_base_z_core(y)
	var s_loc: float = compute_local_slope_s(y)
	var db: float = (z - bz) / sqrt(1.0 + s_loc * s_loc)
	var calm: float = clampf((sqrt(x * x + (z - _spawn_z) * (z - _spawn_z)) - 14.0) / 28.0, 0.0, 1.0)
	var rg: float = 0.0
	var zn: float = 0.0
	if t2 > 0.0001:
		var wx_n: float = noise_warp_x.get_noise_2d(x, z)
		var wz_n: float = noise_warp_y.get_noise_2d(x, z)
		var px: float = x + wx_n * (32.0 * warp_strength)
		var pz: float = z + wz_n * (32.0 * warp_strength)
		var reg_n: float = noise_region.get_noise_2d(x, z)
		var gentle_floor: float = 0.80 if (steepness <= 0.85 and cliff_coverage <= 0.80) else 0.0
		var rg_off: float = 0.06 - 0.28 * biome_balance + 0.16 * (pass_width - 1.0)
		var rg_lin: float = maxf(gentle_floor, clampf((reg_n + rg_off) / 0.44, 0.0, 1.0))
		rg = rg_lin * rg_lin * (3.0 - 2.0 * rg_lin)
		zn = noise_zone.get_noise_2d(px, pz)
	var cov_shift: float = 0.20 * (cliff_coverage - 1.0)
	var zn_base: float = -0.02 - cov_shift - 0.14 * biome_balance
	var cm_raw: float = clampf((zn - (zn_base + 0.22 * rg - t3 * 0.07 - t4 * 0.07)) / 0.72, 0.0, 1.0)
	var cm: float = cm_raw * cm_raw * (3.0 - 2.0 * cm_raw) * t2 * calm
	var sdf_val: float = eval_sdf(x, y, z)
	var n: Vector3 = eval_normal(x, y, z, 0.65)
	var slope_deg: float = rad_to_deg(acos(clampf(n.y, -1.0, 1.0)))
	var stage_num: int = 1
	if y >= bounds.IV:
		stage_num = 4
	elif y >= bounds.III:
		stage_num = 3
	elif y >= bounds.II:
		stage_num = 2
	return {
		"sdf": sdf_val,
		"db": db,
		"normal": n,
		"slope_deg": slope_deg,
		"overhang": n.y < 0.08,
		"cm": cm,
		"ip": rg * t2,
		"rg": rg,
		"cave": 0.0,
		"stage": stage_num,
	}


# High-precision downward SDF trace for exact (<4mm) prop, grass, and tree ground seating
func find_surface_y_at(x: float, z: float, y_hint: float = NAN) -> float:
	if not is_nan(y_hint):
		var h_hi: float = y_hint + 4.0
		var h_lo: float = y_hint - 4.0
		if eval_sdf(x, h_hi, z) > 0.0 and eval_sdf(x, h_lo, z) <= 0.0:
			for _bi_fast in 11:
				var mid_f: float = (h_lo + h_hi) * 0.5
				if eval_sdf(x, mid_f, z) <= 0.0:
					h_lo = mid_f
				else:
					h_hi = mid_f
				if h_hi - h_lo < 0.004:
					break
			return (h_lo + h_hi) * 0.5

	var by: float = compute_base_y(z) if is_nan(y_hint) else y_hint
	var y_hi: float = by + 95.0
	var y_lo: float = by - 95.0
	var y_cur: float = y_hi
	var prev_y: float = y_hi
	var prev_sdf: float = eval_sdf(x, y_hi, z)
	if prev_sdf <= 0.0:
		y_hi += 120.0
		prev_y = y_hi
		prev_sdf = eval_sdf(x, y_hi, z)
		y_cur = y_hi

	for _it in 96:
		var step: float = clampf(prev_sdf * 0.65, 1.5, 8.0)
		y_cur = prev_y - step
		if y_cur < y_lo:
			break
		var cur_sdf: float = eval_sdf(x, y_cur, z)
		if cur_sdf <= 0.0:
			var lo: float = y_cur
			var hi: float = prev_y
			for _bi in 14:
				var mid: float = (lo + hi) * 0.5
				if eval_sdf(x, mid, z) <= 0.0:
					lo = mid
				else:
					hi = mid
				if hi - lo < 0.004:
					break
			return (lo + hi) * 0.5
		prev_y = y_cur
		prev_sdf = cur_sdf
	return by


# High-precision -Z SDF trace from outside mountain to find outermost surface Z at altitude y
func find_surface_z_at(x: float, y: float) -> float:
	var bz: float = compute_base_z(y)
	var prev_z: float = bz + 120.0
	var prev_sdf: float = eval_sdf(x, y, prev_z)
	var z_min: float = bz - 120.0
	for _it in 96:
		var step: float = clampf(prev_sdf * 0.65, 1.5, 8.0)
		var z_cur: float = prev_z - step
		if z_cur < z_min:
			break
		var cur_sdf: float = eval_sdf(x, y, z_cur)
		if cur_sdf <= 0.0:
			var lo: float = z_cur
			var hi: float = prev_z
			for _bi in 14:
				var mid: float = (lo + hi) * 0.5
				if eval_sdf(x, y, mid) <= 0.0:
					lo = mid
				else:
					hi = mid
				if hi - lo < 0.004:
					break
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
			for _bi in 8:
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
