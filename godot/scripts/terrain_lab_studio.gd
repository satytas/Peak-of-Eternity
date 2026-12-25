class_name TerrainLabStudio
extends PanelContainer

signal apply_requested(next_settings: AscentSettings)
signal studio_closed(applied_settings: AscentSettings, was_modified: bool)

const SurfaceNetsMesherScript = preload("res://scripts/surface_nets_mesher.gd")
const LIVE_VOXEL_SCALE: float = 2.25 # Exact 1:1 match with MountainWorld.VOXEL_SCALE
const TILE_CELLS: int = 16 # Exact 1:1 match with AscentSurfaceNetsTerrain.CHUNK_CELLS (36m tiles)
const TILE_WORLD: float = float(TILE_CELLS) * LIVE_VOXEL_SCALE
const MAX_LAB_IN_FLIGHT: int = 6

var _draft: AscentSettings
var _initial_snapshot: String = ""
var _selected_stages: Array[String] = ["s2"] # Ordered subset of ["s1","s2","s3","s4"]; Ctrl+Click toggles, All selects all 4
var _view_span_frac: float = 1.0 # 0.20..1.00 fraction of selected stage(s) length (1.0 = Full)
var _preview_span_x: float = 1200.0
var _preview_span_z: float = 1512.0
var _preview_lod: int = 0
var _heatmap_on: bool = false
var _spot_offset_x: float = 0.0

var _viewport_ctrl: SubViewportContainer
var _sub_vp: SubViewport
var _cam: Camera3D
var _chunks_root: Node3D
var _label_overlay: Control
var _projected_markers: Array[Dictionary] = [] # [{pos: Vector3, node: PanelContainer}]
var _preview_mat: ShaderMaterial

var _orbit_yaw: float = 0.42
var _orbit_pitch: float = 0.84
var _orbit_dist: float = 950.0
var _pivot_base: Vector3 = Vector3.ZERO
var _pan_offset: Vector3 = Vector3.ZERO
var _dragging_orbit: bool = false
var _dragging_pan: bool = false

var _stage_btns: Array[Button] = [] # [S1, S2, S3, S4, All] — THE ONLY stage selector!
var _view_span_slider: HSlider
var _view_span_lbl: Label
var _stage_lengths_lbl: Label
var _active_preset: String = ""
var _active_preset_is_custom: bool = false
var _active_preset_base: Dictionary = {} # Base preset dict for live Preset Strength (0%-200%) scaling
var _preset_strength: float = 1.0
var _preset_strength_row: HBoxContainer
var _preset_strength_slider: HSlider
var _preset_strength_lbl: Label
var _edit_scope: String = "s2" # Always one of _selected_stages ("s1".."s4")
var _stage_mix_box: PanelContainer
var _stage_mix_title: Label
var _stage_subtabs_row: HBoxContainer # Shown only when 2+ stages are selected (Ctrl+Click / All)
var _stage_len_slider: HSlider
var _stage_len_lbl: Label
var _stage_snow_slider: HSlider
var _stage_snow_lbl: Label
var _stage_mix_list: VBoxContainer
var _stage_add_btn: Button
var _stage_picker_box: PanelContainer
var _stage_picker_scroll: ScrollContainer
var _stage_picker_strip: HBoxContainer
var _stage_picker_open: bool = false
var _stage_clear_btn: Button
var _stage_lines_btn: Button
var _stage_smooth_btn: Button
var _stage_border_row: HBoxContainer
var _stage_border_lbl_title: Label
var _stage_border_slider: HSlider
var _stage_border_lbl: Label
var _stage_biomes_btn: Button
var _stage_lines_legend: Label
var _show_mix_lines: bool = true
var _card_biome_picker_idx: int = -1
var _selected_mix_card_idx: int = -1
var _base_sliders_done_btn: Button
var _last_custom_preset_name: String = ""
const ZONE_PROP_TO_JSON: Dictionary = {
	"hill_height": "hillHeight",
	"biome_balance": "biomeBalance",
	"terrain_realism": "terrainRealism",
	"massif_architecture": "massifArchitecture",
	"cliff_headwalls": "cliffHeadwalls",
	"erosion_gullies": "erosionGullies",
	"hill_spikiness": "hillSpikiness",
	"stacked_hill_chance": "stackedHillChance",
	"hill_randomness": "hillRandomness",
}
var _biome_map_tex: ImageTexture = null
var _preview_slice_bounds: Vector4 = Vector4(-756.0, -756.0, 1512.0, 1512.0)
var _preview_vg: AscentVoxelGen = null
var _base_sliders_hdr: Label
var _global_scroll: ScrollContainer
var _custom_presets: Dictionary = {} # name -> terrain preset dict
var _preset_scroll: ScrollContainer
var _preset_strip: HBoxContainer
var _preset_btns: Array[Dictionary] = [] # {kind: "builtin"|"custom", name: String, btn: Button}
var _preset_name_edit: LineEdit
var _save_preset_btn: Button
var _delete_preset_btn: Button
var _category_meta: Dictionary = {} # cat_id -> {btn, body, title, props}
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


