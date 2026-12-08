class_name VehicleFX
extends Node3D

const SPARK_COUNT: int = 180
const TRACK_COUNT: int = 240


class ParticleData:
	var pos: Vector3 = Vector3(0.0, -9999.0, 0.0)
	var vel: Vector3 = Vector3.ZERO
	var life: float = 0.0
	var max_life: float = 0.35
	var scale0: float = 0.25
	var col: Color = Color.WHITE
	var is_smoke: bool = false


class TrackData:
	var pos: Vector3 = Vector3(0.0, -9999.0, 0.0)
	var basis: Basis = Basis.IDENTITY
	var life: float = 0.0
	var max_life: float = 12.0
	var col: Color = Color.WHITE


var _particle_mm: MultiMeshInstance3D
var _particle_mat: StandardMaterial3D
var _particles: Array[ParticleData] = []
var _particle_cursor: int = 0

var _track_mm: MultiMeshInstance3D
var _track_mat: StandardMaterial3D
var _tracks: Array[TrackData] = []
var _track_cursor: int = 0
var _track_fade_accum: float = 0.0
var _active_tracks: int = 0
var _active_particles: int = 0
var _last_wheel_track_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _last_wheel_track_valid: Array[bool] = [false, false, false, false]

var _rng := RandomNumberGenerator.new()


func setup() -> void:
	_rng.randomize()
	_build_particle_pool()
	_build_tire_tracks()


func _build_particle_pool() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.24, 0.24)
	_particle_mat = StandardMaterial3D.new()
	_particle_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_particle_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_particle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_particle_mat.vertex_color_use_as_albedo = true
	_particle_mat.disable_fog = true

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	mm.instance_count = SPARK_COUNT
	_particles.resize(SPARK_COUNT)
	for i in SPARK_COUNT:
		_particles[i] = ParticleData.new()
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(0.0, -9999.0, 0.0)))
		mm.set_instance_color(i, Color.WHITE)

	_particle_mm = MultiMeshInstance3D.new()
	_particle_mm.top_level = true
	_particle_mm.multimesh = mm
	_particle_mm.material_override = _particle_mat
	_particle_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_particle_mm.extra_cull_margin = 500.0
	add_child(_particle_mm)


func _build_tire_tracks() -> void:
	var tw: int = 32
	var th: int = 64
	var img := Image.create(tw, th, false, Image.FORMAT_RGBA8)
	for py_i in th:
		var v: float = (float(py_i) + 0.5) / float(th) * 2.0 - 1.0
		var edge_y: float = clampf(1.0 - pow(absf(v), 2.4), 0.0, 1.0)
		for px_i in tw:
			var u: float = (float(px_i) + 0.5) / float(tw) * 2.0 - 1.0
			var edge_x: float = clampf(1.0 - pow(absf(u), 2.8), 0.0, 1.0)
			var chev: float = sin((v * 4.5 + absf(u) * 1.15) * TAU)
			var lug: float = 0.92 if chev > -0.10 else 0.34
			if absf(u) < 0.14:
				lug *= 0.25
			elif absf(u) > 0.64 and absf(u) < 0.92:
				lug = maxf(lug, 0.68)
			var alpha: float = clampf(lug * edge_x * edge_y * 0.85, 0.0, 0.85)
			img.set_pixel(px_i, py_i, Color(1.0, 1.0, 1.0, alpha))

	var tex := ImageTexture.create_from_image(img)

	var hw: float = 0.25
	var hl: float = 0.44
	var verts := PackedVector3Array([
		Vector3(-hw, 0.0, -hl),
		Vector3(hw, 0.0, -hl),
		Vector3(hw, 0.0, hl),
		Vector3(-hw, 0.0, -hl),
		Vector3(hw, 0.0, hl),
		Vector3(-hw, 0.0, hl),
	])
	var norms := PackedVector3Array([
		Vector3.UP, Vector3.UP, Vector3.UP,
		Vector3.UP, Vector3.UP, Vector3.UP,
	])
	var uvs := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
		Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
	])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var q_mesh := ArrayMesh.new()
	q_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	_track_mat = StandardMaterial3D.new()
	_track_mat.albedo_color = Color.WHITE
	_track_mat.albedo_texture = tex
	_track_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_track_mat.vertex_color_use_as_albedo = true
	_track_mat.roughness = 0.95
	_track_mat.metallic = 0.0
	_track_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_track_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = q_mesh
	mm.instance_count = TRACK_COUNT
	_tracks.resize(TRACK_COUNT)
	for i in TRACK_COUNT:
		_tracks[i] = TrackData.new()
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(0.0, -9999.0, 0.0)))
		mm.set_instance_color(i, Color(0.0, 0.0, 0.0, 0.0))

	_track_mm = MultiMeshInstance3D.new()
	_track_mm.top_level = true
	_track_mm.multimesh = mm
	_track_mm.material_override = _track_mat
	_track_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_track_mm.extra_cull_margin = 500.0
	add_child(_track_mm)


