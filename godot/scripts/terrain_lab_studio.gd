class_name TerrainLabStudio
extends PanelContainer

signal apply_requested(next_settings: AscentSettings)
signal studio_closed(applied_settings: AscentSettings, was_modified: bool)

var _draft: AscentSettings
var _initial_snapshot: String = ""
var _stage_idx: int = 1
var _slice_mult: int = 2
var _heatmap_on: bool = false
var _spot_offset_x: float = 0.0

var _viewport_ctrl: SubViewportContainer
var _sub_vp: SubViewport
var _cam: Camera3D
var _mesh_inst: MeshInstance3D
var _preview_mat: ShaderMaterial

var _orbit_yaw: float = 0.42
var _orbit_pitch: float = 0.84
var _orbit_dist: float = 185.0
var _pivot_base: Vector3 = Vector3.ZERO
var _pan_offset: Vector3 = Vector3.ZERO
var _dragging_orbit: bool = false
var _dragging_pan: bool = false

var _stage_btns: Array[Button] = []
var _slice_lbl: Label
var _heat_btn: Button
var _status_lbl: Label
var _apply_btn: Button
var _copy_btn: Button
var _rebuild_timer: Timer
var _slider_bindings: Array[Dictionary] = []


func _init() -> void:
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_draft = AscentSettings.new()


func setup(ui_theme: Theme, initial: AscentSettings) -> void:
	theme = ui_theme
	_draft = initial.clone()
	_initial_snapshot = _draft.to_json_string()
	_build_ui()


func open_studio(current: AscentSettings, initial_stage_idx: int = 1) -> void:
	_draft = current.clone()
	_initial_snapshot = _draft.to_json_string()
	_stage_idx = clampi(initial_stage_idx, 0, 3)
	_pan_offset = Vector3.ZERO
	_sync_controls()
	visible = true
	if is_instance_valid(_sub_vp):
		_sub_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	rebuild_preview()


func close_studio(apply_changes: bool = true) -> void:
	if not visible:
		return
	visible = false
	if is_instance_valid(_sub_vp):
		_sub_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var changed: bool = (_draft.to_json_string() != _initial_snapshot)
	if apply_changes and changed:
		apply_requested.emit(_draft.clone())
	studio_closed.emit(_draft.clone(), apply_changes and changed)


