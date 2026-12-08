class_name PlayerRopeController
extends RefCounted

var piton_target: Dictionary = {}
var piton_hammer_step: int = 0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


func reset_rope_state(rope: ClimbingGear.RopeState, gear: ClimbingGear) -> void:
	rope.active = false
	rope.planting = false
	rope.hauling = false
	rope.haul_phase = ""
	rope.haul_progress = 0.0
	rope.tug_anim = 0.0
	rope.tug_count = 0
	rope.tug_decay = 0.0
	rope.tension = 0.0
	rope.loose = false
	rope.reel_scroll = 0.0
	rope.reel_scroll_vis = 0.0
	rope.belay_len = 6.0
	rope.belay_target = 6.0
	rope.pull_notches = 0
	if gear != null:
		gear.reset_rope_chain()
		gear.piton_mesh.visible = false
		gear.rope_mesh_inst.visible = false


func is_free_soil_anchor(hit: Dictionary, b: AscentSettings.StageBounds, py: float, world: MountainWorld) -> bool:
	if hit.is_empty():
		return false
	var hpos: Vector3 = hit["pos"]
	if hpos.y < b.II or py < b.II:
		return true
	return world.get_surface_material_at(hpos.x, hpos.y) == "dirt"


func compute_wind_haul_drag(
	rope: ClimbingGear.RopeState,
	px: float,
	py: float,
	pz: float,
	storm_strength: float,
	storm_dir_x: float,
	storm_dir_z: float
) -> float:
	if storm_strength <= 0.05:
		return 0.0
	var to_anchor := Vector3(rope.ax - px, rope.ay - (py + 0.92), rope.az - pz)
	var dist_a: float = maxf(0.001, to_anchor.length())
	var pull_dir := to_anchor / dist_a
	var wind_along_pull: float = pull_dir.x * storm_dir_x + pull_dir.z * storm_dir_z
	var headwind_opp: float = maxf(0.0, -wind_along_pull)
	return storm_strength * (0.65 + 2.25 * headwind_opp)


