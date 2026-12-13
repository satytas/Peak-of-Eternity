@tool
class_name AscentSurfaceNetsTerrain
extends Node3D

# Multi-LOD asynchronous Dual Surface Nets terrain streamer.
# Uses C++ VoxelGeneratorGraph for SIMD SDF evaluation + WorkerThreadPool for parallel
# off-thread Elastic Surface Nets meshing. Aligned nested LOD rings + inward skirts
# guarantee watertight chunks, zero holes during LOD swaps, and 120 FPS streaming.

const SurfaceNetsMesherScript = preload("res://scripts/surface_nets_mesher.gd")
const CHUNK_CELLS: int = 16
const MAX_CONCURRENT_TASKS: int = 3
const MAX_COMMITS_PER_FRAME: int = 1
const COMMIT_BUDGET_USEC: int = 1200
const MAX_FREES_PER_FRAME: int = 2

var voxel_scale: float = 2.25
var view_distance: float = 650.0
var use_lods: bool = true
var terrain_material: Material
var voxel_gen: AscentVoxelGen
var voxel_graph: VoxelGeneratorGraph

var _generation_id: int = 0
var _active_chunks: Dictionary = {} # Vector4i -> MeshInstance3D
var _empty_chunks: Dictionary = {} # Vector4i -> true (known air/solid chunks)
var _retiring_chunks: Dictionary = {} # Vector4i -> float (grace timer while replacement LOD builds)
var _wanted: Dictionary = {} # Vector4i -> float (priority dist sq)
var _wanted_skirts: Dictionary = {} # Vector4i -> int (6-bit LOD-transition face skirt mask; 0 for LOD 0)
var _build_queue: Array[Vector4i] = []

var _mutex := Mutex.new()
var _in_flight: Dictionary = {} # Vector4i -> true
var _completed: Array[Dictionary] = []
var _task_ids: Array[int] = []

var _last_grid_anchor := Vector3i(999999, 999999, 999999)
var _last_cam_pos := Vector3(NAN, NAN, NAN)
var _cam_vel := Vector3.ZERO
var _dirty_wanted: bool = true


func configure(
	p_gen: AscentVoxelGen,
	p_graph: VoxelGeneratorGraph,
	p_material: Material,
	p_voxel_scale: float,
	p_view_distance: float,
	p_use_lods: bool
) -> void:
	voxel_gen = p_gen
	voxel_graph = p_graph
	terrain_material = p_material
	voxel_scale = p_voxel_scale
	view_distance = p_view_distance
	use_lods = p_use_lods
	_dirty_wanted = true


func set_view_config(p_view_distance: float, p_use_lods: bool) -> void:
	var dist_changed: bool = absf(p_view_distance - view_distance) > 1.0
	var lod_changed: bool = (p_use_lods != use_lods)
	if not dist_changed and not lod_changed:
		return
	view_distance = p_view_distance
	use_lods = p_use_lods
	_dirty_wanted = true


func set_generator(p_graph: VoxelGeneratorGraph) -> void:
	voxel_graph = p_graph
	clear_all()


func clear_all() -> void:
	_mutex.lock()
	_generation_id += 1
	_in_flight.clear()
	_completed.clear()
	_mutex.unlock()

	for inst in _active_chunks.values():
		if is_instance_valid(inst):
			inst.queue_free()
	_active_chunks.clear()
	_empty_chunks.clear()
	_retiring_chunks.clear()
	_wanted.clear()
	_wanted_skirts.clear()
	_build_queue.clear()
	_last_grid_anchor = Vector3i(999999, 999999, 999999)
	_dirty_wanted = true


func _exit_tree() -> void:
	_mutex.lock()
	_generation_id += 1
	var tids: Array[int] = _task_ids.duplicate()
	_task_ids.clear()
	_mutex.unlock()
	for tid in tids:
		if tid >= 0:
			WorkerThreadPool.wait_for_task_completion(tid)


func _prune_finished_tasks() -> void:
	var kept: Array[int] = []
	for tid in _task_ids:
		if tid >= 0 and not WorkerThreadPool.is_task_completed(tid):
			kept.append(tid)
		elif tid >= 0:
			WorkerThreadPool.wait_for_task_completion(tid)
	_task_ids = kept


