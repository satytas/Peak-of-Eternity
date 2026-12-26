@tool
class_name MountainAtmosphere
extends Node3D

const PARTICLE_COUNT: int = 420
const FOREST_PARTICLE_COUNT: int = 160
const BIRD_COUNT: int = 10
const STAR_COUNT: int = 600
const CLOUD_LAYER_COUNT: int = 3
const CLOUD_GRID_STEP: float = 14000.0 / 85.0


class StageSpec:
	var y: float
	var fog: Color
	var density: float
	var sun: Color
	var sun_energy: float
	var sub: String
	var stage_name: String

	func _init(py: float, pfog: Color, pdens: float, psun: Color, penergy: float, psub: String, pname: String) -> void:
		y = py
		fog = pfog
		density = pdens
		sun = psun
		sun_energy = penergy
		sub = psub
		stage_name = pname


class SideMistData:
	var sprite: Sprite3D
	var side: float
	var dist_x: float
	var dy: float
	var dz: float
	var speed: float
	var phase: float


class CloudPuffData:
	var sprite: Sprite3D
	var off_x: float
	var off_y: float
	var off_z: float
	var speed_x: float
	var phase: float
	var shade_bias: float


class CircleBirdData:
	var off_x: float
	var orbit_y: float
	var z_above_slope: float
	var radius: float
	var speed: float
	var phase: float
	var flap_speed: float
	var flap_phase: float
	var scale_v: float


var world_env: WorldEnvironment
var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun_light: DirectionalLight3D

var fog_color: Color = Color.html("#9ab8d4")
var mist_textures: Array[ImageTexture] = []
var cumulus_textures: Array[ImageTexture] = []
var soft_dot_tex: ImageTexture
var cloud_layers: Array[MeshInstance3D] = []
var cloud_mats: Array[ShaderMaterial] = []
var cloud_layer_offsets: Array[float] = [-108.0, -18.0, 72.0]
var cloud_puffs: Array[CloudPuffData] = []
var side_mist_sprites: Array[SideMistData] = []
var front_mist_sprites: Array[SideMistData] = []

var stars_mm: MultiMeshInstance3D
var star_mat: StandardMaterial3D
var star_offsets: PackedVector3Array = PackedVector3Array()

var snow_mm: MultiMeshInstance3D
var snow_mat: StandardMaterial3D
var snow_positions: PackedVector3Array = PackedVector3Array()

var forest_mm: MultiMeshInstance3D
var forest_mat: StandardMaterial3D
var forest_positions: PackedVector3Array = PackedVector3Array()

var birds_mm: MultiMeshInstance3D
var bird_mat: StandardMaterial3D
var bird_data: Array[CircleBirdData] = []

var _rng := RandomNumberGenerator.new()
var _cloud_slice_idx: int = 0
var _cloud_puffs_initialized: bool = false
var _side_mist_hidden: bool = false
var _front_mist_hidden: bool = false
var _last_sun_t: float = -1.0


func _ready() -> void:
	if Engine.is_editor_hint():
		_ensure_env_and_sun()
		if sun_light.is_inside_tree():
			sun_light.look_at_from_position(Vector3(134.0, 122.0, 95.0), Vector3.ZERO, Vector3.UP)


func _ensure_env_and_sun() -> void:
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color.html("#5893d1")
	sky_mat.sky_horizon_color = Color.html("#9ab8d4")
	sky_mat.ground_horizon_color = Color.html("#9ab8d4")
	sky_mat.ground_bottom_color = Color.html("#2b3a29")
	sky_mat.sky_curve = 0.16
	sky_mat.ground_curve = 0.22

	var sky_res := Sky.new()
	sky_res.sky_material = sky_mat
	sky_res.radiance_size = Sky.RADIANCE_SIZE_128

	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.background_color = fog_color
	env.sky = sky_res
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = 0.88
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.03
	env.tonemap_white = 4.0
	# Keep Godot 4.4's fog compositing pass active with 0% built-in exponential fog
	# so custom per-pixel `FOG = vec4(...)` in terrain/prop/foliage/grass shaders always renders 1:1!
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.0
	env.fog_aerial_perspective = 0.0
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.0
	_ensure_global_shader_params()

	world_env = get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_env == null:
		world_env = WorldEnvironment.new()
		world_env.name = "WorldEnvironment"
		add_child(world_env)
	world_env.environment = env

	sun_light = get_node_or_null("SunLight") as DirectionalLight3D
	if sun_light == null:
		sun_light = DirectionalLight3D.new()
		sun_light.name = "SunLight"
		add_child(sun_light)
	sun_light.light_color = Color.html("#ffe0b4")
	sun_light.light_energy = 1.16
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun_light.directional_shadow_max_distance = 360.0
	sun_light.directional_shadow_split_1 = 0.06
	sun_light.directional_shadow_split_2 = 0.18
	sun_light.directional_shadow_split_3 = 0.46
	sun_light.directional_shadow_fade_start = 0.82
	sun_light.directional_shadow_blend_splits = true
	sun_light.directional_shadow_pancake_size = 28.0
	sun_light.shadow_bias = 0.08
	sun_light.shadow_normal_bias = 1.15
	sun_light.shadow_blur = 0.22


static var _registered_globals: Dictionary = {}


func _ensure_global_shader_params() -> void:
	var defs: Array = [
		["g_cam_pos", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3.ZERO],
		["g_cam_right", RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2(1.0, 0.0)],
		["g_side_fog_strength", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.35],
		["g_side_fog_start_angle", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.36],
		["g_fog_color", RenderingServer.GLOBAL_VAR_TYPE_COLOR, Color(0.604, 0.722, 0.831, 1.0)],
		["g_fog_density", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0024],
		["g_render_distance", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 750.0],
		["g_vista_distance", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 5200.0],
		["g_horizon_fade_start", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.56],
		["g_approach_fog", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0],
		["g_fog_wall_near", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 420.0],
		["g_fog_wall_far", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 705.0],
		["g_fog_enabled", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1.0],
		["g_sky_top_color", RenderingServer.GLOBAL_VAR_TYPE_COLOR, Color(0.345, 0.576, 0.82, 1.0)],
		["g_sky_curve", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.16],
		["g_mist_lit_color", RenderingServer.GLOBAL_VAR_TYPE_COLOR, Color(0.86, 0.91, 0.96, 1.0)],
		["g_mist_shadow_color", RenderingServer.GLOBAL_VAR_TYPE_COLOR, Color(0.5, 0.62, 0.75, 1.0)],
		["g_cloud_top", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1760.0],
		["g_above_cloud_fog", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0],
		["g_night_mix", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0],
		["g_stage2_y", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 96.0],
		["g_stage3_y", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 800.0],
		["g_stage4_y", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1600.0],
		["g_terrain_tex_enabled", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1.0],
		["g_poly_faceting", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.85],
		["g_tex_randomize", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0],
		["g_terrain_debug_mode", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0],
		["g_world_origin", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3.ZERO],
		["g_rover_pos", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3(0.0, -9999.0, 0.0)],
		["g_rover_right", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3(1.0, 0.0, 0.0)],
		["g_rover_fwd", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3(0.0, 0.0, -1.0)],
	]
	for d in defs:
		var pname: String = str(d[0])
		if _registered_globals.has(pname) or ProjectSettings.has_setting("shader_globals/" + pname):
			_registered_globals[pname] = true
			continue
		RenderingServer.global_shader_parameter_add(pname, int(d[1]), d[2])
		_registered_globals[pname] = true


