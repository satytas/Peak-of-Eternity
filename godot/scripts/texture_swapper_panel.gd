class_name TextureSwapperPanel
extends CanvasLayer

signal visibility_changed_custom(is_open: bool)

const CACHE_DIR: String = "user://pbr_cache"
const FREESTYLIZED_CDN: String = "https://pub-a67cbe8efa4c4ce3b56e525e91e4c311.r2.dev/Textures/1k/%s_1k.zip"
const AMBIENTCG_CDN: String = "https://ambientcg.com/get?file=%s_1K-JPG.zip"

const SLOTS: Array[Dictionary] = [
	{"id": "cliff_and_rock", "label": "Cliff + Rock Slabs (Linked)", "presets": ["cliff_rocks_08", "cliff_rocks_06", "cliff_rocks_07", "cliff_rocks_09", "cliff_rocks_01", "cliff_rocks_02", "cliff_rocks_04", "rock_01", "ground_stones_01", "Rock051", "Rock058"]},
	{"id": "cliff",          "label": "Cliff Terrain Only",          "presets": ["cliff_rocks_08", "cliff_rocks_06", "cliff_rocks_07", "cliff_rocks_09", "cliff_rocks_03", "rock_01", "Rock058"]},
	{"id": "rock_slab",      "label": "Rock Slabs & Boulders Only",  "presets": ["cliff_rocks_08", "cliff_rocks_01", "cliff_rocks_06", "ground_stones_01", "rock_01", "Rock051", "Rock030"]},
	{"id": "snow",           "label": "Snow (Ground + Rock Caps)",   "presets": ["snow_01", "Snow014", "Snow010A"]},
	{"id": "dirt",           "label": "Dirt & Trails",               "presets": ["ground_01", "ground_02", "desert_ground_01", "desert_ground_with_rocks_01", "Ground109", "Ground106"]},
	{"id": "grass",          "label": "Grass & Meadow",              "presets": ["grass_01", "grass_02", "grass_03", "grass_04", "moss_ground_01", "Ground037", "Grass004"]},
	{"id": "bark",           "label": "Tree Bark & Logs",            "presets": ["bark_01", "bark_02", "bark_03", "bark_04", "Bark014", "Bark015"]},
	{"id": "moss",           "label": "Moss & Pine Needles",         "presets": ["moss_ground_02", "moss_ground_01", "moss_ground_03", "grass_01", "Moss002"]},
	{"id": "ice",            "label": "Glacier Ice",                 "presets": ["ice_pop_01", "ice_with_grass_01", "Ice003", "Ice004"]},
]

var _world: MountainWorld
var _player: AscentPlayer
var _panel: PanelContainer
var _slot_opt: OptionButton
var _preset_opt: OptionButton
var _input_edit: LineEdit
var _dl_btn: Button
var _save_btn: Button
var _reset_btn: Button
var _cache_list: ItemList
var _status_lbl: Label
var _tex_toggle_btn: Button
var _poly_toggle_btn: Button
var _rand_toggle_btn: Button
var _randomize_on: bool = false
var _http: HTTPRequest

var _is_open: bool = false
var _busy: bool = false
var _pending_slug: String = ""
var _pending_slot: String = ""
var _active_cache_by_slot: Dictionary = {}


func setup(p_world: MountainWorld, p_player: AscentPlayer) -> void:
	_world = p_world
	_player = p_player
	layer = 32
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))

	_http = HTTPRequest.new()
	_http.timeout = 45.0
	_http.request_completed.connect(_on_http_completed)
	add_child(_http)

	_build_ui()
	_panel.visible = false
	_refresh_presets()
	_refresh_cache_list()


func _input(event: InputEvent) -> void:
	if _is_open and event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_ESCAPE:
			set_panel_open(false)
			get_viewport().set_input_as_handled()


func is_panel_open() -> bool:
	return _is_open


func set_panel_open(open: bool) -> void:
	if _is_open == open:
		return
	_is_open = open
	_panel.visible = _is_open
	if _is_open:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_refresh_toggle_labels()
		_refresh_cache_list()
	else:
		if _input_edit != null and _input_edit.has_focus():
			_input_edit.release_focus()
		if _player != null and not _player.settings_open and _player.is_active:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	visibility_changed_custom.emit(_is_open)


