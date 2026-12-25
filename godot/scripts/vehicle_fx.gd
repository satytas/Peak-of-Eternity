class_name VehicleFX
extends Node3D

const SPARK_COUNT: int = 440
const CLOD_COUNT: int = 260
const BLADE_COUNT: int = 180
const CHUNK_COUNT: int = 260
const SPHERE_COUNT: int = 200
const STREAK_COUNT: int = 260
const FIRE_COUNT: int = 240
const RING_COUNT: int = 100
const TRACK_COUNT: int = 360


class ParticleData:
	var pos: Vector3 = Vector3(0.0, -9999.0, 0.0)
	var vel: Vector3 = Vector3.ZERO
	var life: float = 0.0
	var max_life: float = 0.35
	var scale0: float = 0.25
	var col: Color = Color.WHITE
	var is_smoke: bool = false
	var is_spray: bool = false
	var drag: float = 2.6
	var buoy: float = 1.4
	var grow: float = 1.45
	var rot_2d: float = 0.0
	var rot_2d_vel: float = 0.0
	var variant: int = 0
	var aspect: float = 1.0


class ClodData:
	var pos: Vector3 = Vector3(0.0, -9999.0, 0.0)
	var vel: Vector3 = Vector3.ZERO
	var rot: Vector3 = Vector3.ZERO
	var rot_vel: Vector3 = Vector3.ZERO
	var life: float = 0.0
	var max_life: float = 0.35
	var scale0: float = 0.25
	var col: Color = Color.WHITE
	var grav: float = 15.0
	var drag: float = 1.8
	var rot_2d: float = 0.0
	var rot_2d_vel: float = 0.0
	var variant: int = 0
	var aspect: float = 1.0


class FireData:
	var pos: Vector3 = Vector3(0.0, -9999.0, 0.0)
	var vel: Vector3 = Vector3.ZERO
	var rot: Vector3 = Vector3.ZERO
	var rot_vel: Vector3 = Vector3.ZERO
	var life: float = 0.0
	var max_life: float = 0.22
	var scale0: float = 0.45
	var grow: float = 1.2
	var col0: Color = Color(1.0, 0.9, 0.4, 1.0)
	var col1: Color = Color(0.95, 0.22, 0.04, 1.0)
	var drag: float = 2.2
	var buoy: float = 0.8
	var grav: float = 0.0


class RingData:
	var pos: Vector3 = Vector3(0.0, -9999.0, 0.0)
	var vel: Vector3 = Vector3.ZERO
	var basis: Basis = Basis.IDENTITY
	var life: float = 0.0
	var max_life: float = 0.24
	var scale0: float = 0.32
	var scale1: float = 1.35
	var col0: Color = Color(0.55, 0.92, 1.0, 0.95)
	var col1: Color = Color(0.12, 0.35, 1.0, 0.0)
	var is_dart: bool = false


class TrackData:
	var pos: Vector3 = Vector3(0.0, -9999.0, 0.0)
	var basis: Basis = Basis.IDENTITY
	var life: float = 0.0
	var max_life: float = 12.0
	var col: Color = Color.WHITE


var _tex_soft_cloud: ImageTexture
var _tex_granular_spray: ImageTexture
var _tex_streak_alpha: ImageTexture

var _mesh_flame_dart: Mesh
var _mesh_fire_poly: Mesh
var _mesh_smoke_poly: Mesh

var _particle_mm: MultiMeshInstance3D
var _particle_mat: ShaderMaterial
var _particles: Array[ParticleData] = []
var _particle_cursor: int = 0

var _clod_mm: MultiMeshInstance3D
var _clod_mat: ShaderMaterial
var _clods: Array[ClodData] = []
var _clod_cursor: int = 0

var _blade_mm: MultiMeshInstance3D
var _blade_mat: StandardMaterial3D
var _blades: Array[ClodData] = []
var _blade_cursor: int = 0

var _chunk_mm: MultiMeshInstance3D
var _chunk_mat: StandardMaterial3D
var _chunks: Array[ClodData] = []
var _chunk_cursor: int = 0

var _sphere_mm: MultiMeshInstance3D
var _sphere_mat: ShaderMaterial
var _spheres: Array[ClodData] = []
var _sphere_cursor: int = 0

var _streak_mm: MultiMeshInstance3D
var _streak_mat: StandardMaterial3D
var _streaks: Array[ClodData] = []
var _streak_cursor: int = 0

var _fire_mm: MultiMeshInstance3D
var _fire_mat: ShaderMaterial
var _fires: Array[FireData] = []
var _fire_cursor: int = 0

var _ring_mm: MultiMeshInstance3D
var _ring_mat: ShaderMaterial
var _rings: Array[RingData] = []
var _ring_cursor: int = 0

var _track_mm: MultiMeshInstance3D
var _track_mat: StandardMaterial3D
var _tracks: Array[TrackData] = []
var _track_cursor: int = 0
var _track_fade_accum: float = 0.0

var _active_tracks: int = 0
var _active_particles: int = 0
var _active_clods: int = 0
var _active_blades: int = 0
var _active_chunks: int = 0
var _active_spheres: int = 0
var _active_streaks: int = 0
var _active_fires: int = 0
var _active_rings: int = 0

var _last_wheel_track_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _last_wheel_track_valid: Array[bool] = [false, false, false, false, false, false]
var _wheel_mat_cache: Array[String] = ["snow", "snow", "snow", "snow", "snow", "snow"]
var _wheel_col_cache: Array[Color] = [Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE]
var _wheel_cache_valid: Array[bool] = [false, false, false, false, false, false]
var _wheel_cache_cursor: int = 0
var _ring_toggle: int = 0

var _rng := RandomNumberGenerator.new()


func setup() -> void:
	_rng.randomize()
	_tex_soft_cloud = _make_soft_puff_texture()
	_tex_granular_spray = _make_snow_clump_texture()
	_tex_streak_alpha = _make_streak_texture()

	_mesh_flame_dart = _make_flame_dart_mesh()
	_mesh_fire_poly = _make_lowpoly_fire_poly_mesh()
	_mesh_smoke_poly = _make_lowpoly_smoke_poly_mesh()

	_build_particle_pool()
	_build_clod_pool()
	_build_blade_pool()
	_build_chunk_pool()
	_build_sphere_pool()
	_build_streak_pool()
	_build_fire_pool()
	_build_ring_pool()
	_build_tire_tracks()


func _clear_active_particles() -> void:
	for i in _active_particles:
		_particles[i].life = 0.0
	for i in _active_clods:
		_clods[i].life = 0.0
	for i in _active_blades:
		_blades[i].life = 0.0
	for i in _active_chunks:
		_chunks[i].life = 0.0
	for i in _active_spheres:
		_spheres[i].life = 0.0
	for i in _active_streaks:
		_streaks[i].life = 0.0
	for i in _active_fires:
		_fires[i].life = 0.0
	for i in _active_rings:
		_rings[i].life = 0.0
	_active_particles = 0
	_active_clods = 0
	_active_blades = 0
	_active_chunks = 0
	_active_spheres = 0
	_active_streaks = 0
	_active_fires = 0
	_active_rings = 0
	if _particle_mm != null:
		_particle_mm.multimesh.visible_instance_count = 0
		_particle_mm.visible = false
	if _clod_mm != null:
		_clod_mm.multimesh.visible_instance_count = 0
		_clod_mm.visible = false
	if _blade_mm != null:
		_blade_mm.multimesh.visible_instance_count = 0
		_blade_mm.visible = false
	if _chunk_mm != null:
		_chunk_mm.multimesh.visible_instance_count = 0
		_chunk_mm.visible = false
	if _sphere_mm != null:
		_sphere_mm.multimesh.visible_instance_count = 0
		_sphere_mm.visible = false
	if _streak_mm != null:
		_streak_mm.multimesh.visible_instance_count = 0
		_streak_mm.visible = false
	if _fire_mm != null:
		_fire_mm.multimesh.visible_instance_count = 0
		_fire_mm.visible = false
	if _ring_mm != null:
		_ring_mm.multimesh.visible_instance_count = 0
		_ring_mm.visible = false


# ---------------------------------------------------------------------------
# Procedural Texture Generators (6 distinct terrain & booster fire textures)
# ---------------------------------------------------------------------------

func _make_soft_puff_texture() -> ImageTexture:
	# 2x2 Organic Windswept Powder & Dust Splatter Atlas (4 completely distinct ragged irregular spray shapes — ZERO round cartoon clouds!)
	var tile: int = 64
	var sz: int = tile * 2
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var seeds: Array[Vector3] = [
		Vector3(1.7, 2.3, 0.35),
		Vector3(5.4, 3.9, 1.85),
		Vector3(8.1, 6.2, 3.10),
		Vector3(12.3, 1.5, 4.75),
	]
	for q_idx in 4:
		var qx: int = (q_idx % 2) * tile
		var qy: int = (q_idx / 2) * tile
		var sd: Vector3 = seeds[q_idx]
		# Generate 18 scattered asymmetric granular sub-wisps per tile
		var wisps: Array[Vector4] = []
		var rng_t := RandomNumberGenerator.new()
		rng_t.seed = 4099 + q_idx * 917
		for _w in 18:
			var ang_w: float = rng_t.randf() * TAU
			var rad_w: float = pow(rng_t.randf(), 0.72) * 0.64
			var wx: float = cos(ang_w) * rad_w * rng_t.randf_range(0.75, 1.25)
			var wy: float = sin(ang_w) * rad_w * rng_t.randf_range(0.65, 1.15)
			var wr: float = rng_t.randf_range(0.10, 0.30) * (1.12 - rad_w * 0.65)
			var ww: float = rng_t.randf_range(0.45, 0.96)
			wisps.append(Vector4(wx, wy, wr, ww))
		for py_i in tile:
			var y: float = ((float(py_i) + 0.5) / float(tile)) * 2.0 - 1.0
			for px_i in tile:
				var x: float = ((float(px_i) + 0.5) / float(tile)) * 2.0 - 1.0
				var r_outer: float = sqrt(x * x + y * y)
				if r_outer >= 0.96:
					img.set_pixel(qx + px_i, qy + py_i, Color(1.0, 1.0, 1.0, 0.0))
					continue
				# High-frequency torn turbulence breaks up every circular silhouette
				var warp_x: float = x + 0.14 * sin(y * 7.5 + sd.x) + 0.08 * cos(x * 13.0 - y * 9.0 + sd.y)
				var warp_y: float = y + 0.14 * cos(x * 8.2 - sd.y) + 0.08 * sin(y * 12.5 + x * 7.0 + sd.z)
				var a_acc: float = 0.0
				for wp in wisps:
					var dx: float = warp_x - wp.x
					var dy: float = warp_y - wp.y
					var d: float = sqrt(dx * dx + dy * dy) / wp.z
					if d < 1.0:
						var fall: float = 1.0 - d * d
						a_acc = maxf(a_acc, fall * fall * wp.w)
				# Fine crisp crystalline grain speckle across the splatter
				var grain_a: float = 0.5 + 0.5 * sin(x * 23.0 + y * 19.0 + sd.x) * cos(x * 31.0 - y * 27.0 + sd.y)
				var grain_b: float = 0.5 + 0.5 * sin(x * 41.0 - y * 37.0 + sd.z)
				var speck: float = lerpf(0.48, 1.22, grain_a * 0.65 + grain_b * 0.35)
				var edge_fade: float = clampf(1.0 - pow(r_outer / 0.94, 2.2), 0.0, 1.0)
				var alpha: float = clampf(a_acc * speck * edge_fade, 0.0, 1.0)
				var shade: float = lerpf(0.90, 1.04, clampf(0.5 - y * 0.25 + grain_a * 0.22, 0.0, 1.0))
				img.set_pixel(qx + px_i, qy + py_i, Color(minf(1.0, shade), minf(1.0, shade), minf(1.0, shade), alpha))
	return ImageTexture.create_from_image(img)



