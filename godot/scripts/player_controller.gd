class_name AscentPlayer
extends Node3D

signal hud_updated(snap: Dictionary)
signal stage_changed(idx: int, sub: String, title: String)
signal badge_triggered(text: String)
signal impact_flashed()
signal help_toggled()

const PLAYER_RADIUS: float = 0.42
const EYE_HEIGHT: float = 1.65
const GRAVITY: float = 22.0
const JUMP_SPEED: float = 10.8
const MAX_WALK_NY: float = 0.72

var settings: AscentSettings
var world: MountainWorld
var atmosphere: MountainAtmosphere
var gear: ClimbingGear
var audio: AscentAudio
var camera: Camera3D

var px: float = 0.0
var py: float = 3.5
var pz: float = 0.0
var vx: float = 0.0
var vy: float = 0.0
var vz: float = 0.0
var yaw: float = 0.0
var pitch: float = 0.12
var grounded: bool = true
var picks_equipped: bool = false
var stamina: float = 100.0
var max_stamina: float = 100.0
var coyote_timer: float = 0.0
var jump_buffer: float = 0.0
var step_timer: float = 0.0
var bob_phase: float = 0.0
var peak_air_y: float = 3.5
var cam_roll: float = 0.0
var pitch_punch: float = 0.0

var left_pick := ClimbingGear.PickState.new()
var right_pick := ClimbingGear.PickState.new()
var last_climbed_side: String = ""
var rope := ClimbingGear.RopeState.new()

var storm_phase: String = "calm"
var storm_timer: float = 38.0
var storm_strength: float = 0.0
var storm_dir_x: float = 1.0
var storm_dir_z: float = 0.0

var dev_active: bool = false
var dev_fly: bool = false
var dev_speed_idx: int = 0
var dev_speeds: Array[float] = [1.0, 4.0, 12.0]

var is_active: bool = false
var settings_open: bool = false

var current_stage_idx: int = -1
var last_in_range: bool = false
var hud_accum: float = 0.0
var time_sec: float = 0.0

var _rebuild_timer: Timer
var _rng := RandomNumberGenerator.new()


static func ensure_input_map() -> void:
	_bind_keys("move_forward", [KEY_W, KEY_UP])
	_bind_keys("move_back", [KEY_S, KEY_DOWN])
	_bind_keys("move_left", [KEY_A])
	_bind_keys("move_right", [KEY_D])
	_bind_keys("turn_left", [KEY_LEFT])
	_bind_keys("turn_right", [KEY_RIGHT])
	_bind_keys("jump", [KEY_SPACE])
	_bind_keys("sprint", [KEY_SHIFT])
	_bind_keys("crouch", [KEY_C, KEY_CTRL])
	_bind_keys("toggle_picks", [KEY_Q])
	_bind_keys("use_rope", [KEY_R])
	_bind_keys("toggle_settings", [KEY_TAB, KEY_O])
	_bind_keys("toggle_help", [KEY_H])
	_bind_keys("toggle_dev", [KEY_G])
	_bind_keys("toggle_fly", [KEY_F])
	_bind_keys("cycle_speed", [KEY_V])
	_bind_keys("toggle_fullscreen", [KEY_F11])
	_bind_mouse("climb_left", MOUSE_BUTTON_LEFT)
	_bind_mouse("climb_right", MOUSE_BUTTON_RIGHT)


static func _bind_keys(action_name: String, keys: Array[Key]) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	if InputMap.action_get_events(action_name).is_empty():
		for k in keys:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action_name, ev)


static func _bind_mouse(action_name: String, btn: MouseButton) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	if InputMap.action_get_events(action_name).is_empty():
		var ev := InputEventMouseButton.new()
		ev.button_index = btn
		InputMap.action_add_event(action_name, ev)


