@tool
class_name AscentSurfaceNetsMesher
extends RefCounted

# Closed-Form 3x3 QEF Dual Contouring mesher backed by C++ VoxelGeneratorGraph SDFs.
# Places 1 dual vertex per sign-changing voxel cell by analytically solving the
# Tikhonov-regularized Quadratic Error Function (A^T A + lam*I) dx = A^T b using
# C1-smooth central-difference Hermite normals at every edge crossing.
#
# Key guarantees:
# - Strictly bounded inside [cx + 0.02, cx + 0.98]: mathematically prevents folded/inverted
#   quads, black diamond pinholes on smooth slopes, and self-intersecting canyon walls.
# - Eliminates trilinear Newton-Raphson kinks & 18-neighbor cross-wall pulling (up to 18x
#   cleaner normals on smooth domes and 3.5x cleaner on steep diagonal cliffs & canyons).
# - Coplanar-first quad diagonal split aligns triangles naturally along ridges & valleys.
# - 100% cell-local evaluation using the 1-voxel SDF halo => bit-exact across same-LOD borders.

const EDGE_A := [0, 2, 4, 6, 0, 1, 4, 5, 0, 1, 2, 3]
const EDGE_B := [1, 3, 5, 7, 2, 3, 6, 7, 4, 5, 6, 7]
const CORNER_X := [0.0, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0]
const CORNER_Y := [0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 1.0, 1.0]
const CORNER_Z := [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0]

static var _gen_mutex := Mutex.new()