func _make_snow_clump_texture() -> ImageTexture:
	# 2x2 Crisp Asymmetric Granular Splatter Atlas (4 distinct scattered grain clusters for snow/dirt/rock grit!)
	var tile: int = 64
	var sz: int = tile * 2
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for q_idx in 4:
		var qx: int = (q_idx % 2) * tile
		var qy: int = (q_idx / 2) * tile
		var rng_g := RandomNumberGenerator.new()
		rng_g.seed = 8123 + q_idx * 1337
		var grains: Array[Vector4] = []
		for _gi in 22:
			var ang: float = rng_g.randf() * TAU
			var rad: float = pow(rng_g.randf(), 0.65) * 0.78
			var gx: float = cos(ang) * rad
			var gy: float = sin(ang) * rad
			var gr: float = rng_g.randf_range(0.055, 0.175) * (1.15 - rad * 0.55)
			var gw: float = rng_g.randf_range(0.65, 1.00)
			grains.append(Vector4(gx, gy, gr, gw))
		for py_i in tile:
			var y: float = ((float(py_i) + 0.5) / float(tile)) * 2.0 - 1.0
			for px_i in tile:
				var x: float = ((float(px_i) + 0.5) / float(tile)) * 2.0 - 1.0
				var a_val: float = 0.0
				for gr in grains:
					var d: float = sqrt((x - gr.x) * (x - gr.x) + (y - gr.y) * (y - gr.y)) / gr.z
					if d < 1.0:
						var w: float = 1.0 - d * d
						a_val = maxf(a_val, clampf(w * 1.95, 0.0, 1.0) * gr.w)
				img.set_pixel(qx + px_i, qy + py_i, Color(1.0, 1.0, 1.0, a_val))
	return ImageTexture.create_from_image(img)


func _make_streak_texture() -> ImageTexture:
	# Aerodynamic spray-ribbon alpha texture (crisp leading droplet head tapering into fibrous spray tail)
	var sz: int = 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for py_i in sz:
		var v: float = (float(py_i) + 0.5) / float(sz) # 0=tip, 1=tail
		var width_env: float = sin(pow(v, 0.65) * PI)
		for px_i in sz:
			var u: float = absf(((float(px_i) + 0.5) / float(sz)) * 2.0 - 1.0)
			var w: float = clampf(1.0 - u / maxf(0.08, width_env), 0.0, 1.0)
			var fibers: float = 0.72 + 0.28 * sin(u * 18.0 + v * 9.0)
			var alpha: float = clampf(pow(w, 1.35) * (1.0 - v * 0.65) * fibers, 0.0, 1.0)
			img.set_pixel(px_i, py_i, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(img)



# ---------------------------------------------------------------------------
# Procedural 3D Meshes (Blades, Faceted Chunks, Stylized Spheres, Spray Ribbons, Torus Rings, Flame Darts)
# ---------------------------------------------------------------------------

func _make_blade_mesh() -> ArrayMesh:
	var verts := PackedVector3Array([
		Vector3(-0.048, -0.14, 0.0),
		Vector3( 0.048, -0.14, 0.0),
		Vector3( 0.026,  0.04, 0.018),
		Vector3(-0.048, -0.14, 0.0),
		Vector3( 0.026,  0.04, 0.018),
		Vector3(-0.032,  0.04, 0.018),
		Vector3(-0.032,  0.04, 0.018),
		Vector3( 0.026,  0.04, 0.018),
		Vector3( 0.000,  0.18, 0.048),
	])
	var norms := PackedVector3Array()
	for _i in verts.size():
		norms.append(Vector3.UP)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _make_chunk_mesh() -> ArrayMesh:
	var pts: Array[Vector3] = [
		Vector3( 0.00,  0.12,  0.02),
		Vector3( 0.12,  0.01,  0.03),
		Vector3(-0.02, -0.01,  0.13),
		Vector3(-0.11,  0.02, -0.02),
		Vector3( 0.02, -0.02, -0.12),
		Vector3(-0.01, -0.11,  0.01),
	]
	var tris: Array[int] = [
		0, 1, 2,  0, 2, 3,  0, 3, 4,  0, 4, 1,
		5, 2, 1,  5, 3, 2,  5, 4, 3,  5, 1, 4,
	]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for ti in range(0, tris.size(), 3):
		var a: Vector3 = pts[tris[ti]]
		var b: Vector3 = pts[tris[ti + 1]]
		var c: Vector3 = pts[tris[ti + 2]]
		var n: Vector3 = (c - a).cross(b - a).normalized()
		verts.append(a)
		verts.append(b)
		verts.append(c)
		norms.append(n)
		norms.append(n)
		norms.append(n)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _make_streak_mesh() -> ArrayMesh:
	# Crossed UV-mapped aerodynamic spray ribbon along +Z
	var verts := PackedVector3Array([
		# Horizontal ribbon
		Vector3(-0.08, 0.0,  0.34), Vector3( 0.08, 0.0,  0.34), Vector3( 0.08, 0.0, -0.44),
		Vector3(-0.08, 0.0,  0.34), Vector3( 0.08, 0.0, -0.44), Vector3(-0.08, 0.0, -0.44),
		# Vertical ribbon
		Vector3(0.0, -0.08,  0.34), Vector3(0.0,  0.08,  0.34), Vector3(0.0,  0.08, -0.44),
		Vector3(0.0, -0.08,  0.34), Vector3(0.0,  0.08, -0.44), Vector3(0.0, -0.08, -0.44),
	])
	var uvs := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
		Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
		Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
	])
	var norms := PackedVector3Array()
	for i in verts.size():
		norms.append(Vector3.UP if i < 6 else Vector3.RIGHT)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _make_lowpoly_fire_poly_mesh() -> ArrayMesh:
	# Ultra-low-poly 4-face asymmetric tetrahedron (giant razor-sharp flat triangles for tumbling fire chunks & sparks!)
	var pts: Array[Vector3] = [
		Vector3( 0.00,  0.24,  0.04),
		Vector3( 0.22, -0.11,  0.14),
		Vector3(-0.21, -0.10,  0.12),
		Vector3( 0.01, -0.12, -0.24),
	]
	var tris: Array[int] = [
		0, 1, 2,
		0, 2, 3,
		0, 3, 1,
		1, 3, 2,
	]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for ti in range(0, tris.size(), 3):
		var a: Vector3 = pts[tris[ti]]
		var b: Vector3 = pts[tris[ti + 1]]
		var c: Vector3 = pts[tris[ti + 2]]
		var center_h: Vector3 = (a + b + c) / 3.0
		var n: Vector3 = (c - a).cross(b - a)
		if n.dot(center_h) < 0.0:
			n = -n
			var nn := n.normalized()
			verts.append(a); verts.append(c); verts.append(b)
			norms.append(nn); norms.append(nn); norms.append(nn)
		else:
			var nn := n.normalized()
			verts.append(a); verts.append(b); verts.append(c)
			norms.append(nn); norms.append(nn); norms.append(nn)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _make_lowpoly_smoke_poly_mesh() -> ArrayMesh:
	# Chunky 8-face asymmetric low-poly crystal puff (bold flat facets that match the faceted alpine mountain!)
	var pts: Array[Vector3] = [
		Vector3( 0.02,  0.24,  0.03),
		Vector3( 0.23,  0.03,  0.04),
		Vector3(-0.02, -0.02,  0.23),
		Vector3(-0.22,  0.05, -0.04),
		Vector3( 0.04, -0.04, -0.22),
		Vector3(-0.03, -0.22,  0.01),
	]
	var tris: Array[int] = [
		0, 1, 2,  0, 2, 3,  0, 3, 4,  0, 4, 1,
		5, 2, 1,  5, 3, 2,  5, 4, 3,  5, 1, 4,
	]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for ti in range(0, tris.size(), 3):
		var a: Vector3 = pts[tris[ti]]
		var b: Vector3 = pts[tris[ti + 1]]
		var c: Vector3 = pts[tris[ti + 2]]
		var center_h: Vector3 = (a + b + c) / 3.0
		var n: Vector3 = (c - a).cross(b - a)
		if n.dot(center_h) < 0.0:
			n = -n
			var nn := n.normalized()
			verts.append(a); verts.append(c); verts.append(b)
			norms.append(nn); norms.append(nn); norms.append(nn)
		else:
			var nn := n.normalized()
			verts.append(a); verts.append(b); verts.append(c)
			norms.append(nn); norms.append(nn); norms.append(nn)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _make_flame_dart_mesh() -> ArrayMesh:
	# Ultra-crisp 3-sided (6-face) faceted low-poly chevron flame-dart aligned along +Z!
	var pts: Array[Vector3] = [
		Vector3( 0.00,  0.00,  0.50), # sharp rear jet tip
		Vector3( 0.00,  0.12,  0.06),
		Vector3( 0.11, -0.07,  0.06),
		Vector3(-0.11, -0.07,  0.06),
		Vector3( 0.00,  0.00, -0.26), # tapered leading tail
	]
	var tris: Array[int] = [
		0, 1, 2,  0, 2, 3,  0, 3, 1,
		4, 2, 1,  4, 3, 2,  4, 1, 3,
	]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for ti in range(0, tris.size(), 3):
		var a: Vector3 = pts[tris[ti]]
		var b: Vector3 = pts[tris[ti + 1]]
		var c: Vector3 = pts[tris[ti + 2]]
		var center_h: Vector3 = (a + b + c) / 3.0
		var n: Vector3 = (c - a).cross(b - a)
		if n.dot(center_h) < 0.0:
			n = -n
			var nn := n.normalized()
			verts.append(a); verts.append(c); verts.append(b)
			norms.append(nn); norms.append(nn); norms.append(nn)
		else:
			var nn := n.normalized()
			verts.append(a); verts.append(b); verts.append(c)
			norms.append(nn); norms.append(nn); norms.append(nn)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# ---------------------------------------------------------------------------
# MultiMesh Pool Builders
# ---------------------------------------------------------------------------

func _make_rotated_atlas_material(tex: Texture2D, atlas_grid: float = 2.0) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

uniform sampler2D u_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float u_atlas_grid = 2.0;
uniform float u_unshaded = 0.0;

varying vec4 v_col;
varying vec2 v_uv;