func toggle_panel() -> void:
	set_panel_open(not _is_open)


func _make_btn_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	return sb


func _style_btn(btn: Button, active: bool = false) -> void:
	if active:
		btn.add_theme_stylebox_override("normal", _make_btn_style(Color.html("#5e431f"), Color.html("#e3a84f")))
		btn.add_theme_stylebox_override("hover", _make_btn_style(Color.html("#735327"), Color.html("#f4c978")))
	else:
		btn.add_theme_stylebox_override("normal", _make_btn_style(Color.html("#21242b"), Color.html("#695b45")))
		btn.add_theme_stylebox_override("hover", _make_btn_style(Color.html("#2e323c"), Color.html("#c49a58")))
	btn.add_theme_stylebox_override("pressed", _make_btn_style(Color.html("#4a361a"), Color.html("#e3a84f")))
	btn.add_theme_color_override("font_color", Color.html("#f0e9db"))
	btn.focus_mode = Control.FOCUS_NONE


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.clip_contents = true
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 1.0
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.offset_left = -364.0
	_panel.offset_right = -16.0
	_panel.offset_top = 58.0
	_panel.offset_bottom = -58.0

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.html("#15171bf2")
	sb.border_color = Color.html("#8c734e")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 7)
	_panel.add_child(vb)

	# Header
	var hdr := HBoxContainer.new()
	hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(hdr)
	var title := Label.new()
	title.text = "Texture Lab (F4)"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color.html("#d4aa6a"))
	hdr.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.add_theme_font_size_override("font_size", 11)
	_style_btn(close_btn, false)
	close_btn.pressed.connect(func() -> void: set_panel_open(false))
	hdr.add_child(close_btn)

	var hint_lbl := Label.new()
	hint_lbl.text = "Right-Click: Toggle Camera / Mouse · F4 / Esc: Close"
	hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_lbl.add_theme_font_size_override("font_size", 11)
	hint_lbl.add_theme_color_override("font_color", Color.html("#9c9587"))
	vb.add_child(hint_lbl)

	# Quick shader toggles
	var tog_row := HBoxContainer.new()
	tog_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tog_row.add_theme_constant_override("separation", 6)
	vb.add_child(tog_row)
	_tex_toggle_btn = Button.new()
	_tex_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tex_toggle_btn.add_theme_font_size_override("font_size", 12)
	_style_btn(_tex_toggle_btn, false)
	_tex_toggle_btn.pressed.connect(func() -> void:
		if _player != null:
			_player.toggle_rover_texture()
			_refresh_toggle_labels()
	)
	tog_row.add_child(_tex_toggle_btn)

	_poly_toggle_btn = Button.new()
	_poly_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_poly_toggle_btn.add_theme_font_size_override("font_size", 12)
	_style_btn(_poly_toggle_btn, false)
	_poly_toggle_btn.pressed.connect(func() -> void:
		if _player != null:
			_player.toggle_poly_faces()
			_refresh_toggle_labels()
	)
	tog_row.add_child(_poly_toggle_btn)

	_rand_toggle_btn = Button.new()
	_rand_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rand_toggle_btn.add_theme_font_size_override("font_size", 12)
	_rand_toggle_btn.text = "Randomize Tiling: OFF"
	_rand_toggle_btn.tooltip_text = "Breaks up straight grid tiling lines on terrain and rocks using rotated blending."
	_style_btn(_rand_toggle_btn, false)
	_rand_toggle_btn.pressed.connect(_on_randomize_toggled)
	vb.add_child(_rand_toggle_btn)

	var sep1 := HSeparator.new()
	var sep_sb := StyleBoxLine.new()
	sep_sb.color = Color.html("#423c32")
	sep_sb.thickness = 1
	sep1.add_theme_stylebox_override("separator", sep_sb)
	vb.add_child(sep1)

	# Slot selector
	var slot_lbl := Label.new()
	slot_lbl.text = "Surface Slot"
	slot_lbl.add_theme_font_size_override("font_size", 12)
	slot_lbl.add_theme_color_override("font_color", Color.html("#efe8da"))
	vb.add_child(slot_lbl)

	_slot_opt = OptionButton.new()
	_slot_opt.focus_mode = Control.FOCUS_NONE
	_slot_opt.fit_to_longest_item = false
	_slot_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_slot_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slot_opt.add_theme_font_size_override("font_size", 12)
	for s in SLOTS:
		_slot_opt.add_item(str(s["label"]))
	_slot_opt.item_selected.connect(func(_idx: int) -> void: _refresh_presets())
	vb.add_child(_slot_opt)

	# Quick curated presets
	var pre_lbl := Label.new()
	pre_lbl.text = "Preset (FreeStylized / ambientCG)"
	pre_lbl.add_theme_font_size_override("font_size", 12)
	pre_lbl.add_theme_color_override("font_color", Color.html("#efe8da"))
	vb.add_child(pre_lbl)

	_preset_opt = OptionButton.new()
	_preset_opt.focus_mode = Control.FOCUS_NONE
	_preset_opt.fit_to_longest_item = false
	_preset_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_preset_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preset_opt.add_theme_font_size_override("font_size", 12)
	_preset_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0:
			_input_edit.text = _preset_opt.get_item_text(idx)
	)
	vb.add_child(_preset_opt)

	# URL / ID input
	var url_lbl := Label.new()
	url_lbl.text = "URL or Texture Slug"
	url_lbl.add_theme_font_size_override("font_size", 12)
	url_lbl.add_theme_color_override("font_color", Color.html("#efe8da"))
	vb.add_child(url_lbl)

	_input_edit = LineEdit.new()
	_input_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input_edit.add_theme_font_size_override("font_size", 12)
	_input_edit.placeholder_text = "cliff_rocks_08 or freestylized/ambientCG URL"
	_input_edit.text_submitted.connect(func(_t: String) -> void:
		_input_edit.release_focus()
		_on_download_apply_pressed()
	)
	vb.add_child(_input_edit)

	# Action buttons
	var act_row := HBoxContainer.new()
	act_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	act_row.add_theme_constant_override("separation", 6)
	vb.add_child(act_row)

	_dl_btn = Button.new()
	_dl_btn.text = "Download & Apply"
	_dl_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dl_btn.add_theme_font_size_override("font_size", 12)
	_style_btn(_dl_btn, true)
	_dl_btn.pressed.connect(_on_download_apply_pressed)
	act_row.add_child(_dl_btn)

	_reset_btn = Button.new()
	_reset_btn.text = "Reset"
	_reset_btn.add_theme_font_size_override("font_size", 12)
	_style_btn(_reset_btn, false)
	_reset_btn.pressed.connect(_on_reset_slot_pressed)
	act_row.add_child(_reset_btn)

	# Status label
	_status_lbl = Label.new()
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.text = "Pick a preset or paste any freestylized.com / ambientCG link."
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_lbl.add_theme_font_size_override("font_size", 11)
	_status_lbl.add_theme_color_override("font_color", Color.html("#b8c9a8"))
	vb.add_child(_status_lbl)

	var sep2 := HSeparator.new()
	sep2.add_theme_stylebox_override("separator", sep_sb)
	vb.add_child(sep2)

	# Cached quick-switch library
	var cache_hdr := HBoxContainer.new()
	cache_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(cache_hdr)
	var cache_lbl := Label.new()
	cache_lbl.text = "Saved Textures (Click to Swap)"
	cache_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cache_lbl.add_theme_font_size_override("font_size", 12)
	cache_lbl.add_theme_color_override("font_color", Color.html("#efe8da"))
	cache_hdr.add_child(cache_lbl)
	var open_dir_btn := Button.new()
	open_dir_btn.text = "Folder"
	open_dir_btn.add_theme_font_size_override("font_size", 11)
	_style_btn(open_dir_btn, false)
	open_dir_btn.pressed.connect(func() -> void: OS.shell_open(ProjectSettings.globalize_path(CACHE_DIR)))
	cache_hdr.add_child(open_dir_btn)

	_cache_list = ItemList.new()
	_cache_list.focus_mode = Control.FOCUS_NONE
	_cache_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cache_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cache_list.add_theme_font_size_override("font_size", 12)
	_cache_list.add_theme_stylebox_override("panel", _make_btn_style(Color.html("#101215"), Color.html("#4a4033")))
	_cache_list.item_selected.connect(_on_cache_item_selected)
	vb.add_child(_cache_list)

	# Save permanent default button
	_save_btn = Button.new()
	_save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_btn.text = "Save Slot as Game Default"
	_save_btn.add_theme_font_size_override("font_size", 12)
	_style_btn(_save_btn, false)
	_save_btn.pressed.connect(_on_save_default_pressed)
	vb.add_child(_save_btn)


