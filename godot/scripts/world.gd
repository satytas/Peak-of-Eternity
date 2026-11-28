@tool
class_name MountainWorld
extends Node3D

const CHUNK_COLS: int = 16
const DX: float = 2.5
const CHUNK_W: float = CHUNK_COLS * DX

const DY: float = 2.5
const ROWS_PER_BAND: int = 16
const BAND_H: float = DY * ROWS_PER_BAND
const MAX_IN_FLIGHT: int = 16
const CAVE_CELL_W: float = 140.0
const CAVE_CELL_H: float = 90.0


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


class ChunkData:
	var group: Node3D
	var heights: PackedFloat32Array
	var obstacles: Array[ObstacleData] = []
	var shelters: Array[ShelterData] = []


var settings: AscentSettings
var bounds: AscentSettings.StageBounds
var active_chunks: Dictionary = {}
var _fallback_z_cache: Dictionary = {}

var shared_materials: Array[ShaderMaterial] = []
var terrain_mat: ShaderMaterial
var boulder_mat: ShaderMaterial
var trunk_mat: ShaderMaterial
var pine_mat: ShaderMaterial
var ruin_mat: ShaderMaterial
var flag_mat: ShaderMaterial

var boulder_meshes: Array[ArrayMesh] = []
var trunk_mesh: ArrayMesh
var pine_foliage_mesh: ArrayMesh
var ruin_mesh: ArrayMesh
var flag_pole_mesh: ArrayMesh
var flag_pennant_mesh: ArrayMesh

var _terrain_shader: Shader
var _prop_shader: Shader

# Async background chunk generation via WorkerThreadPool (keyed by Vector2i to prevent stale backlog/gaps)
var _queue_mutex := Mutex.new()
var _in_flight: Dictionary = {}
var _pending_payloads: Dictionary = {}
var _active_task_ids: Array[int] = []
var _generation_id: int = 0
var _shutting_down: bool = false


func _ready() -> void:
	if Engine.is_editor_hint():
		_build_editor_preview()
	else:
		var old_preview := get_node_or_null("EditorPreview")
		if old_preview != null:
			old_preview.queue_free()


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return
	_shutting_down = true
	for tid in _active_task_ids:
		if not WorkerThreadPool.is_task_completed(tid):
			WorkerThreadPool.wait_for_task_completion(tid)
	_active_task_ids.clear()


func _init_resources() -> void:
	if terrain_mat != null:
		return

	_terrain_shader = load("res://scripts/shaders/mountain_curve_fog.gdshader")
	_prop_shader = load("res://scripts/shaders/prop_curve_fog.gdshader")

	terrain_mat = ShaderMaterial.new()
	terrain_mat.shader = _terrain_shader

	boulder_mat = _make_prop_mat(Color.html("#5e6570"), 0.92, 0.0)
	trunk_mat = _make_prop_mat(Color.html("#3b2c22"), 0.95, 0.0)
	pine_mat = _make_prop_mat(Color.html("#1b3b28"), 0.90, 0.0)
	ruin_mat = _make_prop_mat(Color.html("#363c48"), 0.86, 0.0)
	flag_mat = _make_prop_mat(Color.html("#b8332a"), 0.80, 0.0)

	shared_materials = [
		terrain_mat,
		boulder_mat,
		trunk_mat,
		pine_mat,
		ruin_mat,
		flag_mat,
	]

	boulder_meshes = [
		AscentPropMeshes.build_boulder_mesh(0),
		AscentPropMeshes.build_boulder_mesh(1),
		AscentPropMeshes.build_boulder_mesh(2),
	]
	trunk_mesh = AscentPropMeshes.build_pine_trunk_mesh()
	pine_foliage_mesh = AscentPropMeshes.build_pine_foliage_mesh(false)
	ruin_mesh = AscentPropMeshes.build_monolith_mesh()
	flag_pole_mesh = AscentPropMeshes.build_flag_pole_mesh()
	flag_pennant_mesh = AscentPropMeshes.build_flag_pennant_mesh()


func _build_editor_preview() -> void:
	var old := get_node_or_null("EditorPreview")
	if old != null:
		old.queue_free()

	var preview_settings := AscentSettings.new()
	var preview_bounds: AscentSettings.StageBounds = preview_settings.get_stage_bounds()
	_init_resources()

	# Keep editor lighting & fog neutral without shader curve distortion
	for mat in shared_materials:
		mat.set_shader_parameter("u_cam_pos", Vector3(0.0, 5.0, -15.0))
		mat.set_shader_parameter("u_cam_right", Vector2(1.0, 0.0))
		mat.set_shader_parameter("u_cam_fwd", Vector2(0.0, -1.0))
		mat.set_shader_parameter("u_side_fog_strength", 0.0)
		mat.set_shader_parameter("u_curve_amount", 0.0)
		mat.set_shader_parameter("u_fog_density", 0.0028)
		mat.set_shader_parameter("u_fog_color", Color.html("#9ab8d4"))

	var preview_root := Node3D.new()
	preview_root.name = "EditorPreview"
	add_child(preview_root)

	for band in range(-1, 3):
		for cx in range(-2, 3):
			var payload: Dictionary = _build_chunk_payload(
				cx,
				band,
				0,
				preview_settings.overall_steepness,
				preview_settings.cliff_coverage,
				preview_settings.pass_width,
				preview_settings.cliff_relief,
				preview_bounds
			)
			var group: Node3D = _build_chunk_node_from_payload(payload)
			preview_root.add_child(group)


func setup(initial_settings: AscentSettings) -> void:
	var old := get_node_or_null("EditorPreview")
	if old != null:
		old.queue_free()

	settings = initial_settings.clone()
	bounds = settings.get_stage_bounds()
	_init_resources()