func _chunk_world_size(lod: int) -> float:
	return float(CHUNK_CELLS * (1 << lod)) * voxel_scale


func _chunk_world_center(key: Vector4i) -> Vector3:
	var cw: float = _chunk_world_size(key.w)
	return Vector3((float(key.x) + 0.5) * cw, (float(key.y) + 0.5) * cw, (float(key.z) + 0.5) * cw)


func _chunk_origin_voxels(key: Vector4i) -> Vector3i:
	var stride: int = CHUNK_CELLS * (1 << key.w)
	return Vector3i(key.x * stride, key.y * stride, key.z * stride)


func _compute_surface_z_range(cy: int, cw: float, min_z: int, max_z: int, b2: float, relief_scale: float) -> Vector2i:
	# Compute exact Z-chunk span intersected by the surface band across the FULL vertical height [y_bot, y_top]
	# of chunk row cy. In Stage I (gentle slope ~12.4m Z per 1m Y), base_z sweeps ~446m across a single 36m
	# chunk, so evaluating both vertical edges + perpendicular relief * sqrt(1 + s^2) prevents permanent gaps.
	var y_bot: float = clampf(float(cy) * cw, -200.0, 20000.0)
	var y_top: float = clampf(float(cy + 1) * cw, -200.0, 20000.0)
	var bz_bot: float = voxel_gen.compute_base_z(y_bot)
	var bz_top: float = voxel_gen.compute_base_z(y_top)
	var s_bot: float = voxel_gen.compute_local_slope_s(y_bot)
	var s_top: float = voxel_gen.compute_local_slope_s(y_top)
	var stage_t: float = AscentMath.smoothstep_val(b2 - 28.0, b2 + 40.0, y_top)
	var perp_band: float = lerpf(22.0, 86.0, stage_t) * relief_scale
	var z_min_world: float = minf(bz_bot, bz_top) - perp_band * sqrt(1.0 + s_top * s_top)
	var z_max_world: float = maxf(bz_bot, bz_top) + perp_band * sqrt(1.0 + s_bot * s_bot)
	var z_lo: int = maxi(min_z, int(floorf(z_min_world / cw)))
	var z_hi: int = mini(max_z, int(ceilf(z_max_world / cw)))
	return Vector2i(z_lo, z_hi)


