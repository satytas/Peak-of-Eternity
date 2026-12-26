class_name TextureSwapperPanel
extends CanvasLayer

signal visibility_changed_custom(is_open: bool)

const CACHE_DIR: String = "user://pbr_cache"
const FREESTYLIZED_CDN: String = "https://pub-a67cbe8efa4c4ce3b56e525e91e4c311.r2.dev/Textures/1k/%s_1k.zip"
const AMBIENTCG_CDN: String = "https://ambientcg.com/get?file=%s_1K-JPG.zip"
const POLYHAVEN_API: String = "https://api.polyhaven.com/files/%s"

# Bitmask matches voxel_terrain.gdshader & prop_curve_fog.gdshader g_tex_rand_mask:
# 1=cliff, 2=rock_slab, 4=snow, 8=dirt, 16=grass, 32=ice, 64=bark, 128=moss
const SLOTS: Array[Dictionary] = [
	{"id": "cliff_and_rock", "short": "Cliff+Rock", "label": "Cliff + Rock Slabs (Linked)", "rand_bit": 3,   "presets": ["cliff_rocks_08", "cliff_rocks_06", "cliff_rocks_07", "cliff_rocks_09", "cliff_rocks_01", "cliff_rocks_02", "cliff_rocks_04", "rock_01", "ground_stones_01", "Rock051", "Rock058"]},
	{"id": "cliff",          "short": "Cliff",      "label": "Cliff Terrain Only",          "rand_bit": 1,   "presets": ["cliff_rocks_08", "cliff_rocks_06", "cliff_rocks_07", "cliff_rocks_09", "cliff_rocks_03", "rock_01", "Rock058"]},
	{"id": "rock_slab",      "short": "Rock Slabs", "label": "Rock Slabs & Boulders Only",  "rand_bit": 2,   "presets": ["cliff_rocks_08", "cliff_rocks_01", "cliff_rocks_06", "ground_stones_01", "rock_01", "Rock051", "Rock030"]},
	{"id": "snow",           "short": "Snow",       "label": "Snow (Ground + Rock Caps)",   "rand_bit": 4,   "presets": ["snow_01", "Snow014", "Snow010A"]},
	{"id": "dirt",           "short": "Dirt",       "label": "Dirt & Trails",               "rand_bit": 8,   "presets": ["ground_01", "ground_02", "desert_ground_01", "desert_ground_with_rocks_01", "Ground109", "Ground106"]},
	{"id": "grass",          "short": "Grass",      "label": "Grass & Meadow",              "rand_bit": 16,  "presets": ["grass_01", "grass_02", "grass_03", "grass_04", "moss_ground_01", "Ground037", "Grass004"]},
	{"id": "bark",           "short": "Bark",       "label": "Tree Bark & Logs",            "rand_bit": 64,  "presets": ["bark_01", "bark_02", "bark_03", "bark_04", "Bark014", "Bark015"]},
	{"id": "moss",           "short": "Moss",       "label": "Moss & Pine Needles",         "rand_bit": 128, "presets": ["moss_ground_02", "moss_ground_01", "moss_ground_03", "grass_01", "Moss002"]},
	{"id": "ice",            "short": "Ice",        "label": "Glacier Ice",                 "rand_bit": 32,  "presets": ["ice_pop_01", "ice_with_grass_01", "Ice003", "Ice004"]},
]

var _world: MountainWorld
var _player: AscentPlayer
var _panel: PanelContainer
var _slot_opt: OptionButton
var _preset_opt: OptionButton
var _input_edit: LineEdit
var _dl_btn: Button
var _browse_btn: Button
var _save_btn: Button
var _reset_btn: Button
var _status_lbl: Label
var _tex_toggle_btn: Button
var _poly_toggle_btn: Button
var _rand_toggle_btn: Button
var _file_dialog: FileDialog
var _http: HTTPRequest

var _is_open: bool = false
var _busy: bool = false
var _rand_mask: int = 0
var _pending_slug: String = ""
var _pending_slot: String = ""
var _pending_kind: String = "zip"
var _pending_ext: String = ""
var _pending_queue: Array[Dictionary] = []
var _pending_maps: Dictionary = {}
var _active_cache_by_slot: Dictionary = {}
var _updating_dropdown: bool = false


