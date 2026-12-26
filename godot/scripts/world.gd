@tool
class_name MountainWorld
extends Node3D

const CHUNK_W: float = 80.0
const CHUNK_D: float = 80.0
const TREE_LOD_DIST: float = 360.0
const GRASS_VIS_DIST: float = 290.0
const SMALL_STONE_VIS_DIST: float = 240.0

var _max_in_flight: int = 12


class ChunkData:
	var group: Node3D
	var far_only: bool = false
	var obstacles: Array[AscentWorldFeatures.ObstacleData] = []
	var shelters: Array[AscentWorldFeatures.ShelterData] = []
	var anchors: Array[AscentWorldFeatures.AnchorPointData] = []
	var caves: Array[AscentWorldFeatures.CaveColliderData] = []


var settings: AscentSettings
var bounds: AscentSettings.StageBounds
var voxel_gen: AscentVoxelGen
var active_chunks: Dictionary = {}

const SurfaceNetsTerrainScript = preload("res://scripts/surface_nets_terrain.gd")

var _surface_terrain: Node3D
var _cached_voxel_graph: VoxelGeneratorGraph

var shared_materials: Array[ShaderMaterial] = []
var terrain_mat: ShaderMaterial
var boulder_mat: ShaderMaterial
var trunk_mat: ShaderMaterial
var pine_mat: ShaderMaterial
var snag_mat: ShaderMaterial
var shrub_mat: ShaderMaterial
var grass_mat: ShaderMaterial
var alpine_tussock_mat: ShaderMaterial
var log_mat: ShaderMaterial
var ruin_mat: ShaderMaterial
var flag_mat: ShaderMaterial
var fissure_mat: ShaderMaterial
var distant_lod_mat: ShaderMaterial
var alpine_rock_mat: ShaderMaterial
var ice_spike_mat: ShaderMaterial
var prop_vcol_mat: ShaderMaterial
const ORIGIN_SNAP: float = 512.0

var origin_x: float = 0.0
var origin_y: float = 0.0
var origin_z: float = 0.0

var _distant_lod_inst: MeshInstance3D
var _distant_lod_center_x: float = 0.0
var _distant_lod_center_y: float = 0.0
var _dlod_mutex := Mutex.new()
var _dlod_in_flight: bool = false
var _dlod_pending: Dictionary = {}
var _dlod_task_id: int = -1
var _dlod_gen_id: int = 0

var boulder_meshes: Array[ArrayMesh] = []
var s1_boulder_meshes: Array[Mesh] = []
var alpine_rock_meshes: Array[Mesh] = []
var ice_spike_meshes: Array[Mesh] = []
var extra_prop_meshes: Array[Mesh] = []
var trunk_meshes: Array[ArrayMesh] = []
var pine_foliage_meshes: Array[ArrayMesh] = []
var pine_foliage_lod_meshes: Array[ArrayMesh] = []
var snag_mesh: ArrayMesh
var grass_mesh: ArrayMesh
var log_mesh: Mesh
var ruin_mesh: ArrayMesh
var flag_pole_mesh: ArrayMesh
var flag_pennant_mesh: ArrayMesh

var _terrain_shader: Shader
var _prop_shader: Shader
var _foliage_shader: Shader
var _grass_shader: Shader
var _fissure_shader: Shader
var _distant_lod_shader: Shader

