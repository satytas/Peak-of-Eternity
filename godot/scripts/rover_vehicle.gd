class_name RoverVehicle
extends Node3D

const WHEEL_RADIUS: float = 0.80
const WHEEL_WIDTH: float = 0.66
const CHASSIS_RADIUS: float = 1.12
const CAR_MAX_WALK_NY: float = 0.22
const GRAVITY: float = 22.0

const MAX_DRIVE_SPEED: float = 24.5
const MAX_BOOST_SPEED: float = 33.5
const MAX_SKIM_SPEED: float = 38.0
const MAX_REV_SPEED: float = 10.5
const ABSOLUTE_MAX_SPEED: float = 40.0

const WHEEL_OFFSETS: Array[Vector3] = [
	Vector3(-1.35, 0.0, -1.92), # 0: Front-Left (steers, R=0.80)
	Vector3(1.35, 0.0, -1.92),  # 1: Front-Right (steers, R=0.80)
	Vector3(-1.35, 0.0, 1.92),  # 2: Rear-Left (R=0.80)
	Vector3(1.35, 0.0, 1.92),   # 3: Rear-Right (R=0.80)
]

const WHEEL_OFFSETS_6X6: Array[Vector3] = [
	Vector3(-1.4964, 0.0, -2.2016), # 0: FL (steers, R=0.817)
	Vector3( 1.4964, 0.0, -2.2016), # 1: FR (steers, R=0.817)
	Vector3(-1.4964, 0.0,  0.6192), # 2: ML (tucked & evenly spaced)
	Vector3( 1.4964, 0.0,  0.6192), # 3: MR
	Vector3(-1.4964, 0.0,  2.4596), # 4: RL
	Vector3( 1.4964, 0.0,  2.4596), # 5: RR
]

const OUTRIGGER_OFFSETS_6X6: Array[Vector3] = [
	Vector3(-0.90, 1.12, -3.34),
	Vector3( 0.90, 1.12, -3.34),
	Vector3(-0.98, 1.82,  3.16),
	Vector3( 0.98, 1.82,  3.16),
]

const SPIKE_OFFSETS: Array[Vector3] = [
	Vector3(-1.02, 0.0, -0.64), # 0: Front-Mid Left (armored central bay)
	Vector3(1.02, 0.0, -0.64),  # 1: Front-Mid Right
	Vector3(-1.02, 0.0, 0.64),  # 2: Rear-Mid Left
	Vector3(1.02, 0.0, 0.64),   # 3: Rear-Mid Right
]

const THRUSTER_NOZZLE_L: Vector3 = Vector3(-0.50, 1.12, 2.98)
const THRUSTER_NOZZLE_R: Vector3 = Vector3(0.50, 1.12, 2.98)

var world_ref: MountainWorld
var deployed: bool = false
var occupied: bool = false

var pos_x: float = 0.0
var pos_y: float = 0.0
var pos_z: float = 0.0
var pos: Vector3:
	get:
		return Vector3(pos_x, pos_y, pos_z)
	set(v):
		pos_x = v.x
		pos_y = v.y
		pos_z = v.z
var vel: Vector3 = Vector3.ZERO
var car_yaw: float = 0.0
var yaw_vel: float = 0.0
var steer_angle: float = 0.0
var wheel_spin: float = 0.0
var grounded: bool = true
var terrain_normal: Vector3 = Vector3.UP
var surface_mat: String = "dirt"

var susp_off: float = 0.0
var susp_vel: float = 0.0
var visual_pitch_offset: float = 0.0
var visual_pitch_vel: float = 0.0
var visual_roll_offset: float = 0.0
var visual_roll_vel: float = 0.0
var wheel_y_offs: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _wheel_y_targets: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _wheel_squish: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _last_fx_time: float = -1.0
var _prev_fwd_in: float = 0.0
var _prev_steer_in: float = 0.0
var _throttle_spool: float = 0.0
var _boost_spool: float = 0.0
var _prev_center_y: float = 0.0
var _has_prev_center_y: bool = false
var _smooth_accel_g: float = 0.0
var _rock_climb_w: float = 0.0
var _ground_albedo: Color = Color(0.78, 0.84, 0.91)
var _env_night_factor: float = 0.0

var thruster_charge: float = 1.0
var thruster_recharge_delay: float = 0.0
var is_thrusting: bool = false
var thruster_burn: float = 0.0
var boost_burn: float = 0.0
var boost_active: bool = false
var skim_active: bool = false
var surge_timer: float = 0.0
var spikes_deployed: bool = false
var spike_anim: float = 0.0
var spike_charge: float = 0.0
var _spike_stage: int = 0
var _spike_release_timer: float = 0.0
var ignition_timer: float = 0.0
var headlights_on: bool = false
var _headlight_flicker_timer: float = 0.0
var braking_or_reverse: bool = false
var speed_mps: float = 0.0
var max_speed_ratio: float = 0.0
var engine_load: float = 0.0
var engine_rpm: float = 0.0
var climb_strain: float = 0.0
var air_time: float = 0.0
var _jump_lock_timer: float = 0.0
var _hover_alt_agl: float = 0.0
var _roost_accum: float = 0.0
var _exhaust_accum: float = 0.0
var _thrust_fx_accum: float = 0.0
var _boost_fx_accum: float = 0.0
var _engine_jitter: Vector2 = Vector2.ZERO
var _crank_voltage_mult: float = 1.0
var _steer_kick: float = 0.0
var _steer_kick_vel: float = 0.0
var _cam_jolt_y: float = 0.0
var _cam_jolt_vy: float = 0.0
var _cam_jolt_pitch: float = 0.0
var _cam_jolt_roll: float = 0.0
var _cockpit_g_offset: Vector3 = Vector3.ZERO
var _cockpit_g_vel: Vector3 = Vector3.ZERO
var _cockpit_g_roll: float = 0.0
var _cockpit_g_pitch: float = 0.0
var _smooth_turn_g: float = 0.0
var _bump_sfx_cd: float = 0.0
var _air_brake_cd: float = 0.0
var _strain_clank_cd: float = 0.0
var _brake_hold_time: float = 0.0
var _cam_smooth_pos: Vector3 = Vector3.ZERO
var _cam_smooth_slope_y: float = 0.0
var _cam_smooth_look_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _cam_smooth_dist: float = 7.80
var _cam_smooth_ground_lift: float = 0.0
var _cam_init: bool = false
var cam_zoom_dist: float = 7.60
var cockpit_view: bool = false

var _car_basis: Basis = Basis.IDENTITY
var active_model_idx: int = VehicleMeshBuilder.MODEL_ARCTIC_EXPEDITION
var rover_texture_enabled: bool = true
var _active_wheel_radius: float = WHEEL_RADIUS
var _active_nozzle_l: Vector3 = THRUSTER_NOZZLE_L
var _active_nozzle_r: Vector3 = THRUSTER_NOZZLE_R
var _wheel_base_ys: Array[float] = []
var _door_pivot: Node3D = null
var _door_step_pivot: Node3D = null
var _cabinet_pivot: Node3D = null
var _rear_door_l_pivot: Node3D = null
var _rear_door_r_pivot: Node3D = null
var _steering_wheel_pivot: Node3D = null
var _cabin_light: Light3D = null
var _cabin_bulb_mat: StandardMaterial3D = null
var _storage_light: Light3D = null
var _storage_bulb_mat: StandardMaterial3D = null
var _flicker_timer: float = 1.6
var _flicker_burst_timer: float = 0.0
var _flicker_sag: float = 0.0
var _flicker_cur: float = 1.0
var _tex_toggle_entries: Array[Dictionary] = []
var has_interior: bool = false
var door_open_target: bool = false
var door_open_anim: float = 0.0
var cabinet_open_target: bool = false
var cabinet_open_anim: float = 0.0
var rear_door_open_target: bool = false
var rear_door_open_anim: float = 0.0
var _cockpit_eye_local: Vector3 = Vector3(0.0, 2.085, -2.015)
var _cockpit_smooth_roll: float = 0.0
var _wheel_plane_y: float = 0.0
var _wheel_max_y: float = -INF
var _has_wheel_plane_y: bool = false
var _valid_wheel_hits: int = 0
var _body_root: Node3D
var _wheel_pivots: Array[Node3D] = []
var _wheel_spins: Array[Node3D] = []
var _spike_meshes: Array[MeshInstance3D] = []
var _outrigger_pivots: Array[Node3D] = []
var _outrigger_rams: Array[Node3D] = []
var _boost_flame_l: MeshInstance3D
var _boost_flame_r: MeshInstance3D
var _boost_flame_mat: Material
var _boost_core_l: MeshInstance3D = null
var _boost_core_r: MeshInstance3D = null
var _boost_core_mat: Material = null
var _beacon_mat: StandardMaterial3D
var _brake_mat: StandardMaterial3D
var _hl_lens_mat: StandardMaterial3D
var _headlight_l: SpotLight3D
var _headlight_r: SpotLight3D
var _roof_spot: SpotLight3D

var _fx: VehicleFX
var _rng := RandomNumberGenerator.new()
var _mat_sample_timer: float = 0.0
var _mat_sample_pos: Vector3 = Vector3(1e9, 1e9, 1e9)
var _wheel_sample_phase: int = 0
var _wheel_cached_wy: Array[float] = [-INF, -INF, -INF, -INF, -INF, -INF]

const HULL_PROBES: Array[Vector3] = [
	Vector3(-1.18, 1.24, -3.12), Vector3(1.18, 1.24, -3.12),
	Vector3(-1.30, 1.62,  0.10), Vector3(1.30, 1.62,  0.10),
	Vector3(-1.14, 1.38,  2.94), Vector3(1.14, 1.38,  2.94),
]

func setup(p_world: MountainWorld, initial_model_idx: int = VehicleMeshBuilder.MODEL_ARCTIC_EXPEDITION) -> void:
	world_ref = p_world
	_rng.randomize()
	visible = false

	_fx = VehicleFX.new()
	_fx.name = "VehicleFX"
	add_child(_fx)
	_fx.setup()

	set_vehicle_model(initial_model_idx)


func set_vehicle_model(model_idx: int) -> String:
	if _body_root != null:
		_body_root.queue_free()
		_body_root = null
	for wp in _wheel_pivots:
		if wp != null:
			wp.queue_free()
	_wheel_pivots.clear()
	_wheel_spins.clear()
	_wheel_base_ys.clear()
	_spike_meshes.clear()
	_outrigger_pivots.clear()
	_outrigger_rams.clear()
	_tex_toggle_entries.clear()
	_door_pivot = null
	_door_step_pivot = null
	_cabinet_pivot = null
	_rear_door_l_pivot = null
	_rear_door_r_pivot = null
	_steering_wheel_pivot = null
	_boost_core_l = null
	_boost_core_r = null
	_boost_core_mat = null
	_cabin_light = null
	_cabin_bulb_mat = null
	_storage_light = null
	_storage_bulb_mat = null
	has_interior = false

	var mesh_refs: Dictionary = VehicleMeshBuilder.build_vehicle(
		self, world_ref, model_idx, WHEEL_OFFSETS, SPIKE_OFFSETS, WHEEL_RADIUS, WHEEL_WIDTH, THRUSTER_NOZZLE_L, THRUSTER_NOZZLE_R
	)
	_body_root = mesh_refs["body_root"]
	_wheel_pivots.assign(mesh_refs["wheel_pivots"])
	_wheel_spins.assign(mesh_refs["wheel_spins"])
	_wheel_base_ys.assign(mesh_refs.get("wheel_base_ys", []))
	_active_wheel_radius = float(mesh_refs.get("wheel_radius", WHEEL_RADIUS))
	active_model_idx = int(mesh_refs.get("model_idx", VehicleMeshBuilder.MODEL_ORIGINAL))
	_active_nozzle_l = mesh_refs.get("nozzle_l", THRUSTER_NOZZLE_L)
	_active_nozzle_r = mesh_refs.get("nozzle_r", THRUSTER_NOZZLE_R)
	_door_pivot = mesh_refs.get("door_pivot", null)
	_door_step_pivot = mesh_refs.get("door_step_pivot", null)
	_cabinet_pivot = mesh_refs.get("cabinet_pivot", null)
	_rear_door_l_pivot = mesh_refs.get("rear_door_l_pivot", null)
	_rear_door_r_pivot = mesh_refs.get("rear_door_r_pivot", null)
	_steering_wheel_pivot = mesh_refs.get("steering_wheel_pivot", null)
	_cabin_light = mesh_refs.get("cabin_light", null)
	_cabin_bulb_mat = mesh_refs.get("cabin_bulb_mat", null)
	_storage_light = mesh_refs.get("storage_light", null)
	_storage_bulb_mat = mesh_refs.get("storage_bulb_mat", null)
	_tex_toggle_entries.assign(mesh_refs.get("tex_toggle_entries", []))
	has_interior = bool(mesh_refs.get("has_interior", false))
	_cockpit_eye_local = mesh_refs.get("cockpit_eye", Vector3(0.0, 2.085, -2.015))
	_spike_meshes.assign(mesh_refs["spike_meshes"])
	_outrigger_pivots.assign(mesh_refs.get("outrigger_pivots", []))
	_outrigger_rams.assign(mesh_refs.get("outrigger_rams", []))
	_boost_flame_l = mesh_refs["boost_flame_l"]
	_boost_flame_r = mesh_refs["boost_flame_r"]
	_boost_flame_mat = mesh_refs["boost_flame_mat"]
	_boost_core_l = mesh_refs.get("boost_core_l", null)
	_boost_core_r = mesh_refs.get("boost_core_r", null)
	_boost_core_mat = mesh_refs.get("boost_core_mat", null)
	_beacon_mat = mesh_refs["beacon_mat"]
	_brake_mat = mesh_refs["brake_mat"]
	_hl_lens_mat = mesh_refs["hl_lens_mat"]
	_headlight_l = mesh_refs["headlight_l"]
	_headlight_r = mesh_refs["headlight_r"]
	_roof_spot = mesh_refs["roof_spot"]

	set_texture_enabled(rover_texture_enabled)
	_update_visual_transform(0.016, 0.0)
	return VehicleMeshBuilder.get_model_label(active_model_idx)


func set_texture_enabled(enabled: bool) -> void:
	rover_texture_enabled = enabled
	for entry in _tex_toggle_entries:
		var mi: MeshInstance3D = entry["mesh"] as MeshInstance3D
		if not is_instance_valid(mi):
			continue
		var si: int = int(entry["surf"])
		var m_use: Material = (entry["pbr"] as Material) if enabled else (entry["flat"] as Material)
		mi.set_surface_override_material(si, m_use)


func set_world_pos(wx: float, wy: float, wz: float) -> void:
	pos_x = wx
	pos_y = wy
	pos_z = wz
	_mat_sample_timer = 0.0
	for i in 6:
		_wheel_cached_wy[i] = -INF


func get_render_pos() -> Vector3:
	if world_ref != null:
		return world_ref.to_render(pos_x, pos_y, pos_z)
	return Vector3(pos_x, pos_y, pos_z)


func on_origin_shifted(delta: Vector3) -> void:
	if delta == Vector3.ZERO:
		return
	if _cam_init:
		_cam_smooth_pos -= delta
	var r_pos: Vector3 = get_render_pos()
	position = r_pos
	if deployed and visible:
		RenderingServer.global_shader_parameter_set("g_rover_pos", r_pos)
	if _fx != null:
		_fx.on_origin_shifted(delta)