func setup(p_world: MountainWorld, p_player: AscentPlayer) -> void:
	_world = p_world
	_player = p_player
	layer = 32
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))

	_http = HTTPRequest.new()
	_http.timeout = 45.0
	_http.request_completed.connect(_on_http_completed)
	add_child(_http)

	_build_file_dialog()
	_build_ui()
	_panel.visible = false
	_refresh_presets()


func _input(event: InputEvent) -> void:
	if _is_open and event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_ESCAPE:
			if _file_dialog != null and _file_dialog.visible:
				_file_dialog.hide()
				get_viewport().set_input_as_handled()
				return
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
		_refresh_presets()
	else:
		if _input_edit != null and _input_edit.has_focus():
			_input_edit.release_focus()
		if _file_dialog != null and _file_dialog.visible:
			_file_dialog.hide()
		if _player != null and not _player.settings_open and _player.is_active:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	visibility_changed_custom.emit(_is_open)


func toggle_panel() -> void:
	set_panel_open(not _is_open)


func _build_file_dialog() -> void:
	_file_dialog = FileDialog.new()
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.title = "Select Texture (.zip, .png, .jpg, .webp)"
	_file_dialog.filters = PackedStringArray([
		"*.zip ; Texture ZIP Archives",
		"*.png, *.jpg, *.jpeg, *.webp ; Image Files",
	])
	_file_dialog.size = Vector2i(760, 480)
	_file_dialog.file_selected.connect(_on_local_file_selected)
	add_child(_file_dialog)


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
	_panel.anchor_bottom = 0.0
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.offset_left = -364.0
	_panel.offset_right = -16.0
	_panel.offset_top = 58.0
	_panel.offset_bottom = 0.0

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
	vb.add_theme_constant_override("separation", 8)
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

	# Quick global shader toggles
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
	_slot_opt.item_selected.connect(func(_idx: int) -> void:
		_refresh_toggle_labels()
		_refresh_presets()
	)
	vb.add_child(_slot_opt)

	# Per-slot Randomize Tiling toggle
	_rand_toggle_btn = Button.new()
	_rand_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rand_toggle_btn.add_theme_font_size_override("font_size", 12)
	_rand_toggle_btn.tooltip_text = "Randomly rotates & blends tiling ONLY on the selected surface slot."
	_style_btn(_rand_toggle_btn, false)
	_rand_toggle_btn.pressed.connect(_on_randomize_toggled)
	vb.add_child(_rand_toggle_btn)

	# Unified Texture Selector (Auto-applies on selection; ✓ = already downloaded)
	var pre_lbl := Label.new()
	pre_lbl.text = "Texture (Select to Apply · ✓ = Downloaded)"
	pre_lbl.add_theme_font_size_override("font_size", 12)
	pre_lbl.add_theme_color_override("font_color", Color.html("#efe8da"))
	vb.add_child(pre_lbl)

	_preset_opt = OptionButton.new()
	_preset_opt.focus_mode = Control.FOCUS_NONE
	_preset_opt.fit_to_longest_item = false
	_preset_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_preset_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preset_opt.add_theme_font_size_override("font_size", 12)
	_preset_opt.item_selected.connect(_on_texture_dropdown_selected)
	vb.add_child(_preset_opt)

	# Any URL / Slug / Local Path input
	var url_lbl := Label.new()
	url_lbl.text = "Add Any Texture (URL, Slug, or Local Path)"
	url_lbl.add_theme_font_size_override("font_size", 12)
	url_lbl.add_theme_color_override("font_color", Color.html("#efe8da"))
	vb.add_child(url_lbl)

	_input_edit = LineEdit.new()
	_input_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input_edit.add_theme_font_size_override("font_size", 12)
	_input_edit.placeholder_text = "FreeStylized, Poly Haven, ambientCG, .zip/.png URL"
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
	_dl_btn.text = "Apply"
	_dl_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dl_btn.add_theme_font_size_override("font_size", 12)
	_style_btn(_dl_btn, true)
	_dl_btn.pressed.connect(_on_download_apply_pressed)
	act_row.add_child(_dl_btn)

	_browse_btn = Button.new()
	_browse_btn.text = "Browse..."
	_browse_btn.add_theme_font_size_override("font_size", 12)
	_style_btn(_browse_btn, false)
	_browse_btn.pressed.connect(func() -> void:
		if _input_edit.has_focus():
			_input_edit.release_focus()
		_file_dialog.popup_centered()
	)
	act_row.add_child(_browse_btn)

	_reset_btn = Button.new()
	_reset_btn.text = "Reset"
	_reset_btn.add_theme_font_size_override("font_size", 12)
	_style_btn(_reset_btn, false)
	_reset_btn.pressed.connect(_on_reset_slot_pressed)
	act_row.add_child(_reset_btn)

	# Status label
	_status_lbl = Label.new()
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.text = "Pick a texture above, paste any URL, or browse a local file."
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_lbl.add_theme_font_size_override("font_size", 11)
	_status_lbl.add_theme_color_override("font_color", Color.html("#b8c9a8"))
	vb.add_child(_status_lbl)

	# Save permanent default button
	_save_btn = Button.new()
	_save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_btn.text = "Save Slot as Game Default"
	_save_btn.add_theme_font_size_override("font_size", 12)
	_style_btn(_save_btn, false)
	_save_btn.pressed.connect(_on_save_default_pressed)
	vb.add_child(_save_btn)