func setup(
	p_settings: AscentSettings,
	p_world: MountainWorld,
	p_atmo: MountainAtmosphere,
	p_gear: ClimbingGear,
	p_audio: AscentAudio
) -> void:
	ensure_input_map()
	_rng.randomize()
	settings = p_settings
	world = p_world
	atmosphere = p_atmo
	gear = p_gear
	audio = p_audio

	camera = get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		camera = Camera3D.new()
		camera.name = "Camera3D"
		add_child(camera)
	camera.fov = settings.base_fov
	camera.near = 0.12
	camera.far = settings.render_distance
	camera.rotation_order = EULER_ORDER_YXZ
	camera.current = true

	gear.setup(camera)

	_rebuild_timer = Timer.new()
	_rebuild_timer.wait_time = 0.12
	_rebuild_timer.one_shot = true
	_rebuild_timer.timeout.connect(_on_rebuild_timeout)
	add_child(_rebuild_timer)

	px = 0.0
	pz = world.get_mountain_z_at(px, 4.0) + 3.0
	var start_ground: Dictionary = world.query_ground_at(px, 8.0, pz)
	var gy: float = float(start_ground["y"])
	py = gy if gy > -INF else 3.5
	peak_air_y = py

	world.update_streaming_chunks(px, py, true)
	_sync_camera_transform()
	_emit_hud_immediate()


func update_settings(next: AscentSettings) -> void:
	var terrain_changed: bool = (
		not is_equal_approx(next.overall_steepness, settings.overall_steepness)
		or not is_equal_approx(next.cliff_coverage, settings.cliff_coverage)
		or not is_equal_approx(next.pass_width, settings.pass_width)
		or not is_equal_approx(next.cliff_relief, settings.cliff_relief)
		or not is_equal_approx(next.stage_length_scale, settings.stage_length_scale)
	)
	var render_dist_changed: bool = not is_equal_approx(next.render_distance, settings.render_distance)

	settings = next.clone()
	settings.save_to_disk()

	if terrain_changed:
		world.update_settings(settings, false, px, py)
		_rebuild_timer.start()
	elif render_dist_changed:
		world.update_settings(settings, false, px, py)
		world.update_streaming_chunks(px, py, false, 10)
	else:
		world.update_settings(settings, false, px, py)


func _on_rebuild_timeout() -> void:
	world.rebuild_all_chunks(px, py)
	if not (dev_active and dev_fly):
		left_pick.planted = false
		right_pick.planted = false
		var wall_z: float = world.get_mountain_z_at(px, py)
		if pz < wall_z + 1.4:
			pz = wall_z + 2.4
		var g_hit: Dictionary = world.query_ground_at(px, py + 4.0, pz)
		var gy: float = float(g_hit["y"])
		if gy > -INF and gy > py - 2.0:
			py = gy + 0.1
			vy = 0.0
			grounded = true
			peak_air_y = py


func start_game() -> void:
	settings_open = false
	is_active = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_emit_hud_immediate()


func pause_game() -> void:
	is_active = false
	left_pick.held = false
	left_pick.planted = false
	right_pick.held = false
	right_pick.planted = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_emit_hud_immediate()


func set_settings_open(open: bool) -> void:
	settings_open = open
	if open:
		pause_game()
	else:
		_emit_hud_immediate()


func warp_to_stage(stage_num: int) -> void:
	var b: AscentSettings.StageBounds = world.get_bounds()
	var target_ys: Array[float] = [4.0, b.II + 8.0, b.III + 12.0, b.IV + 12.0]
	var wy: float = target_ys[clampi(stage_num - 1, 0, target_ys.size() - 1)]
	var wz: float = world.get_mountain_z_at(px, wy) + 3.0
	var g_hit: Dictionary = world.query_ground_at(px, wy + 5.0, wz)
	var gy: float = float(g_hit["y"])
	py = gy + 0.5 if gy > -INF else wy + 1.5
	pz = wz
	vx = 0.0
	vy = 0.0
	vz = 0.0
	stamina = max_stamina
	peak_air_y = py
	left_pick.planted = false
	right_pick.planted = false
	rope.active = false
	gear.piton_mesh.visible = false
	gear.rope_mesh_inst.visible = false
	world.update_streaming_chunks(px, py, true)
	_emit_hud_immediate()