func _make_prop_mat(col: Color, rough: float, metal: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _prop_shader
	mat.set_shader_parameter("u_albedo", col)
	mat.set_shader_parameter("u_roughness", rough)
	mat.set_shader_parameter("u_metallic", metal)
	return mat


func get_bounds() -> AscentSettings.StageBounds:
	return bounds


static func compute_base_mountain_z(y: float, overall_steepness: float, b: AscentSettings.StageBounds) -> float:
	var inv_steep: float = 1.0 / maxf(0.45, overall_steepness)
	var s1: float = 4.65 * inv_steep
	var s2: float = 2.35 * inv_steep
	var s3: float = 1.78 * inv_steep
	var s4: float = 1.38 * inv_steep

	if y <= 0.0:
		return -y * 6.0 * inv_steep
	if y <= b.II:
		return -y * s1
	var z2: float = -b.II * s1
	if y <= b.III:
		return z2 - (y - b.II) * s2
	var z3: float = z2 - (b.III - b.II) * s2
	if y <= b.IV:
		return z3 - (y - b.III) * s3
	var z4: float = z3 - (b.IV - b.III) * s3
	return z4 - (y - b.IV) * s4


static func _cell_randf(cx: int, cy: int, salt: int) -> float:
	var h: int = (cx * 374761393 + cy * 668265263 + salt * 1442695041) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	h = h ^ (h >> 16)
	return float(h & 0xffffff) / 16777215.0


static func compute_cave_spec_for_cell(cell_x: int, cell_y: int, b: AscentSettings.StageBounds) -> Dictionary:
	if _cell_randf(cell_x, cell_y, 1) > 0.68:
		return {}
	var cx: float = (float(cell_x) + lerpf(0.26, 0.74, _cell_randf(cell_x, cell_y, 2))) * CAVE_CELL_W
	var cy: float = (float(cell_y) + lerpf(0.26, 0.74, _cell_randf(cell_x, cell_y, 3))) * CAVE_CELL_H
	if cy < b.III - 24.0:
		return {}
	var cave_type: int = 0 if _cell_randf(cell_x, cell_y, 4) < 0.52 else 1
	var rx: float = lerpf(5.8, 8.8, _cell_randf(cell_x, cell_y, 5)) if cave_type == 0 else lerpf(6.4, 9.6, _cell_randf(cell_x, cell_y, 5))
	var ry: float = lerpf(4.0, 5.8, _cell_randf(cell_x, cell_y, 6)) if cave_type == 0 else lerpf(4.2, 5.6, _cell_randf(cell_x, cell_y, 6))
	var recess: float = lerpf(6.5, 9.8, _cell_randf(cell_x, cell_y, 7)) if cave_type == 0 else lerpf(2.8, 4.2, _cell_randf(cell_x, cell_y, 7))
	var hood_protrude: float = lerpf(2.2, 3.8, _cell_randf(cell_x, cell_y, 8)) if cave_type == 0 else lerpf(5.0, 7.6, _cell_randf(cell_x, cell_y, 8))
	var yaw: float = (_cell_randf(cell_x, cell_y, 9) - 0.5) * 0.50
	var seed_v: float = float(cell_x * 73 + cell_y * 211) * 0.37 + _cell_randf(cell_x, cell_y, 10) * 19.0
	return {
		"cx": cx,
		"cy": cy,
		"cave_type": cave_type,
		"rx": rx,
		"ry": ry,
		"recess": recess,
		"hood_protrude": hood_protrude,
		"yaw": yaw,
		"seed_v": seed_v,
	}


static func compute_cave_carve_at(x: float, y: float, b: AscentSettings.StageBounds) -> Vector2:
	if y < b.III - 30.0:
		return Vector2.ZERO
	var cell_x: int = floori(x / CAVE_CELL_W)
	var cell_y: int = floori(y / CAVE_CELL_H)
	if _cell_randf(cell_x, cell_y, 1) > 0.68:
		return Vector2.ZERO
	var cx: float = (float(cell_x) + lerpf(0.26, 0.74, _cell_randf(cell_x, cell_y, 2))) * CAVE_CELL_W
	var cy: float = (float(cell_y) + lerpf(0.26, 0.74, _cell_randf(cell_x, cell_y, 3))) * CAVE_CELL_H
	if cy < b.III - 24.0:
		return Vector2.ZERO
	var cave_type: int = 0 if _cell_randf(cell_x, cell_y, 4) < 0.52 else 1
	var rx: float = lerpf(5.8, 8.8, _cell_randf(cell_x, cell_y, 5)) if cave_type == 0 else lerpf(6.4, 9.6, _cell_randf(cell_x, cell_y, 5))
	var ry: float = lerpf(4.0, 5.8, _cell_randf(cell_x, cell_y, 6)) if cave_type == 0 else lerpf(4.2, 5.6, _cell_randf(cell_x, cell_y, 6))
	var dx_c: float = x - cx
	var dy_c: float = y - cy
	var carve_rx: float = rx * 1.15
	if absf(dx_c) >= carve_rx or dy_c <= -3.2 or dy_c >= ry * 1.12:
		return Vector2.ZERO
	var recess: float = lerpf(6.5, 9.8, _cell_randf(cell_x, cell_y, 7)) if cave_type == 0 else lerpf(2.8, 4.2, _cell_randf(cell_x, cell_y, 7))
	var seed_v: float = float(cell_x * 73 + cell_y * 211) * 0.37 + _cell_randf(cell_x, cell_y, 10) * 19.0
	var mx: float = AscentMath.smoothstep_val(1.0, 0.22, absf(dx_c) / carve_rx)
	var my: float = AscentMath.smoothstep_val(-3.2, -0.3, dy_c) * AscentMath.smoothstep_val(ry * 1.12, ry * 0.42, dy_c)
	var carve_w: float = mx * my
	var rock_jit: float = (AscentMath.fbm3d(x * 0.22 + seed_v, y * 0.22, 3.1, 2) - 0.5) * 1.2
	return Vector2(carve_w * (recess + rock_jit * 0.55), carve_w)


static func compute_mountain_z(
	x: float,
	y: float,
	overall_steepness: float,
	cliff_coverage: float,
	pass_width: float,
	cliff_relief: float,
	b: AscentSettings.StageBounds
) -> float:
	var base_z: float = compute_base_mountain_z(y, overall_steepness, b)
	var wz: float = base_z * 0.30

	var t2: float = AscentMath.smoothstep_val(b.II - 10.0, b.II + 28.0, y)
	var t3: float = AscentMath.smoothstep_val(b.III - 16.0, b.III + 38.0, y)
	var t4: float = AscentMath.smoothstep_val(b.IV - 20.0, b.IV + 50.0, y)

	var spawn_calm: float = AscentMath.smoothstep_val(14.0, 34.0, hypotf(x, y - 4.0))

	var warp_macro_x: float = (AscentMath.fbm3d(x * 0.0036 + 3.1, y * 0.0036 + 7.4, wz * 0.0028 + 1.2, 2) - 0.5) * 52.0
	var warp_macro_y: float = (AscentMath.fbm3d(x * 0.0036 - 4.8, y * 0.0036 + 2.1, wz * 0.0028 + 5.7, 2) - 0.5) * 40.0
	var warp_fine_x: float = (AscentMath.fbm3d(x * 0.012 + 9.2, y * 0.012 - 3.4, wz * 0.008 + 2.1, 2) - 0.5) * 14.0
	var warp_fine_y: float = (AscentMath.fbm3d(x * 0.012 - 6.7, y * 0.012 + 8.3, wz * 0.008 - 4.4, 2) - 0.5) * 12.0

	var px: float = x + warp_macro_x + warp_fine_x
	var py: float = y + warp_macro_y + warp_fine_y

	var macro: float = (AscentMath.fbm3d(x * 0.0034 + 5.1, y * 0.0036, wz * 0.0034 - 2.3, 3) - 0.5) * (68.0 + t2 * 36.0 + t3 * 22.0 + t4 * 16.0)

	var zone_broad: float = AscentMath.fbm3d(px * 0.0052 + 11.4, py * 0.0058 - 5.2, wz * 0.0032 + 3.1, 3)
	var zone_medium: float = AscentMath.fbm3d(px * 0.0135 - 7.3, py * 0.0145 + 4.9, wz * 0.0065 - 1.8, 2)
	var zone_mix: float = zone_broad * 0.58 + zone_medium * 0.42

	var pass_noise: float = AscentMath.fbm3d((x + warp_macro_x) * 0.0050 + 17.3, (y + warp_macro_y) * 0.0042 - 9.1, 2.4, 2)
	var pass_half: float = 0.044 * pass_width
	var in_pass: float = 1.0 - AscentMath.smoothstep_val(pass_half * 0.35, pass_half * 1.45, absf(pass_noise - 0.5))

	var raw_coverage: float = clampf((0.20 + 0.32 * t2 + 0.18 * t3 + 0.14 * t4) * cliff_coverage, 0.08, 0.94)
	var cliff_thresh: float = 0.67 - raw_coverage * 0.36
	var cliff_mask: float = AscentMath.smoothstep_val(cliff_thresh - 0.105, cliff_thresh + 0.115, zone_mix) * (1.0 - in_pass * 0.90) * spawn_calm

	var height_var: float = AscentMath.smoothstep_val(0.20, 0.80, AscentMath.fbm3d(px * 0.0054 - 8.2, py * 0.0054 + 6.7, 4.5, 2))
	var patch_intensity: float = 0.45 + height_var * 1.25

	var style_var: float = AscentMath.fbm3d(px * 0.0055 + 19.1, py * 0.0055 - 12.4, 7.2, 2)
	var skew_dir: float = (AscentMath.fbm3d(px * 0.0042 - 3.9, py * 0.0042 + 14.2, 2.8, 2) - 0.5) * 2.0

	var ridge_primary: float = minf(0.84, AscentMath.ridged_fbm3d(px * 0.0102 - 3.7, py * 0.0122, wz * 0.0085 + 8.4, 3))
	var boulder_mass: float = AscentMath.smoothstep_val(0.26, 0.74, AscentMath.fbm3d(px * 0.025 + 3.2, py * 0.026 - 5.1, wz * 0.020, 2))
	var boulder_facet: float = AscentMath.fbm3d(px * 0.044 - 1.7, py * 0.044 + 6.4, wz * 0.036, 2)
	var ridge_diagonal: float = minf(
		0.82,
		AscentMath.ridged_fbm3d(
			(px + py * skew_dir * 0.55) * 0.014 + 2.4,
			(py - px * skew_dir * 0.45) * 0.016 - 6.1,
			wz * 0.012 + 3.9,
			2
		)
	)

	var pass_damp: float = 1.0 - in_pass * 0.65
	var spurs: float = ridge_primary * (17.0 + t2 * 18.0 + t3 * 13.0 + t4 * 10.0) * (0.62 + cliff_mask * 0.78) * pass_damp

	var crag_tier: float = AscentMath.smoothstep_val(0.28, 0.76, zone_medium) * 0.70 + boulder_mass * 0.72
	var rib_profile: float = 0.35 + ridge_primary * 0.72 + ridge_diagonal * 0.55
	var boulder_profile: float = 0.38 + boulder_mass * 0.85 + (boulder_facet - 0.5) * 0.60

	var w_tier: float = AscentMath.smoothstep_val(0.55, 0.25, style_var)
	var w_boulder: float = AscentMath.smoothstep_val(0.45, 0.75, style_var)
	var w_rib: float = maxf(0.0, 1.0 - w_tier - w_boulder)
	var patch_profile: float = crag_tier * w_tier + rib_profile * w_rib + boulder_profile * w_boulder

	var stage_relief: float = (0.52 + 0.52 * t2 + 0.34 * t3 + 0.26 * t4) * cliff_relief
	var raw_bastion: float = cliff_mask * stage_relief * patch_intensity * 18.5 * patch_profile
	var bastion_z: float = 32.0 * tanh(raw_bastion / 32.0)

	var pass_carve: float = in_pass * (5.0 + t2 * 4.5 + t3 * 3.5) * spawn_calm

	var boulder_surface: float = (boulder_facet - 0.5) * 6.4 + (boulder_mass - 0.5) * 4.2
	var fine: float = ((AscentMath.fbm3d(x * 0.032 + 2.2, y * 0.032, wz * 0.032 + 6.1, 2) - 0.5) * 3.0 + boulder_surface * cliff_mask) * (0.55 + 0.55 * cliff_mask)
	var cave_carve: float = compute_cave_carve_at(x, y, b).x

	return base_z + macro + spurs + bastion_z - pass_carve + fine - cave_carve


static func compute_ice_factor(x: float, y: float, overall_steepness: float, b: AscentSettings.StageBounds) -> float:
	if y < b.III + 4.0:
		return 0.0
	var wz: float = compute_base_mountain_z(y, overall_steepness, b) * 0.35
	var ice_noise: float = AscentMath.fbm3d(x * 0.015 + 14.2, y * 0.015, wz * 0.015 - 7.1, 2)
	var thresh: float = 0.58 if y < b.IV else 0.52
	return AscentMath.smoothstep_val(thresh - 0.04, thresh + 0.05, ice_noise) * AscentMath.smoothstep_val(b.III + 4.0, b.III + 38.0, y)


static func compute_vertex_color(
	x: float,
	y: float,
	z: float,
	z_below: float,
	overall_steepness: float,
	b: AscentSettings.StageBounds
) -> Color:
	var wz: float = compute_base_mountain_z(y, overall_steepness, b) * 0.35
	var patch: float = AscentMath.fbm3d(x * 0.025, y * 0.025, wz * 0.025, 2)
	var clump: float = AscentMath.fbm3d(x * 0.032 - 6.3, y * 0.032 + 1.9, wz * 0.022, 2)
	var grain: float = AscentMath.fbm3d(x * 0.090 + 2.7, y * 0.090 - 4.1, wz * 0.06, 2)
	var strata: float = AscentMath.fbm3d(x * 0.008 - 2.1, y * 0.045 + 3.7, wz * 0.008, 2)
	var dz: float = z_below - z
	var flat_factor: float = clampf(dz / (DY * 1.65), 0.0, 1.0)

	var rock_grain: float = (grain - 0.5) * 0.032 + (clump - 0.5) * 0.024
	var steep_dark: float = 0.042 + strata * 0.032 + patch * 0.024 + rock_grain
	var scree_light: float = 0.092 + patch * 0.046 + strata * 0.018 + rock_grain
	var rock_r: float = maxf(0.025, steep_dark + (scree_light - steep_dark) * flat_factor)
	var rock_g: float = rock_r * 1.01 + 0.003
	var rock_b: float = rock_r * 1.06 + 0.006

	var macro_meander: float = (AscentMath.fbm3d(x * 0.0055 + 3.1, y * 0.0065 - 1.7, 1.4, 3) - 0.5) * 145.0
	var soil_y: float = y + macro_meander + (clump - 0.5) * 28.0 + (grain - 0.5) * 12.0

	var grass_zone: float = 1.0 - AscentMath.smoothstep_val(b.II - 32.0, b.II + 20.0, soil_y)
	var meadow_score: float = grass_zone * 0.72 + clump * 0.20 + grain * 0.14 + (flat_factor - 0.45) * 0.24
	var grass_weight: float = AscentMath.smoothstep_val(0.26, 0.76, meadow_score) * AscentMath.smoothstep_val(0.30, 0.68, flat_factor)

	var dirt_allowed: float = AscentMath.smoothstep_val(b.II - 38.0, b.II - 18.0, y)
	var dirt_band_in: float = AscentMath.smoothstep_val(b.II - 36.0, b.II - 2.0, soil_y)
	var dirt_band_out: float = 1.0 - AscentMath.smoothstep_val(b.II + 10.0, b.II + 58.0, soil_y)
	var soil_score: float = dirt_band_in * dirt_band_out * 0.72 + clump * 0.22 + grain * 0.14 + (1.0 - grass_weight) * 0.12
	var dirt_weight: float = AscentMath.smoothstep_val(0.30, 0.78, soil_score) * dirt_allowed * AscentMath.smoothstep_val(0.22, 0.66, flat_factor) * (1.0 - grass_weight * 0.86)

	var grass_r: float = 0.068 + patch * 0.032 + (grain - 0.5) * 0.016
	var grass_g: float = 0.245 + patch * 0.085 + (grain - 0.5) * 0.030
	var grass_b: float = 0.068 + patch * 0.028

	var dirt_r: float = 0.155 + patch * 0.052 + (grain - 0.5) * 0.024
	var dirt_g: float = 0.088 + patch * 0.032 + (grain - 0.5) * 0.014
	var dirt_b: float = 0.040 + patch * 0.016

	var cr: float = rock_r + (dirt_r - rock_r) * dirt_weight
	var cg: float = rock_g + (dirt_g - rock_g) * dirt_weight
	var cb: float = rock_b + (dirt_b - rock_b) * dirt_weight

	cr = cr + (grass_r - cr) * grass_weight
	cg = cg + (grass_g - cg) * grass_weight
	cb = cb + (grass_b - cb) * grass_weight

	var snow_warp_large: float = (AscentMath.fbm3d(x * 0.0046 + 4.2, y * 0.0052 - 8.1, 2.3, 3) - 0.5) * 195.0
	var snow_warp_med: float = (AscentMath.fbm3d(x * 0.016 - 3.1, y * 0.016 + 5.7, 6.1, 2) - 0.5) * 76.0
	var snow_drift_patch: float = AscentMath.smoothstep_val(0.35, 0.65, AscentMath.fbm3d(x * 0.011 + 7.1, y * 0.011 + 1.9, 3.3, 2))
	var snow_y: float = y + snow_warp_large + snow_warp_med + (flat_factor - 0.5) * 16.0
	var snow_allowed: float = AscentMath.smoothstep_val(b.III - 34.0, b.III - 4.0, y)
	var snow_blend_start: float = b.III - 44.0
	var snow_blend_end: float = b.III + 105.0

	var fr: float = cr
	var fg: float = cg
	var fb: float = cb

	if snow_y > snow_blend_start and snow_allowed > 0.001:
		var alt_snow: float = AscentMath.smoothstep_val(snow_blend_start, snow_blend_end, snow_y) * snow_allowed
		var snow_slope_hold: float = AscentMath.smoothstep_val(0.24, 0.78, flat_factor)
		var drift_mod: float = 0.45 + 0.55 * snow_drift_patch
		var snow_mix: float = clampf(alt_snow * drift_mod * (0.04 + snow_slope_hold * 0.94) * (0.76 + patch * 0.40), 0.0, 1.0)
		fr = cr + (0.88 - cr) * snow_mix
		fg = cg + (0.92 - cg) * snow_mix
		fb = cb + (0.97 - cb) * snow_mix

	var cave_interior: float = AscentMath.smoothstep_val(0.18, 0.65, compute_cave_carve_at(x, y, b).y)
	var ice: float = compute_ice_factor(x, y, overall_steepness, b) * maxf(0.0, 1.0 - flat_factor * 1.15) * (1.0 - cave_interior)
	if ice > 0.01:
		fr = fr + (0.24 + patch * 0.08 - fr) * ice
		fg = fg + (0.52 + patch * 0.10 - fg) * ice
		fb = fb + (0.80 + patch * 0.08 - fb) * ice

	if cave_interior > 0.01:
		var cave_granite: float = 0.042 + grain * 0.018
		fr = lerpf(fr, cave_granite, cave_interior)
		fg = lerpf(fg, cave_granite * 1.06, cave_interior)
		fb = lerpf(fb, cave_granite * 1.20, cave_interior)

	return Color(fr, fg, fb, 1.0)


func get_mountain_z_at(x: float, y: float) -> float:
	return compute_mountain_z(
		x,
		y,
		settings.overall_steepness,
		settings.cliff_coverage,
		settings.pass_width,
		settings.cliff_relief,
		bounds
	)


func get_ice_factor_at(x: float, y: float) -> float:
	return compute_ice_factor(x, y, settings.overall_steepness, bounds)


# O(1) cached grid vertex lookup for frame-rate-independent collision & physics
func get_grid_z(col_idx: int, row_idx: int) -> float:
	var cx: int = floori(float(col_idx) / float(CHUNK_COLS))
	var bi: int = floori(float(row_idx) / float(ROWS_PER_BAND))
	var key := Vector2i(cx, bi)
	if active_chunks.has(key):
		var lc: int = col_idx - cx * CHUNK_COLS
		var lr: int = row_idx - bi * ROWS_PER_BAND
		var ch: ChunkData = active_chunks[key]
		return ch.heights[lr * (CHUNK_COLS + 1) + lc]

	var grid_key := Vector2i(col_idx, row_idx)
	if _fallback_z_cache.has(grid_key):
		return float(_fallback_z_cache[grid_key])

	var val: float = get_mountain_z_at(float(col_idx) * DX, float(row_idx) * DY)
	if _fallback_z_cache.size() > 2048:
		_fallback_z_cache.clear()
	_fallback_z_cache[grid_key] = val
	return val


func _sample_local_6x6(base_c: int, base_r: int) -> PackedFloat32Array:
	var zs := PackedFloat32Array()
	zs.resize(36)
	var idx: int = 0
	for dr in range(-2, 4):
		var r: int = base_r + dr
		for dc in range(-2, 4):
			zs[idx] = get_grid_z(base_c + dc, r)
			idx += 1
	return zs


func update_settings(next: AscentSettings, rebuild: bool, px: float, py: float) -> void:
	settings = next.clone()
	bounds = settings.get_stage_bounds()
	if rebuild:
		rebuild_all_chunks(px, py)


func rebuild_all_chunks(px: float, py: float) -> void:
	_queue_mutex.lock()
	_generation_id += 1
	_in_flight.clear()
	_pending_payloads.clear()
	_queue_mutex.unlock()

	_fallback_z_cache.clear()
	for key in active_chunks.keys():
		var data: ChunkData = active_chunks[key]
		data.group.queue_free()
	active_chunks.clear()
	update_streaming_chunks(px, py, true, 16)


static func _build_chunk_payload(
	chunk_x: int,
	band_idx: int,
	gen_id: int,
	steepness: float,
	cliff_cov: float,
	pass_w: float,
	cliff_rel: float,
	b: AscentSettings.StageBounds
) -> Dictionary:
	var x_start: float = float(chunk_x) * CHUNK_W
	var y_start: float = float(band_idx) * BAND_H
	var key := Vector2i(chunk_x, band_idx)

	var row_stride: int = CHUNK_COLS + 1
	var ext_rows: int = ROWS_PER_BAND + 2
	var ext_z := PackedFloat32Array()
	ext_z.resize(ext_rows * row_stride)

	for er in ext_rows:
		var wy: float = y_start + float(er - 1) * DY
		var base_er: int = er * row_stride
		for c in row_stride:
			var wx: float = x_start + float(c) * DX
			ext_z[base_er + c] = compute_mountain_z(wx, wy, steepness, cliff_cov, pass_w, cliff_rel, b)

	var heights := PackedFloat32Array()
	heights.resize((ROWS_PER_BAND + 1) * row_stride)
	var grid_p := PackedVector3Array()
	grid_p.resize((ROWS_PER_BAND + 1) * row_stride)
	var grid_c := PackedColorArray()
	grid_c.resize((ROWS_PER_BAND + 1) * row_stride)

	for r in ROWS_PER_BAND + 1:
		var wy: float = y_start + float(r) * DY
		var row_base: int = r * row_stride
		var cur_er_base: int = (r + 1) * row_stride
		var prev_er_base: int = r * row_stride
		for c in row_stride:
			var wx: float = x_start + float(c) * DX
			var wz: float = ext_z[cur_er_base + c]
			var z_below: float = ext_z[prev_er_base + c]
			var g_idx: int = row_base + c
			heights[g_idx] = wz
			grid_p[g_idx] = Vector3(wx, wy, wz)
			grid_c[g_idx] = compute_vertex_color(wx, wy, wz, z_below, steepness, b)

	var vert_count: int = ROWS_PER_BAND * CHUNK_COLS * 6
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	verts.resize(vert_count)
	normals.resize(vert_count)
	colors.resize(vert_count)

	var idx: int = 0
	for r in ROWS_PER_BAND:
		var r0_base: int = r * row_stride
		var r1_base: int = (r + 1) * row_stride
		for c in CHUNK_COLS:
			var p00: Vector3 = grid_p[r0_base + c]
			var p10: Vector3 = grid_p[r0_base + c + 1]
			var p01: Vector3 = grid_p[r1_base + c]
			var p11: Vector3 = grid_p[r1_base + c + 1]
			var c00: Color = grid_c[r0_base + c]
			var c10: Color = grid_c[r0_base + c + 1]
			var c01: Color = grid_c[r1_base + c]
			var c11: Color = grid_c[r1_base + c + 1]

			var n1: Vector3 = (p10 - p00).cross(p01 - p00).normalized()
			verts[idx] = p00
			normals[idx] = n1
			colors[idx] = c00
			idx += 1
			verts[idx] = p01
			normals[idx] = n1
			colors[idx] = c01
			idx += 1
			verts[idx] = p10
			normals[idx] = n1
			colors[idx] = c10
			idx += 1

			var n2: Vector3 = (p11 - p10).cross(p01 - p10).normalized()
			verts[idx] = p10
			normals[idx] = n2
			colors[idx] = c10
			idx += 1
			verts[idx] = p01
			normals[idx] = n2
			colors[idx] = c01
			idx += 1
			verts[idx] = p11
			normals[idx] = n2
			colors[idx] = c11
			idx += 1

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(chunk_x * 31337 + 13, band_idx * 7919 + 7))
	var spawn_z: float = compute_mountain_z(0.0, 4.0, steepness, cliff_cov, pass_w, cliff_rel, b)

	var obstacles: Array[ObstacleData] = []
	var shelters: Array[ShelterData] = []
	var tree_xforms: Array[Transform3D] = []
	var boulders: Array[Dictionary] = []
	var caves: Array[Dictionary] = []
	var flags: Array[Dictionary] = []
	var ruins: Array[Dictionary] = []

	# Multi-tiered Alpine Pine Trees batched via MultiMesh transforms
	if y_start >= -80.0 and y_start < b.II + 28.0:
		for _i in 16:
			var tx: float = x_start + rng.randf() * CHUNK_W
			var ty: float = y_start + rng.randf() * BAND_H
			var tree_warp: float = (AscentMath.fbm3d(tx * 0.0058 + 3.1, ty * 0.0068 - 1.7, 1.4, 3) - 0.5) * 115.0
			var tree_prob: float = 1.0 - AscentMath.smoothstep_val(b.II - 24.0, b.II + 8.0, ty + tree_warp)
			if rng.randf() > tree_prob:
				continue
			var z_cur: float = compute_mountain_z(tx, ty, steepness, cliff_cov, pass_w, cliff_rel, b)
			var z_next: float = compute_mountain_z(tx, ty + 2.0, steepness, cliff_cov, pass_w, cliff_rel, b)
			if z_cur - z_next < 2.1:
				continue
			if hypotf(tx, z_cur - spawn_z) < 18.0:
				continue

			var sc: float = (0.95 + rng.randf() * 1.15) * (0.68 + 0.32 * tree_prob)
			var rot_y: float = rng.randf() * TAU
			var tree_basis := Basis(Vector3.UP, rot_y).scaled(Vector3(sc, sc * (0.92 + rng.randf() * 0.16), sc))
			tree_xforms.append(Transform3D(tree_basis, Vector3(tx, ty - 0.15 * sc, z_cur)))
			obstacles.append(ObstacleData.new(tx, ty, z_cur, 0.45 * sc, ty + 6.2 * sc))

	# Large faceted granite boulders (embedded firmly into slope)
	if y_start >= -40.0 and rng.randf() < 0.32:
		var bx: float = x_start + rng.randf() * CHUNK_W
		var by: float = y_start + rng.randf() * BAND_H
		var z_cur: float = compute_mountain_z(bx, by, steepness, cliff_cov, pass_w, cliff_rel, b)
		var z_next: float = compute_mountain_z(bx, by + 1.5, steepness, cliff_cov, pass_w, cliff_rel, b)
		if z_cur - z_next >= 1.3 and hypotf(bx, z_cur - spawn_z) >= 16.0:
			var rad: float = 1.9 + rng.randf() * 2.4
			boulders.append({
				"variant": rng.randi_range(0, 2),
				"pos": Vector3(bx, by - rad * 0.16, z_cur - rad * 0.22),
				"scale": Vector3(rad * (0.9 + rng.randf() * 0.5), rad * (0.68 + rng.randf() * 0.35), rad * (0.9 + rng.randf() * 0.5)),
				"rot": Vector3((rng.randf() - 0.5) * 0.5, rng.randf() * TAU, (rng.randf() - 0.5) * 0.5),
			})
			obstacles.append(ObstacleData.new(bx, by, z_cur, rad * 0.85, by + rad * 0.65))

	# Sparse, spacious terrain-carved caves & rock bulges (deterministic macro-grid, Stage III+)
	var min_cx_cell: int = floori(x_start / CAVE_CELL_W)
	var max_cx_cell: int = floori((x_start + CHUNK_W) / CAVE_CELL_W)
	var min_cy_cell: int = floori(y_start / CAVE_CELL_H)
	var max_cy_cell: int = floori((y_start + BAND_H) / CAVE_CELL_H)
	for ccx in range(min_cx_cell, max_cx_cell + 1):
		for ccy in range(min_cy_cell, max_cy_cell + 1):
			var spec: Dictionary = compute_cave_spec_for_cell(ccx, ccy, b)
			if spec.is_empty():
				continue
			var sx: float = float(spec["cx"])
			var sy: float = float(spec["cy"])
			if sx < x_start or sx >= x_start + CHUNK_W or sy < y_start or sy >= y_start + BAND_H:
				continue

			var cave_type: int = int(spec["cave_type"])
			var rx: float = float(spec["rx"])
			var ry: float = float(spec["ry"])
			var recess: float = float(spec["recess"])
			var hood_protrude: float = float(spec["hood_protrude"])
			var yaw_off: float = float(spec["yaw"])
			var seed_v: float = float(spec["seed_v"])

			var z_carved: float = compute_mountain_z(sx, sy, steepness, cliff_cov, pass_w, cliff_rel, b)
			var carve_here: float = compute_cave_carve_at(sx, sy, b).x
			var sz_surface: float = z_carved + carve_here

			var z_fn := func(wx: float, wy: float) -> float:
				return compute_mountain_z(wx, wy, steepness, cliff_cov, pass_w, cliff_rel, b)
			var col_fn := func(wx: float, wy: float, wz: float, zb: float) -> Color:
				return compute_vertex_color(wx, wy, wz, zb, steepness, b)

			var cave_arrays: Dictionary = AscentPropMeshes.build_terrain_cave_arrays(
				sx, sy, sz_surface, yaw_off, rx, ry, recess, hood_protrude, cave_type, seed_v, z_fn, col_fn
			)
			caves.append({
				"pos": Vector3(sx, sy, sz_surface),
				"verts": cave_arrays["verts"],
				"normals": cave_arrays["normals"],
				"colors": cave_arrays["colors"],
			})

			var cos_y: float = cos(yaw_off)
			var sin_y: float = sin(yaw_off)
			for wall in [
				Vector3(-rx * 0.96, hood_protrude * 0.25, rx * 0.28),
				Vector3(rx * 0.96, hood_protrude * 0.25, rx * 0.28),
			]:
				var rx_w: float = wall.x * cos_y + wall.y * sin_y
				var rz_w: float = -wall.x * sin_y + wall.y * cos_y
				obstacles.append(ObstacleData.new(sx + rx_w, sy, sz_surface + rz_w, wall.z, sy + ry * 0.95))

			var shelter_z: float = z_carved + hood_protrude * 0.22 + recess * 0.14
			shelters.append(ShelterData.new(sx, sy, shelter_z, maxf(5.5, rx * 0.98)))

	# Expedition marker flags
	if y_start >= b.II + 20.0 and y_start < b.IV and rng.randf() < 0.14:
		var fx: float = x_start + rng.randf() * CHUNK_W
		var fy: float = y_start + rng.randf() * BAND_H
		var fz: float = compute_mountain_z(fx, fy, steepness, cliff_cov, pass_w, cliff_rel, b)
		flags.append({"fx": fx, "fy": fy, "fz": fz, "rz": (rng.randf() - 0.5) * 0.2, "ry": rng.randf() * TAU})

	# High-altitude monoliths / ruins (probed & extended downward until 100% of base is buried in solid ground)
	if y_start >= b.IV + 20.0 and rng.randf() < 0.075:
		var rx_ruin: float = x_start + rng.randf() * CHUNK_W
		var ry_ruin: float = y_start + rng.randf() * BAND_H
		var rz_ruin: float = compute_mountain_z(rx_ruin, ry_ruin, steepness, cliff_cov, pass_w, cliff_rel, b)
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
				var gz: float = compute_mountain_z(pt_x, test_y, steepness, cliff_cov, pass_w, cliff_rel, b)
				if pt_z > gz - 0.55:
					ok = false
					break
			if ok:
				fully_buried = true
				break

		if fully_buried:
			var total_h: float = visible_h + embed_depth
			ruins.append({
				"pos": Vector3(rx_ruin, ry_ruin - embed_depth, rz_base),
				"scale": Vector3(w_scale, total_h, w_scale),
				"rot": Vector3((rng.randf() - 0.5) * 0.08, rng.randf() * TAU, (rng.randf() - 0.5) * 0.08),
			})
			obstacles.append(ObstacleData.new(rx_ruin, ry_ruin, rz_base, w_scale * 0.58, ry_ruin + visible_h * 0.9))

	return {
		"key": key,
		"gen_id": gen_id,
		"verts": verts,
		"normals": normals,
		"colors": colors,
		"heights": heights,
		"obstacles": obstacles,
		"shelters": shelters,
		"tree_xforms": tree_xforms,
		"boulders": boulders,
		"caves": caves,
		"flags": flags,
		"ruins": ruins,
	}


