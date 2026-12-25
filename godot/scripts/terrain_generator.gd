@tool
class_name AscentTerrainGen
extends RefCounted

const CHUNK_COLS: int = 32
const DX: float = 2.5
const CHUNK_W: float = CHUNK_COLS * DX

const DY: float = 2.5
const ROWS_PER_BAND: int = 32
const BAND_H: float = DY * ROWS_PER_BAND
const CAVE_CELL_W: float = 140.0
const CAVE_CELL_H: float = 90.0
const ENABLE_STAGE1_WATER: bool = false


static func get_band_sub_y(band_idx: int, b: AscentSettings.StageBounds) -> int:
	return 4 if float(band_idx) * BAND_H <= b.II + 20.0 else 1


static func compute_base_mountain_z(y: float, overall_steepness: float, b: AscentSettings.StageBounds) -> float:
	var inv_steep: float = 1.0 / maxf(0.45, overall_steepness)
	var s1: float = 12.4 * inv_steep
	var s2: float = 2.35 * inv_steep
	var s3: float = 1.78 * inv_steep
	var s4: float = 1.38 * inv_steep

	if y <= 0.0:
		return -y * 13.0 * inv_steep
	if y <= b.II:
		return -y * s1
	var z2: float = -b.II * s1
	if y <= b.III:
		return z2 - (y - b.II) * s2
	var z3: float = z2 - (b.III - b.II) * s2
	if y <= b.IV:
		return z3 - (y - b.III) * s3
	var z4: float = z3 - (b.IV - b.III) * s3
	return z4 - (y - b.IV) * s4


static func _cell_randf(cx: int, cy: int, salt: int) -> float:
	var h: int = (cx * 374761393 + cy * 668265263 + salt * 1442695041) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	h = h ^ (h >> 16)
	return float(h & 0xffffff) / 16777215.0


static func compute_cave_spec_for_cell(cell_x: int, cell_y: int, b: AscentSettings.StageBounds) -> Dictionary:
	if _cell_randf(cell_x, cell_y, 1) > 0.68:
		return {}
	var cx: float = (float(cell_x) + lerpf(0.26, 0.74, _cell_randf(cell_x, cell_y, 2))) * CAVE_CELL_W
	var cy: float = (float(cell_y) + lerpf(0.26, 0.74, _cell_randf(cell_x, cell_y, 3))) * CAVE_CELL_H
	if cy < b.III - 24.0:
		return {}
	var cave_type: int = 0 if _cell_randf(cell_x, cell_y, 4) < 0.52 else 1
	var rx: float = lerpf(5.8, 8.8, _cell_randf(cell_x, cell_y, 5)) if cave_type == 0 else lerpf(6.4, 9.6, _cell_randf(cell_x, cell_y, 5))
	var ry: float = lerpf(4.0, 5.8, _cell_randf(cell_x, cell_y, 6)) if cave_type == 0 else lerpf(4.2, 5.6, _cell_randf(cell_x, cell_y, 6))
	var recess: float = lerpf(6.5, 9.8, _cell_randf(cell_x, cell_y, 7)) if cave_type == 0 else lerpf(2.8, 4.2, _cell_randf(cell_x, cell_y, 7))
	var hood_protrude: float = lerpf(2.2, 3.8, _cell_randf(cell_x, cell_y, 8)) if cave_type == 0 else lerpf(5.0, 7.6, _cell_randf(cell_x, cell_y, 8))
	var yaw: float = (_cell_randf(cell_x, cell_y, 9) - 0.5) * 0.50
	var seed_v: float = float(cell_x * 73 + cell_y * 211) * 0.37 + _cell_randf(cell_x, cell_y, 10) * 19.0
	return {
		"cx": cx,
		"cy": cy,
		"cave_type": cave_type,
		"rx": rx,
		"ry": ry,
		"recess": recess,
		"hood_protrude": hood_protrude,
		"yaw": yaw,
		"seed_v": seed_v,
	}


static func compute_cave_carve_at(x: float, y: float, b: AscentSettings.StageBounds) -> Vector2:
	if y < b.III - 30.0:
		return Vector2.ZERO
	var cell_x: int = floori(x / CAVE_CELL_W)
	var cell_y: int = floori(y / CAVE_CELL_H)
	if _cell_randf(cell_x, cell_y, 1) > 0.68:
		return Vector2.ZERO
	var cx: float = (float(cell_x) + lerpf(0.26, 0.74, _cell_randf(cell_x, cell_y, 2))) * CAVE_CELL_W
	var cy: float = (float(cell_y) + lerpf(0.26, 0.74, _cell_randf(cell_x, cell_y, 3))) * CAVE_CELL_H
	if cy < b.III - 24.0:
		return Vector2.ZERO
	var cave_type: int = 0 if _cell_randf(cell_x, cell_y, 4) < 0.52 else 1
	var rx: float = lerpf(5.8, 8.8, _cell_randf(cell_x, cell_y, 5)) if cave_type == 0 else lerpf(6.4, 9.6, _cell_randf(cell_x, cell_y, 5))
	var ry: float = lerpf(4.0, 5.8, _cell_randf(cell_x, cell_y, 6)) if cave_type == 0 else lerpf(4.2, 5.6, _cell_randf(cell_x, cell_y, 6))
	var dx_c: float = x - cx
	var dy_c: float = y - cy
	var carve_rx: float = rx * 1.15
	if absf(dx_c) >= carve_rx or dy_c <= -3.2 or dy_c >= ry * 1.12:
		return Vector2.ZERO
	var recess: float = lerpf(6.5, 9.8, _cell_randf(cell_x, cell_y, 7)) if cave_type == 0 else lerpf(2.8, 4.2, _cell_randf(cell_x, cell_y, 7))
	var seed_v: float = float(cell_x * 73 + cell_y * 211) * 0.37 + _cell_randf(cell_x, cell_y, 10) * 19.0
	var mx: float = AscentMath.smoothstep_val(1.0, 0.22, absf(dx_c) / carve_rx)
	var my: float = AscentMath.smoothstep_val(-3.2, -0.3, dy_c) * AscentMath.smoothstep_val(ry * 1.12, ry * 0.42, dy_c)
	var carve_w: float = mx * my
	var rock_jit: float = (AscentMath.fbm3d(x * 0.22 + seed_v, y * 0.22, 3.1, 2) - 0.5) * 1.2
	return Vector2(carve_w * (recess + rock_jit * 0.55), carve_w)


static func get_river_center_x(y: float) -> float:
	var meander: float = (AscentMath.fbm3d(y * 0.042 + 2.3, 1.7, 4.1, 2) - 0.5) * 46.0
	return -14.0 + sin(y * 0.078 - 0.55) * 26.0 + meander + sin(y * 0.23 + 1.1) * 7.5


static func get_west_trib_center_x(y: float) -> float:
	var main_x: float = get_river_center_x(y)
	var sep: float = 84.0 * AscentMath.smoothstep_val(33.0, 82.0, y) + sin(y * 0.34 + 0.9) * 8.5 * AscentMath.smoothstep_val(33.0, 52.0, y)
	return main_x - sep