func handle_rope_action(
	rope: ClimbingGear.RopeState,
	camera: Camera3D,
	world: MountainWorld,
	gear: ClimbingGear,
	audio: AscentAudio,
	px: float,
	py: float,
	pz: float,
	grounded: bool,
	standing_on_obstacle: bool,
	storm_strength: float,
	storm_dir_x: float,
	storm_dir_z: float
) -> Dictionary:
	var out := {"badge": "", "pitch_punch": 0.0}
	if rope.planting:
		rope.planting = false
		rope.plant_progress = 0.0
		out["badge"] = "Piton Placement Cancelled"
		return out

	if rope.loose:
		out["badge"] = "Piton Freed — Scroll Mouse Wheel Down to Reel In!"
		return out

	if not rope.active:
		var b: AscentSettings.StageBounds = world.get_bounds()
		var anchor_hit: Dictionary = world.find_aimed_anchor(camera, px, py, 4.2)
		if anchor_hit.is_empty():
			var surf_hit: Dictionary = world.raycast_mountain_surface(camera, px, py, 4.6)
			if is_free_soil_anchor(surf_hit, b, py, world):
				anchor_hit = surf_hit
		if anchor_hit.is_empty():
			audio.play_sound(175.0, 95.0, 0.07, 0.04)
			out["badge"] = "No Anchor Here — Aim at Grass, Dirt (Base), or Rock Cracks"
			return out
		var apos: Vector3 = anchor_hit["pos"]
		rope.planting = true
		rope.plant_progress = 0.0
		piton_target = anchor_hit
		piton_hammer_step = 0
		out["pitch_punch"] = -0.025
		audio.play_piton_hammer(false)
		gear.spawn_pick_chips(apos, anchor_hit["normal"] as Vector3, false)
	else:
		var d_piton: float = Vector3(px - rope.ax, py + 0.92 - rope.ay, pz - rope.az).length()
		var cur_g: Dictionary = world.query_ground_at(px, py, pz)
		var safe_ground: bool = grounded and (standing_on_obstacle or float(cur_g["ny"]) >= 0.56)

		if d_piton <= 4.2:
			reset_rope_state(rope, gear)
			audio.play_piton_pop()
			out["badge"] = "Spring-Toggle Piton Unclipped Cleanly"
		elif safe_ground:
			var wind_drag: float = compute_wind_haul_drag(rope, px, py, pz, storm_strength, storm_dir_x, storm_dir_z)
			if rope.tug_count == 0:
				var base_tugs: int = _rng.randi_range(5, 7)
				rope.tug_needed = clampi(base_tugs + (1 if wind_drag > 0.30 else 0), 5, 8)
			rope.tug_count += 1
			rope.tug_decay = 1.05
			rope.tug_anim = 0.24
			rope.whip_pulse = 1.0
			out["pitch_punch"] = -0.022
			audio.play_rope_yank(mini(rope.tug_count, 4))
			gear.spawn_slide_chips(Vector3(rope.ax, rope.ay, rope.az), Vector3(rope.nx, rope.ny, rope.nz), false, 5)
			if rope.tug_count >= rope.tug_needed:
				rope.loose = true
				rope.hauling = true
				rope.haul_phase = "loose"
				rope.haul_progress = 0.0
				rope.tug_count = 0
				rope.tug_decay = 0.0
				rope.reel_scroll = 0.0
				rope.reel_scroll_vis = 0.0
				rope.tension = 0.0

				var start_p := Vector3(rope.ax + rope.nx * 0.14, rope.ay + rope.ny * 0.14, rope.az + rope.nz * 0.14)
				var player_eye := Vector3(px, py + 1.15, pz)
				var toward := (player_eye - start_p).normalized()
				var right_v := toward.cross(Vector3.UP)
				if right_v.length_squared() < 0.01:
					right_v = Vector3.RIGHT
				else:
					right_v = right_v.normalized()
				var n_vec := Vector3(rope.nx, rope.ny, rope.nz).normalized()
				var rand_side: float = _rng.randf_range(-0.55, 0.55)
				if absf(rand_side) < 0.18:
					rand_side = 0.18 * (-1.0 if _rng.randf() < 0.5 else 1.0)
				var rand_up: float = _rng.randf_range(0.10, 0.28)
				var fly_dir := (toward * 0.28 + n_vec * 0.52 + right_v * rand_side + Vector3.UP * rand_up).normalized()
				var launch_spd: float = clampf(start_p.distance_to(player_eye) * 0.20, 1.6, 2.9)
				rope.loose_pos = start_p
				rope.loose_vel = fly_dir * launch_spd

				audio.play_piton_pop()
				gear.spawn_pick_chips(Vector3(rope.ax, rope.ay, rope.az), n_vec, false)
				out["badge"] = "Piton Popped Free — Scroll Mouse Wheel Down to Reel In!"
			else:
				var rem: int = rope.tug_needed - rope.tug_count
				out["badge"] = "Keep Tapping R! (%d More Yank%s)" % [rem, "s" if rem > 1 else ""]
		else:
			audio.play_sound(160.0, 100.0, 0.08, 0.04)
			out["badge"] = "Stand on Solid Ground to Yank Rope Free, or Climb Back"
	return out


func finish_piton_plant(
	rope: ClimbingGear.RopeState,
	world: MountainWorld,
	gear: ClimbingGear,
	audio: AscentAudio,
	px: float,
	py: float,
	pz: float
) -> String:
	var apos: Vector3 = piton_target["pos"]
	var norm: Vector3 = piton_target["normal"]
	rope.planting = false
	rope.plant_progress = 0.0
	rope.hauling = false
	rope.haul_phase = ""
	rope.haul_progress = 0.0
	rope.tug_anim = 0.0
	rope.tug_count = 0
	rope.tug_decay = 0.0
	rope.tension = 0.0
	rope.loose = false
	rope.reel_scroll = 0.0
	rope.reel_scroll_vis = 0.0
	rope.active = true
	rope.ax = apos.x + norm.x * 0.03
	rope.ay = apos.y + norm.y * 0.03
	rope.az = apos.z + norm.z * 0.03
	rope.nx = norm.x
	rope.ny = norm.y
	rope.nz = norm.z

	var initial_dist: float = Vector3(px - rope.ax, py + 0.92 - rope.ay, pz - rope.az).length()
	rope.belay_len = clampf(initial_dist + 1.25, 2.0, rope.max_len)
	rope.belay_target = rope.belay_len
	rope.pull_notches = 0
	gear.reset_rope_chain()

	var anchor_pos := Vector3(rope.ax, rope.ay, rope.az)
	var target_pos := Vector3(rope.ax + rope.nx, rope.ay + rope.ny, rope.az + rope.nz)
	var up_vec := Vector3.FORWARD if absf(rope.ny) > 0.98 else Vector3.UP
	gear.piton_mesh.look_at_from_position(anchor_pos, target_pos, up_vec)
	gear.piton_mesh.visible = true
	gear.rope_mesh_inst.visible = true

	audio.play_piton_hammer(true)
	gear.spawn_pick_chips(apos, norm, false)
	var b: AscentSettings.StageBounds = world.get_bounds()
	if py < b.II:
		return "Practice Anchor Driven (%.1fm belay) — Scroll: Adjust · Tap R: Yank Free" % rope.belay_len
	return "Spring-Toggle Anchored (%.1fm belay) — Scroll: Adjust" % rope.belay_len