func _current_slot_dict() -> Dictionary:
	var idx: int = clampi(_slot_opt.selected, 0, SLOTS.size() - 1)
	return SLOTS[idx]


func _current_slot_id() -> String:
	return str(_current_slot_dict()["id"])


func _is_slot_rand_on(bit: int) -> bool:
	return (_rand_mask & bit) == bit


func _on_randomize_toggled() -> void:
	var slot_d: Dictionary = _current_slot_dict()
	var bit: int = int(slot_d["rand_bit"])
	var turn_on: bool = not _is_slot_rand_on(bit)
	if turn_on:
		_rand_mask = _rand_mask | bit
	else:
		_rand_mask = _rand_mask & (~bit)
	RenderingServer.global_shader_parameter_set("g_tex_rand_mask", _rand_mask)
	_refresh_toggle_labels()
	_set_status("Randomize [%s]: %s" % [str(slot_d["short"]), "ON" if turn_on else "OFF"], false)


func _refresh_toggle_labels() -> void:
	if _player != null and _player.settings != null:
		var tex_on: bool = _player.settings.terrain_texture_enabled
		var poly_on: bool = _player.settings.poly_faceting > 0.05
		_tex_toggle_btn.text = "Textures: ON (U)" if tex_on else "Textures: OFF (U)"
		_poly_toggle_btn.text = "Poly Faces: ON (P)" if poly_on else "Poly Faces: OFF (P)"
		_style_btn(_tex_toggle_btn, tex_on)
		_style_btn(_poly_toggle_btn, poly_on)
	if is_instance_valid(_rand_toggle_btn) and is_instance_valid(_slot_opt):
		var slot_d: Dictionary = _current_slot_dict()
		var rand_on: bool = _is_slot_rand_on(int(slot_d["rand_bit"]))
		_rand_toggle_btn.text = "Randomize [%s]: ON" % str(slot_d["short"]) if rand_on else "Randomize [%s]: OFF" % str(slot_d["short"])
		_style_btn(_rand_toggle_btn, rand_on)


func _get_cached_slugs() -> Array[String]:
	var entries: Array[String] = []
	var d := DirAccess.open(CACHE_DIR)
	if d == null:
		return entries
	d.list_dir_begin()
	var nm: String = d.get_next()
	while nm != "":
		if d.current_is_dir() and not nm.begins_with("."):
			var slug_dir: String = CACHE_DIR + "/" + nm
			if FileAccess.file_exists(slug_dir + "/color.jpg") and FileAccess.file_exists(slug_dir + "/normal.jpg"):
				entries.append(nm)
		nm = d.get_next()
	d.list_dir_end()
	entries.sort()
	return entries


func _is_cached(slug: String) -> bool:
	var slug_dir: String = CACHE_DIR + "/" + slug
	return FileAccess.file_exists(slug_dir + "/color.jpg") and FileAccess.file_exists(slug_dir + "/normal.jpg")