func spawn_at_player(px: float, py: float, pz: float, target_yaw: float) -> void:
	deployed = true
	visible = true
	car_yaw = wrapf(target_yaw, -PI, PI)
	yaw_vel = 0.0
	steer_angle = 0.0
	vel = Vector3.ZERO
	susp_off = 0.0
	susp_vel = 0.0
	visual_pitch_offset = 0.0
	visual_pitch_vel = 0.0
	visual_roll_offset = 0.0
	visual_roll_vel = 0.0
	_prev_fwd_in = 0.0
	_prev_steer_in = 0.0
	_throttle_spool = 0.0
	_boost_spool = 0.0
	_prev_center_y = 0.0
	_has_prev_center_y = false
	_smooth_accel_g = 0.0
	_cockpit_smooth_roll = 0.0
	_has_wheel_plane_y = false
	thruster_charge = 1.0
	thruster_recharge_delay = 0.0
	is_thrusting = false
	thruster_burn = 0.0
	boost_burn = 0.0
	skim_active = false
	surge_timer = 0.0
	spikes_deployed = false
	spike_anim = 0.0
	spike_charge = 0.0
	_spike_stage = 0
	_spike_release_timer = 0.0
	ignition_timer = 0.0
	_engine_jitter = Vector2.ZERO
	headlights_on = false
	_headlight_flicker_timer = 0.0
	air_time = 0.0
	_jump_lock_timer = 0.0
	_hover_alt_agl = 0.0
	_cam_init = false
	_cam_smooth_dist = 7.40
	_cam_smooth_ground_lift = 0.0
	if _fx != null:
		_fx.clear_tracks()

	var wall_z: float = world_ref.get_mountain_z_at(px, py + 0.6)
	var safe_z: float = maxf(pz, wall_z + CHASSIS_RADIUS + 0.55)
	var g_hit: Dictionary = world_ref.query_vehicle_ground_at(px, py + 1.4, safe_z, 2.2)
	var gy: float = float(g_hit["y"])
	var spawn_y: float = gy if gy > -INF else py
	pos_x = px
	pos_y = spawn_y
	pos_z = safe_z

	var res: Dictionary = world_ref.resolve_vehicle_walls(pos_x, pos_y, pos_z, 0.0, 0.0, CHASSIS_RADIUS, CAR_MAX_WALK_NY)
	pos_x = float(res["px"])
	pos_y = float(res["py"])
	pos_z = float(res["pz"])
	_push_out_of_tall_obstacles()

	var g2: Dictionary = world_ref.query_vehicle_ground_at(pos_x, pos_y + 1.4, pos_z, 2.2)
	if float(g2["y"]) > -INF:
		pos_y = float(g2["y"])
		terrain_normal = Vector3(float(g2["nx"]), float(g2["ny"]), float(g2["nz"])).normalized()
	else:
		terrain_normal = Vector3.UP
	grounded = true
	_update_visual_transform(0.016, 0.0)


func warp_to(wx: float, wy: float, wz: float, target_yaw: float) -> void:
	if not deployed:
		return
	car_yaw = wrapf(target_yaw, -PI, PI)
	yaw_vel = 0.0
	vel = Vector3.ZERO
	susp_off = 0.0
	susp_vel = 0.0
	visual_pitch_offset = 0.0
	visual_pitch_vel = 0.0
	visual_roll_offset = 0.0
	visual_roll_vel = 0.0
	_prev_fwd_in = 0.0
	_prev_steer_in = 0.0
	_throttle_spool = 0.0
	_boost_spool = 0.0
	_prev_center_y = 0.0
	_has_prev_center_y = false
	_smooth_accel_g = 0.0
	_cockpit_smooth_roll = 0.0
	_has_wheel_plane_y = false
	thruster_charge = 1.0
	is_thrusting = false
	thruster_burn = 0.0
	boost_burn = 0.0
	skim_active = false
	surge_timer = 0.0
	spikes_deployed = false
	spike_anim = 0.0
	spike_charge = 0.0
	_spike_stage = 0
	_spike_release_timer = 0.0
	ignition_timer = 0.0
	_engine_jitter = Vector2.ZERO
	_jump_lock_timer = 0.0
	_hover_alt_agl = 0.0
	_cam_init = false
	_cam_smooth_dist = 7.40
	_cam_smooth_ground_lift = 0.0
	if _fx != null:
		_fx.clear_tracks()
	pos_x = wx
	pos_y = wy
	pos_z = wz
	var res: Dictionary = world_ref.resolve_vehicle_walls(pos_x, pos_y, pos_z, 0.0, 0.0, CHASSIS_RADIUS, CAR_MAX_WALK_NY)
	pos_x = float(res["px"])
	pos_y = float(res["py"])
	pos_z = float(res["pz"])
	var g2: Dictionary = world_ref.query_vehicle_ground_at(pos_x, pos_y + 1.4, pos_z, 2.2)
	if float(g2["y"]) > -INF:
		pos_y = float(g2["y"])
		terrain_normal = Vector3(float(g2["nx"]), float(g2["ny"]), float(g2["nz"])).normalized()
	grounded = true
	_update_visual_transform(0.016, 0.0)


func start_ignition(audio: AscentAudio) -> void:
	ignition_timer = 1.95
	_throttle_spool = 0.0
	_boost_spool = 0.0
	_engine_jitter = Vector2.ZERO
	if grounded:
		vel = Vector3.ZERO
		yaw_vel = 0.0
	_cam_init = false
	audio.play_car_ignition()


func toggle_headlights(audio: AscentAudio) -> bool:
	headlights_on = not headlights_on
	_headlight_flicker_timer = 0.50 if headlights_on else 0.0
	audio.play_headlight_switch(headlights_on)
	return headlights_on


func update_spike_input(dt: float, r_held: bool, r_just_pressed: bool, audio: AscentAudio) -> String:
	if _spike_release_timer > 0.0:
		_spike_release_timer = maxf(0.0, _spike_release_timer - dt)

	if spikes_deployed:
		spike_charge = 0.0
		_spike_stage = 0
		if r_just_pressed:
			spikes_deployed = false
			_spike_release_timer = 0.34
			susp_vel += 3.2
			visual_pitch_vel += 0.56
			_cam_jolt_vy += 0.42
			_cam_jolt_pitch += 0.022
			if _fx != null:
				_fx.emit_spike_release_steam(get_render_pos(), _car_basis, OUTRIGGER_OFFSETS_6X6 if active_model_idx == VehicleMeshBuilder.MODEL_ARCTIC_EXPEDITION else SPIKE_OFFSETS)
			audio.play_car_spikes(false)
			audio.play_air_brake_hiss(0.62)
			return "retracted"
		return ""

	if r_held:
		spike_charge = minf(1.0, spike_charge + dt / 0.84)
		if spike_charge >= 1.0:
			spike_charge = 0.0
			_spike_stage = 0
			spikes_deployed = true
			vel = Vector3.ZERO
			yaw_vel = 0.0
			surge_timer = 0.0
			is_thrusting = false
			var g_snap: Dictionary = world_ref.query_vehicle_ground_at(pos_x, pos_y + 1.6, pos_z, 2.6)
			var gy_snap: float = float(g_snap["y"])
			if gy_snap > -INF and pos_y <= gy_snap + 0.75:
				pos_y = gy_snap
				grounded = true
				air_time = 0.0
			susp_vel -= 3.6
			visual_pitch_vel -= 0.34
			visual_roll_vel += _rng.randf_range(-0.18, 0.18)
			_cam_jolt_vy -= 0.65
			_cam_jolt_pitch -= 0.030
			audio.play_car_spikes(true)
			if gy_snap > -INF and pos_y <= gy_snap + 0.45 and _fx != null:
				var sp_offs: Array[Vector3] = SPIKE_OFFSETS
				if active_model_idx == VehicleMeshBuilder.MODEL_ARCTIC_EXPEDITION:
					sp_offs = OUTRIGGER_OFFSETS_6X6
				_fx.emit_spike_impact(get_render_pos(), _car_basis, surface_mat, sp_offs, _ground_albedo)
			return "deployed"
		else:
			var want_stage: int = 3 if spike_charge >= 0.66 else (2 if spike_charge >= 0.34 else 1)
			if want_stage > _spike_stage:
				_spike_stage = want_stage
				audio.play_spike_clank(_spike_stage)
				susp_vel -= 1.10 + float(_spike_stage) * 0.28
				visual_roll_vel += _rng.randf_range(-0.24, 0.24)
				_cam_jolt_vy -= 0.22 + float(_spike_stage) * 0.06
	else:
		spike_charge = move_toward(spike_charge, 0.0, dt * 4.5)
		_spike_stage = 0
	return ""


func find_safe_exit_position_f64() -> Dictionary:
	var right_v := Vector3(cos(car_yaw), 0.0, -sin(car_yaw))
	var fwd_v := Vector3(-sin(car_yaw), 0.0, -cos(car_yaw))
	var offsets: Array[Vector3] = [
		-right_v * 2.25, # Left door side (-X)!
		right_v * 2.25,
		-fwd_v * 2.55,
		fwd_v * 2.55,
		Vector3(0.0, 0.25, 2.3),
	]
	for off in offsets:
		var cx: float = pos_x + off.x
		var cz0: float = pos_z + off.z
		var wz: float = world_ref.get_mountain_z_at(cx, pos_y + 0.8)
		var cz: float = maxf(cz0, wz + 0.60)
		var gh: Dictionary = world_ref.query_ground_at(cx, pos_y + 2.4, cz)
		var gy: float = float(gh["y"])
		if gy > -INF and absf(gy - pos_y) < 3.0:
			return {"x": cx, "y": gy + 0.06, "z": cz}
	var safe_z: float = maxf(pos_z + 1.8, world_ref.get_mountain_z_at(pos_x, pos_y + 1.0) + 0.75)
	return {"x": pos_x, "y": pos_y + 0.35, "z": safe_z}


func find_safe_exit_position() -> Vector3:
	var d: Dictionary = find_safe_exit_position_f64()
	return Vector3(float(d["x"]), float(d["y"]), float(d["z"]))


func _get_active_wheel_offsets() -> Array[Vector3]:
	if active_model_idx == VehicleMeshBuilder.MODEL_ARCTIC_EXPEDITION:
		return WHEEL_OFFSETS_6X6
	return WHEEL_OFFSETS


func _get_interior_metrics() -> Dictionary:
	if active_model_idx == VehicleMeshBuilder.MODEL_ARCTIC_EXPEDITION:
		return {
			"floor_y": 1.2556,
			"ceil_y": 2.4438,
			"util_ceil_y": 2.32,
			"util_z_start": 0.95,
			"roof_y": 2.5422,
			"stand_pos": Vector3(0.0, 1.2556, -0.35),
			"door_z_min": -1.14,
			"door_z_max": -0.34,
			"door_z_mid": -0.74,
			"door_x": -1.32,
			"cab_door_x": 1.32,
			"cab_door_z_mid": -0.74,
			"rear_z": 3.08,
			"rear_half_w": 0.54,
			"cabin_x_max": 0.68,
			"cabin_z_min": -1.78,
			"cabin_z_max": 2.74,
			"hull_hx": 1.42,
			"hull_zf": -3.40,
			"hull_zb": 3.16,
			"step_y": 0.76,
			"step_z_min": -1.18,
			"step_z_max": -0.32,
		}
	return {
		"floor_y": 0.92,
		"ceil_y": 2.30,
		"util_ceil_y": 2.30,
		"util_z_start": 999.0,
		"roof_y": 2.40,
		"stand_pos": Vector3(0.0, 0.92, -0.15),
		"door_z_min": -0.88,
		"door_z_max": 0.20,
		"door_z_mid": -0.34,
		"door_x": -1.25,
		"cab_door_x": 999.0,
		"cab_door_z_mid": 0.0,
		"rear_z": 999.0,
		"rear_half_w": 0.0,
		"cabin_x_max": 0.82,
		"cabin_z_min": -1.45,
		"cabin_z_max": 0.90,
		"hull_hx": 1.20,
		"hull_zf": -3.22,
		"hull_zb": 2.94,
		"step_y": 0.80,
		"step_z_min": -0.96,
		"step_z_max": 0.98,
	}


func get_cabin_stand_position_f64() -> Dictionary:
	var m: Dictionary = _get_interior_metrics()
	var sp: Vector3 = m["stand_pos"] as Vector3
	var off: Vector3 = basis * sp
	return {"x": pos_x + off.x, "y": pos_y + off.y, "z": pos_z + off.z}


func get_cabin_stand_position() -> Vector3:
	var d: Dictionary = get_cabin_stand_position_f64()
	return Vector3(float(d["x"]), float(d["y"]), float(d["z"]))


func is_near_steering_wheel_f64(wx: float, wy: float, wz: float) -> bool:
	if not deployed or not has_interior:
		return false
	var lp: Vector3 = basis.inverse() * Vector3(wx - pos_x, wy - pos_y, wz - pos_z)
	return lp.z < -1.05 and absf(lp.x) < 0.85


func is_near_steering_wheel(w_pos: Vector3) -> bool:
	return is_near_steering_wheel_f64(w_pos.x, w_pos.y, w_pos.z)


func try_interact_vehicle_f64(wx: float, wy: float, wz: float, in_cabin: bool, is_flying: bool = false) -> Dictionary:
	var out := {"action": "", "pos": Vector3(wx, wy, wz)}
	if not deployed:
		return out
	var inv_b: Basis = basis.inverse()
	var lp: Vector3 = inv_b * Vector3(wx - pos_x, wy - pos_y, wz - pos_z)
	if not has_interior:
		if lp.length() < 4.5:
			out["action"] = "drive"
		return out

	if in_cabin and is_near_steering_wheel_f64(wx, wy, wz):
		out["action"] = "drive"
		return out

	var m: Dictionary = _get_interior_metrics()

	var door_x: float = float(m["door_x"])
	var door_z_mid: float = float(m["door_z_mid"])
	var cab_x: float = float(m["cab_door_x"])
	var cab_z_mid: float = float(m["cab_door_z_mid"])
	var rear_z: float = float(m["rear_z"])
	var roof_y: float = float(m["roof_y"])

	if not is_flying and (lp.y < -0.6 or lp.y > roof_y + 0.6):
		return out

	var best_kind: String = ""
	var best_d: float = 4.5 if is_flying else 3.2

	var d_left: float = Vector2(lp.x - door_x, lp.z - door_z_mid).length()
	if d_left < best_d:
		best_d = d_left
		best_kind = "left"

	if not in_cabin and _cabinet_pivot != null:
		var d_cab: float = Vector2(lp.x - cab_x, lp.z - cab_z_mid).length()
		if d_cab < best_d:
			best_d = d_cab
			best_kind = "cabinet"

	if _rear_door_l_pivot != null or _rear_door_r_pivot != null:
		var d_rear: float = Vector2(lp.x, lp.z - rear_z).length()
		if d_rear < best_d:
			best_d = d_rear
			best_kind = "rear"

	if best_kind == "left":
		door_open_target = not door_open_target
		out["action"] = "door_open" if door_open_target else "door_close"
	elif best_kind == "cabinet":
		cabinet_open_target = not cabinet_open_target
		out["action"] = "cabinet_open" if cabinet_open_target else "cabinet_close"
	elif best_kind == "rear":
		rear_door_open_target = not rear_door_open_target
		out["action"] = "rear_open" if rear_door_open_target else "rear_close"
	elif in_cabin:
		door_open_target = not door_open_target
		out["action"] = "door_open" if door_open_target else "door_close"

	return out


func try_interact_vehicle(w_pos: Vector3, in_cabin: bool, is_flying: bool = false) -> Dictionary:
	return try_interact_vehicle_f64(w_pos.x, w_pos.y, w_pos.z, in_cabin, is_flying)


func adjust_cam_zoom(delta: float) -> String:
	if delta < 0.0:
		if cockpit_view:
			return ""
		cam_zoom_dist -= 1.05
		if cam_zoom_dist < 4.8:
			cockpit_view = true
			cam_zoom_dist = 0.0
			return "Cockpit View (Scroll Down to Exit)"
	else:
		if cockpit_view:
			cockpit_view = false
			cam_zoom_dist = 5.2
			return "Exterior Chase View"
		cam_zoom_dist = clampf(cam_zoom_dist + 1.05, 5.0, 12.5)
	return ""