func setup(_settings: AscentSettings) -> void:
	_rng.randomize()
	_ensure_env_and_sun()

	mist_textures = _make_mist_textures()
	cumulus_textures = _make_cumulus_textures()
	soft_dot_tex = _make_soft_dot_texture()

	# Multi-layered 3-strata 3D Sea of Clouds visible from Stage I through Stage IV
	var cloud_plane := PlaneMesh.new()
	cloud_plane.size = Vector2(14000.0, 14000.0)
	cloud_plane.subdivide_width = 84
	cloud_plane.subdivide_depth = 84

	var cloud_shader := load("res://scripts/shaders/cloud_layer.gdshader")
	for li in CLOUD_LAYER_COUNT:
		var frac: float = float(li) / float(maxi(1, CLOUD_LAYER_COUNT - 1))
		var c_mat := ShaderMaterial.new()
		c_mat.shader = cloud_shader
		c_mat.render_priority = 1 + li
		c_mat.set_shader_parameter("u_layer_frac", frac)
		c_mat.set_shader_parameter("u_layer_seed", float(li) * 17.3)

		var c_inst := MeshInstance3D.new()
		c_inst.name = "SeaOfClouds_%d" % li
		c_inst.mesh = cloud_plane
		c_inst.material_override = c_mat
		c_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c_inst.extra_cull_margin = 2400.0
		c_inst.position = Vector3(0.0, 1760.0 + cloud_layer_offsets[li], 0.0)
		add_child(c_inst)
		cloud_layers.append(c_inst)
		cloud_mats.append(c_mat)

	# 34 grouped 3D cumulus cloud formations (5 varied puffs each = 170 puffs), denser & hugging the mountain waist
	for cl in 34:
		var near_mountain: bool = cl < 24
		var cl_x: float = _rng.randf_range(-2450.0, 2450.0) if near_mountain else _rng.randf_range(-2150.0, 2150.0)
		var cl_y: float = _rng.randf_range(-130.0, 96.0)
		var cl_z: float = _rng.randf_range(-5650.0, -2400.0) if near_mountain else _rng.randf_range(-2400.0, 900.0)
		var cl_speed: float = 1.4 + _rng.randf() * 2.1
		var cluster_base_sc: float = (225.0 + _rng.randf() * 175.0) if near_mountain else (115.0 + _rng.randf() * 105.0)
		for sub_i in 5:
			var spc := Sprite3D.new()
			spc.texture = cumulus_textures[(cl * 5 + sub_i) % cumulus_textures.size()]
			spc.pixel_size = 1.0 / 256.0
			spc.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			spc.shaded = false
			spc.transparent = true
			spc.double_sided = true
			spc.render_priority = 3
			spc.flip_h = ((cl + sub_i) % 2 == 1)
			spc.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			spc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var size_mult: float = 1.15 if sub_i == 0 else _rng.randf_range(0.55, 0.92)
			var c_sc: float = cluster_base_sc * size_mult
			var v_stretch: float = _rng.randf_range(0.68, 1.08)
			spc.scale = Vector3(c_sc * 1.95, c_sc * v_stretch * (256.0 / 128.0), 1.0)
			spc.modulate = Color(0.95, 0.98, 1.0, 0.0)
			add_child(spc)

			var cp := CloudPuffData.new()
			cp.sprite = spc
			var spread: float = 155.0 if near_mountain else 105.0
			cp.off_x = cl_x + (0.0 if sub_i == 0 else _rng.randf_range(-spread, spread))
			cp.off_y = cl_y + (8.0 if sub_i == 0 else _rng.randf_range(-32.0, 28.0))
			cp.off_z = cl_z + (0.0 if sub_i == 0 else _rng.randf_range(-spread * 0.72, spread * 0.72))
			cp.speed_x = cl_speed
			cp.phase = _rng.randf() * TAU
			cp.shade_bias = clampf((cp.off_y + 125.0) / 215.0, 0.0, 1.0)
			cloud_puffs.append(cp)

	# 28 soft wispy flank mist ribbons
	for i in 28:
		var sp := Sprite3D.new()
		sp.texture = mist_textures[i % mist_textures.size()]
		sp.pixel_size = 1.0 / 256.0
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.shaded = false
		sp.transparent = true
		sp.double_sided = true
		sp.flip_h = (i % 2 == 1)
		sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var sc: float = 48.0 + _rng.randf() * 54.0
		sp.scale = Vector3(sc * 1.85, sc * 0.65 * (256.0 / 128.0), 1.0)
		sp.modulate = Color(0.86, 0.91, 0.96, 0.0)
		add_child(sp)

		var sm := SideMistData.new()
		sm.sprite = sp
		sm.side = -1.0 if i % 2 == 0 else 1.0
		sm.dist_x = 46.0 + _rng.randf() * 72.0
		sm.dy = (_rng.randf() - 0.4) * 32.0
		sm.dz = -16.0 - _rng.randf() * 80.0
		sm.speed = 4.5 + _rng.randf() * 5.0
		sm.phase = _rng.randf() * TAU
		side_mist_sprites.append(sm)

	# 12 rolling forward fog-wall mist clouds visible along the front edge of the Stage I / II fog bank
	for i in 12:
		var spf := Sprite3D.new()
		spf.texture = mist_textures[i % mist_textures.size()]
		spf.pixel_size = 1.0 / 256.0
		spf.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		spf.shaded = false
		spf.transparent = true
		spf.double_sided = true
		spf.flip_h = (i % 2 == 0)
		spf.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		spf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var fsc: float = 105.0 + _rng.randf() * 72.0
		spf.scale = Vector3(fsc * 2.25, fsc * 0.78 * (256.0 / 128.0), 1.0)
		spf.modulate = Color(0.90, 0.94, 0.98, 0.0)
		spf.visible = false
		add_child(spf)

		var fm := SideMistData.new()
		fm.sprite = spf
		fm.side = 1.0 if i % 2 == 0 else -1.0
		fm.dist_x = lerpf(-185.0, 185.0, float(i) / 11.0) + _rng.randf_range(-20.0, 20.0)
		fm.dy = 14.0 + _rng.randf() * 54.0
		fm.dz = -240.0 - _rng.randf() * 180.0
		fm.speed = 3.2 + _rng.randf() * 3.8
		fm.phase = _rng.randf() * TAU
		front_mist_sprites.append(fm)

	# 600 Night Stars above the clouds (Stage IV) with soft circular dot texture
	var star_quad := QuadMesh.new()
	star_quad.size = Vector2(2.1, 2.1)
	star_mat = StandardMaterial3D.new()
	star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	star_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	star_mat.albedo_texture = soft_dot_tex
	star_mat.disable_fog = true
	star_mat.render_priority = -2
	star_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.0)

	var star_mesh := MultiMesh.new()
	star_mesh.transform_format = MultiMesh.TRANSFORM_3D
	star_mesh.mesh = star_quad
	star_mesh.instance_count = STAR_COUNT
	star_offsets.resize(STAR_COUNT)
	for i in STAR_COUNT:
		var theta: float = _rng.randf() * TAU
		var phi: float = _rng.randf() * PI * 0.48
		var r: float = 520.0
		var pos := Vector3(r * sin(phi) * cos(theta), r * cos(phi) + 40.0, r * sin(phi) * sin(theta))
		star_offsets[i] = pos
		star_mesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, pos))

	stars_mm = MultiMeshInstance3D.new()
	stars_mm.multimesh = star_mesh
	stars_mm.material_override = star_mat
	stars_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stars_mm.extra_cull_margin = 18000.0
	add_child(stars_mm)

	# 420 Blowing Snow Particles with soft circular dot texture
	var snow_quad := QuadMesh.new()
	snow_quad.size = Vector2(0.14, 0.14)
	snow_mat = StandardMaterial3D.new()
	snow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	snow_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	snow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	snow_mat.albedo_texture = soft_dot_tex
	snow_mat.disable_fog = true
	snow_mat.albedo_color = Color(0.957, 0.976, 1.0, 0.0)

	var snow_mesh := MultiMesh.new()
	snow_mesh.transform_format = MultiMesh.TRANSFORM_3D
	snow_mesh.mesh = snow_quad
	snow_mesh.instance_count = PARTICLE_COUNT
	snow_positions.resize(PARTICLE_COUNT)
	for i in PARTICLE_COUNT:
		var pos := Vector3((_rng.randf() - 0.5) * 52.0, (_rng.randf() - 0.5) * 32.0, (_rng.randf() - 0.5) * 52.0)
		snow_positions[i] = pos
		snow_mesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, pos))

	snow_mm = MultiMeshInstance3D.new()
	snow_mm.multimesh = snow_mesh
	snow_mm.material_override = snow_mat
	snow_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	snow_mm.extra_cull_margin = 200.0
	add_child(snow_mm)

	# 180 Stage I drifting pine-needle / forest wind motes
	var forest_quad := QuadMesh.new()
	forest_quad.size = Vector2(0.11, 0.065)
	forest_mat = StandardMaterial3D.new()
	forest_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	forest_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	forest_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	forest_mat.albedo_texture = soft_dot_tex
	forest_mat.disable_fog = true
	# Chilly drifting alpine snow flurries / frost motes (replaces warm golden pollen)
	forest_mat.albedo_color = Color(0.88, 0.94, 1.0, 0.0)

	var forest_mesh := MultiMesh.new()
	forest_mesh.transform_format = MultiMesh.TRANSFORM_3D
	forest_mesh.mesh = forest_quad
	forest_mesh.instance_count = FOREST_PARTICLE_COUNT
	forest_positions.resize(FOREST_PARTICLE_COUNT)
	for i in FOREST_PARTICLE_COUNT:
		var fpos := Vector3((_rng.randf() - 0.5) * 48.0, (_rng.randf() - 0.5) * 26.0, (_rng.randf() - 0.5) * 48.0)
		forest_positions[i] = fpos
		forest_mesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, fpos))

	forest_mm = MultiMeshInstance3D.new()
	forest_mm.multimesh = forest_mesh
	forest_mm.material_override = forest_mat
	forest_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	forest_mm.extra_cull_margin = 200.0
	add_child(forest_mm)

	# 6 high-soaring dark alpine mountain ravens wheeling slowly above the timberline ridge
	var bird_mesh_res: ArrayMesh = AscentPropMeshes.build_bird_mesh()
	bird_mat = StandardMaterial3D.new()
	bird_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	bird_mat.vertex_color_use_as_albedo = true
	bird_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bird_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bird_mat.roughness = 0.85
	bird_mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)

	var bird_mm := MultiMesh.new()
	bird_mm.transform_format = MultiMesh.TRANSFORM_3D
	bird_mm.mesh = bird_mesh_res
	bird_mm.instance_count = BIRD_COUNT
	for bi in BIRD_COUNT:
		var bd := CircleBirdData.new()
		bd.off_x = _rng.randf_range(-180.0, 180.0)
		bd.orbit_y = _rng.randf_range(38.0, maxf(46.0, _settings.get_stage_bounds().II - 2.0))
		bd.z_above_slope = _rng.randf_range(42.0, 68.0)
		bd.radius = _rng.randf_range(28.0, 52.0)
		bd.speed = _rng.randf_range(0.16, 0.28) * (1.0 if bi % 2 == 0 else -1.0)
		bd.phase = _rng.randf() * TAU
		bd.flap_speed = _rng.randf_range(4.2, 6.0)
		bd.flap_phase = _rng.randf() * TAU
		bd.scale_v = _rng.randf_range(1.75, 2.35)
		bird_data.append(bd)
		bird_mm.set_instance_transform(bi, Transform3D(Basis.IDENTITY, Vector3.ZERO))

	birds_mm = MultiMeshInstance3D.new()
	birds_mm.multimesh = bird_mm
	birds_mm.material_override = bird_mat
	birds_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	birds_mm.extra_cull_margin = 450.0
	add_child(birds_mm)


