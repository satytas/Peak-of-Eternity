class_name AscentPlayer
extends Node3D

signal hud_updated(snap: Dictionary)
signal stage_changed(idx: int, sub: String, title: String)
signal badge_triggered(text: String)
signal impact_flashed()
signal help_toggled()
signal terrain_lab_escape()
signal texture_swapper_toggled()
signal terrain_lab_toggled()

const PLAYER_RADIUS: float = 0.42
const EYE_HEIGHT: float = 1.65
const GRAVITY: float = 22.0
const JUMP_SPEED: float = 10.8
const MAX_WALK_NY: float = 0.64
const FLAT_CLIMB_NY: float = 0.86
const SESSION_PATH: String = "user://ascent_session.json"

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
var left_stamina: float = 100.0
var right_stamina: float = 100.0
var max_stamina: float = 100.0
var left_swing_cd: float = 0.0
var right_swing_cd: float = 0.0
var current_surface_mat: String = "rock"
var health: float = 100.0
var max_health: float = 100.0
var regen_delay: float = 0.0
var best_elevation: float = 0.0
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
var _rope_ctrl := PlayerRopeController.new()
var _climb_ctrl := PlayerClimbController.new()
var standing_on_obstacle: bool = false

var storm_phase: String = "calm"
var storm_timer: float = 38.0
var storm_strength: float = 0.0
var storm_dir_x: float = 1.0
var storm_dir_z: float = 0.0

var dev_active: bool = false
var dev_fly: bool = false
var dev_force_storm: bool = false
var dev_light_on: bool = false
var dev_speed_idx: int = 0
var dev_speeds: Array[float] = [1.0, 4.0, 12.0]
var _dev_spot_light: SpotLight3D
var _dev_fill_light: OmniLight3D
var _stream_lead := Vector3.ZERO
var terrain_debug_mode: int = 0
var _inspector_layer: CanvasLayer
var _inspector_panel: PanelContainer
var _inspector_title: Label
var _inspector_legend: Label
var _inspector_probe: Label
var _inspector_probe_accum: float = 0.0
var _origin_debug_visible: bool = false
var _origin_debug_layer: CanvasLayer
var _origin_debug_panel: PanelContainer
var _origin_debug_label: Label
var _dbg_prev_rv_pos: Vector3 = Vector3.ZERO
var _dbg_prev_rv_basis: Basis = Basis.IDENTITY
var _dbg_prev_rv_valid: bool = false
var _dbg_peak_pos_mm: float = 0.0
var _dbg_peak_rot_deg: float = 0.0
var _dbg_peak_timer: float = 0.0

var is_active: bool = false
var has_started: bool = false
var settings_open: bool = false
var texture_swapper_open: bool = false
var terrain_lab_open: bool = false

var current_stage_idx: int = -1
var last_in_range: bool = false
var last_aim_anchor: bool = false
var hud_accum: float = 0.0
var time_sec: float = 0.0

var _rebuild_timer: Timer
var _rng := RandomNumberGenerator.new()

var rover: RoverVehicle
var in_car: bool = false
var in_car_cabin: bool = false
var _in_car_doorway: bool = false
var _doorway_t: float = 0.0
var _cur_eye_height: float = EYE_HEIGHT
var _cabin_cam_roll: float = 0.0
var _cabin_cam_pitch_off: float = 0.0
var _car_mouse_timer: float = 0.0
var _car_thrust_pressed: bool = false
var _car_spike_just_pressed: bool = false
var _car_fov_delta: float = 0.0
var _player_speed_mps: float = 0.0
var _prev_px: float = 0.0
var _prev_py: float = 0.0
var _prev_pz: float = 0.0
var _bird_chirp_timer: float = 1.8
var _session_save_accum: float = 0.0
var _session_loaded: bool = false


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
	_bind_keys("toggle_car", [KEY_X])
	_bind_keys("interact_vehicle", [KEY_E])
	_bind_keys("toggle_rover_texture", [KEY_U])
	_bind_keys("toggle_poly_faces", [KEY_P])
	_bind_keys("toggle_terrain_inspector", [KEY_F1])
	_bind_keys("toggle_chunk_debug", [KEY_F2])
	_bind_keys("toggle_terrain_lab", [KEY_F3])
	_bind_keys("toggle_texture_swapper", [KEY_F4])
	_bind_keys("toggle_headlights", [KEY_Z])
	_bind_keys("toggle_picks", [KEY_Q])
	_bind_keys("use_rope", [KEY_R])
	_bind_keys("toggle_settings", [KEY_TAB, KEY_O])
	_bind_keys("toggle_help", [KEY_H])
	_bind_keys("toggle_dev", [KEY_G])
	_bind_keys("toggle_fly", [KEY_F])
	_bind_keys("cycle_speed", [KEY_V])
	_bind_keys("trigger_storm", [KEY_T])
	_bind_keys("toggle_origin_debug", [KEY_F5])
	_bind_keys("toggle_voxel_lods", [KEY_L])
	_bind_keys("toggle_fullscreen", [KEY_F11])
	_bind_mouse("climb_left", MOUSE_BUTTON_LEFT)
	_bind_mouse("climb_right", MOUSE_BUTTON_RIGHT)
	_bind_mouse("rope_tighten", MOUSE_BUTTON_WHEEL_DOWN)
	_bind_mouse("rope_loosen", MOUSE_BUTTON_WHEEL_UP)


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
	camera.far = maxf(14000.0, settings.render_distance * 2.5)
	camera.rotation_order = EULER_ORDER_YXZ
	camera.current = true

	_dev_spot_light = SpotLight3D.new()
	_dev_spot_light.name = "DevGodSpotLight"
	_dev_spot_light.light_color = Color(0.96, 0.98, 1.0)
	_dev_spot_light.light_energy = 14.0
	_dev_spot_light.spot_range = 750.0
	_dev_spot_light.spot_angle = 82.0
	_dev_spot_light.spot_angle_attenuation = 0.55
	_dev_spot_light.spot_attenuation = 1.15
	_dev_spot_light.shadow_enabled = false
	_dev_spot_light.visible = false
	camera.add_child(_dev_spot_light)

	_dev_fill_light = OmniLight3D.new()
	_dev_fill_light.name = "DevGodFillLight"
	_dev_fill_light.light_color = Color(0.88, 0.94, 1.0)
	_dev_fill_light.light_energy = 2.8
	_dev_fill_light.omni_range = 160.0
	_dev_fill_light.omni_attenuation = 1.35
	_dev_fill_light.shadow_enabled = false
	_dev_fill_light.visible = false
	camera.add_child(_dev_fill_light)

	gear.setup(camera)

	rover = RoverVehicle.new()
	rover.name = "RoverVehicle"
	world.add_child(rover)
	rover.setup(world, settings.vehicle_model)
	rover.set_texture_enabled(settings.rover_texture_enabled)

	_rebuild_timer = Timer.new()
	_rebuild_timer.wait_time = 0.12
	_rebuild_timer.one_shot = true
	_rebuild_timer.timeout.connect(_on_rebuild_timeout)
	add_child(_rebuild_timer)

	if not _load_session():
		px = 0.0
		pz = world.get_mountain_z_at(px, 4.0) + 3.0
		py = world.get_surface_y_fast(px, pz, 4.0) + 0.15
		peak_air_y = py
		_sync_render_origin()
		if rover != null:
			rover.spawn_at_player(px + 4.8, py, pz + 2.4, 0.0)
	else:
		_sync_render_origin()
	_climb_ctrl.reset(py)
	_prev_px = px
	_prev_py = py
	_prev_pz = pz
	_player_speed_mps = 0.0

	world.update_streaming_chunks(px, py, true, 16, pz)
	_sync_camera_transform()
	_log_origin_status("SPAWN")
	_emit_hud_immediate()


func _sync_render_origin() -> void:
	if world == null:
		return
	var orig_delta: Vector3 = world.update_render_origin(px, py, pz)
	if orig_delta != Vector3.ZERO:
		if camera != null:
			camera.position -= orig_delta
		if rover != null:
			rover.on_origin_shifted(orig_delta)
		if gear != null:
			gear.on_origin_shifted(orig_delta)
		if atmosphere != null:
			atmosphere.on_origin_shifted(orig_delta)
		_dbg_prev_rv_valid = false


func _log_origin_status(tag: String) -> void:
	if world == null:
		return
	var rv_w: String = "(none)"
	var rv_r: String = "(none)"
	if rover != null and rover.deployed:
		rv_w = "(%.3f, %.3f, %.3f)" % [rover.pos_x, rover.pos_y, rover.pos_z]
		rv_r = "(%.3f, %.3f, %.3f)" % [rover.position.x, rover.position.y, rover.position.z]
	print("[FloatingOrigin:%s] origin=(%.0f,%.0f,%.0f) player_w=(%.3f,%.3f,%.3f) rover_w=%s rover_r=%s yaw=%.3f" % [
		tag, world.origin_x, world.origin_y, world.origin_z, px, py, pz, rv_w, rv_r, yaw
	])


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		save_session()


func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set("g_terrain_debug_mode", 0.0)
	save_session()


func _compute_stage_pos_meta(elev_y: float, b: AscentSettings.StageBounds) -> Dictionary:
	if elev_y < b.II:
		return {"idx": 0, "prog": clampf(elev_y / maxf(1.0, b.II), 0.0, 1.0)}
	elif elev_y < b.III:
		return {"idx": 1, "prog": clampf((elev_y - b.II) / maxf(1.0, b.III - b.II), 0.0, 1.0)}
	elif elev_y < b.IV:
		return {"idx": 2, "prog": clampf((elev_y - b.III) / maxf(1.0, b.IV - b.III), 0.0, 1.0)}
	else:
		return {"idx": 3, "prog": maxf(0.0, (elev_y - b.IV) / 400.0)}