static func get_east_brook_center_x(y: float) -> float:
	var meander: float = (AscentMath.fbm3d(y * 0.048 - 6.1, 3.3, 1.9, 2) - 0.5) * 38.0
	return 126.0 + sin(y * 0.092 + 1.35) * 22.0 + meander + cos(y * 0.26 - 0.75) * 6.5


static func get_lake_centers(_b: AscentSettings.StageBounds) -> Array[Vector4]:
	# Smooth inline river pools replace bolted-on side circles (eliminates sharp 90-deg shoreline blobs)
	return []


static func get_pond_centers(b: AscentSettings.StageBounds) -> Array[Vector4]:
	# Vector4(x, y, rx, ry) for 2 secluded off-stream alpine forest ponds
	var yp_w: float = clampf(b.II * 0.36, 26.0, 38.0)
	var yp_e: float = clampf(b.II * 0.24, 18.0, 26.0)
	return [
		Vector4(-108.0, yp_w, 18.0, 2.05),
		Vector4(60.0, yp_e, 16.5, 1.95),
	]


static func get_trail_center_x(y: float, b: AscentSettings.StageBounds = null) -> float:
	var rcx: float = get_river_center_x(y)
	var offset: float = 34.0 + sin(y * 0.15 + 0.6) * 8.5 + cos(y * 0.42 - 0.4) * 3.4
	if b != null:
		for lk in get_lake_centers(b):
			if lk.x < 65.0:
				var dy_l: float = absf(y - lk.y) / (lk.w * 1.55)
				if dy_l < 1.0:
					var east_clear: float = (lk.x + lk.z * 1.32 + 10.5) - rcx
					offset = maxf(offset, offset + (east_clear - offset) * (1.0 - dy_l * dy_l))
		for pd in get_pond_centers(b):
			if pd.x > 25.0:
				var dy_p: float = absf(y - pd.y) / (pd.w * 1.50)
				if dy_p < 1.0:
					var max_tx: float = pd.x - pd.z * 1.25 - 8.5 * (1.0 - dy_p * dy_p)
					offset = minf(offset, max_tx - rcx)
	return rcx + maxf(offset, 24.0)


static func get_trail_info_at(x: float, y: float, b: AscentSettings.StageBounds) -> Vector2:
	if y < -16.0 or y > b.II + 10.0:
		return Vector2(0.0, 0.0)
	var cx: float = get_trail_center_x(y, b)
	var half_w: float = 2.7 + 0.75 * sin(y * 0.52 + 0.4)
	var dist_x: float = absf(x - cx)
	var fade_alt: float = (1.0 - AscentMath.smoothstep_val(b.II - 8.0, b.II + 8.0, y)) * AscentMath.smoothstep_val(-14.0, -2.0, y)
	var w: float = (1.0 - AscentMath.smoothstep_val(half_w * 0.50, half_w + 2.2, dist_x)) * fade_alt
	return Vector2(cx, w)


static func _surface_z_for_ref_x(ref_x: float, y: float, overall_steepness: float, b: AscentSettings.StageBounds) -> float:
	var base_z: float = compute_base_mountain_z(y, overall_steepness, b)
	var wz: float = base_z * 0.30
	var macro_bed: float = (AscentMath.fbm3d(ref_x * 0.0034 + 5.1, y * 0.0036, wz * 0.0034 - 2.3, 3) - 0.5) * 68.0
	return base_z + macro_bed - 2.4


# Backwards-compatible centerline water Z for West Main River
static func get_river_surface_z(y: float, overall_steepness: float, b: AscentSettings.StageBounds) -> float:
	return _surface_z_for_ref_x(get_river_center_x(y), y, overall_steepness, b)