func _recompute_wanted(cam_pos: Vector3) -> void:
	_wanted.clear()
	_wanted_skirts.clear()
	if voxel_gen == null:
		return

	var vd: float = clampf(view_distance, 260.0, 1800.0)
	var cw0: float = _chunk_world_size(0)
	var cw1: float = _chunk_world_size(1)
	var cw2: float = _chunk_world_size(2)

	# Forward velocity look-ahead biases streaming slightly toward travel direction
	var look_pos: Vector3 = cam_pos + _cam_vel.limit_length(48.0) * 0.55

	# Quantized nested LOD bounding boxes (exact 2x parent alignment => zero overlap, zero gaps!)
	var r0_world: float = clampf(vd * 0.34, 150.0, 230.0) if use_lods else clampf(vd, 260.0, 420.0)
	var r1_world: float = clampf(vd * 0.68, 340.0, 520.0) if use_lods else vd
	var r2_world: float = vd + cw2 * 0.75

	# LOD 0 box snapped to even coordinates so it maps cleanly onto LOD 1 parent range [a0 .. b0-1]
	var c0x: int = int(floorf(look_pos.x / cw0))
	var c0y: int = int(floorf(look_pos.y / cw0))
	var c0z: int = int(floorf(look_pos.z / cw0))
	var rad0_p: int = maxi(2, int(ceilf(r0_world / cw1)))
	var a0x: int = int(floorf(float(c0x) * 0.5)) - rad0_p
	var b0x: int = int(floorf(float(c0x) * 0.5)) + rad0_p + 1
	var a0y: int = int(floorf(float(c0y) * 0.5)) - rad0_p
	var b0y: int = int(floorf(float(c0y) * 0.5)) + rad0_p + 1
	var a0z: int = int(floorf(float(c0z) * 0.5)) - rad0_p
	var b0z: int = int(floorf(float(c0z) * 0.5)) + rad0_p + 1

	var min0x: int = a0x * 2
	var max0x: int = b0x * 2 - 1
	var min0y: int = a0y * 2
	var max0y: int = b0y * 2 - 1
	var min0z: int = a0z * 2
	var max0z: int = b0z * 2 - 1

	# LOD 1 box snapped to even LOD 1 coordinates so it maps cleanly onto LOD 2 parent range [a1 .. b1-1]
	var need_lod1: bool = use_lods or vd > r0_world + 16.0
	var rad1_p: int = maxi(rad0_p + 1, int(ceilf(r1_world / cw2)))
	var a1x: int = mini(int(floorf(float(a0x + b0x) * 0.25)) - rad1_p, int(floorf(float(a0x) * 0.5)) - 1)
	var b1x: int = maxi(int(floorf(float(a0x + b0x) * 0.25)) + rad1_p + 1, int(ceilf(float(b0x) * 0.5)) + 1)
	var a1y: int = mini(int(floorf(float(a0y + b0y) * 0.25)) - rad1_p, int(floorf(float(a0y) * 0.5)) - 1)
	var b1y: int = maxi(int(floorf(float(a0y + b0y) * 0.25)) + rad1_p + 1, int(ceilf(float(b0y) * 0.5)) + 1)
	var a1z: int = mini(int(floorf(float(a0z + b0z) * 0.25)) - rad1_p, int(floorf(float(a0z) * 0.5)) - 1)
	var b1z: int = maxi(int(floorf(float(a0z + b0z) * 0.25)) + rad1_p + 1, int(ceilf(float(b0z) * 0.5)) + 1)

	var min1x: int = a1x * 2
	var max1x: int = b1x * 2 - 1
	var min1y: int = a1y * 2
	var max1y: int = b1y * 2 - 1
	var min1z: int = a1z * 2
	var max1z: int = b1z * 2 - 1

	var max_dist_sq: float = (vd + cw2 * 1.1) * (vd + cw2 * 1.1)
	var b2: float = voxel_gen.bounds.II if voxel_gen.bounds != null else 96.0
	var relief_scale: float = clampf(maxf(1.0, maxf(voxel_gen.hill_height, voxel_gen.bastion_height * 0.85)), 1.0, 1.85)

	# Collect LOD 0 surface-band chunks
	var h0: float = cw0 * 0.5
	for cy in range(min0y, max0y + 1):
		var wy: float = (float(cy) + 0.5) * cw0
		if wy + h0 < -160.0:
			continue
		var zr0: Vector2i = _compute_surface_z_range(cy, cw0, min0z, max0z, b2, relief_scale)
		for cz in range(zr0.x, zr0.y + 1):
			var wz: float = (float(cz) + 0.5) * cw0
			for cx in range(min0x, max0x + 1):
				var wx: float = (float(cx) + 0.5) * cw0
				var dsq: float = cam_pos.distance_squared_to(Vector3(wx, wy, wz))
				if dsq > max_dist_sq:
					continue
				_wanted[Vector4i(cx, cy, cz, 0)] = dsq

	# Collect LOD 1 surface-band chunks (strictly outside LOD 0 parent box [a0 .. b0-1])
	if need_lod1:
		var h1: float = cw1 * 0.5
		for cy in range(min1y, max1y + 1):
			var wy: float = (float(cy) + 0.5) * cw1
			if wy + h1 < -160.0:
				continue
			var zr1: Vector2i = _compute_surface_z_range(cy, cw1, min1z, max1z, b2, relief_scale)
			var y_in0: bool = (cy >= a0y and cy < b0y)
			for cz in range(zr1.x, zr1.y + 1):
				var wz: float = (float(cz) + 0.5) * cw1
				var yz_in0: bool = y_in0 and (cz >= a0z and cz < b0z)
				for cx in range(min1x, max1x + 1):
					if yz_in0 and cx >= a0x and cx < b0x:
						continue
					var wx: float = (float(cx) + 0.5) * cw1
					var dsq: float = cam_pos.distance_squared_to(Vector3(wx, wy, wz))
					if dsq > max_dist_sq:
						continue
					var k1 := Vector4i(cx, cy, cz, 1)
					_wanted[k1] = dsq + 4000.0
					# Skirt ONLY faces touching the inner LOD 0 box [a0..b0-1]
					var sm1: int = 0
					if yz_in0:
						if cx == b0x:
							sm1 |= 1
						elif cx == a0x - 1:
							sm1 |= 2
					if cx >= a0x and cx < b0x and cz >= a0z and cz < b0z:
						if cy == b0y:
							sm1 |= 4
						elif cy == a0y - 1:
							sm1 |= 8
					if cx >= a0x and cx < b0x and y_in0:
						if cz == b0z:
							sm1 |= 16
						elif cz == a0z - 1:
							sm1 |= 32
					_wanted_skirts[k1] = sm1

	# Collect LOD 2 surface-band chunks (strictly outside LOD 1 parent box [a1 .. b1-1])
	if vd > r1_world - 40.0:
		var rad2: int = maxi(rad1_p + 1, int(ceilf(r2_world / cw2)))
		var c2x: int = int(floorf(look_pos.x / cw2))
		var c2y: int = int(floorf(look_pos.y / cw2))
		var c2z: int = int(floorf(look_pos.z / cw2))
		var min2x: int = c2x - rad2
		var max2x: int = c2x + rad2
		var min2y: int = c2y - rad2
		var max2y: int = c2y + rad2
		var min2z: int = c2z - rad2
		var max2z: int = c2z + rad2
		var h2: float = cw2 * 0.5
		for cy in range(min2y, max2y + 1):
			var wy: float = (float(cy) + 0.5) * cw2
			if wy + h2 < -160.0:
				continue
			var zr2: Vector2i = _compute_surface_z_range(cy, cw2, min2z, max2z, b2, relief_scale)
			var y_in1: bool = (cy >= a1y and cy < b1y)
			for cz in range(zr2.x, zr2.y + 1):
				var wz: float = (float(cz) + 0.5) * cw2
				var yz_in1: bool = y_in1 and (cz >= a1z and cz < b1z)
				for cx in range(min2x, max2x + 1):
					if yz_in1 and cx >= a1x and cx < b1x:
						continue
					var wx: float = (float(cx) + 0.5) * cw2
					var dsq: float = cam_pos.distance_squared_to(Vector3(wx, wy, wz))
					if dsq > max_dist_sq:
						continue
					var k2 := Vector4i(cx, cy, cz, 2)
					_wanted[k2] = dsq + 16000.0
					# Skirt ONLY faces touching the inner LOD 1 box [a1..b1-1]
					var sm2: int = 0
					if yz_in1:
						if cx == b1x:
							sm2 |= 1
						elif cx == a1x - 1:
							sm2 |= 2
					if cx >= a1x and cx < b1x and cz >= a1z and cz < b1z:
						if cy == b1y:
							sm2 |= 4
						elif cy == a1y - 1:
							sm2 |= 8
					if cx >= a1x and cx < b1x and y_in1:
						if cz == b1z:
							sm2 |= 16
						elif cz == a1z - 1:
							sm2 |= 32
					_wanted_skirts[k2] = sm2

	# Move out-of-set active chunks into retiring grace pool (prevents holes while LODs swap and smooths frees)
	var far_cull_sq: float = (vd + 240.0) * (vd + 240.0)
	for key in _active_chunks.keys():
		if _wanted.has(key):
			_retiring_chunks.erase(key)
			var keep_inst: MeshInstance3D = _active_chunks[key]
			if is_instance_valid(keep_inst):
				keep_inst.visible = true
		elif not _retiring_chunks.has(key):
			var dsq_old: float = cam_pos.distance_squared_to(_chunk_world_center(key))
			if dsq_old > far_cull_sq:
				var inst: MeshInstance3D = _active_chunks[key]
				if is_instance_valid(inst):
					inst.visible = false
				_retiring_chunks[key] = 0.0
			else:
				_retiring_chunks[key] = 1.6

	# Trim stale empty-chunk cache entries
	if _empty_chunks.size() > 1400:
		for ek in _empty_chunks.keys():
			if not _wanted.has(ek):
				_empty_chunks.erase(ek)

	# Build priority-sorted queue of missing wanted chunks (keep mutex lock minimal)
	_build_queue.clear()
	_mutex.lock()
	var in_flight_snap: Dictionary = _in_flight.duplicate()
	_mutex.unlock()
	for key in _wanted.keys():
		if _active_chunks.has(key) or _empty_chunks.has(key) or in_flight_snap.has(key):
			continue
		_build_queue.append(key)

	_build_queue.sort_custom(func(a: Vector4i, b: Vector4i) -> bool:
		return float(_wanted.get(a, 1e18)) < float(_wanted.get(b, 1e18))
	)


