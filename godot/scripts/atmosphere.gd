@tool
class_name MountainAtmosphere
extends Node3D

const PARTICLE_COUNT: int = 420
const STAR_COUNT: int = 600
const CLOUD_GRID_STEP: float = 26.0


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


var world_env: WorldEnvironment
var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun_light: DirectionalLight3D

var fog_color: Color = Color.html("#9ab8d4")
var mist_textures: Array[ImageTexture] = []
var soft_dot_tex: ImageTexture
var cloud_mesh_inst: MeshInstance3D
var cloud_mat: ShaderMaterial
var side_mist_sprites: Array[SideMistData] = []

var stars_mm: MultiMeshInstance3D
var star_mat: StandardMaterial3D
var star_offsets: PackedVector3Array = PackedVector3Array()

var snow_mm: MultiMeshInstance3D
var snow_mat: StandardMaterial3D
var snow_positions: PackedVector3Array = PackedVector3Array()

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	if Engine.is_editor_hint():
		_ensure_env_and_sun()
		if sun_light.is_inside_tree():
			sun_light.look_at_from_position(Vector3(110.0, 170.0, 80.0), Vector3.ZERO, Vector3.UP)


func _ensure_env_and_sun() -> void:
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color.html("#dff1ff")
	sky_mat.sky_horizon_color = Color.html("#b8d2ea")
	sky_mat.ground_horizon_color = Color.html("#5f7082")
	sky_mat.ground_bottom_color = Color.html("#2c362c")
	sky_mat.sky_curve = 0.25
	sky_mat.ground_curve = 0.25

	var sky_res := Sky.new()
	sky_res.sky_material = sky_mat
	sky_res.radiance_size = Sky.RADIANCE_SIZE_128

	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = fog_color
	env.sky = sky_res
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = 1.02
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.08
	env.tonemap_white = 4.0
	env.fog_enabled = false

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
	sun_light.light_color = Color.html("#fff5e4")
	sun_light.light_energy = 1.15
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_max_distance = 160.0
	sun_light.directional_shadow_blend_splits = true
	sun_light.directional_shadow_pancake_size = 25.0
	sun_light.shadow_bias = 0.16
	sun_light.shadow_normal_bias = 2.4


func setup(_settings: AscentSettings) -> void:
	_rng.randomize()
	_ensure_env_and_sun()

	mist_textures = _make_mist_textures()
	soft_dot_tex = _make_soft_dot_texture()

	# Single-layer continuous Sea of Clouds mesh + foggy FBM shader
	var cloud_plane := PlaneMesh.new()
	cloud_plane.size = Vector2(2600.0, 2600.0)
	cloud_plane.subdivide_width = 99
	cloud_plane.subdivide_depth = 99

	cloud_mat = ShaderMaterial.new()
	cloud_mat.shader = load("res://scripts/shaders/cloud_layer.gdshader")
	cloud_mat.render_priority = 1

	cloud_mesh_inst = MeshInstance3D.new()
	cloud_mesh_inst.name = "SeaOfClouds"
	cloud_mesh_inst.mesh = cloud_plane
	cloud_mesh_inst.material_override = cloud_mat
	cloud_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cloud_mesh_inst.extra_cull_margin = 500.0
	cloud_mesh_inst.position = Vector3(0.0, 524.0, 0.0)
	add_child(cloud_mesh_inst)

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

	# 600 Night Stars above the clouds (Stage IV) with soft circular dot texture
	var star_quad := QuadMesh.new()
	star_quad.size = Vector2(2.1, 2.1)
	star_mat = StandardMaterial3D.new()
	star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	star_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	star_mat.albedo_texture = soft_dot_tex
	star_mat.disable_fog = true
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
	stars_mm.extra_cull_margin = 1200.0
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


func build_stages(bounds: AscentSettings.StageBounds) -> Array[StageSpec]:
	return [
		StageSpec.new(-40.0, Color.html("#9ab8d4"), 0.0036, Color.html("#fff5e4"), 1.15, "Stage I", "The Timberline Base"),
		StageSpec.new(bounds.II, Color.html("#4b5866"), 0.0039, Color.html("#dce8f5"), 1.12, "Stage II", "The Granite Slopes"),
		StageSpec.new(bounds.III, Color.html("#8ea3b8"), 0.0046, Color.html("#eef6ff"), 1.12, "Stage III", "Frozen Ridge & Storm"),
		StageSpec.new(bounds.IV, Color.html("#181b33"), 0.0040, Color.html("#ffdcc7"), 0.92, "Stage IV", "Above the Clouds"),
	]