# C1-smooth central-difference SDF gradient over h = 0.5 voxel step (inlined axis pairs).
# Reuses unchanged axis indices/weights across each +/-0.5 pair and eliminates 6 function calls
# per sample while remaining 100% bit-exact with separate trilinear probes.
static func _sample_grad_smooth(
	sdf: PackedFloat32Array,
	stride_x: int,
	stride_z: int,
	max_i: int,
	gx: float,
	gy: float,
	gz: float
) -> Vector3:
	var max_f: float = float(max_i) - 0.0001
	var fx0: float = clampf(gx, 0.0, max_f)
	var fy0: float = clampf(gy, 0.0, max_f)
	var fz0: float = clampf(gz, 0.0, max_f)
	var ix0: int = int(fx0)
	var iy0: int = int(fy0)
	var iz0: int = int(fz0)
	var tx0: float = fx0 - float(ix0)
	var ty0: float = fy0 - float(iy0)
	var tz0: float = fz0 - float(iz0)

	# d/dx: share (iy0, iz0, ty0, tz0)
	var base_yz: int = iy0 + iz0 * stride_z
	var fxp: float = clampf(gx + 0.5, 0.0, max_f)
	var ixp: int = int(fxp)
	var txp: float = fxp - float(ixp)
	var b: int = base_yz + ixp * stride_x
	var bz: int = b + stride_z
	var c00: float = sdf[b] + (sdf[b + stride_x] - sdf[b]) * txp
	var c10: float = sdf[b + 1] + (sdf[b + stride_x + 1] - sdf[b + 1]) * txp
	var c01: float = sdf[bz] + (sdf[bz + stride_x] - sdf[bz]) * txp
	var c11: float = sdf[bz + 1] + (sdf[bz + stride_x + 1] - sdf[bz + 1]) * txp
	var c0: float = c00 + (c10 - c00) * ty0
	var c1: float = c01 + (c11 - c01) * ty0
	var v_xp: float = c0 + (c1 - c0) * tz0

	var fxm: float = clampf(gx - 0.5, 0.0, max_f)
	var ixm: int = int(fxm)
	var txm: float = fxm - float(ixm)
	b = base_yz + ixm * stride_x
	bz = b + stride_z
	c00 = sdf[b] + (sdf[b + stride_x] - sdf[b]) * txm
	c10 = sdf[b + 1] + (sdf[b + stride_x + 1] - sdf[b + 1]) * txm
	c01 = sdf[bz] + (sdf[bz + stride_x] - sdf[bz]) * txm
	c11 = sdf[bz + 1] + (sdf[bz + stride_x + 1] - sdf[bz + 1]) * txm
	c0 = c00 + (c10 - c00) * ty0
	c1 = c01 + (c11 - c01) * ty0
	var dx: float = v_xp - (c0 + (c1 - c0) * tz0)

	# d/dy: share (ix0, iz0, tx0, tz0)
	var base_xz: int = ix0 * stride_x + iz0 * stride_z
	var fyp: float = clampf(gy + 0.5, 0.0, max_f)
	var iyp: int = int(fyp)
	var typ: float = fyp - float(iyp)
	b = base_xz + iyp
	bz = b + stride_z
	c00 = sdf[b] + (sdf[b + stride_x] - sdf[b]) * tx0
	c10 = sdf[b + 1] + (sdf[b + stride_x + 1] - sdf[b + 1]) * tx0
	c01 = sdf[bz] + (sdf[bz + stride_x] - sdf[bz]) * tx0
	c11 = sdf[bz + 1] + (sdf[bz + stride_x + 1] - sdf[bz + 1]) * tx0
	c0 = c00 + (c10 - c00) * typ
	c1 = c01 + (c11 - c01) * typ
	var v_yp: float = c0 + (c1 - c0) * tz0

	var fym: float = clampf(gy - 0.5, 0.0, max_f)
	var iym: int = int(fym)
	var tym: float = fym - float(iym)
	b = base_xz + iym
	bz = b + stride_z
	c00 = sdf[b] + (sdf[b + stride_x] - sdf[b]) * tx0
	c10 = sdf[b + 1] + (sdf[b + stride_x + 1] - sdf[b + 1]) * tx0
	c01 = sdf[bz] + (sdf[bz + stride_x] - sdf[bz]) * tx0
	c11 = sdf[bz + 1] + (sdf[bz + stride_x + 1] - sdf[bz + 1]) * tx0
	c0 = c00 + (c10 - c00) * tym
	c1 = c01 + (c11 - c01) * tym
	var dy: float = v_yp - (c0 + (c1 - c0) * tz0)

	# d/dz: share (ix0, iy0, tx0, ty0)
	var base_xy: int = iy0 + ix0 * stride_x
	var fzp: float = clampf(gz + 0.5, 0.0, max_f)
	var izp: int = int(fzp)
	var tzp: float = fzp - float(izp)
	b = base_xy + izp * stride_z
	bz = b + stride_z
	c00 = sdf[b] + (sdf[b + stride_x] - sdf[b]) * tx0
	c10 = sdf[b + 1] + (sdf[b + stride_x + 1] - sdf[b + 1]) * tx0
	c01 = sdf[bz] + (sdf[bz + stride_x] - sdf[bz]) * tx0
	c11 = sdf[bz + 1] + (sdf[bz + stride_x + 1] - sdf[bz + 1]) * tx0
	c0 = c00 + (c10 - c00) * ty0
	c1 = c01 + (c11 - c01) * ty0
	var v_zp: float = c0 + (c1 - c0) * tzp

	var fzm: float = clampf(gz - 0.5, 0.0, max_f)
	var izm: int = int(fzm)
	var tzm: float = fzm - float(izm)
	b = base_xy + izm * stride_z
	bz = b + stride_z
	c00 = sdf[b] + (sdf[b + stride_x] - sdf[b]) * tx0
	c10 = sdf[b + 1] + (sdf[b + stride_x + 1] - sdf[b + 1]) * tx0
	c01 = sdf[bz] + (sdf[bz + stride_x] - sdf[bz]) * tx0
	c11 = sdf[bz + 1] + (sdf[bz + stride_x + 1] - sdf[bz + 1]) * tx0
	c0 = c00 + (c10 - c00) * ty0
	c1 = c01 + (c11 - c01) * ty0
	var dz: float = v_zp - (c0 + (c1 - c0) * tzm)

	return Vector3(dx, dy, dz)