func _worker_build_chunk(key: Vector4i, gen_id: int, graph: VoxelGeneratorGraph, vscale: float, skirt_mask: int) -> void:
	if graph == null:
		return
	var origin: Vector3i = _chunk_origin_voxels(key)
	var mesh_data: Dictionary = SurfaceNetsMesherScript.build_chunk_arrays(
		graph,
		origin,
		CHUNK_CELLS,
		key.w,
		vscale,
		skirt_mask != 0,
		skirt_mask
	)
	_mutex.lock()
	_in_flight.erase(key)
	if gen_id == _generation_id:
		_completed.append({
			"key": key,
			"data": mesh_data,
		})
	_mutex.unlock()


func _is_covered_by_active_or_empty(key: Vector4i) -> bool:
	var lod: int = key.w
	if lod == 1:
		# Check if all 8 LOD 0 children are either active, empty, or not wanted
		for dz in range(2):
			for dy in range(2):
				for dx in range(2):
					var ck := Vector4i(key.x * 2 + dx, key.y * 2 + dy, key.z * 2 + dz, 0)
					if _wanted.has(ck) and not _active_chunks.has(ck) and not _empty_chunks.has(ck):
						return false
		return true
	elif lod == 2:
		for dz in range(2):
			for dy in range(2):
				for dx in range(2):
					var ck := Vector4i(key.x * 2 + dx, key.y * 2 + dy, key.z * 2 + dz, 1)
					if _wanted.has(ck) and not _active_chunks.has(ck) and not _empty_chunks.has(ck):
						return false
		return true
	else:
		var pk := Vector4i(int(floorf(float(key.x) * 0.5)), int(floorf(float(key.y) * 0.5)), int(floorf(float(key.z) * 0.5)), 1)
		if _wanted.has(pk) and not _active_chunks.has(pk) and not _empty_chunks.has(pk):
			return false
		return true