func save_session() -> void:
	if world == null or settings == null:
		return
	var b: AscentSettings.StageBounds = world.get_bounds()
	var sm: Dictionary = _compute_stage_pos_meta(py, b)
	var data: Dictionary = {
		"version": 1,
		"px": px,
		"py": py,
		"pz": pz,
		"yaw": wrapf(yaw, -PI, PI),
		"pitch": pitch,
		"best_elevation": best_elevation,
		"stage_idx": int(sm["idx"]),
		"stage_progress": float(sm["prog"]),
		"in_car": in_car,
		"dev_active": dev_active,
		"dev_fly": dev_fly,
		"dev_speed_idx": dev_speed_idx,
		"rover_spawned": rover != null and rover.visible,
		"rover_x": rover.pos_x if rover != null else 0.0,
		"rover_y": rover.pos_y if rover != null else 0.0,
		"rover_z": rover.pos_z if rover != null else 0.0,
		"rover_yaw": wrapf(rover.car_yaw, -PI, PI) if rover != null else 0.0,
		"rover_headlights": rover.headlights_on if rover != null else false,
		"rover_spikes": rover.spikes_deployed if rover != null else false,
	}
	var f := FileAccess.open(SESSION_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()


func _load_session() -> bool:
	if not FileAccess.file_exists(SESSION_PATH):
		return false
	var f := FileAccess.open(SESSION_PATH, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = parsed as Dictionary
	var b: AscentSettings.StageBounds = world.get_bounds()

	px = float(d.get("px", 0.0))
	var saved_py: float = float(d.get("py", 3.5))
	var saved_pz: float = float(d.get("pz", 0.0))
	var saved_stage_idx: int = int(d.get("stage_idx", -1))
	var saved_prog: float = float(d.get("stage_progress", 0.0))

	# Preserve the exact stage the player logged off in even if stage lengths changed in an update!
	var cur_meta: Dictionary = _compute_stage_pos_meta(saved_py, b)
	var stage_remapped: bool = false
	if saved_stage_idx >= 0 and int(cur_meta["idx"]) != saved_stage_idx:
		stage_remapped = true
		match saved_stage_idx:
			0:
				py = clampf(saved_prog * b.II, 3.5, b.II - 4.0)
			1:
				py = b.II + clampf(saved_prog, 0.02, 0.98) * (b.III - b.II)
			2:
				py = b.III + clampf(saved_prog, 0.02, 0.98) * (b.IV - b.III)
			_:
				py = b.IV + maxf(12.0, saved_prog * 400.0)
	else:
		py = saved_py

	yaw = wrapf(float(d.get("yaw", 0.0)), -PI, PI)
	pitch = clampf(float(d.get("pitch", 0.12)), -1.45, 1.45)
	best_elevation = maxf(float(d.get("best_elevation", py)), py)
	dev_active = bool(d.get("dev_active", false))
	dev_fly = bool(d.get("dev_fly", false))
	dev_speed_idx = clampi(int(d.get("dev_speed_idx", 0)), 0, dev_speeds.size() - 1)

	var surf_z: float = world.get_mountain_z_at(px, py)
	if stage_remapped or is_nan(saved_pz) or absf(saved_pz - surf_z) > 220.0:
		pz = surf_z + 3.0
		if not (dev_active and dev_fly):
			py = world.get_surface_y_fast(px, pz, py) + 0.35
	else:
		pz = saved_pz
		if not (dev_active and dev_fly):
			var surf_y: float = world.get_surface_y_fast(px, pz, py)
			if py < surf_y + 0.10 or absf(surf_y - py) < 8.0:
				py = maxf(py, surf_y + 0.15)

	peak_air_y = py
	_sync_render_origin()
	var want_in_car: bool = bool(d.get("in_car", false))
	var want_rover: bool = bool(d.get("rover_spawned", false)) or want_in_car
	if want_rover and rover != null:
		var rx: float = px if (want_in_car or stage_remapped) else float(d.get("rover_x", px))
		var rz: float = pz if (want_in_car or stage_remapped) else float(d.get("rover_z", pz))
		var ry: float = py if (want_in_car or stage_remapped) else maxf(float(d.get("rover_y", py)), world.get_surface_y_fast(rx, rz, py) + 0.25)
		var ryaw: float = wrapf(float(d.get("rover_yaw", yaw)), -PI, PI)
		rover.deployed = true
		rover.visible = true
		rover.warp_to(rx, ry, rz, ryaw)
		rover.headlights_on = bool(d.get("rover_headlights", false))
		rover.spikes_deployed = bool(d.get("rover_spikes", false))
		in_car = want_in_car
		rover.occupied = in_car
		if in_car:
			rover.ignition_timer = 0.0

	_session_loaded = true
	return true


func update_settings(next: AscentSettings) -> void:
	if rover != null:
		if next.vehicle_model != settings.vehicle_model:
			rover.set_vehicle_model(next.vehicle_model)
		if next.rover_texture_enabled != settings.rover_texture_enabled:
			rover.set_texture_enabled(next.rover_texture_enabled)
	var terrain_changed: bool = (
		not is_equal_approx(next.overall_steepness, settings.overall_steepness)
		or not is_equal_approx(next.stage1_steepness, settings.stage1_steepness)
		or not is_equal_approx(next.stage2_steepness, settings.stage2_steepness)
		or not is_equal_approx(next.stage3_steepness, settings.stage3_steepness)
		or not is_equal_approx(next.stage4_steepness, settings.stage4_steepness)
		or not is_equal_approx(next.cliff_coverage, settings.cliff_coverage)
		or not is_equal_approx(next.pass_width, settings.pass_width)
		or not is_equal_approx(next.cliff_relief, settings.cliff_relief)
		or not is_equal_approx(next.stage_length_scale, settings.stage_length_scale)
		or not is_equal_approx(next.stage1_length, settings.stage1_length)
		or not is_equal_approx(next.stage2_length, settings.stage2_length)
		or not is_equal_approx(next.stage3_length, settings.stage3_length)
		or not is_equal_approx(next.stage4_length, settings.stage4_length)
		or next.terrain_seed != settings.terrain_seed
		or not is_equal_approx(next.hill_height, settings.hill_height)
		or not is_equal_approx(next.hill_scale, settings.hill_scale)
		or not is_equal_approx(next.ridge_sharpness, settings.ridge_sharpness)
		or not is_equal_approx(next.terrace_strength, settings.terrace_strength)
		or not is_equal_approx(next.surface_roughness, settings.surface_roughness)
		or not is_equal_approx(next.pass_flatness, settings.pass_flatness)
		or not is_equal_approx(next.canyon_strength, settings.canyon_strength)
		or not is_equal_approx(next.canyon_width, settings.canyon_width)
		or not is_equal_approx(next.canyon_winding, settings.canyon_winding)
		or not is_equal_approx(next.cave_frequency, settings.cave_frequency)
		or not is_equal_approx(next.stage_contrast, settings.stage_contrast)
		or not is_equal_approx(next.warp_strength, settings.warp_strength)
		or not is_equal_approx(next.biome_balance, settings.biome_balance)
		or not is_equal_approx(next.boulder_strength, settings.boulder_strength)
		or not is_equal_approx(next.bastion_height, settings.bastion_height)
		or not is_equal_approx(next.hill_variation, settings.hill_variation)
		or not is_equal_approx(next.hill_randomness, settings.hill_randomness)
		or not is_equal_approx(next.hill_spikiness, settings.hill_spikiness)
		or not is_equal_approx(next.stacked_hill_chance, settings.stacked_hill_chance)
		or not is_equal_approx(next.hill_spacing, settings.hill_spacing)
		or not is_equal_approx(next.terrain_realism, settings.terrain_realism)
		or not is_equal_approx(next.massif_architecture, settings.massif_architecture)
		or not is_equal_approx(next.cliff_headwalls, settings.cliff_headwalls)
		or not is_equal_approx(next.erosion_gullies, settings.erosion_gullies)
		or JSON.stringify(next.terrain_curves) != JSON.stringify(settings.terrain_curves)
		or JSON.stringify(next.stage_biome_mixes) != JSON.stringify(settings.stage_biome_mixes)
		or JSON.stringify(next.stage_mix_modes) != JSON.stringify(settings.stage_mix_modes)
		or JSON.stringify(next.stage_mix_smooth) != JSON.stringify(settings.stage_mix_smooth)
	)
	var render_dist_changed: bool = not is_equal_approx(next.render_distance, settings.render_distance)
	var vsync_changed: bool = next.vsync_enabled != settings.vsync_enabled

	settings = next.clone()
	settings.save_to_disk()
	AscentSettings.apply_master_volume(settings.master_volume)

	if vsync_changed:
		DisplayServer.window_set_vsync_mode(
			DisplayServer.VSYNC_ENABLED if settings.vsync_enabled else DisplayServer.VSYNC_DISABLED
		)

	if terrain_changed:
		world.update_settings(settings, false, px, py, pz)
		_rebuild_timer.start()
	elif render_dist_changed:
		world.update_settings(settings, false, px, py, pz)
		world.update_streaming_chunks(px, py, false, 10, pz)
	else:
		world.update_settings(settings, false, px, py, pz)


func _on_rebuild_timeout() -> void:
	world.rebuild_all_chunks(px, py, pz)
	if not (dev_active and dev_fly):
		left_pick.planted = false
		right_pick.planted = false
		var surf_y: float = world.get_surface_y_fast(px, pz, py)
		py = surf_y + 0.25
		vy = 0.0
		grounded = true
		peak_air_y = py
		if in_car and rover != null:
			rover.warp_to(px, py + 0.15, pz, rover.car_yaw)


func start_game() -> void:
	settings_open = false
	has_started = true
	is_active = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_emit_hud_immediate()


func set_texture_swapper_open(open: bool) -> void:
	texture_swapper_open = open


func _is_typing_in_ui() -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	var fc: Control = vp.gui_get_focus_owner()
	return fc is LineEdit or fc is TextEdit


func pause_game() -> void:
	is_active = false
	_car_thrust_pressed = false
	left_pick.held = false
	left_pick.planted = false
	right_pick.held = false
	right_pick.planted = false
	if audio != null:
		audio.update_car_engine(false, 0.0, 0.0, false, false)
	save_session()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_emit_hud_immediate()


func set_settings_open(open: bool) -> void:
	settings_open = open
	if open:
		pause_game()
	elif has_started:
		start_game()
	else:
		_emit_hud_immediate()


func set_terrain_lab_open(open: bool) -> void:
	terrain_lab_open = open
	if world != null:
		world.visible = not open
	if atmosphere != null:
		atmosphere.visible = not open
	if open:
		settings_open = true
		pause_game()
	if _inspector_panel != null:
		_inspector_panel.visible = (not open) and (terrain_debug_mode > 0)
	if _origin_debug_panel != null:
		_origin_debug_panel.visible = (not open) and _origin_debug_visible


func toggle_test_storm() -> void:
	var any_wind: bool = dev_force_storm or storm_phase == "storm" or storm_phase == "warning" or storm_strength > 0.15
	if any_wind:
		dev_force_storm = false
		storm_phase = "calm"
		storm_strength = 0.0
		storm_timer = 48.0
		badge_triggered.emit("Wind Gale: OFF")
	else:
		dev_force_storm = true
		storm_dir_x = -1.0 if storm_dir_x > 0.0 else 1.0
		storm_dir_z = 0.22
		storm_phase = "storm"
		storm_strength = 1.0
		storm_timer = 99.0
		audio.play_storm_beacon()
		badge_triggered.emit("Test Wind Gale: ON (Press T to Stop)")
	audio.update_wind(maxf(0.0, py), storm_phase, storm_timer, storm_strength)
	_emit_hud_immediate()


func toggle_chunk_debug() -> void:
	var next_vis: bool = not world.chunk_debug_visible
	world.set_chunk_debug_visible(next_vis, px, py, pz)
	badge_triggered.emit("Voxel Chunk Grid: ON (F2)" if next_vis else "Voxel Chunk Grid: OFF")
	_emit_hud_immediate()


func _ensure_inspector_hud() -> void:
	if _inspector_layer != null:
		return
	_inspector_layer = CanvasLayer.new()
	_inspector_layer.name = "TerrainInspectorHUD"
	_inspector_layer.layer = 40
	add_child(_inspector_layer)

	_inspector_panel = PanelContainer.new()
	_inspector_panel.anchor_left = 0.5
	_inspector_panel.anchor_right = 0.5
	_inspector_panel.anchor_top = 0.0
	_inspector_panel.anchor_bottom = 0.0
	_inspector_panel.offset_left = -360.0
	_inspector_panel.offset_right = 360.0
	_inspector_panel.offset_top = 12.0
	_inspector_panel.offset_bottom = 94.0
	_inspector_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.11, 0.84)
	sb.border_color = Color(0.28, 0.78, 0.96, 0.65)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 7.0
	sb.content_margin_bottom = 7.0
	_inspector_panel.add_theme_stylebox_override("panel", sb)
	_inspector_panel.visible = false
	_inspector_layer.add_child(_inspector_panel)

	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 3)
	_inspector_panel.add_child(vb)

	_inspector_title = Label.new()
	_inspector_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inspector_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inspector_title.add_theme_font_size_override("font_size", 14)
	_inspector_title.add_theme_color_override("font_color", Color(0.45, 0.92, 1.0, 1.0))
	vb.add_child(_inspector_title)

	_inspector_legend = Label.new()
	_inspector_legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inspector_legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inspector_legend.add_theme_font_size_override("font_size", 12)
	_inspector_legend.add_theme_color_override("font_color", Color(0.88, 0.92, 0.96, 0.95))
	vb.add_child(_inspector_legend)

	_inspector_probe = Label.new()
	_inspector_probe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inspector_probe.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inspector_probe.add_theme_font_size_override("font_size", 12)
	_inspector_probe.add_theme_color_override("font_color", Color(1.0, 0.92, 0.56, 0.98))
	vb.add_child(_inspector_probe)