func _on_randomize_toggled() -> void:
	_randomize_on = not _randomize_on
	RenderingServer.global_shader_parameter_set("g_tex_randomize", 1.0 if _randomize_on else 0.0)
	_refresh_toggle_labels()
	_set_status("Texture tiling randomization: %s" % ("ON (grid broken up)" if _randomize_on else "OFF (standard grid)"), false)


func _refresh_toggle_labels() -> void:
	if _player != null and _player.settings != null:
		var tex_on: bool = _player.settings.terrain_texture_enabled
		var poly_on: bool = _player.settings.poly_faceting > 0.05
		_tex_toggle_btn.text = "Textures: ON (U)" if tex_on else "Textures: OFF (U)"
		_poly_toggle_btn.text = "Poly Faces: ON (P)" if poly_on else "Poly Faces: OFF (P)"
		_style_btn(_tex_toggle_btn, tex_on)
		_style_btn(_poly_toggle_btn, poly_on)
	if is_instance_valid(_rand_toggle_btn):
		_rand_toggle_btn.text = "Randomize Tiling: ON" if _randomize_on else "Randomize Tiling: OFF"
		_style_btn(_rand_toggle_btn, _randomize_on)


func _current_slot_id() -> String:
	var idx: int = clampi(_slot_opt.selected, 0, SLOTS.size() - 1)
	return str(SLOTS[idx]["id"])


