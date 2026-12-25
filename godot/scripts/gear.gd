class_name ClimbingGear
extends Node3D

const SPARK_COUNT: int = 48
const ROPE_SEGS: int = 10


class PickState:
	var held: bool = false
	var planted: bool = false
	var x: float = 0.0
	var y: float = 0.0
	var z: float = 0.0
	var nx: float = 0.0
	var ny: float = 1.0
	var nz: float = 0.0
	var swing: float = 0.0


class RopeState:
	var active: bool = false
	var planting: bool = false
	var plant_progress: float = 0.0
	var hauling: bool = false
	var haul_phase: String = ""
	var haul_progress: float = 0.0
	var tug_anim: float = 0.0
	var tug_count: int = 0
	var tug_needed: int = 2
	var tug_decay: float = 0.0
	var whip_pulse: float = 0.0
	var tension: float = 0.0
	var loose: bool = false
	var loose_pos: Vector3 = Vector3.ZERO
	var loose_vel: Vector3 = Vector3.ZERO
	var reel_scroll: float = 0.0
	var reel_scroll_vis: float = 0.0
	var ax: float = 0.0
	var ay: float = 0.0
	var az: float = 0.0
	var nx: float = 0.0
	var ny: float = 0.0
	var nz: float = 1.0
	var belay_len: float = 6.0
	var belay_target: float = 6.0
	var pull_notches: int = 0
	var max_len: float = 14.0
	var last_r_ms: int = 0


class SparkData:
	var pos: Vector3 = Vector3(0.0, -999.0, 0.0)
	var vel: Vector3 = Vector3.ZERO
	var life: float = 0.0


var left_pick_mesh: Node3D
var right_pick_mesh: Node3D
var piton_mesh: Node3D
var rope_mesh_inst: MeshInstance3D

var _rope_immediate: ImmediateMesh
var _rope_nodes: PackedVector3Array = PackedVector3Array()
var _rope_prev: PackedVector3Array = PackedVector3Array()
var _rope_initialized: bool = false
var _ring_a: Array[Vector3] = []
var _ring_b: Array[Vector3] = []
var _offsets: Array[Vector3] = []
var _l_slide_blend: float = 0.0
var _r_slide_blend: float = 0.0
var _l_plant_blend: float = 0.0
var _r_plant_blend: float = 0.0
var _left_grip_mat: StandardMaterial3D
var _right_grip_mat: StandardMaterial3D

var _spark_mm: MultiMeshInstance3D
var _spark_mat: StandardMaterial3D
var _sparks: Array[SparkData] = []
var _spark_cursor: int = 0
var _rng := RandomNumberGenerator.new()


