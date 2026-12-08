class_name RoverVehicle
extends Node3D

const WHEEL_RADIUS: float = 0.78
const WHEEL_WIDTH: float = 0.62
const CHASSIS_RADIUS: float = 1.12
const CAR_MAX_WALK_NY: float = 0.04
const GRAVITY: float = 22.0

const MAX_DRIVE_SPEED: float = 16.5
const MAX_BOOST_SPEED: float = 24.5
const MAX_SKIM_SPEED: float = 33.0
const MAX_REV_SPEED: float = 9.5
const ABSOLUTE_MAX_SPEED: float = 35.0

const WHEEL_OFFSETS: Array[Vector3] = [
	Vector3(-1.30, 0.0, -1.90), # 0: Front-Left (steers)
	Vector3(1.30, 0.0, -1.90),  # 1: Front-Right (steers)
	Vector3(-1.30, 0.0, 1.90),  # 2: Rear-Left
	Vector3(1.30, 0.0, 1.90),   # 3: Rear-Right
]

const SPIKE_OFFSETS: Array[Vector3] = [
	Vector3(-1.02, 0.0, -0.64), # 0: Front-Mid Left (armored central bay)
	Vector3(1.02, 0.0, -0.64),  # 1: Front-Mid Right
	Vector3(-1.02, 0.0, 0.64),  # 2: Rear-Mid Left
	Vector3(1.02, 0.0, 0.64),   # 3: Rear-Mid Right
]

const THRUSTER_NOZZLE_L: Vector3 = Vector3(-0.52, 1.30, 2.94)
const THRUSTER_NOZZLE_R: Vector3 = Vector3(0.52, 1.30, 2.94)

var world_ref: MountainWorld
var deployed: bool = false
var occupied: bool = false

var pos: Vector3 = Vector3.ZERO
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
var wheel_y_offs: Array[float] = [0.0, 0.0, 0.0, 0.0]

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
var air_time: float = 0.0
var _jump_lock_timer: float = 0.0
var _hover_alt_agl: float = 0.0
var _roost_accum: float = 0.0
var _thrust_fx_accum: float = 0.0
var _boost_fx_accum: float = 0.0
var _engine_jitter: Vector2 = Vector2.ZERO
var _cam_smooth_pos: Vector3 = Vector3.ZERO
var _cam_smooth_slope_y: float = 0.0
var _cam_smooth_look_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _cam_smooth_dist: float = 7.80
var _cam_smooth_ground_lift: float = 0.0
var _cam_init: bool = false

var _car_basis: Basis = Basis.IDENTITY
var _body_root: Node3D
var _wheel_pivots: Array[Node3D] = []
var _wheel_spins: Array[Node3D] = []
var _spike_meshes: Array[MeshInstance3D] = []
var _boost_flame_l: MeshInstance3D
var _boost_flame_r: MeshInstance3D
var _boost_flame_mat: StandardMaterial3D
var _beacon_mat: StandardMaterial3D
var _brake_mat: StandardMaterial3D
var _hl_lens_mat: StandardMaterial3D
var _headlight_l: SpotLight3D
var _headlight_r: SpotLight3D
var _roof_spot: SpotLight3D

var _wheel_frame_parity: int = 0
var _last_wheel_pts: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _last_wheel_valid: Array[bool] = [false, false, false, false]
var _fx: VehicleFX
var _rng := RandomNumberGenerator.new()


func setup(p_world: MountainWorld) -> void:
	world_ref = p_world
	_rng.randomize()
	visible = false

	var mesh_refs: Dictionary = VehicleMeshBuilder.build_kodiak_chassis(
		self, p_world, WHEEL_OFFSETS, SPIKE_OFFSETS, WHEEL_RADIUS, WHEEL_WIDTH, THRUSTER_NOZZLE_L, THRUSTER_NOZZLE_R
	)
	_body_root = mesh_refs["body_root"]
	_wheel_pivots.assign(mesh_refs["wheel_pivots"])
	_wheel_spins.assign(mesh_refs["wheel_spins"])
	_spike_meshes.assign(mesh_refs["spike_meshes"])
	_boost_flame_l = mesh_refs["boost_flame_l"]
	_boost_flame_r = mesh_refs["boost_flame_r"]
	_boost_flame_mat = mesh_refs["boost_flame_mat"]
	_beacon_mat = mesh_refs["beacon_mat"]
	_brake_mat = mesh_refs["brake_mat"]
	_hl_lens_mat = mesh_refs["hl_lens_mat"]
	_headlight_l = mesh_refs["headlight_l"]
	_headlight_r = mesh_refs["headlight_r"]
	_roof_spot = mesh_refs["roof_spot"]

	_fx = VehicleFX.new()
	_fx.name = "VehicleFX"
	add_child(_fx)
	_fx.setup()