func _build_chunk_node_from_payload(payload: Dictionary) -> Node3D:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = payload["verts"]
	arrays[Mesh.ARRAY_NORMAL] = payload["normals"]
	arrays[Mesh.ARRAY_COLOR] = payload["colors"]

	var array_mesh := ArrayMesh.new()
	array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var group := Node3D.new()
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.mesh = array_mesh
	mesh_inst.material_override = terrain_mat
	mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# Compensate AABB for curved mountain vertex displacement so edge chunks never frustum-cull prematurely
	mesh_inst.extra_cull_margin = 56.0
	group.add_child(mesh_inst)

	var tree_xforms: Array = payload["tree_xforms"]
	if not tree_xforms.is_empty():
		group.add_child(_make_prop_multimesh(trunk_mesh, trunk_mat, tree_xforms))
		group.add_child(_make_prop_multimesh(pine_foliage_mesh, pine_mat, tree_xforms))

	for b_info in payload["boulders"]:
		var bm := MeshInstance3D.new()
		bm.mesh = boulder_meshes[int(b_info["variant"]) % boulder_meshes.size()]
		bm.material_override = boulder_mat
		bm.position = b_info["pos"]
		bm.scale = b_info["scale"]
		bm.rotation = b_info["rot"]
		bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		bm.extra_cull_margin = 56.0
		group.add_child(bm)

	for cv in payload["caves"]:
		var cave_arrays: Array = []
		cave_arrays.resize(Mesh.ARRAY_MAX)
		cave_arrays[Mesh.ARRAY_VERTEX] = cv["verts"]
		cave_arrays[Mesh.ARRAY_NORMAL] = cv["normals"]
		cave_arrays[Mesh.ARRAY_COLOR] = cv["colors"]
		var cave_mesh := ArrayMesh.new()
		cave_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, cave_arrays)

		var cm := MeshInstance3D.new()
		cm.mesh = cave_mesh
		cm.material_override = terrain_mat
		cm.position = cv["pos"]
		cm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		cm.extra_cull_margin = 56.0
		group.add_child(cm)

	for fl in payload["flags"]:
		var fx: float = float(fl["fx"])
		var fy: float = float(fl["fy"])
		var fz: float = float(fl["fz"])
		var flag_root := Node3D.new()
		flag_root.position = Vector3(fx, fy - 0.1, fz)
		flag_root.rotation = Vector3(0.0, float(fl["ry"]), float(fl["rz"]))

		var pole := MeshInstance3D.new()
		pole.mesh = flag_pole_mesh
		pole.material_override = trunk_mat
		pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		pole.extra_cull_margin = 56.0
		flag_root.add_child(pole)

		var cloth := MeshInstance3D.new()
		cloth.mesh = flag_pennant_mesh
		cloth.material_override = flag_mat
		cloth.position = Vector3(0.0, 3.15, 0.0)
		cloth.extra_cull_margin = 56.0
		flag_root.add_child(cloth)
		group.add_child(flag_root)

	for ru in payload["ruins"]:
		var rm := MeshInstance3D.new()
		rm.mesh = ruin_mesh
		rm.material_override = ruin_mat
		rm.position = ru["pos"]
		rm.scale = ru["scale"]
		rm.rotation = ru["rot"]
		rm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		rm.extra_cull_margin = 56.0
		group.add_child(rm)

	return group