func setup(camera: Camera3D) -> void:
	_rng.randomize()

	_left_grip_mat = StandardMaterial3D.new()
	_left_grip_mat.albedo_color = Color.html("#ea580c")
	_left_grip_mat.roughness = 0.82
	_left_grip_mat.metallic = 0.05

	_right_grip_mat = StandardMaterial3D.new()
	_right_grip_mat.albedo_color = Color.html("#ea580c")
	_right_grip_mat.roughness = 0.82
	_right_grip_mat.metallic = 0.05

	left_pick_mesh = _build_ice_pick_mesh(-1.0, _left_grip_mat)
	right_pick_mesh = _build_ice_pick_mesh(1.0, _right_grip_mat)
	camera.add_child(left_pick_mesh)
	camera.add_child(right_pick_mesh)

	# Spark / ice chip MultiMesh
	var spark_quad := QuadMesh.new()
	spark_quad.size = Vector2(0.11, 0.11)
	_spark_mat = StandardMaterial3D.new()
	_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spark_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_spark_mat.disable_fog = true
	_spark_mat.albedo_color = Color(1.0, 0.894, 0.71, 0.9)

	var spark_multimesh := MultiMesh.new()
	spark_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	spark_multimesh.mesh = spark_quad
	spark_multimesh.instance_count = SPARK_COUNT
	_sparks.resize(SPARK_COUNT)
	for i in SPARK_COUNT:
		_sparks[i] = SparkData.new()
		spark_multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(0.0, -9999.0, 0.0)))

	_spark_mm = MultiMeshInstance3D.new()
	_spark_mm.multimesh = spark_multimesh
	_spark_mm.material_override = _spark_mat
	_spark_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spark_mm.extra_cull_margin = 500.0
	add_child(_spark_mm)

	# Forged piton anchor mesh (when look_at_from_position aims along normal, -Z faces outward)
	piton_mesh = Node3D.new()

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color.html("#cbd5e1")
	steel_mat.metallic = 0.85
	steel_mat.roughness = 0.28

	var sling_mat := StandardMaterial3D.new()
	sling_mat.albedo_color = Color.html("#f97316")
	sling_mat.roughness = 0.78
	sling_mat.metallic = 0.05

	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color.html("#ff8a30")
	ring_mat.emission_enabled = true
	ring_mat.emission = Color.html("#994010")
	ring_mat.emission_energy_multiplier = 0.45
	ring_mat.metallic = 0.65
	ring_mat.roughness = 0.3

	# Steel spike embedded into rock (+Z goes into rock surface)
	var spike_mesh := CylinderMesh.new()
	spike_mesh.top_radius = 0.012
	spike_mesh.bottom_radius = 0.048
	spike_mesh.height = 0.34
	spike_mesh.radial_segments = 6
	var spike_inst := MeshInstance3D.new()
	spike_inst.mesh = spike_mesh
	spike_inst.material_override = steel_mat
	spike_inst.rotation.x = PI * 0.5
	spike_inst.position = Vector3(0.0, 0.0, 0.14)
	piton_mesh.add_child(spike_inst)

	# Collar flange sitting flush on rock surface
	var collar_mesh := CylinderMesh.new()
	collar_mesh.top_radius = 0.075
	collar_mesh.bottom_radius = 0.075
	collar_mesh.height = 0.045
	collar_mesh.radial_segments = 8
	var collar_inst := MeshInstance3D.new()
	collar_inst.mesh = collar_mesh
	collar_inst.material_override = steel_mat
	collar_inst.rotation.x = PI * 0.5
	collar_inst.position = Vector3(0.0, 0.0, -0.02)
	piton_mesh.add_child(collar_inst)

	# Protruding carabiner / anchor ring (-Z is outward normal direction)
	var torus := TorusMesh.new()
	torus.inner_radius = 0.068
	torus.outer_radius = 0.115
	torus.rings = 14
	torus.ring_segments = 8
	var ring_inst := MeshInstance3D.new()
	ring_inst.mesh = torus
	ring_inst.material_override = ring_mat
	ring_inst.rotation.z = PI * 0.5
	ring_inst.position = Vector3(0.0, 0.0, -0.10)
	piton_mesh.add_child(ring_inst)

	# Tied rope knot sleeve at the ring eye
	var knot_mesh := SphereMesh.new()
	knot_mesh.radius = 0.046
	knot_mesh.height = 0.09
	var knot_inst := MeshInstance3D.new()
	knot_inst.mesh = knot_mesh
	knot_inst.material_override = sling_mat
	knot_inst.position = Vector3(0.0, 0.0, -0.16)
	piton_mesh.add_child(knot_inst)

	piton_mesh.visible = false
	add_child(piton_mesh)

	# 3D braided climbing rope (4-sided tube with procedural weave texture)
	_rope_immediate = ImmediateMesh.new()
	var rope_mat := StandardMaterial3D.new()
	rope_mat.albedo_texture = _make_rope_texture()
	rope_mat.roughness = 0.85
	rope_mat.metallic = 0.04
	rope_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	rope_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	rope_mesh_inst = MeshInstance3D.new()
	rope_mesh_inst.mesh = _rope_immediate
	rope_mesh_inst.material_override = rope_mat
	rope_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	rope_mesh_inst.extra_cull_margin = 200.0
	rope_mesh_inst.visible = false
	add_child(rope_mesh_inst)

	_rope_nodes.resize(ROPE_SEGS + 1)
	_rope_prev.resize(ROPE_SEGS + 1)
	_ring_a.resize(4)
	_ring_b.resize(4)
	_offsets.resize(4)