func clear_tracks() -> void:
	_last_wheel_track_valid = [false, false, false, false]
	if _track_mm == null:
		return
	var mm: MultiMesh = _track_mm.multimesh
	for i in TRACK_COUNT:
		_tracks[i].life = 0.0
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(0.0, -9999.0, 0.0)))
		mm.set_instance_color(i, Color(0.0, 0.0, 0.0, 0.0))


func reset_wheel_track(wheel_idx: int) -> void:
	if wheel_idx >= 0 and wheel_idx < 4:
		_last_wheel_track_valid[wheel_idx] = false


func stamp_track_for_wheel(
	wheel_idx: int,
	hit_pt: Vector3,
	wn: Vector3,
	car_basis: Basis,
	speed_mps: float,
	world: MountainWorld
) -> void:
	if wheel_idx < 0 or wheel_idx >= 4:
		return
	if not _last_wheel_track_valid[wheel_idx]:
		if speed_mps > 0.35:
			_last_wheel_track_pos[wheel_idx] = hit_pt
			_last_wheel_track_valid[wheel_idx] = true
			_stamp_tire_track(hit_pt, wn, -car_basis.z, car_basis, world)
	elif hit_pt.distance_squared_to(_last_wheel_track_pos[wheel_idx]) >= 0.27:
		var travel_dir: Vector3 = hit_pt - _last_wheel_track_pos[wheel_idx]
		_last_wheel_track_pos[wheel_idx] = hit_pt
		_stamp_tire_track(hit_pt, wn, travel_dir, car_basis, world)


func _spawn_particle(p_pos: Vector3, p_vel: Vector3, p_life: float, p_scale: float, p_col: Color, p_is_smoke: bool = false) -> void:
	var pt: ParticleData = _particles[_particle_cursor % SPARK_COUNT]
	_particle_cursor += 1
	if pt.life <= 0.0:
		_active_particles += 1
	pt.pos = p_pos
	pt.vel = p_vel
	pt.life = p_life
	pt.max_life = maxf(0.05, p_life)
	pt.scale0 = p_scale
	pt.col = p_col
	pt.is_smoke = p_is_smoke


func emit_spike_impact(pos: Vector3, car_basis: Basis, surface_mat: String, spike_offsets: Array[Vector3]) -> void:
	var col := Color(0.88, 0.92, 0.96, 0.74) if (surface_mat == "snow" or surface_mat == "ice") else Color(0.48, 0.44, 0.38, 0.74)
	for sp_off in spike_offsets:
		var gp: Vector3 = pos + car_basis * Vector3(sp_off.x, 0.06, sp_off.z)
		for _k in 5:
			var ang: float = _rng.randf() * TAU
			var pv := Vector3(cos(ang) * _rng.randf_range(1.6, 3.6), _rng.randf_range(1.4, 3.0), sin(ang) * _rng.randf_range(1.6, 3.6))
			_spawn_particle(gp, pv, _rng.randf_range(0.24, 0.40), _rng.randf_range(0.60, 1.15), col)


func emit_spike_release_steam(pos: Vector3, car_basis: Basis, spike_offsets: Array[Vector3]) -> void:
	for sp_off in spike_offsets:
		var sx_s: float = -1.0 if sp_off.x < 0.0 else 1.0
		var gp: Vector3 = pos + car_basis * Vector3(sp_off.x, 0.50, sp_off.z)
		for _k in 4:
			var out_v: Vector3 = car_basis * Vector3(sx_s * _rng.randf_range(1.8, 3.8), _rng.randf_range(0.6, 2.0), _rng.randf_range(-0.9, 0.9))
			_spawn_particle(gp, out_v, _rng.randf_range(0.28, 0.52), _rng.randf_range(0.85, 1.45), Color(0.92, 0.95, 1.0, 0.65), true)


