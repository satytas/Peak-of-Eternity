class_name PlayerClimbController
extends RefCounted

const PLAYER_RADIUS: float = 0.42
const EYE_HEIGHT: float = 1.65
const GRAVITY: float = 22.0
const MAX_WALK_NY: float = 0.64
const FLAT_CLIMB_NY: float = 0.86

var climb_aim_x: float = 0.0
var climb_aim_y: float = 0.0
var climb_lift_goal_y: float = -INF
var slide_fx_timer: float = 0.0
var slide_sfx_timer: float = 0.0
var left_sliding: bool = false
var right_sliding: bool = false

var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


func reset(py: float) -> void:
	climb_aim_x = 0.0
	climb_aim_y = 0.0
	climb_lift_goal_y = py
	left_sliding = false
	right_sliding = false


func begin_frame() -> void:
	left_sliding = false
	right_sliding = false


func try_plant_pick(
	side_name: String,
	pick_obj: ClimbingGear.PickState,
	other_pick: ClimbingGear.PickState,
	swing_cd: float,
	arm_stam: float,
	other_stam: float,
	picks_equipped: bool,
	grounded: bool,
	vy: float,
	py: float,
	px: float,
	pitch: float,
	rope: ClimbingGear.RopeState,
	last_climbed_side: String,
	dev_active: bool,
	world: MountainWorld,
	camera: Camera3D,
	gear: ClimbingGear,
	audio: AscentAudio
) -> Dictionary:
	var out := {
		"planted_ok": false,
		"swing_cd": swing_cd,
		"need_equip": false,
		"badge": "",
		"last_climbed_side": last_climbed_side,
		"surface_mat": "",
		"arm_stam": arm_stam,
		"pitch_punch": 0.0,
	}
	if swing_cd > 0.0:
		return out
	if arm_stam <= 4.0:
		audio.play_sound(140.0, 90.0, 0.06, 0.03)
		return out

	var hit: Dictionary = world.raycast_mountain_surface(camera, px, py, 3.4)
	pick_obj.swing = 1.0

	if hit.is_empty():
		audio.play_sound(240.0, 120.0, 0.06, 0.03)
		out["swing_cd"] = 0.24
		return out

	if not picks_equipped:
		out["need_equip"] = true

	var hit_pos: Vector3 = hit["pos"]
	var norm: Vector3 = hit["normal"]
	var is_falling_catch: bool = not grounded and vy < -1.2
	var other_valid: bool = other_pick.planted and other_stam > 0.0
	var can_climb_same_hand: bool = (
		grounded
		or other_valid
		or (rope.active and not rope.loose)
		or is_falling_catch
		or last_climbed_side != side_name
	)

	if not can_climb_same_hand and hit_pos.y > py + 0.6:
		out["badge"] = "Alternate Left & Right Ice Picks to Climb Higher!"
		audio.play_sound(180.0, 110.0, 0.08, 0.04)
		return out

	out["swing_cd"] = 0.42 if (grounded and norm.y >= FLAT_CLIMB_NY) else 0.34
	pick_obj.planted = true
	pick_obj.x = hit_pos.x
	pick_obj.y = hit_pos.y
	pick_obj.z = hit_pos.z
	pick_obj.nx = norm.x
	pick_obj.ny = norm.y
	pick_obj.nz = norm.z
	out["last_climbed_side"] = side_name
	out["planted_ok"] = true

	if norm.y < FLAT_CLIMB_NY or hit_pos.y > py + 0.72:
		var reach_boost: float = clampf((pitch - 0.10) * 0.24, -0.15, 0.24)
		var pick_goal_y: float = hit_pos.y - 0.95 + reach_boost
		climb_lift_goal_y = maxf(py, maxf(climb_lift_goal_y, pick_goal_y))
	else:
		climb_lift_goal_y = maxf(py, climb_lift_goal_y)

	var hit_mat: String = world.get_surface_material_at(hit_pos.x, hit_pos.y)
	out["surface_mat"] = hit_mat
	var strike_cost: float = 0.0 if dev_active else (7.5 if hit_mat == "ice" else (6.5 if hit_mat == "snow" else 5.5))
	out["arm_stam"] = clampf(arm_stam - strike_cost, 0.0, 100.0)
	out["pitch_punch"] = -0.045

	var on_ice: bool = hit_mat == "ice"
	audio.play_pick_strike(on_ice)
	gear.spawn_pick_chips(hit_pos, norm, on_ice)
	return out