# Returns Vector4(nearest_water_center_x, water_mask, corridor_mask, calm_pond_weight)
static func get_river_info_at(x: float, y: float, b: AscentSettings.StageBounds) -> Vector4:
	if not ENABLE_STAGE1_WATER or y < -26.0 or y > b.II + 16.0:
		return Vector4(0.0, 0.0, 0.0, 0.0)

	var rcx_w: float = get_river_center_x(y)
	var rcx_e: float = get_east_brook_center_x(y)
	var alt_fade_w: float = (1.0 - AscentMath.smoothstep_val(b.II + 2.0, b.II + 14.0, y)) * AscentMath.smoothstep_val(-24.0, -10.0, y)
	var alt_fade_e: float = (1.0 - AscentMath.smoothstep_val(b.II - 2.0, b.II + 8.0, y)) * AscentMath.smoothstep_val(-20.0, -8.0, y)
	if alt_fade_w <= 0.001 and alt_fade_e <= 0.001:
		return Vector4(rcx_w, 0.0, 0.0, 0.0)

	# 1. West Main River (one clean organic meandering stream with smooth inline scenic mountain pools)
	var gorge_taper_w: float = 1.0 - 0.42 * AscentMath.smoothstep_val(b.II - 10.0, b.II + 10.0, y)
	var bank_pinch: float = 1.0 + 0.24 * sin(y * 0.42 - 0.8) + 0.12 * cos(y * 0.82 + 0.5)
	var pool_a: float = exp(-pow((y - clampf(b.II * 0.22, 16.0, 26.0)) / 4.2, 2.0))
	var pool_b: float = exp(-pow((y - clampf(b.II * 0.56, 44.0, 60.0)) / 5.0, 2.0))
	var pool_swell: float = maxf(pool_a * 5.8, pool_b * 7.2)
	var stream_w_west: float = (4.6 * bank_pinch + pool_swell) * gorge_taper_w
	var dx_w: float = absf(x - rcx_w)
	var mask_west: float = (1.0 - AscentMath.smoothstep_val(stream_w_west * 0.48, stream_w_west + 3.0, dx_w)) * alt_fade_w
	var corr_west: float = (1.0 - AscentMath.smoothstep_val(stream_w_west + 3.0, stream_w_west + 18.0, dx_w)) * alt_fade_w

	# 1b. West Mountain Tributary feeding seamlessly into West River around y ~ 36m
	var rcx_t: float = get_west_trib_center_x(y)
	var trib_active: float = AscentMath.smoothstep_val(31.0, 44.0, y) * (1.0 - AscentMath.smoothstep_val(b.II - 6.0, b.II + 8.0, y))
	var stream_w_trib: float = (2.65 + 0.65 * sin(y * 0.72 + 1.1)) * (1.0 - 0.40 * AscentMath.smoothstep_val(b.II - 12.0, b.II + 4.0, y))
	var dx_t: float = absf(x - rcx_t)
	var mask_trib: float = (1.0 - AscentMath.smoothstep_val(stream_w_trib * 0.50, stream_w_trib + 2.2, dx_t)) * trib_active
	var corr_trib: float = (1.0 - AscentMath.smoothstep_val(stream_w_trib + 2.2, stream_w_trib + 13.0, dx_t)) * trib_active

	# 2. East Mountain Brook (winding creek + varied pools)
	var gorge_taper_e: float = 1.0 - 0.50 * AscentMath.smoothstep_val(b.II - 12.0, b.II + 6.0, y)
	var stream_w_east: float = (3.15 + 0.95 * cos(y * 0.56 - 0.4)) * gorge_taper_e
	var dx_e: float = absf(x - rcx_e)
	var mask_east: float = (1.0 - AscentMath.smoothstep_val(stream_w_east * 0.52, stream_w_east + 2.4, dx_e)) * alt_fade_e
	var corr_east: float = (1.0 - AscentMath.smoothstep_val(stream_w_east + 2.4, stream_w_east + 14.5, dx_e)) * alt_fade_e

	# 3. Irregular Multi-Lobed Cove Lakes & Crescent Tarns + Central Lake Islet
	var lake_w: float = 0.0
	var lake_corridor: float = 0.0
	var nearest_x: float = rcx_w
	var best_w_ref: float = mask_west
	if mask_trib > best_w_ref:
		best_w_ref = mask_trib
		nearest_x = rcx_t
	if mask_east > best_w_ref:
		best_w_ref = mask_east
		nearest_x = rcx_e

	var all_basins: Array[Vector4] = []
	var lake_list: Array[Vector4] = get_lake_centers(b)
	all_basins.append_array(lake_list)
	all_basins.append_array(get_pond_centers(b))
	for li in all_basins.size():
		var lk: Vector4 = all_basins[li]
		var dx_l: float = (x - lk.x) / lk.z
		var dy_l: float = (y - lk.y) / lk.w
		if absf(dx_l) > 2.2 or absf(dy_l) > 2.2:
			continue
		var ang: float = atan2(dy_l, dx_l)
		var shore_jit: float = (AscentMath.fbm3d(x * 0.048 + lk.y * 0.7, y * 0.092 - lk.x * 0.03, 2.7, 2) - 0.5) * 0.32
		var organic_mod: float = 1.0 + 0.22 * sin(ang * 2.0 + lk.y * 0.4) + 0.16 * cos(ang * 3.0 - lk.x * 0.12) + 0.10 * sin(ang * 5.0 + lk.z) + shore_jit
		var rad_l: float = sqrt(dx_l * dx_l + dy_l * dy_l) / maxf(0.55, organic_mod)
		var lw: float = (1.0 - AscentMath.smoothstep_val(0.52, 1.0, rad_l)) * alt_fade_w
		# Carve a natural grassy/rocky islet inside the broad middle cove lake (li == 1)
		if li == 1:
			var ix: float = (x - (lk.x + 5.5)) / 6.2
			var iy: float = (y - (lk.y - 0.15)) / 0.78
			var islet_r: float = sqrt(ix * ix + iy * iy)
			lw *= AscentMath.smoothstep_val(0.55, 1.18, islet_r)
		var lc: float = (1.0 - AscentMath.smoothstep_val(0.94, 1.62, rad_l)) * alt_fade_w
		lake_w = maxf(lake_w, lw)
		lake_corridor = maxf(lake_corridor, lc)
		if lw > best_w_ref:
			best_w_ref = lw
			nearest_x = lk.x

	var water_mask: float = clampf(maxf(maxf(mask_west, mask_trib), maxf(mask_east, lake_w)), 0.0, 1.0)
	var corridor_mask: float = clampf(maxf(maxf(corr_west, corr_trib), maxf(corr_east, lake_corridor)), 0.0, 1.0)
	return Vector4(nearest_x, water_mask, corridor_mask, lake_w)


# Smooth C-continuous shoreline water Z blended cleanly across all rivers, tributaries & ponds
static func get_water_surface_z_at(x: float, y: float, overall_steepness: float, b: AscentSettings.StageBounds) -> float:
	var rcx_w: float = get_river_center_x(y)
	var rcx_t: float = get_west_trib_center_x(y)
	var rcx_e: float = get_east_brook_center_x(y)
	var dw: float = (x - rcx_w) / 44.0
	var dt: float = (x - rcx_t) / 36.0
	var de: float = (x - rcx_e) / 42.0
	var ww: float = exp(-dw * dw) + 0.0001
	var wt: float = exp(-dt * dt) * AscentMath.smoothstep_val(31.0, 44.0, y)
	var we: float = exp(-de * de)
	var w_sum: float = ww + wt + we
	var z_sum: float = (
		_surface_z_for_ref_x(rcx_w, y, overall_steepness, b) * ww
		+ _surface_z_for_ref_x(rcx_t, y, overall_steepness, b) * wt
		+ _surface_z_for_ref_x(rcx_e, y, overall_steepness, b) * we
	)
	for pd in get_pond_centers(b):
		var dpx: float = (x - pd.x) / (pd.z * 1.95)
		var dpy: float = (y - pd.y) / (pd.w * 2.15)
		var wp: float = exp(-(dpx * dpx + dpy * dpy) * 1.6) * 2.4
		if wp > 0.0002:
			w_sum += wp
			z_sum += _surface_z_for_ref_x(pd.x, y, overall_steepness, b) * wp
	return z_sum / w_sum


