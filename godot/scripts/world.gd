@tool
class_name MountainWorld
extends Node3D

const CHUNK_W: float = 80.0
const CHUNK_D: float = 80.0
const TREE_LOD_DIST: float = 320.0
const GRASS_VIS_DIST: float = 220.0
const SMALL_STONE_VIS_DIST: float = 220.0

var _max_in_flight: int = 8


class ChunkData:
	var group: Node3D
	var obstacles: Array[AscentWorldFeatures.ObstacleData] = []
	var shelters: Array[AscentWorldFeatures.ShelterData] = []
	var anchors: Array[AscentWorldFeatures.AnchorPointData] = []
	var caves: Array[AscentWorldFeatures.CaveColliderData] = []


var settings: AscentSettings
var bounds: AscentSettings.StageBounds
var voxel_gen: AscentVoxelGen
var active_chunks: Dictionary = {}

var _voxel_terrain: VoxelLodTerrain
var _voxel_viewer: VoxelViewer

var shared_materials: Array[ShaderMaterial] = []
var terrain_mat: ShaderMaterial
var boulder_mat: ShaderMaterial
var trunk_mat: ShaderMaterial
var pine_mat: ShaderMaterial
var snag_mat: ShaderMaterial
var shrub_mat: ShaderMaterial
var grass_mat: ShaderMaterial
var log_mat: ShaderMaterial
var ruin_mat: ShaderMaterial
var flag_mat: ShaderMaterial
var fissure_mat: ShaderMaterial

var boulder_meshes: Array[ArrayMesh] = []
var trunk_meshes: Array[ArrayMesh] = []
var pine_foliage_meshes: Array[ArrayMesh] = []
var pine_foliage_lod_meshes: Array[ArrayMesh] = []
var snag_mesh: ArrayMesh
var grass_mesh: ArrayMesh
var log_mesh: ArrayMesh
var ruin_mesh: ArrayMesh
var flag_pole_mesh: ArrayMesh
var flag_pennant_mesh: ArrayMesh

var _terrain_shader: Shader
var _prop_shader: Shader
var _foliage_shader: Shader
var _grass_shader: Shader
var _fissure_shader: Shader

var chunk_debug_visible: bool = false

# Async lightweight prop chunk streaming via WorkerThreadPool (ZERO terrain mesh work in GDScript!)
var _queue_mutex := Mutex.new()
var _in_flight: Dictionary = {}
var _pending_payloads: Dictionary = {}
var _active_task_ids: Array[int] = []
var _generation_id: int = 0
var _shutting_down: bool = false

var _last_stream_cx: int = 999999
var _last_stream_cz: int = 999999
var _last_stream_dist: float = -1.0
var _cached_wanted: Dictionary = {}
var _ordered_wanted: Array[Vector2i] = []
var _free_queue: Array[Node3D] = []


func _ready() -> void:
	if not Engine.is_editor_hint():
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
	for fn in _free_queue:
		if is_instance_valid(fn):
			fn.queue_free()
	_free_queue.clear()