func spawn_at_player(px: float, py: float, pz: float, target_yaw: float) -> void:
	deployed = true
	visible = true
	car_yaw = target_yaw
	yaw_vel = 0.0
	steer_angle = 0.0
	vel = Vector3.ZERO
	susp_off = 0.0
	susp_vel = 0.0
	visual_pitch_offset = 0.0
	visual_pitch_vel = 0.0
	visual_roll_offset = 0.0
	visual_roll_vel = 0.0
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
	pos = Vector3(px, spawn_y, safe_z)

	var res: Dictionary = world_ref.resolve_vehicle_walls(pos.x, pos.y, pos.z, 0.0, 0.0, CHASSIS_RADIUS, CAR_MAX_WALK_NY)
	pos.x = float(res["px"])
	pos.y = float(res["py"])
	pos.z = float(res["pz"])
	_push_out_of_tall_obstacles()

	var g2: Dictionary = world_ref.query_vehicle_ground_at(pos.x, pos.y + 1.4, pos.z, 2.2)
	if float(g2["y"]) > -INF:
		pos.y = float(g2["y"])
		terrain_normal = Vector3(float(g2["nx"]), float(g2["ny"]), float(g2["nz"])).normalized()
	else:
		terrain_normal = Vector3.UP
	grounded = true
	_update_visual_transform(0.016, 0.0)


func warp_to(wx: float, wy: float, wz: float, target_yaw: float) -> void:
	if not deployed:
		return
	car_yaw = target_yaw
	yaw_vel = 0.0
	vel = Vector3.ZERO
	susp_off = 0.0
	susp_vel = 0.0
	visual_pitch_offset = 0.0
	visual_pitch_vel = 0.0
	visual_roll_offset = 0.0
	visual_roll_vel = 0.0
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
	pos = Vector3(wx, wy, wz)
	var res: Dictionary = world_ref.resolve_vehicle_walls(pos.x, pos.y, pos.z, 0.0, 0.0, CHASSIS_RADIUS, CAR_MAX_WALK_NY)
	pos.x = float(res["px"])
	pos.y = float(res["py"])
	pos.z = float(res["pz"])
	var g2: Dictionary = world_ref.query_vehicle_ground_at(pos.x, pos.y + 1.4, pos.z, 2.2)
	if float(g2["y"]) > -INF:
		pos.y = float(g2["y"])
		terrain_normal = Vector3(float(g2["nx"]), float(g2["ny"]), float(g2["nz"])).normalized()
	grounded = true
	_update_visual_transform(0.016, 0.0)


func start_ignition(audio: AscentAudio) -> void:
	ignition_timer = 1.56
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
			_spike_release_timer = 0.30
			susp_vel += 2.6
			visual_pitch_vel += 0.48
			if _fx != null:
				_fx.emit_spike_release_steam(pos, _car_basis, SPIKE_OFFSETS)
			audio.play_car_spikes(false)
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
			var g_snap: Dictionary = world_ref.query_vehicle_ground_at(pos.x, pos.y + 1.6, pos.z, 2.6)
			var gy_snap: float = float(g_snap["y"])
			if gy_snap > -INF and pos.y <= gy_snap + 0.75:
				pos.y = gy_snap
				grounded = true
				air_time = 0.0
			susp_vel -= 2.8
			audio.play_car_spikes(true)
			if gy_snap > -INF and pos.y <= gy_snap + 0.45 and _fx != null:
				_fx.emit_spike_impact(pos, _car_basis, surface_mat, SPIKE_OFFSETS)
			return "deployed"
		else:
			var want_stage: int = 3 if spike_charge >= 0.66 else (2 if spike_charge >= 0.34 else 1)
			if want_stage > _spike_stage:
				_spike_stage = want_stage
				audio.play_spike_clank(_spike_stage)
				susp_vel -= 0.95 + float(_spike_stage) * 0.22
				visual_roll_vel += _rng.randf_range(-0.20, 0.20)
	else:
		spike_charge = move_toward(spike_charge, 0.0, dt * 4.5)
		_spike_stage = 0
	return ""