static func compute_mountain_z(
	x: float,
	y: float,
	overall_steepness: float,
	cliff_coverage: float,
	pass_width: float,
	cliff_relief: float,
	b: AscentSettings.StageBounds
) -> float:
	var base_z: float = compute_base_mountain_z(y, overall_steepness, b)
	var wz: float = base_z * 0.30

	var t2: float = AscentMath.smoothstep_val(b.II - 10.0, b.II + 28.0, y)
	var t3: float = AscentMath.smoothstep_val(b.III - 16.0, b.III + 38.0, y)
	var t4: float = AscentMath.smoothstep_val(b.IV - 20.0, b.IV + 50.0, y)

	var spawn_calm: float = AscentMath.smoothstep_val(14.0, 34.0, sqrt(x * x + (y - 4.0) * (y - 4.0)))

	var warp_macro_x: float = (AscentMath.fbm3d(x * 0.0036 + 3.1, y * 0.0036 + 7.4, wz * 0.0028 + 1.2, 2) - 0.5) * 52.0
	var warp_macro_y: float = (AscentMath.fbm3d(x * 0.0036 - 4.8, y * 0.0036 + 2.1, wz * 0.0028 + 5.7, 2) - 0.5) * 40.0
	var warp_fine_x: float = (AscentMath.fbm3d(x * 0.012 + 9.2, y * 0.012 - 3.4, wz * 0.008 + 2.1, 2) - 0.5) * 14.0
	var warp_fine_y: float = (AscentMath.fbm3d(x * 0.012 - 6.7, y * 0.012 + 8.3, wz * 0.008 - 4.4, 2) - 0.5) * 12.0

	var px: float = x + warp_macro_x + warp_fine_x
	var py: float = y + warp_macro_y + warp_fine_y

	var macro: float = (AscentMath.fbm3d(x * 0.0034 + 5.1, y * 0.0036, wz * 0.0034 - 2.3, 3) - 0.5) * (68.0 + t2 * 36.0 + t3 * 22.0 + t4 * 16.0)

	var zone_broad: float = AscentMath.fbm3d(px * 0.0052 + 11.4, py * 0.0058 - 5.2, wz * 0.0032 + 3.1, 3)
	var zone_medium: float = AscentMath.fbm3d(px * 0.0135 - 7.3, py * 0.0145 + 4.9, wz * 0.0065 - 1.8, 2)
	var zone_mix: float = zone_broad * 0.58 + zone_medium * 0.42

	var region_gentle: float = AscentMath.smoothstep_val(0.38, 0.62, AscentMath.fbm3d(x * 0.0040 + 41.7, y * 0.0042 - 19.3, 3.3, 2))
	if overall_steepness <= 0.85 and cliff_coverage <= 0.80:
		region_gentle = maxf(region_gentle, 0.88)
	var eff_cliff_cov: float = lerpf(cliff_coverage, cliff_coverage * 0.56, region_gentle)
	var eff_pass_w: float = lerpf(pass_width, pass_width * 1.55, region_gentle)
	var eff_cliff_rel: float = lerpf(cliff_relief, cliff_relief * 0.62, region_gentle)

	var pass_noise: float = AscentMath.fbm3d((x + warp_macro_x) * 0.0050 + 17.3, (y + warp_macro_y) * 0.0042 - 9.1, 2.4, 2)
	var pass_half: float = 0.044 * eff_pass_w
	var in_pass: float = 1.0 - AscentMath.smoothstep_val(pass_half * 0.35, pass_half * 1.45, absf(pass_noise - 0.5))

	var raw_coverage: float = clampf((0.20 + 0.32 * t2 + 0.18 * t3 + 0.14 * t4) * eff_cliff_cov, 0.08, 0.94)
	var cliff_thresh: float = 0.67 - raw_coverage * 0.36
	var cliff_mask: float = AscentMath.smoothstep_val(cliff_thresh - 0.105, cliff_thresh + 0.115, zone_mix) * (1.0 - in_pass * 0.90) * spawn_calm

	var height_var: float = AscentMath.smoothstep_val(0.20, 0.80, AscentMath.fbm3d(px * 0.0054 - 8.2, py * 0.0054 + 6.7, 4.5, 2))
	var patch_intensity: float = 0.45 + height_var * 1.25

	var style_var: float = AscentMath.fbm3d(px * 0.0055 + 19.1, py * 0.0055 - 12.4, 7.2, 2)
	var skew_dir: float = (AscentMath.fbm3d(px * 0.0042 - 3.9, py * 0.0042 + 14.2, 2.8, 2) - 0.5) * 2.0

	var ridge_primary: float = minf(0.84, AscentMath.ridged_fbm3d(px * 0.0102 - 3.7, py * 0.0122, wz * 0.0085 + 8.4, 3))
	var boulder_mass: float = AscentMath.smoothstep_val(0.26, 0.74, AscentMath.fbm3d(px * 0.025 + 3.2, py * 0.026 - 5.1, wz * 0.020, 2))
	var boulder_facet: float = AscentMath.fbm3d(px * 0.044 - 1.7, py * 0.044 + 6.4, wz * 0.036, 2)
	var ridge_diagonal: float = minf(
		0.82,
		AscentMath.ridged_fbm3d(
			(px + py * skew_dir * 0.55) * 0.014 + 2.4,
			(py - px * skew_dir * 0.45) * 0.016 - 6.1,
			wz * 0.012 + 3.9,
			2
		)
	)

	var pass_damp: float = 1.0 - in_pass * 0.65
	var spurs: float = ridge_primary * (17.0 + t2 * 18.0 + t3 * 13.0 + t4 * 10.0) * (0.62 + cliff_mask * 0.78) * pass_damp * lerpf(1.0, 0.58, region_gentle)

	var crag_tier: float = AscentMath.smoothstep_val(0.28, 0.76, zone_medium) * 0.70 + boulder_mass * 0.72
	var rib_profile: float = 0.35 + ridge_primary * 0.72 + ridge_diagonal * 0.55
	var boulder_profile: float = 0.38 + boulder_mass * 0.85 + (boulder_facet - 0.5) * 0.60

	var w_tier: float = AscentMath.smoothstep_val(0.55, 0.25, style_var)
	var w_boulder: float = AscentMath.smoothstep_val(0.45, 0.75, style_var)
	var w_rib: float = maxf(0.0, 1.0 - w_tier - w_boulder)
	var patch_profile: float = crag_tier * w_tier + rib_profile * w_rib + boulder_profile * w_boulder

	var stage_relief: float = (0.52 + 0.52 * t2 + 0.34 * t3 + 0.26 * t4) * eff_cliff_rel
	var raw_bastion: float = cliff_mask * stage_relief * patch_intensity * 18.5 * patch_profile
	var bastion_z: float = 32.0 * tanh(raw_bastion / 32.0)

	var pass_carve: float = in_pass * (5.0 + t2 * 4.5 + t3 * 3.5) * spawn_calm

	var boulder_surface: float = (boulder_facet - 0.5) * 6.4 + (boulder_mass - 0.5) * 4.2
	var fine: float = ((AscentMath.fbm3d(x * 0.032 + 2.2, y * 0.032, wz * 0.032 + 6.1, 2) - 0.5) * 3.0 + boulder_surface * cliff_mask) * (0.55 + 0.55 * cliff_mask) * lerpf(1.0, 0.65, region_gentle)

	var s1_meadow: float = (1.0 - t2) * spawn_calm
	var meadow_z: float = 0.0
	var river_info: Vector4 = get_river_info_at(x, y, b)
	var water_mask: float = river_info.y
	var corridor_mask: float = river_info.z
	var lake_w: float = river_info.w
	var trail_w: float = get_trail_info_at(x, y, b).y
	if s1_meadow > 0.001:
		var m_broad: float = (AscentMath.fbm3d(x * 0.0085 + 2.3, base_z * 0.0050 - 4.1, 1.7, 3) - 0.5) * 84.0
		var m_ridge: float = (AscentMath.ridged_fbm3d(x * 0.011 - 5.4, base_z * 0.0065 + 8.2, 3.4, 2) - 0.42) * 46.0
		var m_knoll: float = (AscentMath.fbm3d(x * 0.025 - 7.1, base_z * 0.014 + 3.8, 5.2, 2) - 0.5) * 26.0
		var m_rough: float = (AscentMath.fbm3d(x * 0.062 + 1.2, base_z * 0.032 - 2.4, 9.1, 2) - 0.5) * 9.5
		var flatten_s1: float = 1.0 - clampf(maxf(corridor_mask * 0.96, trail_w * 0.72), 0.0, 0.96)
		meadow_z = 115.0 * tanh((m_broad + (m_ridge + m_knoll) * (0.45 + 0.55 * flatten_s1) + m_rough * flatten_s1) / 115.0) * s1_meadow

	var raw_z: float = base_z + macro + spurs + bastion_z - pass_carve + fine + meadow_z
	if corridor_mask > 0.001:
		var z_water: float = get_water_surface_z_at(x, y, overall_steepness, b)
		var bank_shelf_z: float = z_water + 0.42
		var shallow_bed_z: float = z_water - lerpf(1.45, 3.70, lake_w)
		var basin_z: float = lerpf(bank_shelf_z, shallow_bed_z, AscentMath.smoothstep_val(0.02, 0.88, water_mask))
		raw_z = lerpf(raw_z, basin_z, corridor_mask)
		var clamp_w: float = AscentMath.smoothstep_val(0.08, 0.44, water_mask)
		if clamp_w > 0.001:
			var max_bed_z: float = z_water - 0.16 - water_mask * 1.15 - lake_w * 1.85
			raw_z = lerpf(raw_z, minf(raw_z, max_bed_z), clamp_w)

	var cave_carve: float = compute_cave_carve_at(x, y, b).x
	return raw_z - cave_carve