class StageSplitBar extends Control:
	signal splits_changed(weights: Array)
	signal segments_swapped(from_idx: int, to_idx: int)
	signal smooth_width_changed(half_width: float)

	var names: Array[String] = []
	var weights: Array[float] = [] # Normalized weights summing to 100.0
	var smooth_mode: bool = false
	var smooth_width: float = 0.20 # Half-width fraction (0.06..0.45) matching voxel_mountain_gen.gd
	var _drag_div: int = -1 # 0 = cut0 (between 0 & 1), 1 = cut1 (between 1 & 2)
	var _hover_div: int = -1
	var _drag_smooth: bool = false
	var _drag_smooth_cut: int = 0
	var _hover_smooth: bool = false
	var _drag_seg: int = -1 # Dragging a segment body horizontally to swap preset order!
	var _hover_drop_seg: int = -1
	var _pad_x: float = 8.0
	var _bar_y: float = 16.0
	var _bar_h: float = 24.0

	func _init() -> void:
		custom_minimum_size = Vector2(220.0, 56.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		tooltip_text = "Drag red cut to move split · Drag pink edge to widen/narrow smooth blend · Drag block to swap"

	func set_segments(seg_names: Array[String], seg_weights: Array[float]) -> void:
		names = seg_names.duplicate()
		var tot: float = 0.0
		for w in seg_weights:
			tot += maxf(1.0, float(w))
		weights.clear()
		for w in seg_weights:
			weights.append(100.0 * maxf(1.0, float(w)) / maxf(1.0, tot))
		queue_redraw()

	func _bar_rect() -> Rect2:
		return Rect2(_pad_x, _bar_y, maxf(20.0, size.x - _pad_x * 2.0), _bar_h)

	func _cuts() -> Array[float]:
		var res: Array[float] = []
		if weights.size() >= 2:
			res.append(clampf(weights[0] / 100.0, 0.05, 0.95))
		if weights.size() >= 3:
			res.append(clampf((weights[0] + weights[1]) / 100.0, res[0] + 0.05, 0.95))
		return res

	func _hit_divider(pos: Vector2, radius: float = 12.0) -> int:
		var r: Rect2 = _bar_rect()
		var cs: Array[float] = _cuts()
		var best: int = -1
		var best_d: float = radius
		for i in cs.size():
			var cx: float = r.position.x + cs[i] * r.size.x
			var dx: float = absf(pos.x - cx)
			if dx <= best_d and pos.y >= r.position.y - 10.0 and pos.y <= r.end.y + 12.0:
				best_d = dx
				best = i
		return best

	func _hit_segment(pos: Vector2) -> int:
		var r: Rect2 = _bar_rect()
		if pos.y < r.position.y - 4.0 or pos.y > r.end.y + 4.0:
			return -1
		var nx: float = clampf((pos.x - r.position.x) / r.size.x, 0.0, 1.0)
		var cs: Array[float] = _cuts()
		var edges: Array[float] = [0.0]
		for c in cs:
			edges.append(c)
		edges.append(1.0)
		for i in range(edges.size() - 1):
			if nx >= edges[i] and nx <= edges[i + 1]:
				return i
		return -1

	func _apply_drag(pos: Vector2) -> void:
		var r: Rect2 = _bar_rect()
		var nx: float = snappedf(clampf((pos.x - r.position.x) / r.size.x, 0.05, 0.95), 0.05)
		var cs: Array[float] = _cuts()
		if _drag_div < 0 or _drag_div >= cs.size():
			return
		var changed: bool = false
		if weights.size() == 2:
			var c0: float = clampf(nx, 0.05, 0.95)
			if not is_equal_approx(c0, cs[0]):
				weights[0] = c0 * 100.0
				weights[1] = (1.0 - c0) * 100.0
				changed = true
		elif weights.size() >= 3:
			var c0: float = cs[0]
			var c1: float = cs[1]
			if _drag_div == 0:
				c0 = clampf(nx, 0.05, c1 - 0.05)
			else:
				c1 = clampf(nx, c0 + 0.05, 0.95)
			if not is_equal_approx(c0, cs[0]) or not is_equal_approx(c1, cs[1]):
				weights[0] = c0 * 100.0
				weights[1] = (c1 - c0) * 100.0
				weights[2] = (1.0 - c1) * 100.0
				changed = true
		if changed:
			queue_redraw()
			splits_changed.emit(weights.duplicate())

	func _hit_smooth_edge(pos: Vector2, radius: float = 8.0) -> int:
		if not smooth_mode:
			return -1
		var r: Rect2 = _bar_rect()
		if pos.y < r.position.y - 6.0 or pos.y > r.end.y + 6.0:
			return -1
		var cs: Array[float] = _cuts()
		var best: int = -1
		var best_d: float = radius
		for i in cs.size():
			var cx_s: float = r.position.x + cs[i] * r.size.x
			var hw_px: float = r.size.x * smooth_width
			for ex in [maxf(r.position.x + 2.0, cx_s - hw_px), minf(r.end.x - 2.0, cx_s + hw_px)]:
				var d: float = absf(pos.x - ex)
				if d <= best_d and absf(ex - cx_s) > 10.0:
					best_d = d
					best = i
		return best

	func _apply_smooth_drag(pos: Vector2) -> void:
		var r: Rect2 = _bar_rect()
		var cs: Array[float] = _cuts()
		if _drag_smooth_cut < 0 or _drag_smooth_cut >= cs.size():
			return
		var cx_s: float = r.position.x + cs[_drag_smooth_cut] * r.size.x
		var nw: float = snappedf(clampf(absf(pos.x - cx_s) / maxf(1.0, r.size.x), 0.06, 0.45), 0.02)
		if not is_equal_approx(nw, smooth_width):
			smooth_width = nw
			queue_redraw()
			smooth_width_changed.emit(smooth_width)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					var hit: int = _hit_divider(mb.position, 13.0)
					var hit_sm: int = _hit_smooth_edge(mb.position, 9.0) if hit == -1 else -1
					if hit != -1:
						_drag_div = hit
						_drag_smooth = false
						_drag_seg = -1
						_hover_drop_seg = -1
						_apply_drag(mb.position)
						queue_redraw()
						accept_event()
					elif hit_sm != -1:
						_drag_smooth = true
						_drag_smooth_cut = hit_sm
						_drag_div = -1
						_drag_seg = -1
						_apply_smooth_drag(mb.position)
						queue_redraw()
						accept_event()
					else:
						var seg: int = _hit_segment(mb.position)
						if seg != -1 and weights.size() >= 2:
							_drag_seg = seg
							_hover_drop_seg = seg
							queue_redraw()
							accept_event()
				else:
					if _drag_div != -1:
						_drag_div = -1
						queue_redraw()
						accept_event()
					elif _drag_smooth:
						_drag_smooth = false
						queue_redraw()
						accept_event()
					elif _drag_seg != -1:
						var from_i: int = _drag_seg
						var to_i: int = _hover_drop_seg
						_drag_seg = -1
						_hover_drop_seg = -1
						queue_redraw()
						if to_i != -1 and to_i != from_i:
							segments_swapped.emit(from_i, to_i)
						accept_event()
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if _drag_div != -1:
				_apply_drag(mm.position)
				accept_event()
			elif _drag_smooth:
				_apply_smooth_drag(mm.position)
				accept_event()
			elif _drag_seg != -1:
				var ns: int = _hit_segment(mm.position)
				if ns != -1 and ns != _hover_drop_seg:
					_hover_drop_seg = ns
					queue_redraw()
				accept_event()
			else:
				var nh: int = _hit_divider(mm.position, 12.0)
				var ns_hov: bool = (_hit_smooth_edge(mm.position, 9.0) != -1) if nh == -1 else false
				if nh != _hover_div or ns_hov != _hover_smooth:
					_hover_div = nh
					_hover_smooth = ns_hov
					queue_redraw()

	func _draw() -> void:
		var bg := Rect2(Vector2.ZERO, size)
		draw_rect(bg, Color.html("#0d121b"), true)
		draw_rect(bg, Color.html("#324159"), false, 1.0)

		var font: Font = ThemeDB.fallback_font
		var fsz: int = 9
		var r: Rect2 = _bar_rect()

		var hdr_txt: String = "STAGE SPLIT (drag red cut · pink edge: smooth %d%%)" % int(roundf(smooth_width * 200.0)) if smooth_mode else "STAGE SPLIT (drag red cut · drag block to swap)"
		draw_string(font, Vector2(r.position.x, 12.0), hdr_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color.html("#9ec5ff"))

		var seg_cols: Array[Color] = [
			Color.html("#2c4a6b"),
			Color.html("#4a3d22"),
			Color.html("#2f4f3c"),
		]
		var cs: Array[float] = _cuts()
		var edges: Array[float] = [0.0]
		for c in cs:
			edges.append(c)
		edges.append(1.0)

		for i in range(edges.size() - 1):
			var x0: float = r.position.x + edges[i] * r.size.x
			var x1: float = r.position.x + edges[i + 1] * r.size.x
			var sr := Rect2(x0, r.position.y, maxf(1.0, x1 - x0), r.size.y)
			var col: Color = seg_cols[i % seg_cols.size()]
			if _drag_seg == i:
				col = col.darkened(0.28)
			elif _drag_seg != -1 and _hover_drop_seg == i and _hover_drop_seg != _drag_seg:
				col = col.lightened(0.22)
			draw_rect(sr, col, true)
			if _drag_seg != -1 and _hover_drop_seg == i and _hover_drop_seg != _drag_seg:
				draw_rect(sr.grow(-1.0), Color.html("#ffd27d"), false, 2.0)
			if i < names.size() and sr.size.x >= 34.0:
				var lbl: String = names[i]
				if lbl.length() > 12 and sr.size.x < 88.0:
					lbl = lbl.substr(0, 10) + "…"
				var tw: float = font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
				var tx: float = sr.position.x + maxf(3.0, (sr.size.x - tw) * 0.5)
				draw_string(font, Vector2(tx, sr.position.y + 15.0), lbl, HORIZONTAL_ALIGNMENT_LEFT, int(sr.size.x - 4.0), fsz, Color.html("#eef4ff"))

		# Soft coral blend ribbon with draggable left/right edges when Smooth transition is ON
		if smooth_mode:
			var edge_col: Color = Color.html("#ffd27d") if (_drag_smooth or _hover_smooth) else Color(1.0, 0.58, 0.62, 0.85)
			for i in cs.size():
				var cx_s: float = r.position.x + cs[i] * r.size.x
				var hw_px: float = r.size.x * smooth_width
				var bx0: float = maxf(r.position.x, cx_s - hw_px)
				var bx1: float = minf(r.end.x, cx_s + hw_px)
				if bx1 > bx0:
					draw_rect(Rect2(bx0, r.position.y, bx1 - bx0, r.size.y), Color(0.95, 0.42, 0.45, 0.25), true)
					draw_line(Vector2(bx0, r.position.y - 1.0), Vector2(bx0, r.end.y + 1.0), edge_col, 2.0)
					draw_line(Vector2(bx1, r.position.y - 1.0), Vector2(bx1, r.end.y + 1.0), edge_col, 2.0)

		draw_rect(r, Color.html("#53647f"), false, 1.0)

		# Crisp red divider lines + draggable handles matching the 3D red lines!
		for i in cs.size():
			var cx: float = r.position.x + cs[i] * r.size.x
			var act: bool = (_drag_div == i or _hover_div == i)
			draw_line(Vector2(cx, r.position.y - 3.0), Vector2(cx, r.end.y + 3.0), Color.html("#ff4545"), 3.0 if act else 2.2)
			var hr: float = 6.0 if act else 4.6
			draw_circle(Vector2(cx, r.position.y + r.size.y * 0.5), hr, Color.html("#ffccd0") if act else Color.html("#ff5252"))
			draw_arc(Vector2(cx, r.position.y + r.size.y * 0.5), hr, 0.0, TAU, 16, Color.html("#1a0c0e"), 1.3, true)
			var ptxt: String = "%d%%" % int(roundf(cs[i] * 100.0))
			var pw: float = font.get_string_size(ptxt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
			var px: float = clampf(cx - pw * 0.5, r.position.x + 18.0, r.end.x - pw - 22.0)
			draw_string(font, Vector2(px, size.y - 4.0), ptxt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color.html("#ff8a8a"))

		draw_string(font, Vector2(r.position.x, size.y - 4.0), "0%", HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color.html("#97a3b8"))
		var w100: float = font.get_string_size("100%", HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
		draw_string(font, Vector2(r.end.x - w100, size.y - 4.0), "100%", HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color.html("#97a3b8"))


class DraggablePresetCard extends PanelContainer:
	signal swap_requested(from_idx: int, to_idx: int)
	signal card_clicked(idx: int)

	var card_idx: int = 0
	var preset_label: String = ""
	var can_drag: bool = false
	var _normal_sb: StyleBoxFlat
	var _hover_sb: StyleBoxFlat

	func setup_styles(normal_sb: StyleBoxFlat) -> void:
		_normal_sb = normal_sb
		_hover_sb = normal_sb.duplicate() as StyleBoxFlat
		_hover_sb.border_color = Color.html("#ffd27d")
		_hover_sb.bg_color = Color.html("#1b2436")
		add_theme_stylebox_override("panel", _normal_sb)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				card_clicked.emit(card_idx)

	func _get_drag_data(_at_position: Vector2) -> Variant:
		if not can_drag:
			return null
		var preview := PanelContainer.new()
		var psb := StyleBoxFlat.new()
		psb.bg_color = Color(0.12, 0.16, 0.24, 0.92)
		psb.border_color = Color.html("#ffd27d")
		psb.set_border_width_all(1)
		psb.set_corner_radius_all(3)
		psb.content_margin_left = 8
		psb.content_margin_right = 8
		psb.content_margin_top = 4
		psb.content_margin_bottom = 4
		preview.add_theme_stylebox_override("panel", psb)
		var lbl := Label.new()
		lbl.text = "⋮⋮  %s" % preset_label
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.add_theme_color_override("font_color", Color.html("#ffd27d"))
		preview.add_child(lbl)
		set_drag_preview(preview)
		return {"type": "stage_preset_card", "from_idx": card_idx}

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		if data is Dictionary and str((data as Dictionary).get("type", "")) == "stage_preset_card":
			var fi: int = int((data as Dictionary).get("from_idx", -1))
			var ok: bool = (fi >= 0 and fi != card_idx)
			if ok and _hover_sb != null:
				add_theme_stylebox_override("panel", _hover_sb)
			return ok
		return false

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		if _normal_sb != null:
			add_theme_stylebox_override("panel", _normal_sb)
		if data is Dictionary and str((data as Dictionary).get("type", "")) == "stage_preset_card":
			var fi: int = int((data as Dictionary).get("from_idx", -1))
			if fi >= 0 and fi != card_idx:
				swap_requested.emit(fi, card_idx)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_END or what == NOTIFICATION_MOUSE_EXIT:
			if _normal_sb != null:
				add_theme_stylebox_override("panel", _normal_sb)


# Async tile streaming state (throttled + main-thread graph lifetime safety!)
var _lab_mutex := Mutex.new()
var _lab_gen_id: int = 0
var _lab_graph: VoxelGeneratorGraph
var _lab_queue: Array[Vector4i] = [] # Vector4i(ox_cells, oz_cells, cells_x, cells_z)
var _lab_completed: Array[Dictionary] = []
var _lab_in_flight: int = 0
var _lab_tasks: Array[Dictionary] = [] # [{tid: int, graph: VoxelGeneratorGraph}] keeps graph alive on main thread!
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
	var skeys: Array[String] = ["s1", "s2", "s3", "s4"]
	if initial_stage_idx >= 4:
		_selected_stages = ["s1", "s2", "s3", "s4"]
		_edit_scope = "s1"
	else:
		var init_sk: String = skeys[clampi(initial_stage_idx, 0, 3)]
		_selected_stages = [init_sk]
		_edit_scope = init_sk
	_view_span_frac = 1.0
	_show_mix_lines = true
	_pan_offset = Vector3.ZERO
	_stage_picker_open = false
	_card_biome_picker_idx = -1
	_selected_mix_card_idx = -1
	_custom_presets = AscentSettings.load_custom_presets()
	var builtins_open: Dictionary = AscentSettings.get_builtin_presets()
	var saved_name: String = _draft.active_preset_name.strip_edges()
	var saved_cust: bool = _draft.active_preset_is_custom
	if saved_cust and saved_name != "" and _custom_presets.has(saved_name):
		_active_preset = saved_name
		_active_preset_is_custom = true
	elif not saved_cust and saved_name != "" and builtins_open.has(saved_name):
		_active_preset = saved_name
		_active_preset_is_custom = false
	elif _draft.is_eternity_preset_active():
		_active_preset = "Eternity"
		_active_preset_is_custom = false
	elif _draft.is_classic_terrain_untouched():
		_active_preset = "Classic"
		_active_preset_is_custom = false
	else:
		_active_preset = ""
		_active_preset_is_custom = false
	_draft.active_preset_name = _active_preset
	_draft.active_preset_is_custom = _active_preset_is_custom
	if is_instance_valid(_preset_name_edit):
		_preset_name_edit.text = _active_preset if _active_preset_is_custom else ""
	_active_preset_base = {}
	_preset_strength = 1.0
	_last_custom_preset_name = _active_preset if _active_preset_is_custom else ""
	_reload_presets_dropdown(_active_preset, _active_preset_is_custom)
	_update_mix_line_btn_style()
	_refresh_scope_and_stage_mix_ui()
	_sync_controls()
	_update_toolbar_state()
	visible = true
	set_process(true)
	if is_instance_valid(_sub_vp):
		_sub_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	rebuild_preview(true)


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
	_cancel_lab_build()


func _make_circle_grabber(sz: int, fill_col: Color, rim_col: Color) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c: float = (float(sz) - 1.0) * 0.5
	var r_out: float = c - 0.35
	var r_in: float = r_out - 1.15
	for y in range(sz):
		for x in range(sz):
			var d: float = Vector2(float(x) - c, float(y) - c).length()
			if d <= r_in:
				img.set_pixel(x, y, fill_col)
			elif d <= r_out:
				var t: float = clampf((d - r_in) / maxf(0.1, r_out - r_in), 0.0, 1.0)
				img.set_pixel(x, y, fill_col.lerp(rim_col, t))
			elif d <= r_out + 0.9:
				var a: float = clampf(1.0 - (d - r_out) / 0.9, 0.0, 1.0)
				img.set_pixel(x, y, Color(rim_col.r, rim_col.g, rim_col.b, rim_col.a * a))
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)


func _build_concept04_theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = 13
	# Buttons (minimalist slate pills, slightly larger for comfortable clicking)
	var btn_n := StyleBoxFlat.new()
	btn_n.bg_color = Color.html("#202731")
	btn_n.border_color = Color.html("#2f3947")
	btn_n.set_border_width_all(1)
	btn_n.set_corner_radius_all(5)
	btn_n.content_margin_left = 10
	btn_n.content_margin_right = 10
	btn_n.content_margin_top = 6
	btn_n.content_margin_bottom = 6
	var btn_h := btn_n.duplicate() as StyleBoxFlat
	btn_h.bg_color = Color.html("#293240")
	btn_h.border_color = Color.html("#46556a")
	var btn_p := btn_n.duplicate() as StyleBoxFlat
	btn_p.bg_color = Color.html("#1a2029")
	btn_p.border_color = Color.html("#e5b55c")
	var btn_d := btn_n.duplicate() as StyleBoxFlat
	btn_d.bg_color = Color.html("#181d25")
	btn_d.border_color = Color.html("#232b36")
	th.set_stylebox("normal", "Button", btn_n)
	th.set_stylebox("hover", "Button", btn_h)
	th.set_stylebox("pressed", "Button", btn_p)
	th.set_stylebox("focus", "Button", btn_h)
	th.set_stylebox("disabled", "Button", btn_d)
	th.set_color("font_color", "Button", Color.html("#d4dde8"))
	th.set_color("font_hover_color", "Button", Color.WHITE)
	th.set_color("font_pressed_color", "Button", Color.html("#f2d08a"))
	th.set_color("font_disabled_color", "Button", Color.html("#5a6575"))

	# LineEdit
	var le_n := StyleBoxFlat.new()
	le_n.bg_color = Color.html("#12161d")
	le_n.border_color = Color.html("#2b3442")
	le_n.set_border_width_all(1)
	le_n.set_corner_radius_all(4)
	le_n.content_margin_left = 8
	le_n.content_margin_right = 8
	le_n.content_margin_top = 4
	le_n.content_margin_bottom = 4
	var le_f := le_n.duplicate() as StyleBoxFlat
	le_f.border_color = Color.html("#e5b55c")
	th.set_stylebox("normal", "LineEdit", le_n)
	th.set_stylebox("focus", "LineEdit", le_f)
	th.set_color("font_color", "LineEdit", Color.html("#e2e9f2"))
	th.set_color("font_placeholder_color", "LineEdit", Color.html("#667385"))

	# HSlider (sleek thin slate track, warm amber fill, clean silver circular knob)
	var sl_bg := StyleBoxFlat.new()
	sl_bg.bg_color = Color.html("#293240")
	sl_bg.set_corner_radius_all(2)
	sl_bg.content_margin_top = 2
	sl_bg.content_margin_bottom = 2
	var sl_fill := StyleBoxFlat.new()
	sl_fill.bg_color = Color.html("#d9a553")
	sl_fill.set_corner_radius_all(2)
	sl_fill.content_margin_top = 2
	sl_fill.content_margin_bottom = 2
	var sl_fill_h := sl_fill.duplicate() as StyleBoxFlat
	sl_fill_h.bg_color = Color.html("#ecc072")
	th.set_stylebox("slider", "HSlider", sl_bg)
	th.set_stylebox("grabber_area", "HSlider", sl_fill)
	th.set_stylebox("grabber_area_highlight", "HSlider", sl_fill_h)
	th.set_icon("grabber", "HSlider", _make_circle_grabber(15, Color.html("#cfd8e3"), Color.html("#151a22")))
	th.set_icon("grabber_highlight", "HSlider", _make_circle_grabber(16, Color.WHITE, Color.html("#e5b55c")))
	th.set_icon("grabber_disabled", "HSlider", _make_circle_grabber(14, Color.html("#4a5566"), Color.html("#151a22")))

	# Slim Scrollbars
	var sc_rail := StyleBoxFlat.new()
	sc_rail.bg_color = Color(0.08, 0.10, 0.14, 0.35)
	sc_rail.set_corner_radius_all(3)
	sc_rail.content_margin_left = 3
	sc_rail.content_margin_right = 3
	sc_rail.content_margin_top = 3
	sc_rail.content_margin_bottom = 3
	var sc_grab := StyleBoxFlat.new()
	sc_grab.bg_color = Color.html("#2f3a4a")
	sc_grab.set_corner_radius_all(3)
	var sc_grab_h := sc_grab.duplicate() as StyleBoxFlat
	sc_grab_h.bg_color = Color.html("#4a5970")
	for sb_cls in ["VScrollBar", "HScrollBar"]:
		th.set_stylebox("scroll", sb_cls, sc_rail)
		th.set_stylebox("grabber", sb_cls, sc_grab)
		th.set_stylebox("grabber_highlight", sb_cls, sc_grab_h)
		th.set_stylebox("grabber_pressed", sb_cls, sc_grab_h)
	return th


func _build_ui() -> void:
	theme = _build_concept04_theme()
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color.html("#13171d")
	bg_sb.content_margin_left = 10
	bg_sb.content_margin_right = 10
	bg_sb.content_margin_top = 10
	bg_sb.content_margin_bottom = 10
	add_theme_stylebox_override("panel", bg_sb)

	_rebuild_timer = Timer.new()
	_rebuild_timer.wait_time = 0.08
	_rebuild_timer.one_shot = true
	_rebuild_timer.timeout.connect(func() -> void: rebuild_preview(false))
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
	title_lbl.add_theme_font_size_override("font_size", 16)
	title_lbl.add_theme_color_override("font_color", Color.html("#e3a84f"))
	toolbar.add_child(title_lbl)

	_stage_btns.clear()
	var stage_keys: Array[String] = ["s1", "s2", "s3", "s4", "all"]
	var stage_names: Array[String] = ["S1", "S2", "S3", "S4", "All"]
	for idx in stage_names.size():
		var sb := Button.new()
		sb.text = stage_names[idx]
		sb.add_theme_font_size_override("font_size", 11)
		sb.tooltip_text = "Click to view all 4 stages together (use WASD to fly)" if idx == 4 else "Click to focus %s · Ctrl+Click to combine stages (e.g. S2 + S3)" % stage_names[idx]
		var cap_sk: String = stage_keys[idx]
		sb.pressed.connect(func() -> void: _on_stage_btn_clicked(cap_sk))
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
		_spot_offset_x = fmod(_spot_offset_x + maxf(240.0, _preview_span_x * 0.45), 3200.0)
		_pan_offset = Vector3.ZERO
		rebuild_preview(false)
	)
	toolbar.add_child(spot_btn)

	var cam_btn := Button.new()
	cam_btn.text = "Reset Cam"
	cam_btn.add_theme_font_size_override("font_size", 11)
	cam_btn.pressed.connect(func() -> void:
		_orbit_yaw = 0.42
		_orbit_pitch = 0.84
		_orbit_dist = _recommended_orbit_dist(maxf(_preview_span_x, _preview_span_z))
		_pan_offset = Vector3.ZERO
		_update_camera_transform()
	)
	toolbar.add_child(cam_btn)

	# Clean slim sub-bar directly underneath the stage buttons: centered Span slider + minimalistic stage-lengths summary
	var sub_bar := HBoxContainer.new()
	sub_bar.add_theme_constant_override("separation", 8)
	left_vb.add_child(sub_bar)

	var span_title := Label.new()
	span_title.text = "Span"
	span_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	span_title.add_theme_font_size_override("font_size", 10)
	span_title.add_theme_color_override("font_color", Color.html("#9aa6b8"))
	sub_bar.add_child(span_title)

	_view_span_slider = HSlider.new()
	_view_span_slider.scrollable = false
	_view_span_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_view_span_slider.min_value = 0.20
	_view_span_slider.max_value = 1.00
	_view_span_slider.step = 0.05
	_view_span_slider.value = _view_span_frac
	_view_span_slider.custom_minimum_size = Vector2(120, 0)
	_view_span_slider.tooltip_text = "How much of the selected stage(s) to render (20% closeup → Full stage length)"
	_view_span_slider.value_changed.connect(func(v: float) -> void:
		_view_span_frac = clampf(v, 0.20, 1.00)
		if is_instance_valid(_view_span_lbl):
			_view_span_lbl.text = "Full" if _view_span_frac >= 0.995 else ("%d%%" % int(roundf(_view_span_frac * 100.0)))
		_schedule_rebuild()
	)
	sub_bar.add_child(_view_span_slider)

	_view_span_lbl = Label.new()
	_view_span_lbl.text = "Full"
	_view_span_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_view_span_lbl.custom_minimum_size = Vector2(30, 0)
	_view_span_lbl.add_theme_font_size_override("font_size", 10)
	_view_span_lbl.add_theme_color_override("font_color", Color.html("#ffd27d"))
	sub_bar.add_child(_view_span_lbl)

	var sub_spacer := Control.new()
	sub_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_bar.add_child(sub_spacer)

	_stage_lengths_lbl = Label.new()
	_stage_lengths_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_stage_lengths_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stage_lengths_lbl.add_theme_font_size_override("font_size", 10)
	_stage_lengths_lbl.add_theme_color_override("font_color", Color.html("#97a3b5"))
	_stage_lengths_lbl.tooltip_text = "Vertical altitude length of each stage (saved with each preset)"
	sub_bar.add_child(_stage_lengths_lbl)

	var vp_frame := PanelContainer.new()
	vp_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vp_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var vp_sb := StyleBoxFlat.new()
	vp_sb.bg_color = Color.html("#0e1218")
	vp_sb.border_color = Color.html("#262f3b")
	vp_sb.set_border_width_all(1)
	vp_sb.set_corner_radius_all(5)
	vp_frame.add_theme_stylebox_override("panel", vp_sb)
	left_vb.add_child(vp_frame)

	_viewport_ctrl = SubViewportContainer.new()
	_viewport_ctrl.stretch = true
	_viewport_ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_viewport_ctrl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_viewport_ctrl.mouse_filter = Control.MOUSE_FILTER_STOP
	_viewport_ctrl.gui_input.connect(_on_viewport_gui_input)
	_viewport_ctrl.resized.connect(_update_projected_labels)
	vp_frame.add_child(_viewport_ctrl)

	# Crisp native 2D overlay layer on top of the 3D SubViewport (100% pixel-sharp text at any zoom!)
	_label_overlay = Control.new()
	_label_overlay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label_overlay.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_label_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label_overlay.clip_contents = true
	vp_frame.add_child(_label_overlay)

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
	_cam.far = 36000.0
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
	_preview_mat.set_shader_parameter("u_mix_lines", 0.0)
	_preview_mat.set_shader_parameter("u_biome_map_on", 0.0)
	_preview_mat.set_shader_parameter("u_stage_snow", _draft.get_stage_snow_vec4())

	_chunks_root = Node3D.new()
	_chunks_root.name = "PreviewLOD0Chunks"
	_sub_vp.add_child(_chunks_root)

	_status_lbl = Label.new()
	_status_lbl.text = "Drag: Orbit  ·  Wheel: Zoom  ·  Middle-Drag: Pan"
	_status_lbl.add_theme_font_size_override("font_size", 10)
	_status_lbl.add_theme_color_override("font_color", Color.html("#8894a6"))
	left_vb.add_child(_status_lbl)

	# --- RIGHT: Categorized Terrain Lab Controls, Custom Presets & Per-Slider Rarity Curves ---
	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(500, 0)
	var right_sb := StyleBoxFlat.new()
	right_sb.bg_color = Color.html("#171c23")
	right_sb.border_color = Color.html("#262f3b")
	right_sb.set_border_width_all(1)
	right_sb.set_corner_radius_all(5)
	right_sb.content_margin_left = 11
	right_sb.content_margin_right = 11
	right_sb.content_margin_top = 10
	right_sb.content_margin_bottom = 10
	right_panel.add_theme_stylebox_override("panel", right_sb)
	hsplit.add_child(right_panel)

	var right_vb := VBoxContainer.new()
	right_vb.add_theme_constant_override("separation", 8)
	right_panel.add_child(right_vb)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 5)
	right_vb.add_child(hdr)
	var hdr_lbl := Label.new()
	hdr_lbl.text = "Terrain Lab"
	hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_lbl.add_theme_font_size_override("font_size", 15)
	hdr_lbl.add_theme_color_override("font_color", Color.html("#e5b55c"))
	hdr.add_child(hdr_lbl)

	var smart_rnd_btn := Button.new()
	smart_rnd_btn.text = "Smart Random"
	smart_rnd_btn.add_theme_font_size_override("font_size", 10)
	smart_rnd_btn.modulate = Color.html("#ffe2a8")
	smart_rnd_btn.tooltip_text = "Randomize settings with correlated realistic parameters so every roll looks natural and playable"
	smart_rnd_btn.pressed.connect(_apply_smart_random)
	hdr.add_child(smart_rnd_btn)

	_adv_graphs_btn = Button.new()
	_adv_graphs_btn.text = "Graphs: OFF"
	_adv_graphs_btn.add_theme_font_size_override("font_size", 10)
	_adv_graphs_btn.tooltip_text = "Expand or collapse rarity distribution curves for all sliders"
	_adv_graphs_btn.pressed.connect(func() -> void:
		set_all_graphs_open(not _all_graphs_open)
	)
	hdr.add_child(_adv_graphs_btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.add_theme_font_size_override("font_size", 10)
	close_btn.tooltip_text = "Close Terrain Lab and apply changes (Esc)"
	close_btn.pressed.connect(func() -> void: close_studio(true))
	hdr.add_child(close_btn)

	# --- SCROLLABLE PRESET STRIP & STAGE BAR (Single-row scrollable preset buttons + Save/Del + Stage Tabs) ---
	var presets_card := PanelContainer.new()
	var pcsb := StyleBoxFlat.new()
	pcsb.bg_color = Color.html("#1b212a")
	pcsb.border_color = Color.html("#283240")
	pcsb.set_border_width_all(1)
	pcsb.set_corner_radius_all(5)
	pcsb.content_margin_left = 8
	pcsb.content_margin_right = 8
	pcsb.content_margin_top = 7
	pcsb.content_margin_bottom = 7
	presets_card.add_theme_stylebox_override("panel", pcsb)
	right_vb.add_child(presets_card)

	var presets_vb := VBoxContainer.new()
	presets_vb.add_theme_constant_override("separation", 5)
	presets_card.add_child(presets_vb)

	# Row 1: Horizontally Scrollable Preset Buttons Strip (Built-in + Saved Custom Presets)
	var preset_hdr_row := HBoxContainer.new()
	preset_hdr_row.add_theme_constant_override("separation", 6)
	presets_vb.add_child(preset_hdr_row)

	var preset_lbl := Label.new()
	preset_lbl.text = "PRESETS"
	preset_lbl.add_theme_font_size_override("font_size", 10)
	preset_lbl.add_theme_color_override("font_color", Color.html("#d4aa6a"))
	preset_hdr_row.add_child(preset_lbl)

	var preset_hint := Label.new()
	preset_hint.text = "scroll wheel or drag bar →"
	preset_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preset_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	preset_hint.add_theme_font_size_override("font_size", 9)
	preset_hint.add_theme_color_override("font_color", Color.html("#7f8999"))
	preset_hdr_row.add_child(preset_hint)

	_preset_scroll = ScrollContainer.new()
	_preset_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preset_scroll.custom_minimum_size = Vector2(0, 38)
	_preset_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_preset_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_preset_scroll.gui_input.connect(func(ev: InputEvent) -> void: _on_hscroll_wheel(_preset_scroll, ev))
	presets_vb.add_child(_preset_scroll)

	_preset_strip = HBoxContainer.new()
	_preset_strip.add_theme_constant_override("separation", 4)
	_preset_scroll.add_child(_preset_strip)

	# Row 2: Compact Save / Delete Custom Preset bar
	var custom_save_row := HBoxContainer.new()
	custom_save_row.add_theme_constant_override("separation", 4)
	presets_vb.add_child(custom_save_row)

	_preset_name_edit = LineEdit.new()
	_preset_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preset_name_edit.placeholder_text = "Save current settings as..."
	_preset_name_edit.add_theme_font_size_override("font_size", 10)
	_preset_name_edit.tooltip_text = "Type a name and click Save (or press Enter) to save all sliders, graphs & stage mixes"
	_preset_name_edit.text_submitted.connect(func(_t: String) -> void: _on_save_custom_preset())
	custom_save_row.add_child(_preset_name_edit)

	_save_preset_btn = Button.new()
	_save_preset_btn.text = "Save"
	_save_preset_btn.add_theme_font_size_override("font_size", 10)
	_save_preset_btn.tooltip_text = "Save current Terrain Lab sliders, graphs & stage mixes as a reusable preset"
	_save_preset_btn.pressed.connect(_on_save_custom_preset)
	custom_save_row.add_child(_save_preset_btn)

	_delete_preset_btn = Button.new()
	_delete_preset_btn.text = "Del"
	_delete_preset_btn.add_theme_font_size_override("font_size", 10)
	_delete_preset_btn.tooltip_text = "Delete the currently selected saved preset"
	_delete_preset_btn.disabled = true
	_delete_preset_btn.pressed.connect(_on_delete_custom_preset)
	custom_save_row.add_child(_delete_preset_btn)

	# Conditional Row 3: Preset Strength slider (only shown when a single built-in archetype is active)
	_preset_strength_row = HBoxContainer.new()
	_preset_strength_row.add_theme_constant_override("separation", 6)
	_preset_strength_row.visible = false
	presets_vb.add_child(_preset_strength_row)

	var ps_title := Label.new()
	ps_title.text = "Strength"
	ps_title.add_theme_font_size_override("font_size", 10)
	ps_title.add_theme_color_override("font_color", Color.html("#b9d4ff"))
	_preset_strength_row.add_child(ps_title)

	_preset_strength_slider = HSlider.new()
	_preset_strength_slider.scrollable = false
	_preset_strength_slider.min_value = 0.0
	_preset_strength_slider.max_value = 2.0
	_preset_strength_slider.step = 0.05
	_preset_strength_slider.value = 1.0
	_preset_strength_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preset_strength_slider.tooltip_text = "Dial how strongly this preset transforms terrain (0% = Classic · 100% = preset · 200% = amplified)"
	_preset_strength_slider.value_changed.connect(_on_global_preset_strength_changed)
	_preset_strength_row.add_child(_preset_strength_slider)

	_preset_strength_lbl = Label.new()
	_preset_strength_lbl.text = "100%"
	_preset_strength_lbl.custom_minimum_size = Vector2(36, 0)
	_preset_strength_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_preset_strength_lbl.add_theme_font_size_override("font_size", 10)
	_preset_strength_lbl.add_theme_color_override("font_color", Color.html("#ffd27d"))
	_preset_strength_row.add_child(_preset_strength_lbl)

	# Always-visible scrollable column containing the clean Stage Presets card at top AND all terrain sliders below!
	_global_scroll = ScrollContainer.new()
	_global_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_global_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_vb.add_child(_global_scroll)

	var controls_vb := VBoxContainer.new()
	controls_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls_vb.add_theme_constant_override("separation", 7)
	_global_scroll.add_child(controls_vb)

	# Per-Stage Preset Transitions Card (cleanly controlled by the ONE top-left stage bar!)
	_stage_mix_box = PanelContainer.new()
	_stage_mix_box.visible = true
	var smsb := StyleBoxFlat.new()
	smsb.bg_color = Color.html("#0d121c")
	smsb.border_color = Color.html("#4a6285")
	smsb.set_border_width_all(1)
	smsb.set_corner_radius_all(4)
	smsb.content_margin_left = 7
	smsb.content_margin_right = 7
	smsb.content_margin_top = 6
	smsb.content_margin_bottom = 6
	_stage_mix_box.add_theme_stylebox_override("panel", smsb)
	controls_vb.add_child(_stage_mix_box)

	var sm_vb := VBoxContainer.new()
	sm_vb.add_theme_constant_override("separation", 5)
	_stage_mix_box.add_child(sm_vb)

	var sm_hdr := HBoxContainer.new()
	sm_hdr.add_theme_constant_override("separation", 4)
	sm_vb.add_child(sm_hdr)

	_stage_mix_title = Label.new()
	_stage_mix_title.text = "STAGE II PRESETS"
	_stage_mix_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_mix_title.add_theme_font_size_override("font_size", 10)
	_stage_mix_title.add_theme_color_override("font_color", Color.html("#98a6b8"))
	sm_hdr.add_child(_stage_mix_title)

	_stage_lines_btn = Button.new()
	_stage_lines_btn.text = "Show Transitions"
	_stage_lines_btn.add_theme_font_size_override("font_size", 9)
	_stage_lines_btn.tooltip_text = "Show crisp red lines on the 3D terrain where presets transition across all selected stage(s)"
	_stage_lines_btn.pressed.connect(func() -> void:
		_show_mix_lines = not _show_mix_lines
		_update_mix_line_btn_style()
		_update_mix_line_overlay()
	)
	sm_hdr.add_child(_stage_lines_btn)
	_update_mix_line_btn_style()

	_stage_add_btn = Button.new()
	_stage_add_btn.text = "+ Add Preset"
	_stage_add_btn.add_theme_font_size_override("font_size", 9)
	_stage_add_btn.tooltip_text = "Add a preset to this stage (up to 3 presets)"
	_stage_add_btn.pressed.connect(func() -> void:
		_stage_picker_open = not _stage_picker_open
		if is_instance_valid(_stage_picker_box):
			_stage_picker_box.visible = _stage_picker_open
		if is_instance_valid(_stage_add_btn):
			_stage_add_btn.modulate = Color.html("#ffd27d") if _stage_picker_open else Color.WHITE
	)
	sm_hdr.add_child(_stage_add_btn)

	_stage_clear_btn = Button.new()
	_stage_clear_btn.text = "Clear"
	_stage_clear_btn.add_theme_font_size_override("font_size", 9)
	_stage_clear_btn.tooltip_text = "Clear this stage's presets and use the base terrain sliders below"
	_stage_clear_btn.pressed.connect(func() -> void:
		_stage_picker_open = false
		_draft.clear_stage_mix(_edit_scope)
		call_deferred("_finish_stage_mix_change", true)
	)
	sm_hdr.add_child(_stage_clear_btn)

	# Quick switch tabs inside the card ONLY when 2+ stages are selected (Ctrl+Click / All)
	_stage_subtabs_row = HBoxContainer.new()
	_stage_subtabs_row.visible = false
	_stage_subtabs_row.add_theme_constant_override("separation", 4)
	sm_vb.add_child(_stage_subtabs_row)

	# Compact per-stage vertical length slider (saved per preset!)
	var len_row := HBoxContainer.new()
	len_row.add_theme_constant_override("separation", 6)
	sm_vb.add_child(len_row)

	var len_title := Label.new()
	len_title.text = "Stage Length"
	len_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	len_title.add_theme_font_size_override("font_size", 9)
	len_title.add_theme_color_override("font_color", Color.html("#a4b3c9"))
	len_row.add_child(len_title)

	_stage_len_slider = HSlider.new()
	_stage_len_slider.scrollable = false
	_stage_len_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_len_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_stage_len_slider.min_value = 100.0
	_stage_len_slider.max_value = 3600.0
	_stage_len_slider.step = 25.0
	_stage_len_slider.value = 1408.0
	_stage_len_slider.tooltip_text = "Vertical climb length of this stage in meters (saved with each preset)"
	_stage_len_slider.value_changed.connect(func(v: float) -> void:
		_draft.set_stage_length(_edit_scope, v)
		if is_instance_valid(_stage_len_lbl):
			_stage_len_lbl.text = "%dm" % int(roundf(v))
		_active_preset = ""
		_active_preset_is_custom = false
		_draft.active_preset_name = ""
		_draft.active_preset_is_custom = false
		_update_preset_highlight()
		_update_stage_lengths_summary()
		_update_mix_line_overlay()
		_schedule_rebuild()
	)
	len_row.add_child(_stage_len_slider)

	_stage_len_lbl = Label.new()
	_stage_len_lbl.text = "1408m"
	_stage_len_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_stage_len_lbl.custom_minimum_size = Vector2(46, 0)
	_stage_len_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stage_len_lbl.add_theme_font_size_override("font_size", 10)
	_stage_len_lbl.add_theme_color_override("font_color", Color.html("#ffd27d"))
	len_row.add_child(_stage_len_lbl)

	# Compact per-stage Snow Coverage slider (instant live GPU update & saved per preset!)
	var snow_row := HBoxContainer.new()
	snow_row.add_theme_constant_override("separation", 6)
	sm_vb.add_child(snow_row)

	var snow_title := Label.new()
	snow_title.text = "Snow"
	snow_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	snow_title.custom_minimum_size = Vector2(58, 0)
	snow_title.add_theme_font_size_override("font_size", 9)
	snow_title.add_theme_color_override("font_color", Color.html("#a4b3c9"))
	snow_row.add_child(snow_title)

	_stage_snow_slider = HSlider.new()
	_stage_snow_slider.scrollable = false
	_stage_snow_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_snow_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_stage_snow_slider.min_value = 0.0
	_stage_snow_slider.max_value = 1.0
	_stage_snow_slider.step = 0.05
	_stage_snow_slider.value = 0.0
	_stage_snow_slider.tooltip_text = "Snow coverage amount for this stage (0% = bare · 100% = full snowpack · saved per preset)"
	_stage_snow_slider.value_changed.connect(func(v: float) -> void:
		_draft.set_stage_snow(_edit_scope, v)
		if is_instance_valid(_stage_snow_lbl):
			_stage_snow_lbl.text = "%d%%" % int(roundf(v * 100.0))
		_active_preset = ""
		_active_preset_is_custom = false
		_draft.active_preset_name = ""
		_draft.active_preset_is_custom = false
		_update_preset_highlight()
		if is_instance_valid(_preview_mat):
			_preview_mat.set_shader_parameter("u_stage_snow", _draft.get_stage_snow_vec4())
	)
	snow_row.add_child(_stage_snow_slider)

	_stage_snow_lbl = Label.new()
	_stage_snow_lbl.text = "0%"
	_stage_snow_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_stage_snow_lbl.custom_minimum_size = Vector2(46, 0)
	_stage_snow_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stage_snow_lbl.add_theme_font_size_override("font_size", 10)
	_stage_snow_lbl.add_theme_color_override("font_color", Color.html("#c4e2ff"))
	snow_row.add_child(_stage_snow_lbl)

	# Subtle per-stage Smooth Transitions toggle row (2D in-preset biome UI removed)
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 5)
	sm_vb.add_child(mode_row)

	_stage_smooth_btn = Button.new()
	_stage_smooth_btn.text = "Smooth: OFF"
	_stage_smooth_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_smooth_btn.add_theme_font_size_override("font_size", 9)
	_stage_smooth_btn.tooltip_text = "Blend gradually and organically across preset splits instead of a straight cut"
	_stage_smooth_btn.pressed.connect(func() -> void:
		var next_sm: bool = not _draft.is_stage_mix_smooth(_edit_scope)
		_draft.set_stage_mix_smooth(_edit_scope, next_sm)
		call_deferred("_finish_stage_mix_change", true)
	)
	mode_row.add_child(_stage_smooth_btn)
	_stage_biomes_btn = null

	# Compact border smooth slider between previous stage and this stage (S2/S3/S4)
	_stage_border_row = HBoxContainer.new()
	_stage_border_row.add_theme_constant_override("separation", 6)
	sm_vb.add_child(_stage_border_row)

	_stage_border_lbl_title = Label.new()
	_stage_border_lbl_title.text = "Stage Blend"
	_stage_border_lbl_title.custom_minimum_size = Vector2(72, 0)
	_stage_border_lbl_title.add_theme_font_size_override("font_size", 9)
	_stage_border_lbl_title.add_theme_color_override("font_color", Color.html("#e3c178"))
	_stage_border_row.add_child(_stage_border_lbl_title)

	_stage_border_slider = HSlider.new()
	_stage_border_slider.scrollable = false
	_stage_border_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_border_slider.min_value = 0.0
	_stage_border_slider.max_value = 400.0
	_stage_border_slider.step = 10.0
	_stage_border_slider.tooltip_text = "Extra smooth transition width (meters) across the border entering this stage"
	_stage_border_slider.value_changed.connect(func(v: float) -> void:
		_draft.set_stage_border_smooth(_edit_scope, v)
		if is_instance_valid(_stage_border_lbl):
			_stage_border_lbl.text = "Default" if v <= 0.5 else ("+%dm" % int(roundf(v)))
		if _last_custom_preset_name == "":
			_active_preset = ""
			_active_preset_is_custom = false
			_draft.active_preset_name = ""
			_draft.active_preset_is_custom = false
			_update_preset_highlight()
		_schedule_rebuild()
	)
	_stage_border_row.add_child(_stage_border_slider)

	_stage_border_lbl = Label.new()
	_stage_border_lbl.text = "Default"
	_stage_border_lbl.custom_minimum_size = Vector2(46, 0)
	_stage_border_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stage_border_lbl.add_theme_font_size_override("font_size", 9)
	_stage_border_lbl.add_theme_color_override("font_color", Color.html("#ffd27d"))
	_stage_border_row.add_child(_stage_border_lbl)

	# Inline horizontally scrollable preset picker strip (zero OptionButton popups -> 100% crash-proof!)
	_stage_picker_box = PanelContainer.new()
	_stage_picker_box.visible = false
	var spb := StyleBoxFlat.new()
	spb.bg_color = Color.html("#131a27")
	spb.border_color = Color.html("#4a6285")
	spb.set_border_width_all(1)
	spb.set_corner_radius_all(3)
	spb.content_margin_left = 5
	spb.content_margin_right = 5
	spb.content_margin_top = 4
	spb.content_margin_bottom = 4
	_stage_picker_box.add_theme_stylebox_override("panel", spb)
	sm_vb.add_child(_stage_picker_box)

	var sp_vb := VBoxContainer.new()
	sp_vb.add_theme_constant_override("separation", 3)
	_stage_picker_box.add_child(sp_vb)

	var sp_lbl := Label.new()
	sp_lbl.text = "Click a preset to add to this stage (scroll →):"
	sp_lbl.add_theme_font_size_override("font_size", 9)
	sp_lbl.add_theme_color_override("font_color", Color.html("#a7c6f5"))
	sp_vb.add_child(sp_lbl)

	_stage_picker_scroll = ScrollContainer.new()
	_stage_picker_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_picker_scroll.custom_minimum_size = Vector2(0, 36)
	_stage_picker_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_stage_picker_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_stage_picker_scroll.gui_input.connect(func(ev: InputEvent) -> void: _on_hscroll_wheel(_stage_picker_scroll, ev))
	sp_vb.add_child(_stage_picker_scroll)

	_stage_picker_strip = HBoxContainer.new()
	_stage_picker_strip.add_theme_constant_override("separation", 4)
	_stage_picker_scroll.add_child(_stage_picker_strip)

	_stage_mix_list = VBoxContainer.new()
	_stage_mix_list.add_theme_constant_override("separation", 4)
	sm_vb.add_child(_stage_mix_list)

	_stage_lines_legend = Label.new()
	_stage_lines_legend.visible = false
	_stage_lines_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stage_lines_legend.add_theme_font_size_override("font_size", 9)
	_stage_lines_legend.add_theme_color_override("font_color", Color.html("#ff9c9c"))
	sm_vb.add_child(_stage_lines_legend)

	# Subtle divider header for the Base Terrain Sliders / Selected Stage Preset Zone
	var base_hdr_row := HBoxContainer.new()
	base_hdr_row.add_theme_constant_override("separation", 6)
	controls_vb.add_child(base_hdr_row)

	_base_sliders_hdr = Label.new()
	_base_sliders_hdr.text = "BASE TERRAIN SLIDERS (used by stages without presets)"
	_base_sliders_hdr.visible = false
	_base_sliders_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_base_sliders_hdr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_base_sliders_hdr.add_theme_font_size_override("font_size", 9)
	_base_sliders_hdr.add_theme_color_override("font_color", Color.html("#8e9db5"))
	base_hdr_row.add_child(_base_sliders_hdr)

	_base_sliders_done_btn = Button.new()
	_base_sliders_done_btn.text = "Base Sliders"
	_base_sliders_done_btn.visible = false
	_base_sliders_done_btn.add_theme_font_size_override("font_size", 9)
	_base_sliders_done_btn.tooltip_text = "Stop editing this stage preset zone and return to base terrain sliders"
	_base_sliders_done_btn.pressed.connect(func() -> void:
		_selected_mix_card_idx = -1
		_refresh_scope_and_stage_mix_ui()
		_sync_controls()
	)
	base_hdr_row.add_child(_base_sliders_done_btn)

	_graph_bindings.clear()
	_category_meta.clear()

	# Category 1: REALISTIC MOUNTAIN GEOLOGY (new physics-based mountain architecture!)
	var cat_geol: VBoxContainer = _add_category(
		controls_vb,
		"geology",
		"REALISTIC MOUNTAIN GEOLOGY",
		["terrain_realism", "massif_architecture", "cliff_headwalls", "erosion_gullies"],
		true,
		Color.html("#5f4c30")
	)
	_add_slider(cat_geol, "Alpine Realism (Physics)", "terrain_realism", 0.00, 2.00, 0.05, "%", true, true, "Stylized", "Realistic", "Replaces round bowls & stray walls with concave talus aprons, angular ridges & rough rock crags (0% = stylized)")
	_add_slider(cat_geol, "Massif Architecture", "massif_architecture", 0.00, 2.00, 0.05, "%", true, true, "Uniform Ramp", "Giant Massifs", "Breaks up the single big slope into independent multi-sided mountains, connecting cols & deep glacial valleys")
	_add_slider(cat_geol, "Cliff Headwalls & Benches", "cliff_headwalls", 0.00, 2.00, 0.05, "%", true, true, "Smooth Flanks", "Sheer Cliffs", "Sculpts tilted sheer rock cliff bands & flat snow-catching alpine benches directly out of mountain sides")
	_add_slider(cat_geol, "Erosion Gullies & Chutes", "erosion_gullies", 0.00, 2.00, 0.05, "%", true, true, "Uneroded", "Deep Couloirs", "Carves downhill avalanche couloirs, drainage chutes & sharp rocky buttress ribs into steep mountain flanks")

	# Category 2: PRIMARY SHAPE & SCALE
	var cat_shape: VBoxContainer = _add_category(
		controls_vb,
		"shape",
		"PRIMARY SHAPE & SCALE",
		["hill_height", "hill_scale", "hill_spacing", "hill_variation"],
		true
	)
	_add_slider(cat_shape, "Hill Height", "hill_height", 0.10, 5.00, 0.05, "x", false, true, "Valleys", "Tall Peaks", "Overall vertical relief multiplier (Graph Y=0% flattens area, Y=100% reaches full height)")
	_add_slider(cat_shape, "Hill Size (Length)", "hill_scale", 0.30, 5.00, 0.05, "x", false, true, "Compact", "Wide Hills", "Horizontal footprint length & width of hills and mountain features")
	_add_slider(cat_shape, "Hill Spacing (Dynamic × Mult)", "hill_spacing", 0.25, 5.00, 0.05, "x", false, true, "Tight", "Wide Gaps", "Automatically widens distance between larger hills, amplified or tightened by this multiplier")
	_add_slider(cat_shape, "Small ↔ Big Variation", "hill_variation", 0.00, 2.50, 0.05, "%", true, true, "Small Hills", "Big Massifs", "Contrast between modest small hills and towering hero peaks")

	# Category 3: BIOMES & SILHOUETTE
	var cat_biome: VBoxContainer = _add_category(
		controls_vb,
		"biomes",
		"BIOMES & SILHOUETTE",
		["biome_balance", "hill_randomness", "hill_spikiness", "stacked_hill_chance"],
		true
	)
	_add_slider(cat_biome, "Walkable ↔ Steep Biomes", "biome_balance", -2.50, 2.50, 0.05, "%", true, true, "Walkable", "Steep Cliff", "Shifts regional balance between open drivable basins and dense steep mountain zones")
	_add_slider(cat_biome, "Shape Randomness", "hill_randomness", 0.00, 2.50, 0.05, "%", true, true, "Smooth", "Wild Noisy", "0% = smooth circular domes · 50% = classic baseline · 100%+ = wild multi-octave fractured shapes")
	_add_slider(cat_biome, "Hill Spikiness", "hill_spikiness", 0.00, 2.50, 0.05, "%", true, true, "Rounded", "Sharp Spires", "0% = broad rounded domes · 50% = balanced · 100%+ = sharp alpine spires")
	_add_slider(cat_biome, "Hill-on-Hill Chance", "stacked_hill_chance", 0.00, 2.50, 0.05, "%", true, true, "Rare", "Frequent", "Likelihood of spawning secondary hills & peaks on top of already-large primary hills")

	# Category 4: WORLD & SEED
	var cat_world: VBoxContainer = _add_category(
		controls_vb,
		"world",
		"WORLD & SEED",
		["overall_steepness", "terrain_seed"],
		true
	)
	_add_slider(cat_world, "Overall Steepness", "overall_steepness", 0.15, 5.00, 0.05, "x", false, true, "Gentle", "Steep", "Global base ramp slope angle (use Graph to control how much of the mountain is gentle plateaus vs steep climbing walls)")

	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 6)
	cat_world.add_child(seed_row)
	var seed_vb := VBoxContainer.new()
	seed_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_row.add_child(seed_vb)
	_add_slider(seed_vb, "Noise Seed", "terrain_seed", 1.0, 9999.0, 1.0, "", false, false, "Low", "High", "Randomizes mountain placement while preserving all slider parameters")
	var rnd_seed_btn := Button.new()
	rnd_seed_btn.text = "Random"
	rnd_seed_btn.add_theme_font_size_override("font_size", 11)
	rnd_seed_btn.pressed.connect(func() -> void:
		_draft.terrain_seed = randi_range(1, 9999)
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
	_apply_btn.add_theme_font_size_override("font_size", 13)
	var ap_n := StyleBoxFlat.new()
	ap_n.bg_color = Color.html("#e5b55c")
	ap_n.set_corner_radius_all(5)
	ap_n.content_margin_left = 10
	ap_n.content_margin_right = 10
	ap_n.content_margin_top = 6
	ap_n.content_margin_bottom = 6
	var ap_h := ap_n.duplicate() as StyleBoxFlat
	ap_h.bg_color = Color.html("#f2c774")
	var ap_p := ap_n.duplicate() as StyleBoxFlat
	ap_p.bg_color = Color.html("#cf9e46")
	_apply_btn.add_theme_stylebox_override("normal", ap_n)
	_apply_btn.add_theme_stylebox_override("hover", ap_h)
	_apply_btn.add_theme_stylebox_override("pressed", ap_p)
	_apply_btn.add_theme_color_override("font_color", Color.html("#13171d"))
	_apply_btn.add_theme_color_override("font_hover_color", Color.html("#0d1015"))
	_apply_btn.add_theme_color_override("font_pressed_color", Color.html("#0d1015"))
	_apply_btn.pressed.connect(func() -> void:
		_initial_snapshot = _draft.to_json_string()
		apply_requested.emit(_draft.clone())
		_status_lbl.text = "Applied current Terrain Lab parameters to live mountain!"
	)
	act_row.add_child(_apply_btn)

	var reset_btn := Button.new()
	reset_btn.text = "Reset Default"
	reset_btn.tooltip_text = "Restore the signature 4-stage Eternity game default (all stages & seed 101)"
	reset_btn.pressed.connect(func() -> void:
		_draft.reset_terrain_defaults()
		_active_preset = "Eternity"
		_active_preset_is_custom = false
		_active_preset_base = {}
		_preset_strength = 1.0
		_update_preset_highlight()
		_refresh_scope_and_stage_mix_ui()
		_sync_controls()
		_schedule_rebuild()
		if is_instance_valid(_status_lbl):
			_status_lbl.text = "Restored 'Eternity ★' (Game Default) — click Apply to World to update live mountain!"
	)
	act_row.add_child(reset_btn)

	_copy_btn = Button.new()
	_copy_btn.text = "Copy JSON"
	_copy_btn.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(_draft.to_json_string())
		_status_lbl.text = "Copied Terrain Lab settings JSON to clipboard!"
	)
	act_row.add_child(_copy_btn)

	_reload_presets_dropdown()
	_refresh_scope_and_stage_mix_ui()
	_update_toolbar_state()
	_sync_controls()