func _make_soft_dot_texture() -> ImageTexture:
	var sz: int = 32
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half: float = float(sz - 1) * 0.5
	for y in sz:
		for x in sz:
			var dx: float = (float(x) - half) / half
			var dy: float = (float(y) - half) / half
			var d: float = sqrt(dx * dx + dy * dy)
			var a: float = AscentMath.smoothstep_val(1.0, 0.18, d)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _make_mist_textures() -> Array[ImageTexture]:
	var out: Array[ImageTexture] = []
	var w: int = 256
	var h: int = 128
	for s_idx in 2:
		var seed_v: float = 29.0 + float(s_idx) * 41.0
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		for y in h:
			var ny: float = float(y) / float(h - 1)
			var dy: float = absf(ny - 0.5) * 2.0
			for x in w:
				var nx: float = float(x) / float(w - 1)
				var dx: float = absf(nx - 0.5) * 2.0
				var env_f: float = AscentMath.smoothstep_val(1.0, 0.15, sqrt(dx * dx * 0.85 + dy * dy * 1.35))
				var fbm: float = AscentMath.fbm3d(nx * 5.2 + seed_v, ny * 6.5, seed_v * 0.2, 3)
				var alpha: float = clampf(env_f * (0.45 + 0.75 * fbm) - 0.15, 0.0, 0.65)
				img.set_pixel(x, y, Color(0.92, 0.95, 0.99, alpha))
		img.generate_mipmaps()
		out.append(ImageTexture.create_from_image(img))
	return out


