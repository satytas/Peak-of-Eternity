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


static func _make_flame_cone(mesh_ref: CylinderMesh, mat: StandardMaterial3D, local_pos: Vector3, rot_deg: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh_ref
	mi.material_override = mat
	mi.position = local_pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	return mi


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

	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color.WHITE
	glass_mat.metallic = 0.90
	glass_mat.roughness = 0.06
	glass_mat.vertex_color_use_as_albedo = true
	var glass_inst := MeshInstance3D.new()
	glass_inst.mesh = _finalize_array_mesh(g_v, g_n, g_c)
	glass_inst.material_override = glass_mat
	glass_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body_root.add_child(glass_inst)

	# =========================================================================
	# 8. QUAD NOSE HEADLIGHTS, SLEEK ROOF LIGHTBAR, BRAKE STRIPS & AMBER BEACON
	# =========================================================================
	var hl_mesh := BoxMesh.new()
	hl_mesh.size = Vector3(0.28, 0.08, 0.06)
	var hl_lens_mat := StandardMaterial3D.new()
	hl_lens_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hl_lens_mat.albedo_color = Color(0.28, 0.30, 0.34)
	for hx in [-0.52, 0.52]:
		var lens := MeshInstance3D.new()
		lens.mesh = hl_mesh
		lens.material_override = hl_lens_mat
		lens.position = Vector3(hx, 1.32, -2.97)
		body_root.add_child(lens)

	var roof_pod_mesh := BoxMesh.new()
	roof_pod_mesh.size = Vector3(1.12, 0.075, 0.08)
	var roof_pod := MeshInstance3D.new()
	roof_pod.mesh = roof_pod_mesh
	roof_pod.material_override = hl_lens_mat
	roof_pod.position = Vector3(0.0, 2.13, -1.99)
	body_root.add_child(roof_pod)

	var beacon_mesh := CylinderMesh.new()
	beacon_mesh.top_radius = 0.06
	beacon_mesh.bottom_radius = 0.075
	beacon_mesh.height = 0.11
	beacon_mesh.radial_segments = 10
	var beacon_mat := StandardMaterial3D.new()
	beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beacon_mat.albedo_color = Color(0.95, 0.54, 0.14)
	var beacon := MeshInstance3D.new()
	beacon.mesh = beacon_mesh
	beacon.material_override = beacon_mat
	beacon.position = Vector3(0.46, 2.28, 2.22)
	body_root.add_child(beacon)

	var headlight_l: SpotLight3D = _make_headlight(Vector3(-0.52, 1.34, -3.02), 82.0, 58.0, -7.0)
	var headlight_r: SpotLight3D = _make_headlight(Vector3(0.52, 1.34, -3.02), 82.0, 58.0, -7.0)
	var roof_spot: SpotLight3D = _make_headlight(Vector3(0.0, 2.16, -2.06), 100.0, 68.0, -9.0)
	headlight_l.light_energy = 0.0
	headlight_r.light_energy = 0.0
	roof_spot.light_energy = 0.0
	body_root.add_child(headlight_l)
	body_root.add_child(headlight_r)
	body_root.add_child(roof_spot)

	# Sleek horizontal LED tail/brake light bars
	var bl_mesh := BoxMesh.new()
	bl_mesh.size = Vector3(0.28, 0.09, 0.05)
	var brake_mat := StandardMaterial3D.new()
	brake_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	brake_mat.albedo_color = Color(0.66, 0.14, 0.10)
	for bx in [-0.66, 0.66]:
		var tl := MeshInstance3D.new()
		tl.mesh = bl_mesh
		tl.material_override = brake_mat
		tl.position = Vector3(bx, 1.76, 2.88)
		body_root.add_child(tl)

	# =========================================================================
	# 9. MASSIVE 4x4 DEEP-LUGGED OFF-ROAD WHEELS WITH ORANGE MACHINED HUBS (Ref #5!)
	# =========================================================================
	# Rubber tire carcass (matte rubber)
	var wt_v := PackedVector3Array()
	var wt_n := PackedVector3Array()
	var wt_c := PackedColorArray()
	_add_cyl_x(wt_v, wt_n, wt_c, Vector3.ZERO, wheel_radius, wheel_width, 20, Color.html("#13161a").srgb_to_linear(), Color.html("#1d2128").srgb_to_linear(), true)
	var tire_mesh := _finalize_array_mesh(wt_v, wt_n, wt_c)

	# Dark machined gunmetal inner beadlock rim + cross-spoke lock bar
	var wr_v := PackedVector3Array()
	var wr_n := PackedVector3Array()
	var wr_c := PackedColorArray()
	_add_cyl_x(wr_v, wr_n, wr_c, Vector3.ZERO, wheel_radius * 0.57, wheel_width + 0.025, 16, steel_mid, steel_dark, false)
	# Diagonal mechanical lock bar across face of hubcap (Ref #5 wheel signature!)
	_add_strut(wr_v, wr_n, wr_c, Vector3(-(wheel_width * 0.5 + 0.045), -0.14, -0.14), Vector3(-(wheel_width * 0.5 + 0.045), 0.14, 0.14), 0.032, steel_blk)
	_add_strut(wr_v, wr_n, wr_c, Vector3(wheel_width * 0.5 + 0.045, -0.14, -0.14), Vector3(wheel_width * 0.5 + 0.045, 0.14, 0.14), 0.032, steel_blk)
	var rim_mesh := _finalize_array_mesh(wr_v, wr_n, wr_c)

	# Iconic solid recessed safety-orange machined wheel hub (Ref #5!)
	var wh_v := PackedVector3Array()
	var wh_n := PackedVector3Array()
	var wh_c := PackedColorArray()
	_add_cyl_x(wh_v, wh_n, wh_c, Vector3.ZERO, wheel_radius * 0.43, wheel_width + 0.055, 14, org_hi, org_main, false)
	var hub_mesh := _finalize_array_mesh(wh_v, wh_n, wh_c)

	var wheel_pivots: Array[Node3D] = []
	var wheel_spins: Array[Node3D] = []
	for i in wheel_offsets.size():
		var piv := Node3D.new()
		piv.position = wheel_offsets[i] + Vector3(0.0, wheel_radius, 0.0)
		parent.add_child(piv)
		var spin_node := Node3D.new()
		piv.add_child(spin_node)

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
	var boost_mesh := CylinderMesh.new()
	boost_mesh.top_radius = 0.02
	boost_mesh.bottom_radius = 0.145
	boost_mesh.height = 0.90
	boost_mesh.radial_segments = 10

	var boost_flame_mat := StandardMaterial3D.new()
	boost_flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	boost_flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	boost_flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	boost_flame_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	boost_flame_mat.disable_fog = true
	boost_flame_mat.albedo_color = Color(0.96, 0.68, 0.34, 0.0)

	var boost_flame_l: MeshInstance3D = _make_flame_cone(boost_mesh, boost_flame_mat, nozzle_l + Vector3(0.0, 0.0, 0.42), Vector3(90.0, 0.0, 0.0))
	var boost_flame_r: MeshInstance3D = _make_flame_cone(boost_mesh, boost_flame_mat, nozzle_r + Vector3(0.0, 0.0, 0.42), Vector3(90.0, 0.0, 0.0))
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
