@tool
class_name MountainWorld
extends Node3D

const CHUNK_COLS: int = AscentTerrainGen.CHUNK_COLS
const DX: float = AscentTerrainGen.DX
const CHUNK_W: float = AscentTerrainGen.CHUNK_W

const DY: float = AscentTerrainGen.DY
const ROWS_PER_BAND: int = AscentTerrainGen.ROWS_PER_BAND
const BAND_H: float = AscentTerrainGen.BAND_H
var _max_in_flight: int = 8


class ChunkData:
	var group: Node3D
	var heights: PackedFloat32Array
	var sub_y: int = 1
	var obstacles: Array[AscentWorldFeatures.ObstacleData] = []
	var shelters: Array[AscentWorldFeatures.ShelterData] = []
	var anchors: Array[AscentWorldFeatures.AnchorPointData] = []
	var caves: Array[AscentWorldFeatures.CaveColliderData] = []
	var debug_inst: MeshInstance3D


var settings: AscentSettings
var bounds: AscentSettings.StageBounds
var active_chunks: Dictionary = {}
var _fallback_z_cache: Dictionary = {}

var shared_materials: Array[ShaderMaterial] = []
var terrain_mat: ShaderMaterial
var boulder_mat: ShaderMaterial
var trunk_mat: ShaderMaterial
var pine_mat: ShaderMaterial
var snag_mat: ShaderMaterial
var shrub_mat: ShaderMaterial
var grass_mat: ShaderMaterial
var log_mat: ShaderMaterial
var water_mat: ShaderMaterial
var ruin_mat: ShaderMaterial
var flag_mat: ShaderMaterial
var fissure_mat: ShaderMaterial
var chunk_line_mat: ShaderMaterial
var distant_mountain_mat: ShaderMaterial

var boulder_meshes: Array[ArrayMesh] = []
var trunk_meshes: Array[ArrayMesh] = []
var pine_foliage_meshes: Array[ArrayMesh] = []
var snag_mesh: ArrayMesh
var shrub_mesh: ArrayMesh
var grass_mesh: ArrayMesh
var pine_foliage_lod_meshes: Array[ArrayMesh] = []

# Per-tile streaming visibility (Stage I chunks are ~80m x ~1000m strips, so props are split into
# 80m x TILE_Z tiles that can be frustum-culled and distance-culled independently)
const PROP_TILE_Z: float = 220.0
const TREE_LOD_DIST: float = 340.0
const GRASS_VIS_DIST: float = 260.0
const SHRUB_VIS_DIST: float = 190.0
const SMALL_STONE_VIS_DIST: float = 240.0
var log_mesh: ArrayMesh
var ruin_mesh: ArrayMesh
var flag_pole_mesh: ArrayMesh
var flag_pennant_mesh: ArrayMesh

var _terrain_shader: Shader
var _prop_shader: Shader
var _foliage_shader: Shader
var _grass_shader: Shader
var _water_shader: Shader
var _fissure_shader: Shader
var _chunk_line_shader: Shader
var _distant_mountain_shader: Shader

var chunk_debug_visible: bool = false
var _cur_chunk_highlight_inst: MeshInstance3D
var _distant_lod_inst: MeshInstance3D
var _lod_center_x: float = 0.0
var _last_highlight_cx: int = 999999
var _last_highlight_band: int = 999999
var _highlight_dirty: bool = true

# Async background chunk & LOD generation via WorkerThreadPool (keyed by Vector2i to prevent stale backlog/gaps)
var _queue_mutex := Mutex.new()
var _in_flight: Dictionary = {}
var _pending_payloads: Dictionary = {}
var _active_task_ids: Array[int] = []
var _generation_id: int = 0
var _shutting_down: bool = false

# Async Distant Mountain LOD worker state
var _lod_mutex := Mutex.new()
var _lod_in_flight: bool = false
var _lod_pending_arrays: Dictionary = {}
var _lod_pending_center_x: float = 0.0
var _lod_task_id: int = -1

# Cached wanted set + staggered node cleanup queue to eliminate per-frame allocations & free spikes
var _last_stream_cx: int = 999999
var _last_stream_band: int = 999999
var _last_stream_dist: float = -1.0
var _last_stream_px: float = 0.0
var _last_stream_py: float = 0.0
var _cached_wanted: Dictionary = {}
var _ordered_wanted: Array[Vector2i] = []
var _free_queue: Array[Node3D] = []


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
		WorkerThreadPool.wait_for_task_completion(tid)
	_active_task_ids.clear()
	if _lod_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_lod_task_id)
		_lod_task_id = -1
	for fn in _free_queue:
		if is_instance_valid(fn):
			fn.queue_free()
	_free_queue.clear()


func _init_resources() -> void:
	if terrain_mat != null:
		return

	_terrain_shader = load("res://scripts/shaders/mountain_curve_fog.gdshader")
	_prop_shader = load("res://scripts/shaders/prop_curve_fog.gdshader")
	_foliage_shader = load("res://scripts/shaders/foliage_wind.gdshader")
	_grass_shader = load("res://scripts/shaders/grass_wind.gdshader")
	_water_shader = load("res://scripts/shaders/water_stream.gdshader")
	_fissure_shader = load("res://scripts/shaders/fissure_decal.gdshader")
	_chunk_line_shader = load("res://scripts/shaders/chunk_debug_line.gdshader")
	_distant_mountain_shader = load("res://scripts/shaders/distant_mountain_silhouette.gdshader")

	terrain_mat = ShaderMaterial.new()
	terrain_mat.shader = _terrain_shader
	var terrain_texs: Dictionary = AscentPropMeshes.build_terrain_detail_textures()
	terrain_mat.set_shader_parameter("u_detail_tex", terrain_texs["detail"])
	terrain_mat.set_shader_parameter("u_normal_tex", terrain_texs["normal"])

	boulder_mat = _make_prop_mat(Color.html("#74716b"), 0.92, 0.0)
	trunk_mat = _make_prop_mat(Color.html("#6c5340"), 0.96, 0.0)
	snag_mat = _make_prop_mat(Color.html("#948a7e"), 0.94, 0.0)
	log_mat = _make_prop_mat(Color.html("#745a48"), 0.94, 0.0)

	pine_mat = ShaderMaterial.new()
	pine_mat.shader = _foliage_shader
	pine_mat.set_shader_parameter("u_foliage_tex", AscentPropMeshes.build_pine_needle_texture())
	pine_mat.set_shader_parameter("u_alpha_scissor", 0.38)
	pine_mat.set_shader_parameter("u_albedo", Color.WHITE)
	pine_mat.set_shader_parameter("u_roughness", 0.88)
	pine_mat.set_shader_parameter("u_wind_strength", 0.22)

	shrub_mat = ShaderMaterial.new()
	shrub_mat.shader = _foliage_shader
	shrub_mat.set_shader_parameter("u_foliage_tex", AscentPropMeshes.build_shrub_texture())
	shrub_mat.set_shader_parameter("u_alpha_scissor", 0.40)
	shrub_mat.set_shader_parameter("u_albedo", Color.WHITE)
	shrub_mat.set_shader_parameter("u_roughness", 0.86)
	shrub_mat.set_shader_parameter("u_wind_strength", 0.28)

	grass_mat = ShaderMaterial.new()
	grass_mat.shader = _grass_shader
	grass_mat.set_shader_parameter("u_roughness", 0.85)
	grass_mat.set_shader_parameter("u_wind_strength", 0.24)

	water_mat = ShaderMaterial.new()
	water_mat.shader = _water_shader
	water_mat.render_priority = 2

	ruin_mat = _make_prop_mat(Color.html("#363c48"), 0.86, 0.0)
	flag_mat = _make_prop_mat(Color.html("#b8332a"), 0.80, 0.0)

	fissure_mat = ShaderMaterial.new()
	fissure_mat.shader = _fissure_shader
	fissure_mat.set_shader_parameter("u_crack_tex", AscentWorldFeatures.make_fissure_texture())
	fissure_mat.set_shader_parameter("u_roughness", 0.94)

	chunk_line_mat = ShaderMaterial.new()
	chunk_line_mat.shader = _chunk_line_shader

	distant_mountain_mat = ShaderMaterial.new()
	distant_mountain_mat.shader = _distant_mountain_shader
	distant_mountain_mat.render_priority = -5

	shared_materials = [
		terrain_mat,
		boulder_mat,
		trunk_mat,
		pine_mat,
		snag_mat,
		shrub_mat,
		grass_mat,
		log_mat,
		water_mat,
		ruin_mat,
		flag_mat,
		fissure_mat,
		chunk_line_mat,
		distant_mountain_mat,
	]

	boulder_meshes = [
		AscentPropMeshes.build_boulder_mesh(0),
		AscentPropMeshes.build_boulder_mesh(1),
		AscentPropMeshes.build_boulder_mesh(2),
		AscentPropMeshes.build_boulder_mesh(3),
		AscentPropMeshes.build_boulder_mesh(4),
		AscentPropMeshes.build_boulder_mesh(5),
		AscentPropMeshes.build_boulder_mesh(6),
		AscentPropMeshes.build_boulder_mesh(7),
		AscentPropMeshes.build_boulder_mesh(8),
	]
	trunk_meshes = [
		AscentPropMeshes.build_pine_trunk_mesh(0),
		AscentPropMeshes.build_pine_trunk_mesh(1),
		AscentPropMeshes.build_pine_trunk_mesh(2),
		AscentPropMeshes.build_pine_trunk_mesh(3),
	]
	pine_foliage_meshes = [
		AscentPropMeshes.build_pine_foliage_mesh(0),
		AscentPropMeshes.build_pine_foliage_mesh(1),
		AscentPropMeshes.build_pine_foliage_mesh(2),
		AscentPropMeshes.build_pine_foliage_mesh(3),
	]
	pine_foliage_lod_meshes = [
		AscentPropMeshes.build_pine_foliage_mesh(0, true),
		AscentPropMeshes.build_pine_foliage_mesh(1, true),
		AscentPropMeshes.build_pine_foliage_mesh(2, true),
		AscentPropMeshes.build_pine_foliage_mesh(3, true),
	]
	snag_mesh = AscentPropMeshes.build_dead_snag_mesh()
	shrub_mesh = AscentPropMeshes.build_shrub_mesh()
	grass_mesh = AscentPropMeshes.build_grass_tuft_mesh()
	log_mesh = AscentPropMeshes.build_fallen_log_mesh()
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

	for mat in shared_materials:
		mat.set_shader_parameter("u_cam_pos", Vector3(0.0, 5.0, -15.0))
		mat.set_shader_parameter("u_cam_right", Vector2(1.0, 0.0))
		mat.set_shader_parameter("u_cam_fwd", Vector2(0.0, -1.0))
		mat.set_shader_parameter("u_side_fog_strength", 0.0)
		mat.set_shader_parameter("u_curve_amount", 0.0)
		mat.set_shader_parameter("u_fog_density", 0.0021)
		mat.set_shader_parameter("u_fog_color", Color.html("#9ab8d4"))
		mat.set_shader_parameter("u_render_distance", 850.0)
		mat.set_shader_parameter("u_horizon_fade_start", 0.80)
		mat.set_shader_parameter("u_approach_fog", 0.0)
		mat.set_shader_parameter("u_fog_wall_near", 850.0)
		mat.set_shader_parameter("u_fog_wall_far", 850.0)
		mat.set_shader_parameter("u_sky_top_color", Color.html("#5893d1"))
		mat.set_shader_parameter("u_sky_curve", 0.16)
		mat.set_shader_parameter("u_mist_band_strength", 0.0)

	var preview_root := Node3D.new()
	preview_root.name = "EditorPreview"
	add_child(preview_root)

	for band in range(-1, 2):
		for cx in range(-1, 2):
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

	_max_in_flight = clampi(maxi(2, OS.get_processor_count() - 2), 4, 10)
	settings = initial_settings.clone()
	bounds = settings.get_stage_bounds()
	_init_resources()
	terrain_mat.set_shader_parameter("u_terrain_tex_enabled", 1.0 if settings.terrain_texture_enabled else 0.0)
	_rebuild_distant_mountain_lod(0.0)