func _make_cumulus_textures() -> Array[ImageTexture]:
	var out: Array[ImageTexture] = []
	var w: int = 256
	var h: int = 128
	for s_idx in 3:
		var seed_v: float = 17.0 + float(s_idx) * 47.0
		var shift: float = (float(s_idx) - 1.0) * 0.04
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		for y in h:
			var ny: float = float(y) / float(h - 1)
			var dy_edge: float = absf(ny - 0.5) * 2.0
			for x in w:
				var nx: float = float(x) / float(w - 1)
				var dx_edge: float = absf(nx - 0.5) * 2.0
				# Keep lobes comfortably inside the texture & force smooth zero alpha well before any edge (no square box clipping)
				var edge_dist: float = sqrt(dx_edge * dx_edge * 1.15 + dy_edge * dy_edge * 1.18)
				var border_fade: float = AscentMath.smoothstep_val(0.92, 0.54, edge_dist)
				if border_fade <= 0.001:
					img.set_pixel(x, y, Color(0.95, 0.97, 1.0, 0.0))
					continue
				var base_flatten: float = AscentMath.smoothstep_val(0.84, 0.58, ny)
				var l1: float = sqrt(pow((nx - (0.34 + shift)) * 3.1, 2.0) + pow((ny - 0.54) * 3.1, 2.0))
				var l2: float = sqrt(pow((nx - (0.45 + shift * 0.5)) * 2.6, 2.0) + pow((ny - 0.41) * 2.6, 2.0))
				var l3: float = sqrt(pow((nx - (0.55 - shift * 0.4)) * 2.6, 2.0) + pow((ny - 0.37) * 2.6, 2.0))
				var l4: float = sqrt(pow((nx - (0.65 - shift)) * 3.1, 2.0) + pow((ny - 0.53) * 3.0, 2.0))
				var l5: float = sqrt(pow((nx - 0.50) * 2.3, 2.0) + pow((ny - 0.58) * 3.3, 2.0))
				var d_lobe: float = minf(minf(l1, l2), minf(minf(l3, l4), l5))
				var billow: float = AscentMath.fbm3d(nx * 5.2 + seed_v, ny * 5.6, seed_v * 0.3, 3)
				var d_mod: float = d_lobe - (billow - 0.45) * 0.32
				var alpha: float = clampf(AscentMath.smoothstep_val(0.96, 0.24, d_mod) * base_flatten * border_fade * 0.78, 0.0, 0.78)
				var top_lit: float = AscentMath.smoothstep_val(0.80, 0.24, ny) * 0.30 + billow * 0.14
				var tone: float = clampf(0.72 + top_lit, 0.68, 1.0)
				img.set_pixel(x, y, Color(tone, tone * 1.01, minf(1.0, tone * 1.03), alpha))
		img.generate_mipmaps()
		out.append(ImageTexture.create_from_image(img))
	return out


func build_stages(bounds: AscentSettings.StageBounds) -> Array[StageSpec]:
	return [
		StageSpec.new(-40.0, Color.html("#adc3d4"), 0.00225, Color.html("#f2e6d8"), 1.22, "Stage I", "The Timberline Base"),
		StageSpec.new(bounds.II, Color.html("#6e8297"), 0.00072, Color.html("#dce8f5"), 1.14, "Stage II", "The Granite Slopes"),
		StageSpec.new(bounds.III, Color.html("#8ea3b8"), 0.0, Color.html("#eef6ff"), 1.12, "Stage III", "Frozen Ridge & Storm"),
		StageSpec.new(bounds.IV, Color.html("#0d1630"), 0.00112, Color.html("#b8d4ff"), 0.90, "Stage IV", "Above the Clouds"),
	]


func get_stage_info(elev: float, bounds: AscentSettings.StageBounds) -> Dictionary:
	var stages: Array[StageSpec] = build_stages(bounds)
	var active_idx: int = 0
	for i in range(stages.size() - 1, -1, -1):
		if elev >= stages[i].y:
			active_idx = i
			break
	return {"index": active_idx, "spec": stages[active_idx], "stages": stages}


func on_origin_shifted(delta: Vector3) -> void:
	if delta == Vector3.ZERO:
		return
	for i in snow_positions.size():
		snow_positions[i] -= delta
	for i in forest_positions.size():
		forest_positions[i] -= delta
	for cp in cloud_puffs:
		cp.sprite.position -= delta
	for sm in side_mist_sprites:
		sm.sprite.position -= delta
	for fm in front_mist_sprites:
		fm.sprite.position -= delta