func update_streaming(cam_pos: Vector3, dt: float = 0.016, bootstrap_sync: bool = false) -> void:
	if voxel_graph == null or voxel_gen == null:
		return

	if not is_nan(_last_cam_pos.x) and dt > 0.0001:
		var inst_vel: Vector3 = (cam_pos - _last_cam_pos) / dt
		_cam_vel = _cam_vel.lerp(inst_vel, clampf(dt * 4.0, 0.0, 1.0))
	_last_cam_pos = cam_pos

	var cw0: float = _chunk_world_size(0)
	var anchor := Vector3i(
		int(floorf(cam_pos.x / cw0)),
		int(floorf(cam_pos.y / cw0)),
		int(floorf(cam_pos.z / cw0))
	)
	if _dirty_wanted or anchor != _last_grid_anchor:
		_last_grid_anchor = anchor
		_dirty_wanted = false
		_recompute_wanted(cam_pos)

	# Instant foreground bootstrap on initial spawn / teleport so ground under player is immediate
	if bootstrap_sync and not _build_queue.is_empty():
		var sync_budget: int = mini(6, _build_queue.size())
		for _i in range(sync_budget):
			var key: Vector4i = _build_queue.pop_front()
			var origin: Vector3i = _chunk_origin_voxels(key)
			var sm_sync: int = int(_wanted_skirts.get(key, 0))
			var data: Dictionary = SurfaceNetsMesherScript.build_chunk_arrays(
				voxel_graph,
				origin,
				CHUNK_CELLS,
				key.w,
				voxel_scale,
				sm_sync != 0,
				sm_sync
			)
			_commit_chunk(key, data)

	# Commit finished worker meshes with strict main-thread time budget for steady 120 FPS
	var commit_start_us: int = Time.get_ticks_usec()
	var committed_meshes: int = 0
	var max_commits: int = 8 if bootstrap_sync else MAX_COMMITS_PER_FRAME
	while committed_meshes < max_commits:
		_mutex.lock()
		if _completed.is_empty():
			_mutex.unlock()
			break
		var item: Dictionary = _completed.pop_front()
		_mutex.unlock()
		var key: Vector4i = item["key"]
		if not _wanted.has(key):
			continue
		var data: Dictionary = item["data"]
		_commit_chunk(key, data)
		if not data.is_empty():
			committed_meshes += 1
			if not bootstrap_sync and (Time.get_ticks_usec() - commit_start_us) >= COMMIT_BUDGET_USEC:
				break

	# Retire superseded LOD chunks smoothly (capped per frame so freeing never hitches 120 FPS)
	if not _retiring_chunks.is_empty():
		var freed_now: int = 0
		var done_retiring: Array[Vector4i] = []
		for rkey in _retiring_chunks.keys():
			var rem: float = float(_retiring_chunks[rkey]) - dt
			if rem <= 0.0 or _is_covered_by_active_or_empty(rkey):
				if freed_now < MAX_FREES_PER_FRAME:
					done_retiring.append(rkey)
					freed_now += 1
				else:
					_retiring_chunks[rkey] = 0.0
			else:
				_retiring_chunks[rkey] = rem
		for rkey in done_retiring:
			_retiring_chunks.erase(rkey)
			if _active_chunks.has(rkey) and not _wanted.has(rkey):
				var inst: MeshInstance3D = _active_chunks[rkey]
				if is_instance_valid(inst):
					inst.queue_free()
				_active_chunks.erase(rkey)

	# Dispatch worker thread tasks up to MAX_CONCURRENT_TASKS
	_prune_finished_tasks()
	_mutex.lock()
	var active_flight: int = _in_flight.size()
	var cur_gen: int = _generation_id
	_mutex.unlock()

	var slots: int = MAX_CONCURRENT_TASKS - active_flight
	var graph_ref: VoxelGeneratorGraph = voxel_graph
	var vscale_ref: float = voxel_scale
	while slots > 0 and not _build_queue.is_empty():
		var key: Vector4i = _build_queue.pop_front()
		if not _wanted.has(key) or _active_chunks.has(key) or _empty_chunks.has(key):
			continue
		_mutex.lock()
		if _in_flight.has(key):
			_mutex.unlock()
			continue
		_in_flight[key] = true
		_mutex.unlock()
		var sm_async: int = int(_wanted_skirts.get(key, 0))
		var tid: int = WorkerThreadPool.add_task(
			_worker_build_chunk.bind(key, cur_gen, graph_ref, vscale_ref, sm_async),
			false,
			"AscentSurfaceNetsChunk"
		)
		_task_ids.append(tid)
		slots -= 1


func _commit_chunk(key: Vector4i, data: Dictionary) -> void:
	if data.is_empty():
		_empty_chunks[key] = true
		return
	var mesh: ArrayMesh = SurfaceNetsMesherScript.arrays_to_mesh(data)
	if mesh == null:
		_empty_chunks[key] = true
		return
	if _active_chunks.has(key):
		var prev: MeshInstance3D = _active_chunks[key]
		if is_instance_valid(prev):
			prev.queue_free()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = terrain_material
	# Directional sun shadows only extend 160m; disabling shadow casting on LOD 1/2 saves shadow-pass culling & draw cost
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if key.w == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var origin_v: Vector3i = _chunk_origin_voxels(key)
	mi.position = Vector3(origin_v) * voxel_scale
	add_child(mi)
	_active_chunks[key] = mi