func _recommended_orbit_dist(slice_m: float) -> float:
	return clampf(slice_m * 1.12, 95.0, 11500.0)


func _add_category(
	parent: VBoxContainer,
	cat_id: String,
	title: String,
	props: Array,
	start_open: bool = true,
	border_col: Color = Color.html("#323a47")
) -> VBoxContainer:
	var card := PanelContainer.new()
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color.html("#1a2029")
	csb.border_color = Color.html("#26303d")
	csb.set_border_width_all(1)
	csb.set_corner_radius_all(5)
	csb.content_margin_left = 8
	csb.content_margin_right = 8
	csb.content_margin_top = 6
	csb.content_margin_bottom = 7
	card.add_theme_stylebox_override("panel", csb)
	parent.add_child(card)

	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 6)
	card.add_child(wrap)

	var hdr_btn := Button.new()
	hdr_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	hdr_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_btn.add_theme_font_size_override("font_size", 12)
	hdr_btn.add_theme_color_override("font_color", Color.html("#98a6b8"))
	hdr_btn.add_theme_color_override("font_hover_color", Color.html("#eef4fc"))
	var hsb := StyleBoxFlat.new()
	hsb.bg_color = Color(0, 0, 0, 0)
	hsb.set_corner_radius_all(3)
	hsb.content_margin_left = 2
	hsb.content_margin_right = 2
	hsb.content_margin_top = 2
	hsb.content_margin_bottom = 2
	hdr_btn.add_theme_stylebox_override("normal", hsb)
	var hsb_hov := hsb.duplicate() as StyleBoxFlat
	hsb_hov.bg_color = Color.html("#212938")
	hdr_btn.add_theme_stylebox_override("hover", hsb_hov)
	hdr_btn.add_theme_stylebox_override("pressed", hsb_hov)
	wrap.add_child(hdr_btn)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	body.visible = start_open
	wrap.add_child(body)

	_category_meta[cat_id] = {
		"btn": hdr_btn,
		"body": body,
		"title": title,
		"props": props,
	}
	hdr_btn.pressed.connect(func() -> void:
		body.visible = not body.visible
		_refresh_category_headers()
	)
	_refresh_category_headers()
	return body