func cycle_terrain_inspector(turn_off: bool = false) -> void:
	_ensure_inspector_hud()
	if turn_off:
		terrain_debug_mode = 0
	else:
		terrain_debug_mode = (terrain_debug_mode + 1) % 5
	RenderingServer.global_shader_parameter_set("g_terrain_debug_mode", float(terrain_debug_mode))
	_inspector_panel.visible = (terrain_debug_mode > 0) and not terrain_lab_open
	_inspector_probe_accum = 1.0

	match terrain_debug_mode:
		0:
			badge_triggered.emit("Terrain Inspector: OFF (F1)")
		1:
			_inspector_title.text = "F1 TERRAIN INSPECTOR [1/4] — KINK & FOLD DETECTOR  (F1: Next · Shift+F1: Off)"
			_inspector_legend.text = "GREEN <10° Clean  |  YELLOW 10–20° Ridge  |  RED 20–35° Sharp Kink  |  MAGENTA >35° Fold/Pinch  |  Grid = 2.25m"
			badge_triggered.emit("Terrain Inspector [1/4]: Kink & Fold Detector (F1: Cycle · Shift+F1: Off)")
		2:
			_inspector_title.text = "F1 TERRAIN INSPECTOR [2/4] — SLOPE & OVERHANG FOLD MAP  (F1: Next · Shift+F1: Off)"
			_inspector_legend.text = "GREEN Walkable  |  YELLOW Scramble  |  ORANGE Cliff  |  CYAN Vertical Lip  |  MAGENTA Overhang Fold  |  Grid = 2.25m"
			badge_triggered.emit("Terrain Inspector [2/4]: Slope & Overhang Map (F1: Cycle · Shift+F1: Off)")
		3:
			_inspector_title.text = "F1 TERRAIN INSPECTOR [3/4] — CHUNK & LOD SEAM MAP  (F1: Next · Shift+F1: Off)"
			_inspector_legend.text = "Tint = 36m LOD0 Chunk  |  YELLOW Line = 36m Chunk Seam  |  CYAN Line = 72m LOD1 Seam  |  Grid = 2.25m"
			badge_triggered.emit("Terrain Inspector [3/4]: Chunk & LOD Seam Map (F1: Cycle · Shift+F1: Off)")
		4:
			_inspector_title.text = "F1 TERRAIN INSPECTOR [4/4] — SMOOTH SDF NORMALS + VOXEL GRID  (F1: Next · Shift+F1: Off)"
			_inspector_legend.text = "RGB = Smooth SDF Normal (X=Red, Y=Green, Z=Blue)  |  Dark Grid = 2.25m Voxel Cells"
			badge_triggered.emit("Terrain Inspector [4/4]: Smooth Normals + Voxel Grid (F1: Cycle · Shift+F1: Off)")
	_update_inspector_probe()


func _ensure_origin_debug_hud() -> void:
	if _origin_debug_layer != null:
		return
	_origin_debug_layer = CanvasLayer.new()
	_origin_debug_layer.name = "OriginPrecisionDebugHUD"
	_origin_debug_layer.layer = 42
	add_child(_origin_debug_layer)

	_origin_debug_panel = PanelContainer.new()
	_origin_debug_panel.anchor_left = 1.0
	_origin_debug_panel.anchor_right = 1.0
	_origin_debug_panel.anchor_top = 0.0
	_origin_debug_panel.anchor_bottom = 0.0
	_origin_debug_panel.offset_left = -460.0
	_origin_debug_panel.offset_right = -12.0
	_origin_debug_panel.offset_top = 12.0
	_origin_debug_panel.offset_bottom = 178.0
	_origin_debug_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.06, 0.09, 0.86)
	sb.border_color = Color(0.35, 0.90, 0.65, 0.72)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	_origin_debug_panel.add_theme_stylebox_override("panel", sb)
	_origin_debug_panel.visible = false
	_origin_debug_layer.add_child(_origin_debug_panel)

	_origin_debug_label = Label.new()
	_origin_debug_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_origin_debug_label.add_theme_font_size_override("font_size", 12)
	_origin_debug_label.add_theme_color_override("font_color", Color(0.86, 0.98, 0.90, 0.98))
	_origin_debug_panel.add_child(_origin_debug_label)


func toggle_origin_debug() -> void:
	_ensure_origin_debug_hud()
	_origin_debug_visible = not _origin_debug_visible
	_origin_debug_panel.visible = _origin_debug_visible and not terrain_lab_open
	_dbg_peak_pos_mm = 0.0
	_dbg_peak_rot_deg = 0.0
	_dbg_peak_timer = 0.0
	_dbg_prev_rv_valid = false
	_log_origin_status("F5_TOGGLE")
	badge_triggered.emit("Floating-Origin & Jitter Monitor: ON (F5)" if _origin_debug_visible else "Floating-Origin & Jitter Monitor: OFF")


func _update_origin_debug_hud(dt: float) -> void:
	if not _origin_debug_visible or _origin_debug_label == null or world == null or camera == null:
		return
	var rv_pos_mm: float = 0.0
	var rv_rot_deg: float = 0.0
	var rv_max_axis: float = 0.0
	var rv_ulp_mm: float = 0.0
	var rv_state: String = "NO ROVER"
	var rv_w_txt: String = "—"
	var rv_r_txt: String = "—"
	var rv_yaw_val: float = 0.0
	if rover != null and rover.deployed:
		if _dbg_prev_rv_valid:
			rv_pos_mm = rover.position.distance_to(_dbg_prev_rv_pos) * 1000.0
			var q_cur := Quaternion(rover.basis.orthonormalized())
			var q_prv := Quaternion(_dbg_prev_rv_basis.orthonormalized())
			var dot_q: float = clampf(absf(q_cur.dot(q_prv)), 0.0, 1.0)
			rv_rot_deg = rad_to_deg(2.0 * acos(dot_q))
		_dbg_prev_rv_pos = rover.position
		_dbg_prev_rv_basis = rover.basis
		_dbg_prev_rv_valid = true
		rv_max_axis = maxf(absf(rover.position.x), maxf(absf(rover.position.y), absf(rover.position.z)))
		var exp2: float = pow(2.0, floorf(log(maxf(1.0, rv_max_axis)) / log(2.0)))
		rv_ulp_mm = (exp2 / 8388608.0) * 1000.0
		rv_w_txt = "(%.2f, %.2f, %.2f)" % [rover.pos_x, rover.pos_y, rover.pos_z]
		rv_r_txt = "(%.2f, %.2f, %.2f)" % [rover.position.x, rover.position.y, rover.position.z]
		rv_yaw_val = rover.car_yaw
		var mode_tag: String = "DRIVE" if in_car else ("CABIN" if in_car_cabin else ("FLY" if (dev_active and dev_fly) else "FOOT"))
		var phys_tag: String = "SPIKED" if rover.spikes_deployed else ("AIR" if not rover.grounded else ("MOVE" if rover.speed_mps > 0.1 else "PARK"))
		var cam_tag: String = "1P-COCKPIT" if (in_car and rover.cockpit_view) else ("3P-CHASE" if in_car else "1P-FOOT")
		rv_state = "%s · %s · %s" % [mode_tag, phys_tag, cam_tag]
	_dbg_peak_timer += dt
	if _dbg_peak_timer >= 2.0:
		_dbg_peak_timer = 0.0
		_dbg_peak_pos_mm = rv_pos_mm
		_dbg_peak_rot_deg = rv_rot_deg
	else:
		_dbg_peak_pos_mm = maxf(_dbg_peak_pos_mm, rv_pos_mm)
		_dbg_peak_rot_deg = maxf(_dbg_peak_rot_deg, rv_rot_deg)
	var cam_r: Vector3 = camera.position
	_origin_debug_label.text = (
		"F5 FLOATING-ORIGIN & JITTER MONITOR [%s]\n"
		+ "Origin (512m): (%.0f, %.0f, %.0f)\n"
		+ "Player World:  (%.2f, %.2f, %.2f)  yaw=%.3f\n"
		+ "Rover World:   %s  yaw=%.3f\n"
		+ "Rover Render:  %s  max=%.1fm (f32 ULP %.4fmm)\n"
		+ "Cam Render:    (%.2f, %.2f, %.2f)\n"
		+ "Rover Frame d: %.4fmm / %.4fdeg  (2s peak: %.4fmm / %.4fdeg)"
	) % [
		rv_state,
		world.origin_x, world.origin_y, world.origin_z,
		px, py, pz, yaw,
		rv_w_txt, rv_yaw_val,
		rv_r_txt, rv_max_axis, rv_ulp_mm,
		cam_r.x, cam_r.y, cam_r.z,
		rv_pos_mm, rv_rot_deg, _dbg_peak_pos_mm, _dbg_peak_rot_deg,
	]


func _update_inspector_probe() -> void:
	if terrain_debug_mode <= 0 or _inspector_probe == null or camera == null or world == null or world.voxel_gen == null:
		return
	var orig: Vector3 = camera.global_position + world.get_origin_vec()
	var fwd: Vector3 = -camera.global_transform.basis.z
	var hit: Dictionary = world.voxel_gen.raycast_sdf(orig, fwd, 220.0)
	if hit.is_empty():
		_inspector_probe.text = "AIM: Sky / >220m  |  Cam (%.1f, %.1f, %.1f)  — Point crosshair at terrain to inspect" % [orig.x, orig.y, orig.z]
		return
	var hp: Vector3 = hit["pos"] as Vector3
	var dist_m: float = float(hit["dist"])
	var info: Dictionary = world.voxel_gen.eval_debug_info(hp.x, hp.y, hp.z)
	var n: Vector3 = info["normal"] as Vector3
	var slope_deg: float = float(info["slope_deg"])
	var tag: String = "OVERHANG!" if bool(info["overhang"]) else ("CLIFF" if n.y < 0.42 else ("SCRAMBLE" if n.y < 0.64 else "WALK"))
	var cx36: int = int(floorf(hp.x / 36.0))
	var cy36: int = int(floorf(hp.y / 36.0))
	var cz36: int = int(floorf(hp.z / 36.0))
	_inspector_probe.text = "AIM (%.1f, %.1f, %.1f) %.1fm S%d | Slope %.1f° ny=%.2f [%s] | cm=%.2f ip=%.2f rg=%.2f cave=%.2f | Chk36(%d,%d,%d)" % [
		hp.x, hp.y, hp.z, dist_m, int(info["stage"]),
		slope_deg, n.y, tag,
		float(info["cm"]), float(info["ip"]), float(info["rg"]), float(info["cave"]),
		cx36, cy36, cz36,
	]


func toggle_voxel_lods() -> void:
	settings.voxel_lods_enabled = not settings.voxel_lods_enabled
	settings.save_to_disk()
	world.update_settings(settings, false, px, py, pz)
	badge_triggered.emit(
		"Terrain LODs: ON — 3-Tier Distance LODs (L)"
		if settings.voxel_lods_enabled
		else "Terrain LODs: OFF — Uniform Crisp Mesh (L)"
	)
	_emit_hud_immediate()


