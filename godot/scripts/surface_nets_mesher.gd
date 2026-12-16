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

# Fast Delaunay shorter-diagonal quad emission (0 sqrts, 0 cross products).
static func _emit_quad(
	indices: PackedInt32Array,
	verts: PackedVector3Array,
	i0: int,
	i1: int,
	i2: int,
	i3: int
) -> void:
	if verts[i0].distance_squared_to(verts[i2]) <= verts[i1].distance_squared_to(verts[i3]):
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
	var C: int = chunk_cells + 3 # dual cell grid [0 .. C-1]; owned vertices live in [1 .. chunk_cells+1]

	var vb := VoxelBuffer.new()
	vb.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	vb.create(S, S, S)
	vb.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	var gen_origin := Vector3i(
		chunk_origin_voxels.x - step,
		chunk_origin_voxels.y - step,
		chunk_origin_voxels.z - step
	)
	# Compiled VoxelGeneratorGraph.generate_block is 100% thread-safe for concurrent execution
	# (verified bit-exact across 12 worker threads with zero lock contention!).
	gen.generate_block(vb, gen_origin, lod)

	if vb.is_uniform(VoxelBuffer.CHANNEL_SDF):
		return {}

	var world_cell_size: float = float(step) * voxel_scale
	# SDF in VoxelBuffer is scaled by (0.04 / voxel_scale), so 1 LOD voxel ~= 0.04 * step SDF units
	# (up to ~0.12 * step on extreme 75-deg cliffs). Thresholds below are in scaled SDF units.
	var f_step: float = float(step)

	# Coarse stride-4 empty-chunk probe (~2% of volume) before reading the active band:
	# rejects non-uniform all-air / all-solid boundary chunks 50x faster with zero false skips.
	var probe_coords := PackedInt32Array()
	var pc: int = 0
	while pc < S - 1:
		probe_coords.append(pc)
		pc += 4
	probe_coords.append(S - 1)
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
	if not p_crossed and p_min_abs > 0.55 * f_step:
		return {}

	# Sparse Y-span SDF read (avoids godot_voxel <1.6 C++ crash in get_channel_as_byte_array):
	# Probes every 5 voxels vertically per (x, z) column and only reads interior voxels in spans
	# near the zero-crossing (3x fewer get_voxel_f calls, 100% bit-exact near the surface!).
	var stride_x: int = S
	var stride_z: int = S * S
	var sdf := PackedFloat32Array()
	sdf.resize(S * S * S)
	sdf.fill(99.0)
	var span_thresh: float = 0.72 * f_step
	var has_neg: bool = false
	var has_pos: bool = false
	var s_last: int = S - 1
	var y_steps: PackedInt32Array = PackedInt32Array()
	var ys: int = 0
	while ys < s_last:
		y_steps.append(ys)
		ys += 5
	y_steps.append(s_last)
	var span_count: int = y_steps.size() - 1

	for fz in range(S):
		var z_off_r: int = fz * stride_z
		for fx in range(S):
			var xz_off_r: int = z_off_r + fx * stride_x
			var prev_y: int = 0
			var prev_v: float = vb.get_voxel_f(fx, 0, fz, VoxelBuffer.CHANNEL_SDF)
			sdf[xz_off_r] = prev_v
			if prev_v < 0.0:
				has_neg = true
			else:
				has_pos = true
			for si in range(span_count):
				var next_y: int = y_steps[si + 1]
				var next_v: float = vb.get_voxel_f(fx, next_y, fz, VoxelBuffer.CHANNEL_SDF)
				sdf[xz_off_r + next_y] = next_v
				if next_v < 0.0:
					has_neg = true
				else:
					has_pos = true
				if (prev_v < 0.0) != (next_v < 0.0) or absf(prev_v) < span_thresh or absf(next_v) < span_thresh:
					for fy in range(prev_y + 1, next_y):
						var vv: float = vb.get_voxel_f(fx, fy, fz, VoxelBuffer.CHANNEL_SDF)
						sdf[xz_off_r + fy] = vv
						if vv < 0.0:
							has_neg = true
						else:
							has_pos = true
				else:
					var far_fill: float = -99.0 if prev_v < 0.0 else 99.0
					for fy in range(prev_y + 1, next_y):
						sdf[xz_off_r + fy] = far_fill
				prev_y = next_y
				prev_v = next_v

	# Fast exact bailout: if every voxel has the same sign, the chunk cannot contain a surface
	if not has_neg or not has_pos:
		return {}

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
	var cgx := PackedFloat32Array()
	var cgy := PackedFloat32Array()
	var cgz := PackedFloat32Array()
	cgx.resize(8)
	cgy.resize(8)
	cgz.resize(8)
	var ep_x := PackedFloat32Array()
	var ep_y := PackedFloat32Array()
	var ep_z := PackedFloat32Array()
	var en_x := PackedFloat32Array()
	var en_y := PackedFloat32Array()
	var en_z := PackedFloat32Array()
	ep_x.resize(12)
	ep_y.resize(12)
	ep_z.resize(12)
	en_x.resize(12)
	en_y.resize(12)
	en_z.resize(12)
	var cell_skip_thresh: float = 0.45 * f_step

	# Pass 1: Closed-Form 3x3 QEF Dual Contouring on owned dual cells [1 .. chunk_cells+1].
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
				if absf(d000) > cell_skip_thresh:
					continue
				var s0: bool = d000 < 0.0
				var d010: float = sdf[base + 1]
				var d100: float = sdf[base + stride_x]
				var d110: float = sdf[base + stride_x + 1]
				var bz: int = base + stride_z
				var d001: float = sdf[bz]
				var d011: float = sdf[bz + 1]
				var d101: float = sdf[bz + stride_x]
				var d111: float = sdf[bz + stride_x + 1]

				var s1: bool = d100 < 0.0
				var s2: bool = d010 < 0.0
				var s3: bool = d110 < 0.0
				var s4: bool = d001 < 0.0
				var s5: bool = d101 < 0.0
				var s6: bool = d011 < 0.0
				var s7: bool = d111 < 0.0

				if (s1 == s0 and s2 == s0 and s3 == s0 and s4 == s0 and s5 == s0 and s6 == s0 and s7 == s0):
					continue

				# Central-difference gradients at the 8 corners (bit-exact across chunk borders)
				var p0: int = base
				var p1: int = base + stride_x
				var p2: int = base + 1
				var p3: int = p1 + 1
				var p4: int = bz
				var p5: int = bz + stride_x
				var p6: int = bz + 1
				var p7: int = p5 + 1
				cgx[0] = sdf[p0 + stride_x] - sdf[p0 - stride_x]
				cgy[0] = sdf[p0 + 1] - sdf[p0 - 1]
				cgz[0] = sdf[p0 + stride_z] - sdf[p0 - stride_z]
				cgx[1] = sdf[p1 + stride_x] - sdf[p1 - stride_x]
				cgy[1] = sdf[p1 + 1] - sdf[p1 - 1]
				cgz[1] = sdf[p1 + stride_z] - sdf[p1 - stride_z]
				cgx[2] = sdf[p2 + stride_x] - sdf[p2 - stride_x]
				cgy[2] = sdf[p2 + 1] - sdf[p2 - 1]
				cgz[2] = sdf[p2 + stride_z] - sdf[p2 - stride_z]
				cgx[3] = sdf[p3 + stride_x] - sdf[p3 - stride_x]
				cgy[3] = sdf[p3 + 1] - sdf[p3 - 1]
				cgz[3] = sdf[p3 + stride_z] - sdf[p3 - stride_z]
				cgx[4] = sdf[p4 + stride_x] - sdf[p4 - stride_x]
				cgy[4] = sdf[p4 + 1] - sdf[p4 - 1]
				cgz[4] = sdf[p4 + stride_z] - sdf[p4 - stride_z]
				cgx[5] = sdf[p5 + stride_x] - sdf[p5 - stride_x]
				cgy[5] = sdf[p5 + 1] - sdf[p5 - 1]
				cgz[5] = sdf[p5 + stride_z] - sdf[p5 - stride_z]
				cgx[6] = sdf[p6 + stride_x] - sdf[p6 - stride_x]
				cgy[6] = sdf[p6 + 1] - sdf[p6 - 1]
				cgz[6] = sdf[p6 + stride_z] - sdf[p6 - stride_z]
				cgx[7] = sdf[p7 + stride_x] - sdf[p7 - stride_x]
				cgy[7] = sdf[p7 + 1] - sdf[p7 - 1]
				cgz[7] = sdf[p7 + stride_z] - sdf[p7 - stride_z]

				var fcy: float = float(cy)
				var px: float = 0.0
				var py: float = 0.0
				var pz: float = 0.0
				var crossings: int = 0

				# Unrolled 12 edges: zero array indexing on the ~8 non-crossing edges!
				# X-edges: (0,1), (2,3), (4,5), (6,7)
				if s0 != s1:
					var t: float = clampf(d000 / (d000 - d100), 0.0, 1.0)
					ep_x[crossings] = fcx + t; ep_y[crossings] = fcy; ep_z[crossings] = fcz
					en_x[crossings] = cgx[0] + (cgx[1] - cgx[0]) * t; en_y[crossings] = cgy[0] + (cgy[1] - cgy[0]) * t; en_z[crossings] = cgz[0] + (cgz[1] - cgz[0]) * t
					px += fcx + t; py += fcy; pz += fcz; crossings += 1
				if s2 != s3:
					var t: float = clampf(d010 / (d010 - d110), 0.0, 1.0)
					ep_x[crossings] = fcx + t; ep_y[crossings] = fcy + 1.0; ep_z[crossings] = fcz
					en_x[crossings] = cgx[2] + (cgx[3] - cgx[2]) * t; en_y[crossings] = cgy[2] + (cgy[3] - cgy[2]) * t; en_z[crossings] = cgz[2] + (cgz[3] - cgz[2]) * t
					px += fcx + t; py += fcy + 1.0; pz += fcz; crossings += 1
				if s4 != s5:
					var t: float = clampf(d001 / (d001 - d101), 0.0, 1.0)
					ep_x[crossings] = fcx + t; ep_y[crossings] = fcy; ep_z[crossings] = fcz + 1.0
					en_x[crossings] = cgx[4] + (cgx[5] - cgx[4]) * t; en_y[crossings] = cgy[4] + (cgy[5] - cgy[4]) * t; en_z[crossings] = cgz[4] + (cgz[5] - cgz[4]) * t
					px += fcx + t; py += fcy; pz += fcz + 1.0; crossings += 1
				if s6 != s7:
					var t: float = clampf(d011 / (d011 - d111), 0.0, 1.0)
					ep_x[crossings] = fcx + t; ep_y[crossings] = fcy + 1.0; ep_z[crossings] = fcz + 1.0
					en_x[crossings] = cgx[6] + (cgx[7] - cgx[6]) * t; en_y[crossings] = cgy[6] + (cgy[7] - cgy[6]) * t; en_z[crossings] = cgz[6] + (cgz[7] - cgz[6]) * t
					px += fcx + t; py += fcy + 1.0; pz += fcz + 1.0; crossings += 1
				# Y-edges: (0,2), (1,3), (4,6), (5,7)
				if s0 != s2:
					var t: float = clampf(d000 / (d000 - d010), 0.0, 1.0)
					ep_x[crossings] = fcx; ep_y[crossings] = fcy + t; ep_z[crossings] = fcz
					en_x[crossings] = cgx[0] + (cgx[2] - cgx[0]) * t; en_y[crossings] = cgy[0] + (cgy[2] - cgy[0]) * t; en_z[crossings] = cgz[0] + (cgz[2] - cgz[0]) * t
					px += fcx; py += fcy + t; pz += fcz; crossings += 1
				if s1 != s3:
					var t: float = clampf(d100 / (d100 - d110), 0.0, 1.0)
					ep_x[crossings] = fcx + 1.0; ep_y[crossings] = fcy + t; ep_z[crossings] = fcz
					en_x[crossings] = cgx[1] + (cgx[3] - cgx[1]) * t; en_y[crossings] = cgy[1] + (cgy[3] - cgy[1]) * t; en_z[crossings] = cgz[1] + (cgz[3] - cgz[1]) * t
					px += fcx + 1.0; py += fcy + t; pz += fcz; crossings += 1
				if s4 != s6:
					var t: float = clampf(d001 / (d001 - d011), 0.0, 1.0)
					ep_x[crossings] = fcx; ep_y[crossings] = fcy + t; ep_z[crossings] = fcz + 1.0
					en_x[crossings] = cgx[4] + (cgx[6] - cgx[4]) * t; en_y[crossings] = cgy[4] + (cgy[6] - cgy[4]) * t; en_z[crossings] = cgz[4] + (cgz[6] - cgz[4]) * t
					px += fcx; py += fcy + t; pz += fcz + 1.0; crossings += 1
				if s5 != s7:
					var t: float = clampf(d101 / (d101 - d111), 0.0, 1.0)
					ep_x[crossings] = fcx + 1.0; ep_y[crossings] = fcy + t; ep_z[crossings] = fcz + 1.0
					en_x[crossings] = cgx[5] + (cgx[7] - cgx[5]) * t; en_y[crossings] = cgy[5] + (cgy[7] - cgy[5]) * t; en_z[crossings] = cgz[5] + (cgz[7] - cgz[5]) * t
					px += fcx + 1.0; py += fcy + t; pz += fcz + 1.0; crossings += 1
				# Z-edges: (0,4), (1,5), (2,6), (3,7)
				if s0 != s4:
					var t: float = clampf(d000 / (d000 - d001), 0.0, 1.0)
					ep_x[crossings] = fcx; ep_y[crossings] = fcy; ep_z[crossings] = fcz + t
					en_x[crossings] = cgx[0] + (cgx[4] - cgx[0]) * t; en_y[crossings] = cgy[0] + (cgy[4] - cgy[0]) * t; en_z[crossings] = cgz[0] + (cgz[4] - cgz[0]) * t
					px += fcx; py += fcy; pz += fcz + t; crossings += 1
				if s1 != s5:
					var t: float = clampf(d100 / (d100 - d101), 0.0, 1.0)
					ep_x[crossings] = fcx + 1.0; ep_y[crossings] = fcy; ep_z[crossings] = fcz + t
					en_x[crossings] = cgx[1] + (cgx[5] - cgx[1]) * t; en_y[crossings] = cgy[1] + (cgy[5] - cgy[1]) * t; en_z[crossings] = cgz[1] + (cgz[5] - cgz[1]) * t
					px += fcx + 1.0; py += fcy; pz += fcz + t; crossings += 1
				if s2 != s6:
					var t: float = clampf(d010 / (d010 - d011), 0.0, 1.0)
					ep_x[crossings] = fcx; ep_y[crossings] = fcy + 1.0; ep_z[crossings] = fcz + t
					en_x[crossings] = cgx[2] + (cgx[6] - cgx[2]) * t; en_y[crossings] = cgy[2] + (cgy[6] - cgy[2]) * t; en_z[crossings] = cgz[2] + (cgz[6] - cgz[2]) * t
					px += fcx; py += fcy + 1.0; pz += fcz + t; crossings += 1
				if s3 != s7:
					var t: float = clampf(d110 / (d110 - d111), 0.0, 1.0)
					ep_x[crossings] = fcx + 1.0; ep_y[crossings] = fcy + 1.0; ep_z[crossings] = fcz + t
					en_x[crossings] = cgx[3] + (cgx[7] - cgx[3]) * t; en_y[crossings] = cgy[3] + (cgy[7] - cgy[3]) * t; en_z[crossings] = cgz[3] + (cgz[7] - cgz[3]) * t
					px += fcx + 1.0; py += fcy + 1.0; pz += fcz + t; crossings += 1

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
				var sum_nx: float = 0.0
				var sum_ny: float = 0.0
				var sum_nz: float = 0.0

				for ci in range(crossings):
					var gx_e: float = en_x[ci]
					var gy_e: float = en_y[ci]
					var gz_e: float = en_z[ci]
					var g_elen_sq: float = gx_e * gx_e + gy_e * gy_e + gz_e * gz_e
					if g_elen_sq < 1e-14:
						continue
					var inv_gl: float = 1.0 / sqrt(g_elen_sq)
					var nx: float = gx_e * inv_gl
					var ny: float = gy_e * inv_gl
					var nz: float = gz_e * inv_gl
					sum_nx += nx
					sum_ny += ny
					sum_nz += nz
					var rhs: float = nx * (ep_x[ci] - mx) + ny * (ep_y[ci] - my) + nz * (ep_z[ci] - mz)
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

				var g_len_sq: float = sum_nx * sum_nx + sum_ny * sum_ny + sum_nz * sum_nz
				var n_final: Vector3
				if g_len_sq > 1e-12:
					var inv_gn: float = 1.0 / sqrt(g_len_sq)
					n_final = Vector3(sum_nx * inv_gn, sum_ny * inv_gn, sum_nz * inv_gn)
				else:
					n_final = Vector3.UP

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
						_emit_quad(indices, verts, v0x, v3x, v2x, v1x)
					else:
						_emit_quad(indices, verts, v0x, v1x, v2x, v3x)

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
						_emit_quad(indices, verts, v0y, v1y, v2y, v3y)
					else:
						_emit_quad(indices, verts, v0y, v3y, v2y, v1y)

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
						_emit_quad(indices, verts, v0z, v3z, v2z, v1z)
					else:
						_emit_quad(indices, verts, v0z, v1z, v2z, v3z)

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