func _make_prop_mat(col: Color, rough: float, metal: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _prop_shader
	mat.set_shader_parameter("u_albedo", col)
	mat.set_shader_parameter("u_roughness", rough)
	mat.set_shader_parameter("u_metallic", metal)
	return mat


func create_shared_prop_material(col: Color = Color.WHITE, rough: float = 0.65, metal: float = 0.20) -> ShaderMaterial:
	_init_resources()
	var mat := _make_prop_mat(col, rough, metal)
	shared_materials.append(mat)
	return mat


func get_bounds() -> AscentSettings.StageBounds:
	return bounds


func get_chunk_coords_at(px: float, py: float) -> Vector2i:
	return Vector2i(int(floorf(px / CHUNK_W)), int(floorf(py / BAND_H)))


func set_chunk_debug_visible(vis: bool, px: float, py: float) -> void:
	if chunk_debug_visible == vis:
		return
	chunk_debug_visible = vis
	for key_var in active_chunks.keys():
		var key: Vector2i = key_var
		var data: ChunkData = active_chunks[key]
		if vis:
			if data.debug_inst == null:
				data.debug_inst = _make_chunk_debug_inst(key.x, key.y, data.heights, data.sub_y)
				data.group.add_child(data.debug_inst)
			data.debug_inst.visible = true
		elif data.debug_inst != null:
			data.debug_inst.visible = false

	_highlight_dirty = true
	if vis:
		_update_cur_chunk_highlight(px, py)
	elif is_instance_valid(_cur_chunk_highlight_inst):
		_cur_chunk_highlight_inst.visible = false


func _make_chunk_debug_inst(cx: int, band_idx: int, heights: PackedFloat32Array, sub_y: int = 1) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.mesh = AscentWorldFeatures.build_chunk_debug_lines_mesh(cx, band_idx, heights, sub_y)
	inst.material_override = chunk_line_mat
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inst.extra_cull_margin = 84.0
	return inst


func _update_cur_chunk_highlight(px: float, py: float) -> void:
	if not chunk_debug_visible:
		return
	var cur: Vector2i = get_chunk_coords_at(px, py)
	if not _highlight_dirty and cur.x == _last_highlight_cx and cur.y == _last_highlight_band:
		return

	_last_highlight_cx = cur.x
	_last_highlight_band = cur.y
	_highlight_dirty = false

	if _cur_chunk_highlight_inst == null:
		_cur_chunk_highlight_inst = MeshInstance3D.new()
		_cur_chunk_highlight_inst.name = "DevChunkHighlight"
		_cur_chunk_highlight_inst.material_override = chunk_line_mat
		_cur_chunk_highlight_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_cur_chunk_highlight_inst.extra_cull_margin = 240.0
		add_child(_cur_chunk_highlight_inst)

	var pts := PackedVector3Array()
	var cols := PackedColorArray()
	var hi_col := Color(1.0, 0.78, 0.20, 1.0)
	var x0: float = float(cur.x) * CHUNK_W
	var x1: float = x0 + CHUNK_W
	var y0: float = float(cur.y) * BAND_H
	var y1: float = y0 + BAND_H
	var sub_y: int = AscentTerrainGen.get_band_sub_y(cur.y, bounds)
	var band_rows: int = ROWS_PER_BAND * sub_y
	var dy_step: float = DY / float(sub_y)
	var z_lift: float = 0.30
	var y_lift: float = 0.18

	# All 4 borders around the player's active chunk
	for c in CHUNK_COLS:
		var sx0: float = x0 + float(c) * DX
		var sx1: float = sx0 + DX
		pts.append(Vector3(sx0, y0 + y_lift, get_surface_z_fast(sx0, y0) + z_lift))
		pts.append(Vector3(sx1, y0 + y_lift, get_surface_z_fast(sx1, y0) + z_lift))
		cols.append(hi_col)
		cols.append(hi_col)
		pts.append(Vector3(sx0, y1 + y_lift, get_surface_z_fast(sx0, y1) + z_lift))
		pts.append(Vector3(sx1, y1 + y_lift, get_surface_z_fast(sx1, y1) + z_lift))
		cols.append(hi_col)
		cols.append(hi_col)

	for r in band_rows:
		var sy0: float = y0 + float(r) * dy_step + y_lift
		var sy1: float = sy0 + dy_step
		pts.append(Vector3(x0, sy0, get_surface_z_fast(x0, y0 + float(r) * dy_step) + z_lift))
		pts.append(Vector3(x0, sy1, get_surface_z_fast(x0, y0 + float(r + 1) * dy_step) + z_lift))
		cols.append(hi_col)
		cols.append(hi_col)
		pts.append(Vector3(x1, sy0, get_surface_z_fast(x1, y0 + float(r) * dy_step) + z_lift))
		pts.append(Vector3(x1, sy1, get_surface_z_fast(x1, y0 + float(r + 1) * dy_step) + z_lift))
		cols.append(hi_col)
		cols.append(hi_col)

	# Horizontal contour lines for Stage II / III / IV elevation borders
	var stage_lines: Array[Array] = [
		[bounds.II, Color(0.38, 1.0, 0.56, 1.0)],
		[bounds.III, Color(0.95, 0.42, 0.36, 1.0)],
		[bounds.IV, Color(0.84, 0.56, 1.0, 1.0)],
	]
	for sl in stage_lines:
		var sy_stage: float = float(sl[0])
		if absf(sy_stage - py) > settings.render_distance * 0.65:
			continue
		var s_col: Color = sl[1]
		var span_x_min: float = x0 - CHUNK_W * 4.0
		var span_x_max: float = x1 + CHUNK_W * 4.0
		var seg_step: float = 10.0
		var sx_cur: float = span_x_min
		while sx_cur < span_x_max:
			var sx_next: float = sx_cur + seg_step
			pts.append(Vector3(sx_cur, sy_stage + 0.24, get_surface_z_fast(sx_cur, sy_stage) + 0.36))
			pts.append(Vector3(sx_next, sy_stage + 0.24, get_surface_z_fast(sx_next, sy_stage) + 0.36))
			cols.append(s_col)
			cols.append(s_col)
			sx_cur = sx_next

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pts
	arrays[Mesh.ARRAY_COLOR] = cols
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	_cur_chunk_highlight_inst.mesh = m
	_cur_chunk_highlight_inst.visible = true


static func compute_base_mountain_z(y: float, overall_steepness: float, b: AscentSettings.StageBounds) -> float:
	return AscentTerrainGen.compute_base_mountain_z(y, overall_steepness, b)


static func compute_mountain_z(
	x: float,
	y: float,
	overall_steepness: float,
	cliff_coverage: float,
	pass_width: float,
	cliff_relief: float,
	b: AscentSettings.StageBounds
) -> float:
	return AscentTerrainGen.compute_mountain_z(x, y, overall_steepness, cliff_coverage, pass_width, cliff_relief, b)


static func compute_ice_factor(x: float, y: float, overall_steepness: float, b: AscentSettings.StageBounds) -> float:
	return AscentTerrainGen.compute_ice_factor(x, y, overall_steepness, b)


func get_mountain_z_at(x: float, y: float) -> float:
	return AscentTerrainGen.compute_mountain_z(
		x,
		y,
		settings.overall_steepness,
		settings.cliff_coverage,
		settings.pass_width,
		settings.cliff_relief,
		bounds
	)


func get_ice_factor_at(x: float, y: float) -> float:
	return AscentTerrainGen.compute_ice_factor(x, y, settings.overall_steepness, bounds)


func get_surface_material_at(x: float, y: float) -> String:
	if y >= bounds.III + 4.0 and get_ice_factor_at(x, y) > 0.42:
		return "ice"
	if y >= bounds.III - 18.0:
		var snow_warp: float = (AscentMath.fbm3d(x * 0.0046 + 4.2, y * 0.0052 - 8.1, 2.3, 2) - 0.5) * 145.0
		if y + snow_warp > bounds.III - 24.0:
			return "snow"
	if y < bounds.II + 14.0:
		if AscentTerrainGen.get_trail_info_at(x, y, bounds).y > 0.35:
			return "dirt"
		var z_surf_m: float = get_surface_z_fast(x, y)
		if y < bounds.II + 4.0 and AscentMath.fbm3d(x * 0.018 - 11.4, z_surf_m * 0.014 + 8.9, 6.3, 3) > 0.53:
			return "dirt"
		var soil_warp: float = (AscentMath.fbm3d(x * 0.0055 + 3.1, y * 0.0065 - 1.7, 1.4, 2) - 0.5) * 110.0
		if y + soil_warp < bounds.II + 12.0:
			return "grass" if y < bounds.II - 10.0 else "dirt"
	return "rock"


func get_water_depth_at(px: float, py: float, pz: float) -> float:
	if py < -26.0 or py > bounds.II + 16.0:
		return 0.0
	var r_info: Vector4 = AscentTerrainGen.get_river_info_at(px, py, bounds)
	if r_info.y <= 0.22:
		return 0.0
	var z_bed: float = get_surface_z_fast(px, py)
	var z_water: float = AscentTerrainGen.get_water_surface_z_at(px, py, settings.overall_steepness, bounds)
	if pz > z_water + 0.45 or z_water <= z_bed:
		return 0.0
	return clampf((z_water - z_bed) * 0.085, 0.06, 0.72)


func get_water_proximity_at(px: float, py: float) -> float:
	if py < -32.0 or py > bounds.II + 18.0:
		return 0.0
	var r_info: Vector4 = AscentTerrainGen.get_river_info_at(px, py, bounds)
	var dist_x: float = absf(px - r_info.x)
	var alt_w: float = (1.0 - AscentMath.smoothstep_val(bounds.II + 2.0, bounds.II + 16.0, py)) * AscentMath.smoothstep_val(-30.0, -6.0, py)
	var prox: float = maxf(r_info.y, maxf(r_info.z * 0.75, 1.0 - AscentMath.smoothstep_val(4.0, 32.0, dist_x)))
	return clampf(prox * alt_w, 0.0, 1.0)


func _get_fallback_z(col_idx: int, band_idx: int, local_r: int) -> float:
	var grid_key := Vector3i(col_idx, band_idx, local_r)
	if _fallback_z_cache.has(grid_key):
		return float(_fallback_z_cache[grid_key])
	var sub_y: int = AscentTerrainGen.get_band_sub_y(band_idx, bounds)
	var dy_step: float = DY / float(sub_y)
	var wy: float = float(band_idx) * BAND_H + float(local_r) * dy_step
	var val: float = get_mountain_z_at(float(col_idx) * DX, wy)
	if _fallback_z_cache.size() > 2048:
		_fallback_z_cache.clear()
	_fallback_z_cache[grid_key] = val
	return val


# O(1) cached grid vertex lookup supporting sub_y bands seamlessly
func _get_band_grid_z(col_idx: int, band_idx: int, local_r: int) -> float:
	var cx: int = floori(float(col_idx) / float(CHUNK_COLS))
	var key := Vector2i(cx, band_idx)
	if active_chunks.has(key):
		var lc: int = col_idx - cx * CHUNK_COLS
		var ch: ChunkData = active_chunks[key]
		var max_r: int = ROWS_PER_BAND * ch.sub_y
		var lr: int = clampi(local_r, 0, max_r)
		return ch.heights[lr * (CHUNK_COLS + 1) + lc]
	return _get_fallback_z(col_idx, band_idx, local_r)


# Fast O(1) bilinear terrain surface lookup (single Dictionary lookup when chunk loaded)
func get_surface_z_fast(x: float, y: float) -> float:
	var cx: int = floori(x / CHUNK_W)
	var band_idx: int = floori(y / BAND_H)
	var sub_y: int = AscentTerrainGen.get_band_sub_y(band_idx, bounds)
	var band_rows: int = ROWS_PER_BAND * sub_y
	var dy_step: float = DY / float(sub_y)
	var fx: float = (x - float(cx) * CHUNK_W) / DX
	var fy: float = (y - float(band_idx) * BAND_H) / dy_step
	var c0: int = clampi(int(floorf(fx)), 0, CHUNK_COLS - 1)
	var r0: int = clampi(int(floorf(fy)), 0, band_rows - 1)
	var tx: float = clampf(fx - float(c0), 0.0, 1.0)
	var ty: float = clampf(fy - float(r0), 0.0, 1.0)

	var key := Vector2i(cx, band_idx)
	if active_chunks.has(key):
		var ch: ChunkData = active_chunks[key]
		var stride: int = CHUNK_COLS + 1
		var i00: int = r0 * stride + c0
		var z00: float = ch.heights[i00]
		var z10: float = ch.heights[i00 + 1]
		var z01: float = ch.heights[i00 + stride]
		var z11: float = ch.heights[i00 + stride + 1]
		return lerpf(lerpf(z00, z10, tx), lerpf(z01, z11, tx), ty)

	var g_c0: int = cx * CHUNK_COLS + c0
	var z00_f: float = _get_fallback_z(g_c0, band_idx, r0)
	var z10_f: float = _get_fallback_z(g_c0 + 1, band_idx, r0)
	var z01_f: float = _get_fallback_z(g_c0, band_idx, r0 + 1)
	var z11_f: float = _get_fallback_z(g_c0 + 1, band_idx, r0 + 1)
	return lerpf(lerpf(z00_f, z10_f, tx), lerpf(z01_f, z11_f, tx), ty)


func _sample_local_patch_grid(px: float, py: float, dc_min: int, dc_max: int, dr_min: int, dr_max: int) -> Dictionary:
	var base_c: int = int(floorf(px / DX))
	var cur_band: int = floori(py / BAND_H)
	var cur_sub: int = AscentTerrainGen.get_band_sub_y(cur_band, bounds)
	var cur_dy: float = DY / float(cur_sub)
	var cur_rows: int = ROWS_PER_BAND * cur_sub
	var cur_r: int = clampi(int(floorf((py - float(cur_band) * BAND_H) / cur_dy)), 0, cur_rows - 1)

	var num_c_pts: int = (dc_max - dc_min) + 2
	var num_r_pts: int = (dr_max - dr_min) + 2
	var r_bands := PackedInt32Array()
	var r_locals := PackedInt32Array()
	var r_ys := PackedFloat32Array()
	r_bands.resize(num_r_pts)
	r_locals.resize(num_r_pts)
	r_ys.resize(num_r_pts)

	var center_slot: int = -dr_min
	r_bands[center_slot] = cur_band
	r_locals[center_slot] = cur_r
	r_ys[center_slot] = float(cur_band) * BAND_H + float(cur_r) * cur_dy

	var b_up: int = cur_band
	var r_up: int = cur_r
	var rows_up: int = cur_rows
	for s_up in range(center_slot + 1, num_r_pts):
		r_up += 1
		if r_up >= rows_up:
			b_up += 1
			r_up = 0
			rows_up = ROWS_PER_BAND * AscentTerrainGen.get_band_sub_y(b_up, bounds)
		var sub_u: int = int(float(rows_up) / float(ROWS_PER_BAND))
		r_bands[s_up] = b_up
		r_locals[s_up] = r_up
		r_ys[s_up] = float(b_up) * BAND_H + float(r_up) * (DY / float(sub_u))

	var b_dn: int = cur_band
	var r_dn: int = cur_r
	var rows_dn: int = cur_rows
	for s_dn in range(center_slot - 1, -1, -1):
		r_dn -= 1
		if r_dn < 0:
			b_dn -= 1
			rows_dn = ROWS_PER_BAND * AscentTerrainGen.get_band_sub_y(b_dn, bounds)
			r_dn = rows_dn - 1
		var sub_d: int = int(float(rows_dn) / float(ROWS_PER_BAND))
		r_bands[s_dn] = b_dn
		r_locals[s_dn] = r_dn
		r_ys[s_dn] = float(b_dn) * BAND_H + float(r_dn) * (DY / float(sub_d))

	var c_xs := PackedFloat32Array()
	c_xs.resize(num_c_pts)
	for ci in num_c_pts:
		c_xs[ci] = float(base_c + dc_min + ci) * DX

	var zs := PackedFloat32Array()
	zs.resize(num_r_pts * num_c_pts)
	for ri in num_r_pts:
		var bi: int = r_bands[ri]
		var lr: int = r_locals[ri]
		var r_off: int = ri * num_c_pts
		for ci in num_c_pts:
			zs[r_off + ci] = _get_band_grid_z(base_c + dc_min + ci, bi, lr)

	return {
		"c_pts": num_c_pts,
		"r_pts": num_r_pts,
		"xs": c_xs,
		"ys": r_ys,
		"zs": zs,
	}


func update_settings(next: AscentSettings, rebuild: bool, px: float, py: float) -> void:
	settings = next.clone()
	bounds = settings.get_stage_bounds()
	if terrain_mat != null:
		terrain_mat.set_shader_parameter("u_terrain_tex_enabled", 1.0 if settings.terrain_texture_enabled else 0.0)
	_highlight_dirty = true
	_last_stream_dist = -1.0
	if rebuild:
		rebuild_all_chunks(px, py)


func _ensure_distant_lod_node() -> void:
	if _distant_lod_inst == null:
		_distant_lod_inst = MeshInstance3D.new()
		_distant_lod_inst.name = "DistantMountainLOD"
		_distant_lod_inst.material_override = distant_mountain_mat
		_distant_lod_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_distant_lod_inst.extra_cull_margin = 4500.0
		add_child(_distant_lod_inst)


func _rebuild_distant_mountain_lod(center_x: float) -> void:
	_lod_center_x = snappedf(center_x, 200.0)
	_ensure_distant_lod_node()
	_distant_lod_inst.mesh = AscentTerrainGen.build_distant_mountain_lod_mesh(
		_lod_center_x,
		settings.overall_steepness,
		settings.cliff_coverage,
		settings.pass_width,
		settings.cliff_relief,
		bounds
	)
	distant_mountain_mat.set_shader_parameter("u_lod_center", Vector3(_lod_center_x, 0.0, 0.0))


func _enqueue_distant_lod_async(center_x: float) -> void:
	var target_cx: float = snappedf(center_x, 200.0)
	_lod_mutex.lock()
	if _lod_in_flight or _shutting_down:
		_lod_mutex.unlock()
		return
	_lod_in_flight = true
	var gen_id: int = _generation_id
	_lod_mutex.unlock()

	var steep: float = settings.overall_steepness
	var cov: float = settings.cliff_coverage
	var pw: float = settings.pass_width
	var rel: float = settings.cliff_relief
	var b_snap := AscentSettings.StageBounds.new(bounds.II, bounds.III, bounds.IV)

	_lod_task_id = WorkerThreadPool.add_task(func() -> void:
		var raw: Dictionary = AscentTerrainGen.build_distant_mountain_lod_arrays(target_cx, steep, cov, pw, rel, b_snap)
		_lod_mutex.lock()
		_lod_in_flight = false
		if not _shutting_down and gen_id == _generation_id:
			_lod_pending_arrays = raw
			_lod_pending_center_x = target_cx
		_lod_mutex.unlock()
	)


func _apply_pending_distant_lod() -> void:
	var raw: Dictionary = {}
	var next_cx: float = 0.0
	_lod_mutex.lock()
	if not _lod_pending_arrays.is_empty():
		raw = _lod_pending_arrays
		next_cx = _lod_pending_center_x
		_lod_pending_arrays = {}
	_lod_mutex.unlock()

	if raw.is_empty():
		return
	_ensure_distant_lod_node()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = raw["verts"]
	arrays[Mesh.ARRAY_NORMAL] = raw["normals"]
	var lod_mesh := ArrayMesh.new()
	lod_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_distant_lod_inst.mesh = lod_mesh
	_lod_center_x = next_cx
	distant_mountain_mat.set_shader_parameter("u_lod_center", Vector3(_lod_center_x, 0.0, 0.0))


func rebuild_all_chunks(px: float, py: float) -> void:
	_queue_mutex.lock()
	_generation_id += 1
	_in_flight.clear()
	_pending_payloads.clear()
	_queue_mutex.unlock()

	_lod_mutex.lock()
	_lod_in_flight = false
	_lod_pending_arrays = {}
	_lod_mutex.unlock()

	_fallback_z_cache.clear()
	_cached_wanted.clear()
	_ordered_wanted.clear()
	_last_stream_dist = -1.0
	_highlight_dirty = true
	for fn in _free_queue:
		if is_instance_valid(fn):
			fn.queue_free()
	_free_queue.clear()
	for key in active_chunks.keys():
		var data: ChunkData = active_chunks[key]
		data.group.queue_free()
	active_chunks.clear()
	_rebuild_distant_mountain_lod(px)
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
	var mesh_data: Dictionary = AscentTerrainGen.build_terrain_mesh_arrays(
		chunk_x, band_idx, steepness, cliff_cov, pass_w, cliff_rel, b
	)
	var feat_data: Dictionary = AscentWorldFeatures.populate_chunk_features(
		chunk_x,
		band_idx,
		steepness,
		cliff_cov,
		pass_w,
		cliff_rel,
		b,
		mesh_data["heights"],
		int(mesh_data.get("sub_y", 1))
	)
	mesh_data["key"] = Vector2i(chunk_x, band_idx)
	mesh_data["gen_id"] = gen_id
	for k in feat_data.keys():
		mesh_data[k] = feat_data[k]
	# Split dense Stage I props into spatial tiles on the worker thread (cheap culling on the main thread)
	var tree_tiles: Array = []
	for lst in feat_data["tree_xforms"]:
		tree_tiles.append(_tile_xforms(lst, PROP_TILE_Z))
	mesh_data["tree_tiles"] = tree_tiles
	mesh_data["grass_tiles"] = _tile_xforms(feat_data["grass_xforms"], PROP_TILE_Z)
	mesh_data["shrub_tiles"] = _tile_xforms(feat_data["shrub_xforms"], PROP_TILE_Z)
	var boulder_tiles: Array = []
	for lst in feat_data["boulder_xforms"]:
		boulder_tiles.append(_tile_xforms(lst, PROP_TILE_Z * 2.0))
	mesh_data["boulder_tiles"] = boulder_tiles
	return mesh_data


static func _tile_xforms(xforms: Array, tile_d: float) -> Dictionary:
	var out: Dictionary = {}
	for t in xforms:
		var xf: Transform3D = t
		var k: int = int(floorf(xf.origin.z / tile_d))
		if not out.has(k):
			out[k] = []
		out[k].append(xf)
	return out


static func _set_vis_range(inst: GeometryInstance3D, begin_d: float, end_d: float, smooth_fade: bool = false) -> void:
	inst.visibility_range_begin = begin_d
	inst.visibility_range_end = end_d
	inst.visibility_range_begin_margin = 40.0 if (smooth_fade and begin_d > 0.0) else (10.0 if begin_d > 0.0 else 0.0)
	inst.visibility_range_end_margin = 40.0 if (smooth_fade and end_d > 0.0) else (10.0 if end_d > 0.0 else 0.0)
	inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF if smooth_fade else GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED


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
	mesh_inst.extra_cull_margin = 84.0
	group.add_child(mesh_inst)

	var tree_tiles: Array = payload["tree_tiles"]
	for v_idx in tree_tiles.size():
		var tiles: Dictionary = tree_tiles[v_idx]
		for tk in tiles:
			var tx_list: Array = tiles[tk]
			group.add_child(AscentWorldFeatures.make_prop_multimesh(trunk_meshes[v_idx], trunk_mat, tx_list))
			var near_f: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh(pine_foliage_meshes[v_idx], pine_mat, tx_list)
			_set_vis_range(near_f, 0.0, TREE_LOD_DIST, false)
			group.add_child(near_f)
			var far_f: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh(pine_foliage_lod_meshes[v_idx], pine_mat, tx_list, false)
			_set_vis_range(far_f, TREE_LOD_DIST, 0.0, false)
			group.add_child(far_f)

	var snag_xforms: Array = payload["snag_xforms"]
	if not snag_xforms.is_empty():
		group.add_child(AscentWorldFeatures.make_prop_multimesh(snag_mesh, snag_mat, snag_xforms))

	var shrub_tiles: Dictionary = payload["shrub_tiles"]
	for tk in shrub_tiles:
		var sh_inst: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh(shrub_mesh, shrub_mat, shrub_tiles[tk], false)
		_set_vis_range(sh_inst, 0.0, SHRUB_VIS_DIST)
		group.add_child(sh_inst)

	var grass_tiles: Dictionary = payload["grass_tiles"]
	for tk in grass_tiles:
		var g_inst: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh(grass_mesh, grass_mat, grass_tiles[tk], false)
		g_inst.extra_cull_margin = 4.0
		_set_vis_range(g_inst, 0.0, GRASS_VIS_DIST)
		group.add_child(g_inst)

	var log_xforms: Array = payload["log_xforms"]
	if not log_xforms.is_empty():
		group.add_child(AscentWorldFeatures.make_prop_multimesh(log_mesh, log_mat, log_xforms))

	var boulder_tiles: Array = payload["boulder_tiles"]
	for v_idx in boulder_tiles.size():
		var b_tiles: Dictionary = boulder_tiles[v_idx]
		for tk in b_tiles:
			var cast_s: bool = (v_idx <= 2 or v_idx == 5 or v_idx == 6 or v_idx == 7)
			var b_inst: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh(boulder_meshes[v_idx], boulder_mat, b_tiles[tk], cast_s)
			if v_idx == 3 or v_idx == 4 or v_idx == 8:
				_set_vis_range(b_inst, 0.0, SMALL_STONE_VIS_DIST)
			group.add_child(b_inst)

	var w_verts: PackedVector3Array = payload["water_verts"]
	if not w_verts.is_empty():
		var w_arrays: Array = []
		w_arrays.resize(Mesh.ARRAY_MAX)
		w_arrays[Mesh.ARRAY_VERTEX] = w_verts
		w_arrays[Mesh.ARRAY_NORMAL] = payload["water_norms"]
		w_arrays[Mesh.ARRAY_TEX_UV] = payload["water_uvs"]
		w_arrays[Mesh.ARRAY_COLOR] = payload["water_cols"]
		var w_mesh := ArrayMesh.new()
		w_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, w_arrays)
		var wm := MeshInstance3D.new()
		wm.mesh = w_mesh
		wm.material_override = water_mat
		wm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wm.extra_cull_margin = 84.0
		group.add_child(wm)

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
		cm.extra_cull_margin = 84.0
		group.add_child(cm)

	var fp_xforms: Array = payload["flag_pole_xforms"]
	if not fp_xforms.is_empty():
		group.add_child(AscentWorldFeatures.make_prop_multimesh(flag_pole_mesh, trunk_mat, fp_xforms))
		var fc_inst := AscentWorldFeatures.make_prop_multimesh(flag_pennant_mesh, flag_mat, payload["flag_cloth_xforms"])
		fc_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.add_child(fc_inst)

	var ruin_xforms: Array = payload["ruin_xforms"]
	if not ruin_xforms.is_empty():
		group.add_child(AscentWorldFeatures.make_prop_multimesh(ruin_mesh, ruin_mat, ruin_xforms))

	var f_verts: PackedVector3Array = payload["fissure_verts"]
	if not f_verts.is_empty():
		var f_arrays: Array = []
		f_arrays.resize(Mesh.ARRAY_MAX)
		f_arrays[Mesh.ARRAY_VERTEX] = f_verts
		f_arrays[Mesh.ARRAY_NORMAL] = payload["fissure_norms"]
		f_arrays[Mesh.ARRAY_TEX_UV] = payload["fissure_uvs"]
		var f_mesh := ArrayMesh.new()
		f_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, f_arrays)
		var fm := MeshInstance3D.new()
		fm.mesh = f_mesh
		fm.material_override = fissure_mat
		fm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fm.extra_cull_margin = 84.0
		group.add_child(fm)

	return group