func release_pick(
	pick_obj: ClimbingGear.PickState,
	other_pick: ClimbingGear.PickState,
	other_stamina: float,
	py: float,
	vy: float
) -> float:
	pick_obj.held = false
	pick_obj.planted = false
	if other_pick.planted and other_stamina > 0.0:
		var rem_other: float = maxf(py, other_pick.y - 0.95 + 0.25)
		climb_lift_goal_y = minf(climb_lift_goal_y, rem_other)
		if rem_other <= py + 0.01:
			return minf(vy, 0.0)
		return vy
	climb_lift_goal_y = minf(climb_lift_goal_y, py)
	return minf(vy, 0.0)


func step_climbing(
	dt: float,
	left_pick: ClimbingGear.PickState,
	right_pick: ClimbingGear.PickState,
	l_active: bool,
	r_active: bool,
	px: float,
	py: float,
	pz: float,
	vx: float,
	vy: float,
	vz: float,
	yaw: float,
	fx: float,
	fz: float,
	grounded: bool,
	standing_on_obstacle: bool,
	on_walkable: bool,
	peak_air_y: float,
	left_stamina: float,
	right_stamina: float,
	max_stamina: float,
	jump_buffer: float,
	elev: float,
	b: AscentSettings.StageBounds,
	rope: ClimbingGear.RopeState,
	storm_strength: float,
	storm_dir_x: float,
	storm_dir_z: float,
	is_sheltered: bool,
	world: MountainWorld,
	gear: ClimbingGear,
	audio: AscentAudio
) -> Dictionary:
	var both_picks_planted: bool = l_active and r_active

	var hang_mat: String = "rock"
	var l_mat: String = world.get_surface_material_at(left_pick.x, left_pick.y) if l_active else ""
	var r_mat: String = world.get_surface_material_at(right_pick.x, right_pick.y) if r_active else ""
	if l_mat == "ice" or r_mat == "ice":
		hang_mat = "ice"
	elif l_mat == "snow" or r_mat == "snow":
		hang_mat = "snow"
	elif l_mat == "dirt" or r_mat == "dirt" or l_mat == "grass" or r_mat == "grass":
		hang_mat = "dirt"

	var mat_fat_mult: float = 1.0
	var pick_slip_rate: float = 0.0
	match hang_mat:
		"ice":
			mat_fat_mult = 1.72
			pick_slip_rate = 0.24 if both_picks_planted else 0.58
		"snow":
			mat_fat_mult = 1.42
			pick_slip_rate = 0.14 if both_picks_planted else 0.36
		"dirt":
			mat_fat_mult = 1.12
			pick_slip_rate = 0.05 if both_picks_planted else 0.16

	var pick_wind_drag: float = 0.0
	if storm_strength > 0.08 and not is_sheltered:
		var roped_scale: float = 0.62 if (rope.active and not rope.loose) else 1.0
		pick_wind_drag = storm_strength * (5.05 if both_picks_planted else 9.60) * roped_scale

	if pick_slip_rate > 0.0 or pick_wind_drag > 0.0:
		if l_active:
			var l_steep: bool = left_pick.ny < MAX_WALK_NY
			if l_steep and pick_slip_rate > 0.0:
				left_pick.y -= pick_slip_rate * dt
			if pick_wind_drag > 0.0:
				left_pick.x += storm_dir_x * pick_wind_drag * dt
				left_pick.y -= pick_wind_drag * (0.20 if both_picks_planted else 0.32) * dt
			var lsdf: float = world.voxel_gen.eval_sdf(left_pick.x, left_pick.y, left_pick.z)
			if absf(lsdf) > 0.02:
				var ln: Vector3 = world.voxel_gen.eval_normal(left_pick.x, left_pick.y, left_pick.z, 0.4)
				left_pick.x -= ln.x * lsdf; left_pick.y -= ln.y * lsdf; left_pick.z -= ln.z * lsdf
			left_sliding = (l_steep and pick_slip_rate > 0.02) or pick_wind_drag > 0.10
		if r_active:
			var r_steep: bool = right_pick.ny < MAX_WALK_NY
			if r_steep and pick_slip_rate > 0.0:
				right_pick.y -= pick_slip_rate * dt
			if pick_wind_drag > 0.0:
				right_pick.x += storm_dir_x * pick_wind_drag * dt
				right_pick.y -= pick_wind_drag * (0.20 if both_picks_planted else 0.32) * dt
			var rsdf: float = world.voxel_gen.eval_sdf(right_pick.x, right_pick.y, right_pick.z)
			if absf(rsdf) > 0.02:
				var rn: Vector3 = world.voxel_gen.eval_normal(right_pick.x, right_pick.y, right_pick.z, 0.4)
				right_pick.x -= rn.x * rsdf; right_pick.y -= rn.y * rsdf; right_pick.z -= rn.z * rsdf
			right_sliding = (r_steep and pick_slip_rate > 0.02) or pick_wind_drag > 0.10

	if left_sliding or right_sliding:
		slide_fx_timer -= dt
		slide_sfx_timer -= dt
		var is_ice_slide: bool = hang_mat == "ice"
		if slide_fx_timer <= 0.0:
			slide_fx_timer = 0.065
			if left_sliding and l_active:
				gear.spawn_slide_chips(Vector3(left_pick.x, left_pick.y, left_pick.z), Vector3(left_pick.nx, left_pick.ny, left_pick.nz), is_ice_slide, 3)
			if right_sliding and r_active:
				gear.spawn_slide_chips(Vector3(right_pick.x, right_pick.y, right_pick.z), Vector3(right_pick.nx, right_pick.ny, right_pick.nz), is_ice_slide, 3)
		if slide_sfx_timer <= 0.0:
			slide_sfx_timer = 0.18 + _rng.randf() * 0.13
			audio.play_scrape(hang_mat)

	var ax: float = 0.0
	var ay: float = 0.0
	var az: float = 0.0
	var avg_ny: float = 0.0
	var top_hang_y: float = -INF
	var p_count: float = 0.0
	if l_active:
		ax += left_pick.x + left_pick.nx * 0.72
		az += left_pick.z + left_pick.nz * 0.72
		avg_ny += left_pick.ny
		top_hang_y = maxf(top_hang_y, left_pick.y - 0.95)
		p_count += 1.0
	if r_active:
		ax += right_pick.x + right_pick.nx * 0.72
		az += right_pick.z + right_pick.nz * 0.72
		avg_ny += right_pick.ny
		top_hang_y = maxf(top_hang_y, right_pick.y - 0.95)
		p_count += 1.0
	ax /= p_count
	ay = top_hang_y
	az /= p_count
	avg_ny /= p_count

	if pick_slip_rate > 0.0 or pick_wind_drag > 0.0:
		climb_lift_goal_y = minf(climb_lift_goal_y, top_hang_y + 0.25)

	var wind_factor: float = 0.0 if is_sheltered else storm_strength
	var storm_drain_mult: float = 1.0 + (wind_factor * (9.0 if both_picks_planted else 13.5) if wind_factor > 0.05 else 0.0)
	var flat_tug: bool = grounded and on_walkable and avg_ny >= FLAT_CLIMB_NY and top_hang_y <= py + 0.15

	var n_px: float = px
	var n_py: float = py
	var n_pz: float = pz
	var n_vx: float = vx
	var n_vz: float = vz
	var n_vy: float = vy
	var n_grounded: bool = grounded
	var n_standing_obs: bool = standing_on_obstacle
	var n_peak_air_y: float = peak_air_y
	var n_l_stam: float = left_stamina
	var n_r_stam: float = right_stamina
	var n_jump_buf: float = jump_buffer
	var is_actively_climbing: bool = false

	if flat_tug:
		climb_aim_x = 0.0
		climb_aim_y = 0.0
		var flat_pull_speed: float = 3.2
		var pull_vx: float = (ax - n_px) * flat_pull_speed
		var pull_vz: float = (az - n_pz) * flat_pull_speed
		var h_spd: float = sqrt(pull_vx * pull_vx + pull_vz * pull_vz)
		if h_spd > 3.3:
			var scale_f: float = 3.3 / h_spd
			pull_vx *= scale_f
			pull_vz *= scale_f
		n_vx = pull_vx + storm_dir_x * pick_wind_drag * 1.65
		n_vz = pull_vz + storm_dir_z * pick_wind_drag * 0.30
		n_vy = -GRAVITY * dt
		for _fs in 2:
			n_px += (n_vx * dt) * 0.5
			n_pz += (n_vz * dt) * 0.5
		var alt_mult_flat: float = 1.10 if elev > b.IV else 1.0
		var hang_rest_flat: float = 13.5 if wind_factor <= 0.15 else 5.0
		if l_active:
			n_l_stam = maxf(0.0, n_l_stam - 2.2 * mat_fat_mult * alt_mult_flat * storm_drain_mult * dt)
		else:
			n_l_stam = minf(max_stamina, n_l_stam + hang_rest_flat * dt)
		if r_active:
			n_r_stam = maxf(0.0, n_r_stam - 2.2 * mat_fat_mult * alt_mult_flat * storm_drain_mult * dt)
		else:
			n_r_stam = minf(max_stamina, n_r_stam + hang_rest_flat * dt)
	else:
		n_grounded = false
		n_standing_obs = false
		n_peak_air_y = n_py

		var steer_x: float = clampf(-sin(yaw) * 0.65, -0.50, 0.50)
		climb_aim_x = lerpf(climb_aim_x, steer_x, minf(1.0, 8.0 * dt))
		climb_aim_y = 0.0
		var target_ax: float = ax + climb_aim_x
		var target_ay: float = minf(ay, climb_lift_goal_y)

		var t_sdf: float = world.voxel_gen.eval_sdf(target_ax, maxf(n_py + 1.05, target_ay + 1.05), az)
		if t_sdf < PLAYER_RADIUS * 1.12:
			var tn: Vector3 = world.voxel_gen.eval_normal(target_ax, maxf(n_py + 1.05, target_ay + 1.05), az, 0.5)
			var push_t: float = PLAYER_RADIUS * 1.12 - t_sdf
			target_ax += tn.x * push_t
			az += tn.z * push_t

		var dy_climb: float = target_ay - n_py
		var desired_vx: float = (target_ax - n_px) * 5.8 + storm_dir_x * pick_wind_drag * 1.25
		var desired_vy: float = clampf(dy_climb * 5.2, 1.35, 3.4) if dy_climb > 0.015 else clampf(dy_climb * 4.5, -7.0, 0.0)
		var desired_vz: float = (az - n_pz) * 5.8 + storm_dir_z * pick_wind_drag * 0.35
		n_vx = lerpf(n_vx, desired_vx, minf(1.0, 10.5 * dt))
		n_vy = lerpf(n_vy, desired_vy, minf(1.0, 12.0 * dt))
		if dy_climb <= 0.01:
			n_vy = minf(n_vy, 0.0)
		n_vz = lerpf(n_vz, desired_vz, minf(1.0, 10.5 * dt))

		if pick_wind_drag > 0.05:
			n_vy = minf(n_vy, 0.0) if dy_climb <= 0.05 else n_vy

		if n_jump_buf > 0.0 and maxf(n_l_stam, n_r_stam) >= 15.0:
			n_vy = 10.6
			n_vx += fx * 3.5
			n_vz += fz * 3.5
			if l_active:
				n_l_stam = maxf(0.0, n_l_stam - 15.0)
			if r_active:
				n_r_stam = maxf(0.0, n_r_stam - 15.0)
			left_pick.planted = false
			right_pick.planted = false
			n_jump_buf = 0.0
			audio.play_sound(145.0, 65.0, 0.09, 0.07)

		var alt_mult: float = 1.12 if elev > b.IV else 1.0
		var base_drain: float = (2.4 if both_picks_planted else 6.8) * mat_fat_mult * alt_mult * storm_drain_mult
		var hang_rest: float = 0.0 if n_vy > 0.25 else (5.8 if wind_factor <= 0.15 else 2.2)
		if l_active:
			n_l_stam = maxf(0.0, n_l_stam - base_drain * dt)
		elif hang_rest > 0.0:
			n_l_stam = minf(max_stamina, n_l_stam + hang_rest * dt)
		if r_active:
			n_r_stam = maxf(0.0, n_r_stam - base_drain * dt)
		elif hang_rest > 0.0:
			n_r_stam = minf(max_stamina, n_r_stam + hang_rest * dt)

		if n_l_stam <= 0.0:
			left_pick.planted = false
		if n_r_stam <= 0.0:
			right_pick.planted = false

		is_actively_climbing = n_vy > 0.05

		for _cs in 2:
			n_px += (n_vx * dt) * 0.5
			n_py += (n_vy * dt) * 0.5
			n_pz += (n_vz * dt) * 0.5
			for ch_y in [0.55, 1.35]:
				var csdf: float = world.voxel_gen.eval_sdf(n_px, n_py + ch_y, n_pz)
				if csdf < PLAYER_RADIUS * 1.04:
					var cn_s: Vector3 = world.voxel_gen.eval_normal(n_px, n_py + ch_y, n_pz, 0.5)
					var pen_s: float = PLAYER_RADIUS * 1.04 - csdf
					n_px += cn_s.x * pen_s
					n_pz += cn_s.z * pen_s
					if cn_s.y < -0.2:
						n_py += cn_s.y * pen_s

	if rope.active and not rope.loose:
		var climb_dist: float = Vector3(n_px - rope.ax, n_py + 0.92 - rope.ay, n_pz - rope.az).length()
		if climb_dist > rope.belay_len:
			rope.belay_len = clampf(climb_dist + 0.25, 1.5, rope.max_len)
			rope.belay_target = maxf(rope.belay_target, rope.belay_len)
		rope.tension = clampf(climb_dist / maxf(0.5, rope.belay_len), 0.0, 1.0) * 0.45

	return {
		"px": n_px,
		"py": n_py,
		"pz": n_pz,
		"vx": n_vx,
		"vy": n_vy,
		"vz": n_vz,
		"grounded": n_grounded,
		"standing_on_obstacle": n_standing_obs,
		"peak_air_y": n_peak_air_y,
		"left_stamina": n_l_stam,
		"right_stamina": n_r_stam,
		"jump_buffer": n_jump_buf,
		"current_surface_mat": hang_mat,
		"is_actively_climbing": is_actively_climbing,
	}