func _commit_chunk_payload(payload: Dictionary) -> void:
	var key: Vector2i = payload["key"]
	if active_chunks.has(key):
		return

	var group: Node3D = _build_chunk_node_from_payload(payload)
	var data := ChunkData.new()
	data.group = group
	data.heights = payload["heights"]
	data.obstacles.assign(payload["obstacles"])
	data.shelters.assign(payload["shelters"])

	add_child(group)
	active_chunks[key] = data


func _make_prop_multimesh(mesh_res: Mesh, mat: ShaderMaterial, xforms: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh_res
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = mm
	inst.material_override = mat
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	inst.extra_cull_margin = 56.0
	return inst


func _enqueue_chunk_async(cx: int, b: int, key: Vector2i) -> void:
	_queue_mutex.lock()
	if _in_flight.has(key) or _pending_payloads.has(key) or _shutting_down:
		_queue_mutex.unlock()
		return
	_in_flight[key] = true
	var gen_id: int = _generation_id
	_queue_mutex.unlock()

	var steep: float = settings.overall_steepness
	var cov: float = settings.cliff_coverage
	var pw: float = settings.pass_width
	var rel: float = settings.cliff_relief
	var b_snap := AscentSettings.StageBounds.new(bounds.II, bounds.III, bounds.IV)

	var task_id: int = WorkerThreadPool.add_task(func() -> void:
		var payload: Dictionary = _build_chunk_payload(cx, b, gen_id, steep, cov, pw, rel, b_snap)
		_queue_mutex.lock()
		_in_flight.erase(key)
		if not _shutting_down and gen_id == _generation_id:
			_pending_payloads[key] = payload
		_queue_mutex.unlock()
	)
	_active_task_ids.append(task_id)


func update_streaming_chunks(px: float, py: float, instant: bool = false, max_budget: int = 8) -> void:
	for i in range(_active_task_ids.size() - 1, -1, -1):
		if WorkerThreadPool.is_task_completed(_active_task_ids[i]):
			_active_task_ids.remove_at(i)

	var cur_cx: int = int(floorf(px / CHUNK_W))
	var cur_band: int = int(floorf(py / BAND_H))

	var chunk_rad_x: int = clampi(int(roundf(settings.render_distance / 52.0)), 4, 24)
	var chunk_rad_y: int = clampi(int(roundf(settings.render_distance / 80.0)), 3, 16)

	var min_band: int = maxi(-3, cur_band - chunk_rad_y)
	var max_band: int = cur_band + chunk_rad_y

	# 1. Build wanted chunk set first so stale pending/active chunks are purged cleanly
	var wanted: Dictionary = {}
	for b in range(min_band, max_band + 1):
		for dx in range(-chunk_rad_x, chunk_rad_x + 1):
			wanted[Vector2i(cur_cx + dx, b)] = true

	# 2. Remove out-of-range active chunks
	var to_remove: Array[Vector2i] = []
	for key in active_chunks.keys():
		if not wanted.has(key):
			to_remove.append(key)
	for key in to_remove:
		var old_chunk: ChunkData = active_chunks[key]
		old_chunk.group.queue_free()
		active_chunks.erase(key)

	# 3. Drain nearest ready payloads that are still wanted (drops stale payloads when moving/backtracking)
	var ready_batch: Array[Dictionary] = []
	var in_flight_snap: Dictionary
	var pending_snap: Dictionary = {}
	var cur_gen: int
	var in_flight_count: int

	_queue_mutex.lock()
	cur_gen = _generation_id

	var stale_pending: Array[Vector2i] = []
	var valid_ready: Array[Dictionary] = []
	for pk_var in _pending_payloads.keys():
		var pk: Vector2i = pk_var
		if not wanted.has(pk) or active_chunks.has(pk):
			stale_pending.append(pk)
		else:
			valid_ready.append({
				"key": pk,
				"dist_score": absi(pk.y - cur_band) * 2 + absi(pk.x - cur_cx),
			})
	for sk in stale_pending:
		_pending_payloads.erase(sk)

	valid_ready.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["dist_score"]) < int(b["dist_score"])
	)

	var commit_limit: int = valid_ready.size() if instant else mini(valid_ready.size(), max_budget)
	for i in commit_limit:
		var rk: Vector2i = valid_ready[i]["key"]
		ready_batch.append(_pending_payloads[rk])
		_pending_payloads.erase(rk)

	for pk_var in _pending_payloads.keys():
		pending_snap[pk_var] = true
	in_flight_snap = _in_flight.duplicate()
	in_flight_count = _in_flight.size()
	_queue_mutex.unlock()

	for payload in ready_batch:
		if int(payload["gen_id"]) == cur_gen:
			_commit_chunk_payload(payload)

	# 4. Find all missing wanted chunks, prioritized closest-first
	var missing: Array[Dictionary] = []
	for key_var in wanted.keys():
		var key: Vector2i = key_var
		if active_chunks.has(key):
			continue
		if not instant and (in_flight_snap.has(key) or pending_snap.has(key)):
			continue
		missing.append({
			"cx": key.x,
			"b": key.y,
			"key": key,
			"dist_score": absi(key.y - cur_band) * 2 + absi(key.x - cur_cx),
		})

	if missing.is_empty():
		return

	missing.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["dist_score"]) < int(b["dist_score"])
	)

	if instant:
		var sync_count: int = 0
		for item in missing:
			var dist_score: int = int(item["dist_score"])
			if dist_score <= 4 and sync_count < 9:
				var payload: Dictionary = _build_chunk_payload(
					int(item["cx"]),
					int(item["b"]),
					cur_gen,
					settings.overall_steepness,
					settings.cliff_coverage,
					settings.pass_width,
					settings.cliff_relief,
					bounds
				)
				_commit_chunk_payload(payload)
				sync_count += 1
			elif in_flight_count < MAX_IN_FLIGHT:
				_enqueue_chunk_async(int(item["cx"]), int(item["b"]), item["key"])
				in_flight_count += 1
	else:
		# Strictly cap concurrent in-flight worker tasks so backtracking regenerates instantaneously
		var avail_slots: int = maxi(0, MAX_IN_FLIGHT - in_flight_count)
		var max_queue: int = mini(missing.size(), avail_slots)
		for i in max_queue:
			var item: Dictionary = missing[i]
			_enqueue_chunk_async(int(item["cx"]), int(item["b"]), item["key"])


