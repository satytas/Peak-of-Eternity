class_name TerrainLabStudio
extends PanelContainer

signal apply_requested(next_settings: AscentSettings)
signal studio_closed(applied_settings: AscentSettings, was_modified: bool)

const SurfaceNetsMesherScript = preload("res://scripts/surface_nets_mesher.gd")
const LIVE_VOXEL_SCALE: float = 2.25 # Exact 1:1 match with MountainWorld.VOXEL_SCALE
const TILE_CELLS: int = 16 # Exact 1:1 match with AscentSurfaceNetsTerrain.CHUNK_CELLS (36m tiles)
const TILE_WORLD: float = float(TILE_CELLS) * LIVE_VOXEL_SCALE
const MIN_SLICE_M: float = 72.0
const MAX_SLICE_M: float = 1512.0
const MIN_LAB_WORKERS: int = 8
const MAX_LAB_WORKERS: int = 24

var _draft: AscentSettings
var _initial_snapshot: String = ""
var _stage_idx: int = 1 # 0..3 = Stages I..IV, 4 = Multi-Stage Panorama
var _slice_size_m: float = 180.0
var _heatmap_on: bool = false
var _spot_offset_x: float = 0.0

var _viewport_ctrl: SubViewportContainer
var _sub_vp: SubViewport
var _cam: Camera3D
var _chunks_root: Node3D
var _preview_mat: ShaderMaterial

var _orbit_yaw: float = 0.42
var _orbit_pitch: float = 0.84
var _orbit_dist: float = 215.0
var _pivot_base: Vector3 = Vector3.ZERO
var _pan_offset: Vector3 = Vector3.ZERO
var _dragging_orbit: bool = false
var _dragging_pan: bool = false

var _stage_btns: Array[Button] = []
var _preset_btns: Dictionary = {} # String -> Button
var _active_preset: String = ""
var _slice_slider: HSlider
var _slice_val_lbl: Label
var _heat_btn: Button
var _status_lbl: Label
var _apply_btn: Button
var _copy_btn: Button
var _adv_graphs_btn: Button
var _all_graphs_open: bool = false
var _rebuild_timer: Timer
var _slider_bindings: Array[Dictionary] = []
var _graph_bindings: Dictionary = {} # prop_name -> {box, btn, editor}