func _refresh_presets() -> void:
	_updating_dropdown = true
	_preset_opt.clear()

	var slot_d: Dictionary = _current_slot_dict()
	var slot_id: String = str(slot_d["id"])
	var presets: Array = slot_d["presets"]
	var cached: Array[String] = _get_cached_slugs()

	# Item 0: project default
	_preset_opt.add_item("(Default)")
	_preset_opt.set_item_metadata(0, "__default__")

	var seen: Dictionary = {}
	for p in presets:
		var slug: String = str(p)
		if seen.has(slug):
			continue
		seen[slug] = true
		var label: String = ("✓ " + slug) if _is_cached(slug) else slug
		var idx: int = _preset_opt.item_count
		_preset_opt.add_item(label)
		_preset_opt.set_item_metadata(idx, slug)

	# Append any extra downloaded/imported textures so every downloaded item is selectable right here
	for c_slug in cached:
		if seen.has(c_slug):
			continue
		seen[c_slug] = true
		var idx2: int = _preset_opt.item_count
		_preset_opt.add_item("✓ " + c_slug)
		_preset_opt.set_item_metadata(idx2, c_slug)

	# Select currently active texture for this slot without triggering download
	var active_slug: String = str(_active_cache_by_slot.get(slot_id, "__default__"))
	var found_idx: int = 0
	for i in _preset_opt.item_count:
		if str(_preset_opt.get_item_metadata(i)) == active_slug:
			found_idx = i
			break
	_preset_opt.select(found_idx)
	_updating_dropdown = false


func _on_texture_dropdown_selected(idx: int) -> void:
	if _updating_dropdown or idx < 0:
		return
	var slug: String = str(_preset_opt.get_item_metadata(idx))
	if slug == "__default__":
		_on_reset_slot_pressed()
		return
	var slot: String = _current_slot_id()
	if _is_cached(slug):
		if _try_apply_from_cache(slot, slug):
			_set_status("Applied [%s] -> %s" % [str(_current_slot_dict()["short"]), slug], false)
			return
	_input_edit.text = slug
	_on_download_apply_pressed()


func _parse_source(raw: String) -> Dictionary:
	var s: String = raw.strip_edges().trim_prefix("\"").trim_suffix("\"")
	if s.is_empty():
		return {}

	# Local file or folder path
	if FileAccess.file_exists(s) or DirAccess.dir_exists_absolute(s):
		var local_slug: String = _sanitize_slug(s.get_file().get_basename())
		if local_slug.is_empty():
			local_slug = "local_tex"
		return {"slug": local_slug, "url": s, "kind": "local"}

	var low: String = s.to_lower()
	# Poly Haven URL (https://polyhaven.com/a/<slug>)
	if low.find("polyhaven.com/a/") != -1:
		var part_ph: String = s.split("polyhaven.com/a/")[1]
		var slug_ph: String = _sanitize_slug(part_ph.split("/")[0].split("?")[0])
		if not slug_ph.is_empty():
			return {"slug": slug_ph, "url": POLYHAVEN_API % slug_ph, "kind": "polyhaven_api"}

	# Direct image URL (.png, .jpg, .jpeg, .webp)
	if (low.begins_with("http://") or low.begins_with("https://")):
		var clean_no_q: String = low.split("?")[0]
		for ext in ["png", "jpg", "jpeg", "webp"]:
			if clean_no_q.ends_with("." + ext):
				var img_slug: String = _sanitize_slug(s.split("?")[0].get_file().get_basename())
				if img_slug.is_empty():
					img_slug = "web_tex"
				return {"slug": img_slug, "url": s, "kind": "direct_image", "ext": ext}
		if clean_no_q.ends_with(".zip"):
			var slug_z: String = _sanitize_slug(s.split("?")[0].get_file().get_basename().replace("_1k", "").replace("_1K-JPG", ""))
			return {"slug": slug_z, "url": s, "kind": "zip"}

	# freestylized.com material page URL
	if low.find("freestylized.com/material/") != -1:
		var part: String = s.split("freestylized.com/material/")[1]
		var slug_f: String = _sanitize_slug(part.split("/")[0].split("?")[0])
		if not slug_f.is_empty():
			return {"slug": slug_f, "url": FREESTYLIZED_CDN % slug_f, "kind": "zip"}

	# ambientCG URL
	if low.find("ambientcg.com") != -1 and low.find("id=") != -1:
		var part_a: String = s.split("id=")[1]
		var slug_a: String = _sanitize_slug(part_a.split("&")[0].split("#")[0])
		if not slug_a.is_empty():
			return {"slug": slug_a, "url": AMBIENTCG_CDN % slug_a, "kind": "zip"}

	# Bare ID: Capital + digits => ambientCG (Rock051), otherwise FreeStylized slug
	var rx_acg := RegEx.new()
	rx_acg.compile("^[A-Z][A-Za-z]+[0-9]{2,}[A-Za-z]?$")
	if rx_acg.search(s) != null:
		return {"slug": s, "url": AMBIENTCG_CDN % s, "kind": "zip"}
	var clean_slug: String = _sanitize_slug(s.trim_suffix("/").get_file())
	return {"slug": clean_slug, "url": FREESTYLIZED_CDN % clean_slug, "kind": "zip"}