func update_atmosphere(
	dt: float,
	time_sec: float,
	camera: Camera3D,
	px: float,
	py: float,
	pz: float,
	elev: float,
	storm_strength: float,
	storm_dir_x: float,
	storm_dir_z: float,
	shared_materials: Array[ShaderMaterial],
	settings: AscentSettings,
	bounds: AscentSettings.StageBounds,
	world_origin: Vector3 = Vector3.ZERO
) -> Dictionary:
	var want_far: float = maxf(24000.0, settings.render_distance * 4.0)
	if not is_equal_approx(camera.far, want_far):
		camera.far = want_far

	# Star dome at ~12.5km (520 * 24.0) with render_priority=-2: strictly BEHIND all live terrain & 3D distant mountain!
	var star_scale: float = 24.0
	stars_mm.position = camera.global_position
	stars_mm.scale = Vector3.ONE * star_scale

	var stage1_sun_t: float = clampf(elev / maxf(1.0, bounds.II * 1.4), 0.0, 1.0)
	# Keep DirectionalLight3D fixed at origin & only update angle on real elevation changes
	# so shadow-map texels NEVER swim/shimmer over the parked rover!
	if _last_sun_t < 0.0 or absf(stage1_sun_t - _last_sun_t) > 0.004:
		_last_sun_t = stage1_sun_t
		var sun_off_x: float = lerpf(148.0, 110.0, stage1_sun_t)
		var sun_off_y: float = lerpf(86.0, 165.0, stage1_sun_t)
		sun_light.look_at_from_position(Vector3(sun_off_x, sun_off_y, 95.0), Vector3.ZERO, Vector3.UP)
		sun_light.position = Vector3.ZERO

	var cam_pos: Vector3 = camera.global_position
	var cam_yaw: float = camera.rotation.y
	var cam_right := Vector2(cos(cam_yaw), -sin(cam_yaw))
	var cam_fwd := Vector2(-sin(cam_yaw), -cos(cam_yaw))

	var wave_a: float = sin(time_sec * 0.14) * 0.5 + 0.5
	var wave_b: float = sin(time_sec * 0.063 + 1.9) * 0.5 + 0.5
	var periodic_side_mist: float = AscentMath.smoothstep_val(0.35, 0.92, wave_a * 0.62 + wave_b * 0.38) * settings.side_fog_pulse
	var stage_info: Dictionary = get_stage_info(elev, bounds)
	var active_idx: int = int(stage_info["index"])
	var spec: StageSpec = stage_info["spec"]
	var stages: Array[StageSpec] = stage_info["stages"]
	var a: StageSpec = stages[active_idx]
	var b: StageSpec = stages[mini(active_idx + 1, stages.size() - 1)]

	var t: float = 0.0
	if active_idx < stages.size() - 1:
		var next_y: float = stages[active_idx + 1].y
		t = AscentMath.smoothstep_val(next_y - 34.0, next_y + 34.0, elev)

	var stage_side_scales: Array[float] = [0.35, 0.65, 0.0, 0.45]
	var next_side_scale: float = stage_side_scales[mini(active_idx + 1, stage_side_scales.size() - 1)]
	var calm_side_scale: float = lerpf(stage_side_scales[active_idx], next_side_scale, t)
	var fog_mult: float = clampf(settings.fog_density, 0.0, 2.0)
	var side_fog_strength: float = (settings.side_fog_amount * (0.45 + 0.95 * periodic_side_mist) * calm_side_scale * fog_mult) + storm_strength * 0.45

	var cloud_top: float = bounds.IV
	fog_color = a.fog.lerp(b.fog, t)
	var eff_fog_curve: float = fog_mult if fog_mult <= 1.0 else (1.0 + (fog_mult - 1.0) * 1.85)
	var density: float = (a.density + (b.density - a.density) * t) * eff_fog_curve

	# Stage I (30% / 20% / 40% / OFF) and Stage II (30% / 25% / 40% / OFF); Stage III = 0% calm fog
	# Scale fog wall distances proportionally when Render Distance > 650m so 1,000m+ draw distance stays clear and expansive
	var rd_scale: float = maxf(1.0, settings.render_distance / 650.0)
	var s1_strengths: Array[float] = [0.45, 0.32, 0.56]
	var wall_nears_s1: Array[float] = [300.0 * rd_scale, 370.0 * rd_scale, 250.0 * rd_scale]
	var wall_fars_s1: Array[float] = [550.0 * rd_scale, 640.0 * rd_scale, 490.0 * rd_scale]

	var s2_strengths: Array[float] = [0.38, 0.32, 0.50]
	var wall_nears_s2: Array[float] = [340.0 * rd_scale, 370.0 * rd_scale, 260.0 * rd_scale]
	var wall_fars_s2: Array[float] = [610.0 * rd_scale, 650.0 * rd_scale, 515.0 * rd_scale]

	var approach_fog: float = 0.0
	var mist_band_y: float = bounds.II - 38.0
	var mist_band_depth: float = 185.0
	var mist_lit_col: Color = Color.html("#eaf3fc")
	var mist_shadow_col: Color = Color.html("#8da6bf")
	var mode_near: float = settings.render_distance * 0.80
	var mode_far: float = settings.render_distance * 0.99

	if active_idx == 0 and settings.stage1_fog_mode != 3:
		var m1: int = clampi(settings.stage1_fog_mode, 0, 2)
		var prog1: float = clampf((elev - 4.0) / maxf(1.0, bounds.II - 4.0), 0.0, 1.0)
		var hold1: float = 1.0 - AscentMath.smoothstep_val(0.68, 0.86, prog1)
		var end_fade1: float = 1.0 - AscentMath.smoothstep_val(bounds.II - 14.0, bounds.II, elev)
		approach_fog = hold1 * end_fade1 * s1_strengths[m1]
		mist_band_y = bounds.II - 38.0
		mist_band_depth = 185.0
		mist_lit_col = Color.html("#eaf3fc")
		mist_shadow_col = Color.html("#8da6bf")
		mode_near = wall_nears_s1[m1]
		mode_far = wall_fars_s1[m1]
	elif active_idx == 1 and settings.stage2_fog_mode != 3:
		var m2: int = clampi(settings.stage2_fog_mode, 0, 2)
		var prog2: float = clampf((elev - bounds.II) / maxf(1.0, bounds.III - bounds.II), 0.0, 1.0)
		var hold2: float = 1.0 - AscentMath.smoothstep_val(0.68, 0.86, prog2)
		var entry_ramp2: float = AscentMath.smoothstep_val(bounds.II - 4.0, bounds.II + 28.0, elev)
		var end_fade2: float = 1.0 - AscentMath.smoothstep_val(bounds.III - 24.0, bounds.III, elev)
		approach_fog = hold2 * entry_ramp2 * end_fade2 * s2_strengths[m2]
		mist_band_y = bounds.III - 95.0
		mist_band_depth = 520.0
		mist_lit_col = Color.html("#a8bacb")
		mist_shadow_col = Color.html("#687c91")
		mode_near = wall_nears_s2[m2]
		mode_far = wall_fars_s2[m2]

	approach_fog *= fog_mult
	if approach_fog > 0.005:
		var mist_tint: Color = Color.html("#c2d7ea") if active_idx == 0 else Color.html("#7a8ea3")
		fog_color = fog_color.lerp(mist_tint, clampf(approach_fog * 0.20, 0.0, 0.45))

	var in_stage3_band: float = AscentMath.smoothstep_val(bounds.III - 28.0, bounds.III + 20.0, elev) * (1.0 - AscentMath.smoothstep_val(bounds.IV - 96.0, bounds.IV - 36.0, elev))
	var base_horizon_start: float = lerpf(0.56, 0.78, in_stage3_band * (1.0 - clampf(storm_strength * 2.0, 0.0, 1.0)))
	# Fog slider directly controls the actual fog distance: 0.0x = zero fog (handled via u_fog_density==0),
	# 0.05..1.0x = pulls fog smoothly in from 86% to normal, 1.0..2.0x = dense close mountain fog
	var horizon_fade_start: float = base_horizon_start
	if fog_mult < 1.0:
		horizon_fade_start = lerpf(0.86, base_horizon_start, fog_mult)
	elif fog_mult > 1.0:
		horizon_fade_start = lerpf(base_horizon_start, maxf(0.22, base_horizon_start * 0.42), fog_mult - 1.0)
	var wall_near_dist: float = lerpf(settings.render_distance * horizon_fade_start, mode_near, clampf(approach_fog * 1.3, 0.0, 1.0))
	var wall_far_dist: float = lerpf(settings.render_distance * 0.99, mode_far, clampf(approach_fog * 1.3, 0.0, 1.0))

	var in_clouds: float = AscentMath.smoothstep_val(cloud_top - 102.0, cloud_top - 42.0, elev) * (1.0 - AscentMath.smoothstep_val(cloud_top - 4.0, cloud_top + 28.0, elev))
	if in_clouds > 0.01:
		fog_color = fog_color.lerp(Color.html("#dbe8f6"), in_clouds * 0.72)
		density += in_clouds * 0.0052 * settings.fog_density

	# Extra Stage IV mist above the cloud sea & along upper night reaches
	var above_cloud_mist: float = AscentMath.smoothstep_val(cloud_top - 12.0, cloud_top + 42.0, elev) * (1.0 - AscentMath.smoothstep_val(cloud_top + 140.0, cloud_top + 340.0, elev))
	if above_cloud_mist > 0.01:
		density += above_cloud_mist * 0.00042 * settings.fog_density

	if storm_strength > 0.01:
		fog_color = fog_color.lerp(Color.html("#c5d5e6"), storm_strength * 0.55)
		density += storm_strength * 0.0085 * settings.fog_density

	var night_mix: float = AscentMath.smoothstep_val(bounds.IV - 30.0, bounds.IV + 50.0, elev)
	var cloud_cover_scale: float = lerpf(0.36, 1.0, AscentMath.smoothstep_val(0.0, bounds.IV * 0.85, elev))
	var mist_blend: float = clampf(approach_fog * 0.45 + storm_strength * 0.45, 0.0, 1.0)

	var cloud_lit := Color.html("#fafdff").lerp(Color.html("#a6c0e8"), night_mix * 0.78)
	var cloud_shadow := Color.html("#b4cae2").lerp(Color.html("#34476e"), night_mix * 0.86)
	if in_clouds > 0.01:
		cloud_lit = cloud_lit.lerp(Color.html("#eef5fc"), in_clouds * 0.45)
		cloud_shadow = cloud_shadow.lerp(Color.html("#cdddf0"), in_clouds * 0.45)
	if storm_strength > 0.01:
		cloud_lit = cloud_lit.lerp(Color.html("#c5d5e6"), storm_strength * 0.45)
		cloud_shadow = cloud_shadow.lerp(Color.html("#8ea3ba"), storm_strength * 0.45)

	var rx: float = px - world_origin.x
	var ry: float = py - world_origin.y
	var rz: float = pz - world_origin.z
	# Snap all Sea of Clouds strata to world vertex grid step in render space so billow waves never swim!
	var snap_x: float = snappedf(px, CLOUD_GRID_STEP) - world_origin.x
	var snap_z: float = snappedf(pz, CLOUD_GRID_STEP) - world_origin.z
	for li in cloud_layers.size():
		var c_inst: MeshInstance3D = cloud_layers[li]
		var c_mat: ShaderMaterial = cloud_mats[li]
		c_inst.position = Vector3(snap_x, cloud_top - world_origin.y + cloud_layer_offsets[li], snap_z)
		c_mat.set_shader_parameter("u_cam_pos", cam_pos)
		c_mat.set_shader_parameter("u_cam_right", cam_right)
		c_mat.set_shader_parameter("u_cam_fwd", cam_fwd)
		c_mat.set_shader_parameter("u_side_fog_strength", side_fog_strength)
		c_mat.set_shader_parameter("u_side_fog_start_angle", settings.side_fog_start_angle)
		c_mat.set_shader_parameter("u_curve_amount", settings.fov_curve)
		c_mat.set_shader_parameter("u_fog_color", fog_color)
		c_mat.set_shader_parameter("u_fog_density", density)
		c_mat.set_shader_parameter("u_render_distance", settings.render_distance)
		c_mat.set_shader_parameter("u_cloud_lit", cloud_lit)
		c_mat.set_shader_parameter("u_cloud_shadow", cloud_shadow)
		c_mat.set_shader_parameter("u_night_mix", night_mix)
		c_mat.set_shader_parameter("u_storm_strength", storm_strength)
		c_mat.set_shader_parameter("u_cloud_cover_scale", cloud_cover_scale)
		c_mat.set_shader_parameter("u_mist_blend", mist_blend)
		c_mat.set_shader_parameter("u_cloud_top", cloud_top)
		c_mat.set_shader_parameter("u_b2", bounds.II)
		c_mat.set_shader_parameter("u_b3", bounds.III)
		c_mat.set_shader_parameter("u_steepness", settings.overall_steepness)

	# Update clustered 3D cumulus puffs across the mountain sky & cloud deck (time-sliced 1/4 per frame after init)
	var puff_base_alpha: float = clampf(0.26 + cloud_cover_scale * 0.24 + in_clouds * 0.18, 0.22, 0.62)
	var cam_above_deck_mix: float = AscentMath.smoothstep_val(cloud_top - 140.0, cloud_top + 40.0, cam_pos.y + world_origin.y)
	var puff_count: int = cloud_puffs.size()
	var puff_start: int = 0 if not _cloud_puffs_initialized else _cloud_slice_idx
	var puff_step: int = 1 if not _cloud_puffs_initialized else 4
	var pi: int = puff_start
	while pi < puff_count:
		var cp: CloudPuffData = cloud_puffs[pi]
		var rel_x: float = fposmod(cp.off_x + time_sec * cp.speed_x - px + 2600.0, 5200.0) - 2600.0
		var rel_z: float = fposmod(cp.off_z + sin(time_sec * 0.08 + cp.phase) * 26.0 - pz + 5900.0, 6800.0) - 5900.0
		var puff_world_y: float = cloud_top + cp.off_y + sin(time_sec * 0.14 + cp.phase) * 3.5
		var puff_world_z: float = pz + rel_z
		var puff_pos := Vector3(rx + rel_x, puff_world_y - world_origin.y, rz + rel_z)
		cp.sprite.position = puff_pos
		var d_puff: float = cam_pos.distance_to(puff_pos)
		var mtn_z_p: float = AscentTerrainGen.compute_base_mountain_z(puff_world_y, settings.overall_steepness, bounds)
		var front_mtn: float = lerpf(AscentMath.smoothstep_val(mtn_z_p - 150.0, mtn_z_p + 120.0, puff_world_z), 1.0, cam_above_deck_mix)
		var mtn_dense: float = lerpf(0.70, 1.32, AscentMath.smoothstep_val(-1200.0, -5600.0, puff_world_z))
		var pa: float = clampf(puff_base_alpha * mtn_dense, 0.0, 0.74) * front_mtn * AscentMath.smoothstep_val(48.0, 145.0, d_puff) * AscentMath.smoothstep_val(7600.0, 4800.0, d_puff)
		if pa < 0.008:
			cp.sprite.visible = false
		else:
			cp.sprite.visible = true
			var puff_col: Color = cloud_shadow.lerp(cloud_lit, cp.shade_bias).lerp(fog_color, clampf(d_puff / 8400.0, 0.0, 0.42))
			cp.sprite.modulate = Color(puff_col.r, puff_col.g, puff_col.b, pa)
		pi += puff_step
	_cloud_puffs_initialized = true
	_cloud_slice_idx = (_cloud_slice_idx + 1) & 3

	var mist_active: float = minf(1.0, (periodic_side_mist * settings.side_fog_amount * calm_side_scale) + storm_strength * 0.7 + approach_fog * 0.30) * AscentMath.smoothstep_val(25.0, 110.0, elev)
	if mist_active <= 0.004:
		if not _side_mist_hidden:
			for sm in side_mist_sprites:
				sm.sprite.visible = false
			_side_mist_hidden = true
	else:
		_side_mist_hidden = false
		var mist_col: Color = fog_color.lerp(Color.WHITE, 0.25)
		for sm in side_mist_sprites:
			sm.dz += sm.speed * dt * 0.35
			if sm.dz > 20.0:
				sm.dz = -95.0
			var sx: float = rx + sm.side * (sm.dist_x + sin(time_sec * 0.2 + sm.phase) * 14.0)
			var sy: float = ry + sm.dy + cos(time_sec * 0.17 + sm.phase) * 4.0
			var sz: float = rz + sm.dz
			sm.sprite.position = Vector3(sx, sy, sz)
			var d_cam: float = cam_pos.distance_to(sm.sprite.position)
			var m_alpha: float = 0.24 * mist_active * AscentMath.smoothstep_val(24.0, 62.0, d_cam)
			if m_alpha < 0.004:
				sm.sprite.visible = false
			else:
				sm.sprite.visible = true
				sm.sprite.modulate = Color(mist_col.r, mist_col.g, mist_col.b, m_alpha)

	if approach_fog <= 0.015:
		if not _front_mist_hidden:
			for fm in front_mist_sprites:
				fm.sprite.visible = false
			_front_mist_hidden = true
	else:
		_front_mist_hidden = false
		var front_mist_col: Color = fog_color.lerp(mist_lit_col, 0.45)
		for fm in front_mist_sprites:
			var drift_x: float = fm.dist_x + sin(time_sec * 0.14 * fm.speed * 0.2 + fm.phase) * 28.0
			var drift_y: float = fm.dy + cos(time_sec * 0.18 + fm.phase) * 6.0
			var fx_pos := Vector3(rx + drift_x, ry + drift_y, rz + fm.dz)
			fm.sprite.position = fx_pos
			var df: float = cam_pos.distance_to(fx_pos)
			var fa: float = 0.08 * approach_fog * AscentMath.smoothstep_val(90.0, 180.0, df)
			if fa < 0.006:
				fm.sprite.visible = false
			else:
				fm.sprite.visible = true
				fm.sprite.modulate = Color(front_mist_col.r, front_mist_col.g, front_mist_col.b, fa)

	# Snow particles (skip all 420 MultiMesh updates completely when invisible in Stages I-II)
	var snow_alpha: float = maxf(AscentMath.smoothstep_val(bounds.III - 6.0, bounds.III + 65.0, elev) * 0.65, storm_strength * 0.95)
	snow_mat.albedo_color.a = snow_alpha
	if snow_alpha <= 0.01:
		snow_mm.visible = false
	else:
		snow_mm.visible = true
		var snow_start_elev: float = bounds.III - 12.0
		var snow_wind: float = 2.4 + maxf(0.0, elev - snow_start_elev) * 0.015 + storm_strength * 34.0
		var snow_mesh := snow_mm.multimesh
		for i in PARTICLE_COUNT:
			var p: Vector3 = snow_positions[i]
			p.x = rx + (fposmod(p.x + dt * snow_wind * (storm_dir_x if storm_strength > 0.15 else 1.0) - rx + 26.0, 52.0) - 26.0)
			p.y = ry + (fposmod(p.y - dt * (1.1 + storm_strength * 1.6) - ry + 16.0, 32.0) - 16.0)
			p.z = rz + (fposmod(p.z + dt * (storm_dir_z * snow_wind if storm_strength > 0.15 else sin(time_sec + float(i)) * 0.55) - rz + 26.0, 52.0) - 26.0)
			snow_positions[i] = p
			var d_lens: float = cam_pos.distance_to(p)
			var flake_scale: float = AscentMath.smoothstep_val(2.2, 4.5, d_lens)
			snow_mesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * flake_scale), p))

	var stage_tops: Array[Color] = [
		Color.html("#5893d1"),
		Color.html("#456484"),
		Color.html("#56728f"),
		Color.html("#070e26"),
	]
	var stage_grounds: Array[Color] = [
		Color.html("#26321e"),
		Color.html("#222830"),
		Color.html("#2f3842"),
		Color.html("#0d152c"),
	]
	var next_idx: int = mini(active_idx + 1, stage_tops.size() - 1)
	var sky_top: Color = stage_tops[active_idx].lerp(stage_tops[next_idx], t)
	if storm_strength > 0.01:
		var storm_sky := Color.html("#8a9db0").lerp(Color.html("#1e2438"), night_mix)
		sky_top = sky_top.lerp(storm_sky, storm_strength * 0.72)

	var cur_sky_curve: float = lerpf(0.16, 0.34, approach_fog)
	env.background_color = fog_color
	# Cool snow-reflected moonlight fill illuminates shaded sides in Stage III-IV instead of crushing to pure black!
	env.ambient_light_sky_contribution = lerpf(0.92, 0.32, night_mix)
	env.ambient_light_color = Color.html("#8ca6c2").lerp(Color.html("#4d6c9c"), night_mix)
	env.ambient_light_energy = lerpf(0.88, 1.18, maxf(night_mix, stage1_sun_t * 0.35))
	sun_light.light_color = a.sun.lerp(b.sun, t)
	sun_light.light_energy = lerpf(a.sun_energy, b.sun_energy, t)

	sky_mat.sky_top_color = sky_top
	sky_mat.sky_horizon_color = fog_color
	sky_mat.ground_horizon_color = fog_color
	sky_mat.ground_bottom_color = stage_grounds[active_idx].lerp(stage_grounds[next_idx], t)
	sky_mat.sky_curve = cur_sky_curve

	var star_alpha: float = AscentMath.smoothstep_val(bounds.IV - 5.0, bounds.IV + 70.0, elev) * 0.94 * (1.0 - storm_strength * 0.75)
	star_mat.albedo_color.a = star_alpha
	stars_mm.visible = (star_alpha > 0.005)

	# Stage I Chilly Alpine Snow Flurries / Frost Motes (gentle downward flutter on mountain breeze)
	var forest_vis: float = (1.0 - AscentMath.smoothstep_val(bounds.II - 14.0, bounds.II + 16.0, elev)) * (0.44 + 0.24 * wave_a) * (1.0 - storm_strength * 0.5)
	forest_mat.albedo_color.a = forest_vis
	if forest_vis <= 0.015:
		forest_mm.visible = false
	else:
		forest_mm.visible = true
		var f_wind_x: float = 2.4 + 1.8 * wave_a
		var f_mesh := forest_mm.multimesh
		for i in FOREST_PARTICLE_COUNT:
			var fp: Vector3 = forest_positions[i]
			fp.x = rx + (fposmod(fp.x + dt * f_wind_x - rx + 24.0, 48.0) - 24.0)
			fp.y = ry + (fposmod(fp.y + dt * (-0.95 + sin(time_sec * 1.2 + float(i)) * 0.30) - ry + 13.0, 26.0) - 13.0)
			fp.z = rz + (fposmod(fp.z + dt * (1.1 + cos(time_sec * 1.1 + float(i) * 0.7) * 0.6) - rz + 24.0, 48.0) - 24.0)
			forest_positions[i] = fp
			var d_lens_f: float = cam_pos.distance_to(fp)
			var f_sc: float = AscentMath.smoothstep_val(2.0, 4.2, d_lens_f)
			f_mesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * f_sc), fp))

	# Stage I & Stage II Circling Alpine Ravens / High-Altitude Mountain Eagles (wheel over valleys & ridges, fade before Stage III blizzards)
	var bird_vis: float = (1.0 - AscentMath.smoothstep_val(bounds.III - 120.0, bounds.III + 10.0, elev)) * (1.0 - storm_strength)
	bird_mat.albedo_color.a = bird_vis
	if bird_vis <= 0.02:
		birds_mm.visible = false
	else:
		birds_mm.visible = true
		var b_mm := birds_mm.multimesh
		for bi in BIRD_COUNT:
			var bd: CircleBirdData = bird_data[bi]
			# First 6 stay anchored near Stage I canopy/treeline when low; above treeline all wheel high over Stage II alpine valleys!
			var orbit_y: float = clampf(bd.orbit_y, 20.0, maxf(28.0, bounds.II - 4.0)) if (elev < bounds.II - 10.0 and bi < 6) else (elev + 16.0 + float(bi % 5) * 14.0)
			var anchor_x: float = rx + (fposmod(bd.off_x - px + 220.0, 440.0) - 220.0)
			var anchor_z: float = AscentTerrainGen.compute_base_mountain_z(orbit_y, settings.overall_steepness, bounds) - world_origin.z
			var ang: float = bd.phase + time_sec * bd.speed
			var rad_b: float = bd.radius * (1.45 if elev >= bounds.II else 1.0)
			var b_pos := Vector3(
				anchor_x + cos(ang) * rad_b,
				orbit_y - world_origin.y + bd.z_above_slope + sin(ang * 2.0 + bd.phase) * 3.2,
				anchor_z + sin(ang) * rad_b * 0.65
			)
			var vel_b := Vector3(
				-sin(ang) * rad_b * bd.speed,
				cos(ang * 2.0 + bd.phase) * 6.4 * bd.speed,
				cos(ang) * rad_b * 0.65 * bd.speed
			)
			var fwd_b: Vector3 = vel_b.normalized() if vel_b.length_squared() > 0.0001 else Vector3.FORWARD
			var z_ax: Vector3 = -fwd_b
			var x_ax: Vector3 = fwd_b.cross(Vector3.UP)
			if x_ax.length_squared() < 0.0001:
				x_ax = Vector3.RIGHT
			else:
				x_ax = x_ax.normalized()
			var y_ax: Vector3 = z_ax.cross(x_ax).normalized()
			var bank_ang: float = 0.28 * (1.0 if bd.speed > 0.0 else -1.0)
			var flap_burst: float = maxf(0.0, sin(time_sec * 0.65 + bd.phase * 2.0))
			var wing_y: float = 1.0 + flap_burst * 0.65 * sin(time_sec * bd.flap_speed + bd.flap_phase)
			var b_rot := Basis(x_ax, y_ax, z_ax).rotated(fwd_b, bank_ang).scaled(Vector3(bd.scale_v, bd.scale_v * wing_y, bd.scale_v))
			b_mm.set_instance_transform(bi, Transform3D(b_rot, b_pos))

	var foliage_wind: float = 0.22 + 0.16 * wave_a

	var fog_enabled_f: float = 1.0 if fog_mult > 0.001 else 0.0

	# Update global shader uniforms so instanced VoxelLodTerrain chunk materials stay 100% live every frame
	RenderingServer.global_shader_parameter_set("g_cam_pos", cam_pos)
	RenderingServer.global_shader_parameter_set("g_world_origin", world_origin)
	RenderingServer.global_shader_parameter_set("g_cam_right", cam_right)
	RenderingServer.global_shader_parameter_set("g_side_fog_strength", side_fog_strength)
	RenderingServer.global_shader_parameter_set("g_side_fog_start_angle", settings.side_fog_start_angle)
	var vista_dist: float = settings.render_distance
	RenderingServer.global_shader_parameter_set("g_fog_color", fog_color.srgb_to_linear())
	RenderingServer.global_shader_parameter_set("g_fog_density", density)
	RenderingServer.global_shader_parameter_set("g_render_distance", settings.render_distance)
	RenderingServer.global_shader_parameter_set("g_vista_distance", vista_dist)
	RenderingServer.global_shader_parameter_set("g_horizon_fade_start", horizon_fade_start)
	RenderingServer.global_shader_parameter_set("g_approach_fog", approach_fog)
	RenderingServer.global_shader_parameter_set("g_fog_wall_near", wall_near_dist)
	RenderingServer.global_shader_parameter_set("g_fog_wall_far", wall_far_dist)
	RenderingServer.global_shader_parameter_set("g_fog_enabled", fog_enabled_f)
	RenderingServer.global_shader_parameter_set("g_sky_top_color", sky_top.srgb_to_linear())
	RenderingServer.global_shader_parameter_set("g_sky_curve", cur_sky_curve)
	RenderingServer.global_shader_parameter_set("g_mist_lit_color", mist_lit_col.srgb_to_linear())
	RenderingServer.global_shader_parameter_set("g_mist_shadow_color", mist_shadow_col.srgb_to_linear())
	RenderingServer.global_shader_parameter_set("g_cloud_top", cloud_top)
	RenderingServer.global_shader_parameter_set("g_above_cloud_fog", night_mix)
	RenderingServer.global_shader_parameter_set("g_night_mix", night_mix)
	RenderingServer.global_shader_parameter_set("g_stage2_y", bounds.II)
	RenderingServer.global_shader_parameter_set("g_stage3_y", bounds.III)
	RenderingServer.global_shader_parameter_set("g_stage4_y", bounds.IV)
	RenderingServer.global_shader_parameter_set("g_terrain_tex_enabled", 1.0 if settings.terrain_texture_enabled else 0.0)
	RenderingServer.global_shader_parameter_set("g_poly_faceting", settings.poly_faceting)

	for mat in shared_materials:
		mat.set_shader_parameter("u_cam_pos", cam_pos)
		mat.set_shader_parameter("u_cam_right", cam_right)
		mat.set_shader_parameter("u_cam_fwd", cam_fwd)
		mat.set_shader_parameter("u_side_fog_strength", side_fog_strength)
		mat.set_shader_parameter("u_side_fog_start_angle", settings.side_fog_start_angle)
		mat.set_shader_parameter("u_curve_amount", settings.fov_curve)
		mat.set_shader_parameter("u_fog_color", fog_color)
		mat.set_shader_parameter("u_fog_density", density)
		mat.set_shader_parameter("u_render_distance", settings.render_distance)
		mat.set_shader_parameter("u_horizon_fade_start", horizon_fade_start)
		mat.set_shader_parameter("u_approach_fog", approach_fog)
		mat.set_shader_parameter("u_fog_wall_near", wall_near_dist)
		mat.set_shader_parameter("u_fog_wall_far", wall_far_dist)
		mat.set_shader_parameter("u_fog_enabled", fog_enabled_f)
		mat.set_shader_parameter("u_sky_top_color", sky_top)
		mat.set_shader_parameter("u_sky_curve", cur_sky_curve)
		mat.set_shader_parameter("u_mist_band_y", mist_band_y)
		mat.set_shader_parameter("u_mist_band_depth", mist_band_depth)
		mat.set_shader_parameter("u_mist_band_strength", approach_fog)
		mat.set_shader_parameter("u_mist_lit_color", mist_lit_col)
		mat.set_shader_parameter("u_mist_shadow_color", mist_shadow_col)
		mat.set_shader_parameter("u_cloud_top", cloud_top)
		mat.set_shader_parameter("u_above_cloud_fog", night_mix)
		mat.set_shader_parameter("u_stage2_y", bounds.II)
		mat.set_shader_parameter("u_snow_line_y", bounds.III)
		mat.set_shader_parameter("u_cloud_top_y", cloud_top)
		mat.set_shader_parameter("u_night_mix", night_mix)
		mat.set_shader_parameter("u_storm_strength", storm_strength)
		mat.set_shader_parameter("u_wind_strength", foliage_wind)

	return {"stage_index": active_idx, "spec": spec}