func _sync_dev_light(elev: float, b: AscentSettings.StageBounds) -> void:
	var active: bool = dev_light_on and dev_active and not in_car
	if _dev_spot_light != null:
		_dev_spot_light.visible = active
		if active:
			var night_boost: float = clampf((elev - b.III) / maxf(1.0, b.IV - b.III), 0.0, 1.0)
			_dev_spot_light.light_energy = 14.0 + night_boost * 8.0
	if _dev_fill_light != null:
		_dev_fill_light.visible = active
		if active:
			var night_boost2: float = clampf((elev - b.III) / maxf(1.0, b.IV - b.III), 0.0, 1.0)
			_dev_fill_light.light_energy = 2.8 + night_boost2 * 1.4


func cycle_current_stage_fog() -> void:
	var elev: float = maxf(0.0, py)
	var b: AscentSettings.StageBounds = world.get_bounds()
	var s1_names: Array[String] = ["30% Fog", "20% Fog", "40% Fog", "OFF"]
	var s2_names: Array[String] = ["30% Fog", "25% Fog", "40% Fog", "OFF"]
	if elev < b.II:
		settings.stage1_fog_mode = (settings.stage1_fog_mode + 1) % 4
		settings.save_to_disk()
		world.update_settings(settings, false, px, py, pz)
		badge_triggered.emit("Stage I Fog: %s" % s1_names[settings.stage1_fog_mode])
	elif elev < b.III:
		settings.stage2_fog_mode = (settings.stage2_fog_mode + 1) % 4
		settings.save_to_disk()
		world.update_settings(settings, false, px, py, pz)
		badge_triggered.emit("Stage II Fog: %s" % s2_names[settings.stage2_fog_mode])
	else:
		badge_triggered.emit("Stage III–IV has 0% Fog (Uses Sea of Clouds)")
	_emit_hud_immediate()


func warp_to_stage(stage_num: int, from_ui: bool = false) -> void:
	var clamped_stage: int = clampi(stage_num, 1, 4)
	var b: AscentSettings.StageBounds = world.get_bounds()
	var target_ys: Array[float] = [4.0, b.II + 12.0, b.III + 12.0, b.IV + 12.0]
	var wy: float = target_ys[clamped_stage - 1]
	var wz: float = world.get_mountain_z_at(px, wy) + 3.0
	py = world.get_surface_y_fast(px, wz, wy) + 0.45
	pz = wz
	_prev_px = px
	_prev_py = py
	_prev_pz = pz
	_player_speed_mps = 0.0
	vx = 0.0
	vy = 0.0
	vz = 0.0
	stamina_reset()
	health = max_health
	regen_delay = 0.0
	peak_air_y = py
	left_pick.planted = false
	right_pick.planted = false
	_climb_ctrl.reset(py)
	_rope_ctrl.reset_rope_state(rope, gear)
	_sync_render_origin()
	if in_car and rover != null:
		rover.warp_to(px, py, pz, yaw)
	_stream_lead = Vector3.ZERO
	world.update_streaming_chunks(px, py, true, 16, pz)
	save_session()
	badge_triggered.emit("Warped to Stage %d" % clamped_stage)
	if from_ui:
		settings_open = false
		start_game()
	else:
		_emit_hud_immediate()



func _exit_driver_seat(from_ui: bool = false) -> void:
	if rover == null or not in_car:
		return
	if rover.has_interior:
		var stand_p: Dictionary = rover.get_cabin_stand_position_f64()
		px = float(stand_p["x"])
		py = float(stand_p["y"])
		pz = float(stand_p["z"])
		vx = 0.0
		vy = 0.0
		vz = 0.0
		grounded = true
		standing_on_obstacle = true
		in_car = false
		in_car_cabin = true
		_in_car_doorway = false
		_doorway_t = 0.0
		_cur_eye_height = 0.78
		rover.occupied = false
		rover.cockpit_view = false
		_car_thrust_pressed = false
		_car_spike_just_pressed = false
		_car_fov_delta = 0.0
		audio.update_car_engine(false, 0.0, 0.0, false, false)
		audio.play_car_latch(false)
		badge_triggered.emit("Inside Cabin — [E] Open Doors · Walk to Wheel + [E] Drive")
		if from_ui:
			start_game()
		else:
			_emit_hud_immediate()
		return
	var exit_p: Dictionary = rover.find_safe_exit_position_f64()
	px = float(exit_p["x"])
	py = float(exit_p["y"])
	pz = float(exit_p["z"])
	_prev_px = px
	_prev_py = py
	_prev_pz = pz
	_player_speed_mps = 0.0
	vx = 0.0
	vy = 0.0
	vz = 0.0
	grounded = true
	peak_air_y = py
	in_car = false
	in_car_cabin = false
	rover.occupied = false
	_car_thrust_pressed = false
	_car_spike_just_pressed = false
	_car_fov_delta = 0.0
	pitch = clampf(pitch, -1.25, 1.25)
	audio.update_car_engine(false, 0.0, 0.0, false, false)
	audio.play_car_latch(false)
	badge_triggered.emit("Exited Snow Crawler (Press E Near Crawler to Drive)")
	if from_ui:
		start_game()
	else:
		_emit_hud_immediate()


func _enter_driver_seat(from_ui: bool = false) -> void:
	if rover == null:
		return
	if dev_fly:
		dev_fly = false
	if picks_equipped:
		_toggle_picks(0)
	left_pick.held = false
	left_pick.planted = false
	right_pick.held = false
	right_pick.planted = false
	if rope.active or rope.planting:
		_rope_ctrl.reset_rope_state(rope, gear)
	in_car = true
	in_car_cabin = false
	_in_car_doorway = false
	_doorway_t = 0.0
	rover.occupied = true
	rover.door_open_target = false
	rover.cabinet_open_target = false
	rover.rear_door_open_target = false
	yaw = rover.car_yaw
	pitch = -0.05
	_car_mouse_timer = 0.0
	_car_spike_just_pressed = false
	audio.play_car_latch(true)
	rover.start_ignition(audio)
	badge_triggered.emit("Driving Snow Crawler — Scroll: Cockpit · U: Texture · E: Stand Up")
	if from_ui:
		start_game()
	else:
		_emit_hud_immediate()


func toggle_car(from_ui: bool = false) -> void:
	if rover == null:
		return
	if in_car:
		if from_ui:
			_exit_driver_seat(true)
		return
	if not dev_active:
		badge_triggered.emit("Vehicle Spawn is Creative Mode Only (Press G for Dev Mode)")
		_emit_hud_immediate()
		return
	if dev_fly:
		dev_fly = false
	if picks_equipped:
		_toggle_picks(0)
	left_pick.held = false
	left_pick.planted = false
	right_pick.held = false
	right_pick.planted = false
	if rope.active or rope.planting:
		_rope_ctrl.reset_rope_state(rope, gear)
	rover.spawn_at_player(px, py, pz, yaw)
	rover.door_open_target = true
	var side_p: Dictionary = rover.find_safe_exit_position_f64()
	px = float(side_p["x"])
	py = float(side_p["y"])
	pz = float(side_p["z"])
	in_car_cabin = false
	_in_car_doorway = false
	_doorway_t = 0.0
	grounded = true
	peak_air_y = py
	audio.play_car_latch(true)
	badge_triggered.emit("Snow Crawler Spawned — Walk Inside & Press [E] at Wheel to Drive")
	if from_ui:
		start_game()
	else:
		_emit_hud_immediate()


func cycle_vehicle_model() -> void:
	settings.vehicle_model = (settings.vehicle_model + 1) % 3
	settings.save_to_disk()
	var label: String = VehicleMeshBuilder.get_model_label(settings.vehicle_model)
	if rover != null:
		label = rover.set_vehicle_model(settings.vehicle_model)
	badge_triggered.emit("Crawler Model: " + label)
	_emit_hud_immediate()


func toggle_rover_texture() -> void:
	var next_on: bool = not settings.terrain_texture_enabled
	settings.terrain_texture_enabled = next_on
	settings.rover_texture_enabled = next_on
	settings.save_to_disk()
	RenderingServer.global_shader_parameter_set("g_terrain_tex_enabled", 1.0 if next_on else 0.0)
	if rover != null:
		rover.set_texture_enabled(next_on)
	badge_triggered.emit("Textures: ON" if next_on else "Textures: OFF (Flat Low-Poly)")
	_emit_hud_immediate()


func toggle_poly_faces() -> void:
	var next_poly: float = 0.0 if settings.poly_faceting > 0.05 else 0.85
	settings.poly_faceting = next_poly
	settings.save_to_disk()
	RenderingServer.global_shader_parameter_set("g_poly_faceting", next_poly)
	badge_triggered.emit("Poly Faces: ON" if next_poly > 0.05 else "Poly Faces: OFF (Smooth)")
	_emit_hud_immediate()


func stamina_reset() -> void:
	left_stamina = max_stamina
	right_stamina = max_stamina
	left_swing_cd = 0.0
	right_swing_cd = 0.0


func _respawn_at_base() -> void:
	if in_car and rover != null:
		in_car = false
		in_car_cabin = false
		rover.occupied = false
		audio.update_car_engine(false, 0.0, 0.0, false, false)
	px = 0.0
	pz = world.get_mountain_z_at(px, 4.0) + 3.0
	py = world.get_surface_y_fast(px, pz, 4.0) + 0.15
	_prev_px = px
	_prev_py = py
	_prev_pz = pz
	_player_speed_mps = 0.0
	vx = 0.0
	vy = 0.0
	vz = 0.0
	health = max_health
	stamina_reset()
	regen_delay = 0.0
	peak_air_y = py
	grounded = true
	left_pick.held = false
	left_pick.planted = false
	right_pick.held = false
	right_pick.planted = false
	_climb_ctrl.reset(py)
	_rope_ctrl.reset_rope_state(rope, gear)
	_sync_render_origin()
	_stream_lead = Vector3.ZERO
	world.update_streaming_chunks(px, py, true, 16, pz)
	save_session()
	badge_triggered.emit("Critical Fall — Returned to Timberline Base (Best: %.1f m)" % best_elevation)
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
		_climb_ctrl.climb_lift_goal_y = minf(_climb_ctrl.climb_lift_goal_y, py)
		vy = minf(vy, 0.0)
	badge_triggered.emit("Ice Picks Drawn (Alternate LMB / RMB to Climb)" if picks_equipped else "Ice Picks Sheathed")