func _build_ui() -> void:
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color.html("#0d1015")
	bg_sb.content_margin_left = 10
	bg_sb.content_margin_right = 10
	bg_sb.content_margin_top = 10
	bg_sb.content_margin_bottom = 10
	add_theme_stylebox_override("panel", bg_sb)

	_rebuild_timer = Timer.new()
	_rebuild_timer.wait_time = 0.08
	_rebuild_timer.one_shot = true
	_rebuild_timer.timeout.connect(rebuild_preview)
	add_child(_rebuild_timer)

	var hsplit := HSplitContainer.new()
	hsplit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hsplit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hsplit.split_offset = 620
	add_child(hsplit)

	# --- LEFT: Isolated 3D Orbital Diorama Viewport (NO trees, fog, clouds, or props!) ---
	var left_vb := VBoxContainer.new()
	left_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_vb.custom_minimum_size = Vector2(540, 0)
	left_vb.add_theme_constant_override("separation", 8)
	hsplit.add_child(left_vb)

	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 6)
	left_vb.add_child(toolbar)

	var title_lbl := Label.new()
	title_lbl.text = "TERRAIN LAB 3D"
	title_lbl.add_theme_font_size_override("font_size", 14)
	title_lbl.add_theme_color_override("font_color", Color.html("#e3a84f"))
	toolbar.add_child(title_lbl)

	_stage_btns.clear()
	var stage_names: Array[String] = ["Stage I", "Stage II", "Stage III", "Stage IV"]
	for idx in stage_names.size():
		var sb := Button.new()
		sb.text = stage_names[idx]
		sb.add_theme_font_size_override("font_size", 11)
		var captured_idx: int = idx
		sb.pressed.connect(func() -> void:
			_stage_idx = captured_idx
			_pan_offset = Vector3.ZERO
			_update_toolbar_state()
			rebuild_preview()
		)
		toolbar.add_child(sb)
		_stage_btns.append(sb)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(spacer)

	var slice_hdr := Label.new()
	slice_hdr.text = "Size:"
	slice_hdr.add_theme_font_size_override("font_size", 11)
	toolbar.add_child(slice_hdr)

	var slice_sl := HSlider.new()
	slice_sl.min_value = 1.0
	slice_sl.max_value = 10.0
	slice_sl.step = 1.0
	slice_sl.value = float(_slice_mult)
	slice_sl.custom_minimum_size = Vector2(90, 0)
	toolbar.add_child(slice_sl)

	_slice_lbl = Label.new()
	_slice_lbl.text = "%dx" % _slice_mult
	_slice_lbl.add_theme_font_size_override("font_size", 11)
	_slice_lbl.add_theme_color_override("font_color", Color.html("#d4aa6a"))
	toolbar.add_child(_slice_lbl)

	slice_sl.value_changed.connect(func(v: float) -> void:
		_slice_mult = int(roundf(v))
		_slice_lbl.text = "%dx" % _slice_mult
		_orbit_dist = clampf(165.0 * float(_slice_mult), 165.0, 1400.0)
		_schedule_rebuild()
	)

	_heat_btn = Button.new()
	_heat_btn.text = "Slope Map: OFF"
	_heat_btn.add_theme_font_size_override("font_size", 11)
	_heat_btn.pressed.connect(func() -> void:
		_heatmap_on = not _heatmap_on
		_update_toolbar_state()
		if is_instance_valid(_preview_mat):
			_preview_mat.set_shader_parameter("u_slope_heatmap", 1.0 if _heatmap_on else 0.0)
	)
	toolbar.add_child(_heat_btn)

	var spot_btn := Button.new()
	spot_btn.text = "Shift Spot"
	spot_btn.add_theme_font_size_override("font_size", 11)
	spot_btn.pressed.connect(func() -> void:
		_spot_offset_x = fmod(_spot_offset_x + 180.0, 900.0)
		_pan_offset = Vector3.ZERO
		rebuild_preview()
	)
	toolbar.add_child(spot_btn)

	var cam_btn := Button.new()
	cam_btn.text = "Reset Cam"
	cam_btn.add_theme_font_size_override("font_size", 11)
	cam_btn.pressed.connect(func() -> void:
		_orbit_yaw = 0.42
		_orbit_pitch = 0.84
		_orbit_dist = clampf(165.0 * float(_slice_mult), 165.0, 1400.0)
		_pan_offset = Vector3.ZERO
		_update_camera_transform()
	)
	toolbar.add_child(cam_btn)

	var vp_frame := PanelContainer.new()
	vp_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vp_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var vp_sb := StyleBoxFlat.new()
	vp_sb.bg_color = Color.html("#090b0f")
	vp_sb.border_color = Color.html("#5c4e3a")
	vp_sb.set_border_width_all(1)
	vp_frame.add_theme_stylebox_override("panel", vp_sb)
	left_vb.add_child(vp_frame)

	_viewport_ctrl = SubViewportContainer.new()
	_viewport_ctrl.stretch = true
	_viewport_ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_viewport_ctrl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_viewport_ctrl.mouse_filter = Control.MOUSE_FILTER_STOP
	_viewport_ctrl.gui_input.connect(_on_viewport_gui_input)
	vp_frame.add_child(_viewport_ctrl)

	_sub_vp = SubViewport.new()
	_sub_vp.own_world_3d = true
	_sub_vp.msaa_3d = Viewport.MSAA_4X
	_sub_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport_ctrl.add_child(_sub_vp)

	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color.html("#1e2b3d")
	sky_mat.sky_horizon_color = Color.html("#4a5d75")
	sky_mat.ground_bottom_color = Color.html("#131820")
	sky_mat.ground_horizon_color = Color.html("#2a3545")
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.66, 0.72, 0.80)
	env.ambient_light_energy = 0.72
	world_env.environment = env
	_sub_vp.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color.html("#ffe5c2")
	sun.light_energy = 1.42
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-28.0, 48.0, 0.0)
	_sub_vp.add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.light_color = Color.html("#86b0de")
	fill.light_energy = 0.36
	fill.shadow_enabled = false
	fill.rotation_degrees = Vector3(-22.0, -138.0, 0.0)
	_sub_vp.add_child(fill)

	_cam = Camera3D.new()
	_cam.fov = 58.0
	_cam.near = 0.5
	_cam.far = 6000.0
	_sub_vp.add_child(_cam)
	_cam.current = true

	var terrain_shader: Shader = load("res://scripts/shaders/voxel_terrain.gdshader")
	var terrain_texs: Dictionary = AscentPropMeshes.build_terrain_detail_textures()
	_preview_mat = ShaderMaterial.new()
	_preview_mat.shader = terrain_shader
	_preview_mat.set_shader_parameter("u_detail_tex", terrain_texs["detail"])
	_preview_mat.set_shader_parameter("u_normal_tex", terrain_texs["normal"])
	_preview_mat.set_shader_parameter("u_preview_no_fog", 1.0)
	_preview_mat.set_shader_parameter("u_slope_heatmap", 0.0)

	_mesh_inst = MeshInstance3D.new()
	_mesh_inst.name = "PreviewTerrainSlice"
	_mesh_inst.material_override = _preview_mat
	_sub_vp.add_child(_mesh_inst)

	_status_lbl = Label.new()
	_status_lbl.text = "Drag: Orbit  ·  Wheel: Zoom  ·  Middle-Drag: Pan"
	_status_lbl.add_theme_font_size_override("font_size", 11)
	_status_lbl.add_theme_color_override("font_color", Color.html("#cfc3ab"))
	left_vb.add_child(_status_lbl)

	# --- RIGHT: Categorized Terrain Lab Parameters ---
	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(390, 0)
	var right_sb := StyleBoxFlat.new()
	right_sb.bg_color = Color.html("#15181e")
	right_sb.border_color = Color.html("#5c4e3a")
	right_sb.set_border_width_all(1)
	right_sb.content_margin_left = 10
	right_sb.content_margin_right = 10
	right_sb.content_margin_top = 10
	right_sb.content_margin_bottom = 10
	right_panel.add_theme_stylebox_override("panel", right_sb)
	hsplit.add_child(right_panel)

	var right_vb := VBoxContainer.new()
	right_vb.add_theme_constant_override("separation", 8)
	right_panel.add_child(right_vb)

	var hdr := HBoxContainer.new()
	right_vb.add_child(hdr)
	var hdr_lbl := Label.new()
	hdr_lbl.text = "Generation Controls"
	hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_lbl.add_theme_font_size_override("font_size", 14)
	hdr_lbl.add_theme_color_override("font_color", Color.html("#d4aa6a"))
	hdr.add_child(hdr_lbl)

	var close_btn := Button.new()
	close_btn.text = "Close (Esc)"
	close_btn.add_theme_font_size_override("font_size", 11)
	close_btn.pressed.connect(func() -> void: close_studio(true))
	hdr.add_child(close_btn)

	# Quick Presets Row
	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 4)
	right_vb.add_child(preset_row)
	_add_preset_btn(preset_row, "Classic", func() -> void:
		_draft.reset_terrain_defaults()
	)
	_add_preset_btn(preset_row, "Astroneer", func() -> void:
		_draft.reset_terrain_defaults()
		_draft.poly_faceting = 0.98
		_draft.cliff_coverage = 1.25
		_draft.cliff_relief = 1.25
		_draft.terrace_strength = 0.72
		_draft.stage_contrast = 1.35
	)
	_add_preset_btn(preset_row, "Canyons", func() -> void:
		_draft.reset_terrain_defaults()
		_draft.canyon_strength = 1.35
		_draft.canyon_width = 1.15
		_draft.canyon_winding = 1.15
		_draft.cliff_coverage = 1.15
	)
	_add_preset_btn(preset_row, "Gentle Rover", func() -> void:
		_draft.reset_terrain_defaults()
		_draft.overall_steepness = 0.80
		_draft.cliff_coverage = 0.65
		_draft.pass_width = 1.45
		_draft.pass_flatness = 1.25
	)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_vb.add_child(scroll)

	var controls_vb := VBoxContainer.new()
	controls_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls_vb.add_theme_constant_override("separation", 10)
	scroll.add_child(controls_vb)

	_add_section_hdr(controls_vb, "SHAPE, POLY STYLE & SEED")
	_add_slider(controls_vb, "Overall Steepness", "overall_steepness", 0.50, 1.75, 0.05, "x")
	_add_slider(controls_vb, "Poly Faceting (Astroneer)", "poly_faceting", 0.00, 1.00, 0.05, "")
	_add_slider(controls_vb, "Stage Identity Contrast", "stage_contrast", 0.40, 2.00, 0.05, "x")

	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 6)
	controls_vb.add_child(seed_row)
	var seed_vb := VBoxContainer.new()
	seed_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_row.add_child(seed_vb)
	_add_slider(seed_vb, "Noise Seed", "terrain_seed", 1.0, 999.0, 1.0, "")
	var rnd_seed_btn := Button.new()
	rnd_seed_btn.text = "Random"
	rnd_seed_btn.add_theme_font_size_override("font_size", 11)
	rnd_seed_btn.pressed.connect(func() -> void:
		_draft.terrain_seed = randi_range(1, 999)
		_sync_controls()
		_schedule_rebuild()
	)
	seed_row.add_child(rnd_seed_btn)

	_add_section_hdr(controls_vb, "HILLS, RIDGES & NOISE")
	_add_slider(controls_vb, "Hill Height", "hill_height", 0.20, 2.20, 0.05, "x")
	_add_slider(controls_vb, "Hill Wavelength (Scale)", "hill_scale", 0.45, 2.20, 0.05, "x")
	_add_slider(controls_vb, "Ridge & Arete Sharpness", "ridge_sharpness", 0.00, 2.20, 0.05, "x")
	_add_slider(controls_vb, "Terrace / Ledge Steps", "terrace_strength", 0.00, 1.50, 0.05, "x")
	_add_slider(controls_vb, "Surface Rock Roughness", "surface_roughness", 0.00, 2.00, 0.05, "x")

	_add_section_hdr(controls_vb, "WALKABLE PATHS vs CLIFF PATCHES")
	_add_slider(controls_vb, "Steep Cliff Patch Coverage", "cliff_coverage", 0.00, 2.00, 0.05, "x")
	_add_slider(controls_vb, "Cliff Patch Prominence", "cliff_relief", 0.20, 2.20, 0.05, "x")
	_add_slider(controls_vb, "Walkable Path Width", "pass_width", 0.30, 2.40, 0.05, "x")
	_add_slider(controls_vb, "Walkable Path Flatness", "pass_flatness", 0.00, 1.50, 0.05, "x")

	_add_section_hdr(controls_vb, "CANYONS & STAGE III-IV CAVES")
	_add_slider(controls_vb, "Canyon Depth (0 = OFF)", "canyon_strength", 0.00, 2.00, 0.05, "x")
	_add_slider(controls_vb, "Canyon Width", "canyon_width", 0.40, 2.20, 0.05, "x")
	_add_slider(controls_vb, "Canyon Winding", "canyon_winding", 0.40, 2.20, 0.05, "x")
	_add_slider(controls_vb, "Cave Frequency", "cave_frequency", 0.00, 2.00, 0.05, "x")

	# Bottom Actions
	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 6)
	right_vb.add_child(act_row)

	_apply_btn = Button.new()
	_apply_btn.text = "Apply to World"
	_apply_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_btn.pressed.connect(func() -> void:
		_initial_snapshot = _draft.to_json_string()
		apply_requested.emit(_draft.clone())
		_status_lbl.text = "Applied current Terrain Lab parameters to live mountain!"
	)
	act_row.add_child(_apply_btn)

	var reset_btn := Button.new()
	reset_btn.text = "Reset"
	reset_btn.pressed.connect(func() -> void:
		_draft.reset_terrain_defaults()
		_sync_controls()
		_schedule_rebuild()
	)
	act_row.add_child(reset_btn)

	_copy_btn = Button.new()
	_copy_btn.text = "Copy JSON"
	_copy_btn.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(_draft.to_json_string())
		_status_lbl.text = "Copied Terrain Lab settings JSON to clipboard!"
	)
	act_row.add_child(_copy_btn)

	_update_toolbar_state()
	_sync_controls()