func get_nearby_obstacles(px: float, py: float) -> Array[ObstacleData]:
	var result: Array[ObstacleData] = []
	var cur_cx: int = int(floorf(px / CHUNK_W))
	var cur_band: int = int(floorf(py / BAND_H))
	for b in range(cur_band - 1, cur_band + 2):
		for dx in range(-1, 2):
			var key := Vector2i(cur_cx + dx, b)
			if not active_chunks.has(key):
				continue
			var chunk: ChunkData = active_chunks[key]
			result.append_array(chunk.obstacles)
	return result


func get_nearby_shelters(px: float, py: float) -> Array[ShelterData]:
	var result: Array[ShelterData] = []
	var cur_cx: int = int(floorf(px / CHUNK_W))
	var cur_band: int = int(floorf(py / BAND_H))
	for b in range(cur_band - 1, cur_band + 2):
		for dx in range(-1, 2):
			var key := Vector2i(cur_cx + dx, b)
			if not active_chunks.has(key):
				continue
			var chunk: ChunkData = active_chunks[key]
			result.append_array(chunk.shelters)
	return result


func resolve_wall_spheres(
	px: float,
	py: float,
	pz: float,
	vx: float,
	vz: float,
	player_radius: float,
	max_walk_ny: float,
	any_pick_planted: bool
) -> Dictionary:
	var out_px: float = px
	var out_pz: float = pz
	var out_vx: float = vx
	var out_vz: float = vz

	var base_c: int = int(floorf(px / DX))
	var base_r: int = int(floorf(py / DY))
	var zs: PackedFloat32Array = _sample_local_6x6(base_c, base_r)
	var tris: Array[Array] = []
	for dr in range(-2, 3):
		var r0: int = base_r + dr
		var y0: float = float(r0) * DY
		var y1: float = y0 + DY
		var zrow0: int = (dr + 2) * 6
		var zrow1: int = zrow0 + 6
		for dc in range(-2, 3):
			var c0: int = base_c + dc
			var x0: float = float(c0) * DX
			var x1: float = x0 + DX
			var lc: int = dc + 2
			var va := Vector3(x0, y0, zs[zrow0 + lc])
			var vb := Vector3(x1, y0, zs[zrow0 + lc + 1])
			var vc := Vector3(x0, y1, zs[zrow1 + lc])
			var vd := Vector3(x1, y1, zs[zrow1 + lc + 1])
			var n1: Vector3 = (vb - va).cross(vc - va).normalized()
			if n1.y < max_walk_ny:
				tris.append([va, vb, vc, n1])
			var n2: Vector3 = (vd - vb).cross(vc - vb).normalized()
			if n2.y < max_walk_ny:
				tris.append([vb, vd, vc, n2])

	var r_sq: float = player_radius * player_radius
	for sphere_y in [0.88, 1.42]:
		var probe := Vector3(out_px, py + sphere_y, out_pz)
		for tri in tris:
			var a: Vector3 = tri[0]
			var b_v: Vector3 = tri[1]
			var c_v: Vector3 = tri[2]
			var n: Vector3 = tri[3]
			var closest: Vector3 = AscentMath.closest_point_on_triangle(probe, a, b_v, c_v)
			var diff: Vector3 = probe - closest
			var dist_sq: float = diff.length_squared()
			if dist_sq < r_sq and dist_sq > 1e-8:
				var dist_w: float = sqrt(dist_sq)
				var pen: float = player_radius - dist_w
				var push_x: float = (diff.x / dist_w) * pen
				var push_z: float = (diff.z / dist_w) * pen
				out_px += push_x
				out_pz += push_z
				probe.x += push_x
				probe.z += push_z
				var dot_v: float = out_vx * n.x + out_vz * n.z
				if dot_v < 0.0 and not any_pick_planted:
					out_vx -= dot_v * n.x
					out_vz -= dot_v * n.z

	return {"px": out_px, "pz": out_pz, "vx": out_vx, "vz": out_vz}