func set_category_open(cat_id: String, is_open: bool) -> void:
	if not _category_meta.has(cat_id):
		return
	var meta: Dictionary = _category_meta[cat_id]
	var body: Control = meta["body"]
	body.visible = is_open
	_refresh_category_headers()


func _refresh_category_headers() -> void:
	var def_s := AscentSettings.new()
	for cat_id in _category_meta.keys():
		var meta: Dictionary = _category_meta[cat_id]
		var btn: Button = meta["btn"]
		var body: Control = meta["body"]
		var title: String = str(meta["title"])
		var props: Array = meta["props"]
		var mod_cnt: int = 0
		for p in props:
			var pn: String = str(p)
			var is_diff: bool = false
			if pn == "terrain_seed":
				is_diff = (_draft.terrain_seed != def_s.terrain_seed)
			else:
				is_diff = not is_equal_approx(float(_draft.get(pn)), float(def_s.get(pn)))
			if is_diff or not _draft.is_curve_linear(pn):
				mod_cnt += 1
		var arrow: String = "▼" if body.visible else "▶"
		if mod_cnt > 0:
			btn.text = "%s  %s  (%d custom)" % [arrow, title, mod_cnt]
		else:
			btn.text = "%s  %s" % [arrow, title]


func _on_hscroll_wheel(sc: ScrollContainer, event: InputEvent) -> void:
	if not is_instance_valid(sc) or not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
		sc.scroll_horizontal = maxi(0, sc.scroll_horizontal - 48)
		sc.accept_event()
	elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		sc.scroll_horizontal += 48
		sc.accept_event()


func _make_preset_chip_btn(label_txt: String, is_custom: bool, tip_txt: String) -> Button:
	var btn := Button.new()
	btn.text = label_txt
	btn.add_theme_font_size_override("font_size", 10)
	btn.tooltip_text = tip_txt
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.html("#15202b") if is_custom else Color.html("#1a1f29")
	sb.border_color = Color.html("#3a6378") if is_custom else Color.html("#3a404d")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	var sb_hov := sb.duplicate() as StyleBoxFlat
	sb_hov.bg_color = Color.html("#1f3040") if is_custom else Color.html("#252c3b")
	sb_hov.border_color = Color.html("#72b9db") if is_custom else Color.html("#73819c")
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb_hov)
	btn.add_theme_stylebox_override("pressed", sb_hov)
	btn.add_theme_color_override("font_color", Color.html("#b9ebff") if is_custom else Color.html("#dce2ec"))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	return btn


func _reload_presets_dropdown(select_name: String = "", select_is_custom: bool = false) -> void:
	_custom_presets = AscentSettings.load_custom_presets()
	if not is_instance_valid(_preset_strip):
		return
	for ch in _preset_strip.get_children():
		ch.queue_free()
	_preset_btns.clear()

	var builtins: Dictionary = AscentSettings.get_builtin_presets()
	var builtin_order := [
		["Eternity", "Eternity ★", "Default 4-stage climb (S2 Classic/Alpine Ridge · S3 Alpine Ridge/True Alpine · S4 True Alpine)"],
		["Classic", "Classic", "Clean stylized baseline terrain across all stages"],
		["Alpine Ridge", "Alpine Ridge", "Balanced realistic alpine ridges, massifs & chutes"],
		["True Alpine", "True Alpine", "Dramatic multi-sided alpine massifs & high-relief ridges"],
	]
	for bo in builtin_order:
		var bkey: String = str(bo[0])
		if not builtins.has(bkey):
			continue
		var btn := _make_preset_chip_btn(str(bo[1]), false, str(bo[2]))
		var cap_name: String = bkey
		btn.pressed.connect(func() -> void: call_deferred("_on_preset_chip_clicked", "builtin", cap_name))
		_preset_strip.add_child(btn)
		_preset_btns.append({"kind": "builtin", "name": bkey, "btn": btn})

	var cnames: Array = _custom_presets.keys()
	cnames.sort()
	if not cnames.is_empty():
		var sep := VSeparator.new()
		_preset_strip.add_child(sep)
		for cn in cnames:
			var nm: String = str(cn)
			var cbtn := _make_preset_chip_btn(nm, true, "Load your saved preset '%s'" % nm)
			var cap_cname: String = nm
			cbtn.pressed.connect(func() -> void: call_deferred("_on_preset_chip_clicked", "custom", cap_cname))
			_preset_strip.add_child(cbtn)
			_preset_btns.append({"kind": "custom", "name": nm, "btn": cbtn})

	if select_name != "":
		_active_preset = select_name
		_active_preset_is_custom = select_is_custom
	_update_preset_highlight()


func _on_preset_chip_clicked(kind: String, pname: String) -> void:
	if kind == "builtin":
		var builtins: Dictionary = AscentSettings.get_builtin_presets()
		if not builtins.has(pname):
			return
		_apply_named_preset(pname, (builtins[pname] as Dictionary).duplicate(true), false)
	elif kind == "custom":
		if not _custom_presets.has(pname):
			return
		var pdict: Dictionary = (_custom_presets[pname] as Dictionary).duplicate(true)
		if is_instance_valid(_preset_name_edit):
			_preset_name_edit.text = pname
		_apply_named_preset(pname, pdict, true)


func _on_save_custom_preset() -> void:
	if not is_instance_valid(_preset_name_edit):
		return
	var pname: String = _preset_name_edit.text.strip_edges()
	if pname == "" and _last_custom_preset_name != "":
		pname = _last_custom_preset_name
		_preset_name_edit.text = pname
	if pname == "":
		pname = "Preset %d" % (_custom_presets.size() + 1)
		_preset_name_edit.text = pname
	var existed: bool = _custom_presets.has(pname)
	if AscentSettings.save_custom_preset(pname, _draft):
		_last_custom_preset_name = pname
		_draft.active_preset_name = pname
		_draft.active_preset_is_custom = true
		_reload_presets_dropdown(pname, true)
		_refresh_scope_and_stage_mix_ui()
		if is_instance_valid(_status_lbl):
			if existed:
				_status_lbl.text = "Updated preset '%s' (sliders, stage lengths & mixes)!" % pname
			else:
				_status_lbl.text = "Saved preset '%s' (sliders, stage lengths & mixes)!" % pname
	elif is_instance_valid(_status_lbl):
		_status_lbl.text = "Could not save preset '%s'." % pname


func _on_delete_custom_preset() -> void:
	var pname: String = _active_preset if (_active_preset_is_custom and _active_preset != "") else _last_custom_preset_name
	if pname == "":
		return
	if AscentSettings.delete_custom_preset(pname):
		_active_preset = ""
		_active_preset_is_custom = false
		_last_custom_preset_name = ""
		_draft.active_preset_name = ""
		_draft.active_preset_is_custom = false
		_reload_presets_dropdown("", false)
		_refresh_scope_and_stage_mix_ui()
		if is_instance_valid(_preset_name_edit) and _preset_name_edit.text.strip_edges() == pname:
			_preset_name_edit.text = ""
		if is_instance_valid(_status_lbl):
			_status_lbl.text = "Deleted saved preset '%s'." % pname


func _on_stage_btn_clicked(sk: String) -> void:
	var order: Array[String] = ["s1", "s2", "s3", "s4"]
	var ctrl_held: bool = Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META)
	if sk == "all":
		_selected_stages = ["s1", "s2", "s3", "s4"]
		if not (_edit_scope in _selected_stages):
			_edit_scope = "s1"
		_view_span_frac = 1.0
	elif ctrl_held:
		if _selected_stages.size() == 4:
			_selected_stages = [sk]
			_edit_scope = sk
		elif sk in _selected_stages:
			if _selected_stages.size() > 1:
				_selected_stages.erase(sk)
				if _edit_scope == sk:
					_edit_scope = _selected_stages[0]
		else:
			_selected_stages.append(sk)
			_edit_scope = sk
		var sorted_sel: Array[String] = []
		for k in order:
			if k in _selected_stages:
				sorted_sel.append(k)
		_selected_stages = sorted_sel
		if _selected_stages.size() >= 2:
			_view_span_frac = 1.0
	else:
		_selected_stages = [sk]
		_edit_scope = sk
	_stage_picker_open = false
	_card_biome_picker_idx = -1
	_selected_mix_card_idx = -1
	_pan_offset = Vector3.ZERO
	_update_toolbar_state()
	_refresh_scope_and_stage_mix_ui()
	_sync_controls()
	rebuild_preview(true)


func _stage_alt_window_for(sk: String, bnds: AscentSettings.StageBounds) -> Vector2:
	match sk:
		"s1":
			return Vector2(0.0, maxf(10.0, bnds.II))
		"s2":
			return Vector2(bnds.II, maxf(bnds.II + 10.0, bnds.III))
		"s3":
			return Vector2(bnds.III, maxf(bnds.III + 10.0, bnds.IV))
		"s4":
			var s4_len: float = maxf(80.0, roundf(_draft.stage4_length * _draft.stage_length_scale))
			return Vector2(bnds.IV, bnds.IV + s4_len)
	return Vector2(0.0, maxf(10.0, bnds.II))


func _update_stage_lengths_summary() -> void:
	if not is_instance_valid(_stage_lengths_lbl):
		return
	var s: float = _draft.stage_length_scale
	var l1: int = int(roundf(_draft.stage1_length * s))
	var l2: int = int(roundf(_draft.stage2_length * s))
	var l3: int = int(roundf(_draft.stage3_length * s))
	var l4: int = int(roundf(_draft.stage4_length * s))
	var tot: int = l1 + l2 + l3 + l4
	_stage_lengths_lbl.text = "S1 %dm · S2 %dm · S3 %dm · S4 %dm  |  Total %dm" % [l1, l2, l3, l4, tot]