func update_door_anim(dt: float) -> void:
	var want_l: float = 1.0 if (door_open_target and not occupied) else 0.0
	var want_c: float = 1.0 if (cabinet_open_target and not occupied) else 0.0
	var want_r: float = 1.0 if (rear_door_open_target and not occupied) else 0.0
	door_open_anim = move_toward(door_open_anim, want_l, dt * 3.6)
	cabinet_open_anim = move_toward(cabinet_open_anim, want_c, dt * 3.8)
	rear_door_open_anim = move_toward(rear_door_open_anim, want_r, dt * 3.4)
	if _door_pivot != null:
		_door_pivot.rotation.y = -deg_to_rad(94.0) * door_open_anim
	if _door_step_pivot != null:
		_door_step_pivot.rotation.z = -deg_to_rad(64.0) * door_open_anim
	if _cabinet_pivot != null:
		_cabinet_pivot.rotation.y = deg_to_rad(95.0) * cabinet_open_anim
	if _rear_door_l_pivot != null:
		_rear_door_l_pivot.rotation.y = -deg_to_rad(105.0) * rear_door_open_anim
	if _rear_door_r_pivot != null:
		_rear_door_r_pivot.rotation.y = deg_to_rad(105.0) * rear_door_open_anim


func step_unoccupied(
	dt: float,
	time_sec: float,
	storm_strength: float,
	storm_dir_x: float,
	storm_dir_z: float,
	world: MountainWorld,
	audio: AscentAudio,
	elev_stage_iv_factor: float = 0.0
) -> Vector3:
	if not deployed:
		return Vector3.ZERO
	var prev_x: float = pos_x
	var prev_y: float = pos_y
	var prev_z: float = pos_z
	var parked_still: bool = grounded and (spikes_deployed or terrain_normal.y > 0.94) and vel.length_squared() < 0.002 and absf(yaw_vel) < 0.01 and absf(susp_vel) < 0.01 and not is_thrusting and boost_burn <= 0.02 and thruster_burn <= 0.02 and ignition_timer <= 0.0 and (_spike_stage == 0)
	if parked_still:
		update_door_anim(dt)
		update_ambient_fx(dt, time_sec)
		if _fx != null:
			_fx.step_fx(dt)
		return Vector3.ZERO
	step_car(dt, time_sec, 0.0, 0.0, false, false, false, false, storm_strength, storm_dir_x, storm_dir_z, world, audio, elev_stage_iv_factor)
	return Vector3(pos_x - prev_x, pos_y - prev_y, pos_z - prev_z)


func resolve_player_on_foot(
	_dt: float,
	w_pos: Vector3,
	w_vel: Vector3,
	_fwd_in: float,
	_jump_held: bool,
	was_in_cabin: bool,
	p_radius: float = 0.38,
	_was_on_ladder: bool = false,
	_crouch_held: bool = false
) -> Dictionary:
	return resolve_player_on_foot_f64(_dt, w_pos.x, w_pos.y, w_pos.z, w_vel, _fwd_in, _jump_held, was_in_cabin, p_radius, _was_on_ladder, _crouch_held)


func resolve_player_on_foot_f64(
	_dt: float,
	wx: float,
	wy: float,
	wz: float,
	w_vel: Vector3,
	_fwd_in: float,
	_jump_held: bool,
	was_in_cabin: bool,
	p_radius: float = 0.38,
	_was_on_ladder: bool = false,
	_crouch_held: bool = false
) -> Dictionary:
	var res := {
		"px": wx,
		"py": wy,
		"pz": wz,
		"pos": Vector3(wx, wy, wz),
		"vel": w_vel,
		"support_y": -INF,
		"in_cabin": false,
		"in_doorway": false,
		"doorway_t": 0.0,
		"on_ladder": false,
		"door_opened": false,
		"prompt": "",
	}
	if not deployed or not has_interior:
		door_open_target = false
		cabinet_open_target = false
		rear_door_open_target = false
		return res

	var m: Dictionary = _get_interior_metrics()
	var floor_y: float = float(m["floor_y"])
	var ceil_y: float = float(m["ceil_y"])
	var roof_y: float = float(m["roof_y"])
	var door_z_min: float = float(m["door_z_min"])
	var door_z_max: float = float(m["door_z_max"])
	var door_z_mid: float = float(m["door_z_mid"])
	var door_x: float = float(m["door_x"])
	var cab_x: float = float(m["cab_door_x"])
	var cab_z_mid: float = float(m["cab_door_z_mid"])
	var rear_z: float = float(m["rear_z"])
	var rear_hw: float = float(m["rear_half_w"])
	var cab_x_max: float = float(m["cabin_x_max"])
	var cab_z_min: float = float(m["cabin_z_min"])
	var cab_z_max: float = float(m["cabin_z_max"])
	var hull_hx: float = float(m["hull_hx"])
	var hull_zf: float = float(m["hull_zf"])
	var hull_zb: float = float(m["hull_zb"])
	var step_y: float = float(m["step_y"])
	var step_z_min: float = float(m["step_z_min"])
	var step_z_max: float = float(m["step_z_max"])

	var b: Basis = basis
	var inv_b: Basis = b.inverse()
	var lp: Vector3 = inv_b * Vector3(wx - pos_x, wy - pos_y, wz - pos_z)
	var lv: Vector3 = inv_b * w_vel
	var door_is_open: bool = door_open_anim > 0.55
	var rear_is_open: bool = rear_door_open_anim > 0.55

	# 1. Contextual interaction prompt (E = Doors / Cabinet / Drive at Steering Wheel!)
	var d_door: float = Vector2(lp.x - door_x, lp.z - door_z_mid).length()
	var d_cab: float = Vector2(lp.x - cab_x, lp.z - cab_z_mid).length()
	var d_rear: float = Vector2(lp.x, lp.z - rear_z).length()
	if was_in_cabin:
		if lp.z < -1.05 and absf(lp.x) < 0.85:
			res["prompt"] = "Driver's Seat · [E] Drive Crawler"
		elif d_rear < 2.4 and _rear_door_l_pivot != null:
			res["prompt"] = "Inside Rear Bay · [E] %s Rear Doors" % ("Close" if rear_door_open_target else "Open")
		else:
			res["prompt"] = "Inside Cabin · [E] %s Side Door · Walk to Wheel to Drive" % ("Close" if door_open_target else "Open")
	elif lp.y > -0.6 and lp.y < roof_y + 0.6:
		if _rear_door_l_pivot != null and d_rear < 3.2:
			res["prompt"] = "[E] %s Rear Doors" % ("Close" if rear_door_open_target else "Open")
		elif _cabinet_pivot != null and d_cab < 3.2:
			res["prompt"] = "[E] %s Electrical Cabinet" % ("Close" if cabinet_open_target else "Open")
		elif d_door < 3.2:
			res["prompt"] = "[E] Close Side Door · Walk Inside" if door_open_target else "[E] Open Side Door"

	# 2. Smooth ground-level doorway entry ramps (wide forgiveness so diagonal exit never catches hull!)
	var door_z_wide: bool = lp.z > door_z_min - 0.10 and lp.z < door_z_max + 0.10
	var door_z_exit: bool = lp.z > door_z_min - 0.22 and lp.z < door_z_max + 0.22
	if door_is_open and door_z_exit and lp.x > -2.30 and lp.x < -0.50 and lp.y >= -0.45 and lp.y < ceil_y:
		var t_ramp: float = clampf((lp.x - (-2.30)) / (-0.82 - (-2.30)), 0.0, 1.0)
		var ramp_y: float = lerpf(0.0, floor_y, t_ramp)
		var still_inside: bool = lp.x > -1.18
		if lp.y < ramp_y + 0.55:
			lp.y = maxf(lp.y, ramp_y)
		# Keep world velocity clamped cleanly (NEVER rotate lv.y through tilted car basis -> zero launch knockback!)
		var safe_v := Vector3(w_vel.x, maxf(0.0, w_vel.y), w_vel.z)
		var h_spd_w: float = sqrt(safe_v.x * safe_v.x + safe_v.z * safe_v.z)
		if h_spd_w > 4.5:
			safe_v.x *= 4.5 / h_spd_w
			safe_v.z *= 4.5 / h_spd_w
		var off_l: Vector3 = b * lp
		var ox_l: float = pos_x + off_l.x
		var oy_l: float = pos_y + off_l.y
		var oz_l: float = pos_z + off_l.z
		res["px"] = ox_l
		res["py"] = oy_l
		res["pz"] = oz_l
		res["pos"] = Vector3(ox_l, oy_l, oz_l)
		res["vel"] = safe_v
		res["support_y"] = pos_y + (b * Vector3(lp.x, ramp_y, lp.z)).y
		res["in_cabin"] = still_inside
		res["in_doorway"] = true
		res["doorway_t"] = t_ramp
		return res

	var rear_x_wide: bool = rear_hw > 0.1 and absf(lp.x) < rear_hw + 0.16
	if rear_is_open and rear_x_wide and lp.z > 2.40 and lp.z < 4.20 and lp.y >= -0.45 and lp.y < ceil_y:
		var t_rr: float = clampf((4.20 - lp.z) / (4.20 - 2.75), 0.0, 1.0)
		var rr_y: float = lerpf(0.0, floor_y, t_rr)
		var still_in_r: bool = lp.z < 3.00
		if lp.y < rr_y + 0.55:
			lp.y = maxf(lp.y, rr_y)
		var safe_vr := Vector3(w_vel.x, maxf(0.0, w_vel.y), w_vel.z)
		var h_spdr: float = sqrt(safe_vr.x * safe_vr.x + safe_vr.z * safe_vr.z)
		if h_spdr > 4.5:
			safe_vr.x *= 4.5 / h_spdr
			safe_vr.z *= 4.5 / h_spdr
		var off_r: Vector3 = b * lp
		var ox_r: float = pos_x + off_r.x
		var oy_r: float = pos_y + off_r.y
		var oz_r: float = pos_z + off_r.z
		res["px"] = ox_r
		res["py"] = oy_r
		res["pz"] = oz_r
		res["pos"] = Vector3(ox_r, oy_r, oz_r)
		res["vel"] = safe_vr
		res["support_y"] = pos_y + (b * Vector3(lp.x, rr_y, lp.z)).y
		res["in_cabin"] = still_in_r
		res["in_doorway"] = true
		res["doorway_t"] = t_rr
		return res

	# 3. Spacious watertight interior roam (strict storage room wall/ceiling anti-clip!)
	var util_z_start: float = float(m.get("util_z_start", 999.0))
	var inside_box: bool = lp.x > -cab_x_max - 0.10 and lp.x < cab_x_max + 0.10 and lp.z > cab_z_min - 0.10 and lp.z < cab_z_max + 0.10 and lp.y >= floor_y - 0.45 and lp.y < ceil_y
	if (was_in_cabin and lp.x > -1.35 and lp.x < cab_x_max + 0.25 and lp.z > cab_z_min - 0.20 and lp.z < cab_z_max + 0.35 and lp.y >= floor_y - 0.45 and lp.y < ceil_y + 0.06) or (inside_box and lp.y < ceil_y - 0.06):
		var min_x: float = -1.34 if (door_is_open and door_z_exit) else -cab_x_max
		var max_z: float = 3.25 if (rear_is_open and rear_x_wide) else cab_z_max
		# Strict rear storage bay keep-out (|x| <= 0.42, z <= 2.66 when rear doors closed!)
		if lp.z > util_z_start:
			min_x = -0.42
			lp.x = clampf(lp.x, -0.42, 0.42)
			if not (rear_is_open and rear_x_wide):
				max_z = minf(max_z, 2.66)
		lp.x = clampf(lp.x, min_x, cab_x_max)
		lp.z = clampf(lp.z, cab_z_min, max_z)
		# Pin player cleanly to cabin floor (no jumping into the ceiling!)
		lp.y = floor_y
		var off_c: Vector3 = b * lp
		var ox_c: float = pos_x + off_c.x
		var oy_c: float = pos_y + off_c.y
		var oz_c: float = pos_z + off_c.z
		res["px"] = ox_c
		res["py"] = oy_c
		res["pz"] = oz_c
		res["pos"] = Vector3(ox_c, oy_c, oz_c)
		res["vel"] = Vector3(w_vel.x, 0.0, w_vel.z)
		res["support_y"] = pos_y + (b * Vector3(lp.x, floor_y, lp.z)).y
		res["in_cabin"] = (lp.x > -1.18) and (lp.z < 3.00)
		return res

	# 4. Walkable roof, bumpers, boarding step & flat wheel tops (zero jump jitter/pushback!)
	var top_h: float = -INF
	if absf(lp.x) < 1.00 and lp.z > -2.12 and lp.z < hull_zb - 0.08:
		top_h = roof_y
	elif absf(lp.x) < 1.02 and lp.z >= hull_zf - 0.14 and lp.z <= hull_zf + 0.28:
		top_h = 1.24
	elif absf(lp.x) < 1.04 and lp.z >= hull_zb - 0.14 and lp.z <= hull_zb + 0.22:
		top_h = 1.18
	elif lp.x > -1.46 and lp.x < -1.02 and lp.z > step_z_min and lp.z < step_z_max:
		top_h = step_y

	if top_h == -INF and lp.y >= 1.22 and lp.y <= 2.15:
		var w_offs_walk: Array[Vector3] = _get_active_wheel_offsets()
		for wi in w_offs_walk.size():
			var wo: Vector3 = w_offs_walk[wi]
			if absf(lp.x - wo.x) < 0.46 and absf(lp.z - wo.z) < _active_wheel_radius + 0.16:
				var base_wy: float = _wheel_base_ys[wi] if wi < _wheel_base_ys.size() else _active_wheel_radius
				top_h = maxf(top_h, base_wy + _active_wheel_radius)

	if top_h > -INF and lp.y >= top_h - 0.52 and lp.y <= top_h + 1.25:
		res["support_y"] = pos_y + (b * Vector3(lp.x, top_h, lp.z)).y
		return res

	# 5. Airtight solid exterior hull push-out (covers ground level lp.y >= -0.80!)
	var moved: bool = false
	if lp.y < roof_y - 0.14 and lp.y > -0.80 and absf(lp.x) < hull_hx + p_radius and lp.z > hull_zf - p_radius and lp.z < hull_zb + p_radius:
		var in_open_left: bool = door_is_open and lp.x < -0.50 and door_z_wide and lp.y >= -0.45
		var in_open_rear: bool = rear_is_open and lp.z > 2.45 and rear_x_wide and lp.y >= -0.45
		if not in_open_left and not in_open_rear:
			var dx_l: float = absf(lp.x - (-hull_hx - p_radius))
			var dx_r: float = absf(lp.x - (hull_hx + p_radius))
			var dz_f: float = absf(lp.z - (hull_zf - p_radius))
			var dz_b: float = absf(lp.z - (hull_zb + p_radius))
			var mm: float = minf(minf(dx_l, dx_r), minf(dz_f, dz_b))
			if mm == dx_l:
				lp.x = -hull_hx - p_radius; lv.x = minf(lv.x, 0.0)
			elif mm == dx_r:
				lp.x = hull_hx + p_radius; lv.x = maxf(lv.x, 0.0)
			elif mm == dz_f:
				lp.z = hull_zf - p_radius; lv.z = minf(lv.z, 0.0)
			else:
				lp.z = hull_zb + p_radius; lv.z = maxf(lv.z, 0.0)
			moved = true

	# 6. Solid 6x6 wheel collision push-out (only below tire crown so jumping on top never pushes back!)
	if lp.y > -0.50 and lp.y < 1.28:
		var w_hw: float = 0.34 + p_radius
		var w_hr: float = _active_wheel_radius + p_radius * 0.85
		for woff in _get_active_wheel_offsets():
			if absf(lp.x - woff.x) < w_hw and absf(lp.z - woff.z) < w_hr:
				var ox: float = w_hw - absf(lp.x - woff.x)
				var oz: float = w_hr - absf(lp.z - woff.z)
				if ox < oz:
					lp.x = woff.x + (w_hw if lp.x >= woff.x else -w_hw); lv.x = 0.0
				else:
					lp.z = woff.z + (w_hr if lp.z >= woff.z else -w_hr); lv.z = 0.0
				moved = true

	if moved:
		var out_v: Vector3 = b * lv
		var oh_spd: float = sqrt(out_v.x * out_v.x + out_v.z * out_v.z)
		if oh_spd > 5.0:
			out_v.x *= 5.0 / oh_spd
			out_v.z *= 5.0 / oh_spd
		out_v.y = clampf(out_v.y, -12.0, 2.0)
		var off_m: Vector3 = b * lp
		var ox_m: float = pos_x + off_m.x
		var oy_m: float = pos_y + off_m.y
		var oz_m: float = pos_z + off_m.z
		res["px"] = ox_m
		res["py"] = oy_m
		res["pz"] = oz_m
		res["pos"] = Vector3(ox_m, oy_m, oz_m)
		res["vel"] = out_v

	return res