func find_safe_exit_position() -> Vector3:
	var right_v := Vector3(cos(car_yaw), 0.0, -sin(car_yaw))
	var fwd_v := Vector3(-sin(car_yaw), 0.0, -cos(car_yaw))
	var candidates: Array[Vector3] = [
		pos + right_v * 2.25,
		pos - right_v * 2.25,
		pos - fwd_v * 2.55,
		pos + fwd_v * 2.55,
		pos + Vector3(0.0, 0.25, 2.3),
	]
	for cand in candidates:
		var wz: float = world_ref.get_mountain_z_at(cand.x, pos.y + 0.8)
		var cz: float = maxf(cand.z, wz + 0.60)
		var gh: Dictionary = world_ref.query_ground_at(cand.x, pos.y + 2.4, cz)
		var gy: float = float(gh["y"])
		if gy > -INF and absf(gy - pos.y) < 3.0:
			return Vector3(cand.x, gy + 0.06, cz)
	var safe_z: float = maxf(pos.z + 1.8, world_ref.get_mountain_z_at(pos.x, pos.y + 1.0) + 0.75)
	return Vector3(pos.x, pos.y + 0.35, safe_z)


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
	surface_mat = world.get_surface_material_at(pos.x, pos.y)
	if grounded and world.get_water_depth_at(pos.x, pos.y, pos.z) > 0.06:
		surface_mat = "water"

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
		_headlight_l.light_energy = hl_energy
	if _headlight_r != null:
		_headlight_r.light_energy = hl_energy
	if _roof_spot != null:
		_roof_spot.light_energy = hl_energy * 0.90
	if _hl_lens_mat != null:
		_hl_lens_mat.albedo_color = Color(0.24, 0.25, 0.27).lerp(Color(1.0, 0.96, 0.88), clampf(hl_mult, 0.0, 1.0))

	# 2. Startup Engine Ignition Lock & Realistic Shudder (1.56s crank + catch before driving)
	var eff_fwd: float = fwd_in
	var eff_steer: float = steer_in
	var eff_boost: bool = boost_in
	var eff_thrust_pressed: bool = thrust_pressed
	var eff_thrust_held: bool = thrust_held
	_engine_jitter = Vector2.ZERO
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
			var elapsed_i: float = clampf(1.56 - ignition_timer, 0.0, 0.91)
			var pulse_env: float = 0.25 + 0.75 * pow(maxf(0.0, sin((elapsed_i / 0.91) * TAU * 4.0)), 1.3)
			_engine_jitter = Vector2(sin(time_sec * 115.0) * 0.0045 * pulse_env, cos(time_sec * 145.0) * 0.0038 * pulse_env)
			var crank_roll_tgt: float = 0.007 * pulse_env + sin(time_sec * 38.0) * 0.0025 * pulse_env
			visual_roll_offset = lerpf(visual_roll_offset, crank_roll_tgt, minf(1.0, 20.0 * dt))
		elif prev_ign >= 0.65:
			visual_roll_vel += 0.16
			susp_vel -= 0.38
		else:
			var flare_fade: float = clampf(ignition_timer / 0.65, 0.0, 1.0)
			_engine_jitter = Vector2(sin(time_sec * 130.0) * 0.0025 * flare_fade, cos(time_sec * 165.0) * 0.0022 * flare_fade)

	# 3. Slope-Aware Cold-Gas Float & Rear Support Thrusters (Space)
	_jump_lock_timer = maxf(0.0, _jump_lock_timer - dt)
	surge_timer = maxf(0.0, surge_timer - dt)
	var probe_gy: float = pos.y if grounded else -INF
	var probe_n: Vector3 = terrain_normal if grounded else Vector3.UP
	if eff_thrust_pressed or not grounded:
		var cg_probe: Dictionary = world.query_vehicle_ground_at(pos.x, pos.y + 1.6, pos.z, 2.5)
		probe_gy = float(cg_probe["y"])
		probe_n = Vector3(float(cg_probe["nx"]), float(cg_probe["ny"]), float(cg_probe["nz"])).normalized()
	_hover_alt_agl = clampf(pos.y - probe_gy, 0.0, 12.0) if probe_gy > -INF else 12.0

	var slope_rise_vy: float = 0.0
	if probe_gy > -INF and _hover_alt_agl < 4.5 and probe_n.y > 0.15:
		slope_rise_vy = clampf(-(vel.x * probe_n.x + vel.z * probe_n.z) / maxf(0.30, probe_n.y), -4.0, 14.0)

	var used_burst: bool = false
	is_thrusting = false
	if eff_thrust_pressed and (dev_active or thruster_charge >= 0.05):
		if spikes_deployed:
			spikes_deployed = false
			_spike_release_timer = 0.25
			if _fx != null:
				_fx.emit_spike_release_steam(pos, _car_basis, SPIKE_OFFSETS)
			audio.play_car_spikes(false)
		if not dev_active:
			thruster_charge = maxf(0.0, thruster_charge - 0.04)
		thruster_recharge_delay = 0.25
		_jump_lock_timer = 0.12
		used_burst = true
		is_thrusting = true
		grounded = false
		pos.y += 0.08
		vel.y = maxf(vel.y + 2.8, slope_rise_vy + 3.4)
		susp_vel += 0.65
		visual_pitch_offset = lerpf(visual_pitch_offset, 0.032, 0.45)
		audio.play_car_thruster_burst()
		if _fx != null:
			_fx.emit_cold_gas_smoke(pos, vel, _car_basis, true)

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

	# 4. Adaptive Sub-stepped Crawler Physics (1 step at 40+ FPS, 2 substeps only on low-FPS frames)
	var substeps: int = 1 if dt <= 0.025 else 2
	var hdt: float = dt / float(substeps)
	var cached_obs: Array[AscentWorldFeatures.ObstacleData] = world.get_nearby_obstacles(pos.x, pos.y)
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

		var max_steer_rad: float = lerpf(0.48, 0.24, clampf(spd_h / 24.0, 0.0, 1.0))
		steer_angle = lerpf(steer_angle, -eff_steer * max_steer_rad, minf(1.0, 10.5 * hdt))

		var dir_sign: float = 1.0 if (v_fwd_pre >= -0.8 or eff_fwd > 0.05) else -1.0
		if grounded:
			if spikes_deployed or ignition_timer > 0.0:
				yaw_vel = 0.0
			else:
				var move_auth: float = clampf(spd_3d / 1.4, 0.36 if absf(eff_fwd) > 0.05 else 0.15, 1.0)
				var base_steer_rate: float = lerpf(2.35, 1.40, clampf(spd_3d / MAX_SKIM_SPEED, 0.0, 1.0))
				var target_yaw_vel: float = (-eff_steer) * base_steer_rate * move_auth * dir_sign
				if absf(eff_steer) > 0.05:
					var counter_steer: bool = signf(target_yaw_vel) != signf(yaw_vel) and absf(yaw_vel) > 0.20
					var ramp_rate: float = 12.0 if counter_steer else 9.0
					yaw_vel = lerpf(yaw_vel, target_yaw_vel, minf(1.0, ramp_rate * hdt))
				else:
					var release_decay: float = lerpf(10.0, 6.8, clampf(spd_3d / 20.0, 0.0, 1.0))
					yaw_vel = lerpf(yaw_vel, 0.0, minf(1.0, release_decay * hdt))
			car_yaw += yaw_vel * hdt
		else:
			if spikes_deployed or ignition_timer > 0.0:
				yaw_vel = 0.0
			else:
				var air_target_yaw: float = (-eff_steer) * (1.85 if is_thrusting else 1.05)
				yaw_vel = lerpf(yaw_vel, air_target_yaw, minf(1.0, (7.0 if absf(eff_steer) > 0.05 else 4.5) * hdt))
				car_yaw += yaw_vel * hdt
				var air_fwd_thrust: float = 9.5 if skim_active else (5.8 if is_thrusting else 3.4)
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
		var active_cap: float = MAX_DRIVE_SPEED
		if skim_active:
			active_cap = MAX_SKIM_SPEED
		elif eff_boost:
			active_cap = lerpf(MAX_BOOST_SPEED, MAX_SKIM_SPEED, surge_blend)
		elif surge_blend > 0.01:
			active_cap = lerpf(MAX_DRIVE_SPEED, 22.0, surge_blend)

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
				var hold_fwd: float = 3.2
				var hold_lat: float = 14.5
				match surface_mat:
					"ice":
						mat_grip = 2.6
						mat_power = 0.92
						hold_fwd = 0.75
						hold_lat = 2.40
					"snow":
						mat_grip = 5.6
						mat_power = 0.98
						hold_fwd = 2.00
						hold_lat = 5.60
					"dirt", "grass":
						mat_grip = 8.8
						mat_power = 1.06
						hold_fwd = 3.20
						hold_lat = 7.40
					"water":
						mat_grip = 6.8
						mat_power = 0.88
						hold_fwd = 2.40
						hold_lat = 5.20
					_:
						mat_grip = 9.4
						mat_power = 1.06
						hold_fwd = 3.50
						hold_lat = 7.80

				var grav_fwd: float = -GRAVITY * 0.78 * slope_fwd.y
				var grav_lat: float = -GRAVITY * 0.68 * slope_right.y
				var wind_fwd: float = 0.0
				var wind_lat: float = 0.0
				if storm_strength > 0.08:
					var wind_push: float = storm_strength * 13.0
					wind_fwd = (storm_dir_x * slope_fwd.x + storm_dir_z * slope_fwd.z) * wind_push
					wind_lat = (storm_dir_x * slope_right.x + storm_dir_z * slope_right.z) * wind_push

				var uphill_factor: float = maxf(0.0, slope_fwd.y)
				var top_fwd: float = active_cap * lerpf(1.0, 0.92, uphill_factor)
				var boost_accel: float = lerpf(38.0, 48.0, surge_blend) if eff_boost else lerpf(27.0, 35.0, surge_blend)
				var accel_force: float = (boost_accel + uphill_factor * 54.0) * mat_power

				if absf(eff_fwd) > 0.05:
					var want_v: float = top_fwd * eff_fwd if eff_fwd > 0.0 else MAX_REV_SPEED * eff_fwd
					var is_braking: bool = (eff_fwd > 0.0 and v_fwd < -0.5) or (eff_fwd < 0.0 and v_fwd > 0.5)
					var force: float = (52.0 if is_braking else accel_force)
					v_fwd = move_toward(v_fwd, want_v, force * hdt)
					v_fwd += (wind_fwd * 0.34 + minf(0.0, grav_fwd) * 0.06) * hdt
				else:
					var net_fwd_pull: float = grav_fwd + wind_fwd
					if absf(net_fwd_pull) > hold_fwd:
						var slip_fwd: float = net_fwd_pull - signf(net_fwd_pull) * (hold_fwd * 0.65)
						v_fwd += slip_fwd * hdt
						v_fwd = move_toward(v_fwd, 0.0, 1.15 * hdt)
					else:
						v_fwd = move_toward(v_fwd, 0.0, 7.2 * hdt)

				var steep_side: float = clampf((0.86 - up_n.y) / 0.24, 0.0, 1.0)
				var lat_slip_scale: float = 1.0 if surface_mat == "ice" else maxf(steep_side * 0.85, clampf((spd_h - 18.5) / 10.0, 0.0, 1.0))
				var net_lat_pull: float = grav_lat * lat_slip_scale + wind_lat
				if absf(net_lat_pull) > hold_lat:
					var slip_lat: float = net_lat_pull - signf(net_lat_pull) * (hold_lat * 0.72)
					v_lat += slip_lat * 0.65 * hdt
					v_lat = move_toward(v_lat, 0.0, (mat_grip * 0.85) * hdt)
					if surface_mat != "ice" and storm_strength <= 0.20 and spd_h <= 18.5:
						v_lat = clampf(v_lat, -1.65, 1.65)
					if storm_strength > 0.20 and absf(wind_lat) > hold_lat * 0.45:
						yaw_vel += clampf(wind_lat * 0.075, -0.45, 0.45) * hdt
				else:
					var lat_decay_rate: float = mat_grip * (1.28 + absf(v_lat) * 0.10)
					v_lat = move_toward(v_lat, 0.0, lat_decay_rate * hdt)

				var coast_rev_cap: float = MAX_REV_SPEED * (1.40 if absf(eff_fwd) <= 0.05 else 1.0)
				if v_fwd > top_fwd:
					v_fwd = lerpf(v_fwd, top_fwd, minf(1.0, 5.0 * hdt))
				elif v_fwd < -coast_rev_cap:
					v_fwd = lerpf(v_fwd, -coast_rev_cap, minf(1.0, 5.5 * hdt))

				vel = slope_fwd * v_fwd + slope_right * v_lat

				var accel_g: float = clampf((v_fwd - prev_v_fwd) / maxf(hdt, 0.004) / 24.0, -1.0, 1.0)
				var turn_g: float = clampf((-yaw_vel * v_fwd) / 22.0 + v_lat * 0.048, -1.0, 1.0)
				var target_pitch: float = accel_g * 0.062
				var target_roll: float = turn_g * 0.092
				visual_pitch_vel += ((target_pitch - visual_pitch_offset) * 24.0 - visual_pitch_vel * 7.6) * hdt
				visual_roll_vel += ((target_roll - visual_roll_offset) * 24.0 - visual_roll_vel * 7.6) * hdt
				visual_pitch_offset = clampf(visual_pitch_offset + visual_pitch_vel * hdt, -0.11, 0.12)
				visual_roll_offset = clampf(visual_roll_offset + visual_roll_vel * hdt, -0.13, 0.13)
		else:
			if spikes_deployed:
				vel = Vector3.ZERO
				yaw_vel = 0.0
			else:
				if ignition_timer > 0.0:
					vel.x = move_toward(vel.x, 0.0, 28.0 * hdt)
					vel.z = move_toward(vel.z, 0.0, 28.0 * hdt)
					yaw_vel = 0.0
				vel.y -= GRAVITY * hdt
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
		var soft_cap: float = active_cap * 1.06
		if total_spd > soft_cap:
			var target_spd: float = lerpf(total_spd, soft_cap, minf(1.0, (2.2 if not grounded else 5.0) * hdt))
			target_spd = minf(target_spd, ABSOLUTE_MAX_SPEED)
			vel = vel * (target_spd / total_spd)
		vel.y = clampf(vel.y, -34.0, 22.0)

		pos.x += vel.x * hdt
		pos.z += vel.z * hdt
		pos.y += vel.y * hdt

		var wall_res: Dictionary = world.resolve_vehicle_walls(pos.x, pos.y, pos.z, vel.x, vel.z, CHASSIS_RADIUS, CAR_MAX_WALK_NY)
		pos.x = float(wall_res["px"])
		pos.y = float(wall_res["py"])
		pos.z = float(wall_res["pz"])
		vel.x = float(wall_res["vx"])
		vel.z = float(wall_res["vz"])

		var obs_ramp_y: float = -INF
		for o in cached_obs:
			var dx_o: float = pos.x - o.x
			if absf(dx_o) > 8.0:
				continue
			var dz_o: float = pos.z - o.z
			if absf(dz_o) > 8.0:
				continue
			var min_r: float = o.radius + CHASSIS_RADIUS * 0.88
			var d_sq: float = dx_o * dx_o + dz_o * dz_o
			if d_sq < min_r * min_r:
				if pos.y >= o.top_y - 1.15 and pos.y <= o.top_y + 1.6:
					if o.top_y > obs_ramp_y:
						obs_ramp_y = o.top_y
				elif pos.y < o.top_y - 1.15 and pos.y > o.y - 2.2:
					var d_o: float = maxf(0.001, sqrt(d_sq))
					var nx_o: float = dx_o / d_o
					var nz_o: float = dz_o / d_o
					var overlap: float = min_r - d_o
					pos.x += nx_o * overlap
					pos.z += nz_o * overlap
					var v_into: float = vel.x * nx_o + vel.z * nz_o
					if v_into < 0.0:
						vel.x -= v_into * nx_o
						vel.z -= v_into * nz_o

		var cg: Dictionary = world.query_vehicle_ground_at(pos.x, pos.y + 1.6, pos.z, 2.6)
		var center_y: float = maxf(float(cg["y"]), obs_ramp_y)
		var hit_cn := up_n
		if float(cg["y"]) > -INF:
			hit_cn = Vector3(float(cg["nx"]), float(cg["ny"]), float(cg["nz"])).normalized()
			if hit_cn.y < 0.04:
				hit_cn = Vector3(hit_cn.x, 0.04, hit_cn.z).normalized()

		var was_grounded: bool = grounded
		var norm_vel: float = vel.dot(hit_cn)

		if spikes_deployed and not is_thrusting and center_y > -INF and pos.y <= center_y + 0.75:
			pos.y = center_y
			vel = Vector3.ZERO
			yaw_vel = 0.0
			grounded = true
			air_time = 0.0
		elif center_y > -INF and pos.y <= center_y + 0.05 and not is_thrusting and _jump_lock_timer <= 0.0:
			var impact_spd: float = -norm_vel
			if not was_grounded and air_time > 0.18:
				if impact_spd > 3.6:
					susp_vel -= clampf(impact_spd * 0.34, 0.5, 2.8)
					audio.play_car_land(impact_spd)
					if _fx != null:
						_fx.emit_land_dust(pos, impact_spd, surface_mat)
				var land_fwd: float = vel.dot(slope_fwd)
				if land_fwd > 7.5 and eff_fwd > 0.05:
					surge_timer = maxf(surge_timer, clampf(0.85 + air_time * 1.15, 0.85, 2.2))
					vel += slope_fwd * clampf(1.5 + air_time * 3.0, 1.5, 4.0)
			if was_grounded:
				var smooth_y: float = lerpf(pos.y, center_y, minf(1.0, 26.0 * hdt))
				pos.y = maxf(smooth_y, center_y - 0.07)
			else:
				pos.y = center_y
			if norm_vel < 0.0:
				vel -= hit_cn * norm_vel
			grounded = true
			air_time = 0.0
		elif was_grounded and not is_thrusting and _jump_lock_timer <= 0.0 and center_y > -INF:
			var drop_gap: float = pos.y - center_y
			var downhill_turn_follow: bool = vel.y <= 1.2 and drop_gap < 0.45
			if downhill_turn_follow or (drop_gap <= 0.09 and norm_vel <= 1.05):
				pos.y = lerpf(pos.y, center_y, minf(1.0, 18.0 * hdt))
				if norm_vel < 0.0:
					vel -= hit_cn * norm_vel
				grounded = true
				air_time = 0.0
			else:
				grounded = false
				air_time += hdt
		else:
			if center_y > -INF and pos.y < center_y:
				pos.y = center_y
				if norm_vel < 0.0:
					vel -= hit_cn * norm_vel
			grounded = false
			air_time += hdt

		var susp_force: float = -28.0 * susp_off - 7.8 * susp_vel
		susp_vel += susp_force * hdt
		susp_off = clampf(susp_off + susp_vel * hdt, -0.20, 0.14)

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
	_update_visual_transform(dt, time_sec)

	# 6. Tire Roost, Rear Turbo Exhaust, & Upper White Cold-Gas Smoke Plumes
	speed_mps = 0.0 if ((spikes_deployed or ignition_timer > 0.0) and grounded) else (vel.length() if grounded else sqrt(vel.x * vel.x + vel.z * vel.z))
	wheel_spin -= (vel.x * (-sin(car_yaw)) + vel.z * (-cos(car_yaw))) * dt / WHEEL_RADIUS

	if _fx != null:
		var drift_intensity: float = absf(vel.dot(Vector3(cos(car_yaw), 0.0, -sin(car_yaw))))
		if grounded and not spikes_deployed and speed_mps > 2.2 and (absf(eff_fwd) > 0.2 or drift_intensity > 1.8):
			_roost_accum += dt * (speed_mps * (1.5 if eff_boost else 1.0) + drift_intensity * 1.2)
			while _roost_accum >= 0.44:
				_roost_accum -= 0.44
				_fx.emit_tire_roost(pos, vel, _car_basis, surface_mat, WHEEL_OFFSETS)

		if thruster_burn > 0.08:
			_thrust_fx_accum += dt * 76.0 * thruster_burn
			while _thrust_fx_accum >= 1.0:
				_thrust_fx_accum -= 1.0
				_fx.emit_cold_gas_smoke(pos, vel, _car_basis, false)

		if boost_burn > 0.18:
			_boost_fx_accum += dt * 28.0 * boost_burn
			while _boost_fx_accum >= 1.0:
				_boost_fx_accum -= 1.0
				_fx.emit_rear_boost_spark(pos, vel, _car_basis, skim_active or surge_timer > 0.0, THRUSTER_NOZZLE_L, THRUSTER_NOZZLE_R)

		_fx.step_fx(dt)