func _init_resources() -> void:
	if terrain_mat != null:
		return

	_terrain_shader = load("res://scripts/shaders/voxel_terrain.gdshader")
	_prop_shader = load("res://scripts/shaders/prop_curve_fog.gdshader")
	_foliage_shader = load("res://scripts/shaders/foliage_wind.gdshader")
	_grass_shader = load("res://scripts/shaders/grass_wind.gdshader")
	_fissure_shader = load("res://scripts/shaders/fissure_decal.gdshader")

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

	ruin_mat = _make_prop_mat(Color.html("#363c48"), 0.86, 0.0)
	flag_mat = _make_prop_mat(Color.html("#b8332a"), 0.80, 0.0)

	fissure_mat = ShaderMaterial.new()
	fissure_mat.shader = _fissure_shader
	fissure_mat.set_shader_parameter("u_crack_tex", AscentWorldFeatures.make_fissure_texture())
	fissure_mat.set_shader_parameter("u_roughness", 0.94)

	shared_materials = [
		terrain_mat,
		boulder_mat,
		trunk_mat,
		pine_mat,
		snag_mat,
		shrub_mat,
		grass_mat,
		log_mat,
		ruin_mat,
		flag_mat,
		fissure_mat,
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
	grass_mesh = AscentPropMeshes.build_grass_tuft_mesh()
	log_mesh = AscentPropMeshes.build_fallen_log_mesh()
	ruin_mesh = AscentPropMeshes.build_monolith_mesh()
	flag_pole_mesh = AscentPropMeshes.build_flag_pole_mesh()
	flag_pennant_mesh = AscentPropMeshes.build_flag_pennant_mesh()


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


func setup(initial_settings: AscentSettings) -> void:
	var old := get_node_or_null("EditorPreview")
	if old != null:
		old.queue_free()

	_max_in_flight = clampi(maxi(4, OS.get_processor_count() - 2), 4, 12)
	settings = initial_settings.clone()
	bounds = settings.get_stage_bounds()
	_init_resources()
	_sync_terrain_shader_uniforms()

	voxel_gen = AscentVoxelGen.new()
	voxel_gen.configure(settings)
	_build_voxel_terrain_node()


func _sync_terrain_shader_uniforms() -> void:
	RenderingServer.global_shader_parameter_set("g_terrain_tex_enabled", 1.0 if settings.terrain_texture_enabled else 0.0)
	RenderingServer.global_shader_parameter_set("g_poly_faceting", settings.poly_faceting)
	RenderingServer.global_shader_parameter_set("g_stage2_y", bounds.II)
	RenderingServer.global_shader_parameter_set("g_stage3_y", bounds.III)
	RenderingServer.global_shader_parameter_set("g_stage4_y", bounds.IV)


func _build_voxel_terrain_node() -> void:
	if is_instance_valid(_voxel_terrain):
		_voxel_terrain.queue_free()
		_voxel_terrain = null

	var view_dist: int = int(clampf(settings.render_distance * 1.65, 950.0, 2400.0))

	if not is_instance_valid(_voxel_viewer):
		_voxel_viewer = VoxelViewer.new()
		_voxel_viewer.name = "VoxelViewer"
		_voxel_viewer.requires_visuals = true
		_voxel_viewer.requires_collisions = true
		_voxel_viewer.position = Vector3(0.0, 4.0, voxel_gen.compute_base_z(4.0))
		add_child(_voxel_viewer)
	_voxel_viewer.view_distance = view_dist

	_voxel_terrain = VoxelLodTerrain.new()
	_voxel_terrain.name = "VoxelMountain"
	_voxel_terrain.streaming_system = VoxelLodTerrain.STREAMING_SYSTEM_CLIPBOX
	var mesher := VoxelMesherTransvoxel.new()
	mesher.transitions_enabled = true
	mesher.mesh_optimization_enabled = true
	mesher.mesh_optimization_error_threshold = 0.08
	mesher.mesh_optimization_target_ratio = 0.30
	_voxel_terrain.mesher = mesher
	_voxel_terrain.generator = voxel_gen.build_voxel_generator_graph()
	_voxel_terrain.material = terrain_mat
	_voxel_terrain.voxel_bounds = AABB(Vector3(-16384.0, -512.0, -32768.0), Vector3(32768.0, 16384.0, 34816.0))
	_voxel_terrain.mesh_block_size = 16
	_voxel_terrain.lod_count = 6
	_voxel_terrain.lod_distance = 110.0
	_voxel_terrain.secondary_lod_distance = 110.0
	_voxel_terrain.view_distance = view_dist
	_voxel_terrain.lod_fade_duration = 0.0
	_voxel_terrain.generate_collisions = true
	_voxel_terrain.collision_layer = 1
	_voxel_terrain.collision_mask = 1
	_voxel_terrain.collision_lod_count = 2
	_voxel_terrain.collision_update_delay = 0
	_voxel_terrain.threaded_update_enabled = true
	_voxel_terrain.debug_draw_enabled = chunk_debug_visible
	add_child(_voxel_terrain)


func get_bounds() -> AscentSettings.StageBounds:
	return bounds


func _resolve_ref_z(py: float, pz: float) -> float:
	if not is_nan(pz):
		return pz
	return voxel_gen.compute_base_z(py)


func get_chunk_coords_at(px: float, py: float, pz: float = NAN) -> Vector2i:
	var ref_z: float = _resolve_ref_z(py, pz)
	return Vector2i(int(floorf(px / CHUNK_W)), int(floorf(ref_z / CHUNK_D)))


func set_chunk_debug_visible(vis: bool, _px: float, _py: float, _pz: float = NAN) -> void:
	chunk_debug_visible = vis
	if is_instance_valid(_voxel_terrain):
		_voxel_terrain.debug_draw_enabled = vis
		_voxel_terrain.debug_draw_active_mesh_blocks = vis


func update_settings(next: AscentSettings, rebuild: bool, px: float, py: float, pz: float = NAN) -> void:
	settings = next.clone()
	bounds = settings.get_stage_bounds()
	_sync_terrain_shader_uniforms()
	var view_dist: int = int(clampf(settings.render_distance * 1.65, 950.0, 2400.0))
	if is_instance_valid(_voxel_viewer):
		_voxel_viewer.view_distance = view_dist
	if is_instance_valid(_voxel_terrain):
		_voxel_terrain.view_distance = view_dist
	_last_stream_dist = -1.0
	if rebuild:
		rebuild_all_chunks(px, py, pz)


func rebuild_all_chunks(px: float, py: float, pz: float = NAN) -> void:
	_queue_mutex.lock()
	_generation_id += 1
	_in_flight.clear()
	_pending_payloads.clear()
	_queue_mutex.unlock()

	_cached_wanted.clear()
	_ordered_wanted.clear()
	_last_stream_dist = -1.0
	for fn in _free_queue:
		if is_instance_valid(fn):
			fn.queue_free()
	_free_queue.clear()
	for key in active_chunks.keys():
		var data: ChunkData = active_chunks[key]
		if is_instance_valid(data.group):
			data.group.queue_free()
	active_chunks.clear()

	voxel_gen.configure(settings)
	_build_voxel_terrain_node()
	update_streaming_chunks(px, py, false, 16, pz)


# Fast native C++ SDF surface queries (matches VoxelLodTerrain mesh bit-for-bit!)
func get_mountain_y_at(x: float, z: float, y_hint: float = NAN) -> float:
	return voxel_gen.find_surface_y_at(x, z, y_hint)


func get_surface_y_fast(x: float, z: float, y_hint: float = NAN) -> float:
	return voxel_gen.find_surface_y_at(x, z, y_hint)


func get_mountain_z_at(x: float, y: float) -> float:
	return voxel_gen.find_surface_z_at(x, y)


func get_surface_z_fast(x: float, y: float) -> float:
	return voxel_gen.find_surface_z_at(x, y)


func get_surface_normal_fast(x: float, z: float, y_hint: float = NAN) -> Vector3:
	var sy: float = voxel_gen.find_surface_y_at(x, z, y_hint)
	return voxel_gen.eval_normal(x, sy, z)


func get_ice_factor_at(x: float, y: float) -> float:
	if y < bounds.III + 4.0:
		return 0.0
	var bz: float = voxel_gen.compute_base_z(y)
	var ice_n: float = voxel_gen.noise_detail.get_noise_3d(x * 0.65, y * 0.65, bz * 0.65) * 0.5 + 0.5
	var thresh: float = 0.60 if y < bounds.IV else 0.53
	return AscentMath.smoothstep_val(thresh - 0.05, thresh + 0.06, ice_n) * AscentMath.smoothstep_val(bounds.III + 4.0, bounds.III + 38.0, y)


func get_surface_material_at(x: float, y: float) -> String:
	if y >= bounds.III + 4.0 and get_ice_factor_at(x, y) > 0.42:
		return "ice"
	if y >= bounds.III - 18.0:
		return "snow"
	if y < bounds.II + 14.0:
		return "grass" if y < bounds.II - 10.0 else "dirt"
	return "rock"


func get_water_depth_at(_px: float, _py: float, _pz: float) -> float:
	return 0.0


func get_water_proximity_at(_px: float, _py: float) -> float:
	return 0.0


static func _set_vis_range(inst: GeometryInstance3D, begin_d: float, end_d: float) -> void:
	inst.visibility_range_begin = begin_d
	inst.visibility_range_end = end_d
	inst.visibility_range_begin_margin = 10.0 if begin_d > 0.0 else 0.0
	inst.visibility_range_end_margin = 10.0 if end_d > 0.0 else 0.0
	inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED


func _build_prop_chunk_node(payload: Dictionary) -> Node3D:
	var group := Node3D.new()

	var tree_xforms: Array = payload["tree_xforms"]
	for v_idx in tree_xforms.size():
		var tx_list: Array = tree_xforms[v_idx]
		if tx_list.is_empty():
			continue
		group.add_child(AscentWorldFeatures.make_prop_multimesh(trunk_meshes[v_idx], trunk_mat, tx_list))
		var near_f: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh(pine_foliage_meshes[v_idx], pine_mat, tx_list)
		_set_vis_range(near_f, 0.0, TREE_LOD_DIST)
		group.add_child(near_f)
		var far_f: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh(pine_foliage_lod_meshes[v_idx], pine_mat, tx_list, false)
		_set_vis_range(far_f, TREE_LOD_DIST, 0.0)
		group.add_child(far_f)

	var snag_xforms: Array = payload["snag_xforms"]
	if not snag_xforms.is_empty():
		group.add_child(AscentWorldFeatures.make_prop_multimesh(snag_mesh, snag_mat, snag_xforms))

	var grass_xforms: Array = payload["grass_xforms"]
	if not grass_xforms.is_empty():
		var g_inst: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh(grass_mesh, grass_mat, grass_xforms, false)
		g_inst.extra_cull_margin = 4.0
		_set_vis_range(g_inst, 0.0, GRASS_VIS_DIST)
		group.add_child(g_inst)

	var log_xforms: Array = payload["log_xforms"]
	if not log_xforms.is_empty():
		group.add_child(AscentWorldFeatures.make_prop_multimesh(log_mesh, log_mat, log_xforms))

	var boulder_xforms: Array = payload["boulder_xforms"]
	for v_idx in boulder_xforms.size():
		var b_list: Array = boulder_xforms[v_idx]
		if b_list.is_empty():
			continue
		var cast_s: bool = (v_idx <= 2 or v_idx == 5 or v_idx == 6 or v_idx == 7)
		var b_inst: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh(boulder_meshes[v_idx], boulder_mat, b_list, cast_s)
		if v_idx == 3 or v_idx == 4 or v_idx == 8:
			_set_vis_range(b_inst, 0.0, SMALL_STONE_VIS_DIST)
		group.add_child(b_inst)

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


func _commit_prop_payload(payload: Dictionary) -> void:
	var key: Vector2i = payload["key"]
	if active_chunks.has(key):
		return
	var group: Node3D = _build_prop_chunk_node(payload)
	var data := ChunkData.new()
	data.group = group
	data.obstacles.assign(payload["obstacles"])
	data.shelters.assign(payload["shelters"])
	data.anchors.assign(payload["anchors"])
	add_child(group)
	active_chunks[key] = data


func _enqueue_prop_chunk_async(cx: int, cz: int, key: Vector2i) -> void:
	_queue_mutex.lock()
	if _in_flight.has(key) or _pending_payloads.has(key) or _shutting_down:
		_queue_mutex.unlock()
		return
	_in_flight[key] = true
	var gen_id: int = _generation_id
	_queue_mutex.unlock()

	var vg_ref: AscentVoxelGen = voxel_gen
	var task_id: int = WorkerThreadPool.add_task(func() -> void:
		var payload: Dictionary = AscentWorldFeatures.populate_voxel_chunk_features(cx, cz, vg_ref)
		payload["key"] = key
		payload["gen_id"] = gen_id
		_queue_mutex.lock()
		_in_flight.erase(key)
		if not _shutting_down and gen_id == _generation_id:
			_pending_payloads[key] = payload
		_queue_mutex.unlock()
	)
	_active_task_ids.append(task_id)


func update_streaming_chunks(px: float, py: float, instant: bool = false, _max_budget: int = 8, pz: float = NAN) -> void:
	# 1. Move native C++ VoxelViewer immediately — ZERO main-thread blocking on warps!
	var ref_z: float = _resolve_ref_z(py, pz)
	if is_instance_valid(_voxel_viewer):
		var target_vpos := Vector3(px, py, ref_z)
		if instant or _voxel_viewer.global_position.distance_squared_to(target_vpos) > 2.25:
			_voxel_viewer.global_position = target_vpos

	# 2. Release completed background prop tasks cleanly
	for i in range(_active_task_ids.size() - 1, -1, -1):
		var tid: int = _active_task_ids[i]
		if WorkerThreadPool.is_task_completed(tid):
			WorkerThreadPool.wait_for_task_completion(tid)
			_active_task_ids.remove_at(i)

	var freed: int = 0
	while not _free_queue.is_empty() and freed < 8:
		var fn: Node3D = _free_queue.pop_back()
		if is_instance_valid(fn):
			fn.queue_free()
		freed += 1

	# 3. Stream lightweight prop cells asynchronously around player (terrain is already 100% C++ VoxelLodTerrain!)
	var cur_cx: int = int(floorf(px / CHUNK_W))
	var cur_cz: int = int(floorf(ref_z / CHUNK_D))
	var prop_dist: float = clampf(settings.render_distance * 0.72, 240.0, 440.0)
	var grid_changed: bool = (
		instant
		or cur_cx != _last_stream_cx
		or cur_cz != _last_stream_cz
		or not is_equal_approx(prop_dist, _last_stream_dist)
	)

	if grid_changed:
		_last_stream_cx = cur_cx
		_last_stream_cz = cur_cz
		_last_stream_dist = prop_dist

		var rad: int = clampi(int(ceilf(prop_dist / CHUNK_W)), 3, 6)
		var wanted: Dictionary = {}
		var scored: Array[Dictionary] = []
		var max_d_sq: float = prop_dist * prop_dist
		for dz in range(-rad, rad + 1):
			var cz_c: int = cur_cz + dz
			if cz_c > 4:
				continue
			var mid_dz: float = (float(cz_c) + 0.5) * CHUNK_D - ref_z
			for dx in range(-rad, rad + 1):
				var cx_c: int = cur_cx + dx
				var mid_dx: float = (float(cx_c) + 0.5) * CHUNK_W - px
				var d_sq: float = mid_dx * mid_dx + mid_dz * mid_dz
				if d_sq > max_d_sq and (absi(dx) > 1 or absi(dz) > 1):
					continue
				var key := Vector2i(cx_c, cz_c)
				wanted[key] = true
				scored.append({"key": key, "d": int(d_sq)})
		scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["d"]) < int(b["d"]))
		_cached_wanted = wanted
		_ordered_wanted.clear()
		for item in scored:
			_ordered_wanted.append(item["key"])

		var to_remove: Array[Vector2i] = []
		for key in active_chunks.keys():
			if not _cached_wanted.has(key):
				to_remove.append(key)
		for key in to_remove:
			var old_c: ChunkData = active_chunks[key]
			old_c.group.visible = false
			_free_queue.append(old_c.group)
			active_chunks.erase(key)

	var ready_keys: Array[Vector2i] = []
	var in_flight_snap: Dictionary
	var pending_snap: Dictionary = {}
	var cur_gen: int
	var in_flight_count: int

	_queue_mutex.lock()
	cur_gen = _generation_id
	if not _pending_payloads.is_empty():
		var stale: Array[Vector2i] = []
		for pk_v in _pending_payloads.keys():
			var pk: Vector2i = pk_v
			if not _cached_wanted.has(pk) or active_chunks.has(pk):
				stale.append(pk)
		for sk in stale:
			_pending_payloads.erase(sk)
		for wk in _ordered_wanted:
			if _pending_payloads.has(wk):
				ready_keys.append(wk)
	for pk_v in _pending_payloads.keys():
		pending_snap[pk_v] = true
	in_flight_snap = _in_flight.duplicate()
	in_flight_count = _in_flight.size()
	_queue_mutex.unlock()

	var committed: int = 0
	for rk in ready_keys:
		if committed >= 8:
			break
		var payload: Dictionary = {}
		_queue_mutex.lock()
		if _pending_payloads.has(rk):
			payload = _pending_payloads[rk]
			_pending_payloads.erase(rk)
			pending_snap.erase(rk)
		_queue_mutex.unlock()
		if not payload.is_empty() and int(payload["gen_id"]) == cur_gen:
			_commit_prop_payload(payload)
			committed += 1

	if in_flight_count < _max_in_flight:
		for key in _ordered_wanted:
			if active_chunks.has(key) or in_flight_snap.has(key) or pending_snap.has(key):
				continue
			_enqueue_prop_chunk_async(key.x, key.y, key)
			in_flight_count += 1
			if in_flight_count >= _max_in_flight:
				break