func _sanitize_slug(raw: String) -> String:
	var out: String = raw.strip_edges()
	var rx := RegEx.new()
	rx.compile("[^A-Za-z0-9_\\-]")
	out = rx.sub(out, "_", true)
	return out.trim_prefix("_").trim_suffix("_")


func _on_local_file_selected(path: String) -> void:
	_input_edit.text = path
	_on_download_apply_pressed()


func _on_download_apply_pressed() -> void:
	if _busy:
		return
	var parsed: Dictionary = _parse_source(_input_edit.text)
	if parsed.is_empty():
		_set_status("Enter a URL, slug, or click Browse... to pick a file.", true)
		return
	var slug: String = str(parsed["slug"])
	var url: String = str(parsed["url"])
	var kind: String = str(parsed["kind"])
	var slot: String = _current_slot_id()

	if kind == "local":
		_load_local_source(slot, slug, url)
		return

	# Instant apply if already cached locally
	if _is_cached(slug) and _try_apply_from_cache(slot, slug):
		_refresh_presets()
		_set_status("Applied [%s] -> %s" % [str(_current_slot_dict()["short"]), slug], false)
		return

	_busy = true
	_pending_slug = slug
	_pending_slot = slot
	_pending_kind = kind
	_pending_ext = str(parsed.get("ext", ""))
	_pending_queue.clear()
	_pending_maps.clear()
	_dl_btn.disabled = true
	_set_status("Downloading %s..." % slug, false)
	var err: Error = _http.request(url, ["User-Agent: Mozilla/5.0"])
	if err != OK:
		_busy = false
		_dl_btn.disabled = false
		_set_status("HTTP request error (%d) for %s" % [err, slug], true)


func _load_local_source(slot: String, slug: String, path: String) -> void:
	if DirAccess.dir_exists_absolute(path):
		var d := DirAccess.open(path)
		if d == null:
			_set_status("Cannot open folder: %s" % path, true)
			return
		var col_p: String = ""
		var nrm_p: String = ""
		var rgh_p: String = ""
		var first_img: String = ""
		d.list_dir_begin()
		var nm: String = d.get_next()
		while nm != "":
			if not d.current_is_dir():
				var low: String = nm.to_lower()
				if low.ends_with(".png") or low.ends_with(".jpg") or low.ends_with(".jpeg") or low.ends_with(".webp"):
					var full: String = path.path_join(nm)
					if first_img.is_empty():
						first_img = full
					if col_p.is_empty() and (low.find("color") != -1 or low.find("albedo") != -1 or low.find("diffuse") != -1 or low.find("diff") != -1):
						col_p = full
					elif nrm_p.is_empty() and (low.find("normal_gl") != -1 or low.find("normalgl") != -1 or low.find("nor_gl") != -1):
						nrm_p = full
					elif rgh_p.is_empty() and (low.find("roughness") != -1 or low.find("rough") != -1):
						rgh_p = full
			nm = d.get_next()
		d.list_dir_end()
		if col_p.is_empty():
			col_p = first_img
		if col_p.is_empty():
			_set_status("No image files found in folder.", true)
			return
		var col_img: Image = _load_image_file(col_p)
		if col_img == null:
			_set_status("Failed to load image: %s" % col_p.get_file(), true)
			return
		var nrm_img: Image = _load_image_file(nrm_p) if not nrm_p.is_empty() else _generate_normal_from_color(col_img)
		var rgh_img: Image = _load_image_file(rgh_p) if not rgh_p.is_empty() else null
		_save_and_apply_maps(slot, slug, col_img, nrm_img, rgh_img)
		return

	var ext: String = path.get_extension().to_lower()
	if ext == "zip":
		var buf: PackedByteArray = FileAccess.get_file_as_bytes(path)
		if buf.is_empty():
			_set_status("Could not read ZIP file.", true)
			return
		_process_zip_bytes(slot, slug, buf)
		return

	if ext in ["png", "jpg", "jpeg", "webp"]:
		var col_img2: Image = _load_image_file(path)
		if col_img2 == null:
			_set_status("Failed to decode image file.", true)
			return
		var nrm_auto: Image = _generate_normal_from_color(col_img2)
		_save_and_apply_maps(slot, slug, col_img2, nrm_auto, null)
		return

	_set_status("Unsupported file type: .%s" % ext, true)