func _commit_chunk_payload(payload: Dictionary) -> void:
	var key: Vector2i = payload["key"]
	if active_chunks.has(key):
		return

	var group: Node3D = _build_chunk_node_from_payload(payload)
	var data := ChunkData.new()
	data.group = group
	data.heights = payload["heights"]
	data.sub_y = int(payload.get("sub_y", 1))
	data.obstacles.assign(payload["obstacles"])
	data.shelters.assign(payload["shelters"])
	data.anchors.assign(payload["anchors"])
	for cv in payload["caves"]:
		data.caves.append(AscentWorldFeatures.CaveColliderData.new(
			cv["pos"] as Vector3,
			cv["verts"] as PackedVector3Array,
			cv["normals"] as PackedVector3Array,
			float(cv.get("bound_r", 14.0))
		))

	if chunk_debug_visible:
		data.debug_inst = _make_chunk_debug_inst(key.x, key.y, data.heights, data.sub_y)
		group.add_child(data.debug_inst)

	add_child(group)
	active_chunks[key] = data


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
		var tid: int = _active_task_ids[i]
		if WorkerThreadPool.is_task_completed(tid):
			WorkerThreadPool.wait_for_task_completion(tid)
			_active_task_ids.remove_at(i)

	if _lod_task_id != -1 and WorkerThreadPool.is_task_completed(_lod_task_id):
		WorkerThreadPool.wait_for_task_completion(_lod_task_id)
		_lod_task_id = -1
	_apply_pending_distant_lod()

	if absf(px - _lod_center_x) > 950.0:
		_enqueue_distant_lod_async(px)

	var move_dx: float = px - _last_stream_px
	var move_dy: float = py - _last_stream_py
	var fast_moving: bool = (max_budget >= 20) and (move_dx * move_dx + move_dy * move_dy > 0.25)
	_last_stream_px = px
	_last_stream_py = py

	# Stagger chunk Node3D deletions cleanly across frames to prevent GC/scene spikes on warps
	var max_frees: int = 6 if fast_moving else 4
	var freed_this_frame: int = 0
	while not _free_queue.is_empty() and freed_this_frame < max_frees:
		var fn: Node3D = _free_queue.pop_back()
		if is_instance_valid(fn):
			fn.queue_free()
		freed_this_frame += 1

	var cur_cx: int = int(floorf(px / CHUNK_W))
	var cur_band: int = int(floorf(py / BAND_H))
	var max_stream_dist: float = settings.render_distance * 1.12
	var chunk_grid_changed: bool = (
		instant
		or cur_cx != _last_stream_cx
		or cur_band != _last_stream_band
		or not is_equal_approx(max_stream_dist, _last_stream_dist)
	)

	var cur_z_base: float = AscentTerrainGen.compute_base_mountain_z(py, settings.overall_steepness, bounds)

	# 1. Recompute & pre-sort wanted chunk list nearest-first ONLY when crossing a chunk boundary or on warp
	if chunk_grid_changed:
		_last_stream_cx = cur_cx
		_last_stream_band = cur_band
		_last_stream_dist = max_stream_dist

		var z_above: float = AscentTerrainGen.compute_base_mountain_z(py + BAND_H, settings.overall_steepness, bounds)
		var band_horiz_up: float = sqrt(BAND_H * BAND_H + (cur_z_base - z_above) * (cur_z_base - z_above))
		var z_below_b: float = AscentTerrainGen.compute_base_mountain_z(maxf(0.0, py - BAND_H), settings.overall_steepness, bounds)
		var band_horiz_dn: float = maxf(BAND_H, sqrt(BAND_H * BAND_H + (z_below_b - cur_z_base) * (z_below_b - cur_z_base)))

		var chunk_rad_x: int = clampi(int(ceilf(max_stream_dist / CHUNK_W)), 4, 16)
		var chunk_rad_y_up: int = clampi(int(ceilf(max_stream_dist / maxf(BAND_H, band_horiz_up))) + 1, 3, 11)
		var chunk_rad_y_dn: int = clampi(int(ceilf(max_stream_dist / maxf(BAND_H, band_horiz_dn))) + 1, 3, 10)

		var min_band: int = maxi(-2, cur_band - chunk_rad_y_dn)
		var max_band: int = cur_band + chunk_rad_y_up

		var wanted: Dictionary = {}
		var wanted_scored: Array[Dictionary] = []
		var max_dist_sq: float = max_stream_dist * max_stream_dist
		for b in range(min_band, max_band + 1):
			var b_y_min: float = float(b) * BAND_H
			var near_y: float = clampf(py, b_y_min, b_y_min + BAND_H)
			var near_z: float = AscentTerrainGen.compute_base_mountain_z(near_y, settings.overall_steepness, bounds)
			var dz_b: float = near_z - cur_z_base
			var dy_b: float = near_y - py
			var band_dist_sq: float = dz_b * dz_b + dy_b * dy_b
			if band_dist_sq > max_dist_sq * 1.15 and absi(b - cur_band) > 1:
				continue

			var mid_y: float = (float(b) + 0.5) * BAND_H
			var mid_z: float = AscentTerrainGen.compute_base_mountain_z(mid_y, settings.overall_steepness, bounds) - cur_z_base
			var mid_dy: float = mid_y - py
			var yz_dist_sq: float = mid_dy * mid_dy + mid_z * mid_z

			for dx in range(-chunk_rad_x, chunk_rad_x + 1):
				var cx_cand: int = cur_cx + dx
				var c_x_min: float = float(cx_cand) * CHUNK_W
				var near_x: float = clampf(px, c_x_min, c_x_min + CHUNK_W)
				var dx_c: float = near_x - px
				if dx_c * dx_c + band_dist_sq > max_dist_sq * 1.15 and (absi(dx) > 1 or absi(b - cur_band) > 1):
					continue
				var key := Vector2i(cx_cand, b)
				wanted[key] = true
				var mid_dx: float = (float(cx_cand) + 0.5) * CHUNK_W - px
				wanted_scored.append({
					"key": key,
					"dist_score": int(mid_dx * mid_dx + yz_dist_sq),
				})
		wanted_scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return int(a["dist_score"]) < int(b["dist_score"])
		)
		_cached_wanted = wanted
		_ordered_wanted.clear()
		for item in wanted_scored:
			_ordered_wanted.append(item["key"])

		var to_remove: Array[Vector2i] = []
		for key in active_chunks.keys():
			if not _cached_wanted.has(key):
				to_remove.append(key)
		for key in to_remove:
			var old_chunk: ChunkData = active_chunks[key]
			old_chunk.group.visible = false
			_free_queue.append(old_chunk.group)
			active_chunks.erase(key)

	# 2. Drain nearest ready payloads in pre-sorted order strictly inside CPU/GPU frame budget
	var ready_keys: Array[Vector2i] = []
	var in_flight_snap: Dictionary
	var pending_snap: Dictionary = {}
	var cur_gen: int
	var in_flight_count: int
	var need_missing_scan: bool = false

	_queue_mutex.lock()
	cur_gen = _generation_id
	if not _pending_payloads.is_empty():
		var stale_pending: Array[Vector2i] = []
		for pk_var in _pending_payloads.keys():
			var pk: Vector2i = pk_var
			if not _cached_wanted.has(pk) or active_chunks.has(pk):
				stale_pending.append(pk)
		for sk in stale_pending:
			_pending_payloads.erase(sk)
		if not _pending_payloads.is_empty():
			for wk in _ordered_wanted:
				if _pending_payloads.has(wk):
					ready_keys.append(wk)

	for pk_var in _pending_payloads.keys():
		pending_snap[pk_var] = true
	in_flight_snap = _in_flight.duplicate()
	in_flight_count = _in_flight.size()
	_queue_mutex.unlock()

	if not ready_keys.is_empty():
		var commit_budget_usec: int = 2800 if fast_moving else 1200
		var max_commits: int = ready_keys.size() if instant else (4 if fast_moving else 2)
		var commit_start_usec: int = Time.get_ticks_usec()
		var committed: int = 0
		for rk in ready_keys:
			if not instant:
				if committed >= max_commits:
					break
				if committed >= 1 and (Time.get_ticks_usec() - commit_start_usec) >= commit_budget_usec:
					break
			var payload: Dictionary = {}
			_queue_mutex.lock()
			if _pending_payloads.has(rk):
				payload = _pending_payloads[rk]
				_pending_payloads.erase(rk)
				pending_snap.erase(rk)
			_queue_mutex.unlock()
			if not payload.is_empty() and int(payload["gen_id"]) == cur_gen:
				_commit_chunk_payload(payload)
				committed += 1

	need_missing_scan = instant or active_chunks.size() < _cached_wanted.size()

	# 3. Queue missing wanted chunks closest-first using pre-sorted _ordered_wanted
	if need_missing_scan:
		if instant:
			var sync_count: int = 0
			for key in _ordered_wanted:
				if active_chunks.has(key):
					continue
				var near_player: bool = absi(key.x - cur_cx) <= 1 and absi(key.y - cur_band) <= 1
				if near_player and sync_count < 9:
					var payload: Dictionary = _build_chunk_payload(
						key.x,
						key.y,
						cur_gen,
						settings.overall_steepness,
						settings.cliff_coverage,
						settings.pass_width,
						settings.cliff_relief,
						bounds
					)
					_commit_chunk_payload(payload)
					sync_count += 1
				elif in_flight_count < _max_in_flight and not in_flight_snap.has(key) and not pending_snap.has(key):
					_enqueue_chunk_async(key.x, key.y, key)
					in_flight_count += 1
		elif in_flight_count < _max_in_flight:
			for key in _ordered_wanted:
				if active_chunks.has(key) or in_flight_snap.has(key) or pending_snap.has(key):
					continue
				_enqueue_chunk_async(key.x, key.y, key)
				in_flight_count += 1
				if in_flight_count >= _max_in_flight:
					break

	if chunk_debug_visible:
		_update_cur_chunk_highlight(px, py)