func get_stage_info(elev: float, bounds: AscentSettings.StageBounds) -> Dictionary:
	var stages: Array[StageSpec] = build_stages(bounds)
	var active_idx: int = 0
	for i in range(stages.size() - 1, -1, -1):
		if elev >= stages[i].y:
			active_idx = i
			break
	return {"index": active_idx, "spec": stages[active_idx], "stages": stages}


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
	bounds: AscentSettings.StageBounds
) -> Dictionary:
	if not is_equal_approx(camera.far, settings.render_distance):
		camera.far = settings.render_distance

	var star_scale: float = (settings.render_distance * 0.86) / 560.0
	stars_mm.position = camera.global_position
	stars_mm.scale = Vector3.ONE * star_scale

	sun_light.look_at_from_position(Vector3(px + 110.0, py + 165.0, pz + 95.0), Vector3(px, py, pz), Vector3.UP)

	var cam_pos: Vector3 = camera.global_position
	var cam_yaw: float = camera.rotation.y
	var cam_right := Vector2(cos(cam_yaw), -sin(cam_yaw))
	var cam_fwd := Vector2(-sin(cam_yaw), -cos(cam_yaw))

	var wave_a: float = sin(time_sec * 0.14) * 0.5 + 0.5
	var wave_b: float = sin(time_sec * 0.063 + 1.9) * 0.5 + 0.5
	var periodic_side_mist: float = AscentMath.smoothstep_val(0.35, 0.92, wave_a * 0.62 + wave_b * 0.38) * settings.side_fog_pulse
	var side_fog_strength: float = settings.side_fog_amount * (0.45 + 0.95 * periodic_side_mist) + storm_strength * 0.45

	var stage_info: Dictionary = get_stage_info(elev, bounds)
	var active_idx: int = int(stage_info["index"])
	var spec: StageSpec = stage_info["spec"]
	var stages: Array[StageSpec] = stage_info["stages"]
	var a: StageSpec = stages[active_idx]
	var b: StageSpec = stages[mini(active_idx + 1, stages.size() - 1)]

	var t: float = 0.0
	if active_idx < stages.size() - 1:
		var next_y: float = stages[active_idx + 1].y
		t = AscentMath.smoothstep_val(next_y - 26.0, next_y + 26.0, elev)

	var cloud_top: float = bounds.IV
	fog_color = a.fog.lerp(b.fog, t)
	var density: float = (a.density + (b.density - a.density) * t) * settings.fog_density

	var in_clouds: float = AscentMath.smoothstep_val(cloud_top - 58.0, cloud_top - 34.0, elev) * (1.0 - AscentMath.smoothstep_val(cloud_top - 10.0, cloud_top + 10.0, elev))
	if in_clouds > 0.01:
		fog_color = fog_color.lerp(Color.html("#eef5fc"), in_clouds * 0.72)
		density += in_clouds * 0.0055 * settings.fog_density

	if storm_strength > 0.01:
		fog_color = fog_color.lerp(Color.html("#c5d5e6"), storm_strength * 0.55)
		density += storm_strength * 0.0085 * settings.fog_density

	var night_mix: float = AscentMath.smoothstep_val(bounds.IV - 30.0, bounds.IV + 50.0, elev)

	# Snap Sea of Clouds to vertex grid step so billow waves never swim during movement
	if cloud_mesh_inst != null and cloud_mat != null:
		cloud_mesh_inst.position = Vector3(
			snappedf(px, CLOUD_GRID_STEP),
			cloud_top - 16.0,
			snappedf(pz, CLOUD_GRID_STEP)
		)
		var cloud_lit := Color.html("#fafdff").lerp(Color.html("#a4b8db"), night_mix * 0.72)
		var cloud_shadow := Color.html("#bdd0e6").lerp(Color.html("#3f4d70"), night_mix * 0.85)
		if in_clouds > 0.01:
			cloud_lit = cloud_lit.lerp(Color.html("#eef5fc"), in_clouds * 0.45)
			cloud_shadow = cloud_shadow.lerp(Color.html("#d6e4f2"), in_clouds * 0.45)
		if storm_strength > 0.01:
			cloud_lit = cloud_lit.lerp(Color.html("#c5d5e6"), storm_strength * 0.45)
			cloud_shadow = cloud_shadow.lerp(Color.html("#8ea3ba"), storm_strength * 0.45)

		cloud_mat.set_shader_parameter("u_cam_pos", cam_pos)
		cloud_mat.set_shader_parameter("u_cam_right", cam_right)
		cloud_mat.set_shader_parameter("u_cam_fwd", cam_fwd)
		cloud_mat.set_shader_parameter("u_side_fog_strength", side_fog_strength)
		cloud_mat.set_shader_parameter("u_side_fog_start_angle", settings.side_fog_start_angle)
		cloud_mat.set_shader_parameter("u_curve_amount", settings.fov_curve)
		cloud_mat.set_shader_parameter("u_fog_color", fog_color)
		cloud_mat.set_shader_parameter("u_fog_density", density)
		cloud_mat.set_shader_parameter("u_render_distance", settings.render_distance)
		cloud_mat.set_shader_parameter("u_cloud_lit", cloud_lit)
		cloud_mat.set_shader_parameter("u_cloud_shadow", cloud_shadow)
		cloud_mat.set_shader_parameter("u_night_mix", night_mix)
		cloud_mat.set_shader_parameter("u_storm_strength", storm_strength)

	var mist_active: float = minf(1.0, periodic_side_mist * settings.side_fog_amount + storm_strength * 0.7) * AscentMath.smoothstep_val(25.0, 110.0, elev)
	var mist_col: Color = fog_color.lerp(Color.WHITE, 0.25)
	for sm in side_mist_sprites:
		sm.dz += sm.speed * dt * 0.35
		if sm.dz > 20.0:
			sm.dz = -95.0
		var sx: float = px + sm.side * (sm.dist_x + sin(time_sec * 0.2 + sm.phase) * 14.0)
		var sy: float = py + sm.dy + cos(time_sec * 0.17 + sm.phase) * 4.0
		var sz: float = pz + sm.dz
		sm.sprite.position = Vector3(sx, sy, sz)
		var d_cam: float = cam_pos.distance_to(sm.sprite.position)
		var m_alpha: float = 0.26 * mist_active * AscentMath.smoothstep_val(24.0, 62.0, d_cam)
		if m_alpha < 0.004:
			sm.sprite.visible = false
		else:
			sm.sprite.visible = true
			sm.sprite.modulate = Color(mist_col.r, mist_col.g, mist_col.b, m_alpha)

	# Snow particles (hide within 2.2m of camera lens so no giant close-up squares appear)
	var snow_start_elev: float = bounds.III - 12.0
	var snow_wind: float = 2.4 + maxf(0.0, elev - snow_start_elev) * 0.015 + storm_strength * 34.0
	var snow_mesh := snow_mm.multimesh
	for i in PARTICLE_COUNT:
		var p: Vector3 = snow_positions[i]
		p.x = px + (fposmod(p.x + dt * snow_wind * (storm_dir_x if storm_strength > 0.15 else 1.0) - px + 26.0, 52.0) - 26.0)
		p.y = py + (fposmod(p.y - dt * (1.1 + storm_strength * 1.6) - py + 16.0, 32.0) - 16.0)
		p.z = pz + (fposmod(p.z + dt * (storm_dir_z * snow_wind if storm_strength > 0.15 else sin(time_sec + float(i)) * 0.55) - pz + 26.0, 52.0) - 26.0)
		snow_positions[i] = p
		var d_lens: float = cam_pos.distance_to(p)
		var flake_scale: float = AscentMath.smoothstep_val(2.2, 4.5, d_lens)
		snow_mesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * flake_scale), p))

	env.background_color = fog_color
	sun_light.light_color = a.sun.lerp(b.sun, t)
	sun_light.light_energy = lerpf(a.sun_energy, b.sun_energy, t)

	# Keep hemisphere/IBL sky cool alpine blue like Three.js HemisphereLight(0xdff1ff, 0x2c362c, 0.92)
	# so Stage IV snow stays crisp cool silver-indigo instead of turning orange!
	sky_mat.sky_top_color = Color.html("#dff1ff").lerp(Color.html("#9db8e6"), night_mix)
	sky_mat.sky_horizon_color = Color.html("#b8d2ea").lerp(Color.html("#58688f"), night_mix)
	sky_mat.ground_horizon_color = Color.html("#5f7082").lerp(Color.html("#323a52"), night_mix)
	sky_mat.ground_bottom_color = Color.html("#2c362c").lerp(Color.html("#1e2438"), night_mix)

	star_mat.albedo_color.a = AscentMath.smoothstep_val(bounds.IV - 5.0, bounds.IV + 70.0, elev) * 0.94 * (1.0 - storm_strength * 0.75)
	snow_mat.albedo_color.a = maxf(AscentMath.smoothstep_val(bounds.III - 6.0, bounds.III + 65.0, elev) * 0.65, storm_strength * 0.95)

	for mat in shared_materials:
		mat.set_shader_parameter("u_cam_pos", cam_pos)
		mat.set_shader_parameter("u_cam_right", cam_right)
		mat.set_shader_parameter("u_cam_fwd", cam_fwd)
		mat.set_shader_parameter("u_side_fog_strength", side_fog_strength)
		mat.set_shader_parameter("u_side_fog_start_angle", settings.side_fog_start_angle)
		mat.set_shader_parameter("u_curve_amount", settings.fov_curve)
		mat.set_shader_parameter("u_fog_color", fog_color)
		mat.set_shader_parameter("u_fog_density", density)

	return {"stage_index": active_idx, "spec": spec}