func query_ground_at(px: float, py: float, pz: float) -> Dictionary:
	var best_y: float = -INF
	var best_n := Vector3(0.0, 1.0, 0.0)
	var base_c: int = int(floorf(px / DX))
	var base_r: int = int(floorf(py / DY))
	var zs: PackedFloat32Array = _sample_local_6x6(base_c, base_r)

	for dr in range(-2, 3):
		var r0: int = base_r + dr
		var y0: float = float(r0) * DY
		var y1: float = y0 + DY
		var zrow0: int = (dr + 2) * 6
		var zrow1: int = zrow0 + 6
		for dc in range(-2, 3):
			var c0: int = base_c + dc
			var x0: float = float(c0) * DX
			var x1: float = x0 + DX
			var lc: int = dc + 2
			var va := Vector3(x0, y0, zs[zrow0 + lc])
			var vb := Vector3(x1, y0, zs[zrow0 + lc + 1])
			var vc := Vector3(x0, y1, zs[zrow1 + lc])
			var vd := Vector3(x1, y1, zs[zrow1 + lc + 1])

			var n1: Vector3 = (vb - va).cross(vc - va).normalized()
			if n1.y >= 0.05:
				var hy1: float = AscentMath.raycast_vertical_tri(px, pz, va, vb, vc)
				if not is_nan(hy1) and hy1 <= py + 1.4 and hy1 > best_y:
					best_y = hy1
					best_n = n1

			var n2: Vector3 = (vd - vb).cross(vc - vb).normalized()
			if n2.y >= 0.05:
				var hy2: float = AscentMath.raycast_vertical_tri(px, pz, vb, vd, vc)
				if not is_nan(hy2) and hy2 <= py + 1.4 and hy2 > best_y:
					best_y = hy2
					best_n = n2

	return {"y": best_y, "nx": best_n.x, "ny": best_n.y, "nz": best_n.z}