func _toggle_picks(force_state: int = -1) -> void:
	if force_state == 0:
		picks_equipped = false
	elif force_state == 1:
		picks_equipped = true
	else:
		picks_equipped = not picks_equipped

	gear.left_pick_mesh.visible = picks_equipped
	gear.right_pick_mesh.visible = picks_equipped
	if not picks_equipped:
		left_pick.held = false
		left_pick.planted = false
		right_pick.held = false
		right_pick.planted = false
	badge_triggered.emit("Ice Picks Drawn (Alternate LMB / RMB to Climb)" if picks_equipped else "Ice Picks Sheathed")


func _try_plant_pick(side_name: String, pick_obj: ClimbingGear.PickState, other_pick: ClimbingGear.PickState) -> void:
	if stamina <= 4.0:
		return
	var hit: Dictionary = world.raycast_mountain_surface(camera, px, py, 3.4)
	pick_obj.swing = 1.0

	if hit.is_empty():
		audio.play_sound(240.0, 120.0, 0.06, 0.03)
		return

	if not picks_equipped:
		_toggle_picks(1)

	var pos: Vector3 = hit["pos"]
	var norm: Vector3 = hit["normal"]
	var is_falling_catch: bool = not grounded and vy < -2.5
	var can_climb_same_hand: bool = (
		grounded
		or other_pick.planted
		or rope.active
		or is_falling_catch
		or last_climbed_side != side_name
	)

	if not can_climb_same_hand and pos.y > py + 0.6:
		badge_triggered.emit("Alternate Left & Right Ice Picks to Climb Higher!")
		audio.play_sound(180.0, 110.0, 0.08, 0.04)
		return

	pick_obj.planted = true
	pick_obj.x = pos.x
	pick_obj.y = pos.y
	pick_obj.z = pos.z
	pick_obj.nx = norm.x
	pick_obj.ny = norm.y
	pick_obj.nz = norm.z
	last_climbed_side = side_name
	stamina = maxf(0.0, stamina - 5.5)
	pitch_punch = -0.045

	var on_ice: bool = world.get_ice_factor_at(pos.x, pos.y) > 0.4
	audio.play_pick_strike(on_ice)
	gear.spawn_pick_chips(pos, norm, on_ice)


func _handle_rope_action() -> void:
	var now_ms: int = Time.get_ticks_msec()
	var double_tap: bool = (now_ms - rope.last_r_ms) < 420
	rope.last_r_ms = now_ms

	if not rope.active:
		var hit: Dictionary = world.raycast_mountain_surface(camera, px, py, 3.6)
		if hit.is_empty():
			badge_triggered.emit("Look at Rock Within 3.5m to Drive Rope Piton (R)")
			return
		var pos: Vector3 = hit["pos"]
		var norm: Vector3 = hit["normal"]
		rope.active = true
		rope.ax = pos.x + norm.x * 0.08
		rope.ay = pos.y + norm.y * 0.08
		rope.az = pos.z + norm.z * 0.08
		rope.nx = norm.x
		rope.ny = norm.y
		rope.nz = norm.z

		var anchor_pos := Vector3(rope.ax, rope.ay, rope.az)
		var target_pos := Vector3(rope.ax + rope.nx, rope.ay + rope.ny, rope.az + rope.nz)
		var up_vec := Vector3.FORWARD if absf(rope.ny) > 0.98 else Vector3.UP
		gear.piton_mesh.look_at_from_position(anchor_pos, target_pos, up_vec)
		gear.piton_mesh.visible = true
		gear.rope_mesh_inst.visible = true

		audio.play_sound(520.0, 140.0, 0.22, 0.11, "triangle")
		gear.spawn_pick_chips(pos, norm, false)
		badge_triggered.emit("Rope Piton Anchored! Climb up to 14m, Rest to Regain Stamina")
	else:
		var d_piton: float = Vector3(px - rope.ax, py + 1.0 - rope.ay, pz - rope.az).length()
		var cur_g: Dictionary = world.query_ground_at(px, py, pz)
		var safe_ground: bool = grounded and float(cur_g["ny"]) >= MAX_WALK_NY

		if safe_ground or d_piton < 4.2 or double_tap:
			rope.active = false
			gear.piton_mesh.visible = false
			gear.rope_mesh_inst.visible = false
			audio.play_sound(240.0, 420.0, 0.12, 0.06)
			badge_triggered.emit("Rope & Piton Retrieved")
		else:
			badge_triggered.emit("Reach Solid Ground to Reel In Rope (or Double-Tap R)")