func get_nearby_obstacles(px: float, py: float) -> Array[AscentWorldFeatures.ObstacleData]:
	var result: Array[AscentWorldFeatures.ObstacleData] = []
	var cur_cx: int = int(floorf(px / CHUNK_W))
	var cur_band: int = int(floorf(py / BAND_H))
	var local_x: float = px - float(cur_cx) * CHUNK_W
	var local_y: float = py - float(cur_band) * BAND_H
	var min_dx: int = -1 if local_x < 14.0 else 0
	var max_dx: int = 1 if local_x > CHUNK_W - 14.0 else 0
	var min_db: int = -1 if local_y < 14.0 else 0
	var max_db: int = 1 if local_y > BAND_H - 14.0 else 0
	for b in range(cur_band + min_db, cur_band + max_db + 1):
		for dx in range(min_dx, max_dx + 1):
			var key := Vector2i(cur_cx + dx, b)
			if not active_chunks.has(key):
				continue
			var chunk: ChunkData = active_chunks[key]
			result.append_array(chunk.obstacles)
	return result


func get_nearby_shelters(px: float, py: float) -> Array[AscentWorldFeatures.ShelterData]:
	var result: Array[AscentWorldFeatures.ShelterData] = []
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


func get_nearby_anchors(px: float, py: float) -> Array[AscentWorldFeatures.AnchorPointData]:
	var result: Array[AscentWorldFeatures.AnchorPointData] = []
	var cur_cx: int = int(floorf(px / CHUNK_W))
	var cur_band: int = int(floorf(py / BAND_H))
	for b in range(cur_band - 1, cur_band + 2):
		for dx in range(-1, 2):
			var key := Vector2i(cur_cx + dx, b)
			if not active_chunks.has(key):
				continue
			var chunk: ChunkData = active_chunks[key]
			result.append_array(chunk.anchors)
	return result