func raycast_mountain_surface(camera: Camera3D, px: float, py: float, max_dist: float = 3.4) -> Dictionary:
	var ray_dir: Vector3 = -camera.global_transform.basis.z.normalized()
	var orig: Vector3 = camera.global_position
	var best_t: float = max_dist
	var hit_pos := Vector3.ZERO
	var hit_norm := Vector3.UP
	var found: bool = false

	var base_c: int = int(floorf(px / DX))
	var base_r: int = int(floorf((py + 1.2) / DY))
	var zs: PackedFloat32Array = _sample_local_6x6(base_c, base_r)

	for dr in range(-2, 3):
		var r0: int = base_r + dr
		var y0: float = float(r0) * DY
		var y1: float = y0 + DY
		var zrow0: int = (dr + 2) * 6
		var zrow1: int = zrow0 + 6
		for dc in range(-2, 3):
			var c0: int = base_c + dc
			var x0: float = float(c0) * DX
			var x1: float = x0 + DX
			var lc: int = dc + 2
			var va := Vector3(x0, y0, zs[zrow0 + lc])
			var vb := Vector3(x1, y0, zs[zrow0 + lc + 1])
			var vc := Vector3(x0, y1, zs[zrow1 + lc])
			var vd := Vector3(x1, y1, zs[zrow1 + lc + 1])

			var t1: float = AscentMath.ray_triangle_intersect(orig, ray_dir, va, vb, vc)
			if not is_nan(t1) and t1 < best_t:
				best_t = t1
				hit_pos = orig + ray_dir * t1
				hit_norm = (vb - va).cross(vc - va).normalized()
				found = true

			var t2: float = AscentMath.ray_triangle_intersect(orig, ray_dir, vb, vd, vc)
			if not is_nan(t2) and t2 < best_t:
				best_t = t2
				hit_pos = orig + ray_dir * t2
				hit_norm = (vd - vb).cross(vc - vb).normalized()
				found = true

	if not found:
		return {}
	return {"pos": hit_pos, "normal": hit_norm, "dist": best_t}


func check_player_sheltered(px: float, py: float, pz: float, wx: float, wz: float) -> bool:
	var sheltered: bool = false
	var nearby_flank_obs: int = 0

	for o in get_nearby_obstacles(px, py):
		var dx: float = o.x - px
		var dz: float = o.z - pz
		var dist: float = hypotf(dx, dz)
		if dist < o.radius + 3.4 and py < o.top_y + 0.5:
			var d_len: float = dist if dist > 0.0001 else 1.0
			var dot_val: float = (dx * wx + dz * wz) / d_len
			if dot_val > 0.2:
				sheltered = true
			if dist < o.radius + 3.0:
				nearby_flank_obs += 1

	for s in get_nearby_shelters(px, py):
		if hypotf(s.x - px, s.z - pz) < s.radius and absf(s.y - py) < 4.0:
			sheltered = true

	if sheltered or nearby_flank_obs >= 2:
		return true

	var up_g: Dictionary = query_ground_at(px + wx * 3.5, py + 2.5, pz + wz * 3.5)
	if float(up_g["y"]) > py + 1.3 and float(up_g["ny"]) < 0.72:
		return true

	return false


static func hypotf(a: float, b: float) -> float:
	return sqrt(a * a + b * b)
