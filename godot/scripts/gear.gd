class_name ClimbingGear
extends Node3D

const SPARK_COUNT: int = 48
const ROPE_SEGS: int = 14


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
	var ax: float = 0.0
	var ay: float = 0.0
	var az: float = 0.0
	var nx: float = 0.0
	var ny: float = 0.0
	var nz: float = 1.0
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
var _spark_mm: MultiMeshInstance3D
var _spark_mat: StandardMaterial3D
var _sparks: Array[SparkData] = []
var _spark_cursor: int = 0
var _rng := RandomNumberGenerator.new()


func setup(camera: Camera3D) -> void:
	_rng.randomize()

	left_pick_mesh = _build_ice_pick_mesh(-1.0)
	right_pick_mesh = _build_ice_pick_mesh(1.0)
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

	# Piton anchor mesh
	piton_mesh = Node3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.105
	torus.outer_radius = 0.175
	torus.rings = 12
	torus.ring_segments = 6
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color.html("#ff8a30")
	ring_mat.emission_enabled = true
	ring_mat.emission = Color.html("#994010")
	ring_mat.emission_energy_multiplier = 0.8
	ring_mat.metallic = 0.65
	ring_mat.roughness = 0.3
	var ring_inst := MeshInstance3D.new()
	ring_inst.mesh = torus
	ring_inst.material_override = ring_mat
	ring_inst.rotation.x = PI * 0.5
	piton_mesh.add_child(ring_inst)

	var spike_mesh := CylinderMesh.new()
	spike_mesh.top_radius = 0.0
	spike_mesh.bottom_radius = 0.06
	spike_mesh.height = 0.35
	spike_mesh.radial_segments = 5
	var spike_mat := StandardMaterial3D.new()
	spike_mat.albedo_color = Color.html("#d0d8e0")
	spike_mat.metallic = 0.85
	spike_mat.roughness = 0.25
	var spike_inst := MeshInstance3D.new()
	spike_inst.mesh = spike_mesh
	spike_inst.material_override = spike_mat
	spike_inst.rotation.x = PI * 0.5
	piton_mesh.add_child(spike_inst)
	piton_mesh.visible = false
	add_child(piton_mesh)

	# Dynamic catenary rope ribbon
	_rope_immediate = ImmediateMesh.new()
	var rope_mat := StandardMaterial3D.new()
	rope_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rope_mat.albedo_color = Color.html("#ff9233")
	rope_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	rope_mesh_inst = MeshInstance3D.new()
	rope_mesh_inst.mesh = _rope_immediate
	rope_mesh_inst.material_override = rope_mat
	rope_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rope_mesh_inst.extra_cull_margin = 200.0
	rope_mesh_inst.visible = false
	add_child(rope_mesh_inst)


func _build_ice_pick_mesh(side_sign: float) -> Node3D:
	var grp := Node3D.new()

	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.albedo_color = Color.html("#343b46")
	shaft_mat.roughness = 0.68
	shaft_mat.metallic = 0.35

	var grip_mat := StandardMaterial3D.new()
	grip_mat.albedo_color = Color.html("#d96b27")
	grip_mat.roughness = 0.82
	grip_mat.metallic = 0.05

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color.html("#cfdbe6")
	steel_mat.roughness = 0.34
	steel_mat.metallic = 0.78

	var grip_cyl := CylinderMesh.new()
	grip_cyl.top_radius = 0.014
	grip_cyl.bottom_radius = 0.016
	grip_cyl.height = 0.16
	grip_cyl.radial_segments = 6
	var grip := MeshInstance3D.new()
	grip.mesh = grip_cyl
	grip.material_override = grip_mat
	grp.add_child(grip)

	var shaft_cyl := CylinderMesh.new()
	shaft_cyl.top_radius = 0.011
	shaft_cyl.bottom_radius = 0.014
	shaft_cyl.height = 0.36
	shaft_cyl.radial_segments = 6
	var shaft := MeshInstance3D.new()
	shaft.mesh = shaft_cyl
	shaft.material_override = shaft_mat
	shaft.position = Vector3(0.0, 0.22, -0.04)
	shaft.rotation.x = 0.22
	grp.add_child(shaft)

	var head_box := BoxMesh.new()
	head_box.size = Vector3(0.02, 0.024, 0.12)
	var head := MeshInstance3D.new()
	head.mesh = head_box
	head.material_override = steel_mat
	head.position = Vector3(0.0, 0.4, -0.09)
	grp.add_child(head)

	var spike_cone := CylinderMesh.new()
	spike_cone.top_radius = 0.0
	spike_cone.bottom_radius = 0.014
	spike_cone.height = 0.16
	spike_cone.radial_segments = 4
	var spike := MeshInstance3D.new()
	spike.mesh = spike_cone
	spike.material_override = steel_mat
	spike.rotation.x = -PI * 0.62
	spike.position = Vector3(0.0, 0.37, -0.2)
	grp.add_child(spike)

	var adze_box := BoxMesh.new()
	adze_box.size = Vector3(0.032, 0.012, 0.07)
	var adze := MeshInstance3D.new()
	adze.mesh = adze_box
	adze.material_override = steel_mat
	adze.position = Vector3(0.0, 0.4, -0.01)
	grp.add_child(adze)

	grp.position = Vector3(side_sign * 0.32, -0.34, -0.44)
	grp.rotation = Vector3(0.15, side_sign * -0.22, side_sign * -0.18)
	grp.visible = false
	return grp