func get_nearby_caves(px: float, py: float) -> Array[AscentWorldFeatures.CaveColliderData]:
	var result: Array[AscentWorldFeatures.CaveColliderData] = []
	var cur_cx: int = int(floorf(px / CHUNK_W))
	var cur_band: int = int(floorf(py / BAND_H))
	for b in range(cur_band - 1, cur_band + 2):
		for dx in range(-1, 2):
			var key := Vector2i(cur_cx + dx, b)
			if not active_chunks.has(key):
				continue
			var chunk: ChunkData = active_chunks[key]
			result.append_array(chunk.caves)
	return result


func find_aimed_anchor(camera: Camera3D, px: float, py: float, max_dist: float = 4.0) -> Dictionary:
	var orig: Vector3 = camera.global_position
	var ray_dir: Vector3 = -camera.global_transform.basis.z.normalized()
	var best_score: float = INF
	var best_anchor: AscentWorldFeatures.AnchorPointData = null
	var best_dist: float = 0.0

	for anc in get_nearby_anchors(px, py):
		var to_a: Vector3 = anc.pos - orig
		var dist: float = to_a.length()
		if dist > max_dist or dist < 0.25:
			continue
		var proj: float = to_a.dot(ray_dir)
		if proj <= 0.0:
			continue
		var perp_sq: float = maxf(0.0, dist * dist - proj * proj)
		if perp_sq > 0.72 * 0.72:
			continue
		var score: float = perp_sq + dist * 0.08
		if score < best_score:
			best_score = score
			best_anchor = anc
			best_dist = dist

	if best_anchor == null:
		return {}
	return {"pos": best_anchor.pos, "normal": best_anchor.normal, "dist": best_dist}