func step_car(
	dt: float,
	time_sec: float,
	fwd_in: float,
	steer_in: float,
	boost_in: bool,
	thrust_pressed: bool,
	thrust_held: bool,
	dev_active: bool,
	storm_strength: float,
	storm_dir_x: float,
	storm_dir_z: float,
	world: MountainWorld,
	audio: AscentAudio,
	elev_stage_iv_factor: float = 0.0
) -> void:
	world_ref = world
	_env_night_factor = elev_stage_iv_factor
	_mat_sample_timer -= dt
	var cur_pos_v := Vector3(pos_x, pos_y, pos_z)
	if _mat_sample_timer <= 0.0 or cur_pos_v.distance_squared_to(_mat_sample_pos) > 1.44:
		_mat_sample_timer = 0.12
		_mat_sample_pos = cur_pos_v
		surface_mat = world.get_surface_material_at(pos_x, pos_y, pos_z, terrain_normal)
		if grounded and world.get_water_depth_at(pos_x, pos_y, pos_z) > 0.06:
			surface_mat = "water"
		_ground_albedo = world.get_terrain_albedo_at(pos_x, pos_y, pos_z, terrain_normal, surface_mat)

	# 1. Toggleable Wide Expedition Headlights with Ballast Flicker-On
	var hl_energy: float = 0.0
	var hl_mult: float = 0.0
	if headlights_on:
		hl_mult = 1.0
		if _headlight_flicker_timer > 0.0:
			_headlight_flicker_timer = maxf(0.0, _headlight_flicker_timer - dt)
			var fp: float = 1.0 - (_headlight_flicker_timer / 0.50)
			if fp < 0.14:
				hl_mult = 0.85
			elif fp < 0.28:
				hl_mult = 0.10
			elif fp < 0.44:
				hl_mult = 1.08
			elif fp < 0.58:
				hl_mult = 0.32
			else:
				hl_mult = lerpf(0.74, 1.0, (fp - 0.58) / 0.42)
		hl_energy = (6.2 + elev_stage_iv_factor * 5.2 + storm_strength * 2.2) * hl_mult
	if _headlight_l != null:
		_headlight_l.visible = headlights_on
		_headlight_l.light_energy = hl_energy
	if _headlight_r != null:
		_headlight_r.visible = headlights_on
		_headlight_r.light_energy = hl_energy
	if _roof_spot != null:
		_roof_spot.visible = headlights_on
		_roof_spot.light_energy = hl_energy * 0.90
	if _hl_lens_mat != null:
		_hl_lens_mat.albedo_color = Color(0.24, 0.25, 0.27).lerp(Color(1.0, 0.96, 0.88), clampf(hl_mult, 0.0, 1.0))

	# 2. Startup Engine Ignition Lock, Starter Voltage Dip & Realistic Diesel Catch
	var eff_fwd: float = fwd_in
	var eff_steer: float = steer_in
	var eff_boost: bool = boost_in
	var eff_thrust_pressed: bool = thrust_pressed
	var eff_thrust_held: bool = thrust_held
	_engine_jitter = Vector2.ZERO
	_crank_voltage_mult = 1.0
	_bump_sfx_cd = maxf(0.0, _bump_sfx_cd - dt)
	_air_brake_cd = maxf(0.0, _air_brake_cd - dt)
	_strain_clank_cd = maxf(0.0, _strain_clank_cd - dt)
	if ignition_timer > 0.0:
		var prev_ign: float = ignition_timer
		ignition_timer = maxf(0.0, ignition_timer - dt)
		eff_fwd = 0.0
		eff_steer = 0.0
		eff_boost = false
		eff_thrust_pressed = false
		eff_thrust_held = false
		if grounded:
			vel = Vector3.ZERO
			yaw_vel = 0.0
		if ignition_timer > 0.65:
			var elapsed_i: float = clampf(1.95 - ignition_timer, 0.0, 1.30)
			var pulse_env: float = 0.25 + 0.75 * pow(maxf(0.0, sin((elapsed_i / 1.30) * TAU * 4.0)), 1.35)
			_crank_voltage_mult = lerpf(0.90, 0.56, pulse_env)
			_engine_jitter = Vector2(sin(time_sec * 42.0) * 0.0042 * pulse_env, cos(time_sec * 56.0) * 0.0036 * pulse_env)
			var crank_roll_tgt: float = 0.011 * pulse_env + sin(time_sec * 24.0) * 0.0035 * pulse_env
			visual_roll_offset = lerpf(visual_roll_offset, crank_roll_tgt, minf(1.0, 18.0 * dt))
			_steer_kick_vel += sin(time_sec * 34.0) * 0.45 * pulse_env * dt
		elif prev_ign >= 0.65:
			# Diesel catches with a heavy torque twist, suspension dip, cockpit jolt, and startup exhaust puff!
			visual_roll_vel += 0.28
			visual_pitch_vel += 0.14
			susp_vel -= 0.58
			_cam_jolt_vy -= 0.34
			_cam_jolt_roll += 0.018
			_steer_kick_vel += 0.42
			if _fx != null:
				var ign_b: Basis = basis
				var ign_p: Vector3 = get_render_pos() + ign_b * (_body_root.position if _body_root != null else Vector3.ZERO)
				_fx.emit_diesel_exhaust(ign_p, vel, ign_b, 0.95, true, _active_nozzle_l, _active_nozzle_r, active_model_idx == VehicleMeshBuilder.MODEL_ARCTIC_EXPEDITION)
		else:
			var flare_fade: float = clampf(ignition_timer / 0.65, 0.0, 1.0)
			_crank_voltage_mult = lerpf(1.0, 0.88, flare_fade)
			_engine_jitter = Vector2(sin(time_sec * 48.0) * 0.0026 * flare_fade, cos(time_sec * 62.0) * 0.0022 * flare_fade)

	# Re-apply starter crank voltage dip to headlights cleanly
	if _crank_voltage_mult < 0.999 and headlights_on:
		var dipped_e: float = hl_energy * _crank_voltage_mult
		if _headlight_l != null:
			_headlight_l.light_energy = dipped_e
		if _headlight_r != null:
			_headlight_r.light_energy = dipped_e
		if _roof_spot != null:
			_roof_spot.light_energy = dipped_e * 0.90

	# Lock thrusters & boost completely while ice-spades are anchored (must press R to retract!)
	if spikes_deployed:
		eff_thrust_pressed = false
		eff_thrust_held = false
		eff_boost = false

	# 3. Slope-Aware Cold-Gas Float & Rear Support Thrusters (Space)
	_jump_lock_timer = maxf(0.0, _jump_lock_timer - dt)
	surge_timer = maxf(0.0, surge_timer - dt)
	var probe_gy: float = pos_y if grounded else -INF
	var probe_n: Vector3 = terrain_normal if grounded else Vector3.UP
	if eff_thrust_pressed or not grounded:
		var cg_probe: Dictionary = world.query_vehicle_ground_fast(pos_x, pos_y, pos_z, maxf(0.45, terrain_normal.y))
		probe_gy = float(cg_probe["y"])
		probe_n = Vector3(float(cg_probe["nx"]), float(cg_probe["ny"]), float(cg_probe["nz"])).normalized()
	_hover_alt_agl = clampf(pos_y - probe_gy, 0.0, 12.0) if probe_gy > -INF else 12.0

	var slope_rise_vy: float = 0.0
	if probe_gy > -INF and _hover_alt_agl < 4.5 and probe_n.y > 0.15:
		slope_rise_vy = clampf(-(vel.x * probe_n.x + vel.z * probe_n.z) / maxf(0.30, probe_n.y), -4.0, 14.0)

	var used_burst: bool = false
	is_thrusting = false
	if eff_thrust_pressed and not spikes_deployed and (dev_active or thruster_charge >= 0.05):
		if not dev_active:
			thruster_charge = maxf(0.0, thruster_charge - 0.04)
		thruster_recharge_delay = 0.25
		_jump_lock_timer = 0.12
		used_burst = true
		is_thrusting = true
		grounded = false
		pos_y += 0.08
		vel.y = maxf(vel.y + 2.8, slope_rise_vy + 3.4)
		susp_vel += 0.65
		visual_pitch_offset = lerpf(visual_pitch_offset, 0.032, 0.45)
		audio.play_car_thruster_burst()
		if _fx != null:
			var burst_b: Basis = basis
			var burst_p: Vector3 = get_render_pos() + burst_b * (_body_root.position if _body_root != null else Vector3.ZERO)
			_fx.emit_cold_gas_smoke(burst_p, vel, burst_b, true, _active_nozzle_l, _active_nozzle_r, active_model_idx == VehicleMeshBuilder.MODEL_ARCTIC_EXPEDITION)

	if eff_thrust_held and not used_burst and (dev_active or thruster_charge > 0.01):
		is_thrusting = true
		if not dev_active:
			thruster_charge = maxf(0.0, thruster_charge - 0.12 * dt)
		thruster_recharge_delay = 0.22
		grounded = false
		var fwd_vec := Vector3(-sin(car_yaw), 0.0, -cos(car_yaw))
		var rel_vy: float = vel.y - slope_rise_vy
		if rel_vy < 0.0:
			var catch_accel: float = GRAVITY + 8.5 + clampf(-rel_vy * 2.8, 0.0, 20.0)
			if _hover_alt_agl < 2.6:
				catch_accel += (1.0 - _hover_alt_agl / 2.6) * 8.5
			vel.y += minf(catch_accel * dt, (slope_rise_vy + 1.2) - vel.y)
		elif rel_vy < 2.8:
			var target_rel_vy: float = 2.6
			var lift_accel: float = GRAVITY + clampf((target_rel_vy - rel_vy) * 5.0, 1.8, 12.0)
			if _hover_alt_agl < 2.2:
				lift_accel += (1.0 - _hover_alt_agl / 2.2) * 3.0
			vel.y = minf(slope_rise_vy + 3.4, vel.y + (lift_accel - GRAVITY) * dt + GRAVITY * dt)
		if eff_boost and eff_fwd > 0.05:
			var cur_h_spd: float = sqrt(vel.x * vel.x + vel.z * vel.z)
			if cur_h_spd < MAX_SKIM_SPEED:
				vel.x += fwd_vec.x * 17.5 * dt
				vel.z += fwd_vec.z * 17.5 * dt
		visual_pitch_offset = lerpf(visual_pitch_offset, 0.032, minf(1.0, 5.0 * dt))

	if not is_thrusting:
		if thruster_recharge_delay > 0.0:
			thruster_recharge_delay = maxf(0.0, thruster_recharge_delay - dt)
		else:
			var charge_rate: float = 0.28 if grounded else 0.09
			thruster_charge = minf(1.0, thruster_charge + charge_rate * dt)

	if dev_active:
		thruster_charge = 1.0

	boost_active = eff_boost and eff_fwd > 0.05 and not (spikes_deployed and grounded)
	skim_active = is_thrusting and boost_active
	thruster_burn = lerpf(thruster_burn, 1.0 if is_thrusting else 0.0, minf(1.0, (18.0 if is_thrusting else 10.0) * dt))
	boost_burn = lerpf(boost_burn, 1.0 if boost_active else 0.0, minf(1.0, (16.0 if boost_active else 12.0) * dt))

	# 4. Adaptive Sub-stepped Crawler Physics (1 step down to ~28 FPS to prevent low-FPS substep death spirals)
	var substeps: int = 1 if dt <= 0.036 else 2
	var hdt: float = dt / float(substeps)
	var cached_obs: Array[AscentWorldFeatures.ObstacleData] = world.get_nearby_obstacles(pos_x, pos_y, pos_z)
	var fwd_dir_2d := Vector3(-sin(car_yaw), 0.0, -cos(car_yaw))
	var signed_fwd_speed: float = vel.x * fwd_dir_2d.x + vel.z * fwd_dir_2d.z
	braking_or_reverse = eff_fwd < -0.10 or (absf(eff_fwd) > 0.10 and signf(eff_fwd) != signf(signed_fwd_speed) and absf(signed_fwd_speed) > 1.5)

	for _sub in substeps:
		var spd_h: float = sqrt(vel.x * vel.x + vel.z * vel.z)
		var spd_3d: float = vel.length()

		var up_n: Vector3 = terrain_normal if grounded else Vector3.UP
		var fx0: float = -sin(car_yaw)
		var fz0: float = -cos(car_yaw)
		var fwd_h0 := Vector3(fx0, 0.0, fz0)
		var slope_fwd0: Vector3 = (fwd_h0 - up_n * fwd_h0.dot(up_n)).normalized()
		if slope_fwd0.length_squared() < 0.01:
			slope_fwd0 = fwd_h0
		var v_fwd_pre: float = vel.dot(slope_fwd0)

		# Consistent, predictable heavy-rally steering rack
		var max_steer_rad: float = lerpf(0.46, 0.25, clampf(spd_h / 28.0, 0.0, 1.0))
		var rack_rate: float = 8.4 if absf(eff_steer) > 0.05 else 7.8
		var target_steer_a: float = -eff_steer * max_steer_rad
		steer_angle = lerpf(steer_angle, target_steer_a, minf(1.0, rack_rate * hdt))

		# Only flip steering direction when genuinely reversing or sliding quickly backward (never glitch on hill stalls)
		var dir_sign: float = -1.0 if ((eff_fwd < -0.05 and v_fwd_pre < -0.35) or (eff_fwd <= 0.05 and v_fwd_pre < -2.4)) else 1.0
		var steer_grounded: bool = grounded or (air_time < 0.14 and not is_thrusting)
		if steer_grounded:
			if spikes_deployed or ignition_timer > 0.0:
				yaw_vel = 0.0
			else:
				var min_auth: float = 0.30 if absf(eff_fwd) > 0.05 else 0.18
				var spd_t: float = clampf(spd_3d / 3.0, 0.0, 1.0)
				var move_auth: float = lerpf(min_auth, 1.0, spd_t * spd_t * (3.0 - 2.0 * spd_t))
				var base_steer_rate: float = lerpf(1.62, 1.08, clampf(spd_3d / 28.0, 0.0, 1.0))
				var steer_ramp: float = 7.4
				var steer_return: float = 7.6
				var steer_align: float = 0.66 if surface_mat == "ice" else (0.80 if surface_mat == "snow" else 0.88)
				var target_yaw_vel: float = (-eff_steer) * base_steer_rate * move_auth * dir_sign
				if absf(eff_steer) > 0.05:
					var ramp_rate: float = (steer_ramp * 1.25) if (signf(target_yaw_vel) != signf(yaw_vel) and absf(yaw_vel) > 0.12) else steer_ramp
					yaw_vel = lerpf(yaw_vel, target_yaw_vel, minf(1.0, ramp_rate * hdt))
				else:
					yaw_vel = lerpf(yaw_vel, 0.0, minf(1.0, steer_return * hdt))
				car_yaw = wrapf(car_yaw + yaw_vel * hdt, -PI, PI)
				if absf(yaw_vel) > 0.001 and grounded:
					vel = vel.rotated(up_n, yaw_vel * hdt * steer_align)
		else:
			if spikes_deployed or ignition_timer > 0.0:
				yaw_vel = 0.0
			else:
				var air_target_yaw: float = (-eff_steer) * (1.75 if is_thrusting else 1.15)
				yaw_vel = lerpf(yaw_vel, air_target_yaw, minf(1.0, (6.8 if absf(eff_steer) > 0.05 else 4.8) * hdt))
				car_yaw = wrapf(car_yaw + yaw_vel * hdt, -PI, PI)
				var air_fwd_thrust: float = 9.5 if skim_active else (5.8 if is_thrusting else 3.2)
				vel.x += (-sin(car_yaw)) * eff_fwd * air_fwd_thrust * hdt
				vel.z += (-cos(car_yaw)) * eff_fwd * air_fwd_thrust * hdt

		var fx: float = -sin(car_yaw)
		var fz: float = -cos(car_yaw)
		var fwd_h := Vector3(fx, 0.0, fz)
		var slope_fwd: Vector3 = (fwd_h - up_n * fwd_h.dot(up_n)).normalized()
		if slope_fwd.length_squared() < 0.01:
			slope_fwd = fwd_h
		var slope_right: Vector3 = slope_fwd.cross(up_n).normalized()
		if slope_right.length_squared() < 0.01:
			slope_right = Vector3(cos(car_yaw), 0.0, -sin(car_yaw))

		var v_fwd: float = vel.dot(slope_fwd)
		var v_lat: float = vel.dot(slope_right)
		var prev_v_fwd: float = v_fwd

		var surge_blend: float = clampf(surge_timer, 0.0, 1.0)
		var base_drive_cap: float = 26.4
		var active_cap: float = base_drive_cap
		if skim_active:
			active_cap = MAX_SKIM_SPEED
		elif eff_boost:
			active_cap = lerpf(MAX_BOOST_SPEED, MAX_SKIM_SPEED, surge_blend)
		elif surge_blend > 0.01:
			active_cap = lerpf(base_drive_cap, base_drive_cap * 0.90, surge_blend)

		if grounded:
			if spikes_deployed:
				vel = Vector3.ZERO
				yaw_vel = 0.0
				var strain_pitch: float = eff_fwd * 0.022
				var strain_roll: float = eff_steer * 0.020
				visual_pitch_vel += ((strain_pitch - visual_pitch_offset) * 40.0 - visual_pitch_vel * 10.5) * hdt
				visual_roll_vel += ((strain_roll - visual_roll_offset) * 40.0 - visual_roll_vel * 10.5) * hdt
				visual_pitch_offset = clampf(visual_pitch_offset + visual_pitch_vel * hdt, -0.09, 0.10)
				visual_roll_offset = clampf(visual_roll_offset + visual_roll_vel * hdt, -0.11, 0.11)

			elif ignition_timer > 0.0:
				vel = Vector3.ZERO
				yaw_vel = 0.0
				visual_pitch_vel += (-visual_pitch_offset * 34.0 - visual_pitch_vel * 9.5) * hdt
				visual_roll_vel += (-visual_roll_offset * 34.0 - visual_roll_vel * 9.5) * hdt
				visual_pitch_offset = clampf(visual_pitch_offset + visual_pitch_vel * hdt, -0.06, 0.06)
				visual_roll_offset = clampf(visual_roll_offset + visual_roll_vel * hdt, -0.06, 0.06)
			else:
				var mat_grip: float = 8.4
				var mat_power: float = 1.0
				var hold_fwd: float = 4.4
				var hold_lat: float = 10.5
				match surface_mat:
					"ice":
						mat_grip = 4.0
						mat_power = 0.93
						hold_fwd = 0.95
						hold_lat = 3.20
					"snow":
						mat_grip = 6.4
						mat_power = 0.99
						hold_fwd = 2.75
						hold_lat = 5.80
					"dirt", "grass":
						mat_grip = 8.4
						mat_power = 1.05
						hold_fwd = 4.40
						hold_lat = 7.40
					"water":
						mat_grip = 6.8
						mat_power = 0.90
						hold_fwd = 3.00
						hold_lat = 5.40
					_:
						mat_grip = 8.8
						mat_power = 1.05
						hold_fwd = 4.65
						hold_lat = 7.80

				var grav_fwd: float = -GRAVITY * 0.78 * slope_fwd.y
				var grav_lat: float = -GRAVITY * 0.64 * slope_right.y
				var wind_fwd: float = 0.0
				var wind_lat: float = 0.0
				if storm_strength > 0.08:
					var wind_push: float = storm_strength * 13.0
					wind_fwd = (storm_dir_x * slope_fwd.x + storm_dir_z * slope_fwd.z) * wind_push
					wind_lat = (storm_dir_x * slope_right.x + storm_dir_z * slope_right.z) * wind_push

				# Unified Heavy Arcade-Rally Crawler Drivetrain & Slope Physics
				var uphill_factor: float = maxf(0.0, slope_fwd.y)
				var downhill_factor: float = maxf(0.0, -slope_fwd.y)
				_boost_spool = move_toward(_boost_spool, 1.0 if (eff_boost and eff_fwd > 0.05) else 0.0, 5.0 * hdt)

				var sr: float = clampf(maxf(0.0, v_fwd) / maxf(1.5, active_cap), 0.0, 1.0)
				var base_acc: float = (17.5 * pow(1.0 - sr, 0.60) + 4.4 * (1.0 - sr)) * mat_power * lerpf(1.0, 1.18, surge_blend)
				if v_fwd >= active_cap:
					base_acc = 0.0
				var boost_acc: float = (14.8 * pow(1.0 - sr * 0.30, 0.50)) * _boost_spool
				var steep_excess: float = maxf(0.0, uphill_factor - 0.60)
				var st_res: float = pow(steep_excess / 0.25, 2.0) * 13.0 * lerpf(1.0, 0.28, _boost_spool)
				var grav_climb_drag: float = GRAVITY * 0.46 * uphill_factor + st_res
				# Match downhill coasting gravity so pressing W downhill NEVER slows you down compared to coasting!
				var grav_down_push: float = GRAVITY * 0.78 * downhill_factor
				var brake_rate: float = 21.0
				var coast_drag: float = 3.8
				var pitch_gain: float = 0.94
				var roll_gain: float = 1.08

				var accel_force: float = base_acc + boost_acc

				# Track real engine load & steep uphill struggle strain (drives crawler lugging audio!)
				var want_load: float = clampf(absf(eff_fwd) * (0.25 + uphill_factor * 1.15), 0.0, 1.0)
				engine_load = lerpf(engine_load, want_load, minf(1.0, 4.5 * hdt))
				var struggle_spd: float = 1.0 - clampf(maxf(0.0, v_fwd) / 11.5, 0.0, 1.0)
				var want_strain: float = clampf((uphill_factor * 1.45 + steep_excess * 2.2) * struggle_spd, 0.0, 1.0) * clampf(eff_fwd, 0.0, 1.0)
				climb_strain = lerpf(climb_strain, want_strain, minf(1.0, 4.2 * hdt))

				# Realistic parking hold ONLY on gentle slopes where gravity does NOT overcome tire resting grip!
				var grav_pull_fwd: float = grav_fwd + wind_fwd
				var grav_pull_lat: float = grav_lat + wind_lat
				var can_hold_slope: bool = terrain_normal.y > 0.935 and absf(grav_pull_fwd) <= hold_fwd and absf(grav_pull_lat) <= hold_lat * 0.65
				var static_hold: bool = can_hold_slope and absf(eff_fwd) <= 0.05 and absf(eff_steer) <= 0.05 and vel.length() < 0.45 and not is_thrusting and ignition_timer <= 0.0
				if static_hold:
					if _brake_hold_time > 0.28 and _air_brake_cd <= 0.0:
						audio.play_air_brake_hiss(clampf(_brake_hold_time * 0.85, 0.45, 0.95))
						_air_brake_cd = 1.6
					_brake_hold_time = 0.0
					vel = Vector3.ZERO
					yaw_vel = 0.0
					_smooth_accel_g = lerpf(_smooth_accel_g, 0.0, minf(1.0, 8.0 * hdt))
					_smooth_turn_g = lerpf(_smooth_turn_g, 0.0, minf(1.0, 8.0 * hdt))
					susp_off = lerpf(susp_off, 0.0, minf(1.0, 7.5 * hdt))
					susp_vel = lerpf(susp_vel, 0.0, minf(1.0, 9.5 * hdt))
					visual_pitch_offset = lerpf(visual_pitch_offset, 0.0, minf(1.0, 7.5 * hdt))
					visual_roll_offset = lerpf(visual_roll_offset, 0.0, minf(1.0, 7.5 * hdt))
					visual_pitch_vel = lerpf(visual_pitch_vel, 0.0, minf(1.0, 10.0 * hdt))
					visual_roll_vel = lerpf(visual_roll_vel, 0.0, minf(1.0, 10.0 * hdt))
					if absf(susp_off) < 0.0004: susp_off = 0.0
					if absf(visual_pitch_offset) < 0.0004: visual_pitch_offset = 0.0
					if absf(visual_roll_offset) < 0.0004: visual_roll_offset = 0.0
					_prev_fwd_in = eff_fwd
					_prev_steer_in = eff_steer
				elif absf(eff_fwd) > 0.05:
					var is_braking: bool = (eff_fwd > 0.0 and v_fwd < -0.5) or (eff_fwd < 0.0 and v_fwd > 0.5)
					if is_braking and absf(v_fwd) > 3.2:
						_brake_hold_time = minf(1.5, _brake_hold_time + hdt)
					elif not is_braking:
						if _brake_hold_time > 0.35 and _air_brake_cd <= 0.0:
							audio.play_air_brake_hiss(clampf(_brake_hold_time * 0.75, 0.40, 0.90))
							_air_brake_cd = 1.6
						_brake_hold_time = 0.0
					if is_braking:
						v_fwd = move_toward(v_fwd, 0.0, brake_rate * hdt)
					elif eff_fwd > 0.0:
						# Controlled downhill momentum: natural gravity assist with realistic rolling/aero regulation on steep drops
						var net_drive: float = accel_force * eff_fwd - grav_climb_drag + grav_down_push
						v_fwd += net_drive * hdt
						if downhill_factor <= 0.04 and v_fwd > active_cap:
							v_fwd = lerpf(v_fwd, active_cap, minf(1.0, 2.2 * hdt))
						elif downhill_factor > 0.04 and v_fwd > active_cap:
							v_fwd = lerpf(v_fwd, active_cap + downhill_factor * 5.2, minf(1.0, 1.85 * hdt))
					else:
						var rev_drive: float = (11.5 * mat_power) * eff_fwd - grav_climb_drag * 0.55 + grav_down_push * 0.65
						if v_fwd > -MAX_REV_SPEED or rev_drive > 0.0:
							v_fwd += rev_drive * hdt
						if uphill_factor <= 0.04 and v_fwd < -MAX_REV_SPEED:
							v_fwd = lerpf(v_fwd, -MAX_REV_SPEED, minf(1.0, 4.0 * hdt))
					v_fwd += wind_fwd * 0.30 * hdt
				else:
					if _brake_hold_time > 0.32 and _air_brake_cd <= 0.0:
						audio.play_air_brake_hiss(clampf(_brake_hold_time * 0.80, 0.45, 0.92))
						_air_brake_cd = 1.6
					_brake_hold_time = maxf(0.0, _brake_hold_time - hdt * 1.4)
					var net_fwd_pull: float = grav_fwd + wind_fwd
					if absf(net_fwd_pull) > hold_fwd:
						var slip_fwd: float = net_fwd_pull - signf(net_fwd_pull) * (hold_fwd * 0.65)
						v_fwd += slip_fwd * hdt
						v_fwd = move_toward(v_fwd, 0.0, 1.15 * hdt)
					else:
						v_fwd = move_toward(v_fwd, 0.0, coast_drag * hdt)

				# Consistent speed-preserving rally lateral grip (predictable across snow, dirt, rock, and side-slopes)
				var lat_grip_mult: float = 0.82
				var steep_side: float = clampf((0.82 - up_n.y) / 0.28, 0.0, 1.0)
				var lat_slip_scale: float = 0.85 if surface_mat == "ice" else steep_side * 0.65
				var net_lat_pull: float = grav_lat * lat_slip_scale + wind_lat
				if absf(net_lat_pull) > hold_lat:
					var slip_lat: float = net_lat_pull - signf(net_lat_pull) * (hold_lat * 0.72)
					v_lat += slip_lat * 0.58 * hdt
					v_lat = move_toward(v_lat, 0.0, (mat_grip * 0.92 * lat_grip_mult) * hdt)
				else:
					v_lat = move_toward(v_lat, 0.0, mat_grip * 1.32 * lat_grip_mult * hdt)

				# Preserve normal velocity naturally: outward crest lift decays by gravity (never glued to surface!)
				var v_n_cur: float = vel.dot(up_n)
				var v_n_keep: float = maxf(0.0, v_n_cur - GRAVITY * 1.15 * hdt) if v_n_cur > 0.0 else v_n_cur
				vel = slope_fwd * v_fwd + slope_right * v_lat + up_n * v_n_keep

				# Planted, critically damped heavy expedition suspension
				var accel_g: float = clampf((v_fwd - prev_v_fwd) / maxf(hdt, 0.004) / 19.0, -1.2, 1.2)
				_smooth_accel_g = lerpf(_smooth_accel_g, accel_g, minf(1.0, 7.0 * hdt))
				var turn_g: float = clampf((-yaw_vel * v_fwd) / 14.5 + v_lat * 0.075, -1.2, 1.2)
				_smooth_turn_g = lerpf(_smooth_turn_g, turn_g, minf(1.0, 6.8 * hdt))
				var target_pitch: float = clampf((_smooth_accel_g * 0.130 + (0.040 if boost_active else 0.0)) * pitch_gain, -0.17, 0.18)
				var target_roll: float = clampf((_smooth_turn_g * 0.115 + eff_steer * 0.024 * clampf(spd_h / 7.5, 0.0, 1.0)) * roll_gain, -0.14, 0.14)
				var d_fwd: float = eff_fwd - _prev_fwd_in
				if absf(d_fwd) > 0.35:
					visual_pitch_vel += clampf(d_fwd * 0.42 * pitch_gain, -0.62, 0.62)
					susp_vel -= absf(d_fwd) * 0.30 * pitch_gain
				var d_steer: float = eff_steer - _prev_steer_in
				if absf(d_steer) > 0.25:
					visual_roll_vel += clampf(d_steer * clampf(spd_h / 10.5, 0.0, 1.0) * 0.24 * roll_gain, -0.36, 0.36)
				_prev_fwd_in = eff_fwd
				_prev_steer_in = eff_steer
				visual_pitch_vel += ((target_pitch - visual_pitch_offset) * 13.0 - visual_pitch_vel * 7.8) * hdt
				visual_roll_vel += ((target_roll - visual_roll_offset) * 14.5 - visual_roll_vel * 8.2) * hdt
				visual_pitch_offset = clampf(visual_pitch_offset + visual_pitch_vel * hdt, -0.175, 0.185)
				visual_roll_offset = clampf(visual_roll_offset + visual_roll_vel * hdt, -0.145, 0.145)

		else:
			if spikes_deployed:
				vel = Vector3.ZERO
				yaw_vel = 0.0
			else:
				if ignition_timer > 0.0:
					vel.x = move_toward(vel.x, 0.0, 28.0 * hdt)
					vel.z = move_toward(vel.z, 0.0, 28.0 * hdt)
					yaw_vel = 0.0
				# Heavy 12-ton airborne gravity ONLY when genuinely airborne (never 2.15G while scraping/sliding on a steep slope!)
				var truly_airborne: bool = (_hover_alt_agl > 0.65) and (air_time > 0.10)
				var air_grav_mult: float = 1.0 if (is_thrusting or not truly_airborne) else (2.05 if vel.y < 0.0 else 1.85)
				vel.y -= GRAVITY * air_grav_mult * hdt
				if not truly_airborne and not is_thrusting:
					vel *= maxf(0.0, 1.0 - 1.35 * hdt)
			var air_pitch_tgt: float = clampf(0.030 + vel.y * 0.009, -0.04, 0.08) if is_thrusting else clampf(vel.y * 0.012, -0.12, 0.14)
			var air_roll_tgt: float = clampf(-yaw_vel * 0.025, -0.07, 0.07)
			visual_pitch_vel += ((air_pitch_tgt - visual_pitch_offset) * 20.0 - visual_pitch_vel * 7.4) * hdt
			visual_roll_vel += ((air_roll_tgt - visual_roll_offset) * 20.0 - visual_roll_vel * 7.4) * hdt
			visual_pitch_offset = clampf(visual_pitch_offset + visual_pitch_vel * hdt, -0.14, 0.15)
			visual_roll_offset = clampf(visual_roll_offset + visual_roll_vel * hdt, -0.12, 0.12)

		if not grounded and storm_strength > 0.08:
			vel.x += storm_dir_x * storm_strength * 6.5 * hdt
			vel.z += storm_dir_z * storm_strength * 6.5 * hdt

		var total_spd: float = vel.length()
		var downhill_bonus_cap: float = maxf(0.0, -slope_fwd.y) * 6.0 if grounded else 0.0
		var soft_cap: float = active_cap * 1.04 + downhill_bonus_cap
		if total_spd > soft_cap:
			var target_spd: float = lerpf(total_spd, soft_cap, minf(1.0, (2.6 if not grounded else 3.6) * hdt))
			target_spd = minf(target_spd, ABSOLUTE_MAX_SPEED)
			vel = vel * (target_spd / total_spd)
		vel.y = clampf(vel.y, -34.0, 18.0)

		pos_x += vel.x * hdt
		pos_z += vel.z * hdt
		pos_y += vel.y * hdt

		var wall_res: Dictionary = world.resolve_vehicle_walls(pos_x, pos_y, pos_z, vel.x, vel.z, CHASSIS_RADIUS, CAR_MAX_WALK_NY)
		pos_x = float(wall_res["px"])
		pos_y = float(wall_res["py"])
		pos_z = float(wall_res["pz"])
		vel.x = float(wall_res["vx"])
		vel.z = float(wall_res["vz"])
		var s_mid_clear: float = float(wall_res.get("s_mid", 0.0))
		var wall_triggered: bool = bool(wall_res.get("hit_wall", false))

		# Smooth slope-aware hull anti-clipping (fast-skipped on open gentle terrain; 6 bounding corners × 1 pass near slopes/walls):
		if world.voxel_gen != null and (wall_triggered or s_mid_clear < 2.25 or terrain_normal.y < 0.72):
			var hull_pad: float = 0.14
			for hp in HULL_PROBES:
				var pt_off: Vector3 = _car_basis * hp
				var ptx: float = pos_x + pt_off.x
				var pty: float = pos_y + pt_off.y
				var ptz: float = pos_z + pt_off.z
				var s_val: float = world.voxel_gen.eval_sdf(ptx, pty, ptz)
				if s_val < hull_pad:
					var fn: Vector3 = world.voxel_gen.eval_normal_fast(ptx, pty, ptz, s_val, 0.45)
					var rel_up: float = fn.dot(_car_basis.y)
					var side_hit: float = absf(fn.dot(_car_basis.x))
					var pen: float = hull_pad - s_val
					if fn.y >= 0.36 and side_hit < 0.68:
						if rel_up < 0.88:
							pos_y += minf(pen * 0.55, 0.14)
							if hp.z < -2.0:
								terrain_normal = terrain_normal.lerp(fn, minf(1.0, 4.5 * hdt)).normalized()
					elif fn.y < 0.36 or rel_up < 0.52:
						var push: float = minf(pen * 0.55, 0.18)
						pos_x += fn.x * push
						pos_z += fn.z * push
						if fn.y < 0.0:
							pos_y += fn.y * push
						var v_in: float = vel.x * fn.x + vel.z * fn.z
						if v_in < 0.0:
							vel.x -= fn.x * v_in * 0.90
							vel.z -= fn.z * v_in * 0.90

		var obs_ramp_y: float = -INF
		for o in cached_obs:
			var dx_o: float = pos_x - o.x
			if absf(dx_o) > 8.0:
				continue
			var dz_o: float = pos_z - o.z
			if absf(dz_o) > 8.0:
				continue
			var min_r: float = o.radius + 0.30
			var d_sq: float = dx_o * dx_o + dz_o * dz_o
			if d_sq < min_r * min_r:
				if pos_y >= o.top_y - 0.85 and pos_y <= o.top_y + 0.35:
					if o.top_y > obs_ramp_y:
						obs_ramp_y = o.top_y
				elif pos_y < o.top_y - 0.85 and pos_y > o.y - 2.2:
					var d_o: float = maxf(0.001, sqrt(d_sq))
					var nx_o: float = dx_o / d_o
					var nz_o: float = dz_o / d_o
					var overlap: float = min_r - d_o
					pos_x += nx_o * overlap
					pos_z += nz_o * overlap
					var v_into: float = vel.x * nx_o + vel.z * nz_o
					if v_into < 0.0:
						vel.x -= v_into * nx_o
						vel.z -= v_into * nz_o

		var cg: Dictionary = world.query_vehicle_ground_fast(pos_x, pos_y, pos_z, maxf(0.45, terrain_normal.y))
		var center_y: float = maxf(float(cg["y"]), obs_ramp_y)
		var hit_cn := up_n
		if float(cg["y"]) > -INF:
			hit_cn = Vector3(float(cg["nx"]), float(cg["ny"]), float(cg["nz"])).normalized()
			if hit_cn.y < 0.04:
				hit_cn = Vector3(hit_cn.x, 0.04, hit_cn.z).normalized()

		var was_grounded: bool = grounded
		var norm_vel: float = vel.dot(hit_cn)
		var parked_still_hold: bool = grounded and absf(eff_fwd) <= 0.05 and absf(eff_steer) <= 0.05 and vel.length_squared() < 0.001 and terrain_normal.y > 0.935 and not is_thrusting and ignition_timer <= 0.0
		var eff_gy: float = center_y
		if was_grounded and _has_wheel_plane_y and center_y > -INF and absf(_wheel_plane_y - center_y) < 1.05:
			var clamped_wp: float = clampf(_wheel_plane_y, center_y - 0.35, center_y + 0.45)
			eff_gy = lerpf(center_y, clamped_wp, 0.50)

		# Heavy planted 12-ton contact & crest liftoff: long-travel 6x6 wheels soak up bumps cleanly without jumping or gluing!
		var launch_vn_thr: float = 2.15
		var launch_spd_thr: float = 11.5
		var launching_crest: bool = was_grounded and norm_vel > launch_vn_thr and vel.length() > launch_spd_thr
		var droop_reach: float = 0.34 if was_grounded else 0.09
		if parked_still_hold:
			vel = Vector3.ZERO
			yaw_vel = 0.0
		elif spikes_deployed and not is_thrusting and center_y > -INF and pos_y <= center_y + 0.75:
			pos_y = center_y
			vel = Vector3.ZERO
			yaw_vel = 0.0
			grounded = true
			air_time = 0.0
		elif center_y > -INF and eff_gy > -INF and pos_y <= eff_gy + droop_reach and (not launching_crest or pos_y < eff_gy - 0.02) and not is_thrusting and _jump_lock_timer <= 0.0:
			var impact_spd: float = -norm_vel
			var steep_cliff: bool = hit_cn.y < 0.24
			if not was_grounded and air_time > 0.14:
				if impact_spd > 2.4:
					# Heavy planted landing: absorb impact into suspension squat with ZERO upward bounce!
					susp_vel -= clampf(impact_spd * 0.44, 0.70, 3.2)
					visual_pitch_vel -= clampf(impact_spd * 0.042, 0.0, 0.32)
					visual_roll_vel += _rng.randf_range(-0.14, 0.14) * clampf(impact_spd / 8.5, 0.3, 1.0)
					_cam_jolt_vy -= clampf(impact_spd * 0.11, 0.22, 1.20)
					_cam_jolt_pitch -= clampf(impact_spd * 0.0048, 0.01, 0.048)
					_cam_jolt_roll += _rng.randf_range(-0.022, 0.022) * clampf(impact_spd / 8.5, 0.3, 1.0)
					_steer_kick_vel += _rng.randf_range(-1.25, 1.25) * clampf(impact_spd / 8.0, 0.3, 1.1)
					audio.play_car_land(impact_spd)
					if _fx != null:
						_fx.emit_land_dust(get_render_pos(), impact_spd, surface_mat, _ground_albedo)
					var absorb_m: float = 1.0 - clampf((impact_spd - 5.5) * 0.008, 0.0, 0.05)
					vel.x *= absorb_m
					vel.z *= absorb_m
				if vel.y > 0.0:
					vel.y = 0.0
			if steep_cliff:
				pos_y = maxf(pos_y, center_y)
				if norm_vel < 0.0:
					vel -= hit_cn * norm_vel
				# Realistic steep-rock / snow friction so steep cliffs never become frictionless runaway slides!
				vel *= maxf(0.0, 1.0 - 2.4 * hdt)
				var cliff_spd: float = vel.length()
				var cliff_cap: float = minf(active_cap * 1.12, 26.0)
				if cliff_spd > cliff_cap:
					vel *= (cliff_cap / cliff_spd)
				_prev_center_y = center_y
				_has_prev_center_y = true
				grounded = false
				air_time += hdt
			else:
				if was_grounded:
					if _has_prev_center_y:
						var dy_bump: float = eff_gy - _prev_center_y
						if absf(dy_bump) > 0.032:
							var bump_imp: float = clampf(dy_bump * 1.75, -0.52, 0.52)
							susp_vel -= bump_imp
							var spd_factor: float = clampf(spd_h / 12.0, 0.25, 1.25)
							_cam_jolt_vy -= clampf(dy_bump * 0.65 * spd_factor, -0.42, 0.42)
							_cam_jolt_pitch -= clampf(dy_bump * 0.032 * spd_factor, -0.018, 0.018)
							_steer_kick_vel += _rng.randf_range(-0.85, 0.85) * clampf(absf(dy_bump) * 6.5 * spd_factor, 0.0, 1.1)
							if absf(dy_bump) > 0.16 and spd_h > 4.2 and _bump_sfx_cd <= 0.0:
								audio.play_suspension_thud(clampf(absf(dy_bump) * 3.0 * spd_factor, 0.30, 0.90))
								_bump_sfx_cd = 0.30
					_prev_center_y = eff_gy
					_has_prev_center_y = true
					if pos_y < eff_gy:
						pos_y = eff_gy
					elif pos_y > eff_gy + 0.01:
						# Pure surface-normal settling pull (orthogonal to slope_fwd -> ZERO artificial downhill acceleration!)
						vel -= hit_cn * (GRAVITY * 1.15 * hdt)
				else:
					pos_y = eff_gy
					_prev_center_y = eff_gy
					_has_prev_center_y = true
				if pos_y <= eff_gy + 0.02:
					var vn_ground: float = vel.dot(hit_cn)
					if vn_ground < 0.0:
						vel -= hit_cn * vn_ground
				grounded = true
				air_time = 0.0
		else:
			if was_grounded and not is_thrusting and not used_burst and vel.y > 1.0:
				# Heavy 12-ton chassis damps excessive upward ridge pop so it stays planted and weighty!
				vel.y = minf(vel.y * 0.52, 8.5)
			if center_y > -INF and pos_y < center_y:
				pos_y = center_y
				if norm_vel < 0.0:
					vel -= hit_cn * norm_vel
				vel *= maxf(0.0, 1.0 - 1.75 * hdt)
			grounded = false
			air_time += hdt


		# Critically damped heavy truck shock absorber: absorbs drops cleanly without springy bounce or rigid lock
		var susp_damp: float = 11.5 if susp_vel > 0.0 else 6.5
		var susp_force: float = -18.0 * susp_off - susp_damp * susp_vel
		susp_vel += susp_force * hdt
		susp_off = clampf(susp_off + susp_vel * hdt, -0.28, 0.08)

	# 5. Animate 3-stage stepped hydraulic spikes, sample wheel suspension & normal cleanly, then apply visual transform
	var target_spike_anim: float = 0.0
	if spikes_deployed:
		target_spike_anim = 1.0
	elif _spike_stage == 1:
		target_spike_anim = 0.18
	elif _spike_stage == 2:
		target_spike_anim = 0.36
	elif _spike_stage == 3:
		target_spike_anim = 0.56
	var sp_rate: float = 26.0 if (spikes_deployed or _spike_stage > 0) else (14.0 if _spike_release_timer > 0.0 else 9.0)
	spike_anim = move_toward(spike_anim, target_spike_anim, sp_rate * dt)
	_sample_wheels_and_normal(dt, world)

	speed_mps = 0.0 if ((spikes_deployed or ignition_timer > 0.0) and grounded) else (vel.length() if grounded else sqrt(vel.x * vel.x + vel.z * vel.z))
	var ref_cap: float = MAX_SKIM_SPEED if skim_active else (MAX_BOOST_SPEED if eff_boost else MAX_DRIVE_SPEED)
	max_speed_ratio = clampf(speed_mps / maxf(1.0, ref_cap), 0.0, 1.25)
	wheel_spin -= (vel.x * (-sin(car_yaw)) + vel.z * (-cos(car_yaw))) * dt / maxf(0.25, _active_wheel_radius)

	# 5a. Engine RPM decoupled from boost/thrusters (tracks wheel drive ratio + throttle + climb load)
	var want_rpm: float = 0.0
	if ignition_timer > 0.0:
		want_rpm = lerpf(0.08, 0.40, clampf(ignition_timer / 1.05, 0.0, 1.0)) if ignition_timer <= 1.05 else 0.0
	elif not occupied:
		want_rpm = 0.0
	elif spikes_deployed and grounded:
		want_rpm = absf(eff_fwd) * 0.25
	elif not grounded:
		want_rpm = 0.08 + absf(eff_fwd) * 0.24
	else:
		var drive_ratio: float = clampf(speed_mps / MAX_DRIVE_SPEED, 0.0, 1.0)
		var thr_mag: float = absf(eff_fwd)
		want_rpm = clampf(0.06 + drive_ratio * 0.64 + thr_mag * 0.22 + engine_load * 0.10, 0.06, 1.0)
	var rpm_rate: float = 4.5 if want_rpm > engine_rpm else 3.2
	engine_rpm = lerpf(engine_rpm, want_rpm, minf(1.0, rpm_rate * dt))


	# 5b. Smooth Low-Frequency Engine Idle/Load Rumble, Max-Speed Vibration & Camera Jolt Springs
	if ignition_timer <= 0.0 and occupied:
		var rumble_amp: float = lerpf(0.0010, 0.0024, engine_load) + (0.0009 if boost_active else 0.0)
		var rumble_hz: float = lerpf(13.5, 22.0, clampf(speed_mps / 24.0 + engine_load * 0.40, 0.0, 1.0))
		var rx_vib: float = sin(time_sec * rumble_hz * 1.13) * rumble_amp * 0.65
		var ry_vib: float = sin(time_sec * rumble_hz) * rumble_amp
		var hi_spd_w: float = clampf((max_speed_ratio - 0.80) / 0.22, 0.0, 1.0)
		if hi_spd_w > 0.01 and grounded:
			var hi_amp: float = hi_spd_w * hi_spd_w * 0.0042
			rx_vib += sin(time_sec * 47.0) * hi_amp
			ry_vib += cos(time_sec * 53.0) * hi_amp * 0.85
			_cam_jolt_roll += sin(time_sec * 39.0) * hi_spd_w * 0.0015 * dt * 18.0
		_engine_jitter = Vector2(rx_vib, ry_vib)
	elif ignition_timer <= 0.0:
		_engine_jitter = Vector2.ZERO
		engine_load = lerpf(engine_load, 0.0, minf(1.0, 5.0 * dt))
		climb_strain = lerpf(climb_strain, 0.0, minf(1.0, 5.0 * dt))

	var sk_f: float = -26.0 * _steer_kick - 7.5 * _steer_kick_vel
	_steer_kick_vel += sk_f * dt
	_steer_kick = clampf(_steer_kick + _steer_kick_vel * dt, -0.24, 0.24)

	var cj_f: float = -28.0 * _cam_jolt_y - 7.2 * _cam_jolt_vy
	_cam_jolt_vy += cj_f * dt
	_cam_jolt_y = clampf(_cam_jolt_y + _cam_jolt_vy * dt, -0.14, 0.10)
	_cam_jolt_pitch = lerpf(_cam_jolt_pitch, 0.0, minf(1.0, 8.5 * dt))
	_cam_jolt_roll = lerpf(_cam_jolt_roll, 0.0, minf(1.0, 8.5 * dt))

	_update_visual_transform(dt, time_sec)

	# 6. Heavy 6-Wheel Tire Roost, Diesel Exhaust Plumes, Rear Turbo Sparks & Cold-Gas Smoke
	if _fx != null:
		var r_pos_fx: Vector3 = get_render_pos()
		var drift_intensity: float = absf(vel.dot(Vector3(cos(car_yaw), 0.0, -sin(car_yaw))))
		if grounded and not spikes_deployed and speed_mps > 1.8 and (absf(eff_fwd) > 0.15 or drift_intensity > 1.3):
			var roost_rate: float = speed_mps * (1.65 if eff_boost else 1.15) + drift_intensity * 1.8 + engine_load * 5.5
			_roost_accum = minf(_roost_accum + dt * roost_rate, 0.96)
			var roost_int: float = clampf(0.55 + speed_mps * 0.032 + engine_load * 0.45 + (0.30 if boost_active else 0.0), 0.45, 1.55)
			var slip_norm: float = clampf(drift_intensity / 5.0 + (0.45 if (surface_mat == "snow" or surface_mat == "ice") and absf(eff_fwd) > 0.3 else 0.0), 0.0, 1.0)
			while _roost_accum >= 0.48:
				_roost_accum -= 0.48
				_fx.emit_tire_roost(r_pos_fx, vel, _car_basis, surface_mat, _get_active_wheel_offsets(), roost_int, slip_norm, _ground_albedo, world, terrain_normal)

		# Exact nozzle-aligned render transform matching _body_root (includes visual pitch squat, roll, & suspension!)
		var body_fx_basis: Basis = basis
		var body_fx_pos: Vector3 = r_pos_fx + body_fx_basis * (_body_root.position if _body_root != null else Vector3.ZERO)

		if occupied and ignition_timer <= 0.65 and boost_burn <= 0.25:
			var exh_rate: float = lerpf(3.8, 13.5, engine_load)
			_exhaust_accum = minf(_exhaust_accum + dt * exh_rate, 2.0)
			while _exhaust_accum >= 1.0:
				_exhaust_accum -= 1.0
				_fx.emit_diesel_exhaust(
					body_fx_pos, vel, body_fx_basis, engine_load, false,
					_active_nozzle_l, _active_nozzle_r, active_model_idx == VehicleMeshBuilder.MODEL_ARCTIC_EXPEDITION
				)

		if thruster_burn > 0.08:
			_thrust_fx_accum = minf(_thrust_fx_accum + dt * 58.0 * thruster_burn, 2.0)
			while _thrust_fx_accum >= 1.0:
				_thrust_fx_accum -= 1.0
				_fx.emit_cold_gas_smoke(body_fx_pos, vel, body_fx_basis, false, _active_nozzle_l, _active_nozzle_r, active_model_idx == VehicleMeshBuilder.MODEL_ARCTIC_EXPEDITION)

		if boost_burn > 0.14:
			var b_rate: float = 28.0
			_boost_fx_accum = minf(_boost_fx_accum + dt * b_rate * boost_burn, 2.0)
			while _boost_fx_accum >= 1.0:
				_boost_fx_accum -= 1.0
				_fx.emit_rear_boost_spark(body_fx_pos, vel, body_fx_basis, skim_active or surge_timer > 0.0, _active_nozzle_l, _active_nozzle_r)

		_fx.step_fx(dt)