func _add_section_hdr(parent: VBoxContainer, txt: String) -> void:
	var sep := HSeparator.new()
	parent.add_child(sep)
	var lbl := Label.new()
	lbl.text = txt
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color.html("#d4aa6a"))
	parent.add_child(lbl)


func _add_preset_btn(row: HBoxContainer, label_text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = label_text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(func() -> void:
		cb.call()
		_sync_controls()
		rebuild_preview()
	)
	row.add_child(b)


func _add_slider(parent: VBoxContainer, label_text: String, prop_name: String, min_v: float, max_v: float, step_v: float, suffix: String) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	parent.add_child(vb)

	var top := HBoxContainer.new()
	vb.add_child(top)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 11)
	top.add_child(lbl)

	var val_lbl := Label.new()
	val_lbl.add_theme_font_size_override("font_size", 11)
	val_lbl.add_theme_color_override("font_color", Color.html("#d4aa6a"))
	top.add_child(val_lbl)

	var sl := HSlider.new()
	sl.min_value = min_v
	sl.max_value = max_v
	sl.step = step_v
	sl.value_changed.connect(func(v: float) -> void:
		if prop_name == "terrain_seed":
			_draft.terrain_seed = int(roundf(v))
		else:
			_draft.set(prop_name, v)
		val_lbl.text = ("%.0f%s" if is_equal_approx(step_v, roundf(step_v)) else "%.2f%s") % [v, suffix]
		if prop_name == "poly_faceting":
			RenderingServer.global_shader_parameter_set("g_poly_faceting", v)
		else:
			_schedule_rebuild()
	)
	vb.add_child(sl)

	_slider_bindings.append({
		"prop": prop_name,
		"slider": sl,
		"val_lbl": val_lbl,
		"step": step_v,
		"suffix": suffix,
	})


