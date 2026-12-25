class_name VehicleMeshBuilder
extends RefCounted


static func _add_tri_outward(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	out_hint: Vector3,
	ca: Color,
	cb: Color,
	cc: Color
) -> void:
	var n: Vector3 = (c - a).cross(b - a)
	if n.length_squared() < 1e-10:
		return
	if n.dot(out_hint) < 0.0:
		n = -n
		verts.append(a)
		verts.append(c)
		verts.append(b)
		var nn := n.normalized()
		norms.append(nn)
		norms.append(nn)
		norms.append(nn)
		cols.append(ca)
		cols.append(cc)
		cols.append(cb)
	else:
		verts.append(a)
		verts.append(b)
		verts.append(c)
		var nn := n.normalized()
		norms.append(nn)
		norms.append(nn)
		norms.append(nn)
		cols.append(ca)
		cols.append(cb)
		cols.append(cc)


static func _add_quad_outward(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	out_hint: Vector3,
	c0: Color,
	c1: Color,
	c2: Color,
	c3: Color
) -> void:
	_add_tri_outward(verts, norms, cols, p0, p1, p2, out_hint, c0, c1, c2)
	_add_tri_outward(verts, norms, cols, p0, p2, p3, out_hint, c0, c2, c3)


static func _add_taper_box(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	center: Vector3,
	bot_half: Vector3,
	top_half: Vector3,
	col_top: Color,
	col_side: Color,
	col_bot: Color,
	top_z_shift: float = 0.0,
	top_x_shift: float = 0.0
) -> void:
	var b0 := center + Vector3(-bot_half.x, -bot_half.y, -bot_half.z)
	var b1 := center + Vector3(bot_half.x, -bot_half.y, -bot_half.z)
	var b2 := center + Vector3(bot_half.x, -bot_half.y, bot_half.z)
	var b3 := center + Vector3(-bot_half.x, -bot_half.y, bot_half.z)

	var t0 := center + Vector3(-top_half.x + top_x_shift, top_half.y, -top_half.z + top_z_shift)
	var t1 := center + Vector3(top_half.x + top_x_shift, top_half.y, -top_half.z + top_z_shift)
	var t2 := center + Vector3(top_half.x + top_x_shift, top_half.y, top_half.z + top_z_shift)
	var t3 := center + Vector3(-top_half.x + top_x_shift, top_half.y, top_half.z + top_z_shift)

	_add_quad_outward(verts, norms, cols, t0, t1, t2, t3, Vector3.UP, col_top, col_top, col_top, col_top)
	_add_quad_outward(verts, norms, cols, b0, b3, b2, b1, Vector3.DOWN, col_bot, col_bot, col_bot, col_bot)
	_add_quad_outward(verts, norms, cols, b0, t0, t1, b1, Vector3.FORWARD, col_side, col_top, col_top, col_side)
	_add_quad_outward(verts, norms, cols, b2, t2, t3, b3, Vector3.BACK, col_side, col_top, col_top, col_side)
	_add_quad_outward(verts, norms, cols, b3, t3, t0, b0, Vector3.LEFT, col_side, col_top, col_top, col_side)
	_add_quad_outward(verts, norms, cols, b1, t1, t2, b2, Vector3.RIGHT, col_side, col_top, col_top, col_side)


static func _add_strut(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	p_a: Vector3,
	p_b: Vector3,
	half_r: float,
	col: Color
) -> void:
	var d := p_b - p_a
	if d.length_squared() < 1e-6:
		return
	var fwd := d.normalized()
	var up_ref := Vector3.UP if absf(fwd.y) < 0.92 else Vector3.RIGHT
	var rx := fwd.cross(up_ref).normalized() * half_r
	var ry := rx.cross(fwd).normalized() * half_r
	var a0 := p_a - rx - ry
	var a1 := p_a + rx - ry
	var a2 := p_a + rx + ry
	var a3 := p_a - rx + ry
	var b0 := p_b - rx - ry
	var b1 := p_b + rx - ry
	var b2 := p_b + rx + ry
	var b3 := p_b - rx + ry
	_add_quad_outward(verts, norms, cols, a0, b0, b1, a1, -ry, col, col, col, col)
	_add_quad_outward(verts, norms, cols, a1, b1, b2, a2, rx, col, col, col, col)
	_add_quad_outward(verts, norms, cols, a2, b2, b3, a3, ry, col, col, col, col)
	_add_quad_outward(verts, norms, cols, a3, b3, b0, a0, -rx, col, col, col, col)
	_add_quad_outward(verts, norms, cols, a0, a1, a2, a3, -fwd, col, col, col, col)
	_add_quad_outward(verts, norms, cols, b3, b2, b1, b0, fwd, col, col, col, col)


static func _add_cyl_x(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	center: Vector3,
	radius: float,
	width: float,
	segs: int,
	col_tread: Color,
	col_side: Color,
	tread_rib: bool = false
) -> void:
	var hw: float = width * 0.5
	var c_l := center + Vector3(-hw, 0.0, 0.0)
	var c_r := center + Vector3(hw, 0.0, 0.0)
	for i in segs:
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float((i + 1) % segs) / float(segs)) * TAU
		var r0: float = radius * (1.055 if (tread_rib and i % 2 == 0) else 0.955)
		var r1: float = radius * (1.055 if (tread_rib and (i + 1) % 2 == 0) else 0.955)
		var y0: float = cos(a0) * r0
		var z0: float = sin(a0) * r0
		var y1: float = cos(a1) * r1
		var z1: float = sin(a1) * r1
		var p_l0 := Vector3(center.x - hw, center.y + y0, center.z + z0)
		var p_l1 := Vector3(center.x - hw, center.y + y1, center.z + z1)
		var p_r0 := Vector3(center.x + hw, center.y + y0, center.z + z0)
		var p_r1 := Vector3(center.x + hw, center.y + y1, center.z + z1)
		var out_rad := Vector3(0.0, (y0 + y1) * 0.5, (z0 + z1) * 0.5).normalized()
		var tc: Color = col_tread * (1.14 if (tread_rib and i % 2 == 0) else 0.84)
		_add_quad_outward(verts, norms, cols, p_l0, p_l1, p_r1, p_r0, out_rad, tc, tc, tc, tc)
		_add_tri_outward(verts, norms, cols, c_l, p_l1, p_l0, Vector3.LEFT, col_side, col_side, col_side)
		_add_tri_outward(verts, norms, cols, c_r, p_r0, p_r1, Vector3.RIGHT, col_side, col_side, col_side)


static func _add_cyl_y(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	center: Vector3,
	radius_bot: float,
	radius_top: float,
	height: float,
	segs: int,
	col_side: Color,
	col_cap: Color
) -> void:
	var hh: float = height * 0.5
	var c_b := center + Vector3(0.0, -hh, 0.0)
	var c_t := center + Vector3(0.0, hh, 0.0)
	for i in segs:
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float((i + 1) % segs) / float(segs)) * TAU
		var ca0: float = cos(a0)
		var sa0: float = sin(a0)
		var ca1: float = cos(a1)
		var sa1: float = sin(a1)
		var pb0 := Vector3(center.x + ca0 * radius_bot, center.y - hh, center.z + sa0 * radius_bot)
		var pb1 := Vector3(center.x + ca1 * radius_bot, center.y - hh, center.z + sa1 * radius_bot)
		var pt0 := Vector3(center.x + ca0 * radius_top, center.y + hh, center.z + sa0 * radius_top)
		var pt1 := Vector3(center.x + ca1 * radius_top, center.y + hh, center.z + sa1 * radius_top)
		var out_rad := Vector3((ca0 + ca1) * 0.5, 0.0, (sa0 + sa1) * 0.5).normalized()
		_add_quad_outward(verts, norms, cols, pb0, pt0, pt1, pb1, out_rad, col_side, col_side, col_side, col_side)
		_add_tri_outward(verts, norms, cols, c_t, pt0, pt1, Vector3.UP, col_cap, col_cap, col_cap)
		_add_tri_outward(verts, norms, cols, c_b, pb1, pb0, Vector3.DOWN, col_cap, col_cap, col_cap)


static func _add_cyl_z(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	center: Vector3,
	radius: float,
	length: float,
	segs: int,
	col_body: Color,
	col_cap: Color
) -> void:
	var hl: float = length * 0.5
	var c_f := center + Vector3(0.0, 0.0, -hl)
	var c_b := center + Vector3(0.0, 0.0, hl)
	for i in segs:
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float((i + 1) % segs) / float(segs)) * TAU
		var x0: float = cos(a0) * radius
		var y0: float = sin(a0) * radius
		var x1: float = cos(a1) * radius
		var y1: float = sin(a1) * radius
		var pf0 := Vector3(center.x + x0, center.y + y0, center.z - hl)
		var pf1 := Vector3(center.x + x1, center.y + y1, center.z - hl)
		var pb0 := Vector3(center.x + x0, center.y + y0, center.z + hl)
		var pb1 := Vector3(center.x + x1, center.y + y1, center.z + hl)
		var out_rad := Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, 0.0).normalized()
		_add_quad_outward(verts, norms, cols, pf0, pf1, pb1, pb0, out_rad, col_body, col_body, col_body, col_body)
		_add_tri_outward(verts, norms, cols, c_f, pf1, pf0, Vector3.FORWARD, col_cap, col_cap, col_cap)
		_add_tri_outward(verts, norms, cols, c_b, pb0, pb1, Vector3.BACK, col_cap, col_cap, col_cap)


static func _finalize_array_mesh(verts: PackedVector3Array, norms: PackedVector3Array, cols: PackedColorArray) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


static func _make_headlight(local_pos: Vector3, sp_range: float = 82.0, sp_angle: float = 58.0, pitch_deg: float = -7.0) -> SpotLight3D:
	var sl := SpotLight3D.new()
	sl.position = local_pos
	sl.rotation_degrees = Vector3(pitch_deg, 0.0, 0.0)
	sl.light_color = Color(1.0, 0.96, 0.86)
	sl.light_energy = 0.0
	sl.spot_range = sp_range
	sl.spot_angle = sp_angle
	sl.spot_attenuation = 0.85
	sl.shadow_enabled = false
	return sl