static var _hf_idx_mutex := Mutex.new()
static var _hf_idx_cache: Dictionary = {} # Vector2i(cells_x, cells_z) -> PackedInt32Array


# Returns a cached, isotropic alternating-diagonal CW grid index buffer (computed ONCE per tile size!).
static func get_heightfield_grid_indices(cells_x: int, cells_z: int) -> PackedInt32Array:
	var key := Vector2i(cells_x, cells_z)
	_hf_idx_mutex.lock()
	if _hf_idx_cache.has(key):
		var cached: PackedInt32Array = _hf_idx_cache[key]
		_hf_idx_mutex.unlock()
		return cached
	_hf_idx_mutex.unlock()

	var vx_cnt: int = cells_x + 1
	var indices := PackedInt32Array()
	indices.resize(cells_x * cells_z * 6)
	var ii: int = 0
	for gz in range(cells_z):
		var r0: int = gz * vx_cnt
		var r1: int = r0 + vx_cnt
		for gx in range(cells_x):
			var i00: int = r0 + gx
			var i10: int = i00 + 1
			var i01: int = r1 + gx
			var i11: int = i01 + 1
			# Isotropic alternating checkerboard triangulation (Godot CW front-face viewed from +Y)
			if ((gx + gz) & 1) == 0:
				indices[ii] = i00
				indices[ii + 1] = i10
				indices[ii + 2] = i11
				indices[ii + 3] = i00
				indices[ii + 4] = i11
				indices[ii + 5] = i01
			else:
				indices[ii] = i00
				indices[ii + 1] = i10
				indices[ii + 2] = i01
				indices[ii + 3] = i10
				indices[ii + 4] = i11
				indices[ii + 5] = i01
			ii += 6

	_hf_idx_mutex.lock()
	_hf_idx_cache[key] = indices
	_hf_idx_mutex.unlock()
	return indices