func handle_scroll_tighten(
	rope: ClimbingGear.RopeState,
	gear: ClimbingGear,
	audio: AscentAudio,
	px: float,
	py: float,
	pz: float,
	grounded: bool,
	dev_active: bool,
	storm_strength: float,
	storm_dir_x: float,
	storm_dir_z: float
) -> Dictionary:
	var out := {"badge": "", "pitch_punch": 0.0, "stam_drain": 0.0}
	var wind_drag: float = compute_wind_haul_drag(rope, px, py, pz, storm_strength, storm_dir_x, storm_dir_z)
	if rope.loose:
		var reel_step: float = clampf(0.11 / (1.0 + wind_drag * 0.90), 0.048, 0.11)
		rope.reel_scroll = minf(1.0, rope.reel_scroll + reel_step)
		rope.whip_pulse = maxf(rope.whip_pulse, 0.30)
		var waist_p := Vector3(px, py + 0.92, pz)
		var pull_v: Vector3 = waist_p - rope.loose_pos
		if pull_v.length_squared() > 0.01:
			rope.loose_vel += pull_v.normalized() * 0.95
		audio.play_reel_click(rope.reel_scroll)
		if rope.reel_scroll >= 0.999:
			reset_rope_state(rope, gear)
			audio.play_sound(360.0, 560.0, 0.10, 0.05)
			out["badge"] = "Piton Reeled Into Pack"
	else:
		var d_cur: float = Vector3(px - rope.ax, py + 0.92 - rope.ay, pz - rope.az).length()
		if d_cur < rope.belay_len - 0.35:
			rope.belay_target = clampf(minf(rope.belay_target, d_cur + 0.15) - 0.45, 1.5, rope.max_len)
			rope.pull_notches = 0
			audio.play_reel_click(1.0 - clampf(rope.belay_target / rope.max_len, 0.0, 1.0))
		else:
			rope.pull_notches += 1
			audio.play_reel_click(1.0 - clampf(rope.belay_len / rope.max_len, 0.0, 1.0))
			if rope.pull_notches >= 2:
				rope.pull_notches = 0
				var step_m: float = clampf(0.76 / (1.0 + wind_drag * 0.95), 0.30, 0.76)
				rope.belay_target = clampf(maxf(1.5, rope.belay_len - step_m), 1.5, rope.max_len)
				rope.tug_anim = 0.14
				rope.whip_pulse = maxf(rope.whip_pulse, 0.48)
				out["pitch_punch"] = -0.010
				if wind_drag > 0.35 and not grounded and not dev_active:
					out["stam_drain"] = 1.4 + wind_drag * 3.2
	return out


func handle_scroll_loosen(
	rope: ClimbingGear.RopeState,
	audio: AscentAudio,
	px: float,
	py: float,
	pz: float,
	yaw: float
) -> void:
	if rope.loose:
		var out_step: float = 0.11
		rope.reel_scroll = maxf(0.0, rope.reel_scroll - out_step)
		rope.whip_pulse = maxf(rope.whip_pulse, 0.24)
		var waist_out := Vector3(px, py + 0.92, pz)
		var away_v: Vector3 = rope.loose_pos - waist_out
		if away_v.length_squared() < 0.01:
			away_v = Vector3(-sin(yaw), 0.1, -cos(yaw))
		rope.loose_vel += away_v.normalized() * 0.90
		audio.play_reel_click(rope.reel_scroll)
	else:
		rope.pull_notches = 0
		rope.belay_target = clampf(rope.belay_len + 0.55, 1.5, rope.max_len)
		audio.play_reel_click(1.0 - clampf(rope.belay_target / rope.max_len, 0.0, 1.0))