void vertex() {
	v_col = COLOR;
	float ang = INSTANCE_CUSTOM.x;
	float frame = floor(INSTANCE_CUSTOM.y + 0.5);
	float asp = clamp(INSTANCE_CUSTOM.z, 0.55, 1.65);
	float c = cos(ang);
	float s = sin(ang);
	vec2 p = vec2(VERTEX.x * asp, VERTEX.y);
	VERTEX.x = p.x * c - p.y * s;
	VERTEX.y = p.x * s + p.y * c;

	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0],
		INV_VIEW_MATRIX[1],
		INV_VIEW_MATRIX[2],
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0)
	);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	NORMAL = vec3(0.0, 0.72, 0.69);

	float g = max(1.0, u_atlas_grid);
	float f_idx = mod(frame, g * g);
	float fx = mod(f_idx, g);
	float fy = floor(f_idx / g);
	v_uv = (UV + vec2(fx, fy)) / g;
}

void fragment() {
	vec4 t = texture(u_tex, v_uv);
	ALBEDO = v_col.rgb * t.rgb;
	ALPHA = v_col.a * t.a;
	ROUGHNESS = 0.94;
	METALLIC = 0.0;
	BACKLIGHT = vec3(0.68, 0.74, 0.82);
	if (u_unshaded > 0.5) {
		EMISSION = ALBEDO * 0.75;
	}
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("u_tex", tex)
	mat.set_shader_parameter("u_atlas_grid", atlas_grid)
	mat.set_shader_parameter("u_unshaded", 0.0)
	return mat


func _build_particle_pool() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.42, 0.42)
	_particle_mat = _make_rotated_atlas_material(_tex_soft_cloud, 2.0)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = SPARK_COUNT
	mm.visible_instance_count = 0
	_particles.resize(SPARK_COUNT)
	for i in SPARK_COUNT:
		_particles[i] = ParticleData.new()

	_particle_mm = MultiMeshInstance3D.new()
	_particle_mm.top_level = true
	_particle_mm.multimesh = mm
	_particle_mm.material_override = _particle_mat
	_particle_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_particle_mm.extra_cull_margin = 500.0
	_particle_mm.visible = false
	add_child(_particle_mm)


func _build_clod_pool() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.40, 0.40)
	_clod_mat = _make_rotated_atlas_material(_tex_granular_spray, 2.0)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = CLOD_COUNT
	mm.visible_instance_count = 0
	_clods.resize(CLOD_COUNT)
	for i in CLOD_COUNT:
		_clods[i] = ClodData.new()

	_clod_mm = MultiMeshInstance3D.new()
	_clod_mm.top_level = true
	_clod_mm.multimesh = mm
	_clod_mm.material_override = _clod_mat
	_clod_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_clod_mm.extra_cull_margin = 500.0
	_clod_mm.visible = false
	add_child(_clod_mm)


func _build_blade_pool() -> void:
	_blade_mat = StandardMaterial3D.new()
	_blade_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	_blade_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_blade_mat.vertex_color_use_as_albedo = true
	_blade_mat.roughness = 0.84
	_blade_mat.metallic = 0.0
	_blade_mat.backlight_enabled = true
	_blade_mat.backlight = Color(0.58, 0.62, 0.68)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _make_blade_mesh()
	mm.instance_count = BLADE_COUNT
	mm.visible_instance_count = 0
	_blades.resize(BLADE_COUNT)
	for i in BLADE_COUNT:
		_blades[i] = ClodData.new()

	_blade_mm = MultiMeshInstance3D.new()
	_blade_mm.top_level = true
	_blade_mm.multimesh = mm
	_blade_mm.material_override = _blade_mat
	_blade_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_blade_mm.extra_cull_margin = 500.0
	_blade_mm.visible = false
	add_child(_blade_mm)


func _build_chunk_pool() -> void:
	_chunk_mat = StandardMaterial3D.new()
	_chunk_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	_chunk_mat.vertex_color_use_as_albedo = true
	_chunk_mat.roughness = 0.88
	_chunk_mat.metallic = 0.0
	_chunk_mat.backlight_enabled = true
	_chunk_mat.backlight = Color(0.60, 0.66, 0.74)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _make_chunk_mesh()
	mm.instance_count = CHUNK_COUNT
	mm.visible_instance_count = 0
	_chunks.resize(CHUNK_COUNT)
	for i in CHUNK_COUNT:
		_chunks[i] = ClodData.new()

	_chunk_mm = MultiMeshInstance3D.new()
	_chunk_mm.top_level = true
	_chunk_mm.multimesh = mm
	_chunk_mm.material_override = _chunk_mat
	_chunk_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chunk_mm.extra_cull_margin = 500.0
	_chunk_mm.visible = false
	add_child(_chunk_mm)


func _build_sphere_pool() -> void:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded, fog_disabled;

varying vec4 v_col;

void vertex() {
	v_col = COLOR;
}