static func compute_ice_factor(x: float, y: float, overall_steepness: float, b: AscentSettings.StageBounds) -> float:
	if y < b.III + 4.0:
		return 0.0
	var wz: float = compute_base_mountain_z(y, overall_steepness, b) * 0.35
	var ice_noise: float = AscentMath.fbm3d(x * 0.015 + 14.2, y * 0.015, wz * 0.015 - 7.1, 2)
	var thresh: float = 0.58 if y < b.IV else 0.52
	return AscentMath.smoothstep_val(thresh - 0.04, thresh + 0.05, ice_noise) * AscentMath.smoothstep_val(b.III + 4.0, b.III + 38.0, y)


static func compute_vertex_color(
	x: float,
	y: float,
	z: float,
	z_below: float,
	overall_steepness: float,
	b: AscentSettings.StageBounds,
	dy_step: float = DY,
	base_z_hint: float = NAN
) -> Color:
	var base_z: float = compute_base_mountain_z(y, overall_steepness, b) if is_nan(base_z_hint) else base_z_hint
	var wz: float = base_z * 0.35
	var patch: float = AscentMath.fbm3d(x * 0.025, y * 0.025, wz * 0.025, 2)
	var clump: float = AscentMath.fbm3d(x * 0.032 - 6.3, y * 0.032 + 1.9, wz * 0.022, 2)
	var grain: float = AscentMath.fbm3d(x * 0.090 + 2.7, y * 0.090 - 4.1, wz * 0.06, 2)
	var strata: float = AscentMath.fbm3d(x * 0.008 - 2.1, y * 0.045 + 3.7, wz * 0.008, 2)
	var dz: float = z_below - z
	var flat_factor: float = clampf(dz / (dy_step * 1.65), 0.0, 1.0)

	var rock_grain: float = (grain - 0.5) * 0.032 + (clump - 0.5) * 0.024
	var steep_dark: float = 0.042 + strata * 0.032 + patch * 0.024 + rock_grain
	var scree_light: float = 0.092 + patch * 0.046 + strata * 0.018 + rock_grain
	var rock_r: float = maxf(0.025, steep_dark + (scree_light - steep_dark) * flat_factor)
	var rock_g: float = rock_r * 1.01 + 0.003
	var rock_b: float = rock_r * 1.06 + 0.006

	var cr: float = rock_r
	var cg: float = rock_g
	var cb: float = rock_b

	# Stage I grounded olive moss, golden meadow grass, deep pine-needle duff, warm soil clearings & riverbeds
	if y < b.II + 150.0:
		var macro_meander: float = (AscentMath.fbm3d(x * 0.0055 + 3.1, y * 0.0065 - 1.7, 1.4, 3) - 0.5) * 145.0
		var soil_y: float = y + macro_meander + (clump - 0.5) * 28.0 + (grain - 0.5) * 12.0

		var grass_zone: float = 1.0 - AscentMath.smoothstep_val(b.II - 32.0, b.II + 20.0, soil_y)
		var meadow_score: float = grass_zone * 0.72 + clump * 0.20 + grain * 0.14 + (flat_factor - 0.45) * 0.24
		var grass_weight: float = AscentMath.smoothstep_val(0.26, 0.76, meadow_score) * AscentMath.smoothstep_val(0.30, 0.68, flat_factor)

		var dirt_allowed: float = AscentMath.smoothstep_val(b.II - 38.0, b.II - 18.0, y)
		var dirt_band_in: float = AscentMath.smoothstep_val(b.II - 36.0, b.II - 2.0, soil_y)
		var dirt_band_out: float = 1.0 - AscentMath.smoothstep_val(b.II + 10.0, b.II + 58.0, soil_y)
		var soil_score: float = dirt_band_in * dirt_band_out * 0.72 + clump * 0.22 + grain * 0.14 + (1.0 - grass_weight) * 0.12
		var dirt_weight: float = AscentMath.smoothstep_val(0.30, 0.78, soil_score) * dirt_allowed * AscentMath.smoothstep_val(0.22, 0.66, flat_factor) * (1.0 - grass_weight * 0.86)

		if dirt_weight > 0.001:
			# Cool weathered alpine slate-soil & mountain scree transition (replaces harsh orange-rust dirt)
			var dirt_r: float = 0.088 + patch * 0.028 + (grain - 0.5) * 0.018
			var dirt_g: float = 0.078 + patch * 0.024 + (grain - 0.5) * 0.015
			var dirt_b: float = 0.068 + patch * 0.020
			cr = rock_r + (dirt_r - rock_r) * dirt_weight
			cg = rock_g + (dirt_g - rock_g) * dirt_weight
			cb = rock_b + (dirt_b - rock_b) * dirt_weight

		if grass_weight > 0.001:
			# Cold Northern Alpine meadow turf: cool deep spruce-moss, misty sage & muted frosted sedge
			var meadow_sun: float = AscentMath.smoothstep_val(0.24, 0.78, AscentMath.fbm3d(x * 0.015 - 4.2, z * 0.011 + 6.7, 2.1, 2))
			var frost_sedge: float = AscentMath.smoothstep_val(0.46, 0.78, AscentMath.fbm3d(x * 0.014 + 13.1, z * 0.010 - 5.3, 4.7, 2))
			var pine_humus: float = AscentMath.smoothstep_val(0.46, 0.76, AscentMath.fbm3d(x * 0.019 + 9.3, z * 0.015 - 3.4, 5.1, 2))
			var grass_r: float = 0.046 + patch * 0.022 + meadow_sun * 0.028 + frost_sedge * 0.040 + (grain - 0.5) * 0.014
			var grass_g: float = 0.094 + patch * 0.032 + meadow_sun * 0.034 + frost_sedge * 0.024 + (grain - 0.5) * 0.018
			var grass_b: float = 0.056 + patch * 0.018 + (1.0 - meadow_sun) * 0.016 + frost_sedge * 0.018
			var humus_r: float = 0.076 + patch * 0.022 + (grain - 0.5) * 0.014
			var humus_g: float = 0.062 + patch * 0.018 + (grain - 0.5) * 0.010
			var humus_b: float = 0.046 + patch * 0.012
			grass_r = lerpf(grass_r, humus_r, pine_humus * 0.76)
			grass_g = lerpf(grass_g, humus_g, pine_humus * 0.76)
			grass_b = lerpf(grass_b, humus_b, pine_humus * 0.76)
			cr = cr + (grass_r - cr) * grass_weight
			cg = cg + (grass_g - cg) * grass_weight
			cb = cb + (grass_b - cb) * grass_weight

		# Cool rocky dark-loam forest clearings & alpine gravel openings
		if y < b.II + 4.0:
			var dirt_clearing_n: float = AscentMath.fbm3d(x * 0.018 - 11.4, z * 0.014 + 8.9, 6.3, 3)
			var dirt_patch_w: float = AscentMath.smoothstep_val(0.54, 0.70, dirt_clearing_n) * (1.0 - AscentMath.smoothstep_val(b.II - 12.0, b.II + 6.0, y))
			if dirt_patch_w > 0.01:
				var dp_r: float = 0.092 + patch * 0.026 + (grain - 0.5) * 0.018
				var dp_g: float = 0.078 + patch * 0.022 + (grain - 0.5) * 0.014
				var dp_b: float = 0.062 + patch * 0.016 + (grain - 0.5) * 0.010
				cr = lerpf(cr, dp_r, dirt_patch_w * 0.88)
				cg = lerpf(cg, dp_g, dirt_patch_w * 0.88)
				cb = lerpf(cb, dp_b, dirt_patch_w * 0.88)

		var trail_col_w: float = get_trail_info_at(x, y, b).y
		if trail_col_w > 0.01:
			var t_r: float = 0.118 + (grain - 0.5) * 0.022 + patch * 0.018
			var t_g: float = 0.098 + (grain - 0.5) * 0.018 + patch * 0.014
			var t_b: float = 0.078 + (grain - 0.5) * 0.014 + patch * 0.010
			var tw_blend: float = clampf(trail_col_w * 0.90, 0.0, 1.0)
			cr = lerpf(cr, t_r, tw_blend)
			cg = lerpf(cg, t_g, tw_blend)
			cb = lerpf(cb, t_b, tw_blend)

		var r_info_c: Vector4 = get_river_info_at(x, y, b)
		var r_w_c: float = r_info_c.y
		var r_c_c: float = r_info_c.z
		if r_w_c > 0.005 or r_c_c > 0.06:
			var edge_jit: float = (grain - 0.5) * 0.14 + (patch - 0.5) * 0.10
			var bank_moss_w: float = AscentMath.smoothstep_val(0.06, 0.58, r_c_c + edge_jit) * (1.0 - AscentMath.smoothstep_val(0.08, 0.42, r_w_c))
			var shore_w: float = AscentMath.smoothstep_val(0.02, 0.38, r_w_c + edge_jit * 0.4) * (1.0 - AscentMath.smoothstep_val(0.30, 0.72, r_w_c))
			var bed_w: float = AscentMath.smoothstep_val(0.24, 0.72, r_w_c)
			var moss_r: float = 0.044 + grain * 0.020 + patch * 0.014
			var moss_g: float = 0.096 + grain * 0.028 + patch * 0.022
			var moss_b: float = 0.026 + grain * 0.010
			var mud_r: float = 0.078 + grain * 0.026 + patch * 0.018
			var mud_g: float = 0.068 + grain * 0.020 + patch * 0.012
			var mud_b: float = 0.044 + grain * 0.012
			var peb_speck: float = grain * 0.62 + patch * 0.38
			var peb_r: float = 0.064 + peb_speck * 0.056
			var peb_g: float = 0.072 + peb_speck * 0.052
			var peb_b: float = 0.076 + peb_speck * 0.048
			cr = lerpf(cr, moss_r, bank_moss_w * 0.68)
			cg = lerpf(cg, moss_g, bank_moss_w * 0.68)
			cb = lerpf(cb, moss_b, bank_moss_w * 0.68)
			cr = lerpf(cr, mud_r, shore_w * 0.68)
			cg = lerpf(cg, mud_g, shore_w * 0.68)
			cb = lerpf(cb, mud_b, shore_w * 0.68)
			cr = lerpf(cr, peb_r, bed_w * 0.90)
			cg = lerpf(cg, peb_g, bed_w * 0.90)
			cb = lerpf(cb, peb_b, bed_w * 0.90)

	var snow_allowed: float = AscentMath.smoothstep_val(b.III - 34.0, b.III - 4.0, y)
	var fr: float = cr
	var fg: float = cg
	var fb: float = cb

	if snow_allowed > 0.001:
		var snow_warp_large: float = (AscentMath.fbm3d(x * 0.0046 + 4.2, y * 0.0052 - 8.1, 2.3, 3) - 0.5) * 195.0
		var snow_warp_med: float = (AscentMath.fbm3d(x * 0.016 - 3.1, y * 0.016 + 5.7, 6.1, 2) - 0.5) * 76.0
		var snow_y: float = y + snow_warp_large + snow_warp_med + (flat_factor - 0.5) * 16.0
		var snow_blend_start: float = b.III - 44.0
		if snow_y > snow_blend_start:
			var snow_drift_patch: float = AscentMath.smoothstep_val(0.35, 0.65, AscentMath.fbm3d(x * 0.011 + 7.1, y * 0.011 + 1.9, 3.3, 2))
			var snow_blend_end: float = b.III + 105.0
			var alt_snow: float = AscentMath.smoothstep_val(snow_blend_start, snow_blend_end, snow_y) * snow_allowed
			var snow_slope_hold: float = AscentMath.smoothstep_val(0.24, 0.78, flat_factor)
			var drift_mod: float = 0.45 + 0.55 * snow_drift_patch
			var snow_mix: float = clampf(alt_snow * drift_mod * (0.04 + snow_slope_hold * 0.94) * (0.76 + patch * 0.40), 0.0, 1.0)
			fr = cr + (0.88 - cr) * snow_mix
			fg = cg + (0.92 - cg) * snow_mix
			fb = cb + (0.97 - cb) * snow_mix

	var cave_interior: float = AscentMath.smoothstep_val(0.18, 0.65, compute_cave_carve_at(x, y, b).y)
	var ice: float = compute_ice_factor(x, y, overall_steepness, b) * maxf(0.0, 1.0 - flat_factor * 1.15) * (1.0 - cave_interior)
	if ice > 0.01:
		fr = fr + (0.24 + patch * 0.08 - fr) * ice
		fg = fg + (0.52 + patch * 0.10 - fg) * ice
		fb = fb + (0.80 + patch * 0.08 - fb) * ice

	if cave_interior > 0.01:
		var cave_granite: float = 0.042 + grain * 0.018
		fr = lerpf(fr, cave_granite, cave_interior)
		fg = lerpf(fg, cave_granite * 1.06, cave_interior)
		fb = lerpf(fb, cave_granite * 1.20, cave_interior)

	return Color(fr, fg, fb, 1.0)