var chunk_debug_visible: bool = false
var _chunk_debug_inst: MeshInstance3D
var _chunk_debug_mat: StandardMaterial3D
var _last_debug_block := Vector3i(999999, 999999, 999999)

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
	if _dlod_task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_dlod_task_id)
		_dlod_task_id = -1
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
	_distant_lod_shader = load("res://scripts/shaders/distant_mountain_silhouette.gdshader")

	terrain_mat = ShaderMaterial.new()
	terrain_mat.shader = _terrain_shader
	var terrain_texs: Dictionary = AscentPropMeshes.build_terrain_detail_textures()
	terrain_mat.set_shader_parameter("u_detail_tex", terrain_texs["detail"])
	terrain_mat.set_shader_parameter("u_normal_tex", terrain_texs["normal"])
	if settings != null:
		terrain_mat.set_shader_parameter("u_stage_snow", settings.get_stage_snow_vec4())

	var pbr_dir: String = "res://assets/textures/pbr/"
	var t_cliff_col: Texture2D = _load_tex(pbr_dir + "cliff_color.jpg")
	var t_cliff_nrm: Texture2D = _load_tex(pbr_dir + "cliff_normal.jpg")
	var t_cliff_rgh: Texture2D = _load_tex(pbr_dir + "cliff_rough.jpg")
	var t_rock_col: Texture2D = _load_tex(pbr_dir + "rock_slab_color.jpg")
	var t_rock_nrm: Texture2D = _load_tex(pbr_dir + "rock_slab_normal.jpg")
	var t_rock_rgh: Texture2D = _load_tex(pbr_dir + "rock_slab_rough.jpg")
	var t_snow_col: Texture2D = _load_tex(pbr_dir + "snow_color.jpg")
	var t_snow_nrm: Texture2D = _load_tex(pbr_dir + "snow_normal.jpg")
	var t_snow_rgh: Texture2D = _load_tex(pbr_dir + "snow_rough.jpg")
	var t_dirt_col: Texture2D = _load_tex(pbr_dir + "dirt_color.jpg")
	var t_dirt_nrm: Texture2D = _load_tex(pbr_dir + "dirt_normal.jpg")
	var t_grass_col: Texture2D = _load_tex(pbr_dir + "grass_color.jpg")
	var t_grass_nrm: Texture2D = _load_tex(pbr_dir + "grass_normal.jpg")
	var t_bark_col: Texture2D = _load_tex(pbr_dir + "bark_color.jpg")
	var t_bark_nrm: Texture2D = _load_tex(pbr_dir + "bark_normal.jpg")
	var t_moss_col: Texture2D = _load_tex(pbr_dir + "moss_color.jpg")
	var t_moss_nrm: Texture2D = _load_tex(pbr_dir + "moss_normal.jpg")
	var t_ice_col: Texture2D = _load_tex(pbr_dir + "ice_color.jpg")
	var t_ice_nrm: Texture2D = _load_tex(pbr_dir + "ice_normal.jpg")
	var t_ice_rgh: Texture2D = _load_tex(pbr_dir + "ice_rough.jpg")
	var has_pbr_terrain: bool = (t_cliff_col != null and t_snow_col != null and t_dirt_col != null and t_grass_col != null and t_ice_col != null)
	if has_pbr_terrain:
		terrain_mat.set_shader_parameter("u_pbr_enabled", 1.0)
		terrain_mat.set_shader_parameter("u_cliff_col", t_cliff_col)
		terrain_mat.set_shader_parameter("u_cliff_nrm", t_cliff_nrm)
		terrain_mat.set_shader_parameter("u_cliff_rgh", t_cliff_rgh)
		terrain_mat.set_shader_parameter("u_snow_col", t_snow_col)
		terrain_mat.set_shader_parameter("u_snow_nrm", t_snow_nrm)
		terrain_mat.set_shader_parameter("u_snow_rgh", t_snow_rgh)
		terrain_mat.set_shader_parameter("u_dirt_col", t_dirt_col)
		terrain_mat.set_shader_parameter("u_dirt_nrm", t_dirt_nrm)
		terrain_mat.set_shader_parameter("u_grass_col", t_grass_col)
		terrain_mat.set_shader_parameter("u_grass_nrm", t_grass_nrm)
		terrain_mat.set_shader_parameter("u_ice_col", t_ice_col)
		terrain_mat.set_shader_parameter("u_ice_nrm", t_ice_nrm)

	boulder_mat = _make_prop_mat(Color(1.0, 1.0, 1.0), 0.90, 0.0)
	boulder_mat.set_shader_parameter("u_terrain_rock_match", 1.0)
	if t_rock_col != null and t_moss_col != null:
		boulder_mat.set_shader_parameter("u_use_pbr_tex", 1.0)
		boulder_mat.set_shader_parameter("u_pbr_uv_scale", 0.24)
		boulder_mat.set_shader_parameter("u_pbr_col", t_rock_col)
		boulder_mat.set_shader_parameter("u_pbr_nrm", t_rock_nrm)
		boulder_mat.set_shader_parameter("u_pbr_rgh", t_rock_rgh)
		boulder_mat.set_shader_parameter("u_pbr_top_col", t_moss_col)
		boulder_mat.set_shader_parameter("u_pbr_top_nrm", t_moss_nrm)
	trunk_mat = _make_prop_mat(Color.html("#6c5340"), 0.96, 0.0)
	snag_mat = _make_prop_mat(Color.html("#948a7e"), 0.94, 0.0)
	log_mat = _make_prop_mat(Color.html("#745a48"), 0.94, 0.0)
	if t_bark_col != null:
		for bm in [trunk_mat, log_mat]:
			bm.set_shader_parameter("u_use_pbr_tex", 1.0)
			bm.set_shader_parameter("u_pbr_uv_scale", 0.45)
			bm.set_shader_parameter("u_pbr_col", t_bark_col)
			bm.set_shader_parameter("u_pbr_nrm", t_bark_nrm)

	pine_mat = ShaderMaterial.new()
	pine_mat.shader = _foliage_shader
	pine_mat.set_shader_parameter("u_foliage_tex", AscentPropMeshes.build_pine_needle_texture())
	pine_mat.set_shader_parameter("u_alpha_scissor", 0.38)
	pine_mat.set_shader_parameter("u_albedo", Color.WHITE)
	pine_mat.set_shader_parameter("u_roughness", 0.88)
	pine_mat.set_shader_parameter("u_wind_strength", 0.22)
	if t_moss_col != null:
		pine_mat.set_shader_parameter("u_use_pbr_foliage", 1.0)
		pine_mat.set_shader_parameter("u_needle_detail_tex", t_moss_col)
		pine_mat.set_shader_parameter("u_needle_nrm_tex", t_moss_nrm)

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

	alpine_tussock_mat = ShaderMaterial.new()
	alpine_tussock_mat.shader = _grass_shader
	alpine_tussock_mat.set_shader_parameter("u_roughness", 0.90)
	alpine_tussock_mat.set_shader_parameter("u_wind_strength", 0.26)
	alpine_tussock_mat.set_shader_parameter("u_alpine_tussock", 1.0)

	ruin_mat = _make_prop_mat(Color.html("#363c48"), 0.86, 0.0)
	flag_mat = _make_prop_mat(Color.html("#b8332a"), 0.80, 0.0)

	fissure_mat = ShaderMaterial.new()
	fissure_mat.shader = _fissure_shader
	fissure_mat.set_shader_parameter("u_crack_tex", AscentWorldFeatures.make_fissure_texture())
	fissure_mat.set_shader_parameter("u_roughness", 0.94)

	distant_lod_mat = ShaderMaterial.new()
	distant_lod_mat.shader = _distant_lod_shader
	distant_lod_mat.render_priority = 0

	alpine_rock_mat = _make_prop_mat(Color(1.0, 1.0, 1.0), 0.90, 0.0)
	alpine_rock_mat.set_shader_parameter("u_terrain_rock_match", 1.0)
	alpine_rock_mat.set_shader_parameter("u_apron_blend", 1.0)
	alpine_rock_mat.set_shader_parameter("u_detail_tex", terrain_texs["detail"])
	if t_rock_col != null and t_snow_col != null:
		alpine_rock_mat.set_shader_parameter("u_use_pbr_tex", 1.0)
		alpine_rock_mat.set_shader_parameter("u_pbr_uv_scale", 0.11)
		alpine_rock_mat.set_shader_parameter("u_pbr_col", t_rock_col)
		alpine_rock_mat.set_shader_parameter("u_pbr_nrm", t_rock_nrm)
		alpine_rock_mat.set_shader_parameter("u_pbr_rgh", t_rock_rgh)
		alpine_rock_mat.set_shader_parameter("u_pbr_top_col", t_snow_col)
		alpine_rock_mat.set_shader_parameter("u_pbr_top_nrm", t_snow_nrm)
	if settings != null:
		alpine_rock_mat.set_shader_parameter("u_stage_snow", settings.get_stage_snow_vec4())
	alpine_rock_mat.set_shader_parameter("u_snow_cap_y", 1560.0)
	ice_spike_mat = _make_prop_mat(Color(1.0, 1.0, 1.0), 0.34, 0.0)
	ice_spike_mat.set_shader_parameter("u_terrain_rock_match", 1.0)
	ice_spike_mat.set_shader_parameter("u_apron_blend", 1.0)
	ice_spike_mat.set_shader_parameter("u_glacier_ice", 1.0)
	ice_spike_mat.set_shader_parameter("u_ice_rim", 0.0)
	ice_spike_mat.set_shader_parameter("u_detail_tex", terrain_texs["detail"])
	if t_ice_col != null and t_snow_col != null:
		ice_spike_mat.set_shader_parameter("u_use_pbr_tex", 1.0)
		ice_spike_mat.set_shader_parameter("u_pbr_uv_scale", 0.14)
		ice_spike_mat.set_shader_parameter("u_pbr_col", t_ice_col)
		ice_spike_mat.set_shader_parameter("u_pbr_nrm", t_ice_nrm)
		ice_spike_mat.set_shader_parameter("u_pbr_rgh", t_ice_rgh)
		ice_spike_mat.set_shader_parameter("u_pbr_top_col", t_snow_col)
		ice_spike_mat.set_shader_parameter("u_pbr_top_nrm", t_snow_nrm)
	if settings != null:
		ice_spike_mat.set_shader_parameter("u_stage_snow", settings.get_stage_snow_vec4())
	prop_vcol_mat = _make_prop_mat(Color(1.0, 1.0, 1.0), 0.88, 0.04)
	prop_vcol_mat.set_shader_parameter("u_snow_cap_y", 1560.0)

	shared_materials = [
		terrain_mat,
		boulder_mat,
		alpine_rock_mat,
		ice_spike_mat,
		prop_vcol_mat,
		trunk_mat,
		pine_mat,
		snag_mat,
		shrub_mat,
		grass_mat,
		alpine_tussock_mat,
		log_mat,
		ruin_mat,
		flag_mat,
		fissure_mat,
		distant_lod_mat,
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
	var glb_log: Mesh = _load_glb_mesh("res://assets/models/s1_fallen_log.glb")
	log_mesh = glb_log if glb_log != null else AscentPropMeshes.build_fallen_log_mesh()
	ruin_mesh = AscentPropMeshes.build_monolith_mesh()
	flag_pole_mesh = AscentPropMeshes.build_flag_pole_mesh()
	flag_pennant_mesh = AscentPropMeshes.build_flag_pennant_mesh()

	# Load Firewatch / Over-the-Hill chiseled beveled rock & cliff architecture kit
	s1_boulder_meshes = [
		_load_glb_mesh("res://assets/models/boulder_block_a.glb"),
		_load_glb_mesh("res://assets/models/boulder_block_b.glb"),
		_load_glb_mesh("res://assets/models/boulder_cluster_low.glb"),
	]
	alpine_rock_meshes = [
		_load_glb_mesh("res://assets/models/erratic_mega_a.glb"),           # 0: Whaleback split monolith
		_load_glb_mesh("res://assets/models/erratic_mega_b.glb"),           # 1: Frost-split twin erratic
		_load_glb_mesh("res://assets/models/erratic_mega_c.glb"),           # 2: Tiered alpine bedrock shelf
		_load_glb_mesh("res://assets/models/erratic_companion.glb"),        # 3: Heavy companion boulder
		_load_glb_mesh("res://assets/models/erratic_scree_cluster.glb"),    # 4: Embedded talus/scree cluster
		_load_glb_mesh("res://assets/models/erratic_flat_slab.glb"),        # 5: Wide flat stratified bedrock table
		_load_glb_mesh("res://assets/models/erratic_lone_monolith.glb"),    # 6: Iconic solitary glacial erratic
		_load_glb_mesh("res://assets/models/erratic_slope_outcrop_a.glb"),  # 7: Thick slope-embedded mountainside shoulder
		_load_glb_mesh("res://assets/models/erratic_slope_outcrop_b.glb"),  # 8: Tiered double-shelf mountainside outcrop
		_load_glb_mesh("res://assets/models/s2_stone_cairn.glb"),           # 9: Terrain-matched stacked alpine cairn
		_load_glb_mesh("res://assets/models/erratic_wide_bench.glb"),       # 10: Extra-wide flat stratified granite bench
		_load_glb_mesh("res://assets/models/erratic_tall_buttress_a.glb"),  # 11: Tall tapered hillside-embedded mountain rib
		_load_glb_mesh("res://assets/models/erratic_tall_buttress_b.glb"),  # 12: Stepped twin-fin tall hillside crag
		_load_glb_mesh("res://assets/models/erratic_square_slab_a.glb"),    # 13: Massive orthogonal flat-topped granite monolith block
		_load_glb_mesh("res://assets/models/erratic_square_slab_b.glb"),    # 14: Wide stepped twin-block granite terrace
		_load_glb_mesh("res://assets/models/erratic_wide_ledge_a.glb"),     # 15: Long broad square-shouldered hill-hugging shelf
		_load_glb_mesh("res://assets/models/erratic_wide_ledge_b.glb"),     # 16: Broad L-corner / bastion square granite block
		_load_glb_mesh("res://assets/models/erratic_square_companion.glb"),     # 17: Chunky square-wide medium partner block
		_load_glb_mesh("res://assets/models/erratic_square_monolith_tall.glb"), # 18: Tall wide-based square granite monolith
		_load_glb_mesh("res://assets/models/erratic_wide_terrace_steps.glb"),   # 19: Wide 3-tier descending rectangular granite steps
		_load_glb_mesh("res://assets/models/erratic_square_wedge_hill.glb"),    # 20: Wide square-shouldered hillside-embedded bastion
		_load_glb_mesh("res://assets/models/erratic_square_split_pair.glb"),    # 21: Frost-cleaved wide twin granite slab
	]
	ice_spike_meshes = [
		_load_glb_mesh("res://assets/models/alpine_ice_shelf_a.glb"),       # 0: Broad wind-fluted glacier blue-ice lens
		_load_glb_mesh("res://assets/models/alpine_ice_shelf_b.glb"),       # 1: Stepped wind-carved glacier ice terrace
	]
	# World-alive Stages I-IV stylized .glb prop kit (vertex-colored single-draw-call MultiMeshes)
	extra_prop_meshes = [
		_load_glb_mesh("res://assets/models/s1_tree_stump.glb"),       # 0
		_load_glb_mesh("res://assets/models/s1_trail_signpost.glb"),   # 1
		_load_glb_mesh("res://assets/models/s1_alpine_fern.glb"),      # 2
		_load_glb_mesh("res://assets/models/s2_stone_cairn.glb"),      # 3
		_load_glb_mesh("res://assets/models/s2_marker_pole.glb"),      # 4
		_load_glb_mesh("res://assets/models/s2_alpine_shrub.glb"),     # 5
		_load_glb_mesh("res://assets/models/s2_abandoned_crate.glb"),  # 6
		_load_glb_mesh("res://assets/models/s3_glacier_slab.glb"),     # 7
		_load_glb_mesh("res://assets/models/s3_rescue_beacon.glb"),    # 8
		_load_glb_mesh("res://assets/models/s3_torn_tent.glb"),        # 9
		_load_glb_mesh("res://assets/models/s4_prayer_flags.glb"),     # 10
		_load_glb_mesh("res://assets/models/s4_stone_monolith.glb"),   # 11
		_load_glb_mesh("res://assets/models/s2_krummholz_snag_a.glb"), # 12: Wind-sculpted bleached alpine timber snag
		_load_glb_mesh("res://assets/models/s2_krummholz_snag_b.glb"), # 13: Twin-forked weathered deadwood snag
	]


func _extract_first_mesh(node: Node) -> Mesh:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			return mi.mesh
	for child in node.get_children():
		var found: Mesh = _extract_first_mesh(child)
		if found != null:
			return found
	return null


func _load_tex(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var t: Variant = load(res_path)
		if t is Texture2D:
			return t as Texture2D
	return null


func apply_pbr_slot_textures(slot: String, col_tex: Texture2D, nrm_tex: Texture2D, rgh_tex: Texture2D = null) -> void:
	if terrain_mat == null:
		return
	match slot:
		"cliff":
			if col_tex != null:
				terrain_mat.set_shader_parameter("u_cliff_col", col_tex)
			if nrm_tex != null:
				terrain_mat.set_shader_parameter("u_cliff_nrm", nrm_tex)
			if rgh_tex != null:
				terrain_mat.set_shader_parameter("u_cliff_rgh", rgh_tex)
			terrain_mat.set_shader_parameter("u_pbr_enabled", 1.0)
		"rock_slab":
			for rm in [alpine_rock_mat, boulder_mat]:
				if rm != null:
					rm.set_shader_parameter("u_use_pbr_tex", 1.0)
					if col_tex != null:
						rm.set_shader_parameter("u_pbr_col", col_tex)
					if nrm_tex != null:
						rm.set_shader_parameter("u_pbr_nrm", nrm_tex)
					if rgh_tex != null:
						rm.set_shader_parameter("u_pbr_rgh", rgh_tex)
		"cliff_and_rock":
			apply_pbr_slot_textures("cliff", col_tex, nrm_tex, rgh_tex)
			apply_pbr_slot_textures("rock_slab", col_tex, nrm_tex, rgh_tex)
		"snow":
			if col_tex != null:
				terrain_mat.set_shader_parameter("u_snow_col", col_tex)
			if nrm_tex != null:
				terrain_mat.set_shader_parameter("u_snow_nrm", nrm_tex)
			if rgh_tex != null:
				terrain_mat.set_shader_parameter("u_snow_rgh", rgh_tex)
			for sm in [alpine_rock_mat, ice_spike_mat]:
				if sm != null:
					if col_tex != null:
						sm.set_shader_parameter("u_pbr_top_col", col_tex)
					if nrm_tex != null:
						sm.set_shader_parameter("u_pbr_top_nrm", nrm_tex)
		"dirt":
			if col_tex != null:
				terrain_mat.set_shader_parameter("u_dirt_col", col_tex)
			if nrm_tex != null:
				terrain_mat.set_shader_parameter("u_dirt_nrm", nrm_tex)
		"grass":
			if col_tex != null:
				terrain_mat.set_shader_parameter("u_grass_col", col_tex)
			if nrm_tex != null:
				terrain_mat.set_shader_parameter("u_grass_nrm", nrm_tex)
		"bark":
			for bm in [trunk_mat, log_mat]:
				if bm != null:
					bm.set_shader_parameter("u_use_pbr_tex", 1.0)
					if col_tex != null:
						bm.set_shader_parameter("u_pbr_col", col_tex)
					if nrm_tex != null:
						bm.set_shader_parameter("u_pbr_nrm", nrm_tex)
		"moss":
			if boulder_mat != null:
				if col_tex != null:
					boulder_mat.set_shader_parameter("u_pbr_top_col", col_tex)
				if nrm_tex != null:
					boulder_mat.set_shader_parameter("u_pbr_top_nrm", nrm_tex)
			if pine_mat != null:
				pine_mat.set_shader_parameter("u_use_pbr_foliage", 1.0)
				if col_tex != null:
					pine_mat.set_shader_parameter("u_needle_detail_tex", col_tex)
				if nrm_tex != null:
					pine_mat.set_shader_parameter("u_needle_nrm_tex", nrm_tex)
		"ice":
			if col_tex != null:
				terrain_mat.set_shader_parameter("u_ice_col", col_tex)
			if nrm_tex != null:
				terrain_mat.set_shader_parameter("u_ice_nrm", nrm_tex)
			if ice_spike_mat != null:
				ice_spike_mat.set_shader_parameter("u_use_pbr_tex", 1.0)
				if col_tex != null:
					ice_spike_mat.set_shader_parameter("u_pbr_col", col_tex)
				if nrm_tex != null:
					ice_spike_mat.set_shader_parameter("u_pbr_nrm", nrm_tex)
				if rgh_tex != null:
					ice_spike_mat.set_shader_parameter("u_pbr_rgh", rgh_tex)


func reset_pbr_slot_default(slot: String) -> void:
	var pbr_dir: String = "res://assets/textures/pbr/"
	if slot == "cliff_and_rock":
		reset_pbr_slot_default("cliff")
		reset_pbr_slot_default("rock_slab")
		return
	var col_t: Texture2D = _load_tex(pbr_dir + slot + "_color.jpg")
	var nrm_t: Texture2D = _load_tex(pbr_dir + slot + "_normal.jpg")
	var rgh_t: Texture2D = _load_tex(pbr_dir + slot + "_rough.jpg")
	apply_pbr_slot_textures(slot, col_t, nrm_t, rgh_t)


func _load_glb_mesh(res_path: String) -> Mesh:
	if ResourceLoader.exists(res_path):
		var packed: Variant = load(res_path)
		if packed is PackedScene:
			var inst: Node = (packed as PackedScene).instantiate()
			var m: Mesh = _extract_first_mesh(inst)
			inst.free()
			if m != null:
				return m
	return null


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

	_max_in_flight = clampi(OS.get_processor_count() - 2, 6, 12)
	settings = initial_settings.clone()
	bounds = settings.get_stage_bounds()
	_init_resources()
	_sync_terrain_shader_uniforms()

	voxel_gen = AscentVoxelGen.new()
	voxel_gen.configure(settings)
	_cached_voxel_graph = voxel_gen.build_surface_height_graph(VOXEL_SCALE)
	_build_voxel_terrain_node(Vector3(0.0, 4.0, voxel_gen.compute_base_z(4.0)))
	_rebuild_distant_mountain_lod(0.0)


func _rebuild_distant_mountain_lod(center_x: float, async_build: bool = true) -> void:
	if distant_lod_mat == null:
		return
	var vs1: float = voxel_gen._s1 if voxel_gen != null else 12.4
	var vs2: float = voxel_gen._s2 if voxel_gen != null else 2.35
	var vs3: float = voxel_gen._s3 if voxel_gen != null else 1.78
	var vs4: float = voxel_gen._s4 if voxel_gen != null else 1.38
	if not async_build:
		_distant_lod_center_x = center_x
		var lod_mesh: ArrayMesh = AscentTerrainGen.build_distant_mountain_lod_mesh(
			center_x,
			settings.overall_steepness,
			settings.cliff_coverage,
			settings.pass_width,
			settings.cliff_relief,
			bounds,
			vs1, vs2, vs3, vs4
		)
		_apply_distant_lod_mesh(lod_mesh, center_x)
		return

	_dlod_mutex.lock()
	if _dlod_in_flight:
		_dlod_mutex.unlock()
		return
	_dlod_in_flight = true
	_dlod_gen_id += 1
	var my_gen: int = _dlod_gen_id
	_dlod_mutex.unlock()

	if _dlod_task_id >= 0 and WorkerThreadPool.is_task_completed(_dlod_task_id):
		WorkerThreadPool.wait_for_task_completion(_dlod_task_id)
		_dlod_task_id = -1

	var s_steep: float = settings.overall_steepness
	var s_ccov: float = settings.cliff_coverage
	var s_pw: float = settings.pass_width
	var s_crel: float = settings.cliff_relief
	var b_copy := AscentSettings.StageBounds.new(bounds.II, bounds.III, bounds.IV)
	_dlod_task_id = WorkerThreadPool.add_task(func() -> void:
		var raw: Dictionary = AscentTerrainGen.build_distant_mountain_lod_arrays(
			center_x, s_steep, s_ccov, s_pw, s_crel, b_copy, vs1, vs2, vs3, vs4
		)
		_dlod_mutex.lock()
		if not _shutting_down and my_gen == _dlod_gen_id:
			_dlod_pending = {"raw": raw, "center_x": center_x}
		_dlod_in_flight = false
		_dlod_mutex.unlock()
	, false, "DistantMountainLOD")


func to_render(wx: float, wy: float, wz: float) -> Vector3:
	return Vector3(wx - origin_x, wy - origin_y, wz - origin_z)


func get_origin_vec() -> Vector3:
	return Vector3(origin_x, origin_y, origin_z)


func update_render_origin(wx: float, wy: float, wz: float) -> Vector3:
	var first_far: bool = (origin_x == 0.0 and origin_y == 0.0 and origin_z == 0.0) and (absf(wx) > 256.0 or absf(wy) > 256.0 or absf(wz) > 256.0)
	if not first_far and absf(wx - origin_x) <= ORIGIN_SNAP and absf(wy - origin_y) <= ORIGIN_SNAP and absf(wz - origin_z) <= ORIGIN_SNAP:
		return Vector3.ZERO
	var new_ox: float = roundf(wx / ORIGIN_SNAP) * ORIGIN_SNAP
	var new_oy: float = roundf(wy / ORIGIN_SNAP) * ORIGIN_SNAP
	var new_oz: float = roundf(wz / ORIGIN_SNAP) * ORIGIN_SNAP
	var delta := Vector3(new_ox - origin_x, new_oy - origin_y, new_oz - origin_z)
	if delta == Vector3.ZERO:
		return Vector3.ZERO
	origin_x = new_ox
	origin_y = new_oy
	origin_z = new_oz
	var neg_orig := Vector3(-origin_x, -origin_y, -origin_z)
	RenderingServer.global_shader_parameter_set("g_world_origin", Vector3(origin_x, origin_y, origin_z))
	if is_instance_valid(_surface_terrain):
		_surface_terrain.set_render_origin(origin_x, origin_y, origin_z)
	for data in active_chunks.values():
		if data != null and is_instance_valid(data.group):
			data.group.position = neg_orig
	if is_instance_valid(_distant_lod_inst):
		_distant_lod_inst.position = neg_orig
	if is_instance_valid(_chunk_debug_inst):
		_chunk_debug_inst.position = neg_orig
	return delta


func _apply_distant_lod_mesh(lod_mesh: ArrayMesh, center_x: float) -> void:
	_distant_lod_center_x = center_x
	var show_sil: bool = settings == null or settings.show_distant_silhouette
	if is_instance_valid(_distant_lod_inst):
		_distant_lod_inst.mesh = lod_mesh
		_distant_lod_inst.material_override = distant_lod_mat
		_distant_lod_inst.position = Vector3(-origin_x, -origin_y, -origin_z)
		_distant_lod_inst.visible = show_sil
		distant_lod_mat.set_shader_parameter("u_lod_center", Vector3(center_x, 0.0, 0.0))
		return
	_distant_lod_inst = MeshInstance3D.new()
	_distant_lod_inst.name = "DistantMountainLOD"
	_distant_lod_inst.mesh = lod_mesh
	_distant_lod_inst.material_override = distant_lod_mat
	_distant_lod_inst.position = Vector3(-origin_x, -origin_y, -origin_z)
	_distant_lod_inst.visible = show_sil
	_distant_lod_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_distant_lod_inst.extra_cull_margin = 5500.0
	distant_lod_mat.set_shader_parameter("u_lod_center", Vector3(center_x, 0.0, 0.0))
	add_child(_distant_lod_inst)


func _poll_pending_distant_lod() -> void:
	if _dlod_task_id >= 0 and WorkerThreadPool.is_task_completed(_dlod_task_id):
		WorkerThreadPool.wait_for_task_completion(_dlod_task_id)
		_dlod_task_id = -1
	_dlod_mutex.lock()
	var pend: Dictionary = _dlod_pending
	if not pend.is_empty():
		_dlod_pending = {}
	_dlod_mutex.unlock()
	if not pend.is_empty():
		var raw: Dictionary = pend["raw"] as Dictionary
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = raw["verts"]
		arrays[Mesh.ARRAY_NORMAL] = raw["normals"]
		var lod_mesh := ArrayMesh.new()
		lod_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_apply_distant_lod_mesh(lod_mesh, float(pend["center_x"]))


func _sync_terrain_shader_uniforms() -> void:
	RenderingServer.global_shader_parameter_set("g_terrain_tex_enabled", 1.0 if settings.terrain_texture_enabled else 0.0)
	RenderingServer.global_shader_parameter_set("g_poly_faceting", settings.poly_faceting)
	RenderingServer.global_shader_parameter_set("g_stage2_y", bounds.II)
	RenderingServer.global_shader_parameter_set("g_stage3_y", bounds.III)
	RenderingServer.global_shader_parameter_set("g_stage4_y", bounds.IV)
	if terrain_mat != null and settings != null:
		terrain_mat.set_shader_parameter("u_stage_snow", settings.get_stage_snow_vec4())
	if alpine_rock_mat != null and settings != null:
		alpine_rock_mat.set_shader_parameter("u_stage_snow", settings.get_stage_snow_vec4())
	if ice_spike_mat != null and settings != null:
		ice_spike_mat.set_shader_parameter("u_stage_snow", settings.get_stage_snow_vec4())


const VOXEL_SCALE: float = 2.25
const VOXEL_BLOCK_SIZE: int = 16


func _apply_voxel_lod_profile(view_dist: float) -> void:
	if not is_instance_valid(_surface_terrain):
		return
	_surface_terrain.call("set_view_config", view_dist, settings.voxel_lods_enabled)


func _build_voxel_terrain_node(initial_pos: Vector3 = Vector3(NAN, NAN, NAN)) -> void:
	var view_dist: float = clampf(settings.render_distance, 300.0, 1800.0)
	var use_lods: bool = settings.voxel_lods_enabled

	if _cached_voxel_graph == null:
		_cached_voxel_graph = voxel_gen.build_surface_height_graph(VOXEL_SCALE)

	if is_instance_valid(_surface_terrain) and _surface_terrain.is_inside_tree():
		_surface_terrain.call("configure", voxel_gen, _cached_voxel_graph, terrain_mat, VOXEL_SCALE, view_dist, use_lods)
		_surface_terrain.call("set_generator", _cached_voxel_graph)
		if not is_nan(initial_pos.x):
			_surface_terrain.call("update_streaming", initial_pos, 0.016, true)
		return

	if is_instance_valid(_surface_terrain):
		_surface_terrain.queue_free()
		_surface_terrain = null

	_surface_terrain = SurfaceNetsTerrainScript.new()
	_surface_terrain.name = "SurfaceNetsMountain"
	_surface_terrain.call("configure", voxel_gen, _cached_voxel_graph, terrain_mat, VOXEL_SCALE, view_dist, use_lods)
	add_child(_surface_terrain)
	if not is_nan(initial_pos.x):
		_surface_terrain.call("update_streaming", initial_pos, 0.016, true)


func get_bounds() -> AscentSettings.StageBounds:
	return bounds


func _resolve_ref_z(py: float, pz: float) -> float:
	if not is_nan(pz):
		return pz
	return voxel_gen.compute_base_z(py)


func get_chunk_coords_at(px: float, py: float, pz: float = NAN) -> Vector2i:
	var ref_z: float = _resolve_ref_z(py, pz)
	return Vector2i(int(floorf(px / CHUNK_W)), int(floorf(ref_z / CHUNK_D)))


func _ensure_chunk_debug_overlay() -> void:
	if is_instance_valid(_chunk_debug_inst):
		return
	_chunk_debug_mat = StandardMaterial3D.new()
	_chunk_debug_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_chunk_debug_mat.vertex_color_use_as_albedo = true
	_chunk_debug_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_chunk_debug_mat.no_depth_test = false
	_chunk_debug_inst = MeshInstance3D.new()
	_chunk_debug_inst.name = "ChunkDebugWireframe"
	_chunk_debug_inst.material_override = _chunk_debug_mat
	_chunk_debug_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chunk_debug_inst.extra_cull_margin = 500.0
	_chunk_debug_inst.position = Vector3(-origin_x, -origin_y, -origin_z)
	_chunk_debug_inst.visible = chunk_debug_visible
	add_child(_chunk_debug_inst)


func _rebuild_chunk_debug_grid(px: float, py: float, pz: float) -> void:
	_ensure_chunk_debug_overlay()
	var block_w: float = float(VOXEL_BLOCK_SIZE) * VOXEL_SCALE
	var bx: int = int(floorf(px / block_w))
	var by: int = int(floorf(py / block_w))
	var bz: int = int(floorf(pz / block_w))
	var cur_blk := Vector3i(bx, by, bz)
	if cur_blk == _last_debug_block and _chunk_debug_inst.mesh != null:
		return
	_last_debug_block = cur_blk

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	var col_cur := Color(1.0, 0.86, 0.20, 0.95)
	var col_near := Color(0.20, 0.90, 1.0, 0.55)
	var col_far := Color(0.18, 0.65, 0.95, 0.25)

	for dx in range(-2, 3):
		for dy in range(-1, 2):
			for dz in range(-2, 3):
				var is_cur: bool = (dx == 0 and dy == 0 and dz == 0)
				var manh: int = absi(dx) + absi(dy) + absi(dz)
				if manh > 3:
					continue
				var col: Color = col_cur if is_cur else (col_near if manh <= 1 else col_far)
				var x0: float = float(bx + dx) * block_w
				var y0: float = float(by + dy) * block_w
				var z0: float = float(bz + dz) * block_w
				var x1: float = x0 + block_w
				var y1: float = y0 + block_w
				var z1: float = z0 + block_w
				var c000 := Vector3(x0, y0, z0)
				var c100 := Vector3(x1, y0, z0)
				var c110 := Vector3(x1, y1, z0)
				var c010 := Vector3(x0, y1, z0)
				var c001 := Vector3(x0, y0, z1)
				var c101 := Vector3(x1, y0, z1)
				var c111 := Vector3(x1, y1, z1)
				var c011 := Vector3(x0, y1, z1)
				var edges: Array[Vector3] = [
					c000, c100, c100, c110, c110, c010, c010, c000,
					c001, c101, c101, c111, c111, c011, c011, c001,
					c000, c001, c100, c101, c110, c111, c010, c011,
				]
				st.set_color(col)
				for v in edges:
					st.add_vertex(v)

	_chunk_debug_inst.mesh = st.commit()


func set_chunk_debug_visible(vis: bool, px: float, py: float, pz: float = NAN) -> void:
	chunk_debug_visible = vis
	_ensure_chunk_debug_overlay()
	_chunk_debug_inst.visible = vis
	if vis:
		_last_debug_block = Vector3i(999999, 999999, 999999)
		_rebuild_chunk_debug_grid(px, py, _resolve_ref_z(py, pz))


func update_settings(next: AscentSettings, rebuild: bool, px: float, py: float, pz: float = NAN) -> void:
	var lod_mode_changed: bool = (settings == null) or (next.voxel_lods_enabled != settings.voxel_lods_enabled)
	var view_dist_changed: bool = (settings == null) or not is_equal_approx(next.render_distance, settings.render_distance)
	settings = next.clone()
	bounds = settings.get_stage_bounds()
	_sync_terrain_shader_uniforms()
	if is_instance_valid(_distant_lod_inst):
		_distant_lod_inst.visible = settings.show_distant_silhouette
	var view_dist: float = clampf(settings.render_distance, 300.0, 1800.0)
	if (lod_mode_changed or view_dist_changed) and not rebuild and is_instance_valid(_surface_terrain):
		_apply_voxel_lod_profile(view_dist)
	if view_dist_changed or rebuild:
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
	_cached_voxel_graph = voxel_gen.build_surface_height_graph(VOXEL_SCALE)
	_build_voxel_terrain_node(Vector3(px, py, _resolve_ref_z(py, pz)))
	_rebuild_distant_mountain_lod(px)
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


func _stage1_treeline_limit_at(x: float, z: float) -> float:
	var s2_span: float = maxf(200.0, bounds.III - bounds.II)
	var ux: float = x + sin(z * 0.00105 + 1.1) * 380.0 + cos(x * 0.00085 - 0.7) * 190.0
	var uz: float = z + cos(x * 0.00100 - 0.6) * 260.0 + sin(z * 0.00095 + 1.4) * 140.0
	var w1: float = sin(ux * 0.0022 + uz * 0.0007 + 0.6) * 0.5 + 0.5
	var w2: float = cos(ux * 0.0044 - uz * 0.0018 + 2.0) * 0.5 + 0.5
	var w3: float = sin(ux * 0.0088 + uz * 0.0042 - 1.3) * 0.5 + 0.5
	var blend: float = w1 * 0.56 + w2 * 0.30 + w3 * 0.14
	var wave_t: float = AscentMath.smoothstep_val(0.14, 0.86, blend)
	return bounds.II + lerpf(s2_span * 0.22, s2_span * 0.52, wave_t)


func _stage_border_warp_at(x: float, z: float, phase: float, amp: float) -> float:
	var wx: float = x + sin(z * 0.0016 + phase) * 340.0 + cos(x * 0.0013 - phase * 0.7) * 220.0
	var wz: float = z + cos(x * 0.0015 - phase * 0.5) * 340.0 + sin(z * 0.0014 + phase * 1.1) * 190.0
	var w1: float = sin(wx * 0.0024 + wz * 0.0015 + phase)
	var w2: float = cos(wx * 0.0048 - wz * 0.0036 + phase * 1.7)
	var w3: float = sin(wx * 0.0095 + wz * 0.0072 - phase * 0.9)
	return (w1 * 0.54 + w2 * 0.30 + w3 * 0.16) * amp


func _stage1_trail_weight_at(x: float, y: float, z: float) -> float:
	var elev_mask: float = (1.0 - AscentMath.smoothstep_val(bounds.II - 10.0, bounds.II + 14.0, y)) * AscentMath.smoothstep_val(-32.0, -8.0, y)
	if elev_mask <= 0.001:
		return 0.0
	var main_cx: float = -4.0 + sin(z * 0.0042 + 0.35) * 44.0 + sin(z * 0.0108 - 1.15) * 19.0 + cos(z * 0.0021 + 0.80) * 28.0
	var main_w: float = 4.6 + sin(z * 0.017 + 0.6) * 0.85
	var d_main: float = absf(x - main_cx) / main_w
	var west_cx: float = -165.0 + sin(z * 0.0051 - 0.90) * 52.0 + cos(z * 0.0124 + 1.40) * 18.0
	var d_west: float = absf(x - west_cx) / 3.8
	var east_cx: float = 195.0 + cos(z * 0.0046 + 1.25) * 48.0 + sin(z * 0.0115 - 0.70) * 17.0
	var d_east: float = absf(x - east_cx) / 3.8
	var d_min: float = minf(d_main, minf(d_west, d_east))
	if d_min > 1.35:
		return 0.0
	return (1.0 - AscentMath.smoothstep_val(0.68, 1.20, d_min)) * elev_mask


static func _shader_fract(v: float) -> float:
	return v - floor(v)


static func _shader_hash21(px: float, py: float) -> float:
	var x: float = _shader_fract(px * 127.1)
	var y: float = _shader_fract(py * 311.7)
	var d: float = x * (x + 41.7) + y * (y + 41.7)
	x += d
	y += d
	return _shader_fract(x * y)


static func _shader_noise2d(px: float, py: float) -> float:
	var ix: float = floor(px)
	var iy: float = floor(py)
	var fx: float = px - ix
	var fy: float = py - iy
	var ux: float = fx * fx * (3.0 - 2.0 * fx)
	var uy: float = fy * fy * (3.0 - 2.0 * fy)
	var a: float = lerpf(_shader_hash21(ix, iy), _shader_hash21(ix + 1.0, iy), ux)
	var b: float = lerpf(_shader_hash21(ix, iy + 1.0), _shader_hash21(ix + 1.0, iy + 1.0), ux)
	return lerpf(a, b, uy)


static func _shader_s1_fbm(px: float, py: float) -> float:
	var v: float = _shader_noise2d(px, py) * 0.54
	var x1: float = px * 1.62 - py * 1.22 + 17.3
	var y1: float = px * 1.22 + py * 1.62 - 11.9
	v += _shader_noise2d(x1, y1) * 0.27
	var x2: float = x1 * 1.62 - y1 * 1.22 - 9.7
	var y2: float = x1 * 1.22 + y1 * 1.62 + 23.1
	v += _shader_noise2d(x2, y2) * 0.135
	return v / 0.945


static func _shader_hash31(px: float, py: float, pz: float) -> float:
	var x: float = _shader_fract(px * 0.1031)
	var y: float = _shader_fract(py * 0.1031)
	var z: float = _shader_fract(pz * 0.1031)
	var d: float = x * (y + 33.33) + y * (z + 33.33) + z * (x + 33.33)
	x += d
	y += d
	z += d
	return _shader_fract((x + y) * z)


static func _shader_vnoise3(px: float, py: float, pz: float) -> float:
	var ix: float = floor(px)
	var iy: float = floor(py)
	var iz: float = floor(pz)
	var fx: float = px - ix
	var fy: float = py - iy
	var fz: float = pz - iz
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	fz = fz * fz * (3.0 - 2.0 * fz)
	var nx00: float = lerpf(_shader_hash31(ix, iy, iz), _shader_hash31(ix + 1.0, iy, iz), fx)
	var nx10: float = lerpf(_shader_hash31(ix, iy + 1.0, iz), _shader_hash31(ix + 1.0, iy + 1.0, iz), fx)
	var nx01: float = lerpf(_shader_hash31(ix, iy, iz + 1.0), _shader_hash31(ix + 1.0, iy, iz + 1.0), fx)
	var nx11: float = lerpf(_shader_hash31(ix, iy + 1.0, iz + 1.0), _shader_hash31(ix + 1.0, iy + 1.0, iz + 1.0), fx)
	return lerpf(lerpf(nx00, nx10, fy), lerpf(nx01, nx11, fy), fz)


func get_surface_material_at(x: float, y: float, z: float = NAN, normal: Vector3 = Vector3.UP) -> String:
	var wz: float = z
	if is_nan(wz) and voxel_gen != null:
		wz = voxel_gen.compute_base_z(y)
	elif is_nan(wz):
		wz = 0.0
	var n_norm: Vector3 = normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
	var ny: float = clampf(n_norm.y, -1.0, 1.0)

	# 1. Exact mirror of voxel_terrain.gdshader per-stage snow coverage (u_stage_snow) & slope cutoff!
	var snow_v: Vector4 = settings.get_stage_snow_vec4() if settings != null else Vector4(0.0, 0.0, 0.55, 0.60)
	var s1_snow_band: float = 1.0 - AscentMath.smoothstep_val(bounds.II - 30.0, bounds.II + 60.0, y)
	var stage_warp_3: float = _stage_border_warp_at(x, wz, 1.35, 210.0)
	var stage_warp_4: float = _stage_border_warp_at(x, wz, 3.85, 240.0)
	var s3_w: float = AscentMath.smoothstep_val(bounds.III - 130.0, bounds.III + 155.0, y + stage_warp_3)
	var s4_w: float = AscentMath.smoothstep_val(bounds.IV - 75.0, bounds.IV + 90.0, y + stage_warp_4)
	var s2_snow_band: float = (1.0 - s1_snow_band) * (1.0 - s3_w)
	var s3_snow_band: float = s3_w * (1.0 - s4_w)
	var s4_snow_band: float = s4_w
	var stage_snow_amt: float = clampf(
		s1_snow_band * snow_v.x + s2_snow_band * snow_v.y + s3_snow_band * snow_v.z + s4_snow_band * snow_v.w,
		0.0, 1.0
	)

	if stage_snow_amt > 0.004:
		var wind_aspect: float = n_norm.x * (-0.722) + n_norm.z * 0.692
		var strata_n: float = _shader_vnoise3(x * 0.0065, y * 0.036, wz * 0.0065)
		var cliff_fbm: float = _shader_s1_fbm(x * 0.072 + wz * 0.042, y * 0.115)
		var cliff_micro: float = (strata_n - 0.5) * 0.022 + (cliff_fbm - 0.5) * 0.032
		var snow_ny: float = ny + wind_aspect * 0.058 + cliff_micro
		var ny_lo_base: float = lerpf(0.975, 0.38, pow(stage_snow_amt, 0.85))
		var s3_prog: float = clampf((y - bounds.III) / maxf(1.0, bounds.IV - bounds.III), 0.0, 1.0)
		var s3_ramp_shift: float = s3_snow_band * (1.0 - AscentMath.smoothstep_val(0.75, 0.98, snow_v.z)) * lerpf(0.065, -0.045, s3_prog)
		var ny_lo: float = clampf(ny_lo_base + s3_ramp_shift, 0.25, 0.985)
		var ny_hi: float = minf(1.0, ny_lo + 0.065)
		var snow_hold: float = AscentMath.smoothstep_val(ny_lo, ny_hi, snow_ny)
		var snow_density: float = AscentMath.smoothstep_val(0.0, 0.12, stage_snow_amt)
		var s3_entry_fade: float = 1.0
		if snow_v.y < 0.02 and snow_v.z > 0.02:
			var entry_s3: float = AscentMath.smoothstep_val(bounds.III + 20.0, bounds.III + 280.0, y + stage_warp_3)
			s3_entry_fade = lerpf(1.0, entry_s3, s3_snow_band * (1.0 - AscentMath.smoothstep_val(0.78, 0.98, snow_v.z)))
		var snow_mix: float = clampf(snow_hold * snow_density * s3_entry_fade, 0.0, 1.0)
		if snow_mix > 0.42:
			if y >= bounds.III + 4.0 and ny >= 0.54 and ny <= 0.78 and get_ice_factor_at(x, y) > 0.48:
				return "ice"
			return "snow"

	# 2. Exact mirror of Stage I meadow, pine-duff clearings, winding dirt trails & brown earth transition belt
	var s2_tl_ceil: float = bounds.II + maxf(200.0, bounds.III - bounds.II) * 0.58 + 220.0
	if y < s2_tl_ceil:
		var tl_limit: float = _stage1_treeline_limit_at(x, wz)
		var fbm_edge: float = _shader_s1_fbm(x * 0.024 + 4.1, wz * 0.024 - 7.3)
		var fbm_detail: float = _shader_s1_fbm(x * 0.068 - 8.3, wz * 0.068 + 5.9)
		var edge_jit: float = (fbm_edge - 0.5) * 14.0 + (fbm_detail - 0.5) * 5.0
		var s2_ext_t: float = AscentMath.smoothstep_val(bounds.II - 16.0, bounds.II + 90.0, y)
		var eff_y: float = y - (ny - 0.80) * 34.0 + maxf(0.0, 0.84 - ny) * 180.0 * s2_ext_t
		var above_tl: float = eff_y - tl_limit + edge_jit
		var core_s1: float = 1.0 - AscentMath.smoothstep_val(bounds.II - 58.0, bounds.II - 40.0, y)
		var walk_slope: float = AscentMath.smoothstep_val(lerpf(0.42, 0.72, s2_ext_t), lerpf(0.70, 0.85, s2_ext_t), ny)
		var earth_slope: float = AscentMath.smoothstep_val(lerpf(0.28, 0.60, s2_ext_t), lerpf(0.62, 0.79, s2_ext_t), ny)

		var trail_w: float = _stage1_trail_weight_at(x, y, wz) * earth_slope
		if trail_w > 0.36:
			return "dirt"

		var grass_zone: float = maxf(1.0 - AscentMath.smoothstep_val(-10.0, 24.0, above_tl + (fbm_edge - 0.5) * 9.0), core_s1)
		var grass_w: float = grass_zone * walk_slope
		if grass_w > 0.35:
			var subalpine_t: float = AscentMath.smoothstep_val(-48.0, 14.0, above_tl) * (1.0 - core_s1)
			var clearing_n: float = _shader_s1_fbm(x * 0.017 - 11.4, wz * 0.017 + 8.9)
			var clearing_w: float = AscentMath.smoothstep_val(0.62, 0.82, clearing_n) * core_s1
			var green_dom: float = grass_w * (1.0 - clearing_w * 0.80) * (1.0 - subalpine_t * 0.55) * (1.0 - trail_w * 0.95)
			if green_dom > 0.44:
				return "grass"

		var earth_zone: float = maxf(1.0 - AscentMath.smoothstep_val(8.0, 86.0, above_tl + (fbm_edge - 0.5) * 18.0), core_s1)
		var earth_w: float = earth_zone * earth_slope
		if earth_w > 0.45:
			return "dirt"

	# 3. Exposed mountain stone / granite / basalt cliff
	return "rock"


func get_terrain_albedo_at(x: float, y: float, z: float, normal: Vector3, mat_name: String) -> Color:
	# Mirrors voxel_terrain.gdshader exact RGB palette at (x, y, z, normal) so particles match the exact ground shader!
	var wz: float = z
	if is_nan(wz) and voxel_gen != null:
		wz = voxel_gen.compute_base_z(y)
	elif is_nan(wz):
		wz = 0.0
	var ny: float = clampf(normal.y, 0.0, 1.0)
	var sw3: float = _stage_border_warp_at(x, wz, 1.35, 210.0)
	var sw4: float = _stage_border_warp_at(x, wz, 3.85, 240.0)
	var s3_w: float = AscentMath.smoothstep_val(bounds.III - 130.0, bounds.III + 155.0, y + sw3)
	var s4_w: float = AscentMath.smoothstep_val(bounds.IV - 75.0, bounds.IV + 90.0, y + sw4)
	var patch_n: float = _shader_vnoise3(x * 0.011, y * 0.011, wz * 0.011)
	var strata_n: float = _shader_vnoise3(x * 0.0065, y * 0.036, wz * 0.0065)

	match mat_name:
		"snow":
			var drift_n: float = _shader_s1_fbm(x * 0.014 + y * 0.008, wz * 0.014 - y * 0.006)
			var sastrugi_n: float = _shader_s1_fbm(x * 0.056 + y * 0.015, wz * 0.056)
			var drift_t: float = AscentMath.smoothstep_val(0.20, 0.82, drift_n * 0.72 + sastrugi_n * 0.28)
			var s3_s: Color = Color(0.66, 0.75, 0.86).lerp(Color(0.84, 0.89, 0.94), drift_t)
			var s4_s: Color = Color(0.64, 0.74, 0.87).lerp(Color(0.83, 0.88, 0.95), drift_t)
			return s3_s.lerp(s4_s, s4_w)
		"ice":
			var i3 := Color(0.58, 0.77, 0.90)
			var i4 := Color(0.48, 0.68, 0.86)
			return i3.lerp(i4, s4_w)
		"grass":
			# Exact 5-biome Stage I alpine meadow palette (spruce / sage / moss / frosted sedge / heather)
			var spot_gold: float = AscentMath.smoothstep_val(0.42, 0.80, _shader_noise2d(x * 0.014 + 4.2, wz * 0.014 - 7.1))
			var spot_lime: float = AscentMath.smoothstep_val(0.32, 0.74, _shader_noise2d(x * 0.018 - 9.5, wz * 0.018 + 3.8))
			var spot_russet: float = AscentMath.smoothstep_val(0.56, 0.86, _shader_noise2d(x * 0.022 + 11.3, wz * 0.022 + 12.6))
			var spot_sage: float = AscentMath.smoothstep_val(0.30, 0.74, _shader_noise2d(x * 0.015 - 2.1, wz * 0.015 - 13.4))
			var deep_spruce := Color(0.046, 0.116, 0.062)
			var alpine_sage := Color(0.080, 0.152, 0.112)
			var mountain_moss := Color(0.094, 0.168, 0.068)
			var frosted_sedge := Color(0.178, 0.204, 0.126)
			var alpine_heather := Color(0.164, 0.116, 0.090)
			var meadow_col: Color = deep_spruce.lerp(alpine_sage, spot_sage * 0.70)
			meadow_col = meadow_col.lerp(mountain_moss, spot_lime * 0.66)
			meadow_col = meadow_col.lerp(frosted_sedge, spot_gold * 0.68)
			meadow_col = meadow_col.lerp(alpine_heather, spot_russet * 0.52)
			var tl_limit: float = _stage1_treeline_limit_at(x, wz)
			var fbm_edge: float = _shader_s1_fbm(x * 0.024 + 4.1, wz * 0.024 - 7.3)
			var fbm_detail: float = _shader_s1_fbm(x * 0.068 - 8.3, wz * 0.068 + 5.9)
			var s2_ext_t: float = AscentMath.smoothstep_val(bounds.II - 16.0, bounds.II + 90.0, y)
			var above_tl: float = (y - (ny - 0.80) * 34.0 + maxf(0.0, 0.84 - ny) * 180.0 * s2_ext_t) - tl_limit + (fbm_edge - 0.5) * 14.0 + (fbm_detail - 0.5) * 5.0
			var core_s1: float = 1.0 - AscentMath.smoothstep_val(bounds.II - 58.0, bounds.II - 40.0, y)
			var subalpine_t: float = AscentMath.smoothstep_val(-48.0, 14.0, above_tl) * (1.0 - core_s1)
			var subalpine_turf: Color = Color(frosted_sedge.r * 0.88, frosted_sedge.g * 0.88, frosted_sedge.b * 0.88).lerp(alpine_heather, 0.36 + 0.44 * fbm_detail)
			return meadow_col.lerp(subalpine_turf, subalpine_t * 0.72)
		"dirt":
			var tr_w: float = _stage1_trail_weight_at(x, y, wz)
			var tl_limit: float = _stage1_treeline_limit_at(x, wz)
			var fbm_edge: float = _shader_s1_fbm(x * 0.024 + 4.1, wz * 0.024 - 7.3)
			var fbm_detail: float = _shader_s1_fbm(x * 0.068 - 8.3, wz * 0.068 + 5.9)
			var s2_ext_t: float = AscentMath.smoothstep_val(bounds.II - 16.0, bounds.II + 90.0, y)
			var above_tl: float = (y - (ny - 0.80) * 34.0 + maxf(0.0, 0.84 - ny) * 180.0 * s2_ext_t) - tl_limit + (fbm_edge - 0.5) * 14.0 + (fbm_detail - 0.5) * 5.0
			var core_s1: float = 1.0 - AscentMath.smoothstep_val(bounds.II - 58.0, bounds.II - 40.0, y)
			var loam_var: float = _shader_s1_fbm(x * 0.026 - 5.2, wz * 0.026 + 8.4)
			var humic := Color(0.145 + 0.024 * patch_n, 0.108 + 0.019 * patch_n, 0.076 + 0.014 * patch_n)
			var warm_loam := Color(0.215, 0.166, 0.120)
			var dry_tawny := Color(0.194 + 0.022 * patch_n, 0.162 + 0.018 * patch_n, 0.130 + 0.015 * patch_n)
			var scree := Color(0.182 + 0.022 * fbm_detail, 0.172 + 0.020 * fbm_detail, 0.160 + 0.016 * fbm_detail)
			var earth_col: Color = humic.lerp(warm_loam, AscentMath.smoothstep_val(0.26, 0.76, loam_var))
			earth_col = earth_col.lerp(dry_tawny, AscentMath.smoothstep_val(2.0, 44.0, above_tl) * (1.0 - core_s1 * 0.90) * 0.62)
			earth_col = earth_col.lerp(scree, AscentMath.smoothstep_val(28.0, 82.0, above_tl) * (1.0 - core_s1 * 0.92) * 0.78)
			var trail_col := Color(0.242, 0.194, 0.144)
			return earth_col.lerp(trail_col, clampf(tr_w * 0.92, 0.0, 1.0))
		"water":
			return Color(0.72, 0.86, 0.94)
		_:
			# Exact Stage II / III / IV rock + Stage I foothill warm patina + Stage II olive lichen
			var s2_steep := Color(0.088 + 0.042 * strata_n, 0.094 + 0.040 * strata_n, 0.110 + 0.038 * strata_n)
			var s2_scree := Color(0.232 + 0.038 * patch_n, 0.220 + 0.034 * patch_n, 0.202 + 0.028 * patch_n)
			if s3_w < 0.99:
				var lichen_n: float = AscentMath.smoothstep_val(0.52, 0.74, _shader_vnoise3(x * 0.018 + 8.4, y * 0.018 - 3.1, wz * 0.018 + 4.9))
				s2_scree = s2_scree.lerp(Color(0.162, 0.188, 0.130), lichen_n * 0.36 * (1.0 - s3_w))
			var s3_steep := Color(0.082 + 0.034 * strata_n, 0.098 + 0.040 * strata_n, 0.128 + 0.050 * strata_n)
			var s3_scree := Color(0.195 + 0.032 * patch_n, 0.214 + 0.038 * patch_n, 0.242 + 0.046 * patch_n)
			var rock_fract: float = _shader_vnoise3(x * 0.020 + 2.1, y * 0.024 - 4.3, wz * 0.020 + 1.7)
			var basalt_band: float = AscentMath.smoothstep_val(0.22, 0.84, strata_n * 0.62 + rock_fract * 0.38)
			var s4_steep := Color(0.058 + 0.036 * basalt_band, 0.070 + 0.044 * basalt_band, 0.098 + 0.062 * basalt_band)
			var s4_scree := Color(0.142 + 0.042 * patch_n, 0.160 + 0.048 * patch_n, 0.200 + 0.064 * patch_n)
			var steep_r: Color = s2_steep.lerp(s3_steep, s3_w).lerp(s4_steep, s4_w)
			var scree_r: Color = s2_scree.lerp(s3_scree, s3_w).lerp(s4_scree, s4_w)
			var flat_f: float = AscentMath.smoothstep_val(0.52, 0.78, ny)
			var rock_flat_f: float = lerpf(AscentMath.smoothstep_val(0.56, 0.84, ny), flat_f, s3_w)
			var r_col: Color = steep_r.lerp(scree_r, rock_flat_f)
			var s2_tl_ceil_r: float = bounds.II + maxf(200.0, bounds.III - bounds.II) * 0.58 + 220.0
			if y < s2_tl_ceil_r:
				var tl_limit: float = _stage1_treeline_limit_at(x, wz)
				var fbm_edge: float = _shader_s1_fbm(x * 0.024 + 4.1, wz * 0.024 - 7.3)
				var fbm_detail: float = _shader_s1_fbm(x * 0.068 - 8.3, wz * 0.068 + 5.9)
				var s2_ext_t: float = AscentMath.smoothstep_val(bounds.II - 16.0, bounds.II + 90.0, y)
				var above_tl: float = (y - (ny - 0.80) * 34.0 + maxf(0.0, 0.84 - ny) * 180.0 * s2_ext_t) - tl_limit + (fbm_edge - 0.5) * 14.0 + (fbm_detail - 0.5) * 5.0
				var core_s1: float = 1.0 - AscentMath.smoothstep_val(bounds.II - 58.0, bounds.II - 40.0, y)
				var foothill_warm: float = (1.0 - AscentMath.smoothstep_val(24.0, 165.0, above_tl + (fbm_edge - 0.5) * 28.0)) * AscentMath.smoothstep_val(0.36, 0.78, ny) * (1.0 - core_s1)
				var patina: Color = Color(0.188, 0.168, 0.144).lerp(Color(0.168, 0.162, 0.136), fbm_detail)
				r_col = r_col.lerp(patina, foothill_warm * 0.58)
			return r_col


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
	var is_far_only: bool = bool(payload.get("far_only", false))

	var tree_counts: Array = payload["tree_counts"]
	var tree_bufs: Array = payload["tree_bufs"]
	for v_idx in tree_counts.size():
		var t_cnt: int = int(tree_counts[v_idx])
		if t_cnt <= 0:
			continue
		var t_buf: PackedFloat32Array = tree_bufs[v_idx]
		if is_far_only:
			# Ultra-lightweight distant forest MultiMeshes (420m..960m): LOD canopy + non-shadow trunk only!
			group.add_child(AscentWorldFeatures.make_prop_multimesh_from_buffer(trunk_meshes[v_idx], trunk_mat, t_cnt, t_buf, false))
			group.add_child(AscentWorldFeatures.make_prop_multimesh_from_buffer(pine_foliage_lod_meshes[v_idx], pine_mat, t_cnt, t_buf, false))
		else:
			group.add_child(AscentWorldFeatures.make_prop_multimesh_from_buffer(trunk_meshes[v_idx], trunk_mat, t_cnt, t_buf))
			var near_f: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh_from_buffer(pine_foliage_meshes[v_idx], pine_mat, t_cnt, t_buf)
			_set_vis_range(near_f, 0.0, TREE_LOD_DIST)
			group.add_child(near_f)
			var far_f: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh_from_buffer(pine_foliage_lod_meshes[v_idx], pine_mat, t_cnt, t_buf, false)
			_set_vis_range(far_f, TREE_LOD_DIST, 0.0)
			group.add_child(far_f)

	var snag_cnt: int = int(payload["snag_count"])
	if snag_cnt > 0:
		group.add_child(AscentWorldFeatures.make_prop_multimesh_from_buffer(snag_mesh, snag_mat, snag_cnt, payload["snag_buf"], not is_far_only))
	if is_far_only:
		return group

	var grass_cnt: int = int(payload["grass_count"])
	if grass_cnt > 0:
		var g_inst: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh_from_buffer(grass_mesh, grass_mat, grass_cnt, payload["grass_buf"], false)
		g_inst.extra_cull_margin = 4.0
		_set_vis_range(g_inst, 0.0, GRASS_VIS_DIST)
		group.add_child(g_inst)

	var tuss_cnt: int = int(payload.get("tussock_count", 0))
	if tuss_cnt > 0:
		var t_inst: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh_from_buffer(grass_mesh, alpine_tussock_mat, tuss_cnt, payload["tussock_buf"], false)
		t_inst.extra_cull_margin = 4.0
		_set_vis_range(t_inst, 0.0, GRASS_VIS_DIST)
		group.add_child(t_inst)

	var log_cnt: int = int(payload["log_count"])
	if log_cnt > 0:
		group.add_child(AscentWorldFeatures.make_prop_multimesh_from_buffer(log_mesh, prop_vcol_mat, log_cnt, payload["log_buf"]))

	var boulder_counts: Array = payload["boulder_counts"]
	var boulder_bufs: Array = payload["boulder_bufs"]
	for v_idx in boulder_counts.size():
		var b_cnt: int = int(boulder_counts[v_idx])
		if b_cnt <= 0:
			continue
		var use_s1_glb: bool = (v_idx < s1_boulder_meshes.size() and s1_boulder_meshes[v_idx] != null)
		var b_mesh: Mesh = s1_boulder_meshes[v_idx] if use_s1_glb else boulder_meshes[v_idx]
		var cast_s: bool = (use_s1_glb or v_idx <= 2 or v_idx == 5 or v_idx == 6 or v_idx == 7)
		var b_inst: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh_from_buffer(b_mesh, boulder_mat, b_cnt, boulder_bufs[v_idx], cast_s)
		if (not use_s1_glb) and (v_idx == 3 or v_idx == 4 or v_idx == 8):
			_set_vis_range(b_inst, 0.0, SMALL_STONE_VIS_DIST)
		else:
			_set_vis_range(b_inst, 0.0, 420.0)
		group.add_child(b_inst)

	var ar_counts: Array = payload.get("alpine_rock_counts", [])
	var ar_bufs: Array = payload.get("alpine_rock_bufs", [])
	for v_idx in mini(ar_counts.size(), alpine_rock_meshes.size()):
		var ar_cnt: int = int(ar_counts[v_idx])
		if ar_cnt > 0 and alpine_rock_meshes[v_idx] != null:
			var ar_inst: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh_from_buffer(alpine_rock_meshes[v_idx], alpine_rock_mat, ar_cnt, ar_bufs[v_idx], true)
			_set_vis_range(ar_inst, 0.0, 680.0)
			group.add_child(ar_inst)

	var is_counts: Array = payload.get("ice_spike_counts", [])
	var is_bufs: Array = payload.get("ice_spike_bufs", [])
	for v_idx in mini(is_counts.size(), ice_spike_meshes.size()):
		var is_cnt: int = int(is_counts[v_idx])
		if is_cnt > 0 and ice_spike_meshes[v_idx] != null:
			var is_inst: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh_from_buffer(ice_spike_meshes[v_idx], ice_spike_mat, is_cnt, is_bufs[v_idx], true)
			_set_vis_range(is_inst, 0.0, 660.0)
			group.add_child(is_inst)

	var ep_counts: Array = payload.get("extra_prop_counts", [])
	var ep_bufs: Array = payload.get("extra_prop_bufs", [])
	for v_idx in mini(ep_counts.size(), extra_prop_meshes.size()):
		var ep_cnt: int = int(ep_counts[v_idx])
		if ep_cnt > 0 and extra_prop_meshes[v_idx] != null:
			var ep_mat: ShaderMaterial = ice_spike_mat if v_idx == 7 else prop_vcol_mat
			var ep_shadow: bool = (v_idx != 2 and v_idx != 5)
			var ep_inst: MultiMeshInstance3D = AscentWorldFeatures.make_prop_multimesh_from_buffer(extra_prop_meshes[v_idx], ep_mat, ep_cnt, ep_bufs[v_idx], ep_shadow)
			var ep_vis: float = 360.0 if (v_idx == 0 or v_idx == 1) else 660.0
			_set_vis_range(ep_inst, 0.0, ep_vis)
			group.add_child(ep_inst)

	var fp_cnt: int = int(payload["flag_pole_count"])
	if fp_cnt > 0:
		group.add_child(AscentWorldFeatures.make_prop_multimesh_from_buffer(flag_pole_mesh, trunk_mat, fp_cnt, payload["flag_pole_buf"]))
		var fc_inst := AscentWorldFeatures.make_prop_multimesh_from_buffer(flag_pennant_mesh, flag_mat, fp_cnt, payload["flag_cloth_buf"])
		fc_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.add_child(fc_inst)

	var ruin_cnt: int = int(payload["ruin_count"])
	if ruin_cnt > 0:
		group.add_child(AscentWorldFeatures.make_prop_multimesh_from_buffer(ruin_mesh, ruin_mat, ruin_cnt, payload["ruin_buf"]))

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
	var is_far_only: bool = bool(payload.get("far_only", false))
	if active_chunks.has(key):
		var prev_c: ChunkData = active_chunks[key]
		if prev_c.far_only == is_far_only:
			return
		prev_c.group.visible = false
		_free_queue.append(prev_c.group)
		active_chunks.erase(key)
	var group: Node3D = _build_prop_chunk_node(payload)
	var data := ChunkData.new()
	data.group = group
	data.far_only = is_far_only
	data.obstacles.assign(payload["obstacles"])
	data.shelters.assign(payload["shelters"])
	data.anchors.assign(payload["anchors"])
	group.position = Vector3(-origin_x, -origin_y, -origin_z)
	add_child(group)
	active_chunks[key] = data


func _enqueue_prop_chunk_async(cx: int, cz: int, key: Vector2i, far_only: bool = false) -> void:
	_queue_mutex.lock()
	if _in_flight.has(key) or _pending_payloads.has(key) or _shutting_down:
		_queue_mutex.unlock()
		return
	_in_flight[key] = true
	var gen_id: int = _generation_id
	_queue_mutex.unlock()

	var vg_ref: AscentVoxelGen = voxel_gen
	var hg_ref: VoxelGeneratorGraph = _cached_voxel_graph
	var task_id: int = WorkerThreadPool.add_task(func() -> void:
		var payload: Dictionary = AscentWorldFeatures.populate_voxel_chunk_features(cx, cz, vg_ref, hg_ref, far_only)
		payload["key"] = key
		payload["gen_id"] = gen_id
		payload["far_only"] = far_only
		_queue_mutex.lock()
		_in_flight.erase(key)
		if not _shutting_down and gen_id == _generation_id:
			_pending_payloads[key] = payload
		_queue_mutex.unlock()
	, false)
	_active_task_ids.append(task_id)


func update_streaming_chunks(px: float, py: float, instant: bool = false, _max_budget: int = 8, pz: float = NAN, _look_ahead: Vector3 = Vector3.ZERO) -> void:
	# 1. Stream Dual Surface Nets terrain chunks asynchronously around the player
	var ref_z: float = _resolve_ref_z(py, pz)
	if is_instance_valid(_surface_terrain):
		var dt: float = clampf(get_process_delta_time(), 0.004, 0.05)
		_surface_terrain.call("update_streaming", Vector3(px, py, ref_z), dt, instant)
	if chunk_debug_visible:
		_rebuild_chunk_debug_grid(px, py, ref_z)
	_poll_pending_distant_lod()
	if absf(px - _distant_lod_center_x) > 1100.0:
		_rebuild_distant_mountain_lod(px, not instant)

	# 2. Release completed background prop tasks cleanly
	for i in range(_active_task_ids.size() - 1, -1, -1):
		var tid: int = _active_task_ids[i]
		if WorkerThreadPool.is_task_completed(tid):
			WorkerThreadPool.wait_for_task_completion(tid)
			_active_task_ids.remove_at(i)

	var freed: int = 0
	var max_frees: int = 24 if instant else 10
	while not _free_queue.is_empty() and freed < max_frees:
		var fn: Node3D = _free_queue.pop_back()
		if is_instance_valid(fn):
			fn.queue_free()
		freed += 1

	# 3. Stream lightweight prop cells asynchronously around player (C++ SIMD heightfield patch!)
	var cur_cx: int = int(floorf(px / CHUNK_W))
	var cur_cz: int = int(floorf(ref_z / CHUNK_D))
	var jumped_far: bool = (_last_stream_cx != 999999 and (absi(cur_cx - _last_stream_cx) + absi(cur_cz - _last_stream_cz)) > 8)
	if jumped_far:
		_queue_mutex.lock()
		_generation_id += 1
		_in_flight.clear()
		_pending_payloads.clear()
		_queue_mutex.unlock()
	var near_prop_dist: float = clampf(settings.render_distance * 0.44, 280.0, 420.0)
	var rock_prop_dist: float = minf(settings.render_distance * 0.74, 720.0)
	var prop_fade_s: float = minf(settings.render_distance * 0.56, 540.0)
	var prop_fade_e: float = minf(settings.render_distance * 0.67, 650.0)
	for pm in [boulder_mat, alpine_rock_mat, ice_spike_mat, prop_vcol_mat]:
		if pm != null:
			pm.set_shader_parameter("u_prop_fade_start", prop_fade_s)
			pm.set_shader_parameter("u_prop_fade_end", prop_fade_e)
	var s2_ext_max: float = maxf(200.0, bounds.III - bounds.II) * 0.55 + 60.0
	var dy_above_forest: float = maxf(0.0, py - (bounds.II + s2_ext_max))
	var sphere_horiz_max: float = sqrt(maxf(0.0, pow(settings.render_distance * 0.88, 2.0) - dy_above_forest * dy_above_forest))
	var far_forest_dist: float = minf(clampf(settings.render_distance * 0.84, 320.0, 840.0), maxf(near_prop_dist, sphere_horiz_max - 45.0))
	var prop_dist: float = maxf(far_forest_dist, rock_prop_dist)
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

		var rad: int = clampi(int(ceilf(prop_dist / CHUNK_W)), 4, 12)
		var wanted: Dictionary = {}
		var scored: Array[Dictionary] = []
		var near_d_sq: float = near_prop_dist * near_prop_dist
		var rock_d_sq: float = rock_prop_dist * rock_prop_dist
		var far_d_sq: float = far_forest_dist * far_forest_dist
		var forest_y_ceil: float = bounds.II + s2_ext_max + 40.0
		for dz in range(-rad, rad + 1):
			var cz_c: int = cur_cz + dz
			if cz_c > 4:
				continue
			var mid_dz: float = (float(cz_c) + 0.5) * CHUNK_D - ref_z
			# Pre-check row elevation band once per cz_c:
			# Any Stage II-IV row streams full cliff/boulder formations out to rock_prop_dist (680m) so Bayer dither dissolves invisibly!
			var row_y_min_est: float = voxel_gen.compute_base_y((float(cz_c) + 1.0) * CHUNK_D) - 65.0
			var row_y_max_est: float = voxel_gen.compute_base_y(float(cz_c) * CHUNK_D) + 65.0
			var row_has_forest: bool = row_y_min_est < forest_y_ceil
			var row_has_rocks: bool = row_y_max_est >= (bounds.II - 30.0)
			for dx in range(-rad, rad + 1):
				var cx_c: int = cur_cx + dx
				var mid_dx: float = (float(cx_c) + 0.5) * CHUNK_W - px
				var d_sq: float = mid_dx * mid_dx + mid_dz * mid_dz
				var is_near: bool = (d_sq <= near_d_sq) or (absi(dx) <= 1 and absi(dz) <= 1)
				if not is_near:
					if row_has_rocks and (d_sq <= rock_d_sq):
						is_near = true
					elif (not row_has_forest) or (d_sq > far_d_sq):
						continue
				var key := Vector2i(cx_c, cz_c)
				wanted[key] = not is_near # true => far_only lightweight tree vista chunk; false => full near detail chunk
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
			if not _cached_wanted.has(pk):
				stale.append(pk)
			elif active_chunks.has(pk):
				var ac_p: ChunkData = active_chunks[pk]
				var want_far_p: bool = bool(_cached_wanted[pk])
				if ac_p.far_only == want_far_p or (not ac_p.far_only and want_far_p):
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

	var prop_commit_start_us: int = Time.get_ticks_usec()
	var max_prop_commits: int = 24 if instant else 10
	var committed: int = 0
	for rk in ready_keys:
		if committed >= max_prop_commits:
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
			if not instant and (Time.get_ticks_usec() - prop_commit_start_us) >= 2000:
				break

	if in_flight_count < _max_in_flight:
		for key in _ordered_wanted:
			var want_far: bool = bool(_cached_wanted.get(key, false))
			if active_chunks.has(key):
				var ac_k: ChunkData = active_chunks[key]
				# Keep already-built full chunks as-is when receding (visibility_range already culls grass/near-LOD past 290-360m!)
				if ac_k.far_only == want_far or (not ac_k.far_only and want_far):
					continue
			if in_flight_snap.has(key) or pending_snap.has(key):
				continue
			_enqueue_prop_chunk_async(key.x, key.y, key, want_far)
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
	var orig: Vector3 = camera.global_position + Vector3(origin_x, origin_y, origin_z)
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


# Instant exact C++ SDF raycast (zero dependency on heavy Godot Physics trimesh BVH generation!)
func _raycast_voxel(from: Vector3, to: Vector3) -> Dictionary:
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
	var hit: Dictionary = _raycast_voxel(Vector3(px, py + max_step_up, pz), Vector3(px, py - 3.6, pz))
	if not hit.is_empty():
		var hp: Vector3 = hit["pos"]
		var hn: Vector3 = hit["normal"]
		if hn.y >= 0.02 and hp.y <= py + max_step_up:
			return {"y": hp.y, "nx": hn.x, "ny": hn.y, "nz": hn.z}
	return {"y": -INF, "nx": 0.0, "ny": 1.0, "nz": 0.0}


# Ultra-fast vehicle ground & normal query (~8-9 eval_sdf calls instead of 28-35 from full raycast_sdf, exact symmetric normal!)
func query_vehicle_ground_fast(px: float, py_hint: float, pz: float, ny_hint: float = 0.85) -> Dictionary:
	if voxel_gen == null:
		return {"y": -INF, "nx": 0.0, "ny": 1.0, "nz": 0.0}
	var hy: float = voxel_gen.find_wheel_surface_y_fast(px, py_hint, pz, ny_hint)
	if hy > -INF:
		var hn: Vector3 = voxel_gen.eval_normal(px, hy, pz, 0.55)
		if hn.y >= 0.02:
			return {"y": hy, "nx": hn.x, "ny": hn.y, "nz": hn.z}
	return {"y": -INF, "nx": 0.0, "ny": 1.0, "nz": 0.0}


func query_wheel_height_fast(px: float, py_hint: float, pz: float, ny_hint: float = 0.85) -> float:
	if voxel_gen == null:
		return -INF
	return voxel_gen.find_wheel_surface_y_fast(px, py_hint, pz, ny_hint)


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
	# Only block on genuinely non-walkable steep walls (n.y < max_walk_ny) or true overhangs/ceilings (n.y < -0.15)
	# so concave walkable transitions (like Stage I -> Stage II) never push the player back.
	for sphere_y in [0.65, 1.32, 1.66]:
		var s: float = voxel_gen.eval_sdf(out_px, out_py + sphere_y, out_pz)
		if s < player_radius:
			var n: Vector3 = voxel_gen.eval_normal_fast(out_px, out_py + sphere_y, out_pz, s, 0.5)
			if n.y < max_walk_ny or n.y < -0.15:
				var pen: float = minf(player_radius - s, 1.25)
				out_px += n.x * pen
				out_pz += n.z * pen
				if n.y < -0.15:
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

	var wall_r: float = clampf(body_radius * 0.66, 0.60, 0.86)
	# Check mid-body sphere first; if well clear of any wall/cliff, skip the upper sphere check completely!
	var s_mid: float = voxel_gen.eval_sdf(out_px, out_py + 1.25, out_pz)
	var hit_wall: bool = false
	if s_mid < wall_r:
		var n_m: Vector3 = voxel_gen.eval_normal_fast(out_px, out_py + 1.25, out_pz, s_mid, 0.65)
		if n_m.y < max_climb_ny or n_m.y < -0.15:
			var pen_m: float = minf((wall_r - s_mid) * 0.65, 0.28)
			out_px += n_m.x * pen_m
			out_pz += n_m.z * pen_m
			var dot_m: float = out_vx * n_m.x + out_vz * n_m.z
			if dot_m < 0.0:
				out_vx -= dot_m * n_m.x * 0.92
				out_vz -= dot_m * n_m.z * 0.92
			hit_wall = true
	if s_mid < wall_r + 0.95:
		var s_top: float = voxel_gen.eval_sdf(out_px, out_py + 1.92, out_pz)
		if s_top < wall_r:
			var n_t: Vector3 = voxel_gen.eval_normal_fast(out_px, out_py + 1.92, out_pz, s_top, 0.65)
			if n_t.y < max_climb_ny or n_t.y < -0.15:
				var pen_t: float = minf((wall_r - s_top) * 0.65, 0.28)
				out_px += n_t.x * pen_t
				out_pz += n_t.z * pen_t
				var dot_t: float = out_vx * n_t.x + out_vz * n_t.z
				if dot_t < 0.0:
					out_vx -= dot_t * n_t.x * 0.92
					out_vz -= dot_t * n_t.z * 0.92
				hit_wall = true

	return {"px": out_px, "py": out_py, "pz": out_pz, "vx": out_vx, "vz": out_vz, "s_mid": s_mid, "hit_wall": hit_wall}


func raycast_mountain_surface(camera: Camera3D, _px: float, _py: float, max_dist: float = 3.4) -> Dictionary:
	var orig: Vector3 = camera.global_position + Vector3(origin_x, origin_y, origin_z)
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