func _sync_controls() -> void:
	for b in _slider_bindings:
		var prop: String = str(b["prop"])
		var sl: HSlider = b["slider"]
		var lbl: Label = b["val_lbl"]
		var step_v: float = float(b["step"])
		var suffix: String = str(b["suffix"])
		var v: float = float(_draft.terrain_seed) if prop == "terrain_seed" else float(_draft.get(prop))
		sl.set_value_no_signal(v)
		lbl.text = ("%.0f%s" if is_equal_approx(step_v, roundf(step_v)) else "%.2f%s") % [v, suffix]


func _update_toolbar_state() -> void:
	for i in _stage_btns.size():
		var active: bool = (i == _stage_idx)
		_stage_btns[i].modulate = Color.html("#ffd27d") if active else Color.WHITE
	if is_instance_valid(_slice_lbl):
		_slice_lbl.text = "%dx" % _slice_mult
	if is_instance_valid(_heat_btn):
		_heat_btn.text = "Slope Map: ON" if _heatmap_on else "Slope Map: OFF"
		_heat_btn.modulate = Color.html("#8be896") if _heatmap_on else Color.WHITE


func _schedule_rebuild() -> void:
	if is_instance_valid(_rebuild_timer):
		_rebuild_timer.start()


func _on_viewport_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging_orbit = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging_pan = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_orbit_dist = maxf(45.0, _orbit_dist * 0.88)
			_update_camera_transform()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_orbit_dist = minf(2400.0, _orbit_dist * 1.14)
			_update_camera_transform()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_orbit:
			_orbit_yaw -= mm.relative.x * 0.0075
			_orbit_pitch = clampf(_orbit_pitch + mm.relative.y * 0.0075, 0.14, 1.52)
			_update_camera_transform()
		elif _dragging_pan:
			var right := Vector3(cos(_orbit_yaw), 0.0, -sin(_orbit_yaw))
			var fwd := Vector3(-sin(_orbit_yaw), 0.0, -cos(_orbit_yaw))
			var pan_scale: float = _orbit_dist * 0.0022
			_pan_offset -= right * mm.relative.x * pan_scale
			_pan_offset += fwd * mm.relative.y * pan_scale
			_pan_offset.x = clampf(_pan_offset.x, -110.0, 110.0)
			_pan_offset.z = clampf(_pan_offset.z, -110.0, 110.0)
			_update_camera_transform()