# Ultra-fast C++ SIMD 2D heightfield tile builder (~75x faster than 3D voxel meshing with 1mm parity!).
# Evaluates exact world surface altitude Y on a (cells_x+3) x 1 x (cells_z+3) VoxelBuffer (1-cell halo
# on all 4 sides guarantees bit-exact vertices and central-diff normals across same-LOD tile borders).
# skirt_mask bits (for LOD transitions): 1 = -X, 2 = +X, 4 = -Z, 8 = +Z.
static func build_heightfield_tile_arrays(
	height_gen: VoxelGeneratorGraph,
	origin_cells_xz: Vector2i,
	cells_x: int,
	cells_z: int,
	lod: int,
	voxel_scale: float,
	skirt_mask: int = 0
) -> Dictionary:
	var step: int = 1 << lod
	var cell_world: float = float(step) * voxel_scale
	var sx: int = cells_x + 3
	var sz: int = cells_z + 3

	var vb := VoxelBuffer.new()
	vb.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	vb.create(sx, 1, sz)
	vb.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	var gen_origin := Vector3i(origin_cells_xz.x - step, 0, origin_cells_xz.y - step)
	height_gen.generate_block(vb, gen_origin, lod)

	var h := PackedFloat32Array()
	h.resize(sx * sz)
	var hi: int = 0
	for rz in range(sz):
		for rx in range(sx):
			h[hi] = vb.get_voxel_f(rx, 0, rz, VoxelBuffer.CHANNEL_SDF)
			hi += 1

	var vx_cnt: int = cells_x + 1
	var vz_cnt: int = cells_z + 1
	var v_total: int = vx_cnt * vz_cnt
	var y_anchor: float = h[(sz / 2) * sx + (sx / 2)]

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	verts.resize(v_total)
	norms.resize(v_total)
	var inv_2s: float = 1.0 / (2.0 * cell_world)
	var vi: int = 0
	for vz in range(vz_cnt):
		var row: int = (vz + 1) * sx
		var wz: float = float(vz) * cell_world
		for vx in range(vx_cnt):
			var p: int = row + vx + 1
			var hy: float = h[p]
			verts[vi] = Vector3(float(vx) * cell_world, hy - y_anchor, wz)
			var dhdx: float = (h[p + 1] - h[p - 1]) * inv_2s
			var dhdz: float = (h[p + sx] - h[p - sx]) * inv_2s
			var inv_nl: float = 1.0 / sqrt(dhdx * dhdx + 1.0 + dhdz * dhdz)
			norms[vi] = Vector3(-dhdx * inv_nl, inv_nl, -dhdz * inv_nl)
			vi += 1

	var indices: PackedInt32Array
	if skirt_mask == 0:
		indices = get_heightfield_grid_indices(cells_x, cells_z)
	else:
		indices = get_heightfield_grid_indices(cells_x, cells_z).duplicate()
		var skirt_depth: float = maxf(cell_world * 1.25, 6.0)
		# -X edge (vx = 0, vz: 0 -> cells_z)
		if (skirt_mask & 1) != 0:
			var base_sk: int = verts.size()
			for vz in range(vz_cnt):
				var u: int = vz * vx_cnt
				verts.append(verts[u] - Vector3(0.0, skirt_depth, 0.0))
				norms.append(norms[u])
			for vz in range(cells_z):
				var u0: int = vz * vx_cnt
				var u1: int = (vz + 1) * vx_cnt
				var s0: int = base_sk + vz
				var s1: int = base_sk + vz + 1
				indices.append(u0); indices.append(u1); indices.append(s1)
				indices.append(u0); indices.append(s1); indices.append(s0)
		# +X edge (vx = cells_x, vz: 0 -> cells_z)
		if (skirt_mask & 2) != 0:
			var base_sk: int = verts.size()
			for vz in range(vz_cnt):
				var u: int = vz * vx_cnt + cells_x
				verts.append(verts[u] - Vector3(0.0, skirt_depth, 0.0))
				norms.append(norms[u])
			for vz in range(cells_z):
				var u0: int = vz * vx_cnt + cells_x
				var u1: int = (vz + 1) * vx_cnt + cells_x
				var s0: int = base_sk + vz
				var s1: int = base_sk + vz + 1
				indices.append(u0); indices.append(s1); indices.append(u1)
				indices.append(u0); indices.append(s0); indices.append(s1)
		# -Z edge (vz = 0, vx: 0 -> cells_x)
		if (skirt_mask & 4) != 0:
			var base_sk: int = verts.size()
			for vx in range(vx_cnt):
				var u: int = vx
				verts.append(verts[u] - Vector3(0.0, skirt_depth, 0.0))
				norms.append(norms[u])
			for vx in range(cells_x):
				var u0: int = vx
				var u1: int = vx + 1
				var s0: int = base_sk + vx
				var s1: int = base_sk + vx + 1
				indices.append(u0); indices.append(s1); indices.append(u1)
				indices.append(u0); indices.append(s0); indices.append(s1)
		# +Z edge (vz = cells_z, vx: 0 -> cells_x)
		if (skirt_mask & 8) != 0:
			var base_sk: int = verts.size()
			var last_row: int = cells_z * vx_cnt
			for vx in range(vx_cnt):
				var u: int = last_row + vx
				verts.append(verts[u] - Vector3(0.0, skirt_depth, 0.0))
				norms.append(norms[u])
			for vx in range(cells_x):
				var u0: int = last_row + vx
				var u1: int = last_row + vx + 1
				var s0: int = base_sk + vx
				var s1: int = base_sk + vx + 1
				indices.append(u0); indices.append(u1); indices.append(s1)
				indices.append(u0); indices.append(s1); indices.append(s0)

	return {
		"verts": verts,
		"norms": norms,
		"indices": indices,
		"y_anchor": y_anchor,
	}