func _refresh_scope_and_stage_mix_ui() -> void:
	if _selected_stages.is_empty():
		_selected_stages = ["s2"]
	if not (_edit_scope in _selected_stages):
		_edit_scope = _selected_stages[0]

	_update_toolbar_state()

	var entries: Array = _draft.get_stage_mix(_edit_scope)
	if _selected_mix_card_idx >= entries.size():
		_selected_mix_card_idx = -1

	if is_instance_valid(_preset_strength_row):
		_preset_strength_row.visible = (not _active_preset_base.is_empty()) and (not _active_preset_is_custom) and (_active_preset != "Classic") and (_active_preset != "Eternity")
	if is_instance_valid(_stage_mix_box):
		_stage_mix_box.visible = true
	if is_instance_valid(_base_sliders_hdr):
		_base_sliders_hdr.visible = true
		if _selected_mix_card_idx >= 0 and _selected_mix_card_idx < entries.size():
			var sel_ed: Dictionary = entries[_selected_mix_card_idx] as Dictionary
			var sel_nm: String = str(sel_ed.get("name", "Preset"))
			var tot_sel: float = 0.0
			for se in entries:
				tot_sel += maxf(1.0, float((se as Dictionary).get("weight", 100.0)))
			var cum_sel: float = 0.0
			for si_k in range(_selected_mix_card_idx):
				cum_sel += 100.0 * maxf(1.0, float((entries[si_k] as Dictionary).get("weight", 100.0))) / maxf(1.0, tot_sel)
			var w_sel: float = 100.0 * maxf(1.0, float(sel_ed.get("weight", 100.0))) / maxf(1.0, tot_sel)
			var pct_a: int = int(roundf(cum_sel))
			var pct_b: int = 100 if _selected_mix_card_idx == entries.size() - 1 else int(roundf(cum_sel + w_sel))
			_base_sliders_hdr.text = "EDITING %s · %d. %s (%d%%→%d%%) — sliders below change only this zone" % [_edit_scope.to_upper(), _selected_mix_card_idx + 1, sel_nm, pct_a, pct_b]
			_base_sliders_hdr.add_theme_color_override("font_color", Color.html("#ffd27d"))
		elif entries.is_empty():
			_base_sliders_hdr.text = "BASE TERRAIN SLIDERS (this stage uses 100% of these)"
			_base_sliders_hdr.add_theme_color_override("font_color", Color.html("#8e9db5"))
		else:
			_base_sliders_hdr.text = "LOCKED — click a preset card above to edit its sliders"
			_base_sliders_hdr.add_theme_color_override("font_color", Color.html("#d4935d"))
	if is_instance_valid(_base_sliders_done_btn):
		_base_sliders_done_btn.visible = (_selected_mix_card_idx >= 0 and _selected_mix_card_idx < entries.size())
	_update_slider_lock_state()

	var roman := {"s1": "I", "s2": "II", "s3": "III", "s4": "IV"}
	if is_instance_valid(_stage_mix_title):
		_stage_mix_title.text = "STAGE %s PRESETS" % str(roman.get(_edit_scope, ""))
	var cur_stage_len: float = _draft.get_stage_length(_edit_scope)
	if is_instance_valid(_stage_len_slider):
		_stage_len_slider.set_value_no_signal(clampf(cur_stage_len, _stage_len_slider.min_value, _stage_len_slider.max_value))
	if is_instance_valid(_stage_len_lbl):
		_stage_len_lbl.text = "%dm" % int(roundf(cur_stage_len))
	var cur_stage_snow: float = _draft.get_stage_snow(_edit_scope)
	if is_instance_valid(_stage_snow_slider):
		_stage_snow_slider.set_value_no_signal(clampf(cur_stage_snow, 0.0, 1.0))
	if is_instance_valid(_stage_snow_lbl):
		_stage_snow_lbl.text = "%d%%" % int(roundf(cur_stage_snow * 100.0))
	if is_instance_valid(_preview_mat):
		_preview_mat.set_shader_parameter("u_stage_snow", _draft.get_stage_snow_vec4())
	_update_stage_lengths_summary()

	# Show mini stage sub-tabs ONLY when multiple stages are selected (Ctrl+Click or All)
	if is_instance_valid(_stage_subtabs_row):
		for ch in _stage_subtabs_row.get_children():
			ch.queue_free()
		_stage_subtabs_row.visible = (_selected_stages.size() > 1)
		if _selected_stages.size() > 1:
			var sub_lbl := Label.new()
			sub_lbl.text = "Editing:"
			sub_lbl.add_theme_font_size_override("font_size", 9)
			sub_lbl.add_theme_color_override("font_color", Color.html("#8d99ad"))
			_stage_subtabs_row.add_child(sub_lbl)
			for sk in _selected_stages:
				var sb := Button.new()
				var has_m: bool = not _draft.get_stage_mix(sk).is_empty()
				sb.text = ("%s*" % sk.to_upper()) if has_m else sk.to_upper()
				sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				sb.add_theme_font_size_override("font_size", 9)
				sb.modulate = Color.html("#ffd27d") if sk == _edit_scope else Color.WHITE
				var cap_s: String = sk
				sb.pressed.connect(func() -> void:
					_edit_scope = cap_s
					_stage_picker_open = false
					_card_biome_picker_idx = -1
					_selected_mix_card_idx = -1
					_refresh_scope_and_stage_mix_ui()
					_sync_controls()
				)
				_stage_subtabs_row.add_child(sb)

	var biomes_on: bool = _draft.is_stage_biomes_enabled(_edit_scope)
	var smooth_on: bool = _draft.is_stage_mix_smooth(_edit_scope)
	if is_instance_valid(_stage_smooth_btn):
		_stage_smooth_btn.disabled = (entries.size() < 2)
	if is_instance_valid(_stage_biomes_btn):
		_stage_biomes_btn.disabled = entries.is_empty()
	_update_smooth_and_biomes_btn_styles(smooth_on, biomes_on)

	if is_instance_valid(_stage_border_row):
		var show_bdr: bool = (_edit_scope in ["s2", "s3", "s4"])
		_stage_border_row.visible = show_bdr
		if show_bdr:
			var prev_s := {"s2": "S1→S2", "s3": "S2→S3", "s4": "S3→S4"}
			if is_instance_valid(_stage_border_lbl_title):
				_stage_border_lbl_title.text = "%s Blend" % str(prev_s[_edit_scope])
			var bv: float = _draft.get_stage_border_smooth(_edit_scope)
			if is_instance_valid(_stage_border_slider):
				_stage_border_slider.set_value_no_signal(bv)
			if is_instance_valid(_stage_border_lbl):
				_stage_border_lbl.text = "Default" if bv <= 0.5 else ("+%dm" % int(roundf(bv)))

	if not is_instance_valid(_stage_mix_list):
		_update_mix_line_overlay()
		return

	if entries.size() >= 3:
		_stage_picker_open = false
	if _card_biome_picker_idx >= entries.size() or not biomes_on:
		_card_biome_picker_idx = -1
	if is_instance_valid(_stage_picker_box):
		_stage_picker_box.visible = _stage_picker_open
	if is_instance_valid(_stage_clear_btn):
		_stage_clear_btn.disabled = entries.is_empty()
	if is_instance_valid(_stage_add_btn):
		_stage_add_btn.disabled = (entries.size() >= 3)
		_stage_add_btn.modulate = Color.html("#ffd27d") if _stage_picker_open else Color.WHITE

	if is_instance_valid(_stage_picker_strip):
		for ch in _stage_picker_strip.get_children():
			ch.queue_free()
		var cur_btn := _make_preset_chip_btn("Current Sliders", false, "Add your current base sliders to this stage")
		cur_btn.pressed.connect(func() -> void: call_deferred("_add_preset_to_stage_mix", "current", "Current Sliders"))
		_stage_picker_strip.add_child(cur_btn)
		var builtins: Dictionary = AscentSettings.get_builtin_presets()
		for bname in ["Alpine Ridge", "True Alpine", "Classic"]:
			if builtins.has(bname):
				var bchip := _make_preset_chip_btn(bname, false, "Add '%s' to this stage" % bname)
				var cap_bn: String = bname
				bchip.pressed.connect(func() -> void: call_deferred("_add_preset_to_stage_mix", "builtin", cap_bn))
				_stage_picker_strip.add_child(bchip)
		var cnames: Array = _custom_presets.keys()
		cnames.sort()
		for cn in cnames:
			var cnm: String = str(cn)
			var cchip := _make_preset_chip_btn(cnm, true, "Add your saved preset '%s' to this stage" % cnm)
			var cap_cn: String = cnm
			cchip.pressed.connect(func() -> void: call_deferred("_add_preset_to_stage_mix", "custom", cap_cn))
			_stage_picker_strip.add_child(cchip)

	for ch in _stage_mix_list.get_children():
		ch.queue_free()

	if entries.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "Using base terrain sliders below · click '+ Add Preset' to assign up to 3 presets along this stage."
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.add_theme_font_size_override("font_size", 9)
		empty_lbl.add_theme_color_override("font_color", Color.html("#8d96a6"))
		_stage_mix_list.add_child(empty_lbl)
		_update_mix_line_overlay()
		return

	var total_w: float = 0.0
	for e in entries:
		total_w += maxf(1.0, float((e as Dictionary).get("weight", 100.0)))

	var seg_names: Array[String] = []
	var seg_weights: Array[float] = []
	for e in entries:
		var ed_s: Dictionary = e as Dictionary
		var sname: String = str(ed_s.get("name", "Preset"))
		if biomes_on and ed_s.has("biomes") and ed_s["biomes"] is Array and (ed_s["biomes"] as Array).size() >= 2:
			sname = "%s (%dB)" % [sname, (ed_s["biomes"] as Array).size()]
		seg_names.append(sname)
		seg_weights.append(100.0 * maxf(1.0, float(ed_s.get("weight", 100.0))) / maxf(1.0, total_w))

	var split_bar: StageSplitBar = null
	if entries.size() >= 2:
		split_bar = StageSplitBar.new()
		split_bar.smooth_mode = smooth_on
		split_bar.smooth_width = _draft.get_stage_mix_smooth_width(_edit_scope)
		split_bar.set_segments(seg_names, seg_weights)
		split_bar.segments_swapped.connect(_swap_stage_presets)
		split_bar.smooth_width_changed.connect(func(hw: float) -> void:
			_draft.set_stage_mix_smooth_width(_edit_scope, hw)
			_update_smooth_and_biomes_btn_styles(true, false)
			_update_mix_line_overlay()
			_schedule_rebuild()
		)
		_stage_mix_list.add_child(split_bar)

	var row_refs: Array[Dictionary] = []
	var update_row_labels := func(cur_arr: Array) -> void:
		var tot_l: float = 0.0
		for ce in cur_arr:
			tot_l += maxf(1.0, float((ce as Dictionary).get("weight", 50.0)))
		var cum_pct: float = 0.0
		var next_w_arr: Array[float] = []
		for oi in mini(cur_arr.size(), row_refs.size()):
			var w_pct: float = 100.0 * maxf(1.0, float((cur_arr[oi] as Dictionary).get("weight", 50.0))) / maxf(1.0, tot_l)
			next_w_arr.append(w_pct)
			var p_start: int = int(roundf(cum_pct))
			cum_pct += w_pct
			var p_end: int = 100 if oi == cur_arr.size() - 1 else int(roundf(cum_pct))
			var rl_i: Label = row_refs[oi]["mix_lbl"]
			if is_instance_valid(rl_i):
				if cur_arr.size() == 1:
					rl_i.text = "0%→100%"
				else:
					rl_i.text = "%d%%→%d%% (%d%%)" % [p_start, p_end, int(roundf(w_pct))]
		if is_instance_valid(split_bar):
			split_bar.set_segments(seg_names, next_w_arr)

	var running_pct: float = 0.0
	for idx in entries.size():
		var ed: Dictionary = entries[idx] as Dictionary
		var ename: String = str(ed.get("name", "Preset"))
		var pct: float = seg_weights[idx]
		var r_start: int = int(roundf(running_pct))
		running_pct += pct
		var r_end: int = 100 if idx == entries.size() - 1 else int(roundf(running_pct))
		var sub_biomes: Array = []
		if ed.has("biomes") and ed["biomes"] is Array:
			sub_biomes = ed["biomes"] as Array

		var is_card_sel: bool = (idx == _selected_mix_card_idx)
		var row_card := DraggablePresetCard.new()
		row_card.card_idx = idx
		row_card.preset_label = ename
		row_card.can_drag = (entries.size() >= 2)
		var cap_click_i: int = idx
		row_card.card_clicked.connect(func(ci: int) -> void:
			_selected_mix_card_idx = ci
			_refresh_scope_and_stage_mix_ui()
			_sync_controls()
		)
		if entries.size() >= 2:
			row_card.tooltip_text = "Click to edit this preset's sliders for this %% zone · Drag onto another card to swap order"
			row_card.swap_requested.connect(_swap_stage_presets)
		else:
			row_card.tooltip_text = "Click to edit this preset's sliders for this stage"
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = Color.html("#1e293d") if is_card_sel else Color.html("#131924")
		rsb.border_color = Color.html("#ffd27d") if is_card_sel else Color.html("#2f3b52")
		rsb.set_border_width_all(2 if is_card_sel else 1)
		rsb.set_corner_radius_all(3)
		rsb.content_margin_left = 6
		rsb.content_margin_right = 5
		rsb.content_margin_top = 4
		rsb.content_margin_bottom = 4
		row_card.setup_styles(rsb)
		_stage_mix_list.add_child(row_card)

		var rvb := VBoxContainer.new()
		rvb.add_theme_constant_override("separation", 3)
		row_card.add_child(rvb)

		var top_r := HBoxContainer.new()
		top_r.add_theme_constant_override("separation", 4)
		rvb.add_child(top_r)

		if entries.size() >= 2:
			var grip_lbl := Label.new()
			grip_lbl.text = "⋮⋮"
			grip_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			grip_lbl.add_theme_font_size_override("font_size", 10)
			grip_lbl.add_theme_color_override("font_color", Color.html("#7c8ba3"))
			top_r.add_child(grip_lbl)

		var nm_lbl := Label.new()
		nm_lbl.text = ("%d. %s" % [idx + 1, ename]) if entries.size() >= 2 else ename
		nm_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nm_lbl.add_theme_font_size_override("font_size", 10)
		nm_lbl.add_theme_color_override("font_color", Color.html("#f0c678"))
		top_r.add_child(nm_lbl)

		var mix_lbl := Label.new()
		mix_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if entries.size() == 1:
			mix_lbl.text = "0%→100%"
		else:
			mix_lbl.text = "%d%%→%d%% (%d%%)" % [r_start, r_end, int(roundf(pct))]
		mix_lbl.add_theme_font_size_override("font_size", 9)
		mix_lbl.add_theme_color_override("font_color", Color.html("#b5d6ff"))
		top_r.add_child(mix_lbl)

		var cap_i: int = idx
		var rm_btn := Button.new()
		rm_btn.text = "×"
		rm_btn.add_theme_font_size_override("font_size", 9)
		rm_btn.tooltip_text = "Remove '%s' from this stage" % ename
		rm_btn.pressed.connect(func() -> void:
			var cur: Array = _draft.get_stage_mix(_edit_scope)
			if cap_i < cur.size():
				cur.remove_at(cap_i)
				_draft.set_stage_mix(_edit_scope, cur)
				_card_biome_picker_idx = -1
				_selected_mix_card_idx = -1
				call_deferred("_finish_stage_mix_change", true)
				_sync_controls()
		)
		top_r.add_child(rm_btn)

		var mix_sl: HSlider = null
		if entries.size() >= 2:
			mix_sl = HSlider.new()
			mix_sl.scrollable = false
			mix_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			mix_sl.min_value = 5.0
			mix_sl.max_value = 95.0
			mix_sl.step = 5.0
			mix_sl.value = clampf(pct, 5.0, 95.0)
			mix_sl.tooltip_text = "Length share of '%s' along this stage" % ename
			mix_sl.value_changed.connect(func(new_w: float) -> void:
				var cur: Array = _draft.get_stage_mix(_edit_scope)
				if cap_i >= cur.size():
					return
				var rem: float = maxf(5.0, 100.0 - new_w)
				var other_sum: float = 0.0
				for oi in cur.size():
					if oi != cap_i:
						other_sum += maxf(1.0, float((cur[oi] as Dictionary).get("weight", 50.0)))
				(cur[cap_i] as Dictionary)["weight"] = new_w
				for oi in cur.size():
					if oi != cap_i:
						var ow: float = maxf(1.0, float((cur[oi] as Dictionary).get("weight", 50.0)))
						(cur[oi] as Dictionary)["weight"] = maxf(5.0, rem * (ow / maxf(1.0, other_sum)))
				_draft.set_stage_mix(_edit_scope, cur)
				_active_preset = ""
				_active_preset_is_custom = false
				_draft.active_preset_name = ""
				_draft.active_preset_is_custom = false
				_update_preset_highlight()
				for oi in mini(cur.size(), row_refs.size()):
					if oi != cap_i:
						var rs_i: HSlider = row_refs[oi]["mix_sl"]
						if is_instance_valid(rs_i):
							rs_i.set_value_no_signal(clampf(float((cur[oi] as Dictionary).get("weight", 50.0)), 5.0, 95.0))
				update_row_labels.call(cur)
				_update_mix_line_overlay()
				_schedule_rebuild()
			)
			rvb.add_child(mix_sl)
		row_refs.append({"mix_lbl": mix_lbl, "mix_sl": mix_sl})

		# In-preset 2D biome picker/rows removed by user request
		if false and biomes_on and _card_biome_picker_idx == idx:
			var bp_box := PanelContainer.new()
			var bpsb := StyleBoxFlat.new()
			bpsb.bg_color = Color.html("#0e1924")
			bpsb.border_color = Color.html("#2f7e9c")
			bpsb.set_border_width_all(1)
			bpsb.set_corner_radius_all(3)
			bpsb.content_margin_left = 4
			bpsb.content_margin_right = 4
			bpsb.content_margin_top = 3
			bpsb.content_margin_bottom = 3
			bp_box.add_theme_stylebox_override("panel", bpsb)
			rvb.add_child(bp_box)

			var bp_sc := ScrollContainer.new()
			bp_sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bp_sc.custom_minimum_size = Vector2(0, 32)
			bp_sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			bp_sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
			bp_sc.gui_input.connect(func(ev: InputEvent) -> void: _on_hscroll_wheel(bp_sc, ev))
			bp_box.add_child(bp_sc)

			var bp_hb := HBoxContainer.new()
			bp_hb.add_theme_constant_override("separation", 4)
			bp_sc.add_child(bp_hb)

			var b_cur := _make_preset_chip_btn("Current Sliders", false, "Scatter current sliders as 2D biome patches here")
			b_cur.pressed.connect(func() -> void: call_deferred("_add_sub_biome_to_card", cap_i, "current", "Current Sliders"))
			bp_hb.add_child(b_cur)
			var builtins_b: Dictionary = AscentSettings.get_builtin_presets()
			for bn in ["Alpine Ridge", "True Alpine", "Classic"]:
				if builtins_b.has(bn):
					var bc := _make_preset_chip_btn(bn, false, "Scatter '%s' as 2D biome patches here" % bn)
					var cap_bn2: String = bn
					bc.pressed.connect(func() -> void: call_deferred("_add_sub_biome_to_card", cap_i, "builtin", cap_bn2))
					bp_hb.add_child(bc)
			var cnames_b: Array = _custom_presets.keys()
			cnames_b.sort()
			for cnb in cnames_b:
				var cnm2: String = str(cnb)
				var bcc := _make_preset_chip_btn(cnm2, true, "Scatter '%s' as 2D biome patches here" % cnm2)
				var cap_cn2: String = cnm2
				bcc.pressed.connect(func() -> void: call_deferred("_add_sub_biome_to_card", cap_i, "custom", cap_cn2))
				bp_hb.add_child(bcc)

		if false and biomes_on and sub_biomes.size() >= 2:
			var sub_wrap := PanelContainer.new()
			var swsb := StyleBoxFlat.new()
			swsb.bg_color = Color.html("#0d1520")
			swsb.border_color = Color.html("#28556e")
			swsb.set_border_width_all(1)
			swsb.set_corner_radius_all(3)
			swsb.content_margin_left = 6
			swsb.content_margin_right = 5
			swsb.content_margin_top = 4
			swsb.content_margin_bottom = 4
			sub_wrap.add_theme_stylebox_override("panel", swsb)
			rvb.add_child(sub_wrap)

			var sub_vb := VBoxContainer.new()
			sub_vb.add_theme_constant_override("separation", 3)
			sub_wrap.add_child(sub_vb)

			var sub_hdr := Label.new()
			sub_hdr.text = "2D BIOME PATCHES IN THIS ZONE"
			sub_hdr.add_theme_font_size_override("font_size", 8)
			sub_hdr.add_theme_color_override("font_color", Color.html("#6cd7f5"))
			sub_vb.add_child(sub_hdr)

			var btot: float = 0.0
			for sb_it in sub_biomes:
				btot += maxf(1.0, float((sb_it as Dictionary).get("weight", 50.0)))

			var sub_refs: Array[Dictionary] = []
			for bi in sub_biomes.size():
				var bd: Dictionary = sub_biomes[bi] as Dictionary
				var bname: String = str(bd.get("name", "Biome"))
				var bpct: float = 100.0 * maxf(1.0, float(bd.get("weight", 50.0))) / maxf(1.0, btot)

				var br := HBoxContainer.new()
				br.add_theme_constant_override("separation", 4)
				sub_vb.add_child(br)

				var blbl := Label.new()
				blbl.text = bname
				blbl.custom_minimum_size = Vector2(84, 0)
				blbl.clip_text = true
				blbl.add_theme_font_size_override("font_size", 9)
				blbl.add_theme_color_override("font_color", Color.html("#cfefff"))
				br.add_child(blbl)

				var bsl := HSlider.new()
				bsl.scrollable = false
				bsl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				bsl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				bsl.min_value = 10.0
				bsl.max_value = 90.0
				bsl.step = 5.0
				bsl.value = clampf(bpct, 10.0, 90.0)
				bsl.tooltip_text = "Coverage share of '%s' 2D biome patches inside this zone" % bname
				br.add_child(bsl)

				var bpct_lbl := Label.new()
				bpct_lbl.text = "%d%%" % int(roundf(bpct))
				bpct_lbl.custom_minimum_size = Vector2(30, 0)
				bpct_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				bpct_lbl.add_theme_font_size_override("font_size", 9)
				bpct_lbl.add_theme_color_override("font_color", Color.html("#7ce8ff"))
				br.add_child(bpct_lbl)

				var cap_bi: int = bi
				var brm := Button.new()
				brm.text = "×"
				brm.add_theme_font_size_override("font_size", 8)
				brm.tooltip_text = "Remove '%s' biome from this zone" % bname
				brm.pressed.connect(func() -> void: call_deferred("_remove_sub_biome_from_card", cap_i, cap_bi))
				br.add_child(brm)

				sub_refs.append({"lbl": bpct_lbl, "sl": bsl})

				bsl.value_changed.connect(func(new_bw: float) -> void:
					var cur_m: Array = _draft.get_stage_mix(_edit_scope)
					if cap_i >= cur_m.size():
						return
					var ce: Dictionary = cur_m[cap_i] as Dictionary
					if not (ce.has("biomes") and ce["biomes"] is Array):
						return
					var barr: Array = ce["biomes"] as Array
					if cap_bi >= barr.size():
						return
					var rem_b: float = maxf(10.0, 100.0 - new_bw)
					var o_sum: float = 0.0
					for oi in barr.size():
						if oi != cap_bi:
							o_sum += maxf(1.0, float((barr[oi] as Dictionary).get("weight", 50.0)))
					(barr[cap_bi] as Dictionary)["weight"] = new_bw
					for oi in barr.size():
						if oi != cap_bi:
							var ow_b: float = maxf(1.0, float((barr[oi] as Dictionary).get("weight", 50.0)))
							(barr[oi] as Dictionary)["weight"] = maxf(10.0, rem_b * (ow_b / maxf(1.0, o_sum)))
					ce["biomes"] = barr
					cur_m[cap_i] = ce
					_draft.set_stage_mix(_edit_scope, cur_m)
					_active_preset = ""
					_active_preset_is_custom = false
					_draft.active_preset_name = ""
					_draft.active_preset_is_custom = false
					_update_preset_highlight()
					var btot_u: float = 0.0
					for b_u in barr:
						btot_u += maxf(1.0, float((b_u as Dictionary).get("weight", 50.0)))
					for oi in mini(barr.size(), sub_refs.size()):
						var pv: float = 100.0 * maxf(1.0, float((barr[oi] as Dictionary).get("weight", 50.0))) / maxf(1.0, btot_u)
						var ll: Label = sub_refs[oi]["lbl"]
						if is_instance_valid(ll):
							ll.text = "%d%%" % int(roundf(pv))
						if oi != cap_bi:
							var sl_o: HSlider = sub_refs[oi]["sl"]
							if is_instance_valid(sl_o):
								sl_o.set_value_no_signal(clampf(pv, 10.0, 90.0))
					_update_mix_line_overlay()
					_schedule_rebuild()
				)

	if is_instance_valid(split_bar):
		split_bar.splits_changed.connect(func(new_weights: Array) -> void:
			var cur: Array = _draft.get_stage_mix(_edit_scope)
			for oi in mini(cur.size(), new_weights.size()):
				(cur[oi] as Dictionary)["weight"] = maxf(5.0, float(new_weights[oi]))
				if oi < row_refs.size():
					var rs_i: HSlider = row_refs[oi]["mix_sl"]
					if is_instance_valid(rs_i):
						rs_i.set_value_no_signal(clampf(float(new_weights[oi]), 5.0, 95.0))
			_draft.set_stage_mix(_edit_scope, cur)
			_active_preset = ""
			_active_preset_is_custom = false
			_draft.active_preset_name = ""
			_draft.active_preset_is_custom = false
			_update_preset_highlight()
			update_row_labels.call(cur)
			_update_mix_line_overlay()
			_schedule_rebuild()
		)

	_update_mix_line_overlay()