func _refresh_presets() -> void:
	_preset_opt.clear()
	var idx: int = clampi(_slot_opt.selected, 0, SLOTS.size() - 1)
	var presets: Array = SLOTS[idx]["presets"]
	for p in presets:
		_preset_opt.add_item(str(p))
	if not presets.is_empty():
		_preset_opt.select(0)
		_input_edit.text = str(presets[0])


func _refresh_cache_list() -> void:
	_cache_list.clear()
	var d := DirAccess.open(CACHE_DIR)
	if d == null:
		return
	var entries: Array[String] = []
	d.list_dir_begin()
	var nm: String = d.get_next()
	while nm != "":
		if d.current_is_dir() and not nm.begins_with("."):
			entries.append(nm)
		nm = d.get_next()
	d.list_dir_end()
	entries.sort()
	for e in entries:
		_cache_list.add_item(e)


func _parse_source(raw: String) -> Dictionary:
	var s: String = raw.strip_edges()
	if s.is_empty():
		return {}
	if s.ends_with(".zip") and (s.begins_with("http://") or s.begins_with("https://")):
		var slug_z: String = s.get_file().get_basename().replace("_1k", "").replace("_1K-JPG", "")
		return {"slug": slug_z, "url": s}
	# freestylized.com URL
	if s.find("freestylized.com/material/") != -1:
		var part: String = s.split("freestylized.com/material/")[1]
		var slug_f: String = part.split("/")[0].split("?")[0].strip_edges()
		if not slug_f.is_empty():
			return {"slug": slug_f, "url": FREESTYLIZED_CDN % slug_f}
	# ambientCG URL
	if s.find("ambientcg.com") != -1 and s.find("id=") != -1:
		var part_a: String = s.split("id=")[1]
		var slug_a: String = part_a.split("&")[0].split("#")[0].strip_edges()
		if not slug_a.is_empty():
			return {"slug": slug_a, "url": AMBIENTCG_CDN % slug_a}
	# Bare ID: Capital letter + digits => ambientCG (e.g., Rock051, Snow014); lowercase_slug => freestylized
	var rx_acg := RegEx.new()
	rx_acg.compile("^[A-Z][A-Za-z]+[0-9]{2,}[A-Za-z]?$")
	if rx_acg.search(s) != null:
		return {"slug": s, "url": AMBIENTCG_CDN % s}
	var clean_slug: String = s.trim_suffix("/").get_file()
	return {"slug": clean_slug, "url": FREESTYLIZED_CDN % clean_slug}


