class_name AscentHud
extends CanvasLayer

signal settings_changed(next_settings: AscentSettings)
signal start_requested()
signal settings_open_requested(open: bool)

var _settings: AscentSettings
var _ui_theme: Theme

var _crosshair: Panel
var _crosshair_style: StyleBoxFlat
var _impact_flash: ColorRect

var _elev_card: PanelContainer
var _elev_value: Label
var _fps_label: Label
var _stage_label: Label
var _top_hint_chip: PanelContainer
var _help_panel: PanelContainer

var _banner_panel: PanelContainer
var _banner_sub: Label
var _banner_title: Label

var _storm_bar: PanelContainer
var _storm_label: Label
var _shelter_bar: PanelContainer
var _shelter_label: Label
var _rope_bar: PanelContainer
var _rope_label: Label
var _climb_bar: PanelContainer
var _climb_label: Label

var _stamina_bar: ProgressBar
var _stamina_fill_sb: StyleBoxFlat

var _dev_panel: PanelContainer
var _dev_label: Label

var _badge_panel: PanelContainer
var _badge_label: Label

var _start_overlay: Control
var _play_btn: Button

var _settings_panel: PanelContainer
var _terrain_page: VBoxContainer
var _fog_page: VBoxContainer
var _render_page: VBoxContainer
var _copy_btn: Button
var _reset_btn: Button
var _slider_bindings: Array[Dictionary] = []

var _help_visible: bool = false
var _banner_timer: float = 0.0
var _badge_timer: float = 0.0
var _impact_timer: float = 0.0
var _copy_timer: float = 0.0
var _fps_accum: float = 0.0


func setup(initial_settings: AscentSettings) -> void:
	_settings = initial_settings.clone()
	layer = 10
	_ui_theme = _build_godot_theme()
	_build_ui()
	_sync_sliders_from_settings()


func toggle_help() -> void:
	_help_visible = not _help_visible
	_help_panel.visible = _help_visible


func _process(delta: float) -> void:
	_fps_accum += delta
	if _fps_accum >= 0.25:
		_fps_accum = 0.0
		var fps: int = int(round(Engine.get_frames_per_second()))
		_fps_label.text = "%d FPS" % fps
		if fps >= 55:
			_fps_label.add_theme_color_override("font_color", Color.html("#8be0a4"))
		elif fps >= 30:
			_fps_label.add_theme_color_override("font_color", Color.html("#f5ca72"))
		else:
			_fps_label.add_theme_color_override("font_color", Color.html("#ff7b7b"))
	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0:
			_banner_panel.visible = false
	if _badge_timer > 0.0:
		_badge_timer -= delta
		if _badge_timer <= 0.0:
			_badge_panel.visible = false
	if _impact_timer > 0.0:
		_impact_timer -= delta
		_impact_flash.color.a = maxf(0.0, (_impact_timer / 0.18) * 0.32)
	if _copy_timer > 0.0:
		_copy_timer -= delta
		if _copy_timer <= 0.0:
			_copy_btn.text = "Copy JSON"