func _load_image_file(path: String) -> Image:
	var img := Image.new()
	if img.load(path) != OK:
		return null
	return img


func _on_http_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300 or body.is_empty():
		_busy = false
		_dl_btn.disabled = false
		_set_status("Download failed (HTTP %d) for '%s'." % [response_code, _pending_slug], true)
		return

	if _pending_kind == "polyhaven_api":
		_handle_polyhaven_json(body)
		return

	if _pending_kind == "polyhaven_map":
		var cur_role: String = str(_pending_maps.get("_cur_role", ""))
		var cur_ext: String = str(_pending_maps.get("_cur_ext", "jpg"))
		var img_m: Image = _decode_image(body, cur_ext)
		if img_m != null:
			_pending_maps[cur_role] = img_m
		_pump_polyhaven_queue()
		return

	if _pending_kind == "direct_image":
		_busy = false
		_dl_btn.disabled = false
		var col_i: Image = _decode_image(body, _pending_ext)
		if col_i == null:
			_set_status("Could not decode image from URL for '%s'." % _pending_slug, true)
			return
		var nrm_i: Image = _generate_normal_from_color(col_i)
		_save_and_apply_maps(_pending_slot, _pending_slug, col_i, nrm_i, null)
		return

	_busy = false
	_dl_btn.disabled = false
	_process_zip_bytes(_pending_slot, _pending_slug, body)


func _handle_polyhaven_json(body: PackedByteArray) -> void:
	var json_str: String = body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(json_str)
	if not (parsed is Dictionary):
		_busy = false
		_dl_btn.disabled = false
		_set_status("Invalid Poly Haven API response for '%s'." % _pending_slug, true)
		return
	var data: Dictionary = parsed
	_pending_queue.clear()
	_pending_maps.clear()

	for pair in [["color", "Diffuse"], ["normal", "nor_gl"], ["rough", "Rough"]]:
		var role: String = str(pair[0])
		var key: String = str(pair[1])
		if data.has(key) and data[key] is Dictionary:
			var res_dict: Dictionary = data[key]
			var chosen_res: String = "1k" if res_dict.has("1k") else ("2k" if res_dict.has("2k") else "")
			if not chosen_res.is_empty() and res_dict[chosen_res] is Dictionary:
				var fmt_dict: Dictionary = res_dict[chosen_res]
				var fmt: String = "jpg" if fmt_dict.has("jpg") else ("png" if fmt_dict.has("png") else "")
				if not fmt.is_empty() and fmt_dict[fmt] is Dictionary and fmt_dict[fmt].has("url"):
					_pending_queue.append({"role": role, "url": str(fmt_dict[fmt]["url"]), "ext": fmt})

	if _pending_queue.is_empty():
		_busy = false
		_dl_btn.disabled = false
		_set_status("Poly Haven texture '%s' has no 1K/2K diffuse map." % _pending_slug, true)
		return
	_pump_polyhaven_queue()


func _pump_polyhaven_queue() -> void:
	if _pending_queue.is_empty():
		_busy = false
		_dl_btn.disabled = false
		var col_img: Image = _pending_maps.get("color", null)
		if col_img == null:
			_set_status("Failed to download color map for '%s'." % _pending_slug, true)
			return
		var nrm_img: Image = _pending_maps.get("normal", null)
		if nrm_img == null:
			nrm_img = _generate_normal_from_color(col_img)
		var rgh_img: Image = _pending_maps.get("rough", null)
		_save_and_apply_maps(_pending_slot, _pending_slug, col_img, nrm_img, rgh_img)
		return

	var next_item: Dictionary = _pending_queue.pop_front()
	_pending_kind = "polyhaven_map"
	_pending_maps["_cur_role"] = str(next_item["role"])
	_pending_maps["_cur_ext"] = str(next_item["ext"])
	_set_status("Downloading %s (%s)..." % [_pending_slug, str(next_item["role"])], false)
	var err: Error = _http.request(str(next_item["url"]), ["User-Agent: Mozilla/5.0"])
	if err != OK:
		_pump_polyhaven_queue()