static func build_terrain_mesh_arrays(
	chunk_x: int,
	band_idx: int,
	steepness: float,
	cliff_cov: float,
	pass_w: float,
	cliff_rel: float,
	b: AscentSettings.StageBounds
) -> Dictionary:
	var x_start: float = float(chunk_x) * CHUNK_W
	var y_start: float = float(band_idx) * BAND_H
	var sub_y: int = get_band_sub_y(band_idx, b)
	var band_rows: int = ROWS_PER_BAND * sub_y
	var dy_step: float = DY / float(sub_y)

	var row_stride: int = CHUNK_COLS + 1
	var ext_rows: int = band_rows + 2
	var ext_z := PackedFloat32Array()
	ext_z.resize(ext_rows * row_stride)

	for er in ext_rows:
		var wy: float = y_start + float(er - 1) * dy_step
		var base_er: int = er * row_stride
		for c in row_stride:
			var wx: float = x_start + float(c) * DX
			ext_z[base_er + c] = compute_mountain_z(wx, wy, steepness, cliff_cov, pass_w, cliff_rel, b)

	var heights := PackedFloat32Array()
	heights.resize((band_rows + 1) * row_stride)
	var grid_p := PackedVector3Array()
	grid_p.resize((band_rows + 1) * row_stride)
	var grid_c := PackedColorArray()
	grid_c.resize((band_rows + 1) * row_stride)

	for r in band_rows + 1:
		var wy: float = y_start + float(r) * dy_step
		var base_z_row: float = compute_base_mountain_z(wy, steepness, b)
		var row_base: int = r * row_stride
		var cur_er_base: int = (r + 1) * row_stride
		var prev_er_base: int = r * row_stride
		for c in row_stride:
			var wx: float = x_start + float(c) * DX
			var wz: float = ext_z[cur_er_base + c]
			var z_below: float = ext_z[prev_er_base + c]
			var g_idx: int = row_base + c
			heights[g_idx] = wz
			grid_p[g_idx] = Vector3(wx, wy, wz)
			grid_c[g_idx] = compute_vertex_color(wx, wy, wz, z_below, steepness, b, dy_step, base_z_row)

	var vert_count: int = band_rows * CHUNK_COLS * 6
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	verts.resize(vert_count)
	normals.resize(vert_count)
	colors.resize(vert_count)

	var smooth_stage1: bool = (sub_y > 1)
	var grid_n := PackedVector3Array()
	if smooth_stage1:
		grid_n.resize((band_rows + 1) * row_stride)
		for gi in grid_n.size():
			grid_n[gi] = Vector3.ZERO
		for r in band_rows:
			var r0_b: int = r * row_stride
			var r1_b: int = (r + 1) * row_stride
			for c in CHUNK_COLS:
				var i00: int = r0_b + c
				var i10: int = i00 + 1
				var i01: int = r1_b + c
				var i11: int = i01 + 1
				var p00s: Vector3 = grid_p[i00]
				var p10s: Vector3 = grid_p[i10]
				var p01s: Vector3 = grid_p[i01]
				var p11s: Vector3 = grid_p[i11]
				var fn_a: Vector3 = (p10s - p00s).cross(p01s - p00s)
				var fn_b: Vector3 = (p11s - p10s).cross(p01s - p10s)
				grid_n[i00] += fn_a
				grid_n[i01] += fn_a + fn_b
				grid_n[i10] += fn_a + fn_b
				grid_n[i11] += fn_b
		for gi in grid_n.size():
			grid_n[gi] = grid_n[gi].normalized() if grid_n[gi].length_squared() > 1e-8 else Vector3.UP

	var idx: int = 0
	for r in band_rows:
		var r0_base: int = r * row_stride
		var r1_base: int = (r + 1) * row_stride
		for c in CHUNK_COLS:
			var i00: int = r0_base + c
			var i10: int = i00 + 1
			var i01: int = r1_base + c
			var i11: int = i01 + 1
			var p00: Vector3 = grid_p[i00]
			var p10: Vector3 = grid_p[i10]
			var p01: Vector3 = grid_p[i01]
			var p11: Vector3 = grid_p[i11]
			var c00: Color = grid_c[i00]
			var c10: Color = grid_c[i10]
			var c01: Color = grid_c[i01]
			var c11: Color = grid_c[i11]

			if absf(p00.z - p11.z) < absf(p01.z - p10.z):
				var na: Vector3 = (p11 - p00).cross(p01 - p00).normalized()
				verts[idx] = p00; normals[idx] = grid_n[i00] if smooth_stage1 else na; colors[idx] = c00; idx += 1
				verts[idx] = p01; normals[idx] = grid_n[i01] if smooth_stage1 else na; colors[idx] = c01; idx += 1
				verts[idx] = p11; normals[idx] = grid_n[i11] if smooth_stage1 else na; colors[idx] = c11; idx += 1

				var nb: Vector3 = (p10 - p00).cross(p11 - p00).normalized()
				verts[idx] = p00; normals[idx] = grid_n[i00] if smooth_stage1 else nb; colors[idx] = c00; idx += 1
				verts[idx] = p11; normals[idx] = grid_n[i11] if smooth_stage1 else nb; colors[idx] = c11; idx += 1
				verts[idx] = p10; normals[idx] = grid_n[i10] if smooth_stage1 else nb; colors[idx] = c10; idx += 1
			else:
				var n1: Vector3 = (p10 - p00).cross(p01 - p00).normalized()
				verts[idx] = p00; normals[idx] = grid_n[i00] if smooth_stage1 else n1; colors[idx] = c00; idx += 1
				verts[idx] = p01; normals[idx] = grid_n[i01] if smooth_stage1 else n1; colors[idx] = c01; idx += 1
				verts[idx] = p10; normals[idx] = grid_n[i10] if smooth_stage1 else n1; colors[idx] = c10; idx += 1

				var n2: Vector3 = (p11 - p10).cross(p01 - p10).normalized()
				verts[idx] = p10; normals[idx] = grid_n[i10] if smooth_stage1 else n2; colors[idx] = c10; idx += 1
				verts[idx] = p01; normals[idx] = grid_n[i01] if smooth_stage1 else n2; colors[idx] = c01; idx += 1
				verts[idx] = p11; normals[idx] = grid_n[i11] if smooth_stage1 else n2; colors[idx] = c11; idx += 1

	return {
		"verts": verts,
		"normals": normals,
		"colors": colors,
		"heights": heights,
		"sub_y": sub_y,
	}