func step_rope_timers(
	dt: float,
	rope: ClimbingGear.RopeState,
	gear: ClimbingGear,
	world: MountainWorld,
	audio: AscentAudio,
	px: float,
	py: float,
	pz: float,
	storm_strength: float,
	storm_dir_x: float,
	storm_dir_z: float
) -> Dictionary:
	var out := {"badge": "", "pitch_punch": 0.0}
	if rope.active and not rope.loose:
		var b_wind: float = compute_wind_haul_drag(rope, px, py, pz, storm_strength, storm_dir_x, storm_dir_z)
		var b_spd: float = clampf(7.8 / (1.0 + b_wind * 0.85), 3.6, 7.8) if rope.belay_target < rope.belay_len else 9.0
		rope.belay_len = move_toward(rope.belay_len, rope.belay_target, b_spd * dt)

	if rope.planting:
		var p_pos: Vector3 = piton_target["pos"]
		var d_target: float = Vector3(px - p_pos.x, py + 1.0 - p_pos.y, pz - p_pos.z).length()
		if d_target > 4.8:
			rope.planting = false
			rope.plant_progress = 0.0
			out["badge"] = "Moved Too Far — Piton Placement Cancelled"
		else:
			var plant_dur: float = 1.25 if storm_strength > 0.45 else 0.70
			rope.plant_progress += dt / plant_dur
			if rope.plant_progress >= 0.48 and piton_hammer_step == 0:
				piton_hammer_step = 1
				out["pitch_punch"] = -0.025
				audio.play_piton_hammer(false)
				gear.spawn_pick_chips(p_pos, piton_target["normal"] as Vector3, false)
			if rope.plant_progress >= 1.0:
				out["pitch_punch"] = -0.04
				out["badge"] = finish_piton_plant(rope, world, gear, audio, px, py, pz)

	rope.tug_anim = maxf(0.0, rope.tug_anim - dt)
	if rope.tug_count > 0 and not rope.loose:
		rope.tug_decay -= dt
		if rope.tug_decay <= 0.0:
			rope.tug_count = 0
			rope.tug_decay = 0.0
	return out


func apply_belay_constraint(
	dt: float,
	rope: ClimbingGear.RopeState,
	px: float,
	py: float,
	pz: float,
	vx: float,
	vy: float,
	vz: float,
	peak_air_y: float,
	grounded: bool,
	dev_active: bool,
	audio: AscentAudio
) -> Dictionary:
	var out := {
		"px": px,
		"py": py,
		"pz": pz,
		"vx": vx,
		"vy": vy,
		"vz": vz,
		"peak_air_y": peak_air_y,
		"arrest_dmg": 0.0,
		"impact": false,
		"badge": "",
		"stamina_gain": 0.0,
	}
	var r_vec := Vector3(px - rope.ax, py + 0.92 - rope.ay, pz - rope.az)
	var dist: float = r_vec.length()
	var active_limit: float = clampf(rope.belay_len, 1.5, rope.max_len)
	rope.tension = clampf(dist / maxf(0.5, active_limit), 0.0, 1.0)
	if dist > active_limit:
		var rn: Vector3 = r_vec / dist
		var nx_p: float = rope.ax + rn.x * active_limit
		var ny_p: float = rope.ay + rn.y * active_limit - 0.92
		var nz_p: float = rope.az + rn.z * active_limit
		var nvx: float = vx
		var nvy: float = vy
		var nvz: float = vz
		var radial_vel: float = vx * rn.x + vy * rn.y + vz * rn.z
		if radial_vel > 0.0:
			if not grounded and vy < -6.5 and radial_vel > 10.5:
				if not dev_active:
					var arrest_dmg: float = clampf((radial_vel - 10.5) * 1.6, 0.0, 14.0)
					if arrest_dmg >= 1.5:
						out["arrest_dmg"] = arrest_dmg
						out["impact"] = true
						out["badge"] = "Hard Harness Arrest! Keep Belay Tighter"
				audio.play_sound(115.0, 52.0, 0.16, 0.08, "triangle")
			nvx -= radial_vel * rn.x
			nvy -= radial_vel * rn.y
			nvz -= radial_vel * rn.z
		nvx *= maxf(0.0, 1.0 - 2.6 * dt)
		nvz *= maxf(0.0, 1.0 - 2.6 * dt)
		rope.tension = 1.0
		out["px"] = nx_p
		out["py"] = ny_p
		out["pz"] = nz_p
		out["vx"] = nvx
		out["vy"] = nvy
		out["vz"] = nvz
		out["peak_air_y"] = ny_p
		out["stamina_gain"] = 12.0 * dt
	return out