func get_nearby_obstacles(px: float, py: float, pz: float = NAN) -> Array[AscentWorldFeatures.ObstacleData]:
	var result: Array[AscentWorldFeatures.ObstacleData] = []
	var ref_z: float = _resolve_ref_z(py, pz)
	var cur_cx: int = int(floorf(px / CHUNK_W))
	var cur_cz: int = int(floorf(ref_z / CHUNK_D))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := Vector2i(cur_cx + dx, cur_cz + dz)
			if active_chunks.has(key):
				result.append_array((active_chunks[key] as ChunkData).obstacles)
	return result


func get_nearby_shelters(px: float, py: float, pz: float = NAN) -> Array[AscentWorldFeatures.ShelterData]:
	var result: Array[AscentWorldFeatures.ShelterData] = []
	var ref_z: float = _resolve_ref_z(py, pz)
	var cur_cx: int = int(floorf(px / CHUNK_W))
	var cur_cz: int = int(floorf(ref_z / CHUNK_D))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := Vector2i(cur_cx + dx, cur_cz + dz)
			if active_chunks.has(key):
				result.append_array((active_chunks[key] as ChunkData).shelters)
	return result


func get_nearby_anchors(px: float, py: float, pz: float = NAN) -> Array[AscentWorldFeatures.AnchorPointData]:
	var result: Array[AscentWorldFeatures.AnchorPointData] = []
	var ref_z: float = _resolve_ref_z(py, pz)
	var cur_cx: int = int(floorf(px / CHUNK_W))
	var cur_cz: int = int(floorf(ref_z / CHUNK_D))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := Vector2i(cur_cx + dx, cur_cz + dz)
			if active_chunks.has(key):
				result.append_array((active_chunks[key] as ChunkData).anchors)
	return result