func on_hud_updated(snap: Dictionary) -> void:
	_elev_value.text = "%.1f m" % float(snap["elevation"])
	_stage_label.text = "%s — %s" % [str(snap["stage_sub"]), str(snap["stage_name"])]

	var in_range: bool = bool(snap["in_range"])
	if in_range:
		_crosshair_style.bg_color = Color.html("#7ae6ff")
		_crosshair.scale = Vector2(1.65, 1.65)
	else:
		_crosshair_style.bg_color = Color(1.0, 1.0, 1.0, 0.9)
		_crosshair.scale = Vector2.ONE

	var active: bool = bool(snap["is_active"])
	var open: bool = bool(snap["settings_open"])
	_crosshair.visible = active and not open
	_top_hint_chip.visible = active and not open
	_help_panel.visible = active and not open and _help_visible
	_start_overlay.visible = not active and not open
	_settings_panel.visible = open
	_play_btn.text = "Resume Climb (Space)" if float(snap["elevation"]) > 5.0 else "Start Climb (Space)"

	var storm_phase: String = str(snap["storm_phase"])
	var storm_timer: float = float(snap["storm_timer"])
	if storm_phase == "warning":
		_storm_bar.visible = true
		_storm_label.text = "GALE WARNING (%.1fs) — Duck into Mountain Cave (C) or Anchor Rope (R)" % storm_timer
	elif storm_phase == "storm":
		_storm_bar.visible = true
		_storm_label.text = "BLIZZARD GALE (%.1fs) — STAY ANCHORED OR SHELTERED!" % storm_timer
	else:
		_storm_bar.visible = false

	var shelter_text: String = str(snap["shelter_text"])
	_shelter_bar.visible = not shelter_text.is_empty()
	_shelter_label.text = shelter_text

	var rope_text: String = str(snap["rope_text"])
	_rope_bar.visible = not rope_text.is_empty()
	_rope_label.text = rope_text

	var climb_text: String = str(snap["climb_prompt_text"])
	_climb_bar.visible = not climb_text.is_empty()
	_climb_label.text = climb_text

	_stamina_bar.visible = bool(snap["show_stamina"])
	_stamina_bar.value = clampf(float(snap["stamina"]), 0.0, 100.0)
	_stamina_fill_sb.bg_color = snap["stamina_color"]

	var dev_active: bool = bool(snap["dev_active"])
	_dev_panel.visible = dev_active
	if dev_active:
		var fly_str: String = "ON" if bool(snap["dev_fly"]) else "OFF"
		_dev_label.text = "DEV  |  Fly: %s (F)  |  Speed: %dx (V)  |  Up/Down: Space/C  |  Warp: 1–4  |  Hide: G" % [fly_str, int(snap["dev_speed"])]


func on_stage_changed(_idx: int, sub: String, title: String) -> void:
	_banner_sub.text = sub.to_upper()
	_banner_title.text = title
	_banner_panel.visible = true
	_banner_timer = 3.8


func on_badge_triggered(text: String) -> void:
	_badge_label.text = text
	_badge_panel.visible = true
	_badge_timer = 2.8


func on_impact_flashed() -> void:
	_impact_timer = 0.18
	_impact_flash.color.a = 0.32


func _build_godot_theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = 13

	var panel_sb := _make_flat_box(Color.html("#1b202be8"), Color.html("#374154"), 4, 12, 8)
	th.set_stylebox("panel", "PanelContainer", panel_sb)

	var btn_norm := _make_flat_box(Color.html("#28303e"), Color.html("#435066"), 4, 14, 7)
	var btn_hover := _make_flat_box(Color.html("#344054"), Color.html("#64789c"), 4, 14, 7)
	var btn_press := _make_flat_box(Color.html("#1d2430"), Color.html("#7aa2dc"), 4, 14, 7)
	var btn_dis := _make_flat_box(Color.html("#1b2029"), Color.html("#2d3442"), 4, 14, 7)
	th.set_stylebox("normal", "Button", btn_norm)
	th.set_stylebox("hover", "Button", btn_hover)
	th.set_stylebox("pressed", "Button", btn_press)
	th.set_stylebox("focus", "Button", btn_hover)
	th.set_stylebox("disabled", "Button", btn_dis)
	th.set_color("font_color", "Button", Color.html("#e2e8f0"))
	th.set_color("font_hover_color", "Button", Color.html("#ffffff"))
	th.set_color("font_pressed_color", "Button", Color.html("#a9cbff"))
	th.set_color("font_disabled_color", "Button", Color.html("#647084"))

	var tab_panel := _make_flat_box(Color.html("#181d26"), Color.html("#303848"), 0, 0, 0)
	var tab_sel := _make_flat_box(Color.html("#28303e"), Color.html("#6085bf"), 0, 14, 7)
	tab_sel.border_width_top = 2
	tab_sel.border_width_bottom = 0
	var tab_unsel := _make_flat_box(Color.html("#151921"), Color.html("#2b3240"), 0, 14, 7)
	var tab_hov := _make_flat_box(Color.html("#202632"), Color.html("#404a5e"), 0, 14, 7)
	th.set_stylebox("panel", "TabContainer", tab_panel)
	th.set_stylebox("tab_selected", "TabContainer", tab_sel)
	th.set_stylebox("tab_unselected", "TabContainer", tab_unsel)
	th.set_stylebox("tab_hovered", "TabContainer", tab_hov)
	th.set_color("font_selected_color", "TabContainer", Color.html("#f8fafc"))
	th.set_color("font_unselected_color", "TabContainer", Color.html("#94a3b8"))

	var slider_bg := StyleBoxFlat.new()
	slider_bg.bg_color = Color.html("#11151c")
	slider_bg.border_color = Color.html("#353e4e")
	slider_bg.set_border_width_all(1)
	slider_bg.set_corner_radius_all(3)
	slider_bg.content_margin_top = 4
	slider_bg.content_margin_bottom = 4
	th.set_stylebox("slider", "HSlider", slider_bg)

	var slider_fill := StyleBoxFlat.new()
	slider_fill.bg_color = Color.html("#5f97e8")
	slider_fill.set_corner_radius_all(3)
	th.set_stylebox("grabber_area", "HSlider", slider_fill)
	th.set_stylebox("grabber_area_highlight", "HSlider", slider_fill)

	var sep_sb := StyleBoxLine.new()
	sep_sb.color = Color.html("#313947")
	sep_sb.thickness = 1
	th.set_stylebox("separator", "HSeparator", sep_sb)

	th.set_color("font_color", "Label", Color.html("#e2e8f0"))
	return th