func _input(event: InputEvent) -> void:
	# Native Godot mouse look (direct raw relative motion when captured)
	if event is InputEventMouseMotion:
		if is_active and not settings_open and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var mm := event as InputEventMouseMotion
			var sens: float = 0.0022 * settings.mouse_sensitivity
			yaw -= mm.relative.x * sens
			pitch = clampf(pitch - mm.relative.y * sens, -1.48, 1.48)
		return

	if event.is_action_pressed("toggle_fullscreen"):
		get_viewport().set_input_as_handled()
		var cur_mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
		if cur_mode == DisplayServer.WINDOW_MODE_FULLSCREEN or cur_mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return

	if event.is_action_pressed("toggle_settings"):
		get_viewport().set_input_as_handled()
		if settings_open:
			start_game()
		else:
			set_settings_open(true)
		return

	if event.is_action_pressed("toggle_help"):
		get_viewport().set_input_as_handled()
		help_toggled.emit()
		return

	if settings_open:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			set_settings_open(false)
		return

	if not is_active:
		if event.is_action_pressed("jump") or event.is_action_pressed("ui_accept"):
			get_viewport().set_input_as_handled()
			start_game()
		return

	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		pause_game()
		return


func _unhandled_input(event: InputEvent) -> void:
	if not is_active or settings_open:
		return

	if event.is_action_pressed("jump"):
		jump_buffer = 0.15
	elif event.is_action_pressed("toggle_picks"):
		_toggle_picks()
	elif event.is_action_pressed("use_rope"):
		_handle_rope_action()
	elif event.is_action_pressed("toggle_dev"):
		dev_active = not dev_active
		_emit_hud_immediate()
	elif dev_active:
		if event.is_action_pressed("toggle_fly"):
			dev_fly = not dev_fly
			vy = 0.0
			left_pick.planted = false
			right_pick.planted = false
			_emit_hud_immediate()
		elif event.is_action_pressed("cycle_speed"):
			dev_speed_idx = (dev_speed_idx + 1) % dev_speeds.size()
			_emit_hud_immediate()
		elif event is InputEventKey:
			var kev := event as InputEventKey
			if kev.pressed and not kev.echo:
				if kev.physical_keycode == KEY_1:
					warp_to_stage(1)
				elif kev.physical_keycode == KEY_2:
					warp_to_stage(2)
				elif kev.physical_keycode == KEY_3:
					warp_to_stage(3)
				elif kev.physical_keycode == KEY_4:
					warp_to_stage(4)
	elif event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.echo and kev.physical_keycode == KEY_1:
			_toggle_picks()

	if event.is_action_pressed("climb_left"):
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		left_pick.held = true
		_try_plant_pick("left", left_pick, right_pick)
	elif event.is_action_released("climb_left"):
		left_pick.held = false
		left_pick.planted = false
	elif event.is_action_pressed("climb_right"):
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		right_pick.held = true
		_try_plant_pick("right", right_pick, left_pick)
	elif event.is_action_released("climb_right"):
		right_pick.held = false
		right_pick.planted = false