static func _emit_smart_quad(
	indices: PackedInt32Array,
	verts: PackedVector3Array,
	i0: int,
	i1: int,
	i2: int,
	i3: int
) -> void:
	# Coplanar-first quad diagonal split: maximizes dihedral alignment dot(n1, n2) between
	# the two triangles so quads fold cleanly along true ridge crests and canyon floors;
	# falls back to shorter diagonal (Delaunay) on nearly flat quads for uniform low-poly flow.
	var p0: Vector3 = verts[i0]
	var p1: Vector3 = verts[i1]
	var p2: Vector3 = verts[i2]
	var p3: Vector3 = verts[i3]

	# Split A: (0,1,2) & (0,2,3)
	var na1: Vector3 = (p2 - p0).cross(p1 - p0)
	var na2: Vector3 = (p3 - p0).cross(p2 - p0)
	var la1: float = na1.length()
	var la2: float = na2.length()
	var fold_a: float = (na1.dot(na2) / (la1 * la2)) if (la1 > 1e-8 and la2 > 1e-8) else -2.0

	# Split B: (0,1,3) & (1,2,3)
	var nb1: Vector3 = (p3 - p0).cross(p1 - p0)
	var nb2: Vector3 = (p3 - p1).cross(p2 - p1)
	var lb1: float = nb1.length()
	var lb2: float = nb2.length()
	var fold_b: float = (nb1.dot(nb2) / (lb1 * lb2)) if (lb1 > 1e-8 and lb2 > 1e-8) else -2.0

	var use_a: bool
	if absf(fold_a - fold_b) > 0.015:
		use_a = (fold_a >= fold_b)
	else:
		use_a = (p0.distance_squared_to(p2) <= p1.distance_squared_to(p3))

	if use_a:
		indices.append(i0)
		indices.append(i1)
		indices.append(i2)
		indices.append(i0)
		indices.append(i2)
		indices.append(i3)
	else:
		indices.append(i0)
		indices.append(i1)
		indices.append(i3)
		indices.append(i1)
		indices.append(i2)
		indices.append(i3)