func resolve_wall_spheres(
	px: float,
	py: float,
	pz: float,
	vx: float,
	vz: float,
	player_radius: float,
	max_walk_ny: float,
	_any_pick_planted: bool
) -> Dictionary:
	var out_px: float = px
	var out_py: float = py
	var out_pz: float = pz
	var out_vx: float = vx
	var out_vz: float = vz

	var sub_y_here: int = AscentTerrainGen.get_band_sub_y(int(floorf(py / BAND_H)), get_bounds())
	var dr_w: int = clampi(sub_y_here + 1, 2, 5)
	var grid: Dictionary = _sample_local_patch_grid(px, py, -1, 1, -dr_w, dr_w)
	var xs: PackedFloat32Array = grid["xs"]
	var ys: PackedFloat32Array = grid["ys"]
	var zs: PackedFloat32Array = grid["zs"]
	var c_pts: int = int(grid["c_pts"])
	var r_pts: int = int(grid["r_pts"])

	var tris: Array[Array] = []
	for ri in r_pts - 1:
		var y0: float = ys[ri]
		var y1: float = ys[ri + 1]
		var zrow0: int = ri * c_pts
		var zrow1: int = zrow0 + c_pts
		for ci in c_pts - 1:
			var x0: float = xs[ci]
			var x1: float = xs[ci + 1]
			var va := Vector3(x0, y0, zs[zrow0 + ci])
			var vb := Vector3(x1, y0, zs[zrow0 + ci + 1])
			var vc := Vector3(x0, y1, zs[zrow1 + ci])
			var vd := Vector3(x1, y1, zs[zrow1 + ci + 1])
			var n1: Vector3 = (vb - va).cross(vc - va).normalized()
			if n1.z < 0.0:
				n1 = -n1
			if n1.y < max_walk_ny:
				tris.append([va, vb, vc, n1])
			var n2: Vector3 = (vd - vb).cross(vc - vb).normalized()
			if n2.z < 0.0:
				n2 = -n2
			if n2.y < max_walk_ny:
				tris.append([vb, vd, vc, n2])

	var r_sq: float = player_radius * player_radius
	for sphere_y in [0.75, 1.42]:
		var probe := Vector3(out_px, out_py + sphere_y, out_pz)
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
				var push_dir: Vector3 = diff / dist_w
				if push_dir.dot(n) < 0.0:
					push_dir = n
					pen = player_radius + dist_w
				var push_x: float = push_dir.x * pen
				var push_z: float = push_dir.z * pen
				out_px += push_x
				out_pz += push_z
				probe.x += push_x
				probe.z += push_z
				var dot_v: float = out_vx * n.x + out_vz * n.z
				if dot_v < 0.0:
					out_vx -= dot_v * n.x
					out_vz -= dot_v * n.z

	# Solid triangle collision against nearby cave shelter rock shells (walls, back & ceiling arch)
	var player_body_r: float = player_radius * 0.96
	var cave_r_sq: float = player_body_r * player_body_r
	for cv in get_nearby_caves(out_px, out_py):
		var cpos: Vector3 = cv.pos
		var max_r: float = cv.bound_r + 2.0
		if absf(out_px - cpos.x) > max_r or absf(out_py - cpos.y) > max_r or absf(out_pz - cpos.z) > max_r:
			continue
		var cverts: PackedVector3Array = cv.verts
		var cnorms: PackedVector3Array = cv.norms
		var tri_count: int = cverts.size() / 3
		for sphere_y in [0.48, 1.02, 1.54]:
			var probe_c := Vector3(out_px, out_py + sphere_y, out_pz) - cpos
			for ti in tri_count:
				var idx3: int = ti * 3
				var n_c: Vector3 = cnorms[idx3]
				if n_c.y >= 0.42:
					continue
				var ca: Vector3 = cverts[idx3]
				var cb: Vector3 = cverts[idx3 + 1]
				var cc: Vector3 = cverts[idx3 + 2]
				var closest_c: Vector3 = AscentMath.closest_point_on_triangle(probe_c, ca, cb, cc)
				var diff_c: Vector3 = probe_c - closest_c
				var dsq_c: float = diff_c.length_squared()
				if dsq_c < cave_r_sq and dsq_c > 1e-8:
					var dist_c: float = sqrt(dsq_c)
					var push_c: Vector3 = diff_c / dist_c
					if push_c.dot(n_c) < 0.0:
						continue
					var pen_c: float = player_body_r - dist_c
					out_px += push_c.x * pen_c
					out_pz += push_c.z * pen_c
					if n_c.y < -0.25:
						out_py += push_c.y * pen_c
					probe_c = Vector3(out_px, out_py + sphere_y, out_pz) - cpos
					var dot_vc: float = out_vx * n_c.x + out_vz * n_c.z
					if dot_vc < 0.0:
						out_vx -= dot_vc * n_c.x
						out_vz -= dot_vc * n_c.z

	# Hard continuous mountain surface clamp across torso & camera eye height (stops seeing through walls)
	for check_h in [0.65, 1.38, 1.68]:
		var max_surf_z: float = get_surface_z_fast(out_px, out_py + check_h)
		if check_h > 1.5:
			max_surf_z = maxf(max_surf_z, get_surface_z_fast(out_px - 0.18, out_py + check_h))
			max_surf_z = maxf(max_surf_z, get_surface_z_fast(out_px + 0.18, out_py + check_h))
		var min_z: float = max_surf_z + maxf(player_radius * 0.94, 0.44)
		if out_pz < min_z:
			out_pz = min_z
			if out_vz < 0.0:
				out_vz = 0.0

	return {"px": out_px, "py": out_py, "pz": out_pz, "vx": out_vx, "vz": out_vz}