func _on_download_apply_pressed() -> void:
	if _busy:
		return
	var parsed: Dictionary = _parse_source(_input_edit.text)
	if parsed.is_empty():
		_set_status("Enter a texture slug or URL first.", true)
		return
	var slug: String = str(parsed["slug"])
	var url: String = str(parsed["url"])
	var slot: String = _current_slot_id()

	# Instant apply if already cached locally!
	if _try_apply_from_cache(slot, slug):
		_set_status("Instant-swapped [%s] -> %s (from cache)." % [slot, slug], false)
		return

	_busy = true
	_pending_slug = slug
	_pending_slot = slot
	_dl_btn.disabled = true
	_set_status("Downloading %s (1K)..." % slug, false)
	var err: Error = _http.request(url, ["User-Agent: Mozilla/5.0"])
	if err != OK:
		_busy = false
		_dl_btn.disabled = false
		_set_status("HTTP request error (%d) for %s" % [err, url], true)


func _on_http_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_busy = false
	_dl_btn.disabled = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300 or body.is_empty():
		_set_status("Download failed (HTTP %d) for '%s'. Check spelling or URL." % [response_code, _pending_slug], true)
		return

	var tmp_zip: String = CACHE_DIR + "/_tmp_dl.zip"
	var f := FileAccess.open(tmp_zip, FileAccess.WRITE)
	if f == null:
		_set_status("Could not write temporary zip.", true)
		return
	f.store_buffer(body)
	f.close()

	var zr := ZIPReader.new()
	if zr.open(tmp_zip) != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_zip))
		_set_status("Invalid zip downloaded for '%s'." % _pending_slug, true)
		return

	var col_buf := PackedByteArray()
	var nrm_buf := PackedByteArray()
	var rgh_buf := PackedByteArray()
	var col_ext: String = ""
	var nrm_ext: String = ""
	var rgh_ext: String = ""

	for path_in_zip in zr.get_files():
		var low: String = path_in_zip.get_file().to_lower()
		if not (low.ends_with(".png") or low.ends_with(".jpg") or low.ends_with(".jpeg")):
			continue
		var ext: String = low.get_extension()
		if col_buf.is_empty() and (low.find("color") != -1 or low.find("albedo") != -1 or low.find("diffuse") != -1):
			col_buf = zr.read_file(path_in_zip)
			col_ext = ext
		elif nrm_buf.is_empty() and (low.find("normal_gl") != -1 or low.find("normalgl") != -1):
			nrm_buf = zr.read_file(path_in_zip)
			nrm_ext = ext
		elif rgh_buf.is_empty() and low.find("roughness") != -1:
			rgh_buf = zr.read_file(path_in_zip)
			rgh_ext = ext

	# Fallback if zip only has a single "normal" without "_gl"
	if nrm_buf.is_empty():
		for path_in_zip in zr.get_files():
			var low2: String = path_in_zip.get_file().to_lower()
			if (low2.ends_with(".png") or low2.ends_with(".jpg") or low2.ends_with(".jpeg")) and low2.find("normal") != -1 and low2.find("dx") == -1:
				nrm_buf = zr.read_file(path_in_zip)
				nrm_ext = low2.get_extension()
				break

	zr.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_zip))

	if col_buf.is_empty() or nrm_buf.is_empty():
		_set_status("Zip for '%s' missing color or normal map." % _pending_slug, true)
		return

	var slug_dir: String = CACHE_DIR + "/" + _pending_slug
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(slug_dir))

	var col_img: Image = _decode_image(col_buf, col_ext)
	var nrm_img: Image = _decode_image(nrm_buf, nrm_ext)
	var rgh_img: Image = _decode_image(rgh_buf, rgh_ext) if not rgh_buf.is_empty() else null
	if col_img == null or nrm_img == null:
		_set_status("Failed to decode image maps for '%s'." % _pending_slug, true)
		return

	col_img.save_jpg(slug_dir + "/color.jpg", 0.90)
	nrm_img.save_jpg(slug_dir + "/normal.jpg", 0.90)
	if rgh_img != null:
		rgh_img.save_jpg(slug_dir + "/rough.jpg", 0.90)

	_apply_images(_pending_slot, _pending_slug, col_img, nrm_img, rgh_img)
	_refresh_cache_list()
	_set_status("Applied '%s' to [%s]!" % [_pending_slug, _pending_slot], false)