func spawn_pick_chips(pos: Vector3, normal: Vector3, is_ice: bool) -> void:
	_spark_mat.albedo_color = Color.html("#bbeeffe6") if is_ice else Color.html("#ffe2b0e6")
	for _i in 14:
		var sp: SparkData = _sparks[_spark_cursor % SPARK_COUNT]
		_spark_cursor += 1
		sp.pos = pos + normal * 0.06
		sp.vel = Vector3(
			normal.x * (1.8 + _rng.randf() * 2.5) + (_rng.randf() - 0.5) * 3.2,
			normal.y * 2.0 + 1.5 + _rng.randf() * 2.8,
			normal.z * (1.8 + _rng.randf() * 2.5) + (_rng.randf() - 0.5) * 3.2
		)
		sp.life = 0.45 + _rng.randf() * 0.25


func update_gear(
	dt: float,
	time_sec: float,
	left_pick: PickState,
	right_pick: PickState,
	rope: RopeState,
	px: float,
	py: float,
	pz: float
) -> void:
	left_pick.swing = maxf(0.0, left_pick.swing - dt * 6.5)
	right_pick.swing = maxf(0.0, right_pick.swing - dt * 6.5)
	var breath: float = sin(time_sec * 2.5) * 0.008
	var l_arc: float = 0.45 if left_pick.planted else sin(left_pick.swing * PI) * 0.95
	var r_arc: float = 0.45 if right_pick.planted else sin(right_pick.swing * PI) * 0.95

	left_pick_mesh.position = Vector3(
		-0.32,
		-0.34 + breath + (0.08 if left_pick.planted else 0.0),
		-0.44 - (0.12 if left_pick.planted else l_arc * 0.16)
	)
	left_pick_mesh.rotation = Vector3(0.15 - l_arc, 0.22, 0.18)

	right_pick_mesh.position = Vector3(
		0.32,
		-0.34 + breath + (0.08 if right_pick.planted else 0.0),
		-0.44 - (0.12 if right_pick.planted else r_arc * 0.16)
	)
	right_pick_mesh.rotation = Vector3(0.15 - r_arc, -0.22, -0.18)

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

	if rope.active:
		var ry: float = py + 0.95
		var anchor := Vector3(rope.ax, rope.ay, rope.az)
		var player_waist := Vector3(px, ry, pz)
		var dist: float = player_waist.distance_to(anchor)
		var slack: float = maxf(0.0, (rope.max_len - dist) * 0.18)
		var dir_vec: Vector3 = (player_waist - anchor).normalized() if dist > 0.001 else Vector3.FORWARD
		var side_vec: Vector3 = dir_vec.cross(Vector3.UP)
		if side_vec.length_squared() < 0.001:
			side_vec = Vector3.RIGHT
		else:
			side_vec = side_vec.normalized()
		var half_w: Vector3 = side_vec * 0.022

		_rope_immediate.clear_surfaces()
		_rope_immediate.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for i in ROPE_SEGS + 1:
			var t: float = float(i) / float(ROPE_SEGS)
			var pt := Vector3(
				lerpf(rope.ax, px, t),
				lerpf(rope.ay, ry, t) - sin(t * PI) * slack,
				lerpf(rope.az, pz, t)
			)
			_rope_immediate.surface_add_vertex(pt - half_w)
			_rope_immediate.surface_add_vertex(pt + half_w)
		_rope_immediate.surface_end()