func _make_rope_texture() -> ImageTexture:
	var sz: int = 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for y in sz:
		for x in sz:
			var u: float = float(x) / float(sz)
			var v: float = float(y) / float(sz)
			var diag1: float = sin((u * 4.0 + v * 6.0) * TAU)
			var diag2: float = sin((u * 4.0 - v * 6.0) * TAU)
			var weave: float = 0.5 + 0.5 * (diag1 * 0.6 + diag2 * 0.4)
			var stripe: bool = fmod(u * 3.0 + v * 2.0, 1.0) < 0.24
			var base_col := Color.html("#e26b22") if not stripe else Color.html("#29303b")
			var shade: float = 0.72 + weave * 0.34
			img.set_pixel(x, y, Color(base_col.r * shade, base_col.g * shade, base_col.b * shade, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _build_ice_pick_mesh(side_sign: float, grip_mat: StandardMaterial3D) -> Node3D:
	var grp := Node3D.new()

	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.albedo_color = Color.html("#1e293b")
	shaft_mat.roughness = 0.45
	shaft_mat.metallic = 0.55

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color.html("#d8e4ef")
	steel_mat.roughness = 0.30
	steel_mat.metallic = 0.78

	# Clean sleek tapered shaft + fitted lower grip (angled slightly inward in a shared pivot)
	var body := Node3D.new()
	body.rotation.x = 0.22
	grp.add_child(body)

	var shaft_mesh := CylinderMesh.new()
	shaft_mesh.top_radius = 0.015
	shaft_mesh.bottom_radius = 0.013
	shaft_mesh.height = 0.48
	shaft_mesh.radial_segments = 10
	var shaft := MeshInstance3D.new()
	shaft.mesh = shaft_mesh
	shaft.material_override = shaft_mat
	shaft.position = Vector3(0.0, 0.12, 0.0)
	body.add_child(shaft)

	var grip_mesh := CylinderMesh.new()
	grip_mesh.top_radius = 0.0185
	grip_mesh.bottom_radius = 0.017
	grip_mesh.height = 0.165
	grip_mesh.radial_segments = 10
	var grip := MeshInstance3D.new()
	grip.mesh = grip_mesh
	grip.material_override = grip_mat
	# Seated flush around the bottom portion of the cylindrical shaft (zero gap)
	grip.position = Vector3(0.0, -0.045, 0.0)
	body.add_child(grip)

	# Forged head block & crisp tapered blade
	var head_grp := Node3D.new()
	head_grp.position = Vector3(0.0, 0.355, 0.0)
	body.add_child(head_grp)

	var head_mesh := BoxMesh.new()
	head_mesh.size = Vector3(0.022, 0.026, 0.088)
	var head := MeshInstance3D.new()
	head.mesh = head_mesh
	head.material_override = steel_mat
	head.position = Vector3(0.0, 0.0, 0.01)
	head_grp.add_child(head)

	var adze_mesh := BoxMesh.new()
	adze_mesh.size = Vector3(0.036, 0.016, 0.056)
	var adze := MeshInstance3D.new()
	adze.mesh = adze_mesh
	adze.material_override = steel_mat
	adze.position = Vector3(0.0, 0.002, 0.064)
	adze.rotation.x = -0.14
	head_grp.add_child(adze)

	var blade_mesh := CylinderMesh.new()
	blade_mesh.top_radius = 0.0025
	blade_mesh.bottom_radius = 0.014
	blade_mesh.height = 0.18
	blade_mesh.radial_segments = 5
	var blade := MeshInstance3D.new()
	blade.mesh = blade_mesh
	blade.material_override = steel_mat
	blade.position = Vector3(0.0, -0.022, -0.095)
	blade.rotation.x = -1.85
	head_grp.add_child(blade)

	grp.position = Vector3(side_sign * 0.30, -0.26, -0.44)
	grp.rotation = Vector3(0.10, side_sign * -0.20, side_sign * -0.15)
	grp.visible = false
	return grp


var _origin_vec: Vector3 = Vector3.ZERO


func spawn_pick_chips(pos: Vector3, normal: Vector3, is_ice: bool) -> void:
	_spark_mat.albedo_color = Color.html("#ccf2ffe6") if is_ice else Color.html("#ffe2b0e6")
	var r_pos: Vector3 = pos - _origin_vec
	for _i in 14:
		var sp: SparkData = _sparks[_spark_cursor % SPARK_COUNT]
		_spark_cursor += 1
		sp.pos = r_pos + normal * 0.06
		sp.vel = Vector3(
			normal.x * (1.8 + _rng.randf() * 2.5) + (_rng.randf() - 0.5) * 3.2,
			normal.y * 2.0 + 1.5 + _rng.randf() * 2.8,
			normal.z * (1.8 + _rng.randf() * 2.5) + (_rng.randf() - 0.5) * 3.2
		)
		sp.life = 0.45 + _rng.randf() * 0.25


func spawn_slide_chips(pos: Vector3, normal: Vector3, is_ice: bool, count: int = 4) -> void:
	_spark_mat.albedo_color = Color.html("#d8f6ffdc") if is_ice else Color.html("#e2e8f0cc")
	var r_pos: Vector3 = pos - _origin_vec
	for _i in count:
		var sp: SparkData = _sparks[_spark_cursor % SPARK_COUNT]
		_spark_cursor += 1
		sp.pos = r_pos + normal * 0.05 + Vector3((_rng.randf() - 0.5) * 0.14, (_rng.randf() - 0.5) * 0.10, 0.0)
		sp.vel = Vector3(
			normal.x * (0.9 + _rng.randf() * 1.4) + (_rng.randf() - 0.5) * 1.6,
			0.8 + _rng.randf() * 1.6,
			normal.z * (0.9 + _rng.randf() * 1.4) + (_rng.randf() - 0.5) * 1.2
		)
		sp.life = 0.28 + _rng.randf() * 0.18


func reset_rope_chain() -> void:
	_rope_initialized = false


func on_origin_shifted(delta: Vector3) -> void:
	if delta == Vector3.ZERO:
		return
	_origin_vec += delta
	for i in _rope_nodes.size():
		_rope_nodes[i] -= delta
	for i in _rope_prev.size():
		_rope_prev[i] -= delta
	for sp in _sparks:
		if sp.life > 0.0:
			sp.pos -= delta


func update_gear(
	dt: float,
	time_sec: float,
	left_pick: PickState,
	right_pick: PickState,
	left_sliding: bool,
	right_sliding: bool,
	_left_stamina: float,
	_right_stamina: float,
	rope: RopeState,
	px: float,
	py: float,
	pz: float,
	world: MountainWorld,
	storm_strength: float,
	storm_dir_x: float,
	storm_dir_z: float
) -> void:
	left_pick.swing = maxf(0.0, left_pick.swing - dt * 5.2)
	right_pick.swing = maxf(0.0, right_pick.swing - dt * 5.2)
	rope.whip_pulse = maxf(0.0, rope.whip_pulse - dt * 4.2)

	_l_plant_blend = lerpf(_l_plant_blend, 1.0 if left_pick.planted else 0.0, minf(1.0, 14.0 * dt))
	_r_plant_blend = lerpf(_r_plant_blend, 1.0 if right_pick.planted else 0.0, minf(1.0, 14.0 * dt))

	var breath: float = sin(time_sec * 2.5) * 0.008
	# Overhead wind-up -> forward strike arc on swing; firm forward bite when planted
	var l_swing_wave: float = sin(left_pick.swing * PI)
	var r_swing_wave: float = sin(right_pick.swing * PI)
	var l_arc: float = lerpf(l_swing_wave * 0.92, 0.46, _l_plant_blend)
	var r_arc: float = lerpf(r_swing_wave * 0.92, 0.46, _r_plant_blend)

	# Visual pull-down hoist: planted pick starts high in view when biting above eye level and pulls downward as player climbs up to it
	var l_pull_y: float = clampf((left_pick.y - (py + 1.45)) * 0.13, -0.09, 0.11) * _l_plant_blend
	var r_pull_y: float = clampf((right_pick.y - (py + 1.45)) * 0.13, -0.09, 0.11) * _r_plant_blend

	_l_slide_blend = lerpf(_l_slide_blend, 1.0 if (left_sliding and left_pick.planted) else 0.0, minf(1.0, 9.0 * dt))
	_r_slide_blend = lerpf(_r_slide_blend, 1.0 if (right_sliding and right_pick.planted) else 0.0, minf(1.0, 9.0 * dt))

	# Crisp micro-chatter tremble along the grip & shaft axis while sliding
	var l_shiver: float = (sin(time_sec * 34.0) * 0.65 + sin(time_sec * 59.0) * 0.35)
	var r_shiver: float = (sin(time_sec * 37.0 + 1.3) * 0.65 + sin(time_sec * 61.0) * 0.35)
	var l_jitter := Vector3(
		l_shiver * 0.0024 * _l_slide_blend,
		-0.010 * _l_slide_blend,
		0.003 * _l_slide_blend
	)
	var l_rot_jit := Vector3(
		0.032 * _l_slide_blend,
		0.0,
		l_shiver * 0.015 * _l_slide_blend
	)

	var r_jitter := Vector3(
		r_shiver * 0.0024 * _r_slide_blend,
		-0.010 * _r_slide_blend,
		0.003 * _r_slide_blend
	)
	var r_rot_jit := Vector3(
		0.032 * _r_slide_blend,
		0.0,
		r_shiver * 0.015 * _r_slide_blend
	)

	var l_swing_y: float = l_swing_wave * 0.10 * (1.0 - _l_plant_blend)
	var r_swing_y: float = r_swing_wave * 0.10 * (1.0 - _r_plant_blend)
	var l_reach_z: float = lerpf(l_swing_wave * 0.16, 0.14, _l_plant_blend)
	var r_reach_z: float = lerpf(r_swing_wave * 0.16, 0.14, _r_plant_blend)

	left_pick_mesh.position = Vector3(
		-0.30 + _l_plant_blend * 0.03,
		-0.26 + breath * (1.0 - _l_plant_blend * 0.7) + l_swing_y + l_pull_y + _l_plant_blend * 0.06,
		-0.44 - l_reach_z
	) + l_jitter
	left_pick_mesh.rotation = Vector3(0.10 - l_arc - l_pull_y * 0.65, 0.20, 0.15) + l_rot_jit

	right_pick_mesh.position = Vector3(
		0.30 - _r_plant_blend * 0.03,
		-0.26 + breath * (1.0 - _r_plant_blend * 0.7) + r_swing_y + r_pull_y + _r_plant_blend * 0.06,
		-0.44 - r_reach_z
	) + r_jitter
	right_pick_mesh.rotation = Vector3(0.10 - r_arc - r_pull_y * 0.65, -0.20, -0.15) + r_rot_jit

	var mm := _spark_mm.multimesh
	for i in SPARK_COUNT:
		var sp: SparkData = _sparks[i]
		if sp.life > 0.0:
			sp.life -= dt
			sp.vel.y -= 14.0 * dt
			sp.pos += sp.vel * dt
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, sp.pos))
		else:
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(0.0, -9999.0, 0.0)))

	if world != null:
		_origin_vec = world.get_origin_vec()
	if not rope.active:
		_rope_initialized = false
		return

	var ry: float = py + 0.92
	var orig_v: Vector3 = _origin_vec
	var base_anchor := Vector3(rope.ax + rope.nx * 0.14 - orig_v.x, rope.ay + rope.ny * 0.14 - orig_v.y, rope.az + rope.nz * 0.14 - orig_v.z)
	var anchor := base_anchor
	var player_waist := Vector3(px - orig_v.x, ry - orig_v.y, pz - orig_v.z)
	var player_waist_w := Vector3(px, ry, pz)
	var n_dir := Vector3(rope.nx, rope.ny, rope.nz).normalized()

	if rope.loose:
		rope.reel_scroll_vis = lerpf(rope.reel_scroll_vis, rope.reel_scroll, minf(1.0, 14.0 * dt))
		rope.loose_vel.y -= 21.0 * dt
		if storm_strength > 0.05:
			rope.loose_vel += Vector3(storm_dir_x, 0.0, storm_dir_z) * (storm_strength * 3.8 * dt)
		rope.loose_vel *= maxf(0.0, 1.0 - 0.85 * dt)
		rope.loose_pos += rope.loose_vel * dt

		var loose_sdf: float = world.voxel_gen.eval_sdf(rope.loose_pos.x, rope.loose_pos.y, rope.loose_pos.z)
		var on_rock: bool = false
		if loose_sdf <= 0.14:
			var surf_n: Vector3 = world.voxel_gen.eval_normal(rope.loose_pos.x, rope.loose_pos.y, rope.loose_pos.z, 0.35)
			rope.loose_pos += surf_n * (0.14 - loose_sdf)
			var v_dot_n: float = rope.loose_vel.dot(surf_n)
			if v_dot_n < 0.0:
				rope.loose_vel -= surf_n * v_dot_n * 1.05
			if surf_n.y >= 0.52:
				rope.loose_vel *= maxf(0.0, 1.0 - 18.0 * dt)
				if rope.loose_vel.length_squared() < 0.45:
					rope.loose_vel = Vector3.ZERO
			else:
				rope.loose_vel *= maxf(0.0, 1.0 - 2.4 * dt)
			on_rock = true

		var base_dangle: float = clampf(base_anchor.distance_to(player_waist) * 0.82, 3.6, 8.8)
		var max_tether: float = lerpf(base_dangle, 0.42, rope.reel_scroll_vis)
		var to_piton: Vector3 = rope.loose_pos - player_waist_w
		var d_loose: float = to_piton.length()
		if d_loose > max_tether and d_loose > 0.001:
			var rn: Vector3 = to_piton / d_loose
			rope.loose_pos = player_waist_w + rn * max_tether
			var r_vel: float = rope.loose_vel.dot(rn)
			if r_vel > 0.0:
				rope.loose_vel -= rn * r_vel * 1.15
			rope.loose_vel -= rn * (dt * 6.5)

		anchor = rope.loose_pos - orig_v
		piton_mesh.position = rope.loose_pos - orig_v
		var spd_loose: float = rope.loose_vel.length()
		var tumble_scale: float = clampf(spd_loose * 0.45, 0.0, 1.0) if on_rock else 1.0
		piton_mesh.rotate_x(dt * 5.2 * tumble_scale)
		piton_mesh.rotate_y(dt * 3.4 * tumble_scale)
	else:
		# Keep piton mesh 100% locked at anchor surface (zero goofy up/down bobbing) until popped free
		piton_mesh.position = Vector3(rope.ax - orig_v.x, rope.ay - orig_v.y, rope.az - orig_v.z)

	var dist: float = anchor.distance_to(player_waist)

	if not _rope_initialized:
		for i in ROPE_SEGS + 1:
			var t: float = float(i) / float(ROPE_SEGS)
			var init_pt: Vector3 = anchor.lerp(player_waist, t)
			_rope_nodes[i] = init_pt
			_rope_prev[i] = init_pt
		_rope_initialized = true

	# Verlet step with gravity + storm wind sway + upward/back tap-yank pull wave
	var wind_vec := Vector3(storm_dir_x, 0.08, storm_dir_z) * (storm_strength * 14.0)
	var grav_vec := Vector3(0.0, -14.0, 0.0)
	var dt_sq: float = dt * dt
	var rope_dir: Vector3 = (player_waist - anchor).normalized()
	var whip_side: Vector3 = rope_dir.cross(Vector3.UP)
	if whip_side.length_squared() < 0.01:
		whip_side = Vector3.RIGHT
	else:
		whip_side = whip_side.normalized()
	var whip_norm := (n_dir + Vector3(0.0, 0.15, 0.0)).normalized()
	var is_yanking: bool = rope.tug_anim > 0.01

	for i in range(1, ROPE_SEGS):
		var cur: Vector3 = _rope_nodes[i]
		var prev: Vector3 = _rope_prev[i]
		var vel: Vector3 = (cur - prev) * (0.82 if is_yanking else 0.88)
		_rope_prev[i] = cur
		var next_pt: Vector3 = cur + vel + ((grav_vec * (0.88 if is_yanking else 1.0)) + wind_vec) * dt_sq
		var nt: float = float(i) / float(ROPE_SEGS)
		if rope.whip_pulse > 0.01:
			var wave_front: float = 1.0 - rope.whip_pulse
			var w_dist_f: float = absf(nt - clampf(wave_front, 0.05, 0.95))
			if w_dist_f < 0.34:
				var w_env: float = cos((w_dist_f / 0.34) * PI * 0.5)
				var snap_dir := ((player_waist - cur).normalized() * 0.85 + whip_norm * 0.20).normalized()
				next_pt += snap_dir * (w_env * rope.whip_pulse * 0.11)
		_rope_nodes[i] = next_pt

	_rope_nodes[0] = anchor
	_rope_nodes[ROPE_SEGS] = player_waist

	# Fast constraint solver (zero FBM calls; O(1) cached surface pushout once per frame)
	var target_total: float = dist + 0.14 if rope.loose else clampf(maxf(dist, rope.belay_len), 0.5, rope.max_len + 0.4)
	if is_yanking:
		target_total = dist + 0.22 * (1.0 - rope.tug_anim)
	var rope_len: float = lerpf(dist, target_total, 0.42)
	var seg_len: float = maxf(0.04, rope_len / float(ROPE_SEGS))

	for _iter in 4:
		_rope_nodes[0] = anchor
		_rope_nodes[ROPE_SEGS] = player_waist
		for i in ROPE_SEGS:
			var a: Vector3 = _rope_nodes[i]
			var b: Vector3 = _rope_nodes[i + 1]
			var delta: Vector3 = b - a
			var d: float = delta.length()
			if d > 0.0001:
				var diff: float = (d - seg_len) / d
				if i == 0:
					_rope_nodes[i + 1] = b - delta * diff
				elif i + 1 == ROPE_SEGS:
					_rope_nodes[i] = a + delta * diff
				else:
					_rope_nodes[i] = a + delta * (diff * 0.5)
					_rope_nodes[i + 1] = b - delta * (diff * 0.5)

	for i in range(1, ROPE_SEGS):
		var pt: Vector3 = _rope_nodes[i]
		var r_sdf: float = world.voxel_gen.eval_sdf(pt.x + orig_v.x, pt.y + orig_v.y, pt.z + orig_v.z)
		if r_sdf < 0.08:
			pt += world.voxel_gen.eval_normal(pt.x + orig_v.x, pt.y + orig_v.y, pt.z + orig_v.z, 0.35) * (0.08 - r_sdf)
		_rope_nodes[i] = pt

	# Build 3D 4-sided extruded braided rope mesh
	var radius: float = 0.022
	var v_scale: float = maxf(1.0, rope_len) * 2.4

	_rope_immediate.clear_surfaces()
	var surface_started: bool = false

	for i in ROPE_SEGS:
		var p0: Vector3 = _rope_nodes[i]
		var p1: Vector3 = _rope_nodes[i + 1]
		var tangent: Vector3 = p1 - p0
		if tangent.length_squared() < 0.00001:
			continue
		if not surface_started:
			_rope_immediate.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			surface_started = true
		tangent = tangent.normalized()
		var up_ref := Vector3.RIGHT if absf(tangent.dot(Vector3.UP)) > 0.94 else Vector3.UP
		var side_x: Vector3 = tangent.cross(up_ref).normalized() * radius
		var side_y: Vector3 = side_x.cross(tangent).normalized() * radius

		_offsets[0] = side_x
		_offsets[1] = side_y
		_offsets[2] = -side_x
		_offsets[3] = -side_y

		for k in 4:
			_ring_a[k] = p0 + _offsets[k]
			_ring_b[k] = p1 + _offsets[k]

		var v0: float = (float(i) / float(ROPE_SEGS)) * v_scale
		var v1: float = (float(i + 1) / float(ROPE_SEGS)) * v_scale

		for k in 4:
			var kn: int = (k + 1) % 4
			var u0: float = float(k) * 0.25
			var u1: float = float(k + 1) * 0.25
			var nrm: Vector3 = (_offsets[k] + _offsets[kn]).normalized()

			_rope_immediate.surface_set_normal(nrm)
			_rope_immediate.surface_set_uv(Vector2(u0, v0))
			_rope_immediate.surface_add_vertex(_ring_a[k])

			_rope_immediate.surface_set_normal(nrm)
			_rope_immediate.surface_set_uv(Vector2(u0, v1))
			_rope_immediate.surface_add_vertex(_ring_b[k])

			_rope_immediate.surface_set_normal(nrm)
			_rope_immediate.surface_set_uv(Vector2(u1, v1))
			_rope_immediate.surface_add_vertex(_ring_b[kn])

			_rope_immediate.surface_set_normal(nrm)
			_rope_immediate.surface_set_uv(Vector2(u0, v0))
			_rope_immediate.surface_add_vertex(_ring_a[k])

			_rope_immediate.surface_set_normal(nrm)
			_rope_immediate.surface_set_uv(Vector2(u1, v1))
			_rope_immediate.surface_add_vertex(_ring_b[kn])

			_rope_immediate.surface_set_normal(nrm)
			_rope_immediate.surface_set_uv(Vector2(u1, v0))
			_rope_immediate.surface_add_vertex(_ring_a[kn])

	if surface_started:
		_rope_immediate.surface_end()