func _push_out_of_tall_obstacles() -> void:
	for o in world_ref.get_nearby_obstacles(pos.x, pos.y):
		var dx_o: float = pos.x - o.x
		var dz_o: float = pos.z - o.z
		var min_r: float = o.radius + CHASSIS_RADIUS
		var d_sq: float = dx_o * dx_o + dz_o * dz_o
		if d_sq < min_r * min_r and pos.y < o.top_y - 0.75:
			var d_o: float = maxf(0.001, sqrt(d_sq))
			pos.x += (dx_o / d_o) * (min_r - d_o)
			pos.z += (dz_o / d_o) * (min_r - d_o)


func _sample_wheels_and_normal(dt: float, world: MountainWorld) -> void:
	var corner_pts: Array[Vector3] = [pos, pos, pos, pos]
	var valid_hits: int = 0
	var is_parked_still: bool = grounded and vel.length_squared() < 0.02 and absf(yaw_vel) < 0.04 and not is_thrusting
	if is_parked_still:
		return

	_wheel_frame_parity = (_wheel_frame_parity + 1) & 1
	for i in 4:
		var w_off: Vector3 = WHEEL_OFFSETS[i]
		var w_plane: Vector3 = pos + _car_basis * Vector3(w_off.x, 0.0, w_off.z)
		# Alternate wheel ground queries (2 wheels/frame) to halve per-frame raycast cost seamlessly
		if (i & 1) != _wheel_frame_parity and _last_wheel_valid[i]:
			corner_pts[i] = _last_wheel_pts[i]
			valid_hits += 1
			continue
		var wh: Dictionary = world.query_vehicle_ground_at(w_plane.x, w_plane.y + 1.4, w_plane.z, 2.0)
		var wy: float = float(wh["y"])
		if wy > -INF and absf(wy - w_plane.y) < 1.8:
			corner_pts[i] = Vector3(w_plane.x, wy, w_plane.z)
			_last_wheel_pts[i] = corner_pts[i]
			_last_wheel_valid[i] = true
			valid_hits += 1
			var local_wheel_off: float = (wy - w_plane.y) * terrain_normal.y - susp_off
			wheel_y_offs[i] = lerpf(wheel_y_offs[i], clampf(local_wheel_off, -0.14, 0.11), minf(1.0, 12.0 * dt))

			if grounded and not spikes_deployed and absf(wy - w_plane.y) < 0.78 and _fx != null:
				var wn := Vector3(float(wh["nx"]), float(wh["ny"]), float(wh["nz"])).normalized()
				var hit_pt := Vector3(w_plane.x, wy, w_plane.z)
				_fx.stamp_track_for_wheel(i, hit_pt, wn, _car_basis, speed_mps, world)
			elif not grounded and _fx != null:
				_fx.reset_wheel_track(i)
		else:
			var droop_y: float = -0.15 if not grounded else -0.04
			wheel_y_offs[i] = lerpf(wheel_y_offs[i], droop_y, minf(1.0, 8.0 * dt))
			if not grounded and _fx != null:
				_fx.reset_wheel_track(i)

	if is_parked_still:
		return

	var target_norm := Vector3.UP
	if grounded and valid_hits >= 2:
		var front_p: Vector3 = (corner_pts[0] + corner_pts[1]) * 0.5
		var rear_p: Vector3 = (corner_pts[2] + corner_pts[3]) * 0.5
		var left_p: Vector3 = (corner_pts[0] + corner_pts[2]) * 0.5
		var right_p: Vector3 = (corner_pts[1] + corner_pts[3]) * 0.5
		var n_est: Vector3 = (right_p - left_p).cross(front_p - rear_p)
		if n_est.y < 0.0:
			n_est = -n_est
		if n_est.length_squared() > 0.001:
			n_est = n_est.normalized()
			target_norm = (n_est * 0.72 + terrain_normal * 0.28).normalized()
			if target_norm.y < 0.05:
				target_norm = Vector3(target_norm.x, 0.05, target_norm.z).normalized()
	elif not grounded:
		if air_time < 0.28 and _hover_alt_agl < 0.85:
			target_norm = terrain_normal.lerp(Vector3.UP, 0.20).normalized()
		else:
			target_norm = Vector3(0.0, 1.0, 0.0)

	var align_speed: float = 10.5 if grounded else (2.4 if is_thrusting else 1.1)
	terrain_normal = terrain_normal.lerp(target_norm, minf(1.0, align_speed * dt)).normalized()