func emit_cold_gas_smoke(pos: Vector3, vel: Vector3, car_basis: Basis, is_burst: bool) -> void:
	var count: int = 16 if is_burst else 2
	for _i in count:
		var side_x: float = -1.0 if (_i % 2 == 0) else 1.0
		var port_pick: int = _rng.randi_range(0, 2)
		var local_p: Vector3
		var out_v: Vector3
		if port_pick == 0:
			local_p = Vector3(side_x * 0.96, 1.82 + _rng.randf_range(-0.04, 0.06), 0.22 + _rng.randf_range(-0.10, 0.10))
			out_v = car_basis * Vector3(side_x * _rng.randf_range(2.6, 5.2), _rng.randf_range(1.2, 3.4), _rng.randf_range(0.6, 2.8))
		elif port_pick == 1:
			local_p = Vector3(side_x * 0.96, 1.54 + _rng.randf_range(-0.04, 0.06), -0.82 + _rng.randf_range(-0.10, 0.10))
			out_v = car_basis * Vector3(side_x * _rng.randf_range(2.2, 4.6), _rng.randf_range(0.8, 2.4), _rng.randf_range(0.2, 2.2))
		else:
			local_p = Vector3(side_x * 0.52, 1.30 + _rng.randf_range(-0.05, 0.05), 2.94 + _rng.randf_range(-0.04, 0.08))
			out_v = car_basis * Vector3(side_x * _rng.randf_range(0.8, 2.4), _rng.randf_range(-1.6, 0.6), _rng.randf_range(3.6, 6.8))
		var wp: Vector3 = pos + car_basis * local_p
		var shade: float = _rng.randf_range(0.92, 0.99)
		var col := Color(shade, shade + 0.01, 1.0, _rng.randf_range(0.55, 0.78))
		_spawn_particle(
			wp,
			vel * 0.42 + out_v,
			_rng.randf_range(0.45, 0.85) if is_burst else _rng.randf_range(0.38, 0.72),
			_rng.randf_range(1.6, 2.6) if is_burst else _rng.randf_range(1.35, 2.25),
			col,
			true
		)


func emit_rear_boost_spark(
	pos: Vector3,
	vel: Vector3,
	car_basis: Basis,
	overdrive: bool,
	nozzle_l: Vector3 = Vector3(-0.52, 1.30, 2.94),
	nozzle_r: Vector3 = Vector3(0.52, 1.30, 2.94)
) -> void:
	for nz in [nozzle_l, nozzle_r]:
		var jitter := Vector3(_rng.randf_range(-0.06, 0.06), _rng.randf_range(-0.05, 0.05), 0.06)
		var wp: Vector3 = pos + car_basis * (nz + jitter)
		var out_v: Vector3 = car_basis * Vector3(_rng.randf_range(-0.75, 0.75), _rng.randf_range(-0.35, 0.95), _rng.randf_range(5.0, 9.2))
		var c := Color(0.76, 0.90, 1.0, 0.78) if overdrive else Color(0.96, 0.72, 0.40, 0.74)
		_spawn_particle(wp, vel * 0.25 + out_v, _rng.randf_range(0.14, 0.26), _rng.randf_range(0.55, 1.05), c)


func emit_tire_roost(pos: Vector3, vel: Vector3, car_basis: Basis, surface_mat: String, wheel_offsets: Array[Vector3]) -> void:
	var col: Color
	match surface_mat:
		"snow":
			col = Color(0.92, 0.95, 0.98, 0.72)
		"ice":
			col = Color(0.78, 0.88, 0.94, 0.70)
		"water":
			col = Color(0.78, 0.91, 0.98, 0.74)
		"dirt", "grass":
			col = Color(0.44, 0.40, 0.34, 0.68)
		_:
			col = Color(0.54, 0.53, 0.51, 0.66)
	for wi in [2, 3]:
		var local_p: Vector3 = wheel_offsets[wi] + Vector3(_rng.randf_range(-0.18, 0.18), 0.14, 0.44)
		var wp: Vector3 = pos + car_basis * local_p
		var throw_v: Vector3 = car_basis * Vector3(_rng.randf_range(-1.4, 1.4), _rng.randf_range(1.4, 3.4), _rng.randf_range(2.0, 4.4))
		_spawn_particle(wp, vel * 0.25 + throw_v, _rng.randf_range(0.24, 0.42), _rng.randf_range(0.7, 1.25), col)


func emit_land_dust(pos: Vector3, impact_spd: float, surface_mat: String) -> void:
	var n_burst: int = clampi(int(impact_spd * 1.4), 6, 18)
	var col := Color(0.88, 0.91, 0.95, 0.68) if (surface_mat == "snow" or surface_mat == "ice") else Color(0.50, 0.47, 0.42, 0.68)
	for i in n_burst:
		var ang: float = (float(i) / float(n_burst)) * TAU + _rng.randf_range(-0.2, 0.2)
		var wp: Vector3 = pos + Vector3(cos(ang) * 1.15, 0.15, sin(ang) * 1.35)
		var pv := Vector3(cos(ang) * _rng.randf_range(2.2, 4.8), _rng.randf_range(1.0, 2.8), sin(ang) * _rng.randf_range(2.2, 4.8))
		_spawn_particle(wp, pv, _rng.randf_range(0.26, 0.45), _rng.randf_range(0.8, 1.45), col)