func _update_smooth_and_biomes_btn_styles(smooth_on: bool, biomes_on: bool) -> void:
	if is_instance_valid(_stage_smooth_btn):
		var sm_pct: int = int(roundf(_draft.get_stage_mix_smooth_width(_edit_scope) * 200.0))
		_stage_smooth_btn.text = ("Smooth: ON (%d%%)" % sm_pct) if smooth_on else "Smooth: OFF"
		var sb := StyleBoxFlat.new()
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(3)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		if smooth_on and not _stage_smooth_btn.disabled:
			sb.bg_color = Color.html("#332314")
			sb.border_color = Color.html("#f0aa4d")
			_stage_smooth_btn.add_theme_color_override("font_color", Color.html("#ffe0a8"))
		else:
			sb.bg_color = Color.html("#1a202d")
			sb.border_color = Color.html("#3e4a5e")
			_stage_smooth_btn.add_theme_color_override("font_color", Color.html("#a4b0c4"))
		_stage_smooth_btn.add_theme_stylebox_override("normal", sb)
		var sbh := sb.duplicate() as StyleBoxFlat
		sbh.bg_color = Color.html("#422d19") if smooth_on else Color.html("#252d3f")
		_stage_smooth_btn.add_theme_stylebox_override("hover", sbh)
		_stage_smooth_btn.add_theme_stylebox_override("pressed", sbh)

	if is_instance_valid(_stage_biomes_btn):
		_stage_biomes_btn.text = "2D Biomes: ON" if biomes_on else "2D Biomes: OFF"
		var bb := StyleBoxFlat.new()
		bb.set_border_width_all(1)
		bb.set_corner_radius_all(3)
		bb.content_margin_left = 6
		bb.content_margin_right = 6
		bb.content_margin_top = 2
		bb.content_margin_bottom = 2
		if biomes_on and not _stage_biomes_btn.disabled:
			bb.bg_color = Color.html("#102c38")
			bb.border_color = Color.html("#3ec7eb")
			_stage_biomes_btn.add_theme_color_override("font_color", Color.html("#b8f3ff"))
		else:
			bb.bg_color = Color.html("#1a202d")
			bb.border_color = Color.html("#3e4a5e")
			_stage_biomes_btn.add_theme_color_override("font_color", Color.html("#a4b0c4"))
		_stage_biomes_btn.add_theme_stylebox_override("normal", bb)
		var bbh := bb.duplicate() as StyleBoxFlat
		bbh.bg_color = Color.html("#163b4a") if biomes_on else Color.html("#252d3f")
		_stage_biomes_btn.add_theme_stylebox_override("hover", bbh)
		_stage_biomes_btn.add_theme_stylebox_override("pressed", bbh)


func _swap_stage_presets(from_idx: int, to_idx: int) -> void:
	var cur: Array = _draft.get_stage_mix(_edit_scope)
	if from_idx < 0 or to_idx < 0 or from_idx >= cur.size() or to_idx >= cur.size() or from_idx == to_idx:
		return
	var tmp: Variant = cur[from_idx]
	cur[from_idx] = cur[to_idx]
	cur[to_idx] = tmp
	_draft.set_stage_mix(_edit_scope, cur)
	_card_biome_picker_idx = -1
	call_deferred("_finish_stage_mix_change", true)


func _resolve_stage_preset_params(kind: String, item_name: String) -> Dictionary:
	var pname: String = item_name
	var pdict: Dictionary = {}
	if kind == "current":
		pname = "Custom"
		pdict = _draft.to_terrain_preset_dict()
	elif kind == "custom":
		if _custom_presets.has(item_name):
			pdict = (_custom_presets[item_name] as Dictionary).duplicate(true)
	elif kind == "builtin":
		var builtins: Dictionary = AscentSettings.get_builtin_presets()
		if builtins.has(item_name):
			pdict = (builtins[item_name] as Dictionary).duplicate(true)
	pdict.erase("stageBiomeMixes")
	pdict.erase("stageMixRamps")
	pdict.erase("stageMixModes")
	pdict.erase("stageMixSmooth")
	return {"name": pname, "params": pdict}


func _add_sub_biome_to_card(card_idx: int, kind: String, item_name: String) -> void:
	var cur: Array = _draft.get_stage_mix(_edit_scope)
	if card_idx < 0 or card_idx >= cur.size():
		return
	var resolved: Dictionary = _resolve_stage_preset_params(kind, item_name)
	var pdict: Dictionary = resolved["params"] as Dictionary
	if pdict.is_empty():
		return
	var pname: String = str(resolved["name"])
	var ed: Dictionary = cur[card_idx] as Dictionary
	var barr: Array = []
	if ed.has("biomes") and ed["biomes"] is Array:
		barr = (ed["biomes"] as Array).duplicate(true)
	if barr.size() >= 3:
		return
	if barr.is_empty():
		barr.append({
			"name": str(ed.get("name", "Preset")),
			"weight": 50.0,
			"strength": float(ed.get("strength", 1.0)),
			"params": (ed.get("params", {}) as Dictionary).duplicate(true),
		})
		barr.append({
			"name": pname,
			"weight": 50.0,
			"strength": 1.0,
			"params": pdict,
		})
	else:
		var new_w: float = 30.0
		var sc: float = (100.0 - new_w) / 100.0
		for b_it in barr:
			(b_it as Dictionary)["weight"] = maxf(10.0, float((b_it as Dictionary).get("weight", 50.0)) * sc)
		barr.append({
			"name": pname,
			"weight": new_w,
			"strength": 1.0,
			"params": pdict,
		})
	ed["biomes"] = barr
	cur[card_idx] = ed
	_draft.set_stage_mix(_edit_scope, cur)
	_card_biome_picker_idx = -1
	_finish_stage_mix_change(true)


func _remove_sub_biome_from_card(card_idx: int, sub_idx: int) -> void:
	var cur: Array = _draft.get_stage_mix(_edit_scope)
	if card_idx < 0 or card_idx >= cur.size():
		return
	var ed: Dictionary = cur[card_idx] as Dictionary
	if not (ed.has("biomes") and ed["biomes"] is Array):
		return
	var barr: Array = (ed["biomes"] as Array).duplicate(true)
	if sub_idx < 0 or sub_idx >= barr.size():
		return
	barr.remove_at(sub_idx)
	if barr.size() <= 1:
		if barr.size() == 1:
			var rem_b: Dictionary = barr[0] as Dictionary
			ed["name"] = str(rem_b.get("name", ed.get("name", "Preset")))
			ed["params"] = (rem_b.get("params", ed.get("params", {})) as Dictionary).duplicate(true)
		ed.erase("biomes")
	else:
		ed["biomes"] = barr
	cur[card_idx] = ed
	_draft.set_stage_mix(_edit_scope, cur)
	_card_biome_picker_idx = -1
	_finish_stage_mix_change(true)


func _update_mix_line_btn_style() -> void:
	if not is_instance_valid(_stage_lines_btn):
		return
	_stage_lines_btn.text = "Transitions: ON" if _show_mix_lines else "Show Transitions"
	var sb := StyleBoxFlat.new()
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	if _show_mix_lines:
		sb.bg_color = Color.html("#3d1419")
		sb.border_color = Color.html("#ff4d57")
		_stage_lines_btn.add_theme_color_override("font_color", Color.html("#ffccd0"))
	else:
		sb.bg_color = Color.html("#1a202d")
		sb.border_color = Color.html("#4a556a")
		_stage_lines_btn.add_theme_color_override("font_color", Color.html("#d8c8b0"))
	_stage_lines_btn.add_theme_stylebox_override("normal", sb)
	var sbh := sb.duplicate() as StyleBoxFlat
	sbh.bg_color = Color.html("#4f1a21") if _show_mix_lines else Color.html("#252d3f")
	_stage_lines_btn.add_theme_stylebox_override("hover", sbh)
	_stage_lines_btn.add_theme_stylebox_override("pressed", sbh)


func _clear_3d_markers() -> void:
	for item in _projected_markers:
		var nd: Control = item.get("node", null) as Control
		if is_instance_valid(nd):
			nd.queue_free()
	_projected_markers.clear()


func _sample_marker_y(wx: float, wz: float, lift_m: float = 32.0) -> float:
	if _preview_vg == null:
		return lift_m
	var y_base: float = _preview_vg.compute_base_y(wz)
	var sdf_v: float = _preview_vg.eval_sdf(wx, y_base, wz)
	return y_base - clampf(sdf_v, -160.0, 160.0) * 0.85 + lift_m


func _add_2d_terrain_badge(pos: Vector3, txt: String, text_col: Color, border_col: Color, fsz: int = 11) -> void:
	if not is_instance_valid(_label_overlay):
		return
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.065, 0.095, 0.80)
	sb.border_color = border_col
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	pc.add_theme_stylebox_override("panel", sb)

	var lbl := Label.new()
	lbl.text = txt
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", fsz)
	lbl.add_theme_color_override("font_color", text_col)
	lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.75))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	pc.add_child(lbl)

	_label_overlay.add_child(pc)
	_projected_markers.append({"pos": pos, "node": pc})


func _update_projected_labels() -> void:
	if _projected_markers.is_empty() or not is_instance_valid(_cam) or not is_instance_valid(_label_overlay):
		return
	var vp_sz: Vector2 = _label_overlay.size
	if vp_sz.x < 10.0 or vp_sz.y < 10.0:
		return
	for item in _projected_markers:
		var nd: Control = item.get("node", null) as Control
		if not is_instance_valid(nd):
			continue
		var wp: Vector3 = item["pos"] as Vector3
		if _cam.is_position_behind(wp):
			nd.visible = false
			continue
		var p2: Vector2 = _cam.unproject_position(wp)
		if p2.x < -20.0 or p2.x > vp_sz.x + 20.0 or p2.y < -14.0 or p2.y > vp_sz.y + 14.0:
			nd.visible = false
			continue
		var sz: Vector2 = nd.size
		if sz.x < 2.0 or sz.y < 2.0:
			sz = nd.get_combined_minimum_size()
		nd.position = Vector2(roundf(p2.x - sz.x * 0.5), roundf(p2.y - sz.y * 0.5))
		nd.visible = true


func _zone_badge_label(entry: Dictionary, biomes_on: bool) -> String:
	var nm: String = str(entry.get("name", "Preset"))
	if biomes_on and entry.has("biomes") and entry["biomes"] is Array:
		var barr: Array = entry["biomes"] as Array
		if barr.size() >= 2:
			var bnames: Array[String] = []
			for b_it in barr:
				bnames.append(str((b_it as Dictionary).get("name", "Biome")))
			return " + ".join(bnames)
	return nm