func _process(delta: float) -> void:
	var dt: float = minf(0.05, delta)
	time_sec += dt
	hud_accum += dt

	var b: AscentSettings.StageBounds = world.get_bounds()
	var elev: float = maxf(0.0, py)
	var in_range: bool = false
	var shelter_text: String = ""
	var rope_text: String = ""
	var climb_prompt_text: String = ""

	if is_active and not settings_open:
		var key_turn_speed: float = 1.9
		if Input.is_action_pressed("turn_left"):
			yaw += key_turn_speed * dt
		if Input.is_action_pressed("turn_right"):
			yaw -= key_turn_speed * dt

		var move_vec: Vector2 = Input.get_vector("move_left", "move_right", "move_back", "move_forward")
		var str_dir: float = move_vec.x
		var fwd: float = move_vec.y

		var fx: float = -sin(yaw)
		var fz: float = -cos(yaw)
		var rx: float = cos(yaw)
		var rz: float = -sin(yaw)
		var speed_mult: float = dev_speeds[dev_speed_idx] if dev_active else 1.0

		if elev > b.III + 8.0 and not (dev_active and dev_fly):
			storm_timer -= dt
			if storm_phase == "calm" and storm_timer <= 0.0:
				storm_phase = "warning"
				storm_timer = 10.0
				storm_dir_x = 1.0 if _rng.randf() < 0.5 else -1.0
				storm_dir_z = 0.18
				audio.play_sound(160.0, 290.0, 2.8, 0.08, "sine")
			elif storm_phase == "warning" and storm_timer <= 0.0:
				storm_phase = "storm"
				storm_timer = 12.0
			elif storm_phase == "storm" and storm_timer <= 0.0:
				storm_phase = "calm"
				storm_timer = 36.0 + _rng.randf() * 12.0

			var target_str: float = 0.0
			if storm_phase == "storm":
				target_str = 1.0
			elif storm_phase == "warning":
				target_str = AscentMath.smoothstep_val(10.0, 0.0, storm_timer) * 0.3
			storm_strength += (target_str - storm_strength) * minf(1.0, 2.0 * dt)
		else:
			storm_phase = "calm"
			storm_strength = 0.0

		var aim_hit: Dictionary = {} if (dev_active and dev_fly) else world.raycast_mountain_surface(camera, px, py, 3.4)
		in_range = not aim_hit.is_empty()

		if dev_active and dev_fly:
			var fly_speed: float = (45.0 if Input.is_action_pressed("sprint") else 22.0) * speed_mult
			var cos_p: float = cos(pitch)
			var look_x: float = fx * cos_p
			var look_y: float = sin(pitch)
			var look_z: float = fz * cos_p
			var up_in: float = 0.0
			if Input.is_action_pressed("jump"):
				up_in += 1.0
			if Input.is_action_pressed("crouch"):
				up_in -= 1.0

			px += (look_x * fwd + rx * str_dir) * fly_speed * dt
			py += (look_y * fwd + up_in) * fly_speed * dt
			pz += (look_z * fwd + rz * str_dir) * fly_speed * dt
			vx = 0.0
			vy = 0.0
			vz = 0.0
			left_pick.planted = false
			right_pick.planted = false
		else:
			var cur_ground: Dictionary = world.query_ground_at(px, py, pz)
			var on_walkable: bool = float(cur_ground["ny"]) >= MAX_WALK_NY
			var is_crouching: bool = Input.is_action_pressed("crouch")
			var any_pick_planted: bool = (left_pick.planted or right_pick.planted) and stamina > 0.0
			var both_picks_planted: bool = left_pick.planted and right_pick.planted and stamina > 0.0

			var is_sheltered: bool = false if storm_phase == "calm" else world.check_player_sheltered(px, py, pz, -storm_dir_x, -storm_dir_z)
			if storm_phase != "calm" and (both_picks_planted or rope.active or (is_crouching and is_sheltered) or is_sheltered):
				if rope.active:
					shelter_text = "ANCHORED BY ROPE"
				elif both_picks_planted:
					shelter_text = "ANCHORED WITH BOTH PICKS"
				else:
					shelter_text = "SHELTERED IN MOUNTAIN CAVE"

			if rope.active:
				var dist_r: float = Vector3(px - rope.ax, py + 0.9 - rope.ay, pz - rope.az).length()
				rope_text = "ROPE ANCHORED (%.1fm / %.0fm) — Press R on ground to retrieve" % [dist_r, rope.max_len]

			if (not on_walkable or (not aim_hit.is_empty() and float((aim_hit["normal"] as Vector3).y) < MAX_WALK_NY)) and not any_pick_planted:
				climb_prompt_text = "Aim Up & Alternate LMB / RMB to Climb (R = Place Rope Piton)" if picks_equipped else "Steep Cliff! Press Q / 1 for Ice Picks (or R for Rope)"

			if any_pick_planted:
				grounded = false
				peak_air_y = py

				var ax: float = 0.0
				var ay: float = 0.0
				var az: float = 0.0
				var p_count: float = 0.0
				if left_pick.planted:
					ax += left_pick.x + left_pick.nx * 0.72
					ay += left_pick.y - 1.12
					az += left_pick.z + left_pick.nz * 0.72
					p_count += 1.0
				if right_pick.planted:
					ax += right_pick.x + right_pick.nx * 0.72
					ay += right_pick.y - 1.12
					az += right_pick.z + right_pick.nz * 0.72
					p_count += 1.0
				ax /= p_count
				ay /= p_count
				az /= p_count

				var pull_speed: float = 12.5
				vx = (ax - px) * pull_speed
				vy = (ay - py) * pull_speed
				vz = (az - pz) * pull_speed

				if storm_strength > 0.25 and not both_picks_planted and not rope.active:
					vx += storm_dir_x * storm_strength * 8.0
					vz += storm_dir_z * storm_strength * 8.0

				if jump_buffer > 0.0 and stamina >= 15.0:
					vy = 10.6
					vx += fx * 3.5
					vz += fz * 3.5
					stamina = maxf(0.0, stamina - 16.0)
					left_pick.planted = false
					right_pick.planted = false
					jump_buffer = 0.0
					audio.play_sound(145.0, 65.0, 0.09, 0.07)

				var drain: float = (3.5 if both_picks_planted else 8.5) * (1.2 if elev > b.IV else 1.0)
				stamina = maxf(0.0, stamina - drain * dt)
				if stamina <= 0.0:
					left_pick.planted = false
					right_pick.planted = false

				px += vx * dt
				py += vy * dt
				pz += vz * dt
			else:
				var sprint: bool = Input.is_action_pressed("sprint") and not is_crouching
				var standing_on_ice: bool = world.get_ice_factor_at(px, py) > 0.5
				var snow_factor: float = 0.92 if (elev > b.III and not standing_on_ice) else 1.0
				var slope_slow: float = (0.72 + 0.28 * float(cur_ground["ny"])) if grounded else 1.0
				var base_speed: float = (3.2 if is_crouching else (11.4 if sprint else 7.4)) * snow_factor * slope_slow * speed_mult

				var target_vx: float = (fx * fwd + rx * str_dir) * base_speed
				var target_vz: float = (fz * fwd + rz * str_dir) * base_speed

				if storm_strength > 0.05 and not is_sheltered and not rope.active:
					var crouch_resist: float = 0.45 if is_crouching else 1.0
					var gale_force: float = storm_strength * 38.0 * crouch_resist
					target_vx += storm_dir_x * gale_force
					target_vz += storm_dir_z * gale_force

				var accel: float = (2.4 if standing_on_ice else 18.0) if grounded else 8.5
				vx += (target_vx - vx) * minf(1.0, accel * dt)
				vz += (target_vz - vz) * minf(1.0, accel * dt)

				if grounded and on_walkable:
					coyote_timer = 0.16
					var regen: float = 24.0 if elev > b.IV else 38.0
					stamina = minf(max_stamina, stamina + regen * dt)
				else:
					coyote_timer = maxf(0.0, coyote_timer - dt)

				if jump_buffer > 0.0:
					jump_buffer -= dt
					if coyote_timer > 0.0:
						vy = JUMP_SPEED
						grounded = false
						coyote_timer = 0.0
						jump_buffer = 0.0
						audio.play_sound(125.0, 45.0, 0.08, 0.06)

				for _s in 2:
					px += (vx * dt) * 0.5
					pz += (vz * dt) * 0.5
				vy -= GRAVITY * dt
				py += vy * dt

				if rope.active:
					var r_vec := Vector3(px - rope.ax, py + 0.9 - rope.ay, pz - rope.az)
					var dist: float = r_vec.length()
					if dist > rope.max_len:
						var rn: Vector3 = r_vec / dist
						px = rope.ax + rn.x * rope.max_len
						py = rope.ay + rn.y * rope.max_len - 0.9
						pz = rope.az + rn.z * rope.max_len
						var radial_vel: float = vx * rn.x + vy * rn.y + vz * rn.z
						if radial_vel > 0.0:
							vx -= radial_vel * rn.x
							vy -= radial_vel * rn.y
							vz -= radial_vel * rn.z
						peak_air_y = py
						stamina = minf(max_stamina, stamina + 18.0 * dt)

			# Steep wall-sphere pushout collision
			var wall_res: Dictionary = world.resolve_wall_spheres(px, py, pz, vx, vz, PLAYER_RADIUS, MAX_WALK_NY, any_pick_planted)
			px = float(wall_res["px"])
			pz = float(wall_res["pz"])
			vx = float(wall_res["vx"])
			vz = float(wall_res["vz"])

			# Nearby obstacle support & pushout
			var obstacle_support_y: float = -INF
			for o in world.get_nearby_obstacles(px, py):
				var dx_o: float = px - o.x
				var dz_o: float = pz - o.z
				var dist_sq_o: float = dx_o * dx_o + dz_o * dz_o
				var min_r: float = o.radius + PLAYER_RADIUS
				if dist_sq_o < min_r * min_r:
					if py >= o.top_y - 0.45 and py <= o.top_y + 1.2:
						if o.top_y > obstacle_support_y:
							obstacle_support_y = o.top_y
					elif py < o.top_y - 0.45 and py > o.y - 2.0:
						var dist_o: float = sqrt(dist_sq_o)
						if dist_o < 0.001:
							dist_o = 0.001
						var overlap: float = min_r - dist_o
						px += (dx_o / dist_o) * overlap
						pz += (dz_o / dist_o) * overlap

			var g_hit: Dictionary = world.query_ground_at(px, py, pz)
			var support_y: float = maxf(float(g_hit["y"]), obstacle_support_y)
			var was_grounded: bool = grounded

			if support_y > -INF and py <= support_y + 0.04:
				if not was_grounded and not any_pick_planted:
					var fall_drop: float = peak_air_y - py
					if fall_drop > 14.0:
						impact_flashed.emit()
						audio.play_sound(70.0, 26.0, 0.35, 0.14, "sawtooth")
				py = support_y
				if not any_pick_planted:
					vy = 0.0
				grounded = true
				peak_air_y = py
			elif not any_pick_planted and was_grounded and vy <= 0.0 and support_y > -INF and (py - support_y) < 0.45 and float(g_hit["ny"]) >= MAX_WALK_NY:
				py = support_y
				vy = 0.0
				grounded = true
				peak_air_y = py
			else:
				grounded = false
				if py > peak_air_y:
					peak_air_y = py

			var horiz_speed: float = sqrt(vx * vx + vz * vz)
			if grounded and not any_pick_planted and on_walkable and horiz_speed > 1.3:
				step_timer -= dt * (horiz_speed / 6.5)
				bob_phase += dt * horiz_speed * 1.55
				if step_timer <= 0.0:
					audio.play_sound(88.0, 36.0, 0.065, 0.05)
					step_timer = 0.43

			audio.update_wind(elev, storm_phase, storm_timer, storm_strength)

	# Camera roll, pitch punch, dynamic FOV
	var target_roll: float = 0.0
	if left_pick.planted and not right_pick.planted:
		target_roll = -0.045
	elif right_pick.planted and not left_pick.planted:
		target_roll = 0.045
	cam_roll += (target_roll - cam_roll) * minf(1.0, 10.0 * dt)
	pitch_punch *= maxf(0.0, 1.0 - 12.0 * dt)

	var horiz_v: float = sqrt(vx * vx + vz * vz)
	var is_sprinting: bool = Input.is_action_pressed("sprint") and horiz_v > 8.0
	var target_fov: float = settings.base_fov + (2.5 if is_sprinting else 0.0) + storm_strength * 2.0
	if absf(camera.fov - target_fov) > 0.05:
		camera.fov += (target_fov - camera.fov) * minf(1.0, 6.0 * dt)

	gear.update_gear(dt, time_sec, left_pick, right_pick, rope, px, py, pz)
	world.update_streaming_chunks(px, py, false, 8)
	_sync_camera_transform()

	var atmo_res: Dictionary = atmosphere.update_atmosphere(
		dt,
		time_sec,
		camera,
		px,
		py,
		pz,
		elev,
		storm_strength,
		storm_dir_x,
		storm_dir_z,
		world.shared_materials,
		settings,
		b
	)

	var stage_index: int = int(atmo_res["stage_index"])
	var spec: MountainAtmosphere.StageSpec = atmo_res["spec"]
	if stage_index != current_stage_idx:
		current_stage_idx = stage_index
		stage_changed.emit(stage_index, spec.sub, spec.stage_name)

	if hud_accum >= 0.045 or in_range != last_in_range:
		hud_accum = 0.0
		last_in_range = in_range
		_emit_hud(in_range, shelter_text, rope_text, climb_prompt_text, stage_index, spec.sub, spec.stage_name)