func resolve_vehicle_walls(
	px: float,
	py: float,
	pz: float,
	vx: float,
	vz: float,
	body_radius: float,
	max_climb_ny: float
) -> Dictionary:
	var out_px: float = px
	var out_py: float = py
	var out_pz: float = pz
	var out_vx: float = vx
	var out_vz: float = vz

	var sub_y_here: int = AscentTerrainGen.get_band_sub_y(int(floorf(py / BAND_H)), get_bounds())
	var dr_w: int = clampi(sub_y_here + 1, 2, 5)
	var grid: Dictionary = _sample_local_patch_grid(px, py, -1, 1, -dr_w, dr_w)
	var xs: PackedFloat32Array = grid["xs"]
	var ys: PackedFloat32Array = grid["ys"]
	var zs: PackedFloat32Array = grid["zs"]
	var c_pts: int = int(grid["c_pts"])
	var r_pts: int = int(grid["r_pts"])

	var tris: Array[Array] = []
	for ri in r_pts - 1:
		var y0: float = ys[ri]
		var y1: float = ys[ri + 1]
		var zrow0: int = ri * c_pts
		var zrow1: int = zrow0 + c_pts
		for ci in c_pts - 1:
			var x0: float = xs[ci]
			var x1: float = xs[ci + 1]
			var va := Vector3(x0, y0, zs[zrow0 + ci])
			var vb := Vector3(x1, y0, zs[zrow0 + ci + 1])
			var vc := Vector3(x0, y1, zs[zrow1 + ci])
			var vd := Vector3(x1, y1, zs[zrow1 + ci + 1])
			var n1: Vector3 = (vb - va).cross(vc - va).normalized()
			if n1.z < 0.0:
				n1 = -n1
			if n1.y < max_climb_ny:
				tris.append([va, vb, vc, n1])
			var n2: Vector3 = (vd - vb).cross(vc - vb).normalized()
			if n2.z < 0.0:
				n2 = -n2
			if n2.y < max_climb_ny:
				tris.append([vb, vd, vc, n2])

	# Compact bumper guard against true vertical/overhanging rock walls only (n.y < max_climb_ny)
	var wall_r: float = minf(body_radius * 0.45, 0.42)
	var r_sq: float = wall_r * wall_r
	var probe := Vector3(out_px, out_py + 0.55, out_pz)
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
			var pen: float = wall_r - dist_w
			var push_dir: Vector3 = diff / dist_w
			if push_dir.dot(n) < 0.0:
				push_dir = n
				pen = wall_r + dist_w
			out_px += push_dir.x * pen
			out_pz += push_dir.z * pen
			probe.x = out_px
			probe.z = out_pz
			var dot_v: float = out_vx * n.x + out_vz * n.z
			if dot_v < 0.0:
				out_vx -= dot_v * n.x
				out_vz -= dot_v * n.z

	# Cave shelter solid rock walls
	var cave_r: float = body_radius * 0.85
	var cave_r_sq: float = cave_r * cave_r
	for cv in get_nearby_caves(out_px, out_py):
		var cpos: Vector3 = cv.pos
		var max_r: float = cv.bound_r + 2.0
		if absf(out_px - cpos.x) > max_r or absf(out_py - cpos.y) > max_r or absf(out_pz - cpos.z) > max_r:
			continue
		var cverts: PackedVector3Array = cv.verts
		var cnorms: PackedVector3Array = cv.norms
		var tri_count: int = cverts.size() / 3
		var probe_c := Vector3(out_px, out_py + 0.72, out_pz) - cpos
		for ti in tri_count:
			var idx3: int = ti * 3
			var n_c: Vector3 = cnorms[idx3]
			if n_c.y >= 0.22:
				continue
			var closest_c: Vector3 = AscentMath.closest_point_on_triangle(probe_c, cverts[idx3], cverts[idx3 + 1], cverts[idx3 + 2])
			var diff_c: Vector3 = probe_c - closest_c
			var dsq_c: float = diff_c.length_squared()
			if dsq_c < cave_r_sq and dsq_c > 1e-8:
				var dist_c: float = sqrt(dsq_c)
				var push_c: Vector3 = diff_c / dist_c
				if push_c.dot(n_c) < 0.0:
					continue
				var pen_c: float = cave_r - dist_c
				out_px += push_c.x * pen_c
				out_pz += push_c.z * pen_c
				probe_c = Vector3(out_px, out_py + 0.72, out_pz) - cpos
				var dot_vc: float = out_vx * n_c.x + out_vz * n_c.z
				if dot_vc < 0.0:
					out_vx -= dot_vc * n_c.x
					out_vz -= dot_vc * n_c.z

	# Climb cleanly up only on genuine steep steps/ledges without micro-popping on triangle curvature
	var surf_z_feet: float = get_surface_z_fast(out_px, out_py + 0.10)
	if out_pz < surf_z_feet - 0.24:
		var surf_z_above: float = get_surface_z_fast(out_px, out_py + 3.2)
		if surf_z_above <= out_pz + 0.05:
			var lo_y: float = out_py
			var hi_y: float = out_py + 3.2
			for _bi in 5:
				var mid_y: float = (lo_y + hi_y) * 0.5
				if get_surface_z_fast(out_px, mid_y) > out_pz:
					lo_y = mid_y
				else:
					hi_y = mid_y
			if hi_y - out_py > 0.16:
				out_py = hi_y
		else:
			# True sheer vertical/overhanging cliff: keep vehicle outside without tunneling
			var guard_z: float = get_surface_z_fast(out_px, out_py + 0.55) + 0.16
			if out_pz < guard_z:
				out_pz = guard_z
				if out_vz < 0.0:
					out_vz = 0.0

	return {"px": out_px, "py": out_py, "pz": out_pz, "vx": out_vx, "vz": out_vz}