func _process_zip_bytes(slot: String, slug: String, body: PackedByteArray) -> void:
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
		_set_status("Invalid zip for '%s'." % slug, true)
		return

	var col_buf := PackedByteArray()
	var nrm_buf := PackedByteArray()
	var rgh_buf := PackedByteArray()
	var first_buf := PackedByteArray()
	var col_ext: String = ""
	var nrm_ext: String = ""
	var rgh_ext: String = ""
	var first_ext: String = ""

	for path_in_zip in zr.get_files():
		var low: String = path_in_zip.get_file().to_lower()
		var ext: String = low.get_extension()
		if not (ext in ["png", "jpg", "jpeg", "webp"]):
			continue
		if first_buf.is_empty() and low.find("preview") == -1 and low.find("normal") == -1 and low.find("rough") == -1 and low.find("ao") == -1 and low.find("disp") == -1:
			first_buf = zr.read_file(path_in_zip)
			first_ext = ext
		if col_buf.is_empty() and (low.find("color") != -1 or low.find("albedo") != -1 or low.find("diffuse") != -1 or low.find("basecolor") != -1 or low.find("diff") != -1):
			col_buf = zr.read_file(path_in_zip)
			col_ext = ext
		elif nrm_buf.is_empty() and (low.find("normal_gl") != -1 or low.find("normalgl") != -1 or low.find("nor_gl") != -1):
			nrm_buf = zr.read_file(path_in_zip)
			nrm_ext = ext
		elif rgh_buf.is_empty() and (low.find("roughness") != -1 or low.find("rough") != -1):
			rgh_buf = zr.read_file(path_in_zip)
			rgh_ext = ext

	if nrm_buf.is_empty():
		for path_in_zip in zr.get_files():
			var low2: String = path_in_zip.get_file().to_lower()
			var ext2: String = low2.get_extension()
			if (ext2 in ["png", "jpg", "jpeg", "webp"]) and (low2.find("normal") != -1 or low2.find("nrm") != -1) and low2.find("dx") == -1:
				nrm_buf = zr.read_file(path_in_zip)
				nrm_ext = ext2
				break

	zr.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_zip))

	if col_buf.is_empty():
		col_buf = first_buf
		col_ext = first_ext
	if col_buf.is_empty():
		_set_status("Zip for '%s' has no usable color image." % slug, true)
		return

	var col_img: Image = _decode_image(col_buf, col_ext)
	if col_img == null:
		_set_status("Failed to decode color map for '%s'." % slug, true)
		return
	var nrm_img: Image = _decode_image(nrm_buf, nrm_ext) if not nrm_buf.is_empty() else _generate_normal_from_color(col_img)
	if nrm_img == null:
		nrm_img = _generate_normal_from_color(col_img)
	var rgh_img: Image = _decode_image(rgh_buf, rgh_ext) if not rgh_buf.is_empty() else null

	_save_and_apply_maps(slot, slug, col_img, nrm_img, rgh_img)


func _save_and_apply_maps(slot: String, slug: String, col_img: Image, nrm_img: Image, rgh_img: Image) -> void:
	var slug_dir: String = CACHE_DIR + "/" + slug
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(slug_dir))

	col_img.save_jpg(slug_dir + "/color.jpg", 0.90)
	nrm_img.save_jpg(slug_dir + "/normal.jpg", 0.90)
	if rgh_img != null:
		rgh_img.save_jpg(slug_dir + "/rough.jpg", 0.90)

	_apply_images(slot, slug, col_img, nrm_img, rgh_img)
	_refresh_presets()
	_set_status("Applied [%s] -> %s" % [str(_current_slot_dict()["short"]), slug], false)