func _update_visual_transform(_dt: float, time_sec: float) -> void:
	position = pos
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

	# Retracted spike tip sits at y = +0.58m (cleanly tucked up off ground); deployed plunges to y = -0.14m into terrain
	var sp_y: float = lerpf(1.02, 0.30 - susp_off, spike_anim)
	var sp_shake: float = sin(time_sec * 65.0) * 0.008 * spike_charge if spike_charge > 0.01 else 0.0
	for si in _spike_meshes.size():
		if si < SPIKE_OFFSETS.size():
			_spike_meshes[si].position = Vector3(SPIKE_OFFSETS[si].x + sp_shake, sp_y, SPIKE_OFFSETS[si].z)

	for i in _wheel_pivots.size():
		var y_off_w: float = wheel_y_offs[i] if i < 4 else 0.0
		_wheel_pivots[i].position.y = WHEEL_RADIUS + y_off_w
		_wheel_pivots[i].rotation.y = steer_angle if i < 2 else 0.0
		if i < _wheel_spins.size():
			_wheel_spins[i].rotation.x = wheel_spin

	if _brake_mat != null:
		_brake_mat.albedo_color = Color(0.95, 0.22, 0.14) if (braking_or_reverse or spikes_deployed) else Color(0.42, 0.10, 0.08)

	if _beacon_mat != null:
		var pulse: float = 0.55 + 0.45 * sin(time_sec * 5.5)
		_beacon_mat.albedo_color = Color(0.85 * pulse + 0.15, 0.48 * pulse + 0.10, 0.12)

	var show_boost: bool = boost_burn > 0.04
	if _boost_flame_l != null:
		_boost_flame_l.visible = show_boost
		_boost_flame_r.visible = show_boost
		if show_boost:
			var bflick: float = 0.86 + 0.22 * sin(time_sec * 46.0)
			var overdrive: float = 1.28 if (skim_active or surge_timer > 0.0) else 1.0
			var blen: float = (0.50 + boost_burn * 0.90) * bflick * overdrive
			var brad: float = (0.72 + boost_burn * 0.32) * (1.12 if overdrive > 1.0 else 1.0)
			_boost_flame_l.scale = Vector3(brad, blen, brad)
			_boost_flame_r.scale = Vector3(brad, blen, brad)
			# Align flame cone wide base (half-height = 0.45 * blen) directly inside turbine exhaust mouth
			_boost_flame_l.position = THRUSTER_NOZZLE_L + Vector3(0.0, 0.0, blen * 0.42)
			_boost_flame_r.position = THRUSTER_NOZZLE_R + Vector3(0.0, 0.0, blen * 0.42)
			if skim_active or surge_timer > 0.0:
				_boost_flame_mat.albedo_color = Color(0.75, 0.90, 1.0, clampf(boost_burn * 0.82, 0.0, 0.82))
			else:
				_boost_flame_mat.albedo_color = Color(0.96, 0.68, 0.34, clampf(boost_burn * 0.78, 0.0, 0.78))