func _make_flat_box(
	bg: Color,
	border: Color,
	radius: int = 4,
	pad_x: int = 12,
	pad_y: int = 8
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _build_ui() -> void:
	var root := Control.new()
	root.theme = _ui_theme
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Fall impact red flash
	_impact_flash = ColorRect.new()
	_impact_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_impact_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_impact_flash.color = Color(0.706, 0.118, 0.118, 0.0)
	root.add_child(_impact_flash)

	# Center crosshair
	_crosshair = Panel.new()
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.custom_minimum_size = Vector2(6, 6)
	_crosshair.size = Vector2(6, 6)
	_crosshair.pivot_offset = Vector2(3, 3)
	_crosshair.anchor_left = 0.5
	_crosshair.anchor_top = 0.5
	_crosshair.anchor_right = 0.5
	_crosshair.anchor_bottom = 0.5
	_crosshair.offset_left = -3
	_crosshair.offset_top = -3
	_crosshair.offset_right = 3
	_crosshair.offset_bottom = 3
	_crosshair_style = StyleBoxFlat.new()
	_crosshair_style.bg_color = Color(1, 1, 1, 0.9)
	_crosshair_style.set_corner_radius_all(3)
	_crosshair.add_theme_stylebox_override("panel", _crosshair_style)
	root.add_child(_crosshair)

	# Compact Top-Left Altitude & Stage Card
	_elev_card = PanelContainer.new()
	_elev_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_elev_card.anchor_left = 0.0
	_elev_card.anchor_top = 0.0
	_elev_card.offset_left = 16
	_elev_card.offset_top = 16
	_elev_card.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#171c25d8"), Color.html("#343e52"), 4, 14, 9))
	root.add_child(_elev_card)

	var elev_vb := VBoxContainer.new()
	elev_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	elev_vb.add_theme_constant_override("separation", 2)
	_elev_card.add_child(elev_vb)

	var elev_row := HBoxContainer.new()
	elev_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	elev_row.add_theme_constant_override("separation", 8)
	elev_vb.add_child(elev_row)

	var alt_tag := Label.new()
	alt_tag.text = "ALT"
	alt_tag.add_theme_font_size_override("font_size", 11)
	alt_tag.add_theme_color_override("font_color", Color.html("#8c9bb0"))
	elev_row.add_child(alt_tag)

	_elev_value = Label.new()
	_elev_value.text = "0.0 m"
	_elev_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_elev_value.add_theme_font_size_override("font_size", 20)
	_elev_value.add_theme_color_override("font_color", Color.html("#ffffff"))
	elev_row.add_child(_elev_value)

	_fps_label = Label.new()
	_fps_label.text = "-- FPS"
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_fps_label.add_theme_font_size_override("font_size", 12)
	_fps_label.add_theme_color_override("font_color", Color.html("#8be0a4"))
	elev_row.add_child(_fps_label)

	_stage_label = Label.new()
	_stage_label.text = "Stage I — The Timberline Base"
	_stage_label.add_theme_font_size_override("font_size", 12)
	_stage_label.add_theme_color_override("font_color", Color.html("#f5ca72"))
	elev_vb.add_child(_stage_label)

	# Compact Top-Right Hint Chip
	_top_hint_chip = PanelContainer.new()
	_top_hint_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_hint_chip.anchor_left = 1.0
	_top_hint_chip.anchor_right = 1.0
	_top_hint_chip.anchor_top = 0.0
	_top_hint_chip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_top_hint_chip.offset_left = -16
	_top_hint_chip.offset_right = -16
	_top_hint_chip.offset_top = 16
	_top_hint_chip.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#171c25cc"), Color.html("#343e52"), 4, 12, 7))
	root.add_child(_top_hint_chip)

	var chip_lbl := Label.new()
	chip_lbl.text = "H: Controls   |   Tab: Settings   |   Esc: Pause"
	chip_lbl.add_theme_font_size_override("font_size", 12)
	chip_lbl.add_theme_color_override("font_color", Color.html("#cbd5e1"))
	_top_hint_chip.add_child(chip_lbl)

	# Collapsible Controls Reference Card (toggled with H)
	_help_panel = PanelContainer.new()
	_help_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_panel.anchor_left = 1.0
	_help_panel.anchor_right = 1.0
	_help_panel.anchor_top = 0.0
	_help_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_help_panel.offset_left = -16
	_help_panel.offset_right = -16
	_help_panel.offset_top = 56
	_help_panel.visible = false
	_help_panel.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#171c25ee"), Color.html("#46546e"), 4, 14, 10))
	root.add_child(_help_panel)

	var help_vb := VBoxContainer.new()
	help_vb.add_theme_constant_override("separation", 6)
	_help_panel.add_child(help_vb)
	var help_hdr := Label.new()
	help_hdr.text = "CONTROLS"
	help_hdr.add_theme_font_size_override("font_size", 11)
	help_hdr.add_theme_color_override("font_color", Color.html("#f5ca72"))
	help_vb.add_child(help_hdr)
	help_vb.add_child(_make_controls_grid())

	# Bottom Center Stack (Banner, Alert Bars, Stamina)
	var bottom_center := VBoxContainer.new()
	bottom_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_center.anchor_left = 0.5
	bottom_center.anchor_right = 0.5
	bottom_center.anchor_top = 1.0
	bottom_center.anchor_bottom = 1.0
	bottom_center.offset_left = -360
	bottom_center.offset_right = 360
	bottom_center.offset_top = -240
	bottom_center.offset_bottom = -38
	bottom_center.alignment = BoxContainer.ALIGNMENT_END
	bottom_center.add_theme_constant_override("separation", 6)
	root.add_child(bottom_center)

	_banner_panel = PanelContainer.new()
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_panel.visible = false
	_banner_panel.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#171c25ea"), Color.html("#4a556a"), 4, 24, 10))
	bottom_center.add_child(_banner_panel)

	var banner_vb := VBoxContainer.new()
	banner_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_vb.add_theme_constant_override("separation", 2)
	_banner_panel.add_child(banner_vb)

	_banner_sub = Label.new()
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.add_theme_font_size_override("font_size", 11)
	_banner_sub.add_theme_color_override("font_color", Color.html("#f5ca72"))
	banner_vb.add_child(_banner_sub)

	_banner_title = Label.new()
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_font_size_override("font_size", 20)
	_banner_title.add_theme_color_override("font_color", Color.html("#ffffff"))
	banner_vb.add_child(_banner_title)

	_storm_bar = _make_status_bar(Color.html("#33181ae8"), Color.html("#e06050"), Color.html("#ffd6c7"))
	_storm_label = _storm_bar.get_child(0) as Label
	bottom_center.add_child(_storm_bar)

	_shelter_bar = _make_status_bar(Color.html("#162c22e8"), Color.html("#52c986"), Color.html("#bdf7d2"))
	_shelter_label = _shelter_bar.get_child(0) as Label
	bottom_center.add_child(_shelter_bar)

	_rope_bar = _make_status_bar(Color.html("#2c2014e8"), Color.html("#e39b48"), Color.html("#ffe0b5"))
	_rope_label = _rope_bar.get_child(0) as Label
	bottom_center.add_child(_rope_bar)

	_climb_bar = _make_status_bar(Color.html("#1b212be8"), Color.html("#5a96d8"), Color.html("#eef3f8"))
	_climb_label = _climb_bar.get_child(0) as Label
	bottom_center.add_child(_climb_bar)

	_stamina_bar = ProgressBar.new()
	_stamina_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamina_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_stamina_bar.custom_minimum_size = Vector2(240, 12)
	_stamina_bar.min_value = 0.0
	_stamina_bar.max_value = 100.0
	_stamina_bar.value = 100.0
	_stamina_bar.show_percentage = false
	_stamina_bar.visible = false
	var stam_bg := _make_flat_box(Color.html("#13171fe6"), Color.html("#3b4455"), 2, 0, 0)
	_stamina_fill_sb = StyleBoxFlat.new()
	_stamina_fill_sb.bg_color = Color.html("#8be0a4")
	_stamina_bar.add_theme_stylebox_override("background", stam_bg)
	_stamina_bar.add_theme_stylebox_override("fill", _stamina_fill_sb)
	bottom_center.add_child(_stamina_bar)

	# Docked Bottom Dev Strip (when G is active)
	_dev_panel = PanelContainer.new()
	_dev_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dev_panel.anchor_left = 0.0
	_dev_panel.anchor_right = 1.0
	_dev_panel.anchor_top = 1.0
	_dev_panel.anchor_bottom = 1.0
	_dev_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_dev_panel.visible = false
	var dev_sb := _make_flat_box(Color.html("#171a23eb"), Color.html("#3a394c"), 0, 16, 6)
	dev_sb.border_width_left = 0
	dev_sb.border_width_right = 0
	dev_sb.border_width_bottom = 0
	_dev_panel.add_theme_stylebox_override("panel", dev_sb)
	root.add_child(_dev_panel)

	_dev_label = Label.new()
	_dev_label.add_theme_font_size_override("font_size", 12)
	_dev_label.add_theme_color_override("font_color", Color.html("#f5ca72"))
	_dev_panel.add_child(_dev_label)

	# Bottom-right Action Toast
	_badge_panel = PanelContainer.new()
	_badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_panel.anchor_left = 1.0
	_badge_panel.anchor_right = 1.0
	_badge_panel.anchor_top = 1.0
	_badge_panel.anchor_bottom = 1.0
	_badge_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_badge_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_badge_panel.offset_left = -16
	_badge_panel.offset_right = -16
	_badge_panel.offset_top = -38
	_badge_panel.offset_bottom = -38
	_badge_panel.visible = false
	_badge_panel.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#1b212be8"), Color.html("#4a6282"), 4, 12, 6))
	root.add_child(_badge_panel)

	_badge_label = Label.new()
	_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_badge_label.add_theme_font_size_override("font_size", 12)
	_badge_label.add_theme_color_override("font_color", Color.html("#cce2ff"))
	_badge_panel.add_child(_badge_label)

	_build_start_overlay(root)
	_build_settings_panel(root)


func _make_controls_grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 4)

	var pairs: Array[Array] = [
		["WASD / Arrows", "Move & Steer"],
		["Shift / C", "Sprint / Crouch (Shelter)"],
		["Space", "Jump / Wall-Lunge"],
		["Q or 1", "Draw / Sheathe Ice Picks"],
		["LMB / RMB", "Plant Left / Right Ice Pick"],
		["R", "Place / Retrieve Rope Piton"],
		["Tab / O", "World & View Settings"],
		["G / F11", "Dev Mode / Fullscreen"],
	]
	for p in pairs:
		var k := Label.new()
		k.text = str(p[0])
		k.add_theme_font_size_override("font_size", 12)
		k.add_theme_color_override("font_color", Color.html("#93c5fd"))
		grid.add_child(k)

		var d := Label.new()
		d.text = str(p[1])
		d.add_theme_font_size_override("font_size", 12)
		d.add_theme_color_override("font_color", Color.html("#e2e8f0"))
		grid.add_child(d)

	return grid