func _decode_image(buf: PackedByteArray, ext: String) -> Image:
	var img := Image.new()
	var err: Error = OK
	if ext == "png":
		err = img.load_png_from_buffer(buf)
	else:
		err = img.load_jpg_from_buffer(buf)
	if err != OK:
		return null
	return img


func _make_mipmap_tex(img: Image) -> ImageTexture:
	if img == null:
		return null
	var copy_img: Image = img.duplicate()
	if copy_img.is_compressed():
		copy_img.decompress()
	copy_img.generate_mipmaps()
	return ImageTexture.create_from_image(copy_img)


func _apply_images(slot: String, slug: String, col_img: Image, nrm_img: Image, rgh_img: Image) -> void:
	if _world == null:
		return
	var col_t: ImageTexture = _make_mipmap_tex(col_img)
	var nrm_t: ImageTexture = _make_mipmap_tex(nrm_img)
	var rgh_t: ImageTexture = _make_mipmap_tex(rgh_img) if rgh_img != null else null
	_world.apply_pbr_slot_textures(slot, col_t, nrm_t, rgh_t)
	_active_cache_by_slot[slot] = slug
	if slot == "cliff_and_rock":
		_active_cache_by_slot["cliff"] = slug
		_active_cache_by_slot["rock_slab"] = slug


func _try_apply_from_cache(slot: String, slug: String) -> bool:
	var slug_dir: String = CACHE_DIR + "/" + slug
	if not FileAccess.file_exists(slug_dir + "/color.jpg") or not FileAccess.file_exists(slug_dir + "/normal.jpg"):
		return false
	var col_img := Image.new()
	var nrm_img := Image.new()
	if col_img.load(slug_dir + "/color.jpg") != OK or nrm_img.load(slug_dir + "/normal.jpg") != OK:
		return false
	var rgh_img: Image = null
	if FileAccess.file_exists(slug_dir + "/rough.jpg"):
		rgh_img = Image.new()
		if rgh_img.load(slug_dir + "/rough.jpg") != OK:
			rgh_img = null
	_apply_images(slot, slug, col_img, nrm_img, rgh_img)
	return true


func _on_cache_item_selected(index: int) -> void:
	var slug: String = _cache_list.get_item_text(index)
	_input_edit.text = slug
	var slot: String = _current_slot_id()
	if _try_apply_from_cache(slot, slug):
		_set_status("Instant-swapped [%s] -> %s." % [slot, slug], false)


func _on_reset_slot_pressed() -> void:
	var slot: String = _current_slot_id()
	if _world != null:
		_world.reset_pbr_slot_default(slot)
	_active_cache_by_slot.erase(slot)
	_set_status("Reset [%s] back to project default." % slot, false)


func _on_save_default_pressed() -> void:
	var slot: String = _current_slot_id()
	var slug: String = str(_active_cache_by_slot.get(slot, ""))
	if slug.is_empty():
		_set_status("Apply a downloaded texture to [%s] first before saving." % slot, true)
		return
	var src_dir: String = CACHE_DIR + "/" + slug
	var targets: Array[String] = []
	if slot == "cliff_and_rock":
		targets = ["cliff", "rock_slab"]
	else:
		targets = [slot]
	var dst_root: String = ProjectSettings.globalize_path("res://assets/textures/pbr/")
	if not DirAccess.dir_exists_absolute(dst_root):
		_set_status("Project pbr folder not writable (running exported build?).", true)
		return
	for t_slot in targets:
		DirAccess.copy_absolute(ProjectSettings.globalize_path(src_dir + "/color.jpg"), dst_root + t_slot + "_color.jpg")
		DirAccess.copy_absolute(ProjectSettings.globalize_path(src_dir + "/normal.jpg"), dst_root + t_slot + "_normal.jpg")
		if FileAccess.file_exists(src_dir + "/rough.jpg") and t_slot in ["cliff", "rock_slab", "snow", "ice"]:
			DirAccess.copy_absolute(ProjectSettings.globalize_path(src_dir + "/rough.jpg"), dst_root + t_slot + "_rough.jpg")
	_set_status("Saved '%s' as permanent default for [%s]!" % [slug, slot], false)


func _set_status(msg: String, is_err: bool) -> void:
	_status_lbl.text = msg
	_status_lbl.add_theme_color_override("font_color", Color(0.98, 0.56, 0.52) if is_err else Color(0.72, 0.90, 0.78))