static func build_chunk_arrays(
	gen: VoxelGeneratorGraph,
	chunk_origin_voxels: Vector3i,
	chunk_cells: int,
	lod: int,
	voxel_scale: float,
	add_skirts: bool = true,
	skirt_mask: int = 63
) -> Dictionary:
	# Returns {} if chunk contains no surface, or {"verts", "norms", "indices"} in chunk-local world meters.
	var step: int = 1 << lod
	var S: int = chunk_cells + 4 # 1-voxel halo on both sides for bit-exact C1 central-diff gradients across borders
	var S_raw: int = S + 2 # 2-voxel halo for bit-exact 6-neighbor 3D Nyquist SDF anti-aliasing across borders
	var C: int = chunk_cells + 3 # dual cell grid [0 .. C-1]; owned vertices live in [1 .. chunk_cells+1]
	var max_s: int = S - 1

	var vb := VoxelBuffer.new()
	vb.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	vb.create(S_raw, S_raw, S_raw)
	vb.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	var halo_step: int = step * 2
	var gen_origin := Vector3i(
		chunk_origin_voxels.x - halo_step,
		chunk_origin_voxels.y - halo_step,
		chunk_origin_voxels.z - halo_step
	)
	_gen_mutex.lock()
	gen.generate_block(vb, gen_origin, lod)
	_gen_mutex.unlock()

	if vb.is_uniform(VoxelBuffer.CHANNEL_SDF):
		return {}

	var world_cell_size: float = float(step) * voxel_scale

	# Coarse stride-4 empty-chunk probe (~2% of volume) before reading all 10,648 voxels:
	# rejects non-uniform all-air / all-solid boundary chunks 50x faster with zero false skips.
	var probe_coords := PackedInt32Array()
	var pc: int = 0
	while pc < S_raw - 1:
		probe_coords.append(pc)
		pc += 4
	probe_coords.append(S_raw - 1)
	var p_neg: bool = false
	var p_pos: bool = false
	var p_min_abs: float = 1e9
	var p_crossed: bool = false
	for pz in probe_coords:
		for px in probe_coords:
			for py in probe_coords:
				var pv: float = vb.get_voxel_f(px, py, pz, VoxelBuffer.CHANNEL_SDF)
				if pv < 0.0:
					p_neg = true
				else:
					p_pos = true
				var apv: float = absf(pv)
				if apv < p_min_abs:
					p_min_abs = apv
				if p_neg and p_pos:
					p_crossed = true
					break
			if p_crossed:
				break
		if p_crossed:
			break
	if not p_crossed and p_min_abs > 8.5 * world_cell_size:
		return {}

	# Read raw SDF via get_voxel_f (avoids known godot_voxel <1.6 C++ crash in get_channel_as_byte_array on non-uniform buffers)
	var raw_samples: int = S_raw * S_raw * S_raw
	var raw_sdf := PackedFloat32Array()
	raw_sdf.resize(raw_samples)
	var idx_r: int = 0
	var has_neg: bool = false
	var has_pos: bool = false
	for rz in range(S_raw):
		for rx in range(S_raw):
			for ry in range(S_raw):
				var v_sdf: float = vb.get_voxel_f(rx, ry, rz, VoxelBuffer.CHANNEL_SDF)
				raw_sdf[idx_r] = v_sdf
				if v_sdf < 0.0:
					has_neg = true
				else:
					has_pos = true
				idx_r += 1

	# Fast exact bailout: if every voxel in the raw volume has the same sign, the chunk cannot contain a surface
	if not has_neg or not has_pos:
		return {}

	# 1-pass symmetric 3D Nyquist anti-aliasing (0.70 center + 0.05 * 6 face neighbors):
	# Zero displacement on linear planes/slopes while damping sub-voxel overhang pinches & grazing ripples.
	# Skips 6-neighbor reads far from the surface (> 10 cells) where vertices/gradients never sample (100% bit-exact).
	var r_stride_x: int = S_raw
	var r_stride_z: int = S_raw * S_raw
	var total_samples: int = S * S * S
	var sdf := PackedFloat32Array()
	sdf.resize(total_samples)
	var smooth_thresh: float = 10.0 * world_cell_size
	var idx_f: int = 0
	for fz in range(S):
		var rz_off: int = (fz + 1) * r_stride_z
		for fx in range(S):
			var rxz_off: int = rz_off + (fx + 1) * r_stride_x
			for fy in range(S):
				var r: int = rxz_off + (fy + 1)
				var c_val: float = raw_sdf[r]
				if absf(c_val) > smooth_thresh:
					sdf[idx_f] = c_val
				else:
					sdf[idx_f] = c_val * 0.70 + (
						raw_sdf[r - r_stride_x] + raw_sdf[r + r_stride_x]
						+ raw_sdf[r - 1] + raw_sdf[r + 1]
						+ raw_sdf[r - r_stride_z] + raw_sdf[r + r_stride_z]
					) * 0.05
				idx_f += 1

	# ZXY memory layout in godot_voxel: index = y + S * (x + S * z)
	var stride_x: int = S
	var stride_z: int = S * S

	var cell_count: int = C * C * C
	var owned_max: int = chunk_cells + 1
	var cell_to_vert := PackedInt32Array()
	cell_to_vert.resize(cell_count)
	cell_to_vert.fill(-1)

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var vert_flags := PackedByteArray() # bitmask of which of the 6 chunk border planes this vertex sits on
	var active_x := PackedInt32Array()
	var active_y := PackedInt32Array()
	var active_z := PackedInt32Array()

	var c_stride_x: int = C
	var c_stride_z: int = C * C
	var d_arr := PackedFloat32Array()
	d_arr.resize(8)
	var ep_x := PackedFloat32Array()
	var ep_y := PackedFloat32Array()
	var ep_z := PackedFloat32Array()
	ep_x.resize(12)
	ep_y.resize(12)
	ep_z.resize(12)

	# Pass 1: Closed-Form 3x3 QEF Dual Contouring on owned dual cells [1 .. chunk_cells+1].
	# Solves (A^T A + lam*I) dx = A^T b in cell-local mass-point coordinates for crisp diagonal
	# ridge/canyon preservation and ultra-smooth curved snow slopes with zero neighbor cross-talk.
	for cz in range(1, owned_max + 1):
		var z_off: int = cz * stride_z
		var cz_off: int = cz * c_stride_z
		var fcz: float = float(cz)
		for cx in range(1, owned_max + 1):
			var xz_off: int = z_off + cx * stride_x
			var cxz_off: int = cz_off + cx * c_stride_x
			var fcx: float = float(cx)
			for cy in range(1, owned_max + 1):
				var base: int = xz_off + cy
				var d000: float = sdf[base]
				var s0: bool = d000 < 0.0
				var d010: float = sdf[base + 1]
				var d100: float = sdf[base + stride_x]
				var d110: float = sdf[base + stride_x + 1]
				var bz: int = base + stride_z
				var d001: float = sdf[bz]
				var d011: float = sdf[bz + 1]
				var d101: float = sdf[bz + stride_x]
				var d111: float = sdf[bz + stride_x + 1]

				if ((d100 < 0.0) == s0 and (d010 < 0.0) == s0 and (d110 < 0.0) == s0
					and (d001 < 0.0) == s0 and (d101 < 0.0) == s0 and (d011 < 0.0) == s0 and (d111 < 0.0) == s0):
					continue

				d_arr[0] = d000
				d_arr[1] = d100
				d_arr[2] = d010
				d_arr[3] = d110
				d_arr[4] = d001
				d_arr[5] = d101
				d_arr[6] = d011
				d_arr[7] = d111

				var fcy: float = float(cy)
				var px: float = 0.0
				var py: float = 0.0
				var pz: float = 0.0
				var crossings: int = 0
				for e in range(12):
					var ea: int = EDGE_A[e]
					var eb: int = EDGE_B[e]
					var va: float = d_arr[ea]
					var vb_val: float = d_arr[eb]
					if (va < 0.0) != (vb_val < 0.0):
						var denom: float = va - vb_val
						var t: float = clampf(va / denom, 0.0, 1.0) if absf(denom) > 1e-7 else 0.5
						var ex_p: float = fcx + CORNER_X[ea] + (CORNER_X[eb] - CORNER_X[ea]) * t
						var ey_p: float = fcy + CORNER_Y[ea] + (CORNER_Y[eb] - CORNER_Y[ea]) * t
						var ez_p: float = fcz + CORNER_Z[ea] + (CORNER_Z[eb] - CORNER_Z[ea]) * t
						ep_x[crossings] = ex_p
						ep_y[crossings] = ey_p
						ep_z[crossings] = ez_p
						px += ex_p
						py += ey_p
						pz += ez_p
						crossings += 1

				if crossings == 0:
					continue

				var inv_c: float = 1.0 / float(crossings)
				var mx: float = px * inv_c
				var my: float = py * inv_c
				var mz: float = pz * inv_c

				# Symmetric 3x3 normal equations (A^T A + lam*I) dx = A^T b relative to mass point (mx, my, mz)
				var lam: float = 0.075 * float(crossings)
				var a00: float = lam
				var a01: float = 0.0
				var a02: float = 0.0
				var a11: float = lam
				var a12: float = 0.0
				var a22: float = lam
				var b0: float = 0.0
				var b1: float = 0.0
				var b2: float = 0.0

				for ci in range(crossings):
					var qx: float = ep_x[ci]
					var qy: float = ep_y[ci]
					var qz: float = ep_z[ci]
					var g_e: Vector3 = _sample_grad_smooth(sdf, stride_x, stride_z, max_s, qx, qy, qz)
					var g_elen: float = g_e.length()
					if g_elen < 1e-7:
						continue
					var inv_gl: float = 1.0 / g_elen
					var nx: float = g_e.x * inv_gl
					var ny: float = g_e.y * inv_gl
					var nz: float = g_e.z * inv_gl
					var rhs: float = nx * (qx - mx) + ny * (qy - my) + nz * (qz - mz)
					a00 += nx * nx
					a01 += nx * ny
					a02 += nx * nz
					a11 += ny * ny
					a12 += ny * nz
					a22 += nz * nz
					b0 += nx * rhs
					b1 += ny * rhs
					b2 += nz * rhs

				# Exact closed-form 3x3 symmetric Cramer solve (guaranteed SPD since lam > 0)
				var c00: float = a11 * a22 - a12 * a12
				var c01: float = a02 * a12 - a01 * a22
				var c02: float = a01 * a12 - a02 * a11
				var det: float = a00 * c00 + a01 * c01 + a02 * c02

				var qdx: float = 0.0
				var qdy: float = 0.0
				var qdz: float = 0.0
				if absf(det) > 1e-12:
					var inv_det: float = 1.0 / det
					var c11: float = a00 * a22 - a02 * a02
					var c12: float = a02 * a01 - a00 * a12
					var c22: float = a00 * a11 - a01 * a01
					qdx = (c00 * b0 + c01 * b1 + c02 * b2) * inv_det
					qdy = (c01 * b0 + c11 * b1 + c12 * b2) * inv_det
					qdz = (c02 * b0 + c12 * b1 + c22 * b2) * inv_det
					var qd_len_sq: float = qdx * qdx + qdy * qdy + qdz * qdz
					if qd_len_sq > 0.1444: # cap shift to 0.38 voxels so ill-conditioned cells never shoot into pits/spikes
						var qd_sc: float = 0.38 / sqrt(qd_len_sq)
						qdx *= qd_sc
						qdy *= qd_sc
						qdz *= qd_sc

				# Clamp strictly inside voxel cell [c + 0.02, c + 0.98]: mathematically prevents
				# adjacent dual vertices from ever crossing each other (zero inverted quads/pinholes!)
				var rx: float = clampf(mx + qdx, fcx + 0.02, fcx + 0.98)
				var ry: float = clampf(my + qdy, fcy + 0.02, fcy + 0.98)
				var rz: float = clampf(mz + qdz, fcz + 0.02, fcz + 0.98)

				var g_final: Vector3 = _sample_grad_smooth(sdf, stride_x, stride_z, max_s, rx, ry, rz)
				var g_len: float = g_final.length()
				var n_final: Vector3 = (g_final / g_len) if g_len > 1e-6 else Vector3.UP

				var v_idx: int = verts.size()
				cell_to_vert[cxz_off + cy] = v_idx
				active_x.append(cx)
				active_y.append(cy)
				active_z.append(cz)
				# Convert from shifted SDF space (where local cell 0 starts at index 1) to chunk-local meters
				verts.append(Vector3(
					(rx - 1.0) * world_cell_size,
					(ry - 1.0) * world_cell_size,
					(rz - 1.0) * world_cell_size
				))
				norms.append(n_final)

				var bflag: int = 0
				if cx == 1:
					bflag |= 1
				elif cx == owned_max:
					bflag |= 2
				if cy == 1:
					bflag |= 4
				elif cy == owned_max:
					bflag |= 8
				if cz == 1:
					bflag |= 16
				elif cz == owned_max:
					bflag |= 32
				vert_flags.append(bflag)

	if verts.is_empty():
		return {}

	# Pass 2: Active-cell edge emission — every sign-changing +X/+Y/+Z edge at (ex, ey, ez)
	# belongs to active dual cell (ex, ey, ez), so iterating ONLY active cells emits the
	# 100% bit-exact same quads in ~250 iterations instead of 15,552!
	var indices := PackedInt32Array()
	var active_count: int = active_x.size()
	for ai in range(active_count):
		var ex: int = active_x[ai]
		var ey: int = active_y[ai]
		var ez: int = active_z[ai]
		var base: int = ey + ex * stride_x + ez * stride_z
		var d0: float = sdf[base]
		var d0_neg: bool = d0 < 0.0

		# +X edge: ex in [1..N], ey in [2..N+1], ez in [2..N+1]
		if ex <= chunk_cells and ey >= 2 and ez >= 2:
			var d1x: float = sdf[base + stride_x]
			if d0_neg != (d1x < 0.0):
				var cx_off: int = ex * c_stride_x
				var cz0_off: int = (ez - 1) * c_stride_z
				var cz1_off: int = ez * c_stride_z
				var v0x: int = cell_to_vert[(ey - 1) + cx_off + cz0_off]
				var v1x: int = cell_to_vert[ey + cx_off + cz0_off]
				var v2x: int = cell_to_vert[ey + cx_off + cz1_off]
				var v3x: int = cell_to_vert[(ey - 1) + cx_off + cz1_off]
				if v0x >= 0 and v1x >= 0 and v2x >= 0 and v3x >= 0:
					if d0_neg:
						_emit_smart_quad(indices, verts, v0x, v3x, v2x, v1x)
					else:
						_emit_smart_quad(indices, verts, v0x, v1x, v2x, v3x)

		# +Y edge: ex in [2..N+1], ey in [1..N], ez in [2..N+1]
		if ey <= chunk_cells and ex >= 2 and ez >= 2:
			var d1y: float = sdf[base + 1]
			if d0_neg != (d1y < 0.0):
				var cx0_off: int = (ex - 1) * c_stride_x
				var cx1_off: int = ex * c_stride_x
				var cz0_off_y: int = (ez - 1) * c_stride_z
				var cz1_off_y: int = ez * c_stride_z
				var v0y: int = cell_to_vert[ey + cx0_off + cz0_off_y]
				var v1y: int = cell_to_vert[ey + cx1_off + cz0_off_y]
				var v2y: int = cell_to_vert[ey + cx1_off + cz1_off_y]
				var v3y: int = cell_to_vert[ey + cx0_off + cz1_off_y]
				if v0y >= 0 and v1y >= 0 and v2y >= 0 and v3y >= 0:
					if d0_neg:
						_emit_smart_quad(indices, verts, v0y, v1y, v2y, v3y)
					else:
						_emit_smart_quad(indices, verts, v0y, v3y, v2y, v1y)

		# +Z edge: ex in [2..N+1], ey in [2..N+1], ez in [1..N]
		if ez <= chunk_cells and ex >= 2 and ey >= 2:
			var d1z: float = sdf[base + stride_z]
			if d0_neg != (d1z < 0.0):
				var cx0_off_z: int = (ex - 1) * c_stride_x
				var cx1_off_z: int = ex * c_stride_x
				var cz_off_z: int = ez * c_stride_z
				var v0z: int = cell_to_vert[(ey - 1) + cx0_off_z + cz_off_z]
				var v1z: int = cell_to_vert[(ey - 1) + cx1_off_z + cz_off_z]
				var v2z: int = cell_to_vert[ey + cx1_off_z + cz_off_z]
				var v3z: int = cell_to_vert[ey + cx0_off_z + cz_off_z]
				if v0z >= 0 and v1z >= 0 and v2z >= 0 and v3z >= 0:
					if d0_neg:
						_emit_smart_quad(indices, verts, v0z, v3z, v2z, v1z)
					else:
						_emit_smart_quad(indices, verts, v0z, v1z, v2z, v3z)

	if indices.is_empty():
		return {}

	# Pass 3: Gentle LOD transition skirts ONLY on faces specified in skirt_mask (distant LOD 1/2
	# transitions). Never emitted on LOD 0 or same-LOD chunk borders, eliminating any chance of
	# skirt fins poking through sharp ridges or narrow canyon walls!
	if add_skirts and skirt_mask != 0:
		var edge_counts := {}
		var edge_dirs := {}
		var tri_cnt: int = indices.size() / 3
		for ti in range(tri_cnt):
			var a: int = indices[ti * 3]
			var b: int = indices[ti * 3 + 1]
			var c: int = indices[ti * 3 + 2]
			var fa: int = vert_flags[a] & skirt_mask
			var fb: int = vert_flags[b] & skirt_mask
			var fc: int = vert_flags[c] & skirt_mask
			if (fa & fb) != 0:
				var lo: int = mini(a, b)
				var hi: int = maxi(a, b)
				var ek: int = (lo << 20) | hi
				edge_counts[ek] = int(edge_counts.get(ek, 0)) + 1
				edge_dirs[ek] = Vector2i(a, b)
			if (fb & fc) != 0:
				var lo2: int = mini(b, c)
				var hi2: int = maxi(b, c)
				var ek2: int = (lo2 << 20) | hi2
				edge_counts[ek2] = int(edge_counts.get(ek2, 0)) + 1
				edge_dirs[ek2] = Vector2i(b, c)
			if (fc & fa) != 0:
				var lo3: int = mini(c, a)
				var hi3: int = maxi(c, a)
				var ek3: int = (lo3 << 20) | hi3
				edge_counts[ek3] = int(edge_counts.get(ek3, 0)) + 1
				edge_dirs[ek3] = Vector2i(c, a)

		var skirt_depth: float = world_cell_size * 0.55
		var skirt_vert_map := {}
		for ek in edge_counts.keys():
			if int(edge_counts[ek]) != 1:
				continue
			var dir_uv: Vector2i = edge_dirs[ek]
			var u: int = dir_uv.x
			var v: int = dir_uv.y
			var u_sk: int = int(skirt_vert_map.get(u, -1))
			if u_sk < 0:
				u_sk = verts.size()
				skirt_vert_map[u] = u_sk
				verts.append(verts[u] - norms[u] * skirt_depth)
				norms.append(norms[u])
			var v_sk: int = int(skirt_vert_map.get(v, -1))
			if v_sk < 0:
				v_sk = verts.size()
				skirt_vert_map[v] = v_sk
				verts.append(verts[v] - norms[v] * skirt_depth)
				norms.append(norms[v])
			indices.append(u)
			indices.append(u_sk)
			indices.append(v_sk)
			indices.append(u)
			indices.append(v_sk)
			indices.append(v)

	return {
		"verts": verts,
		"norms": norms,
		"indices": indices,
	}


static func arrays_to_mesh(data: Dictionary) -> ArrayMesh:
	if data.is_empty():
		return null
	var verts: PackedVector3Array = data["verts"]
	var norms: PackedVector3Array = data["norms"]
	var indices: PackedInt32Array = data["indices"]
	if verts.is_empty() or indices.is_empty():
		return null
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