static func _exact_voxel_base_z(y: float, s1: float, s2: float, s3: float, s4: float, b: AscentSettings.StageBounds) -> float:
	var d12: float = s1 - s2
	var d23: float = s2 - s3
	var d34: float = s3 - s4
	var dy2: float = y - b.II
	var dy3: float = y - b.III
	var dy4: float = y - b.IV
	var g2: float = 0.5 * (dy2 + sqrt(dy2 * dy2 + 256.0))
	var g3: float = 0.5 * (dy3 + sqrt(dy3 * dy3 + 400.0))
	var g4: float = 0.5 * (dy4 + sqrt(dy4 * dy4 + 400.0))
	return -y * s1 + d12 * g2 + d23 * g3 + d34 * g4


static func build_distant_mountain_lod_arrays(
	center_x: float,
	steepness: float,
	cliff_cov: float,
	pass_w: float,
	cliff_rel: float,
	b: AscentSettings.StageBounds,
	s1: float = 12.4,
	s2: float = 2.35,
	s3: float = 1.78,
	s4: float = 1.38
) -> Dictionary:
	var cols: int = 144
	var rows: int = 96
	var x_min: float = center_x - 2900.0
	var x_max: float = center_x + 2900.0
	var y_min: float = 20.0
	var y_mid_flat: float = minf(b.III + 180.0, b.IV - 120.0)
	var dx_step: float = (x_max - x_min) / float(cols)
	var inv_steep: float = 1.0 / maxf(0.45, steepness)

	var stride: int = cols + 1
	var grid_p := PackedVector3Array()
	grid_p.resize((rows + 1) * stride)
	var grid_n := PackedVector3Array()
	grid_n.resize((rows + 1) * stride)
	for i in grid_n.size():
		grid_n[i] = Vector3.ZERO

	for c in cols + 1:
		var wx: float = x_min + float(c) * dx_step
		var dx_c: float = wx - center_x
		# Sculpt a towering, unmistakable pyramidal alpine summit (~4110m) with flanking horns and sharp ridge profiles
		var main_cone: float = maxf(0.0, 1.0 - absf(dx_c - 75.0) / 1550.0)
		var main_peak: float = pow(main_cone, 1.32) * 2350.0
		var left_cone: float = maxf(0.0, 1.0 - absf(dx_c + 1060.0) / 860.0)
		var left_horn: float = pow(left_cone, 1.38) * 1420.0
		var right_cone: float = maxf(0.0, 1.0 - absf(dx_c - 1210.0) / 890.0)
		var right_horn: float = pow(right_cone, 1.38) * 1280.0
		var far_wing: float = exp(-pow(dx_c / 2200.0, 2.0)) * 340.0
		var ridge_carve: float = (AscentMath.fbm3d(wx * 0.0024 + 4.7, 1.9, 7.3, 3) - 0.48) * 320.0
		var fine_serrate: float = (AscentMath.ridged_fbm3d(wx * 0.0072 - 2.1, 5.4, 1.8, 2) - 0.42) * 210.0
		var col_y_max: float = maxf(b.IV + 180.0, b.IV + 120.0 + main_peak + left_horn + right_horn + far_wing + ridge_carve + fine_serrate)

		for r in rows + 1:
			var frac: float = float(r) / float(rows)
			var wy: float
			if frac <= 0.40:
				wy = lerpf(y_min, y_mid_flat, frac / 0.40)
			else:
				var up_t: float = (frac - 0.40) / 0.60
				wy = lerpf(y_mid_flat, col_y_max, up_t)
			var sample_y: float = minf(wy, b.IV + 180.0)
			var base_legacy_z: float = compute_base_mountain_z(sample_y, steepness, b)
			var base_voxel_z: float = _exact_voxel_base_z(sample_y, s1, s2, s3, s4, b)
			var wz: float = compute_mountain_z(wx, sample_y, steepness, cliff_cov, pass_w, cliff_rel, b) + (base_voxel_z - base_legacy_z)
			if wy > b.IV + 180.0:
				var above_dy: float = wy - (b.IV + 180.0)
				# Steeper upper alpine massif so the peak towers dramatically above the cloud deck instead of flattening backward
				wz -= above_dy * 0.66 * inv_steep
				var arete: float = (AscentMath.ridged_fbm3d(wx * 0.0038 + 2.1, wy * 0.0030, 3.7, 3) - 0.42) * 135.0
				var spur_fwd: float = main_cone * 95.0 * clampf(above_dy / 1600.0, 0.0, 1.0)
				wz += arete + spur_fwd
			wz -= 20.0
			grid_p[r * stride + c] = Vector3(wx, wy, wz)

	# Accumulate smooth vertex normals across all shared grid vertices so distant snow/rock blends seamlessly
	for r in rows:
		var r0_base: int = r * stride
		var r1_base: int = (r + 1) * stride
		for c in cols:
			var i00: int = r0_base + c
			var i10: int = r0_base + c + 1
			var i01: int = r1_base + c
			var i11: int = r1_base + c + 1
			var p00: Vector3 = grid_p[i00]
			var p10: Vector3 = grid_p[i10]
			var p01: Vector3 = grid_p[i01]
			var p11: Vector3 = grid_p[i11]

			var fn1: Vector3 = (p10 - p00).cross(p01 - p00)
			grid_n[i00] += fn1
			grid_n[i01] += fn1
			grid_n[i10] += fn1

			var fn2: Vector3 = (p11 - p10).cross(p01 - p10)
			grid_n[i10] += fn2
			grid_n[i01] += fn2
			grid_n[i11] += fn2

	for i in grid_n.size():
		var n: Vector3 = grid_n[i]
		grid_n[i] = n.normalized() if n.length_squared() > 1e-8 else Vector3(0.0, 0.5, 0.866)

	var vert_count: int = rows * cols * 6
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	verts.resize(vert_count)
	normals.resize(vert_count)

	var idx: int = 0
	for r in rows:
		var r0_base: int = r * stride
		var r1_base: int = (r + 1) * stride
		for c in cols:
			var i00: int = r0_base + c
			var i10: int = r0_base + c + 1
			var i01: int = r1_base + c
			var i11: int = r1_base + c + 1

			verts[idx] = grid_p[i00]
			normals[idx] = grid_n[i00]
			idx += 1
			verts[idx] = grid_p[i01]
			normals[idx] = grid_n[i01]
			idx += 1
			verts[idx] = grid_p[i10]
			normals[idx] = grid_n[i10]
			idx += 1

			verts[idx] = grid_p[i10]
			normals[idx] = grid_n[i10]
			idx += 1
			verts[idx] = grid_p[i01]
			normals[idx] = grid_n[i01]
			idx += 1
			verts[idx] = grid_p[i11]
			normals[idx] = grid_n[i11]
			idx += 1

	return {
		"verts": verts,
		"normals": normals,
	}


static func build_distant_mountain_lod_mesh(
	center_x: float,
	steepness: float,
	cliff_cov: float,
	pass_w: float,
	cliff_rel: float,
	b: AscentSettings.StageBounds,
	s1: float = 12.4,
	s2: float = 2.35,
	s3: float = 1.78,
	s4: float = 1.38
) -> ArrayMesh:
	var raw: Dictionary = build_distant_mountain_lod_arrays(center_x, steepness, cliff_cov, pass_w, cliff_rel, b, s1, s2, s3, s4)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = raw["verts"]
	arrays[Mesh.ARRAY_NORMAL] = raw["normals"]
	var lod_mesh := ArrayMesh.new()
	lod_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return lod_mesh