func get_nearby_caves(_px: float, _py: float, _pz: float = NAN) -> Array[AscentWorldFeatures.CaveColliderData]:
	return []


func find_aimed_anchor(camera: Camera3D, px: float, py: float, max_dist: float = 4.0, pz: float = NAN) -> Dictionary:
	var orig: Vector3 = camera.global_position
	var ray_dir: Vector3 = -camera.global_transform.basis.z.normalized()
	var best_score: float = INF
	var best_anchor: AscentWorldFeatures.AnchorPointData = null
	var best_dist: float = 0.0
	var ref_z: float = orig.z if is_nan(pz) else pz

	for anc in get_nearby_anchors(px, py, ref_z):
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


# Native Godot C++ Physics raycast against VoxelLodTerrain colliders with instant C++ SDF fallback!
func _raycast_voxel(from: Vector3, to: Vector3) -> Dictionary:
	if is_inside_tree():
		var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		if space != null:
			var q := PhysicsRayQueryParameters3D.create(from, to, 1)
			q.collide_with_areas = false
			q.collide_with_bodies = true
			var hit: Dictionary = space.intersect_ray(q)
			if not hit.is_empty():
				var hp: Vector3 = hit["position"]
				return {
					"pos": hp,
					"normal": (hit["normal"] as Vector3).normalized(),
					"dist": from.distance_to(hp),
				}
	var delta: Vector3 = to - from
	var d_len: float = delta.length()
	if d_len < 0.001:
		return {}
	return voxel_gen.raycast_sdf(from, delta / d_len, d_len)