func _make_status_bar(bg: Color, accent: Color, text_col: Color) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	pc.visible = false
	var sb := _make_flat_box(bg, accent, 3, 14, 6)
	sb.border_width_left = 3
	pc.add_theme_stylebox_override("panel", sb)
	var lbl := Label.new()
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", text_col)
	pc.add_child(lbl)
	return pc


func _build_start_overlay(root: Control) -> void:
	_start_overlay = ColorRect.new()
	_start_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_start_overlay.color = Color(0.05, 0.07, 0.11, 0.52)
	root.add_child(_start_overlay)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_start_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(480, 0)
	card.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#1a202bf2"), Color.html("#3c4659"), 6, 26, 22))
	center.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	card.add_child(vb)

	var title := Label.new()
	title.text = "ASCENT"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color.html("#ffffff"))
	vb.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Endless Alpine Climb"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color.html("#f5ca72"))
	vb.add_child(subtitle)

	vb.add_child(HSeparator.new())

	var controls_box := PanelContainer.new()
	controls_box.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#131822"), Color.html("#2d3647"), 4, 14, 10))
	vb.add_child(controls_box)
	controls_box.add_child(_make_controls_grid())

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 10)
	vb.add_child(btn_row)

	_play_btn = Button.new()
	_play_btn.text = "Start Climb (Space)"
	_play_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_btn.add_theme_stylebox_override("normal", _make_flat_box(Color.html("#3465a4"), Color.html("#6aa1e8"), 4, 18, 9))
	_play_btn.add_theme_stylebox_override("hover", _make_flat_box(Color.html("#4278bd"), Color.html("#8bbaf5"), 4, 18, 9))
	_play_btn.pressed.connect(func() -> void: start_requested.emit())
	btn_row.add_child(_play_btn)

	var tune_btn := Button.new()
	tune_btn.text = "Settings (Tab)"
	tune_btn.pressed.connect(func() -> void: settings_open_requested.emit(true))
	btn_row.add_child(tune_btn)

	if not Engine.is_embedded_in_editor():
		var quit_btn := Button.new()
		quit_btn.text = "Quit"
		quit_btn.pressed.connect(func() -> void: get_tree().quit())
		btn_row.add_child(quit_btn)