void fragment() {
	vec3 cn = cross(dFdy(VERTEX), dFdx(VERTEX));
	vec3 fn = length(cn) > 1e-5 ? normalize(cn) : normalize(NORMAL);
	float ndl = dot(fn, normalize(vec3(0.42, 0.80, 0.42))) * 0.5 + 0.5;
	float band = floor(clamp(ndl, 0.0, 0.999) * 3.0) / 2.0;
	vec3 lit_c = mix(v_col.rgb, vec3(0.96, 0.97, 0.98), 0.30);
	vec3 shd_c = mix(v_col.rgb * 0.70, vec3(0.32, 0.42, 0.56), 0.36);
	vec3 col = mix(shd_c, v_col.rgb, smoothstep(0.0, 0.5, band));
	col = mix(col, lit_c, smoothstep(0.5, 1.0, band));
	ALBEDO = col;
	ALPHA = clamp(v_col.a * 0.40, 0.0, 0.48);
}
"""
	var smat := ShaderMaterial.new()
	smat.shader = sh
	_sphere_mat = smat

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _mesh_smoke_poly
	mm.instance_count = SPHERE_COUNT
	mm.visible_instance_count = 0
	_spheres.resize(SPHERE_COUNT)
	for i in SPHERE_COUNT:
		_spheres[i] = ClodData.new()

	_sphere_mm = MultiMeshInstance3D.new()
	_sphere_mm.top_level = true
	_sphere_mm.multimesh = mm
	_sphere_mm.material_override = _sphere_mat
	_sphere_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sphere_mm.extra_cull_margin = 500.0
	_sphere_mm.visible = false
	add_child(_sphere_mm)


func _build_streak_pool() -> void:
	_streak_mat = StandardMaterial3D.new()
	_streak_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_streak_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_streak_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_streak_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_streak_mat.vertex_color_use_as_albedo = true
	_streak_mat.albedo_texture = _tex_streak_alpha

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _make_streak_mesh()
	mm.instance_count = STREAK_COUNT
	mm.visible_instance_count = 0
	_streaks.resize(STREAK_COUNT)
	for i in STREAK_COUNT:
		_streaks[i] = ClodData.new()

	_streak_mm = MultiMeshInstance3D.new()
	_streak_mm.top_level = true
	_streak_mm.multimesh = mm
	_streak_mm.material_override = _streak_mat
	_streak_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_streak_mm.extra_cull_margin = 500.0
	_streak_mm.visible = false
	add_child(_streak_mm)


func _make_lowpoly_fire_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded, fog_disabled;

varying vec4 v_col;

void vertex() {
	v_col = COLOR;
}

void fragment() {
	vec3 cn = cross(dFdy(VERTEX), dFdx(VERTEX));
	vec3 fn = length(cn) > 1e-5 ? normalize(cn) : normalize(NORMAL);
	float ndl = dot(fn, normalize(vec3(0.42, 0.80, 0.42))) * 0.5 + 0.5;
	float band = floor(clamp(ndl, 0.0, 0.999) * 3.0) / 2.0;
	float fres = 1.0 - abs(dot(fn, normalize(-VERTEX)));
	vec3 lit_c = mix(v_col.rgb, vec3(1.00, 0.98, 0.86), 0.30);
	vec3 shd_c = mix(v_col.rgb * 0.76, vec3(0.72, 0.10, 0.08), 0.34);
	vec3 col = mix(shd_c, v_col.rgb, smoothstep(0.0, 0.5, band));
	col = mix(col, lit_c, smoothstep(0.5, 1.0, band));
	ALBEDO = clamp(col * 1.15, 0.0, 1.42);
	ALPHA = clamp(v_col.a * (0.34 + 0.32 * fres + 0.14 * band), 0.0, 0.68);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	return mat


func _build_fire_pool() -> void:
	_fire_mat = _make_lowpoly_fire_material()

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _mesh_fire_poly
	mm.instance_count = FIRE_COUNT
	mm.visible_instance_count = 0
	_fires.resize(FIRE_COUNT)
	for i in FIRE_COUNT:
		_fires[i] = FireData.new()

	_fire_mm = MultiMeshInstance3D.new()
	_fire_mm.top_level = true
	_fire_mm.multimesh = mm
	_fire_mm.material_override = _fire_mat
	_fire_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fire_mm.extra_cull_margin = 500.0
	_fire_mm.visible = false
	add_child(_fire_mm)


func _build_ring_pool() -> void:
	_ring_mat = _make_lowpoly_fire_material()

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _mesh_flame_dart
	mm.instance_count = RING_COUNT
	mm.visible_instance_count = 0
	_rings.resize(RING_COUNT)
	for i in RING_COUNT:
		_rings[i] = RingData.new()

	_ring_mm = MultiMeshInstance3D.new()
	_ring_mm.top_level = true
	_ring_mm.multimesh = mm
	_ring_mm.material_override = _ring_mat
	_ring_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_mm.extra_cull_margin = 500.0
	_ring_mm.visible = false
	add_child(_ring_mm)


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

	var hw: float = 0.42
	var hl: float = 0.56
	var verts := PackedVector3Array([
		Vector3(-hw, 0.0, -hl), Vector3(hw, 0.0, -hl), Vector3(hw, 0.0, hl),
		Vector3(-hw, 0.0, -hl), Vector3(hw, 0.0, hl), Vector3(-hw, 0.0, hl),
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
	mm.visible_instance_count = 0
	_tracks.resize(TRACK_COUNT)
	for i in TRACK_COUNT:
		_tracks[i] = TrackData.new()

	_track_mm = MultiMeshInstance3D.new()
	_track_mm.top_level = true
	_track_mm.multimesh = mm
	_track_mm.material_override = _track_mat
	_track_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_track_mm.extra_cull_margin = 500.0
	_track_mm.visible = false
	add_child(_track_mm)


func clear_tracks() -> void:
	_last_wheel_track_valid = [false, false, false, false, false, false]
	_wheel_cache_valid = [false, false, false, false, false, false]
	for i in _active_tracks:
		_tracks[i].life = 0.0
	_active_tracks = 0
	if _track_mm != null:
		_track_mm.multimesh.visible_instance_count = 0
		_track_mm.visible = false


func reset_wheel_track(wheel_idx: int) -> void:
	if wheel_idx >= 0 and wheel_idx < 6:
		_last_wheel_track_valid[wheel_idx] = false


func stamp_track_for_wheel(
	wheel_idx: int,
	hit_pt: Vector3,
	wn: Vector3,
	car_basis: Basis,
	speed_mps: float,
	world: MountainWorld,
	hint_mat: String = "",
	hint_col: Color = Color(0.78, 0.84, 0.91)
) -> void:
	if wheel_idx < 0 or wheel_idx >= 6:
		return
	var use_mat: String = _wheel_mat_cache[wheel_idx] if _wheel_cache_valid[wheel_idx] else hint_mat
	var use_col: Color = _wheel_col_cache[wheel_idx] if _wheel_cache_valid[wheel_idx] else hint_col
	if not _last_wheel_track_valid[wheel_idx]:
		if speed_mps > 0.35:
			_last_wheel_track_pos[wheel_idx] = hit_pt
			_last_wheel_track_valid[wheel_idx] = true
			_stamp_tire_track(hit_pt, wn, -car_basis.z, car_basis, world, use_mat, use_col)
	elif hit_pt.distance_squared_to(_last_wheel_track_pos[wheel_idx]) >= 0.44:
		var travel_dir: Vector3 = hit_pt - _last_wheel_track_pos[wheel_idx]
		_last_wheel_track_pos[wheel_idx] = hit_pt
		_stamp_tire_track(hit_pt, wn, travel_dir, car_basis, world, use_mat, use_col)


# ---------------------------------------------------------------------------
# Spawners (Compact Active-Slot Allocation)
# ---------------------------------------------------------------------------

func _spawn_particle(
	p_pos: Vector3,
	p_vel: Vector3,
	p_life: float,
	p_scale: float,
	p_col: Color,
	p_is_smoke: bool = false,
	p_is_spray: bool = false,
	p_drag: float = 2.6,
	p_buoy: float = 1.4,
	p_grow: float = 1.45
) -> void:
	var idx: int
	if _active_particles < SPARK_COUNT:
		idx = _active_particles
		_active_particles += 1
	else:
		idx = _particle_cursor % SPARK_COUNT
		_particle_cursor += 1
	var pt: ParticleData = _particles[idx]
	pt.pos = p_pos
	pt.vel = p_vel
	pt.life = p_life
	pt.max_life = maxf(0.05, p_life)
	pt.scale0 = p_scale
	pt.col = p_col
	pt.is_smoke = p_is_smoke
	pt.is_spray = p_is_spray
	pt.drag = p_drag
	pt.buoy = p_buoy
	pt.grow = p_grow
	pt.rot_2d = _rng.randf() * TAU
	pt.rot_2d_vel = _rng.randf_range(-2.2, 2.2)
	pt.variant = _rng.randi_range(0, 3)
	pt.aspect = _rng.randf_range(0.76, 1.38)


func _spawn_clod(p_pos: Vector3, p_vel: Vector3, p_life: float, p_scale: float, p_col: Color, p_grav: float = 15.5, p_drag: float = 1.6) -> void:
	var idx: int
	if _active_clods < CLOD_COUNT:
		idx = _active_clods
		_active_clods += 1
	else:
		idx = _clod_cursor % CLOD_COUNT
		_clod_cursor += 1
	var cd: ClodData = _clods[idx]
	cd.pos = p_pos
	cd.vel = p_vel
	cd.life = p_life
	cd.max_life = maxf(0.06, p_life)
	cd.scale0 = p_scale
	cd.col = p_col
	cd.grav = p_grav
	cd.drag = p_drag
	cd.rot_2d = _rng.randf() * TAU
	cd.rot_2d_vel = _rng.randf_range(-5.5, 5.5)
	cd.variant = _rng.randi_range(0, 3)
	cd.aspect = _rng.randf_range(0.78, 1.32)


func _spawn_blade(p_pos: Vector3, p_vel: Vector3, p_life: float, p_scale: float, p_col: Color, p_grav: float = 16.5) -> void:
	var idx: int
	if _active_blades < BLADE_COUNT:
		idx = _active_blades
		_active_blades += 1
	else:
		idx = _blade_cursor % BLADE_COUNT
		_blade_cursor += 1
	var bd: ClodData = _blades[idx]
	bd.pos = p_pos
	bd.vel = p_vel
	bd.rot = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf() * TAU)
	bd.rot_vel = Vector3(_rng.randf_range(-14.0, 14.0), _rng.randf_range(-14.0, 14.0), _rng.randf_range(-14.0, 14.0))
	bd.life = p_life
	bd.max_life = maxf(0.06, p_life)
	bd.scale0 = p_scale
	bd.col = p_col
	bd.grav = p_grav
	bd.drag = 1.4


func _spawn_chunk(p_pos: Vector3, p_vel: Vector3, p_life: float, p_scale: float, p_col: Color, p_grav: float = 19.0, p_drag: float = 1.0) -> void:
	var idx: int
	if _active_chunks < CHUNK_COUNT:
		idx = _active_chunks
		_active_chunks += 1
	else:
		idx = _chunk_cursor % CHUNK_COUNT
		_chunk_cursor += 1
	var kd: ClodData = _chunks[idx]
	kd.pos = p_pos
	kd.vel = p_vel
	kd.rot = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf() * TAU)
	kd.rot_vel = Vector3(_rng.randf_range(-11.0, 11.0), _rng.randf_range(-11.0, 11.0), _rng.randf_range(-11.0, 11.0))
	kd.life = p_life
	kd.max_life = maxf(0.06, p_life)
	kd.scale0 = p_scale
	kd.col = p_col
	kd.grav = p_grav
	kd.drag = p_drag


func _spawn_sphere(p_pos: Vector3, p_vel: Vector3, p_life: float, p_scale: float, p_col: Color, p_grav: float = 12.0, p_drag: float = 2.2) -> void:
	var idx: int
	if _active_spheres < SPHERE_COUNT:
		idx = _active_spheres
		_active_spheres += 1
	else:
		idx = _sphere_cursor % SPHERE_COUNT
		_sphere_cursor += 1
	var qd: ClodData = _spheres[idx]
	qd.pos = p_pos
	qd.vel = p_vel
	qd.life = p_life
	qd.max_life = maxf(0.06, p_life)
	qd.scale0 = p_scale
	qd.col = p_col
	qd.grav = p_grav
	qd.drag = p_drag


func _spawn_streak(p_pos: Vector3, p_vel: Vector3, p_life: float, p_scale: float, p_col: Color, p_grav: float = 14.0, p_drag: float = 1.8) -> void:
	var idx: int
	if _active_streaks < STREAK_COUNT:
		idx = _active_streaks
		_active_streaks += 1
	else:
		idx = _streak_cursor % STREAK_COUNT
		_streak_cursor += 1
	var sd: ClodData = _streaks[idx]
	sd.pos = p_pos
	sd.vel = p_vel
	sd.life = p_life
	sd.max_life = maxf(0.06, p_life)
	sd.scale0 = p_scale
	sd.col = p_col
	sd.grav = p_grav
	sd.drag = p_drag


func _spawn_fire(
	p_pos: Vector3,
	p_vel: Vector3,
	p_life: float,
	p_scale: float,
	p_grow: float,
	p_col0: Color,
	p_col1: Color,
	p_drag: float = 2.2,
	p_buoy: float = 0.8,
	p_grav: float = 0.0
) -> void:
	var idx: int
	if _active_fires < FIRE_COUNT:
		idx = _active_fires
		_active_fires += 1
	else:
		idx = _fire_cursor % FIRE_COUNT
		_fire_cursor += 1
	var fd: FireData = _fires[idx]
	fd.pos = p_pos
	fd.vel = p_vel
	fd.rot = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf() * TAU)
	fd.rot_vel = Vector3(_rng.randf_range(-12.0, 12.0), _rng.randf_range(-12.0, 12.0), _rng.randf_range(-12.0, 12.0))
	fd.life = p_life
	fd.max_life = maxf(0.04, p_life)
	fd.scale0 = p_scale
	fd.grow = p_grow
	fd.col0 = p_col0
	fd.col1 = p_col1
	fd.drag = p_drag
	fd.buoy = p_buoy
	fd.grav = p_grav


func _spawn_ring(
	p_pos: Vector3,
	p_vel: Vector3,
	p_basis: Basis,
	p_life: float,
	p_sc0: float,
	p_sc1: float,
	p_col0: Color,
	p_col1: Color,
	p_is_dart: bool = false
) -> void:
	var idx: int
	if _active_rings < RING_COUNT:
		idx = _active_rings
		_active_rings += 1
	else:
		idx = _ring_cursor % RING_COUNT
		_ring_cursor += 1
	var rd: RingData = _rings[idx]
	rd.pos = p_pos
	rd.vel = p_vel
	rd.basis = p_basis
	rd.life = p_life
	rd.max_life = maxf(0.05, p_life)
	rd.scale0 = p_sc0
	rd.scale1 = p_sc1
	rd.col0 = p_col0
	rd.col1 = p_col1
	rd.is_dart = p_is_dart


func _surface_snow_color(ground_col: Color, alpha: float = 1.0) -> Color:
	# Match exact snow shader shade directly (subtle brightening for backlit airborne powder, zero off-white mismatch!)
	var r: float = clampf(ground_col.r * 1.08 + 0.04, 0.64, 0.96)
	var g: float = clampf(ground_col.g * 1.08 + 0.04, 0.72, 0.98)
	var b: float = clampf(ground_col.b * 1.06 + 0.04, 0.80, 1.00)
	return Color(r, g, b, alpha)


# ---------------------------------------------------------------------------
# Spikes, Cold-Gas, Diesel Exhaust & Stylized Low-Poly Booster Fire
# ---------------------------------------------------------------------------

func emit_spike_impact(pos: Vector3, car_basis: Basis, surface_mat: String, spike_offsets: Array[Vector3], ground_col: Color = Color(0.80, 0.85, 0.90)) -> void:
	var col := _surface_snow_color(ground_col, 0.55) if surface_mat == "snow" else Color(ground_col.r, ground_col.g, ground_col.b, 0.55)
	var chip_c := _surface_snow_color(ground_col, 1.0) if surface_mat == "snow" else Color(clampf(ground_col.r * 1.08, 0.0, 1.0), clampf(ground_col.g * 1.08, 0.0, 1.0), clampf(ground_col.b * 1.08, 0.0, 1.0), 1.0)
	for sp_off in spike_offsets:
		var gp: Vector3 = pos + car_basis * Vector3(sp_off.x, 0.06, sp_off.z)
		for _k in 4:
			var ang: float = _rng.randf() * TAU
			var pv := Vector3(cos(ang) * _rng.randf_range(1.2, 2.6), _rng.randf_range(0.8, 2.0), sin(ang) * _rng.randf_range(1.2, 2.6))
			_spawn_chunk(gp, pv * 1.15, _rng.randf_range(0.24, 0.42), _rng.randf_range(0.55, 1.05), chip_c, 18.0, 1.0)
			if _k < 2 and surface_mat != "rock":
				_spawn_particle(gp, pv * 0.8, _rng.randf_range(0.26, 0.44), _rng.randf_range(0.65, 1.10), col, true, false, 3.8, -0.3)


func emit_spike_release_steam(pos: Vector3, car_basis: Basis, spike_offsets: Array[Vector3]) -> void:
	var col := Color(0.84, 0.90, 0.96, 0.42)
	for sp_off in spike_offsets:
		var gp: Vector3 = pos + car_basis * Vector3(sp_off.x, 0.35, sp_off.z)
		for _k in 4:
			var ang: float = _rng.randf() * TAU
			var pv := Vector3(cos(ang) * _rng.randf_range(1.2, 2.8), _rng.randf_range(0.6, 2.0), sin(ang) * _rng.randf_range(1.2, 2.8))
			_spawn_particle(gp, pv, _rng.randf_range(0.35, 0.55), _rng.randf_range(0.90, 1.45), col, true)


func emit_cold_gas_smoke(
	pos: Vector3,
	vel: Vector3,
	car_basis: Basis,
	is_burst: bool = false,
	nozzle_l: Vector3 = Vector3(-0.50, 1.12, 2.98),
	nozzle_r: Vector3 = Vector3(0.50, 1.12, 2.98),
	is_expedition: bool = false
) -> void:
	var count: int = (18 if is_expedition else 12) if is_burst else (5 if is_expedition else 3)
	for i in count:
		var wp: Vector3
		var out_v: Vector3
		if is_expedition:
			var side_x: float = -1.0 if ((i + _particle_cursor) % 2 == 0) else 1.0
			var nz: Vector3 = nozzle_l if side_x < 0.0 else nozzle_r
			var local_p: Vector3 = nz + Vector3(_rng.randf_range(-0.18, 0.18), _rng.randf_range(-0.14, 0.14), 0.24)
			wp = pos + car_basis * local_p
			out_v = car_basis * Vector3(side_x * _rng.randf_range(0.35, 1.65), _rng.randf_range(-1.8, -0.4), _rng.randf_range(4.2, 8.8))
		else:
			var nz: Vector3 = nozzle_l if ((i + _particle_cursor) % 2 == 0) else nozzle_r
			var jitter := Vector3(_rng.randf_range(-0.18, 0.18), _rng.randf_range(-0.14, 0.14), _rng.randf_range(-0.10, 0.12))
			wp = pos + car_basis * (nz + jitter)
			out_v = car_basis * Vector3(_rng.randf_range(-1.4, 1.4), _rng.randf_range(-3.6, -1.6), _rng.randf_range(2.6, 5.4))
		var alpha_s: float = _rng.randf_range(0.48, 0.72) if is_burst else _rng.randf_range(0.34, 0.56)
		var col := Color(0.86, 0.92, 0.98, alpha_s)
		var life_s: float = _rng.randf_range(0.45, 0.85) if is_burst else _rng.randf_range(0.35, 0.65)
		var sc0: float = _rng.randf_range(1.15, 1.90) if is_burst else _rng.randf_range(0.85, 1.45)
		_spawn_particle(wp, vel * 0.22 + out_v, life_s, sc0, col, true)


func emit_rear_boost_spark(
	pos: Vector3,
	vel: Vector3,
	car_basis: Basis,
	overdrive: bool = false,
	nozzle_l: Vector3 = Vector3(-0.50, 1.12, 2.98),
	nozzle_r: Vector3 = Vector3(0.50, 1.12, 2.98)
) -> void:
	# Naturally spreading, varied, airy translucent low-poly booster trail matching the expanding plume:
	_ring_toggle += 1
	var od_m: float = 1.22 if overdrive else 1.0
	for nz in [nozzle_l, nozzle_r]:
		var wp: Vector3 = pos + car_basis * (nz + Vector3(_rng.randf_range(-0.10, 0.10), _rng.randf_range(-0.08, 0.08), _rng.randf_range(0.10, 0.24)))
		# 1) Airy translucent tumbling low-poly flame tetrahedron fanning out naturally along +Z
		var v_fl: Vector3 = car_basis * Vector3(
			_rng.randf_range(-0.95, 0.95),
			_rng.randf_range(-0.55, 0.65),
			_rng.randf_range(8.5, 15.5) * od_m
		)
		var c_hot := Color(1.00, 0.92, 0.56, _rng.randf_range(0.56, 0.72)) if not overdrive else Color(0.76, 0.98, 1.00, _rng.randf_range(0.58, 0.74))
		var c_cool := Color(0.96, 0.24, 0.04, 0.0)
		_spawn_fire(wp, vel * 0.34 + v_fl, _rng.randf_range(0.16, 0.28), _rng.randf_range(0.56, 0.96), _rng.randf_range(0.28, 0.52), c_hot, c_cool, 2.6, 0.45, 0.0)
		# 2) Varied 3-sided translucent chevron flame-dart streaming out in a soft expanding cone
		var v_dt: Vector3 = car_basis * Vector3(
			_rng.randf_range(-0.78, 0.78),
			_rng.randf_range(-0.46, 0.52),
			_rng.randf_range(11.0, 18.5) * od_m
		)
		_spawn_ring(
			wp + car_basis * Vector3(_rng.randf_range(-0.06, 0.06), _rng.randf_range(-0.05, 0.05), _rng.randf_range(0.08, 0.22)),
			vel * 0.34 + v_dt,
			car_basis,
			_rng.randf_range(0.13, 0.24),
			_rng.randf_range(0.56, 0.92),
			0.05,
			Color(1.00, 0.78, 0.16, _rng.randf_range(0.54, 0.70)) if not overdrive else Color(0.80, 0.98, 1.00, _rng.randf_range(0.56, 0.72)),
			Color(0.84, 0.14, 0.06, 0.0),
			true
		)
		# 3) Crisp glowing ember spark scattering naturally from the outer shear edge
		var v_em: Vector3 = car_basis * Vector3(
			_rng.randf_range(-2.15, 2.15),
			_rng.randf_range(-0.55, 1.25),
			_rng.randf_range(9.5, 17.5)
		)
		_spawn_fire(wp, vel * 0.26 + v_em, _rng.randf_range(0.22, 0.42), _rng.randf_range(0.20, 0.38), 0.0, Color(1.00, 0.88, 0.28, 0.82), Color(0.94, 0.24, 0.04, 0.0), 1.0, 0.0, 13.5)
		# 4) Soft translucent low-poly vapor crystals blooming naturally behind the tail
		if _ring_toggle % 2 == 0:
			var v_sm: Vector3 = car_basis * Vector3(
				_rng.randf_range(-1.15, 1.15),
				_rng.randf_range(-0.15, 0.72),
				_rng.randf_range(4.8, 8.8)
			)
			var g_sh: float = _rng.randf_range(0.68, 0.84)
			_spawn_sphere(
				wp + car_basis * Vector3(_rng.randf_range(-0.14, 0.14), _rng.randf_range(-0.08, 0.10), _rng.randf_range(0.65, 0.95)),
				vel * 0.26 + v_sm,
				_rng.randf_range(0.36, 0.62),
				_rng.randf_range(0.88, 1.48),
				Color(g_sh * 0.95, g_sh * 0.98, minf(1.0, g_sh * 1.04), 0.54),
				-0.85,
				2.2
			)


func emit_diesel_exhaust(
	pos: Vector3,
	vel: Vector3,
	car_basis: Basis,
	load_amt: float,
	is_burst: bool = false,
	nozzle_l: Vector3 = Vector3(-0.52, 1.30, 2.94),
	nozzle_r: Vector3 = Vector3(0.52, 1.30, 2.94),
	is_expedition: bool = true
) -> void:
	var ld: float = clampf(load_amt, 0.0, 1.0)
	var count: int = (5 if is_burst else (2 if ld > 0.50 else 1))
	for i in count:
		var side_x: float = -1.0 if ((i + _particle_cursor) % 2 == 0) else 1.0
		var nz: Vector3 = nozzle_l if side_x < 0.0 else nozzle_r
		var local_p: Vector3
		var out_v: Vector3
		if is_expedition:
			local_p = nz + Vector3(_rng.randf_range(-0.07, 0.07), _rng.randf_range(-0.04, 0.04), 0.14)
			var push_back: float = lerpf(1.4, 4.4, ld) + (2.4 if is_burst else 0.0)
			out_v = car_basis * Vector3(side_x * _rng.randf_range(0.10, 0.48), _rng.randf_range(0.08, 0.45), push_back)
		else:
			local_p = nz + Vector3(_rng.randf_range(-0.06, 0.06), 0.02, 0.12)
			out_v = car_basis * Vector3(_rng.randf_range(-0.28, 0.28), _rng.randf_range(0.10, 0.45), lerpf(1.2, 3.8, ld))
		var wp: Vector3 = pos + car_basis * local_p
		var soot: float = clampf(ld * 0.75 + (0.35 if is_burst else 0.0), 0.0, 1.0)
		var g_val: float = lerpf(0.54, 0.16, soot) + _rng.randf_range(-0.04, 0.04)
		var alpha: float = lerpf(0.14, 0.44, soot) + (0.12 if is_burst else 0.0)
		var col := Color(g_val, g_val * 0.98, g_val * 0.96, clampf(alpha, 0.12, 0.56))
		var life_s: float = _rng.randf_range(0.65, 1.15) if is_burst else _rng.randf_range(0.45, 0.85)
		var sc0: float = _rng.randf_range(0.90, 1.45) if is_burst else lerpf(0.50, 1.05, soot) * _rng.randf_range(0.85, 1.15)
		_spawn_particle(wp, vel * 0.28 + out_v, life_s, sc0, col, true, false, 2.5, 0.85)


# ---------------------------------------------------------------------------
# Unified Final Terrain Particle System (All 6 Wheels, Exact Shader Albedo)
# ---------------------------------------------------------------------------

func emit_tire_roost(
	pos: Vector3,
	vel: Vector3,
	car_basis: Basis,
	surface_mat: String,
	wheel_offsets: Array[Vector3],
	intensity: float = 0.6,
	slip_amount: float = 0.0,
	ground_col: Color = Color(0.78, 0.84, 0.91),
	world: MountainWorld = null,
	terrain_norm: Vector3 = Vector3.UP
) -> void:
	var pw: float = clampf(intensity, 0.35, 1.50)
	var slip_w: float = clampf(slip_amount, 0.0, 1.0)
	var w_n: int = wheel_offsets.size()

	# Emit from ALL wheels ALL the time, refreshing per-wheel terrain FBM cache round-robin (max 2 wheels/emit -> 3x fewer FBM calls!)
	var refresh_a: int = _wheel_cache_cursor % maxi(1, w_n)
	var refresh_b: int = (_wheel_cache_cursor + 1) % maxi(1, w_n)
	_wheel_cache_cursor += 2
	for wi in w_n:
		var is_front: bool = (wi < 2)
		var side_s: float = -1.0 if (wi % 2 == 0) else 1.0
		var lat_jit: float = _rng.randf_range(-0.46, 0.46) + side_s * _rng.randf_range(-0.04, 0.18)
		var fwd_jit: float = _rng.randf_range(-0.22, 0.30) + (0.36 if not is_front else 0.24)
		var local_p: Vector3 = wheel_offsets[wi] + Vector3(lat_jit, _rng.randf_range(0.06, 0.16), fwd_jit)
		var wp: Vector3 = pos + car_basis * local_p

		var w_mat: String = surface_mat
		var w_col: Color = ground_col
		if world != null and surface_mat != "water" and wi < 6:
			if (not _wheel_cache_valid[wi]) or wi == refresh_a or wi == refresh_b:
				var wx: float = wp.x + world.origin_x
				var wy: float = wp.y + world.origin_y
				var wz: float = wp.z + world.origin_z
				_wheel_mat_cache[wi] = world.get_surface_material_at(wx, wy, wz, terrain_norm)
				_wheel_col_cache[wi] = world.get_terrain_albedo_at(wx, wy, wz, terrain_norm, _wheel_mat_cache[wi])
				_wheel_cache_valid[wi] = true
			w_mat = _wheel_mat_cache[wi]
			w_col = _wheel_col_cache[wi]

		var w_pw: float = pw * (lerpf(0.78, 1.0, slip_w) if is_front else 1.0)
		_emit_set1_billowed_cloud(wp, vel, car_basis, w_mat, side_s, is_front, w_pw, slip_w, w_col)


func _emit_set1_billowed_cloud(
	wp: Vector3, vel: Vector3, car_basis: Basis, surface_mat: String,
	side_s: float, is_front: bool, pw: float, slip_w: float, ground_col: Color
) -> void:
	# SET 1 (Default Unified Natural Look):
	# - Snow: Organic multi-variant splattered powder & granular spray across ALL wheels (NO 3D stones, NO round clouds!)
	# - Stage 1 Grass: Cinema earth/loam + sparse (75% less) exact-color scattered leaves across ALL wheels
	# - Stage 1-4 Stone/Rock & Dirt: Subtle color-matched dust & fine grit across ALL wheels with outward splatter
	var front_p: float = 0.72 if is_front else 1.0
	match surface_mat:
		"snow":
			var snow_spray: Color = _surface_snow_color(ground_col, _rng.randf_range(0.34, 0.50))
			var snow_grit: Color = _surface_snow_color(ground_col, _rng.randf_range(0.74, 0.92))
			if _rng.randf() < (0.88 * front_p):
				var v_w: Vector3 = car_basis * Vector3(
					side_s * _rng.randf_range(0.55, 2.55) + _rng.randf_range(-0.95, 0.95),
					_rng.randf_range(0.32, 1.35) * pw,
					_rng.randf_range(0.85, 2.75) * pw
				)
				_spawn_particle(wp + Vector3(0.0, 0.08, 0.0), vel * 0.38 + v_w, _rng.randf_range(0.55, 1.05), _rng.randf_range(1.15, 2.15) * pw, snow_spray, true, false, 2.5, -0.35, 1.55)
			if _rng.randf() < (0.78 * front_p):
				var v_cl: Vector3 = car_basis * Vector3(
					side_s * _rng.randf_range(0.50, 2.30) + _rng.randf_range(-0.85, 0.85),
					_rng.randf_range(0.75, 2.05) * pw,
					_rng.randf_range(1.30, 3.30) * pw
				)
				_spawn_clod(wp, vel * 0.30 + v_cl, _rng.randf_range(0.28, 0.52), _rng.randf_range(0.85, 1.65) * pw, snow_grit, 14.5, 2.0)
		"ice":
			var ic_c := Color(clampf(ground_col.r * 1.12, 0.62, 0.88), clampf(ground_col.g * 1.12, 0.78, 0.96), clampf(ground_col.b * 1.08, 0.88, 1.0), 0.34)
			if _rng.randf() < (0.75 * front_p):
				var v_i: Vector3 = car_basis * Vector3(side_s * _rng.randf_range(0.6, 2.1) + _rng.randf_range(-0.6, 0.6), _rng.randf_range(0.35, 1.05) * pw, _rng.randf_range(1.3, 2.8) * pw)
				_spawn_particle(wp, vel * 0.40 + v_i, _rng.randf_range(0.38, 0.68), _rng.randf_range(0.95, 1.65), ic_c, true, false, 3.0, -0.35, 1.45)
				_spawn_clod(wp, vel * 0.28 + v_i * 1.25, 0.26, _rng.randf_range(0.65, 1.10), Color(0.88, 0.96, 1.0, 0.88), 17.5, 1.5)
		"grass":
			# Stage 1 Set 5 style: exact meadow-matched sparse leaves (75% fewer!) + wide outward scatter + subtle soil mist
			if _rng.randf() < (0.24 * front_p):
				var v_sh: float = _rng.randf_range(0.92, 1.18)
				var gr_c := Color(
					clampf(ground_col.r * v_sh, 0.03, 0.45),
					clampf(ground_col.g * v_sh, 0.07, 0.55),
					clampf(ground_col.b * v_sh, 0.03, 0.32),
					1.0
				)
				var v_lf: Vector3 = car_basis * Vector3(
					side_s * _rng.randf_range(0.65, 2.35) + _rng.randf_range(-0.95, 0.95),
					_rng.randf_range(0.85, 2.15) * pw,
					_rng.randf_range(1.0, 2.65) * pw
				)
				_spawn_blade(wp, vel * 0.28 + v_lf, _rng.randf_range(0.34, 0.56), _rng.randf_range(0.68, 1.12), gr_c, 16.5)
			if _rng.randf() < (0.48 * front_p):
				var turf_m := Color(
					clampf(ground_col.r * 1.15 + 0.06, 0.08, 0.42),
					clampf(ground_col.g * 1.05 + 0.04, 0.08, 0.38),
					clampf(ground_col.b * 0.95 + 0.03, 0.05, 0.28),
					0.24
				)
				var v_tm: Vector3 = car_basis * Vector3(side_s * _rng.randf_range(0.55, 1.95) + _rng.randf_range(-0.65, 0.65), _rng.randf_range(0.28, 0.85) * pw, _rng.randf_range(0.9, 2.0) * pw)
				_spawn_particle(wp + Vector3(0.0, 0.08, 0.0), vel * 0.36 + v_tm, _rng.randf_range(0.52, 0.88), _rng.randf_range(1.05, 1.70) * pw, turf_m, true, false, 2.6, 0.45, 1.65)
			if _rng.randf() < (0.34 * front_p):
				var soil_c := Color(clampf(ground_col.r * 0.95 + 0.07, 0.10, 0.32), clampf(ground_col.g * 0.78 + 0.04, 0.08, 0.26), clampf(ground_col.b * 0.68 + 0.03, 0.05, 0.20), 0.86)
				_spawn_clod(wp, vel * 0.28 + car_basis * Vector3(side_s * _rng.randf_range(0.5, 1.8) + _rng.randf_range(-0.6, 0.6), _rng.randf_range(0.8, 1.75) * pw, _rng.randf_range(1.2, 2.4) * pw), 0.30, _rng.randf_range(0.65, 1.10), soil_c, 18.5, 1.6)
		"dirt":
			# ZERO leaves on dirt/trails/clearings — pure ground-matched earth dust + fine soil splatter on ALL wheels
			var du_c := Color(clampf(ground_col.r * 1.22 + 0.04, 0.16, 0.60), clampf(ground_col.g * 1.18 + 0.03, 0.12, 0.52), clampf(ground_col.b * 1.12 + 0.02, 0.09, 0.42), 0.34)
			if _rng.randf() < (0.76 * front_p):
				var v_d: Vector3 = car_basis * Vector3(side_s * _rng.randf_range(0.55, 2.15) + _rng.randf_range(-0.75, 0.75), _rng.randf_range(0.38, 1.25) * pw, _rng.randf_range(1.0, 2.45) * pw)
				_spawn_particle(wp + Vector3(0.0, 0.10, 0.0), vel * 0.36 + v_d, _rng.randf_range(0.65, 1.10), _rng.randf_range(1.15, 1.95) * pw, du_c, true, false, 2.3, 0.70, 1.85)
			if _rng.randf() < (0.58 * front_p):
				var cl_c := Color(clampf(ground_col.r * 0.92, 0.08, 0.45), clampf(ground_col.g * 0.88, 0.06, 0.38), clampf(ground_col.b * 0.82, 0.05, 0.32), 0.88)
				_spawn_clod(wp, vel * 0.30 + car_basis * Vector3(side_s * _rng.randf_range(0.5, 1.9) + _rng.randf_range(-0.7, 0.7), _rng.randf_range(0.85, 1.85) * pw, _rng.randf_range(1.4, 2.8) * pw), 0.32, _rng.randf_range(0.70, 1.15), cl_c, 18.5, 1.5)
		"water":
			var v_wt: Vector3 = car_basis * Vector3(side_s * _rng.randf_range(1.0, 2.6) + _rng.randf_range(-0.6, 0.6), _rng.randf_range(1.1, 2.2) * pw, _rng.randf_range(1.2, 2.5) * pw)
			_spawn_particle(wp, vel * 0.36 + v_wt, 0.52, _rng.randf_range(1.3, 2.0), Color(0.84, 0.94, 1.0, 0.48), true, false, 2.6, -0.5, 1.7)
		_:
			# Unified Stage I / II / III / IV Stone/Rock: subtle exact rock-color dust + fine splattered stone grit on ALL wheels
			var rk_dust := Color(clampf(ground_col.r * 1.18 + 0.03, 0.10, 0.64), clampf(ground_col.g * 1.18 + 0.03, 0.10, 0.64), clampf(ground_col.b * 1.20 + 0.03, 0.11, 0.68), 0.28)
			var rk_grit := Color(clampf(ground_col.r * 1.04, 0.07, 0.62), clampf(ground_col.g * 1.04, 0.07, 0.62), clampf(ground_col.b * 1.06, 0.08, 0.66), 0.90)
			if _rng.randf() < ((0.56 + slip_w * 0.28) * front_p):
				var v_rk: Vector3 = car_basis * Vector3(side_s * _rng.randf_range(0.55, 2.05) + _rng.randf_range(-0.75, 0.75), _rng.randf_range(0.32, 1.05) * pw, _rng.randf_range(1.0, 2.4) * pw)
				_spawn_particle(wp + Vector3(0.0, 0.08, 0.0), vel * 0.35 + v_rk, _rng.randf_range(0.42, 0.72), _rng.randf_range(0.95, 1.55) * pw, rk_dust, true, false, 2.9, 0.40, 1.55)
			if _rng.randf() < ((0.46 + slip_w * 0.24) * front_p):
				var v_gr: Vector3 = car_basis * Vector3(side_s * _rng.randf_range(0.50, 1.95) + _rng.randf_range(-0.70, 0.70), _rng.randf_range(0.75, 1.75) * pw, _rng.randf_range(1.4, 3.0) * pw)
				_spawn_clod(wp, vel * 0.26 + v_gr, _rng.randf_range(0.22, 0.38), _rng.randf_range(0.52, 0.88), rk_grit, 21.0, 1.2)


func emit_land_dust(pos: Vector3, impact_spd: float, surface_mat: String, ground_col: Color = Color(0.78, 0.84, 0.91)) -> void:
	var n_burst: int = clampi(int(impact_spd * 2.0), 10, 24)
	var cloud_a: float = 0.44 if surface_mat == "snow" else (0.36 if surface_mat == "dirt" else 0.22)
	var cloud_col: Color = _surface_snow_color(ground_col, cloud_a) if surface_mat == "snow" else Color(ground_col.r, ground_col.g, ground_col.b, cloud_a)
	var chip_col: Color = _surface_snow_color(ground_col, 1.0) if surface_mat == "snow" else Color(clampf(ground_col.r * 1.05, 0.0, 1.0), clampf(ground_col.g * 1.05, 0.0, 1.0), clampf(ground_col.b * 1.05, 0.0, 1.0), 1.0)
	var spd_scale: float = clampf(impact_spd / 8.0, 0.70, 1.45)
	for i in n_burst:
		var ang: float = (float(i) / float(n_burst)) * TAU + _rng.randf_range(-0.22, 0.22)
		var wp: Vector3 = pos + Vector3(cos(ang) * 1.50, 0.14, sin(ang) * 2.15)
		if surface_mat != "rock":
			var pv_c := Vector3(cos(ang) * _rng.randf_range(1.8, 4.2) * spd_scale, _rng.randf_range(0.25, 0.95), sin(ang) * _rng.randf_range(1.8, 4.2) * spd_scale)
			var b_y: float = -0.40 if surface_mat == "snow" else 0.35
			_spawn_particle(wp, pv_c, _rng.randf_range(0.48, 0.88), _rng.randf_range(1.25, 2.20) * spd_scale, cloud_col, true, false, 3.0, b_y, 1.8)
		if i % 2 == 0:
			var pv := Vector3(cos(ang) * _rng.randf_range(1.8, 3.8) * spd_scale, _rng.randf_range(0.95, 2.2) * spd_scale, sin(ang) * _rng.randf_range(1.8, 3.8) * spd_scale)
			if surface_mat == "grass" or surface_mat == "ice":
				_spawn_blade(wp, pv, _rng.randf_range(0.24, 0.44), _rng.randf_range(0.6, 1.15), chip_col, 18.0)
			elif surface_mat == "snow":
				_spawn_clod(wp, pv, _rng.randf_range(0.26, 0.46), _rng.randf_range(0.75, 1.35) * spd_scale, _surface_snow_color(ground_col, 0.90), 16.0, 1.8)
			else:
				_spawn_chunk(wp, pv, _rng.randf_range(0.26, 0.46), _rng.randf_range(0.55, 1.10) * spd_scale, chip_col, 19.5, 0.9)


# ---------------------------------------------------------------------------
# Per-Frame Steppers & Origin Shift
# ---------------------------------------------------------------------------

func step_fx(dt: float) -> void:
	_update_particles(dt)
	_update_clods(dt)
	_update_blades(dt)
	_update_chunks(dt)
	_update_spheres(dt)
	_update_streaks(dt)
	_update_fires(dt)
	_update_rings(dt)
	_update_tracks(dt)


func on_origin_shifted(delta: Vector3) -> void:
	if delta == Vector3.ZERO:
		return
	for i in 6:
		if _last_wheel_track_valid[i]:
			_last_wheel_track_pos[i] -= delta
	if _particle_mm != null and _active_particles > 0:
		var pmm: MultiMesh = _particle_mm.multimesh
		for i in _active_particles:
			var pt: ParticleData = _particles[i]
			pt.pos -= delta
			var t_norm: float = clampf(pt.life / pt.max_life, 0.0, 1.0)
			var sc: float = maxf(0.15, pt.scale0 * (0.65 + pt.grow * (1.0 - t_norm))) if pt.is_smoke else maxf(0.08, pt.scale0 * (0.45 + 0.95 * t_norm))
			pmm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(sc, sc, sc)), pt.pos))
	if _clod_mm != null and _active_clods > 0:
		var cmm: MultiMesh = _clod_mm.multimesh
		for i in _active_clods:
			var cd: ClodData = _clods[i]
			cd.pos -= delta
			var sc_c: float = maxf(0.10, cd.scale0 * clampf((cd.life / cd.max_life) * 1.4, 0.0, 1.0))
			cmm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(sc_c, sc_c, sc_c)), cd.pos))
	if _blade_mm != null and _active_blades > 0:
		var bmm: MultiMesh = _blade_mm.multimesh
		for i in _active_blades:
			var bd: ClodData = _blades[i]
			bd.pos -= delta
			var sc_b: float = maxf(0.08, bd.scale0 * clampf((bd.life / bd.max_life) * 1.4, 0.0, 1.0))
			bmm.set_instance_transform(i, Transform3D(Basis.from_euler(bd.rot).scaled(Vector3(sc_b, sc_b, sc_b)), bd.pos))
	if _chunk_mm != null and _active_chunks > 0:
		var kmm: MultiMesh = _chunk_mm.multimesh
		for i in _active_chunks:
			var kd: ClodData = _chunks[i]
			kd.pos -= delta
			var sc_k: float = maxf(0.08, kd.scale0 * clampf((kd.life / kd.max_life) * 1.45, 0.0, 1.0))
			kmm.set_instance_transform(i, Transform3D(Basis.from_euler(kd.rot).scaled(Vector3(sc_k, sc_k, sc_k)), kd.pos))
	if _sphere_mm != null and _active_spheres > 0:
		var qmm: MultiMesh = _sphere_mm.multimesh
		for i in _active_spheres:
			var qd: ClodData = _spheres[i]
			qd.pos -= delta
			var sc_q: float = maxf(0.08, qd.scale0 * clampf((qd.life / qd.max_life) * 1.5, 0.0, 1.0))
			qmm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(sc_q, sc_q, sc_q)), qd.pos))
	if _streak_mm != null and _active_streaks > 0:
		var smm: MultiMesh = _streak_mm.multimesh
		for i in _active_streaks:
			var sd: ClodData = _streaks[i]
			sd.pos -= delta
			var sc_s: float = maxf(0.08, sd.scale0 * clampf((sd.life / sd.max_life) * 1.35, 0.0, 1.0))
			smm.set_instance_transform(i, Transform3D(_vel_basis(sd.vel, sc_s), sd.pos))
	if _fire_mm != null and _active_fires > 0:
		var fmm: MultiMesh = _fire_mm.multimesh
		for i in _active_fires:
			var fd: FireData = _fires[i]
			fd.pos -= delta
			var age_f: float = 1.0 - clampf(fd.life / fd.max_life, 0.0, 1.0)
			var sc_f: float = maxf(0.08, fd.scale0 * (0.75 + fd.grow * age_f))
			fmm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(sc_f, sc_f, sc_f)), fd.pos))
	if _ring_mm != null and _active_rings > 0:
		var rmm: MultiMesh = _ring_mm.multimesh
		for i in _active_rings:
			var rd: RingData = _rings[i]
			rd.pos -= delta
			var age_r: float = 1.0 - clampf(rd.life / rd.max_life, 0.0, 1.0)
			var sc_r: float = maxf(0.06, lerpf(rd.scale0, rd.scale1, age_r))
			rmm.set_instance_transform(i, Transform3D(rd.basis.scaled(Vector3(sc_r, sc_r, sc_r)), rd.pos))
	if _track_mm != null and _active_tracks > 0:
		var tmm: MultiMesh = _track_mm.multimesh
		for i in _active_tracks:
			var td: TrackData = _tracks[i]
			td.pos -= delta
			tmm.set_instance_transform(i, Transform3D(td.basis, td.pos))


func _vel_basis(v: Vector3, sc: float) -> Basis:
	var spd: float = v.length()
	if spd < 0.05:
		return Basis.IDENTITY.scaled(Vector3(sc, sc, sc))
	var z_axis: Vector3 = v / spd
	var up_ref: Vector3 = Vector3.UP if absf(z_axis.y) < 0.94 else Vector3.RIGHT
	var x_axis: Vector3 = up_ref.cross(z_axis).normalized()
	var y_axis: Vector3 = z_axis.cross(x_axis).normalized()
	var len_s: float = sc * clampf(0.80 + spd * 0.17, 0.80, 2.8)
	return Basis(x_axis * sc, y_axis * sc, z_axis * len_s)


func _update_particles(dt: float) -> void:
	if _particle_mm == null or _active_particles <= 0:
		return
	var mm: MultiMesh = _particle_mm.multimesh
	var i: int = 0
	while i < _active_particles:
		var pt: ParticleData = _particles[i]
		pt.life -= dt
		if pt.life <= 0.0:
			_active_particles -= 1
			if i < _active_particles:
				_particles[i] = _particles[_active_particles]
				_particles[_active_particles] = pt
			continue
		var t_norm: float = clampf(pt.life / pt.max_life, 0.0, 1.0)
		var age_norm: float = 1.0 - t_norm
		var sc: float
		if pt.is_smoke:
			pt.vel *= maxf(0.0, 1.0 - pt.drag * dt)
			pt.vel.y += pt.buoy * dt
			pt.pos += pt.vel * dt
			sc = maxf(0.18, pt.scale0 * (0.62 + pt.grow * pow(age_norm, 0.78)))
			var fade_in: float = clampf(age_norm * 6.5, 0.0, 1.0)
			mm.set_instance_color(i, Color(pt.col.r, pt.col.g, pt.col.b, pt.col.a * fade_in * pow(t_norm, 1.25)))
		elif pt.is_spray:
			pt.vel *= maxf(0.0, 1.0 - pt.drag * dt)
			pt.vel.y += pt.buoy * dt
			pt.pos += pt.vel * dt
			sc = maxf(0.12, pt.scale0 * (0.65 + 0.95 * age_norm))
			mm.set_instance_color(i, Color(pt.col.r, pt.col.g, pt.col.b, pt.col.a * pow(t_norm, 1.35)))
		else:
			pt.vel.y -= 12.5 * dt
			pt.pos += pt.vel * dt
			sc = maxf(0.06, pt.scale0 * t_norm)
			mm.set_instance_color(i, Color(pt.col.r, pt.col.g, pt.col.b, pt.col.a * t_norm))
		pt.rot_2d += pt.rot_2d_vel * dt
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(sc, sc, sc)), pt.pos))
		mm.set_instance_custom_data(i, Color(pt.rot_2d, float(pt.variant), pt.aspect, 0.0))
		i += 1
	mm.visible_instance_count = _active_particles
	_particle_mm.visible = (_active_particles > 0)


func _update_clods(dt: float) -> void:
	if _clod_mm == null or _active_clods <= 0:
		return
	var mm: MultiMesh = _clod_mm.multimesh
	var i: int = 0
	while i < _active_clods:
		var cd: ClodData = _clods[i]
		cd.life -= dt
		if cd.life <= 0.0:
			_active_clods -= 1
			if i < _active_clods:
				_clods[i] = _clods[_active_clods]
				_clods[_active_clods] = cd
			continue
		var t_norm: float = clampf(cd.life / cd.max_life, 0.0, 1.0)
		cd.vel *= maxf(0.0, 1.0 - cd.drag * dt)
		cd.vel.y -= cd.grav * dt
		cd.pos += cd.vel * dt
		cd.rot_2d += cd.rot_2d_vel * dt
		var sc: float = maxf(0.08, cd.scale0 * clampf(t_norm * 1.45, 0.0, 1.0))
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(sc, sc, sc)), cd.pos))
		mm.set_instance_color(i, Color(cd.col.r, cd.col.g, cd.col.b, cd.col.a * clampf(t_norm * 1.8, 0.0, 1.0)))
		mm.set_instance_custom_data(i, Color(cd.rot_2d, float(cd.variant), cd.aspect, 0.0))
		i += 1
	mm.visible_instance_count = _active_clods
	_clod_mm.visible = (_active_clods > 0)


func _update_blades(dt: float) -> void:
	if _blade_mm == null or _active_blades <= 0:
		return
	var mm: MultiMesh = _blade_mm.multimesh
	var i: int = 0
	while i < _active_blades:
		var bd: ClodData = _blades[i]
		bd.life -= dt
		if bd.life <= 0.0:
			_active_blades -= 1
			if i < _active_blades:
				_blades[i] = _blades[_active_blades]
				_blades[_active_blades] = bd
			continue
		var t_norm: float = clampf(bd.life / bd.max_life, 0.0, 1.0)
		bd.vel *= maxf(0.0, 1.0 - bd.drag * dt)
		bd.vel.y -= bd.grav * dt
		bd.pos += bd.vel * dt
		bd.rot += bd.rot_vel * dt
		var sc: float = maxf(0.06, bd.scale0 * clampf(t_norm * 1.5, 0.0, 1.0))
		mm.set_instance_transform(i, Transform3D(Basis.from_euler(bd.rot).scaled(Vector3(sc, sc, sc)), bd.pos))
		mm.set_instance_color(i, bd.col)
		i += 1
	mm.visible_instance_count = _active_blades
	_blade_mm.visible = (_active_blades > 0)


func _update_chunks(dt: float) -> void:
	if _chunk_mm == null or _active_chunks <= 0:
		return
	var mm: MultiMesh = _chunk_mm.multimesh
	var i: int = 0
	while i < _active_chunks:
		var kd: ClodData = _chunks[i]
		kd.life -= dt
		if kd.life <= 0.0:
			_active_chunks -= 1
			if i < _active_chunks:
				_chunks[i] = _chunks[_active_chunks]
				_chunks[_active_chunks] = kd
			continue
		var t_norm: float = clampf(kd.life / kd.max_life, 0.0, 1.0)
		kd.vel *= maxf(0.0, 1.0 - kd.drag * dt)
		kd.vel.y -= kd.grav * dt
		kd.pos += kd.vel * dt
		kd.rot += kd.rot_vel * dt
		var sc: float = maxf(0.06, kd.scale0 * clampf(t_norm * 1.65, 0.0, 1.0))
		mm.set_instance_transform(i, Transform3D(Basis.from_euler(kd.rot).scaled(Vector3(sc, sc, sc)), kd.pos))
		mm.set_instance_color(i, kd.col)
		i += 1
	mm.visible_instance_count = _active_chunks
	_chunk_mm.visible = (_active_chunks > 0)


func _update_spheres(dt: float) -> void:
	if _sphere_mm == null or _active_spheres <= 0:
		return
	var mm: MultiMesh = _sphere_mm.multimesh
	var i: int = 0
	while i < _active_spheres:
		var qd: ClodData = _spheres[i]
		qd.life -= dt
		if qd.life <= 0.0:
			_active_spheres -= 1
			if i < _active_spheres:
				_spheres[i] = _spheres[_active_spheres]
				_spheres[_active_spheres] = qd
			continue
		var t_norm: float = clampf(qd.life / qd.max_life, 0.0, 1.0)
		var age_q: float = 1.0 - t_norm
		qd.vel *= maxf(0.0, 1.0 - qd.drag * dt)
		qd.vel.y -= qd.grav * dt
		qd.pos += qd.vel * dt
		var pop_sc: float = sin(minf(age_q * 4.5, 1.0) * PI * 0.5) * pow(t_norm, 0.72)
		var sc: float = maxf(0.05, qd.scale0 * pop_sc)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(sc, sc, sc)), qd.pos))
		mm.set_instance_color(i, Color(qd.col.r, qd.col.g, qd.col.b, qd.col.a * t_norm))
		i += 1
	mm.visible_instance_count = _active_spheres
	_sphere_mm.visible = (_active_spheres > 0)


func _update_streaks(dt: float) -> void:
	if _streak_mm == null or _active_streaks <= 0:
		return
	var mm: MultiMesh = _streak_mm.multimesh
	var i: int = 0
	while i < _active_streaks:
		var sd: ClodData = _streaks[i]
		sd.life -= dt
		if sd.life <= 0.0:
			_active_streaks -= 1
			if i < _active_streaks:
				_streaks[i] = _streaks[_active_streaks]
				_streaks[_active_streaks] = sd
			continue
		var t_norm: float = clampf(sd.life / sd.max_life, 0.0, 1.0)
		sd.vel *= maxf(0.0, 1.0 - sd.drag * dt)
		sd.vel.y -= sd.grav * dt
		sd.pos += sd.vel * dt
		var sc: float = maxf(0.08, sd.scale0 * clampf(t_norm * 1.4, 0.0, 1.0))
		mm.set_instance_transform(i, Transform3D(_vel_basis(sd.vel, sc), sd.pos))
		mm.set_instance_color(i, Color(sd.col.r, sd.col.g, sd.col.b, sd.col.a * pow(t_norm, 1.15)))
		i += 1
	mm.visible_instance_count = _active_streaks
	_streak_mm.visible = (_active_streaks > 0)


func _update_fires(dt: float) -> void:
	if _fire_mm == null or _active_fires <= 0:
		return
	var mm: MultiMesh = _fire_mm.multimesh
	var i: int = 0
	while i < _active_fires:
		var fd: FireData = _fires[i]
		fd.life -= dt
		if fd.life <= 0.0:
			_active_fires -= 1
			if i < _active_fires:
				_fires[i] = _fires[_active_fires]
				_fires[_active_fires] = fd
			continue
		var t_norm: float = clampf(fd.life / fd.max_life, 0.0, 1.0)
		var age: float = 1.0 - t_norm
		fd.vel *= maxf(0.0, 1.0 - fd.drag * dt)
		fd.vel.y += (fd.buoy - fd.grav) * dt
		fd.pos += fd.vel * dt
		fd.rot += fd.rot_vel * dt
		var pop_in: float = minf(age * 8.0, 1.0)
		var sc: float = maxf(0.02, fd.scale0 * (0.85 + fd.grow * age) * pop_in * pow(t_norm, 0.78))
		var col: Color = fd.col0.lerp(fd.col1, pow(age, 0.75))
		mm.set_instance_transform(i, Transform3D(Basis.from_euler(fd.rot).scaled(Vector3(sc, sc, sc)), fd.pos))
		mm.set_instance_color(i, col)
		i += 1
	mm.visible_instance_count = _active_fires
	_fire_mm.visible = (_active_fires > 0)


func _update_rings(dt: float) -> void:
	if _ring_mm == null or _active_rings <= 0:
		return
	var mm: MultiMesh = _ring_mm.multimesh
	var i: int = 0
	while i < _active_rings:
		var rd: RingData = _rings[i]
		rd.life -= dt
		if rd.life <= 0.0:
			_active_rings -= 1
			if i < _active_rings:
				_rings[i] = _rings[_active_rings]
				_rings[_active_rings] = rd
			continue
		var t_norm: float = clampf(rd.life / rd.max_life, 0.0, 1.0)
		var age: float = 1.0 - t_norm
		rd.pos += rd.vel * dt
		var sc: float = maxf(0.06, lerpf(rd.scale0, rd.scale1, age))
		var col: Color = rd.col0.lerp(rd.col1, age)
		col.a *= pow(t_norm, 0.90)
		if rd.is_dart:
			mm.set_instance_transform(i, Transform3D(_vel_basis(rd.vel, sc), rd.pos))
		else:
			mm.set_instance_transform(i, Transform3D(rd.basis.scaled(Vector3(sc, sc, sc)), rd.pos))
		mm.set_instance_color(i, col)
		i += 1
	mm.visible_instance_count = _active_rings
	_ring_mm.visible = (_active_rings > 0)


func _stamp_tire_track(hit_pt: Vector3, wn: Vector3, raw_fwd: Vector3, car_basis: Basis, world: MountainWorld, hint_mat: String = "", hint_col: Color = Color(0.78, 0.84, 0.91)) -> void:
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

	var mat_here: String = hint_mat
	var g_col: Color = hint_col
	if mat_here.is_empty():
		var wx_t: float = hit_pt.x + world.origin_x
		var wy_t: float = hit_pt.y + world.origin_y
		var wz_t: float = hit_pt.z + world.origin_z
		mat_here = world.get_surface_material_at(wx_t, wy_t, wz_t, wn)
		g_col = world.get_terrain_albedo_at(wx_t, wy_t, wz_t, wn, mat_here)
	var col: Color
	match mat_here:
		"snow":
			col = Color(g_col.r * 0.72, g_col.g * 0.76, g_col.b * 0.82, 0.44)
		"ice":
			col = Color(0.76, 0.88, 0.96, 0.30)
		"grass":
			col = Color(g_col.r * 0.58 + 0.04, g_col.g * 0.54 + 0.03, g_col.b * 0.48 + 0.02, 0.44)
		"dirt":
			col = Color(g_col.r * 0.62, g_col.g * 0.58, g_col.b * 0.54, 0.46)
		_:
			col = Color(g_col.r * 0.76, g_col.g * 0.76, g_col.b * 0.78, 0.28)

	var idx: int
	if _active_tracks < TRACK_COUNT:
		idx = _active_tracks
		_active_tracks += 1
	else:
		idx = _track_cursor % TRACK_COUNT
		_track_cursor += 1
	var td: TrackData = _tracks[idx]
	td.pos = hit_pt + wn * 0.052
	td.basis = Basis(t_right, wn, -t_fwd)
	td.life = 12.0
	td.max_life = 12.0
	td.col = col
	var mm: MultiMesh = _track_mm.multimesh
	mm.set_instance_transform(idx, Transform3D(td.basis, td.pos))
	mm.set_instance_color(idx, td.col)
	mm.visible_instance_count = _active_tracks
	_track_mm.visible = (_active_tracks > 0)


func _update_tracks(dt: float) -> void:
	if _track_mm == null or _active_tracks <= 0:
		return
	_track_fade_accum += dt
	if _track_fade_accum < 0.10:
		return
	var step_dt: float = _track_fade_accum
	_track_fade_accum = 0.0
	var mm: MultiMesh = _track_mm.multimesh
	var i: int = 0
	while i < _active_tracks:
		var td: TrackData = _tracks[i]
		td.life -= step_dt
		if td.life <= 0.0:
			_active_tracks -= 1
			if i < _active_tracks:
				var last_td: TrackData = _tracks[_active_tracks]
				_tracks[_active_tracks] = td
				_tracks[i] = last_td
				mm.set_instance_transform(i, Transform3D(last_td.basis, last_td.pos))
			continue
		var t_norm: float = clampf(td.life / td.max_life, 0.0, 1.0)
		var fade_a: float = clampf(t_norm * 2.2, 0.0, 1.0)
		mm.set_instance_color(i, Color(td.col.r, td.col.g, td.col.b, td.col.a * fade_a))
		i += 1
	mm.visible_instance_count = _active_tracks
	_track_mm.visible = (_active_tracks > 0)