func _try_plant_pick(side_name: String, pick_obj: ClimbingGear.PickState, other_pick: ClimbingGear.PickState) -> void:
	var cd: float = left_swing_cd if side_name == "left" else right_swing_cd
	var arm_stam: float = left_stamina if side_name == "left" else right_stamina
	var other_stam: float = right_stamina if side_name == "left" else left_stamina
	var res: Dictionary = _climb_ctrl.try_plant_pick(
		side_name, pick_obj, other_pick, cd, arm_stam, other_stam,
		picks_equipped, grounded, vy, py, px, pitch, rope,
		last_climbed_side, dev_active, world, camera, gear, audio
	)
	if bool(res["need_equip"]) and not picks_equipped:
		_toggle_picks(1)
	if side_name == "left":
		left_swing_cd = float(res["swing_cd"])
		left_stamina = clampf(float(res["arm_stam"]), 0.0, max_stamina)
	else:
		right_swing_cd = float(res["swing_cd"])
		right_stamina = clampf(float(res["arm_stam"]), 0.0, max_stamina)
	if bool(res["planted_ok"]):
		last_climbed_side = str(res["last_climbed_side"])
		var s_mat: String = str(res["surface_mat"])
		if not s_mat.is_empty():
			current_surface_mat = s_mat
	var pp: float = float(res["pitch_punch"])
	if pp != 0.0:
		pitch_punch = pp
	var b_msg: String = str(res["badge"])
	if not b_msg.is_empty():
		badge_triggered.emit(b_msg)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if is_active and not settings_open and texture_swapper_open and mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			var fc_rmb: Control = get_viewport().gui_get_focus_owner()
			if fc_rmb is LineEdit or fc_rmb is TextEdit:
				fc_rmb.release_focus()
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
			return
		return

	if event is InputEventMouseMotion:
		if is_active and not settings_open and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var mm := event as InputEventMouseMotion
			var sens: float = 0.0022 * settings.mouse_sensitivity
			yaw = wrapf(yaw - mm.relative.x * sens, -PI, PI)
			pitch = clampf(pitch - mm.relative.y * sens, -1.48, 1.48)
			if in_car:
				_car_mouse_timer = 4.5
		return

	if event.is_action_pressed("toggle_fullscreen"):
		get_viewport().set_input_as_handled()
		var cur_mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
		if cur_mode == DisplayServer.WINDOW_MODE_FULLSCREEN or cur_mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return

	var focused_ctrl: Control = get_viewport().gui_get_focus_owner()
	if focused_ctrl is LineEdit or focused_ctrl is TextEdit:
		if event.is_action_pressed("ui_cancel"):
			focused_ctrl.release_focus()
			get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("toggle_settings"):
		get_viewport().set_input_as_handled()
		if terrain_lab_open:
			terrain_lab_escape.emit()
		elif settings_open:
			start_game()
		else:
			if texture_swapper_open:
				texture_swapper_toggled.emit()
			set_settings_open(true)
		return

	if event.is_action_pressed("toggle_help"):
		get_viewport().set_input_as_handled()
		help_toggled.emit()
		return

	if terrain_lab_open:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			terrain_lab_escape.emit()
		return

	if settings_open:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			set_settings_open(false)
		return

	if not is_active:
		if event.is_action_pressed("jump") or event.is_action_pressed("ui_accept") or (has_started and event.is_action_pressed("ui_cancel")):
			get_viewport().set_input_as_handled()
			start_game()
		return

	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		pause_game()
		return


func _unhandled_input(event: InputEvent) -> void:
	if not is_active or settings_open or _is_typing_in_ui():
		return

	if event.is_action_pressed("toggle_car"):
		toggle_car()
		return
	elif event.is_action_pressed("interact_vehicle"):
		if in_car:
			_exit_driver_seat()
			return
		if rover != null and rover.deployed:
			var ia: Dictionary = rover.try_interact_vehicle_f64(px, py, pz, in_car_cabin, dev_active and dev_fly)
			var act: String = str(ia["action"])
			if not act.is_empty():
				if act == "drive":
					_enter_driver_seat()
					return
				elif act == "door_open":
					audio.play_car_latch(true)
					badge_triggered.emit("Side Door Opened")
				elif act == "door_close":
					audio.play_car_latch(false)
					badge_triggered.emit("Side Door Closed")
				elif act == "cabinet_open":
					audio.play_cabinet_latch(true)
					badge_triggered.emit("Electrical Cabinet Opened")
				elif act == "cabinet_close":
					audio.play_cabinet_latch(false)
					badge_triggered.emit("Electrical Cabinet Closed")
				elif act == "rear_open":
					audio.play_car_latch(true)
					badge_triggered.emit("Rear Double Doors Opened")
				elif act == "rear_close":
					audio.play_car_latch(false)
					badge_triggered.emit("Rear Double Doors Closed")
				_emit_hud_immediate()
				return
	elif event.is_action_pressed("toggle_rover_texture"):
		toggle_rover_texture()
		return
	elif event.is_action_pressed("toggle_poly_faces"):
		toggle_poly_faces()
		return
	elif event.is_action_pressed("toggle_terrain_lab"):
		terrain_lab_toggled.emit()
		return
	elif event.is_action_pressed("toggle_texture_swapper"):
		texture_swapper_toggled.emit()
		return
	elif event.is_action_pressed("toggle_headlights"):
		if in_car and rover != null:
			var hl_on: bool = rover.toggle_headlights(audio)
			badge_triggered.emit("Crawler Headlights: ON" if hl_on else "Crawler Headlights: OFF")
			_emit_hud_immediate()
			return
		elif dev_active:
			dev_light_on = not dev_light_on
			if audio != null:
				audio.play_headlight_switch(dev_light_on)
			_sync_dev_light(maxf(0.0, py), world.get_bounds())
			badge_triggered.emit("God Mode Floodlight: ON (Z)" if dev_light_on else "God Mode Floodlight: OFF")
			_emit_hud_immediate()
			return
	elif event.is_action_pressed("toggle_chunk_debug"):
		toggle_chunk_debug()
		return
	elif event.is_action_pressed("toggle_terrain_inspector"):
		cycle_terrain_inspector(Input.is_key_pressed(KEY_SHIFT))
		return
	elif event.is_action_pressed("toggle_origin_debug"):
		toggle_origin_debug()
		return
	elif event.is_action_pressed("toggle_voxel_lods"):
		toggle_voxel_lods()
		return
	elif event.is_action_pressed("jump"):
		if in_car:
			_car_thrust_pressed = true
		else:
			jump_buffer = 0.15
	elif not in_car and event.is_action_pressed("toggle_picks"):
		_toggle_picks()
	elif event.is_action_pressed("use_rope"):
		if in_car and rover != null:
			_car_spike_just_pressed = true
		else:
			var r_act: Dictionary = _rope_ctrl.handle_rope_action(
				rope, camera, world, gear, audio, px, py, pz,
				grounded, standing_on_obstacle, storm_strength, storm_dir_x, storm_dir_z
			)
			if float(r_act["pitch_punch"]) != 0.0:
				pitch_punch = float(r_act["pitch_punch"])
			if not str(r_act["badge"]).is_empty():
				badge_triggered.emit(str(r_act["badge"]))
	elif event.is_action_pressed("rope_tighten"):
		if in_car and rover != null:
			var zm: String = rover.adjust_cam_zoom(1.0)
			if not zm.is_empty():
				badge_triggered.emit(zm)
		elif rope.active:
			var r_tight: Dictionary = _rope_ctrl.handle_scroll_tighten(
				rope, gear, audio, px, py, pz, grounded, dev_active, storm_strength, storm_dir_x, storm_dir_z
			)
			if float(r_tight["pitch_punch"]) != 0.0:
				pitch_punch = float(r_tight["pitch_punch"])
			var s_drain: float = float(r_tight["stam_drain"])
			if s_drain > 0.0:
				left_stamina = maxf(0.0, left_stamina - s_drain)
				right_stamina = maxf(0.0, right_stamina - s_drain)
			if not str(r_tight["badge"]).is_empty():
				badge_triggered.emit(str(r_tight["badge"]))
	elif event.is_action_pressed("rope_loosen"):
		if in_car and rover != null:
			var zm2: String = rover.adjust_cam_zoom(-1.0)
			if not zm2.is_empty():
				badge_triggered.emit(zm2)
		elif rope.active:
			_rope_ctrl.handle_scroll_loosen(rope, audio, px, py, pz, yaw)
	elif event.is_action_pressed("trigger_storm"):
		toggle_test_storm()
	elif event.is_action_pressed("toggle_dev"):
		dev_active = not dev_active
		if dev_active:
			health = max_health
			regen_delay = 0.0
			left_stamina = max_stamina
			right_stamina = max_stamina
			badge_triggered.emit("Dev Mode: ON (F: Fly · V: Speed · Z: Floodlight · F1: Inspector · F2: Chunks · F3: Terrain Lab · F4: Tex Lab)")
		else:
			dev_light_on = false
			badge_triggered.emit("Dev Mode: OFF")
		_sync_dev_light(maxf(0.0, py), world.get_bounds())
		_emit_hud_immediate()
	elif event is InputEventKey and _handle_stage_warp_key(event as InputEventKey):
		return
	elif dev_active:

		if event.is_action_pressed("toggle_fly"):

			dev_fly = not dev_fly
			vy = 0.0
			if dev_fly:
				in_car_cabin = false
				_in_car_doorway = false
				_doorway_t = 0.0
				standing_on_obstacle = false
				_cur_eye_height = EYE_HEIGHT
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

	if texture_swapper_open:
		return

	if not in_car and event.is_action_pressed("climb_left"):
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		left_pick.held = true
		_try_plant_pick("left", left_pick, right_pick)
	elif event.is_action_released("climb_left"):
		vy = _climb_ctrl.release_pick(left_pick, right_pick, right_stamina, py, vy)
	elif not in_car and event.is_action_pressed("climb_right"):
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		right_pick.held = true
		_try_plant_pick("right", right_pick, left_pick)
	elif event.is_action_released("climb_right"):
		vy = _climb_ctrl.release_pick(right_pick, left_pick, left_stamina, py, vy)


func _handle_stage_warp_key(kev: InputEventKey) -> bool:
	if not kev.pressed or kev.echo:
		return false
	if kev.physical_keycode == KEY_6:
		warp_to_stage(1)
		return true
	if kev.physical_keycode == KEY_7:
		warp_to_stage(2)
		return true
	if kev.physical_keycode == KEY_8:
		warp_to_stage(3)
		return true
	if kev.physical_keycode == KEY_9:
		warp_to_stage(4)
		return true
	return false


func _step_storm(dt: float, elev: float, b: AscentSettings.StageBounds) -> void:
	if dev_force_storm and not (dev_active and dev_fly):
		storm_phase = "storm"
		storm_timer = 99.0
		storm_strength += (1.0 - storm_strength) * minf(1.0, 4.0 * dt)
	elif elev > b.III + 8.0 and not (dev_active and dev_fly):
		storm_timer -= dt
		if storm_phase == "calm" and storm_timer <= 0.0:
			storm_phase = "warning"
			storm_timer = 10.0
			storm_dir_x = 1.0 if _rng.randf() < 0.5 else -1.0
			storm_dir_z = 0.18
			audio.play_storm_beacon()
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
		storm_strength += (0.0 - storm_strength) * minf(1.0, 3.5 * dt)