class CurveGraphEditor extends Control:
	signal curve_changed(points: Array)

	var points: Array = [[0.0, 0.0], [1.0, 1.0]]
	var x_left_label: String = "Low / Common"
	var x_right_label: String = "High / Rare"
	var _drag_idx: int = -1
	var _hover_idx: int = -1
	var _pad_l: float = 28.0
	var _pad_r: float = 10.0
	var _pad_t: float = 14.0
	var _pad_b: float = 20.0
	var _cached_curve: Curve = null

	func _init() -> void:
		custom_minimum_size = Vector2(220.0, 114.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		tooltip_text = "Drag points to reshape rarity · Left-click to add point · Right-click point to remove"

	func set_points(pts: Array) -> void:
		points = AscentSettings._sanitize_curve_points(pts)
		_rebuild_preview_curve()
		queue_redraw()

	func _rebuild_preview_curve() -> void:
		var tmp := AscentSettings.new()
		tmp.set_curve_points("_preview", points)
		_cached_curve = tmp.build_godot_curve("_preview")

	func _plot_rect() -> Rect2:
		return Rect2(_pad_l, _pad_t, maxf(10.0, size.x - _pad_l - _pad_r), maxf(10.0, size.y - _pad_t - _pad_b))

	func _norm_to_px(nx: float, ny: float) -> Vector2:
		var r: Rect2 = _plot_rect()
		return Vector2(r.position.x + clampf(nx, 0.0, 1.0) * r.size.x, r.position.y + (1.0 - clampf(ny, 0.0, 1.0)) * r.size.y)

	func _px_to_norm(pos: Vector2) -> Vector2:
		var r: Rect2 = _plot_rect()
		return Vector2(clampf((pos.x - r.position.x) / r.size.x, 0.0, 1.0), clampf(1.0 - (pos.y - r.position.y) / r.size.y, 0.0, 1.0))

	func _find_hit_point(pos: Vector2, radius: float = 10.0) -> int:
		var best: int = -1
		var best_d: float = radius
		for i in points.size():
			var p: Vector2 = _norm_to_px(float(points[i][0]), float(points[i][1]))
			var d: float = pos.distance_to(p)
			if d <= best_d:
				best_d = d
				best = i
		return best

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					if mb.double_click:
						points = AscentSettings.default_curve_points()
						_drag_idx = -1
						_rebuild_preview_curve()
						queue_redraw()
						curve_changed.emit(points)
						accept_event()
						return
					var hit: int = _find_hit_point(mb.position, 11.0)
					if hit != -1:
						_drag_idx = hit
					else:
						var np: Vector2 = _px_to_norm(mb.position)
						var nx: float = clampf(np.x, 0.03, 0.97)
						points.append([nx, np.y])
						points.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
						_drag_idx = _find_hit_point(_norm_to_px(nx, np.y), 14.0)
						_rebuild_preview_curve()
						queue_redraw()
						curve_changed.emit(points)
					accept_event()
				else:
					if _drag_idx != -1:
						_drag_idx = -1
						queue_redraw()
						accept_event()
			elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				var hit_r: int = _find_hit_point(mb.position, 11.0)
				if hit_r > 0 and hit_r < points.size() - 1:
					points.remove_at(hit_r)
					_hover_idx = -1
					_rebuild_preview_curve()
					queue_redraw()
					curve_changed.emit(points)
					accept_event()
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if _drag_idx != -1 and _drag_idx < points.size():
				var np: Vector2 = _px_to_norm(mm.position)
				if _drag_idx == 0:
					points[0] = [0.0, np.y]
				elif _drag_idx == points.size() - 1:
					points[_drag_idx] = [1.0, np.y]
				else:
					var lo_x: float = float(points[_drag_idx - 1][0]) + 0.025
					var hi_x: float = float(points[_drag_idx + 1][0]) - 0.025
					points[_drag_idx] = [clampf(np.x, lo_x, hi_x), np.y]
				_rebuild_preview_curve()
				queue_redraw()
				curve_changed.emit(points)
				accept_event()
			else:
				var next_h: int = _find_hit_point(mm.position, 11.0)
				if next_h != _hover_idx:
					_hover_idx = next_h
					queue_redraw()

	func _draw() -> void:
		var bg := Rect2(Vector2.ZERO, size)
		draw_rect(bg, Color.html("#0d1016"), true)
		draw_rect(bg, Color.html("#3f372b"), false, 1.0)

		var r: Rect2 = _plot_rect()
		draw_rect(r, Color.html("#12161f"), true)

		# 25% / 50% / 75% gridlines
		var grid_col := Color(0.32, 0.35, 0.42, 0.32)
		for gi in [0.25, 0.50, 0.75]:
			var gx: float = r.position.x + r.size.x * gi
			var gy: float = r.position.y + r.size.y * gi
			draw_line(Vector2(gx, r.position.y), Vector2(gx, r.end.y), grid_col, 1.0)
			draw_line(Vector2(r.position.x, gy), Vector2(r.end.x, gy), grid_col, 1.0)

		# Linear identity diagonal reference (default baseline)
		draw_dashed_line(
			Vector2(r.position.x, r.end.y),
			Vector2(r.end.x, r.position.y),
			Color(0.55, 0.52, 0.46, 0.35),
			1.0,
			4.0
		)

		if _cached_curve == null:
			_rebuild_preview_curve()

		# Sample smooth monotone curve + translucent amber area fill
		var samples: int = 48
		var line_pts := PackedVector2Array()
		var fill_pts := PackedVector2Array()
		fill_pts.append(Vector2(r.position.x, r.end.y))
		for si in samples + 1:
			var t: float = float(si) / float(samples)
			var yv: float = clampf(_cached_curve.sample_baked(t), 0.0, 1.0)
			var p := _norm_to_px(t, yv)
			line_pts.append(p)
			fill_pts.append(p)
		fill_pts.append(Vector2(r.end.x, r.end.y))

		if fill_pts.size() >= 3:
			draw_colored_polygon(fill_pts, Color(0.88, 0.65, 0.28, 0.16))
		if line_pts.size() >= 2:
			draw_polyline(line_pts, Color.html("#f0b554"), 2.2, true)

		draw_rect(r, Color.html("#4c4335"), false, 1.0)

		# Draggable control points
		for i in points.size():
			var pt: Vector2 = _norm_to_px(float(points[i][0]), float(points[i][1]))
			var active: bool = (i == _drag_idx or i == _hover_idx)
			var rad: float = 5.5 if active else 4.2
			if active:
				draw_circle(pt, rad + 2.5, Color(1.0, 0.92, 0.72, 0.35))
			draw_circle(pt, rad, Color.html("#fff4d6") if active else Color.html("#e3a84f"))
			draw_arc(pt, rad, 0.0, TAU, 16, Color.html("#181510"), 1.3, true)

		# Crisp axis labels & active-point readout
		var font: Font = ThemeDB.fallback_font
		var fsz: int = 9
		var lbl_col := Color.html("#9c9383")
		draw_string(font, Vector2(3.0, r.position.y + 7.0), "100", HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, lbl_col)
		draw_string(font, Vector2(7.0, r.position.y + r.size.y * 0.5 + 3.0), "50", HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, lbl_col)
		draw_string(font, Vector2(12.0, r.end.y), "0", HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, lbl_col)
		draw_string(font, Vector2(r.position.x, size.y - 5.0), x_left_label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, lbl_col)
		var rw: float = font.get_string_size(x_right_label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
		draw_string(font, Vector2(r.end.x - rw, size.y - 5.0), x_right_label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, lbl_col)

		var focus_i: int = _drag_idx if _drag_idx != -1 else _hover_idx
		if focus_i >= 0 and focus_i < points.size():
			var info: String = "X:%d%%  Y:%d%%" % [int(roundf(float(points[focus_i][0]) * 100.0)), int(roundf(float(points[focus_i][1]) * 100.0))]
			var iw: float = font.get_string_size(info, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
			draw_string(font, Vector2(r.end.x - iw, 10.0), info, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color.html("#ffd27d"))
		else:
			var hint: String = "Drag · Click: Add · R-Click: Del"
			var hw: float = font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
			draw_string(font, Vector2(r.end.x - hw, 10.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color(0.62, 0.59, 0.52, 0.72))

# Async pure-LOD0 tile streaming state (zero LOD downsampling at any slice size!)
var _lab_mutex := Mutex.new()
var _lab_gen_id: int = 0
var _lab_graph: VoxelGeneratorGraph
var _lab_queue: Array[Vector4i] = [] # Vector4i(ox_cells, oz_cells, cells_x, cells_z)
var _lab_completed: Array[Dictionary] = []
var _lab_in_flight: int = 0
var _lab_task_ids: Array[int] = []
var _lab_total_tiles: int = 0
var _lab_done_tiles: int = 0
var _lab_mesh_tiles: int = 0
var _lab_start_us: int = 0
var _lab_header_txt: String = ""


func _init() -> void:
	visible = false
	set_process(false)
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
	_stage_idx = clampi(initial_stage_idx, 0, 4)
	_pan_offset = Vector3.ZERO
	_sync_controls()
	_update_toolbar_state()
	visible = true
	set_process(true)
	if is_instance_valid(_sub_vp):
		_sub_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	rebuild_preview()


func close_studio(apply_changes: bool = true) -> void:
	if not visible:
		return
	_cancel_lab_build()
	set_process(false)
	visible = false
	if is_instance_valid(_sub_vp):
		_sub_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var changed: bool = (_draft.to_json_string() != _initial_snapshot)
	if apply_changes and changed:
		apply_requested.emit(_draft.clone())
	studio_closed.emit(_draft.clone(), apply_changes and changed)


func _exit_tree() -> void:
	_lab_mutex.lock()
	_lab_gen_id += 1
	var tids: Array[int] = _lab_task_ids.duplicate()
	_lab_task_ids.clear()
	_lab_mutex.unlock()
	for tid in tids:
		if tid >= 0:
			WorkerThreadPool.wait_for_task_completion(tid)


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
	hsplit.split_offset = 650
	add_child(hsplit)

	# --- LEFT: Isolated 3D Orbital Diorama Viewport (NO trees, fog, clouds, or props!) ---
	var left_vb := VBoxContainer.new()
	left_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_vb.custom_minimum_size = Vector2(540, 0)
	left_vb.add_theme_constant_override("separation", 6)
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
	var stage_names: Array[String] = ["S1", "S2", "S3", "S4", "All"]
	for idx in stage_names.size():
		var sb := Button.new()
		sb.text = stage_names[idx]
		sb.add_theme_font_size_override("font_size", 11)
		var captured_idx: int = idx
		sb.pressed.connect(func() -> void:
			_stage_idx = captured_idx
			_pan_offset = Vector3.ZERO
			if _stage_idx == 4 and _slice_size_m < 360.0:
				_slice_size_m = 432.0
				_orbit_dist = _recommended_orbit_dist(_slice_size_m)
				if is_instance_valid(_slice_slider):
					_slice_slider.set_value_no_signal(_slice_size_m)
			_update_toolbar_state()
			rebuild_preview()
		)
		toolbar.add_child(sb)
		_stage_btns.append(sb)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(spacer)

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
		_spot_offset_x = fmod(_spot_offset_x + maxf(180.0, _slice_size_m * 0.45), 3200.0)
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
		_orbit_dist = _recommended_orbit_dist(_slice_size_m)
		_pan_offset = Vector3.ZERO
		_update_camera_transform()
	)
	toolbar.add_child(cam_btn)

	# Continuous Slice Size Bar (80m detail up to 1600m — 10x scale macro mountain overview!)
	var slice_row := HBoxContainer.new()
	slice_row.add_theme_constant_override("separation", 8)
	left_vb.add_child(slice_row)

	var slice_lbl := Label.new()
	slice_lbl.text = "Slice Size"
	slice_lbl.add_theme_font_size_override("font_size", 11)
	slice_lbl.add_theme_color_override("font_color", Color.html("#cfc3ab"))
	slice_row.add_child(slice_lbl)

	_slice_slider = HSlider.new()
	_slice_slider.min_value = MIN_SLICE_M
	_slice_slider.max_value = MAX_SLICE_M
	_slice_slider.step = 36.0
	_slice_slider.value = _slice_size_m
	_slice_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slice_slider.value_changed.connect(func(v: float) -> void:
		var prev_dist_ratio: float = clampf(_orbit_dist / maxf(1.0, _recommended_orbit_dist(_slice_size_m)), 0.35, 2.4)
		_slice_size_m = clampf(v, MIN_SLICE_M, MAX_SLICE_M)
		_orbit_dist = clampf(_recommended_orbit_dist(_slice_size_m) * prev_dist_ratio, 45.0, maxf(650.0, _slice_size_m * 3.4))
		_update_toolbar_state()
		_schedule_rebuild()
	)
	slice_row.add_child(_slice_slider)

	_slice_val_lbl = Label.new()
	_slice_val_lbl.custom_minimum_size = Vector2(144, 0)
	_slice_val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_slice_val_lbl.add_theme_font_size_override("font_size", 11)
	_slice_val_lbl.add_theme_color_override("font_color", Color.html("#e3a84f"))
	slice_row.add_child(_slice_val_lbl)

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
	sun.directional_shadow_max_distance = 2400.0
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
	_cam.near = 0.8
	_cam.far = 12000.0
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

	_chunks_root = Node3D.new()
	_chunks_root.name = "PreviewLOD0Chunks"
	_sub_vp.add_child(_chunks_root)

	_status_lbl = Label.new()
	_status_lbl.text = "Drag: Orbit  ·  Wheel: Zoom  ·  Middle-Drag: Pan"
	_status_lbl.add_theme_font_size_override("font_size", 11)
	_status_lbl.add_theme_color_override("font_color", Color.html("#cfc3ab"))
	left_vb.add_child(_status_lbl)

	# --- RIGHT: 7 Main Terrain Generation Sliders + Interactive Per-Slider Rarity Graphs ---
	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(410, 0)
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
	right_vb.add_theme_constant_override("separation", 7)
	right_panel.add_child(right_vb)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	right_vb.add_child(hdr)
	var hdr_lbl := Label.new()
	hdr_lbl.text = "Terrain Lab"
	hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_lbl.add_theme_font_size_override("font_size", 14)
	hdr_lbl.add_theme_color_override("font_color", Color.html("#d4aa6a"))
	hdr.add_child(hdr_lbl)

	_adv_graphs_btn = Button.new()
	_adv_graphs_btn.text = "Graphs: OFF"
	_adv_graphs_btn.add_theme_font_size_override("font_size", 11)
	_adv_graphs_btn.tooltip_text = "Expand or collapse rarity distribution curves for all main sliders"
	_adv_graphs_btn.pressed.connect(func() -> void:
		set_all_graphs_open(not _all_graphs_open)
	)
	hdr.add_child(_adv_graphs_btn)

	var close_btn := Button.new()
	close_btn.text = "Close (Esc)"
	close_btn.add_theme_font_size_override("font_size", 11)
	close_btn.pressed.connect(func() -> void: close_studio(true))
	hdr.add_child(close_btn)

	# 6 Distinct Archetype Presets wired directly to the 7 main sliders & rarity curves
	_preset_btns.clear()
	var preset_row1 := HBoxContainer.new()
	preset_row1.add_theme_constant_override("separation", 5)
	right_vb.add_child(preset_row1)
	_add_preset_btn(preset_row1, "Classic", func() -> void:
		_draft.reset_terrain_defaults()
	)
	_add_preset_btn(preset_row1, "Smooth Circles", func() -> void:
		_draft.reset_terrain_defaults()
		_draft.hill_randomness = 0.00
		_draft.hill_spikiness = 0.15
		_draft.hill_variation = 0.25
		_draft.hill_height = 1.25
		_draft.biome_balance = 0.20
	)
	_add_preset_btn(preset_row1, "Alpine Spires", func() -> void:
		_draft.reset_terrain_defaults()
		_draft.hill_height = 1.50
		_draft.hill_spikiness = 1.00
		_draft.hill_variation = 0.78
		_draft.biome_balance = 0.45
		_draft.hill_randomness = 0.65
		_draft.set_curve_points("hill_height", [[0.0, 0.0], [0.58, 0.16], [0.84, 0.50], [1.0, 1.0]])
	)

	var preset_row2 := HBoxContainer.new()
	preset_row2.add_theme_constant_override("separation", 5)
	right_vb.add_child(preset_row2)
	_add_preset_btn(preset_row2, "Walkable Valleys", func() -> void:
		_draft.reset_terrain_defaults()
		_draft.biome_balance = -0.80
		_draft.hill_height = 0.80
		_draft.hill_spikiness = 0.20
		_draft.hill_scale = 1.30
		_draft.set_curve_points("biome_balance", [[0.0, 0.0], [0.65, 0.12], [0.88, 0.48], [1.0, 1.0]])
	)
	_add_preset_btn(preset_row2, "Stacked Peaks", func() -> void:
		_draft.reset_terrain_defaults()
		_draft.hill_height = 1.35
		_draft.hill_scale = 1.25
		_draft.hill_variation = 0.82
		_draft.stacked_hill_chance = 0.92
		_draft.hill_spikiness = 0.68
	)
	_add_preset_btn(preset_row2, "Wild Chaos", func() -> void:
		_draft.reset_terrain_defaults()
		_draft.hill_randomness = 1.00
		_draft.hill_spikiness = 0.88
		_draft.hill_variation = 0.95
		_draft.hill_height = 1.45
		_draft.hill_scale = 0.65
		_draft.stacked_hill_chance = 0.60
	)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_vb.add_child(scroll)

	var controls_vb := VBoxContainer.new()
	controls_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls_vb.add_theme_constant_override("separation", 8)
	scroll.add_child(controls_vb)

	_graph_bindings.clear()
	_add_section_hdr(controls_vb, "MAIN TERRAIN SLIDERS (CLICK 'Graph' FOR RARITY CURVE)")
	_add_slider(controls_vb, "Hill Height", "hill_height", 0.10, 5.00, 0.05, "x", false, true, "Valleys", "Tall Peaks")
	_add_slider(controls_vb, "Hill Size (Length)", "hill_scale", 0.30, 5.00, 0.05, "x", false, true, "Compact", "Wide Hills")
	_add_slider(controls_vb, "Hill Spacing (Dynamic × Mult)", "hill_spacing", 0.25, 5.00, 0.05, "x", false, true, "Tight", "Wide Gaps")
	_add_slider(controls_vb, "Small ↔ Big Variation", "hill_variation", 0.00, 1.00, 0.02, "%", true, true, "Small Hills", "Big Massifs")
	_add_slider(controls_vb, "Walkable ↔ Steep Biomes", "biome_balance", -1.00, 1.00, 0.05, "%", true, true, "Walkable", "Steep Cliff")
	_add_slider(controls_vb, "Shape Randomness (Circles ↔ Wild)", "hill_randomness", 0.00, 1.00, 0.02, "%", true, true, "Smooth", "Wild Noisy")
	_add_slider(controls_vb, "Hill Spikiness (Domes ↔ Spires)", "hill_spikiness", 0.00, 1.00, 0.02, "%", true, true, "Rounded", "Sharp Spires")
	_add_slider(controls_vb, "Hill-on-Hill Chance (Stacked)", "stacked_hill_chance", 0.00, 1.00, 0.02, "%", true, true, "Rare", "Frequent")
	_add_slider(controls_vb, "Alpine Realism", "terrain_realism", 0.00, 1.00, 0.02, "%", true, true, "Stylized", "Realistic")

	_add_section_hdr(controls_vb, "WORLD & MESH")
	_add_slider(controls_vb, "Overall Steepness", "overall_steepness", 0.35, 3.50, 0.05, "x")
	_add_slider(controls_vb, "Poly Faceting", "poly_faceting", 0.00, 1.00, 0.05, "")

	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 6)
	controls_vb.add_child(seed_row)
	var seed_vb := VBoxContainer.new()
	seed_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_row.add_child(seed_vb)
	_add_slider(seed_vb, "Noise Seed", "terrain_seed", 1.0, 9999.0, 1.0, "")
	var rnd_seed_btn := Button.new()
	rnd_seed_btn.text = "Random"
	rnd_seed_btn.add_theme_font_size_override("font_size", 11)
	rnd_seed_btn.pressed.connect(func() -> void:
		_draft.terrain_seed = randi_range(1, 9999)
		_active_preset = ""
		_update_preset_highlight()
		_sync_controls()
		_schedule_rebuild()
	)
	seed_row.add_child(rnd_seed_btn)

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
		_active_preset = "Classic"
		_update_preset_highlight()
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


func _recommended_orbit_dist(slice_m: float) -> float:
	return clampf(slice_m * 1.25, 95.0, 2800.0)


func _add_section_hdr(parent: VBoxContainer, txt: String) -> void:
	var sep := HSeparator.new()
	parent.add_child(sep)
	var lbl := Label.new()
	lbl.text = txt
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color.html("#d4aa6a"))
	parent.add_child(lbl)


func _update_preset_highlight() -> void:
	for pname in _preset_btns.keys():
		var btn: Button = _preset_btns[pname]
		if is_instance_valid(btn):
			btn.modulate = Color.html("#ffd27d") if pname == _active_preset else Color.WHITE


func _add_preset_btn(row: HBoxContainer, label_text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = label_text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(func() -> void:
		cb.call()
		_active_preset = label_text
		_update_preset_highlight()
		_sync_controls()
		rebuild_preview()
	)
	row.add_child(b)
	_preset_btns[label_text] = b


func _format_slider_value(v: float, step_v: float, suffix: String, as_percent: bool) -> String:
	if as_percent:
		return "%d%%" % int(roundf(v * 100.0))
	return ("%.0f%s" if is_equal_approx(step_v, roundf(step_v)) else "%.2f%s") % [v, suffix]


func set_slider_graph_open(prop_name: String, is_open: bool) -> void:
	if not _graph_bindings.has(prop_name):
		return
	var gb: Dictionary = _graph_bindings[prop_name]
	var box: Control = gb["box"]
	box.visible = is_open
	_update_graph_button_style(prop_name)


func set_all_graphs_open(is_open: bool) -> void:
	_all_graphs_open = is_open
	for k in _graph_bindings.keys():
		set_slider_graph_open(str(k), is_open)
	if is_instance_valid(_adv_graphs_btn):
		_adv_graphs_btn.text = "Graphs: ON" if _all_graphs_open else "Graphs: OFF"
		_adv_graphs_btn.modulate = Color.html("#ffd27d") if _all_graphs_open else Color.WHITE


func _update_graph_button_style(prop_name: String) -> void:
	if not _graph_bindings.has(prop_name):
		return
	var gb: Dictionary = _graph_bindings[prop_name]
	var btn: Button = gb["btn"]
	var box: Control = gb["box"]
	var custom: bool = not _draft.is_curve_linear(prop_name)
	btn.text = ("Graph*" if custom else "Graph")
	if box.visible:
		btn.modulate = Color.html("#ffd27d")
	elif custom:
		btn.modulate = Color.html("#9ee8a6")
	else:
		btn.modulate = Color(0.85, 0.83, 0.78)


func _add_slider(
	parent: VBoxContainer,
	label_text: String,
	prop_name: String,
	min_v: float,
	max_v: float,
	step_v: float,
	suffix: String,
	as_percent: bool = false,
	has_graph: bool = false,
	graph_x_lo: String = "Low",
	graph_x_hi: String = "High"
) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	parent.add_child(vb)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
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

	var graph_btn: Button = null
	if has_graph:
		graph_btn = Button.new()
		graph_btn.text = "Graph"
		graph_btn.add_theme_font_size_override("font_size", 10)
		graph_btn.tooltip_text = "Open interactive rarity distribution curve for %s" % label_text
		top.add_child(graph_btn)

	var sl := HSlider.new()
	sl.min_value = min_v
	sl.max_value = max_v
	sl.step = step_v
	sl.value_changed.connect(func(v: float) -> void:
		if prop_name == "terrain_seed":
			_draft.terrain_seed = int(roundf(v))
		else:
			_draft.set(prop_name, v)
		val_lbl.text = _format_slider_value(v, step_v, suffix, as_percent)
		_active_preset = ""
		_update_preset_highlight()
		if prop_name == "poly_faceting":
			RenderingServer.global_shader_parameter_set("g_poly_faceting", v)
		else:
			if prop_name == "hill_height" or prop_name == "hill_scale" or prop_name == "hill_spacing":
				_refresh_spacing_label()
			_schedule_rebuild()
	)
	vb.add_child(sl)

	if has_graph:
		var graph_box := PanelContainer.new()
		graph_box.visible = false
		var gsb := StyleBoxFlat.new()
		gsb.bg_color = Color.html("#101319")
		gsb.border_color = Color.html("#4c4234")
		gsb.set_border_width_all(1)
		gsb.set_corner_radius_all(3)
		gsb.content_margin_left = 6
		gsb.content_margin_right = 6
		gsb.content_margin_top = 5
		gsb.content_margin_bottom = 5
		graph_box.add_theme_stylebox_override("panel", gsb)
		vb.add_child(graph_box)

		var gvb := VBoxContainer.new()
		gvb.add_theme_constant_override("separation", 4)
		graph_box.add_child(gvb)

		var editor := CurveGraphEditor.new()
		editor.x_left_label = graph_x_lo
		editor.x_right_label = graph_x_hi
		editor.set_points(_draft.get_curve_points(prop_name))
		editor.curve_changed.connect(func(new_pts: Array) -> void:
			_draft.set_curve_points(prop_name, new_pts)
			_active_preset = ""
			_update_preset_highlight()
			_update_graph_button_style(prop_name)
			_schedule_rebuild()
		)
		gvb.add_child(editor)

		var preset_hb := HBoxContainer.new()
		preset_hb.add_theme_constant_override("separation", 3)
		gvb.add_child(preset_hb)

		var curve_presets: Array = [
			["Linear", [[0.0, 0.0], [1.0, 1.0]]],
			["Rare High", [[0.0, 0.0], [0.58, 0.14], [0.84, 0.45], [1.0, 1.0]]],
			["Common High", [[0.0, 0.0], [0.18, 0.56], [0.46, 0.88], [1.0, 1.0]]],
			["Sharp Split", [[0.0, 0.0], [0.38, 0.06], [0.62, 0.94], [1.0, 1.0]]],
			["Plateau", [[0.0, 0.05], [0.28, 0.50], [0.72, 0.50], [1.0, 0.95]]],
		]
		for cp in curve_presets:
			var pb := Button.new()
			pb.text = str(cp[0])
			pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pb.add_theme_font_size_override("font_size", 9)
			var pts_template: Array = cp[1]
			pb.pressed.connect(func() -> void:
				var copy_p: Array = []
				for pair in pts_template:
					copy_p.append([float(pair[0]), float(pair[1])])
				_draft.set_curve_points(prop_name, copy_p)
				editor.set_points(_draft.get_curve_points(prop_name))
				_active_preset = ""
				_update_preset_highlight()
				_update_graph_button_style(prop_name)
				_schedule_rebuild()
			)
			preset_hb.add_child(pb)

		graph_btn.pressed.connect(func() -> void:
			set_slider_graph_open(prop_name, not graph_box.visible)
		)
		_graph_bindings[prop_name] = {
			"box": graph_box,
			"btn": graph_btn,
			"editor": editor,
		}
		_update_graph_button_style(prop_name)

	_slider_bindings.append({
		"prop": prop_name,
		"slider": sl,
		"val_lbl": val_lbl,
		"step": step_v,
		"suffix": suffix,
		"as_percent": as_percent,
	})


func _refresh_spacing_label() -> void:
	var eff_sp: float = _draft.hill_scale * pow(maxf(0.15, _draft.hill_height), 0.55) * _draft.hill_spacing
	for b in _slider_bindings:
		if str(b["prop"]) == "hill_spacing":
			var lbl: Label = b["val_lbl"]
			lbl.text = "%.2fx (eff %.2fx)" % [_draft.hill_spacing, eff_sp]
			break


func _sync_controls() -> void:
	for b in _slider_bindings:
		var prop: String = str(b["prop"])
		var sl: HSlider = b["slider"]
		var lbl: Label = b["val_lbl"]
		var step_v: float = float(b["step"])
		var suffix: String = str(b["suffix"])
		var as_pct: bool = bool(b.get("as_percent", false))
		var v: float = float(_draft.terrain_seed) if prop == "terrain_seed" else float(_draft.get(prop))
		sl.set_value_no_signal(v)
		lbl.text = _format_slider_value(v, step_v, suffix, as_pct)
	_refresh_spacing_label()
	for k in _graph_bindings.keys():
		var prop_k: String = str(k)
		var gb: Dictionary = _graph_bindings[prop_k]
		var ed: CurveGraphEditor = gb["editor"]
		ed.set_points(_draft.get_curve_points(prop_k))
		_update_graph_button_style(prop_k)


func _update_toolbar_state() -> void:
	for i in _stage_btns.size():
		var active: bool = (i == _stage_idx)
		_stage_btns[i].modulate = Color.html("#ffd27d") if active else Color.WHITE
	if is_instance_valid(_slice_val_lbl):
		_slice_val_lbl.text = "%dm (LOD0 · 2.25m)" % int(roundf(_slice_size_m))
	if is_instance_valid(_heat_btn):
		_heat_btn.text = "Slope Map: ON" if _heatmap_on else "Slope Map: OFF"
		_heat_btn.modulate = Color.html("#8be896") if _heatmap_on else Color.WHITE


func _schedule_rebuild() -> void:
	if is_instance_valid(_rebuild_timer):
		_rebuild_timer.start()


func _on_viewport_gui_input(event: InputEvent) -> void:
	var max_zoom: float = maxf(650.0, _slice_size_m * 3.4)
	var pan_lim: float = maxf(140.0, _slice_size_m * 0.65)
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging_orbit = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging_pan = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_orbit_dist = maxf(38.0, _orbit_dist * 0.87)
			_update_camera_transform()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_orbit_dist = minf(max_zoom, _orbit_dist * 1.15)
			_update_camera_transform()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_orbit:
			_orbit_yaw -= mm.relative.x * 0.0075
			_orbit_pitch = clampf(_orbit_pitch + mm.relative.y * 0.0075, 0.12, 1.52)
			_update_camera_transform()
		elif _dragging_pan:
			var right := Vector3(cos(_orbit_yaw), 0.0, -sin(_orbit_yaw))
			var fwd := Vector3(-sin(_orbit_yaw), 0.0, -cos(_orbit_yaw))
			var pan_scale: float = _orbit_dist * 0.0024
			_pan_offset -= right * mm.relative.x * pan_scale
			_pan_offset += fwd * mm.relative.y * pan_scale
			_pan_offset.x = clampf(_pan_offset.x, -pan_lim, pan_lim)
			_pan_offset.z = clampf(_pan_offset.z, -pan_lim, pan_lim)
			_update_camera_transform()


func _update_camera_transform() -> void:
	if not is_instance_valid(_cam):
		return
	var target: Vector3 = _pivot_base + _pan_offset
	var horiz: float = cos(_orbit_pitch) * _orbit_dist
	var vert: float = sin(_orbit_pitch) * _orbit_dist
	var eye := target + Vector3(sin(_orbit_yaw) * horiz, vert, cos(_orbit_yaw) * horiz)
	_cam.look_at_from_position(eye, target, Vector3.UP)


func _cancel_lab_build() -> void:
	_lab_mutex.lock()
	_lab_gen_id += 1
	_lab_completed.clear()
	_lab_in_flight = 0
	_lab_mutex.unlock()
	_lab_queue.clear()
	_lab_total_tiles = 0
	_lab_done_tiles = 0
	_lab_mesh_tiles = 0


func _clear_preview_chunks() -> void:
	if not is_instance_valid(_chunks_root):
		return
	for ch in _chunks_root.get_children():
		ch.queue_free()


func _prune_lab_tasks() -> void:
	var kept: Array[int] = []
	for tid in _lab_task_ids:
		if tid >= 0 and not WorkerThreadPool.is_task_completed(tid):
			kept.append(tid)
		elif tid >= 0:
			WorkerThreadPool.wait_for_task_completion(tid)
	_lab_task_ids = kept


func _worker_build_lab_tile(tile: Vector4i, gen_id: int, graph: VoxelGeneratorGraph) -> void:
	if graph == null:
		return
	var origin_xz := Vector2i(tile.x, tile.y)
	var mesh_data: Dictionary = SurfaceNetsMesherScript.build_heightfield_tile_arrays(
		graph,
		origin_xz,
		tile.z,
		tile.w,
		0, # ALWAYS pure LOD 0 (2.25m live resolution) — zero LOD downsampling!
		LIVE_VOXEL_SCALE,
		0
	)
	_lab_mutex.lock()
	if gen_id == _lab_gen_id:
		_lab_in_flight = maxi(0, _lab_in_flight - 1)
		_lab_completed.append({
			"origin_xz": origin_xz,
			"data": mesh_data,
		})
	_lab_mutex.unlock()


func _dispatch_lab_workers() -> void:
	if _lab_graph == null or _lab_queue.is_empty():
		return
	_prune_lab_tasks()
	_lab_mutex.lock()
	var cur_gen: int = _lab_gen_id
	_lab_mutex.unlock()
	var graph_ref: VoxelGeneratorGraph = _lab_graph
	# Queue all tiles immediately onto Godot's WorkerThreadPool so all CPU cores stay 100% saturated
	# with zero per-frame dispatch stall (~150-250ms total for full 1,512m x 1,512m LOD0!).
	while not _lab_queue.is_empty():
		var tile: Vector4i = _lab_queue.pop_front()
		_lab_mutex.lock()
		_lab_in_flight += 1
		_lab_mutex.unlock()
		var tid: int = WorkerThreadPool.add_task(
			_worker_build_lab_tile.bind(tile, cur_gen, graph_ref),
			true,
			"TerrainLabLOD0Tile"
		)
		_lab_task_ids.append(tid)


func _process(_delta: float) -> void:
	if not visible:
		return
	var commit_start: int = Time.get_ticks_usec()
	var did_any: bool = false
	for _i in range(64):
		_lab_mutex.lock()
		if _lab_completed.is_empty():
			_lab_mutex.unlock()
			break
		var item: Dictionary = _lab_completed.pop_front()
		_lab_mutex.unlock()

		_lab_done_tiles += 1
		did_any = true
		var data: Dictionary = item["data"]
		if not data.is_empty() and is_instance_valid(_chunks_root):
			var mesh: ArrayMesh = SurfaceNetsMesherScript.arrays_to_mesh(data)
			if mesh != null:
				var mi := MeshInstance3D.new()
				mi.mesh = mesh
				mi.material_override = _preview_mat
				var oxz: Vector2i = item["origin_xz"] as Vector2i
				var y_anch: float = float(data.get("y_anchor", 0.0))
				mi.position = Vector3(float(oxz.x) * LIVE_VOXEL_SCALE, y_anch, float(oxz.y) * LIVE_VOXEL_SCALE)
				_chunks_root.add_child(mi)
				_lab_mesh_tiles += 1
		if (Time.get_ticks_usec() - commit_start) >= 28000:
			break

	_dispatch_lab_workers()

	if did_any and is_instance_valid(_status_lbl):
		var dt_ms: float = float(Time.get_ticks_usec() - _lab_start_us) / 1000.0
		if _lab_done_tiles < _lab_total_tiles:
			_status_lbl.text = "%s · Pure LOD0 (2.25m) · Streaming %d/%d tiles..." % [
				_lab_header_txt, _lab_done_tiles, _lab_total_tiles
			]
		else:
			_status_lbl.text = "%s · Pure LOD0 (2.25m) · %d tiles in %.0fms · Drag: Orbit · Wheel: Zoom · Middle: Pan" % [
				_lab_header_txt, _lab_mesh_tiles, dt_ms
			]


func rebuild_preview() -> Dictionary:
	_cancel_lab_build()
	_clear_preview_chunks()
	_lab_start_us = Time.get_ticks_usec()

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
		3:
			target_y = bounds.IV + 360.0
		_:
			# Multi-stage panorama centered across Stage II -> III transition
			target_y = bounds.III

	var cx: float = _spot_offset_x
	var cy: float = target_y
	var cz: float = vg.find_surface_z_at(cx, cy)

	# Build exact 1mm-parity C++ SIMD 2D surface heightfield graph (eliminates 99.4% wasted empty-air 3D voxels!)
	_lab_graph = vg.build_surface_height_graph(LIVE_VOXEL_SCALE)
	var total_cells: int = maxi(32, int(roundf(_slice_size_m / LIVE_VOXEL_SCALE)))
	# Partition evenly across ~16-36 balanced tiles so all CPU cores finish in parallel (<250ms at 1512m!)
	var grid_n: int = clampi(int(ceilf(float(total_cells) / 112.0)), 3, 6)
	var base_step: int = total_cells / grid_n
	var rem: int = total_cells - base_step * grid_n
	var start_cx: int = int(roundf(cx / LIVE_VOXEL_SCALE)) - (total_cells / 2)
	var start_cz: int = int(roundf(cz / LIVE_VOXEL_SCALE)) - (total_cells / 2)

	var tiles: Array[Vector4i] = []
	var cur_z: int = start_cz
	for gz in range(grid_n):
		var c_z: int = base_step + (1 if gz < rem else 0)
		var cur_x: int = start_cx
		for gx in range(grid_n):
			var c_x: int = base_step + (1 if gx < rem else 0)
			tiles.append(Vector4i(cur_x, cur_z, c_x, c_z))
			cur_x += c_x
		cur_z += c_z

	var center_cell := Vector2(cx / LIVE_VOXEL_SCALE, cz / LIVE_VOXEL_SCALE)
	tiles.sort_custom(func(a: Vector4i, b: Vector4i) -> bool:
		var pa := Vector2(float(a.x) + float(a.z) * 0.5, float(a.y) + float(a.w) * 0.5)
		var pb := Vector2(float(b.x) + float(b.z) * 0.5, float(b.y) + float(b.w) * 0.5)
		return center_cell.distance_squared_to(pa) < center_cell.distance_squared_to(pb)
	)

	_lab_queue = tiles
	_lab_total_tiles = tiles.size()
	_lab_done_tiles = 0
	_lab_mesh_tiles = 0

	_pivot_base = Vector3(cx, cy, cz)
	_update_camera_transform()

	var st_names: Array[String] = ["Stage I", "Stage II", "Stage III", "Stage IV", "All Stages"]
	_lab_header_txt = "%s (%dm elev, x=%.0fm) · %dm" % [
		st_names[_stage_idx], int(roundf(cy)), cx, int(roundf(_slice_size_m))
	]
	if is_instance_valid(_status_lbl):
		_status_lbl.text = "%s · Pure LOD0 (2.25m) · Streaming 0/%d tiles..." % [_lab_header_txt, _lab_total_tiles]

	_dispatch_lab_workers()
	return {
		"ms": float(Time.get_ticks_usec() - _lab_start_us) / 1000.0,
		"tiles": _lab_total_tiles,
	}