func _build_settings_panel(root: Control) -> void:
	_settings_panel = PanelContainer.new()
	_settings_panel.anchor_left = 1.0
	_settings_panel.anchor_right = 1.0
	_settings_panel.anchor_top = 0.0
	_settings_panel.anchor_bottom = 1.0
	_settings_panel.offset_left = -410
	_settings_panel.offset_right = -14
	_settings_panel.offset_top = 14
	_settings_panel.offset_bottom = -14
	_settings_panel.visible = false
	_settings_panel.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#191e28f5"), Color.html("#3a4354"), 6, 0, 0))
	root.add_child(_settings_panel)

	var main_vb := VBoxContainer.new()
	main_vb.add_theme_constant_override("separation", 0)
	_settings_panel.add_child(main_vb)

	# Header
	var hdr := MarginContainer.new()
	hdr.add_theme_constant_override("margin_left", 14)
	hdr.add_theme_constant_override("margin_right", 10)
	hdr.add_theme_constant_override("margin_top", 10)
	hdr.add_theme_constant_override("margin_bottom", 8)
	main_vb.add_child(hdr)

	var hdr_hb := HBoxContainer.new()
	hdr.add_child(hdr_hb)
	var hdr_lbl := Label.new()
	hdr_lbl.text = "Settings"
	hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_lbl.add_theme_font_size_override("font_size", 15)
	hdr_lbl.add_theme_color_override("font_color", Color.html("#f5ca72"))
	hdr_hb.add_child(hdr_lbl)

	var close_btn := Button.new()
	close_btn.text = "Close (Tab)"
	close_btn.add_theme_font_size_override("font_size", 12)
	close_btn.pressed.connect(func() -> void: settings_open_requested.emit(false))
	hdr_hb.add_child(close_btn)

	# 1-Click Presets Row (makes tweaking fast & intuitive)
	var preset_margin := MarginContainer.new()
	preset_margin.add_theme_constant_override("margin_left", 14)
	preset_margin.add_theme_constant_override("margin_right", 14)
	preset_margin.add_theme_constant_override("margin_bottom", 10)
	main_vb.add_child(preset_margin)

	var preset_vb := VBoxContainer.new()
	preset_vb.add_theme_constant_override("separation", 5)
	preset_margin.add_child(preset_vb)

	var preset_lbl := Label.new()
	preset_lbl.text = "Quick Presets"
	preset_lbl.add_theme_font_size_override("font_size", 11)
	preset_lbl.add_theme_color_override("font_color", Color.html("#94a3b8"))
	preset_vb.add_child(preset_lbl)

	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 6)
	preset_vb.add_child(preset_row)

	_add_preset_btn(preset_row, "Default", func() -> void:
		_settings.reset_defaults()
	)
	_add_preset_btn(preset_row, "Gentle", func() -> void:
		_settings.reset_defaults()
		_settings.overall_steepness = 0.80
		_settings.cliff_coverage = 0.75
		_settings.pass_width = 1.35
	)
	_add_preset_btn(preset_row, "Extreme", func() -> void:
		_settings.reset_defaults()
		_settings.overall_steepness = 1.25
		_settings.cliff_coverage = 1.35
		_settings.cliff_relief = 1.30
	)
	_add_preset_btn(preset_row, "Clear Sky", func() -> void:
		_settings.fog_density = 0.55
		_settings.side_fog_amount = 0.15
		_settings.render_distance = 1150.0
	)

	# Tabs
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vb.add_child(tabs)

	_terrain_page = _make_tab_scroll(tabs, "Terrain")
	_fog_page = _make_tab_scroll(tabs, "Atmosphere")
	_render_page = _make_tab_scroll(tabs, "Controls & View")

	# Terrain Sliders
	_add_slider(_terrain_page, "Overall Steepness", "overall_steepness", 0.6, 1.6, 0.05, "x", "Base mountain incline across all stages.")
	_add_slider(_terrain_page, "Steep Cliff Patches", "cliff_coverage", 0.5, 1.5, 0.05, "x", "Amount of steep climbing walls vs. slopes.")
	_add_slider(_terrain_page, "Walkable Pass Width", "pass_width", 0.5, 1.8, 0.05, "x", "Width of winding mountain passes.")
	_add_slider(_terrain_page, "Cliff Wall Relief", "cliff_relief", 0.4, 1.8, 0.05, "x", "Height and jaggedness of cliff bands.")
	_add_slider(_terrain_page, "Stage Length", "stage_length_scale", 0.6, 1.6, 0.05, "x", "Elevation span of Stages II–IV.")

	# Atmosphere Sliders
	_add_slider(_fog_page, "Fog Density", "fog_density", 0.3, 2.2, 0.05, "x", "Overall atmospheric haze density.")
	_add_slider(_fog_page, "Side Mist Amount", "side_fog_amount", 0.0, 1.5, 0.05, "", "Extra peripheral mist on left & right flanks.")
	_add_slider(_fog_page, "Side Mist Pulse", "side_fog_pulse", 0.0, 1.0, 0.05, "", "How much side mist ebbs and flows.")
	_add_slider(_fog_page, "Clear Center Width", "side_fog_start_angle", 0.15, 0.85, 0.02, "", "Higher = wider clear view straight ahead.")
	_add_slider(_fog_page, "Horizon Curve", "fov_curve", 0.0, 2.0, 0.05, "x", "Panoramic bend across distant flanks.")

	# Controls & View Sliders
	_add_slider(_render_page, "Mouse Sensitivity", "mouse_sensitivity", 0.4, 2.5, 0.05, "x", "Camera look speed.")
	_add_slider(_render_page, "Camera FOV", "base_fov", 60.0, 95.0, 1.0, "°", "Field of view angle.")
	_add_slider(_render_page, "Render Distance", "render_distance", 400.0, 1400.0, 50.0, " m", "Draw distance & streamed mountain range.")

	var fs_btn := Button.new()
	fs_btn.text = "Toggle Fullscreen (F11)"
	fs_btn.pressed.connect(func() -> void:
		var cur_mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
		if cur_mode == DisplayServer.WINDOW_MODE_FULLSCREEN or cur_mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	)
	_render_page.add_child(fs_btn)

	# Footer Actions
	var footer := PanelContainer.new()
	footer.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#13171e"), Color.html("#2f3746"), 0, 14, 10))
	main_vb.add_child(footer)

	var foot_vb := VBoxContainer.new()
	foot_vb.add_theme_constant_override("separation", 6)
	footer.add_child(foot_vb)

	var json_row := HBoxContainer.new()
	json_row.add_theme_constant_override("separation", 6)
	foot_vb.add_child(json_row)

	_copy_btn = Button.new()
	_copy_btn.text = "Copy JSON"
	_copy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_copy_btn.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(_settings.to_json_string())
		_copy_btn.text = "Copied!"
		_copy_timer = 2.0
	)
	json_row.add_child(_copy_btn)

	_reset_btn = Button.new()
	_reset_btn.text = "Reset All"
	_reset_btn.pressed.connect(func() -> void:
		_settings.reset_defaults()
		_sync_sliders_from_settings()
		_emit_settings_update()
	)
	json_row.add_child(_reset_btn)

	var resume_btn := Button.new()
	resume_btn.text = "Back to Mountain (Tab)"
	resume_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resume_btn.add_theme_stylebox_override("normal", _make_flat_box(Color.html("#3465a4"), Color.html("#6aa1e8"), 4, 14, 8))
	resume_btn.add_theme_stylebox_override("hover", _make_flat_box(Color.html("#4278bd"), Color.html("#8bbaf5"), 4, 14, 8))
	resume_btn.pressed.connect(func() -> void: start_requested.emit())
	foot_vb.add_child(resume_btn)