func _process(delta: float) -> void:
	var dt: float = minf(0.05, delta)
	time_sec += dt
	hud_accum += dt
	left_swing_cd = maxf(0.0, left_swing_cd - dt)
	right_swing_cd = maxf(0.0, right_swing_cd - dt)

	var b: AscentSettings.StageBounds = world.get_bounds()
	var elev: float = maxf(0.0, py)
	var in_range: bool = false
	var aim_anchor: bool = false
	var shelter_text: String = ""
	var rope_text: String = ""
	var climb_prompt_text: String = ""

	_climb_ctrl.begin_frame()
	_prev_px = px
	_prev_py = py
	_prev_pz = pz

	if is_active and not settings_open:
		var typing_ui: bool = _is_typing_in_ui()
		var key_turn_speed: float = 1.9
		if not typing_ui:
			if Input.is_action_pressed("turn_left"):
				yaw = wrapf(yaw + key_turn_speed * dt, -PI, PI)
			if Input.is_action_pressed("turn_right"):
				yaw = wrapf(yaw - key_turn_speed * dt, -PI, PI)

		var move_vec: Vector2 = Vector2.ZERO if typing_ui else Input.get_vector("move_left", "move_right", "move_back", "move_forward")
		var str_dir: float = move_vec.x
		var fwd: float = move_vec.y

		var fx: float = -sin(yaw)
		var fz: float = -cos(yaw)
		var rx: float = cos(yaw)
		var rz: float = -sin(yaw)
		var speed_mult: float = dev_speeds[dev_speed_idx] if dev_active else 1.0

		_step_storm(dt, elev, b)

		var r_step: Dictionary = _rope_ctrl.step_rope_timers(
			dt, rope, gear, world, audio, px, py, pz, storm_strength, storm_dir_x, storm_dir_z
		)
		if float(r_step["pitch_punch"]) != 0.0:
			pitch_punch = float(r_step["pitch_punch"])
		if not str(r_step["badge"]).is_empty():
			badge_triggered.emit(str(r_step["badge"]))

		if regen_delay > 0.0:
			regen_delay = maxf(0.0, regen_delay - dt)
		elif health < max_health:
			health = minf(max_health, health + 8.5 * dt)

		_car_mouse_timer = maxf(0.0, _car_mouse_timer - dt)

		var aim_hit: Dictionary = {} if (in_car or (dev_active and dev_fly)) else world.raycast_mountain_surface(camera, px, py, 3.6)
		var aim_anchor_dict: Dictionary = {} if (in_car or (dev_active and dev_fly)) else world.find_aimed_anchor(camera, px, py, 4.2)
		var soil_anchor_hit: Dictionary = {} if (in_car or (dev_active and dev_fly) or rope.active or not aim_anchor_dict.is_empty()) else world.raycast_mountain_surface(camera, px, py, 4.6)
		var free_soil_aimed: bool = _rope_ctrl.is_free_soil_anchor(soil_anchor_hit, b, py, world)
		in_range = not aim_hit.is_empty()
		aim_anchor = (not aim_anchor_dict.is_empty()) or (not rope.active and free_soil_aimed)

		if in_car and rover != null:
			var sp_ev: String = rover.update_spike_input(dt, (not typing_ui) and Input.is_action_pressed("use_rope"), (not typing_ui) and _car_spike_just_pressed, audio)
			_car_spike_just_pressed = false
			if sp_ev == "deployed":
				badge_triggered.emit("Bumper Ice-Spades Anchored (Press R to Release)" if rover.active_model_idx == VehicleMeshBuilder.MODEL_ARCTIC_EXPEDITION else "Ground Spikes Snapped Into Terrain (Press R to Release)")
			elif sp_ev == "retracted":
				badge_triggered.emit("Bumper Ice-Spades Retracted" if rover.active_model_idx == VehicleMeshBuilder.MODEL_ARCTIC_EXPEDITION else "Ground Spikes Popped Free")

			var prev_car_yaw: float = rover.car_yaw
			var night_factor: float = clampf((elev - b.III) / maxf(1.0, b.IV - b.III), 0.0, 1.0)
			rover.step_car(
				dt, time_sec, fwd, str_dir, (not typing_ui) and Input.is_action_pressed("sprint"),
				(not typing_ui) and _car_thrust_pressed, (not typing_ui) and Input.is_action_pressed("jump"), dev_active,
				storm_strength, storm_dir_x, storm_dir_z, world, audio, night_factor
			)
			_car_thrust_pressed = false
			px = rover.pos_x
			py = rover.pos_y
			pz = rover.pos_z
			vx = rover.vel.x
			vy = rover.vel.y
			vz = rover.vel.z
			grounded = rover.grounded
			current_surface_mat = rover.surface_mat
			peak_air_y = py
			elev = maxf(0.0, py)
			left_stamina = minf(max_stamina, left_stamina + 35.0 * dt)
			right_stamina = minf(max_stamina, right_stamina + 35.0 * dt)

			# POV cockpit camera rotates 1:1 with the vehicle & lets you look freely without snapping back!
			if rover.cockpit_view:
				yaw = wrapf(yaw + wrapf(rover.car_yaw - prev_car_yaw, -PI, PI), -PI, PI)
			elif _car_mouse_timer <= 0.0 and rover.speed_mps > 1.5:
				yaw = wrapf(lerp_angle(yaw, rover.car_yaw, minf(1.0, 0.75 * dt)), -PI, PI)

			audio.update_wind(elev, storm_phase, storm_timer, storm_strength)
			var is_cranking: bool = rover.ignition_timer > 1.05
			var eng_active: bool = not is_cranking
			var eng_fwd: float = 0.0 if (rover.ignition_timer > 0.0 or (rover.spikes_deployed and rover.grounded)) else fwd
			audio.update_car_engine(eng_active, rover.engine_rpm, eng_fwd, rover.boost_active, rover.is_thrusting, rover.engine_load, rover.cockpit_view, rover.max_speed_ratio, rover.boost_burn, rover.thruster_burn, rover.climb_strain, str_dir, rover.speed_mps)
		elif dev_active and dev_fly:
			var fly_speed: float = (45.0 if ((not typing_ui) and Input.is_action_pressed("sprint")) else 22.0) * speed_mult
			var cos_p: float = cos(pitch)
			var look_x: float = fx * cos_p
			var look_y: float = sin(pitch)
			var look_z: float = fz * cos_p
			var up_in: float = 0.0
			if not typing_ui:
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
			if rover != null and rover.deployed:
				var fly_night_f: float = clampf((elev - b.III) / maxf(1.0, b.IV - b.III), 0.0, 1.0)
				rover.step_unoccupied(dt, time_sec, storm_strength, storm_dir_x, storm_dir_z, world, audio, fly_night_f)
		else:
			var cur_ground: Dictionary = world.query_ground_at(px, py, pz)
			var ground_ny: float = float(cur_ground["ny"])
			var on_walkable: bool = standing_on_obstacle or (ground_ny >= MAX_WALK_NY)
			var on_restable: bool = grounded and (standing_on_obstacle or ground_ny >= 0.54)
			var is_crouching: bool = (not typing_ui) and Input.is_action_pressed("crouch")
			var l_active: bool = left_pick.planted and left_stamina > 0.0
			var r_active: bool = right_pick.planted and right_stamina > 0.0
			var any_pick_planted: bool = l_active or r_active

			if not any_pick_planted:
				var p_horiz: float = sqrt(maxf(0.0, 1.0 - ground_ny * ground_ny))
				current_surface_mat = world.get_surface_material_at(px, py, pz, Vector3(0.0, ground_ny, p_horiz))
				if grounded and not standing_on_obstacle and world.get_water_depth_at(px, py, pz) > 0.06:
					current_surface_mat = "water"

			var is_sheltered: bool = in_car_cabin or (false if storm_phase == "calm" else world.check_player_sheltered(px, py, pz, -storm_dir_x, -storm_dir_z))
			if storm_phase != "calm" and is_sheltered:
				shelter_text = "SHELTERED IN MOUNTAIN CAVE"

			if rope.planting:
				rope_text = "DRIVING PITON... %d%%" % int(clampf(rope.plant_progress, 0.0, 1.0) * 100.0)
			elif rope.loose:
				rope_text = "PITON FREED · SCROLL DOWN: REEL IN · UP: LET OUT (%d%%)" % int(clampf(rope.reel_scroll, 0.0, 1.0) * 100.0)
			elif rope.active:
				var dist_r: float = Vector3(px - rope.ax, py + 0.92 - rope.ay, pz - rope.az).length()
				var pull_mode: String = "R: Unclip" if dist_r <= 4.2 else ("Tap R (%d/%d): Yank Free" % [rope.tug_count, rope.tug_needed] if on_restable else "Climb Back or Reach Ledge to Retrieve")
				rope_text = "ROPE %.1fm / %.1fm · Scroll: Tighten/Slack · %s" % [dist_r, rope.belay_len, pull_mode]
			elif aim_anchor:
				if free_soil_aimed and aim_anchor_dict.is_empty():
					climb_prompt_text = "Grass / Soil Slope Aimed — Press R to Drive Anchor"
				else:
					climb_prompt_text = "Rock Fissure Aimed — Press R to Drive Piton"

			if climb_prompt_text.is_empty() and (not on_walkable or (not aim_hit.is_empty() and float((aim_hit["normal"] as Vector3).y) < MAX_WALK_NY)) and not any_pick_planted:
				climb_prompt_text = "Alternate LMB / RMB to Climb (R at Fissure = Rope)" if picks_equipped else "Steep Cliff! Press Q / 1 for Ice Picks (R at Fissure = Rope)"

			if not rope.active or rope.loose:
				rope.tension = 0.0

			var is_actively_climbing: bool = false
			if any_pick_planted:
				var c_res: Dictionary = _climb_ctrl.step_climbing(
					dt, left_pick, right_pick, l_active, r_active,
					px, py, pz, vx, vy, vz, yaw, fx, fz,
					grounded, standing_on_obstacle, on_walkable, peak_air_y,
					left_stamina, right_stamina, max_stamina, jump_buffer,
					elev, b, rope, storm_strength, storm_dir_x, storm_dir_z, is_sheltered,
					world, gear, audio
				)
				px = float(c_res["px"])
				py = float(c_res["py"])
				pz = float(c_res["pz"])
				vx = float(c_res["vx"])
				vy = float(c_res["vy"])
				vz = float(c_res["vz"])
				grounded = bool(c_res["grounded"])
				standing_on_obstacle = bool(c_res["standing_on_obstacle"])
				peak_air_y = float(c_res["peak_air_y"])
				left_stamina = float(c_res["left_stamina"])
				right_stamina = float(c_res["right_stamina"])
				jump_buffer = float(c_res["jump_buffer"])
				current_surface_mat = str(c_res["current_surface_mat"])
				is_actively_climbing = bool(c_res["is_actively_climbing"])
			else:
				_climb_ctrl.reset(py)
				var sprint: bool = Input.is_action_pressed("sprint") and not is_crouching
				var standing_on_ice: bool = (not in_car_cabin) and (current_surface_mat == "ice")
				var snow_factor: float = 0.90 if (not in_car_cabin and current_surface_mat == "snow") else 1.0
				var wade_factor: float = 0.80 if (not in_car_cabin and current_surface_mat == "water") else 1.0
				var eff_ny: float = 1.0 if (standing_on_obstacle or in_car_cabin) else ground_ny
				var slope_slow: float = (0.72 + 0.28 * eff_ny) if (grounded and not in_car_cabin) else 1.0
				var base_speed: float = (2.2 if is_crouching else (9.2 if sprint else 4.2)) * snow_factor * wade_factor * slope_slow * speed_mult
				if in_car_cabin:
					base_speed = (1.6 if is_crouching else (3.0 if sprint else 2.3)) * speed_mult
				if not grounded and rope.active and not rope.loose and rope.tension > 0.85:
					base_speed = minf(base_speed, 4.2)

				var has_move_input: bool = absf(fwd) > 0.05 or absf(str_dir) > 0.05
				var target_vx: float = (fx * fwd + rx * str_dir) * base_speed
				var target_vz: float = (fz * fwd + rz * str_dir) * base_speed

				if not grounded and rope.active and not rope.loose:
					var r_chk := Vector3(px - rope.ax, py + 0.92 - rope.ay, pz - rope.az)
					var d_chk: float = r_chk.length()
					if d_chk >= clampf(rope.belay_len, 1.5, rope.max_len) * 0.95 and d_chk > 0.001:
						var h_out := Vector2(r_chk.x, r_chk.z)
						if h_out.length_squared() > 0.0001:
							h_out = h_out.normalized()
							var out_in: float = target_vx * h_out.x + target_vz * h_out.y
							if out_in > 0.0:
								target_vx -= h_out.x * out_in
								target_vz -= h_out.y * out_in

				if storm_strength > 0.05 and not is_sheltered:
					var crouch_resist: float = 0.45 if is_crouching else 1.0
					var gale_force: float = storm_strength * 46.5 * crouch_resist
					target_vx += storm_dir_x * gale_force
					target_vz += storm_dir_z * gale_force

				if grounded:
					if in_car_cabin:
						if not has_move_input:
							vx = move_toward(vx, 0.0, 48.0 * dt)
							vz = move_toward(vz, 0.0, 48.0 * dt)
						else:
							vx += (target_vx - vx) * minf(1.0, 28.0 * dt)
							vz += (target_vz - vz) * minf(1.0, 28.0 * dt)
					else:
						var accel: float = 2.4 if standing_on_ice else 18.0
						vx += (target_vx - vx) * minf(1.0, accel * dt)
						vz += (target_vz - vz) * minf(1.0, accel * dt)
				elif has_move_input or (storm_strength > 0.05 and not is_sheltered):
					var air_accel: float = 2.8 if (rope.active and not rope.loose and rope.tension > 0.85) else 6.0
					vx += (target_vx - vx) * minf(1.0, air_accel * dt)
					vz += (target_vz - vz) * minf(1.0, air_accel * dt)
				else:
					var air_drag: float = maxf(0.0, 1.0 - 0.85 * dt)
					vx *= air_drag
					vz *= air_drag

				if on_restable:
					coyote_timer = 0.16 if on_walkable else maxf(0.0, coyote_timer - dt)
					var regen: float = (18.0 if elev > b.IV else 28.0) * (1.0 if on_walkable else 0.72)
					left_stamina = minf(max_stamina, left_stamina + regen * dt)
					right_stamina = minf(max_stamina, right_stamina + regen * dt)
				else:
					coyote_timer = maxf(0.0, coyote_timer - dt)

				if jump_buffer > 0.0:
					jump_buffer -= dt
					if coyote_timer > 0.0:
						vy = JUMP_SPEED
						grounded = false
						standing_on_obstacle = false
						coyote_timer = 0.0
						jump_buffer = 0.0
						audio.play_sound(125.0, 45.0, 0.08, 0.06)

				for _s in 2:
					px += (vx * dt) * 0.5
					pz += (vz * dt) * 0.5
				vy -= GRAVITY * dt
				if grounded and vy > 0.0:
					vy = 0.0
				py += vy * dt

				if rope.active and not rope.loose:
					var b_res: Dictionary = _rope_ctrl.apply_belay_constraint(
						dt, rope, px, py, pz, vx, vy, vz, peak_air_y, grounded, dev_active, audio
					)
					px = float(b_res["px"])
					py = float(b_res["py"])
					pz = float(b_res["pz"])
					vx = float(b_res["vx"])
					vy = float(b_res["vy"])
					vz = float(b_res["vz"])
					peak_air_y = float(b_res["peak_air_y"])
					var arrest_dmg: float = float(b_res["arrest_dmg"])
					if arrest_dmg > 0.0:
						health = maxf(0.0, health - arrest_dmg)
						regen_delay = 4.0
					if bool(b_res["impact"]):
						impact_flashed.emit()
					if not str(b_res["badge"]).is_empty():
						badge_triggered.emit(str(b_res["badge"]))
					var sg: float = float(b_res["stamina_gain"])
					if sg > 0.0:
						left_stamina = minf(max_stamina, left_stamina + sg)
						right_stamina = minf(max_stamina, right_stamina + sg)

			# Skip mountain wall pushout while inside the rover cabin so steep cliffs never eject/knock back the player!
			if not in_car_cabin:
				var wall_res: Dictionary = world.resolve_wall_spheres(px, py, pz, vx, vz, PLAYER_RADIUS, MAX_WALK_NY, any_pick_planted)
				px = float(wall_res["px"])
				py = float(wall_res["py"])
				pz = float(wall_res["pz"])
				vx = float(wall_res["vx"])
				vz = float(wall_res["vz"])

			var obstacle_support_y: float = -INF
			for o in world.get_nearby_obstacles(px, py, pz):
				var dx_o: float = px - o.x
				var dz_o: float = pz - o.z
				var dist_sq_o: float = dx_o * dx_o + dz_o * dz_o
				var min_r: float = o.radius + PLAYER_RADIUS
				if dist_sq_o < min_r * min_r:
					if py >= o.top_y - 0.45 and py <= o.top_y + 1.2:
						if o.top_y > obstacle_support_y:
							obstacle_support_y = o.top_y
					elif py < o.top_y - 0.45 and py > o.y - 2.0:
						var dist_o: float = maxf(0.001, sqrt(dist_sq_o))
						var overlap: float = min_r - dist_o
						px += (dx_o / dist_o) * overlap
						pz += (dz_o / dist_o) * overlap

			# Step unoccupied rover physics, momentum, gravity, particles & dome light flicker!
			var rv_delta := Vector3.ZERO
			if rover != null and rover.deployed:
				var foot_night_f: float = clampf((elev - b.III) / maxf(1.0, b.IV - b.III), 0.0, 1.0)
				rv_delta = rover.step_unoccupied(dt, time_sec, storm_strength, storm_dir_x, storm_dir_z, world, audio, foot_night_f)

			# Interactive vehicle exterior/roof/bumper, [E] doors & cabinet, smooth doorway ramps & airtight collision!
			var was_in_cab: bool = in_car_cabin
			if was_in_cab and rv_delta.length_squared() > 0.0:
				px += rv_delta.x
				py += rv_delta.y
				pz += rv_delta.z
			in_car_cabin = false
			_in_car_doorway = false
			_doorway_t = 0.0
			if rover != null and rover.deployed:
				var rv_radius: float = 0.24 if was_in_cab else PLAYER_RADIUS
				var rv_res: Dictionary = rover.resolve_player_on_foot_f64(
					dt, px, py, pz, Vector3(vx, vy, vz),
					fwd, Input.is_action_pressed("jump"), was_in_cab, rv_radius,
					false, is_crouching
				)
				px = float(rv_res["px"])
				py = float(rv_res["py"])
				pz = float(rv_res["pz"])
				var rvv: Vector3 = rv_res["vel"] as Vector3
				vx = rvv.x; vy = rvv.y; vz = rvv.z
				var rv_sup: float = float(rv_res["support_y"])
				if rv_sup > obstacle_support_y:
					obstacle_support_y = rv_sup
				in_car_cabin = bool(rv_res["in_cabin"])
				_in_car_doorway = bool(rv_res.get("in_doorway", false))
				_doorway_t = float(rv_res.get("doorway_t", 0.0))
				var rv_prompt: String = str(rv_res.get("prompt", ""))
				if not rv_prompt.is_empty():
					climb_prompt_text = rv_prompt

			var g_hit: Dictionary = world.query_ground_at(px, py, pz)
			var support_y: float = obstacle_support_y if ((in_car_cabin or _in_car_doorway) and obstacle_support_y > -INF) else maxf(float(g_hit["y"]), obstacle_support_y)
			var was_grounded: bool = grounded
			var landed_obstacle: bool = obstacle_support_y > -INF and obstacle_support_y >= float(g_hit["y"]) - 0.05

			if support_y > -INF and py <= support_y + 0.04 and not is_actively_climbing:
				if not was_grounded and not any_pick_planted:
					var fall_drop: float = peak_air_y - py
					if fall_drop > 9.5:
						audio.play_sound(70.0, 26.0, 0.35, 0.14, "sawtooth")
						if not dev_active:
							var fall_dmg: float = clampf((fall_drop - 9.5) * 6.5, 6.0, 110.0)
							health = maxf(0.0, health - fall_dmg)
							regen_delay = 4.0
							impact_flashed.emit()
							if health <= 0.0:
								_respawn_at_base()
								return
				py = support_y
				if not any_pick_planted:
					vy = 0.0
				grounded = true
				standing_on_obstacle = landed_obstacle
				peak_air_y = py
			elif not any_pick_planted and was_grounded and vy <= 0.0 and support_y > -INF and (py - support_y) < 0.45 and (landed_obstacle or float(g_hit["ny"]) >= MAX_WALK_NY):
				py = support_y
				vy = 0.0
				grounded = true
				standing_on_obstacle = landed_obstacle
				peak_air_y = py
			else:
				grounded = false
				standing_on_obstacle = false
				if py > peak_air_y:
					peak_air_y = py

			var horiz_speed: float = sqrt(vx * vx + vz * vz)
			if grounded and not any_pick_planted and (standing_on_obstacle or on_walkable) and horiz_speed > 1.3:
				step_timer -= dt * (horiz_speed / 6.5)
				bob_phase += dt * horiz_speed * 1.55
				if step_timer <= 0.0:
					var step_mat: String = "rock" if standing_on_obstacle else current_surface_mat
					var step_ice: bool = (step_mat == "ice") or world.get_ice_factor_at(px, py) > 0.5
					var step_snow: bool = (step_mat == "snow") or (elev > b.III and not step_ice and step_mat != "water")
					audio.play_footstep(step_ice, step_snow, horiz_speed / 11.4, step_mat)
					step_timer = 0.43

			audio.update_wind(elev, storm_phase, storm_timer, storm_strength)

		var water_prox: float = 0.0 if (dev_active and dev_fly) else world.get_water_proximity_at(px, py)
		audio.update_stream_audio(water_prox, elev, b.II)
		_bird_chirp_timer -= dt
		if _bird_chirp_timer <= 0.0:
			_bird_chirp_timer = _rng.randf_range(2.6, 6.4)
			if elev < b.II + 6.0 and storm_strength < 0.25 and not (dev_active and dev_fly):
				audio.play_bird_chirp()

		if dev_active:
			health = max_health
			regen_delay = 0.0
			left_stamina = max_stamina
			right_stamina = max_stamina

		best_elevation = maxf(best_elevation, maxf(0.0, py))
		if in_car and rover != null:
			_player_speed_mps = rover.speed_mps
		else:
			var disp := Vector3(px - _prev_px, py - _prev_py, pz - _prev_pz)
			var inst_spd: float = disp.length() / maxf(dt, 0.001)
			if inst_spd < 90.0:
				_player_speed_mps = lerpf(_player_speed_mps, inst_spd, minf(1.0, 14.0 * dt))
	else:
		_player_speed_mps = lerpf(_player_speed_mps, 0.0, minf(1.0, 10.0 * dt))

	var target_roll: float = 0.0
	if left_pick.planted and not right_pick.planted:
		target_roll = -0.045
	elif right_pick.planted and not left_pick.planted:
		target_roll = 0.045
	if _climb_ctrl.left_sliding or _climb_ctrl.right_sliding:
		target_roll += sin(time_sec * 16.0) * 0.0022
	cam_roll += (target_roll - cam_roll) * minf(1.0, 10.0 * dt)
	pitch_punch *= maxf(0.0, 1.0 - 12.0 * dt)

	var horiz_v: float = sqrt(vx * vx + vz * vz)
	var is_sprinting: bool = (not in_car) and Input.is_action_pressed("sprint") and horiz_v > 8.0
	var pull_zoom: float = -0.95 * clampf(rope.tug_anim * 4.0, 0.0, 1.0)
	var target_fov: float = settings.base_fov + (2.5 if is_sprinting else 0.0) + storm_strength * 2.0 + pull_zoom + (_car_fov_delta if in_car else 0.0)
	if absf(camera.fov - target_fov) > 0.05:
		camera.fov += (target_fov - camera.fov) * minf(1.0, 6.0 * dt)

	_sync_render_origin()
	gear.visible = not in_car
	if not in_car:
		gear.update_gear(
			dt, time_sec, left_pick, right_pick,
			_climb_ctrl.left_sliding, _climb_ctrl.right_sliding,
			left_stamina, right_stamina, rope, px, py, pz,
			world, storm_strength, storm_dir_x, storm_dir_z
		)
	_sync_dev_light(elev, b)
	var target_lead := Vector3.ZERO
	if is_active and not settings_open:
		var step_disp := Vector3(px - _prev_px, py - _prev_py, pz - _prev_pz)
		var step_vel: Vector3 = step_disp / maxf(dt, 0.001)
		if step_vel.length() > 12.0 and step_vel.length() < 650.0:
			target_lead = step_vel * 0.75
	_stream_lead = _stream_lead.lerp(target_lead, minf(1.0, 5.0 * dt))
	var chunk_budget: int = 28 if (dev_active and dev_fly) else (7 if in_car else 14)
	world.update_streaming_chunks(px, py, false, chunk_budget, pz, _stream_lead)
	_session_save_accum += dt
	if _session_save_accum >= 5.0:
		_session_save_accum = 0.0
		save_session()
	_sync_camera_transform(dt)
	_update_origin_debug_hud(dt)

	var atmo_res: Dictionary = atmosphere.update_atmosphere(
		dt, time_sec, camera, px, py, pz, elev,
		storm_strength, storm_dir_x, storm_dir_z, world.shared_materials, settings, b,
		world.get_origin_vec()
	)

	var stage_index: int = int(atmo_res["stage_index"])
	var spec: MountainAtmosphere.StageSpec = atmo_res["spec"]
	if stage_index != current_stage_idx:
		current_stage_idx = stage_index
		stage_changed.emit(stage_index, spec.sub, spec.stage_name)

	if terrain_debug_mode > 0:
		_inspector_probe_accum += dt
		if _inspector_probe_accum >= 0.10:
			_inspector_probe_accum = 0.0
			_update_inspector_probe()

	if hud_accum >= 0.045 or in_range != last_in_range or aim_anchor != last_aim_anchor:
		hud_accum = 0.0
		last_in_range = in_range
		last_aim_anchor = aim_anchor
		_emit_hud(in_range, aim_anchor, shelter_text, rope_text, climb_prompt_text, stage_index, spec.sub, spec.stage_name)