func _push_out_of_tall_obstacles() -> void:
	for o in world_ref.get_nearby_obstacles(pos_x, pos_y, pos_z):
		var dx_o: float = pos_x - o.x
		var dz_o: float = pos_z - o.z
		var min_r: float = o.radius + CHASSIS_RADIUS
		var d_sq: float = dx_o * dx_o + dz_o * dz_o
		if d_sq < min_r * min_r and pos_y < o.top_y - 0.75:
			var d_o: float = maxf(0.001, sqrt(d_sq))
			pos_x += (dx_o / d_o) * (min_r - d_o)
			pos_z += (dz_o / d_o) * (min_r - d_o)


func _sample_wheels_and_normal(dt: float, world: MountainWorld) -> void:
	var active_offs: Array[Vector3] = _get_active_wheel_offsets()
	var w_n: int = active_offs.size()
	var corner_pts: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	var valid_hits: int = 0
	var sum_wy: float = 0.0
	var max_wy: float = -INF
	var is_parked_still: bool = grounded and (spikes_deployed or terrain_normal.y > 0.935) and vel.length_squared() < 0.02 and absf(yaw_vel) < 0.04 and not is_thrusting
	if is_parked_still:
		return

	var dyn_vis_basis: Basis = _car_basis * Basis.from_euler(Vector3(visual_pitch_offset, 0.0, -visual_roll_offset))
	var up_rate: float = minf(1.0, 48.0 * dt)
	var down_rate: float = minf(1.0, 15.0 * dt)
	var ny_hint: float = maxf(0.35, terrain_normal.y)
	# Sample all 4 outer corner wheels EVERY frame (zero stale-frame lag on steep slopes!),
	# and interpolate the 2 middle-axle wheels on 6x6 directly from the live front & rear corners!
	var query_order: Array[int] = [0, 1, 4, 5, 2, 3]
	if w_n != 6:
		query_order = [0, 1, 2, 3]
	var live_wy: Array[float] = [-INF, -INF, -INF, -INF, -INF, -INF]
	for idx_step in query_order.size():
		var i: int = query_order[idx_step]
		if i >= w_n:
			continue
		var w_off: Vector3 = active_offs[i]
		var w_off_w: Vector3 = _car_basis * Vector3(w_off.x, 0.0, w_off.z)
		var w_off_dyn: Vector3 = dyn_vis_basis * Vector3(w_off.x, 0.0, w_off.z)
		var tilt_dy: float = w_off_dyn.y - w_off_w.y
		var wpx: float = pos_x + w_off_w.x
		var wpy: float = pos_y + w_off_w.y
		var wpz: float = pos_z + w_off_w.z
		corner_pts[i] = w_off_w
		var wy: float = -INF
		if w_n == 6 and (i == 2 or i == 3):
			var fl_idx: int = 0 if i == 2 else 1
			var rl_idx: int = 4 if i == 2 else 5
			if live_wy[fl_idx] > -INF and live_wy[rl_idx] > -INF:
				wy = (live_wy[fl_idx] + live_wy[rl_idx]) * 0.5
			else:
				wy = world.query_wheel_height_fast(wpx, wpy, wpz, ny_hint)
		else:
			wy = world.query_wheel_height_fast(wpx, wpy, wpz, ny_hint)
		live_wy[i] = wy
		_wheel_cached_wy[i] = wy
		if wy > -INF and absf(wy - wpy) < 1.55:
			corner_pts[i] = Vector3(w_off_w.x, wy - pos_y, w_off_w.z)
			valid_hits += 1
			sum_wy += wy
			max_wy = maxf(max_wy, wy)
			var raw_rel: float = (wy - (wpy + tilt_dy)) * maxf(0.72, terrain_normal.y)
			var raw_off: float = clampf(raw_rel, -0.52, 0.78)
			_wheel_y_targets[i] = raw_off
			var rate_w: float = up_rate if raw_off > wheel_y_offs[i] else down_rate
			wheel_y_offs[i] = lerpf(wheel_y_offs[i], raw_off, rate_w)
			_wheel_squish[i] = 0.0

			if grounded and not spikes_deployed and absf(wy - wpy) < 0.52 and _fx != null:
				if terrain_normal.y >= 0.25 and i < 6:
					_fx.stamp_track_for_wheel(i, world.to_render(wpx, wy, wpz), terrain_normal, _car_basis, speed_mps, world, surface_mat, _ground_albedo)
				elif i < 6:
					_fx.reset_wheel_track(i)
			elif not grounded and _fx != null and i < 6:
				_fx.reset_wheel_track(i)
		else:
			var droop_y: float = -0.45
			_wheel_y_targets[i] = droop_y
			wheel_y_offs[i] = lerpf(wheel_y_offs[i], droop_y, down_rate)
			_wheel_squish[i] = 0.0
			if not grounded and _fx != null and i < 6:
				_fx.reset_wheel_track(i)

	_valid_wheel_hits = valid_hits
	_has_wheel_plane_y = (valid_hits >= 2)
	if _has_wheel_plane_y:
		_wheel_plane_y = sum_wy / float(valid_hits)
		_wheel_max_y = max_wy
	else:
		_wheel_max_y = -INF

	var target_norm := Vector3.UP
	if grounded and valid_hits >= 2:
		var r_idx_l: int = 4 if w_n == 6 else 2
		var r_idx_r: int = 5 if w_n == 6 else 3
		var front_p: Vector3 = (corner_pts[0] + corner_pts[1]) * 0.5
		var rear_p: Vector3 = (corner_pts[r_idx_l] + corner_pts[r_idx_r]) * 0.5
		var left_p: Vector3 = ((corner_pts[0] + corner_pts[2] + corner_pts[4]) / 3.0) if w_n == 6 else ((corner_pts[0] + corner_pts[r_idx_l]) * 0.5)
		var right_p: Vector3 = ((corner_pts[1] + corner_pts[3] + corner_pts[5]) / 3.0) if w_n == 6 else ((corner_pts[1] + corner_pts[r_idx_r]) * 0.5)
		var n_est: Vector3 = (right_p - left_p).cross(front_p - rear_p)
		if n_est.y < 0.0:
			n_est = -n_est
		if n_est.length_squared() > 0.001:
			n_est = n_est.normalized()
			target_norm = (n_est * 0.72 + terrain_normal * 0.28).normalized()
			if target_norm.y < 0.05:
				target_norm = Vector3(target_norm.x, 0.05, target_norm.z).normalized()
	elif not grounded:
		if _hover_alt_agl < 1.8:
			var g_near: Dictionary = world.query_vehicle_ground_fast(pos_x, pos_y, pos_z, maxf(0.45, terrain_normal.y))
			if float(g_near["y"]) > -INF and float(g_near["ny"]) > 0.25:
				target_norm = Vector3(float(g_near["nx"]), float(g_near["ny"]), float(g_near["nz"])).normalized()
			else:
				target_norm = terrain_normal
		else:
			target_norm = Vector3(0.0, 1.0, 0.0)

	var align_speed: float = 7.5 if grounded else (2.2 if is_thrusting else 1.4)
	terrain_normal = terrain_normal.lerp(target_norm, minf(1.0, align_speed * dt)).normalized()