func _add_preset_btn(row: HBoxContainer, label_text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = label_text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(func() -> void:
		cb.call()
		_sync_sliders_from_settings()
		_emit_settings_update()
	)
	row.add_child(b)


func _make_tab_scroll(tabs: TabContainer, tab_title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = tab_title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	scroll.add_child(margin)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 12)
	margin.add_child(vb)
	return vb


func _add_slider(
	parent: VBoxContainer,
	label_text: String,
	prop_name: String,
	min_v: float,
	max_v: float,
	step_v: float,
	suffix: String,
	hint_text: String
) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	parent.add_child(row)

	var top := HBoxContainer.new()
	row.add_child(top)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 12)
	top.add_child(lbl)

	var val_lbl := Label.new()
	val_lbl.add_theme_font_size_override("font_size", 12)
	val_lbl.add_theme_color_override("font_color", Color.html("#f5ca72"))
	top.add_child(val_lbl)

	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.value_changed.connect(func(v: float) -> void:
		_settings.set(prop_name, v)
		val_lbl.text = _fmt_val(v, step_v, suffix)
		_emit_settings_update()
	)
	row.add_child(slider)

	if not hint_text.is_empty():
		var hint := Label.new()
		hint.text = hint_text
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", Color.html("#8c9bb0"))
		row.add_child(hint)

	_slider_bindings.append({
		"prop": prop_name,
		"slider": slider,
		"val_lbl": val_lbl,
		"step": step_v,
		"suffix": suffix,
	})


func _fmt_val(v: float, step_v: float, suffix: String) -> String:
	if is_equal_approx(step_v, roundf(step_v)):
		return "%.0f%s" % [v, suffix]
	return "%.2f%s" % [v, suffix]


func _sync_sliders_from_settings() -> void:
	for b in _slider_bindings:
		var prop: String = str(b["prop"])
		var slider: HSlider = b["slider"]
		var val_lbl: Label = b["val_lbl"]
		var v: float = float(_settings.get(prop))
		slider.set_value_no_signal(v)
		val_lbl.text = _fmt_val(v, float(b["step"]), str(b["suffix"]))
	_reset_btn.disabled = not _settings.is_modified()


func _emit_settings_update() -> void:
	_reset_btn.disabled = not _settings.is_modified()
	settings_changed.emit(_settings.clone())