func _is_cam_point_blocked(pt: Vector3, world: MountainWorld) -> bool:
	var wz: float = maxf(
		world.get_surface_z_fast(pt.x, pt.y),
		maxf(
			world.get_surface_z_fast(pt.x - 0.30, pt.y),
			world.get_surface_z_fast(pt.x + 0.30, pt.y)
		)
	)
	if pt.z < wz + 0.52:
		return true
	var gh: Dictionary = world.query_ground_at(pt.x, pt.y + 1.8, pt.z)
	var gy: float = float(gh["y"])
	if gy > -INF and pt.y < gy + 0.52:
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
	var fwd_h := Vector3(-sin(car_yaw), 0.0, -cos(car_yaw))
	var slope_fwd: Vector3 = (fwd_h - terrain_normal * fwd_h.dot(terrain_normal)).normalized()
	if slope_fwd.length_squared() < 0.01:
		slope_fwd = fwd_h

	var desired_dist: float = 7.40 + clampf(speed_mps / MAX_BOOST_SPEED, 0.0, 1.0) * 0.85 + (0.35 if is_thrusting else 0.0)
	if not _cam_init:
		_cam_smooth_pos = pos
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
	_cam_smooth_pos.x = lerpf(_cam_smooth_pos.x, pos.x, pos_k_h)
	_cam_smooth_pos.z = lerpf(_cam_smooth_pos.z, pos.z, pos_k_h)
	_cam_smooth_pos.y = lerpf(_cam_smooth_pos.y, pos.y, pos_k_v)
	var lag_vec := _cam_smooth_pos - pos
	var lag_h_len: float = sqrt(lag_vec.x * lag_vec.x + lag_vec.z * lag_vec.z)
	if lag_h_len > 1.45:
		var s_h: float = 1.45 / lag_h_len
		_cam_smooth_pos.x = pos.x + lag_vec.x * s_h
		_cam_smooth_pos.z = pos.z + lag_vec.z * s_h
	if absf(lag_vec.y) > 1.35:
		_cam_smooth_pos.y = pos.y + signf(lag_vec.y) * 1.35

	var swing_yaw: float = cam_yaw - clampf(yaw_vel * 0.020, -0.055, 0.055)
	var pivot := _cam_smooth_pos + Vector3(0.0, 1.85, 0.0)
	var base_pitch: float = clampf(-cam_pitch + 0.14 - _cam_smooth_slope_y * 0.40, -0.45, 1.10)
	var base_cos: float = cos(base_pitch)
	var probe_dir := Vector3(sin(swing_yaw) * base_cos, sin(base_pitch), cos(swing_yaw) * base_cos)
	var probe_pos := pivot + probe_dir * desired_dist

	var want_lift: float = 0.0
	var g_cam: Dictionary = world.query_ground_at(probe_pos.x, maxf(pivot.y, probe_pos.y) + 4.5, probe_pos.z)
	var gy_cam: float = float(g_cam["y"])
	if gy_cam > -INF and gy_cam < pivot.y + 5.0:
		var clear_y: float = gy_cam + 0.95
		if probe_pos.y < clear_y:
			var h_d: float = maxf(1.5, sqrt(pow(probe_pos.x - pivot.x, 2.0) + pow(probe_pos.z - pivot.z, 2.0)))
			var req_pitch: float = atan2(clear_y - pivot.y, h_d)
			want_lift = clampf(req_pitch - base_pitch, 0.0, 0.62)
	_cam_smooth_ground_lift = lerpf(_cam_smooth_ground_lift, want_lift, minf(1.0, (9.0 if want_lift > _cam_smooth_ground_lift else 4.5) * dt))

	var look_pitch: float = clampf(base_pitch + _cam_smooth_ground_lift, -0.45, 1.18)
	var cos_p: float = cos(look_pitch)
	var back_dir := Vector3(sin(swing_yaw) * cos_p, sin(look_pitch), cos(swing_yaw) * cos_p).normalized()

	var clear_dist: float = desired_dist
	var march_steps: int = 12
	var prev_d: float = 0.0
	for mi in range(1, march_steps + 1):
		var d_test: float = desired_dist * (float(mi) / float(march_steps))
		if _is_cam_point_blocked(pivot + back_dir * d_test, world):
			var lo: float = prev_d
			var hi: float = d_test
			for _bi in 4:
				var mid: float = (lo + hi) * 0.5
				if _is_cam_point_blocked(pivot + back_dir * mid, world):
					hi = mid
				else:
					lo = mid
			clear_dist = maxf(1.50, lo)
			break
		prev_d = d_test

	var dist_k: float = minf(1.0, (24.0 if clear_dist < _cam_smooth_dist else 6.5) * dt)
	_cam_smooth_dist = clampf(lerpf(_cam_smooth_dist, clear_dist, dist_k), 1.50, desired_dist)
	var cam_pos := pivot + back_dir * _cam_smooth_dist

	var align_lead: float = clampf((-back_dir).dot(_cam_smooth_look_dir), 0.0, 1.0)
	var target_look := _cam_smooth_pos + _cam_smooth_look_dir * (1.75 * align_lead) + Vector3(0.0, 1.38, 0.0)
	var look_vec := target_look - cam_pos
	var horiz_len: float = maxf(0.05, sqrt(look_vec.x * look_vec.x + look_vec.z * look_vec.z))
	var actual_pitch: float = atan2(look_vec.y, horiz_len)
	var actual_yaw: float = atan2(-look_vec.x, -look_vec.z)
	var chase_roll: float = clampf(-yaw_vel * 0.006 + visual_roll_offset * 0.05, -0.018, 0.018)

	return {
		"pos": cam_pos,
		"rot": Vector3(actual_pitch + p_pitch_punch * 0.10, actual_yaw, chase_roll + p_cam_roll * 0.08),
		"fov_delta": clampf(speed_mps * 0.14, 0.0, 4.5) + (2.5 if boost_active else 0.0) + (1.5 if is_thrusting else 0.0),
	}