func _update_visual_transform(_dt: float, time_sec: float) -> void:
	var r_pos: Vector3 = get_render_pos()
	position = r_pos
	update_door_anim(_dt)
	var fwd_h := Vector3(-sin(car_yaw), 0.0, -cos(car_yaw))
	var up_n := terrain_normal
	var right_v := fwd_h.cross(up_n)
	if right_v.length_squared() < 1e-6:
		right_v = Vector3(cos(car_yaw), 0.0, -sin(car_yaw))
	else:
		right_v = right_v.normalized()
	var fwd_v := up_n.cross(right_v).normalized()
	_car_basis = Basis(right_v, up_n, -fwd_v)

	var dyn_basis := _car_basis * Basis.from_euler(Vector3(visual_pitch_offset, 0.0, -visual_roll_offset))
	basis = dyn_basis

	if _body_root != null:
		_body_root.position.x = _engine_jitter.x
		_body_root.position.y = susp_off + _engine_jitter.y

	# Retracted spike tip sits at y = +0.58m; deployed plunges to y = -0.14m into terrain
	var sp_y: float = lerpf(1.02, 0.30 - susp_off, spike_anim)
	var sp_shake: float = sin(time_sec * 65.0) * 0.008 * spike_charge if spike_charge > 0.01 else 0.0
	for si in _spike_meshes.size():
		if si < SPIKE_OFFSETS.size():
			_spike_meshes[si].position = Vector3(SPIKE_OFFSETS[si].x + sp_shake, sp_y, SPIKE_OFFSETS[si].z)

	# Coaxial vertical telescoping hydraulic ice-spade anchors (ZERO rotation -> ZERO container clipping!)
	for oi in _outrigger_pivots.size():
		var is_rear: bool = oi >= 2
		_outrigger_pivots[oi].rotation.z = 0.0
		if oi < _outrigger_rams.size():
			_outrigger_rams[oi].position.y = 0.0
			var sc_ret: float = 0.56 if is_rear else 0.38
			var sc_dep: float = (2.08 if is_rear else 1.38) + susp_off
			_outrigger_rams[oi].scale.y = lerpf(sc_ret, sc_dep, spike_anim)

	# Keep grass excluded strictly under/inside rover footprint
	if deployed and visible:
		RenderingServer.global_shader_parameter_set("g_rover_pos", r_pos)
		RenderingServer.global_shader_parameter_set("g_rover_right", dyn_basis.x)
		RenderingServer.global_shader_parameter_set("g_rover_fwd", -dyn_basis.z)
	else:
		RenderingServer.global_shader_parameter_set("g_rover_pos", Vector3(0.0, -9999.0, 0.0))

	var w_count: int = _wheel_pivots.size()
	for i in w_count:
		var y_off_w: float = wheel_y_offs[i] if i < wheel_y_offs.size() else 0.0
		var base_wy: float = _wheel_base_ys[i] if i < _wheel_base_ys.size() else _active_wheel_radius
		_wheel_pivots[i].scale = Vector3.ONE
		_wheel_pivots[i].position.y = base_wy + y_off_w
		_wheel_pivots[i].rotation.y = steer_angle if i < 2 else 0.0
		if i < _wheel_spins.size():
			_wheel_spins[i].rotation.x = wheel_spin

	if _steering_wheel_pivot != null:
		var hi_sw_buzz: float = sin(time_sec * 52.0) * clampf((max_speed_ratio - 0.78) / 0.24, 0.0, 1.0) * 0.018 if (occupied and grounded) else 0.0
		var sw_rumble: float = (sin(time_sec * 27.0) * (0.005 + engine_load * 0.009) + hi_sw_buzz) if occupied else 0.0
		_steering_wheel_pivot.rotation.y = steer_angle * 2.6 + _steer_kick + sw_rumble

	update_ambient_fx(_dt, time_sec)