func _update_camera_transform() -> void:
	if not is_instance_valid(_cam):
		return
	var target: Vector3 = _pivot_base + _pan_offset
	var horiz: float = cos(_orbit_pitch) * _orbit_dist
	var vert: float = sin(_orbit_pitch) * _orbit_dist
	var eye := target + Vector3(sin(_orbit_yaw) * horiz, vert, cos(_orbit_yaw) * horiz)
	_cam.look_at_from_position(eye, target, Vector3.UP)


func rebuild_preview() -> Dictionary:
	var t0: int = Time.get_ticks_usec()
	var vg := AscentVoxelGen.new()
	vg.configure(_draft)
	var bounds: AscentSettings.StageBounds = vg.bounds

	RenderingServer.global_shader_parameter_set("g_stage2_y", bounds.II)
	RenderingServer.global_shader_parameter_set("g_stage3_y", bounds.III)
	RenderingServer.global_shader_parameter_set("g_stage4_y", bounds.IV)
	RenderingServer.global_shader_parameter_set("g_poly_faceting", _draft.poly_faceting)
	RenderingServer.global_shader_parameter_set("g_terrain_tex_enabled", 1.0 if _draft.terrain_texture_enabled else 0.0)

	var target_y: float = 42.0
	match _stage_idx:
		0:
			target_y = clampf(bounds.II * 0.44, 24.0, 64.0)
		1:
			target_y = bounds.II + (bounds.III - bounds.II) * 0.42
		2:
			target_y = bounds.III + (bounds.IV - bounds.III) * 0.40
		_:
			target_y = bounds.IV + 360.0

	var cx: float = _spot_offset_x
	var cy: float = target_y
	var cz: float = vg.find_surface_z_at(cx, cy)

	var target_m: float = 160.0 * float(_slice_mult)
	var lod: int = 1
	if _slice_mult >= 5:
		lod = 4
	elif _slice_mult >= 3:
		lod = 3
	elif _slice_mult >= 2:
		lod = 2
	var step: int = 1 << lod
	var xz_vox: int = clampi(int(roundf(target_m / float(step))), 40, 104)
	var y_vox: int = clampi(int(roundf(float(xz_vox) * 0.65)), 32, 68)
	var dim := Vector3i(xz_vox, y_vox, xz_vox)

	var mesher := VoxelMesherTransvoxel.new()
	mesher.transitions_enabled = false
	mesher.mesh_optimization_enabled = true
	mesher.mesh_optimization_error_threshold = 0.08
	mesher.mesh_optimization_target_ratio = 0.30
	var pad_min: int = mesher.get_minimum_padding()
	var pad_max: int = mesher.get_maximum_padding()

	var half_x: int = int(dim.x / 2)
	var half_y: int = int(dim.y / 2)
	var half_z: int = int(dim.z / 2)
	var cx_i: int = int(roundf(cx))
	var cy_i: int = int(roundf(cy))
	var cz_i: int = int(roundf(cz))

	var gen: VoxelGeneratorGraph = vg.build_voxel_generator_graph()
	var vb := VoxelBuffer.new()
	vb.create(dim.x + pad_min + pad_max, dim.y + pad_min + pad_max, dim.z + pad_min + pad_max)
	var gen_origin := Vector3i(
		cx_i - (half_x + pad_min) * step,
		cy_i - (half_y + pad_min) * step,
		cz_i - (half_z + pad_min) * step
	)
	gen.generate_block(vb, gen_origin, lod)

	var mesh: Mesh = mesher.build_mesh(vb, [])
	if is_instance_valid(_mesh_inst):
		_mesh_inst.mesh = mesh
		_mesh_inst.position = Vector3(
			float(cx_i - half_x * step),
			float(cy_i - half_y * step),
			float(cz_i - half_z * step)
		)
		_mesh_inst.scale = Vector3.ONE * float(step)

	_pivot_base = Vector3(cx, cy, cz)
	_update_camera_transform()

	var dt_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	var slice_m: int = dim.x * step
	var st_names: Array[String] = ["Stage I", "Stage II", "Stage III", "Stage IV"]
	if is_instance_valid(_status_lbl):
		_status_lbl.text = "%s (%dm elev, x=%.0fm) · %dm slice · Rebuilt in %.0fms · Drag: Rotate · Wheel: Zoom · Middle: Pan" % [
			st_names[_stage_idx], int(roundf(cy)), cx, slice_m, dt_ms
		]
	return {
		"ms": dt_ms,
		"surfs": mesh.get_surface_count() if mesh != null else 0,
	}