func step_fx(dt: float) -> void:
	_update_particles(dt)
	_update_tracks(dt)


func _update_particles(dt: float) -> void:
	if _particle_mm == null or _active_particles <= 0:
		return
	var mm: MultiMesh = _particle_mm.multimesh
	var alive: int = 0
	for i in SPARK_COUNT:
		var pt: ParticleData = _particles[i]
		if pt.life > 0.0:
			pt.life -= dt
			if pt.life <= 0.0:
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(0.0, -9999.0, 0.0)))
			else:
				alive += 1
				var t_norm: float = clampf(pt.life / pt.max_life, 0.0, 1.0)
				var sc: float
				if pt.is_smoke:
					pt.vel *= maxf(0.0, 1.0 - 2.8 * dt)
					pt.vel.y += 1.5 * dt
					pt.pos += pt.vel * dt
					sc = maxf(0.15, pt.scale0 * (0.65 + 2.1 * (1.0 - t_norm)))
					mm.set_instance_color(i, Color(pt.col.r, pt.col.g, pt.col.b, pt.col.a * pow(t_norm, 0.85)))
				else:
					pt.vel.y -= 11.5 * dt
					pt.pos += pt.vel * dt
					sc = maxf(0.05, pt.scale0 * t_norm)
					mm.set_instance_color(i, Color(pt.col.r, pt.col.g, pt.col.b, pt.col.a * t_norm))
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(sc, sc, sc)), pt.pos))
	_active_particles = alive


func _stamp_tire_track(hit_pt: Vector3, wn: Vector3, raw_fwd: Vector3, car_basis: Basis, world: MountainWorld) -> void:
	if _track_mm == null:
		return
	var t_fwd: Vector3 = raw_fwd - wn * raw_fwd.dot(wn)
	if t_fwd.length_squared() < 1e-4:
		t_fwd = -car_basis.z - wn * (-car_basis.z).dot(wn)
	if t_fwd.length_squared() < 1e-4:
		return
	t_fwd = t_fwd.normalized()
	var t_right: Vector3 = t_fwd.cross(wn)
	if t_right.length_squared() < 1e-4:
		return
	t_right = t_right.normalized()
	t_fwd = wn.cross(t_right).normalized()

	var mat_here: String = world.get_surface_material_at(hit_pt.x, hit_pt.y)
	var col: Color
	match mat_here:
		"snow":
			col = Color(0.54, 0.61, 0.69, 0.68)
		"ice":
			col = Color(0.76, 0.88, 0.96, 0.44)
		"dirt", "grass":
			col = Color(0.16, 0.13, 0.10, 0.68)
		_:
			col = Color(0.24, 0.24, 0.25, 0.46)

	var idx: int = _track_cursor % TRACK_COUNT
	_track_cursor += 1
	var td: TrackData = _tracks[idx]
	if td.life <= 0.0:
		_active_tracks += 1
	td.pos = hit_pt + wn * 0.052
	td.basis = Basis(t_right, wn, -t_fwd)
	td.life = 12.0
	td.max_life = 12.0
	td.col = col
	var mm: MultiMesh = _track_mm.multimesh
	mm.set_instance_transform(idx, Transform3D(td.basis, td.pos))
	mm.set_instance_color(idx, td.col)


func _update_tracks(dt: float) -> void:
	if _track_mm == null or _active_tracks <= 0:
		return
	_track_fade_accum += dt
	if _track_fade_accum < 0.10:
		return
	var step_dt: float = _track_fade_accum
	_track_fade_accum = 0.0
	var mm: MultiMesh = _track_mm.multimesh
	var alive: int = 0
	for i in TRACK_COUNT:
		var td: TrackData = _tracks[i]
		if td.life > 0.0:
			td.life -= step_dt
			if td.life <= 0.0:
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(0.0, -9999.0, 0.0)))
				mm.set_instance_color(i, Color(0.0, 0.0, 0.0, 0.0))
			else:
				alive += 1
				var t_norm: float = clampf(td.life / td.max_life, 0.0, 1.0)
				var fade_a: float = clampf(t_norm * 2.2, 0.0, 1.0)
				mm.set_instance_color(i, Color(td.col.r, td.col.g, td.col.b, td.col.a * fade_a))
	_active_tracks = alive