func update_ambient_fx(dt: float, time_sec: float) -> void:
	if absf(_last_fx_time - time_sec) < 0.0001:
		return
	_last_fx_time = time_sec

	# Interior dome lights: disable dynamic SpotLight3D shading when driving outside in 3rd-person with closed doors
	var show_interior_lights: bool = (not occupied) or cockpit_view or door_open_anim > 0.02 or rear_door_open_anim > 0.02
	if _cabin_light != null:
		_cabin_light.visible = show_interior_lights
		if show_interior_lights:
			_cabin_light.light_energy = 1.35 * _crank_voltage_mult
	if _cabin_bulb_mat != null:
		_cabin_bulb_mat.emission_energy_multiplier = 2.6 * _crank_voltage_mult

	# Rear storage room dome light: subtle, occasionally rapidly-stuttering warm amber bulb
	if _storage_light != null or _storage_bulb_mat != null:
		if _storage_light != null:
			_storage_light.visible = show_interior_lights
		if show_interior_lights:
			_flicker_timer -= dt
			if _flicker_timer <= 0.0:
				_flicker_timer = _rng.randf_range(2.5, 6.5)
				_flicker_burst_timer = _rng.randf_range(0.08, 0.22)
			var target_fl: float = 0.92 + 0.03 * sin(time_sec * 6.3) * sin(time_sec * 2.1)
			if _flicker_burst_timer > 0.0:
				_flicker_burst_timer = maxf(0.0, _flicker_burst_timer - dt)
				var wave: float = sin(time_sec * 68.0) * cos(time_sec * 41.0)
				if wave > 0.15:
					target_fl = _rng.randf_range(0.42, 0.62)
				elif wave < -0.25:
					target_fl = _rng.randf_range(0.58, 0.76)
			_flicker_cur = clampf(target_fl, 0.38, 1.00)
			if _storage_light != null:
				_storage_light.light_energy = 1.25 * _flicker_cur
			if _storage_bulb_mat != null:
				_storage_bulb_mat.emission_energy_multiplier = 2.6 * _flicker_cur

	if _brake_mat != null:
		_brake_mat.albedo_color = Color(0.95, 0.22, 0.14) if (braking_or_reverse or spikes_deployed) else Color(0.42, 0.10, 0.08)

	if _beacon_mat != null:
		var pulse: float = 0.55 + 0.45 * sin(time_sec * 5.5)
		_beacon_mat.albedo_color = Color(0.85 * pulse + 0.15, 0.48 * pulse + 0.10, 0.12)

	var show_boost: bool = boost_burn > 0.04
	if _boost_flame_l != null:
		_boost_flame_l.visible = show_boost
		_boost_flame_r.visible = show_boost
		var use_shader_plume: bool = (_boost_flame_mat is ShaderMaterial)
		var has_core: bool = (_boost_core_l != null and _boost_core_r != null)
		if has_core:
			_boost_core_l.visible = show_boost
			_boost_core_r.visible = show_boost
		if show_boost:
			# Clean, bold, environment-lit translucent low-poly booster plume
			var style_len_m: float = 1.04
			var style_rad_m: float = 1.00
			var style_col := Color(0.98, 0.54, 0.12, 1.0)
			# Subtle independent breathing between left & right nozzles
			var bflick_l: float = 0.94 + 0.06 * sin(time_sec * 31.4) + 0.04 * cos(time_sec * 50.8)
			var bflick_r: float = 0.94 + 0.06 * sin(time_sec * 27.9 + 1.9) + 0.04 * cos(time_sec * 47.3 + 0.7)
			var bwid_l: float = 0.97 + 0.04 * sin(time_sec * 23.1 + 0.4)
			var bwid_r: float = 0.97 + 0.04 * cos(time_sec * 21.7 + 2.3)
			var overdrive: float = 1.14 if (skim_active or surge_timer > 0.0) else 1.0
			var blen_base: float = (0.56 + boost_burn * 0.72) * overdrive * style_len_m
			var blen: float = blen_base * bflick_l
			if use_shader_plume or has_core:
				var bw_base: float = (0.88 + boost_burn * 0.20) * (1.05 if overdrive > 1.0 else 1.0) * style_rad_m
				var bh_base: float = (0.88 + boost_burn * 0.20) * (1.05 if overdrive > 1.0 else 1.0) * style_rad_m
				_boost_flame_l.scale = Vector3(bw_base * bwid_l, bh_base * (1.96 - bwid_l), blen_base * bflick_l)
				_boost_flame_r.scale = Vector3(bw_base * bwid_r, bh_base * (1.96 - bwid_r), blen_base * bflick_r)
				_boost_flame_l.position = _active_nozzle_l
				_boost_flame_r.position = _active_nozzle_r
				if has_core:
					_boost_core_l.scale = Vector3(bw_base * 0.88, bh_base * 0.88, blen_base * bflick_l * 0.92)
					_boost_core_r.scale = Vector3(bw_base * 0.88, bh_base * 0.88, blen_base * bflick_r * 0.92)
					_boost_core_l.position = _active_nozzle_l
					_boost_core_r.position = _active_nozzle_r
				var env_c: Color = _ground_albedo.lerp(Color(0.32, 0.44, 0.72), _env_night_factor * 0.65)
				var env_v := Vector3(env_c.r, env_c.g, env_c.b)
				if _boost_flame_mat is ShaderMaterial:
					var sh_o := _boost_flame_mat as ShaderMaterial
					sh_o.set_shader_parameter("u_intensity", clampf(boost_burn * 1.05, 0.0, 1.15))
					sh_o.set_shader_parameter("u_overdrive", 1.0 if (skim_active or surge_timer > 0.0) else 0.0)
					sh_o.set_shader_parameter("u_env_tint", env_v)
					sh_o.set_shader_parameter("u_night_mix", _env_night_factor)
				if _boost_core_mat is ShaderMaterial:
					var sh_c := _boost_core_mat as ShaderMaterial
					sh_c.set_shader_parameter("u_intensity", clampf(boost_burn * 1.10, 0.0, 1.20))
					sh_c.set_shader_parameter("u_overdrive", 1.0 if (skim_active or surge_timer > 0.0) else 0.0)
					sh_c.set_shader_parameter("u_env_tint", env_v)
					sh_c.set_shader_parameter("u_night_mix", _env_night_factor)
				elif _boost_core_mat is StandardMaterial3D:
					(_boost_core_mat as StandardMaterial3D).albedo_color = style_col
			else:
				var brad: float = (0.68 + boost_burn * 0.24) * (1.08 if overdrive > 1.0 else 1.0) * style_rad_m
				_boost_flame_l.scale = Vector3(brad, blen, brad)
				_boost_flame_r.scale = Vector3(brad, blen, brad)
				_boost_flame_l.position = _active_nozzle_l + Vector3(0.0, 0.0, blen * 0.42)
				_boost_flame_r.position = _active_nozzle_r + Vector3(0.0, 0.0, blen * 0.42)
			if _boost_flame_mat is StandardMaterial3D:
				(_boost_flame_mat as StandardMaterial3D).albedo_color = style_col