func query_ground_at(px: float, py: float, pz: float) -> Dictionary:
	var hit: Dictionary = _raycast_voxel(Vector3(px, py + 1.4, pz), Vector3(px, py - 8.5, pz))
	if not hit.is_empty():
		var hp: Vector3 = hit["pos"]
		var hn: Vector3 = hit["normal"]
		if hn.y >= 0.05 and hp.y <= py + 1.4:
			return {"y": hp.y, "nx": hn.x, "ny": hn.y, "nz": hn.z}
	return {"y": -INF, "nx": 0.0, "ny": 1.0, "nz": 0.0}


func query_vehicle_ground_at(px: float, py: float, pz: float, max_step_up: float = 3.2) -> Dictionary:
	var hit: Dictionary = _raycast_voxel(Vector3(px, py + max_step_up, pz), Vector3(px, py - 10.0, pz))
	if not hit.is_empty():
		var hp: Vector3 = hit["pos"]
		var hn: Vector3 = hit["normal"]
		if hn.y >= 0.02 and hp.y <= py + max_step_up:
			return {"y": hp.y, "nx": hn.x, "ny": hn.y, "nz": hn.z}
	return {"y": -INF, "nx": 0.0, "ny": 1.0, "nz": 0.0}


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

	# Exact 3D SDF sphere collision works in all 360 deg + overhangs + walk-in 3D caves!
	for sphere_y in [0.65, 1.32, 1.66]:
		var s: float = voxel_gen.eval_sdf(out_px, out_py + sphere_y, out_pz)
		if s < player_radius:
			var n: Vector3 = voxel_gen.eval_normal(out_px, out_py + sphere_y, out_pz, 0.5)
			if n.y < max_walk_ny or sphere_y > 1.2:
				var pen: float = player_radius - s
				out_px += n.x * pen
				out_pz += n.z * pen
				if n.y < -0.20:
					out_py += n.y * pen
				var dot_v: float = out_vx * n.x + out_vz * n.z
				if dot_v < 0.0:
					out_vx -= dot_v * n.x
					out_vz -= dot_v * n.z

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

	var wall_r: float = clampf(body_radius * 0.62, 0.55, 0.85)
	for sphere_y in [0.68, 1.30]:
		var s: float = voxel_gen.eval_sdf(out_px, out_py + sphere_y, out_pz)
		if s < wall_r:
			var n: Vector3 = voxel_gen.eval_normal(out_px, out_py + sphere_y, out_pz, 0.65)
			if n.y < max_climb_ny or sphere_y > 1.0:
				var pen: float = wall_r - s
				out_px += n.x * pen
				out_pz += n.z * pen
				var dot_v: float = out_vx * n.x + out_vz * n.z
				if dot_v < 0.0:
					out_vx -= dot_v * n.x
					out_vz -= dot_v * n.z

	return {"px": out_px, "py": out_py, "pz": out_pz, "vx": out_vx, "vz": out_vz}