func _generate_normal_from_color(col_img: Image) -> Image:
	var src: Image = col_img.duplicate()
	if src.is_compressed():
		src.decompress()
	var w: int = mini(src.get_width(), 512)
	var h: int = mini(src.get_height(), 512)
	if src.get_width() != w or src.get_height() != h:
		src.resize(w, h, Image.INTERPOLATE_BILINEAR)
	var nrm := Image.create(w, h, false, Image.FORMAT_RGB8)
	var strength: float = 2.6
	for y in h:
		var ym: int = (y - 1 + h) % h
		var yp: int = (y + 1) % h
		for x in w:
			var xm: int = (x - 1 + w) % w
			var xp: int = (x + 1) % w
			var tl: float = _luma(src.get_pixel(xm, ym))
			var t: float = _luma(src.get_pixel(x, ym))
			var tr: float = _luma(src.get_pixel(xp, ym))
			var l: float = _luma(src.get_pixel(xm, y))
			var r: float = _luma(src.get_pixel(xp, y))
			var bl: float = _luma(src.get_pixel(xm, yp))
			var b: float = _luma(src.get_pixel(x, yp))
			var br: float = _luma(src.get_pixel(xp, yp))
			var dx: float = (tr + 2.0 * r + br) - (tl + 2.0 * l + bl)
			var dy: float = (bl + 2.0 * b + br) - (tl + 2.0 * t + tr)
			var nx: float = -dx * strength
			var ny: float = -dy * strength
			var nz: float = 1.0
			var inv_len: float = 1.0 / sqrt(nx * nx + ny * ny + nz * nz)
			nrm.set_pixel(x, y, Color((nx * inv_len) * 0.5 + 0.5, (ny * inv_len) * 0.5 + 0.5, (nz * inv_len) * 0.5 + 0.5))
	return nrm


func _luma(c: Color) -> float:
	return c.r * 0.299 + c.g * 0.587 + c.b * 0.114


func _decode_image(buf: PackedByteArray, ext: String) -> Image:
	var img := Image.new()
	var err: Error = OK
	var e: String = ext.to_lower()
	if e == "png":
		err = img.load_png_from_buffer(buf)
	elif e == "webp":
		err = img.load_webp_from_buffer(buf)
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


func _on_reset_slot_pressed() -> void:
	var slot: String = _current_slot_id()
	if _world != null:
		_world.reset_pbr_slot_default(slot)
	_active_cache_by_slot.erase(slot)
	if slot == "cliff_and_rock":
		_active_cache_by_slot.erase("cliff")
		_active_cache_by_slot.erase("rock_slab")
	_refresh_presets()
	_set_status("Reset [%s] back to project default." % str(_current_slot_dict()["short"]), false)


func _on_save_default_pressed() -> void:
	var slot: String = _current_slot_id()
	var slug: String = str(_active_cache_by_slot.get(slot, ""))
	if slug.is_empty():
		_set_status("Apply a texture to [%s] first before saving." % str(_current_slot_dict()["short"]), true)
		return
	var src_dir: String = CACHE_DIR + "/" + slug
	var targets: Array[String] = []
	if slot == "cliff_and_rock":
		targets = ["cliff", "rock_slab"]
	else:
		targets = [slot]
	var dst_root: String = ProjectSettings.globalize_path("res://assets/textures/pbr/")
	if not DirAccess.dir_exists_absolute(dst_root):
		_set_status("Project pbr folder not writable.", true)
		return
	for t_slot in targets:
		DirAccess.copy_absolute(ProjectSettings.globalize_path(src_dir + "/color.jpg"), dst_root + t_slot + "_color.jpg")
		DirAccess.copy_absolute(ProjectSettings.globalize_path(src_dir + "/normal.jpg"), dst_root + t_slot + "_normal.jpg")
		if FileAccess.file_exists(src_dir + "/rough.jpg") and t_slot in ["cliff", "rock_slab", "snow", "ice"]:
			DirAccess.copy_absolute(ProjectSettings.globalize_path(src_dir + "/rough.jpg"), dst_root + t_slot + "_rough.jpg")
	_set_status("Saved '%s' as permanent default for [%s]!" % [slug, str(_current_slot_dict()["short"])], false)


func _set_status(msg: String, is_err: bool) -> void:
	_status_lbl.text = msg
	_status_lbl.add_theme_color_override("font_color", Color(0.98, 0.56, 0.52) if is_err else Color(0.72, 0.90, 0.78))