func _sync_camera_transform(dt: float = 0.016) -> void:
	if in_car and rover != null:
		var pose: Dictionary = rover.get_camera_pose(yaw, pitch, world, cam_roll, pitch_punch, dt)
		camera.position = pose["pos"] as Vector3
		camera.rotation = pose["rot"] as Vector3
		_car_fov_delta = float(pose.get("fov_delta", 0.0))
		return

	var is_flying: bool = dev_active and dev_fly
	var is_crouching: bool = Input.is_action_pressed("crouch") and not is_flying
	var crouch_offset: float = -0.45 if is_crouching else 0.0
	var any_planted: bool = left_pick.planted or right_pick.planted
	var horiz_v: float = sqrt(vx * vx + vz * vz)
	var bob_offset: float = sin(bob_phase) * 0.04 if (grounded and not is_flying and not in_car_cabin and not _in_car_doorway and not any_planted and horiz_v > 1.3) else 0.0

	var target_eye: float = EYE_HEIGHT
	if not is_flying:
		if in_car_cabin:
			target_eye = 0.78
		elif _in_car_doorway:
			target_eye = lerpf(EYE_HEIGHT, 0.78, clampf(_doorway_t * 1.4, 0.0, 1.0))
	var eye_rate: float = 18.0 if target_eye < _cur_eye_height else 10.0
	_cur_eye_height = lerpf(_cur_eye_height, target_eye, minf(1.0, eye_rate * dt))
	var cam_wx: float = px
	var cam_wy: float = py + _cur_eye_height + crouch_offset + bob_offset
	var cam_wz: float = pz
	if not is_flying and (in_car_cabin or _in_car_doorway) and rover != null and rover.has_interior:
		var m_int: Dictionary = rover._get_interior_metrics()
		var ceil_y_int: float = float(m_int["ceil_y"])
		var util_ceil_y: float = float(m_int.get("util_ceil_y", ceil_y_int))
		var util_z_start: float = float(m_int.get("util_z_start", 999.0))
		var b_rv: Basis = rover.basis
		var lp_cam: Vector3 = b_rv.inverse() * Vector3(cam_wx - rover.pos_x, cam_wy - rover.pos_y, cam_wz - rover.pos_z)
		var active_ceil: float = util_ceil_y if lp_cam.z > util_z_start else ceil_y_int
		lp_cam.y = minf(lp_cam.y, active_ceil - 0.24)
		var cam_off_rv: Vector3 = b_rv * lp_cam
		cam_wx = rover.pos_x + cam_off_rv.x
		cam_wy = rover.pos_y + cam_off_rv.y
		cam_wz = rover.pos_z + cam_off_rv.z
	if not (dev_active and dev_fly) and world != null and world.voxel_gen != null:
		var cam_sdf: float = world.voxel_gen.eval_sdf(cam_wx, cam_wy, cam_wz)
		if cam_sdf < 0.34:
			var cn: Vector3 = world.voxel_gen.eval_normal(cam_wx, cam_wy, cam_wz, 0.4)
			var push_d: float = 0.34 - cam_sdf
			cam_wx += cn.x * push_d
			cam_wy += cn.y * push_d
			cam_wz += cn.z * push_d

	var tgt_cab_roll: float = 0.0
	var tgt_cab_pitch: float = 0.0
	if not is_flying and (in_car_cabin or _in_car_doorway) and rover != null:
		var look_fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var look_right := Vector3(cos(yaw), 0.0, -sin(yaw))
		var up_rv: Vector3 = rover._car_basis.y
		var cab_blend: float = 1.0 if in_car_cabin else clampf(_doorway_t * 1.4, 0.0, 1.0)
		tgt_cab_roll = clampf(atan2(up_rv.dot(-look_right), maxf(0.15, up_rv.y)) * 0.85, -0.58, 0.58) * cab_blend
		tgt_cab_pitch = clampf(atan2(up_rv.dot(-look_fwd), maxf(0.15, up_rv.y)) * 0.65, -0.45, 0.45) * cab_blend
	_cabin_cam_roll = lerpf(_cabin_cam_roll, tgt_cab_roll, minf(1.0, 10.0 * dt))
	_cabin_cam_pitch_off = lerpf(_cabin_cam_pitch_off, tgt_cab_pitch, minf(1.0, 10.0 * dt))

	camera.position = world.to_render(cam_wx, cam_wy, cam_wz) if world != null else Vector3(cam_wx, cam_wy, cam_wz)
	camera.rotation = Vector3(pitch + pitch_punch + _cabin_cam_pitch_off, yaw, cam_roll + _cabin_cam_roll)