func raycast_mountain_surface(camera: Camera3D, _px: float, _py: float, max_dist: float = 3.4) -> Dictionary:
	var orig: Vector3 = camera.global_position
	var ray_dir: Vector3 = -camera.global_transform.basis.z.normalized()
	return _raycast_voxel(orig, orig + ray_dir * max_dist)


func check_player_sheltered(px: float, py: float, pz: float, wx: float, wz: float) -> bool:
	var origin := Vector3(px, py + 1.1, pz)
	# Overhead 3D cave roof or overhang shelter check!
	var up_hit: Dictionary = _raycast_voxel(origin, origin + Vector3(0.0, 14.0, 0.0))
	if not up_hit.is_empty():
		return true
	# Upwind rock cliff shelter check!
	var wind_dir := Vector3(wx, 0.22, wz).normalized()
	var wind_hit: Dictionary = _raycast_voxel(origin, origin + wind_dir * 8.5)
	if not wind_hit.is_empty():
		return true

	for o in get_nearby_obstacles(px, py, pz):
		if o.radius < 1.0:
			continue
		var dx: float = o.x - px
		var dz: float = o.z - pz
		var dist: float = sqrt(dx * dx + dz * dz)
		if dist < o.radius + 2.0 and py < o.top_y + 0.1:
			var d_len: float = dist if dist > 0.0001 else 1.0
			if (dx * wx + dz * wz) / d_len > 0.35:
				return true
	return false