func _is_cam_point_blocked(pt: Vector3, world: MountainWorld) -> bool:
	if world.voxel_gen != null and world.voxel_gen.eval_sdf(pt.x + world.origin_x, pt.y + world.origin_y, pt.z + world.origin_z) < 0.58:
		return true
	return false


func get_camera_pose(
	cam_yaw: float,
	cam_pitch: float,
	world: MountainWorld,
	p_cam_roll: float,
	p_pitch_punch: float,
	dt: float = 0.016
) -> Dictionary:
	var r_pos: Vector3 = world.to_render(pos_x, pos_y, pos_z) if world != null else get_render_pos()
	var fwd_h := Vector3(-sin(car_yaw), 0.0, -cos(car_yaw))
	var slope_fwd: Vector3 = (fwd_h - terrain_normal * fwd_h.dot(terrain_normal)).normalized()
	if slope_fwd.length_squared() < 0.01:
		slope_fwd = fwd_h

	if cockpit_view:
		var dyn_b := _car_basis * Basis.from_euler(Vector3(visual_pitch_offset, 0.0, -visual_roll_offset))
		# Cockpit G-force & head inertia: lags back into seat on accel, leans forward on brake, sways into corners, compresses on landings
		var g_tgt := Vector3(
			clampf(-_smooth_turn_g * 0.055, -0.065, 0.065),
			clampf(_cam_jolt_y * 0.55 - absf(_smooth_accel_g) * 0.008, -0.060, 0.045),
			clampf(_smooth_accel_g * 0.068 + (0.022 if boost_active else 0.0), -0.075, 0.080)
		)
		var g_force: Vector3 = (g_tgt - _cockpit_g_offset) * 24.0 - _cockpit_g_vel * 7.8
		_cockpit_g_vel += g_force * dt
		_cockpit_g_offset += _cockpit_g_vel * dt
		_cockpit_g_offset = Vector3(
			clampf(_cockpit_g_offset.x, -0.070, 0.070),
			clampf(_cockpit_g_offset.y, -0.065, 0.050),
			clampf(_cockpit_g_offset.z, -0.082, 0.085)
		)
		_cockpit_g_pitch = lerpf(_cockpit_g_pitch, clampf(_smooth_accel_g * 0.026 + _cam_jolt_pitch, -0.055, 0.055), minf(1.0, 9.0 * dt))
		_cockpit_g_roll = lerpf(_cockpit_g_roll, clampf(-_smooth_turn_g * 0.030 + _cam_jolt_roll, -0.055, 0.055), minf(1.0, 9.0 * dt))

		# Match _body_root suspension & 88% of engine rumble so dashboard/cabin stay rock-solid while you feel the diesel thrum
		var eye_local := _cockpit_eye_local + Vector3(_engine_jitter.x * 0.88, susp_off + _engine_jitter.y * 0.88, 0.0) + _cockpit_g_offset
		var eye_pos: Vector3 = r_pos + dyn_b * eye_local
		var yaw_off: float = clampf(wrapf(cam_yaw - car_yaw, -PI, PI), -deg_to_rad(115.0), deg_to_rad(115.0))
		var slope_pitch: float = atan2(slope_fwd.y, maxf(0.05, sqrt(slope_fwd.x * slope_fwd.x + slope_fwd.z * slope_fwd.z))) * 0.88
		var cp_pitch: float = clampf(cam_pitch + slope_pitch + _cockpit_g_pitch, -deg_to_rad(38.0), deg_to_rad(52.0))
		var up_n: Vector3 = _car_basis.y
		var right_v: Vector3 = _car_basis.x
		var car_terrain_roll: float = atan2(right_v.y, maxf(0.15, up_n.y))
		var target_cp_roll: float = clampf(car_terrain_roll * 0.88 - visual_roll_offset * 0.72 + _cockpit_g_roll, -0.60, 0.60)
		_cockpit_smooth_roll = lerpf(_cockpit_smooth_roll, target_cp_roll, minf(1.0, 9.5 * dt))
		return {
			"pos": eye_pos,
			"rot": Vector3(cp_pitch + p_pitch_punch * 0.08, wrapf(car_yaw + yaw_off, -PI, PI), _cockpit_smooth_roll),
			"fov_delta": 10.0 + clampf(speed_mps * 0.10, 0.0, 3.0) + (2.4 if boost_active else 0.0),
		}

	var desired_dist: float = cam_zoom_dist + clampf(speed_mps / MAX_BOOST_SPEED, 0.0, 1.0) * 0.85 + (0.35 if is_thrusting else 0.0)
	if not _cam_init:
		_cam_smooth_pos = r_pos
		_cam_smooth_slope_y = 0.0
		_cam_smooth_look_dir = fwd_h
		_cam_smooth_dist = desired_dist
		_cam_smooth_ground_lift = 0.0
		_cam_init = true

	var target_slope_y: float = clampf(slope_fwd.y * 0.45, -0.22, 0.42) if grounded else 0.0
	_cam_smooth_slope_y = lerpf(_cam_smooth_slope_y, target_slope_y, minf(1.0, 4.5 * dt))

	var target_look_dir: Vector3 = (slope_fwd * 0.70 + fwd_h * 0.30).normalized()
	_cam_smooth_look_dir = _cam_smooth_look_dir.lerp(target_look_dir, minf(1.0, 5.0 * dt)).normalized()

	var pos_k_h: float = minf(1.0, 20.0 * dt)
	var pos_k_v: float = minf(1.0, 11.0 * dt)
	_cam_smooth_pos.x = lerpf(_cam_smooth_pos.x, r_pos.x, pos_k_h)
	_cam_smooth_pos.z = lerpf(_cam_smooth_pos.z, r_pos.z, pos_k_h)
	_cam_smooth_pos.y = lerpf(_cam_smooth_pos.y, r_pos.y, pos_k_v)
	var lag_vec := _cam_smooth_pos - r_pos
	var lag_h_len: float = sqrt(lag_vec.x * lag_vec.x + lag_vec.z * lag_vec.z)
	if lag_h_len > 1.45:
		var s_h: float = 1.45 / lag_h_len
		_cam_smooth_pos.x = r_pos.x + lag_vec.x * s_h
		_cam_smooth_pos.z = r_pos.z + lag_vec.z * s_h
	if absf(lag_vec.y) > 1.35:
		_cam_smooth_pos.y = r_pos.y + signf(lag_vec.y) * 1.35

	var swing_yaw: float = cam_yaw - clampf(yaw_vel * 0.020, -0.055, 0.055)
	var pivot := _cam_smooth_pos + Vector3(0.0, 1.85, 0.0)
	var base_pitch: float = clampf(-cam_pitch + 0.14 - _cam_smooth_slope_y * 0.40, -0.45, 1.10)
	var base_cos: float = cos(base_pitch)
	var probe_dir := Vector3(sin(swing_yaw) * base_cos, sin(base_pitch), cos(swing_yaw) * base_cos)
	var probe_pos := pivot + probe_dir * desired_dist

	var want_lift: float = 0.0
	var s_probe: float = 4.0
	if world != null and world.voxel_gen != null:
		s_probe = world.voxel_gen.eval_sdf(probe_pos.x + world.origin_x, probe_pos.y + world.origin_y, probe_pos.z + world.origin_z)
		if s_probe < 1.35:
			var clear_need: float = clampf(1.35 - s_probe, 0.0, 3.8)
			var h_d: float = maxf(1.5, sqrt(pow(probe_pos.x - pivot.x, 2.0) + pow(probe_pos.z - pivot.z, 2.0)))
			want_lift = clampf(atan2(clear_need, h_d), 0.0, 0.62)
	_cam_smooth_ground_lift = lerpf(_cam_smooth_ground_lift, want_lift, minf(1.0, (9.0 if want_lift > _cam_smooth_ground_lift else 4.5) * dt))

	var look_pitch: float = clampf(base_pitch + _cam_smooth_ground_lift, -0.45, 1.18)
	var cos_p: float = cos(look_pitch)
	var back_dir := Vector3(sin(swing_yaw) * cos_p, sin(look_pitch), cos(swing_yaw) * cos_p).normalized()

	var clear_dist: float = desired_dist
	if world != null and world.voxel_gen != null:
		# Fast 2-point clearance check (endpoint + midpoint): skips full camera marching completely in open air!
		var end_pt := pivot + back_dir * desired_dist
		var mid_pt := pivot + back_dir * (desired_dist * 0.52)
		var s_end: float = world.voxel_gen.eval_sdf(end_pt.x + world.origin_x, end_pt.y + world.origin_y, end_pt.z + world.origin_z)
		var s_mid_c: float = world.voxel_gen.eval_sdf(mid_pt.x + world.origin_x, mid_pt.y + world.origin_y, mid_pt.z + world.origin_z)
		if s_end < 0.72 or s_mid_c < 0.72:
			var march_steps: int = 4
			var prev_d: float = 0.0
			for mi in range(1, march_steps + 1):
				var d_test: float = desired_dist * (float(mi) / float(march_steps))
				if _is_cam_point_blocked(pivot + back_dir * d_test, world):
					var lo: float = prev_d
					var hi: float = d_test
					for _bi in 3:
						var mid: float = (lo + hi) * 0.5
						if _is_cam_point_blocked(pivot + back_dir * mid, world):
							hi = mid
						else:
							lo = mid
					clear_dist = maxf(4.20, lo)
					break
				prev_d = d_test

	var dist_k: float = minf(1.0, (24.0 if clear_dist < _cam_smooth_dist else 6.5) * dt)
	_cam_smooth_dist = clampf(lerpf(_cam_smooth_dist, clear_dist, dist_k), 4.20, desired_dist)
	var cam_pos := pivot + back_dir * _cam_smooth_dist + Vector3(0.0, _cam_jolt_y * 0.70, 0.0)

	var align_lead: float = clampf((-back_dir).dot(_cam_smooth_look_dir), 0.0, 1.0)
	var target_look := _cam_smooth_pos + _cam_smooth_look_dir * (1.75 * align_lead) + Vector3(0.0, 1.38, 0.0)
	var look_vec := target_look - cam_pos
	var horiz_len: float = maxf(0.05, sqrt(look_vec.x * look_vec.x + look_vec.z * look_vec.z))
	var actual_pitch: float = atan2(look_vec.y, horiz_len)
	var actual_yaw: float = atan2(-look_vec.x, -look_vec.z)
	var chase_roll: float = clampf(-yaw_vel * 0.008 + visual_roll_offset * 0.08 + _cam_jolt_roll * 0.55, -0.032, 0.032)

	return {
		"pos": cam_pos,
		"rot": Vector3(actual_pitch + p_pitch_punch * 0.10 + _cam_jolt_pitch * 0.65, actual_yaw, chase_roll + p_cam_roll * 0.08),
		"fov_delta": clampf(speed_mps * 0.14, 0.0, 4.5) + (2.5 if boost_active else 0.0) + (1.5 if is_thrusting else 0.0),
	}