static func _make_flame_cone(mesh_ref: Mesh, mat: StandardMaterial3D, local_pos: Vector3, rot_deg: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh_ref
	mi.material_override = mat
	mi.position = local_pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	return mi


static func _make_soft_jet_plume_mesh(w0: float, h0: float, w_mid: float, h_mid: float, length: float, _segs: int = 12) -> ArrayMesh:
	# Sleek 3-Layer Simulated Volumetric Low-Poly Jet Plume (ordered strictly inside-out for translucent layering!):
	# 1) Blazing 4-sided faceted inner core spear (role = 0.0)
	# 2) Translucent 5-sided mid plasma envelope (role = 0.45)
	# 3) Translucent 6-sided streamlined outer flame jacket (role = 0.80)
	# 4) 3 tight inline trailing low-poly diamond wisps peeling off the jet tip (role = 1.0)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()

	var add_tri_uv := func(a: Vector3, b: Vector3, c: Vector3, out_hint: Vector3, ca: Color, cb: Color, cc: Color, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
		var n: Vector3 = (c - a).cross(b - a)
		if n.length_squared() < 1e-10:
			return
		if n.dot(out_hint) < 0.0:
			n = -n
			var nn := n.normalized()
			verts.append_array([a, c, b])
			norms.append_array([nn, nn, nn])
			cols.append_array([ca, cc, cb])
			uvs.append_array([ua, uc, ub])
		else:
			var nn := n.normalized()
			verts.append_array([a, b, c])
			norms.append_array([nn, nn, nn])
			cols.append_array([ca, cb, cc])
			uvs.append_array([ua, ub, uc])

	# Build a faceted low-poly multi-ring tapered shell so the vertex shader can advect fluid Mach waves along +Z
	var add_poly_shell := func(
		z_start: float,
		shell_len: float,
		rx_max: float,
		ry_max: float,
		sides: int,
		rings: int,
		roll_ang: float,
		seed_id: float,
		role: float
	) -> void:
		var ring_pts: Array = []
		var ring_t: PackedFloat32Array = PackedFloat32Array()
		for ri in rings:
			var t: float = float(ri) / float(rings - 1)
			ring_t.append(t)
			# Clean pressurized rocket plume silhouette: wide at nozzle mouth -> smooth taut bell at 22% -> clean rounded-faceted taper
			var prof: float
			if t < 0.22:
				var expand_peak: float = lerpf(0.98, 1.12, role)
				prof = lerpf(0.88, expand_peak, sin((t / 0.22) * PI * 0.5))
			else:
				var u: float = (t - 0.22) / 0.78
				var expand_peak2: float = lerpf(0.98, 1.12, role)
				prof = expand_peak2 * pow(maxf(0.0, 1.0 - u), 0.58)
			var z_cur: float = z_start + t * shell_len
			var pts: Array[Vector3] = []
			pts.resize(sides)
			for si in sides:
				# Clean straight faceted prism planes along thrust axis (zero corkscrew twist or lumpy wobble!)
				var ang: float = roll_ang + (float(si) / float(sides)) * TAU
				var facet_var: float = 1.0 + 0.025 * sin(float(si) * 2.0 + seed_id * 9.0)
				pts[si] = Vector3(
					cos(ang) * rx_max * prof * facet_var,
					sin(ang) * ry_max * prof * facet_var,
					z_cur
				)
			ring_pts.append(pts)

		for ri in range(rings - 1):
			var t0: float = ring_t[ri]
			var t1: float = ring_t[ri + 1]
			var p_row0: Array[Vector3] = ring_pts[ri]
			var p_row1: Array[Vector3] = ring_pts[ri + 1]
			var c0 := Color(seed_id, role, t0, 1.0)
			var c1 := Color(seed_id, role, t1, 1.0)
			var is_tip_ring: bool = (ri == rings - 2)
			var tip_pt := Vector3(0.0, 0.0, z_start + shell_len)
			for si in sides:
				var s_next: int = (si + 1) % sides
				var u0: float = float(si) / float(sides)
				var u1: float = float(si + 1) / float(sides)
				var a: Vector3 = p_row0[si]
				var b: Vector3 = p_row0[s_next]
				var out_h: Vector3 = ((a + b) * 0.5 - Vector3(0.0, 0.0, a.z)).normalized()
				if out_h.length_squared() < 1e-5:
					out_h = Vector3.UP
				if is_tip_ring:
					add_tri_uv.call(a, tip_pt, b, out_h, c0, c1, c0, Vector2(u0, t0), Vector2((u0 + u1) * 0.5, 1.0), Vector2(u1, t0))
				else:
					var d: Vector3 = p_row1[si]
					var e: Vector3 = p_row1[s_next]
					add_tri_uv.call(a, d, b, out_h, c0, c1, c0, Vector2(u0, t0), Vector2(u0, t1), Vector2(u1, t0))
					add_tri_uv.call(b, d, e, out_h, c0, c1, c1, Vector2(u1, t0), Vector2(u0, t1), Vector2(u1, t1))

	var add_tail_wisp := func(center: Vector3, w_rad: float, w_len: float, seed_id: float) -> void:
		var base_p := center + Vector3(0.0, 0.0, -w_len * 0.45)
		var tip_p := center + Vector3(0.0, 0.0, w_len * 0.55)
		var ring: Array[Vector3] = []
		ring.resize(4)
		for si in 4:
			var ang: float = seed_id * 3.0 + (float(si) / 4.0) * TAU
			ring[si] = center + Vector3(cos(ang) * w_rad, sin(ang) * w_rad, 0.0)
		var cb := Color(seed_id, 1.0, 0.25, 1.0)
		var cm := Color(seed_id, 1.0, 0.55, 1.0)
		var ct := Color(seed_id, 1.0, 0.95, 1.0)
		for si in 4:
			var p0: Vector3 = ring[si]
			var p1: Vector3 = ring[(si + 1) % 4]
			var out_h: Vector3 = ((p0 + p1) * 0.5 - center).normalized()
			add_tri_uv.call(base_p, p1, p0, out_h, cb, cm, cm, Vector2(float(si) / 4.0, 0.25), Vector2(float(si + 1) / 4.0, 0.55), Vector2(float(si) / 4.0, 0.55))
			add_tri_uv.call(tip_p, p0, p1, out_h, ct, cm, cm, Vector2(float(si) / 4.0, 0.95), Vector2(float(si) / 4.0, 0.55), Vector2(float(si + 1) / 4.0, 0.55))

	var rx_nozzle: float = maxf(w0, w_mid) * 0.50
	var ry_nozzle: float = maxf(h0, h_mid) * 0.52

	# 1) Glowing 6-sided inner core jet (taut pressurized throat visible through translucent outer shells)
	add_poly_shell.call(-0.04, length * 0.56, rx_nozzle * 0.58, ry_nozzle * 0.58, 6, 6, 0.0, 0.13, 0.0)

	# 2) Translucent 7-sided mid plasma envelope (clean straight faceted jet)
	add_poly_shell.call(-0.02, length * 0.84, rx_nozzle * 0.88, ry_nozzle * 0.88, 7, 7, 0.44, 0.47, 0.45)

	# 3) Translucent 8-sided outer flame veil (clean punchy silhouette, no long crooked tail!)
	add_poly_shell.call(0.00, length * 1.06, rx_nozzle * 1.16, ry_nozzle * 1.14, 8, 8, 0.22, 0.79, 0.80)

	# 4) 4 compact low-poly ember diamonds streaming cleanly straight back from the exhaust
	var wisp_seeds: Array[float] = [0.14, 0.39, 0.64, 0.88]
	for ws in wisp_seeds:
		var a_w: float = ws * TAU
		var rad_off: float = 0.09 + fmod(ws * 3.1, 0.06)
		var wc := Vector3(cos(a_w) * rad_off, sin(a_w) * rad_off, 0.62 + ws * 0.26)
		add_tail_wisp.call(wc, rx_nozzle * (0.24 + fmod(ws * 1.9, 0.10)), length * (0.14 + fmod(ws * 1.3, 0.06)), ws)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


const ROVER_GLB_PATH := "res://assets/models/snow_crawler.glb"
const ARCTIC_EXPEDITION_GLB_PATH := "res://assets/models/arctic_6x6_expedition.glb"
const ARCTIC_ARMORED_GLB_PATH := "res://assets/models/arctic_6x6_armored.glb"

const MODEL_ORIGINAL: int = 0
const MODEL_ARCTIC_EXPEDITION: int = 1
const MODEL_ARCTIC_ARMORED: int = 2


static func get_model_label(model_idx: int) -> String:
	match model_idx:
		MODEL_ARCTIC_EXPEDITION:
			return "Eternity 6x6 (Expedition)"
		MODEL_ARCTIC_ARMORED:
			return "Arctic 4x4 (Fusion)"
		_:
			return "Snow Crawler (Original)"


static func _make_flat_override_for(mat_name: String, orig: BaseMaterial3D) -> StandardMaterial3D:
	var nm: String = mat_name.to_lower()
	var fm := StandardMaterial3D.new()
	var col: Color = orig.albedo_color if orig != null else Color(0.8, 0.8, 0.8)
	var metal: float = 0.08
	var rough: float = 0.84
	if "armor_alt" in nm:
		col = Color.html("#d5cfc3")
		rough = 0.78
	elif "armor" in nm:
		col = Color.html("#e3ddd2")
		rough = 0.78
	elif "orange" in nm:
		col = Color.html("#d96521")
		rough = 0.62
	elif "tire" in nm:
		col = Color.html("#1f2226")
		rough = 0.92
	elif "copper" in nm:
		col = Color.html("#b56436")
		metal = 0.65
		rough = 0.42
	elif "alloy" in nm:
		col = Color.html("#98a0aa")
		metal = 0.78
		rough = 0.36
	elif "rim" in nm:
		col = Color.html("#454b54")
		metal = 0.68
		rough = 0.42
	elif "dark" in nm:
		col = Color.html("#22262d")
		metal = 0.30
		rough = 0.72
	elif "steel" in nm or "graphite" in nm:
		col = Color.html("#383f48")
		metal = 0.38
		rough = 0.64
	elif "fuel" in nm:
		col = Color.html("#a8281e")
		rough = 0.54
	elif "water" in nm:
		col = Color.html("#2c78b8")
		rough = 0.48
	elif "food" in nm:
		col = Color.html("#626e42")
		rough = 0.56
	elif "tan" in nm:
		col = Color.html("#ac9c82")
		rough = 0.70
	fm.albedo_color = col
	fm.metallic = metal
	fm.roughness = rough
	return fm


static func build_vehicle(
	parent: Node3D,
	p_world: MountainWorld,
	model_idx: int,
	wheel_offsets: Array[Vector3],
	spike_offsets: Array[Vector3],
	wheel_radius: float,
	wheel_width: float,
	nozzle_l: Vector3 = Vector3(-0.52, 1.30, 2.94),
	nozzle_r: Vector3 = Vector3(0.52, 1.30, 2.94)
) -> Dictionary:
	if model_idx == MODEL_ARCTIC_EXPEDITION and ResourceLoader.exists(ARCTIC_EXPEDITION_GLB_PATH):
		return _build_arctic_6x6(parent, p_world, ARCTIC_EXPEDITION_GLB_PATH, model_idx, spike_offsets, 0.817)
	if model_idx == MODEL_ARCTIC_ARMORED and ResourceLoader.exists(ARCTIC_ARMORED_GLB_PATH):
		return _build_arctic_6x6(parent, p_world, ARCTIC_ARMORED_GLB_PATH, model_idx, spike_offsets, 0.80)
	var out: Dictionary = build_kodiak_chassis(parent, p_world, wheel_offsets, spike_offsets, wheel_radius, wheel_width, nozzle_l, nozzle_r)
	var base_ys: Array[float] = []
	for _i in (out["wheel_pivots"] as Array).size():
		base_ys.append(wheel_radius)
	out["wheel_base_ys"] = base_ys
	out["wheel_radius"] = wheel_radius
	out["model_idx"] = MODEL_ORIGINAL
	out["nozzle_l"] = nozzle_l
	out["nozzle_r"] = nozzle_r
	out["door_pivot"] = null
	out["door_step_pivot"] = null
	out["cabinet_pivot"] = null
	out["rear_door_l_pivot"] = null
	out["rear_door_r_pivot"] = null
	out["steering_wheel_pivot"] = null
	out["boost_core_l"] = null
	out["boost_core_r"] = null
	out["boost_core_mat"] = null
	out["outrigger_pivots"] = []
	out["outrigger_rams"] = []
	out["cabin_light"] = null
	out["cabin_bulb_mat"] = null
	out["storage_light"] = null
	out["storage_bulb_mat"] = null
	out["tex_toggle_entries"] = []
	out["has_interior"] = false
	out["cockpit_eye"] = Vector3(0.0, 1.825, -1.515)
	return out


static func _build_arctic_6x6(
	parent: Node3D,
	p_world: MountainWorld,
	glb_path: String,
	model_idx: int,
	spike_offsets: Array[Vector3],
	default_wheel_r: float
) -> Dictionary:
	var body_root := Node3D.new()
	body_root.name = "Arctic6x6Body"
	parent.add_child(body_root)

	var scene: PackedScene = load(glb_path) as PackedScene
	var inst: Node3D = scene.instantiate() as Node3D
	inst.name = "Arctic6x6GLB"
	body_root.add_child(inst)

	# Collect & tune shadows / decal / monitor / glass / bulb / steering wheel while caching PBR->Flat overrides!
	var wheel_nodes: Dictionary = {}
	var door_node: Node3D = null
	var door_step_node: Node3D = null
	var cabinet_node: Node3D = null
	var rear_door_l_node: Node3D = null
	var rear_door_r_node: Node3D = null
	var steering_wheel_node: Node3D = null
	var cabin_bulb_mat: StandardMaterial3D = null
	var storage_bulb_mat: StandardMaterial3D = null
	var tex_toggle_entries: Array[Dictionary] = []

	var wheel_keys: Array[String] = ["Wheel_FL", "Wheel_FR", "Wheel_ML", "Wheel_MR", "Wheel_RL", "Wheel_RR"]
	var stack: Array[Node] = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var nm: String = String(n.name)
		var nm_l: String = nm.to_lower()
		if nm in wheel_keys and n is Node3D:
			wheel_nodes[nm] = n
		elif nm == "Door_Left" and n is Node3D:
			door_node = n as Node3D
		elif nm == "Door_Step" and n is Node3D:
			door_step_node = n as Node3D
		elif nm == "Cabinet_Right" and n is Node3D:
			cabinet_node = n as Node3D
		elif nm == "Door_Rear_L" and n is Node3D:
			rear_door_l_node = n as Node3D
		elif nm == "Door_Rear_R" and n is Node3D:
			rear_door_r_node = n as Node3D
		elif (nm == "Steering_Rim" or nm == "Steering_Wheel" or (nm == "Steering" and n is VehicleWheel3D)) and n is Node3D:
			steering_wheel_node = n as Node3D

		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			# Disable LOD switching & occlusion culling twitch on vehicle sub-meshes (zero static/walk jitter!)
			mi.lod_bias = 128.0
			mi.ignore_occlusion_culling = true
			# Trim shadows on interior-only & small detail meshes for higher driving FPS!
			var no_shadow: bool = (
				("glow" in nm_l) or ("glass" in nm_l) or ("decal" in nm_l) or ("monitor" in nm_l) or ("bulb" in nm_l)
				or ("interior" in nm_l) or ("seat" in nm_l) or ("fuel_red" in nm_l) or ("water_blue" in nm_l)
				or ("food_olive" in nm_l) or ("tan_can" in nm_l) or ("copper" in nm_l) or ("alloy" in nm_l)
				or ("dish" in nm_l) or ("void" in nm_l)
			)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if no_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if mi.mesh != null:
				if "decal" in nm_l:
					for si in mi.mesh.get_surface_count():
						var mat := mi.mesh.surface_get_material(si)
						if mat is BaseMaterial3D:
							var bm := (mat as BaseMaterial3D).duplicate() as BaseMaterial3D
							bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
							bm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
							mi.set_surface_override_material(si, bm)
				elif "glass" in nm_l and (model_idx == MODEL_ARCTIC_ARMORED or model_idx == MODEL_ARCTIC_EXPEDITION):
					for si in mi.mesh.get_surface_count():
						var gmat := StandardMaterial3D.new()
						gmat.albedo_color = Color(0.14, 0.24, 0.34, 0.22)
						gmat.metallic = 0.20
						gmat.roughness = 0.08
						gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
						gmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
						gmat.cull_mode = BaseMaterial3D.CULL_DISABLED
						mi.set_surface_override_material(si, gmat)
				elif "cabin_dome_bulb" in nm_l:
					var bmat := StandardMaterial3D.new()
					bmat.albedo_color = Color(1.0, 0.90, 0.72)
					bmat.emission_enabled = true
					bmat.emission = Color(1.0, 0.90, 0.72)
					bmat.emission_energy_multiplier = 2.6
					bmat.roughness = 0.20
					mi.set_surface_override_material(0, bmat)
					cabin_bulb_mat = bmat
				elif "storage_dome_bulb" in nm_l:
					var sbmat := StandardMaterial3D.new()
					sbmat.albedo_color = Color(1.0, 0.78, 0.44)
					sbmat.emission_enabled = true
					sbmat.emission = Color(1.0, 0.78, 0.44)
					sbmat.emission_energy_multiplier = 2.6
					sbmat.roughness = 0.20
					mi.set_surface_override_material(0, sbmat)
					storage_bulb_mat = sbmat
				elif not ("monitor" in nm_l) and not ("glow" in nm_l):
					for si in mi.mesh.get_surface_count():
						var smat: Material = mi.mesh.surface_get_material(si)
						if smat == null:
							continue
						var sm_name: String = smat.resource_name if smat != null else ""
						var sm_l: String = sm_name.to_lower()
						if "glass" in sm_l or "led" in sm_l or "glow" in sm_l or "decal" in sm_l or "monitor" in sm_l or "bulb" in sm_l or "red" in sm_l or "green" in sm_l or "cyan" in sm_l or "amber" in sm_l or "void" in sm_l:
							continue
						if smat is BaseMaterial3D:
							tex_toggle_entries.append({
								"mesh": mi,
								"surf": si,
								"pbr": smat,
								"flat": _make_flat_override_for(sm_name, smat as BaseMaterial3D),
							})
		for c in n.get_children():
			stack.append(c)

	# Helper to reparent any hinged door/cabinet onto its exact front-edge pivot (+ decal/glass alpha!)
	var _reparent_hinge := func(node_in: Node3D, piv_name: String) -> Node3D:
		if node_in == null:
			return null
		var d_pos: Vector3 = node_in.position
		var d_parent: Node = node_in.get_parent()
		if d_parent != null:
			d_parent.remove_child(node_in)
		node_in.owner = null
		var piv := Node3D.new()
		piv.name = piv_name
		piv.position = d_pos
		body_root.add_child(piv)
		node_in.position = Vector3.ZERO
		node_in.rotation = Vector3.ZERO
		if node_in is MeshInstance3D:
			var dmi := node_in as MeshInstance3D
			dmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if dmi.mesh != null:
				for si in dmi.mesh.get_surface_count():
					var dmat: Material = dmi.mesh.surface_get_material(si)
					if dmat == null:
						continue
					var dm_l: String = dmat.resource_name.to_lower()
					if "glass" in dm_l:
						var dgmat := StandardMaterial3D.new()
						dgmat.albedo_color = Color(0.14, 0.24, 0.34, 0.22)
						dgmat.metallic = 0.20
						dgmat.roughness = 0.08
						dgmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
						dgmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
						dgmat.cull_mode = BaseMaterial3D.CULL_DISABLED
						dmi.set_surface_override_material(si, dgmat)
					elif "decal" in dm_l and dmat is BaseMaterial3D:
						var ddmat := (dmat as BaseMaterial3D).duplicate() as BaseMaterial3D
						ddmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
						ddmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
						dmi.set_surface_override_material(si, ddmat)
		piv.add_child(node_in)
		return piv

	var door_pivot: Node3D = _reparent_hinge.call(door_node, "Door_Left_Pivot")
	var door_step_pivot: Node3D = _reparent_hinge.call(door_step_node, "Door_Step_Pivot")
	var cabinet_pivot: Node3D = _reparent_hinge.call(cabinet_node, "Cabinet_Right_Pivot")
	var rear_door_l_pivot: Node3D = _reparent_hinge.call(rear_door_l_node, "Door_Rear_L_Pivot")
	var rear_door_r_pivot: Node3D = _reparent_hinge.call(rear_door_r_node, "Door_Rear_R_Pivot")

	# Reparent Steering_Wheel inside a tilt frame so Godot spins it cleanly around its column shaft!
	# (Also handles Godot 4's glTF importer turning "*_Wheel" into a VehicleWheel3D named "Steering".)
	var steering_wheel_pivot: Node3D = null
	if steering_wheel_node != null:
		var sw_xf: Transform3D = steering_wheel_node.transform
		var sw_mesh_node: Node3D = steering_wheel_node
		var stray_vw: Node3D = null
		if steering_wheel_node is VehicleWheel3D:
			stray_vw = steering_wheel_node
			for ch in steering_wheel_node.get_children():
				if ch is MeshInstance3D:
					sw_mesh_node = ch as Node3D
					break
		var sw_par: Node = sw_mesh_node.get_parent()
		if sw_par != null:
			sw_par.remove_child(sw_mesh_node)
		sw_mesh_node.owner = null
		if stray_vw != null:
			if stray_vw.get_parent() != null:
				stray_vw.get_parent().remove_child(stray_vw)
			stray_vw.queue_free()
		var sw_tilt := Node3D.new()
		sw_tilt.name = "Steering_Wheel_Tilt"
		sw_tilt.transform = sw_xf
		body_root.add_child(sw_tilt)
		steering_wheel_pivot = Node3D.new()
		steering_wheel_pivot.name = "Steering_Wheel_Pivot"
		sw_tilt.add_child(steering_wheel_pivot)
		sw_mesh_node.transform = Transform3D.IDENTITY
		if sw_mesh_node is MeshInstance3D:
			(sw_mesh_node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		steering_wheel_pivot.add_child(sw_mesh_node)

	var has_interior: bool = (door_pivot != null)
	var cabin_light: SpotLight3D = null
	var storage_light: SpotLight3D = null
	if has_interior:
		cabin_light = SpotLight3D.new()
		cabin_light.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		cabin_light.spot_angle_attenuation = 1.45
		cabin_light.shadow_enabled = false
		if model_idx == MODEL_ARCTIC_ARMORED:
			cabin_light.position = Vector3(0.0, 2.16, -0.20)
			cabin_light.light_energy = 1.45
			cabin_light.spot_range = 3.20
			cabin_light.spot_attenuation = 1.25
			cabin_light.spot_angle = 80.0
			cabin_light.light_color = Color(1.0, 0.78, 0.44)
		else:
			# Downward-facing ceiling SpotLights -> ZERO light bleed through roof sides!
			cabin_light.position = Vector3(0.0, 2.28, -0.4730)
			cabin_light.light_energy = 1.35
			cabin_light.spot_range = 2.35
			cabin_light.spot_attenuation = 1.50
			cabin_light.spot_angle = 68.0
			cabin_light.light_color = Color(1.0, 0.91, 0.76)
			# Rear storage bay dome light: subtle occasionally-flickering amber bulb
			storage_light = SpotLight3D.new()
			storage_light.position = Vector3(0.0, 2.16, 1.9436)
			storage_light.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
			storage_light.light_energy = 1.25
			storage_light.spot_range = 2.35
			storage_light.spot_attenuation = 1.50
			storage_light.spot_angle = 68.0
			storage_light.spot_angle_attenuation = 1.45
			storage_light.light_color = Color(1.0, 0.78, 0.44)
			storage_light.shadow_enabled = false
			body_root.add_child(storage_light)
		body_root.add_child(cabin_light)

	# Helper to wrap a wheel mesh into a steering/spin pivot centered at its exact axle hub
	var _wrap_wheel := func(wn: Node3D, w_name: String) -> Array:
		var local_pos: Vector3 = wn.position
		var w_parent: Node = wn.get_parent()
		if w_parent != null:
			w_parent.remove_child(wn)
		wn.owner = null
		var piv := Node3D.new()
		piv.name = w_name + "_Pivot"
		piv.position = local_pos
		parent.add_child(piv)
		var spin_node := Node3D.new()
		spin_node.name = w_name + "_Spin"
		piv.add_child(spin_node)
		wn.position = Vector3.ZERO
		wn.rotation = Vector3.ZERO
		if wn is MeshInstance3D:
			(wn as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		spin_node.add_child(wn)
		return [piv, spin_node, local_pos]

	# 6x6 wheels (FL, FR, ML, MR, RL, RR)
	var wheel_pivots: Array[Node3D] = []
	var wheel_spins: Array[Node3D] = []
	var wheel_base_ys: Array[float] = []
	for wk in wheel_keys:
		if not wheel_nodes.has(wk):
			continue
		var res: Array = _wrap_wheel.call(wheel_nodes[wk] as Node3D, wk)
		wheel_pivots.append(res[0] as Node3D)
		wheel_spins.append(res[1] as Node3D)
		var lp_w: Vector3 = res[2] as Vector3
		wheel_base_ys.append(lp_w.y if lp_w.y > 0.1 else default_wheel_r)

	var is_fusion: bool = model_idx == MODEL_ARCTIC_ARMORED
	var nozzle_l := Vector3(-0.50, 1.12, 2.98) if is_fusion else Vector3(-0.5676, 0.8944, 3.1648)
	var nozzle_r := Vector3( 0.50, 1.12, 2.98) if is_fusion else Vector3( 0.5676, 0.8944, 3.1648)

	var headlight_l: SpotLight3D = _make_headlight(
		Vector3(-0.70, 1.60, -3.20) if is_fusion else Vector3(-0.7451, 1.5280, -3.2336), 94.0, 62.0, -7.0
	)
	var headlight_r: SpotLight3D = _make_headlight(
		Vector3( 0.70, 1.60, -3.20) if is_fusion else Vector3( 0.7451, 1.5280, -3.2336), 94.0, 62.0, -7.0
	)
	var roof_spot: SpotLight3D = _make_headlight(
		Vector3(0.0, 2.50, -1.36) if is_fusion else Vector3(0.0, 2.62, -1.14), 108.0, 68.0, -9.0
	)
	headlight_l.visible = false
	headlight_r.visible = false
	roof_spot.visible = false
	body_root.add_child(headlight_l)
	body_root.add_child(headlight_r)
	body_root.add_child(roof_spot)

	var hl_lens_mat := StandardMaterial3D.new()
	hl_lens_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hl_lens_mat.albedo_color = Color(0.88, 0.92, 0.98)

	var beacon_mat := StandardMaterial3D.new()
	beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beacon_mat.albedo_color = Color(0.95, 0.54, 0.14)

	var brake_mat := StandardMaterial3D.new()
	brake_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	brake_mat.albedo_color = Color(0.66, 0.14, 0.10)

	var boost_flame_mat: Material = null
	var boost_flame_l: MeshInstance3D = null
	var boost_flame_r: MeshInstance3D = null
	var boost_core_l: MeshInstance3D = null
	var boost_core_r: MeshInstance3D = null
	var boost_core_mat: Material = null
	var plume_w: float = 0.34 if is_fusion else 0.44
	var plume_h: float = 0.34 if is_fusion else 0.34
	var plume_len: float = 1.45 if is_fusion else 1.70
	var outer_rect: ArrayMesh = _make_soft_jet_plume_mesh(plume_w, plume_h, plume_w * 1.15, plume_h * 1.15, plume_len, 12)
	var fl_sh: Shader = load("res://scripts/shaders/thruster_flame.gdshader") as Shader
	if fl_sh != null:
		var sh_out := ShaderMaterial.new()
		sh_out.shader = fl_sh
		sh_out.set_shader_parameter("u_intensity", 0.0)
		sh_out.set_shader_parameter("u_overdrive", 0.0)
		boost_flame_mat = sh_out
	else:
		var fb_out := StandardMaterial3D.new()
		fb_out.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fb_out.disable_fog = true
		fb_out.albedo_color = Color(0.98, 0.54, 0.08, 1.0)
		boost_flame_mat = fb_out
	boost_flame_l = MeshInstance3D.new()
	boost_flame_l.mesh = outer_rect
	boost_flame_l.material_override = boost_flame_mat
	boost_flame_l.position = nozzle_l
	boost_flame_l.set_instance_shader_parameter("u_nozzle_seed", 0.0)
	boost_flame_l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	boost_flame_l.visible = false
	boost_flame_r = MeshInstance3D.new()
	boost_flame_r.mesh = outer_rect
	boost_flame_r.material_override = boost_flame_mat
	boost_flame_r.position = nozzle_r
	boost_flame_r.rotation.z = 2.094
	boost_flame_r.set_instance_shader_parameter("u_nozzle_seed", 3.718)
	boost_flame_r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	boost_flame_r.visible = false
	body_root.add_child(boost_flame_l)
	body_root.add_child(boost_flame_r)

	# Ground-anchor hardware:
	# - Eternity 6x6 v5: 4 articulating hydraulic side/rear outrigger stabilizer jacks
	# - Arctic 4x4 Fusion: vertical under-belly spikes
	var gunmetal_mat: Material = p_world.create_shared_prop_material(Color.WHITE, 0.38, 0.80)
	var steel_hi: Color = Color.html("#616b78").srgb_to_linear()
	var steel_mid: Color = Color.html("#3c4450").srgb_to_linear()
	var steel_dark: Color = Color.html("#232830").srgb_to_linear()
	var steel_blk: Color = Color.html("#13161b").srgb_to_linear()
	var org_hi: Color = Color.html("#e0681c").srgb_to_linear()
	var org_main: Color = Color.html("#c45212").srgb_to_linear()
	var spike_meshes: Array[MeshInstance3D] = []
	var outrigger_pivots: Array[Node3D] = []
	var outrigger_rams: Array[Node3D] = []
	if model_idx == MODEL_ARCTIC_EXPEDITION:
		# Coaxial vertical heavy-duty hydraulic cylinder anchors (ZERO rotating container clipping!):
		# - Front pair bolted cleanly onto front face of bumper (-3.34)
		# - Rear pair bolted cleanly onto rear hull walls (1.82, 3.16), clear of narrowed bumper & thrusters!
		var out_offsets: Array[Vector3] = [
			Vector3(-0.90, 1.12, -3.34),
			Vector3( 0.90, 1.12, -3.34),
			Vector3(-0.98, 1.82,  3.16),
			Vector3( 0.98, 1.82,  3.16),
		]
		var brk_f_v := PackedVector3Array(); var brk_f_n := PackedVector3Array(); var brk_f_c := PackedColorArray()
		_add_taper_box(brk_f_v, brk_f_n, brk_f_c, Vector3(0.0, -0.02, 0.0), Vector3(0.11, 0.24, 0.105), Vector3(0.12, 0.24, 0.115), steel_mid, steel_dark, steel_blk)
		_add_taper_box(brk_f_v, brk_f_n, brk_f_c, Vector3(0.0, 0.04, 0.085), Vector3(0.09, 0.14, 0.04), Vector3(0.09, 0.14, 0.04), steel_hi, steel_dark, steel_blk)
		_add_taper_box(brk_f_v, brk_f_n, brk_f_c, Vector3(0.0, -0.26, 0.0), Vector3(0.125, 0.032, 0.118), Vector3(0.125, 0.032, 0.118), org_hi, org_main, steel_blk)
		var brk_f_mesh := _finalize_array_mesh(brk_f_v, brk_f_n, brk_f_c)

		var brk_r_v := PackedVector3Array(); var brk_r_n := PackedVector3Array(); var brk_r_c := PackedColorArray()
		_add_taper_box(brk_r_v, brk_r_n, brk_r_c, Vector3(0.0, -0.10, 0.0), Vector3(0.11, 0.34, 0.105), Vector3(0.12, 0.34, 0.115), steel_mid, steel_dark, steel_blk)
		_add_taper_box(brk_r_v, brk_r_n, brk_r_c, Vector3(0.0, 0.06, -0.095), Vector3(0.085, 0.22, 0.045), Vector3(0.085, 0.22, 0.045), steel_hi, steel_dark, steel_blk)
		_add_taper_box(brk_r_v, brk_r_n, brk_r_c, Vector3(0.0, -0.44, 0.0), Vector3(0.125, 0.036, 0.118), Vector3(0.125, 0.036, 0.118), org_hi, org_main, steel_blk)
		var brk_r_mesh := _finalize_array_mesh(brk_r_v, brk_r_n, brk_r_c)

		# Heavy beveled chrome piston (0.092m) centered cleanly INSIDE cylinder barrel (slides vertically ONLY!)
		var ram_v := PackedVector3Array(); var ram_n := PackedVector3Array(); var ram_c := PackedColorArray()
		_add_taper_box(ram_v, ram_n, ram_c, Vector3(0.0, -0.42, 0.0), Vector3(0.046, 0.42, 0.046), Vector3(0.048, 0.42, 0.048), steel_hi, steel_hi, steel_mid)
		_add_taper_box(ram_v, ram_n, ram_c, Vector3(0.0, -0.85, 0.0), Vector3(0.112, 0.036, 0.086), Vector3(0.082, 0.036, 0.068), org_hi, org_main, steel_blk)
		_add_taper_box(ram_v, ram_n, ram_c, Vector3(0.0, -0.94, 0.0), Vector3(0.068, 0.060, 0.018), Vector3(0.108, 0.060, 0.056), steel_hi, steel_mid, steel_blk)
		var ram_mesh := _finalize_array_mesh(ram_v, ram_n, ram_c)

		for oi in out_offsets.size():
			var oo: Vector3 = out_offsets[oi]
			var bm := MeshInstance3D.new()
			bm.mesh = brk_f_mesh if oi < 2 else brk_r_mesh
			bm.material_override = gunmetal_mat
			bm.position = oo
			bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			body_root.add_child(bm)

			var piv := Node3D.new()
			piv.name = "Outrigger_Pivot"
			piv.position = oo
			body_root.add_child(piv)

			var rm := MeshInstance3D.new()
			rm.mesh = ram_mesh
			rm.material_override = gunmetal_mat
			rm.position = Vector3.ZERO
			rm.scale = Vector3(1.0, 0.38 if oi < 2 else 0.56, 1.0)
			rm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			piv.add_child(rm)

			outrigger_pivots.append(piv)
			outrigger_rams.append(rm)
	else:
		var sp_v := PackedVector3Array()
		var sp_n := PackedVector3Array()
		var sp_c := PackedColorArray()
		_add_taper_box(sp_v, sp_n, sp_c, Vector3(0.0, 0.18, 0.0), Vector3(0.050, 0.16, 0.050), Vector3(0.050, 0.16, 0.050), steel_hi, steel_mid, steel_dark)
		_add_taper_box(sp_v, sp_n, sp_c, Vector3(0.0, 0.01, 0.0), Vector3(0.075, 0.03, 0.075), Vector3(0.075, 0.03, 0.075), org_hi, org_main, steel_blk)
		_add_taper_box(sp_v, sp_n, sp_c, Vector3(0.0, -0.23, 0.0), Vector3(0.010, 0.21, 0.010), Vector3(0.068, 0.21, 0.068), steel_hi, steel_mid, steel_blk)
		var spike_mesh := _finalize_array_mesh(sp_v, sp_n, sp_c)
		for sp_off in spike_offsets:
			var sm := MeshInstance3D.new()
			sm.mesh = spike_mesh
			sm.material_override = gunmetal_mat
			sm.position = Vector3(sp_off.x, 1.02, sp_off.z)
			sm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			body_root.add_child(sm)
			spike_meshes.append(sm)

	return {
		"body_root": body_root,
		"wheel_pivots": wheel_pivots,
		"wheel_spins": wheel_spins,
		"wheel_base_ys": wheel_base_ys,
		"wheel_radius": default_wheel_r,
		"model_idx": model_idx,
		"nozzle_l": nozzle_l,
		"nozzle_r": nozzle_r,
		"spike_meshes": spike_meshes,
		"outrigger_pivots": outrigger_pivots,
		"outrigger_rams": outrigger_rams,
		"boost_flame_l": boost_flame_l,
		"boost_flame_r": boost_flame_r,
		"boost_flame_mat": boost_flame_mat,
		"boost_core_l": boost_core_l,
		"boost_core_r": boost_core_r,
		"boost_core_mat": boost_core_mat,
		"beacon_mat": beacon_mat,
		"brake_mat": brake_mat,
		"hl_lens_mat": hl_lens_mat,
		"headlight_l": headlight_l,
		"headlight_r": headlight_r,
		"roof_spot": roof_spot,
		"door_pivot": door_pivot,
		"door_step_pivot": door_step_pivot,
		"cabinet_pivot": cabinet_pivot,
		"rear_door_l_pivot": rear_door_l_pivot,
		"rear_door_r_pivot": rear_door_r_pivot,
		"steering_wheel_pivot": steering_wheel_pivot,
		"cabin_light": cabin_light,
		"cabin_bulb_mat": cabin_bulb_mat,
		"storage_light": storage_light,
		"storage_bulb_mat": storage_bulb_mat,
		"tex_toggle_entries": tex_toggle_entries,
		"has_interior": has_interior,
		"cockpit_eye": Vector3(0.0, 2.005, -1.515) if is_fusion else Vector3(0.0, 2.085, -2.015),
	}


## Loads the multi-part rover .glb and returns { node_name: Mesh } for every MeshInstance3D in it.
static func _load_rover_glb() -> Dictionary:
	var out: Dictionary = {}
	if not ResourceLoader.exists(ROVER_GLB_PATH):
		return out
	var scene: PackedScene = load(ROVER_GLB_PATH) as PackedScene
	if scene == null:
		return out
	var inst: Node = scene.instantiate()
	var stack: Array[Node] = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			out[String(n.name)] = (n as MeshInstance3D).mesh
		for c in n.get_children():
			stack.append(c)
	inst.free()
	return out


static func _add_glb_part(body_root: Node3D, meshes: Dictionary, part_name: String, mat: Material, shadows: bool) -> void:
	if not meshes.has(part_name):
		return
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = meshes[part_name]
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body_root.add_child(mi)


static func build_kodiak_chassis(
	parent: Node3D,
	p_world: MountainWorld,
	wheel_offsets: Array[Vector3],
	spike_offsets: Array[Vector3],
	wheel_radius: float,
	wheel_width: float,
	nozzle_l: Vector3 = Vector3(-0.52, 1.30, 2.94),
	nozzle_r: Vector3 = Vector3(0.52, 1.30, 2.94)
) -> Dictionary:
	var body_root := Node3D.new()
	body_root.name = "PioneerArmoredRover"
	parent.add_child(body_root)

	# 4 distinct PBR surface materials (all using the shared world curve-fog shader for seamless fog & horizon curve):
	# 1) Satin brushed warm sand-titanium armor  2) Heavy machined dark gunmetal steel
	# 3) Anodized expedition safety-orange metal 4) Deep matte rugged tire rubber
	var armor_mat: Material = p_world.create_shared_prop_material(Color.WHITE, 0.38, 0.54)
	var gunmetal_mat: Material = p_world.create_shared_prop_material(Color.WHITE, 0.30, 0.88)
	var accent_mat: Material = p_world.create_shared_prop_material(Color.WHITE, 0.32, 0.70)
	var tire_mat: Material = p_world.create_shared_prop_material(Color.WHITE, 0.90, 0.04)

	# Pioneer Mk-II 4x4 Low-Slung Armored Expedition Rover (~6.15m long, sleeker width, low fast 2.18m roof)
	# Wheel envelope: x = +-1.30, z = +-1.90, R = 0.78, W = 0.62 -> inner face x = +-0.99, tire top y = 1.56
	# All lower hull panels over |z| > 1.04 stay inside x = +-0.86 below y = 1.66 for zero steering/bounce clipping!
	var a_v := PackedVector3Array()
	var a_n := PackedVector3Array()
	var a_c := PackedColorArray()

	var m_v := PackedVector3Array()
	var m_n := PackedVector3Array()
	var m_c := PackedColorArray()

	var o_v := PackedVector3Array()
	var o_n := PackedVector3Array()
	var o_c := PackedColorArray()

	# True linear-space weathered metal palette (NOT chalky white — warm brushed sand-titanium + gunmetal + safety orange)
	var armor_hi: Color = Color.html("#a49e91").srgb_to_linear()
	var armor_main: Color = Color.html("#8b8579").srgb_to_linear()
	var armor_mid: Color = Color.html("#726d63").srgb_to_linear()
	var armor_dark: Color = Color.html("#59554d").srgb_to_linear()

	var steel_blk: Color = Color.html("#13161b").srgb_to_linear()
	var steel_dark: Color = Color.html("#232830").srgb_to_linear()
	var steel_mid: Color = Color.html("#3c4450").srgb_to_linear()
	var steel_hi: Color = Color.html("#616b78").srgb_to_linear()

	var org_hi: Color = Color.html("#e0681c").srgb_to_linear()
	var org_main: Color = Color.html("#c45212").srgb_to_linear()
	var org_dark: Color = Color.html("#873509").srgb_to_linear()

	# Polished Blender model (assets/models/snow_crawler.glb, built by .ai_notes/tools/build_snow_crawler_hybrid.py).
	# Falls back to the legacy procedural hull below if the .glb is missing.
	var glb_meshes: Dictionary = _load_rover_glb()
	var has_per_corner_wheels: bool = glb_meshes.has("Wheel_FL_Tire")
	var use_glb: bool = glb_meshes.has("Body_Armor") and (glb_meshes.has("Wheel_Tire") or has_per_corner_wheels)
	var has_glb_head: bool = false
	var has_glb_tail: bool = false
	var has_glb_beacon: bool = false

	# Dynamic lighting materials (bound directly to sculpted GLB parts when present, or fallback boxes below)
	var hl_lens_mat := StandardMaterial3D.new()
	hl_lens_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hl_lens_mat.albedo_color = Color(0.28, 0.30, 0.34)

	var beacon_mat := StandardMaterial3D.new()
	beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beacon_mat.albedo_color = Color(0.95, 0.54, 0.14)

	var brake_mat := StandardMaterial3D.new()
	brake_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	brake_mat.albedo_color = Color(0.66, 0.14, 0.10)

	if use_glb:
		_add_glb_part(body_root, glb_meshes, "Body_Armor", armor_mat, true)
		_add_glb_part(body_root, glb_meshes, "Body_Steel", gunmetal_mat, true)
		_add_glb_part(body_root, glb_meshes, "Body_Accent", accent_mat, true)
		if has_per_corner_wheels:
			_add_glb_part(body_root, glb_meshes, "Body_Tire", tire_mat, true)
			var glow_mat_fn := func(col: Color, energy: float) -> StandardMaterial3D:
				var gm := StandardMaterial3D.new()
				gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				gm.albedo_color = col
				gm.emission_enabled = true
				gm.emission = col
				gm.emission_energy_multiplier = energy
				return gm
			_add_glb_part(body_root, glb_meshes, "Body_Glow_Cyan", glow_mat_fn.call(Color(0.18, 0.90, 1.0), 1.7), false)
			_add_glb_part(body_root, glb_meshes, "Body_Glow_Amber", glow_mat_fn.call(Color(1.0, 0.62, 0.14), 1.4), false)
			_add_glb_part(body_root, glb_meshes, "Body_Glow_Warm", glow_mat_fn.call(Color(1.0, 0.74, 0.36), 1.3), false)
			if glb_meshes.has("Body_Glow_Head"):
				_add_glb_part(body_root, glb_meshes, "Body_Glow_Head", hl_lens_mat, false)
				has_glb_head = true
			if glb_meshes.has("Body_Glow_Tail"):
				_add_glb_part(body_root, glb_meshes, "Body_Glow_Tail", brake_mat, false)
				has_glb_tail = true
			if glb_meshes.has("Body_Glow_Beacon"):
				_add_glb_part(body_root, glb_meshes, "Body_Glow_Beacon", beacon_mat, false)
				has_glb_beacon = true
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.14, 0.30, 0.50, 0.34) if has_per_corner_wheels else Color.WHITE
	glass_mat.metallic = 0.72 if has_per_corner_wheels else 0.90
	glass_mat.roughness = 0.06 if has_per_corner_wheels else 0.06
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if has_per_corner_wheels else BaseMaterial3D.TRANSPARENCY_DISABLED
	glass_mat.vertex_color_use_as_albedo = not has_per_corner_wheels
	if use_glb:
		_add_glb_part(body_root, glb_meshes, "Body_Glass", glass_mat, false)
	if not use_glb:
		# =========================================================================
		# 1. HEAVY EXPOSED MECHANICAL UNDERBELLY, SKID PLATES & SUSPENSION (gunmetal)
		# =========================================================================
		# Main central structural frame spine clearing inner wheels (x = +-0.76)
		_add_taper_box(m_v, m_n, m_c, Vector3(0.0, 0.90, 0.04), Vector3(0.68, 0.24, 2.54), Vector3(0.78, 0.24, 2.66), steel_mid, steel_dark, steel_blk)
		# Front angled armored bash skid plate
		_add_taper_box(m_v, m_n, m_c, Vector3(0.0, 0.98, -2.78), Vector3(0.78, 0.16, 0.28), Vector3(0.72, 0.16, 0.20), steel_mid, steel_dark, steel_blk, 0.16)
		# Rear armored diffuser & turbine mount belly
		_add_taper_box(m_v, m_n, m_c, Vector3(0.0, 0.96, 2.74), Vector3(0.84, 0.16, 0.24), Vector3(0.80, 0.16, 0.20), steel_mid, steel_dark, steel_blk, -0.10)
		for dx in [-0.46, -0.16, 0.16, 0.46]:
			_add_taper_box(m_v, m_n, m_c, Vector3(dx, 0.92, 2.94), Vector3(0.025, 0.12, 0.08), Vector3(0.025, 0.12, 0.06), steel_hi, steel_dark, steel_blk)

		# Dense exposed central mechanical bay between front and rear wheels (z = -0.96..+0.96, y = 0.70..1.24)
		_add_taper_box(m_v, m_n, m_c, Vector3(0.0, 0.96, 0.0), Vector3(0.88, 0.24, 0.94), Vector3(0.92, 0.24, 0.96), steel_dark, steel_blk, steel_blk)
		for sx in [-1.0, 1.0]:
			# Armored lower rocker rail & side coolant/hydraulic manifolds
			_add_strut(m_v, m_n, m_c, Vector3(sx * 0.94, 0.76, -0.96), Vector3(sx * 0.94, 0.76, 0.96), 0.055, steel_mid)
			_add_cyl_z(m_v, m_n, m_c, Vector3(sx * 0.93, 0.98, -0.32), 0.085, 1.05, 8, steel_hi, steel_dark)
			_add_cyl_z(m_v, m_n, m_c, Vector3(sx * 0.93, 1.14, 0.28), 0.072, 1.10, 8, steel_mid, steel_dark)
			# Ribbed central radiator / battery modules tucked under side armor
			for rz in [-0.82, -0.44, 0.44, 0.82]:
				_add_taper_box(m_v, m_n, m_c, Vector3(sx * 0.92, 0.96, rz), Vector3(0.06, 0.18, 0.10), Vector3(0.05, 0.18, 0.09), steel_mid, steel_dark, steel_blk)
			# Heavy double-wishbone A-arms & drive axles to all 4 huge wheels
			for wz in [-1.90, 1.90]:
				_add_strut(m_v, m_n, m_c, Vector3(sx * 0.62, 0.78, wz - 0.24), Vector3(sx * 0.98, 0.78, wz), 0.065, steel_mid)
				_add_strut(m_v, m_n, m_c, Vector3(sx * 0.62, 0.78, wz + 0.24), Vector3(sx * 0.98, 0.78, wz), 0.065, steel_mid)
				_add_strut(m_v, m_n, m_c, Vector3(sx * 0.68, 1.10, wz - 0.18), Vector3(sx * 0.98, 0.92, wz), 0.050, steel_dark)
				_add_strut(m_v, m_n, m_c, Vector3(sx * 0.68, 1.10, wz + 0.18), Vector3(sx * 0.98, 0.92, wz), 0.050, steel_dark)
				# Anodized safety-orange coil-over shock absorbers
				_add_strut(o_v, o_n, o_c, Vector3(sx * 0.78, 1.54, wz), Vector3(sx * 0.98, 0.86, wz), 0.055, org_main)

		# =========================================================================
		# 2. AGGRESSIVE LOW-SLUNG ARMORED HULL & MODULAR PLATING (satin warm titanium)
		# =========================================================================
		# 2A. Sleek Forward-Raked Nose Wedge (z = -2.96..-1.92, y = 1.14..1.52, slimmer width +-0.84)
		_add_taper_box(a_v, a_n, a_c, Vector3(0.0, 1.32, -2.44), Vector3(0.84, 0.18, 0.52), Vector3(0.80, 0.18, 0.44), armor_hi, armor_main, armor_dark, 0.14)
		# Recessed gunmetal nose intake grille & armored chin valence
		_add_taper_box(m_v, m_n, m_c, Vector3(0.0, 1.24, -2.96), Vector3(0.76, 0.14, 0.06), Vector3(0.72, 0.14, 0.04), steel_dark, steel_blk, steel_blk)
		_add_taper_box(m_v, m_n, m_c, Vector3(0.0, 1.48, -2.56), Vector3(0.46, 0.04, 0.24), Vector3(0.40, 0.04, 0.20), steel_dark, steel_blk, steel_blk)

		# 2B. Iconic Exposed Orange Tubular Front Push-Bar / Roll-Cage (Ref #5 signature!)
		_add_strut(o_v, o_n, o_c, Vector3(-0.74, 1.16, -3.14), Vector3(0.74, 1.16, -3.14), 0.044, org_hi)
		_add_strut(o_v, o_n, o_c, Vector3(-0.62, 0.90, -3.08), Vector3(0.62, 0.90, -3.08), 0.040, org_main)
		for sx in [-1.0, 1.0]:
			_add_strut(o_v, o_n, o_c, Vector3(sx * 0.74, 1.16, -3.14), Vector3(sx * 0.82, 1.28, -2.86), 0.040, org_main)
			_add_strut(o_v, o_n, o_c, Vector3(sx * 0.62, 0.90, -3.08), Vector3(sx * 0.74, 1.16, -3.14), 0.038, org_hi)
			_add_strut(o_v, o_n, o_c, Vector3(sx * 0.62, 0.90, -3.08), Vector3(sx * 0.68, 0.94, -2.72), 0.038, org_dark)

		# 2C. Low Fast-Raked Cockpit Crown & Armored Brow (z = -2.02..-0.96, y = 1.98..2.18)
		_add_taper_box(a_v, a_n, a_c, Vector3(0.0, 2.08, -1.42), Vector3(0.90, 0.10, 0.54), Vector3(0.76, 0.10, 0.46), armor_hi, armor_main, armor_mid, 0.10)
		# Heavy armored gunmetal windshield exoskeleton (raked A-pillars, central blast mullion, visor brow)
		_add_strut(m_v, m_n, m_c, Vector3(0.0, 1.48, -2.70), Vector3(0.0, 2.08, -1.92), 0.055, steel_dark)
		_add_taper_box(m_v, m_n, m_c, Vector3(0.0, 2.08, -1.96), Vector3(0.86, 0.055, 0.12), Vector3(0.78, 0.055, 0.08), steel_mid, steel_dark, steel_blk)
		for sx in [-1.0, 1.0]:
			_add_strut(m_v, m_n, m_c, Vector3(sx * 0.80, 1.48, -2.68), Vector3(sx * 0.82, 2.08, -1.90), 0.058, steel_dark)
			_add_strut(m_v, m_n, m_c, Vector3(sx * 0.92, 1.42, -1.24), Vector3(sx * 0.88, 2.08, -1.16), 0.062, steel_mid)
			# Lower armored cockpit side sill clearing front tire (x = +-0.86)
			_add_taper_box(a_v, a_n, a_c, Vector3(sx * 0.84, 1.38, -1.66), Vector3(0.08, 0.18, 0.56), Vector3(0.06, 0.18, 0.52), armor_main, armor_mid, armor_dark)
			# Angled safety-orange forward nose cheek plate (Ref #5!)
			_add_taper_box(o_v, o_n, o_c, Vector3(sx * 0.88, 1.34, -2.14), Vector3(0.04, 0.10, 0.24), Vector3(0.04, 0.10, 0.18), org_hi, org_main, org_dark, 0.06)

		# 2D. Forward Armored Tech Module (z = -1.12..-0.08, y = 1.24..2.18, drops low between axles!)
		_add_taper_box(a_v, a_n, a_c, Vector3(0.0, 1.62, -0.60), Vector3(1.00, 0.38, 0.52), Vector3(1.02, 0.38, 0.52), armor_main, armor_main, armor_dark)
		_add_taper_box(a_v, a_n, a_c, Vector3(0.0, 2.08, -0.60), Vector3(1.02, 0.10, 0.52), Vector3(0.80, 0.10, 0.50), armor_hi, armor_main, armor_mid)
		for sx in [-1.0, 1.0]:
			# Stepped layered side armor plate + recessed dark cooling grille
			_add_taper_box(a_v, a_n, a_c, Vector3(sx * 1.04, 1.66, -0.60), Vector3(0.045, 0.28, 0.42), Vector3(0.035, 0.28, 0.38), armor_hi, armor_main, armor_mid)
			_add_taper_box(m_v, m_n, m_c, Vector3(sx * 1.07, 1.78, -0.58), Vector3(0.025, 0.08, 0.22), Vector3(0.025, 0.08, 0.20), steel_dark, steel_blk, steel_blk)
			# Orange armor trim bar on forward module
			_add_taper_box(o_v, o_n, o_c, Vector3(sx * 1.07, 1.48, -0.60), Vector3(0.025, 0.055, 0.36), Vector3(0.025, 0.055, 0.34), org_hi, org_main, org_dark)

		# 2E. Iconic Central Vertical Armored Airlock Bulkhead Spine (Ref #5 centerpiece! z = -0.08..+0.54)
		_add_taper_box(m_v, m_n, m_c, Vector3(0.0, 1.52, 0.23), Vector3(1.00, 0.66, 0.32), Vector3(0.96, 0.66, 0.32), steel_mid, steel_dark, steel_blk)
		_add_taper_box(a_v, a_n, a_c, Vector3(0.0, 1.54, 0.23), Vector3(1.06, 0.56, 0.24), Vector3(1.04, 0.56, 0.24), armor_hi, armor_main, armor_mid)
		_add_taper_box(a_v, a_n, a_c, Vector3(0.0, 2.10, 0.23), Vector3(1.04, 0.10, 0.30), Vector3(0.82, 0.10, 0.28), armor_hi, armor_main, armor_mid)
		for sx in [-1.0, 1.0]:
			# Vertical gunmetal door seam frames & grab handles on central bulkhead
			_add_strut(m_v, m_n, m_c, Vector3(sx * 1.08, 1.06, 0.02), Vector3(sx * 1.08, 1.98, 0.02), 0.028, steel_dark)
			_add_strut(m_v, m_n, m_c, Vector3(sx * 1.08, 1.06, 0.44), Vector3(sx * 1.08, 1.98, 0.44), 0.028, steel_dark)
			_add_taper_box(m_v, m_n, m_c, Vector3(sx * 1.08, 1.38, 0.23), Vector3(0.03, 0.06, 0.16), Vector3(0.03, 0.06, 0.14), steel_hi, steel_dark, steel_blk)

		# 2F. Long Sleek Rear Armored Habitat & Engine Bay (z = +0.54..+2.86, fast low-slung rear profile!)
		# Inner narrow core clearing rear tires (x = +-0.86, y = 1.14..1.68)
		_add_taper_box(m_v, m_n, m_c, Vector3(0.0, 1.40, 1.70), Vector3(0.84, 0.26, 1.14), Vector3(0.86, 0.26, 1.14), steel_mid, steel_dark, steel_blk)
		# Upper armored hull riding sleekly over the rear wheel arches (y = 1.66..2.02)
		_add_taper_box(a_v, a_n, a_c, Vector3(0.0, 1.84, 1.66), Vector3(1.02, 0.18, 1.12), Vector3(1.00, 0.18, 1.08), armor_main, armor_main, armor_dark)
		# Fastback beveled armored roof crown (y = 2.02..2.18, tapered rear edge!)
		_add_taper_box(a_v, a_n, a_c, Vector3(0.0, 2.10, 1.62), Vector3(1.00, 0.09, 1.08), Vector3(0.78, 0.09, 0.94), armor_hi, armor_main, armor_mid, -0.06)
		# Beveled rear tail armor fascia (z = +2.68..+2.90)
		_add_taper_box(a_v, a_n, a_c, Vector3(0.0, 1.68, 2.74), Vector3(0.86, 0.34, 0.14), Vector3(0.76, 0.34, 0.08), armor_main, armor_mid, armor_dark, -0.08)

		for sx in [-1.0, 1.0]:
			# Layered rear side armor cheek plates (above rear tire top y = 1.56!)
			_add_taper_box(a_v, a_n, a_c, Vector3(sx * 1.04, 1.84, 1.64), Vector3(0.04, 0.16, 0.98), Vector3(0.03, 0.16, 0.90), armor_hi, armor_main, armor_mid)
			# Bold Ref #5 safety-orange horizontal stripe along rear armored flank
			_add_taper_box(o_v, o_n, o_c, Vector3(sx * 1.07, 1.72, 1.64), Vector3(0.025, 0.055, 0.94), Vector3(0.025, 0.055, 0.88), org_hi, org_main, org_dark)
			# Dark recessed rear flank louver vents & armored latches
			_add_taper_box(m_v, m_n, m_c, Vector3(sx * 1.07, 1.90, 2.16), Vector3(0.025, 0.07, 0.28), Vector3(0.025, 0.07, 0.26), steel_dark, steel_blk, steel_blk)
			_add_taper_box(m_v, m_n, m_c, Vector3(sx * 1.07, 1.86, 1.12), Vector3(0.035, 0.12, 0.08), Vector3(0.030, 0.12, 0.06), steel_hi, steel_dark, steel_blk)

		# =========================================================================
		# 3. TIGHT ANGULAR ARMORED WHEEL-ARCH FENDER SHROUDS (clearing y = 1.56 tires!)
		# =========================================================================
		for sx in [-1.0, 1.0]:
			for wz in [-1.90, 1.90]:
				# Main top chamfered fender brow cleanly above tire top (y = 1.70..1.80)
				_add_taper_box(m_v, m_n, m_c, Vector3(sx * 1.24, 1.74, wz), Vector3(0.32, 0.055, 0.56), Vector3(0.26, 0.055, 0.44), steel_mid, steel_dark, steel_blk)
				# Angled front & rear armored mud-guard wings wrapping wheel arc cleanly
				_add_strut(m_v, m_n, m_c, Vector3(sx * 1.22, 1.72, wz - 0.48), Vector3(sx * 1.22, 1.46, wz - 0.80), 0.052, steel_dark)
				_add_strut(m_v, m_n, m_c, Vector3(sx * 1.22, 1.72, wz + 0.48), Vector3(sx * 1.22, 1.46, wz + 0.80), 0.052, steel_dark)

		# =========================================================================
		# 4. REAR SERVICE AIRLOCK & INTEGRATED TWIN JET TURBINES (100% FX-ALIGNED!)
		# =========================================================================
		# Recessed dark armored rear hatch panel
		_add_taper_box(m_v, m_n, m_c, Vector3(0.0, 1.78, 2.86), Vector3(0.46, 0.26, 0.05), Vector3(0.42, 0.26, 0.04), steel_mid, steel_dark, steel_blk)
		_add_taper_box(m_v, m_n, m_c, Vector3(0.0, 1.78, 2.90), Vector3(0.28, 0.16, 0.03), Vector3(0.26, 0.16, 0.03), steel_dark, steel_blk, steel_blk)
		_add_strut(o_v, o_n, o_c, Vector3(-0.44, 2.02, 2.86), Vector3(0.44, 2.02, 2.86), 0.028, org_hi)

		# Twin heavy machined jet turbine pods centered EXACTLY at nozzle_l & nozzle_r!
		for nz in [nozzle_l, nozzle_r]:
			# Outer armored turbine cowling barrel ending cleanly at nz.z
			_add_cyl_z(m_v, m_n, m_c, Vector3(nz.x, nz.y, nz.z - 0.22), 0.21, 0.44, 12, steel_mid, steel_blk)
			# Anodized safety-orange heat-shroud ring around nozzle throat
			_add_cyl_z(o_v, o_n, o_c, Vector3(nz.x, nz.y, nz.z - 0.06), 0.225, 0.08, 12, org_main, org_dark)
			# Inner dark recessed exhaust lip flush with nz.z
			_add_cyl_z(m_v, m_n, m_c, Vector3(nz.x, nz.y, nz.z - 0.01), 0.16, 0.04, 10, steel_hi, steel_blk)

		# =========================================================================
		# 5. COMPLEX LOW-PROFILE TACTICAL ROOF EQUIPMENT DECK (y = 2.18..2.48)
		# =========================================================================
		# Central circular armored docking/sensor turret ring (Ref #5 signature!)
		_add_cyl_y(m_v, m_n, m_c, Vector3(0.0, 2.28, 0.24), 0.42, 0.36, 0.18, 14, steel_mid, steel_dark)
		_add_cyl_y(o_v, o_n, o_c, Vector3(0.0, 2.22, 0.24), 0.44, 0.43, 0.045, 14, org_main, org_dark)
		_add_cyl_y(m_v, m_n, m_c, Vector3(0.0, 2.40, 0.24), 0.24, 0.20, 0.08, 12, steel_hi, steel_dark)
		# Compact side optical / comms drum mounted right behind turret ring
		_add_cyl_x(m_v, m_n, m_c, Vector3(-0.34, 2.34, 0.82), 0.14, 0.24, 10, steel_mid, steel_hi, false)
		# Forward low-profile armored LIDAR / sensor pod over cockpit
		_add_taper_box(m_v, m_n, m_c, Vector3(-0.28, 2.24, -1.22), Vector3(0.24, 0.08, 0.26), Vector3(0.20, 0.08, 0.22), steel_hi, steel_dark, steel_blk)
		_add_taper_box(a_v, a_n, a_c, Vector3(0.32, 2.22, -0.78), Vector3(0.26, 0.06, 0.34), Vector3(0.22, 0.06, 0.30), armor_hi, armor_mid, armor_dark)
		# Rear low-profile thermal radiator louver deck & armored stowage ribs
		_add_taper_box(m_v, m_n, m_c, Vector3(0.0, 2.24, 1.56), Vector3(0.56, 0.075, 0.72), Vector3(0.50, 0.075, 0.66), steel_dark, steel_blk, steel_blk)
		for rx in [-0.36, -0.12, 0.12, 0.36]:
			_add_taper_box(m_v, m_n, m_c, Vector3(rx, 2.32, 1.56), Vector3(0.045, 0.025, 0.60), Vector3(0.040, 0.025, 0.56), steel_hi, steel_mid, steel_dark)
		# Sleek low-slung side roof rails & swept-back tactical antennas (angled back for fast aero silhouette!)
		for sx in [-1.0, 1.0]:
			_add_strut(m_v, m_n, m_c, Vector3(sx * 0.72, 2.24, -0.96), Vector3(sx * 0.72, 2.24, 2.36), 0.026, steel_mid)
			_add_strut(o_v, o_n, o_c, Vector3(sx * 0.72, 2.26, 1.24), Vector3(sx * 0.72, 2.26, 2.22), 0.030, org_main)
		# Swept-back tactical comms whip antennas (angled backward!)
		_add_strut(m_v, m_n, m_c, Vector3(0.68, 2.22, 2.18), Vector3(0.76, 3.22, 2.66), 0.016, steel_hi)
		_add_strut(m_v, m_n, m_c, Vector3(-0.68, 2.22, 2.28), Vector3(-0.74, 2.94, 2.62), 0.014, steel_mid)
		_add_strut(m_v, m_n, m_c, Vector3(-0.56, 2.22, -0.68), Vector3(-0.62, 2.78, -0.34), 0.014, steel_mid)

		# =========================================================================
		# 6. ARMORED HYDRAULIC GROUND-SPIKE HOUSINGS (mid-bay between axles!)
		# =========================================================================
		for sp_off in spike_offsets:
			_add_taper_box(m_v, m_n, m_c, Vector3(sp_off.x, 1.08, sp_off.z), Vector3(0.10, 0.24, 0.10), Vector3(0.095, 0.24, 0.095), steel_mid, steel_dark, steel_blk)
			_add_taper_box(o_v, o_n, o_c, Vector3(sp_off.x, 0.85, sp_off.z), Vector3(0.12, 0.035, 0.12), Vector3(0.115, 0.035, 0.115), org_hi, org_main, org_dark)

		# Finalize the 3 metallic chassis surface meshes
		var armor_inst := MeshInstance3D.new()
		armor_inst.mesh = _finalize_array_mesh(a_v, a_n, a_c)
		armor_inst.material_override = armor_mat
		armor_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		body_root.add_child(armor_inst)

		var gunmetal_inst := MeshInstance3D.new()
		gunmetal_inst.mesh = _finalize_array_mesh(m_v, m_n, m_c)
		gunmetal_inst.material_override = gunmetal_mat
		gunmetal_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		body_root.add_child(gunmetal_inst)

		var accent_inst := MeshInstance3D.new()
		accent_inst.mesh = _finalize_array_mesh(o_v, o_n, o_c)
		accent_inst.material_override = accent_mat
		accent_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		body_root.add_child(accent_inst)

		# =========================================================================
		# 7. STEALTH REFLECTIVE RAKED COCKPIT CANOPY & ARMORED SLIT VIEWPORTS
		# =========================================================================
		var g_v := PackedVector3Array()
		var g_n := PackedVector3Array()
		var g_c := PackedColorArray()
		var glass_hi: Color = Color.html("#284359").srgb_to_linear()
		var glass_mid: Color = Color.html("#152533").srgb_to_linear()
		var glass_edge: Color = Color.html("#0a121a").srgb_to_linear()
		# Steeply raked twin-pane panoramic forward windscreen (seated watertight into nose hood & brow!)
		_add_taper_box(g_v, g_n, g_c, Vector3(0.0, 1.77, -2.54), Vector3(0.79, 0.29, 0.10), Vector3(0.79, 0.29, 0.08), glass_hi, glass_mid, glass_edge, 0.74)
		# Angular side cockpit wraparound glass
		_add_taper_box(g_v, g_n, g_c, Vector3(0.0, 1.76, -1.68), Vector3(0.86, 0.27, 0.46), Vector3(0.82, 0.27, 0.36), glass_hi, glass_mid, glass_edge, 0.18)
		# Narrow tactical armored side observation slits on habitat flanks (not giant bus windows!)
		for sx in [-1.0, 1.0]:
			_add_taper_box(g_v, g_n, g_c, Vector3(sx * 1.06, 1.94, 1.04), Vector3(0.025, 0.065, 0.22), Vector3(0.025, 0.065, 0.20), glass_hi, glass_mid, glass_edge)
			_add_taper_box(g_v, g_n, g_c, Vector3(sx * 1.06, 1.94, 1.62), Vector3(0.025, 0.065, 0.22), Vector3(0.025, 0.065, 0.20), glass_hi, glass_mid, glass_edge)

		var glass_inst := MeshInstance3D.new()
		glass_inst.mesh = _finalize_array_mesh(g_v, g_n, g_c)
		glass_inst.material_override = glass_mat
		glass_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body_root.add_child(glass_inst)

	# =========================================================================
	# 8. QUAD NOSE HEADLIGHTS, SLEEK ROOF LIGHTBAR, BRAKE STRIPS & AMBER BEACON
	#    (Skipped when sculpted GLB parts already exist & are bound to dynamic mats)
	# =========================================================================
	if not has_glb_head:
		var hl_mesh := BoxMesh.new()
		hl_mesh.size = Vector3(0.28, 0.08, 0.06)
		for hx in [-0.54, 0.54]:
			var lens := MeshInstance3D.new()
			lens.mesh = hl_mesh
			lens.material_override = hl_lens_mat
			lens.position = Vector3(hx, 1.35, -3.04) if use_glb else Vector3(hx, 1.32, -2.97)
			body_root.add_child(lens)

		var roof_pod_mesh := BoxMesh.new()
		roof_pod_mesh.size = Vector3(1.04, 0.065, 0.05) if use_glb else Vector3(1.12, 0.075, 0.08)
		var roof_pod := MeshInstance3D.new()
		roof_pod.mesh = roof_pod_mesh
		roof_pod.material_override = hl_lens_mat
		roof_pod.position = Vector3(0.0, 2.235, -1.705) if use_glb else Vector3(0.0, 2.13, -1.99)
		body_root.add_child(roof_pod)

	if not has_glb_beacon:
		var beacon_mesh := CylinderMesh.new()
		beacon_mesh.top_radius = 0.06
		beacon_mesh.bottom_radius = 0.075
		beacon_mesh.height = 0.11
		beacon_mesh.radial_segments = 10
		var beacon := MeshInstance3D.new()
		beacon.mesh = beacon_mesh
		beacon.material_override = beacon_mat
		beacon.position = Vector3(0.46, 2.28, 2.22)
		body_root.add_child(beacon)

	var headlight_l: SpotLight3D = _make_headlight(Vector3(-0.52, 1.14, -2.99) if has_glb_head else Vector3(-0.52, 1.34, -3.02), 82.0, 58.0, -7.0)
	var headlight_r: SpotLight3D = _make_headlight(Vector3(0.52, 1.14, -2.99) if has_glb_head else Vector3(0.52, 1.34, -3.02), 82.0, 58.0, -7.0)
	var roof_spot: SpotLight3D = _make_headlight(Vector3(0.0, 2.25, -1.46) if has_glb_head else Vector3(0.0, 2.16, -2.06), 100.0, 68.0, -9.0)
	headlight_l.light_energy = 0.0
	headlight_r.light_energy = 0.0
	roof_spot.light_energy = 0.0
	body_root.add_child(headlight_l)
	body_root.add_child(headlight_r)
	body_root.add_child(roof_spot)

	# Sleek horizontal LED tail/brake light bars
	if not has_glb_tail:
		var bl_mesh := BoxMesh.new()
		bl_mesh.size = Vector3(0.28, 0.09, 0.05)
		for bx in [-0.66, 0.66]:
			var tl := MeshInstance3D.new()
			tl.mesh = bl_mesh
			tl.material_override = brake_mat
			tl.position = Vector3(bx, 1.78, 2.925) if use_glb else Vector3(bx, 1.76, 2.88)
			body_root.add_child(tl)

	# =========================================================================
	# 9. MASSIVE 4x4 DEEP-LUGGED OFF-ROAD WHEELS WITH ORANGE MACHINED HUBS (Ref #5!)
	# =========================================================================
	# Rubber tire carcass (matte rubber)
	var wt_v := PackedVector3Array()
	var wt_n := PackedVector3Array()
	var wt_c := PackedColorArray()
	_add_cyl_x(wt_v, wt_n, wt_c, Vector3.ZERO, wheel_radius, wheel_width, 20, Color.html("#13161a").srgb_to_linear(), Color.html("#1d2128").srgb_to_linear(), true)
	var tire_mesh: Mesh = _finalize_array_mesh(wt_v, wt_n, wt_c)

	# Dark machined gunmetal inner beadlock rim + cross-spoke lock bar
	var wr_v := PackedVector3Array()
	var wr_n := PackedVector3Array()
	var wr_c := PackedColorArray()
	_add_cyl_x(wr_v, wr_n, wr_c, Vector3.ZERO, wheel_radius * 0.57, wheel_width + 0.025, 16, steel_mid, steel_dark, false)
	# Diagonal mechanical lock bar across face of hubcap (Ref #5 wheel signature!)
	_add_strut(wr_v, wr_n, wr_c, Vector3(-(wheel_width * 0.5 + 0.045), -0.14, -0.14), Vector3(-(wheel_width * 0.5 + 0.045), 0.14, 0.14), 0.032, steel_blk)
	_add_strut(wr_v, wr_n, wr_c, Vector3(wheel_width * 0.5 + 0.045, -0.14, -0.14), Vector3(wheel_width * 0.5 + 0.045, 0.14, 0.14), 0.032, steel_blk)
	var rim_mesh: Mesh = _finalize_array_mesh(wr_v, wr_n, wr_c)

	# Iconic solid recessed safety-orange machined wheel hub (Ref #5!)
	var wh_v := PackedVector3Array()
	var wh_n := PackedVector3Array()
	var wh_c := PackedColorArray()
	_add_cyl_x(wh_v, wh_n, wh_c, Vector3.ZERO, wheel_radius * 0.43, wheel_width + 0.055, 14, org_hi, org_main, false)
	var hub_mesh: Mesh = _finalize_array_mesh(wh_v, wh_n, wh_c)
	if use_glb and not has_per_corner_wheels:
		# Beveled lugged tire, beadlock rim + bolts + lock bar, and orange hub from the Blender model
		tire_mesh = glb_meshes["Wheel_Tire"]
		rim_mesh = glb_meshes.get("Wheel_Rim", rim_mesh)
		hub_mesh = glb_meshes.get("Wheel_Hub", hub_mesh)

	# Exact 1:1 Godot-coordinate corner order matching WHEEL_OFFSETS [0:FL, 1:FR, 2:RL, 3:RR]
	var corner_wheel_keys := ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]
	var wheel_glow_mat := StandardMaterial3D.new()
	wheel_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wheel_glow_mat.albedo_color = Color(1.0, 0.72, 0.16)
	var wheel_pivots: Array[Node3D] = []
	var wheel_spins: Array[Node3D] = []
	for i in wheel_offsets.size():
		var piv := Node3D.new()
		piv.position = wheel_offsets[i] + Vector3(0.0, wheel_radius, 0.0)
		parent.add_child(piv)
		var spin_node := Node3D.new()
		piv.add_child(spin_node)

		if has_per_corner_wheels and i < corner_wheel_keys.size():
			var wk: String = corner_wheel_keys[i]
			_add_glb_part(spin_node, glb_meshes, wk + "_Tire", tire_mat, true)
			_add_glb_part(spin_node, glb_meshes, wk + "_Rim", gunmetal_mat, false)
			_add_glb_part(spin_node, glb_meshes, wk + "_Hub", accent_mat, false)
			if glb_meshes.has(wk + "_Glow"):
				_add_glb_part(spin_node, glb_meshes, wk + "_Glow", wheel_glow_mat, false)
			wheel_pivots.append(piv)
			wheel_spins.append(spin_node)
			continue

		var wi_tire := MeshInstance3D.new()
		wi_tire.mesh = tire_mesh
		wi_tire.material_override = tire_mat
		wi_tire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		spin_node.add_child(wi_tire)

		var wi_rim := MeshInstance3D.new()
		wi_rim.mesh = rim_mesh
		wi_rim.material_override = gunmetal_mat
		wi_rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spin_node.add_child(wi_rim)

		var wi_hub := MeshInstance3D.new()
		wi_hub.mesh = hub_mesh
		wi_hub.material_override = accent_mat
		wi_hub.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spin_node.add_child(wi_hub)

		wheel_pivots.append(piv)
		wheel_spins.append(spin_node)

	# =========================================================================
	# 10. REAR JET TURBINE EXHAUST FLAMES (EXACTLY CENTERED ON NOZZLE_L / R)
	# =========================================================================
	var boost_mesh: ArrayMesh = _make_soft_jet_plume_mesh(0.36, 0.34, 0.42, 0.38, 1.50, 12)
	var fl_sh_orig: Shader = load("res://scripts/shaders/thruster_flame.gdshader") as Shader
	var boost_flame_mat: Material = null
	if fl_sh_orig != null:
		var sh_orig := ShaderMaterial.new()
		sh_orig.shader = fl_sh_orig
		sh_orig.set_shader_parameter("u_intensity", 0.0)
		sh_orig.set_shader_parameter("u_overdrive", 0.0)
		boost_flame_mat = sh_orig
	else:
		var fb_orig := StandardMaterial3D.new()
		fb_orig.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fb_orig.disable_fog = true
		fb_orig.albedo_color = Color(0.98, 0.54, 0.08, 1.0)
		boost_flame_mat = fb_orig

	var boost_flame_l := MeshInstance3D.new()
	boost_flame_l.mesh = boost_mesh
	boost_flame_l.material_override = boost_flame_mat
	boost_flame_l.position = nozzle_l
	boost_flame_l.set_instance_shader_parameter("u_nozzle_seed", 0.0)
	boost_flame_l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	boost_flame_l.visible = false
	var boost_flame_r := MeshInstance3D.new()
	boost_flame_r.mesh = boost_mesh
	boost_flame_r.material_override = boost_flame_mat
	boost_flame_r.position = nozzle_r
	boost_flame_r.rotation.z = 2.094
	boost_flame_r.set_instance_shader_parameter("u_nozzle_seed", 3.718)
	boost_flame_r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	boost_flame_r.visible = false
	body_root.add_child(boost_flame_l)
	body_root.add_child(boost_flame_r)

	# =========================================================================
	# 11. ANIMATED HYDRAULIC GROUND-ANCHOR SPIKES (retracted tip at y = +0.58m!)
	# =========================================================================
	var sp_v := PackedVector3Array()
	var sp_n := PackedVector3Array()
	var sp_c := PackedColorArray()
	# Upper steel hydraulic rod (y = +0.02..+0.34)
	_add_taper_box(sp_v, sp_n, sp_c, Vector3(0.0, 0.18, 0.0), Vector3(0.050, 0.16, 0.050), Vector3(0.050, 0.16, 0.050), steel_hi, steel_mid, steel_dark)
	# Machined collar ring (y = -0.02..+0.04)
	_add_taper_box(sp_v, sp_n, sp_c, Vector3(0.0, 0.01, 0.0), Vector3(0.075, 0.03, 0.075), Vector3(0.075, 0.03, 0.075), org_hi, org_main, steel_blk)
	# Forged tapered ice/rock spike tip (y = -0.02..-0.44 -> tip at local y = -0.44!)
	_add_taper_box(sp_v, sp_n, sp_c, Vector3(0.0, -0.23, 0.0), Vector3(0.010, 0.21, 0.010), Vector3(0.068, 0.21, 0.068), steel_hi, steel_mid, steel_blk)
	var spike_mesh := _finalize_array_mesh(sp_v, sp_n, sp_c)
	var spike_meshes: Array[MeshInstance3D] = []
	for sp_off in spike_offsets:
		var sm := MeshInstance3D.new()
		sm.mesh = spike_mesh
		sm.material_override = gunmetal_mat
		sm.position = Vector3(sp_off.x, 1.02, sp_off.z)
		sm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		body_root.add_child(sm)
		spike_meshes.append(sm)

	return {
		"body_root": body_root,
		"wheel_pivots": wheel_pivots,
		"wheel_spins": wheel_spins,
		"spike_meshes": spike_meshes,
		"boost_flame_l": boost_flame_l,
		"boost_flame_r": boost_flame_r,
		"boost_flame_mat": boost_flame_mat,
		"beacon_mat": beacon_mat,
		"brake_mat": brake_mat,
		"hl_lens_mat": hl_lens_mat,
		"headlight_l": headlight_l,
		"headlight_r": headlight_r,
		"roof_spot": roof_spot,
	}