func query_ground_at(px: float, py: float, pz: float) -> Dictionary:
	var best_y: float = -INF
	var best_n := Vector3(0.0, 1.0, 0.0)
	var sub_y_here: int = AscentTerrainGen.get_band_sub_y(int(floorf(py / BAND_H)), get_bounds())
	var dr_g: int = clampi(sub_y_here * 2, 2, 6)
	# Vertical raycast at px only intersects triangles inside column [base_c, base_c + 1] (5x faster!)
	var grid: Dictionary = _sample_local_patch_grid(px, py, 0, 0, -dr_g, dr_g)
	var xs: PackedFloat32Array = grid["xs"]
	var ys: PackedFloat32Array = grid["ys"]
	var zs: PackedFloat32Array = grid["zs"]
	var c_pts: int = int(grid["c_pts"])
	var r_pts: int = int(grid["r_pts"])

	for ri in r_pts - 1:
		var y0: float = ys[ri]
		var y1: float = ys[ri + 1]
		var zrow0: int = ri * c_pts
		var zrow1: int = zrow0 + c_pts
		for ci in c_pts - 1:
			var x0: float = xs[ci]
			var x1: float = xs[ci + 1]
			var va := Vector3(x0, y0, zs[zrow0 + ci])
			var vb := Vector3(x1, y0, zs[zrow0 + ci + 1])
			var vc := Vector3(x0, y1, zs[zrow1 + ci])
			var vd := Vector3(x1, y1, zs[zrow1 + ci + 1])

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

	for cv in get_nearby_caves(px, py):
		var cpos: Vector3 = cv.pos
		var max_r: float = cv.bound_r + 2.0
		if absf(px - cpos.x) > max_r or absf(py - cpos.y) > max_r or absf(pz - cpos.z) > max_r:
			continue
		var lx: float = px - cpos.x
		var lz: float = pz - cpos.z
		var ly: float = py - cpos.y
		var cverts: PackedVector3Array = cv.verts
		var cnorms: PackedVector3Array = cv.norms
		var tri_count: int = cverts.size() / 3
		for ti in tri_count:
			var idx3: int = ti * 3
			var nc: Vector3 = cnorms[idx3]
			if nc.y < 0.14:
				continue
			var hy_c: float = AscentMath.raycast_vertical_tri(lx, lz, cverts[idx3], cverts[idx3 + 1], cverts[idx3 + 2])
			if not is_nan(hy_c) and hy_c <= ly + 0.95 and hy_c >= ly - 1.65:
				var world_hy: float = cpos.y + hy_c
				if world_hy > best_y:
					best_y = world_hy
					best_n = nc

	return {"y": best_y, "nx": best_n.x, "ny": best_n.y, "nz": best_n.z}


func query_vehicle_ground_at(px: float, py: float, pz: float, max_step_up: float = 3.2) -> Dictionary:
	var best_y: float = -INF
	var best_n := Vector3(0.0, 1.0, 0.0)
	var sub_y_here: int = AscentTerrainGen.get_band_sub_y(int(floorf(py / BAND_H)), get_bounds())
	var dr_dn: int = clampi(sub_y_here * 2 + 1, 4, 8)
	var dr_up: int = clampi(sub_y_here, 2, 4)
	# Single X column [base_c, base_c + 1] + tight vertical window: 16-24 tris instead of 256 (eliminates car FPS drop!)
	var grid: Dictionary = _sample_local_patch_grid(px, py, 0, 0, -dr_dn, dr_up)
	var xs: PackedFloat32Array = grid["xs"]
	var ys: PackedFloat32Array = grid["ys"]
	var zs: PackedFloat32Array = grid["zs"]
	var c_pts: int = int(grid["c_pts"])
	var r_pts: int = int(grid["r_pts"])

	for ri in r_pts - 1:
		var y0: float = ys[ri]
		var y1: float = ys[ri + 1]
		var zrow0: int = ri * c_pts
		var zrow1: int = zrow0 + c_pts
		for ci in c_pts - 1:
			var x0: float = xs[ci]
			var x1: float = xs[ci + 1]
			var va := Vector3(x0, y0, zs[zrow0 + ci])
			var vb := Vector3(x1, y0, zs[zrow0 + ci + 1])
			var vc := Vector3(x0, y1, zs[zrow1 + ci])
			var vd := Vector3(x1, y1, zs[zrow1 + ci + 1])

			var n1: Vector3 = (vb - va).cross(vc - va).normalized()
			if n1.z < 0.0:
				n1 = -n1
			if n1.y >= 0.02:
				var hy1: float = AscentMath.raycast_vertical_tri(px, pz, va, vb, vc)
				if not is_nan(hy1) and hy1 <= py + max_step_up and hy1 > best_y:
					best_y = hy1
					best_n = n1

			var n2: Vector3 = (vd - vb).cross(vc - vb).normalized()
			if n2.z < 0.0:
				n2 = -n2
			if n2.y >= 0.02:
				var hy2: float = AscentMath.raycast_vertical_tri(px, pz, vb, vd, vc)
				if not is_nan(hy2) and hy2 <= py + max_step_up and hy2 > best_y:
					best_y = hy2
					best_n = n2

	for cv in get_nearby_caves(px, py):
		var cpos: Vector3 = cv.pos
		var max_r: float = cv.bound_r + 2.0
		if absf(px - cpos.x) > max_r or absf(py - cpos.y) > max_r or absf(pz - cpos.z) > max_r:
			continue
		var lx: float = px - cpos.x
		var lz: float = pz - cpos.z
		var ly: float = py - cpos.y
		var cverts: PackedVector3Array = cv.verts
		var cnorms: PackedVector3Array = cv.norms
		var tri_count: int = cverts.size() / 3
		for ti in tri_count:
			var idx3: int = ti * 3
			var nc: Vector3 = cnorms[idx3]
			if nc.y < 0.14:
				continue
			var hy_c: float = AscentMath.raycast_vertical_tri(lx, lz, cverts[idx3], cverts[idx3 + 1], cverts[idx3 + 2])
			if not is_nan(hy_c) and hy_c <= ly + 1.25 and hy_c >= ly - 2.4:
				var world_hy: float = cpos.y + hy_c
				if world_hy > best_y:
					best_y = world_hy
					best_n = nc

	return {"y": best_y, "nx": best_n.x, "ny": best_n.y, "nz": best_n.z}


func raycast_mountain_surface(camera: Camera3D, px: float, py: float, max_dist: float = 3.4) -> Dictionary:
	var ray_dir: Vector3 = -camera.global_transform.basis.z.normalized()
	var orig: Vector3 = camera.global_position
	var best_t: float = max_dist
	var hit_pos := Vector3.ZERO
	var hit_norm := Vector3.UP
	var found: bool = false

	var grid: Dictionary = _sample_local_patch_grid(px, py + 1.2, -2, 2, -3, 3)
	var xs: PackedFloat32Array = grid["xs"]
	var ys: PackedFloat32Array = grid["ys"]
	var zs: PackedFloat32Array = grid["zs"]
	var c_pts: int = int(grid["c_pts"])
	var r_pts: int = int(grid["r_pts"])

	for ri in r_pts - 1:
		var y0: float = ys[ri]
		var y1: float = ys[ri + 1]
		var zrow0: int = ri * c_pts
		var zrow1: int = zrow0 + c_pts
		for ci in c_pts - 1:
			var x0: float = xs[ci]
			var x1: float = xs[ci + 1]
			var va := Vector3(x0, y0, zs[zrow0 + ci])
			var vb := Vector3(x1, y0, zs[zrow0 + ci + 1])
			var vc := Vector3(x0, y1, zs[zrow1 + ci])
			var vd := Vector3(x1, y1, zs[zrow1 + ci + 1])

			var t1: float = AscentMath.ray_triangle_intersect(orig, ray_dir, va, vb, vc)
			if not is_nan(t1) and t1 < best_t:
				best_t = t1
				hit_pos = orig + ray_dir * t1
				hit_norm = (vb - va).cross(vc - va).normalized()
				if hit_norm.z < 0.0:
					hit_norm = -hit_norm
				found = true

			var t2: float = AscentMath.ray_triangle_intersect(orig, ray_dir, vb, vd, vc)
			if not is_nan(t2) and t2 < best_t:
				best_t = t2
				hit_pos = orig + ray_dir * t2
				hit_norm = (vd - vb).cross(vc - vb).normalized()
				if hit_norm.z < 0.0:
					hit_norm = -hit_norm
				found = true

	for cv in get_nearby_caves(px, py):
		var cpos: Vector3 = cv.pos
		var max_r: float = cv.bound_r + max_dist + 2.0
		if absf(px - cpos.x) > max_r or absf(py - cpos.y) > max_r:
			continue
		var loc_orig: Vector3 = orig - cpos
		var cverts: PackedVector3Array = cv.verts
		var cnorms: PackedVector3Array = cv.norms
		var tri_count: int = cverts.size() / 3
		for ti in tri_count:
			var idx3: int = ti * 3
			var tc: float = AscentMath.ray_triangle_intersect(loc_orig, ray_dir, cverts[idx3], cverts[idx3 + 1], cverts[idx3 + 2])
			if not is_nan(tc) and tc < best_t:
				best_t = tc
				hit_pos = orig + ray_dir * tc
				hit_norm = cnorms[idx3]
				found = true

	if not found:
		return {}
	return {"pos": hit_pos, "normal": hit_norm, "dist": best_t}


func check_player_sheltered(px: float, py: float, pz: float, wx: float, wz: float) -> bool:
	for s in get_nearby_shelters(px, py):
		if sqrt((s.x - px) * (s.x - px) + (s.z - pz) * (s.z - pz)) < s.radius and absf(s.y - py) < 3.6:
			return true

	for o in get_nearby_obstacles(px, py):
		if o.radius < 1.0:
			continue
		var dx: float = o.x - px
		var dz: float = o.z - pz
		var dist: float = sqrt(dx * dx + dz * dz)
		if dist < o.radius + 2.0 and py < o.top_y + 0.1:
			var d_len: float = dist if dist > 0.0001 else 1.0
			var dot_val: float = (dx * wx + dz * wz) / d_len
			if dot_val > 0.35:
				return true

	return false