func _emit_hud_immediate() -> void:
	var elev: float = maxf(0.0, py)
	var info: Dictionary = atmosphere.get_stage_info(elev, world.get_bounds())
	var idx: int = int(info["index"])
	var spec: MountainAtmosphere.StageSpec = info["spec"]
	_emit_hud(last_in_range, last_aim_anchor, "", "", "", idx, spec.sub, spec.stage_name)


func _emit_hud(
	in_range: bool,
	aim_anchor: bool,
	shelter_text: String,
	rope_text: String,
	climb_prompt_text: String,
	stage_index: int,
	stage_sub: String,
	stage_name: String
) -> void:
	var b: AscentSettings.StageBounds = world.get_bounds()
	var l_planted: bool = left_pick.planted and left_stamina > 0.0
	var r_planted: bool = right_pick.planted and right_stamina > 0.0
	var not_fly: bool = not (dev_active and dev_fly)
	var show_left: bool = not_fly and (picks_equipped or l_planted or left_stamina < 99.5)
	var show_right: bool = not_fly and (picks_equipped or r_planted or right_stamina < 99.5)

	var action_prog: float = 0.0
	if rope.planting:
		action_prog = rope.plant_progress
	elif rope.loose:
		action_prog = rope.reel_scroll

	var chunk_pos: Vector2i = world.get_chunk_coords_at(px, py, pz)
	var car_near: bool = rover != null and rover.deployed and Vector3(px - rover.pos_x, py - rover.pos_y, pz - rover.pos_z).length() <= 9.0
	hud_updated.emit({
		"elevation": maxf(0.0, py),
		"best_elevation": best_elevation,
		"stage_bounds": [b.II, b.III, b.IV],
		"in_stage_one": py < b.II,
		"stage_index": stage_index,
		"stage_sub": stage_sub,
		"stage_name": stage_name,
		"stage1_fog_mode": settings.stage1_fog_mode,
		"stage2_fog_mode": settings.stage2_fog_mode,
		"health": health,
		"max_health": max_health,
		"left_stamina": left_stamina,
		"right_stamina": right_stamina,
		"show_left_stamina": show_left and not in_car,
		"show_right_stamina": show_right and not in_car,
		"left_planted": l_planted,
		"right_planted": r_planted,
		"surface_mat": current_surface_mat,
		"picks_equipped": picks_equipped,
		"rope_active": rope.active,
		"rope_planting": rope.planting,
		"rope_loose": rope.loose,
		"rope_reel_scroll": rope.reel_scroll,
		"rope_hauling": rope.hauling,
		"rope_haul_phase": rope.haul_phase,
		"rope_tugs": rope.tug_count,
		"rope_tug_needed": rope.tug_needed,
		"rope_tug_anim": rope.tug_anim,
		"rope_action_prog": action_prog,
		"rope_belay": rope.belay_len,
		"rope_tension": rope.tension,
		"in_range": in_range,
		"aim_anchor": aim_anchor,
		"storm_phase": storm_phase,
		"storm_timer": storm_timer,
		"shelter_text": shelter_text,
		"rope_text": rope_text,
		"climb_prompt_text": climb_prompt_text,
		"is_active": is_active,
		"settings_open": settings_open,
		"dev_active": dev_active,
		"dev_fly": dev_fly,
		"dev_force_storm": dev_force_storm,
		"dev_speed": int(dev_speeds[dev_speed_idx]),
		"chunk_debug": world.chunk_debug_visible,
		"chunk_x": chunk_pos.x,
		"chunk_band": chunk_pos.y,
		"in_car": in_car,
		"player_speed_mps": _player_speed_mps,
		"player_speed_kmh": int(roundf(_player_speed_mps * 3.6)),
		"car_deployed": rover.deployed if rover != null else false,
		"car_near": car_near,
		"car_speed_kmh": int(roundf(rover.speed_mps * 3.6)) if rover != null else 0,
		"car_thruster": rover.thruster_charge if rover != null else 1.0,
		"car_thrusting": rover.is_thrusting if rover != null else false,
		"car_turbo": rover.boost_active if rover != null else false,
		"car_skim": rover.skim_active if rover != null else false,
		"car_surge": (rover.surge_timer > 0.0) if rover != null else false,
		"car_spiked": rover.spikes_deployed if rover != null else false,
		"car_spike_charge": rover.spike_charge if rover != null else 0.0,
		"car_igniting": (rover.ignition_timer > 0.0) if rover != null else false,
		"car_lights": rover.headlights_on if rover != null else false,
		"vehicle_model": settings.vehicle_model,
		"terrain_texture_enabled": settings.terrain_texture_enabled,
		"rover_texture_enabled": settings.rover_texture_enabled,
		"poly_faceting": settings.poly_faceting,
		"car_airborne": (in_car and rover != null and not rover.grounded),
	})