func _update_mix_line_overlay() -> void:
	if not is_instance_valid(_preview_mat):
		return
	_clear_3d_markers()
	if not _show_mix_lines:
		_preview_mat.set_shader_parameter("u_mix_lines", 0.0)
		_preview_mat.set_shader_parameter("u_trans_count", 0)
		_preview_mat.set_shader_parameter("u_biome_map_on", 0.0)
		if is_instance_valid(_stage_lines_legend):
			_stage_lines_legend.visible = false
		return

	if _preview_vg == null:
		_preview_vg = AscentVoxelGen.new()
		_preview_vg.configure(_draft)

	var bnds: AscentSettings.StageBounds = _draft.get_stage_bounds()
	var trans_z := PackedFloat32Array()
	var trans_kind := PackedFloat32Array()
	var trans_smooth := PackedFloat32Array()
	var trans_half_w := PackedFloat32Array()
	trans_z.resize(16)
	trans_kind.resize(16)
	trans_smooth.resize(16)
	trans_half_w.resize(16)
	for i in range(16):
		trans_z[i] = 0.0
		trans_kind[i] = 0.0
		trans_smooth[i] = 0.0
		trans_half_w[i] = 0.0

	var t_cnt: int = 0
	var preset_line_cnt: int = 0
	var line_notes: Array[String] = []
	var has_active_biomes: bool = false
	var biome_stage_specs: Array[Dictionary] = []

	var z_slice_min: float = _preview_slice_bounds.y - 30.0
	var z_slice_max: float = _preview_slice_bounds.y + _preview_slice_bounds.w + 30.0
	var x_center: float = _preview_slice_bounds.x + _preview_slice_bounds.z * 0.5
	var x_edge: float = _preview_slice_bounds.x + _preview_slice_bounds.z * 0.14
	var multi_stage: bool = (_selected_stages.size() > 1)

	for si in _selected_stages.size():
		var sk: String = _selected_stages[si]
		var win: Vector2 = _stage_alt_window_for(sk, bnds)
		var y_lo: float = win.x
		var y_span: float = maxf(1.0, win.y - win.x)
		var smooth_on: bool = _draft.is_stage_mix_smooth(sk)
		var biomes_on: bool = _draft.is_stage_biomes_enabled(sk)

		# Clear warm-gold stage boundary line + crisp 2D tag (e.g. "S2", "S3", "S4") when viewing 2+ stages
		if multi_stage and si > 0 and t_cnt < 16:
			var z_bdr: float = _preview_vg.compute_base_z_core(y_lo)
			var b_ext_m: float = _draft.get_stage_border_smooth(sk)
			trans_z[t_cnt] = z_bdr
			trans_kind[t_cnt] = 2.0
			trans_smooth[t_cnt] = 1.0 if b_ext_m > 0.5 else 0.0
			if b_ext_m > 0.5:
				var zb_lo: float = _preview_vg.compute_base_z_core(y_lo - b_ext_m)
				var zb_hi: float = _preview_vg.compute_base_z_core(y_lo + b_ext_m)
				trans_half_w[t_cnt] = absf(zb_lo - zb_hi) * 0.5
			t_cnt += 1
			if z_bdr >= z_slice_min and z_bdr <= z_slice_max:
				_add_2d_terrain_badge(
					Vector3(x_edge, _sample_marker_y(x_edge, z_bdr, 28.0), z_bdr),
					sk.to_upper(),
					Color.html("#ffd875"),
					Color.html("#d9a23b"),
					11
				)

		var entries: Array = _draft.get_stage_mix(sk)
		var cuts: Array[float] = []
		if entries.size() >= 2:
			var tot_w: float = 0.0
			for e in entries:
				tot_w += maxf(1.0, float((e as Dictionary).get("weight", 100.0)))
			var w0: float = maxf(1.0, float((entries[0] as Dictionary).get("weight", 50.0)))
			var c0: float = clampf(w0 / maxf(1.0, tot_w), 0.05, 0.95)
			cuts.append(c0)
			if entries.size() >= 3:
				var w1: float = maxf(1.0, float((entries[1] as Dictionary).get("weight", 33.0)))
				var c1: float = clampf(c0 + w1 / maxf(1.0, tot_w), c0 + 0.05, 0.95)
				cuts.append(c1)

			# Crisp 2D preset name centered inside each zone
			var edges: Array[float] = [0.0]
			for cv in cuts:
				edges.append(cv)
			edges.append(1.0)
			for zi in range(mini(entries.size(), edges.size() - 1)):
				var f0: float = edges[zi]
				var f1: float = edges[zi + 1]
				var y_mid: float = y_lo + y_span * ((f0 + f1) * 0.5)
				var z_mid: float = _preview_vg.compute_base_z_core(y_mid)
				if z_mid >= z_slice_min and z_mid <= z_slice_max:
					var zname: String = _zone_badge_label(entries[zi] as Dictionary, biomes_on)
					_add_2d_terrain_badge(
						Vector3(x_center, _sample_marker_y(x_center, z_mid, 30.0), z_mid),
						zname,
						Color.html("#f0e6d2"),
						Color(0.55, 0.50, 0.42, 0.72),
						11 if not multi_stage else 10
					)

			# Subtle dashed coral preset split line (+ soft blend ribbon matching exact smooth width when Smooth ON)
			var z_stage_span: float = absf(_preview_vg.compute_base_z_core(win.x) - _preview_vg.compute_base_z_core(win.y))
			var sm_hw_frac: float = _draft.get_stage_mix_smooth_width(sk)
			for ci in cuts.size():
				var cut_f: float = cuts[ci]
				var y_cut: float = y_lo + y_span * cut_f
				var z_cut: float = _preview_vg.compute_base_z_core(y_cut)
				if t_cnt < 16:
					trans_z[t_cnt] = z_cut
					trans_kind[t_cnt] = 1.0
					trans_smooth[t_cnt] = 1.0 if smooth_on else 0.0
					trans_half_w[t_cnt] = (z_stage_span * sm_hw_frac) if smooth_on else 0.0
					t_cnt += 1
					preset_line_cnt += 1
					line_notes.append("%s %d%%%s" % [sk.to_upper(), int(roundf(cut_f * 100.0)), " ~" if smooth_on else ""])
					if z_cut >= z_slice_min and z_cut <= z_slice_max:
						_add_2d_terrain_badge(
							Vector3(x_edge, _sample_marker_y(x_edge, z_cut, 22.0), z_cut),
							"%d%%" % int(roundf(cut_f * 100.0)),
							Color.html("#ff9ca1"),
							Color(0.88, 0.34, 0.38, 0.80),
							10
						)
		elif entries.size() == 1:
			var y_mid1: float = y_lo + y_span * 0.5
			var z_mid1: float = _preview_vg.compute_base_z_core(y_mid1)
			if z_mid1 >= z_slice_min and z_mid1 <= z_slice_max:
				var nm1: String = _zone_badge_label(entries[0] as Dictionary, biomes_on)
				_add_2d_terrain_badge(
					Vector3(x_center, _sample_marker_y(x_center, z_mid1, 30.0), z_mid1),
					nm1,
					Color.html("#f0e6d2"),
					Color(0.55, 0.50, 0.42, 0.72),
					11 if not multi_stage else 10
				)

		if biomes_on and not entries.is_empty():
			var zone_bcuts: Array = []
			var any_z_bio: bool = false
			for e in entries:
				var ed_b: Dictionary = e as Dictionary
				var bcs: Array[float] = []
				if ed_b.has("biomes") and ed_b["biomes"] is Array and (ed_b["biomes"] as Array).size() >= 2:
					var barr: Array = ed_b["biomes"] as Array
					var btot: float = 0.0
					for b_it in barr:
						btot += maxf(1.0, float((b_it as Dictionary).get("weight", 50.0)))
					var bw0: float = maxf(1.0, float((barr[0] as Dictionary).get("weight", 50.0)))
					var bc0: float = clampf(bw0 / maxf(1.0, btot), 0.10, 0.90)
					bcs.append(bc0)
					if barr.size() >= 3:
						var bw1: float = maxf(1.0, float((barr[1] as Dictionary).get("weight", 33.0)))
						bcs.append(clampf(bc0 + bw1 / maxf(1.0, btot), bc0 + 0.10, 0.90))
					any_z_bio = true
				zone_bcuts.append(bcs)
			if any_z_bio:
				has_active_biomes = true
				biome_stage_specs.append({
					"y_lo": y_lo,
					"y_hi": win.y,
					"y_span": y_span,
					"cuts": cuts,
					"smooth": smooth_on and entries.size() >= 2,
					"zone_bcuts": zone_bcuts,
				})

	if has_active_biomes and _preview_vg != null and _preview_vg.noise_biome_mix != null:
		var res_x: int = 192
		var res_z: int = 192
		var img := Image.create(res_x, res_z, false, Image.FORMAT_RGBA8)
		var bx0: float = _preview_slice_bounds.x
		var bz0: float = _preview_slice_bounds.y
		var bwx: float = maxf(1.0, _preview_slice_bounds.z)
		var bwz: float = maxf(1.0, _preview_slice_bounds.w)
		for iz in range(res_z):
			var vz: float = (float(iz) + 0.5) / float(res_z)
			var wz: float = bz0 + vz * bwz
			var yb: float = _preview_vg.compute_base_y(wz)
			var matched_spec: Dictionary = {}
			for sp in biome_stage_specs:
				if yb >= float(sp["y_lo"]) and yb <= float(sp["y_hi"]):
					matched_spec = sp
					break
			if matched_spec.is_empty():
				for ix in range(res_x):
					img.set_pixel(ix, iz, Color(0.0, 0.0, 0.0, 0.0))
				continue
			var u_raw: float = clampf((yb - float(matched_spec["y_lo"])) / float(matched_spec["y_span"]), 0.0, 1.0)
			var sp_cuts: Array = matched_spec["cuts"] as Array
			var sp_smooth: bool = bool(matched_spec["smooth"])
			var sp_zbcuts: Array = matched_spec["zone_bcuts"] as Array
			for ix in range(res_x):
				var vx: float = (float(ix) + 0.5) / float(res_x)
				var wx: float = bx0 + vx * bwx
				var bm_u: float = clampf(0.5 + 0.58 * _preview_vg.noise_biome_mix.get_noise_2d(wx, wz), 0.0, 1.0)
				var u_eff: float = clampf(u_raw + (bm_u - 0.5) * 0.24, 0.0, 1.0) if sp_smooth else u_raw
				var zi: int = 0
				if sp_cuts.size() >= 1 and u_eff >= float(sp_cuts[0]):
					zi = 1
				if sp_cuts.size() >= 2 and u_eff >= float(sp_cuts[1]):
					zi = 2
				var bcs_z: Array = sp_zbcuts[mini(zi, sp_zbcuts.size() - 1)] as Array
				if bcs_z.is_empty():
					img.set_pixel(ix, iz, Color(0.0, 0.0, 0.0, 0.0))
				else:
					var bc0: float = float(bcs_z[0])
					var bc1: float = float(bcs_z[1]) if bcs_z.size() >= 2 else 1.0
					# Encode continuous noise field (r=bm_u) + iso thresholds (g=bc0, b=bc1) + active mask (a=1.0)
					# so the GPU shader draws razor-sharp anti-aliased contour borders at any zoom!
					img.set_pixel(ix, iz, Color(bm_u, bc0, bc1, 1.0))
		_biome_map_tex = ImageTexture.create_from_image(img)
		_preview_mat.set_shader_parameter("u_biome_map", _biome_map_tex)
		_preview_mat.set_shader_parameter("u_biome_bounds", _preview_slice_bounds)
		_preview_mat.set_shader_parameter("u_biome_map_on", 1.0)
	else:
		_preview_mat.set_shader_parameter("u_biome_map_on", 0.0)

	_preview_mat.set_shader_parameter("u_mix_lines", 1.0)
	_preview_mat.set_shader_parameter("u_trans_count", t_cnt)
	_preview_mat.set_shader_parameter("u_trans_z", trans_z)
	_preview_mat.set_shader_parameter("u_trans_kind", trans_kind)
	_preview_mat.set_shader_parameter("u_trans_smooth", trans_smooth)
	_preview_mat.set_shader_parameter("u_trans_half_w", trans_half_w)
	_update_projected_labels()

	if is_instance_valid(_stage_lines_legend):
		if preset_line_cnt == 0 and not multi_stage and not has_active_biomes:
			_stage_lines_legend.visible = false
		else:
			_stage_lines_legend.visible = true
			var parts: Array[String] = []
			if multi_stage:
				parts.append("Gold: stage borders")
			if preset_line_cnt > 0:
				parts.append("Red: %s" % " · ".join(line_notes))
			if has_active_biomes:
				parts.append("Cyan: 2D biomes")
			_stage_lines_legend.text = "  |  ".join(parts)


func _finish_stage_mix_change(immediate_rebuild: bool) -> void:
	_active_preset = ""
	_active_preset_is_custom = false
	_draft.active_preset_name = ""
	_draft.active_preset_is_custom = false
	_update_preset_highlight()
	_refresh_scope_and_stage_mix_ui()
	_refresh_category_headers()
	if immediate_rebuild:
		rebuild_preview(false)
	else:
		_schedule_rebuild()


func _add_preset_to_stage_mix(kind: String, item_name: String) -> void:
	if not (_edit_scope in ["s1", "s2", "s3", "s4"]):
		return
	var resolved: Dictionary = _resolve_stage_preset_params(kind, item_name)
	var pname: String = str(resolved["name"])
	var pdict: Dictionary = resolved["params"] as Dictionary
	if pdict.is_empty():
		return
	var cur: Array = _draft.get_stage_mix(_edit_scope)
	if cur.size() >= 3:
		return
	var new_w: float = 100.0 if cur.is_empty() else (50.0 if cur.size() == 1 else 30.0)
	if not cur.is_empty():
		var scale_old: float = (100.0 - new_w) / 100.0
		for e in cur:
			(e as Dictionary)["weight"] = maxf(5.0, float((e as Dictionary).get("weight", 50.0)) * scale_old)
	cur.append({
		"name": pname,
		"weight": new_w,
		"strength": 1.0,
		"params": pdict,
	})
	_draft.set_stage_mix(_edit_scope, cur)
	_stage_picker_open = false
	_finish_stage_mix_change(true)


func _on_global_preset_strength_changed(v: float) -> void:
	_preset_strength = clampf(v, 0.0, 2.0)
	if is_instance_valid(_preset_strength_lbl):
		_preset_strength_lbl.text = "%d%%" % int(roundf(_preset_strength * 100.0))
	if _active_preset_base.is_empty():
		return
	var keep_seed: int = _draft.terrain_seed
	var keep_l1: float = _draft.stage1_length
	var keep_l2: float = _draft.stage2_length
	var keep_l3: float = _draft.stage3_length
	var keep_l4: float = _draft.stage4_length
	var keep_sn1: float = _draft.stage1_snow
	var keep_sn2: float = _draft.stage2_snow
	var keep_sn3: float = _draft.stage3_snow
	var keep_sn4: float = _draft.stage4_snow
	var keep_mixes: Dictionary = AscentSettings._clone_stage_mixes(_draft.stage_biome_mixes)
	var keep_modes: Dictionary = AscentSettings._clone_stage_mix_modes(_draft.stage_mix_modes)
	var keep_smooth: Dictionary = AscentSettings._clone_stage_mix_smooth(_draft.stage_mix_smooth)
	var scaled: Dictionary = AscentSettings.scale_preset_dict(_active_preset_base, _preset_strength)
	_draft.reset_classic_terrain_defaults()
	_draft.apply_dict(scaled)
	_draft.terrain_seed = keep_seed
	_draft.stage1_length = keep_l1
	_draft.stage2_length = keep_l2
	_draft.stage3_length = keep_l3
	_draft.stage4_length = keep_l4
	_draft.stage1_snow = keep_sn1
	_draft.stage2_snow = keep_sn2
	_draft.stage3_snow = keep_sn3
	_draft.stage4_snow = keep_sn4
	_draft.stage_biome_mixes = keep_mixes
	_draft.stage_mix_modes = keep_modes
	_draft.stage_mix_smooth = keep_smooth
	_draft.active_preset_name = _active_preset
	_draft.active_preset_is_custom = _active_preset_is_custom
	_sync_controls()
	_schedule_rebuild()


func _apply_named_preset(pname: String, pdict: Dictionary, is_custom: bool = false) -> void:
	var keep_seed: int = _draft.terrain_seed
	_draft.reset_classic_terrain_defaults()
	_draft.apply_dict(pdict)
	if not is_custom:
		_draft.terrain_seed = keep_seed
		var raw_mixes: Variant = pdict.get("stageBiomeMixes", null)
		if not (raw_mixes is Dictionary) or (raw_mixes as Dictionary).is_empty():
			_draft.stage_biome_mixes = {}
		var raw_modes: Variant = pdict.get("stageMixModes", null)
		if not (raw_modes is Dictionary) or (raw_modes as Dictionary).is_empty():
			_draft.stage_mix_modes = {}
		var raw_smooth: Variant = pdict.get("stageMixSmooth", null)
		if not (raw_smooth is Dictionary) or (raw_smooth as Dictionary).is_empty():
			_draft.stage_mix_smooth = {}
	_active_preset = pname
	_active_preset_is_custom = is_custom
	_last_custom_preset_name = pname if is_custom else ""
	_draft.active_preset_name = pname
	_draft.active_preset_is_custom = is_custom
	_active_preset_base = {} if (is_custom or pname == "Classic" or pname == "Eternity") else pdict.duplicate(true)
	_preset_strength = 1.0
	_stage_picker_open = false
	_card_biome_picker_idx = -1
	_selected_mix_card_idx = -1
	if is_instance_valid(_preset_strength_slider):
		_preset_strength_slider.set_value_no_signal(1.0)
	if is_instance_valid(_preset_strength_lbl):
		_preset_strength_lbl.text = "100%"
	_update_preset_highlight()
	_refresh_scope_and_stage_mix_ui()
	_sync_controls()
	rebuild_preview(false)
	if is_instance_valid(_status_lbl):
		_status_lbl.text = "Loaded preset '%s'" % pname


func _apply_smart_random() -> void:
	# Correlated smart randomizer: picks a coherent geological archetype & harmonizes height/scale/spacing/steepness!
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var archetypes := [
		"Balanced Alpine Range",
		"Dolomite Headwalls",
		"Standalone Massifs",
		"Glacial Spires",
		"Open Alpine Basins",
		"Stylized Classic Mix",
	]
	var pick: int = rng.randi_range(0, archetypes.size() - 1)
	var arch_name: String = archetypes[pick]
	var s := AscentSettings.new()
	s.reset_classic_terrain_defaults()
	s.terrain_seed = rng.randi_range(1, 9999)
	s.poly_faceting = 0.0

	match pick:
		0: # Balanced Alpine Range
			s.terrain_realism = snappedf(rng.randf_range(0.55, 0.95), 0.05)
			s.massif_architecture = snappedf(rng.randf_range(0.45, 0.85), 0.05)
			s.cliff_headwalls = snappedf(rng.randf_range(0.35, 0.80), 0.05)
			s.erosion_gullies = snappedf(rng.randf_range(0.30, 0.65), 0.05)
			s.hill_height = snappedf(rng.randf_range(0.85, 1.25), 0.05)
			s.hill_scale = snappedf(rng.randf_range(0.95, 1.35), 0.05)
			s.overall_steepness = snappedf(rng.randf_range(0.75, 1.05), 0.05)
		1: # Dolomite Headwalls
			s.terrain_realism = snappedf(rng.randf_range(0.65, 1.00), 0.05)
			s.massif_architecture = snappedf(rng.randf_range(0.50, 0.90), 0.05)
			s.cliff_headwalls = snappedf(rng.randf_range(0.85, 1.40), 0.05)
			s.erosion_gullies = snappedf(rng.randf_range(0.25, 0.55), 0.05)
			s.hill_height = snappedf(rng.randf_range(0.95, 1.30), 0.05)
			s.overall_steepness = snappedf(rng.randf_range(0.80, 1.00), 0.05)
		2: # Standalone Massifs & Glacial Passes
			s.terrain_realism = snappedf(rng.randf_range(0.75, 1.10), 0.05)
			s.massif_architecture = snappedf(rng.randf_range(0.85, 1.35), 0.05)
			s.cliff_headwalls = snappedf(rng.randf_range(0.40, 0.85), 0.05)
			s.erosion_gullies = snappedf(rng.randf_range(0.40, 0.80), 0.05)
			s.hill_height = snappedf(rng.randf_range(0.90, 1.25), 0.05)
			s.overall_steepness = snappedf(rng.randf_range(0.45, 0.75), 0.05)
		3: # Glacial Spires & Sharp Ridges
			s.hill_height = snappedf(rng.randf_range(1.15, 1.75), 0.05)
			s.hill_scale = snappedf(lerpf(1.00, 1.45, (s.hill_height - 1.15) / 0.60), 0.05)
			s.hill_spacing = snappedf(rng.randf_range(1.00, 1.35), 0.05)
			s.hill_spikiness = snappedf(rng.randf_range(0.75, 1.20), 0.05)
			s.hill_variation = snappedf(rng.randf_range(0.60, 0.95), 0.05)
			s.terrain_realism = snappedf(rng.randf_range(0.25, 0.65), 0.05)
			s.massif_architecture = snappedf(rng.randf_range(0.25, 0.65), 0.05)
			s.biome_balance = snappedf(rng.randf_range(0.10, 0.50), 0.05)
		4: # Open Alpine Basins
			s.biome_balance = snappedf(rng.randf_range(-0.95, -0.30), 0.05)
			s.terrain_realism = snappedf(rng.randf_range(0.35, 0.75), 0.05)
			s.massif_architecture = snappedf(rng.randf_range(0.30, 0.65), 0.05)
			s.cliff_headwalls = snappedf(rng.randf_range(0.20, 0.60), 0.05)
			s.hill_height = snappedf(rng.randf_range(0.75, 1.15), 0.05)
			s.hill_scale = snappedf(rng.randf_range(1.10, 1.55), 0.05)
			s.overall_steepness = snappedf(rng.randf_range(0.65, 0.95), 0.05)
		_: # Stylized Classic Mix (correlated height -> scale/spacing)
			s.poly_faceting = 0.85
			s.hill_height = snappedf(rng.randf_range(0.85, 1.85), 0.05)
			s.hill_scale = snappedf(clampf(0.85 + (s.hill_height - 0.85) * 0.45 + rng.randf_range(-0.15, 0.25), 0.70, 1.90), 0.05)
			s.hill_spacing = snappedf(rng.randf_range(0.95, 1.45), 0.05)
			s.hill_variation = snappedf(rng.randf_range(0.35, 1.00), 0.05)
			s.hill_spikiness = snappedf(rng.randf_range(0.30, 0.85), 0.05)
			s.biome_balance = snappedf(rng.randf_range(-0.45, 0.45), 0.05)
			if rng.randf() < 0.35:
				s.stacked_hill_chance = snappedf(rng.randf_range(0.35, 0.85), 0.05)

	var pdict: Dictionary = s.to_terrain_preset_dict()
	pdict.erase("stageBiomeMixes")
	pdict.erase("stageMixRamps")
	pdict.erase("stageMixModes")
	if _selected_stages.size() == 1:
		_draft.set_stage_mix(_edit_scope, [{
			"name": "Rnd: " + arch_name,
			"weight": 100.0,
			"strength": 1.0,
			"params": pdict,
		}])
		_refresh_scope_and_stage_mix_ui()
		rebuild_preview(false)
		if is_instance_valid(_status_lbl):
			_status_lbl.text = "Smart Random → %s for %s!" % [arch_name, _edit_scope.to_upper()]
	else:
		_draft.reset_classic_terrain_defaults()
		_draft.apply_dict(pdict)
		_draft.stage_biome_mixes = {}
		_draft.stage_mix_modes = {}
		_active_preset = ""
		_active_preset_is_custom = false
		_draft.active_preset_name = ""
		_draft.active_preset_is_custom = false
		_active_preset_base = pdict.duplicate(true)
		_preset_strength = 1.0
		if is_instance_valid(_preset_strength_slider):
			_preset_strength_slider.set_value_no_signal(1.0)
		if is_instance_valid(_preset_strength_lbl):
			_preset_strength_lbl.text = "100%"
		_update_preset_highlight()
		_refresh_scope_and_stage_mix_ui()
		_sync_controls()
		rebuild_preview(false)
		if is_instance_valid(_status_lbl):
			_status_lbl.text = "Smart Random → %s (Seed %d) · drag Strength to tune!" % [arch_name, _draft.terrain_seed]


