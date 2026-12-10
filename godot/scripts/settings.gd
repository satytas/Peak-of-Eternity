@tool
class_name AscentSettings
extends RefCounted

const BUILD_VERSION: String = "v0.44"
const SETTINGS_PATH: String = "user://ascent_settings.json"
const EXPORT_PATH: String = "user://ascent-settings.json"

# Terrain generation
var overall_steepness: float = 1.0
var cliff_coverage: float = 1.0
var pass_width: float = 1.0
var cliff_relief: float = 1.0
var stage_length_scale: float = 1.0

# Fog & FOV curve
var fog_density: float = 1.0
var side_fog_amount: float = 0.35
var side_fog_pulse: float = 0.45
var side_fog_start_angle: float = 0.36
var fov_curve: float = 0.0
var base_fov: float = 72.0

var stage1_fog_mode: int = 0
var stage2_fog_mode: int = 0

# Rendering & controls
var render_distance: float = 520.0
var mouse_sensitivity: float = 1.0
var vsync_enabled: bool = true
var terrain_texture_enabled: bool = true
var hud_style: int = 0


class StageBounds:
	var I: float = 0.0
	var II: float = 96.0
	var III: float = 800.0
	var IV: float = 1600.0

	func _init(p_ii: float, p_iii: float, p_iv: float) -> void:
		I = 0.0
		II = p_ii
		III = p_iii
		IV = p_iv


func clone() -> AscentSettings:
	var s := AscentSettings.new()
	s.overall_steepness = overall_steepness
	s.cliff_coverage = cliff_coverage
	s.pass_width = pass_width
	s.cliff_relief = cliff_relief
	s.stage_length_scale = stage_length_scale
	s.fog_density = fog_density
	s.side_fog_amount = side_fog_amount
	s.side_fog_pulse = side_fog_pulse
	s.side_fog_start_angle = side_fog_start_angle
	s.fov_curve = fov_curve
	s.base_fov = base_fov
	s.render_distance = render_distance
	s.mouse_sensitivity = mouse_sensitivity
	s.vsync_enabled = vsync_enabled
	s.terrain_texture_enabled = terrain_texture_enabled
	s.stage1_fog_mode = stage1_fog_mode
	s.stage2_fog_mode = stage2_fog_mode
	s.hud_style = 0
	return s


func reset_terrain_defaults() -> void:
	overall_steepness = 1.0
	cliff_coverage = 1.0
	pass_width = 1.0
	cliff_relief = 1.0
	stage_length_scale = 1.0


func reset_defaults() -> void:
	reset_terrain_defaults()
	fog_density = 1.0
	side_fog_amount = 0.35
	side_fog_pulse = 0.45
	side_fog_start_angle = 0.36
	fov_curve = 0.0
	base_fov = 72.0
	stage1_fog_mode = 0
	stage2_fog_mode = 0
	render_distance = 520.0
	mouse_sensitivity = 1.0
	vsync_enabled = true
	terrain_texture_enabled = true
	hud_style = 0


func is_modified() -> bool:
	return (
		not is_equal_approx(overall_steepness, 1.0)
		or not is_equal_approx(cliff_coverage, 1.0)
		or not is_equal_approx(pass_width, 1.0)
		or not is_equal_approx(cliff_relief, 1.0)
		or not is_equal_approx(stage_length_scale, 1.0)
		or not is_equal_approx(fog_density, 1.0)
		or not is_equal_approx(side_fog_amount, 0.35)
		or not is_equal_approx(side_fog_pulse, 0.45)
		or not is_equal_approx(side_fog_start_angle, 0.36)
		or not is_equal_approx(fov_curve, 0.0)
		or not is_equal_approx(base_fov, 72.0)
		or stage1_fog_mode != 0
		or stage2_fog_mode != 0
		or not is_equal_approx(render_distance, 520.0)
		or not is_equal_approx(mouse_sensitivity, 1.0)
		or vsync_enabled != true
		or terrain_texture_enabled != true
	)


func get_stage_bounds() -> StageBounds:
	var s: float = stage_length_scale
	var ii: float = 96.0
	var iii: float = roundf(ii + 704.0 * s)
	var iv: float = roundf(iii + 800.0 * s)
	return StageBounds.new(ii, iii, iv)


func to_dict() -> Dictionary:
	return {
		"overallSteepness": overall_steepness,
		"cliffCoverage": cliff_coverage,
		"passWidth": pass_width,
		"cliffRelief": cliff_relief,
		"stageLengthScale": stage_length_scale,
		"fogDensity": fog_density,
		"sideFogAmount": side_fog_amount,
		"sideFogPulse": side_fog_pulse,
		"sideFogStartAngle": side_fog_start_angle,
		"fovCurve": fov_curve,
		"baseFov": base_fov,
		"renderDistance": render_distance,
		"mouseSensitivity": mouse_sensitivity,
		"vsyncEnabled": vsync_enabled,
		"terrainTextureEnabled": terrain_texture_enabled,
		"stage1FogMode": stage1_fog_mode,
		"stage2FogMode": stage2_fog_mode,
	}


func to_json_string() -> String:
	return JSON.stringify(to_dict(), "  ")


func apply_dict(data: Dictionary) -> void:
	if data.has("overallSteepness"):
		overall_steepness = float(data["overallSteepness"])
	if data.has("cliffCoverage"):
		cliff_coverage = float(data["cliffCoverage"])
	if data.has("passWidth"):
		pass_width = float(data["passWidth"])
	if data.has("cliffRelief"):
		cliff_relief = float(data["cliffRelief"])
	if data.has("stageLengthScale"):
		stage_length_scale = float(data["stageLengthScale"])
	if data.has("fogDensity"):
		fog_density = float(data["fogDensity"])
	if data.has("sideFogAmount"):
		side_fog_amount = float(data["sideFogAmount"])
	if data.has("sideFogPulse"):
		side_fog_pulse = float(data["sideFogPulse"])
	if data.has("sideFogStartAngle"):
		side_fog_start_angle = float(data["sideFogStartAngle"])
	if data.has("fovCurve"):
		fov_curve = float(data["fovCurve"])
	if data.has("baseFov"):
		base_fov = float(data["baseFov"])
	if data.has("renderDistance"):
		render_distance = float(data["renderDistance"])
	if data.has("mouseSensitivity"):
		mouse_sensitivity = float(data["mouseSensitivity"])
	if data.has("vsyncEnabled"):
		vsync_enabled = bool(data["vsyncEnabled"])
	if data.has("terrainTextureEnabled"):
		terrain_texture_enabled = bool(data["terrainTextureEnabled"])
	if data.has("stage1FogMode"):
		stage1_fog_mode = clampi(int(data["stage1FogMode"]), 0, 3)
	if data.has("stage2FogMode"):
		stage2_fog_mode = clampi(int(data["stage2FogMode"]), 0, 3)
	hud_style = 0


static func load_from_disk() -> AscentSettings:
	var s := AscentSettings.new()
	if not FileAccess.file_exists(SETTINGS_PATH):
		return s
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if f == null:
		return s
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		s.apply_dict(parsed as Dictionary)
	return s


func save_to_disk(path: String = SETTINGS_PATH) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(to_json_string())
	f.close()
	return true