func _sync_camera_transform() -> void:
	var is_crouching: bool = Input.is_action_pressed("crouch") and not (dev_active and dev_fly)
	var crouch_offset: float = -0.45 if is_crouching else 0.0
	var any_planted: bool = left_pick.planted or right_pick.planted
	var horiz_v: float = sqrt(vx * vx + vz * vz)
	var bob_offset: float = sin(bob_phase) * 0.04 if (grounded and not dev_fly and not any_planted and horiz_v > 1.3) else 0.0

	camera.position = Vector3(px, py + EYE_HEIGHT + crouch_offset + bob_offset, pz)
	camera.rotation = Vector3(pitch + pitch_punch, yaw, cam_roll)


func _emit_hud_immediate() -> void:
	var elev: float = maxf(0.0, py)
	var info: Dictionary = atmosphere.get_stage_info(elev, world.get_bounds())
	var idx: int = int(info["index"])
	var spec: MountainAtmosphere.StageSpec = info["spec"]
	_emit_hud(last_in_range, "", "", "", idx, spec.sub, spec.stage_name)


func _emit_hud(
	in_range: bool,
	shelter_text: String,
	rope_text: String,
	climb_prompt_text: String,
	stage_index: int,
	stage_sub: String,
	stage_name: String
) -> void:
	var any_planted: bool = (left_pick.planted or right_pick.planted) and stamina > 0.0
	var show_stamina: bool = not (dev_active and dev_fly) and (stamina < 99.5 or any_planted or rope.active)
	var stamina_color: Color = Color.html("#ff7b7b") if stamina < 25.0 else (Color.html("#8be0ff") if any_planted else Color.html("#8be0a4"))

	hud_updated.emit({
		"elevation": maxf(0.0, py),
		"stage_index": stage_index,
		"stage_sub": stage_sub,
		"stage_name": stage_name,
		"stamina": stamina,
		"show_stamina": show_stamina,
		"stamina_color": stamina_color,
		"in_range": in_range,
		"storm_phase": storm_phase,
		"storm_timer": storm_timer,
		"shelter_text": shelter_text,
		"rope_text": rope_text,
		"climb_prompt_text": climb_prompt_text,
		"is_active": is_active,
		"settings_open": settings_open,
		"dev_active": dev_active,
		"dev_fly": dev_fly,
		"dev_speed": int(dev_speeds[dev_speed_idx]),
	})