func _update_preset_highlight() -> void:
	var target_kind: String = "custom" if _active_preset_is_custom else "builtin"
	for item in _preset_btns:
		var btn: Button = item["btn"] as Button
		if not is_instance_valid(btn):
			continue
		var is_cust: bool = (str(item.get("kind", "")) == "custom")
		var is_active: bool = (_active_preset != "" and str(item.get("kind", "")) == target_kind and str(item.get("name", "")) == _active_preset)
		var sb := StyleBoxFlat.new()
		if is_active:
			sb.bg_color = Color.html("#332917")
			sb.border_color = Color.html("#f0be67")
			sb.set_border_width_all(1)
		else:
			sb.bg_color = Color.html("#15202b") if is_cust else Color.html("#1a1f29")
			sb.border_color = Color.html("#3a6378") if is_cust else Color.html("#3a404d")
			sb.set_border_width_all(1)
		sb.set_corner_radius_all(3)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
		btn.add_theme_stylebox_override("normal", sb)
		if is_active:
			btn.add_theme_color_override("font_color", Color.html("#ffe29e"))
		else:
			btn.add_theme_color_override("font_color", Color.html("#b9ebff") if is_cust else Color.html("#dce2ec"))
	if is_instance_valid(_delete_preset_btn):
		_delete_preset_btn.disabled = not (_active_preset_is_custom and _active_preset != "" and _custom_presets.has(_active_preset))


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
	graph_x_hi: String = "High",
	tip_text: String = ""
) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	if tip_text != "":
		vb.tooltip_text = tip_text
	parent.add_child(vb)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	vb.add_child(top)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 13)
	if tip_text != "":
		lbl.tooltip_text = tip_text
		lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	top.add_child(lbl)

	var val_lbl := Label.new()
	val_lbl.add_theme_font_size_override("font_size", 13)
	val_lbl.add_theme_color_override("font_color", Color.html("#b9c6d6"))
	top.add_child(val_lbl)

	var graph_btn: Button = null
	if has_graph:
		graph_btn = Button.new()
		graph_btn.text = "Graph"
		graph_btn.add_theme_font_size_override("font_size", 11)
		graph_btn.tooltip_text = "Open interactive rarity distribution curve for %s" % label_text
		top.add_child(graph_btn)

	var sl := HSlider.new()
	sl.scrollable = false
	sl.min_value = min_v
	sl.max_value = max_v
	sl.step = step_v
	sl.value_changed.connect(func(v: float) -> void:
		var edited_zone: bool = false
		if _selected_mix_card_idx >= 0 and ZONE_PROP_TO_JSON.has(prop_name):
			var cur_z: Array = _draft.get_stage_mix(_edit_scope)
			if _selected_mix_card_idx < cur_z.size():
				var ed_z: Dictionary = cur_z[_selected_mix_card_idx] as Dictionary
				var zp: Dictionary = (ed_z.get("params", {}) as Dictionary).duplicate(true)
				zp[str(ZONE_PROP_TO_JSON[prop_name])] = v
				ed_z["params"] = zp
				cur_z[_selected_mix_card_idx] = ed_z
				_draft.set_stage_mix(_edit_scope, cur_z)
				edited_zone = true
		if not edited_zone:
			if prop_name == "terrain_seed":
				_draft.terrain_seed = int(roundf(v))
			else:
				_draft.set(prop_name, v)
		val_lbl.text = _format_slider_value(v, step_v, suffix, as_percent)
		if prop_name != "terrain_seed" and _last_custom_preset_name == "":
			_active_preset = ""
			_active_preset_is_custom = false
			_draft.active_preset_name = ""
			_draft.active_preset_is_custom = false
			_active_preset_base = {}
			_update_preset_highlight()
			if is_instance_valid(_preset_strength_row):
				_preset_strength_row.visible = false
		_refresh_category_headers()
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
			_active_preset_is_custom = false
			_draft.active_preset_name = ""
			_draft.active_preset_is_custom = false
			_update_preset_highlight()
			_update_graph_button_style(prop_name)
			_refresh_category_headers()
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
				_active_preset_is_custom = false
				_draft.active_preset_name = ""
				_draft.active_preset_is_custom = false
				_update_preset_highlight()
				_update_graph_button_style(prop_name)
				_refresh_category_headers()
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


func _update_slider_lock_state() -> void:
	var entries: Array = _draft.get_stage_mix(_edit_scope)
	var lock_zone_sliders: bool = (entries.size() >= 2 and (_selected_mix_card_idx < 0 or _selected_mix_card_idx >= entries.size()))
	for b in _slider_bindings:
		var prop: String = str(b["prop"])
		var sl: HSlider = b["slider"]
		if not is_instance_valid(sl):
			continue
		if ZONE_PROP_TO_JSON.has(prop):
			sl.editable = not lock_zone_sliders
			sl.modulate = Color(0.55, 0.55, 0.58, 0.72) if lock_zone_sliders else Color.WHITE
			if lock_zone_sliders:
				sl.tooltip_text = "Select a preset card above to edit this slider for that zone"
			else:
				sl.tooltip_text = ""


func _sync_controls() -> void:
	var zone_params: Dictionary = {}
	if _selected_mix_card_idx >= 0:
		var z_entries: Array = _draft.get_stage_mix(_edit_scope)
		if _selected_mix_card_idx < z_entries.size():
			zone_params = (z_entries[_selected_mix_card_idx] as Dictionary).get("params", {}) as Dictionary
	for b in _slider_bindings:
		var prop: String = str(b["prop"])
		var sl: HSlider = b["slider"]
		var lbl: Label = b["val_lbl"]
		var step_v: float = float(b["step"])
		var suffix: String = str(b["suffix"])
		var as_pct: bool = bool(b.get("as_percent", false))
		var v: float
		if not zone_params.is_empty() and ZONE_PROP_TO_JSON.has(prop) and zone_params.has(str(ZONE_PROP_TO_JSON[prop])):
			v = float(zone_params[str(ZONE_PROP_TO_JSON[prop])])
		else:
			v = float(_draft.terrain_seed) if prop == "terrain_seed" else float(_draft.get(prop))
		sl.set_value_no_signal(v)
		lbl.text = _format_slider_value(v, step_v, suffix, as_pct)
	_update_slider_lock_state()
	_refresh_spacing_label()
	for k in _graph_bindings.keys():
		var prop_k: String = str(k)
		var gb: Dictionary = _graph_bindings[prop_k]
		var ed: CurveGraphEditor = gb["editor"]
		ed.set_points(_draft.get_curve_points(prop_k))
		_update_graph_button_style(prop_k)
	_refresh_category_headers()


func _update_toolbar_state() -> void:
	var skeys := ["s1", "s2", "s3", "s4"]
	var labels := ["S1", "S2", "S3", "S4"]
	var is_all: bool = (_selected_stages.size() == 4)
	for i in range(4):
		if i < _stage_btns.size() and is_instance_valid(_stage_btns[i]):
			var sk: String = skeys[i]
			var has_mix: bool = not _draft.get_stage_mix(sk).is_empty()
			var is_sel: bool = (sk in _selected_stages) and not is_all
			_stage_btns[i].text = ("%s*" % labels[i]) if has_mix else labels[i]
			_stage_btns[i].modulate = Color.html("#ffd27d") if is_sel else Color.WHITE
	if _stage_btns.size() > 4 and is_instance_valid(_stage_btns[4]):
		_stage_btns[4].modulate = Color.html("#ffd27d") if is_all else Color.WHITE
	if is_instance_valid(_view_span_slider):
		_view_span_slider.set_value_no_signal(_view_span_frac)
	if is_instance_valid(_view_span_lbl):
		_view_span_lbl.text = "Full" if _view_span_frac >= 0.995 else ("%d%%" % int(roundf(_view_span_frac * 100.0)))
	if is_instance_valid(_heat_btn):
		_heat_btn.text = "Slope Map: ON" if _heatmap_on else "Slope Map: OFF"
		_heat_btn.modulate = Color.html("#8be896") if _heatmap_on else Color.WHITE


func _schedule_rebuild() -> void:
	if is_instance_valid(_rebuild_timer):
		_rebuild_timer.start()


func _on_viewport_gui_input(event: InputEvent) -> void:
	var max_span: float = maxf(600.0, maxf(_preview_span_x, _preview_span_z))
	var max_zoom: float = maxf(1600.0, max_span * 2.8)
	var pan_lim: float = maxf(600.0, max_span * 0.85)
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging_orbit = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging_pan = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_orbit_dist = maxf(40.0, _orbit_dist * 0.87)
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
	_update_projected_labels()


func _cancel_lab_build() -> void:
	_lab_mutex.lock()
	_lab_gen_id += 1
	_lab_completed.clear()
	_lab_in_flight = 0
	_lab_mutex.unlock()
	_lab_queue.clear()
	# Wait for the <=6 in-flight tasks on the main thread so VoxelGeneratorGraph is NEVER destroyed on a worker thread!
	var active_tasks: Array[Dictionary] = _lab_tasks.duplicate()
	_lab_tasks.clear()
	for t in active_tasks:
		var tid: int = int(t.get("tid", -1))
		if tid >= 0:
			WorkerThreadPool.wait_for_task_completion(tid)
	_lab_total_tiles = 0
	_lab_done_tiles = 0
	_lab_mesh_tiles = 0


func _clear_preview_chunks() -> void:
	if not is_instance_valid(_chunks_root):
		return
	for ch in _chunks_root.get_children():
		ch.queue_free()


func _prune_lab_tasks() -> void:
	var kept: Array[Dictionary] = []
	for t in _lab_tasks:
		var tid: int = int(t.get("tid", -1))
		if tid >= 0 and not WorkerThreadPool.is_task_completed(tid):
			kept.append(t)
		elif tid >= 0:
			WorkerThreadPool.wait_for_task_completion(tid)
	_lab_tasks = kept


func _worker_build_lab_tile(tile: Vector4i, gen_id: int, lod: int, graph: VoxelGeneratorGraph) -> void:
	if graph == null:
		return
	_lab_mutex.lock()
	var stale_before: bool = (gen_id != _lab_gen_id)
	_lab_mutex.unlock()
	if stale_before:
		return
	var origin_xz := Vector2i(tile.x, tile.y)
	var mesh_data: Dictionary = SurfaceNetsMesherScript.build_heightfield_tile_arrays(
		graph,
		origin_xz,
		tile.z,
		tile.w,
		lod,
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
	var cur_in_flight: int = _lab_in_flight
	_lab_mutex.unlock()
	var graph_ref: VoxelGeneratorGraph = _lab_graph
	var cur_lod: int = _preview_lod
	while not _lab_queue.is_empty() and cur_in_flight < MAX_LAB_IN_FLIGHT:
		var tile: Vector4i = _lab_queue.pop_front()
		_lab_mutex.lock()
		_lab_in_flight += 1
		cur_in_flight = _lab_in_flight
		_lab_mutex.unlock()
		var tid: int = WorkerThreadPool.add_task(
			_worker_build_lab_tile.bind(tile, cur_gen, cur_lod, graph_ref),
			true,
			"TerrainLabTile"
		)
		_lab_tasks.append({"tid": tid, "graph": graph_ref})


func _process(delta: float) -> void:
	if not visible:
		return

	# WASD + Q/E + Shift free camera movement (disabled only while typing in a LineEdit!)
	var focus_ctrl: Control = get_viewport().gui_get_focus_owner() if get_viewport() != null else null
	if not (focus_ctrl is LineEdit) and not (focus_ctrl is TextEdit):
		var move_f: float = (1.0 if Input.is_physical_key_pressed(KEY_W) else 0.0) - (1.0 if Input.is_physical_key_pressed(KEY_S) else 0.0)
		var move_r: float = (1.0 if Input.is_physical_key_pressed(KEY_D) else 0.0) - (1.0 if Input.is_physical_key_pressed(KEY_A) else 0.0)
		var move_u: float = (1.0 if Input.is_physical_key_pressed(KEY_E) else 0.0) - (1.0 if Input.is_physical_key_pressed(KEY_Q) else 0.0)
		if absf(move_f) > 0.01 or absf(move_r) > 0.01 or absf(move_u) > 0.01:
			var boost: float = 2.6 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0
			var spd: float = maxf(180.0, _orbit_dist * 0.72) * boost * delta
			var fwd := Vector3(-sin(_orbit_yaw), 0.0, -cos(_orbit_yaw))
			var right := Vector3(cos(_orbit_yaw), 0.0, -sin(_orbit_yaw))
			_pan_offset += (fwd * move_f + right * move_r + Vector3.UP * move_u) * spd
			var pan_lim: float = maxf(1200.0, maxf(_preview_span_x, _preview_span_z) * 0.90)
			_pan_offset.x = clampf(_pan_offset.x, -pan_lim, pan_lim)
			_pan_offset.z = clampf(_pan_offset.z, -pan_lim, pan_lim)
			_pan_offset.y = clampf(_pan_offset.y, -2600.0, 2600.0)
			_update_camera_transform()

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
		if (Time.get_ticks_usec() - commit_start) >= 24000:
			break

	_dispatch_lab_workers()
	_prune_lab_tasks()

	if did_any and is_instance_valid(_status_lbl):
		var dt_ms: float = float(Time.get_ticks_usec() - _lab_start_us) / 1000.0
		var cell_m: float = LIVE_VOXEL_SCALE * float(1 << _preview_lod)
		if _lab_done_tiles < _lab_total_tiles:
			_status_lbl.text = "%s · LOD%d (%.2fm) · Streaming %d/%d tiles..." % [
				_lab_header_txt, _preview_lod, cell_m, _lab_done_tiles, _lab_total_tiles
			]
		else:
			_status_lbl.text = "%s · LOD%d (%.2fm) · %d tiles in %.0fms · WASD/QE: Move · Drag: Orbit · Wheel: Zoom" % [
				_lab_header_txt, _preview_lod, cell_m, _lab_mesh_tiles, dt_ms
			]


func rebuild_preview(reframe_cam: bool = false) -> Dictionary:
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
	if is_instance_valid(_preview_mat):
		_preview_mat.set_shader_parameter("u_stage_snow", _draft.get_stage_snow_vec4())

	# Compute exact combined altitude & Z range across all selected stage(s) (single, Ctrl+Click combo, or All!)
	if _selected_stages.is_empty():
		_selected_stages = ["s2"]
	var y_min: float = 1e9
	var y_max: float = -1e9
	for sk in _selected_stages:
		var win: Vector2 = _stage_alt_window_for(sk, bounds)
		y_min = minf(y_min, win.x)
		y_max = maxf(y_max, win.y)
	var z_lo: float = vg.compute_base_z_core(y_min) # bottom of selected stage(s) (more positive Z)
	var z_hi: float = vg.compute_base_z_core(y_max) # top of selected stage(s) (more negative Z)

	var cx: float = _spot_offset_x
	var cy: float = (y_min + y_max) * 0.5
	var cz: float = (z_lo + z_hi) * 0.5

	var full_z_m: float = maxf(720.0, (z_lo - z_hi) + 180.0)
	var span_z_m: float = maxf(360.0, full_z_m * clampf(_view_span_frac, 0.20, 1.0))
	var span_x_m: float = clampf(span_z_m * 0.56, 540.0, 2600.0)
	var lod: int = 0
	if span_z_m <= 1650.0:
		lod = 0
	elif span_z_m <= 3900.0:
		lod = 1
	elif span_z_m <= 6800.0:
		lod = 2
	else:
		lod = 3

	_preview_span_x = span_x_m
	_preview_span_z = span_z_m
	_preview_lod = lod
	if reframe_cam:
		_orbit_dist = _recommended_orbit_dist(maxf(span_x_m, span_z_m))

	# Build exact 1mm-parity C++ SIMD 2D surface heightfield graph
	var next_graph: VoxelGeneratorGraph = vg.build_surface_height_graph(LIVE_VOXEL_SCALE)
	if not vg.last_compile_ok or next_graph == null:
		_lab_graph = null
		if is_instance_valid(_status_lbl):
			_status_lbl.text = "Terrain graph compile error — check console output!"
		return {"ms": 0.0, "tiles": 0}
	_lab_graph = next_graph

	var step_cells: int = 1 << lod
	var cell_world: float = LIVE_VOXEL_SCALE * float(step_cells)
	var cells_x_total: int = maxi(24, int(roundf(span_x_m / cell_world)))
	var cells_z_total: int = maxi(24, int(roundf(span_z_m / cell_world)))
	var grid_x: int = clampi(int(ceilf(float(cells_x_total) / 96.0)), 2, 5)
	var grid_z: int = clampi(int(ceilf(float(cells_z_total) / 96.0)), 2, 6)
	var base_x: int = cells_x_total / grid_x
	var rem_x: int = cells_x_total - base_x * grid_x
	var base_z: int = cells_z_total / grid_z
	var rem_z: int = cells_z_total - base_z * grid_z

	var start_cx_lod0: int = int(roundf(cx / LIVE_VOXEL_SCALE)) - (cells_x_total * step_cells) / 2
	var start_cz_lod0: int = int(roundf(cz / LIVE_VOXEL_SCALE)) - (cells_z_total * step_cells) / 2
	var actual_span_x: float = float(cells_x_total) * cell_world
	var actual_span_z: float = float(cells_z_total) * cell_world
	_preview_vg = vg
	_preview_slice_bounds = Vector4(float(start_cx_lod0) * LIVE_VOXEL_SCALE, float(start_cz_lod0) * LIVE_VOXEL_SCALE, actual_span_x, actual_span_z)
	_update_mix_line_overlay()

	var tiles: Array[Vector4i] = []
	var cur_z_lod0: int = start_cz_lod0
	for gz in range(grid_z):
		var c_z: int = base_z + (1 if gz < rem_z else 0)
		var cur_x_lod0: int = start_cx_lod0
		for gx in range(grid_x):
			var c_x: int = base_x + (1 if gx < rem_x else 0)
			tiles.append(Vector4i(cur_x_lod0, cur_z_lod0, c_x, c_z))
			cur_x_lod0 += c_x * step_cells
		cur_z_lod0 += c_z * step_cells

	var center_cell := Vector2(cx / LIVE_VOXEL_SCALE, cz / LIVE_VOXEL_SCALE)
	tiles.sort_custom(func(a: Vector4i, b: Vector4i) -> bool:
		var pa := Vector2(float(a.x) + float(a.z * step_cells) * 0.5, float(a.y) + float(a.w * step_cells) * 0.5)
		var pb := Vector2(float(b.x) + float(b.z * step_cells) * 0.5, float(b.y) + float(b.w * step_cells) * 0.5)
		return center_cell.distance_squared_to(pa) < center_cell.distance_squared_to(pb)
	)

	_lab_queue = tiles
	_lab_total_tiles = tiles.size()
	_lab_done_tiles = 0
	_lab_mesh_tiles = 0

	_pivot_base = Vector3(cx, cy, cz)
	_update_camera_transform()

	var stage_desc: String = "All Stages (S1–S4)" if _selected_stages.size() == 4 else "+".join(_selected_stages).to_upper()
	_lab_header_txt = "%s (%dm–%dm) · %.0f×%.0fm" % [
		stage_desc, int(roundf(y_min)), int(roundf(y_max)), actual_span_x, actual_span_z
	]
	if is_instance_valid(_status_lbl):
		_status_lbl.text = "%s · LOD%d (%.2fm) · Streaming 0/%d tiles..." % [_lab_header_txt, lod, cell_world, _lab_total_tiles]

	_dispatch_lab_workers()
	return {
		"ms": float(Time.get_ticks_usec() - _lab_start_us) / 1000.0,
		"tiles": _lab_total_tiles,
	}
